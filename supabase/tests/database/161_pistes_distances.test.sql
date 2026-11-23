-- Tests (D-206 proposee) : longueur d'une piste par PostGIS, proposition
-- comme distance de reference, validation par une autre personne sous droit
-- contrats, piste modifiee refusee, distance active existante, perimetre,
-- journal, aucune distance de voyage creee (jamais facture automatiquement,
-- D-043). Migration 20261217100000. Coordonnees synthetiques. Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(27);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO authenticated;

CREATE TEMP TABLE avant AS SELECT (SELECT count(*) FROM public.distances_voyage) AS distances_voyage;

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d206-000000000011', 'dessin.d206@exemple.invalid'),
  ('00000000-0000-4000-d206-000000000012', 'contrats.d206@exemple.invalid'),
  ('00000000-0000-4000-d206-000000000013', 'exploitation.d206@exemple.invalid'),
  ('00000000-0000-4000-d206-000000000014', 'site3.d206@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d206-0000000000b1', 'Site test S1 D206 pistes', 'mine'),
  ('00000000-0000-4000-d206-0000000000b2', 'Site test S2 D206 pistes', 'port'),
  ('00000000-0000-4000-d206-0000000000b3', 'Site test S3 D206 pistes', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d206-000000000011', 'operations_manager', 'Dessin D206', 'active', '00000000-0000-4000-d206-0000000000b1'),
  ('00000000-0000-4000-d206-000000000012', 'operations_manager', 'Contrats D206', 'active', '00000000-0000-4000-d206-0000000000b1'),
  ('00000000-0000-4000-d206-000000000013', 'operations_manager', 'Exploitation D206', 'active', '00000000-0000-4000-d206-0000000000b1'),
  ('00000000-0000-4000-d206-000000000014', 'operations_manager', 'Site 3 D206', 'active', '00000000-0000-4000-d206-0000000000b3')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-d206-000000000011', 'settings', 'ecriture'),
  ('00000000-0000-4000-d206-000000000011', 'contracts', 'ecriture'),
  ('00000000-0000-4000-d206-000000000012', 'contracts', 'ecriture'),
  ('00000000-0000-4000-d206-000000000012', 'settings', 'aucun'),
  ('00000000-0000-4000-d206-000000000013', 'settings', 'ecriture'),
  ('00000000-0000-4000-d206-000000000013', 'contracts', 'aucun'),
  ('00000000-0000-4000-d206-000000000014', 'trips', 'lecture'),
  ('00000000-0000-4000-d206-000000000014', 'contracts', 'lecture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

SET LOCAL ROLE authenticated;
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000011');
-- Piste dessinee (deux sommets), zone polygonale et piste a modifier.
SELECT lives_ok($$SELECT public.enregistrer_zone_site(NULL, '00000000-0000-4000-d206-0000000000b1', 'route', 'RT-D206', 'Piste test D206',
  '{"type": "LineString", "coordinates": [[-12.0, 10.0], [-12.0, 10.01], [-11.995, 10.015]]}'::jsonb)$$, 'piste dessinee ecrite par enregistrer_zone_site');
SELECT lives_ok($$SELECT public.enregistrer_zone_site(NULL, '00000000-0000-4000-d206-0000000000b1', 'route', 'RT2-D206', 'Piste modifiee D206',
  '{"type": "LineString", "coordinates": [[-12.1, 10.0], [-12.1, 10.02]]}'::jsonb)$$, 'deuxieme piste');
SELECT lives_ok($$SELECT public.enregistrer_zone_site(NULL, '00000000-0000-4000-d206-0000000000b1', 'depot_reception', 'DR-D206', 'Stock test D206',
  '{"type": "Polygon", "coordinates": [[[-12.0, 10.0], [-11.999, 10.0], [-11.999, 10.001], [-12.0, 10.0]]]}'::jsonb)$$, 'zone de dechargement polygonale');

-- 1. Longueur PostGIS ---------------------------------------------------------------
SELECT ok((SELECT public.longueur_piste_m(id) = round(extensions.st_length(extensions.geography(geom))::numeric, 1)
                  AND public.longueur_piste_m(id) BETWEEN 1800 AND 1900
             FROM public.infrastructures_site WHERE code = 'RT-D206'),
  'longueur de piste : st_length sur geography (ellipsoide), en metres');
SELECT ok((SELECT abs(public.longueur_piste_m(z.id) - v.longueur_m) <= 1 FROM public.infrastructures_site z JOIN public.v_zones_site v ON v.id = z.id
            WHERE z.code = 'RT-D206'), 'longueur coherente avec v_zones_site');
SELECT is((SELECT public.longueur_piste_m(id) FROM public.infrastructures_site WHERE code = 'DR-D206'), NULL,
  'une zone polygonale n''a pas de longueur de piste');

-- 2. Proposition -------------------------------------------------------------------
SELECT throws_ok($$SELECT public.proposer_distance_piste((SELECT id FROM public.infrastructures_site WHERE code = 'DR-D206'),
  '00000000-0000-4000-d206-0000000000b1', '00000000-0000-4000-d206-0000000000b2')$$, '22023', NULL, 'un polygone ne se propose pas comme distance');
SELECT throws_ok($$SELECT public.proposer_distance_piste((SELECT id FROM public.infrastructures_site WHERE code = 'RT-D206'),
  '00000000-0000-4000-d206-0000000000b1', '00000000-0000-4000-d206-0000000000b1')$$, '22023', NULL, 'depart et arrivee distincts');
SELECT lives_ok($$SELECT public.proposer_distance_piste((SELECT id FROM public.infrastructures_site WHERE code = 'RT-D206'),
  '00000000-0000-4000-d206-0000000000b1', '00000000-0000-4000-d206-0000000000b2', 'Trace releve sur le plan')$$, 'proposition de la piste S1 -> S2');
SELECT ok((SELECT p.distance_km = round(p.longueur_m / 1000, 3) AND p.longueur_m = public.longueur_piste_m(p.zone_id) AND p.statut = 'proposee'
             FROM public.propositions_distance_piste p JOIN public.infrastructures_site z ON z.id = p.zone_id WHERE z.code = 'RT-D206'),
  'longueur et kilometres calcules par le serveur, jamais saisis');

-- 3. Validation : separation et droit contrats -------------------------------------
SELECT throws_ok($$SELECT public.valider_proposition_distance((SELECT p.id FROM public.propositions_distance_piste p
  JOIN public.infrastructures_site z ON z.id = p.zone_id WHERE z.code = 'RT-D206'))$$, '42501', NULL, 'l''auteur ne valide pas sa proposition');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000013');
SELECT throws_ok($$SELECT public.valider_proposition_distance((SELECT p.id FROM public.propositions_distance_piste p
  JOIN public.infrastructures_site z ON z.id = p.zone_id WHERE z.code = 'RT-D206'))$$, '42501', 'Ecriture reservee au module contrats',
  'validation refusee sans droit contrats');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000012');
SELECT lives_ok($$SELECT public.valider_proposition_distance((SELECT p.id FROM public.propositions_distance_piste p
  JOIN public.infrastructures_site z ON z.id = p.zone_id WHERE z.code = 'RT-D206'), 'Controle sur le terrain')$$, 'validation par une autre personne, droit contrats');
SELECT ok((SELECT r.actif AND r.distance_km = p.distance_km AND r.source LIKE 'Longueur PostGIS de la piste RT-D206%' AND r.cree_par = '00000000-0000-4000-d206-000000000012'
             FROM public.propositions_distance_piste p JOIN public.distances_reference r ON r.id = p.distance_reference_id
            WHERE p.statut = 'validee'), 'distance de reference creee avec sa source, par le valideur');

-- 4. Refus : auteur du trace, distance deja active, piste modifiee ---------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000011');
SELECT lives_ok($$SELECT public.enregistrer_zone_site(NULL, '00000000-0000-4000-d206-0000000000b1', 'route', 'RT3-D206', 'Piste tracee par A',
  '{"type": "LineString", "coordinates": [[-12.2, 10.0], [-12.2, 10.01]]}'::jsonb)$$, 'piste tracee par A');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000013');
SELECT lives_ok($$SELECT public.proposer_distance_piste((SELECT id FROM public.infrastructures_site WHERE code = 'RT3-D206'),
  '00000000-0000-4000-d206-0000000000b1', '00000000-0000-4000-d206-0000000000b2')$$, 'proposee par B');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000011');
SELECT throws_ok($$SELECT public.valider_proposition_distance((SELECT p.id FROM public.propositions_distance_piste p
  JOIN public.infrastructures_site z ON z.id = p.zone_id WHERE z.code = 'RT3-D206'))$$, '42501',
  'Separation des taches : la distance est validee par une autre personne que l''auteur du trace de la piste',
  'A trace, B propose, A valide : refus');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000012');
SELECT throws_ok($$SELECT public.valider_proposition_distance((SELECT p.id FROM public.propositions_distance_piste p
  JOIN public.infrastructures_site z ON z.id = p.zone_id WHERE z.code = 'RT3-D206'))$$, '23505', NULL,
  'distance de reference deja active sur le trajet : refus');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000011');
SELECT lives_ok($$SELECT public.proposer_distance_piste((SELECT id FROM public.infrastructures_site WHERE code = 'RT2-D206'),
  '00000000-0000-4000-d206-0000000000b1', '00000000-0000-4000-d206-0000000000b2')$$, 'autre piste pour le meme trajet');
SELECT lives_ok($$SELECT public.proposer_distance_piste((SELECT id FROM public.infrastructures_site WHERE code = 'RT2-D206'),
  '00000000-0000-4000-d206-0000000000b1', '00000000-0000-4000-d206-0000000000b3')$$, 'piste proposee pour S1 -> S3');
SELECT lives_ok($$SELECT public.enregistrer_zone_site((SELECT id FROM public.infrastructures_site WHERE code = 'RT2-D206'),
  '00000000-0000-4000-d206-0000000000b1', NULL, NULL, 'Piste modifiee D206',
  '{"type": "LineString", "coordinates": [[-12.1, 10.0], [-12.1, 10.03]]}'::jsonb, '{}'::jsonb, 'Deviation')$$, 'piste modifiee apres la proposition');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000012');
SELECT throws_ok($$SELECT public.valider_proposition_distance((SELECT id FROM public.propositions_distance_piste
  WHERE site_arrivee_id = '00000000-0000-4000-d206-0000000000b2' AND statut = 'proposee'
    AND zone_id = (SELECT id FROM public.infrastructures_site WHERE code = 'RT2-D206')))$$, '22023', NULL,
  'piste modifiee depuis la proposition : validation refusee');
SELECT lives_ok($$SELECT public.rejeter_proposition_distance((SELECT id FROM public.propositions_distance_piste
  WHERE site_arrivee_id = '00000000-0000-4000-d206-0000000000b3'), 'Piste deviee')$$, 'rejet motive');

-- 5. Perimetre et journal ----------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000014');
SELECT is((SELECT array_agg(site_arrivee_nom ORDER BY site_arrivee_nom) FROM public.v_propositions_distance_piste
            WHERE site_depart_id = '00000000-0000-4000-d206-0000000000b1'), ARRAY['Site test S3 D206 pistes'],
  'site S3 : seules les propositions touchant son site sont visibles');
SELECT is((SELECT array_agg(action ORDER BY id) FROM public.journal_cartographie WHERE objet_type = 'proposition_distance'),
  ARRAY['proposition', 'rejet'], 'journal : site d''arrivee S3 voit la proposition S1 -> S3 et son rejet');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000012');
SELECT is((SELECT count(*)::int FROM public.journal_cartographie WHERE objet_type = 'proposition_distance'), 6,
  'journal : 4 propositions, 1 validation, 1 rejet');
RESET ROLE;
SELECT is((SELECT count(*) FROM public.distances_voyage), (SELECT distances_voyage FROM avant),
  'aucune distance de voyage creee : rien n''est facture automatiquement (D-043)');

SELECT * FROM finish();
ROLLBACK;
