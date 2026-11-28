/*
  # SIGTB ENTERPRISE — Lot 2 : ancre de tenancy par organisation (mode observation)

  Programme SIGTB ENTERPRISE (2026-11-28, audit docs/SIGTB_ENTERPRISE/AUDIT_LOT1_2026-11-28.md,
  §6 « écart majeur ») : l'isolation actuelle est site-centree (109 tables avec site_id,
  une seule avec organisation_id ; profils sans organisation) et l'administration est
  mono-client. Ce lot ajoute l'ancrage organisation SANS changer aucun comportement :
  aucune politique RLS existante n'est modifiee, rien ne se bloque — tout constat est
  journalise (mode observation). L'activation (policies bornees par organisation,
  is_admin borne) sera un lot suivant, apres periode d'observation et recette.

  1. `profiles.organisation_id` (additif, rempli depuis le site du profil ; les comptes
     sans site sont ranges par marqueur d'email de demonstration `@exemple.invalid`,
     les autres vers l'organisation reelle ; les cas non resolus restent NULL et sont
     constates par `verifier_tenancy()`). Index associe.
  2. Fonctions de lecture SECURITY DEFINER (search_path vide, STABLE) :
     `organisation_utilisateur()` (organisation du profil courant, NULL si non range),
     `est_admin_organisation(p_org)` (admin actif borne a SON organisation),
     `site_est_de_sorganisation(p_site, p_org)`.
  3. `journal_tenancy` append-only (declencheur anti-modification ; lecture admin) :
     constats d'observation, jamais un blocage.
  4. Observateurs : `profiles` (insertion/modification) et `affectations_sites`
     (insertion/modification de site) journalisent les perimetres qui traversent les
     organisations, les profils actifs sans organisation et les sites sans organisation.
  5. `verifier_tenancy()` : scan periodique (appellable par l'administrateur ou le
     service_role du futur Publisher Center), retourne le nombre de constats ecrits.
*/

-- 1. Colonne d'ancrage (additive)
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS organisation_id uuid REFERENCES public.organisations (id);
CREATE INDEX IF NOT EXISTS profiles_organisation_idx ON public.profiles (organisation_id);

-- Remplissage : depuis le site du profil, sinon par marqueur d'email de demonstration.
UPDATE public.profiles p
   SET organisation_id = s.organisation_id
  FROM public.sites s
 WHERE p.site_id = s.id
   AND p.organisation_id IS NULL
   AND s.organisation_id IS NOT NULL;

UPDATE public.profiles p
   SET organisation_id = o.id
  FROM public.organisations o
 WHERE p.organisation_id IS NULL
   AND p.site_id IS NULL
   AND p.email LIKE '%@exemple.invalid'
   AND o.raison_sociale LIKE '%(exemple)%';

UPDATE public.profiles p
   SET organisation_id = o.id
  FROM public.organisations o
 WHERE p.organisation_id IS NULL
   AND p.site_id IS NULL
   AND p.email NOT LIKE '%@exemple.invalid'
   AND o.raison_sociale = 'Kogon Mining SARL';
-- Les profils encore NULL ne sont PAS forces : mode observation, constat journalise.

-- 2. Fonctions de lecture bornees
CREATE OR REPLACE FUNCTION public.organisation_utilisateur()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT organisation_id FROM public.profiles WHERE id = auth.uid();
$$;

CREATE OR REPLACE FUNCTION public.est_admin_organisation(p_org uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
      FROM public.profiles
     WHERE id = auth.uid()
       AND role = 'admin'
       AND status = 'active'
       AND organisation_id = p_org
  );
$$;

CREATE OR REPLACE FUNCTION public.site_est_de_sorganisation(p_site uuid, p_org uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.sites WHERE id = p_site AND organisation_id = p_org
  );
$$;

REVOKE EXECUTE ON FUNCTION public.organisation_utilisateur() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.est_admin_organisation(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.site_est_de_sorganisation(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.organisation_utilisateur() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.est_admin_organisation(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.site_est_de_sorganisation(uuid, uuid) TO authenticated, service_role;

-- 3. Journal d'observation, append-only
CREATE TABLE IF NOT EXISTS public.journal_tenancy (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  constat_le timestamptz NOT NULL DEFAULT clock_timestamp(),
  sujet text NOT NULL,
  gravite text NOT NULL,
  constat text NOT NULL,
  contexte jsonb
);
ALTER TABLE public.journal_tenancy ENABLE ROW LEVEL SECURITY;
CREATE POLICY journal_tenancy_lecture ON public.journal_tenancy
  FOR SELECT USING (public.is_admin());

CREATE OR REPLACE FUNCTION public.garde_journal_tenancy()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'journal_tenancy est append-only : modification refusee';
END;
$$;

CREATE TRIGGER journal_tenancy_append_only
  BEFORE UPDATE OR DELETE ON public.journal_tenancy
  FOR EACH ROW EXECUTE FUNCTION public.garde_journal_tenancy();

REVOKE EXECUTE ON FUNCTION public.garde_journal_tenancy() FROM PUBLIC, anon, authenticated;

-- 4. Observateurs (journalisent, ne bloquent pas)
CREATE OR REPLACE FUNCTION public.observation_tenancy_profil()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.status = 'active' AND NEW.organisation_id IS NULL THEN
    INSERT INTO public.journal_tenancy (sujet, gravite, constat, contexte)
    VALUES ('profil', 'OBSERVATION',
            'Profil actif sans organisation : aucune politique ne change, constat consigne',
            jsonb_build_object('profil', NEW.id, 'email', NEW.email));
  END IF;
  IF NEW.site_id IS NOT NULL AND NEW.organisation_id IS NOT NULL
     AND NOT public.site_est_de_sorganisation(NEW.site_id, NEW.organisation_id) THEN
    INSERT INTO public.journal_tenancy (sujet, gravite, constat, contexte)
    VALUES ('profil', 'OBSERVATION',
            'Site du profil hors de son organisation (franchissement observe, non bloque)',
            jsonb_build_object('profil', NEW.id, 'site', NEW.site_id, 'organisation', NEW.organisation_id));
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS observation_tenancy_profil ON public.profiles;
CREATE TRIGGER observation_tenancy_profil
  AFTER INSERT OR UPDATE OF status, site_id, organisation_id ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.observation_tenancy_profil();

CREATE OR REPLACE FUNCTION public.observation_tenancy_affectation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT public.site_est_de_sorganisation(NEW.site_id,
      (SELECT organisation_id FROM public.profiles WHERE id = NEW.utilisateur)) THEN
    INSERT INTO public.journal_tenancy (sujet, gravite, constat, contexte)
    VALUES ('affectation', 'OBSERVATION',
            'Affectation vers un site d''une autre organisation (franchissement observe, non bloque)',
            jsonb_build_object('utilisateur', NEW.utilisateur, 'site', NEW.site_id,
                               'debut', NEW.debut, 'fin', NEW.fin));
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS observation_tenancy_affectation ON public.affectations_sites;
CREATE TRIGGER observation_tenancy_affectation
  AFTER INSERT OR UPDATE OF site_id ON public.affectations_sites
  FOR EACH ROW EXECUTE FUNCTION public.observation_tenancy_affectation();

-- 5. Scan periodique (constats, jamais un blocage)
CREATE OR REPLACE FUNCTION public.verifier_tenancy()
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_ecrits bigint := 0;
BEGIN
  IF NOT (public.is_admin() OR coalesce(current_setting('request.jwt.claim.role', true), '') = 'service_role') THEN
    RAISE EXCEPTION 'verifier_tenancy : administrateur ou service_role seulement';
  END IF;

  WITH e AS (
    INSERT INTO public.journal_tenancy (sujet, gravite, constat, contexte)
    SELECT 'profil', 'OBSERVATION',
           'Profil actif sans organisation (scan)',
           jsonb_build_object('profils', count(*), 'ids', json_agg(id))
      FROM public.profiles
     WHERE status = 'active' AND organisation_id IS NULL
    RETURNING 1
  ), s AS (
    INSERT INTO public.journal_tenancy (sujet, gravite, constat, contexte)
    SELECT 'site', 'OBSERVATION',
           'Sites sans organisation (scan)',
           jsonb_build_object('sites', count(*), 'ids', json_agg(id))
      FROM public.sites
     WHERE organisation_id IS NULL
    RETURNING 1
  ), a AS (
    INSERT INTO public.journal_tenancy (sujet, gravite, constat, contexte)
    SELECT 'perimetre', 'OBSERVATION',
           'Perimetres traversant plusieurs organisations (scan)',
           jsonb_build_object('profils', count(*),
             'ids', json_agg(DISTINCT pr.id))
      FROM public.profiles pr
     WHERE pr.organisation_id IS NOT NULL
       AND (
         (pr.site_id IS NOT NULL AND NOT public.site_est_de_sorganisation(pr.site_id, pr.organisation_id))
         OR EXISTS (
           SELECT 1 FROM public.affectations_sites af
            WHERE af.utilisateur = pr.id AND af.annulee_le IS NULL
              AND (af.fin IS NULL OR af.fin >= current_date)
              AND NOT public.site_est_de_sorganisation(af.site_id, pr.organisation_id)
         )
       )
    RETURNING 1
  )
  SELECT count(*) INTO v_ecrits FROM (SELECT * FROM e UNION ALL SELECT * FROM s UNION ALL SELECT * FROM a) q;

  RETURN v_ecrits;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.verifier_tenancy() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.verifier_tenancy() TO authenticated, service_role;

-- Les deux fonctions de declencheur ne sont appelables par personne : elles
-- ne s'executent que comme declencheurs (comme le proprietaire).
REVOKE EXECUTE ON FUNCTION public.observation_tenancy_profil() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.observation_tenancy_affectation() FROM PUBLIC, anon, authenticated;
