-- Tests SIGTB ENTERPRISE Lot 2 : ancre de tenancy par organisation (mode observation,
-- migration 20270105090000). Rien ne se bloque encore ; on verifie que les fonctions
-- de lecture voient les bonnes organisations, que les franchissements s'observent dans
-- journal_tenancy, que le journal est append-only et que site_permis garde son
-- comportement exact (zero changement de regle).
-- Tout est annule en fin de transaction.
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

SELECT plan(20);

-- Fabrique : deux organisations, deux sites, trois profils (admin A, agent A, agent B).
INSERT INTO public.organisations (id, raison_sociale, statut) VALUES
  ('00000000-0000-4000-e000-000000000001', 'Organisation A (test tenancy)', 'active'),
  ('00000000-0000-4000-e000-000000000002', 'Organisation B (test tenancy)', 'active');

INSERT INTO public.sites (id, name, type, organisation_id) VALUES
  ('00000000-0000-4000-e000-000000000011', 'Site A1 (test tenancy)', 'mine',
   '00000000-0000-4000-e000-000000000001'),
  ('00000000-0000-4000-e000-000000000022', 'Site B1 (test tenancy)', 'mine',
   '00000000-0000-4000-e000-000000000002');

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-e000-000000000101', 'admin-a.tenancy@exemple.invalid'),
  ('00000000-0000-4000-e000-000000000102', 'agent-a.tenancy@exemple.invalid'),
  ('00000000-0000-4000-e000-000000000103', 'agent-b.tenancy@exemple.invalid');

INSERT INTO public.profiles (id, role, full_name, status, email, site_id, organisation_id) VALUES
  ('00000000-0000-4000-e000-000000000101', 'admin', 'Admin A', 'active',
   'admin-a.tenancy@exemple.invalid', '00000000-0000-4000-e000-000000000011',
   '00000000-0000-4000-e000-000000000001'),
  ('00000000-0000-4000-e000-000000000102', 'driver', 'Agent A', 'active',
   'agent-a.tenancy@exemple.invalid', '00000000-0000-4000-e000-000000000011',
   '00000000-0000-4000-e000-000000000001'),
  ('00000000-0000-4000-e000-000000000103', 'driver', 'Agent B', 'active',
   'agent-b.tenancy@exemple.invalid', '00000000-0000-4000-e000-000000000022',
   '00000000-0000-4000-e000-000000000002');

-- 1-2. organisation_utilisateur() : la bonne organisation par profil.
SELECT pg_temp.se_connecter('00000000-0000-4000-e000-000000000102');
SELECT is(public.organisation_utilisateur(),
          '00000000-0000-4000-e000-000000000001'::uuid,
          'agent A : organisation_utilisateur = organisation A');
SELECT pg_temp.se_connecter('00000000-0000-4000-e000-000000000103');
SELECT is(public.organisation_utilisateur(),
          '00000000-0000-4000-e000-000000000002'::uuid,
          'agent B : organisation_utilisateur = organisation B');

-- 3-5. est_admin_organisation : l'admin de A est borne a A (pas B, pas sans org).
SELECT pg_temp.se_connecter('00000000-0000-4000-e000-000000000101');
SELECT is(public.est_admin_organisation('00000000-0000-4000-e000-000000000001'), true,
          'admin A : est_admin_organisation(A) vrai');
SELECT is(public.est_admin_organisation('00000000-0000-4000-e000-000000000002'), false,
          'admin A : est_admin_organisation(B) faux (borne a son organisation)');
SELECT is(public.est_admin_organisation(NULL), false,
          'admin A : est_admin_organisation(NULL) faux');

-- 6-8. site_est_de_sorganisation : les sites restent dans leur organisation.
SELECT is(public.site_est_de_sorganisation('00000000-0000-4000-e000-000000000011',
          '00000000-0000-4000-e000-000000000001'), true,
          'site A1 appartient a l''organisation A');
SELECT is(public.site_est_de_sorganisation('00000000-0000-4000-e000-000000000022',
          '00000000-0000-4000-e000-000000000001'), false,
          'site B1 n''appartient pas a l''organisation A');
SELECT is(public.site_est_de_sorganisation(NULL, '00000000-0000-4000-e000-000000000001'), false,
          'site NULL : faux, sans erreur');

-- 9. Affectation cross-org : constat d'observation dans journal_tenancy, sans blocage.
SET LOCAL ROLE postgres;
SELECT lives_ok(
  $$INSERT INTO public.affectations_sites (utilisateur, site_id, debut, motif)
    VALUES ('00000000-0000-4000-e000-000000000102',
            '00000000-0000-4000-e000-000000000022', current_date,
            'test observation : affectation cross-org')$$,
  'l''affectation cross-org passe encore (mode observation, rien ne se bloque)');
SELECT is((SELECT count(*) FROM public.journal_tenancy
            WHERE sujet = 'affectation'
              AND contexte->>'utilisateur' = '00000000-0000-4000-e000-000000000102'),
          1::bigint,
          'le franchissement d''organisation est constate dans journal_tenancy');

-- 10. site_permis : comportement inchange (zero changement de regle).
SELECT pg_temp.se_connecter('00000000-0000-4000-e000-000000000102');
SET LOCAL ROLE authenticated;
SELECT is(public.site_permis('00000000-0000-4000-e000-000000000011'), true,
          'site_permis : site du profil toujours permis');
SELECT is(public.site_permis('00000000-0000-4000-e000-000000000022'), false,
          'lot 2b : le site d''une autre organisation reste refuse malgre l''affectation (site_permis borne organisation)');

-- Le garde du Lot 2b refuse l''affectation cross-org faite via la fonction
-- officielle, par un administrateur de l''organisation A.
SELECT pg_temp.se_connecter('00000000-0000-4000-e000-000000000101');
SET LOCAL ROLE authenticated;
SELECT throws_ok(
  $$SELECT public.affecter_site('00000000-0000-4000-e000-000000000102',
            '00000000-0000-4000-e000-000000000022', current_date, NULL, 'tentative cross-org')$$,
  NULL,
  'affecter_site : le site appartient a une autre organisation');
SELECT is((SELECT count(*) FROM public.affectations_sites
            WHERE utilisateur = '00000000-0000-4000-e000-000000000102'
              AND site_id = '00000000-0000-4000-e000-000000000022'),
          1::bigint,
          'une seule affectation cross-org : celle inseree en observation ; le refus de la fonction n''a rien ajoute');

-- Meme cas pour un profil SANS site, affecte cross-org.
RESET ROLE;
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-e000-000000000104', 'global.tenancy@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, email, organisation_id) VALUES
  ('00000000-0000-4000-e000-000000000104', 'driver', 'Agent Global', 'active',
   'global.tenancy@exemple.invalid',
   '00000000-0000-4000-e000-000000000001');
SELECT lives_ok(
  $$INSERT INTO public.affectations_sites (utilisateur, site_id, debut, motif)
    VALUES ('00000000-0000-4000-e000-000000000104',
            '00000000-0000-4000-e000-000000000022', current_date,
            'test observation : profil global affecte cross-org')$$,
  'affectation cross-org d''un profil sans site : passe (observation)');
SELECT pg_temp.se_connecter('00000000-0000-4000-e000-000000000104');
SET LOCAL ROLE authenticated;
SELECT is(public.site_permis('00000000-0000-4000-e000-000000000022'), false,
          'lot 2b : un profil d''organisation A ne lit jamais un site de l''organisation B, meme affecte');

-- 12-13. journal append-only : modifier ou effacer echoue. La tentative se fait
-- en role proprietaire : pour un simple connecte, la RLS masque les lignes et
-- l'UPDATE reussirait a zero ligne sans erreur (piege connu du depot).
RESET ROLE;
SELECT throws_ok(
  $$UPDATE public.journal_tenancy SET constat = 'efface' WHERE sujet = 'affectation'$$,
  NULL,
  'journal_tenancy est append-only : modification refusee');
SELECT throws_ok(
  $$DELETE FROM public.journal_tenancy WHERE sujet = 'affectation'$$,
  NULL,
  'journal_tenancy est append-only : effacement refuse');

-- 14. verifier_tenancy() : l'agent simple est refuse, l'admin passe.
SELECT throws_ok(
  $$SELECT public.verifier_tenancy()$$,
  NULL,
  'verifier_tenancy : refuse a un non-admin');
SELECT pg_temp.se_connecter('00000000-0000-4000-e000-000000000101');
SELECT ok(public.verifier_tenancy() >= 0,
          'verifier_tenancy : l''admin peut lancer le scan (constats ou zero)');

SELECT * FROM finish();
ROLLBACK;
