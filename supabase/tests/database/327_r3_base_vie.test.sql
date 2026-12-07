-- Tests R3 du recentrage (D-280, migration 20270119090000_r3_journee_shift_base_vie) :
-- pointages de base vie (sortie autorisee par le serveur, retour pointe, trois
-- horloges), etat operationnel (camion sorti sans retour jamais disponible,
-- meme a la cloture), exceptions du poste attribuees et reprisees, ouverture
-- du poste par le chef de poste, preparation en neuf compteurs.
-- Jeu isole (site, shift, engins, chauffeurs, comptes, droits) ; fuseau UTC ;
-- tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SET LOCAL TimeZone = 'UTC';

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END,
           true);
$$;
CREATE FUNCTION pg_temp.fiche_pp(p_driver text, p_autres jsonb) RETURNS jsonb
LANGUAGE sql AS $$
  SELECT jsonb_build_object(
    'driver_id', p_driver, 'date_poste', current_date, 'shift_id', '00000000-0000-4000-9000-000000327e01',
    'effectue_le', now() - interval '2 hours',
    'epi_casque', true, 'epi_chaussures', true, 'epi_haute_visibilite', true, 'epi_radio', true,
    'alcoolemie', 'realise_negatif', 'alcoolemie_resultat', '0,00', 'stupefiants', 'non_requis',
    'fatigue', false, 'somnolence', false, 'vigilance_alteree', false, 'medicaments_vigilance', false,
    'decision', 'apte') || p_autres;
$$;

SELECT plan(41);

SELECT pg_temp.se_connecter(NULL);
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'controle_depart_exige';
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'pneu_blocage_affectation_actif';
DELETE FROM public.settings WHERE key = 'prise_poste_hse_exigee';
UPDATE public.points_controle_depart SET actif = false;
DELETE FROM public.habilitations_requises;

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-9000-000000327a01', 'Site R3 A (test)', 'mine');
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-9000-000000327e01', 'test_r3_a', 'Shift A R3', '06:00', '18:00', 327),
  ('00000000-0000-4000-9000-000000327e02', 'test_r3_b', 'Shift B R3', '18:00', '06:00', 328);
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000327b01', 'TEST-R3-B01', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000327a01'),
  ('00000000-0000-4000-9000-000000327b02', 'TEST-R3-B02', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000327a01'),
  ('00000000-0000-4000-9000-000000327b03', 'TEST-R3-B03', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000327a01'),
  ('00000000-0000-4000-9000-000000327b04', 'TEST-R3-L01', 'Test', 0, 'loader', 'active', '00000000-0000-4000-9000-000000327a01');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-9000-000000327c01', 'chef.poste.r3@exemple.invalid'),
  ('00000000-0000-4000-9000-000000327c02', 'director.r3@exemple.invalid'),
  ('00000000-0000-4000-9000-000000327c03', 'sans.droit.r3@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000327c01', 'operations_manager', 'Chef de poste R3 (test)', 'active', '00000000-0000-4000-9000-000000327a01'),
  ('00000000-0000-4000-9000-000000327c02', 'director', 'Directeur R3 (test)', 'active', NULL),
  ('00000000-0000-4000-9000-000000327c03', 'driver', 'Sans droit R3 (test)', 'active', '00000000-0000-4000-9000-000000327a01')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-9000-000000327c01', 'trips', 'ecriture'),
  ('00000000-0000-4000-9000-000000327c01', 'planning', 'ecriture'),
  ('00000000-0000-4000-9000-000000327c01', 'hse', 'ecriture'),
  ('00000000-0000-4000-9000-000000327c02', 'trips', 'ecriture'),
  ('00000000-0000-4000-9000-000000327c02', 'planning', 'ecriture'),
  ('00000000-0000-4000-9000-000000327c03', 'trips', 'aucun'),
  ('00000000-0000-4000-9000-000000327c03', 'planning', 'aucun')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id) VALUES
  ('00000000-0000-4000-9000-000000327d01', 'Chauffeur R3 un', 'TEST-R3-P1', 'C', '2099-01-01', '2020-01-01', '00000000-0000-4000-9000-000000327a01'),
  ('00000000-0000-4000-9000-000000327d02', 'Chauffeur R3 deux', 'TEST-R3-P2', 'C', '2099-01-01', '2020-01-01', '00000000-0000-4000-9000-000000327a01');
INSERT INTO public.trips (id, reference, planned_date, shift_id, vehicle_id, driver_id, departure_site_id, etat) VALUES
  ('00000000-0000-4000-9000-000000327601', 'TEST-R3-T01', current_date, '00000000-0000-4000-9000-000000327e01',
   '00000000-0000-4000-9000-000000327b03', '00000000-0000-4000-9000-000000327d02', '00000000-0000-4000-9000-000000327a01', 'ASSIGNED');
INSERT INTO public.immobilisations (vehicle_id, debut, cause, imputation, description, statut, declare_par) VALUES
  ('00000000-0000-4000-9000-000000327b02', now() - interval '2 hours', 'panne', 'loueur',
   'Immobilisation de test R3', 'ouverte', '00000000-0000-4000-9000-000000327c01');

-- 1. Sortie de base vie : autorisee par le chef du poste ouvert (kit 07) ;
--    sans voyage affecte, tracee en exception attribuee au chef.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000327c01');
SELECT throws_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000327b01', 'sortie', now() - interval '1 hour')$$,
  '22023', 'Sortie refusee : aucun poste ouvert sur le site (autorisation du chef de poste requise)',
  'sortie sans poste ouvert : refusee (autorisation du chef de poste)');
SELECT lives_ok($$SELECT public.ouvrir_poste(current_date, '00000000-0000-4000-9000-000000327e01', '00000000-0000-4000-9000-000000327a01')$$,
  'le chef de poste ouvre son poste');
SELECT isnt(public.pointer_base_vie('00000000-0000-4000-9000-000000327b01', 'sortie', now() - interval '1 hour'), NULL,
  'sortie de base vie enregistree');
SELECT is((SELECT p.autorise_par::text || ' / ' || e.attribue_a::text
             FROM public.pointages_base_vie p
             JOIN public.exceptions_poste e ON e.vehicle_id = p.vehicle_id AND e.categorie = 'sortie_sans_voyage'
            WHERE p.vehicle_id = '00000000-0000-4000-9000-000000327b01' AND p.type = 'sortie' LIMIT 1),
  '00000000-0000-4000-9000-000000327c01 / 00000000-0000-4000-9000-000000327c01',
  'sortie autorisee par le chef du poste ; sans voyage affecte : exception attribuee au chef');

-- 2-3. Gardes de sortie.
SELECT throws_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000327b01', 'sortie', now())$$,
  '22023', NULL, 'seconde sortie : refusee tant que la sortie ouverte n''a pas son retour');
SELECT throws_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000327b02', 'sortie', now())$$,
  '22023', 'Sortie refusee : engin immobilise', 'sortie d''un engin immobilise : refusee');

-- 4. Etat operationnel : sorti de base vie, jamais disponible tant que le retour manque.
SELECT is((public.etat_operationnel_calcule('00000000-0000-4000-9000-000000327b01')).etat, 'sorti_base_vie',
  'camion sorti : etat sorti_base_vie (pas disponible)');

-- 5-6. Gardes de retour.
SELECT throws_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000327b03', 'retour', now())$$,
  '22023', 'Retour refuse : aucune sortie de base vie ouverte pour cet engin', 'retour sans sortie ouverte : refuse');
SELECT throws_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000327b01', 'retour', now() - interval '3 hours')$$,
  '22023', NULL, 'retour antidate avant la sortie : refuse');

-- 7. Retour avec heure d'appareil ecartee : accepte mais signale.
SELECT lives_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000327b01', 'retour', now() - interval '5 minutes',
  p_appareil_le => now() - interval '35 minutes')$$, 'retour pointe');
SELECT is((SELECT horloge_ecartee FROM public.pointages_base_vie WHERE type = 'retour' LIMIT 1), true,
  'ecart d''horloge de plus de 10 minutes : signale (horloge_ecartee)');

-- 8. Le retour rouvre l'etat disponible (aucun voyage affecte a ce camion).
SELECT is((public.etat_operationnel_calcule('00000000-0000-4000-9000-000000327b01')).etat, 'disponible',
  'camion revenu (sans voyage) : disponible a nouveau');
SELECT throws_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000327b01', 'sortie', now() - interval '3 hours')$$,
  '22023', NULL, 'sortie antidatee avant le dernier retour de l''engin : refusee');

-- 9. Heure reelle dans le futur : refusee.
SELECT throws_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000327b01', 'sortie', now() + interval '1 hour')$$,
  '22023', 'Heure reelle du pointage requise, pas dans le futur', 'pointage dans le futur : refuse');

-- 10. Inaptitude du chauffeur du voyage affecte : sortie refusee.
SELECT lives_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche_pp('00000000-0000-4000-9000-000000327d02',
  jsonb_build_object('decision', 'inapte', 'motif_inaptitude', 'Alcootest positif constate au poste')))$$,
  'inaptitude du chauffeur R3 deux enregistree');
SELECT throws_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000327b03', 'sortie', now())$$,
  '22023', 'Sortie refusee : chauffeur du voyage affecte inapte (prise de poste HSE)',
  'sortie avec chauffeur inapte sur le voyage affecte : refusee');

-- 11-12. Append-only et droits.
SELECT throws_ok($$UPDATE public.pointages_base_vie SET note = 'modifie'$$,
  '42501', NULL, 'modification d''un pointage : refusee (append-only)');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000327c03');
-- La session pgTAP est proprietaire des tables : sous le role authenticated seulement,
-- la RLS s'applique (convention des tests 01, 05).
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.pointages_base_vie), 0, 'sans droit : aucun pointage lisible');
SELECT throws_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000327b01', 'sortie', now())$$,
  '42501', NULL, 'sans droit d''ecriture exploitation : pointage refuse');
RESET ROLE;

-- 13. Preparation du poste avant composition (site entier).
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000327c01');
SELECT is(((public.preparer_poste(current_date, '00000000-0000-4000-9000-000000327e01', '00000000-0000-4000-9000-000000327a01'))->>'chauffeurs_inaptes')::int, 1,
  'preparation : un chauffeur inapte compte');
SELECT is(((public.preparer_poste(current_date, '00000000-0000-4000-9000-000000327e01', '00000000-0000-4000-9000-000000327a01'))->>'chauffeurs_en_attente')::int, 1,
  'preparation : un chauffeur en attente (pas de prise de poste) compte');
SELECT is(((public.preparer_poste(current_date, '00000000-0000-4000-9000-000000327e01', '00000000-0000-4000-9000-000000327a01'))->>'camions_a_verifier')::int, 2,
  'preparation : deux camions a verifier (sans controle du jour) compte');
SELECT is(((public.preparer_poste(current_date, '00000000-0000-4000-9000-000000327e01', '00000000-0000-4000-9000-000000327a01'))->>'camions_immobilises')::int, 1,
  'preparation : un camion immobilise compte');
SELECT is(((public.preparer_poste(current_date, '00000000-0000-4000-9000-000000327e01', '00000000-0000-4000-9000-000000327a01'))->>'engins_disponibles')::int, 1,
  'preparation : une chargeuse disponible compte');
SELECT is(((public.preparer_poste(current_date, '00000000-0000-4000-9000-000000327e01', '00000000-0000-4000-9000-000000327a01'))->>'deja_affectes')::int, 1,
  'preparation : un camion deja affecte compte');

-- 14. Ouverture (poste A ouvert a l'etape 1) : designer un tiers est refuse au chef.
SELECT throws_ok($$SELECT public.ouvrir_poste(current_date, '00000000-0000-4000-9000-000000327e02', '00000000-0000-4000-9000-000000327a01',
  '00000000-0000-4000-9000-000000327c02')$$,
  '42501', NULL, 'designation d''un tiers par le chef de poste : refusee');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000327c02');
SELECT lives_ok($$SELECT public.ouvrir_poste(current_date, '00000000-0000-4000-9000-000000327e02', '00000000-0000-4000-9000-000000327a01',
  '00000000-0000-4000-9000-000000327c01')$$, 'la direction designe le chef de poste du shift B');

-- 15. Equipe et cloture : le camion re-sorti sans retour reste en exception.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000327c01');
SELECT lives_ok($$INSERT INTO public.postes_equipe (poste_id, vehicle_id, present)
  VALUES ((SELECT id FROM public.postes WHERE date_poste = current_date AND shift_id = '00000000-0000-4000-9000-000000327e01'
             AND site_id = '00000000-0000-4000-9000-000000327a01'), '00000000-0000-4000-9000-000000327b01', true)$$,
  'equipe du poste pointee (benne presente)');
SELECT lives_ok($$INSERT INTO public.postes_equipe (poste_id, driver_id, present)
  VALUES ((SELECT id FROM public.postes WHERE date_poste = current_date AND shift_id = '00000000-0000-4000-9000-000000327e01'
             AND site_id = '00000000-0000-4000-9000-000000327a01'), '00000000-0000-4000-9000-000000327d01', true)$$,
  'chauffeur du poste pointe');
SELECT lives_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000327b01', 'sortie', now() - interval '2 minutes',
  p_poste_id => (SELECT id FROM public.postes WHERE date_poste = current_date AND shift_id = '00000000-0000-4000-9000-000000327e01'
                  AND site_id = '00000000-0000-4000-9000-000000327a01'))$$,
  'seconde sortie du camion pour le poste');
SELECT is(((public.cloturer_shift((SELECT id FROM public.postes WHERE date_poste = current_date AND shift_id = '00000000-0000-4000-9000-000000327e01'
             AND site_id = '00000000-0000-4000-9000-000000327a01'),
  'Passation de test : camion 01 sorti sans retour, voyage T01 non termine', NULL, 'Voyage T01 reporte au shift suivant'))->>'camions_non_revenus')::int, 1,
  'bilan de cloture : un camion non revenu compte');
SELECT is((SELECT count(*)::int FROM public.exceptions_poste WHERE categorie = 'non_retour'), 1,
  'cloture : une exception non_retour creee');
SELECT is((SELECT attribue_a FROM public.exceptions_poste WHERE categorie = 'non_retour' LIMIT 1),
  '00000000-0000-4000-9000-000000327c01'::uuid, 'exception attribuee au responsable du poste');
SELECT is((public.etat_operationnel_calcule('00000000-0000-4000-9000-000000327b01')).etat, 'sorti_base_vie',
  'verification 5 : la cloture ne declare pas le camion revenu (etat sorti_base_vie)');

-- 16. Resolution encadree.
SELECT throws_ok($$SELECT public.resoudre_exception((SELECT id FROM public.exceptions_poste WHERE categorie = 'non_retour'), 'ok')$$,
  '22023', 'Note de resolution requise (5 caracteres au moins)', 'resolution sans note suffisante : refusee');
SELECT lives_ok($$SELECT public.resoudre_exception((SELECT id FROM public.exceptions_poste WHERE categorie = 'non_retour'),
  'Camion retrouve au depot, chauffeur de garde confirme le retour')$$, 'resolution avec note : acceptee');

-- 17. Reprise : le poste du shift suivant du meme jour reprend les exceptions ouvertes
--     (une nouvelle exception manuelle sert au test).
SELECT lives_ok($$SELECT public.signaler_exception(
  (SELECT id FROM public.postes WHERE date_poste = current_date AND shift_id = '00000000-0000-4000-9000-000000327e01'
     AND site_id = '00000000-0000-4000-9000-000000327a01'),
  'anomalie', 'Pneu avant gauche usure anormale signalee au chef', p_vehicle => '00000000-0000-4000-9000-000000327b01'::uuid)$$,
  'exception manuelle signalee');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000327c02');
SELECT lives_ok($$SELECT public.ouvrir_poste(current_date + 1, '00000000-0000-4000-9000-000000327e01', '00000000-0000-4000-9000-000000327a01')$$,
  'poste du lendemain ouvert par la direction');
SELECT is((SELECT string_agg(categorie, ',' ORDER BY categorie) FROM public.exceptions_poste WHERE statut = 'reprise'
             AND reprise_dans_poste = (SELECT id FROM public.postes WHERE date_poste = current_date + 1
                                        AND shift_id = '00000000-0000-4000-9000-000000327e01'
                                        AND site_id = '00000000-0000-4000-9000-000000327a01')),
  'anomalie,sortie_sans_voyage,sortie_sans_voyage',
  'reprise structuree : les exceptions non resolues du poste clos suivent le poste suivant (la resolue reste)');

-- 18. Restrictions des exceptions.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000327c03');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.signaler_exception(
  (SELECT id FROM public.postes WHERE date_poste = current_date + 1 AND shift_id = '00000000-0000-4000-9000-000000327e01'
     AND site_id = '00000000-0000-4000-9000-000000327a01'),
  'autre', 'Tentative sans droit quelconque', p_vehicle => '00000000-0000-4000-9000-000000327b01'::uuid)$$,
  '42501', NULL, 'exception sans droit : refusee');
SELECT is((SELECT count(*)::int FROM public.exceptions_poste), 0, 'sans droit : aucune exception lisible');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
