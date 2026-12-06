-- Test T5-01, T5-02 (D-197 proposee, migration 20261213090000) : classement
-- des causes d'arret (referentiel versionne, immuable, administrateur seul,
-- aucune valeur par defaut) ; disponibilite mecanique et operationnelle sur
-- les heures des postes (jamais les heures calendaires), MTBF sur heures de
-- marche, MTTR sur arrets techniques clos ; cause non classee exclue de la DM
-- et comptee ; periode sans poste : NULL.
-- Jeu isole (annee 2001), tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;

SELECT plan(25);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b120-000000000001', 'admin.t120@exemple.invalid'),
  ('00000000-0000-4000-b120-000000000002', 'maint.t120@exemple.invalid'),
  ('00000000-0000-4000-b120-000000000003', 'maintseule.t120@exemple.invalid'),
  ('00000000-0000-4000-b120-000000000004', 'sansmaint.t120@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b120-000000000001', 'admin', 'Admin T120', 'active'),
  ('00000000-0000-4000-b120-000000000002', 'operations_manager', 'Maintenance T120', 'active'),
  ('00000000-0000-4000-b120-000000000003', 'operations_manager', 'Maintenance seule T120', 'active'),
  ('00000000-0000-4000-b120-000000000004', 'operations_manager', 'Sans maintenance T120', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
-- Lecteur complet : maintenance et voyages (postes) ; lecteur sans droit sur les postes.
-- D-276 (2026-12-06) : le module contrats lit aussi les immobilisations ; le
-- lecteur sans droit sur les immobilisations (04) n'a donc plus les contrats.
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT '00000000-0000-4000-b120-000000000002'::uuid, m, 'lecture' FROM unnest(ARRAY['maintenance', 'trips', 'reports']) m
UNION ALL
SELECT '00000000-0000-4000-b120-000000000003'::uuid, m, n FROM (VALUES ('maintenance', 'lecture'), ('trips', 'aucun'), ('planning', 'aucun')) x(m, n)
UNION ALL
SELECT '00000000-0000-4000-b120-000000000004'::uuid, m, n FROM (VALUES ('maintenance', 'aucun'), ('trips', 'lecture'), ('contracts', 'aucun')) x(m, n)
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-b120-0000000000a1', 'Mine T120', 'mine');
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-b120-0000000000e1', 'test_jour_t120', 'Jour T120', '06:00', '18:00', 120);
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-b120-0000000000b1', 'T120-E1', 'Test', 0, 'loader', 'active', '00000000-0000-4000-b120-0000000000a1'),
  ('00000000-0000-4000-b120-0000000000b2', 'T120-E2', 'Test', 0, 'loader', 'active', '00000000-0000-4000-b120-0000000000a1'),
  ('00000000-0000-4000-b120-0000000000b3', 'T120-E3', 'Test', 0, 'loader', 'active', NULL);
-- Un poste de 12 h le 10 mars 2001 (06:00 a 18:00 UTC).
INSERT INTO public.postes (id, date_poste, shift_id, site_id, statut) VALUES
  ('00000000-0000-4000-b120-0000000000c1', '2001-03-10', '00000000-0000-4000-b120-0000000000e1', '00000000-0000-4000-b120-0000000000a1', 'ouvert');
-- E1 : panne 2 h et arret « autre » 1 h pendant le poste ; panne 1 h la nuit (hors poste).
-- E2 : arret pneumatique 1 h pendant le poste (cause non classee).
INSERT INTO public.immobilisations (vehicle_id, debut, fin, cause, imputation, description, statut) VALUES
  ('00000000-0000-4000-b120-0000000000b1', '2001-03-10 08:00+00', '2001-03-10 10:00+00', 'panne', 'loueur', 'Panne T120', 'cloturee'),
  ('00000000-0000-4000-b120-0000000000b1', '2001-03-10 12:00+00', '2001-03-10 13:00+00', 'autre', 'exploitant', 'Attente T120', 'cloturee'),
  ('00000000-0000-4000-b120-0000000000b1', '2001-03-10 20:00+00', '2001-03-10 21:00+00', 'panne', 'loueur', 'Panne de nuit T120', 'cloturee'),
  ('00000000-0000-4000-b120-0000000000b2', '2001-03-10 14:00+00', '2001-03-10 15:00+00', 'pneumatique', 'exploitant', 'Crevaison T120', 'cloturee');
-- E1 : 8 h de marche sur une fiche validee ; une fiche non validee ne compte pas.
INSERT INTO public.fiches_terrain (id, numero, type, date_fiche, site_id, statut, etat) VALUES
  ('00000000-0000-4000-b120-0000000000f1', 'FP-T120-001', 'pointage_engins', '2001-03-10', '00000000-0000-4000-b120-0000000000a1', 'saisie', 'validee'),
  ('00000000-0000-4000-b120-0000000000f2', 'FP-T120-002', 'pointage_engins', '2001-03-10', '00000000-0000-4000-b120-0000000000a1', 'saisie', 'a_controler');
INSERT INTO public.pointages_engins (fiche_id, vehicle_id, index_debut, index_fin) VALUES
  ('00000000-0000-4000-b120-0000000000f1', '00000000-0000-4000-b120-0000000000b1', 1000, 1008),
  ('00000000-0000-4000-b120-0000000000f2', '00000000-0000-4000-b120-0000000000b2', 500, 510);

-- 1. Referentiel : vide par defaut, administrateur seul, immuable
SELECT is((SELECT count(*)::integer FROM public.classes_causes_arret), 0, 'aucun classement insere par la migration');
SELECT pg_temp.se_connecter('00000000-0000-4000-b120-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_classe_cause_arret('panne', 'technique', 'Avis maintenance')$$,
  '42501', NULL, 'classement refuse a un non-administrateur');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-b120-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_classe_cause_arret('panne', 'technique', ' ')$$, '22023', NULL, 'motif exige');
SELECT throws_ok($$SELECT public.definir_classe_cause_arret('foudre', 'technique', 'x')$$, '22023', NULL, 'cause inconnue refusee');
SELECT lives_ok($$SELECT public.definir_classe_cause_arret('panne', 'non_technique', 'Saisie erronee')$$, 'premiere version');
SELECT lives_ok($$SELECT public.definir_classe_cause_arret('panne', 'technique', 'Avis maintenance et Neemba')$$, 'nouvelle version');
SELECT throws_ok($$SELECT public.definir_classe_cause_arret('panne', 'technique', 'Doublon')$$, '22023', NULL, 'classe identique refusee');
SELECT lives_ok($$SELECT public.definir_classe_cause_arret('autre', 'non_technique', 'Attente d''ordre')$$, 'autre : non technique');
SELECT is((SELECT classe || ' v' || version FROM public.v_classes_causes_arret WHERE cause = 'panne'), 'technique v2',
  'la derniere version est en vigueur');
RESET ROLE;
SELECT throws_ok($$UPDATE public.classes_causes_arret SET classe = 'non_technique' WHERE cause = 'autre'$$,
  '42501', NULL, 'referentiel immuable');

-- 2. Disponibilite sur les heures du poste
SELECT pg_temp.se_connecter('00000000-0000-4000-b120-000000000002');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE d AS SELECT * FROM public.disponibilite_engins('2001-03-01', '2001-03-31', '00000000-0000-4000-b120-0000000000a1');
SELECT is((SELECT heures_requises FROM d WHERE registration = 'T120-E1'), 12.00::numeric, 'heures requises = poste de 12 h');
SELECT is((SELECT concat_ws('|', heures_arret_technique, heures_arret_non_technique, heures_arret_total) FROM d WHERE registration = 'T120-E1'),
  '2.00|1.00|3.00', 'arrets comptes sur les heures du poste : la panne de nuit est exclue');
SELECT is((SELECT concat_ws('|', dm_pct, do_pct) FROM d WHERE registration = 'T120-E1'), '83.3|75.0',
  'DM = 1 - 2/12, DO = 1 - 3/12 (doc 12 K-30, K-31)');
SELECT is((SELECT indisponibilite_loueur_pct FROM d WHERE registration = 'T120-E1'), 16.7::numeric, 'indisponibilite imputable au loueur = 2/12');
SELECT is((SELECT concat_ws('|', heures_marche, utilisation_pct) FROM d WHERE registration = 'T120-E1'), '8.00|88.9',
  'heures de marche des fiches validees ; utilisation = 8 / (12 - 3)');
SELECT is((SELECT concat_ws('|', pannes, mtbf_heures, arrets_techniques_clos, mttr_heures) FROM d WHERE registration = 'T120-E1'), '2|4.0|2|1.5',
  'MTBF = heures de marche / pannes (8 / 2) ; MTTR = duree moyenne des pannes closes (2 h et 1 h)');
SELECT is((SELECT fiabilite FROM d WHERE registration = 'T120-E1'), 'mesure', 'E1 : fiabilite mesure');
SELECT is((SELECT concat_ws('|', dm_pct, do_pct, arrets_non_classes, heures_arret_non_classees) FROM d WHERE registration = 'T120-E2'),
  '100.0|91.7|1|1.00', 'cause non classee : exclue de la DM, comptee dans la DO et le compteur');
SELECT ok((SELECT fiabilite = 'partielle' AND raison LIKE '%non classee (pneumatique)%' AND raison LIKE '%aucun pointage valide%' FROM d WHERE registration = 'T120-E2'),
  'E2 : fiabilite partielle, raison nommee ; fiche non validee ignoree');
SELECT is((SELECT count(*)::integer FROM d WHERE registration = 'T120-E3'), 0, 'filtre de site : engin sans site absent');
SELECT ok((SELECT dm_pct IS NULL AND do_pct IS NULL AND fiabilite = 'sans_donnees' AND raison LIKE 'engin sans site%'
             FROM public.disponibilite_engins('2001-03-01', '2001-03-31') WHERE registration = 'T120-E3'),
  'engin sans site : DM et DO NULL, jamais 100 %');
SELECT ok((SELECT heures_requises IS NULL AND dm_pct IS NULL AND fiabilite = 'sans_donnees'
             FROM public.disponibilite_engins('2001-04-01', '2001-04-30') WHERE registration = 'T120-E1'),
  'periode sans poste : NULL');
RESET ROLE;

-- 3. Lecteur sans droit sur les postes : heures requises inconnues, raison dite
SELECT pg_temp.se_connecter('00000000-0000-4000-b120-000000000003');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT heures_requises IS NULL AND dm_pct IS NULL AND raison LIKE '%non lisible avec vos droits%'
             FROM public.disponibilite_engins('2001-03-01', '2001-03-31') WHERE registration = 'T120-E1'),
  'postes non lisibles : DM NULL avec raison, jamais calculee sur un autre base');
RESET ROLE;
-- 4. Revue PR #192 : lecteur des postes sans droit sur les immobilisations :
-- aucun arret visible, jamais DM = DO = 100 %
SELECT pg_temp.se_connecter('00000000-0000-4000-b120-000000000004');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT heures_requises = 12 AND dm_pct IS NULL AND do_pct IS NULL AND heures_arret_total IS NULL
                  AND mtbf_heures IS NULL AND mttr_heures IS NULL AND utilisation_pct IS NULL AND fiabilite = 'sans_donnees'
                  AND raison LIKE 'immobilisations non lisibles avec vos droits%'
             FROM public.disponibilite_engins('2001-03-01', '2001-03-31') WHERE registration = 'T120-E1'),
  'immobilisations non lisibles : arrets, DM, DO, MTBF, MTTR NULL et raison, jamais 100 %');
RESET ROLE;
SELECT throws_ok($$SELECT * FROM public.disponibilite_engins('2001-03-31', '2001-03-01')$$, '22023', NULL, 'periode inversee refusee');

SELECT * FROM finish();
ROLLBACK;
