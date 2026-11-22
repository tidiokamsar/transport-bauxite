/*
  # Lots 13 et 14 du cahier directeur : dispatch assiste et recommande (D-163)

  Niveaux 1 et 2 du CDC 9.4. Additive et idempotente. Aucune fonction
  existante n'est redefinie : `decider_affectation` et `affecter_voyage`
  (derniere definition 20261127000000) restent seules a decider, avec tous
  leurs controles. Le systeme recommande, l'humain decide (regle 4).

  1. `ressources_dispatch(date, site, shift)` : vue unique des ressources du
     dispatcher (camions par etat, chauffeurs et habilitations, engins et
     files, points de chargement, destinations, routes fermees, objectif et
     realise, dossiers ouverts du centre de controle), chaque section avec sa
     source et l'heure du calcul.
  2. `dispatch_reco_parametres` : poids des criteres et reglages, proposes et
     marques « a confirmer » ; ecriture par `definir_parametre_recommandation`
     (administrateur ou parametres), journal append-only.
  3. `recommander_affectations(site, shift, date)` : recommandation calculee au
     serveur (A10), deterministe et expliquee : criteres ponderes, contraintes
     bloquantes, criteres favorables et defavorables, alternatives classees,
     temps estime avec sa source. Aucune ecriture sur les voyages.
  4. `recommandations_dispatch` : journal des recommandations proposees,
     acceptees, ecartees (motif), divergentes (decision humaine differente,
     motif de la decision) ou perimees ; suivi automatique des decisions
     (`decisions_dispatch`) ; `ecarter_recommandation` ; `bilan_recommandations`.

  Temps de cycle : seule une valeur mesuree est lue (`durees_voyages`, 14 jours
  par defaut, meme site et shift) ; sinon « inconnu ». Les indicateurs du lot
  cycles et jumeau numerique (migration 20261205100000) ne sont pas dupliques :
  raccordement documente dans docs/SIGTB_DISPATCH_ENGINE_SPEC.md.
*/

-- ---------------------------------------------------------------------------
-- 1. Parametres de la recommandation
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.dispatch_reco_parametres (
  code text PRIMARY KEY,
  groupe text NOT NULL CHECK (groupe IN ('couple', 'besoin', 'reglage')),
  libelle text NOT NULL,
  valeur numeric NOT NULL CHECK (valeur >= 0),
  a_confirmer boolean NOT NULL DEFAULT true,
  description text NOT NULL,
  modifie_par uuid REFERENCES auth.users(id),
  modifie_le timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.dispatch_reco_parametres ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.dispatch_reco_parametres FROM anon, authenticated;
GRANT SELECT ON public.dispatch_reco_parametres TO authenticated;
GRANT ALL ON public.dispatch_reco_parametres TO service_role;
DROP POLICY IF EXISTS lecture ON public.dispatch_reco_parametres;
CREATE POLICY lecture ON public.dispatch_reco_parametres FOR SELECT TO authenticated
  USING (public.has_module_view('trips') OR public.has_module_view('settings') OR public.is_admin());

-- Poids proposes (D-163), a confirmer par le proprietaire. Rejouable : une
-- valeur deja saisie n'est jamais ecrasee.
INSERT INTO public.dispatch_reco_parametres (code, groupe, libelle, valeur, description) VALUES
  ('poids_disponibilite', 'couple', 'Disponibilite (charge du camion sur le shift)', 25,
   'Note = 1 / (1 + voyages du camion sur le shift) ; repartit la charge.'),
  ('poids_approche', 'couple', 'Approche du point de chargement', 20,
   'Note = 1 - distance / distance maximale des candidats ; distance GPS estimee (a vol d''oiseau) ou distance de reference ; inconnue = non evaluee.'),
  ('poids_capacite', 'couple', 'Capacite du camion', 15,
   'Note = capacite / capacite maximale des candidats.'),
  ('poids_tare', 'couple', 'Tare de reference validee', 10,
   'Note 1 si une tare validee s''applique a la date, sinon 0 (affectation possible par derogation motivee, D-095).'),
  ('poids_continuite', 'couple', 'Continuite chauffeur et camion', 15,
   'Note 1 si le chauffeur est deja au volant du camion sur le shift, 0,75 s''il en est le chauffeur habituel, 0 sinon.'),
  ('poids_conformite', 'couple', 'Documents du camion a jour', 15,
   'Note = documents valides / 4 (assurance, immatriculation, visite technique, autorisation de transport).'),
  ('poids_objectif', 'besoin', 'Respect de l''objectif du shift', 60,
   'Priorite du besoin : 1 si l''objectif n''est pas atteint, 0 s''il l''est ; sans objectif = non evalue.'),
  ('poids_saturation', 'besoin', 'Saturation de la destination', 40,
   'Priorite du besoin : 1 - voyages en route vers la destination / maximum des destinations du shift.'),
  ('contrat_exige', 'reglage', 'Contrat applicable exige (1 = bloquant, 0 = informatif)', 1,
   'Un camion sans contrat actif couvrant la date n''est pas recommande quand la valeur est 1.'),
  ('alternatives', 'reglage', 'Nombre d''alternatives presentees', 3,
   'Alternatives classees par score, apres la recommandation.'),
  ('historique_jours', 'reglage', 'Historique lu (jours)', 14,
   'Fenetre du chauffeur habituel et du temps de cycle mesure.')
ON CONFLICT (code) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.dispatch_reco_parametres_journal (
  id bigserial PRIMARY KEY,
  code text NOT NULL REFERENCES public.dispatch_reco_parametres(code),
  avant numeric,
  apres numeric NOT NULL,
  motif text NOT NULL,
  auteur uuid REFERENCES auth.users(id),
  cree_le timestamptz NOT NULL DEFAULT now()
);
DROP TRIGGER IF EXISTS dispatch_reco_parametres_journal_immuable ON public.dispatch_reco_parametres_journal;
CREATE TRIGGER dispatch_reco_parametres_journal_immuable BEFORE UPDATE OR DELETE ON public.dispatch_reco_parametres_journal
  FOR EACH ROW EXECUTE FUNCTION public.refuser_mutation_dispatch();
ALTER TABLE public.dispatch_reco_parametres_journal ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.dispatch_reco_parametres_journal FROM anon, authenticated;
GRANT SELECT ON public.dispatch_reco_parametres_journal TO authenticated;
GRANT ALL ON public.dispatch_reco_parametres_journal TO service_role;
DROP POLICY IF EXISTS lecture ON public.dispatch_reco_parametres_journal;
CREATE POLICY lecture ON public.dispatch_reco_parametres_journal FOR SELECT TO authenticated
  USING (public.has_module_view('trips') OR public.has_module_view('settings') OR public.is_admin());

CREATE OR REPLACE FUNCTION public.definir_parametre_recommandation(p_code text, p_valeur numeric, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p public.dispatch_reco_parametres;
BEGIN
  IF NOT (public.is_admin() OR public.has_module_write('settings')) THEN
    RAISE EXCEPTION 'Droit d''administration ou de parametrage requis' USING ERRCODE = '42501';
  END IF;
  IF char_length(btrim(coalesce(p_motif, ''))) < 5 THEN
    RAISE EXCEPTION 'Motif de 5 caracteres au moins' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO p FROM public.dispatch_reco_parametres WHERE code = p_code FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Parametre inconnu : %', p_code USING ERRCODE = 'P0002';
  END IF;
  IF p_valeur IS NULL OR p_valeur < 0
     OR (p.groupe IN ('couple', 'besoin') AND p_valeur > 100)
     OR (p_code = 'contrat_exige' AND p_valeur NOT IN (0, 1))
     OR (p_code = 'alternatives' AND (p_valeur > 10 OR p_valeur <> trunc(p_valeur)))
     OR (p_code = 'historique_jours' AND (p_valeur < 1 OR p_valeur > 90 OR p_valeur <> trunc(p_valeur))) THEN
    RAISE EXCEPTION 'Valeur hors limites pour %', p_code USING ERRCODE = '22023';
  END IF;
  UPDATE public.dispatch_reco_parametres
     SET valeur = p_valeur, a_confirmer = false, modifie_par = auth.uid(), modifie_le = now()
   WHERE code = p_code;
  INSERT INTO public.dispatch_reco_parametres_journal (code, avant, apres, motif, auteur)
  VALUES (p_code, p.valeur, p_valeur, btrim(p_motif), auth.uid());
END;
$$;
REVOKE ALL ON FUNCTION public.definir_parametre_recommandation(text, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_parametre_recommandation(text, numeric, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 2. Journal des recommandations
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.recommandations_dispatch (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES public.trips(id) ON DELETE RESTRICT,
  date_plan date NOT NULL,
  site_id uuid NOT NULL REFERENCES public.sites(id),
  shift_id uuid NOT NULL REFERENCES public.work_shifts(id),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id),
  driver_id uuid NOT NULL REFERENCES public.drivers(id),
  loader_vehicle_id uuid REFERENCES public.vehicles(id),
  destination_id uuid REFERENCES public.sites(id),
  score numeric,
  temps_estime_min numeric,
  temps_source text NOT NULL,
  empreinte text NOT NULL,
  detail jsonb NOT NULL,
  statut text NOT NULL DEFAULT 'proposee' CHECK (statut IN ('proposee', 'acceptee', 'ecartee', 'divergente', 'perimee')),
  decision_id uuid REFERENCES public.decisions_dispatch(id),
  motif text,
  ecart jsonb,
  clos_par uuid REFERENCES auth.users(id),
  clos_le timestamptz,
  cree_par uuid REFERENCES auth.users(id),
  cree_le timestamptz NOT NULL DEFAULT now(),
  CHECK (statut <> 'ecartee' OR decision_id IS NOT NULL OR char_length(btrim(coalesce(motif, ''))) >= 5)
);
CREATE INDEX IF NOT EXISTS idx_recommandations_dispatch_trip ON public.recommandations_dispatch(trip_id, statut);
CREATE INDEX IF NOT EXISTS idx_recommandations_dispatch_shift ON public.recommandations_dispatch(date_plan, site_id, shift_id);
CREATE UNIQUE INDEX IF NOT EXISTS ux_recommandations_dispatch_ouverte
  ON public.recommandations_dispatch(trip_id) WHERE statut = 'proposee';

-- Contenu immuable ; seule la cloture d'une recommandation proposee est admise.
CREATE OR REPLACE FUNCTION public.garde_recommandations_dispatch()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Journal des recommandations : aucune suppression (D-163)' USING ERRCODE = '42501';
  END IF;
  IF OLD.statut <> 'proposee' OR NEW.statut = 'proposee'
     OR (to_jsonb(NEW) - ARRAY['statut', 'decision_id', 'motif', 'ecart', 'clos_par', 'clos_le'])
        IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['statut', 'decision_id', 'motif', 'ecart', 'clos_par', 'clos_le']) THEN
    RAISE EXCEPTION 'Journal des recommandations : seule la cloture d''une recommandation proposee est admise (D-163)' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.garde_recommandations_dispatch() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS garde_recommandations_dispatch ON public.recommandations_dispatch;
CREATE TRIGGER garde_recommandations_dispatch BEFORE UPDATE OR DELETE ON public.recommandations_dispatch
  FOR EACH ROW EXECUTE FUNCTION public.garde_recommandations_dispatch();

ALTER TABLE public.recommandations_dispatch ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.recommandations_dispatch FROM anon, authenticated;
GRANT SELECT ON public.recommandations_dispatch TO authenticated;
GRANT ALL ON public.recommandations_dispatch TO service_role;
DROP POLICY IF EXISTS lecture ON public.recommandations_dispatch;
CREATE POLICY lecture ON public.recommandations_dispatch FOR SELECT TO authenticated
  USING ((public.has_module_view('trips') OR public.is_admin()) AND public.site_permis(site_id));

-- ---------------------------------------------------------------------------
-- 3. Vue unique des ressources (niveau 1)
-- ---------------------------------------------------------------------------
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
                    WHEN v.status::text <> 'active' THEN 'indisponible'
                    WHEN en.reference IS NOT NULL THEN 'en_rotation'
                    WHEN af.reference IS NOT NULL THEN 'affecte'
                    ELSE 'disponible' END AS etat,
               CASE WHEN im.cause IS NOT NULL THEN 1 WHEN v.status::text <> 'active' THEN 2
                    WHEN en.reference IS NOT NULL THEN 3 WHEN af.reference IS NOT NULL THEN 4 ELSE 0 END AS rang_etat,
               coalesce('Immobilisation ouverte : ' || im.cause, CASE WHEN v.status::text <> 'active' THEN 'Statut de flotte : ' || v.status::text END,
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
                    WHEN en.reference IS NOT NULL THEN 'en_rotation'
                    WHEN af.reference IS NOT NULL THEN 'affecte'
                    ELSE 'disponible' END AS etat,
               CASE WHEN d.status::text <> 'active' OR d.license_expiry < p_date THEN 1 WHEN hm.manquant IS NOT NULL THEN 2
                    WHEN en.reference IS NOT NULL THEN 3 WHEN af.reference IS NOT NULL THEN 4 ELSE 0 END AS rang_etat,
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
             'etat', CASE WHEN im.cause IS NOT NULL THEN 'immobilise' WHEN v.status::text <> 'active' THEN 'indisponible' ELSE 'disponible' END,
             'detail', coalesce('Immobilisation ouverte : ' || im.cause, CASE WHEN v.status::text <> 'active' THEN 'Statut de flotte : ' || v.status::text END),
             'file', (SELECT count(*) FROM public.trips t WHERE t.loader_vehicle_id = v.id AND t.etat IN ('AT_LOADING', 'LOADING'))::integer)
             ORDER BY v.registration)
      FROM public.vehicles v
      LEFT JOIN LATERAL (SELECT i.cause FROM public.immobilisations i
                          WHERE i.vehicle_id = v.id AND i.statut = 'ouverte' ORDER BY i.debut DESC LIMIT 1) im ON true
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

-- ---------------------------------------------------------------------------
-- 4. Recommandation calculee au serveur (niveau 2, A10)
-- ---------------------------------------------------------------------------
-- Note d'un critere -> sens lisible (seuils fixes et documentes).
CREATE OR REPLACE FUNCTION public.dispatch_reco_critere(p_code text, p_libelle text, p_poids numeric, p_note numeric, p_detail text)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT jsonb_build_object('code', p_code, 'libelle', p_libelle, 'poids', p_poids,
    'note', CASE WHEN p_note IS NOT NULL THEN round(p_note, 3) END, 'evalue', p_note IS NOT NULL, 'detail', p_detail,
    'sens', CASE WHEN p_note IS NULL THEN 'non_evalue' WHEN p_note >= 0.67 THEN 'favorable'
                 WHEN p_note < 0.34 THEN 'defavorable' ELSE 'neutre' END);
$$;
REVOKE ALL ON FUNCTION public.dispatch_reco_critere(text, text, numeric, numeric, text) FROM PUBLIC, anon;

-- Score sur 100 : moyenne des notes ponderee par les poids des criteres evalues.
CREATE OR REPLACE FUNCTION public.dispatch_reco_score(p_criteres jsonb)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN sum((c->>'poids')::numeric) FILTER (WHERE (c->>'evalue')::boolean) > 0
    THEN round(100 * sum((c->>'poids')::numeric * (c->>'note')::numeric) FILTER (WHERE (c->>'evalue')::boolean)
               / sum((c->>'poids')::numeric) FILTER (WHERE (c->>'evalue')::boolean), 1) END
    FROM jsonb_array_elements(p_criteres) c;
$$;
REVOKE ALL ON FUNCTION public.dispatch_reco_score(jsonb) FROM PUBLIC, anon;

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
     AND public.habilitations_manquantes(d.id, p_date) IS NULL;

  SELECT coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'immatriculation', v.registration,
           'file', (SELECT count(*) FROM public.trips t WHERE t.loader_vehicle_id = v.id AND t.etat IN ('AT_LOADING', 'LOADING'))::integer)
           ORDER BY v.registration, v.id), '[]'::jsonb)
    INTO v_engins
    FROM public.vehicles v
   WHERE v.vehicle_type::text IN ('loader', 'excavator') AND v.status::text = 'active'
     AND (v.site_id = p_site OR v.site_id IS NULL) AND public.vehicule_permis(v.id)
     AND NOT EXISTS (SELECT 1 FROM public.immobilisations i WHERE i.vehicle_id = v.id AND i.statut = 'ouverte');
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

-- ---------------------------------------------------------------------------
-- 5. Decision humaine : ecarter, suivre les decisions, comparer
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.ecarter_recommandation(p_id uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE r public.recommandations_dispatch;
BEGIN
  IF NOT public.has_module_write('trips') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  IF char_length(btrim(coalesce(p_motif, ''))) < 5 THEN
    RAISE EXCEPTION 'Motif de 5 caracteres au moins pour ecarter une recommandation' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO r FROM public.recommandations_dispatch WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(r.site_id) THEN
    RAISE EXCEPTION 'Recommandation introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF r.statut <> 'proposee' THEN
    RAISE EXCEPTION 'Recommandation deja close (%)', r.statut USING ERRCODE = '22023';
  END IF;
  UPDATE public.recommandations_dispatch
     SET statut = 'ecartee', motif = btrim(p_motif), clos_par = auth.uid(), clos_le = now()
   WHERE id = p_id;
END;
$$;
REVOKE ALL ON FUNCTION public.ecarter_recommandation(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ecarter_recommandation(uuid, text) TO authenticated;

-- Toute decision du dispatch clot la recommandation ouverte du voyage :
-- acceptee (memes ressources), divergente (choix humain different, motif de
-- la decision) ou ecartee (refus de l'affectation).
CREATE OR REPLACE FUNCTION public.dispatch_reco_suivre_decision()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE r public.recommandations_dispatch; v_ref uuid; v_ecart jsonb;
BEGIN
  IF NEW.recommandation ? 'recommandation_id' AND nullif(NEW.recommandation->>'recommandation_id', '') IS NOT NULL THEN
    v_ref := (NEW.recommandation->>'recommandation_id')::uuid;
    SELECT * INTO r FROM public.recommandations_dispatch WHERE id = v_ref FOR UPDATE;
    IF FOUND AND r.trip_id <> NEW.trip_id THEN
      RAISE EXCEPTION 'Recommandation d''un autre voyage' USING ERRCODE = '22023';
    END IF;
    IF FOUND AND r.statut <> 'proposee' THEN
      RAISE EXCEPTION 'Recommandation deja close (%) : recalculer avant de decider', r.statut USING ERRCODE = '40001';
    END IF;
  ELSE
    SELECT * INTO r FROM public.recommandations_dispatch WHERE trip_id = NEW.trip_id AND statut = 'proposee' FOR UPDATE;
  END IF;
  IF NOT FOUND THEN RETURN NULL; END IF;

  v_ecart := jsonb_strip_nulls(jsonb_build_object(
    'camion', CASE WHEN NEW.vehicle_id IS DISTINCT FROM r.vehicle_id THEN jsonb_build_object('recommande', r.vehicle_id, 'decide', NEW.vehicle_id) END,
    'chauffeur', CASE WHEN NEW.driver_id IS DISTINCT FROM r.driver_id THEN jsonb_build_object('recommande', r.driver_id, 'decide', NEW.driver_id) END,
    'engin', CASE WHEN NEW.loader_vehicle_id IS DISTINCT FROM r.loader_vehicle_id THEN jsonb_build_object('recommande', r.loader_vehicle_id, 'decide', NEW.loader_vehicle_id) END));
  UPDATE public.recommandations_dispatch
     SET statut = CASE WHEN NEW.decision = 'refusee' THEN 'ecartee'
                       WHEN v_ecart = '{}'::jsonb THEN 'acceptee' ELSE 'divergente' END,
         decision_id = NEW.id, motif = NEW.motif,
         ecart = CASE WHEN NEW.decision = 'refusee' THEN jsonb_build_object('decision', 'refusee') WHEN v_ecart <> '{}'::jsonb THEN v_ecart END,
         clos_par = NEW.auteur, clos_le = NEW.decide_le
   WHERE id = r.id;
  RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.dispatch_reco_suivre_decision() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS dispatch_reco_suivre_decision ON public.decisions_dispatch;
CREATE TRIGGER dispatch_reco_suivre_decision AFTER INSERT ON public.decisions_dispatch
  FOR EACH ROW EXECUTE FUNCTION public.dispatch_reco_suivre_decision();

-- Comparaison recommandations et decisions humaines (critere de sortie du
-- lot 14). Droits de l'appelant (RLS du journal).
CREATE OR REPLACE FUNCTION public.bilan_recommandations(p_debut date, p_fin date, p_site uuid DEFAULT NULL)
RETURNS TABLE (statut text, nombre integer, part_pct numeric, score_moyen numeric, motifs text[])
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH r AS (
    SELECT r.statut, r.score, r.motif FROM public.recommandations_dispatch r
     WHERE r.date_plan BETWEEN p_debut AND p_fin AND (p_site IS NULL OR r.site_id = p_site)
  ), closes AS (SELECT count(*) AS n FROM r WHERE r.statut IN ('acceptee', 'ecartee', 'divergente'))
  SELECT r.statut, count(*)::integer,
         CASE WHEN r.statut IN ('acceptee', 'ecartee', 'divergente') AND (SELECT n FROM closes) > 0
              THEN round(100.0 * count(*) / (SELECT n FROM closes), 1) END,
         round(avg(r.score), 1),
         (array_agg(DISTINCT r.motif) FILTER (WHERE r.motif IS NOT NULL))[1:10]
    FROM r GROUP BY r.statut ORDER BY r.statut;
$$;
REVOKE ALL ON FUNCTION public.bilan_recommandations(date, date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.bilan_recommandations(date, date, uuid) TO authenticated;
