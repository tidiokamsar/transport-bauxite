/*
  # Espace chauffeur : ma mission, consignes du dispatch, demande d'assistance (D-215)

  Existant verifie avant creation (cartographie, CDC 33) :
  - objet service de la tablette `gps_objet_service` : derniere definition
    20261226090000_etapes_voyage_tablette (D-213), qui porte deja `trip_id`,
    `trip_reference`, `trip_etat`, `etapes_en_attente`, `derniere_etape_rejetee` ;
    voyage engage par `terrain_voyage_engage` (meme migration) ;
  - listes de la tablette `appareil_listes_terrain` (20261222090000, seule
    definition) : copie datee des choix, non modifiee ici ;
  - `notifications` (base de reference) : destinataire = compte (`user_id`),
    une tablette n'a pas de compte : ne convient pas ;
  - `postes.consignes_recues` / `consignes_sortie` (20261116090000,
    20261121210000) : texte de passation entre postes, sans destinataire ni
    accuse de lecture : ne convient pas ;
  - `decisions_dispatch` (20261110180000) : decision d'affectation, pas un
    message : ne convient pas. D'ou deux tables neuves ;
  - declarations de la tablette : `evenements_operationnels` (D-159), types du
    catalogue `evenements_types` ; `declarer_evenement_terrain` n'accepte que
    panne, accident, anomalie, probleme_chargement, observation (liste
    figee dans la fonction) : aucune demande d'assistance. Porte unique
    `appareil_synchroniser` (liste blanche, emetteur `appareil`),
    `terrain_saisie_existante`, `terrain_nombre_fini` (D-221) ;
  - centre de controle : `dossier_ouvrir_evenement`, derniere definition
    20261226090000 (D-213).

  Ce lot (mandat du proprietaire « Espace chauffeur : Mes missions » et
  « Communication ») :
  1. Types d'evenements `demande_assistance` (a qualifier, D-159) et
     `consigne_lue` (accuse de lecture, sans qualification).
  2. Tables `consignes_chauffeur` (une ligne par camion destinataire ; envoi a
     tous les camions d'un poste = meme `groupe_id`) et
     `consignes_chauffeur_lectures` (accuse de lecture, une seule par
     consigne). Aucune suppression ; une consigne ne change que pour etre
     annulee (motif) ; un accuse ne change jamais.
  3. Bureau : `envoyer_consigne_chauffeur` (voyage, poste ou camion) et
     `annuler_consigne_chauffeur` ; droit d'ecriture `trips` ou
     administrateur ; perimetre par le VOYAGE (`voyage_permis`) ou le site du
     POSTE (`site_permis`), jamais par `vehicles.site_id` (les camions servent
     tous les sites) ; une consigne a un camion sans voyage ni poste est
     reservee aux profils sans site. Lecture `v_consignes_chauffeur` avec
     lu / non lu et l'heure.
  4. Tablette (jeton, porte `appareil_synchroniser` seulement, service_role) :
     `appareil_accuser_lecture_consigne` (consigne du camion associe a
     l'heure de capture, idempotente) et `appareil_demander_assistance`
     (evenement a qualifier, aucun routage nouveau : le centre de controle
     l'ouvre par ses regles existantes).
  5. `gps_objet_service` : reprise de 20261226090000 ; ajoute `mission`
     (voyage engage detaille), `voyages_suivants` (voyages encore a faire du
     camion pour le meme poste) et `consignes` (non annulees, non expirees,
     avec lu_le). Aucun champ existant retire ni renomme (APK 0.2.0 et 0.3.0).
     Valeur absente = null, jamais inventee.
  6. `dossier_ouvrir_evenement` : reprise de 20261226090000 ; un accuse de
     lecture n'ouvre pas de dossier. Reste inchange.

  Aucune ecriture metier automatique : un changement d'affectation n'emet
  aucune consigne ; la tablette relit simplement le voyage engage.
  SECURITY DEFINER, search_path vide. Additive et idempotente.
*/

-- 1. Types d'evenements -------------------------------------------------------------------------
INSERT INTO public.evenements_types (type, libelle, sources, module, gravite_defaut, qualification_requise, declarable_terrain, decision) VALUES
  ('demande_assistance', 'Demande d''assistance du chauffeur', ARRAY['chauffeur'], 'trips', 'elevee', true, true, 'D-215'),
  ('consigne_lue', 'Consigne lue par le chauffeur', ARRAY['chauffeur'], 'trips', 'information', false, true, 'D-215')
ON CONFLICT (type) DO UPDATE SET libelle = EXCLUDED.libelle, sources = EXCLUDED.sources, module = EXCLUDED.module,
  gravite_defaut = EXCLUDED.gravite_defaut, qualification_requise = EXCLUDED.qualification_requise,
  declarable_terrain = EXCLUDED.declarable_terrain, decision = EXCLUDED.decision;

-- Categories de consigne et motifs d'assistance : listes fermees, lues par le serveur seul.
CREATE OR REPLACE FUNCTION public.consignes_categories()
RETURNS text[]
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT ARRAY['information', 'itineraire', 'chargement', 'dechargement', 'attente', 'securite', 'autre'];
$$;
REVOKE EXECUTE ON FUNCTION public.consignes_categories() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.consignes_categories() TO service_role;

CREATE OR REPLACE FUNCTION public.assistance_motifs()
RETURNS text[]
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT ARRAY['panne', 'crevaison', 'accident', 'route_bloquee', 'chargement', 'carburant', 'sante', 'securite', 'autre'];
$$;
REVOKE EXECUTE ON FUNCTION public.assistance_motifs() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.assistance_motifs() TO service_role;

-- 2. Tables -------------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.consignes_chauffeur (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- Un envoi = un groupe ; un envoi a tout un poste cree une ligne par camion.
  groupe_id uuid NOT NULL,
  cible text NOT NULL CHECK (cible IN ('voyage', 'poste', 'camion')),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id),
  trip_id uuid REFERENCES public.trips(id),
  poste_id uuid REFERENCES public.postes(id),
  -- Site de rattachement : depart du voyage ou site du poste ; NULL pour un camion seul.
  site_id uuid REFERENCES public.sites(id),
  categorie text NOT NULL,
  texte text NOT NULL CHECK (char_length(btrim(texte)) BETWEEN 3 AND 500),
  emise_par uuid NOT NULL REFERENCES auth.users(id),
  emise_le timestamptz NOT NULL DEFAULT now(),
  expire_le timestamptz NOT NULL,
  annulee_par uuid REFERENCES auth.users(id),
  annulee_le timestamptz,
  motif_annulation text,
  CHECK (expire_le > emise_le),
  CHECK ((cible = 'voyage') = (trip_id IS NOT NULL)),
  CHECK ((cible = 'poste') = (poste_id IS NOT NULL)),
  CHECK (cible <> 'camion' OR site_id IS NULL),
  CHECK ((annulee_le IS NULL) = (annulee_par IS NULL)),
  CHECK (annulee_le IS NULL OR char_length(btrim(coalesce(motif_annulation, ''))) >= 5)
);
COMMENT ON TABLE public.consignes_chauffeur IS
  'D-215 : consignes du dispatch au chauffeur, une ligne par camion destinataire ; ecriture par envoyer_consigne_chauffeur et annuler_consigne_chauffeur seulement ; jamais supprimees.';
CREATE INDEX IF NOT EXISTS idx_consignes_chauffeur_camion ON public.consignes_chauffeur (vehicle_id, emise_le DESC);
CREATE INDEX IF NOT EXISTS idx_consignes_chauffeur_voyage ON public.consignes_chauffeur (trip_id) WHERE trip_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_consignes_chauffeur_poste ON public.consignes_chauffeur (poste_id) WHERE poste_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_consignes_chauffeur_groupe ON public.consignes_chauffeur (groupe_id);

CREATE TABLE IF NOT EXISTS public.consignes_chauffeur_lectures (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  consigne_id uuid NOT NULL UNIQUE REFERENCES public.consignes_chauffeur(id),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id),
  appareil_id uuid NOT NULL REFERENCES public.iot_devices(id),
  driver_id uuid REFERENCES public.drivers(id),
  service_id uuid REFERENCES public.services_appareil(id),
  evenement_id uuid NOT NULL REFERENCES public.evenements_operationnels(id),
  -- Heure de lecture sur la tablette (capture) et heure de reception par le serveur.
  lu_le timestamptz NOT NULL,
  recu_le timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.consignes_chauffeur_lectures IS
  'D-215 : accuse de lecture d''une consigne par la tablette du camion (premier accuse seulement) ; ecrit par appareil_accuser_lecture_consigne ; immuable.';

-- Gardes : aucune suppression ; une consigne ne change que pour etre annulee, une fois ;
-- un accuse ne change jamais.
CREATE OR REPLACE FUNCTION public.consignes_chauffeur_garde()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'UPDATE' AND TG_TABLE_NAME = 'consignes_chauffeur' THEN
    IF OLD.annulee_le IS NULL AND NEW.annulee_le IS NOT NULL
       AND (to_jsonb(NEW) - ARRAY['annulee_par', 'annulee_le', 'motif_annulation'])
           = (to_jsonb(OLD) - ARRAY['annulee_par', 'annulee_le', 'motif_annulation']) THEN
      RETURN NEW;
    END IF;
  END IF;
  RAISE EXCEPTION '% : consigne et accuse de lecture immuables (annulation motivee seulement)', TG_TABLE_NAME USING ERRCODE = '42501';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.consignes_chauffeur_garde() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS consignes_chauffeur_garde ON public.consignes_chauffeur;
CREATE TRIGGER consignes_chauffeur_garde BEFORE UPDATE OR DELETE ON public.consignes_chauffeur
  FOR EACH ROW EXECUTE FUNCTION public.consignes_chauffeur_garde();
DROP TRIGGER IF EXISTS consignes_chauffeur_garde_vidage ON public.consignes_chauffeur;
CREATE TRIGGER consignes_chauffeur_garde_vidage BEFORE TRUNCATE ON public.consignes_chauffeur
  FOR EACH STATEMENT EXECUTE FUNCTION public.consignes_chauffeur_garde();
DROP TRIGGER IF EXISTS consignes_lectures_garde ON public.consignes_chauffeur_lectures;
CREATE TRIGGER consignes_lectures_garde BEFORE UPDATE OR DELETE ON public.consignes_chauffeur_lectures
  FOR EACH ROW EXECUTE FUNCTION public.consignes_chauffeur_garde();
DROP TRIGGER IF EXISTS consignes_lectures_garde_vidage ON public.consignes_chauffeur_lectures;
CREATE TRIGGER consignes_lectures_garde_vidage BEFORE TRUNCATE ON public.consignes_chauffeur_lectures
  FOR EACH STATEMENT EXECUTE FUNCTION public.consignes_chauffeur_garde();

-- Perimetre d'une consigne : celui du voyage (depart ou arrivee), sinon le site du poste,
-- sinon (camion seul) les profils sans site. Jamais vehicles.site_id.
CREATE OR REPLACE FUNCTION public.consigne_chauffeur_permise(p_cible text, p_trip uuid, p_site uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT CASE p_cible
           WHEN 'voyage' THEN p_trip IS NOT NULL AND public.voyage_permis(p_trip)
           WHEN 'poste' THEN p_site IS NOT NULL AND public.site_permis(p_site)
           WHEN 'camion' THEN public.perimetre_global_de(auth.uid())
           ELSE false
         END;
$$;
REVOKE EXECUTE ON FUNCTION public.consigne_chauffeur_permise(text, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.consigne_chauffeur_permise(text, uuid, uuid) TO authenticated, service_role;

ALTER TABLE public.consignes_chauffeur ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.consignes_chauffeur_lectures ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.consignes_chauffeur FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.consignes_chauffeur_lectures FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.consignes_chauffeur TO authenticated;
GRANT SELECT ON public.consignes_chauffeur_lectures TO authenticated;
GRANT ALL ON public.consignes_chauffeur TO service_role;
GRANT ALL ON public.consignes_chauffeur_lectures TO service_role;

DROP POLICY IF EXISTS lecture ON public.consignes_chauffeur;
CREATE POLICY lecture ON public.consignes_chauffeur FOR SELECT TO authenticated
  USING ((public.has_module_view('trips') OR public.is_admin()) AND public.consigne_chauffeur_permise(cible, trip_id, site_id));
DROP POLICY IF EXISTS lecture ON public.consignes_chauffeur_lectures;
CREATE POLICY lecture ON public.consignes_chauffeur_lectures FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.consignes_chauffeur c WHERE c.id = consignes_chauffeur_lectures.consigne_id));

-- 3. Bureau : envoi et annulation ------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.envoyer_consigne_chauffeur(
  p_categorie text, p_texte text,
  p_trip_id uuid DEFAULT NULL, p_poste_id uuid DEFAULT NULL, p_vehicle_id uuid DEFAULT NULL,
  p_duree_heures integer DEFAULT 12)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_categorie text := lower(btrim(coalesce(p_categorie, '')));
  v_texte text := btrim(coalesce(p_texte, ''));
  v_groupe uuid := gen_random_uuid();
  v_cible text; v_site uuid; v_camions uuid[]; v_n integer;
  tr public.trips; po public.postes;
BEGIN
  IF NOT (public.has_module_write('trips') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  IF num_nonnulls(p_trip_id, p_poste_id, p_vehicle_id) <> 1 THEN
    RAISE EXCEPTION 'Destinataire : un voyage, un poste ou un camion, un seul' USING ERRCODE = '22023';
  END IF;
  IF NOT (v_categorie = ANY (public.consignes_categories())) THEN
    RAISE EXCEPTION 'Categorie de consigne inconnue (%)', p_categorie USING ERRCODE = '22023';
  END IF;
  IF char_length(v_texte) < 3 OR char_length(v_texte) > 500 THEN
    RAISE EXCEPTION 'Texte de la consigne : 3 a 500 caracteres' USING ERRCODE = '22023';
  END IF;
  IF p_duree_heures IS NULL OR p_duree_heures < 1 OR p_duree_heures > 72 THEN
    RAISE EXCEPTION 'Duree de validite : 1 a 72 heures' USING ERRCODE = '22023';
  END IF;

  IF p_trip_id IS NOT NULL THEN
    v_cible := 'voyage';
    SELECT * INTO tr FROM public.trips WHERE id = p_trip_id;
    IF NOT FOUND OR NOT public.voyage_permis(p_trip_id) THEN
      RAISE EXCEPTION 'Voyage introuvable' USING ERRCODE = 'P0002';
    END IF;
    IF tr.etat IN ('CLOSED', 'CANCELLED', 'REJECTED') THEN
      RAISE EXCEPTION 'Voyage termine (%) : aucune consigne', tr.etat USING ERRCODE = '22023';
    END IF;
    IF tr.vehicle_id IS NULL THEN
      RAISE EXCEPTION 'Voyage sans camion affecte : aucune tablette destinataire' USING ERRCODE = '22023';
    END IF;
    v_site := tr.departure_site_id;
    v_camions := ARRAY[tr.vehicle_id];
  ELSIF p_poste_id IS NOT NULL THEN
    v_cible := 'poste';
    SELECT * INTO po FROM public.postes WHERE id = p_poste_id;
    IF NOT FOUND OR NOT public.site_permis(po.site_id) THEN
      RAISE EXCEPTION 'Poste introuvable' USING ERRCODE = 'P0002';
    END IF;
    IF po.statut NOT IN ('planifie', 'ouvert', 'en_cours') THEN
      RAISE EXCEPTION 'Poste % : aucune consigne', po.statut USING ERRCODE = '22023';
    END IF;
    v_site := po.site_id;
    -- Camions du poste : equipe presente et voyages du poste (date, shift, site de depart) non termines.
    SELECT array_agg(DISTINCT x.vehicle_id) INTO v_camions FROM (
      SELECT e.vehicle_id FROM public.postes_equipe e
       WHERE e.poste_id = po.id AND e.vehicle_id IS NOT NULL AND e.present IS DISTINCT FROM false
      UNION
      SELECT t.vehicle_id FROM public.trips t
       WHERE t.vehicle_id IS NOT NULL AND t.planned_date = po.date_poste AND t.shift_id = po.shift_id
         AND t.departure_site_id = po.site_id
         AND t.etat NOT IN ('CLOSED', 'CANCELLED', 'REJECTED', 'INTERRUPTED')) x;
    IF v_camions IS NULL OR cardinality(v_camions) = 0 THEN
      RAISE EXCEPTION 'Aucun camion affecte a ce poste' USING ERRCODE = '22023';
    END IF;
  ELSE
    v_cible := 'camion';
    IF NOT public.perimetre_global_de(auth.uid()) THEN
      RAISE EXCEPTION 'Consigne a un camion sans voyage ni poste : profil sans site seulement (les camions servent tous les sites)'
        USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.vehicles WHERE id = p_vehicle_id) THEN
      RAISE EXCEPTION 'Camion introuvable' USING ERRCODE = 'P0002';
    END IF;
    v_site := NULL;
    v_camions := ARRAY[p_vehicle_id];
  END IF;

  INSERT INTO public.consignes_chauffeur (groupe_id, cible, vehicle_id, trip_id, poste_id, site_id, categorie, texte, emise_par, emise_le, expire_le)
  SELECT v_groupe, v_cible, c, p_trip_id, p_poste_id, v_site, v_categorie, v_texte, auth.uid(), now(),
         now() + make_interval(hours => p_duree_heures)
    FROM unnest(v_camions) AS c;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN jsonb_build_object('groupe_id', v_groupe, 'cible', v_cible, 'camions', v_n, 'expire_le', now() + make_interval(hours => p_duree_heures));
END;
$$;

CREATE OR REPLACE FUNCTION public.annuler_consigne_chauffeur(p_id uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  c public.consignes_chauffeur;
  v_motif text := btrim(coalesce(p_motif, ''));
BEGIN
  IF NOT (public.has_module_write('trips') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO c FROM public.consignes_chauffeur WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.consigne_chauffeur_permise(c.cible, c.trip_id, c.site_id) THEN
    RAISE EXCEPTION 'Consigne introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF c.annulee_le IS NOT NULL THEN
    RAISE EXCEPTION 'Consigne deja annulee' USING ERRCODE = '22023';
  END IF;
  IF char_length(v_motif) < 5 OR char_length(v_motif) > 500 THEN
    RAISE EXCEPTION 'Motif d''annulation obligatoire (5 a 500 caracteres)' USING ERRCODE = '22023';
  END IF;
  UPDATE public.consignes_chauffeur SET annulee_par = auth.uid(), annulee_le = now(), motif_annulation = v_motif WHERE id = c.id;
END;
$$;

DO $$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['public.envoyer_consigne_chauffeur(text, text, uuid, uuid, uuid, integer)',
                           'public.annuler_consigne_chauffeur(uuid, text)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role', f);
  END LOOP;
END $$;
COMMENT ON FUNCTION public.envoyer_consigne_chauffeur(text, text, uuid, uuid, uuid, integer) IS
  'D-215 : consigne du dispatch vers la tablette d''un camion (voyage), de tous les camions d''un poste, ou d''un camion (profil sans site) ; droit d''ecriture trips, perimetre du voyage ou du site du poste.';
COMMENT ON FUNCTION public.annuler_consigne_chauffeur(uuid, text) IS
  'D-215 : annule une consigne (motif de 5 caracteres au moins) ; la consigne reste tracee.';

-- Lecture du bureau : consignes du perimetre, lu / non lu avec l'heure de lecture.
CREATE OR REPLACE VIEW public.v_consignes_chauffeur WITH (security_barrier = true) AS
SELECT c.id, c.groupe_id, c.cible, c.vehicle_id, v.registration AS immatriculation,
       c.trip_id, tr.reference AS trip_reference, c.poste_id, c.site_id, si.name AS site_nom,
       c.categorie, c.texte, c.emise_par, ep.full_name AS emise_par_nom, c.emise_le, c.expire_le,
       (c.expire_le <= now()) AS expiree,
       c.annulee_le, ap.full_name AS annulee_par_nom, c.motif_annulation,
       l.lu_le, l.recu_le AS lu_recu_le, l.driver_id AS lu_par_driver_id, dr.name AS lu_par_chauffeur_nom
  FROM public.consignes_chauffeur c
  LEFT JOIN public.vehicles v ON v.id = c.vehicle_id
  LEFT JOIN public.trips tr ON tr.id = c.trip_id
  LEFT JOIN public.sites si ON si.id = c.site_id
  LEFT JOIN public.profiles ep ON ep.id = c.emise_par
  LEFT JOIN public.profiles ap ON ap.id = c.annulee_par
  LEFT JOIN public.consignes_chauffeur_lectures l ON l.consigne_id = c.id
  LEFT JOIN public.drivers dr ON dr.id = l.driver_id
 WHERE (public.has_module_view('trips') OR public.is_admin())
   AND public.consigne_chauffeur_permise(c.cible, c.trip_id, c.site_id);
COMMENT ON VIEW public.v_consignes_chauffeur IS
  'D-215 : consignes envoyees aux tablettes, lu / non lu et heure de lecture ; perimetre du lecteur (voyage ou site du poste).';
REVOKE ALL ON public.v_consignes_chauffeur FROM PUBLIC, anon;
GRANT SELECT ON public.v_consignes_chauffeur TO authenticated, service_role;

-- 4. Tablette ---------------------------------------------------------------------------------------
-- Accuse de lecture : la consigne doit viser le camion associe a la tablette a l'heure de
-- lecture (sinon introuvable, rien n'est revele). Un seul accuse par consigne : un second
-- client_id renvoie l'evenement du premier.
CREATE OR REPLACE FUNCTION public.appareil_accuser_lecture_consigne(
  p_client_id uuid, p_capture_le timestamptz, p_consigne_id uuid, p_driver_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.iot_devices := public.gps_appareil_requete();
  v_id uuid := public.terrain_saisie_existante(p_client_id, 'consigne_lue');
  v_emetteur text := 'appareil:' || d.id::text;
  v_camion uuid; s public.services_appareil; c public.consignes_chauffeur;
  v_incoherences jsonb := '[]'::jsonb; v_donnees jsonb;
BEGIN
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;
  IF p_capture_le IS NULL OR p_consigne_id IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de lecture et consigne requises' USING ERRCODE = '22023';
  END IF;
  IF p_capture_le > now() + make_interval(secs => public.gps_parametre('gps_tolerance_futur_secondes', 120)) THEN
    RAISE EXCEPTION 'corps_invalide : heure de lecture dans le futur' USING ERRCODE = '22023';
  END IF;
  v_camion := public.gps_camion_a(d.id, p_capture_le);
  IF v_camion IS NULL THEN
    RAISE EXCEPTION 'appareil_non_associe : tablette sans camion a l''heure de lecture' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO c FROM public.consignes_chauffeur WHERE id = p_consigne_id AND vehicle_id = v_camion FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'consigne_introuvable : aucune consigne de ce camion avec cet identifiant' USING ERRCODE = 'P0002';
  END IF;
  IF c.annulee_le IS NOT NULL THEN
    RAISE EXCEPTION 'consigne_annulee : consigne annulee par le bureau' USING ERRCODE = '22023';
  END IF;
  SELECT l.evenement_id INTO v_id FROM public.consignes_chauffeur_lectures l WHERE l.consigne_id = c.id;
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;

  s := public.gps_service_appareil_a(d.id, p_capture_le);
  IF p_driver_id IS NOT NULL AND p_driver_id IS DISTINCT FROM s.driver_id THEN
    v_incoherences := v_incoherences || to_jsonb(CASE WHEN s.id IS NULL THEN 'aucun_service_a_la_capture' ELSE 'chauffeur_different_du_service' END);
  END IF;
  IF p_capture_le < c.emise_le THEN
    -- Horloge de la tablette en retard : heure conservee telle quelle, ecart consigne.
    v_incoherences := v_incoherences || to_jsonb('lecture_avant_emission'::text);
  END IF;
  v_donnees := jsonb_strip_nulls(jsonb_build_object('consigne_id', c.id, 'groupe_id', c.groupe_id,
    'chauffeur_declare', CASE WHEN p_driver_id IS DISTINCT FROM s.driver_id THEN p_driver_id END));
  IF jsonb_array_length(v_incoherences) > 0 THEN
    v_donnees := v_donnees || jsonb_build_object('incoherences', v_incoherences);
  END IF;

  INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, trip_id, service_id, appareil_id,
    site_id, description, donnees, capture_le, auteur, emetteur, client_id, statut)
  VALUES ('consigne_lue', 'chauffeur', 'information', 'trips', v_camion, s.driver_id, c.trip_id, s.id, d.id,
    c.site_id, NULL, v_donnees, p_capture_le, NULL, v_emetteur, p_client_id::text, 'non_requise')
  ON CONFLICT (emetteur, client_id) WHERE client_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    RETURN public.terrain_saisie_existante(p_client_id, 'consigne_lue');
  END IF;
  INSERT INTO public.consignes_chauffeur_lectures (consigne_id, vehicle_id, appareil_id, driver_id, service_id, evenement_id, lu_le)
  VALUES (c.id, v_camion, d.id, s.driver_id, s.id, v_id, p_capture_le);
  PERFORM public.evenement_journaliser(v_id, 'creation', NULL,
    jsonb_build_object('type', 'consigne_lue', 'consigne_id', c.id, 'appareil_id', d.id, 'vehicle_id', v_camion, 'capture_le', p_capture_le), NULL);
  UPDATE public.iot_devices SET derniere_communication = now() WHERE id = d.id;
  RETURN v_id;
END;
$$;

-- Demande d'assistance : evenement a qualifier (D-159). Le service n'est pas exige (une
-- demande d'aide n'est jamais refusee faute de service) ; chauffeur du service s'il est
-- ouvert ; voyage engage derive par le serveur, celui de la tablette conserve s'il differe ;
-- site = depart du voyage engage, sinon aucun (jamais vehicles.site_id).
CREATE OR REPLACE FUNCTION public.appareil_demander_assistance(
  p_client_id uuid, p_capture_le timestamptz, p_motif text,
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
  v_id uuid := public.terrain_saisie_existante(p_client_id, 'demande_assistance');
  v_motif text := lower(btrim(coalesce(p_motif, '')));
  v_desc text := nullif(btrim(coalesce(p_description, '')), '');
  v_emetteur text := 'appareil:' || d.id::text;
  v_camion uuid; s public.services_appareil; v_trip uuid; v_site uuid;
  v_incoherences jsonb := '[]'::jsonb; v_donnees jsonb;
BEGIN
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;
  IF NOT (v_motif = ANY (public.assistance_motifs())) THEN
    RAISE EXCEPTION 'motif_inconnu : motif d''assistance inconnu (%)', p_motif USING ERRCODE = '22023';
  END IF;
  IF v_motif = 'autre' AND v_desc IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : description requise pour une demande « autre »' USING ERRCODE = '22023';
  END IF;
  IF p_capture_le IS NULL THEN
    RAISE EXCEPTION 'parametre_manquant : heure de capture requise' USING ERRCODE = '22023';
  END IF;
  IF p_capture_le > now() + make_interval(secs => public.gps_parametre('gps_tolerance_futur_secondes', 120)) THEN
    RAISE EXCEPTION 'corps_invalide : heure de capture dans le futur' USING ERRCODE = '22023';
  END IF;
  IF v_desc IS NOT NULL AND char_length(v_desc) > 2000 THEN
    RAISE EXCEPTION 'corps_invalide : description de 2000 caracteres au plus' USING ERRCODE = '22023';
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
  v_trip := public.terrain_voyage_engage(v_camion, s.driver_id);
  IF v_trip IS NOT NULL THEN
    SELECT departure_site_id INTO v_site FROM public.trips WHERE id = v_trip;
  END IF;
  IF p_driver_id IS NOT NULL AND p_driver_id IS DISTINCT FROM s.driver_id THEN
    v_incoherences := v_incoherences || to_jsonb(CASE WHEN s.id IS NULL THEN 'aucun_service_a_la_capture' ELSE 'chauffeur_different_du_service' END);
  END IF;
  IF p_trip_id IS NOT NULL AND p_trip_id IS DISTINCT FROM v_trip THEN
    v_incoherences := v_incoherences || to_jsonb('voyage_different_du_voyage_engage'::text);
  END IF;
  v_donnees := jsonb_strip_nulls(jsonb_build_object('motif', v_motif,
    'chauffeur_declare', CASE WHEN p_driver_id IS DISTINCT FROM s.driver_id THEN p_driver_id END,
    'voyage_declare', CASE WHEN p_trip_id IS DISTINCT FROM v_trip THEN p_trip_id END));
  IF jsonb_array_length(v_incoherences) > 0 THEN
    v_donnees := v_donnees || jsonb_build_object('incoherences', v_incoherences);
  END IF;

  INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, trip_id, service_id, appareil_id,
    site_id, description, donnees, latitude, longitude, precision_m, position_capture_le, capture_le, auteur, emetteur, client_id, statut)
  VALUES ('demande_assistance', 'chauffeur', 'elevee', 'trips', v_camion, s.driver_id, v_trip, s.id, d.id,
    v_site, v_desc, v_donnees, p_latitude, p_longitude, p_precision_m,
    CASE WHEN p_latitude IS NOT NULL THEN p_position_capture_le END, p_capture_le, NULL, v_emetteur, p_client_id::text, 'a_qualifier')
  ON CONFLICT (emetteur, client_id) WHERE client_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    RETURN public.terrain_saisie_existante(p_client_id, 'demande_assistance');
  END IF;
  PERFORM public.evenement_journaliser(v_id, 'creation', NULL,
    jsonb_build_object('type', 'demande_assistance', 'motif', v_motif, 'source', 'chauffeur', 'appareil_id', d.id,
                       'vehicle_id', v_camion, 'trip_id', v_trip, 'capture_le', p_capture_le), NULL);
  UPDATE public.iot_devices SET derniere_communication = now() WHERE id = d.id;
  RETURN v_id;
END;
$$;

-- Aucun appel RPC direct : seulement par appareil_synchroniser (garde de version D-210, archive).
REVOKE EXECUTE ON FUNCTION public.appareil_accuser_lecture_consigne(uuid, timestamptz, uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.appareil_accuser_lecture_consigne(uuid, timestamptz, uuid, uuid) TO service_role;
REVOKE EXECUTE ON FUNCTION public.appareil_demander_assistance(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.appareil_demander_assistance(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)
  TO service_role;
COMMENT ON FUNCTION public.appareil_accuser_lecture_consigne(uuid, timestamptz, uuid, uuid) IS
  'D-215 : accuse de lecture d''une consigne par la tablette du camion destinataire (jeton X-SIGTB-Jeton) ; idempotent, un accuse par consigne.';
COMMENT ON FUNCTION public.appareil_demander_assistance(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid) IS
  'D-215 : demande d''assistance du chauffeur (jeton X-SIGTB-Jeton) ; evenement a qualifier, aucune operation metier.';

INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision, emetteurs) VALUES
  ('appareil_accuser_lecture_consigne', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Accuse de lecture d''une consigne du dispatch par la tablette du camion', 'D-215', ARRAY['appareil']),
  ('appareil_demander_assistance', 'declaration_terrain', 'arbitrage', ARRAY['23505', '23503', '40001'],
   'Demande d''assistance du chauffeur depuis la tablette : evenement a qualifier', 'D-215', ARRAY['appareil'])
ON CONFLICT (fonction) DO UPDATE SET famille = EXCLUDED.famille, regle_conflit = EXCLUDED.regle_conflit,
  codes_conflit = EXCLUDED.codes_conflit, description = EXCLUDED.description, decision = EXCLUDED.decision, emetteurs = EXCLUDED.emetteurs;

-- 5. Mission de la tablette ------------------------------------------------------------------------
-- Voyage engage detaille : valeurs lues telles quelles, null si absentes.
CREATE OR REPLACE FUNCTION public.terrain_mission(p_trip uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'trip_id', t.id, 'reference', t.reference, 'etat', t.etat, 'date_prevue', t.planned_date,
    'ordre', t.shift_sequence,
    'poste_libelle', CASE WHEN ws.id IS NOT NULL THEN ws.display_name || ' du ' || to_char(t.planned_date, 'DD/MM') END,
    'site_chargement', sd.name, 'destination', sa.name,
    'chargeuse', ch.registration, 'immatriculation', v.registration, 'chauffeur_nom', dr.name,
    'distance_prevue_km', t.estimated_distance_km)
    FROM public.trips t
    LEFT JOIN public.work_shifts ws ON ws.id = t.shift_id
    LEFT JOIN public.sites sd ON sd.id = t.departure_site_id
    LEFT JOIN public.sites sa ON sa.id = t.arrival_site_id
    LEFT JOIN public.vehicles ch ON ch.id = t.loader_vehicle_id
    LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
    LEFT JOIN public.drivers dr ON dr.id = t.driver_id
   WHERE p_trip IS NOT NULL AND t.id = p_trip;
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_mission(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_mission(uuid) TO service_role;

-- Voyages suivants du camion : encore a faire (planifies ou affectes), hors voyage engage ;
-- pour le meme poste (date et shift) que le voyage engage, sinon ceux d'hier et d'aujourd'hui.
CREATE OR REPLACE FUNCTION public.terrain_voyages_suivants(p_camion uuid, p_trip uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH engage AS (SELECT planned_date, shift_id FROM public.trips WHERE id = p_trip)
  SELECT coalesce(jsonb_agg(jsonb_build_object('trip_id', x.id, 'reference', x.reference, 'etat', x.etat, 'date_prevue', x.planned_date,
                                               'ordre', x.shift_sequence, 'site_chargement', x.depart, 'destination', x.arrivee)
                            ORDER BY x.planned_date, x.shift_sequence NULLS LAST, x.created_at), '[]'::jsonb)
    FROM (SELECT t.id, t.reference, t.etat, t.planned_date, t.shift_sequence, t.created_at, sd.name AS depart, sa.name AS arrivee
            FROM public.trips t
            LEFT JOIN public.sites sd ON sd.id = t.departure_site_id
            LEFT JOIN public.sites sa ON sa.id = t.arrival_site_id
           WHERE p_camion IS NOT NULL AND t.vehicle_id = p_camion AND t.id IS DISTINCT FROM p_trip
             AND t.etat IN ('PLANNED', 'ASSIGNED')
             AND CASE WHEN EXISTS (SELECT 1 FROM engage)
                      THEN t.planned_date = (SELECT e.planned_date FROM engage e)
                           AND t.shift_id IS NOT DISTINCT FROM (SELECT e.shift_id FROM engage e)
                      ELSE t.planned_date BETWEEN current_date - 1 AND current_date END
           ORDER BY t.planned_date, t.shift_sequence NULLS LAST, t.created_at
           LIMIT 5) x;
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_voyages_suivants(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_voyages_suivants(uuid, uuid) TO service_role;

-- Consignes du camion encore valables (non annulees, non expirees), avec l'heure de lecture.
CREATE OR REPLACE FUNCTION public.terrain_consignes_camion(p_camion uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'categorie', x.categorie, 'texte', x.texte, 'cible', x.cible,
                                               'trip_reference', x.reference, 'emise_le', x.emise_le, 'expire_le', x.expire_le,
                                               'lu_le', x.lu_le)
                            ORDER BY x.emise_le DESC), '[]'::jsonb)
    FROM (SELECT c.id, c.categorie, c.texte, c.cible, tr.reference, c.emise_le, c.expire_le, l.lu_le
            FROM public.consignes_chauffeur c
            LEFT JOIN public.trips tr ON tr.id = c.trip_id
            LEFT JOIN public.consignes_chauffeur_lectures l ON l.consigne_id = c.id
           WHERE p_camion IS NOT NULL AND c.vehicle_id = p_camion AND c.annulee_le IS NULL AND c.expire_le > now()
           ORDER BY c.emise_le DESC
           LIMIT 20) x;
$$;
REVOKE EXECUTE ON FUNCTION public.terrain_consignes_camion(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.terrain_consignes_camion(uuid) TO service_role;

-- Objet service : reprise de 20261226090000 (derniere definition, D-213). D-215 : champs
-- ajoutes mission, voyages_suivants, consignes. Aucun champ existant retire ni renomme.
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
    'mission', public.terrain_mission(v_trip),
    'voyages_suivants', public.terrain_voyages_suivants(v_camion, v_trip),
    'consignes', public.terrain_consignes_camion(v_camion),
    'serveur_le', now());
END;
$$;

-- 6. Centre de controle : reprise de 20261226090000 (derniere definition, D-213) ; D-215 :
-- un accuse de lecture n'ouvre pas de dossier. Reste inchange.
CREATE OR REPLACE FUNCTION public.dossier_ouvrir_evenement(e public.evenements_operationnels)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE r public.regles_controle; v_priorite text; v_libelle text;
BEGIN
  IF e.id IS NULL OR e.statut IN ('rejete', 'doublon') OR EXISTS (SELECT 1 FROM public.dossiers_controle d WHERE d.evenement_id = e.id) THEN
    RETURN NULL;
  END IF;
  -- D-213 : etapes de rotation confirmees ou rejetees depuis leur propre file.
  -- D-215 : accuse de lecture d'une consigne, sans suite a donner.
  IF e.type IN ('etape_voyage', 'consigne_lue') THEN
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
