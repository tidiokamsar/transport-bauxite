BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(8);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-8336-000000000001', 'admin.forms@exemple.invalid'),
  ('00000000-0000-4000-8336-000000000002', 'agent.forms@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-8336-000000000001', 'admin', 'Admin Forms', 'active'),
  ('00000000-0000-4000-8336-000000000002', 'driver', 'Agent Forms', 'active')
ON CONFLICT (id) DO UPDATE SET role = excluded.role, status = excluded.status;

SELECT set_config('test.champs',
  '[{"id":"compteur","libelle":"Compteur","type":"entier","section":"","aide":"","options":"","obligatoire":true}]', true);
SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8336-000000000001', true);
SET LOCAL ROLE authenticated;

SELECT set_config('test.revision', (public.enregistrer_definition_fiche(
  'INSPECTION','Inspection',current_setting('test.champs')::jsonb,NULL,false)).revision::text,true);
SELECT is((SELECT nom FROM public.definitions_fiches WHERE code = 'INSPECTION' AND version = 0),
  'Inspection', 'brouillon conservé et relisible');
SELECT throws_ok($$SELECT public.enregistrer_definition_fiche('INSPECTION','Concurrent','[]',NULL,false)$$,
  '40001', NULL, 'une session obsolète ne remplace pas le brouillon');
SELECT throws_ok($$SELECT public.enregistrer_definition_fiche('INSPECTION','Modifié','[]',current_setting('test.revision')::uuid,true)$$,
  '22023', NULL, 'publication de modifications non enregistrées refusée');
SELECT is((public.enregistrer_definition_fiche('INSPECTION','Inspection',current_setting('test.champs')::jsonb,
  current_setting('test.revision')::uuid,true)).version, 1, 'première publication');
SELECT set_config('test.revision', (public.enregistrer_definition_fiche('INSPECTION','Inspection révisée',
  current_setting('test.champs')::jsonb,NULL,false)).revision::text,true);
SELECT is((public.enregistrer_definition_fiche('INSPECTION','Inspection révisée',current_setting('test.champs')::jsonb,
  current_setting('test.revision')::uuid,true)).version, 2, 'deuxième publication');
SELECT is((SELECT nom FROM public.definitions_fiches WHERE code = 'INSPECTION' AND version = 1),
  'Inspection', 'première version conservée');

SELECT set_config('request.jwt.claim.sub', '00000000-0000-4000-8336-000000000002', true);
SELECT is((SELECT count(*) FROM public.definitions_fiches), 0::bigint, 'lecteur non administrateur sans accès au constructeur');
SELECT throws_ok($$SELECT public.enregistrer_definition_fiche('INSPECTION','Agent','[]',NULL,false)$$,
  '42501', NULL, 'écriture refusée au lecteur');
SELECT * FROM finish();
ROLLBACK;
