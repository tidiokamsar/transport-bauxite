BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(16);

INSERT INTO auth.users (id, email) VALUES
 ('00000000-0000-4000-b647-000000000001','finance.t647@exemple.invalid'),
 ('00000000-0000-4000-b647-000000000002','direction.t647@exemple.invalid'),
 ('00000000-0000-4000-b647-000000000003','lecture.t647@exemple.invalid');
INSERT INTO public.profiles (id,role,full_name,status) VALUES
 ('00000000-0000-4000-b647-000000000001','accountant','Finance T647','active'),
 ('00000000-0000-4000-b647-000000000002','director','Direction T647','active'),
 ('00000000-0000-4000-b647-000000000003','accountant','Lecture T647','active')
ON CONFLICT (id) DO UPDATE SET role = excluded.role, status = excluded.status, site_id = NULL;
INSERT INTO public.droits_utilisateur (utilisateur,module,niveau) VALUES
 ('00000000-0000-4000-b647-000000000001','invoices','ecriture'),
 ('00000000-0000-4000-b647-000000000003','invoices','lecture')
ON CONFLICT (utilisateur,module) DO UPDATE SET niveau = excluded.niveau;
INSERT INTO public.contrats (id,reference,intitule,nature,contrepartie,devise,date_debut,statut) VALUES
 ('00000000-0000-4000-b647-0000000000c1','TEST-T647-CBG','Transport T647','client','CBG','USD','2001-01-01','actif');
INSERT INTO public.factures (id,numero,type,contrat_id,objet,devise,taux_taxe_pct,montant_ht,montant_taxe,montant_ttc,
 statut,date_emission,date_echeance,periode_debut,periode_fin)
VALUES ('00000000-0000-4000-b647-0000000000f1','TEST-T647-F1','facture','00000000-0000-4000-b647-0000000000c1','Transport','USD',0,200,0,200,
 'emise',current_date-40,current_date-10,current_date-70,current_date-41);

CREATE FUNCTION pg_temp.facture() RETURNS uuid LANGUAGE sql IMMUTABLE
AS $$ SELECT '00000000-0000-4000-b647-0000000000f1'::uuid $$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-b647-000000000001',true);
INSERT INTO public.documents(id,document_number,document_type,title,reference_type,reference_id,modele_code,module,statut,hash_final)
  VALUES(pg_temp.facture(),'T647','facture','T647','facture',pg_temp.facture(),'FACT-CBG','invoices','signe',repeat('b',64));
SELECT throws_ok($$SELECT preparer_transmission_facture(pg_temp.facture(),'email','a@example.invalid')$$,'P0001',NULL,'Original obligatoire');
INSERT INTO public.pieces_jointes(id,objet_type,objet_id,module,chemin,nom,type_mime,taille,statut,depose_par,confirme_le)
 VALUES(pg_temp.facture(),'document',pg_temp.facture(),'invoices','t647/a.pdf','a.pdf','application/pdf',1000,'deposee',auth.uid(),now());
INSERT INTO public.documents_pdf(document_id,reference,version_document,piece_id,sha256,taille,statut_document,hash_final,produit_par)
 VALUES(pg_temp.facture(),'T647',1,pg_temp.facture(),repeat('a',64),1000,'signe',repeat('b',64),auth.uid());
SET LOCAL ROLE authenticated;
SELECT preparer_transmission_facture(pg_temp.facture(),'email','a@example.invalid');
CREATE FUNCTION pg_temp.t() RETURNS uuid LANGUAGE sql AS $$ SELECT id FROM public.transmissions_facture WHERE facture_id=pg_temp.facture() $$;
CREATE FUNCTION pg_temp.k() RETURNS uuid LANGUAGE sql AS $$ SELECT tentative FROM public.transmissions_facture WHERE id=pg_temp.t() $$;
SELECT is(preparer_transmission_facture(pg_temp.facture(),'email','a@Example.invalid'),pg_temp.t(),'Preparation idempotente');
SELECT throws_ok($$UPDATE transmissions_facture SET chemin='autre'$$,'42501',NULL,'Original fige');
SELECT throws_ok($$SELECT avancer_transmission_facture(pg_temp.t(),'sent')$$,'42501',NULL,'Envoi non declarable');
SELECT avancer_transmission_facture(pg_temp.t(),'queued');
SELECT throws_ok($$SELECT reserver_transmission_facture(pg_temp.t())$$,'42501',NULL,'Reservation privee');
SELECT throws_ok($$SELECT constater_transmission_facture(pg_temp.t(),NULL,'sent','x')$$,'42501',NULL,'Preuves reservees');
RESET ROLE;
SET LOCAL ROLE service_role; SELECT reserver_transmission_facture(pg_temp.t()); RESET ROLE;
SELECT is((SELECT statut FROM transmissions_facture WHERE id=pg_temp.t()),'sending','Reservation visible en vol');
SELECT throws_ok($$SELECT reserver_transmission_facture(pg_temp.t())$$,'P0001',NULL,'Pas de double tentative');
SELECT throws_ok($$SELECT constater_transmission_facture(pg_temp.t(),pg_temp.k(),'sent',' ')$$,'22023',NULL,'Preuve obligatoire');
SAVEPOINT essai;
SELECT constater_transmission_facture(pg_temp.t(),pg_temp.k(),'failed','Sort incertain');
SELECT throws_ok($$SELECT avancer_transmission_facture(pg_temp.t(),'queued')$$,'P0001',NULL,'Reprise ambigue bloquee');
ROLLBACK TO essai;
SET LOCAL ROLE service_role; SELECT constater_transmission_facture(pg_temp.t(),pg_temp.k(),'sent','SMTP'); RESET ROLE;
SELECT throws_ok($$SELECT constater_transmission_facture(pg_temp.t(),pg_temp.k(),'acknowledged','AR')$$,'P0001',NULL,'Livraison requise');
SELECT constater_transmission_facture(pg_temp.t(),pg_temp.k(),'destination_server','DSN relais destinataire');
SELECT is((SELECT statut FROM transmissions_facture WHERE id=pg_temp.t()),'destination_server','Serveur destinataire distinct de livraison');
SELECT throws_ok($$SELECT constater_transmission_facture(pg_temp.t(),pg_temp.k(),'acknowledged','AR')$$,'P0001',NULL,'Pas d accuse sur seule remise serveur');
SELECT constater_transmission_facture(pg_temp.t(),pg_temp.k(),'delivered','DSN');
SELECT constater_transmission_facture(pg_temp.t(),pg_temp.k(),'acknowledged','AR');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*) FROM evenements_transmission WHERE transmission_id=pg_temp.t()),7::bigint,'Historique complet');
SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-b647-000000000003',true);
SELECT throws_ok($$SELECT avancer_transmission_facture(pg_temp.t(),'queued')$$,'42501',NULL,'Lecture seule');
SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-b647-000000000099',true);
SELECT is((SELECT count(*) FROM evenements_transmission),0::bigint,'Historique invisible sans profil');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
