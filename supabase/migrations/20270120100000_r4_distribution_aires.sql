-- =====================================================================
-- R4 (kit 07_FICHES_TERRAIN, 08_INDICATEURS) — cycle 2 : distribution par
-- la citerne et indicateurs de revenu.
-- (4) Distribution : aire autorisee (referentiel infrastructures_site, aire
--     marquee), stationnement de la citerne (position ouverte unique),
--     gardes a la ligne de distribution depuis une citerne mobile : aire
--     requise a l'heure de la distribution ; camion a l'arret (meme
--     immobilise) servi ; camion en mouvement refuse ; camion charge ou
--     bloque HSE refuse sauf derogation HSE ACCORDEE au prealable par un
--     compte habilite hse (derogations_distribution_hse, accorder_derogation_
--     distribution_hse), different du saisisseur ; sortie d'aire tracee.
--     Revue R4 : les gardes sont portees par un declencheur de
--     fiches_carburant_lignes (toutes les saisies : cycle, gabarit FC D-140,
--     saisie directe D-028) et la sortie de stock d'une citerne mobile sans
--     ligne de fiche (plein direct) est refusee par un declencheur differe de
--     mouvements_carburant.
-- (5) Indicateurs : v_revenu_admis (tonnage retenu par la reconciliation x
--     tarif tonne du contrat CLIENT applicable a la date du voyage, meme regle
--     que generer_facture) et v_manque_a_gagner par motif.
--
-- Additive et idempotente. Retour arriere : revert (les definitions
-- precedentes sont dans 20261121215000 et 20261115230000).
-- =====================================================================

ALTER TABLE public.infrastructures_site ADD COLUMN IF NOT EXISTS aire_distribution boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN public.infrastructures_site.aire_distribution IS
  'D-280 (R4) : aire de distribution de carburant autorisee pour les citernes mobiles ; une aire hors service ne compte pas.';

-- Stationnement d'une citerne mobile : une position ouverte par citerne.
CREATE TABLE IF NOT EXISTS public.positions_citerne (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  stockage_id uuid NOT NULL REFERENCES public.stockages_carburant(id),
  aire_id uuid NOT NULL REFERENCES public.infrastructures_site(id),
  depuis timestamptz NOT NULL,
  jusqu_a timestamptz,
  note text CHECK (note IS NULL OR char_length(note) <= 500),
  saisi_par uuid REFERENCES auth.users(id),
  saisi_le timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT positions_citerne_periode CHECK (jusqu_a IS NULL OR jusqu_a > depuis)
);
CREATE UNIQUE INDEX IF NOT EXISTS ux_positions_citerne_ouverte ON public.positions_citerne (stockage_id) WHERE jusqu_a IS NULL;
COMMENT ON INDEX public.ux_positions_citerne_ouverte IS
  'D-280 (R4) : une seule position ouverte par citerne mobile.';
CREATE INDEX IF NOT EXISTS idx_positions_citerne ON public.positions_citerne (stockage_id, jusqu_a);

ALTER TABLE public.positions_citerne ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.positions_citerne FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.positions_citerne TO authenticated, service_role;
DROP POLICY IF EXISTS lecture ON public.positions_citerne;
CREATE POLICY lecture ON public.positions_citerne FOR SELECT TO authenticated
  USING (public.has_module_view('fuel')
         AND EXISTS (SELECT 1 FROM public.stockages_carburant s WHERE s.id = stockage_id AND public.site_permis(s.site_id)));
COMMENT ON TABLE public.positions_citerne IS
  'D-280 (R4) : stationnement d''une citerne mobile dans une aire (une seule position ouverte par citerne) ; la distribution exige la position ouverte sur une aire autorisee.';

CREATE OR REPLACE FUNCTION public.stationner_citerne(p_stockage_id uuid, p_aire_id uuid, p_depuis timestamptz, p_note text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s public.stockages_carburant := public.stockage_ecrivable(p_stockage_id);
        i public.infrastructures_site; o public.positions_citerne; v_id uuid;
BEGIN
  IF NOT public.has_module_write('fuel') THEN
    RAISE EXCEPTION 'Droit d''ecriture carburant requis (stationnement de la citerne)' USING ERRCODE = '42501';
  END IF;
  IF s.type IS DISTINCT FROM 'citerne_mobile' THEN
    RAISE EXCEPTION 'Stationnement : seule une citerne mobile se stationne dans une aire' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO i FROM public.infrastructures_site WHERE id = p_aire_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Aire requise' USING ERRCODE = '22023';
  END IF;
  IF i.site_id IS DISTINCT FROM s.site_id OR NOT public.site_permis(i.site_id) THEN
    RAISE EXCEPTION 'Aire hors de votre perimetre ou d''un autre site' USING ERRCODE = '42501';
  END IF;
  IF NOT i.aire_distribution OR i.statut <> 'en_service' THEN
    RAISE EXCEPTION 'Aire % : pas une aire de distribution en service', i.libelle USING ERRCODE = '22023';
  END IF;
  IF p_depuis IS NULL OR p_depuis > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'Heure de stationnement requise, pas dans le futur' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.position_citerne.' || s.id::text, 0));
  -- Revue R4 : re-scan dans l'aire ou la citerne est deja stationnee =
  -- position ouverte inchangee (idempotent) ; jamais d'heure anterieure ou
  -- egale a la derniere position connue (l'historique ne se reecrit pas).
  SELECT * INTO o FROM public.positions_citerne WHERE stockage_id = s.id AND jusqu_a IS NULL;
  IF FOUND AND o.aire_id = p_aire_id THEN
    RETURN o.id;
  END IF;
  IF EXISTS (SELECT 1 FROM public.positions_citerne x WHERE x.stockage_id = s.id
              AND (x.depuis >= p_depuis OR x.jusqu_a > p_depuis)) THEN
    RAISE EXCEPTION 'Stationnement anterieur a la derniere position connue de la citerne : saisir l''heure reelle' USING ERRCODE = '22023';
  END IF;
  -- Contre-revue du 2026-12-07 : la position en cours ne se ferme pas avant
  -- une distribution deja saisie dans son aire (garde de retirer_citerne_aire).
  IF o.id IS NOT NULL AND EXISTS (SELECT 1 FROM public.fiches_carburant_lignes l
              WHERE l.stockage_id = s.id AND l.aire_id = o.aire_id AND l.distribue_le >= p_depuis) THEN
    RAISE EXCEPTION 'Stationnement anterieur a une distribution deja saisie dans l''aire precedente : saisir l''heure reelle' USING ERRCODE = '22023';
  END IF;
  UPDATE public.positions_citerne SET jusqu_a = p_depuis WHERE stockage_id = s.id AND jusqu_a IS NULL;
  INSERT INTO public.positions_citerne (stockage_id, aire_id, depuis, note, saisi_par)
  VALUES (s.id, p_aire_id, p_depuis, nullif(btrim(coalesce(p_note, '')), ''), auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.stationner_citerne(uuid, uuid, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.stationner_citerne(uuid, uuid, timestamptz, text) TO authenticated, service_role;
COMMENT ON FUNCTION public.stationner_citerne(uuid, uuid, timestamptz, text) IS
  'D-280 (R4) : stationne la citerne mobile dans une aire de distribution en service (ferme la position precedente a cette heure) ; re-scan dans la meme aire sans effet ; heure anterieure a la derniere position refusee.';

-- Revue R4 : sortie d'aire a l'heure reelle (la citerne part en route).
CREATE OR REPLACE FUNCTION public.retirer_citerne_aire(p_stockage_id uuid, p_jusqu_a timestamptz, p_note text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s public.stockages_carburant := public.stockage_ecrivable(p_stockage_id); o public.positions_citerne;
BEGIN
  IF NOT public.has_module_write('fuel') THEN
    RAISE EXCEPTION 'Droit d''ecriture carburant requis (sortie d''aire de la citerne)' USING ERRCODE = '42501';
  END IF;
  IF p_jusqu_a IS NULL OR p_jusqu_a > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'Heure de sortie d''aire requise, pas dans le futur' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.position_citerne.' || s.id::text, 0));
  SELECT * INTO o FROM public.positions_citerne WHERE stockage_id = s.id AND jusqu_a IS NULL FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Citerne % : aucun stationnement en cours', s.code USING ERRCODE = '22023';
  END IF;
  IF p_jusqu_a <= o.depuis THEN
    RAISE EXCEPTION 'Sortie d''aire anterieure au stationnement : saisir l''heure reelle' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.fiches_carburant_lignes l WHERE l.stockage_id = s.id AND l.distribue_le >= p_jusqu_a
              AND l.aire_id = o.aire_id) THEN
    RAISE EXCEPTION 'Sortie d''aire anterieure a une distribution deja saisie dans cette aire' USING ERRCODE = '22023';
  END IF;
  UPDATE public.positions_citerne SET jusqu_a = p_jusqu_a,
    note = nullif(concat_ws(' / ', note, nullif(btrim(coalesce(p_note, '')), '')), '')
   WHERE id = o.id;
  RETURN o.id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.retirer_citerne_aire(uuid, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.retirer_citerne_aire(uuid, timestamptz, text) TO authenticated, service_role;
COMMENT ON FUNCTION public.retirer_citerne_aire(uuid, timestamptz, text) IS
  'D-280 (R4, revue) : sortie d''aire de la citerne mobile a l''heure reelle ; au-dela, toute distribution est refusee jusqu''au prochain stationnement.';

-- Ligne de distribution : derogation HSE (autorisee par un autre compte habilite).
ALTER TABLE public.fiches_carburant_lignes ADD COLUMN IF NOT EXISTS derogation_hse_par uuid REFERENCES public.profiles(id);
ALTER TABLE public.fiches_carburant_lignes ADD COLUMN IF NOT EXISTS derogation_hse_motif text
  CHECK (derogation_hse_motif IS NULL OR char_length(derogation_hse_motif) <= 500);
ALTER TABLE public.fiches_carburant_lignes ADD COLUMN IF NOT EXISTS derogation_id uuid;
ALTER TABLE public.fiches_carburant_lignes ADD COLUMN IF NOT EXISTS aire_id uuid REFERENCES public.infrastructures_site(id);
COMMENT ON COLUMN public.fiches_carburant_lignes.aire_id IS
  'D-280 (R4, revue) : aire de distribution ou la citerne mobile etait stationnee a l''heure de la distribution (renseignee par le serveur) ; NULL pour une cuve fixe.';
COMMENT ON COLUMN public.fiches_carburant_lignes.derogation_hse_par IS
  'D-280 (R4) : compte habilite hse, different du saisisseur, auteur de la derogation qui autorise la distribution sur un camion charge ou bloque HSE ; renseigne par le serveur ; NULL sans derogation.';
COMMENT ON COLUMN public.fiches_carburant_lignes.derogation_hse_motif IS
  'D-280 (R4) : motif de la derogation HSE ; requis avec derogation_hse_par.';

-- Revue R4 : la derogation n'est plus une simple mention du saisisseur ; le
-- compte habilite hse l'accorde lui-meme, pour un engin et une fenetre
-- horaire, avec motif. Aucune suppression : annulation motivee.
CREATE TABLE IF NOT EXISTS public.derogations_distribution_hse (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  vehicle_id uuid NOT NULL REFERENCES public.vehicles(id),
  debut timestamptz NOT NULL,
  fin timestamptz NOT NULL,
  motif text NOT NULL CHECK (char_length(btrim(motif)) BETWEEN 1 AND 500),
  accordee_par uuid NOT NULL REFERENCES auth.users(id),
  accordee_le timestamptz NOT NULL DEFAULT now(),
  annulee_le timestamptz,
  annulee_par uuid REFERENCES auth.users(id),
  motif_annulation text CHECK (motif_annulation IS NULL OR char_length(motif_annulation) <= 500),
  CONSTRAINT derogations_distribution_hse_periode CHECK (fin > debut AND fin <= debut + interval '12 hours'),
  CONSTRAINT derogations_distribution_hse_annulation CHECK ((annulee_le IS NULL) = (annulee_par IS NULL))
);
CREATE INDEX IF NOT EXISTS idx_derogations_distribution_hse ON public.derogations_distribution_hse (vehicle_id, debut);
ALTER TABLE public.derogations_distribution_hse ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.derogations_distribution_hse FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.derogations_distribution_hse TO authenticated, service_role;
DROP POLICY IF EXISTS lecture ON public.derogations_distribution_hse;
CREATE POLICY lecture ON public.derogations_distribution_hse FOR SELECT TO authenticated
  USING ((public.has_module_view('hse') OR public.has_module_view('fuel') OR public.is_admin())
         AND public.vehicule_permis(vehicle_id));
COMMENT ON TABLE public.derogations_distribution_hse IS
  'D-280 (R4, revue) : derogation HSE accordee par un compte habilite hse pour ravitailler un camion charge ou bloque HSE (jamais un camion en mouvement), sur une fenetre de 12 h au plus ; ecrite par accorder_derogation_distribution_hse, annulee (jamais supprimee) par annuler_derogation_distribution_hse.';

CREATE OR REPLACE FUNCTION public.accorder_derogation_distribution_hse(
  p_vehicle_id uuid, p_motif text, p_debut timestamptz DEFAULT now(), p_fin timestamptz DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_fin timestamptz := coalesce(p_fin, p_debut + interval '2 hours'); v_id uuid;
BEGIN
  IF NOT public.has_module_write('hse') THEN
    RAISE EXCEPTION 'Droit d''ecriture HSE requis (derogation de distribution)' USING ERRCODE = '42501';
  END IF;
  IF p_vehicle_id IS NULL OR NOT public.vehicule_permis(p_vehicle_id)
     OR NOT EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = p_vehicle_id) THEN
    RAISE EXCEPTION 'Engin introuvable dans votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Motif de la derogation requis' USING ERRCODE = '22023';
  END IF;
  IF p_debut IS NULL OR v_fin <= p_debut OR v_fin > p_debut + interval '12 hours'
     OR p_debut < now() - interval '24 hours' THEN
    RAISE EXCEPTION 'Fenetre de derogation : debut au plus 24 h dans le passe, fin apres le debut, 12 h au plus'
      USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.derogations_distribution_hse (vehicle_id, debut, fin, motif, accordee_par)
  VALUES (p_vehicle_id, p_debut, v_fin, btrim(p_motif), auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.accorder_derogation_distribution_hse(uuid, text, timestamptz, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.accorder_derogation_distribution_hse(uuid, text, timestamptz, timestamptz) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.annuler_derogation_distribution_hse(p_id uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE d public.derogations_distribution_hse;
BEGIN
  IF NOT public.has_module_write('hse') THEN
    RAISE EXCEPTION 'Droit d''ecriture HSE requis (derogation de distribution)' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO d FROM public.derogations_distribution_hse WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.vehicule_permis(d.vehicle_id) THEN
    RAISE EXCEPTION 'Derogation introuvable dans votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF d.annulee_le IS NOT NULL THEN
    RAISE EXCEPTION 'Derogation deja annulee' USING ERRCODE = '22023';
  END IF;
  IF nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Motif d''annulation requis' USING ERRCODE = '22023';
  END IF;
  UPDATE public.derogations_distribution_hse SET annulee_le = now(), annulee_par = auth.uid(),
    motif_annulation = btrim(p_motif) WHERE id = p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.annuler_derogation_distribution_hse(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.annuler_derogation_distribution_hse(uuid, text) TO authenticated, service_role;

-- Reprise de saisir_ligne_carburant (20261121215000) avec les colonnes de
-- derogation ; les gardes de la citerne mobile sont dans le declencheur
-- fiches_carburant_lignes_garde_citerne (revue R4 : toutes les saisies).
CREATE OR REPLACE FUNCTION public.saisir_ligne_carburant(p_fiche_id uuid, p_rang integer, p_ligne jsonb,
  p_motif_correction text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  f public.fiches_terrain := public.fiche_saisissable(p_fiche_id, 'carburant');
  l public.fiches_carburant_lignes; n public.fiches_carburant_lignes; s public.stockages_carburant;
BEGIN
  IF p_rang IS NULL OR p_rang <= 0 OR p_ligne IS NULL OR jsonb_typeof(p_ligne) <> 'object' THEN
    RAISE EXCEPTION 'Rang positif et ligne (objet) requis' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.fiches_carburant_lignes x WHERE x.fiche_id = p_fiche_id AND x.origine = 'saisir_carburant')
     OR EXISTS (SELECT 1 FROM public.fuel_transactions ft WHERE ft.reference LIKE f.numero || '-%') THEN
    RAISE EXCEPTION 'Fiche % deja saisie par la saisie directe (D-028) : ses pleins sont au registre', f.numero USING ERRCODE = '22023';
  END IF;
  n.fiche_id := p_fiche_id; n.rang := p_rang;
  n.vehicle_id := nullif(p_ligne ->> 'vehicle_id', '')::uuid;
  n.driver_id := nullif(p_ligne ->> 'driver_id', '')::uuid;
  n.stockage_id := coalesce(nullif(p_ligne ->> 'stockage_id', '')::uuid, f.stockage_id);
  n.distribue_le := nullif(p_ligne ->> 'distribue_le', '')::timestamptz;
  n.litres := nullif(p_ligne ->> 'litres', '')::numeric;
  n.index_pompe_debut := nullif(p_ligne ->> 'index_pompe_debut', '')::numeric;
  n.index_pompe_fin := nullif(p_ligne ->> 'index_pompe_fin', '')::numeric;
  n.agent_distributeur := coalesce(nullif(btrim(coalesce(p_ligne ->> 'agent_distributeur', '')), ''), f.agent);
  n.compteur_km := nullif(p_ligne ->> 'compteur_km', '')::numeric;
  n.horametre := nullif(p_ligne ->> 'horametre', '')::numeric;
  n.destinataire_confirme := coalesce((p_ligne ->> 'destinataire_confirme')::boolean, false);
  n.destinataire_nom := nullif(btrim(coalesce(p_ligne ->> 'destinataire_nom', '')), '');
  n.observations := nullif(btrim(coalesce(p_ligne ->> 'observations', '')), '');
  n.derogation_hse_par := nullif(p_ligne ->> 'derogation_hse_par', '')::uuid;
  n.derogation_hse_motif := nullif(btrim(coalesce(p_ligne ->> 'derogation_hse_motif', '')), '');
  IF n.vehicle_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = n.vehicle_id) THEN
    RAISE EXCEPTION 'Engin destinataire requis' USING ERRCODE = '22023';
  END IF;
  IF f.vehicle_id IS NOT NULL AND f.vehicle_id <> n.vehicle_id THEN
    RAISE EXCEPTION 'Mauvais engin : la fiche % porte sur un autre engin', f.numero USING ERRCODE = '22023';
  END IF;
  IF NOT public.vehicule_permis(n.vehicle_id) THEN
    RAISE EXCEPTION 'Hors perimetre : engin d''un autre site' USING ERRCODE = '42501';
  END IF;
  IF n.litres IS NULL OR n.litres <= 0 THEN
    RAISE EXCEPTION 'Quantite en litres positive requise' USING ERRCODE = '22023';
  END IF;
  IF n.distribue_le IS NULL OR n.distribue_le > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'Date et heure de distribution requises, pas dans le futur' USING ERRCODE = '22023';
  END IF;
  IF n.stockage_id IS NULL THEN
    RAISE EXCEPTION 'Cuve source requise : la distribution passe par le registre carburant' USING ERRCODE = '22023';
  END IF;
  s := public.stockage_ecrivable(n.stockage_id);
  IF s.site_id <> f.site_id THEN
    RAISE EXCEPTION 'Cuve % hors du site de la fiche', s.code USING ERRCODE = '22023';
  END IF;
  IF n.index_pompe_debut IS NOT NULL AND n.index_pompe_fin IS NOT NULL AND n.index_pompe_fin < n.index_pompe_debut THEN
    RAISE EXCEPTION 'Index de pompe incoherents (fin inferieure au debut)' USING ERRCODE = '22023';
  END IF;
  -- D-280 (R4) : aire autorisee, camion en mouvement, charge ou bloque HSE
  -- et derogation : declencheur fiches_carburant_lignes_garde_citerne.

  SELECT * INTO l FROM public.fiches_carburant_lignes WHERE fiche_id = p_fiche_id AND rang = p_rang;
  IF FOUND THEN
    IF (l.vehicle_id, l.driver_id, l.stockage_id, l.distribue_le, l.litres, l.index_pompe_debut, l.index_pompe_fin,
        l.agent_distributeur, l.compteur_km, l.horametre, l.destinataire_confirme, l.destinataire_nom, l.observations,
        l.derogation_hse_par)
       IS NOT DISTINCT FROM
       (n.vehicle_id, n.driver_id, n.stockage_id, n.distribue_le, n.litres, n.index_pompe_debut, n.index_pompe_fin,
        n.agent_distributeur, n.compteur_km, n.horametre, n.destinataire_confirme, n.destinataire_nom, n.observations,
        coalesce(n.derogation_hse_par, l.derogation_hse_par)) THEN
      RETURN l.id;
    END IF;
    IF nullif(btrim(coalesce(p_motif_correction, '')), '') IS NULL THEN
      RAISE EXCEPTION 'Ligne % deja saisie : motif de correction obligatoire', p_rang USING ERRCODE = '22023';
    END IF;
    UPDATE public.fiches_carburant_lignes SET vehicle_id = n.vehicle_id, driver_id = n.driver_id, stockage_id = n.stockage_id,
      distribue_le = n.distribue_le, litres = n.litres, index_pompe_debut = n.index_pompe_debut,
      index_pompe_fin = n.index_pompe_fin, agent_distributeur = n.agent_distributeur, compteur_km = n.compteur_km,
      horametre = n.horametre, destinataire_confirme = n.destinataire_confirme, destinataire_nom = n.destinataire_nom,
      observations = n.observations, derogation_hse_par = n.derogation_hse_par, derogation_hse_motif = n.derogation_hse_motif,
      modifie_par = auth.uid(), modifie_le = now()
     WHERE id = l.id;
    PERFORM public.fiche_marquer_saisie(p_fiche_id, 'correction_ligne_carburant',
      jsonb_build_object('rang', p_rang, 'avant', to_jsonb(l) - ARRAY['id', 'fiche_id'], 'motif', btrim(p_motif_correction)));
    PERFORM public.fiche_journaliser(p_fiche_id, 'correction', NULL, p_motif_correction, jsonb_build_object('rang', p_rang));
    RETURN l.id;
  END IF;
  INSERT INTO public.fiches_carburant_lignes (fiche_id, rang, vehicle_id, driver_id, stockage_id, distribue_le, litres,
    index_pompe_debut, index_pompe_fin, agent_distributeur, compteur_km, horametre, destinataire_confirme,
    destinataire_nom, observations, derogation_hse_par, derogation_hse_motif, origine, saisi_par)
  VALUES (p_fiche_id, p_rang, n.vehicle_id, n.driver_id, n.stockage_id, n.distribue_le, n.litres, n.index_pompe_debut,
    n.index_pompe_fin, n.agent_distributeur, n.compteur_km, n.horametre, n.destinataire_confirme, n.destinataire_nom,
    n.observations, n.derogation_hse_par, n.derogation_hse_motif, 'cycle', auth.uid())
  RETURNING id INTO l.id;
  PERFORM public.fiche_marquer_saisie(p_fiche_id, 'saisie_ligne_carburant', jsonb_build_object('rang', p_rang));
  RETURN l.id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.saisir_ligne_carburant(uuid, integer, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.saisir_ligne_carburant(uuid, integer, jsonb, text) TO authenticated, service_role;

-- Revue R4 : gardes de la citerne mobile sur TOUTE ligne de distribution
-- (saisir_ligne_carburant, saisir_fiche_carburant au gabarit D-140,
-- saisir_carburant D-028), a l'heure de la distribution (D-280) :
--   - la citerne est stationnee dans une aire de distribution en service ;
--     l'aire est gardee sur la ligne ;
--   - kit 06 etape 9 : la citerne ravitaille une benne a l'arret (immobilisee,
--     y compris en panne) sans formalite ; un camion en mouvement (voyage en
--     transit a cette heure, d'apres le journal des voyages) est refuse, meme
--     avec derogation ;
--   - kit 07 : un camion charge (chargement en cours, charge, pese, a
--     destination, en dechargement, ou voyage interrompu charge) ou bloque HSE
--     ne recoit rien sans derogation HSE accordee pour lui et couvrant l'heure,
--     par un autre compte que le saisisseur ; la ligne garde la derogation.
-- Limite consignee (D-280) : sans GPS (R5), une benne vide qui roule hors
-- voyage n'est pas detectee ; le blocage HSE est celui de l'heure de saisie.
CREATE OR REPLACE FUNCTION public.fiches_carburant_lignes_garde_citerne()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_type text; v_saisisseur uuid := coalesce(NEW.saisi_par, auth.uid()); d public.derogations_distribution_hse;
        v_aire uuid; v_etat text; v_etat_avant text; v_charge boolean := false;
BEGIN
  IF TG_OP = 'UPDATE' AND (NEW.vehicle_id, NEW.stockage_id, NEW.distribue_le, NEW.derogation_hse_par)
       IS NOT DISTINCT FROM (OLD.vehicle_id, OLD.stockage_id, OLD.distribue_le, OLD.derogation_hse_par) THEN
    NEW.aire_id := OLD.aire_id; NEW.derogation_id := OLD.derogation_id;
    NEW.derogation_hse_motif := OLD.derogation_hse_motif;
    RETURN NEW;
  END IF;
  SELECT s.type INTO v_type FROM public.stockages_carburant s WHERE s.id = NEW.stockage_id;
  IF v_type IS DISTINCT FROM 'citerne_mobile' THEN
    NEW.aire_id := NULL;
    RETURN NEW;
  END IF;
  SELECT pc.aire_id INTO v_aire
    FROM public.positions_citerne pc
    JOIN public.infrastructures_site i ON i.id = pc.aire_id
   WHERE pc.stockage_id = NEW.stockage_id AND pc.depuis <= NEW.distribue_le
     AND (pc.jusqu_a IS NULL OR pc.jusqu_a > NEW.distribue_le)
     AND i.aire_distribution AND i.statut = 'en_service'
   LIMIT 1;
  IF NEW.distribue_le IS NULL OR v_aire IS NULL THEN
    RAISE EXCEPTION 'Distribution hors aire autorisee : stationner la citerne dans une aire de distribution autorisee' USING ERRCODE = '22023';
  END IF;
  NEW.aire_id := v_aire;
  NEW.derogation_id := NULL;
  IF NEW.vehicle_id IS NOT NULL THEN
    -- Etat du camion a l'heure de la distribution : dernier evenement de ses voyages.
    SELECT e.etat_apres, e.etat_avant INTO v_etat, v_etat_avant
      FROM public.trip_events e JOIN public.trips t ON t.id = e.trip_id
     WHERE t.vehicle_id = NEW.vehicle_id AND e.survenu_le <= NEW.distribue_le
     ORDER BY e.survenu_le DESC, e.enregistre_le DESC
     LIMIT 1;
    IF v_etat = 'IN_TRANSIT' THEN
      RAISE EXCEPTION 'Distribution refusee : camion en mouvement (voyage en transit a l''heure de la distribution)' USING ERRCODE = '22023';
    END IF;
    v_charge := v_etat IN ('LOADING', 'LOADED', 'WEIGHED_OUT', 'AT_DESTINATION', 'UNLOADING')
                OR (v_etat = 'INTERRUPTED'
                    AND v_etat_avant IN ('LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING'));
  END IF;
  IF NEW.vehicle_id IS NOT NULL AND (coalesce(v_charge, false) OR EXISTS (SELECT 1 FROM public.blocage_hse(NEW.vehicle_id))) THEN
    SELECT * INTO d FROM public.derogations_distribution_hse x
     WHERE x.vehicle_id = NEW.vehicle_id AND x.annulee_le IS NULL
       AND x.debut <= NEW.distribue_le AND x.fin >= NEW.distribue_le
       AND x.accordee_par IS DISTINCT FROM v_saisisseur
       -- Contre-revue du 2026-12-07 : ni l'auteur de l'ecriture en cours, ni
       -- celui d'une correction (jamais d'auto-derogation par correction).
       AND x.accordee_par IS DISTINCT FROM auth.uid()
       AND (TG_OP = 'INSERT' OR x.accordee_par IS DISTINCT FROM NEW.modifie_par)
       AND (NEW.derogation_hse_par IS NULL OR x.accordee_par = NEW.derogation_hse_par)
     ORDER BY x.accordee_le DESC LIMIT 1;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Distribution refusee : camion charge ou bloque HSE ; derogation HSE requise (accordee par un compte habilite hse autre que le saisisseur ou l''auteur de la correction, pour cet engin et cette heure)' USING ERRCODE = '22023';
    END IF;
    NEW.derogation_id := d.id;
    NEW.derogation_hse_par := d.accordee_par;
    NEW.derogation_hse_motif := d.motif;
  ELSE
    NEW.derogation_hse_par := NULL;
    NEW.derogation_hse_motif := NULL;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiches_carburant_lignes_garde_citerne() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS fiches_carburant_lignes_garde_citerne ON public.fiches_carburant_lignes;
CREATE TRIGGER fiches_carburant_lignes_garde_citerne
  BEFORE INSERT OR UPDATE ON public.fiches_carburant_lignes
  FOR EACH ROW EXECUTE FUNCTION public.fiches_carburant_lignes_garde_citerne();
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fiches_carburant_lignes_derogation_id_fkey') THEN
    ALTER TABLE public.fiches_carburant_lignes ADD CONSTRAINT fiches_carburant_lignes_derogation_id_fkey
      FOREIGN KEY (derogation_id) REFERENCES public.derogations_distribution_hse(id);
  END IF;
END $$;

-- Revue R4 : une sortie de stock d'une citerne mobile passe par une ligne de
-- fiche carburant (gardee ci-dessus). Le plein direct (saisir_plein) depuis
-- une citerne mobile est refuse. Declencheur differe : saisir_carburant et
-- valider_fiche ecrivent le mouvement avant de lier la ligne (mouvement_id).
CREATE OR REPLACE FUNCTION public.mouvements_carburant_citerne_par_fiche()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.stockages_carburant s WHERE s.id = NEW.stockage_id AND s.type = 'citerne_mobile')
     AND NOT EXISTS (SELECT 1 FROM public.fiches_carburant_lignes l WHERE l.mouvement_id = NEW.id) THEN
    RAISE EXCEPTION 'Distribution depuis une citerne mobile : par une ligne de fiche carburant (aire autorisee, gardes HSE), jamais par un plein direct'
      USING ERRCODE = '22023';
  END IF;
  RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.mouvements_carburant_citerne_par_fiche() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS mouvements_carburant_citerne_par_fiche ON public.mouvements_carburant;
CREATE CONSTRAINT TRIGGER mouvements_carburant_citerne_par_fiche
  AFTER INSERT ON public.mouvements_carburant
  DEFERRABLE INITIALLY DEFERRED
  FOR EACH ROW WHEN (NEW.type = 'distribution')
  EXECUTE FUNCTION public.mouvements_carburant_citerne_par_fiche();

-- ---------------------------------------------------------------------
-- 5. Indicateurs : revenu admis et manque a gagner (formules du kit).
--    Revue R4 : le tarif est celui du contrat CLIENT (CBG) du voyage — le
--    contrat de sa reconciliation, sinon l'unique contrat client ayant une
--    version applicable a la date du voyage — avec la regle de
--    generer_facture (tarif tonne de l'engin, sinon tarif general unique ;
--    ambiguite = aucun tarif, jamais de min()). La devise est celle du
--    contrat. Aucune jointure aux lignes de facture (elles ne portent pas le
--    voyage : la jointure multipliait le montant de la facture par voyage).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.contrat_client_voyage(p_trip uuid)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT coalesce(
    (SELECT r.contrat_id FROM public.reconciliation_lignes x
       JOIN public.reconciliations r ON r.id = x.reconciliation_id
      WHERE x.trip_id = p_trip
      ORDER BY (r.statut = 'cloturee') DESC, coalesce(r.cloturee_le, r.actualisee_le, r.ouverte_le) DESC, x.id
      LIMIT 1),
    (SELECT (array_agg(c.id))[1] FROM public.contrats c
       JOIN public.trips t ON t.id = p_trip
      WHERE c.nature = 'client' AND c.statut <> 'brouillon'
        AND public.version_contrat_applicable(c.id, t.planned_date) IS NOT NULL
     HAVING count(*) = 1));
$$;
REVOKE EXECUTE ON FUNCTION public.contrat_client_voyage(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.contrat_client_voyage(uuid) TO authenticated, service_role;
COMMENT ON FUNCTION public.contrat_client_voyage(uuid) IS
  'D-280 (R4, revue) : contrat client du voyage : celui de sa reconciliation, sinon l''unique contrat client avec une version applicable a sa date ; NULL si aucun ou plusieurs (jamais de choix arbitraire). Lecture selon les droits de l''appelant.';

CREATE OR REPLACE FUNCTION public.tarif_tonne_applicable(p_contrat uuid, p_vehicle uuid, p_date date)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH v AS (SELECT public.version_contrat_applicable(p_contrat, p_date) AS version_id),
  engin AS (SELECT array_agg(t.prix) AS prix FROM public.contrat_tarifs t, v
             WHERE t.version_id = v.version_id AND t.unite = 'tonne' AND t.engin IS NOT NULL AND t.engin = p_vehicle),
  general AS (SELECT array_agg(t.prix) AS prix FROM public.contrat_tarifs t, v
               WHERE t.version_id = v.version_id AND t.unite = 'tonne' AND t.engin IS NULL AND t.categorie_materiel IS NULL)
  SELECT CASE WHEN p_contrat IS NULL THEN NULL
              WHEN cardinality(engin.prix) = 1 THEN engin.prix[1]
              WHEN cardinality(engin.prix) > 1 THEN NULL
              WHEN cardinality(general.prix) = 1 THEN general.prix[1]
              ELSE NULL END
    FROM engin, general;
$$;
REVOKE EXECUTE ON FUNCTION public.tarif_tonne_applicable(uuid, uuid, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.tarif_tonne_applicable(uuid, uuid, date) TO authenticated, service_role;
COMMENT ON FUNCTION public.tarif_tonne_applicable(uuid, uuid, date) IS
  'D-280 (R4, revue) : prix a la tonne de la version du contrat applicable a la date (regle de generer_facture : tarif de l''engin, sinon tarif general unique) ; NULL si absent ou ambigu.';

-- Base commune : un voyage livre, son net CBG (ticket effectif), sa ligne de
-- reconciliation la plus recente, son contrat client, son tarif et sa devise.
DROP VIEW IF EXISTS public.v_manque_a_gagner;
DROP VIEW IF EXISTS public.v_revenu_admis;
DROP VIEW IF EXISTS public.v_revenu_voyages;
CREATE VIEW public.v_revenu_voyages WITH (security_invoker = true) AS
SELECT b.trip_id, b.reference, b.jour, b.site_id, b.shift_id, b.vehicle_id, b.net_cbg_tonnes,
       b.statut_ligne, b.motif_decision, b.tonnes_admissibles, b.contrat_id, c.devise,
       public.tarif_tonne_applicable(b.contrat_id, b.vehicle_id, b.jour) AS prix_tonne,
       -- Contre-revue du 2026-12-07 : vue en security_invoker, le contrat et
       -- ses tarifs ne se lisent qu'avec le module contrats ; sans ce droit le
       -- prix est « non lisible », jamais « sans tarif ».
       (public.has_module_view('contracts') OR public.is_admin()) AS tarif_lisible
FROM (
  SELECT t.id AS trip_id, t.reference, t.planned_date AS jour, t.departure_site_id AS site_id, t.shift_id,
         t.vehicle_id, tk.net AS net_cbg_tonnes, rl.statut AS statut_ligne, rl.motif_decision,
         CASE WHEN rl.statut = 'facturable' THEN rl.tonnage_base END AS tonnes_admissibles,
         public.contrat_client_voyage(t.id) AS contrat_id
    FROM public.trips t
    LEFT JOIN LATERAL (
      SELECT e.net FROM public.v_tickets_pesee_cbg_effectifs e
       WHERE e.trip_id = t.id ORDER BY e.cree_le DESC LIMIT 1) tk ON true
    LEFT JOIN LATERAL (
      SELECT x.tonnage_base, x.motif_decision, public.statut_ligne(x.decision, x.anomalies) AS statut
        FROM public.reconciliation_lignes x
        JOIN public.reconciliations r ON r.id = x.reconciliation_id
       WHERE x.trip_id = t.id
       ORDER BY (r.statut = 'cloturee') DESC, coalesce(r.cloturee_le, r.actualisee_le, r.ouverte_le) DESC, x.id
       LIMIT 1) rl ON true
   WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED', 'REJECTED') AND t.departure_site_id IS NOT NULL
) b
LEFT JOIN public.contrats c ON c.id = b.contrat_id;
COMMENT ON VIEW public.v_revenu_voyages IS
  'D-280 (R4, revue) : par voyage livre, net CBG du ticket effectif, tonnage admissible (ligne de reconciliation facturable), contrat client, prix a la tonne applicable et devise ; base de v_revenu_admis et v_manque_a_gagner.';

CREATE VIEW public.v_revenu_admis WITH (security_invoker = true) AS
SELECT site_id, jour, shift_id, devise,
       count(*) AS voyages,
       count(*) FILTER (WHERE tonnes_admissibles IS NOT NULL) AS voyages_admis,
       sum(tonnes_admissibles) AS tonnes_admissibles,
       round(sum(tonnes_admissibles * prix_tonne), 2) AS revenu_admis,
       count(*) FILTER (WHERE tonnes_admissibles IS NOT NULL AND prix_tonne IS NULL AND tarif_lisible) AS voyages_admis_sans_tarif,
       count(*) FILTER (WHERE tonnes_admissibles IS NOT NULL AND NOT tarif_lisible) AS voyages_admis_tarif_non_lisible,
       bool_and(tarif_lisible) AS tarif_lisible
FROM public.v_revenu_voyages
GROUP BY site_id, jour, shift_id, devise;
COMMENT ON VIEW public.v_revenu_admis IS
  'D-280 (R4, revue) : revenu admis par site/jour/shift et devise du contrat client = somme (tonnage admissible x prix a la tonne applicable a la date du voyage) ; les voyages admis sans tarif determinable sont comptes a part, jamais valorises ; sans lecture du module contrats, ils sont comptes « tarif non lisible », distincts de « sans tarif ».';

CREATE VIEW public.v_manque_a_gagner WITH (security_invoker = true) AS
SELECT trip_id, reference, jour, site_id, shift_id, devise,
       CASE WHEN statut_ligne IS NULL THEN 'non_rapproche'
            WHEN statut_ligne = 'exclue' THEN 'exclu'
            WHEN statut_ligne = 'facturable' THEN 'ecart_tonnage'
            ELSE 'en_examen' END AS motif,
       motif_decision,
       net_cbg_tonnes,
       coalesce(tonnes_admissibles, 0) AS tonnes_admissibles,
       net_cbg_tonnes - coalesce(tonnes_admissibles, 0) AS tonnes_non_admises,
       prix_tonne,
       round(net_cbg_tonnes * prix_tonne, 2) AS potentiel,
       round(coalesce(tonnes_admissibles, 0) * prix_tonne, 2) AS revenu_admis,
       round((net_cbg_tonnes - coalesce(tonnes_admissibles, 0)) * prix_tonne, 2) AS manque_a_gagner,
       tarif_lisible
FROM public.v_revenu_voyages
WHERE net_cbg_tonnes IS NOT NULL AND coalesce(tonnes_admissibles, 0) < net_cbg_tonnes;
COMMENT ON VIEW public.v_manque_a_gagner IS
  'D-280 (R4, revue) : par voyage, (net CBG du ticket - tonnage admissible) x prix a la tonne applicable, avec le motif : exclu (ligne exclue), ecart_tonnage (admis inferieur au net CBG), en_examen (ligne non decidee), non_rapproche (pas encore en reconciliation : potentiel en attente, pas une perte). Un voyage sans ticket CBG n''y figure pas ; sans tarif, les montants restent vides.';
-- Revue R4 : vues d'argent fermees a anon (convention R1) ; lecture
-- authentifiee sous les politiques des tables sources (security_invoker).
REVOKE ALL ON public.v_revenu_voyages, public.v_revenu_admis, public.v_manque_a_gagner FROM PUBLIC, anon;
GRANT SELECT ON public.v_revenu_voyages, public.v_revenu_admis, public.v_manque_a_gagner TO authenticated, service_role;

-- ---------------------------------------------------------------------
-- Revue du 2026-12-07 : designation d'une aire de distribution. Sans cette
-- fonction, aucune aire ne pouvait etre autorisee (colonne sans ecrivain).
-- L'autorisation releve de l'HSE (ou de l'administrateur), jamais du seul
-- droit carburant : le pompiste n'autorise pas sa propre aire. Motif
-- obligatoire, version de la zone journalisee ; retrait refuse tant qu'une
-- citerne y est stationnee. Rien n'est efface.
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.definir_aire_distribution(p_infrastructure_id uuid, p_autorisee boolean, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE i public.infrastructures_site;
BEGIN
  IF NOT (public.has_module_write('hse') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture HSE requis (aire de distribution)' USING ERRCODE = '42501';
  END IF;
  IF p_autorisee IS NULL OR nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Decision (autorisee ou non) et motif requis' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO i FROM public.infrastructures_site WHERE id = p_infrastructure_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(i.site_id) THEN
    RAISE EXCEPTION 'Aire introuvable dans votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF p_autorisee AND i.statut IS DISTINCT FROM 'en_service' THEN
    RAISE EXCEPTION 'Aire % : seule une aire en service s''autorise pour la distribution', i.libelle USING ERRCODE = '22023';
  END IF;
  IF i.aire_distribution = p_autorisee THEN
    RETURN;
  END IF;
  IF NOT p_autorisee AND EXISTS (SELECT 1 FROM public.positions_citerne o WHERE o.aire_id = i.id AND o.jusqu_a IS NULL) THEN
    RAISE EXCEPTION 'Aire % : une citerne y est stationnee, la sortir de l''aire d''abord', i.libelle USING ERRCODE = '22023';
  END IF;
  UPDATE public.infrastructures_site SET aire_distribution = p_autorisee WHERE id = i.id;
  PERFORM public.geo_versionner_zone(i.id, 'modification',
    CASE WHEN p_autorisee THEN 'Aire de distribution autorisee : ' ELSE 'Aire de distribution retiree : ' END || btrim(p_motif));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_aire_distribution(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_aire_distribution(uuid, boolean, text) TO authenticated;
COMMENT ON FUNCTION public.definir_aire_distribution(uuid, boolean, text) IS
  'D-280 (revue du 2026-12-07) : autorise ou retire une aire de distribution de la citerne mobile ; HSE ou administrateur, perimetre du site, motif journalise dans infrastructures_site_versions ; retrait refuse si une citerne y est stationnee.';
