-- Tests R4 du recentrage (kit 07_FICHES_TERRAIN : reception, chargement de la
-- citerne ; migration 20270120090000_r4_carburant_citerne) : bareme de jauge
-- de cuve et statut d'etalonnage, conversion des jauges par le serveur,
-- compteurs avant/apres du chargement de la citerne, liaison citerne mobile
-- a son engin. Jeu isole ; fuseau UTC ; tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SET LOCAL TimeZone = 'UTC';

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END,
           true);
$$;

SELECT plan(28);

SELECT pg_temp.se_connecter(NULL);
DELETE FROM public.settings WHERE key = 'validation_carburant_separee';

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-9000-000000331a01', 'Site R4 citerne (test)', 'mine'),
  ('00000000-0000-4000-9000-000000331a02', 'Autre site R4 (test)', 'mine');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000331b01', 'TEST-R4-CIT', 'Citerne R4', 0, 'tanker', 'active', '00000000-0000-4000-9000-000000331a01'),
  ('00000000-0000-4000-9000-000000331b02', 'TEST-R4-CIT-B', 'Citerne R4 autre site', 0, 'tanker', 'active', '00000000-0000-4000-9000-000000331a02');
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres) VALUES
  ('00000000-0000-4000-9000-000000331c01', 'TEST-R4-CUVE', 'Cuve fixe R4', 'cuve_fixe', '00000000-0000-4000-9000-000000331a01', 50000),
  ('00000000-0000-4000-9000-000000331c02', 'TEST-R4-CIT', 'Citerne mobile R4', 'citerne_mobile', '00000000-0000-4000-9000-000000331a01', 8000),
  ('00000000-0000-4000-9000-000000331c04', 'TEST-R4-CUVE2', 'Cuve fixe non etalonnee R4', 'cuve_fixe', '00000000-0000-4000-9000-000000331a01', 20000);
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-9000-000000331d01', 'fuel.r4@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000331d01', 'logistician', 'Pompiste R4 (test)', 'active', '00000000-0000-4000-9000-000000331a01')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-9000-000000331d01', 'fuel', 'ecriture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

-- 1-2. Bareme : validations du serveur.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000331d01');
SELECT throws_ok($$SELECT public.definir_bareme_cuve('00000000-0000-4000-9000-000000331c01',
  '[{"hauteur_cm": 100, "volume_litres": 5000}]'::jsonb)$$,
  '22023', 'Bareme : au moins deux points hauteur/volume valides', 'bareme a un seul point : refuse');
SELECT throws_ok($$SELECT public.definir_bareme_cuve('00000000-0000-4000-9000-000000331c01',
  '[{"hauteur_cm": 100, "volume_litres": 5000}, {"hauteur_cm": 100, "volume_litres": 6000}]'::jsonb)$$,
  '22023', 'Bareme : hauteurs uniques', 'bareme avec hauteur dupliquee : refuse');

-- 3. Bareme valide : la cuve devient etalonnee.
SELECT is(public.definir_bareme_cuve('00000000-0000-4000-9000-000000331c01',
  '[{"hauteur_cm": 100, "volume_litres": 5000}, {"hauteur_cm": 150, "volume_litres": 10000},
    {"hauteur_cm": 200, "volume_litres": 15000}]'::jsonb), 3,
  'bareme de trois points enregistre');
SELECT is((SELECT etalonne FROM public.stockages_carburant WHERE id = '00000000-0000-4000-9000-000000331c01'), true,
  'cuve etalonnee apres le bareme');

-- 4-5. Interpolation lineaire du serveur ; hors bareme : NULL, jamais extrapole.
SELECT is(public.volume_bareme('00000000-0000-4000-9000-000000331c01', 125), 7500.00,
  'interpolation lineaire entre deux points du bareme');
SELECT is(public.volume_bareme('00000000-0000-4000-9000-000000331c01', 50), NULL::numeric,
  'hauteur hors bareme : NULL (jamais d''extrapolation)');
SELECT is(public.volume_bareme('00000000-0000-4000-9000-000000331c02', 120), NULL::numeric,
  'cuve non etalonnee : NULL');

-- 6. Reception avec jauges : conversion par le bareme du serveur.
INSERT INTO public.livraisons_carburant_cbg (reference, date_livraison, site_id, volume_litres, prix_litre, devise, document_ref)
VALUES ('TEST-R4-LIV-1', current_date, '00000000-0000-4000-9000-000000331a01', 6000, 8000, 'GNF', 'CERT-R4-0001');
SELECT lives_ok($$SELECT public.receptionner_livraison_cbg(
  (SELECT id FROM public.livraisons_carburant_cbg WHERE reference = 'TEST-R4-LIV-1'),
  '00000000-0000-4000-9000-000000331c01', now(), 6000, 6000, 'jauge', NULL, 120, 180)$$,
  'reception avec jauges avant/apres');
SELECT is((SELECT volume_jauge_litres FROM public.receptions_carburant WHERE stockage_id = '00000000-0000-4000-9000-000000331c01'), 6000.00,
  'volume par jauge converti par le bareme (13000 - 7000)');
SELECT is((SELECT bareme_utilise FROM public.receptions_carburant WHERE stockage_id = '00000000-0000-4000-9000-000000331c01'), true,
  'conversion par le bareme signalee');

-- 7. Jauges sur une cuve non etalonnee : lectures stockees SANS conversion
--    (kit 07) ; le volume mesure declare fait foi, aucun volume suppose.
INSERT INTO public.livraisons_carburant_cbg (reference, date_livraison, site_id, volume_litres, prix_litre, devise, document_ref)
VALUES ('TEST-R4-LIV-2', current_date, '00000000-0000-4000-9000-000000331a01', 5000, 8000, 'GNF', 'CERT-R4-0002');
SELECT lives_ok($$SELECT public.receptionner_livraison_cbg(
  (SELECT id FROM public.livraisons_carburant_cbg WHERE reference = 'TEST-R4-LIV-2'),
  '00000000-0000-4000-9000-000000331c04', now(), 5000, 5000, 'jauge', NULL, 50, 90)$$,
  'jauges sur cuve non etalonnee : reception acceptee');
SELECT is((SELECT jauge_avant_cm || '/' || jauge_apres_cm || '/' || coalesce(volume_jauge_litres::text, 'sans conversion')
                  || '/' || bareme_utilise
             FROM public.receptions_carburant WHERE stockage_id = '00000000-0000-4000-9000-000000331c04'),
  '50/90/sans conversion/false', 'cuve non etalonnee : lectures stockees sans conversion, jamais de volume suppose');

-- 8-9. Chargement de la citerne avec compteurs coherents.
SELECT lives_ok($$SELECT public.transferer_carburant('00000000-0000-4000-9000-000000331c01',
  '00000000-0000-4000-9000-000000331c02', 6000, now(), 'TEST-R4-TR-1', NULL, 100, 6100)$$,
  'chargement de la citerne avec compteurs avant/apres');
SELECT is((SELECT note FROM public.mouvements_carburant WHERE compteur_avant IS NOT NULL LIMIT 1), NULL,
  'compteurs coherents avec le volume : aucune note d''ecart');

-- 10. Ecart compteur/volume : signale en note, jamais silencieux.
SELECT lives_ok($$SELECT public.transferer_carburant('00000000-0000-4000-9000-000000331c01',
  '00000000-0000-4000-9000-000000331c02', 1000, now(), 'TEST-R4-TR-2', NULL, 700, 800)$$,
  'chargement avec ecart compteur/volume accepte et signale');
SELECT is((SELECT note FROM public.mouvements_carburant WHERE reference_piece = 'TEST-R4-TR-2' LIMIT 1) LIKE 'Ecart compteur/volume%', true,
  'ecart compteur/volume signale en note');

-- 11-12. Gardes des compteurs.
SELECT throws_ok($$SELECT public.transferer_carburant('00000000-0000-4000-9000-000000331c01',
  '00000000-0000-4000-9000-000000331c02', 500, now(), 'TEST-R4-TR-3', NULL, 100, 50)$$,
  '22023', 'Compteur de la citerne : lecture apres superieure ou egale a la lecture avant requise',
  'compteur apres inferieur a avant : refuse');
SELECT throws_ok($$SELECT public.transferer_carburant('00000000-0000-4000-9000-000000331c01',
  '00000000-0000-4000-9000-000000331c02', 500, now(), 'TEST-R4-TR-4', NULL, 100, NULL)$$,
  '22023', 'Compteur de la citerne : lectures avant et apres requises ensemble',
  'un seul compteur fourni : refuse');

-- 13. Liaison citerne mobile a son engin tanker (unique).
SELECT lives_ok($$UPDATE public.stockages_carburant SET vehicle_id = '00000000-0000-4000-9000-000000331b01'
  WHERE id = '00000000-0000-4000-9000-000000331c02'$$, 'citerne mobile liee a son tanker');
SELECT throws_ok($$INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres, vehicle_id)
  VALUES ('00000000-0000-4000-9000-000000331c03', 'TEST-R4-CIT2', 'Deuxieme citerne', 'citerne_mobile',
          '00000000-0000-4000-9000-000000331a01', 8000, '00000000-0000-4000-9000-000000331b01')$$,
  '23505', NULL, 'deux stockages pour le meme engin : refuse');
-- 14. Revue R4 : seule une citerne mobile se lie a un engin, du meme site.
SELECT throws_ok($$UPDATE public.stockages_carburant SET vehicle_id = '00000000-0000-4000-9000-000000331b02'
  WHERE id = '00000000-0000-4000-9000-000000331c01'$$,
  '22023', 'Seule une citerne mobile se lie a un engin porteur', 'cuve fixe liee a un engin : refuse');
SELECT throws_ok($$INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres, vehicle_id)
  VALUES ('00000000-0000-4000-9000-000000331c05', 'TEST-R4-CIT3', 'Citerne liee hors site', 'citerne_mobile',
          '00000000-0000-4000-9000-000000331a01', 8000, '00000000-0000-4000-9000-000000331b02')$$,
  '22023', 'Engin porteur de la citerne : un engin du meme site que la citerne', 'citerne liee a un engin d''un autre site : refuse');

-- 15. Revue R4 : bareme non croissant refuse ; redefinition : l'ancien bareme
--     est ferme, jamais efface ; ecart jauges/volume mesure sans motif refuse.
SELECT throws_ok($$SELECT public.definir_bareme_cuve('00000000-0000-4000-9000-000000331c01',
  '[{"hauteur_cm": 100, "volume_litres": 5000}, {"hauteur_cm": 150, "volume_litres": 4000}]'::jsonb)$$,
  '22023', 'Bareme : volume strictement croissant avec la hauteur requis', 'bareme non croissant : refuse');
SELECT is(public.definir_bareme_cuve('00000000-0000-4000-9000-000000331c01',
  '[{"hauteur_cm": 100, "volume_litres": 5100}, {"hauteur_cm": 200, "volume_litres": 15100}]'::jsonb), 2,
  'bareme redefini (nouveau jaugeage)');
SELECT is((SELECT count(*) FILTER (WHERE remplace_le IS NOT NULL) || '/' || count(*) FILTER (WHERE remplace_le IS NULL)
             FROM public.baremes_cuve WHERE stockage_id = '00000000-0000-4000-9000-000000331c01'), '3/2',
  'l''ancien bareme est ferme (3 points conserves), le nouveau est en vigueur (2 points)');
SELECT is(public.volume_bareme('00000000-0000-4000-9000-000000331c01', 150), 10100.00, 'seul le bareme en vigueur est utilise');
INSERT INTO public.livraisons_carburant_cbg (reference, date_livraison, site_id, volume_litres, prix_litre, devise, document_ref)
VALUES ('TEST-R4-LIV-3', current_date, '00000000-0000-4000-9000-000000331a01', 6000, 8000, 'GNF', 'CERT-R4-0003');
SELECT throws_ok($$SELECT public.receptionner_livraison_cbg(
  (SELECT id FROM public.livraisons_carburant_cbg WHERE reference = 'TEST-R4-LIV-3'),
  '00000000-0000-4000-9000-000000331c01', now(), 6000, 6000, 'jauge', NULL, 120, 170)$$,
  '22023', NULL, 'jauges converties (5000 L) differentes du volume mesure (6000 L) sans motif : refuse');

-- 14. Droits : sans le module fuel, le bareme est refuse.
SELECT pg_temp.se_connecter(NULL);
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_bareme_cuve('00000000-0000-4000-9000-000000331c01',
  '[{"hauteur_cm": 10, "volume_litres": 500}, {"hauteur_cm": 20, "volume_litres": 900}]'::jsonb)$$,
  '42501', 'Droit d''ecriture sur le carburant requis', 'bareme sans droit fuel : refuse');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
