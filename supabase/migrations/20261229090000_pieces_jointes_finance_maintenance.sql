/*
  D-254 (lot gestion des modules J1/J2) : pieces justificatives (D-083)
  etendues a quatre pieces d'argent ou de maintenance qui n'en avaient pas :
  facture CBG ou avoir (`facture`, module invoices), facture du loueur
  (`facture_fournisseur`, module contracts), paiement fournisseur
  (`paiement_fournisseur`, module invoices) et ordre de travail
  (`ordre_travail`, module maintenance).

  Additive : contrainte de type d'objet elargie, `piece_resoudre_objet` et
  `piece_objet_lisible` reprises de 20261217090000 avec les quatre branches
  ajoutees. Le perimetre reprend les regles existantes (D-225 :
  facture_site_permise, facture_fournisseur_site_permise,
  paiement_fournisseur_site_permis ; ordre_travail_permis). L'ecriture reste
  celle de enregistrer_piece_jointe / confirmer / annuler (droit d'ecriture
  du module renvoye, aucune suppression).
*/


DO $$
DECLARE c record;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.pieces_jointes'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) LIKE '%objet_type%' LOOP
    EXECUTE format('ALTER TABLE public.pieces_jointes DROP CONSTRAINT %I', c.conname);
  END LOOP;
END $$;
ALTER TABLE public.pieces_jointes ADD CONSTRAINT pieces_jointes_objet_type_check
  CHECK (objet_type IN ('voyage', 'ticket_pesee_cbg', 'releve_compteur', 'releve_cbg',
                        'livraison_carburant_cbg', 'document',
                        'pneu', 'pneu_inspection', 'pneu_intervention', 'cachet', 'fiche', 'evenement_operationnel',
                        'plan_site',
                        'facture', 'facture_fournisseur', 'paiement_fournisseur', 'ordre_travail'));

-- piece_resoudre_objet : reprise de 20261217090000, types D-254 ajoutes.
CREATE OR REPLACE FUNCTION public.piece_resoudre_objet(
  p_objet_type text, p_objet_id uuid,
  OUT trouve boolean, OUT module text, OUT site_id uuid, OUT permis boolean
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_dep uuid; v_arr uuid; v_tire_ligne public.tires; v_veh uuid; v_statut text;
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
  END IF;
  permis := coalesce(permis, false);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) TO service_role;

-- piece_objet_lisible : reprise de 20261217090000, types D-254 ajoutes.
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
  END IF;
  RETURN false;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) TO authenticated, service_role;
