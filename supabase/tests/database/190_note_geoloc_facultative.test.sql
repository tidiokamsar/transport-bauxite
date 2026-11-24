-- Tests D-212 : note d'information de geolocalisation facultative.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(7);

INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-d212-000000000001', 'D212 Site', 'mine');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id)
VALUES ('00000000-0000-4000-d212-0000000000d1', 'D212 Chauffeur sans note', 'TEST-D212-P1', 'C', '2030-01-01', '2020-01-01', '00000000-0000-4000-d212-000000000001');

SELECT ok(EXISTS (SELECT 1 FROM public.settings WHERE key = 'geoloc_note_exigee'), 'reglage pose par la migration');

UPDATE public.settings SET value = '{"value": "false"}' WHERE key = 'geoloc_note_exigee';
SELECT is(public.geoloc_note_exigee(), false, 'note non exigee : reglage a false');
SELECT is(public.chauffeur_note_geoloc_valide('00000000-0000-4000-d212-0000000000d1'), true,
  'note non exigee : chauffeur sans note admis a ouvrir un service');

UPDATE public.settings SET value = '{"value": "true"}' WHERE key = 'geoloc_note_exigee';
SELECT is(public.chauffeur_note_geoloc_valide('00000000-0000-4000-d212-0000000000d1'), false,
  'note exigee : chauffeur sans note refuse (D-151)');

DELETE FROM public.settings WHERE key = 'geoloc_note_exigee';
SELECT is(public.geoloc_note_exigee(), true, 'sans reglage : la note reste exigee');

SELECT ok(has_function_privilege('authenticated', 'public.geoloc_note_exigee()', 'execute'), 'lisible par un utilisateur connecte');
SELECT ok(NOT has_function_privilege('anon', 'public.geoloc_note_exigee()', 'execute'), 'refuse a anon');

SELECT * FROM finish();
ROLLBACK;
