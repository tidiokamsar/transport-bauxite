-- Test D-251 (migration 20261226100000) : indicateurs des tableaux de bord
-- par metier. Site sans donnees : aucune valeur, jamais 0 ; jeu de test
-- (aout 2001, sites de test) : dispatch, production, maintenance, carburant,
-- pneus, HSE ; lecteur de site (perimetre, site hors perimetre, pieces sans
-- site) ; lecteur sans droit (masque) ; filtre engin sans objet. Jeu isole
-- (annee 2001, sites de test), tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;

SELECT plan(24);

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b280-0000000000a1', 'Mine T280', 'mine'),
  ('00000000-0000-4000-b280-0000000000a2', 'Autre T280', 'mine'),
  ('00000000-0000-4000-b280-0000000000a3', 'Vide T280', 'mine');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b280-000000000001', 'global.t280@exemple.invalid'),
  ('00000000-0000-4000-b280-000000000002', 'site.t280@exemple.invalid'),
  ('00000000-0000-4000-b280-000000000003', 'sansdroit.t280@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b280-000000000001', 'operations_manager', 'Global T280', 'active'),
  ('00000000-0000-4000-b280-000000000002', 'operations_manager', 'Site T280', 'active'),
  ('00000000-0000-4000-b280-000000000003', 'operations_manager', 'Sans droit T280', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
UPDATE public.profiles SET site_id = '00000000-0000-4000-b280-0000000000a1' WHERE id = '00000000-0000-4000-b280-000000000002';
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT u, m, n
  FROM unnest(ARRAY['00000000-0000-4000-b280-000000000001', '00000000-0000-4000-b280-000000000002',
                    '00000000-0000-4000-b280-000000000003']::uuid[]) u,
       unnest(ARRAY['trips', 'planning', 'maintenance', 'fuel', 'vehicles', 'stock', 'purchases', 'reports', 'drivers',
                    'invoices', 'contracts']) m,
       LATERAL (SELECT CASE WHEN u = '00000000-0000-4000-b280-000000000003' THEN 'aucun' ELSE 'lecture' END) x(n)
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id, propriete) VALUES
  ('00000000-0000-4000-b280-0000000000b1', 'T280-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b280-0000000000a2', 'kogon'),
  ('00000000-0000-4000-b280-0000000000b2', 'T280-CH1', 'Test', 0, 'loader', 'active', '00000000-0000-4000-b280-0000000000a1', 'kogon');
-- Voyages : V1 livre (40 t acceptees) et V2 annule au depart du site A ; V3 site B.
-- Le camion est rattache au site B : le site du voyage seul compte (les camions servent tous les sites).
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat, accepted_tonnage) VALUES
  ('00000000-0000-4000-b280-000000000201', 'T280-V1', '2001-08-03', '00000000-0000-4000-b280-0000000000b1', '00000000-0000-4000-b280-0000000000a1', NULL, 'ACCEPTED', 40),
  ('00000000-0000-4000-b280-000000000202', 'T280-V2', '2001-08-04', NULL, '00000000-0000-4000-b280-0000000000a1', NULL, 'CANCELLED', NULL),
  ('00000000-0000-4000-b280-000000000203', 'T280-V3', '2001-08-04', '00000000-0000-4000-b280-0000000000b1', '00000000-0000-4000-b280-0000000000a2', NULL, 'DELIVERED', NULL);
-- Ordres de travail : un ouvert et en retard au site A (engin du site A : la RLS
-- ordre_travail_permis exige aussi vehicule_permis), un ouvert au site B.
INSERT INTO public.maintenance_orders (vehicle_id, maintenance_type, description, status, site_id, scheduled_date) VALUES
  ('00000000-0000-4000-b280-0000000000b2', 'corrective', 'OT T280 A', 'open', '00000000-0000-4000-b280-0000000000a1', '2001-08-01'),
  ('00000000-0000-4000-b280-0000000000b1', 'corrective', 'OT T280 B', 'open', '00000000-0000-4000-b280-0000000000a2', NULL);
-- Cuve du site A : inventaire valide (ecart -35 L) et son ajustement valide, 3000 L sous le seuil de 5000 L.
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres, seuil_alerte_litres) VALUES
  ('00000000-0000-4000-b280-0000000000c1', 'T280-CUVE', 'Cuve T280', 'cuve_fixe', '00000000-0000-4000-b280-0000000000a1', 10000, 5000);
INSERT INTO public.inventaires_carburant (id, stockage_id, date_mesure, volume_mesure, methode_mesure, solde_theorique, ecart, statut) VALUES
  ('00000000-0000-4000-b280-0000000000c2', '00000000-0000-4000-b280-0000000000c1', '2001-08-10 08:00+00', 3000, 'jauge', 3035, -35, 'valide');
INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, inventaire_id, statut) VALUES
  ('00000000-0000-4000-b280-0000000000c1', 'ajustement_inventaire', 3000, '2001-08-10 08:00+00', '00000000-0000-4000-b280-0000000000c2', 'valide');
-- Incident grave ouvert au site A ; pneu en stock au site A.
INSERT INTO public.incidents (description, severity, incident_time, site_id, statut) VALUES
  ('Incident T280', 'severe', '2001-08-05 10:00+00', '00000000-0000-4000-b280-0000000000a1', 'ouvert');
INSERT INTO public.tires (tire_number, brand, model, status, site_id) VALUES
  ('T280-P1', 'Test', 'Test', 'stored', '00000000-0000-4000-b280-0000000000a1');

-- Lecteur global
SELECT pg_temp.se_connecter('00000000-0000-4000-b280-000000000001');
SET LOCAL ROLE authenticated;

-- 1. Site sans aucune donnee : aucune valeur, jamais 0.
CREATE TEMP TABLE vide AS SELECT * FROM public.tableau_de_bord_metiers('2001-08-01', '2001-08-31', '00000000-0000-4000-b280-0000000000a3');
SELECT ok((SELECT count(*) >= 50 FROM vide), 'tous les indicateurs metier sont rendus');
SELECT ok((SELECT bool_and(valeur IS NULL AND fiabilite = 'sans_donnees' AND verite = 'absent' AND detail IS NOT NULL) FROM vide),
  'site sans donnees : aucun indicateur ne vaut 0, chacun dit pourquoi');
SELECT ok((SELECT bool_and(periode_debut = '2001-08-01' AND periode_fin = '2001-08-31' AND calcule_le IS NOT NULL AND source <> ''
                           AND nature IN ('periode', 'instantane')) FROM vide),
  'chaque ligne porte periode, source, nature et heure de calcul');
SELECT is((SELECT count(*)::integer FROM (SELECT code FROM vide GROUP BY code HAVING count(*) > 1) d), 0, 'un code par indicateur');
SELECT is((SELECT detail FROM vide WHERE code = 'maint_preventif_echu'),
  'Pièces sans site : lisibles par un profil global, sans filtre de site', 'piece sans site : jamais attribuee a un site filtre');

-- 2. Jeu de test, site A
CREATE TEMP TABLE a AS SELECT * FROM public.tableau_de_bord_metiers('2001-08-01', '2001-08-31', '00000000-0000-4000-b280-0000000000a1');
SELECT is((SELECT valeur FROM a WHERE code = 'disp_voyages_crees'), 2::numeric, 'dispatch : voyages planifies du site A (site du voyage, pas du camion)');
SELECT is((SELECT valeur FROM a WHERE code = 'disp_voyages_annules'), 1::numeric, 'dispatch : voyages annules');
SELECT ok((SELECT valeur = 0 AND fiabilite = 'mesure' AND verite = 'calcule' FROM a WHERE code = 'disp_taux_affectation'),
  'dispatch : 0 % affecte est une mesure (population non vide)');
-- D-256 : la charge moyenne ne compte que le tonnage retenu (jamais additionne
-- au provisoire, D-223) ; le provisoire a son propre indicateur.
SELECT is((SELECT row(valeur, verite)::text || '/' || (SELECT row(valeur, verite)::text FROM a WHERE code = 'prod_tonnes_par_voyage_provisoire')
             FROM a WHERE code = 'prod_tonnes_par_voyage'),
  row(NULL::numeric, 'absent')::text || '/' || row(40.00::numeric, 'provisoire')::text,
  'production : charge moyenne sur le retenu seul, tonnage provisoire nomme comme tel');
SELECT is((SELECT valeur FROM a WHERE code = 'maint_ot_en_retard'), 1::numeric, 'maintenance : ordre de travail en retard du site A');
SELECT is((SELECT valeur FROM a WHERE code = 'maint_ot_ouverts'), 1::numeric, 'maintenance : site de l''ordre, l''ordre du site B exclu');
SELECT is((SELECT valeur FROM a WHERE code = 'carb_stock_cuves'), 3000::numeric, 'carburant : stock de la cuve inventoriee');
SELECT is((SELECT valeur FROM a WHERE code = 'carb_cuves_sous_seuil'), 1::numeric, 'carburant : cuve sous le seuil');
SELECT is((SELECT valeur FROM a WHERE code = 'carb_ecart_inventaire'), -35::numeric, 'carburant : ecart d''inventaire signe');
SELECT is((SELECT row(valeur, (SELECT valeur FROM a WHERE code = 'pneus_montes'))::text FROM a WHERE code = 'pneus_en_stock'),
  row(1::numeric, 0::numeric)::text, 'pneus : en stock et montes (0 mesure)');
SELECT is((SELECT row(valeur, (SELECT valeur FROM a WHERE code = 'hse_incidents_ouverts'))::text FROM a WHERE code = 'hse_incidents_graves'),
  row(1::numeric, 1::numeric)::text, 'HSE : incident grave et non clos');

-- 3. Filtre engin sans objet
CREATE TEMP TABLE e AS SELECT * FROM public.tableau_de_bord_metiers('2001-08-01', '2001-08-31', NULL, '00000000-0000-4000-b280-0000000000b1');
SELECT ok((SELECT bool_and(valeur IS NULL AND detail = 'Filtre engin sans objet pour cet indicateur') FROM e
            WHERE code IN ('disp_taux_affectation', 'stock_valeur', 'carb_stock_cuves', 'achat_bc_approuves', 'sup_postes_ouverts')),
  'filtre engin sans objet : NULL avec le motif');

SELECT throws_ok($$SELECT * FROM public.tableau_de_bord_metiers('2001-08-31', '2001-08-01')$$, '22023', 'Periode invalide', 'periode inversee refusee');
SELECT throws_ok($$SELECT * FROM public.tableau_de_bord_metiers('2001-01-01', '2002-06-01')$$, '22023', 'Periode limitee a un an', 'periode de plus d''un an refusee');
RESET ROLE;

-- 4. Lecteur du site A
SELECT pg_temp.se_connecter('00000000-0000-4000-b280-000000000002');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT bool_and(valeur IS NULL AND detail = 'Site hors de votre périmètre de lecture')
             FROM public.tableau_de_bord_metiers('2001-08-01', '2001-08-31', '00000000-0000-4000-b280-0000000000a2')),
  'lecteur de site : site hors perimetre, aucune valeur');
CREATE TEMP TABLE s AS SELECT * FROM public.tableau_de_bord_metiers('2001-08-01', '2001-08-31');
SELECT is((SELECT row((SELECT valeur FROM s WHERE code = 'maint_ot_ouverts'), (SELECT valeur FROM s WHERE code = 'disp_voyages_crees'))::text),
  row(1::numeric, 2::numeric)::text, 'lecteur de site sans filtre : ordres et voyages de son site seulement');
SELECT ok((SELECT valeur IS NULL AND detail = 'Pièces sans site : lisibles par un profil global, sans filtre de site' FROM s WHERE code = 'achat_dettes_30j'),
  'lecteur de site : dettes fournisseurs (sans site) non attribuees');
RESET ROLE;

-- 5. Lecteur sans droit
SELECT pg_temp.se_connecter('00000000-0000-4000-b280-000000000003');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT bool_and(valeur IS NULL) AND count(*) FILTER (WHERE detail = 'Non visible avec vos droits de lecture') >= 40
             FROM public.tableau_de_bord_metiers('2001-08-01', '2001-08-31')),
  'lecteur sans droit : non visible, jamais 0');
RESET ROLE;

SELECT ok(NOT has_function_privilege('anon', 'public.tableau_de_bord_metiers(date, date, uuid, uuid)', 'EXECUTE')
          AND has_function_privilege('authenticated', 'public.tableau_de_bord_metiers(date, date, uuid, uuid)', 'EXECUTE')
          AND NOT (SELECT prosecdef FROM pg_proc WHERE oid = 'public.tableau_de_bord_metiers(date, date, uuid, uuid)'::regprocedure)
          AND (SELECT proconfig @> ARRAY['search_path=""'] FROM pg_proc WHERE oid = 'public.tableau_de_bord_metiers(date, date, uuid, uuid)'::regprocedure),
  'SECURITY INVOKER, search_path vide, execution par authenticated seulement');

SELECT * FROM finish();
ROLLBACK;
