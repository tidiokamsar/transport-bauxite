/*
  # Decisions du proprietaire du 2026-11-22 sur les fiches (D-180)

  Migration additive et idempotente. Aucune table, aucune fonction metier du
  registre retiree ; seules des fonctions de ligne du moteur generique
  (D-170) sont redefinies a partir de leur derniere definition.

  1. Registre carburant : pas de second avis apres une fiche de cuve.
     La fiche impose deja deux personnes (saisisseur et valideur distincts,
     separation_violee dans valider_fiche). Alignement sur la FC (pilote
     D-140, 20261130110000) : la piece du registre est ecrite au nom du
     SAISISSEUR de la ligne (comme la FC ecrit la distribution au nom de
     fiches_carburant_lignes.saisi_par), puis la validation de la fiche
     vaut decision du registre par decider_mouvement_carburant ou
     decider_inventaire_carburant (separation controlee par ces fonctions :
     l'auteur de la piece est le saisisseur, le decideur est le valideur),
     quand la cuve est ouverte (solde valide connu). Sinon la piece reste
     « a valider » au registre, comme aujourd'hui.
     Les fonctions metier du registre (receptionner_livraison_cbg,
     saisir_inventaire_carburant, transferer_carburant, 20261115090000)
     ecrivent auth.uid() (le valideur) comme auteur et la garde
     garde_mouvement_carburant fige saisi_par : leurs gardes sont donc
     reprises a l'identique dans les fonctions de ligne, qui ecrivent au
     nom du saisisseur. Les fonctions metier restent inchangees pour leurs
     autres appelants.
     - FCL (fiche_ligne_livraison_carburant) : reception decidee si la cuve
       est ouverte ;
     - FJC (fiche_ligne_inventaire_cuve) : inventaire decide si la cuve est
       ouverte (ajustement = ecart, regle de decider_inventaire_carburant) ;
       un inventaire qui OUVRE la cuve (aucun inventaire valide, solde
       theorique NULL) reste a valider au registre : regle D-041 de
       l'ouverture conservee (decision d'une autre personne que l'auteur) ;
     - FTC (fiche_ligne_transfert_cuves) : transfert decide en bloc (sortie
       et entree) si les deux cuves sont ouvertes (decider_mouvement_carburant
       l'exige) ; la cuve source l'est toujours (refus sinon).
     Messages de controle de la FJC ajustes (fiche_ecarts_inventaire_cuve).
  2. Droits des valideurs de FAV, FCS et FPR : les fonctions metier
     (enregistrer_controle_depart, cloturer_shift / cloturer_poste,
     pointer_presence) exigent l'ecriture sur trips ; garde claire en tete
     des fonctions de ligne : « Droit d'ecriture sur l'exploitation requis
     pour valider cette fiche ». Aucun droit elargi (voir D-180).
*/

-- =====================================================================
-- 1. Aides
-- =====================================================================
-- Auteur de la saisie d'une ligne generique en cours d'application :
-- premiere ligne non appliquee de meme contenu (fiche_appliquer_generique
-- parcourt les lignes par rang et marque chacune appliquee avant la
-- suivante), a defaut le saisisseur de la fiche.
CREATE OR REPLACE FUNCTION public.fiche_ligne_saisisseur(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE sql STABLE SET search_path = '' AS $$
  SELECT coalesce(
    (SELECT coalesce(y.modifie_par, y.saisi_par) FROM public.fiches_lignes_generiques y
      WHERE y.fiche_id = p_fiche.id AND y.appliquee_le IS NULL AND y.donnees = l
      ORDER BY y.rang LIMIT 1),
    p_fiche.saisie_par);
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_ligne_saisisseur(public.fiches_terrain, jsonb) FROM PUBLIC, anon, authenticated;

-- La validation d'une fiche de cuve vaut decision du registre quand toutes
-- les cuves du mouvement (ou du transfert) sont ouvertes et que l'auteur de
-- la saisie est connu ; decider_mouvement_carburant controle la separation.
CREATE OR REPLACE FUNCTION public.fiche_decider_mouvement_cuve(p_mvt uuid, p_auteur uuid, p_numero text)
RETURNS boolean LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE m public.mouvements_carburant;
BEGIN
  SELECT * INTO m FROM public.mouvements_carburant WHERE id = p_mvt;
  IF p_auteur IS NULL OR m.id IS NULL OR m.statut <> 'a_valider' THEN
    RETURN false;
  END IF;
  IF EXISTS (SELECT 1 FROM public.mouvements_carburant x
              WHERE (x.id = m.id OR (m.transfert_id IS NOT NULL AND x.transfert_id = m.transfert_id))
                AND public.solde_stockage_carburant(x.stockage_id) IS NULL) THEN
    RETURN false;
  END IF;
  PERFORM public.decider_mouvement_carburant(m.id, true, 'Fiche ' || p_numero || ' validee');
  RETURN true;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_decider_mouvement_cuve(uuid, uuid, text) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 2. FCL : reception en cuve (reprise de 20261206120000)
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fiche_ligne_livraison_carburant(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_bon text := public.fiche_val_texte(l, 'bon_livraison');
  v_liv public.livraisons_carburant_cbg;
  v_quand timestamptz := public.fiche_val_instant(p_fiche.date_fiche, l, 'reception_le');
  v_mesure numeric := public.fiche_val_num(l, 'litres_mesures');
  v_accepte numeric := public.fiche_val_num(l, 'litres_acceptes');
  v_methode text := public.fiche_val_texte(l, 'methode');
  v_motif text := public.fiche_val_texte(l, 'motif_ecart');
  v_auteur uuid := public.fiche_ligne_saisisseur(p_fiche, l);
  s public.stockages_carburant; v_id uuid; v_mvt uuid;
BEGIN
  IF p_fiche.stockage_id IS NULL THEN
    RAISE EXCEPTION 'Fiche sans cuve de reception : l''imprimer depuis la cuve' USING ERRCODE = '22023';
  END IF;
  IF v_bon IS NULL THEN
    RAISE EXCEPTION 'Numero du bon de livraison CBG non lu sur la feuille' USING ERRCODE = '22023';
  END IF;
  v_liv := public.fiche_mc_livraison(v_bon);
  -- Le prix vient du bon CBG, saisi sur la livraison (enregistrer_livraison_cbg
  -- l'exige) ; la fiche terrain n'en porte pas : aucune livraison n'est creee ici.
  IF v_liv.id IS NULL THEN
    RAISE EXCEPTION 'Livraison CBG « % » non enregistree : la saisir avec le prix du bon dans « Livraisons et factures CBG », puis valider la fiche', v_bon
      USING ERRCODE = '22023';
  END IF;
  IF v_quand IS NULL OR v_mesure IS NULL OR v_accepte IS NULL OR v_methode IS NULL THEN
    RAISE EXCEPTION 'Heure de reception, mesure, litres mesures et litres acceptes requis' USING ERRCODE = '22023';
  END IF;
  -- Gardes de receptionner_livraison_cbg (20261115090000), a l'identique ;
  -- la piece est ecrite au nom du saisisseur (D-180).
  s := public.stockage_ecrivable(p_fiche.stockage_id);
  SELECT * INTO v_liv FROM public.livraisons_carburant_cbg WHERE id = v_liv.id FOR UPDATE;
  IF v_liv.site_id <> s.site_id THEN
    RAISE EXCEPTION 'Le stockage % n''est pas sur le site de la livraison', s.code USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.receptions_carburant WHERE livraison_id = v_liv.id) THEN
    RAISE EXCEPTION 'Livraison % deja receptionnee', v_liv.reference USING ERRCODE = '22023';
  END IF;
  IF v_quand > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'Date de reception requise, pas dans le futur' USING ERRCODE = '22023';
  END IF;
  IF v_mesure <= 0 OR v_accepte <= 0 OR v_accepte > v_mesure THEN
    RAISE EXCEPTION 'Volumes mesure et accepte positifs, accepte au plus egal au mesure' USING ERRCODE = '22023';
  END IF;
  IF v_methode NOT IN ('jauge', 'pige', 'compteur', 'autre') THEN
    RAISE EXCEPTION 'Methode de mesure inconnue' USING ERRCODE = '22023';
  END IF;
  IF (v_accepte <> v_liv.volume_litres OR v_mesure <> v_liv.volume_litres) AND v_motif IS NULL THEN
    RAISE EXCEPTION 'Ecart avec le volume du document CBG : motif requis' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.receptions_carburant (livraison_id, stockage_id, date_reception, volume_mesure,
    volume_accepte, methode_mesure, motif_ecart, cree_par)
  VALUES (v_liv.id, s.id, v_quand, v_mesure, v_accepte, v_methode, v_motif, coalesce(v_auteur, auth.uid()))
  RETURNING id INTO v_id;
  INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, reference_piece,
    reception_id, note, saisi_par)
  VALUES (s.id, 'reception', v_accepte, v_quand, v_liv.reference, v_id, 'Fiche ' || p_fiche.numero,
    coalesce(v_auteur, auth.uid()))
  RETURNING id INTO v_mvt;
  PERFORM public.fiche_decider_mouvement_cuve(v_mvt, v_auteur, p_fiche.numero);
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_ligne_livraison_carburant(public.fiches_terrain, jsonb) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 3. FJC : inventaire de cuve (reprise de 20261206120000)
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fiche_ligne_inventaire_cuve(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_quand timestamptz := public.fiche_val_instant(p_fiche.date_fiche, l, 'mesure_le');
  v_volume numeric := public.fiche_val_num(l, 'volume');
  v_methode text := public.fiche_val_texte(l, 'methode');
  v_auteur uuid := public.fiche_ligne_saisisseur(p_fiche, l);
  s public.stockages_carburant; v_theorique numeric; v_id uuid;
BEGIN
  IF p_fiche.stockage_id IS NULL THEN
    RAISE EXCEPTION 'Fiche sans cuve : l''imprimer depuis la cuve' USING ERRCODE = '22023';
  END IF;
  IF v_quand IS NULL OR v_volume IS NULL OR v_methode IS NULL THEN
    RAISE EXCEPTION 'Heure de la mesure, methode et volume mesure requis' USING ERRCODE = '22023';
  END IF;
  -- Gardes de saisir_inventaire_carburant (20261115090000), a l'identique ;
  -- l'inventaire est ecrit au nom du saisisseur (D-180).
  s := public.stockage_ecrivable(p_fiche.stockage_id);
  IF v_quand > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'Date de mesure requise, pas dans le futur' USING ERRCODE = '22023';
  END IF;
  IF v_volume < 0 OR v_volume > s.capacite_litres THEN
    RAISE EXCEPTION 'Volume mesure entre 0 et la capacite du stockage (% L)', s.capacite_litres USING ERRCODE = '22023';
  END IF;
  IF v_methode NOT IN ('jauge', 'pige', 'compteur', 'autre') THEN
    RAISE EXCEPTION 'Methode de mesure inconnue' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.inventaires_carburant WHERE stockage_id = s.id AND statut = 'a_valider') THEN
    RAISE EXCEPTION 'Un inventaire de ce stockage attend deja une decision' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.mouvements_carburant WHERE stockage_id = s.id AND statut = 'a_valider') THEN
    RAISE EXCEPTION 'Des mouvements de ce stockage attendent une decision : traitez-les avant l''inventaire'
      USING ERRCODE = '22023';
  END IF;
  v_theorique := public.solde_stockage_carburant(s.id);
  INSERT INTO public.inventaires_carburant (stockage_id, date_mesure, volume_mesure, methode_mesure,
    solde_theorique, ecart, note, cree_par)
  VALUES (s.id, v_quand, v_volume, v_methode, v_theorique, v_volume - coalesce(v_theorique, 0),
    concat_ws(' ; ', 'Fiche ' || p_fiche.numero, 'hauteur ' || public.fiche_val_texte(l, 'hauteur') || ' cm',
      'temperature ' || public.fiche_val_texte(l, 'temperature') || ' C', 'index pompe ' || public.fiche_val_texte(l, 'index_pompe')),
    coalesce(v_auteur, auth.uid()))
  RETURNING id INTO v_id;
  -- Cuve ouverte : la validation de la fiche vaut decision (ajustement egal a
  -- l'ecart). Inventaire d'ouverture : decision au registre (D-041).
  IF v_auteur IS NOT NULL AND v_theorique IS NOT NULL THEN
    PERFORM public.decider_inventaire_carburant(v_id, true, 'Fiche ' || p_fiche.numero || ' validee');
  END IF;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_ligne_inventaire_cuve(public.fiches_terrain, jsonb) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.fiche_ecarts_inventaire_cuve(p_fiche_id uuid)
RETURNS void LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  f public.fiches_terrain; l public.fiches_lignes_generiques; s public.stockages_carburant; v_volume numeric; v_solde numeric;
  v_quand timestamptz;
BEGIN
  SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche_id;
  SELECT * INTO s FROM public.stockages_carburant WHERE id = f.stockage_id;
  IF s.id IS NULL THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('sans_cuve', 'alerte', 'Fiche sans cuve : la validation sera refusee', f.numero, NULL, NULL);
    RETURN;
  END IF;
  IF EXISTS (SELECT 1 FROM public.inventaires_carburant i WHERE i.stockage_id = s.id AND i.statut = 'a_valider') THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('inventaire_en_attente', 'alerte',
      'Un inventaire de la cuve attend deja une decision au registre : la validation sera refusee', s.code, NULL, NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.mouvements_carburant m WHERE m.stockage_id = s.id AND m.statut = 'a_valider') THEN
    INSERT INTO pg_temp.ecarts_fiche VALUES ('mouvements_en_attente', 'alerte',
      'Des mouvements de la cuve attendent une decision au registre : les traiter avant de valider l''inventaire', s.code, NULL, NULL);
  END IF;
  v_solde := public.solde_stockage_carburant(s.id);
  FOR l IN SELECT * FROM public.fiches_lignes_generiques WHERE fiche_id = f.id ORDER BY rang LOOP
    PERFORM public.fiche_mc_illisible(l.donnees, ARRAY['mesure_le', 'hauteur', 'volume', 'temperature', 'index_pompe'], s.code);
    v_volume := public.fiche_mc_num(l.donnees, 'volume');
    v_quand := public.fiche_mc_instant(f.date_fiche, l.donnees, 'mesure_le');
    IF v_volume IS NOT NULL AND (v_volume < 0 OR v_volume > s.capacite_litres) THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('volume_hors_capacite', 'alerte',
        'Volume mesure hors de la capacite de la cuve : la validation sera refusee', s.code, s.capacite_litres::text, v_volume::text);
    END IF;
    IF v_quand IS NOT NULL AND v_quand > now() + interval '5 minutes' THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('mesure_future', 'alerte', 'Mesure datee dans le futur : la validation sera refusee',
        s.code, NULL, v_quand::text);
    END IF;
    IF v_solde IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('inventaire_ouverture', 'info',
        'Aucun inventaire valide : cette mesure ouvrira le stock de la cuve apres decision au registre par une autre personne que le saisisseur',
        s.code, NULL, v_volume::text);
    ELSIF v_volume IS NOT NULL AND v_volume <> v_solde THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('ecart_inventaire', 'info',
        'Volume mesure different du stock valide du registre : la validation de la fiche ajustera le stock de l''ecart', s.code, v_solde::text, v_volume::text);
    END IF;
    IF public.fiche_val_texte(l.donnees, 'methode') IN ('jauge', 'pige') AND public.fiche_val_texte(l.donnees, 'hauteur') IS NULL THEN
      INSERT INTO pg_temp.ecarts_fiche VALUES ('hauteur_absente', 'info', 'Hauteur lue non reportee', s.code, NULL, NULL);
    END IF;
  END LOOP;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_ecarts_inventaire_cuve(uuid) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 4. FTC : transfert entre cuves (reprise de 20261206120000)
-- =====================================================================
CREATE OR REPLACE FUNCTION public.fiche_ligne_transfert_cuves(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  src public.stockages_carburant; dst public.stockages_carburant;
  v_code text := public.fiche_val_texte(l, 'destination');
  v_litres numeric := public.fiche_val_num(l, 'litres');
  v_quand timestamptz := public.fiche_val_instant(p_fiche.date_fiche, l, 'heure');
  v_auteur uuid := public.fiche_ligne_saisisseur(p_fiche, l);
  v_dispo numeric; v_transfert uuid := gen_random_uuid(); v_note text; v_mvt uuid;
BEGIN
  SELECT * INTO src FROM public.stockages_carburant WHERE id = p_fiche.stockage_id;
  IF src.id IS NULL THEN
    RAISE EXCEPTION 'Fiche sans cuve source : l''imprimer depuis la cuve' USING ERRCODE = '22023';
  END IF;
  IF v_code IS NULL OR v_litres IS NULL OR v_quand IS NULL THEN
    RAISE EXCEPTION 'Heure, cuve destination et litres requis' USING ERRCODE = '22023';
  END IF;
  dst := public.fiche_mc_cuve(v_code);
  IF dst.id IS NULL THEN
    RAISE EXCEPTION 'Cuve destination « % » inconnue de SIGTB', v_code USING ERRCODE = '22023';
  END IF;
  -- Stock source suffisant : solde valide moins les sorties deja en attente
  -- (dont les lignes precedentes de la fiche).
  v_dispo := public.fiche_mc_disponible(src.id);
  IF v_dispo IS NULL THEN
    RAISE EXCEPTION 'Cuve source % non ouverte : valider d''abord son inventaire (FJC)', src.code USING ERRCODE = '22023';
  END IF;
  IF v_litres > v_dispo THEN
    RAISE EXCEPTION 'Stock insuffisant dans la cuve % : % L disponibles (stock valide moins sorties en attente), % L transferes',
      src.code, v_dispo, v_litres USING ERRCODE = '22023';
  END IF;
  -- Gardes de transferer_carburant (20261115090000), a l'identique ; le
  -- transfert est ecrit au nom du saisisseur (D-180).
  src := public.stockage_ecrivable(src.id);
  dst := public.stockage_ecrivable(dst.id);
  IF src.id = dst.id THEN
    RAISE EXCEPTION 'Source et destination identiques' USING ERRCODE = '22023';
  END IF;
  IF v_litres <= 0 THEN
    RAISE EXCEPTION 'Quantite positive requise' USING ERRCODE = '22023';
  END IF;
  IF v_quand > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'Date du transfert requise, pas dans le futur' USING ERRCODE = '22023';
  END IF;
  v_note := concat_ws(' ; ', 'Fiche ' || p_fiche.numero || ' vers ' || dst.code,
    'index pompe ' || public.fiche_val_texte(l, 'index_debut') || ' a ' || public.fiche_val_texte(l, 'index_fin'));
  INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, reference_piece,
    transfert_id, note, saisi_par)
  VALUES (src.id, 'transfert_sortie', -v_litres, v_quand, p_fiche.numero, v_transfert, v_note, coalesce(v_auteur, auth.uid()))
  RETURNING id INTO v_mvt;
  INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, reference_piece,
    transfert_id, note, saisi_par)
  VALUES (dst.id, 'transfert_entree', v_litres, v_quand, p_fiche.numero, v_transfert, v_note, coalesce(v_auteur, auth.uid()));
  PERFORM public.fiche_decider_mouvement_cuve(v_mvt, v_auteur, p_fiche.numero);
  RETURN v_transfert;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_ligne_transfert_cuves(public.fiches_terrain, jsonb) FROM PUBLIC, anon, authenticated;

-- =====================================================================
-- 5. Valideurs de FAV, FCS, FPR : garde claire sur le droit trips
-- =====================================================================
-- FAV : reprise de 20261206100000 ; enregistrer_controle_depart exige
-- l'ecriture sur trips ou l'administration.
CREATE OR REPLACE FUNCTION public.fiche_ligne_controle_avant_depart(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  e jsonb := public.fiche_entete_generique(p_fiche); x record; v_id uuid; v_point uuid;
  v_points jsonb := '[]'::jsonb; v_hors text[] := '{}'; v_quand timestamptz; v_libelle text; v_conducteur text;
BEGIN
  IF NOT (public.has_module_write('trips') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur l''exploitation requis pour valider cette fiche' USING ERRCODE = '42501';
  END IF;
  IF p_fiche.vehicle_id IS NULL THEN
    RAISE EXCEPTION 'Fiche % sans engin : la FAV s''imprime pour un engin', p_fiche.numero USING ERRCODE = '22023';
  END IF;
  SELECT y.objet_id INTO v_id FROM public.fiches_lignes_generiques y
   WHERE y.fiche_id = p_fiche.id AND y.appliquee_le IS NOT NULL AND y.objet_id IS NOT NULL ORDER BY y.rang LIMIT 1;
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;
  v_quand := public.fiche_instant_poste(p_fiche, e, 'heure');
  IF v_quand IS NULL THEN
    RAISE EXCEPTION 'Fiche % : heure du controle non saisie (prise de poste)', p_fiche.numero USING ERRCODE = '22023';
  END IF;
  FOR x IN SELECT y.rang, y.donnees FROM public.fiches_lignes_generiques y WHERE y.fiche_id = p_fiche.id ORDER BY y.rang LOOP
    v_libelle := public.fiche_val_texte(x.donnees, 'point');
    v_point := NULL;
    SELECT pc.id INTO v_point FROM public.points_controle_depart pc
     WHERE pc.actif AND lower(btrim(pc.libelle)) = lower(coalesce(v_libelle, '')) ORDER BY pc.ordre LIMIT 1;
    IF v_point IS NULL THEN
      v_hors := v_hors || concat_ws(' : ', coalesce(v_libelle, 'ligne ' || x.rang),
        concat_ws(', ', public.fiche_val_texte(x.donnees, 'resultat'), public.fiche_val_texte(x.donnees, 'observation')));
      CONTINUE;
    END IF;
    IF v_points @> jsonb_build_array(jsonb_build_object('point', v_point)) THEN
      RAISE EXCEPTION 'Point « % » porte deux fois sur la fiche %', v_libelle, p_fiche.numero USING ERRCODE = '22023';
    END IF;
    v_points := v_points || jsonb_build_array(jsonb_build_object('point', v_point,
      'resultat', lower(coalesce(public.fiche_val_texte(x.donnees, 'resultat'), '')),
      'observation', public.fiche_val_texte(x.donnees, 'observation')));
  END LOOP;
  v_conducteur := public.fiche_val_texte(e, 'conducteur');
  RETURN public.enregistrer_controle_depart(p_fiche.vehicle_id, v_points,
    CASE WHEN v_conducteur IS NULL THEN p_fiche.driver_id ELSE public.fiche_val_chauffeur(p_fiche, e, 'conducteur') END,
    NULL, v_quand, public.fiche_val_num(e, 'compteur_km'),
    concat_ws(' ; ', 'Fiche ' || p_fiche.numero,
      CASE WHEN v_conducteur IS NOT NULL THEN 'Conducteur : ' || v_conducteur END,
      CASE WHEN public.fiche_val_texte(e, 'horametre') IS NOT NULL THEN 'Horametre : ' || public.fiche_val_texte(e, 'horametre') END,
      CASE WHEN cardinality(v_hors) > 0 THEN 'Points hors liste : ' || array_to_string(v_hors, ' | ') END));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_ligne_controle_avant_depart(public.fiches_terrain, jsonb) FROM PUBLIC, anon, authenticated;

-- FCS : reprise de 20261206130000 ; cloturer_shift et cloturer_poste
-- passent par poste_ecrivable(..., 'trips', ...).
CREATE OR REPLACE FUNCTION public.fiche_ligne_cloture_poste(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  v_poste uuid := coalesce(nullif(l ->> 'poste_id', '')::uuid, p_fiche.poste_id); v_rapport text;
BEGIN
  IF NOT public.has_module_write('trips') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur l''exploitation requis pour valider cette fiche' USING ERRCODE = '42501';
  END IF;
  IF v_poste IS NULL THEN
    RAISE EXCEPTION 'Fiche % sans poste : imprimer la fiche de cloture depuis le poste', p_fiche.numero USING ERRCODE = '22023';
  END IF;
  v_rapport := nullif(concat_ws(E'\n',
    'Evenements du poste : ' || public.fiche_val_texte(l, 'evenements'),
    'Engins immobilises : ' || public.fiche_val_texte(l, 'engins_immobilises'),
    public.fiche_val_texte(l, 'rapport'),
    'Passation : ' || nullif(concat_ws(' a ', public.fiche_val_texte(l, 'chef_sortant'), public.fiche_val_texte(l, 'chef_entrant')), ''),
    'Fiche ' || p_fiche.numero), '');
  PERFORM public.cloturer_shift(v_poste, public.fiche_val_texte(l, 'consignes_sortie'), v_rapport,
    public.fiche_val_texte(l, 'motif_voyages_non_termines'), NULL);
  RETURN v_poste;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_ligne_cloture_poste(public.fiches_terrain, jsonb) FROM PUBLIC, anon, authenticated;

-- FPR : reprise de 20261206130000 ; pointer_presence et affecter_au_poste
-- passent par poste_ecrivable(..., 'trips', ...).
CREATE OR REPLACE FUNCTION public.fiche_ligne_presence_poste(p_fiche public.fiches_terrain, l jsonb)
RETURNS uuid LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE
  p public.postes; v_driver uuid; v_membre uuid; v_arrivee timestamptz; v_debut time; v_min integer; v_retard integer;
  v_absent boolean := coalesce(public.fiche_val_bool(l, 'absent'), false);
BEGIN
  IF NOT public.has_module_write('trips') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur l''exploitation requis pour valider cette fiche' USING ERRCODE = '42501';
  END IF;
  IF p_fiche.poste_id IS NULL THEN
    RAISE EXCEPTION 'Fiche % sans poste : imprimer la feuille de presence depuis le poste', p_fiche.numero USING ERRCODE = '22023';
  END IF;
  -- Droit, perimetre et etat du poste (ouvert ou en cours), pour toute ligne.
  p := public.poste_ecrivable(p_fiche.poste_id, 'trips', 'ouvert');
  v_arrivee := public.fiche_val_instant(p_fiche.date_fiche, l, 'arrivee');
  IF v_absent AND v_arrivee IS NOT NULL THEN
    RAISE EXCEPTION '« % » marque absent avec une heure d''arrivee : renvoyer a corriger', l ->> 'nom' USING ERRCODE = '22023';
  END IF;
  IF NOT v_absent AND v_arrivee IS NULL THEN
    RAISE EXCEPTION '« % » : ni heure d''arrivee ni absence', l ->> 'nom' USING ERRCODE = '22023';
  END IF;
  v_driver := public.fiche_val_chauffeur(p_fiche, l, 'nom');
  IF v_driver IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT e.id INTO v_membre FROM public.postes_equipe e
   WHERE e.poste_id = p.id AND e.driver_id = v_driver ORDER BY (e.vehicle_id IS NULL) DESC LIMIT 1;
  IF v_membre IS NULL THEN
    IF v_absent THEN RETURN NULL; END IF;
    v_membre := public.affecter_au_poste(p.id, v_driver, NULL);
  END IF;
  IF NOT v_absent THEN
    SELECT w.start_time INTO v_debut FROM public.work_shifts w WHERE w.id = p.shift_id;
    IF v_debut IS NOT NULL THEN
      v_min := ((floor(extract(epoch FROM ((v_arrivee AT TIME ZONE 'UTC')::time - v_debut)) / 60)::integer % 1440) + 1440) % 1440;
      v_retard := CASE WHEN v_min BETWEEN 1 AND 720 THEN v_min ELSE 0 END;
    END IF;
  END IF;
  PERFORM public.pointer_presence(v_membre, NOT v_absent, v_retard,
    CASE WHEN v_absent THEN public.fiche_val_texte(l, 'motif_absence') END);
  RETURN v_membre;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_ligne_presence_poste(public.fiches_terrain, jsonb) FROM PUBLIC, anon, authenticated;
