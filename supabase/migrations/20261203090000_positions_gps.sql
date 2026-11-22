/*
  Positions GPS et service de geolocalisation (lot 5 du cahier directeur,
  D-156).

  1. PostGIS : active dans le schema `extensions` s'il est disponible (3.3.7
     dans les images 17.6.1.x). Repli documente : sans PostGIS, la colonne
     `geom` n'est pas creee ; latitude et longitude restent la source et les
     distances sont calculees par `gps_distance_m` (haversine, sans PostGIS).
  2. Source unique des positions brutes : `positions_gps` (appareil, camion
     resolu par l'association a l'heure de capture, chauffeur et service,
     point 4326, precision, vitesse, cap, altitude, heure de CAPTURE, heure de
     RECEPTION, source, client_id unique par appareil, qualite calculee).
     Jamais d'interpolation. Les tables concurrentes (`iot_gps_readings`,
     `vehicle_tracking`, `trip_waypoints`, `trip_route_tracking`) sont
     marquees « non reprises », sans suppression ; `iot_gps_readings` est
     reprise avec la qualite `non_qualifiee` (son horodatage etait l'heure de
     reception) ; `vehicle_tracking` n'est pas reprise (copie de la
     precedente ou heritage Bolt : comptee et signalee).
  3. Reception : `appareil_envoyer_positions(p_positions)` (jeton d'appareil
     dans l'en-tete `X-SIGTB-Jeton`, lot de 500 au plus, accuse par
     position) ; `ingest_gps_data` (boitier, service) reprend l'heure de
     capture fournie, now() n'est que l'heure de reception.
  4. Politique D-151 : position acceptee seulement si l'appareil est associe
     a un camion a l'heure de capture et qu'un service est ouvert (tablette :
     son service ; boitier : un service sur le camion ou le camion dans un
     poste ouvert). Service ouvert par `appareil_ouvrir_service(chauffeur,
     code)` : code personnel a 6 chiffres hache (bcrypt), essais limites et
     journalises, chauffeur affecte au camion dans un poste ouvert, note
     d'information signee. Conservation : `gps_purger_positions` (12 mois par
     defaut), journalisee, agregats conserves.
  5. Lecture : `v_dernieres_positions` (age, fraicheur, qualite, etat GPS,
     appareil, chauffeur, service, rotation en cours) reservee a
     l'exploitation, la direction et l'administrateur (D-151) et au
     perimetre du camion.

  Additive et idempotente (rejouable deux fois). Seule `ingest_gps_data`
  change de signature (ancienne version retiree, voir section 6).
*/

-- 1. PostGIS (repli si absent) ---------------------------------------------------
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'postgis') THEN
    NULL;
  ELSIF EXISTS (SELECT 1 FROM pg_available_extensions WHERE name = 'postgis') THEN
    CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions;
  ELSE
    RAISE NOTICE 'PostGIS indisponible : repli sans colonne geom (D-156), distances par gps_distance_m';
  END IF;
END $$;

-- 2. Reglages ---------------------------------------------------------------------
-- Reprise de valider_reglage depuis 20261121230000_pneus_cycle_de_vie.sql,
-- avec les reglages GPS (entiers >= 1), l'URL des tuiles et les couleurs.
CREATE OR REPLACE FUNCTION public.valider_reglage()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v text := NEW.value ->> 'value'; c record;
BEGIN
  IF NEW.key IN ('mfa_exige', 'carburant_validation_separee', 'kilometrage_validation_separee',
                 'achats_validation_separee', 'paiements_validation_separee', 'controle_depart_exige',
                 'planification_cloture_separee', 'clauses_renonciation_separee',
                 'alerte_intervention_retard_active', 'alerte_controle_non_conforme_active', 'alerte_document_expire_active',
                 'alerte_action_corrective_retard_active', 'alerte_epi_echu_active', 'alerte_inspection_retard_active',
                 'pneu_blocage_montage_actif', 'pneu_blocage_remise_service_actif', 'pneu_configuration_exigee')
     OR NEW.key ~ '^alerte_pneu_[a-z_]+_active$' THEN
    IF v IS NULL OR v NOT IN ('true', 'false') THEN
      RAISE EXCEPTION 'Reglage % : valeur true ou false attendue', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key IN ('alerte_immobilisation_longue_h', 'alerte_ecart_carburant_l', 'alerte_voyage_sans_ticket_h') THEN
    IF v IS NULL OR v !~ '^\d+(\.\d+)?$' OR v::numeric <= 0 THEN
      RAISE EXCEPTION 'Reglage % : nombre strictement positif attendu', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key IN ('tolerance_poids_cbg_t', 'pneu_profondeur_min_mm', 'pneu_inspection_max_jours', 'pneu_reforme_precoce_km') THEN
    IF v IS NULL OR v !~ '^\d+(\.\d+)?$' THEN
      RAISE EXCEPTION 'Reglage % : nombre positif attendu', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key IN ('fournisseurs_alerte_documents_jours', 'consultation_offres_minimum', 'contrats_alerte_echeance_jours') THEN
    IF v IS NULL OR v !~ '^\d+$' OR (NEW.key = 'consultation_offres_minimum' AND v::integer < 1) THEN
      RAISE EXCEPTION 'Reglage % : nombre entier attendu (au moins 1 offre)', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key ~ '^gps_[a-z_]+$' OR NEW.key IN ('chauffeur_code_essais_max', 'chauffeur_code_blocage_minutes') THEN
    -- Lus par gps_parametre (D-156) : entier de 1 a 999999, sinon le defaut s'appliquerait en silence.
    IF v IS NULL OR v !~ '^[0-9]{1,6}$' OR v::integer < 1 THEN
      RAISE EXCEPTION 'Reglage % : nombre entier de 1 a 999999 attendu', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key = 'carte_tuiles_url' THEN
    IF v IS NULL OR v !~ '^https://[^ ]+\{z\}[^ ]*\{x\}[^ ]*\{y\}' THEN
      RAISE EXCEPTION 'Reglage % : adresse https avec {z}, {x} et {y} attendue', NEW.key USING ERRCODE = '22023';
    END IF;
  ELSIF NEW.key = 'carte_couleurs' THEN
    IF jsonb_typeof(NEW.value -> 'value') IS DISTINCT FROM 'object' THEN
      RAISE EXCEPTION 'Reglage % : objet {etat: "#rrggbb"} attendu', NEW.key USING ERRCODE = '22023';
    END IF;
    FOR c IN SELECT key, value FROM jsonb_each_text(NEW.value -> 'value') LOOP
      IF c.key NOT IN ('mouvement', 'arret', 'ancienne', 'non_qualifiee', 'anomalie', 'selection') OR c.value !~ '^#[0-9a-fA-F]{6}$' THEN
        RAISE EXCEPTION 'Reglage % : couleur % invalide', NEW.key, c.key USING ERRCODE = '22023';
      END IF;
    END LOOP;
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

-- Parametre GPS (entier) lisible par les comptes : cles gps_* et
-- chauffeur_code_* seulement, aucune autre valeur de settings n'est exposee.
CREATE OR REPLACE FUNCTION public.gps_parametre(p_cle text, p_defaut integer)
RETURNS integer
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT CASE WHEN p_cle ~ '^(gps|chauffeur_code)_[a-z_]+$' THEN public.appareil_parametre(p_cle, p_defaut) ELSE p_defaut END;
$$;
REVOKE EXECUTE ON FUNCTION public.gps_parametre(text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.gps_parametre(text, integer) TO authenticated, service_role;

-- Distance orthodromique (haversine, rayon moyen 6 371 008,8 m) : sans PostGIS.
CREATE OR REPLACE FUNCTION public.gps_distance_m(p_lat1 double precision, p_lon1 double precision,
  p_lat2 double precision, p_lon2 double precision)
RETURNS double precision
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
SET search_path = ''
AS $$
  SELECT 2 * 6371008.8 * asin(least(1, sqrt(
    power(sin(radians(p_lat2 - p_lat1) / 2), 2)
    + cos(radians(p_lat1)) * cos(radians(p_lat2)) * power(sin(radians(p_lon2 - p_lon1) / 2), 2))));
$$;
GRANT EXECUTE ON FUNCTION public.gps_distance_m(double precision, double precision, double precision, double precision)
  TO authenticated, service_role;

-- 3. Tables -----------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.services_appareil (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  appareil_id uuid NOT NULL REFERENCES public.iot_devices(id),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id),
  driver_id uuid NOT NULL REFERENCES public.drivers(id),
  poste_id uuid REFERENCES public.postes(id),
  ouvert_le timestamptz NOT NULL DEFAULT now(),
  fin_prevue_le timestamptz,
  ferme_le timestamptz,
  motif_fermeture text,
  CHECK (ferme_le IS NULL OR ferme_le >= ouvert_le)
);
COMMENT ON TABLE public.services_appareil IS 'D-151, D-156 : service de collecte d''une tablette (chauffeur, camion, poste) ; ouvert par appareil_ouvrir_service, ferme par appareil_fermer_service ou a la fin du poste.';
CREATE UNIQUE INDEX IF NOT EXISTS services_appareil_un_ouvert_par_appareil ON public.services_appareil (appareil_id) WHERE ferme_le IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS services_appareil_un_ouvert_par_chauffeur ON public.services_appareil (driver_id) WHERE ferme_le IS NULL;
CREATE INDEX IF NOT EXISTS services_appareil_vehicule_idx ON public.services_appareil (vehicle_id, ouvert_le DESC);

CREATE TABLE IF NOT EXISTS public.positions_gps (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  appareil_id uuid REFERENCES public.iot_devices(id),
  vehicle_id uuid REFERENCES public.vehicles(id),
  driver_id uuid REFERENCES public.drivers(id),
  service_id uuid REFERENCES public.services_appareil(id),
  client_id uuid NOT NULL,
  sequence bigint,
  lot_client_id uuid,
  latitude double precision NOT NULL CHECK (latitude BETWEEN -90 AND 90),
  longitude double precision NOT NULL CHECK (longitude BETWEEN -180 AND 180),
  precision_m numeric(9,2) CHECK (precision_m IS NULL OR precision_m >= 0),
  vitesse_kmh numeric(7,2) CHECK (vitesse_kmh IS NULL OR vitesse_kmh >= 0),
  cap_deg numeric(5,2) CHECK (cap_deg IS NULL OR (cap_deg >= 0 AND cap_deg < 360)),
  altitude_m numeric(8,2),
  capture_le timestamptz,
  recu_le timestamptz NOT NULL DEFAULT now(),
  source text NOT NULL CHECK (source IN ('tablette', 'boitier', 'traceur', 'reprise')),
  qualite text NOT NULL CHECK (qualite IN ('bonne', 'imprecise', 'ancienne', 'aberrante', 'non_qualifiee')),
  motifs_qualite text[] NOT NULL DEFAULT '{}',
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  CHECK (source = 'reprise' OR appareil_id IS NOT NULL),
  CHECK (capture_le IS NOT NULL OR qualite = 'non_qualifiee'),
  CONSTRAINT positions_gps_client_unique UNIQUE NULLS NOT DISTINCT (appareil_id, client_id)
);
COMMENT ON TABLE public.positions_gps IS 'Source unique des positions GPS brutes (D-156) : heure de capture et de reception distinctes, qualite calculee a la reception, jamais d''interpolation ; ecriture par les fonctions de reception seulement.';
COMMENT ON COLUMN public.positions_gps.capture_le IS 'Heure de capture fournie par l''appareil ; NULL = inconnue (boitier sans horodatage, reprise) et qualite non_qualifiee, jamais remplacee par l''heure de reception.';
COMMENT ON COLUMN public.positions_gps.recu_le IS 'Heure de reception par le serveur (now()).';
COMMENT ON COLUMN public.positions_gps.qualite IS 'bonne ; imprecise (precision absente ou au-dela de gps_precision_imprecise_m) ; ancienne (transmise plus de gps_retard_ancienne_minutes apres la capture) ; aberrante (capture future, precision au-dela de gps_precision_aberrante_m, saut de vitesse impossible, position simulee) ; non_qualifiee (heure de capture inconnue).';
CREATE INDEX IF NOT EXISTS positions_gps_vehicule_capture_idx ON public.positions_gps (vehicle_id, capture_le DESC NULLS LAST);
CREATE INDEX IF NOT EXISTS positions_gps_appareil_capture_idx ON public.positions_gps (appareil_id, capture_le DESC NULLS LAST);
CREATE INDEX IF NOT EXISTS positions_gps_recu_idx ON public.positions_gps (recu_le);

-- Geometrie (PostGIS present) : colonne generee, index GiST.
DO $$
DECLARE v_schema text;
BEGIN
  SELECT n.nspname INTO v_schema FROM pg_extension e JOIN pg_namespace n ON n.oid = e.extnamespace WHERE e.extname = 'postgis';
  IF v_schema IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM pg_attribute WHERE attrelid = 'public.positions_gps'::regclass AND attname = 'geom' AND NOT attisdropped) THEN
    EXECUTE format('ALTER TABLE public.positions_gps ADD COLUMN geom %1$I.geometry(Point, 4326)
                      GENERATED ALWAYS AS (%1$I.st_setsrid(%1$I.st_makepoint(longitude, latitude), 4326)) STORED', v_schema);
    EXECUTE format('CREATE INDEX IF NOT EXISTS positions_gps_geom_idx ON public.positions_gps USING gist (geom)');
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS public.chauffeurs_codes (
  driver_id uuid PRIMARY KEY REFERENCES public.drivers(id),
  code_hash text,
  code_defini boolean GENERATED ALWAYS AS (code_hash IS NOT NULL) STORED,
  defini_le timestamptz NOT NULL DEFAULT now(),
  defini_par uuid,
  essais_echoues integer NOT NULL DEFAULT 0 CHECK (essais_echoues >= 0),
  bloque_jusqu_a timestamptz,
  dernier_succes_le timestamptz
);
COMMENT ON TABLE public.chauffeurs_codes IS 'D-156 : code personnel du chauffeur (6 chiffres) pour ouvrir un service sur une tablette ; seul son hachage bcrypt est conserve, jamais affiche ; NULL apres reinitialisation (a redefinir).';

CREATE TABLE IF NOT EXISTS public.services_gps_journal (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  driver_id uuid REFERENCES public.drivers(id),
  appareil_id uuid REFERENCES public.iot_devices(id),
  service_id uuid REFERENCES public.services_appareil(id),
  evenement text NOT NULL CHECK (evenement IN ('code_defini', 'code_reinitialise', 'essai_echoue', 'blocage',
    'service_ouvert', 'service_refuse', 'service_ferme')),
  motif text,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  auteur uuid,
  le timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.services_gps_journal IS 'Journal append-only (D-156) : codes chauffeur, essais, blocages, ouverture et fermeture des services de geolocalisation.';
CREATE INDEX IF NOT EXISTS services_gps_journal_chauffeur_idx ON public.services_gps_journal (driver_id, le DESC);
DROP TRIGGER IF EXISTS services_gps_journal_immuable ON public.services_gps_journal;
CREATE TRIGGER services_gps_journal_immuable BEFORE UPDATE OR DELETE ON public.services_gps_journal
  FOR EACH ROW EXECUTE FUNCTION public.appareils_trace_immuable();

CREATE TABLE IF NOT EXISTS public.positions_gps_agregats (
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id),
  jour date NOT NULL,
  positions integer NOT NULL,
  positions_qualifiees integer NOT NULL,
  distance_m numeric(12,1) NOT NULL,
  premiere_capture timestamptz,
  derniere_capture timestamptz,
  calcule_le timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (vehicle_id, jour)
);
COMMENT ON TABLE public.positions_gps_agregats IS 'D-151, D-156 : agregats journaliers par camion conserves apres la purge des positions brutes ; distance = somme des segments entre positions bonnes ou imprecises consecutives (aucune interpolation).';

CREATE TABLE IF NOT EXISTS public.positions_gps_purges (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  le timestamptz NOT NULL DEFAULT now(),
  avant timestamptz NOT NULL,
  positions_supprimees bigint NOT NULL,
  jours_agreges bigint NOT NULL,
  auteur text NOT NULL DEFAULT current_user
);
COMMENT ON TABLE public.positions_gps_purges IS 'Journal append-only des purges de positions GPS (conservation D-151).';
DROP TRIGGER IF EXISTS positions_gps_purges_immuable ON public.positions_gps_purges;
CREATE TRIGGER positions_gps_purges_immuable BEFORE UPDATE OR DELETE ON public.positions_gps_purges
  FOR EACH ROW EXECUTE FUNCTION public.appareils_trace_immuable();

-- 4. Droits de lecture ------------------------------------------------------------
-- D-151 : positions visibles par l'exploitation (operations_manager), la
-- direction (director) et l'administrateur, avec le droit de module
-- gps_tracking (un retrait par droit utilisateur prevaut).
CREATE OR REPLACE FUNCTION public.positions_lisibles()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.is_admin()
      OR (public.has_module_view('gps_tracking')
          AND EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = auth.uid() AND p.status = 'active'
                        AND p.role::text IN ('director', 'operations_manager')));
$$;
REVOKE EXECUTE ON FUNCTION public.positions_lisibles() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.positions_lisibles() TO authenticated, service_role;

ALTER TABLE public.positions_gps ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.services_appareil ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chauffeurs_codes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.services_gps_journal ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.positions_gps_agregats ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.positions_gps_purges ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.positions_gps, public.services_appareil, public.chauffeurs_codes, public.services_gps_journal,
              public.positions_gps_agregats, public.positions_gps_purges FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.positions_gps, public.services_appareil, public.chauffeurs_codes, public.services_gps_journal,
             public.positions_gps_agregats, public.positions_gps_purges TO service_role;
GRANT SELECT ON public.positions_gps, public.services_appareil, public.services_gps_journal,
                public.positions_gps_agregats, public.positions_gps_purges TO authenticated;
GRANT SELECT (driver_id, code_defini, defini_le, defini_par, essais_echoues, bloque_jusqu_a, dernier_succes_le) ON public.chauffeurs_codes TO authenticated;

DROP POLICY IF EXISTS lecture ON public.positions_gps;
CREATE POLICY lecture ON public.positions_gps FOR SELECT TO authenticated
  USING (public.positions_lisibles() AND public.vehicule_permis(vehicle_id));
DROP POLICY IF EXISTS lecture ON public.positions_gps_agregats;
CREATE POLICY lecture ON public.positions_gps_agregats FOR SELECT TO authenticated
  USING (public.positions_lisibles() AND public.vehicule_permis(vehicle_id));
DROP POLICY IF EXISTS lecture ON public.services_appareil;
CREATE POLICY lecture ON public.services_appareil FOR SELECT TO authenticated
  USING ((public.positions_lisibles() OR public.appareils_lisibles()) AND public.vehicule_permis(vehicle_id));
DROP POLICY IF EXISTS lecture ON public.chauffeurs_codes;
CREATE POLICY lecture ON public.chauffeurs_codes FOR SELECT TO authenticated
  USING ((public.is_admin() OR public.has_module_view('drivers'))
         AND EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id));
DROP POLICY IF EXISTS lecture ON public.services_gps_journal;
CREATE POLICY lecture ON public.services_gps_journal FOR SELECT TO authenticated
  USING ((public.appareils_peut_gerer() OR public.has_module_write('drivers'))
         AND EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id));
DROP POLICY IF EXISTS lecture ON public.positions_gps_purges;
CREATE POLICY lecture ON public.positions_gps_purges FOR SELECT TO authenticated USING (public.is_admin());

-- 5. Qualification et resolution ---------------------------------------------------
CREATE OR REPLACE FUNCTION public.gps_qualifier(p_appareil uuid, p_capture timestamptz, p_lat double precision,
  p_lon double precision, p_precision numeric, p_recu timestamptz, p_simulee boolean DEFAULT false,
  OUT qualite text, OUT motifs text[])
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE prec record; v_dt double precision; v_kmh double precision;
BEGIN
  motifs := '{}';
  IF p_capture IS NULL THEN
    qualite := 'non_qualifiee'; motifs := ARRAY['heure_capture_inconnue']; RETURN;
  END IF;
  IF p_simulee THEN motifs := array_append(motifs, 'position_simulee'); END IF;
  IF p_capture > p_recu + make_interval(secs => public.gps_parametre('gps_tolerance_futur_secondes', 120)) THEN
    motifs := array_append(motifs, 'capture_future');
  END IF;
  IF p_precision IS NOT NULL AND p_precision > public.gps_parametre('gps_precision_aberrante_m', 500) THEN
    motifs := array_append(motifs, 'precision_aberrante');
  END IF;
  -- Saut impossible : vitesse moyenne depuis la capture precedente qualifiee du meme appareil.
  SELECT p.latitude, p.longitude, p.capture_le INTO prec
    FROM public.positions_gps p
   WHERE p.appareil_id = p_appareil AND p.capture_le IS NOT NULL AND p.capture_le <= p_capture
     AND p.qualite NOT IN ('aberrante', 'non_qualifiee')
   ORDER BY p.capture_le DESC, p.id DESC LIMIT 1;
  IF FOUND THEN
    v_dt := extract(epoch FROM p_capture - prec.capture_le);
    IF v_dt > 0 THEN
      v_kmh := public.gps_distance_m(prec.latitude, prec.longitude, p_lat, p_lon) / v_dt * 3.6;
      IF v_kmh > public.gps_parametre('gps_vitesse_max_kmh', 150) THEN motifs := array_append(motifs, 'saut_vitesse_impossible'); END IF;
    ELSIF public.gps_distance_m(prec.latitude, prec.longitude, p_lat, p_lon) > 50 THEN
      motifs := array_append(motifs, 'saut_vitesse_impossible');
    END IF;
  END IF;
  IF cardinality(motifs) > 0 THEN qualite := 'aberrante'; RETURN; END IF;
  IF p_precision IS NULL THEN
    motifs := ARRAY['sans_precision'];
  ELSIF p_precision > public.gps_parametre('gps_precision_imprecise_m', 50) THEN
    motifs := ARRAY['imprecise'];
  END IF;
  IF p_recu - p_capture > make_interval(mins => public.gps_parametre('gps_retard_ancienne_minutes', 60)) THEN
    motifs := array_append(motifs, 'transmise_en_differe');
  END IF;
  qualite := CASE WHEN motifs && ARRAY['sans_precision', 'imprecise'] THEN 'imprecise'
                  WHEN 'transmise_en_differe' = ANY (motifs) THEN 'ancienne'
                  ELSE 'bonne' END;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.gps_qualifier(uuid, timestamptz, double precision, double precision, numeric, timestamptz, boolean)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gps_qualifier(uuid, timestamptz, double precision, double precision, numeric, timestamptz, boolean)
  TO service_role;

-- Camion de l'appareil a un instant (association historisee D-152).
CREATE OR REPLACE FUNCTION public.gps_camion_a(p_appareil uuid, p_instant timestamptz)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT a.vehicle_id FROM public.appareils_associations a
   WHERE a.appareil_id = p_appareil AND a.debut <= p_instant AND (a.fin IS NULL OR p_instant < a.fin)
   ORDER BY a.debut DESC LIMIT 1;
$$;

-- Service ouvert a un instant : non ferme a cet instant, avant la fin prevue
-- du poste plus la tolerance, poste non cloture a cet instant.
CREATE OR REPLACE FUNCTION public.gps_service_valide_a(s public.services_appareil, p_instant timestamptz)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT s.id IS NOT NULL AND s.ouvert_le <= p_instant
     AND p_instant < coalesce(s.ferme_le, 'infinity'::timestamptz)
     AND (s.fin_prevue_le IS NULL
          OR p_instant < s.fin_prevue_le + make_interval(mins => public.gps_parametre('gps_service_tolerance_minutes', 30)))
     AND NOT EXISTS (SELECT 1 FROM public.postes p WHERE p.id = s.poste_id AND p.cloture_le IS NOT NULL AND p.cloture_le <= p_instant);
$$;

CREATE OR REPLACE FUNCTION public.gps_service_appareil_a(p_appareil uuid, p_instant timestamptz)
RETURNS public.services_appareil
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT s.* FROM public.services_appareil s
   WHERE s.appareil_id = p_appareil AND s.ouvert_le <= p_instant AND public.gps_service_valide_a(s, p_instant)
   ORDER BY s.ouvert_le DESC LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.gps_service_camion_a(p_vehicle uuid, p_instant timestamptz)
RETURNS public.services_appareil
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT s.* FROM public.services_appareil s
   WHERE s.vehicle_id = p_vehicle AND s.ouvert_le <= p_instant AND public.gps_service_valide_a(s, p_instant)
   ORDER BY s.ouvert_le DESC LIMIT 1;
$$;

-- Camion dans un poste ouvert a cet instant (equipe du poste, D-151 : shift ouvert).
CREATE OR REPLACE FUNCTION public.gps_camion_en_poste_a(p_vehicle uuid, p_instant timestamptz)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (SELECT 1 FROM public.postes p JOIN public.postes_equipe e ON e.poste_id = p.id
                  WHERE e.vehicle_id = p_vehicle AND p.ouvert_le <= p_instant
                    AND p_instant < coalesce(p.cloture_le, 'infinity'::timestamptz));
$$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['public.gps_camion_a(uuid, timestamptz)',
    'public.gps_service_valide_a(public.services_appareil, timestamptz)',
    'public.gps_service_appareil_a(uuid, timestamptz)', 'public.gps_service_camion_a(uuid, timestamptz)',
    'public.gps_camion_en_poste_a(uuid, timestamptz)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon, authenticated', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', f);
  END LOOP;
END $$;

-- 6. Reception ---------------------------------------------------------------------
-- Coeur commun (service seulement) : un lot de positions d'un appareil
-- authentifie. Accuse par position : acceptee, deja_recue ou refusee (motif).
-- Une position refusee n'est pas conservee (D-151 : rien hors service).
CREATE OR REPLACE FUNCTION public.gps_recevoir(p_appareil uuid, p_positions jsonb, p_lot uuid DEFAULT NULL,
  p_envoye_le timestamptz DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices;
  v_recu timestamptz := now();
  v_source text;
  e record;
  v_client uuid; v_seq bigint; v_lat double precision; v_lon double precision; v_capture timestamptz;
  v_prec numeric; v_vit numeric; v_cap numeric; v_alt numeric; v_instant timestamptz; v_simulee boolean;
  v_camion uuid; s public.services_appareil; q record; v_id bigint; v_existant record;
  v_motif text; v_accuses jsonb := '[]'::jsonb; v_rejetees jsonb := '[]'::jsonb;
  n_ok integer := 0; n_deja integer := 0; n_ko integer := 0; v_der_seq bigint;
BEGIN
  SELECT * INTO d FROM public.iot_devices WHERE id = p_appareil;
  IF d.id IS NULL OR d.statut <> 'actif' THEN
    RAISE EXCEPTION 'appareil_inactif : appareil absent ou non actif' USING ERRCODE = 'P0001';
  END IF;
  v_source := CASE d.type_appareil WHEN 'tablette' THEN 'tablette' WHEN 'boitier_gps' THEN 'boitier' WHEN 'traceur' THEN 'traceur' END;
  IF v_source IS NULL THEN
    RAISE EXCEPTION 'appareil_inactif : un capteur n''envoie pas de positions' USING ERRCODE = 'P0001';
  END IF;
  IF p_positions IS NULL OR jsonb_typeof(p_positions) <> 'array' OR jsonb_array_length(p_positions) = 0 THEN
    RAISE EXCEPTION 'corps_invalide : tableau de positions attendu' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_positions) > public.gps_parametre('gps_lot_max', 500) THEN
    RAISE EXCEPTION 'lot_trop_grand : % positions au plus par lot', public.gps_parametre('gps_lot_max', 500) USING ERRCODE = '54000';
  END IF;

  FOR e IN SELECT x.val, x.ord FROM jsonb_array_elements(p_positions) WITH ORDINALITY AS x(val, ord) LOOP
    v_motif := NULL; v_client := NULL; v_seq := NULL; q := NULL;
    BEGIN
      IF jsonb_typeof(e.val) <> 'object' THEN v_motif := 'corps_invalide'; END IF;
      IF v_motif IS NULL THEN
        v_client := nullif(e.val ->> 'client_id', '')::uuid;
        v_seq := nullif(e.val ->> 'sequence', '')::bigint;
        v_lat := (e.val ->> 'latitude')::double precision;
        v_lon := (e.val ->> 'longitude')::double precision;
        v_capture := nullif(e.val ->> 'capture_le', '')::timestamptz;
        v_prec := nullif(e.val ->> 'precision_m', '')::numeric;
        v_vit := nullif(e.val ->> 'vitesse_kmh', '')::numeric;
        v_cap := nullif(e.val ->> 'cap_deg', '')::numeric;
        v_alt := nullif(e.val ->> 'altitude_m', '')::numeric;
        v_simulee := coalesce(jsonb_typeof(e.val -> 'qualite_terminal') IN ('array', 'object') AND (e.val -> 'qualite_terminal') ? 'simulee', false)
                     OR coalesce((e.val ->> 'simulee')::boolean, false);
      END IF;
    EXCEPTION WHEN others THEN
      v_motif := 'champ_invalide';
    END;
    -- Sans client_id, l'idempotence reste (appareil, sequence) (spec Android 7, ecart 2).
    IF v_motif IS NULL AND v_client IS NULL AND v_seq IS NOT NULL THEN
      v_client := md5(p_appareil::text || ':sequence:' || v_seq::text)::uuid;
    END IF;
    IF v_motif IS NULL AND v_client IS NULL THEN v_motif := 'client_id_absent'; END IF;
    IF v_motif IS NULL AND (v_lat IS NULL OR v_lon IS NULL OR v_lat NOT BETWEEN -90 AND 90 OR v_lon NOT BETWEEN -180 AND 180
                            OR v_lat = 'NaN' OR v_lon = 'NaN') THEN
      v_motif := 'coordonnees_invalides';
    END IF;
    IF v_motif IS NULL AND v_capture IS NULL AND v_source = 'tablette' THEN v_motif := 'capture_absente'; END IF;
    IF v_motif IS NULL AND ((v_prec IS NOT NULL AND v_prec < 0) OR (v_vit IS NOT NULL AND v_vit < 0)
                            OR (v_cap IS NOT NULL AND (v_cap < 0 OR v_cap > 360))) THEN
      v_motif := 'champ_invalide';
    END IF;
    IF v_cap = 360 THEN v_cap := 0; END IF;

    -- Deja recue : accuse identique, rien n'est reecrit.
    IF v_motif IS NULL THEN
      SELECT p.id, p.qualite, p.sequence INTO v_existant FROM public.positions_gps p
       WHERE p.appareil_id = p_appareil AND p.client_id = v_client;
      IF FOUND THEN
        n_deja := n_deja + 1;
        v_der_seq := greatest(v_der_seq, v_existant.sequence);
        v_accuses := v_accuses || jsonb_build_object('index', e.ord, 'client_id', v_client, 'sequence', v_seq,
                                                     'statut', 'deja_recue', 'qualite', v_existant.qualite);
        CONTINUE;
      END IF;
    END IF;

    -- D-151 : camion associe et service ouvert a l'heure de capture (boitier
    -- sans heure de capture : a la reception).
    IF v_motif IS NULL THEN
      v_instant := coalesce(v_capture, v_recu);
      v_camion := public.gps_camion_a(p_appareil, least(v_instant, v_recu));
      IF v_camion IS NULL THEN
        v_motif := 'appareil_non_associe';
      ELSIF v_source = 'tablette' THEN
        s := public.gps_service_appareil_a(p_appareil, v_instant);
        IF s.id IS NULL OR s.vehicle_id <> v_camion THEN v_motif := 'hors_service'; END IF;
      ELSE
        s := public.gps_service_camion_a(v_camion, v_instant);
        IF s.id IS NULL AND NOT public.gps_camion_en_poste_a(v_camion, v_instant) THEN v_motif := 'hors_service'; END IF;
      END IF;
    END IF;

    IF v_motif IS NOT NULL THEN
      n_ko := n_ko + 1;
      v_rejetees := v_rejetees || jsonb_strip_nulls(jsonb_build_object('index', e.ord, 'sequence', v_seq, 'client_id', v_client, 'code', v_motif));
      v_accuses := v_accuses || jsonb_build_object('index', e.ord, 'client_id', v_client, 'sequence', v_seq,
                                                   'statut', 'refusee', 'motif', v_motif);
      CONTINUE;
    END IF;

    SELECT * INTO q FROM public.gps_qualifier(p_appareil, v_capture, v_lat, v_lon, v_prec, v_recu, v_simulee);
    INSERT INTO public.positions_gps (appareil_id, vehicle_id, driver_id, service_id, client_id, sequence, lot_client_id,
      latitude, longitude, precision_m, vitesse_kmh, cap_deg, altitude_m, capture_le, recu_le, source, qualite, motifs_qualite, details)
    VALUES (p_appareil, v_camion, s.driver_id, s.id, v_client, v_seq, p_lot, v_lat, v_lon, v_prec, v_vit, v_cap, v_alt,
      v_capture, v_recu, v_source, q.qualite, q.motifs,
      jsonb_strip_nulls(jsonb_build_object('fournisseur', e.val -> 'fournisseur', 'qualite_terminal', e.val -> 'qualite_terminal',
                                           'odometre_km', e.val -> 'odometre_km', 'envoye_le', p_envoye_le)))
    ON CONFLICT ON CONSTRAINT positions_gps_client_unique DO NOTHING
    RETURNING id INTO v_id;
    IF v_id IS NULL THEN
      n_deja := n_deja + 1;
      v_accuses := v_accuses || jsonb_build_object('index', e.ord, 'client_id', v_client, 'sequence', v_seq, 'statut', 'deja_recue');
    ELSE
      n_ok := n_ok + 1;
      v_der_seq := greatest(v_der_seq, v_seq);
      v_accuses := v_accuses || jsonb_build_object('index', e.ord, 'client_id', v_client, 'sequence', v_seq,
                                                   'statut', 'acceptee', 'qualite', q.qualite, 'motifs', to_jsonb(q.motifs));
    END IF;
    v_id := NULL;
  END LOOP;

  UPDATE public.iot_devices SET derniere_communication = v_recu WHERE id = p_appareil;
  RETURN jsonb_build_object('lot_client_id', p_lot, 'recu_le', v_recu, 'acceptees', n_ok, 'deja_recues', n_deja,
                            'refusees', n_ko, 'rejetees', v_rejetees, 'derniere_sequence_acceptee', v_der_seq, 'positions', v_accuses);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.gps_recevoir(uuid, jsonb, uuid, timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gps_recevoir(uuid, jsonb, uuid, timestamptz) TO service_role;

-- Appareil actif de la requete (jeton dans l'en-tete X-SIGTB-Jeton).
CREATE OR REPLACE FUNCTION public.gps_appareil_requete()
RETURNS public.iot_devices
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid := public.sync_appareil_authentifie(); d public.iot_devices;
BEGIN
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'jeton_invalide : en-tete X-SIGTB-Jeton absent, inconnu, expire ou revoque' USING ERRCODE = '28000';
  END IF;
  SELECT * INTO d FROM public.iot_devices WHERE id = v_id;
  IF d.statut <> 'actif' THEN
    RAISE EXCEPTION 'appareil_inactif : appareil non actif' USING ERRCODE = 'P0001';
  END IF;
  RETURN d;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.gps_appareil_requete() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gps_appareil_requete() TO service_role;

-- API appareil (RPC PostgREST) : tableau de positions, ou objet
-- { lot_client_id, positions } du contrat 4.
CREATE OR REPLACE FUNCTION public.appareil_envoyer_positions(p_positions jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d public.iot_devices := public.gps_appareil_requete(); v_lot uuid; v_envoye timestamptz;
BEGIN
  IF jsonb_typeof(p_positions) = 'object' THEN
    BEGIN
      v_lot := nullif(p_positions ->> 'lot_client_id', '')::uuid;
      v_envoye := nullif(p_positions ->> 'envoye_le', '')::timestamptz;
    EXCEPTION WHEN others THEN
      RAISE EXCEPTION 'corps_invalide : lot_client_id (uuid) ou envoye_le (date) invalide' USING ERRCODE = '22023';
    END;
    RETURN public.gps_recevoir(d.id, p_positions -> 'positions', v_lot, v_envoye);
  END IF;
  RETURN public.gps_recevoir(d.id, p_positions, NULL, NULL);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_envoyer_positions(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.appareil_envoyer_positions(jsonb) TO anon, authenticated, service_role;

-- Boitier (iot-ingestion, service) : heure de capture fournie ; sans elle,
-- position non_qualifiee, jamais datee de la reception comme une capture.
-- Remplace ingest_gps_data(text, numeric x5) (D-030) : changement de
-- signature et de type de retour, l'ancienne version est retiree.
DROP FUNCTION IF EXISTS public.ingest_gps_data(text, numeric, numeric, numeric, numeric, numeric);
CREATE OR REPLACE FUNCTION public.ingest_gps_data(
  p_device_id text, p_latitude numeric, p_longitude numeric,
  p_speed numeric DEFAULT NULL, p_heading numeric DEFAULT NULL, p_odometer numeric DEFAULT NULL,
  p_capture_le timestamptz DEFAULT NULL, p_precision numeric DEFAULT NULL, p_client_id uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_appareil uuid; v_accuse jsonb;
BEGIN
  IF p_latitude IS NULL OR p_longitude IS NULL OR abs(p_latitude) > 90 OR abs(p_longitude) > 180 THEN
    RAISE EXCEPTION 'Position invalide' USING ERRCODE = '22023';
  END IF;
  SELECT id INTO v_appareil FROM public.iot_devices WHERE device_id = p_device_id AND statut = 'actif';
  IF v_appareil IS NULL THEN
    RAISE EXCEPTION 'appareil_inactif : boitier inconnu ou non actif' USING ERRCODE = 'P0001';
  END IF;
  v_accuse := public.gps_recevoir(v_appareil, jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
    'client_id', coalesce(p_client_id, gen_random_uuid()), 'latitude', p_latitude, 'longitude', p_longitude,
    'vitesse_kmh', p_speed, 'cap_deg', CASE WHEN p_heading IS NOT NULL THEN mod(mod(p_heading, 360) + 360, 360) END,
    'precision_m', p_precision, 'capture_le', p_capture_le, 'odometre_km', p_odometer))), NULL, NULL);
  RETURN v_accuse;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.ingest_gps_data(text, numeric, numeric, numeric, numeric, numeric, timestamptz, numeric, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.ingest_gps_data(text, numeric, numeric, numeric, numeric, numeric, timestamptz, numeric, uuid)
  TO service_role;

-- 7. Code chauffeur et service (D-151, contrat 3.7, D-157) ----------------------------
CREATE OR REPLACE FUNCTION public.gps_journaliser(p_evenement text, p_driver uuid, p_appareil uuid, p_service uuid,
  p_motif text, p_details jsonb DEFAULT '{}'::jsonb)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  INSERT INTO public.services_gps_journal (evenement, driver_id, appareil_id, service_id, motif, details, auteur)
  VALUES (p_evenement, p_driver, p_appareil, p_service, p_motif, coalesce(p_details, '{}'::jsonb), auth.uid());
$$;
REVOKE EXECUTE ON FUNCTION public.gps_journaliser(text, uuid, uuid, uuid, text, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gps_journaliser(text, uuid, uuid, uuid, text, jsonb) TO service_role;

-- Chauffeur gerable par l'appelant (droit d'ecriture drivers, perimetre).
CREATE OR REPLACE FUNCTION public.gps_chauffeur_a_gerer(p_driver uuid)
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_site uuid;
BEGIN
  IF NOT (public.is_admin() OR public.has_module_write('drivers')) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les chauffeurs requis' USING ERRCODE = '42501';
  END IF;
  SELECT site_id INTO v_site FROM public.drivers WHERE id = p_driver;
  IF NOT FOUND OR NOT public.site_permis(v_site) THEN
    RAISE EXCEPTION 'Chauffeur introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.gps_chauffeur_a_gerer(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gps_chauffeur_a_gerer(uuid) TO service_role;

-- Definition (ou remplacement) du code : 6 chiffres, hache (bcrypt), jamais
-- renvoye ni journalise ; remis au chauffeur par le chef de parc.
CREATE OR REPLACE FUNCTION public.definir_code_chauffeur(p_driver uuid, p_code text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_existait boolean;
BEGIN
  PERFORM public.gps_chauffeur_a_gerer(p_driver);
  IF p_code IS NULL OR p_code !~ '^[0-9]{6}$' THEN
    RAISE EXCEPTION 'Code personnel : 6 chiffres exactement' USING ERRCODE = '22023';
  END IF;
  IF p_code ~ '^(.)\1{5}$' OR position(p_code IN '0123456789') > 0 OR position(p_code IN '9876543210') > 0 THEN
    RAISE EXCEPTION 'Code trop simple (chiffres identiques ou suite)' USING ERRCODE = '22023';
  END IF;
  v_existait := EXISTS (SELECT 1 FROM public.chauffeurs_codes WHERE driver_id = p_driver AND code_hash IS NOT NULL);
  INSERT INTO public.chauffeurs_codes (driver_id, code_hash, defini_le, defini_par, essais_echoues, bloque_jusqu_a)
  VALUES (p_driver, extensions.crypt(p_code, extensions.gen_salt('bf', 8)), now(), auth.uid(), 0, NULL)
  ON CONFLICT (driver_id) DO UPDATE SET code_hash = EXCLUDED.code_hash, defini_le = now(), defini_par = auth.uid(),
    essais_echoues = 0, bloque_jusqu_a = NULL;
  PERFORM public.gps_journaliser('code_defini', p_driver, NULL, NULL, CASE WHEN v_existait THEN 'remplacement' END);
END;
$$;

-- Reinitialisation : le code est retire (a redefinir), compteurs remis a zero.
CREATE OR REPLACE FUNCTION public.reinitialiser_code_chauffeur(p_driver uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_motif text := public.appareil_exiger_motif(p_motif);
BEGIN
  PERFORM public.gps_chauffeur_a_gerer(p_driver);
  UPDATE public.chauffeurs_codes SET code_hash = NULL, essais_echoues = 0, bloque_jusqu_a = NULL, defini_le = now(), defini_par = auth.uid()
   WHERE driver_id = p_driver;
  IF NOT FOUND THEN
    INSERT INTO public.chauffeurs_codes (driver_id, code_hash, defini_par) VALUES (p_driver, NULL, auth.uid());
  END IF;
  PERFORM public.gps_journaliser('code_reinitialise', p_driver, NULL, NULL, v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_code_chauffeur(uuid, text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.reinitialiser_code_chauffeur(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_code_chauffeur(uuid, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.reinitialiser_code_chauffeur(uuid, text) TO authenticated, service_role;

-- Affectation : chauffeur actif dans l'equipe d'un poste ouvert avec ce
-- camion (present non refuse). Le poste le plus recent.
CREATE OR REPLACE FUNCTION public.gps_poste_affectation(p_driver uuid, p_vehicle uuid)
RETURNS TABLE (poste_id uuid, fin_prevue_le timestamptz, poste_libelle text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p.id,
         ((p.date_poste + CASE WHEN ws.end_time <= ws.start_time THEN 1 ELSE 0 END) + ws.end_time) AT TIME ZONE 'Africa/Conakry',
         ws.display_name || ' du ' || to_char(p.date_poste, 'DD/MM')
    FROM public.postes p
    JOIN public.postes_equipe e ON e.poste_id = p.id
    JOIN public.work_shifts ws ON ws.id = p.shift_id
    JOIN public.drivers d ON d.id = e.driver_id AND d.status::text = 'active'
   WHERE p.statut = 'ouvert' AND e.driver_id = p_driver AND e.vehicle_id = p_vehicle AND e.present IS DISTINCT FROM false
   ORDER BY p.ouvert_le DESC LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION public.gps_poste_affectation(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gps_poste_affectation(uuid, uuid) TO service_role;

-- Objet `service` du contrat 3.7 (champs absents = « non » cote tablette).
CREATE OR REPLACE FUNCTION public.gps_objet_service(p_appareil uuid, p_driver uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  s public.services_appareil := public.gps_service_appareil_a(p_appareil, now());
  v_camion uuid := public.gps_camion_a(p_appareil, now());
  v_driver uuid; a record; v_trip uuid;
BEGIN
  v_driver := coalesce(s.driver_id, p_driver);
  SELECT NULL::uuid AS poste_id, NULL::timestamptz AS fin_prevue_le, NULL::text AS poste_libelle INTO a;
  IF v_driver IS NOT NULL AND v_camion IS NOT NULL THEN
    SELECT * INTO a FROM public.gps_poste_affectation(v_driver, v_camion);
  END IF;
  SELECT t.id INTO v_trip FROM public.trips t
   WHERE t.vehicle_id = v_camion AND (v_driver IS NULL OR t.driver_id = v_driver)
     AND t.etat IN ('ASSIGNED', 'AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN')
   ORDER BY t.planned_date DESC NULLS LAST, t.created_at DESC NULLS LAST LIMIT 1;
  RETURN jsonb_build_object(
    'en_service', s.id IS NOT NULL OR a.poste_id IS NOT NULL,
    'session_id', s.id,
    'collecte_autorisee', s.id IS NOT NULL,
    'driver_id', v_driver,
    'chauffeur_nom', (SELECT name FROM public.drivers WHERE id = v_driver),
    'vehicle_id', v_camion,
    'immatriculation', (SELECT registration FROM public.vehicles WHERE id = v_camion),
    'poste_libelle', a.poste_libelle,
    'note_information_signee', CASE WHEN v_driver IS NULL THEN false ELSE public.chauffeur_note_geoloc_valide(v_driver) END,
    'ouvert_le', s.ouvert_le,
    'fin_prevue_le', coalesce(s.fin_prevue_le, a.fin_prevue_le),
    'trip_id', v_trip,
    'serveur_le', now());
END;
$$;
REVOKE EXECUTE ON FUNCTION public.gps_objet_service(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gps_objet_service(uuid, uuid) TO service_role;

-- Liste des chauffeurs affectes au camion de la tablette (contrat 3.7) :
-- identifiant et nom seulement, tries par nom ; sans camion : liste vide.
CREATE OR REPLACE FUNCTION public.appareil_chauffeurs_affectes()
RETURNS TABLE (driver_id uuid, nom text)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d public.iot_devices := public.gps_appareil_requete(); v_camion uuid := public.gps_camion_a(d.id, now());
BEGIN
  RETURN QUERY
  SELECT DISTINCT dr.id, dr.name
    FROM public.postes p
    JOIN public.postes_equipe e ON e.poste_id = p.id
    JOIN public.drivers dr ON dr.id = e.driver_id AND dr.status::text = 'active'
   WHERE v_camion IS NOT NULL AND p.statut = 'ouvert' AND e.vehicle_id = v_camion AND e.present IS DISTINCT FROM false
   ORDER BY dr.name;
END;
$$;

-- Refus journalise : la transaction doit etre validee pour garder l'essai,
-- donc pas d'exception ; PostgREST renvoie le statut HTTP 403 (response.status)
-- et un corps au format de ses erreurs, code 42501 (contrat 3.7).
CREATE OR REPLACE FUNCTION public.gps_refus_journalise(p_message text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM set_config('response.status', '403', true);
  RETURN jsonb_build_object('code', '42501', 'message', p_message, 'details', NULL, 'hint', NULL);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.gps_refus_journalise(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gps_refus_journalise(text) TO service_role;

-- Ouverture du service (contrat 3.7). Ordre : jeton et appareil actif
-- associe (28000, P0001) ; chauffeur affecte (42501) ; limite de 5 echecs en
-- 15 minutes par chauffeur ou par appareil (refus 42501 journalise) ; code
-- compare a son hachage (refus 42501 journalise, message unique) ; note
-- D-151 (sinon service non ouvert, objet renvoye avec la note a false).
CREATE OR REPLACE FUNCTION public.appareil_ouvrir_service(p_driver_id uuid, p_code text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_camion uuid := public.gps_camion_a(d.id, now());
  a record; c public.chauffeurs_codes; v_max integer; v_fenetre interval; v_echecs integer; v_id uuid;
BEGIN
  IF d.type_appareil <> 'tablette' THEN
    RAISE EXCEPTION 'appareil_non_tablette : seule une tablette ouvre un service' USING ERRCODE = 'P0001';
  END IF;
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion associe' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO a FROM public.gps_poste_affectation(p_driver_id, v_camion);
  IF a.poste_id IS NULL THEN
    RAISE EXCEPTION 'chauffeur_non_affecte : chauffeur non affecte a ce camion dans un poste ouvert' USING ERRCODE = '42501';
  END IF;
  IF now() >= a.fin_prevue_le + make_interval(mins => public.gps_parametre('gps_service_tolerance_minutes', 30)) THEN
    RAISE EXCEPTION 'poste_termine : fin prevue du poste depassee' USING ERRCODE = '42501';
  END IF;

  v_max := public.gps_parametre('chauffeur_code_essais_max', 5);
  v_fenetre := make_interval(mins => public.gps_parametre('chauffeur_code_blocage_minutes', 15));
  SELECT count(*) INTO v_echecs FROM public.services_gps_journal j
   WHERE j.evenement = 'essai_echoue' AND j.le > now() - v_fenetre AND (j.driver_id = p_driver_id OR j.appareil_id = d.id);
  IF v_echecs >= v_max THEN
    PERFORM public.gps_journaliser('blocage', p_driver_id, d.id, NULL, 'trop_de_tentatives', jsonb_build_object('echecs', v_echecs));
    UPDATE public.chauffeurs_codes SET bloque_jusqu_a = greatest(coalesce(bloque_jusqu_a, now()), now() + v_fenetre) WHERE driver_id = p_driver_id;
    RETURN public.gps_refus_journalise('trop de tentatives, reessayer plus tard');
  END IF;

  SELECT * INTO c FROM public.chauffeurs_codes WHERE driver_id = p_driver_id FOR UPDATE;
  IF c.code_hash IS NULL OR p_code IS NULL OR p_code !~ '^[0-9]{6}$' OR extensions.crypt(p_code, c.code_hash) <> c.code_hash THEN
    UPDATE public.chauffeurs_codes SET essais_echoues = essais_echoues + 1 WHERE driver_id = p_driver_id;
    PERFORM public.gps_journaliser('essai_echoue', p_driver_id, d.id, NULL, CASE WHEN c.code_hash IS NULL THEN 'code_non_defini' ELSE 'code_incorrect' END);
    RETURN public.gps_refus_journalise('code chauffeur incorrect');
  END IF;
  UPDATE public.chauffeurs_codes SET essais_echoues = 0, bloque_jusqu_a = NULL, dernier_succes_le = now() WHERE driver_id = p_driver_id;

  IF NOT public.chauffeur_note_geoloc_valide(p_driver_id) THEN
    PERFORM public.gps_journaliser('service_refuse', p_driver_id, d.id, NULL, 'note_information_non_signee');
    RETURN jsonb_build_object('service', public.gps_objet_service(d.id, p_driver_id));
  END IF;

  -- Un seul service ouvert par tablette et par chauffeur : les precedents sont fermes et journalises.
  FOR v_id IN SELECT s.id FROM public.services_appareil s WHERE s.ferme_le IS NULL AND (s.appareil_id = d.id OR s.driver_id = p_driver_id) LOOP
    UPDATE public.services_appareil SET ferme_le = greatest(ouvert_le, now()), motif_fermeture = 'remplace par une nouvelle ouverture' WHERE id = v_id;
    PERFORM public.gps_journaliser('service_ferme', p_driver_id, d.id, v_id, 'remplace par une nouvelle ouverture');
  END LOOP;
  INSERT INTO public.services_appareil (appareil_id, vehicle_id, driver_id, poste_id, fin_prevue_le)
  VALUES (d.id, v_camion, p_driver_id, a.poste_id, a.fin_prevue_le)
  RETURNING id INTO v_id;
  PERFORM public.gps_journaliser('service_ouvert', p_driver_id, d.id, v_id, NULL, jsonb_build_object('vehicle_id', v_camion, 'poste_id', a.poste_id));
  UPDATE public.iot_devices SET derniere_communication = now() WHERE id = d.id;
  RETURN jsonb_build_object('service', public.gps_objet_service(d.id, p_driver_id));
END;
$$;

CREATE OR REPLACE FUNCTION public.appareil_fermer_service()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d public.iot_devices := public.gps_appareil_requete(); s record;
BEGIN
  FOR s IN SELECT id, driver_id FROM public.services_appareil WHERE appareil_id = d.id AND ferme_le IS NULL LOOP
    UPDATE public.services_appareil SET ferme_le = greatest(ouvert_le, now()), motif_fermeture = 'fermeture par le chauffeur' WHERE id = s.id;
    PERFORM public.gps_journaliser('service_ferme', s.driver_id, d.id, s.id, 'fermeture par le chauffeur');
  END LOOP;
  RETURN jsonb_build_object('service', public.gps_objet_service(d.id));
END;
$$;

-- Etat du service de la tablette (pour la configuration, contrat 3.4).
CREATE OR REPLACE FUNCTION public.appareil_etat_service()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT jsonb_build_object('service', public.gps_objet_service((public.gps_appareil_requete()).id));
$$;

REVOKE EXECUTE ON FUNCTION public.appareil_chauffeurs_affectes() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.appareil_ouvrir_service(uuid, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.appareil_fermer_service() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.appareil_etat_service() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.appareil_chauffeurs_affectes() TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.appareil_ouvrir_service(uuid, text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.appareil_fermer_service() TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.appareil_etat_service() TO anon, authenticated, service_role;

-- 8. Conservation (D-151) ----------------------------------------------------------
-- Purge des positions brutes plus anciennes que gps_conservation_mois (12 par
-- defaut) : agregats journaliers par camion recalcules puis conserves,
-- suppression, journal. Service seulement (tache planifiee documentee).
CREATE OR REPLACE FUNCTION public.gps_purger_positions(p_avant timestamptz DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_limite timestamptz := coalesce(p_avant, now() - make_interval(months => public.gps_parametre('gps_conservation_mois', 12)));
  v_jours bigint; v_supprimees bigint;
BEGIN
  IF v_limite > now() - interval '1 day' THEN
    RAISE EXCEPTION 'Purge refusee : limite trop recente (%)', v_limite USING ERRCODE = '22023';
  END IF;
  WITH cible AS (
    SELECT p.vehicle_id, (coalesce(p.capture_le, p.recu_le) AT TIME ZONE 'Africa/Conakry')::date AS jour, p.capture_le, p.qualite,
           p.latitude, p.longitude
      FROM public.positions_gps p
     WHERE p.vehicle_id IS NOT NULL AND coalesce(p.capture_le, p.recu_le) < v_limite
  ), segments AS (
    SELECT c.*, lag(c.latitude) OVER w AS lat0, lag(c.longitude) OVER w AS lon0
      FROM cible c WHERE c.qualite IN ('bonne', 'imprecise', 'ancienne')
    WINDOW w AS (PARTITION BY c.vehicle_id, c.jour ORDER BY c.capture_le)
  ), agregats AS (
    SELECT c.vehicle_id, c.jour, count(*)::integer AS positions,
           count(*) FILTER (WHERE c.qualite IN ('bonne', 'imprecise', 'ancienne'))::integer AS qualifiees,
           min(c.capture_le) AS premiere, max(c.capture_le) AS derniere,
           coalesce((SELECT round(sum(public.gps_distance_m(s.lat0, s.lon0, s.latitude, s.longitude))::numeric, 1)
                       FROM segments s WHERE s.vehicle_id = c.vehicle_id AND s.jour = c.jour AND s.lat0 IS NOT NULL), 0) AS distance
      FROM cible c GROUP BY c.vehicle_id, c.jour
  )
  INSERT INTO public.positions_gps_agregats (vehicle_id, jour, positions, positions_qualifiees, distance_m, premiere_capture, derniere_capture)
  SELECT vehicle_id, jour, positions, qualifiees, distance, premiere, derniere FROM agregats
  ON CONFLICT (vehicle_id, jour) DO UPDATE SET
    positions = public.positions_gps_agregats.positions + EXCLUDED.positions,
    positions_qualifiees = public.positions_gps_agregats.positions_qualifiees + EXCLUDED.positions_qualifiees,
    distance_m = public.positions_gps_agregats.distance_m + EXCLUDED.distance_m,
    premiere_capture = least(public.positions_gps_agregats.premiere_capture, EXCLUDED.premiere_capture),
    derniere_capture = greatest(public.positions_gps_agregats.derniere_capture, EXCLUDED.derniere_capture),
    calcule_le = now();
  GET DIAGNOSTICS v_jours = ROW_COUNT;
  DELETE FROM public.positions_gps WHERE coalesce(capture_le, recu_le) < v_limite;
  GET DIAGNOSTICS v_supprimees = ROW_COUNT;
  INSERT INTO public.positions_gps_purges (avant, positions_supprimees, jours_agreges) VALUES (v_limite, v_supprimees, v_jours);
  RETURN jsonb_build_object('avant', v_limite, 'positions_supprimees', v_supprimees, 'jours_agreges', v_jours);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.gps_purger_positions(timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gps_purger_positions(timestamptz) TO service_role;

-- 9. Lecture : derniere position par camion ----------------------------------------
-- Derniere position qualifiee (capture la plus recente), sinon la derniere
-- recue ; age et fraicheur calcules sur l'heure de CAPTURE ; etat GPS
-- distinct de l'etat operationnel (CDC 7.1). Droits de l'appelant.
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
    'tuiles_url', (SELECT s.value ->> 'value' FROM public.settings s WHERE s.key = 'carte_tuiles_url'),
    'couleurs', coalesce((SELECT s.value -> 'value' FROM public.settings s WHERE s.key = 'carte_couleurs'), '{}'::jsonb),
    'serveur_le', now());
$$;
REVOKE EXECUTE ON FUNCTION public.gps_parametres() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.gps_parametres() TO authenticated, service_role;

CREATE OR REPLACE VIEW public.v_dernieres_positions WITH (security_invoker = true) AS
WITH derniere AS (
  SELECT DISTINCT ON (p.vehicle_id) p.*
    FROM public.positions_gps p
   WHERE p.vehicle_id IS NOT NULL
   ORDER BY p.vehicle_id, (p.qualite NOT IN ('aberrante', 'non_qualifiee')) DESC, p.capture_le DESC NULLS LAST, p.recu_le DESC, p.id DESC
), seuils AS (
  SELECT public.gps_parametre('gps_fraicheur_recente_secondes', 120) AS recente,
         public.gps_parametre('gps_fraicheur_hors_ligne_secondes', 900) AS hors_ligne,
         public.gps_parametre('gps_arret_kmh', 3) AS arret
), calc AS (
  SELECT d.*, CASE WHEN d.capture_le IS NOT NULL THEN greatest(0, floor(extract(epoch FROM now() - d.capture_le)))::bigint END AS age_s,
         (SELECT r.qualite FROM public.positions_gps r WHERE r.vehicle_id = d.vehicle_id ORDER BY r.recu_le DESC, r.id DESC LIMIT 1) AS qualite_derniere_recue,
         s.recente, s.hors_ligne, s.arret
    FROM derniere d CROSS JOIN seuils s
)
SELECT c.vehicle_id, v.registration AS immatriculation, v.site_id, si.name AS site_nom, v.status::text AS etat_operationnel,
       c.id AS position_id, c.latitude, c.longitude, c.precision_m, c.vitesse_kmh, c.cap_deg, c.altitude_m,
       c.capture_le, c.recu_le, c.age_s,
       CASE WHEN c.age_s IS NULL OR c.age_s > c.hors_ligne THEN 'hors_ligne'
            WHEN c.age_s > c.recente THEN 'ancienne' ELSE 'recente' END AS fraicheur,
       (c.age_s IS NOT NULL AND c.age_s <= c.recente AND c.qualite NOT IN ('aberrante', 'non_qualifiee')) AS est_actuelle,
       c.qualite, c.motifs_qualite, c.source,
       CASE WHEN c.qualite_derniere_recue = 'aberrante' THEN 'anomalie'
            WHEN c.qualite IN ('aberrante', 'non_qualifiee') THEN 'non_qualifiee'
            WHEN c.age_s > c.recente THEN 'ancienne'
            WHEN c.vitesse_kmh IS NULL THEN 'non_qualifiee'
            WHEN c.vitesse_kmh >= c.arret THEN 'mouvement'
            ELSE 'arret' END AS etat_gps,
       c.appareil_id, a.device_id AS appareil_identifiant, a.type_appareil, a.statut AS appareil_statut,
       a.derniere_communication AS appareil_derniere_communication, a.niveau_batterie AS appareil_batterie,
       c.driver_id, dr.name AS chauffeur_nom,
       c.service_id, sv.ouvert_le AS service_ouvert_le, sv.fin_prevue_le AS service_fin_prevue_le,
       (sv.id IS NOT NULL AND sv.ferme_le IS NULL AND (sv.fin_prevue_le IS NULL OR now() < sv.fin_prevue_le)) AS service_en_cours,
       ws.display_name AS poste_libelle,
       t.id AS trip_id, t.reference AS trip_reference, t.etat AS trip_etat
  FROM calc c
  JOIN public.vehicles v ON v.id = c.vehicle_id
  LEFT JOIN public.sites si ON si.id = v.site_id
  LEFT JOIN public.iot_devices a ON a.id = c.appareil_id
  LEFT JOIN public.drivers dr ON dr.id = c.driver_id
  LEFT JOIN public.services_appareil sv ON sv.id = c.service_id
  LEFT JOIN public.postes po ON po.id = sv.poste_id
  LEFT JOIN public.work_shifts ws ON ws.id = po.shift_id
  LEFT JOIN LATERAL (
    SELECT tr.id, tr.reference, tr.etat FROM public.trips tr
     WHERE tr.vehicle_id = c.vehicle_id
       AND tr.etat IN ('ASSIGNED', 'AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN')
     ORDER BY tr.planned_date DESC NULLS LAST, tr.created_at DESC NULLS LAST LIMIT 1) t ON true;
COMMENT ON VIEW public.v_dernieres_positions IS 'D-156 : derniere position par camion, age et fraicheur sur l''heure de capture (seuils gps_fraicheur_*), qualite, etat GPS (CDC 7.1), appareil, chauffeur, service, rotation en cours ; droits de l''appelant (D-151).';
REVOKE ALL ON public.v_dernieres_positions FROM PUBLIC, anon;
GRANT SELECT ON public.v_dernieres_positions TO authenticated, service_role;

-- 10. Tables concurrentes : non reprises, reprise de iot_gps_readings ---------------
COMMENT ON TABLE public.iot_gps_readings IS 'Non reprise (D-156) : remplacee par positions_gps ; plus ecrite par ingest_gps_data ; lignes reprises en qualite non_qualifiee (horodatage = reception).';
COMMENT ON TABLE public.vehicle_tracking IS 'Non reprise (D-156) : copie de iot_gps_readings ou heritage Bolt, non reprise ; plus ecrite ; ecrans Intelligence flotte et Historique a refaire (lots 6 et 7).';
COMMENT ON TABLE public.trip_waypoints IS 'Non reprise (D-156) : table sans producteur ; trajectoires a venir (lot 6) depuis positions_gps.';
COMMENT ON TABLE public.trip_route_tracking IS 'Non reprise (D-156) : table sans producteur (heritage Bolt).';

DO $$
DECLARE v_reprises bigint; v_vt bigint;
BEGIN
  INSERT INTO public.positions_gps (appareil_id, vehicle_id, client_id, latitude, longitude, vitesse_kmh, capture_le, recu_le,
                                    source, qualite, motifs_qualite, details)
  SELECT d.id, r.vehicle_id, r.id, r.latitude::double precision, r.longitude::double precision,
         CASE WHEN r.speed_kmh >= 0 THEN r.speed_kmh END, NULL, coalesce(r.reading_timestamp, r.created_at, now()),
         'reprise', 'non_qualifiee', ARRAY['heure_capture_inconnue', 'reprise_iot_gps_readings'],
         jsonb_strip_nulls(jsonb_build_object('device_id', r.device_id, 'odometre_km', r.odometer_km, 'origine', 'iot_gps_readings'))
    FROM public.iot_gps_readings r
    LEFT JOIN public.iot_devices d ON d.device_id = r.device_id
   WHERE r.latitude BETWEEN -90 AND 90 AND r.longitude BETWEEN -180 AND 180
  ON CONFLICT ON CONSTRAINT positions_gps_client_unique DO NOTHING;
  GET DIAGNOSTICS v_reprises = ROW_COUNT;
  SELECT count(*) INTO v_vt FROM public.vehicle_tracking;
  RAISE NOTICE 'D-156 : % position(s) reprise(s) de iot_gps_readings (non qualifiees) ; vehicle_tracking : % ligne(s) non reprise(s) (copies ou heritage Bolt)',
    v_reprises, v_vt;
END $$;
