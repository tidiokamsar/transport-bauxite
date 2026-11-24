-- Parcours J1 de bout en bout contre une vraie base (lot T3, T3-12 / T3-13,
-- D-069 reponse 3). Execute par scripts/parcours-j1.sh dans le conteneur
-- jetable du rejeu, JAMAIS contre la production.
--
-- Chaque etape s'execute sous l'identite d'un compte de test (auth.users de
-- test, role reel de l'enum, jeton simule par request.jwt.claims comme dans
-- les tests pgTAP), en role `authenticated` : RLS, droits de module et
-- fonctions SECURITY DEFINER sont ceux de la production. Chaque etape est sa
-- propre transaction (rien n'est annule) ; un echec est consigne avec son
-- code et son message, et les etapes suivantes s'executent quand meme
-- (echec en cascade visible). Donnees de test isolees et etiquetees :
-- identifiants `00000000-0000-4000-b7a1-...` pour les comptes, references
-- prefixees `J1TEST-`, adresses `@exemple.invalid`.
--
-- Aucune ecriture directe dans une table metier : seuls les comptes de test
-- (equivalent de deploy/vps/creer-admin.sh, sans mot de passe) sont poses par
-- le superutilisateur. Tout le reste passe par les fonctions serveur.
\set ON_ERROR_STOP 0
\pset pager off
SET client_min_messages = warning;

CREATE TEMP TABLE etapes (n numeric PRIMARY KEY, etape text, acteur text, statut text, detail text, ms integer);
CREATE TEMP TABLE ctx (k text PRIMARY KEY, v text);
GRANT ALL ON etapes, ctx TO authenticated;

CREATE FUNCTION pg_temp.c(p_k text) RETURNS uuid LANGUAGE sql AS $$ SELECT v::uuid FROM pg_temp.ctx WHERE k = p_k $$;
CREATE FUNCTION pg_temp.poser(p_k text, p_v text) RETURNS void LANGUAGE sql AS $$
  INSERT INTO pg_temp.ctx VALUES (p_k, p_v) ON CONFLICT (k) DO UPDATE SET v = EXCLUDED.v $$;
-- Identite de session (non locale : une etape = une transaction).
CREATE FUNCTION pg_temp.qui(p_acteur text) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', (SELECT v FROM pg_temp.ctx WHERE k = 'u_' || p_acteur), false),
         set_config('request.jwt.claims', json_build_object('sub', (SELECT v FROM pg_temp.ctx WHERE k = 'u_' || p_acteur),
           'role', 'authenticated')::text, false),
         set_config('parcours.acteur', p_acteur, false);
$$;
CREATE FUNCTION pg_temp.ok(p_n numeric, p_etape text, p_detail text, p_t0 timestamptz) RETURNS void LANGUAGE sql AS $$
  INSERT INTO pg_temp.etapes VALUES (p_n, p_etape, current_setting('parcours.acteur', true), 'OK', p_detail,
    (extract(epoch FROM clock_timestamp() - p_t0) * 1000)::int) $$;
CREATE FUNCTION pg_temp.ko(p_n numeric, p_etape text, p_erreur text, p_t0 timestamptz) RETURNS void LANGUAGE sql AS $$
  INSERT INTO pg_temp.etapes VALUES (p_n, p_etape, current_setting('parcours.acteur', true), 'ECHEC', p_erreur,
    (extract(epoch FROM clock_timestamp() - p_t0) * 1000)::int) $$;
CREATE FUNCTION pg_temp.statut_rotations() RETURNS text LANGUAGE sql AS $$
  SELECT coalesce(string_agg(t.reference || '=' || s.statut_administratif
           || CASE WHEN cardinality(coalesce(s.pieces_manquantes, '{}')) > 0 THEN ' [manque : ' || array_to_string(s.pieces_manquantes, ', ') || ']' ELSE '' END,
           ' ; ' ORDER BY t.reference), 'aucune rotation lisible')
    FROM public.v_rotations_statut s JOIN public.trips t ON t.id = s.trip_id
   WHERE t.reference LIKE 'J1TEST-%' OR s.trip_id IN (pg_temp.c('voyage1'), pg_temp.c('voyage2')) $$;
CREATE FUNCTION pg_temp.file(p_objet text) RETURNS integer LANGUAGE sql AS $$
  SELECT count(*)::int FROM public.mes_validations() WHERE objet ILIKE p_objet $$;

-- 0. Comptes de test (equivalent de creer-admin.sh ; aucun mot de passe) -----
INSERT INTO pg_temp.ctx VALUES
  ('u_admin', '00000000-0000-4000-b7a1-000000000001'),
  ('u_admin2', '00000000-0000-4000-b7a1-000000000002'),
  ('u_dg', '00000000-0000-4000-b7a1-000000000003'),
  ('u_exploitation', '00000000-0000-4000-b7a1-000000000004'),
  ('u_pointeur', '00000000-0000-4000-b7a1-000000000005'),
  ('u_parc', '00000000-0000-4000-b7a1-000000000006'),
  ('u_contrats', '00000000-0000-4000-b7a1-000000000007'),
  ('u_comptable', '00000000-0000-4000-b7a1-000000000008');
INSERT INTO auth.users (id, email)
SELECT v::uuid, substr(k, 3) || '.j1test@exemple.invalid' FROM pg_temp.ctx WHERE k LIKE 'u\_%';
INSERT INTO public.profiles (id, role, full_name, status)
SELECT v::uuid, r::public.user_role, 'J1TEST ' || substr(k, 3), 'active'
  FROM pg_temp.ctx JOIN (VALUES ('u_admin', 'admin'), ('u_admin2', 'admin'), ('u_dg', 'director'),
    ('u_exploitation', 'operations_manager'), ('u_pointeur', 'logistician'), ('u_parc', 'fleet_manager'),
    ('u_contrats', 'contract_manager'), ('u_comptable', 'accountant')) AS x(cle, r) ON x.cle = k
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, full_name = EXCLUDED.full_name;
INSERT INTO pg_temp.etapes VALUES (0, 'Comptes de test (8 roles reels, sans mot de passe)', 'superutilisateur', 'OK',
  (SELECT string_agg(full_name || ':' || role, ', ' ORDER BY full_name) FROM public.profiles WHERE full_name LIKE 'J1TEST %'), 0);

-- 1. Referentiels par les fonctions serveur ----------------------------------
SELECT pg_temp.qui('admin'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM pg_temp.poser('site_mine', public.definir_site(NULL, '{"name":"J1TEST Mine","type":"mine"}'::jsonb)::text);
  PERFORM pg_temp.poser('site_port', public.definir_site(NULL, '{"name":"J1TEST Port CBG","type":"depot"}'::jsonb)::text);
  PERFORM pg_temp.ok(1.1, 'Sites (mine, port) : definir_site', 'deux sites crees', t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(1.1, 'Sites (mine, port) : definir_site', SQLSTATE || ' ' || SQLERRM, t0); END $$;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM pg_temp.poser('shift', public.definir_shift(NULL, 'j1test-jour', 'J1TEST Jour', '00:00', '23:59', 901)::text);
  PERFORM pg_temp.ok(1.2, 'Shift : definir_shift', 'shift J1TEST Jour', t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(1.2, 'Shift : definir_shift', SQLSTATE || ' ' || SQLERRM, t0); END $$;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM pg_temp.poser('camion', public.definir_vehicule(NULL, jsonb_build_object('registration', 'J1TEST-001', 'brand_model', 'Camion test',
    'capacity_tonnes', 45, 'vehicle_type', 'tipper', 'site_id', pg_temp.c('site_mine')))::text);
  PERFORM pg_temp.poser('chauffeur', public.definir_chauffeur(NULL, jsonb_build_object('name', 'J1TEST Chauffeur', 'license_number', 'J1TEST-P1',
    'license_category', 'C', 'license_expiry', (current_date + 365)::text, 'hire_date', (current_date - 365)::text, 'site_id', pg_temp.c('site_mine')))::text);
  PERFORM pg_temp.ok(1.3, 'Camion et chauffeur : definir_vehicule, definir_chauffeur', 'J1TEST-001, J1TEST Chauffeur', t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(1.3, 'Camion et chauffeur : definir_vehicule, definir_chauffeur', SQLSTATE || ' ' || SQLERRM, t0); END $$;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM pg_temp.poser('distance', public.definir_distance_reference(jsonb_build_object('site_depart_id', pg_temp.c('site_mine'),
    'site_arrivee_id', pg_temp.c('site_port'), 'distance_km', 50, 'source', 'J1TEST mesure d''essai'))::text);
  PERFORM pg_temp.ok(1.4, 'Distance de reference mine -> port : definir_distance_reference', '50 km (valeur d''essai)', t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(1.4, 'Distance de reference : definir_distance_reference', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;

SELECT pg_temp.qui('parc'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM pg_temp.poser('tare', public.proposer_tare(pg_temp.c('camion'), 15, NULL, NULL, 'J1TEST pesee a vide')::text);
  PERFORM pg_temp.ok(1.5, 'Tare de reference proposee : proposer_tare', '15 t', t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(1.5, 'Tare de reference proposee : proposer_tare', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;
SELECT pg_temp.qui('admin2'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM public.valider_tare(pg_temp.c('tare'), 'J1TEST validation par une seconde personne');
  PERFORM pg_temp.ok(1.6, 'Tare de reference validee par une autre personne : valider_tare', 'binome chef de parc / administrateur', t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(1.6, 'Tare validee : valider_tare', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;

SELECT pg_temp.qui('contrats'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM pg_temp.poser('contrat', public.definir_contrat(NULL, jsonb_build_object('reference', 'J1TEST-CBG', 'intitule', 'J1TEST transport CBG',
    'nature', 'client', 'contrepartie', 'CBG', 'devise', 'USD', 'delai_paiement_jours', 30, 'date_debut', date_trunc('year', current_date)::date::text))::text);
  PERFORM pg_temp.poser('version', public.definir_version_contrat(NULL, pg_temp.c('contrat'),
    jsonb_build_object('numero', 0, 'intitule', 'Initial', 'date_effet', date_trunc('year', current_date)::date::text))::text);
  PERFORM public.definir_tarif_contrat(NULL, pg_temp.c('version'), '{"libelle":"J1TEST transport bauxite","unite":"tonne","prix":5}'::jsonb);
  PERFORM public.changer_statut_contrat(pg_temp.c('contrat'), 'actif', 'J1TEST contrat d''essai active');
  PERFORM pg_temp.ok(1.7, 'Contrat CBG, version, tarif, activation', '5 USD / t (valeur d''essai)', t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(1.7, 'Contrat CBG : definir_contrat, version, tarif, activation', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;

-- 2. Planning et poste --------------------------------------------------------
SELECT pg_temp.qui('exploitation'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM pg_temp.poser('objectif', public.definir_objectif(current_date, pg_temp.c('site_mine'), pg_temp.c('shift'), 80, 2)::text);
  PERFORM pg_temp.ok(2.1, 'Objectif de production : definir_objectif', '80 t, 2 voyages', t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(2.1, 'Objectif de production : definir_objectif', SQLSTATE || ' ' || SQLERRM, t0); END $$;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); v uuid; BEGIN
  PERFORM pg_temp.poser('poste', public.planifier_poste(current_date, pg_temp.c('shift'), pg_temp.c('site_mine'), NULL, 'J1TEST consignes')::text);
  v := public.ouvrir_poste(current_date, pg_temp.c('shift'), pg_temp.c('site_mine'));
  PERFORM pg_temp.poser('membre_chauffeur', public.affecter_au_poste(pg_temp.c('poste'), pg_temp.c('chauffeur'), NULL)::text);
  PERFORM pg_temp.poser('membre_camion', public.affecter_au_poste(pg_temp.c('poste'), NULL, pg_temp.c('camion'))::text);
  PERFORM pg_temp.ok(2.2, 'Poste planifie, ouvert, camion et chauffeur affectes', 'ouvrir_poste rend ' || CASE WHEN v = pg_temp.c('poste') THEN 'le poste planifie' ELSE 'un autre poste' END
    || ' ; etat ' || (SELECT statut FROM public.postes WHERE id = pg_temp.c('poste')), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(2.2, 'Poste : planifier_poste, ouvrir_poste, affecter_au_poste', SQLSTATE || ' ' || SQLERRM, t0); END $$;

DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM public.pointer_presence(pg_temp.c('membre_chauffeur'), true);
  PERFORM public.pointer_presence(pg_temp.c('membre_camion'), true);
  PERFORM pg_temp.ok(2.3, 'Presence de l''equipe pointee : pointer_presence', (SELECT count(*) FILTER (WHERE present) || ' present(s) sur ' || count(*)
    FROM public.postes_equipe WHERE poste_id = pg_temp.c('poste')), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(2.3, 'Presence : pointer_presence', SQLSTATE || ' ' || SQLERRM, t0); END $$;

-- 3. Voyages et dispatch ------------------------------------------------------
DO $$ DECLARE t0 timestamptz := clock_timestamp(); i int; v uuid; BEGIN
  FOR i IN 1..2 LOOP
    v := public.creer_voyage(current_date, pg_temp.c('site_mine'), pg_temp.c('site_port'), NULL, NULL, NULL, NULL, pg_temp.c('shift'), 'J1TEST rotation ' || i);
    PERFORM pg_temp.poser('voyage' || i, v::text);
  END LOOP;
  PERFORM pg_temp.ok(3.1, 'Deux voyages crees : creer_voyage', (SELECT string_agg(reference || ':' || etat, ', ' ORDER BY reference) FROM public.trips
    WHERE id IN (pg_temp.c('voyage1'), pg_temp.c('voyage2'))), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(3.1, 'Voyages : creer_voyage', SQLSTATE || ' ' || SQLERRM, t0); END $$;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); i int; BEGIN
  FOR i IN 1..2 LOOP
    -- Porte de l'ecran Dispatch (affecter_voyage -> decider_affectation), version lue comme l'ecran.
    PERFORM public.affecter_voyage(pg_temp.c('voyage' || i), 'acceptee', pg_temp.c('camion'), pg_temp.c('chauffeur'), NULL,
      '{}'::jsonb, NULL, public.version_dispatch_voyage(pg_temp.c('voyage' || i)));
  END LOOP;
  PERFORM pg_temp.ok(3.2, 'Decision de dispatch (affectation acceptee) : affecter_voyage', (SELECT string_agg(reference || ':' || etat, ', ' ORDER BY reference) FROM public.trips
    WHERE id IN (pg_temp.c('voyage1'), pg_temp.c('voyage2'))), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(3.2, 'Dispatch : affecter_voyage', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;

-- 4. Fiche de rotation (FR) : preparation, impression, remise ------------------
SELECT pg_temp.qui('exploitation'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM pg_temp.poser('fr', public.creer_fiche('rotations', current_date, pg_temp.c('site_mine'), pg_temp.c('shift'), pg_temp.c('camion'),
    pg_temp.c('chauffeur'), NULL, pg_temp.c('poste'))::text);
  PERFORM public.changer_etat_fiche(pg_temp.c('fr'), 'a_imprimer');
  PERFORM public.enregistrer_impression_fiches(ARRAY[pg_temp.c('fr')]);
  PERFORM public.attribuer_fiches(ARRAY[pg_temp.c('fr')], 'J1TEST Pointeur', pg_temp.c('u_pointeur'));
  PERFORM pg_temp.poser('remise', public.remettre_fiches(ARRAY[pg_temp.c('fr')], 'J1TEST Pointeur', pg_temp.c('u_pointeur'), now(), NULL, 'Debut de poste')::text);
  PERFORM public.confirmer_remise(pg_temp.c('remise'), 'signature');
  PERFORM pg_temp.ok(4.1, 'FR creee, imprimee, remise au pointeur', (SELECT numero || ' ' || etat FROM public.fiches_terrain WHERE id = pg_temp.c('fr')), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(4.1, 'FR : creer_fiche, impression, remise', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;

-- 5. Cycle du voyage jusqu'a la livraison, ticket CBG ----------------------------
SELECT pg_temp.qui('pointeur'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); i int; e text; BEGIN
  FOR i IN 1..2 LOOP
    FOREACH e IN ARRAY ARRAY['AT_LOADING', 'LOADING', 'LOADED', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING'] LOOP
      PERFORM public.avancer_voyage(pg_temp.c('voyage' || i), e, clock_timestamp(), NULL, jsonb_build_object('fiche', 'J1TEST-FR'));
    END LOOP;
    PERFORM public.rattacher_ticket_cbg(pg_temp.c('voyage' || i), 'J1TEST-K' || i, 55 + i, 15, clock_timestamp(), 'J1TEST-BL-' || i, NULL);
    PERFORM public.avancer_voyage(pg_temp.c('voyage' || i), 'DELIVERED', clock_timestamp(), NULL, '{}'::jsonb);
  END LOOP;
  PERFORM pg_temp.ok(5.1, 'Voyages avances jusqu''a la livraison, ticket CBG rattache : avancer_voyage, rattacher_ticket_cbg',
    (SELECT string_agg(reference || ':' || etat, ', ' ORDER BY reference) FROM public.trips WHERE id IN (pg_temp.c('voyage1'), pg_temp.c('voyage2')))
    || ' | ' || pg_temp.statut_rotations(), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(5.1, 'Cycle du voyage : avancer_voyage, rattacher_ticket_cbg', SQLSTATE || ' ' || SQLERRM, t0); END $$;

-- 6. Releves kilometriques -------------------------------------------------------
DO $$ DECLARE t0 timestamptz := clock_timestamp(); i int; km numeric := 10000; d timestamptz; a timestamptz; l timestamptz; BEGIN
  FOR i IN 1..2 LOOP
    SELECT max(survenu_le) FILTER (WHERE etat_apres = 'IN_TRANSIT'), max(survenu_le) FILTER (WHERE etat_apres = 'AT_DESTINATION'),
           max(survenu_le) FILTER (WHERE etat_apres = 'DELIVERED')
      INTO d, a, l FROM public.trip_events WHERE trip_id = pg_temp.c('voyage' || i);
    PERFORM public.saisir_releve_compteur(pg_temp.c('camion'), pg_temp.c('voyage' || i), 'depart_charge', km, d, 'fiche', 'J1TEST-FR');
    PERFORM public.saisir_releve_compteur(pg_temp.c('camion'), pg_temp.c('voyage' || i), 'arrivee_depot', km + 51, a, 'fiche', 'J1TEST-FR');
    PERFORM public.saisir_releve_compteur(pg_temp.c('camion'), pg_temp.c('voyage' || i), 'fin_rotation', km + 100, l, 'fiche', 'J1TEST-FR');
    km := km + 100;
  END LOOP;
  PERFORM pg_temp.ok(6.1, 'Releves kilometriques (depart, arrivee, fin) : saisir_releve_compteur',
    (SELECT string_agg(t.reference || ' charge ' || m.mesure_charge_km || ' km, retour ' || m.mesure_retour_km || ' km', ' ; ' ORDER BY t.reference)
       FROM public.trips t, LATERAL public.mesures_voyage(t.id) m WHERE t.id IN (pg_temp.c('voyage1'), pg_temp.c('voyage2'))), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(6.1, 'Releves kilometriques : saisir_releve_compteur', SQLSTATE || ' ' || SQLERRM, t0); END $$;

-- 7. FR : retour, saisie des lignes, soumission -----------------------------------
DO $$ DECLARE t0 timestamptz := clock_timestamp(); i int; BEGIN
  PERFORM public.enregistrer_retour_fiches('J1TEST Pointeur', jsonb_build_array(jsonb_build_object('fiche_id', pg_temp.c('fr'), 'etat_retour', 'complete')),
    pg_temp.c('u_pointeur'));
  FOR i IN 1..2 LOOP
    PERFORM public.saisir_ligne_rotation(pg_temp.c('fr'), i, jsonb_build_object('trip_id', pg_temp.c('voyage' || i), 'ticket_cbg', 'J1TEST-K' || i,
      'km_depart', 10000 + (i - 1) * 100, 'km_arrivee', 10051 + (i - 1) * 100, 'observations', 'J1TEST'));
  END LOOP;
  PERFORM public.terminer_saisie_fiche(pg_temp.c('fr'), 'J1TEST fiche complete');
  PERFORM public.soumettre_fiche_controle(pg_temp.c('fr'));
  PERFORM pg_temp.ok(7.1, 'FR retournee, deux lignes saisies, soumise au controle', (SELECT etat FROM public.fiches_terrain WHERE id = pg_temp.c('fr')), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(7.1, 'FR : retour, saisir_ligne_rotation, soumission', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;

SELECT pg_temp.qui('exploitation'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); n int; f int; BEGIN
  f := pg_temp.file('%fiche%');
  n := public.controler_fiche(pg_temp.c('fr'));
  PERFORM public.valider_fiche(pg_temp.c('fr'), CASE WHEN n > 0 THEN 'J1TEST ecarts examines' END);
  PERFORM pg_temp.ok(7.2, 'FR controlee et validee par le chef d''exploitation (autre personne)', 'file de validation : ' || f || ' fiche(s) ; ecarts : ' || n
    || coalesce(' (' || (SELECT string_agg(DISTINCT code, ', ') FROM public.v_fiches_ecarts_courants WHERE fiche_id = pg_temp.c('fr')) || ')', '')
    || ' ; etat ' || (SELECT etat FROM public.fiches_terrain WHERE id = pg_temp.c('fr')), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(7.2, 'FR : controler_fiche, valider_fiche', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;

-- 7 bis. Fin de poste : cloture (separation : un autre que le cloturant valide) -----------------------
SELECT pg_temp.qui('exploitation'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); r jsonb; BEGIN
  r := public.cloturer_shift(pg_temp.c('poste'), 'J1TEST consignes de sortie', 'J1TEST rapport de poste', NULL,
    (SELECT version FROM public.postes WHERE id = pg_temp.c('poste')));
  PERFORM pg_temp.ok(7.3, 'Poste (shift) cloture : cloturer_shift', left(r::text, 300), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(7.3, 'Cloture du poste : cloturer_shift', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;
SELECT pg_temp.qui('dg'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM public.valider_cloture_poste(pg_temp.c('poste'));
  PERFORM pg_temp.ok(7.4, 'Cloture du poste validee par une autre personne : valider_cloture_poste',
    (SELECT statut FROM public.postes WHERE id = pg_temp.c('poste')), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(7.4, 'Validation de la cloture : valider_cloture_poste', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;

-- 8. Distances validees (separation : l'auteur des releves ne valide pas) -----------
-- Le chef de parc n'a pas le droit (ecriture contrats exigee, D-043) : constat
-- consigne, la validation est faite par le charge de contrats.
SELECT pg_temp.qui('parc'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM public.valider_distance_voyage(pg_temp.c('voyage1'), 51, 49);
  PERFORM pg_temp.ok(8.0, 'Constat : le chef de parc valide une distance', 'accepte', t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ok(8.0, 'Constat : le chef de parc ne valide pas les distances (droit contrats requis)', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;
SELECT pg_temp.qui('contrats'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); i int; BEGIN
  FOR i IN 1..2 LOOP
    PERFORM public.valider_distance_voyage(pg_temp.c('voyage' || i), 51, 49);
  END LOOP;
  PERFORM pg_temp.ok(8.1, 'Distances validees par le charge de contrats : valider_distance_voyage', pg_temp.statut_rotations(), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(8.1, 'Distances : valider_distance_voyage', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;

-- 9. Releve CBG d'essai, rapprochement ----------------------------------------------
SELECT pg_temp.qui('contrats'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); r jsonb; BEGIN
  r := public.importer_releve_cbg_v2('J1TEST-RELEVE', date_trunc('month', current_date)::date, current_date, pg_temp.c('site_port'),
    'j1test-releve.csv', encode(sha256('j1test-releve'::bytea), 'hex'),
    jsonb_build_array(
      jsonb_build_object('ticket', 'J1TEST-K1', 'date', current_date::text, 'immatriculation', 'J1TEST-001', 'net', '41'),
      jsonb_build_object('ticket', 'J1TEST-K2', 'date', current_date::text, 'immatriculation', 'J1TEST-001', 'net', '42')));
  PERFORM pg_temp.poser('releve', r ->> 'releve_id');
  PERFORM pg_temp.ok(9.1, 'Import du releve CBG d''essai : importer_releve_cbg_v2', r::text, t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(9.1, 'Import du releve CBG : importer_releve_cbg_v2', SQLSTATE || ' ' || SQLERRM, t0); END $$;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); d text; BEGIN
  SELECT string_agg(classe || '=' || nombre, ', ' ORDER BY classe) INTO d FROM public.rapprocher_pesees(pg_temp.c('releve'));
  PERFORM pg_temp.ok(9.2, 'Rapprochement des pesees : rapprocher_pesees', coalesce(d, 'aucune classe') || ' | ' || pg_temp.statut_rotations(), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(9.2, 'Rapprochement : rapprocher_pesees', SQLSTATE || ' ' || SQLERRM, t0); END $$;

-- 10. Reconciliation ------------------------------------------------------------------
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM pg_temp.poser('reco', public.ouvrir_reconciliation(pg_temp.c('contrat'), date_trunc('month', current_date)::date, current_date,
    'recu', 2, pg_temp.c('site_mine'), NULL)::text);
  PERFORM pg_temp.ok(10.1, 'Reconciliation ouverte : ouvrir_reconciliation', (SELECT string_agg(reference || ':' || tonnage_base || ':'
    || public.statut_ligne(decision, anomalies), ', ' ORDER BY reference) FROM public.reconciliation_lignes WHERE reconciliation_id = pg_temp.c('reco')), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(10.1, 'Reconciliation : ouvrir_reconciliation', SQLSTATE || ' ' || SQLERRM, t0); END $$;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); l record; BEGIN
  FOR l IN SELECT id FROM public.reconciliation_lignes WHERE reconciliation_id = pg_temp.c('reco') LOOP
    PERFORM public.decider_ligne_reconciliation(l.id, 'facturable', 'J1TEST net CBG concordant');
  END LOOP;
  PERFORM pg_temp.ok(10.2, 'Lignes decidees facturables (acceptation des voyages) : decider_ligne_reconciliation',
    (SELECT string_agg(reference || ':' || etat || ':' || accepted_tonnage, ', ' ORDER BY reference) FROM public.trips
      WHERE id IN (pg_temp.c('voyage1'), pg_temp.c('voyage2'))), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(10.2, 'Decision des lignes : decider_ligne_reconciliation', SQLSTATE || ' ' || SQLERRM, t0); END $$;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM public.cloturer_reconciliation(pg_temp.c('reco'));
  PERFORM pg_temp.ok(10.3, 'Reconciliation cloturee : cloturer_reconciliation', (SELECT statut || ', ' || tonnage_facturable || ' t, ' || voyages_facturables
    || ' voyages' FROM public.reconciliations WHERE id = pg_temp.c('reco')) || ' | ' || pg_temp.statut_rotations(), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(10.3, 'Cloture de la reconciliation : cloturer_reconciliation', SQLSTATE || ' ' || SQLERRM, t0); END $$;

-- 11. Facture : generation, visa (soumission), signature DG, emission --------------------
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM pg_temp.poser('facture', public.generer_facture(pg_temp.c('reco'), 0, 'J1TEST transport du mois')::text);
  PERFORM public.avancer_facture(pg_temp.c('facture'), 'soumettre');
  PERFORM pg_temp.ok(11.1, 'Facture generee et visee (soumise au DG) par le charge de contrats : generer_facture, avancer_facture soumettre',
    (SELECT statut || ', ' || montant_ht || ' ' || devise FROM public.factures WHERE id = pg_temp.c('facture')), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(11.1, 'Facture : generer_facture, soumettre', SQLSTATE || ' ' || SQLERRM, t0); END $$;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM public.avancer_facture(pg_temp.c('facture'), 'signer');
  PERFORM pg_temp.ko(11.2, 'Controle : le preparateur ne signe pas', 'signature acceptee pour le preparateur : separation non appliquee', t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ok(11.2, 'Controle : le preparateur ne peut pas signer (refus attendu)', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;
SELECT pg_temp.qui('dg'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); f int; BEGIN
  f := pg_temp.file('%factur%');
  PERFORM public.avancer_facture(pg_temp.c('facture'), 'signer');
  PERFORM pg_temp.ok(11.3, 'Facture signee par le Directeur General : avancer_facture signer', 'file du DG : ' || f || ' facture(s) a signer ; statut '
    || (SELECT statut FROM public.factures WHERE id = pg_temp.c('facture')), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(11.3, 'Signature DG : avancer_facture signer', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;
SELECT pg_temp.qui('contrats'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); BEGIN
  PERFORM public.avancer_facture(pg_temp.c('facture'), 'emettre');
  PERFORM pg_temp.ok(11.4, 'Facture emise (numero attribue) : avancer_facture emettre', (SELECT numero || ', emise le ' || date_emission || ', echeance '
    || coalesce(date_echeance::text, 'non calculee') FROM public.factures WHERE id = pg_temp.c('facture')), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(11.4, 'Emission : avancer_facture emettre', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;

-- 12. Encaissement ------------------------------------------------------------------------
SELECT pg_temp.qui('comptable'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); m numeric; BEGIN
  SELECT montant_ttc INTO m FROM public.factures WHERE id = pg_temp.c('facture');
  PERFORM public.enregistrer_encaissement(pg_temp.c('facture'), current_date, m, 'virement', 'J1TEST-VIR-1', 'Encaissement d''essai');
  PERFORM pg_temp.ok(12.1, 'Encaissement du montant total : enregistrer_encaissement', 'reste du : '
    || coalesce((SELECT reste::text FROM public.v_creances WHERE id = pg_temp.c('facture')), 'facture absente de v_creances'), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(12.1, 'Encaissement : enregistrer_encaissement', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;

-- 13. Cloture des rotations -----------------------------------------------------------------
SELECT pg_temp.qui('contrats'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); n int; f int; BEGIN
  f := pg_temp.file('%clôturer%');
  n := public.cloturer_rotations_facture(pg_temp.c('facture'), NULL);
  PERFORM pg_temp.ok(13.1, 'Rotations cloturees par la facture emise : cloturer_rotations_facture', 'proposees dans la file : ' || f || ' ; closes : ' || n
    || ' | ' || pg_temp.statut_rotations(), t0);
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(13.1, 'Cloture des rotations : cloturer_rotations_facture', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;

-- 14. Tracabilite : chaque ligne de facture remonte a ses voyages, releves et tickets ---------
-- Lu par le Directeur General (droits du lecteur, RLS).
SELECT pg_temp.qui('dg'); SET ROLE authenticated;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); n_lignes int; n_ko int; d text; BEGIN
  SELECT count(*) INTO n_lignes FROM public.facture_lignes WHERE facture_id = pg_temp.c('facture');
  -- Pour chaque voyage facture : ligne de reconciliation facturable, ticket CBG,
  -- ligne du releve officiel au meme net, releves de compteur, distance validee.
  SELECT count(*) FILTER (WHERE t.id IS NULL OR cl.id IS NULL OR coalesce(cl.net, cl.brut - cl.tare) <> rl.tonnage_base
                            OR NOT EXISTS (SELECT 1 FROM public.releves_compteur rc WHERE rc.trip_id = rl.trip_id)
                            OR NOT EXISTS (SELECT 1 FROM public.v_distances_voyage dv WHERE dv.trip_id = rl.trip_id AND dv.validee_charge_km IS NOT NULL)),
         string_agg(rl.reference || ' <- ticket ' || coalesce(t.ticket, 'ABSENT') || ', releve CBG net ' || coalesce(coalesce(cl.net, cl.brut - cl.tare)::text, 'ABSENT')
           || ', ' || (SELECT count(*) FROM public.releves_compteur rc WHERE rc.trip_id = rl.trip_id) || ' releves km', ' ; ' ORDER BY rl.reference)
    INTO n_ko, d
    FROM public.reconciliation_lignes rl
    JOIN public.factures f ON f.reconciliation_id = rl.reconciliation_id AND f.id = pg_temp.c('facture')
    LEFT JOIN public.tickets_pesee_cbg t ON t.trip_id = rl.trip_id AND upper(t.ticket) = upper(rl.ticket)
    LEFT JOIN public.releves_cbg_lignes cl ON cl.id = rl.releve_cbg_ligne_id
   WHERE public.statut_ligne(rl.decision, rl.anomalies) = 'facturable';
  IF n_lignes = 0 OR n_ko IS NULL OR n_ko > 0 THEN
    PERFORM pg_temp.ko(14.1, 'Tracabilite facture -> voyages, releves km, tickets, releve CBG', n_lignes || ' ligne(s) ; ' || coalesce(n_ko, -1)
      || ' voyage(s) sans preuve complete ; ' || coalesce(d, 'aucun voyage lisible'), t0);
  ELSE
    PERFORM pg_temp.ok(14.1, 'Tracabilite facture -> voyages, releves km, tickets, releve CBG', n_lignes || ' ligne(s) ; ' || d, t0);
  END IF;
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(14.1, 'Tracabilite', SQLSTATE || ' ' || SQLERRM, t0); END $$;
DO $$ DECLARE t0 timestamptz := clock_timestamp(); n int; BEGIN
  SELECT count(*) INTO n FROM public.facture_lignes l
   WHERE l.facture_id = pg_temp.c('facture')
     AND l.quantite IS DISTINCT FROM (SELECT sum(rl.tonnage_base) FROM public.reconciliation_lignes rl
       WHERE rl.reconciliation_id = (SELECT reconciliation_id FROM public.factures WHERE id = l.facture_id)
         AND public.statut_ligne(rl.decision, rl.anomalies) = 'facturable'
         AND public.version_contrat_applicable(pg_temp.c('contrat'), rl.date_voyage) = l.contrat_version_id);
  IF n = 0 THEN
    PERFORM pg_temp.ok(14.2, 'Quantite de chaque ligne = somme des voyages facturables de sa version', (SELECT string_agg(l.quantite || ' x ' || l.prix_unitaire
      || ' = ' || l.montant, ' ; ') FROM public.facture_lignes l WHERE l.facture_id = pg_temp.c('facture')), t0);
  ELSE
    PERFORM pg_temp.ko(14.2, 'Quantite de chaque ligne = somme des voyages facturables', n || ' ligne(s) incoherente(s)', t0);
  END IF;
EXCEPTION WHEN OTHERS THEN PERFORM pg_temp.ko(14.2, 'Quantites', SQLSTATE || ' ' || SQLERRM, t0); END $$;
RESET ROLE;

-- Rapport (lu par le script) -----------------------------------------------------------------
\pset format unaligned
\pset fieldsep '|'
\pset tuples_only on
\echo ===ETAPES===
SELECT n, statut, acteur, ms, etape, replace(coalesce(detail, ''), E'\n', ' ') FROM pg_temp.etapes ORDER BY n;
\echo ===FIN===
