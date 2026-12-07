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

-- Revue R4 : la liaison citerne/engin est controlee (citerne mobile seulement,
-- engin du meme site) ; ecrite par l'administration du referentiel carburant.
CREATE OR REPLACE FUNCTION public.stockages_carburant_garde_vehicule()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.vehicle_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.vehicle_id IS DISTINCT FROM OLD.vehicle_id
                                     OR NEW.site_id IS DISTINCT FROM OLD.site_id OR NEW.type IS DISTINCT FROM OLD.type) THEN
    IF NEW.type IS DISTINCT FROM 'citerne_mobile' THEN
      RAISE EXCEPTION 'Seule une citerne mobile se lie a un engin porteur' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = NEW.vehicle_id AND v.site_id IS NOT DISTINCT FROM NEW.site_id) THEN
      RAISE EXCEPTION 'Engin porteur de la citerne : un engin du meme site que la citerne' USING ERRCODE = '22023';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.stockages_carburant_garde_vehicule() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS stockages_carburant_garde_vehicule ON public.stockages_carburant;
CREATE TRIGGER stockages_carburant_garde_vehicule BEFORE INSERT OR UPDATE ON public.stockages_carburant
  FOR EACH ROW EXECUTE FUNCTION public.stockages_carburant_garde_vehicule();

CREATE TABLE IF NOT EXISTS public.baremes_cuve (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  stockage_id uuid NOT NULL REFERENCES public.stockages_carburant(id),
  hauteur_cm numeric NOT NULL CHECK (hauteur_cm > 0),
  volume_litres numeric NOT NULL CHECK (volume_litres >= 0),
  valide_du date NOT NULL DEFAULT current_date,
  cree_par uuid REFERENCES auth.users(id),
  cree_le timestamptz NOT NULL DEFAULT now(),
  -- Revue R4 : un bareme remplace est ferme (remplace_le), jamais efface.
  remplace_le timestamptz,
  remplace_par uuid REFERENCES auth.users(id)
);
CREATE UNIQUE INDEX IF NOT EXISTS ux_baremes_cuve_en_vigueur ON public.baremes_cuve (stockage_id, hauteur_cm)
  WHERE remplace_le IS NULL;
CREATE INDEX IF NOT EXISTS idx_baremes_cuve ON public.baremes_cuve (stockage_id, remplace_le);

ALTER TABLE public.baremes_cuve ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.baremes_cuve FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.baremes_cuve TO authenticated, service_role;
DROP POLICY IF EXISTS lecture ON public.baremes_cuve;
CREATE POLICY lecture ON public.baremes_cuve FOR SELECT TO authenticated
  USING ((public.has_module_view('fuel') OR public.is_admin())
         AND EXISTS (SELECT 1 FROM public.stockages_carburant s WHERE s.id = stockage_id AND public.site_permis(s.site_id)));
COMMENT ON TABLE public.baremes_cuve IS
  'D-280 (R4) : bareme de jauge d''une cuve (hauteur en centimetres -> volume en litres), ecrit par definir_bareme_cuve ; l''interpolation est faite par volume_bareme, jamais inventee ailleurs.';

-- Volume d'une hauteur lue, par interpolation lineaire entre les points du
-- bareme en vigueur ; NULL si la cuve n'est pas etalonnee, si le bareme est
-- absent ou si la hauteur est hors bareme (jamais d'extrapolation).
-- Revue R4 : SECURITY INVOKER (la lecture du bareme suit la politique de
-- baremes_cuve : droit carburant et site ; les fonctions d'ecriture, definer,
-- l'appellent avec leurs droits).
CREATE OR REPLACE FUNCTION public.volume_bareme(p_stockage_id uuid, p_hauteur_cm numeric)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH points AS (
    SELECT b.hauteur_cm, b.volume_litres
      FROM public.baremes_cuve b
      JOIN public.stockages_carburant s ON s.id = b.stockage_id
     WHERE b.stockage_id = p_stockage_id AND s.etalonne AND b.remplace_le IS NULL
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
  -- Revue R4 : volume strictement croissant avec la hauteur (une erreur de
  -- recopie du bareme fausserait toutes les receptions).
  IF EXISTS (SELECT 1 FROM (
               SELECT (x->>'volume_litres')::numeric AS v,
                      lag((x->>'volume_litres')::numeric) OVER (ORDER BY (x->>'hauteur_cm')::numeric) AS v_prec
                 FROM jsonb_array_elements(p_points) x) o
              WHERE o.v_prec IS NOT NULL AND o.v <= o.v_prec) THEN
    RAISE EXCEPTION 'Bareme : volume strictement croissant avec la hauteur requis' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('sigtb.bareme_cuve.' || s.id::text, 0));
  -- Revue R4 : le bareme precedent est ferme, jamais efface (aucune suppression physique).
  UPDATE public.baremes_cuve SET remplace_le = now(), remplace_par = auth.uid()
   WHERE stockage_id = s.id AND remplace_le IS NULL;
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
  'D-280 (R4) : remplace le bareme ouvert de la cuve par les points donnes (hauteur_cm, volume_litres), marque la cuve etalonnee ; volume strictement croissant ; le bareme precedent est ferme (remplace_le), jamais efface.';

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
      RAISE EXCEPTION 'Jauge : les deux lectures (avant et apres) requises ensemble' USING ERRCODE = '22023';
    END IF;
    IF p_jauge_apres_cm <= p_jauge_avant_cm THEN
      RAISE EXCEPTION 'Jauge apres livraison : lecture superieure a la lecture avant requise' USING ERRCODE = '22023';
    END IF;
    -- Revue R4 (kit 07) : cuve non etalonnee ou hauteur hors bareme = lectures
    -- stockees SANS conversion (volume_jauge_litres NULL, bareme_utilise faux) ;
    -- le volume mesure declare fait foi, aucun volume suppose.
    v_jauge_litres := public.volume_bareme(s.id, p_jauge_apres_cm) - public.volume_bareme(s.id, p_jauge_avant_cm);
    IF v_jauge_litres IS NOT NULL AND v_jauge_litres <= 0 THEN
      RAISE EXCEPTION 'Volume par jauge positif requis (bareme de la cuve)' USING ERRCODE = '22023';
    END IF;
    -- Revue R4 : la jauge convertie et le volume mesure declare se confrontent ;
    -- un ecart de plus d'un demi-litre exige un motif (jamais d'ecart silencieux).
    IF v_jauge_litres IS NOT NULL AND abs(v_jauge_litres - p_volume_mesure) > 0.5 AND v_motif IS NULL THEN
      RAISE EXCEPTION 'Ecart entre le volume des jauges (% L) et le volume mesure (% L) : motif requis',
        v_jauge_litres, p_volume_mesure USING ERRCODE = '22023';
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
-- L'ancienne signature (sans jauges) rendrait les appels ambigus (42725) : supprimee apres la nouvelle.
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
    RAISE EXCEPTION 'Compteur de la citerne : lectures avant et apres requises ensemble' USING ERRCODE = '22023';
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

-- Revue R4 : les deux types de pieces sont resolus (perimetre et module) et
-- lisibles ; sans ces branches, enregistrer_piece_jointe les refusait.
-- piece_resoudre_objet : reprise de 20270113090000, types reception_carburant et bon_carburant ajoutes.
CREATE OR REPLACE FUNCTION public.piece_resoudre_objet(
  p_objet_type text, p_objet_id uuid,
  OUT trouve boolean, OUT module text, OUT site_id uuid, OUT permis boolean
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_dep uuid; v_arr uuid; v_tire_ligne public.tires; v_veh uuid; v_statut text; v_auteur uuid;
BEGIN
  trouve := false; permis := false; module := NULL; site_id := NULL;
  IF p_objet_type = 'voyage' THEN
    SELECT t.departure_site_id, t.arrival_site_id INTO v_dep, v_arr FROM public.trips t WHERE t.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; site_id := coalesce(v_arr, v_dep);
      permis := public.site_permis(v_dep) OR public.site_permis(v_arr); END IF;
  ELSIF p_objet_type = 'ticket_pesee_cbg' THEN
    SELECT t.departure_site_id, t.arrival_site_id, k.site_id INTO v_dep, v_arr, site_id
      FROM public.tickets_pesee_cbg k JOIN public.trips t ON t.id = k.trip_id WHERE k.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; permis := public.site_permis(v_dep) OR public.site_permis(v_arr); END IF;
  ELSIF p_objet_type = 'releve_compteur' THEN
    SELECT v.site_id INTO site_id FROM public.releves_compteur r JOIN public.vehicles v ON v.id = r.vehicle_id WHERE r.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'releve_cbg' THEN
    SELECT r.site_id INTO site_id FROM public.releves_cbg r WHERE r.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'livraison_carburant_cbg' THEN
    SELECT l.site_id INTO site_id FROM public.livraisons_carburant_cbg l WHERE l.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'fuel'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'pneu' THEN
    SELECT * INTO v_tire_ligne FROM public.tires WHERE id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_tire_ligne.vehicle_id), v_tire_ligne.site_id);
      permis := public.pneu_permis(v_tire_ligne.vehicle_id, v_tire_ligne.site_id); END IF;
  ELSIF p_objet_type = 'pneu_inspection' THEN
    SELECT tr.* INTO v_tire_ligne FROM public.pneus_inspections d JOIN public.tires tr ON tr.id = d.tire_id WHERE d.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_tire_ligne.vehicle_id), v_tire_ligne.site_id);
      permis := public.pneu_permis(v_tire_ligne.vehicle_id, v_tire_ligne.site_id); END IF;
  ELSIF p_objet_type = 'pneu_intervention' THEN
    SELECT tr.* INTO v_tire_ligne FROM public.pneus_interventions i JOIN public.tires tr ON tr.id = i.tire_id WHERE i.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_tire_ligne.vehicle_id), v_tire_ligne.site_id);
      permis := public.pneu_permis(v_tire_ligne.vehicle_id, v_tire_ligne.site_id); END IF;
  ELSIF p_objet_type = 'document' THEN
    SELECT d.site_id, d.module INTO site_id, module FROM public.documents d WHERE d.id = p_objet_id;
    IF FOUND THEN trouve := true; permis := public.document_permis(p_objet_id); END IF;
  ELSIF p_objet_type = 'cachet' THEN
    SELECT c.id INTO site_id FROM public.documents_cachets c WHERE c.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'settings'; site_id := NULL; permis := public.is_admin(); END IF;
  ELSIF p_objet_type = 'fiche' THEN
    SELECT f.site_id, public.fiche_module(f.type) INTO site_id, module FROM public.fiches_terrain f WHERE f.id = p_objet_id;
    IF FOUND THEN trouve := true; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'evenement_operationnel' THEN
    -- D-159 : photo d'un evenement ; compte : perimetre site et camion.
    SELECT e.site_id, e.module, e.vehicle_id INTO site_id, module, v_veh FROM public.evenements_operationnels e WHERE e.id = p_objet_id;
    IF FOUND THEN trouve := true;
      permis := public.site_permis(site_id) AND (v_veh IS NULL OR public.vehicule_permis(v_veh)); END IF;
  ELSIF p_objet_type = 'plan_site' THEN
    -- D-206 : image d'un plan de site ; depot seulement sur un brouillon.
    SELECT ps.site_id, ps.statut INTO site_id, v_statut FROM public.plans_site ps WHERE ps.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'settings'; permis := public.site_permis(site_id) AND v_statut = 'brouillon'; END IF;
  ELSIF p_objet_type = 'facture' THEN
    -- D-254 : facture ou avoir CBG ; site = celui de la reconciliation (avoir : celle de la facture d'origine).
    SELECT coalesce(r.site_arrivee_id, r.site_depart_id) INTO site_id
      FROM public.factures f
      LEFT JOIN public.factures o ON o.id = f.facture_origine_id
      LEFT JOIN public.reconciliations r
        ON r.id = CASE WHEN f.type = 'avoir' THEN o.reconciliation_id ELSE f.reconciliation_id END
     WHERE f.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'invoices'; permis := public.facture_site_permise(p_objet_id); END IF;
  ELSIF p_objet_type = 'facture_fournisseur' THEN
    -- D-254 : facture du loueur ; aucun site fiable (D-225) : profils globaux.
    PERFORM 1 FROM public.factures_fournisseur ff WHERE ff.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'contracts'; site_id := NULL;
      permis := public.facture_fournisseur_site_permise(p_objet_id); END IF;
  ELSIF p_objet_type = 'paiement_fournisseur' THEN
    -- D-254 : preuve de paiement (ordre de virement, recu) ; perimetre D-225.
    SELECT p.facture_fournisseur_id, p.purchase_order_id INTO v_dep, v_arr
      FROM public.paiements_fournisseur p WHERE p.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'invoices'; site_id := NULL;
      permis := public.paiement_fournisseur_site_permis(v_dep, v_arr); END IF;
  ELSIF p_objet_type = 'ordre_travail' THEN
    -- D-254 : ordre de travail de maintenance ; perimetre site et engin.
    SELECT m.site_id, m.vehicle_id INTO site_id, v_veh FROM public.maintenance_orders m WHERE m.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance'; permis := public.ordre_travail_permis(site_id, v_veh); END IF;
  ELSIF p_objet_type = 'defaut_vehicule' THEN
    -- D-232 : preuve de la levee d'un defaut ; module ecrit par l'appelant (maintenance, sinon vehicles).
    SELECT dv.site_id, dv.vehicle_id INTO site_id, v_veh FROM public.defauts_vehicule dv WHERE dv.id = p_objet_id;
    IF FOUND THEN trouve := true;
      module := CASE WHEN public.has_module_write('maintenance') THEN 'maintenance' ELSE 'vehicles' END;
      permis := public.vehicule_permis(v_veh); END IF;
  ELSIF p_objet_type = 'demande_atelier' THEN
    -- D-240 : photos du constat ; le demandeur ou l'atelier du perimetre ; module ecrit par l'appelant.
    SELECT da.site_id, da.vehicle_id, da.demande_par INTO site_id, v_veh, v_auteur FROM public.demandes_atelier da WHERE da.id = p_objet_id;
    IF FOUND THEN trouve := true;
      module := CASE WHEN public.has_module_write('maintenance') THEN 'maintenance'
                     WHEN public.has_module_write('vehicles') THEN 'vehicles'
                     WHEN public.has_module_write('trips') THEN 'trips' ELSE 'maintenance' END;
      permis := v_auteur = auth.uid()
             OR ((public.has_module_write('maintenance') OR public.is_admin()) AND public.ordre_travail_permis(site_id, v_veh)); END IF;
  ELSIF p_objet_type = 'reception_carburant' THEN
    -- D-280 (R4) : certificat de reception d'une livraison CBG ; site du stockage.
    SELECT s.site_id INTO site_id FROM public.receptions_carburant r
      JOIN public.stockages_carburant s ON s.id = r.stockage_id WHERE r.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'fuel'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'bon_carburant' THEN
    -- D-280 (R4) : bon de distribution d'une ligne de fiche carburant ; site de la fiche.
    SELECT f.site_id INTO site_id FROM public.fiches_carburant_lignes l
      JOIN public.fiches_terrain f ON f.id = l.fiche_id WHERE l.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'fuel'; permis := public.site_permis(site_id); END IF;
  END IF;
  permis := coalesce(permis, false);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) TO service_role;

-- piece_objet_lisible : reprise de 20270113090000, types reception_carburant et bon_carburant ajoutes.
CREATE OR REPLACE FUNCTION public.piece_objet_lisible(p_objet_type text, p_objet_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  IF p_objet_type = 'voyage' THEN
    RETURN (public.has_module_view('trips') OR public.is_admin()) AND public.voyage_permis(p_objet_id)
       AND EXISTS (SELECT 1 FROM public.trips t WHERE t.id = p_objet_id);
  ELSIF p_objet_type = 'ticket_pesee_cbg' THEN
    RETURN (public.has_module_view('trips') OR public.has_module_view('invoices') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.tickets_pesee_cbg k WHERE k.id = p_objet_id AND public.voyage_permis(k.trip_id));
  ELSIF p_objet_type = 'releve_compteur' THEN
    RETURN (public.has_module_view('trips') OR public.has_module_view('contracts'))
       AND EXISTS (SELECT 1 FROM public.releves_compteur r WHERE r.id = p_objet_id AND public.vehicule_permis(r.vehicle_id));
  ELSIF p_objet_type = 'releve_cbg' THEN
    RETURN (public.has_module_view('trips') OR public.has_module_view('invoices') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.releves_cbg r WHERE r.id = p_objet_id AND public.site_permis(r.site_id));
  ELSIF p_objet_type = 'livraison_carburant_cbg' THEN
    RETURN (public.has_module_view('fuel') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.livraisons_carburant_cbg l WHERE l.id = p_objet_id AND public.site_permis(l.site_id));
  ELSIF p_objet_type = 'document' THEN
    RETURN public.document_permis(p_objet_id);
  ELSIF p_objet_type = 'pneu' THEN
    RETURN public.pneus_lecture_permise()
       AND EXISTS (SELECT 1 FROM public.tires t WHERE t.id = p_objet_id AND public.pneu_permis(t.vehicle_id, t.site_id));
  ELSIF p_objet_type = 'pneu_inspection' THEN
    RETURN public.pneus_lecture_permise()
       AND EXISTS (SELECT 1 FROM public.pneus_inspections d JOIN public.tires t ON t.id = d.tire_id
                    WHERE d.id = p_objet_id AND public.pneu_permis(t.vehicle_id, t.site_id));
  ELSIF p_objet_type = 'pneu_intervention' THEN
    RETURN public.pneus_lecture_permise()
       AND EXISTS (SELECT 1 FROM public.pneus_interventions i JOIN public.tires t ON t.id = i.tire_id
                    WHERE i.id = p_objet_id AND public.pneu_permis(t.vehicle_id, t.site_id));
  ELSIF p_objet_type = 'cachet' THEN
    RETURN public.is_admin()
        OR EXISTS (SELECT 1 FROM public.documents_cachets c WHERE c.id = p_objet_id AND c.responsable = auth.uid());
  ELSIF p_objet_type = 'fiche' THEN
    RETURN EXISTS (SELECT 1 FROM public.fiches_terrain f WHERE f.id = p_objet_id AND public.site_permis(f.site_id)
                    AND (public.has_module_view(public.fiche_module(f.type)) OR public.is_admin()));
  ELSIF p_objet_type = 'evenement_operationnel' THEN
    RETURN public.evenement_id_lisible(p_objet_id);
  ELSIF p_objet_type = 'plan_site' THEN
    -- D-206 : lisible si le plan l'est (politique de plans_site).
    RETURN EXISTS (SELECT 1 FROM public.plans_site ps WHERE ps.id = p_objet_id AND public.plan_site_lisible(ps.site_id, ps.statut));
  ELSIF p_objet_type = 'facture' THEN
    -- D-254 : meme regle que la politique de lecture de factures (module et D-225).
    RETURN (public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.factures f WHERE f.id = p_objet_id)
       AND public.facture_site_permise(p_objet_id);
  ELSIF p_objet_type = 'facture_fournisseur' THEN
    RETURN (public.has_module_view('contracts') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.factures_fournisseur ff WHERE ff.id = p_objet_id)
       AND public.facture_fournisseur_site_permise(p_objet_id);
  ELSIF p_objet_type = 'paiement_fournisseur' THEN
    RETURN (public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.paiements_fournisseur p WHERE p.id = p_objet_id
                    AND public.paiement_fournisseur_site_permis(p.facture_fournisseur_id, p.purchase_order_id));
  ELSIF p_objet_type = 'ordre_travail' THEN
    RETURN (public.has_module_view('maintenance') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.maintenance_orders m WHERE m.id = p_objet_id
                    AND public.ordre_travail_permis(m.site_id, m.vehicle_id));
  ELSIF p_objet_type = 'defaut_vehicule' THEN
    -- D-232 : meme regle que la politique de lecture de defauts_vehicule.
    RETURN EXISTS (SELECT 1 FROM public.defauts_vehicule dv WHERE dv.id = p_objet_id AND public.defaut_vehicule_lisible(dv.vehicle_id));
  ELSIF p_objet_type = 'demande_atelier' THEN
    -- D-240 : meme regle que la politique de lecture de demandes_atelier.
    RETURN EXISTS (SELECT 1 FROM public.demandes_atelier da WHERE da.id = p_objet_id
                    AND public.demande_atelier_lisible(da.demande_par, da.site_id, da.vehicle_id));
  ELSIF p_objet_type = 'reception_carburant' THEN
    -- D-280 (R4) : meme regle que la livraison CBG (droit carburant, site du stockage).
    RETURN (public.has_module_view('fuel') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.receptions_carburant r JOIN public.stockages_carburant s ON s.id = r.stockage_id
                    WHERE r.id = p_objet_id AND public.site_permis(s.site_id));
  ELSIF p_objet_type = 'bon_carburant' THEN
    -- D-280 (R4) : droit carburant, site de la fiche.
    RETURN (public.has_module_view('fuel') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.fiches_carburant_lignes l JOIN public.fiches_terrain f ON f.id = l.fiche_id
                    WHERE l.id = p_objet_id AND public.site_permis(f.site_id));
  END IF;
  RETURN false;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) TO authenticated, service_role;
