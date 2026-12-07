-- =====================================================================
-- R3 (D-280), etapes 1 et 2 de la cartographie du 2026-12-07 :
-- (1) Pointages de base vie : sortie et retour par scan, heure reelle,
--     trois horloges (reelle declaree, appareil, serveur), autorisation
--     de sortie (engin operationnel, chauffeur du voyage affecte apte),
--     retour pointe par un agent ; le camion sorti sans retour n'est
--     JAMAIS rendu disponible (extension de etat_operationnel_calcule,
--     corrige la contradiction relevee par la cartographie : la cloture
--     ne declare aucun camion revenu automatiquement).
--     Exceptions du poste : un camion non revenu reste en exception
--     attribuee ; les anomalies ouvertes sont reprisees par le poste
--     suivant.
-- (2) Preparation du poste : compteurs en neuf chiffres (presences,
--     chauffeurs aptes, inaptes, en attente, camions aptes, a verifier,
--     immobilises, engins disponibles, deja affectes) ; ouverture du
--     poste validee par le chef de poste (responsable designe, jamais
--     automatique), designation d'un tiers reservee a la direction.
--
-- Additive et idempotente (IF NOT EXISTS, CREATE OR REPLACE, UPDATE
-- aucune donnee). Retour arriere : revert (les tables nouvelles sont
-- vides de donnees metier a la date du lot).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Pointages de base vie (append-only).
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.pointages_base_vie (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id),
  site_id uuid NOT NULL REFERENCES public.sites(id),
  type text NOT NULL CHECK (type IN ('sortie', 'retour')),
  poste_id uuid REFERENCES public.postes(id),
  voyage_id uuid REFERENCES public.trips(id),
  survenu_le timestamptz NOT NULL,
  heure_appareil timestamptz,
  horloge_ecartee boolean NOT NULL DEFAULT false,
  saisi_le timestamptz NOT NULL DEFAULT clock_timestamp(),
  pointeur uuid NOT NULL REFERENCES auth.users(id),
  source text NOT NULL DEFAULT 'bureau' CHECK (source IN ('bureau', 'tablette')),
  note text CHECK (note IS NULL OR char_length(note) <= 500),
  CONSTRAINT pointages_base_vie_chronologie CHECK (heure_appareil IS NULL OR heure_appareil <= survenu_le + interval '1 day')
);
CREATE INDEX IF NOT EXISTS idx_pointages_base_vie ON public.pointages_base_vie (vehicle_id, survenu_le);
CREATE INDEX IF NOT EXISTS idx_pointages_base_vie_jour ON public.pointages_base_vie (site_id, survenu_le);

ALTER TABLE public.pointages_base_vie ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.pointages_base_vie FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.pointages_base_vie TO authenticated, service_role;
DROP POLICY IF EXISTS lecture ON public.pointages_base_vie;
CREATE POLICY lecture ON public.pointages_base_vie FOR SELECT TO authenticated
  USING ((public.has_module_view('trips') OR public.has_module_view('planning')) AND public.site_permis(site_id));
DROP TRIGGER IF EXISTS garde_append_only ON public.pointages_base_vie;
CREATE TRIGGER garde_append_only BEFORE UPDATE OR DELETE ON public.pointages_base_vie
  FOR EACH ROW EXECUTE FUNCTION public.garde_append_only_hse();

COMMENT ON TABLE public.pointages_base_vie IS
  'D-280 (lot R3, etapes 1-2) : pointages de sortie et de retour de la base vie, append-only. Une sortie ouverte (sans retour posterieur) tient l''engin hors de l''etat disponible, meme a la cloture du poste ; l''autorisation de sortie est serveur (engin operationnel, chauffeur du voyage affecte apte). Trois horloges : survenu_le (reelle declaree), heure_appareil (saisie de l''appareil), saisi_le (serveur) ; un ecart d''horloge de plus de 10 minutes est signale (horloge_ecartee).';

-- Sortie ouverte d'un engin : la derniere sortie sans retour posterieur.
CREATE OR REPLACE FUNCTION public.sortie_base_vie_ouverte(p_vehicle uuid)
RETURNS public.pointages_base_vie
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT pb.* FROM public.pointages_base_vie pb
   WHERE pb.vehicle_id = p_vehicle AND pb.type = 'sortie'
     AND NOT EXISTS (SELECT 1 FROM public.pointages_base_vie r
                     WHERE r.vehicle_id = p_vehicle AND r.type = 'retour' AND r.survenu_le > pb.survenu_le)
   ORDER BY pb.survenu_le DESC LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION public.sortie_base_vie_ouverte(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.sortie_base_vie_ouverte(uuid) TO authenticated, service_role;

-- Pointage de base vie : sortie (autorisee par le serveur) ou retour.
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
  v_jour date;
  v_quart uuid;
  v_driver uuid;
BEGIN
  IF NOT (public.has_module_write('trips') OR public.has_module_write('planning')) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur l''exploitation requis (pointage base vie)' USING ERRCODE = '42501';
  END IF;
  IF p_type NOT IN ('sortie', 'retour') THEN
    RAISE EXCEPTION 'Type de pointage : sortie ou retour' USING ERRCODE = '22023';
  END IF;
  SELECT v.site_id INTO v_site FROM public.vehicles v WHERE v.id = p_vehicle;
  IF NOT FOUND THEN RAISE EXCEPTION 'Engin requis' USING ERRCODE = '22023'; END IF;
  IF v_site IS NULL OR NOT public.site_permis(v_site) THEN
    RAISE EXCEPTION 'Engin hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF p_survenu_le IS NULL OR p_survenu_le > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'Heure reelle du pointage requise, pas dans le futur' USING ERRCODE = '22023';
  END IF;
  IF p_poste_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.postes po WHERE po.id = p_poste_id AND po.site_id = v_site) THEN
    RAISE EXCEPTION 'Poste d''un autre site : pointage rattache au poste du site de l''engin' USING ERRCODE = '22023';
  END IF;
  IF p_voyage_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.trips t WHERE t.id = p_voyage_id AND t.vehicle_id = p_vehicle) THEN
    RAISE EXCEPTION 'Voyage non affecte a cet engin' USING ERRCODE = '22023';
  END IF;

  -- Jour et quart du pointage : ceux du poste rattache, sinon le jour courant.
  SELECT po.date_poste, po.shift_id INTO v_jour, v_quart FROM public.postes po WHERE po.id = p_poste_id;
  v_jour := coalesce(v_jour, current_date);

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
    -- Chauffeur du voyage affecte du jour (ou de la veille) : apte au jour et quart, sinon pas de sortie.
    SELECT t.driver_id INTO v_driver FROM public.trips t
     WHERE t.vehicle_id = p_vehicle AND t.driver_id IS NOT NULL
       AND t.planned_date BETWEEN v_jour - 1 AND v_jour + 1
       AND t.etat IN ('ASSIGNED', 'PLANNED')
     ORDER BY t.planned_date DESC LIMIT 1;
    IF v_driver IS NOT NULL
       AND public.aptitude_chauffeur(v_driver, v_jour, v_quart) = 'inapte' THEN
      RAISE EXCEPTION 'Sortie refusee : chauffeur du voyage affecte inapte (prise de poste HSE)' USING ERRCODE = '22023';
    END IF;
  ELSIF p_type = 'retour' THEN
    IF v_sortie.id IS NULL THEN
      RAISE EXCEPTION 'Retour refuse : aucune sortie de base vie ouverte pour cet engin' USING ERRCODE = '22023';
    END IF;
    IF p_survenu_le <= v_sortie.survenu_le THEN
      RAISE EXCEPTION 'Retour refuse : heure reelle posterieure a la sortie du % requise',
        to_char(v_sortie.survenu_le, 'DD/MM HH24:MI') USING ERRCODE = '22023';
    END IF;
  END IF;

  INSERT INTO public.pointages_base_vie (vehicle_id, site_id, type, poste_id, voyage_id, survenu_le,
    heure_appareil, horloge_ecartee, pointeur, source, note)
  VALUES (p_vehicle, v_site, p_type, p_poste_id, p_voyage_id, p_survenu_le,
    p_appareil_le,
    p_appareil_le IS NOT NULL AND abs(extract(epoch FROM (p_appareil_le - clock_timestamp()))) > 600,
    auth.uid(),
    CASE WHEN p_source IN ('bureau', 'tablette') THEN p_source ELSE 'bureau' END,
    nullif(btrim(coalesce(p_note, '')), ''))
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.pointer_base_vie(uuid, text, timestamptz, uuid, uuid, text, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.pointer_base_vie(uuid, text, timestamptz, uuid, uuid, text, timestamptz, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------
-- 2. Exceptions du poste (attribuees ; reprisees par le poste suivant).
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.exceptions_poste (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  poste_id uuid NOT NULL REFERENCES public.postes(id),
  vehicle_id uuid REFERENCES public.vehicles(id),
  driver_id uuid REFERENCES public.drivers(id),
  categorie text NOT NULL CHECK (categorie IN ('non_retour', 'sortie_sans_autorisation', 'anomalie', 'autre')),
  description text NOT NULL CHECK (char_length(btrim(description)) >= 5),
  attribue_a uuid REFERENCES public.profiles(id),
  attribue_par uuid REFERENCES auth.users(id),
  attribue_le timestamptz,
  statut text NOT NULL DEFAULT 'ouverte' CHECK (statut IN ('ouverte', 'reprise', 'resolue')),
  reprise_dans_poste uuid REFERENCES public.postes(id),
  resolu_le timestamptz,
  resolu_par uuid REFERENCES auth.users(id),
  note_resolution text CHECK (note_resolution IS NULL OR char_length(note_resolution) <= 1000),
  cree_par uuid REFERENCES auth.users(id),
  cree_le timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT exceptions_poste_cible CHECK (vehicle_id IS NOT NULL OR driver_id IS NOT NULL),
  CONSTRAINT exceptions_poste_resolue CHECK (statut <> 'resolue' OR resolu_le IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS idx_exceptions_poste ON public.exceptions_poste (poste_id, statut);

ALTER TABLE public.exceptions_poste ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.exceptions_poste FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.exceptions_poste TO authenticated, service_role;
DROP POLICY IF EXISTS lecture ON public.exceptions_poste;
CREATE POLICY lecture ON public.exceptions_poste FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.postes p
                  WHERE p.id = poste_id AND (public.has_module_view('trips') OR public.has_module_view('planning'))
                    AND public.site_permis(p.site_id)));

COMMENT ON TABLE public.exceptions_poste IS
  'D-280 (lot R3) : exceptions du poste, attribuees a une personne. Un camion non revenu a la cloture devient une exception attribuee au responsable du poste ; les exceptions ouvertes sont reprisees (statut reprise) par le poste suivant du meme site. Resolution encadree par resoudre_exception ; aucune suppression.';

CREATE OR REPLACE FUNCTION public.signaler_exception(
  p_poste_id uuid, p_categorie text, p_description text,
  p_vehicle uuid DEFAULT NULL, p_driver uuid DEFAULT NULL, p_attribue_a uuid DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid; v_poste public.postes;
BEGIN
  IF NOT (public.has_module_write('trips') OR public.has_module_write('planning')) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur l''exploitation requis (exception)' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_poste FROM public.postes WHERE id = p_poste_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Poste requis' USING ERRCODE = '22023'; END IF;
  IF NOT public.site_permis(v_poste.site_id) THEN
    RAISE EXCEPTION 'Poste hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF p_categorie NOT IN ('non_retour', 'sortie_sans_autorisation', 'anomalie', 'autre') THEN
    RAISE EXCEPTION 'Categorie d''exception inconnue' USING ERRCODE = '22023';
  END IF;
  IF char_length(btrim(coalesce(p_description, ''))) < 5 THEN
    RAISE EXCEPTION 'Description de l''exception requise (5 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  IF p_vehicle IS NULL AND p_driver IS NULL THEN
    RAISE EXCEPTION 'Exception rattachee a un engin ou a un chauffeur' USING ERRCODE = '22023';
  END IF;
  IF p_vehicle IS NOT NULL AND NOT public.site_permis((SELECT v.site_id FROM public.vehicles v WHERE v.id = p_vehicle)) THEN
    RAISE EXCEPTION 'Engin hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF p_driver IS NOT NULL AND NOT public.site_permis((SELECT d.site_id FROM public.drivers d WHERE d.id = p_driver)) THEN
    RAISE EXCEPTION 'Chauffeur hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF p_attribue_a IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.profiles pr WHERE pr.id = p_attribue_a AND (pr.site_id IS NULL OR pr.site_id = v_poste.site_id)) THEN
    RAISE EXCEPTION 'Attribution : un compte du site (ou de la direction)' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.exceptions_poste (poste_id, vehicle_id, driver_id, categorie, description,
    attribue_a, attribue_par, attribue_le, cree_par)
  VALUES (p_poste_id, p_vehicle, p_driver, p_categorie, btrim(p_description),
    p_attribue_a, auth.uid(), CASE WHEN p_attribue_a IS NULL THEN NULL ELSE now() END, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.signaler_exception(uuid, text, text, uuid, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.signaler_exception(uuid, text, text, uuid, uuid, uuid) TO authenticated, service_role;

-- Attribution et resolution : encadrees, jamais la suppression ni la modification du fond.
CREATE OR REPLACE FUNCTION public.attribuer_exception(p_exception uuid, p_attribue_a uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_site uuid;
BEGIN
  IF NOT (public.has_module_write('trips') OR public.has_module_write('planning')) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur l''exploitation requis (attribution)' USING ERRCODE = '42501';
  END IF;
  SELECT p.site_id INTO v_site FROM public.postes p
   WHERE p.id = (SELECT e.poste_id FROM public.exceptions_poste e WHERE e.id = p_exception);
  IF v_site IS NULL THEN RAISE EXCEPTION 'Exception introuvable' USING ERRCODE = 'P0002'; END IF;
  IF NOT public.site_permis(v_site) THEN
    RAISE EXCEPTION 'Exception hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF p_attribue_a IS NULL OR NOT EXISTS (
       SELECT 1 FROM public.profiles pr WHERE pr.id = p_attribue_a AND (pr.site_id IS NULL OR pr.site_id = v_site)) THEN
    RAISE EXCEPTION 'Attribution : un compte du site (ou de la direction)' USING ERRCODE = '22023';
  END IF;
  UPDATE public.exceptions_poste SET attribue_a = p_attribue_a, attribue_par = auth.uid(), attribue_le = now()
   WHERE id = p_exception AND statut <> 'resolue';
  IF NOT FOUND THEN RAISE EXCEPTION 'Exception deja resolue' USING ERRCODE = '22023'; END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.attribuer_exception(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.attribuer_exception(uuid, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.resoudre_exception(p_exception uuid, p_note text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_site uuid;
BEGIN
  IF NOT (public.has_module_write('trips') OR public.has_module_write('planning')) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur l''exploitation requis (resolution)' USING ERRCODE = '42501';
  END IF;
  SELECT p.site_id INTO v_site FROM public.postes p
   WHERE p.id = (SELECT e.poste_id FROM public.exceptions_poste e WHERE e.id = p_exception);
  IF v_site IS NULL THEN RAISE EXCEPTION 'Exception introuvable' USING ERRCODE = 'P0002'; END IF;
  IF NOT public.site_permis(v_site) THEN
    RAISE EXCEPTION 'Exception hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF char_length(btrim(coalesce(p_note, ''))) < 5 THEN
    RAISE EXCEPTION 'Note de resolution requise (5 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  UPDATE public.exceptions_poste SET statut = 'resolue', resolu_le = now(), resolu_par = auth.uid(),
    note_resolution = btrim(p_note)
   WHERE id = p_exception AND statut <> 'resolue';
  IF NOT FOUND THEN RAISE EXCEPTION 'Exception deja resolue' USING ERRCODE = '22023'; END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.resoudre_exception(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.resoudre_exception(uuid, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------
-- 3. Etat operationnel : un engin sorti sans retour n'est pas disponible
--    (apres le poste ouvert, avant le pre-affecte).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.etat_operationnel_calcule(p_vehicle uuid)
RETURNS TABLE (etat text, depuis timestamptz, motif text)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_statut text;
  v_le timestamptz;
  v_nb integer;
  v_arret_id uuid;
  b record;
BEGIN
  SELECT v.status::text INTO v_statut FROM public.vehicles v WHERE v.id = p_vehicle;
  IF NOT FOUND THEN RETURN; END IF;
  IF v_statut = 'sold' THEN
    RETURN QUERY SELECT 'indisponible'::text, NULL::timestamptz, 'hors_flotte'::text;
    RETURN;
  END IF;

  IF EXISTS (SELECT 1 FROM public.immobilisations i WHERE i.vehicle_id = p_vehicle AND i.statut = 'ouverte') THEN
    SELECT min(i.debut) INTO v_le FROM public.immobilisations i WHERE i.vehicle_id = p_vehicle AND i.statut = 'ouverte';
    RETURN QUERY SELECT 'immobilise'::text, v_le, 'immobilisation'::text;
    RETURN;
  END IF;

  SELECT * INTO b FROM public.blocage_hse(p_vehicle);
  IF FOUND THEN
    RETURN QUERY SELECT 'bloque_hse'::text, b.depuis, b.motif;
    RETURN;
  END IF;

  IF v_statut IS NULL THEN
    RETURN QUERY SELECT 'inconnu'::text, NULL::timestamptz, 'statut_absent'::text;
    RETURN;
  END IF;
  -- Rotations physiques ouvertes, sans fenetre de date (D-277, point 3).
  SELECT count(*) INTO v_nb
    FROM public.trips t
   WHERE t.vehicle_id = p_vehicle
     AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED');
  IF v_nb > 1 THEN
    SELECT min(ev.survenu_le) INTO v_le
      FROM public.trips t JOIN public.trip_events ev ON ev.trip_id = t.id AND ev.etat_apres = 'AT_LOADING'
     WHERE t.vehicle_id = p_vehicle
       AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED');
    RETURN QUERY SELECT 'inconnu'::text, v_le, 'rotations_multiples'::text;
    RETURN;
  END IF;

  IF v_statut <> 'active' THEN
    RETURN QUERY SELECT 'indisponible'::text, NULL::timestamptz, 'statut_flotte'::text;
    RETURN;
  END IF;

  SELECT a.id, a.capture_le INTO v_arret_id, v_le FROM public.arret_ouvert_camion(p_vehicle) a;
  IF v_arret_id IS NOT NULL THEN
    RETURN QUERY SELECT 'en_attente'::text, v_le, 'arret'::text;
    RETURN;
  END IF;

  IF v_nb = 1 THEN
    SELECT max(ev.survenu_le) INTO v_le
      FROM public.trips t JOIN public.trip_events ev ON ev.trip_id = t.id AND ev.etat_apres = 'AT_LOADING'
     WHERE t.vehicle_id = p_vehicle
       AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED');
    RETURN QUERY SELECT 'en_rotation'::text, v_le, 'rotation'::text;
    RETURN;
  END IF;

  SELECT min(po.ouvert_le) INTO v_le
    FROM public.postes_equipe pe JOIN public.postes po ON po.id = pe.poste_id
   WHERE pe.vehicle_id = p_vehicle AND po.statut IN ('ouvert', 'en_cours');
  IF v_le IS NOT NULL THEN
    RETURN QUERY SELECT 'en_poste'::text, v_le, 'poste'::text;
    RETURN;
  END IF;

  -- D-280 (R3) : sortie de base vie ouverte, sans pointage de retour.
  -- La cloture du poste ne rend JAMAIS l'engin disponible automatiquement :
  -- tant que le retour n'est pas pointe, l'engin reste sorti.
  SELECT s.survenu_le INTO v_le FROM public.sortie_base_vie_ouverte(p_vehicle) s;
  IF v_le IS NOT NULL THEN
    RETURN QUERY SELECT 'sorti_base_vie'::text, v_le, 'sortie_base_vie_ouverte'::text;
    RETURN;
  END IF;

  IF EXISTS (SELECT 1 FROM public.trips t
              WHERE t.vehicle_id = p_vehicle AND t.etat = 'ASSIGNED'
                AND t.planned_date BETWEEN current_date - 1 AND current_date + 1) THEN
    RETURN QUERY SELECT 'preaffecte'::text, NULL::timestamptz, 'voyage_affecte'::text;
    RETURN;
  END IF;

  RETURN QUERY SELECT 'disponible'::text, NULL::timestamptz, NULL::text;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.etat_operationnel_calcule(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.etat_operationnel_calcule(uuid) TO service_role;

-- ---------------------------------------------------------------------
-- 4. Ouverture du poste validee par le chef de poste ; reprise des
--    exceptions ouvertes du site par le nouveau poste.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.ouvrir_poste(
  p_date date, p_shift_id uuid, p_site_id uuid, p_responsable uuid DEFAULT NULL, p_consignes text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid; v_passation text; v_existant public.postes; v_role_ouvreur text;
BEGIN
  IF NOT public.has_module_write('trips') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur l''exploitation requis' USING ERRCODE = '42501';
  END IF;
  IF p_date IS NULL OR p_shift_id IS NULL OR p_site_id IS NULL THEN
    RAISE EXCEPTION 'Date, shift et site requis' USING ERRCODE = '22023';
  END IF;
  IF NOT public.site_permis(p_site_id) THEN
    RAISE EXCEPTION 'Hors perimetre : site non autorise' USING ERRCODE = '42501';
  END IF;
  IF p_date > current_date + 1 THEN
    RAISE EXCEPTION 'Un poste s''ouvre au plus tard la veille' USING ERRCODE = '22023';
  END IF;
  -- D-280 : ouverture validee par le chef de poste, jamais automatique.
  -- Un chef de poste (ou un responsable de site) ouvre pour lui-meme ;
  -- designer un tiers est reserve a la direction ou a l'administration.
  SELECT pr.role::text INTO v_role_ouvreur FROM public.profiles pr WHERE pr.id = auth.uid();
  IF p_responsable IS NOT NULL AND p_responsable <> auth.uid()
     AND v_role_ouvreur NOT IN ('admin', 'director') THEN
    RAISE EXCEPTION 'Ouverture du poste : le chef de poste s''ouvre son propre poste ; la designation d''un tiers est reservee a la direction'
      USING ERRCODE = '42501';
  END IF;
  IF p_responsable IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.profiles pr WHERE pr.id = p_responsable AND (pr.site_id IS NULL OR pr.site_id = p_site_id)) THEN
    RAISE EXCEPTION 'Responsable du poste : un compte du site (ou de la direction)' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_existant FROM public.postes
   WHERE date_poste = p_date AND shift_id = p_shift_id AND site_id = p_site_id FOR UPDATE;
  IF FOUND AND v_existant.statut <> 'planifie' THEN
    RAISE EXCEPTION 'Poste deja ouvert pour ce shift, ce site et cette date' USING ERRCODE = '22023';
  END IF;
  -- Passation : consignes du dernier poste clos du site.
  SELECT p.consignes_sortie INTO v_passation FROM public.postes p
   WHERE p.site_id = p_site_id AND p.statut IN ('cloture', 'valide') AND p.consignes_sortie IS NOT NULL
   ORDER BY p.cloture_le DESC LIMIT 1;
  IF v_existant.id IS NOT NULL THEN
    UPDATE public.postes SET statut = 'ouvert',
      responsable_id = coalesce(p_responsable, v_existant.responsable_id, auth.uid()),
      consignes_recues = nullif(concat_ws(E'\n', v_passation, v_existant.consignes_recues,
                                          nullif(btrim(coalesce(p_consignes, '')), '')), ''),
      ouvert_par = auth.uid(), ouvert_le = now()
     WHERE id = v_existant.id;
    v_id := v_existant.id;
    INSERT INTO public.postes_journal (poste_id, etat_avant, etat_apres, auteur) VALUES (v_id, 'planifie', 'ouvert', auth.uid());
  ELSE
    INSERT INTO public.postes (date_poste, shift_id, site_id, responsable_id, consignes_recues, ouvert_par)
    VALUES (p_date, p_shift_id, p_site_id, coalesce(p_responsable, auth.uid()),
            nullif(concat_ws(E'\n', v_passation, nullif(btrim(coalesce(p_consignes, '')), '')), ''), auth.uid())
    RETURNING id INTO v_id;
    INSERT INTO public.postes_journal (poste_id, etat_avant, etat_apres, auteur) VALUES (v_id, NULL, 'ouvert', auth.uid());
  END IF;
  -- D-280 : reprise structuree des anomalies — les exceptions ouvertes des
  -- postes precedents du site suivent le nouveau poste.
  UPDATE public.exceptions_poste e SET statut = 'reprise', reprise_dans_poste = v_id
   WHERE e.statut = 'ouverte' AND e.reprise_dans_poste IS NULL
     AND EXISTS (SELECT 1 FROM public.postes p
                  WHERE p.id = e.poste_id AND p.site_id = p_site_id AND p.id <> v_id);
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.ouvrir_poste(date, uuid, uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ouvrir_poste(date, uuid, uuid, uuid, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------
-- 5. Cloture du poste : bilan enrichi (camions non revenus) ; chaque
--    camion de l'equipe avec une sortie de base vie ouverte devient une
--    exception attribuee au responsable du poste. Aucun retour declare
--    automatiquement (verification 5 de la journee de reference).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.cloturer_poste(p_poste_id uuid, p_consignes_sortie text, p_rapport text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p public.postes := public.poste_ecrivable(p_poste_id, 'trips', 'ouvert'); v_bilan jsonb; v_non_termines integer;
BEGIN
  IF nullif(btrim(coalesce(p_consignes_sortie, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Consignes de passation requises (meme « rien a signaler »)' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.postes_equipe WHERE poste_id = p.id AND present IS NULL) THEN
    RAISE EXCEPTION 'Presence de l''equipe a pointer avant la cloture' USING ERRCODE = '22023';
  END IF;
  v_non_termines := public.voyages_non_termines_poste(p.id);
  IF v_non_termines > 0 AND NOT EXISTS (
       SELECT 1 FROM public.postes_journal j WHERE j.poste_id = p.id AND j.etat_apres = 'cloture'
          AND j.transaction_id = txid_current() AND j.motif IS NOT NULL) THEN
    RAISE EXCEPTION '% voyage(s) non termine(s) : cloturer avec un motif (Dispatch, cloture du shift)', v_non_termines
      USING ERRCODE = '22023';
  END IF;
  SELECT jsonb_build_object(
    'tonnes_cible', (SELECT sum(o.tonnes_cible) FROM public.v_realisation_objectifs o
                      WHERE o.date_plan = p.date_poste AND o.site_id = p.site_id AND o.shift_id = p.shift_id),
    'tonnes_livrees', (SELECT sum(o.tonnes_livrees) FROM public.v_realisation_objectifs o
                      WHERE o.date_plan = p.date_poste AND o.site_id = p.site_id AND o.shift_id = p.shift_id),
    'voyages', (SELECT count(*) FROM public.trips t WHERE t.planned_date = p.date_poste AND t.shift_id = p.shift_id
                  AND t.departure_site_id = p.site_id),
    'voyages_livres', (SELECT count(*) FROM public.trips t WHERE t.planned_date = p.date_poste AND t.shift_id = p.shift_id
                  AND t.departure_site_id = p.site_id AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')),
    'voyages_non_termines', v_non_termines,
    'presents', (SELECT count(*) FROM public.postes_equipe WHERE poste_id = p.id AND present),
    'absents', (SELECT count(*) FROM public.postes_equipe WHERE poste_id = p.id AND NOT present),
    'evenements', (SELECT count(*) FROM public.postes_evenements WHERE poste_id = p.id),
    'camions_non_revenus', (SELECT count(*) FROM public.postes_equipe pe
                             WHERE pe.poste_id = p.id AND pe.vehicle_id IS NOT NULL
                               AND EXISTS (SELECT 1 FROM public.sortie_base_vie_ouverte(pe.vehicle_id))),
    'ecarts_horloge', (SELECT count(*) FROM public.pointages_base_vie pb
                        WHERE pb.site_id = p.site_id AND pb.survenu_le::date = p.date_poste AND pb.horloge_ecartee),
    'fige_le', now()) INTO v_bilan;
  UPDATE public.postes SET statut = 'cloture', consignes_sortie = btrim(p_consignes_sortie),
    rapport = nullif(btrim(coalesce(p_rapport, '')), ''), bilan = v_bilan, cloture_par = auth.uid(), cloture_le = now()
   WHERE id = p.id;
  -- D-280 : un camion de l'equipe sorti de la base vie sans pointage de retour
  -- reste en exception, attribuee au responsable du poste. Aucun retour declare.
  INSERT INTO public.exceptions_poste (poste_id, vehicle_id, categorie, description, attribue_a, attribue_par, attribue_le, cree_par)
  SELECT p.id, pe.vehicle_id, 'non_retour',
    'Sortie de base vie sans pointage de retour a la cloture du poste',
    p.responsable_id, auth.uid(), now(), auth.uid()
   FROM public.postes_equipe pe
   WHERE pe.poste_id = p.id AND pe.vehicle_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.sortie_base_vie_ouverte(pe.vehicle_id))
     AND NOT EXISTS (SELECT 1 FROM public.exceptions_poste e
                      WHERE e.poste_id = p.id AND e.vehicle_id = pe.vehicle_id
                        AND e.categorie = 'non_retour' AND e.statut <> 'resolue');
  IF NOT EXISTS (SELECT 1 FROM public.postes_journal j WHERE j.poste_id = p.id AND j.etat_apres = 'cloture'
                    AND j.transaction_id = txid_current()) THEN
    INSERT INTO public.postes_journal (poste_id, etat_avant, etat_apres, auteur) VALUES (p.id, p.statut, 'cloture', auth.uid());
  END IF;
  RETURN v_bilan;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.cloturer_poste(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cloturer_poste(uuid, text, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------
-- 6. Preparation du poste : les neuf compteurs du kit (D-280).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.preparer_poste(p_date date, p_shift_id uuid, p_site_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_poste_id uuid; v_avec_equipe boolean;
BEGIN
  IF NOT (public.has_module_view('trips') OR public.has_module_view('planning')) THEN
    RAISE EXCEPTION 'Lecture de l''exploitation requise (preparation du poste)' USING ERRCODE = '42501';
  END IF;
  IF NOT public.site_permis(p_site_id) THEN
    RAISE EXCEPTION 'Hors perimetre : site non autorise' USING ERRCODE = '42501';
  END IF;
  SELECT po.id INTO v_poste_id FROM public.postes po
   WHERE po.date_poste = p_date AND po.shift_id = p_shift_id AND po.site_id = p_site_id
   ORDER BY po.ouvert_le DESC LIMIT 1;
  SELECT EXISTS (SELECT 1 FROM public.postes_equipe pe
                  WHERE pe.poste_id = v_poste_id AND pe.driver_id IS NOT NULL) INTO v_avec_equipe;

  RETURN jsonb_build_object(
    'date_poste', p_date, 'shift_id', p_shift_id, 'site_id', p_site_id, 'poste_id', v_poste_id,
    'presents', (SELECT count(*) FROM public.postes_equipe pe WHERE pe.poste_id = v_poste_id AND pe.present),
    'chauffeurs_aptes', (SELECT count(DISTINCT d.id) FROM public.drivers d
                          WHERE d.site_id = p_site_id AND d.status = 'active'
                            AND (NOT v_avec_equipe OR EXISTS (SELECT 1 FROM public.postes_equipe pe
                                                               WHERE pe.poste_id = v_poste_id AND pe.driver_id = d.id))
                            AND public.aptitude_chauffeur(d.id, p_date, p_shift_id) = 'apte'),
    'chauffeurs_inaptes', (SELECT count(DISTINCT d.id) FROM public.drivers d
                          WHERE d.site_id = p_site_id AND d.status = 'active'
                            AND (NOT v_avec_equipe OR EXISTS (SELECT 1 FROM public.postes_equipe pe
                                                               WHERE pe.poste_id = v_poste_id AND pe.driver_id = d.id))
                            AND public.aptitude_chauffeur(d.id, p_date, p_shift_id) = 'inapte'),
    'chauffeurs_en_attente', (SELECT count(DISTINCT d.id) FROM public.drivers d
                          WHERE d.site_id = p_site_id AND d.status = 'active'
                            AND (NOT v_avec_equipe OR EXISTS (SELECT 1 FROM public.postes_equipe pe
                                                               WHERE pe.poste_id = v_poste_id AND pe.driver_id = d.id))
                            AND public.aptitude_chauffeur(d.id, p_date, p_shift_id) = 'en_attente'),
    'camions_aptes', (SELECT count(*) FROM public.vehicles v
                       CROSS JOIN LATERAL public.etat_operationnel_calcule(v.id) e
                       WHERE v.site_id = p_site_id AND v.status = 'active' AND v.vehicle_type = 'tipper'
                         AND e.etat IN ('disponible', 'preaffecte', 'en_poste', 'en_rotation')
                         AND public.controle_depart_du_jour(v.id, p_date) IN ('conforme', 'reserves')),
    'camions_a_verifier', (SELECT count(*) FROM public.vehicles v
                       CROSS JOIN LATERAL public.etat_operationnel_calcule(v.id) e
                       WHERE v.site_id = p_site_id AND v.status = 'active' AND v.vehicle_type = 'tipper'
                         AND (((e.etat IN ('disponible', 'preaffecte', 'en_poste', 'en_rotation'))
                                 AND (public.controle_depart_du_jour(v.id, p_date) IS NULL
                                      OR public.controle_depart_du_jour(v.id, p_date) = 'non_conforme')
                              OR e.etat = 'sorti_base_vie'))),
    'camions_immobilises', (SELECT count(*) FROM public.vehicles v
                       CROSS JOIN LATERAL public.etat_operationnel_calcule(v.id) e
                       WHERE v.site_id = p_site_id AND v.status = 'active' AND v.vehicle_type = 'tipper'
                         AND e.etat IN ('immobilise', 'bloque_hse', 'indisponible', 'en_attente', 'inconnu')),
    'engins_disponibles', (SELECT count(*) FROM public.vehicles v
                       CROSS JOIN LATERAL public.etat_operationnel_calcule(v.id) e
                       WHERE v.site_id = p_site_id AND v.status = 'active' AND v.vehicle_type <> 'tipper'
                         AND e.etat IN ('disponible', 'preaffecte', 'en_poste')),
    'deja_affectes', (SELECT count(DISTINCT t.vehicle_id) FROM public.trips t
                       WHERE t.departure_site_id = p_site_id AND t.planned_date = p_date AND t.shift_id = p_shift_id
                         AND t.vehicle_id IS NOT NULL AND t.etat NOT IN ('CANCELLED', 'DRAFT')),
    'ecarts_horloge', (SELECT count(*) FROM public.pointages_base_vie pb
                        WHERE pb.site_id = p_site_id AND pb.survenu_le::date = p_date AND pb.horloge_ecartee),
    'exceptions_ouvertes', (SELECT count(*) FROM public.exceptions_poste e
                        WHERE e.statut = 'ouverte'
                          AND EXISTS (SELECT 1 FROM public.postes p WHERE p.id = e.poste_id AND p.site_id = p_site_id)));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.preparer_poste(date, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.preparer_poste(date, uuid, uuid) TO authenticated, service_role;
