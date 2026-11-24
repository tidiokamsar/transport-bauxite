/*
  # Etapes de la rotation declarees par la tablette, confirmees par le bureau (D-213)

  Existant verifie avant creation (cartographie, CDC 33) :
  - cycle du voyage : `trips.etat` ne change que par `avancer_voyage`
    (derniere definition : 20261201170000_voyages_acceptation_tonnes), garde
    `trips_garde_cycle`, transitions `transition_voyage_autorisee`
    (20261110120000, seule definition), journal `trip_events` ; droit
    d'ecriture `trips` ou administrateur, perimetre par le declencheur
    `garde_perimetre` (site de depart ou d'arrivee) ;
  - declarations de la tablette : `evenements_operationnels` (D-159,
    20261203110000), evenement a qualifier par une personne, idempotence
    (emetteur, client_id) ; saisies structurees D-221 (20261222090000) atteintes
    seulement par la porte `appareil_synchroniser` (liste blanche, emetteur
    `appareil`), `terrain_saisie_existante`, `terrain_nombre_fini` ;
  - objet service de la tablette `gps_objet_service` (20261203090000, seule
    definition) : porte deja `trip_id`, voyage engage du camion et du
    chauffeur du service ;
  - centre de controle : un dossier s'ouvre a l'insertion de tout evenement a
    qualifier (`dossier_ouvrir_evenement`, 20261203120000, seule definition).

  Ce lot (chantier 1 du proprietaire) : le chauffeur declare depuis la
  tablette les etapes de sa rotation ; le pointeur ou le chef d'exploitation
  les confirme en un clic. Une declaration est un EVENEMENT A QUALIFIER, jamais
  une ecriture metier : la tablette ne fait pas avancer le voyage (D-221). Le
  voyage n'avance que par une personne du bureau, sous son identite, par
  `avancer_voyage`, a l'heure de capture de la declaration ; ou la
  declaration est rejetee avec un motif.

  1. Type d'evenement `etape_voyage` (module trips, a qualifier).
  2. `terrain_voyage_engage(camion, chauffeur)` (interne) : voyage engage du
     camion, meme regle que l'objet service ; `gps_objet_service` l'emploie et
     ajoute, sans retirer aucun champ lu par l'APK 0.2.0 : `trip_reference`,
     `trip_etat`, `etapes_en_attente` (declarations non encore confirmees, dans
     l'ordre de capture) et `derniere_etape_rejetee` (motif du bureau).
  3. `appareil_declarer_etape_voyage` : jeton exige, camion de l'association
     a l'heure de capture, chauffeur du service ouvert (refus sans service),
     voyage engage derive par le serveur (le voyage envoye par la tablette
     n'est qu'un controle : different = refus), site = site de depart du
     voyage (jamais vehicles.site_id : les camions servent tous les sites),
     heure de capture et position conservees, precision par
     `terrain_nombre_fini`, idempotence `terrain_saisie_existante`. L'etape
     demandee doit etre une transition permise depuis l'etat EFFECTIF du
     voyage : son etat courant, ou la derniere etape declaree encore en
     attente (le chauffeur enchaine hors ligne). Etapes declarables : AT_LOADING,
     LOADING, LOADED, IN_TRANSIT, AT_DESTINATION, UNLOADING, DELIVERED ; les
     pesees (brut et tare) et les exceptions (motif) restent au bureau.
     service_role seulement : atteinte par `appareil_synchroniser` (liste
     blanche, emetteur appareil). Refus metier lisible (22023, P0001).
  4. Bureau : `confirmer_etape_voyage` (avancer_voyage sous l'identite du
     confirmateur, heure de capture comme heure de l'etape, evenement qualifie
     et rattache au voyage, journal) et `rejeter_etape_voyage` (motif de 5
     caracteres au moins). Droit d'ecriture `trips` ou administrateur,
     perimetre `voyage_permis` ; SECURITY DEFINER, search_path vide.
  5. Lecture `v_etapes_voyage_a_confirmer` (file du bureau : voyage, camion,
     chauffeur, etape, heure, position masquee hors D-151, ecarts).
  6. `dossier_ouvrir_evenement` : reprise de 20261203120000 ; une etape
     declaree n'ouvre pas de dossier au centre de controle (sa file est
     `v_etapes_voyage_a_confirmer`), le reste est inchange.

  Additive et idempotente (CREATE OR REPLACE, ON CONFLICT ; aucune table,
  aucune ligne existante modifiee).
*/

-- 1. Type d'evenement -------------------------------------------------------------------------
INSERT INTO public.evenements_types (type, libelle, sources, module, gravite_defaut, qualification_requise, declarable_terrain, decision) VALUES
  ('etape_voyage', 'Etape du voyage declaree', ARRAY['chauffeur'], 'trips', 'information', true, true, 'D-213')
ON CONFLICT (type) DO UPDATE SET libelle = EXCLUDED.libelle, sources = EXCLUDED.sources, module = EXCLUDED.module,
  gravite_defaut = EXCLUDED.gravite_defaut, qualification_requise = EXCLUDED.qualification_requise,
  declarable_terrain = EXCLUDED.declarable_terrain, decision = EXCLUDED.decision;

-- Etapes que la tablette peut declarer (ni pesee, ni exception, ni etape administrative).
CREATE OR REPLACE FUNCTION public.etapes_voyage_declarables()
RETURNS text[]
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT ARRAY['AT_LOADING', 'LOADING', 'LOADED', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'DELIVERED'];
$$;
REVOKE EXECUTE ON FUNCTION public.etapes_voyage_declarables() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.etapes_voyage_declarables() TO service_role;

-- 2. Voyage engage du camion ------------------------------------------------------------------
-- Meme regle que l'objet service (20261203090000) : camion, chauffeur du service si connu,
-- etat engage (affecte a pese a l'arrivee), le plus recent.
CREATE OR REPLACE FUNCTION public.terrain_voyage_engage(p_camion uuid, p_driver uuid)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT t.id FROM public.trips t
   WHERE p_camion IS NOT NULL AND t.vehicle_id = p_camion AND (p_driver IS NULL OR t.driver_id = p_driver)
     AND t.etat IN ('ASSIGNED', 'AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN')
   ORDER BY t.planned_date DESC NULLS LAST, t.created_at DESC NULLS LAST LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_voyage_engage(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_voyage_engage(uuid, uuid) TO service_role;

-- Etapes declarees d'un voyage, encore a confirmer, dans l'ordre de capture.
CREATE OR REPLACE FUNCTION public.terrain_etapes_en_attente(p_trip uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('evenement_id', e.id, 'etape', e.donnees ->> 'etape', 'capture_le', e.capture_le)
                            ORDER BY e.capture_le, e.recu_le), '[]'::jsonb)
    FROM public.evenements_operationnels e
   WHERE p_trip IS NOT NULL AND e.type = 'etape_voyage' AND e.trip_id = p_trip AND e.statut = 'a_qualifier';
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_etapes_en_attente(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_etapes_en_attente(uuid) TO service_role;

-- Objet service : reprise de 20261203090000 (seule definition). D-213 : voyage engage par
-- terrain_voyage_engage (meme requete) ; champs ajoutes trip_reference, trip_etat,
-- etapes_en_attente, derniere_etape_rejetee. Aucun champ existant retire ni renomme.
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
  v_driver uuid; a record; v_trip uuid; tr public.trips; v_rejet jsonb;
BEGIN
  v_driver := coalesce(s.driver_id, p_driver);
  SELECT NULL::uuid AS poste_id, NULL::timestamptz AS fin_prevue_le, NULL::text AS poste_libelle INTO a;
  IF v_driver IS NOT NULL AND v_camion IS NOT NULL THEN
    SELECT * INTO a FROM public.gps_poste_affectation(v_driver, v_camion);
  END IF;
  v_trip := public.terrain_voyage_engage(v_camion, v_driver);
  IF v_trip IS NOT NULL THEN
    SELECT * INTO tr FROM public.trips WHERE id = v_trip;
    -- Dernier rejet posterieur a la derniere etape du voyage : la tablette affiche son motif.
    SELECT jsonb_build_object('etape', e.donnees ->> 'etape', 'motif', e.motif_rejet, 'rejete_le', e.qualifie_le) INTO v_rejet
      FROM public.evenements_operationnels e
     WHERE e.type = 'etape_voyage' AND e.trip_id = v_trip AND e.statut = 'rejete'
       AND e.qualifie_le >= coalesce((SELECT max(te.enregistre_le) FROM public.trip_events te WHERE te.trip_id = v_trip), '-infinity'::timestamptz)
     ORDER BY e.qualifie_le DESC LIMIT 1;
  END IF;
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
    'trip_reference', tr.reference,
    'trip_etat', tr.etat,
    'etapes_en_attente', public.terrain_etapes_en_attente(v_trip),
    'derniere_etape_rejetee', v_rejet,
    'serveur_le', now());
END;
$$;

-- 3. Declaration de la tablette ----------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.appareil_declarer_etape_voyage(
  p_client_id uuid, p_capture_le timestamptz, p_etape text,
  p_description text DEFAULT NULL,
  p_latitude double precision DEFAULT NULL, p_longitude double precision DEFAULT NULL, p_precision_m numeric DEFAULT NULL,
  p_position_capture_le timestamptz DEFAULT NULL, p_trip_id uuid DEFAULT NULL, p_driver_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_id uuid := public.terrain_saisie_existante(p_client_id, 'etape_voyage');
  v_etape text := upper(btrim(coalesce(p_etape, '')));
  v_desc text := nullif(btrim(coalesce(p_description, '')), '');
  v_emetteur text := 'appareil:' || d.id::text;
  v_camion uuid; s public.services_appareil; v_trip uuid; tr public.trips;
  v_attente_etape text; v_attente_le timestamptz; v_base text;
  v_incoherences jsonb := '[]'::jsonb; v_donnees jsonb;
BEGIN
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;
  IF NOT (v_etape = ANY (public.etapes_voyage_declarables())) THEN
    RAISE EXCEPTION 'etape_inconnue : etape non declarable par la tablette (%)', p_etape USING ERRCODE = '22023';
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
    RAISE EXCEPTION 'coordonnees_invalides : latitude et longitude ensemble, finies, dans leurs bornes' USING ERRCODE = '22023';
  END IF;
  IF p_latitude IS NOT NULL AND p_position_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture de la position requise avec la position' USING ERRCODE = '22023';
  END IF;
  IF NOT public.terrain_nombre_fini(p_precision_m) OR (p_precision_m IS NOT NULL AND p_precision_m < 0) THEN
    RAISE EXCEPTION 'corps_invalide : precision finie et positive requise' USING ERRCODE = '22023';
  END IF;

  v_camion := public.gps_camion_a(d.id, p_capture_le);
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion a l''heure de capture' USING ERRCODE = 'P0001';
  END IF;
  s := public.gps_service_appareil_a(d.id, p_capture_le);
  IF s.id IS NULL THEN
    RAISE EXCEPTION 'service_non_ouvert : aucun service chauffeur ouvert sur la tablette a l''heure de capture' USING ERRCODE = 'P0001';
  END IF;
  v_trip := public.terrain_voyage_engage(v_camion, s.driver_id);
  IF v_trip IS NULL THEN
    RAISE EXCEPTION 'aucun_voyage_engage : aucun voyage affecte a ce camion et a ce chauffeur' USING ERRCODE = 'P0001';
  END IF;
  IF p_trip_id IS NOT NULL AND p_trip_id IS DISTINCT FROM v_trip THEN
    RAISE EXCEPTION 'voyage_different : le voyage engage du camion a change depuis la declaration' USING ERRCODE = '22023';
  END IF;

  -- Une declaration a la fois par voyage : l'etat effectif est lu sans concurrence.
  PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.etape_voyage.' || v_trip::text, 0));
  SELECT * INTO tr FROM public.trips WHERE id = v_trip;
  SELECT e.donnees ->> 'etape', e.capture_le INTO v_attente_etape, v_attente_le
    FROM public.evenements_operationnels e
   WHERE e.type = 'etape_voyage' AND e.trip_id = v_trip AND e.statut = 'a_qualifier'
   ORDER BY e.capture_le DESC, e.recu_le DESC LIMIT 1;
  IF v_attente_le IS NOT NULL AND p_capture_le < v_attente_le THEN
    RAISE EXCEPTION 'ordre_etapes : etape anterieure a l''etape % deja declaree', v_attente_etape USING ERRCODE = '22023';
  END IF;
  v_base := coalesce(v_attente_etape, tr.etat);
  IF v_base = v_etape THEN
    RAISE EXCEPTION 'etape_deja_declaree : etape % deja % ; attendre la confirmation du pointeur', v_etape,
      CASE WHEN v_attente_etape IS NOT NULL THEN 'declaree' ELSE 'enregistree' END USING ERRCODE = '22023';
  END IF;
  IF NOT public.transition_voyage_autorisee(v_base, v_etape) THEN
    RAISE EXCEPTION 'etape_non_permise : depuis l''etat %, l''etape % n''est pas permise', v_base, v_etape USING ERRCODE = '22023';
  END IF;

  IF p_driver_id IS NOT NULL AND p_driver_id IS DISTINCT FROM s.driver_id THEN
    v_incoherences := v_incoherences || to_jsonb('chauffeur_different_du_service'::text);
  END IF;
  v_donnees := jsonb_strip_nulls(jsonb_build_object('etape', v_etape, 'etat_depuis', v_base, 'etat_voyage_a_la_reception', tr.etat,
    'chauffeur_declare', CASE WHEN p_driver_id IS DISTINCT FROM s.driver_id THEN p_driver_id END));
  IF jsonb_array_length(v_incoherences) > 0 THEN
    v_donnees := v_donnees || jsonb_build_object('incoherences', v_incoherences);
  END IF;

  INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, trip_id, service_id, appareil_id,
    site_id, description, donnees, latitude, longitude, precision_m, position_capture_le, capture_le, auteur, emetteur, client_id, statut)
  VALUES ('etape_voyage', 'chauffeur', 'information', 'trips', v_camion, s.driver_id, v_trip, s.id, d.id,
    tr.departure_site_id, v_desc, v_donnees, p_latitude, p_longitude, p_precision_m,
    CASE WHEN p_latitude IS NOT NULL THEN p_position_capture_le END, p_capture_le, NULL, v_emetteur, p_client_id::text, 'a_qualifier')
  ON CONFLICT (emetteur, client_id) WHERE client_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    RETURN public.terrain_saisie_existante(p_client_id, 'etape_voyage');
  END IF;
  PERFORM public.evenement_journaliser(v_id, 'creation', NULL,
    jsonb_build_object('type', 'etape_voyage', 'etape', v_etape, 'source', 'chauffeur', 'appareil_id', d.id, 'vehicle_id', v_camion,
                       'trip_id', v_trip, 'capture_le', p_capture_le), NULL);
  UPDATE public.iot_devices SET derniere_communication = now() WHERE id = d.id;
  RETURN v_id;
END;
$$;
-- Aucun appel RPC direct : seulement par appareil_synchroniser (garde de version D-210, archive).
REVOKE EXECUTE ON FUNCTION public.appareil_declarer_etape_voyage(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.appareil_declarer_etape_voyage(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)
  TO service_role;
COMMENT ON FUNCTION public.appareil_declarer_etape_voyage(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid) IS
  'D-213 : etape de la rotation declaree par la tablette (jeton X-SIGTB-Jeton) ; evenement a qualifier, le voyage n''avance que par confirmer_etape_voyage.';

INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision, emetteurs) VALUES
  ('appareil_declarer_etape_voyage', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Etape de la rotation declaree par le chauffeur (tablette) : a confirmer par le pointeur, le voyage n''avance pas seul', 'D-213', ARRAY['appareil'])
ON CONFLICT (fonction) DO UPDATE SET famille = EXCLUDED.famille, regle_conflit = EXCLUDED.regle_conflit,
  codes_conflit = EXCLUDED.codes_conflit, description = EXCLUDED.description, decision = EXCLUDED.decision, emetteurs = EXCLUDED.emetteurs;

-- 4. Confirmation et rejet par le bureau ---------------------------------------------------------
-- Etape declaree a traiter : droit d'ecriture des voyages (celui d'avancer_voyage), voyage du
-- perimetre, declaration encore a confirmer. Verrouillee pour la decision.
CREATE OR REPLACE FUNCTION public.etape_voyage_a_traiter(p_id uuid)
RETURNS public.evenements_operationnels
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE e public.evenements_operationnels;
BEGIN
  IF NOT (public.has_module_write('trips') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO e FROM public.evenements_operationnels WHERE id = p_id AND type = 'etape_voyage' FOR UPDATE;
  IF NOT FOUND OR e.trip_id IS NULL OR NOT public.voyage_permis(e.trip_id) THEN
    RAISE EXCEPTION 'Etape declaree introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF e.statut <> 'a_qualifier' THEN
    RAISE EXCEPTION 'Etape deja traitee (%)', e.statut USING ERRCODE = '22023';
  END IF;
  RETURN e;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.etape_voyage_a_traiter(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.etape_voyage_a_traiter(uuid) TO service_role;

-- Confirmer : le voyage avance par avancer_voyage, sous l'identite du confirmateur, a l'heure
-- de capture de la declaration ; la declaration est qualifiee et rattachee au voyage.
CREATE OR REPLACE FUNCTION public.confirmer_etape_voyage(p_id uuid, p_commentaire text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  e public.evenements_operationnels := public.etape_voyage_a_traiter(p_id);
  v_etape text := e.donnees ->> 'etape';
  v_comm text := nullif(btrim(coalesce(p_commentaire, '')), '');
  v_avant text; v_evt uuid;
BEGIN
  IF v_comm IS NOT NULL AND char_length(v_comm) > 500 THEN
    RAISE EXCEPTION 'Commentaire de 500 caracteres au plus' USING ERRCODE = '22023';
  END IF;
  SELECT etat INTO v_avant FROM public.trips WHERE id = e.trip_id FOR UPDATE;
  IF NOT public.transition_voyage_autorisee(v_avant, v_etape) THEN
    RAISE EXCEPTION 'Le voyage est a l''etat % : l''etape % ne peut pas etre confirmee (confirmer d''abord les etapes precedentes, ou rejeter)',
      v_avant, v_etape USING ERRCODE = '22023';
  END IF;
  PERFORM public.avancer_voyage(e.trip_id, v_etape, e.capture_le,
    'Etape declaree par la tablette (evenement ' || e.id::text || '), confirmee par le bureau' || coalesce(' : ' || v_comm, ''),
    '{}'::jsonb);
  SELECT te.id INTO v_evt FROM public.trip_events te
   WHERE te.trip_id = e.trip_id AND te.etat_avant = v_avant AND te.etat_apres = v_etape AND te.enregistre_le = now()
   ORDER BY te.survenu_le DESC LIMIT 1;
  UPDATE public.evenements_operationnels
     SET statut = 'qualifie', commentaire_qualification = v_comm, qualifie_par = auth.uid(), qualifie_le = now(),
         objet_type = 'voyage', objet_id = e.trip_id, rattache_par = auth.uid(), rattache_le = now()
   WHERE id = e.id;
  PERFORM public.evenement_journaliser(e.id, 'qualification', jsonb_build_object('statut', e.statut),
    jsonb_build_object('statut', 'qualifie', 'decision', 'confirmee'), v_comm);
  PERFORM public.evenement_journaliser(e.id, 'rattachement', jsonb_build_object('etat_voyage', v_avant),
    jsonb_build_object('objet_type', 'voyage', 'objet_id', e.trip_id, 'etape', v_etape, 'trip_event_id', v_evt), v_comm);
  RETURN v_evt;
END;
$$;

CREATE OR REPLACE FUNCTION public.rejeter_etape_voyage(p_id uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  e public.evenements_operationnels := public.etape_voyage_a_traiter(p_id);
  v_motif text := btrim(coalesce(p_motif, ''));
BEGIN
  IF char_length(v_motif) < 5 OR char_length(v_motif) > 500 THEN
    RAISE EXCEPTION 'Motif de rejet obligatoire (5 a 500 caracteres)' USING ERRCODE = '22023';
  END IF;
  UPDATE public.evenements_operationnels SET statut = 'rejete', motif_rejet = v_motif, qualifie_par = auth.uid(), qualifie_le = now()
   WHERE id = e.id;
  PERFORM public.evenement_journaliser(e.id, 'rejet', jsonb_build_object('statut', e.statut),
    jsonb_build_object('statut', 'rejete', 'etape', e.donnees ->> 'etape'), v_motif);
END;
$$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['public.confirmer_etape_voyage(uuid, text)', 'public.rejeter_etape_voyage(uuid, text)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role', f);
  END LOOP;
END $$;
COMMENT ON FUNCTION public.confirmer_etape_voyage(uuid, text) IS
  'D-213 : confirme une etape declaree par la tablette ; avancer_voyage sous l''identite du confirmateur, heure de capture ; renvoie l''evenement du voyage cree.';
COMMENT ON FUNCTION public.rejeter_etape_voyage(uuid, text) IS
  'D-213 : rejette une etape declaree par la tablette avec un motif ; le voyage ne change pas.';

-- 5. File du bureau ---------------------------------------------------------------------------------
-- Lecture : lecteurs des voyages (ou administrateur), perimetre du VOYAGE (voyage_permis,
-- meme regle que la confirmation) ; pas de perimetre par le site du camion (les camions
-- servent tous les sites). Position visible seulement pour les lecteurs des positions (D-151).
CREATE OR REPLACE VIEW public.v_etapes_voyage_a_confirmer WITH (security_barrier = true) AS
SELECT e.id, e.trip_id, tr.reference AS trip_reference, tr.etat AS etat_voyage,
       e.donnees ->> 'etape' AS etape, e.donnees ->> 'etat_depuis' AS etat_depuis,
       public.transition_voyage_autorisee(tr.etat, e.donnees ->> 'etape') AS confirmable,
       (SELECT count(*) FROM public.evenements_operationnels p
         WHERE p.type = 'etape_voyage' AND p.trip_id = e.trip_id AND p.statut = 'a_qualifier'
           AND (p.capture_le, p.recu_le) < (e.capture_le, e.recu_le))::int AS precedentes_en_attente,
       e.vehicle_id, v.registration AS immatriculation,
       e.driver_id, dr.name AS chauffeur_nom, tr.driver_id AS chauffeur_voyage_id,
       e.capture_le, e.recu_le,
       CASE WHEN public.positions_lisibles() THEN e.latitude END AS latitude,
       CASE WHEN public.positions_lisibles() THEN e.longitude END AS longitude,
       CASE WHEN public.positions_lisibles() THEN e.precision_m END AS precision_m,
       CASE WHEN public.positions_lisibles() THEN e.position_capture_le END AS position_capture_le,
       (e.latitude IS NOT NULL) AS position_fournie,
       e.description, coalesce(e.donnees -> 'incoherences', '[]'::jsonb) AS incoherences,
       a.device_id AS appareil_identifiant, e.site_id, si.name AS site_nom
  FROM public.evenements_operationnels e
  JOIN public.trips tr ON tr.id = e.trip_id
  LEFT JOIN public.vehicles v ON v.id = e.vehicle_id
  LEFT JOIN public.drivers dr ON dr.id = e.driver_id
  LEFT JOIN public.iot_devices a ON a.id = e.appareil_id
  LEFT JOIN public.sites si ON si.id = e.site_id
 WHERE e.type = 'etape_voyage' AND e.statut = 'a_qualifier'
   AND (public.has_module_view('trips') OR public.is_admin()) AND public.voyage_permis(e.trip_id);
COMMENT ON VIEW public.v_etapes_voyage_a_confirmer IS
  'D-213 : etapes de rotation declarees par les tablettes, a confirmer ou rejeter (confirmer_etape_voyage, rejeter_etape_voyage) ; perimetre du lecteur, position masquee hors D-151.';
REVOKE ALL ON public.v_etapes_voyage_a_confirmer FROM PUBLIC, anon;
GRANT SELECT ON public.v_etapes_voyage_a_confirmer TO authenticated, service_role;

-- 6. Centre de controle : reprise de 20261203120000 (seule definition) ; D-213 : une etape
-- declaree n'ouvre pas de dossier (file propre v_etapes_voyage_a_confirmer). Reste inchange.
CREATE OR REPLACE FUNCTION public.dossier_ouvrir_evenement(e public.evenements_operationnels)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE r public.regles_controle; v_priorite text; v_libelle text;
BEGIN
  IF e.id IS NULL OR e.statut IN ('rejete', 'doublon') OR EXISTS (SELECT 1 FROM public.dossiers_controle d WHERE d.evenement_id = e.id) THEN
    RETURN NULL;
  END IF;
  -- D-213 : etapes de rotation confirmees ou rejetees depuis leur propre file.
  IF e.type = 'etape_voyage' THEN
    RETURN NULL;
  END IF;
  r := public.regle_controle_pour('evenement', e.type, e.source, e.site_id, e.gravite);
  -- Evenement d'information sans qualification : dossier seulement si la regle le demande.
  IF e.statut = 'non_requise' AND NOT coalesce(r.ouvrir_dossier, false) THEN RETURN NULL; END IF;
  -- Jamais une gravite declaree abaissee par la regle : la plus severe des deux.
  v_priorite := CASE WHEN r.id IS NULL OR public.centre_rang_priorite(e.gravite) < public.centre_rang_priorite(r.priorite) THEN e.gravite ELSE r.priorite END;
  SELECT t.libelle INTO v_libelle FROM public.evenements_types t WHERE t.type = e.type;
  RETURN public.dossier_inserer('evenement', e.id, NULL, e.type, e.source, e.module, r, v_priorite,
    coalesce(v_libelle, e.type) || coalesce(' · ' || (SELECT v.registration FROM public.vehicles v WHERE v.id = e.vehicle_id), ''),
    e.site_id, e.vehicle_id, e.driver_id, e.trip_id, e.capture_le,
    CASE WHEN e.statut = 'a_qualifier' THEN 'a_qualifier' ELSE 'ouvert' END);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.dossier_ouvrir_evenement(public.evenements_operationnels) FROM PUBLIC, anon, authenticated;
