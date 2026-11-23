-- Lot T3, tickets T3-04 et T3-05 (doc 14 section 11, PROPOSITION T-1) : file
-- de validations etendue, exclusion de l'auteur et du delegue.
--
-- `mes_validations` (derniere definition 20261203120000_centre_controle.sql)
-- est reprise a l'identique pour ses branches existantes et recoit :
--   * trois colonnes : role_attendu (role ou droit qui permet d'agir), lien
--     (adresse de la page d'action, #/<vue>/<id>...), age_heures (heures
--     ecoulees depuis `depuis`) ; le type de retour change, la fonction est
--     donc supprimee puis recreee (aucune dependance serveur, lecteurs : ecrans
--     Mes validations, TopBar, Centre des decisions, qui lisent par nom) ;
--   * les categories manquantes : fiches a valider et fiches a corriger,
--     documents a viser ou signer et retours papier a controler, tares a
--     valider, distances a valider, lignes de reconciliation a examiner,
--     anomalies de pesee (a examiner, a cloturer), ecarts de rotation (FER),
--     rotations a cloturer apres emission de la facture (T3-03).
-- Separation des taches (T3-05) : chaque element n'est propose qu'a qui peut
-- effectivement agir, avec les memes regles que la fonction d'action
-- (separation_violee D-082 : ni son acte, ni celui de son delegant, ni celui de
-- son delegue). `separation_violee` reste reservee au service : les tests se
-- font par des fonctions SECURITY DEFINER bornees a un objet que l'appelant
-- lit (perimetre verifie), qui ne repondent que pour l'appelant (auth.uid()) ;
-- aucune n'accepte un auteur, un module ou une date libres (revue PR #187) :
--   fiche_auteurs_separes(fiche, module)
--   distance_validable_par_moi(voyage)
--   tare_validable_par_moi(tare)
--   anomalie_cloturable_par_moi(anomalie)
--   document_action_pour_moi(document) (miroir de signer_document et de
--     controler_document_retourne : etape ouverte que l'appelant peut tenir,
--     auteur, delegant, etape deja tenue).
-- La fonction reste SECURITY INVOKER : la RLS et le perimetre de site des
-- tables lues s'appliquent au lecteur. Aucune ecriture, aucune decision dans la
-- boite : chaque ligne renvoie a la page d'action du module.
-- Migration idempotente (DROP FUNCTION IF EXISTS puis CREATE). Retour
-- arriere : reappliquer la definition de 20261203120000 (apres DROP).

-- Tare proposee que l'appelant peut valider (miroir de valider_tare :
-- administrateur, engin dans son perimetre, autre personne que le proposant,
-- ni son delegant ni son delegue).
CREATE OR REPLACE FUNCTION public.tare_validable_par_moi(p_tare uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT auth.uid() IS NOT NULL AND public.is_admin()
     AND EXISTS (SELECT 1 FROM public.tare_references x
                  WHERE x.id = p_tare AND x.statut = 'proposee' AND public.vehicule_permis(x.vehicle_id)
                    AND x.propose_par IS DISTINCT FROM auth.uid()
                    AND NOT coalesce(public.separation_violee(x.propose_par, 'vehicles', 'vehicles', x.propose_le), false));
$$;
REVOKE EXECUTE ON FUNCTION public.tare_validable_par_moi(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.tare_validable_par_moi(uuid) TO authenticated, service_role;

-- Anomalie de pesee soumise que l'appelant peut cloturer (miroir de
-- agir_anomalie_pesee 'cloturer' : ecriture facturation, site, ni celui qui a
-- conclu ni celui qui a soumis, ni leurs delegants ou delegues).
CREATE OR REPLACE FUNCTION public.anomalie_cloturable_par_moi(p_anomalie uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT auth.uid() IS NOT NULL AND public.has_module_write('invoices')
     AND EXISTS (SELECT 1 FROM public.anomalies_pesee a
                  WHERE a.id = p_anomalie AND a.statut = 'soumise_validation' AND public.site_permis(a.site_id)
                    AND a.soumis_par IS NOT NULL AND a.conclu_par IS NOT NULL
                    AND NOT public.separation_violee(a.soumis_par, 'invoices', 'trips', a.soumis_le)
                    AND NOT public.separation_violee(a.conclu_par, 'invoices', 'trips', a.conclu_le));
$$;
REVOKE EXECUTE ON FUNCTION public.anomalie_cloturable_par_moi(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.anomalie_cloturable_par_moi(uuid) TO authenticated, service_role;

-- Aucun auteur de la saisie d'une fiche (saisisseur, journal de saisie) n'est
-- l'appelant, son delegant ou son delegue (regle de valider_fiche et de
-- traiter_ecart_rotation).
CREATE OR REPLACE FUNCTION public.fiche_auteurs_separes(p_fiche uuid, p_module text)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT auth.uid() IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.fiches_terrain f WHERE f.id = p_fiche AND public.site_permis(f.site_id))
     AND NOT EXISTS (SELECT 1 FROM public.fiches_terrain f
                      WHERE f.id = p_fiche AND public.separation_violee(f.saisie_par, p_module, p_module, f.saisie_le))
     AND NOT EXISTS (SELECT 1 FROM public.fiches_journal j
                      WHERE j.fiche_id = p_fiche AND j.auteur IS NOT NULL
                        AND j.action IN ('saisie', 'saisie_anticipee', 'correction', 'brouillon', 'fin_saisie', 'debut_saisie')
                        AND public.separation_violee(j.auteur, p_module, p_module, j.survenu_le));
$$;
REVOKE EXECUTE ON FUNCTION public.fiche_auteurs_separes(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fiche_auteurs_separes(uuid, text) TO authenticated, service_role;

-- Distance d'un voyage livre que l'appelant peut valider (regles de
-- valider_distance_voyage : droit contracts, site, separation des releves si
-- le reglage kilometrage_validation_separee n'est pas leve).
CREATE OR REPLACE FUNCTION public.distance_validable_par_moi(p_trip uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT auth.uid() IS NOT NULL AND public.has_module_write('contracts')
     AND EXISTS (SELECT 1 FROM public.trips t
                  WHERE t.id = p_trip AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
                    AND (public.site_permis(t.departure_site_id) OR public.site_permis(t.arrival_site_id)))
     AND NOT (coalesce((SELECT (s.value ->> 'value') <> 'false' FROM public.settings s
                         WHERE s.key = 'kilometrage_validation_separee'), true)
              AND EXISTS (SELECT 1 FROM public.v_releves_compteur r
                           WHERE r.trip_id = p_trip AND public.separation_violee(r.saisi_par, 'contracts', 'trips', r.saisi_le)));
$$;
REVOKE EXECUTE ON FUNCTION public.distance_validable_par_moi(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.distance_validable_par_moi(uuid) TO authenticated, service_role;

-- Geste documentaire attendu de l'appelant sur un document : viser ou signer
-- l'etape ouverte qu'il peut tenir (miroir de signer_document : premiere etape
-- ouverte permise par role ou delegation, droit de lecture du module, site ;
-- auteur, delegant auteur et etape deja tenue exclus ; aucun contournement
-- administrateur), ou controler un retour papier (miroir de
-- controler_document_retourne : droit d'ecriture du module, pas celui qui a
-- rattache le retour). Aucune ligne : rien a faire.
CREATE OR REPLACE FUNCTION public.document_action_pour_moi(p_document uuid)
RETURNS TABLE (geste text, etape_ordre integer, etape_libelle text, etape_role text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  d public.documents; e public.documents_etapes; v_groupe integer;
  v_ok boolean; v_delegation uuid; v_delegant uuid; v_moi uuid := auth.uid();
BEGIN
  IF v_moi IS NULL OR NOT EXISTS (SELECT 1 FROM public.profiles pr WHERE pr.id = v_moi AND pr.status = 'active') THEN
    RETURN;
  END IF;
  SELECT * INTO d FROM public.documents WHERE id = p_document;
  IF NOT FOUND OR NOT public.document_permis(d.id) THEN RETURN; END IF;
  IF d.statut = 'retourne' THEN
    IF public.document_ecriture_permise(d.module, d.site_id) AND d.retour_par IS DISTINCT FROM v_moi THEN
      geste := 'controler_retour'; etape_ordre := NULL; etape_libelle := 'Contrôle du retour papier'; etape_role := NULL;
      RETURN NEXT;
    END IF;
    RETURN;
  END IF;
  IF d.statut NOT IN ('genere', 'en_signature') OR coalesce(d.donnees ->> 'vierge', 'false') = 'true' THEN RETURN; END IF;
  SELECT min(x.groupe) INTO v_groupe FROM public.documents_etapes x
   WHERE x.document_id = d.id AND x.obligatoire
     AND NOT EXISTS (SELECT 1 FROM public.documents_signatures s
                      WHERE s.document_id = d.id AND s.ordre = x.ordre AND s.action = 'signe');
  IF v_groupe IS NULL THEN RETURN; END IF;
  FOR e IN
    SELECT x.* FROM public.documents_etapes x
     WHERE x.document_id = d.id AND x.groupe <= v_groupe
       AND NOT EXISTS (SELECT 1 FROM public.documents_signatures s
                        WHERE s.document_id = d.id AND s.ordre = x.ordre AND s.action = 'signe')
     ORDER BY x.groupe, x.ordre
  LOOP
    SELECT a.permis, a.delegation, a.delegant INTO v_ok, v_delegation, v_delegant
      FROM public.document_acteur(e.role_requis, e.module_requis, d.site_id) a;
    IF v_ok THEN
      IF d.genere_par = v_moi OR (v_delegant IS NOT NULL AND v_delegant = d.genere_par)
         OR EXISTS (SELECT 1 FROM public.documents_signatures s
                     WHERE s.document_id = d.id AND s.action = 'signe'
                       AND (s.signataire IN (v_moi, v_delegant) OR s.pour_le_compte_de IN (v_moi, v_delegant))) THEN
        RETURN;
      END IF;
      geste := CASE WHEN e.type_etape = 'visa' THEN 'viser' ELSE 'signer' END;
      etape_ordre := e.ordre; etape_libelle := e.libelle; etape_role := e.role_requis;
      RETURN NEXT;
      RETURN;
    END IF;
  END LOOP;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_action_pour_moi(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.document_action_pour_moi(uuid) TO authenticated, service_role;

DROP FUNCTION IF EXISTS public.mes_validations();
CREATE FUNCTION public.mes_validations()
RETURNS TABLE (categorie text, objet text, reference text, detail text, depuis timestamptz, ecran text, objet_id uuid,
               role_attendu text, lien text, age_heures integer)
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH moi AS (
    SELECT auth.uid() AS id,
           (SELECT pr.role::text FROM public.profiles pr WHERE pr.id = auth.uid() AND pr.status = 'active') AS role,
           public.is_admin() AS admin
  ), file (categorie, objet, reference, detail, depuis, ecran, objet_id, role_attendu, lien) AS (
  -- Branches existantes (20261203120000), reprises ; role attendu ajoute.
  SELECT 'Achats', 'Bon de commande à approuver', po.po_number::text, coalesce(po.total_amount::text || ' GNF', ''), coalesce(po.soumis_le, po.created_at), 'purchases', po.id,
         'Approbation des achats', NULL::text
    FROM public.purchase_orders po, moi
   WHERE po.status = 'submitted' AND (public.has_module_approve('purchases') OR moi.admin)
     AND moi.id IS DISTINCT FROM po.requested_by AND moi.id IS DISTINCT FROM po.soumis_par
  UNION ALL
  SELECT 'Achats', 'Bon de commande à réceptionner', po.po_number::text, CASE WHEN po.status = 'partially_received' THEN 'Reçu en partie' ELSE 'Approuvé' END,
         coalesce(po.approved_at, po.updated_at), 'purchases', po.id, 'Écriture du stock', NULL
    FROM public.purchase_orders po, moi
   WHERE po.status IN ('approved', 'partially_received') AND (public.has_module_write('stock') OR moi.admin)
  UNION ALL
  SELECT 'Paiements', 'Paiement à approuver', p.numero::text, p.beneficiaire || ' · ' || p.montant_propose::text || ' ' || p.devise, p.propose_le, 'paiements', p.id,
         'Approbation de la facturation', NULL
    FROM public.paiements_fournisseur p, moi
   WHERE p.statut = 'propose' AND (public.has_module_approve('invoices') OR moi.admin) AND moi.id IS DISTINCT FROM p.propose_par
  UNION ALL
  SELECT 'Paiements', 'Paiement approuvé : exécution à saisir', p.numero::text, p.beneficiaire || ' · ' || p.montant_propose::text || ' ' || p.devise, p.decide_le, 'paiements', p.id,
         'Écriture de la facturation', NULL
    FROM public.paiements_fournisseur p, moi
   WHERE p.statut = 'approuve' AND (public.has_module_write('invoices') OR moi.admin)
  UNION ALL
  SELECT 'Paiements', 'Paiement à contrôler a posteriori', p.numero::text, p.beneficiaire || ' · ' || p.montant_execute::text || ' ' || p.devise,
         p.execute_saisi_le, 'paiements', p.id, 'Approbation de la facturation', NULL
    FROM public.paiements_fournisseur p, moi
   WHERE p.statut = 'execute' AND p.controle_resultat IS NULL AND (public.has_module_approve('invoices') OR moi.admin)
     AND moi.id IS DISTINCT FROM p.propose_par AND moi.id IS DISTINCT FROM p.execute_par
  UNION ALL
  SELECT 'Carburant', 'Mouvement de carburant à valider', m.numero::text, m.type::text || ' · ' || m.variation::text || ' L', m.saisi_le, 'fuel-stocks', m.id,
         'Écriture du carburant', NULL
    FROM public.mouvements_carburant m, moi
   WHERE m.statut = 'a_valider' AND (public.has_module_write('fuel') OR moi.admin) AND moi.id IS DISTINCT FROM m.saisi_par
  UNION ALL
  SELECT 'Carburant', 'Inventaire de cuve à valider', NULL::text, i.volume_mesure::text || ' L mesurés', i.cree_le, 'fuel-stocks', i.id,
         'Écriture du carburant', NULL
    FROM public.inventaires_carburant i, moi
   WHERE i.statut = 'a_valider' AND (public.has_module_write('fuel') OR moi.admin) AND moi.id IS DISTINCT FROM i.cree_par
  UNION ALL
  SELECT 'Exploitation', 'Clôture de poste à valider', to_char(p.date_poste, 'DD/MM/YYYY'), NULL::text, p.cloture_le, 'postes', p.id,
         'Écriture de la planification', NULL
    FROM public.postes p, moi
   WHERE p.statut = 'cloture' AND (public.has_module_write('planning') OR moi.admin) AND moi.id IS DISTINCT FROM p.cloture_par
  UNION ALL
  SELECT 'Maintenance', 'Remise en service à valider', i.numero::text, i.description::text, i.fin_le, 'interventions-loueur', i.id,
         'Écriture de la maintenance', NULL
    FROM public.interventions_loueur i, moi
   WHERE i.statut = 'terminee' AND (public.has_module_write('maintenance') OR moi.admin) AND moi.id IS DISTINCT FROM i.fin_saisie_par
  UNION ALL
  SELECT 'Tickets CBG', 'Écart de relevé à décider', r.reference::text, e.nature || coalesce(' · ' || e.detail, ''), r.importe_le, 'tickets-cbg', e.id,
         'Écriture des voyages', NULL
    FROM public.ecarts_releve_cbg e JOIN public.releves_cbg r ON r.id = e.releve_id, moi
   WHERE e.decision IS NULL AND e.nature <> 'concordant' AND (public.has_module_write('trips') OR moi.admin)
  UNION ALL
  -- T3-05 : le preparateur ne signe pas sa facture (garde de avancer_facture).
  SELECT 'Facturation', 'Facture à signer', f.numero::text, f.montant_ttc::text || ' ' || f.devise, f.soumise_le, 'invoices', f.id,
         'Directeur Général (director)', '#/invoices/' || f.id::text
    FROM public.factures f, moi
   WHERE f.statut = 'a_signer' AND moi.role = 'director' AND moi.id IS DISTINCT FROM f.prepare_par
  UNION ALL
  SELECT 'HSE', 'Action corrective en retard', coalesce(i.numero, s.numero)::text, a.libelle || ' · ' || a.responsable, a.echeance::timestamptz,
         CASE WHEN a.inspection_id IS NOT NULL THEN 'hse-prevention' ELSE 'incidents' END, a.id, 'Écriture des voyages (HSE)', NULL
    FROM public.actions_correctives a
    LEFT JOIN public.incidents i ON i.id = a.incident_id
    LEFT JOIN public.inspections s ON s.id = a.inspection_id, moi
   WHERE a.statut = 'ouverte' AND a.echeance < current_date AND (public.has_module_write('trips') OR moi.admin)
  UNION ALL
  SELECT 'HSE', 'Plan de prévention à signer', p.numero || ' v' || p.version, p.intervenant || ' · ' || p.perimetre, p.redige_le, 'hse-prevention', p.id,
         'Approbation des voyages (HSE)', NULL
    FROM public.plans_prevention p, moi
   WHERE p.statut = 'brouillon' AND p.valide_au >= current_date AND (public.has_module_approve('trips') OR moi.admin)
     AND moi.id IS DISTINCT FROM p.redige_par AND NOT (moi.id = ANY (p.contributeurs))
  UNION ALL
  SELECT 'Contrats',
         CASE WHEN e.echu THEN 'Contrat échu : renouvellement ou clôture à décider'
              WHEN e.nature_echeance = 'limite_preavis' THEN 'Préavis de contrat à décider'
              ELSE 'Échéance de contrat' END,
         e.reference::text,
         e.contrepartie || ' · ' || CASE WHEN e.nature_echeance = 'limite_preavis' THEN 'préavis jusqu''au ' ELSE 'fin le ' END
           || to_char(e.date_cle, 'DD/MM/YYYY') || CASE WHEN e.denonce_le IS NOT NULL THEN ' · dénoncé' ELSE '' END,
         e.date_alerte::timestamptz, 'contrats', NULL::uuid, 'Écriture des contrats', NULL
    FROM public.v_echeances_contrats e, moi
   WHERE e.a_signaler AND (public.has_module_write('contracts') OR moi.admin)
  UNION ALL
  SELECT 'Contrats', 'Clause contractuelle à décider', k.libelle,
         k.montant_propose_ht::text || ' ' || k.devise || ' HT · ' || to_char(k.periode_debut, 'MM/YYYY'),
         k.calcule_le, 'engagements', k.id, 'Écriture des contrats et de la facturation, ou approbation des contrats', NULL
    FROM public.calculs_clauses k, moi
   WHERE k.statut = 'propose'
     AND ((public.has_module_write('contracts') AND public.has_module_write('invoices')) OR public.has_module_approve('contracts') OR moi.admin)
  UNION ALL
  SELECT 'Budgets', 'Budget dépassé', b.numero, b.nature || coalesce(' · ' || b.site, '') || ' · ' || b.consommation_pct::text || ' % consommé',
         b.cree_le, 'budgets', NULL::uuid, 'Écriture des coûts', NULL
    FROM public.v_suivi_budgets b, moi
   WHERE b.depassement AND (public.has_module_write('costs') OR moi.admin)
  UNION ALL
  -- D-160 : dossiers du centre de controle affectes a moi (personne ou role).
  SELECT 'Centre de contrôle', 'Dossier affecté à traiter', d.numero, d.titre, coalesce(d.affecte_le, d.ouvert_le), 'alerts', d.id,
         coalesce(d.affecte_role, 'Personne désignée'), '#/alerts/' || d.id::text
    FROM public.dossiers_controle d, moi
   WHERE d.etat IN ('affecte', 'en_intervention')
     AND (d.affecte_a = moi.id OR (d.affecte_role IS NOT NULL AND d.affecte_role = moi.role))
  UNION ALL
  -- D-160 : resolutions a valider (capacite valider, separation respectee).
  SELECT 'Centre de contrôle', 'Résolution à valider', d.numero, d.titre, d.resolu_le, 'alerts', d.id,
         'Capacité « valider » du centre de contrôle', '#/alerts/' || d.id::text
    FROM public.dossiers_controle d, moi
   WHERE d.etat = 'resolu' AND public.centre_capacite('valider')
     AND NOT (d.separation_requise AND d.resolu_par IS NOT DISTINCT FROM moi.id)
  UNION ALL
  -- T3-04 : fiches soumises a valider (etat a_controler, seul etat que
  -- valider_fiche accepte), droit d'ecriture du module de la fiche, site,
  -- ecriture de l'exploitation en plus pour FAV, FCS, FPR (D-180 (3)) ;
  -- auteurs de la saisie exclus (T3-05).
  SELECT 'Fiches', 'Fiche à valider', f.numero, coalesce(public.fiche_code(f.type), f.type)
           || coalesce(' · saisie le ' || to_char(f.saisie_le AT TIME ZONE 'Africa/Conakry', 'DD/MM/YYYY HH24:MI'), '')
           || CASE WHEN coalesce(f.nb_ecarts, 0) > 0 THEN ' · ' || f.nb_ecarts || ' écart(s) au contrôle' ELSE '' END,
         coalesce(f.controle_le, f.saisie_le), 'fiches', f.id,
         'Écriture du module ' || public.fiche_module(f.type)
           || CASE WHEN f.type IN ('controle_avant_depart', 'cloture_poste', 'presence_poste') THEN ' et des voyages' ELSE '' END
           || ', autre personne que le saisisseur',
         '#/fiches/' || f.id::text
    FROM public.fiches_terrain f, moi
   WHERE f.etat = 'a_controler'
     AND public.has_module_write(public.fiche_module(f.type)) AND public.site_permis(f.site_id)
     AND (f.type NOT IN ('controle_avant_depart', 'cloture_poste', 'presence_poste') OR public.has_module_write('trips'))
     AND public.fiche_auteurs_separes(f.id, public.fiche_module(f.type))
  UNION ALL
  -- Fiche renvoyee en correction : a son saisisseur.
  SELECT 'Fiches', 'Fiche à corriger', f.numero, coalesce(public.fiche_code(f.type), f.type) || ' · renvoyée en correction',
         coalesce(f.donnees_modifiees_le, f.controle_le, f.saisie_le), 'fiches', f.id, 'Saisisseur de la fiche', '#/fiches/' || f.id::text
    FROM public.fiches_terrain f, moi
   WHERE f.etat = 'a_corriger' AND f.saisie_par = moi.id
  UNION ALL
  -- T3-04 : documents (D-137) : etape ouverte que je peux tenir, retour papier a controler.
  SELECT 'Documents',
         CASE a.geste WHEN 'viser' THEN 'Document à viser' WHEN 'signer' THEN 'Document à signer' ELSE 'Retour papier à contrôler' END,
         coalesce(d.document_number, d.reference_base, d.modele_code), coalesce(d.title, d.modele_code) || coalesce(' · ' || a.etape_libelle, ''),
         coalesce(CASE WHEN d.statut = 'retourne' THEN d.retour_le END, d.maj_le, d.genere_le), 'reports', d.id,
         coalesce(a.etape_role, 'Écriture du module ' || coalesce(d.module, '')),
         CASE WHEN d.fiche_id IS NOT NULL THEN '#/fiches/' || d.fiche_id::text || '?onglet=documents' ELSE '#/reports/' || d.id::text END
    FROM public.documents d
    CROSS JOIN LATERAL public.document_action_pour_moi(d.id) a
   WHERE d.statut IN ('genere', 'en_signature', 'retourne')
  UNION ALL
  -- T3-04 : tares proposees (valider_tare : administrateur, autre personne que le proposant).
  SELECT 'Pesée', 'Tare de référence à valider', v.registration, x.tare_tonnes::text || ' t' || coalesce(' · ' || x.motif, ''),
         x.propose_le, 'vehicles', x.id, 'Administrateur KOGON, autre personne que le proposant',
         '#/vehicles/' || x.vehicle_id::text || '?onglet=tare'
    FROM public.tare_references x JOIN public.vehicles v ON v.id = x.vehicle_id, moi
   WHERE x.statut = 'proposee' AND moi.admin AND public.tare_validable_par_moi(x.id)
  UNION ALL
  -- T3-04 : distances a valider (voyage livre avec releves, sans distance validee).
  SELECT 'Kilométrage', 'Distance à valider', t.reference, to_char(t.planned_date, 'DD/MM/YYYY') || ' · relevés saisis, distance non validée',
         (SELECT max(r.saisi_le) FROM public.v_releves_compteur r WHERE r.trip_id = t.id), 'kilometrage', t.id,
         'Écriture des contrats, autre personne que l''auteur des relevés', '#/kilometrage'
    FROM public.trips t, moi
   WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
     AND EXISTS (SELECT 1 FROM public.v_releves_compteur r WHERE r.trip_id = t.id)
     AND NOT EXISTS (SELECT 1 FROM public.distances_voyage d WHERE d.trip_id = t.id)
     AND public.distance_validable_par_moi(t.id)
  UNION ALL
  -- T3-04 : lignes de reconciliation bloquees, a examiner avant cloture.
  SELECT 'Facturation', 'Ligne de réconciliation à examiner', l.reference, array_to_string(l.anomalies, ', '),
         coalesce(r.actualisee_le, r.ouverte_le), 'reconciliation', l.id,
         CASE WHEN l.anomalies @> ARRAY['ticket_rectifie'] THEN 'Écriture de la facturation (facturable : approbateur distinct de l''auteur de la rectification)'
              ELSE 'Écriture de la facturation' END,
         '#/reconciliation/' || l.reconciliation_id::text
    FROM public.reconciliation_lignes l JOIN public.reconciliations r ON r.id = l.reconciliation_id
   WHERE r.statut = 'ouverte' AND public.statut_ligne(l.decision, l.anomalies) = 'a_examiner'
     AND public.has_module_write('invoices')
  UNION ALL
  -- T3-04 : anomalies de pesee (agir_anomalie_pesee) : examen par l'exploitation,
  -- cloture par la facturation, ni par celui qui a conclu ni par celui qui a soumis.
  SELECT 'Pesée', 'Anomalie de pesée à examiner', a.categorie, a.gravite || ' · ' || a.description,
         a.cree_le, 'tickets-cbg', a.id, 'Écriture des voyages', '#/tickets-cbg/anomalies'
    FROM public.anomalies_pesee a
   WHERE a.statut IN ('ouverte', 'en_examen', 'verification_demandee', 'justifiee', 'erreur_cbg_signalee')
     AND public.has_module_write('trips') AND public.site_permis(a.site_id)
  UNION ALL
  SELECT 'Pesée', 'Anomalie de pesée à clôturer', a.categorie, a.gravite || ' · ' || a.description,
         a.soumis_le, 'tickets-cbg', a.id, 'Écriture de la facturation, autre personne que celles qui ont conclu et soumis',
         '#/tickets-cbg/anomalies'
    FROM public.anomalies_pesee a
   WHERE a.statut = 'soumise_validation' AND public.anomalie_cloturable_par_moi(a.id)
  UNION ALL
  -- T3-04 : ecarts de rotation FER a traiter (traiter_ecart_rotation).
  SELECT 'Voyages', 'Écart de rotation (FER) à traiter', e.numero, e.type_ecart || coalesce(' · ' || e.constate, ''),
         e.enregistre_le, 'trips', e.trip_id, 'Écriture des voyages, autre personne que le saisisseur de la fiche',
         '#/trips/' || e.trip_id::text || '?onglet=dossier'
    FROM public.ecarts_rotation e, moi
   WHERE e.statut = 'a_traiter' AND (public.has_module_write('trips') OR moi.admin) AND public.voyage_permis(e.trip_id)
     AND (e.fiche_id IS NULL OR public.fiche_auteurs_separes(e.fiche_id, 'trips'))
  UNION ALL
  -- T3-03 : rotations acceptees d'une facture emise, a cloturer (geste humain).
  SELECT 'Facturation', 'Rotations à clôturer (facture émise)', f.numero, count(*)::text || ' voyage(s) accepté(s) à clôturer',
         f.emise_le, 'invoices', f.id, 'Écriture de la facturation', '#/invoices/' || f.id::text
    FROM public.factures f
    JOIN public.reconciliation_lignes l ON l.reconciliation_id = f.reconciliation_id
    JOIN public.trips t ON t.id = l.trip_id
   WHERE f.type = 'facture' AND f.statut = 'emise' AND t.etat = 'ACCEPTED'
     AND public.statut_ligne(l.decision, l.anomalies) = 'facturable'
     AND public.has_module_write('invoices')
   GROUP BY f.id, f.numero, f.emise_le
  )
  SELECT x.categorie, x.objet, x.reference, x.detail, x.depuis, x.ecran, x.objet_id, x.role_attendu, x.lien,
         CASE WHEN x.depuis IS NULL THEN NULL ELSE greatest(0, floor(extract(epoch FROM (now() - x.depuis)) / 3600))::integer END
    FROM file x;
$$;

COMMENT ON FUNCTION public.mes_validations() IS
  'D-056, D-160, T3-04/T3-05 : elements en attente d''une decision de l''appelant, calcules a la lecture (RLS, droits, separation) ; aucune action.';
REVOKE EXECUTE ON FUNCTION public.mes_validations() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mes_validations() TO authenticated;
