-- Test permanent de securite (T0-11, D-191). Echoue si une regle du socle
-- se degrade : chemin de recherche des fonctions SECURITY DEFINER, fonctions
-- appelables sans compte, RLS, politiques d'ecriture ouvertes.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(5);

SELECT is((SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY 1) FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND p.prosecdef
              AND NOT EXISTS (SELECT 1 FROM unnest(coalesce(p.proconfig, '{}')) c WHERE c LIKE 'search_path=%')),
  NULL, 'toute fonction SECURITY DEFINER de public a un search_path fige');

-- Liste blanche : fonctions d'appareil a jeton (D-152, D-156, D-159) et gardes
-- lues par les politiques (D-083). Toute autre entree exige une decision.
SELECT is((SELECT string_agg(p.oid::regprocedure::text, ', ' ORDER BY 1) FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND p.prokind IN ('f', 'p')
              AND has_function_privilege('anon', p.oid, 'EXECUTE')
              AND p.proname NOT LIKE 'appareil\_%'
              AND p.proname NOT IN ('declarer_arrivee', 'declarer_evenement_terrain', 'declarer_pause',
                                    'is_admin', 'has_module_write',
                                    'piece_stockage_depot_permis', 'piece_stockage_lecture_permis',
                                    -- SIGTB ENTERPRISE : service public de verification
                                    -- d'un document officiel (mandat section 17) :
                                    -- rend les faits de fiabilite, jamais les donnees.
                                    'verifier_document')
              AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = p.oid AND d.deptype = 'e')),
  NULL, 'aucune fonction de public executable sans compte hors liste blanche');

SELECT is((SELECT string_agg(c.relname, ', ' ORDER BY 1) FROM pg_class c
            WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' AND NOT c.relrowsecurity
              AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = c.oid AND d.deptype = 'e')),
  NULL, 'RLS active sur toute table de public');

SELECT is((SELECT string_agg(c.relname, ', ' ORDER BY 1) FROM pg_class c
            WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' AND c.relrowsecurity
              AND NOT EXISTS (SELECT 1 FROM pg_policy pol WHERE pol.polrelid = c.oid)),
  NULL, 'aucune table a RLS active sans politique');

SELECT is((SELECT string_agg(tablename || '.' || policyname, ', ' ORDER BY 1) FROM pg_policies
            WHERE schemaname = 'public' AND cmd <> 'SELECT'
              AND coalesce(qual, 'true') = 'true' AND coalesce(with_check, 'true') = 'true'),
  NULL, 'aucune politique d''ecriture ouverte a tous');

SELECT * FROM finish();
ROLLBACK;
