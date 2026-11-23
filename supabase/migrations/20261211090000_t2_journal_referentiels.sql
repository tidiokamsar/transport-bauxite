/*
  # T2 : journal commun des referentiels et gardes appliquees aux fonctions serveur
  (lot T2, tickets T2-01 et T2-16 ; decision proposee D-195)

  1. `journal_referentiels` : journal append-only des referentiels sans
     journal propre (chauffeurs, habilitations, sites, fermetures, distances
     de reference, organisations). Une ligne par operation : table, module,
     identifiant, operation, avant, apres, motif, auteur, horodatage.
     Lecture : administrateur, ou ecrivain du module de la table pour une
     ligne de son perimetre de site (`journal_referentiel_visible` : chauffeur
     et habilitation par le site du chauffeur, site, fermeture par son site,
     distance par l'un de ses deux sites ; organisations : administrateur
     seulement). Les donnees personnelles des chauffeurs (salaire, naissance,
     contacts, adresse) ne sont jamais journalisees en clair : seuls les noms
     des champs modifies le sont. Aucune ecriture par l'API (privileges
     retires, garde append-only).
  2. `journaliser_referentiel(...)` : ecriture interne du journal, appelee par
     les fonctions serveur du lot ; non executable par `authenticated`.
  3. `champs_saisie(p_donnees, p_autorises)` : une saisie jsonb ne porte que
     des champs de la liste blanche de la fonction ; `motif_obligatoire`
     refuse un motif vide.
  4. `appel_api()` : vrai pour un appel direct de l'API (role authenticated
     ou anon) et pour une ecriture faite par une fonction serveur du lot qui
     a pose `sigtb.ecriture_api = on` (`ouvrir_ecriture_api`). Les gardes de
     saisie qui ne visaient que les appels directs (sites, dossier
     contractuel) s'appliquent ainsi a l'identique aux nouvelles fonctions
     serveur, ou current_user est le proprietaire (SECURITY DEFINER). Les
     fonctions qui contournent volontairement ces gardes (creer_avenant,
     modifier_tarif_par_avenant) ne posent pas l'indicateur : comportement
     inchange. Poser l'indicateur ne fait que durcir les controles.
  5. `journal_contrats.motif` : motif de l'operation, pose par les fonctions
     serveur du lot (`sigtb.motif`) et lu par `journaliser_contrats`.
  6. `journal_flotte` : actions `creation` et `modification` admises
     (fonction `definir_vehicule`).

  Additive et idempotente. Aucune donnee modifiee. Aucune politique d'ecriture
  directe retiree (T2-15, apres bascule de tous les ecrans).
*/

-- ---------------------------------------------------------------------------
-- 1. Journal commun
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.journal_referentiels (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  table_cible text NOT NULL,
  module text NOT NULL,
  ligne_id text NOT NULL,
  operation text NOT NULL CHECK (operation IN (
    'creation', 'modification', 'statut', 'desactivation', 'reactivation',
    'levee', 'revocation', 'exigence', 'retrait_exigence')),
  avant jsonb,
  apres jsonb,
  motif text CHECK (motif IS NULL OR btrim(motif) <> ''),
  auteur uuid,
  le timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX IF NOT EXISTS idx_journal_referentiels ON public.journal_referentiels (table_cible, ligne_id, le);
ALTER TABLE public.journal_referentiels ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.journal_referentiels FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.journal_referentiels TO authenticated;
GRANT ALL ON public.journal_referentiels TO service_role;
-- Ligne de journal dans le perimetre de site de l'appelant (hors RLS des
-- tables cibles, d'ou SECURITY DEFINER ; ne renvoie qu'un booleen).
CREATE OR REPLACE FUNCTION public.journal_referentiel_visible(p_table text, p_ligne text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
  v_site uuid;
  v_site2 uuid;
BEGIN
  IF p_table = 'habilitations_requises' THEN
    RETURN true;  -- parametrage du dispatch, sans donnee de site ni personnelle
  END IF;
  BEGIN
    v_id := p_ligne::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN false;
  END;
  CASE p_table
    WHEN 'drivers' THEN
      SELECT d.site_id INTO v_site FROM public.drivers d WHERE d.id = v_id;
      RETURN FOUND AND public.site_permis(v_site);
    WHEN 'habilitations_chauffeur' THEN
      SELECT d.site_id INTO v_site FROM public.habilitations_chauffeur h JOIN public.drivers d ON d.id = h.driver_id WHERE h.id = v_id;
      RETURN FOUND AND public.site_permis(v_site);
    WHEN 'sites' THEN
      RETURN public.site_permis(v_id);
    WHEN 'fermetures_site' THEN
      SELECT f.site_id INTO v_site FROM public.fermetures_site f WHERE f.id = v_id;
      RETURN FOUND AND public.site_permis(v_site);
    WHEN 'distances_reference' THEN
      SELECT r.site_depart_id, r.site_arrivee_id INTO v_site, v_site2 FROM public.distances_reference r WHERE r.id = v_id;
      RETURN FOUND AND (public.site_permis(v_site) OR public.site_permis(v_site2));
    ELSE
      RETURN false;  -- organisations et toute autre table : administrateur seulement
  END CASE;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.journal_referentiel_visible(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.journal_referentiel_visible(text, text) TO authenticated, service_role;

DROP POLICY IF EXISTS lecture ON public.journal_referentiels;
CREATE POLICY lecture ON public.journal_referentiels FOR SELECT TO authenticated
  USING (public.is_admin()
         OR (public.has_module_write(module) AND public.journal_referentiel_visible(table_cible, ligne_id)));
DROP TRIGGER IF EXISTS append_only ON public.journal_referentiels;
CREATE TRIGGER append_only BEFORE UPDATE OR DELETE ON public.journal_referentiels
  FOR EACH ROW EXECUTE FUNCTION public.garde_journal_append_only();

CREATE OR REPLACE FUNCTION public.journaliser_referentiel(
  p_table text, p_module text, p_ligne text, p_operation text,
  p_avant jsonb, p_apres jsonb, p_motif text DEFAULT NULL)
RETURNS void
LANGUAGE sql
SET search_path = ''
AS $$
  INSERT INTO public.journal_referentiels (table_cible, module, ligne_id, operation, avant, apres, motif, auteur)
  VALUES (p_table, p_module, p_ligne, p_operation, p_avant, p_apres, nullif(btrim(coalesce(p_motif, '')), ''), auth.uid());
$$;
REVOKE EXECUTE ON FUNCTION public.journaliser_referentiel(text, text, text, text, jsonb, jsonb, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.journaliser_referentiel(text, text, text, text, jsonb, jsonb, text) TO service_role;

-- ---------------------------------------------------------------------------
-- 2. Controles communs des fonctions d'ecriture
-- ---------------------------------------------------------------------------

-- Saisie jsonb : un objet dont chaque cle figure dans la liste blanche.
CREATE OR REPLACE FUNCTION public.champs_saisie(p_donnees jsonb, p_autorises text[])
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_refuses text;
BEGIN
  IF p_donnees IS NULL OR jsonb_typeof(p_donnees) <> 'object' THEN
    RAISE EXCEPTION 'Saisie attendue sous forme d''objet' USING ERRCODE = '22023';
  END IF;
  SELECT string_agg(k, ', ' ORDER BY k) INTO v_refuses
    FROM jsonb_object_keys(p_donnees) k
   WHERE NOT (k = ANY (p_autorises));
  IF v_refuses IS NOT NULL THEN
    RAISE EXCEPTION 'Champ(s) non saisissable(s) par cette fonction : %', v_refuses USING ERRCODE = '42501';
  END IF;
  RETURN p_donnees;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.champs_saisie(jsonb, text[]) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.champs_saisie(jsonb, text[]) TO service_role;

CREATE OR REPLACE FUNCTION public.motif_obligatoire(p_motif text, p_objet text DEFAULT 'cette operation')
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
BEGIN
  IF nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Motif obligatoire pour %', p_objet USING ERRCODE = '22023';
  END IF;
  RETURN btrim(p_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.motif_obligatoire(text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.motif_obligatoire(text, text) TO service_role;

-- Appel de l'API, direct ou par une fonction serveur du lot T2. Executable
-- par authenticated : les gardes qui l'appellent sont SECURITY INVOKER et
-- s'executent sous le role de la requete pour une ecriture directe.
CREATE OR REPLACE FUNCTION public.appel_api()
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT current_user IN ('authenticated', 'anon')
      OR coalesce(current_setting('sigtb.ecriture_api', true), '') = 'on';
$$;
REVOKE EXECUTE ON FUNCTION public.appel_api() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.appel_api() TO authenticated, service_role;

-- Pose puis retire l'indicateur de la transaction (gardes, motif du journal
-- des contrats). Interne aux fonctions serveur du lot.
CREATE OR REPLACE FUNCTION public.ouvrir_ecriture_api(p_motif text DEFAULT NULL)
RETURNS void
LANGUAGE sql
SET search_path = ''
AS $$
  SELECT set_config('sigtb.ecriture_api', 'on', true),
         set_config('sigtb.motif', coalesce(btrim(p_motif), ''), true);
$$;
CREATE OR REPLACE FUNCTION public.fermer_ecriture_api()
RETURNS void
LANGUAGE sql
SET search_path = ''
AS $$
  SELECT set_config('sigtb.ecriture_api', '', true), set_config('sigtb.motif', '', true);
$$;
REVOKE EXECUTE ON FUNCTION public.ouvrir_ecriture_api(text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.fermer_ecriture_api() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.ouvrir_ecriture_api(text) TO service_role;
GRANT EXECUTE ON FUNCTION public.fermer_ecriture_api() TO service_role;

-- ---------------------------------------------------------------------------
-- 3. Gardes de saisie appliquees aussi aux fonctions serveur du lot (corps
--    repris a l'identique de la derniere definition ; seule la condition
--    d'entree change : appel_api()).
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.garde_saisie_site()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path = ''
AS $$
BEGIN
  IF NOT public.appel_api() THEN RETURN NEW; END IF;
  IF (TG_OP = 'INSERT' AND coalesce(NEW.current_stock, 0) <> 0)
     OR (TG_OP = 'UPDATE' AND NEW.current_stock IS DISTINCT FROM OLD.current_stock) THEN
    RAISE EXCEPTION 'Stock du site non saisissable : un solde se calcule, il ne se saisit pas (D-077)'
      USING ERRCODE = '42501';
  END IF;
  IF NEW.responsable_id IS NOT NULL
     AND (TG_OP = 'INSERT' OR NEW.responsable_id IS DISTINCT FROM OLD.responsable_id)
     AND NOT public.compte_actif(NEW.responsable_id) THEN
    RAISE EXCEPTION 'Responsable du site : compte inconnu ou inactif' USING ERRCODE = '22023';
  END IF;
  IF TG_OP = 'UPDATE' AND NEW.manager_id IS DISTINCT FROM OLD.manager_id THEN
    RAISE EXCEPTION 'Responsable herite (employees) non modifiable : choisir un compte actif' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.garde_tarif_en_vigueur()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path = ''
AS $$
DECLARE
  v_statut text;
  v_effet date;
  v_objet text := CASE TG_TABLE_NAME WHEN 'contrat_tarifs' THEN 'tarif' ELSE 'engagement' END;
BEGIN
  IF NOT public.appel_api() THEN RETURN NEW; END IF;
  IF TG_OP = 'UPDATE' AND NEW.version_id IS DISTINCT FROM OLD.version_id THEN
    RAISE EXCEPTION 'Un % ne change pas de version', v_objet USING ERRCODE = '22023';
  END IF;
  SELECT c.statut, v.date_effet INTO v_statut, v_effet
    FROM public.contrat_versions v JOIN public.contrats c ON c.id = v.contrat_id
   WHERE v.id = NEW.version_id;
  IF v_statut IS DISTINCT FROM 'brouillon' AND v_effet <= current_date THEN
    IF TG_OP = 'INSERT' THEN
      RAISE EXCEPTION 'Version en vigueur d''un contrat % : aucun % ne s''y ajoute sur place ; creez un avenant (D-033)', v_statut, v_objet
        USING ERRCODE = '22023';
    END IF;
    RAISE EXCEPTION '% en vigueur d''un contrat %, non modifiable sur place : modifiez-le par un avenant (D-033)', initcap(v_objet), v_statut
      USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.garde_version_en_vigueur()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path = ''
AS $$
DECLARE
  v_statut text;
BEGIN
  IF NOT public.appel_api() THEN RETURN NEW; END IF;
  IF TG_OP = 'INSERT' THEN
    -- Contrat engage : une version ne se cree que par creer_avenant ou
    -- modifier_tarif_par_avenant (numero suivant, date d'effet posterieure
    -- a toute version et a toute periode deja facturee).
    SELECT c.statut INTO v_statut FROM public.contrats c WHERE c.id = NEW.contrat_id;
    IF v_statut IS DISTINCT FROM 'brouillon' THEN
      RAISE EXCEPTION 'Contrat % : une version se cree par un avenant (reprise de la grille)', coalesce(v_statut, 'inconnu')
        USING ERRCODE = '22023';
    END IF;
    RETURN NEW;
  END IF;
  SELECT c.statut INTO v_statut FROM public.contrats c WHERE c.id = OLD.contrat_id;
  IF v_statut IS DISTINCT FROM 'brouillon' AND OLD.date_effet <= current_date
     AND (NEW.date_effet IS DISTINCT FROM OLD.date_effet OR NEW.numero IS DISTINCT FROM OLD.numero
          OR NEW.contrat_id IS DISTINCT FROM OLD.contrat_id) THEN
    RAISE EXCEPTION 'Version en vigueur d''un contrat % : numero et date d''effet fixes ; creez un avenant', v_statut
      USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.garde_retour_brouillon()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path = ''
AS $$
BEGIN
  IF NOT public.appel_api() THEN RETURN NEW; END IF;
  IF TG_OP = 'UPDATE' AND OLD.statut <> 'brouillon' AND NEW.statut = 'brouillon' THEN
    RAISE EXCEPTION 'Un contrat % ne repasse pas en brouillon', OLD.statut USING ERRCODE = '22023';
  END IF;
  -- Un contrat ne sort du brouillon qu'avec au moins un tarif saisi : il nait
  -- donc brouillon (aucun tarif possible avant sa creation).
  IF NEW.statut IS DISTINCT FROM 'brouillon' AND (TG_OP = 'INSERT' OR OLD.statut = 'brouillon')
     AND NOT EXISTS (SELECT 1 FROM public.contrat_tarifs t JOIN public.contrat_versions v ON v.id = t.version_id
                      WHERE v.contrat_id = NEW.id) THEN
    RAISE EXCEPTION 'Contrat sans tarif : saisir le contrat initial et sa grille en brouillon avant de l''activer'
      USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.garde_saisie_site() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.garde_tarif_en_vigueur() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.garde_version_en_vigueur() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.garde_retour_brouillon() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 4. Motif au journal des contrats
-- ---------------------------------------------------------------------------

ALTER TABLE public.journal_contrats ADD COLUMN IF NOT EXISTS motif text;

CREATE OR REPLACE FUNCTION public.journaliser_contrats()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_ligne jsonb := to_jsonb(CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END);
  v_contrat uuid;
BEGIN
  v_contrat := CASE TG_TABLE_NAME
    WHEN 'contrats' THEN (v_ligne->>'id')::uuid
    WHEN 'contrat_versions' THEN (v_ligne->>'contrat_id')::uuid
    ELSE (SELECT cv.contrat_id FROM public.contrat_versions cv WHERE cv.id = (v_ligne->>'version_id')::uuid)
  END;
  INSERT INTO public.journal_contrats (table_cible, ligne_id, contrat_id, action, avant, apres, auteur, motif)
  VALUES (TG_TABLE_NAME, (v_ligne->>'id')::uuid, v_contrat, TG_OP,
    CASE WHEN TG_OP <> 'INSERT' THEN to_jsonb(OLD) END,
    CASE WHEN TG_OP <> 'DELETE' THEN to_jsonb(NEW) END,
    auth.uid(),
    nullif(current_setting('sigtb.motif', true), ''));
  RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.journaliser_contrats() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 5. Journal de la flotte : creation et modification d'un engin
-- ---------------------------------------------------------------------------

ALTER TABLE public.journal_flotte DROP CONSTRAINT IF EXISTS journal_flotte_action_check;
ALTER TABLE public.journal_flotte ADD CONSTRAINT journal_flotte_action_check
  CHECK (action IN ('propriete', 'suspension', 'remise_en_service', 'reforme', 'creation', 'modification'));
