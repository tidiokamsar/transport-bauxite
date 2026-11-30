-- Test D-263 (migration 20270116090000) : INVARIANCE du carburant. Stock de
-- la cuve (solde du registre, vue des stocks), CMUP (D-237), couts par engin,
-- consommation et distribution validee du rapport periodique sont identiques
-- avant et apres un plein saisi sur telephone ; ils ne changent qu'a la
-- validation de la fiche par une autre personne (sortie de 120 L au CMUP de
-- la cuve, 10 GNF/L). Aucune fonction de comptage n'est modifiee par D-263.
-- Jeu isole (annee 2001), annule.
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
SELECT '00000000-0000-4000-d263-000000000003'::uuid, m, 'ecriture' FROM unnest(ARRAY['costs', 'reports', 'contracts', 'stock']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
-- Cuve ouverte par un inventaire (vide), puis une livraison CBG de 10 000 L a 10 GNF/L.
INSERT INTO public.livraisons_carburant_cbg (id, reference, date_livraison, site_id, volume_litres, prix_litre, devise) VALUES
  ('00000000-0000-4000-d263-000000000101', 'TEST-D263-BL1', '2001-06-01', '00000000-0000-4000-d263-0000000000a1', 10000, 10, 'GNF');
INSERT INTO public.receptions_carburant (id, livraison_id, stockage_id, date_reception, volume_mesure, volume_accepte, methode_mesure) VALUES
  ('00000000-0000-4000-d263-000000000201', '00000000-0000-4000-d263-000000000101', '00000000-0000-4000-d263-0000000000c1',
   '2001-06-01 08:00+00', 10000, 10000, 'jauge');
INSERT INTO public.inventaires_carburant (id, stockage_id, date_mesure, volume_mesure, methode_mesure, statut) VALUES
  ('00000000-0000-4000-d263-000000000301', '00000000-0000-4000-d263-0000000000c1', '2001-06-01 07:00+00', 0, 'jauge', 'valide');
INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, reception_id, statut) VALUES
  ('00000000-0000-4000-d263-0000000000c1', 'reception', 10000, '2001-06-01 08:00+00', '00000000-0000-4000-d263-000000000201', 'valide');

CREATE TEMP TABLE instantanes (moment text PRIMARY KEY, stock numeric, vue jsonb, cmup jsonb, couts jsonb, conso jsonb, rapport jsonb);
GRANT ALL ON instantanes TO authenticated;
CREATE FUNCTION pg_temp.photographier(p_moment text) RETURNS void
LANGUAGE sql AS $$
  INSERT INTO pg_temp.instantanes VALUES (p_moment,
    public.solde_stockage_carburant('00000000-0000-4000-d263-0000000000c1'),
    (SELECT to_jsonb(s) - 'dernier_mouvement' FROM public.v_stocks_carburant s WHERE s.id = '00000000-0000-4000-d263-0000000000c1'),
    (SELECT coalesce(jsonb_agg(to_jsonb(m) - 'mouvement_id' ORDER BY m.date_mouvement, m.ordre), '[]'::jsonb)
       FROM public.cmup_carburant_mouvements() m WHERE m.stockage_id = '00000000-0000-4000-d263-0000000000c1'),
    (SELECT coalesce(jsonb_agg(to_jsonb(c) - 'calcule_le' ORDER BY c.poste, c.devise NULLS LAST, c.nature), '[]'::jsonb)
       FROM public.couts_engin('2001-06-01', '2001-06-30', NULL) c WHERE c.vehicle_id = '00000000-0000-4000-d263-0000000000b1'),
    (SELECT coalesce(jsonb_agg(to_jsonb(k)), '[]'::jsonb)
       FROM public.consommation_carburant('2001-06-01', '2001-06-30') k WHERE k.vehicle_id = '00000000-0000-4000-d263-0000000000b1'),
    (SELECT coalesce(jsonb_agg(jsonb_build_object('rang', r.rang, 'valeur', r.valeur, 'manquants', r.manquants) ORDER BY r.rang), '[]'::jsonb)
       FROM public.rapport_periodique('2001-06-01', '2001-06-30', '00000000-0000-4000-d263-0000000000a1', 'direction') r
      WHERE r.indicateur ILIKE 'Distribution%'));
$$;
GRANT EXECUTE ON FUNCTION pg_temp.photographier(text) TO authenticated;

-- Photographies prises au nom du valideur (droits de lecture des modules), hors du role
-- authenticated : solde_stockage_carburant n'est pas executable par un compte.
-- 1. Avant ----------------------------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000003');
SELECT pg_temp.photographier('avant');
SELECT is((SELECT stock FROM pg_temp.instantanes WHERE moment = 'avant'), 10000::numeric, 'avant : cuve a 10 000 L');

-- 2. Plein saisi sur le telephone --------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.p', public.saisir_plein_terrain('d263-inv-plein-1', '00000000-0000-4000-d263-0000000000b1', 120, 45000,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 10:00+00', '00000000-0000-4000-d263-0000000000e1', 'Chauffeur', true)::text, true);
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000003');
SELECT pg_temp.photographier('apres_saisie');
SELECT is((SELECT stock FROM pg_temp.instantanes WHERE moment = 'apres_saisie'), (SELECT stock FROM pg_temp.instantanes WHERE moment = 'avant'),
  'apres la saisie directe : stock de la cuve identique');
SELECT is((SELECT vue FROM pg_temp.instantanes WHERE moment = 'apres_saisie'), (SELECT vue FROM pg_temp.instantanes WHERE moment = 'avant'),
  'apres la saisie directe : vue des stocks identique (solde, en attente)');
SELECT is((SELECT cmup FROM pg_temp.instantanes WHERE moment = 'apres_saisie'), (SELECT cmup FROM pg_temp.instantanes WHERE moment = 'avant'),
  'apres la saisie directe : CMUP de la cuve identique, aucune sortie valorisee');
SELECT is((SELECT couts FROM pg_temp.instantanes WHERE moment = 'apres_saisie'), (SELECT couts FROM pg_temp.instantanes WHERE moment = 'avant'),
  'apres la saisie directe : couts de l''engin identiques');
SELECT is((SELECT conso FROM pg_temp.instantanes WHERE moment = 'apres_saisie'), (SELECT conso FROM pg_temp.instantanes WHERE moment = 'avant'),
  'apres la saisie directe : consommation identique');
SELECT is((SELECT rapport FROM pg_temp.instantanes WHERE moment = 'apres_saisie'), (SELECT rapport FROM pg_temp.instantanes WHERE moment = 'avant'),
  'apres la saisie directe : distribution du rapport periodique identique');

-- 3. Validation de la fiche par une autre personne : seul moment ou les chiffres changent -------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000003');
SET LOCAL ROLE authenticated;
SELECT is(public.valider_fiche((current_setting('t.p')::jsonb ->> 'fiche_id')::uuid, 'Plein verifie, index de pompe releve a part'), 'validee',
  'fiche validee');
RESET ROLE;
SELECT pg_temp.photographier('apres_validation');
SELECT is((SELECT stock FROM pg_temp.instantanes WHERE moment = 'apres_validation'), 9880::numeric,
  'apres validation : sortie de 120 L, cuve a 9 880 L (decision du registre par la validation)');
SELECT ok((SELECT cmup FROM pg_temp.instantanes WHERE moment = 'apres_validation') @>
          '[{"type_mouvement": "distribution", "variation": -120, "cmup": 10, "devise": "GNF"}]'::jsonb,
  'apres validation : distribution valorisee au CMUP de la cuve (10 GNF/L)');
SELECT ok((SELECT couts FROM pg_temp.instantanes WHERE moment = 'apres_validation') @>
          '[{"poste": "carburant", "montant": 1200, "devise": "GNF"}]'::jsonb,
  'apres validation : cout carburant de l''engin = 120 L x 10 GNF');
SELECT ok((SELECT conso FROM pg_temp.instantanes WHERE moment = 'apres_validation') @> '[{"litres": 120}]'::jsonb,
  'apres validation : consommation de 120 L');
SELECT isnt((SELECT rapport FROM pg_temp.instantanes WHERE moment = 'apres_validation'),
            (SELECT rapport FROM pg_temp.instantanes WHERE moment = 'avant'),
  'apres validation : la distribution validee du rapport periodique change');

SELECT * FROM finish();
ROLLBACK;
