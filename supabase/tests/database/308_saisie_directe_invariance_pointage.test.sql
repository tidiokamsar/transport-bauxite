-- Test D-263 (migration 20270116090000) : INVARIANCE des heures d'engin. Le
-- controle de la facture Neemba (quantite, montant et constat), la
-- disponibilite, les ratios de couts, et des lecteurs de pointages_engins
-- qui NE FILTRENT PAS l'etat de la fiche (consommation, rapport du loueur,
-- indicateurs d'exploitation, rapport mensuel par jour) sont identiques avant
-- et apres un pointage saisi sur telephone : la ligne de pointages_engins
-- n'existe qu'apres la validation. Ils ne changent qu'a la validation par une
-- autre personne. Jeu isole (annee 2001), annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(13);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.headers', '{}', true),
         set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO authenticated;

-- Jeu de donnees commun aux tests 300 a 309 ---------------------------------------------------------
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d263-000000000001', 'pompiste1.d263@exemple.invalid'),
  ('00000000-0000-4000-d263-000000000002', 'pompiste2.d263@exemple.invalid'),
  ('00000000-0000-4000-d263-000000000003', 'valideur.d263@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d263-0000000000a1', 'Mine D263', 'mine'),
  ('00000000-0000-4000-d263-0000000000a2', 'Port D263', 'port');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d263-000000000001', 'operations_manager', 'Pompiste Un D263', 'active', NULL),
  ('00000000-0000-4000-d263-000000000002', 'operations_manager', 'Pompiste Deux D263', 'active', NULL),
  ('00000000-0000-4000-d263-000000000003', 'operations_manager', 'Valideur D263', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id, full_name = EXCLUDED.full_name;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT u, m, 'ecriture' FROM unnest(ARRAY['00000000-0000-4000-d263-000000000001', '00000000-0000-4000-d263-000000000002',
                                          '00000000-0000-4000-d263-000000000003']::uuid[]) u,
                             unnest(ARRAY['fuel', 'maintenance', 'vehicles']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
-- Postes de test seuls actifs (la deduction du poste par l'heure en depend).
UPDATE public.work_shifts SET is_active = false;
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order, is_active) VALUES
  ('00000000-0000-4000-d263-0000000000e1', 'd263_jour', 'Jour D263', '06:00', '18:00', 92631, true),
  ('00000000-0000-4000-d263-0000000000e2', 'd263_nuit', 'Nuit D263', '18:00', '06:00', 92632, true);
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres) VALUES
  ('00000000-0000-4000-d263-0000000000c1', 'TEST-D263-C1', 'Cuve D263', 'cuve_fixe', '00000000-0000-4000-d263-0000000000a1', 30000),
  ('00000000-0000-4000-d263-0000000000c2', 'TEST-D263-C2', 'Cuve port D263', 'cuve_fixe', '00000000-0000-4000-d263-0000000000a2', 30000);
-- Le camion est rattache au port : le site du plein vient de la cuve.
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d263-0000000000b1', 'TEST-D263-CAM1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d263-0000000000a2'),
  ('00000000-0000-4000-d263-0000000000b2', 'TEST-D263-CHG1', 'Test', 0, 'loader', 'active', NULL);


INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT '00000000-0000-4000-d263-000000000003'::uuid, m, 'ecriture' FROM unnest(ARRAY['contracts', 'invoices', 'costs', 'reports', 'trips']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut) VALUES
  ('00000000-0000-4000-d263-000000000c10', 'TEST-D263-LOC', 'Location D263', 'location', 'Neemba', 'USD', '2001-01-01', 'actif');
INSERT INTO public.contrat_versions (id, contrat_id, numero, intitule, date_effet) VALUES
  ('00000000-0000-4000-d263-000000000d10', '00000000-0000-4000-d263-000000000c10', 0, 'Initial', '2001-01-01');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, contrat_id, site_id, propriete) VALUES
  ('00000000-0000-4000-d263-0000000000b3', 'TEST-D263-CHG-H', 'Test', 0, 'loader', 'active', '00000000-0000-4000-d263-000000000c10',
   '00000000-0000-4000-d263-0000000000a1', 'loue');
INSERT INTO public.contrat_tarifs (version_id, libelle, unite, prix, engin) VALUES
  ('00000000-0000-4000-d263-000000000d10', 'Chargeuse D263 a l''heure', 'heure', 100, '00000000-0000-4000-d263-0000000000b3');
INSERT INTO public.factures_fournisseur (id, contrat_id, numero_fournisseur, date_facture, periode_debut, periode_fin, devise, montant_ht_facture)
VALUES ('00000000-0000-4000-d263-000000000f10', '00000000-0000-4000-d263-000000000c10', 'NB-D263', '2001-07-02', '2001-06-01', '2001-06-30', 'USD', 800);
INSERT INTO public.factures_fournisseur_lignes
  (facture_id, vehicle_id, libelle, quantite_facturee, unite_facturee, taux_facture, montant_facture) VALUES
  ('00000000-0000-4000-d263-000000000f10', '00000000-0000-4000-d263-0000000000b3', 'D263-CHG-H', 8, 'heure', 100, 800);
-- Un plein deja au registre : la chargeuse figure dans la consommation (heures de marche a lire).
INSERT INTO public.fuel_transactions (transaction_date, vehicle_id, volume_liters, reference, site_id) VALUES
  ('2001-06-05', '00000000-0000-4000-d263-0000000000b3', 200, 'FT-D263-CHG-H', '00000000-0000-4000-d263-0000000000a1');

CREATE TEMP TABLE instantanes (moment text PRIMARY KEY, neemba jsonb, dispo jsonb, ratios jsonb, conso jsonb, loueur jsonb, indic jsonb, mensuel jsonb);
CREATE FUNCTION pg_temp.photographier(p_moment text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  UPDATE public.factures_fournisseur SET statut = 'saisie' WHERE id = '00000000-0000-4000-d263-000000000f10';
  PERFORM public.controler_facture_fournisseur('00000000-0000-4000-d263-000000000f10');
  INSERT INTO pg_temp.instantanes VALUES (p_moment,
    (SELECT jsonb_build_object('quantite', quantite_attendue, 'montant', montant_attendu, 'constat', constat)
       FROM public.factures_fournisseur_lignes WHERE libelle = 'D263-CHG-H'),
    (SELECT coalesce(jsonb_agg(jsonb_build_object('pointages', d.pointages, 'heures_marche', d.heures_marche, 'utilisation', d.utilisation_pct)), '[]'::jsonb)
       FROM public.disponibilite_engins('2001-06-01', '2001-06-30', NULL) d WHERE d.vehicle_id = '00000000-0000-4000-d263-0000000000b3'),
    (SELECT coalesce(jsonb_agg(jsonb_build_object('heures_productives', r.heures_productives, 'cout_heure', r.cout_heure_productive,
              'raison', r.raison_heure)), '[]'::jsonb)
       FROM public.ratios_couts_engin('2001-06-01', '2001-06-30', NULL) r WHERE r.vehicle_id = '00000000-0000-4000-d263-0000000000b3'),
    (SELECT coalesce(jsonb_agg(jsonb_build_object('heures_marche', k.heures_marche)), '[]'::jsonb)
       FROM public.consommation_carburant('2001-06-01', '2001-06-30') k WHERE k.vehicle_id = '00000000-0000-4000-d263-0000000000b3'),
    (SELECT coalesce(jsonb_agg(jsonb_build_object('rang', l.rang, 'valeur', l.valeur, 'manquants', l.manquants) ORDER BY l.rang), '[]'::jsonb)
       FROM public.rapport_loueur('2001-06-01', '2001-06-30', '00000000-0000-4000-d263-0000000000a1') l),
    (SELECT coalesce(jsonb_agg(jsonb_build_object('rang', i.rang, 'valeur', i.valeur) ORDER BY i.rang), '[]'::jsonb)
       FROM public.indicateurs_exploitation('2001-06-01', '2001-06-30', '00000000-0000-4000-d263-0000000000a1', NULL) i),
    (SELECT coalesce(jsonb_agg(to_jsonb(m) ORDER BY m.jour), '[]'::jsonb)
       FROM public.rapport_mensuel_par_jour('2001-06-01', '00000000-0000-4000-d263-0000000000a1') m));
END;
$$;

-- Photographies au nom du valideur (lecture des modules), hors du role authenticated.
-- 1. Avant ----------------------------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000003');
SELECT pg_temp.photographier('avant');
SELECT is((SELECT coalesce((neemba ->> 'quantite')::numeric, 0) FROM pg_temp.instantanes WHERE moment = 'avant'), 0::numeric,
  'avant : aucune heure attendue par le controle Neemba');

-- 2. Pointage saisi sur le telephone --------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.q', public.saisir_pointage_terrain('d263-inv-point-1', '00000000-0000-4000-d263-0000000000b3', 100, 108, 6,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-10')::text, true);
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000003');
SELECT pg_temp.photographier('apres_saisie');
SELECT is((SELECT neemba FROM pg_temp.instantanes WHERE moment = 'apres_saisie'), (SELECT neemba FROM pg_temp.instantanes WHERE moment = 'avant'),
  'apres la saisie directe : controle Neemba identique (quantite, montant, constat)');
SELECT is((SELECT dispo FROM pg_temp.instantanes WHERE moment = 'apres_saisie'), (SELECT dispo FROM pg_temp.instantanes WHERE moment = 'avant'),
  'apres la saisie directe : disponibilite identique');
SELECT is((SELECT ratios FROM pg_temp.instantanes WHERE moment = 'apres_saisie'), (SELECT ratios FROM pg_temp.instantanes WHERE moment = 'avant'),
  'apres la saisie directe : ratios de couts identiques');
SELECT is((SELECT conso FROM pg_temp.instantanes WHERE moment = 'apres_saisie'), (SELECT conso FROM pg_temp.instantanes WHERE moment = 'avant'),
  'apres la saisie directe : consommation (lecteur sans filtre d''etat) identique');
SELECT is((SELECT loueur FROM pg_temp.instantanes WHERE moment = 'apres_saisie'), (SELECT loueur FROM pg_temp.instantanes WHERE moment = 'avant'),
  'apres la saisie directe : rapport du loueur (lecteur sans filtre d''etat) identique');
SELECT is((SELECT indic FROM pg_temp.instantanes WHERE moment = 'apres_saisie'), (SELECT indic FROM pg_temp.instantanes WHERE moment = 'avant'),
  'apres la saisie directe : indicateurs d''exploitation (lecteur sans filtre d''etat) identiques');
SELECT is((SELECT mensuel FROM pg_temp.instantanes WHERE moment = 'apres_saisie'), (SELECT mensuel FROM pg_temp.instantanes WHERE moment = 'avant'),
  'apres la saisie directe : rapport mensuel par jour (lecteur sans filtre d''etat) identique');

-- 3. Validation par une autre personne -------------------------------------------------------------------
SET LOCAL ROLE authenticated;
SELECT is(public.valider_fiche((current_setting('t.q')::jsonb ->> 'fiche_id')::uuid, 'Pointage verifie'), 'validee', 'fiche FP validee');
RESET ROLE;
SELECT pg_temp.photographier('apres_validation');
SELECT is((SELECT (neemba ->> 'quantite')::numeric FROM pg_temp.instantanes WHERE moment = 'apres_validation'), 6::numeric,
  'apres validation : le controle Neemba attend les 6 heures productives');
SELECT ok((SELECT dispo FROM pg_temp.instantanes WHERE moment = 'apres_validation') @> '[{"pointages": 1, "heures_marche": 8}]'::jsonb,
  'apres validation : disponibilite avec un pointage de 8 heures de marche');
SELECT ok((SELECT conso FROM pg_temp.instantanes WHERE moment = 'apres_validation') @> '[{"heures_marche": 8}]'::jsonb,
  'apres validation : consommation sur 8 heures de marche');
SELECT isnt((SELECT loueur FROM pg_temp.instantanes WHERE moment = 'apres_validation'),
            (SELECT loueur FROM pg_temp.instantanes WHERE moment = 'avant'),
  'apres validation : le rapport du loueur change');

SELECT * FROM finish();
ROLLBACK;
