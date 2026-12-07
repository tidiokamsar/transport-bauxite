-- Tests SIGTB ENTERPRISE Lots 3-4 : moteur de licences (migration 20270107090000).
-- Catalogue seme, signature HMAC, etats du moteur, porte dans has_module_view,
-- gardes editeur, journal append-only, coffre invisible. Tout est annule.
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

SELECT plan(23);

-- Fabrique : deux organisations, un editeur, deux utilisateurs de l'organisation A.
INSERT INTO public.organisations (id, raison_sociale, statut) VALUES
  ('00000000-0000-4000-f000-000000000001', 'Client A (test licences)', 'active'),
  ('00000000-0000-4000-f000-000000000002', 'Client B sans licence (test)', 'active');

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-f000-0000000000e1', 'editeur.lic@exemple.invalid'),
  ('00000000-0000-4000-f000-0000000000a1', 'agent-a.lic@exemple.invalid');

INSERT INTO public.profiles (id, role, full_name, status, email, organisation_id) VALUES
  ('00000000-0000-4000-f000-0000000000e1', 'admin', 'Editeur Test', 'active',
   'editeur.lic@exemple.invalid', NULL),
  ('00000000-0000-4000-f000-0000000000a1', 'accountant', 'Agent A', 'active',
   'agent-a.lic@exemple.invalid', '00000000-0000-4000-f000-000000000001');

INSERT INTO public.comptes_editeur (profil, fonction) VALUES
  ('00000000-0000-4000-f000-0000000000e1', 'Administrateur editeur (test)');

-- 1-2. Catalogue seme : modules reels et cinq formules.
SELECT is((SELECT count(*)::int FROM public.modules_catalogue), 23,
          'catalogue : 23 modules semes (21 codes reels plus editeur, plus hse D-279)');
SELECT is((SELECT count(*)::int FROM public.formules_editeur), 5,
          'catalogue : cinq formules (DEMO a DEDICATED)');

-- 3-4. Organisation SANS licence : etats historiques conserves.
SELECT pg_temp.se_connecter('00000000-0000-4000-f000-0000000000a1');
SELECT is(public.verifier_licence('00000000-0000-4000-f000-000000000002', 'dashboard'),
          'sans_licence', 'organisation sans licence : verifier_licence rend sans_licence');
SELECT is(public.licence_module_permis('00000000-0000-4000-f000-000000000002', 'dashboard'), true,
          'organisation sans licence : comportement historique conserve (permis)');

-- 5-6. Gardes editeur : refuse a un non-editeur, permis a l'editeur.
SELECT throws_ok(
  $$SELECT public.creer_licence('00000000-0000-4000-f000-000000000001'::uuid,
        (SELECT id FROM public.formules_editeur WHERE code = 'PROFESSIONAL'),
        NULL, 10, 20, 5, current_date, current_date + 365)$$,
  '42501', NULL,
  'creer_licence : refuse a un compte qui n''est pas editeur');
SELECT pg_temp.se_connecter('00000000-0000-4000-f000-0000000000e1');
SELECT ok(public.creer_licence('00000000-0000-4000-f000-000000000001'::uuid,
          (SELECT id FROM public.formules_editeur WHERE code = 'PROFESSIONAL'),
          NULL, 10, 20, 5, current_date, current_date + 365) IS NOT NULL,
  'creer_licence : l''editeur cree une licence signee');

-- 7-8. Moteur sur l'organisation licenciee (PROFESSIONAL : dashboard oui, hr non).
SELECT is(public.verifier_licence('00000000-0000-4000-f000-000000000001', 'dashboard'),
          'brouillon', 'licence creee en brouillon : ni active ni utilisee');
SELECT is((SELECT count(*) FROM public.journal_licences WHERE evenement = 'CREATION'), 1::bigint,
          'la creation est journalisee');

SELECT ok(public.activer_licence((SELECT code FROM public.licences
                                   WHERE organisation = '00000000-0000-4000-f000-000000000001'),
                                 'installation-test') IS NOT NULL,
          'activer_licence : l''editeur active');
SELECT pg_temp.se_connecter('00000000-0000-4000-f000-0000000000a1');
SELECT is(public.verifier_licence('00000000-0000-4000-f000-000000000001', 'dashboard'),
          'permis', 'module souscrit : permis');
SELECT is(public.verifier_licence('00000000-0000-4000-f000-000000000001', 'hr'),
          'module_non_souscrit', 'module hors formule : module_non_souscrit');

-- 11. Porte dans has_module_view : le droit suffit pour un module souscrit,
--     plus jamais pour un module non souscrit, meme avec le droit.
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-f000-0000000000a1', 'dashboard', 'lecture'),
  ('00000000-0000-4000-f000-0000000000a1', 'hr', 'lecture');
SELECT pg_temp.se_connecter('00000000-0000-4000-f000-0000000000a1');
SELECT is(public.has_module_view('dashboard'), true,
          'has_module_view : droit plus licence couvrant le module = permis');
SELECT is(public.has_module_view('hr'), false,
          'has_module_view : le droit seul ne suffit plus si la licence ne couvre pas le module');

-- 13-14. Suspension puis reactivation, avec re-signature.
SELECT pg_temp.se_connecter('00000000-0000-4000-f000-0000000000e1');
SELECT ok(public.suspendre_licence((SELECT code FROM public.licences
                                     WHERE organisation = '00000000-0000-4000-f000-000000000001'),
                                   'motif de test') IS NOT NULL,
          'suspendre_licence');
SELECT pg_temp.se_connecter('00000000-0000-4000-f000-0000000000a1');
SELECT is(public.verifier_licence('00000000-0000-4000-f000-000000000001', 'dashboard'),
          'suspendue', 'licence suspendue : suspendue');
SELECT pg_temp.se_connecter('00000000-0000-4000-f000-0000000000e1');
SELECT ok(public.reactiver_licence((SELECT code FROM public.licences
                                     WHERE organisation = '00000000-0000-4000-f000-000000000001'),
                                   'fin du motif') IS NOT NULL,
          'reactiver_licence');
SELECT pg_temp.se_connecter('00000000-0000-4000-f000-0000000000a1');
SELECT is(public.verifier_licence('00000000-0000-4000-f000-000000000001', 'dashboard'),
          'permis', 'licence reactivee : permis');

-- 16. Anti-falsification : une ligne modifiee hors des fonctions officielles
--     casse la signature. On modifie les LIMITES (pas le statut) pour isoler le constat.
SET LOCAL ROLE postgres;
UPDATE public.licences
   SET max_utilisateurs = 9999
 WHERE organisation = '00000000-0000-4000-f000-000000000001';
SELECT is(public.verifier_licence('00000000-0000-4000-f000-000000000001', 'dashboard'),
          'signature_invalide', 'ligne modifiee hors fonctions : signature_invalide');

-- 17. Grace et expiration, testees par renouvellement (re-signature a chaque fois).
SELECT pg_temp.se_connecter('00000000-0000-4000-f000-0000000000e1');
SELECT ok(public.renouveler_licence((SELECT code FROM public.licences
                                      WHERE organisation = '00000000-0000-4000-f000-000000000001'),
                                    current_date - 1, 'test : entre en periode de grace') IS NOT NULL,
          'renouvellement vers hier');
SELECT is(public.verifier_licence('00000000-0000-4000-f000-000000000001', 'dashboard'),
          'grace', 'valide_au depasse mais dans la grace : grace');
SELECT ok(public.renouveler_licence((SELECT code FROM public.licences
                                      WHERE organisation = '00000000-0000-4000-f000-000000000001'),
                                    current_date - 30, 'test : hors grace') IS NOT NULL,
          'renouvellement vers -30 jours');
SELECT is(public.verifier_licence('00000000-0000-4000-f000-000000000001', 'dashboard'),
          'expiree', 'valide_au depasse la grace : expiree');

-- 19. Journal des licences : append-only.
SELECT throws_ok(
  $$DELETE FROM public.journal_licences WHERE evenement = 'CREATION'$$,
  NULL,
  'journal_licences est append-only : modification refusee');

SELECT * FROM finish();
ROLLBACK;
