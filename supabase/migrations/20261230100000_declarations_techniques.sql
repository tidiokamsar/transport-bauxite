/*
  # Declarations techniques detaillees du chauffeur et leur routage (D-216, lot M3)

  Existant verifie avant creation (cartographie, CDC 33) :
  - catalogue `evenements_types` (20261203110000, complete par 20261212120000,
    20261222090000, 20261226090000) : `panne`, `accident`, `anomalie`,
    `probleme_chargement`, `observation` sont les types libres de la tablette ;
    les saisies structurees D-221 et D-213 (ticket, compteur, carburant,
    immobilisation_debut/fin, etape_voyage) ont leurs fonctions propres ;
  - `declarer_evenement_terrain` (20261203110000, seule definition) : porte de
    la tablette (jeton X-SIGTB-Jeton exige, `gps_appareil_requete`) ; liste de
    types FERMEE codee dans la fonction (panne, accident, anomalie,
    probleme_chargement, observation, plus pause et arrivee). Inscrite dans
    `sync_operations_autorisees` pour les emetteurs appareil ET compte, mais
    inutilisable par un compte : sans jeton elle refuse (28000) et elle n'a pas
    de parametre camion ;
  - centre de controle : `dossier_ouvrir_evenement` (derniere definition
    20261226090000) ouvre un dossier par evenement a qualifier selon
    `regle_controle_pour` ; destinataires = `regles_controle.roles_destinataires`
    (comptes actifs des roles dans le perimetre du site, `centre_destinataires`) ;
    notification dans l'application par `centre_notifier` (20261205090000).
    Regles existantes deja conformes a la decision du proprietaire : `panne`
    (operations_manager, maintenance_chief), `accident` (operations_manager,
    director), `anomalie` (operations_manager). Aucune regle pour
    `immobilisation_debut` (repli : operations_manager seul).

  Ce lot :
  1. Catalogue : colonne `declaration_libre` (type accepte par la declaration
     libre, tablette ou compte) ; huit types ajoutes (probleme_freinage,
     probleme_direction, probleme_pneumatique, probleme_electrique,
     probleme_moteur, fuite, anomalie_securite, immobilisation_signalee) ;
     `panne` libelle « Panne mecanique », `anomalie` libelle « Autre anomalie ».
     Codes existants inchanges (APK 0.2.0 et 0.3.0).
  2. `declarer_evenement_terrain` reprise de 20261203110000, signature et
     droits inchanges : la liste fermee devient la liste du catalogue
     (`declaration_libre`), pause et arrivee comme avant.
  3. `declarer_evenement_compte` : la meme declaration par un compte connecte
     (telephone, PWA), camion choisi dans le perimetre du compte, chauffeur
     du compte s'il en a un ; evenement a qualifier, aucune ecriture metier.
     Liste blanche hors ligne : emetteur compte.
  4. Routage (decision du proprietaire du 2026-11-24) par `regles_controle` :
     mecanique, freins, direction, moteur, electrique, fuite -> maintenance_chief
     et operations_manager ; pneu -> fleet_manager et maintenance_chief ;
     accident, securite -> operations_manager et director ; immobilisation
     (signalee et debut D-221) -> operations_manager, maintenance_chief et
     fleet_manager ; autre anomalie -> operations_manager. Delais et escalade :
     reglage par priorite D-161 ; priorite par type proposee (a_confirmer).

  Une declaration reste un evenement a qualifier (D-159) : aucune
  immobilisation, aucun ordre de travail, aucun incident n'est cree.
  Additive et idempotente (rejouee deux fois).
*/

-- 1. Catalogue ----------------------------------------------------------------------------------
ALTER TABLE public.evenements_types ADD COLUMN IF NOT EXISTS declaration_libre boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN public.evenements_types.declaration_libre IS
  'D-216 : type accepte par la declaration libre (declarer_evenement_terrain pour la tablette, declarer_evenement_compte pour un compte). Les saisies structurees (D-221, D-213) gardent leurs fonctions propres.';

INSERT INTO public.evenements_types (type, libelle, sources, module, gravite_defaut, qualification_requise, declarable_terrain, decision, declaration_libre) VALUES
  ('panne', 'Panne mecanique', ARRAY['chauffeur'], 'maintenance', 'elevee', true, true, 'D-159', true),
  ('accident', 'Accident declare', ARRAY['chauffeur'], 'trips', 'critique', true, true, 'D-159', true),
  ('anomalie', 'Autre anomalie', ARRAY['chauffeur'], 'trips', 'moyenne', true, true, 'D-159', true),
  ('probleme_chargement', 'Probleme de chargement', ARRAY['chauffeur'], 'trips', 'moyenne', true, true, 'D-159', true),
  ('observation', 'Observation', ARRAY['chauffeur'], 'trips', 'information', true, true, 'D-159', true),
  ('probleme_freinage', 'Probleme de freinage', ARRAY['chauffeur'], 'maintenance', 'critique', true, true, 'D-216', true),
  ('probleme_direction', 'Probleme de direction', ARRAY['chauffeur'], 'maintenance', 'critique', true, true, 'D-216', true),
  ('probleme_pneumatique', 'Probleme de pneumatique', ARRAY['chauffeur'], 'maintenance', 'moyenne', true, true, 'D-216', true),
  ('probleme_electrique', 'Probleme electrique', ARRAY['chauffeur'], 'maintenance', 'moyenne', true, true, 'D-216', true),
  ('probleme_moteur', 'Probleme moteur', ARRAY['chauffeur'], 'maintenance', 'elevee', true, true, 'D-216', true),
  ('fuite', 'Fuite (huile, carburant, liquide)', ARRAY['chauffeur'], 'maintenance', 'elevee', true, true, 'D-216', true),
  ('anomalie_securite', 'Anomalie de securite', ARRAY['chauffeur'], 'trips', 'elevee', true, true, 'D-216', true),
  ('immobilisation_signalee', 'Immobilisation signalee', ARRAY['chauffeur'], 'maintenance', 'elevee', true, true, 'D-216', true)
ON CONFLICT (type) DO UPDATE SET libelle = EXCLUDED.libelle, sources = EXCLUDED.sources, module = EXCLUDED.module,
  gravite_defaut = EXCLUDED.gravite_defaut, qualification_requise = EXCLUDED.qualification_requise,
  declarable_terrain = EXCLUDED.declarable_terrain, declaration_libre = EXCLUDED.declaration_libre;
-- `decision` des types existants conservee (D-159) ; nouveaux types : D-216.

-- 2. Declaration de la tablette : reprise de 20261203110000 (seule definition) ;
-- seul change le controle du type (catalogue au lieu de la liste fermee).
CREATE OR REPLACE FUNCTION public.declarer_evenement_terrain(
  p_client_id uuid, p_type text, p_capture_le timestamptz,
  p_description text DEFAULT NULL, p_phase text DEFAULT NULL, p_gravite text DEFAULT NULL,
  p_latitude double precision DEFAULT NULL, p_longitude double precision DEFAULT NULL, p_precision_m numeric DEFAULT NULL,
  p_position_capture_le timestamptz DEFAULT NULL, p_trip_id uuid DEFAULT NULL, p_driver_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_type text; t public.evenements_types; v_emetteur text; v_id uuid; v_camion uuid; v_site uuid;
  s public.services_appareil; v_trip uuid; v_donnees jsonb := '{}'::jsonb; v_incoherences text[] := '{}';
  v_desc text := nullif(btrim(coalesce(p_description, '')), ''); v_gravite text := nullif(lower(btrim(coalesce(p_gravite, ''))), '');
BEGIN
  IF p_client_id IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : client_id requis' USING ERRCODE = '22023';
  END IF;
  v_emetteur := 'appareil:' || d.id::text;
  SELECT e.id INTO v_id FROM public.evenements_operationnels e WHERE e.emetteur = v_emetteur AND e.client_id = p_client_id::text;
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;

  v_type := lower(btrim(coalesce(p_type, '')));
  IF v_type = 'pause' THEN
    IF p_phase IS NULL OR lower(p_phase) NOT IN ('debut', 'fin') THEN
      RAISE EXCEPTION 'parametre_manquant : phase debut ou fin requise pour une pause' USING ERRCODE = '22023';
    END IF;
    v_type := 'pause_' || lower(p_phase);
  ELSIF p_phase IS NOT NULL THEN
    RAISE EXCEPTION 'corps_invalide : phase reservee a la pause' USING ERRCODE = '22023';
  ELSIF v_type = 'arrivee' THEN
    v_type := 'arrivee_declaree';
  ELSIF NOT EXISTS (SELECT 1 FROM public.evenements_types x WHERE x.type = v_type AND x.declaration_libre) THEN
    -- D-216 : types de la declaration libre lus au catalogue.
    RAISE EXCEPTION 'corps_invalide : type de declaration inconnu (%)', p_type USING ERRCODE = '22023';
  END IF;
  SELECT * INTO t FROM public.evenements_types WHERE type = v_type AND declarable_terrain;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'corps_invalide : type non declarable (%)', v_type USING ERRCODE = '22023';
  END IF;
  IF p_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture requise' USING ERRCODE = '22023';
  END IF;
  IF p_capture_le > now() + make_interval(secs => public.gps_parametre('gps_tolerance_futur_secondes', 120)) THEN
    RAISE EXCEPTION 'corps_invalide : heure de capture dans le futur' USING ERRCODE = '22023';
  END IF;
  IF v_gravite IS NOT NULL AND v_gravite NOT IN ('information', 'moyenne', 'elevee', 'critique') THEN
    RAISE EXCEPTION 'corps_invalide : gravite inconnue (%)', p_gravite USING ERRCODE = '22023';
  END IF;
  IF v_desc IS NOT NULL AND char_length(v_desc) > 2000 THEN
    RAISE EXCEPTION 'corps_invalide : description de 2000 caracteres au plus' USING ERRCODE = '22023';
  END IF;
  IF v_type IN ('observation', 'anomalie') AND v_desc IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : description requise pour une %', v_type USING ERRCODE = '22023';
  END IF;
  IF (p_latitude IS NULL) <> (p_longitude IS NULL) OR abs(p_latitude) > 90 OR abs(p_longitude) > 180 THEN
    RAISE EXCEPTION 'coordonnees_invalides : latitude et longitude ensemble, dans leurs bornes' USING ERRCODE = '22023';
  END IF;
  IF p_latitude IS NOT NULL AND p_position_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture de la position requise avec la position' USING ERRCODE = '22023';
  END IF;
  IF p_precision_m IS NOT NULL AND p_precision_m < 0 THEN
    RAISE EXCEPTION 'corps_invalide : precision negative' USING ERRCODE = '22023';
  END IF;

  v_camion := public.gps_camion_a(d.id, p_capture_le);
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion a l''heure de capture' USING ERRCODE = 'P0001';
  END IF;
  SELECT site_id INTO v_site FROM public.vehicles WHERE id = v_camion;
  s := public.gps_service_appareil_a(d.id, p_capture_le);
  IF p_driver_id IS NOT NULL AND p_driver_id IS DISTINCT FROM s.driver_id THEN
    v_donnees := v_donnees || jsonb_build_object('chauffeur_declare', p_driver_id);
    v_incoherences := array_append(v_incoherences, CASE WHEN s.id IS NULL THEN 'aucun_service_a_la_capture' ELSE 'chauffeur_different_du_service' END);
  END IF;
  IF p_trip_id IS NOT NULL THEN
    SELECT tr.id INTO v_trip FROM public.trips tr WHERE tr.id = p_trip_id AND tr.vehicle_id = v_camion;
    IF v_trip IS NULL THEN
      v_donnees := v_donnees || jsonb_build_object('voyage_declare', p_trip_id);
      v_incoherences := array_append(v_incoherences, 'voyage_hors_camion');
    END IF;
  END IF;
  IF p_phase IS NOT NULL THEN v_donnees := v_donnees || jsonb_build_object('phase', lower(p_phase)); END IF;
  IF v_gravite IS NOT NULL THEN v_donnees := v_donnees || jsonb_build_object('gravite_proposee', v_gravite); END IF;
  IF cardinality(v_incoherences) > 0 THEN v_donnees := v_donnees || jsonb_build_object('incoherences', to_jsonb(v_incoherences)); END IF;

  INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, trip_id, service_id, appareil_id,
    site_id, description, donnees, latitude, longitude, precision_m, position_capture_le, capture_le, auteur, emetteur, client_id, statut)
  VALUES (v_type, 'chauffeur', coalesce(v_gravite, t.gravite_defaut), t.module, v_camion, s.driver_id, v_trip, s.id, d.id,
    v_site, v_desc, v_donnees, p_latitude, p_longitude, p_precision_m,
    CASE WHEN p_latitude IS NOT NULL THEN p_position_capture_le END, p_capture_le, auth.uid(), v_emetteur, p_client_id::text,
    CASE WHEN t.qualification_requise THEN 'a_qualifier' ELSE 'non_requise' END)
  ON CONFLICT (emetteur, client_id) WHERE client_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    SELECT e.id INTO v_id FROM public.evenements_operationnels e WHERE e.emetteur = v_emetteur AND e.client_id = p_client_id::text;
    RETURN v_id;
  END IF;
  PERFORM public.evenement_journaliser(v_id, 'creation', NULL,
    jsonb_build_object('type', v_type, 'source', 'chauffeur', 'appareil_id', d.id, 'vehicle_id', v_camion, 'capture_le', p_capture_le), NULL);
  UPDATE public.iot_devices SET derniere_communication = now() WHERE id = d.id;
  RETURN v_id;
END;
$$;
-- Droits inchanges (20261203110000).
REVOKE EXECUTE ON FUNCTION public.declarer_evenement_terrain(uuid, text, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.declarer_evenement_terrain(uuid, text, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid) TO anon, authenticated, service_role;

-- 3. Declaration par un compte (telephone, PWA) ----------------------------------------------
-- Compte actif, droit de lecture des evenements du type (comme leur lecture,
-- evenement_lisible), camion dans le perimetre du compte (site et camion).
-- Chauffeur = fiche chauffeur liee au compte (drivers.profile_id), sinon aucun.
-- Voyage declare d'un autre camion : conserve dans `donnees`, jamais substitue.
-- Idempotence (emetteur compte:<uid>, client_id). Aucune operation metier.
CREATE OR REPLACE FUNCTION public.declarer_evenement_compte(
  p_client_id uuid, p_type text, p_vehicle_id uuid, p_capture_le timestamptz,
  p_description text DEFAULT NULL, p_gravite text DEFAULT NULL,
  p_latitude double precision DEFAULT NULL, p_longitude double precision DEFAULT NULL, p_precision_m numeric DEFAULT NULL,
  p_position_capture_le timestamptz DEFAULT NULL, p_trip_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid(); v_type text := lower(btrim(coalesce(p_type, ''))); t public.evenements_types;
  v_emetteur text; v_id uuid; v_site uuid; v_driver uuid; v_trip uuid;
  v_donnees jsonb := jsonb_build_object('emetteur_type', 'compte'); v_incoherences text[] := '{}';
  v_desc text := nullif(btrim(coalesce(p_description, '')), ''); v_gravite text := nullif(lower(btrim(coalesce(p_gravite, ''))), '');
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = v_uid AND pr.status = 'active') THEN
    RAISE EXCEPTION 'Compte actif requis' USING ERRCODE = '42501';
  END IF;
  IF p_client_id IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : client_id requis' USING ERRCODE = '22023';
  END IF;
  v_emetteur := 'compte:' || v_uid::text;
  SELECT e.id INTO v_id FROM public.evenements_operationnels e WHERE e.emetteur = v_emetteur AND e.client_id = p_client_id::text;
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;

  SELECT * INTO t FROM public.evenements_types x WHERE x.type = v_type AND x.declarable_terrain AND x.declaration_libre;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'corps_invalide : type de declaration inconnu (%)', p_type USING ERRCODE = '22023';
  END IF;
  IF NOT (public.is_admin() OR public.has_module_view('trips') OR public.has_module_view(t.module)) THEN
    RAISE EXCEPTION 'Droit de lecture du module % ou de l''exploitation requis pour declarer', t.module USING ERRCODE = '42501';
  END IF;
  IF p_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture requise' USING ERRCODE = '22023';
  END IF;
  IF p_capture_le > now() + make_interval(secs => public.gps_parametre('gps_tolerance_futur_secondes', 120)) THEN
    RAISE EXCEPTION 'corps_invalide : heure de capture dans le futur' USING ERRCODE = '22023';
  END IF;
  IF v_gravite IS NOT NULL AND v_gravite NOT IN ('information', 'moyenne', 'elevee', 'critique') THEN
    RAISE EXCEPTION 'corps_invalide : gravite inconnue (%)', p_gravite USING ERRCODE = '22023';
  END IF;
  IF v_desc IS NOT NULL AND char_length(v_desc) > 2000 THEN
    RAISE EXCEPTION 'corps_invalide : description de 2000 caracteres au plus' USING ERRCODE = '22023';
  END IF;
  IF v_type IN ('observation', 'anomalie') AND v_desc IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : description requise pour une %', v_type USING ERRCODE = '22023';
  END IF;
  IF (p_latitude IS NULL) <> (p_longitude IS NULL) OR abs(p_latitude) > 90 OR abs(p_longitude) > 180 THEN
    RAISE EXCEPTION 'coordonnees_invalides : latitude et longitude ensemble, dans leurs bornes' USING ERRCODE = '22023';
  END IF;
  IF p_latitude IS NOT NULL AND p_position_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture de la position requise avec la position' USING ERRCODE = '22023';
  END IF;
  IF NOT public.terrain_nombre_fini(p_precision_m) OR (p_precision_m IS NOT NULL AND p_precision_m < 0) THEN
    RAISE EXCEPTION 'corps_invalide : precision negative ou non finie' USING ERRCODE = '22023';
  END IF;

  IF p_vehicle_id IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : camion requis' USING ERRCODE = '22023';
  END IF;
  SELECT v.site_id INTO v_site FROM public.vehicles v WHERE v.id = p_vehicle_id;
  -- Camion inconnu et camion hors perimetre : meme message (pas de sonde).
  IF NOT FOUND OR NOT public.site_permis(v_site) OR NOT public.vehicule_permis(p_vehicle_id) THEN
    RAISE EXCEPTION 'Camion introuvable dans votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  SELECT dr.id INTO v_driver FROM public.drivers dr WHERE dr.profile_id = v_uid ORDER BY dr.id LIMIT 1;
  IF p_trip_id IS NOT NULL THEN
    SELECT tr.id INTO v_trip FROM public.trips tr WHERE tr.id = p_trip_id AND tr.vehicle_id = p_vehicle_id;
    IF v_trip IS NULL THEN
      v_donnees := v_donnees || jsonb_build_object('voyage_declare', p_trip_id);
      v_incoherences := array_append(v_incoherences, 'voyage_hors_camion');
    END IF;
  END IF;
  IF v_gravite IS NOT NULL THEN v_donnees := v_donnees || jsonb_build_object('gravite_proposee', v_gravite); END IF;
  IF cardinality(v_incoherences) > 0 THEN v_donnees := v_donnees || jsonb_build_object('incoherences', to_jsonb(v_incoherences)); END IF;

  INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, trip_id, service_id, appareil_id,
    site_id, description, donnees, latitude, longitude, precision_m, position_capture_le, capture_le, auteur, emetteur, client_id, statut)
  VALUES (v_type, 'chauffeur', coalesce(v_gravite, t.gravite_defaut), t.module, p_vehicle_id, v_driver, v_trip, NULL, NULL,
    v_site, v_desc, v_donnees, p_latitude, p_longitude, p_precision_m,
    CASE WHEN p_latitude IS NOT NULL THEN p_position_capture_le END, p_capture_le, v_uid, v_emetteur, p_client_id::text,
    CASE WHEN t.qualification_requise THEN 'a_qualifier' ELSE 'non_requise' END)
  ON CONFLICT (emetteur, client_id) WHERE client_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    SELECT e.id INTO v_id FROM public.evenements_operationnels e WHERE e.emetteur = v_emetteur AND e.client_id = p_client_id::text;
    RETURN v_id;
  END IF;
  PERFORM public.evenement_journaliser(v_id, 'creation', NULL,
    jsonb_build_object('type', v_type, 'source', 'chauffeur', 'emetteur_type', 'compte', 'vehicle_id', p_vehicle_id, 'capture_le', p_capture_le), NULL);
  RETURN v_id;
END;
$$;
COMMENT ON FUNCTION public.declarer_evenement_compte(uuid, text, uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid) IS
  'D-216 : declaration terrain par un compte connecte (types declaration_libre), evenement a qualifier (D-159) ; aucune immobilisation, ordre de travail ni incident cree.';
REVOKE EXECUTE ON FUNCTION public.declarer_evenement_compte(uuid, text, uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.declarer_evenement_compte(uuid, text, uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid) TO authenticated, service_role;

INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision, emetteurs) VALUES
  ('declarer_evenement_compte', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Declaration terrain par un compte (panne, freinage, direction, pneumatique, electrique, moteur, fuite, securite, accident, immobilisation signalee, autre anomalie) : evenement a qualifier', 'D-216', ARRAY['compte'])
ON CONFLICT (fonction) DO UPDATE SET famille = EXCLUDED.famille, regle_conflit = EXCLUDED.regle_conflit,
  codes_conflit = EXCLUDED.codes_conflit, description = EXCLUDED.description, decision = EXCLUDED.decision, emetteurs = EXCLUDED.emetteurs;

-- 4. Routage par le centre de controle (decision du proprietaire du 2026-11-24) ----------------
-- Destinataires decides ; delais, escalade et validation : reglage de la priorite (D-161) ;
-- priorite par type proposee, a confirmer. Regles existantes (panne, accident, anomalie)
-- deja conformes : non modifiees. Une regle modifiee depuis par l'administrateur n'est
-- jamais ecrasee (ON CONFLICT DO NOTHING).
INSERT INTO public.regles_controle (code, libelle, origine, type_evenement, source, priorite, ouvrir_dossier, roles_destinataires,
  delai_prise_en_charge_minutes, escalade_roles, escalade_delai_minutes, validation_requise, separation_resolution_validation,
  a_confirmer, decision)
SELECT r.code, r.libelle, 'evenement', r.code, NULL, r.priorite, true, r.roles,
       p.delai_prise_en_charge_minutes, p.escalade_roles, p.escalade_delai_minutes, p.validation_tiers, p.validation_tiers,
       true, 'D-216'
  FROM (VALUES
    ('probleme_freinage', 'Probleme de freinage', 'critique', ARRAY['maintenance_chief', 'operations_manager']),
    ('probleme_direction', 'Probleme de direction', 'critique', ARRAY['maintenance_chief', 'operations_manager']),
    ('probleme_moteur', 'Probleme moteur', 'elevee', ARRAY['maintenance_chief', 'operations_manager']),
    ('probleme_electrique', 'Probleme electrique', 'moyenne', ARRAY['maintenance_chief', 'operations_manager']),
    ('fuite', 'Fuite', 'elevee', ARRAY['maintenance_chief', 'operations_manager']),
    ('probleme_pneumatique', 'Probleme de pneumatique', 'moyenne', ARRAY['fleet_manager', 'maintenance_chief']),
    ('anomalie_securite', 'Anomalie de securite', 'elevee', ARRAY['operations_manager', 'director']),
    ('immobilisation_signalee', 'Immobilisation signalee', 'elevee', ARRAY['operations_manager', 'maintenance_chief', 'fleet_manager']),
    ('immobilisation_debut', 'Debut d''immobilisation declare', 'elevee', ARRAY['operations_manager', 'maintenance_chief', 'fleet_manager'])
  ) AS r(code, libelle, priorite, roles)
  JOIN public.centre_controle_priorites p ON p.priorite = r.priorite
ON CONFLICT (code) DO NOTHING;
