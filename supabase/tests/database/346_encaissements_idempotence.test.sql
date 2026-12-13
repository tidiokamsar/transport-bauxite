BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(9);

INSERT INTO auth.users (id, email) VALUES
 ('00000000-0000-4000-b646-000000000001','finance.t646@exemple.invalid'),
 ('00000000-0000-4000-b646-000000000002','direction.t646@exemple.invalid'),
 ('00000000-0000-4000-b646-000000000003','lecture.t646@exemple.invalid');
INSERT INTO public.profiles (id,role,full_name,status) VALUES
 ('00000000-0000-4000-b646-000000000001','accountant','Finance T646','active'),
 ('00000000-0000-4000-b646-000000000002','director','Direction T646','active'),
 ('00000000-0000-4000-b646-000000000003','accountant','Lecture T646','active')
ON CONFLICT (id) DO UPDATE SET role = excluded.role, status = excluded.status, site_id = NULL;
INSERT INTO public.droits_utilisateur (utilisateur,module,niveau) VALUES
 ('00000000-0000-4000-b646-000000000001','invoices','ecriture'),
 ('00000000-0000-4000-b646-000000000003','invoices','lecture')
ON CONFLICT (utilisateur,module) DO UPDATE SET niveau = excluded.niveau;
INSERT INTO public.contrats (id,reference,intitule,nature,contrepartie,devise,date_debut,statut) VALUES
 ('00000000-0000-4000-b646-0000000000c1','TEST-T646-CBG','Transport T646','client','CBG','USD','2001-01-01','actif');
INSERT INTO public.factures (id,numero,type,contrat_id,objet,devise,taux_taxe_pct,montant_ht,montant_taxe,montant_ttc,
 statut,date_emission,date_echeance,periode_debut,periode_fin)
VALUES ('00000000-0000-4000-b646-0000000000f1','TEST-T646-F1','facture','00000000-0000-4000-b646-0000000000c1','Transport','USD',0,200,0,200,
 'emise',current_date-40,current_date-10,current_date-70,current_date-41);

CREATE FUNCTION pg_temp.facture() RETURNS uuid LANGUAGE sql IMMUTABLE
AS $$ SELECT '00000000-0000-4000-b646-0000000000f1'::uuid $$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-b646-000000000003',true);
SET LOCAL ROLE authenticated;
CREATE FUNCTION pg_temp.encaisser(m numeric DEFAULT 200, ref text DEFAULT 'BANQUE')
RETURNS uuid LANGUAGE sql AS $$
 SELECT public.enregistrer_encaissement_idempotent(
   '00000000-0000-4000-b646-0000000000e1', pg_temp.facture(), current_date, m, 'virement', ref)
$$;
SELECT ok(NOT has_function_privilege('anon',
 'public.enregistrer_encaissement_idempotent(uuid,uuid,date,numeric,text,text,text)','EXECUTE'),
 'anonyme exclu');
SELECT throws_ok('SELECT pg_temp.encaisser()', '42501', NULL, 'lecture seule refusee');
SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-b646-000000000001',true);
SELECT throws_ok($$SELECT public.enregistrer_encaissement_idempotent(NULL,pg_temp.facture(),
 current_date,200,'virement')$$, '22023', NULL, 'cle obligatoire');
SELECT throws_ok('SELECT pg_temp.encaisser(201)', '22023', NULL, 'depassement refuse');
CREATE TEMP TABLE recu AS SELECT pg_temp.encaisser(200, ' BANQUE ') AS id;
SELECT is(pg_temp.encaisser(), (SELECT id FROM recu), 'rejeu normalise apres solde');
SELECT throws_ok('SELECT pg_temp.encaisser(100)', '23505', NULL, 'montant divergent');
SELECT throws_ok($$SELECT pg_temp.encaisser(200, 'AUTRE')$$, '23505', NULL, 'reference divergente');
SELECT is((SELECT count(*) FROM public.encaissements WHERE facture_id=pg_temp.facture()),
 1::bigint, 'un seul encaissement');
RESET ROLE;
UPDATE public.droits_utilisateur SET niveau='lecture'
 WHERE utilisateur='00000000-0000-4000-b646-000000000001' AND module='invoices';
SET LOCAL ROLE authenticated;
SELECT throws_ok('SELECT pg_temp.encaisser()', '42501', NULL, 'droit retire avant rejeu');
SELECT * FROM finish();
ROLLBACK;
