-- =====================================================================
-- R3 (D-280), etapes 3 et 4 de la cartographie du 2026-12-07 :
-- (3) Fenetre du poste au lieu de la date calendaire : un voyage planifie
--     hier pour un shift qui traverse minuit (nuit 18h-06h) est encore
--     dans sa fenetre a 01h — les gardes qui ecartaient un voyage passe
--     l'ecartaient a tort. public.voyage_actif_ou_avenir (nouvelle) juge
--     sur public.fenetre_planification (fenetre du shift, minuit inclus,
--     heure de Conakry) ; reprises de garde_dispatch_disponibilite et
--     controles_avant_affectation (dernieres definitions 20270118090000).
-- (4) Le Dispatch ecarte ce que le serveur refuse deja : blocage HSE du
--     camion et de l'engin dans ressources_dispatch et
--     recommander_affectations (raisons affichees) ; chauffeur inapte
--     non propose (l'aptitude reste bloquante au serveur) ; regle unique
--     des rotations : statistiques_rotation lit le tonnage retenu
--     (v_tonnage_voyages) avec repli sur les tonnages declarés.
--
-- Additive et idempotente (CREATE OR REPLACE). Retour arriere : revert
-- (les definitions precedentes sont dans 20270118090000 et
-- 20261205110000, 20261202110000).
-- =====================================================================

CREATE OR REPLACE FUNCTION public.voyage_actif_ou_avenir(p_date date, p_shift_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT p_date >= current_date
      OR coalesce((SELECT f.fin FROM public.fenetre_planification(p_date, p_shift_id) f LIMIT 1),
                  (p_date + 1)::timestamp AT TIME ZONE 'Africa/Conakry') > now();
$$;
REVOKE EXECUTE ON FUNCTION public.voyage_actif_ou_avenir(date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.voyage_actif_ou_avenir(date, uuid) TO authenticated, service_role;
COMMENT ON FUNCTION public.voyage_actif_ou_avenir(date, uuid) IS
  'D-280 (R3) : le voyage est du jour ou a venir, ou sa fenetre de shift (fenetre_planification, minuit inclus) n''est pas encore close — un voyage de la nuit d''hier n''est pas un voyage passe a 01h.';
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
  IF public.voyage_actif_ou_avenir(NEW.planned_date, NEW.shift_id) THEN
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
    -- D-279 : chauffeur declare inapte a la prise de poste du jour et du quart du voyage,
    -- verifie a chaque ecriture des ressources, du jour ou du quart d'un voyage pas encore
    -- parti (revue R2 points 2 et 9 : changement de quart ou de camion compris).
    IF NEW.driver_id IS NOT NULL AND NEW.etat IN ('DRAFT', 'PLANNED', 'ASSIGNED')
       AND public.hse_aptitude_calculee(NEW.driver_id, NEW.planned_date, NEW.shift_id, NULL) = 'inapte' THEN
      RAISE EXCEPTION 'Chauffeur inapte (prise de poste HSE) : affectation refusee ; choisir un autre chauffeur'
        USING ERRCODE = '22023';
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

-- Declencheur (20261121210000) : le jour et le quart du voyage s'ajoutent aux colonnes
-- surveillees (un voyage deplace sur un autre quart ou un autre jour est rejuge).
DROP TRIGGER IF EXISTS garde_dispatch_disponibilite ON public.trips;
CREATE TRIGGER garde_dispatch_disponibilite BEFORE INSERT OR UPDATE OF vehicle_id, driver_id, loader_vehicle_id, planned_date, shift_id
  ON public.trips FOR EACH ROW EXECUTE FUNCTION public.garde_dispatch_disponibilite();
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
           public.habilitations_manquantes(p_driver, t.planned_date) AS habilitations_manquantes,
           -- Revue R2 point 3 : aptitude lue seulement avec le droit de la lire (trips, planning
           -- ou hse ; sans hse, pas avant la veille) ; sinon les deux controles D-279 sont omis.
           public.hse_aptitude_lisible(t.planned_date) AS aptitude_lisible,
           CASE WHEN public.hse_aptitude_lisible(t.planned_date)
                THEN public.hse_aptitude_calculee(p_driver, t.planned_date, t.shift_id, NULL) END AS aptitude
      FROM public.trips t
      LEFT JOIN public.vehicles v ON v.id = p_vehicle
      LEFT JOIN public.drivers d ON d.id = p_driver
      LEFT JOIN public.contrats c ON c.id = v.contrat_id
     WHERE t.id = p_trip AND public.voyage_permis(t.id)
       -- D-277 (contre-revue) : engin et chargeuse du perimetre de l'appelant, sinon aucun controle.
       AND (p_vehicle IS NULL OR public.site_permis((SELECT x.site_id FROM public.vehicles x WHERE x.id = p_vehicle)))
       AND (p_loader IS NULL OR public.site_permis((SELECT x.site_id FROM public.vehicles x WHERE x.id = p_loader)))
       -- D-279 : chauffeur du perimetre de l'appelant, sinon aucun controle (pas d'aptitude hors perimetre).
       AND (p_driver IS NULL OR public.site_permis((SELECT x.site_id FROM public.drivers x WHERE x.id = p_driver)))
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
                             WHERE EXISTS (SELECT 1 FROM public.tare_applicable(x.vehicule_id, x.planned_date) ta
                                            WHERE ta.id IS NOT NULL))),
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
           coalesce((SELECT public.voyage_actif_ou_avenir(x.planned_date, x.shift_id) FROM contexte x), true),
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
    UNION ALL
    SELECT 'aptitude_hse', 'Chauffeur non declare inapte',
           coalesce((SELECT x.aptitude FROM contexte x), 'en_attente') <> 'inapte',
           coalesce((SELECT public.voyage_actif_ou_avenir(x.planned_date, x.shift_id) FROM contexte x), true),
           'Chauffeur declare inapte a la prise de poste HSE du jour et du quart du voyage (D-279) : choisir un autre chauffeur', 'prise de poste HSE'
    UNION ALL
    SELECT 'prise_poste_hse', 'Prise de poste HSE faite',
           coalesce((SELECT x.aptitude FROM contexte x), 'en_attente') <> 'en_attente',
           false, 'Aucune prise de poste HSE enregistree pour ce chauffeur, ce jour et ce quart ; le depart est refuse si le reglage prise_poste_hse_exigee est actif (D-279)', 'prise de poste HSE'
  )
  SELECT c.code, c.libelle, c.ok, c.bloquant, c.detail, c.source
    FROM controles c
   WHERE EXISTS (SELECT 1 FROM contexte)
     AND (c.code NOT IN ('aptitude_hse', 'prise_poste_hse') OR coalesce((SELECT x.aptitude_lisible FROM contexte x), false))
   ORDER BY c.bloquant DESC, c.code;
$$;

-- =====================================================================
CREATE OR REPLACE FUNCTION public.recommander_affectations(
  p_site uuid,
  p_shift uuid,
  p_date date DEFAULT current_date,
  p_journaliser boolean DEFAULT true
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  pm jsonb;
  v_hist integer;
  v_alt integer;
  v_contrat_exige boolean;
  v_gps boolean := public.positions_lisibles();
  v_hors_ligne integer := public.gps_parametre('gps_fraicheur_hors_ligne_secondes', 900);
  v_engages text[] := ARRAY['AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION',
                            'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED'];
  v_journal boolean;
  v_site_ferme text;
  v_objectif record;
  v_obj_note numeric;
  v_obj_detail text;
  v_cycle numeric;
  v_cycle_n integer;
  v_temps_source text;
  v_camions jsonb;
  v_ecartes jsonb;
  v_chauffeurs jsonb;
  v_engins jsonb;
  v_dmax numeric;
  v_cmax numeric;
  v_sat_max numeric;
  v_besoin record;
  v_cand jsonb;
  v_c jsonb;
  v_chauffeur jsonb;
  v_note_cont numeric;
  v_det_cont text;
  v_criteres jsonb;
  v_liste jsonb;
  v_choix jsonb;
  v_engin jsonb;
  v_contraintes jsonb;
  v_reco jsonb;
  v_recos jsonb := '[]'::jsonb;
  v_sans jsonb := '[]'::jsonb;
  v_pris_camions uuid[] := '{}';
  v_pris_chauffeurs uuid[] := '{}';
  v_files jsonb := '{}'::jsonb;
  v_id uuid;
  v_empreinte text;
  v_rang integer := 0;
BEGIN
  IF NOT (public.has_module_view('trips') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit de lecture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  IF p_site IS NULL OR p_shift IS NULL OR p_date IS NULL THEN
    RAISE EXCEPTION 'Site, shift et date requis' USING ERRCODE = '22023';
  END IF;
  IF NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  -- Journal reserve a ceux qui peuvent decider ; un lecteur voit le calcul.
  v_journal := coalesce(p_journaliser, true) AND public.has_module_write('trips');

  SELECT jsonb_object_agg(code, valeur) INTO pm FROM public.dispatch_reco_parametres;
  pm := coalesce(pm, '{}'::jsonb);
  v_hist := coalesce((pm->>'historique_jours')::integer, 14);
  v_alt := coalesce((pm->>'alternatives')::integer, 3);
  v_contrat_exige := coalesce((pm->>'contrat_exige')::numeric, 1) = 1;

  v_site_ferme := public.site_ferme_le(p_site, p_date);

  -- Objectif du shift (derniere version) : priorite des besoins.
  SELECT o.tonnes_cible, o.voyages_cible, o.tonnes_livrees, o.voyages_livres, o.voyages_en_cours INTO v_objectif
    FROM public.v_realisation_objectifs o
   WHERE o.date_plan = p_date AND o.site_id = p_site AND o.shift_id = p_shift
   ORDER BY o.version DESC LIMIT 1;
  IF NOT FOUND THEN
    v_obj_note := NULL; v_obj_detail := 'Aucun objectif saisi pour ce shift';
  ELSIF v_objectif.voyages_cible IS NOT NULL THEN
    v_obj_note := CASE WHEN v_objectif.voyages_livres + v_objectif.voyages_en_cours < v_objectif.voyages_cible THEN 1 ELSE 0 END;
    v_obj_detail := (v_objectif.voyages_livres + v_objectif.voyages_en_cours) || ' voyages livres ou en cours sur ' || v_objectif.voyages_cible || ' vises';
  ELSIF v_objectif.tonnes_cible IS NOT NULL THEN
    v_obj_note := CASE WHEN v_objectif.tonnes_livrees < v_objectif.tonnes_cible THEN 1 ELSE 0 END;
    v_obj_detail := v_objectif.tonnes_livrees || ' t livrees sur ' || v_objectif.tonnes_cible || ' t visees';
  ELSE
    v_obj_note := NULL; v_obj_detail := 'Objectif sans tonnage ni nombre de voyages';
  END IF;

  -- Temps estime : temps de cycle mesure seulement (jamais suppose).
  SELECT avg(x.cycle_min), count(x.cycle_min)::integer INTO v_cycle, v_cycle_n
    FROM public.durees_voyages(p_date - v_hist, p_date - 1) x
   WHERE x.departure_site_id = p_site AND x.shift_id = p_shift;
  v_temps_source := CASE WHEN v_cycle_n > 0
    THEN 'temps de cycle mesure (durees_voyages, ' || v_cycle_n || ' rotations sur ' || v_hist || ' jours, meme site et shift)'
    ELSE 'inconnu : aucun temps de cycle mesure sur ' || v_hist || ' jours (indicateurs du lot cycles a raccorder)' END;

  -- Camions du site : bloquants explicites, notes de base.
  WITH base AS (
    SELECT v.id, v.registration, v.capacity_tonnes, v.status::text AS statut,
           (SELECT i.cause FROM public.immobilisations i WHERE i.vehicle_id = v.id AND i.statut = 'ouverte' LIMIT 1) AS immobilisation,
           (SELECT t.reference FROM public.trips t WHERE t.vehicle_id = v.id AND t.etat = ANY (v_engages)
               AND t.planned_date BETWEEN p_date - 1 AND p_date + 1 LIMIT 1) AS engage,
           EXISTS (SELECT 1 FROM public.contrats c WHERE c.id = v.contrat_id AND c.statut = 'actif'
                     AND p_date >= c.date_debut AND (c.date_fin IS NULL OR p_date <= c.date_fin)) AS contrat_ok,
           (SELECT count(*) FROM public.trips t WHERE t.vehicle_id = v.id AND t.planned_date = p_date
               AND t.shift_id = p_shift AND t.etat NOT IN ('CANCELLED', 'REJECTED'))::integer AS nb_shift,
           EXISTS (SELECT 1 FROM public.tare_applicable(v.id, p_date) ta WHERE ta.id IS NOT NULL) AS tare,
           (SELECT count(DISTINCT vd.document_type) FROM public.vehicle_documents vd
             WHERE vd.vehicle_id = v.id AND vd.status = 'active'
               AND vd.document_type IN ('insurance', 'registration', 'technical_inspection', 'transport_license')
               AND (vd.expiry_date IS NULL OR vd.expiry_date >= p_date))::integer AS docs,
           (SELECT t.driver_id FROM public.trips t WHERE t.vehicle_id = v.id AND t.planned_date = p_date
               AND t.shift_id = p_shift AND t.driver_id IS NOT NULL AND t.etat NOT IN ('CANCELLED', 'REJECTED')
             ORDER BY t.shift_sequence DESC NULLS LAST, t.reference DESC LIMIT 1) AS volant,
           (SELECT t.driver_id FROM public.trips t WHERE t.vehicle_id = v.id AND t.driver_id IS NOT NULL
               AND t.planned_date BETWEEN p_date - v_hist AND p_date - 1 AND t.etat NOT IN ('CANCELLED', 'REJECTED')
             GROUP BY t.driver_id ORDER BY count(*) DESC, t.driver_id LIMIT 1) AS habituel,
           g.km AS gps_km, g.age_min AS gps_age_min,
           ref.km AS ref_km, ref.detail AS ref_detail
      FROM public.vehicles v
      LEFT JOIN public.sites s ON s.id = p_site
      LEFT JOIN LATERAL (
        SELECT round((public.gps_distance_m(p.latitude::double precision, p.longitude::double precision,
                                            s.latitude::double precision, s.longitude::double precision) / 1000)::numeric, 2) AS km,
               round(extract(epoch FROM now() - p.capture_le)::numeric / 60) AS age_min
          FROM public.positions_gps p
         WHERE v_gps AND s.latitude IS NOT NULL AND s.longitude IS NOT NULL AND p.vehicle_id = v.id
           AND p.capture_le IS NOT NULL AND p.capture_le >= now() - make_interval(secs => v_hors_ligne)
           AND public.gps_position_qualifiee(p.qualite)
         ORDER BY p.capture_le DESC, p.id DESC LIMIT 1) g ON true
      LEFT JOIN LATERAL (
        SELECT CASE WHEN l.arrival_site_id = p_site THEN 0 ELSE coalesce(d1.distance_km, d2.distance_km) END AS km,
               CASE WHEN l.arrival_site_id = p_site THEN 'dernier voyage ' || l.reference || ' termine au point de chargement'
                    WHEN d1.distance_km IS NOT NULL THEN 'distance de reference depuis la destination du voyage ' || l.reference
                    WHEN d2.distance_km IS NOT NULL THEN 'distance de reference (sens inverse) depuis la destination du voyage ' || l.reference
               END AS detail
          FROM (SELECT t.reference, t.arrival_site_id FROM public.trips t
                 WHERE t.vehicle_id = v.id AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
                   AND t.planned_date BETWEEN p_date - 1 AND p_date
                 ORDER BY t.actual_arrival_time DESC NULLS LAST, t.etat_modifie_le DESC NULLS LAST LIMIT 1) l
          LEFT JOIN public.distances_reference d1 ON d1.actif AND d1.site_depart_id = l.arrival_site_id AND d1.site_arrivee_id = p_site
          LEFT JOIN public.distances_reference d2 ON d2.actif AND d2.site_depart_id = p_site AND d2.site_arrivee_id = l.arrival_site_id) ref ON true
     WHERE v.vehicle_type::text IN ('tipper', 'flatbed') AND v.status::text <> 'sold'
       AND (v.site_id = p_site OR v.site_id IS NULL) AND public.vehicule_permis(v.id)
  ), qualifies AS (
    SELECT b.*,
           CASE WHEN b.statut <> 'active' THEN 'Statut de flotte : ' || b.statut
                WHEN b.immobilisation IS NOT NULL THEN 'Immobilisation ouverte : ' || b.immobilisation
                WHEN EXISTS (SELECT 1 FROM public.blocage_hse(b.id)) THEN 'Bloque HSE : ' || coalesce((SELECT h.motif FROM public.blocage_hse(b.id) h LIMIT 1), 'defaut bloquant')
                WHEN b.engage IS NOT NULL THEN 'En rotation (voyage ' || b.engage || ') : reaffectation dynamique = niveau 3, non active'
                WHEN NOT (b.capacity_tonnes > 0) THEN 'Capacite non renseignee'
                WHEN v_contrat_exige AND NOT b.contrat_ok THEN 'Aucun contrat actif couvrant la date (contrat exige)'
           END AS bloquant,
           coalesce(b.gps_km, b.ref_km) AS approche_km,
           CASE WHEN b.gps_km IS NOT NULL THEN 'estimee_gps'
                WHEN b.ref_km IS NOT NULL THEN 'distance_reference' ELSE 'inconnue' END AS approche_source,
           CASE WHEN b.gps_km IS NOT NULL THEN 'Estimation GPS a vol d''oiseau, position de il y a ' || b.gps_age_min || ' min'
                WHEN b.ref_km IS NOT NULL THEN b.ref_detail
                WHEN NOT v_gps THEN 'Position non lisible (droits GPS) et aucune distance de reference'
                ELSE 'Aucune position recente ni distance de reference' END AS approche_detail
      FROM base b
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'id', q.id, 'immatriculation', q.registration, 'capacite', q.capacity_tonnes, 'nb_shift', q.nb_shift,
           'tare', q.tare, 'docs', q.docs, 'contrat_ok', q.contrat_ok, 'volant', q.volant, 'habituel', q.habituel,
           'approche_km', q.approche_km, 'approche_source', q.approche_source, 'approche_detail', q.approche_detail)
           ORDER BY q.registration, q.id) FILTER (WHERE q.bloquant IS NULL), '[]'::jsonb),
         coalesce(jsonb_agg(jsonb_build_object('camion_id', q.id, 'camion', q.registration, 'raison', q.bloquant)
           ORDER BY q.registration, q.id) FILTER (WHERE q.bloquant IS NOT NULL), '[]'::jsonb)
    INTO v_camions, v_ecartes
    FROM qualifies q;

  SELECT max((c->>'approche_km')::numeric), max((c->>'capacite')::numeric) INTO v_dmax, v_cmax
    FROM jsonb_array_elements(v_camions) c;

  -- Chauffeurs eligibles (contraintes bloquantes de securite verifiees ici,
  -- et de nouveau par decider_affectation et ses gardes).
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'nom', d.name,
           'occupe_camion', (SELECT t.vehicle_id FROM public.trips t WHERE t.driver_id = d.id AND t.planned_date = p_date
                               AND t.shift_id = p_shift AND t.vehicle_id IS NOT NULL AND t.etat NOT IN ('CANCELLED', 'REJECTED') LIMIT 1),
           'engage_camion', (SELECT t.vehicle_id FROM public.trips t WHERE t.driver_id = d.id AND t.etat = ANY (v_engages)
                               AND t.planned_date BETWEEN p_date - 1 AND p_date + 1 LIMIT 1))
           ORDER BY d.name, d.id), '[]'::jsonb)
    INTO v_chauffeurs
    FROM public.drivers d
   WHERE d.status::text = 'active' AND d.license_expiry >= p_date
     AND (d.site_id = p_site OR d.site_id IS NULL) AND public.site_permis(d.site_id)
     AND public.habilitations_manquantes(d.id, p_date) IS NULL
     AND public.aptitude_chauffeur(d.id, p_date, p_shift) IS DISTINCT FROM 'inapte';

  SELECT coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'immatriculation', v.registration,
           'file', (SELECT count(*) FROM public.trips t WHERE t.loader_vehicle_id = v.id AND t.etat IN ('AT_LOADING', 'LOADING'))::integer)
           ORDER BY v.registration, v.id), '[]'::jsonb)
    INTO v_engins
    FROM public.vehicles v
   WHERE v.vehicle_type::text IN ('loader', 'excavator') AND v.status::text = 'active'
     AND (v.site_id = p_site OR v.site_id IS NULL) AND public.vehicule_permis(v.id)
     AND NOT EXISTS (SELECT 1 FROM public.immobilisations i WHERE i.vehicle_id = v.id AND i.statut = 'ouverte')
     -- Revue R3 : un engin de chargement bloque HSE n'est jamais recommande.
     AND NOT EXISTS (SELECT 1 FROM public.blocage_hse(v.id));
  SELECT coalesce(jsonb_object_agg(e->>'id', (e->>'file')::integer), '{}'::jsonb) INTO v_files FROM jsonb_array_elements(v_engins) e;

  SELECT max(n) INTO v_sat_max FROM (
    SELECT count(*) AS n FROM public.trips t
     WHERE t.etat IN ('LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN')
       AND t.arrival_site_id IN (SELECT t2.arrival_site_id FROM public.trips t2 WHERE t2.planned_date = p_date
                                   AND t2.departure_site_id = p_site AND t2.shift_id = p_shift)
     GROUP BY t.arrival_site_id) s;

  -- Besoins : voyages prepares du shift, par priorite (objectif, saturation).
  FOR v_besoin IN
    WITH b AS (
      SELECT t.id, t.reference, t.etat, t.arrival_site_id, s.name AS destination, t.loader_vehicle_id, t.shift_sequence,
             public.site_ferme_le(t.arrival_site_id, p_date) AS dest_fermee,
             (SELECT count(*) FROM public.trips x WHERE x.arrival_site_id = t.arrival_site_id
                 AND x.etat IN ('LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN'))::numeric AS en_route
        FROM public.trips t
        LEFT JOIN public.sites s ON s.id = t.arrival_site_id
       WHERE t.planned_date = p_date AND t.departure_site_id = p_site AND t.shift_id = p_shift
         AND t.etat IN ('DRAFT', 'PLANNED') AND NOT public.voyage_suspendu(t.id)
    ), n AS (
      SELECT b.*, jsonb_build_array(
               public.dispatch_reco_critere('objectif', 'Respect de l''objectif du shift', coalesce((pm->>'poids_objectif')::numeric, 0), v_obj_note, v_obj_detail),
               public.dispatch_reco_critere('saturation', 'Saturation de la destination', coalesce((pm->>'poids_saturation')::numeric, 0),
                 CASE WHEN b.arrival_site_id IS NULL THEN NULL WHEN coalesce(v_sat_max, 0) = 0 THEN 1 ELSE 1 - b.en_route / v_sat_max END,
                 CASE WHEN b.arrival_site_id IS NULL THEN 'Destination non renseignee'
                      ELSE b.en_route || ' voyage(s) en route vers ' || coalesce(b.destination, 'la destination') END)) AS criteres
        FROM b
    )
    SELECT n.*, public.dispatch_reco_score(n.criteres) AS priorite FROM n
     ORDER BY public.dispatch_reco_score(n.criteres) DESC NULLS LAST, n.shift_sequence NULLS LAST, n.reference, n.id
  LOOP
    v_rang := v_rang + 1;
    IF v_site_ferme IS NOT NULL THEN
      v_sans := v_sans || jsonb_build_object('trip_id', v_besoin.id, 'reference', v_besoin.reference, 'raison', 'Point de chargement ferme : ' || v_site_ferme);
      CONTINUE;
    END IF;
    IF v_besoin.dest_fermee IS NOT NULL THEN
      v_sans := v_sans || jsonb_build_object('trip_id', v_besoin.id, 'reference', v_besoin.reference, 'raison', 'Destination fermee : ' || v_besoin.dest_fermee);
      CONTINUE;
    END IF;

    -- Candidats : camion non retenu, chauffeur eligible et libre.
    v_liste := '[]'::jsonb;
    FOR v_c IN SELECT c FROM jsonb_array_elements(v_camions) c WHERE NOT ((c->>'id')::uuid = ANY (v_pris_camions)) LOOP
      v_chauffeur := NULL;
      -- Chauffeur au volant, puis habituel, s'il est eligible et libre.
      SELECT ch INTO v_chauffeur FROM jsonb_array_elements(v_chauffeurs) ch
       WHERE (ch->>'id') IN (v_c->>'volant', v_c->>'habituel')
         AND NOT ((ch->>'id')::uuid = ANY (v_pris_chauffeurs))
         AND (ch->>'occupe_camion' IS NULL OR ch->>'occupe_camion' = v_c->>'id')
         AND (ch->>'engage_camion' IS NULL OR ch->>'engage_camion' = v_c->>'id')
       ORDER BY ((ch->>'id') = v_c->>'volant') DESC LIMIT 1;
      IF v_chauffeur IS NOT NULL THEN
        IF (v_chauffeur->>'id') = v_c->>'volant' THEN
          v_note_cont := 1; v_det_cont := v_chauffeur->>'nom' || ' est deja au volant de ce camion sur le shift';
        ELSE
          v_note_cont := 0.75; v_det_cont := v_chauffeur->>'nom' || ' est le chauffeur habituel (' || v_hist || ' jours)';
        END IF;
      ELSE
        SELECT ch INTO v_chauffeur FROM jsonb_array_elements(v_chauffeurs) ch
         WHERE NOT ((ch->>'id')::uuid = ANY (v_pris_chauffeurs))
           AND ch->>'occupe_camion' IS NULL AND ch->>'engage_camion' IS NULL
         ORDER BY ch->>'nom', ch->>'id' LIMIT 1;
        v_note_cont := 0; v_det_cont := 'Aucun historique de ' || coalesce(v_chauffeur->>'nom', '?') || ' sur ce camion';
      END IF;
      CONTINUE WHEN v_chauffeur IS NULL;

      v_criteres := jsonb_build_array(
        public.dispatch_reco_critere('disponibilite', 'Disponibilite', coalesce((pm->>'poids_disponibilite')::numeric, 0),
          1 / (1 + (v_c->>'nb_shift')::numeric), (v_c->>'nb_shift') || ' voyage(s) deja planifie(s) sur le shift'),
        public.dispatch_reco_critere('approche', 'Approche du point de chargement', coalesce((pm->>'poids_approche')::numeric, 0),
          CASE WHEN v_c->>'approche_km' IS NULL THEN NULL WHEN coalesce(v_dmax, 0) = 0 THEN 1
               ELSE 1 - (v_c->>'approche_km')::numeric / v_dmax END,
          CASE WHEN v_c->>'approche_km' IS NULL THEN v_c->>'approche_detail'
               ELSE (v_c->>'approche_km') || ' km (' || (v_c->>'approche_detail') || ')' END),
        public.dispatch_reco_critere('capacite', 'Capacite', coalesce((pm->>'poids_capacite')::numeric, 0),
          (v_c->>'capacite')::numeric / nullif(v_cmax, 0), (v_c->>'capacite') || ' t'),
        public.dispatch_reco_critere('tare', 'Tare de reference validee', coalesce((pm->>'poids_tare')::numeric, 0),
          CASE WHEN (v_c->>'tare')::boolean THEN 1 ELSE 0 END,
          CASE WHEN (v_c->>'tare')::boolean THEN 'Tare validee applicable' ELSE 'Aucune tare validee : derogation motivee requise (D-095)' END),
        public.dispatch_reco_critere('continuite', 'Continuite chauffeur et camion', coalesce((pm->>'poids_continuite')::numeric, 0), v_note_cont, v_det_cont),
        public.dispatch_reco_critere('conformite', 'Documents du camion', coalesce((pm->>'poids_conformite')::numeric, 0),
          (v_c->>'docs')::numeric / 4, (v_c->>'docs') || ' document(s) valide(s) sur 4'));
      v_liste := v_liste || jsonb_build_object('camion_id', v_c->>'id', 'camion', v_c->>'immatriculation',
        'chauffeur_id', v_chauffeur->>'id', 'chauffeur', v_chauffeur->>'nom', 'capacite', (v_c->>'capacite')::numeric,
        'tare', (v_c->>'tare')::boolean, 'contrat_ok', (v_c->>'contrat_ok')::boolean,
        'approche_km', (v_c->>'approche_km')::numeric, 'approche_source', v_c->>'approche_source',
        'score', public.dispatch_reco_score(v_criteres), 'criteres', v_criteres);
    END LOOP;

    SELECT coalesce(jsonb_agg(x ORDER BY (x->>'score')::numeric DESC NULLS LAST, x->>'camion', x->>'camion_id'), '[]'::jsonb)
      INTO v_liste FROM jsonb_array_elements(v_liste) x;
    IF jsonb_array_length(v_liste) = 0 THEN
      v_sans := v_sans || jsonb_build_object('trip_id', v_besoin.id, 'reference', v_besoin.reference,
        'raison', CASE WHEN jsonb_array_length(v_camions) = 0 THEN 'Aucun camion disponible sans contrainte bloquante'
                       ELSE 'Plus de couple camion et chauffeur disponible pour ce shift' END);
      CONTINUE;
    END IF;
    v_choix := v_liste->0;

    -- Engin de chargement : celui du voyage, sinon la file la plus courte.
    v_engin := NULL;
    IF v_besoin.loader_vehicle_id IS NOT NULL THEN
      SELECT e INTO v_engin FROM jsonb_array_elements(v_engins) e WHERE (e->>'id')::uuid = v_besoin.loader_vehicle_id;
    END IF;
    IF v_engin IS NULL THEN
      SELECT e INTO v_engin FROM jsonb_array_elements(v_engins) e
       ORDER BY (v_files->>(e->>'id'))::integer, e->>'immatriculation', e->>'id' LIMIT 1;
    END IF;
    IF v_engin IS NOT NULL THEN
      v_files := jsonb_set(v_files, ARRAY[v_engin->>'id'], to_jsonb((v_files->>(v_engin->>'id'))::integer + 1));
    END IF;

    v_contraintes := jsonb_build_array(
      jsonb_build_object('code', 'camion_disponible', 'libelle', 'Camion actif, non immobilise, hors rotation', 'ok', true, 'bloquant', true),
      jsonb_build_object('code', 'capacite', 'libelle', 'Capacite renseignee', 'ok', true, 'bloquant', true),
      jsonb_build_object('code', 'chauffeur', 'libelle', 'Chauffeur actif, permis valide, habilite, libre', 'ok', true, 'bloquant', true),
      jsonb_build_object('code', 'contrat', 'libelle', 'Contrat actif couvrant la date', 'ok', (v_choix->>'contrat_ok')::boolean, 'bloquant', v_contrat_exige),
      jsonb_build_object('code', 'tare', 'libelle', 'Tare validee (sinon derogation motivee)', 'ok', (v_choix->>'tare')::boolean, 'bloquant', false),
      jsonb_build_object('code', 'sites_ouverts', 'libelle', 'Point de chargement et destination ouverts', 'ok', true, 'bloquant', true),
      jsonb_build_object('code', 'engin', 'libelle', 'Engin de chargement disponible', 'ok', v_engin IS NOT NULL, 'bloquant', false));

    v_reco := jsonb_build_object(
      'trip_id', v_besoin.id, 'reference', v_besoin.reference, 'rang_besoin', v_rang,
      'priorite', v_besoin.priorite, 'criteres_besoin', v_besoin.criteres,
      'point_chargement_id', p_site, 'destination_id', v_besoin.arrival_site_id, 'destination', v_besoin.destination,
      'camion_id', v_choix->>'camion_id', 'camion', v_choix->>'camion',
      'chauffeur_id', v_choix->>'chauffeur_id', 'chauffeur', v_choix->>'chauffeur',
      'engin_id', v_engin->>'id', 'engin', v_engin->>'immatriculation',
      'file_engin', CASE WHEN v_engin IS NOT NULL THEN (v_files->>(v_engin->>'id'))::integer - 1 END,
      'score', v_choix->'score', 'criteres', v_choix->'criteres',
      'temps_estime_min', CASE WHEN v_cycle_n > 0 THEN round(v_cycle, 1) END, 'temps_source', v_temps_source,
      'approche_km', v_choix->'approche_km', 'approche_source', v_choix->>'approche_source',
      'contraintes', v_contraintes, 'derogation_tare_requise', NOT (v_choix->>'tare')::boolean,
      'favorables', (SELECT coalesce(jsonb_agg(c->>'libelle' || ' : ' || (c->>'detail')), '[]'::jsonb) FROM jsonb_array_elements(v_choix->'criteres') c WHERE c->>'sens' = 'favorable'),
      'defavorables', (SELECT coalesce(jsonb_agg(c->>'libelle' || ' : ' || (c->>'detail')), '[]'::jsonb) FROM jsonb_array_elements(v_choix->'criteres') c WHERE c->>'sens' = 'defavorable'),
      'non_evalues', (SELECT coalesce(jsonb_agg(c->>'libelle' || ' : ' || (c->>'detail')), '[]'::jsonb) FROM jsonb_array_elements(v_choix->'criteres') c WHERE c->>'sens' = 'non_evalue'),
      'alternatives', (SELECT coalesce(jsonb_agg(jsonb_build_object('camion_id', a->>'camion_id', 'camion', a->>'camion',
                          'chauffeur_id', a->>'chauffeur_id', 'chauffeur', a->>'chauffeur', 'score', a->'score',
                          'ecart', round((v_choix->>'score')::numeric - (a->>'score')::numeric, 1),
                          'approche_km', a->'approche_km', 'criteres', a->'criteres') ORDER BY o), '[]'::jsonb)
                         FROM jsonb_array_elements(v_liste) WITH ORDINALITY AS l(a, o) WHERE o BETWEEN 2 AND v_alt + 1));

    v_pris_camions := v_pris_camions || (v_choix->>'camion_id')::uuid;
    v_pris_chauffeurs := v_pris_chauffeurs || (v_choix->>'chauffeur_id')::uuid;

    v_id := NULL;
    IF v_journal THEN
      v_empreinte := md5(concat_ws('|', v_besoin.id, v_choix->>'camion_id', v_choix->>'chauffeur_id', v_engin->>'id',
                                   v_choix->>'score', v_temps_source));
      SELECT r.id INTO v_id FROM public.recommandations_dispatch r
       WHERE r.trip_id = v_besoin.id AND r.statut = 'proposee' AND r.empreinte = v_empreinte;
      IF v_id IS NULL THEN
        UPDATE public.recommandations_dispatch
           SET statut = 'perimee', motif = 'Recalculee : nouvelle recommandation', clos_par = auth.uid(), clos_le = now()
         WHERE trip_id = v_besoin.id AND statut = 'proposee';
        INSERT INTO public.recommandations_dispatch (trip_id, date_plan, site_id, shift_id, vehicle_id, driver_id, loader_vehicle_id,
          destination_id, score, temps_estime_min, temps_source, empreinte, detail, cree_par)
        VALUES (v_besoin.id, p_date, p_site, p_shift, (v_choix->>'camion_id')::uuid, (v_choix->>'chauffeur_id')::uuid,
          (v_engin->>'id')::uuid, v_besoin.arrival_site_id, (v_choix->>'score')::numeric,
          CASE WHEN v_cycle_n > 0 THEN round(v_cycle, 1) END, v_temps_source, v_empreinte, v_reco, auth.uid())
        RETURNING id INTO v_id;
      END IF;
    END IF;
    v_reco := v_reco || jsonb_build_object('recommandation_id', v_id);
    -- Instantane a transmettre tel quel a affecter_voyage (decision « acceptee »).
    v_reco := v_reco || jsonb_build_object('instantane', jsonb_build_object(
      'source', 'serveur', 'recommandation_id', v_id,
      'camion_id', v_choix->>'camion_id', 'chauffeur_id', v_choix->>'chauffeur_id', 'engin_id', v_engin->>'id',
      'camion', v_choix->>'camion', 'chauffeur', v_choix->>'chauffeur', 'engin', v_engin->>'immatriculation',
      'capacite', v_choix->'capacite', 'score', v_choix->'score',
      'duree', CASE WHEN v_cycle_n > 0 THEN round(v_cycle, 1) END, 'temps_source', v_temps_source,
      'contraintes', v_contraintes, 'explications', v_reco->'favorables'));
    v_recos := v_recos || v_reco;
  END LOOP;

  RETURN jsonb_build_object(
    'niveau', 2, 'decision', 'humaine', 'calcule_le', now(), 'date', p_date, 'site_id', p_site, 'shift_id', p_shift,
    'journalise', v_journal,
    'parametres', (SELECT jsonb_agg(jsonb_build_object('code', p.code, 'groupe', p.groupe, 'libelle', p.libelle,
                     'valeur', p.valeur, 'a_confirmer', p.a_confirmer) ORDER BY p.groupe, p.code) FROM public.dispatch_reco_parametres p),
    'poids_a_confirmer', EXISTS (SELECT 1 FROM public.dispatch_reco_parametres p WHERE p.a_confirmer),
    'recommandations', v_recos, 'sans_recommandation', v_sans, 'camions_ecartes', v_ecartes,
    'temps_source', v_temps_source);
END;
$$;
REVOKE ALL ON FUNCTION public.recommander_affectations(uuid, uuid, date, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.recommander_affectations(uuid, uuid, date, boolean) TO authenticated;
COMMENT ON FUNCTION public.recommander_affectations(uuid, uuid, date, boolean) IS
  'D-163 : recommandations d''affectation calculees au serveur (A10), deterministes et expliquees ; aucune decision prise ; journal des propositions pour les comptes qui peuvent decider.';
CREATE OR REPLACE FUNCTION public.ressources_dispatch(p_date date, p_site uuid, p_shift uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_gps boolean := public.positions_lisibles();
  v_recente integer := public.gps_parametre('gps_fraicheur_recente_secondes', 120);
  v_hors_ligne integer := public.gps_parametre('gps_fraicheur_hors_ligne_secondes', 900);
  v_engages text[] := ARRAY['AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION',
                            'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED'];
  r jsonb := '{}'::jsonb;
BEGIN
  IF NOT (public.has_module_view('trips') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit de lecture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  IF p_date IS NULL OR p_site IS NULL OR p_shift IS NULL THEN
    RAISE EXCEPTION 'Date, site et shift requis' USING ERRCODE = '22023';
  END IF;
  IF NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
  END IF;

  r := jsonb_build_object('date', p_date, 'site_id', p_site, 'shift_id', p_shift, 'calcule_le', now(),
    'poste', (SELECT jsonb_build_object('id', p.id, 'statut', p.statut) FROM public.postes p
               WHERE p.date_poste = p_date AND p.site_id = p_site AND p.shift_id = p_shift));

  -- Camions : un seul etat par camion, dans cet ordre de priorite.
  r := r || jsonb_build_object('camions', coalesce((
    SELECT jsonb_agg(jsonb_build_object(
             'id', c.id, 'immatriculation', c.registration, 'capacite_t', c.capacity_tonnes,
             'etat', c.etat, 'detail', c.detail, 'voyages_shift', c.nb_shift,
             'tare_validee', c.tare, 'position', c.position) ORDER BY c.rang_etat, c.registration)
      FROM (
        SELECT v.id, v.registration, v.capacity_tonnes,
               CASE WHEN im.cause IS NOT NULL THEN 'immobilise'
                    WHEN bh.motif IS NOT NULL THEN 'bloque_hse'
                    WHEN v.status::text <> 'active' THEN 'indisponible'
                    WHEN en.reference IS NOT NULL THEN 'en_rotation'
                    WHEN af.reference IS NOT NULL THEN 'affecte'
                    ELSE 'disponible' END AS etat,
               CASE WHEN im.cause IS NOT NULL THEN 1 WHEN bh.motif IS NOT NULL THEN 2 WHEN v.status::text <> 'active' THEN 3
                    WHEN en.reference IS NOT NULL THEN 4 WHEN af.reference IS NOT NULL THEN 5 ELSE 0 END AS rang_etat,
               coalesce('Bloque HSE : ' || bh.motif, 'Immobilisation ouverte : ' || im.cause, CASE WHEN v.status::text <> 'active' THEN 'Statut de flotte : ' || v.status::text END,
                        'Voyage ' || en.reference || ' (' || en.etat || ')', 'Affecte au voyage ' || af.reference) AS detail,
               (SELECT count(*) FROM public.trips t WHERE t.vehicle_id = v.id AND t.planned_date = p_date
                   AND t.shift_id = p_shift AND t.etat NOT IN ('CANCELLED', 'REJECTED'))::integer AS nb_shift,
               EXISTS (SELECT 1 FROM public.tare_applicable(v.id, p_date) ta WHERE ta.id IS NOT NULL) AS tare,
               CASE WHEN NOT v_gps THEN jsonb_build_object('lisible', false)
                    WHEN g.capture_le IS NULL THEN jsonb_build_object('lisible', true, 'fraicheur', 'aucune')
                    ELSE jsonb_build_object('lisible', true, 'latitude', g.latitude, 'longitude', g.longitude,
                           'capture_le', g.capture_le, 'age_s', g.age_s, 'qualite', g.qualite,
                           'fraicheur', CASE WHEN g.age_s > v_hors_ligne THEN 'hors_ligne'
                                             WHEN g.age_s > v_recente THEN 'ancienne' ELSE 'recente' END) END AS position
          FROM public.vehicles v
          LEFT JOIN LATERAL (SELECT i.cause FROM public.immobilisations i
                              WHERE i.vehicle_id = v.id AND i.statut = 'ouverte' ORDER BY i.debut DESC LIMIT 1) im ON true
          LEFT JOIN LATERAL (SELECT b.motif FROM public.blocage_hse(v.id) b LIMIT 1) bh ON true
          LEFT JOIN LATERAL (SELECT t.reference, t.etat FROM public.trips t
                              WHERE t.vehicle_id = v.id AND t.etat = ANY (v_engages)
                                AND t.planned_date BETWEEN p_date - 1 AND p_date + 1
                              ORDER BY t.etat_modifie_le DESC NULLS LAST LIMIT 1) en ON true
          LEFT JOIN LATERAL (SELECT t.reference FROM public.trips t
                              WHERE t.vehicle_id = v.id AND t.etat = 'ASSIGNED' AND t.planned_date = p_date
                                AND t.shift_id = p_shift ORDER BY t.shift_sequence NULLS LAST LIMIT 1) af ON true
          LEFT JOIN LATERAL (SELECT p.latitude, p.longitude, p.capture_le, p.qualite,
                                    greatest(0, floor(extract(epoch FROM now() - p.capture_le)))::bigint AS age_s
                               FROM public.positions_gps p
                              WHERE v_gps AND p.vehicle_id = v.id AND p.capture_le IS NOT NULL
                                AND public.gps_position_qualifiee(p.qualite)
                              ORDER BY p.capture_le DESC, p.id DESC LIMIT 1) g ON true
         WHERE v.vehicle_type::text IN ('tipper', 'flatbed') AND v.status::text <> 'sold'
           AND (v.site_id = p_site OR v.site_id IS NULL) AND public.vehicule_permis(v.id)
      ) c), '[]'::jsonb));

  r := r || jsonb_build_object('chauffeurs', coalesce((
    SELECT jsonb_agg(jsonb_build_object('id', c.id, 'nom', c.name, 'etat', c.etat, 'detail', c.detail,
             'permis_expire_le', c.license_expiry) ORDER BY c.rang_etat, c.name)
      FROM (
        SELECT d.id, d.name, d.license_expiry,
               CASE WHEN d.status::text <> 'active' OR d.license_expiry < p_date THEN 'indisponible'
                    WHEN hm.manquant IS NOT NULL THEN 'non_habilite'
                    WHEN public.aptitude_chauffeur(d.id, p_date, p_shift) = 'inapte' THEN 'inapte'
                    WHEN en.reference IS NOT NULL THEN 'en_rotation'
                    WHEN af.reference IS NOT NULL THEN 'affecte'
                    ELSE 'disponible' END AS etat,
               CASE WHEN d.status::text <> 'active' OR d.license_expiry < p_date THEN 1 WHEN hm.manquant IS NOT NULL THEN 2 WHEN public.aptitude_chauffeur(d.id, p_date, p_shift) = 'inapte' THEN 3
                    WHEN en.reference IS NOT NULL THEN 4 WHEN af.reference IS NOT NULL THEN 5 ELSE 0 END AS rang_etat,
               coalesce(CASE WHEN d.status::text <> 'active' THEN 'Statut : ' || d.status::text
                             WHEN d.license_expiry < p_date THEN 'Permis expire le ' || d.license_expiry END,
                        'Habilitations manquantes : ' || hm.manquant,
                        'Voyage ' || en.reference || ' (' || en.etat || ')', 'Affecte au voyage ' || af.reference) AS detail
          FROM public.drivers d
          LEFT JOIN LATERAL (SELECT public.habilitations_manquantes(d.id, p_date) AS manquant) hm ON true
          LEFT JOIN LATERAL (SELECT t.reference, t.etat FROM public.trips t
                              WHERE t.driver_id = d.id AND t.etat = ANY (v_engages)
                                AND t.planned_date BETWEEN p_date - 1 AND p_date + 1
                              ORDER BY t.etat_modifie_le DESC NULLS LAST LIMIT 1) en ON true
          LEFT JOIN LATERAL (SELECT t.reference FROM public.trips t
                              WHERE t.driver_id = d.id AND t.etat = 'ASSIGNED' AND t.planned_date = p_date
                                AND t.shift_id = p_shift LIMIT 1) af ON true
         WHERE (d.site_id = p_site OR d.site_id IS NULL) AND public.site_permis(d.site_id)
      ) c), '[]'::jsonb));

  r := r || jsonb_build_object('engins', coalesce((
    SELECT jsonb_agg(jsonb_build_object('id', v.id, 'immatriculation', v.registration, 'type', v.vehicle_type::text,
             
             'etat', CASE WHEN im.cause IS NOT NULL THEN 'immobilise' WHEN bh.motif IS NOT NULL THEN 'bloque_hse' WHEN v.status::text <> 'active' THEN 'indisponible' ELSE 'disponible' END,
             'detail', coalesce('Bloque HSE : ' || bh.motif, 'Immobilisation ouverte : ' || im.cause, CASE WHEN v.status::text <> 'active' THEN 'Statut de flotte : ' || v.status::text END),
             'file', (SELECT count(*) FROM public.trips t WHERE t.loader_vehicle_id = v.id AND t.etat IN ('AT_LOADING', 'LOADING'))::integer)
             ORDER BY v.registration)
      FROM public.vehicles v
      LEFT JOIN LATERAL (SELECT i.cause FROM public.immobilisations i
                          WHERE i.vehicle_id = v.id AND i.statut = 'ouverte' ORDER BY i.debut DESC LIMIT 1) im ON true
          LEFT JOIN LATERAL (SELECT b.motif FROM public.blocage_hse(v.id) b LIMIT 1) bh ON true
     WHERE v.vehicle_type::text IN ('loader', 'excavator') AND v.status::text <> 'sold'
       AND (v.site_id = p_site OR v.site_id IS NULL) AND public.vehicule_permis(v.id)), '[]'::jsonb));

  r := r || jsonb_build_object('points_chargement', coalesce((
    SELECT jsonb_agg(jsonb_build_object('id', i.id, 'code', i.code, 'libelle', i.libelle, 'statut', i.statut,
             'capacite', i.capacite, 'unite_capacite', i.unite_capacite) ORDER BY i.code)
      FROM public.infrastructures_site i
     WHERE i.site_id = p_site AND i.type = 'point_chargement' AND i.statut <> 'archivee'), '[]'::jsonb));

  r := r || jsonb_build_object('destinations', coalesce((
    SELECT jsonb_agg(jsonb_build_object('id', s.id, 'nom', s.name,
             'distance_reference_km', (SELECT dr.distance_km FROM public.distances_reference dr
                                        WHERE dr.actif AND dr.site_depart_id = p_site AND dr.site_arrivee_id = s.id),
             'fermeture', public.site_ferme_le(s.id, p_date),
             'en_route', (SELECT count(*) FROM public.trips t WHERE t.arrival_site_id = s.id
                            AND t.etat IN ('LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN'))::integer,
             'voyages_shift', (SELECT count(*) FROM public.trips t WHERE t.arrival_site_id = s.id AND t.departure_site_id = p_site
                                 AND t.planned_date = p_date AND t.shift_id = p_shift AND t.etat NOT IN ('CANCELLED', 'REJECTED'))::integer)
             ORDER BY s.name)
      FROM public.sites s
     WHERE s.id <> p_site AND (
             EXISTS (SELECT 1 FROM public.distances_reference dr WHERE dr.actif AND dr.site_depart_id = p_site AND dr.site_arrivee_id = s.id)
          OR EXISTS (SELECT 1 FROM public.trips t WHERE t.departure_site_id = p_site AND t.arrival_site_id = s.id
                       AND t.planned_date = p_date AND t.shift_id = p_shift))), '[]'::jsonb));

  r := r || jsonb_build_object('routes_fermees', coalesce((
    SELECT jsonb_agg(jsonb_build_object('id', i.id, 'code', i.code, 'libelle', i.libelle, 'type', i.type, 'statut', i.statut,
             'valide_du', i.valide_du, 'valide_au', i.valide_au) ORDER BY i.code)
      FROM public.infrastructures_site i
     WHERE (i.site_id = p_site OR i.site_id IS NULL) AND i.type IN ('route', 'troncon') AND i.statut <> 'archivee'
       AND NOT (i.statut = 'en_service' AND (i.valide_du IS NULL OR i.valide_du <= now()) AND (i.valide_au IS NULL OR i.valide_au > now()))),
    '[]'::jsonb));

  r := r || jsonb_build_object('objectif', (
    SELECT jsonb_build_object('version', o.version, 'tonnes_cible', o.tonnes_cible, 'voyages_cible', o.voyages_cible,
             'tonnes_livrees', o.tonnes_livrees, 'voyages_livres', o.voyages_livres, 'voyages_en_cours', o.voyages_en_cours,
             'voyages_prevus', o.voyages_prevus, 'restant_t', CASE WHEN o.tonnes_cible IS NOT NULL THEN o.tonnes_cible - o.tonnes_livrees END)
      FROM public.v_realisation_objectifs o
     WHERE o.date_plan = p_date AND o.site_id = p_site AND o.shift_id = p_shift
     ORDER BY o.version DESC LIMIT 1));

  r := r || jsonb_build_object('dossiers_ouverts', coalesce((
    SELECT jsonb_agg(x ORDER BY (x->>'priorite_rang')::integer, x->>'detecte_le')
      FROM (SELECT jsonb_build_object('id', f.id, 'numero', f.numero, 'titre', f.titre, 'priorite', f.priorite,
                     'priorite_rang', f.priorite_rang, 'etat', f.etat, 'immatriculation', f.immatriculation,
                     'trip_reference', f.trip_reference, 'detecte_le', f.detecte_le) AS x
              FROM public.v_file_controle f
             WHERE f.site_id = p_site AND f.etat NOT IN ('resolu', 'cloture', 'rejete')
             ORDER BY f.priorite_rang, f.detecte_le LIMIT 20) q), '[]'::jsonb));

  r := r || jsonb_build_object('sources', jsonb_build_object(
    'camions', 'vehicles, immobilisations ouvertes, trips (engages a J-1..J+1, affectes au shift), tare_references, positions_gps qualifiees (lot 5, lecteurs D-151)',
    'chauffeurs', 'drivers, habilitations_manquantes, trips',
    'engins', 'vehicles chargeuses et pelles ; file = voyages en AT_LOADING ou LOADING sur l''engin (etats du cycle)',
    'files', 'comptage des etats du cycle ; les indicateurs d''attente du lot cycles (20261205100000) seront raccordes ici',
    'points_chargement', 'infrastructures_site (lot 7)',
    'destinations', 'sites, distances_reference, fermetures_site, trips en route',
    'routes_fermees', 'infrastructures_site routes et troncons suspendus ou hors validite (lot 7)',
    'objectif', 'v_realisation_objectifs (derniere version)',
    'dossiers_ouverts', 'v_file_controle (lot 9, dossiers lisibles par l''utilisateur)'));
  RETURN r;
END;
$$;
REVOKE ALL ON FUNCTION public.ressources_dispatch(date, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ressources_dispatch(date, uuid, uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.statistiques_rotation(
  p_site_id uuid,
  p_shift_id uuid,
  p_jusqua date,
  p_jours integer DEFAULT 14
)
RETURNS TABLE (
  jours_observes integer,
  voyages integer,
  charge_moyenne numeric,
  rotations_par_camion numeric,
  camions_par_jour numeric
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH base AS (
    SELECT t.planned_date, t.vehicle_id,
           -- Revue R3 : un voyage exclu au rapprochement n'apporte aucun tonnage.
           CASE WHEN v.statut_ligne = 'exclue' THEN NULL
                ELSE coalesce(v.tonnes_retenues, v.tonnes_provisoires, t.accepted_tonnage, t.net_weight_reception) END AS tonnes
    FROM public.trips t
    LEFT JOIN public.v_tonnage_voyages v ON v.trip_id = t.id
    WHERE t.departure_site_id = p_site_id
      AND (p_shift_id IS NULL OR t.shift_id = p_shift_id)
      AND t.planned_date >= p_jusqua - greatest(1, least(p_jours, 90))
      AND t.planned_date < p_jusqua
      AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
      AND t.vehicle_id IS NOT NULL
  ),
  par_jour AS (
    SELECT planned_date, count(*) AS voyages, count(DISTINCT vehicle_id) AS camions
    FROM base GROUP BY planned_date
  )
  SELECT
    (SELECT count(*) FROM par_jour)::integer,
    (SELECT count(*) FROM base)::integer,
    (SELECT round(avg(tonnes), 2) FROM base WHERE tonnes IS NOT NULL),
    (SELECT round(sum(voyages)::numeric / nullif(sum(camions), 0), 2) FROM par_jour),
    (SELECT round(avg(camions), 1) FROM par_jour);
$$;

