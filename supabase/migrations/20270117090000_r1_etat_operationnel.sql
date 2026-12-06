/*
  # Lot R1 du recentrage : disponibilite operationnelle calculee (D-277)

  Existant verifie avant ecriture (cartographie, CDC 33) :
  - `v_etats_flotte` (20261203100000, D-158) calculait cinq etats par des
    jointures de l'appelant : un lecteur sans droit sur les immobilisations
    voyait « disponible » un camion immobilise ; `en_voyage` melait voyage
    affecte et rotation physique ; aucun blocage HSE.
  - `v_dernieres_positions` (20261203090000, D-156) exposait le statut
    administratif sous le nom `etat_operationnel`.
  - Trois sites de regles d'affectation : `garde_dispatch_disponibilite`
    (20261121210000, D-087), `garde_depart_ressources` (20261201120000,
    D-142), `controles_avant_affectation` (20261130100000). Aucun ne lisait
    les defauts bloquants du controle avant depart (`defauts_vehicule`,
    D-232) ni les defauts critiques de pneu (`pneu_defaut_critique_ouvert`,
    D-141). `decider_affectation` s'en remet aux declencheurs (inchange).
  - Arret ouvert : `arret_ouvert_camion` (20261231120000, D-231), reserve
    au service ; lu ici dans une fonction SECURITY DEFINER.
  - Reglages pneus : liste fermee de `reglage_pneu_actif` et
    `definir_reglage_pneu` (20261201100000, D-141).

  1. Reglage `pneu_blocage_affectation_actif` ajoute a la liste fermee ;
     installe a false, « a verifier », journalise (meme forme que D-141).
  2. `etat_operationnel_calcule(engin)` : regle unique, interne (aucun droit
     d'execution pour les comptes). `etat_operationnel_engin(engin)` :
     lecture bornee au perimetre de site et d'organisation (`site_permis`,
     meme regle que la RLS des engins), rend etat,
     depuis et un code de motif, jamais de detail (cause, voyage, defaut).
  3. Refus d'affectation : camion `bloque_hse` ou `inconnu`, engin de
     chargement `bloque_hse`.
  4. Refus au depart : camion ou engin de chargement `bloque_hse`.
  5. Controles affiches : `hse_bloquant`, `etat_connu` (bloquants),
     `arret_ouvert` (non bloquant).
  6. `v_etats_flotte` : etat calcule, colonnes `etat_depuis` et
     `etat_motif` ajoutees en fin ; details toujours par les jointures de
     l'appelant.
  7. `v_dernieres_positions` : `etat_operationnel` = etat calcule ; le
     statut administratif passe dans `statut_flotte` (colonne ajoutee en fin).

  SECURITY DEFINER, search_path vide. Additive et idempotente (CREATE OR
  REPLACE, insertion du reglage ON CONFLICT DO NOTHING). Aucune table,
  aucune donnee modifiee hors le reglage installe.
  Retour arriere : revert de la PR, puis migration de retour reprenant les
  definitions precedentes (fichiers cites ci-dessus) ; le reglage reste
  (sans effet hors de la liste fermee).
*/

-- 1. Reglage du blocage par pneu critique (liste fermee D-141) ---------------------------
CREATE OR REPLACE FUNCTION public.reglage_pneu_actif(p_cle text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce((SELECT (s.value ->> 'value') = 'true' FROM public.settings s
                    WHERE s.key = p_cle AND p_cle IN ('pneu_blocage_montage_actif', 'pneu_blocage_remise_service_actif',
                                                      'pneu_configuration_exigee', 'pneu_blocage_proposition_immobilisation_actif',
                                                      'pneu_blocage_affectation_actif')), false);
$$;

CREATE OR REPLACE FUNCTION public.definir_reglage_pneu(p_cle text, p_valeur text, p_motif text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_avant jsonb; v_id uuid; v_val text := btrim(coalesce(p_valeur, ''));
BEGIN
  IF NOT public.pneus_parametrage_permis() THEN
    RAISE EXCEPTION 'Parametrage des pneus reserve a l''administrateur ou a un approbateur de la maintenance a perimetre global'
      USING ERRCODE = '42501';
  END IF;
  PERFORM public.texte_requis(p_motif, 'Motif');
  IF p_cle IN ('pneu_blocage_montage_actif', 'pneu_blocage_remise_service_actif', 'pneu_configuration_exigee',
               'pneu_blocage_proposition_immobilisation_actif', 'pneu_blocage_affectation_actif') THEN
    IF v_val NOT IN ('true', 'false') THEN RAISE EXCEPTION 'Reglage % : true ou false attendu', p_cle USING ERRCODE = '22023'; END IF;
  ELSIF p_cle IN ('pneu_profondeur_min_mm', 'pneu_inspection_max_jours', 'pneu_reforme_precoce_km') THEN
    IF v_val !~ '^\d+(\.\d+)?$' THEN RAISE EXCEPTION 'Reglage % : nombre positif attendu', p_cle USING ERRCODE = '22023'; END IF;
  ELSE
    RAISE EXCEPTION 'Reglage % hors du parametrage des pneus', p_cle USING ERRCODE = '22023';
  END IF;
  SELECT to_jsonb(s) INTO v_avant FROM public.settings s WHERE s.key = p_cle FOR UPDATE;
  INSERT INTO public.settings (key, value, category, description, updated_by)
  VALUES (p_cle, jsonb_build_object('value', v_val), 'pneus', 'Parametrage des pneus (D-091, D-141)', auth.uid())
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_by = EXCLUDED.updated_by
  RETURNING id INTO v_id;
  PERFORM public.journaliser_parametre_pneu('reglage', v_id, CASE WHEN v_avant IS NULL THEN 'creation' ELSE 'modification' END,
                                            v_avant, (SELECT to_jsonb(s) FROM public.settings s WHERE s.id = v_id), p_motif);
END;
$$;

DO $$
DECLARE v_id uuid; v_motif text := 'Installation D-277 (lot R1) : blocage d''affectation par defaut critique de pneu, desactive, a verifier';
BEGIN
  INSERT INTO public.settings (key, value, category, description)
  VALUES ('pneu_blocage_affectation_actif', jsonb_build_object('value', 'false', 'a_verifier', true), 'pneus', v_motif)
  ON CONFLICT (key) DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NOT NULL THEN
    PERFORM public.journaliser_parametre_pneu('reglage', v_id, 'creation', NULL,
      (SELECT to_jsonb(s) FROM public.settings s WHERE s.id = v_id), v_motif);
  END IF;
END $$;

-- 2. Etat operationnel calcule (D-277) ---------------------------------------------------
-- Premier etat vrai dans l'ordre : immobilise, bloque_hse, inconnu, indisponible,
-- en_attente, en_rotation, en_poste, preaffecte, disponible. Aucune donnee GPS.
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
  v_defaut timestamptz;
  v_pneu timestamptz;
  v_nb integer;
  v_arret_id uuid;
BEGIN
  SELECT v.status::text INTO v_statut FROM public.vehicles v WHERE v.id = p_vehicle;
  IF NOT FOUND THEN RETURN; END IF;

  IF EXISTS (SELECT 1 FROM public.immobilisations i WHERE i.vehicle_id = p_vehicle AND i.statut = 'ouverte') THEN
    SELECT min(i.debut) INTO v_le FROM public.immobilisations i WHERE i.vehicle_id = p_vehicle AND i.statut = 'ouverte';
    RETURN QUERY SELECT 'immobilise'::text, v_le, 'immobilisation'::text;
    RETURN;
  END IF;

  SELECT min(d.constate_le) INTO v_defaut FROM public.defauts_vehicule d
   WHERE d.vehicle_id = p_vehicle AND d.statut = 'ouvert' AND d.bloquant;
  IF public.reglage_pneu_actif('pneu_blocage_affectation_actif') THEN
    SELECT min(o.effectue_le) INTO v_pneu
      FROM public.tires t
      CROSS JOIN LATERAL (SELECT public.pneu_defaut_critique_ouvert(t.id) AS op) x
      JOIN public.v_pneus_operations_effectives o ON o.id = x.op
     WHERE t.vehicle_id = p_vehicle AND t.status = 'active';
  END IF;
  IF v_defaut IS NOT NULL OR v_pneu IS NOT NULL THEN
    RETURN QUERY SELECT 'bloque_hse'::text, least(v_defaut, v_pneu),
      CASE WHEN v_defaut IS NOT NULL AND v_pneu IS NOT NULL THEN 'defaut_bloquant_et_pneu_critique'
           WHEN v_defaut IS NOT NULL THEN 'defaut_bloquant' ELSE 'pneu_critique' END;
    RETURN;
  END IF;

  IF v_statut IS NULL THEN
    RETURN QUERY SELECT 'inconnu'::text, NULL::timestamptz, 'statut_absent'::text;
    RETURN;
  END IF;
  -- Rotations physiques ouvertes, sans fenetre de date (D-277, point 3).
  SELECT count(*), min(coalesce(
           (SELECT max(ev.survenu_le) FROM public.trip_events ev WHERE ev.trip_id = t.id AND ev.etat_apres = 'AT_LOADING'),
           t.planned_date::timestamptz))
    INTO v_nb, v_le
    FROM public.trips t
   WHERE t.vehicle_id = p_vehicle
     AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED');
  IF v_nb > 1 THEN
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
    SELECT min(coalesce(
             (SELECT max(ev.survenu_le) FROM public.trip_events ev WHERE ev.trip_id = t.id AND ev.etat_apres = 'AT_LOADING'),
             t.planned_date::timestamptz))
      INTO v_le
      FROM public.trips t
     WHERE t.vehicle_id = p_vehicle
       AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED');
    RETURN QUERY SELECT 'en_rotation'::text, v_le, 'rotation'::text;
    RETURN;
  END IF;

  SELECT min(po.ouvert_le) INTO v_le
    FROM public.postes_equipe pe JOIN public.postes po ON po.id = pe.poste_id
   WHERE pe.vehicle_id = p_vehicle AND po.statut = 'ouvert';
  IF v_le IS NOT NULL THEN
    RETURN QUERY SELECT 'en_poste'::text, v_le, 'poste'::text;
    RETURN;
  END IF;

  -- Voyage affecte non engage : a partir de la veille de sa date prevue (D-277, point 3).
  IF EXISTS (SELECT 1 FROM public.trips t
              WHERE t.vehicle_id = p_vehicle AND t.etat = 'ASSIGNED' AND t.planned_date >= current_date - 1) THEN
    RETURN QUERY SELECT 'preaffecte'::text, NULL::timestamptz, 'voyage_affecte'::text;
    RETURN;
  END IF;

  RETURN QUERY SELECT 'disponible'::text, NULL::timestamptz, NULL::text;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.etat_operationnel_calcule(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.etat_operationnel_calcule(uuid) TO service_role;
COMMENT ON FUNCTION public.etat_operationnel_calcule(uuid) IS
  'D-277 (lot R1) : regle unique de l''etat operationnel d''un engin (neuf etats, premier vrai : immobilise, bloque_hse, inconnu, indisponible, en_attente, en_rotation, en_poste, preaffecte, disponible), avec depuis et code de motif ; aucune donnee GPS. Interne : lue par les gardes, les controles et etat_operationnel_engin.';

CREATE OR REPLACE FUNCTION public.etat_operationnel_engin(p_vehicle uuid)
RETURNS TABLE (etat text, depuis timestamptz, motif text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT c.etat, c.depuis, c.motif
    FROM public.etat_operationnel_calcule(p_vehicle) c
   WHERE auth.uid() IS NULL
      OR public.site_permis((SELECT v.site_id FROM public.vehicles v WHERE v.id = p_vehicle));
$$;
REVOKE EXECUTE ON FUNCTION public.etat_operationnel_engin(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.etat_operationnel_engin(uuid) TO authenticated, service_role;
COMMENT ON FUNCTION public.etat_operationnel_engin(uuid) IS
  'D-277 (lot R1) : etat operationnel calcule (etat, depuis, code de motif) d''un engin du perimetre de site et d''organisation de l''appelant (site_permis, meme regle que la RLS des engins) ; aucun detail (cause, voyage, defaut), qui reste soumis a la RLS de sa table.';

-- 3. Garde d'affectation (D-087), reprise de 20261121210000 avec les refus D-277 ---------
CREATE OR REPLACE FUNCTION public.garde_dispatch_disponibilite()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_cause text; e record;
BEGIN
  IF auth.uid() IS NULL THEN RETURN NEW; END IF;
  IF NEW.vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id) THEN
    SELECT i.cause INTO v_cause FROM public.immobilisations i WHERE i.vehicle_id = NEW.vehicle_id AND i.statut = 'ouverte';
    IF FOUND THEN
      RAISE EXCEPTION 'Camion immobilise (%) : affectation refusee', v_cause USING ERRCODE = '22023';
    END IF;
  END IF;
  IF NEW.loader_vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.loader_vehicle_id IS DISTINCT FROM OLD.loader_vehicle_id)
     AND EXISTS (SELECT 1 FROM public.immobilisations i WHERE i.vehicle_id = NEW.loader_vehicle_id AND i.statut = 'ouverte') THEN
    RAISE EXCEPTION 'Engin de chargement immobilise : affectation refusee' USING ERRCODE = '22023';
  END IF;
  -- D-277 : etat operationnel calcule (bloque HSE, inconnu).
  IF NEW.vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id) THEN
    SELECT * INTO e FROM public.etat_operationnel_calcule(NEW.vehicle_id);
    IF e.etat = 'bloque_hse' THEN
      RAISE EXCEPTION 'Camion bloque HSE (%) : affectation refusee ; lever le defaut ou remettre le pneu en service', e.motif
        USING ERRCODE = '22023';
    ELSIF e.etat = 'inconnu' THEN
      RAISE EXCEPTION 'Etat du camion inconnu (%) : affectation refusee ; renseigner le statut ou clore la rotation restee ouverte', e.motif
        USING ERRCODE = '22023';
    END IF;
  END IF;
  IF NEW.loader_vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.loader_vehicle_id IS DISTINCT FROM OLD.loader_vehicle_id) THEN
    SELECT * INTO e FROM public.etat_operationnel_calcule(NEW.loader_vehicle_id);
    IF e.etat = 'bloque_hse' THEN
      RAISE EXCEPTION 'Engin de chargement bloque HSE (%) : affectation refusee', e.motif USING ERRCODE = '22023';
    END IF;
  END IF;
  IF NEW.vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id
                                     OR NEW.driver_id IS DISTINCT FROM OLD.driver_id)
     AND EXISTS (SELECT 1 FROM public.trips t WHERE t.id <> NEW.id AND t.vehicle_id = NEW.vehicle_id
                    AND t.planned_date BETWEEN NEW.planned_date - 1 AND NEW.planned_date + 1
                    AND t.driver_id IS DISTINCT FROM NEW.driver_id
                    AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION',
                                   'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')) THEN
    RAISE EXCEPTION 'Camion engage sur un autre voyage avec un autre chauffeur' USING ERRCODE = '22023';
  END IF;
  IF NEW.driver_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id
                                    OR NEW.driver_id IS DISTINCT FROM OLD.driver_id)
     AND EXISTS (SELECT 1 FROM public.trips t WHERE t.id <> NEW.id AND t.driver_id = NEW.driver_id
                    AND t.planned_date BETWEEN NEW.planned_date - 1 AND NEW.planned_date + 1
                    AND t.vehicle_id IS DISTINCT FROM NEW.vehicle_id
                    AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION',
                                   'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')) THEN
    RAISE EXCEPTION 'Chauffeur engage sur un autre voyage avec un autre camion' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;

-- 4. Garde au depart (D-142), reprise de 20261201120000 avec le blocage HSE D-277 -------
CREATE OR REPLACE FUNCTION public.garde_depart_ressources()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  t public.trips;
  v public.vehicles;
  d public.drivers;
  v_cause text;
  v_jour date;
  v_manque text;
  v_quoi text := ' : reaffecter le voyage depuis le Dispatch';
  e record;
BEGIN
  IF auth.uid() IS NULL OR NOT (NEW.etat_avant = 'ASSIGNED' AND NEW.etat_apres = 'AT_LOADING') THEN
    RETURN NEW;
  END IF;
  SELECT * INTO t FROM public.trips WHERE id = NEW.trip_id;
  IF NOT FOUND THEN RETURN NEW; END IF;
  v_jour := coalesce(NEW.survenu_le, now())::date;

  IF t.vehicle_id IS NOT NULL THEN
    SELECT i.cause INTO v_cause FROM public.immobilisations i
     WHERE i.vehicle_id = t.vehicle_id AND i.statut = 'ouverte' LIMIT 1;
    SELECT * INTO v FROM public.vehicles WHERE id = t.vehicle_id;
    IF v_cause IS NOT NULL THEN
      RAISE EXCEPTION 'Depart refuse : camion % immobilise (%)%, ou attendre sa remise en service',
        coalesce(v.registration, '?'), v_cause, v_quoi USING ERRCODE = '22023';
    END IF;
    IF v.status::text IS DISTINCT FROM 'active' THEN
      RAISE EXCEPTION 'Depart refuse : camion % indisponible (statut %)%',
        coalesce(v.registration, '?'), coalesce(v.status::text, 'inconnu'), v_quoi USING ERRCODE = '22023';
    END IF;
    -- D-277 : blocage HSE (defaut bloquant ouvert, pneu critique si le reglage l'exige).
    SELECT * INTO e FROM public.etat_operationnel_calcule(t.vehicle_id);
    IF e.etat = 'bloque_hse' THEN
      RAISE EXCEPTION 'Depart refuse : camion % bloque HSE (%)%, ou lever le blocage',
        coalesce(v.registration, '?'), e.motif, v_quoi USING ERRCODE = '22023';
    END IF;
  END IF;

  IF t.loader_vehicle_id IS NOT NULL THEN
    v_cause := NULL;
    SELECT i.cause INTO v_cause FROM public.immobilisations i
     WHERE i.vehicle_id = t.loader_vehicle_id AND i.statut = 'ouverte' LIMIT 1;
    IF v_cause IS NOT NULL THEN
      SELECT * INTO v FROM public.vehicles WHERE id = t.loader_vehicle_id;
      RAISE EXCEPTION 'Depart refuse : engin de chargement % immobilise (%)%',
        coalesce(v.registration, '?'), v_cause, v_quoi USING ERRCODE = '22023';
    END IF;
    SELECT * INTO e FROM public.etat_operationnel_calcule(t.loader_vehicle_id);
    IF e.etat = 'bloque_hse' THEN
      SELECT * INTO v FROM public.vehicles WHERE id = t.loader_vehicle_id;
      RAISE EXCEPTION 'Depart refuse : engin de chargement % bloque HSE (%)%',
        coalesce(v.registration, '?'), e.motif, v_quoi USING ERRCODE = '22023';
    END IF;
  END IF;

  IF t.driver_id IS NOT NULL THEN
    SELECT * INTO d FROM public.drivers WHERE id = t.driver_id;
    IF d.license_expiry IS NOT NULL AND d.license_expiry < v_jour THEN
      RAISE EXCEPTION 'Depart refuse : permis du chauffeur % expire (%)%',
        coalesce(d.name, '?'), to_char(d.license_expiry, 'DD/MM/YYYY'), v_quoi USING ERRCODE = '22023';
    END IF;
    v_manque := public.habilitations_manquantes(t.driver_id, v_jour);
    IF v_manque IS NOT NULL THEN
      RAISE EXCEPTION 'Depart refuse : chauffeur % non habilite le % (% manquant, expire ou retire)%',
        coalesce(d.name, '?'), to_char(v_jour, 'DD/MM/YYYY'), v_manque, v_quoi USING ERRCODE = '22023';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

-- 5. Controles affiches au Dispatch, reprise de 20261130100000 avec trois controles D-277
CREATE OR REPLACE FUNCTION public.controles_avant_affectation(
  p_trip uuid,
  p_vehicle uuid,
  p_driver uuid,
  p_loader uuid
)
RETURNS TABLE (code text, libelle text, ok boolean, bloquant boolean, detail text, source text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  WITH contexte AS (
    SELECT t.id, t.planned_date, t.shift_id,
           v.id AS vehicule_id, v.capacity_tonnes, v.contrat_id,
           d.id AS chauffeur_id, d.license_expiry, d.status AS chauffeur_statut,
           c.statut AS contrat_statut, c.date_debut, c.date_fin,
           public.habilitations_manquantes(p_driver, t.planned_date) AS habilitations_manquantes
      FROM public.trips t
      LEFT JOIN public.vehicles v ON v.id = p_vehicle
      LEFT JOIN public.drivers d ON d.id = p_driver
      LEFT JOIN public.contrats c ON c.id = v.contrat_id
     WHERE t.id = p_trip AND public.voyage_permis(t.id)
  ), documents AS (
    SELECT x.vehicule_id,
           count(DISTINCT vd.document_type) AS presents
      FROM contexte x
      JOIN public.vehicle_documents vd ON vd.vehicle_id = x.vehicule_id
     WHERE vd.status = 'active'
       AND vd.document_type IN ('insurance', 'registration', 'technical_inspection', 'transport_license')
       AND (vd.expiry_date IS NULL OR vd.expiry_date >= x.planned_date)
     GROUP BY x.vehicule_id
  ), controles AS (
    SELECT 'camion_actif'::text AS code, 'Camion disponible'::text AS libelle,
           (SELECT count(*) > 0 FROM contexte x
              JOIN public.vehicles vv ON vv.id = x.vehicule_id
             WHERE vv.status = 'active' AND vv.vehicle_type::text IN ('tipper','flatbed')) AS ok,
           true AS bloquant,
           'Le camion doit etre actif et adapte au transport'::text AS detail,
           'vehicles'::text AS source
    UNION ALL
    SELECT 'chauffeur_actif', 'Chauffeur disponible',
           (SELECT count(*) > 0 FROM contexte x WHERE x.chauffeur_statut = 'active'),
           true, 'Le chauffeur doit etre actif', 'drivers'
    UNION ALL
    SELECT 'permis_valide', 'Permis valide a la date',
           (SELECT count(*) > 0 FROM contexte x WHERE x.license_expiry >= x.planned_date),
           true, 'Le permis doit couvrir la date du voyage', 'drivers'
    UNION ALL
    SELECT 'habilitations', 'Habilitations du chauffeur',
           (SELECT count(*) > 0 FROM contexte x WHERE x.habilitations_manquantes IS NULL),
           true, 'Habilitations exigibles a la date du voyage', 'habilitations_chauffeur / habilitations_requises'
    UNION ALL
    SELECT 'tare_validee', 'Tare de reference validee',
           (SELECT EXISTS (SELECT 1 FROM contexte x
                             WHERE EXISTS (SELECT 1 FROM public.tare_applicable(x.vehicule_id, x.planned_date)))),
           true, 'Une tare validee applicable doit exister avant affectation (D-095)', 'tare_references'
    UNION ALL
    SELECT 'capacite_renseignee', 'Capacite renseignee',
           (SELECT count(*) > 0 FROM contexte x WHERE x.capacity_tonnes > 0),
           true, 'La capacite du camion doit etre positive', 'vehicles'
    UNION ALL
    SELECT 'immobilisation', 'Aucune immobilisation ouverte',
           NOT EXISTS (SELECT 1 FROM public.immobilisations i
                         WHERE i.vehicle_id IN (p_vehicle, p_loader) AND i.statut = 'ouverte'),
           true, 'Le camion ou l''engin ne doit pas etre immobilise', 'immobilisations'
    UNION ALL
    SELECT 'affectation_concurrente', 'Aucune affectation concurrente',
           NOT EXISTS (SELECT 1 FROM public.trips t
                         WHERE t.id <> p_trip AND t.vehicle_id = p_vehicle
                           AND t.planned_date BETWEEN (SELECT planned_date FROM contexte) - 1 AND (SELECT planned_date FROM contexte) + 1
                           AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION',
                                          'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')),
           true, 'Le camion ne doit pas etre en cours de rotation physique (une rotation dechargee qui attend son rapprochement ou la validation de sa FR ne bloque pas, D-138)', 'trips'
    UNION ALL
    SELECT 'contrat_actif', 'Contrat applicable',
           (SELECT count(*) > 0 FROM contexte x
             WHERE x.contrat_id IS NOT NULL AND x.contrat_statut = 'actif'
               AND x.planned_date >= x.date_debut
               AND (x.date_fin IS NULL OR x.planned_date <= x.date_fin)),
           false, 'Contrat renseigne, actif et couvrant la date du voyage', 'contrats / vehicles'
    UNION ALL
    SELECT 'documents_valides', 'Documents du camion a jour',
           (SELECT count(*) = 4 FROM documents),
           false, 'Assurance, immatriculation, visite technique et autorisation de transport', 'vehicle_documents'
    UNION ALL
    SELECT 'hse_bloquant', 'Aucun blocage HSE',
           NOT EXISTS (SELECT 1 FROM unnest(ARRAY[p_vehicle, p_loader]) AS g(id)
                         CROSS JOIN LATERAL public.etat_operationnel_calcule(g.id) e
                        WHERE g.id IS NOT NULL AND e.etat = 'bloque_hse'),
           true, 'Aucun defaut bloquant ouvert du controle avant depart ni, si le reglage l''exige, de defaut critique sur un pneu monte, pour le camion et l''engin de chargement (D-277)', 'defauts_vehicule / pneus'
    UNION ALL
    SELECT 'etat_connu', 'Etat du camion connu',
           NOT EXISTS (SELECT 1 FROM public.etat_operationnel_calcule(p_vehicle) e WHERE e.etat = 'inconnu'),
           true, 'Statut du camion renseigne et au plus une rotation physique ouverte (D-277)', 'vehicles / trips'
    UNION ALL
    SELECT 'arret_ouvert', 'Aucun arret ouvert',
           NOT EXISTS (SELECT 1 FROM public.etat_operationnel_calcule(p_vehicle) e WHERE e.etat = 'en_attente'),
           false, 'Un arret declare est ouvert pour ce camion (D-231) : le clore avant de l''engager (D-277)', 'evenements_operationnels'
  )
  SELECT c.code, c.libelle, c.ok, c.bloquant, c.detail, c.source
    FROM controles c
   WHERE EXISTS (SELECT 1 FROM contexte)
   ORDER BY c.bloquant DESC, c.code;
$$;

-- 6. Etats de flotte (D-158), reprise de 20261203100000 : etat calcule D-277 ------------
CREATE OR REPLACE VIEW public.v_etats_flotte WITH (security_invoker = true) AS
WITH seuils AS (
  SELECT public.gps_parametre('gps_fraicheur_recente_secondes', 120) AS recente,
         public.gps_parametre('gps_fraicheur_hors_ligne_secondes', 900) AS hors_ligne,
         public.gps_parametre('gps_arret_kmh', 3) AS arret_kmh,
         public.gps_parametre('gps_immobilisation_prolongee_minutes', 30) AS immobilisation_min,
         public.gps_parametre('gps_rayon_arret_m', 50) AS rayon_m
), base AS (
  SELECT v.id AS vehicle_id, v.registration AS immatriculation, v.site_id, v.status::text AS statut_flotte, s.*,
         q.id AS position_id, q.capture_le, q.recu_le, q.latitude, q.longitude, q.vitesse_kmh, q.qualite,
         pq.capture_le AS prec_capture_le, pq.latitude AS prec_latitude, pq.longitude AS prec_longitude,
         r.recu_le AS derniere_reception_le, r.qualite AS derniere_qualite_recue,
         a.appareil_id, a.appareil_identifiant, a.derniere_communication
    FROM public.vehicles v
   CROSS JOIN seuils s
    LEFT JOIN LATERAL (
      SELECT p.id, p.capture_le, p.recu_le, p.latitude, p.longitude, p.vitesse_kmh, p.qualite FROM public.positions_gps p
       WHERE p.vehicle_id = v.id AND p.capture_le IS NOT NULL AND public.gps_position_qualifiee(p.qualite)
       ORDER BY p.capture_le DESC, p.id DESC LIMIT 1) q ON true
    LEFT JOIN LATERAL (
      SELECT p.capture_le, p.latitude, p.longitude FROM public.positions_gps p
       WHERE p.vehicle_id = v.id AND p.capture_le < q.capture_le AND public.gps_position_qualifiee(p.qualite)
       ORDER BY p.capture_le DESC, p.id DESC LIMIT 1) pq ON true
    LEFT JOIN LATERAL (
      SELECT p.recu_le, p.qualite FROM public.positions_gps p WHERE p.vehicle_id = v.id ORDER BY p.recu_le DESC, p.id DESC LIMIT 1) r ON true
    LEFT JOIN LATERAL (
      SELECT d.id AS appareil_id, d.device_id AS appareil_identifiant, d.derniere_communication
        FROM public.appareils_associations aa JOIN public.iot_devices d ON d.id = aa.appareil_id
       WHERE aa.vehicle_id = v.id AND aa.fin IS NULL ORDER BY aa.debut DESC LIMIT 1) a ON true
   WHERE v.status::text <> 'sold'
), mouvement AS (
  SELECT b.*,
         CASE WHEN b.capture_le IS NOT NULL THEN greatest(0, floor(extract(epoch FROM now() - b.capture_le)))::bigint END AS age_s,
         CASE WHEN b.vitesse_kmh IS NOT NULL THEN b.vitesse_kmh >= b.arret_kmh
              WHEN b.prec_capture_le IS NOT NULL AND b.capture_le > b.prec_capture_le
                THEN public.gps_distance_m(b.prec_latitude, b.prec_longitude, b.latitude, b.longitude)
                     / extract(epoch FROM b.capture_le - b.prec_capture_le)::double precision * 3.6 >= b.arret_kmh END AS en_mouvement,
         (SELECT max(m.capture_le) FROM public.positions_gps m
           WHERE m.vehicle_id = b.vehicle_id AND public.gps_position_qualifiee(m.qualite)
             AND m.capture_le > b.capture_le - interval '24 hours' AND m.capture_le <= b.capture_le
             AND (m.vitesse_kmh >= b.arret_kmh OR public.gps_distance_m(m.latitude, m.longitude, b.latitude, b.longitude) > b.rayon_m)) AS dernier_mouvement_le
    FROM base b
), immobile AS (
  SELECT m.*,
         (SELECT min(n.capture_le) FROM public.positions_gps n
           WHERE n.vehicle_id = m.vehicle_id AND public.gps_position_qualifiee(n.qualite)
             AND n.capture_le > coalesce(m.dernier_mouvement_le, m.capture_le - interval '24 hours') AND n.capture_le <= m.capture_le) AS arret_depuis
    FROM mouvement m
), operationnel AS (
  SELECT i.*,
         im.id AS immobilisation_id, im.cause AS immobilisation_cause, im.debut AS immobilisation_debut,
         t.id AS trip_id, t.reference AS trip_reference, t.etat AS trip_etat,
         eo.etat AS eo_etat, eo.depuis AS eo_depuis, eo.motif AS eo_motif,
         EXISTS (SELECT 1 FROM public.postes_equipe pe JOIN public.postes po ON po.id = pe.poste_id
                  WHERE pe.vehicle_id = i.vehicle_id AND po.statut = 'ouvert') AS en_poste
    FROM immobile i
    LEFT JOIN LATERAL (
      SELECT x.id, x.cause, x.debut FROM public.immobilisations x
       WHERE x.vehicle_id = i.vehicle_id AND x.statut = 'ouverte' ORDER BY x.debut DESC LIMIT 1) im ON true
    LEFT JOIN LATERAL (SELECT x.etat, x.depuis, x.motif FROM public.etat_operationnel_engin(i.vehicle_id) x) eo ON true
    LEFT JOIN LATERAL (
      SELECT tr.id, tr.reference, tr.etat FROM public.trips tr
       WHERE tr.vehicle_id = i.vehicle_id
         AND tr.etat IN ('ASSIGNED', 'AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')
       ORDER BY tr.planned_date DESC NULLS LAST, tr.created_at DESC NULLS LAST LIMIT 1) t ON true
), calc AS (
  SELECT o.*,
         CASE WHEN o.capture_le IS NULL OR o.age_s > o.hors_ligne OR o.en_mouvement IS NULL THEN 'inconnu'
              WHEN o.en_mouvement THEN 'mouvement'
              WHEN o.arret_depuis IS NOT NULL AND now() - o.arret_depuis >= make_interval(mins => o.immobilisation_min) THEN 'immobilisation_prolongee'
              ELSE 'arret' END AS deplacement,
         CASE WHEN greatest(o.derniere_reception_le, o.derniere_communication) IS NULL
                OR now() - greatest(o.derniere_reception_le, o.derniere_communication) > make_interval(secs => o.hors_ligne) THEN 'hors_ligne'
              WHEN o.capture_le IS NULL OR o.age_s > o.hors_ligne THEN 'indisponible'
              WHEN o.derniere_qualite_recue = 'imprecise' THEN 'imprecis'
              WHEN o.age_s > o.recente THEN 'ancien'
              ELSE 'actif' END AS gps_communication,
         o.eo_etat AS etat_operationnel
    FROM operationnel o
)
SELECT c.vehicle_id, c.immatriculation, c.site_id, si.name AS site_nom, c.statut_flotte,
       c.etat_operationnel, c.immobilisation_id, c.immobilisation_cause, c.immobilisation_debut,
       c.trip_id, c.trip_reference, c.trip_etat, c.en_poste,
       c.deplacement, c.arret_depuis, c.dernier_mouvement_le,
       c.gps_communication, c.position_id, c.latitude, c.longitude, c.vitesse_kmh, c.qualite, c.capture_le, c.recu_le, c.age_s,
       c.derniere_reception_le, c.derniere_qualite_recue, c.appareil_id, c.appareil_identifiant, c.derniere_communication,
       CASE WHEN c.etat_operationnel IN ('immobilise', 'indisponible') AND c.deplacement = 'mouvement' THEN 'immobilise_en_mouvement'
            WHEN c.trip_etat IN ('LOADED', 'WEIGHED_OUT', 'IN_TRANSIT') AND c.deplacement = 'immobilisation_prolongee' THEN 'voyage_immobile'
            WHEN c.etat_operationnel = 'disponible' AND c.deplacement = 'mouvement' THEN 'mouvement_hors_service' END AS ecart,
       public.positions_lisibles() AS positions_visibles,
       now() AS calcule_le,
       c.eo_depuis AS etat_depuis, c.eo_motif AS etat_motif
  FROM calc c
  LEFT JOIN public.sites si ON si.id = c.site_id;
COMMENT ON VIEW public.v_etats_flotte IS 'D-158 (CDC 5.3) : par camion, deplacement (mouvement, arret, immobilisation_prolongee, inconnu) et GPS-communication (actif, imprecis, ancien, indisponible, hors_ligne) sur positions qualifiees, etat operationnel des sources metier (jamais du GPS ; neuf etats calcules par etat_operationnel_engin, D-277, avec etat_depuis et etat_motif), ecart ; seuils gps_* ; droits de l''appelant.';
REVOKE ALL ON public.v_etats_flotte FROM PUBLIC, anon;
GRANT SELECT ON public.v_etats_flotte TO authenticated, service_role;

-- 7. Dernieres positions (D-156), reprise de 20261203090000 : etat calcule, statut a part
CREATE OR REPLACE VIEW public.v_dernieres_positions WITH (security_invoker = true) AS
WITH derniere AS (
  SELECT DISTINCT ON (p.vehicle_id) p.*
    FROM public.positions_gps p
   WHERE p.vehicle_id IS NOT NULL
   ORDER BY p.vehicle_id, (p.qualite NOT IN ('aberrante', 'non_qualifiee')) DESC, p.capture_le DESC NULLS LAST, p.recu_le DESC, p.id DESC
), seuils AS (
  SELECT public.gps_parametre('gps_fraicheur_recente_secondes', 120) AS recente,
         public.gps_parametre('gps_fraicheur_hors_ligne_secondes', 900) AS hors_ligne,
         public.gps_parametre('gps_arret_kmh', 3) AS arret
), calc AS (
  SELECT d.*, CASE WHEN d.capture_le IS NOT NULL THEN greatest(0, floor(extract(epoch FROM now() - d.capture_le)))::bigint END AS age_s,
         (SELECT r.qualite FROM public.positions_gps r WHERE r.vehicle_id = d.vehicle_id ORDER BY r.recu_le DESC, r.id DESC LIMIT 1) AS qualite_derniere_recue,
         s.recente, s.hors_ligne, s.arret
    FROM derniere d CROSS JOIN seuils s
)
SELECT c.vehicle_id, v.registration AS immatriculation, v.site_id, si.name AS site_nom,
       (SELECT x.etat FROM public.etat_operationnel_engin(c.vehicle_id) x) AS etat_operationnel,
       c.id AS position_id, c.latitude, c.longitude, c.precision_m, c.vitesse_kmh, c.cap_deg, c.altitude_m,
       c.capture_le, c.recu_le, c.age_s,
       CASE WHEN c.age_s IS NULL OR c.age_s > c.hors_ligne THEN 'hors_ligne'
            WHEN c.age_s > c.recente THEN 'ancienne' ELSE 'recente' END AS fraicheur,
       (c.age_s IS NOT NULL AND c.age_s <= c.recente AND c.qualite NOT IN ('aberrante', 'non_qualifiee')) AS est_actuelle,
       c.qualite, c.motifs_qualite, c.source,
       CASE WHEN c.qualite_derniere_recue = 'aberrante' THEN 'anomalie'
            WHEN c.qualite IN ('aberrante', 'non_qualifiee') THEN 'non_qualifiee'
            WHEN c.age_s > c.recente THEN 'ancienne'
            WHEN c.vitesse_kmh IS NULL THEN 'non_qualifiee'
            WHEN c.vitesse_kmh >= c.arret THEN 'mouvement'
            ELSE 'arret' END AS etat_gps,
       c.appareil_id, a.device_id AS appareil_identifiant, a.type_appareil, a.statut AS appareil_statut,
       a.derniere_communication AS appareil_derniere_communication, a.niveau_batterie AS appareil_batterie,
       c.driver_id, dr.name AS chauffeur_nom,
       c.service_id, sv.ouvert_le AS service_ouvert_le, sv.fin_prevue_le AS service_fin_prevue_le,
       (sv.id IS NOT NULL AND sv.ferme_le IS NULL AND (sv.fin_prevue_le IS NULL OR now() < sv.fin_prevue_le)) AS service_en_cours,
       ws.display_name AS poste_libelle,
       t.id AS trip_id, t.reference AS trip_reference, t.etat AS trip_etat,
       v.status::text AS statut_flotte
  FROM calc c
  JOIN public.vehicles v ON v.id = c.vehicle_id
  LEFT JOIN public.sites si ON si.id = v.site_id
  LEFT JOIN public.iot_devices a ON a.id = c.appareil_id
  LEFT JOIN public.drivers dr ON dr.id = c.driver_id
  LEFT JOIN public.services_appareil sv ON sv.id = c.service_id
  LEFT JOIN public.postes po ON po.id = sv.poste_id
  LEFT JOIN public.work_shifts ws ON ws.id = po.shift_id
  LEFT JOIN LATERAL (
    SELECT tr.id, tr.reference, tr.etat FROM public.trips tr
     WHERE tr.vehicle_id = c.vehicle_id
       AND tr.etat IN ('ASSIGNED', 'AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN')
     ORDER BY tr.planned_date DESC NULLS LAST, tr.created_at DESC NULLS LAST LIMIT 1) t ON true;
COMMENT ON VIEW public.v_dernieres_positions IS 'D-156 : derniere position par camion, age et fraicheur sur l''heure de capture (seuils gps_fraicheur_*), qualite, etat GPS (CDC 7.1), appareil, chauffeur, service, rotation en cours ; etat_operationnel = etat calcule D-277 (le statut administratif est dans statut_flotte) ; droits de l''appelant (D-151).';
REVOKE ALL ON public.v_dernieres_positions FROM PUBLIC, anon;
