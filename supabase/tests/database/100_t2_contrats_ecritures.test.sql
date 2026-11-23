-- Tests T2-01, T2-02, T2-03 (D-195 proposee) : dossier contractuel et comites
-- par fonctions serveur. Droit refuse, gardes D-079 appliquees aux fonctions,
-- motif exige hors brouillon, journal ecrit. Jeu isole sur l'annee 2001.
-- Tout est annule.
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

SELECT plan(24);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b100-000000000001', 'contrats.t100@exemple.invalid'),
  ('00000000-0000-4000-b100-000000000002', 'comptable.t100@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b100-000000000001', 'contract_manager', 'Contrats T100', 'active'),
  ('00000000-0000-4000-b100-000000000002', 'accountant', 'Comptable T100', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;

-- Privileges : rien pour anon.
SELECT ok(NOT has_function_privilege('anon', 'public.definir_contrat(uuid, jsonb, text)', 'execute'),
  'anon n''execute pas definir_contrat');
SELECT ok(NOT has_function_privilege('authenticated', 'public.journaliser_referentiel(text, text, text, text, jsonb, jsonb, text)', 'execute'),
  'journaliser_referentiel est interne');

-- 1. Droit refuse : un comptable n'ecrit pas le dossier contractuel.
SELECT pg_temp.se_connecter('00000000-0000-4000-b100-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.definir_contrat(NULL, '{"reference":"T100-X","intitule":"X","nature":"client","contrepartie":"CBG","devise":"USD","date_debut":"2001-01-01"}'::jsonb) $$,
  '42501', NULL, 'module contrats en lecture seule : creation refusee');
RESET ROLE;

-- 2. Creation en brouillon, journalisee.
SELECT pg_temp.se_connecter('00000000-0000-4000-b100-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE c100 AS SELECT public.definir_contrat(NULL,
  '{"reference":"T100-A","intitule":"Transport T100","nature":"client","contrepartie":"CBG","devise":"USD","date_debut":"2001-01-01"}'::jsonb) AS id;
SELECT throws_ok($$ SELECT public.definir_contrat(NULL, '{"reference":"T100-B","intitule":"B","nature":"client","contrepartie":"CBG","devise":"USD","date_debut":"2001-01-01","statut":"actif"}'::jsonb) $$,
  '42501', NULL, 'statut non saisissable a la creation (liste blanche)');
RESET ROLE;
SELECT is((SELECT statut FROM public.contrats WHERE id = (SELECT id FROM c100)), 'brouillon', 'contrat cree en brouillon');
SELECT is((SELECT count(*)::int FROM public.journal_contrats WHERE contrat_id = (SELECT id FROM c100) AND action = 'INSERT'
            AND auteur = '00000000-0000-4000-b100-000000000001'), 1, 'creation au journal des contrats, auteur renseigne');

-- 3. Grille en brouillon : version 0 et tarif, sans motif.
SELECT pg_temp.se_connecter('00000000-0000-4000-b100-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE v100 AS SELECT public.definir_version_contrat(NULL, (SELECT id FROM c100),
  '{"numero":0,"intitule":"Initial","date_effet":"2001-01-01"}'::jsonb) AS id;
CREATE TEMP TABLE t100 AS SELECT public.definir_tarif_contrat(NULL, (SELECT id FROM v100),
  '{"libelle":"Transport","unite":"tonne","prix":5}'::jsonb) AS id;
SELECT lives_ok($$ SELECT public.definir_engagement_contrat(NULL, (SELECT id FROM v100),
  '{"indicateur":"disponibilite","libelle":"Disponibilite","seuil":85,"unite":"%","sens":"minimum","periodicite":"mois"}'::jsonb) $$,
  'engagement saisi en brouillon');

-- 4. Statut : motif exige, puis activation journalisee avec son motif.
SELECT throws_ok($$ SELECT public.changer_statut_contrat((SELECT id FROM c100), 'actif', '  ') $$,
  '22023', NULL, 'changement de statut sans motif refuse');
SELECT lives_ok($$ SELECT public.changer_statut_contrat((SELECT id FROM c100), 'actif', 'Signature CBG') $$,
  'activation motivee');
SELECT throws_ok($$ SELECT public.changer_statut_contrat((SELECT id FROM c100), 'brouillon', 'Retour') $$,
  '22023', NULL, 'garde D-079 appliquee a la fonction : pas de retour en brouillon');
RESET ROLE;
SELECT is((SELECT motif FROM public.journal_contrats WHERE contrat_id = (SELECT id FROM c100) AND table_cible = 'contrats'
            AND action = 'UPDATE' ORDER BY le DESC LIMIT 1), 'Signature CBG', 'motif de l''activation au journal');

-- 5. Contrat engage : modification motivee, grille en vigueur figee.
SELECT pg_temp.se_connecter('00000000-0000-4000-b100-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.definir_contrat((SELECT id FROM c100), '{"intitule":"Transport T100 bis"}'::jsonb) $$,
  '22023', NULL, 'contrat actif : modification sans motif refusee');
SELECT lives_ok($$ SELECT public.definir_contrat((SELECT id FROM c100), '{"intitule":"Transport T100 bis"}'::jsonb, 'Correction du libelle') $$,
  'contrat actif : modification motivee');
SELECT throws_ok($$ SELECT public.definir_contrat((SELECT id FROM c100), '{"devise":"GNF"}'::jsonb, 'Changement de devise') $$,
  '22023', 'Contrat actif, devise, nature, contrepartie et date de debut figees : creez un avenant',
  'contrat actif : devise figee (avenant)');
SELECT throws_ok($$ SELECT public.definir_tarif_contrat((SELECT id FROM t100), NULL, '{"prix":9}'::jsonb, 'Hausse') $$,
  '22023', NULL, 'garde D-079 appliquee : tarif en vigueur non modifiable sur place');
SELECT throws_ok($$ SELECT public.definir_version_contrat(NULL, (SELECT id FROM c100), '{"numero":1,"intitule":"Avenant","date_effet":"2001-06-01"}'::jsonb, 'Avenant') $$,
  '22023', NULL, 'garde D-079 appliquee : version d''un contrat engage par avenant seulement');
SELECT throws_ok($$ SELECT public.definir_tarif_contrat((SELECT id FROM t100), gen_random_uuid(), '{"prix":5}'::jsonb, 'x') $$,
  '22023', NULL, 'un tarif ne change pas de version');
RESET ROLE;
SELECT is((SELECT intitule FROM public.contrats WHERE id = (SELECT id FROM c100)), 'Transport T100 bis', 'modification appliquee');

-- 6. Comites : creation, action, abandon motive.
SELECT pg_temp.se_connecter('00000000-0000-4000-b100-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE k100 AS SELECT public.definir_comite(NULL,
  jsonb_build_object('contrat_id', (SELECT id FROM c100), 'date_comite', '2001-02-01', 'objet', 'Revue mensuelle')) AS id;
CREATE TEMP TABLE a100 AS SELECT public.definir_action_comite((SELECT id FROM k100), '{"libelle":"Relancer CBG"}'::jsonb) AS id;
SELECT throws_ok($$ SELECT public.definir_comite(NULL, jsonb_build_object('contrat_id', (SELECT id FROM c100), 'date_comite', '2001-03-01', 'objet', 'Deja tenu', 'statut', 'tenu')) $$,
  '22023', NULL, 'un comite ne se cree pas directement tenu');
SELECT lives_ok($$ SELECT public.definir_comite((SELECT id FROM k100), '{"statut":"tenu","proces_verbal":"PV"}'::jsonb) $$,
  'comite prevu passe tenu');
SELECT throws_ok($$ SELECT public.definir_action_comite((SELECT id FROM k100), '{"libelle":"Apres coup"}'::jsonb) $$,
  '22023', NULL, 'action ajoutee a un comite tenu sans motif refusee');
SELECT throws_ok($$ SELECT public.changer_statut_action_comite((SELECT id FROM a100), 'abandonnee', NULL) $$,
  '22023', NULL, 'abandon d''une action sans motif refuse');
SELECT lives_ok($$ SELECT public.changer_statut_action_comite((SELECT id FROM a100), 'faite') $$, 'action faite sans motif');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.journal_contrats WHERE contrat_id = (SELECT id FROM c100)
            AND table_cible IN ('comites_contrat', 'comite_actions')), 4, 'comite (creation, passage tenu) et action au journal des contrats');

SELECT * FROM finish();
ROLLBACK;
