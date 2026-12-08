-- =====================================================================
-- R5 (D-282) : positions GPS recues par une passerelle (serveur Traccar,
-- transfert JSON `forward.type json`) et adaptateur de test sur fichier
-- anonymise. Reutilise la reception D-156 (`gps_recevoir`,
-- `positions_gps`, `appareils_associations`) sans la modifier.
--
-- (1) Journal brut a duree limitee `gps_messages_bruts` : chaque message
--     recu par une passerelle, compris ou non, avec son resultat (acceptee,
--     deja recue, refusee avec motif, terminal inconnu ou inactif, message
--     invalide). Lecture par l'administrateur seulement (confidentialite :
--     position d'un camion et identifiant du terminal). Aucune mise a jour ;
--     suppression par la purge seulement, journalisee.
-- (2) `gps_recevoir_passerelle(fournisseur, messages)` (service seulement) :
--     terminal reconnu par son identifiant materiel (`iot_devices.device_id`
--     = `device.uniqueId` de Traccar), actif ; position transmise a
--     `gps_recevoir`, qui applique l'association a l'heure de capture
--     (terminal remplace ou hors periode : `appareil_non_associe`), la
--     politique D-151 (`hors_service`), l'idempotence et la qualification
--     (donnee differee : `ancienne`). Identifiant d'idempotence calcule
--     (fournisseur, terminal, heure de capture) : un nouvel essai de Traccar
--     ne cree pas de doublon. Un point marque invalide par le terminal
--     (`valid = false`) est refuse (`fix_invalide`) et reste au journal brut.
--     Les positions de l'adaptateur de test sont marquees simulees :
--     qualite `aberrante`, motif `position_simulee`, jamais melangees au reel.
-- (3) `gps_purger_messages_bruts(avant)` : purge au-dela de
--     `gps_bruts_conservation_jours` (30 par defaut, reglage administrateur),
--     journal append-only des purges. Service seulement (tache planifiee
--     documentee), jamais declenchee par la migration.
-- (4) Anciennes tables GPS et de zones (`iot_gps_readings`,
--     `vehicle_tracking`, `geofence_zones`) : declarees debranchees par un
--     commentaire, sans suppression ni modification de donnees.
-- (5) `supervision_dispatch` lit la derniere position qualifiee dans
--     `positions_gps` au lieu de `vehicle_tracking` (sans producteur).
--
-- Additive et idempotente (IF NOT EXISTS, CREATE OR REPLACE). Retour
-- arriere : retirer les deux fonctions et la purge, reappliquer
-- supervision_dispatch de 20261121210000 ; les deux tables nouvelles ne
-- contiennent que des messages de diagnostic.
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
  'Message tel que recu, sans le telephone ni le contact du terminal (retires par l''adaptateur) ; 16 Kio au plus.';
COMMENT ON COLUMN public.gps_messages_bruts.position_id IS
  'Position de positions_gps creee ou deja presente (sans cle etrangere : la purge D-151 des positions reste independante).';
CREATE INDEX IF NOT EXISTS gps_messages_bruts_recu_idx ON public.gps_messages_bruts (recu_le);
CREATE INDEX IF NOT EXISTS gps_messages_bruts_terminal_idx ON public.gps_messages_bruts (identifiant_terminal, recu_le DESC);

ALTER TABLE public.gps_messages_bruts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.gps_messages_bruts FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.gps_messages_bruts TO authenticated, service_role;
DROP POLICY IF EXISTS lecture ON public.gps_messages_bruts;
CREATE POLICY lecture ON public.gps_messages_bruts FOR SELECT TO authenticated USING (public.is_admin());

-- Aucune mise a jour : un message recu ne se reecrit pas.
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
-- Fonction de declencheur : jamais appelable directement (test 91).
REVOKE EXECUTE ON FUNCTION public.gps_messages_bruts_immuable() FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS public.gps_messages_bruts_purges (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  purge_le timestamptz NOT NULL DEFAULT now(),
  limite timestamptz NOT NULL,
  supprimes bigint NOT NULL CHECK (supprimes >= 0),
  auteur uuid
);
COMMENT ON TABLE public.gps_messages_bruts_purges IS 'Journal append-only des purges du journal brut des passerelles GPS (R5, D-282).';
ALTER TABLE public.gps_messages_bruts_purges ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.gps_messages_bruts_purges FROM PUBLIC, anon, authenticated;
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
-- Fonction de declencheur : jamais appelable directement (test 91).
REVOKE EXECUTE ON FUNCTION public.gps_messages_bruts_purges_immuable() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------
-- 2. Reception par passerelle
-- ---------------------------------------------------------------------
-- p_messages : tableau d'objets normalises par l'adaptateur (Edge
-- iot-ingestion, routes /traccar et /fichier-test) :
--   identifiant_terminal (texte), capture_le (ISO 8601), latitude,
--   longitude, precision_m, vitesse_kmh, cap_deg, altitude_m, odometre_km,
--   fix_valide (booleen ou absent), brut (message recu).
-- Retour : comptes et resultat par message (meme ordre).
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
  IF jsonb_array_length(p_messages) > public.gps_parametre('gps_lot_max', 500) THEN
    RAISE EXCEPTION 'lot_trop_grand : % messages au plus par lot', public.gps_parametre('gps_lot_max', 500) USING ERRCODE = '54000';
  END IF;

  FOR e IN SELECT x.val, x.ord FROM jsonb_array_elements(p_messages) WITH ORDINALITY AS x(val, ord) LOOP
    d := NULL; v_terminal := NULL; v_capture := NULL; v_capture_txt := NULL; v_client := NULL;
    v_resultat := NULL; v_motif := NULL; v_qualite := NULL; v_position := NULL; v_camion := NULL; v_fix := NULL;
    v_brut := CASE WHEN jsonb_typeof(e.val) = 'object' THEN coalesce(e.val -> 'brut', '{}'::jsonb) ELSE jsonb_build_object('valeur', e.val) END;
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

    IF v_resultat IS NULL THEN
      BEGIN
        v_capture := nullif(e.val ->> 'capture_le', '')::timestamptz;
        v_fix := (e.val ->> 'fix_valide')::boolean;
      EXCEPTION WHEN others THEN
        v_resultat := 'invalide'; v_motif := 'champ_invalide';
      END;
    END IF;

    IF v_resultat IS NULL THEN
      -- Idempotence : meme terminal, meme heure de capture = meme position.
      -- Sans heure de capture : empreinte du message recu.
      v_capture_txt := to_char(v_capture AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US');
      v_client := md5(p_fournisseur || ':' || v_terminal || ':' || coalesce(v_capture_txt, 'sans_capture:' || md5(v_brut::text)))::uuid;

      SELECT * INTO d FROM public.iot_devices WHERE device_id = v_terminal;
      IF d.id IS NULL THEN
        v_resultat := 'terminal_inconnu';
      ELSIF d.statut <> 'actif' THEN
        v_resultat := 'terminal_inactif'; v_motif := d.statut;
      ELSIF v_fix IS FALSE THEN
        v_resultat := 'refusee'; v_motif := 'fix_invalide';
      END IF;
    END IF;

    IF v_resultat IS NULL THEN
      BEGIN
        v_acc := public.gps_recevoir(d.id, jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
          'client_id', v_client,
          'latitude', e.val -> 'latitude', 'longitude', e.val -> 'longitude',
          'capture_le', CASE WHEN v_capture IS NOT NULL THEN to_jsonb(v_capture) END,
          'precision_m', e.val -> 'precision_m', 'vitesse_kmh', e.val -> 'vitesse_kmh',
          'cap_deg', e.val -> 'cap_deg', 'altitude_m', e.val -> 'altitude_m', 'odometre_km', e.val -> 'odometre_km',
          'fournisseur', p_fournisseur,
          'simulee', CASE WHEN p_fournisseur = 'fichier_test' THEN true END))), NULL, NULL);
        v_pos := v_acc -> 'positions' -> 0;
        v_resultat := v_pos ->> 'statut';
        v_motif := v_pos ->> 'motif';
        v_qualite := v_pos ->> 'qualite';
      EXCEPTION WHEN SQLSTATE 'P0001' OR SQLSTATE '22023' THEN
        v_resultat := 'refusee'; v_motif := split_part(SQLERRM, ' :', 1);
      END;
      IF v_resultat IN ('acceptee', 'deja_recue') THEN
        SELECT p.id, p.vehicle_id, coalesce(v_qualite, p.qualite) INTO v_position, v_camion, v_qualite
          FROM public.positions_gps p WHERE p.appareil_id = d.id AND p.client_id = v_client;
      END IF;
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
  'R5 (D-282) : reception des messages d''une passerelle GPS (Traccar, fichier de test) ; terminal par identifiant materiel, regles D-151 et D-156 de gps_recevoir, journal brut ; service seulement.';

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
  INSERT INTO public.gps_messages_bruts_purges (limite, supprimes, auteur) VALUES (v_limite, v_supprimes, auth.uid());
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
-- qualifiee (bonne, imprecise, ancienne) par heure de capture ; une position
-- simulee, aberrante ou sans heure de capture n'est jamais retenue. Lecture
-- invocateur : la RLS de positions_gps (positions_lisibles, D-151) s'applique.
-- Signature et colonnes inchangees.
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
                          AND p.qualite IN ('bonne', 'imprecise', 'ancienne')
                        ORDER BY p.capture_le DESC, p.id DESC LIMIT 1) g ON t.vehicle_id IS NOT NULL
    LEFT JOIN LATERAL (SELECT x.survenu_le, x.etat_apres FROM public.trip_events x
                        WHERE x.trip_id = t.id ORDER BY x.survenu_le DESC, x.enregistre_le DESC LIMIT 1) e ON true
   WHERE t.planned_date = p_date AND t.departure_site_id = p_site_id AND t.shift_id = p_shift_id
     AND t.etat NOT IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED', 'CANCELLED', 'REJECTED')
   ORDER BY t.reference;
$$;
REVOKE EXECUTE ON FUNCTION public.supervision_dispatch(date, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.supervision_dispatch(date, uuid, uuid) TO authenticated;
