-- Tests (D-160, D-161) : centre de controle (migrations 20261203120000_centre_controle
-- et 20261205090000_centre_controle_decisions).
-- Ouverture des dossiers (evenement, alerte), regles, perimetre, capacites,
-- cycle complet (qualification, acquittement, affectation, action metier,
-- resolution, validation, cloture), separation, motifs obligatoires,
-- notifications (anti-doublon, rappel, escalade, canaux), immuabilite,
-- mes_validations ; decisions D-161 (delais, validation par un tiers, courriel
-- critique, eleve et escalade, expediteur, resoudre_alerte). Independant des
-- comptes reels de la base : seules les notifications des comptes du test
-- sont comptees, la direction est un compte du test. Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(54);
CREATE TEMP TABLE comptes_test (id uuid PRIMARY KEY);
INSERT INTO comptes_test SELECT ('00000000-0000-4000-d160-00000000000' || i)::uuid FROM generate_series(1, 6) i;

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.headers', '{}', true),
         set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO authenticated;

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d160-000000000001', 'centre.d160@exemple.invalid'),
  ('00000000-0000-4000-d160-000000000002', 'centre2.d160@exemple.invalid'),
  ('00000000-0000-4000-d160-000000000003', 'maintenance.d160@exemple.invalid'),
  ('00000000-0000-4000-d160-000000000004', 'centre.s2.d160@exemple.invalid'),
  ('00000000-0000-4000-d160-000000000005', 'admin.d160@exemple.invalid'),
  ('00000000-0000-4000-d160-000000000006', 'direction.d160@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d160-0000000000a1', 'Mine S1 D160', 'mine'),
  ('00000000-0000-4000-d160-0000000000a2', 'Mine S2 D160', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d160-000000000001', 'operations_manager', 'Centre D160', 'active', '00000000-0000-4000-d160-0000000000a1'),
  ('00000000-0000-4000-d160-000000000002', 'operations_manager', 'Centre deux D160', 'active', '00000000-0000-4000-d160-0000000000a1'),
  ('00000000-0000-4000-d160-000000000003', 'maintenance_chief', 'Maintenance D160', 'active', '00000000-0000-4000-d160-0000000000a1'),
  ('00000000-0000-4000-d160-000000000004', 'operations_manager', 'Centre S2 D160', 'active', '00000000-0000-4000-d160-0000000000a2'),
  ('00000000-0000-4000-d160-000000000005', 'admin', 'Admin D160', 'active', NULL),
  ('00000000-0000-4000-d160-000000000006', 'director', 'Direction D160', 'active', '00000000-0000-4000-d160-0000000000a1')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id, full_name = EXCLUDED.full_name;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d160-0000000000b1', 'TEST-D160-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d160-0000000000a1');

-- Evenements terrain (comme une declaration de tablette) : panne et accident.
INSERT INTO public.evenements_operationnels (id, type, source, gravite, module, vehicle_id, site_id, description, capture_le, emetteur, statut) VALUES
  ('00000000-0000-4000-d160-0000000000e1', 'panne', 'chauffeur', 'elevee', 'maintenance', '00000000-0000-4000-d160-0000000000b1',
   '00000000-0000-4000-d160-0000000000a1', 'Moteur coupe', now() - interval '10 minutes', 'systeme', 'a_qualifier'),
  ('00000000-0000-4000-d160-0000000000e2', 'accident', 'chauffeur', 'critique', 'trips', '00000000-0000-4000-d160-0000000000b1',
   '00000000-0000-4000-d160-0000000000a1', 'Accrochage', now() - interval '5 minutes', 'systeme', 'a_qualifier'),
  ('00000000-0000-4000-d160-0000000000e3', 'anomalie', 'chauffeur', 'moyenne', 'trips', '00000000-0000-4000-d160-0000000000b1',
   '00000000-0000-4000-d160-0000000000a1', 'Doute', now() - interval '5 minutes', 'systeme', 'a_qualifier'),
  ('00000000-0000-4000-d160-0000000000e4', 'pause_debut', 'chauffeur', 'information', 'trips', '00000000-0000-4000-d160-0000000000b1',
   '00000000-0000-4000-d160-0000000000a1', NULL, now() - interval '5 minutes', 'systeme', 'non_requise');
SELECT set_config('t.d1', (SELECT id::text FROM public.dossiers_controle WHERE evenement_id = '00000000-0000-4000-d160-0000000000e1'), true);
SELECT set_config('t.d2', (SELECT id::text FROM public.dossiers_controle WHERE evenement_id = '00000000-0000-4000-d160-0000000000e2'), true);
SELECT set_config('t.d3', (SELECT id::text FROM public.dossiers_controle WHERE evenement_id = '00000000-0000-4000-d160-0000000000e3'), true);

-- 1. Socle ------------------------------------------------------------------------------------
SELECT ok((SELECT bool_and(relrowsecurity) FROM pg_class WHERE oid IN ('public.dossiers_controle'::regclass, 'public.dossiers_controle_journal'::regclass,
            'public.dossiers_controle_objets'::regclass, 'public.regles_controle'::regclass, 'public.notifications_sortie'::regclass,
            'public.canaux_notification'::regclass, 'public.centre_controle_capacites'::regclass)),
  'RLS active sur les tables du centre');
SELECT ok(NOT has_table_privilege('authenticated', 'public.dossiers_controle', 'INSERT')
          AND NOT has_table_privilege('authenticated', 'public.dossiers_controle', 'UPDATE')
          AND NOT has_table_privilege('authenticated', 'public.regles_controle', 'UPDATE')
          AND NOT has_table_privilege('anon', 'public.v_file_controle', 'SELECT')
          AND NOT has_function_privilege('authenticated', 'public.verifier_delais_controle(timestamptz)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.qualifier_dossier(uuid, text, text)', 'EXECUTE'),
  'aucune ecriture directe ; verification periodique reservee au service');
SELECT ok((SELECT priorite = 'critique' AND NOT a_confirmer AND decision = 'D-161' AND delai_prise_en_charge_minutes = 15
                    AND escalade_roles = ARRAY['director'] AND escalade_delai_minutes = 15 AND separation_resolution_validation
             FROM public.regles_controle WHERE code = 'accident')
          AND (SELECT priorite = 'elevee' FROM public.regles_controle WHERE code = 'immobilisation_anormale')
          AND (SELECT priorite = 'moyenne' FROM public.regles_controle WHERE code = 'arret_prolonge')
          AND (SELECT priorite = 'information' AND NOT ouvrir_dossier FROM public.regles_controle WHERE code = 'reprise_gps')
          AND EXISTS (SELECT 1 FROM public.regles_controle WHERE type_evenement = 'sortie_zone_sensible' AND source = 'georeperage'),
  'regles par defaut CDC 11.3 confirmees (D-161), types geographiques prevus');
SELECT ok((SELECT string_agg(priorite || ':' || coalesce(delai_prise_en_charge_minutes::text, '-') || ':' || validation_tiers || ':' || courriel, ' ' ORDER BY priorite)
             FROM public.centre_controle_priorites) = 'critique:15:true:true elevee:30:true:true information:-:false:false moyenne:60:false:false'
          AND (SELECT NOT validation_requise AND delai_prise_en_charge_minutes = 60 FROM public.regles_controle WHERE code = 'arret_prolonge')
          AND NOT EXISTS (SELECT 1 FROM public.centre_controle_capacites WHERE a_confirmer)
          AND (SELECT actif FROM public.canaux_notification WHERE canal = 'courriel'),
  'D-161 : delais 15/30/60, validation par un tiers critique et elevee, courriel critique et eleve, capacites confirmees, courriel actif');

-- 2. Ouverture ------------------------------------------------------------------------------------
SELECT ok((SELECT etat = 'a_qualifier' AND priorite = 'elevee' AND validation_requise AND separation_requise AND echeance_prise_en_charge IS NOT NULL
             FROM public.dossiers_controle WHERE id = current_setting('t.d1')::uuid),
  'panne : dossier a qualifier, priorite elevee, validation et separation, echeance');
SELECT is((SELECT priorite FROM public.dossiers_controle WHERE id = current_setting('t.d2')::uuid), 'critique', 'accident : priorite critique');
SELECT is((SELECT count(*)::int FROM public.dossiers_controle WHERE evenement_id = '00000000-0000-4000-d160-0000000000e4'), 0,
  'information sans qualification : pas de dossier (regle)');
SELECT is((SELECT count(*)::int FROM public.notifications WHERE reference_id = current_setting('t.d1')::uuid AND niveau = 'initiale'
             AND user_id IN (SELECT id FROM comptes_test)), 3,
  'ouverture notifiee aux roles de la regle dans le perimetre (2 centre, 1 maintenance ; S2 exclu)');
SELECT is(public.centre_notifier(current_setting('t.d1')::uuid, ARRAY['00000000-0000-4000-d160-000000000001'::uuid],
  'dossier:' || current_setting('t.d1') || ':ouverture', 'initiale', 'x', 'y'), 0, 'anti-doublon par cle');

-- 3. Perimetre et capacites ---------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d160-000000000004');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.v_file_controle WHERE id = current_setting('t.d1')::uuid), 0, 'autre site : dossier invisible');
SELECT throws_ok($$SELECT public.qualifier_dossier(current_setting('t.d1')::uuid)$$, 'P0002', NULL, 'autre site : introuvable sans le reveler');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d160-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.qualifier_dossier(current_setting('t.d1')::uuid)$$, '42501', NULL, 'maintenance : pas de qualification');
RESET ROLE;

-- 4. Qualification, rejet, doublon ---------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d160-000000000001');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.v_file_controle WHERE id = current_setting('t.d1')::uuid), 1, 'centre du site : dossier visible');
SELECT lives_ok($$SELECT public.qualifier_dossier(current_setting('t.d1')::uuid, NULL, 'Panne confirmee')$$, 'qualification');
SELECT throws_ok($$SELECT public.rejeter_dossier(current_setting('t.d3')::uuid, 'non')$$, '22023', NULL, 'rejet sans motif suffisant refuse');
SELECT lives_ok($$SELECT public.marquer_doublon_dossier(current_setting('t.d3')::uuid, current_setting('t.d1')::uuid, 'meme panne')$$, 'doublon');
SELECT throws_ok($$SELECT public.cloturer_dossier_sans_action(current_setting('t.d1')::uuid, '')$$, '22023', NULL, 'cloture sans action : motif obligatoire');
RESET ROLE;
SELECT ok((SELECT etat = 'ouvert' FROM public.dossiers_controle WHERE id = current_setting('t.d1')::uuid)
          AND (SELECT statut = 'qualifie' FROM public.evenements_operationnels WHERE id = '00000000-0000-4000-d160-0000000000e1'),
  'dossier ouvert, evenement qualifie');
SELECT ok((SELECT etat = 'rejete' FROM public.dossiers_controle WHERE id = current_setting('t.d3')::uuid)
          AND (SELECT statut = 'doublon' AND doublon_de = '00000000-0000-4000-d160-0000000000e1' FROM public.evenements_operationnels WHERE id = '00000000-0000-4000-d160-0000000000e3'),
  'doublon : dossier rejete, evenement doublon de l''original');

-- 5. Rappel et escalade -----------------------------------------------------------------------------
SELECT pg_temp.se_connecter(NULL);
UPDATE public.dossiers_controle SET echeance_prise_en_charge = now() - interval '1 minute' WHERE id = current_setting('t.d1')::uuid;
SELECT public.verifier_delais_controle(now());
SELECT is((SELECT escalade_niveau FROM public.dossiers_controle WHERE id = current_setting('t.d1')::uuid)::int, 1, 'delai depasse : rappel');
SELECT public.verifier_delais_controle(now() + interval '2 hours');
SELECT is((SELECT escalade_niveau FROM public.dossiers_controle WHERE id = current_setting('t.d1')::uuid)::int, 2, 'puis escalade apres le delai d''escalade');
SELECT ok((SELECT count(*) = 3 FROM public.notifications WHERE reference_id = current_setting('t.d1')::uuid AND niveau = 'rappel'
             AND user_id IN (SELECT id FROM comptes_test))
          AND (SELECT array_agg(user_id) FROM public.notifications WHERE reference_id = current_setting('t.d1')::uuid AND niveau = 'escalade'
                 AND user_id IN (SELECT id FROM comptes_test)) = ARRAY['00000000-0000-4000-d160-000000000006'::uuid],
  'rappel aux destinataires de la regle ; escalade a la direction (compte directeur du test)');
SELECT ok(EXISTS (SELECT 1 FROM public.notifications_sortie s JOIN public.notifications n ON n.id = s.notification_id
                   WHERE n.reference_id = current_setting('t.d1')::uuid AND n.niveau = 'escalade' AND s.user_id = '00000000-0000-4000-d160-000000000006'
                     AND s.corps LIKE '%https://sigtb.infranetgn.com/#/alerts/' || current_setting('t.d1') || '%'),
  'escalade : courriel prepare pour la direction, avec le lien du dossier');
SELECT public.verifier_delais_controle(now() + interval '3 hours');
SELECT is((SELECT count(*)::int FROM public.dossiers_controle_journal WHERE dossier_id = current_setting('t.d1')::uuid AND action IN ('rappel', 'escalade')), 2,
  'pas de relance en double');

-- 6. Affectation, action metier, resolution, validation --------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d160-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.affecter_dossier(current_setting('t.d1')::uuid, NULL, NULL)$$, '22023', NULL, 'affectation : personne ou role requis');
SELECT lives_ok($$SELECT public.affecter_dossier(current_setting('t.d1')::uuid, '00000000-0000-4000-d160-000000000003', NULL, 'Diagnostic')$$, 'affectation a la maintenance');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d160-000000000003');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.mes_validations() WHERE objet_id = current_setting('t.d1')::uuid AND objet = 'Dossier affecté à traiter'), 1,
  'mes validations : dossier affecte');
SELECT lives_ok($$SELECT public.executer_action_dossier(current_setting('t.d1')::uuid, 'immobilisation',
  '{"cause": "panne", "imputation": "loueur", "description": "Panne moteur"}'::jsonb)$$, 'immobilisation declaree depuis le dossier');
SELECT lives_ok($$SELECT public.resoudre_dossier(current_setting('t.d1')::uuid, 'Immobilisation declaree, loueur prevenu')$$, 'resolution');
SELECT throws_ok($$SELECT public.valider_dossier(current_setting('t.d1')::uuid)$$, '42501', NULL, 'maintenance : pas de validation');
RESET ROLE;
SELECT ok((SELECT objet_type = 'immobilisation' AND objet_id IS NOT NULL FROM public.evenements_operationnels WHERE id = '00000000-0000-4000-d160-0000000000e1')
          AND EXISTS (SELECT 1 FROM public.dossiers_controle_objets o JOIN public.immobilisations i ON i.id = o.objet_id
                       WHERE o.dossier_id = current_setting('t.d1')::uuid AND i.vehicle_id = '00000000-0000-4000-d160-0000000000b1'),
  'objet cree par la fonction existante, lien sur le dossier et sur l''evenement');
SELECT pg_temp.se_connecter('00000000-0000-4000-d160-000000000001');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.valider_dossier(current_setting('t.d1')::uuid, 'Vu')$$, 'validation par le centre');
-- Separation : le centre resout l'accident puis ne peut pas le valider.
SELECT lives_ok($$SELECT public.qualifier_dossier(current_setting('t.d2')::uuid); SELECT public.acquitter_dossier(current_setting('t.d2')::uuid);
  SELECT public.resoudre_dossier(current_setting('t.d2')::uuid, 'Constat fait sur place')$$, 'accident qualifie, acquitte, resolu');
SELECT throws_ok($$SELECT public.valider_dossier(current_setting('t.d2')::uuid)$$, '42501', NULL, 'separation : celui qui resout ne valide pas');
RESET ROLE;

-- 7. Immuabilite --------------------------------------------------------------------------------------
SELECT throws_ok($$UPDATE public.dossiers_controle SET titre = 'x' WHERE id = current_setting('t.d1')::uuid$$, '42501', NULL, 'dossier clos immuable');
SELECT throws_ok($$DELETE FROM public.dossiers_controle_journal WHERE dossier_id = current_setting('t.d1')::uuid$$, '42501', NULL, 'journal append-only');

-- 8. Alerte D-068 et canaux ------------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d160-000000000005');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_canal_notification('sms', true)$$, '22023', NULL, 'SMS non activable');
SELECT lives_ok($$SELECT public.definir_canal_notification('courriel', true)$$, 'courriel activable par l''administrateur');
RESET ROLE;
INSERT INTO public.alerts (id, alert_type, regle, severity, title, message, reference_type, reference_id, vehicle_id, site_id, module, status)
VALUES ('00000000-0000-4000-d160-0000000000f1', 'immobilisation_longue', 'immobilisation_longue', 'warning', 'Immobilisation longue TEST-D160', 'Test',
  'immobilisation', '00000000-0000-4000-d160-0000000000f9', '00000000-0000-4000-d160-0000000000b1', '00000000-0000-4000-d160-0000000000a1', 'maintenance', 'active');
SELECT ok((SELECT priorite = 'elevee' AND etat = 'ouvert' FROM public.dossiers_controle WHERE alerte_id = '00000000-0000-4000-d160-0000000000f1')
          AND EXISTS (SELECT 1 FROM public.notifications_sortie s JOIN public.notifications n ON n.id = s.notification_id
                       WHERE n.reference_id = (SELECT id FROM public.dossiers_controle WHERE alerte_id = '00000000-0000-4000-d160-0000000000f1')),
  'alerte : dossier priorite elevee (immobilisation anormale) ; courriel actif : sortie preparee');
SELECT pg_temp.se_connecter('00000000-0000-4000-d160-000000000005');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.cloturer_dossier_sans_action((SELECT id FROM public.dossiers_controle WHERE alerte_id = '00000000-0000-4000-d160-0000000000f1'),
  'Immobilisation deja suivie par la maintenance')$$, 'cloture sans action motivee');
RESET ROLE;
SELECT ok((SELECT status = 'resolved' AND motif_resolution LIKE 'Cloture sans action%' FROM public.alerts WHERE id = '00000000-0000-4000-d160-0000000000f1'),
  'alerte resolue avec le motif, jamais effacee');

-- 9. D-161 : courriel selon la priorite, expediteur, resoudre_alerte -------------------------------------
SELECT ok(EXISTS (SELECT 1 FROM public.notifications_sortie s JOIN public.notifications n ON n.id = s.notification_id
                   WHERE n.reference_id = current_setting('t.d1')::uuid AND n.niveau = 'initiale')
          AND NOT EXISTS (SELECT 1 FROM public.notifications_sortie s JOIN public.notifications n ON n.id = s.notification_id
                           WHERE n.reference_id = current_setting('t.d3')::uuid),
  'courriel : dossier eleve oui, dossier moyen non (application seulement)');
SELECT ok(NOT has_function_privilege('authenticated', 'public.courriels_a_envoyer(integer)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.marquer_courriel(uuid, boolean, text)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.courriels_a_envoyer(integer)', 'EXECUTE')
          AND has_function_privilege('service_role', 'public.courriels_a_envoyer(integer)', 'EXECUTE'),
  'expediteur : fonctions reservees au service');
SELECT pg_temp.se_connecter(NULL);
CREATE TEMP TABLE pris AS SELECT * FROM public.courriels_a_envoyer(100);
SELECT ok(EXISTS (SELECT 1 FROM pris p JOIN public.notifications_sortie s ON s.id = p.sortie_id JOIN public.notifications n ON n.id = s.notification_id
                   WHERE n.reference_id = current_setting('t.d1')::uuid AND n.niveau = 'escalade'
                     AND p.destinataire = 'direction.d160@exemple.invalid' AND p.tentative = 1 AND p.texte LIKE '%/#/alerts/%'),
  'reservation : adresse du compte, objet, texte avec lien, premier essai');
SELECT is((SELECT count(*)::int FROM public.courriels_a_envoyer(100) c WHERE c.sortie_id IN (SELECT sortie_id FROM pris)), 0,
  'ligne reservee : jamais rendue deux fois (une notification, un courriel)');
SELECT set_config('t.s1', (SELECT p.sortie_id::text FROM pris p WHERE p.destinataire = 'direction.d160@exemple.invalid' LIMIT 1), true);
SELECT set_config('t.s2', (SELECT p.sortie_id::text FROM pris p WHERE p.destinataire LIKE '%.d160@exemple.invalid' AND p.sortie_id::text <> current_setting('t.s1') LIMIT 1), true);
SELECT is(public.marquer_courriel(current_setting('t.s1')::uuid, true), 'envoye', 'envoi marque');
SELECT throws_ok($$SELECT public.marquer_courriel(current_setting('t.s1')::uuid, true)$$, '22023', NULL, 'ligne envoyee : plus de compte rendu');
SELECT is(public.marquer_courriel(current_setting('t.s2')::uuid, false, E'SMTP 451\nessai'), 'echec', 'echec marque');
SELECT is((SELECT statut || ' ' || (prochain_essai_le > now())::text || ' ' || (verrouille_jusqua IS NULL)::text || ' ' || erreur
             FROM public.notifications_sortie WHERE id = current_setting('t.s2')::uuid),
  'echec true true SMTP 451 essai', 'echec : reprise differee, erreur sur une ligne');
-- resoudre_alerte (D-068) sur un dossier eleve : resolu, a valider par un tiers.
INSERT INTO public.alerts (id, alert_type, regle, severity, title, message, reference_type, reference_id, vehicle_id, site_id, module, status)
VALUES ('00000000-0000-4000-d160-0000000000f2', 'immobilisation_longue', 'immobilisation_longue', 'warning', 'Immobilisation longue TEST-D160 bis', 'Test',
  'immobilisation', '00000000-0000-4000-d160-0000000000f8', '00000000-0000-4000-d160-0000000000b1', '00000000-0000-4000-d160-0000000000a1', 'trips', 'active');
SELECT pg_temp.se_connecter('00000000-0000-4000-d160-000000000005');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.resoudre_alerte('00000000-0000-4000-d160-0000000000f2', 'Camion repare par le loueur')$$, 'resoudre_alerte sur dossier eleve');
SELECT throws_ok($$SELECT public.valider_dossier((SELECT id FROM public.dossiers_controle WHERE alerte_id = '00000000-0000-4000-d160-0000000000f2'))$$,
  '42501', NULL, 'celui qui resout l''alerte ne valide pas');
RESET ROLE;
SELECT ok((SELECT etat = 'resolu' AND resolu_par = '00000000-0000-4000-d160-000000000005' FROM public.dossiers_controle WHERE alerte_id = '00000000-0000-4000-d160-0000000000f2')
          AND (SELECT status = 'acknowledged' FROM public.alerts WHERE id = '00000000-0000-4000-d160-0000000000f2'),
  'dossier resolu, a valider ; alerte non resolue avant validation');
SELECT pg_temp.se_connecter('00000000-0000-4000-d160-000000000001');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.valider_dossier((SELECT id FROM public.dossiers_controle WHERE alerte_id = '00000000-0000-4000-d160-0000000000f2'), 'Controle fait')$$,
  'validation par une autre personne');
RESET ROLE;
SELECT ok((SELECT status = 'resolved' FROM public.alerts WHERE id = '00000000-0000-4000-d160-0000000000f2')
          AND (SELECT etat = 'cloture' AND valide_par = '00000000-0000-4000-d160-000000000001' FROM public.dossiers_controle WHERE alerte_id = '00000000-0000-4000-d160-0000000000f2'),
  'alerte resolue a la validation ; dossier clos');

SELECT * FROM finish();
ROLLBACK;
