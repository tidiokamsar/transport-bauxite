/*
  # Lots 11 et 12 du cahier directeur : cycles, files d'attente, jumeau 2D (D-162)

  Migration additive et idempotente : aucune table, aucune colonne, aucune
  fonction existante modifiee. Le jumeau et les cycles sont des LECTURES de
  donnees existantes (`docs/SIGTB_ARCHITECTURE_CIBLE.md` section 9 : pas de
  nouveau stockage), recalculees a chaque appel, deterministes et rejouables.

  1. Reconstitution des phases d'une rotation (`cycle_bornes`, interne) a
     partir des sources reelles seulement, chaque borne avec sa nature :
     - etats du voyage (`trip_events`) : `declaree`, `validee`, `detectee`
       selon `origine` ;
     - evenements geographiques (lot 7, `evenements_geographiques`, positions
       qualifiees) : `observee_gps` ;
     - declarations de la tablette (lot 8, `evenements_operationnels`
       `arrivee_declaree`, ni rejetee ni doublon) : `declaree` ;
     - ticket CBG (`tickets_pesee_cbg.mesure_le`) : `ticket_cbg`.
     Une borne sans source est NULL : la phase est « inconnue », jamais
     estimee. Fenetre de recherche des indices (GPS, declaration) quand
     l'etat suivant manque : reglage `gps_cycle_fenetre_heures` (12 par
     defaut) ; c'est une borne de recherche, pas une duree.
  2. Mesures (`cycle_mesures`, interne) : durees entre bornes (NULL si une
     borne manque ; « incoherente » si la fin precede le debut), nature de la
     phase (meme nature aux deux bornes, sinon `calculee`), kilometres a vide
     estimes (somme des distances entre positions qualifiees successives du
     dechargement au retour au chargement ; un trou de plus de
     `gps_trajet_coupure_minutes` n'est pas franchi, `km_vide_complet` =
     false). Masquage D-151 : pour qui ne lit pas les positions, les bornes
     `observee_gps` et le point de chargement (indice GPS) sont masques
     (`masquee`) et les durees qui en dependent aussi.
  3. Lecture (SECURITY DEFINER, droit `trips` ou administrateur, perimetre
     `site_permis` depart ou arrivee comme la politique de `trips`, et
     `vehicule_permis`) :
     `cycles_rotations(debut, fin, site)`, `cycle_phases(trip)`,
     `indicateurs_cycles(debut, fin, dimension, site)` (global, camion,
     chauffeur, shift, site, point_chargement, destination ; definition,
     formule, source, unite, periode, fiabilite = part des rotations
     couvertes, repartition par nature, heure de calcul),
     `catalogue_indicateurs_cycles()`, `files_attente(instant, site)`.
     Les agregats sont calcules sur toutes les mesures (D-151 : agregats de
     cycles conserves) ; le detail par rotation est masque.
  4. Files d'attente : camions dont la derniere transition observee dans une
     zone d'attente, de chargement, de reception ou de pesee, a l'instant
     demande, est une entree ; presence sans position qualifiee recente
     (`gps_fraicheur_hors_ligne_secondes`) comptee a part ; capacite saisie
     ou « inconnue » (saturation NULL) ; fiabilite = camions actifs du site
     suivis par GPS a l'instant ; liste des camions pour les lecteurs des
     positions seulement.
*/

-- 1. Aides immuables --------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.cycle_nature_origine(p_origine text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE p_origine WHEN 'valide' THEN 'validee' WHEN 'detecte' THEN 'detectee' WHEN 'declare' THEN 'declaree' END;
$$;

-- Nature d'une phase : celle de ses deux bornes si elles concordent, sinon
-- « calculee » (bornes de sources differentes) ; masquee ou inconnue sinon.
CREATE OR REPLACE FUNCTION public.cycle_nature_phase(p_debut text, p_fin text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN p_debut = 'masquee' OR p_fin = 'masquee' THEN 'masquee'
              WHEN p_debut IS NULL OR p_fin IS NULL THEN 'inconnue'
              WHEN p_debut = p_fin THEN p_debut
              ELSE 'calculee' END;
$$;

CREATE OR REPLACE FUNCTION public.cycle_duree_s(p_debut timestamptz, p_fin timestamptz)
RETURNS bigint
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN p_debut IS NOT NULL AND p_fin IS NOT NULL AND p_fin >= p_debut
              THEN floor(extract(epoch FROM p_fin - p_debut))::bigint END;
$$;

CREATE OR REPLACE FUNCTION public.cycle_statut_phase(p_debut timestamptz, p_fin timestamptz, p_nature text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN p_nature = 'masquee' THEN 'masquee'
              WHEN p_debut IS NULL OR p_fin IS NULL THEN 'inconnue'
              WHEN p_fin < p_debut THEN 'incoherente'
              ELSE 'mesuree' END;
$$;
GRANT EXECUTE ON FUNCTION public.cycle_nature_origine(text), public.cycle_nature_phase(text, text),
  public.cycle_duree_s(timestamptz, timestamptz), public.cycle_statut_phase(timestamptz, timestamptz, text)
  TO authenticated, service_role;

-- 2. Catalogue des indicateurs (definition, formule, source, unite) ----------------
CREATE OR REPLACE FUNCTION public.catalogue_indicateurs_cycles()
RETURNS TABLE (code text, ordre integer, libelle text, definition text, formule text, source text, unite text)
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT * FROM (VALUES
    ('temps_cycle', 1, 'Temps de cycle', 'Duree d''une rotation complete, du depart a l''arrivee suivante au chargement',
     'retour au chargement - depart', 'trip_events (depart), evenements_geographiques ou arrivee declaree (retour)', 'min'),
    ('rotation', 2, 'Rotation hors retour', 'Duree du depart a la fin du dechargement, sur les etats du voyage',
     'fin du dechargement - depart', 'trip_events', 'min'),
    ('affectation', 3, 'Delai affectation-depart', 'Temps entre l''affectation et le depart', 'depart - affectation', 'trip_events', 'min'),
    ('approche', 4, 'Temps d''approche', 'Trajet a vide du depart a l''arrivee au chargement',
     'arrivee au chargement - depart', 'trip_events, evenements_geographiques (zone d''attente ou point de chargement du site), arrivee declaree', 'min'),
    ('attente_chargement', 5, 'Attente au chargement', 'Temps entre l''arrivee au chargement et le debut du chargement',
     'debut du chargement - arrivee au chargement', 'evenements_geographiques ou arrivee declaree, trip_events', 'min'),
    ('chargement', 6, 'Temps de chargement', 'Duree du chargement', 'charge - debut du chargement', 'trip_events', 'min'),
    ('transport', 7, 'Transport charge', 'Trajet charge jusqu''a l''arrivee a destination',
     'arrivee a destination - charge', 'trip_events, evenements_geographiques (zone de reception du site d''arrivee), arrivee declaree', 'min'),
    ('attente_dechargement', 8, 'Attente a destination', 'Temps entre l''arrivee a destination et le debut du dechargement',
     'debut du dechargement - arrivee a destination', 'trip_events, evenements_geographiques, arrivee declaree', 'min'),
    ('dechargement', 9, 'Temps de dechargement', 'Duree du dechargement', 'fin du dechargement - debut du dechargement', 'trip_events', 'min'),
    ('retour', 10, 'Temps de retour', 'Trajet a vide de la fin du dechargement a l''arrivee au chargement suivante',
     'retour au chargement - fin du dechargement', 'trip_events, evenements_geographiques, arrivee declaree', 'min'),
    ('km_vide', 11, 'Kilometres a vide (estimes)', 'Distance GPS estimee du dechargement au chargement suivant, non facturable',
     'somme des distances entre positions qualifiees successives, trous non franchis', 'positions_gps (qualifiees)', 'km')
  ) AS c(code, ordre, libelle, definition, formule, source, unite);
$$;
REVOKE EXECUTE ON FUNCTION public.catalogue_indicateurs_cycles() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.catalogue_indicateurs_cycles() TO authenticated, service_role;

-- 3. Bornes d'une rotation (interne, sans masquage) --------------------------------
CREATE OR REPLACE FUNCTION public.cycle_bornes(p_debut date, p_fin date, p_trip uuid DEFAULT NULL)
RETURNS TABLE (
  trip_id uuid, reference text, planned_date date, etat text, vehicle_id uuid, driver_id uuid, shift_id uuid,
  site_id uuid, destination_id uuid, point_chargement_id uuid,
  affectation_le timestamptz, affectation_nature text,
  depart_le timestamptz, depart_nature text,
  arrivee_chargement_le timestamptz, arrivee_chargement_nature text,
  debut_chargement_le timestamptz, debut_chargement_nature text,
  fin_chargement_le timestamptz, fin_chargement_nature text,
  arrivee_destination_le timestamptz, arrivee_destination_nature text,
  debut_dechargement_le timestamptz, debut_dechargement_nature text,
  pesee_le timestamptz, pesee_nature text,
  fin_dechargement_le timestamptz, fin_dechargement_nature text,
  retour_le timestamptz, retour_nature text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH p AS (
    SELECT make_interval(hours => public.gps_parametre('gps_cycle_fenetre_heures', 12)) AS fenetre
  ), t AS (
    SELECT tr.* FROM public.trips tr
     WHERE ((p_trip IS NOT NULL AND tr.id = p_trip) OR (p_trip IS NULL AND tr.planned_date BETWEEN p_debut AND p_fin))
       AND tr.etat IS NOT NULL AND tr.etat NOT IN ('DRAFT', 'PLANNED', 'CANCELLED')
  )
  SELECT t.id, t.reference, t.planned_date, t.etat, t.vehicle_id, t.driver_id, t.shift_id,
         t.departure_site_id, t.arrival_site_id, pc.zone_id,
         aff.le, aff.nature,
         dep.le, dep.nature,
         coalesce(gac.le, dac.le), CASE WHEN gac.le IS NOT NULL THEN 'observee_gps' WHEN dac.le IS NOT NULL THEN 'declaree' END,
         dch.le, dch.nature,
         fch.le, fch.nature,
         coalesce(ade.le, gad.le, dad.le),
         CASE WHEN ade.le IS NOT NULL THEN ade.nature WHEN gad.le IS NOT NULL THEN 'observee_gps' WHEN dad.le IS NOT NULL THEN 'declaree' END,
         ddc.le, ddc.nature,
         coalesce(tk.le, wi.le), CASE WHEN tk.le IS NOT NULL THEN 'ticket_cbg' ELSE wi.nature END,
         fdc.le, fdc.nature,
         coalesce(gre.le, dre.le), CASE WHEN gre.le IS NOT NULL THEN 'observee_gps' WHEN dre.le IS NOT NULL THEN 'declaree' END
    FROM t
   CROSS JOIN p
    LEFT JOIN LATERAL (SELECT e.survenu_le AS le, public.cycle_nature_origine(e.origine) AS nature FROM public.trip_events e
                        WHERE e.trip_id = t.id AND e.etat_apres = 'ASSIGNED' ORDER BY e.survenu_le, e.id LIMIT 1) aff ON true
    LEFT JOIN LATERAL (SELECT e.survenu_le AS le, public.cycle_nature_origine(e.origine) AS nature FROM public.trip_events e
                        WHERE e.trip_id = t.id AND e.etat_apres = 'AT_LOADING' ORDER BY e.survenu_le, e.id LIMIT 1) dep ON true
    LEFT JOIN LATERAL (SELECT e.survenu_le AS le, public.cycle_nature_origine(e.origine) AS nature FROM public.trip_events e
                        WHERE e.trip_id = t.id AND e.etat_apres = 'LOADING' ORDER BY e.survenu_le, e.id LIMIT 1) dch ON true
    LEFT JOIN LATERAL (SELECT e.survenu_le AS le, public.cycle_nature_origine(e.origine) AS nature FROM public.trip_events e
                        WHERE e.trip_id = t.id AND e.etat_apres = 'LOADED' ORDER BY e.survenu_le, e.id LIMIT 1) fch ON true
    LEFT JOIN LATERAL (SELECT e.survenu_le AS le, public.cycle_nature_origine(e.origine) AS nature FROM public.trip_events e
                        WHERE e.trip_id = t.id AND e.etat_apres = 'AT_DESTINATION' ORDER BY e.survenu_le, e.id LIMIT 1) ade ON true
    LEFT JOIN LATERAL (SELECT e.survenu_le AS le, public.cycle_nature_origine(e.origine) AS nature FROM public.trip_events e
                        WHERE e.trip_id = t.id AND e.etat_apres = 'UNLOADING' ORDER BY e.survenu_le, e.id LIMIT 1) ddc ON true
    LEFT JOIN LATERAL (SELECT e.survenu_le AS le, public.cycle_nature_origine(e.origine) AS nature FROM public.trip_events e
                        WHERE e.trip_id = t.id AND e.etat_apres = 'WEIGHED_IN' ORDER BY e.survenu_le, e.id LIMIT 1) wi ON true
    -- Fin du dechargement : premier etat qui quitte UNLOADING (pesee d'entree ou livre).
    LEFT JOIN LATERAL (SELECT e.survenu_le AS le, public.cycle_nature_origine(e.origine) AS nature FROM public.trip_events e
                        WHERE e.trip_id = t.id AND e.etat_avant = 'UNLOADING' ORDER BY e.survenu_le, e.id LIMIT 1) fdc ON true
    LEFT JOIN LATERAL (SELECT k.mesure_le AS le FROM public.tickets_pesee_cbg k WHERE k.trip_id = t.id LIMIT 1) tk ON true
    -- Arrivee au chargement : entree observee dans une zone d'attente ou un
    -- point de chargement du site de depart, apres le depart et avant le
    -- debut du chargement ; sinon arrivee declaree par la tablette.
    LEFT JOIN LATERAL (
      SELECT g.survenu_le AS le FROM public.evenements_geographiques g JOIN public.infrastructures_site z ON z.id = g.zone_id
       WHERE g.vehicle_id = t.vehicle_id AND g.type = 'entree' AND z.type IN ('zone_attente', 'point_chargement')
         AND (t.departure_site_id IS NULL OR z.site_id = t.departure_site_id)
         AND g.survenu_le >= dep.le AND g.survenu_le <= coalesce(dch.le, fch.le, dep.le + p.fenetre)
       ORDER BY g.survenu_le LIMIT 1) gac ON true
    LEFT JOIN LATERAL (
      SELECT o.capture_le AS le FROM public.evenements_operationnels o
       WHERE o.type = 'arrivee_declaree' AND o.statut NOT IN ('rejete', 'doublon') AND o.capture_le IS NOT NULL
         AND (o.trip_id = t.id OR (o.trip_id IS NULL AND o.vehicle_id = t.vehicle_id))
         AND o.capture_le >= dep.le AND o.capture_le <= coalesce(dch.le, fch.le, dep.le + p.fenetre)
       ORDER BY o.capture_le LIMIT 1) dac ON true
    -- Point de chargement : dernier point de chargement du site de depart
    -- dans lequel une entree est observee entre le depart et la fin du chargement.
    LEFT JOIN LATERAL (
      SELECT g.zone_id FROM public.evenements_geographiques g JOIN public.infrastructures_site z ON z.id = g.zone_id
       WHERE g.vehicle_id = t.vehicle_id AND g.type = 'entree' AND z.type = 'point_chargement'
         AND (t.departure_site_id IS NULL OR z.site_id = t.departure_site_id)
         AND g.survenu_le >= dep.le AND g.survenu_le <= coalesce(fch.le, dep.le + p.fenetre)
       ORDER BY g.survenu_le DESC LIMIT 1) pc ON true
    -- Arrivee a destination hors etat : zone de reception, de pesee ou
    -- d'attente du site d'arrivee, ou arrivee declaree, apres le chargement.
    LEFT JOIN LATERAL (
      SELECT g.survenu_le AS le FROM public.evenements_geographiques g JOIN public.infrastructures_site z ON z.id = g.zone_id
       WHERE ade.le IS NULL AND g.vehicle_id = t.vehicle_id AND g.type = 'entree'
         AND z.type IN ('depot_reception', 'pont_bascule', 'zone_attente') AND z.site_id = t.arrival_site_id
         AND g.survenu_le >= fch.le AND g.survenu_le <= coalesce(ddc.le, fdc.le, fch.le + p.fenetre)
       ORDER BY g.survenu_le LIMIT 1) gad ON true
    LEFT JOIN LATERAL (
      SELECT o.capture_le AS le FROM public.evenements_operationnels o
       WHERE ade.le IS NULL AND o.type = 'arrivee_declaree' AND o.statut NOT IN ('rejete', 'doublon') AND o.capture_le IS NOT NULL
         AND (o.trip_id = t.id OR (o.trip_id IS NULL AND o.vehicle_id = t.vehicle_id))
         AND o.capture_le >= fch.le AND o.capture_le <= coalesce(ddc.le, fdc.le, fch.le + p.fenetre)
       ORDER BY o.capture_le LIMIT 1) dad ON true
    -- Retour : premiere entree observee (ou arrivee declaree) au chargement du
    -- site de depart apres la fin du dechargement, avant le chargement de la
    -- rotation suivante du meme camion.
    LEFT JOIN LATERAL (
      SELECT min(e.survenu_le) AS le FROM public.trips n JOIN public.trip_events e ON e.trip_id = n.id AND e.etat_apres = 'LOADED'
       WHERE n.vehicle_id = t.vehicle_id AND n.id <> t.id AND e.survenu_le > fdc.le) nxt ON true
    LEFT JOIN LATERAL (
      SELECT g.survenu_le AS le FROM public.evenements_geographiques g JOIN public.infrastructures_site z ON z.id = g.zone_id
       WHERE g.vehicle_id = t.vehicle_id AND g.type = 'entree' AND z.type IN ('zone_attente', 'point_chargement')
         AND (t.departure_site_id IS NULL OR z.site_id = t.departure_site_id)
         AND g.survenu_le > fdc.le AND g.survenu_le <= coalesce(nxt.le, fdc.le + p.fenetre)
       ORDER BY g.survenu_le LIMIT 1) gre ON true
    LEFT JOIN LATERAL (
      SELECT o.capture_le AS le FROM public.evenements_operationnels o
       WHERE o.type = 'arrivee_declaree' AND o.statut NOT IN ('rejete', 'doublon') AND o.capture_le IS NOT NULL
         AND o.vehicle_id = t.vehicle_id AND o.trip_id IS DISTINCT FROM t.id
         AND o.capture_le > fdc.le AND o.capture_le <= coalesce(nxt.le, fdc.le + p.fenetre)
       ORDER BY o.capture_le LIMIT 1) dre ON true;
$$;
REVOKE EXECUTE ON FUNCTION public.cycle_bornes(date, date, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.cycle_bornes(date, date, uuid) TO service_role;
COMMENT ON FUNCTION public.cycle_bornes(date, date, uuid) IS 'D-162 (interne) : bornes des phases de chaque rotation et leur nature (declaree, validee, detectee, observee_gps, ticket_cbg) ; NULL = sans source, jamais estimee.';

-- 4. Mesures (interne) : durees, natures, km a vide, masquage D-151 ---------------
CREATE OR REPLACE FUNCTION public.cycle_mesures(p_debut date, p_fin date, p_trip uuid, p_masquer boolean)
RETURNS TABLE (
  trip_id uuid, reference text, planned_date date, etat text, vehicle_id uuid, driver_id uuid, shift_id uuid,
  site_id uuid, destination_id uuid, point_chargement_id uuid, bornes jsonb,
  affectation_s bigint, affectation_nature text, approche_s bigint, approche_nature text,
  attente_chargement_s bigint, attente_chargement_nature text, chargement_s bigint, chargement_nature text,
  transport_s bigint, transport_nature text, attente_dechargement_s bigint, attente_dechargement_nature text,
  dechargement_s bigint, dechargement_nature text, retour_s bigint, retour_nature text,
  rotation_s bigint, rotation_nature text, cycle_s bigint, cycle_nature text,
  km_vide numeric, km_vide_complet boolean)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH b AS (SELECT * FROM public.cycle_bornes(p_debut, p_fin, p_trip)),
  m AS (
    -- Masquage : une borne observee par GPS devient « masquee » sans heure.
    SELECT b.trip_id, b.reference, b.planned_date, b.etat, b.vehicle_id, b.driver_id, b.shift_id, b.site_id, b.destination_id,
           CASE WHEN p_masquer THEN NULL ELSE b.point_chargement_id END AS point_chargement_id,
           b.affectation_le AS aff, b.affectation_nature AS n_aff, b.depart_le AS dep, b.depart_nature AS n_dep,
           CASE WHEN p_masquer AND b.arrivee_chargement_nature = 'observee_gps' THEN NULL ELSE b.arrivee_chargement_le END AS ach,
           CASE WHEN p_masquer AND b.arrivee_chargement_nature = 'observee_gps' THEN 'masquee' ELSE b.arrivee_chargement_nature END AS n_ach,
           b.debut_chargement_le AS dch, b.debut_chargement_nature AS n_dch, b.fin_chargement_le AS fch, b.fin_chargement_nature AS n_fch,
           CASE WHEN p_masquer AND b.arrivee_destination_nature = 'observee_gps' THEN NULL ELSE b.arrivee_destination_le END AS ade,
           CASE WHEN p_masquer AND b.arrivee_destination_nature = 'observee_gps' THEN 'masquee' ELSE b.arrivee_destination_nature END AS n_ade,
           b.debut_dechargement_le AS ddc, b.debut_dechargement_nature AS n_ddc, b.pesee_le AS pes, b.pesee_nature AS n_pes,
           b.fin_dechargement_le AS fdc, b.fin_dechargement_nature AS n_fdc,
           CASE WHEN p_masquer AND b.retour_nature = 'observee_gps' THEN NULL ELSE b.retour_le END AS ret,
           CASE WHEN p_masquer AND b.retour_nature = 'observee_gps' THEN 'masquee' ELSE b.retour_nature END AS n_ret,
           b.retour_le AS ret_brut
      FROM b
  )
  SELECT m.trip_id, m.reference, m.planned_date, m.etat, m.vehicle_id, m.driver_id, m.shift_id, m.site_id, m.destination_id,
         m.point_chargement_id,
         jsonb_build_object(
           'affectation', jsonb_build_object('le', m.aff, 'nature', m.n_aff),
           'depart', jsonb_build_object('le', m.dep, 'nature', m.n_dep),
           'arrivee_chargement', jsonb_build_object('le', m.ach, 'nature', m.n_ach),
           'debut_chargement', jsonb_build_object('le', m.dch, 'nature', m.n_dch),
           'fin_chargement', jsonb_build_object('le', m.fch, 'nature', m.n_fch),
           'arrivee_destination', jsonb_build_object('le', m.ade, 'nature', m.n_ade),
           'debut_dechargement', jsonb_build_object('le', m.ddc, 'nature', m.n_ddc),
           'pesee', jsonb_build_object('le', m.pes, 'nature', m.n_pes),
           'fin_dechargement', jsonb_build_object('le', m.fdc, 'nature', m.n_fdc),
           'retour', jsonb_build_object('le', m.ret, 'nature', m.n_ret)),
         public.cycle_duree_s(m.aff, m.dep), public.cycle_nature_phase(m.n_aff, m.n_dep),
         public.cycle_duree_s(m.dep, m.ach), public.cycle_nature_phase(m.n_dep, m.n_ach),
         public.cycle_duree_s(m.ach, m.dch), public.cycle_nature_phase(m.n_ach, m.n_dch),
         public.cycle_duree_s(m.dch, m.fch), public.cycle_nature_phase(m.n_dch, m.n_fch),
         public.cycle_duree_s(m.fch, m.ade), public.cycle_nature_phase(m.n_fch, m.n_ade),
         public.cycle_duree_s(m.ade, m.ddc), public.cycle_nature_phase(m.n_ade, m.n_ddc),
         public.cycle_duree_s(m.ddc, m.fdc), public.cycle_nature_phase(m.n_ddc, m.n_fdc),
         public.cycle_duree_s(m.fdc, m.ret), public.cycle_nature_phase(m.n_fdc, m.n_ret),
         public.cycle_duree_s(m.dep, m.fdc), public.cycle_nature_phase(m.n_dep, m.n_fdc),
         public.cycle_duree_s(m.dep, m.ret), public.cycle_nature_phase(m.n_dep, m.n_ret),
         kv.km, kv.complet
    FROM m
    LEFT JOIN LATERAL (
      SELECT round((sum(s.d) FILTER (WHERE NOT s.trou) / 1000.0)::numeric, 2) AS km, bool_and(NOT s.trou) AS complet
        FROM (SELECT public.gps_distance_m(lag(q.latitude) OVER w, lag(q.longitude) OVER w, q.latitude, q.longitude) AS d,
                     (q.capture_le - lag(q.capture_le) OVER w) > make_interval(mins => public.gps_parametre('gps_trajet_coupure_minutes', 10)) AS trou
                FROM public.positions_gps q
               WHERE q.vehicle_id = m.vehicle_id AND public.gps_position_qualifiee(q.qualite)
                 AND q.capture_le >= m.fdc AND q.capture_le <= m.ret_brut
              WINDOW w AS (ORDER BY q.capture_le, q.id)) s
       WHERE s.d IS NOT NULL AND m.fdc IS NOT NULL AND m.ret_brut IS NOT NULL) kv ON true;
$$;
REVOKE EXECUTE ON FUNCTION public.cycle_mesures(date, date, uuid, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.cycle_mesures(date, date, uuid, boolean) TO service_role;

-- Garde commune des lectures : droit trips (ou administrateur), periode bornee.
CREATE OR REPLACE FUNCTION public.cycle_exiger_lecture(p_debut date, p_fin date)
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT (public.is_admin() OR public.has_module_view('trips')) THEN
    RAISE EXCEPTION 'Droit de lecture des voyages requis' USING ERRCODE = '42501';
  END IF;
  IF p_debut IS NULL OR p_fin IS NULL OR p_fin < p_debut OR p_fin - p_debut > 366 THEN
    RAISE EXCEPTION 'Periode invalide (debut, fin, 366 jours au plus)' USING ERRCODE = '22023';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.cycle_exiger_lecture(date, date) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.cycle_exiger_lecture(date, date) TO service_role;

-- 5. Lectures publiques -------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.cycles_rotations(p_debut date, p_fin date, p_site uuid DEFAULT NULL)
RETURNS TABLE (
  trip_id uuid, reference text, planned_date date, etat text,
  vehicle_id uuid, immatriculation text, driver_id uuid, chauffeur_nom text, shift_id uuid, shift_nom text,
  site_id uuid, site_nom text, destination_id uuid, destination_nom text, point_chargement_id uuid, point_chargement text,
  bornes jsonb,
  affectation_s bigint, affectation_nature text, approche_s bigint, approche_nature text,
  attente_chargement_s bigint, attente_chargement_nature text, chargement_s bigint, chargement_nature text,
  transport_s bigint, transport_nature text, attente_dechargement_s bigint, attente_dechargement_nature text,
  dechargement_s bigint, dechargement_nature text, retour_s bigint, retour_nature text,
  rotation_s bigint, rotation_nature text, cycle_s bigint, cycle_nature text,
  km_vide numeric, km_vide_nature text, km_vide_complet boolean,
  phases_connues integer, positions_visibles boolean, calcule_le timestamptz)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_visibles boolean := public.positions_lisibles();
BEGIN
  PERFORM public.cycle_exiger_lecture(p_debut, p_fin);
  RETURN QUERY
  SELECT m.trip_id, m.reference, m.planned_date, m.etat,
         m.vehicle_id, v.registration::text, m.driver_id, d.name::text, m.shift_id, w.display_name::text,
         m.site_id, s1.name::text, m.destination_id, s2.name::text, m.point_chargement_id, z.code || ' · ' || z.libelle,
         m.bornes,
         m.affectation_s, m.affectation_nature, m.approche_s, m.approche_nature,
         m.attente_chargement_s, m.attente_chargement_nature, m.chargement_s, m.chargement_nature,
         m.transport_s, m.transport_nature, m.attente_dechargement_s, m.attente_dechargement_nature,
         m.dechargement_s, m.dechargement_nature, m.retour_s, m.retour_nature,
         m.rotation_s, m.rotation_nature, m.cycle_s, m.cycle_nature,
         m.km_vide, CASE WHEN m.km_vide IS NOT NULL THEN 'estimee_gps_non_facturable' END, m.km_vide_complet,
         ((m.approche_s IS NOT NULL)::int + (m.attente_chargement_s IS NOT NULL)::int + (m.chargement_s IS NOT NULL)::int
          + (m.transport_s IS NOT NULL)::int + (m.attente_dechargement_s IS NOT NULL)::int + (m.dechargement_s IS NOT NULL)::int
          + (m.retour_s IS NOT NULL)::int + (m.affectation_s IS NOT NULL)::int),
         v_visibles, now()
    FROM public.cycle_mesures(p_debut, p_fin, NULL, NOT v_visibles) m
    LEFT JOIN public.vehicles v ON v.id = m.vehicle_id
    LEFT JOIN public.drivers d ON d.id = m.driver_id
    LEFT JOIN public.work_shifts w ON w.id = m.shift_id
    LEFT JOIN public.sites s1 ON s1.id = m.site_id
    LEFT JOIN public.sites s2 ON s2.id = m.destination_id
    LEFT JOIN public.infrastructures_site z ON z.id = m.point_chargement_id
   WHERE (public.site_permis(m.site_id) OR public.site_permis(m.destination_id))
     AND (m.vehicle_id IS NULL OR public.vehicule_permis(m.vehicle_id))
     AND (p_site IS NULL OR m.site_id = p_site OR m.destination_id = p_site)
   ORDER BY m.planned_date DESC, m.reference;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.cycles_rotations(date, date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cycles_rotations(date, date, uuid) TO authenticated, service_role;
COMMENT ON FUNCTION public.cycles_rotations(date, date, uuid) IS 'D-162 : phases reconstituees par rotation (date prevue dans la periode), durees en secondes et nature de chaque phase ; bornes GPS masquees hors D-151 ; perimetre de site.';

-- Detail d'une rotation : une ligne par phase, dans l'ordre du cycle.
CREATE OR REPLACE FUNCTION public.cycle_phases(p_trip uuid)
RETURNS TABLE (ordre integer, phase text, libelle text, debut timestamptz, fin timestamptz, duree_s bigint,
               nature text, nature_debut text, nature_fin text, statut text)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_visibles boolean := public.positions_lisibles(); m record;
BEGIN
  IF NOT (public.is_admin() OR public.has_module_view('trips')) THEN
    RAISE EXCEPTION 'Droit de lecture des voyages requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO m FROM public.cycle_mesures(NULL, NULL, p_trip, NOT v_visibles) c
   WHERE (public.site_permis(c.site_id) OR public.site_permis(c.destination_id))
     AND (c.vehicle_id IS NULL OR public.vehicule_permis(c.vehicle_id));
  IF NOT FOUND THEN
    RETURN;
  END IF;
  RETURN QUERY
  WITH x(ordre, phase, libelle, a, b) AS (VALUES
    (1, 'affectation', 'Affectation', 'affectation', 'depart'),
    (2, 'depart', 'Depart', 'depart', 'depart'),
    (3, 'approche_chargement', 'Approche du chargement', 'depart', 'arrivee_chargement'),
    (4, 'attente_chargement', 'Attente au chargement', 'arrivee_chargement', 'debut_chargement'),
    (5, 'chargement', 'Chargement', 'debut_chargement', 'fin_chargement'),
    (6, 'transport_charge', 'Transport charge', 'fin_chargement', 'arrivee_destination'),
    (7, 'attente_destination', 'Attente a destination', 'arrivee_destination', 'debut_dechargement'),
    (8, 'pesee', 'Pesee', 'pesee', 'pesee'),
    (9, 'dechargement', 'Dechargement', 'debut_dechargement', 'fin_dechargement'),
    (10, 'retour', 'Retour', 'fin_dechargement', 'retour'))
  SELECT x.ordre, x.phase, x.libelle,
         (m.bornes -> x.a ->> 'le')::timestamptz, (m.bornes -> x.b ->> 'le')::timestamptz,
         CASE WHEN x.a <> x.b THEN public.cycle_duree_s((m.bornes -> x.a ->> 'le')::timestamptz, (m.bornes -> x.b ->> 'le')::timestamptz) END,
         public.cycle_nature_phase(m.bornes -> x.a ->> 'nature', m.bornes -> x.b ->> 'nature'),
         m.bornes -> x.a ->> 'nature', m.bornes -> x.b ->> 'nature',
         CASE WHEN x.a = x.b THEN CASE WHEN m.bornes -> x.a ->> 'nature' = 'masquee' THEN 'masquee'
                                       WHEN m.bornes -> x.a ->> 'le' IS NULL THEN 'inconnue' ELSE 'instant' END
              ELSE public.cycle_statut_phase((m.bornes -> x.a ->> 'le')::timestamptz, (m.bornes -> x.b ->> 'le')::timestamptz,
                     public.cycle_nature_phase(m.bornes -> x.a ->> 'nature', m.bornes -> x.b ->> 'nature')) END
    FROM x ORDER BY x.ordre;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.cycle_phases(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cycle_phases(uuid) TO authenticated, service_role;

-- Indicateurs par dimension. Agregats sur toutes les mesures (D-151 :
-- agregats de cycles conserves), perimetre de site de l'appelant.
CREATE OR REPLACE FUNCTION public.indicateurs_cycles(p_debut date, p_fin date, p_dimension text DEFAULT 'global', p_site uuid DEFAULT NULL)
RETURNS TABLE (
  dimension text, cle text, libelle text, indicateur text, indicateur_libelle text, ordre integer,
  definition text, formule text, source text, unite text,
  rotations integer, couvertes integer, fiabilite_pct numeric,
  couvertes_gps integer, couvertes_declarees integer, couvertes_calculees integer,
  moyenne numeric, mediane numeric, minimum numeric, maximum numeric,
  periode_debut date, periode_fin date, calcule_le timestamptz)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.cycle_exiger_lecture(p_debut, p_fin);
  IF p_dimension IS NULL OR p_dimension NOT IN ('global', 'camion', 'chauffeur', 'shift', 'site', 'point_chargement', 'destination') THEN
    RAISE EXCEPTION 'Dimension inconnue (global, camion, chauffeur, shift, site, point_chargement, destination)' USING ERRCODE = '22023';
  END IF;
  RETURN QUERY
  WITH m AS (
    SELECT c.* FROM public.cycle_mesures(p_debut, p_fin, NULL, false) c
     WHERE (public.site_permis(c.site_id) OR public.site_permis(c.destination_id))
       AND (c.vehicle_id IS NULL OR public.vehicule_permis(c.vehicle_id))
       AND (p_site IS NULL OR c.site_id = p_site OR c.destination_id = p_site)
  ), d AS (
    SELECT m.*,
           CASE p_dimension WHEN 'global' THEN 'global' WHEN 'camion' THEN m.vehicle_id::text WHEN 'chauffeur' THEN m.driver_id::text
                WHEN 'shift' THEN m.shift_id::text WHEN 'site' THEN m.site_id::text WHEN 'point_chargement' THEN m.point_chargement_id::text
                ELSE m.destination_id::text END AS k
      FROM m
  ), v AS (
    SELECT coalesce(d.k, 'inconnu') AS k, x.code, x.valeur, x.nature
      FROM d CROSS JOIN LATERAL (VALUES
        ('temps_cycle', d.cycle_s / 60.0, d.cycle_nature), ('rotation', d.rotation_s / 60.0, d.rotation_nature),
        ('affectation', d.affectation_s / 60.0, d.affectation_nature), ('approche', d.approche_s / 60.0, d.approche_nature),
        ('attente_chargement', d.attente_chargement_s / 60.0, d.attente_chargement_nature),
        ('chargement', d.chargement_s / 60.0, d.chargement_nature), ('transport', d.transport_s / 60.0, d.transport_nature),
        ('attente_dechargement', d.attente_dechargement_s / 60.0, d.attente_dechargement_nature),
        ('dechargement', d.dechargement_s / 60.0, d.dechargement_nature), ('retour', d.retour_s / 60.0, d.retour_nature),
        ('km_vide', d.km_vide, CASE WHEN d.km_vide IS NOT NULL THEN 'observee_gps' END)) AS x(code, valeur, nature)
  ), g AS (
    SELECT v.k, v.code, count(*)::int AS n, count(v.valeur)::int AS c,
           count(v.valeur) FILTER (WHERE v.nature = 'observee_gps')::int AS c_gps,
           count(v.valeur) FILTER (WHERE v.nature IN ('declaree', 'validee', 'detectee', 'ticket_cbg'))::int AS c_decl,
           count(v.valeur) FILTER (WHERE v.nature = 'calculee')::int AS c_calc,
           round(avg(v.valeur)::numeric, 1) AS moy,
           round((percentile_cont(0.5) WITHIN GROUP (ORDER BY v.valeur))::numeric, 1) AS med,
           round(min(v.valeur)::numeric, 1) AS mini, round(max(v.valeur)::numeric, 1) AS maxi
      FROM v GROUP BY v.k, v.code
  )
  SELECT p_dimension, g.k,
         CASE WHEN g.k = 'global' THEN 'Ensemble'
              WHEN g.k = 'inconnu' THEN CASE p_dimension WHEN 'point_chargement' THEN 'Inconnu (aucune entree GPS observee)' ELSE 'Non renseigne' END
              WHEN p_dimension = 'camion' THEN (SELECT x.registration::text FROM public.vehicles x WHERE x.id::text = g.k)
              WHEN p_dimension = 'chauffeur' THEN (SELECT x.name::text FROM public.drivers x WHERE x.id::text = g.k)
              WHEN p_dimension = 'shift' THEN (SELECT x.display_name::text FROM public.work_shifts x WHERE x.id::text = g.k)
              WHEN p_dimension = 'point_chargement' THEN (SELECT x.code || ' · ' || x.libelle FROM public.infrastructures_site x WHERE x.id::text = g.k)
              ELSE (SELECT x.name::text FROM public.sites x WHERE x.id::text = g.k) END,
         g.code, c.libelle, c.ordre, c.definition, c.formule, c.source, c.unite,
         g.n, g.c, CASE WHEN g.n > 0 THEN round(100.0 * g.c / g.n, 1) END,
         g.c_gps, g.c_decl, g.c_calc, g.moy, g.med, g.mini, g.maxi,
         p_debut, p_fin, now()
    FROM g JOIN public.catalogue_indicateurs_cycles() c ON c.code = g.code
   ORDER BY g.k, c.ordre;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.indicateurs_cycles(date, date, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.indicateurs_cycles(date, date, text, uuid) TO authenticated, service_role;
COMMENT ON FUNCTION public.indicateurs_cycles(date, date, text, uuid) IS 'D-162 (CDC 4.1, 5.8) : indicateurs de cycle par dimension, definition, formule, source, unite, fiabilite (part des rotations couvertes) et repartition par nature, periode et heure de calcul.';

-- 6. Files d'attente a un instant ---------------------------------------------------
CREATE OR REPLACE FUNCTION public.files_attente(p_instant timestamptz DEFAULT NULL, p_site uuid DEFAULT NULL)
RETURNS TABLE (
  zone_id uuid, zone_code text, zone_libelle text, zone_type text, site_id uuid, site_nom text,
  capacite numeric, unite_capacite text, presents integer, presents_sans_position_recente integer,
  saturation_pct numeric, attente_max_s bigint, attente_moyenne_s bigint, camions jsonb,
  camions_actifs_site integer, camions_suivis_site integer, fiabilite_pct numeric,
  instant timestamptz, source text, positions_visibles boolean, calcule_le timestamptz)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_instant timestamptz := coalesce(p_instant, now());
  v_visibles boolean := public.positions_lisibles();
  v_hors_ligne interval := make_interval(secs => public.gps_parametre('gps_fraicheur_hors_ligne_secondes', 900));
BEGIN
  IF NOT (public.is_admin() OR public.has_module_view('trips') OR v_visibles) THEN
    RAISE EXCEPTION 'Droit de lecture des voyages ou des positions requis' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY
  WITH z AS (
    SELECT i.* FROM public.infrastructures_site i
     WHERE i.type IN ('zone_attente', 'point_chargement', 'depot_reception', 'pont_bascule') AND i.statut <> 'archivee'
       AND public.site_permis(i.site_id) AND (p_site IS NULL OR i.site_id = p_site)
  ), dern AS (
    SELECT DISTINCT ON (g.vehicle_id, g.zone_id) g.vehicle_id, g.zone_id, g.type, g.survenu_le
      FROM public.evenements_geographiques g JOIN z ON z.id = g.zone_id
     WHERE g.survenu_le <= v_instant
     ORDER BY g.vehicle_id, g.zone_id, g.survenu_le DESC
  ), pres AS (
    SELECT dern.zone_id, dern.vehicle_id, dern.survenu_le AS entree_le,
           NOT EXISTS (SELECT 1 FROM public.positions_gps q
                        WHERE q.vehicle_id = dern.vehicle_id AND public.gps_position_qualifiee(q.qualite)
                          AND q.capture_le <= v_instant AND q.capture_le > v_instant - v_hors_ligne) AS sans_recente
      FROM dern WHERE dern.type = 'entree' AND public.vehicule_permis(dern.vehicle_id)
  ), suivi AS (
    SELECT v.site_id, count(*)::int AS actifs,
           count(*) FILTER (WHERE EXISTS (SELECT 1 FROM public.positions_gps q
                                           WHERE q.vehicle_id = v.id AND public.gps_position_qualifiee(q.qualite)
                                             AND q.capture_le <= v_instant AND q.capture_le > v_instant - v_hors_ligne))::int AS suivis
      FROM public.vehicles v WHERE v.status::text = 'active' GROUP BY v.site_id
  )
  SELECT z.id, z.code, z.libelle, z.type, z.site_id, s.name::text, z.capacite, z.unite_capacite,
         count(p.vehicle_id)::int, count(p.vehicle_id) FILTER (WHERE p.sans_recente)::int,
         CASE WHEN z.capacite IS NOT NULL AND lower(btrim(z.unite_capacite)) IN ('camions', 'camion', 'vehicules', 'vehicule')
              THEN round(100.0 * count(p.vehicle_id) / z.capacite, 1) END,
         max(floor(extract(epoch FROM v_instant - p.entree_le)))::bigint,
         avg(floor(extract(epoch FROM v_instant - p.entree_le)))::bigint,
         CASE WHEN v_visibles THEN coalesce(jsonb_agg(jsonb_build_object('vehicle_id', p.vehicle_id, 'immatriculation', vh.registration,
                'entree_le', p.entree_le, 'sans_position_recente', p.sans_recente) ORDER BY p.entree_le)
                FILTER (WHERE p.vehicle_id IS NOT NULL), '[]'::jsonb) END,
         coalesce(su.actifs, 0), coalesce(su.suivis, 0),
         CASE WHEN coalesce(su.actifs, 0) > 0 THEN round(100.0 * su.suivis / su.actifs, 1) END,
         v_instant, 'evenements_geographiques (indice GPS, positions qualifiees)', v_visibles, now()
    FROM z
    LEFT JOIN public.sites s ON s.id = z.site_id
    LEFT JOIN pres p ON p.zone_id = z.id
    LEFT JOIN public.vehicles vh ON vh.id = p.vehicle_id
    LEFT JOIN suivi su ON su.site_id IS NOT DISTINCT FROM z.site_id
   GROUP BY z.id, z.code, z.libelle, z.type, z.site_id, s.name, z.capacite, z.unite_capacite, su.actifs, su.suivis
   ORDER BY s.name, z.type, z.code;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.files_attente(timestamptz, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.files_attente(timestamptz, uuid) TO authenticated, service_role;
COMMENT ON FUNCTION public.files_attente(timestamptz, uuid) IS 'D-162 : camions presents a l''instant dans les zones d''attente, de chargement, de reception et de pesee (derniere transition observee = entree), presences sans position recente a part, capacite saisie ou inconnue, fiabilite = part des camions actifs du site suivis ; liste des camions pour les lecteurs des positions (D-151).';
