BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(9);

INSERT INTO auth.users (id, email) VALUES
 ('00000000-0000-4000-b649-000000000001','finance.t649@exemple.invalid');
INSERT INTO public.profiles (id,role,full_name,status) VALUES
 ('00000000-0000-4000-b649-000000000001','contract_manager','Finance T649','active')
ON CONFLICT (id) DO UPDATE SET role = excluded.role, status = excluded.status, site_id = NULL;
INSERT INTO public.droits_utilisateur (utilisateur,module,niveau) VALUES
 ('00000000-0000-4000-b649-000000000001','invoices','ecriture')
ON CONFLICT (utilisateur,module) DO UPDATE SET niveau = excluded.niveau;
INSERT INTO public.contrats (id,reference,intitule,nature,contrepartie,devise,date_debut,statut) VALUES
 ('00000000-0000-4000-b649-0000000000c1','TEST-T649-CBG','Transport T649','client','CBG','USD','2001-01-01','actif');
INSERT INTO public.factures (id,numero,type,contrat_id,objet,devise,taux_taxe_pct,montant_ht,montant_taxe,montant_ttc,
 statut,date_emission,date_echeance,periode_debut,periode_fin)
VALUES ('00000000-0000-4000-b649-0000000000f1','TEST-T649-F1','facture','00000000-0000-4000-b649-0000000000c1','Transport','USD',0,200,0,200,
 'emise',current_date-40,current_date-10,current_date-70,current_date-41);

CREATE FUNCTION pg_temp.facture() RETURNS uuid LANGUAGE sql IMMUTABLE
AS $$ SELECT '00000000-0000-4000-b649-0000000000f1'::uuid $$;
INSERT INTO public.contrat_versions (id, contrat_id, numero, intitule, date_effet)
VALUES ('00000000-0000-4000-b649-0000000000e0','00000000-0000-4000-b649-0000000000c1',0,'Initial','2001-01-01');
INSERT INTO public.contrat_tarifs (version_id,libelle,unite,prix,ordre)
VALUES ('00000000-0000-4000-b649-0000000000e0','Transport','tonne',5,1);
INSERT INTO public.facture_lignes (facture_id,ordre,libelle,quantite,unite,prix_unitaire,montant,contrat_version_id)
VALUES (pg_temp.facture(),1,'Transport',40,'tonne',5,200,'00000000-0000-4000-b649-0000000000e0');
SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-b649-000000000001',true);
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE recu AS SELECT public.enregistrer_encaissement_idempotent(
 '00000000-0000-4000-b649-0000000000e1',pg_temp.facture(),current_date,50,'virement',' B-17 ',' Controle ') AS id;
SELECT ok(EXISTS(SELECT FROM public.encaissements e JOIN recu USING(id)
 WHERE saisi_par=auth.uid() AND saisi_le IS NOT NULL AND facture_id=pg_temp.facture()
 AND date_encaissement=current_date AND montant=50 AND mode='virement'
 AND reference='B-17' AND note='Controle' AND cle_client='00000000-0000-4000-b649-0000000000e1'),
 'trace du reglement conservee avec auteur, date, reference et cle');
SELECT throws_ok($$UPDATE public.encaissements SET reference='B-18' WHERE id=(SELECT id FROM recu)$$,
 '42501',NULL,'reference non modifiable');
SELECT throws_ok($$DELETE FROM public.encaissements WHERE id=(SELECT id FROM recu)$$,
 '42501',NULL,'reglement non supprimable');
SELECT throws_ok($$UPDATE public.factures SET montant_ttc=500 WHERE id=pg_temp.facture()$$,
 '42501',NULL,'total protege');
SELECT throws_ok($$DELETE FROM public.factures WHERE id=pg_temp.facture()$$,
 '42501',NULL,'facture non supprimable');
SELECT throws_ok($$UPDATE public.facture_lignes SET prix_unitaire=9 WHERE facture_id=pg_temp.facture()$$,
 '42501',NULL,'prix facture protege');
SELECT throws_ok($$SELECT public.definir_tarif_contrat((SELECT id FROM public.contrat_tarifs
 WHERE version_id='00000000-0000-4000-b649-0000000000e0'),NULL,'{"prix":9}'::jsonb,'Hausse')$$,
 '22023',NULL,'tarif applicable non revisable sur place');
SELECT ok(EXISTS(SELECT FROM public.facture_lignes l JOIN public.contrat_tarifs t ON t.version_id=l.contrat_version_id
 WHERE l.facture_id=pg_temp.facture() AND l.prix_unitaire=5 AND t.prix=5), 'version et prix preserves');
SELECT is((SELECT reste FROM public.v_creances WHERE id=pg_temp.facture()),150::numeric,'solde preserve');
SELECT * FROM finish();
ROLLBACK;
