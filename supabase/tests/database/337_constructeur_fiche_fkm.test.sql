BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(21);

INSERT INTO auth.users (id,email) VALUES ('00000000-0000-4000-8337-000000000001','admin.fkm@exemple.invalid');
INSERT INTO public.profiles (id,role,full_name,status) VALUES ('00000000-0000-4000-8337-000000000001','admin','Admin FKM','active')
ON CONFLICT (id) DO UPDATE SET role = excluded.role, status = excluded.status;
INSERT INTO public.sites (id,name,type) VALUES ('00000000-0000-4000-8337-000000000002','Mine FKM','mine'),
  ('00000000-0000-4000-8337-000000000003','Dépôt FKM','depot');
INSERT INTO public.vehicles (id,registration,brand_model,capacity_tonnes,vehicle_type,status,site_id)
  VALUES ('00000000-0000-4000-8337-000000000004','TEST-FKM','Test',40,'tipper','active','00000000-0000-4000-8337-000000000002');
INSERT INTO public.trips (id,reference,planned_date,vehicle_id,etat,departure_site_id,arrival_site_id)
  VALUES ('00000000-0000-4000-8337-000000000005','TEST-FKM-T1','2001-09-05','00000000-0000-4000-8337-000000000004','DELIVERED',
    '00000000-0000-4000-8337-000000000002','00000000-0000-4000-8337-000000000003');

CREATE FUNCTION pg_temp.fkm(p_cle uuid, p_valeur numeric DEFAULT 1000, p_moment text DEFAULT 'depart_charge')
RETURNS uuid LANGUAGE sql AS $$
  SELECT public.soumettre_fiche_fkm_voyage(1,p_cle,'00000000-0000-4000-8337-000000000004',
    '00000000-0000-4000-8337-000000000005',p_moment,p_valeur,'2001-09-05 06:00+00');
$$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-4000-8337-000000000001',true);
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT pg_temp.fkm('00000000-0000-4000-8337-000000000006')$$,'22023',NULL,'publication requise');
RESET ROLE;
INSERT INTO public.definitions_fiches (code,version,nom,champs,auteur)
SELECT 'FKM-VOYAGE',1,'Relevé kilométrique',
  jsonb_agg(jsonb_build_object('id', c.id, 'type', c.type, 'obligatoire', true, 'options', c.options)),
  '00000000-0000-4000-8337-000000000001'
FROM (VALUES ('vehicle_id','texte',''),('trip_id','texte',''),
  ('moment','choix',E'depart_charge\narrivee_depot\nfin_rotation'),('valeur_km','kilometres',''),('quand','dateHeure','')) AS c(id,type,options);
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT set_config('test.releve',pg_temp.fkm('00000000-0000-4000-8337-000000000006')::text,true)$$,'relevé créé');
SELECT is(pg_temp.fkm('00000000-0000-4000-8337-000000000006'),current_setting('test.releve')::uuid,'rejeu restitue le même relevé');
SELECT throws_ok($$SELECT pg_temp.fkm('00000000-0000-4000-8337-000000000006',1001)$$,'23505',NULL,'clé réutilisée avec contenu modifié');
SELECT throws_ok($$SELECT pg_temp.fkm('00000000-0000-4000-8337-000000000007')$$,'22023',NULL,'doublon voyage et moment');
SELECT throws_ok($$SELECT pg_temp.fkm('00000000-0000-4000-8337-000000000007',1000,'autre')$$,'22023',NULL,'moment libre exclu');
RESET ROLE;
UPDATE public.profiles SET site_id = '00000000-0000-4000-8337-000000000003'
WHERE id = '00000000-0000-4000-8337-000000000001';
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT pg_temp.fkm('00000000-0000-4000-8337-000000000006')$$,'42501',NULL,'rejeu refusé après perte du périmètre engin');
RESET ROLE;
UPDATE public.profiles SET site_id = NULL WHERE id = '00000000-0000-4000-8337-000000000001';
INSERT INTO public.droits_utilisateur (utilisateur,module,niveau)
VALUES ('00000000-0000-4000-8337-000000000001','trips','aucun')
ON CONFLICT (utilisateur,module) DO UPDATE SET niveau = excluded.niveau;
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT pg_temp.fkm('00000000-0000-4000-8337-000000000006')$$,'42501',NULL,'rejeu refusé après retrait du droit voyages');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.recus_fiche_fkm_voyage WHERE auteur = '00000000-0000-4000-8337-000000000001'),1::bigint,'un seul reçu');
SELECT is((SELECT count(*) FROM public.releves_compteur WHERE trip_id = '00000000-0000-4000-8337-000000000005'),1::bigint,'un seul effet métier');
DELETE FROM public.droits_utilisateur WHERE utilisateur = '00000000-0000-4000-8337-000000000001' AND module = 'trips';
INSERT INTO public.definitions_fiches (code,version,nom,champs,auteur)
SELECT code,2,nom,champs,auteur FROM public.definitions_fiches WHERE code = 'FKM-VOYAGE' AND version = 1;
INSERT INTO public.definitions_fiches (code,version,nom,champs,auteur)
SELECT code,3,nom,champs - 0,auteur FROM public.definitions_fiches WHERE code = 'FKM-VOYAGE' AND version = 1;
-- Ces définitions comportent cinq questions, mais modifient le contrat de saisie.
INSERT INTO public.definitions_fiches (code,version,nom,champs,auteur)
SELECT d.code, variantes.version, d.nom,
  (SELECT jsonb_agg(CASE WHEN champ->>'id' = variantes.id THEN champ || variantes.modification ELSE champ END)
   FROM jsonb_array_elements(d.champs) AS champ), d.auteur
FROM public.definitions_fiches d CROSS JOIN (VALUES
  (4, 'moment', '{"options":"autre"}'::jsonb),
  (5, 'valeur_km', '{"valeurDefaut":"1000"}'::jsonb),
  (6, 'quand', '{"afficherSi":{"source":"moment","valeur":"depart_charge"}}'::jsonb)
) AS variantes(version,id,modification)
WHERE d.code = 'FKM-VOYAGE' AND d.version = 1;
SET LOCAL ROLE authenticated;
SELECT is((SELECT array_agg(v ORDER BY v) FROM public.versions_fkm_compatibles() AS v), ARRAY[1,2],
  'seules les versions compatibles sont proposées');
SELECT throws_ok($$SELECT public.soumettre_fiche_fkm_voyage(3,'00000000-0000-4000-8337-000000000009',
  '00000000-0000-4000-8337-000000000004','00000000-0000-4000-8337-000000000005',
  'fin_rotation',1030,'2001-09-05 08:00+00')$$,'22023',NULL,'version publiée incompatible refusée');
SELECT throws_ok(format(
  'SELECT public.soumettre_fiche_fkm_voyage(%s,%L,%L,%L,%L,1030,%L)', variante.version,
  '00000000-0000-4000-8337-000000000009','00000000-0000-4000-8337-000000000004',
  '00000000-0000-4000-8337-000000000005','fin_rotation','2001-09-05 08:00+00'
), '22023', 'Définition FKM-VOYAGE publiée et compatible requise', variante.description)
FROM (VALUES (4, 'options du moment modifiées : soumission refusée'),
  (5, 'compteur prérempli : soumission refusée'),
  (6, 'horodatage conditionnel : soumission refusée')) AS variante(version, description);
SELECT ok(NOT has_table_privilege('authenticated','public.recus_fiche_fkm_voyage','SELECT'),
  'les reçus restent privés');
SELECT ok(NOT has_function_privilege('anon','public.soumettre_fiche_fkm_voyage(integer,uuid,uuid,uuid,text,numeric,timestamptz)','EXECUTE'),
  'la soumission exige un compte');
SELECT set_config('test.lot', jsonb_build_array(jsonb_build_object(
  'client_id','fkm-test-sync-v2','fonction','soumettre_fiche_fkm_voyage','capture_le',now(),
  'args',jsonb_build_object('p_version',2,'p_client_id','00000000-0000-4000-8337-000000000008',
    'p_vehicle_id','00000000-0000-4000-8337-000000000004','p_trip_id','00000000-0000-4000-8337-000000000005',
    'p_moment','arrivee_depot','p_valeur',1020,'p_quand','2001-09-05 07:00+00')))::text,true);
SELECT is(public.synchroniser_saisies_mobile(current_setting('test.lot')::jsonb)->0->>'accuse','accepte','version 2 acceptée via la file');
SELECT is(public.synchroniser_saisies_mobile(current_setting('test.lot')::jsonb)->0->>'accuse','deja_recu','lot rejoué avec le même accusé');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.recus_fiche_fkm_voyage WHERE version = 2),1::bigint,'un seul reçu version 2');
SELECT is((SELECT count(*) FROM public.v_releves_compteur WHERE trip_id = '00000000-0000-4000-8337-000000000005'
  AND moment = 'arrivee_depot'),1::bigint,'un seul relevé synchronisé dans la vue Web');
SELECT * FROM finish();
ROLLBACK;
