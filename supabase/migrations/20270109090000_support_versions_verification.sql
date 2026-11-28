/*
  # SIGTB ENTERPRISE — Lots 6-7 : verification documentaire, Support Center,
  # Update Management Center

  1. `verifier_document(p_numero)` : service public de verification d'un
     document officiel (numero, empreinte SHA-256, statut, version, remplacement).
     Ne rend jamais les donnees du document — seulement ses faits de fiabilite.
     Callable sans compte (un tiers verifie une piece presentee par un client).
  2. Support Center : `demandes_support` (le client ouvre une demande),
     `interventions_support` (acces d'assistance TEMPORAIRE, motive, journalise,
     a date de fin — jamais de compte partage) ; `support_actif_pour(organisation)`
     dit si une assistance est en cours (les futurs outils d'assistance la
     consommeront).
  3. Update Management Center : `versions_editeur` (versions publiees, notes,
     correctif de securite), `deploiements_versions` (trace par environnement).
     Le depot automatique chez les clients reste interdit sans recette
     (regle du mandat) : les deploiements sont consignes, pas declenches.
*/

-- ─── 1. Verification documentaire ────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.verifier_document(p_numero text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v jsonb;
BEGIN
  SELECT jsonb_build_object(
           'numero', d.document_number,
           'trouve', true,
           'famille', d.famille,
           'statut', d.statut,
           'version_document', d.version_document,
           'empreinte_sha256', d.hash_final,
           'genere_le', d.genere_le,
           'archive_le', d.archive_le,
           'remplace_par', d.remplace_par
         )
    INTO v
    FROM public.documents d
   WHERE d.document_number = p_numero
   LIMIT 1;
  IF v IS NULL THEN
    RETURN jsonb_build_object('numero', p_numero, 'trouve', false);
  END IF;
  RETURN v;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.verifier_document(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.verifier_document(text) TO PUBLIC;

-- ─── 2. Support Center ───────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.demandes_support (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  organisation uuid NOT NULL REFERENCES public.organisations (id),
  sujet text NOT NULL,
  module text,
  priorite text NOT NULL DEFAULT 'normale',
  statut text NOT NULL DEFAULT 'ouverte',
  cree_par uuid REFERENCES auth.users (id),
  cree_le timestamptz NOT NULL DEFAULT clock_timestamp(),
  resolue_le timestamptz,
  note_resolution text
);

CREATE TABLE IF NOT EXISTS public.interventions_support (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  demande uuid REFERENCES public.demandes_support (id),
  organisation uuid NOT NULL REFERENCES public.organisations (id),
  motif text NOT NULL,
  accordee_par uuid REFERENCES auth.users (id),
  accordee_le timestamptz NOT NULL DEFAULT clock_timestamp(),
  expire_le timestamptz NOT NULL,
  terminee_le timestamptz
);

ALTER TABLE public.demandes_support ENABLE ROW LEVEL SECURITY;
CREATE POLICY demandes_support_lecture ON public.demandes_support
  FOR SELECT TO authenticated
  USING (public.est_editeur() OR organisation = public.organisation_utilisateur());
ALTER TABLE public.interventions_support ENABLE ROW LEVEL SECURITY;
CREATE POLICY interventions_support_lecture ON public.interventions_support
  FOR SELECT TO authenticated
  USING (public.est_editeur() OR organisation = public.organisation_utilisateur());

CREATE OR REPLACE FUNCTION public.demander_support(p_sujet text, p_module text, p_priorite text)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_org uuid; v_id uuid;
BEGIN
  v_org := public.organisation_utilisateur();
  IF v_org IS NULL THEN
    RAISE EXCEPTION 'demander_support : compte sans organisation' USING ERRCODE = '42501';
  END IF;
  INSERT INTO public.demandes_support (organisation, sujet, module, priorite, cree_par)
  VALUES (v_org, left(p_sujet, 300), left(coalesce(p_module, ''), 40),
          coalesce(p_priorite, 'normale'), auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.resoudre_demande_support(p_id uuid, p_note text)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.est_editeur() THEN
    RAISE EXCEPTION 'operation reservee a l''editeur' USING ERRCODE = '42501';
  END IF;
  UPDATE public.demandes_support
     SET statut = 'resolue', resolue_le = clock_timestamp(), note_resolution = left(p_note, 500)
   WHERE id = p_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.accorder_acces_support(
  p_organisation uuid, p_demande uuid, p_motif text, p_heures integer
)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid;
BEGIN
  IF NOT public.est_editeur() THEN
    RAISE EXCEPTION 'acces support : reserve a l''editeur' USING ERRCODE = '42501';
  END IF;
  IF coalesce(p_heures, 4) < 1 OR p_heures > 72 THEN
    RAISE EXCEPTION 'acces support : duree entre 1 et 72 heures' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.interventions_support (demande, organisation, motif, accordee_par, expire_le)
  VALUES (p_demande, p_organisation, left(p_motif, 300), auth.uid(),
          clock_timestamp() + make_interval(hours => coalesce(p_heures, 4)))
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.terminer_acces_support(p_id uuid)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.est_editeur() THEN
    RAISE EXCEPTION 'operation reservee a l''editeur' USING ERRCODE = '42501';
  END IF;
  UPDATE public.interventions_support SET terminee_le = clock_timestamp()
   WHERE id = p_id AND terminee_le IS NULL;
END;
$$;

CREATE OR REPLACE FUNCTION public.support_actif_pour(p_org uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.interventions_support
     WHERE organisation = p_org AND terminee_le IS NULL AND expire_le > clock_timestamp()
  );
$$;

REVOKE EXECUTE ON FUNCTION public.demander_support(text, text, text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.resoudre_demande_support(uuid, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.accorder_acces_support(uuid, uuid, text, integer) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.terminer_acces_support(uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.support_actif_pour(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.demander_support(text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.resoudre_demande_support(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.accorder_acces_support(uuid, uuid, text, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.terminer_acces_support(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.support_actif_pour(uuid) TO authenticated, service_role;

-- ─── 3. Update Management Center ─────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.versions_editeur (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version text UNIQUE NOT NULL,
  notes text NOT NULL,
  correctif_securite boolean NOT NULL DEFAULT false,
  publie_le timestamptz NOT NULL DEFAULT clock_timestamp(),
  publie_par uuid REFERENCES auth.users (id)
);

CREATE TABLE IF NOT EXISTS public.deploiements_versions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version text NOT NULL REFERENCES public.versions_editeur (version),
  environnement text NOT NULL,
  statut text NOT NULL DEFAULT 'planifie',
  fait_le timestamptz,
  fait_par uuid REFERENCES auth.users (id),
  UNIQUE (version, environnement)
);

ALTER TABLE public.versions_editeur ENABLE ROW LEVEL SECURITY;
CREATE POLICY versions_lecture ON public.versions_editeur
  FOR SELECT TO authenticated USING (true);
ALTER TABLE public.deploiements_versions ENABLE ROW LEVEL SECURITY;
CREATE POLICY deploiements_lecture ON public.deploiements_versions
  FOR SELECT TO authenticated
  USING (public.est_editeur() OR public.is_admin());

CREATE OR REPLACE FUNCTION public.publier_version(p_version text, p_notes text, p_correctif boolean)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.est_editeur() THEN
    RAISE EXCEPTION 'publier_version : reserve a l''editeur' USING ERRCODE = '42501';
  END IF;
  INSERT INTO public.versions_editeur (version, notes, correctif_securite, publie_par)
  VALUES (p_version, left(p_notes, 2000), coalesce(p_correctif, false), auth.uid())
  ON CONFLICT (version) DO UPDATE SET notes = EXCLUDED.notes,
                                      correctif_securite = EXCLUDED.correctif_securite;
END;
$$;

CREATE OR REPLACE FUNCTION public.consigner_deploiement(p_version text, p_environnement text, p_statut text)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT (public.est_editeur() OR public.is_admin()) THEN
    RAISE EXCEPTION 'consigner_deploiement : editeur ou administrateur' USING ERRCODE = '42501';
  END IF;
  INSERT INTO public.deploiements_versions (version, environnement, statut, fait_le, fait_par)
  VALUES (p_version, p_environnement, coalesce(p_statut, 'applique'), clock_timestamp(), auth.uid())
  ON CONFLICT (version, environnement) DO UPDATE SET statut = EXCLUDED.statut,
                                                     fait_le = clock_timestamp();
END;
$$;

REVOKE EXECUTE ON FUNCTION public.publier_version(text, text, boolean) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.consigner_deploiement(text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.publier_version(text, text, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.consigner_deploiement(text, text, text) TO authenticated;
