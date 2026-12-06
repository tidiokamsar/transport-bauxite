-- Tests R1 (inventaire R0, section 6.4) : fiche employe (migration
-- 20261121260000, D-0xx RH) jusque-la sans pgTAP. Ecriture par
-- `enregistrer_employe` et `changer_statut_employe` seulement, droit
-- d'ecriture RH, perimetre de site, controles de saisie, journal
-- `journal_employes` ; lecture bornee au module et au site.
-- Matricules TEST-R1-EMP-*, tout est annule.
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

SELECT plan(16);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-e324-000000000001', 'rh.r1@exemple.invalid'),
  ('00000000-0000-4000-e324-000000000002', 'rh.port.r1@exemple.invalid'),
  ('00000000-0000-4000-e324-000000000003', 'exploitation.r1@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-e324-000000000001', 'director', 'RH R1', 'active'),
  ('00000000-0000-4000-e324-000000000002', 'director', 'RH port R1', 'active'),
  ('00000000-0000-4000-e324-000000000003', 'operations_manager', 'Exploitation R1', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
-- Droits forces : le test ne depend pas de la matrice des roles.
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-e324-000000000001', 'hr', 'ecriture'),
  ('00000000-0000-4000-e324-000000000002', 'hr', 'ecriture'),
  ('00000000-0000-4000-e324-000000000003', 'hr', 'aucun')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-e324-0000000000a1', 'Mine R1 employes', 'mine'),
  ('00000000-0000-4000-e324-0000000000a2', 'Port R1 employes', 'port');
UPDATE public.profiles SET site_id = '00000000-0000-4000-e324-0000000000a2' WHERE id = '00000000-0000-4000-e324-000000000002';

-- 1. Ecriture directe refusee ; droit RH exige -------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-e324-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$INSERT INTO public.employees (employee_number, first_name, last_name, "position", department, hire_date)
  VALUES ('TEST-R1-EMP-X', 'A', 'B', 'Chauffeur', 'Exploitation', '2001-01-01')$$, '42501', NULL, 'ecriture directe refusee');
SELECT throws_ok($$SELECT public.enregistrer_employe(NULL, '{"employee_number": "TEST-R1-EMP-X", "first_name": "A", "last_name": "B",
  "position": "Chauffeur", "department": "Exploitation", "hire_date": "2001-01-01"}'::jsonb)$$,
  '42501', 'Droit d''ecriture RH requis', 'sans droit RH : refus');
SELECT is((SELECT count(*)::integer FROM public.employees WHERE employee_number LIKE 'TEST-R1-EMP-%'), 0, 'sans droit RH : rien n''est lisible');
RESET ROLE;

-- 2. Creation, controles de saisie, modification journalisee -----------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-e324-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.enregistrer_employe(NULL, '{"employee_number": "TEST-R1-EMP-1", "first_name": "Awa"}'::jsonb)$$,
  '22023', NULL, 'champs requis');
SELECT throws_ok($$SELECT public.enregistrer_employe(NULL, '{"employee_number": "TEST-R1-EMP-1", "first_name": "Awa", "last_name": "Camara",
  "position": "Agent HSE", "department": "HSE", "hire_date": "2001-01-01", "date_of_birth": "2001-06-01"}'::jsonb)$$,
  '22023', 'La date de naissance doit preceder l''embauche', 'naissance apres embauche refusee');
SELECT throws_ok($$SELECT public.enregistrer_employe(NULL, '{"employee_number": "TEST-R1-EMP-1", "first_name": "Awa", "last_name": "Camara",
  "position": "Agent HSE", "department": "HSE", "hire_date": "2001-01-01", "base_salary": "12,5"}'::jsonb)$$,
  '22023', 'Salaire de base : entier positif en GNF attendu', 'salaire non entier refuse');
CREATE TEMP TABLE e1 AS SELECT public.enregistrer_employe(NULL, '{"employee_number": "TEST-R1-EMP-1", "first_name": "Awa", "last_name": "Camara",
  "position": "Agent HSE", "department": "HSE", "hire_date": "2001-01-01", "site_id": "00000000-0000-4000-e324-0000000000a1"}'::jsonb) AS id;
SELECT is((SELECT status || '/' || "position" FROM public.employees WHERE id = (SELECT id FROM e1)), 'active/Agent HSE', 'employe cree actif');
SELECT lives_ok($$SELECT public.enregistrer_employe((SELECT id FROM e1), '{"employee_number": "TEST-R1-EMP-1", "first_name": "Awa", "last_name": "Camara",
  "position": "Responsable HSE", "department": "HSE", "hire_date": "2001-01-01", "site_id": "00000000-0000-4000-e324-0000000000a1"}'::jsonb)$$,
  'modification par la fonction serveur');
SELECT is((SELECT string_agg(action, ',' ORDER BY le, action) FROM public.journal_employes WHERE employee_id = (SELECT id FROM e1)),
  'creation,modification', 'creation et modification journalisees');
RESET ROLE;

-- 3. Statut : transitions bornees, motif exige, journal ----------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-e324-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.changer_statut_employe((SELECT id FROM e1), 'suspension', ' ')$$, '22023', NULL, 'motif exige');
SELECT throws_ok($$SELECT public.changer_statut_employe((SELECT id FROM e1), 'reactivation', 'Retour')$$, '22023', NULL,
  'reactivation d''un employe actif refusee');
SELECT lives_ok($$SELECT public.changer_statut_employe((SELECT id FROM e1), 'suspension', 'Enquete interne')$$, 'suspension motivee');
SELECT is((SELECT e.status || '/' || j.motif FROM public.employees e JOIN public.journal_employes j ON j.employee_id = e.id AND j.action = 'suspension'
            WHERE e.id = (SELECT id FROM e1)), 'suspended/Enquete interne', 'statut et motif au journal');
SELECT throws_ok($$UPDATE public.journal_employes SET motif = 'x' WHERE employee_id = (SELECT id FROM e1)$$, '42501', NULL, 'journal non modifiable');
RESET ROLE;

-- 4. Perimetre de site ---------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-e324-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.changer_statut_employe((SELECT id FROM e1), 'reactivation', 'Retour au poste')$$,
  '22023', 'Employe introuvable ou hors de votre perimetre', 'employe d''un autre site : refus');
SELECT throws_ok($$SELECT public.enregistrer_employe(NULL, '{"employee_number": "TEST-R1-EMP-2", "first_name": "Moussa", "last_name": "Diallo",
  "position": "Chauffeur", "department": "Exploitation", "hire_date": "2001-01-01", "site_id": "00000000-0000-4000-e324-0000000000a1"}'::jsonb)$$,
  '42501', 'Site hors de votre perimetre', 'creation sur un autre site refusee');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
