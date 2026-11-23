-- Test T1-15 (D-193) : scenario serveur J1 partiel, de l'objectif a la facture.
-- Objectif du jour (definir_objectif) ; deux voyages livres (fixtures : la
-- creation et l'avancement des voyages sont couverts par les tests 09 et 61) ;
-- ticket CBG rattache par la fonction serveur (rattacher_ticket_cbg) ; releve
-- officiel CBG importe (importer_releve_cbg_v2) et rapproche
-- (rapprocher_pesees) ; reconciliation ouverte, cloturee ; facture generee
-- sur un contrat a deux versions (avenant le 16 mars) ; chaque ligne de
-- facture remonte a ses voyages, tickets et lignes du releve par requete ;
-- dossier financier : versions appliquees. Jeu isole (annee 2001), tout est
-- annule.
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

SELECT plan(17);

-- Donnees de reference ---------------------------------------------------
DELETE FROM public.settings WHERE key = 'tolerance_poids_cbg_t';
INSERT INTO auth.users (id, email) VALUES ('00000000-0000-4000-b697-000000000001', 'exploitation.t097@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b697-000000000001', 'operations_manager', 'Exploitation T097', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT '00000000-0000-4000-b697-000000000001', m, 'ecriture' FROM unnest(ARRAY['trips', 'invoices', 'contracts', 'planning', 'settings']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b697-0000000000a1', 'Mine T097', 'mine'),
  ('00000000-0000-4000-b697-0000000000a2', 'Port CBG T097', 'depot');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type) VALUES
  ('00000000-0000-4000-b697-0000000000b1', 'T097-0001-A', 'Test', 60, 'tipper');
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut, delai_paiement_jours) VALUES
  ('00000000-0000-4000-b697-0000000000c1', 'TEST-T097-CBG', 'Transport T097', 'client', 'CBG', 'USD', '2001-01-01', 'actif', 30);
-- Version 0 : 5 USD / t ; avenant (version 1) au 16 mars : 6 USD / t.
INSERT INTO public.contrat_versions (id, contrat_id, numero, intitule, date_effet) VALUES
  ('00000000-0000-4000-b697-0000000000e0', '00000000-0000-4000-b697-0000000000c1', 0, 'Initial', '2001-01-01'),
  ('00000000-0000-4000-b697-0000000000e1', '00000000-0000-4000-b697-0000000000c1', 1, 'Avenant 1', '2001-03-16');
INSERT INTO public.contrat_tarifs (version_id, libelle, unite, prix, ordre) VALUES
  ('00000000-0000-4000-b697-0000000000e0', 'Transport bauxite', 'tonne', 5, 1),
  ('00000000-0000-4000-b697-0000000000e1', 'Transport bauxite', 'tonne', 6, 1);
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat) VALUES
  ('00000000-0000-4000-b697-000000000101', 'T097-V1', '2001-03-10', '00000000-0000-4000-b697-0000000000b1',
   '00000000-0000-4000-b697-0000000000a1', '00000000-0000-4000-b697-0000000000a2', 'DELIVERED'),
  ('00000000-0000-4000-b697-000000000102', 'T097-V2', '2001-03-20', '00000000-0000-4000-b697-0000000000b1',
   '00000000-0000-4000-b697-0000000000a1', '00000000-0000-4000-b697-0000000000a2', 'DELIVERED');

SELECT pg_temp.se_connecter('00000000-0000-4000-b697-000000000001');
SET LOCAL ROLE authenticated;

-- 1. Objectif du jour -----------------------------------------------------
CREATE TEMP TABLE o097 AS SELECT public.definir_objectif('2001-03-10', '00000000-0000-4000-b697-0000000000a1', NULL, 500) AS id;
SELECT is((SELECT (statut, tonnes_cible)::text FROM public.objectifs_production WHERE id = (SELECT id FROM o097)), '(actif,500.00)',
  'objectif du 10 mars defini par definir_objectif');

-- 2. Tickets CBG (porte serveur) et releve officiel ----------------------
SELECT lives_ok($$SELECT public.rattacher_ticket_cbg('00000000-0000-4000-b697-000000000101', 'T097-K1', 60, 20,
  '2001-03-10 10:00+00', 'BL-T097-1', 'Ticket remis apres la livraison (scenario T1-15)')$$, 'ticket du voyage 1 rattache');
SELECT lives_ok($$SELECT public.rattacher_ticket_cbg('00000000-0000-4000-b697-000000000102', 'T097-K2', 62, 20,
  '2001-03-20 10:00+00', 'BL-T097-2', 'Ticket remis apres la livraison (scenario T1-15)')$$, 'ticket du voyage 2 rattache');
CREATE TEMP TABLE imp097 AS SELECT public.importer_releve_cbg_v2('CBG-T097-03', '2001-03-01', '2001-03-31', '00000000-0000-4000-b697-0000000000a2',
  'releve-mars.csv', repeat('7', 64),
  '[{"ticket":"T097-K1","date":"2001-03-10","immatriculation":"T097-0001-A","net":"40"},
    {"ticket":"T097-K2","date":"2001-03-20","immatriculation":"T097-0001-A","net":"42"}]') AS rapport;
SELECT is((SELECT string_agg(classe || '=' || nombre, ',' ORDER BY classe)
             FROM public.rapprocher_pesees((SELECT (rapport ->> 'releve_id')::uuid FROM imp097))),
  'concordant=2', 'releve CBG importe et rapproche : deux lignes concordantes');

-- 3. Reconciliation ------------------------------------------------------
CREATE TEMP TABLE r097 AS SELECT public.ouvrir_reconciliation('00000000-0000-4000-b697-0000000000c1', '2001-03-01', '2001-03-31',
  'recu', 2, '00000000-0000-4000-b697-0000000000a1', NULL) AS id;
SELECT is((SELECT string_agg(reference || ':' || tonnage_base || ':' || public.statut_ligne(decision, anomalies), ',' ORDER BY reference)
             FROM public.reconciliation_lignes WHERE reconciliation_id = (SELECT id FROM r097)),
  'T097-V1:40:facturable,T097-V2:42:facturable', 'reconciliation : deux voyages facturables au net CBG');
SELECT lives_ok($$SELECT public.cloturer_reconciliation((SELECT id FROM r097))$$, 'reconciliation cloturee');
SELECT is((SELECT (statut, tonnage_facturable, voyages_facturables)::text FROM public.reconciliations WHERE id = (SELECT id FROM r097)),
  '(cloturee,82,2)', 'reconciliation cloturee : 82 t, 2 voyages');

-- 4. Facture ---------------------------------------------------------------
CREATE TEMP TABLE f097 AS SELECT public.generer_facture((SELECT id FROM r097), 0, NULL) AS id;
SELECT is((SELECT string_agg(cv.numero || ':' || l.quantite || 'x' || l.prix_unitaire || '=' || l.montant, ',' ORDER BY cv.numero)
             FROM public.facture_lignes l JOIN public.contrat_versions cv ON cv.id = l.contrat_version_id
            WHERE l.facture_id = (SELECT id FROM f097)),
  '0:40x5=200.00,1:42x6=252.00', 'facture ventilee par version : chaque voyage au tarif de sa date');
SELECT is((SELECT (montant_ht, statut)::text FROM public.factures WHERE id = (SELECT id FROM f097)), '(452.00,brouillon)',
  'montant HT = somme des lignes, facture en brouillon');

-- 5. Tracabilite : chaque ligne de facture remonte a ses voyages ------------
SELECT is((SELECT count(*)::int FROM public.facture_lignes l
            WHERE l.facture_id = (SELECT id FROM f097)
              AND (l.quantite, substring(l.libelle FROM '\((\d+) voyages')::int) IS DISTINCT FROM (
                SELECT (sum(rl.tonnage_base), count(*)::int) FROM public.reconciliation_lignes rl
                 WHERE rl.reconciliation_id = (SELECT reconciliation_id FROM public.factures WHERE id = l.facture_id)
                   AND public.statut_ligne(rl.decision, rl.anomalies) = 'facturable'
                   AND public.version_contrat_applicable('00000000-0000-4000-b697-0000000000c1', rl.date_voyage) = l.contrat_version_id)),
  0, 'chaque ligne : quantite et nombre de voyages = somme des voyages facturables de sa version');
SELECT is((SELECT count(*)::int FROM public.reconciliation_lignes rl
            JOIN public.factures f ON f.reconciliation_id = rl.reconciliation_id AND f.id = (SELECT id FROM f097)
            LEFT JOIN public.tickets_pesee_cbg t ON t.trip_id = rl.trip_id AND upper(t.ticket) = upper(rl.ticket)
            LEFT JOIN public.releves_cbg_lignes cl ON cl.id = rl.releve_cbg_ligne_id
           WHERE public.statut_ligne(rl.decision, rl.anomalies) = 'facturable'
             AND (t.id IS NULL OR cl.id IS NULL OR coalesce(cl.net, cl.brut - cl.tare) <> rl.tonnage_base)),
  0, 'chaque voyage facture : ticket CBG et ligne du releve officiel retrouves, net du releve = tonnage facture');
SELECT is((SELECT string_agg(reference || ':' || tonnes_retenues || ':' || statut_ligne || ':' || (reconciliation_id = (SELECT id FROM r097)), ',' ORDER BY reference)
             FROM public.v_tonnage_voyages WHERE trip_id IN ('00000000-0000-4000-b697-000000000101', '00000000-0000-4000-b697-000000000102')),
  'T097-V1:40:facturable:true,T097-V2:42:facturable:true',
  'source unique du tonnage (v_tonnage_voyages) : retenu = ligne facturable de la reconciliation cloturee');
SELECT is((SELECT tonnes_retenues FROM public.v_realisation_objectifs WHERE id = (SELECT id FROM o097)), 40::numeric,
  'realisation de l''objectif du 10 mars : 40 t retenues (meme source)');

-- 6. Dossier financier : versions effectivement appliquees -------------------
CREATE TEMP TABLE d097 AS SELECT public.dossier_financier((SELECT id FROM f097)) AS d;
SELECT is((SELECT string_agg((v ->> 'numero') || ':' || (v ->> 'lignes') || ':' || (v ->> 'montant_ht'), ',' ORDER BY (v ->> 'numero'))
             FROM d097, jsonb_array_elements(d -> 'contrat' -> 'versions_appliquees') v),
  '0:1:200.00,1:1:252.00', 'dossier financier : les deux versions appliquees, avec lignes et montants');
SELECT is((SELECT d -> 'contrat' -> 'version_applicable' FROM d097), 'null'::jsonb,
  'plusieurs versions : aucune version unique affichee');
SELECT is((SELECT string_agg(l -> 'contrat_version' ->> 'numero', ',' ORDER BY (l ->> 'ordre')::int) FROM d097, jsonb_array_elements(d -> 'lignes') l),
  '0,1', 'chaque ligne du dossier porte sa version');
SELECT ok((SELECT bool_and(v ->> 'base' = 'lignes de la facture') FROM d097, jsonb_array_elements(d -> 'contrat' -> 'versions_appliquees') v),
  'versions lues sur les lignes, pas a la date d''emission');

SELECT * FROM finish();
ROLLBACK;
