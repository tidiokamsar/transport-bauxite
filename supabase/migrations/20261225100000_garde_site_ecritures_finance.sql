/*
  # Garde de site des ecritures financieres (D-226 proposee)

  Constat (revue independante de la PR #223, I4) : les fonctions d'ecriture
  financieres (SECURITY DEFINER) controlent le droit de module, pas le site
  de la piece. Un compte du site A qui connait l'identifiant d'une piece du
  site B pouvait la soumettre, signer, emettre, annuler, l'encaisser, la
  relancer, lui faire un avoir, controler ou regulariser une facture Neemba,
  proposer, decider, controler, executer ou annuler un paiement, ou y
  appliquer une clause.

  Regle : avant toute autre verification, chaque fonction exige que la piece
  soit dans le perimetre du compte (meme rattachement que D-225 : facture
  -> reconciliation, avoir -> reconciliation de la facture d'origine,
  facture Neemba -> au moins une ligne d'un engin d'un site permis,
  paiement -> facture Neemba ou depot du bon). Refus unique : 42501
  « Piece hors de votre perimetre », pour une piece d'un autre site, sans
  rattachement ou inexistante : ni l'existence ni un montant ne sont
  reveles. Un profil global (site_permis(NULL)) passe toujours : son
  comportement et ses messages sont inchanges.

  Fonctions gardees (corps repris de leur derniere definition, seule la
  garde D-226 ajoutee en tete du bloc) : avancer_facture (dont signature),
  creer_avoir, enregistrer_encaissement, relancer, generer_facture,
  controler_facture_fournisseur,
  notifier_ecart_fournisseur, enregistrer_regularisation, proposer_paiement,
  decider_paiement, controler_paiement, enregistrer_execution_paiement,
  annuler_paiement, decider_clause (sans facture visee, la piece creee n'a
  pas de site : profil global seulement).
  cloturer_rotations_facture n'est pas gardee par la facture : elle borne
  deja chaque voyage clos par site_permis (pgTAP 111 : une facture couvrant
  deux sites ne clot que les voyages du site du compte).

  Fonctions d'aide de D-225 (20261225090000, PR #223) reprises a
  l'identique pour que les deux lots se fusionnent dans n'importe quel
  ordre ; ajout de reconciliation_id_site_permise, paiement_id_site_permis
  et de la garde interne exiger_perimetre_piece.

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

CREATE OR REPLACE FUNCTION public.engin_site_permis(p_vehicule uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT public.site_permis(NULL) OR coalesce((
    SELECT v.site_id IS NOT NULL AND public.site_permis(v.site_id)
      FROM public.vehicles v WHERE v.id = p_vehicule), false);
$fn$;

CREATE OR REPLACE FUNCTION public.facture_fournisseur_site_permise(p_facture uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT public.site_permis(NULL) OR EXISTS (
    SELECT 1 FROM public.factures_fournisseur_lignes l
      JOIN public.vehicles v ON v.id = l.vehicle_id
     WHERE l.facture_id = p_facture AND v.site_id IS NOT NULL AND public.site_permis(v.site_id));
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
    'reconciliation_site_permise(uuid, uuid)', 'facture_site_permise(uuid)', 'engin_site_permis(uuid)',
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
  -- D-226 : garde de site (facture visee ; sans facture, la piece creee n'a pas de site : profil global) ; meme refus pour une piece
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
