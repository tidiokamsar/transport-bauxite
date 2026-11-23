/*
  # T1-01, T1-02 : une seule formule de tonnage (D-192)

  Deux formules coexistaient : la planification, le tableau de bord et
  `indicateurs_pilotage` sommaient `coalesce(accepted_tonnage,
  net_weight_reception)` sur `trips` ; le centre de pilotage lisait
  `v_tonnage_voyages` (ligne de reconciliation facturable, sinon releve CBG
  rapproche, ticket CBG, releve KOGON declare). La regle de
  `v_tonnage_voyages` (D-146, D-155) devient la seule :

  0. `v_tonnage_voyages` recoit le niveau manquant : pesee d'arrivee saisie
     sur le voyage (`net_weight_reception`), apres le ticket CBG.
  1. `tonnage_retenu_voyage(trip)` expose le tonnage d'un voyage, sa source et
     son niveau de verite (retenu, provisoire, exclu, sans poids) ; jamais 0
     par defaut.
  2. `v_realisation_objectifs` et `v_realisation_ventilation` somment ce
     tonnage ; colonnes inchangees ; `v_realisation_objectifs` recoit trois
     colonnes en fin (`tonnes_retenues`, `voyages_provisoires`, `source_tonnage`).
  Revue : le tonnage accepte du voyage (ecrit a l'etat ACCEPTED depuis la ligne
  de reconciliation, D-148) passe en tete des niveaux provisoires, pour qu'un
  lecteur sans droit sur la reconciliation voie le meme chiffre.
  3. `indicateurs_pilotage` : « Tonnes livrees » et la realisation lisent la
     meme source ; « Tonnes acceptees par CBG » reste la colonne saisie
     (indicateur distinct, nomme comme tel).

  Lecture sous les droits de l'appelant (security_invoker, SECURITY INVOKER) :
  un lecteur sans droit sur la reconciliation voit le provisoire, jamais le
  retenu d'un autre perimetre.

  Retour arriere : reappliquer les definitions de 20261202110000.
*/

-- La pesee d'arrivee saisie dans le cycle du voyage (avancer_voyage, etat
-- WEIGHED_IN : trips.net_weight_reception) etait ignoree par la vue alors
-- qu'elle etait comptee par la planification : elle devient un niveau
-- provisoire, apres le ticket CBG et avant le releve KOGON declare.
CREATE OR REPLACE VIEW public.v_tonnage_voyages WITH (security_invoker = true) AS
SELECT t.id AS trip_id, t.reference, t.planned_date AS jour, t.etat,
       t.departure_site_id, t.arrival_site_id, t.vehicle_id, t.driver_id, t.shift_id,
       rl.reconciliation_id, rl.statut AS statut_ligne,
       (public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin()) AS retenu_lisible,
       CASE WHEN rl.statut = 'facturable' THEN rl.tonnage_base END AS tonnes_retenues,
       CASE WHEN rl.statut IS DISTINCT FROM 'facturable' AND rl.statut IS DISTINCT FROM 'exclue'
            THEN coalesce(t.accepted_tonnage, rp.net_cbg, tk.net, t.net_weight_reception, kg.net) END AS tonnes_provisoires,
       CASE WHEN rl.statut = 'facturable' THEN 'retenu : ligne de reconciliation facturable'
            WHEN rl.statut = 'exclue' THEN 'exclu : ligne de reconciliation exclue'
            WHEN t.accepted_tonnage IS NOT NULL THEN 'tonnage accepte enregistre sur le voyage (reconciliation non lisible avec vos droits)'
            WHEN rp.net_cbg IS NOT NULL THEN 'provisoire : releve officiel CBG rapproche, non reconcilie'
            WHEN tk.net IS NOT NULL THEN 'provisoire : ticket CBG saisi'
            WHEN t.net_weight_reception IS NOT NULL THEN 'provisoire : pesee d''arrivee saisie sur le voyage'
            WHEN kg.net IS NOT NULL THEN 'provisoire : releve terrain KOGON (declare)'
            ELSE 'sans poids' END AS source_tonnage,
       greatest(t.updated_at, rl.maj_le, rp.passe_le, tk.cree_le, kg.saisi_le) AS maj_le
  FROM public.trips t
  LEFT JOIN LATERAL (
    SELECT coalesce(k.net, k.brut - k.tare) AS net, k.saisi_le
      FROM public.v_releves_terrain_kogon_effectifs k
     WHERE k.trip_id = t.id
     ORDER BY k.saisi_le DESC, k.id LIMIT 1) kg ON true
  LEFT JOIN LATERAL (
    SELECT x.net_cbg, x.passe_le
      FROM public.v_rapprochements_pesee_courants x
      JOIN public.releves_cbg r ON r.id = x.releve_id AND r.annule_le IS NULL
     WHERE x.trip_id = t.id AND x.ligne_id IS NOT NULL
     ORDER BY x.passe_le DESC, x.id LIMIT 1) rp ON true
  LEFT JOIN LATERAL (
    SELECT e.net, e.cree_le FROM public.v_tickets_pesee_cbg_effectifs e
     WHERE e.trip_id = t.id ORDER BY e.cree_le DESC LIMIT 1) tk ON true
  LEFT JOIN LATERAL (
    SELECT x.reconciliation_id, x.tonnage_base, public.statut_ligne(x.decision, x.anomalies) AS statut,
           coalesce(x.decide_le, r.cloturee_le, r.actualisee_le, r.ouverte_le) AS maj_le
      FROM public.reconciliation_lignes x
      JOIN public.reconciliations r ON r.id = x.reconciliation_id
     WHERE x.trip_id = t.id
     ORDER BY (r.statut = 'cloturee') DESC,
              coalesce(r.cloturee_le, r.actualisee_le, r.ouverte_le) DESC, x.id
     LIMIT 1) rl ON true
 WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED');

CREATE OR REPLACE FUNCTION public.tonnage_retenu_voyage(p_trip uuid)
RETURNS TABLE (tonnes numeric, niveau text, source text)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
  SELECT coalesce(v.tonnes_retenues, v.tonnes_provisoires),
         CASE WHEN v.tonnes_retenues IS NOT NULL THEN 'retenu'
              WHEN v.statut_ligne = 'exclue' THEN 'exclu'
              WHEN v.tonnes_provisoires IS NOT NULL THEN 'provisoire'
              ELSE 'sans_poids' END,
         v.source_tonnage
    FROM public.v_tonnage_voyages v
   WHERE v.trip_id = p_trip;
$$;
REVOKE EXECUTE ON FUNCTION public.tonnage_retenu_voyage(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.tonnage_retenu_voyage(uuid) TO authenticated, service_role;

CREATE OR REPLACE VIEW public.v_realisation_objectifs
WITH (security_invoker = true) AS
SELECT
  o.id, o.date_plan, o.site_id, o.shift_id, o.version, o.tonnes_cible, o.voyages_cible,
  o.camions_prevus, o.chargeuses_prevues, o.motif, o.note, o.cree_le,
  initial.tonnes_cible AS tonnes_cible_initial,
  round(coalesce(r.tonnes_livrees, 0), 2) AS tonnes_livrees,
  round(coalesce(r.tonnes_acceptees, 0), 2) AS tonnes_acceptees,
  coalesce(r.voyages_livres, 0) AS voyages_livres,
  coalesce(r.voyages_sans_poids, 0) AS voyages_sans_poids,
  coalesce(r.voyages_en_cours, 0) AS voyages_en_cours,
  coalesce(r.voyages_prevus, 0) AS voyages_prevus,
  r.derniere_livraison,
  round(coalesce(r.tonnes_retenues, 0), 2) AS tonnes_retenues,
  coalesce(r.voyages_provisoires, 0) AS voyages_provisoires,
  'v_tonnage_voyages (D-192)'::text AS source_tonnage
FROM public.objectifs_production o
LEFT JOIN public.objectifs_production initial
  ON initial.date_plan = o.date_plan AND initial.site_id = o.site_id
 AND initial.shift_id IS NOT DISTINCT FROM o.shift_id AND initial.version = 1
LEFT JOIN LATERAL (
  SELECT
    sum(coalesce(tv.tonnes_retenues, tv.tonnes_provisoires))
      FILTER (WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')) AS tonnes_livrees,
    sum(t.accepted_tonnage) FILTER (WHERE t.etat IN ('ACCEPTED', 'CLOSED')) AS tonnes_acceptees,
    count(*) FILTER (WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')) AS voyages_livres,
    count(*) FILTER (WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
      AND tv.source_tonnage = 'sans poids') AS voyages_sans_poids,
    count(*) FILTER (WHERE t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT',
      'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')) AS voyages_en_cours,
    count(*) FILTER (WHERE t.etat IN ('DRAFT', 'PLANNED', 'ASSIGNED')) AS voyages_prevus,
    max(t.actual_arrival_time) FILTER (WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')) AS derniere_livraison,
    sum(tv.tonnes_retenues) AS tonnes_retenues,
    count(*) FILTER (WHERE tv.tonnes_retenues IS NULL AND tv.tonnes_provisoires IS NOT NULL) AS voyages_provisoires
  FROM public.trips t
  LEFT JOIN public.v_tonnage_voyages tv ON tv.trip_id = t.id
  WHERE t.planned_date = o.date_plan
    AND t.departure_site_id = o.site_id
    AND (o.shift_id IS NULL OR t.shift_id = o.shift_id)
) r ON true
WHERE o.statut = 'actif';

CREATE OR REPLACE VIEW public.v_realisation_ventilation
WITH (security_invoker = true) AS
SELECT
  v.id, v.objectif_id, o.date_plan, o.site_id, o.shift_id, o.version,
  v.destination_id, v.contrat_id, c.reference AS contrat_reference,
  v.tonnes_cible, v.voyages_cible, v.note, v.cree_le,
  (v.destination_id IS NOT NULL) AS mesurable,
  (SELECT count(*) FROM public.objectifs_ventilation w
    WHERE w.objectif_id = v.objectif_id AND w.destination_id IS NOT DISTINCT FROM v.destination_id) > 1 AS realise_partage,
  CASE WHEN v.destination_id IS NOT NULL THEN round(coalesce(r.tonnes_livrees, 0), 2) END AS tonnes_livrees,
  CASE WHEN v.destination_id IS NOT NULL THEN coalesce(r.voyages_livres, 0) END AS voyages_livres,
  CASE WHEN v.destination_id IS NOT NULL THEN coalesce(r.voyages_sans_poids, 0) END AS voyages_sans_poids
FROM public.objectifs_ventilation v
JOIN public.objectifs_production o ON o.id = v.objectif_id
LEFT JOIN public.contrats c ON c.id = v.contrat_id
LEFT JOIN LATERAL (
  SELECT
    sum(coalesce(tv.tonnes_retenues, tv.tonnes_provisoires)) AS tonnes_livrees,
    count(*) AS voyages_livres,
    count(*) FILTER (WHERE tv.source_tonnage = 'sans poids') AS voyages_sans_poids
  FROM public.trips t
  LEFT JOIN public.v_tonnage_voyages tv ON tv.trip_id = t.id
  WHERE v.destination_id IS NOT NULL
    AND t.planned_date = o.date_plan
    AND t.departure_site_id = o.site_id
    AND t.arrival_site_id = v.destination_id
    AND (o.shift_id IS NULL OR t.shift_id = o.shift_id)
    AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
) r ON true
WHERE o.statut = 'actif';

CREATE OR REPLACE FUNCTION public.indicateurs_pilotage(
  p_debut date, p_fin date, p_site uuid DEFAULT NULL, p_shift uuid DEFAULT NULL, p_vehicule uuid DEFAULT NULL, p_partenaire text DEFAULT NULL
) RETURNS TABLE (domaine text, code text, libelle text, valeur numeric, unite text, source text, fiabilite text, detail text,
                 periode_debut date, periode_fin date, calcule_le timestamptz, nature text)
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  v_livres integer; v_sans_poids integer; v_provisoires integer; v_tonnes numeric; v_acceptees numeric; v_cible numeric;
  v_litres numeric; v_debut timestamptz; v_fin timestamptz; r record;
  v_part text := lower(nullif(btrim(coalesce(p_partenaire, '')), ''));
  v_engin boolean;
  -- Visibilite par domaine (memes droits que la RLS des tables lues) : un
  -- domaine illisible ressort « sans donnees », jamais 0 mesure (R3-6).
  v_adm boolean := public.is_admin();
  v_trips boolean; v_plan boolean; v_veh boolean; v_maint boolean; v_fuel boolean; v_interv boolean;
  v_inc boolean; v_ctrl boolean; v_achats boolean; v_pay boolean;
  c_masque constant text := 'Non visible avec vos droits de lecture';
  v_na_shift constant text := 'Filtre shift sans objet pour cet indicateur';
  v_na_engin constant text := 'Filtre véhicule ou partenaire sans objet pour cet indicateur';
  v_na_filtre constant text := 'Indicateur global : sans objet avec un filtre shift, véhicule ou partenaire';
BEGIN
  IF p_debut IS NULL OR p_fin IS NULL OR p_fin < p_debut THEN
    RAISE EXCEPTION 'Periode invalide' USING ERRCODE = '22023';
  END IF;
  IF p_fin - p_debut > 366 THEN RAISE EXCEPTION 'Periode limitee a un an' USING ERRCODE = '22023'; END IF;
  v_trips := v_adm OR public.has_module_view('trips');
  v_plan := v_adm OR public.has_module_view('planning');
  v_veh := v_adm OR public.has_module_view('vehicles');
  v_maint := v_adm OR public.has_module_view('maintenance');
  v_fuel := v_adm OR public.has_module_view('fuel');
  v_interv := v_adm OR public.has_module_view('maintenance') OR public.has_module_view('contracts');
  v_inc := v_adm OR public.has_module_view('trips') OR public.has_module_view('reports');
  v_ctrl := v_adm OR public.has_module_view('trips') OR public.has_module_view('vehicles');
  v_achats := v_adm OR public.has_module_view('purchases') OR public.has_module_view('stock');
  v_pay := v_adm OR public.has_module_view('invoices') OR public.has_module_view('contracts');
  v_engin := p_vehicule IS NOT NULL OR v_part IS NOT NULL;
  v_debut := p_debut::timestamptz;
  v_fin := (p_fin + 1)::timestamptz;
  periode_debut := p_debut; periode_fin := p_fin; calcule_le := now();

  -- Production
  -- T1-01 (D-192) : tonnage retenu unique, lu dans v_tonnage_voyages (ligne
  -- de reconciliation facturable, sinon releve CBG rapproche, ticket, releve
  -- KOGON declare). Une ligne exclue ne compte ni en tonnes ni en sans poids.
  SELECT count(*),
         count(*) FILTER (WHERE v.source_tonnage = 'sans poids'),
         sum(coalesce(v.tonnes_retenues, v.tonnes_provisoires)),
         count(*) FILTER (WHERE v.tonnes_retenues IS NULL AND v.tonnes_provisoires IS NOT NULL)
    INTO v_livres, v_sans_poids, v_tonnes, v_provisoires
    FROM public.v_tonnage_voyages v
   WHERE v.jour BETWEEN p_debut AND p_fin AND (p_site IS NULL OR v.departure_site_id = p_site)
     AND (p_shift IS NULL OR v.shift_id = p_shift)
     AND (NOT v_engin OR public.engin_retenu(v.vehicle_id, p_vehicule, v_part));
  SELECT sum(t.accepted_tonnage) FILTER (WHERE t.etat IN ('ACCEPTED', 'CLOSED'))
    INTO v_acceptees
    FROM public.trips t
   WHERE t.planned_date BETWEEN p_debut AND p_fin AND (p_site IS NULL OR t.departure_site_id = p_site)
     AND (p_shift IS NULL OR t.shift_id = p_shift)
     AND (NOT v_engin OR public.engin_retenu(t.vehicle_id, p_vehicule, v_part));
  -- Objectif : de journee sans filtre shift (D-023), du shift sinon ; aucun
  -- objectif n'est rattache a un engin ou a un partenaire.
  IF NOT v_engin THEN
    SELECT sum(o.tonnes_cible) INTO v_cible FROM public.objectifs_production o
     WHERE o.statut = 'actif' AND o.date_plan BETWEEN p_debut AND p_fin AND (p_site IS NULL OR o.site_id = p_site)
       AND (CASE WHEN p_shift IS NULL THEN o.shift_id IS NULL ELSE o.shift_id = p_shift END);
  END IF;

  nature := 'periode';
  domaine := 'Production'; code := 'voyages_livres'; libelle := 'Voyages livrés'; valeur := v_livres; unite := 'voyages';
  source := 'trips (états livré, accepté, clôturé, en litige ; date prévue ; site de départ)';
  fiabilite := CASE WHEN v_livres = 0 THEN 'sans_donnees' ELSE 'mesure' END; detail := NULL;
  IF NOT v_trips THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'tonnes_livrees'; libelle := 'Tonnes livrées'; valeur := round(v_tonnes, 2); unite := 't';
  source := 'v_tonnage_voyages : retenu (réconciliation facturable), sinon tonnage accepté, relevé CBG rapproché, ticket CBG, pesée d''arrivée, relevé KOGON déclaré (D-192)';
  fiabilite := CASE WHEN v_livres = 0 THEN 'sans_donnees' WHEN v_sans_poids > 0 THEN 'partielle' ELSE 'mesure' END;
  detail := nullif(concat_ws(' ; ',
    CASE WHEN v_sans_poids > 0 THEN v_sans_poids || ' voyage(s) livré(s) sans poids, non comptés' END,
    CASE WHEN v_provisoires > 0 THEN v_provisoires || ' voyage(s) au tonnage provisoire (non réconcilié)' END), '');
  IF NOT v_trips THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'tonnes_acceptees'; libelle := 'Tonnes acceptées par CBG'; valeur := round(v_acceptees, 2); unite := 't';
  source := 'trips.accepted_tonnage (voyages acceptés ou clôturés)';
  fiabilite := CASE WHEN v_acceptees IS NULL THEN 'sans_donnees' ELSE 'mesure' END; detail := NULL;
  IF NOT v_trips THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'objectif'; libelle := 'Objectif de production'; valeur := round(v_cible, 2); unite := 't';
  source := CASE WHEN p_shift IS NULL THEN 'objectifs_production actifs de journée (D-023)' ELSE 'objectifs_production actifs du shift (D-023)' END;
  fiabilite := CASE WHEN v_cible IS NULL THEN 'sans_donnees' ELSE 'mesure' END;
  detail := CASE WHEN v_engin THEN v_na_engin END;
  IF NOT v_plan THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'realisation'; libelle := 'Réalisation de l''objectif'; unite := '%';
  valeur := CASE WHEN v_cible > 0 AND v_tonnes IS NOT NULL THEN round(100 * v_tonnes / v_cible, 1) END;
  source := 'tonnes livrées / objectif';
  fiabilite := CASE WHEN valeur IS NULL THEN 'sans_donnees' WHEN v_sans_poids > 0 THEN 'partielle' ELSE 'mesure' END;
  detail := CASE WHEN v_engin THEN v_na_engin END;
  IF NOT (v_trips AND v_plan) THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  -- Tickets
  domaine := 'Tickets CBG'; code := 'livres_sans_ticket'; libelle := 'Voyages livrés sans ticket CBG'; unite := 'voyages';
  SELECT count(*) INTO valeur FROM public.v_voyages_livres_sans_ticket v JOIN public.trips t ON t.id = v.id
   WHERE v.planned_date BETWEEN p_debut AND p_fin AND (p_site IS NULL OR v.departure_site_id = p_site)
     AND (p_shift IS NULL OR t.shift_id = p_shift)
     AND (NOT v_engin OR public.engin_retenu(v.vehicle_id, p_vehicule, v_part));
  source := 'v_voyages_livres_sans_ticket (D-050)'; fiabilite := CASE WHEN v_livres = 0 THEN 'sans_donnees' ELSE 'mesure' END; detail := NULL;
  IF NOT v_trips THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  -- Flotte (instantanes, a l'heure du calcul)
  domaine := 'Flotte'; code := 'engins_actifs'; libelle := 'Engins en service'; unite := 'engins'; nature := 'instantane'; detail := NULL;
  source := 'vehicles (statut actif, à l''heure du calcul)';
  IF p_shift IS NOT NULL THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_shift;
  ELSE
    SELECT count(*) INTO valeur FROM public.vehicles v WHERE v.status = 'active' AND (p_site IS NULL OR v.site_id = p_site)
       AND (NOT v_engin OR public.engin_retenu(v.id, p_vehicule, v_part));
    fiabilite := CASE WHEN valeur = 0 THEN 'sans_donnees' ELSE 'mesure' END;
  END IF;
  IF NOT v_veh THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'immobilisations_ouvertes'; libelle := 'Immobilisations en cours'; unite := 'engins'; detail := NULL;
  source := 'immobilisations ouvertes, sans fin (D-022)';
  IF p_shift IS NOT NULL THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_shift;
  ELSE
    SELECT count(*) INTO valeur FROM public.immobilisations i JOIN public.vehicles v ON v.id = i.vehicle_id
     WHERE i.statut = 'ouverte' AND i.fin IS NULL AND (p_site IS NULL OR v.site_id = p_site)
       AND (NOT v_engin OR public.engin_retenu(v.id, p_vehicule, v_part));
    fiabilite := 'mesure';
  END IF;
  IF NOT v_maint THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'heures_immobilisation'; libelle := 'Heures d''immobilisation sur la période'; unite := 'h'; nature := 'periode'; detail := NULL;
  source := 'immobilisations non annulées : durée comprise dans la période (en cours : jusqu''à l''heure du calcul)';
  IF p_shift IS NOT NULL THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_shift;
  ELSE
    SELECT round(sum(extract(epoch FROM (least(coalesce(i.fin, now()), v_fin) - greatest(i.debut, v_debut))) / 3600)::numeric, 1)
      INTO valeur
      FROM public.immobilisations i JOIN public.vehicles v ON v.id = i.vehicle_id
     WHERE i.statut <> 'annulee' AND i.debut < v_fin AND coalesce(i.fin, now()) > v_debut AND (p_site IS NULL OR v.site_id = p_site)
       AND (NOT v_engin OR public.engin_retenu(v.id, p_vehicule, v_part));
    fiabilite := CASE WHEN valeur IS NULL THEN 'sans_donnees' ELSE 'mesure' END;
  END IF;
  IF NOT v_maint THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  -- Carburant
  domaine := 'Carburant'; code := 'litres_distribues'; libelle := 'Litres distribués (validés)'; unite := 'L'; detail := NULL;
  source := 'mouvements_carburant : distributions validées, sans annulation validée (D-041)';
  IF p_shift IS NOT NULL THEN v_litres := NULL; valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_shift;
  ELSE
    SELECT -sum(m.variation) INTO v_litres FROM public.mouvements_carburant m JOIN public.stockages_carburant s ON s.id = m.stockage_id
      LEFT JOIN public.fuel_transactions ft ON ft.id = m.fuel_transaction_id
     WHERE m.type = 'distribution' AND m.statut = 'valide' AND m.date_mouvement >= v_debut AND m.date_mouvement < v_fin
       AND NOT EXISTS (SELECT 1 FROM public.mouvements_carburant a WHERE a.annule_mouvement_id = m.id AND a.statut = 'valide')
       AND (p_site IS NULL OR s.site_id = p_site)
       AND (NOT v_engin OR public.engin_retenu(ft.vehicle_id, p_vehicule, v_part));
    valeur := round(v_litres, 1);
    fiabilite := CASE WHEN v_litres IS NULL THEN 'sans_donnees' ELSE 'mesure' END;
  END IF;
  IF NOT v_fuel THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'litres_par_tonne'; libelle := 'Litres par tonne livrée'; unite := 'L/t';
  valeur := CASE WHEN v_litres > 0 AND v_tonnes > 0 THEN round(v_litres / v_tonnes, 3) END;
  source := 'litres distribués / tonnes livrées';
  fiabilite := CASE WHEN valeur IS NULL THEN 'sans_donnees' WHEN v_sans_poids > 0 THEN 'partielle' ELSE 'mesure' END;
  detail := CASE WHEN p_shift IS NOT NULL THEN v_na_shift END;
  IF NOT (v_fuel AND v_trips) THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  -- Maintenance (instantane)
  domaine := 'Maintenance'; code := 'interventions_en_retard'; libelle := 'Interventions Neemba en retard'; unite := 'interventions';
  nature := 'instantane';
  source := 'v_interventions_loueur (délai contractuel saisi, D-049) ; tout le périmètre lisible';
  IF p_shift IS NOT NULL THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_shift;
  ELSE
    SELECT count(*) INTO valeur FROM public.v_interventions_loueur i WHERE i.en_retard AND i.statut <> 'remise_validee'
       AND (NOT v_engin OR public.engin_retenu(i.vehicle_id, p_vehicule, v_part));
    fiabilite := 'mesure'; detail := 'Sans délai contractuel saisi, une intervention n''est jamais comptée en retard';
  END IF;
  IF NOT v_interv THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  -- HSE
  domaine := 'HSE'; detail := NULL; code := 'incidents'; libelle := 'Incidents déclarés'; unite := 'incidents'; nature := 'periode';
  source := 'incidents (heure de survenue) ; tout le périmètre lisible';
  IF p_shift IS NOT NULL THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_shift;
  ELSE
    SELECT count(*) INTO valeur FROM public.incidents i WHERE i.incident_time >= v_debut AND i.incident_time < v_fin
       AND (NOT v_engin OR public.engin_retenu(i.vehicle_id, p_vehicule, v_part));
    fiabilite := 'mesure';
  END IF;
  IF NOT v_inc THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'controles_non_conformes'; libelle := 'Contrôles avant départ non conformes'; unite := 'contrôles'; detail := NULL;
  source := 'controles_depart (D-054)';
  IF p_shift IS NOT NULL THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_shift;
  ELSE
    SELECT count(*) INTO valeur FROM public.controles_depart c JOIN public.vehicles v ON v.id = c.vehicle_id
     WHERE c.resultat = 'non_conforme' AND c.effectue_le >= v_debut AND c.effectue_le < v_fin AND (p_site IS NULL OR v.site_id = p_site)
       AND (NOT v_engin OR public.engin_retenu(c.vehicle_id, p_vehicule, v_part));
    fiabilite := CASE WHEN NOT EXISTS (SELECT 1 FROM public.controles_depart c WHERE c.effectue_le >= v_debut AND c.effectue_le < v_fin)
                      THEN 'sans_donnees' ELSE 'mesure' END;
  END IF;
  IF NOT v_ctrl THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'actions_en_retard'; libelle := 'Actions correctives en retard'; unite := 'actions'; nature := 'instantane'; detail := NULL;
  source := 'v_actions_correctives_en_retard (incidents et inspections, à l''heure du calcul)';
  IF p_shift IS NOT NULL OR v_engin THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_filtre;
  ELSE SELECT count(*) INTO valeur FROM public.v_actions_correctives_en_retard; fiabilite := 'mesure';
  END IF;
  IF NOT v_inc THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  -- Achats et finance (indicateurs globaux, instantanes)
  domaine := 'Achats et finance'; code := 'bons_a_approuver'; libelle := 'Bons de commande à approuver'; unite := 'bons'; detail := NULL;
  source := 'purchase_orders soumis (D-053)';
  IF p_shift IS NOT NULL OR v_engin THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_filtre;
  ELSE SELECT count(*) INTO valeur FROM public.purchase_orders po WHERE po.status = 'submitted'; fiabilite := 'mesure';
  END IF;
  IF NOT v_achats THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'paiements_a_controler'; libelle := 'Paiements à contrôler a posteriori'; unite := 'paiements'; detail := NULL;
  source := 'v_paiements_a_controler (D-055)';
  IF p_shift IS NOT NULL OR v_engin THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_filtre;
  ELSE SELECT count(*) INTO valeur FROM public.v_paiements_a_controler; fiabilite := 'mesure';
  END IF;
  IF NOT v_pay THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  -- Reste a payer : une ligne par devise lue (D-072 R3, inchange) ; avec un
  -- filtre, une seule ligne « sans donnees » (masquee sans droit des paiements).
  source := 'v_reste_a_payer : factures du loueur contrôlées et bons reçus (D-055)';
  IF p_shift IS NOT NULL OR v_engin THEN
    code := 'reste_a_payer'; libelle := 'Reste à payer aux fournisseurs'; valeur := NULL; unite := '';
    fiabilite := 'sans_donnees'; detail := CASE WHEN v_pay THEN v_na_filtre ELSE c_masque END; RETURN NEXT;
  ELSE
    detail := NULL;
    FOR r IN SELECT v.devise, sum(v.reste) AS reste FROM public.v_reste_a_payer v GROUP BY v.devise ORDER BY v.devise LOOP
      code := 'reste_a_payer_' || lower(r.devise); libelle := 'Reste à payer aux fournisseurs (' || r.devise || ')';
      valeur := round(r.reste, 2); unite := r.devise; fiabilite := 'mesure'; RETURN NEXT;
    END LOOP;
  END IF;
END;
$$;
