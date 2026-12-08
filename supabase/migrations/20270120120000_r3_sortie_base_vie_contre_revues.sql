-- =====================================================================
-- R3 (D-280) : sortie de base vie, correctifs des contre-revues du
-- 2026-12-08 (passes 2 a 5, verdict final « fusionnable »).
--
-- La migration 20270119090000 a ete appliquee en recette le 2026-12-07
-- (23:50Z) dans sa version du commit 95fedf8 ; elle n'est plus modifiee.
-- Les correctifs suivants, ecrits d'abord dans ce fichier, sont reportes
-- ici pour que la recette et la production recoivent la meme regle :
--   - base_vie_voyages_retenus : voyages de l'engin retenus pour une
--     sortie (fenetre en cours, sinon voyage du jour en retard, sinon
--     fenetre a venir la plus proche ; veille au lendemain, tous postes) ;
--   - pointer_base_vie : voyage designe controle (engin, etat, veille au
--     lendemain, chauffeur), refus si plusieurs chauffeurs possibles sans
--     designation, rattachement au poste ouvert du voyage, HSEC 1 et 2 sur
--     le jour et le quart du voyage, retour rattache au poste de sa sortie.
--
-- Signature de pointer_base_vie inchangee. Additive et idempotente
-- (CREATE OR REPLACE). Retour arriere : reappliquer les definitions de
-- 20270119090000 et retirer base_vie_voyages_retenus (aucune donnee).
-- =====================================================================

-- Voyages retenus pour une sortie de base vie (contre-revues du 2026-12-08) :
-- parmi les voyages planifies ou affectes de l'engin de la veille au
-- lendemain (fuseau du site), avec ou sans quart, quel que soit l'etat de
-- leur poste, ceux dont la fenetre de planification contient l'heure du
-- pointage ; a defaut ceux du jour dont la fenetre est la derniere terminee
-- (voyage du jour en retard, prioritaire sur un voyage a venir) ; a defaut
-- ceux dont la fenetre commence ensuite (la plus proche). Les voyages d'hier
-- deja termines ne comptent pas. Fonction interne (appelee par
-- pointer_base_vie).
CREATE OR REPLACE FUNCTION public.base_vie_voyages_retenus(p_vehicle uuid, p_a timestamptz)
RETURNS TABLE (id uuid, driver_id uuid, planned_date date, shift_id uuid, reference text, debut timestamptz)
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH jour AS (SELECT (p_a AT TIME ZONE 'Africa/Conakry')::date AS j),
  c AS (
    SELECT t.id, t.driver_id, t.planned_date, t.shift_id, t.reference, w.debut, w.fin,
           CASE WHEN w.debut <= p_a AND w.fin > p_a THEN 0
                WHEN w.fin <= p_a AND t.planned_date = jour.j THEN 1
                WHEN w.debut > p_a THEN 2
                ELSE 3 END AS classe
      FROM public.trips t
      CROSS JOIN jour
      CROSS JOIN LATERAL public.fenetre_planification(t.planned_date, t.shift_id) w
     WHERE t.vehicle_id = p_vehicle AND t.etat IN ('PLANNED', 'ASSIGNED')
       AND t.planned_date BETWEEN jour.j - 1 AND jour.j + 1
  ),
  choix AS (SELECT min(c.classe) AS classe FROM c WHERE c.classe <= 2),
  borne AS (
    SELECT CASE choix.classe WHEN 1 THEN (SELECT max(c.fin) FROM c WHERE c.classe = 1)
                             WHEN 2 THEN (SELECT min(c.debut) FROM c WHERE c.classe = 2) END AS b
      FROM choix
  )
  SELECT c.id, c.driver_id, c.planned_date, c.shift_id, c.reference, c.debut
    FROM c, choix, borne
   WHERE c.classe = choix.classe
     AND (choix.classe = 0 OR (choix.classe = 1 AND c.fin = borne.b) OR (choix.classe = 2 AND c.debut = borne.b));
$$;
REVOKE EXECUTE ON FUNCTION public.base_vie_voyages_retenus(uuid, timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.base_vie_voyages_retenus(uuid, timestamptz) TO service_role;

-- Pointage de base vie : sortie (autorisee par le serveur) ou retour.
-- Kit 07 : camion par QR, chauffeur affecte (lecture), HSEC 1 et 2 verifies,
-- autorisation du chef de poste, heure reelle de sortie (revue R3, D-280).
CREATE OR REPLACE FUNCTION public.pointer_base_vie(
  p_vehicle uuid, p_type text, p_survenu_le timestamptz,
  p_poste_id uuid DEFAULT NULL, p_voyage_id uuid DEFAULT NULL,
  p_note text DEFAULT NULL, p_appareil_le timestamptz DEFAULT NULL,
  p_source text DEFAULT 'bureau'
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
  v_site uuid;
  v_sortie public.pointages_base_vie;
  po public.postes;
  v_jour date;
  v_quart uuid;
  v_voyage uuid := p_voyage_id;
  v_driver uuid;
  v_candidats integer;
  v_jour_pointage date;
  v_jour_voyage date;
  v_quart_voyage uuid;
  v_ref_voyage text;
  po_voyage public.postes;
  po_sortie public.postes;
  g record;
  v_etat text;
  v_aptitude text;
  v_controle text;
BEGIN
  IF NOT (public.has_module_write('trips') OR public.has_module_write('planning')) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur l''exploitation requis (pointage base vie)' USING ERRCODE = '42501';
  END IF;
  IF p_type IS NULL OR p_type NOT IN ('sortie', 'retour') THEN
    RAISE EXCEPTION 'Type de pointage : sortie ou retour' USING ERRCODE = '22023';
  END IF;
  IF p_source IS NULL OR p_source NOT IN ('bureau', 'tablette') THEN
    RAISE EXCEPTION 'Source du pointage : bureau ou tablette' USING ERRCODE = '22023';
  END IF;
  SELECT v.site_id INTO v_site FROM public.vehicles v WHERE v.id = p_vehicle;
  IF NOT FOUND THEN RAISE EXCEPTION 'Engin requis' USING ERRCODE = '22023'; END IF;
  IF v_site IS NULL THEN
    RAISE EXCEPTION 'Engin sans site : le rattacher a un site avant de pointer la base vie' USING ERRCODE = '22023';
  END IF;
  IF NOT public.site_permis(v_site) THEN
    RAISE EXCEPTION 'Engin hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF p_survenu_le IS NULL OR p_survenu_le > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'Heure reelle du pointage requise, pas dans le futur' USING ERRCODE = '22023';
  END IF;
  IF p_poste_id IS NOT NULL THEN
    SELECT * INTO po FROM public.postes x WHERE x.id = p_poste_id;
    IF NOT FOUND OR po.site_id <> v_site THEN
      RAISE EXCEPTION 'Poste d''un autre site : pointage rattache au poste du site de l''engin' USING ERRCODE = '22023';
    END IF;
  ELSE
    -- Poste ouvert du site : celui dont la fenetre couvre l'heure du pointage,
    -- sinon le dernier ouvert (sortie avant la prise de shift).
    SELECT x.* INTO po FROM public.postes x
     WHERE x.site_id = v_site AND x.statut IN ('ouvert', 'en_cours')
     ORDER BY EXISTS (SELECT 1 FROM public.fenetre_planification(x.date_poste, x.shift_id) f
                       WHERE f.debut <= p_survenu_le AND f.fin > p_survenu_le) DESC,
              x.ouvert_le DESC
     LIMIT 1;
  END IF;
  IF p_voyage_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.trips t WHERE t.id = p_voyage_id AND t.vehicle_id = p_vehicle) THEN
    RAISE EXCEPTION 'Voyage non affecte a cet engin' USING ERRCODE = '22023';
  END IF;
  v_jour := po.date_poste; v_quart := po.shift_id;

  PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.pointage_base_vie.' || p_vehicle::text, 0));
  SELECT * INTO v_sortie FROM public.sortie_base_vie_ouverte(p_vehicle);

  IF p_type = 'sortie' THEN
    IF v_sortie.id IS NOT NULL THEN
      RAISE EXCEPTION 'Sortie de base vie deja ouverte le % : pointer le retour avant une nouvelle sortie',
        to_char(v_sortie.survenu_le, 'DD/MM HH24:MI') USING ERRCODE = '22023';
    END IF;
    -- D-280 : une sortie est posterieure au dernier retour de l'engin — sinon une
    -- sortie antidatee avant un retour existant cree une incoherence (l'engin
    -- « ressorti » avant d'etre revenu) et la sortie ouverte disparait.
    IF EXISTS (SELECT 1 FROM public.pointages_base_vie r
                WHERE r.vehicle_id = p_vehicle AND r.type = 'retour' AND r.survenu_le >= p_survenu_le) THEN
      RAISE EXCEPTION 'Sortie de base vie : heure reelle posterieure au dernier retour de l''engin requise'
        USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM public.immobilisations i WHERE i.vehicle_id = p_vehicle AND i.statut = 'ouverte') THEN
      RAISE EXCEPTION 'Sortie refusee : engin immobilise' USING ERRCODE = '22023';
    END IF;
    PERFORM 1 FROM public.blocage_hse(p_vehicle);
    IF FOUND THEN
      RAISE EXCEPTION 'Sortie refusee : engin bloque HSE' USING ERRCODE = '22023';
    END IF;
    v_etat := (public.etat_operationnel_calcule(p_vehicle)).etat;
    IF v_etat IN ('immobilise', 'bloque_hse', 'inconnu', 'indisponible') THEN
      RAISE EXCEPTION 'Sortie refusee : engin non operationnel (etat %)', v_etat USING ERRCODE = '22023';
    END IF;
    -- Chauffeur affecte, HSEC 1 (contre-revues du 2026-12-07 et du 2026-12-08) :
    --   - voyages retenus : base_vie_voyages_retenus (fenetre qui contient
    --     l'heure du pointage, sinon voyage du jour en retard, sinon fenetre
    --     suivante),
    --     quel que soit l'etat de leur poste, avec ou sans quart ;
    --   - un voyage designe est un voyage planifie ou affecte de l'engin de
    --     la veille au lendemain, avec un chauffeur ;
    --   - sans designation, les voyages retenus doivent porter un seul et
    --     meme chauffeur (un voyage sans chauffeur compte comme un chauffeur
    --     distinct), sinon designer le voyage ;
    --   - un voyage retenu unique sans chauffeur : sortie traitee comme sans
    --     voyage (exception attribuee au chef du poste), jamais bloquee ;
    --   - l'aptitude est jugee sur le jour et le quart du voyage designe ou
    --     des voyages retenus, jamais sur un voyage futur ou passe ;
    --   - rattachement : le poste du voyage s'il est ouvert ou demarre (un
    --     poste choisi explicitement qui le contredit est refuse), sinon le
    --     poste choisi ou deduit de l'heure, qui autorise la sortie.
    v_jour_pointage := (p_survenu_le AT TIME ZONE 'Africa/Conakry')::date;
    IF v_voyage IS NOT NULL THEN
      SELECT t.driver_id, t.planned_date, t.shift_id, t.reference
        INTO v_driver, v_jour_voyage, v_quart_voyage, v_ref_voyage
        FROM public.trips t
       WHERE t.id = v_voyage AND t.vehicle_id = p_vehicle AND t.etat IN ('PLANNED', 'ASSIGNED')
         AND t.planned_date BETWEEN v_jour_pointage - 1 AND v_jour_pointage + 1;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'Sortie refusee : le voyage designe n''est pas un voyage planifie ou affecte de l''engin de la veille, du jour ou du lendemain'
          USING ERRCODE = '22023';
      END IF;
      IF v_driver IS NULL THEN
        RAISE EXCEPTION 'Sortie refusee : le voyage designe n''a pas de chauffeur ; affecter le chauffeur ou pointer sans voyage'
          USING ERRCODE = '22023';
      END IF;
    ELSE
      SELECT count(DISTINCT coalesce(r.driver_id::text, '-')), min(r.driver_id::text)::uuid
        INTO v_candidats, v_driver
        FROM public.base_vie_voyages_retenus(p_vehicle, p_survenu_le) r;
      IF v_candidats > 1 THEN
        RAISE EXCEPTION 'Sortie refusee : plusieurs voyages de l''engin pour ce moment avec des chauffeurs differents (ou sans chauffeur) ; designer le voyage'
          USING ERRCODE = '22023';
      END IF;
      IF v_driver IS NOT NULL THEN
        SELECT r.id, r.planned_date, r.shift_id, r.reference
          INTO v_voyage, v_jour_voyage, v_quart_voyage, v_ref_voyage
          FROM public.base_vie_voyages_retenus(p_vehicle, p_survenu_le) r
         ORDER BY r.debut, r.reference
         LIMIT 1;
      END IF;
    END IF;
    IF v_voyage IS NOT NULL THEN
      SELECT x.* INTO po_voyage FROM public.postes x
       WHERE x.site_id = v_site AND x.date_poste = v_jour_voyage AND x.shift_id = v_quart_voyage
         AND x.statut IN ('ouvert', 'en_cours');
      IF po_voyage.id IS NOT NULL AND po_voyage.id IS DISTINCT FROM po.id THEN
        IF p_poste_id IS NOT NULL THEN
          RAISE EXCEPTION 'Sortie refusee : le voyage % releve d''un autre poste ouvert du site (%) ; pointer depuis ce poste',
            v_ref_voyage, to_char(po_voyage.date_poste, 'DD/MM') USING ERRCODE = '22023';
        END IF;
        po := po_voyage;
      END IF;
    END IF;
    -- Autorisation du chef de poste : un poste ouvert du site (son responsable autorise).
    IF po.id IS NULL OR po.statut NOT IN ('ouvert', 'en_cours') THEN
      RAISE EXCEPTION 'Sortie refusee : aucun poste ouvert sur le site (autorisation du chef de poste requise)'
        USING ERRCODE = '22023';
    END IF;
    -- HSEC 2 : controle avant depart du poste du voyage (sinon du poste
    -- retenu), quand le reglage l'exige.
    IF v_voyage IS NOT NULL THEN
      v_jour := v_jour_voyage; v_quart := v_quart_voyage;
    ELSE
      v_jour := po.date_poste; v_quart := po.shift_id;
    END IF;
    IF coalesce((SELECT (st.value ->> 'value') = 'true' FROM public.settings st WHERE st.key = 'controle_depart_exige'), false) THEN
      v_controle := public.controle_depart_poste(p_vehicle, v_jour, v_quart, p_survenu_le);
      IF v_controle IS NULL OR v_controle = 'non_conforme' THEN
        RAISE EXCEPTION 'Sortie refusee : controle avant depart (HSEC 2) du poste absent ou non conforme' USING ERRCODE = '22023';
      END IF;
    END IF;
    -- HSEC 1 : aptitude du chauffeur pour le jour et le quart du voyage
    -- designe, ou des voyages retenus (regle du depart, D-279).
    IF v_driver IS NOT NULL THEN
      FOR g IN
        SELECT DISTINCT t.planned_date AS jour, t.shift_id AS quart
          FROM public.trips t WHERE p_voyage_id IS NOT NULL AND t.id = p_voyage_id
        UNION
        SELECT DISTINCT r.planned_date, r.shift_id
          FROM public.base_vie_voyages_retenus(p_vehicle, p_survenu_le) r WHERE p_voyage_id IS NULL
      LOOP
        v_aptitude := public.hse_aptitude_calculee(v_driver, g.jour, g.quart, p_survenu_le);
        IF v_aptitude = 'inapte' THEN
          RAISE EXCEPTION 'Sortie refusee : chauffeur du voyage affecte inapte (prise de poste HSE)' USING ERRCODE = '22023';
        END IF;
        IF v_aptitude = 'en_attente' AND public.prise_poste_hse_exigee() THEN
          RAISE EXCEPTION 'Sortie refusee : prise de poste HSE du chauffeur absente (reglage prise_poste_hse_exigee)' USING ERRCODE = '22023';
        END IF;
      END LOOP;
    END IF;
  ELSIF p_type = 'retour' THEN
    IF v_sortie.id IS NULL THEN
      RAISE EXCEPTION 'Retour refuse : aucune sortie de base vie ouverte pour cet engin' USING ERRCODE = '22023';
    END IF;
    IF p_survenu_le <= v_sortie.survenu_le THEN
      RAISE EXCEPTION 'Retour refuse : heure reelle posterieure a la sortie du % requise',
        to_char(v_sortie.survenu_le, 'DD/MM HH24:MI') USING ERRCODE = '22023';
    END IF;
    -- Le retour suit le poste de sa sortie tant qu'il est ouvert ou demarre
    -- (compteurs par poste coherents, seconde contre-revue du 2026-12-08).
    SELECT x.* INTO po_sortie FROM public.postes x
     WHERE x.id = v_sortie.poste_id AND x.statut IN ('ouvert', 'en_cours');
    IF po_sortie.id IS NOT NULL THEN
      po := po_sortie;
    END IF;
  END IF;

  INSERT INTO public.pointages_base_vie (vehicle_id, site_id, type, poste_id, voyage_id, survenu_le,
    heure_appareil, horloge_ecartee, pointeur, source, autorise_par, note)
  VALUES (p_vehicle, v_site, p_type, po.id, v_voyage, p_survenu_le,
    p_appareil_le,
    p_appareil_le IS NOT NULL AND abs(extract(epoch FROM (p_appareil_le - p_survenu_le))) > 600,
    auth.uid(), p_source,
    CASE WHEN p_type = 'sortie' THEN po.responsable_id END,
    nullif(btrim(coalesce(p_note, '')), ''))
  RETURNING id INTO v_id;
  -- Sortie sans voyage affecte : acceptee (jamais bloquer un engin sain) mais
  -- tracee en exception attribuee au chef du poste (revue R3).
  IF p_type = 'sortie' AND v_voyage IS NULL THEN
    INSERT INTO public.exceptions_poste (poste_id, vehicle_id, categorie, description, attribue_a, attribue_par, attribue_le, cree_par)
    VALUES (po.id, p_vehicle, 'sortie_sans_voyage', 'Sortie de base vie sans voyage affecte au poste',
            po.responsable_id, auth.uid(), now(), auth.uid());
  END IF;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.pointer_base_vie(uuid, text, timestamptz, uuid, uuid, text, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.pointer_base_vie(uuid, text, timestamptz, uuid, uuid, text, timestamptz, text) TO authenticated, service_role;
