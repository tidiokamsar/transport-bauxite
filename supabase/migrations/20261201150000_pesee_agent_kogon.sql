/*
  # Releve de pesee de l'agent KOGON (D-145) : FCBG sur le socle des fiches

  Correction metier du proprietaire (2026-11-22) : CBG fait la pesee
  officielle au depot ; un agent KOGON poste au depot RELEVE sur sa propre
  fiche les informations de chaque pesee CBG (il ne pese pas). SIGTB
  conserve deux sources distinctes, jamais fusionnees : source 1 = releve
  officiel CBG (`releves_cbg_lignes`, D-081) ; source 2 = fiche de l'agent
  KOGON (`releves_terrain_kogon`, D-081). Une fiche KOGON ne devient jamais
  un ticket officiel ; un ticket officiel n'est jamais ecrase.

  Sur le socle D-138 (20261130100000), apres FC (D-140) et FRET (D-143),
  sans redefinir le catalogue (lot 20261201140000) : le type de fiche reste
  `collecte_tickets`, code FCBG (fiche_numero_suivant, fiche_module = trips,
  inchanges ici).
  1. Gabarit FCBG (version suivante de `documents_modeles`, circuit repris
     de la version 2) : en-tete agent, site et depot, date, poste ; une ligne
     par pesee (heure, immatriculation, chauffeur, ticket CBG, brut, tare,
     net observes, observation, anomalie declaree) ; signature de l'agent et
     visa du chef de poste.
  2. Impression `imprimer_fiche_pesee_agent` : une feuille par agent, site
     et poste (index unique), reimpression = copie, meme numero.
  3. Brouillon serveur `enregistrer_brouillon_pesee_agent` (socle :
     `enregistrer_brouillon_fiche`) ; saisie en un appel
     `saisir_fiche_pesee_agent` (lignes rangees sur la fiche,
     `fiches_pesee_lignes`) ; rien ne compte avant validation.
  4. Controle `fiche_pesee_agent_ecarts_socle` : net different de brut moins
     tare, ticket absent, en double ou deja releve, camion inconnu, rotation
     introuvable ou ambigue, signature ou visa absent. Ecarts listes, jamais
     corriges.
  5. Validation (`valider_fiche`, role operations_manager ou director, ni le
     saisisseur ni le chef de poste viseur reconnu : separation_violee) :
     chaque ligne devient un releve de la source 2 par
     `saisir_releve_terrain_kogon` (identifiant = ligne : jamais deux releves
     pour une meme ligne), rattache a la rotation retrouvee (numero de ticket
     d'une FR validee, sinon immatriculation + date + site, candidat unique).
  6. Rapprochement a trois (`rapprocher_pesees`, etendu) : ticket CBG,
     releve de l'agent, rotation ; le numero de ticket d'une FR validee sert a
     retrouver la rotation, il n'est plus une source 2 (D-138 revu). Un
     releve dont une ligne est engagee dans une reconciliation cloturee n'est
     plus rapproche (mois cloture protege).
  7. Correction tracee d'un releve de l'agent : `corriger_releve_agent_pesee`
     (nouvelle ligne qui remplace l'ancienne, motif, piece) et journal
     immuable `corrections_pesee` (ancienne valeur, nouvelle, auteur, date,
     motif, piece).
  8. Integration : `actualiser_reconciliation` lit le releve de l'agent comme
     tonnage KOGON ; la valeur CBG fait foi (D-096), inchangee.

  Additive et idempotente. Fonctions reprises de leur derniere definition :
  controler_fiche, valider_fiche, fiche_feuille (20261201130000),
  fiche_appliquer_rotation, rapprocher_pesees, actualiser_reconciliation
  (20261130100000). Hors perimetre (plus tard) : OCR des tickets, mobile
  hors connexion, coordonnees GPS.
*/

-- =====================================================================
-- 1. En-tete de la feuille, lignes de pesee, journal des corrections
-- =====================================================================
ALTER TABLE public.fiches_terrain ADD COLUMN IF NOT EXISTS pesee_gabarit_version integer;
ALTER TABLE public.fiches_terrain ADD COLUMN IF NOT EXISTS pesee_agent_signe boolean;
ALTER TABLE public.fiches_terrain ADD COLUMN IF NOT EXISTS pesee_chef_poste text;
ALTER TABLE public.fiches_terrain ADD COLUMN IF NOT EXISTS pesee_visa_chef boolean;
ALTER TABLE public.fiches_terrain ADD COLUMN IF NOT EXISTS pesee_visa_par uuid REFERENCES auth.users(id);

-- Une feuille par agent, par site (depot) et par poste.
CREATE UNIQUE INDEX IF NOT EXISTS fiches_terrain_fcbg_agent
  ON public.fiches_terrain (site_id, date_fiche, coalesce(shift_id, '00000000-0000-0000-0000-000000000000'::uuid), lower(btrim(agent)))
  WHERE type = 'collecte_tickets' AND pesee_gabarit_version IS NOT NULL AND etat <> 'annulee';

CREATE TABLE IF NOT EXISTS public.fiches_pesee_lignes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  fiche_id uuid NOT NULL REFERENCES public.fiches_terrain(id),
  rang integer NOT NULL CHECK (rang > 0),
  pese_le timestamptz NOT NULL,
  immatriculation text,
  vehicle_id uuid REFERENCES public.vehicles(id),
  chauffeur text,
  ticket text,
  brut numeric CHECK (brut IS NULL OR brut > 0),
  tare numeric CHECK (tare IS NULL OR tare >= 0),
  net numeric CHECK (net IS NULL OR net > 0),
  observation text,
  anomalie text,
  gabarit_version integer,
  saisi_par uuid REFERENCES auth.users(id),
  saisi_le timestamptz NOT NULL DEFAULT now(),
  modifie_par uuid REFERENCES auth.users(id),
  modifie_le timestamptz,
  -- Ecrits a la validation seulement.
  releve_kogon_id uuid UNIQUE REFERENCES public.releves_terrain_kogon(id),
  trip_id uuid REFERENCES public.trips(id),
  rotation_par text CHECK (rotation_par IS NULL OR rotation_par IN ('ticket_fr', 'immatriculation_date_site')),
  applique_le timestamptz,
  UNIQUE (fiche_id, rang),
  CONSTRAINT fiches_pesee_lignes_contenu CHECK (nullif(btrim(coalesce(ticket, '')), '') IS NOT NULL OR net IS NOT NULL OR brut IS NOT NULL),
  CONSTRAINT fiches_pesee_lignes_poids CHECK (brut IS NULL OR tare IS NULL OR tare < brut)
);
COMMENT ON TABLE public.fiches_pesee_lignes IS
  'Lignes de la fiche FCBG (D-145) : ce que l''agent KOGON a releve de chaque pesee CBG. Rien ne compte avant validation ; '
  'la validation ecrit un releve de la source 2 (releves_terrain_kogon) par ligne. Jamais un ticket officiel.';
CREATE INDEX IF NOT EXISTS idx_fiches_pesee_lignes_ticket ON public.fiches_pesee_lignes (upper(btrim(ticket)));
CREATE INDEX IF NOT EXISTS idx_fiches_pesee_lignes_vehicule ON public.fiches_pesee_lignes (vehicle_id, pese_le);

ALTER TABLE public.fiches_pesee_lignes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.fiches_pesee_lignes FROM anon, authenticated;
GRANT SELECT ON public.fiches_pesee_lignes TO authenticated;
GRANT ALL ON public.fiches_pesee_lignes TO service_role;
DROP POLICY IF EXISTS lecture_module ON public.fiches_pesee_lignes;
CREATE POLICY lecture_module ON public.fiches_pesee_lignes FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.fiches_terrain f WHERE f.id = fiche_id));

-- Lignes figees des que la fiche est validee, archivee ou annulee ; aucune
-- suppression apres validation. Contexte interne sans JWT (purge) : passe.
CREATE OR REPLACE FUNCTION public.garde_fiches_pesee_lignes()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    IF TG_OP = 'DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
  END IF;
  IF EXISTS (SELECT 1 FROM public.fiches_terrain f WHERE f.id = OLD.fiche_id AND f.etat IN ('validee', 'archivee', 'annulee')) THEN
    RAISE EXCEPTION 'Fiche de pesee protegee : aucune modification, corriger le releve par une operation tracee' USING ERRCODE = '42501';
  END IF;
  IF TG_OP = 'DELETE' THEN
    IF OLD.releve_kogon_id IS NOT NULL THEN
      RAISE EXCEPTION 'Ligne de pesee deja appliquee : aucune suppression' USING ERRCODE = '42501';
    END IF;
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.garde_fiches_pesee_lignes() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS garde_fiches_pesee_lignes ON public.fiches_pesee_lignes;
CREATE TRIGGER garde_fiches_pesee_lignes BEFORE UPDATE OR DELETE ON public.fiches_pesee_lignes
  FOR EACH ROW EXECUTE FUNCTION public.garde_fiches_pesee_lignes();

-- Journal immuable des corrections d'un releve de l'agent (D-145, point 5).
CREATE TABLE IF NOT EXISTS public.corrections_pesee (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  objet_type text NOT NULL CHECK (objet_type IN ('releve_agent')),
  objet_id uuid NOT NULL,
  nouvel_objet_id uuid,
  site_id uuid REFERENCES public.sites(id),
  ancienne_valeur jsonb NOT NULL,
  nouvelle_valeur jsonb NOT NULL,
  motif text NOT NULL CHECK (nullif(btrim(motif), '') IS NOT NULL),
  piece_id uuid REFERENCES public.pieces_jointes(id),
  auteur uuid REFERENCES auth.users(id),
  le timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_corrections_pesee_objet ON public.corrections_pesee (objet_type, objet_id);
ALTER TABLE public.corrections_pesee ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.corrections_pesee FROM anon, authenticated;
GRANT SELECT ON public.corrections_pesee TO authenticated;
GRANT ALL ON public.corrections_pesee TO service_role;
DROP POLICY IF EXISTS lecture_perimetre ON public.corrections_pesee;
CREATE POLICY lecture_perimetre ON public.corrections_pesee FOR SELECT TO authenticated
  USING (public.has_module_view('trips') AND public.site_permis(site_id));
DROP TRIGGER IF EXISTS corrections_pesee_immuables ON public.corrections_pesee;
CREATE TRIGGER corrections_pesee_immuables BEFORE UPDATE OR DELETE ON public.corrections_pesee
  FOR EACH ROW EXECUTE FUNCTION public.refuser_mutation_pesee();

-- Releve de la source 2 ecrit par la validation d'une FCBG (identifiant = ligne).
CREATE OR REPLACE FUNCTION public.releve_kogon_de_pesee_agent(p_client_id uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.fiches_pesee_lignes l WHERE l.id = p_client_id);
$$;
REVOKE EXECUTE ON FUNCTION public.releve_kogon_de_pesee_agent(uuid) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 2. Gabarit FCBG (version suivante ; circuit repris de la version 2)
-- =====================================================================
-- La version est la suivante de celles connues (le lot catalogue peut en
-- avoir ajoute une) ; le marqueur de la grille « pesees » rend l'insertion
-- idempotente.
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
SELECT m.code, (SELECT max(x.version) + 1 FROM public.documents_modeles x WHERE x.code = 'FCBG'),
  'Relevé de pesée de l''agent KOGON', m.famille, m.module, 'paysage',
  'Relever au depot, pesee par pesee, ce que CBG a pese et imprime sur son ticket. L''agent KOGON ne pese pas : sa fiche est la source 2, rapprochee du releve officiel CBG (source 1) et de la rotation.',
  '[{"type":"entete","champs":["fiche","date","site","poste","agent"]},
    {"type":"grille","cle":"pesees","titre":"Pesées CBG relevées","lignes_libres":16,"colonnes":[
      {"cle":"rang","libelle":"N°","type":"rang"},
      {"cle":"heure","libelle":"Heure de pesée","type":"heure"},
      {"cle":"immatriculation","libelle":"Immatriculation","type":"engin"},
      {"cle":"chauffeur","libelle":"Chauffeur (si connu)","type":"texte"},
      {"cle":"ticket","libelle":"N° ticket CBG","type":"ticket"},
      {"cle":"brut","libelle":"Brut (t)","type":"poids"},
      {"cle":"tare","libelle":"Tare (t)","type":"poids"},
      {"cle":"net","libelle":"Net (t)","type":"poids"},
      {"cle":"observation","libelle":"Observation","type":"texte"},
      {"cle":"anomalie","libelle":"Anomalie déclarée","type":"texte"}]},
    {"type":"releves","titre":"Signatures relevées sur la feuille","champs":[
      {"cle":"pesee_agent_signe","libelle":"Signature de l''agent KOGON","type":"signature"},
      {"cle":"pesee_chef_poste","libelle":"Chef de poste (nom)","type":"texte"},
      {"cle":"pesee_visa_chef","libelle":"Visa du chef de poste","type":"signature"}]},
    {"type":"totaux","champs":[
      {"cle":"nombre_pesees","libelle":"Pesées relevées"},
      {"cle":"total_net","libelle":"Total net relevé (t)"}]},
    {"type":"observations","libelle":"Observations"},
    {"type":"consignes","texte":"Une ligne par pesée CBG, recopiée du ticket imprimé par CBG : heure, camion, numéro du ticket, brut, tare et net en tonnes. L''agent KOGON ne pèse pas et ne corrige pas le ticket CBG : il le relève. Écrire toute anomalie constatée (ticket illisible, camion différent, pesée contestée). Photographier la feuille et les tickets CBG. Ne rien effacer : barrer et parapher."},
    {"type":"signatures","cases":[{"role":"agent_kogon","libelle":"Agent KOGON"},{"role":"chef_poste","libelle":"Visa du chef de poste"}]}]'::jsonb,
  m.cachet_physique_requis, m.type_fiche, m.objet_type, m.jeu_donnees, m.periodique, m.etats_source
  FROM public.documents_modeles m
 WHERE m.code = 'FCBG' AND m.version = 2
   AND NOT EXISTS (SELECT 1 FROM public.documents_modeles x WHERE x.code = 'FCBG' AND x.sections @> '[{"cle":"pesees"}]'::jsonb)
ON CONFLICT (code, version) DO NOTHING;

INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
  type_etape, cachet_requis, cachet, obligatoire)
SELECT c.modele_code, n.version, c.ordre, c.groupe, c.role_requis, c.libelle, c.type_etape, c.cachet_requis, c.cachet, c.obligatoire
  FROM public.documents_circuits c
  CROSS JOIN LATERAL (SELECT x.version FROM public.documents_modeles x
                       WHERE x.code = 'FCBG' AND x.sections @> '[{"cle":"pesees"}]'::jsonb ORDER BY x.version DESC LIMIT 1) n
 WHERE c.modele_code = 'FCBG' AND c.modele_version = 2 AND c.actif
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

-- =====================================================================
-- 3. Impression : une feuille par agent, site et poste
-- =====================================================================
CREATE OR REPLACE FUNCTION public.imprimer_fiche_pesee_agent(
  p_date date, p_site_id uuid, p_shift_id uuid DEFAULT NULL, p_agent text DEFAULT NULL,
  p_agent_profile_id uuid DEFAULT NULL, p_motif text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_agent text := nullif(btrim(coalesce(p_agent, '')), ''); v_id uuid; v_numero text; v_creee boolean := false;
  v_copie integer; v_poste uuid; g jsonb := public.fiche_gabarit('collecte_tickets');
BEGIN
  IF NOT public.has_module_write('trips') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  IF p_date IS NULL OR p_site_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.sites s WHERE s.id = p_site_id) THEN
    RAISE EXCEPTION 'Date et site (depot) requis' USING ERRCODE = '22023';
  END IF;
  IF NOT public.site_permis(p_site_id) THEN
    RAISE EXCEPTION 'Hors perimetre : site non autorise' USING ERRCODE = '42501';
  END IF;
  IF p_shift_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.work_shifts w WHERE w.id = p_shift_id) THEN
    RAISE EXCEPTION 'Poste (shift) introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF v_agent IS NULL AND p_agent_profile_id IS NOT NULL THEN
    SELECT nullif(btrim(coalesce(full_name, '')), '') INTO v_agent FROM public.profiles WHERE id = p_agent_profile_id;
  END IF;
  IF v_agent IS NULL THEN
    RAISE EXCEPTION 'Agent KOGON requis : une feuille par agent, par site et par poste' USING ERRCODE = '22023';
  END IF;
  IF g IS NULL OR NOT (g -> 'sections') @> '[{"cle":"pesees"}]'::jsonb THEN
    RAISE EXCEPTION 'Gabarit FCBG du releve de pesee absent' USING ERRCODE = '22023';
  END IF;
  SELECT p.id INTO v_poste FROM public.postes p WHERE p.date_poste = p_date AND p.site_id = p_site_id AND p.shift_id = p_shift_id;
  PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.fcbg.' || p_site_id::text || p_date::text || coalesce(p_shift_id::text, '') || lower(v_agent), 0));
  SELECT f.id, f.numero INTO v_id, v_numero FROM public.fiches_terrain f
   WHERE f.type = 'collecte_tickets' AND f.pesee_gabarit_version IS NOT NULL AND f.etat <> 'annulee'
     AND f.site_id = p_site_id AND f.date_fiche = p_date AND f.shift_id IS NOT DISTINCT FROM p_shift_id
     AND lower(btrim(f.agent)) = lower(v_agent)
   LIMIT 1;
  IF v_id IS NULL THEN
    v_numero := public.fiche_numero_suivant('collecte_tickets', p_date);
    -- Origine « preparation » : aucune unicite engin x jour (pas d'engin).
    INSERT INTO public.fiches_terrain (numero, type, date_fiche, site_id, shift_id, poste_id, agent, agent_profile_id, note,
      origine, etat, pesee_gabarit_version)
    VALUES (v_numero, 'collecte_tickets', p_date, p_site_id, p_shift_id, v_poste, v_agent, p_agent_profile_id,
      'Releve des pesees CBG par l''agent KOGON', 'preparation', 'preparee', (g ->> 'version')::integer)
    RETURNING id INTO v_id;  -- journal de creation : declencheur fiches_terrain_creation_journal
    v_creee := true;
  END IF;
  v_copie := public.tracer_impression_fiche(v_id, v_agent, p_agent_profile_id,
    CASE WHEN v_poste IS NOT NULL THEN 'poste' END, v_poste, p_motif);
  RETURN jsonb_build_object('fiche_id', v_id, 'numero', v_numero, 'exemplaire', v_copie, 'creee', v_creee);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.imprimer_fiche_pesee_agent(date, uuid, uuid, text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.imprimer_fiche_pesee_agent(date, uuid, uuid, text, uuid, text) TO authenticated;

-- =====================================================================
-- 4. Brouillon serveur reprenable (socle : enregistrer_brouillon_fiche)
-- =====================================================================
CREATE OR REPLACE FUNCTION public.enregistrer_brouillon_pesee_agent(p_fiche_id uuid, p_brouillon jsonb, p_version integer)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE f public.fiches_terrain := public.fiche_verrou(p_fiche_id, 'collecte_tickets', p_version); v_version integer;
BEGIN
  IF jsonb_typeof(p_brouillon) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'Brouillon attendu sous forme d''objet' USING ERRCODE = '22023';
  END IF;
  IF f.etat IN ('a_preparer', 'a_imprimer') THEN
    RAISE EXCEPTION 'Fiche % non imprimee : imprimer la feuille avant de la saisir', f.numero USING ERRCODE = '22023';
  END IF;
  -- Le brouillon vaut retour de la feuille.
  IF f.etat IN ('preparee', 'imprimee', 'a_remettre', 'remise_agent', 'en_utilisation') THEN
    PERFORM public.suivre_fiche(p_fiche_id, 'retournee', NULL, now());
  END IF;
  SELECT version INTO v_version FROM public.fiches_terrain WHERE id = p_fiche_id;
  RETURN public.enregistrer_brouillon_fiche(p_fiche_id, p_brouillon, v_version);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.enregistrer_brouillon_pesee_agent(uuid, jsonb, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.enregistrer_brouillon_pesee_agent(uuid, jsonb, integer) TO authenticated;

-- =====================================================================
-- 5. Saisie en un appel ; rien ne compte avant validation
-- =====================================================================
-- p_entete : {pesee_agent_signe (booleen), pesee_chef_poste, pesee_visa_chef
-- (booleen)}. p_lignes : une ligne par pesee {rang, heure (instant),
-- immatriculation, chauffeur, ticket, brut, tare, net (tonnes),
-- observation, anomalie}. Les lignes sont rangees sur la fiche
-- (fiches_pesee_lignes), sans releve de la source 2 ; la fiche passe au
-- controle. Une ligne deja saisie ne change qu'avec un motif (journal).
CREATE OR REPLACE FUNCTION public.saisir_fiche_pesee_agent(
  p_fiche_id uuid, p_entete jsonb, p_lignes jsonb, p_observations text DEFAULT NULL, p_motif text DEFAULT NULL,
  p_version integer DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain := public.fiche_verrou(p_fiche_id, 'collecte_tickets', p_version);
  g jsonb := public.fiche_gabarit('collecte_tickets');
  num CONSTANT text := '^\s*\d+([.,]\d+)?\s*$';
  x jsonb; l public.fiches_pesee_lignes; v_rang integer; v_rangs integer[] := '{}'; v_q timestamptz; v_txt text;
  v_brut numeric; v_tare numeric; v_net numeric; v_immat text; v_vehicule uuid; v_ticket text; v_k text;
  v_chef text; v_visa_par uuid; v_motif text := nullif(btrim(coalesce(p_motif, '')), ''); v_ecarts integer;
  v_corrigees integer := 0; v_retirees integer := 0; e jsonb := coalesce(p_entete, '{}'::jsonb);
BEGIN
  IF f.etat IN ('saisie_terminee', 'a_controler') THEN
    RAISE EXCEPTION 'Fiche % deja saisie, en attente de validation : le valideur la renvoie a corriger si besoin', f.numero
      USING ERRCODE = '22023';
  END IF;
  IF f.etat IN ('validee', 'archivee', 'annulee') THEN
    RAISE EXCEPTION 'Fiche % (%) : protegee, aucune saisie', f.numero, public.fiche_etat_visible(f.etat) USING ERRCODE = '22023';
  END IF;
  IF f.etat IN ('a_preparer', 'a_imprimer') THEN
    RAISE EXCEPTION 'Fiche % non imprimee : imprimer la feuille avant de la saisir', f.numero USING ERRCODE = '22023';
  END IF;
  IF f.pesee_gabarit_version IS NULL THEN
    RAISE EXCEPTION 'Fiche % : ancienne fiche de collecte, hors releve de pesee de l''agent (D-145)', f.numero USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(e) <> 'object' THEN
    RAISE EXCEPTION 'En-tete attendu sous forme d''objet' USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(p_lignes) IS DISTINCT FROM 'array' OR jsonb_array_length(p_lignes) = 0 THEN
    RAISE EXCEPTION 'Au moins une pesee a saisir' USING ERRCODE = '22023';
  END IF;
  IF f.etat = 'a_corriger' AND v_motif IS NULL THEN
    RAISE EXCEPTION 'Fiche % renvoyee a corriger : motif de la correction obligatoire', f.numero USING ERRCODE = '22023';
  END IF;
  FOREACH v_k IN ARRAY ARRAY['pesee_agent_signe', 'pesee_visa_chef'] LOOP
    IF coalesce(nullif(e ->> v_k, ''), 'false') NOT IN ('true', 'false') THEN
      RAISE EXCEPTION 'En-tete : % vrai ou faux attendu', v_k USING ERRCODE = '22023';
    END IF;
  END LOOP;
  v_chef := nullif(btrim(coalesce(e ->> 'pesee_chef_poste', '')), '');
  IF v_chef IS NOT NULL THEN
    SELECT min(p.id::text)::uuid INTO v_visa_par FROM public.profiles p WHERE lower(btrim(p.full_name)) = lower(v_chef)
    HAVING count(*) = 1;
  END IF;
  -- Retour de la feuille : la saisie vaut retour.
  IF f.etat IN ('preparee', 'imprimee', 'a_remettre', 'remise_agent', 'en_utilisation') THEN
    PERFORM public.suivre_fiche(p_fiche_id, 'retournee', NULL, now());
  END IF;
  PERFORM public.fiche_marquer_saisie(p_fiche_id, 'saisie_fiche_pesee_agent',
    jsonb_build_object('lignes', jsonb_array_length(p_lignes), 'modele', g ->> 'code', 'modele_version', (g ->> 'version')::integer));
  UPDATE public.fiches_terrain SET pesee_agent_signe = coalesce((nullif(e ->> 'pesee_agent_signe', ''))::boolean, false),
         pesee_chef_poste = v_chef, pesee_visa_chef = coalesce((nullif(e ->> 'pesee_visa_chef', ''))::boolean, false),
         pesee_visa_par = v_visa_par, brouillon = NULL
   WHERE id = p_fiche_id;

  FOR x IN SELECT q.e FROM jsonb_array_elements(p_lignes) AS q(e) LOOP
    IF jsonb_typeof(x) <> 'object' THEN
      RAISE EXCEPTION 'Pesee attendue sous forme d''objet' USING ERRCODE = '22023';
    END IF;
    IF coalesce(x ->> 'rang', '') !~ '^\d+$' OR (x ->> 'rang')::integer <= 0 THEN
      RAISE EXCEPTION 'Numero de ligne entier positif requis' USING ERRCODE = '22023';
    END IF;
    v_rang := (x ->> 'rang')::integer;
    IF v_rang = ANY (v_rangs) THEN
      RAISE EXCEPTION 'Ligne % en double sur la saisie', v_rang USING ERRCODE = '22023';
    END IF;
    v_rangs := v_rangs || v_rang;
    BEGIN
      v_q := nullif(btrim(coalesce(x ->> 'heure', '')), '')::timestamptz;
    EXCEPTION WHEN others THEN
      RAISE EXCEPTION 'Ligne % : heure de pesee illisible', v_rang USING ERRCODE = '22023';
    END;
    IF v_q IS NULL THEN
      RAISE EXCEPTION 'Ligne % : heure de pesee requise', v_rang USING ERRCODE = '22023';
    END IF;
    IF v_q > now() + interval '5 minutes' THEN
      RAISE EXCEPTION 'Ligne % : heure de pesee dans le futur', v_rang USING ERRCODE = '22023';
    END IF;
    FOREACH v_k IN ARRAY ARRAY['brut', 'tare', 'net'] LOOP
      v_txt := nullif(btrim(coalesce(x ->> v_k, '')), '');
      IF v_txt IS NOT NULL AND v_txt !~ num THEN
        RAISE EXCEPTION 'Ligne % : % illisible (tonnes attendues)', v_rang, v_k USING ERRCODE = '22023';
      END IF;
    END LOOP;
    v_brut := replace(nullif(btrim(coalesce(x ->> 'brut', '')), ''), ',', '.')::numeric;
    v_tare := replace(nullif(btrim(coalesce(x ->> 'tare', '')), ''), ',', '.')::numeric;
    v_net := replace(nullif(btrim(coalesce(x ->> 'net', '')), ''), ',', '.')::numeric;
    IF v_brut = 0 OR v_net = 0 THEN
      RAISE EXCEPTION 'Ligne % : poids nul illisible (brut et net positifs)', v_rang USING ERRCODE = '22023';
    END IF;
    IF v_brut IS NOT NULL AND v_tare IS NOT NULL AND v_tare >= v_brut THEN
      RAISE EXCEPTION 'Ligne % : tare superieure ou egale au brut', v_rang USING ERRCODE = '22023';
    END IF;
    v_ticket := nullif(btrim(coalesce(x ->> 'ticket', '')), '');
    IF v_ticket IS NULL AND v_net IS NULL AND v_brut IS NULL THEN
      RAISE EXCEPTION 'Ligne % : numero de ticket ou poids requis', v_rang USING ERRCODE = '22023';
    END IF;
    v_immat := nullif(btrim(coalesce(x ->> 'immatriculation', '')), '');
    v_vehicule := NULL;
    IF v_immat IS NOT NULL THEN
      SELECT min(v.id::text)::uuid INTO v_vehicule FROM public.vehicles v
       WHERE public.normaliser_immatriculation(v.registration) = public.normaliser_immatriculation(v_immat)
      HAVING count(*) = 1;
    END IF;
    SELECT * INTO l FROM public.fiches_pesee_lignes y WHERE y.fiche_id = p_fiche_id AND y.rang = v_rang;
    IF l.id IS NOT NULL THEN
      IF (l.pese_le, l.immatriculation, l.chauffeur, l.ticket, l.brut, l.tare, l.net, l.observation, l.anomalie)
         IS DISTINCT FROM
         (v_q, v_immat, nullif(btrim(coalesce(x ->> 'chauffeur', '')), ''), v_ticket, v_brut, v_tare, v_net,
          nullif(btrim(coalesce(x ->> 'observation', '')), ''), nullif(btrim(coalesce(x ->> 'anomalie', '')), '')) THEN
        IF v_motif IS NULL THEN
          RAISE EXCEPTION 'Ligne % deja saisie : motif de correction obligatoire', v_rang USING ERRCODE = '22023';
        END IF;
        UPDATE public.fiches_pesee_lignes SET pese_le = v_q, immatriculation = v_immat, vehicle_id = v_vehicule,
          chauffeur = nullif(btrim(coalesce(x ->> 'chauffeur', '')), ''), ticket = v_ticket, brut = v_brut, tare = v_tare, net = v_net,
          observation = nullif(btrim(coalesce(x ->> 'observation', '')), ''), anomalie = nullif(btrim(coalesce(x ->> 'anomalie', '')), ''),
          gabarit_version = (g ->> 'version')::integer, modifie_par = auth.uid(), modifie_le = now()
         WHERE id = l.id;
        PERFORM public.fiche_journaliser(p_fiche_id, 'correction', NULL, v_motif,
          jsonb_build_object('rang', v_rang, 'avant', to_jsonb(l) - ARRAY['id', 'fiche_id']));
        v_corrigees := v_corrigees + 1;
      END IF;
    ELSE
      INSERT INTO public.fiches_pesee_lignes (fiche_id, rang, pese_le, immatriculation, vehicle_id, chauffeur, ticket,
        brut, tare, net, observation, anomalie, gabarit_version, saisi_par)
      VALUES (p_fiche_id, v_rang, v_q, v_immat, v_vehicule, nullif(btrim(coalesce(x ->> 'chauffeur', '')), ''), v_ticket,
        v_brut, v_tare, v_net, nullif(btrim(coalesce(x ->> 'observation', '')), ''), nullif(btrim(coalesce(x ->> 'anomalie', '')), ''),
        (g ->> 'version')::integer, auth.uid());
    END IF;
  END LOOP;
  -- Lignes retirees de la saisie : motif obligatoire, ancienne valeur au journal.
  FOR l IN SELECT * FROM public.fiches_pesee_lignes y WHERE y.fiche_id = p_fiche_id AND NOT (y.rang = ANY (v_rangs)) LOOP
    IF v_motif IS NULL THEN
      RAISE EXCEPTION 'Ligne % absente de la saisie : motif de correction obligatoire pour la retirer', l.rang USING ERRCODE = '22023';
    END IF;
    PERFORM public.fiche_journaliser(p_fiche_id, 'correction', NULL, v_motif,
      jsonb_build_object('rang', l.rang, 'retiree', true, 'avant', to_jsonb(l) - ARRAY['id', 'fiche_id']));
    DELETE FROM public.fiches_pesee_lignes WHERE id = l.id;
    v_retirees := v_retirees + 1;
  END LOOP;
  PERFORM public.terminer_saisie_fiche(p_fiche_id, p_observations);
  PERFORM public.soumettre_fiche_controle(p_fiche_id, NULL);
  v_ecarts := public.controler_fiche(p_fiche_id);
  RETURN jsonb_build_object('fiche_id', p_fiche_id, 'numero', f.numero, 'etat_visible', 'saisie', 'ecarts', v_ecarts,
    'lignes', cardinality(v_rangs), 'corrigees', v_corrigees, 'retirees', v_retirees);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.saisir_fiche_pesee_agent(uuid, jsonb, jsonb, text, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.saisir_fiche_pesee_agent(uuid, jsonb, jsonb, text, text, integer) TO authenticated;

-- =====================================================================
-- 6. Rotation d'une pesee : numero de ticket d'une FR validee, sinon
--    immatriculation + date + site (candidat unique). Jamais devinee.
-- =====================================================================
CREATE OR REPLACE FUNCTION public.pesee_rotation_candidates(
  p_ticket text, p_vehicle_id uuid, p_pese_le timestamptz, p_date_fiche date, p_site_id uuid,
  OUT trip_id uuid, OUT rotation_par text, OUT candidats uuid[]
)
LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE v_jour date := coalesce((p_pese_le AT TIME ZONE 'Africa/Conakry')::date, p_date_fiche);
BEGIN
  trip_id := NULL; rotation_par := NULL; candidats := '{}';
  IF nullif(btrim(coalesce(p_ticket, '')), '') IS NOT NULL THEN
    SELECT coalesce(array_agg(DISTINCT x.trip_id), '{}') INTO candidats FROM (
      SELECT fl.trip_id FROM public.fiches_rotations_lignes fl
        JOIN public.fiches_terrain fx ON fx.id = fl.fiche_id AND fx.etat IN ('validee', 'archivee')
       WHERE fl.trip_id IS NOT NULL AND upper(btrim(fl.ticket_cbg)) = upper(btrim(p_ticket))
      UNION
      SELECT k.trip_id FROM public.v_tickets_pesee_cbg_effectifs k
       WHERE k.trip_id IS NOT NULL AND upper(btrim(k.ticket)) = upper(btrim(p_ticket))) x;
    IF cardinality(candidats) = 1 THEN
      trip_id := candidats[1]; rotation_par := 'ticket_fr'; RETURN;
    ELSIF cardinality(candidats) > 1 THEN
      RETURN;
    END IF;
  END IF;
  IF p_vehicle_id IS NOT NULL THEN
    SELECT coalesce(array_agg(t.id ORDER BY t.reference), '{}') INTO candidats FROM public.trips t
     WHERE t.vehicle_id = p_vehicle_id AND t.etat <> 'CANCELLED'
       AND t.planned_date IN (v_jour, p_date_fiche)
       AND p_site_id IN (t.departure_site_id, t.arrival_site_id);
    IF cardinality(candidats) = 1 THEN
      trip_id := candidats[1]; rotation_par := 'immatriculation_date_site';
    END IF;
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.pesee_rotation_candidates(text, uuid, timestamptz, date, uuid) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 7. Controle d'une FCBG : ecarts listes, rien de corrige
-- =====================================================================
-- Ecrit dans pg_temp.ecarts_fiche (cree par controler_fiche).
CREATE OR REPLACE FUNCTION public.fiche_pesee_agent_ecarts_socle(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE f public.fiches_terrain; l public.fiches_pesee_lignes; r record; v_objet text; v_autre text;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  IF NOT EXISTS (SELECT 1 FROM public.fiches_pesee_lignes WHERE fiche_id = f.id) THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('aucune_pesee', 'alerte', 'Aucune pesee saisie', 'fiche ' || f.numero, NULL, NULL);
  END IF;
  FOR l IN SELECT * FROM public.fiches_pesee_lignes WHERE fiche_id = f.id ORDER BY rang LOOP
    v_objet := 'ligne ' || l.rang || coalesce(' · ticket ' || l.ticket, '');
    IF l.brut IS NOT NULL AND l.tare IS NOT NULL AND l.net IS NOT NULL AND l.net <> l.brut - l.tare THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('net_incoherent', 'alerte',
        'Net different de brut moins tare : renvoyer la feuille a corriger (la validation sera refusee)', v_objet,
        (l.brut - l.tare)::text, l.net::text);
    END IF;
    IF l.net IS NULL AND (l.brut IS NULL OR l.tare IS NULL) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('poids_incomplet', 'alerte', 'Poids releve incomplet (net, ou brut et tare)', v_objet,
        NULL, concat_ws(' / ', l.brut, l.tare, l.net));
    END IF;
    IF l.ticket IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_absent', 'alerte', 'Numero de ticket CBG non releve', v_objet, NULL, NULL);
    ELSE
      IF EXISTS (SELECT 1 FROM public.fiches_pesee_lignes y WHERE y.fiche_id = f.id AND y.id <> l.id
                    AND upper(btrim(y.ticket)) = upper(btrim(l.ticket))) THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_double_fiche', 'alerte', 'Meme ticket CBG sur deux lignes de la fiche', v_objet, NULL, l.ticket);
      END IF;
      -- Deja releve : un autre releve de l'agent en vigueur, ou une autre
      -- fiche de pesee non annulee qui porte ce ticket.
      SELECT coalesce((SELECT 'releve du ' || to_char(k.saisi_le, 'DD/MM/YYYY') FROM public.v_releves_terrain_kogon_effectifs k
                        WHERE upper(btrim(k.ticket)) = upper(btrim(l.ticket)) AND k.client_id <> l.id
                          AND NOT public.releve_kogon_de_fiche(k.client_id) LIMIT 1),
                      (SELECT 'fiche ' || fy.numero FROM public.fiches_pesee_lignes y JOIN public.fiches_terrain fy ON fy.id = y.fiche_id
                        WHERE y.fiche_id <> f.id AND fy.etat <> 'annulee' AND upper(btrim(y.ticket)) = upper(btrim(l.ticket)) LIMIT 1))
        INTO v_autre;
      IF v_autre IS NOT NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_deja_releve', 'alerte', 'Ticket CBG deja releve par ailleurs', v_objet, v_autre, l.ticket);
      END IF;
    END IF;
    IF l.vehicle_id IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('camion_inconnu', 'alerte', 'Camion inconnu de la flotte SIGTB', v_objet, NULL, l.immatriculation);
    END IF;
    SELECT * INTO r FROM public.pesee_rotation_candidates(l.ticket, l.vehicle_id, l.pese_le, f.date_fiche, f.site_id);
    IF r.trip_id IS NULL AND cardinality(r.candidats) > 1 THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('rotation_ambigue', 'alerte',
        'Plusieurs rotations candidates : aucun rattachement automatique', v_objet, NULL,
        (SELECT string_agg(t.reference, ', ' ORDER BY t.reference) FROM public.trips t WHERE t.id = ANY (r.candidats)));
    ELSIF r.trip_id IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('rotation_introuvable', 'alerte',
        'Rotation introuvable (ni ticket sur une FR validee, ni camion, date et site)', v_objet, NULL, l.immatriculation);
    ELSIF public.voyage_couvert_cloture(r.trip_id) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('rotation_cloturee', 'alerte',
        'Rotation d''une reconciliation cloturee : le releve ne lui sera pas rattache', v_objet, NULL,
        (SELECT t.reference FROM public.trips t WHERE t.id = r.trip_id));
    END IF;
    IF (l.pese_le AT TIME ZONE 'Africa/Conakry')::date <> f.date_fiche THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('pesee_autre_jour', 'info', 'Pesee datee d''un autre jour que la fiche', v_objet,
        f.date_fiche::text, l.pese_le::text);
    END IF;
    IF l.anomalie IS NOT NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('anomalie_declaree', 'info', 'Anomalie declaree par l''agent', v_objet, NULL, l.anomalie);
    END IF;
  END LOOP;
  IF NOT coalesce(f.pesee_agent_signe, false) THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('agent_non_signe', 'alerte', 'Feuille non signee par l''agent KOGON', 'fiche ' || f.numero, NULL, f.agent);
  END IF;
  IF NOT coalesce(f.pesee_visa_chef, false) THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('visa_absent', 'alerte', 'Feuille non visee par le chef de poste', 'fiche ' || f.numero, NULL, f.pesee_chef_poste);
  ELSIF f.pesee_chef_poste IS NOT NULL AND f.pesee_visa_par IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('viseur_non_reconnu', 'info',
      'Chef de poste viseur non reconnu parmi les comptes SIGTB : separation non verifiable sur le visa', 'fiche ' || f.numero, NULL, f.pesee_chef_poste);
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_pesee_agent_ecarts_socle(uuid) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 8. Application a la validation (appelee par valider_fiche seulement)
-- =====================================================================
-- Chaque ligne devient un releve de la source 2 (saisir_releve_terrain_kogon,
-- identifiant = ligne : idempotent). Rotation rattachee seulement si elle est
-- retrouvee sans ambiguite, hors reconciliation cloturee, et si le depot est
-- son depart ou son arrivee. Retourne le nombre de releves ecrits.
CREATE OR REPLACE FUNCTION public.fiche_appliquer_pesee_agent(p_fiche_id uuid)
RETURNS integer LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; l public.fiches_pesee_lignes; r record; t public.trips; v_role text; v_trip uuid; v_par text;
  v_res jsonb; v_existant uuid; n integer := 0;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  SELECT p.role::text INTO v_role FROM public.profiles p WHERE p.id = auth.uid();
  IF v_role IS NULL OR v_role NOT IN ('operations_manager', 'director') THEN
    RAISE EXCEPTION 'La fiche de pesee % se valide par le chef d''exploitation', f.numero USING ERRCODE = '42501';
  END IF;
  IF f.pesee_visa_par IS NOT NULL AND public.separation_violee(f.pesee_visa_par, 'trips', 'trips', NULL) THEN
    RAISE EXCEPTION 'separation_violee : la validation revient a une autre personne que le chef de poste qui a vise la fiche %',
      f.numero USING ERRCODE = '42501';
  END IF;
  FOR l IN SELECT * FROM public.fiches_pesee_lignes WHERE fiche_id = p_fiche_id ORDER BY rang FOR UPDATE LOOP
    IF l.releve_kogon_id IS NOT NULL THEN CONTINUE; END IF;
    SELECT k.id INTO v_existant FROM public.releves_terrain_kogon k WHERE k.client_id = l.id;
    IF v_existant IS NOT NULL THEN
      UPDATE public.fiches_pesee_lignes SET releve_kogon_id = v_existant WHERE id = l.id;
      CONTINUE;
    END IF;
    IF l.brut IS NOT NULL AND l.tare IS NOT NULL AND l.net IS NOT NULL AND l.net <> l.brut - l.tare THEN
      RAISE EXCEPTION 'Ligne % : net different de brut moins tare : renvoyer la fiche % a corriger', l.rang, f.numero
        USING ERRCODE = '22023';
    END IF;
    SELECT * INTO r FROM public.pesee_rotation_candidates(l.ticket, l.vehicle_id, l.pese_le, f.date_fiche, f.site_id);
    v_trip := r.trip_id; v_par := r.rotation_par;
    IF v_trip IS NOT NULL THEN
      SELECT * INTO t FROM public.trips WHERE id = v_trip;
      IF public.voyage_couvert_cloture(v_trip) OR f.site_id NOT IN (t.departure_site_id, t.arrival_site_id)
         OR NOT public.voyage_permis(v_trip) THEN
        v_trip := NULL; v_par := NULL;
      END IF;
    END IF;
    v_res := public.saisir_releve_terrain_kogon(l.id, f.site_id, v_trip, jsonb_strip_nulls(jsonb_build_object(
      'ticket', l.ticket, 'agent', f.agent, 'heure_pesee_observee', l.pese_le,
      'immatriculation_observee', l.immatriculation, 'chauffeur_observe', l.chauffeur,
      'brut', CASE WHEN l.brut IS NOT NULL AND l.tare IS NOT NULL THEN l.brut END,
      'tare', CASE WHEN l.brut IS NOT NULL AND l.tare IS NOT NULL THEN l.tare END,
      'net', l.net,
      'observations', concat_ws(' ; ', 'Fiche ' || f.numero || ' ligne ' || l.rang || ' validee', l.observation),
      'anomalie_signalee', CASE WHEN l.anomalie IS NOT NULL THEN 'true' END, 'anomalie_texte', l.anomalie)));
    UPDATE public.fiches_pesee_lignes SET releve_kogon_id = (v_res ->> 'id')::uuid, trip_id = v_trip, rotation_par = v_par,
           applique_le = now()
     WHERE id = l.id;
    PERFORM public.fiche_journaliser(p_fiche_id, 'application', f.etat, NULL,
      jsonb_build_object('rang', l.rang, 'releve_kogon', v_res ->> 'id', 'trip_id', v_trip, 'rotation_par', v_par));
    n := n + 1;
  END LOOP;
  RETURN n;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_appliquer_pesee_agent(uuid) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 9. Correction tracee d'un releve de l'agent (jamais du releve CBG)
-- =====================================================================
-- p_donnees : memes cles que saisir_releve_terrain_kogon (ticket, brut, tare,
-- net, heure_pesee_observee, immatriculation_observee, chauffeur_observe,
-- observations, anomalie_signalee, anomalie_texte). L'ancien releve reste ;
-- le nouveau le remplace ; le journal garde ancienne et nouvelle valeur,
-- auteur, date, motif et piece. Refus sur une reconciliation cloturee
-- (saisir_releve_terrain_kogon) : correction par avoir.
CREATE OR REPLACE FUNCTION public.corriger_releve_agent_pesee(
  p_releve_id uuid, p_donnees jsonb, p_motif text, p_piece_id uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  k public.releves_terrain_kogon; d jsonb := coalesce(p_donnees, '{}'::jsonb); v_res jsonb; n public.releves_terrain_kogon;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), ''); v_trip uuid;
BEGIN
  IF v_motif IS NULL THEN RAISE EXCEPTION 'Motif de correction obligatoire' USING ERRCODE = '22023'; END IF;
  IF jsonb_typeof(d) <> 'object' THEN RAISE EXCEPTION 'Donnees attendues sous forme d''objet' USING ERRCODE = '22023'; END IF;
  SELECT * INTO k FROM public.releves_terrain_kogon WHERE id = p_releve_id;
  IF NOT FOUND OR NOT public.site_permis(k.site_id) THEN
    RAISE EXCEPTION 'Releve introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF public.releve_kogon_de_fiche(k.client_id) THEN
    RAISE EXCEPTION 'Numero de ticket d''une FR validee : corriger la FR, pas le releve de l''agent' USING ERRCODE = '22023';
  END IF;
  IF p_piece_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.pieces_jointes pj WHERE pj.id = p_piece_id AND pj.annule_le IS NULL) THEN
    RAISE EXCEPTION 'Piece justificative introuvable' USING ERRCODE = 'P0002';
  END IF;
  v_trip := CASE WHEN d ? 'trip_id' THEN nullif(d ->> 'trip_id', '')::uuid ELSE k.trip_id END;
  -- Valeurs non fournies : reprises de l'ancien releve.
  d := jsonb_strip_nulls(jsonb_build_object(
      'ticket', k.ticket, 'agent', k.agent, 'heure_pesee_observee', k.heure_pesee_observee,
      'immatriculation_observee', k.immatriculation_observee, 'chauffeur_observe', k.chauffeur_observe,
      'brut', k.brut, 'tare', k.tare, 'net', k.net, 'observations', k.observations,
      'anomalie_signalee', CASE WHEN k.anomalie_signalee THEN 'true' END, 'anomalie_texte', k.anomalie_texte))
    || (d - 'trip_id')
    || jsonb_build_object('remplace_id', k.id, 'motif_remplacement', v_motif);
  -- Poids : un net corrige seul remplace brut et tare (jamais un melange).
  IF (p_donnees ? 'net') AND NOT (p_donnees ? 'brut') THEN d := d - 'brut' - 'tare'; END IF;
  IF (p_donnees ? 'brut' OR p_donnees ? 'tare') AND NOT (p_donnees ? 'net') THEN d := d - 'net'; END IF;
  v_res := public.saisir_releve_terrain_kogon(gen_random_uuid(), k.site_id, v_trip, d);
  SELECT * INTO n FROM public.releves_terrain_kogon WHERE id = (v_res ->> 'id')::uuid;
  INSERT INTO public.corrections_pesee (objet_type, objet_id, nouvel_objet_id, site_id, ancienne_valeur, nouvelle_valeur, motif, piece_id, auteur)
  VALUES ('releve_agent', k.id, n.id, k.site_id,
    to_jsonb(k) - ARRAY['id', 'client_id', 'saisi_par'], to_jsonb(n) - ARRAY['id', 'client_id', 'saisi_par'],
    v_motif, p_piece_id, auth.uid());
  RETURN jsonb_build_object('ancien', k.id, 'nouveau', n.id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.corriger_releve_agent_pesee(uuid, jsonb, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.corriger_releve_agent_pesee(uuid, jsonb, text, uuid) TO authenticated;

-- =====================================================================
-- 10. Lecture : fiches et lignes de pesee de l'agent
-- =====================================================================
CREATE OR REPLACE VIEW public.v_pesees_agent WITH (security_invoker = true) AS
SELECT l.id AS ligne_id, l.fiche_id, f.numero, f.etat, public.fiche_etat_visible(f.etat) AS etat_visible, f.date_fiche,
       f.site_id, f.shift_id, f.agent, l.rang, l.pese_le, l.immatriculation, l.vehicle_id, l.chauffeur, l.ticket,
       l.brut, l.tare, l.net, l.observation, l.anomalie, l.releve_kogon_id,
       coalesce((SELECT e.id FROM public.v_releves_terrain_kogon_effectifs e
                  WHERE e.id = l.releve_kogon_id), (SELECT c.nouvel_objet_id FROM public.corrections_pesee c
                  WHERE c.objet_type = 'releve_agent' AND c.objet_id = l.releve_kogon_id ORDER BY c.le DESC LIMIT 1)) AS releve_en_vigueur_id,
       EXISTS (SELECT 1 FROM public.releves_terrain_kogon n WHERE n.remplace_id = l.releve_kogon_id) AS releve_corrige,
       l.trip_id, l.rotation_par, l.applique_le
  FROM public.fiches_pesee_lignes l
  JOIN public.fiches_terrain f ON f.id = l.fiche_id;
REVOKE ALL ON public.v_pesees_agent FROM PUBLIC, anon;
GRANT SELECT ON public.v_pesees_agent TO authenticated, service_role;

CREATE OR REPLACE VIEW public.v_fiches_pesee_agent WITH (security_invoker = true) AS
SELECT f.id AS fiche_id, f.numero, f.etat, public.fiche_etat_visible(f.etat) AS etat_visible, f.date_fiche, f.site_id,
       f.shift_id, f.agent, f.nb_impressions, f.nb_ecarts, f.saisie_le, f.valide_le, f.brouillon_le,
       f.pesee_agent_signe, f.pesee_chef_poste, f.pesee_visa_chef,
       (SELECT count(*) FROM public.fiches_pesee_lignes l WHERE l.fiche_id = f.id)::integer AS nb_pesees,
       (SELECT sum(coalesce(l.net, l.brut - l.tare)) FROM public.fiches_pesee_lignes l WHERE l.fiche_id = f.id) AS total_net,
       (SELECT count(*) FROM public.fiches_pesee_lignes l WHERE l.fiche_id = f.id AND l.releve_kogon_id IS NOT NULL)::integer AS nb_releves
  FROM public.fiches_terrain f
 WHERE f.type = 'collecte_tickets' AND f.pesee_gabarit_version IS NOT NULL;
REVOKE ALL ON public.v_fiches_pesee_agent FROM PUBLIC, anon;
GRANT SELECT ON public.v_fiches_pesee_agent TO authenticated, service_role;

-- =====================================================================
-- 11. Fonctions reprises de leur derniere definition
-- =====================================================================
-- controler_fiche : reprise de 20261201130000 ; FCBG confrontee par
-- fiche_pesee_agent_ecarts_socle (D-145) ; le reste est inchange.
CREATE OR REPLACE FUNCTION public.controler_fiche(p_id uuid)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  f public.fiches_terrain := public.fiche_verrou(p_id, NULL, NULL);
  v_no integer; n integer; l record; t public.trips; v_ticket text; v_km numeric; p record; a jsonb; i record;
  v_du timestamptz; v_au timestamptz; v_periode numeric; v_dispo numeric; e record; v_solde numeric; c record;
BEGIN
  IF f.etat <> 'a_controler' THEN
    RAISE EXCEPTION 'Fiche % a l''etat % : seule une fiche soumise se controle', f.numero, f.etat USING ERRCODE = '22023';
  END IF;
  v_no := f.controle_no + 1;
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.ecarts_fiche (code text, gravite text, libelle text, objet text, attendu text, constate text)
    ON COMMIT DROP;
  DELETE FROM pg_temp.ecarts_fiche;

  IF f.type = 'rotations' THEN
    FOR l IN SELECT * FROM public.fiches_rotations_lignes WHERE fiche_id = f.id ORDER BY rang LOOP
      IF l.trip_id IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('rotation_sans_voyage', 'alerte', 'Rotation declaree sans voyage SIGTB',
          'ligne ' || l.rang, NULL, NULL);
        CONTINUE;
      END IF;
      SELECT * INTO t FROM public.trips WHERE id = l.trip_id;
      IF t.planned_date IS DISTINCT FROM f.date_fiche THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('voyage_autre_date', 'alerte', 'Voyage date d''un autre jour que la fiche',
          t.reference, f.date_fiche::text, t.planned_date::text);
      END IF;
      IF coalesce(l.driver_id, f.driver_id) IS NOT NULL AND t.driver_id IS DISTINCT FROM coalesce(l.driver_id, f.driver_id) THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('chauffeur_different', 'alerte', 'Chauffeur de la fiche different du voyage',
          t.reference, t.driver_id::text, coalesce(l.driver_id, f.driver_id)::text);
      END IF;
      IF t.etat NOT IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'REJECTED', 'DISPUTED', 'CANCELLED') THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('voyage_non_termine', 'alerte', 'Voyage SIGTB non termine',
          t.reference, 'DELIVERED', t.etat);
      END IF;
      IF l.chargement_site_id IS NOT NULL AND l.chargement_site_id IS DISTINCT FROM t.departure_site_id THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('site_chargement_different', 'alerte', 'Lieu de chargement different du voyage',
          t.reference, t.departure_site_id::text, l.chargement_site_id::text);
      END IF;
      IF l.destination_site_id IS NOT NULL AND l.destination_site_id IS DISTINCT FROM t.arrival_site_id THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('destination_differente', 'alerte', 'Destination differente du voyage',
          t.reference, t.arrival_site_id::text, l.destination_site_id::text);
      END IF;
      -- D-138 : ligne au gabarit unique (FR v3) : ticket et compteurs ne sont
      -- appliques qu'a la validation ; on confronte a ce que SIGTB connait.
      IF public.fiche_ligne_socle(l.etapes) THEN
        PERFORM public.fiche_rotation_ecarts_socle(f.id, l.id);
      ELSE
        SELECT k.ticket INTO v_ticket FROM public.tickets_pesee_cbg k WHERE k.trip_id = t.id;
        IF l.ticket_cbg IS NOT NULL AND v_ticket IS NULL THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_absent_sigtb', 'alerte', 'Ticket CBG note sur la fiche, non integre a SIGTB',
            t.reference, NULL, l.ticket_cbg);
        ELSIF l.ticket_cbg IS NOT NULL AND upper(btrim(l.ticket_cbg)) <> upper(btrim(v_ticket)) THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_different', 'alerte', 'Ticket CBG de la fiche different du ticket integre',
            t.reference, v_ticket, l.ticket_cbg);
        ELSIF l.ticket_cbg IS NULL AND v_ticket IS NOT NULL THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('ticket_non_reporte', 'info', 'Ticket CBG integre mais non reporte sur la fiche',
            t.reference, v_ticket, NULL);
        END IF;
        IF l.km_depart IS NOT NULL THEN
          SELECT r.valeur_km INTO v_km FROM public.v_releves_compteur r
           WHERE r.trip_id = t.id AND r.moment = 'depart_charge' ORDER BY r.releve_le DESC LIMIT 1;
          IF v_km IS NULL THEN
            INSERT INTO pg_temp.ecarts_fiche VALUES ('releve_km_absent', 'info', 'Releve kilometrique de depart absent de SIGTB',
              t.reference, NULL, l.km_depart::text);
          ELSIF v_km <> l.km_depart THEN
            INSERT INTO pg_temp.ecarts_fiche VALUES ('km_depart_different', 'alerte', 'Compteur de depart different du releve SIGTB',
              t.reference, v_km::text, l.km_depart::text);
          END IF;
        END IF;
        IF l.km_arrivee IS NOT NULL THEN
          v_km := NULL;
          SELECT r.valeur_km INTO v_km FROM public.v_releves_compteur r
           WHERE r.trip_id = t.id AND r.moment = 'arrivee_depot' ORDER BY r.releve_le DESC LIMIT 1;
          IF v_km IS NULL THEN
            INSERT INTO pg_temp.ecarts_fiche VALUES ('releve_km_absent', 'info', 'Releve kilometrique d''arrivee absent de SIGTB',
              t.reference, NULL, l.km_arrivee::text);
          ELSIF v_km <> l.km_arrivee THEN
            INSERT INTO pg_temp.ecarts_fiche VALUES ('km_arrivee_different', 'alerte', 'Compteur d''arrivee different du releve SIGTB',
              t.reference, v_km::text, l.km_arrivee::text);
          END IF;
        END IF;
      END IF;
    END LOOP;
    -- Voyages du camion, du jour (et du shift) absents de la fiche.
    FOR t IN SELECT * FROM public.trips x
      WHERE x.vehicle_id = f.vehicle_id AND x.planned_date = f.date_fiche AND x.etat <> 'CANCELLED'
        AND (f.shift_id IS NULL OR x.shift_id = f.shift_id)
        AND NOT EXISTS (SELECT 1 FROM public.fiches_rotations_lignes y WHERE y.fiche_id = f.id AND y.trip_id = x.id)
        AND NOT EXISTS (SELECT 1 FROM public.trip_events ev WHERE ev.trip_id = x.id AND ev.donnees ->> 'fiche' = f.numero)
      ORDER BY x.reference LOOP
      INSERT INTO pg_temp.ecarts_fiche VALUES ('voyage_sans_ligne', 'alerte', 'Voyage SIGTB du camion absent de la fiche',
        t.reference, t.etat, NULL);
    END LOOP;

  ELSIF f.type = 'pointage_engins' THEN
    IF f.vehicle_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.pointages_engins WHERE fiche_id = f.id AND vehicle_id = f.vehicle_id) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('pointage_absent', 'alerte', 'Engin de la fiche sans pointage', f.vehicle_id::text, NULL, NULL);
    END IF;
    FOR p IN SELECT * FROM public.pointages_engins WHERE fiche_id = f.id LOOP
      IF p.heures_productives IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('heures_productives_absentes', 'info',
          'Heures productives non renseignees (heures moteur seules)', p.vehicle_id::text, NULL, p.heures_marche::text);
      END IF;
      SELECT max(pe.index_fin) INTO v_km FROM public.pointages_engins pe JOIN public.fiches_terrain fi ON fi.id = pe.fiche_id
       WHERE pe.vehicle_id = p.vehicle_id AND pe.fiche_id <> f.id AND fi.etat <> 'annulee' AND fi.date_fiche < f.date_fiche;
      IF v_km IS NOT NULL AND p.index_debut < v_km THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('horametre_regression', 'alerte',
          'Index de debut inferieur au dernier index connu', p.vehicle_id::text, v_km::text, p.index_debut::text);
      ELSIF v_km IS NOT NULL AND p.index_debut > v_km THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('horametre_saut', 'info',
          'Index de debut superieur au dernier index connu (heures hors fiche)', p.vehicle_id::text, v_km::text, p.index_debut::text);
      END IF;
      FOR a IN SELECT x FROM jsonb_array_elements(p.arrets) AS q(x) LOOP
        IF NOT EXISTS (SELECT 1 FROM public.immobilisations im
                        WHERE im.vehicle_id = p.vehicle_id AND im.statut <> 'annulee'
                          AND im.debut < (a ->> 'fin')::timestamptz AND coalesce(im.fin, now()) > (a ->> 'debut')::timestamptz) THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('arret_sans_immobilisation', 'alerte',
            'Arret releve sur la fiche sans immobilisation declaree', p.vehicle_id::text, NULL,
            (a ->> 'debut') || ' / ' || (a ->> 'fin') || ' (' || (a ->> 'cause') || ')');
        END IF;
      END LOOP;
      v_du := coalesce(p.periode_debut, f.periode_debut, f.date_fiche::timestamptz);
      v_au := coalesce(p.periode_fin, f.periode_fin, (f.date_fiche + 1)::timestamptz);
      FOR i IN SELECT * FROM public.immobilisations im
        WHERE im.vehicle_id = p.vehicle_id AND im.statut <> 'annulee' AND im.debut < v_au AND coalesce(im.fin, now()) > v_du
          AND im.description NOT LIKE '%(fiche ' || f.numero || ')%' LOOP
        IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(p.arrets) q(x)
                        WHERE (x ->> 'debut')::timestamptz < coalesce(i.fin, now()) AND (x ->> 'fin')::timestamptz > i.debut) THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('immobilisation_sans_arret', 'alerte',
            'Immobilisation SIGTB sur la periode sans arret porte sur la fiche', p.vehicle_id::text,
            i.debut::text || ' / ' || coalesce(i.fin::text, 'en cours'), NULL);
        END IF;
      END LOOP;
      -- Engagement de disponibilite du contrat de l'engin (D-031, D-033).
      FOR e IN SELECT ce.* FROM public.contrat_tarifs ct
          JOIN public.contrat_versions cv ON cv.id = ct.version_id
          JOIN public.contrats co ON co.id = cv.contrat_id AND co.statut = 'actif'
          JOIN public.contrat_engagements ce ON ce.version_id = cv.id
         WHERE ct.engin = p.vehicle_id AND ce.indicateur = 'disponibilite' AND ce.periodicite IN ('jour', 'shift')
           AND cv.id = (SELECT v2.id FROM public.contrat_versions v2 WHERE v2.contrat_id = co.id AND v2.date_effet <= f.date_fiche
                         ORDER BY v2.date_effet DESC, v2.numero DESC LIMIT 1) LOOP
        IF p.periode_debut IS NULL OR p.periode_fin IS NULL OR lower(e.unite) NOT IN ('%', 'pct', 'pourcent', 'pourcentage') THEN
          INSERT INTO pg_temp.ecarts_fiche VALUES ('engagement_non_evaluable', 'info',
            'Engagement « ' || e.libelle || ' » non evaluable (periode ou unite)', p.vehicle_id::text, e.seuil::text || ' ' || e.unite, NULL);
        ELSE
          v_periode := extract(epoch FROM p.periode_fin - p.periode_debut) / 3600.0;
          v_dispo := round(100 * (v_periode - coalesce(p.heures_arret, 0)) / v_periode, 1);
          IF (e.sens = 'minimum' AND v_dispo < e.seuil) OR (e.sens = 'maximum' AND v_dispo > e.seuil) THEN
            INSERT INTO pg_temp.ecarts_fiche VALUES ('engagement_disponibilite', 'alerte',
              'Disponibilite hors engagement « ' || e.libelle || ' »', p.vehicle_id::text, e.sens || ' ' || e.seuil::text, v_dispo::text);
          END IF;
        END IF;
      END LOOP;
    END LOOP;

  ELSIF f.type = 'retour_atelier' THEN
    -- D-143 : FRET au gabarit unique : immobilisation, intervention Neemba,
    -- compteur, essais, signature et visa confrontes ; rien n'est corrige.
    PERFORM public.fiche_remise_service_ecarts_socle(f.id);

  ELSIF f.type = 'collecte_tickets' AND f.pesee_gabarit_version IS NOT NULL THEN
    -- D-145 : releve de pesee de l'agent KOGON : coherence des poids, ticket,
    -- camion, rotation, signature et visa ; rien n'est corrige.
    PERFORM public.fiche_pesee_agent_ecarts_socle(f.id);

  ELSE
    -- D-140 : lignes FC au gabarit unique (v3) : index de la pompe, engin,
    -- compteur, reservoir et signature confrontes par fiche_carburant_ecarts_socle ;
    -- les lignes anterieures gardent les controles d'origine.
    IF EXISTS (SELECT 1 FROM public.fiches_carburant_lignes x WHERE x.fiche_id = f.id AND x.gabarit_version IS NOT NULL) THEN
      PERFORM public.fiche_carburant_ecarts_socle(f.id);
    END IF;
    FOR l IN SELECT x.*, v.site_id AS site_engin FROM public.fiches_carburant_lignes x
               JOIN public.vehicles v ON v.id = x.vehicle_id
              WHERE x.fiche_id = f.id AND x.gabarit_version IS NULL ORDER BY x.rang LOOP
      IF l.stockage_id IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('sans_cuve', 'alerte', 'Distribution sans cuve source (hors registre)',
          'ligne ' || l.rang, NULL, NULL);
      END IF;
      IF NOT l.destinataire_confirme THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('destinataire_non_confirme', 'alerte', 'Reception non confirmee par le destinataire',
          'ligne ' || l.rang, NULL, NULL);
      END IF;
      IF l.index_pompe_debut IS NOT NULL AND l.index_pompe_fin IS NOT NULL
         AND abs((l.index_pompe_fin - l.index_pompe_debut) - l.litres) > 0.5 THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('index_pompe_ecart', 'alerte', 'Litres differents de l''ecart d''index de la pompe',
          'ligne ' || l.rang, (l.index_pompe_fin - l.index_pompe_debut)::text, l.litres::text);
      END IF;
      IF l.distribue_le IS NOT NULL AND (l.distribue_le AT TIME ZONE 'UTC')::date <> f.date_fiche THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('date_distribution', 'alerte', 'Distribution datee d''un autre jour que la fiche',
          'ligne ' || l.rang, f.date_fiche::text, l.distribue_le::text);
      END IF;
      IF l.site_engin IS NOT NULL AND l.site_engin <> f.site_id THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('engin_hors_site', 'info', 'Engin rattache a un autre site', 'ligne ' || l.rang,
          f.site_id::text, l.site_engin::text);
      END IF;
    END LOOP;
    FOR c IN SELECT x.stockage_id, sc.code, sum(x.litres) AS litres FROM public.fiches_carburant_lignes x
               JOIN public.stockages_carburant sc ON sc.id = x.stockage_id
              WHERE x.fiche_id = f.id AND x.fuel_transaction_id IS NULL GROUP BY 1, 2 LOOP
      v_solde := public.solde_stockage_carburant(c.stockage_id);
      IF v_solde IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('stock_sans_donnees', 'info', 'Solde de la cuve inconnu (aucun inventaire valide)',
          c.code, NULL, c.litres::text);
      ELSIF v_solde < c.litres THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('stock_insuffisant', 'alerte', 'Litres distribues superieurs au solde valide de la cuve',
          c.code, v_solde::text, c.litres::text);
      END IF;
    END LOOP;
  END IF;

  INSERT INTO public.fiches_ecarts (fiche_id, controle_no, code, gravite, libelle, objet, attendu, constate)
  SELECT f.id, v_no, x.code, x.gravite, x.libelle, x.objet, x.attendu, x.constate FROM pg_temp.ecarts_fiche x;
  GET DIAGNOSTICS n = ROW_COUNT;
  UPDATE public.fiches_terrain SET controle_no = v_no, controle_par = auth.uid(), controle_le = clock_timestamp(), nb_ecarts = n
   WHERE id = p_id;
  PERFORM public.fiche_journaliser(p_id, 'controle', f.etat, NULL,
    jsonb_build_object('controle_no', v_no, 'ecarts', n,
      'alertes', (SELECT count(*) FROM pg_temp.ecarts_fiche x WHERE x.gravite = 'alerte')));
  RETURN n;
END;
$$;

-- valider_fiche : reprise de 20261201130000 ; FCBG (D-145) : chaque ligne
-- devient un releve de la source 2, par le chef d'exploitation. Le reste
-- est inchange.
CREATE OR REPLACE FUNCTION public.valider_fiche(p_id uuid, p_motif text DEFAULT NULL, p_version integer DEFAULT NULL)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  f public.fiches_terrain := public.fiche_verrou(p_id, NULL, NULL);
  v_module text := public.fiche_module(f.type); l public.fiches_carburant_lignes; s public.stockages_carburant;
  v_tx uuid; v_mvt uuid; v_ref text; n integer := 0; v_appliquees integer := 0; v_decides integer := 0;
  v_remise text; v_releves integer;
BEGIN
  IF f.etat IN ('validee', 'archivee') THEN
    RETURN f.etat;
  END IF;
  IF p_version IS NOT NULL AND p_version <> f.version THEN
    RAISE EXCEPTION 'Fiche % modifiee entre-temps (version % attendue, % en base) : recharger', f.numero, p_version, f.version
      USING ERRCODE = '40001';
  END IF;
  IF f.etat <> 'a_controler' THEN
    RAISE EXCEPTION 'Fiche % a l''etat % : validation prematuree refusee (saisie terminee, soumise et controlee requises)',
      f.numero, f.etat USING ERRCODE = '22023';
  END IF;
  IF f.controle_le IS NULL OR (f.donnees_modifiees_le IS NOT NULL AND f.controle_le < f.donnees_modifiees_le) THEN
    RAISE EXCEPTION 'Fiche % : controle absent ou anterieur a la derniere saisie, controle a refaire', f.numero USING ERRCODE = '22023';
  END IF;
  IF public.separation_violee(f.saisie_par, v_module, v_module, f.saisie_le)
     OR EXISTS (SELECT 1 FROM public.fiches_journal j
                 WHERE j.fiche_id = f.id AND j.auteur IS NOT NULL
                   AND j.action IN ('saisie', 'saisie_anticipee', 'correction', 'brouillon', 'fin_saisie', 'debut_saisie')
                   AND public.separation_violee(j.auteur, v_module, v_module, j.survenu_le)) THEN
    RAISE EXCEPTION 'separation_violee : la validation revient a une autre personne que les auteurs de la saisie de la fiche %',
      f.numero USING ERRCODE = '42501';
  END IF;
  IF coalesce(f.nb_ecarts, 0) > 0 AND nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Fiche % : % ecart(s) au controle, motif de validation obligatoire', f.numero, f.nb_ecarts USING ERRCODE = '22023';
  END IF;
  IF f.type = 'carburant' THEN
    FOR l IN SELECT * FROM public.fiches_carburant_lignes WHERE fiche_id = f.id AND fuel_transaction_id IS NULL ORDER BY rang FOR UPDATE LOOP
      IF l.stockage_id IS NULL THEN
        RAISE EXCEPTION 'Ligne % sans cuve source : distribution hors registre refusee', l.rang USING ERRCODE = '22023';
      END IF;
      -- D-140 : un engin inconnu de SIGTB ne recoit aucune distribution.
      IF l.vehicle_id IS NULL THEN
        RAISE EXCEPTION 'Ligne % : engin « % » inconnu de SIGTB : renvoyer la fiche % a corriger', l.rang, l.engin_saisi, f.numero
          USING ERRCODE = '22023';
      END IF;
      s := public.stockage_ecrivable(l.stockage_id);
      v_ref := f.numero || '-' || lpad(l.rang::text, 2, '0');
      -- Jamais deux sorties de stock pour une meme ligne (transaction ou mouvement deja ecrit).
      IF EXISTS (SELECT 1 FROM public.fuel_transactions WHERE reference = v_ref)
         OR EXISTS (SELECT 1 FROM public.mouvements_carburant WHERE reference_piece = v_ref) THEN
        RAISE EXCEPTION 'Sortie de stock % deja ecrite : double sortie refusee', v_ref USING ERRCODE = '23505';
      END IF;
      INSERT INTO public.fuel_transactions (transaction_date, vehicle_id, driver_id, volume_liters, quantity, unit_price,
        total_cost, total_amount, transaction_type, supplier, reference, site_id, odometer_reading, notes, created_by)
      VALUES ((l.distribue_le AT TIME ZONE 'UTC')::date, l.vehicle_id, l.driver_id, l.litres, l.litres, NULL, NULL, NULL,
        'refuel', 'CBG', v_ref, f.site_id, l.compteur_km, 'Fiche ' || f.numero, coalesce(l.saisi_par, auth.uid()))
      RETURNING id INTO v_tx;
      INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, reference_piece,
        fuel_transaction_id, note, saisi_par)
      VALUES (s.id, 'distribution', -l.litres, l.distribue_le, v_ref, v_tx, 'Fiche ' || f.numero || ' validee',
        coalesce(l.saisi_par, auth.uid()))
      RETURNING id INTO v_mvt;
      UPDATE public.fiches_carburant_lignes SET fuel_transaction_id = v_tx, mouvement_id = v_mvt, comptabilise_le = now()
       WHERE id = l.id;
      n := n + 1;
      -- D-140 : ligne FC au gabarit unique : la validation par une autre
      -- personne que le saisisseur vaut decision du registre quand la cuve est
      -- ouverte (decider_mouvement_carburant, separation controlee) ; sinon la
      -- sortie reste a valider au registre.
      IF l.gabarit_version IS NOT NULL AND public.solde_stockage_carburant(s.id) IS NOT NULL THEN
        PERFORM public.decider_mouvement_carburant(v_mvt, true, 'Fiche ' || f.numero || ' validee');
        v_decides := v_decides + 1;
      END IF;
    END LOOP;
  END IF;
  -- D-138 : FR au gabarit unique : compteurs et numero de ticket appliques
  -- a la validation seulement, par les fonctions metier (aucune pesee KOGON).
  IF f.type = 'rotations' THEN
    v_appliquees := public.fiche_appliquer_rotation(f.id);
  END IF;
  -- D-143 : FRET : remise en service appliquee a la validation seulement.
  IF f.type = 'retour_atelier' THEN
    v_remise := public.fiche_appliquer_remise_service(f.id);
  END IF;
  -- D-145 : FCBG : releves de l'agent ecrits a la validation seulement.
  IF f.type = 'collecte_tickets' AND f.pesee_gabarit_version IS NOT NULL THEN
    v_releves := public.fiche_appliquer_pesee_agent(f.id);
  END IF;
  UPDATE public.fiches_terrain SET valide_par = auth.uid(), valide_le = now(),
         motif_validation = nullif(btrim(coalesce(p_motif, '')), '') WHERE id = p_id;
  PERFORM public.fiche_passer(p_id, 'validee', 'validation', p_motif,
    jsonb_build_object('controle_no', f.controle_no, 'ecarts', f.nb_ecarts, 'sorties_stock', n, 'sorties_validees_registre', v_decides, 'lignes_appliquees', v_appliquees, 'remise_service', v_remise, 'releves_agent', v_releves));
  RETURN 'validee';
END;
$$;

-- fiche_feuille : reprise de 20261201130000 ; FCBG (D-145) : en-tete de
-- l'agent, lignes de pesee, brouillon serveur, engins du site.
CREATE OR REPLACE FUNCTION public.fiche_feuille(p_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE f public.fiches_terrain; v_module text; v_auteurs uuid[];
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_id;
  IF NOT FOUND OR NOT public.site_permis(f.site_id)
     OR NOT (public.has_module_view(public.fiche_module(f.type)) OR public.is_admin()) THEN
    RAISE EXCEPTION 'Fiche introuvable ou hors de votre perimetre' USING ERRCODE = 'P0002';
  END IF;
  v_module := public.fiche_module(f.type);
  SELECT array_agg(DISTINCT j.auteur) INTO v_auteurs FROM public.fiches_journal j
   WHERE j.fiche_id = f.id AND j.auteur IS NOT NULL
     AND j.action IN ('saisie', 'saisie_anticipee', 'correction', 'brouillon', 'fin_saisie', 'debut_saisie');
  RETURN jsonb_build_object(
    'fiche', jsonb_build_object(
      'id', f.id, 'numero', f.numero, 'type', f.type, 'module', v_module, 'date_fiche', f.date_fiche,
      'etat', f.etat, 'etat_visible', public.fiche_etat_visible(f.etat), 'version', f.version,
      'site_id', f.site_id, 'site', (SELECT s.name FROM public.sites s WHERE s.id = f.site_id),
      'shift_id', f.shift_id, 'shift', (SELECT w.display_name FROM public.work_shifts w WHERE w.id = f.shift_id),
      'shift_debut', (SELECT w.start_time FROM public.work_shifts w WHERE w.id = f.shift_id),
      'poste_id', f.poste_id, 'poste_date', (SELECT p.date_poste FROM public.postes p WHERE p.id = f.poste_id),
      'vehicle_id', f.vehicle_id, 'engin', (SELECT v.registration FROM public.vehicles v WHERE v.id = f.vehicle_id),
      'driver_id', f.driver_id, 'chauffeur', (SELECT d.name FROM public.drivers d WHERE d.id = f.driver_id),
      'agent', f.agent, 'nb_impressions', f.nb_impressions, 'imprime_le', f.imprime_le, 'note', f.note,
      'nb_ecarts', f.nb_ecarts, 'saisie_le', f.saisie_le, 'valide_le', f.valide_le,
      'motif_renvoi', (SELECT j.motif FROM public.fiches_journal j WHERE j.fiche_id = f.id AND j.action = 'renvoi_correction'
                        ORDER BY j.survenu_le DESC LIMIT 1),
      'saisie_par_moi', coalesce(auth.uid() = ANY (coalesce(v_auteurs, '{}'::uuid[])) OR f.saisie_par = auth.uid(), false),
      'peut_ecrire', public.has_module_write(v_module),
      -- D-140 : cuve source et index de la pompe (FC).
      'stockage_id', f.stockage_id,
      'cuve', (SELECT st.code || ' · ' || st.libelle FROM public.stockages_carburant st WHERE st.id = f.stockage_id),
      'index_pompe_debut', f.index_pompe_debut, 'index_pompe_fin', f.index_pompe_fin,
      -- D-143 : immobilisation d'origine et intervention Neemba liee (FRET).
      'immobilisation_id', f.immobilisation_id,
      'immobilisation_debut', (SELECT im.debut FROM public.immobilisations im WHERE im.id = f.immobilisation_id),
      'immobilisation_cause', (SELECT im.cause FROM public.immobilisations im WHERE im.id = f.immobilisation_id),
      'immobilisation_statut', (SELECT im.statut FROM public.immobilisations im WHERE im.id = f.immobilisation_id),
      'immobilisation_description', (SELECT im.description FROM public.immobilisations im WHERE im.id = f.immobilisation_id),
      'intervention_numero', CASE WHEN f.immobilisation_id IS NOT NULL THEN
         (SELECT concat_ws(' · ', x.numero, x.reference_demande) FROM public.intervention_de_immobilisation(f.immobilisation_id) x WHERE x.id IS NOT NULL) END,
      'intervention_travaux', CASE WHEN f.immobilisation_id IS NOT NULL THEN
         (SELECT concat_ws(' · ', x.description, x.rapport) FROM public.intervention_de_immobilisation(f.immobilisation_id) x WHERE x.id IS NOT NULL) END,
      'intervention_statut', CASE WHEN f.immobilisation_id IS NOT NULL THEN
         (SELECT x.statut FROM public.intervention_de_immobilisation(f.immobilisation_id) x WHERE x.id IS NOT NULL) END,
      -- D-145 : signatures relevees sur la feuille de pesee de l'agent (FCBG).
      'pesee_agent_signe', f.pesee_agent_signe, 'pesee_chef_poste', f.pesee_chef_poste, 'pesee_visa_chef', f.pesee_visa_chef,
      'pesee_gabarit_version', f.pesee_gabarit_version, 'brouillon_le', f.brouillon_le),
    -- D-145 : brouillon serveur reprenable (FCBG).
    'brouillon', CASE WHEN f.type = 'collecte_tickets' THEN f.brouillon END,
    -- D-143 : saisie de la remise en service (FRET).
    'remise', (SELECT to_jsonb(r) - ARRAY['id', 'fiche_id', 'saisi_par', 'modifie_par', 'visa_par']
                 FROM public.fiches_remise_service r WHERE r.fiche_id = f.id),
    'societe', public.document_societe(),
    'gabarit', public.fiche_gabarit(f.type),
    'prevues', CASE WHEN f.type = 'rotations' THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('trip_id', t.id, 'reference', t.reference, 'etat', t.etat,
               'origine', (SELECT s.name FROM public.sites s WHERE s.id = t.departure_site_id),
               'destination', (SELECT s.name FROM public.sites s WHERE s.id = t.arrival_site_id),
               'chauffeur', (SELECT d.name FROM public.drivers d WHERE d.id = t.driver_id))
             ORDER BY t.shift_sequence NULLS LAST, t.reference)
        FROM public.trips t
       WHERE t.vehicle_id = f.vehicle_id AND t.planned_date = f.date_fiche AND t.etat <> 'CANCELLED'
         AND (f.shift_id IS NULL OR t.shift_id IS NULL OR t.shift_id = f.shift_id)), '[]'::jsonb) ELSE '[]'::jsonb END,
    'lignes', CASE WHEN f.type = 'rotations' THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id', l.id, 'rang', l.rang, 'trip_id', l.trip_id,
               'reference', (SELECT t.reference FROM public.trips t WHERE t.id = l.trip_id),
               'etapes', l.etapes, 'km_depart', l.km_depart, 'km_arrivee', l.km_arrivee,
               'ticket_cbg', l.ticket_cbg, 'observations', l.observations, 'socle', public.fiche_ligne_socle(l.etapes))
             ORDER BY l.rang)
        FROM public.fiches_rotations_lignes l WHERE l.fiche_id = f.id), '[]'::jsonb)
      -- D-140 : lignes FC aux cles du gabarit (heure dans etapes, comme la FR).
      WHEN f.type = 'carburant' THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id', l.id, 'rang', l.rang, 'vehicle_id', l.vehicle_id,
               'etapes', CASE WHEN l.distribue_le IS NULL THEN '[]'::jsonb
                              ELSE jsonb_build_array(jsonb_build_object('cle', 'heure', 'quand', l.distribue_le)) END,
               'engin', coalesce(v.registration, l.engin_saisi),
               'beneficiaire', coalesce(l.destinataire_nom, d.name),
               'compteur', coalesce(l.compteur_km, l.horametre), 'litres', l.litres,
               'signature', CASE WHEN l.destinataire_confirme THEN 'oui' ELSE '' END,
               'observations', l.observations, 'socle', l.gabarit_version IS NOT NULL,
               'comptabilisee', l.fuel_transaction_id IS NOT NULL)
             ORDER BY l.rang)
        FROM public.fiches_carburant_lignes l
        LEFT JOIN public.vehicles v ON v.id = l.vehicle_id
        LEFT JOIN public.drivers d ON d.id = l.driver_id
       WHERE l.fiche_id = f.id), '[]'::jsonb)
      -- D-145 : pesees relevees par l'agent (heure dans etapes, comme la FC).
      WHEN f.type = 'collecte_tickets' THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id', l.id, 'rang', l.rang, 'vehicle_id', l.vehicle_id,
               'etapes', jsonb_build_array(jsonb_build_object('cle', 'heure', 'quand', l.pese_le)),
               'immatriculation', l.immatriculation, 'chauffeur', l.chauffeur, 'ticket', l.ticket,
               'brut', l.brut, 'tare', l.tare, 'net', l.net, 'observation', l.observation, 'anomalie', l.anomalie,
               'observations', l.observation, 'socle', true, 'releve_kogon_id', l.releve_kogon_id, 'trip_id', l.trip_id,
               'reference', (SELECT t.reference FROM public.trips t WHERE t.id = l.trip_id), 'rotation_par', l.rotation_par)
             ORDER BY l.rang)
        FROM public.fiches_pesee_lignes l WHERE l.fiche_id = f.id), '[]'::jsonb) ELSE '[]'::jsonb END,
    -- D-140 : engins du site de la fiche (aide a la saisie de l'immatriculation).
    'engins', CASE WHEN f.type IN ('carburant', 'collecte_tickets') THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object('id', v.id, 'registration', v.registration) ORDER BY v.registration)
        FROM public.vehicles v
       WHERE (v.site_id = f.site_id OR v.site_id IS NULL) AND v.status::text <> 'sold'), '[]'::jsonb) ELSE '[]'::jsonb END,
    'ecarts', coalesce((SELECT jsonb_agg(jsonb_build_object('code', e.code, 'gravite', e.gravite, 'libelle', e.libelle,
                 'objet', e.objet, 'attendu', e.attendu, 'constate', e.constate) ORDER BY e.gravite, e.code)
        FROM public.fiches_ecarts e WHERE e.fiche_id = f.id AND e.controle_no = f.controle_no), '[]'::jsonb));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_feuille(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fiche_feuille(uuid) TO authenticated;

-- fiche_appliquer_rotation : reprise de 20261130100000 ; les releves de l'agent
-- (FCBG, D-145) ne bloquent ni n'empechent le numero de ticket de la FR, qui
-- sert a retrouver la rotation. Le reste est inchange.
-- Application a la validation (geste 4) : compteurs et numero de ticket, par
-- les fonctions metier ; une valeur deja connue n'est jamais ecrasee (l'ecart
-- a ete liste au controle). L'etat physique du voyage n'est pas touche.
CREATE OR REPLACE FUNCTION public.fiche_appliquer_rotation(p_fiche_id uuid)
RETURNS integer LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; l public.fiches_rotations_lignes; t public.trips; c jsonb;
  v_val numeric; v_q timestamptz; v_id uuid; v_appl jsonb; v_site uuid; v_res jsonb; n integer := 0;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  FOR l IN SELECT * FROM public.fiches_rotations_lignes
            WHERE fiche_id = p_fiche_id AND trip_id IS NOT NULL AND public.fiche_ligne_socle(etapes) ORDER BY rang LOOP
    SELECT * INTO t FROM public.trips WHERE id = l.trip_id;
    v_appl := '[]'::jsonb;
    FOR c IN SELECT * FROM public.fiche_gabarit_colonnes('rotations', 'km') LOOP
      v_val := (to_jsonb(l) ->> (c ->> 'cle'))::numeric;
      v_q := public.fiche_ligne_heure(l.etapes, c ->> 'heure');
      IF v_val IS NOT NULL AND v_q IS NOT NULL
         AND NOT EXISTS (SELECT 1 FROM public.v_releves_compteur r WHERE r.trip_id = t.id AND r.moment = c ->> 'moment') THEN
        v_id := public.saisir_releve_compteur(t.vehicle_id, t.id, c ->> 'moment', v_val, v_q, 'fiche', f.numero);
        v_appl := v_appl || jsonb_build_object('releve_compteur', v_id, 'moment', c ->> 'moment');
      END IF;
    END LOOP;
    IF l.ticket_cbg IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.v_tickets_pesee_cbg_effectifs k WHERE k.trip_id = t.id)
       AND NOT EXISTS (SELECT 1 FROM public.releves_terrain_kogon r WHERE r.trip_id = t.id AND r.ticket IS NOT NULL
                          AND NOT public.releve_kogon_de_pesee_agent(r.client_id)
                          AND NOT EXISTS (SELECT 1 FROM public.releves_terrain_kogon r2 WHERE r2.remplace_id = r.id)) THEN
      PERFORM public.controler_ticket_cbg_libre(l.ticket_cbg, t.id);
      IF EXISTS (SELECT 1 FROM public.releves_terrain_kogon r WHERE r.trip_id IS DISTINCT FROM t.id
                    AND upper(btrim(r.ticket)) = upper(btrim(l.ticket_cbg))
                    AND NOT public.releve_kogon_de_pesee_agent(r.client_id)
                    AND NOT EXISTS (SELECT 1 FROM public.releves_terrain_kogon r2 WHERE r2.remplace_id = r.id)) THEN
        RAISE EXCEPTION 'Ticket CBG % deja releve pour une autre rotation : renvoyer la fiche % a corriger', l.ticket_cbg, f.numero
          USING ERRCODE = '23505';
      END IF;
      v_site := CASE WHEN f.site_id IN (t.departure_site_id, t.arrival_site_id) THEN f.site_id ELSE t.departure_site_id END;
      v_res := public.saisir_releve_terrain_kogon(l.id, v_site, t.id, jsonb_strip_nulls(jsonb_build_object(
        'ticket', l.ticket_cbg, 'agent', f.agent, 'observations', 'Fiche ' || f.numero || ' validee (numero de ticket seul)')));
      v_appl := v_appl || jsonb_build_object('releve_kogon', v_res ->> 'id');
    END IF;
    IF jsonb_array_length(v_appl) > 0 THEN
      n := n + 1;
      PERFORM public.fiche_journaliser(p_fiche_id, 'application', f.etat, NULL,
        jsonb_build_object('rang', l.rang, 'trip_id', t.id, 'ecritures', v_appl));
    END IF;
  END LOOP;
  RETURN n;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_appliquer_rotation(uuid) FROM PUBLIC, anon, authenticated;

-- rapprocher_pesees : reprise de 20261130100000 ; rapprochement a trois (D-145) :
-- ticket CBG (source 1), releve de l'agent KOGON (source 2), rotation. Le
-- numero de ticket d'une FR validee n'est plus une source 2 : il retrouve la
-- rotation. Un releve engage dans une reconciliation cloturee n'est plus
-- rapproche (mois cloture protege).
CREATE OR REPLACE FUNCTION public.rapprocher_pesees(p_releve_id uuid)
RETURNS TABLE (classe text, nombre integer)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r public.releves_cbg; l public.releves_cbg_lignes; k public.releves_terrain_kogon;
  v_passe uuid; v_numero integer; v_classes text[]; v_notes text[]; v_reserve boolean;
  v_net_cbg numeric; v_net_kogon numeric; v_ecart numeric; v_pct numeric;
  v_tol record; v_candidats uuid[]; v_trips uuid[]; v_trip uuid; v_site uuid; v_immat_ref text;
  v_rang integer; v_rp uuid; v_c text; v_fr uuid[];
BEGIN
  IF NOT public.has_module_write('trips') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO r FROM public.releves_cbg WHERE id = p_releve_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(r.site_id) THEN
    RAISE EXCEPTION 'Releve introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF r.statut = 'annule' THEN RAISE EXCEPTION 'Releve annule : aucun rapprochement' USING ERRCODE = '22023'; END IF;
  -- D-145 : mois cloture protege ; correction ulterieure par operation controlee (avoir).
  IF public.releve_cbg_engage(r.id) THEN
    RAISE EXCEPTION 'Releve % engage dans une reconciliation cloturee : rapprochement protege, correction par avoir', r.reference
      USING ERRCODE = '22023';
  END IF;
  SELECT coalesce(max(p.numero), 0) + 1 INTO v_numero FROM public.passes_rapprochement_pesee p WHERE p.releve_id = r.id;
  INSERT INTO public.passes_rapprochement_pesee (releve_id, numero, lance_par) VALUES (r.id, v_numero, auth.uid())
  RETURNING id INTO v_passe;

  FOR l IN SELECT * FROM public.releves_cbg_lignes WHERE releve_id = r.id ORDER BY rang LOOP
    v_classes := '{}'; v_notes := '{}'; v_reserve := false; v_trip := NULL; v_trips := '{}'; k := NULL;
    v_net_kogon := NULL; v_ecart := NULL; v_pct := NULL; v_immat_ref := NULL; v_site := r.site_id; v_fr := '{}';
    v_net_cbg := coalesce(l.net, l.brut - l.tare);
    IF v_net_cbg <= 0 OR l.brut <= 0 OR l.tare < 0 THEN v_net_cbg := NULL; END IF;
    SELECT * INTO v_tol FROM public.tolerance_pesee_applicable(r.site_id);
    IF l.ticket IS NULL OR v_net_cbg IS NULL OR l.date_pesee IS NULL THEN
      v_classes := v_classes || 'donnees_incompletes'::text;
      v_notes := v_notes || format('Ligne %s du releve CBG : %s', l.rang, concat_ws(', ',
        CASE WHEN l.ticket IS NULL THEN 'ticket absent' END, CASE WHEN v_net_cbg IS NULL THEN 'poids absent ou non positif' END,
        CASE WHEN l.date_pesee IS NULL THEN 'date absente' END));
    END IF;
    IF l.ticket IS NOT NULL THEN
      SELECT min(l2.rang) INTO v_rang FROM public.releves_cbg_lignes l2
       WHERE l2.releve_id = r.id AND l2.rang < l.rang AND upper(btrim(l2.ticket)) = upper(btrim(l.ticket));
      IF v_rang IS NOT NULL OR l.doublon_releve_id IS NOT NULL
         OR EXISTS (SELECT 1 FROM public.releves_cbg_lignes l3 JOIN public.releves_cbg r3 ON r3.id = l3.releve_id
                     WHERE r3.statut <> 'annule' AND r3.id <> r.id AND upper(btrim(l3.ticket)) = upper(btrim(l.ticket))) THEN
        v_classes := v_classes || 'ticket_duplique'::text;
        v_notes := v_notes || CASE WHEN v_rang IS NOT NULL THEN format('Ticket %s deja present ligne %s du releve', l.ticket, v_rang)
                                   ELSE format('Ticket %s present dans un autre releve CBG', l.ticket) END;
      END IF;
    END IF;
    -- Doublon dans le meme releve : la ligne n'est pas confrontee une deuxieme fois,
    -- mais les voyages des releves KOGON de ce ticket sont designes (blocage en reconciliation).
    IF l.ticket IS NOT NULL AND v_rang IS NOT NULL THEN
      SELECT coalesce(array_agg(DISTINCT x.trip_id), '{}') INTO v_trips FROM public.releves_kogon_perimetre(r.site_id) x
       WHERE upper(btrim(x.ticket)) = upper(btrim(l.ticket)) AND x.trip_id IS NOT NULL;
    END IF;
    IF l.ticket IS NOT NULL AND v_rang IS NULL THEN
      -- Source 2 : releves de l'agent (et anciens releves saisis avec la rotation) ;
      -- le numero de ticket d'une FR validee designe seulement la rotation.
      SELECT coalesce(array_agg(x.id ORDER BY x.saisi_le), '{}') INTO v_candidats FROM public.releves_kogon_perimetre(r.site_id) x
       WHERE upper(btrim(x.ticket)) = upper(btrim(l.ticket)) AND NOT public.releve_kogon_de_fiche(x.client_id);
      SELECT coalesce(array_agg(DISTINCT x.trip_id), '{}') INTO v_fr FROM public.releves_kogon_perimetre(r.site_id) x
       WHERE upper(btrim(x.ticket)) = upper(btrim(l.ticket)) AND public.releve_kogon_de_fiche(x.client_id) AND x.trip_id IS NOT NULL;
      IF cardinality(v_candidats) = 0 THEN
        v_classes := v_classes || 'ticket_sans_fiche'::text;
        v_notes := v_notes || format('Ticket %s sans releve de l''agent KOGON', l.ticket);
        IF cardinality(v_fr) = 1 THEN
          -- Rotation designee par le numero de ticket d'une FR validee.
          v_trip := v_fr[1];
          v_notes := v_notes || text 'Rotation retrouvee par le numero de ticket de la FR validee';
        ELSIF cardinality(v_fr) > 1 THEN
          v_trips := v_fr;
          v_classes := v_classes || 'a_examiner'::text;
          v_notes := v_notes || format('%s rotations portent ce ticket sur une FR validee : choix humain requis', cardinality(v_fr));
        ELSE
        -- Rotation recherchee par camion et date (recommandation, jamais rattachee d'office).
        SELECT coalesce(array_agg(t.id ORDER BY t.reference), '{}') INTO v_trips
          FROM public.trips t JOIN public.vehicles ve ON ve.id = t.vehicle_id
         WHERE l.immatriculation IS NOT NULL AND l.date_pesee IS NOT NULL
           AND public.normaliser_immatriculation(ve.registration) = public.normaliser_immatriculation(l.immatriculation)
           AND t.planned_date = l.date_pesee AND public.voyage_permis(t.id)
           AND (r.site_id IS NULL OR r.site_id IN (t.departure_site_id, t.arrival_site_id));
        IF cardinality(v_trips) = 0 THEN
          v_classes := v_classes || 'rotation_non_retrouvee'::text;
          v_notes := v_notes || text 'Aucune rotation du camion a cette date';
        ELSIF cardinality(v_trips) > 1 THEN
          v_classes := v_classes || 'a_examiner'::text;
          v_notes := v_notes || format('%s rotations candidates : choix humain requis', cardinality(v_trips));
        ELSE
          v_notes := v_notes || text 'Une rotation candidate (a confirmer)';
        END IF;
        END IF;
      ELSIF cardinality(v_candidats) > 1 THEN
        v_classes := v_classes || 'a_examiner'::text;
        v_notes := v_notes || format('%s releves KOGON portent le ticket %s : aucun rapprochement automatique', cardinality(v_candidats), l.ticket);
        SELECT coalesce(array_agg(DISTINCT x.trip_id), '{}') INTO v_trips FROM public.releves_kogon_perimetre(r.site_id) x
         WHERE x.id = ANY (v_candidats) AND x.trip_id IS NOT NULL;
      ELSE
        SELECT * INTO k FROM public.releves_kogon_perimetre(r.site_id) x WHERE x.id = v_candidats[1];
        v_trip := k.trip_id;
        v_site := coalesce(k.site_id, r.site_id);
        SELECT * INTO v_tol FROM public.tolerance_pesee_applicable(v_site);
        -- Rotation : celle du releve de l'agent, sinon celle de la FR validee du meme ticket.
        IF v_trip IS NOT NULL AND cardinality(v_fr) > 0 AND NOT (v_trip = ALL (v_fr)) THEN
          v_classes := v_classes || 'a_examiner'::text;
          v_trips := ARRAY(SELECT DISTINCT u FROM unnest(v_fr || v_trip) u);
          v_notes := v_notes || text 'Rotation du releve de l''agent differente de celle de la FR du meme ticket';
        ELSIF v_trip IS NULL AND cardinality(v_fr) = 1 THEN
          v_trip := v_fr[1];
          v_notes := v_notes || text 'Rotation retrouvee par le numero de ticket de la FR validee';
        ELSIF v_trip IS NULL AND cardinality(v_fr) > 1 THEN
          v_trips := v_fr;
          v_classes := v_classes || 'a_examiner'::text;
          v_notes := v_notes || format('%s rotations portent ce ticket sur une FR validee : choix humain requis', cardinality(v_fr));
        ELSIF v_trip IS NULL THEN
          v_classes := v_classes || 'rotation_non_retrouvee'::text;
          v_notes := v_notes || text 'Releve de l''agent non rattache a une rotation';
        END IF;
        v_net_kogon := coalesce(k.net, k.brut - k.tare);
        IF v_net_kogon IS NULL THEN
          IF NOT ('donnees_incompletes' = ANY (v_classes)) THEN v_classes := v_classes || 'donnees_incompletes'::text; END IF;
          v_notes := v_notes || text 'Poids absent du releve de l''agent KOGON';
        ELSIF v_net_cbg IS NOT NULL THEN
          v_ecart := v_net_cbg - v_net_kogon;
          v_pct := CASE WHEN v_net_cbg > 0 THEN round(v_ecart / v_net_cbg * 100, 3) END;
          IF NOT public.ecart_dans_tolerance(v_ecart, v_net_cbg, v_tol.tolerance_t, v_tol.tolerance_pct) THEN
            v_classes := v_classes || 'ecart_poids'::text;
            v_notes := v_notes || format('Net CBG %s t, releve KOGON %s t, ecart %s t', v_net_cbg, v_net_kogon, v_ecart);
          ELSIF v_ecart <> 0 THEN
            v_reserve := true;
            v_notes := v_notes || format('Ecart %s t dans la tolerance', v_ecart);
          END IF;
        END IF;
        v_immat_ref := coalesce(k.immatriculation_observee,
          (SELECT ve.registration FROM public.trips t JOIN public.vehicles ve ON ve.id = t.vehicle_id WHERE t.id = v_trip));
        IF l.date_pesee IS NOT NULL AND k.heure_pesee_observee IS NOT NULL
           AND l.date_pesee <> (k.heure_pesee_observee AT TIME ZONE 'Africa/Conakry')::date THEN
          v_reserve := true;
          v_notes := v_notes || format('Date CBG %s, date KOGON %s', l.date_pesee, (k.heure_pesee_observee AT TIME ZONE 'Africa/Conakry')::date);
        END IF;
        IF k.anomalie_signalee THEN
          v_reserve := true;
          v_notes := v_notes || ('Anomalie signalee par l''agent : ' || k.anomalie_texte);
        END IF;
      END IF;
      -- Camion : inconnu de la flotte, ou different de celui de la source KOGON.
      IF l.immatriculation IS NOT NULL THEN
        IF NOT EXISTS (SELECT 1 FROM public.vehicles ve
                        WHERE public.normaliser_immatriculation(ve.registration) = public.normaliser_immatriculation(l.immatriculation)) THEN
          v_classes := v_classes || 'camion_non_reconnu'::text;
          v_notes := v_notes || format('Camion %s inconnu de la flotte', l.immatriculation);
        ELSIF v_immat_ref IS NOT NULL
              AND public.normaliser_immatriculation(v_immat_ref) IS DISTINCT FROM public.normaliser_immatriculation(l.immatriculation) THEN
          v_classes := v_classes || 'camion_non_reconnu'::text;
          v_notes := v_notes || format('Camion CBG %s, camion KOGON %s', l.immatriculation, v_immat_ref);
        END IF;
      END IF;
    END IF;
    IF cardinality(v_classes) = 0 THEN
      v_classes := ARRAY[CASE WHEN v_reserve THEN 'concordant_avec_reserve' ELSE 'concordant' END];
    END IF;
    INSERT INTO public.rapprochements_pesee (passe_id, releve_id, ligne_id, releve_kogon_id, trip_id, trips_candidats, site_id,
      ticket, date_cbg, immatriculation_cbg, net_cbg, heure_kogon, immatriculation_kogon, net_kogon, ecart_t, ecart_pct,
      tolerance_t, tolerance_pct, source_tolerance, classes, detail)
    VALUES (v_passe, r.id, l.id, k.id, v_trip, coalesce(v_trips, '{}'), v_site, l.ticket, l.date_pesee, l.immatriculation, v_net_cbg,
      k.heure_pesee_observee, k.immatriculation_observee, v_net_kogon, v_ecart, v_pct,
      v_tol.tolerance_t, v_tol.tolerance_pct, v_tol.source, v_classes, nullif(array_to_string(v_notes, ' ; '), ''));
  END LOOP;

  -- Releves KOGON de la periode sans ligne CBG de meme ticket.
  FOR k IN SELECT x.* FROM public.releves_kogon_perimetre(r.site_id) x
            WHERE (coalesce(x.heure_pesee_observee, x.saisi_le) AT TIME ZONE 'Africa/Conakry')::date BETWEEN r.periode_debut AND r.periode_fin
              AND NOT EXISTS (SELECT 1 FROM public.releves_cbg_lignes l2
                               WHERE l2.releve_id = r.id AND x.ticket IS NOT NULL AND upper(btrim(l2.ticket)) = upper(btrim(x.ticket)))
              AND NOT (public.releve_kogon_de_fiche(x.client_id) AND EXISTS (
                SELECT 1 FROM public.releves_kogon_perimetre(r.site_id) y
                 WHERE y.id <> x.id AND NOT public.releve_kogon_de_fiche(y.client_id)
                   AND upper(btrim(y.ticket)) = upper(btrim(x.ticket))))
            ORDER BY x.heure_pesee_observee NULLS LAST, x.saisi_le LOOP
    SELECT * INTO v_tol FROM public.tolerance_pesee_applicable(k.site_id);
    v_classes := ARRAY['fiche_sans_ticket'];
    v_notes := ARRAY[CASE WHEN k.ticket IS NULL THEN 'Releve KOGON sans numero de ticket'
                          ELSE format('Ticket %s releve par KOGON, absent du releve CBG', k.ticket) END];
    IF k.trip_id IS NULL THEN v_classes := v_classes || 'rotation_non_retrouvee'::text; END IF;
    IF (coalesce(k.net, k.brut - k.tare) IS NULL AND NOT public.releve_kogon_de_fiche(k.client_id)) OR k.ticket IS NULL THEN v_classes := v_classes || 'donnees_incompletes'::text; END IF;
    INSERT INTO public.rapprochements_pesee (passe_id, releve_id, releve_kogon_id, trip_id, site_id, ticket, heure_kogon,
      immatriculation_kogon, net_kogon, tolerance_t, tolerance_pct, source_tolerance, classes, detail)
    VALUES (v_passe, r.id, k.id, k.trip_id, k.site_id, k.ticket, k.heure_pesee_observee, k.immatriculation_observee,
      coalesce(k.net, k.brut - k.tare), v_tol.tolerance_t, v_tol.tolerance_pct, v_tol.source, v_classes, array_to_string(v_notes, ' ; '));
  END LOOP;

  -- Une anomalie par constat. Un constat deja actif n'est pas recree ; un constat
  -- clos est rouvert (nouvelle anomalie) si les valeurs comparees ont change.
  FOR v_rp, v_c IN SELECT rp.id, c FROM public.rapprochements_pesee rp, unnest(rp.classes) c
                    WHERE rp.passe_id = v_passe AND c <> 'concordant' LOOP
    INSERT INTO public.anomalies_pesee (cle, releve_id, rapprochement_id, ligne_id, releve_kogon_id, trip_id, trips_concernes, site_id,
      categorie, gravite, description, sources, valeurs)
    SELECT x.* FROM (SELECT concat_ws(':', rp.releve_id, coalesce('l' || rp.ligne_id::text, 'k' || rp.releve_kogon_id::text), v_c) AS cle,
      rp.releve_id, rp.id, rp.ligne_id, rp.releve_kogon_id, rp.trip_id,
      ARRAY(SELECT DISTINCT u FROM unnest(array_append(rp.trips_candidats, rp.trip_id)) u WHERE u IS NOT NULL),
      rp.site_id, v_c, public.gravite_anomalie_pesee(v_c),
      coalesce(rp.detail, v_c),
      array_remove(ARRAY[CASE WHEN rp.ligne_id IS NOT NULL THEN 'cbg' END, CASE WHEN rp.releve_kogon_id IS NOT NULL THEN 'kogon' END,
                         CASE WHEN rp.trip_id IS NOT NULL THEN 'rotation' END], NULL),
      jsonb_strip_nulls(jsonb_build_object('ticket', rp.ticket, 'net_cbg', rp.net_cbg, 'net_kogon', rp.net_kogon, 'ecart_t', rp.ecart_t,
        'ecart_pct', rp.ecart_pct, 'tolerance_t', rp.tolerance_t, 'tolerance_pct', rp.tolerance_pct, 'source_tolerance', rp.source_tolerance,
        'immatriculation_cbg', rp.immatriculation_cbg, 'immatriculation_kogon', rp.immatriculation_kogon, 'date_cbg', rp.date_cbg,
        'trips_candidats', CASE WHEN cardinality(rp.trips_candidats) > 0 THEN to_jsonb(rp.trips_candidats) END)) AS valeurs
      FROM public.rapprochements_pesee rp WHERE rp.id = v_rp) x
     WHERE NOT EXISTS (SELECT 1 FROM public.anomalies_pesee a WHERE a.cle = x.cle AND a.statut <> 'cloturee')
       AND NOT EXISTS (SELECT 1 FROM public.anomalies_pesee a WHERE a.cle = x.cle AND a.statut = 'cloturee' AND a.valeurs = x.valeurs);
  END LOOP;
  INSERT INTO public.journal_anomalies_pesee (anomalie_id, action, statut_avant, statut_apres, nouvelle_valeur, auteur)
  SELECT a.id, 'creation', NULL, a.statut, a.valeurs, auth.uid()
    FROM public.anomalies_pesee a
    JOIN public.rapprochements_pesee rp ON rp.id = a.rapprochement_id
   WHERE rp.passe_id = v_passe;

  UPDATE public.releves_cbg SET rapproche_pesees_le = now(),
    statut = CASE WHEN statut = 'importe' THEN 'rapproche' ELSE statut END,
    rapproche_le = coalesce(rapproche_le, now())
   WHERE id = r.id;
  RETURN QUERY SELECT c, count(*)::integer FROM public.rapprochements_pesee rp, unnest(rp.classes) c
                WHERE rp.passe_id = v_passe GROUP BY c ORDER BY c;
END;
$$;

-- actualiser_reconciliation : reprise de 20261130100000 ; D-145 : le releve de
-- l'agent KOGON (FCBG validee) est le tonnage KOGON et peut porter le ticket ;
-- la base reste la valeur CBG (D-096). Le reste est inchange.
CREATE OR REPLACE FUNCTION public.actualiser_reconciliation(p_id uuid)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE r public.reconciliations; n integer;
BEGIN
  IF NOT public.has_module_write('invoices') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la facturation requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO r FROM public.reconciliations WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Reconciliation introuvable' USING ERRCODE = 'P0002'; END IF;
  IF r.statut <> 'ouverte' THEN RAISE EXCEPTION 'Reconciliation cloturee : elle ne change plus' USING ERRCODE = '22023'; END IF;
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.calcul_reconciliation (LIKE public.reconciliation_lignes) ON COMMIT DROP;
  DELETE FROM pg_temp.calcul_reconciliation;
  INSERT INTO pg_temp.calcul_reconciliation (id, reconciliation_id, trip_id, reference, date_voyage, vehicle_id, etat,
    tonnage_charge, tonnage_recu, tonnage_accepte, tonnage_kogon, tonnage_cbg, tonnage_base, ticket, fiche, anomalies,
    ticket_brut, ticket_tare, ticket_document_ref, ticket_rectifie, releve_cbg_ligne_id)
  SELECT gen_random_uuid(), r.id, t.id, t.reference, t.planned_date, t.vehicle_id, t.etat,
    coalesce(t.net_weight, t.load_weight),
    -- Recu : releve officiel CBG s'il est connu ; sinon releve KOGON, signale par sans_releve_cbg
    -- (bloquant) ; releve ambigu : aucun (base absente, non forcable).
    rv.recu, t.accepted_tonnage,
    coalesce(p.net, ag.net), cb.net,
    bs.base,
    coalesce(p.ticket, fr.ticket, ag.ticket, tk.ticket), coalesce(fi.fiche, fr.numero, ag.numero),
    array_remove(ARRAY[
      CASE WHEN coalesce(t.net_weight, t.load_weight, p.net, t.net_weight_reception, cb.net) IS NULL THEN 'sans_pesee' END,
      CASE WHEN bs.base IS NULL THEN 'base_absente' END,
      CASE WHEN coalesce(t.net_weight, t.load_weight) > 0 AND rv.recu IS NOT NULL
        AND abs(rv.recu - coalesce(t.net_weight, t.load_weight)) / coalesce(t.net_weight, t.load_weight) * 100
          > r.tolerance_ecart_pct THEN 'ecart_hors_tolerance' END,
      CASE WHEN p.trip_id IS NULL AND fr.ticket IS NULL THEN 'sans_ticket_cbg' END,
      CASE WHEN p.est_rectifie THEN 'ticket_rectifie' END,
      -- m4 : ticket KOGON ou valeur facturee au-dessus de la capacite du camion.
      CASE WHEN veh.capacity_tonnes > 0 AND (p.net > veh.capacity_tonnes OR bs.base > veh.capacity_tonnes) THEN 'net_superieur_capacite' END,
      CASE WHEN t.etat = 'DISPUTED' THEN 'litige' END,
      CASE WHEN t.etat = 'REJECTED' THEN 'rejet' END,
      CASE WHEN r.base_tonnage = 'accepte' AND t.etat = 'DELIVERED' THEN 'non_accepte' END,
      CASE WHEN coalesce(p.ticket, fr.ticket, tk.ticket) IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.trip_events e2 WHERE e2.donnees ? 'ticket'
          AND upper(btrim(e2.donnees ->> 'ticket')) = upper(btrim(coalesce(p.ticket, fr.ticket, tk.ticket))) AND e2.trip_id <> t.id) THEN 'ticket_double' END,
      CASE WHEN fi.fiche IS NULL AND fr.numero IS NULL AND ag.numero IS NULL THEN 'sans_fiche' END,
      -- D-081 : deux sources. Sans ligne du releve officiel : signale, jamais confondu.
      CASE WHEN (p.trip_id IS NOT NULL OR fr.ticket IS NOT NULL OR ag.ticket IS NOT NULL) AND coalesce(cb.nombre, 0) = 0 THEN 'sans_releve_cbg' END,
      CASE WHEN cb.nombre > 1 THEN 'releve_cbg_ambigu' END,
      CASE WHEN cb.nombre >= 1 AND cb.non_rapproche THEN 'releve_non_rapproche' END,
      CASE WHEN cb.net IS NOT NULL AND coalesce(p.net, ag.net) IS NOT NULL
        AND NOT public.ecart_dans_tolerance(cb.net - coalesce(p.net, ag.net), cb.net, tol.tolerance_t, tol.tolerance_pct) THEN 'ecart_releve_cbg' END,
      CASE WHEN EXISTS (SELECT 1 FROM public.anomalies_pesee ap
                         WHERE (ap.trip_id = t.id OR t.id = ANY (ap.trips_concernes)) AND ap.statut <> 'cloturee') THEN 'anomalie_pesee_ouverte' END
    ], NULL), p.brut, p.tare, p.document_ref, coalesce(p.est_rectifie, false), cb.ligne_id
  FROM public.trips t
  LEFT JOIN public.vehicles veh ON veh.id = t.vehicle_id
  LEFT JOIN public.v_tickets_pesee_cbg_effectifs p ON p.trip_id = t.id
  -- D-138 : numero de ticket note sur une FR validee (aucune pesee KOGON) ;
  -- le poids vient de la ligne du releve officiel CBG de meme ticket.
  LEFT JOIN LATERAL (
    SELECT fl.ticket_cbg AS ticket, fx.numero FROM public.fiches_rotations_lignes fl
      JOIN public.fiches_terrain fx ON fx.id = fl.fiche_id AND fx.etat IN ('validee', 'archivee')
     WHERE fl.trip_id = t.id AND fl.ticket_cbg IS NOT NULL AND public.fiche_ligne_socle(fl.etapes)
     ORDER BY fx.valide_le DESC NULLS LAST, fx.numero LIMIT 1) fr ON true
  -- D-145 : releve de l'agent KOGON en vigueur (FCBG validee) de la rotation,
  -- ou du ticket de la FR validee.
  LEFT JOIN LATERAL (
    SELECT k.ticket, coalesce(k.net, k.brut - k.tare) AS net, fp.numero FROM public.v_releves_terrain_kogon_effectifs k
      JOIN public.v_pesees_agent pa ON pa.releve_kogon_id = k.id OR pa.releve_en_vigueur_id = k.id
      JOIN public.fiches_terrain fp ON fp.id = pa.fiche_id
     WHERE k.trip_id = t.id OR (fr.ticket IS NOT NULL AND upper(btrim(k.ticket)) = upper(btrim(fr.ticket)))
     ORDER BY k.saisi_le DESC LIMIT 1) ag ON true
  -- Ligne(s) du releve officiel CBG portant le meme ticket : une seule valeur retenue,
  -- plusieurs valeurs differentes = ambigu (aucune choisie).
  LEFT JOIN LATERAL (
    SELECT count(DISTINCT coalesce(l.net, l.brut - l.tare))::integer AS nombre,
           CASE WHEN count(DISTINCT coalesce(l.net, l.brut - l.tare)) = 1 THEN min(coalesce(l.net, l.brut - l.tare)) END AS net,
           CASE WHEN count(DISTINCT coalesce(l.net, l.brut - l.tare)) = 1
                THEN (array_agg(l.id ORDER BY rc.importe_le DESC, l.rang))[1] END AS ligne_id,
           coalesce(bool_or(rc.rapproche_pesees_le IS NULL), false) AS non_rapproche
      FROM public.releves_cbg_lignes l JOIN public.releves_cbg rc ON rc.id = l.releve_id AND rc.statut <> 'annule'
     WHERE coalesce(p.ticket, fr.ticket, ag.ticket) IS NOT NULL AND upper(btrim(l.ticket)) = upper(btrim(coalesce(p.ticket, fr.ticket, ag.ticket)))
       AND coalesce(l.net, l.brut - l.tare) > 0 AND coalesce(l.brut, 1) > 0 AND coalesce(l.tare, 0) >= 0) cb ON true
  LEFT JOIN LATERAL (SELECT CASE WHEN cb.nombre > 1 THEN NULL ELSE coalesce(cb.net, p.net, t.net_weight_reception) END AS recu) rv ON true
  LEFT JOIN LATERAL (SELECT CASE r.base_tonnage WHEN 'accepte' THEN t.accepted_tonnage WHEN 'recu' THEN rv.recu
                                ELSE coalesce(t.net_weight, t.load_weight) END AS base) bs ON true
  LEFT JOIN LATERAL (SELECT * FROM public.tolerance_pesee_applicable(t.arrival_site_id)) tol ON true
  LEFT JOIN LATERAL (
    SELECT e.donnees ->> 'ticket' AS ticket FROM public.trip_events e
    WHERE e.trip_id = t.id AND e.etat_apres = 'WEIGHED_IN' AND e.donnees ? 'ticket'
    ORDER BY e.survenu_le DESC LIMIT 1) tk ON true
  LEFT JOIN LATERAL (
    SELECT coalesce(e.donnees ->> 'fiche', substring(e.note FROM 'Fiche ([A-Z]{2}-\d{6}-\d+)')) AS fiche
    FROM public.trip_events e WHERE e.trip_id = t.id AND (e.donnees ? 'fiche' OR e.note LIKE 'Fiche %')
    ORDER BY e.survenu_le LIMIT 1) fi ON true
  WHERE t.planned_date BETWEEN r.periode_debut AND r.periode_fin
    AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED', 'REJECTED')
    AND (r.site_depart_id IS NULL OR t.departure_site_id = r.site_depart_id)
    AND (r.site_arrivee_id IS NULL OR t.arrival_site_id = r.site_arrivee_id);
  DELETE FROM public.reconciliation_lignes l WHERE l.reconciliation_id = r.id
    AND NOT EXISTS (SELECT 1 FROM pg_temp.calcul_reconciliation c WHERE c.trip_id = l.trip_id);
  INSERT INTO public.reconciliation_lignes (reconciliation_id, trip_id, reference, date_voyage, vehicle_id, etat,
    tonnage_charge, tonnage_recu, tonnage_accepte, tonnage_kogon, tonnage_cbg, tonnage_base, ticket, fiche, anomalies,
    ticket_brut, ticket_tare, ticket_document_ref, ticket_rectifie, releve_cbg_ligne_id)
  SELECT reconciliation_id, trip_id, reference, date_voyage, vehicle_id, etat, tonnage_charge, tonnage_recu,
    tonnage_accepte, tonnage_kogon, tonnage_cbg, tonnage_base, ticket, fiche, anomalies,
    ticket_brut, ticket_tare, ticket_document_ref, ticket_rectifie, releve_cbg_ligne_id
  FROM pg_temp.calcul_reconciliation
  ON CONFLICT (reconciliation_id, trip_id) DO UPDATE SET
    reference = EXCLUDED.reference, date_voyage = EXCLUDED.date_voyage, vehicle_id = EXCLUDED.vehicle_id,
    etat = EXCLUDED.etat, tonnage_charge = EXCLUDED.tonnage_charge, tonnage_recu = EXCLUDED.tonnage_recu,
    tonnage_accepte = EXCLUDED.tonnage_accepte, tonnage_kogon = EXCLUDED.tonnage_kogon, tonnage_cbg = EXCLUDED.tonnage_cbg,
    tonnage_base = EXCLUDED.tonnage_base, ticket = EXCLUDED.ticket, fiche = EXCLUDED.fiche, anomalies = EXCLUDED.anomalies,
    ticket_brut = EXCLUDED.ticket_brut, ticket_tare = EXCLUDED.ticket_tare,
    ticket_document_ref = EXCLUDED.ticket_document_ref, ticket_rectifie = EXCLUDED.ticket_rectifie,
    releve_cbg_ligne_id = EXCLUDED.releve_cbg_ligne_id,
    -- Repris de J1 final (20261121160000), etendu (M1) : une decision
    -- « facturable » perimee est invalidee, la ligne repasse a examiner.
    decision = CASE WHEN reconciliation_lignes.decision = 'facturable' AND public.decision_facturable_perimee(reconciliation_lignes.anomalies, EXCLUDED.anomalies, reconciliation_lignes.tonnage_base, EXCLUDED.tonnage_base)
      THEN NULL ELSE reconciliation_lignes.decision END,
    motif_decision = CASE WHEN reconciliation_lignes.decision = 'facturable' AND public.decision_facturable_perimee(reconciliation_lignes.anomalies, EXCLUDED.anomalies, reconciliation_lignes.tonnage_base, EXCLUDED.tonnage_base)
      THEN NULL ELSE reconciliation_lignes.motif_decision END,
    decide_par = CASE WHEN reconciliation_lignes.decision = 'facturable' AND public.decision_facturable_perimee(reconciliation_lignes.anomalies, EXCLUDED.anomalies, reconciliation_lignes.tonnage_base, EXCLUDED.tonnage_base)
      THEN NULL ELSE reconciliation_lignes.decide_par END,
    decide_le = CASE WHEN reconciliation_lignes.decision = 'facturable' AND public.decision_facturable_perimee(reconciliation_lignes.anomalies, EXCLUDED.anomalies, reconciliation_lignes.tonnage_base, EXCLUDED.tonnage_base)
      THEN NULL ELSE reconciliation_lignes.decide_le END;
  SELECT count(*) INTO n FROM public.reconciliation_lignes WHERE reconciliation_id = r.id;
  UPDATE public.reconciliations SET actualisee_le = now() WHERE id = r.id;
  RETURN n;
END;
$$;
