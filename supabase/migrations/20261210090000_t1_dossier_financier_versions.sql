/*
  # T1 restes : dossier financier, versions du contrat appliquees (D-193)

  `dossier_financier` (derniere definition : 20261128130000) affichait la
  seule version du contrat en vigueur a la date d'emission. Depuis
  20261209130000, chaque ligne de facture porte la version appliquee
  (`facture_lignes.contrat_version_id`) ; une ligne de clause (D-065) releve
  de la version de sa clause. Le dossier expose desormais :

  - `contrat.versions_appliquees` : une entree par version portee par les
    lignes (numero, date d'effet, nombre de lignes, montant HT des lignes) ;
    repli explicite sur la version a la date d'emission seulement si aucune
    ligne ne porte de version (champ `base`) ;
  - `contrat.version_applicable` : la version si elle est seule, NULL si la
    facture en ventile plusieurs (compatibilite de l'ecran) ;
  - `lignes[].contrat_version` : la version de chaque ligne ;
  - `contrat.lignes_sans_version` : nombre de lignes ne portant aucune
    version (avoir, facture anterieure, ligne manuelle), jamais attribuees.

  Correctif au passage : la clause d'une ligne etait jointe par
  `contrat_clauses.id = facture_lignes.calcul_clause_id`, or cette colonne
  reference `calculs_clauses` (20261121120000 l. 342) : la clause n'etait
  jamais trouvee. Elle est desormais lue par son calcul.

  Lecture seule, SECURITY INVOKER, droits inchanges. Retour arriere :
  reappliquer la definition de 20261128130000.
*/

CREATE OR REPLACE FUNCTION public.dossier_financier(p_facture uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $fn$
DECLARE
  v_f record;
  v_encaisse numeric;
  v_avoirs numeric;
  v_solde numeric;
  v_version record;
  v_versions jsonb;
  v_sans_version integer;
BEGIN
  IF p_facture IS NULL
     OR NOT (public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin()) THEN
    RETURN NULL;
  END IF;

  SELECT f.id, f.numero, f.type, f.contrat_id, f.reconciliation_id, f.facture_origine_id,
         f.objet, f.periode_debut, f.periode_fin, f.devise, f.taux_taxe_pct,
         f.delai_paiement_jours, f.montant_ht, f.montant_taxe, f.montant_ttc,
         f.statut, f.date_emission, f.date_echeance, f.prepare_le, f.soumise_le,
         f.signee_le, f.emise_le, f.motif,
         c.reference AS contrat_reference, c.intitule AS contrat_intitule,
         c.nature AS contrat_nature, c.contrepartie
    INTO v_f
    FROM public.factures f
    LEFT JOIN public.contrats c ON c.id = f.contrat_id
   WHERE f.id = p_facture;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  SELECT cv.numero, cv.intitule, cv.date_effet, cv.date_signature, cv.resume, cv.document_ref
    INTO v_version
    FROM public.contrat_versions cv
   WHERE cv.contrat_id = v_f.contrat_id
     AND cv.date_effet <= coalesce(v_f.date_emission, current_date)
   ORDER BY cv.date_effet DESC, cv.numero DESC
   LIMIT 1;

  -- T1 restes (D-193) : versions effectivement appliquees par les lignes
  -- (tarif : facture_lignes.contrat_version_id ; clause : version de la
  -- clause). La version a la date d'emission n'est qu'un repli affiche comme
  -- tel, pour une piece dont aucune ligne ne porte de version (avoir,
  -- facture anterieure a 20261209130000).
  SELECT jsonb_agg(jsonb_build_object(
           'id', cv.id, 'numero', cv.numero, 'intitule', cv.intitule, 'date_effet', cv.date_effet,
           'date_signature', cv.date_signature, 'resume', cv.resume, 'document_ref', cv.document_ref,
           'lignes', u.lignes, 'montant_ht', u.montant, 'base', 'lignes de la facture'
         ) ORDER BY cv.date_effet, cv.numero)
    INTO v_versions
    FROM (SELECT coalesce(l.contrat_version_id, cl.version_id) AS version_id, count(*)::integer AS lignes,
                 sum(l.montant) AS montant
            FROM public.facture_lignes l
            LEFT JOIN public.calculs_clauses kc ON kc.id = l.calcul_clause_id
            LEFT JOIN public.contrat_clauses cl ON cl.id = kc.clause_id
           WHERE l.facture_id = p_facture AND coalesce(l.contrat_version_id, cl.version_id) IS NOT NULL
           GROUP BY 1) u
    JOIN public.contrat_versions cv ON cv.id = u.version_id;
  -- Lignes sans version (ni tarif versionne ni clause) : comptees, jamais attribuees.
  SELECT count(*)::integer INTO v_sans_version
    FROM public.facture_lignes l
    LEFT JOIN public.calculs_clauses kc ON kc.id = l.calcul_clause_id
    LEFT JOIN public.contrat_clauses cl ON cl.id = kc.clause_id
   WHERE l.facture_id = p_facture AND coalesce(l.contrat_version_id, cl.version_id) IS NULL;
  IF v_versions IS NULL AND v_version.numero IS NOT NULL THEN
    v_versions := jsonb_build_array(jsonb_build_object(
      'numero', v_version.numero, 'intitule', v_version.intitule, 'date_effet', v_version.date_effet,
      'date_signature', v_version.date_signature, 'resume', v_version.resume, 'document_ref', v_version.document_ref,
      'lignes', 0, 'montant_ht', NULL,
      'base', 'repli : version en vigueur a la date d''emission (aucune ligne ne porte de version)'));
  END IF;

  SELECT coalesce(sum(e.montant), 0) INTO v_encaisse
    FROM public.encaissements e WHERE e.facture_id = p_facture;

  SELECT coalesce(sum(a.montant_ttc), 0) INTO v_avoirs
    FROM public.factures a
   WHERE a.facture_origine_id = p_facture AND a.statut <> 'annulee';

  IF v_f.montant_ttc IS NOT NULL THEN
    v_solde := round(v_f.montant_ttc - v_encaisse - v_avoirs, 2);
  END IF;

  RETURN jsonb_build_object(
    'lisible', true,
    'facture', jsonb_build_object(
      'id', v_f.id, 'numero', v_f.numero, 'type', v_f.type, 'objet', v_f.objet,
      'periode_debut', v_f.periode_debut, 'periode_fin', v_f.periode_fin,
      'devise', v_f.devise, 'taux_taxe_pct', v_f.taux_taxe_pct,
      'delai_paiement_jours', v_f.delai_paiement_jours,
      'montant_ht', v_f.montant_ht, 'montant_taxe', v_f.montant_taxe, 'montant_ttc', v_f.montant_ttc,
      'statut', v_f.statut, 'date_emission', v_f.date_emission, 'date_echeance', v_f.date_echeance,
      'prepare_le', v_f.prepare_le, 'soumise_le', v_f.soumise_le,
      'signee_le', v_f.signee_le, 'emise_le', v_f.emise_le, 'motif', v_f.motif,
      'facture_origine_id', v_f.facture_origine_id
    ),
    'contrat', CASE WHEN v_f.contrat_id IS NULL THEN NULL ELSE jsonb_build_object(
      'id', v_f.contrat_id, 'reference', v_f.contrat_reference, 'intitule', v_f.contrat_intitule,
      'nature', v_f.contrat_nature, 'contrepartie', v_f.contrepartie,
      -- Une seule version appliquee : elle ; plusieurs : NULL (voir versions_appliquees).
      'version_applicable', CASE WHEN jsonb_array_length(coalesce(v_versions, '[]'::jsonb)) = 1 THEN v_versions -> 0 END,
      'versions_appliquees', coalesce(v_versions, '[]'::jsonb),
      'lignes_sans_version', v_sans_version
    ) END,
    'decompte', CASE WHEN v_f.reconciliation_id IS NULL THEN NULL ELSE (
      SELECT jsonb_build_object(
        'id', r.id, 'statut', r.statut, 'periode_debut', r.periode_debut, 'periode_fin', r.periode_fin,
        'base_tonnage', r.base_tonnage, 'tonnage_facturable', r.tonnage_facturable,
        'voyages_facturables', r.voyages_facturables,
        'tolerance_ecart_pct', r.tolerance_ecart_pct,
        'site_depart_id', r.site_depart_id, 'site_arrivee_id', r.site_arrivee_id,
        'cloturee_le', r.cloturee_le
      )
      FROM public.reconciliations r WHERE r.id = v_f.reconciliation_id
    ) END,
    'lignes', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', l.id, 'ordre', l.ordre, 'libelle', l.libelle, 'quantite', l.quantite,
        'unite', l.unite, 'prix_unitaire', l.prix_unitaire, 'montant', l.montant,
        'contrat_version', CASE WHEN lv.id IS NULL THEN NULL ELSE jsonb_build_object(
          'id', lv.id, 'numero', lv.numero, 'date_effet', lv.date_effet) END,
        'clause', CASE WHEN cl.id IS NULL THEN NULL ELSE jsonb_build_object(
          'type_clause', cl.type_clause, 'libelle', cl.libelle, 'base', cl.base,
          'valeur', cl.valeur, 'plafond_ht', cl.plafond_ht, 'article', cl.article
        ) END
      ) ORDER BY l.ordre)
      FROM public.facture_lignes l
      LEFT JOIN public.calculs_clauses kc ON kc.id = l.calcul_clause_id
      LEFT JOIN public.contrat_clauses cl ON cl.id = kc.clause_id
      LEFT JOIN public.contrat_versions lv ON lv.id = coalesce(l.contrat_version_id, cl.version_id)
     WHERE l.facture_id = p_facture
    ), '[]'::jsonb),
    'regles_calculees', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', cc.id, 'type_clause', cc.type_clause, 'libelle', cc.libelle, 'base', cc.base,
        'valeur', cc.valeur, 'realise', cc.realise, 'echantillon', cc.echantillon,
        'conforme', cc.conforme, 'declenchee', cc.declenchee,
        'assiette_ht', cc.assiette_ht, 'montant_calcule_ht', cc.montant_calcule_ht,
        'montant_propose_ht', cc.montant_propose_ht, 'devise', cc.devise,
        'raison', cc.raison, 'statut', cc.statut, 'calcule_le', cc.calcule_le
      ) ORDER BY cc.calcule_le)
      FROM public.calculs_clauses cc WHERE cc.facture_id = p_facture
    ), '[]'::jsonb),
    'pieces', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', p.id, 'nom', p.nom, 'type_mime', p.type_mime, 'module', p.module,
        'statut', p.statut, 'depose_le', p.depose_le, 'sha256', p.sha256
      ) ORDER BY p.depose_le)
      FROM public.pieces_jointes p
     WHERE p.objet_id = p_facture AND p.objet_type IN ('facture', 'invoice') AND p.annule_le IS NULL
    ), '[]'::jsonb),
    'encaissements', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', e.id, 'date_encaissement', e.date_encaissement, 'montant', e.montant,
        'mode', e.mode, 'reference', e.reference, 'note', e.note, 'saisi_le', e.saisi_le
      ) ORDER BY e.date_encaissement)
      FROM public.encaissements e WHERE e.facture_id = p_facture
    ), '[]'::jsonb),
    'avoirs', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', a.id, 'numero', a.numero, 'montant_ttc', a.montant_ttc,
        'statut', a.statut, 'date_emission', a.date_emission, 'motif', a.motif
      ) ORDER BY a.date_emission)
      FROM public.factures a
     WHERE a.facture_origine_id = p_facture AND a.statut <> 'annulee'
    ), '[]'::jsonb),
    'relances', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', rl.id, 'niveau', rl.niveau, 'date_relance', rl.date_relance,
        'canal', rl.canal, 'note', rl.note, 'le', rl.le
      ) ORDER BY rl.date_relance)
      FROM public.relances rl WHERE rl.facture_id = p_facture
    ), '[]'::jsonb),
    'journal', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'action', j.action, 'motif', j.motif, 'auteur', j.auteur, 'le', j.le
      ) ORDER BY j.le)
      FROM public.factures_journal j WHERE j.facture_id = p_facture
    ), '[]'::jsonb),
    'solde', jsonb_build_object(
      'montant_ttc', v_f.montant_ttc, 'encaisse', v_encaisse, 'avoirs', v_avoirs,
      'solde', v_solde, 'devise', v_f.devise,
      'regle', 'solde = montant TTC - encaissements - avoirs non annules',
      'source', 'factures, encaissements, factures avoir rattachees'
    )
  );
END;
$fn$;

REVOKE EXECUTE ON FUNCTION public.dossier_financier(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.dossier_financier(uuid) TO authenticated;
