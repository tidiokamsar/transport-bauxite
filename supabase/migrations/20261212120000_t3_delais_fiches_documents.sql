-- Lot T3, tickets T3-09 et T3-10 (KD-07, option par defaut ; doc 14
-- section 10, PROPOSITION D-1) : delais des fiches et des etapes de document,
-- depassement = dossier de priorite moyenne au centre de controle.
--
-- Aucune valeur inventee : sans valeur saisie, aucun delai et aucun dossier.
--   * Fiches : une cle de reglage par famille (code du catalogue) et par etape,
--     `delai_fiche_<code>_<etape>_h` (exemple `delai_fiche_fr_saisie_h`),
--     etapes : retour (depuis la remise, a defaut l'impression, jusqu'au
--     retour), saisie (depuis l'impression jusqu'a la fin de saisie),
--     validation (depuis la saisie jusqu'a la validation ; une fiche renvoyee
--     en correction attend son saisisseur et n'est pas comptee). Valeur : nombre
--     entier d'heures de 1 a 8760, ou absente. Ecriture par
--     `definir_delai_fiche` (administrateur, motif, journal append-only
--     `journal_delais_fiches`) ; lecture `v_delais_fiches`.
--   * Documents : le delai par etape existe deja (`documents_circuits.
--     delai_heures`, parametrable par `definir_circuit_modele`, D-137), fige
--     sur chaque document a l'emission (`documents_etapes.delai_heures`) ; il
--     est seulement lu ici. Aucun circuit n'a de delai a ce jour.
-- Depassement : `verifier_delais_fiches_documents` inscrit un evenement
-- operationnel systeme (types `delai_fiche_depasse`, `delai_document_depasse`,
-- gravite moyenne, qualification non requise) une seule fois par fiche et par
-- etape, ou par document et par etape (index unique source_table, source_id,
-- type) ; le declencheur existant du centre de controle ouvre le dossier
-- (D-160), rappel et escalade selon D-161. Detection par la fonction
-- periodique existante `verifier_delais_controle` (tache du serveur), qui
-- l'appelle desormais.
-- Migration additive et idempotente. Retour arriere : reappliquer
-- `verifier_delais_controle` de 20261203120000 ; cles, journal et fonctions
-- restent sans effet sans appelant.

-- 1. Reglages : validation propre aux cles de delai (declencheur distinct de
--    valider_reglage, qui n'est pas redefini).
CREATE OR REPLACE FUNCTION public.valider_reglage_delai()
RETURNS trigger
LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE v jsonb := NEW.value -> 'value'; m text[];
BEGIN
  IF NEW.key !~ '^delai_fiche_' THEN RETURN NEW; END IF;
  m := regexp_match(NEW.key, '^delai_fiche_([a-z]+)_(retour|saisie|validation)_h$');
  IF m IS NULL OR NOT EXISTS (SELECT 1 FROM public.fiches_catalogue c WHERE lower(c.code) = m[1]) THEN
    RAISE EXCEPTION 'Reglage % : cle attendue delai_fiche_<code du catalogue>_<retour|saisie|validation>_h', NEW.key
      USING ERRCODE = '22023';
  END IF;
  IF v IS NOT NULL AND jsonb_typeof(v) <> 'null'
     AND (v #>> '{}' !~ '^[0-9]{1,4}$' OR (v #>> '{}')::integer < 1 OR (v #>> '{}')::integer > 8760) THEN
    RAISE EXCEPTION 'Reglage % : nombre entier d''heures de 1 a 8760 attendu, ou aucune valeur', NEW.key USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.valider_reglage_delai() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS valider_reglage_delai ON public.settings;
CREATE TRIGGER valider_reglage_delai BEFORE INSERT OR UPDATE ON public.settings
  FOR EACH ROW EXECUTE FUNCTION public.valider_reglage_delai();

-- Delai en heures d'une famille de fiche et d'une etape (NULL : aucun delai).
CREATE OR REPLACE FUNCTION public.delai_fiche_heures(p_type text, p_etape text)
RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT CASE WHEN (s.value ->> 'value') ~ '^[0-9]{1,4}$' AND (s.value ->> 'value')::integer BETWEEN 1 AND 8760
              THEN (s.value ->> 'value')::integer END
    FROM public.settings s
   WHERE s.key = 'delai_fiche_' || lower(public.fiche_code(p_type)) || '_' || p_etape || '_h';
$$;
REVOKE EXECUTE ON FUNCTION public.delai_fiche_heures(text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.delai_fiche_heures(text, text) TO service_role;

-- 2. Journal append-only des modifications de delai.
CREATE TABLE IF NOT EXISTS public.journal_delais_fiches (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  cle text NOT NULL,
  avant integer,
  apres integer,
  motif text NOT NULL CHECK (char_length(btrim(motif)) >= 3),
  auteur uuid REFERENCES auth.users(id),
  le timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.journal_delais_fiches ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS lecture_admin ON public.journal_delais_fiches;
CREATE POLICY lecture_admin ON public.journal_delais_fiches FOR SELECT TO authenticated USING (public.is_admin());
REVOKE ALL ON public.journal_delais_fiches FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.journal_delais_fiches TO authenticated;
GRANT ALL ON public.journal_delais_fiches TO service_role;
DROP TRIGGER IF EXISTS journal_delais_fiches_immuable ON public.journal_delais_fiches;
CREATE TRIGGER journal_delais_fiches_immuable BEFORE UPDATE OR DELETE ON public.journal_delais_fiches
  FOR EACH ROW EXECUTE FUNCTION public.centre_journal_immuable();

-- 3. Ecriture : administrateur, motif obligatoire ; p_heures NULL retire le
--    delai (valeur vide conservee, jamais de suppression de la cle).
CREATE OR REPLACE FUNCTION public.definir_delai_fiche(p_code text, p_etape text, p_heures integer, p_motif text)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_code text := lower(btrim(coalesce(p_code, ''))); v_cle text; v_avant integer;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Parametrage des delais reserve a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF v_motif IS NULL OR char_length(v_motif) < 3 THEN
    RAISE EXCEPTION 'Motif obligatoire (3 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  IF p_etape IS NULL OR p_etape NOT IN ('retour', 'saisie', 'validation') THEN
    RAISE EXCEPTION 'Etape attendue : retour, saisie ou validation' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.fiches_catalogue c WHERE lower(c.code) = v_code) THEN
    RAISE EXCEPTION 'Famille de fiche inconnue du catalogue : %', p_code USING ERRCODE = '22023';
  END IF;
  IF p_heures IS NOT NULL AND (p_heures < 1 OR p_heures > 8760) THEN
    RAISE EXCEPTION 'Delai : nombre entier d''heures de 1 a 8760, ou aucune valeur' USING ERRCODE = '22023';
  END IF;
  v_cle := 'delai_fiche_' || v_code || '_' || p_etape || '_h';
  SELECT CASE WHEN (s.value ->> 'value') ~ '^[0-9]{1,4}$' THEN (s.value ->> 'value')::integer END INTO v_avant
    FROM public.settings s WHERE s.key = v_cle FOR UPDATE;
  INSERT INTO public.settings (key, value, category, description, updated_by)
  VALUES (v_cle, jsonb_build_object('value', p_heures), 'delais',
          'Delai de ' || p_etape || ' des fiches ' || upper(v_code) || ' en heures (KD-07, D-196) ; vide : aucun delai', auth.uid())
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_by = EXCLUDED.updated_by;
  INSERT INTO public.journal_delais_fiches (cle, avant, apres, motif, auteur) VALUES (v_cle, v_avant, p_heures, v_motif, auth.uid());
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_delai_fiche(text, text, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_delai_fiche(text, text, integer, text) TO authenticated, service_role;

-- 4. Lecture : familles actives du catalogue x etapes, valeur saisie ou vide.
--    security_invoker : les reglages ne sont lisibles que par l'administrateur
--    (RLS de settings) ; les autres lecteurs voient la liste sans valeur.
CREATE OR REPLACE VIEW public.v_delais_fiches WITH (security_invoker = true) AS
SELECT c.code, c.nom, c.module_proprietaire AS module, e.etape, e.rang,
       'delai_fiche_' || lower(c.code) || '_' || e.etape || '_h' AS cle,
       CASE WHEN (s.value ->> 'value') ~ '^[0-9]{1,4}$' THEN (s.value ->> 'value')::integer END AS delai_heures,
       s.updated_at AS modifie_le
  FROM public.fiches_catalogue c
 CROSS JOIN (VALUES ('retour', 1), ('saisie', 2), ('validation', 3)) AS e(etape, rang)
  LEFT JOIN public.settings s ON s.key = 'delai_fiche_' || lower(c.code) || '_' || e.etape || '_h'
 WHERE c.active;
REVOKE ALL ON public.v_delais_fiches FROM PUBLIC, anon;
GRANT SELECT ON public.v_delais_fiches TO authenticated, service_role;

-- 5. Types d'evenement systeme et regles du centre de controle (priorite
--    moyenne, valeurs D-161 de la priorite moyenne ; destinataires a confirmer).
INSERT INTO public.evenements_types (type, libelle, sources, module, gravite_defaut, qualification_requise, declarable_terrain, decision) VALUES
  ('delai_fiche_depasse', 'Délai de fiche dépassé', ARRAY['systeme'], 'trips', 'moyenne', false, false, 'D-196'),
  ('delai_document_depasse', 'Délai d''étape de document dépassé', ARRAY['systeme'], 'reports', 'moyenne', false, false, 'D-196')
ON CONFLICT (type) DO NOTHING;

INSERT INTO public.regles_controle (code, libelle, origine, type_evenement, source, priorite, ouvrir_dossier, roles_destinataires,
  delai_prise_en_charge_minutes, escalade_roles, escalade_delai_minutes, validation_requise, separation_resolution_validation,
  a_confirmer, decision) VALUES
  ('delai_fiche_depasse', 'Delai de fiche depasse', 'evenement', 'delai_fiche_depasse', 'systeme', 'moyenne', true,
   ARRAY['operations_manager'], 60, ARRAY['director'], 60, false, false, true, 'D-196 (KD-07)'),
  ('delai_document_depasse', 'Delai d''etape de document depasse', 'evenement', 'delai_document_depasse', 'systeme', 'moyenne', true,
   ARRAY['operations_manager'], 60, ARRAY['director'], 60, false, false, true, 'D-196 (KD-07)')
ON CONFLICT (code) DO NOTHING;

-- 6. Detection : un evenement par objet et par etape en depassement.
CREATE OR REPLACE FUNCTION public.verifier_delais_fiches_documents(p_instant timestamptz DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_now timestamptz := coalesce(p_instant, now()); n_fiches integer := 0; n_docs integer := 0;
BEGIN
  WITH candidats AS (
    SELECT f.id, f.numero, f.type, f.site_id, f.vehicle_id, f.driver_id, f.trip_id, e.etape,
           CASE e.etape
             WHEN 'retour' THEN CASE WHEN f.etat IN ('imprimee', 'a_remettre', 'remise_agent', 'en_utilisation')
                                     THEN coalesce(f.remise_le, f.imprime_le) END
             WHEN 'saisie' THEN CASE WHEN f.etat IN ('imprimee', 'a_remettre', 'remise_agent', 'en_utilisation', 'retournee',
                                                     'a_saisir', 'saisie_en_cours') THEN f.imprime_le END
             WHEN 'validation' THEN CASE WHEN f.etat IN ('saisie_terminee', 'a_controler') THEN f.saisie_le END
           END AS depuis,
           public.delai_fiche_heures(f.type, e.etape) AS heures
      FROM public.fiches_terrain f
     CROSS JOIN (VALUES ('retour'), ('saisie'), ('validation')) AS e(etape)
     WHERE f.etat NOT IN ('validee', 'archivee', 'annulee')
  ), depasses AS (
    SELECT c.*, c.depuis + make_interval(hours => c.heures) AS echeance
      FROM candidats c
     WHERE c.heures IS NOT NULL AND c.depuis IS NOT NULL AND c.depuis + make_interval(hours => c.heures) < v_now
  ), ins AS (
    INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, driver_id, trip_id, site_id,
      description, donnees, capture_le, emetteur, source_table, source_id, statut, objet_type, objet_id)
    SELECT 'delai_fiche_depasse', 'systeme', 'moyenne', coalesce(public.fiche_module(d.type), 'trips'), d.vehicle_id, d.driver_id,
           d.trip_id, d.site_id,
           left('Fiche ' || d.numero || ' (' || coalesce(public.fiche_code(d.type), d.type) || ') : délai de ' || d.etape
                || ' de ' || d.heures || ' h dépassé depuis le '
                || to_char(d.echeance AT TIME ZONE 'Africa/Conakry', 'DD/MM/YYYY HH24:MI'), 2000),
           jsonb_build_object('fiche', d.id, 'numero', d.numero, 'code', public.fiche_code(d.type), 'etape', d.etape,
                              'delai_heures', d.heures, 'depuis', d.depuis, 'echeance', d.echeance, 'constate_le', v_now),
           d.echeance, 'systeme', 'fiches_terrain', d.id::text || ':' || d.etape, 'non_requise', 'fiche', d.id
      FROM depasses d
    ON CONFLICT DO NOTHING
    RETURNING id
  )
  SELECT count(*) INTO n_fiches FROM ins;

  WITH ouverts AS (
    SELECT d.id, d.module, d.site_id, d.reference_base, d.document_number, d.modele_code, d.genere_le,
           (SELECT min(x.groupe) FROM public.documents_etapes x
             WHERE x.document_id = d.id AND x.obligatoire
               AND NOT EXISTS (SELECT 1 FROM public.documents_signatures s
                                WHERE s.document_id = d.id AND s.ordre = x.ordre AND s.action = 'signe')) AS groupe,
           (SELECT max(s.le) FROM public.documents_signatures s WHERE s.document_id = d.id AND s.action = 'signe') AS dernier_signe
      FROM public.documents d
     WHERE d.statut IN ('genere', 'en_signature') AND coalesce(d.donnees ->> 'vierge', 'false') <> 'true'
  ), depasses AS (
    SELECT o.*, e.ordre, e.libelle, e.role_requis, e.delai_heures,
           coalesce(o.dernier_signe, o.genere_le) AS depuis,
           coalesce(o.dernier_signe, o.genere_le) + make_interval(hours => e.delai_heures) AS echeance
      FROM ouverts o
      JOIN public.documents_etapes e ON e.document_id = o.id AND e.groupe = o.groupe AND e.obligatoire
     WHERE e.delai_heures IS NOT NULL AND e.delai_heures > 0
       AND NOT EXISTS (SELECT 1 FROM public.documents_signatures s
                        WHERE s.document_id = o.id AND s.ordre = e.ordre AND s.action = 'signe')
       AND coalesce(o.dernier_signe, o.genere_le) + make_interval(hours => e.delai_heures) < v_now
  ), ins AS (
    INSERT INTO public.evenements_operationnels (type, source, gravite, module, site_id, description, donnees, capture_le,
      emetteur, source_table, source_id, statut)
    SELECT 'delai_document_depasse', 'systeme', 'moyenne', coalesce(x.module, 'reports'), x.site_id,
           left('Document ' || coalesce(x.document_number, x.reference_base, x.modele_code) || ' : étape « ' || x.libelle
                || ' » (' || x.role_requis || ') en attente au-delà de ' || x.delai_heures || ' h depuis le '
                || to_char(x.echeance AT TIME ZONE 'Africa/Conakry', 'DD/MM/YYYY HH24:MI'), 2000),
           jsonb_build_object('document', x.id, 'reference', coalesce(x.document_number, x.reference_base), 'etape', x.ordre,
                              'libelle', x.libelle, 'role', x.role_requis, 'delai_heures', x.delai_heures,
                              'depuis', x.depuis, 'echeance', x.echeance, 'constate_le', v_now),
           x.echeance, 'systeme', 'documents_etapes', x.id::text || ':' || x.ordre, 'non_requise'
      FROM depasses x
    ON CONFLICT DO NOTHING
    RETURNING id
  )
  SELECT count(*) INTO n_docs FROM ins;

  RETURN jsonb_build_object('delais_fiches', n_fiches, 'delais_documents', n_docs);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.verifier_delais_fiches_documents(timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verifier_delais_fiches_documents(timestamptz) TO service_role;

-- 7. Tache periodique existante (reprise de 20261203120000) : detection des
--    delais avant la synchronisation et les relances.
CREATE OR REPLACE FUNCTION public.verifier_delais_controle(p_instant timestamptz DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_ouverts integer; v jsonb; v_delais jsonb;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtext('sigtb.centre_controle')) THEN
    RETURN jsonb_build_object('occupe', true);
  END IF;
  v_delais := public.verifier_delais_fiches_documents(coalesce(p_instant, now()));
  v_ouverts := public.centre_synchroniser();
  v := public.centre_relancer(coalesce(p_instant, now()));
  RETURN v || v_delais || jsonb_build_object('dossiers_ouverts', v_ouverts);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.verifier_delais_controle(timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verifier_delais_controle(timestamptz) TO service_role;
