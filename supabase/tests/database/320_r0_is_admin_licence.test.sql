-- Tests R0 du recentrage : is_admin() bornee a la licence de l'organisation
-- (migrations 20270113100000_admin_borne_licence et
-- 20270116090000_r0_is_admin_borne_licence). Aucun test ne couvrait la borne :
-- une base ou elle manquait (recette) passait au vert.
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

SELECT plan(8);

-- 0. Precondition : l'organisation reelle et sa licence active existent
--    (semees par 20270108090000, comme au test 171).
SELECT ok((SELECT count(*) > 0 FROM public.licences
            WHERE organisation = (SELECT pg_temp.org_kogon()) AND statut = 'active'),
          'precondition : Kogon Mining SARL a une licence active');

-- 1-2. Definition : SECURITY DEFINER, search_path vide, borne de licence.
SELECT is((SELECT prosecdef FROM pg_proc WHERE oid = 'public.is_admin()'::regprocedure), true,
          'is_admin : SECURITY DEFINER');
SELECT ok((SELECT pg_get_functiondef('public.is_admin()'::regprocedure) LIKE '%licence_module_permis%'
              AND (SELECT proconfig FROM pg_proc WHERE oid = 'public.is_admin()'::regprocedure)
                  @> ARRAY['search_path=""']),
          'is_admin : bornee a la licence, search_path vide');

-- Comptes de test : un admin rattache a KOGON, un admin sans organisation.
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-9000-0000000003a1', 'admin.r0.kogon@exemple.invalid'),
  ('00000000-0000-4000-9000-0000000003a2', 'admin.r0.sansorg@exemple.invalid'),
  ('00000000-0000-4000-9000-0000000003a3', 'exploit.r0.sansorg@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, email, organisation_id) VALUES
  ('00000000-0000-4000-9000-0000000003a1', 'admin', 'Admin R0 KOGON (test)', 'active',
   'admin.r0.kogon@exemple.invalid', (SELECT pg_temp.org_kogon())),
  ('00000000-0000-4000-9000-0000000003a2', 'admin', 'Admin R0 sans organisation (test)', 'active',
   'admin.r0.sansorg@exemple.invalid', NULL),
  ('00000000-0000-4000-9000-0000000003a3', 'operations_manager', 'Exploitation R0 (test)', 'active',
   'exploit.r0.sansorg@exemple.invalid', NULL);
-- Un declencheur peut rattacher le profil a une organisation : on fixe
-- l'absence d'organisation explicitement.
UPDATE public.profiles SET organisation_id = NULL
 WHERE id IN ('00000000-0000-4000-9000-0000000003a2', '00000000-0000-4000-9000-0000000003a3');

-- 3. Licence active : l'admin de l'organisation est admin.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-0000000003a1');
SELECT is(public.is_admin(), true, 'admin KOGON, licence active : is_admin vrai');

-- 4. Licence suspendue : il ne l'est plus. Le statut fait partie du contenu
--    signe : on re-signe apres la modification (role postgres du test), sinon
--    verifier_licence repondrait « signature_invalide » et non « suspendue ».
UPDATE public.licences SET statut = 'suspendue' WHERE organisation = (SELECT pg_temp.org_kogon());
SELECT public.signer_licence(id) FROM public.licences WHERE organisation = (SELECT pg_temp.org_kogon());
SELECT is(public.verifier_licence((SELECT pg_temp.org_kogon()), NULL), 'suspendue',
          'licence KOGON suspendue (controle du test)');
SELECT is(public.is_admin(), false, 'admin KOGON, licence suspendue : is_admin faux');

-- 6. Sans organisation : comportement historique conserve.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-0000000003a2');
SELECT is(public.is_admin(), true, 'admin sans organisation : is_admin vrai');

-- 7. Profil non admin : faux.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-0000000003a3');
SELECT is(public.is_admin(), false, 'profil non admin : is_admin faux');

SELECT * FROM finish();
ROLLBACK;
