/*
  Evenements operationnels et declarations terrain (lot 8 du cahier
  directeur, D-159). Specification : docs/SIGTB_EVENT_ENGINE_SPEC.md.

  Existant verifie avant creation : `trip_events` (transitions d'etat d'un
  voyage, D-087), `alerts` (registre des alertes ecrit par
  actualiser_alertes, D-068), `incidents` (registre HSE), `immobilisations`
  (piece de facturation Neemba), `postes_evenements` (main courante du
  poste). Aucun ne porte un fait brut venu du terrain ou du GPS, a qualifier
  avant toute decision : une table unifiee est creee en amont de ces objets,
  sans les modifier.

  1. Catalogue `evenements_types` (type, sources, module de lecture, gravite
     par defaut, qualification requise, declarable par la tablette).
  2. `evenements_operationnels` : fait date (capture et reception), source,
     type, camion, chauffeur, rotation, service, appareil, site, position
     eventuelle, auteur, emetteur et client_id (idempotence D-154), gravite,
     description, statut de qualification, objet metier rattache, levee de la
     condition (arret, perte de communication), reference a la ligne source
     (`source_table`, `source_id`) pour les evenements geographiques du lot
     parallele (20261203100000). Seules la qualification, le rattachement et
     la levee changent ; jamais de suppression. Journal append-only
     `evenements_operationnels_journal`.
  3. Declarations par la tablette (jeton X-SIGTB-Jeton, D-152 ; chauffeur du
     service ouvert a l'heure de capture, D-157) : declarer_evenement_terrain,
     declarer_pause, declarer_arrivee. Aucune operation metier declenchee.
  4. Synchronisation : `sync_operations_autorisees.emetteurs` ; le coeur de
     synchroniser_saisies_mobile (derniere definition :
     20261202100000_synchro_hors_ligne.sql) devient `sync_traiter_lot`, appele
     par synchroniser_saisies_mobile (comptes, inchange) et par
     appareil_synchroniser (jeton d'appareil, sans session).
  5. Photos : type d'objet `evenement_operationnel` (piece_resoudre_objet et
     piece_objet_lisible reprises de 20261130100000_fiches_quatre_gestes.sql),
     depot par l'appareil (`appareil_enregistrer_piece`,
     `appareil_confirmer_piece`), confirmer_piece_jointe reprise de
     20261121200000_pieces_jointes.sql, configurer_stockage_pieces reprise du
     meme fichier (politiques de l'appareil). Taille et types inchanges.
  6. Detection sur les positions qualifiees (positions_gps, D-156) :
     detecter_evenements_gps() (arret prolonge, perte et reprise de
     communication), appelee par la tache du serveur (pg_cron absent).
  7. Qualification : qualifier, rejeter (motif), marquer doublon, rattacher a
     un objet metier ; exploitation (operations_manager) et administrateur,
     perimetre site. Lecture : vue v_evenements_operationnels.

  Additive et idempotente (rejouee deux fois).
*/

-- 1. Catalogue des types ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.evenements_types (
  type text PRIMARY KEY CHECK (type ~ '^[a-z_]{3,40}$'),
  libelle text NOT NULL,
  sources text[] NOT NULL,
  module text NOT NULL,
  gravite_defaut text NOT NULL CHECK (gravite_defaut IN ('information', 'moyenne', 'elevee', 'critique')),
  qualification_requise boolean NOT NULL DEFAULT true,
  declarable_terrain boolean NOT NULL DEFAULT false,
  decision text NOT NULL
);
COMMENT ON TABLE public.evenements_types IS 'D-159 : catalogue des types d''evenements operationnels ; ecrit par migration. Les types geographiques (entree et sortie de zone) sont ajoutes par leur lot.';
ALTER TABLE public.evenements_types ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.evenements_types FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.evenements_types TO authenticated;
GRANT ALL ON public.evenements_types TO service_role;
DROP POLICY IF EXISTS lecture ON public.evenements_types;
CREATE POLICY lecture ON public.evenements_types FOR SELECT TO authenticated USING (auth.uid() IS NOT NULL);

INSERT INTO public.evenements_types (type, libelle, sources, module, gravite_defaut, qualification_requise, declarable_terrain, decision) VALUES
  ('panne', 'Panne declaree', ARRAY['chauffeur'], 'maintenance', 'elevee', true, true, 'D-159'),
  ('accident', 'Accident declare', ARRAY['chauffeur'], 'trips', 'critique', true, true, 'D-159'),
  ('anomalie', 'Anomalie declaree', ARRAY['chauffeur'], 'trips', 'moyenne', true, true, 'D-159'),
  ('probleme_chargement', 'Probleme de chargement', ARRAY['chauffeur'], 'trips', 'moyenne', true, true, 'D-159'),
  ('observation', 'Observation', ARRAY['chauffeur'], 'trips', 'information', true, true, 'D-159'),
  ('pause_debut', 'Debut de pause', ARRAY['chauffeur'], 'trips', 'information', false, true, 'D-159'),
  ('pause_fin', 'Fin de pause', ARRAY['chauffeur'], 'trips', 'information', false, true, 'D-159'),
  ('arrivee_declaree', 'Arrivee declaree', ARRAY['chauffeur'], 'trips', 'information', false, true, 'D-159'),
  ('arret_prolonge', 'Arret prolonge', ARRAY['gps'], 'gps_tracking', 'moyenne', true, false, 'D-159'),
  ('perte_communication', 'Perte de communication', ARRAY['gps'], 'gps_tracking', 'moyenne', true, false, 'D-159'),
  ('reprise_communication', 'Reprise de communication', ARRAY['gps'], 'gps_tracking', 'information', false, false, 'D-159')
ON CONFLICT (type) DO UPDATE SET libelle = EXCLUDED.libelle, sources = EXCLUDED.sources, module = EXCLUDED.module,
  gravite_defaut = EXCLUDED.gravite_defaut, qualification_requise = EXCLUDED.qualification_requise,
  declarable_terrain = EXCLUDED.declarable_terrain, decision = EXCLUDED.decision;

-- 2. Evenements et journal -----------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.evenements_operationnels (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  type text NOT NULL REFERENCES public.evenements_types(type),
  source text NOT NULL CHECK (source IN ('chauffeur', 'gps', 'dispatch', 'voyage', 'maintenance', 'hse', 'georeperage', 'systeme')),
  gravite text NOT NULL CHECK (gravite IN ('information', 'moyenne', 'elevee', 'critique')),
  module text NOT NULL,
  vehicle_id uuid REFERENCES public.vehicles(id),
  driver_id uuid REFERENCES public.drivers(id),
  trip_id uuid REFERENCES public.trips(id),
  service_id uuid REFERENCES public.services_appareil(id),
  appareil_id uuid REFERENCES public.iot_devices(id),
  site_id uuid REFERENCES public.sites(id),
  description text CHECK (description IS NULL OR char_length(description) <= 2000),
  donnees jsonb NOT NULL DEFAULT '{}'::jsonb,
  latitude double precision CHECK (latitude IS NULL OR latitude BETWEEN -90 AND 90),
  longitude double precision CHECK (longitude IS NULL OR longitude BETWEEN -180 AND 180),
  precision_m numeric(9,2) CHECK (precision_m IS NULL OR precision_m >= 0),
  position_capture_le timestamptz,
  capture_le timestamptz,
  recu_le timestamptz NOT NULL DEFAULT now(),
  auteur uuid REFERENCES auth.users(id),
  emetteur text NOT NULL,
  client_id text CHECK (client_id IS NULL OR char_length(client_id) BETWEEN 1 AND 100),
  source_table text,
  source_id text,
  statut text NOT NULL DEFAULT 'a_qualifier' CHECK (statut IN ('a_qualifier', 'qualifie', 'rejete', 'doublon', 'non_requise')),
  motif_rejet text,
  doublon_de uuid REFERENCES public.evenements_operationnels(id),
  commentaire_qualification text,
  qualifie_par uuid REFERENCES auth.users(id),
  qualifie_le timestamptz,
  objet_type text CHECK (objet_type IS NULL OR objet_type IN ('immobilisation', 'incident', 'intervention_loueur', 'voyage', 'fiche', 'alerte')),
  objet_id uuid,
  rattache_par uuid REFERENCES auth.users(id),
  rattache_le timestamptz,
  condition_levee_le timestamptz,
  motif_levee text,
  CHECK ((latitude IS NULL) = (longitude IS NULL)),
  CHECK (latitude IS NULL OR position_capture_le IS NOT NULL),
  CHECK (source <> 'chauffeur' OR capture_le IS NOT NULL),
  CHECK ((source_table IS NULL) = (source_id IS NULL)),
  CHECK (statut <> 'rejete' OR char_length(btrim(coalesce(motif_rejet, ''))) >= 5),
  CHECK (statut <> 'doublon' OR (doublon_de IS NOT NULL AND doublon_de <> id)),
  CHECK ((objet_type IS NULL) = (objet_id IS NULL))
);
COMMENT ON TABLE public.evenements_operationnels IS 'D-159 : faits operationnels dates (declarations terrain, detections GPS, puis georeperage, dispatch, maintenance, HSE), heure de capture et de reception distinctes, a qualifier par une personne ; aucune operation metier automatique. Seules qualification, rattachement et levee de condition changent ; jamais de suppression.';
COMMENT ON COLUMN public.evenements_operationnels.capture_le IS 'Heure du fait fournie par la source (tablette, position) ; NULL si inconnue, jamais remplacee par l''heure de reception.';
COMMENT ON COLUMN public.evenements_operationnels.emetteur IS 'appareil:<id>, compte:<uid> ou systeme ; idempotence (emetteur, client_id) comme D-154.';
COMMENT ON COLUMN public.evenements_operationnels.source_table IS 'Ligne d''origine (positions_gps, presences de zone du lot geographique...) : un evenement par ligne source.';
CREATE UNIQUE INDEX IF NOT EXISTS evenements_operationnels_client_uq ON public.evenements_operationnels (emetteur, client_id) WHERE client_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS evenements_operationnels_source_uq ON public.evenements_operationnels (source_table, source_id, type) WHERE source_table IS NOT NULL;
-- Un seul evenement ouvert par camion et par type de condition durable.
CREATE UNIQUE INDEX IF NOT EXISTS evenements_operationnels_ouvert_uq ON public.evenements_operationnels (vehicle_id, type)
  WHERE condition_levee_le IS NULL AND type IN ('arret_prolonge', 'perte_communication');
CREATE INDEX IF NOT EXISTS evenements_operationnels_vehicule_idx ON public.evenements_operationnels (vehicle_id, capture_le DESC NULLS LAST);
CREATE INDEX IF NOT EXISTS evenements_operationnels_trip_idx ON public.evenements_operationnels (trip_id) WHERE trip_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS evenements_operationnels_type_idx ON public.evenements_operationnels (type, recu_le DESC);
CREATE INDEX IF NOT EXISTS evenements_operationnels_a_qualifier_idx ON public.evenements_operationnels (recu_le DESC) WHERE statut = 'a_qualifier';

CREATE TABLE IF NOT EXISTS public.evenements_operationnels_journal (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  evenement_id uuid NOT NULL REFERENCES public.evenements_operationnels(id),
  action text NOT NULL CHECK (action IN ('creation', 'qualification', 'rejet', 'doublon', 'rattachement', 'condition_levee')),
  avant jsonb,
  apres jsonb,
  motif text,
  auteur uuid REFERENCES auth.users(id),
  le timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.evenements_operationnels_journal IS 'D-159 : journal append-only des evenements operationnels (creation, qualification, rejet, doublon, rattachement, levee).';
CREATE INDEX IF NOT EXISTS evenements_operationnels_journal_idx ON public.evenements_operationnels_journal (evenement_id, le);

CREATE OR REPLACE FUNCTION public.evenements_journal_immuable()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RAISE EXCEPTION 'Journal des evenements immuable : aucune modification ni suppression' USING ERRCODE = '42501';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.evenements_journal_immuable() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS evenements_journal_immuable ON public.evenements_operationnels_journal;
CREATE TRIGGER evenements_journal_immuable BEFORE UPDATE OR DELETE ON public.evenements_operationnels_journal
  FOR EACH ROW EXECUTE FUNCTION public.evenements_journal_immuable();
DROP TRIGGER IF EXISTS evenements_journal_immuable_vidage ON public.evenements_operationnels_journal;
CREATE TRIGGER evenements_journal_immuable_vidage BEFORE TRUNCATE ON public.evenements_operationnels_journal
  FOR EACH STATEMENT EXECUTE FUNCTION public.evenements_journal_immuable();

-- Garde : seules la qualification, le rattachement (une fois) et la levee
-- (une fois) changent ; rejete et doublon sont definitifs ; aucune suppression.
CREATE OR REPLACE FUNCTION public.evenements_garde()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_mobiles constant text[] := ARRAY['statut', 'motif_rejet', 'doublon_de', 'commentaire_qualification', 'qualifie_par',
    'qualifie_le', 'gravite', 'objet_type', 'objet_id', 'rattache_par', 'rattache_le', 'condition_levee_le', 'motif_levee'];
BEGIN
  IF TG_OP IN ('DELETE', 'TRUNCATE') THEN
    RAISE EXCEPTION 'Un evenement operationnel ne se supprime pas : rejet motive ou doublon' USING ERRCODE = '42501';
  END IF;
  IF (to_jsonb(NEW) - v_mobiles) IS DISTINCT FROM (to_jsonb(OLD) - v_mobiles) THEN
    RAISE EXCEPTION 'Evenement immuable : seules la qualification, le rattachement et la levee sont admis' USING ERRCODE = '42501';
  END IF;
  IF OLD.statut IN ('rejete', 'doublon') AND NEW.statut IS DISTINCT FROM OLD.statut THEN
    RAISE EXCEPTION 'Evenement deja % : decision definitive', OLD.statut USING ERRCODE = '42501';
  END IF;
  IF OLD.objet_id IS NOT NULL AND (NEW.objet_type, NEW.objet_id) IS DISTINCT FROM (OLD.objet_type, OLD.objet_id) THEN
    RAISE EXCEPTION 'Evenement deja rattache a un objet metier' USING ERRCODE = '42501';
  END IF;
  IF OLD.condition_levee_le IS NOT NULL AND NEW.condition_levee_le IS DISTINCT FROM OLD.condition_levee_le THEN
    RAISE EXCEPTION 'Condition deja levee' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.evenements_garde() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS evenements_garde ON public.evenements_operationnels;
CREATE TRIGGER evenements_garde BEFORE UPDATE OR DELETE ON public.evenements_operationnels
  FOR EACH ROW EXECUTE FUNCTION public.evenements_garde();
DROP TRIGGER IF EXISTS evenements_garde_vidage ON public.evenements_operationnels;
CREATE TRIGGER evenements_garde_vidage BEFORE TRUNCATE ON public.evenements_operationnels
  FOR EACH STATEMENT EXECUTE FUNCTION public.evenements_garde();

-- 3. Droits de lecture ---------------------------------------------------------------
-- Types GPS : regle D-151 (positions_lisibles) ; autres : exploitation
-- (trips) ou module du type ; toujours le perimetre site et camion.
CREATE OR REPLACE FUNCTION public.evenement_lisible(p_module text, p_site uuid, p_vehicle uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT (CASE WHEN p_module = 'gps_tracking' THEN public.positions_lisibles()
               ELSE public.is_admin() OR public.has_module_view('trips') OR public.has_module_view(p_module) END)
     AND public.site_permis(p_site)
     AND (p_vehicle IS NULL OR public.vehicule_permis(p_vehicle));
$$;
REVOKE EXECUTE ON FUNCTION public.evenement_lisible(text, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.evenement_lisible(text, uuid, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.evenement_id_lisible(p_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (SELECT 1 FROM public.evenements_operationnels e
                  WHERE e.id = p_id AND public.evenement_lisible(e.module, e.site_id, e.vehicle_id));
$$;
REVOKE EXECUTE ON FUNCTION public.evenement_id_lisible(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.evenement_id_lisible(uuid) TO authenticated, service_role;

ALTER TABLE public.evenements_operationnels ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.evenements_operationnels_journal ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.evenements_operationnels, public.evenements_operationnels_journal FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.evenements_operationnels, public.evenements_operationnels_journal TO service_role;
-- Table : lecture par la vue seulement (positions masquees hors D-151) ;
-- la politique borne neanmoins toute lecture directe future.
DROP POLICY IF EXISTS lecture ON public.evenements_operationnels;
CREATE POLICY lecture ON public.evenements_operationnels FOR SELECT TO authenticated
  USING (public.evenement_lisible(module, site_id, vehicle_id));
GRANT SELECT ON public.evenements_operationnels_journal TO authenticated;
DROP POLICY IF EXISTS lecture ON public.evenements_operationnels_journal;
CREATE POLICY lecture ON public.evenements_operationnels_journal FOR SELECT TO authenticated
  USING (public.evenement_id_lisible(evenement_id));

-- Vue de lecture : filtre de perimetre evalue avant les conditions de
-- l'appelant (security_barrier, precedent v_journal_connexions) ; position
-- visible seulement pour les lecteurs des positions (D-151).
CREATE OR REPLACE VIEW public.v_evenements_operationnels WITH (security_barrier = true) AS
SELECT e.id, e.type, t.libelle AS type_libelle, e.source, e.gravite, e.module, e.statut,
       e.vehicle_id, v.registration AS immatriculation, e.driver_id, dr.name AS chauffeur_nom,
       e.trip_id, tr.reference AS trip_reference, e.service_id, e.appareil_id, a.device_id AS appareil_identifiant,
       e.site_id, si.name AS site_nom, e.description, e.donnees,
       CASE WHEN public.positions_lisibles() THEN e.latitude END AS latitude,
       CASE WHEN public.positions_lisibles() THEN e.longitude END AS longitude,
       CASE WHEN public.positions_lisibles() THEN e.precision_m END AS precision_m,
       CASE WHEN public.positions_lisibles() THEN e.position_capture_le END AS position_capture_le,
       (e.latitude IS NOT NULL) AS position_fournie,
       e.capture_le, e.recu_le, e.auteur, e.client_id, e.source_table, e.source_id,
       e.motif_rejet, e.doublon_de, e.commentaire_qualification, e.qualifie_par, e.qualifie_le,
       e.objet_type, e.objet_id, e.rattache_par, e.rattache_le, e.condition_levee_le, e.motif_levee,
       (SELECT count(*) FROM public.pieces_jointes pj
         WHERE pj.objet_type = 'evenement_operationnel' AND pj.objet_id = e.id AND pj.statut = 'deposee' AND pj.annule_le IS NULL)::int AS nb_pieces
  FROM public.evenements_operationnels e
  JOIN public.evenements_types t ON t.type = e.type
  LEFT JOIN public.vehicles v ON v.id = e.vehicle_id
  LEFT JOIN public.drivers dr ON dr.id = e.driver_id
  LEFT JOIN public.trips tr ON tr.id = e.trip_id
  LEFT JOIN public.iot_devices a ON a.id = e.appareil_id
  LEFT JOIN public.sites si ON si.id = e.site_id
 WHERE public.evenement_lisible(e.module, e.site_id, e.vehicle_id);
COMMENT ON VIEW public.v_evenements_operationnels IS 'D-159 : evenements operationnels lisibles (module du type, D-151 pour les types GPS, perimetre site et camion) ; position masquee hors lecteurs des positions.';
REVOKE ALL ON public.v_evenements_operationnels FROM PUBLIC, anon;
GRANT SELECT ON public.v_evenements_operationnels TO authenticated, service_role;

-- Ecriture interne d'un evenement et de sa ligne de journal (creation).
CREATE OR REPLACE FUNCTION public.evenement_journaliser(p_evenement uuid, p_action text, p_avant jsonb, p_apres jsonb, p_motif text)
RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  INSERT INTO public.evenements_operationnels_journal (evenement_id, action, avant, apres, motif, auteur)
  VALUES (p_evenement, p_action, p_avant, p_apres, p_motif, auth.uid());
$$;
REVOKE EXECUTE ON FUNCTION public.evenement_journaliser(uuid, text, jsonb, jsonb, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.evenement_journaliser(uuid, text, jsonb, jsonb, text) TO service_role;

-- 4. Declarations depuis la tablette ---------------------------------------------------
-- Jeton X-SIGTB-Jeton (appareil actif) ; camion = association a l'heure de
-- capture ; chauffeur = service ouvert a l'heure de capture (D-157). Un
-- chauffeur ou un voyage declare incoherent est conserve dans `donnees`,
-- jamais substitue. Idempotence (appareil, client_id). Aucune operation
-- metier : l'evenement attend sa qualification.
CREATE OR REPLACE FUNCTION public.declarer_evenement_terrain(
  p_client_id uuid, p_type text, p_capture_le timestamptz,
  p_description text DEFAULT NULL, p_phase text DEFAULT NULL, p_gravite text DEFAULT NULL,
  p_latitude double precision DEFAULT NULL, p_longitude double precision DEFAULT NULL, p_precision_m numeric DEFAULT NULL,
  p_position_capture_le timestamptz DEFAULT NULL, p_trip_id uuid DEFAULT NULL, p_driver_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_type text; t public.evenements_types; v_emetteur text; v_id uuid; v_camion uuid; v_site uuid;
  s public.services_appareil; v_trip uuid; v_donnees jsonb := '{}'::jsonb; v_incoherences text[] := '{}';
  v_desc text := nullif(btrim(coalesce(p_description, '')), ''); v_gravite text := nullif(lower(btrim(coalesce(p_gravite, ''))), '');
BEGIN
  IF p_client_id IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : client_id requis' USING ERRCODE = '22023';
  END IF;
  v_emetteur := 'appareil:' || d.id::text;
  SELECT e.id INTO v_id FROM public.evenements_operationnels e WHERE e.emetteur = v_emetteur AND e.client_id = p_client_id::text;
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;

  v_type := lower(btrim(coalesce(p_type, '')));
  IF v_type = 'pause' THEN
    IF p_phase IS NULL OR lower(p_phase) NOT IN ('debut', 'fin') THEN
      RAISE EXCEPTION 'parametre_manquant : phase debut ou fin requise pour une pause' USING ERRCODE = '22023';
    END IF;
    v_type := 'pause_' || lower(p_phase);
  ELSIF p_phase IS NOT NULL THEN
    RAISE EXCEPTION 'corps_invalide : phase reservee a la pause' USING ERRCODE = '22023';
  ELSIF v_type = 'arrivee' THEN
    v_type := 'arrivee_declaree';
  ELSIF v_type NOT IN ('panne', 'accident', 'anomalie', 'probleme_chargement', 'observation') THEN
    RAISE EXCEPTION 'corps_invalide : type de declaration inconnu (%)', p_type USING ERRCODE = '22023';
  END IF;
  SELECT * INTO t FROM public.evenements_types WHERE type = v_type AND declarable_terrain;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'corps_invalide : type non declarable (%)', v_type USING ERRCODE = '22023';
  END IF;
  IF p_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture requise' USING ERRCODE = '22023';
  END IF;
  IF p_capture_le > now() + make_interval(secs => public.gps_parametre('gps_tolerance_futur_secondes', 120)) THEN
    RAISE EXCEPTION 'corps_invalide : heure de capture dans le futur' USING ERRCODE = '22023';
  END IF;
  IF v_gravite IS NOT NULL AND v_gravite NOT IN ('information', 'moyenne', 'elevee', 'critique') THEN
    RAISE EXCEPTION 'corps_invalide : gravite inconnue (%)', p_gravite USING ERRCODE = '22023';
  END IF;
  IF v_desc IS NOT NULL AND char_length(v_desc) > 2000 THEN
    RAISE EXCEPTION 'corps_invalide : description de 2000 caracteres au plus' USING ERRCODE = '22023';
  END IF;
  IF v_type IN ('observation', 'anomalie') AND v_desc IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : description requise pour une %', v_type USING ERRCODE = '22023';
  END IF;
  IF (p_latitude IS NULL) <> (p_longitude IS NULL) OR abs(p_latitude) > 90 OR abs(p_longitude) > 180 THEN
    RAISE EXCEPTION 'coordonnees_invalides : latitude et longitude ensemble, dans leurs bornes' USING ERRCODE = '22023';
  END IF;
  IF p_latitude IS NOT NULL AND p_position_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture de la position requise avec la position' USING ERRCODE = '22023';
  END IF;
  IF p_precision_m IS NOT NULL AND p_precision_m < 0 THEN
    RAISE EXCEPTION 'corps_invalide : precision negative' USING ERRCODE = '22023';
  END IF;

  v_camion := public.gps_camion_a(d.id, p_capture_le);
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion a l''heure de capture' USING ERRCODE = 'P0001';
  END IF;
  SELECT site_id INTO v_site FROM public.vehicles WHERE id = v_camion;
  s := public.gps_service_appareil_a(d.id, p_capture_le);
  IF p_driver_id IS NOT NULL AND p_driver_id IS DISTINCT FROM s.driver_id THEN
    v_donnees := v_donnees || jsonb_build_object('chauffeur_declare', p_driver_id);
    v_incoherences := array_append(v_incoherences, CASE WHEN s.id IS NULL THEN 'aucun_service_a_la_capture' ELSE 'chauffeur_different_du_service' END);
  END IF;
  IF p_trip_id IS NOT NULL THEN
    SELECT tr.id INTO v_trip FROM public.trips tr WHERE tr.id = p_trip_id AND tr.vehicle_id = v_camion;
    IF v_trip IS NULL THEN
      v_donnees := v_donnees || jsonb_build_object('voyage_declare', p_trip_id);
      v_incoherences := array_append(v_incoherences, 'voyage_hors_camion');
    END IF;
  END IF;
  IF p_phase IS NOT NULL THEN v_donnees := v_donnees || jsonb_build_object('phase', lower(p_phase)); END IF;
  IF v_gravite IS NOT NULL THEN v_donnees := v_donnees || jsonb_build_object('gravite_proposee', v_gravite); END IF;
  IF cardinality(v_incoherences) > 0 THEN v_donnees := v_donnees || jsonb_build_object('incoherences', to_jsonb(v_incoherences)); END IF;

  INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, trip_id, service_id, appareil_id,
    site_id, description, donnees, latitude, longitude, precision_m, position_capture_le, capture_le, auteur, emetteur, client_id, statut)
  VALUES (v_type, 'chauffeur', coalesce(v_gravite, t.gravite_defaut), t.module, v_camion, s.driver_id, v_trip, s.id, d.id,
    v_site, v_desc, v_donnees, p_latitude, p_longitude, p_precision_m,
    CASE WHEN p_latitude IS NOT NULL THEN p_position_capture_le END, p_capture_le, auth.uid(), v_emetteur, p_client_id::text,
    CASE WHEN t.qualification_requise THEN 'a_qualifier' ELSE 'non_requise' END)
  ON CONFLICT (emetteur, client_id) WHERE client_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    SELECT e.id INTO v_id FROM public.evenements_operationnels e WHERE e.emetteur = v_emetteur AND e.client_id = p_client_id::text;
    RETURN v_id;
  END IF;
  PERFORM public.evenement_journaliser(v_id, 'creation', NULL,
    jsonb_build_object('type', v_type, 'source', 'chauffeur', 'appareil_id', d.id, 'vehicle_id', v_camion, 'capture_le', p_capture_le), NULL);
  UPDATE public.iot_devices SET derniere_communication = now() WHERE id = d.id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.declarer_pause(
  p_client_id uuid, p_phase text, p_capture_le timestamptz, p_description text DEFAULT NULL,
  p_latitude double precision DEFAULT NULL, p_longitude double precision DEFAULT NULL, p_precision_m numeric DEFAULT NULL,
  p_position_capture_le timestamptz DEFAULT NULL, p_trip_id uuid DEFAULT NULL, p_driver_id uuid DEFAULT NULL)
RETURNS uuid LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  SELECT public.declarer_evenement_terrain(p_client_id, 'pause', p_capture_le, p_description, coalesce(p_phase, ''), NULL,
    p_latitude, p_longitude, p_precision_m, p_position_capture_le, p_trip_id, p_driver_id);
$$;

CREATE OR REPLACE FUNCTION public.declarer_arrivee(
  p_client_id uuid, p_capture_le timestamptz, p_description text DEFAULT NULL,
  p_latitude double precision DEFAULT NULL, p_longitude double precision DEFAULT NULL, p_precision_m numeric DEFAULT NULL,
  p_position_capture_le timestamptz DEFAULT NULL, p_trip_id uuid DEFAULT NULL, p_driver_id uuid DEFAULT NULL)
RETURNS uuid LANGUAGE sql SECURITY DEFINER SET search_path = '' AS $$
  SELECT public.declarer_evenement_terrain(p_client_id, 'arrivee', p_capture_le, p_description, NULL, NULL,
    p_latitude, p_longitude, p_precision_m, p_position_capture_le, p_trip_id, p_driver_id);
$$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.declarer_evenement_terrain(uuid, text, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)',
    'public.declarer_pause(uuid, text, timestamptz, text, double precision, double precision, numeric, timestamptz, uuid, uuid)',
    'public.declarer_arrivee(uuid, timestamptz, text, double precision, double precision, numeric, timestamptz, uuid, uuid)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon, authenticated, service_role', f);
  END LOOP;
END $$;

-- 5. Synchronisation hors ligne (D-154) -------------------------------------------------
ALTER TABLE public.sync_operations_autorisees ADD COLUMN IF NOT EXISTS emetteurs text[] NOT NULL DEFAULT ARRAY['compte'];
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'sync_operations_autorisees_emetteurs_check') THEN
    ALTER TABLE public.sync_operations_autorisees ADD CONSTRAINT sync_operations_autorisees_emetteurs_check
      CHECK (cardinality(emetteurs) > 0 AND emetteurs <@ ARRAY['compte', 'appareil']);
  END IF;
END $$;
COMMENT ON COLUMN public.sync_operations_autorisees.emetteurs IS 'D-159 : compte (synchroniser_saisies_mobile, session) et/ou appareil (appareil_synchroniser, jeton X-SIGTB-Jeton).';

INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision, emetteurs) VALUES
  ('declarer_evenement_terrain', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Declaration terrain de la tablette (panne, accident, pause, anomalie, arrivee, probleme de chargement, observation) : evenement a qualifier', 'D-159', ARRAY['appareil', 'compte']),
  ('declarer_pause', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Debut ou fin de pause (phase) declare par la tablette', 'D-159', ARRAY['appareil', 'compte']),
  ('declarer_arrivee', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Arrivee declaree par la tablette : indice dans le voyage, pas une transition', 'D-159', ARRAY['appareil', 'compte'])
ON CONFLICT (fonction) DO UPDATE SET famille = EXCLUDED.famille, regle_conflit = EXCLUDED.regle_conflit,
  codes_conflit = EXCLUDED.codes_conflit, description = EXCLUDED.description, decision = EXCLUDED.decision, emetteurs = EXCLUDED.emetteurs;

-- Suivi : une operation d'appareil sans session n'a pas d'auteur.
ALTER TABLE public.sync_mobile_operations ALTER COLUMN auteur DROP NOT NULL;
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'sync_mobile_operations_emetteur_check') THEN
    ALTER TABLE public.sync_mobile_operations ADD CONSTRAINT sync_mobile_operations_emetteur_check
      CHECK (auteur IS NOT NULL OR appareil_id IS NOT NULL);
  END IF;
END $$;

-- Coeur du traitement d'un lot, repris de synchroniser_saisies_mobile
-- (20261202100000) : identique, plus le controle de l'emetteur autorise par
-- operation (p_mode 'compte' ou 'appareil').
CREATE OR REPLACE FUNCTION public.sync_traiter_lot(p_operations jsonb, p_mode text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  op jsonb; v_rang bigint; v_client text; v_fonction text; v_args jsonb; v_fiche uuid;
  v_appareil uuid; v_emetteur text; v_regle public.sync_operations_autorisees;
  v_prev public.sync_mobile_operations; v_accuse text; v_res jsonb; v_motif text; v_code text;
  v_capture timestamptz; v_archiver boolean; v_reessayable boolean; v_sorties jsonb := '[]'::jsonb;
BEGIN
  IF p_mode NOT IN ('compte', 'appareil') THEN
    RAISE EXCEPTION 'Mode de synchronisation inconnu' USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(coalesce(p_operations, '[]'::jsonb)) <> 'array' THEN
    RAISE EXCEPTION 'Le lot doit etre un tableau JSON' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(coalesce(p_operations, '[]'::jsonb)) > 200 THEN
    RAISE EXCEPTION 'Lot trop grand : 200 operations au plus' USING ERRCODE = '22023';
  END IF;

  v_appareil := public.sync_appareil_authentifie();
  IF p_mode = 'appareil' AND v_appareil IS NULL THEN
    RAISE EXCEPTION 'jeton_invalide : en-tete X-SIGTB-Jeton absent, inconnu, expire ou revoque' USING ERRCODE = '28000';
  END IF;
  IF v_appareil IS NULL AND auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Compte actif requis' USING ERRCODE = '42501';
  END IF;
  v_emetteur := CASE WHEN v_appareil IS NOT NULL THEN 'appareil:' || v_appareil::text
                     ELSE 'auteur:' || auth.uid()::text END;

  FOR op, v_rang IN
    SELECT t.e, t.n FROM jsonb_array_elements(coalesce(p_operations, '[]'::jsonb)) WITH ORDINALITY AS t(e, n)
  LOOP
    v_res := NULL; v_motif := NULL; v_code := NULL; v_archiver := true; v_reessayable := false;
    v_fiche := NULL; v_capture := NULL; v_regle := NULL; v_accuse := NULL;
    v_client := CASE WHEN jsonb_typeof(op) = 'object' THEN nullif(btrim(coalesce(op ->> 'client_id', '')), '') END;
    v_fonction := CASE WHEN jsonb_typeof(op) = 'object' THEN nullif(btrim(coalesce(op ->> 'fonction', '')), '') END;

    IF v_client IS NULL OR v_fonction IS NULL OR length(v_client) > 100 THEN
      v_sorties := v_sorties || jsonb_build_object('rang', v_rang,
        'client_id', CASE WHEN jsonb_typeof(op) = 'object' THEN op ->> 'client_id' END,
        'accuse', 'refuse', 'statut', 'refuse', 'code', 'operation_invalide', 'reessayable', false,
        'motif', 'client_id (100 caracteres au plus) et fonction requis');
      CONTINUE;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.sync.' || v_client, 0));

    SELECT * INTO v_prev FROM public.sync_mobile_operations s
     WHERE s.emetteur = v_emetteur AND s.client_id = v_client;
    IF FOUND THEN
      v_sorties := v_sorties || jsonb_build_object('rang', v_rang, 'client_id', v_client,
        'fonction', v_prev.fonction, 'accuse', 'deja_recu', 'statut', 'deja_recu',
        'statut_origine', CASE v_prev.statut WHEN 'ok' THEN 'accepte' WHEN 'erreur' THEN 'refuse' ELSE v_prev.statut END,
        'resultat', v_prev.resultat, 'motif', v_prev.motif, 'recu_le', v_prev.recu_le, 'reessayable', false);
      CONTINUE;
    END IF;

    BEGIN
      v_capture := (op ->> 'capture_le')::timestamptz;
    EXCEPTION WHEN OTHERS THEN v_capture := NULL;
    END;

    IF EXISTS (SELECT 1 FROM public.sync_mobile_operations s
                WHERE s.client_id = v_client AND s.emetteur <> v_emetteur) THEN
      v_accuse := 'refuse';
      v_code := 'client_id_conflit';
      v_motif := 'client_id deja utilise par un autre auteur ou appareil : generer un nouvel identifiant';
    ELSE
      SELECT * INTO v_regle FROM public.sync_operations_autorisees o WHERE o.fonction = v_fonction AND o.actif;
      IF NOT FOUND OR NOT (p_mode = ANY (v_regle.emetteurs)) THEN
        v_accuse := 'refuse';
        v_code := 'operation_interdite';
        v_motif := CASE WHEN v_regle.fonction IS NULL THEN 'Operation hors liste blanche de synchronisation : ' || v_fonction
                        ELSE 'Operation non autorisee pour cet emetteur (' || p_mode || ') : ' || v_fonction END;
        v_regle := NULL;
      ELSE
        IF op ? 'args' THEN
          v_args := op -> 'args';
        ELSE
          SELECT coalesce(jsonb_object_agg('p_' || x.k, x.v), '{}'::jsonb) INTO v_args
            FROM jsonb_each(CASE WHEN jsonb_typeof(op -> 'params') = 'object' THEN op -> 'params' ELSE '{}'::jsonb END) AS x(k, v);
          IF op ? 'fiche_id' THEN v_args := v_args || jsonb_build_object('p_fiche_id', op -> 'fiche_id'); END IF;
        END IF;
        IF jsonb_typeof(v_args) = 'object' THEN
          v_fiche := CASE WHEN coalesce(v_args ->> 'p_fiche_id', v_args ->> 'p_id', '')
                               ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                          THEN coalesce(v_args ->> 'p_fiche_id', v_args ->> 'p_id')::uuid END;
        END IF;
        BEGIN
          v_res := public.sync_executer_operation(v_fonction, v_args);
          v_accuse := 'accepte';
        EXCEPTION WHEN OTHERS THEN
          v_code := SQLSTATE;
          v_res := jsonb_build_object('code', SQLSTATE, 'message', SQLERRM);
          IF v_code IN ('40P01', '55P03', '57014') OR left(v_code, 2) IN ('08', '53') THEN
            v_accuse := 'refuse'; v_archiver := false; v_reessayable := true;
            v_motif := 'Erreur temporaire du serveur, renvoyer plus tard : ' || SQLERRM;
          ELSIF v_code = ANY (v_regle.codes_conflit) THEN
            IF v_regle.regle_conflit = 'arbitrage' THEN
              v_accuse := 'a_arbitrer';
              v_motif := 'Conflit a arbitrer par une personne : ' || SQLERRM;
            ELSE
              v_accuse := 'refuse';
              v_motif := 'Conflit, la version du serveur est conservee : ' || SQLERRM;
            END IF;
          ELSE
            v_accuse := 'refuse';
            v_motif := SQLERRM;
          END IF;
        END;
      END IF;
    END IF;

    IF v_archiver THEN
      INSERT INTO public.sync_mobile_operations
        (client_id, fonction, fiche_id, auteur, appareil_id, statut, resultat, motif, regle_conflit, capture_le)
      VALUES (v_client, v_fonction, v_fiche, auth.uid(), v_appareil, v_accuse,
              coalesce(v_res, jsonb_build_object('code', v_code, 'message', v_motif)),
              v_motif, v_regle.regle_conflit, v_capture)
      ON CONFLICT (emetteur, client_id) DO NOTHING;
    END IF;

    v_sorties := v_sorties || jsonb_build_object('rang', v_rang, 'client_id', v_client, 'fonction', v_fonction,
      'accuse', v_accuse, 'statut', v_accuse, 'code', v_code, 'motif', v_motif, 'resultat', v_res,
      'reessayable', v_reessayable, 'regle_conflit', v_regle.regle_conflit);
  END LOOP;

  RETURN v_sorties;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.sync_traiter_lot(jsonb, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sync_traiter_lot(jsonb, text) TO service_role;

-- Porte des comptes : signature, droits et comportement inchanges.
CREATE OR REPLACE FUNCTION public.synchroniser_saisies_mobile(p_operations jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = auth.uid() AND pr.status = 'active') THEN
    RAISE EXCEPTION 'Compte actif requis' USING ERRCODE = '42501';
  END IF;
  RETURN public.sync_traiter_lot(p_operations, 'compte');
END;
$$;
REVOKE EXECUTE ON FUNCTION public.synchroniser_saisies_mobile(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.synchroniser_saisies_mobile(jsonb) TO authenticated, service_role;

-- Porte de l'appareil (tablette sans session, D-157) : jeton obligatoire,
-- operations dont `emetteurs` contient 'appareil' seulement.
CREATE OR REPLACE FUNCTION public.appareil_synchroniser(p_operations jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.gps_appareil_requete();
  RETURN public.sync_traiter_lot(p_operations, 'appareil');
END;
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_synchroniser(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.appareil_synchroniser(jsonb) TO anon, authenticated, service_role;
COMMENT ON FUNCTION public.appareil_synchroniser(jsonb) IS
  'D-159 : porte de synchronisation de la tablette (jeton X-SIGTB-Jeton, sans session) ; meme accuse que synchroniser_saisies_mobile.';

-- 6. Photos des evenements (D-083) --------------------------------------------------------
ALTER TABLE public.pieces_jointes ADD COLUMN IF NOT EXISTS appareil_id uuid REFERENCES public.iot_devices(id);
ALTER TABLE public.pieces_jointes ALTER COLUMN depose_par DROP NOT NULL;
DO $$
DECLARE c record;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'pieces_jointes_deposant_check') THEN
    ALTER TABLE public.pieces_jointes ADD CONSTRAINT pieces_jointes_deposant_check CHECK (depose_par IS NOT NULL OR appareil_id IS NOT NULL);
  END IF;
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.pieces_jointes'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) LIKE '%objet_type%' LOOP
    EXECUTE format('ALTER TABLE public.pieces_jointes DROP CONSTRAINT %I', c.conname);
  END LOOP;
END $$;
ALTER TABLE public.pieces_jointes ADD CONSTRAINT pieces_jointes_objet_type_check
  CHECK (objet_type IN ('voyage', 'ticket_pesee_cbg', 'releve_compteur', 'releve_cbg',
                        'livraison_carburant_cbg', 'document',
                        'pneu', 'pneu_inspection', 'pneu_intervention', 'cachet', 'fiche', 'evenement_operationnel'));
COMMENT ON COLUMN public.pieces_jointes.appareil_id IS 'D-159 : appareil deposant (photo d''un evenement par la tablette, sans session) ; depose_par est alors NULL.';

-- piece_resoudre_objet : reprise de 20261130100000, type evenement_operationnel ajoute.
CREATE OR REPLACE FUNCTION public.piece_resoudre_objet(
  p_objet_type text, p_objet_id uuid,
  OUT trouve boolean, OUT module text, OUT site_id uuid, OUT permis boolean
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_dep uuid; v_arr uuid; v_tire_ligne public.tires; v_veh uuid;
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
  END IF;
  permis := coalesce(permis, false);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) TO service_role;

-- piece_objet_lisible : reprise de 20261130100000, type evenement_operationnel ajoute.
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
  END IF;
  RETURN false;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) TO authenticated, service_role;

-- Verification du fichier stocke et passage a « deposee » (interne),
-- extrait de confirmer_piece_jointe (20261121200000).
CREATE OR REPLACE FUNCTION public.piece_confirmer_depot(p_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE pj public.pieces_jointes%ROWTYPE; v_meta jsonb;
BEGIN
  SELECT * INTO pj FROM public.pieces_jointes WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Piece jointe introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF pj.annule_le IS NOT NULL THEN
    RAISE EXCEPTION 'Piece jointe annulee' USING ERRCODE = '22023';
  END IF;
  IF pj.statut = 'deposee' THEN
    RETURN 'deposee';
  END IF;
  IF to_regclass('storage.objects') IS NULL THEN
    RAISE EXCEPTION 'Stockage des fichiers non installe sur ce serveur' USING ERRCODE = '55000';
  END IF;
  EXECUTE 'SELECT metadata FROM storage.objects WHERE bucket_id = $1 AND name = $2'
    INTO v_meta USING 'pieces', pj.chemin;
  IF v_meta IS NULL THEN
    RAISE EXCEPTION 'Fichier non recu par le stockage' USING ERRCODE = '22023';
  END IF;
  IF (v_meta->>'size') IS NULL OR (v_meta->>'size')::bigint <> pj.taille THEN
    RAISE EXCEPTION 'Taille du fichier stocke (%) differente de la taille declaree (%) : annulez la piece', v_meta->>'size', pj.taille USING ERRCODE = '22023';
  END IF;
  IF lower(coalesce(v_meta->>'mimetype', '')) <> pj.type_mime THEN
    RAISE EXCEPTION 'Type du fichier stocke (%) different du type declare (%) : annulez la piece', v_meta->>'mimetype', pj.type_mime USING ERRCODE = '22023';
  END IF;
  UPDATE public.pieces_jointes SET statut = 'deposee', confirme_le = now() WHERE id = p_id;
  RETURN 'deposee';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_confirmer_depot(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.piece_confirmer_depot(uuid) TO service_role;

-- confirmer_piece_jointe : reprise de 20261121200000 (meme comportement pour
-- les comptes : deposant seulement), verification deleguee.
CREATE OR REPLACE FUNCTION public.confirmer_piece_jointe(p_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (SELECT 1 FROM public.pieces_jointes pj WHERE pj.id = p_id AND pj.depose_par = auth.uid()) THEN
    RAISE EXCEPTION 'Piece jointe introuvable' USING ERRCODE = 'P0002';
  END IF;
  RETURN public.piece_confirmer_depot(p_id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.confirmer_piece_jointe(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.confirmer_piece_jointe(uuid) TO authenticated;

-- Depot par la tablette : evenement emis par cet appareil, sur le camion
-- auquel il est associe ; 3 photos au plus par evenement ; types et taille
-- de D-083 inchanges. Un meme fichier (empreinte) renvoie la piece existante
-- (reprise apres coupure).
CREATE OR REPLACE FUNCTION public.appareil_enregistrer_piece(p_evenement_id uuid, p_nom text, p_type_mime text,
  p_taille bigint, p_sha256 text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  e public.evenements_operationnels; pj public.pieces_jointes;
  v_id uuid := gen_random_uuid();
  v_nom text := btrim(coalesce(p_nom, ''));
  v_type text := lower(btrim(coalesce(p_type_mime, '')));
  v_sha text := nullif(lower(btrim(coalesce(p_sha256, ''))), '');
  v_ext text; v_extensions text[]; v_chemin text;
BEGIN
  SELECT * INTO e FROM public.evenements_operationnels WHERE id = p_evenement_id FOR UPDATE;
  IF NOT FOUND OR e.appareil_id IS DISTINCT FROM d.id
     OR e.vehicle_id IS DISTINCT FROM public.gps_camion_a(d.id, now()) THEN
    RAISE EXCEPTION 'ressource_inconnue : evenement introuvable pour cet appareil' USING ERRCODE = 'P0002';
  END IF;
  IF char_length(v_nom) NOT BETWEEN 1 AND 200 OR v_nom ~ '[/\\[:cntrl:]]' THEN
    RAISE EXCEPTION 'Nom de fichier invalide (1 a 200 caracteres, sans barre oblique ni caractere de controle)' USING ERRCODE = '22023';
  END IF;
  v_ext := lower(substring(v_nom FROM '\.([A-Za-z0-9]+)$'));
  SELECT t.extensions INTO v_extensions FROM public.pieces_types_autorises('evenement_operationnel') t WHERE t.type_mime = v_type;
  IF v_extensions IS NULL THEN
    RAISE EXCEPTION 'Type de fichier non autorise pour cette piece : %', v_type USING ERRCODE = '22023';
  END IF;
  IF v_ext IS NULL OR NOT v_ext = ANY (v_extensions) THEN
    RAISE EXCEPTION 'Extension du fichier incoherente avec son type (% attendu)', array_to_string(v_extensions, ' ou ') USING ERRCODE = '22023';
  END IF;
  IF p_taille IS NULL OR p_taille <= 0 OR p_taille > public.pieces_taille_max() THEN
    RAISE EXCEPTION 'Taille du fichier hors limite (1 octet a % octets)', public.pieces_taille_max() USING ERRCODE = '22023';
  END IF;
  IF v_sha IS NOT NULL AND v_sha !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Empreinte sha256 invalide' USING ERRCODE = '22023';
  END IF;
  IF v_sha IS NOT NULL THEN
    SELECT * INTO pj FROM public.pieces_jointes x
     WHERE x.objet_type = 'evenement_operationnel' AND x.objet_id = e.id AND x.sha256 = v_sha AND x.annule_le IS NULL;
    IF FOUND THEN
      IF pj.appareil_id IS DISTINCT FROM d.id THEN
        RAISE EXCEPTION 'Ce fichier est deja joint a cet evenement' USING ERRCODE = '23505';
      END IF;
      RETURN jsonb_build_object('id', pj.id, 'chemin', pj.chemin, 'bucket', 'pieces', 'statut', pj.statut, 'deja_enregistree', true);
    END IF;
  END IF;
  IF (SELECT count(*) FROM public.pieces_jointes x
       WHERE x.objet_type = 'evenement_operationnel' AND x.objet_id = e.id AND x.annule_le IS NULL) >= 3 THEN
    RAISE EXCEPTION 'Trois photos au plus par evenement' USING ERRCODE = '22023';
  END IF;
  v_chemin := 'evenement_operationnel/' || e.id::text || '/' || v_id::text || '.' || v_ext;
  INSERT INTO public.pieces_jointes (id, objet_type, objet_id, module, site_id, chemin, nom, type_mime, taille, sha256, depose_par, appareil_id)
  VALUES (v_id, 'evenement_operationnel', e.id, e.module, e.site_id, v_chemin, v_nom, v_type, p_taille, v_sha, NULL, d.id);
  RETURN jsonb_build_object('id', v_id, 'chemin', v_chemin, 'bucket', 'pieces', 'statut', 'en_attente', 'deja_enregistree', false);
END;
$$;

CREATE OR REPLACE FUNCTION public.appareil_confirmer_piece(p_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d public.iot_devices := public.gps_appareil_requete();
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.pieces_jointes pj WHERE pj.id = p_id AND pj.appareil_id = d.id) THEN
    RAISE EXCEPTION 'ressource_inconnue : piece introuvable pour cet appareil' USING ERRCODE = 'P0002';
  END IF;
  RETURN public.piece_confirmer_depot(p_id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_enregistrer_piece(uuid, text, text, bigint, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.appareil_confirmer_piece(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.appareil_enregistrer_piece(uuid, text, text, bigint, text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.appareil_confirmer_piece(uuid) TO anon, authenticated, service_role;

-- Politiques storage : memes noms et memes commandes (lecture, depot), ouvertes
-- aussi au role anon de l'appareil. Fonctions SECURITY DEFINER : anon ne lit
-- pas pieces_jointes. Compte : regles inchangees (lecture = piece_objet_lisible,
-- politique de pieces_jointes ; depot = deposant, en attente, moins d'une
-- heure). Appareil : ses propres pieces (jeton X-SIGTB-Jeton).
CREATE OR REPLACE FUNCTION public.piece_stockage_depot_permis(p_chemin text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.pieces_jointes pj
                  WHERE pj.chemin = p_chemin AND pj.statut = 'en_attente' AND pj.annule_le IS NULL
                    AND pj.depose_le > now() - interval '1 hour'
                    AND ((auth.uid() IS NOT NULL AND pj.depose_par = auth.uid())
                         OR (pj.appareil_id IS NOT NULL AND pj.appareil_id = public.sync_appareil_authentifie())));
$$;
CREATE OR REPLACE FUNCTION public.piece_stockage_lecture_permis(p_chemin text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.pieces_jointes pj
                  WHERE pj.chemin = p_chemin
                    AND ((auth.uid() IS NOT NULL AND public.piece_objet_lisible(pj.objet_type, pj.objet_id))
                         OR (pj.appareil_id IS NOT NULL AND pj.appareil_id = public.sync_appareil_authentifie())));
$$;
REVOKE EXECUTE ON FUNCTION public.piece_stockage_depot_permis(text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.piece_stockage_lecture_permis(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.piece_stockage_depot_permis(text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.piece_stockage_lecture_permis(text) TO anon, authenticated, service_role;

-- configurer_stockage_pieces : reprise de 20261121200000 ; les deux politiques
-- passent par les fonctions ci-dessus et s'ouvrent au role anon de l'appareil.
CREATE OR REPLACE FUNCTION public.configurer_stockage_pieces()
RETURNS text
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_types text[];
BEGIN
  IF to_regclass('storage.buckets') IS NULL OR to_regclass('storage.objects') IS NULL THEN
    RAISE NOTICE 'Tables storage absentes : bucket et politiques non poses (rappeler public.configurer_stockage_pieces() apres le demarrage du service storage)';
    RETURN 'absent';
  END IF;
  IF (SELECT count(*) FROM information_schema.columns
       WHERE table_schema = 'storage' AND table_name = 'buckets'
         AND column_name IN ('id', 'name', 'public', 'file_size_limit', 'allowed_mime_types')) <> 5 THEN
    RAISE EXCEPTION 'storage.buckets sans file_size_limit ou allowed_mime_types : version du service storage non prise en charge';
  END IF;
  SELECT array_agg(DISTINCT t.type_mime ORDER BY t.type_mime) INTO v_types
    FROM public.pieces_types_autorises('releve_cbg') t;

  EXECUTE 'INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
           VALUES ($1, $1, false, $2, $3)
           ON CONFLICT (id) DO UPDATE SET public = false, file_size_limit = EXCLUDED.file_size_limit,
                                          allowed_mime_types = EXCLUDED.allowed_mime_types'
    USING 'pieces', public.pieces_taille_max(), v_types;

  EXECUTE 'ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY';
  EXECUTE 'DROP POLICY IF EXISTS sigtb_pieces_lecture ON storage.objects';
  EXECUTE $p$CREATE POLICY sigtb_pieces_lecture ON storage.objects FOR SELECT TO authenticated, anon
    USING (bucket_id = 'pieces' AND public.piece_stockage_lecture_permis(objects.name))$p$;
  EXECUTE 'DROP POLICY IF EXISTS sigtb_pieces_depot ON storage.objects';
  EXECUTE $p$CREATE POLICY sigtb_pieces_depot ON storage.objects FOR INSERT TO authenticated, anon
    WITH CHECK (bucket_id = 'pieces' AND public.piece_stockage_depot_permis(objects.name))$p$;
  RETURN 'configure';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.configurer_stockage_pieces() FROM PUBLIC, anon, authenticated, service_role;

SELECT public.configurer_stockage_pieces();

-- 7. Detection sur les positions qualifiees ------------------------------------------------
-- Appelee periodiquement par la tache du serveur (pg_cron absent, voir la
-- specification). Aucune heure inventee : un arret commence a la capture de
-- sa premiere position et se mesure jusqu'a la capture de la derniere ; une
-- perte de communication porte la derniere capture recue ; une reprise
-- porte la reception de la premiere position revenue. Un seul evenement
-- ouvert par camion et par type ; une meme position d'origine ne produit
-- qu'un evenement (source_table, source_id).
CREATE OR REPLACE FUNCTION public.detecter_evenements_gps(p_instant timestamptz DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_now timestamptz := coalesce(p_instant, now());
  v_arret_min integer := public.gps_parametre('gps_arret_prolonge_minutes', 20);
  v_rayon integer := public.gps_parametre('gps_arret_rayon_m', 50);
  v_kmh integer := public.gps_parametre('gps_arret_kmh', 3);
  v_perte_min integer := public.gps_parametre('gps_perte_communication_minutes', 15);
  v_fenetre interval := make_interval(hours => public.gps_parametre('gps_detection_fenetre_heures', 12));
  e public.evenements_operationnels; s public.services_appareil; p record; l record; v_id uuid; v_veh uuid;
  v_debut_id bigint; v_debut_le timestamptz; v_n integer; v_hors_fenetre boolean; v_dernier record; v_ref timestamptz; v_site uuid;
  n_arrets integer := 0; n_pertes integer := 0; n_reprises integer := 0; n_levees integer := 0;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.detection_gps', 0));

  -- A. Pertes de communication ouvertes : reprise ou fin du service.
  FOR e IN SELECT * FROM public.evenements_operationnels
            WHERE type = 'perte_communication' AND condition_levee_le IS NULL ORDER BY recu_le LOOP
    SELECT x.id, x.recu_le, x.capture_le, x.latitude, x.longitude, x.precision_m, x.qualite INTO p
      FROM public.positions_gps x WHERE x.appareil_id = e.appareil_id AND x.recu_le > e.recu_le
     ORDER BY x.recu_le, x.id LIMIT 1;
    IF p.id IS NOT NULL THEN
      UPDATE public.evenements_operationnels SET condition_levee_le = p.recu_le, motif_levee = 'reprise_communication' WHERE id = e.id;
      PERFORM public.evenement_journaliser(e.id, 'condition_levee', NULL, jsonb_build_object('condition_levee_le', p.recu_le), 'reprise_communication');
      v_id := NULL;
      INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, service_id, appareil_id, site_id,
        donnees, latitude, longitude, precision_m, position_capture_le, capture_le, emetteur, source_table, source_id, statut)
      SELECT 'reprise_communication', 'gps', t.gravite_defaut, t.module, e.vehicle_id, e.driver_id, e.service_id, e.appareil_id, e.site_id,
             jsonb_build_object('perte_id', e.id, 'premiere_reception_le', p.recu_le, 'qualite', p.qualite),
             CASE WHEN p.qualite IN ('bonne', 'imprecise', 'ancienne') THEN p.latitude END,
             CASE WHEN p.qualite IN ('bonne', 'imprecise', 'ancienne') THEN p.longitude END,
             CASE WHEN p.qualite IN ('bonne', 'imprecise', 'ancienne') THEN p.precision_m END,
             CASE WHEN p.qualite IN ('bonne', 'imprecise', 'ancienne') THEN p.capture_le END,
             p.capture_le, 'systeme', 'positions_gps', p.id::text, 'non_requise'
        FROM public.evenements_types t WHERE t.type = 'reprise_communication'
      ON CONFLICT DO NOTHING
      RETURNING id INTO v_id;
      IF v_id IS NOT NULL THEN
        PERFORM public.evenement_journaliser(v_id, 'creation', NULL, jsonb_build_object('type', 'reprise_communication', 'source', 'gps'), NULL);
        n_reprises := n_reprises + 1;
      END IF;
      n_levees := n_levees + 1;
    ELSIF NOT EXISTS (SELECT 1 FROM public.services_appareil sv
                       WHERE sv.appareil_id = e.appareil_id AND sv.ferme_le IS NULL AND public.gps_service_valide_a(sv, v_now)) THEN
      SELECT sv.ferme_le INTO v_ref FROM public.services_appareil sv WHERE sv.id = e.service_id;
      UPDATE public.evenements_operationnels SET condition_levee_le = coalesce(v_ref, v_now),
             motif_levee = CASE WHEN v_ref IS NOT NULL THEN 'service_ferme' ELSE 'service_echu_constat' END WHERE id = e.id;
      PERFORM public.evenement_journaliser(e.id, 'condition_levee', NULL, jsonb_build_object('condition_levee_le', coalesce(v_ref, v_now)), 'fin_du_service');
      n_levees := n_levees + 1;
    END IF;
  END LOOP;

  -- B. Nouvelles pertes : tablette en service, aucune position recue depuis le seuil.
  FOR s IN SELECT sv.* FROM public.services_appareil sv JOIN public.iot_devices d ON d.id = sv.appareil_id AND d.statut = 'actif'
            WHERE sv.ferme_le IS NULL AND sv.ouvert_le <= v_now AND public.gps_service_valide_a(sv, v_now) LOOP
    SELECT x.id, x.recu_le, x.capture_le, x.latitude, x.longitude, x.precision_m, x.qualite INTO v_dernier
      FROM public.positions_gps x WHERE x.appareil_id = s.appareil_id AND x.recu_le >= s.ouvert_le
     ORDER BY x.recu_le DESC, x.id DESC LIMIT 1;
    v_ref := coalesce(v_dernier.recu_le, s.ouvert_le);
    CONTINUE WHEN v_now - v_ref < make_interval(mins => v_perte_min);
    CONTINUE WHEN EXISTS (SELECT 1 FROM public.evenements_operationnels x
                           WHERE x.vehicle_id = s.vehicle_id AND x.type = 'perte_communication' AND x.condition_levee_le IS NULL);
    SELECT site_id INTO v_site FROM public.vehicles WHERE id = s.vehicle_id;
    v_id := NULL;
    INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, service_id, appareil_id, site_id,
      donnees, latitude, longitude, precision_m, position_capture_le, capture_le, emetteur, statut)
    SELECT 'perte_communication', 'gps', t.gravite_defaut, t.module, s.vehicle_id, s.driver_id, s.id, s.appareil_id, v_site,
           jsonb_build_object('derniere_reception_le', v_dernier.recu_le, 'derniere_capture_le', v_dernier.capture_le,
                              'service_ouvert_le', s.ouvert_le, 'seuil_minutes', v_perte_min, 'constate_le', v_now),
           CASE WHEN v_dernier.qualite IN ('bonne', 'imprecise', 'ancienne') THEN v_dernier.latitude END,
           CASE WHEN v_dernier.qualite IN ('bonne', 'imprecise', 'ancienne') THEN v_dernier.longitude END,
           CASE WHEN v_dernier.qualite IN ('bonne', 'imprecise', 'ancienne') THEN v_dernier.precision_m END,
           CASE WHEN v_dernier.qualite IN ('bonne', 'imprecise', 'ancienne') THEN v_dernier.capture_le END,
           v_dernier.capture_le, 'systeme', 'a_qualifier'
      FROM public.evenements_types t WHERE t.type = 'perte_communication'
    ON CONFLICT DO NOTHING
    RETURNING id INTO v_id;
    IF v_id IS NOT NULL THEN
      PERFORM public.evenement_journaliser(v_id, 'creation', NULL, jsonb_build_object('type', 'perte_communication', 'source', 'gps'), NULL);
      n_pertes := n_pertes + 1;
    END IF;
  END LOOP;

  -- C1. Arrets ouverts : levee a la premiere position en mouvement apres la derniere capture d'arret.
  FOR e IN SELECT * FROM public.evenements_operationnels
            WHERE type = 'arret_prolonge' AND condition_levee_le IS NULL ORDER BY recu_le LOOP
    SELECT x.capture_le INTO v_ref FROM public.positions_gps x
     WHERE x.vehicle_id = e.vehicle_id AND x.qualite IN ('bonne', 'imprecise', 'ancienne') AND x.capture_le IS NOT NULL
       AND x.capture_le > (e.donnees ->> 'derniere_capture_le')::timestamptz
       AND ((x.vitesse_kmh IS NOT NULL AND x.vitesse_kmh >= v_kmh)
            OR public.gps_distance_m(x.latitude, x.longitude, e.latitude, e.longitude) > v_rayon)
     ORDER BY x.capture_le, x.id LIMIT 1;
    IF v_ref IS NOT NULL THEN
      UPDATE public.evenements_operationnels SET condition_levee_le = v_ref, motif_levee = 'reprise_mouvement' WHERE id = e.id;
      PERFORM public.evenement_journaliser(e.id, 'condition_levee', NULL, jsonb_build_object('condition_levee_le', v_ref), 'reprise_mouvement');
      n_levees := n_levees + 1;
    END IF;
  END LOOP;

  -- C2. Nouveaux arrets : derniere position qualifiee a l'arret, remontee des
  -- positions consecutives dans le rayon et sous la vitesse d'arret.
  FOR v_veh IN SELECT DISTINCT x.vehicle_id FROM public.positions_gps x
                WHERE x.vehicle_id IS NOT NULL AND x.capture_le >= v_now - v_fenetre AND x.capture_le <= v_now
                  AND x.qualite IN ('bonne', 'imprecise', 'ancienne')
                  AND NOT EXISTS (SELECT 1 FROM public.evenements_operationnels o
                                   WHERE o.vehicle_id = x.vehicle_id AND o.type = 'arret_prolonge' AND o.condition_levee_le IS NULL) LOOP
    SELECT x.id, x.capture_le, x.latitude, x.longitude, x.precision_m, x.vitesse_kmh, x.driver_id, x.service_id, x.appareil_id INTO l
      FROM public.positions_gps x
     WHERE x.vehicle_id = v_veh AND x.qualite IN ('bonne', 'imprecise', 'ancienne') AND x.capture_le IS NOT NULL AND x.capture_le <= v_now
     ORDER BY x.capture_le DESC, x.id DESC LIMIT 1;
    CONTINUE WHEN l.vitesse_kmh IS NOT NULL AND l.vitesse_kmh >= v_kmh;
    v_debut_id := NULL; v_debut_le := NULL; v_n := 0; v_hors_fenetre := true;
    FOR p IN SELECT x.id, x.capture_le, x.latitude, x.longitude, x.vitesse_kmh FROM public.positions_gps x
              WHERE x.vehicle_id = v_veh AND x.qualite IN ('bonne', 'imprecise', 'ancienne') AND x.capture_le IS NOT NULL
                AND x.capture_le <= l.capture_le AND x.capture_le >= v_now - v_fenetre
              ORDER BY x.capture_le DESC, x.id DESC LOOP
      IF (p.vitesse_kmh IS NOT NULL AND p.vitesse_kmh >= v_kmh)
         OR public.gps_distance_m(p.latitude, p.longitude, l.latitude, l.longitude) > v_rayon THEN
        v_hors_fenetre := false;
        EXIT;
      END IF;
      v_debut_id := p.id; v_debut_le := p.capture_le; v_n := v_n + 1;
    END LOOP;
    CONTINUE WHEN v_debut_id IS NULL OR v_n < 2 OR l.capture_le - v_debut_le < make_interval(mins => v_arret_min);
    SELECT site_id INTO v_site FROM public.vehicles WHERE id = v_veh;
    v_id := NULL;
    INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, service_id, appareil_id, site_id,
      donnees, latitude, longitude, precision_m, position_capture_le, capture_le, emetteur, source_table, source_id, statut)
    SELECT 'arret_prolonge', 'gps', t.gravite_defaut, t.module, v_veh, l.driver_id, l.service_id, l.appareil_id, v_site,
           jsonb_build_object('debut_arret_le', v_debut_le, 'derniere_capture_le', l.capture_le,
                              'duree_minutes', floor(extract(epoch FROM l.capture_le - v_debut_le) / 60),
                              'positions', v_n, 'seuil_minutes', v_arret_min, 'rayon_m', v_rayon, 'vitesse_arret_kmh', v_kmh,
                              'debut_hors_fenetre', v_hors_fenetre, 'constate_le', v_now),
           l.latitude, l.longitude, l.precision_m, l.capture_le, v_debut_le, 'systeme', 'positions_gps', v_debut_id::text, 'a_qualifier'
      FROM public.evenements_types t WHERE t.type = 'arret_prolonge'
    ON CONFLICT DO NOTHING
    RETURNING id INTO v_id;
    IF v_id IS NOT NULL THEN
      PERFORM public.evenement_journaliser(v_id, 'creation', NULL, jsonb_build_object('type', 'arret_prolonge', 'source', 'gps'), NULL);
      n_arrets := n_arrets + 1;
    END IF;
  END LOOP;

  RETURN jsonb_build_object('arrets', n_arrets, 'pertes', n_pertes, 'reprises', n_reprises, 'levees', n_levees, 'instant', v_now);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.detecter_evenements_gps(timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.detecter_evenements_gps(timestamptz) TO service_role;
COMMENT ON FUNCTION public.detecter_evenements_gps(timestamptz) IS
  'D-159 : detection periodique (tache du serveur) : arret prolonge (gps_arret_prolonge_minutes, gps_arret_rayon_m, gps_arret_kmh), perte de communication (gps_perte_communication_minutes) et reprise ; dedupliquee ; aucune heure inventee.';

-- 8. Qualification --------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.evenement_a_qualifier(p_id uuid)
RETURNS public.evenements_operationnels
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE e public.evenements_operationnels;
BEGIN
  IF NOT (public.is_admin() OR EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = auth.uid() AND pr.status = 'active'
                                         AND pr.role::text = 'operations_manager')) THEN
    RAISE EXCEPTION 'Qualification reservee a l''exploitation et a l''administrateur' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO e FROM public.evenements_operationnels WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.evenement_lisible(e.module, e.site_id, e.vehicle_id) THEN
    RAISE EXCEPTION 'Evenement introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF e.statut IN ('rejete', 'doublon') THEN
    RAISE EXCEPTION 'Evenement deja % : decision definitive', e.statut USING ERRCODE = '22023';
  END IF;
  RETURN e;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.evenement_a_qualifier(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.evenement_a_qualifier(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.qualifier_evenement(p_id uuid, p_gravite text DEFAULT NULL, p_commentaire text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE e public.evenements_operationnels := public.evenement_a_qualifier(p_id);
  v_gravite text := coalesce(nullif(lower(btrim(coalesce(p_gravite, ''))), ''), e.gravite);
BEGIN
  IF v_gravite NOT IN ('information', 'moyenne', 'elevee', 'critique') THEN
    RAISE EXCEPTION 'Gravite inconnue : %', p_gravite USING ERRCODE = '22023';
  END IF;
  UPDATE public.evenements_operationnels
     SET statut = 'qualifie', gravite = v_gravite, commentaire_qualification = nullif(btrim(coalesce(p_commentaire, '')), ''),
         qualifie_par = auth.uid(), qualifie_le = now()
   WHERE id = p_id;
  PERFORM public.evenement_journaliser(p_id, 'qualification', jsonb_build_object('statut', e.statut, 'gravite', e.gravite),
    jsonb_build_object('statut', 'qualifie', 'gravite', v_gravite), nullif(btrim(coalesce(p_commentaire, '')), ''));
END;
$$;

CREATE OR REPLACE FUNCTION public.rejeter_evenement(p_id uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE e public.evenements_operationnels := public.evenement_a_qualifier(p_id); v_motif text := btrim(coalesce(p_motif, ''));
BEGIN
  IF char_length(v_motif) < 5 THEN
    RAISE EXCEPTION 'Motif de rejet obligatoire (5 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  IF e.objet_id IS NOT NULL THEN
    RAISE EXCEPTION 'Evenement rattache a un objet metier : rejet impossible' USING ERRCODE = '22023';
  END IF;
  UPDATE public.evenements_operationnels SET statut = 'rejete', motif_rejet = v_motif, qualifie_par = auth.uid(), qualifie_le = now()
   WHERE id = p_id;
  PERFORM public.evenement_journaliser(p_id, 'rejet', jsonb_build_object('statut', e.statut), jsonb_build_object('statut', 'rejete'), v_motif);
END;
$$;

CREATE OR REPLACE FUNCTION public.marquer_doublon_evenement(p_id uuid, p_original uuid, p_motif text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE e public.evenements_operationnels := public.evenement_a_qualifier(p_id); o public.evenements_operationnels;
BEGIN
  SELECT * INTO o FROM public.evenements_operationnels WHERE id = p_original;
  IF NOT FOUND OR p_original = p_id OR NOT public.evenement_lisible(o.module, o.site_id, o.vehicle_id) THEN
    RAISE EXCEPTION 'Evenement original introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF o.statut = 'doublon' THEN
    RAISE EXCEPTION 'L''original est lui-meme un doublon : designer l''evenement d''origine' USING ERRCODE = '22023';
  END IF;
  IF e.objet_id IS NOT NULL THEN
    RAISE EXCEPTION 'Evenement rattache a un objet metier : doublon impossible' USING ERRCODE = '22023';
  END IF;
  UPDATE public.evenements_operationnels SET statut = 'doublon', doublon_de = p_original, qualifie_par = auth.uid(), qualifie_le = now(),
         commentaire_qualification = nullif(btrim(coalesce(p_motif, '')), '')
   WHERE id = p_id;
  PERFORM public.evenement_journaliser(p_id, 'doublon', jsonb_build_object('statut', e.statut),
    jsonb_build_object('statut', 'doublon', 'doublon_de', p_original), nullif(btrim(coalesce(p_motif, '')), ''));
END;
$$;

-- Rattachement a un objet cree par une decision humaine (fonctions
-- existantes : declarer_immobilisation, declarer_incident,
-- demander_intervention_loueur...) ; l'objet doit exister.
CREATE OR REPLACE FUNCTION public.rattacher_evenement(p_id uuid, p_objet_type text, p_objet_id uuid, p_commentaire text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE e public.evenements_operationnels := public.evenement_a_qualifier(p_id); v_table text; v_existe boolean;
BEGIN
  v_table := CASE p_objet_type WHEN 'immobilisation' THEN 'immobilisations' WHEN 'incident' THEN 'incidents'
                               WHEN 'intervention_loueur' THEN 'interventions_loueur' WHEN 'voyage' THEN 'trips'
                               WHEN 'fiche' THEN 'fiches_terrain' WHEN 'alerte' THEN 'alerts' END;
  IF v_table IS NULL OR p_objet_id IS NULL THEN
    RAISE EXCEPTION 'Type d''objet metier inconnu : %', p_objet_type USING ERRCODE = '22023';
  END IF;
  IF e.objet_id IS NOT NULL THEN
    RAISE EXCEPTION 'Evenement deja rattache a un objet metier' USING ERRCODE = '22023';
  END IF;
  EXECUTE format('SELECT EXISTS (SELECT 1 FROM public.%I WHERE id = $1)', v_table) INTO v_existe USING p_objet_id;
  IF NOT v_existe OR (p_objet_type = 'voyage' AND NOT public.voyage_permis(p_objet_id)) THEN
    RAISE EXCEPTION 'Objet metier introuvable' USING ERRCODE = 'P0002';
  END IF;
  UPDATE public.evenements_operationnels
     SET objet_type = p_objet_type, objet_id = p_objet_id, rattache_par = auth.uid(), rattache_le = now(),
         statut = CASE WHEN statut IN ('a_qualifier', 'non_requise') THEN 'qualifie' ELSE statut END,
         qualifie_par = CASE WHEN statut IN ('a_qualifier', 'non_requise') THEN auth.uid() ELSE qualifie_par END,
         qualifie_le = CASE WHEN statut IN ('a_qualifier', 'non_requise') THEN now() ELSE qualifie_le END
   WHERE id = p_id;
  PERFORM public.evenement_journaliser(p_id, 'rattachement', jsonb_build_object('statut', e.statut),
    jsonb_build_object('objet_type', p_objet_type, 'objet_id', p_objet_id), nullif(btrim(coalesce(p_commentaire, '')), ''));
END;
$$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['public.qualifier_evenement(uuid, text, text)', 'public.rejeter_evenement(uuid, text)',
    'public.marquer_doublon_evenement(uuid, uuid, text)', 'public.rattacher_evenement(uuid, text, uuid, text)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role', f);
  END LOOP;
END $$;
