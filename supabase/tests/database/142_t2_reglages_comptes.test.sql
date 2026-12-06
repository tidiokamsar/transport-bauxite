-- Tests T2-12 a T2-14 (D-200 proposee) : points de controle avant depart,
-- reglages serveur (dont la porte d'ecriture de mfa_exige, jamais activee
-- ici), fiche societe, profils, role et derniere connexion. Droit refuse,
-- liste blanche, motif exige, journal sans donnee personnelle en clair.
-- Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

CREATE FUNCTION pg_temp.se_connecter(p_id uuid, p_aal text DEFAULT 'aal1') RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated', 'aal', p_aal)::text END, true);
$$;

SELECT plan(35);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b142-000000000001', 'admin.t142@exemple.invalid'),
  ('00000000-0000-4000-b142-000000000002', 'direction.t142@exemple.invalid'),
  ('00000000-0000-4000-b142-000000000003', 'chauffeur.t142@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id, phone) VALUES
  ('00000000-0000-4000-b142-000000000001', 'admin', 'Admin T142', 'active', NULL, NULL),
  ('00000000-0000-4000-b142-000000000002', 'director', 'Direction T142', 'active', NULL, NULL),
  ('00000000-0000-4000-b142-000000000003', 'driver', 'Chauffeur T142', 'active', NULL, '+224 600 00 00 00')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id, phone = EXCLUDED.phone;
-- Etat connu du reglage, pose hors API (aucune activation par ce test).
DELETE FROM public.settings WHERE key IN ('mfa_exige', 'tolerance_poids_cbg_t');
-- D-275 (matrice confirmee le 2026-12-06) : les parametres sont reserves a
-- l'administration ; la direction n'y ecrit plus par son role. Le test garde un
-- non-administrateur titulaire de l'ecriture des parametres, par droit
-- individuel (D-036) : fiche societe permise, reglages et comptes refuses.
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-b142-000000000002', 'settings', 'ecriture');

-- Droits refuses (direction : pas administrateur).
SELECT pg_temp.se_connecter('00000000-0000-4000-b142-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.definir_reglage('tolerance_poids_cbg_t', '0.5', 'Tolerance CBG') $$,
  '42501', NULL, 'reglage serveur refuse hors administrateur');
SELECT throws_ok($$ SELECT public.definir_reglage('mfa_exige', 'false', 'Essai') $$,
  '42501', NULL, 'mfa_exige refuse hors administrateur');
SELECT throws_ok($$ SELECT public.definir_point_controle_depart(NULL, '{"libelle":"Freins","categorie":"freinage","bloquant":true}'::jsonb) $$,
  '42501', NULL, 'points de controle reserves a l''administrateur');
SELECT throws_ok($$ SELECT public.modifier_profil_utilisateur('00000000-0000-4000-b142-000000000003', '{"full_name":"X"}'::jsonb, 'Essai') $$,
  '42501', NULL, 'profil d''un autre compte refuse hors administrateur');
-- Fiche societe : droit parametres (direction, droit individuel D-275) suffit, motif exige.

SELECT throws_ok($$ SELECT public.definir_societe('{"ville":"Kamsar"}'::jsonb, NULL) $$,
  '22023', NULL, 'fiche societe sans motif refusee');
SELECT lives_ok($$ SELECT public.definir_societe('{"ville":"Kamsar"}'::jsonb, 'Siege confirme') $$,
  'fiche societe modifiee avec motif (droit parametres)');
SELECT throws_ok($$ SELECT public.definir_societe('{"id":2}'::jsonb, 'Essai') $$,
  '42501', NULL, 'identifiant de la fiche non saisissable');
-- Derniere connexion : la sienne seulement.
SELECT lives_ok($$ SELECT public.marquer_connexion() $$, 'derniere connexion marquee');
RESET ROLE;
SELECT ok((SELECT last_login IS NOT NULL FROM public.profiles WHERE id = '00000000-0000-4000-b142-000000000002'),
  'last_login de l''appelant renseigne');
SELECT ok((SELECT last_login IS NULL FROM public.profiles WHERE id = '00000000-0000-4000-b142-000000000003'),
  'last_login d''un autre compte inchange');
SELECT is((SELECT motif FROM public.journal_referentiels WHERE table_cible = 'societe' ORDER BY le DESC LIMIT 1),
  'Siege confirme', 'fiche societe journalisee avec motif');

-- Administrateur : reglages.
SELECT pg_temp.se_connecter('00000000-0000-4000-b142-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.definir_reglage('pneu_profondeur_min_mm', '3', 'Seuil') $$,
  '42501', NULL, 'cle hors liste blanche refusee (pneus : definir_reglage_pneu)');
SELECT throws_ok($$ SELECT public.definir_reglage('cle_inventee', '1', 'Essai') $$,
  '42501', NULL, 'cle inconnue refusee');
SELECT throws_ok($$ SELECT public.definir_reglage('tolerance_poids_cbg_t', '0.5', ' ') $$,
  '22023', NULL, 'reglage sans motif refuse');
SELECT throws_ok($$ SELECT public.definir_reglage('tolerance_poids_cbg_t', 'beaucoup', 'Tolerance CBG') $$,
  '22023', NULL, 'valeur controlee par valider_reglage');
SELECT lives_ok($$ SELECT public.definir_reglage('tolerance_poids_cbg_t', '0.5', 'Tolerance CBG convenue') $$,
  'reglage enregistre avec motif');
-- mfa_exige : activation refusee sans session aal2 ; levee (false) acceptee.
SELECT throws_ok($$ SELECT public.definir_reglage('mfa_exige', 'true', 'Essai d''activation') $$,
  '42501', NULL, 'activation de mfa_exige refusee hors session aal2');
SELECT lives_ok($$ SELECT public.definir_reglage('mfa_exige', 'false', 'Etat explicite : non exige') $$,
  'mfa_exige posee a false avec motif');
RESET ROLE;
-- Relecture : exigence active (dans cette transaction annulee seulement),
-- la levee en aal1 est refusee ; elle n'est possible qu'en aal2.
SELECT pg_temp.se_connecter('00000000-0000-4000-b142-000000000001', 'aal2');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$ SELECT public.definir_reglage('mfa_exige', 'true', 'Essai en transaction annulee') $$,
  'activation acceptee d''une session aal2');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-b142-000000000001', 'aal1');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.definir_reglage('mfa_exige', 'false', 'Contournement') $$,
  '42501', NULL, 'exigence active : levee refusee en aal1');
SELECT throws_ok($$ SELECT public.changer_role_compte('00000000-0000-4000-b142-000000000003', 'admin', 'Promotion') $$,
  '42501', NULL, 'exigence active : changement de role refuse en aal1 (garde aal2 du journal des comptes)');
RESET ROLE;
SELECT is((SELECT value ->> 'value' FROM public.settings WHERE key = 'mfa_exige'), 'true', 'exigence toujours active apres la tentative aal1');
SELECT pg_temp.se_connecter('00000000-0000-4000-b142-000000000001', 'aal2');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$ SELECT public.definir_reglage('mfa_exige', 'false', 'Fin de l''essai') $$,
  'levee acceptee en aal2');
RESET ROLE;
SELECT is((SELECT value ->> 'value' FROM public.settings WHERE key = 'mfa_exige'), 'false', 'mfa_exige reste a false');
SELECT is((SELECT operation || '|' || (apres -> 'value' ->> 'value') || '|' || motif FROM public.journal_referentiels
            WHERE table_cible = 'settings' AND ligne_id = 'tolerance_poids_cbg_t'), 'creation|0.5|Tolerance CBG convenue',
  'reglage journalise avec valeur et motif');

-- Points de controle.
SELECT pg_temp.se_connecter('00000000-0000-4000-b142-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE pt142 AS SELECT public.definir_point_controle_depart(NULL,
  '{"libelle":"Freins T142","categorie":"freinage","bloquant":true}'::jsonb) AS id;
SELECT throws_ok($$ SELECT public.changer_statut_point_controle_depart((SELECT id FROM pt142), false, NULL) $$,
  '22023', NULL, 'retrait d''un point sans motif refuse');
SELECT lives_ok($$ SELECT public.changer_statut_point_controle_depart((SELECT id FROM pt142), false, 'Point fusionne') $$,
  'retrait motive');

-- Comptes : profil et role.
SELECT throws_ok($$ SELECT public.modifier_profil_utilisateur('00000000-0000-4000-b142-000000000003', '{"role":"admin"}'::jsonb, 'Promotion') $$,
  '42501', NULL, 'role non modifiable par la fonction de profil');
SELECT throws_ok($$ SELECT public.modifier_profil_utilisateur('00000000-0000-4000-b142-000000000003', '{"phone":"+224 611 11 11 11"}'::jsonb, NULL) $$,
  '22023', NULL, 'profil sans motif refuse');
SELECT lives_ok($$ SELECT public.modifier_profil_utilisateur('00000000-0000-4000-b142-000000000003', '{"phone":"+224 611 11 11 11"}'::jsonb, 'Nouveau numero') $$,
  'profil modifie avec motif');
SELECT throws_ok($$ SELECT public.changer_role_compte('00000000-0000-4000-b142-000000000001', 'director', 'Essai') $$,
  '42501', NULL, 'son propre role ne se modifie pas');
SELECT throws_ok($$ SELECT public.changer_role_compte('00000000-0000-4000-b142-000000000003', 'pilote', 'Essai') $$,
  '22023', NULL, 'role inconnu refuse');
SELECT lives_ok($$ SELECT public.changer_role_compte('00000000-0000-4000-b142-000000000003', 'logistician', 'Affecte au magasin') $$,
  'role change avec motif');
RESET ROLE;
SELECT is((SELECT role::text || '|' || phone FROM public.profiles WHERE id = '00000000-0000-4000-b142-000000000003'),
  'logistician|+224 611 11 11 11', 'role et telephone enregistres');
SELECT is((SELECT string_agg(action || ':' || coalesce(apres::text, ''), ' ; ' ORDER BY action) FROM public.journal_comptes
            WHERE utilisateur = '00000000-0000-4000-b142-000000000003'),
  'profil:{"champs_modifies": ["phone"]} ; role:{"role": "logistician"}',
  'journal des comptes : noms des champs seulement (pas de telephone en clair), role avant et apres');

SELECT * FROM finish();
ROLLBACK;
