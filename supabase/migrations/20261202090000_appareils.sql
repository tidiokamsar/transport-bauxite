/*
  Appareils (lot 2 du cahier directeur, D-152) : administration securisee
  des tablettes Android et des boitiers GPS.

  Le registre reste `iot_devices` (les mesures y sont rattachees par
  device_id) ; il est etendu (type, numero de serie, versions, site, statut,
  derniere communication, batterie, derniere erreur, jeton).

  Corrections de l'audit (docs/SIGTB_AUDIT_EXISTANT.md) :
  - `api_key` en clair : remplacee par `jeton_hash` (SHA-256, pgcrypto) ; les
    cles existantes sont hachees puis effacees ; une contrainte interdit
    toute valeur claire et un declencheur hache toute cle ecrite par le
    service (fonction Edge, tests) ;
  - jeton sans expiration : `jeton_expire_le` obligatoire pour tout jeton,
    duree parametrable (settings `appareils_jeton_duree_jours`, 90 par
    defaut) ;
  - revocation non journalisee : journal append-only `appareils_evenements` ;
  - un boitier sur deux camions : association historisee
    `appareils_associations`, contraintes d'exclusion (un appareil sur un
    seul camion a la fois ; une seule tablette et un seul boitier GPS actifs
    par camion).

  Enregistrement en deux temps : invitation (code a usage unique, expiration
  courte, seul son hachage est stocke) creee par l'administrateur ou le chef
  de parc (droit d'ecriture `vehicles`), puis echange du code par
  l'application contre un jeton d'appareil (hachage seul en base).

  D-151 : note d'information de geolocalisation signee par chauffeur
  (`notes_information_geoloc`), exigee par `appareil_controler_chauffeur`
  pour l'activation d'une tablette au nom d'un chauffeur (lot 5).

  Additive et idempotente.
*/

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS btree_gist WITH SCHEMA extensions;

-- 1. Registre ------------------------------------------------------------------
ALTER TABLE public.iot_devices
  ADD COLUMN IF NOT EXISTS type_appareil text,
  ADD COLUMN IF NOT EXISTS numero_serie text,
  ADD COLUMN IF NOT EXISTS version_android text,
  ADD COLUMN IF NOT EXISTS version_application text,
  ADD COLUMN IF NOT EXISTS site_id uuid REFERENCES public.sites(id),
  ADD COLUMN IF NOT EXISTS statut text,
  ADD COLUMN IF NOT EXISTS motif_statut text,
  ADD COLUMN IF NOT EXISTS derniere_communication timestamptz,
  ADD COLUMN IF NOT EXISTS niveau_batterie numeric(5,2),
  ADD COLUMN IF NOT EXISTS derniere_erreur text,
  ADD COLUMN IF NOT EXISTS derniere_erreur_le timestamptz,
  ADD COLUMN IF NOT EXISTS jeton_hash text,
  ADD COLUMN IF NOT EXISTS jeton_emis_le timestamptz,
  ADD COLUMN IF NOT EXISTS jeton_expire_le timestamptz,
  ADD COLUMN IF NOT EXISTS revoque_le timestamptz;

COMMENT ON COLUMN public.iot_devices.api_key IS 'Obsolete (D-152) : toujours NULL ; une cle ecrite est hachee dans jeton_hash puis effacee.';
COMMENT ON COLUMN public.iot_devices.jeton_hash IS 'SHA-256 (hex) du jeton d''appareil ; le jeton clair n''est jamais stocke (D-152).';
COMMENT ON COLUMN public.iot_devices.status IS 'Heritage : derive de statut (actif -> active), lu par la reception IoT.';

-- Hachage (SHA-256 hex). Les jetons et codes sont aleatoires (256 et 60 bits) :
-- un hachage rapide et deterministe suffit et permet la recherche par index.
CREATE OR REPLACE FUNCTION public.appareil_hacher(p text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT encode(extensions.digest(convert_to(p, 'UTF8'), 'sha256'), 'hex');
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_hacher(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.appareil_hacher(text) TO service_role;

-- Parametre numerique de settings ({"value": n}), sinon la valeur par defaut.
CREATE OR REPLACE FUNCTION public.appareil_parametre(p_cle text, p_defaut integer)
RETURNS integer
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce((SELECT CASE WHEN (s.value ->> 'value') ~ '^[0-9]{1,6}$' THEN (s.value ->> 'value')::integer END
                     FROM public.settings s WHERE s.key = p_cle), p_defaut);
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_parametre(text, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.appareil_parametre(text, integer) TO service_role;

-- Normalisation de chaque ecriture : type et statut derives de l'heritage,
-- `status` derive de `statut`, cle claire hachee puis effacee.
CREATE OR REPLACE FUNCTION public.iot_devices_normaliser()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.type_appareil IS NULL THEN
    NEW.type_appareil := CASE NEW.device_type WHEN 'gps_tracker' THEN 'boitier_gps' WHEN 'telematic_unit' THEN 'traceur' ELSE 'capteur' END;
  END IF;
  -- Statut absent (insertion ou reprise) ou `status` seul modifie par le
  -- service : derive de `status`.
  IF NEW.statut IS NULL
     OR (TG_OP = 'UPDATE' AND NEW.statut IS NOT DISTINCT FROM OLD.statut AND NEW.status IS DISTINCT FROM OLD.status) THEN
    NEW.statut := CASE WHEN coalesce(NEW.status, 'active') = 'active' THEN 'actif'
                       WHEN NEW.status IN ('en_attente', 'suspendu', 'revoque', 'remplace') THEN NEW.status
                       ELSE 'suspendu' END;
  END IF;
  NEW.status := CASE NEW.statut WHEN 'actif' THEN 'active' ELSE NEW.statut END;
  IF NEW.api_key IS NOT NULL THEN
    NEW.jeton_hash := public.appareil_hacher(NEW.api_key);
    NEW.jeton_emis_le := now();
    NEW.jeton_expire_le := now() + make_interval(days => public.appareil_parametre('appareils_jeton_duree_jours', 90));
    NEW.api_key := NULL;
  END IF;
  IF TG_OP = 'UPDATE' THEN NEW.updated_at := now(); END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.iot_devices_normaliser() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS iot_devices_normaliser ON public.iot_devices;
CREATE TRIGGER iot_devices_normaliser BEFORE INSERT OR UPDATE ON public.iot_devices
  FOR EACH ROW EXECUTE FUNCTION public.iot_devices_normaliser();

-- Reprise des lignes existantes : type, statut, cles hachees puis effacees.
UPDATE public.iot_devices SET type_appareil = type_appareil WHERE type_appareil IS NULL OR statut IS NULL OR api_key IS NOT NULL;

ALTER TABLE public.iot_devices ALTER COLUMN type_appareil SET NOT NULL;
ALTER TABLE public.iot_devices ALTER COLUMN statut SET NOT NULL;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'iot_devices_type_appareil_check') THEN
    ALTER TABLE public.iot_devices ADD CONSTRAINT iot_devices_type_appareil_check
      CHECK (type_appareil IN ('tablette', 'boitier_gps', 'traceur', 'capteur'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'iot_devices_statut_check') THEN
    ALTER TABLE public.iot_devices ADD CONSTRAINT iot_devices_statut_check
      CHECK (statut IN ('en_attente', 'actif', 'suspendu', 'revoque', 'remplace'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'iot_devices_batterie_check') THEN
    ALTER TABLE public.iot_devices ADD CONSTRAINT iot_devices_batterie_check
      CHECK (niveau_batterie IS NULL OR niveau_batterie BETWEEN 0 AND 100);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'iot_devices_api_key_effacee') THEN
    ALTER TABLE public.iot_devices ADD CONSTRAINT iot_devices_api_key_effacee CHECK (api_key IS NULL);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'iot_devices_jeton_expire') THEN
    ALTER TABLE public.iot_devices ADD CONSTRAINT iot_devices_jeton_expire
      CHECK (jeton_hash IS NULL OR jeton_expire_le IS NOT NULL);
  END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS iot_devices_jeton_hash_unique ON public.iot_devices (jeton_hash) WHERE jeton_hash IS NOT NULL;
CREATE INDEX IF NOT EXISTS iot_devices_site_idx ON public.iot_devices (site_id);

-- 2. Invitations, associations, journal, notes D-151 -----------------------------
CREATE TABLE IF NOT EXISTS public.appareils_invitations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code_hash text NOT NULL UNIQUE,
  type_appareil text NOT NULL CHECK (type_appareil IN ('tablette', 'boitier_gps', 'traceur')),
  site_id uuid REFERENCES public.sites(id),
  appareil_id uuid REFERENCES public.iot_devices(id),
  libelle text,
  expire_le timestamptz NOT NULL,
  creee_par uuid,
  creee_le timestamptz NOT NULL DEFAULT now(),
  utilisee_le timestamptz,
  appareil_enregistre uuid REFERENCES public.iot_devices(id),
  annulee_le timestamptz,
  annulee_par uuid,
  motif_annulation text,
  CHECK (utilisee_le IS NULL OR annulee_le IS NULL)
);
COMMENT ON TABLE public.appareils_invitations IS 'Invitations d''enregistrement d''appareil (D-152) : code a usage unique, seul son hachage est conserve.';

CREATE TABLE IF NOT EXISTS public.appareils_associations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  appareil_id uuid NOT NULL REFERENCES public.iot_devices(id),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id),
  type_appareil text NOT NULL,
  debut timestamptz NOT NULL,
  fin timestamptz,
  motif text NOT NULL,
  auteur uuid,
  cree_le timestamptz NOT NULL DEFAULT now(),
  motif_fin text,
  auteur_fin uuid,
  fin_saisie_le timestamptz,
  CHECK (fin IS NULL OR fin >= debut)
);
COMMENT ON TABLE public.appareils_associations IS 'Historique des associations appareil / camion (D-152) : date d''effet, auteur, motif ; ecriture par fonctions serveur.';
CREATE INDEX IF NOT EXISTS appareils_associations_vehicule_idx ON public.appareils_associations (vehicle_id);

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'appareils_associations_appareil_exclusif') THEN
    ALTER TABLE public.appareils_associations ADD CONSTRAINT appareils_associations_appareil_exclusif
      EXCLUDE USING gist (appareil_id WITH =, tstzrange(debut, fin, '[)') WITH &&);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'appareils_associations_camion_exclusif') THEN
    ALTER TABLE public.appareils_associations ADD CONSTRAINT appareils_associations_camion_exclusif
      EXCLUDE USING gist (vehicle_id WITH =, type_appareil WITH =, tstzrange(debut, fin, '[)') WITH &&)
      WHERE (type_appareil IN ('tablette', 'boitier_gps'));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS public.appareils_evenements (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  appareil_id uuid REFERENCES public.iot_devices(id),
  invitation_id uuid REFERENCES public.appareils_invitations(id),
  site_id uuid REFERENCES public.sites(id),
  vehicle_id uuid REFERENCES public.vehicles(id),
  evenement text NOT NULL CHECK (evenement IN ('invitation', 'invitation_annulee', 'enregistrement', 'association', 'dissociation',
    'suspension', 'reactivation', 'revocation', 'rotation', 'remplacement', 'diagnostic', 'reprise')),
  motif text,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  auteur uuid,
  le timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.appareils_evenements IS 'Journal append-only des appareils (D-152) : enregistrement, association, revocation, rotation, diagnostic.';
CREATE INDEX IF NOT EXISTS appareils_evenements_appareil_idx ON public.appareils_evenements (appareil_id, le DESC);

CREATE TABLE IF NOT EXISTS public.notes_information_geoloc (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  driver_id uuid NOT NULL REFERENCES public.drivers(id),
  version_note text NOT NULL CHECK (length(btrim(version_note)) > 0),
  signee_le date NOT NULL,
  piece_jointe_id uuid REFERENCES public.pieces_jointes(id),
  enregistree_par uuid,
  enregistree_le timestamptz NOT NULL DEFAULT now(),
  annulee_le timestamptz,
  annulee_par uuid,
  motif_annulation text
);
COMMENT ON TABLE public.notes_information_geoloc IS 'D-151 : note d''information de geolocalisation signee par le chauffeur (date, version, piece facultative) ; exigee avant l''activation de sa tablette.';
CREATE INDEX IF NOT EXISTS notes_information_geoloc_chauffeur_idx ON public.notes_information_geoloc (driver_id);

CREATE OR REPLACE FUNCTION public.appareils_trace_immuable()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RAISE EXCEPTION 'Journal des appareils immuable : aucune modification ni suppression' USING ERRCODE = '42501';
END;
$$;
DROP TRIGGER IF EXISTS appareils_evenements_immuable ON public.appareils_evenements;
CREATE TRIGGER appareils_evenements_immuable BEFORE UPDATE OR DELETE ON public.appareils_evenements
  FOR EACH ROW EXECUTE FUNCTION public.appareils_trace_immuable();

-- Reprise des liens existants appareil -> camion en associations (une fois).
DO $$
DECLARE d record; v_id uuid;
BEGIN
  FOR d IN SELECT i.id, i.vehicle_id, i.type_appareil, coalesce(i.installation_date::timestamptz, i.created_at, now()) AS debut
             FROM public.iot_devices i
            WHERE i.vehicle_id IS NOT NULL
              AND NOT EXISTS (SELECT 1 FROM public.appareils_associations a WHERE a.appareil_id = i.id)
            ORDER BY i.created_at NULLS LAST, i.id LOOP
    BEGIN
      INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif)
      VALUES (d.id, d.vehicle_id, d.type_appareil, least(d.debut, now()), 'Reprise de l''existant (D-152)')
      RETURNING id INTO v_id;
      INSERT INTO public.appareils_evenements (appareil_id, vehicle_id, evenement, motif, details)
      VALUES (d.id, d.vehicle_id, 'reprise', 'Reprise de l''existant (D-152)', jsonb_build_object('association', v_id));
    EXCEPTION WHEN exclusion_violation THEN
      -- Deuxieme appareil du meme type sur le meme camion : non associe, signale.
      INSERT INTO public.appareils_evenements (appareil_id, vehicle_id, evenement, motif, details)
      VALUES (d.id, d.vehicle_id, 'reprise', 'Association non reprise : un autre appareil du meme type est deja sur ce camion',
              jsonb_build_object('conflit', true));
    END;
  END LOOP;
END $$;

-- 3. Droits et perimetre ---------------------------------------------------------
CREATE OR REPLACE FUNCTION public.appareils_peut_gerer()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.is_admin() OR public.has_module_write('vehicles');
$$;

CREATE OR REPLACE FUNCTION public.appareils_lisibles()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.is_admin() OR public.has_module_view('vehicles') OR public.has_module_view('gps_tracking') OR public.has_module_view('iot');
$$;

-- Perimetre d'un appareil : camion associe, sinon site, sinon compte global.
CREATE OR REPLACE FUNCTION public.appareil_permis(p_vehicle uuid, p_site uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT CASE WHEN p_vehicle IS NOT NULL THEN public.vehicule_permis(p_vehicle) ELSE public.site_permis(p_site) END;
$$;

REVOKE EXECUTE ON FUNCTION public.appareils_peut_gerer() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.appareils_lisibles() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.appareil_permis(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.appareils_peut_gerer() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.appareils_lisibles() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.appareil_permis(uuid, uuid) TO authenticated, service_role;

-- Lecture du registre : colonnes non secretes seulement (ni api_key ni jeton_hash).
REVOKE ALL ON public.iot_devices FROM anon, authenticated;
GRANT SELECT (id, device_id, device_type, manufacturer, model, vehicle_id, installation_date, status, configuration,
              created_at, updated_at, type_appareil, numero_serie, version_android, version_application, site_id, statut,
              motif_statut, derniere_communication, niveau_batterie, derniere_erreur, derniere_erreur_le, jeton_emis_le,
              jeton_expire_le, revoque_le) ON public.iot_devices TO authenticated;
GRANT ALL ON public.iot_devices TO service_role;
DROP POLICY IF EXISTS lecture ON public.iot_devices;
CREATE POLICY lecture ON public.iot_devices FOR SELECT TO authenticated
  USING (public.appareils_lisibles() AND public.appareil_permis(vehicle_id, site_id));

ALTER TABLE public.appareils_invitations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.appareils_associations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.appareils_evenements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notes_information_geoloc ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.appareils_invitations, public.appareils_associations, public.appareils_evenements,
              public.notes_information_geoloc FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.appareils_invitations, public.appareils_associations, public.appareils_evenements,
             public.notes_information_geoloc TO service_role;
GRANT SELECT (id, type_appareil, site_id, appareil_id, libelle, expire_le, creee_par, creee_le, utilisee_le,
              appareil_enregistre, annulee_le, annulee_par, motif_annulation) ON public.appareils_invitations TO authenticated;
GRANT SELECT ON public.appareils_associations, public.appareils_evenements, public.notes_information_geoloc TO authenticated;

DROP POLICY IF EXISTS lecture ON public.appareils_invitations;
CREATE POLICY lecture ON public.appareils_invitations FOR SELECT TO authenticated
  USING (public.appareils_peut_gerer() AND public.site_permis(site_id));
DROP POLICY IF EXISTS lecture ON public.appareils_associations;
CREATE POLICY lecture ON public.appareils_associations FOR SELECT TO authenticated
  USING (public.appareils_lisibles() AND public.vehicule_permis(vehicle_id));
DROP POLICY IF EXISTS lecture ON public.appareils_evenements;
CREATE POLICY lecture ON public.appareils_evenements FOR SELECT TO authenticated
  USING (public.appareils_lisibles()
         AND CASE WHEN appareil_id IS NOT NULL
                  THEN EXISTS (SELECT 1 FROM public.iot_devices d WHERE d.id = appareil_id)
                  ELSE public.appareils_peut_gerer() AND public.site_permis(site_id) END);
DROP POLICY IF EXISTS lecture ON public.notes_information_geoloc;
CREATE POLICY lecture ON public.notes_information_geoloc FOR SELECT TO authenticated
  USING ((public.is_admin() OR public.has_module_view('drivers'))
         AND EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = driver_id));

-- Vue de l'ecran (droits de l'appelant).
CREATE OR REPLACE VIEW public.v_appareils WITH (security_invoker = true) AS
SELECT d.id, d.device_id AS identifiant_materiel, d.type_appareil, d.device_type, d.manufacturer, d.model, d.numero_serie,
       d.version_android, d.version_application, d.site_id, s.name AS site_nom, d.statut, d.motif_statut,
       d.derniere_communication, d.niveau_batterie, d.derniere_erreur, d.derniere_erreur_le,
       d.jeton_emis_le, d.jeton_expire_le, d.revoque_le, d.vehicle_id, v.registration AS immatriculation,
       a.id AS association_id, a.debut AS associe_depuis, d.created_at
  FROM public.iot_devices d
  LEFT JOIN public.sites s ON s.id = d.site_id
  LEFT JOIN public.vehicles v ON v.id = d.vehicle_id
  LEFT JOIN public.appareils_associations a ON a.appareil_id = d.id AND a.fin IS NULL;
REVOKE ALL ON public.v_appareils FROM PUBLIC, anon;
GRANT SELECT ON public.v_appareils TO authenticated, service_role;

-- 4. Fonctions internes ------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.appareil_journaliser(p_appareil uuid, p_evenement text, p_motif text,
  p_details jsonb DEFAULT '{}'::jsonb, p_vehicule uuid DEFAULT NULL, p_invitation uuid DEFAULT NULL, p_site uuid DEFAULT NULL)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  INSERT INTO public.appareils_evenements (appareil_id, invitation_id, site_id, vehicle_id, evenement, motif, details, auteur)
  VALUES (p_appareil, p_invitation, p_site, p_vehicule, p_evenement, p_motif, coalesce(p_details, '{}'::jsonb), auth.uid());
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_journaliser(uuid, text, text, jsonb, uuid, uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.appareil_journaliser(uuid, text, text, jsonb, uuid, uuid, uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.appareil_nouveau_jeton()
RETURNS text
LANGUAGE sql
VOLATILE
SET search_path = ''
AS $$
  SELECT 'sigtb_app_' || encode(extensions.gen_random_bytes(32), 'hex');
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_nouveau_jeton() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.appareil_nouveau_jeton() TO service_role;

-- Appareil a gerer : existe, dans le perimetre, verrouille ; droit de gestion.
CREATE OR REPLACE FUNCTION public.appareil_a_gerer(p_appareil uuid)
RETURNS public.iot_devices
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d public.iot_devices;
BEGIN
  IF NOT public.appareils_peut_gerer() THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la flotte requis (administrateur ou chef de parc)' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO d FROM public.iot_devices WHERE id = p_appareil FOR UPDATE;
  IF NOT FOUND OR NOT public.appareil_permis(d.vehicle_id, d.site_id) THEN
    RAISE EXCEPTION 'Appareil introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  RETURN d;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_a_gerer(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.appareil_a_gerer(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.appareil_exiger_motif(p_motif text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
BEGIN
  IF p_motif IS NULL OR length(btrim(p_motif)) < 3 THEN
    RAISE EXCEPTION 'Motif obligatoire (3 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  RETURN btrim(p_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_exiger_motif(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.appareil_exiger_motif(text) TO service_role;

-- Appareil d'un jeton valide (verrouille), sinon refus 28000 : jeton inconnu,
-- expire, appareil suspendu, revoque ou remplace. Meme message pour tous.
CREATE OR REPLACE FUNCTION public.appareil_par_jeton(p_jeton text)
RETURNS public.iot_devices
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d public.iot_devices;
BEGIN
  IF p_jeton IS NOT NULL AND length(p_jeton) BETWEEN 16 AND 256 THEN
    SELECT * INTO d FROM public.iot_devices WHERE jeton_hash = public.appareil_hacher(p_jeton) FOR UPDATE;
  END IF;
  IF d.id IS NULL OR d.jeton_expire_le IS NULL OR d.jeton_expire_le <= now()
     OR d.statut IN ('suspendu', 'revoque', 'remplace') THEN
    RAISE EXCEPTION 'Jeton d''appareil invalide, expire ou revoque' USING ERRCODE = '28000';
  END IF;
  RETURN d;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_par_jeton(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.appareil_par_jeton(text) TO service_role;

-- 5. Invitations et enregistrement ------------------------------------------------
CREATE OR REPLACE FUNCTION public.appareil_creer_invitation(p_type text, p_site uuid, p_libelle text DEFAULT NULL,
  p_duree_minutes integer DEFAULT NULL, p_appareil uuid DEFAULT NULL)
RETURNS TABLE (invitation_id uuid, code text, expire_le timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_octets bytea := extensions.gen_random_bytes(12);
  v_code text := '';
  v_duree integer := coalesce(p_duree_minutes, public.appareil_parametre('appareils_invitation_duree_minutes', 15));
  v_id uuid;
  v_expire timestamptz;
  d public.iot_devices;
BEGIN
  IF NOT public.appareils_peut_gerer() THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la flotte requis (administrateur ou chef de parc)' USING ERRCODE = '42501';
  END IF;
  IF p_type IS NULL OR p_type NOT IN ('tablette', 'boitier_gps', 'traceur') THEN
    RAISE EXCEPTION 'Type d''appareil invalide : tablette, boitier_gps ou traceur' USING ERRCODE = '22023';
  END IF;
  IF v_duree < 1 OR v_duree > 1440 THEN
    RAISE EXCEPTION 'Duree de validite de l''invitation entre 1 et 1440 minutes' USING ERRCODE = '22023';
  END IF;
  IF p_site IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.sites WHERE id = p_site) THEN
    RAISE EXCEPTION 'Site inconnu' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF p_appareil IS NOT NULL THEN
    d := public.appareil_a_gerer(p_appareil);
    IF d.statut IN ('suspendu', 'remplace') THEN
      RAISE EXCEPTION 'Appareil % : reenregistrement impossible (%)', d.device_id, d.statut USING ERRCODE = 'P0001';
    END IF;
    IF d.type_appareil <> p_type THEN
      RAISE EXCEPTION 'Le type de l''invitation ne correspond pas a l''appareil' USING ERRCODE = '22023';
    END IF;
  END IF;
  FOR i IN 0..11 LOOP
    v_code := v_code || substr(v_alphabet, (get_byte(v_octets, i) % 32) + 1, 1);
  END LOOP;
  v_expire := now() + make_interval(mins => v_duree);
  INSERT INTO public.appareils_invitations (code_hash, type_appareil, site_id, appareil_id, libelle, expire_le, creee_par)
  VALUES (public.appareil_hacher(v_code), p_type, p_site, p_appareil, nullif(btrim(p_libelle), ''), v_expire, auth.uid())
  RETURNING id INTO v_id;
  PERFORM public.appareil_journaliser(p_appareil, 'invitation', NULL,
    jsonb_build_object('type', p_type, 'expire_le', v_expire, 'libelle', p_libelle), NULL, v_id, p_site);
  RETURN QUERY SELECT v_id, substr(v_code, 1, 4) || '-' || substr(v_code, 5, 4) || '-' || substr(v_code, 9, 4), v_expire;
END;
$$;

CREATE OR REPLACE FUNCTION public.appareil_annuler_invitation(p_invitation uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE i public.appareils_invitations; v_motif text := public.appareil_exiger_motif(p_motif);
BEGIN
  IF NOT public.appareils_peut_gerer() THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la flotte requis (administrateur ou chef de parc)' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO i FROM public.appareils_invitations WHERE id = p_invitation FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(i.site_id) THEN
    RAISE EXCEPTION 'Invitation introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  IF i.utilisee_le IS NOT NULL OR i.annulee_le IS NOT NULL THEN
    RAISE EXCEPTION 'Invitation deja utilisee ou annulee' USING ERRCODE = 'P0001';
  END IF;
  UPDATE public.appareils_invitations SET annulee_le = now(), annulee_par = auth.uid(), motif_annulation = v_motif WHERE id = i.id;
  PERFORM public.appareil_journaliser(i.appareil_id, 'invitation_annulee', v_motif, '{}'::jsonb, NULL, i.id, i.site_id);
END;
$$;

-- Appele par l'application (sans session) : code -> jeton. Le jeton n'est
-- renvoye qu'ici ; seul son hachage est conserve.
CREATE OR REPLACE FUNCTION public.appareil_echanger_invitation(p_code text, p_identifiant_materiel text,
  p_modele text DEFAULT NULL, p_numero_serie text DEFAULT NULL, p_version_android text DEFAULT NULL,
  p_version_application text DEFAULT NULL)
RETURNS TABLE (appareil_id uuid, jeton text, jeton_expire_le timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  i public.appareils_invitations;
  d public.iot_devices;
  v_code text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
  v_ident text := btrim(coalesce(p_identifiant_materiel, ''));
  v_jeton text := public.appareil_nouveau_jeton();
  v_expire timestamptz := now() + make_interval(days => public.appareil_parametre('appareils_jeton_duree_jours', 90));
BEGIN
  IF length(v_code) = 12 THEN
    SELECT * INTO i FROM public.appareils_invitations WHERE code_hash = public.appareil_hacher(v_code) FOR UPDATE;
  END IF;
  IF i.id IS NULL OR i.utilisee_le IS NOT NULL OR i.annulee_le IS NOT NULL OR i.expire_le <= now() THEN
    RAISE EXCEPTION 'Code d''invitation invalide, expire ou deja utilise' USING ERRCODE = '28000';
  END IF;
  IF length(v_ident) < 3 OR length(v_ident) > 128 THEN
    RAISE EXCEPTION 'Identifiant materiel requis (3 a 128 caracteres)' USING ERRCODE = '22023';
  END IF;
  IF i.appareil_id IS NULL THEN
    IF EXISTS (SELECT 1 FROM public.iot_devices x WHERE x.device_id = v_ident) THEN
      RAISE EXCEPTION 'Identifiant materiel deja enregistre : demander une invitation de reenregistrement' USING ERRCODE = '23505';
    END IF;
    INSERT INTO public.iot_devices (device_id, type_appareil, model, numero_serie, version_android, version_application,
      site_id, statut, jeton_hash, jeton_emis_le, jeton_expire_le, derniere_communication)
    VALUES (v_ident, i.type_appareil, nullif(btrim(p_modele), ''), nullif(btrim(p_numero_serie), ''),
      nullif(btrim(p_version_android), ''), nullif(btrim(p_version_application), ''), i.site_id, 'en_attente',
      public.appareil_hacher(v_jeton), now(), v_expire, now())
    RETURNING * INTO d;
  ELSE
    SELECT * INTO d FROM public.iot_devices x WHERE x.id = i.appareil_id FOR UPDATE;
    IF d.device_id <> v_ident THEN
      RAISE EXCEPTION 'Cette invitation est reservee a un autre appareil' USING ERRCODE = '28000';
    END IF;
    IF d.statut IN ('suspendu', 'remplace') THEN
      RAISE EXCEPTION 'Appareil suspendu ou remplace : reenregistrement impossible' USING ERRCODE = '28000';
    END IF;
    UPDATE public.iot_devices x SET
      model = coalesce(nullif(btrim(p_modele), ''), x.model),
      numero_serie = coalesce(nullif(btrim(p_numero_serie), ''), x.numero_serie),
      version_android = coalesce(nullif(btrim(p_version_android), ''), x.version_android),
      version_application = coalesce(nullif(btrim(p_version_application), ''), x.version_application),
      statut = CASE WHEN x.statut = 'revoque' THEN 'en_attente' ELSE x.statut END,
      revoque_le = NULL,
      jeton_hash = public.appareil_hacher(v_jeton), jeton_emis_le = now(), jeton_expire_le = v_expire,
      derniere_communication = now()
     WHERE x.id = d.id
    RETURNING * INTO d;
  END IF;
  UPDATE public.appareils_invitations SET utilisee_le = now(), appareil_enregistre = d.id WHERE id = i.id;
  PERFORM public.appareil_journaliser(d.id, 'enregistrement', NULL,
    jsonb_build_object('invitation_creee_par', i.creee_par, 'reenregistrement', i.appareil_id IS NOT NULL,
                       'version_application', p_version_application, 'jeton_expire_le', v_expire),
    d.vehicle_id, i.id, d.site_id);
  RETURN QUERY SELECT d.id, v_jeton, v_expire;
END;
$$;

-- 6. Verification, rotation, diagnostic (appeles par l'appareil) -----------------
CREATE OR REPLACE FUNCTION public.appareil_authentifier(p_jeton text)
RETURNS TABLE (appareil_id uuid, identifiant_materiel text, type_appareil text, statut text, site_id uuid,
               vehicle_id uuid, immatriculation text, jeton_expire_le timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d public.iot_devices := public.appareil_par_jeton(p_jeton);
BEGIN
  UPDATE public.iot_devices SET derniere_communication = now() WHERE id = d.id;
  RETURN QUERY
  SELECT d.id, d.device_id, d.type_appareil, d.statut, d.site_id, a.vehicle_id, v.registration, d.jeton_expire_le
    FROM (SELECT 1) x
    LEFT JOIN public.appareils_associations a ON a.appareil_id = d.id AND a.fin IS NULL
    LEFT JOIN public.vehicles v ON v.id = a.vehicle_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.appareil_renouveler_jeton(p_jeton text)
RETURNS TABLE (jeton text, jeton_expire_le timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.appareil_par_jeton(p_jeton);
  v_jeton text := public.appareil_nouveau_jeton();
  v_expire timestamptz := now() + make_interval(days => public.appareil_parametre('appareils_jeton_duree_jours', 90));
BEGIN
  UPDATE public.iot_devices SET jeton_hash = public.appareil_hacher(v_jeton), jeton_emis_le = now(),
         jeton_expire_le = v_expire, derniere_communication = now()
   WHERE id = d.id;
  PERFORM public.appareil_journaliser(d.id, 'rotation', NULL,
    jsonb_build_object('ancienne_expiration', d.jeton_expire_le, 'jeton_expire_le', v_expire), d.vehicle_id, NULL, d.site_id);
  RETURN QUERY SELECT v_jeton, v_expire;
END;
$$;

CREATE OR REPLACE FUNCTION public.appareil_diagnostic(p_jeton text, p_niveau_batterie numeric DEFAULT NULL,
  p_version_application text DEFAULT NULL, p_version_android text DEFAULT NULL, p_erreur text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d public.iot_devices := public.appareil_par_jeton(p_jeton);
BEGIN
  IF p_niveau_batterie IS NOT NULL AND (p_niveau_batterie < 0 OR p_niveau_batterie > 100) THEN
    RAISE EXCEPTION 'Niveau de batterie entre 0 et 100' USING ERRCODE = '22023';
  END IF;
  UPDATE public.iot_devices SET
    niveau_batterie = coalesce(p_niveau_batterie, niveau_batterie),
    version_application = coalesce(nullif(btrim(p_version_application), ''), version_application),
    version_android = coalesce(nullif(btrim(p_version_android), ''), version_android),
    derniere_erreur = CASE WHEN nullif(btrim(p_erreur), '') IS NOT NULL THEN left(btrim(p_erreur), 1000) ELSE derniere_erreur END,
    derniere_erreur_le = CASE WHEN nullif(btrim(p_erreur), '') IS NOT NULL THEN now() ELSE derniere_erreur_le END,
    derniere_communication = now()
   WHERE id = d.id;
  PERFORM public.appareil_journaliser(d.id, 'diagnostic', NULL,
    jsonb_strip_nulls(jsonb_build_object('batterie', p_niveau_batterie, 'version_application', p_version_application,
      'version_android', p_version_android, 'erreur', left(nullif(btrim(p_erreur), ''), 1000))), d.vehicle_id, NULL, d.site_id);
END;
$$;

-- 7. Gestion (administrateur, chef de parc) --------------------------------------
CREATE OR REPLACE FUNCTION public.appareil_associer(p_appareil uuid, p_vehicule uuid, p_motif text, p_date_effet timestamptz DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.appareil_a_gerer(p_appareil);
  v_motif text := public.appareil_exiger_motif(p_motif);
  v_effet timestamptz := coalesce(p_date_effet, now());
  v_site uuid;
  v_courante public.appareils_associations;
  v_id uuid;
BEGIN
  IF d.statut NOT IN ('en_attente', 'actif') THEN
    RAISE EXCEPTION 'Appareil % : association impossible (%)', d.device_id, d.statut USING ERRCODE = 'P0001';
  END IF;
  SELECT site_id INTO v_site FROM public.vehicles WHERE id = p_vehicule;
  IF NOT FOUND OR NOT public.vehicule_permis(p_vehicule) THEN
    RAISE EXCEPTION 'Camion introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  IF v_effet > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'La date d''effet ne peut pas etre dans le futur' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_courante FROM public.appareils_associations WHERE appareil_id = d.id AND fin IS NULL FOR UPDATE;
  IF v_courante.id IS NOT NULL THEN
    IF v_courante.vehicle_id = p_vehicule THEN
      RAISE EXCEPTION 'Appareil deja associe a ce camion' USING ERRCODE = 'P0001';
    END IF;
    IF v_effet < v_courante.debut THEN
      RAISE EXCEPTION 'Date d''effet anterieure a l''association en cours' USING ERRCODE = '22023';
    END IF;
    UPDATE public.appareils_associations SET fin = v_effet, motif_fin = 'Transfert : ' || v_motif,
           auteur_fin = auth.uid(), fin_saisie_le = now()
     WHERE id = v_courante.id;
  END IF;
  IF d.type_appareil IN ('tablette', 'boitier_gps') AND EXISTS (
       SELECT 1 FROM public.appareils_associations a
        WHERE a.vehicle_id = p_vehicule AND a.type_appareil = d.type_appareil AND a.fin IS NULL) THEN
    RAISE EXCEPTION 'Ce camion a deja un appareil de ce type actif : utiliser le remplacement' USING ERRCODE = '23P01';
  END IF;
  INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif, auteur)
  VALUES (d.id, p_vehicule, d.type_appareil, v_effet, v_motif, auth.uid())
  RETURNING id INTO v_id;
  UPDATE public.iot_devices SET vehicle_id = p_vehicule, site_id = coalesce(v_site, site_id), statut = 'actif',
         motif_statut = v_motif, installation_date = coalesce(installation_date, v_effet::date)
   WHERE id = d.id;
  PERFORM public.appareil_journaliser(d.id, 'association', v_motif,
    jsonb_build_object('association', v_id, 'date_effet', v_effet, 'camion_precedent', v_courante.vehicle_id),
    p_vehicule, NULL, coalesce(v_site, d.site_id));
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.appareil_dissocier(p_appareil uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.appareil_a_gerer(p_appareil);
  v_motif text := public.appareil_exiger_motif(p_motif);
  v_courante public.appareils_associations;
BEGIN
  SELECT * INTO v_courante FROM public.appareils_associations WHERE appareil_id = d.id AND fin IS NULL FOR UPDATE;
  IF v_courante.id IS NULL THEN
    RAISE EXCEPTION 'Appareil associe a aucun camion' USING ERRCODE = 'P0001';
  END IF;
  UPDATE public.appareils_associations SET fin = greatest(now(), debut), motif_fin = v_motif, auteur_fin = auth.uid(), fin_saisie_le = now()
   WHERE id = v_courante.id;
  UPDATE public.iot_devices SET vehicle_id = NULL, motif_statut = v_motif,
         statut = CASE WHEN statut = 'actif' THEN 'en_attente' ELSE statut END
   WHERE id = d.id;
  PERFORM public.appareil_journaliser(d.id, 'dissociation', v_motif, jsonb_build_object('association', v_courante.id),
    v_courante.vehicle_id, NULL, d.site_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.appareil_suspendre(p_appareil uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.appareil_a_gerer(p_appareil);
  v_motif text := public.appareil_exiger_motif(p_motif);
BEGIN
  IF d.statut NOT IN ('en_attente', 'actif') THEN
    RAISE EXCEPTION 'Appareil % : suspension impossible (%)', d.device_id, d.statut USING ERRCODE = 'P0001';
  END IF;
  UPDATE public.iot_devices SET statut = 'suspendu', motif_statut = v_motif WHERE id = d.id;
  PERFORM public.appareil_journaliser(d.id, 'suspension', v_motif, jsonb_build_object('statut_precedent', d.statut),
    d.vehicle_id, NULL, d.site_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.appareil_reactiver(p_appareil uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.appareil_a_gerer(p_appareil);
  v_motif text := public.appareil_exiger_motif(p_motif);
  v_statut text;
BEGIN
  IF d.statut <> 'suspendu' THEN
    RAISE EXCEPTION 'Seul un appareil suspendu se reactive' USING ERRCODE = 'P0001';
  END IF;
  v_statut := CASE WHEN EXISTS (SELECT 1 FROM public.appareils_associations WHERE appareil_id = d.id AND fin IS NULL)
                   THEN 'actif' ELSE 'en_attente' END;
  UPDATE public.iot_devices SET statut = v_statut, motif_statut = v_motif WHERE id = d.id;
  PERFORM public.appareil_journaliser(d.id, 'reactivation', v_motif, jsonb_build_object('statut', v_statut),
    d.vehicle_id, NULL, d.site_id);
END;
$$;

-- Revocation immediate : le hachage du jeton est efface (refus partout),
-- l'association est close, les invitations en attente sont annulees.
CREATE OR REPLACE FUNCTION public.appareil_revoquer(p_appareil uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.appareil_a_gerer(p_appareil);
  v_motif text := public.appareil_exiger_motif(p_motif);
  v_courante public.appareils_associations;
BEGIN
  IF d.statut IN ('revoque', 'remplace') THEN
    RAISE EXCEPTION 'Appareil deja revoque ou remplace' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v_courante FROM public.appareils_associations WHERE appareil_id = d.id AND fin IS NULL FOR UPDATE;
  IF v_courante.id IS NOT NULL THEN
    UPDATE public.appareils_associations SET fin = greatest(now(), debut), motif_fin = 'Revocation : ' || v_motif,
           auteur_fin = auth.uid(), fin_saisie_le = now()
     WHERE id = v_courante.id;
  END IF;
  UPDATE public.appareils_invitations SET annulee_le = now(), annulee_par = auth.uid(), motif_annulation = 'Revocation de l''appareil'
   WHERE appareil_id = d.id AND utilisee_le IS NULL AND annulee_le IS NULL;
  UPDATE public.iot_devices SET statut = 'revoque', motif_statut = v_motif, revoque_le = now(),
         jeton_hash = NULL, vehicle_id = NULL
   WHERE id = d.id;
  PERFORM public.appareil_journaliser(d.id, 'revocation', v_motif,
    jsonb_build_object('statut_precedent', d.statut, 'association_close', v_courante.id), v_courante.vehicle_id, NULL, d.site_id);
END;
$$;

-- Remplacement = transfert trace : l'ancien appareil quitte le camion
-- (statut remplace, jeton efface), le nouveau y est associe a la meme heure.
CREATE OR REPLACE FUNCTION public.appareil_remplacer(p_ancien uuid, p_nouveau uuid, p_motif text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  a public.iot_devices := public.appareil_a_gerer(p_ancien);
  n public.iot_devices := public.appareil_a_gerer(p_nouveau);
  v_motif text := public.appareil_exiger_motif(p_motif);
  v_courante public.appareils_associations;
  v_effet timestamptz := now();
  v_id uuid;
BEGIN
  IF a.id = n.id THEN
    RAISE EXCEPTION 'L''appareil de remplacement doit etre different' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_courante FROM public.appareils_associations WHERE appareil_id = a.id AND fin IS NULL FOR UPDATE;
  IF v_courante.id IS NULL THEN
    RAISE EXCEPTION 'L''appareil remplace doit etre associe a un camion' USING ERRCODE = 'P0001';
  END IF;
  IF n.statut NOT IN ('en_attente', 'actif') OR EXISTS (SELECT 1 FROM public.appareils_associations WHERE appareil_id = n.id AND fin IS NULL) THEN
    RAISE EXCEPTION 'L''appareil de remplacement doit etre en attente ou actif, et libre de tout camion' USING ERRCODE = 'P0001';
  END IF;
  IF n.type_appareil <> a.type_appareil THEN
    RAISE EXCEPTION 'Remplacement par un appareil du meme type seulement' USING ERRCODE = '22023';
  END IF;
  v_effet := greatest(v_effet, v_courante.debut);
  UPDATE public.appareils_associations SET fin = v_effet, motif_fin = 'Remplacement : ' || v_motif,
         auteur_fin = auth.uid(), fin_saisie_le = now()
   WHERE id = v_courante.id;
  UPDATE public.iot_devices SET statut = 'remplace', motif_statut = v_motif, jeton_hash = NULL, vehicle_id = NULL WHERE id = a.id;
  INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif, auteur)
  VALUES (n.id, v_courante.vehicle_id, n.type_appareil, v_effet, 'Remplacement de ' || a.device_id || ' : ' || v_motif, auth.uid())
  RETURNING id INTO v_id;
  UPDATE public.iot_devices x SET vehicle_id = v_courante.vehicle_id, statut = 'actif', motif_statut = v_motif,
         site_id = coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_courante.vehicle_id), x.site_id),
         installation_date = coalesce(x.installation_date, v_effet::date)
   WHERE x.id = n.id;
  PERFORM public.appareil_journaliser(a.id, 'remplacement', v_motif,
    jsonb_build_object('role', 'remplace', 'remplacant', n.id, 'association_close', v_courante.id),
    v_courante.vehicle_id, NULL, a.site_id);
  PERFORM public.appareil_journaliser(n.id, 'remplacement', v_motif,
    jsonb_build_object('role', 'remplacant', 'remplace', a.id, 'association', v_id),
    v_courante.vehicle_id, NULL, n.site_id);
  RETURN v_id;
END;
$$;

-- 8. Note d'information de geolocalisation (D-151) --------------------------------
-- Version en vigueur : settings `geoloc_note_version_en_vigueur` ({"value":
-- "<version>"}) ; sans parametre, toute note signee non annulee est retenue.
CREATE OR REPLACE FUNCTION public.chauffeur_note_geoloc_valide(p_driver uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.notes_information_geoloc n
     WHERE n.driver_id = p_driver AND n.annulee_le IS NULL AND n.signee_le <= current_date
       AND n.version_note = coalesce((SELECT s.value ->> 'value' FROM public.settings s
                                       WHERE s.key = 'geoloc_note_version_en_vigueur'), n.version_note));
$$;

-- Regle d'activation d'une tablette pour un chauffeur (lot 5) : refus sans
-- note signee en vigueur. Sans effet pour un boitier GPS ou un traceur.
CREATE OR REPLACE FUNCTION public.appareil_controler_chauffeur(p_appareil uuid, p_driver uuid)
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_type text;
BEGIN
  SELECT type_appareil INTO v_type FROM public.iot_devices WHERE id = p_appareil;
  IF v_type IS NULL THEN
    RAISE EXCEPTION 'Appareil inconnu' USING ERRCODE = 'P0002';
  END IF;
  IF v_type = 'tablette' AND NOT public.chauffeur_note_geoloc_valide(p_driver) THEN
    RAISE EXCEPTION 'Note d''information de geolocalisation non signee par ce chauffeur (D-151)' USING ERRCODE = 'P0001';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.enregistrer_note_geolocalisation(p_driver uuid, p_version text, p_signee_le date,
  p_piece uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_site uuid; v_id uuid;
BEGIN
  IF NOT (public.is_admin() OR public.has_module_write('drivers')) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les chauffeurs requis' USING ERRCODE = '42501';
  END IF;
  SELECT site_id INTO v_site FROM public.drivers WHERE id = p_driver;
  IF NOT FOUND OR NOT public.site_permis(v_site) THEN
    RAISE EXCEPTION 'Chauffeur introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  IF p_version IS NULL OR length(btrim(p_version)) = 0 THEN
    RAISE EXCEPTION 'Version de la note obligatoire' USING ERRCODE = '22023';
  END IF;
  IF p_signee_le IS NULL OR p_signee_le > current_date THEN
    RAISE EXCEPTION 'Date de signature obligatoire, au plus aujourd''hui' USING ERRCODE = '22023';
  END IF;
  IF p_piece IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.pieces_jointes WHERE id = p_piece) THEN
    RAISE EXCEPTION 'Piece jointe inconnue' USING ERRCODE = 'P0002';
  END IF;
  INSERT INTO public.notes_information_geoloc (driver_id, version_note, signee_le, piece_jointe_id, enregistree_par)
  VALUES (p_driver, btrim(p_version), p_signee_le, p_piece, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.annuler_note_geolocalisation(p_note uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_motif text := public.appareil_exiger_motif(p_motif); v_site uuid;
BEGIN
  IF NOT (public.is_admin() OR public.has_module_write('drivers')) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les chauffeurs requis' USING ERRCODE = '42501';
  END IF;
  SELECT d.site_id INTO v_site FROM public.notes_information_geoloc n JOIN public.drivers d ON d.id = n.driver_id
   WHERE n.id = p_note AND n.annulee_le IS NULL;
  IF NOT FOUND OR NOT public.site_permis(v_site) THEN
    RAISE EXCEPTION 'Note introuvable, deja annulee ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  UPDATE public.notes_information_geoloc SET annulee_le = now(), annulee_par = auth.uid(), motif_annulation = v_motif WHERE id = p_note;
END;
$$;

-- Appareil authentifie de la requete en cours (raccordement lot 4, sync) :
-- jeton lu dans l'en-tete HTTP `X-SIGTB-Jeton` (PostgREST l'expose en
-- minuscules dans `request.headers`), jamais dans le corps. Verifie par son
-- hachage ; NULL si absent, inconnu, expire, ou appareil suspendu, revoque
-- ou remplace. Sans effet de bord (STABLE) : la derniere communication est
-- mise a jour par appareil_authentifier.
CREATE OR REPLACE FUNCTION public.sync_appareil_authentifie()
RETURNS uuid
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_jeton text; v_id uuid;
BEGIN
  BEGIN
    v_jeton := nullif(btrim(current_setting('request.headers', true)::jsonb ->> 'x-sigtb-jeton'), '');
  EXCEPTION WHEN others THEN
    RETURN NULL;
  END;
  IF v_jeton IS NULL OR length(v_jeton) NOT BETWEEN 16 AND 256 THEN
    RETURN NULL;
  END IF;
  SELECT d.id INTO v_id FROM public.iot_devices d
   WHERE d.jeton_hash = public.appareil_hacher(v_jeton)
     AND d.jeton_expire_le > now()
     AND d.statut NOT IN ('suspendu', 'revoque', 'remplace');
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.sync_appareil_authentifie() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.sync_appareil_authentifie() TO anon, authenticated, service_role;

-- 9. Droits d'execution ------------------------------------------------------------
DO $$
DECLARE f text;
BEGIN
  -- Comptes : gestion (droits verifies dans chaque fonction).
  FOREACH f IN ARRAY ARRAY[
    'public.appareil_creer_invitation(text, uuid, text, integer, uuid)',
    'public.appareil_annuler_invitation(uuid, text)',
    'public.appareil_associer(uuid, uuid, text, timestamptz)',
    'public.appareil_dissocier(uuid, text)',
    'public.appareil_suspendre(uuid, text)',
    'public.appareil_reactiver(uuid, text)',
    'public.appareil_revoquer(uuid, text)',
    'public.appareil_remplacer(uuid, uuid, text)',
    'public.enregistrer_note_geolocalisation(uuid, text, date, uuid)',
    'public.annuler_note_geolocalisation(uuid, text)',
    'public.chauffeur_note_geoloc_valide(uuid)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role', f);
  END LOOP;
  -- Appareils (sans session) : le code ou le jeton est l'unique preuve.
  FOREACH f IN ARRAY ARRAY[
    'public.appareil_echanger_invitation(text, text, text, text, text, text)',
    'public.appareil_authentifier(text)',
    'public.appareil_renouveler_jeton(text)',
    'public.appareil_diagnostic(text, numeric, text, text, text)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon, authenticated, service_role', f);
  END LOOP;
  -- Interne.
  REVOKE EXECUTE ON FUNCTION public.appareil_controler_chauffeur(uuid, uuid) FROM PUBLIC, anon, authenticated;
  GRANT EXECUTE ON FUNCTION public.appareil_controler_chauffeur(uuid, uuid) TO service_role;
END $$;
