-- Tests (D-137, reprise de D-131 a D-135) : moteur documentaire. Trois
-- familles par version 2 des modeles, circuit par module, aucun
-- contournement administrateur, fiche vierge non numerotee, document
-- prerempli sous droit d'ecriture, periode vide refusee, reimpression =
-- copie, sortie de a_corriger par nouvelle version, archivage bloque sans
-- retour controle, droits d'execution. Tout est annule en fin de transaction.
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

SELECT plan(54);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-8f78-000000000001', 'exploit.doc@exemple.invalid'),
  ('00000000-0000-4000-8f78-000000000002', 'directeur.doc@exemple.invalid'),
  ('00000000-0000-4000-8f78-000000000003', 'admin.doc@exemple.invalid'),
  ('00000000-0000-4000-8f78-000000000004', 'parc.doc@exemple.invalid'),
  ('00000000-0000-4000-8f78-000000000005', 'maintenance.doc@exemple.invalid'),
  ('00000000-0000-4000-8f78-000000000006', 'comptable.doc@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-8f78-000000000001', 'operations_manager', 'Exploitation Doc', 'active'),
  ('00000000-0000-4000-8f78-000000000002', 'director', 'Directeur Doc', 'active'),
  ('00000000-0000-4000-8f78-000000000003', 'admin', 'Admin Doc', 'active'),
  ('00000000-0000-4000-8f78-000000000004', 'fleet_manager', 'Parc Doc', 'active'),
  ('00000000-0000-4000-8f78-000000000005', 'maintenance_chief', 'Maintenance Doc', 'active'),
  ('00000000-0000-4000-8f78-000000000006', 'accountant', 'Comptable Doc', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-8f78-0000000000a1', 'Mine Doc', 'mine'),
  ('00000000-0000-4000-8f78-0000000000a2', 'Depot Doc', 'depot');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-8f78-0000000000b1', 'TEST-DOC-1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-8f78-0000000000a1');
-- Periode de test : 2002, sur un site propre au test (2001 reste vide).
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat, net_weight) VALUES
  ('00000000-0000-4000-8f78-000000000201', 'TEST-DOC-AB', '2002-03-10', '00000000-0000-4000-8f78-0000000000b1',
   '00000000-0000-4000-8f78-0000000000a1', '00000000-0000-4000-8f78-0000000000a2', 'DELIVERED', 38);

-- ---------------------------------------------------------------------
-- Modeles : version 2, trois familles, gabarit, circuit par module
-- ---------------------------------------------------------------------
SELECT is((SELECT count(*)::int FROM public.v_documents_modeles_courants WHERE version >= 2), 38,
  '38 modeles courants en version 2 ou plus (FCB-L, FSEC, FINC, FENV inactifs, D-144 ; six officiels branches, D-175 ; FPM, FEV, FCL, FJC, FTC, FPR, FRS en v2, D-172 a D-174 ; FER en v2, D-179)');
SELECT is((SELECT count(*) FILTER (WHERE famille = 'collecte') || '/' || count(*) FILTER (WHERE famille = 'controle')
             || '/' || count(*) FILTER (WHERE famille = 'officiel') FROM public.v_documents_modeles_courants),
  '16/13/10', 'trois familles reelles : collecte, controle, officiel (catalogue D-144, etat mensuel D-146, officiels D-175)');
SELECT is((SELECT count(*)::int FROM public.documents_modeles WHERE version = 1 AND sections = '[]'::jsonb), 24,
  'version 1 intacte (24 modeles, gabarit d''origine)');
SELECT is((SELECT count(*)::int FROM public.documents_modeles WHERE version = 2 AND jsonb_array_length(sections) < 4), 0,
  'chaque modele v2 porte un gabarit');
SELECT is((SELECT string_agg(m.code || ':' || c.role_requis, ',' ORDER BY m.code)
             FROM public.documents_circuits c JOIN public.documents_modeles m ON m.code = c.modele_code AND m.version = c.modele_version
            WHERE c.modele_version = 2 AND c.ordre = 1 AND m.code IN ('FAV', 'FC', 'FDEM', 'FIMM', 'FINV', 'FR')),
  'FAV:fleet_manager,FC:logistician,FDEM:logistician,FIMM:maintenance_chief,FINV:logistician,FR:operations_manager',
  'visa par le role responsable du module');
SELECT is((SELECT count(*)::int FROM public.documents_circuits c
            WHERE c.modele_version = 2 AND c.ordre = 2 AND c.role_requis = 'director' AND c.cachet = 'physique'), 4,
  'documents officiels : signature du directeur avec cachet physique (dont FACT-CBG, D-175 ; cachet DG limite par D-176 a D-144)');

-- ---------------------------------------------------------------------
-- Fiche vierge : ni document, ni numero, ni notification
-- ---------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000004');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.generer_document('FIMM', p_vierge := true)$$, '22023', NULL,
  'generer_document refuse une fiche vierge');
RESET ROLE;
CREATE TEMP TABLE avant AS SELECT (SELECT count(*) FROM public.documents) AS docs,
  (SELECT coalesce(sum(dernier), 0) FROM public.documents_numerotation) AS numeros,
  (SELECT count(*) FROM public.notifications WHERE notification_type = 'document') AS notifs;
GRANT SELECT ON avant TO authenticated;
SET LOCAL ROLE authenticated;
SELECT is((public.tracer_impression_vierge('FIMM', NULL, 3, 'Gabarit de secours'))->>'statut', 'vierge',
  'gabarit vierge trace');
RESET ROLE;
SELECT is((SELECT (SELECT count(*) FROM public.documents) - a.docs
               || '/' || (SELECT coalesce(sum(dernier), 0) FROM public.documents_numerotation) - a.numeros
               || '/' || (SELECT count(*) FROM public.notifications WHERE notification_type = 'document') - a.notifs
             FROM avant a), '0/0/0', 'vierge : aucun document, aucun numero, aucune notification');
SELECT is((SELECT nombre FROM public.documents_impressions WHERE action = 'impression_vierge' ORDER BY id DESC LIMIT 1), 3,
  'impression vierge journalisee');

-- ---------------------------------------------------------------------
-- Document prerempli : droit d'ecriture, etat de la source, serie du modele
-- ---------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000004');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE fimm AS SELECT public.creer_fiche_metier(p_type := 'immobilisation', p_date := current_date,
  p_site_id := '00000000-0000-4000-8f78-0000000000a1', p_vehicle_id := '00000000-0000-4000-8f78-0000000000b1',
  p_agent := 'Agent Doc') AS id;
CREATE TEMP TABLE fimm2 AS SELECT public.creer_fiche_metier(p_type := 'immobilisation', p_date := current_date - 1,
  p_site_id := '00000000-0000-4000-8f78-0000000000a1', p_vehicle_id := '00000000-0000-4000-8f78-0000000000b1',
  p_agent := 'Agent Doc') AS id;
CREATE TEMP TABLE fav AS SELECT public.creer_fiche_metier(p_type := 'controle_avant_depart', p_date := current_date,
  p_site_id := '00000000-0000-4000-8f78-0000000000a1', p_vehicle_id := '00000000-0000-4000-8f78-0000000000b1',
  p_agent := 'Agent Doc') AS id;
CREATE TEMP TABLE d1 AS SELECT public.generer_document('FIMM', (SELECT id FROM fimm)) AS j;
SELECT matches((SELECT j->>'reference' FROM d1), '^FIMM-[0-9]{4}-[0-9]{5}$', 'reference dans la serie du modele');
SELECT is((SELECT length(public.document_payload((j->>'id')::uuid)->>'hash_contenu') FROM d1), 64,
  'empreinte SHA-256 des donnees figees');
SELECT throws_ok($$SELECT public.generer_document('FIMM', (SELECT id FROM fimm))$$, '23505', NULL,
  'document identique : pas de second document');
SELECT throws_ok($$SELECT public.generer_document('FAV', (SELECT id FROM fav))$$, '22023', NULL,
  'document de controle refuse sur une fiche non saisie');
SELECT throws_ok($$SELECT public.generer_document('FIMM')$$, '22023', NULL, 'document sans source refuse');
SELECT is((SELECT numero || '/' || type || '/' || module || '/' || objet_type FROM public.v_fiches_origine
            WHERE fiche_id = (SELECT id FROM fimm)) LIKE 'FIMM-%/immobilisation/maintenance/engin', true,
  'origine de la fiche : numero, module et objet lie');

-- Aucun contournement administrateur ; visa par le role du module.
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.signer_document(((SELECT j->>'id' FROM d1))::uuid, 'signe', 'visa_interne')$$,
  '42501', NULL, 'l''administrateur ne signe pas a la place du role attendu');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.signer_document(((SELECT j->>'id' FROM d1))::uuid, 'signe', 'visa_interne')$$,
  '42501', NULL, 'le chef d''exploitation ne vise pas un document de maintenance');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000005');
SET LOCAL ROLE authenticated;
SELECT is((public.signer_document(((SELECT j->>'id' FROM d1))::uuid, 'signe', 'visa_interne'))->>'statut',
  'signe', 'visa du chef de maintenance : document signe');

-- Reimpression = copie du meme document.
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000004');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE r1 AS SELECT public.reimprimer_document(((SELECT j->>'id' FROM d1))::uuid, 'Copie demandee') AS j;
SELECT is((SELECT (j->>'reference') || ' ' || (j->>'mention') FROM r1), (SELECT j->>'reference' FROM d1) || ' COPIE n° 1',
  'reimpression : meme reference, copie numerotee');
SELECT is((SELECT count(*)::int FROM public.documents WHERE fiche_id = (SELECT id FROM fimm)), 1,
  'reimpression : aucun nouveau document');

-- Sortie de a_corriger par une nouvelle version, puis annulation.
CREATE TEMP TABLE d3 AS SELECT public.generer_document('FIMM', (SELECT id FROM fimm2)) AS j;
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000005');
SET LOCAL ROLE authenticated;
SELECT is((public.signer_document(((SELECT j->>'id' FROM d3))::uuid, 'retour_correction', 'visa_interne', 'Piece manquante'))->>'statut',
  'a_corriger', 'retour pour correction motive');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000004');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE d4 AS SELECT public.corriger_document(((SELECT j->>'id' FROM d3))::uuid, 'Piece ajoutee') AS j;
SELECT is((SELECT j->>'reference' FROM d4), (SELECT j->>'reference' FROM d3) || '-V2', 'correction : meme reference, version 2');
SELECT is((SELECT statut FROM public.documents WHERE id = ((SELECT j->>'id' FROM d3))::uuid), 'remplace',
  'ancienne version remplacee, jamais ecrasee');
SELECT is((public.annuler_document(((SELECT j->>'id' FROM d4))::uuid, 'Fiche annulee'))->>'statut', 'annule',
  'annulation motivee');

-- ---------------------------------------------------------------------
-- Document officiel de periode : donnees reelles, circuit, cachet, retour
-- ---------------------------------------------------------------------
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.generer_document_periode('RAPPORT-PROD', '00000000-0000-4000-8f78-0000000000a1', '2002-03-01', '2002-03-31')$$,
  '42501', NULL, 'le droit de lecture ne suffit pas pour generer');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000006');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.generer_document_periode('RAPPORT-PROD', '00000000-0000-4000-8f78-0000000000a1', '2001-03-01', '2001-03-31')$$,
  'P0002', NULL, 'periode vide : document refuse');
CREATE TEMP TABLE d2 AS SELECT public.generer_document_periode('RAPPORT-PROD', '00000000-0000-4000-8f78-0000000000a1', '2002-03-01', '2002-03-31') AS j;
SELECT is((SELECT (donnees->'totaux'->>'voyages') || '/' || (donnees->'periode'->>'debut') FROM public.documents
            WHERE id = ((SELECT j->>'id' FROM d2))::uuid), '1/2002-03-01', 'rapport de production alimente par les voyages de la periode');
CREATE TEMP TABLE p2 AS SELECT e->>'id' AS id, e->>'chemin' AS chemin FROM (SELECT public.enregistrer_piece_jointe('document',
  ((SELECT j->>'id' FROM d2))::uuid, 'signe.pdf', 'application/pdf', 1200, repeat('b', 64)) AS e) x;

RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000003');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE c1 AS SELECT public.enregistrer_cachet('Cachet direction', 'Direction',
  '00000000-0000-4000-8f78-000000000002', ARRAY['RAPPORT-PROD'], p_organisation := 'Organisation de test') AS id;
-- D-141 : cachet electronique interne du meme responsable, pour le meme modele.
CREATE TEMP TABLE c2 AS SELECT public.enregistrer_cachet('Cachet electronique direction', 'Direction',
  '00000000-0000-4000-8f78-000000000002', ARRAY['RAPPORT-PROD'], p_organisation := 'Organisation de test',
  p_type := 'electronique_interne') AS id;
-- D-155 : cachet PHYSIQUE de la Direction generale cree au registre par la
-- migration (compte dg@ absent ici : responsable designe par l'administrateur).
CREATE TEMP TABLE cdg AS SELECT id FROM public.documents_cachets
 WHERE libelle = 'Cachet physique - Direction generale' AND retire_le IS NULL;
SELECT lives_ok($$SELECT public.modifier_cachet((SELECT id FROM cdg), '00000000-0000-4000-8f78-000000000002',
  (SELECT types_documents FROM public.documents_cachets WHERE id = (SELECT id FROM cdg)), current_date, NULL, 'Test D-155')$$,
  'cachet physique de la direction : responsable designe par l''administrateur');
RESET ROLE;
SELECT is((SELECT concat_ws('|', type_cachet, service, types_documents @> ARRAY['ETAT-CBG', 'ETAT-MENS-PROD', 'RAPPORT-PROD'],
             image_svg IS NULL, valide_du <= current_date, actif)
            FROM public.documents_cachets WHERE id = (SELECT id FROM cdg)),
  'physique|Direction generale|t|t|t|t',
  'D-155 : cachet physique de la direction au registre, sans image, pour les modeles a cachet physique');
SELECT ok((SELECT count(*) FROM public.documents_cachets WHERE type_cachet = 'electronique_interne'
            AND libelle LIKE 'Cachet electronique interne - %' AND image_svg LIKE '<svg%') >= 5,
  'cinq cachets electroniques internes par service, image generee (D-141)');
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.signer_document(((SELECT j->>'id' FROM d2))::uuid, 'signe', 'signature_manuscrite_papier', NULL, (SELECT id FROM c1))$$,
  '42501', NULL, 'ordre du circuit : visa avant signature du directeur');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000001');
SET LOCAL ROLE authenticated;
SELECT is((public.signer_document(((SELECT j->>'id' FROM d2))::uuid, 'signe', 'visa_interne'))->>'statut',
  'en_signature', 'visa du chef d''exploitation');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.signer_document(((SELECT j->>'id' FROM d2))::uuid, 'signe', 'signature_electronique_qualifiee', NULL, (SELECT id FROM c1))$$,
  '0A000', NULL, 'signature electronique qualifiee refusee');
SELECT throws_ok($$SELECT public.signer_document(((SELECT j->>'id' FROM d2))::uuid, 'signe', 'signature_manuscrite_papier')$$,
  '22023', NULL, 'cachet obligatoire pour le directeur');
SELECT throws_ok($$SELECT public.signer_document(((SELECT j->>'id' FROM d2))::uuid, 'signe', 'signature_manuscrite_papier', NULL, (SELECT id FROM c2))$$,
  '22023', NULL, 'un cachet electronique ne remplace jamais le cachet physique exige (D-141)');
SELECT throws_ok($$SELECT public.signer_document(((SELECT j->>'id' FROM d2))::uuid, 'signe', 'cachet_physique', NULL, (SELECT id FROM cdg))$$,
  '22023', NULL, 'D-155 : un cachet seul ne signe pas l''etape du directeur');
SELECT is((public.signer_document(((SELECT j->>'id' FROM d2))::uuid, 'signe', 'signature_manuscrite_papier',
  NULL, (SELECT id FROM cdg)))->>'statut', 'attente_retour', 'signe sur papier avec le cachet physique de la direction : retour attendu');

-- Archivage bloque tant que le papier n'est pas revenu et controle.
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000006');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.archiver_document(((SELECT j->>'id' FROM d2))::uuid, 'test')$$,
  '22023', NULL, 'archivage refuse sans retour du document signe');
SELECT throws_ok($$SELECT public.rattacher_document_signe(((SELECT j->>'id' FROM d2))::uuid, (SELECT id FROM p2)::uuid)$$,
  '22023', NULL, 'retour refuse tant que le fichier n''est pas depose');
RESET ROLE;
INSERT INTO storage.buckets (id, name) VALUES ('pieces', 'pieces') ON CONFLICT (id) DO NOTHING;
INSERT INTO storage.objects (bucket_id, name, owner, metadata)
SELECT 'pieces', chemin, '00000000-0000-4000-8f78-000000000006', '{"size": 1200, "mimetype": "application/pdf"}' FROM p2;
SELECT public.confirmer_piece_jointe((SELECT id FROM p2)::uuid) \gset confirme_
SET LOCAL ROLE authenticated;
SELECT is((public.rattacher_document_signe(((SELECT j->>'id' FROM d2))::uuid, (SELECT id FROM p2)::uuid,
  'Retour du document signe'))->>'statut', 'retourne', 'retour du document signe rattache');
SELECT throws_ok($$SELECT public.controler_document_retourne(((SELECT j->>'id' FROM d2))::uuid, true)$$,
  '42501', NULL, 'celui qui rattache le retour ne le controle pas');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000002');
SET LOCAL ROLE authenticated;
SELECT is((public.controler_document_retourne(((SELECT j->>'id' FROM d2))::uuid, true, 'Conforme'))->>'statut',
  'controle', 'controle conforme du retour');
SELECT is((public.archiver_document(((SELECT j->>'id' FROM d2))::uuid, 'Archive de test'))->>'statut',
  'archive', 'document officiel archive apres retour controle');

-- ---------------------------------------------------------------------
-- Etat mensuel de production (D-146) : donnees validees seulement
-- ---------------------------------------------------------------------
RESET ROLE;
SELECT pg_temp.se_connecter(NULL);
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat, net_weight, accepted_tonnage) VALUES
  ('00000000-0000-4000-8f78-000000000202', 'TEST-DOC-EM', '2002-04-12', '00000000-0000-4000-8f78-0000000000b1',
   '00000000-0000-4000-8f78-0000000000a1', '00000000-0000-4000-8f78-0000000000a2', 'ACCEPTED', 38, 37);
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.generer_etat_mensuel_production('00000000-0000-4000-8f78-0000000000a1', '2002-03-15')$$,
  'P0002', 'Aucune donnee validee sur la periode du 01/03/2002 au 31/03/2002 : etat mensuel de production non genere',
  'etat mensuel : un mois sans voyage valide est refuse');
CREATE TEMP TABLE em AS SELECT public.generer_etat_mensuel_production('00000000-0000-4000-8f78-0000000000a1', '2002-04-30') AS j;
SELECT is((SELECT d.document_number LIKE 'ETAT-MENS-PROD-%' AND d.periode_du = '2002-04-01' AND d.periode_au = '2002-04-30'
            FROM public.documents d WHERE d.id = ((SELECT j->>'id' FROM em))::uuid), true,
  'etat mensuel : numero de sa serie, mois civil complet');
SELECT is((SELECT concat_ws('/', donnees->'totaux'->>'rotations', coalesce(donnees->'totaux'->>'tonnes_declarees', 'aucune'),
             coalesce(donnees->'totaux'->>'tonnes_documentees', 'aucune'), donnees->'totaux'->>'tonnes_retenues',
             donnees->'totaux'->>'rotations_sans_ticket')
            FROM public.documents WHERE id = ((SELECT j->>'id' FROM em))::uuid), '1/aucune/aucune/37/1',
  'etat mensuel : declarees (releve de l''agent seulement, D-148), documentees et retenues distinguees, sans valeur inventee');
SELECT is((SELECT string_agg(e.role_requis || ':' || e.type_etape || ':' || e.cachet, ',' ORDER BY e.ordre)
            FROM public.documents_etapes e WHERE e.document_id = ((SELECT j->>'id' FROM em))::uuid),
  'operations_manager:visa:aucun,director:signature:physique', 'etat mensuel : visa du chef d''exploitation puis directeur avec cachet physique');
SELECT throws_ok($$SELECT public.generer_etat_mensuel_production('00000000-0000-4000-8f78-0000000000a1', '2002-04-01')$$,
  '23505', NULL, 'etat mensuel : un seul etat par site et par mois');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8f78-000000000001');
SET LOCAL ROLE authenticated;
SELECT is((SELECT (a->>'rotations') || '/' || jsonb_array_length(a->'documents')
            FROM (SELECT public.apercu_etat_mensuel_production('00000000-0000-4000-8f78-0000000000a1', '2002-04-01') AS a) x),
  '1/1', 'etat mensuel : apercu des chiffres et du document emis');

-- ---------------------------------------------------------------------
-- Circuits parametrables, droits d'execution, traces immuables
-- ---------------------------------------------------------------------
SELECT throws_ok($$SELECT public.definir_circuit_modele('FC', 2, 'accountant', 'Visa du comptable', 'visa', 'Essai de circuit')$$,
  '42501', NULL, 'parametrage des circuits reserve a l''administrateur');
RESET ROLE;
SELECT is((SELECT string_agg(f.sig, ',' ORDER BY f.sig) FROM (VALUES
    ('public.generer_document(text, uuid, text, uuid, text, boolean)'), ('public.generer_document_periode(text, uuid, date, date, text)'),
    ('public.tracer_impression_vierge(text, uuid, integer, text)'), ('public.signer_document(uuid, text, text, text, uuid, uuid)'),
    ('public.corriger_document(uuid, text)'), ('public.annuler_document(uuid, text)'), ('public.reimprimer_document(uuid, text)'),
    ('public.definir_circuit_modele(text, integer, text, text, text, text, integer, boolean, text, integer, text, text, text)'),
    ('public.retirer_etape_circuit(text, integer, text)'), ('public.document_reference(text)'),
    ('public.document_donnees(text, integer, uuid, text, uuid, uuid, date, date)'),
    ('public.document_emettre(text, integer, jsonb, uuid, uuid, text, uuid, date, date, text, text, integer, uuid)'),
    ('public.document_acteur(text, text, uuid)'), ('public.document_notifier(uuid)')) AS f(sig)
   WHERE has_function_privilege('anon', f.sig, 'EXECUTE')
      OR (f.sig ~ 'document_(reference|donnees|emettre|acteur|notifier)' AND has_function_privilege('authenticated', f.sig, 'EXECUTE'))),
  NULL, 'aucune execution anonyme ; fonctions internes fermees aux comptes');
SELECT throws_ok($$UPDATE public.documents_signatures SET motif = 'x'$$, '42501', NULL, 'signature immuable');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$UPDATE public.documents SET statut = 'archive'$$, '42501', NULL, 'document non modifiable directement');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
