-- Tests T2-08 (D-195 proposee) : sites, fermetures et organisations par
-- fonctions serveur. Droit refuse, perimetre de site, garde D-079 appliquee
-- a la fonction, motif exige, journal ecrit. Tout est annule.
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

SELECT plan(16);

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b103-0000000000a1', 'Mine T103', 'mine'),
  ('00000000-0000-4000-b103-0000000000a2', 'Port T103', 'port');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b103-000000000001', 'direction.t103@exemple.invalid'),
  ('00000000-0000-4000-b103-000000000002', 'borne.t103@exemple.invalid'),
  ('00000000-0000-4000-b103-000000000003', 'comptable.t103@exemple.invalid'),
  ('00000000-0000-4000-b103-000000000004', 'inactif.t103@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-b103-000000000001', 'director', 'Direction T103', 'active', NULL),
  ('00000000-0000-4000-b103-000000000002', 'director', 'Direction bornee T103', 'active', '00000000-0000-4000-b103-0000000000a1'),
  ('00000000-0000-4000-b103-000000000003', 'accountant', 'Comptable T103', 'active', NULL),
  ('00000000-0000-4000-b103-000000000004', 'accountant', 'Inactif T103', 'inactive', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
-- D-275 (matrice confirmee le 2026-12-06) : les parametres sont reserves a
-- l'administration ; la direction n'y ecrit plus par son role. Le test porte
-- sur les gardes de definir_site (droit parametres, perimetre, organisations
-- reservees a l'administrateur) : l'ecriture des parametres est donnee aux deux
-- directeurs par droit individuel (D-036), sans les rendre administrateurs.
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-b103-000000000001', 'settings', 'ecriture'),
  ('00000000-0000-4000-b103-000000000002', 'settings', 'ecriture');


SELECT ok(NOT has_function_privilege('anon', 'public.definir_site(uuid, jsonb, text)', 'execute'),
  'anon n''execute pas definir_site');

-- Droit refuse.
SELECT pg_temp.se_connecter('00000000-0000-4000-b103-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.definir_site(NULL, '{"name":"X","type":"mine"}'::jsonb) $$,
  '42501', NULL, 'sans ecriture parametres : site refuse');
RESET ROLE;

-- Creation et gardes.
SELECT pg_temp.se_connecter('00000000-0000-4000-b103-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE s103 AS SELECT public.definir_site(NULL, '{"name":"Depot T103","type":"depot","city":"Kamsar"}'::jsonb) AS id;
SELECT throws_ok($$ SELECT public.definir_site((SELECT id FROM s103), '{"current_stock":10}'::jsonb) $$,
  '42501', NULL, 'stock du site non saisissable (liste blanche)');
SELECT throws_ok($$ SELECT public.definir_site((SELECT id FROM s103), '{"city":"Boke"}'::jsonb) $$,
  '22023', 'Motif obligatoire pour modifier un site enregistre', 'modification d''un site sans motif refusee');
SELECT throws_ok($$ SELECT public.definir_site((SELECT id FROM s103), '{"responsable_id":"00000000-0000-4000-b103-000000000004"}'::jsonb, 'Nouveau responsable') $$,
  '22023', 'Responsable du site : compte inconnu ou inactif', 'garde D-079 appliquee a la fonction : responsable inactif refuse');
SELECT throws_ok($$ SELECT public.changer_statut_site((SELECT id FROM s103), false, NULL) $$,
  '22023', NULL, 'desactivation sans motif refusee');
SELECT lives_ok($$ SELECT public.changer_statut_site((SELECT id FROM s103), false, 'Depot ferme') $$,
  'desactivation motivee');
SELECT throws_ok($$ SELECT public.definir_organisation(NULL, '{"raison_sociale":"Org T103"}'::jsonb) $$,
  '42501', NULL, 'organisations reservees a l''administrateur');
RESET ROLE;
SELECT is((SELECT is_active FROM public.sites WHERE id = (SELECT id FROM s103)), false, 'site desactive');
SELECT is((SELECT string_agg(operation, ',' ORDER BY le) FROM public.journal_referentiels
            WHERE table_cible = 'sites' AND ligne_id = (SELECT id FROM s103)::text), 'creation,desactivation',
  'creation et desactivation au journal');

-- Perimetre : profil borne au site A.
SELECT pg_temp.se_connecter('00000000-0000-4000-b103-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.definir_site('00000000-0000-4000-b103-0000000000a2', '{"city":"Ailleurs"}'::jsonb, 'Correction') $$,
  '42501', NULL, 'profil borne : autre site non modifiable');
SELECT throws_ok($$ SELECT public.declarer_fermeture_site('{"site_id":"00000000-0000-4000-b103-0000000000a2","debut":"2001-01-01T00:00:00Z","motif":"Pluie"}'::jsonb) $$,
  '42501', NULL, 'profil borne : fermeture d''un autre site refusee');
CREATE TEMP TABLE f103 AS SELECT public.declarer_fermeture_site(
  '{"site_id":"00000000-0000-4000-b103-0000000000a1","debut":"2001-01-01T00:00:00Z","motif":"Piste impraticable"}'::jsonb) AS id;
SELECT throws_ok($$ SELECT public.lever_fermeture_site((SELECT id FROM f103), '') $$,
  '22023', NULL, 'levee sans motif refusee');
SELECT lives_ok($$ SELECT public.lever_fermeture_site((SELECT id FROM f103), 'Piste reparee') $$, 'levee motivee');
RESET ROLE;
SELECT is((SELECT declare_par FROM public.fermetures_site WHERE id = (SELECT id FROM f103)),
  '00000000-0000-4000-b103-000000000002'::uuid, 'declarant pose par le serveur');
SELECT is((SELECT motif FROM public.journal_referentiels WHERE table_cible = 'fermetures_site'
            AND ligne_id = (SELECT id FROM f103)::text AND operation = 'levee'), 'Piste reparee', 'motif de levee au journal');

SELECT * FROM finish();
ROLLBACK;
