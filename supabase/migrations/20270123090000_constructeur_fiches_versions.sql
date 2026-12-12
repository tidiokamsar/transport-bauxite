CREATE TABLE public.definitions_fiches (
  code text NOT NULL CHECK (code ~ '^[A-Z][A-Z0-9_-]{1,39}$'),
  version integer NOT NULL CHECK (version >= 0),
  revision uuid NOT NULL DEFAULT gen_random_uuid(),
  nom text NOT NULL CHECK (char_length(nom) <= 150),
  champs jsonb NOT NULL,
  auteur uuid NOT NULL,
  enregistre_le timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (code, version)
);

ALTER TABLE public.definitions_fiches ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.definitions_fiches FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.definitions_fiches TO authenticated;
CREATE POLICY lire_definitions_fiches ON public.definitions_fiches
  FOR SELECT TO authenticated USING (public.is_admin());

CREATE FUNCTION public.enregistrer_definition_fiche(
  p_code text, p_nom text, p_champs jsonb, p_revision uuid, p_publier boolean
) RETURNS public.definitions_fiches
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  brouillon public.definitions_fiches;
  resultat public.definitions_fiches;
  numero integer;
  champ jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'Administration des fiches requise' USING ERRCODE = '42501';
  END IF;
  IF p_code IS NULL OR p_code !~ '^[A-Z][A-Z0-9_-]{1,39}$' OR p_nom IS NULL
    OR char_length(p_nom) > 150 OR jsonb_typeof(p_champs) IS DISTINCT FROM 'array'
    OR octet_length(p_champs::text) > 100000 OR p_publier IS NULL THEN
    RAISE EXCEPTION 'Définition invalide' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_champs) > 100 THEN
    RAISE EXCEPTION 'Limite de 100 questions' USING ERRCODE = '22023';
  END IF;
  FOR champ IN SELECT value FROM jsonb_array_elements(p_champs) LOOP
    IF jsonb_typeof(champ) IS DISTINCT FROM 'object'
      OR jsonb_typeof(champ->'id') IS DISTINCT FROM 'string' OR btrim(champ->>'id') = ''
      OR jsonb_typeof(champ->'libelle') IS DISTINCT FROM 'string'
      OR jsonb_typeof(champ->'section') IS DISTINCT FROM 'string'
      OR jsonb_typeof(champ->'aide') IS DISTINCT FROM 'string'
      OR jsonb_typeof(champ->'options') IS DISTINCT FROM 'string'
      OR jsonb_typeof(champ->'obligatoire') IS DISTINCT FROM 'boolean'
      OR (champ ? 'valeurDefaut' AND jsonb_typeof(champ->'valeurDefaut') <> 'string')
      OR (champ ? 'afficherSi' AND (
        jsonb_typeof(champ->'afficherSi') IS DISTINCT FROM 'object'
        OR jsonb_typeof(champ->'afficherSi'->'source') IS DISTINCT FROM 'string'
        OR jsonb_typeof(champ->'afficherSi'->'valeur') IS DISTINCT FROM 'string'
        OR ((champ->'afficherSi') ? 'operateur' AND (
          jsonb_typeof(champ->'afficherSi'->'operateur') IS DISTINCT FROM 'string'
          OR champ->'afficherSi'->>'operateur' NOT IN ('egal', 'superieur', 'renseigne')
        ))
      ))
      OR NOT coalesce(champ->>'type' IN ('texte','paragraphe','entier','decimal','date','heure','booleen','choix',
        'multiple','radio','cases','dateHeure','photo','document','qr','codeBarres','kilometres','heures'), false) THEN
      RAISE EXCEPTION 'Question invalide' USING ERRCODE = '22023';
    END IF;
  END LOOP;
  IF (SELECT count(DISTINCT value->>'id') FROM jsonb_array_elements(p_champs)) <> jsonb_array_length(p_champs) THEN
    RAISE EXCEPTION 'Identifiants de questions dupliqués' USING ERRCODE = '22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('definitions_fiches:' || p_code, 0));
  SELECT * INTO brouillon FROM public.definitions_fiches WHERE code = p_code AND version = 0;
  IF brouillon.revision IS DISTINCT FROM p_revision THEN
    RAISE EXCEPTION 'Le brouillon a changé. Rouvrez-le avant de réessayer.' USING ERRCODE = '40001';
  END IF;

  IF p_publier THEN
    IF brouillon.revision IS NULL OR brouillon.nom <> p_nom OR brouillon.champs <> p_champs THEN
      RAISE EXCEPTION 'Enregistrez le brouillon avant de publier' USING ERRCODE = '22023';
    END IF;
    IF btrim(p_nom) = '' OR jsonb_array_length(p_champs) = 0 OR EXISTS (
      SELECT 1 FROM jsonb_array_elements(p_champs) WITH ORDINALITY AS q(champ, position)
      WHERE btrim(q.champ->>'libelle') = '' OR (q.champ ? 'afficherSi' AND (
        (coalesce(q.champ->'afficherSi'->>'operateur', 'egal') <> 'renseigne'
          AND btrim(q.champ->'afficherSi'->>'valeur') = '') OR NOT EXISTS (
          SELECT 1 FROM jsonb_array_elements(p_champs) WITH ORDINALITY AS source(champ, position)
          WHERE source.position < q.position AND source.champ->>'id' = q.champ->'afficherSi'->>'source'
            AND (q.champ->'afficherSi'->>'operateur' IS DISTINCT FROM 'superieur' OR (
              source.champ->>'type' IN ('entier', 'decimal', 'kilometres', 'heures')
              AND btrim(q.champ->'afficherSi'->>'valeur') ~ '^-?([0-9]+([.,][0-9]+)?|[.,][0-9]+)$'
            ))
        )
      )) OR (
        q.champ->>'type' IN ('choix', 'multiple', 'radio', 'cases') AND (
          btrim(q.champ->>'options', E' \t\r\n') = '' OR
          (coalesce(q.champ->>'valeurDefaut', '') <> '' AND NOT EXISTS (
            SELECT 1 FROM regexp_split_to_table(q.champ->>'options', E'\n') AS o(option)
            WHERE btrim(o.option, E' \t\r') = q.champ->>'valeurDefaut'
          ))
        )
      )
    ) THEN
      RAISE EXCEPTION 'Complétez les questions avant de publier' USING ERRCODE = '22023';
    END IF;
    SELECT coalesce(max(version), 0) + 1 INTO numero FROM public.definitions_fiches WHERE code = p_code;
  ELSE
    numero := 0;
  END IF;

  INSERT INTO public.definitions_fiches (code, version, nom, champs, auteur)
  VALUES (p_code, numero, p_nom, p_champs, auth.uid())
  ON CONFLICT (code, version) DO UPDATE SET
    nom = excluded.nom, champs = excluded.champs, auteur = excluded.auteur,
    revision = excluded.revision, enregistre_le = excluded.enregistre_le
  WHERE definitions_fiches.version = 0
  RETURNING * INTO resultat;
  IF p_publier THEN
    DELETE FROM public.definitions_fiches WHERE code = p_code AND version = 0;
  END IF;
  RETURN resultat;
END;
$$;

REVOKE ALL ON FUNCTION public.enregistrer_definition_fiche(text, text, jsonb, uuid, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.enregistrer_definition_fiche(text, text, jsonb, uuid, boolean) TO authenticated;
