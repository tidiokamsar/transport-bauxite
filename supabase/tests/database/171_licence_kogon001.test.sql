-- Tests SIGTB ENTERPRISE Lot 5 : licence historique KOGON-001 (migration
-- 20270108090000, seme durant le rejeu puisque l'organisation reelle existe).
-- On verifie la presence, la signature, le perimetre (droits existants repris,
-- module editeur exclu) et l'idempotence de la re-signature.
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

CREATE FUNCTION pg_temp.org_kogon() RETURNS uuid
LANGUAGE sql AS $$
  SELECT id FROM public.organisations WHERE raison_sociale = 'Kogon Mining SARL' LIMIT 1;
$$;

SELECT plan(11);

-- 1-2. La licence semee par la migration existe, active, en un seul exemplaire.
SELECT ok((SELECT pg_temp.org_kogon()) IS NOT NULL,
          'l''organisation reelle Kogon Mining SARL existe dans le rejeu');
SELECT is((SELECT count(*)::int FROM public.licences WHERE code = 'KOGON-001'), 1,
          'KOGON-001 : un seul exemplaire');

-- 3-4. Signee et active.
SELECT is((SELECT statut FROM public.licences WHERE code = 'KOGON-001'), 'active',
          'KOGON-001 : active');
SELECT is((SELECT signature IS NOT NULL AND payload IS NOT NULL
             FROM public.licences WHERE code = 'KOGON-001'), true,
          'KOGON-001 : signee (payload et signature presents)');

-- 5-6. Un utilisateur KOGON (org reelle) : permis, et site permis.
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-9000-0000000000a1', 'admin.kogon.g5@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, email, organisation_id) VALUES
  ('00000000-0000-4000-9000-0000000000a1', 'admin', 'Admin KOGON (test)', 'active',
   'admin.kogon.g5@exemple.invalid', (SELECT pg_temp.org_kogon()));
INSERT INTO public.sites (id, name, type, organisation_id) VALUES
  ('00000000-0000-4000-9000-000000000051', 'Site KOGON (test)', 'mine', (SELECT pg_temp.org_kogon()));
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-0000000000a1');
SELECT is(public.verifier_licence((SELECT pg_temp.org_kogon()), 'dashboard'), 'permis',
          'KOGON-001 : dashboard permis (perimetre existant repris)');
SELECT is(public.site_permis('00000000-0000-4000-9000-000000000051'), true,
          'site_permis : le site KOGON reste permis pour son admin');

-- 7. Le module editeur n'est jamais souscrit dans une licence cliente.
SELECT is((SELECT 'editeur' = ANY (modules) FROM public.licences WHERE code = 'KOGON-001'), false,
          'KOGON-001 : le module editeur n''est pas souscrit');

-- 8. La re-signature est idempotente (pas de doublon, signature toujours valide).
SELECT lives_ok($$SELECT public.signer_licence(
                   (SELECT id FROM public.licences WHERE code = 'KOGON-001'))$$,
                're-signature sans erreur');
SELECT is((SELECT statut FROM public.licences WHERE code = 'KOGON-001'), 'active',
          'KOGON-001 : toujours active apres re-signature');

-- 10-11. Licence de l'organisation de demonstration (recette seulement).
SELECT ok((SELECT count(*) = 0
             FROM public.organisations o
            WHERE o.raison_sociale LIKE '%(exemple)%'
              AND NOT EXISTS (SELECT 1 FROM public.licences l WHERE l.organisation = o.id)),
          'l''organisation de demonstration possede une licence (si elle existe)');
SELECT ok((SELECT count(*) = 0
             FROM public.organisations o
            WHERE o.raison_sociale LIKE '%(exemple)%'
              AND NOT EXISTS (SELECT 1 FROM public.licences l
                               WHERE l.organisation = o.id AND 'trips' = ANY (l.modules))),
          'la licence de demonstration couvre trips');

SELECT * FROM finish();
ROLLBACK;
-- Lot 5 (suite) : l'organisation de demonstration (si presente) possede sa
-- licence signee et son perimetre couvre les modules de la demonstration.
-- (La demonstration est propre a la recette : en production, no-op.)
