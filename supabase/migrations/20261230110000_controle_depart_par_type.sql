/*
  # Controle avant depart par type d'engin, saisi depuis la tablette (D-217, lot M4)

  Existant verifie avant creation (cartographie, CDC 33) :
  - `points_controle_depart`, `controles_depart`, `controles_depart_points`
    (20261117120000_hse, D-054) ; ecriture `enregistrer_controle_depart`
    (derniere definition : 20261120102000_correctifs_revue_r3) ; points geres par
    `definir_point_controle_depart` et `changer_statut_point_controle_depart`
    (20261215120000_t2_reglages_comptes) ; garde du depart `garde_controle_depart`
    (20261120102000, inchangee) ; alerte `controle_non_conforme` lue par
    `v_alertes_candidates` sur `controles_depart` quelle que soit la source
    (derniere definition 20261203100000_flotte_georeperage, inchangee) ;
    FAV : `fiche_ecarts_controle_avant_depart` (20261206100000).
  - `vehicles.vehicle_type` est un texte borne par la contrainte
    `vehicles_vehicle_type_check` : tipper, tanker, flatbed, loader, excavator,
    pickup, bus, tow_truck (base de reference).
  - Tablette : porte `appareil_synchroniser` (20261219000000), liste blanche
    `sync_operations_autorisees.emetteurs`, idempotence `terrain_saisie_existante`,
    `terrain_nombre_fini`, `appareil_listes_terrain` (20261222090000).

  1. `points_controle_depart.types_vehicule text[]` : NULL ou vide = point
     applicable a tous les types ; sinon les seuls types cites (valeurs de
     `vehicles_vehicle_type_check`). Aucun point cree ni modifie : ceux qui
     existent restent applicables a tous.
  2. `definir_point_controle_depart` (reprise de 20261215120000) accepte la cle
     `types_vehicule` (tableau, valeurs controlees, doublons retires).
  3. `controle_depart_creer` (interne, service_role) : la regle de D-054
     (reponse a chaque point applicable, observation d'un non conforme,
     resultat calcule) factorisee ; `enregistrer_controle_depart` (reprise de
     20261120102000, memes droits et perimetre) l'appelle.
  4. `controles_depart.source` ('bureau' ou 'tablette') et `appareil_id`.
  5. `appareil_enregistrer_controle_depart` : controle du camion de la
     tablette, chauffeur du service ouvert, voyage affecte (ASSIGNED) derive
     par le serveur ; controle metier de D-054, pas un evenement a qualifier
     (D-221 vise les faits que le bureau rattache ; ici la piece existe deja et
     le resultat est calcule par la meme regle). Un evenement
     `controle_depart` statut `non_requise` (source_table controles_depart)
     porte l'idempotence (emetteur, client_id) et la trace terrain. Execution
     par service_role seul, atteinte par `appareil_synchroniser`.
  6. `appareil_points_controle_depart()` : points applicables au camion de la
     tablette (lecture par jeton) ; `appareil_listes_terrain()` (reprise de
     20261222090000) ajoute `points_controle_depart`, `controle_depart_exige`
     et `vehicule.type` sans retirer de champ lu par les APK 0.2.0 et 0.3.0.
  7. FAV : `fiche_ecarts_controle_avant_depart` ne signale manquants que les
     points applicables au type de l'engin de la fiche.

  SECURITY DEFINER, search_path vide. Additive et idempotente (rejouee deux fois).
  Retour arriere : revert de la PR ; les colonnes ajoutees restent (NULL = tous).
*/

-- 1. Types d'engin par point ------------------------------------------------------------------------
ALTER TABLE public.points_controle_depart ADD COLUMN IF NOT EXISTS types_vehicule text[];
COMMENT ON COLUMN public.points_controle_depart.types_vehicule IS
  'D-217 : types d''engin (vehicles.vehicle_type) auxquels le point s''applique ; NULL ou vide = tous les types.';

CREATE OR REPLACE FUNCTION public.types_vehicule_admis()
RETURNS text[]
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT ARRAY['tipper', 'tanker', 'flatbed', 'loader', 'excavator', 'pickup', 'bus', 'tow_truck'];
$$;
REVOKE EXECUTE ON FUNCTION public.types_vehicule_admis() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.types_vehicule_admis() TO authenticated, service_role;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'points_controle_depart_types_vehicule_check'
                  AND conrelid = 'public.points_controle_depart'::regclass) THEN
    ALTER TABLE public.points_controle_depart ADD CONSTRAINT points_controle_depart_types_vehicule_check
      CHECK (types_vehicule IS NULL OR types_vehicule <@ ARRAY['tipper', 'tanker', 'flatbed', 'loader', 'excavator', 'pickup', 'bus', 'tow_truck']);
  END IF;
END $$;

-- Point applicable a un type d'engin (NULL ou vide = tous ; type inconnu = points communs seulement).
CREATE OR REPLACE FUNCTION public.point_controle_applicable(p_types text[], p_type text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT p_types IS NULL OR cardinality(p_types) = 0 OR (p_type IS NOT NULL AND p_type = ANY (p_types));
$$;
REVOKE EXECUTE ON FUNCTION public.point_controle_applicable(text[], text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.point_controle_applicable(text[], text) TO authenticated, service_role;

-- 2. Definition d'un point : reprise de 20261215120000, cle types_vehicule en plus -------------------
CREATE OR REPLACE FUNCTION public.definir_point_controle_depart(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.points_controle_depart;
  n public.points_controle_depart;
  v_types text[];
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Liste des points de controle reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  PERFORM public.champs_saisie(p_donnees, ARRAY['libelle', 'categorie', 'bloquant', 'ordre', 'types_vehicule']);
  IF p_donnees ? 'types_vehicule' THEN
    IF jsonb_typeof(p_donnees -> 'types_vehicule') NOT IN ('array', 'null') THEN
      RAISE EXCEPTION 'Types d''engin : liste attendue' USING ERRCODE = '22023';
    END IF;
    SELECT array_agg(DISTINCT x ORDER BY x) INTO v_types
      FROM jsonb_array_elements_text(CASE WHEN jsonb_typeof(p_donnees -> 'types_vehicule') = 'array' THEN p_donnees -> 'types_vehicule' ELSE '[]'::jsonb END) x;
    IF v_types IS NOT NULL AND NOT (v_types <@ public.types_vehicule_admis()) THEN
      RAISE EXCEPTION 'Type d''engin inconnu : %', array_to_string(ARRAY(SELECT unnest(v_types) EXCEPT SELECT unnest(public.types_vehicule_admis())), ', ')
        USING ERRCODE = '22023';
    END IF;
  END IF;

  IF p_id IS NULL THEN
    n := jsonb_populate_record(NULL::public.points_controle_depart, p_donnees - 'types_vehicule');
    IF n.bloquant IS NULL THEN
      RAISE EXCEPTION 'Point bloquant ou non : a preciser' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.points_controle_depart (libelle, categorie, bloquant, ordre, actif, cree_par, types_vehicule)
    VALUES (btrim(n.libelle), n.categorie, n.bloquant,
      coalesce(n.ordre, (SELECT coalesce(max(p.ordre), 0) + 1 FROM public.points_controle_depart p)), true, auth.uid(), v_types)
    RETURNING * INTO n;
    PERFORM public.journaliser_referentiel('points_controle_depart', 'settings', n.id::text, 'creation', NULL, to_jsonb(n), p_motif);
    RETURN n.id;
  END IF;

  SELECT * INTO v_avant FROM public.points_controle_depart WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Point de controle introuvable' USING ERRCODE = 'P0002';
  END IF;
  PERFORM public.motif_obligatoire(p_motif, 'modifier un point de controle');
  n := jsonb_populate_record(v_avant, p_donnees - 'types_vehicule');
  UPDATE public.points_controle_depart SET libelle = btrim(n.libelle), categorie = n.categorie, bloquant = n.bloquant, ordre = n.ordre,
         types_vehicule = CASE WHEN p_donnees ? 'types_vehicule' THEN v_types ELSE v_avant.types_vehicule END
   WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('points_controle_depart', 'settings', p_id::text, 'modification', to_jsonb(v_avant), to_jsonb(n), p_motif);
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_point_controle_depart(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_point_controle_depart(uuid, jsonb, text) TO authenticated, service_role;

-- 3. Source du controle -----------------------------------------------------------------------------
ALTER TABLE public.controles_depart ADD COLUMN IF NOT EXISTS source text NOT NULL DEFAULT 'bureau';
ALTER TABLE public.controles_depart ADD COLUMN IF NOT EXISTS appareil_id uuid REFERENCES public.iot_devices(id);
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'controles_depart_source_check'
                  AND conrelid = 'public.controles_depart'::regclass) THEN
    ALTER TABLE public.controles_depart ADD CONSTRAINT controles_depart_source_check
      CHECK (source IN ('bureau', 'tablette') AND ((source = 'tablette') = (appareil_id IS NOT NULL)));
  END IF;
END $$;
COMMENT ON COLUMN public.controles_depart.source IS
  'D-217 : bureau (enregistrer_controle_depart, fiche FAV) ou tablette (appareil_enregistrer_controle_depart, appareil_id renseigne).';

-- 4. Regle commune (D-054) --------------------------------------------------------------------------
-- Points exiges = points actifs applicables au type du camion. Un point envoye mais non
-- applicable ou inconnu est ignore (comme avant). Droits et perimetre : a l'appelant.
CREATE OR REPLACE FUNCTION public.controle_depart_creer(
  p_vehicle uuid, p_points jsonb, p_driver uuid, p_trip uuid, p_date timestamptz, p_km numeric, p_note text,
  p_saisi_par uuid, p_source text, p_appareil uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  p public.points_controle_depart; e jsonb; v_id uuid; v_res text; v_bloquant boolean := false; v_reserve boolean := false;
  v_type text;
BEGIN
  SELECT v.vehicle_type INTO v_type FROM public.vehicles v WHERE v.id = p_vehicle;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Engin requis' USING ERRCODE = '22023';
  END IF;
  IF p_date IS NULL OR p_date > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'Heure du controle requise, pas dans le futur' USING ERRCODE = '22023';
  END IF;
  IF NOT public.terrain_nombre_fini(p_km) OR p_km < 0 THEN
    RAISE EXCEPTION 'Compteur fini et positif requis' USING ERRCODE = '22023';
  END IF;
  IF p_trip IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.trips t WHERE t.id = p_trip AND t.vehicle_id = p_vehicle) THEN
    RAISE EXCEPTION 'Voyage d''un autre camion' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.points_controle_depart pc WHERE pc.actif AND public.point_controle_applicable(pc.types_vehicule, v_type)) THEN
    RAISE EXCEPTION 'Aucun point de controle parametre pour ce type d''engin : l''administrateur definit la liste' USING ERRCODE = '22023';
  END IF;
  IF p_points IS NULL OR jsonb_typeof(p_points) <> 'array' THEN RAISE EXCEPTION 'Points du controle requis' USING ERRCODE = '22023'; END IF;
  FOR p IN SELECT * FROM public.points_controle_depart pc WHERE pc.actif AND public.point_controle_applicable(pc.types_vehicule, v_type) LOOP
    SELECT x INTO e FROM jsonb_array_elements(p_points) x WHERE x ->> 'point' = p.id::text LIMIT 1;
    IF e IS NULL OR (e ->> 'resultat') IS NULL OR (e ->> 'resultat') NOT IN ('conforme', 'non_conforme', 'sans_objet') THEN
      RAISE EXCEPTION 'Point « % » non renseigne', p.libelle USING ERRCODE = '22023';
    END IF;
    IF e ->> 'resultat' = 'non_conforme' THEN
      IF nullif(btrim(coalesce(e ->> 'observation', '')), '') IS NULL THEN
        RAISE EXCEPTION 'Point « % » non conforme : observation requise', p.libelle USING ERRCODE = '22023';
      END IF;
      IF p.bloquant THEN v_bloquant := true; ELSE v_reserve := true; END IF;
    END IF;
  END LOOP;
  v_res := CASE WHEN v_bloquant THEN 'non_conforme' WHEN v_reserve THEN 'reserves' ELSE 'conforme' END;
  INSERT INTO public.controles_depart (vehicle_id, driver_id, trip_id, effectue_le, compteur_km, resultat, note, saisi_par, source, appareil_id)
  VALUES (p_vehicle, p_driver, p_trip, p_date, p_km, v_res, nullif(btrim(coalesce(p_note, '')), ''), p_saisi_par, p_source, p_appareil)
  RETURNING id INTO v_id;
  INSERT INTO public.controles_depart_points (controle_id, point_id, libelle, bloquant, resultat, observation)
  SELECT v_id, pc.id, pc.libelle, pc.bloquant, j.x ->> 'resultat', nullif(btrim(coalesce(j.x ->> 'observation', '')), '')
    FROM public.points_controle_depart pc
    JOIN LATERAL (SELECT y FROM jsonb_array_elements(p_points) y WHERE y ->> 'point' = pc.id::text LIMIT 1) j(x) ON true
   WHERE pc.actif AND public.point_controle_applicable(pc.types_vehicule, v_type);
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.controle_depart_creer(uuid, jsonb, uuid, uuid, timestamptz, numeric, text, uuid, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.controle_depart_creer(uuid, jsonb, uuid, uuid, timestamptz, numeric, text, uuid, text, uuid) TO service_role;

-- Reprise de 20261120102000 : memes droits, perimetre et messages ; la regle passe par le coeur.
CREATE OR REPLACE FUNCTION public.enregistrer_controle_depart(
  p_vehicle uuid, p_points jsonb, p_driver uuid DEFAULT NULL, p_trip uuid DEFAULT NULL,
  p_date timestamptz DEFAULT now(), p_km numeric DEFAULT NULL, p_note text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT (public.has_module_write('trips') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur l''exploitation requis' USING ERRCODE = '42501';
  END IF;
  IF p_vehicle IS NULL OR NOT EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = p_vehicle) THEN
    RAISE EXCEPTION 'Engin requis' USING ERRCODE = '22023';
  END IF;
  IF NOT public.vehicule_permis(p_vehicle) THEN RAISE EXCEPTION 'Engin hors de votre perimetre' USING ERRCODE = '42501'; END IF;
  IF p_driver IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = p_driver) THEN
      RAISE EXCEPTION 'Chauffeur introuvable' USING ERRCODE = '22023';
    END IF;
    IF NOT public.site_permis((SELECT d.site_id FROM public.drivers d WHERE d.id = p_driver)) THEN
      RAISE EXCEPTION 'Chauffeur hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
  END IF;
  RETURN public.controle_depart_creer(p_vehicle, p_points, p_driver, p_trip, p_date, p_km, p_note, auth.uid(), 'bureau', NULL);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.enregistrer_controle_depart(uuid, jsonb, uuid, uuid, timestamptz, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.enregistrer_controle_depart(uuid, jsonb, uuid, uuid, timestamptz, numeric, text) TO authenticated;

-- 5. Tablette ---------------------------------------------------------------------------------------
INSERT INTO public.evenements_types (type, libelle, sources, module, gravite_defaut, qualification_requise, declarable_terrain, decision, declaration_libre) VALUES
  ('controle_depart', 'Controle avant depart saisi sur la tablette', ARRAY['chauffeur'], 'trips', 'information', false, true, 'D-217', false)
ON CONFLICT (type) DO UPDATE SET libelle = EXCLUDED.libelle, sources = EXCLUDED.sources, module = EXCLUDED.module,
  gravite_defaut = EXCLUDED.gravite_defaut, qualification_requise = EXCLUDED.qualification_requise,
  declarable_terrain = EXCLUDED.declarable_terrain, decision = EXCLUDED.decision, declaration_libre = EXCLUDED.declaration_libre;

-- Points applicables au camion (objets lus par la tablette), dans l'ordre de la liste.
CREATE OR REPLACE FUNCTION public.terrain_points_controle_depart(p_camion uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', pc.id, 'libelle', pc.libelle, 'categorie', pc.categorie,
                                               'bloquant', pc.bloquant, 'ordre', pc.ordre) ORDER BY pc.ordre, pc.libelle), '[]'::jsonb)
    FROM public.points_controle_depart pc
   WHERE pc.actif AND public.point_controle_applicable(pc.types_vehicule, (SELECT v.vehicle_type FROM public.vehicles v WHERE v.id = p_camion));
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_points_controle_depart(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_points_controle_depart(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.terrain_controle_depart_exige()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce((SELECT (s.value ->> 'value') = 'true' FROM public.settings s WHERE s.key = 'controle_depart_exige'), false);
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_controle_depart_exige() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_controle_depart_exige() TO service_role;

-- Enregistrement par la tablette : camion de l'association a l'heure de capture, chauffeur du
-- service ouvert, voyage affecte (ASSIGNED) du camion et du chauffeur s'il existe.
-- Rend { controle_id, evenement_id, resultat, deja_recu }.
CREATE OR REPLACE FUNCTION public.appareil_enregistrer_controle_depart(
  p_client_id uuid, p_capture_le timestamptz, p_points jsonb,
  p_compteur_km numeric DEFAULT NULL, p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_emetteur text := 'appareil:' || d.id::text;
  v_ev uuid; v_ctrl uuid; v_res text; v_camion uuid; v_site uuid; s public.services_appareil; v_trip uuid;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_nc integer;
BEGIN
  IF p_client_id IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : client_id requis' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.controle_depart.' || v_emetteur || '.' || p_client_id::text, 0));
  v_ev := public.terrain_saisie_existante(p_client_id, 'controle_depart');
  IF v_ev IS NOT NULL THEN
    SELECT e.source_id::uuid INTO v_ctrl FROM public.evenements_operationnels e WHERE e.id = v_ev;
    SELECT c.resultat INTO v_res FROM public.controles_depart c WHERE c.id = v_ctrl;
    RETURN jsonb_build_object('controle_id', v_ctrl, 'evenement_id', v_ev, 'resultat', v_res, 'deja_recu', true);
  END IF;
  IF p_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture requise' USING ERRCODE = '22023';
  END IF;
  IF p_capture_le > now() + make_interval(secs => public.gps_parametre('gps_tolerance_futur_secondes', 120)) THEN
    RAISE EXCEPTION 'corps_invalide : heure de capture dans le futur' USING ERRCODE = '22023';
  END IF;
  IF NOT public.terrain_nombre_fini(p_compteur_km) OR p_compteur_km < 0 THEN
    RAISE EXCEPTION 'valeur_invalide : compteur fini, positif ou nul' USING ERRCODE = '22023';
  END IF;
  IF v_note IS NOT NULL AND char_length(v_note) > 2000 THEN
    RAISE EXCEPTION 'corps_invalide : note de 2000 caracteres au plus' USING ERRCODE = '22023';
  END IF;
  IF p_points IS NULL OR jsonb_typeof(p_points) <> 'array' OR jsonb_array_length(p_points) > 200 THEN
    RAISE EXCEPTION 'corps_invalide : points du controle requis (tableau de 200 au plus)' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_points) x
              WHERE jsonb_typeof(x) <> 'object' OR char_length(coalesce(x ->> 'observation', '')) > 1000) THEN
    RAISE EXCEPTION 'corps_invalide : chaque point est un objet, observation de 1000 caracteres au plus' USING ERRCODE = '22023';
  END IF;

  v_camion := public.gps_camion_a(d.id, p_capture_le);
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion a l''heure de capture' USING ERRCODE = 'P0001';
  END IF;
  s := public.gps_service_appareil_a(d.id, p_capture_le);
  IF s.id IS NULL THEN
    RAISE EXCEPTION 'service_non_ouvert : aucun service chauffeur ouvert sur la tablette a l''heure de capture' USING ERRCODE = 'P0001';
  END IF;
  SELECT t.id, t.departure_site_id INTO v_trip, v_site FROM public.trips t
   WHERE t.id = public.terrain_voyage_engage(v_camion, s.driver_id) AND t.etat = 'ASSIGNED';
  IF v_site IS NULL THEN
    SELECT v.site_id INTO v_site FROM public.vehicles v WHERE v.id = v_camion;
  END IF;

  v_ctrl := public.controle_depart_creer(v_camion, p_points, s.driver_id, v_trip, p_capture_le, p_compteur_km,
    v_note, NULL, 'tablette', d.id);
  SELECT c.resultat INTO v_res FROM public.controles_depart c WHERE c.id = v_ctrl;
  SELECT count(*) INTO v_nc FROM public.controles_depart_points cp WHERE cp.controle_id = v_ctrl AND cp.resultat = 'non_conforme';

  INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, trip_id, service_id, appareil_id,
    site_id, description, donnees, capture_le, auteur, emetteur, client_id, statut, source_table, source_id)
  VALUES ('controle_depart', 'chauffeur',
    CASE v_res WHEN 'non_conforme' THEN 'elevee' WHEN 'reserves' THEN 'moyenne' ELSE 'information' END,
    'trips', v_camion, s.driver_id, v_trip, s.id, d.id, v_site, v_note,
    jsonb_build_object('controle_id', v_ctrl, 'resultat', v_res, 'points_non_conformes', v_nc),
    p_capture_le, NULL, v_emetteur, p_client_id::text, 'non_requise', 'controles_depart', v_ctrl::text)
  RETURNING id INTO v_ev;
  PERFORM public.evenement_journaliser(v_ev, 'creation', NULL,
    jsonb_build_object('type', 'controle_depart', 'source', 'chauffeur', 'appareil_id', d.id, 'vehicle_id', v_camion,
                       'controle_id', v_ctrl, 'resultat', v_res, 'capture_le', p_capture_le), NULL);
  UPDATE public.iot_devices SET derniere_communication = now() WHERE id = d.id;
  RETURN jsonb_build_object('controle_id', v_ctrl, 'evenement_id', v_ev, 'resultat', v_res, 'deja_recu', false);
END;
$$;
-- Aucun appel RPC direct : seulement par appareil_synchroniser (garde de version D-210, archive).
REVOKE EXECUTE ON FUNCTION public.appareil_enregistrer_controle_depart(uuid, timestamptz, jsonb, numeric, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.appareil_enregistrer_controle_depart(uuid, timestamptz, jsonb, numeric, text) TO service_role;
COMMENT ON FUNCTION public.appareil_enregistrer_controle_depart(uuid, timestamptz, jsonb, numeric, text) IS
  'D-217 : controle avant depart (D-054) du camion de la tablette, regle commune controle_depart_creer ; evenement controle_depart non_requise pour l''idempotence ; porte appareil_synchroniser seulement.';

INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision, emetteurs) VALUES
  ('appareil_enregistrer_controle_depart', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Controle avant depart du camion saisi sur la tablette (D-054) : resultat calcule par le serveur', 'D-217', ARRAY['appareil'])
ON CONFLICT (fonction) DO UPDATE SET famille = EXCLUDED.famille, regle_conflit = EXCLUDED.regle_conflit,
  codes_conflit = EXCLUDED.codes_conflit, description = EXCLUDED.description, decision = EXCLUDED.decision, emetteurs = EXCLUDED.emetteurs;

-- Lecture par jeton des points applicables au camion de la tablette.
CREATE OR REPLACE FUNCTION public.appareil_points_controle_depart()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_camion uuid := public.gps_camion_a(d.id, now());
  v public.vehicles;
BEGIN
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v FROM public.vehicles WHERE id = v_camion;
  RETURN jsonb_build_object(
    'serveur_le', now(),
    'vehicule', jsonb_build_object('id', v.id, 'immatriculation', v.registration, 'type', v.vehicle_type),
    'controle_depart_exige', public.terrain_controle_depart_exige(),
    'points', public.terrain_points_controle_depart(v_camion),
    'dernier_controle_du_jour', (SELECT jsonb_build_object('id', c.id, 'effectue_le', c.effectue_le, 'resultat', c.resultat, 'source', c.source)
                                   FROM public.controles_depart c
                                  WHERE c.vehicle_id = v_camion AND c.effectue_le::date = current_date
                                  ORDER BY c.effectue_le DESC, c.saisi_le DESC LIMIT 1));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_points_controle_depart() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.appareil_points_controle_depart() TO anon, authenticated, service_role;
COMMENT ON FUNCTION public.appareil_points_controle_depart() IS
  'D-217 : points de controle avant depart applicables au type du camion associe a la tablette, exigence au depart et dernier controle du jour ; jeton exige.';

-- Listes de la tablette : reprise de 20261222090000, trois champs ajoutes, aucun retire.
CREATE OR REPLACE FUNCTION public.appareil_listes_terrain()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_camion uuid := public.gps_camion_a(d.id, now());
  v public.vehicles;
BEGIN
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v FROM public.vehicles WHERE id = v_camion;
  RETURN jsonb_build_object(
    'serveur_le', now(),
    'vehicule', jsonb_build_object('id', v.id, 'immatriculation', v.registration, 'type', v.vehicle_type),
    'causes_immobilisation', (SELECT jsonb_agg(jsonb_build_object('code', c.code, 'libelle', c.libelle))
                                FROM public.terrain_causes_immobilisation() c),
    'unites_compteur', jsonb_build_array(jsonb_build_object('code', 'km', 'libelle', 'Kilometres'),
                                         jsonb_build_object('code', 'heure', 'libelle', 'Heures moteur')),
    'moments_releve', jsonb_build_array(jsonb_build_object('code', 'prise_de_poste', 'libelle', 'Prise de poste'),
                                        jsonb_build_object('code', 'fin_de_poste', 'libelle', 'Fin de poste'),
                                        jsonb_build_object('code', 'plein_carburant', 'libelle', 'Plein de carburant'),
                                        jsonb_build_object('code', 'autre', 'libelle', 'Autre')),
    'unites_poids', jsonb_build_array(jsonb_build_object('code', 't', 'libelle', 'Tonnes'),
                                      jsonb_build_object('code', 'kg', 'libelle', 'Kilogrammes')),
    'voyages', coalesce((SELECT jsonb_agg(jsonb_build_object('id', x.id, 'reference', x.reference, 'etat', x.etat,
                                                             'date_prevue', x.planned_date) ORDER BY x.created_at DESC)
                           FROM (SELECT tr.id, tr.reference, tr.etat, tr.planned_date, tr.created_at
                                   FROM public.trips tr
                                  WHERE tr.vehicle_id = v_camion AND tr.planned_date >= current_date - 1
                                  ORDER BY tr.created_at DESC NULLS LAST LIMIT 20) x), '[]'::jsonb),
    -- D-217 : controle avant depart hors ligne.
    'points_controle_depart', public.terrain_points_controle_depart(v_camion),
    'controle_depart_exige', public.terrain_controle_depart_exige());
END;
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_listes_terrain() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.appareil_listes_terrain() TO anon, authenticated, service_role;
COMMENT ON FUNCTION public.appareil_listes_terrain() IS
  'D-221, D-217 : listes de choix de la tablette (causes d''immobilisation, unites, moments, voyages recents, points de controle avant depart applicables au type du camion, exigence au depart), avec l''heure du serveur ; jeton exige.';

-- 6. FAV : reprise de 20261206100000 ; manquants = points applicables au type de l'engin ----------
CREATE OR REPLACE FUNCTION public.fiche_ecarts_controle_avant_depart(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; e jsonb; x record; p record; v_res text; v_quand timestamptz; v_ligne text; v_vus uuid[] := '{}'; v_point uuid;
  v_type text;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  e := public.fiche_entete_generique(f);
  SELECT v.vehicle_type INTO v_type FROM public.vehicles v WHERE v.id = f.vehicle_id;
  IF NOT EXISTS (SELECT 1 FROM public.points_controle_depart pc WHERE pc.actif AND public.point_controle_applicable(pc.types_vehicule, v_type)) THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('points_non_parametres', 'alerte',
      'Aucun point de controle parametre pour ce type d''engin : la validation sera refusee (l''administrateur definit la liste)', f.numero, NULL, NULL);
  END IF;
  BEGIN
    v_quand := public.fiche_instant_poste(f, e, 'heure');
    IF v_quand IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_absente', 'alerte', 'Heure du controle non saisie : la validation sera refusee',
        f.numero, NULL, NULL);
    END IF;
  EXCEPTION WHEN others THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_illisible', 'alerte', 'Heure du controle illisible (HH:MM)', f.numero, NULL, e ->> 'heure');
  END;
  FOR x IN SELECT y.rang, y.donnees FROM public.fiches_lignes_generiques y WHERE y.fiche_id = f.id ORDER BY y.rang LOOP
    v_ligne := 'ligne ' || x.rang;
    v_res := lower(coalesce(public.fiche_val_texte(x.donnees, 'resultat'), ''));
    v_point := NULL;
    SELECT pc.id INTO v_point FROM public.points_controle_depart pc
     WHERE pc.actif AND lower(btrim(pc.libelle)) = lower(coalesce(public.fiche_val_texte(x.donnees, 'point'), '')) ORDER BY pc.ordre LIMIT 1;
    IF v_res NOT IN ('conforme', 'non_conforme', 'sans_objet') THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('resultat_inconnu', 'alerte', 'Resultat attendu : conforme, non conforme ou sans objet',
        v_ligne, NULL, x.donnees ->> 'resultat');
    END IF;
    IF v_res = 'non_conforme' AND public.fiche_val_texte(x.donnees, 'observation') IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('observation_absente', 'alerte',
        'Point non conforme sans observation : la validation sera refusee', v_ligne, NULL, x.donnees ->> 'point');
    END IF;
    IF v_point IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('point_hors_liste', 'info',
        'Point absent de la liste parametree : garde dans la note du controle', v_ligne, NULL, x.donnees ->> 'point');
    ELSIF v_point = ANY (v_vus) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('point_en_double', 'alerte', 'Point porte deux fois : la validation sera refusee',
        v_ligne, NULL, x.donnees ->> 'point');
    ELSE
      v_vus := v_vus || v_point;
      IF v_res = 'non_conforme' AND EXISTS (SELECT 1 FROM public.points_controle_depart pc WHERE pc.id = v_point AND pc.bloquant) THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('point_bloquant_non_conforme', 'alerte',
          'Point bloquant non conforme : controle non conforme, depart a refuser', v_ligne, NULL, x.donnees ->> 'point');
      END IF;
    END IF;
  END LOOP;
  FOR p IN SELECT pc.id, pc.libelle FROM public.points_controle_depart pc
            WHERE pc.actif AND public.point_controle_applicable(pc.types_vehicule, v_type) AND pc.id <> ALL (v_vus)
            ORDER BY pc.ordre, pc.libelle LOOP
    INSERT INTO pg_temp.ecarts_fiche VALUES ('point_manquant', 'alerte', 'Point parametre absent de la fiche : la validation sera refusee',
      f.numero, p.libelle, NULL);
  END LOOP;
END;
$$;
