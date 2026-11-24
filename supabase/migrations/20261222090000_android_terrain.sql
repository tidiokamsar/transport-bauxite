/*
  # Application Android de terrain : saisies structurees de la tablette (D-221)

  Existant verifie avant creation (cartographie, CDC 33) :
  - la tablette n'a aucune session de compte : elle ecrit par son jeton
    (X-SIGTB-Jeton, D-152) et seulement par les fonctions dont la liste
    blanche `sync_operations_autorisees` porte l'emetteur `appareil`
    (declarer_evenement_terrain, declarer_pause, declarer_arrivee, D-159) ;
  - les saisies metier du cycle (saisir_ligne_rotation, saisir_pointage_fiche,
    saisir_ligne_carburant, saisir_ligne_fiche, saisir_releve_terrain_kogon)
    exigent un compte (`has_module_write`, auteur) : elles restent reservees
    aux comptes, aucune n'est ouverte au jeton d'appareil ;
  - `evenements_operationnels` (20261203110000) porte deja un fait terrain
    date, structure (`donnees`), a qualifier par une personne et a rattacher
    a un objet metier (immobilisation, voyage, fiche...), avec photos
    (`appareil_enregistrer_piece`, D-083).

  Ce lot ajoute quatre saisies structurees de la tablette, qui restent des
  faits a qualifier (le systeme recommande, l'humain decide) : aucune
  immobilisation, aucun ticket, aucune ligne de carburant n'est cree
  automatiquement. Chaque valeur est celle saisie ; un ecart constate par
  rapport a une saisie precedente est consigne dans `donnees.incoherences`,
  jamais corrige ; une valeur impossible est refusee (22023).

  1. Types d'evenements : ticket_pesee (J1), releve_compteur (J1),
     reception_carburant (J2), immobilisation_debut et immobilisation_fin (J2).
  2. `terrain_saisie_creer` (interne) : appareil du jeton, camion associe a
     l'heure de capture, chauffeur du service ouvert, controles communs,
     journal, idempotence (appareil, client_id).
  3. Fonctions de la tablette : appareil_declarer_ticket_pesee,
     appareil_declarer_releve_compteur, appareil_declarer_reception_carburant,
     appareil_declarer_immobilisation.
  4. Liste blanche : ces quatre fonctions, emetteur `appareil` seulement ;
     conflits 23505, 23503, 40001 a arbitrer ; une valeur refusee (22023) est
     un refus, corrigeable par une nouvelle saisie liee (D-210).
  5. `appareil_listes_terrain()` : listes de choix copiees par la tablette
     (causes d'immobilisation = valeurs admises par `immobilisations.cause`,
     unites, moments, voyages recents du camion associe), avec l'heure du
     serveur.

  Les quatre saisies ne sont executables que par service_role : la tablette
  les atteint par appareil_synchroniser seulement (garde de version D-210,
  archive sync_mobile_operations) ; aucun appel RPC direct. Nombres non finis
  (NaN, Infinity) refuses ; un client_id deja employe pour un autre type est
  un conflit (23505).
  SECURITY DEFINER, search_path vide ; jeton exige (28000 sinon), appareil
  actif, camion associe (P0001 sinon) ; site = site du camion.
  Additive et idempotente (rejouee deux fois).
*/

-- 1. Types d'evenements ---------------------------------------------------------------------
INSERT INTO public.evenements_types (type, libelle, sources, module, gravite_defaut, qualification_requise, declarable_terrain, decision) VALUES
  ('ticket_pesee', 'Ticket de pesee declare', ARRAY['chauffeur'], 'trips', 'information', true, true, 'D-221'),
  ('releve_compteur', 'Releve de compteur declare', ARRAY['chauffeur'], 'trips', 'information', true, true, 'D-221'),
  ('reception_carburant', 'Carburant recu declare', ARRAY['chauffeur'], 'fuel', 'information', true, true, 'D-221'),
  ('immobilisation_debut', 'Debut d''immobilisation declare', ARRAY['chauffeur'], 'maintenance', 'elevee', true, true, 'D-221'),
  ('immobilisation_fin', 'Fin d''immobilisation declaree', ARRAY['chauffeur'], 'maintenance', 'moyenne', true, true, 'D-221')
ON CONFLICT (type) DO UPDATE SET libelle = EXCLUDED.libelle, sources = EXCLUDED.sources, module = EXCLUDED.module,
  gravite_defaut = EXCLUDED.gravite_defaut, qualification_requise = EXCLUDED.qualification_requise,
  declarable_terrain = EXCLUDED.declarable_terrain, decision = EXCLUDED.decision;

-- Causes d'immobilisation proposees a la tablette : exactement les valeurs admises
-- par la contrainte de `immobilisations.cause` (20261110210000), avec leur libelle.
CREATE OR REPLACE FUNCTION public.terrain_causes_immobilisation()
RETURNS TABLE (code text, libelle text)
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  VALUES ('panne', 'Panne'), ('pneumatique', 'Pneumatique'), ('accident', 'Accident'),
         ('attente_piece', 'Attente de piece'), ('maintenance_planifiee', 'Maintenance planifiee'), ('autre', 'Autre');
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_causes_immobilisation() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_causes_immobilisation() TO service_role;

-- 2. Creation commune --------------------------------------------------------------------------
-- Reprend les controles de declarer_evenement_terrain (20261203110000) : heure de
-- capture requise et non future, position avec son heure, camion associe a la capture,
-- chauffeur du service ouvert ; un chauffeur ou un voyage declare incoherent est
-- conserve dans `donnees`, jamais substitue.
CREATE OR REPLACE FUNCTION public.terrain_saisie_creer(
  p_type text, p_client_id uuid, p_capture_le timestamptz, p_description text, p_donnees jsonb,
  p_latitude double precision, p_longitude double precision, p_precision_m numeric,
  p_position_capture_le timestamptz, p_trip_id uuid, p_driver_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  t public.evenements_types; v_emetteur text; v_id uuid; v_camion uuid; v_site uuid;
  s public.services_appareil; v_trip uuid;
  v_donnees jsonb := coalesce(p_donnees, '{}'::jsonb);
  v_incoherences jsonb := coalesce(p_donnees -> 'incoherences', '[]'::jsonb);
  v_desc text := nullif(btrim(coalesce(p_description, '')), '');
BEGIN
  IF p_client_id IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : client_id requis' USING ERRCODE = '22023';
  END IF;
  v_emetteur := 'appareil:' || d.id::text;
  v_id := public.terrain_saisie_existante(p_client_id, p_type);
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;
  SELECT * INTO t FROM public.evenements_types WHERE type = p_type AND declarable_terrain AND decision = 'D-221';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'corps_invalide : type de saisie inconnu (%)', p_type USING ERRCODE = '22023';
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
    RAISE EXCEPTION 'coordonnees_invalides : latitude et longitude ensemble, dans leurs bornes' USING ERRCODE = '22023';
  END IF;
  IF p_latitude IS NOT NULL AND p_position_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture de la position requise avec la position' USING ERRCODE = '22023';
  END IF;
  IF NOT public.terrain_nombre_fini(p_precision_m) OR (p_precision_m IS NOT NULL AND p_precision_m < 0) THEN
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
    v_incoherences := v_incoherences || to_jsonb(CASE WHEN s.id IS NULL THEN 'aucun_service_a_la_capture' ELSE 'chauffeur_different_du_service' END);
  END IF;
  IF p_trip_id IS NOT NULL THEN
    SELECT tr.id INTO v_trip FROM public.trips tr WHERE tr.id = p_trip_id AND tr.vehicle_id = v_camion;
    IF v_trip IS NULL THEN
      v_donnees := v_donnees || jsonb_build_object('voyage_declare', p_trip_id);
      v_incoherences := v_incoherences || to_jsonb('voyage_hors_camion'::text);
    END IF;
  END IF;
  v_donnees := v_donnees - 'incoherences';
  IF jsonb_array_length(v_incoherences) > 0 THEN
    v_donnees := v_donnees || jsonb_build_object('incoherences', v_incoherences);
  END IF;

  INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, trip_id, service_id, appareil_id,
    site_id, description, donnees, latitude, longitude, precision_m, position_capture_le, capture_le, auteur, emetteur, client_id, statut)
  VALUES (p_type, 'chauffeur', t.gravite_defaut, t.module, v_camion, s.driver_id, v_trip, s.id, d.id,
    v_site, v_desc, v_donnees, p_latitude, p_longitude, p_precision_m,
    CASE WHEN p_latitude IS NOT NULL THEN p_position_capture_le END, p_capture_le, NULL, v_emetteur, p_client_id::text,
    CASE WHEN t.qualification_requise THEN 'a_qualifier' ELSE 'non_requise' END)
  ON CONFLICT (emetteur, client_id) WHERE client_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    v_id := public.terrain_saisie_existante(p_client_id, p_type);
    RETURN v_id;
  END IF;
  PERFORM public.evenement_journaliser(v_id, 'creation', NULL,
    jsonb_build_object('type', p_type, 'source', 'chauffeur', 'appareil_id', d.id, 'vehicle_id', v_camion, 'capture_le', p_capture_le), NULL);
  UPDATE public.iot_devices SET derniere_communication = now() WHERE id = d.id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_saisie_creer(text, uuid, timestamptz, text, jsonb, double precision, double precision, numeric, timestamptz, uuid, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_saisie_creer(text, uuid, timestamptz, text, jsonb, double precision, double precision, numeric, timestamptz, uuid, uuid)
  TO service_role;

-- Saisie deja recue pour ce client_id (idempotence avant tout controle de valeur).
-- Le jeton est controle en premier, toujours (28000 avant tout refus de valeur).
-- Un client_id deja employe pour un AUTRE type est un conflit (23505), jamais un renvoi.
CREATE OR REPLACE FUNCTION public.terrain_saisie_existante(p_client_id uuid, p_type text)
RETURNS uuid
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_id uuid; v_type text;
BEGIN
  IF p_client_id IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : client_id requis' USING ERRCODE = '22023';
  END IF;
  SELECT e.id, e.type INTO v_id, v_type FROM public.evenements_operationnels e
   WHERE e.emetteur = 'appareil:' || d.id::text AND e.client_id = p_client_id::text;
  IF v_id IS NOT NULL AND v_type IS DISTINCT FROM p_type THEN
    RAISE EXCEPTION 'client_id_conflit : client_id deja employe pour une saisie de type %', v_type USING ERRCODE = '23505';
  END IF;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_saisie_existante(uuid, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_saisie_existante(uuid, text) TO service_role;

-- Nombre fini : NULL, ou ni NaN ni +/-Infinity (numeric les admet ; `NaN <= 0` est faux).
CREATE OR REPLACE FUNCTION public.terrain_nombre_fini(n numeric)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT n IS NULL OR (n <> 'NaN'::numeric AND n <> 'Infinity'::numeric AND n <> '-Infinity'::numeric);
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_nombre_fini(numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_nombre_fini(numeric) TO service_role;

-- Texte court saisi (numero de ticket, de bon) : 1 a 50 caracteres imprimables.
CREATE OR REPLACE FUNCTION public.terrain_reference_valide(p_texte text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT p_texte IS NOT NULL AND char_length(p_texte) BETWEEN 1 AND 50 AND p_texte !~ '[[:cntrl:]]';
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_reference_valide(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_reference_valide(text) TO service_role;

-- 3. Fonctions de la tablette ------------------------------------------------------------------

-- Ticket de pesee (J1) : numero lu sur le ticket, poids declares dans l'unite du ticket.
-- Au moins le net, ou le brut et la tare ; tare inferieure au brut ; si les trois sont
-- donnes, net = brut - tare exactement (sinon refus : la tablette ne corrige rien).
CREATE OR REPLACE FUNCTION public.appareil_declarer_ticket_pesee(
  p_client_id uuid, p_capture_le timestamptz, p_numero_ticket text, p_unite_poids text,
  p_poids_net numeric DEFAULT NULL, p_poids_brut numeric DEFAULT NULL, p_tare numeric DEFAULT NULL,
  p_description text DEFAULT NULL,
  p_latitude double precision DEFAULT NULL, p_longitude double precision DEFAULT NULL, p_precision_m numeric DEFAULT NULL,
  p_position_capture_le timestamptz DEFAULT NULL, p_trip_id uuid DEFAULT NULL, p_driver_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid := public.terrain_saisie_existante(p_client_id, 'ticket_pesee');
  v_numero text := btrim(coalesce(p_numero_ticket, ''));
  v_unite text := lower(btrim(coalesce(p_unite_poids, '')));
  v_donnees jsonb; v_incoherences jsonb := '[]'::jsonb; v_camion uuid;
BEGIN
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;
  IF NOT public.terrain_reference_valide(v_numero) THEN
    RAISE EXCEPTION 'parametre_manquant : numero du ticket requis (1 a 50 caracteres)' USING ERRCODE = '22023';
  END IF;
  IF v_unite NOT IN ('kg', 't') THEN
    RAISE EXCEPTION 'corps_invalide : unite de poids kg ou t requise' USING ERRCODE = '22023';
  END IF;
  IF NOT (public.terrain_nombre_fini(p_poids_net) AND public.terrain_nombre_fini(p_poids_brut) AND public.terrain_nombre_fini(p_tare)) THEN
    RAISE EXCEPTION 'poids_invalide : poids non fini (NaN ou Infinity) refuse' USING ERRCODE = '22023';
  END IF;
  IF (p_poids_net IS NOT NULL AND p_poids_net <= 0) OR (p_poids_brut IS NOT NULL AND p_poids_brut <= 0)
     OR (p_tare IS NOT NULL AND p_tare <= 0) THEN
    RAISE EXCEPTION 'poids_invalide : un poids saisi est strictement positif' USING ERRCODE = '22023';
  END IF;
  IF (p_poids_brut IS NULL) <> (p_tare IS NULL) THEN
    RAISE EXCEPTION 'poids_incomplets : brut et tare se saisissent ensemble' USING ERRCODE = '22023';
  END IF;
  IF p_poids_net IS NULL AND p_poids_brut IS NULL THEN
    RAISE EXCEPTION 'poids_incomplets : poids net, ou brut et tare, requis' USING ERRCODE = '22023';
  END IF;
  IF p_poids_brut IS NOT NULL AND p_tare >= p_poids_brut THEN
    RAISE EXCEPTION 'poids_incoherents : la tare doit etre inferieure au brut' USING ERRCODE = '22023';
  END IF;
  IF p_poids_net IS NOT NULL AND p_poids_brut IS NOT NULL AND p_poids_net <> p_poids_brut - p_tare THEN
    RAISE EXCEPTION 'poids_incoherents : net (%) different de brut moins tare (%)', p_poids_net, p_poids_brut - p_tare USING ERRCODE = '22023';
  END IF;
  -- Meme numero deja declare pour ce camion (non rejete) : consigne, jamais refuse ni fusionne.
  v_camion := public.gps_camion_a((public.gps_appareil_requete()).id, coalesce(p_capture_le, now()));
  IF v_camion IS NOT NULL AND EXISTS (
       SELECT 1 FROM public.evenements_operationnels e
        WHERE e.type = 'ticket_pesee' AND e.vehicle_id = v_camion AND e.statut NOT IN ('rejete', 'doublon')
          AND lower(e.donnees ->> 'numero_ticket') = lower(v_numero)) THEN
    v_incoherences := v_incoherences || to_jsonb('numero_ticket_deja_declare'::text);
  END IF;
  v_donnees := jsonb_strip_nulls(jsonb_build_object('numero_ticket', v_numero, 'unite_poids', v_unite,
    'poids_net', p_poids_net, 'poids_brut', p_poids_brut, 'tare', p_tare, 'incoherences', v_incoherences));
  RETURN public.terrain_saisie_creer('ticket_pesee', p_client_id, p_capture_le, p_description, v_donnees,
    p_latitude, p_longitude, p_precision_m, p_position_capture_le, p_trip_id, p_driver_id);
END;
$$;

-- Releve de compteur (J1 kilometres, heures pour un engin au pointage) : valeur lue au
-- compteur ; une valeur inferieure au dernier releve de la meme unite est consignee.
CREATE OR REPLACE FUNCTION public.appareil_declarer_releve_compteur(
  p_client_id uuid, p_capture_le timestamptz, p_unite text, p_valeur numeric, p_moment text,
  p_description text DEFAULT NULL,
  p_latitude double precision DEFAULT NULL, p_longitude double precision DEFAULT NULL, p_precision_m numeric DEFAULT NULL,
  p_position_capture_le timestamptz DEFAULT NULL, p_trip_id uuid DEFAULT NULL, p_driver_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid := public.terrain_saisie_existante(p_client_id, 'releve_compteur');
  v_unite text := lower(btrim(coalesce(p_unite, '')));
  v_moment text := lower(btrim(coalesce(p_moment, '')));
  v_camion uuid; v_prec numeric; v_suiv numeric; v_incoherences jsonb := '[]'::jsonb; v_donnees jsonb;
BEGIN
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;
  IF v_unite NOT IN ('km', 'heure') THEN
    RAISE EXCEPTION 'corps_invalide : unite km ou heure requise' USING ERRCODE = '22023';
  END IF;
  IF v_moment NOT IN ('prise_de_poste', 'fin_de_poste', 'plein_carburant', 'autre') THEN
    RAISE EXCEPTION 'corps_invalide : moment du releve inconnu (%)', p_moment USING ERRCODE = '22023';
  END IF;
  IF p_valeur IS NULL OR NOT public.terrain_nombre_fini(p_valeur) OR p_valeur < 0 THEN
    RAISE EXCEPTION 'valeur_invalide : valeur du compteur requise, finie, positive ou nulle' USING ERRCODE = '22023';
  END IF;
  v_camion := public.gps_camion_a((public.gps_appareil_requete()).id, coalesce(p_capture_le, now()));
  IF v_camion IS NOT NULL AND p_capture_le IS NOT NULL THEN
    -- Releves arrives dans le desordre (file hors ligne) : comparaison au precedent ET au suivant.
    SELECT (e.donnees ->> 'valeur')::numeric INTO v_prec
      FROM public.evenements_operationnels e
     WHERE e.type = 'releve_compteur' AND e.vehicle_id = v_camion AND e.donnees ->> 'unite' = v_unite
       AND e.statut NOT IN ('rejete', 'doublon') AND e.capture_le <= p_capture_le
     ORDER BY e.capture_le DESC LIMIT 1;
    IF v_prec IS NOT NULL AND p_valeur < v_prec THEN
      v_incoherences := v_incoherences || to_jsonb('compteur_inferieur_au_releve_precedent'::text);
    END IF;
    SELECT (e.donnees ->> 'valeur')::numeric INTO v_suiv
      FROM public.evenements_operationnels e
     WHERE e.type = 'releve_compteur' AND e.vehicle_id = v_camion AND e.donnees ->> 'unite' = v_unite
       AND e.statut NOT IN ('rejete', 'doublon') AND e.capture_le > p_capture_le
     ORDER BY e.capture_le ASC LIMIT 1;
    IF v_suiv IS NOT NULL AND p_valeur > v_suiv THEN
      v_incoherences := v_incoherences || to_jsonb('compteur_superieur_au_releve_suivant'::text);
    END IF;
  END IF;
  v_donnees := jsonb_strip_nulls(jsonb_build_object('unite', v_unite, 'valeur', p_valeur, 'moment', v_moment,
    'valeur_precedente', CASE WHEN v_prec IS NOT NULL AND p_valeur < v_prec THEN v_prec END,
    'valeur_suivante', CASE WHEN v_suiv IS NOT NULL AND p_valeur > v_suiv THEN v_suiv END, 'incoherences', v_incoherences));
  RETURN public.terrain_saisie_creer('releve_compteur', p_client_id, p_capture_le, p_description, v_donnees,
    p_latitude, p_longitude, p_precision_m, p_position_capture_le, p_trip_id, p_driver_id);
END;
$$;

-- Carburant recu par l'engin (J2) : litres servis ; numero du bon et compteur facultatifs.
CREATE OR REPLACE FUNCTION public.appareil_declarer_reception_carburant(
  p_client_id uuid, p_capture_le timestamptz, p_litres numeric,
  p_numero_bon text DEFAULT NULL, p_compteur numeric DEFAULT NULL, p_unite_compteur text DEFAULT NULL,
  p_description text DEFAULT NULL,
  p_latitude double precision DEFAULT NULL, p_longitude double precision DEFAULT NULL, p_precision_m numeric DEFAULT NULL,
  p_position_capture_le timestamptz DEFAULT NULL, p_trip_id uuid DEFAULT NULL, p_driver_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid := public.terrain_saisie_existante(p_client_id, 'reception_carburant');
  v_bon text := nullif(btrim(coalesce(p_numero_bon, '')), '');
  v_unite text := nullif(lower(btrim(coalesce(p_unite_compteur, ''))), '');
BEGIN
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;
  IF NOT (public.terrain_nombre_fini(p_litres) AND public.terrain_nombre_fini(p_compteur)) THEN
    RAISE EXCEPTION 'valeur_invalide : nombre non fini (NaN ou Infinity) refuse' USING ERRCODE = '22023';
  END IF;
  IF p_litres IS NULL OR p_litres <= 0 THEN
    RAISE EXCEPTION 'valeur_invalide : litres recus requis, strictement positifs' USING ERRCODE = '22023';
  END IF;
  IF v_bon IS NOT NULL AND NOT public.terrain_reference_valide(v_bon) THEN
    RAISE EXCEPTION 'corps_invalide : numero de bon de 50 caracteres au plus' USING ERRCODE = '22023';
  END IF;
  IF (p_compteur IS NULL) <> (v_unite IS NULL) THEN
    RAISE EXCEPTION 'corps_invalide : compteur et unite du compteur se saisissent ensemble' USING ERRCODE = '22023';
  END IF;
  IF v_unite IS NOT NULL AND v_unite NOT IN ('km', 'heure') THEN
    RAISE EXCEPTION 'corps_invalide : unite du compteur km ou heure' USING ERRCODE = '22023';
  END IF;
  IF p_compteur IS NOT NULL AND p_compteur < 0 THEN
    RAISE EXCEPTION 'valeur_invalide : compteur positif ou nul' USING ERRCODE = '22023';
  END IF;
  RETURN public.terrain_saisie_creer('reception_carburant', p_client_id, p_capture_le, p_description,
    jsonb_strip_nulls(jsonb_build_object('litres', p_litres, 'numero_bon', v_bon, 'compteur', p_compteur, 'unite_compteur', v_unite)),
    p_latitude, p_longitude, p_precision_m, p_position_capture_le, p_trip_id, p_driver_id);
END;
$$;

-- Immobilisation (J2) : debut avec sa cause, fin. Aucune immobilisation n'est ouverte ni
-- cloturee : l'evenement est rattache par une personne (declarer_immobilisation, D-022).
CREATE OR REPLACE FUNCTION public.appareil_declarer_immobilisation(
  p_client_id uuid, p_phase text, p_capture_le timestamptz, p_cause text DEFAULT NULL,
  p_description text DEFAULT NULL,
  p_latitude double precision DEFAULT NULL, p_longitude double precision DEFAULT NULL, p_precision_m numeric DEFAULT NULL,
  p_position_capture_le timestamptz DEFAULT NULL, p_driver_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid := public.terrain_saisie_existante(p_client_id, 'immobilisation_' || lower(btrim(coalesce(p_phase, ''))));
  v_phase text := lower(btrim(coalesce(p_phase, '')));
  v_cause text := nullif(lower(btrim(coalesce(p_cause, ''))), '');
  v_camion uuid; v_dernier text; v_incoherences jsonb := '[]'::jsonb; v_ouverte boolean;
BEGIN
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;
  IF v_phase NOT IN ('debut', 'fin') THEN
    RAISE EXCEPTION 'parametre_manquant : phase debut ou fin requise' USING ERRCODE = '22023';
  END IF;
  IF v_phase = 'debut' AND v_cause IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : cause requise au debut d''une immobilisation' USING ERRCODE = '22023';
  END IF;
  IF v_cause IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.terrain_causes_immobilisation() c WHERE c.code = v_cause) THEN
    RAISE EXCEPTION 'corps_invalide : cause d''immobilisation inconnue (%)', p_cause USING ERRCODE = '22023';
  END IF;
  v_camion := public.gps_camion_a((public.gps_appareil_requete()).id, coalesce(p_capture_le, now()));
  IF v_camion IS NOT NULL AND p_capture_le IS NOT NULL THEN
    SELECT e.type INTO v_dernier FROM public.evenements_operationnels e
     WHERE e.vehicle_id = v_camion AND e.type IN ('immobilisation_debut', 'immobilisation_fin')
       AND e.statut NOT IN ('rejete', 'doublon') AND e.capture_le <= p_capture_le
     ORDER BY e.capture_le DESC LIMIT 1;
    IF v_phase = 'fin' AND v_dernier IS DISTINCT FROM 'immobilisation_debut' THEN
      v_incoherences := v_incoherences || to_jsonb('aucun_debut_declare'::text);
    ELSIF v_phase = 'debut' AND v_dernier = 'immobilisation_debut' THEN
      v_incoherences := v_incoherences || to_jsonb('debut_deja_declare'::text);
    END IF;
    SELECT EXISTS (SELECT 1 FROM public.immobilisations i WHERE i.vehicle_id = v_camion AND i.statut = 'ouverte') INTO v_ouverte;
  END IF;
  RETURN public.terrain_saisie_creer('immobilisation_' || v_phase, p_client_id, p_capture_le, p_description,
    jsonb_strip_nulls(jsonb_build_object('phase', v_phase, 'cause', v_cause, 'immobilisation_ouverte_au_serveur', v_ouverte,
      'incoherences', v_incoherences)),
    p_latitude, p_longitude, p_precision_m, p_position_capture_le, NULL, p_driver_id);
END;
$$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.appareil_declarer_ticket_pesee(uuid, timestamptz, text, text, numeric, numeric, numeric, text, double precision, double precision, numeric, timestamptz, uuid, uuid)',
    'public.appareil_declarer_releve_compteur(uuid, timestamptz, text, numeric, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)',
    'public.appareil_declarer_reception_carburant(uuid, timestamptz, numeric, text, numeric, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)',
    'public.appareil_declarer_immobilisation(uuid, text, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid)'] LOOP
    -- Aucun appel RPC direct (revue M-2) : seulement par appareil_synchroniser (garde de version D-210,
    -- archive sync_mobile_operations). L'APK n'appelle ces fonctions que par la porte (Routes.kt).
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon, authenticated', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', f);
  END LOOP;
END $$;

COMMENT ON FUNCTION public.appareil_declarer_ticket_pesee(uuid, timestamptz, text, text, numeric, numeric, numeric, text, double precision, double precision, numeric, timestamptz, uuid, uuid) IS
  'D-221 : ticket de pesee declare par la tablette (jeton X-SIGTB-Jeton) ; evenement a qualifier, rattache par une personne ; aucun ticket cree.';
COMMENT ON FUNCTION public.appareil_declarer_releve_compteur(uuid, timestamptz, text, numeric, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid) IS
  'D-221 : releve de compteur (km ou heures) declare par la tablette ; baisse consignee, jamais corrigee.';
COMMENT ON FUNCTION public.appareil_declarer_reception_carburant(uuid, timestamptz, numeric, text, numeric, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid) IS
  'D-221 : carburant recu par l''engin, declare par la tablette ; aucune ligne de distribution creee.';
COMMENT ON FUNCTION public.appareil_declarer_immobilisation(uuid, text, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid) IS
  'D-221 : debut (avec cause) ou fin d''immobilisation declare par la tablette ; aucune immobilisation ouverte ni cloturee.';

-- 4. Liste blanche : appareil seulement ----------------------------------------------------------
INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision, emetteurs) VALUES
  ('appareil_declarer_ticket_pesee', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Ticket de pesee declare par la tablette (numero, poids, photo du ticket) : evenement a qualifier', 'D-221', ARRAY['appareil']),
  ('appareil_declarer_releve_compteur', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Releve de compteur (km ou heures) declare par la tablette : evenement a qualifier', 'D-221', ARRAY['appareil']),
  ('appareil_declarer_reception_carburant', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Carburant recu par l''engin, declare par la tablette (litres, bon, compteur) : evenement a qualifier', 'D-221', ARRAY['appareil']),
  ('appareil_declarer_immobilisation', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Debut ou fin d''immobilisation declare par la tablette : evenement a qualifier', 'D-221', ARRAY['appareil'])
ON CONFLICT (fonction) DO UPDATE SET famille = EXCLUDED.famille, regle_conflit = EXCLUDED.regle_conflit,
  codes_conflit = EXCLUDED.codes_conflit, description = EXCLUDED.description, decision = EXCLUDED.decision, emetteurs = EXCLUDED.emetteurs;

-- 5. Listes de choix de la tablette ----------------------------------------------------------------
-- Lues par le jeton ; bornees au camion associe a l'appareil. La tablette en garde une
-- copie datee (serveur_le) et l'affiche comme telle hors connexion.
CREATE OR REPLACE FUNCTION public.appareil_listes_terrain()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_camion uuid := public.gps_camion_a(d.id, now());
  v public.vehicles;
BEGIN
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO v FROM public.vehicles WHERE id = v_camion;
  RETURN jsonb_build_object(
    'serveur_le', now(),
    'vehicule', jsonb_build_object('id', v.id, 'immatriculation', v.registration),
    'causes_immobilisation', (SELECT jsonb_agg(jsonb_build_object('code', c.code, 'libelle', c.libelle))
                                FROM public.terrain_causes_immobilisation() c),
    'unites_compteur', jsonb_build_array(jsonb_build_object('code', 'km', 'libelle', 'Kilometres'),
                                         jsonb_build_object('code', 'heure', 'libelle', 'Heures moteur')),
    'moments_releve', jsonb_build_array(jsonb_build_object('code', 'prise_de_poste', 'libelle', 'Prise de poste'),
                                        jsonb_build_object('code', 'fin_de_poste', 'libelle', 'Fin de poste'),
                                        jsonb_build_object('code', 'plein_carburant', 'libelle', 'Plein de carburant'),
                                        jsonb_build_object('code', 'autre', 'libelle', 'Autre')),
    'unites_poids', jsonb_build_array(jsonb_build_object('code', 't', 'libelle', 'Tonnes'),
                                      jsonb_build_object('code', 'kg', 'libelle', 'Kilogrammes')),
    'voyages', coalesce((SELECT jsonb_agg(jsonb_build_object('id', x.id, 'reference', x.reference, 'etat', x.etat,
                                                             'date_prevue', x.planned_date) ORDER BY x.created_at DESC)
                           FROM (SELECT tr.id, tr.reference, tr.etat, tr.planned_date, tr.created_at
                                   FROM public.trips tr
                                  WHERE tr.vehicle_id = v_camion AND tr.planned_date >= current_date - 1
                                  ORDER BY tr.created_at DESC NULLS LAST LIMIT 20) x), '[]'::jsonb));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_listes_terrain() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.appareil_listes_terrain() TO anon, authenticated, service_role;
COMMENT ON FUNCTION public.appareil_listes_terrain() IS
  'D-221 : listes de choix de la tablette (causes d''immobilisation de immobilisations.cause, unites, moments, voyages recents du camion associe), avec l''heure du serveur ; jeton exige.';
