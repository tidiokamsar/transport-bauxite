/*
  # Garde de site des ecritures financieres (D-226 proposee)

  Constat (revue independante de la PR #223, I4 ; contre-revue W1 a W3) :
  les fonctions d'ecriture financieres (SECURITY DEFINER) controlent le
  droit de module, pas le site de la piece. Un compte du site A qui connait
  l'identifiant d'une piece du site B pouvait la soumettre, signer, emettre,
  annuler, l'encaisser, la relancer, lui faire un avoir, ouvrir, actualiser
  ou clore sa reconciliation, en decider une ligne, saisir, controler ou
  regulariser une facture Neemba, proposer, decider, controler, executer ou
  annuler un paiement, ou y appliquer une clause.

  Regle : avant toute autre verification, chaque fonction exige que la piece
  soit dans le perimetre du compte (rattachement D-225 : facture ->
  reconciliation, avoir -> reconciliation de la facture d'origine,
  reconciliation -> site de depart ou d'arrivee, paiement sur bon -> depot
  du bon). Refus unique : 42501 « Piece hors de votre perimetre », pour une
  piece d'un autre site, sans rattachement ou inexistante : ni l'existence
  ni un montant, un numero ou un etat ne sont reveles. Un profil global
  (site_permis(NULL)) passe toujours : comportement et messages inchanges.

  Factures Neemba : les camions servent tous les sites (fait metier du
  proprietaire, PR #225) ; vehicles.site_id n'est pas un rattachement
  fiable. Saisie, controle, notification, regularisation et paiement d'une
  facture Neemba sont donc reserves aux profils globaux (comme leur lecture,
  D-225). Clause sans facture visee (application ou renonciation) : la
  piece n'a pas de site, profil global seulement.

  cloturer_rotations_facture : garde « facture du perimetre ou ayant un
  voyage du perimetre » (message unique pour un compte non global, plus de
  numero ni d'etat d'une facture d'un autre site) ; les voyages restent clos
  site par site (pgTAP 111).

  Fonctions gardees (corps repris de leur derniere definition, seule la
  garde D-226 ajoutee en tete du bloc) : avancer_facture (dont signature),
  creer_avoir, enregistrer_encaissement, relancer, generer_facture,
  actualiser_reconciliation, cloturer_reconciliation,
  decider_ligne_reconciliation, cloturer_rotations_facture,
  saisir_facture_fournisseur, controler_facture_fournisseur,
  notifier_ecart_fournisseur, enregistrer_regularisation, proposer_paiement,
  decider_paiement, controler_paiement, enregistrer_execution_paiement,
  annuler_paiement, decider_clause ; imputer_depense et enregistrer_cout
  quand la piece est une facture Neemba (facture_loueur), avant le controle
  d'existence (aucun oracle ; deuxieme contre-revue N3, N4).

  Les quatre fonctions d'aide de D-225 (20261225090000, PR #223) sont
  reprises strictement a l'identique pour que les deux lots se fusionnent
  dans n'importe quel ordre ; ajout de reconciliation_id_site_permise,
  paiement_id_site_permis et de la garde interne exiger_perimetre_piece.

  Additive (CREATE OR REPLACE), aucune table, aucune donnee. Retour
  arriere : reprendre les corps des migrations d'origine (sans la ligne
  PERFORM public.exiger_perimetre_piece) ; DROP FUNCTION des trois nouvelles
  fonctions.
*/

-- Fonctions d'aide de D-225, identiques a 20261225090000.
CREATE OR REPLACE FUNCTION public.reconciliation_site_permise(p_depart uuid, p_arrivee uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT public.site_permis(NULL)
      OR (p_depart IS NOT NULL AND public.site_permis(p_depart))
      OR (p_arrivee IS NOT NULL AND public.site_permis(p_arrivee));
$fn$;

CREATE OR REPLACE FUNCTION public.facture_site_permise(p_facture uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT public.site_permis(NULL) OR coalesce((
    SELECT public.reconciliation_site_permise(r.site_depart_id, r.site_arrivee_id)
      FROM public.factures f
      LEFT JOIN public.factures o ON o.id = f.facture_origine_id
      JOIN public.reconciliations r
        ON r.id = CASE WHEN f.type = 'avoir' THEN o.reconciliation_id ELSE f.reconciliation_id END
     WHERE f.id = p_facture), false);
$fn$;

CREATE OR REPLACE FUNCTION public.facture_fournisseur_site_permise(p_facture uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
  -- Aucun rattachement fiable a un site (camions communs a tous les sites) :
  -- profils globaux seulement. Parametre garde pour une regle future fondee
  -- sur une donnee saisie (site de la facture), sans changer les appelants.
  SELECT public.site_permis(NULL) AND p_facture IS NOT NULL;
$fn$;

CREATE OR REPLACE FUNCTION public.paiement_fournisseur_site_permis(p_facture_fournisseur uuid, p_bon uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT public.site_permis(NULL)
      OR (p_facture_fournisseur IS NOT NULL AND public.facture_fournisseur_site_permise(p_facture_fournisseur))
      OR (p_facture_fournisseur IS NULL AND p_bon IS NOT NULL AND coalesce((
            SELECT w.site_id IS NOT NULL AND public.site_permis(w.site_id)
              FROM public.purchase_orders po JOIN public.warehouses w ON w.id = po.warehouse_id
             WHERE po.id = p_bon), false));
$fn$;

DO $do$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'reconciliation_site_permise(uuid, uuid)', 'facture_site_permise(uuid)',
    'facture_fournisseur_site_permise(uuid)', 'paiement_fournisseur_site_permis(uuid, uuid)']
  LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO authenticated, service_role', f);
  END LOOP;
END
$do$;

-- Aides propres aux gardes (identifiant de la piece).
CREATE OR REPLACE FUNCTION public.reconciliation_id_site_permise(p_reconciliation uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT public.site_permis(NULL) OR coalesce((
    SELECT public.reconciliation_site_permise(r.site_depart_id, r.site_arrivee_id)
      FROM public.reconciliations r WHERE r.id = p_reconciliation), false);
$fn$;

CREATE OR REPLACE FUNCTION public.paiement_id_site_permis(p_paiement uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT public.site_permis(NULL) OR coalesce((
    SELECT public.paiement_fournisseur_site_permis(p.facture_fournisseur_id, p.purchase_order_id)
      FROM public.paiements_fournisseur p WHERE p.id = p_paiement), false);
$fn$;

REVOKE EXECUTE ON FUNCTION public.reconciliation_id_site_permise(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reconciliation_id_site_permise(uuid) TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.paiement_id_site_permis(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.paiement_id_site_permis(uuid) TO authenticated, service_role;

-- Garde interne : appelee par les fonctions d'ecriture (SECURITY DEFINER,
-- droits du proprietaire), jamais directement par un compte.
CREATE OR REPLACE FUNCTION public.exiger_perimetre_piece(p_permis boolean)
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $fn$
BEGIN
  IF NOT coalesce(p_permis, false) THEN
    RAISE EXCEPTION 'Piece hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
END;
$fn$;
REVOKE EXECUTE ON FUNCTION public.exiger_perimetre_piece(boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.exiger_perimetre_piece(boolean) TO service_role;

-- Fonctions d'ecriture gardees (droits d'execution inchanges : CREATE OR
-- REPLACE conserve les privileges).

CREATE OR REPLACE FUNCTION public.avancer_facture(p_id uuid, p_action text, p_motif text DEFAULT NULL::text, p_date date DEFAULT NULL::date)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  f public.factures;
  v_role text;
  v_prefixe text;
  v_suite integer;
  v_date date := coalesce(p_date, current_date);
BEGIN
  -- D-226 : garde de site (facture CBG ou avoir (preparation, soumission, signature, renvoi, emission, annulation)) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.facture_site_permise(p_id));
  SELECT * INTO f FROM public.factures WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Facture introuvable' USING ERRCODE = 'P0002';
  END IF;
  SELECT pr.role::text INTO v_role FROM public.profiles pr WHERE pr.id = auth.uid() AND pr.status = 'active';

  IF p_action = 'signer' THEN
    IF v_role IS DISTINCT FROM 'director' THEN
      RAISE EXCEPTION 'Seul le Directeur General signe les factures' USING ERRCODE = '42501';
    END IF;
    IF public.separation_violee(f.prepare_par, 'invoices', 'invoices', f.prepare_le) THEN
      RAISE EXCEPTION 'Le signataire ne peut pas etre le preparateur de la facture' USING ERRCODE = '42501';
    END IF;
    IF f.statut <> 'a_signer' THEN
      RAISE EXCEPTION 'Facture non soumise a signature (%)', f.statut USING ERRCODE = '22023';
    END IF;
    UPDATE public.factures SET statut = 'signee', signee_par = auth.uid(), signee_le = now() WHERE id = p_id;
  ELSIF p_action = 'renvoyer' THEN
    IF v_role IS DISTINCT FROM 'director' THEN
      RAISE EXCEPTION 'Seul le Directeur General renvoie une facture' USING ERRCODE = '42501';
    END IF;
    IF f.statut <> 'a_signer' OR nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN
      RAISE EXCEPTION 'Renvoi d''une facture a signer, motif obligatoire' USING ERRCODE = '22023';
    END IF;
    UPDATE public.factures SET statut = 'brouillon', soumise_le = NULL WHERE id = p_id;
  ELSE
    IF NOT public.has_module_write('invoices') THEN
      RAISE EXCEPTION 'Droit d''ecriture sur la facturation requis' USING ERRCODE = '42501';
    END IF;
    IF p_action = 'soumettre' AND f.statut = 'brouillon' THEN
      IF NOT EXISTS (SELECT 1 FROM public.facture_lignes WHERE facture_id = p_id) THEN
        RAISE EXCEPTION 'Facture sans ligne' USING ERRCODE = '22023';
      END IF;
      UPDATE public.factures SET statut = 'a_signer', soumise_le = now() WHERE id = p_id;
    ELSIF p_action = 'emettre' AND f.statut = 'signee' THEN
      IF v_date > current_date THEN
        RAISE EXCEPTION 'Date d''emission dans le futur' USING ERRCODE = '22023';
      END IF;
      v_prefixe := CASE f.type WHEN 'avoir' THEN 'AV-' ELSE 'FAC-' END || to_char(v_date, 'YYYY') || '-';
      PERFORM pg_advisory_xact_lock(hashtext('sigtb.facture.' || v_prefixe));
      SELECT coalesce(max(substring(numero FROM '-(\d+)$')::int), 0) + 1 INTO v_suite
        FROM public.factures WHERE numero LIKE v_prefixe || '%';
      UPDATE public.factures SET statut = 'emise', emise_par = auth.uid(), emise_le = now(),
        numero = v_prefixe || lpad(v_suite::text, 4, '0'), date_emission = v_date,
        date_echeance = CASE WHEN delai_paiement_jours IS NOT NULL THEN v_date + delai_paiement_jours END
      WHERE id = p_id;
    ELSIF p_action = 'annuler' AND f.statut IN ('brouillon', 'a_signer') THEN
      IF nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN
        RAISE EXCEPTION 'Motif obligatoire pour annuler' USING ERRCODE = '22023';
      END IF;
      UPDATE public.factures SET statut = 'annulee', motif = btrim(p_motif) WHERE id = p_id;
    ELSE
      RAISE EXCEPTION 'Action % impossible sur une facture %', p_action, f.statut USING ERRCODE = '22023';
    END IF;
  END IF;
  PERFORM public.journaliser_facture(p_id, p_action, nullif(btrim(coalesce(p_motif, '')), ''));
  RETURN (SELECT statut FROM public.factures WHERE id = p_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.creer_avoir(p_facture_id uuid, p_montant_ht numeric, p_motif text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  f public.factures;
  v_id uuid;
  v_reste numeric;
BEGIN
  -- D-226 : garde de site (facture corrigee par l'avoir) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.facture_site_permise(p_facture_id));
  IF NOT public.has_module_write('invoices') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la facturation requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO f FROM public.factures WHERE id = p_facture_id FOR UPDATE;
  IF NOT FOUND OR f.type <> 'facture' OR f.statut <> 'emise' THEN
    RAISE EXCEPTION 'Un avoir corrige une facture emise' USING ERRCODE = '22023';
  END IF;
  IF nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Motif obligatoire pour un avoir' USING ERRCODE = '22023';
  END IF;
  v_reste := f.montant_ht + coalesce((SELECT sum(a.montant_ht) FROM public.factures a
                                       WHERE a.facture_origine_id = f.id AND a.type = 'avoir' AND a.statut <> 'annulee'), 0);
  IF p_montant_ht IS NULL OR p_montant_ht <= 0 OR p_montant_ht > v_reste THEN
    RAISE EXCEPTION 'Montant de l''avoir positif et au plus egal au reste HT de la facture apres avoirs (% %)', v_reste, f.devise
      USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.factures (type, contrat_id, facture_origine_id, objet, periode_debut, periode_fin, devise,
    taux_taxe_pct, delai_paiement_jours, prepare_par, motif)
  VALUES ('avoir', f.contrat_id, f.id, 'Avoir sur la facture ' || f.numero, f.periode_debut, f.periode_fin, f.devise,
    f.taux_taxe_pct, f.delai_paiement_jours, auth.uid(), btrim(p_motif))
  RETURNING id INTO v_id;
  INSERT INTO public.facture_lignes (facture_id, libelle, quantite, unite, prix_unitaire, montant)
  VALUES (v_id, btrim(p_motif), 1, 'forfait', -p_montant_ht, -p_montant_ht);
  PERFORM public.recalculer_facture(v_id);
  PERFORM public.journaliser_facture(v_id, 'generation', btrim(p_motif));
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.enregistrer_encaissement(p_facture_id uuid, p_date date, p_montant numeric, p_mode text, p_reference text DEFAULT NULL::text, p_note text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  c public.v_creances;
  v_id uuid;
BEGIN
  -- D-226 : garde de site (facture encaissee) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.facture_site_permise(p_facture_id));
  IF NOT public.has_module_write('invoices') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la facturation requis' USING ERRCODE = '42501';
  END IF;
  PERFORM 1 FROM public.factures WHERE id = p_facture_id FOR UPDATE;
  SELECT * INTO c FROM public.v_creances WHERE id = p_facture_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Facture emise introuvable' USING ERRCODE = '22023';
  END IF;
  IF p_date IS NULL OR p_date > current_date OR p_date < c.date_emission THEN
    RAISE EXCEPTION 'Date d''encaissement entre l''emission et aujourd''hui' USING ERRCODE = '22023';
  END IF;
  IF p_montant IS NULL OR p_montant <= 0 OR p_montant > c.reste THEN
    RAISE EXCEPTION 'Montant positif et au plus egal au reste du (%)', c.reste USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.encaissements (facture_id, date_encaissement, montant, mode, reference, note, saisi_par)
  VALUES (p_facture_id, p_date, p_montant, p_mode, nullif(btrim(coalesce(p_reference, '')), ''),
    nullif(btrim(coalesce(p_note, '')), ''), auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.relancer(p_facture_id uuid, p_canal text, p_note text DEFAULT NULL::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  c public.v_creances;
  v_niveau integer;
BEGIN
  -- D-226 : garde de site (facture relancee) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.facture_site_permise(p_facture_id));
  IF NOT public.has_module_write('invoices') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la facturation requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO c FROM public.v_creances WHERE id = p_facture_id;
  IF NOT FOUND OR c.reste <= 0 THEN
    RAISE EXCEPTION 'Aucun reste du sur cette facture' USING ERRCODE = '22023';
  END IF;
  IF c.date_echeance IS NULL OR c.date_echeance >= current_date THEN
    RAISE EXCEPTION 'Facture non echue : relance possible apres le %', c.date_echeance USING ERRCODE = '22023';
  END IF;
  v_niveau := coalesce(c.derniere_relance_niveau, 0) + 1;
  IF v_niveau > 3 THEN
    RAISE EXCEPTION 'Mise en demeure deja envoyee : suite contentieuse hors application' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.relances (facture_id, niveau, canal, note, auteur)
  VALUES (p_facture_id, v_niveau, p_canal, nullif(btrim(coalesce(p_note, '')), ''), auth.uid());
  RETURN v_niveau;
END;
$function$;

CREATE OR REPLACE FUNCTION public.generer_facture(p_reconciliation_id uuid, p_taux_taxe numeric, p_objet text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  r public.reconciliations;
  c public.contrats;
  v_id uuid;
  v_sans_version integer;
  v_multi text;
  v_sans_tarif integer;
  v_nb_groupes integer;
  v_nb_versions integer;
BEGIN
  -- D-226 : garde de site (reconciliation facturee) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.reconciliation_id_site_permise(p_reconciliation_id));
  IF NOT public.has_module_write('invoices') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la facturation requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO r FROM public.reconciliations WHERE id = p_reconciliation_id;
  IF NOT FOUND OR r.statut <> 'cloturee' THEN
    RAISE EXCEPTION 'La reconciliation doit etre cloturee avant la facturation' USING ERRCODE = '22023';
  END IF;
  IF p_taux_taxe IS NULL OR p_taux_taxe < 0 THEN
    RAISE EXCEPTION 'Taux de taxe requis (0 si exonere)' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO c FROM public.contrats WHERE id = r.contrat_id;

  -- Voyages facturables, version en vigueur a leur date.
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.facture_voyages (
    version_id uuid, vehicle_id uuid, tonnage numeric, tarif_id uuid, reel boolean NOT NULL DEFAULT true) ON COMMIT DROP;
  DELETE FROM pg_temp.facture_voyages;
  INSERT INTO pg_temp.facture_voyages (version_id, vehicle_id, tonnage)
  SELECT public.version_contrat_applicable(c.id, l.date_voyage), l.vehicle_id, l.tonnage_base
    FROM public.reconciliation_lignes l
   WHERE l.reconciliation_id = r.id AND public.statut_ligne(l.decision, l.anomalies) = 'facturable';

  SELECT count(*) INTO v_sans_version FROM pg_temp.facture_voyages WHERE version_id IS NULL;
  IF v_sans_version > 0 THEN
    RAISE EXCEPTION '% voyage(s) facturable(s) sans version du contrat en vigueur a leur date', v_sans_version
      USING ERRCODE = '22023';
  END IF;

  -- Plusieurs tarifs generaux a la tonne dans une version utilisee : ambigu.
  SELECT string_agg(DISTINCT cv.numero::text, ', ') INTO v_multi
    FROM (SELECT DISTINCT version_id FROM pg_temp.facture_voyages) u
    JOIN public.contrat_versions cv ON cv.id = u.version_id
   WHERE (SELECT count(*) FROM public.contrat_tarifs t
           WHERE t.version_id = u.version_id AND t.unite = 'tonne' AND t.engin IS NULL AND t.categorie_materiel IS NULL) > 1;
  IF v_multi IS NOT NULL THEN
    RAISE EXCEPTION 'Version % du contrat : plusieurs tarifs generaux a la tonne, choix impossible sans regle', v_multi
      USING ERRCODE = '22023';
  END IF;

  -- Plusieurs tarifs a la tonne pour un meme engin dans une version : ambigu.
  SELECT string_agg(DISTINCT cv.numero::text || ' (' || coalesce(ve.registration, '?') || ')', ', ') INTO v_multi
    FROM (SELECT DISTINCT version_id, vehicle_id FROM pg_temp.facture_voyages WHERE vehicle_id IS NOT NULL) u
    JOIN public.contrat_versions cv ON cv.id = u.version_id
    LEFT JOIN public.vehicles ve ON ve.id = u.vehicle_id
   WHERE (SELECT count(*) FROM public.contrat_tarifs t
           WHERE t.version_id = u.version_id AND t.unite = 'tonne' AND t.engin = u.vehicle_id) > 1;
  IF v_multi IS NOT NULL THEN
    RAISE EXCEPTION 'Version % du contrat : plusieurs tarifs a la tonne pour le meme engin, choix impossible sans regle', v_multi
      USING ERRCODE = '22023';
  END IF;

  -- Tarif de chaque voyage : engin d'abord, puis tarif general unique.
  UPDATE pg_temp.facture_voyages fv SET tarif_id = coalesce(
    (SELECT t.id FROM public.contrat_tarifs t
      WHERE t.version_id = fv.version_id AND t.unite = 'tonne' AND t.engin IS NOT NULL AND t.engin = fv.vehicle_id),
    (SELECT t.id FROM public.contrat_tarifs t
      WHERE t.version_id = fv.version_id AND t.unite = 'tonne' AND t.engin IS NULL AND t.categorie_materiel IS NULL));
  SELECT count(*) INTO v_sans_tarif FROM pg_temp.facture_voyages WHERE tarif_id IS NULL;
  IF v_sans_tarif > 0 THEN
    RAISE EXCEPTION '% voyage(s) sans tarif a la tonne applicable (ni tarif de l''engin, ni tarif general de la version)', v_sans_tarif
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_temp.facture_voyages) THEN
    -- Aucune ligne facturable : regle precedente, tarif general de la version de fin de periode.
    INSERT INTO pg_temp.facture_voyages (version_id, vehicle_id, tonnage, tarif_id, reel)
    SELECT v.version_id, NULL, 0,
           (SELECT t.id FROM public.contrat_tarifs t
             WHERE t.version_id = v.version_id AND t.unite = 'tonne' AND t.engin IS NULL AND t.categorie_materiel IS NULL
             ORDER BY t.ordre LIMIT 1), false
      FROM (SELECT public.version_contrat_applicable(c.id, r.periode_fin) AS version_id) v;
    IF (SELECT version_id FROM pg_temp.facture_voyages LIMIT 1) IS NULL THEN
      RAISE EXCEPTION 'Aucune version du contrat en vigueur sur la periode' USING ERRCODE = '22023';
    END IF;
    IF (SELECT tarif_id FROM pg_temp.facture_voyages LIMIT 1) IS NULL THEN
      RAISE EXCEPTION 'Aucun tarif a la tonne dans la version en vigueur du contrat' USING ERRCODE = '22023';
    END IF;
    IF (SELECT count(*) FROM public.contrat_tarifs t, pg_temp.facture_voyages fv
         WHERE t.version_id = fv.version_id AND t.unite = 'tonne' AND t.engin IS NULL AND t.categorie_materiel IS NULL) > 1 THEN
      RAISE EXCEPTION 'Plusieurs tarifs generaux a la tonne dans la version en vigueur, choix impossible sans regle' USING ERRCODE = '22023';
    END IF;
  END IF;

  SELECT count(DISTINCT version_id), count(DISTINCT (version_id, tarif_id)) INTO v_nb_versions, v_nb_groupes
    FROM pg_temp.facture_voyages;

  INSERT INTO public.factures (type, contrat_id, reconciliation_id, objet, periode_debut, periode_fin, devise,
    taux_taxe_pct, delai_paiement_jours, prepare_par)
  VALUES ('facture', c.id, r.id,
    coalesce(nullif(btrim(coalesce(p_objet, '')), ''), c.intitule || ' du ' || to_char(r.periode_debut, 'DD/MM/YYYY')
      || ' au ' || to_char(r.periode_fin, 'DD/MM/YYYY')),
    r.periode_debut, r.periode_fin, c.devise, p_taux_taxe, c.delai_paiement_jours, auth.uid())
  RETURNING id INTO v_id;

  INSERT INTO public.facture_lignes (facture_id, ordre, libelle, quantite, unite, prix_unitaire, montant, contrat_version_id)
  SELECT v_id,
         CASE WHEN v_nb_groupes = 1 THEN g.ordre
              ELSE (row_number() OVER (ORDER BY g.date_effet, g.numero, g.ordre, g.libelle, g.immatriculation))::integer END,
         g.libelle || coalesce(' - ' || g.immatriculation, '') || ' (' || g.voyages || ' voyages'
           || CASE WHEN v_nb_versions > 1 THEN ', version ' || g.numero || ' du ' || to_char(g.date_effet, 'DD/MM/YYYY') ELSE '' END
           || ')',
         g.tonnage, 'tonne', g.prix, round(g.tonnage * g.prix, 2), g.version_id
    FROM (
      SELECT fv.version_id, cv.numero, cv.date_effet, t.ordre, t.libelle, t.prix, ve.registration AS immatriculation,
             sum(fv.tonnage) AS tonnage,
             count(*) FILTER (WHERE fv.reel) AS voyages
        FROM pg_temp.facture_voyages fv
        JOIN public.contrat_versions cv ON cv.id = fv.version_id
        JOIN public.contrat_tarifs t ON t.id = fv.tarif_id
        LEFT JOIN public.vehicles ve ON ve.id = t.engin
       GROUP BY fv.version_id, cv.numero, cv.date_effet, t.id, t.ordre, t.libelle, t.prix, ve.registration
    ) g;
  PERFORM public.recalculer_facture(v_id);
  PERFORM public.journaliser_facture(v_id, 'generation');
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.controler_facture_fournisseur(p_id uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  f public.factures_fournisseur;
  v_version uuid;
  l public.factures_fournisseur_lignes;
  v_quantite numeric;
  v_unite text;
  v_taux numeric;
  v_arret numeric;
  v_constat text;
  v_unite_facturee text;
  v_retour boolean;
  v_livres integer;
  v_valides integer;
  v_charge numeric;
  v_retour_km numeric;
  v_sans_retour integer;
  v_hors numeric;
  -- T1-09, T1-11 (D-192) : ventilation par version du contrat en vigueur.
  s record;
  v_q_seg numeric;
  v_montant numeric;
  v_taux_ref numeric;
  v_taux_varie boolean;
  v_unite_ref text;
  v_unite_varie boolean;
  v_seg integer;
  v_sans_hp integer;
  v_tol numeric;
  v_pointe boolean;
  v_livres_total integer;
BEGIN
  -- D-226 : garde de site (facture Neemba controlee) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.facture_fournisseur_site_permise(p_id));
  IF NOT public.has_module_write('contracts') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les contrats requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO f FROM public.factures_fournisseur WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR f.statut NOT IN ('saisie', 'controlee') THEN
    RAISE EXCEPTION 'Facture introuvable ou deja notifiee' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.factures_fournisseur_lignes WHERE facture_id = p_id) THEN
    RAISE EXCEPTION 'Saisir les lignes de la facture avant le controle' USING ERRCODE = '22023';
  END IF;
  -- Tolerance d'ecart (pourcentage du montant attendu) : sans valeur valide,
  -- tout ecart non nul reste reclame (aucune valeur supposee).
  SELECT CASE WHEN (s2.value ->> 'value') ~ '^\d+(\.\d+)?$' THEN (s2.value ->> 'value')::numeric END
    INTO v_tol FROM public.settings s2 WHERE s2.key = 'tolerance_controle_loueur_pct';

  FOR l IN SELECT * FROM public.factures_fournisseur_lignes WHERE facture_id = p_id LOOP
    v_constat := NULL;
    v_quantite := NULL;
    v_unite := NULL;
    v_taux := NULL;
    v_arret := NULL;
    v_retour := NULL;
    -- Lignes v1 : quantite non renseignee mais heures presentes = heures.
    v_unite_facturee := coalesce(l.unite_facturee,
                                 CASE WHEN l.quantite_facturee IS NOT NULL THEN NULL ELSE 'heure' END);
    IF l.vehicle_id IS NULL THEN
      v_constat := 'Ligne sans engin : non controlee';
    ELSE
      -- Segments de la periode par version du contrat en vigueur (T1-09) :
      -- chaque jour suit la version dont la date d'effet est la plus recente.
      v_quantite := NULL; v_montant := NULL; v_taux_ref := NULL; v_taux_varie := false;
      v_unite_ref := NULL; v_unite_varie := false; v_seg := 0; v_hors := NULL; v_arret := NULL; v_pointe := false; v_livres_total := 0;
      FOR s IN
        WITH jours AS (
          SELECT d::date AS jour, public.version_contrat_applicable(f.contrat_id, d::date) AS version_id
            FROM generate_series(f.periode_debut::timestamp, f.periode_fin::timestamp, interval '1 day') d
        )
        SELECT version_id, min(jour) AS debut, max(jour) AS fin FROM jours GROUP BY version_id ORDER BY min(jour)
      LOOP
        v_seg := v_seg + 1;
        v_taux := NULL; v_unite := NULL; v_retour := NULL; v_q_seg := NULL;
        IF s.version_id IS NULL THEN
          -- Revue : un segment sans version ne bloque la ligne que s'il porte
          -- une activite de l'engin (pointage ou voyage livre) ; sinon il
          -- compte pour 0 et reste signale.
          IF EXISTS (SELECT 1 FROM public.pointages_engins p JOIN public.fiches_terrain fi ON fi.id = p.fiche_id
                      WHERE p.vehicle_id = l.vehicle_id AND fi.date_fiche BETWEEN s.debut AND s.fin)
             OR EXISTS (SELECT 1 FROM public.trips t WHERE t.vehicle_id = l.vehicle_id
                         AND t.planned_date BETWEEN s.debut AND s.fin
                         AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')) THEN
            v_constat := concat_ws(' ; ', v_constat,
              format('Activite sans version du contrat en vigueur du %s au %s : non verifiable', to_char(s.debut, 'DD/MM/YYYY'), to_char(s.fin, 'DD/MM/YYYY')));
            v_montant := NULL; v_quantite := NULL; v_taux_ref := NULL;
            EXIT;
          END IF;
          v_constat := concat_ws(' ; ', v_constat,
            format('Aucune version du contrat du %s au %s (aucune activite de l''engin)', to_char(s.debut, 'DD/MM/YYYY'), to_char(s.fin, 'DD/MM/YYYY')));
          CONTINUE;
        END IF;
        -- Tarif de l'engin : par engin d'abord, puis categorie (D-033).
        SELECT t.prix, t.unite, t.km_retour_vide_facturable INTO v_taux, v_unite, v_retour
          FROM public.contrat_tarifs t
         WHERE t.version_id = s.version_id
           AND (t.engin = l.vehicle_id
                OR (t.engin IS NULL AND t.categorie_materiel IS NOT NULL
                    AND l.categorie_materiel IS NOT NULL
                    AND lower(t.categorie_materiel) = lower(l.categorie_materiel)))
         ORDER BY (t.engin IS NOT DISTINCT FROM l.vehicle_id) DESC, t.ordre
         LIMIT 1;
        IF v_taux IS NULL THEN
          -- Tarif unique de la version (sans engin ni categorie) : retenu
          -- seulement s'il est seul, pour ne pas choisir arbitrairement.
          SELECT CASE WHEN count(*) = 1 THEN max(prix) END,
                 CASE WHEN count(*) = 1 THEN max(unite) END,
                 CASE WHEN count(*) = 1 THEN bool_and(km_retour_vide_facturable) END
            INTO v_taux, v_unite, v_retour
            FROM public.contrat_tarifs
           WHERE version_id = s.version_id AND engin IS NULL AND categorie_materiel IS NULL;
        END IF;
        IF v_taux IS NULL THEN
          v_constat := concat_ws(' ; ', v_constat, 'Tarif du contrat introuvable pour cet engin');
          v_montant := NULL; v_quantite := NULL; v_taux_ref := NULL;
          EXIT;
        END IF;
        IF v_unite_ref IS NULL THEN v_unite_ref := v_unite; ELSIF v_unite_ref <> v_unite THEN v_unite_varie := true; END IF;
        IF v_taux_ref IS NULL THEN v_taux_ref := v_taux; ELSIF v_taux_ref <> v_taux THEN v_taux_varie := true; END IF;

        IF v_unite = 'heure' THEN
          -- T1-11 : heures productives des fiches validees (D-033 : heure
          -- productive eligible), plus les heures de marche. Un pointage
          -- valide sans heures productives rend la quantite non verifiable.
          SELECT sum(p.heures_productives) FILTER (WHERE fi.etat IN ('validee', 'archivee')),
                 (count(*) FILTER (WHERE fi.etat IN ('validee', 'archivee') AND p.heures_productives IS NULL))::integer,
                 sum(p.heures_marche) FILTER (WHERE fi.etat NOT IN ('validee', 'archivee'))
            INTO v_q_seg, v_sans_hp, v_hors
            FROM public.pointages_engins p
            JOIN public.fiches_terrain fi ON fi.id = p.fiche_id
           WHERE p.vehicle_id = l.vehicle_id AND fi.date_fiche BETWEEN s.debut AND s.fin;
          v_arret := coalesce(v_arret, 0) + coalesce((SELECT sum(heures) FROM public.heures_immobilisation(s.debut::timestamptz, (s.fin + 1)::timestamptz) h
            WHERE h.vehicle_id = l.vehicle_id AND h.imputation = 'loueur'), 0);
          IF v_sans_hp > 0 THEN
            v_constat := concat_ws(' ; ', v_constat,
              format('%s pointage(s) valide(s) sans heures productives : a completer, heures non verifiables', v_sans_hp));
            v_q_seg := NULL;
          ELSIF v_q_seg IS NULL THEN
            v_q_seg := 0;  -- segment sans pointage valide ; constat global apres la boucle
          ELSE
            v_pointe := true;
          END IF;
          IF v_hors IS NOT NULL THEN
            v_constat := concat_ws(' ; ', v_constat,
              format('%s h pointees sur des fiches non validees ou annulees : non comptees', round(v_hors, 2)));
          END IF;
        ELSIF v_unite = 'km' THEN
          -- Distances facturables des voyages livres (D-043) : rien n'est
          -- estime si une distance validee ou la regle du retour manque.
          SELECT count(*)::integer, count(d.trip_id)::integer, sum(d.validee_charge_km), sum(d.validee_retour_km),
                 (count(*) FILTER (WHERE d.trip_id IS NOT NULL AND d.validee_retour_km IS NULL))::integer
            INTO v_livres, v_valides, v_charge, v_retour_km, v_sans_retour
            FROM public.trips t LEFT JOIN public.v_distances_voyage d ON d.trip_id = t.id
           WHERE t.vehicle_id = l.vehicle_id AND t.planned_date BETWEEN s.debut AND s.fin
             AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED');
          v_livres_total := v_livres_total + v_livres;
          IF v_livres = 0 THEN
            v_q_seg := 0;
          ELSIF v_valides < v_livres THEN
            v_constat := concat_ws(' ; ', v_constat,
              format('%s voyage(s) livre(s) sans distance validee : kilometres non verifiables', v_livres - v_valides));
          ELSIF v_retour IS NULL THEN
            v_constat := concat_ws(' ; ', v_constat, 'Regle du retour a vide non renseignee au tarif : kilometres non verifiables');
          ELSIF v_retour AND v_sans_retour > 0 THEN
            v_constat := concat_ws(' ; ', v_constat,
              format('%s voyage(s) sans distance de retour validee : kilometres non verifiables', v_sans_retour));
          ELSE
            v_q_seg := v_charge + CASE WHEN v_retour THEN coalesce(v_retour_km, 0) ELSE 0 END;
          END IF;
        ELSE
          v_constat := concat_ws(' ; ', v_constat,
            format('Unite %s du tarif : controle automatique non prevu', v_unite));
        END IF;

        IF v_q_seg IS NULL THEN
          v_quantite := NULL; v_montant := NULL;
          EXIT;
        END IF;
        v_quantite := coalesce(v_quantite, 0) + v_q_seg;
        v_montant := coalesce(v_montant, 0) + v_q_seg * v_taux;
      END LOOP;

      IF v_unite_varie THEN
        v_constat := concat_ws(' ; ', v_constat, 'Unite du tarif differente selon la version : quantites non additionnables');
        v_quantite := NULL; v_montant := NULL;
      END IF;
      IF v_unite_ref = 'heure' AND v_quantite IS NOT NULL AND NOT v_pointe THEN
        v_constat := concat_ws(' ; ', v_constat, 'Aucun pointage valide sur la periode : heures non verifiables');
        v_quantite := NULL; v_montant := NULL;
      END IF;
      IF v_unite_ref = 'km' AND v_livres_total = 0 AND v_quantite IS NOT NULL THEN
        v_constat := concat_ws(' ; ', v_constat, 'Aucun voyage livre sur la periode : kilometres non verifiables');
        v_quantite := NULL; v_montant := NULL;
      END IF;
      v_unite := v_unite_ref;
      v_taux := CASE WHEN v_taux_varie THEN NULL ELSE v_taux_ref END;
      IF v_taux_varie AND v_montant IS NOT NULL THEN
        v_constat := concat_ws(' ; ', v_constat,
          format('Tarif ventile sur %s versions du contrat : montant attendu par periode de version', v_seg));
      END IF;

      IF v_unite_facturee IS NOT NULL AND v_unite IS NOT NULL AND v_unite_facturee <> v_unite THEN
        v_constat := concat_ws(' ; ', v_constat,
          format('Facturee en %s, contrat en %s : quantites non comparables', v_unite_facturee, v_unite));
      END IF;
    END IF;

    UPDATE public.factures_fournisseur_lignes SET
      quantite_attendue = round(v_quantite, 2),
      unite_attendue = v_unite,
      heures_attendues = CASE WHEN v_unite = 'heure' THEN round(v_quantite, 2) END,
      taux_attendu = v_taux, heures_arret_loueur = round(v_arret, 2),
      montant_attendu = round(v_montant, 2),
      ecart = CASE WHEN v_montant IS NOT NULL THEN round(l.montant_facture - v_montant, 2) END,
      constat = v_constat
    WHERE id = l.id;
  END LOOP;

  UPDATE public.factures_fournisseur SET
    statut = 'controlee', controle_le = now(), controle_par = auth.uid(),
    montant_attendu = (SELECT sum(montant_attendu) FROM public.factures_fournisseur_lignes WHERE facture_id = p_id),
    ecart_total = (SELECT sum(ecart) FROM public.factures_fournisseur_lignes WHERE facture_id = p_id),
    -- Ecart dans la tolerance parametree : signale, non reclame (T1-11).
    montant_reclame = (SELECT coalesce(sum(ecart) FILTER (WHERE ecart > 0
                         AND (v_tol IS NULL OR ecart > v_tol / 100 * montant_attendu)), 0)
                         FROM public.factures_fournisseur_lignes WHERE facture_id = p_id)
  WHERE id = p_id;
  RETURN (SELECT montant_reclame FROM public.factures_fournisseur WHERE id = p_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.notifier_ecart_fournisseur(p_id uuid, p_date date, p_reference text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  f public.factures_fournisseur;
BEGIN
  -- D-226 : garde de site (facture Neemba notifiee) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.facture_fournisseur_site_permise(p_id));
  IF NOT public.has_module_write('contracts') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les contrats requis' USING ERRCODE = '42501';
  END IF;
  IF p_date IS NULL OR p_date > current_date THEN
    RAISE EXCEPTION 'Date de notification requise et non future' USING ERRCODE = '22023';
  END IF;
  -- Controle relance juste avant : la notification porte sur les lignes
  -- telles qu'elles sont a cet instant.
  PERFORM public.controler_facture_fournisseur(p_id);
  SELECT * INTO f FROM public.factures_fournisseur WHERE id = p_id FOR UPDATE;
  IF p_date IS NULL THEN
    RAISE EXCEPTION 'Date de notification requise et non future' USING ERRCODE = '22023';
  END IF;
  IF coalesce(f.montant_reclame, 0) <= 0 THEN
    UPDATE public.factures_fournisseur SET statut = 'conforme' WHERE id = p_id;
    RETURN 'conforme';
  END IF;
  UPDATE public.factures_fournisseur SET statut = 'notifiee', notifiee_le = p_date,
    reference_notification = nullif(btrim(coalesce(p_reference, '')), '') WHERE id = p_id;
  RETURN 'notifiee';
END;
$function$;

CREATE OR REPLACE FUNCTION public.enregistrer_regularisation(p_id uuid, p_date date, p_montant numeric, p_mode text, p_reference text DEFAULT NULL::text, p_note text DEFAULT NULL::text)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  f public.factures_fournisseur;
  v_recouvre numeric;
BEGIN
  -- D-226 : garde de site (facture Neemba regularisee) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.facture_fournisseur_site_permise(p_id));
  IF NOT public.has_module_write('contracts') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les contrats requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO f FROM public.factures_fournisseur WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR f.statut <> 'notifiee' THEN
    RAISE EXCEPTION 'Regularisation sur un ecart notifie seulement' USING ERRCODE = '22023';
  END IF;
  SELECT coalesce(sum(montant), 0) INTO v_recouvre FROM public.regularisations_fournisseur WHERE facture_id = p_id;
  IF p_montant IS NULL OR p_montant <= 0 OR p_montant > f.montant_reclame - v_recouvre THEN
    RAISE EXCEPTION 'Montant positif et au plus egal au reste reclame (%)', f.montant_reclame - v_recouvre USING ERRCODE = '22023';
  END IF;
  IF p_date IS NULL OR p_date > current_date OR p_date < f.notifiee_le THEN
    RAISE EXCEPTION 'Date entre la notification et aujourd''hui' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.regularisations_fournisseur (facture_id, date_regularisation, montant, mode, reference, note, saisi_par)
  VALUES (p_id, p_date, p_montant, p_mode, nullif(btrim(coalesce(p_reference, '')), ''), nullif(btrim(coalesce(p_note, '')), ''), auth.uid());
  v_recouvre := v_recouvre + p_montant;
  IF v_recouvre >= f.montant_reclame THEN
    UPDATE public.factures_fournisseur SET statut = 'regularisee' WHERE id = p_id;
  END IF;
  RETURN f.montant_reclame - v_recouvre;
END;
$function$;

CREATE OR REPLACE FUNCTION public.proposer_paiement(p_montant numeric, p_objet text, p_facture uuid DEFAULT NULL::uuid, p_bon uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE r record; v_id uuid;
BEGIN
  -- D-226 : garde de site (piece payee (facture Neemba ou bon de commande)) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.paiement_fournisseur_site_permis(p_facture, p_bon));
  IF NOT (public.has_module_write('invoices') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les factures requis' USING ERRCODE = '42501';
  END IF;
  IF (p_facture IS NULL) = (p_bon IS NULL) THEN
    RAISE EXCEPTION 'Une piece : facture du loueur ou bon de commande' USING ERRCODE = '22023';
  END IF;
  IF nullif(btrim(coalesce(p_objet, '')), '') IS NULL THEN RAISE EXCEPTION 'Objet du paiement requis' USING ERRCODE = '22023'; END IF;
  IF p_montant IS NULL OR p_montant <= 0 THEN RAISE EXCEPTION 'Montant positif requis' USING ERRCODE = '22023'; END IF;
  -- Verrou de la piece : deux propositions simultanees ne depassent pas le reste.
  IF p_facture IS NOT NULL THEN PERFORM 1 FROM public.factures_fournisseur WHERE id = p_facture FOR UPDATE;
  ELSE PERFORM 1 FROM public.purchase_orders WHERE id = p_bon FOR UPDATE; END IF;
  SELECT * INTO r FROM public.reste_a_payer_interne(p_facture, p_bon);
  IF r.base IS NULL THEN RAISE EXCEPTION 'Piece introuvable' USING ERRCODE = '22023'; END IF;
  IF NOT r.payable THEN RAISE EXCEPTION '%', r.raison USING ERRCODE = '22023'; END IF;
  IF p_montant > r.reste THEN
    RAISE EXCEPTION 'Montant superieur au reste a payer (% %)', r.reste, r.devise USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.paiements_fournisseur (numero, facture_fournisseur_id, purchase_order_id, beneficiaire, devise, objet, montant_propose, propose_par)
  VALUES ('PAY-' || to_char(now(), 'YYYY') || '-' || lpad(nextval('public.paiements_fournisseur_numero_seq')::text, 5, '0'),
          p_facture, p_bon, coalesce(r.beneficiaire, 'Non renseigne'), r.devise, btrim(p_objet), p_montant, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.decider_paiement(p_id uuid, p_approuver boolean, p_motif text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE p public.paiements_fournisseur; v_separee boolean;
BEGIN
  -- D-226 : garde de site (bon a payer) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.paiement_id_site_permis(p_id));
  IF NOT (public.has_module_approve('invoices') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''approbation des factures requis' USING ERRCODE = '42501';
  END IF;
  p := public.paiement_verrouille(p_id);
  IF p.statut <> 'propose' THEN RAISE EXCEPTION 'Seul un paiement propose se decide' USING ERRCODE = '22023'; END IF;
  IF p_approuver IS NULL THEN RAISE EXCEPTION 'Decision requise' USING ERRCODE = '22023'; END IF;
  SELECT coalesce((SELECT (s.value ->> 'value') <> 'false' FROM public.settings s WHERE s.key = 'paiements_validation_separee'), true) INTO v_separee;
  IF v_separee AND public.separation_violee(p.propose_par, 'invoices', 'invoices', p.propose_le) THEN
    RAISE EXCEPTION 'L''approbation revient a une autre personne que le proposant' USING ERRCODE = '42501';
  END IF;
  IF NOT p_approuver AND nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Motif du rejet requis' USING ERRCODE = '22023';
  END IF;
  IF p_approuver THEN
    PERFORM public.verifier_piece_payable(p);
  END IF;
  UPDATE public.paiements_fournisseur SET statut = CASE WHEN p_approuver THEN 'approuve' ELSE 'rejete' END,
    decide_par = auth.uid(), decide_le = now(), motif_decision = nullif(btrim(coalesce(p_motif, '')), '')
   WHERE id = p_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.controler_paiement(p_id uuid, p_conforme boolean, p_motif text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE p public.paiements_fournisseur;
BEGIN
  -- D-226 : garde de site (bon a payer) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.paiement_id_site_permis(p_id));
  IF NOT (public.has_module_approve('invoices') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''approbation des factures requis pour le controle' USING ERRCODE = '42501';
  END IF;
  p := public.paiement_verrouille(p_id);
  IF p.statut <> 'execute' THEN RAISE EXCEPTION 'Seul un paiement execute se controle' USING ERRCODE = '22023'; END IF;
  IF p.controle_resultat IS NOT NULL THEN RAISE EXCEPTION 'Paiement deja controle' USING ERRCODE = '22023'; END IF;
  IF public.separation_violee(p.propose_par, 'invoices', 'invoices', p.propose_le)
     OR public.separation_violee(p.execute_par, 'invoices', 'invoices', p.execute_saisi_le) THEN
    RAISE EXCEPTION 'Le controle revient a une autre personne que le proposant et l''executant' USING ERRCODE = '42501';
  END IF;
  IF p_conforme IS NULL THEN RAISE EXCEPTION 'Resultat du controle requis' USING ERRCODE = '22023'; END IF;
  IF NOT p_conforme AND nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Motif de l''anomalie requis' USING ERRCODE = '22023';
  END IF;
  UPDATE public.paiements_fournisseur SET controle_resultat = CASE WHEN p_conforme THEN 'conforme' ELSE 'anomalie' END,
    controle_motif = nullif(btrim(coalesce(p_motif, '')), ''), controle_par = auth.uid(), controle_le = now()
   WHERE id = p_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.enregistrer_execution_paiement(p_id uuid, p_date date, p_mode text, p_montant numeric, p_reference text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE p public.paiements_fournisseur;
BEGIN
  -- D-226 : garde de site (bon a payer) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.paiement_id_site_permis(p_id));
  IF NOT (public.has_module_write('invoices') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les factures requis' USING ERRCODE = '42501';
  END IF;
  p := public.paiement_verrouille(p_id);
  IF p.statut <> 'approuve' THEN RAISE EXCEPTION 'Seul un paiement approuve s''execute' USING ERRCODE = '22023'; END IF;
  IF p_date IS NULL OR p_date > current_date THEN RAISE EXCEPTION 'Date d''execution requise, pas dans le futur' USING ERRCODE = '22023'; END IF;
  IF p_date < p.decide_le::date THEN RAISE EXCEPTION 'Execution anterieure a l''approbation' USING ERRCODE = '22023'; END IF;
  IF p_mode IS NULL OR p_mode NOT IN ('virement', 'cheque', 'especes', 'compensation', 'autre') THEN
    RAISE EXCEPTION 'Mode de paiement requis' USING ERRCODE = '22023';
  END IF;
  IF p_mode IN ('virement', 'cheque') AND nullif(btrim(coalesce(p_reference, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Reference bancaire requise pour un virement ou un cheque' USING ERRCODE = '22023';
  END IF;
  IF p_montant IS NULL OR p_montant <= 0 OR p_montant > p.montant_propose THEN
    RAISE EXCEPTION 'Montant execute positif, au plus egal a l''approuve (%)', p.montant_propose USING ERRCODE = '22023';
  END IF;
  PERFORM public.verifier_piece_payable(p);
  UPDATE public.paiements_fournisseur SET statut = 'execute', execute_le = p_date, mode = p_mode,
    reference_execution = nullif(btrim(coalesce(p_reference, '')), ''), montant_execute = p_montant,
    execute_par = auth.uid(), execute_saisi_le = now()
   WHERE id = p_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.annuler_paiement(p_id uuid, p_motif text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE p public.paiements_fournisseur;
BEGIN
  -- D-226 : garde de site (bon a payer) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.paiement_id_site_permis(p_id));
  IF NOT (public.has_module_write('invoices') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les factures requis' USING ERRCODE = '42501';
  END IF;
  p := public.paiement_verrouille(p_id);
  IF p.statut NOT IN ('propose', 'approuve') THEN RAISE EXCEPTION 'Paiement execute, rejete ou annule : non annulable' USING ERRCODE = '22023'; END IF;
  IF nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN RAISE EXCEPTION 'Motif de l''annulation requis' USING ERRCODE = '22023'; END IF;
  UPDATE public.paiements_fournisseur SET statut = 'annule', annule_par = auth.uid(), motif_annulation = btrim(p_motif) WHERE id = p_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.decider_clause(p_calcul uuid, p_appliquer boolean, p_motif text, p_facture uuid DEFAULT NULL::uuid, p_taux_taxe numeric DEFAULT NULL::numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  k public.calculs_clauses; c public.contrats; f public.factures; v_sens text; v_id uuid; v_libelle text;
  v_separee boolean; v_reste numeric;
BEGIN
  -- D-226 : garde de site (facture visee ; sans facture (application ou renonciation), la piece n'a pas de site : profil global) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(CASE WHEN p_facture IS NOT NULL THEN public.facture_site_permise(p_facture) ELSE public.site_permis(NULL) END);
  IF p_appliquer IS NULL THEN RAISE EXCEPTION 'Decision requise' USING ERRCODE = '22023'; END IF;
  v_separee := coalesce((SELECT (s.value ->> 'value') <> 'false' FROM public.settings s WHERE s.key = 'clauses_renonciation_separee'), true);
  IF p_appliquer OR NOT v_separee THEN
    IF NOT ((public.has_module_write('contracts') AND public.has_module_write('invoices')) OR public.is_admin()) THEN
      RAISE EXCEPTION 'Droits d''ecriture sur les contrats et la facturation requis' USING ERRCODE = '42501';
    END IF;
  ELSIF NOT (public.has_module_approve('contracts') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Renoncer a une clause : droit d''approbation des contrats requis (reglage clauses_renonciation_separee)' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO k FROM public.calculs_clauses WHERE id = p_calcul FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Calcul introuvable' USING ERRCODE = '22023'; END IF;
  IF k.statut <> 'propose' THEN RAISE EXCEPTION 'Seule une proposition se decide (%)', k.statut USING ERRCODE = '22023'; END IF;
  IF public.texte_ou_null(p_motif) IS NULL THEN RAISE EXCEPTION 'Motif de la decision requis' USING ERRCODE = '22023'; END IF;

  IF NOT p_appliquer THEN
    IF v_separee AND public.separation_violee(k.calcule_par, 'contracts', 'contracts', k.calcule_le) THEN
      RAISE EXCEPTION 'Renonciation par une autre personne que l''auteur du calcul (reglage clauses_renonciation_separee)' USING ERRCODE = '42501';
    END IF;
    UPDATE public.calculs_clauses SET statut = 'ecarte', decide_par = auth.uid(), decide_le = now(), motif_decision = btrim(p_motif)
     WHERE id = k.id;
    INSERT INTO public.calculs_clauses_journal (calcul_id, evenement, motif, par) VALUES (k.id, 'ecarte', btrim(p_motif), auth.uid());
    RETURN NULL;
  END IF;

  SELECT * INTO c FROM public.contrats WHERE id = k.contrat_id;
  IF c.statut = 'brouillon' THEN
    RAISE EXCEPTION 'Contrat en brouillon (non signe) : aucune clause ne s''applique' USING ERRCODE = '22023';
  END IF;
  v_sens := CASE
    WHEN c.nature = 'client' AND k.type_clause = 'bonus' THEN 'facturer'
    WHEN c.nature = 'client' THEN 'deduire'
    WHEN c.nature = 'location' AND k.type_clause IN ('penalite', 'retenue') THEN 'facturer'
  END;
  IF v_sens IS NULL THEN
    RAISE EXCEPTION 'Application non prise en charge : un bonus du loueur se regle sur sa facture (controle D-032)' USING ERRCODE = '22023';
  END IF;
  v_libelle := CASE k.type_clause WHEN 'penalite' THEN 'Penalite' WHEN 'bonus' THEN 'Bonus' ELSE 'Retenue' END
               || ' : ' || k.libelle || ' (' || to_char(k.periode_debut, 'DD/MM/YYYY') || ' au ' || to_char(k.periode_fin, 'DD/MM/YYYY') || ')';

  IF p_facture IS NOT NULL THEN
    SELECT * INTO f FROM public.factures WHERE id = p_facture FOR UPDATE;
    IF NOT FOUND OR f.contrat_id <> c.id OR f.type <> 'facture' OR f.devise <> k.devise THEN
      RAISE EXCEPTION 'Facture du meme contrat et de la meme devise requise' USING ERRCODE = '22023';
    END IF;
    IF f.statut = 'brouillon' AND f.prepare_par IS DISTINCT FROM auth.uid() THEN
      RAISE EXCEPTION 'Une ligne de clause s''ajoute a un brouillon que vous avez prepare (le signataire ne doit pas en etre le preparateur)'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  IF v_sens = 'facturer' THEN
    IF p_facture IS NULL THEN
      IF p_taux_taxe IS NULL OR p_taux_taxe < 0 THEN
        RAISE EXCEPTION 'Taux de taxe requis pour une nouvelle facture (0 si exonere)' USING ERRCODE = '22023';
      END IF;
      INSERT INTO public.factures (type, contrat_id, objet, periode_debut, periode_fin, devise, taux_taxe_pct, delai_paiement_jours, prepare_par)
      VALUES ('facture', c.id, v_libelle, k.periode_debut, k.periode_fin, k.devise, p_taux_taxe, c.delai_paiement_jours, auth.uid())
      RETURNING id INTO v_id;
      PERFORM public.journaliser_facture(v_id, 'generation', btrim(p_motif));
    ELSE
      IF f.statut <> 'brouillon' THEN RAISE EXCEPTION 'Une ligne s''ajoute a une facture brouillon' USING ERRCODE = '22023'; END IF;
      v_id := f.id;
    END IF;
    INSERT INTO public.facture_lignes (facture_id, ordre, libelle, quantite, unite, prix_unitaire, montant, calcul_clause_id)
    VALUES (v_id, 900, v_libelle, 1, 'forfait', k.montant_propose_ht, k.montant_propose_ht, k.id);
    PERFORM public.recalculer_facture(v_id);
    PERFORM public.journaliser_facture(v_id, 'clause', btrim(p_motif));
  ELSE
    IF p_facture IS NULL THEN
      RAISE EXCEPTION 'Facture du contrat requise : avoir sur une facture emise ou ligne sur un brouillon' USING ERRCODE = '22023';
    END IF;
    IF f.statut = 'emise' THEN
      -- Reste avoirable : HT de la facture moins les avoirs deja crees (non annules).
      v_reste := f.montant_ht + coalesce((SELECT sum(a.montant_ht) FROM public.factures a
                                           WHERE a.facture_origine_id = f.id AND a.type = 'avoir' AND a.statut <> 'annulee'), 0);
      IF k.montant_propose_ht > v_reste THEN
        RAISE EXCEPTION 'Deduction superieure au reste HT de la facture apres avoirs (% %)', v_reste, f.devise USING ERRCODE = '22023';
      END IF;
      v_id := public.creer_avoir(f.id, k.montant_propose_ht, v_libelle || ' : ' || btrim(p_motif));
      UPDATE public.facture_lignes SET calcul_clause_id = k.id WHERE facture_id = v_id;
      PERFORM public.journaliser_facture(v_id, 'clause', btrim(p_motif));
    ELSIF f.statut = 'brouillon' THEN
      IF k.montant_propose_ht > f.montant_ht THEN
        RAISE EXCEPTION 'Deduction superieure au montant HT du brouillon (% %)', f.montant_ht, f.devise USING ERRCODE = '22023';
      END IF;
      INSERT INTO public.facture_lignes (facture_id, ordre, libelle, quantite, unite, prix_unitaire, montant, calcul_clause_id)
      VALUES (f.id, 900, v_libelle, 1, 'forfait', -k.montant_propose_ht, -k.montant_propose_ht, k.id);
      PERFORM public.recalculer_facture(f.id);
      PERFORM public.journaliser_facture(f.id, 'clause', btrim(p_motif));
      v_id := f.id;
    ELSE
      RAISE EXCEPTION 'Facture brouillon ou emise requise (%)', f.statut USING ERRCODE = '22023';
    END IF;
  END IF;
  UPDATE public.calculs_clauses SET statut = 'applique', decide_par = auth.uid(), decide_le = now(),
    motif_decision = btrim(p_motif), facture_id = v_id
   WHERE id = k.id;
  INSERT INTO public.calculs_clauses_journal (calcul_id, evenement, facture_id, motif, par)
  VALUES (k.id, 'applique', v_id, btrim(p_motif), auth.uid());
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.actualiser_reconciliation(p_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE r public.reconciliations; n integer;
BEGIN
  -- D-226 : garde de site (reconciliation actualisee) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.reconciliation_id_site_permise(p_id));
  IF NOT public.has_module_write('invoices') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la facturation requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO r FROM public.reconciliations WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Reconciliation introuvable' USING ERRCODE = 'P0002'; END IF;
  IF r.statut <> 'ouverte' THEN RAISE EXCEPTION 'Reconciliation cloturee : elle ne change plus' USING ERRCODE = '22023'; END IF;
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.calcul_reconciliation (LIKE public.reconciliation_lignes) ON COMMIT DROP;
  DELETE FROM pg_temp.calcul_reconciliation;
  INSERT INTO pg_temp.calcul_reconciliation (id, reconciliation_id, trip_id, reference, date_voyage, vehicle_id, etat,
    tonnage_charge, tonnage_recu, tonnage_accepte, tonnage_kogon, tonnage_cbg, tonnage_base, ticket, fiche, anomalies,
    ticket_brut, ticket_tare, ticket_document_ref, ticket_rectifie, releve_cbg_ligne_id)
  SELECT gen_random_uuid(), r.id, t.id, t.reference, t.planned_date, t.vehicle_id, t.etat,
    coalesce(t.net_weight, t.load_weight),
    -- Recu : releve officiel CBG s'il est connu ; sinon releve KOGON, signale par sans_releve_cbg
    -- (bloquant) ; releve ambigu : aucun (base absente, non forcable).
    rv.recu, t.accepted_tonnage,
    coalesce(p.net, ag.net), cb.net,
    bs.base,
    coalesce(p.ticket, fr.ticket, ag.ticket, tk.ticket), coalesce(fi.fiche, fr.numero, frv.numero, ag.numero),
    array_remove(ARRAY[
      CASE WHEN coalesce(t.net_weight, t.load_weight, p.net, t.net_weight_reception, cb.net) IS NULL THEN 'sans_pesee' END,
      CASE WHEN bs.base IS NULL THEN 'base_absente' END,
      CASE WHEN coalesce(t.net_weight, t.load_weight) > 0 AND rv.recu IS NOT NULL
        AND abs(rv.recu - coalesce(t.net_weight, t.load_weight)) / coalesce(t.net_weight, t.load_weight) * 100
          > r.tolerance_ecart_pct THEN 'ecart_hors_tolerance' END,
      CASE WHEN p.trip_id IS NULL AND fr.ticket IS NULL THEN 'sans_ticket_cbg' END,
      CASE WHEN p.est_rectifie THEN 'ticket_rectifie' END,
      -- m4 : ticket KOGON ou valeur facturee au-dessus de la capacite du camion.
      CASE WHEN veh.capacity_tonnes > 0 AND (p.net > veh.capacity_tonnes OR bs.base > veh.capacity_tonnes) THEN 'net_superieur_capacite' END,
      CASE WHEN t.etat = 'DISPUTED' THEN 'litige' END,
      CASE WHEN t.etat = 'REJECTED' THEN 'rejet' END,
      CASE WHEN r.base_tonnage = 'accepte' AND t.etat = 'DELIVERED' THEN 'non_accepte' END,
      CASE WHEN coalesce(p.ticket, fr.ticket, tk.ticket) IS NOT NULL AND EXISTS (
        SELECT 1 FROM public.trip_events e2 WHERE e2.donnees ? 'ticket'
          AND upper(btrim(e2.donnees ->> 'ticket')) = upper(btrim(coalesce(p.ticket, fr.ticket, tk.ticket))) AND e2.trip_id <> t.id) THEN 'ticket_double' END,
      -- D-148 (I4) : FR validee du cycle (avec ou sans ticket) ou absence justifiee.
      CASE WHEN fi.fiche IS NULL AND fr.numero IS NULL AND frv.numero IS NULL AND ag.numero IS NULL
        AND ja.statut IS DISTINCT FROM 'justifiee' THEN 'sans_fiche' END,
      -- D-148 (I1) : voyage accepte par un rapprochement, tonnage accepte different
      -- du tonnage de base actuel : jamais retire en silence, decision requise.
      CASE WHEN t.etat IN ('ACCEPTED', 'CLOSED') AND acc.par_rapprochement
        AND t.accepted_tonnage IS DISTINCT FROM bs.base THEN 'acceptation_ecart' END,
      -- D-081 : deux sources. Sans ligne du releve officiel : signale, jamais confondu.
      CASE WHEN (p.trip_id IS NOT NULL OR fr.ticket IS NOT NULL OR ag.ticket IS NOT NULL) AND coalesce(cb.nombre, 0) = 0 THEN 'sans_releve_cbg' END,
      CASE WHEN cb.nombre > 1 THEN 'releve_cbg_ambigu' END,
      CASE WHEN cb.nombre >= 1 AND cb.non_rapproche THEN 'releve_non_rapproche' END,
      CASE WHEN cb.net IS NOT NULL AND coalesce(p.net, ag.net) IS NOT NULL
        AND NOT public.ecart_dans_tolerance(cb.net - coalesce(p.net, ag.net), cb.net, tol.tolerance_t, tol.tolerance_pct) THEN 'ecart_releve_cbg' END,
      CASE WHEN EXISTS (SELECT 1 FROM public.anomalies_pesee ap
                         WHERE (ap.trip_id = t.id OR t.id = ANY (ap.trips_concernes)) AND ap.statut <> 'cloturee') THEN 'anomalie_pesee_ouverte' END
    ], NULL), p.brut, p.tare, p.document_ref, coalesce(p.est_rectifie, false), cb.ligne_id
  FROM public.trips t
  LEFT JOIN public.vehicles veh ON veh.id = t.vehicle_id
  LEFT JOIN public.v_tickets_pesee_cbg_effectifs p ON p.trip_id = t.id
  -- D-138 : numero de ticket note sur une FR validee (aucune pesee KOGON) ;
  -- le poids vient de la ligne du releve officiel CBG de meme ticket.
  LEFT JOIN LATERAL (
    SELECT fl.ticket_cbg AS ticket, fx.numero FROM public.fiches_rotations_lignes fl
      JOIN public.fiches_terrain fx ON fx.id = fl.fiche_id AND fx.etat IN ('validee', 'archivee')
     WHERE fl.trip_id = t.id AND fl.ticket_cbg IS NOT NULL AND public.fiche_ligne_socle(fl.etapes)
     ORDER BY fx.valide_le DESC NULLS LAST, fx.numero LIMIT 1) fr ON true
  -- D-148 (I4) : FR validee couvrant le voyage, meme sans numero de ticket.
  LEFT JOIN LATERAL (
    SELECT fx.numero FROM public.fiches_rotations_lignes fl
      JOIN public.fiches_terrain fx ON fx.id = fl.fiche_id AND fx.type = 'rotations' AND fx.etat IN ('validee', 'archivee')
     WHERE fl.trip_id = t.id
     ORDER BY fx.valide_le DESC NULLS LAST, fx.numero LIMIT 1) frv ON true
  -- D-148 (I4) : derniere justification d'absence de fiche (justifiee ou retiree).
  LEFT JOIN LATERAL (
    SELECT j.statut FROM public.justifications_absence_fiche j
     WHERE j.trip_id = t.id ORDER BY j.rang DESC LIMIT 1) ja ON true
  -- D-148 (I1) : acceptation issue d'une decision de rapprochement.
  LEFT JOIN LATERAL (
    SELECT EXISTS (SELECT 1 FROM public.trip_events e
                    WHERE e.trip_id = t.id AND e.etat_apres = 'ACCEPTED'
                      AND e.donnees ? 'ligne_reconciliation') AS par_rapprochement) acc ON true
  -- D-145 : releve de l'agent KOGON en vigueur (FCBG validee) de la rotation,
  -- ou du ticket de la FR validee.
  LEFT JOIN LATERAL (
    SELECT k.ticket, coalesce(k.net, k.brut - k.tare) AS net, fp.numero FROM public.v_releves_terrain_kogon_effectifs k
      JOIN public.v_pesees_agent pa ON pa.releve_kogon_id = k.id OR pa.releve_en_vigueur_id = k.id
      JOIN public.fiches_terrain fp ON fp.id = pa.fiche_id
     WHERE k.trip_id = t.id OR (fr.ticket IS NOT NULL AND upper(btrim(k.ticket)) = upper(btrim(fr.ticket)))
     ORDER BY k.saisi_le DESC LIMIT 1) ag ON true
  -- Ligne(s) du releve officiel CBG portant le meme ticket : une seule valeur retenue,
  -- plusieurs valeurs differentes = ambigu (aucune choisie).
  LEFT JOIN LATERAL (
    SELECT count(DISTINCT coalesce(l.net, l.brut - l.tare))::integer AS nombre,
           CASE WHEN count(DISTINCT coalesce(l.net, l.brut - l.tare)) = 1 THEN min(coalesce(l.net, l.brut - l.tare)) END AS net,
           CASE WHEN count(DISTINCT coalesce(l.net, l.brut - l.tare)) = 1
                THEN (array_agg(l.id ORDER BY rc.importe_le DESC, l.rang))[1] END AS ligne_id,
           coalesce(bool_or(rc.rapproche_pesees_le IS NULL), false) AS non_rapproche
      FROM public.releves_cbg_lignes l JOIN public.releves_cbg rc ON rc.id = l.releve_id AND rc.statut <> 'annule'
     WHERE coalesce(p.ticket, fr.ticket, ag.ticket) IS NOT NULL AND upper(btrim(l.ticket)) = upper(btrim(coalesce(p.ticket, fr.ticket, ag.ticket)))
       AND coalesce(l.net, l.brut - l.tare) > 0 AND coalesce(l.brut, 1) > 0 AND coalesce(l.tare, 0) >= 0) cb ON true
  LEFT JOIN LATERAL (SELECT CASE WHEN cb.nombre > 1 THEN NULL ELSE coalesce(cb.net, p.net, t.net_weight_reception) END AS recu) rv ON true
  LEFT JOIN LATERAL (SELECT CASE r.base_tonnage WHEN 'accepte' THEN t.accepted_tonnage WHEN 'recu' THEN rv.recu
                                ELSE coalesce(t.net_weight, t.load_weight) END AS base) bs ON true
  LEFT JOIN LATERAL (SELECT * FROM public.tolerance_pesee_applicable(t.arrival_site_id)) tol ON true
  LEFT JOIN LATERAL (
    SELECT e.donnees ->> 'ticket' AS ticket FROM public.trip_events e
    WHERE e.trip_id = t.id AND e.etat_apres = 'WEIGHED_IN' AND e.donnees ? 'ticket'
    ORDER BY e.survenu_le DESC LIMIT 1) tk ON true
  LEFT JOIN LATERAL (
    SELECT coalesce(e.donnees ->> 'fiche', substring(e.note FROM 'Fiche ([A-Z]{2}-\d{6}-\d+)')) AS fiche
    FROM public.trip_events e WHERE e.trip_id = t.id AND (e.donnees ? 'fiche' OR e.note LIKE 'Fiche %')
    ORDER BY e.survenu_le LIMIT 1) fi ON true
  WHERE t.planned_date BETWEEN r.periode_debut AND r.periode_fin
    AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED', 'REJECTED')
    AND (r.site_depart_id IS NULL OR t.departure_site_id = r.site_depart_id)
    AND (r.site_arrivee_id IS NULL OR t.arrival_site_id = r.site_arrivee_id);
  DELETE FROM public.reconciliation_lignes l WHERE l.reconciliation_id = r.id
    AND NOT EXISTS (SELECT 1 FROM pg_temp.calcul_reconciliation c WHERE c.trip_id = l.trip_id);
  INSERT INTO public.reconciliation_lignes (reconciliation_id, trip_id, reference, date_voyage, vehicle_id, etat,
    tonnage_charge, tonnage_recu, tonnage_accepte, tonnage_kogon, tonnage_cbg, tonnage_base, ticket, fiche, anomalies,
    ticket_brut, ticket_tare, ticket_document_ref, ticket_rectifie, releve_cbg_ligne_id)
  SELECT reconciliation_id, trip_id, reference, date_voyage, vehicle_id, etat, tonnage_charge, tonnage_recu,
    tonnage_accepte, tonnage_kogon, tonnage_cbg, tonnage_base, ticket, fiche, anomalies,
    ticket_brut, ticket_tare, ticket_document_ref, ticket_rectifie, releve_cbg_ligne_id
  FROM pg_temp.calcul_reconciliation
  ON CONFLICT (reconciliation_id, trip_id) DO UPDATE SET
    reference = EXCLUDED.reference, date_voyage = EXCLUDED.date_voyage, vehicle_id = EXCLUDED.vehicle_id,
    etat = EXCLUDED.etat, tonnage_charge = EXCLUDED.tonnage_charge, tonnage_recu = EXCLUDED.tonnage_recu,
    tonnage_accepte = EXCLUDED.tonnage_accepte, tonnage_kogon = EXCLUDED.tonnage_kogon, tonnage_cbg = EXCLUDED.tonnage_cbg,
    tonnage_base = EXCLUDED.tonnage_base, ticket = EXCLUDED.ticket, fiche = EXCLUDED.fiche, anomalies = EXCLUDED.anomalies,
    ticket_brut = EXCLUDED.ticket_brut, ticket_tare = EXCLUDED.ticket_tare,
    ticket_document_ref = EXCLUDED.ticket_document_ref, ticket_rectifie = EXCLUDED.ticket_rectifie,
    releve_cbg_ligne_id = EXCLUDED.releve_cbg_ligne_id,
    -- Repris de J1 final (20261121160000), etendu (M1) : une decision
    -- « facturable » perimee est invalidee, la ligne repasse a examiner.
    decision = CASE WHEN reconciliation_lignes.decision = 'facturable' AND public.decision_facturable_perimee(reconciliation_lignes.anomalies, EXCLUDED.anomalies, reconciliation_lignes.tonnage_base, EXCLUDED.tonnage_base)
      THEN NULL ELSE reconciliation_lignes.decision END,
    motif_decision = CASE WHEN reconciliation_lignes.decision = 'facturable' AND public.decision_facturable_perimee(reconciliation_lignes.anomalies, EXCLUDED.anomalies, reconciliation_lignes.tonnage_base, EXCLUDED.tonnage_base)
      THEN NULL ELSE reconciliation_lignes.motif_decision END,
    decide_par = CASE WHEN reconciliation_lignes.decision = 'facturable' AND public.decision_facturable_perimee(reconciliation_lignes.anomalies, EXCLUDED.anomalies, reconciliation_lignes.tonnage_base, EXCLUDED.tonnage_base)
      THEN NULL ELSE reconciliation_lignes.decide_par END,
    decide_le = CASE WHEN reconciliation_lignes.decision = 'facturable' AND public.decision_facturable_perimee(reconciliation_lignes.anomalies, EXCLUDED.anomalies, reconciliation_lignes.tonnage_base, EXCLUDED.tonnage_base)
      THEN NULL ELSE reconciliation_lignes.decide_le END;
  SELECT count(*) INTO n FROM public.reconciliation_lignes WHERE reconciliation_id = r.id;
  UPDATE public.reconciliations SET actualisee_le = now() WHERE id = r.id;
  RETURN n;
END;
$function$;

CREATE OR REPLACE FUNCTION public.cloturer_reconciliation(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_attente integer;
  v_interdites integer;
BEGIN
  -- D-226 : garde de site (reconciliation cloturee) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.reconciliation_id_site_permise(p_id));
  PERFORM public.actualiser_reconciliation(p_id);
  SELECT count(*) INTO v_attente FROM public.reconciliation_lignes
  WHERE reconciliation_id = p_id AND public.statut_ligne(decision, anomalies) = 'a_examiner';
  IF v_attente > 0 THEN
    RAISE EXCEPTION '% ligne(s) a examiner : decider avant de cloturer', v_attente USING ERRCODE = '22023';
  END IF;
  SELECT count(*) INTO v_interdites FROM public.reconciliation_lignes l
  WHERE l.reconciliation_id = p_id AND public.statut_ligne(l.decision, l.anomalies) = 'facturable'
    AND (public.ligne_non_forcable(l.anomalies)
         OR (coalesce(l.anomalies @> ARRAY['ticket_rectifie'], false)
             AND (l.decision_rectification_id IS DISTINCT FROM public.derniere_rectification_ticket(l.trip_id)
                  OR EXISTS (SELECT 1 FROM public.rectifications_tickets_pesee_cbg r
                               JOIN public.tickets_pesee_cbg t ON t.id = r.ticket_id
                              WHERE t.trip_id = l.trip_id AND r.corrige_par IS NOT DISTINCT FROM l.decide_par))));
  IF v_interdites > 0 THEN
    RAISE EXCEPTION '% ligne(s) facturable(s) avec une anomalie non forcable : rectifier ou exclure avant de cloturer', v_interdites
      USING ERRCODE = '22023';
  END IF;
  UPDATE public.reconciliations r SET statut = 'cloturee', cloturee_par = auth.uid(), cloturee_le = now(),
    tonnage_facturable = (SELECT coalesce(sum(tonnage_base), 0) FROM public.reconciliation_lignes
                          WHERE reconciliation_id = p_id AND public.statut_ligne(decision, anomalies) = 'facturable'),
    voyages_facturables = (SELECT count(*) FROM public.reconciliation_lignes
                           WHERE reconciliation_id = p_id AND public.statut_ligne(decision, anomalies) = 'facturable')
  WHERE r.id = p_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.decider_ligne_reconciliation(p_ligne_id uuid, p_decision text, p_motif text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE l public.reconciliation_lignes; e public.v_tickets_pesee_cbg_effectifs; v_rect uuid;
  v_base text; v_etat text; v_dernier timestamptz;
BEGIN
  -- D-226 : garde de site (reconciliation de la ligne decidee) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.reconciliation_id_site_permise((SELECT rl.reconciliation_id FROM public.reconciliation_lignes rl WHERE rl.id = p_ligne_id)));
  IF NOT public.has_module_write('invoices') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la facturation requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO l FROM public.reconciliation_lignes WHERE id = p_ligne_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Ligne introuvable' USING ERRCODE = 'P0002'; END IF;
  IF (SELECT statut FROM public.reconciliations WHERE id = l.reconciliation_id) <> 'ouverte' THEN
    RAISE EXCEPTION 'Reconciliation cloturee' USING ERRCODE = '22023';
  END IF;
  IF p_decision IS NOT NULL AND nullif(btrim(coalesce(p_motif, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Motif obligatoire pour une decision' USING ERRCODE = '22023';
  END IF;
  IF p_decision = 'facturable' AND l.tonnage_base IS NULL THEN
    RAISE EXCEPTION 'Tonnage de base absent : corriger le voyage puis actualiser' USING ERRCODE = '22023';
  END IF;
  IF p_decision = 'facturable' AND public.ligne_non_forcable(l.anomalies) THEN
    RAISE EXCEPTION 'Anomalies a examiner avant de declarer la ligne facturable' USING ERRCODE = '22023';
  END IF;
  IF p_decision = 'facturable' AND coalesce(l.anomalies @> ARRAY['ticket_rectifie'], false) THEN
    IF NOT (public.has_module_approve('invoices') OR public.is_admin()) THEN
      RAISE EXCEPTION 'Ticket CBG rectifie : la facturation est decidee par un approbateur de la facturation (D-082)'
        USING ERRCODE = '42501';
    END IF;
    IF EXISTS (SELECT 1 FROM public.rectifications_tickets_pesee_cbg r
                 JOIN public.tickets_pesee_cbg t ON t.id = r.ticket_id
                WHERE t.trip_id = l.trip_id
                  AND (r.corrige_par IS NULL
                       OR public.separation_violee(r.corrige_par, 'invoices', 'trips', r.corrige_le)
                       OR public.separation_violee(r.corrige_par, 'invoices', 'invoices', r.corrige_le))) THEN
      RAISE EXCEPTION 'Ticket CBG rectifie : la decision revient a un approbateur distinct de l''auteur de la rectification et hors de ses delegations'
        USING ERRCODE = '42501';
    END IF;
    v_rect := public.derniere_rectification_ticket(l.trip_id);
    SELECT * INTO e FROM public.v_tickets_pesee_cbg_effectifs WHERE trip_id = l.trip_id;
    IF v_rect IS NULL OR e.ticket IS DISTINCT FROM l.ticket OR e.brut IS DISTINCT FROM l.ticket_brut
       OR e.tare IS DISTINCT FROM l.ticket_tare THEN
      RAISE EXCEPTION 'Ticket CBG modifie depuis la derniere actualisation : actualiser la reconciliation avant de decider'
        USING ERRCODE = '22023';
    END IF;
  END IF;
  UPDATE public.reconciliation_lignes SET decision = p_decision,
    motif_decision = CASE WHEN p_decision IS NULL THEN NULL ELSE btrim(p_motif) END,
    decide_par = auth.uid(), decide_le = now(),
    decision_rectification_id = CASE WHEN p_decision = 'facturable' THEN v_rect END
  WHERE id = p_ligne_id;
  -- D-148 (I1, D-142 decision 1, D-151) : la decision « facturable » est
  -- l'acceptation des tonnes. Base « recu » seulement (net CBG) ; un voyage
  -- deja accepte ou cloture n'est pas modifie ; « exclue » n'accepte rien.
  SELECT base_tonnage INTO v_base FROM public.reconciliations WHERE id = l.reconciliation_id;
  IF p_decision = 'facturable' AND v_base = 'recu' THEN
    SELECT etat INTO v_etat FROM public.trips WHERE id = l.trip_id FOR UPDATE;
    IF v_etat = 'DELIVERED' THEN
      SELECT max(survenu_le) INTO v_dernier FROM public.trip_events
       WHERE trip_id = l.trip_id AND etat_avant IS NOT NULL;
      PERFORM set_config('sigtb.acceptation_rapprochement', 'on', true);
      PERFORM public.avancer_voyage(l.trip_id, 'ACCEPTED', greatest(now(), coalesce(v_dernier, now())),
        'Tonnage accepte par la decision de rapprochement : ' || btrim(p_motif),
        jsonb_build_object('accepte', l.tonnage_base, 'ligne_reconciliation', l.id,
                           'reconciliation', l.reconciliation_id));
      PERFORM set_config('sigtb.acceptation_rapprochement', 'off', true);
    END IF;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.saisir_facture_fournisseur(p_contrat_id uuid, p_numero text, p_date date, p_debut date, p_fin date, p_montant_ht numeric, p_lignes jsonb, p_montant_ttc numeric DEFAULT NULL::numeric, p_note text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  c public.contrats;
  v_numero text := nullif(btrim(coalesce(p_numero, '')), '');
  v_id uuid;
  l jsonb;
  v_montant numeric;
BEGIN
  -- D-226 : garde de site (facture Neemba : camions communs a tous les sites, aucun rattachement fiable a un site (PR #225) : profil global) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.site_permis(NULL));
  IF NOT (public.has_module_write('contracts') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les contrats requis' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO c FROM public.contrats WHERE id = p_contrat_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Contrat introuvable' USING ERRCODE = 'P0002'; END IF;
  IF c.nature = 'client' THEN
    RAISE EXCEPTION 'Une facture de loueur se rattache a un contrat de location ou autre, pas a un contrat client' USING ERRCODE = '22023';
  END IF;
  IF v_numero IS NULL OR p_date IS NULL OR p_debut IS NULL OR p_fin IS NULL OR p_fin < p_debut THEN
    RAISE EXCEPTION 'Numero, date et periode coherente requis' USING ERRCODE = '22023';
  END IF;
  IF p_date > current_date THEN
    RAISE EXCEPTION 'Date de facture dans le futur' USING ERRCODE = '22023';
  END IF;
  IF p_montant_ht IS NULL OR p_montant_ht < 0 OR (p_montant_ttc IS NOT NULL AND p_montant_ttc < 0) THEN
    RAISE EXCEPTION 'Montant HT requis et positif' USING ERRCODE = '22023';
  END IF;
  IF jsonb_typeof(p_lignes) IS DISTINCT FROM 'array' OR jsonb_array_length(p_lignes) = 0 THEN
    RAISE EXCEPTION 'Au moins une ligne de facture requise' USING ERRCODE = '22023';
  END IF;
  -- Le franc guineen n'a pas de subdivision : montant decimal refuse,
  -- jamais arrondi.
  IF c.devise = 'GNF' AND (p_montant_ht <> trunc(p_montant_ht) OR p_montant_ttc <> trunc(p_montant_ttc)) THEN
    RAISE EXCEPTION 'Montant en GNF sans decimales attendu (en-tete HT ou TTC) : aucun arrondi n''est applique' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.factures_fournisseur f WHERE f.contrat_id = p_contrat_id
               AND upper(btrim(f.numero_fournisseur)) = upper(v_numero)) THEN
    RAISE EXCEPTION 'Ce numero de facture existe deja pour ce contrat' USING ERRCODE = '23505';
  END IF;
  INSERT INTO public.factures_fournisseur (contrat_id, numero_fournisseur, date_facture, periode_debut, periode_fin,
    devise, montant_ht_facture, montant_ttc_facture, saisie_par, note)
  VALUES (p_contrat_id, v_numero, p_date, p_debut, p_fin, c.devise, p_montant_ht, p_montant_ttc, auth.uid(),
    nullif(btrim(coalesce(p_note, '')), ''))
  RETURNING id INTO v_id;
  FOR l IN SELECT x FROM jsonb_array_elements(p_lignes) AS t(x) LOOP
    v_montant := (l ->> 'montant_facture')::numeric;
    IF v_montant IS NULL OR v_montant < 0 THEN
      RAISE EXCEPTION 'Chaque ligne demande un montant positif' USING ERRCODE = '22023';
    END IF;
    IF c.devise = 'GNF' AND v_montant <> trunc(v_montant) THEN
      RAISE EXCEPTION 'Montant de ligne en GNF sans decimales attendu (%) : aucun arrondi n''est applique', v_montant USING ERRCODE = '22023';
    END IF;
    IF nullif(btrim(coalesce(l ->> 'libelle', '')), '') IS NULL AND nullif(l ->> 'vehicle_id', '') IS NULL THEN
      RAISE EXCEPTION 'Chaque ligne demande un engin ou un libelle' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.factures_fournisseur_lignes (facture_id, vehicle_id, libelle, categorie_materiel,
      quantite_facturee, unite_facturee, taux_facture, montant_facture)
    VALUES (v_id, nullif(l ->> 'vehicle_id', '')::uuid,
      coalesce(nullif(btrim(coalesce(l ->> 'libelle', '')), ''), 'Ligne'),
      nullif(btrim(coalesce(l ->> 'categorie_materiel', '')), ''),
      (l ->> 'quantite_facturee')::numeric, nullif(l ->> 'unite_facturee', ''),
      (l ->> 'taux_facture')::numeric, v_montant);
  END LOOP;
  INSERT INTO public.journal_contrats (table_cible, ligne_id, contrat_id, action, avant, apres, auteur)
  SELECT 'factures_fournisseur', v_id, p_contrat_id, 'INSERT', NULL,
    to_jsonb(f) || jsonb_build_object('lignes', (SELECT jsonb_agg(to_jsonb(x)) FROM public.factures_fournisseur_lignes x WHERE x.facture_id = v_id)),
    auth.uid()
  FROM public.factures_fournisseur f WHERE f.id = v_id;
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.cloturer_rotations_facture(p_facture uuid, p_motif text DEFAULT NULL::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  f public.factures; t record; n integer := 0; v_dernier timestamptz;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
BEGIN
  -- D-226 : garde de site (facture du perimetre ou ayant un voyage du perimetre ; les voyages restent clos site par site) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(public.site_permis(NULL) OR public.facture_site_permise(p_facture) OR EXISTS (SELECT 1 FROM public.factures fx JOIN public.reconciliation_lignes rl ON rl.reconciliation_id = fx.reconciliation_id JOIN public.trips tv ON tv.id = rl.trip_id WHERE fx.id = p_facture AND (public.site_permis(tv.departure_site_id) OR public.site_permis(tv.arrival_site_id))));
  IF NOT (public.has_module_write('invoices') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la facturation requis pour cloturer les rotations d''une facture' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO f FROM public.factures WHERE id = p_facture;
  IF NOT FOUND THEN RAISE EXCEPTION 'Facture introuvable' USING ERRCODE = 'P0002'; END IF;
  IF f.type <> 'facture' OR f.statut <> 'emise' OR f.reconciliation_id IS NULL THEN
    RAISE EXCEPTION 'Seule une facture emise issue d''une reconciliation cloture ses rotations (facture %, etat %)',
      coalesce(f.numero, 'sans numero'), f.statut USING ERRCODE = '22023';
  END IF;
  FOR t IN
    SELECT v.id, v.etat
      FROM public.reconciliation_lignes l
      JOIN public.trips v ON v.id = l.trip_id
     WHERE l.reconciliation_id = f.reconciliation_id
       AND public.statut_ligne(l.decision, l.anomalies) = 'facturable'
       AND v.etat = 'ACCEPTED'
       AND (public.site_permis(v.departure_site_id) OR public.site_permis(v.arrival_site_id))
     ORDER BY v.planned_date, v.reference
       FOR UPDATE OF v
  LOOP
    SELECT max(e.survenu_le) INTO v_dernier FROM public.trip_events e WHERE e.trip_id = t.id AND e.etat_avant IS NOT NULL;
    PERFORM set_config('sigtb.transition_voyage', 'on', true);
    UPDATE public.trips SET etat = 'CLOSED', etat_modifie_le = now() WHERE id = t.id;
    INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, auteur, note, donnees)
    VALUES (t.id, 'ACCEPTED', 'CLOSED', greatest(now(), coalesce(v_dernier, now())), auth.uid(),
            coalesce(v_motif, 'Cloture apres emission de la facture ' || f.numero),
            jsonb_build_object('cloture_groupee', true));
    PERFORM set_config('sigtb.transition_voyage', 'off', true);
    n := n + 1;
  END LOOP;
  RETURN n;
END;
$function$;

CREATE OR REPLACE FUNCTION public.imputer_depense(p_source text, p_piece uuid, p_nature uuid, p_motif text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_prec public.imputations_budgetaires; v_site uuid; v_depot uuid; v_id uuid;
BEGIN
  -- D-226 : garde de site (imputation d'une facture Neemba : profil global) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(CASE WHEN p_source = 'facture_loueur' THEN public.facture_fournisseur_site_permise(p_piece) ELSE true END);
  IF p_source = 'cout' THEN
    IF NOT (public.has_module_write('costs') OR public.is_admin()) THEN RAISE EXCEPTION 'Droit d''ecriture sur les couts requis' USING ERRCODE = '42501'; END IF;
    SELECT c.site_id INTO v_site FROM public.costs c WHERE c.id = p_piece;
    IF NOT FOUND THEN RAISE EXCEPTION 'Cout introuvable' USING ERRCODE = '22023'; END IF;
    IF NOT public.site_permis(v_site) THEN RAISE EXCEPTION 'Hors perimetre : cout d''un autre site' USING ERRCODE = '42501'; END IF;
  ELSIF p_source = 'bon_commande' THEN
    IF NOT (public.has_module_write('purchases') OR public.is_admin()) THEN RAISE EXCEPTION 'Droit d''ecriture sur les achats requis' USING ERRCODE = '42501'; END IF;
    SELECT b.warehouse_id INTO v_depot FROM public.purchase_orders b WHERE b.id = p_piece;
    IF NOT FOUND THEN RAISE EXCEPTION 'Bon de commande introuvable' USING ERRCODE = '22023'; END IF;
    IF NOT public.bon_commande_permis(v_depot) THEN RAISE EXCEPTION 'Hors perimetre : bon d''un autre site' USING ERRCODE = '42501'; END IF;
  ELSIF p_source = 'facture_loueur' THEN
    IF NOT (public.has_module_write('contracts') OR public.is_admin()) THEN RAISE EXCEPTION 'Droit d''ecriture sur les contrats requis' USING ERRCODE = '42501'; END IF;
    IF NOT EXISTS (SELECT 1 FROM public.factures_fournisseur f WHERE f.id = p_piece) THEN
      RAISE EXCEPTION 'Facture du loueur introuvable' USING ERRCODE = '22023';
    END IF;
  ELSE
    RAISE EXCEPTION 'Piece : cout, bon de commande ou facture du loueur' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.natures_depense WHERE id = p_nature AND actif) THEN
    RAISE EXCEPTION 'Nature de depense inconnue ou inactive' USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('sigtb.imputation.' || p_source || p_piece::text));
  SELECT * INTO v_prec FROM public.v_imputations_courantes WHERE source = p_source AND piece_id = p_piece ORDER BY le DESC LIMIT 1;
  IF v_prec.id IS NOT NULL THEN
    IF v_prec.nature_id = p_nature THEN RAISE EXCEPTION 'Piece deja imputee a cette nature' USING ERRCODE = '22023'; END IF;
    IF public.texte_ou_null(p_motif) IS NULL THEN RAISE EXCEPTION 'Piece deja imputee : motif de la nouvelle imputation requis' USING ERRCODE = '22023'; END IF;
  END IF;
  INSERT INTO public.imputations_budgetaires (source, piece_id, nature_id, remplace_id, motif, par)
  VALUES (p_source, p_piece, p_nature, v_prec.id, public.texte_ou_null(p_motif), auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.enregistrer_cout(p_date date, p_description text, p_montant numeric, p_devise text, p_categorie uuid DEFAULT NULL::uuid, p_site uuid DEFAULT NULL::uuid, p_vehicule uuid DEFAULT NULL::uuid, p_reference text DEFAULT NULL::text, p_mode_paiement text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_piece_source text DEFAULT NULL::text, p_piece_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_id uuid; v_devise text := upper(btrim(coalesce(p_devise, ''))); v_depot uuid;
BEGIN
  -- D-226 : garde de site (cout rattache a une facture Neemba : profil global, sans oracle d'existence) ; meme refus pour une piece
  -- inexistante ou d'un autre site (ni existence ni montant reveles).
  PERFORM public.exiger_perimetre_piece(CASE WHEN p_piece_source = 'facture_loueur' THEN public.facture_fournisseur_site_permise(p_piece_id) ELSE true END);
  IF NOT (public.has_module_write('costs') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les couts requis' USING ERRCODE = '42501';
  END IF;
  IF p_date IS NULL OR p_date > current_date THEN RAISE EXCEPTION 'Date de la depense requise, non future' USING ERRCODE = '22023'; END IF;
  IF nullif(btrim(coalesce(p_description, '')), '') IS NULL THEN RAISE EXCEPTION 'Description requise' USING ERRCODE = '22023'; END IF;
  IF p_montant IS NULL OR p_montant <= 0 THEN RAISE EXCEPTION 'Montant TTC positif requis' USING ERRCODE = '22023'; END IF;
  IF v_devise !~ '^[A-Z]{3}$' THEN RAISE EXCEPTION 'Devise requise (code a trois lettres)' USING ERRCODE = '22023'; END IF;
  IF p_categorie IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.cost_categories c WHERE c.id = p_categorie AND coalesce(c.active, true)) THEN
    RAISE EXCEPTION 'Categorie inconnue ou inactive' USING ERRCODE = '22023';
  END IF;
  IF p_site IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.sites s WHERE s.id = p_site) THEN
    RAISE EXCEPTION 'Site inconnu' USING ERRCODE = '22023';
  END IF;
  IF NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Hors perimetre : site non autorise (un cout sans site exige un profil global)' USING ERRCODE = '42501';
  END IF;
  IF p_vehicule IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.vehicles v WHERE v.id = p_vehicule) THEN RAISE EXCEPTION 'Engin inconnu' USING ERRCODE = '22023'; END IF;
    IF NOT public.vehicule_permis(p_vehicule) THEN RAISE EXCEPTION 'Hors perimetre : engin d''un autre site' USING ERRCODE = '42501'; END IF;
  END IF;
  IF (p_piece_source IS NULL) <> (p_piece_id IS NULL) THEN
    RAISE EXCEPTION 'Piece reprise : type et piece ensemble' USING ERRCODE = '22023';
  END IF;
  IF p_piece_source = 'bon_commande' THEN
    SELECT b.warehouse_id INTO v_depot FROM public.purchase_orders b WHERE b.id = p_piece_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Bon de commande repris introuvable' USING ERRCODE = '22023'; END IF;
    IF NOT public.bon_commande_permis(v_depot) THEN RAISE EXCEPTION 'Hors perimetre : bon d''un autre site' USING ERRCODE = '42501'; END IF;
  ELSIF p_piece_source = 'facture_loueur' THEN
    IF NOT EXISTS (SELECT 1 FROM public.factures_fournisseur f WHERE f.id = p_piece_id) THEN
      RAISE EXCEPTION 'Facture du loueur reprise introuvable' USING ERRCODE = '22023';
    END IF;
  ELSIF p_piece_source IS NOT NULL THEN
    RAISE EXCEPTION 'Piece reprise : bon de commande ou facture du loueur' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.costs (numero, date, category_id, vehicle_id, site_id, description, amount, devise, reference, payment_method, notes,
                            created_by, piece_reprise_source, piece_reprise_id)
  VALUES ('CST-' || to_char(p_date, 'YYYY') || '-' || lpad(nextval('public.costs_numero_seq')::text, 5, '0'),
          p_date, p_categorie, p_vehicule, p_site, btrim(p_description), p_montant, v_devise,
          nullif(btrim(coalesce(p_reference, '')), ''), nullif(btrim(coalesce(p_mode_paiement, '')), ''),
          nullif(btrim(coalesce(p_notes, '')), ''), auth.uid(), p_piece_source, p_piece_id)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$function$;
