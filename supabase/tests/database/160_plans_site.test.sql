-- Tests (D-206 proposee) : plans de site recales (migration
-- 20261217090000_plans_site). Calcul de la transformation affine et des
-- residus en metres, droits d'ecriture, perimetre site, separation auteur /
-- personne qui cale / validateur, seuil parametrable (sans valeur par
-- defaut), pieces jointes objet plan_site, journal append-only.
-- Coordonnees de test synthetiques (aucun lieu reel). Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(53);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO authenticated;

-- Point de calage synthetique : pixel (x, y) place par une affine connue
-- (2 m par pixel, y vers le bas) autour d'une origine Web Mercator
-- arbitraire, avec un decalage optionnel en metres (dx vers l'est).
CREATE FUNCTION pg_temp.pt(p_x double precision, p_y double precision, p_dx double precision DEFAULT 0) RETURNS jsonb
LANGUAGE sql AS $$
  SELECT jsonb_build_object('x', p_x, 'y', p_y,
    'lng', degrees((-1335000 + 2 * p_x + p_dx) / 6378137),
    'lat', degrees(2 * atan(exp((1120000 - 2 * p_y) / 6378137)) - pi() / 2));
$$;
GRANT EXECUTE ON FUNCTION pg_temp.pt(double precision, double precision, double precision) TO authenticated;

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d206-000000000001', 'auteur.d206@exemple.invalid'),
  ('00000000-0000-4000-d206-000000000002', 'valideur.d206@exemple.invalid'),
  ('00000000-0000-4000-d206-000000000003', 'autre-site.d206@exemple.invalid'),
  ('00000000-0000-4000-d206-000000000004', 'lecteur-gps.d206@exemple.invalid'),
  ('00000000-0000-4000-d206-000000000005', 'admin.d206@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d206-0000000000a1', 'Site test S1 D206', 'mine'),
  ('00000000-0000-4000-d206-0000000000a2', 'Site test S2 D206', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d206-000000000001', 'operations_manager', 'Auteur D206', 'active', '00000000-0000-4000-d206-0000000000a1'),
  ('00000000-0000-4000-d206-000000000002', 'operations_manager', 'Valideur D206', 'active', '00000000-0000-4000-d206-0000000000a1'),
  ('00000000-0000-4000-d206-000000000003', 'operations_manager', 'Autre site D206', 'active', '00000000-0000-4000-d206-0000000000a2'),
  ('00000000-0000-4000-d206-000000000004', 'operations_manager', 'Lecteur GPS D206', 'active', '00000000-0000-4000-d206-0000000000a1'),
  ('00000000-0000-4000-d206-000000000005', 'admin', 'Admin D206', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id, full_name = EXCLUDED.full_name;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-d206-000000000001', 'settings', 'ecriture'),
  ('00000000-0000-4000-d206-000000000002', 'settings', 'ecriture'),
  ('00000000-0000-4000-d206-000000000003', 'settings', 'ecriture'),
  ('00000000-0000-4000-d206-000000000004', 'settings', 'aucun'),
  ('00000000-0000-4000-d206-000000000004', 'trips', 'aucun'),
  ('00000000-0000-4000-d206-000000000004', 'gps_tracking', 'lecture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

-- 1. Socle et API ---------------------------------------------------------------------
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.plans_site'::regclass)
          AND (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.journal_cartographie'::regclass), 'RLS active : plans_site, journal_cartographie');
SELECT is((SELECT count(*)::int FROM information_schema.role_table_grants WHERE grantee IN ('anon', 'authenticated')
            AND privilege_type IN ('INSERT', 'UPDATE', 'DELETE', 'TRUNCATE') AND table_name IN ('plans_site', 'journal_cartographie')), 0,
  'aucune ecriture directe sur les plans et le journal');
SELECT ok(has_function_privilege('authenticated', 'public.enregistrer_calage_plan(uuid, jsonb, text)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.creer_plan_site(uuid, text, text, date, numeric)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.journaliser_cartographie(text, uuid, uuid, text, jsonb, jsonb, text)', 'EXECUTE'),
  'API : ecriture par fonctions, journal interne');

-- 2. Calcul de la transformation affine et des residus ------------------------------
SELECT ok((SELECT abs((c -> 'transformation' ->> 'a')::float - 2) < 1e-6 AND abs((c -> 'transformation' ->> 'e')::float + 2) < 1e-6
                  AND abs((c -> 'transformation' ->> 'b')::float) < 1e-6 AND abs((c -> 'transformation' ->> 'd')::float) < 1e-6
                  AND abs((c -> 'transformation' ->> 'c')::float + 1335000) < 1e-3 AND abs((c -> 'transformation' ->> 'f')::float - 1120000) < 1e-3
             FROM (SELECT public.plan_calculer_calage(jsonb_build_array(pg_temp.pt(0, 0), pg_temp.pt(1000, 0), pg_temp.pt(0, 800), pg_temp.pt(900, 700))) c) s),
  'affine retrouvee par moindres carres (2 m par pixel, y vers le bas)');
SELECT ok((SELECT (c ->> 'erreur_max_m')::numeric < 0.01 AND (c ->> 'controle')::boolean AND jsonb_array_length(c -> 'residus') = 4
             FROM (SELECT public.plan_calculer_calage(jsonb_build_array(pg_temp.pt(0, 0), pg_temp.pt(1000, 0), pg_temp.pt(0, 800), pg_temp.pt(900, 700))) c) s),
  '4 points coherents : residus nuls, controle possible');
SELECT ok((SELECT (c ->> 'erreur_max_m')::numeric > 1 AND (c ->> 'erreur_max_m')::numeric < 30
                  AND (c ->> 'erreur_rms_m')::numeric <= (c ->> 'erreur_max_m')::numeric
             FROM (SELECT public.plan_calculer_calage(jsonb_build_array(pg_temp.pt(0, 0), pg_temp.pt(1000, 0), pg_temp.pt(0, 800), pg_temp.pt(900, 700, 30))) c) s),
  'un point decale de 30 m : residu en metres (geodesique) positif et borne');
SELECT ok((SELECT NOT (c ->> 'controle')::boolean AND (c ->> 'erreur_max_m')::numeric = 0
             FROM (SELECT public.plan_calculer_calage(jsonb_build_array(pg_temp.pt(0, 0), pg_temp.pt(1000, 0), pg_temp.pt(0, 800, 50))) c) s),
  '3 points : calage exact par construction, signale sans controle');
SELECT throws_ok($$SELECT public.plan_calculer_calage(jsonb_build_array(pg_temp.pt(0, 0), pg_temp.pt(100, 100), pg_temp.pt(200, 200)))$$,
  '22023', NULL, 'points de l''image alignes refuses');
SELECT throws_ok($$SELECT public.plan_calculer_calage(jsonb_build_array(pg_temp.pt(0, 0), pg_temp.pt(100, 0)))$$,
  '22023', NULL, 'moins de 3 points refuses');
SELECT throws_ok($$SELECT public.plan_calculer_calage(jsonb_build_array(pg_temp.pt(0, 0), pg_temp.pt(50000, 0), pg_temp.pt(0, 800))))$$,
  '22023', NULL, 'pixel hors borne (40000) refuse proprement');
SELECT throws_ok($$SELECT public.plan_calculer_calage('[{"x": 1, "y": 2, "lat": 95, "lng": 0}, {"x": 5, "y": 2, "lat": 1, "lng": 0}, {"x": 1, "y": 9, "lat": 0, "lng": 1}]'::jsonb)$$,
  '22023', NULL, 'latitude hors domaine refusee');

-- 3. Creation : droits et perimetre ------------------------------------------------
SET LOCAL ROLE authenticated;
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000003');
SELECT throws_ok($$SELECT public.creer_plan_site('00000000-0000-4000-d206-0000000000a1', 'Plan hors site', 'Test')$$,
  '42501', 'Site hors de votre perimetre', 'creation refusee hors du perimetre site');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000004');
SELECT throws_ok($$SELECT public.creer_plan_site('00000000-0000-4000-d206-0000000000a1', 'Plan lecteur', 'Test')$$,
  '42501', NULL, 'creation refusee sans droit settings en ecriture');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000001');
SELECT throws_ok($$SELECT public.creer_plan_site('00000000-0000-4000-d206-0000000000a1', 'Plan sans source', ' ')$$,
  '22023', NULL, 'source du document obligatoire');
SELECT lives_ok($$SELECT public.creer_plan_site('00000000-0000-4000-d206-0000000000a1', 'Plan P1 D206', 'Document de test', '2026-01-15')$$,
  'creation par l''auteur du site');
SELECT lives_ok($$SELECT public.creer_plan_site('00000000-0000-4000-d206-0000000000a1', 'Plan P2 D206', 'Document de test')$$,
  'deuxieme plan (date inconnue admise)');
SELECT is((SELECT statut FROM public.plans_site WHERE nom = 'Plan P1 D206'), 'brouillon', 'un plan nait brouillon');

-- 4. Image : piece jointe plan_site ------------------------------------------------
SELECT ok((public.enregistrer_piece_jointe('plan_site', (SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'),
             'plan.png', 'image/png', 1000, NULL) ->> 'chemin') LIKE 'plan_site/%', 'depot de piece jointe admis sur un plan brouillon');
RESET ROLE;
CREATE TEMP TABLE ids_plans AS SELECT id, nom FROM public.plans_site WHERE nom LIKE 'Plan P_ D206';
GRANT SELECT ON ids_plans TO authenticated;
INSERT INTO public.pieces_jointes (id, objet_type, objet_id, module, site_id, chemin, nom, type_mime, taille, statut, depose_par, confirme_le)
SELECT '00000000-0000-4000-d206-0000000000f1', 'plan_site', p.id, 'settings', p.site_id, 'plan_site/test-d206/f1.png', 'plan.png', 'image/png', 1000, 'deposee',
       '00000000-0000-4000-d206-000000000001', now() FROM public.plans_site p WHERE p.nom = 'Plan P1 D206';
INSERT INTO public.pieces_jointes (id, objet_type, objet_id, module, site_id, chemin, nom, type_mime, taille, statut, depose_par, confirme_le)
SELECT '00000000-0000-4000-d206-0000000000f2', 'plan_site', p.id, 'settings', p.site_id, 'plan_site/test-d206/f2.pdf', 'plan.pdf', 'application/pdf', 1000, 'deposee',
       '00000000-0000-4000-d206-000000000001', now() FROM public.plans_site p WHERE p.nom = 'Plan P1 D206';
INSERT INTO public.pieces_jointes (id, objet_type, objet_id, module, site_id, chemin, nom, type_mime, taille, statut, depose_par, confirme_le)
SELECT '00000000-0000-4000-d206-0000000000f3', 'plan_site', p.id, 'settings', p.site_id, 'plan_site/test-d206/f3.png', 'plan2.png', 'image/png', 1000, 'deposee',
       '00000000-0000-4000-d206-000000000001', now() FROM public.plans_site p WHERE p.nom = 'Plan P2 D206';
SET LOCAL ROLE authenticated;
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000001');
SELECT throws_ok($$SELECT public.enregistrer_calage_plan((SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'),
  jsonb_build_array(pg_temp.pt(0, 0), pg_temp.pt(1000, 0), pg_temp.pt(0, 800)))$$, '22023', NULL, 'calage refuse avant l''image');
SELECT throws_ok($$SELECT public.rattacher_image_plan((SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'), '00000000-0000-4000-d206-0000000000f2', 2000, 1600)$$,
  '22023', NULL, 'un PDF n''est pas une image de plan');
SELECT throws_ok($$SELECT public.rattacher_image_plan((SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'), '00000000-0000-4000-d206-0000000000f3', 2000, 1600)$$,
  'P0002', NULL, 'piece d''un autre plan refusee');
SELECT lives_ok($$SELECT public.rattacher_image_plan((SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'), '00000000-0000-4000-d206-0000000000f1', 2000, 1600)$$,
  'image png rattachee');
SELECT lives_ok($$SELECT public.rattacher_image_plan((SELECT id FROM public.plans_site WHERE nom = 'Plan P2 D206'), '00000000-0000-4000-d206-0000000000f3', 2000, 1600)$$,
  'image du deuxieme plan');

-- 5. Calage et seuil --------------------------------------------------------------
SELECT throws_ok($$SELECT public.enregistrer_calage_plan((SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'),
  jsonb_build_array(pg_temp.pt(0, 0), pg_temp.pt(3000, 0), pg_temp.pt(0, 800)))$$, '22023', NULL, 'point hors de l''image refuse');
SELECT throws_ok($$SELECT public.definir_seuil_calage_plans(5, 'Essai')$$, '42501', NULL, 'seuil reserve a l''administrateur');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000005');
SELECT lives_ok($$SELECT public.definir_seuil_calage_plans(5, 'Seuil de test')$$, 'seuil de 5 m pose par l''administrateur, motive');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000001');
SELECT throws_ok($$SELECT public.enregistrer_calage_plan((SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'),
  jsonb_build_array(pg_temp.pt(0, 0), pg_temp.pt(1000, 0), pg_temp.pt(0, 800), pg_temp.pt(900, 700, 30)))$$,
  '22023', NULL, 'calage refuse au-dela du seuil');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000005');
SELECT lives_ok($$SELECT public.definir_seuil_calage_plans(NULL, 'Retour sans seuil')$$, 'seuil retire : erreur seulement affichee');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000001');
SELECT ok((public.enregistrer_calage_plan((SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'),
  jsonb_build_array(pg_temp.pt(0, 0), pg_temp.pt(1000, 0), pg_temp.pt(0, 800), pg_temp.pt(900, 700, 30))) ->> 'erreur_max_m')::numeric > 1,
  'sans seuil, le calage imprecis est enregistre avec son erreur');
SELECT lives_ok($$SELECT public.enregistrer_calage_plan((SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'),
  jsonb_build_array(pg_temp.pt(0, 0), pg_temp.pt(1000, 0), pg_temp.pt(0, 800), pg_temp.pt(900, 700)))$$, 'recalage d''un brouillon');
SELECT ok((SELECT erreur_max_m < 0.01 AND cale_par = '00000000-0000-4000-d206-000000000001' AND jsonb_array_length(residus) = 4
                  AND seuil_applique_m IS NULL FROM public.plans_site WHERE nom = 'Plan P1 D206'),
  'calage enregistre : residus, erreur, personne qui a cale, seuil applique');

-- 6. Separation des taches ---------------------------------------------------------
SELECT throws_ok($$SELECT public.valider_plan_site((SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'))$$,
  '42501', NULL, 'l''auteur ne valide pas son plan');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000002');
SELECT lives_ok($$SELECT public.enregistrer_calage_plan((SELECT id FROM public.plans_site WHERE nom = 'Plan P2 D206'),
  jsonb_build_array(pg_temp.pt(0, 0), pg_temp.pt(1000, 0), pg_temp.pt(0, 800), pg_temp.pt(900, 700)))$$, 'P2 cale par une deuxieme personne');
SELECT throws_ok($$SELECT public.valider_plan_site((SELECT id FROM public.plans_site WHERE nom = 'Plan P2 D206'))$$,
  '42501', NULL, 'la personne qui a cale ne valide pas');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000001');
SELECT throws_ok($$SELECT public.valider_plan_site((SELECT id FROM public.plans_site WHERE nom = 'Plan P2 D206'))$$,
  '42501', NULL, 'cale par B, l''auteur A ne valide pas non plus');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000003');
SELECT throws_ok($$SELECT public.valider_plan_site((SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'))$$,
  'P0002', 'Plan introuvable', 'plan hors perimetre : invisible, donc introuvable pour la validation');
SELECT throws_ok($$SELECT public.valider_plan_site((SELECT id FROM ids_plans WHERE nom = 'Plan P1 D206'))$$,
  '42501', 'Site hors de votre perimetre', 'identifiant connu : validation refusee hors du perimetre site');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000002');
SELECT lives_ok($$SELECT public.valider_plan_site((SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'))$$,
  'validation par une autre personne du site');
SELECT throws_ok($$SELECT public.enregistrer_calage_plan((SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'),
  jsonb_build_array(pg_temp.pt(0, 0), pg_temp.pt(1000, 0), pg_temp.pt(0, 800)))$$, '22023', NULL, 'plan valide : calage fige');
SELECT lives_ok($$SELECT public.definir_opacite_plan((SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'), 0.4)$$,
  'opacite par defaut modifiable sur un plan valide');

-- 7. Lecture : perimetre et statut --------------------------------------------------
RESET ROLE;
SELECT to_regclass('storage.objects') IS NOT NULL AS stockage \gset
\if :stockage
INSERT INTO storage.objects (bucket_id, name, metadata) VALUES
  ('pieces', 'plan_site/test-d206/f1.png', '{"size": 1000, "mimetype": "image/png"}'),
  ('pieces', 'plan_site/test-d206/f3.png', '{"size": 1000, "mimetype": "image/png"}');
SET LOCAL ROLE authenticated;
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000004');
SELECT is((SELECT count(*)::int FROM storage.objects WHERE name = 'plan_site/test-d206/f3.png'), 0,
  'storage : image d''un plan brouillon illisible par le lecteur GPS');
SELECT is((SELECT count(*)::int FROM storage.objects WHERE name = 'plan_site/test-d206/f1.png'), 1,
  'storage : image du plan valide lisible par le lecteur GPS');
\else
SET LOCAL ROLE authenticated;
SELECT skip('tables storage absentes : lecture du fichier non verifiee', 2);
\endif
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000004');
SELECT is((SELECT count(*)::int FROM public.journal_cartographie WHERE objet_type = 'plan_site'), 0,
  'journal des plans reserve au module settings (lecteur GPS : rien)');
SELECT is((SELECT array_agg(nom ORDER BY nom) FROM public.v_plans_site), ARRAY['Plan P1 D206'],
  'lecteur GPS : plan valide visible, brouillon masque');
SELECT is((SELECT count(*)::int FROM public.pieces_jointes WHERE objet_type = 'plan_site' AND id = '00000000-0000-4000-d206-0000000000f1'), 1,
  'image du plan valide lisible par le lecteur GPS');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000003');
SELECT is((SELECT count(*)::int FROM public.plans_site), 0, 'autre site : aucun plan visible');
SELECT is((SELECT count(*)::int FROM public.journal_cartographie WHERE objet_type = 'plan_site'), 0, 'autre site : journal masque');

-- 8. Retrait et journal -----------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000001');
SELECT throws_ok($$SELECT public.retirer_plan_site((SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'), ' ')$$,
  '22023', NULL, 'retrait sans motif refuse');
SELECT lives_ok($$SELECT public.retirer_plan_site((SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206'), 'Plan remplace')$$,
  'retrait motive');
SELECT is((SELECT array_agg(action ORDER BY id) FROM public.journal_cartographie
            WHERE objet_id = (SELECT id FROM public.plans_site WHERE nom = 'Plan P1 D206')),
  ARRAY['creation', 'image', 'calage', 'calage', 'validation', 'opacite', 'retrait'],
  'journal : chaque ecriture du plan, dans l''ordre');
RESET ROLE;
UPDATE public.pieces_jointes SET annule_par = '00000000-0000-4000-d206-000000000001', annule_le = now(), motif_annulation = 'Image erronee'
 WHERE id = '00000000-0000-4000-d206-0000000000f3';
SET LOCAL ROLE authenticated;
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000005');
SELECT throws_ok($$SELECT public.valider_plan_site((SELECT id FROM public.plans_site WHERE nom = 'Plan P2 D206'))$$,
  '22023', NULL, 'image annulee : validation refusee');
RESET ROLE;
SELECT throws_ok($$UPDATE public.journal_cartographie SET motif = 'x'$$, '42501', NULL, 'journal immuable');
SELECT throws_ok($$DELETE FROM public.plans_site$$, '42501', NULL, 'un plan ne se supprime pas');

SELECT * FROM finish();
ROLLBACK;
