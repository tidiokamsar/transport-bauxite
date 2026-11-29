/*
  # Previsions et optimisation (D-244)

  Declencheur leve par le proprietaire le 2026-11-29 (« prevoir tout »).
  Specification : docs/specs/SIGTB_PREVISIONS_OPTIMISATION.md. Additive et
  idempotente. Aucune fonction existante n'est redefinie.

  Principes :
  - chaque prevision ne se calcule que si l'historique reel suffit (seuils
    parametrables) ; sinon « donnees insuffisantes (N sur M requis) » ;
  - les donnees d'exemple (identifiants `dec0de00-`, references `DEMO-`) sont
    exclues ; le mode « exemple » les lit seules, etiquete EXEMPLE ;
  - formules simples et expliquees (moyenne mobile, quantiles, tendance par
    moindres carres, taux par 1000 km, intervalle saisi) ;
  - aucune ecriture metier : propositions seulement. La proposition optimisee
    du dispatch n'est appliquee que par un humain, via `affecter_voyage` puis
    `decider_affectation` (controles inchanges), et journalisee.

  1. `previsions_parametres` + journal, `definir_parametre_prevision`.
  2. `intervalles_entretien` (append-only, par engin ou par type) +
     `v_intervalles_entretien`, `definir_intervalle_entretien` (aucun
     intervalle par defaut : rien n'est invente).
  3. Fonctions de lecture : `prevision_production`, `prevision_temps_cycle`,
     `prevision_maintenance`, `prevision_carburant`.
  4. Dispatch : `proposer_dispatch_optimise`, `accepter_proposition_optimisee`,
     `ecarter_proposition_optimisee`, journal `propositions_optimisees`.
*/

-- ---------------------------------------------------------------------------
-- 0. Outils communs
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.prevision_exemple(p_ids uuid[], p_reference text DEFAULT NULL)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT EXISTS (SELECT 1 FROM unnest(coalesce(p_ids, '{}'::uuid[])) i WHERE i::text LIKE 'dec0de00-%')
      OR coalesce(p_reference, '') LIKE 'DEMO-%';
$$;
COMMENT ON FUNCTION public.prevision_exemple(uuid[], text) IS
  'D-244 : vrai si l''un des identifiants porte le prefixe des donnees d''exemple (dec0de00-) ou si la reference commence par DEMO-.';

CREATE OR REPLACE FUNCTION public.prevision_mode(p_mode text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
BEGIN
  IF coalesce(p_mode, 'reel') NOT IN ('reel', 'exemple') THEN
    RAISE EXCEPTION 'Mode inconnu : % (reel ou exemple)', p_mode USING ERRCODE = '22023';
  END IF;
  RETURN coalesce(p_mode, 'reel');
END;
$$;

-- Mode reel : lignes non exemple ; mode exemple : lignes d'exemple seules.
CREATE OR REPLACE FUNCTION public.prevision_retenue(p_mode text, p_exemple boolean)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN p_mode = 'exemple' THEN coalesce(p_exemple, false) ELSE NOT coalesce(p_exemple, false) END;
$$;

-- ---------------------------------------------------------------------------
-- 1. Parametres (seuils, fenetres, poids) et journal
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.previsions_parametres (
  code text PRIMARY KEY,
  groupe text NOT NULL CHECK (groupe IN ('production', 'cycle', 'maintenance', 'carburant', 'dispatch', 'fiabilite')),
  libelle text NOT NULL,
  unite text NOT NULL,
  valeur numeric NOT NULL CHECK (valeur >= 0),
  minimum numeric NOT NULL DEFAULT 0,
  maximum numeric NOT NULL,
  entier boolean NOT NULL DEFAULT true,
  a_confirmer boolean NOT NULL DEFAULT true,
  description text NOT NULL,
  modifie_par uuid REFERENCES auth.users(id),
  modifie_le timestamptz NOT NULL DEFAULT now(),
  CHECK (minimum <= maximum)
);
ALTER TABLE public.previsions_parametres ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.previsions_parametres FROM anon, authenticated;
GRANT SELECT ON public.previsions_parametres TO authenticated;
GRANT ALL ON public.previsions_parametres TO service_role;
DROP POLICY IF EXISTS lecture ON public.previsions_parametres;
CREATE POLICY lecture ON public.previsions_parametres FOR SELECT TO authenticated
  USING (auth.uid() IS NOT NULL);

-- Valeurs proposees, marquees « a confirmer » par le proprietaire. Rejouable :
-- une valeur deja saisie n'est jamais ecrasee.
INSERT INTO public.previsions_parametres (code, groupe, libelle, unite, valeur, minimum, maximum, entier, description) VALUES
  ('production_fenetre_jours', 'production', 'Historique lu pour la production', 'jours', 28, 7, 365, true,
   'Jours calendaires precedant aujourd''hui lus pour la moyenne mobile (aujourd''hui exclu).'),
  ('production_seuil_jours', 'production', 'Jours d''exploitation requis (production)', 'jours', 14, 1, 365, true,
   'Nombre minimal de jours avec au moins une livraison reelle, par shift, pour publier la prevision.'),
  ('cycle_fenetre_jours', 'cycle', 'Historique lu pour les temps de cycle', 'jours', 28, 7, 365, true,
   'Jours precedant aujourd''hui lus dans cycle_mesures (D-231).'),
  ('cycle_seuil_rotations', 'cycle', 'Rotations mesurees requises par trajet et heure', 'rotations', 10, 1, 1000, true,
   'Nombre minimal de cycles mesures (arrivee au chargement a arrivee suivante) par trajet et heure d''arrivee.'),
  ('maintenance_fenetre_jours', 'maintenance', 'Historique lu pour le rythme d''usage', 'jours', 28, 7, 365, true,
   'Fenetre du rythme km/jour et heures/jour servant a dater l''echeance.'),
  ('maintenance_seuil_jours', 'maintenance', 'Ecart minimal entre premier et dernier releve', 'jours', 7, 1, 365, true,
   'En deca, le rythme d''usage n''est pas calcule et l''echeance n''est pas datee.'),
  ('maintenance_alerte_pourcent', 'maintenance', 'Part de l''intervalle consommee declenchant « a planifier »', '%', 90, 1, 100, true,
   'Au-dela, l''engin est signale « a planifier » ; a 100 % et plus, « depassee ».'),
  ('pannes_fenetre_jours', 'maintenance', 'Historique lu pour le taux de panne', 'jours', 180, 30, 730, true,
   'Immobilisations de cause panne declarees dans la fenetre.'),
  ('pannes_seuil_km', 'maintenance', 'Kilometres requis pour un taux de panne', 'km', 5000, 100, 1000000, true,
   'Kilometres parcourus (releves valides) dans la fenetre, par engin, pour publier un taux par 1000 km.'),
  ('pannes_facteur_risque', 'maintenance', 'Facteur de risque par rapport a la flotte', 'x', 1.5, 1, 10, false,
   'Un engin est « a risque » si son taux depasse ce facteur fois le taux de la flotte (engins au seuil).'),
  ('carburant_fenetre_jours', 'carburant', 'Historique lu pour le carburant', 'jours', 28, 7, 365, true,
   'Mouvements valides du registre carburant lus pour le rythme de sortie et la consommation.'),
  ('carburant_seuil_jours', 'carburant', 'Jours de sortie requis par cuve', 'jours', 14, 1, 365, true,
   'Nombre minimal de jours avec une sortie (distribution ou transfert) pour dater l''epuisement d''une cuve.'),
  ('carburant_seuil_pleins', 'carburant', 'Pleins requis par engin', 'pleins', 4, 1, 1000, true,
   'Nombre minimal de distributions valides a l''engin pour publier sa consommation.'),
  ('carburant_seuil_km', 'carburant', 'Kilometres requis pour un L/100 km', 'km', 500, 10, 1000000, true,
   'Kilometres parcourus (releves valides) dans la fenetre pour publier des L/100 km.'),
  ('carburant_seuil_heures', 'carburant', 'Heures requises pour un L/h', 'h', 20, 1, 100000, true,
   'Heures de marche pointees dans la fenetre pour publier des L/h.'),
  ('dispatch_poids_attente', 'dispatch', 'Poids de l''attente (approche du chargement)', 'poids', 60, 0, 100, true,
   'Part du cout liee a la distance d''approche du point de chargement ; inconnue = comptee comme la plus longue.'),
  ('dispatch_poids_equilibre', 'dispatch', 'Poids de l''equilibre des camions', 'poids', 40, 0, 100, true,
   'Part du cout liee aux voyages deja planifies du camion sur le shift.'),
  ('fiabilite_cv_elevee', 'fiabilite', 'Dispersion maximale pour une fiabilite elevee', 'coefficient', 0.25, 0, 5, false,
   'Coefficient de variation (ecart type / moyenne) maximal, avec deux fois le seuil d''observations.'),
  ('fiabilite_cv_moyenne', 'fiabilite', 'Dispersion maximale pour une fiabilite moyenne', 'coefficient', 0.5, 0, 5, false,
   'Au-dela : fiabilite faible (la prevision reste affichee, avec son intervalle).')
ON CONFLICT (code) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.previsions_parametres_journal (
  id bigserial PRIMARY KEY,
  code text NOT NULL REFERENCES public.previsions_parametres(code),
  avant numeric,
  apres numeric NOT NULL,
  motif text NOT NULL,
  auteur uuid REFERENCES auth.users(id),
  cree_le timestamptz NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION public.previsions_refuser_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'Journal append-only (D-244) : aucune modification ni suppression' USING ERRCODE = '42501';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.previsions_refuser_mutation() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS previsions_parametres_journal_immuable ON public.previsions_parametres_journal;
CREATE TRIGGER previsions_parametres_journal_immuable BEFORE UPDATE OR DELETE ON public.previsions_parametres_journal
  FOR EACH ROW EXECUTE FUNCTION public.previsions_refuser_mutation();
ALTER TABLE public.previsions_parametres_journal ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.previsions_parametres_journal FROM anon, authenticated;
GRANT SELECT ON public.previsions_parametres_journal TO authenticated;
GRANT ALL ON public.previsions_parametres_journal TO service_role;
GRANT USAGE ON SEQUENCE public.previsions_parametres_journal_id_seq TO service_role;
DROP POLICY IF EXISTS lecture ON public.previsions_parametres_journal;
CREATE POLICY lecture ON public.previsions_parametres_journal FOR SELECT TO authenticated
  USING (public.is_admin() OR public.has_module_view('settings'));

CREATE OR REPLACE FUNCTION public.prevision_param(p_code text)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p.valeur FROM public.previsions_parametres p WHERE p.code = p_code;
$$;
REVOKE ALL ON FUNCTION public.prevision_param(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prevision_param(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.definir_parametre_prevision(p_code text, p_valeur numeric, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p public.previsions_parametres;
BEGIN
  IF NOT (public.is_admin() OR public.has_module_write('settings')) THEN
    RAISE EXCEPTION 'Droit d''administration ou de parametrage requis' USING ERRCODE = '42501';
  END IF;
  IF char_length(btrim(coalesce(p_motif, ''))) < 5 THEN
    RAISE EXCEPTION 'Motif de 5 caracteres au moins' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO p FROM public.previsions_parametres WHERE code = p_code FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Parametre inconnu : %', p_code USING ERRCODE = 'P0002';
  END IF;
  IF p_valeur IS NULL OR p_valeur < p.minimum OR p_valeur > p.maximum
     OR (p.entier AND p_valeur <> trunc(p_valeur)) THEN
    RAISE EXCEPTION 'Valeur hors limites pour % (de % a %)', p_code, p.minimum,
      p.maximum || CASE WHEN p.entier THEN ', entier' ELSE '' END USING ERRCODE = '22023';
  END IF;
  UPDATE public.previsions_parametres
     SET valeur = p_valeur, a_confirmer = false, modifie_par = auth.uid(), modifie_le = now()
   WHERE code = p_code;
  INSERT INTO public.previsions_parametres_journal (code, avant, apres, motif, auteur)
  VALUES (p_code, p.valeur, p_valeur, btrim(p_motif), auth.uid());
END;
$$;
REVOKE ALL ON FUNCTION public.definir_parametre_prevision(text, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_parametre_prevision(text, numeric, text) TO authenticated;

-- Fiabilite : insuffisante sous le seuil ; elevee avec deux fois le seuil et
-- une dispersion faible ; moyenne ; faible.
CREATE OR REPLACE FUNCTION public.prevision_fiabilite(p_n numeric, p_seuil numeric, p_cv numeric)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT CASE WHEN coalesce(p_n, 0) < p_seuil THEN 'insuffisante'
              WHEN p_n >= 2 * p_seuil AND p_cv IS NOT NULL AND p_cv <= public.prevision_param('fiabilite_cv_elevee') THEN 'elevee'
              WHEN p_cv IS NOT NULL AND p_cv <= public.prevision_param('fiabilite_cv_moyenne') THEN 'moyenne'
              ELSE 'faible' END;
$$;
REVOKE ALL ON FUNCTION public.prevision_fiabilite(numeric, numeric, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prevision_fiabilite(numeric, numeric, numeric) TO authenticated;

-- Enveloppe commune (CDC 8) : periode, source, heure, seuil, etiquette.
CREATE OR REPLACE FUNCTION public.prevision_enveloppe(
  p_code text, p_libelle text, p_mode text, p_debut date, p_fin date, p_source text,
  p_requis numeric, p_observe numeric, p_unite text, p_lignes jsonb, p_limites text[])
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'code', p_code, 'libelle', p_libelle, 'mode', p_mode,
    'etiquette', CASE WHEN p_mode = 'exemple' THEN 'EXEMPLE' ELSE 'REEL' END,
    'periode', jsonb_build_object('debut', p_debut, 'fin', p_fin),
    'source', p_source, 'calcule_le', now(),
    'seuil', jsonb_build_object('requis', p_requis, 'observe', coalesce(p_observe, 0), 'unite', p_unite,
                                'atteint', coalesce(p_observe, 0) >= p_requis),
    'message', CASE WHEN coalesce(p_observe, 0) >= p_requis THEN NULL
                    ELSE 'Donnees insuffisantes (' || coalesce(p_observe, 0) || ' ' || p_unite || ' sur ' || p_requis || ' requis)' END,
    'decision', 'humaine', 'ecriture_metier', false,
    'lignes', coalesce(p_lignes, '[]'::jsonb), 'limites', to_jsonb(coalesce(p_limites, '{}'::text[])));
$$;
REVOKE ALL ON FUNCTION public.prevision_enveloppe(text, text, text, date, date, text, numeric, numeric, text, jsonb, text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prevision_enveloppe(text, text, text, date, date, text, numeric, numeric, text, jsonb, text[]) TO authenticated;

CREATE OR REPLACE FUNCTION public.prevision_message(p_observe numeric, p_requis numeric, p_unite text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN coalesce(p_observe, 0) >= p_requis THEN NULL
              ELSE 'Donnees insuffisantes (' || coalesce(p_observe, 0) || ' ' || p_unite || ' sur ' || p_requis || ' requis)' END;
$$;

-- ---------------------------------------------------------------------------
-- 2. Intervalles d'entretien (saisis par l'administrateur, aucun par defaut)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.intervalles_entretien (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  vehicle_id uuid REFERENCES public.vehicles(id),
  vehicle_type text,
  intervalle_km numeric CHECK (intervalle_km IS NULL OR intervalle_km > 0),
  intervalle_heures numeric CHECK (intervalle_heures IS NULL OR intervalle_heures > 0),
  actif boolean NOT NULL DEFAULT true,
  motif text NOT NULL CHECK (char_length(btrim(motif)) >= 5),
  cree_par uuid REFERENCES auth.users(id),
  cree_le timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK ((vehicle_id IS NULL) <> (vehicle_type IS NULL)),
  CHECK (NOT actif OR intervalle_km IS NOT NULL OR intervalle_heures IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS idx_intervalles_entretien_cible
  ON public.intervalles_entretien (vehicle_id, vehicle_type, cree_le DESC);
DROP TRIGGER IF EXISTS intervalles_entretien_immuable ON public.intervalles_entretien;
CREATE TRIGGER intervalles_entretien_immuable BEFORE UPDATE OR DELETE ON public.intervalles_entretien
  FOR EACH ROW EXECUTE FUNCTION public.previsions_refuser_mutation();
ALTER TABLE public.intervalles_entretien ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.intervalles_entretien FROM anon, authenticated;
GRANT SELECT ON public.intervalles_entretien TO authenticated;
GRANT ALL ON public.intervalles_entretien TO service_role;
DROP POLICY IF EXISTS lecture ON public.intervalles_entretien;
CREATE POLICY lecture ON public.intervalles_entretien FOR SELECT TO authenticated
  USING ((public.has_module_view('maintenance') OR public.has_module_view('vehicles') OR public.has_module_view('settings') OR public.is_admin())
         AND (vehicle_id IS NULL OR public.vehicule_permis(vehicle_id)));

-- Derniere version par cible (engin ou type d'engin).
CREATE OR REPLACE VIEW public.v_intervalles_entretien WITH (security_invoker = true) AS
SELECT DISTINCT ON (coalesce(i.vehicle_id::text, 'type:' || i.vehicle_type))
       i.id, i.vehicle_id, i.vehicle_type, i.intervalle_km, i.intervalle_heures, i.actif, i.motif, i.cree_par, i.cree_le
  FROM public.intervalles_entretien i
 ORDER BY coalesce(i.vehicle_id::text, 'type:' || i.vehicle_type), i.cree_le DESC, i.id DESC;
GRANT SELECT ON public.v_intervalles_entretien TO authenticated;

CREATE OR REPLACE FUNCTION public.definir_intervalle_entretien(
  p_vehicle uuid, p_type text, p_km numeric, p_heures numeric, p_actif boolean, p_motif text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid; v_type text := nullif(btrim(coalesce(p_type, '')), '');
BEGIN
  IF NOT (public.is_admin() OR public.has_module_write('settings')) THEN
    RAISE EXCEPTION 'Droit d''administration ou de parametrage requis' USING ERRCODE = '42501';
  END IF;
  IF (p_vehicle IS NULL) = (v_type IS NULL) THEN
    RAISE EXCEPTION 'Indiquer un engin ou un type d''engin, pas les deux' USING ERRCODE = '22023';
  END IF;
  IF p_vehicle IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = p_vehicle) THEN
    RAISE EXCEPTION 'Engin inconnu' USING ERRCODE = 'P0002';
  END IF;
  IF p_vehicle IS NOT NULL AND NOT public.vehicule_permis(p_vehicle) THEN
    RAISE EXCEPTION 'Engin hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF v_type IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.vehicles v WHERE v.vehicle_type::text = v_type) THEN
    RAISE EXCEPTION 'Type d''engin sans engin enregistre : %', p_type USING ERRCODE = '22023';
  END IF;
  IF coalesce(p_actif, true) AND p_km IS NULL AND p_heures IS NULL THEN
    RAISE EXCEPTION 'Intervalle en km ou en heures requis' USING ERRCODE = '22023';
  END IF;
  IF char_length(btrim(coalesce(p_motif, ''))) < 5 THEN
    RAISE EXCEPTION 'Motif de 5 caracteres au moins (source de l''intervalle : constructeur, contrat Neemba...)' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.intervalles_entretien (vehicle_id, vehicle_type, intervalle_km, intervalle_heures, actif, motif, cree_par)
  VALUES (p_vehicle, v_type, p_km, p_heures, coalesce(p_actif, true), btrim(p_motif), auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE ALL ON FUNCTION public.definir_intervalle_entretien(uuid, text, numeric, numeric, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_intervalle_entretien(uuid, text, numeric, numeric, boolean, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 3a. Production : tonnes et voyages par jour et par shift sur 7 jours
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.prevision_production(p_site uuid DEFAULT NULL, p_mode text DEFAULT 'reel')
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_mode text := public.prevision_mode(p_mode);
  v_fen integer := public.prevision_param('production_fenetre_jours')::integer;
  v_seuil integer := public.prevision_param('production_seuil_jours')::integer;
  v_debut date := current_date - v_fen;
  v_fin date := current_date - 1;
  v_observe integer;
  v_lignes jsonb;
BEGIN
  IF NOT (public.has_module_view('trips') OR public.has_module_view('planning') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit de lecture des voyages ou du planning requis' USING ERRCODE = '42501';
  END IF;
  IF p_site IS NOT NULL AND NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
  END IF;

  WITH t AS (
    SELECT t.planned_date AS jour, t.shift_id,
           coalesce(tv.tonnes_retenues, tv.tonnes_provisoires) AS tonnes,
           tv.tonnes_retenues IS NULL AND tv.tonnes_provisoires IS NOT NULL AS provisoire
      FROM public.trips t
      LEFT JOIN public.v_tonnage_voyages tv ON tv.trip_id = t.id
     WHERE t.planned_date BETWEEN v_debut AND v_fin
       AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
       AND (p_site IS NULL OR t.departure_site_id = p_site)
       AND public.site_permis(t.departure_site_id)
       AND public.prevision_retenue(v_mode, public.prevision_exemple(
             ARRAY[t.id, t.vehicle_id, t.driver_id, t.departure_site_id, t.arrival_site_id], t.reference))
  ), j AS (
    SELECT t.jour, t.shift_id, count(*)::numeric AS voyages, sum(t.tonnes) AS tonnes,
           count(*) FILTER (WHERE t.tonnes IS NULL) AS sans_poids, count(*) FILTER (WHERE t.provisoire) AS provisoires
      FROM t GROUP BY t.jour, t.shift_id
  ), tous AS (
    SELECT j.jour, NULL::uuid AS shift_id, sum(j.voyages) AS voyages, sum(j.tonnes) AS tonnes,
           sum(j.sans_poids) AS sans_poids, sum(j.provisoires) AS provisoires
      FROM j GROUP BY j.jour
  ), u AS (
    SELECT j.*, false AS total FROM j UNION ALL SELECT tous.*, true FROM tous
  ), g AS (
    SELECT u.total, u.shift_id, count(*)::integer AS n,
           avg(u.voyages) AS v_moy, stddev_samp(u.voyages) AS v_sd,
           percentile_cont(0.1) WITHIN GROUP (ORDER BY u.voyages) AS v_p10,
           percentile_cont(0.9) WITHIN GROUP (ORDER BY u.voyages) AS v_p90,
           avg(u.tonnes) AS t_moy, stddev_samp(u.tonnes) AS t_sd,
           percentile_cont(0.1) WITHIN GROUP (ORDER BY u.tonnes) AS t_p10,
           percentile_cont(0.9) WITHIN GROUP (ORDER BY u.tonnes) AS t_p90,
           regr_slope(u.tonnes, (u.jour - v_debut)::numeric) AS t_pente,
           regr_slope(u.voyages, (u.jour - v_debut)::numeric) AS v_pente,
           sum(u.sans_poids)::integer AS sans_poids, sum(u.provisoires)::integer AS provisoires,
           sum(u.voyages)::integer AS voyages_total
      FROM u GROUP BY u.total, u.shift_id
  )
  SELECT (SELECT count(*)::integer FROM tous),
         coalesce(jsonb_agg(jsonb_build_object(
           'total', g.total, 'shift_id', g.shift_id,
           'shift', CASE WHEN g.total THEN 'Tous shifts' ELSE coalesce(ws.display_name, ws.name, 'Shift non renseigne') END,
           'jours_observes', g.n, 'seuil_jours', v_seuil, 'seuil_atteint', g.n >= v_seuil,
           'message', public.prevision_message(g.n, v_seuil, 'jours'),
           'fiabilite', public.prevision_fiabilite(g.n, v_seuil, g.t_sd / nullif(g.t_moy, 0)),
           'voyages_par_jour', CASE WHEN g.n >= v_seuil THEN round(g.v_moy, 1) END,
           'voyages_intervalle', CASE WHEN g.n >= v_seuil THEN jsonb_build_array(round(g.v_p10::numeric, 1), round(g.v_p90::numeric, 1)) END,
           'tonnes_par_jour', CASE WHEN g.n >= v_seuil THEN round(g.t_moy, 1) END,
           'tonnes_intervalle', CASE WHEN g.n >= v_seuil AND g.t_p10 IS NOT NULL THEN jsonb_build_array(round(g.t_p10::numeric, 1), round(g.t_p90::numeric, 1)) END,
           'tendance_tonnes_par_jour', CASE WHEN g.n >= v_seuil THEN round(g.t_pente::numeric, 2) END,
           'tendance_voyages_par_jour', CASE WHEN g.n >= v_seuil THEN round(g.v_pente::numeric, 3) END,
           'voyages_observes', g.voyages_total, 'voyages_sans_poids', g.sans_poids, 'voyages_tonnage_provisoire', g.provisoires,
           'jours', CASE WHEN g.n >= v_seuil THEN (
             SELECT jsonb_agg(jsonb_build_object('date', current_date + k, 'voyages', round(g.v_moy, 1), 'tonnes', round(g.t_moy, 1)) ORDER BY k)
               FROM generate_series(0, 6) k) END)
           ORDER BY g.total, ws.shift_order NULLS LAST, ws.name), '[]'::jsonb)
    INTO v_observe, v_lignes
    FROM g LEFT JOIN public.work_shifts ws ON ws.id = g.shift_id;

  RETURN public.prevision_enveloppe('production', 'Production prevue (7 jours)', v_mode, v_debut, v_fin,
    'trips livres (DELIVERED, ACCEPTED, CLOSED, DISPUTED) et v_tonnage_voyages (tonnage retenu, sinon provisoire, D-192) ; moyenne mobile des jours d''exploitation, intervalle 10e-90e centile, tendance par moindres carres',
    v_seuil, v_observe, 'jours', v_lignes,
    ARRAY['Moyenne des jours avec au moins une livraison : suppose un jour d''exploitation (arrets, fermetures et jours sans voyage non prevus).',
          'Pas d''effet du jour de la semaine ni de la saison ; la tendance est indicative et n''entre pas dans la valeur.',
          'Tonnes : tonnage retenu, sinon provisoire ; les voyages sans poids comptent en voyages, pas en tonnes.']);
END;
$$;
REVOKE ALL ON FUNCTION public.prevision_production(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prevision_production(uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 3b. Temps de cycle prevu par trajet et heure d'arrivee au chargement (D-231)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.prevision_temps_cycle(p_site uuid DEFAULT NULL, p_mode text DEFAULT 'reel')
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_mode text := public.prevision_mode(p_mode);
  v_fen integer := public.prevision_param('cycle_fenetre_jours')::integer;
  v_seuil integer := public.prevision_param('cycle_seuil_rotations')::integer;
  v_debut date := current_date - v_fen;
  v_fin date := current_date - 1;
  v_observe integer;
  v_lignes jsonb;
BEGIN
  IF NOT (public.has_module_view('trips') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit de lecture des voyages requis' USING ERRCODE = '42501';
  END IF;
  IF p_site IS NOT NULL AND NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
  END IF;

  WITH m AS (
    SELECT c.site_id, c.destination_id, c.cycle_s, c.rotation_s,
           extract(hour FROM ((c.bornes->'arrivee_chargement'->>'le')::timestamptz AT TIME ZONE 'Africa/Conakry'))::integer AS heure
      FROM public.cycle_mesures(v_debut, v_fin, NULL, NOT public.positions_lisibles()) c
     WHERE c.cycle_s IS NOT NULL AND c.cycle_s > 0
       AND c.bornes->'arrivee_chargement'->>'le' IS NOT NULL
       AND (p_site IS NULL OR c.site_id = p_site)
       AND (public.site_permis(c.site_id) OR public.site_permis(c.destination_id))
       AND (c.vehicle_id IS NULL OR public.vehicule_permis(c.vehicle_id))
       AND public.prevision_retenue(v_mode, public.prevision_exemple(
             ARRAY[c.trip_id, c.vehicle_id, c.driver_id, c.site_id, c.destination_id], c.reference))
  ), g AS (
    SELECT m.site_id, m.destination_id, m.heure, count(*)::integer AS n,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY m.cycle_s) AS med,
           percentile_cont(0.1) WITHIN GROUP (ORDER BY m.cycle_s) AS p10,
           percentile_cont(0.9) WITHIN GROUP (ORDER BY m.cycle_s) AS p90,
           avg(m.cycle_s) AS moy, stddev_samp(m.cycle_s) AS sd,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY m.rotation_s) AS rot_med
      FROM m GROUP BY m.site_id, m.destination_id, m.heure
  )
  SELECT (SELECT count(*)::integer FROM m),
         coalesce(jsonb_agg(jsonb_build_object(
           'site_id', g.site_id, 'site', s1.name, 'destination_id', g.destination_id, 'destination', s2.name,
           'heure', g.heure, 'rotations', g.n, 'seuil_rotations', v_seuil, 'seuil_atteint', g.n >= v_seuil,
           'message', public.prevision_message(g.n, v_seuil, 'rotations'),
           'fiabilite', public.prevision_fiabilite(g.n, v_seuil, g.sd / nullif(g.moy, 0)),
           'cycle_prevu_min', CASE WHEN g.n >= v_seuil THEN round((g.med / 60)::numeric, 1) END,
           'cycle_intervalle_min', CASE WHEN g.n >= v_seuil THEN jsonb_build_array(round((g.p10 / 60)::numeric, 1), round((g.p90 / 60)::numeric, 1)) END,
           'rotation_prevue_min', CASE WHEN g.n >= v_seuil AND g.rot_med IS NOT NULL THEN round((g.rot_med / 60)::numeric, 1) END)
           ORDER BY s1.name, s2.name, g.heure), '[]'::jsonb)
    INTO v_observe, v_lignes
    FROM g
    LEFT JOIN public.sites s1 ON s1.id = g.site_id
    LEFT JOIN public.sites s2 ON s2.id = g.destination_id;

  RETURN public.prevision_enveloppe('temps_cycle', 'Temps de cycle prevu par trajet et heure', v_mode, v_debut, v_fin,
    'cycle_mesures (D-162, D-231) : cycle = arrivee au chargement a l''arrivee suivante du camion, heures des etapes enregistrees ; mediane et 10e-90e centile par trajet et heure d''arrivee (heure de Conakry)',
    v_seuil, v_observe, 'rotations', v_lignes,
    ARRAY['Seuls les cycles mesures entrent ; une borne inconnue exclut la rotation (jamais estimee).',
          'Le seuil s''applique a chaque trajet et heure ; le total observe ne vaut pas seuil pour une case.',
          'Le cycle inclut les attentes constatees ; une nouvelle organisation du chantier n''est pas anticipee.']);
END;
$$;
REVOKE ALL ON FUNCTION public.prevision_temps_cycle(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prevision_temps_cycle(uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 3c. Maintenance previsionnelle : echeances et engins a risque
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.prevision_maintenance(p_mode text DEFAULT 'reel')
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_mode text := public.prevision_mode(p_mode);
  v_fen integer := public.prevision_param('maintenance_fenetre_jours')::integer;
  v_seuil_j integer := public.prevision_param('maintenance_seuil_jours')::integer;
  v_alerte numeric := public.prevision_param('maintenance_alerte_pourcent');
  v_fen_p integer := public.prevision_param('pannes_fenetre_jours')::integer;
  v_seuil_km numeric := public.prevision_param('pannes_seuil_km');
  v_facteur numeric := public.prevision_param('pannes_facteur_risque');
  v_taux_flotte numeric;
  v_engins_taux integer;
  v_lignes jsonb;
  v_avec_intervalle integer;
BEGIN
  IF NOT (public.has_module_view('maintenance') OR public.has_module_view('vehicles') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit de lecture de la maintenance ou de la flotte requis' USING ERRCODE = '42501';
  END IF;

  CREATE TEMP TABLE IF NOT EXISTS pg_temp.prev_maint (x jsonb) ON COMMIT DROP;
  TRUNCATE pg_temp.prev_maint;

  INSERT INTO pg_temp.prev_maint (x)
  WITH v AS (
    SELECT v.id, v.registration, v.vehicle_type::text AS type
      FROM public.vehicles v
     WHERE v.status::text <> 'sold' AND public.vehicule_permis(v.id)
       AND public.prevision_retenue(v_mode, public.prevision_exemple(ARRAY[v.id, v.site_id], NULL))
  ), b AS (
    SELECT v.*, rel.valeur_km AS km_actuel, rel.releve_le AS km_le,
           ent.fin AS entretien_le, kme.valeur_km AS km_entretien,
           ha.index_fin AS h_actuel, ha.date_fiche AS h_le, he.index_fin AS h_entretien,
           iv.intervalle_km, iv.intervalle_heures, iv.portee, iv.motif AS intervalle_source,
           rk.km_fen, rk.jours_fen, rh.h_fen, rh.jours_h,
           pn.pannes, kp.km_p
      FROM v
      LEFT JOIN LATERAL (SELECT r.valeur_km, r.releve_le FROM public.v_releves_compteur r
                          WHERE r.vehicle_id = v.id ORDER BY r.releve_le DESC, r.valeur_km DESC LIMIT 1) rel ON true
      LEFT JOIN LATERAL (SELECT max(i.fin) AS fin FROM public.immobilisations i
                          WHERE i.vehicle_id = v.id AND i.cause = 'maintenance_planifiee' AND i.statut = 'cloturee') ent ON true
      LEFT JOIN LATERAL (SELECT r.valeur_km FROM public.v_releves_compteur r
                          WHERE r.vehicle_id = v.id AND ent.fin IS NOT NULL AND r.releve_le <= ent.fin
                          ORDER BY r.releve_le DESC, r.valeur_km DESC LIMIT 1) kme ON true
      LEFT JOIN LATERAL (SELECT p.index_fin, f.date_fiche FROM public.pointages_engins p
                           JOIN public.fiches_terrain f ON f.id = p.fiche_id AND f.statut <> 'annulee'
                          WHERE p.vehicle_id = v.id ORDER BY f.date_fiche DESC, p.index_fin DESC LIMIT 1) ha ON true
      LEFT JOIN LATERAL (SELECT p.index_fin FROM public.pointages_engins p
                           JOIN public.fiches_terrain f ON f.id = p.fiche_id AND f.statut <> 'annulee'
                          WHERE p.vehicle_id = v.id AND ent.fin IS NOT NULL AND f.date_fiche <= (ent.fin AT TIME ZONE 'Africa/Conakry')::date
                          ORDER BY f.date_fiche DESC, p.index_fin DESC LIMIT 1) he ON true
      LEFT JOIN LATERAL (SELECT i.intervalle_km, i.intervalle_heures, i.motif,
                                CASE WHEN i.vehicle_id IS NOT NULL THEN 'engin' ELSE 'type' END AS portee
                           FROM public.v_intervalles_entretien i
                          WHERE i.actif AND (i.vehicle_id = v.id OR (i.vehicle_id IS NULL AND i.vehicle_type = v.type))
                          ORDER BY (i.vehicle_id IS NOT NULL) DESC LIMIT 1) iv ON true
      LEFT JOIN LATERAL (SELECT max(r.valeur_km) - min(r.valeur_km) AS km_fen,
                                extract(epoch FROM max(r.releve_le) - min(r.releve_le)) / 86400 AS jours_fen
                           FROM public.v_releves_compteur r
                          WHERE r.vehicle_id = v.id AND r.releve_le >= current_date - v_fen AND r.releve_le < current_date) rk ON true
      LEFT JOIN LATERAL (SELECT sum(p.heures_marche) AS h_fen, count(DISTINCT f.date_fiche)::integer AS jours_h
                           FROM public.pointages_engins p
                           JOIN public.fiches_terrain f ON f.id = p.fiche_id AND f.statut <> 'annulee'
                          WHERE p.vehicle_id = v.id AND f.date_fiche >= current_date - v_fen AND f.date_fiche < current_date) rh ON true
      LEFT JOIN LATERAL (SELECT count(*)::integer AS pannes FROM public.immobilisations i
                          WHERE i.vehicle_id = v.id AND i.cause = 'panne' AND i.statut <> 'annulee'
                            AND i.debut >= current_date - v_fen_p AND i.debut < current_date) pn ON true
      LEFT JOIN LATERAL (SELECT max(r.valeur_km) - min(r.valeur_km) AS km_p
                           FROM public.v_releves_compteur r
                          WHERE r.vehicle_id = v.id AND r.releve_le >= current_date - v_fen_p AND r.releve_le < current_date) kp ON true
  ), c AS (
    SELECT b.*,
           CASE WHEN b.km_actuel IS NOT NULL AND b.km_entretien IS NOT NULL THEN b.km_actuel - b.km_entretien END AS km_depuis,
           CASE WHEN b.h_actuel IS NOT NULL AND b.h_entretien IS NOT NULL THEN b.h_actuel - b.h_entretien END AS h_depuis,
           CASE WHEN b.jours_fen >= v_seuil_j AND b.km_fen > 0 THEN b.km_fen / b.jours_fen END AS km_jour,
           CASE WHEN b.jours_h >= v_seuil_j AND b.h_fen > 0 THEN b.h_fen / v_fen END AS h_jour
      FROM b
  ), d AS (
    SELECT c.*,
           CASE WHEN c.intervalle_km IS NOT NULL AND c.km_depuis IS NOT NULL THEN round(100 * c.km_depuis / c.intervalle_km, 1) END AS pct_km,
           CASE WHEN c.intervalle_heures IS NOT NULL AND c.h_depuis IS NOT NULL THEN round(100 * c.h_depuis / c.intervalle_heures, 1) END AS pct_h
      FROM c
  )
  SELECT jsonb_build_object(
    'vehicle_id', d.id, 'engin', d.registration, 'type', d.type,
    'intervalle', CASE WHEN d.intervalle_km IS NULL AND d.intervalle_heures IS NULL THEN NULL
                       ELSE jsonb_build_object('km', d.intervalle_km, 'heures', d.intervalle_heures, 'portee', d.portee, 'source', d.intervalle_source) END,
    'dernier_entretien_le', d.entretien_le,
    'km_actuel', d.km_actuel, 'km_releve_le', d.km_le, 'km_depuis_entretien', d.km_depuis,
    'heures_actuel', d.h_actuel, 'heures_releve_le', d.h_le, 'heures_depuis_entretien', d.h_depuis,
    'consomme_pourcent', greatest(d.pct_km, d.pct_h),
    'reste_km', CASE WHEN d.pct_km IS NOT NULL THEN d.intervalle_km - d.km_depuis END,
    'reste_heures', CASE WHEN d.pct_h IS NOT NULL THEN d.intervalle_heures - d.h_depuis END,
    'rythme_km_jour', round(d.km_jour, 1), 'rythme_heures_jour', round(d.h_jour, 2),
    'echeance_prevue', least(
       CASE WHEN d.pct_km IS NOT NULL AND d.km_jour > 0 THEN current_date + greatest(0, floor((d.intervalle_km - d.km_depuis) / d.km_jour))::integer END,
       CASE WHEN d.pct_h IS NOT NULL AND d.h_jour > 0 THEN current_date + greatest(0, floor((d.intervalle_heures - d.h_depuis) / d.h_jour))::integer END),
    'statut', CASE WHEN d.intervalle_km IS NULL AND d.intervalle_heures IS NULL THEN 'sans_intervalle'
                   WHEN d.entretien_le IS NULL THEN 'sans_entretien_reference'
                   WHEN d.pct_km IS NULL AND d.pct_h IS NULL THEN 'sans_releve'
                   WHEN greatest(d.pct_km, d.pct_h) >= 100 THEN 'depassee'
                   WHEN greatest(d.pct_km, d.pct_h) >= v_alerte THEN 'a_planifier'
                   ELSE 'a_jour' END,
    'explication', CASE WHEN d.intervalle_km IS NULL AND d.intervalle_heures IS NULL THEN 'Aucun intervalle saisi par l''administrateur pour cet engin ou son type : echeance non calculee'
                        WHEN d.entretien_le IS NULL THEN 'Aucun entretien planifie cloture (immobilisation maintenance_planifiee) : point de depart inconnu, jamais suppose'
                        WHEN d.pct_km IS NULL AND d.pct_h IS NULL THEN 'Pas de releve kilometrique ni de pointage d''heures encadrant le dernier entretien'
                        ELSE 'Depuis le dernier entretien : ' || coalesce(d.km_depuis || ' km', '') || CASE WHEN d.km_depuis IS NOT NULL AND d.h_depuis IS NOT NULL THEN ' et ' ELSE '' END
                             || coalesce(d.h_depuis || ' h', '') || ' ; intervalle ' || coalesce(d.intervalle_km || ' km', '') ||
                             CASE WHEN d.intervalle_km IS NOT NULL AND d.intervalle_heures IS NOT NULL THEN ' / ' ELSE '' END || coalesce(d.intervalle_heures || ' h', '')
                             || CASE WHEN d.km_jour IS NULL AND d.h_jour IS NULL THEN ' ; rythme d''usage insuffisant pour dater l''echeance (' || v_seuil_j || ' jours de releves requis)' ELSE '' END END,
    'pannes', d.pannes, 'km_fenetre_pannes', d.km_p,
    'taux_pannes_1000km', CASE WHEN d.km_p >= v_seuil_km THEN round(1000 * d.pannes / d.km_p, 3) END,
    'taux_message', public.prevision_message(coalesce(d.km_p, 0), v_seuil_km, 'km'))
    FROM d;

  SELECT sum((x->>'pannes')::numeric) * 1000 / nullif(sum((x->>'km_fenetre_pannes')::numeric), 0), count(*)::integer
    INTO v_taux_flotte, v_engins_taux
    FROM pg_temp.prev_maint WHERE x->>'taux_pannes_1000km' IS NOT NULL;
  SELECT count(*)::integer INTO v_avec_intervalle FROM pg_temp.prev_maint WHERE x->'intervalle' <> 'null'::jsonb;

  SELECT coalesce(jsonb_agg(x || jsonb_build_object(
           'a_risque', v_taux_flotte IS NOT NULL AND (x->>'taux_pannes_1000km') IS NOT NULL AND (x->>'pannes')::integer > 0
                       AND (x->>'taux_pannes_1000km')::numeric > v_facteur * v_taux_flotte,
           'taux_flotte_1000km', round(v_taux_flotte, 3))
           ORDER BY CASE x->>'statut' WHEN 'depassee' THEN 0 WHEN 'a_planifier' THEN 1 WHEN 'a_jour' THEN 2 ELSE 3 END,
                    x->>'echeance_prevue' NULLS LAST, x->>'engin'), '[]'::jsonb)
    INTO v_lignes FROM pg_temp.prev_maint;

  RETURN public.prevision_enveloppe('maintenance', 'Maintenance previsionnelle', v_mode, current_date - v_fen_p, current_date - 1,
    'v_releves_compteur (releves valides), pointages_engins (heures), immobilisations (maintenance_planifiee cloturee = dernier entretien ; panne = panne declaree), v_intervalles_entretien (saisis par l''administrateur)',
    1, v_avec_intervalle, 'engins avec intervalle saisi', v_lignes,
    ARRAY['Aucun intervalle n''est fourni par defaut : sans saisie de l''administrateur, aucune echeance n''est calculee.',
          'Dernier entretien = derniere immobilisation « maintenance planifiee » cloturee ; un entretien non declare n''est pas connu.',
          'Taux de panne par 1000 km : publie seulement au-dela du seuil de kilometres ; « a risque » = au-dessus du facteur fois le taux de la flotte.',
          'L''echeance datee suppose le rythme d''usage de la fenetre.']);
END;
$$;
REVOKE ALL ON FUNCTION public.prevision_maintenance(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prevision_maintenance(text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 3d. Carburant : consommation prevue par engin, epuisement des cuves
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.prevision_carburant(p_site uuid DEFAULT NULL, p_mode text DEFAULT 'reel')
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_mode text := public.prevision_mode(p_mode);
  v_fen integer := public.prevision_param('carburant_fenetre_jours')::integer;
  v_seuil_j integer := public.prevision_param('carburant_seuil_jours')::integer;
  v_seuil_p integer := public.prevision_param('carburant_seuil_pleins')::integer;
  v_seuil_km numeric := public.prevision_param('carburant_seuil_km');
  v_seuil_h numeric := public.prevision_param('carburant_seuil_heures');
  v_debut date := current_date - v_fen;
  v_fin date := current_date - 1;
  v_cuves jsonb;
  v_engins jsonb;
  v_observe integer;
BEGIN
  IF NOT (public.has_module_view('fuel') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit de lecture du carburant requis' USING ERRCODE = '42501';
  END IF;
  IF p_site IS NOT NULL AND NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
  END IF;

  -- Sorties valides non annulees de la fenetre.
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.prev_sorties (stockage_id uuid, site_id uuid, jour date, litres numeric,
    type text, vehicle_id uuid, exemple boolean) ON COMMIT DROP;
  TRUNCATE pg_temp.prev_sorties;
  INSERT INTO pg_temp.prev_sorties
  SELECT m.stockage_id, s.site_id, (m.date_mouvement AT TIME ZONE 'Africa/Conakry')::date, -m.variation, m.type, ft.vehicle_id,
         public.prevision_exemple(ARRAY[m.stockage_id, s.site_id, ft.vehicle_id, ft.id], ft.reference)
    FROM public.mouvements_carburant m
    JOIN public.stockages_carburant s ON s.id = m.stockage_id
    LEFT JOIN public.fuel_transactions ft ON ft.id = m.fuel_transaction_id
   WHERE m.type IN ('distribution', 'transfert_sortie') AND m.statut = 'valide'
     AND m.date_mouvement >= v_debut AND m.date_mouvement < current_date
     AND NOT EXISTS (SELECT 1 FROM public.mouvements_carburant a WHERE a.annule_mouvement_id = m.id AND a.statut = 'valide')
     AND (p_site IS NULL OR s.site_id = p_site) AND public.site_permis(s.site_id);

  WITH c AS (
    SELECT s.id, s.code, s.libelle, s.site_id, s.capacite_litres, s.seuil_alerte_litres, s.solde_litres, s.dernier_inventaire,
           (SELECT count(DISTINCT x.jour)::integer FROM pg_temp.prev_sorties x WHERE x.stockage_id = s.id) AS jours,
           (SELECT sum(x.litres) FROM pg_temp.prev_sorties x WHERE x.stockage_id = s.id) AS litres
      FROM public.v_stocks_carburant s
     WHERE s.actif AND (p_site IS NULL OR s.site_id = p_site) AND public.site_permis(s.site_id)
       AND public.prevision_retenue(v_mode, public.prevision_exemple(ARRAY[s.id, s.site_id], NULL))
  )
  SELECT coalesce(max(c.jours), 0),
         coalesce(jsonb_agg(jsonb_build_object(
           'stockage_id', c.id, 'cuve', c.code || ' ' || c.libelle, 'capacite_litres', c.capacite_litres,
           'solde_litres', c.solde_litres, 'dernier_inventaire', c.dernier_inventaire,
           'jours_sortie', coalesce(c.jours, 0), 'seuil_jours', v_seuil_j, 'seuil_atteint', coalesce(c.jours, 0) >= v_seuil_j,
           'message', coalesce(public.prevision_message(c.jours, v_seuil_j, 'jours de sortie'),
                               CASE WHEN c.solde_litres IS NULL THEN 'Solde inconnu : aucun inventaire valide de la cuve' END),
           'sortie_litres_jour', CASE WHEN c.jours >= v_seuil_j THEN round(c.litres / v_fen, 1) END,
           'epuisement_prevu', CASE WHEN c.jours >= v_seuil_j AND c.solde_litres IS NOT NULL AND c.litres > 0
                                    THEN current_date + greatest(0, floor(c.solde_litres / (c.litres / v_fen)))::integer END,
           'seuil_alerte_prevu', CASE WHEN c.jours >= v_seuil_j AND c.solde_litres IS NOT NULL AND c.litres > 0 AND c.seuil_alerte_litres IS NOT NULL
                                      THEN current_date + greatest(0, floor((c.solde_litres - c.seuil_alerte_litres) / (c.litres / v_fen)))::integer END,
           'fiabilite', public.prevision_fiabilite(c.jours, v_seuil_j,
                          (SELECT stddev_samp(q.l) / nullif(avg(q.l), 0) FROM (SELECT sum(x.litres) AS l FROM pg_temp.prev_sorties x
                                                                                 WHERE x.stockage_id = c.id GROUP BY x.jour) q)))
           ORDER BY c.code), '[]'::jsonb)
    INTO v_observe, v_cuves
    FROM c;

  WITH e AS (
    SELECT v.id, v.registration, v.vehicle_type::text AS type,
           count(x.*)::integer AS pleins, sum(x.litres) AS litres,
           (SELECT max(r.valeur_km) - min(r.valeur_km) FROM public.v_releves_compteur r
             WHERE r.vehicle_id = v.id AND r.releve_le >= v_debut AND r.releve_le < current_date) AS km,
           (SELECT sum(p.heures_marche) FROM public.pointages_engins p JOIN public.fiches_terrain f ON f.id = p.fiche_id AND f.statut <> 'annulee'
             WHERE p.vehicle_id = v.id AND f.date_fiche >= v_debut AND f.date_fiche < current_date) AS heures
      FROM pg_temp.prev_sorties x
      JOIN public.vehicles v ON v.id = x.vehicle_id
     WHERE x.type = 'distribution' AND public.vehicule_permis(v.id)
       AND public.prevision_retenue(v_mode, x.exemple OR public.prevision_exemple(ARRAY[v.id, v.site_id], NULL))
     GROUP BY v.id, v.registration, v.vehicle_type
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'vehicle_id', e.id, 'engin', e.registration, 'type', e.type, 'pleins', e.pleins, 'litres_fenetre', round(e.litres, 1),
           'seuil_pleins', v_seuil_p, 'seuil_atteint', e.pleins >= v_seuil_p,
           'message', public.prevision_message(e.pleins, v_seuil_p, 'pleins'),
           'km_fenetre', e.km, 'heures_fenetre', e.heures,
           'l_100km', CASE WHEN e.pleins >= v_seuil_p AND e.km >= v_seuil_km THEN round(100 * e.litres / e.km, 1) END,
           'l_100km_message', public.prevision_message(coalesce(e.km, 0), v_seuil_km, 'km'),
           'l_heure', CASE WHEN e.pleins >= v_seuil_p AND e.heures >= v_seuil_h THEN round(e.litres / e.heures, 1) END,
           'l_heure_message', public.prevision_message(coalesce(e.heures, 0), v_seuil_h, 'h'),
           'litres_prevus_7j', CASE WHEN e.pleins >= v_seuil_p THEN round(7 * e.litres / v_fen, 0) END,
           'fiabilite', public.prevision_fiabilite(e.pleins, v_seuil_p, NULL))
           ORDER BY e.registration), '[]'::jsonb)
    INTO v_engins FROM e;

  RETURN public.prevision_enveloppe('carburant', 'Carburant : consommation et epuisement des cuves', v_mode, v_debut, v_fin,
    'mouvements_carburant valides non annules (distributions et transferts sortants), v_stocks_carburant (solde depuis le dernier inventaire valide), v_releves_compteur, pointages_engins',
    v_seuil_j, v_observe, 'jours de sortie', jsonb_build_object('cuves', v_cuves, 'engins', v_engins),
    ARRAY['Epuisement = solde / sortie moyenne par jour calendaire de la fenetre ; une livraison a venir n''est pas anticipee.',
          'L/100 km et L/h : litres de la fenetre rapportes aux km releves et aux heures pointees ; le plein a cheval sur la fenetre biaise le ratio.',
          'Registre carburant seul (pas les pleins hors cuve).']);
END;
$$;
REVOKE ALL ON FUNCTION public.prevision_carburant(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prevision_carburant(uuid, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Dispatch : proposition optimisee et journal
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.propositions_optimisees (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL REFERENCES public.trips(id) ON DELETE RESTRICT,
  date_plan date NOT NULL,
  site_id uuid NOT NULL REFERENCES public.sites(id),
  shift_id uuid NOT NULL REFERENCES public.work_shifts(id),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id),
  driver_id uuid NOT NULL REFERENCES public.drivers(id),
  loader_vehicle_id uuid REFERENCES public.vehicles(id),
  cout numeric,
  empreinte text NOT NULL,
  detail jsonb NOT NULL,
  statut text NOT NULL DEFAULT 'proposee' CHECK (statut IN ('proposee', 'acceptee', 'ecartee', 'perimee')),
  decision_id uuid REFERENCES public.decisions_dispatch(id),
  motif text,
  clos_par uuid REFERENCES auth.users(id),
  clos_le timestamptz,
  cree_par uuid REFERENCES auth.users(id),
  cree_le timestamptz NOT NULL DEFAULT now(),
  CHECK (statut <> 'ecartee' OR char_length(btrim(coalesce(motif, ''))) >= 5),
  CHECK (statut <> 'acceptee' OR decision_id IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS idx_propositions_optimisees_shift ON public.propositions_optimisees(date_plan, site_id, shift_id);
CREATE UNIQUE INDEX IF NOT EXISTS ux_propositions_optimisees_ouverte
  ON public.propositions_optimisees(trip_id) WHERE statut = 'proposee';

CREATE OR REPLACE FUNCTION public.garde_propositions_optimisees()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Journal des propositions : aucune suppression (D-244)' USING ERRCODE = '42501';
  END IF;
  IF OLD.statut <> 'proposee' OR NEW.statut = 'proposee'
     OR (to_jsonb(NEW) - ARRAY['statut', 'decision_id', 'motif', 'clos_par', 'clos_le'])
        IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['statut', 'decision_id', 'motif', 'clos_par', 'clos_le']) THEN
    RAISE EXCEPTION 'Journal des propositions : seule la cloture d''une proposition ouverte est admise (D-244)' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.garde_propositions_optimisees() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS garde_propositions_optimisees ON public.propositions_optimisees;
CREATE TRIGGER garde_propositions_optimisees BEFORE UPDATE OR DELETE ON public.propositions_optimisees
  FOR EACH ROW EXECUTE FUNCTION public.garde_propositions_optimisees();

ALTER TABLE public.propositions_optimisees ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.propositions_optimisees FROM anon, authenticated;
GRANT SELECT ON public.propositions_optimisees TO authenticated;
GRANT ALL ON public.propositions_optimisees TO service_role;
DROP POLICY IF EXISTS lecture ON public.propositions_optimisees;
CREATE POLICY lecture ON public.propositions_optimisees FOR SELECT TO authenticated
  USING ((public.has_module_view('trips') OR public.is_admin()) AND public.site_permis(site_id));

-- Toute decision du dispatch clot la proposition ouverte du voyage :
-- acceptee si elle reprend la proposition, perimee sinon.
CREATE OR REPLACE FUNCTION public.propositions_suivre_decision()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE public.propositions_optimisees p
     SET statut = CASE WHEN NEW.decision = 'acceptee' AND p.id::text = NEW.recommandation->>'proposition_id'
                            AND NEW.vehicle_id = p.vehicle_id AND NEW.driver_id = p.driver_id
                            AND NEW.loader_vehicle_id IS NOT DISTINCT FROM p.loader_vehicle_id THEN 'acceptee' ELSE 'perimee' END,
         decision_id = NEW.id,
         motif = CASE WHEN NEW.decision = 'acceptee' AND p.id::text = NEW.recommandation->>'proposition_id' THEN NULL
                      ELSE 'Decision prise hors de la proposition optimisee' END,
         clos_par = NEW.auteur, clos_le = now()
   WHERE p.trip_id = NEW.trip_id AND p.statut = 'proposee';
  RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.propositions_suivre_decision() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS propositions_suivre_decision ON public.decisions_dispatch;
CREATE TRIGGER propositions_suivre_decision AFTER INSERT ON public.decisions_dispatch
  FOR EACH ROW EXECUTE FUNCTION public.propositions_suivre_decision();

/*
  Heuristique (deterministe, expliquee) : les candidats sont ceux que
  `recommander_affectations` retient sans contrainte bloquante (choix et
  alternatives, avec leur chauffeur). Le cout d'un camion ne depend pas du
  voyage : cout = (poids_attente x approche normalisee + poids_equilibre x
  charge normalisee) / somme des poids, ou approche normalisee = km d'approche
  / km maximal des candidats (inconnue = 1, la plus longue) et charge
  normalisee = voyages deja planifies du camion sur le shift / maximum des
  candidats. Pour une somme des couts, retenir les camions de moindre cout est
  optimal ; le besoin le plus prioritaire (ordre de recommander_affectations)
  recoit le camion de moindre cout. Egalites : score de la recommandation,
  immatriculation. Un camion et un chauffeur au plus une fois.
*/
CREATE OR REPLACE FUNCTION public.proposer_dispatch_optimise(p_site uuid, p_shift uuid, p_date date DEFAULT current_date)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r jsonb;
  v_journal boolean;
  w_att numeric := public.prevision_param('dispatch_poids_attente');
  w_eq numeric := public.prevision_param('dispatch_poids_equilibre');
  v_pool jsonb;
  v_b jsonb;
  v_c jsonb;
  v_lignes jsonb := '[]'::jsonb;
  v_sans jsonb := '[]'::jsonb;
  v_pris_c text[] := '{}';
  v_pris_d text[] := '{}';
  v_id uuid;
  v_emp text;
  v_inst jsonb;
  v_ligne jsonb;
  v_std_km numeric := 0; v_opt_km numeric := 0;
  v_std_inc integer := 0; v_opt_inc integer := 0;
  v_std_max integer := 0; v_opt_max integer := 0;
  v_std_nb integer;
  v_exemple boolean;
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
  IF coalesce(w_att, 0) + coalesce(w_eq, 0) = 0 THEN
    RAISE EXCEPTION 'Poids de l''attente et de l''equilibre tous deux nuls : parametrer les previsions' USING ERRCODE = '22023';
  END IF;
  v_journal := public.has_module_write('trips');
  v_exemple := public.prevision_exemple(ARRAY[p_site], NULL);

  -- Regles et contraintes existantes : calcul non journalise de la recommandation.
  r := public.recommander_affectations(p_site, p_shift, p_date, false);

  WITH rec AS (
    SELECT x, o FROM jsonb_array_elements(r->'recommandations') WITH ORDINALITY AS t(x, o)
  ), cand AS (
    SELECT rec.o AS rang, 0::bigint AS alt, rec.x->>'camion_id' AS camion_id, rec.x->>'camion' AS camion,
           rec.x->>'chauffeur_id' AS chauffeur_id, rec.x->>'chauffeur' AS chauffeur,
           (rec.x->>'approche_km')::numeric AS approche_km, (rec.x->>'score')::numeric AS score,
           NOT coalesce((rec.x->>'derogation_tare_requise')::boolean, false) AS tare
      FROM rec
    UNION ALL
    SELECT rec.o, a.k, a.y->>'camion_id', a.y->>'camion', a.y->>'chauffeur_id', a.y->>'chauffeur',
           (a.y->>'approche_km')::numeric, (a.y->>'score')::numeric,
           coalesce((SELECT (c->>'note')::numeric = 1 FROM jsonb_array_elements(a.y->'criteres') c WHERE c->>'code' = 'tare' LIMIT 1), false)
      FROM rec, jsonb_array_elements(coalesce(rec.x->'alternatives', '[]'::jsonb)) WITH ORDINALITY AS a(y, k)
  ), u AS (
    SELECT DISTINCT ON (cand.camion_id, cand.chauffeur_id) cand.*,
           (SELECT count(*) FROM public.trips t WHERE t.vehicle_id = cand.camion_id::uuid AND t.planned_date = p_date
               AND t.shift_id = p_shift AND t.etat NOT IN ('CANCELLED', 'REJECTED'))::integer AS nb_shift
      FROM cand ORDER BY cand.camion_id, cand.chauffeur_id, cand.rang, cand.alt
  ), n AS (
    SELECT u.*, max(u.approche_km) OVER () AS dmax, max(u.nb_shift) OVER () AS nmax FROM u
  ), k AS (
    SELECT n.*,
           CASE WHEN n.approche_km IS NULL THEN 1 WHEN coalesce(n.dmax, 0) = 0 THEN 0 ELSE n.approche_km / n.dmax END AS att,
           CASE WHEN coalesce(n.nmax, 0) = 0 THEN 0 ELSE n.nb_shift::numeric / n.nmax END AS eq
      FROM n
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'camion_id', k.camion_id, 'camion', k.camion, 'chauffeur_id', k.chauffeur_id, 'chauffeur', k.chauffeur,
           'approche_km', k.approche_km, 'nb_shift', k.nb_shift, 'score', k.score, 'tare', k.tare,
           'attente_norme', round(k.att, 4), 'equilibre_norme', round(k.eq, 4),
           'cout', round((coalesce(w_att, 0) * k.att + coalesce(w_eq, 0) * k.eq) / (coalesce(w_att, 0) + coalesce(w_eq, 0)), 4))
           ORDER BY round((coalesce(w_att, 0) * k.att + coalesce(w_eq, 0) * k.eq) / (coalesce(w_att, 0) + coalesce(w_eq, 0)), 4),
                    k.score DESC NULLS LAST, k.camion, k.camion_id, k.rang, k.alt, k.chauffeur_id), '[]'::jsonb)
    INTO v_pool FROM k;

  FOR v_b IN SELECT x FROM jsonb_array_elements(r->'recommandations') WITH ORDINALITY AS t(x, o) ORDER BY o LOOP
    -- Indicateurs de la recommandation standard, pour comparaison.
    IF v_b->>'approche_km' IS NULL THEN v_std_inc := v_std_inc + 1; ELSE v_std_km := v_std_km + (v_b->>'approche_km')::numeric; END IF;
    SELECT (c->>'nb_shift')::integer INTO v_std_nb FROM jsonb_array_elements(v_pool) c WHERE c->>'camion_id' = v_b->>'camion_id';
    v_std_max := greatest(v_std_max, coalesce(v_std_nb, 0));

    SELECT c INTO v_c FROM jsonb_array_elements(v_pool) WITH ORDINALITY AS p(c, o)
     WHERE NOT (c->>'camion_id' = ANY (v_pris_c)) AND NOT (c->>'chauffeur_id' = ANY (v_pris_d))
     ORDER BY o LIMIT 1;
    IF v_c IS NULL THEN
      v_sans := v_sans || jsonb_build_object('trip_id', v_b->>'trip_id', 'reference', v_b->>'reference',
        'raison', 'Plus de couple camion et chauffeur candidat libre');
      CONTINUE;
    END IF;
    v_pris_c := v_pris_c || (v_c->>'camion_id');
    v_pris_d := v_pris_d || (v_c->>'chauffeur_id');
    IF v_c->>'approche_km' IS NULL THEN v_opt_inc := v_opt_inc + 1; ELSE v_opt_km := v_opt_km + (v_c->>'approche_km')::numeric; END IF;
    v_opt_max := greatest(v_opt_max, (v_c->>'nb_shift')::integer);

    v_ligne := jsonb_build_object(
      'trip_id', v_b->>'trip_id', 'reference', v_b->>'reference', 'destination', v_b->>'destination',
      'rang_besoin', v_b->'rang_besoin',
      'camion_id', v_c->>'camion_id', 'camion', v_c->>'camion', 'chauffeur_id', v_c->>'chauffeur_id', 'chauffeur', v_c->>'chauffeur',
      'engin_id', v_b->>'engin_id', 'engin', v_b->>'engin', 'cout', v_c->'cout',
      'approche_km', v_c->'approche_km', 'nb_shift', v_c->'nb_shift',
      'derogation_tare_requise', NOT (v_c->>'tare')::boolean,
      'identique_recommandation', (v_c->>'camion_id') = (v_b->>'camion_id') AND (v_c->>'chauffeur_id') = (v_b->>'chauffeur_id'),
      'recommandation', jsonb_build_object('camion', v_b->>'camion', 'chauffeur', v_b->>'chauffeur', 'score', v_b->'score', 'approche_km', v_b->'approche_km'),
      'explication', 'Cout ' || (v_c->>'cout') || ' = (' || w_att || ' x attente ' || (v_c->>'attente_norme') || ' + ' || w_eq
                     || ' x equilibre ' || (v_c->>'equilibre_norme') || ') / ' || (w_att + w_eq) || ' ; approche '
                     || coalesce((v_c->>'approche_km') || ' km', 'inconnue (comptee comme la plus longue)')
                     || ' ; ' || (v_c->>'nb_shift') || ' voyage(s) deja planifie(s) sur le shift',
      'contraintes', v_b->'contraintes');

    v_id := NULL;
    IF v_journal THEN
      v_emp := md5(concat_ws('|', v_b->>'trip_id', v_c->>'camion_id', v_c->>'chauffeur_id', v_b->>'engin_id', v_c->>'cout'));
      SELECT p.id INTO v_id FROM public.propositions_optimisees p
       WHERE p.trip_id = (v_b->>'trip_id')::uuid AND p.statut = 'proposee' AND p.empreinte = v_emp;
      IF v_id IS NULL THEN
        UPDATE public.propositions_optimisees
           SET statut = 'perimee', motif = 'Recalculee : nouvelle proposition', clos_par = auth.uid(), clos_le = now()
         WHERE trip_id = (v_b->>'trip_id')::uuid AND statut = 'proposee';
        v_id := gen_random_uuid();
        v_inst := jsonb_build_object('source', 'proposition_optimisee', 'proposition_id', v_id,
          'camion_id', v_c->>'camion_id', 'chauffeur_id', v_c->>'chauffeur_id', 'engin_id', v_b->>'engin_id',
          'camion', v_c->>'camion', 'chauffeur', v_c->>'chauffeur', 'engin', v_b->>'engin',
          'cout', v_c->'cout', 'explications', jsonb_build_array(v_ligne->>'explication'), 'contraintes', v_b->'contraintes');
        INSERT INTO public.propositions_optimisees (id, trip_id, date_plan, site_id, shift_id, vehicle_id, driver_id,
          loader_vehicle_id, cout, empreinte, detail, cree_par)
        VALUES (v_id, (v_b->>'trip_id')::uuid, p_date, p_site, p_shift, (v_c->>'camion_id')::uuid, (v_c->>'chauffeur_id')::uuid,
          (v_b->>'engin_id')::uuid, (v_c->>'cout')::numeric, v_emp, v_ligne || jsonb_build_object('instantane', v_inst), auth.uid());
      END IF;
    END IF;
    v_lignes := v_lignes || (v_ligne || jsonb_build_object('proposition_id', v_id));
  END LOOP;

  RETURN jsonb_build_object(
    'code', 'dispatch_optimise', 'libelle', 'Proposition optimisee du dispatch',
    'etiquette', CASE WHEN v_exemple THEN 'EXEMPLE' ELSE 'REEL' END,
    'decision', 'humaine', 'ecriture_metier', false, 'journalise', v_journal, 'calcule_le', now(),
    'date', p_date, 'site_id', p_site, 'shift_id', p_shift,
    'source', 'recommander_affectations (D-163, contraintes et candidats) ; heuristique D-244 : cout attente et equilibre, camions de moindre cout aux besoins les plus prioritaires',
    'parametres', jsonb_build_object('poids_attente', w_att, 'poids_equilibre', w_eq,
       'a_confirmer', EXISTS (SELECT 1 FROM public.previsions_parametres p WHERE p.groupe = 'dispatch' AND p.a_confirmer)),
    'propositions', v_lignes,
    'sans_proposition', v_sans || coalesce(r->'sans_recommandation', '[]'::jsonb),
    'camions_ecartes', coalesce(r->'camions_ecartes', '[]'::jsonb),
    'comparaison', jsonb_build_object(
      'recommandation', jsonb_build_object('km_approche_connus', v_std_km, 'approches_inconnues', v_std_inc, 'charge_max_shift', v_std_max),
      'optimisee', jsonb_build_object('km_approche_connus', v_opt_km, 'approches_inconnues', v_opt_inc, 'charge_max_shift', v_opt_max)),
    'limites', jsonb_build_array(
      'Candidats limites a ceux de recommander_affectations (choix et alternatives) ; aucune contrainte n''est relachee.',
      'Distance d''approche estimee (GPS a vol d''oiseau ou distance de reference) ; pas de file d''attente simulee.',
      'L''engin de chargement reste celui de la recommandation.'));
END;
$$;
REVOKE ALL ON FUNCTION public.proposer_dispatch_optimise(uuid, uuid, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.proposer_dispatch_optimise(uuid, uuid, date) TO authenticated;

-- Acceptation par un humain : affecter_voyage (version) puis decider_affectation.
CREATE OR REPLACE FUNCTION public.accepter_proposition_optimisee(p_id uuid, p_version_attendue integer, p_derogation_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p public.propositions_optimisees; v_dec uuid;
BEGIN
  IF NOT public.has_module_write('trips') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO p FROM public.propositions_optimisees WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(p.site_id) THEN
    RAISE EXCEPTION 'Proposition introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF p.statut <> 'proposee' THEN
    RAISE EXCEPTION 'Proposition deja close (%) : recalculer', p.statut USING ERRCODE = '40001';
  END IF;
  v_dec := public.affecter_voyage(p.trip_id, 'acceptee', p.vehicle_id, p.driver_id, p.loader_vehicle_id,
                                  p.detail->'instantane', NULL, p_version_attendue, p_derogation_motif);
  IF NOT EXISTS (SELECT 1 FROM public.propositions_optimisees WHERE id = p_id AND statut = 'acceptee') THEN
    RAISE EXCEPTION 'Proposition non rattachee a la decision' USING ERRCODE = 'P0001';
  END IF;
  RETURN v_dec;
END;
$$;
REVOKE ALL ON FUNCTION public.accepter_proposition_optimisee(uuid, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accepter_proposition_optimisee(uuid, integer, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.ecarter_proposition_optimisee(p_id uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE p public.propositions_optimisees;
BEGIN
  IF NOT public.has_module_write('trips') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  IF char_length(btrim(coalesce(p_motif, ''))) < 5 THEN
    RAISE EXCEPTION 'Motif de 5 caracteres au moins' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO p FROM public.propositions_optimisees WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(p.site_id) THEN
    RAISE EXCEPTION 'Proposition introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF p.statut <> 'proposee' THEN
    RAISE EXCEPTION 'Proposition deja close (%)', p.statut USING ERRCODE = '40001';
  END IF;
  UPDATE public.propositions_optimisees
     SET statut = 'ecartee', motif = btrim(p_motif), clos_par = auth.uid(), clos_le = now()
   WHERE id = p_id;
END;
$$;
REVOKE ALL ON FUNCTION public.ecarter_proposition_optimisee(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ecarter_proposition_optimisee(uuid, text) TO authenticated;

COMMENT ON TABLE public.propositions_optimisees IS
  'D-244 : journal des propositions optimisees du dispatch (proposee, acceptee, ecartee avec motif, perimee) ; contenu immuable, cloture seulement.';

-- Outils internes : jamais executables sans compte (test 91, liste blanche).
REVOKE ALL ON FUNCTION public.prevision_exemple(uuid[], text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.prevision_mode(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.prevision_retenue(text, boolean) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.prevision_message(numeric, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prevision_exemple(uuid[], text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.prevision_mode(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.prevision_retenue(text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.prevision_message(numeric, numeric, text) TO authenticated;
