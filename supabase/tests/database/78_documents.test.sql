-- Tests (D-131) : moteur documentaire des fiches. Generation depuis les
-- donnees autorisees, reference unique, circuit ordonne, cachet obligatoire,
-- separation des taches, refus motive, archivage, reimpression identifiee,
-- immuabilite des traces. Tout est annule en fin de transaction.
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

SELECT plan(23);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-8f78-000000000001', 'exploit.doc@exemple.invalid'),
  ('00000000-0000-4000-8f78-000000000002', 'directeur.doc@exemple.invalid'),
  ('00000000-0000-4000-8f78-000000000003', 'admin.doc@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-8f78-000000000001', 'operations_manager', 'Exploitation Doc', 'active'),
  ('00000000-0000-4000-8f78-000000000002', 'director', 'Directeur Doc', 'active'),
  ('00000000-0000-4000-8f78-000000000003', 'admin', 'Admin Doc', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;

-- Modeles et circuits initialises depuis le catalogue.
SELECT is((SELECT count(*)::int FROM public.documents_modeles), 24, 'vingt-quatre modeles documentaires');
SELECT is((SELECT count(*)::int FROM public.documents_modeles WHERE famille = 'officiel'), 2, 'deux modeles officiels');
SELECT is((SELECT count(*)::int FROM public.documents_circuits), 26, 'vingt-six etapes de circuit');

-- Generation par l'exploitation.
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE d1 AS SELECT public.generer_document('FR') AS j;
SELECT matches((SELECT (j->>'reference') FROM d1), '^DOC-[0-9]{4}-[0-9]{5}$', 'reference documentaire unique');
SELECT is((SELECT (j->>'statut') FROM d1), 'genere', 'document genere');
SELECT is((SELECT length(public.document_payload(((SELECT (j->>'id') FROM d1))::uuid)->>'hash_contenu')), 64, 'empreinte SHA-256 du contenu');

-- Separation des taches : l'auteur ne signe pas.
SELECT throws_ok($$SELECT public.signer_document(((SELECT (j->>'id') FROM d1))::uuid, 'signe', 'visa_interne')$$,
  '42501', NULL, 'separation des taches : le generateur ne signe pas');

-- Un document non signe ne s'archive pas.
SELECT throws_ok($$SELECT public.archiver_document(((SELECT (j->>'id') FROM d1))::uuid, 'test')$$,
  '22023', NULL, 'archivage refuse avant signature');

-- Circuit officiel : directeur avant exploitation refuse.
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000003');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE c1 AS SELECT public.enregistrer_cachet('Cachet direction', 'Direction',
  '00000000-0000-4000-8f78-000000000002', ARRAY['ETAT-CBG']) AS id;
CREATE TEMP TABLE d2 AS SELECT public.generer_document('ETAT-CBG') AS j;
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.signer_document(((SELECT (j->>'id') FROM d2))::uuid, 'signe', 'signature_manuscrite_papier')$$,
  '42501', NULL, 'ordre du circuit : exploitation avant directeur');

-- Visa exploitation puis signature directeur avec cachet.
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000001');
SET LOCAL ROLE authenticated;
SELECT is((public.signer_document(((SELECT (j->>'id') FROM d2))::uuid, 'signe', 'visa_interne'))->>'statut',
  'en_signature', 'visa exploitation enregistre');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.signer_document(((SELECT (j->>'id') FROM d2))::uuid, 'signe', 'signature_manuscrite_papier')$$,
  '22023', NULL, 'cachet obligatoire pour le directeur');
SELECT is((public.signer_document(((SELECT (j->>'id') FROM d2))::uuid, 'signe', 'signature_manuscrite_papier',
  NULL, (SELECT id FROM c1)))->>'statut', 'signe', 'document signe apres cachet');

-- Refus motive sur un nouveau document (genere par l'administrateur).
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000003');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE d3 AS SELECT public.generer_document('FR') AS j;
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.signer_document(((SELECT (j->>'id') FROM d3))::uuid, 'refuse', 'visa_interne')$$,
  '22023', NULL, 'refus sans motif refuse');
SELECT is((public.signer_document(((SELECT (j->>'id') FROM d3))::uuid, 'retour_correction', 'visa_interne', 'Piece manquante'))->>'statut',
  'a_corriger', 'retour pour correction');

-- Archivage du document signe et reimpression identifiee.
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000003');
SET LOCAL ROLE authenticated;
-- Document officiel : cachet physique et retour exiges.
SELECT throws_ok($$SELECT public.archiver_document(((SELECT (j->>'id') FROM d2))::uuid, 'test')$$,
  '22023', NULL, 'cachet physique : retour requis avant archivage');
CREATE TEMP TABLE p2 AS SELECT (public.enregistrer_piece_jointe('document', ((SELECT (j->>'id') FROM d2))::uuid,
  'signe.pdf', 'application/pdf', 1200, repeat('b', 64)))->>'id' AS id;
SELECT is((public.rattacher_document_signe(((SELECT (j->>'id') FROM d2))::uuid, (SELECT id FROM p2)::uuid,
  'Retour du document signe'))->>'statut', 'retourne', 'retour du document signe rattache');
SELECT is((public.controler_document_retourne(((SELECT (j->>'id') FROM d2))::uuid, true, 'Conforme'))->>'statut',
  'retourne', 'controle conforme du retour');
SELECT is((public.archiver_document(((SELECT (j->>'id') FROM d2))::uuid, 'Archive de test'))->>'statut',
  'archive', 'document officiel archive apres retour controle');
CREATE TEMP TABLE r1 AS SELECT public.reimprimer_document(((SELECT (j->>'id') FROM d2))::uuid, 'Copie demandee') AS j;
SELECT isnt((SELECT (j->>'reference') FROM r1), (SELECT (j->>'reference') FROM d2), 'copie identifiee avec sa propre reference');
SELECT is((SELECT count(*)::int FROM public.documents WHERE original_id = ((SELECT (j->>'id') FROM d2))::uuid), 1,
  'copie reliee au document original');

-- Traces immuables.
SELECT throws_ok($$UPDATE public.documents_signatures SET motif = 'x'$$, '42501', NULL, 'signature immuable');
SELECT throws_ok($$DELETE FROM public.documents_journal$$, '42501', NULL, 'journal documentaire immuable');

-- Un document ne se modifie pas directement.
SELECT throws_ok($$UPDATE public.documents SET statut = 'archive'$$, '42501', NULL, 'document non modifiable directement');
SELECT * FROM finish();
ROLLBACK;
