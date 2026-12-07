-- =====================================================================
-- R4 (kit 07_FICHES_TERRAIN, 08_INDICATEURS) — cycle 1 : le tank-to-tank
-- complet de la citerne.
-- (1) Referentiel : bareme de jauge de cuve (points hauteur -> volume) et
--     statut d'etalonnage du stockage ; liaison facultative d'une citerne
--     mobile a son engin (vehicle tanker) pour la tracer comme equipement.
-- (2) Reception de carburant CBG : jauge avant et apres converties par le
--     bareme COTE SERVEUR quand la cuve est etalonnee ; sinon les lectures
--     sont stockees sans conversion (la mesure declaree fait foi) — jamais
--     de volume invente (kit : barème de cuve, sinon « non etalonne »).
-- (3) Chargement de la citerne : compteurs avant/apres en colonnes sur les
--     mouvements du transfert cuve -> citerne (auparavant en texte de note).
-- Pieces jointes : certificat de reception et bon de distribution.
--
-- Additive et idempotente (ADD COLUMN IF NOT EXISTS, CREATE OR REPLACE,
-- remplacement du CHECK de pieces_jointes par la version etendue).
-- Retour arriere : revert (les colonnes nouvelles restent vides a la date
-- du lot ; les fonctions reprises sont celles de 20261115090000).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Referentiel : etalonnage, liaison citerne, bareme de cuve.
-- ---------------------------------------------------------------------
ALTER TABLE public.stockages_carburant ADD COLUMN IF NOT EXISTS etalonne boolean NOT NULL DEFAULT false;
ALTER TABLE public.stockages_carburant ADD COLUMN IF NOT EXISTS vehicle_id uuid REFERENCES public.vehicles(id);
CREATE UNIQUE INDEX IF NOT EXISTS ux_stockages_vehicle ON public.stockages_carburant (vehicle_id) WHERE vehicle_id IS NOT NULL;
COMMENT ON COLUMN public.stockages_carburant.etalonne IS
  'D-280 (R4) : la cuve dispose d''un bareme de jauge valide ; sinon toute lecture de jauge reste sans conversion (« non etalonne »).';
COMMENT ON COLUMN public.stockages_carburant.vehicle_id IS
  'D-280 (R4) : engin porteur d''une citerne mobile (vehicle tanker) — la citerne roulante est tracable comme equipement (HSEC, GPS) sans changer sa nature de stockage.';

CREATE TABLE IF NOT EXISTS public.baremes_cuve (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  stockage_id uuid NOT NULL REFERENCES public.stockages_carburant(id),
  hauteur_cm numeric NOT NULL CHECK (hauteur_cm > 0),
  volume_litres numeric NOT NULL CHECK (volume_litres >= 0),
  valide_du date NOT NULL DEFAULT current_date,
  valide_au date,
  cree_par uuid REFERENCES auth.users(id),
  cree_le timestamptz NOT NULL DEFAULT now(),
  CHECK (valide_au IS NULL OR valide_au > valide_du),
  UNIQUE (stockage_id, hauteur_cm, valide_du)
);
CREATE INDEX IF NOT EXISTS idx_baremes_cuve ON public.baremes_cuve (stockage_id, valide_du);

ALTER TABLE public.baremes_cuve ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.baremes_cuve FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.baremes_cuve TO authenticated, service_role;
CREATE POLICY lecture ON public.baremes_cuve FOR SELECT TO authenticated
  USING ((public.has_module_view('fuel') OR public.is_admin())
         AND EXISTS (SELECT 1 FROM public.stockages_carburant s WHERE s.id = stockage_id AND public.site_permis(s.site_id)));
COMMENT ON TABLE public.baremes_cuve IS
  'D-280 (R4) : bareme de jauge d''une cuve (hauteur en centimetres -> volume en litres), ecrit par definir_bareme_cuve ; l''interpolation est faite par volume_bareme, jamais inventee ailleurs.';

-- Volume d'une hauteur lue, par interpolation lineaire entre les points du
-- bareme en vigueur ; NULL si la cuve n'est pas etalonnee, si le bareme est
-- absent ou si la hauteur est hors barème (jamais d'extrapolation).
CREATE OR REPLACE FUNCTION public.volume_bareme(p_stockage_id uuid, p_hauteur_cm numeric)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH points AS (
    SELECT b.hauteur_cm, b.volume_litres
      FROM public.baremes_cuve b
      JOIN public.stockages_carburant s ON s.id = b.stockage_id
     WHERE b.stockage_id = p_stockage_id AND s.etalonne
       AND b.valide_du <= current_date AND (b.valide_au IS NULL OR b.valide_au >= current_date)
  ), encadrants AS (
    SELECT (SELECT max(hauteur_cm) FROM points WHERE hauteur_cm <= p_hauteur_cm) AS h_bas,
           (SELECT min(hauteur_cm) FROM points WHERE hauteur_cm >= p_hauteur_cm) AS h_haut
  )
  SELECT CASE
    WHEN p_hauteur_cm IS NULL OR p_hauteur_cm <= 0 THEN NULL
    WHEN (SELECT h_bas FROM encadrants) IS NULL OR (SELECT h_haut FROM encadrants) IS NULL THEN NULL
    WHEN (SELECT h_bas FROM encadrants) = (SELECT h_haut FROM encadrants)
      THEN (SELECT volume_litres FROM points WHERE hauteur_cm = (SELECT h_bas FROM encadrants) LIMIT 1)
    ELSE round((
      (SELECT volume_litres FROM points WHERE hauteur_cm = (SELECT h_bas FROM encadrants) LIMIT 1)
      + (p_hauteur_cm - (SELECT h_bas FROM encadrants))
        * ((SELECT volume_litres FROM points WHERE hauteur_cm = (SELECT h_haut FROM encadrants) LIMIT 1)
           - (SELECT volume_litres FROM points WHERE hauteur_cm = (SELECT h_bas FROM encadrants) LIMIT 1))
        / ((SELECT h_haut FROM encadrants) - (SELECT h_bas FROM encadrants)))::numeric, 2)
  END;
$$;
REVOKE EXECUTE ON FUNCTION public.volume_bareme(uuid, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.volume_bareme(uuid, numeric) TO authenticated, service_role;
COMMENT ON FUNCTION public.volume_bareme(uuid, numeric) IS
  'D-280 (R4) : volume d''une lecture de jauge par interpolation lineaire du bareme en vigueur ; NULL hors barème ou sans etalonnage — jamais de valeur supposee.';

CREATE OR REPLACE FUNCTION public.definir_bareme_cuve(p_stockage_id uuid, p_points jsonb)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s public.stockages_carburant := public.stockage_ecrivable(p_stockage_id);
        n integer;
BEGIN
  IF NOT (public.has_module_write('fuel')) THEN
    RAISE EXCEPTION 'Droit d''ecriture carburant requis (bareme de cuve)' USING ERRCODE = '42501';
  END IF;
  SELECT count(*) INTO n FROM jsonb_array_elements(p_points) x
   WHERE (x->>'hauteur_cm')::numeric > 0 AND (x->>'volume_litres')::numeric >= 0;
  IF n < 2 OR n <> (SELECT count(*) FROM jsonb_array_elements(p_points)) THEN
    RAISE EXCEPTION 'Bareme : au moins deux points hauteur/volume valides' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_points) x
              GROUP BY (x->>'hauteur_cm')::numeric HAVING count(*) > 1) THEN
    RAISE EXCEPTION 'Bareme : hauteurs uniques' USING ERRCODE = '22023';
  END IF;
  DELETE FROM public.baremes_cuve WHERE stockage_id = s.id AND valide_au IS NULL;
  INSERT INTO public.baremes_cuve (stockage_id, hauteur_cm, volume_litres, cree_par)
  SELECT s.id, (x->>'hauteur_cm')::numeric, (x->>'volume_litres')::numeric, auth.uid()
   FROM jsonb_array_elements(p_points) x;
  UPDATE public.stockages_carburant SET etalonne = true WHERE id = s.id;
  RETURN n;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_bareme_cuve(uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_bareme_cuve(uuid, jsonb) TO authenticated, service_role;
COMMENT ON FUNCTION public.definir_bareme_cuve(uuid, jsonb) IS
  'D-280 (R4) : remplace le bareme ouvert de la cuve par les points donnes (hauteur_cm, volume_litres), marque la cuve etalonnee ; la version precedente est fermee (valide_au hier), jamais effacee.';

-- ---------------------------------------------------------------------
-- 2. Reception : jauges avant/apres converties par le bareme serveur.
-- ---------------------------------------------------------------------
ALTER TABLE public.receptions_carburant ADD COLUMN IF NOT EXISTS jauge_avant_cm numeric
  CHECK (jauge_avant_cm IS NULL OR jauge_avant_cm > 0);
ALTER TABLE public.receptions_carburant ADD COLUMN IF NOT EXISTS jauge_apres_cm numeric
  CHECK (jauge_apres_cm IS NULL OR jauge_apres_cm > 0);
ALTER TABLE public.receptions_carburant ADD COLUMN IF NOT EXISTS volume_jauge_litres numeric
  CHECK (volume_jauge_litres IS NULL OR volume_jauge_litres >= 0);
ALTER TABLE public.receptions_carburant ADD COLUMN IF NOT EXISTS bareme_utilise boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN public.receptions_carburant.volume_jauge_litres IS
  'D-280 (R4) : volume entre les deux lectures de jauge, converti par le bareme du serveur ; NULL si la cuve n''est pas etalonnee (les lectures restent stockees, la mesure declaree fait foi).';

CREATE OR REPLACE FUNCTION public.receptionner_livraison_cbg(
  p_livraison_id uuid, p_stockage_id uuid, p_date timestamptz, p_volume_mesure numeric,
  p_volume_accepte numeric, p_methode text, p_motif_ecart text DEFAULT NULL,
  p_jauge_avant_cm numeric DEFAULT NULL, p_jauge_apres_cm numeric DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE s public.stockages_carburant := public.stockage_ecrivable(p_stockage_id);
        l public.livraisons_carburant_cbg; v_id uuid; v_motif text := nullif(btrim(coalesce(p_motif_ecart, '')), '');
        v_jauge_litres numeric := NULL;
BEGIN
  SELECT * INTO l FROM public.livraisons_carburant_cbg WHERE id = p_livraison_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Livraison introuvable' USING ERRCODE = '22023';
  END IF;
  IF l.site_id <> s.site_id THEN
    RAISE EXCEPTION 'Le stockage % n''est pas sur le site de la livraison', s.code USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.receptions_carburant WHERE livraison_id = p_livraison_id) THEN
    RAISE EXCEPTION 'Livraison % deja receptionnee', l.reference USING ERRCODE = '22023';
  END IF;
  IF p_date IS NULL OR p_date > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'Date de reception requise, pas dans le futur' USING ERRCODE = '22023';
  END IF;
  IF p_volume_mesure IS NULL OR p_volume_mesure <= 0 OR p_volume_accepte IS NULL OR p_volume_accepte <= 0
     OR p_volume_accepte > p_volume_mesure THEN
    RAISE EXCEPTION 'Volumes mesure et accepte positifs, accepte au plus egal au mesure' USING ERRCODE = '22023';
  END IF;
  IF p_methode NOT IN ('jauge', 'pige', 'compteur', 'autre') THEN
    RAISE EXCEPTION 'Methode de mesure inconnue' USING ERRCODE = '22023';
  END IF;
  IF (p_volume_accepte <> l.volume_litres OR p_volume_mesure <> l.volume_litres) AND v_motif IS NULL THEN
    RAISE EXCEPTION 'Ecart avec le volume du document CBG : motif requis' USING ERRCODE = '22023';
  END IF;
  -- D-280 (R4) : jauges avant/apres converties par le bareme du serveur quand
  -- la cuve est etalonnee ; sinon stockees sans conversion (jamais de volume suppose).
  IF p_jauge_avant_cm IS NOT NULL OR p_jauge_apres_cm IS NOT NULL THEN
    IF p_jauge_avant_cm IS NULL OR p_jauge_apres_cm IS NULL THEN
      RAISE EXCEPTION 'Jauge : les deux lectures (avant et apres) requisent ensemble' USING ERRCODE = '22023';
    END IF;
    IF p_jauge_apres_cm <= p_jauge_avant_cm THEN
      RAISE EXCEPTION 'Jauge apres livraison : lecture superieure a la lecture avant requise' USING ERRCODE = '22023';
    END IF;
    v_jauge_litres := public.volume_bareme(s.id, p_jauge_apres_cm) - public.volume_bareme(s.id, p_jauge_avant_cm);
    IF v_jauge_litres IS NULL THEN
      RAISE EXCEPTION 'Cuve non etalonnee (ou hauteur hors bareme) : les lectures de jauge sont stockees sans conversion ; mesurer au compteur ou au recepteur' USING ERRCODE = '22023';
    END IF;
    IF v_jauge_litres <= 0 THEN
      RAISE EXCEPTION 'Volume par jauge positif requis (bareme de la cuve)' USING ERRCODE = '22023';
    END IF;
  END IF;
  INSERT INTO public.receptions_carburant (livraison_id, stockage_id, date_reception, volume_mesure,
    volume_accepte, methode_mesure, motif_ecart, jauge_avant_cm, jauge_apres_cm, volume_jauge_litres,
    bareme_utilise, cree_par)
  VALUES (p_livraison_id, p_stockage_id, p_date, p_volume_mesure, p_volume_accepte, p_methode, v_motif,
    p_jauge_avant_cm, p_jauge_apres_cm, v_jauge_litres, v_jauge_litres IS NOT NULL, auth.uid())
  RETURNING id INTO v_id;
  INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, reference_piece,
    reception_id, saisi_par)
  VALUES (p_stockage_id, 'reception', p_volume_accepte, p_date, l.reference, v_id, auth.uid());
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.receptionner_livraison_cbg(uuid, uuid, timestamptz, numeric, numeric, text, text, numeric, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.receptionner_livraison_cbg(uuid, uuid, timestamptz, numeric, numeric, text, text, numeric, numeric) TO authenticated, service_role;
-- L'ancienne signature (sans jauges) rendre les appels ambigus (42725) : supprimee apres la nouvelle.
DROP FUNCTION IF EXISTS public.receptionner_livraison_cbg(uuid, uuid, timestamptz, numeric, numeric, text, text);

-- ---------------------------------------------------------------------
-- 3. Chargement de la citerne : compteurs avant/apres du transfert.
-- ---------------------------------------------------------------------
ALTER TABLE public.mouvements_carburant ADD COLUMN IF NOT EXISTS compteur_avant numeric
  CHECK (compteur_avant IS NULL OR compteur_avant >= 0);
ALTER TABLE public.mouvements_carburant ADD COLUMN IF NOT EXISTS compteur_apres numeric
  CHECK (compteur_apres IS NULL OR compteur_apres >= 0);
COMMENT ON COLUMN public.mouvements_carburant.compteur_avant IS
  'D-280 (R4) : index du compteur de la citerne avant le chargement (colonne, auparavant en texte de note de la fiche FTC).';

CREATE OR REPLACE FUNCTION public.transferer_carburant(
  p_source_id uuid, p_destination_id uuid, p_litres numeric, p_date timestamptz,
  p_reference text DEFAULT NULL, p_note text DEFAULT NULL,
  p_compteur_avant numeric DEFAULT NULL, p_compteur_apres numeric DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE src public.stockages_carburant := public.stockage_ecrivable(p_source_id);
        dst public.stockages_carburant := public.stockage_ecrivable(p_destination_id);
        v_transfert uuid := gen_random_uuid();
        v_note text := nullif(btrim(coalesce(p_note, '')), '');
BEGIN
  IF src.id = dst.id THEN
    RAISE EXCEPTION 'Source et destination identiques' USING ERRCODE = '22023';
  END IF;
  IF p_litres IS NULL OR p_litres <= 0 THEN
    RAISE EXCEPTION 'Quantite positive requise' USING ERRCODE = '22023';
  END IF;
  IF p_date IS NULL OR p_date > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'Date du transfert requise, pas dans le futur' USING ERRCODE = '22023';
  END IF;
  IF (p_compteur_avant IS NULL) <> (p_compteur_apres IS NULL) THEN
    RAISE EXCEPTION 'Compteur de la citerne : lectures avant et apres requisent ensemble' USING ERRCODE = '22023';
  END IF;
  IF p_compteur_apres IS NOT NULL THEN
    IF p_compteur_apres < p_compteur_avant THEN
      RAISE EXCEPTION 'Compteur de la citerne : lecture apres superieure ou egale a la lecture avant requise' USING ERRCODE = '22023';
    END IF;
    IF p_compteur_apres - p_compteur_avant <> p_litres THEN
      v_note := coalesce(v_note || ' ; ', '')
        || 'Ecart compteur/volume : ' || (p_compteur_apres - p_compteur_avant)::text || ' L comptes pour '
        || p_litres::text || ' L declares';
    END IF;
  END IF;
  INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, reference_piece,
    transfert_id, note, compteur_avant, compteur_apres, saisi_par)
  VALUES (src.id, 'transfert_sortie', -p_litres, p_date, nullif(btrim(coalesce(p_reference, '')), ''), v_transfert,
          v_note, p_compteur_avant, p_compteur_apres, auth.uid()),
         (dst.id, 'transfert_entree', p_litres, p_date, nullif(btrim(coalesce(p_reference, '')), ''), v_transfert,
          v_note, p_compteur_avant, p_compteur_apres, auth.uid());
  RETURN v_transfert;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.transferer_carburant(uuid, uuid, numeric, timestamptz, text, text, numeric, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.transferer_carburant(uuid, uuid, numeric, timestamptz, text, text, numeric, numeric) TO authenticated, service_role;
DROP FUNCTION IF EXISTS public.transferer_carburant(uuid, uuid, numeric, timestamptz, text, text);

-- ---------------------------------------------------------------------
-- 4. Pieces jointes : certificat de reception et bon de distribution
--    (la liste reprend TOUTES les valeurs des migrations precedentes —
--    remplacer la contrainte sans elles ecraserait les autres lots).
-- ---------------------------------------------------------------------
ALTER TABLE public.pieces_jointes DROP CONSTRAINT IF EXISTS pieces_jointes_objet_type_check;
ALTER TABLE public.pieces_jointes ADD CONSTRAINT pieces_jointes_objet_type_check CHECK (objet_type IN
  ('voyage', 'ticket_pesee_cbg', 'releve_compteur', 'releve_cbg', 'livraison_carburant_cbg', 'document',
   'pneu', 'pneu_inspection', 'pneu_intervention', 'cachet', 'fiche', 'evenement_operationnel', 'plan_site',
   'facture', 'facture_fournisseur', 'paiement_fournisseur', 'ordre_travail', 'defaut_vehicule', 'demande_atelier',
   'reception_carburant', 'bon_carburant'));
