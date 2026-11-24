/*
  # Corrections de la revue a posteriori de D-251 a D-253 (D-256 proposee)

  I1. `ordre_travail_permis(site, engin)` : le site de l'ordre suffit des
      qu'il est renseigne (repli sur `vehicule_permis` si site NULL), regle
      de 20261118180000 : vehicles.site_id n'est pas un rattachement fiable
      (les camions servent tous les sites). `pneu_permis(engin, site)` : le
      site du pneu prime quand il est connu.
      Ecritures : `enregistrer_ordre_travail` et les fonctions de l'ordre
      reutilisent ce controle ; un gestionnaire du site A peut desormais
      modifier un ordre du site A dont l'engin a change de site de
      rattachement apres sa creation (voulu : l'ordre appartient au site A).
      La garde `garde_ordre_travail` (R4-1 : site de l'ordre = site de
      l'engin a la creation ou au changement) et le gel apres imputation de
      pieces (R4-3) sont inchanges : aucune creation sur un engin d'un autre
      site n'est ouverte. Un pneu monte n'a pas de site (NULL, recalcul du
      cycle de vie) : il reste borne par l'engin (limite consignee).
  I2. maint_dm, maint_do, maint_mtbf, maint_mttr : `disponibilite_engins`
      borne les engins par vehicles.site_id ; fiabilite forcee a
      « partielle », motif au detail, des qu'un site est filtre ou que le
      lecteur n'est pas global.
  I3. prod_tonnes_par_voyage et prod_tonnes_par_jour : retenu seul ;
      provisoire dans deux indicateurs separes
      (prod_tonnes_par_voyage_provisoire, prod_tonnes_par_jour_provisoire),
      jamais additionnes (D-223). `tonnes_livrees` (indicateurs_pilotage)
      n'est pas modifie : il alimente la realisation des objectifs (D-023),
      la cloture de journee et litres_par_tonne ; il reste etiquete
      provisoire (consigne dans le compte rendu D-256).

  CREATE OR REPLACE, memes signatures et memes droits. Retour arriere :
  rejouer les definitions de 20261120103000 (ordre_travail_permis),
  20261116210000 (pneu_permis) et 20261226100000 (tableau_de_bord_metiers).
*/

CREATE OR REPLACE FUNCTION public.ordre_travail_permis(p_site uuid, p_vehicle uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT CASE WHEN p_site IS NOT NULL THEN public.site_permis(p_site)
              WHEN p_vehicle IS NOT NULL THEN public.vehicule_permis(p_vehicle)
              ELSE public.site_permis(NULL) END;
$$;
REVOKE EXECUTE ON FUNCTION public.ordre_travail_permis(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ordre_travail_permis(uuid, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.pneu_permis(p_vehicle uuid, p_site uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT CASE WHEN p_site IS NOT NULL THEN public.site_permis(p_site)
              WHEN p_vehicle IS NOT NULL THEN public.vehicule_permis(p_vehicle)
              ELSE public.site_permis(NULL) END;
$$;
REVOKE EXECUTE ON FUNCTION public.pneu_permis(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.pneu_permis(uuid, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.tableau_de_bord_metiers(
  p_debut date, p_fin date, p_site uuid DEFAULT NULL, p_vehicule uuid DEFAULT NULL
)
RETURNS TABLE (
  domaine text, code text, libelle text, valeur numeric, unite text, source text, fiabilite text, detail text,
  periode_debut date, periode_fin date, calcule_le timestamptz, nature text, verite text
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $fn$
#variable_conflict use_column
DECLARE
  v_adm boolean := public.is_admin();
  v_global boolean := coalesce(public.site_permis(NULL), false);
  v_site_ok boolean;
  v_trips boolean; v_plan boolean; v_maint boolean; v_fuel boolean; v_pneus boolean; v_stock boolean;
  v_achats boolean; v_hse boolean; v_drivers boolean; v_pay boolean;
  v_debut timestamptz := p_debut::timestamptz;
  v_fin timestamptz := (p_fin + 1)::timestamptz;
  v_motif text; v_vide text; v_val numeric; v_det text; v_part boolean;
  v_n integer; v_a integer; v_b integer; v_c integer; v_d integer; v_e integer;
  v_x numeric; v_y numeric; v_z numeric;
  r record;
  c_masque constant text := 'Non visible avec vos droits de lecture';
  c_engin constant text := 'Filtre engin sans objet pour cet indicateur';
  c_hors constant text := 'Site hors de votre périmètre de lecture';
  c_global constant text := 'Pièces sans site : lisibles par un profil global, sans filtre de site';
  c_dispo_site constant text := 'Engins bornés par leur site de rattachement (vehicles.site_id), non fiable : les camions servent tous les sites';
  v_dispo_partiel boolean := p_site IS NOT NULL OR NOT coalesce(public.site_permis(NULL), false);
BEGIN
  IF p_debut IS NULL OR p_fin IS NULL OR p_fin < p_debut THEN
    RAISE EXCEPTION 'Periode invalide' USING ERRCODE = '22023';
  END IF;
  IF p_fin - p_debut > 366 THEN RAISE EXCEPTION 'Periode limitee a un an' USING ERRCODE = '22023'; END IF;
  v_site_ok := p_site IS NULL OR coalesce(public.site_permis(p_site), false);
  v_trips := v_adm OR public.has_module_view('trips');
  v_plan := v_adm OR public.has_module_view('planning');
  v_maint := v_adm OR public.has_module_view('maintenance');
  v_fuel := v_adm OR public.has_module_view('fuel');
  v_pneus := v_adm OR public.has_module_view('maintenance') OR public.has_module_view('vehicles');
  v_stock := v_adm OR public.has_module_view('stock');
  v_achats := v_adm OR public.has_module_view('purchases') OR public.has_module_view('stock');
  v_hse := v_adm OR public.has_module_view('trips') OR public.has_module_view('reports');
  v_drivers := v_adm OR public.has_module_view('drivers') OR public.has_module_view('trips');
  v_pay := v_adm OR public.has_module_view('invoices') OR public.has_module_view('contracts');
  periode_debut := p_debut; periode_fin := p_fin; calcule_le := now();

  -- =========================================================================
  -- 1. Dispatch : voyages planifies sur la periode (date prevue, site de depart)
  domaine := 'Dispatch'; nature := 'periode';
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT v_trips THEN c_masque END;
  v_n := 0; v_a := 0; v_b := 0; v_c := 0; v_d := 0;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer,
           count(*) FILTER (WHERE t.etat IN ('CANCELLED', 'REJECTED'))::integer,
           count(*) FILTER (WHERE t.etat NOT IN ('CANCELLED', 'REJECTED') AND t.vehicle_id IS NOT NULL AND t.driver_id IS NOT NULL)::integer,
           count(*) FILTER (WHERE t.etat IN ('INTERRUPTED', 'DISPUTED'))::integer,
           count(*) FILTER (WHERE t.etat NOT IN ('CANCELLED', 'REJECTED', 'DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
                              AND (SELECT s.action FROM public.suspensions_voyage s WHERE s.trip_id = t.id ORDER BY s.rang DESC LIMIT 1) = 'suspension')::integer
      INTO v_n, v_a, v_b, v_c, v_d
      FROM public.trips t
     WHERE t.planned_date BETWEEN p_debut AND p_fin AND (p_site IS NULL OR t.departure_site_id = p_site)
       AND (p_vehicule IS NULL OR t.vehicle_id = p_vehicule);
  END IF;
  v_vide := CASE WHEN v_n = 0 THEN 'Aucun voyage planifié sur la période' END;

  code := 'disp_voyages_crees'; libelle := 'Voyages planifiés'; unite := 'voyages';
  source := 'trips (date prévue dans la période, site de départ), tous états';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, v_vide, v_n, v_a || ' annulé(s) ou rejeté(s)', false, 'calcule') q;
  RETURN NEXT;

  code := 'disp_taux_affectation'; libelle := 'Voyages affectés (camion et chauffeur)'; unite := '%';
  source := 'trips non annulés de la période portant un camion et un chauffeur / trips non annulés';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(coalesce(v_motif, CASE WHEN p_vehicule IS NOT NULL THEN c_engin END),
           coalesce(v_vide, CASE WHEN v_n - v_a = 0 THEN 'Aucun voyage non annulé sur la période' END),
           CASE WHEN v_n - v_a > 0 THEN round(100.0 * v_b / (v_n - v_a), 1) END,
           v_b || ' sur ' || (v_n - v_a) || ' voyage(s)', false, 'calcule') q;
  RETURN NEXT;

  code := 'disp_voyages_annules'; libelle := 'Voyages annulés ou rejetés'; unite := 'voyages';
  source := 'trips.etat annulé ou rejeté, date prévue dans la période';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, v_vide, v_a, CASE WHEN v_n > 0 THEN round(100.0 * v_a / v_n, 1) || ' % des voyages planifiés' END, false, 'calcule') q;
  RETURN NEXT;

  code := 'disp_voyages_interrompus'; libelle := 'Voyages interrompus ou en litige'; unite := 'voyages';
  source := 'trips.etat interrompu ou en litige, date prévue dans la période';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, v_vide, v_c, NULL, false, 'calcule') q;
  RETURN NEXT;

  code := 'disp_voyages_suspendus'; libelle := 'Voyages suspendus (période, à l''heure du calcul)'; unite := 'voyages'; nature := 'instantane';
  source := 'suspensions_voyage : dernière action « suspension » sur un voyage non terminé de la période';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, v_vide, v_d, NULL, false, 'calcule') q;
  RETURN NEXT;
  nature := 'periode';

  -- Decisions d'affectation (D-024) : part des recommandations acceptees telles quelles.
  code := 'disp_suivi_recommandations'; libelle := 'Recommandations acceptées sans modification'; unite := '%';
  source := 'decisions_dispatch (date de décision dans la période) des voyages lisibles : acceptées / toutes décisions';
  v_e := 0; v_a := 0;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer, count(*) FILTER (WHERE d.decision = 'acceptee')::integer INTO v_e, v_a
      FROM public.decisions_dispatch d JOIN public.trips t ON t.id = d.trip_id
     WHERE d.decide_le >= v_debut AND d.decide_le < v_fin AND (p_site IS NULL OR t.departure_site_id = p_site)
       AND (p_vehicule IS NULL OR t.vehicle_id = p_vehicule);
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_e = 0 THEN 'Aucune décision d''affectation sur la période' END,
           CASE WHEN v_e > 0 THEN round(100.0 * v_a / v_e, 1) END, v_a || ' acceptée(s) sur ' || v_e || ' décision(s)', false, 'calcule') q;
  RETURN NEXT;

  -- Attentes au chargement et au dechargement (journal immuable des voyages).
  v_x := NULL; v_y := NULL; v_a := 0; v_b := 0;
  IF v_motif IS NULL THEN
    WITH ev AS (
      SELECT e.etat_apres, e.survenu_le,
             lead(e.etat_apres) OVER w AS suivant, lead(e.survenu_le) OVER w AS suivant_le
        FROM public.trip_events e JOIN public.trips t ON t.id = e.trip_id
       WHERE t.planned_date BETWEEN p_debut AND p_fin AND (p_site IS NULL OR t.departure_site_id = p_site)
         AND (p_vehicule IS NULL OR t.vehicle_id = p_vehicule)
      WINDOW w AS (PARTITION BY e.trip_id ORDER BY e.survenu_le, e.enregistre_le))
    SELECT avg(extract(epoch FROM ev.suivant_le - ev.survenu_le) / 60) FILTER (WHERE ev.etat_apres = 'AT_LOADING' AND ev.suivant = 'LOADING'),
           count(*) FILTER (WHERE ev.etat_apres = 'AT_LOADING' AND ev.suivant = 'LOADING')::integer,
           avg(extract(epoch FROM ev.suivant_le - ev.survenu_le) / 60) FILTER (WHERE ev.etat_apres = 'AT_DESTINATION' AND ev.suivant = 'UNLOADING'),
           count(*) FILTER (WHERE ev.etat_apres = 'AT_DESTINATION' AND ev.suivant = 'UNLOADING')::integer
      INTO v_x, v_a, v_y, v_b FROM ev;
  END IF;
  code := 'disp_attente_chargement'; libelle := 'Attente moyenne au chargement'; unite := 'min';
  source := 'trip_events : arrivée au chargement → début du chargement, voyages de la période';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_a = 0 THEN 'Aucune attente au chargement enregistrée (événements de voyage)' END,
           round(v_x, 1), v_a || ' passage(s) mesuré(s)', false, 'calcule') q;
  RETURN NEXT;
  code := 'disp_attente_dechargement'; libelle := 'Attente moyenne au déchargement'; unite := 'min';
  source := 'trip_events : arrivée à destination → début du déchargement, voyages de la période';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_b = 0 THEN 'Aucune attente au déchargement enregistrée (événements de voyage)' END,
           round(v_y, 1), v_b || ' passage(s) mesuré(s)', false, 'calcule') q;
  RETURN NEXT;

  -- =========================================================================
  -- 2. Production : tonnage unique v_tonnage_voyages (D-192), hors lignes exclues
  domaine := 'Production'; nature := 'periode';
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT v_trips THEN c_masque END;
  v_n := 0; v_a := 0; v_b := 0; v_c := 0; v_d := 0; v_e := 0; v_x := NULL; v_y := NULL; v_part := NULL;
  IF v_motif IS NULL THEN
    -- D-256 (I3) : retenu seul (v_a, v_d, v_x) ; provisoire a part (v_c, v_e, v_y) ; jamais additionnes (D-223).
    SELECT count(*) FILTER (WHERE v.statut_ligne IS DISTINCT FROM 'exclue')::integer,
           count(*) FILTER (WHERE v.tonnes_retenues IS NOT NULL)::integer,
           count(*) FILTER (WHERE v.source_tonnage = 'sans poids')::integer,
           count(*) FILTER (WHERE v.tonnes_retenues IS NULL AND v.tonnes_provisoires IS NOT NULL)::integer,
           count(DISTINCT v.jour) FILTER (WHERE v.tonnes_retenues IS NOT NULL)::integer,
           count(DISTINCT v.jour) FILTER (WHERE v.tonnes_retenues IS NULL AND v.tonnes_provisoires IS NOT NULL)::integer,
           sum(v.tonnes_retenues),
           sum(v.tonnes_provisoires) FILTER (WHERE v.tonnes_retenues IS NULL),
           bool_and(v.retenu_lisible)
      INTO v_n, v_a, v_b, v_c, v_d, v_e, v_x, v_y, v_part
      FROM public.v_tonnage_voyages v
     WHERE v.jour BETWEEN p_debut AND p_fin AND (p_site IS NULL OR v.departure_site_id = p_site)
       AND (p_vehicule IS NULL OR v.vehicle_id = p_vehicule);
  END IF;
  -- Retenu lisible : droit factures ou contrats et colonne retenu_lisible (meme regle que D-223).
  v_part := v_pay AND coalesce(v_part, true);
  v_det := nullif(concat_ws(' ; ', CASE WHEN v_c > 0 THEN v_c || ' voyage(s) encore provisoire(s), non comptés' END,
                                   CASE WHEN v_b > 0 THEN v_b || ' voyage(s) sans poids, non comptés' END), '');

  code := 'prod_tonnes_par_voyage'; libelle := 'Charge moyenne par voyage (retenu)'; unite := 't/voyage';
  source := 'v_tonnage_voyages : tonnes retenues / voyages retenus (lignes de réconciliation facturables, D-192) ; provisoire jamais additionné (D-223)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(coalesce(v_motif, CASE WHEN NOT v_part THEN c_masque END),
           CASE WHEN v_n = 0 THEN 'Aucun voyage livré sur la période' WHEN v_a = 0 THEN 'Aucun voyage retenu par une réconciliation sur la période' END,
           CASE WHEN v_a > 0 THEN round(v_x / v_a, 2) END, concat_ws(' ; ', v_a || ' voyage(s) retenu(s)', v_det), v_b > 0 OR v_c > 0, 'valide') q;
  RETURN NEXT;

  code := 'prod_tonnes_par_jour'; libelle := 'Tonnage moyen retenu par jour de production'; unite := 't/jour';
  source := 'v_tonnage_voyages : tonnes retenues / jours ayant au moins un voyage retenu (D-192) ; provisoire jamais additionné (D-223)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(coalesce(v_motif, CASE WHEN NOT v_part THEN c_masque END),
           CASE WHEN v_n = 0 THEN 'Aucun voyage livré sur la période' WHEN v_d = 0 THEN 'Aucun voyage retenu par une réconciliation sur la période' END,
           CASE WHEN v_d > 0 THEN round(v_x / v_d, 1) END, concat_ws(' ; ', v_d || ' jour(s) de production retenue', v_det), v_b > 0 OR v_c > 0, 'valide') q;
  RETURN NEXT;

  -- Indicateurs provisoires separes (D-256, I3) : voyages livres non encore retenus.
  code := 'prod_tonnes_par_voyage_provisoire'; unite := 't/voyage';
  libelle := CASE WHEN v_part THEN 'Charge moyenne par voyage (provisoire)' ELSE 'Charge moyenne par voyage livré (réconciliation non lisible avec vos droits)' END;
  source := 'v_tonnage_voyages : tonnes provisoires / voyages livrés pesés non retenus (D-192) ; jamais additionné au retenu';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun voyage livré sur la période' WHEN v_c = 0 THEN 'Aucun voyage au tonnage provisoire sur la période' END,
           CASE WHEN v_c > 0 THEN round(v_y / v_c, 2) END,
           concat_ws(' ; ', v_c || ' voyage(s) provisoire(s)', CASE WHEN v_b > 0 THEN v_b || ' voyage(s) sans poids, non comptés' END), v_b > 0, 'provisoire') q;
  RETURN NEXT;

  code := 'prod_tonnes_par_jour_provisoire'; unite := 't/jour';
  libelle := CASE WHEN v_part THEN 'Tonnage moyen provisoire par jour de production' ELSE 'Tonnage moyen livré par jour (réconciliation non lisible avec vos droits)' END;
  source := 'v_tonnage_voyages : tonnes provisoires / jours ayant au moins un voyage provisoire (D-192) ; jamais additionné au retenu';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun voyage livré sur la période' WHEN v_e = 0 THEN 'Aucun voyage au tonnage provisoire sur la période' END,
           CASE WHEN v_e > 0 THEN round(v_y / v_e, 1) END,
           concat_ws(' ; ', v_e || ' jour(s)', CASE WHEN v_b > 0 THEN v_b || ' voyage(s) sans poids, non comptés' END), v_b > 0, 'provisoire') q;
  RETURN NEXT;

  code := 'prod_voyages_sans_poids'; libelle := 'Voyages livrés sans poids'; unite := 'voyages';
  source := 'v_tonnage_voyages : source de tonnage « sans poids » (ni ticket, ni pesée, ni relevé)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun voyage livré sur la période' END,
           v_b, 'sur ' || v_n || ' voyage(s) livré(s)', false, 'calcule') q;
  RETURN NEXT;

  -- Jours dont l'objectif de journee est atteint (D-023), tonnage livre provisoire compris.
  code := 'prod_objectifs_atteints'; libelle := 'Objectifs journaliers atteints'; unite := '%';
  source := 'objectifs_production actifs de journée et v_realisation_objectifs (tonnes livrées ≥ tonnes cibles)';
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT (v_trips AND v_plan) THEN c_masque WHEN p_vehicule IS NOT NULL THEN c_engin END;
  v_e := 0; v_a := 0;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer, count(*) FILTER (WHERE r2.tonnes_livrees >= r2.tonnes_cible)::integer INTO v_e, v_a
      FROM public.objectifs_production o JOIN public.v_realisation_objectifs r2 ON r2.id = o.id
     WHERE o.statut = 'actif' AND o.shift_id IS NULL AND o.date_plan BETWEEN p_debut AND least(p_fin, current_date)
       AND o.tonnes_cible > 0 AND (p_site IS NULL OR o.site_id = p_site);
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_e = 0 THEN 'Aucun objectif de journée échu sur la période' END,
           CASE WHEN v_e > 0 THEN round(100.0 * v_a / v_e, 1) END, v_a || ' objectif(s) atteint(s) sur ' || v_e, false, 'provisoire') q;
  RETURN NEXT;

  -- =========================================================================
  -- 3. Maintenance
  domaine := 'Maintenance'; nature := 'periode';
  -- Disponibilite par engin (D-197, T5-02) : agregat pondere par les heures requises.
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT v_maint THEN c_masque END;
  v_n := 0; v_a := 0;
  v_x := NULL; v_y := NULL; v_z := NULL; v_val := NULL;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer,
           count(*) FILTER (WHERE d.fiabilite <> 'mesure')::integer,
           sum(d.heures_requises) FILTER (WHERE d.heures_requises > 0 AND d.heures_arret_technique IS NOT NULL),
           sum(d.heures_arret_technique) FILTER (WHERE d.heures_requises > 0 AND d.heures_arret_technique IS NOT NULL),
           sum(d.heures_arret_total) FILTER (WHERE d.heures_requises > 0 AND d.heures_arret_total IS NOT NULL),
           sum(d.heures_requises) FILTER (WHERE d.heures_requises > 0 AND d.heures_arret_total IS NOT NULL)
      INTO v_n, v_a, v_x, v_y, v_z, v_val
      FROM public.disponibilite_engins(p_debut, p_fin, p_site) d
     WHERE p_vehicule IS NULL OR d.vehicle_id = p_vehicule;
  END IF;
  code := 'maint_dm'; libelle := 'Disponibilité mécanique (DM)'; unite := '%';
  source := 'disponibilite_engins (D-197) : 1 - arrêts techniques / heures requises des postes, pondéré par engin';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun engin avec des postes sur la période' WHEN coalesce(v_x, 0) = 0 THEN 'Heures requises ou causes d''arrêt non mesurables (postes, classement des causes)' END,
           round(100 * (1 - v_y / nullif(v_x, 0)), 1), v_n || ' engin(s)' || CASE WHEN v_a > 0 THEN ' ; ' || v_a || ' engin(s) à la mesure partielle ou absente' ELSE '' END
             || CASE WHEN v_dispo_partiel THEN ' ; ' || c_dispo_site ELSE '' END,
           v_a > 0 OR v_dispo_partiel, 'calcule') q;
  RETURN NEXT;
  code := 'maint_do'; libelle := 'Disponibilité opérationnelle (DO)'; unite := '%';
  source := 'disponibilite_engins (D-197) : 1 - arrêts toutes causes / heures requises des postes, pondéré par engin';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun engin avec des postes sur la période' WHEN coalesce(v_val, 0) = 0 THEN 'Heures requises non mesurables (postes de la période)' END,
           round(100 * (1 - v_z / nullif(v_val, 0)), 1), v_n || ' engin(s)' || CASE WHEN v_dispo_partiel THEN ' ; ' || c_dispo_site ELSE '' END,
           v_a > 0 OR v_dispo_partiel, 'calcule') q;
  RETURN NEXT;

  v_x := NULL; v_y := NULL; v_b := 0; v_c := 0;
  IF v_motif IS NULL THEN
    SELECT sum(d.heures_marche) FILTER (WHERE d.pannes > 0), sum(d.pannes)::integer,
           sum(d.mttr_heures * d.arrets_techniques_clos) FILTER (WHERE d.mttr_heures IS NOT NULL),
           sum(d.arrets_techniques_clos) FILTER (WHERE d.mttr_heures IS NOT NULL)::integer
      INTO v_x, v_b, v_y, v_c
      FROM public.disponibilite_engins(p_debut, p_fin, p_site) d
     WHERE p_vehicule IS NULL OR d.vehicle_id = p_vehicule;
  END IF;
  code := 'maint_mtbf'; libelle := 'Temps moyen entre pannes (MTBF)'; unite := 'h';
  source := 'disponibilite_engins (D-197) : heures de marche des fiches validées / pannes commencées dans la période';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN coalesce(v_b, 0) = 0 THEN 'Aucune panne déclarée sur la période (immobilisations, cause panne)' END,
           round(v_x / nullif(v_b, 0), 1), v_b || ' panne(s)' || CASE WHEN v_dispo_partiel THEN ' ; ' || c_dispo_site ELSE '' END,
           v_x IS NULL OR v_dispo_partiel, 'calcule') q;
  RETURN NEXT;
  code := 'maint_mttr'; libelle := 'Durée moyenne de réparation (MTTR)'; unite := 'h';
  source := 'disponibilite_engins (D-197) : durée moyenne des pannes clôturées, pondérée par engin';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN coalesce(v_c, 0) = 0 THEN 'Aucune panne clôturée sur la période' END,
           round(v_y / nullif(v_c, 0), 1), v_c || ' panne(s) clôturée(s)' || CASE WHEN v_dispo_partiel THEN ' ; ' || c_dispo_site ELSE '' END,
           v_dispo_partiel, 'calcule') q;
  RETURN NEXT;

  -- Ordres de travail (site de l'ordre, jamais celui de l'engin).
  v_n := 0; v_a := 0; v_b := 0; v_c := 0;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer,
           count(*) FILTER (WHERE mo.status IN ('open', 'in_progress'))::integer,
           count(*) FILTER (WHERE mo.status IN ('open', 'in_progress') AND mo.scheduled_date < current_date)::integer,
           count(*) FILTER (WHERE mo.status = 'completed' AND mo.completion_date BETWEEN p_debut AND p_fin)::integer
      INTO v_n, v_a, v_b, v_c
      FROM public.maintenance_orders mo
     WHERE mo.annule_le IS NULL AND mo.status <> 'cancelled' AND public.tdb_dans_perimetre(mo.site_id, p_site)
       AND (p_vehicule IS NULL OR mo.vehicle_id = p_vehicule);
  END IF;
  nature := 'instantane';
  code := 'maint_ot_ouverts'; libelle := 'Ordres de travail ouverts'; unite := 'ordres';
  source := 'maintenance_orders ouverts ou en cours, non annulés, site de l''ordre (à l''heure du calcul)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun ordre de travail enregistré dans le périmètre' END, v_a, NULL, false, 'calcule') q;
  RETURN NEXT;
  code := 'maint_ot_en_retard'; libelle := 'Ordres de travail en retard'; unite := 'ordres';
  source := 'maintenance_orders ouverts ou en cours dont la date planifiée est dépassée (à l''heure du calcul)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun ordre de travail enregistré dans le périmètre' END, v_b,
           'Un ordre sans date planifiée n''est jamais compté en retard', false, 'calcule') q;
  RETURN NEXT;
  nature := 'periode';
  code := 'maint_ot_clotures'; libelle := 'Ordres de travail terminés'; unite := 'ordres';
  source := 'maintenance_orders terminés, date de fin dans la période';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun ordre de travail enregistré dans le périmètre' END, v_c, NULL, false, 'calcule') q;
  RETURN NEXT;

  -- Preventif echu : plans sans site (engin multi-sites) -> lecteur global seulement.
  nature := 'instantane';
  code := 'maint_preventif_echu'; libelle := 'Entretiens préventifs échus'; unite := 'plans';
  source := 'maintenance_schedules actifs dont la prochaine date est dépassée (à l''heure du calcul)';
  v_n := 0; v_a := 0;
  IF v_motif IS NULL AND (v_global AND p_site IS NULL) THEN
    SELECT count(*)::integer, count(*) FILTER (WHERE ms.next_service_date < current_date)::integer INTO v_n, v_a
      FROM public.maintenance_schedules ms
     WHERE coalesce(ms.is_active, true) AND coalesce(ms.active, true) AND (p_vehicule IS NULL OR ms.vehicle_id = p_vehicule);
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(coalesce(v_motif, CASE WHEN NOT (v_global AND p_site IS NULL) THEN c_global END),
           CASE WHEN v_n = 0 THEN 'Aucun plan préventif actif' END, v_a,
           'Un plan sans prochaine date n''est jamais compté échu', false, 'calcule') q;
  RETURN NEXT;

  -- =========================================================================
  -- 4. Carburant (site de la cuve, jamais celui de l'engin)
  domaine := 'Carburant'; nature := 'instantane';
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT v_fuel THEN c_masque END;
  v_n := 0; v_a := 0; v_b := 0; v_c := 0; v_x := NULL;
  IF v_motif IS NULL AND p_vehicule IS NULL THEN
    SELECT count(*)::integer,
           count(*) FILTER (WHERE s.solde_litres IS NOT NULL)::integer,
           count(*) FILTER (WHERE s.solde_litres IS NOT NULL AND s.seuil_alerte_litres IS NOT NULL AND s.solde_litres < s.seuil_alerte_litres)::integer,
           sum(s.mouvements_en_attente)::integer,
           sum(s.solde_litres)
      INTO v_n, v_a, v_b, v_c, v_x
      FROM public.v_stocks_carburant s
     WHERE s.actif AND public.tdb_dans_perimetre(s.site_id, p_site);
  END IF;
  v_motif := coalesce(v_motif, CASE WHEN p_vehicule IS NOT NULL THEN c_engin END);
  code := 'carb_stock_cuves'; libelle := 'Stock en cuves (dernier inventaire + mouvements validés)'; unite := 'L';
  source := 'v_stocks_carburant : solde des mouvements validés des cuves actives inventoriées (à l''heure du calcul)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucune cuve active enregistrée' WHEN v_a = 0 THEN 'Aucune cuve inventoriée : solde inconnu' END,
           round(v_x, 0), v_a || ' cuve(s) inventoriée(s) sur ' || v_n, v_a < v_n, 'valide') q;
  RETURN NEXT;
  code := 'carb_cuves_sous_seuil'; libelle := 'Cuves sous le seuil d''alerte'; unite := 'cuves';
  source := 'v_stocks_carburant : solde < seuil d''alerte saisi (cuves inventoriées)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_a = 0 THEN 'Aucune cuve inventoriée' END, v_b,
           'Une cuve sans seuil saisi n''est jamais comptée', false, 'calcule') q;
  RETURN NEXT;
  code := 'carb_mouvements_a_valider'; libelle := 'Mouvements carburant à valider'; unite := 'mouvements';
  source := 'mouvements_carburant au statut à valider (D-041), cuves du périmètre';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucune cuve active enregistrée' END, v_c, NULL, false, 'calcule') q;
  RETURN NEXT;

  nature := 'periode';
  v_x := NULL; v_y := NULL; v_a := 0; v_b := 0; v_c := 0;
  IF v_motif IS NULL THEN
    SELECT sum(m.variation) FILTER (WHERE m.type = 'reception'), count(*) FILTER (WHERE m.type = 'reception')::integer
      INTO v_x, v_a
      FROM public.mouvements_carburant m JOIN public.stockages_carburant s ON s.id = m.stockage_id
     WHERE m.statut = 'valide' AND m.date_mouvement >= v_debut AND m.date_mouvement < v_fin
       AND NOT EXISTS (SELECT 1 FROM public.mouvements_carburant a WHERE a.annule_mouvement_id = m.id AND a.statut = 'valide')
       AND public.tdb_dans_perimetre(s.site_id, p_site);
    SELECT sum(i.ecart), count(*)::integer, count(*) FILTER (WHERE i.ecart IS NULL)::integer INTO v_y, v_b, v_c
      FROM public.inventaires_carburant i JOIN public.stockages_carburant s ON s.id = i.stockage_id
     WHERE i.statut = 'valide' AND i.date_mesure >= v_debut AND i.date_mesure < v_fin
       AND public.tdb_dans_perimetre(s.site_id, p_site);
  END IF;
  code := 'carb_receptions'; libelle := 'Carburant reçu (validé)'; unite := 'L';
  source := 'mouvements_carburant : réceptions validées non annulées, date du mouvement dans la période';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_a = 0 THEN 'Aucune réception validée sur la période' END, round(v_x, 0), v_a || ' réception(s)', false, 'valide') q;
  RETURN NEXT;
  code := 'carb_ecart_inventaire'; libelle := 'Écart des inventaires de cuve'; unite := 'L';
  source := 'inventaires_carburant validés de la période : somme des écarts (mesuré - théorique)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_b = 0 THEN 'Aucun inventaire validé sur la période' END, round(v_y, 0),
           v_b || ' inventaire(s)' || CASE WHEN v_c > 0 THEN ' ; ' || v_c || ' sans écart calculé' ELSE '' END, v_c > 0, 'valide') q;
  RETURN NEXT;

  -- Litres par heure de marche des engins pointes (distributions validees / heures des fiches validees).
  code := 'carb_litres_par_heure'; libelle := 'Litres par heure de marche (engins pointés)'; unite := 'L/h';
  source := 'mouvements_carburant (distributions validées, cuve du périmètre) / pointages_engins des fiches validées ou archivées, mêmes engins';
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT (v_fuel AND v_maint) THEN c_masque END;
  v_x := NULL; v_y := NULL; v_a := 0; v_b := 0;
  IF v_motif IS NULL THEN
    WITH l AS (
      SELECT ft.vehicle_id, -sum(m.variation) AS litres
        FROM public.mouvements_carburant m
        JOIN public.stockages_carburant s ON s.id = m.stockage_id
        JOIN public.fuel_transactions ft ON ft.id = m.fuel_transaction_id
       WHERE m.type = 'distribution' AND m.statut = 'valide' AND m.date_mouvement >= v_debut AND m.date_mouvement < v_fin
         AND NOT EXISTS (SELECT 1 FROM public.mouvements_carburant a WHERE a.annule_mouvement_id = m.id AND a.statut = 'valide')
         AND public.tdb_dans_perimetre(s.site_id, p_site) AND (p_vehicule IS NULL OR ft.vehicle_id = p_vehicule)
       GROUP BY ft.vehicle_id),
    h AS (
      SELECT p.vehicle_id, sum(p.heures_marche) AS heures
        FROM public.pointages_engins p JOIN public.fiches_terrain f ON f.id = p.fiche_id
       WHERE f.date_fiche BETWEEN p_debut AND p_fin AND f.etat IN ('validee', 'archivee')
         AND public.tdb_dans_perimetre(f.site_id, p_site) AND (p_vehicule IS NULL OR p.vehicle_id = p_vehicule)
       GROUP BY p.vehicle_id)
    SELECT sum(l.litres) FILTER (WHERE h.heures > 0), sum(h.heures) FILTER (WHERE h.heures > 0 AND l.litres > 0),
           count(*) FILTER (WHERE h.heures > 0 AND l.litres > 0)::integer, count(*) FILTER (WHERE h.heures > 0 AND l.litres IS NULL)::integer
      INTO v_x, v_y, v_a, v_b
      FROM h LEFT JOIN l ON l.vehicle_id = h.vehicle_id;
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_a = 0 THEN 'Aucun engin pointé et servi en carburant sur la période' END,
           round(v_x / nullif(v_y, 0), 2), v_a || ' engin(s)' || CASE WHEN v_b > 0 THEN ' ; ' || v_b || ' engin(s) pointé(s) sans distribution validée, exclu(s)' ELSE '' END,
           v_b > 0, 'calcule') q;
  RETURN NEXT;

  -- =========================================================================
  -- 5. Pneumatiques (site du pneu, jamais celui de l'engin)
  domaine := 'Pneumatiques'; nature := 'instantane';
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT v_pneus THEN c_masque END;
  v_n := 0; v_a := 0; v_b := 0; v_c := 0;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer,
           count(*) FILTER (WHERE t.status = 'active')::integer,
           count(*) FILTER (WHERE t.status = 'stored')::integer,
           (SELECT count(*) FROM public.v_pneus_a_surveiller s WHERE public.tdb_dans_perimetre(s.site_id, p_site)
               AND (p_vehicule IS NULL OR s.vehicle_id = p_vehicule))::integer
      INTO v_n, v_a, v_b, v_c
      FROM public.tires t
     WHERE t.status <> 'retired' AND public.tdb_dans_perimetre(t.site_id, p_site) AND (p_vehicule IS NULL OR t.vehicle_id = p_vehicule);
  END IF;
  code := 'pneus_montes'; libelle := 'Pneus montés'; unite := 'pneus';
  source := 'tires au statut monté, site du pneu (à l''heure du calcul)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun pneu enregistré dans le périmètre' END, v_a, NULL, false, 'calcule') q;
  RETURN NEXT;
  code := 'pneus_en_stock'; libelle := 'Pneus en stock'; unite := 'pneus';
  source := 'tires au statut en stock, site du pneu (à l''heure du calcul)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(coalesce(v_motif, CASE WHEN p_vehicule IS NOT NULL THEN c_engin END),
           CASE WHEN v_n = 0 THEN 'Aucun pneu enregistré dans le périmètre' END, v_b, NULL, false, 'calcule') q;
  RETURN NEXT;
  code := 'pneus_a_surveiller'; libelle := 'Pneus à surveiller'; unite := 'pneus';
  source := 'v_pneus_a_surveiller : profondeur sous le seuil ou inspection échue (seuils paramétrés)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun pneu enregistré dans le périmètre' END, v_c,
           'Sans seuil paramétré, aucun pneu n''est signalé', false, 'calcule') q;
  RETURN NEXT;
  code := 'pneus_propositions_immobilisation'; libelle := 'Immobilisations proposées pour pneus'; unite := 'propositions';
  source := 'pneus_propositions_immobilisation au statut proposée (décision de la maintenance attendue)';
  v_e := NULL;
  IF v_motif IS NULL AND v_maint THEN
    SELECT count(*)::integer INTO v_e FROM public.pneus_propositions_immobilisation pp JOIN public.tires t ON t.id = pp.tire_id
     WHERE pp.statut = 'proposee' AND public.tdb_dans_perimetre(t.site_id, p_site) AND (p_vehicule IS NULL OR pp.vehicle_id = p_vehicule);
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(coalesce(v_motif, CASE WHEN NOT v_maint THEN c_masque END),
           CASE WHEN v_n = 0 THEN 'Aucun pneu enregistré dans le périmètre' END, v_e, NULL, false, 'calcule') q;
  RETURN NEXT;

  nature := 'periode';
  v_a := 0; v_b := 0;
  IF v_motif IS NULL THEN
    SELECT count(*) FILTER (WHERE o.type = 'inspection')::integer, count(*) FILTER (WHERE o.type = 'reforme')::integer INTO v_a, v_b
      FROM public.v_pneus_operations_effectives o JOIN public.tires t ON t.id = o.tire_id
     WHERE o.effectue_le >= v_debut AND o.effectue_le < v_fin AND public.tdb_dans_perimetre(coalesce(o.site_id, t.site_id), p_site)
       AND (p_vehicule IS NULL OR o.vehicle_id = p_vehicule);
  END IF;
  code := 'pneus_inspections'; libelle := 'Inspections de pneus'; unite := 'inspections';
  source := 'v_pneus_operations_effectives : inspections non annulées de la période';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun pneu enregistré dans le périmètre' END, v_a, NULL, false, 'calcule') q;
  RETURN NEXT;
  code := 'pneus_reformes'; libelle := 'Pneus réformés'; unite := 'pneus';
  source := 'v_pneus_operations_effectives : réformes non annulées de la période';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun pneu enregistré dans le périmètre' END, v_b, NULL, false, 'calcule') q;
  RETURN NEXT;

  -- Cout au km (pondere) des pneus dont le cout et les km sont connus.
  nature := 'instantane';
  code := 'pneus_cout_km'; libelle := 'Coût pneumatique au kilomètre'; unite := 'GNF/km';
  source := 'v_pneus_indicateurs : somme des coûts / somme des km des pneus chiffrés (achat + rechapages et réparations, GNF), vie entière';
  v_x := NULL; v_y := NULL; v_a := 0; v_b := 0;
  IF v_motif IS NULL THEN
    SELECT sum(i.cout_total) FILTER (WHERE i.cout_total IS NOT NULL AND i.km > 0), sum(i.km) FILTER (WHERE i.cout_total IS NOT NULL AND i.km > 0),
           count(*) FILTER (WHERE i.cout_total IS NOT NULL AND i.km > 0)::integer, count(*) FILTER (WHERE NOT (i.cout_total IS NOT NULL AND i.km > 0) AND i.nb_montages > 0)::integer
      INTO v_x, v_y, v_a, v_b
      FROM public.v_pneus_indicateurs i JOIN public.tires t ON t.id = i.tire_id
     WHERE public.tdb_dans_perimetre(t.site_id, p_site) AND (p_vehicule IS NULL OR t.vehicle_id = p_vehicule);
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_a = 0 THEN 'Aucun pneu au coût et au kilométrage connus' END,
           round(v_x / nullif(v_y, 0), 2), v_a || ' pneu(s) chiffré(s)' || CASE WHEN v_b > 0 THEN ' ; ' || v_b || ' pneu(s) monté(s) non chiffré(s), exclu(s)' ELSE '' END,
           v_b > 0, 'calcule') q;
  RETURN NEXT;

  -- =========================================================================
  -- 6. Stocks (depots visibles : site du depot)
  domaine := 'Stocks'; nature := 'instantane';
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT v_stock THEN c_masque WHEN p_vehicule IS NOT NULL THEN c_engin END;
  v_n := 0; v_a := 0; v_b := 0;
  IF v_motif IS NULL THEN
    WITH d AS (
      SELECT x.stock_item_id, sum(x.libre) AS libre
        FROM public.v_stock_disponibilite x JOIN public.warehouses w ON w.id = x.warehouse_id
       WHERE public.tdb_dans_perimetre(w.site_id, p_site)
       GROUP BY x.stock_item_id)
    SELECT count(*)::integer,
           count(*) FILTER (WHERE si.minimum_threshold > 0 AND coalesce(d.libre, 0) <= si.minimum_threshold AND coalesce(d.libre, 0) > 0)::integer,
           count(*) FILTER (WHERE si.minimum_threshold > 0 AND coalesce(d.libre, 0) <= 0)::integer
      INTO v_n, v_a, v_b
      FROM public.stock_items si LEFT JOIN d ON d.stock_item_id = si.id
     WHERE coalesce(si.active, true) AND (d.stock_item_id IS NOT NULL OR (p_site IS NULL AND v_global));
  END IF;
  code := 'stock_articles_sous_seuil'; libelle := 'Articles sous le seuil minimal'; unite := 'articles';
  source := 'v_stock_disponibilite (quantité libre des dépôts du périmètre) ≤ stock_items.minimum_threshold, hors ruptures';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun article actif en stock dans le périmètre' END, v_a,
           'Un article sans seuil minimal saisi n''est jamais compté', false, 'calcule') q;
  RETURN NEXT;
  code := 'stock_articles_en_rupture'; libelle := 'Articles en rupture'; unite := 'articles';
  source := 'v_stock_disponibilite : quantité libre ≤ 0 pour un article actif à seuil minimal saisi';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun article actif en stock dans le périmètre' END, v_b, NULL, false, 'calcule') q;
  RETURN NEXT;

  code := 'stock_valeur'; libelle := 'Valeur du stock (CMP)'; unite := 'GNF';
  source := 'v_valorisation_stock : quantité valorisée × coût moyen pondéré, dépôts du périmètre (GNF)';
  v_x := NULL; v_a := 0; v_b := 0;
  IF v_motif IS NULL THEN
    SELECT sum(vs.valeur), count(*)::integer, count(*) FILTER (WHERE vs.statut <> 'complete')::integer INTO v_x, v_a, v_b
      FROM public.v_valorisation_stock vs JOIN public.warehouses w ON w.id = vs.warehouse_id
     WHERE public.tdb_dans_perimetre(w.site_id, p_site);
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_a = 0 THEN 'Aucune quantité en stock dans le périmètre' END, round(v_x, 0),
           v_a || ' ligne(s) article × dépôt' || CASE WHEN v_b > 0 THEN ' ; ' || v_b || ' non ou partiellement valorisée(s)' ELSE '' END,
           v_b > 0, 'calcule') q;
  RETURN NEXT;

  code := 'stock_reservations_actives'; libelle := 'Réservations de stock actives'; unite := 'réservations';
  source := 'v_reservations_stock au statut active, dépôts du périmètre';
  v_a := 0;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer INTO v_a FROM public.v_reservations_stock rs JOIN public.warehouses w ON w.id = rs.warehouse_id
     WHERE rs.statut = 'active' AND public.tdb_dans_perimetre(w.site_id, p_site);
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun article actif en stock dans le périmètre' END, v_a, NULL, false, 'calcule') q;
  RETURN NEXT;

  nature := 'periode';
  code := 'stock_sorties'; libelle := 'Sorties de stock'; unite := 'mouvements';
  source := 'stock_movements de sortie non annulés, date du mouvement dans la période, dépôt d''origine du périmètre';
  v_a := 0;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer INTO v_a FROM public.stock_movements m JOIN public.warehouses w ON w.id = m.from_warehouse_id
     WHERE m.movement_type = 'exit' AND m.movement_date >= v_debut AND m.movement_date < v_fin
       AND NOT EXISTS (SELECT 1 FROM public.stock_movements a WHERE a.annule_mouvement_id = m.id)
       AND public.tdb_dans_perimetre(w.site_id, p_site);
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_a = 0 THEN 'Aucune sortie de stock sur la période' END, v_a, NULL, false, 'calcule') q;
  RETURN NEXT;

  -- Demandes d'approvisionnement des fiches (site de la demande).
  nature := 'instantane';
  code := 'demandes_appro_a_traiter'; libelle := 'Demandes d''approvisionnement à traiter'; unite := 'demandes';
  source := 'demandes_approvisionnement au statut à traiter, site de la demande (à l''heure du calcul)';
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT v_achats THEN c_masque END;
  v_n := 0; v_a := 0;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer, count(*) FILTER (WHERE da.statut = 'a_traiter')::integer INTO v_n, v_a
      FROM public.demandes_approvisionnement da
     WHERE public.tdb_dans_perimetre(da.site_id, p_site) AND (p_vehicule IS NULL OR da.vehicle_id = p_vehicule);
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucune demande d''approvisionnement enregistrée' END, v_a, NULL, false, 'calcule') q;
  RETURN NEXT;

  -- =========================================================================
  -- 7. Achats : bons de commande (site par le depot de livraison ; sans depot :
  --    lecteur global seulement). Montants des bons en GNF (convention du
  --    module Achats, aucune devise portee par le bon).
  domaine := 'Achats'; nature := 'periode';
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT v_achats THEN c_masque WHEN p_vehicule IS NOT NULL THEN c_engin END;
  v_n := 0; v_a := 0; v_b := 0; v_x := NULL;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer,
           count(*) FILTER (WHERE po.decide_le >= v_debut AND po.decide_le < v_fin
                              AND po.status IN ('approved', 'partially_received', 'received', 'closed'))::integer,
           sum(po.total_amount) FILTER (WHERE po.decide_le >= v_debut AND po.decide_le < v_fin
                              AND po.status IN ('approved', 'partially_received', 'received', 'closed')),
           count(*) FILTER (WHERE po.status IN ('approved', 'partially_received') AND po.expected_delivery_date < current_date)::integer
      INTO v_n, v_a, v_x, v_b
      FROM public.purchase_orders po LEFT JOIN public.warehouses w ON w.id = po.warehouse_id
     WHERE public.tdb_dans_perimetre(w.site_id, p_site);
  END IF;
  code := 'achat_bc_approuves'; libelle := 'Bons de commande approuvés'; unite := 'bons';
  source := 'purchase_orders approuvés (date de décision dans la période), y compris reçus ou soldés depuis';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun bon de commande enregistré dans le périmètre' END, v_a, NULL, false, 'calcule') q;
  RETURN NEXT;
  code := 'achat_montant_engage'; libelle := 'Montant engagé (bons approuvés)'; unite := 'GNF';
  source := 'purchase_orders approuvés dans la période : somme des totaux TTC calculés par le serveur (GNF, convention du module Achats)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun bon de commande enregistré dans le périmètre' WHEN v_a = 0 THEN 'Aucun bon approuvé sur la période' END,
           round(v_x, 0), v_a || ' bon(s)', false, 'officiel') q;
  RETURN NEXT;
  nature := 'instantane';
  code := 'achat_livraisons_en_retard'; libelle := 'Bons en retard de livraison'; unite := 'bons';
  source := 'purchase_orders approuvés ou partiellement reçus dont la date de livraison prévue est dépassée (à l''heure du calcul)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun bon de commande enregistré dans le périmètre' END, v_b,
           'Un bon sans date de livraison prévue n''est jamais compté en retard', false, 'calcule') q;
  RETURN NEXT;

  code := 'achat_consultations_ouvertes'; libelle := 'Consultations fournisseurs ouvertes'; unite := 'consultations';
  source := 'consultations_fournisseurs ouvertes, site par le dépôt (à l''heure du calcul)';
  v_n := 0; v_a := 0; v_b := 0;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer, count(*) FILTER (WHERE cf.statut = 'ouverte')::integer,
           count(*) FILTER (WHERE cf.statut = 'ouverte' AND cf.date_limite < current_date)::integer INTO v_n, v_a, v_b
      FROM public.consultations_fournisseurs cf LEFT JOIN public.warehouses w ON w.id = cf.warehouse_id
     WHERE public.tdb_dans_perimetre(w.site_id, p_site);
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucune consultation enregistrée dans le périmètre' END, v_a,
           CASE WHEN v_b > 0 THEN v_b || ' dont la date limite est passée' END, false, 'calcule') q;
  RETURN NEXT;

  -- Dettes fournisseurs de plus de 30 jours, par devise (pieces sans site : lecteur global).
  code := 'achat_dettes_30j'; libelle := 'Dettes fournisseurs de plus de 30 jours'; unite := NULL;
  source := 'v_dettes_fournisseurs : dû = base - payé, pièce de plus de 30 jours (à l''heure du calcul)';
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT v_pay THEN c_masque WHEN p_vehicule IS NOT NULL THEN c_engin
                  WHEN NOT (v_global AND p_site IS NULL) THEN c_global END;
  BEGIN
    v_e := 0;
    IF v_motif IS NULL THEN
      FOR r IN SELECT dt.devise, sum(dt.du) AS du, count(*)::integer AS n FROM public.v_dettes_fournisseurs dt
                WHERE dt.anciennete_jours > 30 GROUP BY dt.devise ORDER BY dt.devise LOOP
        v_e := v_e + 1;
        code := 'achat_dettes_30j_' || lower(r.devise); libelle := 'Dettes fournisseurs de plus de 30 jours (' || r.devise || ')';
        unite := r.devise; valeur := round(r.du, 2); fiabilite := 'mesure'; verite := 'calcule'; detail := r.n || ' pièce(s)';
        RETURN NEXT;
      END LOOP;
    END IF;
    IF v_e = 0 THEN
      code := 'achat_dettes_30j'; libelle := 'Dettes fournisseurs de plus de 30 jours'; unite := NULL;
      SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
        FROM public.tdb_qualifier(v_motif, 'Aucune dette fournisseur de plus de 30 jours', NULL, NULL, false, 'calcule') q;
      RETURN NEXT;
    END IF;
  END;

  -- =========================================================================
  -- 8. HSE (site de l'incident, de l'inspection, de la dotation)
  domaine := 'HSE'; nature := 'periode';
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT v_hse THEN c_masque END;
  v_n := 0; v_a := 0; v_b := 0;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer,
           count(*) FILTER (WHERE i.severity IN ('severe', 'critical') AND i.incident_time >= v_debut AND i.incident_time < v_fin)::integer,
           count(*) FILTER (WHERE i.statut <> 'clos')::integer
      INTO v_n, v_a, v_b
      FROM public.incidents i
     WHERE public.tdb_dans_perimetre(i.site_id, p_site) AND (p_vehicule IS NULL OR i.vehicle_id = p_vehicule);
  END IF;
  code := 'hse_incidents_graves'; libelle := 'Incidents graves ou critiques'; unite := 'incidents';
  source := 'incidents de gravité grave ou critique, heure de survenue dans la période, site de l''incident';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun incident enregistré dans le périmètre' END, v_a, NULL, false, 'calcule') q;
  RETURN NEXT;
  nature := 'instantane';
  code := 'hse_incidents_ouverts'; libelle := 'Incidents non clos'; unite := 'incidents';
  source := 'incidents ouverts ou en analyse, site de l''incident (à l''heure du calcul)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun incident enregistré dans le périmètre' END, v_b, NULL, false, 'calcule') q;
  RETURN NEXT;

  v_motif := coalesce(v_motif, CASE WHEN p_vehicule IS NOT NULL THEN c_engin END);
  v_n := 0; v_a := 0; v_b := 0; v_c := 0;
  IF v_motif IS NULL THEN
    SELECT count(*) FILTER (WHERE ins.prevue_le BETWEEN p_debut AND least(p_fin, current_date) AND ins.statut <> 'annulee')::integer,
           count(*) FILTER (WHERE ins.prevue_le BETWEEN p_debut AND least(p_fin, current_date) AND ins.statut = 'realisee')::integer,
           count(*) FILTER (WHERE ins.statut = 'planifiee' AND ins.prevue_le < current_date)::integer,
           count(*)::integer
      INTO v_a, v_b, v_c, v_n
      FROM public.inspections ins
     WHERE public.tdb_dans_perimetre(ins.site_id, p_site);
  END IF;
  nature := 'periode';
  code := 'hse_inspections_realisees'; libelle := 'Inspections réalisées / prévues'; unite := '%';
  source := 'inspections prévues dans la période (jusqu''à aujourd''hui), non annulées : réalisées / prévues';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_a = 0 THEN 'Aucune inspection prévue sur la période' END,
           round(100.0 * v_b / nullif(v_a, 0), 1), v_b || ' réalisée(s) sur ' || v_a, false, 'calcule') q;
  RETURN NEXT;
  nature := 'instantane';
  code := 'hse_inspections_en_retard'; libelle := 'Inspections en retard'; unite := 'inspections';
  source := 'inspections planifiées dont la date prévue est dépassée (à l''heure du calcul)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucune inspection planifiée dans le périmètre' END, v_c, NULL, false, 'calcule') q;
  RETURN NEXT;

  code := 'hse_epi_a_renouveler'; libelle := 'EPI à renouveler sous 30 jours'; unite := 'dotations';
  source := 'v_epi_a_renouveler : dotations remises dont l''échéance tombe dans 30 jours ou est dépassée';
  v_n := 0; v_a := 0;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer, count(*) FILTER (WHERE e.jours_restants <= 30)::integer INTO v_n, v_a
      FROM public.v_epi_a_renouveler e WHERE public.tdb_dans_perimetre(e.site_id, p_site);
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucune dotation d''EPI à échéance enregistrée' END, v_a, NULL, false, 'calcule') q;
  RETURN NEXT;

  code := 'hse_habilitations_a_renouveler'; libelle := 'Habilitations chauffeurs à renouveler sous 30 jours'; unite := 'habilitations';
  source := 'v_habilitations_a_renouveler (sans renouvellement enregistré), site du chauffeur';
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT v_drivers THEN c_masque WHEN p_vehicule IS NOT NULL THEN c_engin END;
  v_n := 0; v_a := 0;
  IF v_motif IS NULL THEN
    SELECT (SELECT count(*) FROM public.habilitations_chauffeur hc JOIN public.drivers d2 ON d2.id = hc.driver_id
             WHERE hc.revoque_le IS NULL AND public.tdb_dans_perimetre(d2.site_id, p_site))::integer,
           count(*)::integer
      INTO v_n, v_a
      FROM public.v_habilitations_a_renouveler h JOIN public.drivers d ON d.id = h.driver_id
     WHERE public.tdb_dans_perimetre(d.site_id, p_site);
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucune habilitation chauffeur enregistrée' END, v_a, NULL, false, 'calcule') q;
  RETURN NEXT;

  nature := 'periode';
  code := 'hse_infractions'; libelle := 'Infractions chauffeurs'; unite := 'infractions';
  source := 'infractions_chauffeur enregistrées (non annulées), survenues dans la période, site de l''infraction';
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT v_drivers THEN c_masque END;
  v_n := 0; v_a := 0;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer, count(*) FILTER (WHERE ic.survenue_le >= v_debut AND ic.survenue_le < v_fin AND ic.statut = 'enregistree')::integer INTO v_n, v_a
      FROM public.infractions_chauffeur ic
     WHERE public.tdb_dans_perimetre(ic.site_id, p_site) AND (p_vehicule IS NULL OR ic.vehicle_id = p_vehicule);
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucune infraction enregistrée dans le périmètre' END, v_a, NULL, false, 'calcule') q;
  RETURN NEXT;

  -- =========================================================================
  -- 9. Supervision (chef de poste) : postes, fiches, ecarts, pesee
  domaine := 'Supervision';
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT (v_plan OR v_trips) THEN c_masque WHEN p_vehicule IS NOT NULL THEN c_engin END;
  v_n := 0; v_a := 0; v_b := 0; v_c := 0; v_d := 0; v_e := 0;
  IF v_motif IS NULL THEN
    SELECT count(*) FILTER (WHERE po.date_poste BETWEEN p_debut AND p_fin AND po.statut <> 'annule')::integer,
           count(*) FILTER (WHERE po.date_poste BETWEEN p_debut AND least(p_fin, current_date - 1) AND po.statut <> 'annule')::integer,
           count(*) FILTER (WHERE po.date_poste BETWEEN p_debut AND least(p_fin, current_date - 1) AND po.statut IN ('cloture', 'valide'))::integer,
           count(*) FILTER (WHERE po.statut IN ('ouvert', 'en_cours'))::integer,
           count(*) FILTER (WHERE po.statut = 'cloture')::integer,
           count(*)::integer
      INTO v_n, v_a, v_b, v_c, v_d, v_e
      FROM public.postes po
     WHERE public.tdb_dans_perimetre(po.site_id, p_site);
  END IF;
  nature := 'periode';
  code := 'sup_postes_clotures'; libelle := 'Postes échus clôturés'; unite := '%';
  source := 'postes non annulés des jours échus de la période : clôturés ou validés / tous';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_a = 0 THEN 'Aucun poste échu sur la période (Opérations > Postes de travail)' END,
           round(100.0 * v_b / nullif(v_a, 0), 1), v_b || ' sur ' || v_a || ' poste(s) ; ' || v_n || ' poste(s) sur la période', false, 'calcule') q;
  RETURN NEXT;
  nature := 'instantane';
  code := 'sup_postes_ouverts'; libelle := 'Postes ouverts ou en cours'; unite := 'postes';
  source := 'postes au statut ouvert ou en cours, site du poste (à l''heure du calcul)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_e = 0 THEN 'Aucun poste enregistré dans le périmètre' END, v_c, NULL, false, 'calcule') q;
  RETURN NEXT;
  code := 'sup_postes_a_valider'; libelle := 'Postes clôturés à valider'; unite := 'postes';
  source := 'postes au statut clôturé, en attente de validation (à l''heure du calcul)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_e = 0 THEN 'Aucun poste enregistré dans le périmètre' END, v_d, NULL, false, 'calcule') q;
  RETURN NEXT;

  -- Fiches terrain du cycle D-089 (site de la fiche).
  v_motif := CASE WHEN NOT v_site_ok THEN c_hors WHEN NOT v_trips THEN c_masque WHEN p_vehicule IS NOT NULL THEN c_engin END;
  v_n := 0; v_a := 0; v_b := 0; v_c := 0;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer,
           count(*) FILTER (WHERE f.etat IN ('saisie_terminee', 'a_controler'))::integer,
           count(*) FILTER (WHERE f.etat = 'a_corriger')::integer,
           count(*) FILTER (WHERE f.etat IN ('remise_agent', 'en_utilisation') AND f.date_fiche < current_date)::integer
      INTO v_n, v_a, v_b, v_c
      FROM public.fiches_terrain f
     WHERE public.tdb_dans_perimetre(f.site_id, p_site);
  END IF;
  code := 'sup_fiches_a_controler'; libelle := 'Fiches saisies à contrôler'; unite := 'fiches';
  source := 'fiches_terrain à l''état saisie terminée ou à contrôler (D-089), site de la fiche';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucune fiche terrain enregistrée dans le périmètre' END, v_a, NULL, false, 'calcule') q;
  RETURN NEXT;
  code := 'sup_fiches_a_corriger'; libelle := 'Fiches renvoyées en correction'; unite := 'fiches';
  source := 'fiches_terrain à l''état à corriger (D-089)';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucune fiche terrain enregistrée dans le périmètre' END, v_b, NULL, false, 'calcule') q;
  RETURN NEXT;
  code := 'sup_fiches_non_retournees'; libelle := 'Fiches remises non retournées'; unite := 'fiches';
  source := 'fiches_terrain remises à l''agent ou en utilisation dont le jour est passé';
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucune fiche terrain enregistrée dans le périmètre' END, v_c, NULL, false, 'calcule') q;
  RETURN NEXT;

  -- Ecarts de rotation (FER, D-162) a traiter, voyages lisibles du perimetre.
  code := 'sup_ecarts_rotation'; libelle := 'Écarts de rotation à traiter'; unite := 'écarts';
  source := 'ecarts_rotation au statut à traiter, voyage du périmètre (site de départ ou d''arrivée)';
  v_n := 0; v_a := 0;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer, count(*) FILTER (WHERE er.statut = 'a_traiter')::integer INTO v_n, v_a
      FROM public.ecarts_rotation er JOIN public.trips t ON t.id = er.trip_id
     WHERE p_site IS NULL OR t.departure_site_id = p_site OR t.arrival_site_id = p_site;
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun écart de rotation enregistré dans le périmètre' END, v_a, NULL, false, 'calcule') q;
  RETURN NEXT;

  code := 'sup_anomalies_pesee'; libelle := 'Anomalies de pesée ouvertes'; unite := 'anomalies';
  source := 'anomalies_pesee non clôturées (rapprochement ticket CBG / relevé KOGON, D-081), site de l''anomalie';
  v_n := 0; v_a := 0; v_b := 0;
  IF v_motif IS NULL THEN
    SELECT count(*)::integer, count(*) FILTER (WHERE ap.statut <> 'cloturee')::integer,
           count(*) FILTER (WHERE ap.statut <> 'cloturee' AND ap.gravite = 'haute')::integer INTO v_n, v_a, v_b
      FROM public.anomalies_pesee ap
     WHERE public.tdb_dans_perimetre(ap.site_id, p_site);
  END IF;
  SELECT q.valeur, q.fiabilite, q.detail, q.verite INTO valeur, fiabilite, detail, verite
    FROM public.tdb_qualifier(v_motif, CASE WHEN v_n = 0 THEN 'Aucun rapprochement de pesée dans le périmètre' END, v_a,
           CASE WHEN v_b > 0 THEN v_b || ' de gravité haute' END, false, 'calcule') q;
  RETURN NEXT;
END;
$fn$;

REVOKE EXECUTE ON FUNCTION public.tableau_de_bord_metiers(date, date, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.tableau_de_bord_metiers(date, date, uuid, uuid) TO authenticated;
