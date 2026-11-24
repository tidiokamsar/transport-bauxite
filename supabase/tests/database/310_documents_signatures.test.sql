-- Tests (D-255) : signature manuscrite a l'ecran et scan d'etape lies a
-- l'etape avec empreintes, fonctions autorisees des cachets, recherche
-- documentaire bornee par les droits et par D-225. Tout est annule en fin
-- de transaction.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END,
           true);
$$;

SELECT plan(34);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-8f31-000000000001', 'parc.d255@exemple.invalid'),
  ('00000000-0000-4000-8f31-000000000002', 'maintenance.d255@exemple.invalid'),
  ('00000000-0000-4000-8f31-000000000003', 'admin.d255@exemple.invalid'),
  ('00000000-0000-4000-8f31-000000000004', 'comptable.site.d255@exemple.invalid'),
  ('00000000-0000-4000-8f31-000000000005', 'comptable.global.d255@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-8f31-000000000001', 'fleet_manager', 'Parc D255', 'active', NULL),
  ('00000000-0000-4000-8f31-000000000002', 'maintenance_chief', 'Maintenance D255', 'active', NULL),
  ('00000000-0000-4000-8f31-000000000003', 'admin', 'Admin D255', 'active', NULL),
  ('00000000-0000-4000-8f31-000000000004', 'accountant', 'Comptable Site D255', 'active', NULL),
  ('00000000-0000-4000-8f31-000000000005', 'accountant', 'Comptable Global D255', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-8f31-0000000000a1', 'Mine D255', 'mine');
UPDATE public.profiles SET site_id = '00000000-0000-4000-8f31-0000000000a1'
 WHERE id = '00000000-0000-4000-8f31-000000000004';
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-8f31-0000000000b1', 'TEST-D255-1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-8f31-0000000000a1');

-- Deux documents FIMM (visa du chef de maintenance), emis par le parc.
SELECT pg_temp.se_connecter('00000000-0000-4000-8f31-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE f1 AS SELECT public.creer_fiche_metier(p_type := 'immobilisation', p_date := current_date,
  p_site_id := '00000000-0000-4000-8f31-0000000000a1', p_vehicle_id := '00000000-0000-4000-8f31-0000000000b1',
  p_agent := 'Agent D255') AS id;
CREATE TEMP TABLE f2 AS SELECT public.creer_fiche_metier(p_type := 'immobilisation', p_date := current_date - 1,
  p_site_id := '00000000-0000-4000-8f31-0000000000a1', p_vehicle_id := '00000000-0000-4000-8f31-0000000000b1',
  p_agent := 'Agent D255') AS id;
CREATE TEMP TABLE d1 AS SELECT (public.generer_document('FIMM', (SELECT id FROM f1))->>'id')::uuid AS id;
CREATE TEMP TABLE d2 AS SELECT (public.generer_document('FIMM', (SELECT id FROM f2))->>'id')::uuid AS id;
RESET ROLE;
GRANT SELECT ON f1, f2, d1, d2 TO authenticated;

-- ---------------------------------------------------------------------
-- Signature manuscrite capturee a l'ecran
-- ---------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-8f31-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.preparer_preuve_etape((SELECT id FROM d1), 'signature_ecran', 'sig.png', 'image/png', 900, repeat('a', 64))$$,
  '42501', NULL, 'l''administrateur ne depose pas de signature pour une etape qu''il ne tient pas');
RESET ROLE;

SELECT pg_temp.se_connecter('00000000-0000-4000-8f31-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.preparer_preuve_etape((SELECT id FROM d1), 'signature_ecran', 'sig.jpg', 'image/jpeg', 900, repeat('a', 64))$$,
  '22023', NULL, 'signature a l''ecran : PNG seulement');
SELECT throws_ok($$SELECT public.preparer_preuve_etape((SELECT id FROM d1), 'signature_ecran', 'sig.png', 'image/png', 900, NULL)$$,
  '22023', NULL, 'empreinte SHA-256 obligatoire');
SELECT throws_ok($$SELECT public.preparer_preuve_etape((SELECT id FROM d1), 'cachet', 'sig.png', 'image/png', 900, repeat('a', 64))$$,
  '22023', NULL, 'nature inconnue refusee');
CREATE TEMP TABLE p1 AS SELECT public.preparer_preuve_etape((SELECT id FROM d1), 'signature_ecran', 'sig.png', 'image/png', 900, repeat('a', 64)) AS j;
SELECT matches((SELECT j->>'chemin' FROM p1), '^document/[0-9a-f-]{36}/signature-[0-9a-f-]{36}\.png$',
  'piece privee rangee sous le document, prefixe signature-');
SELECT is((SELECT (j->>'ordre') || '/' || (j->>'type_etape') FROM p1), '1/visa', 'piece liee a l''etape ouverte du titulaire');
SELECT throws_ok($$SELECT public.signer_etape_avec_piece((SELECT id FROM d1), (SELECT (j->>'id')::uuid FROM p1))$$,
  '22023', NULL, 'piece non confirmee : etape non tenue');
RESET ROLE;
GRANT SELECT ON p1 TO authenticated;
-- Confirmation simulee (pas de service de stockage dans le conteneur de test).
UPDATE public.pieces_jointes SET statut = 'deposee', confirme_le = now() WHERE id = (SELECT (j->>'id')::uuid FROM p1);

SELECT pg_temp.se_connecter('00000000-0000-4000-8f31-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.signer_etape_avec_piece((SELECT id FROM d1), (SELECT (j->>'id')::uuid FROM p1))$$,
  '22023', NULL, 'piece deposee par un autre compte refusee');
RESET ROLE;

SELECT pg_temp.se_connecter('00000000-0000-4000-8f31-000000000002');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE s1 AS SELECT public.signer_etape_avec_piece((SELECT id FROM d1), (SELECT (j->>'id')::uuid FROM p1)) AS j;
SELECT is((SELECT j->>'statut' FROM s1), 'signe', 'visa tenu par le compte authentifie : document signe sans retour papier');
SELECT is((SELECT j->'preuve_etape'->>'type_preuve' FROM s1), 'visa_interne',
  'le trace a l''ecran n''est jamais la preuve : visa interne');
SELECT is((SELECT nature || '/' || ordre || '/' || type_preuve FROM public.documents_preuves_etapes WHERE document_id = (SELECT id FROM d1)),
  'signature_ecran/1/visa_interne', 'trace de la preuve d''etape lisible par le signataire');
SELECT is((SELECT x.hash_contenu_document = d.hash_contenu AND x.sha256_piece = repeat('a', 64)
                  AND x.hash_signature = s.hash
             FROM public.documents_preuves_etapes x
             JOIN public.documents d ON d.id = x.document_id
             JOIN public.documents_signatures s ON s.id = x.signature_id
            WHERE x.document_id = (SELECT id FROM d1)), true,
  'empreintes : fichier, contenu du document signe, signature');
SELECT ok((SELECT mention FROM public.documents_preuves_etapes WHERE document_id = (SELECT id FROM d1))
  LIKE '%sans valeur de signature electronique qualifiee%', 'mention : sans valeur de signature electronique qualifiee');
SELECT is((SELECT count(*)::int FROM public.documents_journal WHERE document_id = (SELECT id FROM d1) AND action = 'preuve_etape'), 1,
  'preuve d''etape journalisee');
RESET ROLE;

SELECT throws_ok($$UPDATE public.documents_preuves_etapes SET mention = 'x' WHERE document_id = (SELECT id FROM d1)$$,
  NULL, NULL, 'preuve d''etape immuable (modification)');
SELECT throws_ok($$DELETE FROM public.documents_preuves_etapes WHERE document_id = (SELECT id FROM d1)$$,
  NULL, NULL, 'preuve d''etape immuable (suppression)');

-- ---------------------------------------------------------------------
-- Scan d'un papier signe pour une etape
-- ---------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-8f31-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.preparer_preuve_etape((SELECT id FROM d2), 'scan_papier', 'scan.docx', 'application/msword', 900, repeat('b', 64))$$,
  '22023', NULL, 'scan : PDF ou image seulement');
CREATE TEMP TABLE p2 AS SELECT public.preparer_preuve_etape((SELECT id FROM d2), 'scan_papier', 'scan.pdf', 'application/pdf', 2000, repeat('b', 64)) AS j;
SELECT matches((SELECT j->>'chemin' FROM p2), '/scan-etape-[0-9a-f-]{36}\.pdf$', 'scan range avec le prefixe scan-etape-');
RESET ROLE;
GRANT SELECT ON p2 TO authenticated;
UPDATE public.pieces_jointes SET statut = 'deposee', confirme_le = now() WHERE id = (SELECT (j->>'id')::uuid FROM p2);
SELECT pg_temp.se_connecter('00000000-0000-4000-8f31-000000000002');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE s2 AS SELECT public.signer_etape_avec_piece((SELECT id FROM d2), (SELECT (j->>'id')::uuid FROM p2)) AS j;
SELECT is((SELECT j->>'statut' FROM s2), 'attente_retour', 'scan papier : etape close, retour du papier attendu');
SELECT is((SELECT type_preuve || '/' || (preuve_piece = (SELECT (j->>'id')::uuid FROM p2))::text
             FROM public.documents_signatures WHERE document_id = (SELECT id FROM d2) AND action = 'signe'),
  'signature_manuscrite_papier/true', 'signature de l''etape portant la piece scannee');
RESET ROLE;

-- ---------------------------------------------------------------------
-- Cachets : fonctions autorisees
-- ---------------------------------------------------------------------
INSERT INTO public.documents_cachets (id, libelle, responsable, types_documents, type_cachet)
VALUES ('00000000-0000-4000-8f31-0000000000c1', 'Cachet test D255', '00000000-0000-4000-8f31-000000000002', ARRAY['FIMM'], 'physique');

SELECT pg_temp.se_connecter('00000000-0000-4000-8f31-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_roles_cachet('00000000-0000-4000-8f31-0000000000c1', ARRAY['director'], 'Essai non admin')$$,
  '42501', NULL, 'fonctions d''un cachet : administrateur seulement');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f31-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_roles_cachet('00000000-0000-4000-8f31-0000000000c1', ARRAY['pape'], 'Fonction inconnue')$$,
  '22023', NULL, 'fonction inconnue refusee');
SELECT is((public.definir_roles_cachet('00000000-0000-4000-8f31-0000000000c1', ARRAY['director'], 'Reserve a la direction'))->'roles_autorises',
  '["director"]'::jsonb, 'fonctions autorisees enregistrees');
SELECT is((SELECT count(*)::int FROM public.documents_cachets_journal
            WHERE cachet_id = '00000000-0000-4000-8f31-0000000000c1' AND action = 'modification'), 1,
  'changement journalise');
RESET ROLE;
SELECT throws_ok($$INSERT INTO public.documents_cachets_utilisation(cachet_id, document_id, utilise_par)
                   VALUES ('00000000-0000-4000-8f31-0000000000c1', (SELECT id FROM d1), '00000000-0000-4000-8f31-000000000002')$$,
  '42501', NULL, 'apposition refusee a une fonction non autorisee, meme pour le responsable');
UPDATE public.documents_cachets SET roles_autorises = ARRAY['maintenance_chief'] WHERE id = '00000000-0000-4000-8f31-0000000000c1';
SELECT lives_ok($$INSERT INTO public.documents_cachets_utilisation(cachet_id, document_id, utilise_par)
                  VALUES ('00000000-0000-4000-8f31-0000000000c1', (SELECT id FROM d1), '00000000-0000-4000-8f31-000000000002')$$,
  'apposition admise pour une fonction autorisee');

-- ---------------------------------------------------------------------
-- Recherche documentaire et perimetre D-225
-- ---------------------------------------------------------------------
-- Document financier sans site : reserve aux profils globaux (D-225).
INSERT INTO public.documents (id, document_number, document_type, title, modele_code, modele_version, famille, module, site_id, statut)
SELECT '00000000-0000-4000-8f31-0000000000e1', 'FACT-CBG-TEST-D255', 'FACT-CBG', 'Facture test D255', 'FACT-CBG',
       max(version), 'officiel', 'invoices', NULL, 'genere'
  FROM public.documents_modeles WHERE code = 'FACT-CBG';

SELECT pg_temp.se_connecter('00000000-0000-4000-8f31-000000000002');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.rechercher_documents(p_texte := (SELECT document_number FROM public.documents WHERE id = (SELECT id FROM d1)))), 1,
  'recherche par numero');
SELECT is((SELECT count(*)::int FROM public.rechercher_documents(p_signataire := 'Maintenance D255', p_modele := 'FIMM')), 2,
  'recherche par signataire et type');
SELECT is((SELECT count(*)::int FROM public.rechercher_documents(p_statut := 'attente_retour', p_signataire := 'Maintenance D255')), 1,
  'recherche par etat');
RESET ROLE;

SELECT pg_temp.se_connecter('00000000-0000-4000-8f31-000000000004');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.rechercher_documents(p_texte := 'FACT-CBG-TEST-D255')), 0,
  'D-225 : document financier sans site invisible a un compte de site');
SELECT throws_ok($$SELECT public.preparer_preuve_etape('00000000-0000-4000-8f31-0000000000e1', 'scan_papier', 'x.pdf', 'application/pdf', 10, repeat('c', 64))$$,
  'P0002', NULL, 'D-225 : aucun depot sur un document hors perimetre (meme message qu''inconnu)');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f31-000000000005');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.rechercher_documents(p_texte := 'FACT-CBG-TEST-D255')), 1,
  'D-225 : visible d''un compte global du module');
RESET ROLE;

-- ---------------------------------------------------------------------
-- Droits
-- ---------------------------------------------------------------------
SELECT is((SELECT bool_or(has_function_privilege('anon', p.oid, 'EXECUTE')) FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace
              AND p.proname IN ('preparer_preuve_etape', 'signer_etape_avec_piece', 'definir_roles_cachet', 'rechercher_documents')),
  false, 'aucune fonction nouvelle executable par anon');
SELECT is((SELECT has_table_privilege('authenticated', 'public.documents_preuves_etapes', 'INSERT')
               OR has_table_privilege('authenticated', 'public.documents_preuves_etapes', 'UPDATE')), false,
  'preuves d''etape : lecture seule pour les comptes');

SELECT * FROM finish();
ROLLBACK;
