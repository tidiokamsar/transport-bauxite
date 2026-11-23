/*
  # Plans de site recales (lot plans de site, decision proposee D-206)

  Un plan de site (plan CBG, plan d'exploitation, croquis scanne) est une
  image raster rattachee a un site et recalee sur la carte de fond par une
  transformation affine calculee par le serveur. Aucune image n'est stockee
  dans le depot : le fichier passe par les pieces jointes (D-083, bucket
  prive `pieces`), objet `plan_site`.

  1. `plans_site` : site, nom, source et date du document, piece jointe
     image (jpeg, png ou webp), dimensions en pixels, points de calage,
     transformation affine, residus par point en metres, opacite par
     defaut, statut brouillon / valide / retire, auteur, personne qui a cale,
     validateur (different des deux), retrait motive. Jamais de suppression.
  2. `plan_calculer_calage(points)` : moindres carres pixel -> metres Web
     Mercator (EPSG:3857, repere de la carte Leaflet, donc superposition
     exacte par une matrice CSS), donnees centrees ; points alignes refuses ;
     residu de chaque point en metres par PostGIS (st_distance sur
     geography, ellipsoide). Avec 3 points le calage est exact par
     construction (residus nuls) : aucun controle, signale par `controle`.
  3. Seuil d'erreur : reglage `plans_calage_erreur_max_m` (administrateur,
     motive, journalise) ; sans reglage, aucune valeur n'est supposee :
     l'erreur est seulement affichee. Avec un seuil, un calage dont l'erreur
     maximale le depasse est refuse, a l'enregistrement et a la validation.
  4. `journal_cartographie` : journal append-only des plans, du seuil, des
     propositions de distance de piste et des zones importees (migration
     suivante).
  5. Pieces jointes : type d'objet `plan_site` (module settings, perimetre du
     site du plan) ajoute a `piece_resoudre_objet` et `piece_objet_lisible`
     (reprise de 20261203110000, seule la branche plan_site est ajoutee).

  Droits : ecriture = administrateur ou module settings en ecriture, et
  site du plan dans le perimetre (site_permis). Lecture d'un plan valide :
  perimetre du site et l'un des modules qui affichent une carte (settings,
  gps_tracking, trips) ; un brouillon n'est lu que par settings ou
  l'administrateur.

  Additive et idempotente.
*/

-- ===================================================================
-- 1. Journal commun de la cartographie
-- ===================================================================

CREATE TABLE IF NOT EXISTS public.journal_cartographie (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  objet_type text NOT NULL CHECK (objet_type IN ('plan_site', 'seuil_calage', 'proposition_distance', 'zone_importee', 'import_zones')),
  objet_id uuid,
  site_id uuid REFERENCES public.sites(id),
  action text NOT NULL,
  avant jsonb,
  apres jsonb,
  motif text,
  auteur uuid REFERENCES auth.users(id),
  enregistre_le timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS journal_cartographie_objet_idx ON public.journal_cartographie (objet_type, objet_id, enregistre_le);
COMMENT ON TABLE public.journal_cartographie IS 'D-206 : journal append-only des plans de site, du seuil de calage, des propositions de distance de piste et des zones importees.';

DROP TRIGGER IF EXISTS journal_cartographie_immuable ON public.journal_cartographie;
CREATE TRIGGER journal_cartographie_immuable BEFORE UPDATE OR DELETE ON public.journal_cartographie
  FOR EACH ROW EXECUTE FUNCTION public.geo_trace_immuable();

ALTER TABLE public.journal_cartographie ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.journal_cartographie FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.journal_cartographie TO authenticated;
GRANT ALL ON public.journal_cartographie TO service_role;
DROP POLICY IF EXISTS lecture ON public.journal_cartographie;
CREATE POLICY lecture ON public.journal_cartographie FOR SELECT TO authenticated
  USING (CASE WHEN objet_type IN ('plan_site', 'seuil_calage') OR site_id IS NULL
                   THEN (site_id IS NULL OR public.site_permis(site_id)) AND (public.is_admin() OR public.has_module_view('settings'))
              ELSE public.site_permis(site_id)
                   AND (public.is_admin() OR public.has_module_view('settings') OR public.has_module_view('contracts')
                        OR public.has_module_view('trips')) END);

CREATE OR REPLACE FUNCTION public.journaliser_cartographie(p_objet_type text, p_objet_id uuid, p_site uuid, p_action text,
  p_avant jsonb, p_apres jsonb, p_motif text)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  INSERT INTO public.journal_cartographie (objet_type, objet_id, site_id, action, avant, apres, motif, auteur)
  VALUES (p_objet_type, p_objet_id, p_site, p_action, p_avant, p_apres, nullif(btrim(coalesce(p_motif, '')), ''), auth.uid());
$$;
REVOKE EXECUTE ON FUNCTION public.journaliser_cartographie(text, uuid, uuid, text, jsonb, jsonb, text) FROM PUBLIC, anon, authenticated;

-- ===================================================================
-- 2. Calcul du calage (fonction pure, sans ecriture)
-- ===================================================================

-- p_points : [{"x": px, "y": px, "lat": deg, "lng": deg, "libelle": "..."}],
-- x vers la droite et y vers le bas depuis le coin haut gauche de l'image.
-- Transformation : X = a x + b y + c ; Y = d x + e y + f (metres EPSG:3857).
CREATE OR REPLACE FUNCTION public.plan_calculer_calage(p_points jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  r constant double precision := 6378137;
  n integer;
  p jsonb;
  i integer;
  xs double precision[] := '{}';
  ys double precision[] := '{}';
  gx double precision[] := '{}';
  gy double precision[] := '{}';
  lats double precision[] := '{}';
  lngs double precision[] := '{}';
  v_lat double precision; v_lng double precision; v_x double precision; v_y double precision;
  mx double precision := 0; my double precision := 0; mgx double precision := 0; mgy double precision := 0;
  suu double precision := 0; suv double precision := 0; svv double precision := 0;
  sux double precision := 0; svx double precision := 0; suy double precision := 0; svy double precision := 0;
  u double precision; v double precision;
  det double precision;
  a double precision; b double precision; c double precision; d double precision; e double precision; f double precision;
  px double precision; py double precision; plat double precision; plng double precision;
  err double precision; emax double precision := 0; ssq double precision := 0;
  residus jsonb := '[]'::jsonb;
BEGIN
  IF p_points IS NULL OR jsonb_typeof(p_points) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Points de calage : tableau attendu' USING ERRCODE = '22023';
  END IF;
  n := jsonb_array_length(p_points);
  IF n < 3 THEN
    RAISE EXCEPTION 'Au moins 3 points de calage sont necessaires (4 ou plus pour mesurer l''erreur)' USING ERRCODE = '22023';
  END IF;
  IF n > 50 THEN
    RAISE EXCEPTION 'Au plus 50 points de calage' USING ERRCODE = '22023';
  END IF;
  FOR p IN SELECT value FROM jsonb_array_elements(p_points) LOOP
    IF jsonb_typeof(p) IS DISTINCT FROM 'object'
       OR jsonb_typeof(p -> 'x') IS DISTINCT FROM 'number' OR jsonb_typeof(p -> 'y') IS DISTINCT FROM 'number'
       OR jsonb_typeof(p -> 'lat') IS DISTINCT FROM 'number' OR jsonb_typeof(p -> 'lng') IS DISTINCT FROM 'number' THEN
      RAISE EXCEPTION 'Point de calage incomplet : x, y, lat et lng numeriques attendus' USING ERRCODE = '22023';
    END IF;
    v_x := (p ->> 'x')::double precision; v_y := (p ->> 'y')::double precision;
    v_lat := (p ->> 'lat')::double precision; v_lng := (p ->> 'lng')::double precision;
    IF v_x < 0 OR v_y < 0 OR v_x > 40000 OR v_y > 40000 THEN
      RAISE EXCEPTION 'Point de calage hors de l''image (pixels de 0 a 40000)' USING ERRCODE = '22023';
    END IF;
    IF abs(v_lat) > 85 OR abs(v_lng) > 180 THEN
      RAISE EXCEPTION 'Point de calage hors du domaine WGS 84 (latitude, longitude)' USING ERRCODE = '22023';
    END IF;
    xs := xs || v_x; ys := ys || v_y; lats := lats || v_lat; lngs := lngs || v_lng;
    gx := gx || (r * radians(v_lng));
    gy := gy || (r * ln(tan(pi() / 4 + radians(v_lat) / 2)));
  END LOOP;

  FOR i IN 1 .. n LOOP
    mx := mx + xs[i]; my := my + ys[i]; mgx := mgx + gx[i]; mgy := mgy + gy[i];
  END LOOP;
  mx := mx / n; my := my / n; mgx := mgx / n; mgy := mgy / n;
  FOR i IN 1 .. n LOOP
    u := xs[i] - mx; v := ys[i] - my;
    suu := suu + u * u; suv := suv + u * v; svv := svv + v * v;
    sux := sux + u * (gx[i] - mgx); svx := svx + v * (gx[i] - mgx);
    suy := suy + u * (gy[i] - mgy); svy := svy + v * (gy[i] - mgy);
  END LOOP;
  det := suu * svv - suv * suv;
  IF suu <= 0 OR svv <= 0 OR det <= 1e-9 * suu * svv THEN
    RAISE EXCEPTION 'Points de l''image alignes ou confondus : choisir au moins 3 points ecartes et non alignes' USING ERRCODE = '22023';
  END IF;
  a := (sux * svv - svx * suv) / det;
  b := (suu * svx - suv * sux) / det;
  d := (suy * svv - svy * suv) / det;
  e := (suu * svy - suv * suy) / det;
  c := mgx - a * mx - b * my;
  f := mgy - d * mx - e * my;
  IF abs(a * e - b * d) <= 1e-9 * (a * a + b * b + d * d + e * e) THEN
    RAISE EXCEPTION 'Points de la carte alignes ou confondus : la transformation serait degeneree' USING ERRCODE = '22023';
  END IF;

  FOR i IN 1 .. n LOOP
    px := a * xs[i] + b * ys[i] + c;
    py := d * xs[i] + e * ys[i] + f;
    plng := degrees(px / r);
    plat := degrees(2 * atan(exp(py / r)) - pi() / 2);
    err := extensions.st_distance(
      extensions.geography(extensions.st_setsrid(extensions.st_makepoint(plng, plat), 4326)),
      extensions.geography(extensions.st_setsrid(extensions.st_makepoint(lngs[i], lats[i]), 4326)));
    emax := greatest(emax, err);
    ssq := ssq + err * err;
    residus := residus || jsonb_build_array(jsonb_build_object('rang', i, 'erreur_m', round(err::numeric, 2)));
  END LOOP;

  RETURN jsonb_build_object(
    'transformation', jsonb_build_object('a', a, 'b', b, 'c', c, 'd', d, 'e', e, 'f', f, 'repere', 'EPSG:3857'),
    'residus', residus,
    'erreur_max_m', round(emax::numeric, 2),
    'erreur_rms_m', round(sqrt(ssq / n)::numeric, 2),
    'nombre_points', n,
    'controle', n > 3);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.plan_calculer_calage(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.plan_calculer_calage(jsonb) TO authenticated, service_role;
COMMENT ON FUNCTION public.plan_calculer_calage(jsonb) IS 'D-206 : transformation affine pixel -> EPSG:3857 par moindres carres, residus geodesiques par point (metres). Sans ecriture.';

-- ===================================================================
-- 3. Seuil d'erreur (reglage, sans valeur par defaut)
-- ===================================================================

CREATE OR REPLACE FUNCTION public.plans_seuil_calage_m()
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT CASE WHEN jsonb_typeof(s.value -> 'value') = 'number' THEN (s.value ->> 'value')::numeric END
    FROM public.settings s WHERE s.key = 'plans_calage_erreur_max_m';
$$;
REVOKE EXECUTE ON FUNCTION public.plans_seuil_calage_m() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.plans_seuil_calage_m() TO authenticated, service_role;

-- p_seuil_m NULL : aucun seuil (l'erreur est seulement affichee).
CREATE OR REPLACE FUNCTION public.definir_seuil_calage_plans(p_seuil_m numeric, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
  v_avant numeric := public.plans_seuil_calage_m();
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Seuil de calage reserve a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF v_motif IS NULL OR char_length(v_motif) < 3 THEN
    RAISE EXCEPTION 'Motif obligatoire (3 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  IF p_seuil_m IS NOT NULL AND (p_seuil_m <= 0 OR p_seuil_m > 100000) THEN
    RAISE EXCEPTION 'Seuil : nombre de metres superieur a 0 et au plus 100000, ou aucune valeur' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.settings (key, value, category, description, updated_by)
  VALUES ('plans_calage_erreur_max_m', jsonb_build_object('value', p_seuil_m), 'cartographie',
          'Erreur residuelle maximale admise au calage d''un plan de site, en metres (D-206) ; vide : erreur seulement affichee', auth.uid())
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_by = EXCLUDED.updated_by;
  PERFORM public.journaliser_cartographie('seuil_calage', NULL, NULL, 'seuil',
    jsonb_build_object('seuil_m', v_avant), jsonb_build_object('seuil_m', p_seuil_m), v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_seuil_calage_plans(numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_seuil_calage_plans(numeric, text) TO authenticated, service_role;

-- ===================================================================
-- 4. Table des plans
-- ===================================================================

CREATE TABLE IF NOT EXISTS public.plans_site (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  site_id uuid NOT NULL REFERENCES public.sites(id),
  nom text NOT NULL CHECK (char_length(btrim(nom)) BETWEEN 2 AND 200),
  source_document text NOT NULL CHECK (char_length(btrim(source_document)) BETWEEN 2 AND 300),
  date_document date,
  piece_jointe_id uuid REFERENCES public.pieces_jointes(id),
  largeur_px integer CHECK (largeur_px BETWEEN 1 AND 40000),
  hauteur_px integer CHECK (hauteur_px BETWEEN 1 AND 40000),
  points_calage jsonb,
  transformation jsonb,
  residus jsonb,
  erreur_max_m numeric,
  erreur_rms_m numeric,
  seuil_applique_m numeric,
  opacite_defaut numeric NOT NULL DEFAULT 0.6 CHECK (opacite_defaut > 0 AND opacite_defaut <= 1),
  statut text NOT NULL DEFAULT 'brouillon' CHECK (statut IN ('brouillon', 'valide', 'retire')),
  cree_par uuid NOT NULL REFERENCES auth.users(id),
  cree_le timestamptz NOT NULL DEFAULT now(),
  cale_par uuid REFERENCES auth.users(id),
  cale_le timestamptz,
  valide_par uuid REFERENCES auth.users(id),
  valide_le timestamptz,
  retire_par uuid REFERENCES auth.users(id),
  retire_le timestamptz,
  motif_retrait text,
  CONSTRAINT plans_site_image CHECK ((piece_jointe_id IS NULL) = (largeur_px IS NULL) AND (largeur_px IS NULL) = (hauteur_px IS NULL)),
  CONSTRAINT plans_site_calage CHECK ((points_calage IS NULL) = (transformation IS NULL)
    AND (transformation IS NULL) = (cale_par IS NULL) AND (transformation IS NULL OR piece_jointe_id IS NOT NULL)),
  CONSTRAINT plans_site_valide CHECK (statut <> 'valide' OR (transformation IS NOT NULL AND valide_par IS NOT NULL)),
  CONSTRAINT plans_site_separation CHECK (valide_par IS NULL OR (valide_par <> cree_par AND valide_par IS DISTINCT FROM cale_par)),
  CONSTRAINT plans_site_retrait CHECK ((statut = 'retire') = (retire_le IS NOT NULL)
    AND (retire_le IS NULL OR char_length(btrim(coalesce(motif_retrait, ''))) >= 3))
);
CREATE INDEX IF NOT EXISTS plans_site_site_idx ON public.plans_site (site_id, statut);
COMMENT ON TABLE public.plans_site IS 'D-206 : plans de site (image en piece jointe privee) recales par transformation affine pixel -> EPSG:3857 ; brouillon, valide par une autre personne que l''auteur et que la personne qui a cale, retrait motive ; jamais de suppression.';

CREATE OR REPLACE FUNCTION public.garde_plans_site()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF TG_OP IN ('DELETE', 'TRUNCATE') THEN
    RAISE EXCEPTION 'Un plan de site ne se supprime pas : retrait motive seulement' USING ERRCODE = '42501';
  END IF;
  IF OLD.statut = 'retire' THEN
    RAISE EXCEPTION 'Plan retire : definitif' USING ERRCODE = '42501';
  END IF;
  IF OLD.statut = 'valide' AND (
       (to_jsonb(NEW) - ARRAY['statut', 'retire_par', 'retire_le', 'motif_retrait', 'opacite_defaut'])
       IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['statut', 'retire_par', 'retire_le', 'motif_retrait', 'opacite_defaut'])
       OR NEW.statut NOT IN ('valide', 'retire')) THEN
    RAISE EXCEPTION 'Plan valide : seuls l''opacite et le retrait sont modifiables (creer un nouveau plan)' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.garde_plans_site() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS garde_plans_site ON public.plans_site;
CREATE TRIGGER garde_plans_site BEFORE UPDATE OR DELETE ON public.plans_site
  FOR EACH ROW EXECUTE FUNCTION public.garde_plans_site();
DROP TRIGGER IF EXISTS garde_plans_site_vidage ON public.plans_site;
CREATE TRIGGER garde_plans_site_vidage BEFORE TRUNCATE ON public.plans_site
  FOR EACH STATEMENT EXECUTE FUNCTION public.garde_plans_site();

-- Lecture : perimetre du site ; brouillon et retire reserves au module
-- settings et a l'administrateur ; plan valide pour les modules a carte.
CREATE OR REPLACE FUNCTION public.plan_site_lisible(p_site uuid, p_statut text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT public.site_permis(p_site)
     AND (public.is_admin() OR public.has_module_view('settings')
          OR (p_statut = 'valide' AND (public.has_module_view('gps_tracking') OR public.has_module_view('trips'))));
$$;
REVOKE EXECUTE ON FUNCTION public.plan_site_lisible(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.plan_site_lisible(uuid, text) TO authenticated, service_role;

ALTER TABLE public.plans_site ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.plans_site FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.plans_site TO authenticated;
GRANT ALL ON public.plans_site TO service_role;
DROP POLICY IF EXISTS lecture ON public.plans_site;
CREATE POLICY lecture ON public.plans_site FOR SELECT TO authenticated
  USING (public.plan_site_lisible(site_id, statut));

-- ===================================================================
-- 5. Fonctions d'ecriture
-- ===================================================================

CREATE OR REPLACE FUNCTION public.plan_exiger_ecriture(p_site uuid)
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Connexion requise' USING ERRCODE = '42501';
  END IF;
  IF NOT (public.is_admin() OR public.has_module_write('settings')) THEN
    RAISE EXCEPTION 'Droit d''ecriture du referentiel des sites (settings) requis' USING ERRCODE = '42501';
  END IF;
  IF NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.plan_exiger_ecriture(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.plan_instantane(p public.plans_site)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT jsonb_build_object('statut', p.statut, 'nom', p.nom, 'source_document', p.source_document, 'date_document', p.date_document,
    'piece_jointe_id', p.piece_jointe_id, 'largeur_px', p.largeur_px, 'hauteur_px', p.hauteur_px,
    'points_calage', p.points_calage, 'transformation', p.transformation, 'residus', p.residus,
    'erreur_max_m', p.erreur_max_m, 'erreur_rms_m', p.erreur_rms_m, 'seuil_applique_m', p.seuil_applique_m,
    'opacite_defaut', p.opacite_defaut);
$$;
REVOKE EXECUTE ON FUNCTION public.plan_instantane(public.plans_site) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.creer_plan_site(p_site uuid, p_nom text, p_source text, p_date date DEFAULT NULL,
  p_opacite numeric DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  n public.plans_site;
BEGIN
  PERFORM public.plan_exiger_ecriture(p_site);
  IF NOT EXISTS (SELECT 1 FROM public.sites s WHERE s.id = p_site) THEN
    RAISE EXCEPTION 'Site introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF char_length(btrim(coalesce(p_nom, ''))) < 2 THEN
    RAISE EXCEPTION 'Nom du plan obligatoire' USING ERRCODE = '22023';
  END IF;
  IF char_length(btrim(coalesce(p_source, ''))) < 2 THEN
    RAISE EXCEPTION 'Source du document obligatoire (qui l''a fourni, reference)' USING ERRCODE = '22023';
  END IF;
  IF p_date IS NOT NULL AND p_date > current_date THEN
    RAISE EXCEPTION 'Date du document dans le futur' USING ERRCODE = '22023';
  END IF;
  IF p_opacite IS NOT NULL AND (p_opacite <= 0 OR p_opacite > 1) THEN
    RAISE EXCEPTION 'Opacite entre 0 (exclu) et 1' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.plans_site (site_id, nom, source_document, date_document, opacite_defaut, cree_par)
  VALUES (p_site, btrim(p_nom), btrim(p_source), p_date, coalesce(p_opacite, 0.6), auth.uid())
  RETURNING * INTO n;
  PERFORM public.journaliser_cartographie('plan_site', n.id, n.site_id, 'creation', NULL, public.plan_instantane(n), NULL);
  RETURN n.id;
END;
$$;

-- Image du plan : piece jointe deposee (D-083) sur ce plan, image raster.
-- Les dimensions sont celles de l'image decodee par le navigateur ; une
-- nouvelle image efface le calage (les points sont en pixels).
CREATE OR REPLACE FUNCTION public.rattacher_image_plan(p_plan uuid, p_piece uuid, p_largeur integer, p_hauteur integer,
  p_motif text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  p public.plans_site;
  n public.plans_site;
  pj public.pieces_jointes;
BEGIN
  SELECT * INTO p FROM public.plans_site WHERE id = p_plan FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Plan introuvable' USING ERRCODE = 'P0002'; END IF;
  PERFORM public.plan_exiger_ecriture(p.site_id);
  IF p.statut <> 'brouillon' THEN
    RAISE EXCEPTION 'Plan % : image non modifiable (creer un nouveau plan)', p.statut USING ERRCODE = '22023';
  END IF;
  SELECT * INTO pj FROM public.pieces_jointes WHERE id = p_piece;
  IF NOT FOUND OR pj.objet_type <> 'plan_site' OR pj.objet_id <> p_plan THEN
    RAISE EXCEPTION 'Piece jointe introuvable sur ce plan' USING ERRCODE = 'P0002';
  END IF;
  IF pj.statut <> 'deposee' OR pj.annule_le IS NOT NULL THEN
    RAISE EXCEPTION 'Piece jointe non deposee ou annulee' USING ERRCODE = '22023';
  END IF;
  IF pj.type_mime NOT IN ('image/jpeg', 'image/png', 'image/webp') THEN
    RAISE EXCEPTION 'Image raster attendue (jpeg, png ou webp) : convertir un PDF en image avant le depot' USING ERRCODE = '22023';
  END IF;
  IF p_largeur IS NULL OR p_hauteur IS NULL OR p_largeur NOT BETWEEN 1 AND 40000 OR p_hauteur NOT BETWEEN 1 AND 40000 THEN
    RAISE EXCEPTION 'Dimensions de l''image en pixels invalides' USING ERRCODE = '22023';
  END IF;
  IF p.piece_jointe_id IS NOT NULL AND nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Motif obligatoire pour remplacer l''image (le calage sera efface)' USING ERRCODE = '22023';
  END IF;
  UPDATE public.plans_site SET piece_jointe_id = p_piece, largeur_px = p_largeur, hauteur_px = p_hauteur,
         points_calage = NULL, transformation = NULL, residus = NULL, erreur_max_m = NULL, erreur_rms_m = NULL,
         seuil_applique_m = NULL, cale_par = NULL, cale_le = NULL
   WHERE id = p_plan RETURNING * INTO n;
  PERFORM public.journaliser_cartographie('plan_site', p_plan, p.site_id, 'image', public.plan_instantane(p), public.plan_instantane(n), p_motif);
END;
$$;

CREATE OR REPLACE FUNCTION public.enregistrer_calage_plan(p_plan uuid, p_points jsonb, p_motif text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  p public.plans_site;
  n public.plans_site;
  v_calcul jsonb;
  v_seuil numeric := public.plans_seuil_calage_m();
  q jsonb;
BEGIN
  SELECT * INTO p FROM public.plans_site WHERE id = p_plan FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Plan introuvable' USING ERRCODE = 'P0002'; END IF;
  PERFORM public.plan_exiger_ecriture(p.site_id);
  IF p.statut <> 'brouillon' THEN
    RAISE EXCEPTION 'Plan % : calage non modifiable (creer un nouveau plan)', p.statut USING ERRCODE = '22023';
  END IF;
  IF p.piece_jointe_id IS NULL THEN
    RAISE EXCEPTION 'Deposer l''image du plan avant le calage' USING ERRCODE = '22023';
  END IF;
  v_calcul := public.plan_calculer_calage(p_points);
  FOR q IN SELECT value FROM jsonb_array_elements(p_points) LOOP
    IF (q ->> 'x')::numeric > p.largeur_px OR (q ->> 'y')::numeric > p.hauteur_px THEN
      RAISE EXCEPTION 'Point de calage hors de l''image (% x % pixels)', p.largeur_px, p.hauteur_px USING ERRCODE = '22023';
    END IF;
  END LOOP;
  IF v_seuil IS NOT NULL AND (v_calcul ->> 'erreur_max_m')::numeric > v_seuil THEN
    RAISE EXCEPTION 'Calage refuse : erreur residuelle maximale % m superieure au seuil de % m (revoir ou ajouter des points)',
      v_calcul ->> 'erreur_max_m', v_seuil USING ERRCODE = '22023';
  END IF;
  UPDATE public.plans_site SET
    points_calage = (SELECT jsonb_agg(jsonb_build_object('x', (e ->> 'x')::numeric, 'y', (e ->> 'y')::numeric,
                       'lat', (e ->> 'lat')::numeric, 'lng', (e ->> 'lng')::numeric,
                       'libelle', nullif(btrim(coalesce(e ->> 'libelle', '')), '')) ORDER BY o)
                       FROM jsonb_array_elements(p_points) WITH ORDINALITY AS t(e, o)),
    transformation = v_calcul -> 'transformation', residus = v_calcul -> 'residus',
    erreur_max_m = (v_calcul ->> 'erreur_max_m')::numeric, erreur_rms_m = (v_calcul ->> 'erreur_rms_m')::numeric,
    seuil_applique_m = v_seuil, cale_par = auth.uid(), cale_le = now()
   WHERE id = p_plan RETURNING * INTO n;
  PERFORM public.journaliser_cartographie('plan_site', p_plan, p.site_id, 'calage', public.plan_instantane(p), public.plan_instantane(n), p_motif);
  RETURN v_calcul;
END;
$$;

CREATE OR REPLACE FUNCTION public.valider_plan_site(p_plan uuid, p_motif text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  p public.plans_site;
  n public.plans_site;
  v_seuil numeric := public.plans_seuil_calage_m();
BEGIN
  SELECT * INTO p FROM public.plans_site WHERE id = p_plan FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Plan introuvable' USING ERRCODE = 'P0002'; END IF;
  PERFORM public.plan_exiger_ecriture(p.site_id);
  IF p.statut <> 'brouillon' THEN
    RAISE EXCEPTION 'Plan deja % : validation impossible', p.statut USING ERRCODE = '22023';
  END IF;
  IF p.transformation IS NULL THEN
    RAISE EXCEPTION 'Plan non cale : enregistrer le calage avant la validation' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.pieces_jointes pj
                  WHERE pj.id = p.piece_jointe_id AND pj.statut = 'deposee' AND pj.annule_le IS NULL) THEN
    RAISE EXCEPTION 'Image du plan non deposee ou annulee : deposer une nouvelle image et recaler' USING ERRCODE = '22023';
  END IF;
  IF auth.uid() = p.cree_par OR auth.uid() = p.cale_par THEN
    RAISE EXCEPTION 'Separation des taches : le plan est valide par une autre personne que son auteur et que la personne qui l''a cale'
      USING ERRCODE = '42501';
  END IF;
  IF v_seuil IS NOT NULL AND p.erreur_max_m > v_seuil THEN
    RAISE EXCEPTION 'Validation refusee : erreur residuelle maximale % m superieure au seuil en vigueur de % m', p.erreur_max_m, v_seuil
      USING ERRCODE = '22023';
  END IF;
  UPDATE public.plans_site SET statut = 'valide', valide_par = auth.uid(), valide_le = now() WHERE id = p_plan RETURNING * INTO n;
  PERFORM public.journaliser_cartographie('plan_site', p_plan, p.site_id, 'validation', public.plan_instantane(p), public.plan_instantane(n), p_motif);
END;
$$;

CREATE OR REPLACE FUNCTION public.retirer_plan_site(p_plan uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  p public.plans_site;
  n public.plans_site;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
BEGIN
  SELECT * INTO p FROM public.plans_site WHERE id = p_plan FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Plan introuvable' USING ERRCODE = 'P0002'; END IF;
  PERFORM public.plan_exiger_ecriture(p.site_id);
  IF p.statut = 'retire' THEN RAISE EXCEPTION 'Plan deja retire' USING ERRCODE = '22023'; END IF;
  IF v_motif IS NULL OR char_length(v_motif) < 3 THEN
    RAISE EXCEPTION 'Motif de retrait obligatoire (3 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  UPDATE public.plans_site SET statut = 'retire', retire_par = auth.uid(), retire_le = now(), motif_retrait = v_motif
   WHERE id = p_plan RETURNING * INTO n;
  PERFORM public.journaliser_cartographie('plan_site', p_plan, p.site_id, 'retrait', public.plan_instantane(p), public.plan_instantane(n), v_motif);
END;
$$;

CREATE OR REPLACE FUNCTION public.definir_opacite_plan(p_plan uuid, p_opacite numeric)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  p public.plans_site;
  n public.plans_site;
BEGIN
  SELECT * INTO p FROM public.plans_site WHERE id = p_plan FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Plan introuvable' USING ERRCODE = 'P0002'; END IF;
  PERFORM public.plan_exiger_ecriture(p.site_id);
  IF p.statut = 'retire' THEN RAISE EXCEPTION 'Plan retire' USING ERRCODE = '22023'; END IF;
  IF p_opacite IS NULL OR p_opacite <= 0 OR p_opacite > 1 THEN
    RAISE EXCEPTION 'Opacite entre 0 (exclu) et 1' USING ERRCODE = '22023';
  END IF;
  UPDATE public.plans_site SET opacite_defaut = p_opacite WHERE id = p_plan RETURNING * INTO n;
  PERFORM public.journaliser_cartographie('plan_site', p_plan, p.site_id, 'opacite',
    jsonb_build_object('opacite_defaut', p.opacite_defaut), jsonb_build_object('opacite_defaut', n.opacite_defaut), NULL);
END;
$$;

DO $$
DECLARE s text;
BEGIN
  FOREACH s IN ARRAY ARRAY[
    'public.creer_plan_site(uuid, text, text, date, numeric)',
    'public.rattacher_image_plan(uuid, uuid, integer, integer, text)',
    'public.enregistrer_calage_plan(uuid, jsonb, text)',
    'public.valider_plan_site(uuid, text)',
    'public.retirer_plan_site(uuid, text)',
    'public.definir_opacite_plan(uuid, numeric)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon', s);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role', s);
  END LOOP;
END $$;

-- Lecture : plans du perimetre avec le chemin du fichier (lisible si le
-- plan l'est, piece_objet_lisible) et le seuil en vigueur.
CREATE OR REPLACE VIEW public.v_plans_site WITH (security_invoker = true) AS
SELECT p.id, p.site_id, s.name AS site_nom, p.nom, p.source_document, p.date_document, p.statut,
       p.piece_jointe_id, pj.chemin, pj.nom AS fichier_nom, pj.type_mime, p.largeur_px, p.hauteur_px,
       p.points_calage, p.transformation, p.residus, p.erreur_max_m, p.erreur_rms_m, p.seuil_applique_m,
       public.plans_seuil_calage_m() AS seuil_en_vigueur_m, p.opacite_defaut,
       p.cree_par, pc.full_name AS cree_par_nom, p.cree_le, p.cale_par, pk.full_name AS cale_par_nom, p.cale_le,
       p.valide_par, pv.full_name AS valide_par_nom, p.valide_le, p.retire_le, p.motif_retrait
  FROM public.plans_site p
  JOIN public.sites s ON s.id = p.site_id
  LEFT JOIN public.pieces_jointes pj ON pj.id = p.piece_jointe_id
  LEFT JOIN public.profiles pc ON pc.id = p.cree_par
  LEFT JOIN public.profiles pk ON pk.id = p.cale_par
  LEFT JOIN public.profiles pv ON pv.id = p.valide_par;
COMMENT ON VIEW public.v_plans_site IS 'D-206 : plans de site du perimetre (droits de l''appelant), fichier, calage, erreurs et seuil en vigueur.';
REVOKE ALL ON public.v_plans_site FROM PUBLIC, anon;
GRANT SELECT ON public.v_plans_site TO authenticated, service_role;

-- ===================================================================
-- 6. Pieces jointes : objet plan_site
-- ===================================================================

DO $$
DECLARE c record;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.pieces_jointes'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) LIKE '%objet_type%' LOOP
    EXECUTE format('ALTER TABLE public.pieces_jointes DROP CONSTRAINT %I', c.conname);
  END LOOP;
END $$;
ALTER TABLE public.pieces_jointes ADD CONSTRAINT pieces_jointes_objet_type_check
  CHECK (objet_type IN ('voyage', 'ticket_pesee_cbg', 'releve_compteur', 'releve_cbg',
                        'livraison_carburant_cbg', 'document',
                        'pneu', 'pneu_inspection', 'pneu_intervention', 'cachet', 'fiche', 'evenement_operationnel',
                        'plan_site'));

-- piece_resoudre_objet : reprise de 20261203110000, type plan_site ajoute.
CREATE OR REPLACE FUNCTION public.piece_resoudre_objet(
  p_objet_type text, p_objet_id uuid,
  OUT trouve boolean, OUT module text, OUT site_id uuid, OUT permis boolean
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_dep uuid; v_arr uuid; v_tire_ligne public.tires; v_veh uuid; v_statut text;
BEGIN
  trouve := false; permis := false; module := NULL; site_id := NULL;
  IF p_objet_type = 'voyage' THEN
    SELECT t.departure_site_id, t.arrival_site_id INTO v_dep, v_arr FROM public.trips t WHERE t.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; site_id := coalesce(v_arr, v_dep);
      permis := public.site_permis(v_dep) OR public.site_permis(v_arr); END IF;
  ELSIF p_objet_type = 'ticket_pesee_cbg' THEN
    SELECT t.departure_site_id, t.arrival_site_id, k.site_id INTO v_dep, v_arr, site_id
      FROM public.tickets_pesee_cbg k JOIN public.trips t ON t.id = k.trip_id WHERE k.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; permis := public.site_permis(v_dep) OR public.site_permis(v_arr); END IF;
  ELSIF p_objet_type = 'releve_compteur' THEN
    SELECT v.site_id INTO site_id FROM public.releves_compteur r JOIN public.vehicles v ON v.id = r.vehicle_id WHERE r.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'releve_cbg' THEN
    SELECT r.site_id INTO site_id FROM public.releves_cbg r WHERE r.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'livraison_carburant_cbg' THEN
    SELECT l.site_id INTO site_id FROM public.livraisons_carburant_cbg l WHERE l.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'fuel'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'pneu' THEN
    SELECT * INTO v_tire_ligne FROM public.tires WHERE id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_tire_ligne.vehicle_id), v_tire_ligne.site_id);
      permis := public.pneu_permis(v_tire_ligne.vehicle_id, v_tire_ligne.site_id); END IF;
  ELSIF p_objet_type = 'pneu_inspection' THEN
    SELECT tr.* INTO v_tire_ligne FROM public.pneus_inspections d JOIN public.tires tr ON tr.id = d.tire_id WHERE d.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_tire_ligne.vehicle_id), v_tire_ligne.site_id);
      permis := public.pneu_permis(v_tire_ligne.vehicle_id, v_tire_ligne.site_id); END IF;
  ELSIF p_objet_type = 'pneu_intervention' THEN
    SELECT tr.* INTO v_tire_ligne FROM public.pneus_interventions i JOIN public.tires tr ON tr.id = i.tire_id WHERE i.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_tire_ligne.vehicle_id), v_tire_ligne.site_id);
      permis := public.pneu_permis(v_tire_ligne.vehicle_id, v_tire_ligne.site_id); END IF;
  ELSIF p_objet_type = 'document' THEN
    SELECT d.site_id, d.module INTO site_id, module FROM public.documents d WHERE d.id = p_objet_id;
    IF FOUND THEN trouve := true; permis := public.document_permis(p_objet_id); END IF;
  ELSIF p_objet_type = 'cachet' THEN
    SELECT c.id INTO site_id FROM public.documents_cachets c WHERE c.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'settings'; site_id := NULL; permis := public.is_admin(); END IF;
  ELSIF p_objet_type = 'fiche' THEN
    SELECT f.site_id, public.fiche_module(f.type) INTO site_id, module FROM public.fiches_terrain f WHERE f.id = p_objet_id;
    IF FOUND THEN trouve := true; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'evenement_operationnel' THEN
    -- D-159 : photo d'un evenement ; compte : perimetre site et camion.
    SELECT e.site_id, e.module, e.vehicle_id INTO site_id, module, v_veh FROM public.evenements_operationnels e WHERE e.id = p_objet_id;
    IF FOUND THEN trouve := true;
      permis := public.site_permis(site_id) AND (v_veh IS NULL OR public.vehicule_permis(v_veh)); END IF;
  ELSIF p_objet_type = 'plan_site' THEN
    -- D-206 : image d'un plan de site ; depot seulement sur un brouillon.
    SELECT ps.site_id, ps.statut INTO site_id, v_statut FROM public.plans_site ps WHERE ps.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'settings'; permis := public.site_permis(site_id) AND v_statut = 'brouillon'; END IF;
  END IF;
  permis := coalesce(permis, false);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) TO service_role;

-- piece_objet_lisible : reprise de 20261203110000, type plan_site ajoute.
CREATE OR REPLACE FUNCTION public.piece_objet_lisible(p_objet_type text, p_objet_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  IF p_objet_type = 'voyage' THEN
    RETURN (public.has_module_view('trips') OR public.is_admin()) AND public.voyage_permis(p_objet_id)
       AND EXISTS (SELECT 1 FROM public.trips t WHERE t.id = p_objet_id);
  ELSIF p_objet_type = 'ticket_pesee_cbg' THEN
    RETURN (public.has_module_view('trips') OR public.has_module_view('invoices') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.tickets_pesee_cbg k WHERE k.id = p_objet_id AND public.voyage_permis(k.trip_id));
  ELSIF p_objet_type = 'releve_compteur' THEN
    RETURN (public.has_module_view('trips') OR public.has_module_view('contracts'))
       AND EXISTS (SELECT 1 FROM public.releves_compteur r WHERE r.id = p_objet_id AND public.vehicule_permis(r.vehicle_id));
  ELSIF p_objet_type = 'releve_cbg' THEN
    RETURN (public.has_module_view('trips') OR public.has_module_view('invoices') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.releves_cbg r WHERE r.id = p_objet_id AND public.site_permis(r.site_id));
  ELSIF p_objet_type = 'livraison_carburant_cbg' THEN
    RETURN (public.has_module_view('fuel') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.livraisons_carburant_cbg l WHERE l.id = p_objet_id AND public.site_permis(l.site_id));
  ELSIF p_objet_type = 'document' THEN
    RETURN public.document_permis(p_objet_id);
  ELSIF p_objet_type = 'pneu' THEN
    RETURN public.pneus_lecture_permise()
       AND EXISTS (SELECT 1 FROM public.tires t WHERE t.id = p_objet_id AND public.pneu_permis(t.vehicle_id, t.site_id));
  ELSIF p_objet_type = 'pneu_inspection' THEN
    RETURN public.pneus_lecture_permise()
       AND EXISTS (SELECT 1 FROM public.pneus_inspections d JOIN public.tires t ON t.id = d.tire_id
                    WHERE d.id = p_objet_id AND public.pneu_permis(t.vehicle_id, t.site_id));
  ELSIF p_objet_type = 'pneu_intervention' THEN
    RETURN public.pneus_lecture_permise()
       AND EXISTS (SELECT 1 FROM public.pneus_interventions i JOIN public.tires t ON t.id = i.tire_id
                    WHERE i.id = p_objet_id AND public.pneu_permis(t.vehicle_id, t.site_id));
  ELSIF p_objet_type = 'cachet' THEN
    RETURN public.is_admin()
        OR EXISTS (SELECT 1 FROM public.documents_cachets c WHERE c.id = p_objet_id AND c.responsable = auth.uid());
  ELSIF p_objet_type = 'fiche' THEN
    RETURN EXISTS (SELECT 1 FROM public.fiches_terrain f WHERE f.id = p_objet_id AND public.site_permis(f.site_id)
                    AND (public.has_module_view(public.fiche_module(f.type)) OR public.is_admin()));
  ELSIF p_objet_type = 'evenement_operationnel' THEN
    RETURN public.evenement_id_lisible(p_objet_id);
  ELSIF p_objet_type = 'plan_site' THEN
    -- D-206 : lisible si le plan l'est (politique de plans_site).
    RETURN EXISTS (SELECT 1 FROM public.plans_site ps WHERE ps.id = p_objet_id AND public.plan_site_lisible(ps.site_id, ps.statut));
  END IF;
  RETURN false;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) TO authenticated, service_role;
