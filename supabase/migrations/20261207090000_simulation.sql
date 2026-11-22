/*
  # Simulation et reaffectation proposee (D-165, lot 15 du cahier directeur)

  Niveau 3 du CDC 9.4 en mode PROPOSITION uniquement. Aucune ecriture dans
  les tables operationnelles (trips, decisions_dispatch, affectations,
  recommandations_dispatch, immobilisations...) : la simulation lit l'etat
  reel, applique des hypotheses et stocke ses resultats a part, etiquetes
  SIMULATED. L'application d'une proposition reste une decision du
  dispatcher par le circuit normal (decider_affectation, affecter_voyage).

  1. Tables : simulation_scenarios (base = shift ou journee d'un site a un
     instant), simulation_hypotheses (typees, jamais supprimees : retrait
     motive), simulation_resultats (immuables : base capturee, hypotheses,
     resultat, empreinte). Lecture sous RLS : simulation_autorise() et
     site_permis ; aucune ecriture directe.
  2. Moteur : simulation_capturer_base (lecture des ressources D-163, des
     temps de cycle mesures D-162 et des charges pesees), simulation_projeter
     (pur, deterministe : memes base et hypotheses, meme resultat),
     simulation_propositions (reaffectations expliquees), simulation_calculer
     (reference sans hypothese, scenario, ecarts, propositions).
  3. API : creer_scenario_simulation, ajouter_hypothese_simulation,
     retirer_hypothese_simulation, lancer_simulation, rejouer_simulation.
  4. Droits : administrateur, operations_manager et fleet_manager disposant
     de la lecture des voyages ; site_permis du site du scenario.

  Additive et idempotente. Aucune fonction existante redefinie.
*/

-- ---------------------------------------------------------------------------
-- 1. Droits
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.simulation_autorise()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.is_admin()
      OR (public.has_module_view('trips') AND EXISTS (
            SELECT 1 FROM public.profiles p
             WHERE p.id = auth.uid() AND p.status = 'active'
               AND p.role::text IN ('operations_manager', 'fleet_manager')));
$$;
REVOKE ALL ON FUNCTION public.simulation_autorise() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.simulation_autorise() TO authenticated, service_role;
COMMENT ON FUNCTION public.simulation_autorise() IS 'D-165 : simulation reservee a l''administrateur et a l''exploitation et au dispatch (operations_manager, fleet_manager) lisant les voyages.';

CREATE OR REPLACE FUNCTION public.simulation_exiger(p_site uuid)
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.simulation_autorise() THEN
    RAISE EXCEPTION 'Simulation reservee a l''exploitation, au dispatch et a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF p_site IS NULL OR NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.simulation_exiger(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.simulation_exiger(uuid) TO service_role;

-- ---------------------------------------------------------------------------
-- 2. Tables
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.simulation_scenarios (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  nom text NOT NULL CHECK (length(btrim(nom)) BETWEEN 3 AND 120),
  description text,
  site_id uuid NOT NULL REFERENCES public.sites(id),
  date_base date NOT NULL,
  shift_id uuid REFERENCES public.work_shifts(id),
  perimetre text NOT NULL CHECK (perimetre IN ('shift', 'journee')),
  instant_base timestamptz NOT NULL,
  auteur uuid NOT NULL,
  cree_le timestamptz NOT NULL DEFAULT now(),
  CHECK ((perimetre = 'shift') = (shift_id IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS simulation_scenarios_site_date_idx ON public.simulation_scenarios (site_id, date_base DESC);

CREATE TABLE IF NOT EXISTS public.simulation_hypotheses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  scenario_id uuid NOT NULL REFERENCES public.simulation_scenarios(id),
  type text NOT NULL CHECK (type IN ('panne_camion', 'panne_engin', 'fermeture_route', 'fermeture_zone', 'saturation',
                                     'retard', 'changement_destination', 'ajout_ressource', 'retrait_ressource', 'objectif_modifie')),
  parametres jsonb NOT NULL DEFAULT '{}'::jsonb,
  cree_par uuid NOT NULL,
  cree_le timestamptz NOT NULL DEFAULT now(),
  retiree_le timestamptz,
  retiree_par uuid,
  motif_retrait text
);
CREATE INDEX IF NOT EXISTS simulation_hypotheses_scenario_idx ON public.simulation_hypotheses (scenario_id, cree_le);

CREATE TABLE IF NOT EXISTS public.simulation_resultats (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  scenario_id uuid NOT NULL REFERENCES public.simulation_scenarios(id),
  numero integer NOT NULL,
  etiquette text NOT NULL DEFAULT 'SIMULATED' CHECK (etiquette = 'SIMULATED'),
  lance_par uuid NOT NULL,
  lance_le timestamptz NOT NULL DEFAULT now(),
  base jsonb NOT NULL,
  hypotheses jsonb NOT NULL,
  resultat jsonb NOT NULL,
  empreinte text NOT NULL,
  rotations numeric,
  tonnage_t numeric,
  confiance text NOT NULL CHECK (confiance IN ('elevee', 'moyenne', 'faible', 'non_estimable')),
  part_mesuree_pct numeric,
  UNIQUE (scenario_id, numero)
);

ALTER TABLE public.simulation_scenarios ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.simulation_hypotheses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.simulation_resultats ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS simulation_scenarios_lecture ON public.simulation_scenarios;
CREATE POLICY simulation_scenarios_lecture ON public.simulation_scenarios FOR SELECT TO authenticated
  USING (public.simulation_autorise() AND public.site_permis(site_id));
DROP POLICY IF EXISTS simulation_hypotheses_lecture ON public.simulation_hypotheses;
CREATE POLICY simulation_hypotheses_lecture ON public.simulation_hypotheses FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.simulation_scenarios s WHERE s.id = scenario_id
                   AND public.simulation_autorise() AND public.site_permis(s.site_id)));
DROP POLICY IF EXISTS simulation_resultats_lecture ON public.simulation_resultats;
CREATE POLICY simulation_resultats_lecture ON public.simulation_resultats FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.simulation_scenarios s WHERE s.id = scenario_id
                   AND public.simulation_autorise() AND public.site_permis(s.site_id)));

REVOKE ALL ON public.simulation_scenarios, public.simulation_hypotheses, public.simulation_resultats FROM anon;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.simulation_scenarios, public.simulation_hypotheses, public.simulation_resultats FROM authenticated;
GRANT SELECT ON public.simulation_scenarios, public.simulation_hypotheses, public.simulation_resultats TO authenticated;

-- Garde : aucune suppression ; resultats et scenarios immuables ; une
-- hypothese ne change que pour etre retiree (une fois, motivee).
CREATE OR REPLACE FUNCTION public.simulation_garde_immuable()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Suppression interdite (%, D-165)', TG_TABLE_NAME USING ERRCODE = '42501';
  END IF;
  IF TG_TABLE_NAME = 'simulation_hypotheses' THEN
    IF to_jsonb(OLD)->>'retiree_le' IS NULL AND to_jsonb(NEW)->>'retiree_le' IS NOT NULL
       AND (to_jsonb(NEW) - 'retiree_le' - 'retiree_par' - 'motif_retrait') = (to_jsonb(OLD) - 'retiree_le' - 'retiree_par' - 'motif_retrait') THEN
      RETURN NEW;
    END IF;
  END IF;
  RAISE EXCEPTION 'Contenu immuable (%, D-165)', TG_TABLE_NAME USING ERRCODE = '42501';
END;
$$;
DROP TRIGGER IF EXISTS simulation_scenarios_immuable ON public.simulation_scenarios;
CREATE TRIGGER simulation_scenarios_immuable BEFORE UPDATE OR DELETE ON public.simulation_scenarios
  FOR EACH ROW EXECUTE FUNCTION public.simulation_garde_immuable();
DROP TRIGGER IF EXISTS simulation_hypotheses_immuable ON public.simulation_hypotheses;
CREATE TRIGGER simulation_hypotheses_immuable BEFORE UPDATE OR DELETE ON public.simulation_hypotheses
  FOR EACH ROW EXECUTE FUNCTION public.simulation_garde_immuable();
DROP TRIGGER IF EXISTS simulation_resultats_immuable ON public.simulation_resultats;
CREATE TRIGGER simulation_resultats_immuable BEFORE UPDATE OR DELETE ON public.simulation_resultats
  FOR EACH ROW EXECUTE FUNCTION public.simulation_garde_immuable();

-- ---------------------------------------------------------------------------
-- 3. Scenarios et hypotheses
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.creer_scenario_simulation(
  p_nom text, p_site uuid, p_date date, p_shift uuid DEFAULT NULL,
  p_instant timestamptz DEFAULT NULL, p_description text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  PERFORM public.simulation_exiger(p_site);
  IF p_nom IS NULL OR length(btrim(p_nom)) NOT BETWEEN 3 AND 120 THEN
    RAISE EXCEPTION 'Nom du scenario requis (3 a 120 caracteres)' USING ERRCODE = '22023';
  END IF;
  IF p_date IS NULL THEN
    RAISE EXCEPTION 'Date de base requise' USING ERRCODE = '22023';
  END IF;
  IF p_shift IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.work_shifts w WHERE w.id = p_shift) THEN
    RAISE EXCEPTION 'Shift inconnu' USING ERRCODE = 'P0002';
  END IF;
  INSERT INTO public.simulation_scenarios (nom, description, site_id, date_base, shift_id, perimetre, instant_base, auteur)
  VALUES (btrim(p_nom), nullif(btrim(coalesce(p_description, '')), ''), p_site, p_date, p_shift,
          CASE WHEN p_shift IS NULL THEN 'journee' ELSE 'shift' END, coalesce(p_instant, now()), auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.creer_scenario_simulation(text, uuid, date, uuid, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.creer_scenario_simulation(text, uuid, date, uuid, timestamptz, text) TO authenticated;

-- Lecture typee d'un parametre (erreur 22023 lisible si invalide).
CREATE OR REPLACE FUNCTION public.simulation_param(p jsonb, p_cle text, p_type text, p_requis boolean)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  v text := nullif(btrim(p->>p_cle), '');
BEGIN
  IF v IS NULL THEN
    IF p_requis THEN RAISE EXCEPTION 'Parametre « % » requis', p_cle USING ERRCODE = '22023'; END IF;
    RETURN NULL;
  END IF;
  BEGIN
    RETURN CASE p_type WHEN 'uuid' THEN to_jsonb(v::uuid) WHEN 'instant' THEN to_jsonb(v::timestamptz)
                       WHEN 'nombre' THEN to_jsonb(v::numeric) ELSE to_jsonb(v) END;
  EXCEPTION WHEN others THEN
    RAISE EXCEPTION 'Parametre « % » invalide (%)', p_cle, p_type USING ERRCODE = '22023';
  END;
END;
$$;
REVOKE ALL ON FUNCTION public.simulation_param(jsonb, text, text, boolean) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.ajouter_hypothese_simulation(p_scenario uuid, p_type text, p_parametres jsonb DEFAULT '{}'::jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  s public.simulation_scenarios;
  p jsonb := coalesce(p_parametres, '{}'::jsonb);
  n jsonb := '{}'::jsonb;
  v_veh public.vehicles;
  v_cat text;
  v_infra public.infrastructures_site;
  v_id uuid;
  v_num numeric;
BEGIN
  SELECT * INTO s FROM public.simulation_scenarios WHERE id = p_scenario;
  IF NOT FOUND THEN RAISE EXCEPTION 'Scenario introuvable' USING ERRCODE = 'P0002'; END IF;
  PERFORM public.simulation_exiger(s.site_id);
  IF (SELECT count(*) FROM public.simulation_hypotheses h WHERE h.scenario_id = s.id AND h.retiree_le IS NULL) >= 50 THEN
    RAISE EXCEPTION '50 hypotheses actives au plus par scenario' USING ERRCODE = '22023';
  END IF;

  -- Vehicule designe : existant, dans le perimetre, de la bonne categorie.
  IF p_type IN ('panne_camion', 'panne_engin', 'retrait_ressource', 'retard', 'ajout_ressource') AND nullif(btrim(p->>'vehicle_id'), '') IS NOT NULL THEN
    n := n || jsonb_build_object('vehicle_id', public.simulation_param(p, 'vehicle_id', 'uuid', true));
    SELECT * INTO v_veh FROM public.vehicles WHERE id = (n->>'vehicle_id')::uuid;
    IF NOT FOUND OR NOT public.vehicule_permis(v_veh.id) THEN
      RAISE EXCEPTION 'Vehicule introuvable ou hors perimetre' USING ERRCODE = 'P0002';
    END IF;
    v_cat := CASE WHEN v_veh.vehicle_type::text IN ('tipper', 'flatbed') THEN 'camion'
                  WHEN v_veh.vehicle_type::text IN ('loader', 'excavator') THEN 'engin' END;
    IF v_cat IS NULL THEN RAISE EXCEPTION 'Vehicule ni camion ni engin de chargement' USING ERRCODE = '22023'; END IF;
    IF (p_type IN ('panne_camion', 'retard') AND v_cat <> 'camion') OR (p_type = 'panne_engin' AND v_cat <> 'engin') THEN
      RAISE EXCEPTION 'Categorie du vehicule incompatible avec l''hypothese' USING ERRCODE = '22023';
    END IF;
    n := n || jsonb_build_object('immatriculation', v_veh.registration, 'categorie', v_cat);
  END IF;

  CASE p_type
    WHEN 'panne_camion', 'panne_engin' THEN
      IF n->>'vehicle_id' IS NULL THEN RAISE EXCEPTION 'Parametre « vehicle_id » requis' USING ERRCODE = '22023'; END IF;
      n := n || jsonb_build_object('a_partir_de', public.simulation_param(p, 'a_partir_de', 'instant', true));
    WHEN 'retrait_ressource' THEN
      IF n->>'vehicle_id' IS NULL THEN RAISE EXCEPTION 'Parametre « vehicle_id » requis' USING ERRCODE = '22023'; END IF;
      n := n || jsonb_strip_nulls(jsonb_build_object('a_partir_de', public.simulation_param(p, 'a_partir_de', 'instant', false)));
    WHEN 'ajout_ressource' THEN
      IF n->>'vehicle_id' IS NULL THEN
        IF coalesce(p->>'categorie', '') NOT IN ('camion', 'engin') THEN
          RAISE EXCEPTION 'Ajout : vehicule existant, ou categorie (camion, engin) et nombre' USING ERRCODE = '22023';
        END IF;
        v_num := (public.simulation_param(p, 'nombre', 'nombre', true))::text::numeric;
        IF v_num <> trunc(v_num) OR v_num NOT BETWEEN 1 AND 50 THEN
          RAISE EXCEPTION 'Nombre entier de 1 a 50' USING ERRCODE = '22023';
        END IF;
        n := n || jsonb_build_object('categorie', p->>'categorie', 'nombre', v_num);
        IF p->>'categorie' = 'camion' THEN
          v_num := (public.simulation_param(p, 'capacite_t', 'nombre', true))::text::numeric;
          IF v_num <= 0 OR v_num > 200 THEN RAISE EXCEPTION 'Capacite de 0 a 200 t' USING ERRCODE = '22023'; END IF;
          n := n || jsonb_build_object('capacite_t', v_num);
        END IF;
      END IF;
      n := n || jsonb_strip_nulls(jsonb_build_object('a_partir_de', public.simulation_param(p, 'a_partir_de', 'instant', false)));
    WHEN 'retard' THEN
      v_num := (public.simulation_param(p, 'duree_min', 'nombre', true))::text::numeric;
      IF v_num <= 0 OR v_num > 1440 THEN RAISE EXCEPTION 'Duree du retard de 1 a 1440 min' USING ERRCODE = '22023'; END IF;
      n := n || jsonb_build_object('duree_min', v_num);
    WHEN 'fermeture_route', 'fermeture_zone' THEN
      IF p_type = 'fermeture_zone' AND nullif(btrim(p->>'site_id'), '') IS NOT NULL THEN
        n := n || jsonb_build_object('site_id', public.simulation_param(p, 'site_id', 'uuid', true));
        n := n || jsonb_build_object('libelle', (SELECT x.name FROM public.sites x WHERE x.id = (n->>'site_id')::uuid));
        IF n->>'libelle' IS NULL THEN RAISE EXCEPTION 'Site inconnu' USING ERRCODE = 'P0002'; END IF;
      ELSE
        n := n || jsonb_build_object('infrastructure_id', public.simulation_param(p, 'infrastructure_id', 'uuid', true));
        SELECT * INTO v_infra FROM public.infrastructures_site WHERE id = (n->>'infrastructure_id')::uuid;
        IF NOT FOUND THEN RAISE EXCEPTION 'Ouvrage inconnu' USING ERRCODE = 'P0002'; END IF;
        IF p_type = 'fermeture_route' AND v_infra.type NOT IN ('route', 'troncon') THEN
          RAISE EXCEPTION 'Une fermeture de route vise une route ou un troncon' USING ERRCODE = '22023';
        END IF;
        n := n || jsonb_build_object('libelle', v_infra.code || ' · ' || v_infra.libelle, 'type_ouvrage', v_infra.type);
      END IF;
      n := n || jsonb_build_object('a_partir_de', public.simulation_param(p, 'a_partir_de', 'instant', true));
      n := n || jsonb_strip_nulls(jsonb_build_object('jusqua', public.simulation_param(p, 'jusqua', 'instant', false),
                                                     'detour_min', public.simulation_param(p, 'detour_min', 'nombre', false)));
      IF n ? 'jusqua' AND (n->>'jusqua')::timestamptz <= (n->>'a_partir_de')::timestamptz THEN
        RAISE EXCEPTION 'Fin de fermeture anterieure au debut' USING ERRCODE = '22023';
      END IF;
      IF n ? 'detour_min' AND (n->>'detour_min')::numeric NOT BETWEEN 0 AND 600 THEN
        RAISE EXCEPTION 'Detour de 0 a 600 min' USING ERRCODE = '22023';
      END IF;
    WHEN 'saturation' THEN
      IF coalesce(p->>'cible', '') NOT IN ('chargement', 'destination') THEN
        RAISE EXCEPTION 'Saturation : cible chargement ou destination' USING ERRCODE = '22023';
      END IF;
      v_num := (public.simulation_param(p, 'attente_supplementaire_min', 'nombre', true))::text::numeric;
      IF v_num <= 0 OR v_num > 600 THEN RAISE EXCEPTION 'Attente supplementaire de 1 a 600 min par rotation' USING ERRCODE = '22023'; END IF;
      n := n || jsonb_build_object('cible', p->>'cible', 'attente_supplementaire_min', v_num);
    WHEN 'changement_destination' THEN
      n := n || jsonb_build_object('destination_id', public.simulation_param(p, 'destination_id', 'uuid', true));
      n := n || jsonb_build_object('libelle', (SELECT x.name FROM public.sites x WHERE x.id = (n->>'destination_id')::uuid));
      IF n->>'libelle' IS NULL THEN RAISE EXCEPTION 'Destination inconnue' USING ERRCODE = 'P0002'; END IF;
      IF (n->>'destination_id')::uuid = s.site_id THEN RAISE EXCEPTION 'La destination doit differer du site de chargement' USING ERRCODE = '22023'; END IF;
    WHEN 'objectif_modifie' THEN
      n := n || jsonb_strip_nulls(jsonb_build_object('tonnes_cible', public.simulation_param(p, 'tonnes_cible', 'nombre', false),
                                                     'voyages_cible', public.simulation_param(p, 'voyages_cible', 'nombre', false)));
      IF NOT (n ? 'tonnes_cible' OR n ? 'voyages_cible') OR coalesce((n->>'tonnes_cible')::numeric, 0) < 0 OR coalesce((n->>'voyages_cible')::numeric, 0) < 0 THEN
        RAISE EXCEPTION 'Objectif : tonnes ou voyages vises, positifs' USING ERRCODE = '22023';
      END IF;
    ELSE
      RAISE EXCEPTION 'Type d''hypothese inconnu' USING ERRCODE = '22023';
  END CASE;

  INSERT INTO public.simulation_hypotheses (scenario_id, type, parametres, cree_par)
  VALUES (s.id, p_type, n, auth.uid()) RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.ajouter_hypothese_simulation(uuid, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ajouter_hypothese_simulation(uuid, text, jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.retirer_hypothese_simulation(p_hypothese uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_site uuid;
BEGIN
  SELECT s.site_id INTO v_site FROM public.simulation_hypotheses h JOIN public.simulation_scenarios s ON s.id = h.scenario_id
   WHERE h.id = p_hypothese;
  IF NOT FOUND THEN RAISE EXCEPTION 'Hypothese introuvable' USING ERRCODE = 'P0002'; END IF;
  PERFORM public.simulation_exiger(v_site);
  IF p_motif IS NULL OR length(btrim(p_motif)) < 5 THEN
    RAISE EXCEPTION 'Motif du retrait requis (5 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  UPDATE public.simulation_hypotheses SET retiree_le = now(), retiree_par = auth.uid(), motif_retrait = btrim(p_motif)
   WHERE id = p_hypothese AND retiree_le IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Hypothese deja retiree' USING ERRCODE = '22023'; END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.retirer_hypothese_simulation(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.retirer_hypothese_simulation(uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Capture de la base (lecture seule de l'etat reel)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.simulation_capturer_base(p_scenario uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  s public.simulation_scenarios;
  v_debut timestamptz;
  v_fin timestamptz;
  v_shift_ref uuid;
  v_hist integer;
  v_res jsonb;
  v_recos jsonb := '[]'::jsonb;
  v_ecartes jsonb := '[]'::jsonb;
  v_r jsonb;
  v_sh record;
  v_voyages jsonb;
  v_dest jsonb;
  v_mes jsonb;
  v_objectif jsonb;
BEGIN
  SELECT * INTO s FROM public.simulation_scenarios WHERE id = p_scenario;
  IF NOT FOUND THEN RAISE EXCEPTION 'Scenario introuvable' USING ERRCODE = 'P0002'; END IF;

  -- Fenetre : le shift (fuseau du site, Africa/Conakry), sinon la journee.
  IF s.shift_id IS NOT NULL THEN
    SELECT ((s.date_base + w.start_time) AT TIME ZONE 'Africa/Conakry'),
           ((s.date_base + w.end_time + CASE WHEN w.end_time <= w.start_time THEN interval '1 day' ELSE interval '0' END) AT TIME ZONE 'Africa/Conakry')
      INTO v_debut, v_fin FROM public.work_shifts w WHERE w.id = s.shift_id;
    v_shift_ref := s.shift_id;
  ELSE
    v_debut := (s.date_base::timestamp) AT TIME ZONE 'Africa/Conakry';
    v_fin := ((s.date_base + 1)::timestamp) AT TIME ZONE 'Africa/Conakry';
    -- Ressources lues sur le shift actif couvrant l'instant, sinon le premier.
    SELECT w.id INTO v_shift_ref FROM public.work_shifts w
     WHERE w.is_active IS NOT FALSE
     ORDER BY CASE WHEN (s.instant_base AT TIME ZONE 'Africa/Conakry')::time >= w.start_time
                         AND ((s.instant_base AT TIME ZONE 'Africa/Conakry')::time < w.end_time OR w.end_time <= w.start_time)
                   THEN 0 ELSE 1 END, w.shift_order, w.id
     LIMIT 1;
  END IF;
  IF v_shift_ref IS NULL THEN RAISE EXCEPTION 'Aucun shift configure' USING ERRCODE = 'P0002'; END IF;

  v_hist := coalesce((SELECT p.valeur::integer FROM public.dispatch_reco_parametres p WHERE p.code = 'historique_jours'), 14);

  -- Niveau 1 (D-163) : ressources du shift.
  v_res := public.ressources_dispatch(s.date_base, s.site_id, v_shift_ref);

  -- Niveau 2 (D-163) en mode non journalise : affectations recommandees.
  FOR v_sh IN SELECT w.id FROM public.work_shifts w
               WHERE (s.shift_id IS NOT NULL AND w.id = s.shift_id) OR (s.shift_id IS NULL AND w.is_active IS NOT FALSE)
               ORDER BY w.shift_order, w.id LOOP
    v_r := public.recommander_affectations(s.site_id, v_sh.id, s.date_base, false);
    v_recos := v_recos || coalesce((SELECT jsonb_agg(jsonb_build_object(
                 'trip_id', r->>'trip_id', 'reference', r->>'reference', 'camion_id', r->>'camion_id', 'camion', r->>'camion',
                 'chauffeur_id', r->>'chauffeur_id', 'chauffeur', r->>'chauffeur', 'engin_id', r->>'engin_id', 'engin', r->>'engin',
                 'score', r->'score',
                 'alternatives', coalesce((SELECT jsonb_agg(jsonb_build_object('camion_id', a->>'camion_id', 'camion', a->>'camion',
                                     'chauffeur_id', a->>'chauffeur_id', 'chauffeur', a->>'chauffeur', 'score', a->'score') ORDER BY o)
                                   FROM jsonb_array_elements(r->'alternatives') WITH ORDINALITY AS l(a, o)), '[]'::jsonb))
                 ORDER BY o) FROM jsonb_array_elements(v_r->'recommandations') WITH ORDINALITY AS x(r, o)), '[]'::jsonb);
    v_ecartes := v_ecartes || coalesce(v_r->'camions_ecartes', '[]'::jsonb);
  END LOOP;

  -- Voyages reels du perimetre (lecture).
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'reference', t.reference, 'etat', t.etat, 'shift_id', t.shift_id,
           'vehicle_id', t.vehicle_id, 'camion', vh.registration, 'driver_id', t.driver_id,
           'loader_vehicle_id', t.loader_vehicle_id, 'engin', ld.registration, 'arrival_site_id', t.arrival_site_id,
           'tonnes', coalesce(t.accepted_tonnage, t.net_weight_reception)) ORDER BY t.reference, t.id), '[]'::jsonb)
    INTO v_voyages
    FROM public.trips t
    LEFT JOIN public.vehicles vh ON vh.id = t.vehicle_id
    LEFT JOIN public.vehicles ld ON ld.id = t.loader_vehicle_id
   WHERE t.planned_date = s.date_base AND t.departure_site_id = s.site_id
     AND (s.shift_id IS NULL OR t.shift_id = s.shift_id) AND t.etat NOT IN ('CANCELLED', 'REJECTED')
     AND (t.vehicle_id IS NULL OR public.vehicule_permis(t.vehicle_id));

  -- Destination principale : la plus frequente des voyages du perimetre.
  SELECT jsonb_build_object('id', x.arrival_site_id, 'nom', st.name, 'voyages', x.n) INTO v_dest
    FROM (SELECT (v->>'arrival_site_id')::uuid AS arrival_site_id, count(*) AS n FROM jsonb_array_elements(v_voyages) v
           WHERE v->>'arrival_site_id' IS NOT NULL GROUP BY 1) x
    JOIN public.sites st ON st.id = x.arrival_site_id
   ORDER BY x.n DESC, st.name, x.arrival_site_id LIMIT 1;

  -- Mesures (D-162) sur l'historique, jour de base exclu : medianes.
  SELECT jsonb_build_object(
      'historique_jours', v_hist, 'periode_debut', s.date_base - v_hist, 'periode_fin', s.date_base - 1,
      'temps_cycle', (SELECT jsonb_build_object('mediane_min', i.mediane, 'moyenne_min', i.moyenne, 'rotations', i.rotations,
                        'couvertes', i.couvertes, 'fiabilite_pct', i.fiabilite_pct)
                        FROM public.indicateurs_cycles(s.date_base - v_hist, s.date_base - 1, 'global', s.site_id) i
                       WHERE i.indicateur = 'temps_cycle'),
      'chargement', (SELECT jsonb_build_object('mediane_min', i.mediane, 'moyenne_min', i.moyenne, 'rotations', i.rotations,
                        'couvertes', i.couvertes, 'fiabilite_pct', i.fiabilite_pct)
                        FROM public.indicateurs_cycles(s.date_base - v_hist, s.date_base - 1, 'global', s.site_id) i
                       WHERE i.indicateur = 'chargement'),
      'temps_cycle_par_destination', coalesce((SELECT jsonb_object_agg(i.cle, jsonb_build_object('mediane_min', i.mediane, 'rotations', i.rotations,
                        'couvertes', i.couvertes, 'fiabilite_pct', i.fiabilite_pct, 'libelle', i.libelle))
                        FROM public.indicateurs_cycles(s.date_base - v_hist, s.date_base - 1, 'destination', s.site_id) i
                       WHERE i.indicateur = 'temps_cycle' AND i.cle <> 'inconnu'), '{}'::jsonb),
      'charge_t', (SELECT jsonb_build_object('moyenne_t', round(avg(coalesce(t.accepted_tonnage, t.net_weight_reception)), 2),
                        'voyages_pesees', count(coalesce(t.accepted_tonnage, t.net_weight_reception)), 'voyages_livres', count(*))
                     FROM public.trips t
                    WHERE t.departure_site_id = s.site_id AND t.planned_date BETWEEN s.date_base - v_hist AND s.date_base - 1
                      AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
                      AND (t.vehicle_id IS NULL OR public.vehicule_permis(t.vehicle_id))))
    INTO v_mes;

  -- Objectif : celui du shift (derniere version), ou la somme des shifts du jour.
  IF s.shift_id IS NOT NULL THEN
    v_objectif := v_res->'objectif';
  ELSE
    SELECT CASE WHEN count(*) > 0 THEN jsonb_build_object('tonnes_cible', sum(o.tonnes_cible), 'voyages_cible', sum(o.voyages_cible)) END
      INTO v_objectif
      FROM (SELECT DISTINCT ON (x.shift_id) x.tonnes_cible, x.voyages_cible FROM public.v_realisation_objectifs x
             WHERE x.date_plan = s.date_base AND x.site_id = s.site_id ORDER BY x.shift_id, x.version DESC) o;
  END IF;

  RETURN jsonb_build_object(
    'version', 1, 'scenario_id', s.id, 'site_id', s.site_id, 'date', s.date_base, 'shift_id', s.shift_id,
    'shift_ressources', v_shift_ref, 'perimetre', s.perimetre, 'instant', s.instant_base,
    'debut_fenetre', v_debut, 'fin_fenetre', v_fin, 'capture_le', now(),
    'camions', coalesce((SELECT jsonb_agg(jsonb_build_object('id', c->>'id', 'immatriculation', c->>'immatriculation',
                 'capacite_t', c->'capacite_t', 'etat', c->>'etat', 'detail', c->>'detail', 'voyages_shift', c->'voyages_shift')
                 ORDER BY c->>'immatriculation', c->>'id') FROM jsonb_array_elements(v_res->'camions') c), '[]'::jsonb),
    'engins', coalesce((SELECT jsonb_agg(jsonb_build_object('id', e->>'id', 'immatriculation', e->>'immatriculation',
                 'etat', e->>'etat', 'detail', e->>'detail', 'file', e->'file')
                 ORDER BY e->>'immatriculation', e->>'id') FROM jsonb_array_elements(v_res->'engins') e), '[]'::jsonb),
    'destinations', coalesce(v_res->'destinations', '[]'::jsonb),
    'routes_fermees', coalesce(v_res->'routes_fermees', '[]'::jsonb),
    'destination_principale', v_dest,
    'voyages', v_voyages,
    'realise', jsonb_build_object(
       'voyages_livres', (SELECT count(*) FROM jsonb_array_elements(v_voyages) v WHERE v->>'etat' IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')),
       'tonnes_livrees', (SELECT coalesce(sum((v->>'tonnes')::numeric), 0) FROM jsonb_array_elements(v_voyages) v
                           WHERE v->>'etat' IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED'))),
    'objectif', v_objectif,
    'mesures', v_mes,
    'recommandations', v_recos,
    'camions_ecartes', v_ecartes,
    'sources', jsonb_build_object(
       'ressources', 'ressources_dispatch (D-163, niveau 1), lu au lancement',
       'recommandations', 'recommander_affectations (D-163, niveau 2), mode non journalise',
       'temps_cycle', 'indicateurs_cycles (D-162) : mediane du temps de cycle mesure, ' || v_hist || ' jours avant la date de base',
       'chargement', 'indicateurs_cycles (D-162) : mediane du temps de chargement mesure',
       'charge', 'trips livres du site : moyenne du tonnage accepte ou net reception',
       'objectif', 'v_realisation_objectifs (derniere version)'));
END;
$$;
REVOKE ALL ON FUNCTION public.simulation_capturer_base(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.simulation_capturer_base(uuid) TO service_role;

-- ---------------------------------------------------------------------------
-- 5. Moteur de projection (pur : aucune lecture de table, aucun now())
-- ---------------------------------------------------------------------------
-- Minutes disponibles d'une fenetre, privee des periodes fermees.
CREATE OR REPLACE FUNCTION public.simulation_minutes(p_debut timestamptz, p_fin timestamptz, p_fermes tstzmultirange)
RETURNS numeric
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN p_debut IS NULL OR p_fin IS NULL OR p_fin <= p_debut THEN 0
    ELSE coalesce((SELECT sum(extract(epoch FROM upper(r) - lower(r)) / 60)
                     FROM unnest(tstzmultirange(tstzrange(p_debut, p_fin)) - coalesce(p_fermes, '{}'::tstzmultirange)) r), 0) END;
$$;
REVOKE ALL ON FUNCTION public.simulation_minutes(timestamptz, timestamptz, tstzmultirange) FROM PUBLIC, anon;

CREATE OR REPLACE FUNCTION public.simulation_projeter(p_base jsonb, p_hypotheses jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  hyps jsonb := coalesce(p_hypotheses, '[]'::jsonb);
  mes jsonb := coalesce(p_base->'mesures', '{}'::jsonb);
  v_t0 timestamptz;
  v_tf timestamptz;
  v_r numeric;
  v_h jsonb;
  v_p jsonb;
  v_effets jsonb := '[]'::jsonb;
  v_nonest jsonb := '[]'::jsonb;
  v_effet text;
  v_fermes tstzmultirange := '{}'::tstzmultirange;
  v_sup numeric := 0;
  v_dest_id text := p_base->'destination_principale'->>'id';
  v_dest_nom text := p_base->'destination_principale'->>'nom';
  v_dest_change boolean := false;
  v_c_base numeric;
  v_c_src text;
  v_c_n integer;
  v_c_fiab numeric;
  v_c numeric;
  v_l numeric := (mes->'chargement'->>'mediane_min')::numeric;
  v_charge numeric := (mes->'charge_t'->>'moyenne_t')::numeric;
  v_obj_t numeric := (p_base->'objectif'->>'tonnes_cible')::numeric;
  v_obj_v numeric := (p_base->'objectif'->>'voyages_cible')::numeric;
  v_obj_mod boolean := false;
  v_liste jsonb := '[]'::jsonb;
  v_x jsonb;
  v_actif boolean;
  v_debut timestamptz;
  v_fin timestamptz;
  v_retard numeric;
  v_causes jsonb;
  v_dispo numeric;
  v_rot numeric;
  v_camions jsonb := '[]'::jsonb;
  v_engins jsonb := '[]'::jsonb;
  v_k integer;
  v_cat text;
  v_demande numeric;
  v_minutes_camions numeric;
  v_cap numeric;
  v_cap_evalue boolean;
  v_cap_detail text;
  v_rotations numeric;
  v_file numeric;
  v_attente numeric;
  v_inactifs integer;
  v_inactifs_eq numeric;
  v_ton numeric;
  v_ton_nom numeric;
  v_realise_v numeric := coalesce((p_base->'realise'->>'voyages_livres')::numeric, 0);
  v_realise_t numeric := coalesce((p_base->'realise'->>'tonnes_livrees')::numeric, 0);
  v_entrees jsonb := '[]'::jsonb;
  v_part numeric;
  v_conf text;
  v_motifs jsonb := '[]'::jsonb;
BEGIN
  v_t0 := greatest((p_base->>'debut_fenetre')::timestamptz, least((p_base->>'instant')::timestamptz, (p_base->>'fin_fenetre')::timestamptz));
  v_tf := (p_base->>'fin_fenetre')::timestamptz;
  v_r := round(public.simulation_minutes(v_t0, v_tf, NULL), 1);

  -- Hypotheses globales : fermetures, saturations, destination, objectif.
  FOR v_h IN SELECT h FROM jsonb_array_elements(hyps) h LOOP
    v_p := coalesce(v_h->'parametres', '{}'::jsonb);
    v_effet := NULL;
    CASE v_h->>'type'
      WHEN 'saturation' THEN
        v_sup := v_sup + (v_p->>'attente_supplementaire_min')::numeric;
        v_effet := '+' || (v_p->>'attente_supplementaire_min') || ' min d''attente par rotation (' || (v_p->>'cible') || ')';
      WHEN 'fermeture_route', 'fermeture_zone' THEN
        IF v_h->>'type' = 'fermeture_zone' AND v_p->>'site_id' IS NOT NULL
           AND (v_p->>'site_id' = p_base->>'site_id' OR v_p->>'site_id' = v_dest_id) THEN
          v_fermes := v_fermes + tstzmultirange(tstzrange((v_p->>'a_partir_de')::timestamptz,
                                                          coalesce((v_p->>'jusqua')::timestamptz, 'infinity'::timestamptz)));
          v_effet := CASE WHEN v_p->>'site_id' = p_base->>'site_id' THEN 'Chargement arrete' ELSE 'Destination simulee fermee' END
                     || ' de ' || (v_p->>'a_partir_de') || coalesce(' a ' || (v_p->>'jusqua'), ' a la fin de la fenetre');
        ELSIF v_p->>'detour_min' IS NOT NULL THEN
          v_sup := v_sup + (v_p->>'detour_min')::numeric;
          v_effet := '+' || (v_p->>'detour_min') || ' min de detour par rotation (hypothese saisie : aucun lien voyage-itineraire)';
        ELSIF v_h->>'type' = 'fermeture_zone' AND v_p->>'site_id' IS NOT NULL THEN
          v_effet := 'Sans effet : le site ferme n''est ni le chargement ni la destination simulee';
        ELSE
          v_effet := 'Non estimable : aucun lien entre voyages et ' || coalesce(v_p->>'libelle', 'ouvrage') || ' ; saisir un detour en minutes';
          v_nonest := v_nonest || to_jsonb('Fermeture ' || coalesce(v_p->>'libelle', '') || ' : effet non estime (detour non saisi)');
        END IF;
      WHEN 'changement_destination' THEN
        v_dest_id := v_p->>'destination_id'; v_dest_nom := v_p->>'libelle'; v_dest_change := true;
        v_effet := 'Destination simulee : ' || coalesce(v_p->>'libelle', v_dest_id);
      WHEN 'objectif_modifie' THEN
        v_obj_mod := true;
        IF v_p ? 'tonnes_cible' THEN v_obj_t := (v_p->>'tonnes_cible')::numeric; END IF;
        IF v_p ? 'voyages_cible' THEN v_obj_v := (v_p->>'voyages_cible')::numeric; END IF;
        v_effet := 'Objectif simule : ' || coalesce(v_obj_v || ' voyages', '') || CASE WHEN v_obj_v IS NOT NULL AND v_obj_t IS NOT NULL THEN ', ' ELSE '' END || coalesce(v_obj_t || ' t', '');
      ELSE NULL;
    END CASE;
    IF v_effet IS NOT NULL THEN
      v_effets := v_effets || jsonb_build_object('id', v_h->>'id', 'type', v_h->>'type', 'effet', v_effet);
    END IF;
  END LOOP;

  -- Temps de cycle mesure : destination simulee si mesuree, sinon global du
  -- site ; destination changee sans mesure = non estimable (jamais suppose).
  IF v_dest_id IS NOT NULL AND (mes->'temps_cycle_par_destination'->v_dest_id->>'mediane_min') IS NOT NULL THEN
    v_c_base := (mes->'temps_cycle_par_destination'->v_dest_id->>'mediane_min')::numeric;
    v_c_n := (mes->'temps_cycle_par_destination'->v_dest_id->>'couvertes')::integer;
    v_c_fiab := (mes->'temps_cycle_par_destination'->v_dest_id->>'fiabilite_pct')::numeric;
    v_c_src := 'mediane mesuree vers ' || coalesce(v_dest_nom, 'la destination') || ' (' || v_c_n || ' rotations couvertes)';
  ELSIF v_dest_change THEN
    v_c_src := 'non estimable : aucun temps de cycle mesure vers ' || coalesce(v_dest_nom, 'la destination simulee');
  ELSIF (mes->'temps_cycle'->>'mediane_min') IS NOT NULL THEN
    v_c_base := (mes->'temps_cycle'->>'mediane_min')::numeric;
    v_c_n := (mes->'temps_cycle'->>'couvertes')::integer;
    v_c_fiab := (mes->'temps_cycle'->>'fiabilite_pct')::numeric;
    v_c_src := 'mediane mesuree du site, toutes destinations (' || v_c_n || ' rotations couvertes)';
  ELSE
    v_c_src := 'non estimable : aucun temps de cycle mesure sur ' || coalesce(mes->>'historique_jours', '?') || ' jours';
  END IF;
  IF v_c_base IS NULL OR v_c_base <= 0 THEN
    v_c := NULL;
    v_nonest := v_nonest || to_jsonb('Rotations et tonnage : ' || v_c_src);
  ELSE
    v_c := v_c_base + v_sup;
  END IF;

  -- Ressources de travail : base, puis ressources ajoutees par hypothese.
  FOR v_x IN SELECT x FROM jsonb_array_elements(coalesce(p_base->'camions', '[]'::jsonb)) x LOOP
    v_liste := v_liste || jsonb_build_object('categorie', 'camion', 'id', v_x->>'id', 'immatriculation', v_x->>'immatriculation',
      'capacite_t', v_x->'capacite_t', 'etat_base', v_x->>'etat', 'detail', v_x->>'detail', 'hypothetique', false,
      'actif', (v_x->>'etat') IN ('disponible', 'affecte', 'en_rotation'));
  END LOOP;
  FOR v_x IN SELECT x FROM jsonb_array_elements(coalesce(p_base->'engins', '[]'::jsonb)) x LOOP
    v_liste := v_liste || jsonb_build_object('categorie', 'engin', 'id', v_x->>'id', 'immatriculation', v_x->>'immatriculation',
      'etat_base', v_x->>'etat', 'detail', v_x->>'detail', 'hypothetique', false, 'actif', (v_x->>'etat') = 'disponible');
  END LOOP;
  FOR v_h IN SELECT h FROM jsonb_array_elements(hyps) h WHERE h->>'type' = 'ajout_ressource' AND h->'parametres'->>'vehicle_id' IS NULL LOOP
    FOR v_k IN 1 .. coalesce((v_h->'parametres'->>'nombre')::integer, 0) LOOP
      v_liste := v_liste || jsonb_build_object('categorie', v_h->'parametres'->>'categorie', 'id', 'hypothese-' || (v_h->>'id') || '-' || v_k,
        'immatriculation', upper(v_h->'parametres'->>'categorie') || ' AJOUTE ' || v_k, 'capacite_t', v_h->'parametres'->'capacite_t',
        'etat_base', 'ajoute', 'detail', 'Ressource ajoutee par hypothese', 'hypothetique', true, 'actif', true,
        'a_partir_de', v_h->'parametres'->>'a_partir_de');
    END LOOP;
    v_effets := v_effets || jsonb_build_object('id', v_h->>'id', 'type', 'ajout_ressource',
      'effet', (v_h->'parametres'->>'nombre') || ' ' || (v_h->'parametres'->>'categorie') || '(s) ajoute(s)');
  END LOOP;

  -- Hypotheses sur les ressources designees.
  FOR v_h IN SELECT h FROM jsonb_array_elements(hyps) h
              WHERE h->>'type' IN ('panne_camion', 'panne_engin', 'retrait_ressource', 'retard')
                 OR (h->>'type' = 'ajout_ressource' AND h->'parametres'->>'vehicle_id' IS NOT NULL) LOOP
    v_p := v_h->'parametres';
    IF v_p->>'vehicle_id' IS NOT NULL AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_liste) x WHERE x->>'id' = v_p->>'vehicle_id') THEN
      v_effet := 'Sans effet : ' || coalesce(v_p->>'immatriculation', 'vehicule') || ' absent des ressources du site dans la base';
    ELSE
      v_effet := CASE v_h->>'type'
        WHEN 'panne_camion' THEN 'Panne de ' || (v_p->>'immatriculation') || ' a partir de ' || (v_p->>'a_partir_de')
        WHEN 'panne_engin' THEN 'Panne de ' || (v_p->>'immatriculation') || ' a partir de ' || (v_p->>'a_partir_de')
        WHEN 'retrait_ressource' THEN 'Retrait de ' || (v_p->>'immatriculation') || coalesce(' a partir de ' || (v_p->>'a_partir_de'), '')
        WHEN 'retard' THEN 'Retard de ' || (v_p->>'duree_min') || ' min pour ' || coalesce(v_p->>'immatriculation', 'tous les camions')
        ELSE 'Ajout de ' || (v_p->>'immatriculation') END;
    END IF;
    v_effets := v_effets || jsonb_build_object('id', v_h->>'id', 'type', v_h->>'type', 'effet', v_effet);
  END LOOP;

  FOR v_x IN SELECT x FROM jsonb_array_elements(v_liste) x LOOP
    v_actif := (v_x->>'actif')::boolean;
    v_debut := greatest(v_t0, coalesce((v_x->>'a_partir_de')::timestamptz, v_t0));
    v_fin := v_tf;
    v_retard := 0;
    v_causes := CASE WHEN v_actif THEN '[]'::jsonb ELSE jsonb_build_array('Hors service dans la base : ' || coalesce(v_x->>'detail', v_x->>'etat_base')) END;
    FOR v_h IN SELECT h FROM jsonb_array_elements(hyps) h LOOP
      v_p := coalesce(v_h->'parametres', '{}'::jsonb);
      CONTINUE WHEN v_p->>'vehicle_id' IS DISTINCT FROM v_x->>'id' AND NOT (v_h->>'type' = 'retard' AND v_p->>'vehicle_id' IS NULL);
      CASE v_h->>'type'
        WHEN 'panne_camion', 'panne_engin' THEN
          v_fin := least(v_fin, greatest(v_t0, (v_p->>'a_partir_de')::timestamptz));
          v_causes := v_causes || to_jsonb('Panne (hypothese) a partir de ' || (v_p->>'a_partir_de'));
        WHEN 'retrait_ressource' THEN
          v_fin := least(v_fin, greatest(v_t0, coalesce((v_p->>'a_partir_de')::timestamptz, v_t0)));
          v_causes := v_causes || to_jsonb('Retire (hypothese)' || coalesce(' a partir de ' || (v_p->>'a_partir_de'), ''));
        WHEN 'ajout_ressource' THEN
          IF NOT v_actif THEN
            v_actif := true;
            v_debut := greatest(v_t0, coalesce((v_p->>'a_partir_de')::timestamptz, v_t0));
            v_causes := v_causes || to_jsonb('Remis en service (hypothese)'::text);
          END IF;
        WHEN 'retard' THEN
          IF v_x->>'categorie' = 'camion' THEN
            v_retard := v_retard + (v_p->>'duree_min')::numeric;
            v_causes := v_causes || to_jsonb('Retard de ' || (v_p->>'duree_min') || ' min (hypothese)');
          END IF;
        ELSE NULL;
      END CASE;
    END LOOP;
    v_dispo := CASE WHEN v_actif THEN greatest(0, round(public.simulation_minutes(v_debut, v_fin, v_fermes) - v_retard, 1)) ELSE 0 END;
    IF v_x->>'categorie' = 'camion' THEN
      v_rot := CASE WHEN v_c IS NOT NULL THEN floor(v_dispo / v_c) END;
      v_camions := v_camions || jsonb_build_object('id', v_x->>'id', 'immatriculation', v_x->>'immatriculation',
        'capacite_t', v_x->'capacite_t', 'etat_base', v_x->>'etat_base', 'hypothetique', (v_x->>'hypothetique')::boolean,
        'actif', v_actif, 'disponible_min', v_dispo, 'rotations', v_rot, 'causes', v_causes);
    ELSE
      v_rot := CASE WHEN v_l > 0 THEN floor(v_dispo / v_l) END;
      v_engins := v_engins || jsonb_build_object('id', v_x->>'id', 'immatriculation', v_x->>'immatriculation',
        'etat_base', v_x->>'etat_base', 'hypothetique', (v_x->>'hypothetique')::boolean,
        'actif', v_actif, 'disponible_min', v_dispo, 'chargements', v_rot, 'causes', v_causes);
    END IF;
  END LOOP;

  -- Totaux. Demande = rotations permises par les camions ; capacite de
  -- chargement = chargements permis par les engins (temps de chargement
  -- mesure) ; le minimum des deux est projete, l'excedent fait la file.
  SELECT coalesce(sum((c->>'rotations')::numeric), 0), coalesce(sum((c->>'disponible_min')::numeric), 0),
         count(*) FILTER (WHERE (c->>'disponible_min')::numeric = 0)
    INTO v_demande, v_minutes_camions, v_inactifs FROM jsonb_array_elements(v_camions) c;
  IF v_c IS NULL THEN v_demande := NULL; END IF;
  IF jsonb_array_length(v_engins) = 0 THEN
    v_cap := NULL; v_cap_evalue := false; v_cap_detail := 'Non evaluee : aucun engin de chargement au referentiel du site';
  ELSIF v_l IS NULL OR v_l <= 0 THEN
    v_cap := NULL; v_cap_evalue := false; v_cap_detail := 'Non evaluee : aucun temps de chargement mesure';
    v_nonest := v_nonest || to_jsonb('Capacite de chargement : aucun temps de chargement mesure (files non estimees)'::text);
  ELSE
    SELECT sum((e->>'chargements')::numeric) INTO v_cap FROM jsonb_array_elements(v_engins) e;
    v_cap_evalue := true;
    v_cap_detail := 'Mediane mesuree du chargement : ' || v_l || ' min par rotation';
  END IF;
  v_rotations := CASE WHEN v_demande IS NULL THEN NULL WHEN v_cap IS NULL THEN v_demande ELSE least(v_demande, v_cap) END;
  v_file := CASE WHEN v_demande IS NOT NULL AND v_cap IS NOT NULL THEN greatest(0, v_demande - v_cap) END;
  v_attente := CASE WHEN v_rotations > 0 AND v_file > 0 THEN round((v_minutes_camions - v_rotations * v_c) / v_rotations, 1)
                    WHEN v_file = 0 THEN 0 END;
  v_inactifs_eq := CASE WHEN v_rotations IS NOT NULL AND v_r > 0
                        THEN round(greatest(0, v_minutes_camions - v_rotations * v_c) / v_r, 1) END;
  v_ton := CASE WHEN v_rotations IS NOT NULL AND v_charge IS NOT NULL THEN round(v_rotations * v_charge, 1) END;
  IF v_rotations IS NOT NULL AND v_charge IS NULL THEN
    v_nonest := v_nonest || to_jsonb('Tonnage : aucune charge pesee sur l''historique (rotations seules projetees)'::text);
  END IF;
  SELECT round(sum((c->>'rotations')::numeric * (c->>'capacite_t')::numeric)
               * CASE WHEN v_demande > 0 THEN v_rotations / v_demande ELSE 0 END, 1)
    INTO v_ton_nom FROM jsonb_array_elements(v_camions) c WHERE v_rotations IS NOT NULL;

  -- Confiance : part des entrees mesurees et fiabilite du temps de cycle.
  v_entrees := jsonb_build_array(
    jsonb_build_object('entree', 'temps_cycle', 'mesuree', v_c_base IS NOT NULL, 'detail', v_c_src),
    jsonb_build_object('entree', 'chargement', 'mesuree', v_l IS NOT NULL AND v_l > 0, 'detail', v_cap_detail),
    jsonb_build_object('entree', 'charge_t', 'mesuree', v_charge IS NOT NULL,
      'detail', CASE WHEN v_charge IS NOT NULL THEN v_charge || ' t par rotation (' || (mes->'charge_t'->>'voyages_pesees') || ' voyages peses)'
                     ELSE 'aucune charge pesee' END));
  SELECT round(100.0 * count(*) FILTER (WHERE (e->>'mesuree')::boolean) / count(*), 0) INTO v_part FROM jsonb_array_elements(v_entrees) e;
  IF v_c_base IS NULL THEN
    v_conf := 'non_estimable'; v_motifs := v_motifs || to_jsonb('Temps de cycle non mesure'::text);
  ELSIF coalesce(v_c_n, 0) >= 20 AND coalesce(v_c_fiab, 0) >= 80 AND v_part = 100 THEN
    v_conf := 'elevee';
  ELSIF coalesce(v_c_n, 0) >= 5 AND coalesce(v_c_fiab, 0) >= 50 THEN
    v_conf := 'moyenne';
  ELSE
    v_conf := 'faible';
  END IF;
  IF v_c_base IS NOT NULL THEN
    v_motifs := v_motifs || to_jsonb(coalesce(v_c_n, 0) || ' rotations mesurees, fiabilite ' || coalesce(v_c_fiab::text, '?') || ' %');
  END IF;
  IF v_part < 100 THEN v_motifs := v_motifs || to_jsonb('Part des entrees mesurees : ' || v_part || ' %'); END IF;

  RETURN jsonb_build_object(
    'etiquette', 'SIMULATED',
    'fenetre', jsonb_build_object('debut', to_char(v_t0 AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
                                  'fin', to_char(v_tf AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'minutes', v_r),
    'destination', jsonb_build_object('id', v_dest_id, 'nom', v_dest_nom, 'changee', v_dest_change),
    'cycle', jsonb_build_object('mesure_min', v_c_base, 'supplement_min', v_sup, 'retenu_min', v_c, 'source', v_c_src,
                                'rotations_mesurees', v_c_n, 'fiabilite_pct', v_c_fiab,
                                'nature', CASE WHEN v_c IS NULL THEN 'non_estimable' WHEN v_sup > 0 THEN 'mesuree_plus_hypothese' ELSE 'mesuree' END),
    'chargement', jsonb_build_object('mesure_min', v_l, 'evaluee', v_cap_evalue, 'detail', v_cap_detail),
    'camions', v_camions,
    'engins', v_engins,
    'totaux', jsonb_build_object(
       'rotations', v_rotations, 'rotations_permises_camions', v_demande, 'capacite_chargement', v_cap,
       'file_rotations', v_file, 'attente_moyenne_min', v_attente,
       'camions_inactifs', v_inactifs, 'camions_inactifs_equivalents', v_inactifs_eq,
       'tonnage_t', v_ton, 'tonnage_capacite_nominale_t', v_ton_nom,
       'realise_voyages', v_realise_v, 'realise_t', v_realise_t,
       'total_voyages', CASE WHEN v_rotations IS NOT NULL THEN v_realise_v + v_rotations END,
       'total_t', CASE WHEN v_ton IS NOT NULL THEN v_realise_t + v_ton END),
    'objectif', jsonb_build_object('voyages_cible', v_obj_v, 'tonnes_cible', v_obj_t, 'modifie', v_obj_mod,
       'ecart_voyages', CASE WHEN v_obj_v IS NOT NULL AND v_rotations IS NOT NULL THEN v_realise_v + v_rotations - v_obj_v END,
       'ecart_t', CASE WHEN v_obj_t IS NOT NULL AND v_ton IS NOT NULL THEN round(v_realise_t + v_ton - v_obj_t, 1) END,
       'atteignable', CASE WHEN v_obj_v IS NOT NULL AND v_rotations IS NOT NULL THEN v_realise_v + v_rotations >= v_obj_v
                           WHEN v_obj_t IS NOT NULL AND v_ton IS NOT NULL THEN v_realise_t + v_ton >= v_obj_t END),
    'hypotheses_appliquees', v_effets,
    'non_estimables', v_nonest,
    'entrees', v_entrees,
    'confiance', jsonb_build_object('niveau', v_conf, 'part_mesuree_pct', v_part, 'motifs', v_motifs,
       'regle', 'elevee : 20 rotations mesurees et fiabilite 80 % et toutes entrees mesurees ; moyenne : 5 rotations et 50 % ; sinon faible ; sans temps de cycle mesure : non estimable'),
    'formules', jsonb_build_object(
       'rotations_camion', 'plancher(minutes disponibles / temps de cycle retenu) ; minutes disponibles = fenetre restante - fermetures - retards',
       'capacite_chargement', 'somme par engin de plancher(minutes disponibles / temps de chargement mesure)',
       'rotations', 'minimum(rotations permises par les camions, capacite de chargement evaluee)',
       'attente_moyenne', '(minutes camions disponibles - rotations x cycle) / rotations, quand le chargement limite',
       'camions_inactifs_equivalents', '(minutes camions disponibles - rotations x cycle) / minutes de la fenetre',
       'tonnage', 'rotations x charge moyenne pesee'));
END;
$$;
REVOKE ALL ON FUNCTION public.simulation_projeter(jsonb, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.simulation_projeter(jsonb, jsonb) TO authenticated, service_role;

-- Reaffectations proposees (niveau 3, PROPOSITION) : voyages ouverts du
-- camion ou de l'engin perdu ; remplacant pris dans les alternatives
-- classees de la recommandation D-163, sinon parmi les camions disponibles
-- les moins charges. Rien n'est applique.
CREATE OR REPLACE FUNCTION public.simulation_propositions(p_base jsonb, p_hypotheses jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  hyps jsonb := coalesce(p_hypotheses, '[]'::jsonb);
  v_perdus text[] := '{}';
  v_engins_perdus text[] := '{}';
  v_pris text[] := '{}';
  v_pris_ch text[] := '{}';
  v_h jsonb;
  v_v jsonb;
  v_reco jsonb;
  v_alt jsonb;
  v_cand jsonb;
  v_expl jsonb;
  v_motif text;
  v_props jsonb := '[]'::jsonb;
  v_vus text[] := '{}';
  v_ligne record;
  v_application text := 'Decision du dispatcher dans Dispatch > Affectations (decider_affectation ou affecter_voyage, controles inchanges). Aucune application automatique (niveau 4 interdit, D-150).';
BEGIN
  FOR v_h IN SELECT h FROM jsonb_array_elements(hyps) h
              WHERE h->>'type' IN ('panne_camion', 'panne_engin', 'retrait_ressource') LOOP
    IF v_h->>'type' = 'panne_engin' OR (v_h->>'type' = 'retrait_ressource' AND v_h->'parametres'->>'categorie' = 'engin') THEN
      v_engins_perdus := v_engins_perdus || (v_h->'parametres'->>'vehicle_id');
    ELSE
      v_perdus := v_perdus || (v_h->'parametres'->>'vehicle_id');
    END IF;
  END LOOP;
  IF cardinality(v_perdus) = 0 AND cardinality(v_engins_perdus) = 0 THEN
    RETURN '[]'::jsonb;
  END IF;

  -- Voyages ouverts portant un camion perdu, puis recommandations le designant.
  FOR v_ligne IN
    SELECT q.x, q.ref, q.ord FROM (
      SELECT jsonb_build_object('trip_id', v->>'id', 'reference', v->>'reference', 'etat', v->>'etat',
               'camion_id', v->>'vehicle_id', 'camion', v->>'camion', 'engin_id', v->>'loader_vehicle_id', 'engin', v->>'engin', 'origine', 'voyage') AS x,
             v->>'reference' AS ref, 1 AS ord
        FROM jsonb_array_elements(coalesce(p_base->'voyages', '[]'::jsonb)) v
       WHERE v->>'etat' IN ('DRAFT', 'PLANNED', 'ASSIGNED')
         AND (v->>'vehicle_id' = ANY (v_perdus) OR v->>'loader_vehicle_id' = ANY (v_engins_perdus))
      UNION ALL
      SELECT jsonb_build_object('trip_id', r->>'trip_id', 'reference', r->>'reference', 'etat', 'recommande',
               'camion_id', r->>'camion_id', 'camion', r->>'camion', 'engin_id', r->>'engin_id', 'engin', r->>'engin', 'origine', 'recommandation'),
             r->>'reference', 2
        FROM jsonb_array_elements(coalesce(p_base->'recommandations', '[]'::jsonb)) r
       WHERE r->>'camion_id' = ANY (v_perdus) OR r->>'engin_id' = ANY (v_engins_perdus)) q
     ORDER BY q.ref, q.ord, q.x->>'trip_id'
  LOOP
    v_v := v_ligne.x;
    CONTINUE WHEN v_v->>'trip_id' = ANY (v_vus);
    v_vus := v_vus || (v_v->>'trip_id');
    v_expl := '[]'::jsonb;
    v_cand := NULL;

    IF v_v->>'camion_id' = ANY (v_perdus) THEN
      v_motif := 'Camion ' || coalesce(v_v->>'camion', '?') || ' perdu (hypothese de panne ou de retrait)';
      SELECT r INTO v_reco FROM jsonb_array_elements(coalesce(p_base->'recommandations', '[]'::jsonb)) r WHERE r->>'trip_id' = v_v->>'trip_id';
      -- 1. Alternatives classees de la recommandation D-163.
      IF v_reco IS NOT NULL THEN
        SELECT a INTO v_alt FROM jsonb_array_elements(coalesce(v_reco->'alternatives', '[]'::jsonb)) WITH ORDINALITY AS l(a, o)
         WHERE NOT (a->>'camion_id' = ANY (v_perdus)) AND NOT (a->>'camion_id' = ANY (v_pris))
           AND NOT (coalesce(a->>'chauffeur_id', '') = ANY (v_pris_ch))
         ORDER BY o LIMIT 1;
        IF v_alt IS NOT NULL THEN
          v_cand := jsonb_build_object('camion_id', v_alt->>'camion_id', 'camion', v_alt->>'camion',
                      'chauffeur_id', v_alt->>'chauffeur_id', 'chauffeur', v_alt->>'chauffeur');
          v_expl := v_expl || to_jsonb('Alternative classee de la recommandation serveur (score ' || coalesce(v_alt->>'score', '?') || ', criteres et contraintes D-163)');
        END IF;
      END IF;
      -- 2. Sinon : camion disponible le moins charge sur le shift.
      IF v_cand IS NULL THEN
        SELECT jsonb_build_object('camion_id', c->>'id', 'camion', c->>'immatriculation', 'chauffeur_id', NULL, 'chauffeur', NULL,
                 'voyages_shift', c->'voyages_shift', 'capacite_t', c->'capacite_t') INTO v_cand
          FROM jsonb_array_elements(coalesce(p_base->'camions', '[]'::jsonb)) c
         WHERE c->>'etat' = 'disponible' AND NOT (c->>'id' = ANY (v_perdus)) AND NOT (c->>'id' = ANY (v_pris))
         ORDER BY coalesce((c->>'voyages_shift')::integer, 0), (c->>'capacite_t')::numeric DESC NULLS LAST, c->>'immatriculation', c->>'id'
         LIMIT 1;
        IF v_cand IS NOT NULL THEN
          v_expl := v_expl || to_jsonb('Camion disponible dans la base, ' || coalesce(v_cand->>'voyages_shift', '0') || ' voyage(s) sur le shift, '
                                       || coalesce(v_cand->>'capacite_t', '?') || ' t ; chauffeur a choisir (controles de decider_affectation)');
        END IF;
      END IF;
      IF v_cand IS NOT NULL THEN
        v_pris := v_pris || (v_cand->>'camion_id');
        IF v_cand->>'chauffeur_id' IS NOT NULL THEN v_pris_ch := v_pris_ch || (v_cand->>'chauffeur_id'); END IF;
      END IF;
    ELSE
      v_motif := 'Engin ' || coalesce(v_v->>'engin', '?') || ' perdu (hypothese de panne ou de retrait)';
    END IF;

    -- Engin de chargement : remplace s'il est perdu (file la plus courte).
    IF v_v->>'engin_id' = ANY (v_engins_perdus) THEN
      SELECT coalesce(v_cand, '{}'::jsonb) || jsonb_build_object('engin_id', e->>'id', 'engin', e->>'immatriculation') INTO v_cand
        FROM jsonb_array_elements(coalesce(p_base->'engins', '[]'::jsonb)) e
       WHERE e->>'etat' = 'disponible' AND NOT (e->>'id' = ANY (v_engins_perdus))
       ORDER BY coalesce((e->>'file')::integer, 0), e->>'immatriculation', e->>'id' LIMIT 1;
      IF v_cand ? 'engin_id' THEN
        v_expl := v_expl || to_jsonb('Engin de remplacement disponible, file la plus courte dans la base'::text);
      END IF;
    END IF;

    v_props := v_props || jsonb_build_object(
      'trip_id', v_v->>'trip_id', 'reference', v_v->>'reference', 'etat', v_v->>'etat', 'origine', v_v->>'origine',
      'motif', v_motif,
      'actuel', jsonb_build_object('camion_id', v_v->>'camion_id', 'camion', v_v->>'camion', 'engin_id', v_v->>'engin_id', 'engin', v_v->>'engin'),
      'propose', v_cand,
      'explication', CASE WHEN v_cand IS NULL THEN jsonb_build_array('Aucune ressource de remplacement disponible dans la base') ELSE v_expl END,
      'application', v_application);
  END LOOP;
  RETURN v_props;
END;
$$;
REVOKE ALL ON FUNCTION public.simulation_propositions(jsonb, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.simulation_propositions(jsonb, jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.simulation_calculer(p_base jsonb, p_hypotheses jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  v_ref jsonb := public.simulation_projeter(p_base, '[]'::jsonb);
  v_sc jsonb := public.simulation_projeter(p_base, p_hypotheses);
  d text;
  v_ecarts jsonb := '{}'::jsonb;
BEGIN
  FOREACH d IN ARRAY ARRAY['rotations', 'tonnage_t', 'file_rotations', 'camions_inactifs', 'camions_inactifs_equivalents', 'total_voyages', 'total_t'] LOOP
    v_ecarts := v_ecarts || jsonb_build_object(d,
      CASE WHEN v_sc->'totaux'->>d IS NOT NULL AND v_ref->'totaux'->>d IS NOT NULL
           THEN round((v_sc->'totaux'->>d)::numeric - (v_ref->'totaux'->>d)::numeric, 1) END);
  END LOOP;
  RETURN jsonb_build_object(
    'etiquette', 'SIMULATED',
    'avertissement', 'SIMULATION : aucune donnee reelle n''est modifiee ; projection a partir des mesures, jamais un indicateur reel.',
    'niveau_cdc', 3, 'mode', 'proposition', 'decision', 'humaine',
    'reference', v_ref, 'scenario', v_sc, 'ecarts', v_ecarts,
    'propositions', public.simulation_propositions(p_base, p_hypotheses));
END;
$$;
REVOKE ALL ON FUNCTION public.simulation_calculer(jsonb, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.simulation_calculer(jsonb, jsonb) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 6. Lancement et rejeu
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.lancer_simulation(p_scenario uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  s public.simulation_scenarios;
  v_base jsonb;
  v_hyps jsonb;
  v_res jsonb;
  v_num integer;
  v_id uuid;
BEGIN
  SELECT * INTO s FROM public.simulation_scenarios WHERE id = p_scenario FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Scenario introuvable' USING ERRCODE = 'P0002'; END IF;
  PERFORM public.simulation_exiger(s.site_id);

  v_base := public.simulation_capturer_base(s.id);
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', h.id, 'type', h.type, 'parametres', h.parametres) ORDER BY h.cree_le, h.id), '[]'::jsonb)
    INTO v_hyps FROM public.simulation_hypotheses h WHERE h.scenario_id = s.id AND h.retiree_le IS NULL;
  v_res := public.simulation_calculer(v_base, v_hyps);
  SELECT coalesce(max(r.numero), 0) + 1 INTO v_num FROM public.simulation_resultats r WHERE r.scenario_id = s.id;

  INSERT INTO public.simulation_resultats (scenario_id, numero, lance_par, base, hypotheses, resultat, empreinte,
                                           rotations, tonnage_t, confiance, part_mesuree_pct)
  VALUES (s.id, v_num, auth.uid(), v_base, v_hyps, v_res, md5((v_base - 'capture_le')::text || v_hyps::text),
          (v_res->'scenario'->'totaux'->>'rotations')::numeric, (v_res->'scenario'->'totaux'->>'tonnage_t')::numeric,
          v_res->'scenario'->'confiance'->>'niveau', (v_res->'scenario'->'confiance'->>'part_mesuree_pct')::numeric)
  RETURNING id INTO v_id;
  RETURN jsonb_build_object('resultat_id', v_id, 'numero', v_num, 'resultat', v_res);
END;
$$;
REVOKE ALL ON FUNCTION public.lancer_simulation(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.lancer_simulation(uuid) TO authenticated;

-- Rejeu : recalcule a partir de la base et des hypotheses stockees ; un
-- resultat identique prouve le determinisme. Lecture seule.
CREATE OR REPLACE FUNCTION public.rejouer_simulation(p_resultat uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r public.simulation_resultats;
  v_site uuid;
  v_res jsonb;
BEGIN
  SELECT * INTO r FROM public.simulation_resultats WHERE id = p_resultat;
  IF NOT FOUND THEN RAISE EXCEPTION 'Resultat introuvable' USING ERRCODE = 'P0002'; END IF;
  SELECT s.site_id INTO v_site FROM public.simulation_scenarios s WHERE s.id = r.scenario_id;
  PERFORM public.simulation_exiger(v_site);
  v_res := public.simulation_calculer(r.base, r.hypotheses);
  RETURN jsonb_build_object('resultat_id', r.id, 'identique', v_res = r.resultat, 'resultat', v_res);
END;
$$;
REVOKE ALL ON FUNCTION public.rejouer_simulation(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rejouer_simulation(uuid) TO authenticated;

COMMENT ON TABLE public.simulation_scenarios IS 'D-165 : scenarios de simulation (base = shift ou journee d''un site a un instant). Jamais supprimes.';
COMMENT ON TABLE public.simulation_hypotheses IS 'D-165 : hypotheses typees d''un scenario ; retrait motive, jamais supprimees.';
COMMENT ON TABLE public.simulation_resultats IS 'D-165 : resultats SIMULATED immuables (base capturee, hypotheses, resultat, empreinte), rejouables et comparables.';
COMMENT ON FUNCTION public.lancer_simulation(uuid) IS 'D-165 : capture la base reelle (lecture seule), applique les hypotheses actives, stocke le resultat SIMULATED. Aucune ecriture operationnelle.';
