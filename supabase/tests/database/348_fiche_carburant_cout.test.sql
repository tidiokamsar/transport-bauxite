-- D-233/D-237 : la distribution FC validee au registre alimente une seule fois le stock et le cout engin.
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

SELECT plan(10);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-8348-000000000001', 'pompiste.t348@exemple.invalid'),
  ('00000000-0000-4000-8348-000000000002', 'controle.t348@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-8348-000000000001', 'logistician', 'Pompiste T348', 'active'),

  ('00000000-0000-4000-8348-000000000002', 'operations_manager', 'Controleur T348', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT '00000000-0000-4000-8348-000000000002'::uuid, m, CASE WHEN m = 'fuel' THEN 'ecriture' ELSE 'lecture' END
  FROM unnest(ARRAY['contracts', 'fuel', 'vehicles', 'maintenance', 'stock', 'costs']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-8348-0000000000a1', 'Mine T348', 'mine');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id, propriete) VALUES
  ('00000000-0000-4000-8348-0000000000b1', 'T348-V1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-8348-0000000000a1', 'kogon');
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres) VALUES
  ('00000000-0000-4000-8348-0000000000d1', 'T348-A', 'Cuve A', 'cuve_fixe', '00000000-0000-4000-8348-0000000000a1', 10000);
SELECT pg_temp.se_connecter('00000000-0000-4000-8348-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE ouverture AS SELECT public.saisir_inventaire_carburant(
  '00000000-0000-4000-8348-0000000000d1', '2001-04-30', 0, 'jauge') AS id;
SELECT pg_temp.se_connecter('00000000-0000-4000-8348-000000000002');
SELECT is(public.decider_inventaire_carburant((SELECT id FROM ouverture), true), 'valide', 'cuve ouverte vide');
RESET ROLE;
SELECT pg_temp.se_connecter(NULL);
INSERT INTO public.livraisons_carburant_cbg (id, reference, date_livraison, site_id, volume_litres, prix_litre, devise) VALUES
  ('00000000-0000-4000-8348-000000000101', 'T348-L1', '2001-05-01', '00000000-0000-4000-8348-0000000000a1', 1000, 10, 'GNF');
INSERT INTO public.receptions_carburant (id, livraison_id, stockage_id, date_reception, volume_mesure, volume_accepte, methode_mesure) VALUES
  ('00000000-0000-4000-8348-000000000201', '00000000-0000-4000-8348-000000000101', '00000000-0000-4000-8348-0000000000d1', '2001-05-01 08:00+00', 1000, 1000, 'jauge');
INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, reception_id, inventaire_id, fuel_transaction_id, statut) VALUES
  ('00000000-0000-4000-8348-0000000000d1', 'reception', 1000, '2001-05-01 08:00+00', '00000000-0000-4000-8348-000000000201', NULL, NULL, 'valide');
SELECT pg_temp.se_connecter('00000000-0000-4000-8348-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE fc AS SELECT public.creer_fiche('carburant', current_date, '00000000-0000-4000-8348-0000000000a1', NULL, NULL, NULL,
  '00000000-0000-4000-8348-0000000000d1', NULL, NULL, 'Pompiste T348') AS id;
SELECT lives_ok($$SELECT public.enregistrer_impression_fiches(ARRAY[(SELECT id FROM fc)]),
  public.remettre_fiches(ARRAY[(SELECT id FROM fc)], 'Pompiste T348', NULL, now() - interval '1 hour'),
  public.enregistrer_retour_fiches('Pompiste T348', jsonb_build_array(jsonb_build_object('fiche_id', (SELECT id FROM fc))))$$,
  'FC imprimee, remise, retournee');
CREATE TEMP TABLE l1 AS SELECT public.saisir_ligne_carburant((SELECT id FROM fc), 1, jsonb_build_object(
  'vehicle_id', '00000000-0000-4000-8348-0000000000b1', 'litres', 300, 'distribue_le', now(), 'compteur_km', 84000)) AS id;

SELECT public.terminer_saisie_fiche((SELECT id FROM fc));
SELECT is(public.soumettre_fiche_controle((SELECT id FROM fc)), 'a_controler', 'FC soumise');
SELECT pg_temp.se_connecter('00000000-0000-4000-8348-000000000002');

CREATE TEMP VIEW solde AS SELECT sum(variation) AS litres FROM public.mouvements_carburant
 WHERE stockage_id = '00000000-0000-4000-8348-0000000000d1' AND statut = 'valide';
SELECT is((SELECT litres FROM solde), 1000::numeric, 'la saisie ne debite pas la cuve');
SELECT ok(public.controler_fiche((SELECT id FROM fc)) >= 0, 'FC controlee');
SELECT is(public.valider_fiche((SELECT id FROM fc), 'Reception confirmee'), 'validee', 'validation par un autre compte');
DO $$ BEGIN PERFORM public.valider_fiche((SELECT id FROM fc), 'Rejeu'); END $$;
SELECT is((SELECT litres FROM solde), 1000::numeric, 'sortie en attente apres validation FC');
SELECT is(public.decider_mouvement_carburant((SELECT id FROM public.mouvements_carburant
 WHERE type = 'distribution' AND stockage_id = '00000000-0000-4000-8348-0000000000d1'), true), 1, 'une seule sortie validee au registre');
SELECT is((SELECT litres FROM solde), 700::numeric, 'sortie de 300 L apres rejeu');
SELECT ok((SELECT statut = 'mesure' AND quantite = 300 AND montant = 3000 AND devise = 'GNF' AND base = 'TTC'
 FROM public.couts_engin(current_date - 1, current_date, '00000000-0000-4000-8348-0000000000a1')
 WHERE registration = 'T348-V1' AND poste = 'carburant'),
 'la fiche alimente une seule fois le cout du camion au CMUP de la cuve');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
