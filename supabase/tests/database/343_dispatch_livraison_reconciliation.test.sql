-- Le voyage, le ticket et la réconciliation sont créés par les fonctions métier.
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

SELECT plan(25);

-- Donnees de reference ---------------------------------------------------
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b643-000000000001', 'exploitation.t643@exemple.invalid'),
  ('00000000-0000-4000-b643-000000000002', 'direction.t643@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b643-000000000001', 'operations_manager', 'Exploitation T643', 'active'),
  ('00000000-0000-4000-b643-000000000002', 'director', 'Direction T643', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT '00000000-0000-4000-b643-000000000001', m, 'ecriture' FROM unnest(ARRAY['trips', 'invoices', 'contracts']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b643-0000000000a1', 'Mine T643', 'mine'),
  ('00000000-0000-4000-b643-0000000000a2', 'Port CBG T643', 'depot');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type) VALUES
  ('00000000-0000-4000-b643-0000000000b1', 'T643-0001-A', 'Test', 60, 'tipper');
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut, delai_paiement_jours) VALUES
  ('00000000-0000-4000-b643-0000000000c1', 'TEST-T643-CBG', 'Transport T643', 'client', 'CBG', 'USD', '2001-01-01', 'actif', 30);
INSERT INTO public.contrat_versions (id, contrat_id, numero, intitule, date_effet) VALUES
  ('00000000-0000-4000-b643-0000000000e0', '00000000-0000-4000-b643-0000000000c1', 0, 'Tarif initial', '2001-01-01'),
  ('00000000-0000-4000-b643-0000000000e1', '00000000-0000-4000-b643-0000000000c1', 1, 'Tarif futur', current_date + 1);
INSERT INTO public.contrat_tarifs (version_id, libelle, unite, prix, ordre) VALUES
  ('00000000-0000-4000-b643-0000000000e0', 'Transport bauxite', 'tonne', 5, 1),
  ('00000000-0000-4000-b643-0000000000e1', 'Transport bauxite', 'tonne', 6, 1);

INSERT INTO public.drivers (id,name,license_number,license_category,license_expiry,hire_date,status)
VALUES ('00000000-0000-4000-b643-0000000000d1','Conducteur T643','TEST-T643','C',current_date+30,current_date-30,'active');
INSERT INTO public.tare_references (vehicle_id,tare_tonnes,statut,motif,valide_par,valide_le)
VALUES ('00000000-0000-4000-b643-0000000000b1',20,'validee','Tare de test','00000000-0000-4000-b643-000000000001',now()-interval '1 day');

SELECT pg_temp.se_connecter('00000000-0000-4000-b643-000000000001');
SET LOCAL ROLE authenticated;
SELECT is(public.preparer_voyages(current_date,'00000000-0000-4000-b643-0000000000a1',
  '00000000-0000-4000-b643-0000000000a2',NULL,1),1,'le Dispatch prépare le voyage');
CREATE TEMP TABLE v643 AS SELECT id FROM public.trips WHERE departure_site_id = '00000000-0000-4000-b643-0000000000a1';
SELECT is((SELECT etat FROM public.trips WHERE id = (SELECT id FROM v643)),'PLANNED','le voyage commence planifié');
SELECT lives_ok($$SELECT public.decider_affectation((SELECT id FROM v643),'acceptee',
  '00000000-0000-4000-b643-0000000000b1','00000000-0000-4000-b643-0000000000d1',NULL)$$,'le Dispatch affecte le camion et le conducteur');
CREATE TEMP TABLE fr643 AS SELECT public.preparer_fiche('rotations',current_date,'00000000-0000-4000-b643-0000000000a1',NULL,
  '00000000-0000-4000-b643-0000000000b1','00000000-0000-4000-b643-0000000000d1',NULL,'{"pesee":"arrivee"}') AS id;
SELECT is(public.saisir_rotation((SELECT id FROM fr643),(SELECT id FROM v643),jsonb_build_array(
  jsonb_build_object('etat','AT_LOADING','quand',now()),
  jsonb_build_object('etat','LOADING','quand',now()),
  jsonb_build_object('etat','LOADED','quand',now()),
  jsonb_build_object('etat','IN_TRANSIT','quand',now()),
  jsonb_build_object('etat','AT_DESTINATION','quand',now()),
  jsonb_build_object('etat','UNLOADING','quand',now()),
  jsonb_build_object('etat','WEIGHED_IN','quand',now(),'donnees',jsonb_build_object('brut',60,'tare',20,'ticket','T643-K1')),
  jsonb_build_object('etat','DELIVERED','quand',now())
)),'DELIVERED','la fiche suit le cycle jusqu’à la livraison');
SELECT is((SELECT etat FROM public.trips WHERE id = (SELECT id FROM v643)),'DELIVERED','la livraison est enregistrée dans le voyage');
SELECT is((SELECT count(*) FROM public.tickets_pesee_cbg WHERE trip_id = (SELECT id FROM v643) AND net = 40),
  1::bigint,'le ticket de livraison est enregistré pour ce voyage');
CREATE TEMP TABLE imp643 AS
SELECT public.importer_releve_cbg_v2('CBG-T643',current_date,current_date,'00000000-0000-4000-b643-0000000000a2',
  'releve-t643.csv',repeat('9',64), jsonb_build_array(jsonb_build_object('ticket','T643-K1',
    'date',current_date,'immatriculation','T643-0001-A','net','40'))) AS rapport;
SELECT is((SELECT string_agg(classe || '=' || nombre,',') FROM public.rapprocher_pesees((SELECT (rapport->>'releve_id')::uuid FROM imp643))),
  'concordant=1','le relevé officiel CBG confirme le ticket terrain');
CREATE TEMP TABLE r643 AS SELECT public.ouvrir_reconciliation('00000000-0000-4000-b643-0000000000c1',current_date,current_date,
  'recu',2,'00000000-0000-4000-b643-0000000000a1',NULL) AS id;
SELECT is((SELECT count(*) FROM public.reconciliation_lignes WHERE reconciliation_id = (SELECT id FROM r643)
  AND trip_id = (SELECT id FROM v643) AND tonnage_base = 40 AND releve_cbg_ligne_id IS NOT NULL
  AND public.statut_ligne(decision,anomalies) = 'facturable'),1::bigint,'la réconciliation rattache le même voyage au tonnage officiel');
SELECT lives_ok($$SELECT public.cloturer_reconciliation((SELECT id FROM r643))$$,'le voyage livré permet de clôturer la réconciliation');

-- Le même dossier alimente la facture puis le registre des encaissements.
CREATE TEMP TABLE f643 AS SELECT public.generer_facture((SELECT id FROM r643),0) AS id;
SELECT is((SELECT count(*) FROM public.facture_lignes WHERE facture_id = (SELECT id FROM f643)
  AND contrat_version_id = '00000000-0000-4000-b643-0000000000e0' AND quantite = 40
  AND prix_unitaire = 5 AND montant = 200),1::bigint,'la facture utilise le tonnage retenu et le tarif à la date du voyage');
SELECT is((SELECT reconciliation_id FROM public.factures WHERE id = (SELECT id FROM f643)),
  (SELECT id FROM r643),'le justificatif remonte à la réconciliation du même voyage');
SELECT throws_ok($$SELECT public.generer_facture((SELECT id FROM r643),0)$$,'23505',NULL,
  'une seule facture active pour la réconciliation');
SELECT is(public.avancer_facture((SELECT id FROM f643),'soumettre'),'a_signer','la préparation soumet la facture à la direction');
SELECT pg_temp.se_connecter('00000000-0000-4000-b643-000000000002');
SELECT is(public.avancer_facture((SELECT id FROM f643),'signer'),'signee','la direction signe la facture');
SELECT pg_temp.se_connecter('00000000-0000-4000-b643-000000000001');
SELECT is(public.avancer_facture((SELECT id FROM f643),'emettre',NULL,current_date),'emise','la facture signée est émise');
SELECT is((SELECT reste FROM public.v_creances WHERE id = (SELECT id FROM f643)),200::numeric,'la créance reprend le total de la facture');
SELECT lives_ok($$SELECT public.enregistrer_encaissement((SELECT id FROM f643),current_date,75,'virement','TEST-T643-P1')$$,
  'le premier versement est affecté à la facture');
SELECT is((SELECT reste FROM public.v_creances WHERE id = (SELECT id FROM f643)),125::numeric,'le premier versement réduit le solde');
SELECT throws_ok($$SELECT public.enregistrer_encaissement((SELECT id FROM f643),current_date,126,'virement','TEST-T643-EXCEDENT')$$,
  '22023',NULL,'un versement supérieur au solde est refusé');
SELECT lives_ok($$SELECT public.enregistrer_encaissement((SELECT id FROM f643),current_date,125,'virement','TEST-T643-P2')$$,
  'le second versement est affecté à la facture');
SELECT is((SELECT reste FROM public.v_creances WHERE id = (SELECT id FROM f643)),0::numeric,'la créance est soldée');

-- Meme facture issue du voyage. Les identites et le cachet sont des fixtures.
RESET ROLE;
INSERT INTO auth.users(id,email) VALUES('00000000-0000-4000-b643-000000000003','comptabilite.t643@exemple.invalid');
INSERT INTO public.profiles(id,role,full_name,status) VALUES
 ('00000000-0000-4000-b643-000000000003','accountant','Comptable T643','active')
 ON CONFLICT(id) DO UPDATE SET role=excluded.role,status=excluded.status,site_id=NULL;
UPDATE public.documents_cachets SET actif=true, types_documents=ARRAY['FACT-CBG'], valide_du=current_date, responsable='00000000-0000-4000-b643-000000000002'
 WHERE libelle='Cachet physique - Direction generale' AND retire_le IS NULL;
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE doc643 AS SELECT (public.generer_document('FACT-CBG',NULL,'facture',(SELECT id FROM f643))->>'id')::uuid AS id;
SELECT is((SELECT reference_id FROM public.documents WHERE id=(SELECT id FROM doc643)),(SELECT id FROM f643),
 'le document officiel reference la facture de ce voyage');
SELECT pg_temp.se_connecter('00000000-0000-4000-b643-000000000003');
SELECT is(public.signer_document((SELECT id FROM doc643),'signe','visa_interne')->>'statut','en_signature','visa comptable du document');
SELECT pg_temp.se_connecter('00000000-0000-4000-b643-000000000002');
SELECT is(public.signer_document((SELECT id FROM doc643),'signe','signature_manuscrite_papier',NULL,
 (SELECT id FROM public.documents_cachets WHERE libelle='Cachet physique - Direction generale' AND retire_le IS NULL))->>'statut',
 'attente_retour','signature direction du document');
-- Metadonnees PDF de test injectees explicitement. Aucun octet PDF, stockage, SMTP ou accuse simule.
RESET ROLE;
INSERT INTO public.pieces_jointes(id,objet_type,objet_id,module,chemin,nom,type_mime,taille,statut,depose_par,confirme_le)
 SELECT id,'document',id,'invoices','t643/original.pdf','original.pdf','application/pdf',1000,'deposee',auth.uid(),now() FROM doc643;
INSERT INTO public.documents_pdf(document_id,reference,version_document,piece_id,sha256,taille,statut_document,hash_final,produit_par)
 SELECT id,document_number,modele_version,id,repeat('a',64),1000,statut,hash_final,auth.uid() FROM public.documents WHERE id=(SELECT id FROM doc643);
SET LOCAL ROLE authenticated;
SELECT pg_temp.se_connecter('00000000-0000-4000-b643-000000000001');
CREATE TEMP TABLE transmission643 AS SELECT public.preparer_transmission_facture((SELECT id FROM doc643),'email','client@example.invalid') AS id;
SELECT is((SELECT statut FROM public.transmissions_facture WHERE id=(SELECT id FROM transmission643) AND facture_id=(SELECT id FROM f643)),
 'prepared','preparation liee au meme original sans envoi');
SELECT * FROM finish();
ROLLBACK;
