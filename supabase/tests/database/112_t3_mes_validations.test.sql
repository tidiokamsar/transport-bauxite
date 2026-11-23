-- Test T3-04 / T3-05 : file de validations etendue. Une assertion par
-- categorie ajoutee, pour le role attendu et pour l'auteur (ou son delegue),
-- qui ne recoit jamais ce qu'il doit faire valider par un autre. Jeu isole
-- (annee 2001), comptes du test seulement. Tout est annule.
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
-- Nombre d'elements de la file de l'utilisateur pour un objet et un identifiant.
CREATE FUNCTION pg_temp.file(p_user text, p_objet text, p_id text) RETURNS integer
LANGUAGE plpgsql AS $$
DECLARE n integer;
BEGIN
  PERFORM pg_temp.se_connecter(('00000000-0000-4000-b112-0000000000' || p_user)::uuid);
  SELECT count(*)::int INTO n FROM public.mes_validations()
   WHERE objet = p_objet AND objet_id = ('00000000-0000-4000-b112-' || p_id)::uuid;
  RETURN n;
END;
$$;

SELECT plan(21);

INSERT INTO auth.users (id, email)
SELECT ('00000000-0000-4000-b112-0000000000' || u)::uuid, 'u' || u || '.t112@exemple.invalid'
  FROM (VALUES ('01'), ('02'), ('03'), ('04'), ('05'), ('06'), ('07'), ('08'), ('09')) AS x(u);
INSERT INTO public.profiles (id, role, full_name, status)
SELECT ('00000000-0000-4000-b112-0000000000' || u)::uuid, r::public.user_role, 'T112 ' || u, 'active'
  FROM (VALUES ('01', 'operations_manager'), ('02', 'operations_manager'), ('03', 'accountant'), ('04', 'admin'), ('05', 'admin'),
               ('06', 'contract_manager'), ('07', 'contract_manager'), ('08', 'accountant'), ('09', 'director')) AS x(u, r)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
-- 01 (saisisseur) delegue l'ecriture des voyages a 03 (comptable, sans droit propre).
INSERT INTO public.delegations_droits (delegant, delegue, module, niveau, debut, fin, motif) VALUES
  ('00000000-0000-4000-b112-000000000001', '00000000-0000-4000-b112-000000000003', 'trips', 'ecriture',
   now() - interval '1 day', now() + interval '10 days', 'Conges T112');

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b112-0000000000a1', 'Mine T112', 'mine'),
  ('00000000-0000-4000-b112-0000000000a2', 'Stock T112', 'depot');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type) VALUES
  ('00000000-0000-4000-b112-0000000000b1', 'TEST-T112-1', 'Test', 60, 'tipper'),
  ('00000000-0000-4000-b112-0000000000b2', 'TEST-T112-2', 'Test', 60, 'tipper');
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat) VALUES
  ('00000000-0000-4000-b112-000000000101', 'T112-1', '2001-06-04', '00000000-0000-4000-b112-0000000000b1',
   '00000000-0000-4000-b112-0000000000a1', '00000000-0000-4000-b112-0000000000a2', 'DELIVERED');

-- Fiches : f1 soumise (a valider), f2 renvoyee en correction ; saisies par 01.
INSERT INTO public.fiches_terrain (id, numero, type, date_fiche, site_id, vehicle_id, etat, saisie_par, saisie_le) VALUES
  ('00000000-0000-4000-b112-000000000201', 'FR-T112-1', 'rotations', '2001-06-04', '00000000-0000-4000-b112-0000000000a1',
   '00000000-0000-4000-b112-0000000000b1', 'a_controler', '00000000-0000-4000-b112-000000000001', now() - interval '5 hours'),
  ('00000000-0000-4000-b112-000000000202', 'FR-T112-2', 'rotations', '2001-06-05', '00000000-0000-4000-b112-0000000000a1',
   '00000000-0000-4000-b112-0000000000b1', 'a_corriger', '00000000-0000-4000-b112-000000000001', now() - interval '2 hours');
-- Ecart FER rattache a la fiche saisie par 01.
INSERT INTO public.ecarts_rotation (id, numero, trip_id, fiche_id, type_ecart, constate) VALUES
  ('00000000-0000-4000-b112-000000000301', 'FER-T112-1', '00000000-0000-4000-b112-000000000101',
   '00000000-0000-4000-b112-000000000201', 'ticket_manquant', 'Ticket absent');
-- Tare proposee par l'administrateur 04.
INSERT INTO public.tare_references (id, vehicle_id, tare_tonnes, motif, statut, propose_par, propose_le) VALUES
  ('00000000-0000-4000-b112-000000000401', '00000000-0000-4000-b112-0000000000b2', 21, 'Pesee a vide T112', 'proposee',
   '00000000-0000-4000-b112-000000000004', now());
-- Releves du voyage saisis par le contract manager 06, distance non validee.
INSERT INTO public.releves_compteur (vehicle_id, trip_id, moment, valeur_km, releve_le, source, saisi_par, saisi_le) VALUES
  ('00000000-0000-4000-b112-0000000000b1', '00000000-0000-4000-b112-000000000101', 'depart_charge', 1000, '2001-06-04 06:00+00', 'saisie',
   '00000000-0000-4000-b112-000000000006', now()),
  ('00000000-0000-4000-b112-0000000000b1', '00000000-0000-4000-b112-000000000101', 'fin_rotation', 1024, '2001-06-04 09:00+00', 'saisie',
   '00000000-0000-4000-b112-000000000006', now());
-- Reconciliation ouverte, ligne en litige (a examiner).
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut, delai_paiement_jours) VALUES
  ('00000000-0000-4000-b112-0000000000c1', 'TEST-T112', 'Transport T112', 'client', 'CBG', 'USD', '2001-01-01', 'actif', 30);
INSERT INTO public.reconciliations (id, contrat_id, periode_debut, periode_fin, base_tonnage, tolerance_ecart_pct, statut) VALUES
  ('00000000-0000-4000-b112-0000000000d1', '00000000-0000-4000-b112-0000000000c1', '2001-06-01', '2001-06-30', 'recu', 2, 'ouverte');
INSERT INTO public.reconciliation_lignes (id, reconciliation_id, trip_id, reference, date_voyage, vehicle_id, tonnage_base, anomalies) VALUES
  ('00000000-0000-4000-b112-000000000501', '00000000-0000-4000-b112-0000000000d1', '00000000-0000-4000-b112-000000000101', 'T112-1',
   '2001-06-04', '00000000-0000-4000-b112-0000000000b1', 40, ARRAY['litige']);
-- Documents (D-137) : visa du comptable puis signature du DG. doc 601 genere
-- par 06, doc 602 genere par le comptable 08 (il ne le vise pas).
INSERT INTO public.documents (id, document_number, document_type, title, module, statut, famille, genere_par, genere_le) VALUES
  ('00000000-0000-4000-b112-000000000601', 'DOC-T112-1', 'officiel', 'Document T112 un', 'invoices', 'en_signature', 'officiel',
   '00000000-0000-4000-b112-000000000006', now()),
  ('00000000-0000-4000-b112-000000000602', 'DOC-T112-2', 'officiel', 'Document T112 deux', 'invoices', 'en_signature', 'officiel',
   '00000000-0000-4000-b112-000000000008', now());
INSERT INTO public.documents_etapes (document_id, ordre, groupe, role_requis, module_requis, libelle, type_etape)
SELECT d, o, o, r, 'invoices', l, t
  FROM (VALUES ('00000000-0000-4000-b112-000000000601'::uuid), ('00000000-0000-4000-b112-000000000602'::uuid)) AS x(d)
 CROSS JOIN (VALUES (1, 'accountant', 'Visa du comptable', 'visa'), (2, 'director', 'Signature du DG', 'signature')) AS y(o, r, l, t);
-- Anomalies de pesee : 701 ouverte ; 702 soumise par 02 ; 703 soumise par 06.
INSERT INTO public.releves_cbg (id, reference, periode_debut, periode_fin, site_id) VALUES
  ('00000000-0000-4000-b112-000000000801', 'REL-T112', '2001-06-01', '2001-06-30', '00000000-0000-4000-b112-0000000000a1');
INSERT INTO public.releves_cbg_lignes (id, releve_id, rang, ticket) VALUES
  ('00000000-0000-4000-b112-000000000802', '00000000-0000-4000-b112-000000000801', 1, 'TK-T112');
INSERT INTO public.passes_rapprochement_pesee (id, releve_id, numero) VALUES
  ('00000000-0000-4000-b112-000000000803', '00000000-0000-4000-b112-000000000801', 1);
INSERT INTO public.rapprochements_pesee (id, passe_id, releve_id, ligne_id, site_id, classes) VALUES
  ('00000000-0000-4000-b112-000000000804', '00000000-0000-4000-b112-000000000803', '00000000-0000-4000-b112-000000000801',
   '00000000-0000-4000-b112-000000000802', '00000000-0000-4000-b112-0000000000a1', ARRAY['ecart_poids']);
INSERT INTO public.anomalies_pesee (id, cle, releve_id, rapprochement_id, site_id, categorie, gravite, description, sources, statut,
  soumis_par, soumis_le, conclu_par, conclu_le) VALUES
  ('00000000-0000-4000-b112-000000000701', 't112-1', '00000000-0000-4000-b112-000000000801', '00000000-0000-4000-b112-000000000804',
   '00000000-0000-4000-b112-0000000000a1', 'ecart_poids', 'moyenne', 'Ecart T112 un', ARRAY['cbg'], 'ouverte', NULL, NULL, NULL, NULL),
  ('00000000-0000-4000-b112-000000000702', 't112-2', '00000000-0000-4000-b112-000000000801', '00000000-0000-4000-b112-000000000804',
   '00000000-0000-4000-b112-0000000000a1', 'ecart_poids', 'moyenne', 'Ecart T112 deux', ARRAY['cbg'], 'soumise_validation',
   '00000000-0000-4000-b112-000000000002', now(), '00000000-0000-4000-b112-000000000002', now()),
  ('00000000-0000-4000-b112-000000000703', 't112-3', '00000000-0000-4000-b112-000000000801', '00000000-0000-4000-b112-000000000804',
   '00000000-0000-4000-b112-0000000000a1', 'ecart_poids', 'moyenne', 'Ecart T112 trois', ARRAY['cbg'], 'soumise_validation',
   '00000000-0000-4000-b112-000000000006', now(), '00000000-0000-4000-b112-000000000002', now());

SET LOCAL ROLE authenticated;

SELECT is(pg_temp.file('02', 'Fiche à valider', '000000000201'), 1, 'fiche soumise : dans la file d''un autre valideur du module');
SELECT is(pg_temp.file('01', 'Fiche à valider', '000000000201'), 0, 'fiche soumise : jamais dans la file de son saisisseur');
SELECT is(pg_temp.file('03', 'Fiche à valider', '000000000201'), 0, 'fiche soumise : ni dans celle du delegue du saisisseur (D-082)');
SELECT is(pg_temp.file('01', 'Fiche à corriger', '000000000202'), 1, 'fiche renvoyee : dans la file de son saisisseur');
SELECT is(pg_temp.file('02', 'Fiche à corriger', '000000000202'), 0, 'fiche renvoyee : pas chez un autre');
SELECT is(pg_temp.file('02', 'Écart de rotation (FER) à traiter', '000000000101'), 1, 'ecart FER : chez un autre valideur des voyages');
SELECT is(pg_temp.file('01', 'Écart de rotation (FER) à traiter', '000000000101'), 0, 'ecart FER : pas chez le saisisseur de la fiche');
SELECT is(pg_temp.file('05', 'Tare de référence à valider', '000000000401'), 1, 'tare proposee : chez un autre administrateur');
SELECT is(pg_temp.file('04', 'Tare de référence à valider', '000000000401'), 0, 'tare proposee : pas chez son proposant');
SELECT is(pg_temp.file('07', 'Distance à valider', '000000000101'), 1, 'distance : chez un contract manager autre que l''auteur des releves');
SELECT is(pg_temp.file('06', 'Distance à valider', '000000000101'), 0, 'distance : pas chez l''auteur des releves');
SELECT is(pg_temp.file('06', 'Ligne de réconciliation à examiner', '000000000501'), 1, 'ligne en litige : chez l''ecriture de la facturation');
SELECT is(pg_temp.file('02', 'Ligne de réconciliation à examiner', '000000000501'), 0, 'ligne en litige : pas chez l''exploitation');
SELECT is(pg_temp.file('08', 'Document à viser', '000000000601'), 1, 'document : visa du comptable');
SELECT is(pg_temp.file('08', 'Document à viser', '000000000602'), 0, 'document : son auteur ne le vise pas');
SELECT is(pg_temp.file('09', 'Document à signer', '000000000601'), 0, 'document : signature du DG pas avant le visa');
SELECT is(pg_temp.file('02', 'Anomalie de pesée à examiner', '000000000701'), 1, 'anomalie ouverte : chez l''exploitation');
SELECT is(pg_temp.file('07', 'Anomalie de pesée à clôturer', '000000000702'), 1, 'anomalie soumise : cloture par la facturation');
SELECT is(pg_temp.file('06', 'Anomalie de pesée à clôturer', '000000000703'), 0, 'anomalie soumise : pas chez celui qui l''a soumise');

SELECT pg_temp.se_connecter('00000000-0000-4000-b112-000000000002');
SELECT is((SELECT lien FROM public.mes_validations() WHERE objet = 'Fiche à valider' AND objet_id = '00000000-0000-4000-b112-000000000201'),
  '#/fiches/00000000-0000-4000-b112-000000000201', 'chaque element porte le lien de la page d''action');
SELECT ok((SELECT role_attendu IS NOT NULL AND age_heures >= 4 FROM public.mes_validations()
            WHERE objet = 'Fiche à valider' AND objet_id = '00000000-0000-4000-b112-000000000201'),
  'role attendu et age en heures exposes');

SELECT * FROM finish();
ROLLBACK;
