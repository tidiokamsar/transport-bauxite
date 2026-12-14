BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(15);

INSERT INTO auth.users (id, email) VALUES
 ('00000000-0000-4000-b644-000000000001','finance.t644@exemple.invalid'),
 ('00000000-0000-4000-b644-000000000002','direction.t644@exemple.invalid'),
 ('00000000-0000-4000-b644-000000000003','lecture.t644@exemple.invalid');
INSERT INTO public.profiles (id,role,full_name,status) VALUES
 ('00000000-0000-4000-b644-000000000001','accountant','Finance T644','active'),
 ('00000000-0000-4000-b644-000000000002','director','Direction T644','active'),
 ('00000000-0000-4000-b644-000000000003','accountant','Lecture T644','active')
ON CONFLICT (id) DO UPDATE SET role = excluded.role, status = excluded.status, site_id = NULL;
INSERT INTO public.droits_utilisateur (utilisateur,module,niveau) VALUES
 ('00000000-0000-4000-b644-000000000001','invoices','ecriture'),
 ('00000000-0000-4000-b644-000000000003','invoices','lecture')
ON CONFLICT (utilisateur,module) DO UPDATE SET niveau = excluded.niveau;
INSERT INTO public.contrats (id,reference,intitule,nature,contrepartie,devise,date_debut,statut) VALUES
 ('00000000-0000-4000-b644-0000000000c1','TEST-T644-CBG','Transport T644','client','CBG','USD','2001-01-01','actif');
INSERT INTO public.factures (id,numero,type,contrat_id,objet,devise,taux_taxe_pct,montant_ht,montant_taxe,montant_ttc,
 statut,date_emission,date_echeance,periode_debut,periode_fin)
VALUES ('00000000-0000-4000-b644-0000000000f1','TEST-T644-F1','facture','00000000-0000-4000-b644-0000000000c1','Transport','USD',0,200,0,200,
 'emise',current_date-40,current_date-10,current_date-70,current_date-41);

CREATE FUNCTION pg_temp.facture() RETURNS uuid LANGUAGE sql IMMUTABLE
AS $$ SELECT '00000000-0000-4000-b644-0000000000f1'::uuid $$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-b644-000000000003',true);
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.creer_avoir(pg_temp.facture(),30,'Contrôle du dossier')$$,'42501',NULL,'lecture seule : avoir refusé');
SELECT throws_ok($$SELECT public.enregistrer_encaissement(pg_temp.facture(),current_date,100,'virement')$$,
 '42501',NULL,'lecture seule : encaissement refusé');

SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-b644-000000000001',true);
SELECT is((SELECT statut_recouvrement FROM public.etat_creances(current_date-40,current_date) WHERE facture_id=pg_temp.facture()),
 'en_retard','la facture échue non réglée reste en retard');
SELECT throws_ok($$SELECT public.creer_avoir(pg_temp.facture(),30,'  ')$$,'22023',NULL,'motif d’avoir obligatoire');
CREATE TEMP TABLE avoir644 AS SELECT public.creer_avoir(pg_temp.facture(),30,'Correction du dossier T644') AS id;
SELECT is((SELECT reste FROM public.v_creances WHERE id=pg_temp.facture()),200::numeric,'le brouillon d’avoir laisse le solde intact');
SELECT throws_ok($$SELECT public.creer_avoir(pg_temp.facture(),171,'Dépassement du montant disponible')$$,
 '22023',NULL,'un avoir supplémentaire ne peut dépasser le plafond restant');
SELECT is(public.avancer_facture((SELECT id FROM avoir644),'soumettre'),'a_signer','avoir soumis à la direction');
SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-b644-000000000002',true);
SELECT is(public.avancer_facture((SELECT id FROM avoir644),'signer'),'signee','avoir signé par la direction');
SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-b644-000000000001',true);
SELECT is(public.avancer_facture((SELECT id FROM avoir644),'emettre',NULL,current_date),'emise','avoir émis');
SELECT is((SELECT ARRAY[montant_ttc,avoirs,reste] FROM public.v_creances WHERE id=pg_temp.facture()),
 ARRAY[200,-30,170]::numeric[],'l’avoir émis réduit la créance en conservant le montant d’origine');
SELECT lives_ok($$SELECT public.enregistrer_encaissement(pg_temp.facture(),current_date,100,'virement','TEST-T644-P1')$$,
 'paiement partiel affecté');
SELECT throws_ok($$SELECT public.enregistrer_encaissement(pg_temp.facture(),current_date,71,'virement','TEST-T644-EXCEDENT')$$,
 '22023',NULL,'plafond d’encaissement calculé après avoir et paiement');
SELECT lives_ok($$SELECT public.enregistrer_encaissement(pg_temp.facture(),current_date,70,'virement','TEST-T644-P2')$$,
 'paiement du solde affecté');
SELECT is((SELECT statut_recouvrement FROM public.etat_creances(current_date-40,current_date) WHERE facture_id=pg_temp.facture()),
 'soldee','la créance réglée est soldée');
SELECT is((SELECT count(*) FROM public.encaissements WHERE facture_id=pg_temp.facture()),2::bigint,
 'seuls les deux encaissements acceptés sont conservés');
SELECT * FROM finish();
ROLLBACK;
