/*
  # Perimetre site des pieces financieres : documents, ouverture, oracle (D-225 proposee)

  Suite de 20261225090000, apres revue independante de la PR #223 :
  - I1 : la politique documents_lecture accepte site_id NULL ; le document
    d'un avoir etait sans site (facture_cbg_donnees prenait le site de la
    reconciliation de la piece ; creer_avoir n'en ecrit pas), donc lisible
    de tous les sites. Corrige par : site de la reconciliation de la facture
    d'origine pour un avoir (et site d'arrivee a defaut du depart) dans
    facture_cbg_donnees ; politique RESTRICTIVE documents.perimetre_site_facture
    (reference_type 'facture' : facture_site_permise) ; generer_document
    refuse une facture hors perimetre (source sans site comprise) ;
  - I2 : ouvrir_reconciliation refuse a un compte non global une
    reconciliation sans site ou d'un site hors perimetre ;
  - M1 : est_facture_client ne repond que pour une facture du perimetre
    (NULL sinon, comme une facture inexistante).
  Les corps reprennent la derniere definition (20261206140000 pour
  facture_cbg_donnees et generer_document, 20261201170000 pour
  ouvrir_reconciliation, 20261121120000 pour est_facture_client), seules
  les lignes commentees D-225 changent.

  Additive (CREATE OR REPLACE, DROP POLICY IF EXISTS), aucune donnee
  ecrite. Retour arriere : DROP POLICY perimetre_site_facture ON
  public.documents ; reprendre les quatre corps des migrations citees.
*/

CREATE OR REPLACE FUNCTION public.facture_cbg_donnees(p_facture uuid, p_sections jsonb, OUT o_corps jsonb, OUT o_site uuid, OUT o_etat text, OUT o_nb integer)
 RETURNS record
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  f public.factures; c public.contrats; r public.reconciliations;
  v_lignes jsonb; v_rot jsonb; v_tot_rot jsonb; v_origine text;
BEGIN
  SELECT * INTO f FROM public.factures WHERE id = p_facture;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Facture introuvable' USING ERRCODE = 'P0002';
  END IF;
  SELECT * INTO c FROM public.contrats WHERE id = f.contrat_id;
  IF f.reconciliation_id IS NOT NULL THEN
    SELECT * INTO r FROM public.reconciliations WHERE id = f.reconciliation_id;
  END IF;
  SELECT x.numero INTO v_origine FROM public.factures x WHERE x.id = f.facture_origine_id;
  -- D-225 : site du document = site de la reconciliation (depart, sinon
  -- arrivee) ; un avoir prend celui de la reconciliation de sa facture
  -- d'origine (creer_avoir n'ecrit pas de reconciliation_id).
  o_site := coalesce(r.site_depart_id, r.site_arrivee_id); o_etat := f.statut;
  IF f.type = 'avoir' THEN
    SELECT coalesce(ro.site_depart_id, ro.site_arrivee_id) INTO o_site
      FROM public.factures x JOIN public.reconciliations ro ON ro.id = x.reconciliation_id
     WHERE x.id = f.facture_origine_id;
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'libelle', l.libelle, 'quantite', l.quantite, 'unite', l.unite,
           'prix_unitaire', l.prix_unitaire, 'montant', l.montant,
           'origine', CASE WHEN f.type = 'avoir' THEN 'avoir'
                           WHEN l.calcul_clause_id IS NOT NULL THEN 'clause contractuelle'
                           WHEN f.reconciliation_id IS NOT NULL THEN 'reconciliation (rotations ci-dessous)'
                           ELSE 'saisie de la facture' END)
           ORDER BY l.ordre, l.id), '[]'::jsonb), count(*)::integer
    INTO v_lignes, o_nb
    FROM public.facture_lignes l WHERE l.facture_id = f.id;

  SELECT coalesce(jsonb_agg(x.j ORDER BY x.date_voyage, x.reference), '[]'::jsonb),
         jsonb_build_object(
           'rotations_facturees', count(*),
           'tonnage_rotations', sum(x.tonnage_base),
           'rotations_sans_ticket', count(*) FILTER (WHERE x.ticket IS NULL),
           'rotations_sans_releve_cbg', count(*) FILTER (WHERE x.releve IS NULL),
           'rotations_sans_km_valide', count(*) FILTER (WHERE x.km IS NULL))
    INTO v_rot, v_tot_rot
    FROM (
      SELECT rl.date_voyage, rl.reference, rl.tonnage_base, rl.ticket,
             rc.reference || ' / ligne ' || rcl.rang AS releve, d.validee_charge_km AS km,
             jsonb_build_object(
               'date', to_char(rl.date_voyage, 'DD/MM/YYYY'), 'voyage', rl.reference,
               'camion', v.registration, 'ticket', rl.ticket,
               'releve_cbg', rc.reference || ' / ligne ' || rcl.rang,
               'net_cbg', rl.net_cbg, 'tonnage_facture', rl.tonnage_base,
               'km_charge', d.validee_charge_km, 'fiche', rl.fiche) AS j
        FROM public.reconciliation_lignes rl
        LEFT JOIN public.vehicles v ON v.id = rl.vehicle_id
        LEFT JOIN public.releves_cbg_lignes rcl ON rcl.id = rl.releve_cbg_ligne_id
        LEFT JOIN public.releves_cbg rc ON rc.id = rcl.releve_id
        LEFT JOIN public.v_distances_voyage d ON d.trip_id = rl.trip_id
       WHERE f.reconciliation_id IS NOT NULL
         AND rl.reconciliation_id = f.reconciliation_id
         AND public.statut_ligne(rl.decision, rl.anomalies) = 'facturable') x;

  o_corps := jsonb_build_object(
    'entete', jsonb_build_array(
      jsonb_build_object('libelle', CASE WHEN f.type = 'avoir' THEN 'Avoir' ELSE 'Facture' END, 'valeur', f.numero),
      jsonb_build_object('libelle', 'Date d''emission', 'valeur', to_char(f.date_emission, 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Echeance', 'valeur', to_char(f.date_echeance, 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Client', 'valeur', c.contrepartie),
      jsonb_build_object('libelle', 'Contrat', 'valeur', c.reference),
      jsonb_build_object('libelle', 'Objet', 'valeur', f.objet),
      jsonb_build_object('libelle', 'Periode', 'valeur',
        to_char(f.periode_debut, 'DD/MM/YYYY') || ' au ' || to_char(f.periode_fin, 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Devise', 'valeur', f.devise),
      jsonb_build_object('libelle', 'Taux de taxe (%)', 'valeur', f.taux_taxe_pct),
      jsonb_build_object('libelle', 'Facture d''origine', 'valeur', v_origine),
      jsonb_build_object('libelle', 'Signee le', 'valeur', to_char(f.signee_le AT TIME ZONE 'UTC', 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Reconciliation', 'valeur', CASE WHEN r.id IS NOT NULL THEN
        to_char(r.periode_debut, 'DD/MM/YYYY') || ' au ' || to_char(r.periode_fin, 'DD/MM/YYYY')
        || ', base ' || r.base_tonnage END)),
    'tableaux', jsonb_build_array(
      jsonb_build_object('cle', 'lignes', 'titre', 'Lignes de la facture',
        'colonnes', public.document_colonnes(p_sections, 'lignes'), 'lignes', v_lignes))
      || CASE WHEN f.reconciliation_id IS NOT NULL THEN jsonb_build_array(
        jsonb_build_object('cle', 'rotations', 'titre', 'Rotations facturees (reconciliation cloturee)',
          'colonnes', public.document_colonnes(p_sections, 'rotations'), 'lignes', v_rot))
         ELSE '[]'::jsonb END,
    'totaux', jsonb_build_object(
      'montant_ht', f.montant_ht, 'montant_taxe', f.montant_taxe, 'montant_ttc', f.montant_ttc,
      'tonnage_facturable', r.tonnage_facturable) || v_tot_rot,
    'observations', f.motif,
    'notes', jsonb_build_array(
      'Facture emise (D-029) : numero definitif attribue a l''emission, signee par le directeur general ; une correction passe par un avoir.',
      'Lignes au tonnage : quantite = tonnage facturable fige a la cloture de la reconciliation, prix = tarif de la version du contrat en vigueur a la fin de la periode.',
      'Rotations : lignes facturables de la reconciliation, avec ticket CBG, ligne du releve officiel CBG rapprochee, net CBG et kilometres en charge valides (sans valeur si absents).'),
    'sources', jsonb_build_array('factures, facture_lignes (D-029)', 'contrats', 'reconciliations, reconciliation_lignes',
      'releves_cbg, releves_cbg_lignes (D-081)', 'v_distances_voyage (D-043)'));
END;
$function$;

CREATE OR REPLACE FUNCTION public.generer_document(p_modele text, p_fiche uuid DEFAULT NULL::uuid, p_objet_type text DEFAULT NULL::text, p_objet_id uuid DEFAULT NULL::uuid, p_motif text DEFAULT NULL::text, p_vierge boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  m public.documents_modeles;
  r record;
  v_type text; v_objet uuid; v_hash text; v_existant text;
BEGIN
  IF coalesce(p_vierge, false) THEN
    RAISE EXCEPTION 'Une fiche vierge n''est pas un document : imprimer la fiche numerotee du cycle (creer_fiche puis enregistrer_impression_fiches) ; gabarit de secours non numerote : tracer_impression_vierge'
      USING ERRCODE = '22023';
  END IF;
  SELECT * INTO m FROM public.documents_modeles WHERE code = p_modele AND actif ORDER BY version DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Modele documentaire inconnu' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.has_module_write(m.module) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur le module % requis pour generer ce document', m.module USING ERRCODE = '42501';
  END IF;
  IF m.periodique THEN
    RAISE EXCEPTION 'Le document % porte sur une periode : utiliser generer_document_periode', m.code USING ERRCODE = '22023';
  END IF;

  IF p_fiche IS NOT NULL THEN
    IF m.type_fiche IS NULL THEN
      RAISE EXCEPTION 'Le modele % ne se genere pas depuis une fiche', m.code USING ERRCODE = '22023';
    END IF;
    v_type := NULL; v_objet := NULL;
  ELSIF p_objet_type IS NOT NULL AND p_objet_id IS NOT NULL THEN
    IF m.objet_type IS NULL OR m.objet_type <> p_objet_type THEN
      RAISE EXCEPTION 'Le modele % ne se genere pas depuis un objet de type %', m.code, p_objet_type USING ERRCODE = '22023';
    END IF;
    v_type := p_objet_type; v_objet := p_objet_id;
  ELSE
    RAISE EXCEPTION 'Document sans source : indiquer la fiche ou l''objet du module (fiche vierge : fiche numerotee du cycle, enregistrer_impression_fiches)'
      USING ERRCODE = '22023';
  END IF;

  -- D-175 : un seul document actif par objet pour les documents officiels du lot.
  IF v_objet IS NOT NULL AND m.jeu_donnees IN ('facture_cbg', 'pv_inventaire', 'bon_commande_officiel', 'ordre_paiement') THEN
    SELECT x.document_number || ' (' || x.statut || ')' INTO v_existant FROM public.documents x
     WHERE x.modele_code = m.code AND x.reference_type = v_type AND x.reference_id = v_objet
       AND x.statut NOT IN ('annule', 'remplace')
     ORDER BY x.genere_le DESC LIMIT 1;
    IF FOUND THEN
      RAISE EXCEPTION 'Document % deja emis pour cet objet : % ; le renvoyer en correction puis corriger_document, ou l''annuler', m.code, v_existant
        USING ERRCODE = '23505';
    END IF;
  END IF;

  SELECT * INTO r FROM public.document_donnees(m.code, m.version, p_fiche, v_type, v_objet, NULL, NULL, NULL);
  IF r.o_site IS NOT NULL AND NOT public.site_permis(r.o_site) THEN
    RAISE EXCEPTION 'Source hors de votre perimetre de site' USING ERRCODE = '42501';
  END IF;
  -- D-225 : une facture ou un avoir sans site rattache ne se documente que
  -- par un profil global (meme message : l'existence n'est pas revelee).
  IF r.o_source = 'facture' AND NOT public.facture_site_permise(v_objet) THEN
    RAISE EXCEPTION 'Source hors de votre perimetre de site' USING ERRCODE = '42501';
  END IF;
  IF r.o_source = 'fiche' AND NOT public.has_module_view(public.fiche_module(m.type_fiche)) THEN
    RAISE EXCEPTION 'Droit de lecture sur le module de la fiche requis' USING ERRCODE = '42501';
  END IF;
  PERFORM public.document_verifier_etat_source(m.code, m.version, r.o_source, r.o_etat);

  v_hash := public.document_hash(r.o_donnees);
  SELECT x.document_number INTO v_existant FROM public.documents x
   WHERE x.modele_code = m.code AND x.hash_contenu = v_hash AND x.statut NOT IN ('annule', 'remplace')
   LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'Document identique deja emis (%) : reimprimer_document pour une copie, corriger_document pour une nouvelle version', v_existant
      USING ERRCODE = '23505';
  END IF;

  RETURN public.document_emettre(m.code, m.version, r.o_donnees, r.o_site, p_fiche, v_type, v_objet,
    NULL, NULL, p_motif);
END;
$function$;

CREATE OR REPLACE FUNCTION public.ouvrir_reconciliation(p_contrat_id uuid, p_debut date, p_fin date, p_base text, p_tolerance numeric, p_site_depart uuid DEFAULT NULL::uuid, p_site_arrivee uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  c public.contrats;
  v_id uuid;
BEGIN
  IF NOT public.has_module_write('invoices') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la facturation requis' USING ERRCODE = '42501';
  END IF;
  -- D-225 : un compte non global ouvre une reconciliation d'au moins un
  -- site, et seulement de sites de son perimetre (sinon il ne la verrait pas,
  -- ou ouvrirait celle d'un autre site).
  IF NOT public.site_permis(NULL) THEN
    IF p_site_depart IS NULL AND p_site_arrivee IS NULL THEN
      RAISE EXCEPTION 'Compte rattache a un site : site de depart ou d''arrivee requis' USING ERRCODE = '42501';
    END IF;
    IF (p_site_depart IS NOT NULL AND NOT public.site_permis(p_site_depart))
       OR (p_site_arrivee IS NOT NULL AND NOT public.site_permis(p_site_arrivee)) THEN
      RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
  END IF;
  SELECT * INTO c FROM public.contrats WHERE id = p_contrat_id;
  IF NOT FOUND OR c.nature <> 'client' THEN
    RAISE EXCEPTION 'Contrat client introuvable' USING ERRCODE = '22023';
  END IF;
  IF p_base IS NULL OR p_tolerance IS NULL THEN
    RAISE EXCEPTION 'Base de tonnage et tolerance d''ecart requises' USING ERRCODE = '22023';
  END IF;
  IF p_base = 'accepte' THEN
    RAISE EXCEPTION 'Base « accepte » retiree (D-148) : l''acceptation decoule de la decision de rapprochement ; choisir la base « recu » (net CBG, D-151)'
      USING ERRCODE = '22023';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('sigtb.reconciliation.' || p_contrat_id::text));
  IF EXISTS (SELECT 1 FROM public.reconciliations r WHERE r.contrat_id = p_contrat_id
             AND daterange(r.periode_debut, r.periode_fin, '[]') && daterange(p_debut, p_fin, '[]')
             AND (r.site_depart_id IS NULL OR p_site_depart IS NULL OR r.site_depart_id = p_site_depart)
             AND (r.site_arrivee_id IS NULL OR p_site_arrivee IS NULL OR r.site_arrivee_id = p_site_arrivee)) THEN
    RAISE EXCEPTION 'Une reconciliation couvre deja tout ou partie de cette periode et de ces sites pour ce contrat' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.reconciliations (contrat_id, periode_debut, periode_fin, base_tonnage, tolerance_ecart_pct,
    site_depart_id, site_arrivee_id, ouverte_par)
  VALUES (p_contrat_id, p_debut, p_fin, p_base, p_tolerance, p_site_depart, p_site_arrivee, auth.uid())
  RETURNING id INTO v_id;
  PERFORM public.actualiser_reconciliation(v_id);
  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.est_facture_client(p_facture uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT CASE WHEN public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin()
              THEN (SELECT c.nature = 'client' FROM public.factures f JOIN public.contrats c ON c.id = f.contrat_id WHERE f.id = p_facture AND public.facture_site_permise(f.id))
         END;
$function$;

DROP POLICY IF EXISTS perimetre_site_facture ON public.documents;
CREATE POLICY perimetre_site_facture ON public.documents AS RESTRICTIVE FOR SELECT TO authenticated
  USING (reference_type IS DISTINCT FROM 'facture' OR public.facture_site_permise(reference_id));

-- Droits d'execution : inchanges (CREATE OR REPLACE conserve les privileges).
