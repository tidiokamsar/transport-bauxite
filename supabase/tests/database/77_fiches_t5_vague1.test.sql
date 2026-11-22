-- Tests (D-104, T5 vague 1) : FIMM, FRET, FM, FSEC, FACC, FINC, FENV
-- deviennent des fiches du cycle, chacune rattachee a sa fonction metier
-- existante (D-025 immobilisations, D-049 interventions loueur, D-054
-- incidents HSE). Depuis D-170 (regle D-138), la saisie range les lignes et
-- l'objet metier n'est cree qu'a la validation par une autre personne ; la
-- sync mobile accepte le point d'entree. Tout est annule en fin de transaction.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END,
           true);
$$;

SELECT plan(15);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-8f77-000000000001', 'exploit.t5@exemple.invalid'),
  ('00000000-0000-4000-8f77-000000000002', 'chauffeur.t5@exemple.invalid'),
  ('00000000-0000-4000-8f77-000000000003', 'admin.t5@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-8f77-000000000001', 'operations_manager', 'Exploitation T5', 'active'),
  ('00000000-0000-4000-8f77-000000000002', 'driver', 'Chauffeur T5', 'active'),
  ('00000000-0000-4000-8f77-000000000003', 'admin', 'Admin T5', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-8f77-0000000000a1', 'Site T5', 'mine');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status) VALUES
  ('00000000-0000-4000-8f77-0000000000b1', 'TEST-T5-1', 'Test', 40, 'tipper', 'active'),
  ('00000000-0000-4000-8f77-0000000000b2', 'TEST-T5-2', 'Test', 10, 'loader', 'active');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, status) VALUES
  ('00000000-0000-4000-8f77-0000000000c1', 'Chauffeur T5', 'T5-1', 'C', current_date + 100, current_date - 100, 'active');

-- Catalogue : les sept familles passent deployees.
SELECT is((SELECT count(*)::int FROM public.v_fiches_catalogue_actives WHERE statut = 'deployee'), 18,
  'fiches actives deployees : les 17 codes conserves et FCL (D-144)');

-- FIMM : creation, saisie au gabarit, puis validation par une autre personne
-- (D-138, D-170) : rien n'est applique avant la validation.
SELECT pg_temp.se_connecter('00000000-0000-4000-8f77-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE fimm AS SELECT public.creer_fiche_metier(p_type := 'immobilisation', p_date := current_date,
  p_site_id := '00000000-0000-4000-8f77-0000000000a1', p_vehicle_id := '00000000-0000-4000-8f77-0000000000b1',
  p_agent := 'Agent T5') AS id;
SELECT is((SELECT numero LIKE 'FIMM-%' FROM public.fiches_terrain WHERE id = (SELECT id FROM fimm)), true,
  'fiche FIMM numerotee');
SELECT is((SELECT module_proprietaire FROM public.v_fiches_catalogue_actives WHERE code = 'FIMM'),
  'maintenance', 'FIMM rattachee au module maintenance');
SELECT public.saisir_fiche_generique((SELECT id FROM fimm), '{}'::jsonb, jsonb_build_array(jsonb_build_object('rang', 1,
  'vehicle_id', '00000000-0000-4000-8f77-0000000000b1', 'debut', now() - interval '2 hours', 'cause', 'panne',
  'imputation', 'loueur', 'description', 'Fuite hydraulique')));
SELECT is((SELECT count(*)::int FROM public.immobilisations WHERE vehicle_id = '00000000-0000-4000-8f77-0000000000b1'), 0,
  'FIMM : rien n''est applique avant la validation (D-138, D-170)');
SELECT is((SELECT etat FROM public.fiches_terrain WHERE id = (SELECT id FROM fimm)), 'a_controler',
  'saisie au gabarit : fiche soumise et controlee');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f77-000000000003');
SET LOCAL ROLE authenticated;
SELECT public.valider_fiche((SELECT id FROM fimm), 'Validation du test', NULL);
CREATE TEMP TABLE immo AS SELECT objet_id AS id FROM public.fiches_lignes_generiques WHERE fiche_id = (SELECT id FROM fimm);
SELECT is((SELECT statut FROM public.immobilisations WHERE id = (SELECT id FROM immo)), 'ouverte',
  'FIMM : immobilisation ouverte a la validation par une autre personne (D-025)');

-- FM : intervention loueur rattachee a la meme immobilisation (D-049), a la validation.
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f77-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE fm AS SELECT public.creer_fiche_metier(p_type := 'intervention_loueur', p_date := current_date,
  p_site_id := '00000000-0000-4000-8f77-0000000000a1', p_agent := 'Agent T5') AS id;
SELECT public.saisir_fiche_generique((SELECT id FROM fm), '{}'::jsonb, jsonb_build_array(jsonb_build_object('rang', 1,
  'immobilisation_id', (SELECT id FROM immo), 'quand', now(), 'canal', 'telephone',
  'description', 'Intervention hydraulique demandee')));
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f77-000000000003');
SET LOCAL ROLE authenticated;
SELECT public.valider_fiche((SELECT id FROM fm), 'Validation du test', NULL);
CREATE TEMP TABLE inte AS SELECT objet_id AS id FROM public.fiches_lignes_generiques WHERE fiche_id = (SELECT id FROM fm);
SELECT ok((SELECT id FROM inte) IS NOT NULL, 'FM : intervention loueur creee a la validation (D-049)');
SELECT is((SELECT count(*)::int FROM public.interventions_journal WHERE intervention_id = (SELECT id FROM inte)), 1,
  'FM : journal de l''intervention trace');

-- FRET : fiche pilote (D-143), saisie par sa fonction dediee seulement.
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f77-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE fret AS SELECT public.creer_fiche_metier(p_type := 'retour_atelier', p_date := current_date,
  p_site_id := '00000000-0000-4000-8f77-0000000000a1', p_agent := 'Agent T5') AS id;
SELECT throws_ok($$SELECT public.saisir_ligne_fiche((SELECT id FROM fret), 1,
  jsonb_build_object('immobilisation_id', (SELECT id FROM immo), 'fin', now(), 'note', 'Repare'))$$,
  '22023', NULL, 'FRET : pas de saisie par saisir_ligne_fiche (fonction dediee D-143)');
SELECT is((SELECT statut FROM public.immobilisations WHERE id = (SELECT id FROM immo)), 'ouverte',
  'immobilisation toujours ouverte : aucune cloture hors validation d''une FRET');

-- FSEC desactivee, FEV acceptee (D-144) — module reports, admin.
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f77-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.creer_fiche_metier(p_type := 'securite', p_date := current_date,
  p_site_id := '00000000-0000-4000-8f77-0000000000a1', p_agent := 'Agent T5')$$,
  '22023', NULL, 'FSEC desactivee par D-144 : creation refusee (remplacee par FEV)');
CREATE TEMP TABLE fev AS SELECT public.creer_fiche_metier(p_type := 'evenement', p_date := current_date,
  p_site_id := '00000000-0000-4000-8f77-0000000000a1', p_agent := 'Agent T5') AS id;
SELECT is((SELECT numero LIKE 'FEV-%' FROM public.fiches_terrain WHERE id = (SELECT id FROM fev)), true,
  'fiche FEV numerotee (D-144)');

-- Droits : un chauffeur sans droit maintenance ne cree pas de fiche FIMM.
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f77-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.creer_fiche_metier(p_type := 'immobilisation', p_date := current_date,
  p_site_id := '00000000-0000-4000-8f77-0000000000a1')$$,
  '42501', NULL, 'chauffeur : creation FIMM refusee sans droit maintenance');
RESET ROLE;

-- Sync mobile : le nouveau point d'entree accepte une ligne FACC (admin : module reports).
SELECT pg_temp.se_connecter('00000000-0000-4000-8f77-000000000003');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE facc AS SELECT public.creer_fiche_metier(p_type := 'accident', p_date := current_date,
  p_site_id := '00000000-0000-4000-8f77-0000000000a1', p_vehicle_id := '00000000-0000-4000-8f77-0000000000b1',
  p_driver_id := '00000000-0000-4000-8f77-0000000000c1', p_agent := 'Agent T5') AS id;
CREATE TEMP TABLE lotsync AS SELECT public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 't5-acc-1', 'fonction', 'saisir_ligne_fiche',
    'fiche_id', (SELECT id FROM facc),
    'params', jsonb_build_object('rang', 1, 'ligne', jsonb_build_object(
      'gravite', 'severe', 'description', 'Choc arriere au depot',
      'survenu_le', now(), 'lieu', 'depot'))))) AS sorties;
SELECT is((SELECT e ->> 'statut' FROM jsonb_array_elements((SELECT sorties FROM lotsync)) e
  WHERE e ->> 'client_id' = 't5-acc-1'), 'accepte', 'sync mobile : ligne FACC saisie par le nouveau point d''entree');
SELECT is((SELECT count(*)::int FROM public.incidents WHERE description = 'Choc arriere au depot'), 0,
  'FACC : ligne rangee via la sync, aucun incident avant la validation (D-170)');
RESET ROLE;

SELECT finish();
ROLLBACK;
