-- Tests R1 du recentrage : disponibilite operationnelle calculee (D-277,
-- migration 20270117090000_r1_etat_operationnel) : neuf etats, heure et motif,
-- engin vendu, regle du pneu critique activee puis desactivee, controle de la
-- valeur du reglage, lecture (perimetre de site et droit de module), vues,
-- refus d'affectation (mise a jour et creation) et de depart (camion et engin
-- de chargement), saisie apres coup, ecriture sans compte, controles affiches
-- sur les faits, doubles affectations, retour a disponible apres levee.
-- Jeu isole (engins, comptes, droits et postes du test) ; les reglages lus et
-- les droits des comptes du test sont fixes dans le test ; fuseau UTC. Tout
-- est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SET LOCAL TimeZone = 'UTC';

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END,
           true);
$$;
CREATE FUNCTION pg_temp.etat(p_vehicle uuid) RETURNS text
LANGUAGE sql AS $$ SELECT e.etat FROM public.etat_operationnel_calcule(p_vehicle) e $$;

SELECT plan(55);

SELECT pg_temp.se_connecter(NULL);
-- Reglages lus par les gardes : fixes pour le test (annules a la fin).
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'controle_depart_exige';
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'pneu_blocage_affectation_actif';

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-9000-000000322a01', 'Site R1 A (test)', 'mine'),
  ('00000000-0000-4000-9000-000000322a02', 'Site R1 B (test)', 'mine');
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-9000-000000322e01', 'test_jour_r1', 'Jour R1', '06:00', '18:00', 322),
  ('00000000-0000-4000-9000-000000322e02', 'test_nuit_r1', 'Nuit R1', '18:00', '06:00', 323);
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000322b01', 'TEST-R1-B01', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000322a01'),
  ('00000000-0000-4000-9000-000000322b02', 'TEST-R1-B02', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000322a01'),
  ('00000000-0000-4000-9000-000000322b03', 'TEST-R1-B03', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000322a01'),
  ('00000000-0000-4000-9000-000000322b04', 'TEST-R1-B04', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000322a01'),
  ('00000000-0000-4000-9000-000000322b05', 'TEST-R1-B05', 'Test', 40, 'tipper', 'maintenance', '00000000-0000-4000-9000-000000322a01'),
  ('00000000-0000-4000-9000-000000322b06', 'TEST-R1-B06', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000322a01'),
  ('00000000-0000-4000-9000-000000322b07', 'TEST-R1-B07', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000322a01'),
  ('00000000-0000-4000-9000-000000322b08', 'TEST-R1-B08', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000322a01'),
  ('00000000-0000-4000-9000-000000322b09', 'TEST-R1-B09', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000322a01'),
  ('00000000-0000-4000-9000-000000322b0a', 'TEST-R1-B0A', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000322a01'),
  ('00000000-0000-4000-9000-000000322b0b', 'TEST-R1-B0B', 'Test', 0, 'loader', 'active', '00000000-0000-4000-9000-000000322a01'),
  ('00000000-0000-4000-9000-000000322b0c', 'TEST-R1-B0C', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000322a02'),
  ('00000000-0000-4000-9000-000000322b0d', 'TEST-R1-B0D', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000322a01'),
  ('00000000-0000-4000-9000-000000322b0e', 'TEST-R1-B0E', 'Test', 40, 'tipper', 'sold', '00000000-0000-4000-9000-000000322a01'),
  ('00000000-0000-4000-9000-000000322b0f', 'TEST-R1-B0F', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000322a01');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-9000-000000322c01', 'exploitation.global.r1@exemple.invalid'),
  ('00000000-0000-4000-9000-000000322c02', 'exploitation.site.r1@exemple.invalid'),
  ('00000000-0000-4000-9000-000000322c03', 'compta.site.r1@exemple.invalid'),
  ('00000000-0000-4000-9000-000000322c04', 'chauffeur.site.r1@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000322c01', 'operations_manager', 'Exploitation globale R1 (test)', 'active', NULL),
  ('00000000-0000-4000-9000-000000322c02', 'operations_manager', 'Exploitation site A R1 (test)', 'active', '00000000-0000-4000-9000-000000322a01'),
  ('00000000-0000-4000-9000-000000322c03', 'accountant', 'Comptable site A R1 (test)', 'active', '00000000-0000-4000-9000-000000322a01'),
  ('00000000-0000-4000-9000-000000322c04', 'driver', 'Chauffeur site A R1 (test)', 'active', '00000000-0000-4000-9000-000000322a01')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
-- Droits fixes par compte (D-036), independants de la matrice des roles.
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-9000-000000322c01', 'vehicles', 'ecriture'),
  ('00000000-0000-4000-9000-000000322c02', 'vehicles', 'lecture'),
  ('00000000-0000-4000-9000-000000322c03', 'vehicles', 'aucun'),
  ('00000000-0000-4000-9000-000000322c03', 'maintenance', 'aucun'),
  ('00000000-0000-4000-9000-000000322c03', 'contracts', 'aucun'),
  ('00000000-0000-4000-9000-000000322c03', 'costs', 'aucun'),
  ('00000000-0000-4000-9000-000000322c03', 'invoices', 'lecture'),
  ('00000000-0000-4000-9000-000000322c04', 'vehicles', 'aucun'),
  ('00000000-0000-4000-9000-000000322c04', 'contracts', 'aucun'),
  ('00000000-0000-4000-9000-000000322c04', 'invoices', 'aucun'),
  ('00000000-0000-4000-9000-000000322c04', 'costs', 'aucun')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date) VALUES
  ('00000000-0000-4000-9000-000000322d01', 'Chauffeur R1 un', 'TEST-R1-P1', 'C', '2099-01-01', '2020-01-01'),
  ('00000000-0000-4000-9000-000000322d02', 'Chauffeur R1 deux', 'TEST-R1-P2', 'C', '2099-01-01', '2020-01-01'),
  ('00000000-0000-4000-9000-000000322d03', 'Chauffeur R1 trois', 'TEST-R1-P3', 'C', '2099-01-01', '2020-01-01');

-- B01 : immobilisation ouverte, et aussi un defaut bloquant (masque par la priorite).
INSERT INTO public.immobilisations (vehicle_id, debut, cause, imputation, description) VALUES
  ('00000000-0000-4000-9000-000000322b01', '2001-03-01 08:00+00', 'panne', 'a_determiner', 'Panne R1');
-- B01, B02 (camions) et B0B (chargeuse) : point bloquant non conforme au controle avant depart.
INSERT INTO public.points_controle_depart (id, libelle, categorie, bloquant, ordre, actif) VALUES
  ('00000000-0000-4000-9000-000000322f01', 'Freins R1', 'freinage', true, 1, false);
INSERT INTO public.controles_depart (id, vehicle_id, effectue_le, resultat) VALUES
  ('00000000-0000-4000-9000-000000322901', '00000000-0000-4000-9000-000000322b02', '2001-03-02 06:00+00', 'non_conforme'),
  ('00000000-0000-4000-9000-000000322902', '00000000-0000-4000-9000-000000322b0b', '2001-03-02 06:00+00', 'non_conforme'),
  ('00000000-0000-4000-9000-000000322903', '00000000-0000-4000-9000-000000322b01', '2001-03-02 06:00+00', 'non_conforme');
INSERT INTO public.controles_depart_points (controle_id, point_id, libelle, bloquant, resultat, observation) VALUES
  ('00000000-0000-4000-9000-000000322901', '00000000-0000-4000-9000-000000322f01', 'Freins R1', true, 'non_conforme', 'Freins inefficaces'),
  ('00000000-0000-4000-9000-000000322902', '00000000-0000-4000-9000-000000322f01', 'Freins R1', true, 'non_conforme', 'Freins inefficaces'),
  ('00000000-0000-4000-9000-000000322903', '00000000-0000-4000-9000-000000322f01', 'Freins R1', true, 'non_conforme', 'Freins inefficaces');
-- B03 : pneu monte avec defaut critique ouvert.
INSERT INTO public.tires (id, tire_number, brand, model, status, site_id, vehicle_id, "position") VALUES
  ('00000000-0000-4000-9000-000000322701', 'TEST-R1-PN1', 'Test', 'Test', 'active', '00000000-0000-4000-9000-000000322a01',
   '00000000-0000-4000-9000-000000322b03', 'E1-G');
INSERT INTO public.pneus_operations (id, tire_id, type, effectue_le) VALUES
  ('00000000-0000-4000-9000-000000322801', '00000000-0000-4000-9000-000000322701', 'inspection', '2001-03-03 07:00+00');
INSERT INTO public.pneus_inspections (operation_id, tire_id, nature, inspecte_le, defaut_critique) VALUES
  ('00000000-0000-4000-9000-000000322801', '00000000-0000-4000-9000-000000322701', 'observation', '2001-03-03 07:00+00', true);
-- B04 : deux rotations physiques ouvertes, sans depart journalise (une ancienne interrompue, une en route).
-- B07 : une rotation en route, partie a une heure connue.
-- B09 : voyage affecte non engage pour aujourd'hui ; B0A : voyage affecte ancien (hors fenetre),
--       avec la chargeuse B0B ; B0D : voyage affecte a J+7.
-- B02 : voyage affecte pour le test du depart ; T00, T02 : voyages a affecter ; T01 : voyage passe a affecter.
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, loader_vehicle_id, driver_id, departure_site_id, etat) VALUES
  ('00000000-0000-4000-9000-000000322641', 'TEST-R1-T41', '2001-03-01', '00000000-0000-4000-9000-000000322b04', NULL, NULL, '00000000-0000-4000-9000-000000322a01', 'INTERRUPTED'),
  ('00000000-0000-4000-9000-000000322642', 'TEST-R1-T42', current_date, '00000000-0000-4000-9000-000000322b04', NULL, NULL, '00000000-0000-4000-9000-000000322a01', 'IN_TRANSIT'),
  ('00000000-0000-4000-9000-000000322671', 'TEST-R1-T71', current_date, '00000000-0000-4000-9000-000000322b07', NULL, '00000000-0000-4000-9000-000000322d02', '00000000-0000-4000-9000-000000322a01', 'IN_TRANSIT'),
  ('00000000-0000-4000-9000-000000322691', 'TEST-R1-T91', current_date, '00000000-0000-4000-9000-000000322b09', NULL, NULL, '00000000-0000-4000-9000-000000322a01', 'ASSIGNED'),
  ('00000000-0000-4000-9000-0000003226a1', 'TEST-R1-TA1', '2001-03-01', '00000000-0000-4000-9000-000000322b0a', '00000000-0000-4000-9000-000000322b0b', NULL, '00000000-0000-4000-9000-000000322a01', 'ASSIGNED'),
  ('00000000-0000-4000-9000-0000003226b1', 'TEST-R1-TB1', current_date + 7, '00000000-0000-4000-9000-000000322b0d', NULL, NULL, '00000000-0000-4000-9000-000000322a01', 'ASSIGNED'),
  ('00000000-0000-4000-9000-0000003226d1', 'TEST-R1-TD1', current_date, '00000000-0000-4000-9000-000000322b02', NULL, NULL, '00000000-0000-4000-9000-000000322a01', 'ASSIGNED'),
  ('00000000-0000-4000-9000-000000322600', 'TEST-R1-T00', current_date, NULL, NULL, NULL, '00000000-0000-4000-9000-000000322a01', 'PLANNED'),
  ('00000000-0000-4000-9000-000000322601', 'TEST-R1-T01', '2001-03-10', NULL, NULL, NULL, '00000000-0000-4000-9000-000000322a01', 'PLANNED'),
  ('00000000-0000-4000-9000-000000322602', 'TEST-R1-T02', current_date, NULL, NULL, NULL, '00000000-0000-4000-9000-000000322a01', 'PLANNED');
INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, origine) VALUES
  ('00000000-0000-4000-9000-000000322671', 'ASSIGNED', 'AT_LOADING', '2001-03-04 06:30+00', 'declare');
-- B06 : arret declare ouvert.
INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, site_id, capture_le, emetteur, client_id, statut, donnees) VALUES
  ('arret_debut', 'chauffeur', 'information', 'trips', '00000000-0000-4000-9000-000000322b06', '00000000-0000-4000-9000-000000322a01',
   '2001-03-05 09:00+00', 'test:r1', 'r1-arret-1', 'a_qualifier', '{"code": "AT-PES"}');
-- B08 : dans l'equipe d'un poste ouvert (site A) ; D01 y est inscrit. Poste du site B, meme shift.
-- B0F : dans l'equipe d'un poste demarre (en_cours), autre shift du site A.
INSERT INTO public.postes (id, date_poste, shift_id, site_id, statut, ouvert_le) VALUES
  ('00000000-0000-4000-9000-000000322501', current_date, '00000000-0000-4000-9000-000000322e01', '00000000-0000-4000-9000-000000322a01', 'ouvert', '2001-03-06 06:00+00'),
  ('00000000-0000-4000-9000-000000322502', current_date, '00000000-0000-4000-9000-000000322e01', '00000000-0000-4000-9000-000000322a02', 'ouvert', '2001-03-06 06:00+00'),
  ('00000000-0000-4000-9000-000000322503', current_date, '00000000-0000-4000-9000-000000322e02', '00000000-0000-4000-9000-000000322a01', 'en_cours', '2001-03-06 18:00+00');
INSERT INTO public.postes_equipe (poste_id, driver_id, vehicle_id) VALUES
  ('00000000-0000-4000-9000-000000322501', '00000000-0000-4000-9000-000000322d01', '00000000-0000-4000-9000-000000322b08'),
  ('00000000-0000-4000-9000-000000322503', NULL, '00000000-0000-4000-9000-000000322b0f');
-- Derniere position de B01 (reprise, sans appareil).
INSERT INTO public.positions_gps (client_id, vehicle_id, latitude, longitude, source, qualite, capture_le) VALUES
  ('00000000-0000-4000-9000-000000322111', '00000000-0000-4000-9000-000000322b01', 10.9, -13.9, 'reprise', 'bonne', now());

-- 1-4. Socle : regles internes, lecture exposee, reglage installe et valeur controlee.
SELECT ok(NOT has_function_privilege('authenticated', 'public.etat_operationnel_calcule(uuid)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.etat_operationnel_calcule(uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.blocage_hse(uuid)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.blocage_hse(uuid)', 'EXECUTE'),
  'regle et faits internes : aucun appel direct par un compte');
SELECT ok(has_function_privilege('authenticated', 'public.etat_operationnel_engin(uuid)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.etat_operationnel_engin(uuid)', 'EXECUTE'),
  'lecture de l''etat : comptes seulement');
SELECT ok(EXISTS (SELECT 1 FROM public.settings WHERE key = 'pneu_blocage_affectation_actif' AND category = 'pneus'),
  'reglage pneu_blocage_affectation_actif installe dans le parametrage des pneus');
SELECT throws_ok($$UPDATE public.settings SET value = jsonb_set(value, '{value}', '"oui"') WHERE key = 'pneu_blocage_affectation_actif'$$,
  '22023', 'Reglage pneu_blocage_affectation_actif : valeur true ou false attendue',
  'valeur du reglage controlee (true ou false)');

-- 5-6. Defauts ouverts par le controle (D-232) : prealable des tests HSE.
SELECT is((SELECT count(*)::int FROM public.defauts_vehicule
            WHERE vehicle_id IN ('00000000-0000-4000-9000-000000322b02', '00000000-0000-4000-9000-000000322b0b')
              AND statut = 'ouvert' AND bloquant), 2, 'deux defauts bloquants ouverts par le controle avant depart');
SELECT is(public.reglage_pneu_actif('pneu_blocage_affectation_actif'), false, 'regle du pneu critique desactivee pour commencer');

-- 7-22. Les neuf etats, dans l'ordre de priorite, avec heure et motif ; engin vendu.
SELECT is((SELECT row(e.etat, e.depuis, e.motif)::text FROM public.etat_operationnel_calcule('00000000-0000-4000-9000-000000322b01') e),
  row('immobilise', '2001-03-01 08:00+00'::timestamptz, 'immobilisation')::text,
  'immobilise : depuis le debut de l''immobilisation (prime sur le defaut bloquant)');
SELECT is((SELECT row(e.etat, e.motif)::text FROM public.etat_operationnel_calcule('00000000-0000-4000-9000-000000322b02') e),
  row('bloque_hse', 'defaut_bloquant')::text, 'bloque HSE : defaut bloquant ouvert, malgre le voyage affecte');
SELECT is(pg_temp.etat('00000000-0000-4000-9000-000000322b03'), 'disponible', 'pneu critique, regle desactivee : disponible');
SELECT is((SELECT row(e.etat, e.depuis, e.motif)::text FROM public.etat_operationnel_calcule('00000000-0000-4000-9000-000000322b04') e),
  row('inconnu', NULL::timestamptz, 'rotations_multiples')::text,
  'inconnu : deux rotations physiques ouvertes (l''ancienne compte) ; sans depart journalise, aucune heure inventee');
SELECT is((SELECT row(e.etat, e.motif)::text FROM public.etat_operationnel_calcule('00000000-0000-4000-9000-000000322b05') e),
  row('indisponible', 'statut_flotte')::text, 'indisponible : statut maintenance sans immobilisation ouverte');
SELECT is((SELECT row(e.etat, e.depuis, e.motif)::text FROM public.etat_operationnel_calcule('00000000-0000-4000-9000-000000322b06') e),
  row('en_attente', '2001-03-05 09:00+00'::timestamptz, 'arret')::text, 'en attente : arret declare ouvert, depuis sa capture');
SELECT is((SELECT row(e.etat, e.depuis, e.motif)::text FROM public.etat_operationnel_calcule('00000000-0000-4000-9000-000000322b07') e),
  row('en_rotation', '2001-03-04 06:30+00'::timestamptz, 'rotation')::text, 'en rotation : depuis le depart (passage au chargement)');
SELECT is((SELECT row(e.etat, e.depuis, e.motif)::text FROM public.etat_operationnel_calcule('00000000-0000-4000-9000-000000322b08') e),
  row('en_poste', '2001-03-06 06:00+00'::timestamptz, 'poste')::text, 'en poste : equipe d''un poste ouvert, depuis l''ouverture');
SELECT is((SELECT row(e.etat, e.depuis)::text FROM public.etat_operationnel_calcule('00000000-0000-4000-9000-000000322b0f') e),
  row('en_poste', '2001-03-06 18:00+00'::timestamptz)::text, 'en poste : equipe d''un poste demarre (en_cours)');
SELECT is((SELECT row(e.etat, e.motif)::text FROM public.etat_operationnel_calcule('00000000-0000-4000-9000-000000322b09') e),
  row('preaffecte', 'voyage_affecte')::text, 'preaffecte : voyage affecte non engage pour aujourd''hui');
SELECT is(pg_temp.etat('00000000-0000-4000-9000-000000322b0a'), 'disponible', 'disponible : un voyage affecte ancien ne compte pas');
SELECT is(pg_temp.etat('00000000-0000-4000-9000-000000322b0d'), 'disponible', 'disponible : un voyage affecte a J+7 ne compte pas encore');
UPDATE public.trips SET planned_date = current_date + 1 WHERE id = '00000000-0000-4000-9000-0000003226b1';
SELECT is(pg_temp.etat('00000000-0000-4000-9000-000000322b0d'), 'preaffecte', 'preaffecte : voyage affecte pour demain (a partir de la veille)');
SELECT is(pg_temp.etat('00000000-0000-4000-9000-000000322b0c'), 'disponible', 'disponible : engin sans fait ouvert');
UPDATE public.vehicles SET status = NULL WHERE id = '00000000-0000-4000-9000-000000322b0c';
SELECT is((SELECT row(e.etat, e.motif)::text FROM public.etat_operationnel_calcule('00000000-0000-4000-9000-000000322b0c') e),
  row('inconnu', 'statut_absent')::text, 'inconnu : statut administratif absent');
SELECT is((SELECT row(e.etat, e.motif)::text FROM public.etat_operationnel_calcule('00000000-0000-4000-9000-000000322b0e') e),
  row('indisponible', 'hors_flotte')::text, 'engin vendu : hors flotte');

-- 23-24. Regle du pneu critique activee : bloque HSE, puis desactivee : disponible.
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"true"') WHERE key = 'pneu_blocage_affectation_actif';
SELECT is((SELECT row(e.etat, e.depuis, e.motif)::text FROM public.etat_operationnel_calcule('00000000-0000-4000-9000-000000322b03') e),
  row('bloque_hse', '2001-03-03 07:00+00'::timestamptz, 'pneu_critique')::text, 'regle active : pneu critique monte = bloque HSE');
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'pneu_blocage_affectation_actif';
SELECT is(pg_temp.etat('00000000-0000-4000-9000-000000322b03'), 'disponible', 'regle desactivee : le pneu ne bloque plus');

-- 25-30. Lecture : perimetre de site, droit de module, vues, details soumis a la RLS de leur table.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000322c02');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.etat_operationnel_engin('00000000-0000-4000-9000-000000322b0c')), 0,
  'exploitation du site A : aucun etat pour l''engin du site B');
SELECT is((SELECT etat FROM public.etat_operationnel_engin('00000000-0000-4000-9000-000000322b01')), 'immobilise',
  'exploitation du site A : etat de l''engin de son site');
SELECT is((SELECT row(etat_operationnel, statut_flotte)::text FROM public.v_dernieres_positions
            WHERE vehicle_id = '00000000-0000-4000-9000-000000322b01'),
  row('immobilise', 'active')::text, 'dernieres positions : etat calcule, statut administratif dans statut_flotte');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000322c04');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.etat_operationnel_engin('00000000-0000-4000-9000-000000322b01')), 0,
  'compte du site sans droit de lecture des engins : aucun etat');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000322c03');
SET LOCAL ROLE authenticated;
SELECT is((SELECT row(etat_operationnel, etat_motif, immobilisation_cause IS NULL, immobilisation_id IS NULL)::text
             FROM public.v_etats_flotte WHERE vehicle_id = '00000000-0000-4000-9000-000000322b01'),
  row('immobilise', 'immobilisation', true, true)::text,
  'lecteur des factures : etat juste (immobilise, plus « disponible »), sans la cause ni l''immobilisation (RLS)');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000322c01');
SET LOCAL ROLE authenticated;
SELECT is((SELECT row((SELECT etat_operationnel FROM public.v_etats_flotte WHERE vehicle_id = '00000000-0000-4000-9000-000000322b0c'),
                      (SELECT count(*)::int FROM public.v_etats_flotte WHERE vehicle_id = '00000000-0000-4000-9000-000000322b0e'))::text),
  row('inconnu', 0)::text, 'etats de flotte : statut absent affiche inconnu, engin vendu exclu');
RESET ROLE;

-- 31-41. Refus d'affectation (garde_dispatch_disponibilite, ecriture avec un compte).
SELECT throws_ok($$UPDATE public.trips SET vehicle_id = '00000000-0000-4000-9000-000000322b02' WHERE id = '00000000-0000-4000-9000-000000322600'$$,
  '22023', 'Camion bloque HSE (defaut_bloquant) : affectation refusee ; lever le defaut ou remettre le pneu en service',
  'affectation refusee : camion bloque HSE');
SELECT throws_ok($$INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, etat)
                   VALUES ('00000000-0000-4000-9000-000000322603', 'TEST-R1-T03', current_date, '00000000-0000-4000-9000-000000322b02',
                           '00000000-0000-4000-9000-000000322a01', 'PLANNED')$$,
  '22023', 'Camion bloque HSE (defaut_bloquant) : affectation refusee ; lever le defaut ou remettre le pneu en service',
  'creation refusee : camion bloque HSE');
SELECT throws_ok($$UPDATE public.trips SET vehicle_id = '00000000-0000-4000-9000-000000322b0c' WHERE id = '00000000-0000-4000-9000-000000322600'$$,
  '22023', 'Etat du camion inconnu (statut_absent) : affectation refusee ; renseigner le statut du camion',
  'affectation refusee : statut du camion absent');
SELECT pg_temp.se_connecter(NULL);
UPDATE public.vehicles SET status = 'active' WHERE id = '00000000-0000-4000-9000-000000322b0c';
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000322c01');
SELECT lives_ok($$UPDATE public.trips SET vehicle_id = '00000000-0000-4000-9000-000000322b04' WHERE id = '00000000-0000-4000-9000-000000322600'$$,
  'rotations multiples : affichees inconnu, non refusees (meme chauffeur, D-087)');
SELECT throws_ok($$UPDATE public.trips SET loader_vehicle_id = '00000000-0000-4000-9000-000000322b0b' WHERE id = '00000000-0000-4000-9000-000000322600'$$,
  '22023', 'Engin de chargement bloque HSE (defaut_bloquant) : affectation refusee',
  'affectation refusee : engin de chargement bloque HSE');
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"true"') WHERE key = 'pneu_blocage_affectation_actif';
SELECT throws_ok($$UPDATE public.trips SET vehicle_id = '00000000-0000-4000-9000-000000322b03' WHERE id = '00000000-0000-4000-9000-000000322600'$$,
  '22023', 'Camion bloque HSE (pneu_critique) : affectation refusee ; lever le defaut ou remettre le pneu en service',
  'regle active : affectation refusee pour pneu critique');
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'pneu_blocage_affectation_actif';
SELECT lives_ok($$UPDATE public.trips SET vehicle_id = '00000000-0000-4000-9000-000000322b03' WHERE id = '00000000-0000-4000-9000-000000322600'$$,
  'regle desactivee : affectation du camion au pneu critique acceptee');
SELECT lives_ok($$UPDATE public.trips SET vehicle_id = '00000000-0000-4000-9000-000000322b06' WHERE id = '00000000-0000-4000-9000-000000322600'$$,
  'en attente (arret ouvert) : non bloquant a l''affectation');
SELECT throws_ok($$UPDATE public.trips SET vehicle_id = '00000000-0000-4000-9000-000000322b01' WHERE id = '00000000-0000-4000-9000-000000322600'$$,
  '22023', 'Camion immobilise (panne) : affectation refusee', 'immobilise : toujours refuse (D-087)');
SELECT lives_ok($$UPDATE public.trips SET vehicle_id = '00000000-0000-4000-9000-000000322b02' WHERE id = '00000000-0000-4000-9000-000000322601'$$,
  'voyage passe saisi apres coup : non juge sur l''etat courant');
SELECT pg_temp.se_connecter(NULL);
SELECT lives_ok($$UPDATE public.trips SET vehicle_id = '00000000-0000-4000-9000-000000322b02' WHERE id = '00000000-0000-4000-9000-000000322602'$$,
  'ecriture sans compte (reprise, purge) : aucun refus D-277');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000322c01');

-- 42-48. Controles affiches au Dispatch, lus sur les faits, bornes au perimetre.
SELECT is((SELECT row(ok, bloquant)::text FROM public.controles_avant_affectation('00000000-0000-4000-9000-000000322600',
             '00000000-0000-4000-9000-000000322b02', NULL, '00000000-0000-4000-9000-000000322b0b') WHERE code = 'hse_bloquant'),
  row(false, true)::text, 'controle hse_bloquant : non satisfait et bloquant');
SELECT is((SELECT ok FROM public.controles_avant_affectation('00000000-0000-4000-9000-000000322600',
             '00000000-0000-4000-9000-000000322b01', NULL, NULL) WHERE code = 'hse_bloquant'),
  false, 'controle hse_bloquant sur les faits : defaut d''un camion immobilise signale');
SELECT is((SELECT row(ok, bloquant)::text FROM public.controles_avant_affectation('00000000-0000-4000-9000-000000322600',
             '00000000-0000-4000-9000-000000322b04', NULL, NULL) WHERE code = 'etat_connu'),
  row(false, false)::text, 'controle etat_connu : rotations multiples signalees, non bloquant');
SELECT is((SELECT row(ok, bloquant)::text FROM public.controles_avant_affectation('00000000-0000-4000-9000-000000322600',
             '00000000-0000-4000-9000-000000322b06', NULL, NULL) WHERE code = 'arret_ouvert'),
  row(false, false)::text, 'controle arret_ouvert : signale, non bloquant');
SELECT is((SELECT count(*)::int FROM public.controles_avant_affectation('00000000-0000-4000-9000-000000322600',
             '00000000-0000-4000-9000-000000322b0a', NULL, NULL) WHERE code IN ('hse_bloquant', 'etat_connu', 'arret_ouvert') AND ok), 3,
  'engin sans fait ouvert : les trois controles sont satisfaits');
SELECT is((SELECT row(ok, bloquant)::text FROM public.controles_avant_affectation('00000000-0000-4000-9000-000000322601',
             '00000000-0000-4000-9000-000000322b02', NULL, NULL) WHERE code = 'hse_bloquant'),
  row(false, false)::text, 'voyage passe saisi apres coup : blocage HSE signale sans bloquer (comme la garde)');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000322c02');
SELECT is((SELECT count(*)::int FROM public.controles_avant_affectation('00000000-0000-4000-9000-000000322600',
             '00000000-0000-4000-9000-000000322b0c', NULL, NULL)), 0,
  'controles : aucun resultat pour un engin hors du perimetre de l''appelant');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000322c01');

-- 49-51. Refus au depart (garde_depart_ressources, D-142), juge a l'heure du depart saisie.
SELECT throws_ok($$INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, origine)
                   VALUES ('00000000-0000-4000-9000-0000003226d1', 'ASSIGNED', 'AT_LOADING', now(), 'declare')$$,
  '22023', 'Depart refuse : camion TEST-R1-B02 bloque HSE (defaut_bloquant) : reaffecter le voyage depuis le Dispatch, ou lever le blocage',
  'depart refuse : camion bloque HSE');
SELECT throws_ok($$INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, origine)
                   VALUES ('00000000-0000-4000-9000-0000003226a1', 'ASSIGNED', 'AT_LOADING', now(), 'declare')$$,
  '22023', 'Depart refuse : engin de chargement TEST-R1-B0B bloque HSE (defaut_bloquant) : reaffecter le voyage depuis le Dispatch',
  'depart refuse : engin de chargement bloque HSE');
SELECT lives_ok($$INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, origine)
                  VALUES ('00000000-0000-4000-9000-0000003226d1', 'ASSIGNED', 'AT_LOADING', '2001-03-01 10:00+00', 'declare')$$,
  'depart saisi apres coup, anterieur au constat du defaut : accepte');

-- 52-53. Doubles affectations incompatibles (gardes existantes, D-087 et postes).
SELECT throws_ok($$UPDATE public.trips SET vehicle_id = '00000000-0000-4000-9000-000000322b07', driver_id = '00000000-0000-4000-9000-000000322d03'
                    WHERE id = '00000000-0000-4000-9000-000000322600'$$,
  '22023', 'Camion engage sur un autre voyage avec un autre chauffeur', 'double affectation : camion deja en rotation avec un autre chauffeur');
SELECT throws_ok($$SELECT public.affecter_au_poste('00000000-0000-4000-9000-000000322502', '00000000-0000-4000-9000-000000322d01', NULL)$$,
  '22023', 'Chauffeur deja affecte a un autre poste du meme shift', 'double affectation : chauffeur deja dans un autre poste du meme shift');

-- 54-55. La levee reste une decision ; apres elle, l'engin redevient disponible.
SELECT lives_ok($$SELECT public.lever_defaut_vehicule(
                    (SELECT d.id FROM public.defauts_vehicule d
                      WHERE d.vehicle_id = '00000000-0000-4000-9000-000000322b0b' AND d.statut = 'ouvert'),
                    'Freins repares et verifies', NULL)$$,
  'levee motivee du defaut de la chargeuse par un compte habilite');
SELECT is(pg_temp.etat('00000000-0000-4000-9000-000000322b0b'), 'disponible', 'apres la levee : chargeuse disponible');

SELECT * FROM finish();
ROLLBACK;
