/*
  # Temps et arrets (D-231, lot A) : cycles corriges, codes de temps, arrets declares, rapport de poste

  Existant verifie avant creation (cartographie, CDC 33) :
  - cycles D-162 (`20261205100000_jumeau_cycles`, seule definition de
    `cycle_bornes`, `cycle_mesures`, `cycle_phases`,
    `catalogue_indicateurs_cycles`) : le passage `ASSIGNED -> AT_LOADING` y
    etait lu comme le DEPART du camion, l'arrivee au chargement cherchee dans
    une entree de zone GPS ou une arrivee declaree. `cycles_rotations` et
    `indicateurs_cycles` lisent `cycle_mesures` (signatures conservees, non
    redefinies) ; `simulation`, tableau de bord (D-251) et perimetre
    documents lisent `indicateurs_cycles` (inchange) ;
  - D-213 : la tablette fait confirmer `AT_LOADING` par le bouton « Je suis
    arrive au chargement » ;
  - `classes_causes_arret` (D-197) : classement technique / non technique des
    six causes d'immobilisation, conserve tel quel ;
  - evenements a qualifier (D-159) `evenements_operationnels`, saisies de la
    tablette par la porte `appareil_synchroniser` (D-221 : `terrain_saisie_existante`,
    `terrain_nombre_fini`, liste blanche `sync_operations_autorisees`,
    emetteur `appareil`), declaration d'un compte par
    `synchroniser_saisies_mobile` (D-216 : `declarer_evenement_compte`) ;
    voyage engage `terrain_voyage_engage` (D-213) ;
  - centre de controle : `dossier_ouvrir_evenement` (derniere definition
    20261230090000_mission_consignes_chauffeur) ;
  - postes (`postes`, `postes_equipe`, `work_shifts`) ; heures d'un poste
    calculees comme D-197 (`date_poste + start_time` en UTC).

  Ce lot :
  1. DECISION DU PROPRIETAIRE (2026-11-24) : `AT_LOADING` = ARRIVEE au
     chargement. `cycle_bornes`, `cycle_mesures`, `cycle_phases` et
     `catalogue_indicateurs_cycles` reprises (signatures inchangees) :
     route a vide = de la livraison precedente du meme camion (fin du
     dechargement, dans la fenetre `gps_cycle_fenetre_heures` avant
     l'arrivee) ou, a defaut, de l'affectation, jusqu'a `AT_LOADING` ;
     attente au chargement = `AT_LOADING -> LOADING` ; chargement =
     `LOADING -> LOADED` ; transport, attente a destination, dechargement
     inchanges ; retour = fin du dechargement -> `AT_LOADING` suivant du meme
     camion (dans la fenetre). Heures = heures des etapes enregistrees
     (`trip_events`, etapes confirmees D-213) ; absence = inconnue, jamais
     estimee. La colonne interne `depart_le` de `cycle_bornes` porte le debut
     de la route a vide (cle `debut_route_vide` dans `bornes`).
  2. Catalogue parametrable `codes_temps` (classe du modele GMG, imputation
     KOGON / Neemba / CBG / externe ou a definir, saisie calcule / chauffeur /
     bureau, actif) ; ecriture par `definir_code_temps` (administrateur),
     journal `codes_temps_journal` append-only. Initialisation : codes du
     benchmark (section 3), referentiel de travail (libelles a valider avec
     l'exploitation et Neemba), AUCUNE imputation (a saisir par
     l'administrateur). Une ligne existante n'est jamais ecrasee.
  3. Arrets declares : types `arret_debut` (a qualifier) et `arret_fin`
     (fin d'un arret, sans qualification propre). `appareil_declarer_arret`
     (tablette, service_role seul, porte `appareil_synchroniser`, emetteur
     appareil) et `declarer_arret_compte` (compte, porte
     `synchroniser_saisies_mobile`, emetteur compte). Un arret ouvert a la
     fois par camion ; la fin ferme l'arret ouvert du camion. Lecture
     `v_arrets_terrain` (perimetre des evenements). `appareil_codes_arret()`
     : codes visibles du chauffeur et arret ouvert du camion.
     Les arrets n'ouvrent pas de dossier au centre de controle (leur file est
     `v_arrets_terrain`) : `dossier_ouvrir_evenement` reprise.
  4. `rapport_temps_poste(poste)` : temps du poste par camion et par code,
     classe et imputation ; arrets declares prioritaires sur les phases du
     cycle ; temps sans source = « non renseigne » ; periode, source,
     couverture (fiabilite) et heure de calcul.

  Additive et idempotente (CREATE ... IF NOT EXISTS, CREATE OR REPLACE,
  ON CONFLICT). Retour arriere : revert de la PR ; reprendre les definitions
  D-162 de 20261205100000 ; `UPDATE public.sync_operations_autorisees SET
  actif = false WHERE decision = 'D-231'` ; tables conservees.
*/

-- 1. Cycles : AT_LOADING = arrivee au chargement (decision du proprietaire du 2026-11-24) ------------------
CREATE OR REPLACE FUNCTION public.catalogue_indicateurs_cycles()
RETURNS TABLE (code text, ordre integer, libelle text, definition text, formule text, source text, unite text)
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT * FROM (VALUES
    ('temps_cycle', 1, 'Temps de cycle', 'Duree d''une rotation complete, de l''arrivee au chargement a l''arrivee suivante au chargement du meme camion',
     'arrivee suivante au chargement (AT_LOADING) - arrivee au chargement (AT_LOADING)', 'trip_events (etapes enregistrees)', 'min'),
    ('rotation', 2, 'Rotation hors retour', 'Duree de l''arrivee au chargement a la fin du dechargement',
     'fin du dechargement - arrivee au chargement (AT_LOADING)', 'trip_events', 'min'),
    ('affectation', 3, 'Mise en place', 'Temps entre l''affectation et l''arrivee au chargement',
     'arrivee au chargement (AT_LOADING) - affectation', 'trip_events', 'min'),
    ('approche', 4, 'Route a vide', 'Trajet a vide de la livraison precedente du camion (ou, a defaut, de l''affectation) a l''arrivee au chargement',
     'arrivee au chargement (AT_LOADING) - livraison precedente (ou affectation)', 'trip_events', 'min'),
    ('attente_chargement', 5, 'Attente au chargement', 'Temps entre l''arrivee au chargement et le debut du chargement',
     'debut du chargement (LOADING) - arrivee au chargement (AT_LOADING)', 'trip_events', 'min'),
    ('chargement', 6, 'Temps de chargement', 'Duree du chargement', 'charge (LOADED) - debut du chargement (LOADING)', 'trip_events', 'min'),
    ('transport', 7, 'Transport charge', 'Trajet charge jusqu''a l''arrivee a destination',
     'arrivee a destination - charge', 'trip_events ; a defaut, evenements_geographiques (zone de reception du site d''arrivee) ou arrivee declaree', 'min'),
    ('attente_dechargement', 8, 'Attente a destination', 'Temps entre l''arrivee a destination et le debut du dechargement',
     'debut du dechargement - arrivee a destination', 'trip_events ; a defaut, evenements_geographiques ou arrivee declaree', 'min'),
    ('dechargement', 9, 'Temps de dechargement', 'Duree du dechargement', 'fin du dechargement - debut du dechargement', 'trip_events', 'min'),
    ('retour', 10, 'Temps de retour', 'Trajet a vide de la fin du dechargement a l''arrivee suivante au chargement du meme camion',
     'arrivee suivante au chargement (AT_LOADING) - fin du dechargement', 'trip_events', 'min'),
    ('km_vide', 11, 'Kilometres a vide (estimes)', 'Distance GPS estimee du dechargement au chargement suivant, non facturable',
     'somme des distances entre positions qualifiees successives, trous non franchis', 'positions_gps (qualifiees)', 'km')
  ) AS c(code, ordre, libelle, definition, formule, source, unite);
$$;
REVOKE EXECUTE ON FUNCTION public.catalogue_indicateurs_cycles() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.catalogue_indicateurs_cycles() TO authenticated, service_role;

-- Bornes d'une rotation (interne). D-231 : arrivee au chargement = etape AT_LOADING ;
-- depart_le = debut de la route a vide (livraison precedente du camion, sinon affectation) ;
-- retour = AT_LOADING suivant du meme camion. Destination : inchangee (D-162).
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
         coalesce(prv.le, aff.le), CASE WHEN prv.le IS NOT NULL THEN prv.nature ELSE aff.nature END,
         ach.le, ach.nature,
         dch.le, dch.nature,
         fch.le, fch.nature,
         coalesce(ade.le, gad.le, dad.le),
         CASE WHEN ade.le IS NOT NULL THEN ade.nature WHEN gad.le IS NOT NULL THEN 'observee_gps' WHEN dad.le IS NOT NULL THEN 'declaree' END,
         ddc.le, ddc.nature,
         coalesce(tk.le, wi.le), CASE WHEN tk.le IS NOT NULL THEN 'ticket_cbg' ELSE wi.nature END,
         fdc.le, fdc.nature,
         ret.le, ret.nature
    FROM t
   CROSS JOIN p
    LEFT JOIN LATERAL (SELECT e.survenu_le AS le, public.cycle_nature_origine(e.origine) AS nature FROM public.trip_events e
                        WHERE e.trip_id = t.id AND e.etat_apres = 'ASSIGNED' ORDER BY e.survenu_le, e.id LIMIT 1) aff ON true
    -- Arrivee au chargement : etape AT_LOADING (D-231, bouton « Je suis arrive au chargement », D-213).
    LEFT JOIN LATERAL (SELECT e.survenu_le AS le, public.cycle_nature_origine(e.origine) AS nature FROM public.trip_events e
                        WHERE e.trip_id = t.id AND e.etat_apres = 'AT_LOADING' ORDER BY e.survenu_le, e.id LIMIT 1) ach ON true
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
    -- Debut de la route a vide : derniere fin de dechargement d'un autre voyage du meme camion,
    -- au plus tard a l'arrivee au chargement et dans la fenetre de recherche.
    LEFT JOIN LATERAL (
      SELECT e.survenu_le AS le, public.cycle_nature_origine(e.origine) AS nature
        FROM public.trips n JOIN public.trip_events e ON e.trip_id = n.id AND e.etat_avant = 'UNLOADING'
       WHERE n.vehicle_id = t.vehicle_id AND n.id <> t.id AND ach.le IS NOT NULL
         AND e.survenu_le <= ach.le AND e.survenu_le >= ach.le - p.fenetre
       ORDER BY e.survenu_le DESC, e.id DESC LIMIT 1) prv ON true
    -- Point de chargement : dernier point de chargement du site de depart dans lequel une
    -- entree est observee entre l'arrivee au chargement et la fin du chargement (indice GPS).
    LEFT JOIN LATERAL (
      SELECT g.zone_id FROM public.evenements_geographiques g JOIN public.infrastructures_site z ON z.id = g.zone_id
       WHERE g.vehicle_id = t.vehicle_id AND g.type = 'entree' AND z.type = 'point_chargement'
         AND (t.departure_site_id IS NULL OR z.site_id = t.departure_site_id)
         AND g.survenu_le >= ach.le AND g.survenu_le <= coalesce(fch.le, ach.le + p.fenetre)
       ORDER BY g.survenu_le DESC LIMIT 1) pc ON true
    -- Arrivee a destination hors etat (inchange, D-162).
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
    -- Retour : arrivee au chargement (AT_LOADING) suivante du meme camion, apres la fin du
    -- dechargement et dans la fenetre de recherche ; sinon inconnue.
    LEFT JOIN LATERAL (
      SELECT e.survenu_le AS le, public.cycle_nature_origine(e.origine) AS nature
        FROM public.trips n JOIN public.trip_events e ON e.trip_id = n.id AND e.etat_apres = 'AT_LOADING'
       WHERE n.vehicle_id = t.vehicle_id AND n.id <> t.id AND fdc.le IS NOT NULL
         AND e.survenu_le > fdc.le AND e.survenu_le <= fdc.le + p.fenetre
       ORDER BY e.survenu_le, e.id LIMIT 1) ret ON true;
$$;
REVOKE EXECUTE ON FUNCTION public.cycle_bornes(date, date, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.cycle_bornes(date, date, uuid) TO service_role;
COMMENT ON FUNCTION public.cycle_bornes(date, date, uuid) IS
  'D-162, corrige par D-231 (interne) : bornes des phases de chaque rotation et leur nature. AT_LOADING = arrivee au chargement ; depart_le = debut de la route a vide (livraison precedente du camion, sinon affectation) ; retour = AT_LOADING suivant du camion ; NULL = sans source, jamais estimee.';

-- Mesures (interne). D-231 : mise en place = affectation -> arrivee au chargement ;
-- route a vide = debut de la route a vide -> arrivee ; rotation = arrivee -> fin du
-- dechargement ; cycle = arrivee -> arrivee suivante. Masquage D-151 inchange.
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
    SELECT b.trip_id, b.reference, b.planned_date, b.etat, b.vehicle_id, b.driver_id, b.shift_id, b.site_id, b.destination_id,
           CASE WHEN p_masquer THEN NULL ELSE b.point_chargement_id END AS point_chargement_id,
           b.affectation_le AS aff, b.affectation_nature AS n_aff, b.depart_le AS dep, b.depart_nature AS n_dep,
           b.arrivee_chargement_le AS ach, b.arrivee_chargement_nature AS n_ach,
           b.debut_chargement_le AS dch, b.debut_chargement_nature AS n_dch, b.fin_chargement_le AS fch, b.fin_chargement_nature AS n_fch,
           CASE WHEN p_masquer AND b.arrivee_destination_nature = 'observee_gps' THEN NULL ELSE b.arrivee_destination_le END AS ade,
           CASE WHEN p_masquer AND b.arrivee_destination_nature = 'observee_gps' THEN 'masquee' ELSE b.arrivee_destination_nature END AS n_ade,
           b.debut_dechargement_le AS ddc, b.debut_dechargement_nature AS n_ddc, b.pesee_le AS pes, b.pesee_nature AS n_pes,
           b.fin_dechargement_le AS fdc, b.fin_dechargement_nature AS n_fdc,
           b.retour_le AS ret, b.retour_nature AS n_ret
      FROM b
  )
  SELECT m.trip_id, m.reference, m.planned_date, m.etat, m.vehicle_id, m.driver_id, m.shift_id, m.site_id, m.destination_id,
         m.point_chargement_id,
         jsonb_build_object(
           'affectation', jsonb_build_object('le', m.aff, 'nature', m.n_aff),
           'debut_route_vide', jsonb_build_object('le', m.dep, 'nature', m.n_dep),
           'arrivee_chargement', jsonb_build_object('le', m.ach, 'nature', m.n_ach),
           'debut_chargement', jsonb_build_object('le', m.dch, 'nature', m.n_dch),
           'fin_chargement', jsonb_build_object('le', m.fch, 'nature', m.n_fch),
           'arrivee_destination', jsonb_build_object('le', m.ade, 'nature', m.n_ade),
           'debut_dechargement', jsonb_build_object('le', m.ddc, 'nature', m.n_ddc),
           'pesee', jsonb_build_object('le', m.pes, 'nature', m.n_pes),
           'fin_dechargement', jsonb_build_object('le', m.fdc, 'nature', m.n_fdc),
           'retour', jsonb_build_object('le', m.ret, 'nature', m.n_ret)),
         public.cycle_duree_s(m.aff, m.ach), public.cycle_nature_phase(m.n_aff, m.n_ach),
         public.cycle_duree_s(m.dep, m.ach), public.cycle_nature_phase(m.n_dep, m.n_ach),
         public.cycle_duree_s(m.ach, m.dch), public.cycle_nature_phase(m.n_ach, m.n_dch),
         public.cycle_duree_s(m.dch, m.fch), public.cycle_nature_phase(m.n_dch, m.n_fch),
         public.cycle_duree_s(m.fch, m.ade), public.cycle_nature_phase(m.n_fch, m.n_ade),
         public.cycle_duree_s(m.ade, m.ddc), public.cycle_nature_phase(m.n_ade, m.n_ddc),
         public.cycle_duree_s(m.ddc, m.fdc), public.cycle_nature_phase(m.n_ddc, m.n_fdc),
         public.cycle_duree_s(m.fdc, m.ret), public.cycle_nature_phase(m.n_fdc, m.n_ret),
         public.cycle_duree_s(m.ach, m.fdc), public.cycle_nature_phase(m.n_ach, m.n_fdc),
         public.cycle_duree_s(m.ach, m.ret), public.cycle_nature_phase(m.n_ach, m.n_ret),
         kv.km, kv.complet
    FROM m
    LEFT JOIN LATERAL (
      SELECT round((sum(s.d) FILTER (WHERE NOT s.trou) / 1000.0)::numeric, 2) AS km, bool_and(NOT s.trou) AS complet
        FROM (SELECT public.gps_distance_m(lag(q.latitude) OVER w, lag(q.longitude) OVER w, q.latitude, q.longitude) AS d,
                     (q.capture_le - lag(q.capture_le) OVER w) > make_interval(mins => public.gps_parametre('gps_trajet_coupure_minutes', 10)) AS trou
                FROM public.positions_gps q
               WHERE q.vehicle_id = m.vehicle_id AND public.gps_position_qualifiee(q.qualite)
                 AND q.capture_le >= m.fdc AND q.capture_le <= m.ret
              WINDOW w AS (ORDER BY q.capture_le, q.id)) s
       WHERE s.d IS NOT NULL AND m.fdc IS NOT NULL AND m.ret IS NOT NULL) kv ON true;
$$;
REVOKE EXECUTE ON FUNCTION public.cycle_mesures(date, date, uuid, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.cycle_mesures(date, date, uuid, boolean) TO service_role;
COMMENT ON FUNCTION public.cycle_mesures(date, date, uuid, boolean) IS
  'D-162, corrige par D-231 (interne) : affectation_s = mise en place (affectation -> AT_LOADING), approche_s = route a vide (livraison precedente ou affectation -> AT_LOADING), attente au chargement AT_LOADING -> LOADING, rotation_s = AT_LOADING -> fin du dechargement, cycle_s = AT_LOADING -> AT_LOADING suivant ; NULL = inconnu.';

-- Detail d'une rotation : une ligne par phase, dans l'ordre du cycle (D-231).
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
    (1, 'mise_en_place', 'Mise en place (affectation a arrivee au chargement)', 'affectation', 'arrivee_chargement'),
    (2, 'route_vide', 'Route a vide', 'debut_route_vide', 'arrivee_chargement'),
    (3, 'arrivee_chargement', 'Arrivee au chargement', 'arrivee_chargement', 'arrivee_chargement'),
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
COMMENT ON FUNCTION public.cycle_phases(uuid) IS
  'D-162, corrige par D-231 : phases d''une rotation (mise en place, route a vide, arrivee au chargement = AT_LOADING, attentes, chargement, transport, pesee, dechargement, retour) ; heures des etapes enregistrees, inconnue sinon.';
COMMENT ON FUNCTION public.cycles_rotations(date, date, uuid) IS
  'D-162, corrige par D-231 : phases par rotation (date prevue dans la periode), durees en secondes et nature ; AT_LOADING = arrivee au chargement ; approche_s = route a vide (livraison precedente ou affectation -> AT_LOADING) ; affectation_s = mise en place ; bornes GPS masquees hors D-151 ; perimetre de site.';

-- 2. Catalogue des codes de temps et d'arrets -------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.codes_temps (
  code text PRIMARY KEY CHECK (code ~ '^[A-Z0-9][A-Z0-9-]{1,15}$'),
  libelle text NOT NULL CHECK (char_length(btrim(libelle)) BETWEEN 2 AND 80),
  classe text NOT NULL CHECK (classe IN ('productif', 'attente_productive', 'non_productif', 'retard_operationnel',
                                         'attente_operationnelle', 'attente_externe', 'indisponible', 'hors_service')),
  imputation text CHECK (imputation IS NULL OR imputation IN ('kogon', 'neemba', 'cbg', 'externe')),
  saisie text NOT NULL CHECK (saisie IN ('calcule', 'chauffeur', 'bureau')),
  ordre integer NOT NULL DEFAULT 100,
  actif boolean NOT NULL DEFAULT true,
  equivalent_gmg text,
  decision text NOT NULL DEFAULT 'D-231',
  cree_le timestamptz NOT NULL DEFAULT now(),
  modifie_par uuid REFERENCES auth.users(id),
  modifie_le timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.codes_temps IS
  'D-231 : catalogue des codes de temps et d''arrets (classe du modele GMG, imputation KOGON / Neemba / CBG / externe ou NULL = a definir, saisie calcule / chauffeur / bureau). Ecriture par definir_code_temps (administrateur), journal codes_temps_journal ; aucune suppression. Codes initiaux = referentiel de travail du benchmark, a valider.';
CREATE TABLE IF NOT EXISTS public.codes_temps_journal (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL REFERENCES public.codes_temps(code),
  action text NOT NULL CHECK (action IN ('creation', 'modification')),
  avant jsonb,
  apres jsonb NOT NULL,
  motif text NOT NULL CHECK (char_length(btrim(motif)) >= 3),
  auteur uuid REFERENCES auth.users(id),
  le timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_codes_temps_journal_code ON public.codes_temps_journal(code, le DESC);

ALTER TABLE public.codes_temps ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.codes_temps_journal ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.codes_temps, public.codes_temps_journal FROM anon, authenticated;
GRANT SELECT ON public.codes_temps, public.codes_temps_journal TO authenticated;
GRANT ALL ON public.codes_temps, public.codes_temps_journal TO service_role;
DROP POLICY IF EXISTS lecture ON public.codes_temps;
CREATE POLICY lecture ON public.codes_temps FOR SELECT TO authenticated USING (auth.uid() IS NOT NULL);
DROP POLICY IF EXISTS lecture ON public.codes_temps_journal;
CREATE POLICY lecture ON public.codes_temps_journal FOR SELECT TO authenticated USING (public.is_admin());

-- Aucune suppression d'un code ; journal immuable.
CREATE OR REPLACE FUNCTION public.codes_temps_garde()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF TG_TABLE_NAME = 'codes_temps_journal' THEN
    RAISE EXCEPTION 'Journal des codes de temps immuable' USING ERRCODE = '42501';
  END IF;
  RAISE EXCEPTION 'Un code de temps ne se supprime pas : le desactiver' USING ERRCODE = '42501';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.codes_temps_garde() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS codes_temps_garde ON public.codes_temps;
CREATE TRIGGER codes_temps_garde BEFORE DELETE ON public.codes_temps FOR EACH ROW EXECUTE FUNCTION public.codes_temps_garde();
DROP TRIGGER IF EXISTS codes_temps_journal_garde ON public.codes_temps_journal;
CREATE TRIGGER codes_temps_journal_garde BEFORE UPDATE OR DELETE ON public.codes_temps_journal
  FOR EACH ROW EXECUTE FUNCTION public.codes_temps_garde();

-- Libelles des classes et des imputations (lecture seule, pour les ecrans).
CREATE OR REPLACE FUNCTION public.classes_temps()
RETURNS TABLE (classe text, ordre integer, libelle text, equivalent_gmg text)
LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT * FROM (VALUES
    ('productif', 1, 'Productif', 'Productive'),
    ('attente_productive', 2, 'Attente dans le cycle', 'Productive (wait at loading unit / dump)'),
    ('non_productif', 3, 'Non productif', 'Non-Productive'),
    ('retard_operationnel', 4, 'Retard operationnel', 'Operating Delay'),
    ('attente_operationnelle', 5, 'Attente operationnelle', 'Operating Standby'),
    ('attente_externe', 6, 'Attente externe', 'External Standby'),
    ('indisponible', 7, 'Indisponible (arret technique)', 'Downtime'),
    ('hors_service', 8, 'Hors service', 'Not in service / unscheduled')) AS c(classe, ordre, libelle, equivalent_gmg);
$$;
REVOKE EXECUTE ON FUNCTION public.classes_temps() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.classes_temps() TO authenticated, service_role;

-- Initialisation : referentiel de travail du benchmark (section 3), libelles a valider ;
-- aucune imputation (a saisir par l'administrateur). Une ligne existante n'est jamais ecrasee.
WITH ins AS (
  INSERT INTO public.codes_temps (code, libelle, classe, imputation, saisie, ordre, equivalent_gmg) VALUES
    ('PR-CHG', 'Chargement', 'productif', NULL, 'calcule', 10, 'Trucks : load'),
    ('PR-TRC', 'Transport charge', 'productif', NULL, 'calcule', 11, 'Trucks : haul loaded'),
    ('PR-DEC', 'Dechargement', 'productif', NULL, 'calcule', 12, 'Trucks : dump'),
    ('PR-RET', 'Route a vide', 'productif', NULL, 'calcule', 13, 'Trucks : travel empty'),
    ('AT-CHG', 'Attente au chargement', 'attente_productive', NULL, 'calcule', 20, 'Wait at loading unit'),
    ('AT-DEC', 'Attente au dechargement', 'attente_productive', NULL, 'calcule', 21, 'Wait at dump'),
    ('AT-PES', 'Attente pesee CBG', 'attente_productive', NULL, 'chauffeur', 22, 'Wait at dump (adapte)'),
    ('NP-CAR', 'Ravitaillement carburant', 'non_productif', NULL, 'chauffeur', 30, 'Fuelling'),
    ('NP-INS', 'Attente d''instruction ou d''affectation', 'non_productif', NULL, 'chauffeur', 31, 'Wait for assignment / instruction'),
    ('NP-PST', 'Piste a degager ou impraticable', 'non_productif', NULL, 'chauffeur', 32, 'Stopped for road cleanup'),
    ('NP-BEN', 'Nettoyage de benne', 'non_productif', NULL, 'chauffeur', 33, 'Box cleaning'),
    ('NP-MET', 'Pluie ou visibilite, chauffeur a bord', 'non_productif', NULL, 'chauffeur', 34, 'Weather, operator on unit'),
    ('RO-REL', 'Releve de poste', 'retard_operationnel', NULL, 'chauffeur', 40, 'Shift change'),
    ('RO-PAU', 'Pause repas', 'retard_operationnel', NULL, 'chauffeur', 41, 'Lunch / coffee breaks'),
    ('RO-PRI', 'Priere', 'retard_operationnel', NULL, 'chauffeur', 42, 'Prayer'),
    ('RO-CTL', 'Controle avant depart', 'retard_operationnel', NULL, 'chauffeur', 43, 'Equipment checks'),
    ('RO-SEC', 'Causerie ou reunion securite', 'retard_operationnel', NULL, 'chauffeur', 44, 'Safety meeting'),
    ('RO-CHF', 'Pas de chauffeur', 'retard_operationnel', NULL, 'bureau', 45, 'No operator'),
    ('AO-CHA', 'Chargeuse indisponible', 'attente_operationnelle', NULL, 'chauffeur', 50, 'Loading unit out of digging'),
    ('AO-NRQ', 'Camion non requis', 'attente_operationnelle', NULL, 'bureau', 51, 'Not required'),
    ('AO-ZON', 'Zone de chargement inaccessible', 'attente_operationnelle', NULL, 'chauffeur', 52, 'Work area unavailable'),
    ('AE-EXT', 'Arret impose par CBG ou par l''exterieur', 'attente_externe', NULL, 'bureau', 60, 'Work suspension by owner / external'),
    ('IN-PAN', 'Panne', 'indisponible', NULL, 'chauffeur', 70, 'Downtime'),
    ('IN-MPL', 'Maintenance planifiee', 'indisponible', NULL, 'bureau', 71, 'Downtime'),
    ('IN-PNE', 'Pneumatique', 'indisponible', NULL, 'bureau', 72, 'Downtime'),
    ('IN-ACC', 'Accident', 'indisponible', NULL, 'bureau', 73, 'Downtime'),
    ('IN-PIE', 'Attente de piece', 'indisponible', NULL, 'bureau', 74, 'Downtime')
  ON CONFLICT (code) DO NOTHING
  RETURNING *
)
INSERT INTO public.codes_temps_journal (code, action, avant, apres, motif, auteur)
SELECT ins.code, 'creation', NULL,
       jsonb_build_object('libelle', ins.libelle, 'classe', ins.classe, 'imputation', ins.imputation, 'saisie', ins.saisie, 'actif', ins.actif),
       'Initialisation D-231 : referentiel de travail du benchmark terrain (libelles a valider, imputation a definir)', NULL
  FROM ins;

-- Ecriture par l'administrateur : creation ou modification, journalisee avec motif.
-- Un code calcule (phases du cycle) garde sa saisie ; un nouveau code n'est jamais calcule.
CREATE OR REPLACE FUNCTION public.definir_code_temps(
  p_code text, p_libelle text, p_classe text, p_imputation text, p_saisie text,
  p_actif boolean DEFAULT true, p_ordre integer DEFAULT NULL, p_motif text DEFAULT NULL)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_code text := upper(btrim(coalesce(p_code, '')));
  v_imp text := nullif(lower(btrim(coalesce(p_imputation, ''))), '');
  v_saisie text := lower(btrim(coalesce(p_saisie, '')));
  v_motif text := btrim(coalesce(p_motif, ''));
  c public.codes_temps; v_apres jsonb;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Catalogue des codes de temps reserve a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF v_code !~ '^[A-Z0-9][A-Z0-9-]{1,15}$' THEN
    RAISE EXCEPTION 'Code invalide (2 a 16 caracteres : lettres majuscules, chiffres, tiret)' USING ERRCODE = '22023';
  END IF;
  IF char_length(btrim(coalesce(p_libelle, ''))) NOT BETWEEN 2 AND 80 THEN
    RAISE EXCEPTION 'Libelle requis (2 a 80 caracteres)' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.classes_temps() x WHERE x.classe = p_classe) THEN
    RAISE EXCEPTION 'Classe inconnue : %', p_classe USING ERRCODE = '22023';
  END IF;
  IF v_imp IS NOT NULL AND v_imp NOT IN ('kogon', 'neemba', 'cbg', 'externe') THEN
    RAISE EXCEPTION 'Imputation inconnue : % (kogon, neemba, cbg, externe ou vide = a definir)', p_imputation USING ERRCODE = '22023';
  END IF;
  IF v_saisie NOT IN ('calcule', 'chauffeur', 'bureau') THEN
    RAISE EXCEPTION 'Saisie inconnue : % (chauffeur, bureau)', p_saisie USING ERRCODE = '22023';
  END IF;
  IF char_length(v_motif) < 3 THEN
    RAISE EXCEPTION 'Motif requis (3 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.codes_temps.' || v_code, 0));
  SELECT * INTO c FROM public.codes_temps WHERE code = v_code FOR UPDATE;
  IF (c.code IS NULL AND v_saisie = 'calcule') OR (c.code IS NOT NULL AND (c.saisie = 'calcule') <> (v_saisie = 'calcule')) THEN
    RAISE EXCEPTION 'Saisie « calcule » reservee aux codes des phases du cycle (inchangeable)' USING ERRCODE = '22023';
  END IF;
  v_apres := jsonb_build_object('libelle', btrim(p_libelle), 'classe', p_classe, 'imputation', v_imp, 'saisie', v_saisie,
                                'actif', coalesce(p_actif, true), 'ordre', coalesce(p_ordre, c.ordre, 100));
  IF c.code IS NULL THEN
    INSERT INTO public.codes_temps (code, libelle, classe, imputation, saisie, ordre, actif, modifie_par)
    VALUES (v_code, btrim(p_libelle), p_classe, v_imp, v_saisie, coalesce(p_ordre, 100), coalesce(p_actif, true), auth.uid());
    INSERT INTO public.codes_temps_journal (code, action, avant, apres, motif, auteur)
    VALUES (v_code, 'creation', NULL, v_apres, v_motif, auth.uid());
  ELSE
    IF jsonb_build_object('libelle', c.libelle, 'classe', c.classe, 'imputation', c.imputation, 'saisie', c.saisie,
                          'actif', c.actif, 'ordre', c.ordre) = v_apres THEN
      RAISE EXCEPTION 'Aucune modification' USING ERRCODE = '22023';
    END IF;
    UPDATE public.codes_temps
       SET libelle = btrim(p_libelle), classe = p_classe, imputation = v_imp, saisie = v_saisie,
           actif = coalesce(p_actif, true), ordre = coalesce(p_ordre, c.ordre), modifie_par = auth.uid(), modifie_le = now()
     WHERE code = v_code;
    INSERT INTO public.codes_temps_journal (code, action, avant, apres, motif, auteur)
    VALUES (v_code, 'modification',
            jsonb_build_object('libelle', c.libelle, 'classe', c.classe, 'imputation', c.imputation, 'saisie', c.saisie,
                               'actif', c.actif, 'ordre', c.ordre),
            v_apres, v_motif, auth.uid());
  END IF;
  RETURN v_code;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_code_temps(text, text, text, text, text, boolean, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_code_temps(text, text, text, text, text, boolean, integer, text) TO authenticated, service_role;
COMMENT ON FUNCTION public.definir_code_temps(text, text, text, text, text, boolean, integer, text) IS
  'D-231 : creation ou modification d''un code de temps par l''administrateur, motif obligatoire, journalisee (codes_temps_journal).';

-- 3. Arrets declares ---------------------------------------------------------------------------------------
INSERT INTO public.evenements_types (type, libelle, sources, module, gravite_defaut, qualification_requise, declarable_terrain, decision) VALUES
  ('arret_debut', 'Debut d''arret declare', ARRAY['chauffeur'], 'trips', 'information', true, true, 'D-231'),
  ('arret_fin', 'Fin d''arret declaree', ARRAY['chauffeur'], 'trips', 'information', false, true, 'D-231')
ON CONFLICT (type) DO UPDATE SET libelle = EXCLUDED.libelle, sources = EXCLUDED.sources, module = EXCLUDED.module,
  gravite_defaut = EXCLUDED.gravite_defaut, qualification_requise = EXCLUDED.qualification_requise,
  declarable_terrain = EXCLUDED.declarable_terrain, decision = EXCLUDED.decision;

-- Arret ouvert d'un camion : dernier debut non rejete sans fin non rejetee.
CREATE OR REPLACE FUNCTION public.arret_ouvert_camion(p_camion uuid)
RETURNS public.evenements_operationnels
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT e.* FROM public.evenements_operationnels e
   WHERE p_camion IS NOT NULL AND e.type = 'arret_debut' AND e.vehicle_id = p_camion AND e.statut NOT IN ('rejete', 'doublon')
     AND NOT EXISTS (SELECT 1 FROM public.evenements_operationnels f
                      WHERE f.type = 'arret_fin' AND f.statut NOT IN ('rejete', 'doublon') AND f.donnees ->> 'arret_id' = e.id::text)
   ORDER BY e.capture_le DESC, e.recu_le DESC LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION public.arret_ouvert_camion(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.arret_ouvert_camion(uuid) TO service_role;

-- Coeur commun (interne) : controles de valeur, arret ouvert unique, insertion et journal.
-- p_emetteur_type = 'appareil' (camion, chauffeur, service derives du jeton) ou 'compte'.
CREATE OR REPLACE FUNCTION public.arret_enregistrer(
  p_emetteur text, p_emetteur_type text, p_client_id uuid, p_capture_le timestamptz, p_phase text, p_code text,
  p_description text, p_latitude double precision, p_longitude double precision, p_precision_m numeric,
  p_position_capture_le timestamptz, p_camion uuid, p_driver uuid, p_service uuid, p_appareil uuid, p_site uuid,
  p_trip_envoye uuid, p_driver_envoye uuid, p_auteur uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_phase text := lower(btrim(coalesce(p_phase, '')));
  v_code text := nullif(upper(btrim(coalesce(p_code, ''))), '');
  v_desc text := nullif(btrim(coalesce(p_description, '')), '');
  c public.codes_temps; o public.evenements_operationnels; v_trip uuid; v_site uuid := p_site;
  v_type text; v_donnees jsonb; v_incoherences text[] := '{}'; v_id uuid;
BEGIN
  IF v_phase NOT IN ('debut', 'fin') THEN
    RAISE EXCEPTION 'parametre_manquant : phase debut ou fin requise' USING ERRCODE = '22023';
  END IF;
  IF p_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture requise' USING ERRCODE = '22023';
  END IF;
  IF p_capture_le > now() + make_interval(secs => public.gps_parametre('gps_tolerance_futur_secondes', 120)) THEN
    RAISE EXCEPTION 'corps_invalide : heure de capture dans le futur' USING ERRCODE = '22023';
  END IF;
  IF v_desc IS NOT NULL AND char_length(v_desc) > 2000 THEN
    RAISE EXCEPTION 'corps_invalide : observation de 2000 caracteres au plus' USING ERRCODE = '22023';
  END IF;
  IF (p_latitude IS NULL) <> (p_longitude IS NULL) OR abs(p_latitude) > 90 OR abs(p_longitude) > 180 THEN
    RAISE EXCEPTION 'coordonnees_invalides : latitude et longitude ensemble, finies, dans leurs bornes' USING ERRCODE = '22023';
  END IF;
  IF p_latitude IS NOT NULL AND p_position_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture de la position requise avec la position' USING ERRCODE = '22023';
  END IF;
  IF NOT public.terrain_nombre_fini(p_precision_m) OR (p_precision_m IS NOT NULL AND p_precision_m < 0) THEN
    RAISE EXCEPTION 'corps_invalide : precision finie et positive requise' USING ERRCODE = '22023';
  END IF;

  -- Un arret a la fois par camion : lecture de l'arret ouvert sans concurrence.
  PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.arret.' || p_camion::text, 0));
  o := public.arret_ouvert_camion(p_camion);
  v_trip := public.terrain_voyage_engage(p_camion, p_driver);
  IF p_trip_envoye IS NOT NULL AND p_trip_envoye IS DISTINCT FROM v_trip THEN
    v_incoherences := array_append(v_incoherences, 'voyage_envoye_different');
  END IF;
  IF p_driver_envoye IS NOT NULL AND p_driver_envoye IS DISTINCT FROM p_driver THEN
    v_incoherences := array_append(v_incoherences, 'chauffeur_different_du_service');
  END IF;
  IF v_trip IS NOT NULL THEN
    SELECT coalesce(tr.departure_site_id, v_site) INTO v_site FROM public.trips tr WHERE tr.id = v_trip;
  END IF;

  IF v_phase = 'debut' THEN
    IF v_code IS NULL THEN
      RAISE EXCEPTION 'parametre_manquant : code d''arret requis' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO c FROM public.codes_temps WHERE code = v_code AND actif
       AND (saisie = 'chauffeur' OR (p_emetteur_type = 'compte' AND saisie = 'bureau'));
    IF NOT FOUND THEN
      RAISE EXCEPTION 'code_inconnu : code d''arret inconnu, inactif ou non declarable (%)', p_code USING ERRCODE = '22023';
    END IF;
    IF o.id IS NOT NULL THEN
      RAISE EXCEPTION 'arret_deja_ouvert : arret % en cours depuis % ; declarer d''abord sa fin', o.donnees ->> 'code', o.capture_le
        USING ERRCODE = '22023';
    END IF;
    v_type := 'arret_debut';
    v_donnees := jsonb_build_object('code', c.code, 'libelle', c.libelle, 'classe', c.classe, 'imputation', c.imputation,
                                    'emetteur_type', p_emetteur_type);
  ELSE
    IF o.id IS NULL THEN
      RAISE EXCEPTION 'aucun_arret_ouvert : aucun arret en cours pour ce camion' USING ERRCODE = 'P0001';
    END IF;
    IF v_code IS NOT NULL AND v_code IS DISTINCT FROM o.donnees ->> 'code' THEN
      RAISE EXCEPTION 'code_different : l''arret en cours porte le code %', o.donnees ->> 'code' USING ERRCODE = '22023';
    END IF;
    IF p_capture_le < o.capture_le THEN
      RAISE EXCEPTION 'ordre_arret : fin anterieure au debut de l''arret (%)', o.capture_le USING ERRCODE = '22023';
    END IF;
    v_type := 'arret_fin';
    v_donnees := jsonb_build_object('arret_id', o.id, 'code', o.donnees ->> 'code', 'emetteur_type', p_emetteur_type,
                                    'duree_s', floor(extract(epoch FROM p_capture_le - o.capture_le))::bigint);
    v_trip := coalesce(o.trip_id, v_trip);
    v_site := coalesce(o.site_id, v_site);
  END IF;
  IF p_trip_envoye IS NOT NULL AND p_trip_envoye IS DISTINCT FROM v_trip THEN
    v_donnees := v_donnees || jsonb_build_object('voyage_declare', p_trip_envoye);
  END IF;
  IF p_driver_envoye IS NOT NULL AND p_driver_envoye IS DISTINCT FROM p_driver THEN
    v_donnees := v_donnees || jsonb_build_object('chauffeur_declare', p_driver_envoye);
  END IF;
  IF cardinality(v_incoherences) > 0 THEN
    v_donnees := v_donnees || jsonb_build_object('incoherences', to_jsonb(v_incoherences));
  END IF;

  INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, trip_id, service_id, appareil_id,
    site_id, description, donnees, latitude, longitude, precision_m, position_capture_le, capture_le, auteur, emetteur, client_id, statut)
  VALUES (v_type, 'chauffeur', 'information', 'trips', p_camion, p_driver, v_trip, p_service, p_appareil,
    v_site, v_desc, v_donnees, p_latitude, p_longitude, p_precision_m,
    CASE WHEN p_latitude IS NOT NULL THEN p_position_capture_le END, p_capture_le, p_auteur, p_emetteur, p_client_id::text,
    CASE WHEN v_type = 'arret_debut' THEN 'a_qualifier' ELSE 'non_requise' END)
  ON CONFLICT (emetteur, client_id) WHERE client_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    SELECT e.id INTO v_id FROM public.evenements_operationnels e WHERE e.emetteur = p_emetteur AND e.client_id = p_client_id::text;
    RETURN v_id;
  END IF;
  PERFORM public.evenement_journaliser(v_id, 'creation', NULL,
    jsonb_build_object('type', v_type, 'code', v_donnees ->> 'code', 'source', 'chauffeur', 'emetteur_type', p_emetteur_type,
                       'appareil_id', p_appareil, 'vehicle_id', p_camion, 'trip_id', v_trip, 'capture_le', p_capture_le), NULL);
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.arret_enregistrer(text, text, uuid, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid, uuid, uuid, uuid, uuid, uuid, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.arret_enregistrer(text, text, uuid, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid, uuid, uuid, uuid, uuid, uuid, uuid)
  TO service_role;

-- Tablette : jeton exige, camion de l'association et chauffeur du service ouvert a l'heure de
-- capture (refus sans service), voyage engage derive par le serveur.
CREATE OR REPLACE FUNCTION public.appareil_declarer_arret(
  p_client_id uuid, p_capture_le timestamptz, p_phase text, p_code text DEFAULT NULL,
  p_description text DEFAULT NULL,
  p_latitude double precision DEFAULT NULL, p_longitude double precision DEFAULT NULL, p_precision_m numeric DEFAULT NULL,
  p_position_capture_le timestamptz DEFAULT NULL, p_trip_id uuid DEFAULT NULL, p_driver_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_id uuid; v_type text; v_camion uuid; s public.services_appareil;
BEGIN
  v_type := CASE lower(btrim(coalesce(p_phase, ''))) WHEN 'debut' THEN 'arret_debut' WHEN 'fin' THEN 'arret_fin' END;
  IF v_type IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : phase debut ou fin requise' USING ERRCODE = '22023';
  END IF;
  v_id := public.terrain_saisie_existante(p_client_id, v_type);
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;
  IF p_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture requise' USING ERRCODE = '22023';
  END IF;
  v_camion := public.gps_camion_a(d.id, p_capture_le);
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion a l''heure de capture' USING ERRCODE = 'P0001';
  END IF;
  s := public.gps_service_appareil_a(d.id, p_capture_le);
  IF s.id IS NULL THEN
    RAISE EXCEPTION 'service_non_ouvert : aucun service chauffeur ouvert sur la tablette a l''heure de capture' USING ERRCODE = 'P0001';
  END IF;
  v_id := public.arret_enregistrer('appareil:' || d.id::text, 'appareil', p_client_id, p_capture_le, p_phase, p_code, p_description,
    p_latitude, p_longitude, p_precision_m, p_position_capture_le, v_camion, s.driver_id, s.id, d.id, d.site_id,
    p_trip_id, p_driver_id, NULL);
  UPDATE public.iot_devices SET derniere_communication = now() WHERE id = d.id;
  RETURN v_id;
END;
$$;
-- Aucun appel RPC direct : seulement par appareil_synchroniser (liste blanche, emetteur appareil).
REVOKE EXECUTE ON FUNCTION public.appareil_declarer_arret(uuid, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.appareil_declarer_arret(uuid, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)
  TO service_role;
COMMENT ON FUNCTION public.appareil_declarer_arret(uuid, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid) IS
  'D-231 : debut ou fin d''arret declare par la tablette (jeton X-SIGTB-Jeton, porte appareil_synchroniser) ; evenement a qualifier (D-159), aucune immobilisation creee.';

-- Compte connecte (telephone, PWA) : camion du perimetre du compte, chauffeur lie au compte.
CREATE OR REPLACE FUNCTION public.declarer_arret_compte(
  p_client_id uuid, p_vehicle_id uuid, p_capture_le timestamptz, p_phase text, p_code text DEFAULT NULL,
  p_description text DEFAULT NULL,
  p_latitude double precision DEFAULT NULL, p_longitude double precision DEFAULT NULL, p_precision_m numeric DEFAULT NULL,
  p_position_capture_le timestamptz DEFAULT NULL, p_trip_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid(); v_emetteur text; v_id uuid; v_type text; v_site uuid; v_driver uuid;
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = v_uid AND pr.status = 'active') THEN
    RAISE EXCEPTION 'Compte actif requis' USING ERRCODE = '42501';
  END IF;
  IF NOT (public.is_admin() OR public.has_module_view('trips')) THEN
    RAISE EXCEPTION 'Droit de lecture de l''exploitation requis pour declarer un arret' USING ERRCODE = '42501';
  END IF;
  IF p_client_id IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : client_id requis' USING ERRCODE = '22023';
  END IF;
  v_type := CASE lower(btrim(coalesce(p_phase, ''))) WHEN 'debut' THEN 'arret_debut' WHEN 'fin' THEN 'arret_fin' END;
  IF v_type IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : phase debut ou fin requise' USING ERRCODE = '22023';
  END IF;
  v_emetteur := 'compte:' || v_uid::text;
  SELECT e.id INTO v_id FROM public.evenements_operationnels e WHERE e.emetteur = v_emetteur AND e.client_id = p_client_id::text;
  IF v_id IS NOT NULL THEN
    IF (SELECT e.type FROM public.evenements_operationnels e WHERE e.id = v_id) IS DISTINCT FROM v_type THEN
      RAISE EXCEPTION 'client_id_conflit : client_id deja employe pour une autre saisie' USING ERRCODE = '23505';
    END IF;
    RETURN v_id;
  END IF;
  IF p_vehicle_id IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : camion requis' USING ERRCODE = '22023';
  END IF;
  SELECT v.site_id INTO v_site FROM public.vehicles v WHERE v.id = p_vehicle_id;
  IF NOT FOUND OR NOT public.site_permis(v_site) OR NOT public.vehicule_permis(p_vehicle_id) THEN
    RAISE EXCEPTION 'Camion introuvable dans votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  SELECT dr.id INTO v_driver FROM public.drivers dr WHERE dr.profile_id = v_uid ORDER BY dr.id LIMIT 1;
  RETURN public.arret_enregistrer(v_emetteur, 'compte', p_client_id, p_capture_le, p_phase, p_code, p_description,
    p_latitude, p_longitude, p_precision_m, p_position_capture_le, p_vehicle_id, v_driver, NULL, NULL, v_site,
    p_trip_id, NULL, v_uid);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.declarer_arret_compte(uuid, uuid, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.declarer_arret_compte(uuid, uuid, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid)
  TO authenticated, service_role;
COMMENT ON FUNCTION public.declarer_arret_compte(uuid, uuid, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid) IS
  'D-231 : debut ou fin d''arret declare par un compte (porte synchroniser_saisies_mobile) ; evenement a qualifier (D-159).';

INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision, emetteurs) VALUES
  ('appareil_declarer_arret', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Debut ou fin d''arret declare par le chauffeur (tablette), code du catalogue codes_temps : evenement a qualifier', 'D-231', ARRAY['appareil']),
  ('declarer_arret_compte', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Debut ou fin d''arret declare par un compte, code du catalogue codes_temps : evenement a qualifier', 'D-231', ARRAY['compte'])
ON CONFLICT (fonction) DO UPDATE SET famille = EXCLUDED.famille, regle_conflit = EXCLUDED.regle_conflit,
  codes_conflit = EXCLUDED.codes_conflit, description = EXCLUDED.description, decision = EXCLUDED.decision, emetteurs = EXCLUDED.emetteurs;

-- Codes visibles du chauffeur et arret en cours du camion (lecture par jeton).
CREATE OR REPLACE FUNCTION public.appareil_codes_arret()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_camion uuid := public.gps_camion_a(d.id, now());
  o public.evenements_operationnels;
BEGIN
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion' USING ERRCODE = 'P0001';
  END IF;
  o := public.arret_ouvert_camion(v_camion);
  RETURN jsonb_build_object(
    'serveur_le', now(),
    'codes', coalesce((SELECT jsonb_agg(jsonb_build_object('code', c.code, 'libelle', c.libelle, 'classe', c.classe) ORDER BY c.ordre, c.code)
                         FROM public.codes_temps c WHERE c.actif AND c.saisie = 'chauffeur'), '[]'::jsonb),
    'arret_ouvert', CASE WHEN o.id IS NOT NULL THEN jsonb_build_object('evenement_id', o.id, 'code', o.donnees ->> 'code',
                         'libelle', o.donnees ->> 'libelle', 'debut_le', o.capture_le, 'client_id', o.client_id) END);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_codes_arret() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.appareil_codes_arret() TO anon, authenticated, service_role;
COMMENT ON FUNCTION public.appareil_codes_arret() IS
  'D-231 : codes d''arret visibles du chauffeur (codes_temps actifs, saisie chauffeur) et arret en cours du camion associe ; jeton X-SIGTB-Jeton exige.';

-- Lecture du bureau : arrets (debut et fin apparies), perimetre des evenements (RLS de
-- evenements_operationnels, security_invoker), sans position.
CREATE OR REPLACE VIEW public.v_arrets_terrain WITH (security_invoker = true, security_barrier = true) AS
SELECT e.id, e.donnees ->> 'code' AS code, coalesce(c.libelle, e.donnees ->> 'libelle') AS libelle,
       coalesce(c.classe, e.donnees ->> 'classe') AS classe, c.imputation,
       e.vehicle_id, v.registration::text AS immatriculation, e.driver_id, dr.name::text AS chauffeur_nom,
       e.trip_id, tr.reference AS trip_reference, e.site_id,
       e.capture_le AS debut_le, f.capture_le AS fin_le,
       CASE WHEN f.id IS NULL THEN 'ouvert' ELSE 'ferme' END AS etat,
       CASE WHEN f.id IS NOT NULL THEN floor(extract(epoch FROM f.capture_le - e.capture_le))::bigint END AS duree_s,
       e.statut, e.motif_rejet, e.description, f.description AS description_fin,
       e.donnees ->> 'emetteur_type' AS emetteur_type, e.donnees -> 'incoherences' AS incoherences,
       e.recu_le, f.id AS fin_id, f.recu_le AS fin_recu_le
  FROM public.evenements_operationnels e
  LEFT JOIN LATERAL (SELECT x.* FROM public.evenements_operationnels x
                      WHERE x.type = 'arret_fin' AND x.statut NOT IN ('rejete', 'doublon') AND x.donnees ->> 'arret_id' = e.id::text
                      ORDER BY x.capture_le LIMIT 1) f ON true
  LEFT JOIN public.codes_temps c ON c.code = e.donnees ->> 'code'
  LEFT JOIN public.vehicles v ON v.id = e.vehicle_id
  LEFT JOIN public.drivers dr ON dr.id = e.driver_id
  LEFT JOIN public.trips tr ON tr.id = e.trip_id
 WHERE e.type = 'arret_debut';
REVOKE ALL ON public.v_arrets_terrain FROM anon;
GRANT SELECT ON public.v_arrets_terrain TO authenticated;
COMMENT ON VIEW public.v_arrets_terrain IS
  'D-231 : arrets declares (debut et fin apparies), ouverts ou fermes, statut de qualification ; perimetre des evenements (RLS) ; qualification par qualifier_evenement / rejeter_evenement.';

-- Centre de controle : reprise de 20261230090000 (derniere definition) ; un arret declare
-- n'ouvre pas de dossier (sa file est v_arrets_terrain), le reste est inchange.
CREATE OR REPLACE FUNCTION public.dossier_ouvrir_evenement(e public.evenements_operationnels)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE r public.regles_controle; v_priorite text; v_libelle text;
BEGIN
  IF e.id IS NULL OR e.statut IN ('rejete', 'doublon') OR EXISTS (SELECT 1 FROM public.dossiers_controle d WHERE d.evenement_id = e.id) THEN
    RETURN NULL;
  END IF;
  -- D-213 : etapes de rotation confirmees ou rejetees depuis leur propre file.
  -- D-215 : accuse de lecture d'une consigne, sans suite a donner.
  -- D-231 : arrets declares, qualifies depuis leur propre file.
  IF e.type IN ('etape_voyage', 'consigne_lue', 'arret_debut', 'arret_fin') THEN
    RETURN NULL;
  END IF;
  r := public.regle_controle_pour('evenement', e.type, e.source, e.site_id, e.gravite);
  -- Evenement d'information sans qualification : dossier seulement si la regle le demande.
  IF e.statut = 'non_requise' AND NOT coalesce(r.ouvrir_dossier, false) THEN RETURN NULL; END IF;
  -- Jamais une gravite declaree abaissee par la regle : la plus severe des deux.
  v_priorite := CASE WHEN r.id IS NULL OR public.centre_rang_priorite(e.gravite) < public.centre_rang_priorite(r.priorite) THEN e.gravite ELSE r.priorite END;
  SELECT t.libelle INTO v_libelle FROM public.evenements_types t WHERE t.type = e.type;
  RETURN public.dossier_inserer('evenement', e.id, NULL, e.type, e.source, e.module, r, v_priorite,
    coalesce(v_libelle, e.type) || coalesce(' · ' || (SELECT v.registration FROM public.vehicles v WHERE v.id = e.vehicle_id), ''),
    e.site_id, e.vehicle_id, e.driver_id, e.trip_id, e.capture_le,
    CASE WHEN e.statut = 'a_qualifier' THEN 'a_qualifier' ELSE 'ouvert' END);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.dossier_ouvrir_evenement(public.evenements_operationnels) FROM PUBLIC, anon, authenticated;

-- 4. Rapport de poste par categorie de temps -----------------------------------------------------------
-- Temps de chaque camion du poste (equipe, rotations du site, arrets du site) ventile par code,
-- classe et imputation. Sources : arrets declares (non rejetes, fermes ; prioritaires) et phases
-- du cycle bornees par les etapes enregistrees (trip_events, D-231). Aucune estimation : un arret
-- ouvert n'a pas de duree (compte a part) ; le temps sans source est « non renseigne ». Le temps
-- posterieur a l'heure de calcul n'est pas compte.
CREATE OR REPLACE FUNCTION public.rapport_temps_poste(p_poste uuid)
RETURNS TABLE (
  poste_id uuid, date_poste date, site_id uuid, poste_debut timestamptz, poste_fin timestamptz, compte_jusqu_a timestamptz,
  vehicle_id uuid, immatriculation text, code text, code_libelle text, classe text, classe_libelle text,
  imputation text, heures numeric, part_pct numeric, nature text, source text,
  heures_poste numeric, couverture_pct numeric, arrets_ouverts integer, arrets_a_qualifier integer,
  fiabilite text, periode text, calcule_le timestamptz)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
#variable_conflict use_column
DECLARE
  po public.postes; ws public.work_shifts; v_debut timestamptz; v_fin timestamptz; v_jusqu timestamptz;
BEGIN
  IF NOT (public.is_admin() OR public.has_module_view('trips')) THEN
    RAISE EXCEPTION 'Droit de lecture des voyages requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO po FROM public.postes WHERE id = p_poste;
  IF NOT FOUND OR NOT public.site_permis(po.site_id) THEN
    RAISE EXCEPTION 'Poste introuvable' USING ERRCODE = 'P0002';
  END IF;
  SELECT * INTO ws FROM public.work_shifts WHERE id = po.shift_id;
  v_debut := (po.date_poste + ws.start_time) AT TIME ZONE 'UTC';
  v_fin := v_debut + CASE WHEN ws.end_time > ws.start_time THEN ws.end_time - ws.start_time
                          ELSE ws.end_time - ws.start_time + interval '24 hours' END;
  v_jusqu := least(v_fin, now());
  IF v_jusqu <= v_debut THEN
    RETURN;
  END IF;
  RETURN QUERY
  WITH fen AS (SELECT tstzrange(v_debut, v_jusqu) AS r),
  b AS (
    SELECT x.* FROM public.cycle_bornes(po.date_poste - 1, po.date_poste + 1) x
     WHERE x.vehicle_id IS NOT NULL AND (x.site_id = po.site_id OR x.destination_id = po.site_id)
  ),
  -- Phases du cycle bornees par des etapes enregistrees seulement (ni GPS ni declaration).
  phases AS (
    SELECT b.vehicle_id, ph.code, tstzrange(ph.a, ph.z) AS r
      FROM b CROSS JOIN LATERAL (VALUES
        ('PR-RET', b.depart_le, b.depart_nature, b.arrivee_chargement_le, b.arrivee_chargement_nature),
        ('AT-CHG', b.arrivee_chargement_le, b.arrivee_chargement_nature, b.debut_chargement_le, b.debut_chargement_nature),
        ('PR-CHG', b.debut_chargement_le, b.debut_chargement_nature, b.fin_chargement_le, b.fin_chargement_nature),
        ('PR-TRC', b.fin_chargement_le, b.fin_chargement_nature, b.arrivee_destination_le, b.arrivee_destination_nature),
        ('AT-DEC', b.arrivee_destination_le, b.arrivee_destination_nature, b.debut_dechargement_le, b.debut_dechargement_nature),
        ('PR-DEC', b.debut_dechargement_le, b.debut_dechargement_nature, b.fin_dechargement_le, b.fin_dechargement_nature)
      ) AS ph(code, a, na, z, nz)
     WHERE ph.a IS NOT NULL AND ph.z IS NOT NULL AND ph.z > ph.a
       AND ph.na IN ('declaree', 'validee', 'detectee') AND ph.nz IN ('declaree', 'validee', 'detectee')
  ),
  arrets AS (
    SELECT e.id, e.vehicle_id, e.donnees ->> 'code' AS code, e.statut, e.capture_le AS a, f.capture_le AS z
      FROM public.evenements_operationnels e
      LEFT JOIN LATERAL (SELECT x.capture_le FROM public.evenements_operationnels x
                          WHERE x.type = 'arret_fin' AND x.statut NOT IN ('rejete', 'doublon') AND x.donnees ->> 'arret_id' = e.id::text
                          ORDER BY x.capture_le LIMIT 1) f ON true
     WHERE e.type = 'arret_debut' AND e.statut NOT IN ('rejete', 'doublon') AND e.vehicle_id IS NOT NULL
       AND e.capture_le < v_jusqu AND (f.capture_le IS NULL OR f.capture_le > v_debut)
       AND (e.site_id = po.site_id OR e.vehicle_id IN (SELECT pe.vehicle_id FROM public.postes_equipe pe WHERE pe.poste_id = po.id)
            OR e.vehicle_id IN (SELECT b.vehicle_id FROM b))
  ),
  camions AS (
    SELECT DISTINCT c.vehicle_id FROM (
      SELECT pe.vehicle_id FROM public.postes_equipe pe WHERE pe.poste_id = po.id AND pe.vehicle_id IS NOT NULL
      UNION SELECT ph.vehicle_id FROM phases ph, fen WHERE ph.r && fen.r
      UNION SELECT a.vehicle_id FROM arrets a) c
     WHERE public.vehicule_permis(c.vehicle_id)
  ),
  -- Intervalles candidats : arrets fermes (priorite 1) puis phases (priorite 2), bornes au poste.
  inter AS (
    SELECT a.vehicle_id, a.code, 1 AS prio, a.a AS debut, a.id::text AS cle, tstzrange(a.a, a.z) * fen.r AS r,
           CASE WHEN a.statut = 'qualifie' THEN 'arret_declare_qualifie' ELSE 'arret_declare' END AS nature
      FROM arrets a, fen WHERE a.z IS NOT NULL AND a.z > a.a
    UNION ALL
    SELECT ph.vehicle_id, ph.code, 2, lower(ph.r), ph.code || lower(ph.r)::text, ph.r * fen.r, 'etapes_enregistrees'
      FROM phases ph, fen
  ),
  -- Temps effectif : l'intervalle moins ceux qui le precedent (priorite, puis debut, puis cle).
  eff AS (
    SELECT i.vehicle_id, i.code, i.nature,
           CASE WHEN pr.m IS NULL THEN tstzmultirange(i.r) ELSE tstzmultirange(i.r) - pr.m END AS m
      FROM inter i
      LEFT JOIN LATERAL (SELECT range_agg(j.r) AS m FROM inter j
                          WHERE j.vehicle_id = i.vehicle_id AND NOT isempty(j.r)
                            AND (j.prio, j.debut, j.cle) < (i.prio, i.debut, i.cle)) pr ON true
     WHERE NOT isempty(i.r) AND i.vehicle_id IN (SELECT camions.vehicle_id FROM camions)
  ),
  par_code AS (
    SELECT e.vehicle_id, e.code, e.nature, sum(public.heures_intervalles(e.m)) AS h
      FROM eff e GROUP BY e.vehicle_id, e.code, e.nature
  ),
  par_camion AS (
    SELECT c.vehicle_id, coalesce(sum(pc.h), 0) AS couvert,
           (SELECT count(*)::int FROM arrets a WHERE a.vehicle_id = c.vehicle_id AND a.z IS NULL) AS ouverts,
           (SELECT count(*)::int FROM arrets a WHERE a.vehicle_id = c.vehicle_id AND a.statut = 'a_qualifier') AS a_qualifier
      FROM camions c LEFT JOIN par_code pc ON pc.vehicle_id = c.vehicle_id
     GROUP BY c.vehicle_id
  ),
  lignes AS (
    SELECT pc.vehicle_id, pc.code, pc.nature, pc.h FROM par_code pc WHERE pc.h > 0
    UNION ALL
    SELECT k.vehicle_id, NULL, 'non_renseigne', public.heures_intervalles(tstzmultirange(fen.r)) - k.couvert
      FROM par_camion k, fen
     WHERE public.heures_intervalles(tstzmultirange(fen.r)) - k.couvert > 0.0001
  ),
  hp AS (SELECT public.heures_intervalles(tstzmultirange(fen.r)) AS h FROM fen)
  SELECT po.id, po.date_poste, po.site_id, v_debut, v_fin, v_jusqu,
         l.vehicle_id, v.registration::text, l.code, ct.libelle,
         CASE WHEN l.code IS NULL THEN 'non_renseigne' ELSE coalesce(ct.classe, 'non_classe') END,
         CASE WHEN l.code IS NULL THEN 'Non renseigne (aucune source)' ELSE coalesce(cl.libelle, 'Code absent du catalogue') END,
         CASE WHEN l.code IS NULL THEN NULL ELSE coalesce(ct.imputation, 'a_definir') END,
         round(l.h, 2), round(100.0 * l.h / nullif(hp.h, 0), 1), l.nature,
         CASE l.nature WHEN 'etapes_enregistrees' THEN 'trip_events (etapes du voyage enregistrees, D-213, D-231)'
                       WHEN 'non_renseigne' THEN 'aucune source pour ce temps'
                       ELSE 'evenements_operationnels (arret_debut, arret_fin ; D-231)' END,
         round(hp.h, 2), round(100.0 * k.couvert / nullif(hp.h, 0), 1), k.ouverts, k.a_qualifier,
         CASE WHEN k.couvert >= hp.h - 0.0001 AND k.ouverts = 0 AND k.a_qualifier = 0 THEN 'complete'
              ELSE 'partielle : ' || round(100.0 * k.couvert / nullif(hp.h, 0), 1)::text || ' % du temps couvert'
                   || CASE WHEN k.ouverts > 0 THEN ' ; ' || k.ouverts || ' arret(s) en cours sans fin' ELSE '' END
                   || CASE WHEN k.a_qualifier > 0 THEN ' ; ' || k.a_qualifier || ' arret(s) a qualifier' ELSE '' END END,
         to_char(v_debut AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI') || ' - ' || to_char(v_jusqu AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI') || ' UTC',
         now()
    FROM lignes l
    JOIN par_camion k ON k.vehicle_id = l.vehicle_id
    CROSS JOIN hp
    LEFT JOIN public.vehicles v ON v.id = l.vehicle_id
    LEFT JOIN public.codes_temps ct ON ct.code = l.code
    LEFT JOIN public.classes_temps() cl ON cl.classe = ct.classe
   ORDER BY v.registration, coalesce(ct.ordre, 1000), l.code;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.rapport_temps_poste(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rapport_temps_poste(uuid) TO authenticated, service_role;
COMMENT ON FUNCTION public.rapport_temps_poste(uuid) IS
  'D-231 (CDC 8) : temps du poste par camion, code, classe et imputation ; arrets declares fermes prioritaires sur les phases du cycle (etapes enregistrees) ; temps sans source = non renseigne, jamais estime ; periode, source, couverture, fiabilite et heure de calcul.';
