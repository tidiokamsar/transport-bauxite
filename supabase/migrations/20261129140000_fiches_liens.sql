/*
  # Fiches liees aux modules metier (D-135)

  `creer_fiche_lien` cree une fiche d'un type metier (hors rotations, pointage
  et carburant, deja crees par leurs fonctions) et la rattache a l'objet du
  module qui la prepare : engin (vehicle_id), cuve (stockage_id), voyage
  (trip_id) ou poste (poste_id). Memes gardes que creer_fiche_metier, plus :
  - l'objet doit exister et appartenir au site de la fiche ;
  - le droit d'ecriture porte sur le module proprietaire du type.

  Aucune table nouvelle ; le cycle (impression, remise, retour, saisie,
  controle, validation) reste celui des fiches (D-089) et des fonctions
  metier (D-131 a D-134).
*/
CREATE OR REPLACE FUNCTION public.creer_fiche_lien(
  p_type text, p_date date, p_site_id uuid,
  p_vehicle_id uuid DEFAULT NULL, p_driver_id uuid DEFAULT NULL,
  p_agent text DEFAULT NULL, p_note text DEFAULT NULL,
  p_stockage_id uuid DEFAULT NULL, p_trip_id uuid DEFAULT NULL, p_poste_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid; v_numero text;
BEGIN
  IF p_type IN ('rotations', 'pointage_engins', 'carburant') THEN
    RAISE EXCEPTION 'Utiliser la preparation dediee pour ce type' USING ERRCODE = '22023';
  END IF;
  IF public.fiche_module(p_type) IS NULL THEN
    RAISE EXCEPTION 'Type de fiche inconnu : %', p_type USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_module_write(public.fiche_module(p_type)) THEN
    RAISE EXCEPTION 'Droit d''ecriture requis sur %', public.fiche_module(p_type) USING ERRCODE = '42501';
  END IF;
  IF p_date IS NULL OR p_site_id IS NULL THEN
    RAISE EXCEPTION 'Date et site requis' USING ERRCODE = '22023';
  END IF;
  IF NOT public.site_permis(p_site_id) THEN
    RAISE EXCEPTION 'Hors perimetre : site non autorise' USING ERRCODE = '42501';
  END IF;
  IF p_vehicle_id IS NOT NULL AND (NOT public.vehicule_permis(p_vehicle_id) OR NOT EXISTS (
       SELECT 1 FROM public.vehicles v WHERE v.id = p_vehicle_id AND (v.site_id IS NULL OR v.site_id = p_site_id))) THEN
    RAISE EXCEPTION 'Engin introuvable sur ce site' USING ERRCODE = '42501';
  END IF;
  IF p_stockage_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.stockages_carburant s WHERE s.id = p_stockage_id AND s.site_id = p_site_id) THEN
    RAISE EXCEPTION 'Cuve introuvable sur ce site' USING ERRCODE = '42501';
  END IF;
  IF p_trip_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.trips t WHERE t.id = p_trip_id AND public.voyage_permis(t.id)
          AND (t.departure_site_id = p_site_id OR t.arrival_site_id = p_site_id)) THEN
    RAISE EXCEPTION 'Voyage introuvable sur ce site' USING ERRCODE = '42501';
  END IF;
  IF p_poste_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.postes p WHERE p.id = p_poste_id AND p.site_id = p_site_id) THEN
    RAISE EXCEPTION 'Poste introuvable sur ce site' USING ERRCODE = '42501';
  END IF;

  v_numero := public.fiche_numero_suivant(p_type, p_date);
  INSERT INTO public.fiches_terrain (numero, type, date_fiche, site_id, vehicle_id, driver_id,
    agent, note, origine, etat, stockage_id, trip_id, poste_id)
  VALUES (v_numero, p_type, p_date, p_site_id, p_vehicle_id, p_driver_id,
    nullif(btrim(coalesce(p_agent, '')), ''), nullif(btrim(coalesce(p_note, '')), ''),
    'creation', 'preparee', p_stockage_id, p_trip_id, p_poste_id)
  RETURNING id INTO v_id;
  INSERT INTO public.fiches_journal (fiche_id, action, etat_apres, auteur)
  VALUES (v_id, 'creation', 'preparee', auth.uid());
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.creer_fiche_lien(text, date, uuid, uuid, uuid, text, text, uuid, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.creer_fiche_lien(text, date, uuid, uuid, uuid, text, text, uuid, uuid, uuid) TO authenticated, service_role;
