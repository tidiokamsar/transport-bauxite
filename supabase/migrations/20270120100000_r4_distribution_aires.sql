-- =====================================================================
-- R4 (kit 07_FICHES_TERRAIN, 08_INDICATEURS) — cycle 2 : distribution par
-- la citerne et indicateurs de revenu.
-- (4) Distribution : aire autorisee (referentiel infrastructures_site, aire
--     marquee), stationnement de la citerne (position ouverte unique),
--     gardes a la ligne de distribution depuis une citerne mobile : aire
--     requise ; engin immobilise, bloque HSE ou charge refuse, sauf
--     derogation HSE autorisee par un AUTRE compte habilite hse avec motif
--     (colonnes derogation_hse_par/motif sur la ligne).
-- (5) Indicateurs : v_revenu_admis (tonnage admissible x tarif tonne de la
--     version de contrat applicable a la date du voyage, revenu facture
--     fige prime) et v_manque_a_gagner par motif de non-admissibilite
--     (kit : (net CBG des tickets x tarif) - revenu admis, par motif).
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
        i public.infrastructures_site; v_id uuid;
BEGIN
  IF NOT public.has_module_write('fuel') THEN
    RAISE EXCEPTION 'Droit d''ecriture carburant requis (stationnement de la citerne)' USING ERRCODE = '42501';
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
  UPDATE public.positions_citerne SET jusqu_a = p_depuis
   WHERE stockage_id = s.id AND jusqu_a IS NULL;
  IF NOT EXISTS (SELECT 1 FROM public.positions_citerne WHERE stockage_id = s.id AND jusqu_a = p_depuis
                  AND aire_id = p_aire_id) THEN
    INSERT INTO public.positions_citerne (stockage_id, aire_id, depuis, note, saisi_par)
    VALUES (s.id, p_aire_id, p_depuis, nullif(btrim(coalesce(p_note, '')), ''), auth.uid())
    RETURNING id INTO v_id;
    RETURN v_id;
  END IF;
  RETURN (SELECT id FROM public.positions_citerne WHERE stockage_id = s.id AND aire_id = p_aire_id
           AND jusqu_a = p_depuis LIMIT 1);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.stationner_citerne(uuid, uuid, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.stationner_citerne(uuid, uuid, timestamptz, text) TO authenticated, service_role;
COMMENT ON FUNCTION public.stationner_citerne(uuid, uuid, timestamptz, text) IS
  'D-280 (R4) : stationne la citerne dans une aire de distribution en service (ferme la position precedente au meme instant) ; idempotent au meme couple aire/instant.';

-- Ligne de distribution : derogation HSE (autorisee par un autre compte habilite).
ALTER TABLE public.fiches_carburant_lignes ADD COLUMN IF NOT EXISTS derogation_hse_par uuid REFERENCES public.profiles(id);
ALTER TABLE public.fiches_carburant_lignes ADD COLUMN IF NOT EXISTS derogation_hse_motif text
  CHECK (derogation_hse_motif IS NULL OR char_length(derogation_hse_motif) <= 500);
COMMENT ON COLUMN public.fiches_carburant_lignes.derogation_hse_par IS
  'D-280 (R4) : compte habilite hse, different du saisisseur, qui autorise la distribution sur un engin immobilise, bloque ou charge ; NULL sans derogation.';
COMMENT ON COLUMN public.fiches_carburant_lignes.derogation_hse_motif IS
  'D-280 (R4) : motif de la derogation HSE ; requis avec derogation_hse_par.';

-- Reprise de saisir_ligne_carburant (20261121215000) avec les gardes de la
-- citerne mobile et les colonnes de derogation.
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
  -- D-280 (R4) : distribution par la citerne mobile dans une aire autorisee.
  IF s.type = 'citerne_mobile' THEN
    IF NOT EXISTS (SELECT 1 FROM public.positions_citerne pc
                    JOIN public.infrastructures_site i ON i.id = pc.aire_id
                    WHERE pc.stockage_id = s.id AND pc.jusqu_a IS NULL
                      AND i.aire_distribution AND i.statut = 'en_service') THEN
      RAISE EXCEPTION 'Distribution hors aire autorisee : stationner la citerne dans une aire de distribution autorisee' USING ERRCODE = '22023';
    END IF;
    -- Engin immobilise, bloque HSE ou charge : distribution refusee, sauf derogation HSE
    -- autorisee par un AUTRE compte habilite hse, avec motif.
    IF EXISTS (SELECT 1 FROM public.immobilisations im WHERE im.vehicle_id = n.vehicle_id AND im.statut = 'ouverte')
       OR EXISTS (SELECT 1 FROM public.blocage_hse(n.vehicle_id))
       OR EXISTS (SELECT 1 FROM public.trips t WHERE t.vehicle_id = n.vehicle_id
                    AND t.etat IN ('LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN')) THEN
      IF n.derogation_hse_par IS NULL OR n.derogation_hse_par = auth.uid()
         OR nullif(btrim(coalesce(n.derogation_hse_motif, '')), '') IS NULL
         OR NOT EXISTS (SELECT 1 FROM public.droits_utilisateur du
                         WHERE du.utilisateur = n.derogation_hse_par AND du.module = 'hse' AND du.niveau = 'ecriture') THEN
        RAISE EXCEPTION 'Distribution refusee : engin immobilise, bloque HSE ou charge ; derogation HSE requise (compte habilite hse different du saisisseur, motif compris)' USING ERRCODE = '22023';
      END IF;
    END IF;
  END IF;

  SELECT * INTO l FROM public.fiches_carburant_lignes WHERE fiche_id = p_fiche_id AND rang = p_rang;
  IF FOUND THEN
    IF (l.vehicle_id, l.driver_id, l.stockage_id, l.distribue_le, l.litres, l.index_pompe_debut, l.index_pompe_fin,
        l.agent_distributeur, l.compteur_km, l.horametre, l.destinataire_confirme, l.destinataire_nom, l.observations)
       IS NOT DISTINCT FROM
       (n.vehicle_id, n.driver_id, n.stockage_id, n.distribue_le, n.litres, n.index_pompe_debut, n.index_pompe_fin,
        n.agent_distributeur, n.compteur_km, n.horametre, n.destinataire_confirme, n.destinataire_nom, n.observations) THEN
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

-- ---------------------------------------------------------------------
-- 5. Indicateurs : revenu admis et manque a gagner (formules du kit).
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW public.v_revenu_admis WITH (security_invoker = true) AS
SELECT t.departure_site_id AS site_id, t.planned_date AS jour, t.shift_id,
       count(*) AS voyages,
       sum(coalesce(fl.quantite, t.accepted_tonnage)) AS tonnes_admissibles,
       round(sum(coalesce(fl.montant,
         coalesce(fl.quantite, t.accepted_tonnage) * tarif.prix)), 2) AS revenu_admis_gnf
FROM public.trips t
LEFT JOIN LATERAL (
  SELECT coalesce(sum(rl.tonnage_base), t.accepted_tonnage) AS quantite, sum(l.montant) AS montant
    FROM public.reconciliation_lignes rl
    JOIN public.factures f ON f.reconciliation_id = rl.reconciliation_id AND f.statut <> 'annulee'
    JOIN public.facture_lignes l ON l.facture_id = f.id
   WHERE rl.trip_id = t.id
) fl ON true
LEFT JOIN LATERAL (
  SELECT min(tar.prix) AS prix
    FROM public.contrat_tarifs tar
   WHERE tar.version_id = public.version_contrat_applicable((SELECT v.contrat_id FROM public.vehicles v
                                                              WHERE v.id = t.vehicle_id), t.planned_date)
     AND tar.unite = 'tonne') tarif ON true
WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED') AND t.departure_site_id IS NOT NULL
GROUP BY t.departure_site_id, t.planned_date, t.shift_id;
COMMENT ON VIEW public.v_revenu_admis IS
  'D-280 (R4) : revenu admis par site/jour/shift — tonnage admissible x tarif tonne de la version de contrat applicable a la date du voyage ; le montant fige de la facture prime quand elle existe (jamais de recalcul du passe).';

CREATE OR REPLACE VIEW public.v_manque_a_gagner WITH (security_invoker = true) AS
SELECT v.trip_id, v.reference, v.jour, v.departure_site_id AS site_id, v.shift_id,
       v.statut_ligne AS motif,
       v.tonnes_provisoires AS net_cbg_tonnes,
       v.tonnes_retenues AS tonnes_admissibles,
       round(coalesce(v.tonnes_provisoires, 0) * coalesce(tarif.prix, 0), 2) AS potentiel_gnf,
       round(coalesce(v.tonnes_retenues, 0) * coalesce(tarif.prix, 0), 2) AS revenu_admis_gnf,
       round((coalesce(v.tonnes_provisoires, 0) - coalesce(v.tonnes_retenues, 0)) * coalesce(tarif.prix, 0), 2)
         AS manque_gagner_gnf
FROM public.v_tonnage_voyages v
LEFT JOIN LATERAL (
  SELECT min(tar.prix) AS prix
    FROM public.contrat_tarifs tar
   WHERE tar.version_id = public.version_contrat_applicable((SELECT v2.contrat_id FROM public.vehicles v2
                                                              WHERE v2.id = v.vehicle_id), v.jour)
     AND tar.unite = 'tonne') tarif ON true
WHERE v.tonnes_provisoires IS NOT NULL
  AND coalesce(v.tonnes_retenues, 0) < v.tonnes_provisoires;
COMMENT ON VIEW public.v_manque_a_gagner IS
  'D-280 (R4) : manque a gagner par voyage et par motif de non-admissibilite — (net CBG x tarif tonne applicable) moins revenu admis ; un voyage sans poids (incomplet) n''y figure pas.';
