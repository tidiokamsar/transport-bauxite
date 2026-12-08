-- =====================================================================
-- R5 (D-282) : positions GPS recues par une passerelle (serveur Traccar,
-- transfert JSON `forward.type json`) et adaptateur de test sur fichier
-- anonymise. Reutilise la reception D-156 (`gps_recevoir`,
-- `positions_gps`, `appareils_associations`) sans la modifier.
--
-- (1) Journal brut a duree limitee `gps_messages_bruts` : chaque message
--     recu par une passerelle, compris ou non, avec son resultat (acceptee,
--     deja recue, refusee avec motif, terminal inconnu ou inactif, message
--     invalide). Corps reduit a une liste blanche de champs techniques par
--     l'adaptateur ; coordonnees et adresse retirees de tout message non
--     accepte (une position refusee n'est pas conservee, D-151). Lecture par
--     l'administrateur seulement. Aucune mise a jour, aucune troncature ;
--     suppression par la purge seulement, journalisee.
-- (2) `gps_recevoir_passerelle(fournisseur, messages)` (service seulement) :
--     terminal reconnu par son identifiant materiel (`iot_devices.device_id`
--     = `device.uniqueId` de Traccar), actif, de type boitier ou traceur ;
--     heure de capture obligatoire (ISO 8601 avec fuseau) ; position
--     transmise a `gps_recevoir`, qui applique l'association a l'heure de
--     capture, la politique D-151 (`hors_service`), l'idempotence et la
--     qualification. Identifiant d'idempotence calcule (fournisseur,
--     terminal, heure de capture) : un nouvel essai de Traccar ne cree pas de
--     doublon. Un point marque invalide par le terminal (`valid = false`)
--     est refuse (`fix_invalide`) mais compte comme une communication.
--     Valeurs hors des bornes des colonnes (vitesse, precision, altitude) :
--     non transmises, nommees dans `details.qualite_terminal.hors_bornes`,
--     la valeur recue reste au journal brut. Toute autre erreur
--     d'enregistrement d'un message le refuse (`erreur_enregistrement_<code>`)
--     sans bloquer le lot ; une erreur de concurrence ou de ressources
--     annule l'appel (Traccar renvoie).
--     Adaptateur de test : terminaux dont l'identifiant commence par TEST-
--     seulement ; positions marquees simulees (qualite `aberrante`, motif
--     `position_simulee`), jamais melangees au reel.
-- (3) `gps_purger_messages_bruts(avant)` : purge au-dela de
--     `gps_bruts_conservation_jours` (30 par defaut, reglage administrateur),
--     journal append-only des purges (auteur : compte ou role de base).
--     Tache planifiee quotidienne (deploy/vps/cron-gps), jamais declenchee
--     par la migration.
-- (4) Anciennes tables GPS et de zones (`iot_gps_readings`,
--     `vehicle_tracking`, `geofence_zones`) : declarees debranchees par un
--     commentaire, sans suppression ni modification de donnees.
-- (5) `supervision_dispatch` lit la derniere position qualifiee
--     (`gps_position_qualifiee` : bonne ou ancienne, comme les etats de
--     flotte) dans `positions_gps` au lieu de `vehicle_tracking`.
-- (6) `gps_enregistrer_terminal` : enregistrement par le gestionnaire de
--     flotte d'un boitier ou d'un traceur relie par passerelle (sans jeton,
--     il ne s'authentifie pas lui-meme), puis association par
--     `appareil_associer`.
--
-- Revue independante du 2026-12-08 (B1, M1 a M7, m2, m3, m5, m7, m9)
-- integree avant toute application hors conteneur jetable.
-- Additive et idempotente (IF NOT EXISTS, CREATE OR REPLACE). Retour
-- arriere : retirer les fonctions, reappliquer supervision_dispatch de
-- 20261121210000 ; les deux tables nouvelles ne contiennent que des
-- messages de diagnostic.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Journal brut des passerelles
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.gps_messages_bruts (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  fournisseur text NOT NULL CHECK (fournisseur IN ('traccar', 'fichier_test')),
  recu_le timestamptz NOT NULL DEFAULT now(),
  identifiant_terminal text,
  appareil_id uuid REFERENCES public.iot_devices(id),
  client_id uuid,
  resultat text NOT NULL CHECK (resultat IN ('acceptee', 'deja_recue', 'refusee', 'terminal_inconnu',
                                             'terminal_inactif', 'invalide')),
  motif text,
  qualite text,
  position_id bigint,
  vehicle_id uuid REFERENCES public.vehicles(id),
  corps jsonb NOT NULL DEFAULT '{}'::jsonb,
  CHECK (octet_length(corps::text) <= 16384)
);
COMMENT ON TABLE public.gps_messages_bruts IS
  'R5 (D-282) : journal brut a duree limitee des messages recus par une passerelle GPS (Traccar, fichier de test) et de leur resultat ; lecture administrateur ; purge par gps_purger_messages_bruts (gps_bruts_conservation_jours).';
COMMENT ON COLUMN public.gps_messages_bruts.corps IS
  'Champs techniques du message (liste blanche de l''adaptateur, 16 Kio au plus) ; coordonnees et adresse retirees si le message n''est pas accepte.';
COMMENT ON COLUMN public.gps_messages_bruts.position_id IS
  'Position de positions_gps creee ou deja presente (sans cle etrangere : la purge D-151 des positions reste independante).';
CREATE INDEX IF NOT EXISTS gps_messages_bruts_recu_idx ON public.gps_messages_bruts (recu_le);
CREATE INDEX IF NOT EXISTS gps_messages_bruts_terminal_idx ON public.gps_messages_bruts (identifiant_terminal, recu_le DESC);

ALTER TABLE public.gps_messages_bruts ENABLE ROW LEVEL SECURITY;
-- Revue R5 (m2) : service_role n'ecrit que par les fonctions (les droits par
-- defaut de la pile lui donnaient tout, troncature comprise).
REVOKE ALL ON public.gps_messages_bruts FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.gps_messages_bruts TO authenticated, service_role;
DROP POLICY IF EXISTS lecture ON public.gps_messages_bruts;
CREATE POLICY lecture ON public.gps_messages_bruts FOR SELECT TO authenticated USING (public.is_admin());

-- Aucune mise a jour ni troncature : un message recu ne se reecrit pas.
CREATE OR REPLACE FUNCTION public.gps_messages_bruts_immuable()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'Journal brut des passerelles : un message recu ne se modifie pas' USING ERRCODE = '42501';
END;
$$;
DROP TRIGGER IF EXISTS gps_messages_bruts_immuable ON public.gps_messages_bruts;
CREATE TRIGGER gps_messages_bruts_immuable BEFORE UPDATE ON public.gps_messages_bruts
  FOR EACH ROW EXECUTE FUNCTION public.gps_messages_bruts_immuable();
DROP TRIGGER IF EXISTS gps_messages_bruts_sans_troncature ON public.gps_messages_bruts;
CREATE TRIGGER gps_messages_bruts_sans_troncature BEFORE TRUNCATE ON public.gps_messages_bruts
  FOR EACH STATEMENT EXECUTE FUNCTION public.gps_messages_bruts_immuable();
-- Fonction de declencheur : jamais appelable directement (test 91).
REVOKE EXECUTE ON FUNCTION public.gps_messages_bruts_immuable() FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS public.gps_messages_bruts_purges (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  purge_le timestamptz NOT NULL DEFAULT now(),
  limite timestamptz NOT NULL,
  supprimes bigint NOT NULL CHECK (supprimes >= 0),
  -- Compte appelant, sinon role de base (tache planifiee : service), comme
  -- positions_gps_purges.
  auteur text NOT NULL DEFAULT current_user
);
COMMENT ON TABLE public.gps_messages_bruts_purges IS 'Journal append-only des purges du journal brut des passerelles GPS (R5, D-282).';
ALTER TABLE public.gps_messages_bruts_purges ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.gps_messages_bruts_purges FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.gps_messages_bruts_purges TO authenticated, service_role;
DROP POLICY IF EXISTS lecture ON public.gps_messages_bruts_purges;
CREATE POLICY lecture ON public.gps_messages_bruts_purges FOR SELECT TO authenticated USING (public.is_admin());
CREATE OR REPLACE FUNCTION public.gps_messages_bruts_purges_immuable()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'Journal des purges : append-only' USING ERRCODE = '42501';
END;
$$;
DROP TRIGGER IF EXISTS gps_messages_bruts_purges_immuable ON public.gps_messages_bruts_purges;
CREATE TRIGGER gps_messages_bruts_purges_immuable BEFORE UPDATE OR DELETE ON public.gps_messages_bruts_purges
  FOR EACH ROW EXECUTE FUNCTION public.gps_messages_bruts_purges_immuable();
DROP TRIGGER IF EXISTS gps_messages_bruts_purges_sans_troncature ON public.gps_messages_bruts_purges;
CREATE TRIGGER gps_messages_bruts_purges_sans_troncature BEFORE TRUNCATE ON public.gps_messages_bruts_purges
  FOR EACH STATEMENT EXECUTE FUNCTION public.gps_messages_bruts_purges_immuable();
-- Fonction de declencheur : jamais appelable directement (test 91).
REVOKE EXECUTE ON FUNCTION public.gps_messages_bruts_purges_immuable() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2. Reception par passerelle
-- ---------------------------------------------------------------------
-- p_messages : tableau d'objets normalises par l'adaptateur (Edge
-- iot-ingestion, routes /traccar et /fichier-test) :
--   identifiant_terminal (texte), capture_le (ISO 8601 avec fuseau),
--   latitude, longitude, precision_m, vitesse_kmh, cap_deg, altitude_m,
--   odometre_km, fix_valide (booleen ou absent), brut (champs techniques).
-- Retour : comptes et resultat par message (meme ordre). 500 messages au
-- plus par appel (meme borne que l'Edge ; chaque message est transmis seul
-- a gps_recevoir).
CREATE OR REPLACE FUNCTION public.gps_recevoir_passerelle(p_fournisseur text, p_messages jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  e record;
  d public.iot_devices;
  v_terminal text; v_capture timestamptz; v_capture_txt text; v_client uuid; v_brut jsonb;
  v_resultat text; v_motif text; v_qualite text; v_position bigint; v_camion uuid;
  v_acc jsonb; v_pos jsonb; v_fix boolean;
  v_prec numeric; v_vit numeric; v_cap numeric; v_alt numeric; v_hors text[];
  v_retour jsonb := '[]'::jsonb;
  n jsonb := jsonb_build_object('acceptee', 0, 'deja_recue', 0, 'refusee', 0, 'terminal_inconnu', 0,
                                'terminal_inactif', 0, 'invalide', 0);
BEGIN
  IF p_fournisseur IS NULL OR p_fournisseur NOT IN ('traccar', 'fichier_test') THEN
    RAISE EXCEPTION 'fournisseur_inconnu : traccar ou fichier_test attendu' USING ERRCODE = '22023';
  END IF;
  IF p_messages IS NULL OR jsonb_typeof(p_messages) <> 'array' OR jsonb_array_length(p_messages) = 0 THEN
    RAISE EXCEPTION 'corps_invalide : tableau de messages attendu' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_messages) > 500 THEN
    RAISE EXCEPTION 'lot_trop_grand : 500 messages au plus par lot' USING ERRCODE = '54000';
  END IF;

  FOR e IN SELECT x.val, x.ord FROM jsonb_array_elements(p_messages) WITH ORDINALITY AS x(val, ord) LOOP
    d := NULL; v_terminal := NULL; v_capture := NULL; v_capture_txt := NULL; v_client := NULL;
    v_resultat := NULL; v_motif := NULL; v_qualite := NULL; v_position := NULL; v_camion := NULL; v_fix := NULL;
    v_prec := NULL; v_vit := NULL; v_cap := NULL; v_alt := NULL; v_hors := '{}';
    v_brut := CASE WHEN jsonb_typeof(e.val) = 'object' THEN coalesce(e.val -> 'brut', '{}'::jsonb)
                   ELSE jsonb_build_object('type', jsonb_typeof(e.val)) END;
    IF jsonb_typeof(v_brut) <> 'object' THEN v_brut := jsonb_build_object('type', jsonb_typeof(v_brut)); END IF;
    IF octet_length(v_brut::text) > 16384 THEN
      v_brut := jsonb_build_object('tronque', true, 'octets', octet_length(v_brut::text));
    END IF;

    IF jsonb_typeof(e.val) <> 'object' THEN
      v_resultat := 'invalide'; v_motif := 'corps_invalide';
    ELSE
      v_terminal := nullif(btrim(e.val ->> 'identifiant_terminal'), '');
      IF v_terminal IS NULL THEN
        v_resultat := 'invalide'; v_motif := 'terminal_absent';
      ELSIF length(v_terminal) > 128 THEN
        v_resultat := 'invalide'; v_motif := 'terminal_trop_long'; v_terminal := left(v_terminal, 128);
      END IF;
    END IF;

    -- Heure de capture obligatoire, ISO 8601 avec fuseau (revue R5, M2, m4,
    -- m7 : ni « now », ni « epoch », ni heure locale ambigue).
    IF v_resultat IS NULL THEN
      v_capture_txt := nullif(btrim(e.val ->> 'capture_le'), '');
      IF v_capture_txt IS NULL THEN
        v_resultat := 'invalide'; v_motif := 'capture_absente';
      ELSIF v_capture_txt !~ '^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(:\d{2}(\.\d{1,9})?)?(Z|[+-]\d{2}(:?\d{2})?)$' THEN
        v_resultat := 'invalide'; v_motif := 'champ_invalide';
      END IF;
    END IF;
    IF v_resultat IS NULL THEN
      BEGIN
        v_capture := v_capture_txt::timestamptz;
        v_fix := (e.val ->> 'fix_valide')::boolean;
        v_prec := round(nullif(e.val ->> 'precision_m', '')::numeric, 2);
        v_vit := round(nullif(e.val ->> 'vitesse_kmh', '')::numeric, 2);
        v_cap := round(nullif(e.val ->> 'cap_deg', '')::numeric, 2);
        v_alt := round(nullif(e.val ->> 'altitude_m', '')::numeric, 2);
      EXCEPTION WHEN data_exception THEN
        -- Conversion impossible (classe 22) : message invalide, le lot continue.
        v_resultat := 'invalide'; v_motif := 'champ_invalide';
      END;
    END IF;
    -- Bornes des colonnes de positions_gps (revue R5, M1) : valeur non
    -- transmise plutot qu'un lot en erreur ; elle reste au journal brut.
    IF v_resultat IS NULL THEN
      IF v_cap = 360 THEN v_cap := 0; END IF;
      IF v_vit IS NOT NULL AND v_vit > 99999.99 THEN v_vit := NULL; v_hors := array_append(v_hors, 'vitesse_kmh'); END IF;
      IF v_prec IS NOT NULL AND v_prec > 9999999.99 THEN v_prec := NULL; v_hors := array_append(v_hors, 'precision_m'); END IF;
      IF v_alt IS NOT NULL AND abs(v_alt) > 999999.99 THEN v_alt := NULL; v_hors := array_append(v_hors, 'altitude_m'); END IF;
    END IF;

    -- Adaptateur de test : terminaux de test seulement (revue R5, M2).
    IF v_resultat IS NULL AND p_fournisseur = 'fichier_test' AND upper(v_terminal) NOT LIKE 'TEST-%' THEN
      v_resultat := 'refusee'; v_motif := 'terminal_non_test';
    END IF;

    IF v_resultat IS NULL THEN
      -- Idempotence : meme fournisseur, meme terminal, meme heure de capture.
      v_client := md5(p_fournisseur || ':' || v_terminal || ':'
                      || to_char(v_capture AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US'))::uuid;

      SELECT * INTO d FROM public.iot_devices WHERE device_id = v_terminal;
      IF d.id IS NULL THEN
        v_resultat := 'terminal_inconnu';
      ELSIF d.statut <> 'actif' THEN
        v_resultat := 'terminal_inactif'; v_motif := d.statut;
      ELSIF d.type_appareil NOT IN ('boitier_gps', 'traceur') THEN
        -- Revue R5 (m3) : une tablette s'authentifie par son jeton, jamais par la passerelle.
        v_resultat := 'refusee'; v_motif := 'type_non_passerelle';
      ELSIF v_fix IS FALSE THEN
        v_resultat := 'refusee'; v_motif := 'fix_invalide';
        -- Revue R5 (m5) : le terminal a communique, meme sans point valide.
        UPDATE public.iot_devices SET derniere_communication = now() WHERE id = d.id;
      END IF;
    END IF;

    IF v_resultat IS NULL THEN
      BEGIN
        v_acc := public.gps_recevoir(d.id, jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
          'client_id', v_client,
          'latitude', e.val -> 'latitude', 'longitude', e.val -> 'longitude',
          'capture_le', to_jsonb(v_capture),
          'precision_m', v_prec, 'vitesse_kmh', v_vit, 'cap_deg', v_cap, 'altitude_m', v_alt,
          'odometre_km', e.val -> 'odometre_km',
          'fournisseur', p_fournisseur,
          'qualite_terminal', CASE WHEN cardinality(v_hors) > 0 THEN jsonb_build_object('hors_bornes', to_jsonb(v_hors)) END,
          'simulee', CASE WHEN p_fournisseur = 'fichier_test' THEN true END))), NULL, NULL);
        v_pos := v_acc -> 'positions' -> 0;
        v_resultat := v_pos ->> 'statut';
        v_motif := v_pos ->> 'motif';
        v_qualite := v_pos ->> 'qualite';
      EXCEPTION
        WHEN SQLSTATE 'P0001' OR SQLSTATE '22023' THEN
          v_resultat := 'refusee'; v_motif := split_part(SQLERRM, ' :', 1);
        WHEN data_exception OR integrity_constraint_violation THEN
          -- Donnee du message (classe 22 : conversion, debordement) ou
          -- contrainte (classe 23) : message refuse et journalise, le lot
          -- continue (revue R5, M1).
          v_resultat := 'refusee'; v_motif := 'erreur_enregistrement_' || SQLSTATE;
        -- Toute autre erreur (fonction ou droit absents, concurrence,
        -- ressources, arret) remonte : l'appel echoue, l'Edge repond 500 et
        -- Traccar renvoie le lot (contre-verification R5, constat 1).
      END;
      IF v_resultat IN ('acceptee', 'deja_recue') THEN
        SELECT p.id, p.vehicle_id, coalesce(v_qualite, p.qualite) INTO v_position, v_camion, v_qualite
          FROM public.positions_gps p WHERE p.appareil_id = d.id AND p.client_id = v_client;
      END IF;
    END IF;

    -- Une position refusee n'est pas conservee (D-151) : ses coordonnees et
    -- son adresse sortent du journal brut (revue R5, M3).
    IF v_resultat NOT IN ('acceptee', 'deja_recue') THEN
      v_brut := v_brut #- '{position,latitude}' #- '{position,longitude}' #- '{position,address}'
                       #- '{position,network}' #- '{latitude}' #- '{longitude}' #- '{address}';
    END IF;

    INSERT INTO public.gps_messages_bruts (fournisseur, identifiant_terminal, appareil_id, client_id, resultat, motif,
      qualite, position_id, vehicle_id, corps)
    VALUES (p_fournisseur, v_terminal, d.id, v_client, v_resultat, v_motif, v_qualite, v_position, v_camion, v_brut);

    n := jsonb_set(n, ARRAY[v_resultat], to_jsonb((n ->> v_resultat)::integer + 1));
    v_retour := v_retour || jsonb_strip_nulls(jsonb_build_object('index', e.ord, 'terminal', v_terminal,
      'resultat', v_resultat, 'motif', v_motif, 'qualite', v_qualite));
  END LOOP;

  RETURN n || jsonb_build_object('fournisseur', p_fournisseur, 'recu_le', now(), 'messages', v_retour);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.gps_recevoir_passerelle(text, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gps_recevoir_passerelle(text, jsonb) TO service_role;
COMMENT ON FUNCTION public.gps_recevoir_passerelle(text, jsonb) IS
  'R5 (D-282) : reception des messages d''une passerelle GPS (Traccar, fichier de test) ; terminal boitier ou traceur par identifiant materiel, heure de capture obligatoire, regles D-151 et D-156 de gps_recevoir, journal brut ; service seulement.';

-- ---------------------------------------------------------------------
-- 3. Purge du journal brut
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.gps_purger_messages_bruts(p_avant timestamptz DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_limite timestamptz := coalesce(p_avant, now() - make_interval(days => public.gps_parametre('gps_bruts_conservation_jours', 30)));
  v_supprimes bigint;
BEGIN
  IF v_limite > now() - interval '1 day' THEN
    RAISE EXCEPTION 'Purge refusee : limite trop recente (%)', v_limite USING ERRCODE = '22023';
  END IF;
  DELETE FROM public.gps_messages_bruts WHERE recu_le < v_limite;
  GET DIAGNOSTICS v_supprimes = ROW_COUNT;
  INSERT INTO public.gps_messages_bruts_purges (limite, supprimes, auteur)
  VALUES (v_limite, v_supprimes, coalesce(auth.uid()::text, auth.role(), session_user::text));
  RETURN jsonb_build_object('limite', v_limite, 'supprimes', v_supprimes);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.gps_purger_messages_bruts(timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.gps_purger_messages_bruts(timestamptz) TO service_role;

-- ---------------------------------------------------------------------
-- 4. Anciennes tables GPS et de zones : debranchees, conservees
-- ---------------------------------------------------------------------
DO $$
BEGIN
  IF to_regclass('public.iot_gps_readings') IS NOT NULL THEN
    EXECUTE $c$COMMENT ON TABLE public.iot_gps_readings IS 'Debranchee (R5, D-282) : plus alimentee depuis D-156 (positions_gps) ni lue par les ecrans ; conservee sans suppression.'$c$;
  END IF;
  IF to_regclass('public.vehicle_tracking') IS NOT NULL THEN
    EXECUTE $c$COMMENT ON TABLE public.vehicle_tracking IS 'Debranchee (R5, D-282) : heritage Bolt, ni alimentee ni lue (supervision_dispatch lit positions_gps depuis R5) ; conservee sans suppression.'$c$;
  END IF;
  IF to_regclass('public.geofence_zones') IS NOT NULL THEN
    EXECUTE $c$COMMENT ON TABLE public.geofence_zones IS 'Debranchee (R5, D-282) : heritage Bolt, reprise par D-158 (zones versionnees) ; lue seulement par des fonctions Bolt sans ecran ; conservee sans suppression.'$c$;
  END IF;
END $$;

-- ---------------------------------------------------------------------
-- 5. Supervision du Dispatch : derniere position lue dans positions_gps
-- ---------------------------------------------------------------------
-- Reprise de 20261121210000 : la position venait de vehicle_tracking, table
-- sans producteur depuis D-156 (position toujours vide). Derniere position
-- qualifiee au sens de gps_position_qualifiee (bonne ou ancienne, D-158 :
-- meme regle que les etats de flotte ; revue R5, M4) par heure de capture ;
-- une position imprecise, simulee, aberrante ou sans heure de capture n'est
-- jamais retenue. Tri aligne sur l'index positions_gps_vehicule_capture_idx
-- (DESC NULLS LAST ; revue R5, M7). Lecture invocateur : la RLS de
-- positions_gps (positions_lisibles, D-151) s'applique. Signature et
-- colonnes inchangees.
CREATE OR REPLACE FUNCTION public.supervision_dispatch(p_date date, p_site_id uuid, p_shift_id uuid)
RETURNS TABLE (
  trip_id uuid, reference text, etat text, vehicle_id uuid, driver_id uuid, suspendu boolean,
  position_le timestamptz, latitude numeric, longitude numeric, evenement_le timestamptz, dernier_evenement text,
  transmission_le timestamptz, source text, anciennete_min numeric, depuis_etat_min numeric, incidents integer)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT t.id, t.reference, t.etat, t.vehicle_id, t.driver_id,
         coalesce((SELECT s.action = 'suspension' FROM public.suspensions_voyage s WHERE s.trip_id = t.id ORDER BY s.rang DESC LIMIT 1), false),
         g.capture_le, g.latitude::numeric, g.longitude::numeric, e.survenu_le, e.etat_apres,
         greatest(g.capture_le, e.survenu_le),
         CASE WHEN g.capture_le IS NULL AND e.survenu_le IS NULL THEN NULL
              WHEN e.survenu_le IS NULL OR g.capture_le >= e.survenu_le THEN 'gps' ELSE 'evenement' END,
         round((extract(epoch FROM now() - greatest(g.capture_le, e.survenu_le)) / 60)::numeric, 1),
         round((extract(epoch FROM now() - t.etat_modifie_le) / 60)::numeric, 1),
         (SELECT count(*)::integer FROM public.incidents i WHERE i.trip_id = t.id)
    FROM public.trips t
    LEFT JOIN LATERAL (SELECT p.capture_le, p.latitude, p.longitude FROM public.positions_gps p
                        WHERE p.vehicle_id = t.vehicle_id AND p.capture_le IS NOT NULL
                          AND public.gps_position_qualifiee(p.qualite)
                        ORDER BY p.capture_le DESC NULLS LAST, p.id DESC LIMIT 1) g ON t.vehicle_id IS NOT NULL
    LEFT JOIN LATERAL (SELECT x.survenu_le, x.etat_apres FROM public.trip_events x
                        WHERE x.trip_id = t.id ORDER BY x.survenu_le DESC, x.enregistre_le DESC LIMIT 1) e ON true
   WHERE t.planned_date = p_date AND t.departure_site_id = p_site_id AND t.shift_id = p_shift_id
     AND t.etat NOT IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED', 'CANCELLED', 'REJECTED')
   ORDER BY t.reference;
$$;
REVOKE EXECUTE ON FUNCTION public.supervision_dispatch(date, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.supervision_dispatch(date, uuid, uuid) TO authenticated;

-- ---------------------------------------------------------------------
-- 6. Enregistrement d'un terminal relie par passerelle (revue R5, M6)
-- ---------------------------------------------------------------------
-- Un boitier ou un traceur relie par Traccar ne saisit pas de code
-- d'invitation (appareil_echanger_invitation est pour l'appareil qui
-- s'enregistre lui-meme) : le gestionnaire de flotte l'enregistre avec
-- l'identifiant declare dans Traccar (`uniqueId`), sans jeton, statut
-- en_attente ; il devient actif a son association a un camion
-- (appareil_associer). Journalise dans appareils_evenements.
CREATE OR REPLACE FUNCTION public.gps_enregistrer_terminal(p_identifiant text, p_type text, p_site uuid,
  p_motif text, p_modele text DEFAULT NULL, p_numero_serie text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_ident text := btrim(coalesce(p_identifiant, ''));
  v_motif text;
  v_id uuid;
BEGIN
  IF NOT public.appareils_peut_gerer() THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la flotte requis (administrateur ou chef de parc)' USING ERRCODE = '42501';
  END IF;
  v_motif := public.appareil_exiger_motif(p_motif);
  IF p_type IS NULL OR p_type NOT IN ('boitier_gps', 'traceur') THEN
    RAISE EXCEPTION 'Type de terminal : boitier_gps ou traceur (une tablette s''enregistre par invitation)' USING ERRCODE = '22023';
  END IF;
  IF length(v_ident) < 3 OR length(v_ident) > 128 THEN
    RAISE EXCEPTION 'Identifiant du terminal requis (3 a 128 caracteres, celui declare dans Traccar)' USING ERRCODE = '22023';
  END IF;
  IF p_site IS NULL OR NOT EXISTS (SELECT 1 FROM public.sites WHERE id = p_site) THEN
    RAISE EXCEPTION 'Site inconnu' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM public.iot_devices x WHERE x.device_id = v_ident) THEN
    RAISE EXCEPTION 'Identifiant deja enregistre : %', v_ident USING ERRCODE = '23505';
  END IF;
  INSERT INTO public.iot_devices (device_id, type_appareil, model, numero_serie, site_id, statut)
  VALUES (v_ident, p_type, nullif(btrim(p_modele), ''), nullif(btrim(p_numero_serie), ''), p_site, 'en_attente')
  RETURNING id INTO v_id;
  PERFORM public.appareil_journaliser(v_id, 'enregistrement', v_motif,
    jsonb_build_object('passerelle', true, 'type', p_type), NULL, NULL, p_site);
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.gps_enregistrer_terminal(text, text, uuid, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.gps_enregistrer_terminal(text, text, uuid, text, text, text) TO authenticated, service_role;
COMMENT ON FUNCTION public.gps_enregistrer_terminal(text, text, uuid, text, text, text) IS
  'R5 (D-282) : enregistrement d''un boitier ou d''un traceur relie par passerelle (identifiant Traccar), sans jeton, en attente d''association ; gestionnaire de flotte, journalise.';
