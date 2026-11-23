-- Test T3-09 / T3-10 (KD-07) : delais des fiches (cles de reglage, aucune
-- valeur par defaut) et des etapes de document ; depassement = un dossier de
-- priorite moyenne au centre de controle, une seule fois ; sans delai, aucun
-- dossier. Jeu isole (annee 2001). Tout est annule.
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

SELECT plan(16);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b113-000000000001', 'admin.t113@exemple.invalid'),
  ('00000000-0000-4000-b113-000000000002', 'exploitation.t113@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b113-000000000001', 'admin', 'Admin T113', 'active'),
  ('00000000-0000-4000-b113-000000000002', 'operations_manager', 'Exploitation T113', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-b113-0000000000a1', 'Mine T113', 'mine');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type) VALUES
  ('00000000-0000-4000-b113-0000000000b1', 'TEST-T113-1', 'Test', 60, 'tipper');
-- Fiche 201 imprimee il y a 5 h ; fiche 202 imprimee il y a 1 h.
INSERT INTO public.fiches_terrain (id, numero, type, date_fiche, site_id, vehicle_id, etat, imprime_le) VALUES
  ('00000000-0000-4000-b113-000000000201', 'FR-T113-1', 'rotations', '2001-07-02', '00000000-0000-4000-b113-0000000000a1',
   '00000000-0000-4000-b113-0000000000b1', 'imprimee', now() - interval '5 hours'),
  ('00000000-0000-4000-b113-000000000202', 'FR-T113-2', 'rotations', '2001-07-03', '00000000-0000-4000-b113-0000000000a1',
   '00000000-0000-4000-b113-0000000000b1', 'imprimee', now() - interval '1 hour');
-- Document en signature depuis 10 h : etape 1 avec un delai de 4 h, document
-- 602 sans delai.
INSERT INTO public.documents (id, document_number, document_type, title, module, statut, famille, site_id, genere_le) VALUES
  ('00000000-0000-4000-b113-000000000601', 'DOC-T113-1', 'officiel', 'Document T113', 'invoices', 'en_signature', 'officiel',
   '00000000-0000-4000-b113-0000000000a1', now() - interval '10 hours'),
  ('00000000-0000-4000-b113-000000000602', 'DOC-T113-2', 'officiel', 'Document T113 sans delai', 'invoices', 'en_signature', 'officiel',
   '00000000-0000-4000-b113-0000000000a1', now() - interval '10 hours');
INSERT INTO public.documents_etapes (document_id, ordre, groupe, role_requis, module_requis, libelle, type_etape, delai_heures) VALUES
  ('00000000-0000-4000-b113-000000000601', 1, 1, 'accountant', 'invoices', 'Visa du comptable', 'visa', 4),
  ('00000000-0000-4000-b113-000000000602', 1, 1, 'accountant', 'invoices', 'Visa du comptable', 'visa', NULL);

CREATE FUNCTION pg_temp.evenements(p_objet text) RETURNS integer LANGUAGE sql AS $$
  SELECT count(*)::int FROM public.evenements_operationnels
   WHERE source_table IN ('fiches_terrain', 'documents_etapes') AND source_id LIKE '00000000-0000-4000-b113-' || p_objet || '%';
$$;

-- Sans valeur saisie : aucun delai, aucun evenement.
SELECT lives_ok($$ SELECT public.verifier_delais_fiches_documents(now()) $$, 'verification sans parametre');
SELECT is(pg_temp.evenements('000000000201'), 0, 'sans delai parametre : aucun dossier pour la fiche');
SELECT is((SELECT delai_heures FROM public.v_delais_fiches WHERE code = 'FR' AND etape = 'saisie'), NULL::integer,
  'aucune valeur par defaut');

SET LOCAL ROLE authenticated;
SELECT pg_temp.se_connecter('00000000-0000-4000-b113-000000000002');
SELECT throws_ok($$ SELECT public.definir_delai_fiche('FR', 'saisie', 2, 'Delai de saisie') $$, '42501', NULL,
  'parametrage reserve a l''administrateur');
SELECT pg_temp.se_connecter('00000000-0000-4000-b113-000000000001');
SELECT throws_ok($$ SELECT public.definir_delai_fiche('FR', 'saisie', 0, 'Delai de saisie') $$, '22023', NULL, 'delai nul refuse');
SELECT throws_ok($$ SELECT public.definir_delai_fiche('FZZ', 'saisie', 2, 'Delai de saisie') $$, '22023', NULL, 'famille inconnue refusee');
SELECT throws_ok($$ SELECT public.definir_delai_fiche('FR', 'saisie', 2, NULL) $$, '22023', NULL, 'motif obligatoire');
SELECT lives_ok($$ SELECT public.definir_delai_fiche('FR', 'saisie', 2, 'Delai de saisie de la FR') $$, 'delai de saisie FR : 2 h');
SELECT is((SELECT apres FROM public.journal_delais_fiches WHERE cle = 'delai_fiche_fr_saisie_h' ORDER BY id DESC LIMIT 1), 2,
  'modification journalisee');
RESET ROLE;  -- controle du declencheur hors API (T2-15 : plus d'ecriture directe)
SELECT throws_ok($$ UPDATE public.settings SET value = '{"value": "abc"}'::jsonb WHERE key = 'delai_fiche_fr_saisie_h' $$,
  '22023', NULL, 'valeur non entiere refusee par le reglage');
RESET ROLE;

CREATE TEMP TABLE r113 AS SELECT public.verifier_delais_controle(now()) AS r;
-- Le delai du document (fige sur l'etape) est detecte des le premier passage ;
-- celui de la fiche apres le parametrage, par la tache periodique.
SELECT is((SELECT (r ->> 'delais_fiches')::int FROM r113), 1, 'tache periodique : delai de fiche detecte');
SELECT is(pg_temp.evenements('000000000201'), 1, 'fiche imprimee depuis 5 h, delai 2 h : un evenement');
SELECT is(pg_temp.evenements('000000000202'), 0, 'fiche imprimee depuis 1 h : aucun');
SELECT is((SELECT d.priorite FROM public.dossiers_controle d JOIN public.evenements_operationnels e ON e.id = d.evenement_id
            WHERE e.source_id = '00000000-0000-4000-b113-000000000201:saisie'), 'moyenne', 'dossier de priorite moyenne ouvert');
SELECT is(pg_temp.evenements('000000000601') + pg_temp.evenements('000000000602'), 1,
  'document : etape en depassement signalee, document sans delai ignore');
SELECT public.verifier_delais_controle(now());
SELECT is(pg_temp.evenements('000000000201') + pg_temp.evenements('000000000601'), 2, 'second passage : aucun doublon');

SELECT * FROM finish();
ROLLBACK;
