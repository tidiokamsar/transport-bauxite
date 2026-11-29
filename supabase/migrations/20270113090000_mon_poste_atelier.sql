/*
  # Mon poste (chef de poste) et demandes d'intervention interne a l'atelier KOGON (lot M7, D-240)

  1. Consignes de sortie STRUCTUREES (extension de consignes_sortie / consignes_recues, D-048) :
     - `postes.consignes_sortie_detail` (jsonb) : points d'attention, camions indisponibles
       (identifiant et immatriculation figee), consignes de securite, remarque libre ;
     - `postes.consignes_recues_detail` (jsonb) : reprise au poste suivant du meme site, par
       un declencheur BEFORE sur postes (meme choix de poste source que ouvrir_poste : dernier
       poste clos ou valide du site portant des consignes de sortie). `ouvrir_poste` n'est pas
       redefinie : le texte `consignes_recues` reste compose comme avant ;
     - `cloturer_poste_consignes(...)` : compose le texte `consignes_sortie` (lu par le Dispatch,
       les fiches, les documents et les rapports existants) a partir des quatre champs, appelle
       `cloturer_shift` (motif si voyages non termines, controle de version, droits et presences
       inchanges), puis enregistre le detail. Au moins un champ renseigne (meme « rien a signaler »).
       `cloturer_poste`, `cloturer_shift` et la fiche FCS restent inchangees.
  2. Demandes d'intervention interne (terrain -> atelier KOGON) : `demandes_atelier`, distincte
     des interventions du loueur (`interventions_loueur`, D-022/D-025) et des ordres de travail
     (`maintenance_orders`). Aucune table existante ne convenait : `evenements_operationnels` est
     un evenement a qualifier (D-159) sans circuit d'atelier, `interventions_loueur` exige une
     immobilisation imputee au loueur, `maintenance_orders` est l'ordre lui-meme.
     - creation `creer_demande_atelier` : tout compte actif lisant la flotte (vehicles) ou la
       maintenance, camion du perimetre (`vehicule_permis`), heure du constat (pas dans le
       futur), position facultative (D-258 : geolocalisation facultative, jamais inventee),
       lien facultatif vers la declaration terrain d'origine (evenement lisible du meme camion)
       et vers le voyage ; idempotence par (auteur, client_id) ; file hors ligne (liste blanche
       emetteur `compte`) ;
     - traitement par la maintenance en ecriture (ou administrateur), perimetre
       `ordre_travail_permis` : `prendre_en_charge_demande_atelier`,
       `transformer_demande_atelier` (cree l'ordre de travail par `definir_ordre_travail`,
       atelier interne, et rattache), `rejeter_demande_atelier` (motif), et
       `orienter_demande_atelier_loueur` (motif) : une panne a la charge de Neemba reste une
       immobilisation et une demande d'intervention du loueur (ecrans existants), jamais un
       ordre de travail KOGON ; rien n'est cree automatiquement (le systeme recommande,
       l'humain decide) ;
     - jamais de suppression (declencheur), aucune ecriture directe (droits), journal
       append-only `demandes_atelier_journal` ;
     - photos : pieces D-083, type d'objet `demande_atelier` ; depot par le demandeur ou
       l'atelier, sous reserve du droit d'ecriture d'un module (maintenance, sinon vehicles,
       sinon trips) exige par `enregistrer_piece_jointe` (limite consignee dans D-240).
  Additive et idempotente. Retour arriere : revert de la PR, puis
  `UPDATE public.sync_operations_autorisees SET actif = false WHERE decision = 'D-240'` ;
  les tables et colonnes restent (aucune suppression de donnees).
*/

-- 1. Consignes structurees du poste ----------------------------------------------------------------------
ALTER TABLE public.postes ADD COLUMN IF NOT EXISTS consignes_sortie_detail jsonb;
ALTER TABLE public.postes ADD COLUMN IF NOT EXISTS consignes_recues_detail jsonb;
COMMENT ON COLUMN public.postes.consignes_sortie_detail IS
  'D-240 : consignes de sortie structurees (points_attention, camions_indisponibles [{vehicle_id, immatriculation}], consignes_securite, remarque) ; le texte consignes_sortie en est la composition.';
COMMENT ON COLUMN public.postes.consignes_recues_detail IS
  'D-240 : consignes structurees reprises du poste precedent du site a l''ouverture (poste_source, cloture_le et les champs de consignes_sortie_detail).';

CREATE OR REPLACE FUNCTION public.postes_reprendre_consignes()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s record;
BEGIN
  IF NEW.statut = 'ouvert' AND NEW.consignes_recues_detail IS NULL
     AND (TG_OP = 'INSERT' OR OLD.statut IS DISTINCT FROM 'ouvert') THEN
    -- Meme poste source que ouvrir_poste (passation du texte).
    SELECT p.id, p.cloture_le, p.consignes_sortie_detail INTO s FROM public.postes p
     WHERE p.site_id = NEW.site_id AND p.id <> NEW.id AND p.statut IN ('cloture', 'valide') AND p.consignes_sortie IS NOT NULL
     ORDER BY p.cloture_le DESC LIMIT 1;
    IF FOUND AND s.consignes_sortie_detail IS NOT NULL THEN
      NEW.consignes_recues_detail := s.consignes_sortie_detail
        || jsonb_build_object('poste_source', s.id, 'cloture_le', s.cloture_le);
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.postes_reprendre_consignes() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS postes_reprendre_consignes ON public.postes;
CREATE TRIGGER postes_reprendre_consignes BEFORE INSERT OR UPDATE OF statut ON public.postes
  FOR EACH ROW EXECUTE FUNCTION public.postes_reprendre_consignes();

CREATE OR REPLACE FUNCTION public.cloturer_poste_consignes(
  p_poste_id uuid,
  p_points_attention text,
  p_camions_indisponibles uuid[],
  p_consignes_securite text,
  p_remarque text,
  p_rapport text DEFAULT NULL,
  p_motif text DEFAULT NULL,
  p_version integer DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  p public.postes := public.poste_ecrivable(p_poste_id, 'trips', 'ouvert');
  v_points text := nullif(btrim(coalesce(p_points_attention, '')), '');
  v_secu text := nullif(btrim(coalesce(p_consignes_securite, '')), '');
  v_rem text := nullif(btrim(coalesce(p_remarque, '')), '');
  v_ids uuid[] := ARRAY(SELECT DISTINCT x FROM unnest(coalesce(p_camions_indisponibles, '{}'::uuid[])) x WHERE x IS NOT NULL);
  v_camions jsonb := '[]'::jsonb;
  v_n integer;
  v_texte text;
  v_detail jsonb;
  v_bilan jsonb;
BEGIN
  IF greatest(char_length(coalesce(v_points, '')), char_length(coalesce(v_secu, '')), char_length(coalesce(v_rem, ''))) > 2000 THEN
    RAISE EXCEPTION 'Chaque champ de consigne fait 2000 caracteres au plus' USING ERRCODE = '22023';
  END IF;
  IF cardinality(v_ids) > 100 THEN
    RAISE EXCEPTION 'Cent camions indisponibles au plus' USING ERRCODE = '22023';
  END IF;
  SELECT count(*), coalesce(jsonb_agg(jsonb_build_object('vehicle_id', v.id, 'immatriculation', v.registration) ORDER BY v.registration), '[]'::jsonb)
    INTO v_n, v_camions
    FROM public.vehicles v WHERE v.id = ANY (v_ids) AND public.vehicule_permis(v.id);
  IF v_n <> cardinality(v_ids) THEN
    RAISE EXCEPTION 'Camion indisponible introuvable ou hors perimetre' USING ERRCODE = '22023';
  END IF;
  IF v_points IS NULL AND v_secu IS NULL AND v_rem IS NULL AND v_n = 0 THEN
    RAISE EXCEPTION 'Consignes de passation requises (au moins un champ, meme « rien a signaler »)' USING ERRCODE = '22023';
  END IF;
  v_texte := concat_ws(E'\n',
    'Points d''attention : ' || v_points,
    CASE WHEN v_n > 0 THEN 'Camions indisponibles : '
      || (SELECT string_agg(c ->> 'immatriculation', ', ') FROM jsonb_array_elements(v_camions) c) END,
    'Consignes de securite : ' || v_secu,
    'Remarque : ' || v_rem);
  v_detail := jsonb_build_object('points_attention', v_points, 'camions_indisponibles', v_camions,
    'consignes_securite', v_secu, 'remarque', v_rem);
  v_bilan := public.cloturer_shift(p.id, v_texte, p_rapport, p_motif, p_version);
  UPDATE public.postes SET consignes_sortie_detail = v_detail WHERE id = p.id;
  RETURN v_bilan || jsonb_build_object('consignes_sortie', v_texte, 'consignes_sortie_detail', v_detail);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.cloturer_poste_consignes(uuid, text, uuid[], text, text, text, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cloturer_poste_consignes(uuid, text, uuid[], text, text, text, text, integer) TO authenticated, service_role;
COMMENT ON FUNCTION public.cloturer_poste_consignes(uuid, text, uuid[], text, text, text, text, integer) IS
  'D-240 : cloture du poste avec consignes de sortie structurees ; compose consignes_sortie et passe par cloturer_shift (droits, presences, motif, version inchanges).';

-- 2. Demandes d'intervention interne ------------------------------------------------------------------------
CREATE SEQUENCE IF NOT EXISTS public.demandes_atelier_numero_seq;

CREATE TABLE IF NOT EXISTS public.demandes_atelier (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  numero text NOT NULL UNIQUE,
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id),
  site_id uuid REFERENCES public.sites(id),
  trip_id uuid REFERENCES public.trips(id),
  evenement_id uuid REFERENCES public.evenements_operationnels(id),
  categorie text NOT NULL CHECK (categorie IN ('moteur', 'freinage', 'direction', 'pneumatique', 'electrique', 'hydraulique',
                                               'carrosserie', 'eclairage', 'fuite', 'autre')),
  gravite text NOT NULL CHECK (gravite IN ('faible', 'moyenne', 'elevee', 'critique')),
  immobilisant boolean NOT NULL DEFAULT false,
  description text NOT NULL CHECK (char_length(btrim(description)) BETWEEN 5 AND 2000),
  constate_le timestamptz NOT NULL,
  latitude double precision CHECK (latitude IS NULL OR latitude BETWEEN -90 AND 90),
  longitude double precision CHECK (longitude IS NULL OR longitude BETWEEN -180 AND 180),
  precision_m numeric CHECK (precision_m IS NULL OR precision_m >= 0),
  position_capture_le timestamptz,
  client_id text,
  demande_par uuid NOT NULL REFERENCES auth.users(id),
  demande_le timestamptz NOT NULL DEFAULT now(),
  statut text NOT NULL DEFAULT 'nouvelle' CHECK (statut IN ('nouvelle', 'prise_en_charge', 'transformee', 'rejetee', 'orientee_loueur')),
  pris_en_charge_par uuid REFERENCES auth.users(id),
  pris_en_charge_le timestamptz,
  ordre_travail_id uuid REFERENCES public.maintenance_orders(id),
  traite_par uuid REFERENCES auth.users(id),
  traite_le timestamptz,
  motif text,
  version integer NOT NULL DEFAULT 1,
  CONSTRAINT demandes_atelier_position CHECK ((latitude IS NULL) = (longitude IS NULL)),
  CONSTRAINT demandes_atelier_issue CHECK (
    (statut IN ('nouvelle', 'prise_en_charge') AND traite_le IS NULL AND ordre_travail_id IS NULL)
    OR (statut = 'transformee' AND traite_le IS NOT NULL AND ordre_travail_id IS NOT NULL)
    OR (statut IN ('rejetee', 'orientee_loueur') AND traite_le IS NOT NULL AND char_length(btrim(coalesce(motif, ''))) >= 5))
);
COMMENT ON TABLE public.demandes_atelier IS
  'D-240 : demande d''intervention interne du terrain a l''atelier KOGON ; distincte des interventions du loueur et des ordres de travail ; jamais supprimee.';
CREATE UNIQUE INDEX IF NOT EXISTS demandes_atelier_client ON public.demandes_atelier (demande_par, client_id) WHERE client_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS demandes_atelier_statut ON public.demandes_atelier (statut, demande_le DESC);
CREATE INDEX IF NOT EXISTS demandes_atelier_vehicule ON public.demandes_atelier (vehicle_id, demande_le DESC);

CREATE TABLE IF NOT EXISTS public.demandes_atelier_journal (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  demande_id uuid NOT NULL REFERENCES public.demandes_atelier(id),
  action text NOT NULL CHECK (action IN ('creation', 'prise_en_charge', 'transformation', 'rejet', 'orientation_loueur')),
  statut_avant text,
  statut_apres text NOT NULL,
  motif text,
  donnees jsonb NOT NULL DEFAULT '{}'::jsonb,
  auteur uuid REFERENCES auth.users(id),
  le timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS demandes_atelier_journal_demande ON public.demandes_atelier_journal (demande_id, le);

-- Jamais de suppression ; journal immuable.
CREATE OR REPLACE FUNCTION public.demandes_atelier_garde()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Une demande d''atelier ne se supprime pas : rejet motive' USING ERRCODE = '42501';
  END IF;
  IF TG_TABLE_NAME = 'demandes_atelier_journal' THEN
    RAISE EXCEPTION 'Journal des demandes d''atelier immuable' USING ERRCODE = '42501';
  END IF;
  IF NEW.numero IS DISTINCT FROM OLD.numero OR NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id
     OR NEW.demande_par IS DISTINCT FROM OLD.demande_par OR NEW.constate_le IS DISTINCT FROM OLD.constate_le
     OR NEW.description IS DISTINCT FROM OLD.description OR NEW.client_id IS DISTINCT FROM OLD.client_id THEN
    RAISE EXCEPTION 'Le constat d''origine d''une demande d''atelier est fige' USING ERRCODE = '42501';
  END IF;
  IF OLD.statut IN ('transformee', 'rejetee', 'orientee_loueur') THEN
    RAISE EXCEPTION 'Demande % deja traitee : elle ne change plus', OLD.numero USING ERRCODE = '22023';
  END IF;
  NEW.version := OLD.version + 1;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.demandes_atelier_garde() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS demandes_atelier_garde ON public.demandes_atelier;
CREATE TRIGGER demandes_atelier_garde BEFORE UPDATE OR DELETE ON public.demandes_atelier
  FOR EACH ROW EXECUTE FUNCTION public.demandes_atelier_garde();
DROP TRIGGER IF EXISTS demandes_atelier_journal_garde ON public.demandes_atelier_journal;
CREATE TRIGGER demandes_atelier_journal_garde BEFORE UPDATE OR DELETE ON public.demandes_atelier_journal
  FOR EACH ROW EXECUTE FUNCTION public.demandes_atelier_garde();

-- Lecture : maintenance (ou administrateur) dans le perimetre de l'ordre, ou le demandeur.
CREATE OR REPLACE FUNCTION public.demande_atelier_lisible(p_demande_par uuid, p_site uuid, p_vehicle uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p_demande_par = auth.uid()
      OR ((public.has_module_view('maintenance') OR public.is_admin()) AND public.ordre_travail_permis(p_site, p_vehicle));
$$;
REVOKE EXECUTE ON FUNCTION public.demande_atelier_lisible(uuid, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.demande_atelier_lisible(uuid, uuid, uuid) TO authenticated, service_role;

ALTER TABLE public.demandes_atelier ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.demandes_atelier_journal ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.demandes_atelier, public.demandes_atelier_journal FROM anon, authenticated;
GRANT SELECT ON public.demandes_atelier, public.demandes_atelier_journal TO authenticated;
GRANT ALL ON public.demandes_atelier, public.demandes_atelier_journal TO service_role;
DROP POLICY IF EXISTS lecture ON public.demandes_atelier;
CREATE POLICY lecture ON public.demandes_atelier FOR SELECT TO authenticated
  USING (public.demande_atelier_lisible(demande_par, site_id, vehicle_id));
DROP POLICY IF EXISTS lecture ON public.demandes_atelier_journal;
CREATE POLICY lecture ON public.demandes_atelier_journal FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.demandes_atelier d WHERE d.id = demande_id));

CREATE OR REPLACE VIEW public.v_demandes_atelier WITH (security_invoker = true, security_barrier = true) AS
SELECT d.id, d.numero, d.vehicle_id, v.registration::text AS immatriculation, d.site_id, si.name AS site_nom,
       d.trip_id, tr.reference AS trip_reference, d.evenement_id, d.categorie, d.gravite, d.immobilisant, d.description,
       d.constate_le, d.latitude, d.longitude, d.precision_m, d.position_capture_le, (d.latitude IS NOT NULL) AS position_fournie,
       d.demande_par, dp.full_name AS demande_par_nom, d.demande_le, d.statut,
       d.pris_en_charge_par, pp.full_name AS pris_en_charge_par_nom, d.pris_en_charge_le,
       d.ordre_travail_id, mo.work_order_number AS ordre_travail_numero, d.traite_par, tp.full_name AS traite_par_nom, d.traite_le,
       d.motif, d.version,
       (SELECT count(*) FROM public.pieces_jointes pj
         WHERE pj.objet_type = 'demande_atelier' AND pj.objet_id = d.id AND pj.statut = 'deposee' AND pj.annule_le IS NULL)::int AS nb_pieces
  FROM public.demandes_atelier d
  LEFT JOIN public.vehicles v ON v.id = d.vehicle_id
  LEFT JOIN public.sites si ON si.id = d.site_id
  LEFT JOIN public.trips tr ON tr.id = d.trip_id
  LEFT JOIN public.profiles dp ON dp.id = d.demande_par
  LEFT JOIN public.profiles pp ON pp.id = d.pris_en_charge_par
  LEFT JOIN public.profiles tp ON tp.id = d.traite_par
  LEFT JOIN public.maintenance_orders mo ON mo.id = d.ordre_travail_id;
GRANT SELECT ON public.v_demandes_atelier TO authenticated;
COMMENT ON VIEW public.v_demandes_atelier IS 'D-240 : demandes d''intervention interne lisibles (RLS de demandes_atelier).';

CREATE OR REPLACE FUNCTION public.journaliser_demande_atelier(
  p_demande uuid, p_action text, p_avant text, p_apres text, p_motif text, p_donnees jsonb DEFAULT '{}'::jsonb)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  INSERT INTO public.demandes_atelier_journal (demande_id, action, statut_avant, statut_apres, motif, donnees, auteur)
  VALUES (p_demande, p_action, p_avant, p_apres, p_motif, coalesce(p_donnees, '{}'::jsonb), auth.uid());
$$;
REVOKE EXECUTE ON FUNCTION public.journaliser_demande_atelier(uuid, text, text, text, text, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.journaliser_demande_atelier(uuid, text, text, text, text, jsonb) TO service_role;

CREATE OR REPLACE FUNCTION public.creer_demande_atelier(
  p_client_id text,
  p_vehicle_id uuid,
  p_categorie text,
  p_gravite text,
  p_description text,
  p_constate_le timestamptz,
  p_immobilisant boolean DEFAULT false,
  p_latitude double precision DEFAULT NULL,
  p_longitude double precision DEFAULT NULL,
  p_precision_m numeric DEFAULT NULL,
  p_position_capture_le timestamptz DEFAULT NULL,
  p_trip_id uuid DEFAULT NULL,
  p_evenement_id uuid DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_client text := nullif(btrim(coalesce(p_client_id, '')), '');
  v_id uuid;
  v_site uuid;
  v_trip public.trips;
  v_ev public.evenements_operationnels;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = auth.uid() AND pr.status = 'active') THEN
    RAISE EXCEPTION 'Compte actif requis' USING ERRCODE = '42501';
  END IF;
  IF NOT (public.has_module_view('vehicles') OR public.has_module_view('maintenance') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit de lecture de la flotte ou de la maintenance requis' USING ERRCODE = '42501';
  END IF;
  IF v_client IS NOT NULL THEN
    IF char_length(v_client) > 100 THEN
      RAISE EXCEPTION 'Identifiant client trop long' USING ERRCODE = '22023';
    END IF;
    SELECT d.id INTO v_id FROM public.demandes_atelier d WHERE d.demande_par = auth.uid() AND d.client_id = v_client;
    IF FOUND THEN RETURN v_id; END IF;
  END IF;
  IF p_vehicle_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = p_vehicle_id) OR NOT public.vehicule_permis(p_vehicle_id) THEN
    RAISE EXCEPTION 'Camion introuvable ou hors perimetre' USING ERRCODE = '22023';
  END IF;
  IF p_categorie IS NULL OR p_categorie NOT IN ('moteur', 'freinage', 'direction', 'pneumatique', 'electrique', 'hydraulique',
                                               'carrosserie', 'eclairage', 'fuite', 'autre') THEN
    RAISE EXCEPTION 'Categorie inconnue : %', coalesce(p_categorie, '(vide)') USING ERRCODE = '22023';
  END IF;
  IF p_gravite IS NULL OR p_gravite NOT IN ('faible', 'moyenne', 'elevee', 'critique') THEN
    RAISE EXCEPTION 'Gravite inconnue : %', coalesce(p_gravite, '(vide)') USING ERRCODE = '22023';
  END IF;
  IF char_length(btrim(coalesce(p_description, ''))) NOT BETWEEN 5 AND 2000 THEN
    RAISE EXCEPTION 'Description de 5 a 2000 caracteres' USING ERRCODE = '22023';
  END IF;
  IF p_constate_le IS NULL OR p_constate_le > now() + interval '5 minutes' OR p_constate_le < now() - interval '30 days' THEN
    RAISE EXCEPTION 'Heure du constat requise, ni future ni de plus de 30 jours' USING ERRCODE = '22023';
  END IF;
  IF (p_latitude IS NULL) <> (p_longitude IS NULL)
     OR (p_latitude IS NOT NULL AND (NOT public.terrain_nombre_fini(p_latitude::numeric) OR NOT public.terrain_nombre_fini(p_longitude::numeric)
          OR p_latitude NOT BETWEEN -90 AND 90 OR p_longitude NOT BETWEEN -180 AND 180))
     OR (p_precision_m IS NOT NULL AND (NOT public.terrain_nombre_fini(p_precision_m) OR p_precision_m < 0)) THEN
    RAISE EXCEPTION 'Position invalide (latitude et longitude ensemble, precision positive)' USING ERRCODE = '22023';
  END IF;
  IF p_trip_id IS NOT NULL THEN
    SELECT * INTO v_trip FROM public.trips t WHERE t.id = p_trip_id;
    IF NOT FOUND OR NOT public.voyage_permis(p_trip_id) OR v_trip.vehicle_id IS DISTINCT FROM p_vehicle_id THEN
      RAISE EXCEPTION 'Voyage introuvable, hors perimetre ou d''un autre camion' USING ERRCODE = '22023';
    END IF;
  END IF;
  IF p_evenement_id IS NOT NULL THEN
    SELECT * INTO v_ev FROM public.evenements_operationnels e WHERE e.id = p_evenement_id;
    IF NOT FOUND OR NOT public.evenement_lisible(v_ev.module, v_ev.site_id, v_ev.vehicle_id)
       OR v_ev.vehicle_id IS DISTINCT FROM p_vehicle_id THEN
      RAISE EXCEPTION 'Declaration d''origine introuvable, illisible ou d''un autre camion' USING ERRCODE = '22023';
    END IF;
  END IF;
  -- Site : voyage, sinon declaration d'origine, sinon site du compte, sinon rattachement du camion.
  v_site := coalesce(v_trip.departure_site_id, v_ev.site_id,
                     (SELECT pr.site_id FROM public.profiles pr WHERE pr.id = auth.uid()),
                     (SELECT v.site_id FROM public.vehicles v WHERE v.id = p_vehicle_id));
  INSERT INTO public.demandes_atelier (numero, vehicle_id, site_id, trip_id, evenement_id, categorie, gravite, immobilisant,
    description, constate_le, latitude, longitude, precision_m, position_capture_le, client_id, demande_par)
  VALUES ('DIA-' || to_char(now(), 'YYYY') || '-' || lpad(nextval('public.demandes_atelier_numero_seq')::text, 5, '0'),
    p_vehicle_id, v_site, p_trip_id, p_evenement_id, p_categorie, p_gravite, coalesce(p_immobilisant, false),
    btrim(p_description), p_constate_le, p_latitude, p_longitude, p_precision_m,
    CASE WHEN p_latitude IS NOT NULL THEN p_position_capture_le END, v_client, auth.uid())
  RETURNING id INTO v_id;
  PERFORM public.journaliser_demande_atelier(v_id, 'creation', NULL, 'nouvelle', NULL,
    jsonb_build_object('position_fournie', p_latitude IS NOT NULL));
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.creer_demande_atelier(text, uuid, text, text, text, timestamptz, boolean, double precision, double precision, numeric, timestamptz, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.creer_demande_atelier(text, uuid, text, text, text, timestamptz, boolean, double precision, double precision, numeric, timestamptz, uuid, uuid) TO authenticated, service_role;
COMMENT ON FUNCTION public.creer_demande_atelier(text, uuid, text, text, text, timestamptz, boolean, double precision, double precision, numeric, timestamptz, uuid, uuid) IS
  'D-240 : demande d''intervention interne a l''atelier KOGON (compte lisant la flotte ou la maintenance) ; idempotente par (auteur, client_id).';

-- Verrou et controles communs du traitement (interne).
CREATE OR REPLACE FUNCTION public.demande_atelier_a_traiter(p_id uuid, p_version integer)
RETURNS public.demandes_atelier
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d public.demandes_atelier;
BEGIN
  PERFORM public.exiger_ecriture_maintenance();
  SELECT * INTO d FROM public.demandes_atelier WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.ordre_travail_permis(d.site_id, d.vehicle_id) THEN
    RAISE EXCEPTION 'Demande d''atelier introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  IF p_version IS NOT NULL AND p_version <> d.version THEN
    RAISE EXCEPTION 'Demande modifiee entre-temps (version % au lieu de %) : recharger', d.version, p_version USING ERRCODE = '40001';
  END IF;
  IF d.statut NOT IN ('nouvelle', 'prise_en_charge') THEN
    RAISE EXCEPTION 'Demande % deja traitee (%)', d.numero, d.statut USING ERRCODE = '22023';
  END IF;
  RETURN d;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.demande_atelier_a_traiter(uuid, integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.demande_atelier_a_traiter(uuid, integer) TO service_role;

CREATE OR REPLACE FUNCTION public.prendre_en_charge_demande_atelier(p_id uuid, p_commentaire text DEFAULT NULL, p_version integer DEFAULT NULL)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d public.demandes_atelier := public.demande_atelier_a_traiter(p_id, p_version); v_version integer;
BEGIN
  IF d.statut <> 'nouvelle' THEN
    RAISE EXCEPTION 'Demande % deja prise en charge', d.numero USING ERRCODE = '22023';
  END IF;
  UPDATE public.demandes_atelier SET statut = 'prise_en_charge', pris_en_charge_par = auth.uid(), pris_en_charge_le = now()
   WHERE id = d.id RETURNING version INTO v_version;
  PERFORM public.journaliser_demande_atelier(d.id, 'prise_en_charge', d.statut, 'prise_en_charge',
    nullif(btrim(coalesce(p_commentaire, '')), ''));
  RETURN v_version;
END;
$$;

CREATE OR REPLACE FUNCTION public.transformer_demande_atelier(
  p_id uuid, p_titre text, p_type text DEFAULT 'corrective', p_priorite text DEFAULT NULL, p_date_prevue date DEFAULT NULL,
  p_version integer DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  d public.demandes_atelier := public.demande_atelier_a_traiter(p_id, p_version);
  v_titre text := nullif(btrim(coalesce(p_titre, '')), '');
  v_ordre uuid;
  v_site uuid;
BEGIN
  IF v_titre IS NULL OR char_length(v_titre) > 200 THEN
    RAISE EXCEPTION 'Titre de l''ordre de travail requis (200 caracteres au plus)' USING ERRCODE = '22023';
  END IF;
  IF coalesce(p_type, 'corrective') NOT IN ('corrective', 'preventive') THEN
    RAISE EXCEPTION 'Type d''ordre inconnu : %', p_type USING ERRCODE = '22023';
  END IF;
  IF p_priorite IS NOT NULL AND p_priorite NOT IN ('low', 'medium', 'high', 'urgent') THEN
    RAISE EXCEPTION 'Priorite inconnue : %', p_priorite USING ERRCODE = '22023';
  END IF;
  -- Site de l'ordre = site de rattachement du camion s'il est connu (garde_ordre_travail), sinon celui de la demande.
  v_site := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = d.vehicle_id), d.site_id);
  v_ordre := public.definir_ordre_travail(NULL, jsonb_build_object(
      'vehicle_id', d.vehicle_id, 'title', v_titre,
      'description', d.description || E'\n(Demande d''atelier ' || d.numero || ', constat du '
                     || to_char(d.constate_le AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI') || ' UTC)',
      'maintenance_type', coalesce(p_type, 'corrective'),
      'priority', coalesce(p_priorite, CASE d.gravite WHEN 'critique' THEN 'urgent' WHEN 'elevee' THEN 'high' WHEN 'moyenne' THEN 'medium' ELSE 'low' END),
      'workshop', 'internal', 'site_id', v_site, 'scheduled_date', p_date_prevue),
    'Demande d''atelier ' || d.numero);
  UPDATE public.demandes_atelier SET statut = 'transformee', ordre_travail_id = v_ordre, traite_par = auth.uid(), traite_le = now(),
    pris_en_charge_par = coalesce(pris_en_charge_par, auth.uid()), pris_en_charge_le = coalesce(pris_en_charge_le, now())
   WHERE id = d.id;
  PERFORM public.journaliser_demande_atelier(d.id, 'transformation', d.statut, 'transformee', NULL,
    jsonb_build_object('ordre_travail_id', v_ordre));
  RETURN v_ordre;
END;
$$;

CREATE OR REPLACE FUNCTION public.rejeter_demande_atelier(p_id uuid, p_motif text, p_version integer DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d public.demandes_atelier := public.demande_atelier_a_traiter(p_id, p_version); v_motif text := btrim(coalesce(p_motif, ''));
BEGIN
  IF char_length(v_motif) < 5 THEN
    RAISE EXCEPTION 'Motif du rejet requis (5 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  UPDATE public.demandes_atelier SET statut = 'rejetee', motif = v_motif, traite_par = auth.uid(), traite_le = now() WHERE id = d.id;
  PERFORM public.journaliser_demande_atelier(d.id, 'rejet', d.statut, 'rejetee', v_motif);
END;
$$;

CREATE OR REPLACE FUNCTION public.orienter_demande_atelier_loueur(p_id uuid, p_motif text, p_version integer DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d public.demandes_atelier := public.demande_atelier_a_traiter(p_id, p_version); v_motif text := btrim(coalesce(p_motif, ''));
BEGIN
  IF char_length(v_motif) < 5 THEN
    RAISE EXCEPTION 'Motif de l''orientation vers le loueur requis (5 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  UPDATE public.demandes_atelier SET statut = 'orientee_loueur', motif = v_motif, traite_par = auth.uid(), traite_le = now() WHERE id = d.id;
  PERFORM public.journaliser_demande_atelier(d.id, 'orientation_loueur', d.statut, 'orientee_loueur', v_motif);
END;
$$;

REVOKE EXECUTE ON FUNCTION public.prendre_en_charge_demande_atelier(uuid, text, integer) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.transformer_demande_atelier(uuid, text, text, text, date, integer) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.rejeter_demande_atelier(uuid, text, integer) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.orienter_demande_atelier_loueur(uuid, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.prendre_en_charge_demande_atelier(uuid, text, integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.transformer_demande_atelier(uuid, text, text, text, date, integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.rejeter_demande_atelier(uuid, text, integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.orienter_demande_atelier_loueur(uuid, text, integer) TO authenticated, service_role;
COMMENT ON FUNCTION public.orienter_demande_atelier_loueur(uuid, text, integer) IS
  'D-240 : panne a la charge du loueur ; la demande est close avec motif, l''immobilisation et la demande d''intervention Neemba se font par leurs ecrans (rien de cree automatiquement).';

-- 3. Pieces D-083 : type demande_atelier (photos du constat) --------------------------------------------------
DO $$
DECLARE c record;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.pieces_jointes'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) LIKE '%objet_type%' LOOP
    EXECUTE format('ALTER TABLE public.pieces_jointes DROP CONSTRAINT %I', c.conname);
  END LOOP;
END $$;
ALTER TABLE public.pieces_jointes ADD CONSTRAINT pieces_jointes_objet_type_check
  CHECK (objet_type IN ('voyage', 'ticket_pesee_cbg', 'releve_compteur', 'releve_cbg',
                        'livraison_carburant_cbg', 'document',
                        'pneu', 'pneu_inspection', 'pneu_intervention', 'cachet', 'fiche', 'evenement_operationnel',
                        'plan_site',
                        'facture', 'facture_fournisseur', 'paiement_fournisseur', 'ordre_travail',
                        'defaut_vehicule', 'demande_atelier'));

-- piece_resoudre_objet : reprise de 20261231100000, type demande_atelier (D-240) ajoute.
CREATE OR REPLACE FUNCTION public.piece_resoudre_objet(
  p_objet_type text, p_objet_id uuid,
  OUT trouve boolean, OUT module text, OUT site_id uuid, OUT permis boolean
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_dep uuid; v_arr uuid; v_tire_ligne public.tires; v_veh uuid; v_statut text; v_auteur uuid;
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
  ELSIF p_objet_type = 'plan_site' THEN
    -- D-206 : image d'un plan de site ; depot seulement sur un brouillon.
    SELECT ps.site_id, ps.statut INTO site_id, v_statut FROM public.plans_site ps WHERE ps.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'settings'; permis := public.site_permis(site_id) AND v_statut = 'brouillon'; END IF;
  ELSIF p_objet_type = 'facture' THEN
    -- D-254 : facture ou avoir CBG ; site = celui de la reconciliation (avoir : celle de la facture d'origine).
    SELECT coalesce(r.site_arrivee_id, r.site_depart_id) INTO site_id
      FROM public.factures f
      LEFT JOIN public.factures o ON o.id = f.facture_origine_id
      LEFT JOIN public.reconciliations r
        ON r.id = CASE WHEN f.type = 'avoir' THEN o.reconciliation_id ELSE f.reconciliation_id END
     WHERE f.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'invoices'; permis := public.facture_site_permise(p_objet_id); END IF;
  ELSIF p_objet_type = 'facture_fournisseur' THEN
    -- D-254 : facture du loueur ; aucun site fiable (D-225) : profils globaux.
    PERFORM 1 FROM public.factures_fournisseur ff WHERE ff.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'contracts'; site_id := NULL;
      permis := public.facture_fournisseur_site_permise(p_objet_id); END IF;
  ELSIF p_objet_type = 'paiement_fournisseur' THEN
    -- D-254 : preuve de paiement (ordre de virement, recu) ; perimetre D-225.
    SELECT p.facture_fournisseur_id, p.purchase_order_id INTO v_dep, v_arr
      FROM public.paiements_fournisseur p WHERE p.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'invoices'; site_id := NULL;
      permis := public.paiement_fournisseur_site_permis(v_dep, v_arr); END IF;
  ELSIF p_objet_type = 'ordre_travail' THEN
    -- D-254 : ordre de travail de maintenance ; perimetre site et engin.
    SELECT m.site_id, m.vehicle_id INTO site_id, v_veh FROM public.maintenance_orders m WHERE m.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance'; permis := public.ordre_travail_permis(site_id, v_veh); END IF;
  ELSIF p_objet_type = 'defaut_vehicule' THEN
    -- D-232 : preuve de la levee d'un defaut ; module ecrit par l'appelant (maintenance, sinon vehicles).
    SELECT dv.site_id, dv.vehicle_id INTO site_id, v_veh FROM public.defauts_vehicule dv WHERE dv.id = p_objet_id;
    IF FOUND THEN trouve := true;
      module := CASE WHEN public.has_module_write('maintenance') THEN 'maintenance' ELSE 'vehicles' END;
      permis := public.vehicule_permis(v_veh); END IF;
  ELSIF p_objet_type = 'demande_atelier' THEN
    -- D-240 : photos du constat ; le demandeur ou l'atelier du perimetre ; module ecrit par l'appelant.
    SELECT da.site_id, da.vehicle_id, da.demande_par INTO site_id, v_veh, v_auteur FROM public.demandes_atelier da WHERE da.id = p_objet_id;
    IF FOUND THEN trouve := true;
      module := CASE WHEN public.has_module_write('maintenance') THEN 'maintenance'
                     WHEN public.has_module_write('vehicles') THEN 'vehicles'
                     WHEN public.has_module_write('trips') THEN 'trips' ELSE 'maintenance' END;
      permis := v_auteur = auth.uid()
             OR ((public.has_module_write('maintenance') OR public.is_admin()) AND public.ordre_travail_permis(site_id, v_veh)); END IF;
  END IF;
  permis := coalesce(permis, false);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) TO service_role;

-- piece_objet_lisible : reprise de 20261231100000, type demande_atelier (D-240) ajoute.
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
  ELSIF p_objet_type = 'plan_site' THEN
    -- D-206 : lisible si le plan l'est (politique de plans_site).
    RETURN EXISTS (SELECT 1 FROM public.plans_site ps WHERE ps.id = p_objet_id AND public.plan_site_lisible(ps.site_id, ps.statut));
  ELSIF p_objet_type = 'facture' THEN
    -- D-254 : meme regle que la politique de lecture de factures (module et D-225).
    RETURN (public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.factures f WHERE f.id = p_objet_id)
       AND public.facture_site_permise(p_objet_id);
  ELSIF p_objet_type = 'facture_fournisseur' THEN
    RETURN (public.has_module_view('contracts') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.factures_fournisseur ff WHERE ff.id = p_objet_id)
       AND public.facture_fournisseur_site_permise(p_objet_id);
  ELSIF p_objet_type = 'paiement_fournisseur' THEN
    RETURN (public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.paiements_fournisseur p WHERE p.id = p_objet_id
                    AND public.paiement_fournisseur_site_permis(p.facture_fournisseur_id, p.purchase_order_id));
  ELSIF p_objet_type = 'ordre_travail' THEN
    RETURN (public.has_module_view('maintenance') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.maintenance_orders m WHERE m.id = p_objet_id
                    AND public.ordre_travail_permis(m.site_id, m.vehicle_id));
  ELSIF p_objet_type = 'defaut_vehicule' THEN
    -- D-232 : meme regle que la politique de lecture de defauts_vehicule.
    RETURN EXISTS (SELECT 1 FROM public.defauts_vehicule dv WHERE dv.id = p_objet_id AND public.defaut_vehicule_lisible(dv.vehicle_id));
  ELSIF p_objet_type = 'demande_atelier' THEN
    -- D-240 : meme regle que la politique de lecture de demandes_atelier.
    RETURN EXISTS (SELECT 1 FROM public.demandes_atelier da WHERE da.id = p_objet_id
                    AND public.demande_atelier_lisible(da.demande_par, da.site_id, da.vehicle_id));
  END IF;
  RETURN false;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) TO authenticated, service_role;

-- 4. File hors ligne : creation par un compte (emetteur compte seul) -------------------------------------------
INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision, emetteurs) VALUES
  ('creer_demande_atelier', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Demande d''intervention interne a l''atelier KOGON : idempotente par (auteur, client_id) ; camion hors perimetre ou heure invalide refuses', 'D-240', ARRAY['compte'])
ON CONFLICT (fonction) DO UPDATE SET famille = EXCLUDED.famille, regle_conflit = EXCLUDED.regle_conflit,
  codes_conflit = EXCLUDED.codes_conflit, description = EXCLUDED.description, decision = EXCLUDED.decision,
  emetteurs = EXCLUDED.emetteurs, actif = true;
