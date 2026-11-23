-- Test T5-03, T5-09 (migration 20261213110000) : rapport consolide des
-- tickets non rapproches (voyages livres sans ticket, ecarts du releve CBG
-- non decides et en litige, voyages sans tare), rapport de disponibilite et
-- rapport de cout par engin au format commun D-058 ; section non lisible
-- dite comme telle, jamais 0.
-- Jeu isole (annee 2001), tout est annule.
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

SELECT plan(13);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b122-000000000001', 'exploitation.t122@exemple.invalid'),
  ('00000000-0000-4000-b122-000000000002', 'finance.t122@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b122-000000000001', 'operations_manager', 'Exploitation T122', 'active'),
  ('00000000-0000-4000-b122-000000000002', 'operations_manager', 'Finance T122', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT '00000000-0000-4000-b122-000000000001'::uuid, m, 'lecture'
  FROM unnest(ARRAY['trips', 'invoices', 'maintenance', 'reports', 'contracts', 'costs', 'vehicles', 'fuel', 'stock']) m
UNION ALL
SELECT '00000000-0000-4000-b122-000000000002'::uuid, m, n
  FROM (VALUES ('trips', 'aucun'), ('invoices', 'aucun'), ('maintenance', 'aucun'), ('reports', 'lecture'), ('costs', 'lecture')) x(m, n)
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b122-0000000000a1', 'Mine T122', 'mine'),
  ('00000000-0000-4000-b122-0000000000a2', 'Autre T122', 'mine');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id, propriete) VALUES
  ('00000000-0000-4000-b122-0000000000b1', 'T122-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b122-0000000000a1', 'kogon');
-- Deux voyages livres sans ticket (le plus ancien le 03/07), un voyage d'un autre site.
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, etat) VALUES
  ('00000000-0000-4000-b122-000000000201', 'T122-R1', '2001-07-03', '00000000-0000-4000-b122-0000000000b1', '00000000-0000-4000-b122-0000000000a1', 'DELIVERED'),
  ('00000000-0000-4000-b122-000000000202', 'T122-R2', '2001-07-05', '00000000-0000-4000-b122-0000000000b1', '00000000-0000-4000-b122-0000000000a1', 'ACCEPTED'),
  ('00000000-0000-4000-b122-000000000203', 'T122-R3', '2001-07-05', '00000000-0000-4000-b122-0000000000b1', '00000000-0000-4000-b122-0000000000a2', 'DELIVERED');
-- Releve CBG du site : deux tickets sans rotation (un decide en litige), un ecart de poids ; un releve annule ignore.
INSERT INTO public.releves_cbg (id, reference, periode_debut, periode_fin, site_id, statut, annule_le, motif_annulation) VALUES
  ('00000000-0000-4000-b122-0000000000d1', 'REL-T122-1', '2001-07-01', '2001-07-31', '00000000-0000-4000-b122-0000000000a1', 'rapproche', NULL, NULL),
  ('00000000-0000-4000-b122-0000000000d2', 'REL-T122-2', '2001-07-01', '2001-07-31', '00000000-0000-4000-b122-0000000000a1', 'annule', now(), 'Doublon T122');
INSERT INTO public.ecarts_releve_cbg (releve_id, nature, detail, decision, motif) VALUES
  ('00000000-0000-4000-b122-0000000000d1', 'absent_sigtb', 'Ticket 1', NULL, NULL),
  ('00000000-0000-4000-b122-0000000000d1', 'absent_sigtb', 'Ticket 2', 'litige', 'Contestation T122'),
  ('00000000-0000-4000-b122-0000000000d1', 'ecart_poids', 'Ticket 3', NULL, NULL),
  ('00000000-0000-4000-b122-0000000000d1', 'concordant', 'Ticket 4', NULL, NULL),
  ('00000000-0000-4000-b122-0000000000d2', 'ecart_poids', 'Ticket annule', NULL, NULL);

SELECT pg_temp.se_connecter('00000000-0000-4000-b122-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE t AS SELECT * FROM public.rapport_tickets_non_rapproches('2001-07-01', '2001-07-31', '00000000-0000-4000-b122-0000000000a1');
SELECT is((SELECT valeur FROM t WHERE indicateur = 'Voyages livrés sans ticket'), 2::numeric, 'voyages livres sans ticket du site');
SELECT ok((SELECT remarque LIKE 'Plus ancien : 03/07/2001%' FROM t WHERE indicateur = 'Voyages livrés sans ticket'), 'anciennete du plus ancien');
SELECT is((SELECT concat_ws('|', valeur, remarque) FROM t WHERE indicateur = 'Tickets CBG sans rotation SIGTB'),
  '1|Relevé le plus ancien : 01/07/2001 ; 1 en litige', 'ticket sans rotation : ouvert et litige distingues');
SELECT is((SELECT valeur FROM t WHERE indicateur = 'Écarts de poids'), 1::numeric, 'releve annule ignore');
SELECT is((SELECT valeur FROM t WHERE indicateur = 'Voyages sans tare de référence'), 2::numeric, 'voyages sans tare du site');
SELECT is((SELECT count(*)::integer FROM t WHERE indicateur ILIKE '%concordant%'), 0, 'les lignes concordantes ne sont pas des ecarts');

CREATE TEMP TABLE dsp AS SELECT * FROM public.rapport_disponibilite('2001-07-01', '2001-07-31', '00000000-0000-4000-b122-0000000000a1');
SELECT ok((SELECT valeur IS NULL AND remarque = 'Sans données' FROM dsp WHERE section = 'Synthèse' AND indicateur = 'Disponibilité mécanique (DM)'),
  'disponibilite sans poste : DM sans donnees, jamais 100 %');
SELECT ok((SELECT remarque LIKE 'aucun poste%' FROM dsp WHERE section = 'Engin T122-C1' AND indicateur = 'Disponibilité mécanique (DM)'),
  'detail par engin avec la raison');

CREATE TEMP TABLE ce AS SELECT * FROM public.rapport_couts_engin('2001-07-01', '2001-07-31', '00000000-0000-4000-b122-0000000000a1');
SELECT ok((SELECT valeur = 0 AND remarque LIKE 'Sans objet : engin de KOGON%' FROM ce WHERE section = 'Engin T122-C1' AND indicateur = 'Location (loueur)'),
  'cout par engin : location sans objet pour un engin de KOGON');
SELECT ok((SELECT valeur IS NULL AND remarque = 'aucun cout mesure sur la periode' FROM ce WHERE section = 'Engin T122-C1' AND indicateur = 'Coût total réel'),
  'cout total sans cout mesure : NULL avec la raison');
SELECT is((SELECT count(*) - count(DISTINCT rang) FROM ce)::integer, 0, 'rangs du rapport de cout uniques');
RESET ROLE;

-- Lecteur sans droit sur les voyages ni la maintenance
SELECT pg_temp.se_connecter('00000000-0000-4000-b122-000000000002');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT bool_and(valeur IS NULL AND remarque = 'Non visible avec vos droits de lecture')
             FROM public.rapport_tickets_non_rapproches('2001-07-01', '2001-07-31')),
  'tickets : non visible, jamais 0');
SELECT ok((SELECT bool_and(valeur IS NULL AND remarque = 'Non visible avec vos droits de lecture')
             FROM public.rapport_disponibilite('2001-07-01', '2001-07-31') WHERE section = 'Synthèse'),
  'disponibilite : non visible, jamais 0');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
