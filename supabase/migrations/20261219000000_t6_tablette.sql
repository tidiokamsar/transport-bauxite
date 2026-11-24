/*
  Lot T6 tablette (D-210 proposee) : correction d'une saisie refusee et
  version minimale d'application imposee.

  Existant verifie avant creation :
  - `sync_mobile_operations` (20261122090000, 20261202100000,
    20261203110000) : suivi des operations synchronisees, idempotence par
    (emetteur, client_id), lecture par l'auteur et l'administrateur ;
  - `sync_traiter_lot(lot, mode)` (derniere definition :
    20261203110000_evenements_terrain.sql) : coeur commun des deux portes
    `synchroniser_saisies_mobile` (comptes) et `appareil_synchroniser`
    (jeton d'appareil) ;
  - aucune table ni reglage de version d'application (`settings` ne porte
    aucune cle de version ; `iot_devices.version_application` n'est qu'un
    inventaire declare par l'appareil).

  1. Correction d'une saisie refusee (doc 22 section 11) : une operation peut
     porter `corrige_client_id`, l'identifiant client d'une operation du MEME
     emetteur deja recue et non acceptee (refuse, a_arbitrer, erreur), de la
     MEME fonction, pas encore corrigee. La correction est une nouvelle
     operation (nouveau client_id) ; l'operation d'origine n'est jamais
     modifiee. Lien refuse : la correction est refusee, code
     `correction_invalide`, et archivee sans lien. Colonne additive
     `sync_mobile_operations.corrige_client_id`, une correction au plus par
     origine (index unique partiel). L'accuse renvoie `corrige_client_id`.
  2. Version minimale (doc 22 section 6.4) : table
     `versions_application_minimales` (une ligne par plateforme, `pwa` ou
     `android`), VIDE a la creation : aucune valeur n'est inventee, aucun
     blocage tant que l'administrateur n'a rien saisi. Ecriture par
     `definir_version_minimale` (administrateur, motif obligatoire, journal
     append-only `versions_application_minimales_journal`). Controle :
     `verifier_version_application(plateforme, version)` (lecture, pour
     l'ecran bloquant) et `sync_controler_version(plateforme)` (interne, lit
     l'en-tete `X-SIGTB-App-Version`), appele par les deux portes avant le
     traitement du lot : une version inferieure leve
     `version_application_refusee` et rien n'est traite ni archive (le lot
     repartira apres la mise a jour, avec les memes identifiants client).
     SQLSTATE PT426 (HTTP 426 par PostgREST) : l'APK le classe en
     VERSION_REFUSEE. Un administrateur ne peut pas fixer un minimum `pwa`
     superieur a la version de sa propre application.
     Comportement explicite d'une application sans numero de version (en-tete
     absent ou illisible) : acceptee tant qu'aucun minimum n'est fixe pour sa
     plateforme ; refusee des qu'un minimum est fixe (elle est anterieure a
     toute version numerotee). La version declaree est conservee sur chaque
     operation (`sync_mobile_operations.version_application`).

  Additive et idempotente (rejouee deux fois) : ADD COLUMN IF NOT EXISTS,
  CREATE TABLE IF NOT EXISTS, CREATE OR REPLACE FUNCTION, DROP POLICY IF
  EXISTS avant CREATE POLICY. Aucune donnee supprimee ni modifiee.
  Retour arriere : reappliquer `sync_traiter_lot`, `synchroniser_saisies_mobile`
  et `appareil_synchroniser` de 20261203110000 ; colonnes, tables et
  fonctions ajoutees peuvent rester (inertes).
*/

-- 1. Lien de correction et version declaree -----------------------------------------
ALTER TABLE public.sync_mobile_operations ADD COLUMN IF NOT EXISTS corrige_client_id text;
ALTER TABLE public.sync_mobile_operations ADD COLUMN IF NOT EXISTS version_application text;
COMMENT ON COLUMN public.sync_mobile_operations.corrige_client_id IS
  'D-210 : identifiant client de l''operation du meme emetteur que celle-ci corrige (refusee ou a arbitrer, meme fonction). L''operation d''origine n''est jamais modifiee.';
COMMENT ON COLUMN public.sync_mobile_operations.version_application IS
  'D-210 : version declaree par l''application emettrice (en-tete X-SIGTB-App-Version), telle que recue ; NULL si absente.';
CREATE UNIQUE INDEX IF NOT EXISTS uq_sync_mobile_correction
  ON public.sync_mobile_operations (emetteur, corrige_client_id) WHERE corrige_client_id IS NOT NULL;

-- 2. Versions minimales ---------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.versions_application_minimales (
  plateforme text PRIMARY KEY CHECK (plateforme IN ('pwa', 'android')),
  version_minimale text CHECK (version_minimale IS NULL OR version_minimale ~ '^[0-9]{1,6}(\.[0-9]{1,6}){0,3}$'),
  motif text NOT NULL CHECK (char_length(btrim(motif)) >= 3),
  modifie_par uuid REFERENCES auth.users(id),
  modifie_le timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.versions_application_minimales IS
  'D-210 : version minimale acceptee par plateforme (pwa, android). Vide a la creation : aucun blocage tant que l''administrateur n''a rien saisi. Ecriture par definir_version_minimale seulement ; version_minimale NULL = minimum retire.';
ALTER TABLE public.versions_application_minimales ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.versions_application_minimales FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.versions_application_minimales TO authenticated;
GRANT ALL ON public.versions_application_minimales TO service_role;
DROP POLICY IF EXISTS lecture_comptes_connectes ON public.versions_application_minimales;
CREATE POLICY lecture_comptes_connectes ON public.versions_application_minimales
  FOR SELECT TO authenticated USING (auth.uid() IS NOT NULL);

CREATE TABLE IF NOT EXISTS public.versions_application_minimales_journal (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  plateforme text NOT NULL,
  avant text,
  apres text,
  motif text NOT NULL CHECK (char_length(btrim(motif)) >= 3),
  auteur uuid REFERENCES auth.users(id),
  le timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.versions_application_minimales_journal IS
  'D-210 : journal append-only des versions minimales (avant, apres, motif, auteur) ; lecture administrateur.';
ALTER TABLE public.versions_application_minimales_journal ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.versions_application_minimales_journal FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.versions_application_minimales_journal TO authenticated;
GRANT ALL ON public.versions_application_minimales_journal TO service_role;
DROP POLICY IF EXISTS lecture_admin ON public.versions_application_minimales_journal;
CREATE POLICY lecture_admin ON public.versions_application_minimales_journal
  FOR SELECT TO authenticated USING (public.is_admin());
CREATE OR REPLACE FUNCTION public.versions_application_journal_immuable()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RAISE EXCEPTION 'Journal des versions minimales d''application immuable : aucune modification ni suppression' USING ERRCODE = '42501';
END;
$$;
REVOKE EXECUTE ON FUNCTION public.versions_application_journal_immuable() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS versions_application_minimales_journal_immuable ON public.versions_application_minimales_journal;
CREATE TRIGGER versions_application_minimales_journal_immuable BEFORE UPDATE OR DELETE ON public.versions_application_minimales_journal
  FOR EACH ROW EXECUTE FUNCTION public.versions_application_journal_immuable();

-- Rang comparable d'une version : partie numerique de tete (1 a 4 nombres
-- separes par des points), completee par des zeros. NULL si illisible.
-- « 0.1.0-debug » vaut {0,1,0,0} ; « 1.10 » est superieur a « 1.9 ».
CREATE OR REPLACE FUNCTION public.version_application_rang(p_version text)
RETURNS integer[]
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE v_tete text; v_rang integer[];
BEGIN
  v_tete := substring(btrim(coalesce(p_version, '')) FROM '^[0-9]{1,6}(?:\.[0-9]{1,6}){0,3}');
  IF v_tete IS NULL OR v_tete = '' THEN
    RETURN NULL;
  END IF;
  v_rang := pg_catalog.string_to_array(v_tete, '.')::integer[];
  RETURN v_rang || pg_catalog.array_fill(0, ARRAY[4 - pg_catalog.cardinality(v_rang)]);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.version_application_rang(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.version_application_rang(text) TO authenticated, service_role;

-- Controle d'une version declaree (lecture seule, droits de l'appelant).
CREATE OR REPLACE FUNCTION public.verifier_version_application(p_plateforme text, p_version text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  v_plateforme text := lower(btrim(coalesce(p_plateforme, '')));
  v_version text := nullif(btrim(coalesce(p_version, '')), '');
  v_min text; v_rang integer[];
BEGIN
  IF v_plateforme NOT IN ('pwa', 'android') THEN
    RAISE EXCEPTION 'Plateforme inconnue : % (pwa ou android)', p_plateforme USING ERRCODE = '22023';
  END IF;
  SELECT m.version_minimale INTO v_min FROM public.versions_application_minimales m WHERE m.plateforme = v_plateforme;
  IF v_min IS NULL THEN
    RETURN jsonb_build_object('plateforme', v_plateforme, 'version', v_version, 'version_minimale', NULL,
      'accepte', true, 'motif', NULL);
  END IF;
  v_rang := public.version_application_rang(v_version);
  IF v_rang IS NULL THEN
    RETURN jsonb_build_object('plateforme', v_plateforme, 'version', v_version, 'version_minimale', v_min, 'accepte', false,
      'motif', 'Application sans numero de version lisible : la version ' || v_min || ' au moins est exigee. Mettre a jour l''application.');
  END IF;
  IF v_rang < public.version_application_rang(v_min) THEN
    RETURN jsonb_build_object('plateforme', v_plateforme, 'version', v_version, 'version_minimale', v_min, 'accepte', false,
      'motif', 'Version ' || v_version || ' inferieure a la version minimale ' || v_min || ' : mettre a jour l''application.');
  END IF;
  RETURN jsonb_build_object('plateforme', v_plateforme, 'version', v_version, 'version_minimale', v_min,
    'accepte', true, 'motif', NULL);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.verifier_version_application(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.verifier_version_application(text, text) TO authenticated, service_role;
COMMENT ON FUNCTION public.verifier_version_application(text, text) IS
  'D-210 : accepte ou refuse une version declaree pour une plateforme ; sans minimum fixe, toujours acceptee.';

-- Version declaree par la requete en cours (en-tete X-SIGTB-App-Version).
CREATE OR REPLACE FUNCTION public.sync_version_declaree()
RETURNS text
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT nullif(btrim(left(coalesce(nullif(current_setting('request.headers', true), ''), '{}')::jsonb ->> 'x-sigtb-app-version', 40)), '');
$$;
REVOKE EXECUTE ON FUNCTION public.sync_version_declaree() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sync_version_declaree() TO service_role;

-- Garde des portes de synchronisation : refuse tout le lot, rien n'est traite.
-- SQLSTATE PT426 : PostgREST (v14, deploy/vps/docker-compose.yml) le rend en
-- HTTP 426, que l'application Android classe en VERSION_REFUSEE
-- (`Reprise.classer`) ; la PWA lit le prefixe du message.
CREATE OR REPLACE FUNCTION public.sync_controler_version(p_plateforme text)
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE v_controle jsonb;
BEGIN
  v_controle := public.verifier_version_application(p_plateforme, public.sync_version_declaree());
  IF NOT (v_controle ->> 'accepte')::boolean THEN
    RAISE EXCEPTION 'version_application_refusee : %', v_controle ->> 'motif'
      USING ERRCODE = 'PT426', HINT = 'version_minimale=' || (v_controle ->> 'version_minimale');
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.sync_controler_version(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sync_controler_version(text) TO service_role;

-- Ecriture : administrateur, motif obligatoire, journal. p_version vide ou
-- NULL retire le minimum (la ligne reste, valeur vide : jamais de suppression).
-- Garde-fou PWA : un minimum `pwa` superieur a la version declaree par
-- l'application de l'administrateur qui le saisit (en-tete
-- X-SIGTB-App-Version) est refuse : il se bloquerait lui-meme.
CREATE OR REPLACE FUNCTION public.definir_version_minimale(p_plateforme text, p_version text, p_motif text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_plateforme text := lower(btrim(coalesce(p_plateforme, '')));
  v_version text := nullif(btrim(coalesce(p_version, '')), '');
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
  v_avant text;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Version minimale d''application reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF v_plateforme NOT IN ('pwa', 'android') THEN
    RAISE EXCEPTION 'Plateforme inconnue : % (pwa ou android)', p_plateforme USING ERRCODE = '22023';
  END IF;
  IF v_version IS NOT NULL AND v_version !~ '^[0-9]{1,6}(\.[0-9]{1,6}){0,3}$' THEN
    RAISE EXCEPTION 'Version invalide : % (format 1.2.3, nombres separes par des points)', p_version USING ERRCODE = '22023';
  END IF;
  IF v_motif IS NULL OR char_length(v_motif) < 3 THEN
    RAISE EXCEPTION 'Motif requis (3 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  IF v_plateforme = 'pwa' AND v_version IS NOT NULL
     AND coalesce(public.version_application_rang(public.sync_version_declaree()) < public.version_application_rang(v_version), true) THEN
    RAISE EXCEPTION 'Version minimale pwa % superieure a la version de votre application (%) : elle bloquerait votre propre poste. Mettre a jour l''application avant de fixer ce minimum.',
      v_version, coalesce(public.sync_version_declaree(), 'sans numero') USING ERRCODE = '22023';
  END IF;
  SELECT m.version_minimale INTO v_avant FROM public.versions_application_minimales m
   WHERE m.plateforme = v_plateforme FOR UPDATE;
  INSERT INTO public.versions_application_minimales (plateforme, version_minimale, motif, modifie_par, modifie_le)
  VALUES (v_plateforme, v_version, v_motif, auth.uid(), now())
  ON CONFLICT (plateforme) DO UPDATE SET version_minimale = EXCLUDED.version_minimale, motif = EXCLUDED.motif,
    modifie_par = EXCLUDED.modifie_par, modifie_le = EXCLUDED.modifie_le;
  INSERT INTO public.versions_application_minimales_journal (plateforme, avant, apres, motif, auteur)
  VALUES (v_plateforme, v_avant, v_version, v_motif, auth.uid());
  RETURN jsonb_build_object('plateforme', v_plateforme, 'avant', v_avant, 'apres', v_version);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_version_minimale(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_version_minimale(text, text, text) TO authenticated, service_role;
COMMENT ON FUNCTION public.definir_version_minimale(text, text, text) IS
  'D-210 : fixe ou retire (version vide) la version minimale d''une plateforme ; administrateur, motif, journal.';

-- 3. Coeur du traitement d'un lot -------------------------------------------------------
-- Repris de 20261203110000_evenements_terrain.sql a l'identique, plus :
-- lien de correction (`corrige_client_id`) controle et archive, version
-- declaree archivee, `corrige_client_id` dans l'accuse.
CREATE OR REPLACE FUNCTION public.sync_traiter_lot(p_operations jsonb, p_mode text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  op jsonb; v_rang bigint; v_client text; v_fonction text; v_args jsonb; v_fiche uuid;
  v_appareil uuid; v_emetteur text; v_regle public.sync_operations_autorisees;
  v_prev public.sync_mobile_operations; v_orig public.sync_mobile_operations;
  v_accuse text; v_res jsonb; v_motif text; v_code text;
  v_capture timestamptz; v_archiver boolean; v_reessayable boolean; v_sorties jsonb := '[]'::jsonb;
  v_corrige text; v_motif_lien text; v_version text;
BEGIN
  IF p_mode NOT IN ('compte', 'appareil') THEN
    RAISE EXCEPTION 'Mode de synchronisation inconnu' USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(coalesce(p_operations, '[]'::jsonb)) <> 'array' THEN
    RAISE EXCEPTION 'Le lot doit etre un tableau JSON' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(coalesce(p_operations, '[]'::jsonb)) > 200 THEN
    RAISE EXCEPTION 'Lot trop grand : 200 operations au plus' USING ERRCODE = '22023';
  END IF;

  v_appareil := public.sync_appareil_authentifie();
  IF p_mode = 'appareil' AND v_appareil IS NULL THEN
    RAISE EXCEPTION 'jeton_invalide : en-tete X-SIGTB-Jeton absent, inconnu, expire ou revoque' USING ERRCODE = '28000';
  END IF;
  IF v_appareil IS NULL AND auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Compte actif requis' USING ERRCODE = '42501';
  END IF;
  v_emetteur := CASE WHEN v_appareil IS NOT NULL THEN 'appareil:' || v_appareil::text
                     ELSE 'auteur:' || auth.uid()::text END;
  v_version := public.sync_version_declaree();

  FOR op, v_rang IN
    SELECT t.e, t.n FROM jsonb_array_elements(coalesce(p_operations, '[]'::jsonb)) WITH ORDINALITY AS t(e, n)
  LOOP
    v_res := NULL; v_motif := NULL; v_code := NULL; v_archiver := true; v_reessayable := false;
    v_fiche := NULL; v_capture := NULL; v_regle := NULL; v_accuse := NULL; v_motif_lien := NULL;
    v_client := CASE WHEN jsonb_typeof(op) = 'object' THEN nullif(btrim(coalesce(op ->> 'client_id', '')), '') END;
    v_fonction := CASE WHEN jsonb_typeof(op) = 'object' THEN nullif(btrim(coalesce(op ->> 'fonction', '')), '') END;
    v_corrige := CASE WHEN jsonb_typeof(op) = 'object' THEN nullif(btrim(coalesce(op ->> 'corrige_client_id', '')), '') END;

    IF v_client IS NULL OR v_fonction IS NULL OR length(v_client) > 100 THEN
      v_sorties := v_sorties || jsonb_build_object('rang', v_rang,
        'client_id', CASE WHEN jsonb_typeof(op) = 'object' THEN op ->> 'client_id' END,
        'accuse', 'refuse', 'statut', 'refuse', 'code', 'operation_invalide', 'reessayable', false,
        'motif', 'client_id (100 caracteres au plus) et fonction requis');
      CONTINUE;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.sync.' || v_client, 0));

    SELECT * INTO v_prev FROM public.sync_mobile_operations s
     WHERE s.emetteur = v_emetteur AND s.client_id = v_client;
    IF FOUND THEN
      v_sorties := v_sorties || jsonb_build_object('rang', v_rang, 'client_id', v_client,
        'fonction', v_prev.fonction, 'accuse', 'deja_recu', 'statut', 'deja_recu',
        'statut_origine', CASE v_prev.statut WHEN 'ok' THEN 'accepte' WHEN 'erreur' THEN 'refuse' ELSE v_prev.statut END,
        'resultat', v_prev.resultat, 'motif', v_prev.motif, 'recu_le', v_prev.recu_le, 'reessayable', false,
        'corrige_client_id', v_prev.corrige_client_id);
      CONTINUE;
    END IF;

    BEGIN
      v_capture := (op ->> 'capture_le')::timestamptz;
    EXCEPTION WHEN OTHERS THEN v_capture := NULL;
    END;

    -- Lien de correction (D-210) : origine du meme emetteur, recue, non
    -- acceptee, meme fonction, pas deja corrigee. L'origine n'est pas modifiee.
    IF v_corrige IS NOT NULL THEN
      IF length(v_corrige) > 100 OR v_corrige = v_client THEN
        v_motif_lien := 'Correction invalide : identifiant d''origine absent, trop long ou identique a la correction';
      ELSE
        PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.sync.correction.' || v_emetteur || '.' || v_corrige, 0));
        SELECT * INTO v_orig FROM public.sync_mobile_operations s
         WHERE s.emetteur = v_emetteur AND s.client_id = v_corrige;
        IF NOT FOUND THEN
          v_motif_lien := 'Correction invalide : saisie d''origine ' || v_corrige || ' inconnue du serveur pour cet emetteur';
        ELSIF v_orig.statut IN ('accepte', 'ok') THEN
          v_motif_lien := 'Correction invalide : la saisie d''origine ' || v_corrige || ' a ete acceptee par le serveur ; une correction passe par l''ecran de la fiche';
        ELSIF v_orig.fonction <> v_fonction THEN
          v_motif_lien := 'Correction invalide : une correction reprend la fonction de la saisie d''origine (' || v_orig.fonction || ')';
        ELSIF EXISTS (SELECT 1 FROM public.sync_mobile_operations s
                       WHERE s.emetteur = v_emetteur AND s.corrige_client_id = v_corrige) THEN
          v_motif_lien := 'Correction invalide : la saisie d''origine ' || v_corrige || ' a deja une correction ; corriger cette derniere';
        END IF;
      END IF;
    END IF;

    IF EXISTS (SELECT 1 FROM public.sync_mobile_operations s
                WHERE s.client_id = v_client AND s.emetteur <> v_emetteur) THEN
      v_accuse := 'refuse';
      v_code := 'client_id_conflit';
      v_motif := 'client_id deja utilise par un autre auteur ou appareil : generer un nouvel identifiant';
      v_corrige := NULL;
    ELSIF v_motif_lien IS NOT NULL THEN
      v_accuse := 'refuse';
      v_code := 'correction_invalide';
      v_motif := v_motif_lien;
      v_corrige := NULL;
    ELSE
      SELECT * INTO v_regle FROM public.sync_operations_autorisees o WHERE o.fonction = v_fonction AND o.actif;
      IF NOT FOUND OR NOT (p_mode = ANY (v_regle.emetteurs)) THEN
        v_accuse := 'refuse';
        v_code := 'operation_interdite';
        v_motif := CASE WHEN v_regle.fonction IS NULL THEN 'Operation hors liste blanche de synchronisation : ' || v_fonction
                        ELSE 'Operation non autorisee pour cet emetteur (' || p_mode || ') : ' || v_fonction END;
        v_regle := NULL;
      ELSE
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
        (client_id, fonction, fiche_id, auteur, appareil_id, statut, resultat, motif, regle_conflit, capture_le,
         corrige_client_id, version_application)
      VALUES (v_client, v_fonction, v_fiche, auth.uid(), v_appareil, v_accuse,
              coalesce(v_res, jsonb_build_object('code', v_code, 'message', v_motif)),
              v_motif, v_regle.regle_conflit, v_capture, v_corrige, v_version)
      ON CONFLICT (emetteur, client_id) DO NOTHING;
    END IF;

    v_sorties := v_sorties || jsonb_build_object('rang', v_rang, 'client_id', v_client, 'fonction', v_fonction,
      'accuse', v_accuse, 'statut', v_accuse, 'code', v_code, 'motif', v_motif, 'resultat', v_res,
      'reessayable', v_reessayable, 'regle_conflit', v_regle.regle_conflit, 'corrige_client_id', v_corrige);
  END LOOP;

  RETURN v_sorties;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.sync_traiter_lot(jsonb, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.sync_traiter_lot(jsonb, text) TO service_role;

-- 4. Portes : signatures et droits inchanges, controle de version ajoute -----------------
CREATE OR REPLACE FUNCTION public.synchroniser_saisies_mobile(p_operations jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = auth.uid() AND pr.status = 'active') THEN
    RAISE EXCEPTION 'Compte actif requis' USING ERRCODE = '42501';
  END IF;
  PERFORM public.sync_controler_version('pwa');
  RETURN public.sync_traiter_lot(p_operations, 'compte');
END;
$$;
REVOKE EXECUTE ON FUNCTION public.synchroniser_saisies_mobile(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.synchroniser_saisies_mobile(jsonb) TO authenticated, service_role;
COMMENT ON FUNCTION public.synchroniser_saisies_mobile(jsonb) IS
  'D-154, D-210 : porte unique des saisies hors ligne des comptes (PWA). Version minimale pwa controlee avant le lot ; lien de correction par corrige_client_id.';

CREATE OR REPLACE FUNCTION public.appareil_synchroniser(p_operations jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM public.gps_appareil_requete();
  PERFORM public.sync_controler_version('android');
  RETURN public.sync_traiter_lot(p_operations, 'appareil');
END;
$$;
REVOKE EXECUTE ON FUNCTION public.appareil_synchroniser(jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.appareil_synchroniser(jsonb) TO anon, authenticated, service_role;
COMMENT ON FUNCTION public.appareil_synchroniser(jsonb) IS
  'D-159, D-210 : porte de synchronisation de la tablette (jeton X-SIGTB-Jeton, sans session) ; version minimale android controlee avant le lot ; meme accuse que synchroniser_saisies_mobile.';
