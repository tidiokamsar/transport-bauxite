/*
  Intelligence flotte, historique des trajets, georeperage et referentiel
  geographique unique (lots 6 et 7 du cahier directeur, D-158).

  Prerequis : PostGIS dans le schema `extensions` (lot 5, D-156). Le repli
  sans PostGIS de D-156 couvrait la reception des positions ; les zones, les
  trajets et les evenements geographiques exigent PostGIS : la migration
  s'arrete avec un message explicite s'il est absent.

  LOT 6
  1. Etats calcules cote serveur, a partir des positions QUALIFIEES
     seulement (`gps_position_qualifiee` : qualite `bonne` ou `ancienne` ;
     `imprecise`, `aberrante` et `non_qualifiee` exclues), quatre dimensions
     distinctes (CDC 5.3) dans `v_etats_flotte` (droits de l'appelant) :
     deplacement (mouvement, arret, immobilisation_prolongee, inconnu), GPS
     et communication (actif, imprecis, ancien, indisponible, hors_ligne),
     etat operationnel (repris de la flotte, des immobilisations, des voyages
     et des postes ; jamais deduit du GPS) et ecart entre les deux. Seuils
     `gps_*` (settings, entiers, deja valides par `valider_reglage`).
  2. Trajets : `trajet_positions`, `trajets_camion`, `arrets_camion`
     (SECURITY INVOKER : la RLS D-151 des positions s'applique). Positions
     qualifiees seulement, coupure au-dela de `gps_trajet_coupure_minutes`
     (jamais d'interpolation : un trou coupe le trajet), arrets d'au moins
     `gps_arret_minimum_minutes`, distance PostGIS (geographie) marquee
     `estimee_gps_non_facturable` (D-033, D-150).

  LOT 7
  3. Referentiel unique : `infrastructures_site` (D-047) recoit les zones
     (attente, depot d'engins, interdite, temporaire, perimetre de site,
     poste de controle) et les routes et troncons, avec geometrie PostGIS
     (polygone, ligne), statut, periode de validite, regles d'alerte et
     historique append-only `infrastructures_site_versions`. Ecriture par
     `enregistrer_zone_site` et `changer_statut_zone_site` seulement (droit
     d'ecriture settings ou exploitation, ou administrateur, et
     `site_permis`). Les lignes de `geofence_zones` sont reprises sans perte
     (ligne d'origine conservee dans `reprise`) ; `geofence_zones` et les
     tables geofence_* passent « non reprises » en lecture (aucune
     suppression, ecritures retirees aux comptes).
  4. Evenements geographiques calcules COTE SERVEUR
     (`evenements_geographiques`) : entree et sortie d'un camion dans une
     zone polygonale, presence (duree) a la sortie, horodates a l'heure de
     CAPTURE, sans doublon (hysteresis : `gps_hysteresis_positions`
     observations consecutives et marge `gps_hysteresis_m` a la sortie),
     calcules a chaque reception de positions (declencheur d'instruction).
     Indices seulement : jamais une transition de voyage (CDC 10) ; affiches
     dans le voyage par `v_evenements_geographiques.trip_id` (fenetre
     physique du voyage, `v_voyage_fenetres`). Alerte par le registre D-068
     (regles `geo_entree_zone`, `geo_sortie_zone` du catalogue) seulement
     si la zone le demande (`alerte_entree`, `alerte_sortie`).

  Chaque objet repris part de sa derniere definition, citee en tete de bloc.
  Additive et idempotente (rejouee deux fois).
*/

-- 0. Prerequis -----------------------------------------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_extension e JOIN pg_namespace n ON n.oid = e.extnamespace
                  WHERE e.extname = 'postgis' AND n.nspname = 'extensions') THEN
    RAISE EXCEPTION 'D-158 : PostGIS requis dans le schema extensions (lot 5, D-156)';
  END IF;
END $$;

-- Position qualifiee (D-158) : bonne ou transmise en differe (heure de
-- capture fiable) ; imprecise, aberrante et non qualifiee exclues.
CREATE OR REPLACE FUNCTION public.gps_position_qualifiee(p_qualite text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
SET search_path = ''
AS $$ SELECT p_qualite IN ('bonne', 'ancienne'); $$;
GRANT EXECUTE ON FUNCTION public.gps_position_qualifiee(text) TO authenticated, service_role;

-- Parametres lisibles : reprise de gps_parametres (20261203090000), avec les
-- seuils des lots 6 et 7.
CREATE OR REPLACE FUNCTION public.gps_parametres()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'fraicheur_recente_s', public.gps_parametre('gps_fraicheur_recente_secondes', 120),
    'fraicheur_hors_ligne_s', public.gps_parametre('gps_fraicheur_hors_ligne_secondes', 900),
    'arret_kmh', public.gps_parametre('gps_arret_kmh', 3),
    'precision_imprecise_m', public.gps_parametre('gps_precision_imprecise_m', 50),
    'rafraichissement_s', public.gps_parametre('gps_rafraichissement_secondes', 30),
    'immobilisation_prolongee_min', public.gps_parametre('gps_immobilisation_prolongee_minutes', 30),
    'rayon_arret_m', public.gps_parametre('gps_rayon_arret_m', 50),
    'trajet_coupure_min', public.gps_parametre('gps_trajet_coupure_minutes', 10),
    'arret_minimum_min', public.gps_parametre('gps_arret_minimum_minutes', 3),
    'trajet_periode_max_jours', public.gps_parametre('gps_trajet_periode_max_jours', 7),
    'hysteresis_positions', public.gps_parametre('gps_hysteresis_positions', 2),
    'hysteresis_m', public.gps_parametre('gps_hysteresis_m', 20),
    'tuiles_url', (SELECT s.value ->> 'value' FROM public.settings s WHERE s.key = 'carte_tuiles_url'),
    'couleurs', coalesce((SELECT s.value -> 'value' FROM public.settings s WHERE s.key = 'carte_couleurs'), '{}'::jsonb),
    'serveur_le', now());
$$;
REVOKE EXECUTE ON FUNCTION public.gps_parametres() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.gps_parametres() TO authenticated, service_role;

-- 1. Referentiel geographique unique : infrastructures_site (20261115230000,
--    20261120100000, 20261121170000) ------------------------------------------------
DO $$
DECLARE c text;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.infrastructures_site'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) LIKE '%point_chargement%' AND conname <> 'infrastructures_site_type_check' LOOP
    EXECUTE format('ALTER TABLE public.infrastructures_site DROP CONSTRAINT %I', c);
  END LOOP;
END $$;
ALTER TABLE public.infrastructures_site DROP CONSTRAINT IF EXISTS infrastructures_site_type_check;
ALTER TABLE public.infrastructures_site ADD CONSTRAINT infrastructures_site_type_check CHECK (type IN (
  'point_chargement', 'depot_reception', 'pont_bascule', 'station_carburant', 'atelier', 'zone_securite',
  'zone_attente', 'depot_engins', 'zone_interdite', 'zone_temporaire', 'perimetre_site', 'poste_controle',
  'route', 'troncon'));

ALTER TABLE public.infrastructures_site ADD COLUMN IF NOT EXISTS geom extensions.geometry(Geometry, 4326);
ALTER TABLE public.infrastructures_site ADD COLUMN IF NOT EXISTS statut text NOT NULL DEFAULT 'en_service';
ALTER TABLE public.infrastructures_site ADD COLUMN IF NOT EXISTS valide_du timestamptz;
ALTER TABLE public.infrastructures_site ADD COLUMN IF NOT EXISTS valide_au timestamptz;
ALTER TABLE public.infrastructures_site ADD COLUMN IF NOT EXISTS alerte_entree boolean NOT NULL DEFAULT false;
ALTER TABLE public.infrastructures_site ADD COLUMN IF NOT EXISTS alerte_sortie boolean NOT NULL DEFAULT false;
ALTER TABLE public.infrastructures_site ADD COLUMN IF NOT EXISTS presence_max_minutes integer;
ALTER TABLE public.infrastructures_site ADD COLUMN IF NOT EXISTS vitesse_max_kmh integer;
ALTER TABLE public.infrastructures_site ADD COLUMN IF NOT EXISTS couleur text;
ALTER TABLE public.infrastructures_site ADD COLUMN IF NOT EXISTS description text;
ALTER TABLE public.infrastructures_site ADD COLUMN IF NOT EXISTS modifie_par uuid REFERENCES auth.users(id);
ALTER TABLE public.infrastructures_site ADD COLUMN IF NOT EXISTS modifie_le timestamptz;
ALTER TABLE public.infrastructures_site ADD COLUMN IF NOT EXISTS geofence_zone_id uuid;
ALTER TABLE public.infrastructures_site ADD COLUMN IF NOT EXISTS reprise jsonb;
ALTER TABLE public.infrastructures_site ALTER COLUMN site_id DROP NOT NULL;
UPDATE public.infrastructures_site SET statut = 'archivee' WHERE NOT actif AND statut = 'en_service';

-- Categorie geographique d'un type (zone polygonale, voie lineaire, ouvrage).
CREATE OR REPLACE FUNCTION public.geo_categorie_type(p_type text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE
    WHEN p_type IN ('route', 'troncon') THEN 'voie'
    WHEN p_type IN ('zone_attente', 'depot_engins', 'zone_interdite', 'zone_temporaire', 'perimetre_site', 'poste_controle') THEN 'zone'
    ELSE 'ouvrage' END;
$$;
GRANT EXECUTE ON FUNCTION public.geo_categorie_type(text) TO authenticated, service_role;

ALTER TABLE public.infrastructures_site DROP CONSTRAINT IF EXISTS infrastructures_site_statut_check;
ALTER TABLE public.infrastructures_site ADD CONSTRAINT infrastructures_site_statut_check
  CHECK (statut IN ('en_service', 'suspendue', 'archivee') AND actif = (statut <> 'archivee'));
ALTER TABLE public.infrastructures_site DROP CONSTRAINT IF EXISTS infrastructures_site_site_requis;
ALTER TABLE public.infrastructures_site ADD CONSTRAINT infrastructures_site_site_requis
  CHECK (site_id IS NOT NULL OR public.geo_categorie_type(type) <> 'ouvrage');
ALTER TABLE public.infrastructures_site DROP CONSTRAINT IF EXISTS infrastructures_site_geometrie;
ALTER TABLE public.infrastructures_site ADD CONSTRAINT infrastructures_site_geometrie CHECK (
  (geom IS NULL OR (extensions.st_srid(geom) = 4326 AND extensions.st_isvalid(geom)))
  AND CASE public.geo_categorie_type(type)
        WHEN 'voie' THEN geom IS NOT NULL
             AND extensions.st_geometrytype(geom) IN ('ST_LineString', 'ST_MultiLineString', 'ST_Polygon', 'ST_MultiPolygon')
        WHEN 'zone' THEN geom IS NOT NULL AND extensions.st_geometrytype(geom) IN ('ST_Polygon', 'ST_MultiPolygon')
        ELSE geom IS NULL OR extensions.st_geometrytype(geom) IN ('ST_Point', 'ST_Polygon', 'ST_MultiPolygon') END);
ALTER TABLE public.infrastructures_site DROP CONSTRAINT IF EXISTS infrastructures_site_validite;
ALTER TABLE public.infrastructures_site ADD CONSTRAINT infrastructures_site_validite CHECK (
  (valide_au IS NULL OR valide_du IS NULL OR valide_au > valide_du)
  AND (type <> 'zone_temporaire' OR valide_au IS NOT NULL));
ALTER TABLE public.infrastructures_site DROP CONSTRAINT IF EXISTS infrastructures_site_regles;
ALTER TABLE public.infrastructures_site ADD CONSTRAINT infrastructures_site_regles CHECK (
  (presence_max_minutes IS NULL OR presence_max_minutes > 0)
  AND (vitesse_max_kmh IS NULL OR vitesse_max_kmh > 0)
  AND (couleur IS NULL OR couleur ~ '^#[0-9a-fA-F]{6}$'));
CREATE UNIQUE INDEX IF NOT EXISTS infrastructures_site_geofence_unique ON public.infrastructures_site (geofence_zone_id)
  WHERE geofence_zone_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS infrastructures_site_geom_idx ON public.infrastructures_site USING gist (geom);
COMMENT ON TABLE public.infrastructures_site IS 'Referentiel geographique unique (D-047, D-158) : ouvrages, zones et voies d''un site, geometrie PostGIS 4326, statut, validite, regles d''alerte ; ecriture par enregistrer_zone_site et changer_statut_zone_site ; historique infrastructures_site_versions.';

-- Ecriture par fonctions serveur seulement (politiques d'ecriture directe de
-- 20261115230000 retirees avec les privileges).
DROP POLICY IF EXISTS creation ON public.infrastructures_site;
DROP POLICY IF EXISTS modification ON public.infrastructures_site;
REVOKE INSERT, UPDATE, DELETE ON public.infrastructures_site FROM authenticated, anon;

-- Historique append-only.
CREATE TABLE IF NOT EXISTS public.infrastructures_site_versions (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  infrastructure_id uuid NOT NULL REFERENCES public.infrastructures_site(id),
  version integer NOT NULL,
  action text NOT NULL CHECK (action IN ('creation', 'modification', 'statut', 'reprise')),
  donnees jsonb NOT NULL,
  motif text,
  auteur uuid REFERENCES auth.users(id),
  enregistre_le timestamptz NOT NULL DEFAULT now(),
  UNIQUE (infrastructure_id, version)
);
COMMENT ON TABLE public.infrastructures_site_versions IS 'D-158 : historique append-only du referentiel geographique (etat complet apres chaque ecriture, geometrie en GeoJSON).';

CREATE OR REPLACE FUNCTION public.geo_trace_immuable()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RAISE EXCEPTION 'Trace geographique immuable : aucune modification ni suppression (D-158)' USING ERRCODE = '42501';
END;
$$;
DROP TRIGGER IF EXISTS infrastructures_site_versions_immuable ON public.infrastructures_site_versions;
CREATE TRIGGER infrastructures_site_versions_immuable BEFORE UPDATE OR DELETE ON public.infrastructures_site_versions
  FOR EACH ROW EXECUTE FUNCTION public.geo_trace_immuable();

ALTER TABLE public.infrastructures_site_versions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.infrastructures_site_versions FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.infrastructures_site_versions TO authenticated;
GRANT ALL ON public.infrastructures_site_versions TO service_role;
DROP POLICY IF EXISTS lecture ON public.infrastructures_site_versions;
CREATE POLICY lecture ON public.infrastructures_site_versions FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.infrastructures_site i WHERE i.id = infrastructure_id));

-- Etat courant d'un objet, geometrie en GeoJSON (historique).
CREATE OR REPLACE FUNCTION public.geo_instantane_zone(p_id uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT (to_jsonb(i) - 'geom' - 'reprise')
         || jsonb_build_object('geometrie', CASE WHEN i.geom IS NOT NULL THEN extensions.st_asgeojson(i.geom, 7)::jsonb END)
    FROM public.infrastructures_site i WHERE i.id = p_id;
$$;
REVOKE EXECUTE ON FUNCTION public.geo_instantane_zone(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.geo_versionner_zone(p_id uuid, p_action text, p_motif text)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  INSERT INTO public.infrastructures_site_versions (infrastructure_id, version, action, donnees, motif, auteur)
  SELECT p_id, coalesce((SELECT max(v.version) FROM public.infrastructures_site_versions v WHERE v.infrastructure_id = p_id), 0) + 1,
         p_action, public.geo_instantane_zone(p_id), nullif(btrim(coalesce(p_motif, '')), ''), auth.uid();
$$;
REVOKE EXECUTE ON FUNCTION public.geo_versionner_zone(uuid, text, text) FROM PUBLIC, anon, authenticated;

-- Geometrie depuis du GeoJSON (objet geometrie ou Feature), 4326, valide.
CREATE OR REPLACE FUNCTION public.geo_geometrie_depuis_json(p jsonb)
RETURNS extensions.geometry
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE g extensions.geometry; j jsonb := p;
BEGIN
  IF j IS NULL OR jsonb_typeof(j) = 'null' THEN RETURN NULL; END IF;
  IF j ->> 'type' = 'Feature' THEN j := j -> 'geometry'; END IF;
  IF jsonb_typeof(j) IS DISTINCT FROM 'object' OR coalesce(j ->> 'type', '') NOT IN ('Point', 'LineString', 'MultiLineString', 'Polygon', 'MultiPolygon') THEN
    RAISE EXCEPTION 'Geometrie GeoJSON attendue (Point, LineString, Polygon ou Multi*)' USING ERRCODE = '22023';
  END IF;
  BEGIN
    g := extensions.st_setsrid(extensions.st_geomfromgeojson(j::text), 4326);
  EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION 'Geometrie GeoJSON illisible : %', SQLERRM USING ERRCODE = '22023';
  END;
  IF extensions.st_isempty(g) THEN RAISE EXCEPTION 'Geometrie vide' USING ERRCODE = '22023'; END IF;
  IF extensions.st_xmin(g::extensions.box3d) < -180 OR extensions.st_xmax(g::extensions.box3d) > 180
     OR extensions.st_ymin(g::extensions.box3d) < -90 OR extensions.st_ymax(g::extensions.box3d) > 90 THEN
    RAISE EXCEPTION 'Coordonnees hors du domaine WGS 84 (longitude, latitude)' USING ERRCODE = '22023';
  END IF;
  IF NOT extensions.st_isvalid(g) THEN
    RAISE EXCEPTION 'Geometrie invalide : %', extensions.st_isvalidreason(g) USING ERRCODE = '22023';
  END IF;
  RETURN g;
END;
$$;
GRANT EXECUTE ON FUNCTION public.geo_geometrie_depuis_json(jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.geo_exiger_ecriture(p_site uuid)
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT (public.is_admin() OR public.has_module_write('settings') OR public.has_module_write('trips')) THEN
    RAISE EXCEPTION 'Droit d''ecriture du referentiel des sites ou de l''exploitation requis' USING ERRCODE = '42501';
  END IF;
  IF NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.geo_exiger_ecriture(uuid) FROM PUBLIC, anon, authenticated;

-- Etat technique du calcul des evenements par camion et zone (cree avant
-- enregistrer_zone_site, qui le reinitialise quand la geometrie change).
CREATE TABLE IF NOT EXISTS public.geo_curseurs (
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id),
  zone_id uuid NOT NULL REFERENCES public.infrastructures_site(id),
  dedans boolean,
  entree_le timestamptz,
  jusqu_a timestamptz NOT NULL,
  derniere_capture timestamptz,
  candidat boolean,
  candidat_nb integer NOT NULL DEFAULT 0,
  candidat_le timestamptz,
  candidat_position_id bigint,
  candidat_latitude double precision,
  candidat_longitude double precision,
  candidat_driver_id uuid,
  candidat_incertitude_s bigint,
  maj_le timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (vehicle_id, zone_id)
);
COMMENT ON TABLE public.geo_curseurs IS 'D-158 : etat technique du calcul des evenements geographiques (etat confirme, candidat d''hysteresis, derniere capture traitee). dedans NULL = inconnu.';

-- Creation (p_id NULL) ou modification d'un objet du referentiel. Site, type
-- et code ne changent pas ; une modification est motivee ; une geometrie
-- modifiee reinitialise le suivi des evenements de la zone (etat inconnu).
-- p_details : capacite, unite_capacite, valide_du, valide_au, alerte_entree,
-- alerte_sortie, presence_max_minutes, vitesse_max_kmh, couleur,
-- description, note.
CREATE OR REPLACE FUNCTION public.enregistrer_zone_site(p_id uuid, p_site uuid, p_type text, p_code text, p_libelle text,
  p_geometrie jsonb DEFAULT NULL, p_details jsonb DEFAULT '{}'::jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d jsonb := coalesce(p_details, '{}'::jsonb);
  z public.infrastructures_site;
  g extensions.geometry;
  v_id uuid;
  v_geom_change boolean;
BEGIN
  IF nullif(btrim(coalesce(p_libelle, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Libelle requis' USING ERRCODE = '22023';
  END IF;
  IF p_id IS NULL THEN
    PERFORM public.geo_exiger_ecriture(p_site);
    g := public.geo_geometrie_depuis_json(p_geometrie);
    IF p_type IS NULL OR nullif(btrim(coalesce(p_code, '')), '') IS NULL THEN
      RAISE EXCEPTION 'Type et code requis' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.infrastructures_site (site_id, type, code, libelle, capacite, unite_capacite, note, cree_par, geom,
      valide_du, valide_au, alerte_entree, alerte_sortie, presence_max_minutes, vitesse_max_kmh, couleur, description)
    VALUES (p_site, p_type, btrim(p_code), btrim(p_libelle), (d ->> 'capacite')::numeric, nullif(d ->> 'unite_capacite', ''),
      nullif(d ->> 'note', ''), auth.uid(), g, (d ->> 'valide_du')::timestamptz, (d ->> 'valide_au')::timestamptz,
      coalesce((d ->> 'alerte_entree')::boolean, p_type = 'zone_interdite'), coalesce((d ->> 'alerte_sortie')::boolean, false),
      (d ->> 'presence_max_minutes')::integer, (d ->> 'vitesse_max_kmh')::integer, nullif(d ->> 'couleur', ''), nullif(d ->> 'description', ''))
    RETURNING id INTO v_id;
    PERFORM public.geo_versionner_zone(v_id, 'creation', p_motif);
    RETURN v_id;
  END IF;

  SELECT * INTO z FROM public.infrastructures_site WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Objet introuvable ou hors de votre perimetre' USING ERRCODE = '42501'; END IF;
  PERFORM public.geo_exiger_ecriture(z.site_id);
  g := public.geo_geometrie_depuis_json(p_geometrie);
  IF z.statut = 'archivee' THEN RAISE EXCEPTION 'Objet archive : non modifiable' USING ERRCODE = '22023'; END IF;
  IF p_site IS DISTINCT FROM z.site_id OR (p_type IS NOT NULL AND p_type <> z.type) OR (p_code IS NOT NULL AND btrim(p_code) <> z.code) THEN
    RAISE EXCEPTION 'Site, type et code ne se modifient pas : creer un nouvel objet' USING ERRCODE = '22023';
  END IF;
  IF nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Motif de modification requis' USING ERRCODE = '22023';
  END IF;
  v_geom_change := CASE WHEN g IS NULL AND z.geom IS NULL THEN false WHEN g IS NULL OR z.geom IS NULL THEN true
                        ELSE NOT extensions.st_equals(g, z.geom) END;
  UPDATE public.infrastructures_site SET
    libelle = btrim(p_libelle), geom = g,
    capacite = (d ->> 'capacite')::numeric, unite_capacite = nullif(d ->> 'unite_capacite', ''), note = nullif(d ->> 'note', ''),
    valide_du = (d ->> 'valide_du')::timestamptz, valide_au = (d ->> 'valide_au')::timestamptz,
    alerte_entree = coalesce((d ->> 'alerte_entree')::boolean, z.alerte_entree),
    alerte_sortie = coalesce((d ->> 'alerte_sortie')::boolean, z.alerte_sortie),
    presence_max_minutes = (d ->> 'presence_max_minutes')::integer, vitesse_max_kmh = (d ->> 'vitesse_max_kmh')::integer,
    couleur = nullif(d ->> 'couleur', ''), description = nullif(d ->> 'description', ''),
    modifie_par = auth.uid(), modifie_le = now()
   WHERE id = p_id;
  IF v_geom_change THEN
    UPDATE public.geo_curseurs SET dedans = NULL, entree_le = NULL, candidat = NULL, candidat_nb = 0,
           jusqu_a = greatest(jusqu_a, now()), maj_le = now()
     WHERE zone_id = p_id;
  END IF;
  PERFORM public.geo_versionner_zone(p_id, 'modification', p_motif);
  RETURN p_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.changer_statut_zone_site(p_id uuid, p_statut text, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE z public.infrastructures_site;
BEGIN
  SELECT * INTO z FROM public.infrastructures_site WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Objet introuvable ou hors de votre perimetre' USING ERRCODE = '42501'; END IF;
  PERFORM public.geo_exiger_ecriture(z.site_id);
  IF p_statut IS NULL OR p_statut NOT IN ('en_service', 'suspendue', 'archivee') THEN
    RAISE EXCEPTION 'Statut inconnu' USING ERRCODE = '22023';
  END IF;
  IF z.statut = 'archivee' THEN RAISE EXCEPTION 'Objet archive : statut definitif' USING ERRCODE = '22023'; END IF;
  IF z.statut = p_statut THEN RAISE EXCEPTION 'Statut deja en vigueur' USING ERRCODE = '22023'; END IF;
  IF nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN RAISE EXCEPTION 'Motif requis' USING ERRCODE = '22023'; END IF;
  UPDATE public.infrastructures_site SET statut = p_statut, actif = (p_statut <> 'archivee'), modifie_par = auth.uid(), modifie_le = now()
   WHERE id = p_id;
  PERFORM public.geo_versionner_zone(p_id, 'statut', p_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.enregistrer_zone_site(uuid, uuid, text, text, text, jsonb, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.enregistrer_zone_site(uuid, uuid, text, text, text, jsonb, jsonb, text) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.changer_statut_zone_site(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.changer_statut_zone_site(uuid, text, text) TO authenticated;

-- Lecture : objets du referentiel avec geometrie GeoJSON (droits de
-- l'appelant, perimetre site de 20261115230000).
CREATE OR REPLACE VIEW public.v_zones_site WITH (security_invoker = true) AS
SELECT i.id, i.site_id, s.name AS site_nom, i.type, public.geo_categorie_type(i.type) AS categorie, i.code, i.libelle,
       i.statut, i.actif, i.capacite, i.unite_capacite, i.valide_du, i.valide_au,
       (i.statut = 'en_service' AND (i.valide_du IS NULL OR i.valide_du <= now()) AND (i.valide_au IS NULL OR i.valide_au > now())) AS en_vigueur,
       i.alerte_entree, i.alerte_sortie, i.presence_max_minutes, i.vitesse_max_kmh, i.couleur, i.description, i.note,
       CASE WHEN i.geom IS NOT NULL THEN extensions.st_asgeojson(i.geom, 7)::jsonb END AS geometrie,
       CASE WHEN i.geom IS NOT NULL THEN extensions.st_geometrytype(i.geom) END AS type_geometrie,
       CASE WHEN i.geom IS NOT NULL AND extensions.st_dimension(i.geom) = 2
            THEN round(extensions.st_area(extensions.geography(i.geom))::numeric) END AS surface_m2,
       CASE WHEN i.geom IS NOT NULL AND extensions.st_dimension(i.geom) = 1
            THEN round(extensions.st_length(extensions.geography(i.geom))::numeric) END AS longueur_m,
       i.geofence_zone_id, i.cree_le, i.modifie_le
  FROM public.infrastructures_site i
  LEFT JOIN public.sites s ON s.id = i.site_id;
COMMENT ON VIEW public.v_zones_site IS 'D-158 : referentiel geographique unique (ouvrages, zones, voies) avec geometrie GeoJSON, surface ou longueur geodesique, vigueur a l''instant.';
REVOKE ALL ON public.v_zones_site FROM PUBLIC, anon;
GRANT SELECT ON public.v_zones_site TO authenticated, service_role;

-- 2. Reprise de geofence_zones (base de reference) sans perte -----------------------
-- Fonction de service (rejouable : une zone deja reprise est ignoree ; une
-- geometrie absente ou invalide est ecartee et reste dans geofence_zones).
CREATE OR REPLACE FUNCTION public.geo_reprendre_geofence_zones()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE g record; v_geom extensions.geometry; v_pts jsonb; v_type text; v_id uuid; v_reprises int := 0; v_ecartees int := 0;
BEGIN
  FOR g IN SELECT * FROM public.geofence_zones z
            WHERE NOT EXISTS (SELECT 1 FROM public.infrastructures_site i WHERE i.geofence_zone_id = z.id)
            ORDER BY z.created_at NULLS LAST, z.id LOOP
    v_geom := NULL;
    BEGIN
      IF g.geometry_type = 'circle' AND g.center_lat IS NOT NULL AND g.center_lng IS NOT NULL AND g.radius_meters > 0 THEN
        -- Cercle : polygone geodesique de 32 sommets ; centre et rayon d'origine conserves dans `reprise`.
        v_geom := extensions.st_setsrid(extensions.geometry(extensions.st_buffer(
                    extensions.geography(extensions.st_setsrid(extensions.st_makepoint(g.center_lng, g.center_lat), 4326)),
                    g.radius_meters::double precision, 8)), 4326);
      ELSIF g.geometry_type = 'polygon' AND jsonb_typeof(g.polygon_coordinates) = 'array' AND jsonb_array_length(g.polygon_coordinates) >= 3 THEN
        -- Sommets [lat, lng] (ecran herite) ou {lat, lng}.
        SELECT jsonb_agg(CASE WHEN jsonb_typeof(e) = 'array' THEN jsonb_build_array((e ->> 1)::numeric, (e ->> 0)::numeric)
                              ELSE jsonb_build_array(coalesce(e ->> 'lng', e ->> 'lon')::numeric, (e ->> 'lat')::numeric) END ORDER BY o)
          INTO v_pts FROM jsonb_array_elements(g.polygon_coordinates) WITH ORDINALITY AS t(e, o);
        IF v_pts -> 0 <> v_pts -> -1 THEN v_pts := v_pts || jsonb_build_array(v_pts -> 0); END IF;
        v_geom := public.geo_geometrie_depuis_json(jsonb_build_object('type', 'Polygon', 'coordinates', jsonb_build_array(v_pts)));
      END IF;
    EXCEPTION WHEN OTHERS THEN
      v_geom := NULL;
    END;
    IF v_geom IS NULL OR NOT extensions.st_isvalid(v_geom) THEN
      v_ecartees := v_ecartees + 1;
      RAISE NOTICE 'D-158 : zone % (%) non reprise : geometrie absente ou invalide ; ligne conservee dans geofence_zones', g.id, g.name;
      CONTINUE;
    END IF;
    v_type := CASE g.zone_type
      WHEN 'loading' THEN 'point_chargement' WHEN 'depot' THEN 'depot_engins' WHEN 'parking' THEN 'zone_attente'
      WHEN 'maintenance' THEN 'atelier' WHEN 'restricted' THEN 'zone_interdite' WHEN 'route' THEN 'route'
      WHEN 'customs' THEN 'poste_controle' ELSE 'perimetre_site' END;
    INSERT INTO public.infrastructures_site (site_id, type, code, libelle, actif, statut, cree_par, cree_le, geom,
      alerte_entree, alerte_sortie, presence_max_minutes, vitesse_max_kmh, couleur, description, geofence_zone_id, reprise)
    VALUES (g.site_id, v_type, 'GZ-' || upper(replace(g.id::text, '-', '')), g.name,
      true, CASE WHEN coalesce(g.is_active, true) THEN 'en_service' ELSE 'suspendue' END,
      g.created_by, coalesce(g.created_at, now()), v_geom,
      coalesce(g.alert_on_entry, false), coalesce(g.alert_on_exit, false),
      CASE WHEN g.max_dwell_minutes > 0 THEN g.max_dwell_minutes END, CASE WHEN g.max_speed_kmh > 0 THEN g.max_speed_kmh END,
      CASE WHEN g.color ~ '^#[0-9a-fA-F]{6}$' THEN g.color END, g.description, g.id, to_jsonb(g))
    RETURNING id INTO v_id;
    INSERT INTO public.infrastructures_site_versions (infrastructure_id, version, action, donnees, motif)
    VALUES (v_id, 1, 'reprise', public.geo_instantane_zone(v_id), 'Reprise de geofence_zones ' || g.id || ' (D-158)');
    v_reprises := v_reprises + 1;
  END LOOP;
  RAISE NOTICE 'D-158 : % zone(s) reprise(s) de geofence_zones, % ecartee(s)', v_reprises, v_ecartees;
  RETURN jsonb_build_object('reprises', v_reprises, 'ecartees', v_ecartees);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.geo_reprendre_geofence_zones() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.geo_reprendre_geofence_zones() TO service_role;
SELECT public.geo_reprendre_geofence_zones();

COMMENT ON TABLE public.geofence_zones IS 'Non reprise (D-158) : lecture seule ; lignes reprises dans infrastructures_site (geofence_zone_id, ligne d''origine dans reprise).';
COMMENT ON TABLE public.geofence_violations IS 'Non reprise (D-158) : jamais alimentee ; remplacee par evenements_geographiques et le registre alerts (D-068).';
COMMENT ON TABLE public.geofence_alerts IS 'Non reprise (D-158) : jamais alimentee ; remplacee par le registre alerts (D-068).';
COMMENT ON TABLE public.geofence_zone_assignments IS 'Non reprise (D-158) : heritage Bolt sans ecrivain.';
COMMENT ON TABLE public.geofences IS 'Non reprise (D-158) : heritage Bolt sans ecrivain ; referentiel unique infrastructures_site.';
REVOKE INSERT, UPDATE, DELETE ON public.geofence_zones, public.geofence_violations, public.geofence_alerts,
  public.geofence_zone_assignments, public.geofences FROM authenticated, anon;

-- 3. Evenements geographiques ------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.evenements_geographiques (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id),
  zone_id uuid NOT NULL REFERENCES public.infrastructures_site(id),
  type text NOT NULL CHECK (type IN ('entree', 'sortie')),
  survenu_le timestamptz NOT NULL,
  position_id bigint,
  latitude double precision NOT NULL,
  longitude double precision NOT NULL,
  driver_id uuid REFERENCES public.drivers(id),
  entree_le timestamptz,
  duree_presence_s bigint,
  incertitude_s bigint,
  positions_confirmation integer NOT NULL,
  calcule_le timestamptz NOT NULL DEFAULT now(),
  CHECK (type = 'sortie' OR (entree_le IS NULL AND duree_presence_s IS NULL)),
  CONSTRAINT evenements_geographiques_unique UNIQUE (vehicle_id, zone_id, type, survenu_le)
);
COMMENT ON TABLE public.evenements_geographiques IS 'D-158 : entree et sortie calculees cote serveur depuis les positions qualifiees, horodatees a l''heure de capture de la premiere position confirmante (hysteresis gps_hysteresis_*) ; indices seulement, jamais une transition de voyage (CDC 10). position_id sans cle etrangere (purge D-151).';
COMMENT ON COLUMN public.evenements_geographiques.entree_le IS 'Sortie : heure de l''entree observee ; NULL = entree non observee (camion deja dans la zone au debut du suivi), duree inconnue.';
COMMENT ON COLUMN public.evenements_geographiques.incertitude_s IS 'Ecart avec la position qualifiee precedente : le franchissement a eu lieu dans cet intervalle (aucune interpolation).';
CREATE INDEX IF NOT EXISTS evenements_geographiques_zone_idx ON public.evenements_geographiques (zone_id, survenu_le DESC);
CREATE INDEX IF NOT EXISTS evenements_geographiques_vehicule_idx ON public.evenements_geographiques (vehicle_id, survenu_le DESC);
DROP TRIGGER IF EXISTS evenements_geographiques_immuable ON public.evenements_geographiques;
CREATE TRIGGER evenements_geographiques_immuable BEFORE UPDATE OR DELETE ON public.evenements_geographiques
  FOR EACH ROW EXECUTE FUNCTION public.geo_trace_immuable();

ALTER TABLE public.evenements_geographiques ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.geo_curseurs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.evenements_geographiques, public.geo_curseurs FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.evenements_geographiques, public.geo_curseurs TO service_role;
GRANT SELECT ON public.evenements_geographiques, public.geo_curseurs TO authenticated;
-- Derives des positions : memes lecteurs que les positions (D-151).
DROP POLICY IF EXISTS lecture ON public.evenements_geographiques;
CREATE POLICY lecture ON public.evenements_geographiques FOR SELECT TO authenticated
  USING (public.positions_lisibles() AND public.vehicule_permis(vehicle_id));
DROP POLICY IF EXISTS lecture ON public.geo_curseurs;
CREATE POLICY lecture ON public.geo_curseurs FOR SELECT TO authenticated USING (public.is_admin());

-- Enregistre l'etat d'un couple camion-zone.
CREATE OR REPLACE FUNCTION public.geo_ecrire_curseur(c public.geo_curseurs)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  INSERT INTO public.geo_curseurs VALUES (c.*)
  ON CONFLICT (vehicle_id, zone_id) DO UPDATE SET dedans = EXCLUDED.dedans, entree_le = EXCLUDED.entree_le,
    jusqu_a = EXCLUDED.jusqu_a, derniere_capture = EXCLUDED.derniere_capture, candidat = EXCLUDED.candidat,
    candidat_nb = EXCLUDED.candidat_nb, candidat_le = EXCLUDED.candidat_le, candidat_position_id = EXCLUDED.candidat_position_id,
    candidat_latitude = EXCLUDED.candidat_latitude, candidat_longitude = EXCLUDED.candidat_longitude,
    candidat_driver_id = EXCLUDED.candidat_driver_id, candidat_incertitude_s = EXCLUDED.candidat_incertitude_s, maj_le = now();
$$;
REVOKE EXECUTE ON FUNCTION public.geo_ecrire_curseur(public.geo_curseurs) FROM PUBLIC, anon, authenticated;

-- Calcul incremental. Pour chaque camion et zone polygonale en service et
-- valide a l'heure de capture : positions qualifiees posterieures au
-- curseur, dans l'ordre de capture. Observation : dedans (st_covers),
-- dehors (au-dela de la marge gps_hysteresis_m), sinon neutre (marge). Un
-- changement d'etat n'est confirme qu'apres gps_hysteresis_positions
-- observations consecutives ; l'evenement porte l'heure de capture de la
-- premiere. Le premier etat confirme d'un couple camion-zone n'emet rien.
-- Une position recue apres le traitement de sa periode (capture anterieure
-- au curseur) n'est pas rejouee (limite documentee).
CREATE OR REPLACE FUNCTION public.calculer_evenements_geographiques(p_vehicules uuid[] DEFAULT NULL)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  k integer := public.gps_parametre('gps_hysteresis_positions', 2);
  marge integer := public.gps_parametre('gps_hysteresis_m', 20);
  r record;
  c public.geo_curseurs;
  v_cle text := NULL;
  v_obs boolean;
  v_incert bigint;
  v_nb integer := 0;
  v_ins integer;
BEGIN
  FOR r IN
    SELECT p.id, p.vehicle_id, p.capture_le, p.latitude, p.longitude, p.driver_id, z.id AS zone_id,
           extensions.st_covers(z.geom, p.geom) AS dedans,
           extensions.st_dwithin(extensions.geography(z.geom), extensions.geography(p.geom), marge::double precision) AS proche
      FROM public.infrastructures_site z
      JOIN public.positions_gps p
        ON p.capture_le >= coalesce(z.valide_du, '-infinity'::timestamptz)
       AND p.capture_le < coalesce(z.valide_au, 'infinity'::timestamptz)
      LEFT JOIN public.geo_curseurs gc ON gc.vehicle_id = p.vehicle_id AND gc.zone_id = z.id
     WHERE z.statut = 'en_service' AND z.geom IS NOT NULL
       AND extensions.st_geometrytype(z.geom) IN ('ST_Polygon', 'ST_MultiPolygon')
       AND p.vehicle_id IS NOT NULL AND p.capture_le IS NOT NULL AND public.gps_position_qualifiee(p.qualite)
       AND (p_vehicules IS NULL OR p.vehicle_id = ANY (p_vehicules))
       AND p.capture_le > coalesce(gc.jusqu_a, z.valide_du, z.cree_le)
     ORDER BY p.vehicle_id, z.id, p.capture_le, p.id
  LOOP
    IF v_cle IS DISTINCT FROM (r.vehicle_id::text || r.zone_id::text) THEN
      IF v_cle IS NOT NULL THEN PERFORM public.geo_ecrire_curseur(c); END IF;
      v_cle := r.vehicle_id::text || r.zone_id::text;
      SELECT * INTO c FROM public.geo_curseurs WHERE vehicle_id = r.vehicle_id AND zone_id = r.zone_id;
      IF NOT FOUND THEN
        c := ROW(r.vehicle_id, r.zone_id, NULL, NULL, r.capture_le, NULL, NULL, 0, NULL, NULL, NULL, NULL, NULL, NULL, now())::public.geo_curseurs;
      END IF;
    END IF;

    v_obs := CASE WHEN r.dedans THEN true WHEN NOT r.proche THEN false END;
    v_incert := CASE WHEN c.derniere_capture IS NOT NULL THEN floor(extract(epoch FROM r.capture_le - c.derniere_capture))::bigint END;
    IF v_obs IS NULL THEN
      NULL; -- marge : ni confirme ni annule
    ELSIF v_obs IS NOT DISTINCT FROM c.dedans THEN
      c.candidat := NULL; c.candidat_nb := 0;
    ELSE
      IF c.candidat IS DISTINCT FROM v_obs THEN
        c.candidat := v_obs; c.candidat_nb := 1; c.candidat_le := r.capture_le; c.candidat_position_id := r.id;
        c.candidat_latitude := r.latitude; c.candidat_longitude := r.longitude; c.candidat_driver_id := r.driver_id;
        c.candidat_incertitude_s := v_incert;
      ELSE
        c.candidat_nb := c.candidat_nb + 1;
      END IF;
      IF c.candidat_nb >= k THEN
        IF c.dedans IS NOT NULL THEN
          INSERT INTO public.evenements_geographiques (vehicle_id, zone_id, type, survenu_le, position_id, latitude, longitude, driver_id,
                                                       entree_le, duree_presence_s, incertitude_s, positions_confirmation)
          VALUES (c.vehicle_id, c.zone_id, CASE WHEN v_obs THEN 'entree' ELSE 'sortie' END, c.candidat_le, c.candidat_position_id,
                  c.candidat_latitude, c.candidat_longitude, c.candidat_driver_id,
                  CASE WHEN NOT v_obs THEN c.entree_le END,
                  CASE WHEN NOT v_obs AND c.entree_le IS NOT NULL THEN floor(extract(epoch FROM c.candidat_le - c.entree_le))::bigint END,
                  c.candidat_incertitude_s, k)
          ON CONFLICT ON CONSTRAINT evenements_geographiques_unique DO NOTHING;
          GET DIAGNOSTICS v_ins = ROW_COUNT;
          v_nb := v_nb + v_ins;
        END IF;
        c.entree_le := CASE WHEN v_obs AND c.dedans IS NOT NULL THEN c.candidat_le END;
        c.dedans := v_obs; c.candidat := NULL; c.candidat_nb := 0;
      END IF;
    END IF;
    c.derniere_capture := r.capture_le;
    c.jusqu_a := r.capture_le;
  END LOOP;
  IF v_cle IS NOT NULL THEN PERFORM public.geo_ecrire_curseur(c); END IF;
  RETURN v_nb;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.calculer_evenements_geographiques(uuid[]) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.calculer_evenements_geographiques(uuid[]) TO service_role;

-- A chaque reception (instruction d'insertion dans positions_gps) : calcul
-- pour les camions concernes. Un echec du calcul n'empeche pas la reception
-- (avertissement ; le curseur n'avance pas, repris au prochain calcul).
CREATE OR REPLACE FUNCTION public.geo_apres_positions()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v uuid[];
BEGIN
  SELECT array_agg(DISTINCT n.vehicle_id) INTO v FROM nouvelles n
   WHERE n.vehicle_id IS NOT NULL AND n.capture_le IS NOT NULL AND public.gps_position_qualifiee(n.qualite);
  IF v IS NOT NULL THEN
    BEGIN
      PERFORM public.calculer_evenements_geographiques(v);
    EXCEPTION WHEN OTHERS THEN
      RAISE WARNING 'D-158 : calcul des evenements geographiques differe (%)', SQLERRM;
    END;
  END IF;
  RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.geo_apres_positions() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS geo_apres_positions ON public.positions_gps;
CREATE TRIGGER geo_apres_positions AFTER INSERT ON public.positions_gps
  REFERENCING NEW TABLE AS nouvelles FOR EACH STATEMENT EXECUTE FUNCTION public.geo_apres_positions();

-- Recalcul a la demande (ecran Georeperage) : lecteurs des positions ou
-- titulaires de l'ecriture du referentiel.
CREATE OR REPLACE FUNCTION public.actualiser_evenements_geographiques()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT (public.positions_lisibles() OR public.has_module_write('settings') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit de lecture des positions ou d''ecriture du referentiel requis' USING ERRCODE = '42501';
  END IF;
  RETURN public.calculer_evenements_geographiques(NULL);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.actualiser_evenements_geographiques() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.actualiser_evenements_geographiques() TO authenticated;

-- Fenetre physique d'un voyage : du premier etat apres l'affectation au
-- premier etat terminal (ouverte si le voyage est en cours).
CREATE OR REPLACE VIEW public.v_voyage_fenetres WITH (security_invoker = true) AS
SELECT t.id AS trip_id, t.vehicle_id,
       (SELECT min(e.survenu_le) FROM public.trip_events e
         WHERE e.trip_id = t.id AND e.etat_apres NOT IN ('DRAFT', 'PLANNED', 'ASSIGNED', 'CANCELLED', 'REJECTED')) AS debut,
       (SELECT min(e.survenu_le) FROM public.trip_events e
         WHERE e.trip_id = t.id AND e.etat_apres IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED', 'CANCELLED', 'REJECTED')) AS fin
  FROM public.trips t
 WHERE t.vehicle_id IS NOT NULL;
REVOKE ALL ON public.v_voyage_fenetres FROM PUBLIC, anon;
GRANT SELECT ON public.v_voyage_fenetres TO authenticated, service_role;

CREATE OR REPLACE VIEW public.v_evenements_geographiques WITH (security_invoker = true) AS
SELECT e.id, e.vehicle_id, v.registration AS immatriculation, e.zone_id, z.code AS zone_code, z.libelle AS zone_libelle,
       z.type AS zone_type, z.site_id, s.name AS site_nom, e.type, e.survenu_le, e.latitude, e.longitude,
       e.driver_id, d.name AS chauffeur_nom, e.entree_le, e.duree_presence_s, e.incertitude_s, e.positions_confirmation, e.calcule_le,
       ((e.type = 'entree' AND z.alerte_entree) OR (e.type = 'sortie' AND z.alerte_sortie)) AS sous_alerte,
       (SELECT f.trip_id FROM public.v_voyage_fenetres f
         WHERE f.vehicle_id = e.vehicle_id AND f.debut IS NOT NULL AND e.survenu_le >= f.debut
           AND e.survenu_le <= coalesce(f.fin, 'infinity'::timestamptz)
         ORDER BY f.debut DESC LIMIT 1) AS trip_id,
       'indice_gps'::text AS nature
  FROM public.evenements_geographiques e
  JOIN public.vehicles v ON v.id = e.vehicle_id
  JOIN public.infrastructures_site z ON z.id = e.zone_id
  LEFT JOIN public.sites s ON s.id = z.site_id
  LEFT JOIN public.drivers d ON d.id = e.driver_id;
COMMENT ON VIEW public.v_evenements_geographiques IS 'D-158 : evenements geographiques lisibles (zone, camion, chauffeur, voyage dont la fenetre couvre l''heure de capture) ; nature indice_gps : jamais une preuve de chargement ou de dechargement (CDC 10).';
REVOKE ALL ON public.v_evenements_geographiques FROM PUBLIC, anon;
GRANT SELECT ON public.v_evenements_geographiques TO authenticated, service_role;

-- Presences en cours : derniere transition d'un couple camion-zone = entree.
CREATE OR REPLACE VIEW public.v_presences_zones WITH (security_invoker = true) AS
SELECT x.vehicle_id, x.immatriculation, x.zone_id, x.zone_code, x.zone_libelle, x.zone_type, x.site_id, x.entree_le,
       greatest(0, floor(extract(epoch FROM now() - x.entree_le)))::bigint AS duree_s
  FROM (SELECT DISTINCT ON (e.vehicle_id, e.zone_id) e.vehicle_id, e.immatriculation, e.zone_id, e.zone_code, e.zone_libelle,
               e.zone_type, e.site_id, e.type, e.survenu_le AS entree_le
          FROM public.v_evenements_geographiques e
         ORDER BY e.vehicle_id, e.zone_id, e.survenu_le DESC) x
 WHERE x.type = 'entree';
COMMENT ON VIEW public.v_presences_zones IS 'D-158 : presences en cours (derniere transition observee = entree), duree depuis l''heure de capture de l''entree.';
REVOKE ALL ON public.v_presences_zones FROM PUBLIC, anon;
GRANT SELECT ON public.v_presences_zones TO authenticated, service_role;

-- 4. Etats de flotte (lot 6) ---------------------------------------------------------
-- Quatre dimensions distinctes (CDC 5.3). Deplacement et GPS sur les
-- positions qualifiees seulement ; etat operationnel repris des sources
-- metier (immobilisations, voyages, postes, statut de flotte), jamais du GPS.
-- Droits de l'appelant : sans droit de lecture des positions (D-151), les
-- dimensions GPS valent « inconnu » ou « hors_ligne » et positions_visibles = false.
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
   WHERE v.status::text <> 'sold'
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
         EXISTS (SELECT 1 FROM public.postes_equipe pe JOIN public.postes po ON po.id = pe.poste_id
                  WHERE pe.vehicle_id = i.vehicle_id AND po.statut = 'ouvert') AS en_poste
    FROM immobile i
    LEFT JOIN LATERAL (
      SELECT x.id, x.cause, x.debut FROM public.immobilisations x
       WHERE x.vehicle_id = i.vehicle_id AND x.statut = 'ouverte' ORDER BY x.debut DESC LIMIT 1) im ON true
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
         CASE WHEN o.immobilisation_id IS NOT NULL THEN 'immobilise'
              WHEN o.statut_flotte IN ('maintenance', 'immobilized') THEN 'indisponible'
              WHEN o.trip_id IS NOT NULL THEN 'en_voyage'
              WHEN o.en_poste THEN 'en_poste'
              ELSE 'disponible' END AS etat_operationnel
    FROM operationnel o
)
SELECT c.vehicle_id, c.immatriculation, c.site_id, si.name AS site_nom, c.statut_flotte,
       c.etat_operationnel, c.immobilisation_id, c.immobilisation_cause, c.immobilisation_debut,
       c.trip_id, c.trip_reference, c.trip_etat, c.en_poste,
       c.deplacement, c.arret_depuis, c.dernier_mouvement_le,
       c.gps_communication, c.position_id, c.latitude, c.longitude, c.vitesse_kmh, c.qualite, c.capture_le, c.recu_le, c.age_s,
       c.derniere_reception_le, c.derniere_qualite_recue, c.appareil_id, c.appareil_identifiant, c.derniere_communication,
       CASE WHEN c.etat_operationnel IN ('immobilise', 'indisponible') AND c.deplacement = 'mouvement' THEN 'immobilise_en_mouvement'
            WHEN c.trip_etat IN ('LOADED', 'WEIGHED_OUT', 'IN_TRANSIT') AND c.deplacement = 'immobilisation_prolongee' THEN 'voyage_immobile'
            WHEN c.etat_operationnel = 'disponible' AND c.deplacement = 'mouvement' THEN 'mouvement_hors_service' END AS ecart,
       public.positions_lisibles() AS positions_visibles,
       now() AS calcule_le
  FROM calc c
  LEFT JOIN public.sites si ON si.id = c.site_id;
COMMENT ON VIEW public.v_etats_flotte IS 'D-158 (CDC 5.3) : par camion, deplacement (mouvement, arret, immobilisation_prolongee, inconnu) et GPS-communication (actif, imprecis, ancien, indisponible, hors_ligne) sur positions qualifiees, etat operationnel des sources metier (jamais du GPS), ecart ; seuils gps_* ; droits de l''appelant.';
REVOKE ALL ON public.v_etats_flotte FROM PUBLIC, anon;
GRANT SELECT ON public.v_etats_flotte TO authenticated, service_role;

-- 5. Trajets (lot 6) -----------------------------------------------------------------
-- Positions qualifiees d'un camion sur une periode, numerotees par segment
-- (coupure au-dela de gps_trajet_coupure_minutes, jamais d'interpolation) et
-- par arret (positions immobiles consecutives sur au moins
-- gps_arret_minimum_minutes). SECURITY INVOKER : RLS D-151 des positions.
CREATE OR REPLACE FUNCTION public.trajet_positions(p_vehicle uuid, p_debut timestamptz, p_fin timestamptz)
RETURNS TABLE (position_id bigint, capture_le timestamptz, recu_le timestamptz, latitude double precision, longitude double precision,
               vitesse_kmh numeric, cap_deg numeric, precision_m numeric, qualite text, segment integer, arret integer)
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
#variable_conflict use_column
DECLARE
  v_coupure interval := make_interval(mins => public.gps_parametre('gps_trajet_coupure_minutes', 10));
  v_arret_kmh integer := public.gps_parametre('gps_arret_kmh', 3);
  v_arret_min interval := make_interval(mins => public.gps_parametre('gps_arret_minimum_minutes', 3));
  v_max_jours integer := public.gps_parametre('gps_trajet_periode_max_jours', 7);
BEGIN
  IF p_vehicle IS NULL OR p_debut IS NULL OR p_fin IS NULL OR p_fin <= p_debut THEN
    RAISE EXCEPTION 'Camion et periode (debut < fin) requis' USING ERRCODE = '22023';
  END IF;
  IF p_fin - p_debut > make_interval(days => v_max_jours) THEN
    RAISE EXCEPTION 'Periode limitee a % jour(s) (reglage gps_trajet_periode_max_jours)', v_max_jours USING ERRCODE = '22023';
  END IF;
  RETURN QUERY
  WITH p AS (
    SELECT q.id, q.capture_le, q.recu_le, q.latitude, q.longitude, q.vitesse_kmh, q.cap_deg, q.precision_m, q.qualite,
           lag(q.capture_le) OVER w AS c_prec, lag(q.latitude) OVER w AS la_prec, lag(q.longitude) OVER w AS lo_prec
      FROM public.positions_gps q
     WHERE q.vehicle_id = p_vehicle AND q.capture_le >= p_debut AND q.capture_le < p_fin AND public.gps_position_qualifiee(q.qualite)
    WINDOW w AS (ORDER BY q.capture_le, q.id)
  ), s AS (
    SELECT p.*,
           (sum(CASE WHEN p.c_prec IS NULL OR p.capture_le - p.c_prec > v_coupure THEN 1 ELSE 0 END) OVER (ORDER BY p.capture_le, p.id))::integer AS seg,
           CASE WHEN p.vitesse_kmh IS NOT NULL THEN p.vitesse_kmh < v_arret_kmh
                WHEN p.c_prec IS NOT NULL AND p.capture_le > p.c_prec AND p.capture_le - p.c_prec <= v_coupure
                  THEN public.gps_distance_m(p.la_prec, p.lo_prec, p.latitude, p.longitude)
                       / extract(epoch FROM p.capture_le - p.c_prec)::double precision * 3.6 < v_arret_kmh END AS immobile
      FROM p
  ), i AS (
    SELECT s.*, CASE WHEN s.immobile IS TRUE AND (lag(s.immobile) OVER (PARTITION BY s.seg ORDER BY s.capture_le, s.id)) IS NOT TRUE
                     THEN 1 ELSE 0 END AS debut_ilot
      FROM s
  ), j AS (
    SELECT i.*, CASE WHEN i.immobile IS TRUE
                     THEN i.seg::bigint * 1000000 + sum(i.debut_ilot) OVER (PARTITION BY i.seg ORDER BY i.capture_le, i.id) END AS ilot
      FROM i
  ), k AS (
    SELECT j.*, CASE WHEN j.ilot IS NOT NULL
                      AND max(j.capture_le) OVER (PARTITION BY j.ilot) - min(j.capture_le) OVER (PARTITION BY j.ilot) >= v_arret_min
                     THEN j.ilot END AS ilot_arret
      FROM j
  )
  SELECT k.id, k.capture_le, k.recu_le, k.latitude, k.longitude, k.vitesse_kmh, k.cap_deg, k.precision_m, k.qualite, k.seg,
         CASE WHEN k.ilot_arret IS NOT NULL THEN (dense_rank() OVER (ORDER BY k.ilot_arret))::integer END
    FROM k
   ORDER BY k.capture_le, k.id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.trajet_positions(uuid, timestamptz, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.trajet_positions(uuid, timestamptz, timestamptz) TO authenticated, service_role;

-- Resume par segment : duree, distance PostGIS estimee (jamais facturable,
-- D-033 et D-150), vitesse maximale fournie, arrets, trace GeoJSON.
CREATE OR REPLACE FUNCTION public.trajets_camion(p_vehicle uuid, p_debut timestamptz, p_fin timestamptz)
RETURNS TABLE (segment integer, debut timestamptz, fin timestamptz, duree_s bigint, nb_positions integer,
               distance_estimee_m numeric, nature_distance text, vitesse_max_kmh numeric, nb_arrets integer,
               duree_arrets_s bigint, geometrie jsonb)
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH t AS (
    SELECT x.*, extensions.st_setsrid(extensions.st_makepoint(x.longitude, x.latitude), 4326) AS g
      FROM public.trajet_positions(p_vehicle, p_debut, p_fin) x
  ), a AS (
    SELECT t.segment, t.arret, max(t.capture_le) - min(t.capture_le) AS d FROM t WHERE t.arret IS NOT NULL GROUP BY t.segment, t.arret
  ), s AS (
    SELECT t.segment, min(t.capture_le) AS debut, max(t.capture_le) AS fin, count(*)::integer AS nb, max(t.vitesse_kmh) AS vmax,
           extensions.st_makeline(t.g ORDER BY t.capture_le, t.position_id) AS ligne, extensions.st_collect(t.g) AS points
      FROM t GROUP BY t.segment
  )
  SELECT s.segment, s.debut, s.fin, floor(extract(epoch FROM s.fin - s.debut))::bigint, s.nb,
         CASE WHEN s.nb >= 2 THEN round(extensions.st_length(extensions.geography(s.ligne))::numeric, 1) ELSE 0 END,
         'estimee_gps_non_facturable'::text, s.vmax,
         (SELECT count(*) FROM a WHERE a.segment = s.segment)::integer,
         (SELECT coalesce(sum(floor(extract(epoch FROM a.d))), 0) FROM a WHERE a.segment = s.segment)::bigint,
         extensions.st_asgeojson(CASE WHEN s.nb >= 2 THEN s.ligne ELSE extensions.st_centroid(s.points) END, 6)::jsonb
    FROM s ORDER BY s.segment;
$$;
REVOKE EXECUTE ON FUNCTION public.trajets_camion(uuid, timestamptz, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.trajets_camion(uuid, timestamptz, timestamptz) TO authenticated, service_role;

-- Arrets : coordonnees de la premiere position immobile (aucune position
-- moyenne ni deplacee), debut, fin et duree observes.
CREATE OR REPLACE FUNCTION public.arrets_camion(p_vehicle uuid, p_debut timestamptz, p_fin timestamptz)
RETURNS TABLE (arret integer, segment integer, debut timestamptz, fin timestamptz, duree_s bigint,
               latitude double precision, longitude double precision, nb_positions integer)
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT t.arret, min(t.segment), min(t.capture_le), max(t.capture_le),
         floor(extract(epoch FROM max(t.capture_le) - min(t.capture_le)))::bigint,
         (array_agg(t.latitude ORDER BY t.capture_le, t.position_id))[1], (array_agg(t.longitude ORDER BY t.capture_le, t.position_id))[1],
         count(*)::integer
    FROM public.trajet_positions(p_vehicle, p_debut, p_fin) t
   WHERE t.arret IS NOT NULL
   GROUP BY t.arret ORDER BY t.arret;
$$;
REVOKE EXECUTE ON FUNCTION public.arrets_camion(uuid, timestamptz, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.arrets_camion(uuid, timestamptz, timestamptz) TO authenticated, service_role;

-- 6. Alertes geographiques par le registre D-068 -----------------------------------
-- Perimetre de lecture d'une alerte : reprise de alerte_objet_permis
-- (20261121150000), avec les evenements geographiques lus selon D-151.
CREATE OR REPLACE FUNCTION public.alerte_objet_permis(p_reference_type text, p_reference_id uuid, p_vehicle uuid, p_site uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN coalesce(CASE p_reference_type
    WHEN 'trip' THEN public.voyage_permis(p_reference_id)
    WHEN 'action_corrective' THEN EXISTS (
      SELECT 1 FROM public.actions_correctives a
        LEFT JOIN public.incidents i ON i.id = a.incident_id
        LEFT JOIN public.inspections s ON s.id = a.inspection_id
       WHERE a.id = p_reference_id
         AND CASE WHEN a.incident_id IS NOT NULL THEN public.incident_permis(i.trip_id, i.vehicle_id, i.site_id)
                  ELSE public.site_permis(s.site_id) END)
    WHEN 'evenement_geo' THEN public.positions_lisibles() AND public.vehicule_permis(p_vehicle)
    ELSE CASE WHEN p_vehicle IS NOT NULL THEN public.vehicule_permis(p_vehicle) ELSE public.site_permis(p_site) END
  END, false);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.alerte_objet_permis(text, uuid, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.alerte_objet_permis(text, uuid, uuid, uuid) TO authenticated, service_role;

-- Catalogue : reprise de catalogue_regles_alertes (20261121230000), plus les
-- deux regles geographiques (activation ; une zone sans alerte ne cree rien).
CREATE OR REPLACE FUNCTION public.catalogue_regles_alertes()
RETURNS TABLE (regle text, libelle text, domaine text, cle text, type_reglage text, unite text,
               module text, ecran text, gravite text, description text)
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT * FROM (VALUES
    ('immobilisation_longue', 'Immobilisation longue', 'Maintenance', 'alerte_immobilisation_longue_h', 'seuil', 'h',
     'maintenance', 'immobilisations', 'warning', 'Immobilisation ouverte depuis plus longtemps que le seuil (D-022).'),
    ('intervention_retard', 'Intervention Neemba en retard', 'Maintenance', 'alerte_intervention_retard_active', 'activation', NULL,
     'maintenance', 'interventions-loueur', 'critical', 'Intervention demandée et non prise en charge au-delà du délai contractuel saisi (D-049).'),
    ('controle_non_conforme', 'Contrôle avant départ non conforme', 'HSE', 'alerte_controle_non_conforme_active', 'activation', NULL,
     'trips', 'controles-depart', 'critical', 'Le dernier contrôle avant départ du camion est non conforme (D-054).'),
    ('ecart_carburant', 'Écart d''inventaire carburant', 'Carburant', 'alerte_ecart_carburant_l', 'seuil', 'L',
     'fuel', 'fuel-stocks', 'warning', 'Le dernier inventaire de la cuve s''écarte du solde théorique de plus que le seuil (D-041).'),
    ('document_expire', 'Document ou habilitation expiré', 'Flotte', 'alerte_document_expire_active', 'activation', NULL,
     'vehicles', 'documents', 'warning', 'Document d''engin ou habilitation de chauffeur expiré et non renouvelé (D-051).'),
    ('action_corrective_retard', 'Action corrective en retard', 'HSE', 'alerte_action_corrective_retard_active', 'activation', NULL,
     'trips', 'incidents', 'warning', 'Action corrective ouverte dont l''échéance est dépassée (D-054).'),
    ('voyage_sans_ticket', 'Voyage livré sans ticket CBG', 'Tickets CBG', 'alerte_voyage_sans_ticket_h', 'seuil', 'h',
     'trips', 'tickets-cbg', 'warning', 'Voyage livré depuis plus longtemps que le seuil sans ticket de pesée CBG (D-037).'),
    ('epi_echu', 'EPI à renouveler', 'HSE', 'alerte_epi_echu_active', 'activation', NULL,
     'trips', 'hse-prevention', 'warning', 'Équipement de protection remis dont l''échéance de renouvellement est atteinte (D-068).'),
    ('inspection_retard', 'Inspection en retard', 'HSE', 'alerte_inspection_retard_active', 'activation', NULL,
     'trips', 'hse-prevention', 'warning', 'Inspection planifiée non réalisée à la date prévue (D-068).'),
    ('pneu_profondeur', 'Pneu sous la profondeur minimale', 'Pneus', 'alerte_pneu_profondeur_active', 'activation', NULL,
     'maintenance', 'tires', 'critical', 'Dernière profondeur mesurée sous le seuil de la dimension, du modèle ou du fabricant (D-091).'),
    ('pneu_inspection_retard', 'Inspection de pneu en retard', 'Pneus', 'alerte_pneu_inspection_retard_active', 'activation', NULL,
     'maintenance', 'tires', 'warning', 'Pneu monté sans inspection depuis plus que le délai paramétré (D-091).'),
    ('pneu_degradation_rapide', 'Dégradation rapide d''un pneu', 'Pneus', 'alerte_pneu_degradation_rapide_active', 'activation', NULL,
     'maintenance', 'tires', 'warning', 'Usure mesurée au 1000 km au-dessus du seuil, sur un historique suffisant (D-091).'),
    ('pneu_usure_irreguliere', 'Usure irrégulière', 'Pneus', 'alerte_pneu_usure_irreguliere_active', 'activation', NULL,
     'maintenance', 'tires', 'warning', 'Écart de profondeur entre zones au-dessus du seuil (D-091).'),
    ('pneu_pression', 'Pression hors tolérance', 'Pneus', 'alerte_pneu_pression_active', 'activation', NULL,
     'maintenance', 'tires', 'warning', 'Dernière pression mesurée hors de la plage paramétrée (D-091).'),
    ('pneu_defaut_critique', 'Défaut critique de pneu', 'Pneus', 'alerte_pneu_defaut_critique_active', 'activation', NULL,
     'maintenance', 'tires', 'critical', 'Défaut critique constaté à l''inspection et non levé (D-091).'),
    ('pneu_non_localise', 'Pneu non localisé', 'Pneus', 'alerte_pneu_non_localise_active', 'activation', NULL,
     'maintenance', 'tires', 'warning', 'Pneu sans engin ni site cohérent avec son état (D-091).'),
    ('pneu_montage_incompatible', 'Montage incompatible', 'Pneus', 'alerte_pneu_montage_incompatible_active', 'activation', NULL,
     'maintenance', 'tires', 'critical', 'Pneu monté à une position ou avec une dimension non admise par la configuration de l''engin (D-091).'),
    ('pneu_intervention_longue', 'Intervention de pneu trop longue', 'Pneus', 'alerte_pneu_intervention_longue_active', 'activation', NULL,
     'maintenance', 'tires', 'warning', 'Pneu chez le prestataire au-delà du délai paramétré (D-091).'),
    ('pneu_garantie_proche', 'Fin de garantie proche', 'Pneus', 'alerte_pneu_garantie_proche_active', 'activation', NULL,
     'maintenance', 'tires', 'info', 'Fin de garantie dans le préavis paramétré (D-091).'),
    ('pneu_cout_anormal', 'Coût au km anormal', 'Pneus', 'alerte_pneu_cout_anormal_active', 'activation', NULL,
     'maintenance', 'tires', 'warning', 'Coût au km calculé sur données complètes au-dessus du seuil (D-091).'),
    ('pneu_historique_incomplet', 'Historique de pneu incomplet', 'Pneus', 'alerte_pneu_historique_incomplet_active', 'activation', NULL,
     'maintenance', 'tires', 'info', 'Montage en cours sans compteur : km et coût au km impossibles (D-091).'),
    ('pneu_duree_depassee', 'Durée de vie dépassée', 'Pneus', 'alerte_pneu_duree_depassee_active', 'activation', NULL,
     'maintenance', 'tires', 'warning', 'Âge du pneu (fabrication, achat ou entrée) au-delà de la durée paramétrée (D-091).'),
    ('geo_entree_zone', 'Entrée en zone sous alerte', 'Géorepérage', 'alerte_geo_entree_zone_active', 'activation', NULL,
     'gps_tracking', 'geofencing', 'critical', 'Entrée d''un camion dans une zone dont la règle demande une alerte (zone interdite par défaut), calculée sur positions qualifiées ; indice GPS, jamais une preuve (D-158).'),
    ('geo_sortie_zone', 'Sortie de zone sensible', 'Géorepérage', 'alerte_geo_sortie_zone_active', 'activation', NULL,
     'gps_tracking', 'geofencing', 'warning', 'Sortie d''un camion d''une zone dont la règle demande une alerte, calculée sur positions qualifiées ; indice GPS, jamais une preuve (D-158).')
  ) AS c(regle, libelle, domaine, cle, type_reglage, unite, module, ecran, gravite, description);
$$;
REVOKE EXECUTE ON FUNCTION public.catalogue_regles_alertes() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.catalogue_regles_alertes() TO authenticated;

-- Types d'alerte : reprise de alerts_alert_type_check (20261121230000), plus
-- les deux regles geographiques.
ALTER TABLE public.alerts DROP CONSTRAINT IF EXISTS alerts_alert_type_check;
ALTER TABLE public.alerts ADD CONSTRAINT alerts_alert_type_check CHECK (alert_type IN (
  'vehicle_maintenance', 'fuel_low', 'tire_replacement', 'document_expiry', 'driver_license_expiry', 'insurance_expiry',
  'stock_low', 'invoice_overdue',
  'immobilisation_longue', 'intervention_retard', 'controle_non_conforme', 'ecart_carburant', 'document_expire',
  'action_corrective_retard', 'voyage_sans_ticket', 'epi_echu', 'inspection_retard',
  'pneu_profondeur', 'pneu_inspection_retard', 'pneu_degradation_rapide', 'pneu_usure_irreguliere', 'pneu_pression',
  'pneu_defaut_critique', 'pneu_non_localise', 'pneu_montage_incompatible', 'pneu_intervention_longue',
  'pneu_garantie_proche', 'pneu_cout_anormal', 'pneu_historique_incomplet', 'pneu_duree_depassee',
  'geo_entree_zone', 'geo_sortie_zone'));

-- Candidats : reprise a l'identique de v_alertes_candidates (20261121230000),
-- plus les evenements geographiques.
CREATE OR REPLACE VIEW public.v_alertes_candidates AS
SELECT 'immobilisation_longue'::text AS regle, 'immobilisation'::text AS reference_type, i.id AS reference_id,
       i.vehicle_id, NULL::uuid AS driver_id, v.site_id, 'warning'::text AS severity, 'maintenance'::text AS module, 'immobilisations'::text AS ecran,
       'Immobilisation longue : ' || v.registration AS title,
       'Immobilisé depuis ' || round(extract(epoch FROM (now() - i.debut)) / 3600) || ' h (seuil ' || public.seuil_regle_alerte('immobilisation_longue')
         || ' h) · cause : ' || i.cause || ' · ' || i.description AS message,
       i.debut AS survenu_le
  FROM public.immobilisations i JOIN public.vehicles v ON v.id = i.vehicle_id
 WHERE i.statut = 'ouverte' AND public.seuil_regle_alerte('immobilisation_longue') IS NOT NULL
   AND i.debut < now() - make_interval(secs => public.seuil_regle_alerte('immobilisation_longue')::double precision * 3600)
UNION ALL
SELECT 'intervention_retard', 'intervention_loueur', i.id, i.vehicle_id, NULL, v.site_id, 'critical', 'maintenance', 'interventions-loueur',
       'Intervention Neemba en retard : ' || i.numero || ' (' || v.registration || ')',
       'Demandée le ' || to_char(i.demande_le, 'DD/MM/YYYY HH24:MI') || ', non prise en charge ; délai contractuel ' || i.delai_contractuel_heures || ' h',
       i.demande_le
  FROM public.interventions_loueur i JOIN public.vehicles v ON v.id = i.vehicle_id
 WHERE i.statut = 'demandee' AND i.delai_contractuel_heures IS NOT NULL AND public.regle_alerte_en_service('intervention_retard')
   AND i.demande_le < now() - make_interval(secs => i.delai_contractuel_heures::double precision * 3600)
UNION ALL
SELECT 'controle_non_conforme', 'controle_depart', c.id, c.vehicle_id, c.driver_id, v.site_id, 'critical', 'trips', 'controles-depart',
       'Contrôle avant départ non conforme : ' || v.registration,
       'Contrôle du ' || to_char(c.effectue_le, 'DD/MM/YYYY HH24:MI') || coalesce(' · ' || (
         SELECT string_agg(p.libelle || ' : ' || p.observation, ' ; ') FROM public.controles_depart_points p
          WHERE p.controle_id = c.id AND p.resultat = 'non_conforme' AND p.bloquant), ''),
       c.effectue_le
  FROM public.controles_depart c JOIN public.vehicles v ON v.id = c.vehicle_id
 WHERE c.resultat = 'non_conforme' AND public.regle_alerte_en_service('controle_non_conforme')
   AND NOT EXISTS (SELECT 1 FROM public.controles_depart n WHERE n.vehicle_id = c.vehicle_id
                    AND (n.effectue_le, n.saisi_le) > (c.effectue_le, c.saisi_le))
UNION ALL
SELECT 'ecart_carburant', 'inventaire_carburant', i.id, NULL, NULL, s.site_id, 'warning', 'fuel', 'fuel-stocks',
       'Écart d''inventaire carburant : ' || s.code || ' ' || s.libelle,
       'Inventaire du ' || to_char(i.date_mesure, 'DD/MM/YYYY HH24:MI') || ' : écart ' || round(i.ecart, 1) || ' L (seuil '
         || public.seuil_regle_alerte('ecart_carburant') || ' L)',
       i.date_mesure
  FROM public.inventaires_carburant i JOIN public.stockages_carburant s ON s.id = i.stockage_id
 WHERE i.statut <> 'rejete' AND i.ecart IS NOT NULL AND public.seuil_regle_alerte('ecart_carburant') IS NOT NULL
   AND abs(i.ecart) > public.seuil_regle_alerte('ecart_carburant')
   AND NOT EXISTS (SELECT 1 FROM public.inventaires_carburant n WHERE n.stockage_id = i.stockage_id AND n.statut <> 'rejete'
                    AND (n.date_mesure, n.cree_le) > (i.date_mesure, i.cree_le))
UNION ALL
SELECT 'document_expire', 'vehicle_document', d.id, d.vehicle_id, NULL, v.site_id, 'warning', 'vehicles', 'documents',
       'Document expiré : ' || d.document_name || ' (' || v.registration || ')',
       'Expiré le ' || to_char(d.expiry_date, 'DD/MM/YYYY') || ', aucun document de même type valide',
       d.expiry_date::timestamptz
  FROM public.vehicle_documents d JOIN public.vehicles v ON v.id = d.vehicle_id
 WHERE d.status <> 'archived' AND d.expiry_date < current_date AND public.regle_alerte_en_service('document_expire')
   AND NOT EXISTS (SELECT 1 FROM public.vehicle_documents n WHERE n.vehicle_id = d.vehicle_id AND n.document_type = d.document_type
                    AND n.id <> d.id AND n.status <> 'archived' AND n.expiry_date >= current_date)
UNION ALL
SELECT 'document_expire', 'habilitation_chauffeur', h.id, NULL, h.driver_id, dr.site_id, 'warning', 'drivers', 'habilitations',
       'Habilitation expirée : ' || coalesce(h.libelle, h.type) || ' (' || dr.name || ')',
       'Expirée le ' || to_char(h.expire_le, 'DD/MM/YYYY') || ', non renouvelée',
       h.expire_le::timestamptz
  FROM public.habilitations_chauffeur h JOIN public.drivers dr ON dr.id = h.driver_id
 WHERE h.revoque_le IS NULL AND h.expire_le < current_date AND public.regle_alerte_en_service('document_expire')
   AND NOT EXISTS (SELECT 1 FROM public.habilitations_chauffeur n WHERE n.driver_id = h.driver_id AND n.type = h.type
                    AND n.revoque_le IS NULL AND n.delivre_le > h.delivre_le AND (n.expire_le IS NULL OR n.expire_le >= current_date))
UNION ALL
SELECT 'action_corrective_retard', 'action_corrective', a.id, inc.vehicle_id, NULL,
       coalesce(inc.site_id, (SELECT t.departure_site_id FROM public.trips t WHERE t.id = inc.trip_id), ins.site_id),
       'warning', 'trips', CASE WHEN a.inspection_id IS NOT NULL THEN 'hse-prevention' ELSE 'incidents' END,
       'Action corrective en retard : ' || coalesce(inc.numero, ins.numero),
       a.libelle || ' · ' || a.responsable || ' · échéance ' || to_char(a.echeance, 'DD/MM/YYYY'),
       a.echeance::timestamptz
  FROM public.actions_correctives a
  LEFT JOIN public.incidents inc ON inc.id = a.incident_id
  LEFT JOIN public.inspections ins ON ins.id = a.inspection_id
 WHERE a.statut = 'ouverte' AND a.echeance < current_date AND public.regle_alerte_en_service('action_corrective_retard')
UNION ALL
SELECT 'voyage_sans_ticket', 'trip', t.id, t.vehicle_id, t.driver_id, t.departure_site_id, 'warning', 'trips', 'tickets-cbg',
       'Voyage livré sans ticket CBG : ' || coalesce(t.reference, t.id::text),
       'Livré le ' || to_char(l.livre_le, 'DD/MM/YYYY HH24:MI') || ', aucun ticket après ' || public.seuil_regle_alerte('voyage_sans_ticket') || ' h',
       l.livre_le
  FROM public.trips t
  JOIN LATERAL (SELECT min(e.survenu_le) AS livre_le FROM public.trip_events e WHERE e.trip_id = t.id AND e.etat_apres = 'DELIVERED') l ON true
 WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED') AND public.seuil_regle_alerte('voyage_sans_ticket') IS NOT NULL
   AND l.livre_le < now() - make_interval(secs => public.seuil_regle_alerte('voyage_sans_ticket')::double precision * 3600)
   AND NOT EXISTS (SELECT 1 FROM public.tickets_pesee_cbg k WHERE k.trip_id = t.id)
UNION ALL
SELECT 'epi_echu', 'dotation_epi', d.id, NULL, d.driver_id, d.site_id, 'warning', 'trips', 'hse-prevention',
       'EPI à renouveler : ' || d.type_epi || ' · ' || d.beneficiaire,
       d.numero || ' remis le ' || to_char(d.remis_le, 'DD/MM/YYYY') || ', échéance ' || to_char(d.echeance_renouvellement, 'DD/MM/YYYY'),
       d.echeance_renouvellement::timestamptz
  FROM public.dotations_epi d
 WHERE d.statut = 'remis' AND d.echeance_renouvellement <= current_date AND public.regle_alerte_en_service('epi_echu')
UNION ALL
SELECT 'inspection_retard', 'inspection', s.id, NULL, NULL, s.site_id, 'warning', 'trips', 'hse-prevention',
       'Inspection en retard : ' || s.numero || ' · ' || s.objet,
       'Prévue le ' || to_char(s.prevue_le, 'DD/MM/YYYY') || ' · responsable ' || s.responsable,
       s.prevue_le::timestamptz
  FROM public.inspections s
 WHERE s.statut = 'planifiee' AND s.prevue_le < current_date AND public.regle_alerte_en_service('inspection_retard')

UNION ALL
SELECT 'pneu_profondeur', 'pneu_operation', w.mesure_id, w.vehicle_id, NULL, w.site_suivi_id, 'critical', 'maintenance', 'tires',
       'Pneu sous la profondeur minimale : ' || w.code_sigtb,
       'Mesure du ' || to_char(w.mesure_le, 'DD/MM/YYYY') || ' : ' || w.profondeur_mm || ' mm (seuil ' || w.profondeur_min_mm || ' mm)',
       w.mesure_le
  FROM public.v_pneus_surveillance w
 WHERE w.profondeur_mm < w.profondeur_min_mm AND public.regle_alerte_en_service('pneu_profondeur')
UNION ALL
SELECT 'pneu_inspection_retard', 'pneu_operation', w.suivi_operation_id, w.vehicle_id, NULL, w.site_suivi_id, 'warning', 'maintenance', 'tires',
       'Inspection de pneu en retard : ' || w.code_sigtb || coalesce(' (' || w.registration || ' ' || w."position" || ')', ''),
       'Dernière inspection ou montage le ' || to_char(w.suivi_le, 'DD/MM/YYYY') || ' (délai ' || w.inspection_max_jours || ' j)',
       w.suivi_le
  FROM public.v_pneus_surveillance w
 WHERE w.status = 'active' AND w.suivi_le < now() - make_interval(days => w.inspection_max_jours)
   AND public.regle_alerte_en_service('pneu_inspection_retard')
UNION ALL
SELECT 'pneu_degradation_rapide', 'pneu_operation', w.mesure_id, w.vehicle_id, NULL, w.site_suivi_id, 'warning', 'maintenance', 'tires',
       'Dégradation rapide : ' || w.code_sigtb,
       'Usure ' || w.usure_mm_1000km || ' mm/1000 km (seuil ' || w.degradation_max_mm_1000km || ')',
       w.mesure_le
  FROM public.v_pneus_surveillance w
 WHERE w.usure_mm_1000km > w.degradation_max_mm_1000km AND public.regle_alerte_en_service('pneu_degradation_rapide')
UNION ALL
SELECT 'pneu_usure_irreguliere', 'pneu_inspection', w.inspection_id, w.vehicle_id, NULL, w.site_suivi_id, 'warning', 'maintenance', 'tires',
       'Usure irrégulière : ' || w.code_sigtb,
       'Écart entre zones ' || w.ecart_mm || ' mm (seuil ' || w.ecart_usure_max_mm || ' mm)',
       w.mesure_le
  FROM public.v_pneus_surveillance w
 WHERE w.ecart_mm > w.ecart_usure_max_mm AND public.regle_alerte_en_service('pneu_usure_irreguliere')
UNION ALL
SELECT 'pneu_pression', 'pneu_operation', w.pression_operation_id, w.vehicle_id, NULL, w.site_suivi_id, 'warning', 'maintenance', 'tires',
       'Pression hors tolérance : ' || w.code_sigtb,
       'Mesure du ' || to_char(w.pression_le, 'DD/MM/YYYY') || ' : ' || w.pression_bar || ' bar (plage '
         || coalesce(w.pression_min_bar::text, '-') || ' à ' || coalesce(w.pression_max_bar::text, '-') || ')',
       w.pression_le
  FROM public.v_pneus_surveillance w
 WHERE (w.pression_bar < w.pression_min_bar OR w.pression_bar > w.pression_max_bar) AND public.regle_alerte_en_service('pneu_pression')
UNION ALL
SELECT 'pneu_defaut_critique', 'pneu_operation', w.defaut_critique_operation_id, w.vehicle_id, NULL, w.site_suivi_id, 'critical', 'maintenance', 'tires',
       'Défaut critique : ' || w.code_sigtb || coalesce(' (' || w.registration || ' ' || w."position" || ')', ''),
       'Défaut critique constaté à l''inspection, non levé',
       (SELECT o.effectue_le FROM public.pneus_operations o WHERE o.id = w.defaut_critique_operation_id)
  FROM public.v_pneus_surveillance w
 WHERE w.defaut_critique_operation_id IS NOT NULL AND public.regle_alerte_en_service('pneu_defaut_critique')
UNION ALL
SELECT 'pneu_non_localise', 'tire', w.id, w.vehicle_id, NULL, w.site_suivi_id, 'warning', 'maintenance', 'tires',
       'Pneu non localisé : ' || w.code_sigtb, 'État ' || w.status || ' sans engin, position, site ou intervention cohérents', now()
  FROM public.v_pneus_surveillance w
 WHERE ((w.status = 'active' AND (w.vehicle_id IS NULL OR w."position" IS NULL))
        OR (w.status IN ('stored', 'damaged') AND w.site_id IS NULL)
        OR (w.status = 'en_intervention' AND w.intervention_id IS NULL))
   AND public.regle_alerte_en_service('pneu_non_localise')
UNION ALL
SELECT 'pneu_montage_incompatible', 'pneu_operation', w.position_operation_id, w.vehicle_id, NULL, w.site_suivi_id, 'critical', 'maintenance', 'tires',
       'Montage incompatible : ' || w.code_sigtb || ' (' || w.registration || ')', w.incompatibilite, now()
  FROM public.v_pneus_surveillance w
 WHERE w.incompatibilite IS NOT NULL AND w.position_operation_id IS NOT NULL AND public.regle_alerte_en_service('pneu_montage_incompatible')
UNION ALL
SELECT 'pneu_intervention_longue', 'pneu_intervention', w.intervention_id, NULL, NULL, w.site_suivi_id, 'warning', 'maintenance', 'tires',
       'Intervention trop longue : ' || w.intervention_numero || ' (' || w.code_sigtb || ')',
       'Envoyé le ' || to_char(w.envoye_le, 'DD/MM/YYYY') || ', délai ' || w.intervention_max_jours || ' j',
       w.envoye_le
  FROM public.v_pneus_surveillance w
 WHERE w.intervention_id IS NOT NULL AND w.envoye_le < now() - make_interval(days => w.intervention_max_jours)
   AND public.regle_alerte_en_service('pneu_intervention_longue')
UNION ALL
SELECT 'pneu_garantie_proche', 'tire', w.id, w.vehicle_id, NULL, w.site_suivi_id, 'info', 'maintenance', 'tires',
       'Fin de garantie proche : ' || w.code_sigtb, 'Garantie jusqu''au ' || to_char(w.garantie_fin, 'DD/MM/YYYY'),
       w.garantie_fin::timestamptz
  FROM public.v_pneus_surveillance w
 WHERE w.garantie_fin BETWEEN current_date AND current_date + w.garantie_preavis_jours
   AND public.regle_alerte_en_service('pneu_garantie_proche')
UNION ALL
SELECT 'pneu_cout_anormal', 'tire', w.id, w.vehicle_id, NULL, w.site_suivi_id, 'warning', 'maintenance', 'tires',
       'Coût au km anormal : ' || w.code_sigtb, w.cout_km || ' GNF/km (seuil ' || w.cout_km_max || ')', now()
  FROM public.v_pneus_surveillance w
 WHERE w.cout_km > w.cout_km_max AND public.regle_alerte_en_service('pneu_cout_anormal')
UNION ALL
SELECT 'pneu_historique_incomplet', 'pneu_operation', w.montage_id, w.vehicle_id, NULL, w.site_suivi_id, 'info', 'maintenance', 'tires',
       'Historique incomplet : ' || w.code_sigtb, 'Montage sans compteur kilométrique : km et coût au km non calculables',
       now()
  FROM public.v_pneus_surveillance w
 WHERE w.montage_sans_km AND public.regle_alerte_en_service('pneu_historique_incomplet')
UNION ALL
SELECT 'pneu_duree_depassee', 'tire', w.id, w.vehicle_id, NULL, w.site_suivi_id, 'warning', 'maintenance', 'tires',
       'Durée de vie dépassée : ' || w.code_sigtb,
       'En service depuis le ' || to_char(w.debut_vie, 'DD/MM/YYYY') || ' (durée ' || w.duree_max_jours || ' j)',
       w.debut_vie::timestamptz
  FROM public.v_pneus_surveillance w
 WHERE w.debut_vie < current_date - w.duree_max_jours AND public.regle_alerte_en_service('pneu_duree_depassee')
UNION ALL
-- D-158 : evenements geographiques d'une zone sous alerte (fait date, sans
-- seuil) ; l'alerte reste jusqu'a sa resolution motivee.
SELECT CASE e.type WHEN 'entree' THEN 'geo_entree_zone' ELSE 'geo_sortie_zone' END, 'evenement_geo', e.id, e.vehicle_id, e.driver_id,
       coalesce(z.site_id, v.site_id), CASE e.type WHEN 'entree' THEN 'critical' ELSE 'warning' END, 'gps_tracking', 'geofencing',
       CASE e.type WHEN 'entree' THEN 'Entrée en zone : ' ELSE 'Sortie de zone : ' END || z.libelle || ' (' || v.registration || ')',
       'Indice GPS calculé sur positions qualifiées, capture du ' || to_char(e.survenu_le AT TIME ZONE 'Africa/Conakry', 'DD/MM/YYYY HH24:MI:SS')
         || ' ; à vérifier, ne prouve aucune opération.',
       e.survenu_le
  FROM public.evenements_geographiques e
  JOIN public.infrastructures_site z ON z.id = e.zone_id
  JOIN public.vehicles v ON v.id = e.vehicle_id
 WHERE (e.type = 'entree' AND z.alerte_entree AND public.regle_alerte_en_service('geo_entree_zone'))
    OR (e.type = 'sortie' AND z.alerte_sortie AND public.regle_alerte_en_service('geo_sortie_zone'));
REVOKE ALL ON public.v_alertes_candidates FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.v_alertes_candidates TO service_role;
