/*
  # Fiche FER, ecart de rotation, au moteur generique (D-179 ; socle D-138,
  # moteur D-170, catalogue D-144, voyages D-142, D-148, D-149)

  Migration additive et idempotente. Aucune migration existante modifiee ;
  controler_fiche, valider_fiche, fiche_feuille, saisir_fiche_generique et
  saisir_ligne_fiche ne sont pas touchees : tout passe par le registre
  fiches_types_generiques. Rien ne compte avant la validation par une autre
  personne (D-138).

  Metier : la FER consigne un ecart constate sur une rotation (voyage) entre
  ce qui etait prevu ou declare et ce qui est constate. Elle ne corrige
  jamais le voyage : l'etat d'un voyage ne change que par les fonctions du
  cycle (avancer_voyage) et un ticket ne se rectifie que par sa fonction.
  A la validation, chaque ligne devient un fait trace, rattache au voyage,
  dans une table propre (aucune table existante ne convenait : trip_events
  est le journal des changements d'etat, une ligne sans changement d'etat y
  fausserait les etapes et les controles de la FR ; les anomalies de
  reconciliation et de pesee sont calculees, jamais saisies).

  Pas de doublon avec la FR : fiche_rotation_ecarts_socle (D-138) confronte
  automatiquement ticket, compteurs et heures de la FR a SIGTB ; la FER est
  le constat humain d'un ecart que ces controles ne voient pas (rotation non
  effectuee, camion ou chauffeur different, destination differente, ticket
  manquant ou en double, kilometrage incoherent, retard important,
  chargement refuse, autre).

  1. Gabarit FER version 2 (circuit recopie de la version 1, visa du chef
     d'exploitation ; version 1 laissee) : rotation concernee (voyage,
     camion, chauffeur, origine, destination), grille des ecarts (heure,
     type en liste fermee, prevu ou declare, constate, observation, piece),
     signatures de l'agent et visa du chef d'exploitation. Aucune valeur.
  2. ecarts_rotation : numerotee ER-AAAA-NNNNN, journal immuable, jamais
     supprimee ; statut a_traiter puis traite (decision confirme ou
     non_fonde, motif obligatoire, par une autre personne que les auteurs de
     la saisie de la fiche) ; lecture : droit trips et perimetre du voyage ;
     ecriture par fonctions serveur seulement.
  3. imprimer_fiche_ecart_rotation : FER preremplie depuis un voyage
     (reference, camion, chauffeur, origine, destination lus dans SIGTB) ;
     une fiche active par voyage, reimpression = copie. La feuille vierge
     passe par imprimer_fiche (ecran commun).
  4. Fonction de ligne (validation seulement) et controle propre au type
     (ecarts signales, jamais corriges).
  5. Registre et catalogue (FER operationnelle).
*/

-- =====================================================================
-- 1. Gabarit : version 2 du modele FER (circuit recopie)
-- =====================================================================
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
SELECT m.code, 2, 'Écart de rotation', m.famille, m.module, 'paysage',
       'Consigner un écart constaté sur une rotation entre ce qui était prévu ou déclaré et ce qui est constaté ; enregistré comme fait rattaché au voyage à la validation dans SIGTB par une autre personne. Le voyage n''est jamais corrigé d''office.',
       '[{"type":"entete","champs":["fiche","date","site","agent"]},
         {"type":"releves","titre":"Rotation concernée","champs":[
           {"cle":"voyage","libelle":"Référence du voyage","type":"texte"},
           {"cle":"camion","libelle":"Camion (immatriculation)","type":"texte"},
           {"cle":"chauffeur","libelle":"Chauffeur","type":"texte"},
           {"cle":"origine","libelle":"Lieu de chargement","type":"texte"},
           {"cle":"destination","libelle":"Destination prévue","type":"texte"}]},
         {"type":"grille","cle":"ecarts","titre":"Écarts constatés","colonnes":[
           {"cle":"rang","libelle":"N°","type":"rang"},
           {"cle":"heure","libelle":"Heure du constat","type":"heure"},
           {"cle":"type_ecart","libelle":"Type d''écart","type":"texte","obligatoire":true,"options":[
             {"valeur":"rotation_non_effectuee","libelle":"Rotation non effectuée"},
             {"valeur":"camion_different","libelle":"Camion différent"},
             {"valeur":"chauffeur_different","libelle":"Chauffeur différent"},
             {"valeur":"destination_differente","libelle":"Destination différente"},
             {"valeur":"ticket_manquant","libelle":"Ticket CBG manquant"},
             {"valeur":"ticket_double","libelle":"Ticket CBG en double"},
             {"valeur":"kilometrage_incoherent","libelle":"Kilométrage incohérent"},
             {"valeur":"retard_important","libelle":"Retard important"},
             {"valeur":"chargement_refuse","libelle":"Chargement refusé"},
             {"valeur":"autre","libelle":"Autre (préciser)"}]},
           {"cle":"attendu","libelle":"Prévu ou déclaré","type":"texte"},
           {"cle":"constate","libelle":"Constaté","type":"texte","obligatoire":true},
           {"cle":"observation","libelle":"Observation","type":"texte"},
           {"cle":"piece","libelle":"Pièce (n° de ticket, bon, photo)","type":"texte"}],"lignes_libres":6},
         {"type":"observations","libelle":"Observations"},
         {"type":"consignes","texte":"Une ligne par écart. Noter ce qui est lu ou vu, jamais une estimation. « Autre » : préciser en observation. Ticket en double : noter le numéro du ticket dans « Constaté ». Le voyage n''est pas corrigé par cette fiche : l''écart est tracé à la validation dans SIGTB par une autre personne, puis traité avec une décision motivée."},
         {"type":"signatures","cases":[{"role":"agent","libelle":"Agent qui constate"},{"role":"chef","libelle":"Visa du chef d''exploitation"}]}]'::jsonb,
       m.cachet_physique_requis, m.type_fiche, m.objet_type, m.jeu_donnees, m.periodique, m.etats_source
  FROM public.documents_modeles m
 WHERE m.code = 'FER' AND m.version = 1
ON CONFLICT (code, version) DO NOTHING;

INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
  type_etape, cachet_requis, cachet, obligatoire)
SELECT c.modele_code, 2, c.ordre, c.groupe, c.role_requis, c.libelle, c.type_etape, c.cachet_requis, c.cachet, c.obligatoire
  FROM public.documents_circuits c
 WHERE c.modele_code = 'FER' AND c.modele_version = 1 AND c.actif
   AND EXISTS (SELECT 1 FROM public.documents_modeles m WHERE m.code = 'FER' AND m.version = 2)
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

-- =====================================================================
-- 2. Ecarts de rotation : faits traces, rattaches au voyage
-- =====================================================================
CREATE SEQUENCE IF NOT EXISTS public.ecarts_rotation_numero_seq;
REVOKE ALL ON SEQUENCE public.ecarts_rotation_numero_seq FROM PUBLIC, anon, authenticated;
GRANT ALL ON SEQUENCE public.ecarts_rotation_numero_seq TO service_role;

CREATE TABLE IF NOT EXISTS public.ecarts_rotation (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  numero text NOT NULL UNIQUE,
  trip_id uuid NOT NULL REFERENCES public.trips(id),
  fiche_id uuid REFERENCES public.fiches_terrain(id),
  fiche_rang integer,
  type_ecart text NOT NULL CHECK (type_ecart IN ('rotation_non_effectuee', 'camion_different', 'chauffeur_different',
    'destination_differente', 'ticket_manquant', 'ticket_double', 'kilometrage_incoherent', 'retard_important',
    'chargement_refuse', 'autre')),
  attendu text,
  constate text NOT NULL CHECK (btrim(constate) <> ''),
  constate_le timestamptz,
  observation text,
  piece text,
  statut text NOT NULL DEFAULT 'a_traiter' CHECK (statut IN ('a_traiter', 'traite')),
  decision text CHECK (decision IS NULL OR decision IN ('confirme', 'non_fonde')),
  motif_decision text,
  enregistre_par uuid REFERENCES auth.users(id),
  enregistre_le timestamptz NOT NULL DEFAULT clock_timestamp(),
  decide_par uuid REFERENCES auth.users(id),
  decide_le timestamptz,
  UNIQUE (fiche_id, fiche_rang),
  CHECK (type_ecart <> 'autre' OR nullif(btrim(coalesce(observation, '')), '') IS NOT NULL),
  CHECK ((statut = 'a_traiter' AND decision IS NULL AND decide_par IS NULL AND decide_le IS NULL)
      OR (statut = 'traite' AND decision IS NOT NULL AND nullif(btrim(coalesce(motif_decision, '')), '') IS NOT NULL
          AND decide_le IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS idx_ecarts_rotation_trip ON public.ecarts_rotation (trip_id, enregistre_le);
CREATE INDEX IF NOT EXISTS idx_ecarts_rotation_statut ON public.ecarts_rotation (statut, enregistre_le);

CREATE TABLE IF NOT EXISTS public.ecarts_rotation_journal (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  ecart_id uuid NOT NULL REFERENCES public.ecarts_rotation(id),
  action text NOT NULL,
  statut_avant text,
  statut_apres text NOT NULL,
  motif text,
  donnees jsonb NOT NULL DEFAULT '{}'::jsonb,
  auteur uuid REFERENCES auth.users(id),
  survenu_le timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX IF NOT EXISTS idx_ecarts_rotation_journal ON public.ecarts_rotation_journal (ecart_id, survenu_le);

-- Jamais de suppression ; le constat est fige ; seule la decision s'ajoute,
-- une fois ; le journal est immuable.
CREATE OR REPLACE FUNCTION public.garde_ecarts_rotation()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v_decision text[] := ARRAY['statut', 'decision', 'motif_decision', 'decide_par', 'decide_le'];
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Un ecart de rotation ne se supprime pas : le traiter avec une decision motivee' USING ERRCODE = '42501';
  END IF;
  IF TG_TABLE_NAME = 'ecarts_rotation_journal' THEN
    RAISE EXCEPTION 'Journal des ecarts de rotation immuable' USING ERRCODE = '42501';
  END IF;
  IF (to_jsonb(NEW) - v_decision) IS DISTINCT FROM (to_jsonb(OLD) - v_decision) THEN
    RAISE EXCEPTION 'Ecart % : constat fige (nouvelle fiche FER pour un autre constat)', OLD.numero USING ERRCODE = '42501';
  END IF;
  IF OLD.statut <> 'a_traiter' THEN
    RAISE EXCEPTION 'Ecart % deja traite : decision figee', OLD.numero USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.garde_ecarts_rotation() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS garde_ecarts_rotation ON public.ecarts_rotation;
CREATE TRIGGER garde_ecarts_rotation BEFORE UPDATE OR DELETE ON public.ecarts_rotation
  FOR EACH ROW EXECUTE FUNCTION public.garde_ecarts_rotation();
DROP TRIGGER IF EXISTS garde_ecarts_rotation_journal ON public.ecarts_rotation_journal;
CREATE TRIGGER garde_ecarts_rotation_journal BEFORE UPDATE OR DELETE ON public.ecarts_rotation_journal
  FOR EACH ROW EXECUTE FUNCTION public.garde_ecarts_rotation();

ALTER TABLE public.ecarts_rotation ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ecarts_rotation_journal ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.ecarts_rotation, public.ecarts_rotation_journal FROM anon, authenticated;
GRANT SELECT ON public.ecarts_rotation, public.ecarts_rotation_journal TO authenticated;
GRANT ALL ON public.ecarts_rotation, public.ecarts_rotation_journal TO service_role;
DROP POLICY IF EXISTS lecture ON public.ecarts_rotation;
CREATE POLICY lecture ON public.ecarts_rotation FOR SELECT TO authenticated
  USING (public.is_admin() OR (public.has_module_view('trips') AND public.voyage_permis(trip_id)));
DROP POLICY IF EXISTS lecture ON public.ecarts_rotation_journal;
CREATE POLICY lecture ON public.ecarts_rotation_journal FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.ecarts_rotation e WHERE e.id = ecart_id));

-- Enregistrement d'un ecart : appele a la validation d'une FER seulement
-- (rien ne compte avant la validation, D-138) ; idempotent par ligne de
-- fiche. Le voyage n'est pas touche.
CREATE OR REPLACE FUNCTION public.enregistrer_ecart_rotation(
  p_trip_id uuid, p_type text, p_attendu text, p_constate text, p_constate_le timestamptz DEFAULT NULL,
  p_observation text DEFAULT NULL, p_piece text DEFAULT NULL, p_fiche_id uuid DEFAULT NULL, p_fiche_rang integer DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_id uuid; v_numero text; v_type text := lower(btrim(coalesce(p_type, '')));
BEGIN
  IF NOT (public.has_module_write('trips') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  IF p_trip_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.trips WHERE id = p_trip_id) THEN
    RAISE EXCEPTION 'Voyage introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.voyage_permis(p_trip_id) THEN
    RAISE EXCEPTION 'Voyage hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF v_type NOT IN ('rotation_non_effectuee', 'camion_different', 'chauffeur_different', 'destination_differente',
                    'ticket_manquant', 'ticket_double', 'kilometrage_incoherent', 'retard_important', 'chargement_refuse', 'autre') THEN
    RAISE EXCEPTION 'Type d''ecart inconnu : %', coalesce(nullif(v_type, ''), '(vide)') USING ERRCODE = '22023';
  END IF;
  IF nullif(btrim(coalesce(p_constate, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Valeur constatee requise (lue, jamais estimee)' USING ERRCODE = '22023';
  END IF;
  IF v_type = 'autre' AND nullif(btrim(coalesce(p_observation, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Ecart « autre » : observation requise' USING ERRCODE = '22023';
  END IF;
  IF p_fiche_id IS NOT NULL THEN
    SELECT id INTO v_id FROM public.ecarts_rotation WHERE fiche_id = p_fiche_id AND fiche_rang = p_fiche_rang;
    IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  END IF;
  v_numero := 'ER-' || to_char(now(), 'YYYY') || '-' || lpad(nextval('public.ecarts_rotation_numero_seq')::text, 5, '0');
  INSERT INTO public.ecarts_rotation (numero, trip_id, fiche_id, fiche_rang, type_ecart, attendu, constate, constate_le,
    observation, piece, enregistre_par)
  VALUES (v_numero, p_trip_id, p_fiche_id, p_fiche_rang, v_type, nullif(btrim(coalesce(p_attendu, '')), ''), btrim(p_constate),
    p_constate_le, nullif(btrim(coalesce(p_observation, '')), ''), nullif(btrim(coalesce(p_piece, '')), ''), auth.uid())
  RETURNING id INTO v_id;
  INSERT INTO public.ecarts_rotation_journal (ecart_id, action, statut_avant, statut_apres, donnees, auteur)
  VALUES (v_id, 'enregistrement', NULL, 'a_traiter', jsonb_build_object('fiche_id', p_fiche_id, 'rang', p_fiche_rang), auth.uid());
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.enregistrer_ecart_rotation(uuid, text, text, text, timestamptz, text, text, uuid, integer)
  FROM PUBLIC, anon, authenticated;

-- Traitement : une decision motivee (confirme ou non fonde), une seule fois,
-- par une autre personne que les auteurs de la saisie de la fiche. La suite
-- eventuelle (etape du voyage, rectification du ticket, contestation) passe
-- par la fonction metier de son module : rien n'est corrige ici.
CREATE OR REPLACE FUNCTION public.traiter_ecart_rotation(p_id uuid, p_decision text, p_motif text)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE e public.ecarts_rotation; v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
BEGIN
  IF NOT (public.has_module_write('trips') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO e FROM public.ecarts_rotation WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.voyage_permis(e.trip_id) THEN
    RAISE EXCEPTION 'Ecart introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  IF e.statut <> 'a_traiter' THEN
    RAISE EXCEPTION 'Ecart % deja traite (%)', e.numero, e.decision USING ERRCODE = '22023';
  END IF;
  IF p_decision IS NULL OR p_decision NOT IN ('confirme', 'non_fonde') THEN
    RAISE EXCEPTION 'Decision attendue : confirme ou non_fonde' USING ERRCODE = '22023';
  END IF;
  IF v_motif IS NULL THEN
    RAISE EXCEPTION 'Motif de la decision obligatoire' USING ERRCODE = '22023';
  END IF;
  IF e.fiche_id IS NOT NULL AND (
       EXISTS (SELECT 1 FROM public.fiches_terrain f
                WHERE f.id = e.fiche_id AND public.separation_violee(f.saisie_par, 'trips', 'trips', f.saisie_le))
    OR EXISTS (SELECT 1 FROM public.fiches_journal j
                WHERE j.fiche_id = e.fiche_id AND j.auteur IS NOT NULL
                  AND j.action IN ('saisie', 'saisie_anticipee', 'correction', 'brouillon', 'fin_saisie', 'debut_saisie')
                  AND public.separation_violee(j.auteur, 'trips', 'trips', j.survenu_le))) THEN
    RAISE EXCEPTION 'separation_violee : la decision revient a une autre personne que les auteurs de la saisie de la fiche'
      USING ERRCODE = '42501';
  END IF;
  UPDATE public.ecarts_rotation
     SET statut = 'traite', decision = p_decision, motif_decision = v_motif, decide_par = auth.uid(), decide_le = clock_timestamp()
   WHERE id = e.id;
  INSERT INTO public.ecarts_rotation_journal (ecart_id, action, statut_avant, statut_apres, motif, donnees, auteur)
  VALUES (e.id, 'traitement', e.statut, 'traite', v_motif, jsonb_build_object('decision', p_decision), auth.uid());
  RETURN p_decision;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.traiter_ecart_rotation(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.traiter_ecart_rotation(uuid, text, text) TO authenticated;

-- =====================================================================
-- 3. Impression depuis un voyage (geste 1, FER preremplie)
-- =====================================================================
-- Une FER active par voyage ; reimpression = copie identifiee.
CREATE UNIQUE INDEX IF NOT EXISTS fiches_terrain_fer_active
  ON public.fiches_terrain (trip_id)
  WHERE type = 'ecart_rotation' AND trip_id IS NOT NULL AND etat NOT IN ('annulee', 'validee', 'archivee');

CREATE OR REPLACE FUNCTION public.imprimer_fiche_ecart_rotation(
  p_trip_id uuid, p_agent text DEFAULT NULL, p_motif text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  t public.trips; v_id uuid; v_numero text; v_creee boolean := false; v_copie integer; v_site uuid; v_entete jsonb;
BEGIN
  IF NOT public.has_module_write('trips') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.fiches_catalogue c WHERE c.code = 'FER' AND c.active) THEN
    RAISE EXCEPTION 'Fiche FER hors catalogue actif' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO t FROM public.trips WHERE id = p_trip_id;
  IF NOT FOUND OR NOT public.voyage_permis(t.id) THEN
    RAISE EXCEPTION 'Voyage introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('sigtb.fiche_fer.' || t.id::text));
  SELECT f.id, f.numero INTO v_id, v_numero FROM public.fiches_terrain f
   WHERE f.type = 'ecart_rotation' AND f.trip_id = t.id AND f.etat NOT IN ('annulee', 'validee', 'archivee')
   LIMIT 1;
  IF v_id IS NULL THEN
    -- Site de la fiche : celui du lecteur parmi le depart et l'arrivee du voyage.
    v_site := CASE WHEN t.departure_site_id IS NOT NULL AND public.site_permis(t.departure_site_id) THEN t.departure_site_id
                   WHEN t.arrival_site_id IS NOT NULL AND public.site_permis(t.arrival_site_id) THEN t.arrival_site_id END;
    IF v_site IS NULL THEN
      RAISE EXCEPTION 'Voyage % sans site de depart ni d''arrivee dans votre perimetre', t.reference USING ERRCODE = '42501';
    END IF;
    -- Rotation concernee lue dans SIGTB (valeurs connues seulement).
    v_entete := jsonb_strip_nulls(jsonb_build_object(
      'voyage', t.reference,
      'camion', (SELECT v.registration FROM public.vehicles v WHERE v.id = t.vehicle_id),
      'chauffeur', (SELECT d.name FROM public.drivers d WHERE d.id = t.driver_id),
      'origine', (SELECT s.name FROM public.sites s WHERE s.id = t.departure_site_id),
      'destination', (SELECT s.name FROM public.sites s WHERE s.id = t.arrival_site_id)));
    v_numero := public.fiche_numero_suivant('ecart_rotation', current_date);
    -- Origine « preparation » : l'unicite engin x jour ne s'applique pas ;
    -- l'unicite est celle du voyage (fiches_terrain_fer_active).
    -- Journal de creation : declencheur fiches_terrain_creation_journal.
    INSERT INTO public.fiches_terrain (numero, type, date_fiche, site_id, shift_id, vehicle_id, driver_id, trip_id, agent,
      note, origine, etat, entete)
    VALUES (v_numero, 'ecart_rotation', current_date, v_site, t.shift_id, t.vehicle_id, t.driver_id, t.id,
      nullif(btrim(coalesce(p_agent, '')), ''), 'Ecart de rotation du voyage ' || t.reference, 'preparation', 'preparee', v_entete)
    RETURNING id INTO v_id;
    v_creee := true;
  END IF;
  v_copie := public.tracer_impression_fiche(v_id, p_agent, NULL, 'voyage', t.id, p_motif);
  RETURN jsonb_build_object('fiche_id', v_id, 'numero', v_numero, 'exemplaire', v_copie, 'creee', v_creee);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.imprimer_fiche_ecart_rotation(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.imprimer_fiche_ecart_rotation(uuid, text, text) TO authenticated;

-- =====================================================================
-- 4. Fonction de ligne et controle (appeles par le cycle seulement)
-- =====================================================================
-- Voyage de la fiche : celui de l'impression, sinon la reference lue sur la
-- feuille (rotation concernee). NULL si inconnu.
CREATE OR REPLACE FUNCTION public.fiche_ecart_rotation_voyage(p_fiche public.fiches_terrain)
RETURNS uuid LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT coalesce(p_fiche.trip_id,
    (SELECT t.id FROM public.trips t
      WHERE upper(btrim(t.reference)) = upper(public.fiche_entete_texte(p_fiche, 'voyage'))));
$$;

-- FER : un ecart de rotation trace par ligne (enregistrer_ecart_rotation).
CREATE OR REPLACE FUNCTION public.fiche_ligne_ecart_rotation(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v_trip uuid := public.fiche_ecart_rotation_voyage(p_fiche);
BEGIN
  IF v_trip IS NULL THEN
    RAISE EXCEPTION 'Voyage « % » introuvable dans SIGTB : renvoyer la fiche a corriger',
      coalesce(public.fiche_entete_texte(p_fiche, 'voyage'), 'non note') USING ERRCODE = '22023';
  END IF;
  RETURN public.enregistrer_ecart_rotation(v_trip, public.fiche_val_texte(l, 'type_ecart'), public.fiche_val_texte(l, 'attendu'),
    public.fiche_val_texte(l, 'constate'), public.fiche_val_instant(p_fiche.date_fiche, l, 'heure'),
    public.fiche_val_texte(l, 'observation'), public.fiche_val_texte(l, 'piece'), p_fiche.id, public.fiche_rang_ligne(p_fiche.id, l));
END;
$$;

-- FER : voyage, rotation notee, lignes ; confrontation a ce que SIGTB
-- connait du voyage (pour eclairer le valideur, jamais corrige).
CREATE OR REPLACE FUNCTION public.fiche_ecarts_ecart_rotation(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; t public.trips; x public.fiches_lignes_generiques; v_trip uuid; v_objet text; v_type text;
  v_note text; v_immat text; v_texte text; v_vus text[] := '{}';
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  v_trip := public.fiche_ecart_rotation_voyage(f);
  v_note := public.fiche_entete_texte(f, 'voyage');
  IF v_trip IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('voyage_inconnu', 'alerte', 'Voyage introuvable dans SIGTB : la validation sera refusee',
      f.numero, NULL, v_note);
  ELSE
    SELECT * INTO t FROM public.trips WHERE id = v_trip;
    IF v_note IS NOT NULL AND upper(v_note) <> upper(btrim(t.reference)) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('voyage_different', 'alerte', 'Reference notee differente du voyage de la fiche imprimee',
        f.numero, t.reference, v_note);
    END IF;
    IF t.planned_date IS DISTINCT FROM f.date_fiche THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('voyage_autre_date', 'info', 'Voyage prevu un autre jour que la fiche',
        t.reference, t.planned_date::text, f.date_fiche::text);
    END IF;
    SELECT v.registration INTO v_immat FROM public.vehicles v WHERE v.id = t.vehicle_id;
    v_texte := public.fiche_entete_texte(f, 'camion');
    IF v_texte IS NOT NULL AND public.normaliser_immatriculation(v_texte) IS DISTINCT FROM public.normaliser_immatriculation(v_immat) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('camion_note_different', 'info', 'Camion note sur la feuille different du camion affecte au voyage',
        t.reference, v_immat, v_texte);
    END IF;
  END IF;
  FOR x IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    v_objet := 'ecart ' || x.rang;
    v_type := lower(coalesce(public.fiche_val_texte(x.donnees, 'type_ecart'), ''));
    IF public.fiche_val_texte(x.donnees, 'heure') IS NOT NULL AND NOT public.fiche_heure_lisible(x.donnees, 'heure') THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('heure_illisible', 'alerte', 'Heure du constat illisible : la validation sera refusee',
        v_objet, NULL, x.donnees ->> 'heure');
    END IF;
    CONTINUE WHEN v_type = '';
    IF v_type NOT IN ('rotation_non_effectuee', 'camion_different', 'chauffeur_different', 'destination_differente',
                      'ticket_manquant', 'ticket_double', 'kilometrage_incoherent', 'retard_important', 'chargement_refuse', 'autre') THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('type_ecart_inconnu', 'alerte', 'Type d''ecart hors liste : la validation sera refusee',
        v_objet, NULL, x.donnees ->> 'type_ecart');
      CONTINUE;
    END IF;
    IF v_type = 'autre' AND public.fiche_val_texte(x.donnees, 'observation') IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('observation_requise', 'alerte', 'Ecart « autre » sans observation : la validation sera refusee',
        v_objet, NULL, NULL);
    END IF;
    IF v_type = ANY (v_vus) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ecart_en_double', 'alerte', 'Meme type d''ecart deja porte sur cette fiche', v_objet, NULL, v_type);
    END IF;
    v_vus := v_vus || v_type;
    CONTINUE WHEN v_trip IS NULL;
    IF EXISTS (SELECT 1 FROM public.ecarts_rotation e WHERE e.trip_id = t.id AND e.type_ecart = v_type
                 AND e.fiche_id IS DISTINCT FROM f.id AND coalesce(e.decision, '') <> 'non_fonde') THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ecart_deja_consigne', 'info', 'Ecart du meme type deja consigne pour ce voyage',
        t.reference, (SELECT string_agg(e.numero, ', ' ORDER BY e.numero) FROM public.ecarts_rotation e
                       WHERE e.trip_id = t.id AND e.type_ecart = v_type AND e.fiche_id IS DISTINCT FROM f.id), v_type);
    END IF;
    v_texte := public.fiche_val_texte(x.donnees, 'constate');
    -- Confrontation au voyage connu de SIGTB (le valideur decide).
    IF v_type = 'rotation_non_effectuee' AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED') THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('voyage_livre_sigtb', 'alerte', 'Rotation declaree non effectuee, voyage livre dans SIGTB',
        v_objet, t.etat, v_texte);
    ELSIF v_type = 'ticket_manquant' AND EXISTS (SELECT 1 FROM public.v_tickets_pesee_cbg_effectifs k WHERE k.trip_id = t.id) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_connu_sigtb', 'info', 'Ticket CBG declare manquant, deja connu de SIGTB pour ce voyage',
        v_objet, (SELECT string_agg(k.ticket, ', ') FROM public.v_tickets_pesee_cbg_effectifs k WHERE k.trip_id = t.id), v_texte);
    ELSIF v_type = 'ticket_double' AND v_texte IS NOT NULL THEN
      SELECT string_agg(DISTINCT tr.reference, ', ') INTO v_note FROM public.trips tr
       WHERE tr.id <> t.id AND EXISTS (SELECT 1 FROM public.v_tickets_pesee_cbg_effectifs k
                                        WHERE k.trip_id = tr.id AND upper(btrim(k.ticket)) = upper(v_texte));
      INSERT INTO pg_temp.ecarts_fiche VALUES
        (CASE WHEN v_note IS NULL THEN 'ticket_non_retrouve' ELSE 'ticket_autre_voyage' END, 'info',
         CASE WHEN v_note IS NULL THEN 'Ticket note introuvable sur un autre voyage de SIGTB' ELSE 'Ticket note porte aussi par un autre voyage' END,
         v_objet, v_note, v_texte);
    ELSIF v_type = 'camion_different' AND v_texte IS NOT NULL THEN
      IF public.normaliser_immatriculation(v_texte) = public.normaliser_immatriculation(v_immat) THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('camion_identique', 'alerte', 'Camion constate identique au camion du voyage', v_objet, v_immat, v_texte);
      ELSIF NOT EXISTS (SELECT 1 FROM public.vehicles v
                         WHERE public.normaliser_immatriculation(v.registration) = public.normaliser_immatriculation(v_texte)) THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('camion_constate_inconnu', 'info', 'Camion constate inconnu de SIGTB', v_objet, v_immat, v_texte);
      END IF;
    ELSIF v_type = 'chauffeur_different' AND v_texte IS NOT NULL
          AND EXISTS (SELECT 1 FROM public.drivers d WHERE d.id = t.driver_id AND lower(btrim(d.name)) = lower(v_texte)) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('chauffeur_identique', 'alerte', 'Chauffeur constate identique au chauffeur du voyage',
        v_objet, NULL, v_texte);
    ELSIF v_type = 'destination_differente' AND v_texte IS NOT NULL
          AND EXISTS (SELECT 1 FROM public.sites s WHERE s.id = t.arrival_site_id AND lower(btrim(s.name)) = lower(v_texte)) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('destination_identique', 'alerte', 'Destination constatee identique a celle du voyage',
        v_objet, NULL, v_texte);
    END IF;
  END LOOP;
END;
$$;

DO $$
DECLARE fn text;
BEGIN
  FOREACH fn IN ARRAY ARRAY['fiche_ecart_rotation_voyage(public.fiches_terrain)',
    'fiche_ligne_ecart_rotation(public.fiches_terrain, jsonb)', 'fiche_ecarts_ecart_rotation(uuid)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%s FROM PUBLIC, anon, authenticated', fn);
  END LOOP;
END $$;

-- =====================================================================
-- 5. Registre du moteur generique et catalogue
-- =====================================================================
INSERT INTO public.fiches_types_generiques (type, fonction_ligne, fonction_ecarts, objet_type, libelle_ligne, actif, note) VALUES
  ('ecart_rotation', 'public.fiche_ligne_ecart_rotation', 'public.fiche_ecarts_ecart_rotation', 'ecart_rotation', 'ecart', true,
   'FER, enregistrer_ecart_rotation (D-179)')
ON CONFLICT (type) DO UPDATE
  SET fonction_ligne = EXCLUDED.fonction_ligne, fonction_ecarts = EXCLUDED.fonction_ecarts, objet_type = EXCLUDED.objet_type,
      libelle_ligne = EXCLUDED.libelle_ligne, actif = EXCLUDED.actif, note = EXCLUDED.note;

UPDATE public.fiches_catalogue SET etat_integration = 'operationnel'
 WHERE code = 'FER' AND active AND etat_integration <> 'operationnel';
