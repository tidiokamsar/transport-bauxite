-- Tests (D-206 proposee) : import d'une liste de noms de zones a valider
-- (code, type, libelle). Rien n'est cree au referentiel a l'import ; lignes
-- invalides rendues avec leur motif ; creation de la zone seulement avec sa
-- forme (enregistrer_zone_site) ; rejet motive ; droits, perimetre,
-- immuabilite, journal. Migration 20261217100000. Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(16);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO authenticated;

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d206-000000000021', 'import.d206@exemple.invalid'),
  ('00000000-0000-4000-d206-000000000022', 'lecteur.d206@exemple.invalid'),
  ('00000000-0000-4000-d206-000000000023', 'autre.d206@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d206-0000000000c1', 'Site test S1 D206 import', 'mine'),
  ('00000000-0000-4000-d206-0000000000c2', 'Site test S2 D206 import', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d206-000000000021', 'operations_manager', 'Import D206', 'active', '00000000-0000-4000-d206-0000000000c1'),
  ('00000000-0000-4000-d206-000000000022', 'operations_manager', 'Lecteur D206', 'active', '00000000-0000-4000-d206-0000000000c1'),
  ('00000000-0000-4000-d206-000000000023', 'operations_manager', 'Autre D206', 'active', '00000000-0000-4000-d206-0000000000c2')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-d206-000000000021', 'settings', 'ecriture'),
  ('00000000-0000-4000-d206-000000000022', 'settings', 'lecture'),
  ('00000000-0000-4000-d206-000000000022', 'trips', 'lecture'),
  ('00000000-0000-4000-d206-000000000023', 'settings', 'ecriture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

-- Compte borne au site du test : le referentiel reel d'autres sites n'est pas
-- visible a l'utilisateur du test (RLS) et ne doit pas fausser la comparaison.
CREATE TEMP TABLE avant AS SELECT (SELECT count(*) FROM public.infrastructures_site WHERE site_id = '00000000-0000-4000-d206-0000000000c1') AS zones;
GRANT SELECT ON avant TO authenticated;

SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.zones_a_valider'::regclass)
          AND (SELECT count(*) FROM information_schema.role_table_grants WHERE grantee IN ('anon', 'authenticated')
                AND privilege_type IN ('INSERT', 'UPDATE', 'DELETE') AND table_name IN ('zones_a_valider', 'propositions_distance_piste')) = 0,
  'RLS active, aucune ecriture directe');

SET LOCAL ROLE authenticated;
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000022');
SELECT throws_ok($$SELECT public.importer_zones_a_valider('00000000-0000-4000-d206-0000000000c1',
  '[{"code": "ZX", "type": "zone_attente", "libelle": "X"}]'::jsonb, 'Liste test')$$, '42501', NULL, 'import refuse au lecteur');
SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000023');
SELECT throws_ok($$SELECT public.importer_zones_a_valider('00000000-0000-4000-d206-0000000000c1',
  '[{"code": "ZX", "type": "zone_attente", "libelle": "X"}]'::jsonb, 'Liste test')$$, '42501', 'Site hors de votre perimetre', 'import refuse hors perimetre');

SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000021');
SELECT throws_ok($$SELECT public.importer_zones_a_valider('00000000-0000-4000-d206-0000000000c1',
  '[{"code": "ZX", "type": "zone_attente", "libelle": "X"}]'::jsonb, '')$$, '22023', NULL, 'source de la liste obligatoire');
SELECT is((SELECT r - 'lot' FROM (SELECT public.importer_zones_a_valider('00000000-0000-4000-d206-0000000000c1', '[
    {"code": "CH-D206", "type": "point_chargement", "libelle": "Chargement test"},
    {"code": "ST-D206", "type": "depot_reception", "libelle": "Stock test"},
    {"code": "XX-D206", "type": "inconnu", "libelle": "Type faux"},
    {"code": "CH-D206", "type": "point_chargement", "libelle": "Doublon"},
    {"code": "", "type": "atelier", "libelle": "Sans code"}
  ]'::jsonb, 'Liste test D206') r) s),
  '{"importees": 2, "ignorees": [{"rang": 3, "code": "XX-D206", "motif": "type inconnu"}, {"rang": 4, "code": "CH-D206", "motif": "code en double dans la liste"}, {"rang": 5, "code": "", "motif": "code invalide (lettres, chiffres, point, tiret, 40 au plus)"}]}'::jsonb,
  'import : lignes valides retenues, autres rendues avec leur motif');
SELECT is((SELECT count(*) FROM public.infrastructures_site WHERE site_id = '00000000-0000-4000-d206-0000000000c1'), (SELECT zones FROM avant), 'rien n''est cree au referentiel a l''import');
SELECT is((SELECT array_agg(statut ORDER BY code) FROM public.zones_a_valider WHERE source = 'Liste test D206'), ARRAY['a_valider', 'a_valider'],
  'lignes importees a valider');
SELECT is((SELECT (public.importer_zones_a_valider('00000000-0000-4000-d206-0000000000c1',
  '[{"code": "ch-d206", "type": "point_chargement", "libelle": "Encore"}]'::jsonb, 'Liste test D206 bis') -> 'ignorees' -> 0 ->> 'motif')),
  'code indisponible', 'un code deja a valider n''est pas importe deux fois (refus neutre)');

-- Creation depuis la ligne importee : forme obligatoire.
SELECT throws_ok($$SELECT public.creer_zone_depuis_import((SELECT id FROM public.zones_a_valider WHERE code = 'CH-D206'), NULL)$$,
  '22023', NULL, 'creation sans forme refusee');
SELECT lives_ok($$SELECT public.creer_zone_depuis_import((SELECT id FROM public.zones_a_valider WHERE code = 'CH-D206'),
  '{"type": "Polygon", "coordinates": [[[-12.0, 10.0], [-11.999, 10.0], [-11.999, 10.001], [-12.0, 10.0]]]}'::jsonb)$$,
  'zone creee avec sa forme dessinee');
SELECT ok((SELECT a.statut = 'creee' AND z.code = 'CH-D206' AND z.type = 'point_chargement' AND z.site_id = a.site_id
                  AND a.traite_par = '00000000-0000-4000-d206-000000000021'
             FROM public.zones_a_valider a JOIN public.infrastructures_site z ON z.id = a.zone_id WHERE a.code = 'CH-D206'),
  'zone au referentiel avec code, type et site importes, ligne marquee creee');
SELECT ok((SELECT count(*) = 1 FROM public.infrastructures_site_versions v JOIN public.infrastructures_site z ON z.id = v.infrastructure_id
            WHERE z.code = 'CH-D206' AND v.action = 'creation' AND v.motif LIKE 'Creee depuis la liste importee%'),
  'historique du referentiel (D-158) : creation motivee par l''import');
SELECT throws_ok($$SELECT public.rejeter_zone_importee((SELECT id FROM public.zones_a_valider WHERE code = 'ST-D206'), '')$$,
  '22023', NULL, 'rejet sans motif refuse');
SELECT lives_ok($$SELECT public.rejeter_zone_importee((SELECT id FROM public.zones_a_valider WHERE code = 'ST-D206'), 'Nom en double sur le plan')$$,
  'rejet motive');

SELECT pg_temp.se_connecter('00000000-0000-4000-d206-000000000023');
SELECT is((SELECT count(*)::int FROM public.zones_a_valider WHERE source LIKE 'Liste test D206%'), 0, 'autre site : lignes masquees');
RESET ROLE;
SELECT is((SELECT array_agg(action ORDER BY id) FROM public.journal_cartographie WHERE objet_type IN ('import_zones', 'zone_importee')
            AND site_id = '00000000-0000-4000-d206-0000000000c1'), ARRAY['import', 'import', 'creation_zone', 'rejet'],
  'journal : imports, creation et rejet');

SELECT * FROM finish();
ROLLBACK;
