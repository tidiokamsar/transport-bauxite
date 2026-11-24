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
  Deuxieme contre-revue :
  - N1 : l'etat contradictoire Neemba (ETAT-NEEMBA) lit toutes les factures
    Neemba du contrat : generer_document_periode l'exige d'un profil global,
    meme pour un site ; document_perimetre_finance le reserve aux profils
    globaux quel que soit son site (documents deja generes compris) ;
    corriger_document applique la meme regle de lecture ;
  - N2 : couts_engin (et par lui ratios_couts_engin et le cout par tonne du
    tableau de bord) : factures fournisseur lisibles seulement d'un compte
    sans site ; sinon cout « non calculable » avec motif, jamais 0.
  Contre-revue :
  - factures Neemba sans site (fait metier, PR #225 : camions communs a
    tous les sites) : tableau_de_bord_indicateurs ne calcule les
    indicateurs Neemba que pour un profil global sans filtre de site ;
    sinon valeur NULL et motif explicite (jamais 0, jamais un filtre par
    vehicles.site_id) ;
  - B1 : document_permis (pieces jointes, stockage, contenu PDF) applique
    la meme regle que la lecture des documents (document_perimetre_finance) ;
  - I-a : generer_document controle le perimetre d'une facture ou d'un bon a
    payer des que la source est connue, avant le controle « deja emis » et
    avant la lecture des donnees : un seul message, 42501, pour une piece
    d'un autre site, sans site ou inexistante ;
  - I-b : pour les documents financiers (FACT-CBG, ETAT-NEEMBA,
    ORDRE-PAIE), le site NULL est reserve aux profils globaux (lecture et
    document_permis). Le bon a payer d'une facture Neemba reste sans site :
    les camions servent tous les sites (fait metier, PR #225), aucun site
    fiable ne se deduit de vehicles.site_id ; il est donc reserve aux
    profils globaux, comme la facture Neemba.
  Les corps reprennent la derniere definition (20261206140000 pour
  facture_cbg_donnees et generer_document, 20261201170000 pour ouvrir_reconciliation, 20261121120000 pour
  est_facture_client, 20261129090000 pour document_permis), seules les
  lignes commentees D-225 changent.

  Additive (CREATE OR REPLACE, DROP POLICY IF EXISTS), aucune donnee
  ecrite. Retour arriere : DROP POLICY perimetre_site_finance ON
  public.documents ; DROP FUNCTION document_perimetre_finance ; reprendre
  les neuf corps des migrations citees (tableau_de_bord_indicateurs : 20261224090000 ; generer_document_periode : 20261206140000 ; corriger_document : 20261130090000 ; couts_engin : 20261213100000).
*/

-- D-225 : regle de perimetre des documents financiers, commune a la lecture
-- (politique perimetre_site_finance) et a document_permis (pieces jointes,
-- stockage, contenu PDF). Document d'une facture ou d'un avoir : facture du
-- perimetre ; document financier sans site : profils globaux seulement.
CREATE OR REPLACE FUNCTION public.document_perimetre_finance(
  p_reference_type text, p_reference_id uuid, p_modele text, p_site uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT (p_reference_type IS DISTINCT FROM 'facture' OR public.facture_site_permise(p_reference_id))
     AND (p_site IS NOT NULL
          OR coalesce(p_modele, '') NOT IN ('FACT-CBG', 'ETAT-NEEMBA', 'ORDRE-PAIE')
          OR public.site_permis(NULL))
     -- Etat contradictoire Neemba : il lit toutes les factures Neemba du
     -- contrat (camions communs a tous les sites) ; reserve aux profils
     -- globaux quel que soit son site, documents deja generes compris.
     AND (coalesce(p_modele, '') <> 'ETAT-NEEMBA' OR public.site_permis(NULL));
$fn$;
REVOKE EXECUTE ON FUNCTION public.document_perimetre_finance(text, uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.document_perimetre_finance(text, uuid, text, uuid) TO authenticated, service_role;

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

  -- D-225 : perimetre de la piece des que la source est connue, avant le
  -- controle « deja emis » et la lecture des donnees : un seul refus pour
  -- une piece d'un autre site, sans site ou inexistante (aucun numero de
  -- document, aucun etat revele).
  IF v_type = 'facture' AND NOT public.facture_site_permise(v_objet) THEN
    RAISE EXCEPTION 'Source hors de votre perimetre de site' USING ERRCODE = '42501';
  END IF;
  IF v_type = 'paiement_fournisseur' AND NOT (public.site_permis(NULL) OR coalesce((
       SELECT public.paiement_fournisseur_site_permis(pf.facture_fournisseur_id, pf.purchase_order_id)
         FROM public.paiements_fournisseur pf WHERE pf.id = v_objet), false)) THEN
    RAISE EXCEPTION 'Source hors de votre perimetre de site' USING ERRCODE = '42501';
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


CREATE OR REPLACE FUNCTION public.document_permis(p_document uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.documents d
     WHERE d.id = p_document
       AND (public.has_module_view(d.module) OR public.is_admin())
       AND (d.site_id IS NULL OR public.site_permis(d.site_id))
       -- D-225 : meme regle que la lecture des documents financiers.
       AND public.document_perimetre_finance(d.reference_type, d.reference_id, d.modele_code, d.site_id));
$function$;

-- D-225 : indicateurs Neemba du tableau de bord (factures Neemba sans site).
CREATE OR REPLACE FUNCTION public.tableau_de_bord_indicateurs(p_debut date, p_fin date, p_site uuid DEFAULT NULL::uuid, p_vehicule uuid DEFAULT NULL::uuid)
 RETURNS TABLE(domaine text, code text, libelle text, valeur numeric, unite text, source text, fiabilite text, detail text, periode_debut date, periode_fin date, calcule_le timestamp with time zone, nature text, verite text)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
DECLARE
  v_adm boolean := public.is_admin();
  -- Perimetre global (profil sans site ni affectation) : site_permis(NULL)
  -- n'est vrai que pour ce cas (20261121140000_organisation.sql).
  v_global boolean := coalesce(public.site_permis(NULL), false);
  v_site_ok boolean;
  v_trips boolean; v_fact boolean; v_contrats boolean; v_couts boolean;
  v_n integer; v_ret integer; v_prov integer; v_exclus integer; v_sans integer; v_k integer;
  v_t_ret numeric; v_t_prov numeric; v_lisible boolean; v_sans_cout integer;
  c_masque constant text := 'Non visible avec vos droits de lecture';
  c_engin constant text := 'Filtre engin sans objet pour cet indicateur';
  c_hors constant text := 'Site hors de votre périmètre de lecture';
  r record;
BEGIN
  IF p_debut IS NULL OR p_fin IS NULL OR p_fin < p_debut THEN
    RAISE EXCEPTION 'Periode invalide' USING ERRCODE = '22023';
  END IF;
  IF p_fin - p_debut > 366 THEN RAISE EXCEPTION 'Periode limitee a un an' USING ERRCODE = '22023'; END IF;
  v_trips := v_adm OR public.has_module_view('trips');
  v_fact := v_adm OR public.has_module_view('invoices') OR public.has_module_view('contracts');
  v_contrats := v_adm OR public.has_module_view('contracts');
  v_couts := v_adm OR public.has_module_view('reports');
  v_site_ok := p_site IS NULL OR coalesce(public.site_permis(p_site), false);

  -- 1. Indicateurs de reference (D-057, D-068, D-192), niveau de verite ajoute.
  RETURN QUERY
  SELECT i.domaine, i.code, i.libelle, i.valeur, i.unite, i.source, i.fiabilite, i.detail,
         i.periode_debut, i.periode_fin, i.calcule_le, coalesce(i.nature, 'periode'),
         CASE WHEN i.valeur IS NULL THEN 'absent'
              WHEN i.code IN ('tonnes_livrees', 'tonnes_acceptees', 'realisation', 'litres_par_tonne') THEN 'provisoire'
              WHEN i.code = 'litres_distribues' THEN 'valide'
              ELSE 'calcule' END
    FROM public.indicateurs_pilotage(p_debut, p_fin, p_site, NULL, p_vehicule, NULL) i;

  periode_debut := p_debut; periode_fin := p_fin; calcule_le := now(); nature := 'periode';

  -- 2. J1 : tonnage retenu et provisoire, disjoints (D-149, D-192).
  domaine := 'Production';
  SELECT count(*)::integer,
         count(*) FILTER (WHERE v.tonnes_retenues IS NOT NULL)::integer,
         count(*) FILTER (WHERE v.tonnes_retenues IS NULL AND v.tonnes_provisoires IS NOT NULL)::integer,
         count(*) FILTER (WHERE v.statut_ligne = 'exclue')::integer,
         count(*) FILTER (WHERE v.source_tonnage = 'sans poids')::integer,
         sum(v.tonnes_retenues), sum(v.tonnes_provisoires) FILTER (WHERE v.tonnes_retenues IS NULL),
         bool_and(v.retenu_lisible)
    INTO v_n, v_ret, v_prov, v_exclus, v_sans, v_t_ret, v_t_prov, v_lisible
    FROM public.v_tonnage_voyages v
   WHERE v.jour BETWEEN p_debut AND p_fin AND (p_site IS NULL OR v.departure_site_id = p_site)
     AND (p_vehicule IS NULL OR v.vehicle_id = p_vehicule);
  -- Rapprochement lisible : colonne retenu_lisible de la vue (RLS des
  -- reconciliations) ; sans ligne, droit du lecteur.
  v_lisible := v_fact AND coalesce(v_lisible, true);

  code := 'tonnes_retenues'; libelle := 'Tonnes retenues (rapprochement)'; unite := 't';
  source := 'v_tonnage_voyages : lignes de réconciliation facturables (D-192)';
  IF NOT v_site_ok THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_hors; verite := 'absent';
  ELSIF NOT v_trips OR NOT v_lisible THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; verite := 'absent';
  ELSIF v_ret = 0 THEN
    valeur := NULL; fiabilite := 'sans_donnees'; verite := 'absent';
    detail := CASE WHEN v_n = 0 THEN 'Aucun voyage livré sur la période'
                   ELSE v_n || ' voyage(s) livré(s), aucun retenu par une réconciliation' END;
  ELSE
    valeur := round(v_t_ret, 2); verite := 'valide';
    fiabilite := CASE WHEN v_prov > 0 OR v_sans > 0 THEN 'partielle' ELSE 'mesure' END;
    detail := nullif(concat_ws(' ; ',
      v_ret || ' voyage(s) retenu(s)',
      CASE WHEN v_prov > 0 THEN v_prov || ' voyage(s) encore provisoire(s), non comptés' END,
      CASE WHEN v_sans > 0 THEN v_sans || ' voyage(s) sans poids' END,
      CASE WHEN v_exclus > 0 THEN v_exclus || ' voyage(s) exclu(s)' END), '');
  END IF;
  RETURN NEXT;

  code := 'tonnes_provisoires'; libelle := 'Tonnes provisoires (non rapprochées)'; unite := 't';
  source := 'v_tonnage_voyages : relevé CBG rapproché, ticket CBG, pesée d''arrivée ou relevé KOGON, non encore retenus (D-192)';
  IF NOT v_lisible THEN
    -- Sans lecture du rapprochement, rien ne peut etre dit provisoire ou
    -- retenu : tonnage livre, nomme comme tel.
    libelle := 'Tonnage livré (réconciliation non lisible avec vos droits)';
  END IF;
  IF NOT v_site_ok THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_hors; verite := 'absent';
  ELSIF NOT v_trips THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; verite := 'absent';
  ELSIF v_prov = 0 THEN
    valeur := NULL; fiabilite := 'sans_donnees'; verite := 'absent';
    detail := CASE WHEN v_n = 0 THEN 'Aucun voyage livré sur la période' ELSE 'Aucun voyage au tonnage provisoire' END;
  ELSE
    valeur := round(v_t_prov, 2); verite := 'provisoire'; fiabilite := 'mesure';
    detail := CASE WHEN v_lisible THEN v_prov || ' voyage(s) ; jamais additionné au retenu'
                   ELSE v_prov || ' voyage(s) ; part retenue non lisible avec vos droits' END;
  END IF;
  RETURN NEXT;

  code := 'part_retenue'; libelle := 'Part des voyages livrés retenus'; unite := '%';
  source := 'voyages retenus / voyages livrés non exclus (v_tonnage_voyages)';
  IF NOT v_site_ok THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_hors; verite := 'absent';
  ELSIF NOT v_trips OR NOT v_lisible THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; verite := 'absent';
  ELSIF v_n - v_exclus <= 0 THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := 'Aucun voyage livré sur la période'; verite := 'absent';
  ELSE
    valeur := round(100.0 * v_ret / (v_n - v_exclus), 1); fiabilite := 'mesure'; verite := 'calcule';
    detail := v_ret || ' sur ' || (v_n - v_exclus) || ' voyage(s)';
  END IF;
  RETURN NEXT;

  domaine := 'Opérations'; code := 'rotations_terminees'; libelle := 'Rotations terminées'; unite := 'rotations';
  source := 'trips.etat (livré, accepté, clôturé) et date prévue';
  IF NOT v_site_ok THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_hors; verite := 'absent';
  ELSIF NOT v_trips THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; verite := 'absent';
  ELSE
    SELECT count(*)::numeric INTO valeur FROM public.trips t
     WHERE t.planned_date BETWEEN p_debut AND p_fin AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED')
       AND (p_site IS NULL OR t.departure_site_id = p_site)
       AND (p_vehicule IS NULL OR t.vehicle_id = p_vehicule);
    IF valeur = 0 THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := 'Aucune rotation terminée sur la période'; verite := 'absent';
    ELSE fiabilite := 'mesure'; detail := NULL; verite := 'calcule'; END IF;
  END IF;
  RETURN NEXT;

  code := 'temps_cycle'; libelle := 'Temps de cycle moyen'; unite := 'min';
  source := 'indicateurs_cycles (temps_cycle, dimension globale ; D-162)';
  IF NOT v_site_ok THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_hors; verite := 'absent';
  ELSIF NOT v_trips THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; verite := 'absent';
  ELSIF p_vehicule IS NOT NULL THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_engin; verite := 'absent';
  ELSE
    valeur := NULL; fiabilite := 'sans_donnees'; verite := 'absent'; detail := 'Aucune rotation au cycle mesurable sur la période';
    FOR r IN SELECT x.moyenne, x.rotations, x.couvertes, x.fiabilite_pct
               FROM public.indicateurs_cycles(p_debut, p_fin, 'global', p_site) x
              WHERE x.indicateur = 'temps_cycle' LIMIT 1 LOOP
      IF r.moyenne IS NOT NULL AND coalesce(r.couvertes, 0) > 0 THEN
        valeur := round(r.moyenne, 1); verite := 'calcule';
        fiabilite := CASE WHEN r.fiabilite_pct < 100 THEN 'partielle' ELSE 'mesure' END;
        detail := r.couvertes || ' rotation(s) mesurée(s) sur ' || coalesce(r.rotations, 0);
      END IF;
    END LOOP;
  END IF;
  RETURN NEXT;

  domaine := 'Tickets CBG'; code := 'ecarts_releve_ouverts'; libelle := 'Écarts du relevé CBG non décidés'; unite := 'écarts';
  source := 'ecarts_releve_cbg (relevés non annulés chevauchant la période, hors concordants)';
  IF NOT v_site_ok THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_hors; verite := 'absent';
  ELSIF NOT v_trips THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; verite := 'absent';
  ELSIF p_vehicule IS NOT NULL THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_engin; verite := 'absent';
  ELSE
    SELECT count(*) FILTER (WHERE e.decision IS NULL AND e.nature <> 'concordant')::numeric, count(DISTINCT rc.id)::integer
      INTO valeur, v_k
      FROM public.releves_cbg rc LEFT JOIN public.ecarts_releve_cbg e ON e.releve_id = rc.id
     WHERE rc.annule_le IS NULL AND rc.periode_debut <= p_fin AND rc.periode_fin >= p_debut
       AND (p_site IS NULL OR rc.site_id = p_site);
    IF v_k = 0 THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := 'Aucun relevé CBG importé pour la période'; verite := 'absent';
    ELSE fiabilite := 'mesure'; detail := v_k || ' relevé(s) importé(s)'; verite := 'calcule'; END IF;
  END IF;
  RETURN NEXT;

  -- Facturation CBG et encaissements : par devise, jamais additionnes.
  -- Brut (factures emises), avoirs emis (montants negatifs, creer_avoir) et
  -- net = brut + avoirs, par date d'emission.
  domaine := 'Facturation';
  source := 'factures et avoirs émis, date d''émission ; site par la réconciliation (celle de la facture d''origine pour un avoir) ; une facture dont la réconciliation couvre deux sites compte pour chacun';
  IF NOT v_fact OR NOT v_site_ok OR p_vehicule IS NOT NULL THEN
    valeur := NULL; unite := NULL; fiabilite := 'sans_donnees'; verite := 'absent';
    detail := CASE WHEN NOT v_fact THEN c_masque WHEN NOT v_site_ok THEN c_hors ELSE c_engin END;
    code := 'factures_emises'; libelle := 'Factures CBG émises (TTC)'; RETURN NEXT;
    code := 'facturation_nette'; libelle := 'Facturation CBG nette (TTC, après avoirs)'; RETURN NEXT;
  ELSE
    v_k := 0;
    FOR r IN
      SELECT f.devise,
             sum(f.montant_ttc) FILTER (WHERE f.type = 'facture') AS brut,
             count(*) FILTER (WHERE f.type = 'facture')::integer AS n,
             sum(f.montant_ttc) FILTER (WHERE f.type = 'avoir') AS avoirs,
             count(*) FILTER (WHERE f.type = 'avoir')::integer AS na
        FROM public.factures f
        LEFT JOIN public.factures o ON o.id = f.facture_origine_id
        LEFT JOIN public.reconciliations rc ON rc.id = coalesce(f.reconciliation_id, o.reconciliation_id)
       WHERE f.type IN ('facture', 'avoir') AND f.statut = 'emise' AND f.date_emission BETWEEN p_debut AND p_fin
         AND CASE WHEN p_site IS NOT NULL THEN rc.site_depart_id = p_site OR rc.site_arrivee_id = p_site
                  ELSE v_global OR coalesce(public.site_permis(rc.site_depart_id), false) OR coalesce(public.site_permis(rc.site_arrivee_id), false) END
       GROUP BY f.devise ORDER BY f.devise
    LOOP
      v_k := v_k + 1;
      unite := r.devise; fiabilite := 'mesure'; verite := 'officiel';
      code := 'factures_emises_' || lower(r.devise); libelle := 'Factures CBG émises (TTC, ' || r.devise || ')';
      valeur := round(coalesce(r.brut, 0), 2);
      detail := r.n || ' facture(s) émise(s), montant brut avant avoirs';
      RETURN NEXT;
      code := 'facturation_nette_' || lower(r.devise); libelle := 'Facturation CBG nette (TTC, ' || r.devise || ', après avoirs)';
      valeur := round(coalesce(r.brut, 0) + coalesce(r.avoirs, 0), 2);
      detail := 'dont avoirs émis : ' || to_char(round(coalesce(r.avoirs, 0), 2), 'FM999999999999990.00') || ' ' || r.devise || ' (' || r.na || ' avoir(s))';
      RETURN NEXT;
    END LOOP;
    IF v_k = 0 THEN
      valeur := NULL; unite := NULL; fiabilite := 'sans_donnees'; verite := 'absent';
      detail := 'Aucune facture ni aucun avoir émis sur la période';
      code := 'factures_emises'; libelle := 'Factures CBG émises (TTC)'; RETURN NEXT;
      code := 'facturation_nette'; libelle := 'Facturation CBG nette (TTC, après avoirs)'; RETURN NEXT;
    END IF;
  END IF;

  source := 'encaissements (date d''encaissement) des factures émises ; site par la réconciliation ; une facture dont la réconciliation couvre deux sites compte pour chacun';
  IF NOT v_fact OR NOT v_site_ok OR p_vehicule IS NOT NULL THEN
    code := 'encaissements'; libelle := 'Encaissements'; valeur := NULL; unite := NULL; fiabilite := 'sans_donnees'; verite := 'absent';
    detail := CASE WHEN NOT v_fact THEN c_masque WHEN NOT v_site_ok THEN c_hors ELSE c_engin END;
    RETURN NEXT;
  ELSE
    v_k := 0;
    FOR r IN
      SELECT f.devise, sum(e.montant) AS montant, count(*)::integer AS n
        FROM public.encaissements e
        JOIN public.factures f ON f.id = e.facture_id
        LEFT JOIN public.reconciliations rc ON rc.id = f.reconciliation_id
       WHERE e.date_encaissement BETWEEN p_debut AND p_fin
         AND CASE WHEN p_site IS NOT NULL THEN rc.site_depart_id = p_site OR rc.site_arrivee_id = p_site
                  ELSE v_global OR coalesce(public.site_permis(rc.site_depart_id), false) OR coalesce(public.site_permis(rc.site_arrivee_id), false) END
       GROUP BY f.devise ORDER BY f.devise
    LOOP
      v_k := v_k + 1;
      code := 'encaissements_' || lower(r.devise); libelle := 'Encaissements (' || r.devise || ')';
      valeur := round(r.montant, 2); unite := r.devise; fiabilite := 'mesure'; verite := 'calcule';
      detail := r.n || ' encaissement(s) saisi(s)';
      RETURN NEXT;
    END LOOP;
    IF v_k = 0 THEN
      code := 'encaissements'; libelle := 'Encaissements'; valeur := NULL; unite := NULL;
      fiabilite := 'sans_donnees'; verite := 'absent'; detail := 'Aucun encaissement saisi sur la période';
      RETURN NEXT;
    END IF;
  END IF;

  -- Creances a l'heure du calcul (toutes dates d'emission du perimetre).
  nature := 'instantane';
  source := 'factures émises : TTC + avoirs émis (négatifs) - encaissements, comme v_creances ; échéance dépassée à la date du jour ; une facture dont la réconciliation couvre deux sites compte pour chacun';
  IF NOT v_fact OR NOT v_site_ok OR p_vehicule IS NOT NULL THEN
    code := 'factures_en_retard'; libelle := 'Factures CBG en retard de paiement'; valeur := NULL; unite := 'factures';
    fiabilite := 'sans_donnees'; verite := 'absent';
    detail := CASE WHEN NOT v_fact THEN c_masque WHEN NOT v_site_ok THEN c_hors ELSE c_engin END;
    RETURN NEXT;
    code := 'creances_ouvertes'; libelle := 'Créances clients ouvertes'; unite := NULL; RETURN NEXT;
  ELSE
    code := 'factures_en_retard'; libelle := 'Factures CBG en retard de paiement'; unite := 'factures';
    SELECT count(*) FILTER (WHERE c.en_retard)::numeric INTO valeur FROM public.tdb_creances_ouvertes(p_site) c;
    fiabilite := 'mesure'; verite := 'calcule'; detail := 'Une facture sans échéance saisie n''est jamais comptée en retard';
    RETURN NEXT;

    v_k := 0;
    FOR r IN SELECT c.devise, sum(c.solde) AS solde, count(*)::integer AS n FROM public.tdb_creances_ouvertes(p_site) c GROUP BY c.devise ORDER BY c.devise LOOP
      v_k := v_k + 1;
      code := 'creances_ouvertes_' || lower(r.devise); libelle := 'Créances clients ouvertes (' || r.devise || ')';
      valeur := round(r.solde, 2); unite := r.devise; fiabilite := 'mesure'; verite := 'calcule';
      detail := r.n || ' facture(s) non soldée(s)';
      RETURN NEXT;
    END LOOP;
    IF v_k = 0 THEN
      code := 'creances_ouvertes'; libelle := 'Créances clients ouvertes'; valeur := NULL; unite := NULL;
      fiabilite := 'sans_donnees'; verite := 'absent'; detail := 'Aucune facture émise non soldée';
      RETURN NEXT;
    END IF;
  END IF;

  -- 3. J2 : controle des factures Neemba (D-032, D-033). Une facture compte
  -- par ses lignes rattachees a un engin du perimetre ; une ligne sans engin
  -- ne compte que pour un lecteur global sans filtre.
  domaine := 'Neemba';
  code := 'factures_neemba_a_controler'; libelle := 'Factures Neemba à contrôler'; unite := 'factures'; nature := 'instantane';
  source := 'factures_fournisseur au statut saisie (à l''heure du calcul)';
  -- D-225 : factures Neemba sans site (camions communs a tous les sites) :
  -- indicateurs calcules pour un profil global sans filtre de site, sinon
  -- motif explicite, jamais 0.
  IF NOT v_contrats OR NOT v_site_ok OR NOT v_global OR p_site IS NOT NULL THEN
    valeur := NULL; fiabilite := 'sans_donnees'; verite := 'absent';
    detail := CASE WHEN NOT v_contrats THEN c_masque WHEN NOT v_site_ok THEN c_hors
                   WHEN NOT v_global THEN 'Factures Neemba réservées aux comptes sans site (camions communs à tous les sites)'
                   ELSE 'Factures Neemba non rattachées à un site (camions communs à tous les sites)' END;
  ELSE
    SELECT count(*)::numeric INTO valeur FROM public.factures_fournisseur ff
     WHERE ff.statut = 'saisie'
       AND ((v_global AND p_site IS NULL AND p_vehicule IS NULL)
            OR EXISTS (SELECT 1 FROM public.factures_fournisseur_lignes l JOIN public.vehicles ve ON ve.id = l.vehicle_id
                        WHERE l.facture_id = ff.id AND (p_site IS NULL OR ve.site_id = p_site)
                          AND (p_vehicule IS NULL OR ve.id = p_vehicule)));
    fiabilite := 'mesure'; verite := 'calcule'; detail := NULL;
  END IF;
  RETURN NEXT;

  nature := 'periode';
  source := 'factures_fournisseur contrôlées dont la période est comprise dans la période demandée : somme des écarts de ligne (facturé - attendu)';
  IF NOT v_contrats OR NOT v_site_ok OR NOT v_global OR p_site IS NOT NULL THEN
    code := 'ecart_neemba'; libelle := 'Écart des factures Neemba contrôlées'; valeur := NULL; unite := NULL;
    fiabilite := 'sans_donnees'; verite := 'absent';
    detail := CASE WHEN NOT v_contrats THEN c_masque WHEN NOT v_site_ok THEN c_hors
                   WHEN NOT v_global THEN 'Factures Neemba réservées aux comptes sans site (camions communs à tous les sites)'
                   ELSE 'Factures Neemba non rattachées à un site (camions communs à tous les sites)' END;
    RETURN NEXT;
  ELSE
    v_k := 0;
    FOR r IN
      SELECT ff.devise, sum(l.ecart) AS ecart, count(DISTINCT ff.id)::integer AS n,
             count(*) FILTER (WHERE l.ecart IS NULL)::integer AS lignes_sans_ecart
        FROM public.factures_fournisseur ff
        JOIN public.factures_fournisseur_lignes l ON l.facture_id = ff.id
        LEFT JOIN public.vehicles ve ON ve.id = l.vehicle_id
       WHERE ff.statut IN ('controlee', 'notifiee', 'regularisee', 'conforme')
         AND ff.periode_debut >= p_debut AND ff.periode_fin <= p_fin
         AND CASE WHEN v_global AND p_site IS NULL AND p_vehicule IS NULL THEN true
                  ELSE ve.id IS NOT NULL AND (p_site IS NULL OR ve.site_id = p_site) AND (p_vehicule IS NULL OR ve.id = p_vehicule) END
       GROUP BY ff.devise ORDER BY ff.devise
    LOOP
      v_k := v_k + 1;
      code := 'ecart_neemba_' || lower(r.devise); libelle := 'Écart des factures Neemba contrôlées (' || r.devise || ')';
      valeur := round(r.ecart, 2); unite := r.devise; verite := CASE WHEN r.ecart IS NULL THEN 'absent' ELSE 'calcule' END;
      fiabilite := CASE WHEN r.ecart IS NULL THEN 'sans_donnees' WHEN r.lignes_sans_ecart > 0 THEN 'partielle' ELSE 'mesure' END;
      detail := concat_ws(' ; ', r.n || ' facture(s) contrôlée(s)',
        CASE WHEN r.lignes_sans_ecart > 0 THEN r.lignes_sans_ecart || ' ligne(s) sans écart calculé' END,
        CASE WHEN NOT (v_global AND p_site IS NULL AND p_vehicule IS NULL) THEN 'lignes de l''engin filtré seulement' END);
      RETURN NEXT;
    END LOOP;
    IF v_k = 0 THEN
      code := 'ecart_neemba'; libelle := 'Écart des factures Neemba contrôlées'; valeur := NULL; unite := NULL;
      fiabilite := 'sans_donnees'; verite := 'absent';
      detail := 'Aucune facture Neemba contrôlée dont la période est comprise dans la période demandée';
      RETURN NEXT;
    END IF;
  END IF;

  -- Cout par tonne (D-197) : sur les engins dont le total reel et le tonnage
  -- retenu sont mesures ; les autres sont comptes, jamais estimes.
  domaine := 'Coûts';
  source := 'ratios_couts_engin : total réel / tonnes retenues, engins chiffrés seulement (D-197) ; engins sans coût mesuré comptés non chiffrés';
  IF NOT v_couts OR NOT v_site_ok THEN
    code := 'cout_par_tonne'; libelle := 'Coût par tonne'; valeur := NULL; unite := NULL;
    fiabilite := 'sans_donnees'; verite := 'absent'; detail := CASE WHEN NOT v_couts THEN c_masque ELSE c_hors END;
    RETURN NEXT;
  ELSE
    -- Engins sans aucun cout mesure (aucune ligne portant une devise) : non chiffres.
    SELECT count(*)::integer INTO v_sans_cout FROM (
      SELECT x.vehicle_id FROM public.ratios_couts_engin(p_debut, p_fin, p_site) x
       WHERE (p_vehicule IS NULL OR x.vehicle_id = p_vehicule)
       GROUP BY x.vehicle_id HAVING count(x.devise) = 0) z;
    v_k := 0;
    FOR r IN
      SELECT x.devise,
             sum(x.total_reel) FILTER (WHERE x.total_reel IS NOT NULL AND x.tonnes > 0) AS total,
             sum(x.tonnes) FILTER (WHERE x.total_reel IS NOT NULL AND x.tonnes > 0) AS tonnes,
             count(*) FILTER (WHERE x.total_reel IS NOT NULL AND x.tonnes > 0)::integer AS chiffres,
             count(*) FILTER (WHERE NOT (x.total_reel IS NOT NULL AND x.tonnes > 0))::integer AS non_chiffres
        FROM public.ratios_couts_engin(p_debut, p_fin, p_site) x
       WHERE x.devise IS NOT NULL AND (p_vehicule IS NULL OR x.vehicle_id = p_vehicule)
       GROUP BY x.devise ORDER BY x.devise
    LOOP
      v_k := v_k + 1;
      code := 'cout_par_tonne_' || lower(r.devise); libelle := 'Coût par tonne (' || r.devise || ')'; unite := r.devise || '/t';
      IF r.chiffres = 0 THEN
        valeur := NULL; fiabilite := 'sans_donnees'; verite := 'absent';
        detail := (r.non_chiffres + v_sans_cout) || ' engin(s) non chiffré(s) (sans total réel, sans tonnage retenu ou sans aucun coût mesuré)';
      ELSE
        valeur := round(r.total / r.tonnes, 2); verite := 'calcule';
        fiabilite := CASE WHEN r.non_chiffres + v_sans_cout > 0 THEN 'partielle' ELSE 'mesure' END;
        detail := concat_ws(' ; ', r.chiffres || ' engin(s) chiffré(s)',
          CASE WHEN r.non_chiffres + v_sans_cout > 0 THEN (r.non_chiffres + v_sans_cout) || ' engin(s) non chiffré(s), exclu(s), dont '
            || v_sans_cout || ' sans aucun coût mesuré' END);
      END IF;
      RETURN NEXT;
    END LOOP;
    IF v_k = 0 THEN
      code := 'cout_par_tonne'; libelle := 'Coût par tonne'; valeur := NULL; unite := NULL;
      fiabilite := 'sans_donnees'; verite := 'absent';
      detail := 'Aucun coût mesuré par engin sur la période' || CASE WHEN v_sans_cout > 0 THEN ' (' || v_sans_cout || ' engin(s) sans aucun coût mesuré)' ELSE '' END;
      RETURN NEXT;
    END IF;
  END IF;
END;
$function$;

-- D-225 (deuxieme contre-revue, N1) : etat Neemba.
CREATE OR REPLACE FUNCTION public.generer_document_periode(p_modele text, p_site uuid, p_du date, p_au date, p_motif text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  m public.documents_modeles;
  r record;
  v_hash text; v_existant text;
BEGIN
  SELECT * INTO m FROM public.documents_modeles WHERE code = p_modele AND actif ORDER BY version DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Modele documentaire inconnu' USING ERRCODE = 'P0002';
  END IF;
  IF NOT m.periodique THEN
    RAISE EXCEPTION 'Le document % ne porte pas sur une periode : utiliser generer_document', m.code USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_module_write(m.module) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur le module % requis pour generer ce document', m.module USING ERRCODE = '42501';
  END IF;
  -- Sans site : reserve aux profils sans affectation de site (site_permis(NULL)).
  IF NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  -- D-225 : l'etat contradictoire Neemba lit toutes les factures Neemba du
  -- contrat (camions communs a tous les sites) : profils globaux seulement,
  -- meme pour un site.
  IF m.jeu_donnees = 'etat_neemba' AND NOT public.site_permis(NULL) THEN
    RAISE EXCEPTION 'Etat Neemba reserve aux comptes sans site (factures Neemba communes a tous les sites)' USING ERRCODE = '42501';
  END IF;
  IF p_du IS NULL OR p_au IS NULL OR p_du > p_au THEN
    RAISE EXCEPTION 'Periode invalide : dates de debut et de fin requises, dans l''ordre' USING ERRCODE = '22023';
  END IF;
  IF p_au > current_date THEN
    RAISE EXCEPTION 'Periode non echue : la date de fin depasse la date du jour' USING ERRCODE = '22023';
  END IF;
  IF m.jeu_donnees IN ('etat_mensuel_production', 'rapport_journalier', 'etat_neemba') THEN
    SELECT x.document_number || ' (' || x.statut || ')' INTO v_existant FROM public.documents x
     WHERE x.modele_code = m.code AND x.site_id IS NOT DISTINCT FROM p_site
       AND x.periode_du = p_du AND x.periode_au = p_au
       AND x.statut NOT IN ('annule', 'remplace')
     ORDER BY x.genere_le DESC LIMIT 1;
    IF FOUND THEN
      RAISE EXCEPTION '% deja emis pour ce site et cette periode : % ; le renvoyer en correction puis corriger_document, ou l''annuler',
        CASE m.jeu_donnees WHEN 'etat_mensuel_production' THEN 'Etat mensuel'
                           WHEN 'rapport_journalier' THEN 'Rapport journalier'
                           ELSE 'Etat contradictoire Neemba' END,
        v_existant USING ERRCODE = '23505';
    END IF;
  END IF;

  SELECT * INTO r FROM public.document_donnees(m.code, m.version, NULL, NULL, NULL, p_site, p_du, p_au);
  IF coalesce(r.o_nb, 0) = 0 THEN
    RAISE EXCEPTION 'Aucune donnee sur la periode du % au % : document % non genere',
      to_char(p_du, 'DD/MM/YYYY'), to_char(p_au, 'DD/MM/YYYY'), m.code USING ERRCODE = 'P0002';
  END IF;

  v_hash := public.document_hash(r.o_donnees);
  SELECT x.document_number INTO v_existant FROM public.documents x
   WHERE x.modele_code = m.code AND x.hash_contenu = v_hash AND x.statut NOT IN ('annule', 'remplace')
   LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'Document identique deja emis (%) : reimprimer_document pour une copie', v_existant
      USING ERRCODE = '23505';
  END IF;

  RETURN public.document_emettre(m.code, m.version, r.o_donnees, p_site, NULL, 'periode', NULL,
    p_du, p_au, p_motif);
END;
$function$;

CREATE OR REPLACE FUNCTION public.corriger_document(p_document uuid, p_motif text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  d public.documents;
  m public.documents_modeles;
  r record;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
  v_nouveau jsonb;
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002'; END IF;
  IF NOT public.document_ecriture_permise(d.module, d.site_id) THEN
    RAISE EXCEPTION 'Droit d''ecriture du module et perimetre de site requis' USING ERRCODE = '42501';
  END IF;
  -- D-225 : un document financier illisible pour le compte ne se regenere pas.
  IF NOT public.document_perimetre_finance(d.reference_type, d.reference_id, d.modele_code, d.site_id) THEN
    RAISE EXCEPTION 'Droit d''ecriture du module et perimetre de site requis' USING ERRCODE = '42501';
  END IF;
  IF d.statut <> 'a_corriger' THEN
    RAISE EXCEPTION 'Seul un document a corriger recoit une nouvelle version (etat actuel : %)', d.statut USING ERRCODE = '22023';
  END IF;
  IF v_motif IS NULL OR char_length(v_motif) < 5 THEN
    RAISE EXCEPTION 'Motif de correction obligatoire (5 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO m FROM public.documents_modeles WHERE code = d.modele_code AND actif ORDER BY version DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Modele documentaire inactif : annuler_document' USING ERRCODE = '22023';
  END IF;
  IF NOT m.periodique AND d.fiche_id IS NULL AND d.reference_id IS NULL THEN
    RAISE EXCEPTION 'Document sans source : il ne se corrige pas, il s''annule (annuler_document)' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO r FROM public.document_donnees(m.code, m.version, d.fiche_id,
    CASE WHEN d.fiche_id IS NULL AND NOT m.periodique THEN d.reference_type END,
    CASE WHEN d.fiche_id IS NULL AND NOT m.periodique THEN d.reference_id END,
    d.site_id, d.periode_du, d.periode_au);
  IF coalesce(r.o_nb, 0) = 0 AND m.periodique THEN
    RAISE EXCEPTION 'Aucune donnee sur la periode : document non regenere' USING ERRCODE = 'P0002';
  END IF;
  PERFORM public.document_verifier_etat_source(m.code, m.version, r.o_source, r.o_etat);

  v_nouveau := public.document_emettre(m.code, m.version, r.o_donnees, d.site_id, d.fiche_id,
    d.reference_type, d.reference_id, d.periode_du, d.periode_au, v_motif,
    coalesce(d.reference_base, d.document_number), d.version_document + 1, d.id);

  UPDATE public.documents SET statut = 'remplace', remplace_par = (v_nouveau ->> 'id')::uuid, maj_le = now()
   WHERE id = d.id;
  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, 'remplace', jsonb_build_object('statut', 'a_corriger'),
    jsonb_build_object('statut', 'remplace', 'par', v_nouveau ->> 'id', 'reference', v_nouveau ->> 'reference'),
    v_motif, auth.uid());
  RETURN v_nouveau || jsonb_build_object('original_id', d.id, 'remplace', d.document_number);
END;
$function$;

-- D-225 (deuxieme contre-revue, N2) : couts par engin.
CREATE OR REPLACE FUNCTION public.couts_engin(p_debut date, p_fin date, p_site uuid DEFAULT NULL::uuid)
 RETURNS TABLE(vehicle_id uuid, registration text, poste text, nature text, statut text, montant numeric, devise text, base text, quantite numeric, unite text, raison text, source text, calcule_le timestamp with time zone)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
DECLARE
  v_t0 timestamptz := p_debut::timestamp AT TIME ZONE 'UTC';
  v_t1 timestamptz := (p_fin + 1)::timestamp AT TIME ZONE 'UTC';
  -- D-225 : factures fournisseur (Neemba) reservees aux comptes sans site
  -- (camions communs a tous les sites) ; pour un compte de site, la RLS les
  -- masque : cout « non calculable » avec motif, jamais 0.
  v_lit_factures boolean := (public.has_module_view('contracts') OR public.is_admin()) AND public.site_permis(NULL);
  v_motif_factures text := CASE WHEN NOT (public.has_module_view('contracts') OR public.is_admin())
                                THEN 'non lisibles avec vos droits'
                                ELSE 'reservees aux comptes sans site (camions communs a tous les sites)' END;
  v_lit_carburant boolean := public.has_module_view('fuel') OR public.is_admin();
  v_lit_pneus boolean := public.has_module_view('vehicles') OR public.has_module_view('maintenance') OR public.is_admin();
  v_lit_stock boolean := public.has_module_view('stock') OR public.is_admin();
  v_lit_maint boolean := public.has_module_view('maintenance') OR public.is_admin();
  v_lit_couts boolean := public.has_module_view('costs') OR public.has_module_view('reports') OR public.is_admin();
  -- Perimetre global (profil sans site ni affectation, regle de site_permis) :
  -- sinon les mouvements d'une cuve, d'un depot ou d'un site non permis sont
  -- invisibles et une absence de mouvement ne prouve pas un cout nul.
  v_global boolean := EXISTS (SELECT 1 FROM public.profiles pr
                               WHERE pr.id = auth.uid() AND pr.status = 'active'
                                 AND pr.site_id IS NULL AND NOT pr.perimetre_affecte);
  v_hors_perimetre constant text := 'perimetre limite a votre site : les mouvements d''autres sites ne sont pas lisibles, une absence ne prouve pas un cout nul';
BEGIN
  IF p_debut IS NULL OR p_fin IS NULL OR p_fin < p_debut THEN
    RAISE EXCEPTION 'Periode invalide' USING ERRCODE = '22023';
  END IF;
  RETURN QUERY
  WITH engins AS (
    SELECT v.id, v.registration,
           CASE WHEN v.propriete = 'loue' OR c.nature = 'location' THEN 'loue'
                WHEN v.propriete = 'kogon' THEN 'kogon'
                WHEN v.propriete = 'sous_traitant' THEN 'sous_traitant'
                ELSE 'inconnue' END AS propriete
      FROM public.vehicles v
      LEFT JOIN public.contrats c ON c.id = v.contrat_id
     WHERE v.status::text <> 'sold' AND (p_site IS NULL OR v.site_id = p_site)
  ),
  -- Location : lignes de facture du loueur rattachees a l'engin
  lignes_loueur AS (
    SELECT l.vehicle_id, f.devise, f.statut AS statut_facture, l.montant_facture, l.montant_attendu,
           (f.periode_debut >= p_debut AND f.periode_fin <= p_fin) AS incluse,
           EXISTS (SELECT 1 FROM public.regularisations_fournisseur rg WHERE rg.facture_id = f.id) AS regularisee,
           (ct.nature = 'location') AS est_location
      FROM public.factures_fournisseur_lignes l
      JOIN public.factures_fournisseur f ON f.id = l.facture_id
      JOIN public.contrats ct ON ct.id = f.contrat_id
     WHERE f.periode_debut <= p_fin AND f.periode_fin >= p_debut
  ),
  loc AS (
    SELECT ll.vehicle_id, ll.est_location, count(*) AS nb,
           count(*) FILTER (WHERE ll.incluse AND ll.statut_facture <> 'saisie') AS controlees,
           count(*) FILTER (WHERE NOT ll.incluse) AS a_cheval,
           count(*) FILTER (WHERE ll.incluse AND ll.statut_facture = 'saisie') AS non_controlees,
           count(*) FILTER (WHERE ll.incluse AND ll.regularisee) AS regularisees
      FROM lignes_loueur ll WHERE ll.vehicle_id IS NOT NULL GROUP BY ll.vehicle_id, ll.est_location
  ),
  loc_devise AS (
    SELECT ll.vehicle_id, ll.est_location, ll.devise, sum(ll.montant_facture) AS reel,
           CASE WHEN bool_and(ll.montant_attendu IS NOT NULL) THEN sum(ll.montant_attendu) END AS attendu,
           count(*) FILTER (WHERE ll.montant_attendu IS NULL)::integer AS sans_attendu
      FROM lignes_loueur ll
     WHERE ll.vehicle_id IS NOT NULL AND ll.incluse AND ll.statut_facture <> 'saisie'
     GROUP BY ll.vehicle_id, ll.est_location, ll.devise
  ),
  carb AS (
    SELECT ft.vehicle_id, sum(-m.variation) AS litres
      FROM public.mouvements_carburant m
      JOIN public.fuel_transactions ft ON ft.id = m.fuel_transaction_id
     WHERE m.type = 'distribution' AND m.statut = 'valide'
       AND m.date_mouvement >= v_t0 AND m.date_mouvement < v_t1
       AND NOT EXISTS (SELECT 1 FROM public.mouvements_carburant a
                        WHERE a.annule_mouvement_id = m.id AND a.statut = 'valide')
     GROUP BY ft.vehicle_id
  ),
  pneus AS (
    SELECT pm.vehicle_id, count(*) AS montages
      FROM public.v_pneus_montages pm
     WHERE pm.monte_le < v_t1 AND coalesce(pm.demonte_le, now()) > v_t0
     GROUP BY pm.vehicle_id
  ),
  sorties AS (
    SELECT coalesce(sm.vehicle_id, mo.vehicle_id) AS vehicle_id, count(*) AS n, sum(sm.total_value) AS valeur
      FROM public.stock_movements sm
      LEFT JOIN public.maintenance_orders mo ON mo.id = sm.maintenance_order_id
     WHERE sm.movement_type = 'exit' AND sm.movement_date >= v_t0 AND sm.movement_date < v_t1
       AND NOT EXISTS (SELECT 1 FROM public.stock_movements a WHERE a.annule_mouvement_id = sm.id)
     GROUP BY 1
  ),
  ot AS (
    SELECT mo.vehicle_id, count(*) AS n
      FROM public.maintenance_orders mo
     WHERE mo.annule_le IS NULL AND coalesce(mo.completion_date, mo.request_date) BETWEEN p_debut AND p_fin
       AND (coalesce(mo.actual_cost, 0) > 0 OR coalesce(mo.labor_cost, 0) > 0)
     GROUP BY mo.vehicle_id
  ),
  directs AS (
    SELECT c.vehicle_id, c.devise, sum(c.amount) AS montant, count(*) AS n
      FROM public.costs c
     WHERE c.statut = 'enregistre' AND c.vehicle_id IS NOT NULL
       -- D-082 : un cout reprenant une facture du loueur est deja compte par
       -- ses lignes (location ou autres factures) ; un cout reprenant un bon
       -- de commande est la seule imputation du bon a l'engin : il compte.
       AND (c.piece_reprise_id IS NULL OR c.piece_reprise_source = 'bon_commande')
       AND c.date BETWEEN p_debut AND p_fin
     GROUP BY c.vehicle_id, c.devise
  ),
  lignes AS (
    -- Location, reel et contractuel
    SELECT e.id, e.registration, k.nature, ld.reel AS m0, ld.attendu AS m1, ld.devise,
           ld.sans_attendu, l.a_cheval, l.non_controlees, l.regularisees, e.propriete
      FROM engins e
      LEFT JOIN loc l ON l.vehicle_id = e.id AND l.est_location
      LEFT JOIN loc_devise ld ON ld.vehicle_id = e.id AND ld.est_location
      CROSS JOIN (VALUES ('reel'::text), ('contractuel'::text)) k(nature)
  ),
  -- Lignes fournisseur d'un contrat qui n'est pas une location (nature autre)
  autres AS (
    SELECT e.id, e.registration, l.nb, l.a_cheval, l.non_controlees, l.regularisees, ld.devise, ld.reel
      FROM engins e
      LEFT JOIN loc l ON l.vehicle_id = e.id AND NOT l.est_location
      LEFT JOIN loc_devise ld ON ld.vehicle_id = e.id AND NOT ld.est_location
  )
  -- 1. Location
  SELECT x.id, x.registration, 'location'::text, x.nature,
         CASE WHEN NOT v_lit_factures OR x.propriete IN ('inconnue', 'sous_traitant') THEN 'non_calculable'
              WHEN x.propriete = 'kogon' AND x.devise IS NULL AND coalesce(x.a_cheval, 0) + coalesce(x.non_controlees, 0) = 0 THEN 'sans_objet'
              WHEN x.propriete = 'kogon' THEN 'non_calculable'
              WHEN coalesce(x.a_cheval, 0) > 0 OR coalesce(x.non_controlees, 0) > 0 OR x.devise IS NULL THEN 'non_calculable'
              WHEN x.nature = 'reel' AND coalesce(x.regularisees, 0) > 0 THEN 'non_calculable'
              WHEN x.nature = 'contractuel' AND x.m1 IS NULL THEN 'non_calculable'
              ELSE 'mesure' END,
         CASE WHEN v_lit_factures AND x.propriete = 'kogon' AND x.devise IS NULL AND coalesce(x.a_cheval, 0) + coalesce(x.non_controlees, 0) = 0 THEN 0::numeric
              WHEN v_lit_factures AND x.propriete = 'loue' AND coalesce(x.a_cheval, 0) = 0 AND coalesce(x.non_controlees, 0) = 0
                   AND NOT (x.nature = 'reel' AND coalesce(x.regularisees, 0) > 0)
              THEN CASE WHEN x.nature = 'reel' THEN x.m0 ELSE x.m1 END END,
         x.devise, CASE WHEN x.devise IS NOT NULL THEN 'HT' END, NULL::numeric, NULL::text,
         CASE WHEN NOT v_lit_factures THEN 'factures du loueur ' || v_motif_factures
              WHEN x.propriete = 'inconnue' THEN 'propriete de l''engin non renseignee (fiche engin)'
              WHEN x.propriete = 'sous_traitant' THEN 'engin sous-traitant : cout de sous-traitance non modelise'
              WHEN x.propriete = 'kogon' AND x.devise IS NULL AND coalesce(x.a_cheval, 0) + coalesce(x.non_controlees, 0) = 0 THEN 'engin de KOGON : aucune location'
              WHEN x.propriete = 'kogon' THEN 'ligne(s) de facture de location rattachee(s) a un engin de KOGON : propriete ou facture a verifier'
              WHEN coalesce(x.a_cheval, 0) > 0 THEN x.a_cheval || ' ligne(s) de facture du loueur a cheval sur la periode : aucune repartition au prorata n''est decidee'
              WHEN coalesce(x.non_controlees, 0) > 0 THEN x.non_controlees || ' ligne(s) de facture du loueur non controlee(s)'
              WHEN x.devise IS NOT NULL AND x.nature = 'reel' AND coalesce(x.regularisees, 0) > 0
                THEN 'facture du loueur regularisee (avoir, deduction ou remboursement au niveau de la facture) : aucune repartition par engin decidee'
              WHEN x.devise IS NULL THEN 'aucune facture controlee du loueur couvrant la periode'
              WHEN x.nature = 'contractuel' AND x.m1 IS NULL THEN x.sans_attendu || ' ligne(s) sans montant attendu au controle'
              END,
         CASE WHEN x.nature = 'reel' THEN 'factures_fournisseur_lignes.montant_facture (factures controlees)'
              ELSE 'factures_fournisseur_lignes.montant_attendu (controle du tarif de la version, D-032, D-033)' END,
         now()
    FROM lignes x
  UNION ALL
  -- 1 bis. Autres factures fournisseur rattachees a l'engin (contrat de nature
  -- autre que location) : jamais ignorees ni additionnees a la location.
  SELECT a.id, a.registration, 'autres_factures', 'reel',
         CASE WHEN NOT v_lit_factures THEN 'non_calculable'
              WHEN coalesce(a.nb, 0) = 0 THEN 'sans_objet'
              WHEN coalesce(a.a_cheval, 0) > 0 OR coalesce(a.non_controlees, 0) > 0 OR coalesce(a.regularisees, 0) > 0 OR a.devise IS NULL THEN 'non_calculable'
              ELSE 'mesure' END,
         CASE WHEN v_lit_factures AND coalesce(a.nb, 0) = 0 THEN 0::numeric
              WHEN v_lit_factures AND coalesce(a.a_cheval, 0) = 0 AND coalesce(a.non_controlees, 0) = 0 AND coalesce(a.regularisees, 0) = 0 THEN a.reel END,
         a.devise, CASE WHEN a.devise IS NOT NULL THEN 'HT' END, a.nb::numeric, 'lignes',
         CASE WHEN NOT v_lit_factures THEN 'factures fournisseur ' || v_motif_factures
              WHEN coalesce(a.nb, 0) = 0 THEN 'aucune autre facture fournisseur sur l''engin'
              WHEN coalesce(a.a_cheval, 0) > 0 THEN a.a_cheval || ' ligne(s) de facture fournisseur a cheval sur la periode : aucune repartition au prorata n''est decidee'
              WHEN coalesce(a.non_controlees, 0) > 0 THEN a.non_controlees || ' ligne(s) de facture fournisseur non controlee(s)'
              WHEN coalesce(a.regularisees, 0) > 0 THEN 'facture fournisseur regularisee au niveau de la facture : aucune repartition par engin decidee'
              WHEN a.devise IS NULL THEN 'facture fournisseur sans devise' END,
         'factures_fournisseur_lignes des contrats de nature autre que location', now()
    FROM autres a
  UNION ALL
  -- Lignes fournisseur sans engin, jamais reparties
  SELECT NULL::uuid, NULL::text, CASE WHEN ll.est_location THEN 'location' ELSE 'autres_factures' END, 'reel', 'non_calculable', NULL::numeric,
         ll.devise, 'HT', count(*)::numeric, 'lignes',
         'ligne(s) de facture ' || CASE WHEN ll.est_location THEN 'du loueur' ELSE 'fournisseur (contrat autre que location)' END
           || ' sans engin pour ' || round(sum(ll.montant_facture), 2) || ' ' || ll.devise || ' HT : aucune cle de repartition decidee',
         'factures_fournisseur_lignes (vehicle_id vide)', now()
    FROM lignes_loueur ll
   WHERE v_lit_factures AND ll.vehicle_id IS NULL AND ll.incluse AND ll.statut_facture <> 'saisie'
   GROUP BY ll.est_location, ll.devise
  UNION ALL
  -- 2. Carburant
  SELECT e.id, e.registration, 'carburant', 'reel',
         CASE WHEN NOT v_lit_carburant THEN 'non_calculable' WHEN coalesce(cb.litres, 0) = 0 AND v_global THEN 'sans_objet' ELSE 'non_calculable' END,
         CASE WHEN v_lit_carburant AND coalesce(cb.litres, 0) = 0 AND v_global THEN 0::numeric END, NULL::text, NULL::text,
         CASE WHEN v_lit_carburant THEN round(coalesce(cb.litres, 0), 2) END, 'L',
         CASE WHEN NOT v_lit_carburant THEN 'distributions de carburant non lisibles avec vos droits'
              WHEN coalesce(cb.litres, 0) = 0 AND NOT v_global THEN v_hors_perimetre
              WHEN coalesce(cb.litres, 0) = 0 THEN 'aucune distribution validee sur la periode'
              ELSE 'methode de valorisation du carburant distribue non decidee et devise des livraisons non enregistree (doc 15 section 7)' END,
         'mouvements_carburant (distributions validees, non annulees)', now()
    FROM engins e LEFT JOIN carb cb ON cb.vehicle_id = e.id
  UNION ALL
  -- 3. Pneus
  SELECT e.id, e.registration, 'pneus', 'reel',
         CASE WHEN NOT v_lit_pneus THEN 'non_calculable' WHEN coalesce(pn.montages, 0) = 0 AND v_global THEN 'sans_objet' ELSE 'non_calculable' END,
         CASE WHEN v_lit_pneus AND coalesce(pn.montages, 0) = 0 AND v_global THEN 0::numeric END, NULL, NULL,
         CASE WHEN v_lit_pneus THEN coalesce(pn.montages, 0)::numeric END, 'montages',
         CASE WHEN NOT v_lit_pneus THEN 'registre des pneus non lisible avec vos droits'
              WHEN coalesce(pn.montages, 0) = 0 AND NOT v_global THEN v_hors_perimetre
              WHEN coalesce(pn.montages, 0) = 0 THEN 'aucun montage de pneu enregistre sur la periode'
              ELSE 'repartition du cout d''un pneu entre ses montages non decidee et devise non portee par les couts pneus (doc 15 sections 2 et 4.2)' END,
         'v_pneus_montages, v_pneus_couts', now()
    FROM engins e LEFT JOIN pneus pn ON pn.vehicle_id = e.id
  UNION ALL
  -- 4. Maintenance a la charge de KOGON
  SELECT e.id, e.registration, 'maintenance', 'reel',
         CASE WHEN NOT (v_lit_stock AND v_lit_maint) THEN 'non_calculable'
              WHEN coalesce(so.n, 0) = 0 AND coalesce(o.n, 0) = 0 AND v_global THEN 'sans_objet' ELSE 'non_calculable' END,
         CASE WHEN v_lit_stock AND v_lit_maint AND coalesce(so.n, 0) = 0 AND coalesce(o.n, 0) = 0 AND v_global THEN 0::numeric END, NULL, NULL,
         CASE WHEN v_lit_stock AND v_lit_maint THEN (coalesce(so.n, 0) + coalesce(o.n, 0))::numeric END, 'pieces',
         CASE WHEN NOT (v_lit_stock AND v_lit_maint) THEN 'sorties de stock ou ordres de travail non lisibles avec vos droits'
              WHEN coalesce(so.n, 0) = 0 AND coalesce(o.n, 0) = 0 AND NOT v_global THEN v_hors_perimetre
              WHEN coalesce(so.n, 0) = 0 AND coalesce(o.n, 0) = 0 THEN 'aucune sortie de stock ni ordre de travail chiffre sur la periode'
              ELSE concat_ws(' et ', CASE WHEN so.n > 0 THEN so.n || ' sortie(s) de stock' END, CASE WHEN o.n > 0 THEN o.n || ' ordre(s) de travail chiffre(s)' END)
                   || ' : devise du registre de stock et des ordres de travail non consignee (doc 15 section 7)' END,
         'stock_movements (sorties vers l''engin ou ses ordres de travail), maintenance_orders', now()
    FROM engins e LEFT JOIN sorties so ON so.vehicle_id = e.id LEFT JOIN ot o ON o.vehicle_id = e.id
  UNION ALL
  -- 5. Couts directs saisis : une ligne par devise, ou une ligne sans objet
  SELECT e.id, e.registration, 'couts_directs', 'reel',
         CASE WHEN NOT v_lit_couts THEN 'non_calculable' WHEN d.vehicle_id IS NULL AND NOT v_global THEN 'non_calculable'
              WHEN d.vehicle_id IS NULL THEN 'sans_objet'
              WHEN d.devise IS NULL THEN 'non_calculable' ELSE 'mesure' END,
         CASE WHEN v_lit_couts AND d.vehicle_id IS NULL AND v_global THEN 0::numeric WHEN v_lit_couts AND d.devise IS NOT NULL THEN d.montant END,
         d.devise, CASE WHEN d.devise IS NOT NULL THEN 'TTC' END,
         CASE WHEN v_lit_couts THEN coalesce(d.n, 0)::numeric END, 'couts',
         CASE WHEN NOT v_lit_couts THEN 'couts non lisibles avec vos droits'
              WHEN d.vehicle_id IS NULL AND NOT v_global THEN v_hors_perimetre
              WHEN d.vehicle_id IS NULL THEN 'aucun cout saisi pour l''engin sur la periode'
              WHEN d.devise IS NULL THEN d.n || ' cout(s) sans devise pour ' || round(d.montant, 2) END,
         'costs enregistres ; un cout reprenant une facture du loueur est exclu (deja compte par ses lignes), un cout reprenant un bon de commande compte (D-082)', now()
    FROM engins e LEFT JOIN directs d ON d.vehicle_id = e.id
  UNION ALL
  -- 6. Budget : aucun budget par engin
  SELECT e.id, e.registration, 'budget', 'budgete', 'non_calculable', NULL::numeric, NULL, NULL, NULL::numeric, NULL,
         'aucun budget par engin (budgets par nature et site seulement ; doc 15 section 6, P2)', 'budgets', now()
    FROM engins e
  ORDER BY 2 NULLS LAST, 3, 4, 7;
END;
$function$;

DROP POLICY IF EXISTS perimetre_site_facture ON public.documents;
DROP POLICY IF EXISTS perimetre_site_finance ON public.documents;
CREATE POLICY perimetre_site_finance ON public.documents AS RESTRICTIVE FOR SELECT TO authenticated
  USING (public.document_perimetre_finance(reference_type, reference_id, modele_code, site_id));

-- Droits d'execution : inchanges (CREATE OR REPLACE conserve les privileges).
