/*
  # T2 (suite) : journaux des ecritures serveur restantes
  (lot T2, tickets T2-07, T2-09 a T2-14 ; decision proposee D-200)

  1. `journal_referentiels` : operations `archivage`, `demarrage`, `cloture`
     admises (documents d'engin, ordres de travail).
  2. `journal_referentiel_visible` : lecture du journal bornee au perimetre
     de site pour les nouvelles tables journalisees, avec la meme regle que
     leur RLS de lecture :
       - documents d'engin et plans preventifs : `vehicule_permis` de l'engin ;
       - ordres de travail : `ordre_travail_permis(site, engin)` ;
       - cuves de carburant et depots : `site_permis` du site ;
       - articles de stock, fiche societe, points de controle avant depart :
         sans restriction de site (referentiels non rattaches a un site,
         sans donnee personnelle) ;
       - reglages serveur et toute autre table : administrateur seulement.
     Les cas existants (chauffeurs, habilitations, sites, fermetures,
     distances, exigences) sont repris a l'identique.
  3. `journal_comptes` : actions `profil` (champs non sensibles d'un compte,
     modifier_profil_utilisateur) et `role` (changer_role_compte) ; colonnes
     `avant` et `apres` (jsonb). Pour un profil, seuls les noms des champs
     modifies sont journalises (pas de telephone ni de photo en clair).

  Additive et idempotente : contraintes CHECK elargies (sur-ensemble des
  valeurs admises), colonnes ajoutees par IF NOT EXISTS, fonction remplacee.
*/

ALTER TABLE public.journal_referentiels DROP CONSTRAINT IF EXISTS journal_referentiels_operation_check;
ALTER TABLE public.journal_referentiels ADD CONSTRAINT journal_referentiels_operation_check CHECK (operation IN (
  'creation', 'modification', 'statut', 'desactivation', 'reactivation',
  'levee', 'revocation', 'exigence', 'retrait_exigence',
  'archivage', 'demarrage', 'cloture'));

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
  v_engin uuid;
BEGIN
  IF p_table IN ('habilitations_requises', 'societe', 'points_controle_depart') THEN
    RETURN true;  -- parametrage sans donnee de site ni personnelle
  END IF;
  BEGIN
    v_id := p_ligne::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RETURN false;  -- reglages serveur (cle texte) : administrateur seulement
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
    WHEN 'vehicle_documents' THEN
      SELECT d.vehicle_id INTO v_engin FROM public.vehicle_documents d WHERE d.id = v_id;
      RETURN FOUND AND public.vehicule_permis(v_engin);
    WHEN 'maintenance_schedules' THEN
      SELECT s.vehicle_id INTO v_engin FROM public.maintenance_schedules s WHERE s.id = v_id;
      RETURN FOUND AND public.vehicule_permis(v_engin);
    WHEN 'maintenance_orders' THEN
      SELECT o.site_id, o.vehicle_id INTO v_site, v_engin FROM public.maintenance_orders o WHERE o.id = v_id;
      RETURN FOUND AND public.ordre_travail_permis(v_site, v_engin);
    WHEN 'stockages_carburant' THEN
      SELECT s.site_id INTO v_site FROM public.stockages_carburant s WHERE s.id = v_id;
      RETURN FOUND AND public.site_permis(v_site);
    WHEN 'warehouses' THEN
      SELECT w.site_id INTO v_site FROM public.warehouses w WHERE w.id = v_id;
      RETURN FOUND AND public.site_permis(v_site);
    WHEN 'stock_items' THEN
      RETURN EXISTS (SELECT 1 FROM public.stock_items i WHERE i.id = v_id);
    ELSE
      RETURN false;  -- organisations et toute autre table : administrateur seulement
  END CASE;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.journal_referentiel_visible(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.journal_referentiel_visible(text, text) TO authenticated, service_role;

ALTER TABLE public.journal_comptes ADD COLUMN IF NOT EXISTS avant jsonb;
ALTER TABLE public.journal_comptes ADD COLUMN IF NOT EXISTS apres jsonb;
ALTER TABLE public.journal_comptes DROP CONSTRAINT IF EXISTS journal_comptes_action_check;
ALTER TABLE public.journal_comptes ADD CONSTRAINT journal_comptes_action_check CHECK (action IN (
  'desactivation', 'reactivation', 'site', 'perimetre_global', 'site_retire', 'creation', 'profil', 'role'));
