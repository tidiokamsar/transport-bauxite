-- =====================================================================
-- R2, contre-revue de securite du 2026-12-07 (constat 1, majeur) :
-- une CORRECTION de prise de poste ne peut pas antidater la ligne qui
-- remplace. Auparavant, enregistrer_prise_poste_hse validait effectue_le
-- contre now() et la fenetre du quart, mais jamais contre la ligne
-- remplacee : un agent pouvait « lever » une inaptitude avec une heure
-- reelle anterieure a la constatation d'inaptitude, et hse_aptitude_calculee
-- faisait alors disparaitre l'inaptitude a une heure ou elle tenait encore
-- (depart antidate blanchi a posteriori). Regle du serveur (D-279) : la
-- ligne remplacante est posterieure a la ligne remplacee — une correction
-- est saisie apres ce qu'elle corrige.
-- Porte un TRIGGER d'insertion (et non une reprise de la fonction) : la
-- regle vaut pour toute voie d'ecriture, y compris la tablette (R6).
--
-- Additive et idempotente (DROP TRIGGER IF EXISTS, CREATE OR REPLACE).
-- Retour arriere : revert (le garde n'a aucune donnee propre).
-- =====================================================================

CREATE OR REPLACE FUNCTION public.garde_prise_poste_antidate() RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.remplace_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.hse_prises_poste p
                  WHERE p.id = NEW.remplace_id AND NEW.effectue_le < p.effectue_le) THEN
    RAISE EXCEPTION 'Correction de prise de poste : heure reelle posterieure a la ligne remplacee requise'
      USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.garde_prise_poste_antidate() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.garde_prise_poste_antidate() TO authenticated, service_role;

DROP TRIGGER IF EXISTS garde_prise_poste_antidate ON public.hse_prises_poste;
CREATE TRIGGER garde_prise_poste_antidate BEFORE INSERT ON public.hse_prises_poste
  FOR EACH ROW EXECUTE FUNCTION public.garde_prise_poste_antidate();

COMMENT ON FUNCTION public.garde_prise_poste_antidate() IS
  'D-279 (contre-revue du 2026-12-07) : une ligne remplacante d''une prise de poste est posterieure a la ligne remplacee ; sinon une levee antidatee ferait disparaitre une inaptitude a une heure ou elle tenait encore.';
