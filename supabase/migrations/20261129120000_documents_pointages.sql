/*
  # Documents : lignes de pointage des engins (D-131)

  `generer_document` inclut desormais les lignes de `pointages_engins`
  rattachees a la fiche (engin, index, heures, arrets, observations), en
  plus des rotations et du carburant. Les documents vierges restent sans
  donnees ; le rendu imprimable affiche la grille a remplir.
*/
CREATE OR REPLACE FUNCTION public.generer_document(
  p_modele text, p_fiche uuid DEFAULT NULL, p_objet_type text DEFAULT NULL,
  p_objet_id uuid DEFAULT NULL, p_motif text DEFAULT NULL, p_vierge boolean DEFAULT false
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  m public.documents_modeles;
  f public.fiches_terrain;
  d jsonb;
  v_site uuid; v_module text; v_id uuid; v_ref text; v_fiche uuid := p_fiche;
BEGIN
  f := NULL;
  SELECT * INTO m FROM public.documents_modeles WHERE code = p_modele AND actif ORDER BY version DESC LIMIT 1;
  IF NOT FOUND THEN RAISE EXCEPTION 'Modele documentaire inconnu' USING ERRCODE = 'P0002'; END IF;
  v_module := m.module;
  IF NOT (public.has_module_view(m.module) OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit de lecture sur le module % requis', m.module USING ERRCODE = '42501';
  END IF;
  IF v_fiche IS NOT NULL THEN
    SELECT * INTO f FROM public.fiches_terrain WHERE id = v_fiche;
    IF NOT FOUND THEN RAISE EXCEPTION 'Fiche introuvable' USING ERRCODE = 'P0002'; END IF;
    v_site := f.site_id;
    IF v_site IS NOT NULL AND NOT public.site_permis(v_site) THEN
      RAISE EXCEPTION 'Fiche hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
  END IF;
  IF p_objet_type = 'voyage' AND p_objet_id IS NOT NULL THEN
    SELECT departure_site_id INTO v_site FROM public.trips WHERE id = p_objet_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Voyage introuvable' USING ERRCODE = 'P0002'; END IF;
    IF NOT public.voyage_permis(p_objet_id) THEN
      RAISE EXCEPTION 'Voyage hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
    v_module := 'trips';
  END IF;

  d := jsonb_build_object(
    'societe', public.document_societe(),
    'vierge', coalesce(p_vierge, false),
    'modele', jsonb_build_object('code', m.code, 'version', m.version, 'nom', m.nom, 'famille', m.famille),
    'fiche', CASE WHEN f.id IS NULL OR p_vierge THEN NULL ELSE jsonb_build_object(
      'id', f.id, 'numero', f.numero, 'type', f.type, 'date_fiche', f.date_fiche,
      'etat', f.etat, 'agent', f.agent, 'site', (SELECT name FROM public.sites WHERE id = f.site_id),
      'shift', (SELECT display_name FROM public.work_shifts WHERE id = f.shift_id),
      'camion', (SELECT registration FROM public.vehicles WHERE id = f.vehicle_id),
      'chauffeur', (SELECT name FROM public.drivers WHERE id = f.driver_id),
      'contenu', f.contenu,
      'lignes', CASE f.type
        WHEN 'rotations' THEN (SELECT coalesce(jsonb_agg(to_jsonb(l)), '[]'::jsonb) FROM public.fiches_rotations_lignes l WHERE l.fiche_id = f.id)
        WHEN 'carburant' THEN (SELECT coalesce(jsonb_agg(to_jsonb(l)), '[]'::jsonb) FROM public.fiches_carburant_lignes l WHERE l.fiche_id = f.id)
        WHEN 'pointage_engins' THEN (SELECT coalesce(jsonb_agg(to_jsonb(p) || jsonb_build_object('engin', (SELECT v.registration FROM public.vehicles v WHERE v.id = p.vehicle_id))), '[]'::jsonb) FROM public.pointages_engins p WHERE p.fiche_id = f.id)
        ELSE '[]'::jsonb END) END,
    'voyage', CASE WHEN p_objet_type = 'voyage' AND p_objet_id IS NOT NULL AND NOT p_vierge THEN (
      SELECT jsonb_build_object(
        'id', t.id, 'reference', t.reference, 'date', t.planned_date, 'etat', t.etat,
        'camion', v.registration, 'chauffeur', dr.name, 'depart', sd.name, 'arrivee', sa.name,
        'net', coalesce(t.net_weight_reception, t.net_weight, t.load_weight),
        'tonnes_acceptees', t.accepted_tonnage, 'tare', t.tare_reference_tonnes,
        'ticket', k.ticket, 'ticket_net', k.net, 'ticket_brut', k.brut, 'ticket_tare', k.tare)
      FROM public.trips t LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
      LEFT JOIN public.drivers dr ON dr.id = t.driver_id
      LEFT JOIN public.sites sd ON sd.id = t.departure_site_id
      LEFT JOIN public.sites sa ON sa.id = t.arrival_site_id
      LEFT JOIN public.tickets_pesee_cbg k ON k.trip_id = t.id
      WHERE t.id = p_objet_id) ELSE NULL END,
    'periode', jsonb_build_object('debut', current_date, 'fin', current_date)
  );

  v_ref := public.document_reference('DOC');
  INSERT INTO public.documents (document_number, document_type, title, reference_type, reference_id,
    modele_code, modele_version, famille, module, site_id, fiche_id, orientation, donnees, hash_contenu, genere_par, motif)
  VALUES (v_ref, m.code, m.nom, p_objet_type, p_objet_id, m.code, m.version, m.famille, v_module, v_site,
    v_fiche, m.orientation, d, public.document_hash(d), auth.uid(), nullif(btrim(coalesce(p_motif, '')), ''))
  RETURNING id INTO v_id;

  INSERT INTO public.documents_journal(document_id, action, apres, motif, auteur)
  VALUES (v_id, 'genere', jsonb_build_object('reference', v_ref, 'modele', m.code, 'vierge', coalesce(p_vierge, false)), p_motif, auth.uid());

  INSERT INTO public.notifications(user_id, notification_type, title, message, reference_type, reference_id)
  SELECT pr.id, 'document', 'Document a viser', 'Le document ' || v_ref || ' (' || m.nom || ') attend votre visa.',
         'document', v_id
    FROM public.profiles pr
   WHERE pr.status = 'active' AND pr.role::text = (
     SELECT c.role_requis FROM public.documents_circuits c
      WHERE c.modele_code = m.code AND c.modele_version = m.version ORDER BY c.ordre LIMIT 1);

  RETURN jsonb_build_object('id', v_id, 'reference', v_ref, 'statut', 'genere', 'hash', public.document_hash(d));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.generer_document(text, uuid, text, uuid, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.generer_document(text, uuid, text, uuid, text, boolean) TO authenticated;