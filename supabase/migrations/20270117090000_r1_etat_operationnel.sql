/*
  # Lot R1 du recentrage : disponibilite operationnelle calculee (D-277)

  Existant verifie avant ecriture (cartographie, CDC 33) :
  - `v_etats_flotte` (20261203100000, D-158) calculait cinq etats par des
    jointures de l'appelant : un lecteur sans droit sur les immobilisations
    voyait « disponible » un camion immobilise ; `en_voyage` melait voyage
    affecte et rotation physique ; aucun blocage HSE ; un statut absent
    sortait de la vue.
  - `v_dernieres_positions` (20261203090000, D-156) exposait le statut
    administratif sous le nom `etat_operationnel`.
  - Trois sites de regles d'affectation : `garde_dispatch_disponibilite`
    (20261121210000, D-087), `garde_depart_ressources` (20261201120000,
    D-142), `controles_avant_affectation` (20261130100000). Aucun ne lisait
    les defauts bloquants du controle avant depart (`defauts_vehicule`,
    D-232) ni les defauts critiques de pneu (`pneu_defaut_critique_ouvert`,
    D-141). `decider_affectation` s'en remet aux declencheurs (inchange).
  - Arret ouvert : `arret_ouvert_camion` (20261231120000, D-231), reserve
    au service ; lu ici dans des fonctions SECURITY DEFINER.
  - Reglages pneus : liste fermee de `reglage_pneu_actif` et
    `definir_reglage_pneu` (20261201100000, D-141) ; valeurs controlees par
    `valider_reglage` (20261209140000).

  1. Reglage `pneu_blocage_affectation_actif` ajoute a la liste fermee et au
     controle des valeurs (true ou false) ; installe a false, « a verifier »,
     journalise (meme forme que D-141).
  2. `blocage_hse(engin)` : faits du blocage HSE (defaut bloquant ouvert,
     D-232 et D-266 ; pneu critique si le reglage l'exige), constat le plus
     ancien et code de motif. `etat_operationnel_calcule(engin)` : regle
     unique des neuf etats. Les deux sont internes (aucun droit d'execution
     pour les comptes). `etat_operationnel_engin(engin)` : lecture bornee par
     la meme condition que les politiques de lecture de `vehicles` (droit
     vehicles, contracts, invoices ou costs, ou administrateur ; et
     `site_permis`) ; rend etat, depuis et un code de motif, jamais de
     detail (cause, voyage, defaut).
  3. Refus d'affectation, pour un voyage du jour ou a venir : camion bloque
     HSE ou sans statut, engin de chargement bloque HSE. Un voyage passe
     saisi apres coup n'est pas juge sur l'etat courant.
  4. Refus au depart : camion ou engin de chargement bloque HSE par un
     constat anterieur ou egal a l'heure du depart saisie.
  5. Controles affiches : `hse_bloquant` (bloquant, sauf pour un voyage
     passe saisi apres coup : signale sans bloquer, comme la garde),
     `etat_connu` et `arret_ouvert` (non bloquants), lus sur les faits, pas
     sur l'ordre de priorite des etats ; aucun controle rendu si l'engin ou
     la chargeuse sort du perimetre de site de l'appelant (`site_permis`).
  6. `v_etats_flotte` : etat calcule, colonnes `etat_depuis` et
     `etat_motif` ajoutees en fin ; poste ouvert ou demarre ; statut absent
     inclus, engins vendus exclus ; ecart `bloque_en_mouvement`. Details
     toujours par les jointures de l'appelant.
  7. `v_dernieres_positions` : `etat_operationnel` = etat calcule ; le
     statut administratif passe dans `statut_flotte` (colonne ajoutee en fin).
  8. Index : rotations physiques par engin, equipes de poste par engin, fins
     d'arret par arret.

  SECURITY DEFINER, search_path vide. Additive et idempotente (CREATE OR
  REPLACE, CREATE INDEX IF NOT EXISTS, insertion du reglage ON CONFLICT DO
  NOTHING). Aucune table, aucune donnee modifiee hors le reglage installe.
  Retour arriere (migration de retour, apres revert de la PR) :
  - les deux vues ne peuvent pas perdre de colonnes par CREATE OR REPLACE :
    DROP VIEW public.v_etats_flotte et public.v_dernieres_positions (aucune
    vue n'en depend au 2026-12-06), recreation a partir des definitions
    citees ci-dessus, puis REVOKE ALL FROM PUBLIC, anon et GRANT SELECT TO
    authenticated, service_role ;
  - CREATE OR REPLACE des gardes, des controles, de `reglage_pneu_actif`,
    `definir_reglage_pneu` et `valider_reglage` depuis leurs fichiers cites ;
  - puis DROP FUNCTION etat_operationnel_engin, etat_operationnel_calcule,
    blocage_hse ; les index et le reglage peuvent rester (sans effet).
*/

-- 1. Reglage du blocage par pneu critique (liste fermee D-141, valeur controlee) ---------
CREATE OR REPLACE FUNCTION public.reglage_pneu_actif(p_cle text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce((SELECT (s.value ->> 'value') = 'true' FROM public.settings s
                    WHERE s.key = p_cle AND p_cle IN ('pneu_blocage_montage_actif', 'pneu_blocage_remise_service_actif',
                                                      'pneu_configuration_exigee', 'pneu_blocage_proposition_immobilisation_actif',
                                                      'pneu_blocage_affectation_actif')), false);
$$;

CREATE OR REPLACE FUNCTION public.definir_reglage_pneu(p_cle text, p_valeur text, p_motif text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_avant jsonb; v_id uuid; v_val text := btrim(coalesce(p_valeur, ''));
BEGIN
  IF NOT public.pneus_parametrage_permis() THEN
    RAISE EXCEPTION 'Parametrage des pneus reserve a l''administrateur ou a un approbateur de la maintenance a perimetre global'
      USING ERRCODE = '42501';
  END IF;
  PERFORM public.texte_requis(p_motif, 'Motif');
  IF p_cle IN ('pneu_blocage_montage_actif', 'pneu_blocage_remise_service_actif', 'pneu_configuration_exigee',
               'pneu_blocage_proposition_immobilisation_actif', 'pneu_blocage_affectation_actif') THEN
    IF v_val NOT IN ('true', 'false') THEN RAISE EXCEPTION 'Reglage % : true ou false attendu', p_cle USING ERRCODE = '22023'; END IF;
  ELSIF p_cle IN ('pneu_profondeur_min_mm', 'pneu_inspection_max_jours', 'pneu_reforme_precoce_km') THEN
    IF v_val !~ '^\d+(\.\d+)?$' THEN RAISE EXCEPTION 'Reglage % : nombre positif attendu', p_cle USING ERRCODE = '22023'; END IF;
  ELSE
    RAISE EXCEPTION 'Reglage % hors du parametrage des pneus', p_cle USING ERRCODE = '22023';
  END IF;
  SELECT to_jsonb(s) INTO v_avant FROM public.settings s WHERE s.key = p_cle FOR UPDATE;
  INSERT INTO public.settings (key, value, category, description, updated_by)
  VALUES (p_cle, jsonb_build_object('value', v_val), 'pneus', 'Parametrage des pneus (D-091, D-141)', auth.uid())
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_by = EXCLUDED.updated_by
  RETURNING id INTO v_id;
  PERFORM public.journaliser_parametre_pneu('reglage', v_id, CASE WHEN v_avant IS NULL THEN 'creation' ELSE 'modification' END,
                                            v_avant, (SELECT to_jsonb(s) FROM public.settings s WHERE s.id = v_id), p_motif);
END;
$$;

-- Revue : le reglage de tolerance est valide par le serveur (0 a 100).
CREATE OR REPLACE FUNCTION public.valider_reglage()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v text := NEW.value ->> 'value'; c record;
BEGIN
  IF NEW.key IN ('mfa_exige', 'carburant_validation_separee', 'kilometrage_validation_separee',
                 'achats_validation_separee', 'paiements_validation_separee', 'controle_depart_exige',
                 'planification_cloture_separee', 'clauses_renonciation_separee',
                 'alerte_intervention_retard_active', 'alerte_controle_non_conforme_active', 'alerte_document_expire_active',
                 'alerte_action_corrective_retard_active', 'alerte_epi_echu_active', 'alerte_inspection_retard_active',
                 'pneu_blocage_montage_actif', 'pneu_blocage_remise_service_actif', 'pneu_configuration_exigee',
                 'pneu_blocage_affectation_actif')
     OR NEW.key ~ '^alerte_pneu_[a-z_]+_active$' THEN
    IF v IS NULL OR v NOT IN ('true', 'false') THEN
      RAISE EXCEPTION 'Reglage % : valeur true ou false attendue', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key IN ('alerte_immobilisation_longue_h', 'alerte_ecart_carburant_l', 'alerte_voyage_sans_ticket_h') THEN
    IF v IS NULL OR v !~ '^\d+(\.\d+)?$' OR v::numeric <= 0 THEN
      RAISE EXCEPTION 'Reglage % : nombre strictement positif attendu', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key IN ('tolerance_poids_cbg_t', 'pneu_profondeur_min_mm', 'pneu_inspection_max_jours', 'pneu_reforme_precoce_km') THEN
    IF v IS NULL OR v !~ '^\d+(\.\d+)?$' THEN
      RAISE EXCEPTION 'Reglage % : nombre positif attendu', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key = 'tolerance_controle_loueur_pct' THEN
    -- D-192 : pourcentage du montant attendu, de 0 a 100.
    IF v IS NULL OR v !~ '^\d+(\.\d+)?$' OR v::numeric > 100 THEN
      RAISE EXCEPTION 'Reglage % : pourcentage de 0 a 100 attendu (point decimal)', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key IN ('fournisseurs_alerte_documents_jours', 'consultation_offres_minimum', 'contrats_alerte_echeance_jours') THEN
    IF v IS NULL OR v !~ '^\d+$' OR (NEW.key = 'consultation_offres_minimum' AND v::integer < 1) THEN
      RAISE EXCEPTION 'Reglage % : nombre entier attendu (au moins 1 offre)', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key ~ '^gps_[a-z_]+$' OR NEW.key IN ('chauffeur_code_essais_max', 'chauffeur_code_blocage_minutes') THEN
    -- Lus par gps_parametre (D-156) : entier de 1 a 999999, sinon le defaut s'appliquerait en silence.
    IF v IS NULL OR v !~ '^[0-9]{1,6}$' OR v::integer < 1 THEN
      RAISE EXCEPTION 'Reglage % : nombre entier de 1 a 999999 attendu', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key = 'carte_tuiles_url' THEN
    IF v IS NULL OR v !~ '^https://[^ ]+\{z\}[^ ]*\{x\}[^ ]*\{y\}' THEN
      RAISE EXCEPTION 'Reglage % : adresse https avec {z}, {x} et {y} attendue', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key = 'carte_couleurs' THEN
    IF jsonb_typeof(NEW.value -> 'value') IS DISTINCT FROM 'object' THEN
      RAISE EXCEPTION 'Reglage % : objet {etat: "#rrggbb"} attendu', NEW.key USING ERRCODE = '22023';
    END IF;
    FOR c IN SELECT key, value FROM jsonb_each_text(NEW.value -> 'value') LOOP
      IF c.key NOT IN ('mouvement', 'arret', 'ancienne', 'non_qualifiee', 'anomalie', 'selection') OR c.value !~ '^#[0-9a-fA-F]{6}$' THEN
        RAISE EXCEPTION 'Reglage % : couleur % invalide', NEW.key, c.key USING ERRCODE = '22023';
      END IF;
    END LOOP;
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DO $$
DECLARE v_id uuid; v_motif text := 'Installation D-277 (lot R1) : blocage d''affectation par defaut critique de pneu, desactive, a verifier';
BEGIN
  INSERT INTO public.settings (key, value, category, description)
  VALUES ('pneu_blocage_affectation_actif', jsonb_build_object('value', 'false', 'a_verifier', true), 'pneus', v_motif)
  ON CONFLICT (key) DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NOT NULL THEN
    PERFORM public.journaliser_parametre_pneu('reglage', v_id, 'creation', NULL,
      (SELECT to_jsonb(s) FROM public.settings s WHERE s.id = v_id), v_motif);
  END IF;
END $$;

-- 2. Blocage HSE et etat operationnel calcule (D-277) ------------------------------------
-- Faits du blocage HSE, lus directement par les gardes et les controles (pas par
-- l'ordre de priorite des etats) : defaut bloquant ouvert du controle avant depart
-- (D-232, D-266) ; defaut critique ouvert sur un pneu monte si le reglage l'exige.
-- depuis = constat le plus ancien encore ouvert (pneu : dernier defaut critique ouvert
-- de chaque pneu, selon pneu_defaut_critique_ouvert, le plus ancien des pneus).
CREATE OR REPLACE FUNCTION public.blocage_hse(p_vehicle uuid)
RETURNS TABLE (depuis timestamptz, motif text)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_defaut timestamptz;
  v_pneu timestamptz;
BEGIN
  IF p_vehicle IS NULL THEN RETURN; END IF;
  SELECT min(d.constate_le) INTO v_defaut FROM public.defauts_vehicule d
   WHERE d.vehicle_id = p_vehicle AND d.statut = 'ouvert' AND d.bloquant;
  IF public.reglage_pneu_actif('pneu_blocage_affectation_actif') THEN
    SELECT min(o.effectue_le) INTO v_pneu
      FROM public.tires t
      CROSS JOIN LATERAL (SELECT public.pneu_defaut_critique_ouvert(t.id) AS op) x
      JOIN public.v_pneus_operations_effectives o ON o.id = x.op
     WHERE t.vehicle_id = p_vehicle AND t.status = 'active';
  END IF;
  IF v_defaut IS NULL AND v_pneu IS NULL THEN RETURN; END IF;
  RETURN QUERY SELECT least(v_defaut, v_pneu),
    CASE WHEN v_defaut IS NOT NULL AND v_pneu IS NOT NULL THEN 'defaut_bloquant_et_pneu_critique'
         WHEN v_defaut IS NOT NULL THEN 'defaut_bloquant' ELSE 'pneu_critique' END;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.blocage_hse(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.blocage_hse(uuid) TO service_role;
COMMENT ON FUNCTION public.blocage_hse(uuid) IS
  'D-277 (lot R1) : faits du blocage HSE d''un engin (defaut bloquant ouvert du controle avant depart, D-232 et D-266 ; defaut critique ouvert sur un pneu monte si pneu_blocage_affectation_actif), avec le constat le plus ancien et un code de motif ; aucune ligne si l''engin n''est pas bloque. Interne : lue par etat_operationnel_calcule, les gardes et les controles.';

-- Premier etat vrai dans l'ordre : immobilise, bloque_hse, inconnu, indisponible,
-- en_attente, en_rotation, en_poste, preaffecte, disponible. Aucune donnee GPS.
-- Engin vendu : hors flotte (indisponible, motif hors_flotte ; absent de v_etats_flotte).
CREATE OR REPLACE FUNCTION public.etat_operationnel_calcule(p_vehicle uuid)
RETURNS TABLE (etat text, depuis timestamptz, motif text)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_statut text;
  v_le timestamptz;
  v_nb integer;
  v_arret_id uuid;
  b record;
BEGIN
  SELECT v.status::text INTO v_statut FROM public.vehicles v WHERE v.id = p_vehicle;
  IF NOT FOUND THEN RETURN; END IF;
  IF v_statut = 'sold' THEN
    RETURN QUERY SELECT 'indisponible'::text, NULL::timestamptz, 'hors_flotte'::text;
    RETURN;
  END IF;

  IF EXISTS (SELECT 1 FROM public.immobilisations i WHERE i.vehicle_id = p_vehicle AND i.statut = 'ouverte') THEN
    SELECT min(i.debut) INTO v_le FROM public.immobilisations i WHERE i.vehicle_id = p_vehicle AND i.statut = 'ouverte';
    RETURN QUERY SELECT 'immobilise'::text, v_le, 'immobilisation'::text;
    RETURN;
  END IF;

  SELECT * INTO b FROM public.blocage_hse(p_vehicle);
  IF FOUND THEN
    RETURN QUERY SELECT 'bloque_hse'::text, b.depuis, b.motif;
    RETURN;
  END IF;

  IF v_statut IS NULL THEN
    RETURN QUERY SELECT 'inconnu'::text, NULL::timestamptz, 'statut_absent'::text;
    RETURN;
  END IF;
  -- Rotations physiques ouvertes, sans fenetre de date (D-277, point 3).
  SELECT count(*) INTO v_nb
    FROM public.trips t
   WHERE t.vehicle_id = p_vehicle
     AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED');
  IF v_nb > 1 THEN
    -- depuis = premier depart journalise des rotations ouvertes ; NULL sans depart journalise.
    SELECT min(ev.survenu_le) INTO v_le
      FROM public.trips t JOIN public.trip_events ev ON ev.trip_id = t.id AND ev.etat_apres = 'AT_LOADING'
     WHERE t.vehicle_id = p_vehicle
       AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED');
    RETURN QUERY SELECT 'inconnu'::text, v_le, 'rotations_multiples'::text;
    RETURN;
  END IF;

  IF v_statut <> 'active' THEN
    RETURN QUERY SELECT 'indisponible'::text, NULL::timestamptz, 'statut_flotte'::text;
    RETURN;
  END IF;

  SELECT a.id, a.capture_le INTO v_arret_id, v_le FROM public.arret_ouvert_camion(p_vehicle) a;
  IF v_arret_id IS NOT NULL THEN
    RETURN QUERY SELECT 'en_attente'::text, v_le, 'arret'::text;
    RETURN;
  END IF;

  IF v_nb = 1 THEN
    -- depuis = depart journalise (dernier passage a AT_LOADING) ; NULL sans depart journalise.
    SELECT max(ev.survenu_le) INTO v_le
      FROM public.trips t JOIN public.trip_events ev ON ev.trip_id = t.id AND ev.etat_apres = 'AT_LOADING'
     WHERE t.vehicle_id = p_vehicle
       AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED');
    RETURN QUERY SELECT 'en_rotation'::text, v_le, 'rotation'::text;
    RETURN;
  END IF;

  -- Poste ouvert ou demarre (cycle des postes, 20261121210000).
  SELECT min(po.ouvert_le) INTO v_le
    FROM public.postes_equipe pe JOIN public.postes po ON po.id = pe.poste_id
   WHERE pe.vehicle_id = p_vehicle AND po.statut IN ('ouvert', 'en_cours');
  IF v_le IS NOT NULL THEN
    RETURN QUERY SELECT 'en_poste'::text, v_le, 'poste'::text;
    RETURN;
  END IF;

  -- Voyage affecte non engage, de la veille au lendemain de sa date prevue (D-277, point 3).
  IF EXISTS (SELECT 1 FROM public.trips t
              WHERE t.vehicle_id = p_vehicle AND t.etat = 'ASSIGNED'
                AND t.planned_date BETWEEN current_date - 1 AND current_date + 1) THEN
    RETURN QUERY SELECT 'preaffecte'::text, NULL::timestamptz, 'voyage_affecte'::text;
    RETURN;
  END IF;

  RETURN QUERY SELECT 'disponible'::text, NULL::timestamptz, NULL::text;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.etat_operationnel_calcule(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.etat_operationnel_calcule(uuid) TO service_role;
COMMENT ON FUNCTION public.etat_operationnel_calcule(uuid) IS
  'D-277 (lot R1) : regle unique de l''etat operationnel d''un engin (neuf etats, premier vrai : immobilise, bloque_hse, inconnu, indisponible, en_attente, en_rotation, en_poste, preaffecte, disponible ; engin vendu : indisponible, hors_flotte), avec depuis (NULL si aucun fait date) et code de motif ; aucune donnee GPS. Interne : lue par etat_operationnel_engin et les vues de flotte.';

-- Lecture : meme condition que les politiques de lecture de vehicles (droit de module
-- vehicles, contracts, invoices ou costs, ou administrateur ; et site_permis).
CREATE OR REPLACE FUNCTION public.etat_operationnel_engin(p_vehicle uuid)
RETURNS TABLE (etat text, depuis timestamptz, motif text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT c.etat, c.depuis, c.motif
    FROM public.etat_operationnel_calcule(p_vehicle) c
   WHERE auth.uid() IS NULL
      OR ((public.has_module_view('vehicles') OR public.is_admin()
           OR public.has_module_view('contracts') OR public.has_module_view('invoices') OR public.has_module_view('costs'))
          AND public.site_permis((SELECT v.site_id FROM public.vehicles v WHERE v.id = p_vehicle)));
$$;
REVOKE EXECUTE ON FUNCTION public.etat_operationnel_engin(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.etat_operationnel_engin(uuid) TO authenticated, service_role;
COMMENT ON FUNCTION public.etat_operationnel_engin(uuid) IS
  'D-277 (lot R1) : etat operationnel calcule (etat, depuis, code de motif) d''un engin que l''appelant peut lire (meme condition que les politiques de lecture de vehicles : droit vehicles, contracts, invoices ou costs, ou administrateur, et site_permis) ; aucun detail (cause, voyage, defaut), qui reste soumis a la RLS de sa table.';

-- Index des lectures de l'etat (constat de revue 12) ; trips (vehicle_id, planned_date) existe deja.
CREATE INDEX IF NOT EXISTS idx_trips_vehicule_rotation_physique ON public.trips (vehicle_id)
  WHERE etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED');
CREATE INDEX IF NOT EXISTS idx_postes_equipe_vehicule ON public.postes_equipe (vehicle_id) WHERE vehicle_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_evenements_operationnels_arret_fin ON public.evenements_operationnels ((donnees ->> 'arret_id'))
  WHERE type = 'arret_fin';

-- 3. Garde d'affectation (D-087), reprise de 20261121210000 avec les refus D-277 ---------
CREATE OR REPLACE FUNCTION public.garde_dispatch_disponibilite()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_cause text; b record;
BEGIN
  IF auth.uid() IS NULL THEN RETURN NEW; END IF;
  IF NEW.vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id) THEN
    SELECT i.cause INTO v_cause FROM public.immobilisations i WHERE i.vehicle_id = NEW.vehicle_id AND i.statut = 'ouverte';
    IF FOUND THEN
      RAISE EXCEPTION 'Camion immobilise (%) : affectation refusee', v_cause USING ERRCODE = '22023';
    END IF;
  END IF;
  IF NEW.loader_vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.loader_vehicle_id IS DISTINCT FROM OLD.loader_vehicle_id)
     AND EXISTS (SELECT 1 FROM public.immobilisations i WHERE i.vehicle_id = NEW.loader_vehicle_id AND i.statut = 'ouverte') THEN
    RAISE EXCEPTION 'Engin de chargement immobilise : affectation refusee' USING ERRCODE = '22023';
  END IF;
  -- D-277 : blocage HSE et statut absent, pour un voyage du jour ou a venir ; un voyage
  -- passe saisi apres coup n'est pas juge sur l'etat courant (le depart l'est a son heure).
  IF NEW.planned_date >= current_date THEN
    IF NEW.vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id) THEN
      SELECT * INTO b FROM public.blocage_hse(NEW.vehicle_id);
      IF FOUND THEN
        RAISE EXCEPTION 'Camion bloque HSE (%) : affectation refusee ; lever le defaut ou remettre le pneu en service', b.motif
          USING ERRCODE = '22023';
      END IF;
      IF EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = NEW.vehicle_id AND v.status IS NULL) THEN
        RAISE EXCEPTION 'Etat du camion inconnu (statut_absent) : affectation refusee ; renseigner le statut du camion'
          USING ERRCODE = '22023';
      END IF;
    END IF;
    IF NEW.loader_vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.loader_vehicle_id IS DISTINCT FROM OLD.loader_vehicle_id) THEN
      SELECT * INTO b FROM public.blocage_hse(NEW.loader_vehicle_id);
      IF FOUND THEN
        RAISE EXCEPTION 'Engin de chargement bloque HSE (%) : affectation refusee', b.motif USING ERRCODE = '22023';
      END IF;
    END IF;
  END IF;
  IF NEW.vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id
                                     OR NEW.driver_id IS DISTINCT FROM OLD.driver_id)
     AND EXISTS (SELECT 1 FROM public.trips t WHERE t.id <> NEW.id AND t.vehicle_id = NEW.vehicle_id
                    AND t.planned_date BETWEEN NEW.planned_date - 1 AND NEW.planned_date + 1
                    AND t.driver_id IS DISTINCT FROM NEW.driver_id
                    AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION',
                                   'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')) THEN
    RAISE EXCEPTION 'Camion engage sur un autre voyage avec un autre chauffeur' USING ERRCODE = '22023';
  END IF;
  IF NEW.driver_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id
                                    OR NEW.driver_id IS DISTINCT FROM OLD.driver_id)
     AND EXISTS (SELECT 1 FROM public.trips t WHERE t.id <> NEW.id AND t.driver_id = NEW.driver_id
                    AND t.planned_date BETWEEN NEW.planned_date - 1 AND NEW.planned_date + 1
                    AND t.vehicle_id IS DISTINCT FROM NEW.vehicle_id
                    AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION',
                                   'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')) THEN
    RAISE EXCEPTION 'Chauffeur engage sur un autre voyage avec un autre camion' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;

-- 4. Garde au depart (D-142), reprise de 20261201120000 avec le blocage HSE D-277 -------
CREATE OR REPLACE FUNCTION public.garde_depart_ressources()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  t public.trips;
  v public.vehicles;
  d public.drivers;
  v_cause text;
  v_jour date;
  v_manque text;
  v_quoi text := ' : reaffecter le voyage depuis le Dispatch';
  b record;
BEGIN
  IF auth.uid() IS NULL OR NOT (NEW.etat_avant = 'ASSIGNED' AND NEW.etat_apres = 'AT_LOADING') THEN
    RETURN NEW;
  END IF;
  SELECT * INTO t FROM public.trips WHERE id = NEW.trip_id;
  IF NOT FOUND THEN RETURN NEW; END IF;
  v_jour := coalesce(NEW.survenu_le, now())::date;

  IF t.vehicle_id IS NOT NULL THEN
    SELECT i.cause INTO v_cause FROM public.immobilisations i
     WHERE i.vehicle_id = t.vehicle_id AND i.statut = 'ouverte' LIMIT 1;
    SELECT * INTO v FROM public.vehicles WHERE id = t.vehicle_id;
    IF v_cause IS NOT NULL THEN
      RAISE EXCEPTION 'Depart refuse : camion % immobilise (%)%, ou attendre sa remise en service',
        coalesce(v.registration, '?'), v_cause, v_quoi USING ERRCODE = '22023';
    END IF;
    IF v.status::text IS DISTINCT FROM 'active' THEN
      RAISE EXCEPTION 'Depart refuse : camion % indisponible (statut %)%',
        coalesce(v.registration, '?'), coalesce(v.status::text, 'inconnu'), v_quoi USING ERRCODE = '22023';
    END IF;
    -- D-277 : blocage HSE constate au plus tard a l'heure du depart saisie (saisie apres coup admise).
    SELECT * INTO b FROM public.blocage_hse(t.vehicle_id);
    IF FOUND AND b.depuis <= coalesce(NEW.survenu_le, now()) THEN
      RAISE EXCEPTION 'Depart refuse : camion % bloque HSE (%)%, ou lever le blocage',
        coalesce(v.registration, '?'), b.motif, v_quoi USING ERRCODE = '22023';
    END IF;
  END IF;

  IF t.loader_vehicle_id IS NOT NULL THEN
    v_cause := NULL;
    SELECT i.cause INTO v_cause FROM public.immobilisations i
     WHERE i.vehicle_id = t.loader_vehicle_id AND i.statut = 'ouverte' LIMIT 1;
    IF v_cause IS NOT NULL THEN
      SELECT * INTO v FROM public.vehicles WHERE id = t.loader_vehicle_id;
      RAISE EXCEPTION 'Depart refuse : engin de chargement % immobilise (%)%',
        coalesce(v.registration, '?'), v_cause, v_quoi USING ERRCODE = '22023';
    END IF;
    SELECT * INTO b FROM public.blocage_hse(t.loader_vehicle_id);
    IF FOUND AND b.depuis <= coalesce(NEW.survenu_le, now()) THEN
      SELECT * INTO v FROM public.vehicles WHERE id = t.loader_vehicle_id;
      RAISE EXCEPTION 'Depart refuse : engin de chargement % bloque HSE (%)%',
        coalesce(v.registration, '?'), b.motif, v_quoi USING ERRCODE = '22023';
    END IF;
  END IF;

  IF t.driver_id IS NOT NULL THEN
    SELECT * INTO d FROM public.drivers WHERE id = t.driver_id;
    IF d.license_expiry IS NOT NULL AND d.license_expiry < v_jour THEN
      RAISE EXCEPTION 'Depart refuse : permis du chauffeur % expire (%)%',
        coalesce(d.name, '?'), to_char(d.license_expiry, 'DD/MM/YYYY'), v_quoi USING ERRCODE = '22023';
    END IF;
    v_manque := public.habilitations_manquantes(t.driver_id, v_jour);
    IF v_manque IS NOT NULL THEN
      RAISE EXCEPTION 'Depart refuse : chauffeur % non habilite le % (% manquant, expire ou retire)%',
        coalesce(d.name, '?'), to_char(v_jour, 'DD/MM/YYYY'), v_manque, v_quoi USING ERRCODE = '22023';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

-- 5. Controles affiches au Dispatch, reprise de 20261130100000 avec trois controles D-277
CREATE OR REPLACE FUNCTION public.controles_avant_affectation(
  p_trip uuid,
  p_vehicle uuid,
  p_driver uuid,
  p_loader uuid
)
RETURNS TABLE (code text, libelle text, ok boolean, bloquant boolean, detail text, source text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  WITH contexte AS (
    SELECT t.id, t.planned_date, t.shift_id,
           v.id AS vehicule_id, v.capacity_tonnes, v.contrat_id,
           d.id AS chauffeur_id, d.license_expiry, d.status AS chauffeur_statut,
           c.statut AS contrat_statut, c.date_debut, c.date_fin,
           public.habilitations_manquantes(p_driver, t.planned_date) AS habilitations_manquantes
      FROM public.trips t
      LEFT JOIN public.vehicles v ON v.id = p_vehicle
      LEFT JOIN public.drivers d ON d.id = p_driver
      LEFT JOIN public.contrats c ON c.id = v.contrat_id
     WHERE t.id = p_trip AND public.voyage_permis(t.id)
       -- D-277 (contre-revue) : engin et chargeuse du perimetre de l'appelant, sinon aucun controle.
       AND (p_vehicle IS NULL OR public.site_permis((SELECT x.site_id FROM public.vehicles x WHERE x.id = p_vehicle)))
       AND (p_loader IS NULL OR public.site_permis((SELECT x.site_id FROM public.vehicles x WHERE x.id = p_loader)))
  ), documents AS (
    SELECT x.vehicule_id,
           count(DISTINCT vd.document_type) AS presents
      FROM contexte x
      JOIN public.vehicle_documents vd ON vd.vehicle_id = x.vehicule_id
     WHERE vd.status = 'active'
       AND vd.document_type IN ('insurance', 'registration', 'technical_inspection', 'transport_license')
       AND (vd.expiry_date IS NULL OR vd.expiry_date >= x.planned_date)
     GROUP BY x.vehicule_id
  ), controles AS (
    SELECT 'camion_actif'::text AS code, 'Camion disponible'::text AS libelle,
           (SELECT count(*) > 0 FROM contexte x
              JOIN public.vehicles vv ON vv.id = x.vehicule_id
             WHERE vv.status = 'active' AND vv.vehicle_type::text IN ('tipper','flatbed')) AS ok,
           true AS bloquant,
           'Le camion doit etre actif et adapte au transport'::text AS detail,
           'vehicles'::text AS source
    UNION ALL
    SELECT 'chauffeur_actif', 'Chauffeur disponible',
           (SELECT count(*) > 0 FROM contexte x WHERE x.chauffeur_statut = 'active'),
           true, 'Le chauffeur doit etre actif', 'drivers'
    UNION ALL
    SELECT 'permis_valide', 'Permis valide a la date',
           (SELECT count(*) > 0 FROM contexte x WHERE x.license_expiry >= x.planned_date),
           true, 'Le permis doit couvrir la date du voyage', 'drivers'
    UNION ALL
    SELECT 'habilitations', 'Habilitations du chauffeur',
           (SELECT count(*) > 0 FROM contexte x WHERE x.habilitations_manquantes IS NULL),
           true, 'Habilitations exigibles a la date du voyage', 'habilitations_chauffeur / habilitations_requises'
    UNION ALL
    SELECT 'tare_validee', 'Tare de reference validee',
           (SELECT EXISTS (SELECT 1 FROM contexte x
                             WHERE EXISTS (SELECT 1 FROM public.tare_applicable(x.vehicule_id, x.planned_date)))),
           true, 'Une tare validee applicable doit exister avant affectation (D-095)', 'tare_references'
    UNION ALL
    SELECT 'capacite_renseignee', 'Capacite renseignee',
           (SELECT count(*) > 0 FROM contexte x WHERE x.capacity_tonnes > 0),
           true, 'La capacite du camion doit etre positive', 'vehicles'
    UNION ALL
    SELECT 'immobilisation', 'Aucune immobilisation ouverte',
           NOT EXISTS (SELECT 1 FROM public.immobilisations i
                         WHERE i.vehicle_id IN (p_vehicle, p_loader) AND i.statut = 'ouverte'),
           true, 'Le camion ou l''engin ne doit pas etre immobilise', 'immobilisations'
    UNION ALL
    SELECT 'affectation_concurrente', 'Aucune affectation concurrente',
           NOT EXISTS (SELECT 1 FROM public.trips t
                         WHERE t.id <> p_trip AND t.vehicle_id = p_vehicle
                           AND t.planned_date BETWEEN (SELECT planned_date FROM contexte) - 1 AND (SELECT planned_date FROM contexte) + 1
                           AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION',
                                          'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')),
           true, 'Le camion ne doit pas etre en cours de rotation physique (une rotation dechargee qui attend son rapprochement ou la validation de sa FR ne bloque pas, D-138)', 'trips'
    UNION ALL
    SELECT 'contrat_actif', 'Contrat applicable',
           (SELECT count(*) > 0 FROM contexte x
             WHERE x.contrat_id IS NOT NULL AND x.contrat_statut = 'actif'
               AND x.planned_date >= x.date_debut
               AND (x.date_fin IS NULL OR x.planned_date <= x.date_fin)),
           false, 'Contrat renseigne, actif et couvrant la date du voyage', 'contrats / vehicles'
    UNION ALL
    SELECT 'documents_valides', 'Documents du camion a jour',
           (SELECT count(*) = 4 FROM documents),
           false, 'Assurance, immatriculation, visite technique et autorisation de transport', 'vehicle_documents'
    UNION ALL
    SELECT 'hse_bloquant', 'Aucun blocage HSE',
           NOT EXISTS (SELECT 1 FROM unnest(ARRAY[p_vehicle, p_loader]) AS g(id)
                         CROSS JOIN LATERAL public.blocage_hse(g.id) b),
           coalesce((SELECT x.planned_date FROM contexte x) >= current_date, true),
           'Aucun defaut bloquant ouvert du controle avant depart ni, si le reglage l''exige, de defaut critique sur un pneu monte, pour le camion et l''engin de chargement (D-277) ; voyage passe saisi apres coup : signale sans bloquer, le depart est juge a son heure', 'defauts_vehicule / pneus'
    UNION ALL
    SELECT 'etat_connu', 'Etat du camion connu',
           NOT EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = p_vehicle AND v.status IS NULL)
           AND (SELECT count(*) FROM public.trips t WHERE t.vehicle_id = p_vehicle
                   AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')) <= 1,
           false, 'Statut du camion renseigne et au plus une rotation physique ouverte ; plusieurs rotations ouvertes signalent une rotation a clore ou a annuler (D-277)', 'vehicles / trips'
    UNION ALL
    SELECT 'arret_ouvert', 'Aucun arret ouvert',
           (SELECT a.id FROM public.arret_ouvert_camion(p_vehicle) a) IS NULL,
           false, 'Un arret declare est ouvert pour ce camion (D-231) : le clore avant de l''engager (D-277)', 'evenements_operationnels'
  )
  SELECT c.code, c.libelle, c.ok, c.bloquant, c.detail, c.source
    FROM controles c
   WHERE EXISTS (SELECT 1 FROM contexte)
   ORDER BY c.bloquant DESC, c.code;
$$;

-- 6. Etats de flotte (D-158), reprise de 20261203100000 : etat calcule D-277 ------------
CREATE OR REPLACE VIEW public.v_etats_flotte WITH (security_invoker = true) AS
WITH seuils AS (
  SELECT public.gps_parametre('gps_fraicheur_recente_secondes', 120) AS recente,
         public.gps_parametre('gps_fraicheur_hors_ligne_secondes', 900) AS hors_ligne,
         public.gps_parametre('gps_arret_kmh', 3) AS arret_kmh,
         public.gps_parametre('gps_immobilisation_prolongee_minutes', 30) AS immobilisation_min,
         public.gps_parametre('gps_rayon_arret_m', 50) AS rayon_m
), base AS (
  SELECT v.id AS vehicle_id, v.registration AS immatriculation, v.site_id, v.status::text AS statut_flotte, s.*,
         q.id AS position_id, q.capture_le, q.recu_le, q.latitude, q.longitude, q.vitesse_kmh, q.qualite,
         pq.capture_le AS prec_capture_le, pq.latitude AS prec_latitude, pq.longitude AS prec_longitude,
         r.recu_le AS derniere_reception_le, r.qualite AS derniere_qualite_recue,
         a.appareil_id, a.appareil_identifiant, a.derniere_communication
    FROM public.vehicles v
   CROSS JOIN seuils s
    LEFT JOIN LATERAL (
      SELECT p.id, p.capture_le, p.recu_le, p.latitude, p.longitude, p.vitesse_kmh, p.qualite FROM public.positions_gps p
       WHERE p.vehicle_id = v.id AND p.capture_le IS NOT NULL AND public.gps_position_qualifiee(p.qualite)
       ORDER BY p.capture_le DESC, p.id DESC LIMIT 1) q ON true
    LEFT JOIN LATERAL (
      SELECT p.capture_le, p.latitude, p.longitude FROM public.positions_gps p
       WHERE p.vehicle_id = v.id AND p.capture_le < q.capture_le AND public.gps_position_qualifiee(p.qualite)
       ORDER BY p.capture_le DESC, p.id DESC LIMIT 1) pq ON true
    LEFT JOIN LATERAL (
      SELECT p.recu_le, p.qualite FROM public.positions_gps p WHERE p.vehicle_id = v.id ORDER BY p.recu_le DESC, p.id DESC LIMIT 1) r ON true
    LEFT JOIN LATERAL (
      SELECT d.id AS appareil_id, d.device_id AS appareil_identifiant, d.derniere_communication
        FROM public.appareils_associations aa JOIN public.iot_devices d ON d.id = aa.appareil_id
       WHERE aa.vehicle_id = v.id AND aa.fin IS NULL ORDER BY aa.debut DESC LIMIT 1) a ON true
   WHERE v.status::text IS DISTINCT FROM 'sold'
), mouvement AS (
  SELECT b.*,
         CASE WHEN b.capture_le IS NOT NULL THEN greatest(0, floor(extract(epoch FROM now() - b.capture_le)))::bigint END AS age_s,
         CASE WHEN b.vitesse_kmh IS NOT NULL THEN b.vitesse_kmh >= b.arret_kmh
              WHEN b.prec_capture_le IS NOT NULL AND b.capture_le > b.prec_capture_le
                THEN public.gps_distance_m(b.prec_latitude, b.prec_longitude, b.latitude, b.longitude)
                     / extract(epoch FROM b.capture_le - b.prec_capture_le)::double precision * 3.6 >= b.arret_kmh END AS en_mouvement,
         (SELECT max(m.capture_le) FROM public.positions_gps m
           WHERE m.vehicle_id = b.vehicle_id AND public.gps_position_qualifiee(m.qualite)
             AND m.capture_le > b.capture_le - interval '24 hours' AND m.capture_le <= b.capture_le
             AND (m.vitesse_kmh >= b.arret_kmh OR public.gps_distance_m(m.latitude, m.longitude, b.latitude, b.longitude) > b.rayon_m)) AS dernier_mouvement_le
    FROM base b
), immobile AS (
  SELECT m.*,
         (SELECT min(n.capture_le) FROM public.positions_gps n
           WHERE n.vehicle_id = m.vehicle_id AND public.gps_position_qualifiee(n.qualite)
             AND n.capture_le > coalesce(m.dernier_mouvement_le, m.capture_le - interval '24 hours') AND n.capture_le <= m.capture_le) AS arret_depuis
    FROM mouvement m
), operationnel AS (
  SELECT i.*,
         im.id AS immobilisation_id, im.cause AS immobilisation_cause, im.debut AS immobilisation_debut,
         t.id AS trip_id, t.reference AS trip_reference, t.etat AS trip_etat,
         eo.etat AS eo_etat, eo.depuis AS eo_depuis, eo.motif AS eo_motif,
         EXISTS (SELECT 1 FROM public.postes_equipe pe JOIN public.postes po ON po.id = pe.poste_id
                  WHERE pe.vehicle_id = i.vehicle_id AND po.statut IN ('ouvert', 'en_cours')) AS en_poste
    FROM immobile i
    LEFT JOIN LATERAL (
      SELECT x.id, x.cause, x.debut FROM public.immobilisations x
       WHERE x.vehicle_id = i.vehicle_id AND x.statut = 'ouverte' ORDER BY x.debut DESC LIMIT 1) im ON true
    LEFT JOIN LATERAL (SELECT x.etat, x.depuis, x.motif FROM public.etat_operationnel_engin(i.vehicle_id) x) eo ON true
    LEFT JOIN LATERAL (
      SELECT tr.id, tr.reference, tr.etat FROM public.trips tr
       WHERE tr.vehicle_id = i.vehicle_id
         AND tr.etat IN ('ASSIGNED', 'AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')
       ORDER BY tr.planned_date DESC NULLS LAST, tr.created_at DESC NULLS LAST LIMIT 1) t ON true
), calc AS (
  SELECT o.*,
         CASE WHEN o.capture_le IS NULL OR o.age_s > o.hors_ligne OR o.en_mouvement IS NULL THEN 'inconnu'
              WHEN o.en_mouvement THEN 'mouvement'
              WHEN o.arret_depuis IS NOT NULL AND now() - o.arret_depuis >= make_interval(mins => o.immobilisation_min) THEN 'immobilisation_prolongee'
              ELSE 'arret' END AS deplacement,
         CASE WHEN greatest(o.derniere_reception_le, o.derniere_communication) IS NULL
                OR now() - greatest(o.derniere_reception_le, o.derniere_communication) > make_interval(secs => o.hors_ligne) THEN 'hors_ligne'
              WHEN o.capture_le IS NULL OR o.age_s > o.hors_ligne THEN 'indisponible'
              WHEN o.derniere_qualite_recue = 'imprecise' THEN 'imprecis'
              WHEN o.age_s > o.recente THEN 'ancien'
              ELSE 'actif' END AS gps_communication,
         o.eo_etat AS etat_operationnel
    FROM operationnel o
)
SELECT c.vehicle_id, c.immatriculation, c.site_id, si.name AS site_nom, c.statut_flotte,
       c.etat_operationnel, c.immobilisation_id, c.immobilisation_cause, c.immobilisation_debut,
       c.trip_id, c.trip_reference, c.trip_etat, c.en_poste,
       c.deplacement, c.arret_depuis, c.dernier_mouvement_le,
       c.gps_communication, c.position_id, c.latitude, c.longitude, c.vitesse_kmh, c.qualite, c.capture_le, c.recu_le, c.age_s,
       c.derniere_reception_le, c.derniere_qualite_recue, c.appareil_id, c.appareil_identifiant, c.derniere_communication,
       CASE WHEN c.etat_operationnel IN ('immobilise', 'indisponible') AND c.deplacement = 'mouvement' THEN 'immobilise_en_mouvement'
            WHEN c.etat_operationnel = 'bloque_hse' AND c.deplacement = 'mouvement' THEN 'bloque_en_mouvement'
            WHEN c.trip_etat IN ('LOADED', 'WEIGHED_OUT', 'IN_TRANSIT') AND c.deplacement = 'immobilisation_prolongee' THEN 'voyage_immobile'
            WHEN c.etat_operationnel = 'disponible' AND c.deplacement = 'mouvement' THEN 'mouvement_hors_service' END AS ecart,
       public.positions_lisibles() AS positions_visibles,
       now() AS calcule_le,
       c.eo_depuis AS etat_depuis, c.eo_motif AS etat_motif
  FROM calc c
  LEFT JOIN public.sites si ON si.id = c.site_id;
COMMENT ON VIEW public.v_etats_flotte IS 'D-158 (CDC 5.3) : par camion, deplacement (mouvement, arret, immobilisation_prolongee, inconnu) et GPS-communication (actif, imprecis, ancien, indisponible, hors_ligne) sur positions qualifiees, etat operationnel des sources metier (jamais du GPS ; neuf etats calcules par etat_operationnel_engin, D-277, avec etat_depuis et etat_motif ; engins vendus exclus, statut absent inclus), ecart (dont bloque_en_mouvement) ; seuils gps_* ; droits de l''appelant.';
REVOKE ALL ON public.v_etats_flotte FROM PUBLIC, anon;
GRANT SELECT ON public.v_etats_flotte TO authenticated, service_role;

-- 7. Dernieres positions (D-156), reprise de 20261203090000 : etat calcule, statut a part
CREATE OR REPLACE VIEW public.v_dernieres_positions WITH (security_invoker = true) AS
WITH derniere AS (
  SELECT DISTINCT ON (p.vehicle_id) p.*
    FROM public.positions_gps p
   WHERE p.vehicle_id IS NOT NULL
   ORDER BY p.vehicle_id, (p.qualite NOT IN ('aberrante', 'non_qualifiee')) DESC, p.capture_le DESC NULLS LAST, p.recu_le DESC, p.id DESC
), seuils AS (
  SELECT public.gps_parametre('gps_fraicheur_recente_secondes', 120) AS recente,
         public.gps_parametre('gps_fraicheur_hors_ligne_secondes', 900) AS hors_ligne,
         public.gps_parametre('gps_arret_kmh', 3) AS arret
), calc AS (
  SELECT d.*, CASE WHEN d.capture_le IS NOT NULL THEN greatest(0, floor(extract(epoch FROM now() - d.capture_le)))::bigint END AS age_s,
         (SELECT r.qualite FROM public.positions_gps r WHERE r.vehicle_id = d.vehicle_id ORDER BY r.recu_le DESC, r.id DESC LIMIT 1) AS qualite_derniere_recue,
         s.recente, s.hors_ligne, s.arret
    FROM derniere d CROSS JOIN seuils s
)
SELECT c.vehicle_id, v.registration AS immatriculation, v.site_id, si.name AS site_nom,
       (SELECT x.etat FROM public.etat_operationnel_engin(c.vehicle_id) x) AS etat_operationnel,
       c.id AS position_id, c.latitude, c.longitude, c.precision_m, c.vitesse_kmh, c.cap_deg, c.altitude_m,
       c.capture_le, c.recu_le, c.age_s,
       CASE WHEN c.age_s IS NULL OR c.age_s > c.hors_ligne THEN 'hors_ligne'
            WHEN c.age_s > c.recente THEN 'ancienne' ELSE 'recente' END AS fraicheur,
       (c.age_s IS NOT NULL AND c.age_s <= c.recente AND c.qualite NOT IN ('aberrante', 'non_qualifiee')) AS est_actuelle,
       c.qualite, c.motifs_qualite, c.source,
       CASE WHEN c.qualite_derniere_recue = 'aberrante' THEN 'anomalie'
            WHEN c.qualite IN ('aberrante', 'non_qualifiee') THEN 'non_qualifiee'
            WHEN c.age_s > c.recente THEN 'ancienne'
            WHEN c.vitesse_kmh IS NULL THEN 'non_qualifiee'
            WHEN c.vitesse_kmh >= c.arret THEN 'mouvement'
            ELSE 'arret' END AS etat_gps,
       c.appareil_id, a.device_id AS appareil_identifiant, a.type_appareil, a.statut AS appareil_statut,
       a.derniere_communication AS appareil_derniere_communication, a.niveau_batterie AS appareil_batterie,
       c.driver_id, dr.name AS chauffeur_nom,
       c.service_id, sv.ouvert_le AS service_ouvert_le, sv.fin_prevue_le AS service_fin_prevue_le,
       (sv.id IS NOT NULL AND sv.ferme_le IS NULL AND (sv.fin_prevue_le IS NULL OR now() < sv.fin_prevue_le)) AS service_en_cours,
       ws.display_name AS poste_libelle,
       t.id AS trip_id, t.reference AS trip_reference, t.etat AS trip_etat,
       v.status::text AS statut_flotte
  FROM calc c
  JOIN public.vehicles v ON v.id = c.vehicle_id
  LEFT JOIN public.sites si ON si.id = v.site_id
  LEFT JOIN public.iot_devices a ON a.id = c.appareil_id
  LEFT JOIN public.drivers dr ON dr.id = c.driver_id
  LEFT JOIN public.services_appareil sv ON sv.id = c.service_id
  LEFT JOIN public.postes po ON po.id = sv.poste_id
  LEFT JOIN public.work_shifts ws ON ws.id = po.shift_id
  LEFT JOIN LATERAL (
    SELECT tr.id, tr.reference, tr.etat FROM public.trips tr
     WHERE tr.vehicle_id = c.vehicle_id
       AND tr.etat IN ('ASSIGNED', 'AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN')
     ORDER BY tr.planned_date DESC NULLS LAST, tr.created_at DESC NULLS LAST LIMIT 1) t ON true;
COMMENT ON VIEW public.v_dernieres_positions IS 'D-156 : derniere position par camion, age et fraicheur sur l''heure de capture (seuils gps_fraicheur_*), qualite, etat GPS (CDC 7.1), appareil, chauffeur, service, rotation en cours ; etat_operationnel = etat calcule D-277 (le statut administratif est dans statut_flotte) ; droits de l''appelant (D-151).';
REVOKE ALL ON public.v_dernieres_positions FROM PUBLIC, anon;
GRANT SELECT ON public.v_dernieres_positions TO authenticated, service_role;
