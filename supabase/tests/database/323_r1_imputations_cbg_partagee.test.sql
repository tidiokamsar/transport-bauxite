-- Tests R1 (D-278, migration 20270117100000) : imputations d'immobilisation
-- CBG et partagee. Contrainte elargie ; declaration ; un arret impute a CBG,
-- comme a l'exploitant, n'admet pas d'intervention du loueur, un arret
-- partage oui ; FIMM accepte les deux valeurs, ecart d'information pour le
-- partage ; FM alerte pour CBG ; rapport loueur, etat Neemba et disponibilite
-- montrent les heures CBG et partagees a part ; le controle de la facture du
-- loueur signale le partage sans rien deduire ; nouvelles versions des
-- modeles, circuits recopies. Periode de mars 2001, vide en production.
-- Tout est annule.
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
-- Valeur et remarque d'un indicateur d'un rapport deja calcule.
CREATE FUNCTION pg_temp.v(p_rapport jsonb, p_indicateur text) RETURNS text
LANGUAGE sql AS $$
  SELECT coalesce(l ->> 'valeur', '-') || '|' || coalesce(l ->> 'remarque', '-')
    FROM jsonb_array_elements(p_rapport) l WHERE l ->> 'indicateur' = p_indicateur LIMIT 1;
$$;
CREATE TEMP TABLE IF NOT EXISTS ecarts_fiche (code text, gravite text, libelle text, objet text, attendu text, constate text);

SELECT plan(25);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d278-000000000001', 'maintenance.d278@exemple.invalid'),
  ('00000000-0000-4000-d278-000000000002', 'contrats.d278@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-d278-000000000001', 'maintenance_chief', 'Maintenance D-278', 'active'),
  ('00000000-0000-4000-d278-000000000002', 'contract_manager', 'Contrats D-278', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
-- Droits forces : le test ne depend pas de la matrice des roles.
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT '00000000-0000-4000-d278-000000000001'::uuid, m, n FROM (VALUES ('maintenance', 'ecriture'), ('vehicles', 'lecture')) x(m, n)
UNION ALL
SELECT '00000000-0000-4000-d278-000000000002'::uuid, m, n
  FROM (VALUES ('contracts', 'ecriture'), ('maintenance', 'lecture'), ('trips', 'lecture'), ('reports', 'lecture')) x(m, n)
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-d278-0000000000a1', 'Mine D-278', 'mine');
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-d278-0000000000e1', 'test_jour_d278', 'Jour D-278', '06:00', '18:00', 278);
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut) VALUES
  ('00000000-0000-4000-d278-0000000000c1', 'TEST-D278-LOC', 'Location a l''heure', 'location', 'Neemba', 'USD', '2001-01-01', 'actif');
INSERT INTO public.contrat_versions (id, contrat_id, numero, intitule, date_effet) VALUES
  ('00000000-0000-4000-d278-0000000000c2', '00000000-0000-4000-d278-0000000000c1', 0, 'Contrat initial', '2001-01-01');
INSERT INTO public.contrat_tarifs (version_id, libelle, unite, prix, categorie_materiel) VALUES
  ('00000000-0000-4000-d278-0000000000c2', 'Semi-remorque a l''heure', 'heure', 100, 'Semi-remorque');
-- b1 : engin loue de la periode ; b2 a b6 : arrets en cours (demandes, fiches).
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id, contrat_id) VALUES
  ('00000000-0000-4000-d278-0000000000b1', 'T278-1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d278-0000000000a1', '00000000-0000-4000-d278-0000000000c1'),
  ('00000000-0000-4000-d278-0000000000b2', 'T278-2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d278-0000000000a1', NULL),
  ('00000000-0000-4000-d278-0000000000b3', 'T278-3', 'Test', 40, 'tipper', 'immobilized', '00000000-0000-4000-d278-0000000000a1', NULL),
  ('00000000-0000-4000-d278-0000000000b4', 'T278-4', 'Test', 40, 'tipper', 'immobilized', '00000000-0000-4000-d278-0000000000a1', NULL),
  ('00000000-0000-4000-d278-0000000000b5', 'T278-5', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d278-0000000000a1', NULL),
  ('00000000-0000-4000-d278-0000000000b6', 'T278-6', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d278-0000000000a1', NULL);
-- Poste de 12 h le 10 mars 2001 ; b1 : 2 h loueur, 3 h CBG, 4 h partagees pendant le poste.
INSERT INTO public.postes (id, date_poste, shift_id, site_id, statut) VALUES
  ('00000000-0000-4000-d278-0000000000d1', '2001-03-10', '00000000-0000-4000-d278-0000000000e1', '00000000-0000-4000-d278-0000000000a1', 'ouvert');
INSERT INTO public.immobilisations (vehicle_id, debut, fin, cause, imputation, description, statut) VALUES
  ('00000000-0000-4000-d278-0000000000b1', '2001-03-10 07:00+00', '2001-03-10 09:00+00', 'panne', 'loueur', 'Panne D-278', 'cloturee'),
  ('00000000-0000-4000-d278-0000000000b1', '2001-03-10 09:00+00', '2001-03-10 12:00+00', 'autre', 'cbg', 'Attente CBG D-278', 'cloturee'),
  ('00000000-0000-4000-d278-0000000000b1', '2001-03-10 12:00+00', '2001-03-10 16:00+00', 'panne', 'partagee', 'Arret partage D-278', 'cloturee');
-- Arrets ouverts : b3 partage, b4 exploitant.
INSERT INTO public.immobilisations (id, vehicle_id, debut, cause, imputation, description) VALUES
  ('00000000-0000-4000-d278-0000000000f3', '00000000-0000-4000-d278-0000000000b3', now() - interval '10 hours', 'panne', 'partagee', 'Arret partage'),
  ('00000000-0000-4000-d278-0000000000f4', '00000000-0000-4000-d278-0000000000b4', now() - interval '10 hours', 'pneumatique', 'exploitant', 'Crevaison');
-- 10 h productives pointees et validees pour b1.
INSERT INTO public.fiches_terrain (id, numero, type, date_fiche, site_id, statut, etat) VALUES
  ('00000000-0000-4000-d278-000000000101', 'FP-010310-278', 'pointage_engins', '2001-03-10', '00000000-0000-4000-d278-0000000000a1', 'saisie', 'validee');
INSERT INTO public.pointages_engins (fiche_id, vehicle_id, index_debut, index_fin, heures_productives) VALUES
  ('00000000-0000-4000-d278-000000000101', '00000000-0000-4000-d278-0000000000b1', 1000, 1010, 10);
INSERT INTO public.factures_fournisseur (id, contrat_id, numero_fournisseur, date_facture, periode_debut, periode_fin, devise, montant_ht_facture)
VALUES ('00000000-0000-4000-d278-000000000201', '00000000-0000-4000-d278-0000000000c1', 'D278-2001-03', '2001-04-02', '2001-03-01', '2001-03-31', 'USD', 1000);
INSERT INTO public.factures_fournisseur_lignes (facture_id, vehicle_id, libelle, categorie_materiel, heures_facturees, taux_facture, montant_facture) VALUES
  ('00000000-0000-4000-d278-000000000201', '00000000-0000-4000-d278-0000000000b1', 'T278-1', 'Semi-remorque', 10, 100, 1000);

-- 1. Contrainte et declaration -----------------------------------------------------------
SELECT throws_ok($$INSERT INTO public.immobilisations (vehicle_id, debut, cause, imputation, description)
  VALUES ('00000000-0000-4000-d278-0000000000b6', now() - interval '1 hour', 'panne', 'client', 'x')$$,
  '23514', NULL, 'imputation hors liste refusee par la contrainte');
SELECT pg_temp.se_connecter('00000000-0000-4000-d278-000000000001');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.declarer_immobilisation('00000000-0000-4000-d278-0000000000b2', now() - interval '5 hours',
  'autre', 'cbg', 'Attente de decision CBG')$$, 'declaration d''un arret imputable a CBG');
SELECT is((SELECT imputation FROM public.immobilisations WHERE vehicle_id = '00000000-0000-4000-d278-0000000000b2' AND statut = 'ouverte'),
  'cbg', 'imputation CBG enregistree');

-- 2. Demande d'intervention au loueur ------------------------------------------------------
SELECT throws_ok($$SELECT public.demander_intervention_loueur(
    (SELECT id FROM public.immobilisations WHERE vehicle_id = '00000000-0000-4000-d278-0000000000b2' AND statut = 'ouverte'),
    now() - interval '4 hours', 'telephone', 'Demande')$$,
  '22023', 'Immobilisation imputee a CBG : pas d''intervention du loueur', 'arret CBG : pas d''intervention du loueur');
SELECT throws_ok($$SELECT public.demander_intervention_loueur('00000000-0000-4000-d278-0000000000f4', now() - interval '9 hours', 'telephone', 'Pneu')$$,
  '22023', 'Immobilisation imputee a l''exploitant : pas d''intervention du loueur', 'arret exploitant : message inchange');
SELECT lives_ok($$SELECT public.demander_intervention_loueur('00000000-0000-4000-d278-0000000000f3', now() - interval '9 hours', 'courriel',
  'Arret partage : diagnostic Neemba')$$, 'arret partage : intervention du loueur admise');
RESET ROLE;

-- 3. FIMM et FM : valeurs acceptees, ecarts ----------------------------------------------
INSERT INTO public.fiches_terrain (id, numero, type, date_fiche, site_id, statut) VALUES
  ('00000000-0000-4000-d278-000000000301', 'FIMM-T278-1', 'immobilisation', current_date - 1, '00000000-0000-4000-d278-0000000000a1', 'saisie'),
  ('00000000-0000-4000-d278-000000000302', 'FIMM-T278-2', 'immobilisation', current_date - 1, '00000000-0000-4000-d278-0000000000a1', 'saisie');
INSERT INTO public.fiches_terrain (id, numero, type, date_fiche, site_id, statut, immobilisation_id) VALUES
  ('00000000-0000-4000-d278-000000000303', 'FM-T278-1', 'intervention_loueur', current_date, '00000000-0000-4000-d278-0000000000a1', 'saisie',
   (SELECT id FROM public.immobilisations WHERE vehicle_id = '00000000-0000-4000-d278-0000000000b2' AND statut = 'ouverte')),
  ('00000000-0000-4000-d278-000000000304', 'FM-T278-2', 'intervention_loueur', current_date, '00000000-0000-4000-d278-0000000000a1', 'saisie',
   '00000000-0000-4000-d278-0000000000f3');
INSERT INTO public.fiches_lignes_generiques (fiche_id, rang, donnees) VALUES
  ('00000000-0000-4000-d278-000000000302', 1, '{"vehicle_id": "00000000-0000-4000-d278-0000000000b6", "debut": "08:00", "cause": "panne", "imputation": "partagee", "description": "Arret partage"}'),
  ('00000000-0000-4000-d278-000000000303', 1, '{"quand": "00:00", "delai_contractuel_heures": "4"}'),
  ('00000000-0000-4000-d278-000000000304', 1, '{"quand": "00:00", "delai_contractuel_heures": "4"}');

SELECT throws_ok($$SELECT public.fiche_ligne_immobilisation(f, '{"vehicle_id": "00000000-0000-4000-d278-0000000000b5", "debut": "08:00",
    "cause": "panne", "imputation": "client", "description": "x"}'::jsonb)
  FROM public.fiches_terrain f WHERE f.id = '00000000-0000-4000-d278-000000000301'$$,
  '22023', 'Imputation requise, sans valeur par defaut : loueur, exploitant, cbg, partagee ou a determiner', 'FIMM : valeur hors liste refusee');
CREATE TEMP TABLE fl AS
SELECT public.fiche_ligne_immobilisation(f, '{"vehicle_id": "00000000-0000-4000-d278-0000000000b5", "debut": "08:00",
    "cause": "panne", "imputation": "partagee", "description": "Arret partage"}'::jsonb) AS id
  FROM public.fiches_terrain f WHERE f.id = '00000000-0000-4000-d278-000000000301';
SELECT is((SELECT i.imputation FROM public.immobilisations i WHERE i.id = (SELECT id FROM fl)),
  'partagee', 'FIMM : ligne partagee validee en immobilisation partagee');

SELECT public.fiche_ecarts_immobilisation('00000000-0000-4000-d278-000000000302');
SELECT is((SELECT string_agg(code || '|' || gravite, ',' ORDER BY code) FROM pg_temp.ecarts_fiche WHERE code LIKE 'imputation%'),
  'imputation_partagee|info', 'FIMM : ecart d''information pour l''arret partage, jamais bloquant');
DELETE FROM pg_temp.ecarts_fiche;
SELECT public.fiche_ecarts_intervention_loueur('00000000-0000-4000-d278-000000000303');
SELECT is((SELECT string_agg(code || '|' || gravite, ',' ORDER BY code) FROM pg_temp.ecarts_fiche WHERE code LIKE 'imputation%'),
  'imputation_cbg|alerte', 'FM : arret CBG signale en alerte');
DELETE FROM pg_temp.ecarts_fiche;
SELECT public.fiche_ecarts_intervention_loueur('00000000-0000-4000-d278-000000000304');
SELECT is((SELECT count(*)::integer FROM pg_temp.ecarts_fiche WHERE code LIKE 'imputation%'), 0,
  'FM : arret partage sans ecart d''imputation');
SELECT pg_temp.se_connecter(NULL);

-- 4. Rapport loueur, disponibilite, controle de facture ------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d278-000000000002');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE lo AS SELECT jsonb_agg(to_jsonb(r)) AS r FROM public.rapport_loueur('2001-03-01', '2001-03-31', '00000000-0000-4000-d278-0000000000a1') r;
SELECT is(pg_temp.v((SELECT r FROM lo), 'Dont imputables au loueur') || ' ; ' || pg_temp.v((SELECT r FROM lo), 'Dont imputables à CBG'),
  '2.0|- ; 3.0|-', 'rapport loueur : heures loueur et CBG distinctes');
SELECT is(pg_temp.v((SELECT r FROM lo), 'Dont imputation partagée'),
  '4.0|Part du loueur à arbitrer au rapprochement, jamais calculée', 'rapport loueur : heures partagees a part, part jamais calculee');
SELECT is(pg_temp.v((SELECT r FROM lo), 'Heures d''immobilisation'), '9.0|Bornées à la période et à l''heure actuelle',
  'rapport loueur : total des heures inchange');

CREATE TEMP TABLE d AS SELECT * FROM public.disponibilite_engins('2001-03-01', '2001-03-31', '00000000-0000-4000-d278-0000000000a1');
SELECT is((SELECT concat_ws('|', heures_arret_loueur, heures_arret_exploitant, heures_arret_cbg, heures_arret_partagee, heures_arret_total)
             FROM d WHERE registration = 'T278-1'),
  '2.00|0.00|3.00|4.00|9.00', 'disponibilite : arrets CBG et partages en colonnes propres');
SELECT is((SELECT indisponibilite_loueur_pct FROM d WHERE registration = 'T278-1'), 16.7::numeric,
  'disponibilite : indisponibilite loueur sur les seules heures loueur (2/12)');

SELECT is(public.controler_facture_fournisseur('00000000-0000-4000-d278-000000000201'), 0::numeric,
  'controle facture : rien n''est deduit pour l''arret partage');
SELECT is((SELECT heures_arret_loueur FROM public.factures_fournisseur_lignes WHERE libelle = 'T278-1'), 2.00::numeric,
  'controle facture : heures d''arret loueur sans les heures CBG ni partagees');
SELECT ok((SELECT constat LIKE '%4.00 h d''immobilisation a imputation partagee : part du loueur a arbitrer%'
             FROM public.factures_fournisseur_lignes WHERE libelle = 'T278-1'),
  'controle facture : constat d''information pour l''arret partage');
RESET ROLE;
SELECT pg_temp.se_connecter(NULL);

-- 5. Etat Neemba (service_role) -----------------------------------------------------------
CREATE TEMP TABLE en AS
SELECT x.o_corps FROM public.etat_neemba_donnees('00000000-0000-4000-d278-0000000000a1', '2001-03-01', '2001-03-31',
  (SELECT m.sections FROM public.documents_modeles m WHERE m.code = 'ETAT-NEEMBA' AND m.actif ORDER BY m.version DESC LIMIT 1)) x;
SELECT is((SELECT concat_ws('|', round((l ->> 'heures_immo_loueur')::numeric, 1), round((l ->> 'heures_immo_cbg')::numeric, 1),
                             round((l ->> 'heures_immo_partagee')::numeric, 1))
             FROM en, jsonb_array_elements(en.o_corps -> 'tableaux') t, jsonb_array_elements(t -> 'lignes') l
            WHERE t ->> 'cle' = 'engins'),
  '2.0|3.0|4.0', 'etat Neemba : heures CBG et partagees par engin');
SELECT is((SELECT concat_ws('|', round((o_corps -> 'totaux' ->> 'heures_immo_cbg')::numeric, 1),
                             round((o_corps -> 'totaux' ->> 'heures_immo_partagee')::numeric, 1)) FROM en),
  '3.0|4.0', 'etat Neemba : totaux CBG et partages');

-- 6. Modeles et droits ---------------------------------------------------------------------
SELECT ok((SELECT sections::text LIKE '%"valeur": "cbg"%' AND sections::text LIKE '%"valeur": "partagee"%' AND objectif LIKE '%(D-278)%'
             FROM public.documents_modeles WHERE code = 'FIMM' AND actif ORDER BY version DESC LIMIT 1),
  'FIMM : derniere version avec les options CBG et partagee');
SELECT ok((SELECT sections::text LIKE '%"heures_immo_cbg"%' AND sections::text LIKE '%"heures_immo_partagee"%' AND objectif LIKE '%(D-278)%'
             FROM public.documents_modeles WHERE code = 'ETAT-NEEMBA' AND actif ORDER BY version DESC LIMIT 1),
  'ETAT-NEEMBA : derniere version avec les colonnes CBG et partagee');
SELECT is((SELECT count(*)::integer FROM public.documents_modeles m
            WHERE m.code IN ('FIMM', 'ETAT-NEEMBA') AND m.objectif LIKE '%(D-278)%'
              AND (SELECT count(*) FROM public.documents_circuits c WHERE c.modele_code = m.code AND c.modele_version = m.version AND c.actif)
                = (SELECT count(*) FROM public.documents_circuits c WHERE c.modele_code = m.code AND c.modele_version = m.version - 1 AND c.actif)
              AND (SELECT count(*) FROM public.documents_circuits c WHERE c.modele_code = m.code AND c.modele_version = m.version AND c.actif) > 0),
  2, 'circuits recopies de la version precedente');
SELECT ok(has_function_privilege('authenticated', 'public.disponibilite_engins(date, date, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.disponibilite_engins(date, date, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.etat_neemba_donnees(uuid, date, date, jsonb)', 'EXECUTE'),
  'droits reemis : disponibilite pour authenticated, pas anon ; etat Neemba reserve au serveur');

SELECT * FROM finish();
ROLLBACK;
