/*
  # Moteur generique des fiches (D-170 ; socle D-138, catalogue D-144)

  Migration additive et idempotente. Les fonctions reprises le sont depuis
  leur DERNIERE definition (fichier cite en tete de chaque bloc) ; seul le
  point indique change.

  Constat : chaque fiche pilote (FR, FC, FRET, FCBG) redefinit
  controler_fiche, valider_fiche et fiche_feuille ; les 21 fiches restantes ne
  peuvent donc pas etre construites en parallele. Et l'ancien chemin
  saisir_ligne_fiche (D-105, D-134) appliquait l'effet metier DES LA SAISIE
  d'une ligne, contrairement a la regle du proprietaire (D-138 : rien ne
  compte avant la validation par une autre personne).

  1. Registre fiches_types_generiques : pour un type de fiche, la fonction
     qui applique UNE ligne a la validation (fonction metier existante,
     appelee avec ses gardes) et, au besoin, la fonction de controle propre
     au type. Ecrit par les migrations seulement.
  2. fiches_lignes_generiques : lignes saisies au gabarit, telles que lues
     sur le papier, conservees ; jamais supprimees ; corrigees avec motif ;
     figees une fois appliquees.
  3. saisir_fiche_generique : en un appel, comme les pilotes (retour de la
     feuille, en-tete, lignes, fin de saisie, soumission, controle).
  4. saisir_ligne_fiche (reprise de 20261129130000, meme signature, utilisee
     par la synchronisation mobile D-103) : range la ligne, n'applique plus
     rien ; l'effet metier a lieu a la validation.
  5. controler_fiche, valider_fiche, fiche_feuille (reprises de
     20261201150000) : une seule branche generique, qui aiguille par le
     registre. Les branches FR, FC, FRET, FCBG sont inchangees.
  6. Les quinze types deja relies a une fonction metier (D-134) sont inscrits
     au registre avec la meme correspondance qu'avant, plus FEV (evenement,
     D-144) ; leur effet est desormais differe a la validation.
*/

-- =====================================================================
-- 1. Registre des types au moteur generique
-- =====================================================================
CREATE TABLE IF NOT EXISTS public.fiches_types_generiques (
  type text PRIMARY KEY,
  fonction_ligne text NOT NULL CHECK (fonction_ligne ~ '^public\.[a-z0-9_]+$'),
  fonction_ecarts text CHECK (fonction_ecarts IS NULL OR fonction_ecarts ~ '^public\.[a-z0-9_]+$'),
  objet_type text,
  libelle_ligne text NOT NULL DEFAULT 'ligne',
  actif boolean NOT NULL DEFAULT true,
  note text
);
ALTER TABLE public.fiches_types_generiques ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS fiches_types_generiques_lecture ON public.fiches_types_generiques;
CREATE POLICY fiches_types_generiques_lecture ON public.fiches_types_generiques FOR SELECT TO authenticated USING (true);
REVOKE INSERT, UPDATE, DELETE ON public.fiches_types_generiques FROM anon, authenticated;
GRANT SELECT ON public.fiches_types_generiques TO authenticated;

CREATE OR REPLACE FUNCTION public.fiche_est_generique(p_type text)
RETURNS boolean LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.fiches_types_generiques t WHERE t.type = p_type AND t.actif);
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_est_generique(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fiche_est_generique(text) TO authenticated, service_role;

-- =====================================================================
-- 2. Lignes saisies au gabarit
-- =====================================================================
CREATE TABLE IF NOT EXISTS public.fiches_lignes_generiques (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  fiche_id uuid NOT NULL REFERENCES public.fiches_terrain(id),
  rang integer NOT NULL CHECK (rang > 0),
  donnees jsonb NOT NULL CHECK (jsonb_typeof(donnees) = 'object'),
  objet_type text,
  objet_id uuid,
  appliquee_le timestamptz,
  appliquee_par uuid REFERENCES auth.users(id),
  saisi_par uuid REFERENCES auth.users(id) DEFAULT auth.uid(),
  saisi_le timestamptz NOT NULL DEFAULT now(),
  modifie_par uuid REFERENCES auth.users(id),
  modifie_le timestamptz,
  UNIQUE (fiche_id, rang)
);
CREATE INDEX IF NOT EXISTS fiches_lignes_generiques_objet ON public.fiches_lignes_generiques (objet_type, objet_id);
ALTER TABLE public.fiches_lignes_generiques ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS fiches_lignes_generiques_lecture ON public.fiches_lignes_generiques;
CREATE POLICY fiches_lignes_generiques_lecture ON public.fiches_lignes_generiques FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.fiches_terrain f
                  WHERE f.id = fiche_id
                    AND (public.is_admin() OR (public.has_module_view(public.fiche_module(f.type)) AND public.site_permis(f.site_id)))));
REVOKE INSERT, UPDATE, DELETE ON public.fiches_lignes_generiques FROM anon, authenticated;
GRANT SELECT ON public.fiches_lignes_generiques TO authenticated;

-- Aucune suppression ; une ligne appliquee est figee.
CREATE OR REPLACE FUNCTION public.garde_fiches_lignes_generiques()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Une ligne de fiche ne se supprime pas : la corriger avec un motif' USING ERRCODE = '42501';
  END IF;
  IF OLD.appliquee_le IS NOT NULL AND (to_jsonb(NEW) - ARRAY['objet_id', 'objet_type']) IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['objet_id', 'objet_type']) THEN
    RAISE EXCEPTION 'Ligne % deja appliquee : figee', OLD.rang USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.garde_fiches_lignes_generiques() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS garde_fiches_lignes_generiques ON public.fiches_lignes_generiques;
CREATE TRIGGER garde_fiches_lignes_generiques BEFORE UPDATE OR DELETE ON public.fiches_lignes_generiques
  FOR EACH ROW EXECUTE FUNCTION public.garde_fiches_lignes_generiques();

-- =====================================================================
-- 3. Lecture des valeurs d'une ligne (aides communes aux fonctions de ligne)
-- =====================================================================
-- Nombre lu sur la feuille (virgule decimale admise) ; NULL si vide ;
-- erreur si illisible.
CREATE OR REPLACE FUNCTION public.fiche_val_num(p_ligne jsonb, p_cle text)
RETURNS numeric LANGUAGE plpgsql IMMUTABLE SET search_path = '' AS $$
DECLARE v text := nullif(btrim(coalesce(p_ligne ->> p_cle, '')), '');
BEGIN
  IF v IS NULL THEN RETURN NULL; END IF;
  IF replace(v, ' ', '') !~ '^-?\d+([.,]\d+)?$' THEN
    RAISE EXCEPTION 'Valeur « % » illisible pour %', v, p_cle USING ERRCODE = '22023';
  END IF;
  RETURN replace(replace(v, ' ', ''), ',', '.')::numeric;
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_val_texte(p_ligne jsonb, p_cle text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT nullif(btrim(coalesce(p_ligne ->> p_cle, '')), '');
$$;

CREATE OR REPLACE FUNCTION public.fiche_val_bool(p_ligne jsonb, p_cle text)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE lower(btrim(coalesce(p_ligne ->> p_cle, '')))
    WHEN 'true' THEN true WHEN 'oui' THEN true WHEN '1' THEN true WHEN 'x' THEN true
    WHEN 'false' THEN false WHEN 'non' THEN false WHEN '0' THEN false END;
$$;

-- Instant : horodatage complet, ou heure « HH:MI » rapportee au jour de la
-- fiche (heure du site, Africa/Conakry = UTC). NULL si vide.
CREATE OR REPLACE FUNCTION public.fiche_val_instant(p_date date, p_ligne jsonb, p_cle text)
RETURNS timestamptz LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE v text := nullif(btrim(coalesce(p_ligne ->> p_cle, '')), '');
BEGIN
  IF v IS NULL THEN RETURN NULL; END IF;
  IF v ~ '^\d{1,2}[:hH]\d{2}$' THEN
    RETURN (p_date + replace(replace(v, 'h', ':'), 'H', ':')::time) AT TIME ZONE 'UTC';
  END IF;
  RETURN v::timestamptz;
EXCEPTION WHEN others THEN
  RAISE EXCEPTION 'Heure « % » illisible pour %', v, p_cle USING ERRCODE = '22023';
END;
$$;

-- Engin de la ligne : identifiant, sinon immatriculation lue sur la feuille,
-- sinon engin de la fiche. Inconnu : erreur (rien n'est cree a sa place).
CREATE OR REPLACE FUNCTION public.fiche_val_engin(p_fiche public.fiches_terrain, p_ligne jsonb, p_cle text DEFAULT 'engin')
RETURNS uuid LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE v_id uuid; v text := nullif(btrim(coalesce(p_ligne ->> p_cle, '')), '');
BEGIN
  IF nullif(p_ligne ->> 'vehicle_id', '') IS NOT NULL THEN
    SELECT id INTO v_id FROM public.vehicles WHERE id = (p_ligne ->> 'vehicle_id')::uuid;
  ELSIF v IS NOT NULL THEN
    SELECT ve.id INTO v_id FROM public.vehicles ve
     WHERE public.normaliser_immatriculation(ve.registration) = public.normaliser_immatriculation(v)
     ORDER BY (ve.site_id = p_fiche.site_id) DESC NULLS LAST, ve.registration LIMIT 1;
  ELSE
    v_id := p_fiche.vehicle_id;
  END IF;
  IF v_id IS NULL AND (v IS NOT NULL OR nullif(p_ligne ->> 'vehicle_id', '') IS NOT NULL) THEN
    RAISE EXCEPTION 'Engin « % » inconnu de SIGTB', coalesce(v, p_ligne ->> 'vehicle_id') USING ERRCODE = '22023';
  END IF;
  RETURN v_id;
END;
$$;

-- Chauffeur : identifiant, sinon nom lu (reconnu s'il est unique), sinon
-- chauffeur de la fiche. Nom non reconnu : NULL (le nom reste sur la ligne).
CREATE OR REPLACE FUNCTION public.fiche_val_chauffeur(p_fiche public.fiches_terrain, p_ligne jsonb, p_cle text DEFAULT 'chauffeur')
RETURNS uuid LANGUAGE plpgsql STABLE SET search_path = '' AS $$
DECLARE v_id uuid; v text := nullif(btrim(coalesce(p_ligne ->> p_cle, '')), '');
BEGIN
  IF nullif(p_ligne ->> 'driver_id', '') IS NOT NULL THEN
    RETURN (p_ligne ->> 'driver_id')::uuid;
  END IF;
  IF v IS NULL THEN RETURN p_fiche.driver_id; END IF;
  SELECT min(d.id::text)::uuid INTO v_id FROM public.drivers d WHERE lower(btrim(d.name)) = lower(v) HAVING count(*) = 1;
  RETURN v_id;
END;
$$;

DO $$
DECLARE fn text;
BEGIN
  FOREACH fn IN ARRAY ARRAY['fiche_val_num(jsonb, text)', 'fiche_val_texte(jsonb, text)', 'fiche_val_bool(jsonb, text)',
    'fiche_val_instant(date, jsonb, text)', 'fiche_val_engin(public.fiches_terrain, jsonb, text)',
    'fiche_val_chauffeur(public.fiches_terrain, jsonb, text)'] LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%s FROM PUBLIC, anon', fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO authenticated, service_role', fn);
  END LOOP;
END $$;

-- =====================================================================
-- 4. Saisie au gabarit, en un appel (geste 3)
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fiche_ranger_ligne_generique(
  p_fiche public.fiches_terrain, p_rang integer, p_donnees jsonb, p_motif text
) RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE l public.fiches_lignes_generiques; v_id uuid;
BEGIN
  SELECT * INTO l FROM public.fiches_lignes_generiques WHERE fiche_id = p_fiche.id AND rang = p_rang FOR UPDATE;
  IF l.id IS NULL THEN
    INSERT INTO public.fiches_lignes_generiques (fiche_id, rang, donnees, saisi_par)
    VALUES (p_fiche.id, p_rang, p_donnees, auth.uid()) RETURNING id INTO v_id;
    RETURN v_id;
  END IF;
  IF l.donnees = p_donnees THEN
    RETURN l.id;
  END IF;
  IF l.appliquee_le IS NOT NULL THEN
    RAISE EXCEPTION 'Ligne % deja appliquee : figee', p_rang USING ERRCODE = '22023';
  END IF;
  IF nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Ligne % deja saisie : motif de correction obligatoire', p_rang USING ERRCODE = '22023';
  END IF;
  UPDATE public.fiches_lignes_generiques SET donnees = p_donnees, modifie_par = auth.uid(), modifie_le = now() WHERE id = l.id;
  PERFORM public.fiche_journaliser(p_fiche.id, 'correction', NULL, p_motif,
    jsonb_build_object('rang', p_rang, 'avant', l.donnees));
  RETURN l.id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_ranger_ligne_generique(public.fiches_terrain, integer, jsonb, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.saisir_fiche_generique(
  p_fiche_id uuid, p_entete jsonb, p_lignes jsonb, p_observations text DEFAULT NULL, p_motif text DEFAULT NULL,
  p_version integer DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain := public.fiche_verrou(p_fiche_id, NULL, p_version);
  g jsonb := public.fiche_gabarit(f.type);
  x jsonb; v_rang integer; v_rangs integer[] := '{}'; v_ecarts integer;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
  v_entete jsonb := coalesce(p_entete, '{}'::jsonb);
BEGIN
  IF NOT public.fiche_est_generique(f.type) THEN
    RAISE EXCEPTION 'Fiche % : type % non saisi au moteur generique (utiliser la saisie de son module)', f.numero, f.type
      USING ERRCODE = '22023';
  END IF;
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
  IF jsonb_typeof(v_entete) <> 'object' THEN
    RAISE EXCEPTION 'En-tete attendu sous forme d''objet' USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(p_lignes) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Lignes attendues sous forme de liste' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_lignes) = 0 THEN
    RAISE EXCEPTION 'Au moins une ligne a saisir (recopier la feuille)' USING ERRCODE = '22023';
  END IF;
  IF f.etat = 'a_corriger' AND v_motif IS NULL THEN
    RAISE EXCEPTION 'Fiche % renvoyee a corriger : motif de la correction obligatoire', f.numero USING ERRCODE = '22023';
  END IF;
  -- La saisie vaut retour de la feuille.
  IF f.etat IN ('preparee', 'imprimee', 'a_remettre', 'remise_agent', 'en_utilisation') THEN
    PERFORM public.suivre_fiche(p_fiche_id, 'retournee', NULL, now());
  END IF;
  PERFORM public.fiche_marquer_saisie(p_fiche_id, 'saisie_fiche_generique',
    jsonb_build_object('lignes', jsonb_array_length(p_lignes), 'modele', g ->> 'code', 'modele_version', (g ->> 'version')::integer));
  IF v_entete IS DISTINCT FROM coalesce(f.contenu -> 'entete', '{}'::jsonb) THEN
    UPDATE public.fiches_terrain SET contenu = coalesce(contenu, '{}'::jsonb)
      || jsonb_build_object('entete', v_entete, 'gabarit', g ->> 'code', 'gabarit_version', (g ->> 'version')::integer)
     WHERE id = p_fiche_id;
  END IF;
  FOR x IN SELECT e FROM jsonb_array_elements(p_lignes) AS q(e) LOOP
    IF jsonb_typeof(x) <> 'object' THEN
      RAISE EXCEPTION 'Ligne attendue sous forme d''objet' USING ERRCODE = '22023';
    END IF;
    IF coalesce(x ->> 'rang', '') !~ '^\d+$' OR (x ->> 'rang')::integer <= 0 THEN
      RAISE EXCEPTION 'Numero de ligne entier positif requis' USING ERRCODE = '22023';
    END IF;
    v_rang := (x ->> 'rang')::integer;
    IF v_rang = ANY (v_rangs) THEN
      RAISE EXCEPTION 'Ligne % en double sur la saisie', v_rang USING ERRCODE = '22023';
    END IF;
    v_rangs := v_rangs || v_rang;
    PERFORM public.fiche_ranger_ligne_generique(f, v_rang, x - 'rang', v_motif);
  END LOOP;
  IF EXISTS (SELECT 1 FROM public.fiches_lignes_generiques y WHERE y.fiche_id = p_fiche_id AND y.rang <> ALL (v_rangs)) THEN
    RAISE EXCEPTION 'Une ligne deja saisie manque a la saisie : la corriger, elle ne se supprime pas' USING ERRCODE = '22023';
  END IF;
  PERFORM public.terminer_saisie_fiche(p_fiche_id, p_observations);
  PERFORM public.soumettre_fiche_controle(p_fiche_id, NULL);
  v_ecarts := public.controler_fiche(p_fiche_id);
  RETURN jsonb_build_object('fiche_id', p_fiche_id, 'numero', f.numero, 'etat_visible', 'saisie', 'ecarts', v_ecarts,
    'lignes', cardinality(v_rangs));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.saisir_fiche_generique(uuid, jsonb, jsonb, text, text, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.saisir_fiche_generique(uuid, jsonb, jsonb, text, text, integer) TO authenticated;

-- saisir_ligne_fiche : reprise de 20261129130000 (meme signature, liste
-- blanche de la synchronisation mobile D-103). La ligne est rangee ; plus
-- aucun effet metier a la saisie : il a lieu a la validation.
CREATE OR REPLACE FUNCTION public.saisir_ligne_fiche(
  p_fiche_id uuid, p_rang integer, p_ligne jsonb, p_motif_correction text DEFAULT NULL
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE f public.fiches_terrain; v_id uuid;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Fiche introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF f.etat NOT IN ('preparee', 'imprimee', 'remise_agent', 'en_utilisation', 'retournee', 'a_saisir', 'saisie_en_cours', 'a_corriger') THEN
    RAISE EXCEPTION 'Fiche % a l''etat % : non saisissable', f.numero, f.etat USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_module_write(public.fiche_module(f.type)) THEN
    RAISE EXCEPTION 'Droit d''ecriture requis pour ce type de fiche' USING ERRCODE = '42501';
  END IF;
  IF NOT public.site_permis(f.site_id) THEN
    RAISE EXCEPTION 'Hors perimetre : site de la fiche non autorise' USING ERRCODE = '42501';
  END IF;
  IF NOT public.fiche_est_generique(f.type) THEN
    RAISE EXCEPTION 'Saisie non prevue pour le type % : utiliser la fonction dediee', f.type USING ERRCODE = '22023';
  END IF;
  IF p_rang IS NULL OR p_rang <= 0 THEN
    RAISE EXCEPTION 'Numero de ligne entier positif requis' USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(p_ligne) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'Ligne attendue sous forme d''objet' USING ERRCODE = '22023';
  END IF;
  IF f.etat = 'a_corriger' AND nullif(btrim(coalesce(p_motif_correction, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Fiche % renvoyee a corriger : motif de la correction obligatoire', f.numero USING ERRCODE = '22023';
  END IF;
  PERFORM public.fiche_marquer_saisie(p_fiche_id, 'saisie_ligne', jsonb_build_object('rang', p_rang));
  v_id := public.fiche_ranger_ligne_generique(f, p_rang, p_ligne - 'rang', p_motif_correction);
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.saisir_ligne_fiche(uuid, integer, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.saisir_ligne_fiche(uuid, integer, jsonb, text) TO authenticated, service_role;

-- =====================================================================
-- 5. Controle et application generiques
-- =====================================================================
-- Ecarts communs (ecrits dans pg_temp.ecarts_fiche, cree par controler_fiche),
-- puis ecarts propres au type. Rien n'est corrige.
CREATE OR REPLACE FUNCTION public.fiche_generique_ecarts(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; t public.fiches_types_generiques; g jsonb; l public.fiches_lignes_generiques;
  v_obl text[]; k text; v_engin text;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  SELECT * INTO t FROM public.fiches_types_generiques WHERE type = f.type;
  g := public.fiche_gabarit(f.type);
  IF NOT EXISTS (SELECT 1 FROM public.fiches_lignes_generiques WHERE fiche_id = f.id) THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('fiche_vide', 'alerte', 'Aucune ligne saisie', f.numero, NULL, NULL);
  END IF;
  -- Champs obligatoires du gabarit (grille et formulaire).
  SELECT coalesce(array_agg(DISTINCT c ->> 'cle'), '{}') INTO v_obl
    FROM jsonb_array_elements(coalesce(g -> 'sections', '[]'::jsonb)) s,
         jsonb_array_elements(coalesce(s -> 'colonnes', '[]'::jsonb) || coalesce(CASE WHEN s ->> 'type' = 'formulaire' THEN s -> 'champs' END, '[]'::jsonb)) c
   WHERE jsonb_typeof(c) = 'object' AND coalesce((c ->> 'obligatoire')::boolean, false) AND c ? 'cle';
  FOR l IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    FOREACH k IN ARRAY v_obl LOOP
      IF nullif(btrim(coalesce(l.donnees ->> k, '')), '') IS NULL THEN
        INSERT INTO pg_temp.ecarts_fiche VALUES ('champ_obligatoire', 'alerte', 'Champ obligatoire non rempli : ' || k,
          t.libelle_ligne || ' ' || l.rang, NULL, NULL);
      END IF;
    END LOOP;
    v_engin := nullif(btrim(coalesce(l.donnees ->> 'engin', '')), '');
    IF v_engin IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.vehicles ve
         WHERE public.normaliser_immatriculation(ve.registration) = public.normaliser_immatriculation(v_engin)) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('engin_inconnu', 'alerte', 'Engin inconnu de SIGTB : la validation sera refusee',
        t.libelle_ligne || ' ' || l.rang, NULL, v_engin);
    END IF;
  END LOOP;
  IF t.fonction_ecarts IS NOT NULL THEN
    EXECUTE format('SELECT %s($1)', t.fonction_ecarts) USING f.id;
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_generique_ecarts(uuid) FROM PUBLIC, anon, authenticated;

-- Application a la validation : chaque ligne passe par la fonction metier du
-- type (avec ses gardes et son journal), dans la transaction de la
-- validation ; une ligne refusee fait echouer toute la validation.
CREATE OR REPLACE FUNCTION public.fiche_appliquer_generique(p_fiche_id uuid)
RETURNS integer LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; t public.fiches_types_generiques; l public.fiches_lignes_generiques; v_id uuid; n integer := 0;
  v_etat text; v_msg text;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  SELECT * INTO t FROM public.fiches_types_generiques WHERE type = f.type AND actif;
  IF t.type IS NULL THEN
    RETURN 0;
  END IF;
  FOR l IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id AND appliquee_le IS NULL ORDER BY rang FOR UPDATE LOOP
    BEGIN
      EXECUTE format('SELECT %s($1, $2)', t.fonction_ligne) INTO v_id USING f, l.donnees;
    EXCEPTION WHEN others THEN
      GET STACKED DIAGNOSTICS v_etat = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
      RAISE EXCEPTION 'Fiche %, % % : %', f.numero, t.libelle_ligne, l.rang, v_msg USING ERRCODE = v_etat;
    END;
    UPDATE public.fiches_lignes_generiques
       SET objet_id = v_id, objet_type = t.objet_type, appliquee_le = now(), appliquee_par = auth.uid()
     WHERE id = l.id;
    n := n + 1;
  END LOOP;
  RETURN n;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_appliquer_generique(uuid) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 6. Fonctions de ligne des types deja relies (D-134), memes correspondances
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fiche_ligne_immobilisation(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RETURN public.declarer_immobilisation(public.fiche_val_engin(p_fiche, l),
    coalesce(public.fiche_val_instant(p_fiche.date_fiche, l, 'debut'), public.fiche_val_instant(p_fiche.date_fiche, l, 'heure')),
    l ->> 'cause', l ->> 'imputation', coalesce(public.fiche_val_texte(l, 'description'), 'Fiche ' || p_fiche.numero),
    l ->> 'reference_loueur');
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ligne_intervention_loueur(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RETURN public.demander_intervention_loueur((l ->> 'immobilisation_id')::uuid,
    coalesce(public.fiche_val_instant(p_fiche.date_fiche, l, 'quand'), now()), coalesce(public.fiche_val_texte(l, 'canal'), 'telephone'),
    l ->> 'description', l ->> 'reference', public.fiche_val_num(l, 'delai_contractuel_heures'));
END;
$$;

-- Accident (FACC) et evenement (FEV, categories securite, incident,
-- environnement, observation) : un incident HSE par ligne (D-054).
CREATE OR REPLACE FUNCTION public.fiche_ligne_incident(p_fiche public.fiches_terrain, l jsonb, p_type text)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RETURN public.declarer_incident(p_type, (l ->> 'gravite')::public.incident_severity, l ->> 'description',
    coalesce(public.fiche_val_instant(p_fiche.date_fiche, l, 'survenu_le'), public.fiche_val_instant(p_fiche.date_fiche, l, 'heure')),
    public.fiche_val_engin(p_fiche, l), public.fiche_val_chauffeur(p_fiche, l), NULL, p_fiche.site_id, l ->> 'lieu');
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ligne_accident(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE sql SET search_path = '' AS $$
  SELECT public.fiche_ligne_incident(p_fiche, l, 'accident');
$$;

CREATE OR REPLACE FUNCTION public.fiche_ligne_evenement(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v_cat text := lower(coalesce(public.fiche_val_texte(l, 'categorie'), ''));
BEGIN
  IF v_cat NOT IN ('securite', 'incident', 'environnement', 'observation') THEN
    RAISE EXCEPTION 'Categorie requise : securite, incident, environnement ou observation' USING ERRCODE = '22023';
  END IF;
  RETURN public.fiche_ligne_incident(p_fiche, l,
    CASE v_cat WHEN 'securite' THEN 'securite' WHEN 'incident' THEN 'materiel' WHEN 'environnement' THEN 'environnement' ELSE 'autre' END);
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ligne_controle_avant_depart(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RETURN public.enregistrer_controle_depart(public.fiche_val_engin(p_fiche, l), coalesce(l -> 'points', '[]'::jsonb),
    public.fiche_val_chauffeur(p_fiche, l), (l ->> 'trip_id')::uuid,
    coalesce(public.fiche_val_instant(p_fiche.date_fiche, l, 'date'), public.fiche_val_instant(p_fiche.date_fiche, l, 'heure'),
             p_fiche.date_fiche::timestamptz),
    public.fiche_val_num(l, 'km'), coalesce(public.fiche_val_texte(l, 'note'), 'Fiche ' || p_fiche.numero));
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ligne_livraison_carburant(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RETURN public.enregistrer_livraison_cbg(l ->> 'reference', coalesce((l ->> 'date')::date, p_fiche.date_fiche), p_fiche.site_id,
    public.fiche_val_num(l, 'volume_litres'), public.fiche_val_num(l, 'prix_litre'), l ->> 'document_ref', l ->> 'note');
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ligne_cloture_poste(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v_poste uuid := coalesce((l ->> 'poste_id')::uuid, p_fiche.poste_id);
BEGIN
  PERFORM public.cloturer_poste(v_poste, l ->> 'consignes_sortie', l ->> 'rapport');
  RETURN v_poste;
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ligne_demande_approvisionnement(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v_id uuid;
BEGIN
  v_id := public.enregistrer_bon_commande((l ->> 'fournisseur_id')::uuid, (l ->> 'depot_id')::uuid,
    coalesce(l -> 'lignes', '[]'::jsonb), NULL, (l ->> 'livraison_prevue')::date, coalesce((l ->> 'taxes')::bigint, 0), l ->> 'note');
  PERFORM public.soumettre_bon_commande(v_id);
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ligne_inventaire(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF l ? 'stockage_id' THEN
    RETURN public.saisir_inventaire_carburant((l ->> 'stockage_id')::uuid,
      coalesce(public.fiche_val_instant(p_fiche.date_fiche, l, 'date'), p_fiche.date_fiche::timestamptz),
      public.fiche_val_num(l, 'volume_mesure'), coalesce(public.fiche_val_texte(l, 'methode'), 'jauge'), l ->> 'note');
  END IF;
  PERFORM public.inventorier_stock((l ->> 'article_id')::uuid, (l ->> 'depot_id')::uuid,
    public.fiche_val_num(l, 'quantite_comptee')::integer, l ->> 'motif');
  RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ligne_releve_kilometrique(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RETURN public.saisir_releve_compteur(public.fiche_val_engin(p_fiche, l), (l ->> 'trip_id')::uuid,
    coalesce(public.fiche_val_texte(l, 'moment'), 'autre'), public.fiche_val_num(l, 'valeur'),
    coalesce(public.fiche_val_instant(p_fiche.date_fiche, l, 'quand'), public.fiche_val_instant(p_fiche.date_fiche, l, 'heure'),
             p_fiche.date_fiche::timestamptz),
    coalesce(public.fiche_val_texte(l, 'source'), 'fiche'), coalesce(public.fiche_val_texte(l, 'reference'), p_fiche.numero));
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ligne_intervention_pneumatique(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RETURN public.inspecter_pneu_detail((l ->> 'tire_id')::uuid,
    coalesce(public.fiche_val_instant(p_fiche.date_fiche, l, 'inspecte_le'), p_fiche.date_fiche::timestamptz),
    coalesce(public.fiche_val_texte(l, 'nature'), 'controle'), coalesce(l -> 'mesures', '{}'::jsonb),
    public.fiche_val_num(l, 'pression_bar'), public.fiche_val_num(l, 'temperature_c'), coalesce(l -> 'constats', '[]'::jsonb),
    l ->> 'recommandation', public.fiche_val_num(l, 'km'), l ->> 'note', coalesce(l ->> 'cle_client', p_fiche.numero || '-' || coalesce(l ->> 'tire_id', '')));
END;
$$;

-- Entree, sortie et transfert de magasin (registre D-044).
CREATE OR REPLACE FUNCTION public.fiche_ligne_mouvement_magasin(p_fiche public.fiches_terrain, l jsonb, p_sens text)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RETURN public.mouvement_stock((l ->> 'article_id')::uuid, p_sens, public.fiche_val_num(l, 'quantite')::integer,
    CASE p_sens WHEN 'entree' THEN NULL WHEN 'sortie' THEN (l ->> 'depot_id')::uuid ELSE (l ->> 'depot_source')::uuid END,
    CASE p_sens WHEN 'entree' THEN (l ->> 'depot_id')::uuid WHEN 'sortie' THEN NULL ELSE (l ->> 'depot_destination')::uuid END,
    coalesce(public.fiche_val_instant(p_fiche.date_fiche, l, 'date'), p_fiche.date_fiche::timestamptz),
    public.fiche_val_num(l, 'prix_unitaire')::bigint, coalesce(l ->> 'reference', p_fiche.numero),
    CASE WHEN nullif(l ->> 'engin', '') IS NOT NULL OR nullif(l ->> 'vehicle_id', '') IS NOT NULL THEN public.fiche_val_engin(p_fiche, l) END,
    NULL, l ->> 'note', coalesce(l -> 'lots', '[]'::jsonb), NULL);
END;
$$;

CREATE OR REPLACE FUNCTION public.fiche_ligne_entree_magasin(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE sql SET search_path = '' AS $$ SELECT public.fiche_ligne_mouvement_magasin(p_fiche, l, 'entree'); $$;
CREATE OR REPLACE FUNCTION public.fiche_ligne_sortie_magasin(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE sql SET search_path = '' AS $$ SELECT public.fiche_ligne_mouvement_magasin(p_fiche, l, 'sortie'); $$;
CREATE OR REPLACE FUNCTION public.fiche_ligne_transfert_magasin(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE sql SET search_path = '' AS $$ SELECT public.fiche_ligne_mouvement_magasin(p_fiche, l, 'transfert'); $$;

-- Les fonctions de ligne ne s'appellent qu'a la validation (valider_fiche).
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT p.oid::regprocedure AS sig FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public' AND p.proname LIKE 'fiche\_ligne\_%' LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon, authenticated', r.sig);
  END LOOP;
END $$;

INSERT INTO public.fiches_types_generiques (type, fonction_ligne, objet_type, libelle_ligne, note) VALUES
  ('immobilisation', 'public.fiche_ligne_immobilisation', 'immobilisation', 'immobilisation', 'FIMM, declarer_immobilisation'),
  ('intervention_loueur', 'public.fiche_ligne_intervention_loueur', 'intervention_loueur', 'demande', 'FM, demander_intervention_loueur'),
  ('accident', 'public.fiche_ligne_accident', 'incident', 'accident', 'FACC, declarer_incident'),
  ('evenement', 'public.fiche_ligne_evenement', 'incident', 'evenement', 'FEV, declarer_incident (D-144)'),
  ('controle_avant_depart', 'public.fiche_ligne_controle_avant_depart', 'controle_depart', 'controle', 'FAV, enregistrer_controle_depart'),
  ('livraison_carburant', 'public.fiche_ligne_livraison_carburant', 'livraison_cbg', 'livraison', 'FCL, enregistrer_livraison_cbg'),
  ('cloture_poste', 'public.fiche_ligne_cloture_poste', 'poste', 'cloture', 'FCS, cloturer_poste'),
  ('demande_approvisionnement', 'public.fiche_ligne_demande_approvisionnement', 'bon_commande', 'demande', 'FDEM, enregistrer_bon_commande'),
  ('inventaire', 'public.fiche_ligne_inventaire', NULL, 'article', 'FINV, saisir_inventaire_carburant ou inventorier_stock'),
  ('releve_kilometrique', 'public.fiche_ligne_releve_kilometrique', 'releve_compteur', 'releve', 'FKM, saisir_releve_compteur'),
  ('intervention_pneumatique', 'public.fiche_ligne_intervention_pneumatique', 'inspection_pneu', 'pneu', 'FPN, inspecter_pneu_detail'),
  ('entree_magasin', 'public.fiche_ligne_entree_magasin', 'mouvement_stock', 'article', 'FRE, mouvement_stock entree'),
  ('sortie_magasin', 'public.fiche_ligne_sortie_magasin', 'mouvement_stock', 'article', 'FST, mouvement_stock sortie'),
  ('transfert_magasin', 'public.fiche_ligne_transfert_magasin', 'mouvement_stock', 'article', 'FTR, mouvement_stock transfert')
ON CONFLICT (type) DO NOTHING;

-- =====================================================================
-- 7. Aiguillage dans les fonctions du cycle
-- =====================================================================
-- controler_fiche : reprise de 20261201150000 ; branche generique (D-170).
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

  ELSIF public.fiche_est_generique(f.type) THEN
    -- D-170 : moteur generique : ecarts communs (champs obligatoires du
    -- gabarit, engin inconnu) puis ecarts propres au type ; rien n'est corrige.
    PERFORM public.fiche_generique_ecarts(f.id);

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

-- valider_fiche : reprise de 20261201150000 ; application generique (D-170).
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
  v_remise text; v_releves integer; v_generiques integer := 0;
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
  -- D-170 : moteur generique : chaque ligne appliquee par la fonction metier
  -- du type, a la validation seulement.
  IF public.fiche_est_generique(f.type) THEN
    v_generiques := public.fiche_appliquer_generique(f.id);
  END IF;
  UPDATE public.fiches_terrain SET valide_par = auth.uid(), valide_le = now(),
         motif_validation = nullif(btrim(coalesce(p_motif, '')), '') WHERE id = p_id;
  PERFORM public.fiche_passer(p_id, 'validee', 'validation', p_motif,
    jsonb_build_object('controle_no', f.controle_no, 'ecarts', f.nb_ecarts, 'sorties_stock', n, 'sorties_validees_registre', v_decides, 'lignes_appliquees', v_appliquees, 'remise_service', v_remise, 'releves_agent', v_releves, 'lignes_generiques', v_generiques));
  RETURN 'validee';
END;
$$;

-- fiche_feuille : reprise de 20261201150000 ; lignes et en-tete generiques (D-170).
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
    'generique', CASE WHEN public.fiche_est_generique(f.type) THEN jsonb_build_object(
      'entete', coalesce(f.contenu -> 'entete', '{}'::jsonb),
      'lignes', coalesce((SELECT jsonb_agg(l.donnees || jsonb_build_object('rang', l.rang, 'id', l.id, 'objet_id', l.objet_id,
                  'appliquee', l.appliquee_le IS NOT NULL) ORDER BY l.rang)
                  FROM public.fiches_lignes_generiques l WHERE l.fiche_id = f.id), '[]'::jsonb)) END,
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
    'engins', CASE WHEN (f.type IN ('carburant', 'collecte_tickets') OR public.fiche_est_generique(f.type)) THEN coalesce((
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
