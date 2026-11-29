/*
  # SIGTB ENTERPRISE — borne de licence sur is_admin (suite du constat du 2026-11-29)

  Constat en production : avec la licence suspendue, un profil `admin` de
  l'organisation continuait de lire les donnees metier — les politiques de
  lecture portent `has_module_view(module) OR is_admin()`, et is_admin()
  etait hors de la porte de licence.

  Correction : `is_admin()` exige desormais que la licence de l'organisation
  du profil soit active (ou sans licence : comportement historique conserve ;
  grace acceptee). Un admin d'organisation suspendue, revoquee ou expiree
  hors grace n'est plus super-admin : il est soumis aux memes portes que les
  autres comptes de son organisation. Le compte editeur n'est pas concerne
  (est_editeur() = vrai est une identite hors licence).
  Ne change rien pour toute organisation non licenciee (KOGON avant semence,
  bases de demonstration vierges).
*/
CREATE OR REPLACE FUNCTION public.is_admin()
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
      AND (organisation_id IS NULL
           OR public.licence_module_permis(organisation_id, NULL))
  );
$$;
