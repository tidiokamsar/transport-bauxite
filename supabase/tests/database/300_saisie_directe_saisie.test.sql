-- Test D-263 (migration 20270116090000_saisie_directe_terrain) : saisie
-- directe d'un plein et d'un pointage sur telephone. La saisie cree la fiche
-- du jour (derogation D-263 : nee preparee, passee en saisie sans impression ni
-- remise), y range une ligne a valider, la soumet au controle ; rien n'est
-- ecrit au registre carburant ni dans pointages_engins avant la validation par
-- une autre personne. Jeu isole (annee 2001), tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(25);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.headers', '{}', true),
         set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO authenticated;

-- Jeu de donnees commun aux tests 300 a 309 ---------------------------------------------------------
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d263-000000000001', 'pompiste1.d263@exemple.invalid'),
  ('00000000-0000-4000-d263-000000000002', 'pompiste2.d263@exemple.invalid'),
  ('00000000-0000-4000-d263-000000000003', 'valideur.d263@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d263-0000000000a1', 'Mine D263', 'mine'),
  ('00000000-0000-4000-d263-0000000000a2', 'Port D263', 'port');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d263-000000000001', 'operations_manager', 'Pompiste Un D263', 'active', NULL),
  ('00000000-0000-4000-d263-000000000002', 'operations_manager', 'Pompiste Deux D263', 'active', NULL),
  ('00000000-0000-4000-d263-000000000003', 'operations_manager', 'Valideur D263', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id, full_name = EXCLUDED.full_name;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT u, m, 'ecriture' FROM unnest(ARRAY['00000000-0000-4000-d263-000000000001', '00000000-0000-4000-d263-000000000002',
                                          '00000000-0000-4000-d263-000000000003']::uuid[]) u,
                             unnest(ARRAY['fuel', 'maintenance', 'vehicles']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
-- Postes de test seuls actifs (la deduction du poste par l'heure en depend).
UPDATE public.work_shifts SET is_active = false;
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order, is_active) VALUES
  ('00000000-0000-4000-d263-0000000000e1', 'd263_jour', 'Jour D263', '06:00', '18:00', 92631, true),
  ('00000000-0000-4000-d263-0000000000e2', 'd263_nuit', 'Nuit D263', '18:00', '06:00', 92632, true);
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres) VALUES
  ('00000000-0000-4000-d263-0000000000c1', 'TEST-D263-C1', 'Cuve D263', 'cuve_fixe', '00000000-0000-4000-d263-0000000000a1', 30000),
  ('00000000-0000-4000-d263-0000000000c2', 'TEST-D263-C2', 'Cuve port D263', 'cuve_fixe', '00000000-0000-4000-d263-0000000000a2', 30000);
-- Le camion est rattache au port : le site du plein vient de la cuve.
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d263-0000000000b1', 'TEST-D263-CAM1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d263-0000000000a2'),
  ('00000000-0000-4000-d263-0000000000b2', 'TEST-D263-CHG1', 'Test', 0, 'loader', 'active', NULL);

-- 1. Plein saisi sur le telephone ----------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.p1', public.saisir_plein_terrain('d263-plein-0001', '00000000-0000-4000-d263-0000000000b1', 120, 45210,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 10:00+00', '00000000-0000-4000-d263-0000000000e1',
  'Chauffeur D263', true)::text, true);
RESET ROLE;
SELECT is(current_setting('t.p1')::jsonb ->> 'etat', 'a_valider', 'plein : enregistre, en attente de validation par la fiche');
SELECT ok((current_setting('t.p1')::jsonb ->> 'numero') LIKE 'FC-010610-%', 'plein : numero de la serie FC du jour d''operation');
SELECT ok((SELECT saisie_directe AND etat = 'a_controler' AND type = 'carburant' AND date_fiche = '2001-06-10'
                  AND shift_id = '00000000-0000-4000-d263-0000000000e1'
             FROM public.fiches_terrain WHERE id = (current_setting('t.p1')::jsonb ->> 'fiche_id')::uuid),
  'fiche du jour creee, marquee saisie directe, soumise au controle');
SELECT is((SELECT site_id FROM public.fiches_terrain WHERE id = (current_setting('t.p1')::jsonb ->> 'fiche_id')::uuid),
  '00000000-0000-4000-d263-0000000000a1'::uuid, 'site deduit de la cuve, jamais du site du camion');
SELECT ok((SELECT litres = 120 AND compteur_km = 45210 AND horametre IS NULL AND gabarit_version IS NOT NULL
                  AND saisi_par = '00000000-0000-4000-d263-000000000001' AND destinataire_confirme AND fuel_transaction_id IS NULL
             FROM public.fiches_carburant_lignes WHERE id = (current_setting('t.p1')::jsonb ->> 'ligne_id')::uuid),
  'ligne FC : litres, compteur km d''un camion, auteur, gabarit en vigueur, aucune transaction');
SELECT ok(NOT EXISTS (SELECT 1 FROM public.fuel_transactions WHERE reference LIKE (current_setting('t.p1')::jsonb ->> 'numero') || '-%')
          AND NOT EXISTS (SELECT 1 FROM public.mouvements_carburant WHERE reference_piece LIKE (current_setting('t.p1')::jsonb ->> 'numero') || '-%'),
  'rien au registre carburant avant la validation');
SELECT ok(EXISTS (SELECT 1 FROM public.fiches_journal j WHERE j.fiche_id = (current_setting('t.p1')::jsonb ->> 'fiche_id')::uuid
                    AND j.action = 'debut_saisie_directe' AND j.etat_avant = 'preparee' AND j.etat_apres = 'saisie_en_cours'
                    AND j.motif LIKE '%D-263%' AND j.auteur = '00000000-0000-4000-d263-000000000001'),
  'derogation D-263 journalisee : preparee vers saisie, sans impression ni remise');
SELECT ok(NOT EXISTS (SELECT 1 FROM public.fiches_journal j WHERE j.fiche_id = (current_setting('t.p1')::jsonb ->> 'fiche_id')::uuid
                        AND j.etat_apres IN ('imprimee', 'remise_agent', 'retournee')),
  'aucune etape papier simulee');
SELECT ok(EXISTS (SELECT 1 FROM public.fiches_journal j WHERE j.fiche_id = (current_setting('t.p1')::jsonb ->> 'fiche_id')::uuid
                    AND j.action = 'saisie' AND j.auteur = '00000000-0000-4000-d263-000000000001')
          AND EXISTS (SELECT 1 FROM public.fiches_journal j WHERE j.fiche_id = (current_setting('t.p1')::jsonb ->> 'fiche_id')::uuid
                    AND j.action = 'saisie_directe'),
  'ligne saisie par la fonction existante (journal « saisie » a son auteur) et tracee comme saisie directe');

-- 2. Pointage saisi sur le telephone --------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.q1', public.saisir_pointage_terrain('d263-pointage-01', '00000000-0000-4000-d263-0000000000b2', 1000, 1008, 6,
  '[{"debut": "10:00", "fin": "11:30", "cause": "Attente des camions"}]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL,
  '00000000-0000-4000-d263-0000000000e1', '2001-06-10', 'Operateur D263')::text, true);
RESET ROLE;
SELECT is(current_setting('t.q1')::jsonb ->> 'etat', 'a_valider', 'pointage : enregistre, en attente de validation par la fiche');
SELECT ok((SELECT saisie_directe AND etat = 'a_controler' AND type = 'pointage_engins' AND vehicle_id = '00000000-0000-4000-d263-0000000000b2'
                  AND site_id = '00000000-0000-4000-d263-0000000000a1' AND numero LIKE 'FP-010610-%'
             FROM public.fiches_terrain WHERE id = (current_setting('t.q1')::jsonb ->> 'fiche_id')::uuid),
  'fiche FP du jour de l''engin et du poste creee, site choisi, soumise');
SELECT ok((SELECT donnees ->> 'index_debut' = '1000' AND donnees ->> 'index_fin' = '1008' AND donnees ->> 'heures_productives' = '6'
                  AND donnees ->> 'arret_cause' = 'Attente des camions' AND donnees ->> 'operateur' = 'Operateur D263'
             FROM public.fiches_lignes_generiques WHERE id = (current_setting('t.q1')::jsonb ->> 'ligne_id')::uuid),
  'ligne FP au gabarit : index, heures productives saisies, arret et motif');
SELECT is((SELECT count(*)::integer FROM public.pointages_engins WHERE fiche_id = (current_setting('t.q1')::jsonb ->> 'fiche_id')::uuid),
  0, 'aucun pointage ecrit dans pointages_engins avant la validation');

-- 3. File du valideur ----------------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000003');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::integer FROM public.mes_validations() v
            WHERE v.objet_id IN ((current_setting('t.p1')::jsonb ->> 'fiche_id')::uuid, (current_setting('t.q1')::jsonb ->> 'fiche_id')::uuid)),
  2, 'le valideur voit les deux fiches a valider dans Mon travail');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::integer FROM public.mes_validations() v
            WHERE v.objet_id IN ((current_setting('t.p1')::jsonb ->> 'fiche_id')::uuid, (current_setting('t.q1')::jsonb ->> 'fiche_id')::uuid)),
  0, 'l''auteur des saisies ne les voit pas a valider');
RESET ROLE;

-- 4. Validation par une autre personne : seule elle fait compter les lignes -----------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000003');
SET LOCAL ROLE authenticated;
SELECT is(public.valider_fiche((current_setting('t.p1')::jsonb ->> 'fiche_id')::uuid, 'Plein verifie avec le pompiste'), 'validee',
  'fiche FC validee par une autre personne');
SELECT is(public.valider_fiche((current_setting('t.q1')::jsonb ->> 'fiche_id')::uuid, 'Pointage verifie'), 'validee',
  'fiche FP validee par une autre personne');
RESET ROLE;
SELECT is((SELECT count(*)::integer FROM public.fuel_transactions WHERE reference = (current_setting('t.p1')::jsonb ->> 'numero') || '-01'),
  1, 'validation : une transaction carburant pour la ligne');
SELECT is((SELECT count(*)::integer FROM public.mouvements_carburant WHERE reference_piece = (current_setting('t.p1')::jsonb ->> 'numero') || '-01'
             AND type = 'distribution' AND variation = -120),
  1, 'validation : une sortie de cuve de 120 L');
SELECT ok((SELECT heures_productives = 6 AND heures_marche = 8 AND heures_arret = 1.5 AND origine = 'cycle'
                  AND saisi_par = '00000000-0000-4000-d263-000000000001'
             FROM public.pointages_engins WHERE fiche_id = (current_setting('t.q1')::jsonb ->> 'fiche_id')::uuid),
  'validation : pointage ecrit, heures productives saisies (6 h) distinctes des heures moteur (8 h), arret 1,5 h');
SELECT is((SELECT count(*)::integer FROM public.fiches_journal WHERE fiche_id = (current_setting('t.q1')::jsonb ->> 'fiche_id')::uuid
             AND action = 'validation' AND auteur = '00000000-0000-4000-d263-000000000003'),
  1, 'validation journalisee au nom du valideur');

-- 5. Droits d'execution et signatures uniques ------------------------------------------------------------
SELECT ok(NOT has_function_privilege('anon', 'public.saisir_plein_terrain(text, uuid, numeric, numeric, uuid, timestamptz, uuid, text, boolean, text)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.saisir_pointage_terrain(text, uuid, numeric, numeric, numeric, jsonb, uuid, uuid, uuid, date, text, text)', 'EXECUTE'),
  'anon n''execute pas les saisies directes');
SELECT ok(has_function_privilege('authenticated', 'public.saisir_plein_terrain(text, uuid, numeric, numeric, uuid, timestamptz, uuid, text, boolean, text)', 'EXECUTE')
          AND has_function_privilege('authenticated', 'public.saisir_pointage_terrain(text, uuid, numeric, numeric, numeric, jsonb, uuid, uuid, uuid, date, text, text)', 'EXECUTE'),
  'un compte connecte les execute (droits du module controles par la fonction)');
SELECT ok(NOT has_function_privilege('authenticated', 'public.saisie_directe_poste(timestamptz, uuid, boolean)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.saisie_directe_resultat(text, uuid, boolean)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.saisie_directe_soumettre(uuid)', 'EXECUTE'),
  'aides internes non appelables par un compte');
SELECT is((SELECT count(*)::integer FROM pg_proc WHERE pronamespace = 'public'::regnamespace
            AND proname IN ('saisir_plein_terrain', 'saisir_pointage_terrain')), 2,
  'une signature par fonction (exigence de la porte hors ligne)');

SELECT * FROM finish();
ROLLBACK;
