/*
  # Moteur de synchronisation hors ligne (LOT 4 du cahier directeur, D-154)

  Reprend `synchroniser_saisies_mobile` (derniere definition :
  20261122120000_fiches_t5_vague1.sql) et corrige AN-07 de l'audit : un
  client_id deja utilise par un autre auteur faisait echouer tout le lot
  (cle primaire globale sur client_id, insertion hors sous-transaction).

  1. `sync_operations_autorisees` : liste blanche UNIQUE (PWA et Android),
     lisible par tout compte connecte, ecrite par migration seulement. Chaque
     operation porte sa famille, sa regle de conflit (`serveur_gagne` ou
     `arbitrage`) et ses codes SQL de conflit.
  2. `sync_mobile_operations` devient la table de suivi : idempotence par
     (emetteur, client_id), l'emetteur etant l'appareil authentifie s'il y en
     a un, sinon l'auteur ; colonnes appareil, motif, regle, capture_le.
     Lecture : auteur et administrateurs (politique conservee).
  3. `sync_appareil_authentifie()` : point de raccordement du lot 2 (jeton
     d'appareil). Creee seulement si absente, renvoie NULL tant que le lot 2
     ne l'a pas redefinie. L'appareil n'est JAMAIS lu dans le lot envoye.
  4. `sync_executer_operation` (interne) : appel par arguments nommes,
     types lus dans le catalogue, parametre inconnu refuse.
  5. `synchroniser_saisies_mobile(lot)` : un accuse par ligne (accepte,
     deja_recu, refuse, a_arbitrer), chaque ligne dans sa sous-transaction,
     jamais d'ecrasement silencieux. Signature inchangee.

  Additive et idempotente : IF NOT EXISTS, CREATE OR REPLACE, blocs DO.
*/

-- 1. Liste blanche unique ---------------------------------------------------
CREATE TABLE IF NOT EXISTS public.sync_operations_autorisees (
  fonction text PRIMARY KEY,
  famille text NOT NULL CHECK (famille IN ('cycle_fiches', 'declaration_terrain')),
  regle_conflit text NOT NULL CHECK (regle_conflit IN ('serveur_gagne', 'arbitrage')),
  codes_conflit text[] NOT NULL,
  description text NOT NULL,
  decision text NOT NULL,
  actif boolean NOT NULL DEFAULT true
);
ALTER TABLE public.sync_operations_autorisees ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.sync_operations_autorisees FROM anon, authenticated;
GRANT SELECT ON public.sync_operations_autorisees TO authenticated;
GRANT ALL ON public.sync_operations_autorisees TO service_role;
DROP POLICY IF EXISTS lecture_comptes_connectes ON public.sync_operations_autorisees;
CREATE POLICY lecture_comptes_connectes ON public.sync_operations_autorisees
  FOR SELECT TO authenticated USING (auth.uid() IS NOT NULL);

INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision) VALUES
  ('saisir_ligne_rotation', 'cycle_fiches', 'arbitrage', ARRAY['22023','23505','23503','23P01','40001'],
   'Ligne de la fiche de rotation (FR) : voyage, ticket, kilometres', 'D-103'),
  ('saisir_pointage_fiche', 'cycle_fiches', 'arbitrage', ARRAY['22023','23505','23503','23P01','40001'],
   'Pointage d''engin (FP) : index, heures, arrets', 'D-103'),
  ('saisir_ligne_carburant', 'cycle_fiches', 'arbitrage', ARRAY['22023','23505','23503','23P01','40001'],
   'Ligne de distribution de carburant (FC)', 'D-103'),
  ('saisir_ligne_fiche', 'declaration_terrain', 'arbitrage', ARRAY['22023','23505','23503','23P01','40001'],
   'Ligne d''une fiche metier : immobilisation, retour atelier, intervention, incidents HSE (FIMM, FRET, FM, FSEC, FACC, FINC, FENV)', 'D-105'),
  ('enregistrer_brouillon_fiche', 'cycle_fiches', 'serveur_gagne', ARRAY['22023','40001'],
   'Brouillon de saisie d''une fiche, controle de version : une version perimee est refusee, le brouillon du serveur est conserve', 'D-100'),
  ('saisir_releve_terrain_kogon', 'declaration_terrain', 'arbitrage', ARRAY['22023','23505','23503','40001'],
   'Releve de pesee terrain KOGON (idempotent par son propre p_client_id)', 'D-081')
ON CONFLICT (fonction) DO UPDATE SET
  famille = EXCLUDED.famille, regle_conflit = EXCLUDED.regle_conflit, codes_conflit = EXCLUDED.codes_conflit,
  description = EXCLUDED.description, decision = EXCLUDED.decision;

-- 2. Table de suivi ---------------------------------------------------------
ALTER TABLE public.sync_mobile_operations ADD COLUMN IF NOT EXISTS id uuid NOT NULL DEFAULT gen_random_uuid();
ALTER TABLE public.sync_mobile_operations ADD COLUMN IF NOT EXISTS appareil_id uuid;
ALTER TABLE public.sync_mobile_operations ADD COLUMN IF NOT EXISTS emetteur text
  GENERATED ALWAYS AS (CASE WHEN appareil_id IS NOT NULL THEN 'appareil:' || appareil_id::text
                            ELSE 'auteur:' || auteur::text END) STORED;
ALTER TABLE public.sync_mobile_operations ADD COLUMN IF NOT EXISTS motif text;
ALTER TABLE public.sync_mobile_operations ADD COLUMN IF NOT EXISTS regle_conflit text;
ALTER TABLE public.sync_mobile_operations ADD COLUMN IF NOT EXISTS capture_le timestamptz;

DO $$
DECLARE v_pk text; v_cols text;
BEGIN
  SELECT c.conname, string_agg(a.attname, ',' ORDER BY a.attnum) INTO v_pk, v_cols
    FROM pg_constraint c
    JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = ANY (c.conkey)
   WHERE c.conrelid = 'public.sync_mobile_operations'::regclass AND c.contype = 'p'
   GROUP BY c.conname;
  IF v_cols = 'client_id' THEN
    EXECUTE format('ALTER TABLE public.sync_mobile_operations DROP CONSTRAINT %I', v_pk);
    v_pk := NULL;
  END IF;
  IF v_pk IS NULL THEN
    ALTER TABLE public.sync_mobile_operations ADD CONSTRAINT sync_mobile_operations_pkey PRIMARY KEY (id);
  END IF;
  -- Statuts : anciens (ok, erreur) conserves pour l'historique, nouveaux ajoutes.
  ALTER TABLE public.sync_mobile_operations DROP CONSTRAINT IF EXISTS sync_mobile_operations_statut_check;
  ALTER TABLE public.sync_mobile_operations ADD CONSTRAINT sync_mobile_operations_statut_check
    CHECK (statut IN ('accepte', 'refuse', 'a_arbitrer', 'ok', 'erreur'));
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS uq_sync_mobile_emetteur_client
  ON public.sync_mobile_operations (emetteur, client_id);
CREATE INDEX IF NOT EXISTS idx_sync_mobile_client ON public.sync_mobile_operations (client_id);

-- 3. Raccordement de l'appareil authentifie (lot 2) -------------------------
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
                    AND p.proname = 'sync_appareil_authentifie') THEN
    EXECUTE $f$
      CREATE FUNCTION public.sync_appareil_authentifie() RETURNS uuid
      LANGUAGE sql STABLE SET search_path = '' AS 'SELECT NULL::uuid'
    $f$;
    COMMENT ON FUNCTION public.sync_appareil_authentifie() IS
      'Point de raccordement D-154 : renvoie l''appareil authentifie par son jeton (lot 2), NULL sinon. A redefinir par le lot 2, jamais a partir du lot envoye.';
  END IF;
END $$;
REVOKE EXECUTE ON FUNCTION public.sync_appareil_authentifie() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.sync_appareil_authentifie() TO authenticated, service_role;

-- 4. Execution d'une operation autorisee, par arguments nommes ---------------
CREATE OR REPLACE FUNCTION public.sync_executer_operation(p_fonction text, p_args jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  p record; v_n integer; v_cle text; v_nom text; v_type text; i integer;
  v_appel text[] := '{}'; v_val jsonb; v_ret text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.sync_operations_autorisees o WHERE o.fonction = p_fonction AND o.actif) THEN
    RAISE EXCEPTION 'Operation non synchronisable : %', p_fonction USING ERRCODE = '42501';
  END IF;
  IF jsonb_typeof(p_args) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION 'Les arguments doivent former un objet JSON' USING ERRCODE = '42804';
  END IF;
  SELECT count(*) INTO v_n FROM pg_catalog.pg_proc pp
   WHERE pp.pronamespace = 'public'::regnamespace AND pp.proname = p_fonction;
  IF v_n <> 1 THEN
    RAISE EXCEPTION 'Signature absente ou ambigue pour %', p_fonction USING ERRCODE = '42883';
  END IF;
  SELECT pp.pronargs, pp.pronargdefaults, pp.proargnames, pg_catalog.string_to_array(pp.proargtypes::text, ' ')::oid[] AS types, pp.proargmodes, pp.prorettype
    INTO p FROM pg_catalog.pg_proc pp
   WHERE pp.pronamespace = 'public'::regnamespace AND pp.proname = p_fonction;
  IF p.proargmodes IS NOT NULL THEN
    RAISE EXCEPTION 'Signature non prise en charge pour %', p_fonction USING ERRCODE = '42883';
  END IF;
  FOR v_cle IN SELECT jsonb_object_keys(p_args) LOOP
    IF NOT (v_cle = ANY (p.proargnames)) THEN
      RAISE EXCEPTION 'Parametre inconnu pour % : %', p_fonction, v_cle USING ERRCODE = '42P02';
    END IF;
  END LOOP;
  FOR i IN 1 .. p.pronargs LOOP
    v_nom := p.proargnames[i];
    v_type := pg_catalog.format_type(p.types[i], NULL);
    IF p_args ? v_nom THEN
      IF v_type IN ('jsonb', 'json') THEN
        v_appel := v_appel || format('%I => ($1 -> %L)::%s', v_nom, v_nom, v_type);
      ELSIF v_type LIKE '%[]' THEN
        v_appel := v_appel || format('%I => (SELECT pg_catalog.array_agg(x) FROM pg_catalog.jsonb_array_elements_text($1 -> %L) x)::%s',
                                     v_nom, v_nom, v_type);
      ELSE
        v_appel := v_appel || format('%I => ($1 ->> %L)::%s', v_nom, v_nom, v_type);
      END IF;
    ELSIF i <= p.pronargs - p.pronargdefaults THEN
      v_appel := v_appel || format('%I => NULL::%s', v_nom, v_type);
    END IF;
  END LOOP;
  EXECUTE format('SELECT pg_catalog.to_jsonb(public.%I(%s))', p_fonction, array_to_string(v_appel, ', '))
    INTO v_val USING p_args;
  v_ret := pg_catalog.format_type(p.prorettype, NULL);
  IF v_ret = 'uuid' THEN
    RETURN jsonb_build_object('id', v_val #>> '{}', 'valeur', v_val);
  END IF;
  RETURN jsonb_build_object('valeur', v_val);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.sync_executer_operation(text, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sync_executer_operation(text, jsonb) TO service_role;

-- 5. Porte unique de synchronisation ----------------------------------------
CREATE OR REPLACE FUNCTION public.synchroniser_saisies_mobile(p_operations jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  op jsonb; v_rang bigint; v_client text; v_fonction text; v_args jsonb; v_fiche uuid;
  v_appareil uuid; v_emetteur text; v_regle public.sync_operations_autorisees;
  v_prev public.sync_mobile_operations; v_accuse text; v_res jsonb; v_motif text; v_code text;
  v_capture timestamptz; v_archiver boolean; v_reessayable boolean; v_sorties jsonb := '[]'::jsonb;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = auth.uid() AND pr.status = 'active') THEN
    RAISE EXCEPTION 'Compte actif requis' USING ERRCODE = '42501';
  END IF;
  IF jsonb_typeof(coalesce(p_operations, '[]'::jsonb)) <> 'array' THEN
    RAISE EXCEPTION 'Le lot doit etre un tableau JSON' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(coalesce(p_operations, '[]'::jsonb)) > 200 THEN
    RAISE EXCEPTION 'Lot trop grand : 200 operations au plus' USING ERRCODE = '22023';
  END IF;

  v_appareil := public.sync_appareil_authentifie();
  v_emetteur := CASE WHEN v_appareil IS NOT NULL THEN 'appareil:' || v_appareil::text
                     ELSE 'auteur:' || auth.uid()::text END;

  FOR op, v_rang IN
    SELECT t.e, t.n FROM jsonb_array_elements(coalesce(p_operations, '[]'::jsonb)) WITH ORDINALITY AS t(e, n)
  LOOP
    v_res := NULL; v_motif := NULL; v_code := NULL; v_archiver := true; v_reessayable := false;
    v_fiche := NULL; v_capture := NULL; v_regle := NULL; v_accuse := NULL;
    v_client := CASE WHEN jsonb_typeof(op) = 'object' THEN nullif(btrim(coalesce(op ->> 'client_id', '')), '') END;
    v_fonction := CASE WHEN jsonb_typeof(op) = 'object' THEN nullif(btrim(coalesce(op ->> 'fonction', '')), '') END;

    IF v_client IS NULL OR v_fonction IS NULL OR length(v_client) > 100 THEN
      v_sorties := v_sorties || jsonb_build_object('rang', v_rang,
        'client_id', CASE WHEN jsonb_typeof(op) = 'object' THEN op ->> 'client_id' END,
        'accuse', 'refuse', 'statut', 'refuse', 'code', 'operation_invalide', 'reessayable', false,
        'motif', 'client_id (100 caracteres au plus) et fonction requis');
      CONTINUE;
    END IF;

    -- Une seule execution par client_id, meme en lots concurrents.
    PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.sync.' || v_client, 0));

    -- Deja recu de ce meme emetteur : le resultat d'origine fait foi.
    SELECT * INTO v_prev FROM public.sync_mobile_operations s
     WHERE s.emetteur = v_emetteur AND s.client_id = v_client;
    IF FOUND THEN
      v_sorties := v_sorties || jsonb_build_object('rang', v_rang, 'client_id', v_client,
        'fonction', v_prev.fonction, 'accuse', 'deja_recu', 'statut', 'deja_recu',
        'statut_origine', CASE v_prev.statut WHEN 'ok' THEN 'accepte' WHEN 'erreur' THEN 'refuse' ELSE v_prev.statut END,
        'resultat', v_prev.resultat, 'motif', v_prev.motif, 'recu_le', v_prev.recu_le, 'reessayable', false);
      CONTINUE;
    END IF;

    BEGIN
      v_capture := (op ->> 'capture_le')::timestamptz;
    EXCEPTION WHEN OTHERS THEN v_capture := NULL;
    END;

    IF EXISTS (SELECT 1 FROM public.sync_mobile_operations s
                WHERE s.client_id = v_client AND s.emetteur <> v_emetteur) THEN
      -- client_id d'un autre emetteur : refuse pour cette ligne seulement.
      v_accuse := 'refuse';
      v_code := 'client_id_conflit';
      v_motif := 'client_id deja utilise par un autre auteur ou appareil : generer un nouvel identifiant';
    ELSE
      SELECT * INTO v_regle FROM public.sync_operations_autorisees o WHERE o.fonction = v_fonction AND o.actif;
      IF NOT FOUND THEN
        v_accuse := 'refuse';
        v_code := 'operation_interdite';
        v_motif := 'Operation hors liste blanche de synchronisation : ' || v_fonction;
      ELSE
        -- Format « args » (noms des parametres de la fonction) ou format
        -- historique D-103 « fiche_id » + « params » (noms sans prefixe p_).
        IF op ? 'args' THEN
          v_args := op -> 'args';
        ELSE
          SELECT coalesce(jsonb_object_agg('p_' || x.k, x.v), '{}'::jsonb) INTO v_args
            FROM jsonb_each(CASE WHEN jsonb_typeof(op -> 'params') = 'object' THEN op -> 'params' ELSE '{}'::jsonb END) AS x(k, v);
          IF op ? 'fiche_id' THEN v_args := v_args || jsonb_build_object('p_fiche_id', op -> 'fiche_id'); END IF;
        END IF;
        IF jsonb_typeof(v_args) = 'object' THEN
          v_fiche := CASE WHEN coalesce(v_args ->> 'p_fiche_id', v_args ->> 'p_id', '')
                               ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
                          THEN coalesce(v_args ->> 'p_fiche_id', v_args ->> 'p_id')::uuid END;
        END IF;
        BEGIN
          v_res := public.sync_executer_operation(v_fonction, v_args);
          v_accuse := 'accepte';
        EXCEPTION WHEN OTHERS THEN
          v_code := SQLSTATE;
          v_res := jsonb_build_object('code', SQLSTATE, 'message', SQLERRM);
          IF v_code IN ('40P01', '55P03', '57014') OR left(v_code, 2) IN ('08', '53') THEN
            -- Erreur technique passagere : non archivee, meme client_id renvoyable.
            v_accuse := 'refuse'; v_archiver := false; v_reessayable := true;
            v_motif := 'Erreur temporaire du serveur, renvoyer plus tard : ' || SQLERRM;
          ELSIF v_code = ANY (v_regle.codes_conflit) THEN
            IF v_regle.regle_conflit = 'arbitrage' THEN
              v_accuse := 'a_arbitrer';
              v_motif := 'Conflit a arbitrer par une personne : ' || SQLERRM;
            ELSE
              v_accuse := 'refuse';
              v_motif := 'Conflit, la version du serveur est conservee : ' || SQLERRM;
            END IF;
          ELSE
            v_accuse := 'refuse';
            v_motif := SQLERRM;
          END IF;
        END;
      END IF;
    END IF;

    IF v_archiver THEN
      INSERT INTO public.sync_mobile_operations
        (client_id, fonction, fiche_id, auteur, appareil_id, statut, resultat, motif, regle_conflit, capture_le)
      VALUES (v_client, v_fonction, v_fiche, auth.uid(), v_appareil, v_accuse,
              coalesce(v_res, jsonb_build_object('code', v_code, 'message', v_motif)),
              v_motif, v_regle.regle_conflit, v_capture)
      ON CONFLICT (emetteur, client_id) DO NOTHING;
    END IF;

    v_sorties := v_sorties || jsonb_build_object('rang', v_rang, 'client_id', v_client, 'fonction', v_fonction,
      'accuse', v_accuse, 'statut', v_accuse, 'code', v_code, 'motif', v_motif, 'resultat', v_res,
      'reessayable', v_reessayable, 'regle_conflit', v_regle.regle_conflit);
  END LOOP;

  RETURN v_sorties;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.synchroniser_saisies_mobile(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.synchroniser_saisies_mobile(jsonb) TO authenticated, service_role;

COMMENT ON FUNCTION public.synchroniser_saisies_mobile(jsonb) IS
  'D-154 : porte unique des saisies hors ligne (PWA et Android). Un accuse par ligne : accepte, deja_recu, refuse, a_arbitrer.';
COMMENT ON TABLE public.sync_operations_autorisees IS
  'D-154 : liste blanche unique des operations synchronisables, avec regle de conflit. Ecriture par migration seulement.';
