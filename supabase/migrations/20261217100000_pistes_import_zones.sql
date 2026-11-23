/*
  # Pistes dessinees, distances proposees et import de zones a valider
  (lot plans de site, decision proposee D-206)

  Les zones et les pistes dessinees sur la carte s'ecrivent par les
  fonctions existantes du referentiel geographique (enregistrer_zone_site,
  changer_statut_zone_site, D-158). Cette migration ajoute :

  1. `longueur_piste_m(zone)` : longueur geodesique d'une route ou d'un
     troncon par PostGIS (st_length sur geography, ellipsoide WGS 84).
  2. `propositions_distance_piste` : une piste peut etre proposee comme
     distance de reference entre deux sites. La longueur est calculee par le
     serveur a la proposition (jamais saisie). La validation, par une autre
     personne que l'auteur de la proposition et sous droit contrats
     (comme `definir_distance_reference`, T2-04), cree la distance de
     reference par cette fonction, avec sa source. Une piste modifiee depuis
     la proposition est refusee. Une distance de reference n'est jamais
     facturee automatiquement (D-043 : distance validee par voyage, decision
     humaine) ; elle n'est qu'une reference.
  3. `zones_a_valider` : import d'une liste de noms (code, type, libelle)
     pour preremplir le referentiel. Rien n'est cree dans
     `infrastructures_site` a l'import : chaque ligne reste « a valider »
     jusqu'a ce qu'une personne dessine sa forme
     (`creer_zone_depuis_import`, qui passe par enregistrer_zone_site) ou la
     rejette (motif).

  Journal : `journal_cartographie` (migration 20261217090000).
  Additive et idempotente.
*/

-- ===================================================================
-- 1. Longueur d'une piste
-- ===================================================================

-- Invocateur : la politique de lecture de infrastructures_site s'applique.
CREATE OR REPLACE FUNCTION public.longueur_piste_m(p_zone uuid)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT round(extensions.st_length(extensions.geography(i.geom))::numeric, 1)
    FROM public.infrastructures_site i
   WHERE i.id = p_zone AND public.geo_categorie_type(i.type) = 'voie'
     AND i.geom IS NOT NULL AND extensions.st_dimension(i.geom) = 1;
$$;
REVOKE EXECUTE ON FUNCTION public.longueur_piste_m(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.longueur_piste_m(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.geo_exiger_ecriture_libre()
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
  IF NOT (public.is_admin() OR public.has_module_write('settings') OR public.has_module_write('trips')) THEN
    RAISE EXCEPTION 'Droit d''ecriture du referentiel des sites ou de l''exploitation requis' USING ERRCODE = '42501';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.geo_exiger_ecriture_libre() FROM PUBLIC, anon, authenticated;

-- ===================================================================
-- 2. Propositions de distance de reference depuis une piste
-- ===================================================================

CREATE TABLE IF NOT EXISTS public.propositions_distance_piste (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  zone_id uuid NOT NULL REFERENCES public.infrastructures_site(id),
  version_zone integer NOT NULL,
  site_depart_id uuid NOT NULL REFERENCES public.sites(id),
  site_arrivee_id uuid NOT NULL REFERENCES public.sites(id),
  longueur_m numeric NOT NULL CHECK (longueur_m > 0),
  distance_km numeric NOT NULL CHECK (distance_km > 0),
  commentaire text,
  statut text NOT NULL DEFAULT 'proposee' CHECK (statut IN ('proposee', 'validee', 'rejetee')),
  propose_par uuid NOT NULL REFERENCES auth.users(id),
  propose_le timestamptz NOT NULL DEFAULT now(),
  decide_par uuid REFERENCES auth.users(id),
  decide_le timestamptz,
  motif_decision text,
  distance_reference_id uuid REFERENCES public.distances_reference(id),
  CHECK (site_depart_id <> site_arrivee_id),
  CHECK ((statut = 'proposee') = (decide_le IS NULL) AND (decide_le IS NULL) = (decide_par IS NULL)),
  CHECK ((statut = 'validee') = (distance_reference_id IS NOT NULL)),
  CONSTRAINT propositions_distance_separation CHECK (statut <> 'validee' OR decide_par <> propose_par),
  CHECK (statut <> 'rejetee' OR char_length(btrim(coalesce(motif_decision, ''))) >= 3)
);
CREATE UNIQUE INDEX IF NOT EXISTS propositions_distance_piste_ouverte
  ON public.propositions_distance_piste (zone_id, site_depart_id, site_arrivee_id) WHERE statut = 'proposee';
COMMENT ON TABLE public.propositions_distance_piste IS 'D-206 : longueur PostGIS d''une piste proposee comme distance de reference ; validee par une autre personne sous droit contrats ; jamais facturee automatiquement (D-043).';

CREATE OR REPLACE FUNCTION public.garde_propositions_distance()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF TG_OP IN ('DELETE', 'TRUNCATE') THEN
    RAISE EXCEPTION 'Une proposition de distance ne se supprime pas' USING ERRCODE = '42501';
  END IF;
  IF OLD.statut <> 'proposee' THEN
    RAISE EXCEPTION 'Proposition deja decidee : definitive' USING ERRCODE = '42501';
  END IF;
  IF (to_jsonb(NEW) - ARRAY['statut', 'decide_par', 'decide_le', 'motif_decision', 'distance_reference_id'])
     IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['statut', 'decide_par', 'decide_le', 'motif_decision', 'distance_reference_id']) THEN
    RAISE EXCEPTION 'Proposition immuable : seule la decision s''enregistre' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.garde_propositions_distance() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS garde_propositions_distance ON public.propositions_distance_piste;
CREATE TRIGGER garde_propositions_distance BEFORE UPDATE OR DELETE ON public.propositions_distance_piste
  FOR EACH ROW EXECUTE FUNCTION public.garde_propositions_distance();
DROP TRIGGER IF EXISTS garde_propositions_distance_vidage ON public.propositions_distance_piste;
CREATE TRIGGER garde_propositions_distance_vidage BEFORE TRUNCATE ON public.propositions_distance_piste
  FOR EACH STATEMENT EXECUTE FUNCTION public.garde_propositions_distance();

ALTER TABLE public.propositions_distance_piste ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.propositions_distance_piste FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.propositions_distance_piste TO authenticated;
GRANT ALL ON public.propositions_distance_piste TO service_role;
DROP POLICY IF EXISTS lecture ON public.propositions_distance_piste;
CREATE POLICY lecture ON public.propositions_distance_piste FOR SELECT TO authenticated
  USING ((public.site_permis(site_depart_id) OR public.site_permis(site_arrivee_id))
         AND (public.is_admin() OR public.has_module_view('contracts') OR public.has_module_view('settings')
              OR public.has_module_view('trips')));

CREATE OR REPLACE FUNCTION public.proposer_distance_piste(p_zone uuid, p_site_depart uuid, p_site_arrivee uuid,
  p_commentaire text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  z public.infrastructures_site;
  v_longueur numeric;
  v_version integer;
  n public.propositions_distance_piste;
BEGIN
  PERFORM public.geo_exiger_ecriture_libre();
  SELECT * INTO z FROM public.infrastructures_site WHERE id = p_zone;
  IF NOT FOUND OR (z.site_id IS NOT NULL AND NOT public.site_permis(z.site_id)) THEN
    RAISE EXCEPTION 'Piste introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  IF public.geo_categorie_type(z.type) <> 'voie' OR z.geom IS NULL OR extensions.st_dimension(z.geom) <> 1 THEN
    RAISE EXCEPTION 'Seule une route ou un troncon dessine en ligne se propose comme distance' USING ERRCODE = '22023';
  END IF;
  IF z.statut <> 'en_service' THEN
    RAISE EXCEPTION 'Piste % : non proposable', z.statut USING ERRCODE = '22023';
  END IF;
  IF p_site_depart IS NULL OR p_site_arrivee IS NULL OR p_site_depart = p_site_arrivee THEN
    RAISE EXCEPTION 'Sites de depart et d''arrivee distincts obligatoires' USING ERRCODE = '22023';
  END IF;
  IF (SELECT count(*) FROM public.sites s WHERE s.id IN (p_site_depart, p_site_arrivee)) <> 2 THEN
    RAISE EXCEPTION 'Site introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF NOT (public.site_permis(p_site_depart) OR public.site_permis(p_site_arrivee)) THEN
    RAISE EXCEPTION 'Trajet hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  v_longueur := round(extensions.st_length(extensions.geography(z.geom))::numeric, 1);
  SELECT coalesce(max(v.version), 0) INTO v_version FROM public.infrastructures_site_versions v WHERE v.infrastructure_id = p_zone;
  INSERT INTO public.propositions_distance_piste (zone_id, version_zone, site_depart_id, site_arrivee_id, longueur_m, distance_km,
    commentaire, propose_par)
  VALUES (p_zone, v_version, p_site_depart, p_site_arrivee, v_longueur, round(v_longueur / 1000, 3),
    nullif(btrim(coalesce(p_commentaire, '')), ''), auth.uid())
  RETURNING * INTO n;
  PERFORM public.journaliser_cartographie('proposition_distance', n.id, p_site_depart, 'proposition', NULL, to_jsonb(n), p_commentaire);
  RETURN n.id;
END;
$$;

CREATE OR REPLACE FUNCTION public.valider_proposition_distance(p_id uuid, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  pr public.propositions_distance_piste;
  n public.propositions_distance_piste;
  z public.infrastructures_site;
  v_version integer;
  v_existante numeric;
  v_ref uuid;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Connexion requise' USING ERRCODE = '42501'; END IF;
  SELECT * INTO pr FROM public.propositions_distance_piste WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT (public.site_permis(pr.site_depart_id) OR public.site_permis(pr.site_arrivee_id)) THEN
    RAISE EXCEPTION 'Proposition introuvable' USING ERRCODE = 'P0002';
  END IF;
  PERFORM public.exiger_ecriture_contrats();
  IF pr.statut <> 'proposee' THEN
    RAISE EXCEPTION 'Proposition deja %', pr.statut USING ERRCODE = '22023';
  END IF;
  IF pr.propose_par = auth.uid() THEN
    RAISE EXCEPTION 'Separation des taches : la distance est validee par une autre personne que l''auteur de la proposition'
      USING ERRCODE = '42501';
  END IF;
  -- Ni l'auteur du trace (creation, modification ou reprise jusqu'a la
  -- version proposee) : il ne valide pas la longueur de sa propre forme.
  IF EXISTS (SELECT 1 FROM public.infrastructures_site_versions v
              WHERE v.infrastructure_id = pr.zone_id AND v.version <= pr.version_zone
                AND v.action IN ('creation', 'modification', 'reprise') AND v.auteur = auth.uid()) THEN
    RAISE EXCEPTION 'Separation des taches : la distance est validee par une autre personne que l''auteur du trace de la piste'
      USING ERRCODE = '42501';
  END IF;
  SELECT * INTO z FROM public.infrastructures_site WHERE id = pr.zone_id;
  SELECT coalesce(max(v.version), 0) INTO v_version FROM public.infrastructures_site_versions v WHERE v.infrastructure_id = pr.zone_id;
  IF z.statut <> 'en_service' OR v_version <> pr.version_zone
     OR round(extensions.st_length(extensions.geography(z.geom))::numeric, 1) <> pr.longueur_m THEN
    RAISE EXCEPTION 'La piste a change depuis la proposition (forme, version ou statut) : rejeter et proposer a nouveau' USING ERRCODE = '22023';
  END IF;
  SELECT r.distance_km INTO v_existante FROM public.distances_reference r
   WHERE r.site_depart_id = pr.site_depart_id AND r.site_arrivee_id = pr.site_arrivee_id AND r.actif;
  IF FOUND THEN
    RAISE EXCEPTION 'Une distance de reference active existe deja pour ce trajet (% km) : la desactiver d''abord, motif a l''appui (Kilometrage)', v_existante
      USING ERRCODE = '23505';
  END IF;
  v_ref := public.definir_distance_reference(jsonb_build_object(
    'site_depart_id', pr.site_depart_id, 'site_arrivee_id', pr.site_arrivee_id, 'distance_km', pr.distance_km,
    'source', format('Longueur PostGIS de la piste %s (version %s, %s m), proposition %s validee', z.code, pr.version_zone, pr.longueur_m, pr.id)));
  UPDATE public.propositions_distance_piste SET statut = 'validee', decide_par = auth.uid(), decide_le = now(),
         motif_decision = nullif(btrim(coalesce(p_motif, '')), ''), distance_reference_id = v_ref
   WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_cartographie('proposition_distance', p_id, pr.site_depart_id, 'validation', to_jsonb(pr), to_jsonb(n), p_motif);
  RETURN v_ref;
END;
$$;

-- Rejet (droit contrats) ou retrait par l'auteur ; motif obligatoire.
CREATE OR REPLACE FUNCTION public.rejeter_proposition_distance(p_id uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  pr public.propositions_distance_piste;
  n public.propositions_distance_piste;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Connexion requise' USING ERRCODE = '42501'; END IF;
  SELECT * INTO pr FROM public.propositions_distance_piste WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT (public.site_permis(pr.site_depart_id) OR public.site_permis(pr.site_arrivee_id)) THEN
    RAISE EXCEPTION 'Proposition introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF pr.propose_par <> auth.uid() THEN
    PERFORM public.exiger_ecriture_contrats();
  END IF;
  IF pr.statut <> 'proposee' THEN RAISE EXCEPTION 'Proposition deja %', pr.statut USING ERRCODE = '22023'; END IF;
  IF v_motif IS NULL OR char_length(v_motif) < 3 THEN
    RAISE EXCEPTION 'Motif de rejet obligatoire (3 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  UPDATE public.propositions_distance_piste SET statut = 'rejetee', decide_par = auth.uid(), decide_le = now(), motif_decision = v_motif
   WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_cartographie('proposition_distance', p_id, pr.site_depart_id, 'rejet', to_jsonb(pr), to_jsonb(n), v_motif);
END;
$$;

-- Journal : une proposition de distance se lit comme la proposition elle-meme
-- (site de depart ou d'arrivee) ; plans et seuil restent reserves a settings.
DROP POLICY IF EXISTS lecture ON public.journal_cartographie;
CREATE POLICY lecture ON public.journal_cartographie FOR SELECT TO authenticated
  USING (CASE WHEN objet_type = 'proposition_distance'
                   THEN EXISTS (SELECT 1 FROM public.propositions_distance_piste p WHERE p.id = objet_id)
              WHEN objet_type IN ('plan_site', 'seuil_calage') OR site_id IS NULL
                   THEN (site_id IS NULL OR public.site_permis(site_id)) AND (public.is_admin() OR public.has_module_view('settings'))
              ELSE public.site_permis(site_id)
                   AND (public.is_admin() OR public.has_module_view('settings') OR public.has_module_view('contracts')
                        OR public.has_module_view('trips')) END);

CREATE OR REPLACE VIEW public.v_propositions_distance_piste WITH (security_invoker = true) AS
SELECT pr.id, pr.zone_id, z.code AS zone_code, z.libelle AS zone_libelle, pr.version_zone,
       pr.site_depart_id, sd.name AS site_depart_nom, pr.site_arrivee_id, sa.name AS site_arrivee_nom,
       pr.longueur_m, pr.distance_km, pr.commentaire, pr.statut,
       pr.propose_par, pp.full_name AS propose_par_nom, pr.propose_le,
       pr.decide_par, pd.full_name AS decide_par_nom, pr.decide_le, pr.motif_decision, pr.distance_reference_id,
       (SELECT r.distance_km FROM public.distances_reference r
         WHERE r.site_depart_id = pr.site_depart_id AND r.site_arrivee_id = pr.site_arrivee_id AND r.actif) AS distance_active_km
  FROM public.propositions_distance_piste pr
  LEFT JOIN public.infrastructures_site z ON z.id = pr.zone_id
  JOIN public.sites sd ON sd.id = pr.site_depart_id
  JOIN public.sites sa ON sa.id = pr.site_arrivee_id
  LEFT JOIN public.profiles pp ON pp.id = pr.propose_par
  LEFT JOIN public.profiles pd ON pd.id = pr.decide_par;
REVOKE ALL ON public.v_propositions_distance_piste FROM PUBLIC, anon;
GRANT SELECT ON public.v_propositions_distance_piste TO authenticated, service_role;

-- ===================================================================
-- 3. Zones importees a valider
-- ===================================================================

CREATE TABLE IF NOT EXISTS public.zones_a_valider (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  lot uuid NOT NULL,
  rang integer NOT NULL,
  site_id uuid NOT NULL REFERENCES public.sites(id),
  code text NOT NULL CHECK (code ~ '^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$'),
  type text NOT NULL CHECK (type IN (
    'point_chargement', 'depot_reception', 'pont_bascule', 'station_carburant', 'atelier', 'zone_securite',
    'zone_attente', 'depot_engins', 'zone_interdite', 'zone_temporaire', 'perimetre_site', 'poste_controle',
    'route', 'troncon')),
  libelle text NOT NULL CHECK (char_length(btrim(libelle)) BETWEEN 1 AND 200),
  source text NOT NULL CHECK (char_length(btrim(source)) BETWEEN 2 AND 300),
  statut text NOT NULL DEFAULT 'a_valider' CHECK (statut IN ('a_valider', 'creee', 'rejetee')),
  importe_par uuid NOT NULL REFERENCES auth.users(id),
  importe_le timestamptz NOT NULL DEFAULT now(),
  traite_par uuid REFERENCES auth.users(id),
  traite_le timestamptz,
  motif_rejet text,
  zone_id uuid REFERENCES public.infrastructures_site(id),
  CHECK ((statut = 'a_valider') = (traite_le IS NULL) AND (traite_le IS NULL) = (traite_par IS NULL)),
  CHECK ((statut = 'creee') = (zone_id IS NOT NULL)),
  CHECK (statut <> 'rejetee' OR char_length(btrim(coalesce(motif_rejet, ''))) >= 3)
);
CREATE UNIQUE INDEX IF NOT EXISTS zones_a_valider_code_ouvert ON public.zones_a_valider (lower(code)) WHERE statut = 'a_valider';
COMMENT ON TABLE public.zones_a_valider IS 'D-206 : noms de zones importes (code, type, libelle), a valider ; rien n''est cree au referentiel avant que la forme soit dessinee (creer_zone_depuis_import) ; rejet motive.';

CREATE OR REPLACE FUNCTION public.garde_zones_a_valider()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF TG_OP IN ('DELETE', 'TRUNCATE') THEN
    RAISE EXCEPTION 'Une ligne importee ne se supprime pas : rejet motive' USING ERRCODE = '42501';
  END IF;
  IF OLD.statut <> 'a_valider' THEN
    RAISE EXCEPTION 'Ligne importee deja traitee' USING ERRCODE = '42501';
  END IF;
  IF (to_jsonb(NEW) - ARRAY['statut', 'traite_par', 'traite_le', 'motif_rejet', 'zone_id'])
     IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['statut', 'traite_par', 'traite_le', 'motif_rejet', 'zone_id']) THEN
    RAISE EXCEPTION 'Ligne importee immuable : seul son traitement s''enregistre' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.garde_zones_a_valider() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS garde_zones_a_valider ON public.zones_a_valider;
CREATE TRIGGER garde_zones_a_valider BEFORE UPDATE OR DELETE ON public.zones_a_valider
  FOR EACH ROW EXECUTE FUNCTION public.garde_zones_a_valider();
DROP TRIGGER IF EXISTS garde_zones_a_valider_vidage ON public.zones_a_valider;
CREATE TRIGGER garde_zones_a_valider_vidage BEFORE TRUNCATE ON public.zones_a_valider
  FOR EACH STATEMENT EXECUTE FUNCTION public.garde_zones_a_valider();

ALTER TABLE public.zones_a_valider ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.zones_a_valider FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.zones_a_valider TO authenticated;
GRANT ALL ON public.zones_a_valider TO service_role;
DROP POLICY IF EXISTS lecture ON public.zones_a_valider;
CREATE POLICY lecture ON public.zones_a_valider FOR SELECT TO authenticated
  USING (public.site_permis(site_id)
         AND (public.is_admin() OR public.has_module_view('settings') OR public.has_module_view('trips')
              OR public.has_module_view('gps_tracking')));

-- p_lignes : [{"code": "...", "type": "...", "libelle": "..."}] (500 au plus).
-- Les lignes valides sont enregistrees « a valider » ; les autres sont
-- rendues avec leur motif, rien n'est corrige ni complete.
CREATE OR REPLACE FUNCTION public.importer_zones_a_valider(p_site uuid, p_lignes jsonb, p_source text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_lot uuid := gen_random_uuid();
  v_source text := btrim(coalesce(p_source, ''));
  l jsonb;
  i integer := 0;
  v_code text; v_type text; v_libelle text;
  v_vus text[] := '{}';
  v_ignorees jsonb := '[]'::jsonb;
  v_nb integer := 0;
  v_motif text;
BEGIN
  PERFORM public.geo_exiger_ecriture_libre();
  IF p_site IS NULL OR NOT EXISTS (SELECT 1 FROM public.sites s WHERE s.id = p_site) THEN
    RAISE EXCEPTION 'Site introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF char_length(v_source) < 2 THEN
    RAISE EXCEPTION 'Source de la liste obligatoire (fichier, document, auteur)' USING ERRCODE = '22023';
  END IF;
  IF p_lignes IS NULL OR jsonb_typeof(p_lignes) IS DISTINCT FROM 'array' OR jsonb_array_length(p_lignes) = 0 THEN
    RAISE EXCEPTION 'Liste de zones vide' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_lignes) > 500 THEN
    RAISE EXCEPTION 'Au plus 500 lignes par import' USING ERRCODE = '22023';
  END IF;
  FOR l IN SELECT value FROM jsonb_array_elements(p_lignes) LOOP
    i := i + 1;
    v_code := btrim(coalesce(l ->> 'code', ''));
    v_type := btrim(coalesce(l ->> 'type', ''));
    v_libelle := btrim(coalesce(l ->> 'libelle', ''));
    v_motif := CASE
      WHEN v_code !~ '^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$' THEN 'code invalide (lettres, chiffres, point, tiret, 40 au plus)'
      WHEN v_type NOT IN ('point_chargement', 'depot_reception', 'pont_bascule', 'station_carburant', 'atelier', 'zone_securite',
                          'zone_attente', 'depot_engins', 'zone_interdite', 'zone_temporaire', 'perimetre_site', 'poste_controle',
                          'route', 'troncon') THEN 'type inconnu'
      WHEN char_length(v_libelle) NOT BETWEEN 1 AND 200 THEN 'libelle vide ou trop long'
      WHEN lower(v_code) = ANY (v_vus) THEN 'code en double dans la liste'
      -- Refus neutre : ne dit pas sur quel site le code existe deja.
      WHEN EXISTS (SELECT 1 FROM public.infrastructures_site z WHERE lower(z.code) = lower(v_code))
        OR EXISTS (SELECT 1 FROM public.zones_a_valider a WHERE lower(a.code) = lower(v_code) AND a.statut = 'a_valider') THEN 'code indisponible'
    END;
    IF v_motif IS NOT NULL THEN
      v_ignorees := v_ignorees || jsonb_build_array(jsonb_build_object('rang', i, 'code', v_code, 'motif', v_motif));
      CONTINUE;
    END IF;
    v_vus := v_vus || lower(v_code);
    BEGIN
      INSERT INTO public.zones_a_valider (lot, rang, site_id, code, type, libelle, source, importe_par)
      VALUES (v_lot, i, p_site, v_code, v_type, v_libelle, v_source, auth.uid());
      v_nb := v_nb + 1;
    EXCEPTION WHEN unique_violation THEN
      -- Import concurrent du meme code : ligne ecartee, le reste continue.
      v_ignorees := v_ignorees || jsonb_build_array(jsonb_build_object('rang', i, 'code', v_code, 'motif', 'code indisponible'));
    END;
  END LOOP;
  PERFORM public.journaliser_cartographie('import_zones', v_lot, p_site, 'import', NULL,
    jsonb_build_object('importees', v_nb, 'ignorees', v_ignorees, 'source', v_source), NULL);
  RETURN jsonb_build_object('lot', v_lot, 'importees', v_nb, 'ignorees', v_ignorees);
END;
$$;

-- Creation de la zone depuis une ligne importee : la forme est obligatoire
-- (dessinee ou saisie), l'ecriture passe par enregistrer_zone_site (droits,
-- perimetre, historique D-158).
CREATE OR REPLACE FUNCTION public.creer_zone_depuis_import(p_id uuid, p_geometrie jsonb, p_details jsonb DEFAULT '{}'::jsonb,
  p_libelle text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  a public.zones_a_valider;
  n public.zones_a_valider;
  v_zone uuid;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Connexion requise' USING ERRCODE = '42501'; END IF;
  SELECT * INTO a FROM public.zones_a_valider WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(a.site_id) THEN
    RAISE EXCEPTION 'Ligne importee introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF a.statut <> 'a_valider' THEN RAISE EXCEPTION 'Ligne importee deja traitee (%)', a.statut USING ERRCODE = '22023'; END IF;
  IF p_geometrie IS NULL OR jsonb_typeof(p_geometrie) <> 'object' THEN
    RAISE EXCEPTION 'Forme obligatoire : dessiner la zone ou la piste avant de la creer' USING ERRCODE = '22023';
  END IF;
  v_zone := public.enregistrer_zone_site(NULL, a.site_id, a.type, a.code, coalesce(nullif(btrim(coalesce(p_libelle, '')), ''), a.libelle),
    p_geometrie, coalesce(p_details, '{}'::jsonb), 'Creee depuis la liste importee : ' || a.source);
  UPDATE public.zones_a_valider SET statut = 'creee', traite_par = auth.uid(), traite_le = now(), zone_id = v_zone
   WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_cartographie('zone_importee', p_id, a.site_id, 'creation_zone', to_jsonb(a), to_jsonb(n), NULL);
  RETURN v_zone;
END;
$$;

CREATE OR REPLACE FUNCTION public.rejeter_zone_importee(p_id uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  a public.zones_a_valider;
  n public.zones_a_valider;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
BEGIN
  PERFORM public.geo_exiger_ecriture_libre();
  SELECT * INTO a FROM public.zones_a_valider WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(a.site_id) THEN
    RAISE EXCEPTION 'Ligne importee introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF a.statut <> 'a_valider' THEN RAISE EXCEPTION 'Ligne importee deja traitee (%)', a.statut USING ERRCODE = '22023'; END IF;
  IF v_motif IS NULL OR char_length(v_motif) < 3 THEN
    RAISE EXCEPTION 'Motif de rejet obligatoire (3 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  UPDATE public.zones_a_valider SET statut = 'rejetee', traite_par = auth.uid(), traite_le = now(), motif_rejet = v_motif
   WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_cartographie('zone_importee', p_id, a.site_id, 'rejet', to_jsonb(a), to_jsonb(n), v_motif);
END;
$$;

DO $$
DECLARE s text;
BEGIN
  FOREACH s IN ARRAY ARRAY[
    'public.proposer_distance_piste(uuid, uuid, uuid, text)',
    'public.valider_proposition_distance(uuid, text)',
    'public.rejeter_proposition_distance(uuid, text)',
    'public.importer_zones_a_valider(uuid, jsonb, text)',
    'public.creer_zone_depuis_import(uuid, jsonb, jsonb, text)',
    'public.rejeter_zone_importee(uuid, text)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon', s);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role', s);
  END LOOP;
END $$;
