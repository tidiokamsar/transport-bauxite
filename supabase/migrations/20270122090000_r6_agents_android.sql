-- R6 (D-283) : application Android des agents, cote serveur.
--
-- (1) Invariant d'auteur : une saisie d'agent envoyee par la porte des
--     comptes (synchroniser_saisies_mobile) part sous le compte connecte,
--     jamais sous l'appareil. L'en-tete X-SIGTB-Jeton est retire de la
--     requete avant le traitement du lot : ni sync_traiter_lot ni la
--     fonction executee ne peuvent plus attribuer l'operation a la tablette.
--     Idempotence par (emetteur, client_id) : deux agents d'une meme
--     tablette ne partagent jamais une operation (index existant).
--     Plateforme du controle de version : `android` si l'en-tete
--     X-SIGTB-Plateforme le declare, sinon `pwa` (comportement inchange).
-- (2) Liste blanche du mode compte : sortie et retour a la base vie (R3,
--     pointer_base_vie), prise de poste HSE (R2,
--     enregistrer_prise_poste_hse) et controle avant depart
--     (enregistrer_controle_depart) deviennent des saisies d'agent hors
--     connexion (D-264 : les saisies de la tablette camion deviennent des
--     saisies d'agent).
-- (3) Parcours de la tablette « camion » et du chauffeur retire sans
--     suppression (D-264, D-265) : la porte unique des fonctions a jeton de
--     tablette, gps_appareil_requete, refuse tout appel (SQLSTATE PT410,
--     HTTP 410) tant que le reglage `tablette_mode_camion_actif` ne vaut pas
--     « true ». Les 26 fonctions qui l'appellent (appareil_ouvrir_service,
--     appareil_envoyer_positions, appareil_synchroniser, declarations
--     appareil_*, declarer_evenement_terrain...) sont conservees telles
--     quelles. Retour arriere : reglage a « true » (aucune migration).
--     Tables chauffeurs_codes, services_gps_journal et services_appareil
--     conservees et lisibles comme avant ; plus alimentees.
--     Inchanges : gps_recevoir et la politique D-151 (boitiers et passerelle
--     R5), l'inscription des appareils (invitation, jeton), les fonctions
--     des comptes.
--
-- Additive et idempotente : aucune table, colonne ni fonction supprimee.

-- (1) Porte des comptes : auteur = compte connecte ----------------------------
CREATE OR REPLACE FUNCTION public.synchroniser_saisies_mobile(p_operations jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_entetes jsonb;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = auth.uid() AND pr.status = 'active') THEN
    RAISE EXCEPTION 'Compte actif requis' USING ERRCODE = '42501';
  END IF;
  BEGIN
    v_entetes := nullif(current_setting('request.headers', true), '')::jsonb;
  EXCEPTION WHEN data_exception THEN
    v_entetes := NULL;
  END;
  IF jsonb_typeof(v_entetes) = 'object' AND v_entetes ? 'x-sigtb-jeton' THEN
    -- R6 (D-283) : le jeton d'une tablette n'identifie jamais l'auteur
    -- d'une saisie de compte (portee : la transaction de la requete).
    PERFORM set_config('request.headers', (v_entetes - 'x-sigtb-jeton')::text, true);
  END IF;
  PERFORM public.sync_controler_version(
    CASE WHEN lower(coalesce(v_entetes ->> 'x-sigtb-plateforme', '')) = 'android' THEN 'android' ELSE 'pwa' END);
  RETURN public.sync_traiter_lot(p_operations, 'compte');
END;
$$;

COMMENT ON FUNCTION public.synchroniser_saisies_mobile(jsonb) IS
  'Porte des saisies hors connexion d''un compte (D-103, D-210) : lot traite sous le compte connecte ; R6 (D-283) : jeton d''appareil ignore, auteur = auth.uid() ; version controlee pour android (en-tete X-SIGTB-Plateforme) ou pwa.';

-- (2) Liste blanche : saisies d'agent ------------------------------------------
INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision, emetteurs)
VALUES
  ('pointer_base_vie', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Sortie ou retour d''un camion a la base vie, pointe par l''agent (R3) ; refus metier (poste non ouvert, camion non operationnel) renvoye a l''agent',
   'D-283', ARRAY['compte']),
  ('enregistrer_prise_poste_hse', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Prise de poste HSE d''un conducteur, saisie par l''agent (R2, HSEC 1)',
   'D-283', ARRAY['compte']),
  ('enregistrer_controle_depart', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Controle avant depart d''un camion, saisi par l''agent (D-217)',
   'D-283', ARRAY['compte'])
ON CONFLICT (fonction) DO NOTHING;

-- (3) Parcours de la tablette camion retire sans suppression ------------------
CREATE OR REPLACE FUNCTION public.tablette_mode_camion_actif()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce((SELECT s.value ->> 'value' = 'true' FROM public.settings s WHERE s.key = 'tablette_mode_camion_actif'), false);
$$;
REVOKE ALL ON FUNCTION public.tablette_mode_camion_actif() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.tablette_mode_camion_actif() TO service_role;
COMMENT ON FUNCTION public.tablette_mode_camion_actif() IS
  'R6 (D-283, D-264) : vrai seulement si le reglage tablette_mode_camion_actif vaut « true » (retour arriere du retrait de la tablette camion) ; absent = faux.';

CREATE OR REPLACE FUNCTION public.gps_appareil_requete()
RETURNS public.iot_devices
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid; d public.iot_devices;
BEGIN
  IF NOT public.tablette_mode_camion_actif() THEN
    RAISE EXCEPTION 'parcours_retire : la tablette camion et le parcours chauffeur sont retires (D-264) ; l''agent se connecte avec son compte'
      USING ERRCODE = 'PT410';
  END IF;
  v_id := public.sync_appareil_authentifie();
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'jeton_invalide : en-tete X-SIGTB-Jeton absent, inconnu, expire ou revoque' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO d FROM public.iot_devices WHERE id = v_id;
  IF d.statut <> 'actif' THEN
    RAISE EXCEPTION 'appareil_inactif : appareil non actif' USING ERRCODE = 'P0001';
  END IF;
  RETURN d;
END;
$$;

COMMENT ON FUNCTION public.gps_appareil_requete() IS
  'Porte des fonctions a jeton de tablette (D-152). R6 (D-283) : refuse (PT410) tant que tablette_mode_camion_actif est faux : parcours chauffeur et tablette camion retires (D-264), fonctions conservees.';

DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS f FROM pg_proc p
     WHERE p.pronamespace = 'public'::regnamespace
       AND p.proname IN ('appareil_ouvrir_service', 'appareil_fermer_service', 'appareil_etat_service',
                         'appareil_chauffeurs_affectes', 'appareil_envoyer_positions',
                         'definir_code_chauffeur', 'reinitialiser_code_chauffeur')
  LOOP
    EXECUTE format('COMMENT ON FUNCTION %s IS %L', r.f,
      'DEPRECIEE (D-264, R6 D-283) : parcours chauffeur retire, conservee sans suppression ; '
      || 'les fonctions a jeton de tablette refusent tant que tablette_mode_camion_actif est faux.');
  END LOOP;
END $$;

COMMENT ON TABLE public.chauffeurs_codes IS
  'DEPRECIEE (D-264, R6 D-283) : codes chauffeur de la tablette camion ; conservee et lisible, plus utilisee.';
COMMENT ON TABLE public.services_appareil IS
  'DEPRECIEE (D-264, R6 D-283) : services chauffeur ouverts sur une tablette ; conservee et lisible, plus alimentee.';
COMMENT ON TABLE public.services_gps_journal IS
  'DEPRECIEE (D-264, R6 D-283) : journal des services chauffeur ; conserve et lisible, plus alimente.';

-- ---------------------------------------------------------------------------
-- 4. Droits d'ecriture de l'agent connecte (application Android, D-283)
-- ---------------------------------------------------------------------------
-- L'application n'affiche que les gestes que le compte peut ecrire. Elle ne
-- recopie pas le calcul des droits (role, droits par utilisateur,
-- delegations) : elle demande au serveur, qui applique has_module_write.
-- SECURITY INVOKER : la fonction ne lit que des tables deja lisibles par
-- l'agent (role_permissions et modules_catalogue pour tous, ses propres
-- droits_utilisateur et delegations_droits) ; le resultat n'est qu'un
-- affichage, chaque saisie reste controlee par sa fonction serveur.
CREATE OR REPLACE FUNCTION public.mes_modules_ecriture()
RETURNS text[]
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT coalesce(array_agg(m.module ORDER BY m.module), '{}'::text[])
    FROM (SELECT rp.module FROM public.role_permissions rp
          UNION SELECT mc.code FROM public.modules_catalogue mc
          UNION SELECT d.module FROM public.droits_utilisateur d WHERE d.utilisateur = auth.uid()
          UNION SELECT g.module FROM public.delegations_droits g WHERE g.delegue = auth.uid()) m
   WHERE auth.uid() IS NOT NULL
     AND m.module IS NOT NULL
     AND public.has_module_write(m.module);
$$;

REVOKE ALL ON FUNCTION public.mes_modules_ecriture() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mes_modules_ecriture() TO authenticated, service_role;

COMMENT ON FUNCTION public.mes_modules_ecriture() IS
  'R6 (D-283) : modules ou le compte connecte a le droit d''ecriture (has_module_write) ; affichage des gestes de l''application Android, jamais un controle.';

-- Lecture : la demande atelier (creer_demande_atelier) n'exige que la
-- lecture de vehicles ou de maintenance ; l'application l'affiche selon
-- has_module_view, meme principe d'affichage seulement.
CREATE OR REPLACE FUNCTION public.mes_modules_lecture()
RETURNS text[]
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT coalesce(array_agg(m.module ORDER BY m.module), '{}'::text[])
    FROM (SELECT rp.module FROM public.role_permissions rp
          UNION SELECT mc.code FROM public.modules_catalogue mc
          UNION SELECT d.module FROM public.droits_utilisateur d WHERE d.utilisateur = auth.uid()
          UNION SELECT g.module FROM public.delegations_droits g WHERE g.delegue = auth.uid()) m
   WHERE auth.uid() IS NOT NULL
     AND m.module IS NOT NULL
     AND public.has_module_view(m.module);
$$;

REVOKE ALL ON FUNCTION public.mes_modules_lecture() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mes_modules_lecture() TO authenticated, service_role;

COMMENT ON FUNCTION public.mes_modules_lecture() IS
  'R6 (D-283) : modules ou le compte connecte a le droit de lecture (has_module_view) ; affichage des gestes de l''application Android, jamais un controle.';

-- 5. Codes personnels des chauffeurs (revue independante R6, constat 9) ------------------
-- `definir_code_chauffeur` et `reinitialiser_code_chauffeur` ne passent pas par la porte
-- gps_appareil_requete : sans garde, elles ecriraient encore `chauffeurs_codes`, contrairement
-- au retrait du parcours chauffeur (D-264). Meme garde PT410 que la porte ; corps inchanges
-- (20261203090000) ; retour arriere par le meme reglage.
CREATE OR REPLACE FUNCTION public.definir_code_chauffeur(p_driver uuid, p_code text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_existait boolean;
BEGIN
  IF NOT public.tablette_mode_camion_actif() THEN
    RAISE EXCEPTION 'parcours_retire : codes personnels des chauffeurs retires avec la tablette camion (D-264)'
      USING ERRCODE = 'PT410';
  END IF;
  PERFORM public.gps_chauffeur_a_gerer(p_driver);
  IF p_code IS NULL OR p_code !~ '^[0-9]{6}$' THEN
    RAISE EXCEPTION 'Code personnel : 6 chiffres exactement' USING ERRCODE = '22023';
  END IF;
  IF p_code ~ '^(.)\1{5}$' OR position(p_code IN '0123456789') > 0 OR position(p_code IN '9876543210') > 0 THEN
    RAISE EXCEPTION 'Code trop simple (chiffres identiques ou suite)' USING ERRCODE = '22023';
  END IF;
  v_existait := EXISTS (SELECT 1 FROM public.chauffeurs_codes WHERE driver_id = p_driver AND code_hash IS NOT NULL);
  INSERT INTO public.chauffeurs_codes (driver_id, code_hash, defini_le, defini_par, essais_echoues, bloque_jusqu_a)
  VALUES (p_driver, extensions.crypt(p_code, extensions.gen_salt('bf', 8)), now(), auth.uid(), 0, NULL)
  ON CONFLICT (driver_id) DO UPDATE SET code_hash = EXCLUDED.code_hash, defini_le = now(), defini_par = auth.uid(),
    essais_echoues = 0, bloque_jusqu_a = NULL;
  PERFORM public.gps_journaliser('code_defini', p_driver, NULL, NULL, CASE WHEN v_existait THEN 'remplacement' END);
END;
$$;

CREATE OR REPLACE FUNCTION public.reinitialiser_code_chauffeur(p_driver uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_motif text;
BEGIN
  IF NOT public.tablette_mode_camion_actif() THEN
    RAISE EXCEPTION 'parcours_retire : codes personnels des chauffeurs retires avec la tablette camion (D-264)'
      USING ERRCODE = 'PT410';
  END IF;
  v_motif := public.appareil_exiger_motif(p_motif);
  PERFORM public.gps_chauffeur_a_gerer(p_driver);
  UPDATE public.chauffeurs_codes SET code_hash = NULL, essais_echoues = 0, bloque_jusqu_a = NULL, defini_le = now(), defini_par = auth.uid()
   WHERE driver_id = p_driver;
  IF NOT FOUND THEN
    INSERT INTO public.chauffeurs_codes (driver_id, code_hash, defini_par) VALUES (p_driver, NULL, auth.uid());
  END IF;
  PERFORM public.gps_journaliser('code_reinitialise', p_driver, NULL, NULL, v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_code_chauffeur(uuid, text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.reinitialiser_code_chauffeur(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_code_chauffeur(uuid, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.reinitialiser_code_chauffeur(uuid, text) TO authenticated, service_role;
COMMENT ON FUNCTION public.definir_code_chauffeur(uuid, text) IS
  'DEPRECIEE (D-264, R6 D-283) : refuse (PT410) tant que tablette_mode_camion_actif est faux ; table chauffeurs_codes conservee.';
COMMENT ON FUNCTION public.reinitialiser_code_chauffeur(uuid, text) IS
  'DEPRECIEE (D-264, R6 D-283) : refuse (PT410) tant que tablette_mode_camion_actif est faux ; table chauffeurs_codes conservee.';
