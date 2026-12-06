/*
  # R0 du recentrage : version de migration en double 20270113100000

  Constat (2026-12-06, lot R0) : deux fichiers portent la version
  20270113100000 :
    - 20270113100000_admin_borne_licence.sql (is_admin() bornee a la licence
      de l'organisation du profil) ;
    - 20270113100000_terrain_carburant_stock_pneus.sql (fonctions de saisie
      terrain du carburant, du stock et des pneus).
  `deploy/vps/appliquer-migrations.sh` enregistre une version une seule fois :
  sur une base ou la version etait deja enregistree au nom de
  terrain_carburant_stock_pneus, admin_borne_licence n'a jamais ete appliquee
  par le script. Constate en lecture : la production porte la borne (appliquee
  a la main) ; la recette ne la porte pas. Le rejeu (tous les fichiers) la
  porte.

  Correction additive : recreer is_admin() a l'identique de
  admin_borne_licence (CREATE OR REPLACE, idempotent). Sans effet en
  production et au rejeu ; aligne la recette et toute base construite par le
  script. Aucune migration existante n'est modifiee ni renommee.

  Le script d'application est corrige dans le meme lot : une version non
  enregistree applique desormais tous ses fichiers (cas d'une base neuve).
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
