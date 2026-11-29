/*
  # Saisies terrain sur telephone : carburant, magasin par scan, pneus (lot M8, D-241)

  Etend la file hors ligne (D-103, D-210, D-230) aux gestes du pompiste, du
  magasinier et du pneumaticien depuis « Mon travail ».

  Idempotence. La porte des comptes (`sync_traiter_lot`) dedoublonne par
  (emetteur, client_id). Ce n'est pas suffisant pour une saisie faite EN LIGNE
  puis remise en file : `saisirHorsLigne` appelle d'abord la fonction ; si la
  reponse se perd apres l'ecriture (« serveur injoignable »), la saisie part
  en file avec un NOUVEAU client_id et serait rejouee. Chaque geste porte donc
  une cle client `p_cle_client` creee une fois par l'ecran et identique dans
  les deux chemins.
  - monter_pneu, demonter_pneu : deja idempotentes par `p_cle_client`
    (pneus_requetes_client, 20261121230000) : inscrites telles quelles.
  - receptionner_livraison_cbg, saisir_inventaire_carburant,
    transferer_carburant, mouvement_stock, permuter_pneu : sans cle. Elles ne
    sont PAS modifiees (appels existants intacts) ; une fonction d'emballage
    `<fonction>_terrain(p_cle_client, ...)` exige la cle, serialise deux
    envois de la meme cle (verrou consultatif), rend le resultat archive d'une
    cle deja traitee (meme auteur, meme operation) sans rappeler la fonction,
    sinon appelle la fonction d'origine (droits, perimetre site, controles
    inchanges) et archive le resultat dans `cles_client_terrain`.
  - receptionner_bon_commande : non inscrite (reception multi-lignes avec
    lots et numeros de pneus : ecran du bon de commande, en ligne).

  Magasin : `stock_items.code_barres_fabricant` (facultatif, unique quand il
  est renseigne, jamais deduit) saisi par `definir_article_stock` (reprise a
  l'identique de 20261215110000, champ ajoute) et cherche par le scanner.

  Additive et idempotente. Retour arriere :
  UPDATE public.sync_operations_autorisees SET actif = false WHERE decision = 'D-241';
*/

-- 1. Cles client des saisies terrain ---------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.cles_client_terrain (
  auteur uuid NOT NULL REFERENCES auth.users(id),
  cle text NOT NULL CHECK (char_length(cle) BETWEEN 8 AND 100),
  fonction text NOT NULL,
  resultat uuid,
  cree_le timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (auteur, cle)
);
COMMENT ON TABLE public.cles_client_terrain IS
  'D-241 : cle client d''une saisie terrain deja traitee (fonctions *_terrain) ; ecrite par ces fonctions seulement, lue par son auteur.';
ALTER TABLE public.cles_client_terrain ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.cles_client_terrain FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.cles_client_terrain TO authenticated;
GRANT ALL ON public.cles_client_terrain TO service_role;
DROP POLICY IF EXISTS lecture_auteur ON public.cles_client_terrain;
CREATE POLICY lecture_auteur ON public.cles_client_terrain FOR SELECT TO authenticated USING (auteur = auth.uid());

-- Resultat archive pour cette cle (meme auteur), NULL si la cle est nouvelle.
-- Verrou consultatif : deux envois simultanes de la meme cle sont serialises.
CREATE OR REPLACE FUNCTION public.cle_terrain_rejouee(p_cle text, p_fonction text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE r public.cles_client_terrain; v_cle text := btrim(coalesce(p_cle, ''));
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Session requise' USING ERRCODE = '42501';
  END IF;
  IF char_length(v_cle) NOT BETWEEN 8 AND 100 THEN
    RAISE EXCEPTION 'Cle client requise (8 a 100 caracteres) : elle rend la saisie terrain rejouable sans doublon' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('sigtb.terrain.cle:' || auth.uid()::text || ':' || v_cle));
  SELECT * INTO r FROM public.cles_client_terrain WHERE auteur = auth.uid() AND cle = v_cle;
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF r.fonction <> p_fonction THEN
    RAISE EXCEPTION 'Cle client deja utilisee pour une autre operation (%)', r.fonction USING ERRCODE = '23505';
  END IF;
  RETURN r.resultat;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.cle_terrain_rejouee(text, text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.cle_terrain_memoriser(p_cle text, p_fonction text, p_resultat uuid)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  INSERT INTO public.cles_client_terrain (auteur, cle, fonction, resultat)
  VALUES (auth.uid(), btrim(p_cle), p_fonction, p_resultat);
$$;
REVOKE EXECUTE ON FUNCTION public.cle_terrain_memoriser(text, text, uuid) FROM PUBLIC, anon, authenticated;

-- 2. Carburant --------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.receptionner_livraison_cbg_terrain(
  p_cle_client text, p_livraison_id uuid, p_stockage_id uuid, p_date timestamptz, p_volume_mesure numeric,
  p_volume_accepte numeric, p_methode text, p_motif_ecart text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid;
BEGIN
  v_id := public.cle_terrain_rejouee(p_cle_client, 'receptionner_livraison_cbg');
  IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  v_id := public.receptionner_livraison_cbg(p_livraison_id, p_stockage_id, p_date, p_volume_mesure, p_volume_accepte,
                                            p_methode, p_motif_ecart);
  PERFORM public.cle_terrain_memoriser(p_cle_client, 'receptionner_livraison_cbg', v_id);
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.saisir_inventaire_carburant_terrain(
  p_cle_client text, p_stockage_id uuid, p_date timestamptz, p_volume_mesure numeric, p_methode text, p_note text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid;
BEGIN
  v_id := public.cle_terrain_rejouee(p_cle_client, 'saisir_inventaire_carburant');
  IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  v_id := public.saisir_inventaire_carburant(p_stockage_id, p_date, p_volume_mesure, p_methode, p_note);
  PERFORM public.cle_terrain_memoriser(p_cle_client, 'saisir_inventaire_carburant', v_id);
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.transferer_carburant_terrain(
  p_cle_client text, p_source_id uuid, p_destination_id uuid, p_litres numeric, p_date timestamptz,
  p_reference text DEFAULT NULL, p_note text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid;
BEGIN
  v_id := public.cle_terrain_rejouee(p_cle_client, 'transferer_carburant');
  IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  v_id := public.transferer_carburant(p_source_id, p_destination_id, p_litres, p_date, p_reference, p_note);
  PERFORM public.cle_terrain_memoriser(p_cle_client, 'transferer_carburant', v_id);
  RETURN v_id;
END;
$$;

-- 3. Magasin : sortie vers un engin ou un ordre de travail, entree en stock ------------------------
-- Motif exige (porte dans la note du mouvement) ; une sortie designe l'engin
-- ou l'ordre de travail ; transfert, retour et inventaire restent aux fiches.
CREATE OR REPLACE FUNCTION public.mouvement_stock_terrain(
  p_cle_client text, p_article uuid, p_type text, p_quantite integer, p_motif text,
  p_depot_source uuid DEFAULT NULL, p_depot_destination uuid DEFAULT NULL, p_date timestamptz DEFAULT now(),
  p_vehicle_id uuid DEFAULT NULL, p_ordre_maintenance uuid DEFAULT NULL, p_reference text DEFAULT NULL,
  p_prix_unitaire bigint DEFAULT NULL, p_lots jsonb DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid; v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
BEGIN
  v_id := public.cle_terrain_rejouee(p_cle_client, 'mouvement_stock');
  IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  IF p_type IS NULL OR p_type NOT IN ('exit', 'entry') THEN
    RAISE EXCEPTION 'Sur le terrain : sortie (exit) ou entree (entry) seulement ; transfert, retour et inventaire par leur fiche'
      USING ERRCODE = '22023';
  END IF;
  IF v_motif IS NULL THEN
    RAISE EXCEPTION 'Motif du mouvement requis' USING ERRCODE = '22023';
  END IF;
  IF p_type = 'exit' AND p_vehicle_id IS NULL AND p_ordre_maintenance IS NULL THEN
    RAISE EXCEPTION 'Sortie : engin ou ordre de travail destinataire requis' USING ERRCODE = '22023';
  END IF;
  v_id := public.mouvement_stock(
    p_article => p_article, p_type => p_type, p_quantite => p_quantite,
    p_depot_source => CASE WHEN p_type = 'exit' THEN p_depot_source END,
    p_depot_destination => CASE WHEN p_type = 'entry' THEN p_depot_destination END,
    p_date => p_date, p_prix_unitaire => CASE WHEN p_type = 'entry' THEN p_prix_unitaire END,
    p_reference => p_reference, p_vehicle_id => p_vehicle_id, p_ordre_maintenance => p_ordre_maintenance,
    p_note => 'Terrain : ' || v_motif, p_lots => p_lots, p_reservation => NULL);
  PERFORM public.cle_terrain_memoriser(p_cle_client, 'mouvement_stock', v_id);
  RETURN v_id;
END;
$$;

-- 4. Pneus : permutation (montage et demontage ont deja leur cle) ----------------------------------
CREATE OR REPLACE FUNCTION public.permuter_pneu_terrain(
  p_cle_client text, p_tire uuid, p_position text, p_date timestamptz DEFAULT now(), p_km numeric DEFAULT NULL,
  p_motif text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid;
BEGIN
  v_id := public.cle_terrain_rejouee(p_cle_client, 'permuter_pneu');
  IF v_id IS NOT NULL THEN RETURN v_id; END IF;
  v_id := public.permuter_pneu(p_tire, p_position, p_date, p_km, p_motif);
  PERFORM public.cle_terrain_memoriser(p_cle_client, 'permuter_pneu', v_id);
  RETURN v_id;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.receptionner_livraison_cbg_terrain(text, uuid, uuid, timestamptz, numeric, numeric, text, text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.saisir_inventaire_carburant_terrain(text, uuid, timestamptz, numeric, text, text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.transferer_carburant_terrain(text, uuid, uuid, numeric, timestamptz, text, text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.mouvement_stock_terrain(text, uuid, text, integer, text, uuid, uuid, timestamptz, uuid, uuid, text, bigint, jsonb) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.permuter_pneu_terrain(text, uuid, text, timestamptz, numeric, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.receptionner_livraison_cbg_terrain(text, uuid, uuid, timestamptz, numeric, numeric, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.saisir_inventaire_carburant_terrain(text, uuid, timestamptz, numeric, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.transferer_carburant_terrain(text, uuid, uuid, numeric, timestamptz, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.mouvement_stock_terrain(text, uuid, text, integer, text, uuid, uuid, timestamptz, uuid, uuid, text, bigint, jsonb) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.permuter_pneu_terrain(text, uuid, text, timestamptz, numeric, text) TO authenticated, service_role;

-- 5. Code-barres fabricant des articles -------------------------------------------------------------
ALTER TABLE public.stock_items ADD COLUMN IF NOT EXISTS code_barres_fabricant text;
ALTER TABLE public.stock_items DROP CONSTRAINT IF EXISTS stock_items_code_barres_fabricant_check;
ALTER TABLE public.stock_items ADD CONSTRAINT stock_items_code_barres_fabricant_check
  CHECK (code_barres_fabricant IS NULL OR (code_barres_fabricant = btrim(code_barres_fabricant)
         AND char_length(code_barres_fabricant) BETWEEN 1 AND 64));
CREATE UNIQUE INDEX IF NOT EXISTS stock_items_code_barres_fabricant_uniq
  ON public.stock_items (code_barres_fabricant) WHERE code_barres_fabricant IS NOT NULL;
COMMENT ON COLUMN public.stock_items.code_barres_fabricant IS
  'D-241 : code-barres imprime par le fabricant (EAN, UPC, Code 128...), facultatif, saisi par definir_article_stock, cherche par le scanner ; jamais deduit.';

-- Reprise de 20261215110000 : seul le champ code_barres_fabricant est ajoute.
CREATE OR REPLACE FUNCTION public.definir_article_stock(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.stock_items;
  n public.stock_items;
BEGIN
  PERFORM public.exiger_ecriture_stock();
  -- quantity_in_stock ne se saisit pas : il se calcule des mouvements (D-044).
  PERFORM public.champs_saisie(p_donnees, ARRAY['item_code', 'name', 'description', 'unit_of_measure', 'unit_price',
    'minimum_threshold', 'suivi', 'code_barres_fabricant']);

  IF p_id IS NULL THEN
    n := jsonb_populate_record(NULL::public.stock_items, p_donnees);
    IF nullif(btrim(coalesce(n.item_code, '')), '') IS NULL OR nullif(btrim(coalesce(n.name, '')), '') IS NULL THEN
      RAISE EXCEPTION 'Code et designation requis' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.stock_items (item_code, name, description, unit_of_measure, unit_price, minimum_threshold, suivi, active,
                                    code_barres_fabricant)
    VALUES (btrim(n.item_code), btrim(n.name), n.description, coalesce(nullif(btrim(n.unit_of_measure), ''), 'piece'),
      n.unit_price, coalesce(n.minimum_threshold, 0), coalesce(n.suivi, 'aucun'), true,
      nullif(btrim(coalesce(n.code_barres_fabricant, '')), ''))
    RETURNING * INTO n;
    PERFORM public.journaliser_referentiel('stock_items', 'stock', n.id::text, 'creation', NULL, to_jsonb(n), p_motif);
    RETURN n.id;
  END IF;

  SELECT * INTO v_avant FROM public.stock_items WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Article introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF v_avant.active = false THEN
    RAISE EXCEPTION 'Article archive : il ne se modifie plus' USING ERRCODE = '22023';
  END IF;
  PERFORM public.motif_obligatoire(p_motif, 'modifier un article enregistre');
  n := jsonb_populate_record(v_avant, p_donnees);
  IF nullif(btrim(coalesce(n.item_code, '')), '') IS NULL OR nullif(btrim(coalesce(n.name, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Code et designation requis' USING ERRCODE = '22023';
  END IF;
  -- garde_suivi_article : le suivi ne change que sans stock.
  UPDATE public.stock_items SET
    item_code = btrim(n.item_code), name = btrim(n.name), description = n.description,
    unit_of_measure = coalesce(nullif(btrim(n.unit_of_measure), ''), 'piece'), unit_price = n.unit_price,
    minimum_threshold = coalesce(n.minimum_threshold, 0), suivi = coalesce(n.suivi, 'aucun'),
    code_barres_fabricant = nullif(btrim(coalesce(n.code_barres_fabricant, '')), ''), updated_at = now()
  WHERE id = p_id
  RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('stock_items', 'stock', p_id::text, 'modification', to_jsonb(v_avant), to_jsonb(n), p_motif);
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_article_stock(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_article_stock(uuid, jsonb, text) TO authenticated, service_role;

-- 6. Liste blanche hors ligne (emetteur compte seul) -----------------------------------------------
INSERT INTO public.sync_operations_autorisees (fonction, famille, regle_conflit, codes_conflit, description, decision, emetteurs) VALUES
  ('receptionner_livraison_cbg_terrain', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Reception d''une livraison CBG en cuve depuis le telephone : idempotente par p_cle_client ; une livraison deja receptionnee est refusee', 'D-241', ARRAY['compte']),
  ('saisir_inventaire_carburant_terrain', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Inventaire (jaugeage) d''une cuve depuis le telephone : idempotent par p_cle_client ; refuse si un inventaire attend deja une decision', 'D-241', ARRAY['compte']),
  ('transferer_carburant_terrain', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Transfert entre cuves depuis le telephone : idempotent par p_cle_client', 'D-241', ARRAY['compte']),
  ('mouvement_stock_terrain', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Sortie vers un engin ou un ordre de travail, ou entree en stock, apres scan d''un article : idempotente par p_cle_client ; stock insuffisant a arbitrer', 'D-241', ARRAY['compte']),
  ('monter_pneu', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Montage d''un pneu apres scan : idempotent par p_cle_client (pneus_requetes_client) ; position occupee ou pneu deja monte a arbitrer', 'D-241', ARRAY['compte']),
  ('demonter_pneu', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Demontage d''un pneu apres scan : idempotent par p_cle_client (pneus_requetes_client)', 'D-241', ARRAY['compte']),
  ('permuter_pneu_terrain', 'declaration_terrain', 'arbitrage', ARRAY['22023', '23505', '23503', '40001'],
   'Permutation d''un pneu apres scan : idempotente par p_cle_client', 'D-241', ARRAY['compte'])
ON CONFLICT (fonction) DO UPDATE SET famille = EXCLUDED.famille, regle_conflit = EXCLUDED.regle_conflit,
  codes_conflit = EXCLUDED.codes_conflit, description = EXCLUDED.description, decision = EXCLUDED.decision,
  emetteurs = EXCLUDED.emetteurs, actif = true;
