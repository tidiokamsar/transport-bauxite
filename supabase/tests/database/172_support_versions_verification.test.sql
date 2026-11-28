-- Tests SIGTB ENTERPRISE Lots 6-7 (migration 20270109090000) :
-- verification documentaire, support, versions. Tout est annule.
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

SELECT plan(13);

INSERT INTO public.organisations (id, raison_sociale, statut) VALUES
  ('00000000-0000-4000-b000-000000000001', 'Org support (test)', 'active');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b000-0000000000e1', 'editeur.sv@exemple.invalid'),
  ('00000000-0000-4000-b000-0000000000a1', 'agent.sv@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, email, organisation_id) VALUES
  ('00000000-0000-4000-b000-0000000000e1', 'admin', 'Editeur SV', 'active',
   'editeur.sv@exemple.invalid', NULL),
  ('00000000-0000-4000-b000-0000000000a1', 'accountant', 'Agent SV', 'active',
   'agent.sv@exemple.invalid', '00000000-0000-4000-b000-000000000001');
INSERT INTO public.comptes_editeur (profil) VALUES ('00000000-0000-4000-b000-0000000000e1');

-- 1. verifier_document : numero inconnu rend trouve=false, sans erreur.
SELECT is((SELECT (verifier_document('INCONNU-000'))->>'trouve'), 'false',
          'verifier_document : numero inconnu rend trouve=false');
-- 2. Le service est executable sans compte (un tiers verifie une piece).
SELECT is(has_function_privilege('anon', 'public.verifier_document(text)', 'EXECUTE'), true,
          'verifier_document : executable sans compte (service de verification public)');

-- 3-5. Support : le client ouvre une demande (rattachee a SON organisation).
SELECT pg_temp.se_connecter('00000000-0000-4000-b000-0000000000a1');
SELECT ok(public.demander_support('Impression d''un etat CBG', 'documents', 'normale') IS NOT NULL,
          'demander_support : le client ouvre une demande');
SELECT is((SELECT organisation = '00000000-0000-4000-b000-000000000001'
             FROM public.demandes_support LIMIT 1), true,
          'la demande est rattachee a l''organisation du demandeur');
SELECT throws_ok(
  $$SELECT public.accorder_acces_support('00000000-0000-4000-b000-000000000001'::uuid, NULL, 'motif', 8)$$,
  '42501', NULL,
  'accorder_acces_support : refuse a un non-editeur');

-- 6-8. L'editeur accorde un acces TEMPORAIRE borne (1 a 72 h).
SELECT pg_temp.se_connecter('00000000-0000-4000-b000-0000000000e1');
SELECT ok(public.accorder_acces_support('00000000-0000-4000-b000-000000000001'::uuid, NULL,
          'Diagnostic demande SV', 4) IS NOT NULL,
          'accorder_acces_support : l''editeur accorde 4 heures motivees');
SELECT throws_ok(
  $$SELECT public.accorder_acces_support('00000000-0000-4000-b000-000000000001'::uuid, NULL, 'trop long', 200)$$,
  '22023', NULL,
  'accorder_acces_support : duree bornee a 72 heures');
SELECT is(public.support_actif_pour('00000000-0000-4000-b000-000000000001'), true,
          'support_actif_pour : assistance en cours pour l''organisation');

-- 9. Versions : publication editeur, consultation publique.
SELECT lives_ok($$SELECT public.publier_version('2.1.0', 'Notes de version de test', false)$$,
                'publier_version : version consignee');
SELECT is((SELECT count(*)::int FROM public.versions_editeur WHERE version = '2.1.0'), 1,
          'versions_editeur : la version existe');

-- 10. Consignation d'un deploiement (editeur).
SELECT lives_ok($$SELECT public.consigner_deploiement('2.1.0', 'recette', 'applique')$$,
                'consigner_deploiement : trace par environnement');

-- 11. Versions : publication refusee a un non-editeur.
SELECT pg_temp.se_connecter('00000000-0000-4000-b000-0000000000a1');
SELECT throws_ok(
  $$SELECT public.publier_version('9.9.9', 'tentative', false)$$,
  '42501', NULL,
  'publier_version : refuse a un non-editeur');

-- 12. L'acces support se termine proprement (editeur).
SELECT pg_temp.se_connecter('00000000-0000-4000-b000-0000000000e1');
SELECT lives_ok($$SELECT public.terminer_acces_support(
                   (SELECT id FROM public.interventions_support LIMIT 1))$$,
                'terminer_acces_support : cloture par l''editeur');

SELECT * FROM finish();
ROLLBACK;
