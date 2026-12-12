BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SELECT plan(10);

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
SELECT * FROM finish();
ROLLBACK;
