/*
  # SIGTB ENTERPRISE — Lot 2b : activation de la tenancy par organisation

  Suite de 20270105090000 (mode observation). Activation sans migration
  destructive ni changement de donnees :

  1. `site_permis(p_site)` : le site doit appartenir a l'organisation du profil
     (quand le profil en porte une). Point unique ou passent les politiques de
     lecture des 109 tables site-referencees : un compte ne peut desormais ni
     lire ni traverser une autre organisation, administrateur compris. Un
     profil SANS organisation garde le comportement D-038 exact
     (retrocompatibilite ; il reste constate par verifier_tenancy).
  2. `affecter_site` : une affectation vers un site d'une autre organisation
     est refusee (avant : observee seulement). Le refus reste journalise
     (gravite REFUS). Le corps historique devient `affecter_site_corps`.
  3. Bornes restrictives sur les tables racine (organisations, sites, profiles) :
     un administrateur ne modifie que les lignes de SON organisation. Les
     politiques permissives existantes ne sont pas modifiees — les politiques
     RESTRICTIVE se combinent en ET.
*/

-- 1. site_permis borne par l'organisation (derniere definition : 20261121140000)
CREATE OR REPLACE FUNCTION public.site_permis(p_site uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
      FROM public.profiles pr
     WHERE pr.id = auth.uid()
       AND pr.status = 'active'
       AND (pr.organisation_id IS NULL
            OR EXISTS (SELECT 1 FROM public.sites s
                        WHERE s.id = p_site
                          AND s.organisation_id = pr.organisation_id))
       AND (pr.site_id = p_site
            OR (pr.site_id IS NULL AND NOT pr.perimetre_affecte)
            OR (pr.perimetre_affecte AND public.affectation_en_cours(pr.id, p_site)))
  );
$$;

-- 2. Le corps historique d'affecter_site devient affecter_site_corps.
ALTER FUNCTION public.affecter_site(uuid, uuid, date, date, text)
  RENAME TO affecter_site_corps;

CREATE OR REPLACE FUNCTION public.affecter_site(
  p_utilisateur uuid, p_site uuid, p_debut date, p_fin date DEFAULT NULL, p_motif text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
  v_org_utilisateur uuid;
  v_org_site uuid;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Affectation des sites reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  SELECT organisation_id INTO v_org_utilisateur FROM public.profiles WHERE id = p_utilisateur;
  SELECT organisation_id INTO v_org_site FROM public.sites WHERE id = p_site;
  IF v_org_utilisateur IS NOT NULL AND v_org_site IS NOT NULL
     AND v_org_utilisateur <> v_org_site THEN
    INSERT INTO public.journal_tenancy (sujet, gravite, constat, contexte)
    VALUES ('affectation', 'REFUS',
            'Affectation cross-organisation refusee par le garde du Lot 2b',
            jsonb_build_object('utilisateur', p_utilisateur, 'site', p_site,
                               'organisation_utilisateur', v_org_utilisateur,
                               'organisation_site', v_org_site, 'motif', p_motif));
    RAISE EXCEPTION 'affecter_site : le site appartient a une autre organisation' USING ERRCODE = '42501';
  END IF;
  SELECT public.affecter_site_corps(p_utilisateur, p_site, p_debut, p_fin, p_motif) INTO v_id;
  RETURN v_id;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.affecter_site_corps(uuid, uuid, date, date, text)
  FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.affecter_site(uuid, uuid, date, date, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.affecter_site(uuid, uuid, date, date, text) TO authenticated;

-- 3. Bornes restrictives (se combinent en ET avec les politiques permissives)
CREATE POLICY tenancy_organisations_ecriture ON public.organisations
  AS RESTRICTIVE FOR UPDATE TO authenticated
  USING (id = public.organisation_utilisateur());

CREATE POLICY tenancy_sites_ecriture ON public.sites
  AS RESTRICTIVE FOR UPDATE TO authenticated
  USING (organisation_id IS NULL OR organisation_id = public.organisation_utilisateur());

CREATE POLICY tenancy_sites_creation ON public.sites
  AS RESTRICTIVE FOR INSERT TO authenticated
  WITH CHECK (organisation_id IS NULL OR organisation_id = public.organisation_utilisateur());

-- profiles : les ecritures passent par fonctions serveur (cliquet T2-15, aucune
-- politique d'ecriture autorisee sur la table). L'ancrage se fait par declencheur
-- BEFORE : un profil sans organisation recoit celle de son site ; un profil avec
-- un site hors de son organisation est constate par l'observateur (20270105090000)
-- et borne a la lecture par site_permis.
CREATE OR REPLACE FUNCTION public.lie_organisation_profil()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.organisation_id IS NULL AND NEW.site_id IS NOT NULL THEN
    SELECT organisation_id INTO NEW.organisation_id FROM public.sites WHERE id = NEW.site_id;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS lie_organisation_profil ON public.profiles;
CREATE TRIGGER lie_organisation_profil
  BEFORE INSERT OR UPDATE OF site_id, organisation_id ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.lie_organisation_profil();

REVOKE EXECUTE ON FUNCTION public.lie_organisation_profil() FROM PUBLIC, anon, authenticated;
