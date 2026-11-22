/*
  # Voyages : acceptation des tonnes par le rapprochement (D-148)

  Changements I1, I3, I4, I5 de docs/SIGTB_INTERCONNEXION_VOYAGES_2026_11_22.md,
  decisions D-142 (1) et (2), D-151 (base = net CBG), D-138, D-145.
  Chaque fonction est reprise de sa DERNIERE definition (fichier cite en tete
  de section) ; seuls les points marques « D-148 » changent.

  I1. L'acceptation des tonnes devient la decision de rapprochement :
    - decider_ligne_reconciliation : une ligne declaree « facturable » d'une
      reconciliation en base « recu » (valeur CBG, D-096, D-151) fait passer le
      voyage livre (DELIVERED) a ACCEPTED avec le tonnage retenu de la ligne,
      par avancer_voyage (fonction du cycle, garde trips_garde_cycle
      respectee), dans la meme transaction ; « exclue » n'accepte rien ; un
      voyage deja accepte ou cloture reste tel quel.
    - avancer_voyage : le passage a ACCEPTED n'est plus admis hors de cette
      decision (drapeau transactionnel sigtb.acceptation_rapprochement pose
      par decider_ligne_reconciliation) ; le journal du voyage porte la ligne
      et la reconciliation de la decision.
    - ouvrir_reconciliation : la base « accepte » n'est plus admise pour une
      nouvelle reconciliation (elle serait circulaire) ; les reconciliations
      existantes ne changent pas.
    - actualiser_reconciliation : nouvelle anomalie bloquante mais forcable
      acceptation_ecart : voyage accepte par un rapprochement dont le tonnage
      accepte differe du tonnage de base actuel (ticket rectifie, releve CBG
      corrige). L'acceptation n'est jamais retiree en silence ; la ligne
      repasse a examiner et l'ecart est visible.
  I3. controler_facture_fournisseur (unite heure) : seuls les pointages des
      fiches validees ou archivees comptent ; les heures des autres fiches
      (non validees ou annulees) sont signalees au constat, jamais comptees.
      Aucun pointage hors fiche n'existe (pointages_engins.fiche_id NOT NULL).
  I4. actualiser_reconciliation : l'anomalie sans_fiche reconnait une FR
      validee du cycle D-138 couvrant le voyage (avec ou sans ticket) et une
      justification d'absence en vigueur (justifications_absence_fiche) ; la
      classe « ticket sans fiche terrain » de rapprocher_pesees (fiche de
      l'agent KOGON, D-145) n'est pas touchee.
  I5. Plus de poids KOGON (net_weight / load_weight de la « pesee au depart »)
      comme valeur de repli : consolidation_production (tonnes livrees) et
      etat_mensuel_production_donnees (tonnes declarees = releve de l'agent
      seulement). La valeur officielle reste CBG ; le releve de l'agent n'est
      qu'une source de controle.

  Additive et idempotente (CREATE OR REPLACE ; aucune table, aucune ligne
  modifiee ; les droits EXECUTE existants sont conserves).
*/

-- =====================================================================
-- ligne_bloquee : reprise de 20261121180000 ; D-148 : acceptation_ecart
-- bloque (decision humaine requise) mais reste forcable.
-- =====================================================================
CREATE OR REPLACE FUNCTION public.ligne_bloquee(p_anomalies text[])
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT p_anomalies && ARRAY['base_absente', 'litige', 'rejet', 'ecart_hors_tolerance',
    'ecart_double_pesee', 'sans_double_pesee', 'sans_ticket_cbg', 'ticket_rectifie',
    'ticket_double', 'non_accepte', 'net_superieur_capacite',
    'releve_cbg_ambigu', 'ecart_releve_cbg', 'anomalie_pesee_ouverte', 'sans_releve_cbg', 'releve_non_rapproche',
    'acceptation_ecart'];
$$;

-- =====================================================================
-- avancer_voyage : reprise de 20261111090000 (seule definition) ; D-148 :
-- ACCEPTED seulement depuis decider_ligne_reconciliation.
-- =====================================================================
CREATE OR REPLACE FUNCTION public.avancer_voyage(
  p_trip_id uuid,
  p_etat text,
  p_survenu_le timestamptz DEFAULT now(),
  p_note text DEFAULT NULL,
  p_donnees jsonb DEFAULT '{}'::jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v public.trips;
  v_dernier timestamptz;
  v_brut numeric;
  v_tare numeric;
  v_net numeric;
  v_accepte numeric;
  v_ticket text := nullif(btrim(coalesce(p_donnees ->> 'ticket', '')), '');
  v_fiche text := nullif(btrim(coalesce(p_donnees ->> 'fiche', '')), '');
  -- D-148 : drapeau transactionnel pose par decider_ligne_reconciliation.
  v_rapprochement boolean := p_etat = 'ACCEPTED'
    AND coalesce(current_setting('sigtb.acceptation_rapprochement', true), '') = 'on';
BEGIN
  IF NOT (public.has_module_write('trips') OR public.is_admin() OR v_rapprochement) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les voyages requis' USING ERRCODE = '42501';
  END IF;
  IF p_etat = 'ACCEPTED' AND NOT v_rapprochement THEN
    RAISE EXCEPTION 'Acceptation du tonnage par la decision « facturable » de la reconciliation seulement (D-148)'
      USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v FROM public.trips WHERE id = p_trip_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Voyage introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.transition_voyage_autorisee(v.etat, p_etat) THEN
    RAISE EXCEPTION 'Transition non autorisee : % vers %', v.etat, p_etat USING ERRCODE = '22023';
  END IF;

  IF p_survenu_le IS NULL OR p_survenu_le > now() + interval '5 minutes' THEN
    RAISE EXCEPTION 'Heure de l''evenement absente ou dans le futur' USING ERRCODE = '22023';
  END IF;
  SELECT max(survenu_le) INTO v_dernier FROM public.trip_events
   WHERE trip_id = p_trip_id AND etat_avant IS NOT NULL;
  IF v_dernier IS NOT NULL AND p_survenu_le < v_dernier THEN
    RAISE EXCEPTION 'Heure anterieure au dernier evenement du voyage' USING ERRCODE = '22023';
  END IF;

  IF p_etat = 'ASSIGNED' AND (v.vehicle_id IS NULL OR v.driver_id IS NULL) THEN
    RAISE EXCEPTION 'Camion et chauffeur requis pour affecter le voyage' USING ERRCODE = '22023';
  END IF;
  IF p_etat IN ('INTERRUPTED', 'CANCELLED', 'DISPUTED', 'REJECTED') AND coalesce(trim(p_note), '') = '' THEN
    RAISE EXCEPTION 'Motif obligatoire' USING ERRCODE = '22023';
  END IF;

  IF p_etat IN ('WEIGHED_OUT', 'WEIGHED_IN') THEN
    v_brut := (p_donnees ->> 'brut')::numeric;
    v_tare := (p_donnees ->> 'tare')::numeric;
    IF v_brut IS NULL OR v_tare IS NULL OR v_brut <= v_tare OR v_tare < 0 THEN
      RAISE EXCEPTION 'Pesee incoherente : brut et tare requis, brut superieur a la tare' USING ERRCODE = '22023';
    END IF;
    v_net := v_brut - v_tare;
    IF v_ticket IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.trip_events e
      WHERE e.donnees ? 'ticket' AND e.donnees ->> 'ticket' = v_ticket AND e.trip_id <> p_trip_id
    ) THEN
      RAISE EXCEPTION 'Ticket de pesee % deja utilise sur un autre voyage', v_ticket USING ERRCODE = '23505';
    END IF;
  END IF;

  IF p_etat = 'ACCEPTED' THEN
    -- D-148 : tonnage retenu de la ligne de reconciliation, aucun repli.
    v_accepte := (p_donnees ->> 'accepte')::numeric;
    IF v_accepte IS NULL OR v_accepte < 0 THEN
      RAISE EXCEPTION 'Tonnage retenu de la reconciliation requis' USING ERRCODE = '22023';
    END IF;
  END IF;

  PERFORM set_config('sigtb.transition_voyage', 'on', true);
  UPDATE public.trips SET
    etat = p_etat,
    etat_modifie_le = now(),
    gross_weight = CASE WHEN p_etat = 'WEIGHED_OUT' THEN v_brut ELSE gross_weight END,
    tare_weight = CASE WHEN p_etat = 'WEIGHED_OUT' THEN v_tare ELSE tare_weight END,
    net_weight = CASE WHEN p_etat = 'WEIGHED_OUT' THEN v_net ELSE net_weight END,
    load_weight = CASE WHEN p_etat = 'WEIGHED_OUT' THEN v_net ELSE load_weight END,
    net_weight_reception = CASE WHEN p_etat = 'WEIGHED_IN' THEN v_net ELSE net_weight_reception END,
    accepted_tonnage = CASE WHEN p_etat = 'ACCEPTED' THEN v_accepte ELSE accepted_tonnage END,
    actual_departure_time = CASE WHEN p_etat = 'IN_TRANSIT' AND actual_departure_time IS NULL
                                 THEN p_survenu_le ELSE actual_departure_time END,
    actual_arrival_time = CASE WHEN p_etat = 'AT_DESTINATION' THEN p_survenu_le ELSE actual_arrival_time END
  WHERE id = p_trip_id;
  INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, auteur, note, donnees)
  VALUES (p_trip_id, v.etat, p_etat, p_survenu_le, auth.uid(), nullif(trim(p_note), ''),
          (CASE WHEN v_net IS NOT NULL THEN jsonb_build_object('brut', v_brut, 'tare', v_tare, 'net', v_net)
                WHEN v_accepte IS NOT NULL THEN jsonb_build_object('accepte', v_accepte)
                  || jsonb_strip_nulls(jsonb_build_object(
                       'ligne_reconciliation', p_donnees ->> 'ligne_reconciliation',
                       'reconciliation', p_donnees ->> 'reconciliation'))
                ELSE '{}'::jsonb END)
          || jsonb_strip_nulls(jsonb_build_object('fiche', v_fiche,
               'ticket', CASE WHEN v_net IS NOT NULL THEN v_ticket END)));
  PERFORM set_config('sigtb.transition_voyage', 'off', true);
END;
$$;

-- =====================================================================
-- decider_ligne_reconciliation : reprise de 20261121190000 ; D-148 :
-- « facturable » en base « recu » accepte le voyage livre avec le tonnage
-- retenu, par avancer_voyage, dans la meme transaction.
-- =====================================================================
CREATE OR REPLACE FUNCTION public.decider_ligne_reconciliation(p_ligne_id uuid, p_decision text, p_motif text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE l public.reconciliation_lignes; e public.v_tickets_pesee_cbg_effectifs; v_rect uuid;
  v_base text; v_etat text; v_dernier timestamptz;
BEGIN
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
$$;

-- =====================================================================
-- ouvrir_reconciliation : reprise de 20261121160000 ; D-148 : la base
-- « accepte » n'est plus admise (l'acceptation decoule de la decision).
-- =====================================================================
CREATE OR REPLACE FUNCTION public.ouvrir_reconciliation(
  p_contrat_id uuid,
  p_debut date,
  p_fin date,
  p_base text,
  p_tolerance numeric,
  p_site_depart uuid DEFAULT NULL,
  p_site_arrivee uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  c public.contrats;
  v_id uuid;
BEGIN
  IF NOT public.has_module_write('invoices') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la facturation requis' USING ERRCODE = '42501';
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
$$;

-- =====================================================================
-- actualiser_reconciliation : reprise de 20261201150000 ; D-148 :
-- sans_fiche reconnait la FR validee (D-138) et la justification d'absence
-- (I4) ; acceptation_ecart (I1). Le reste est inchange.
-- =====================================================================
CREATE OR REPLACE FUNCTION public.actualiser_reconciliation(p_id uuid)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE r public.reconciliations; n integer;
BEGIN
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
$$;

-- =====================================================================
-- controler_facture_fournisseur : reprise de 20261115150000 ; D-148 (I3).
-- =====================================================================
CREATE OR REPLACE FUNCTION public.controler_facture_fournisseur(p_id uuid)
RETURNS numeric
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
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
BEGIN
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
  SELECT v.id INTO v_version FROM public.contrat_versions v
  WHERE v.contrat_id = f.contrat_id AND v.date_effet <= f.periode_fin ORDER BY v.numero DESC LIMIT 1;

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
      -- Tarif de l'engin : par engin d'abord, puis categorie (D-033).
      SELECT t.prix, t.unite, t.km_retour_vide_facturable INTO v_taux, v_unite, v_retour
        FROM public.contrat_tarifs t
       WHERE t.version_id = v_version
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
         WHERE version_id = v_version AND engin IS NULL AND categorie_materiel IS NULL;
      END IF;

      IF v_unite = 'heure' THEN
        -- D-148 (I3) : seuls les pointages des fiches validees (ou archivees
        -- apres validation) comptent ; les autres sont signales, jamais comptes.
        SELECT sum(p.heures_marche) FILTER (WHERE fi.etat IN ('validee', 'archivee')),
               sum(p.heures_marche) FILTER (WHERE fi.etat NOT IN ('validee', 'archivee'))
          INTO v_quantite, v_hors
          FROM public.pointages_engins p
          JOIN public.fiches_terrain fi ON fi.id = p.fiche_id
         WHERE p.vehicle_id = l.vehicle_id AND fi.date_fiche BETWEEN f.periode_debut AND f.periode_fin;
        SELECT sum(heures) INTO v_arret FROM public.heures_immobilisation(f.periode_debut::timestamptz, (f.periode_fin + 1)::timestamptz) h
        WHERE h.vehicle_id = l.vehicle_id AND h.imputation = 'loueur';
        IF v_quantite IS NULL THEN v_constat := 'Aucun pointage valide sur la periode : heures non verifiables'; END IF;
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
         WHERE t.vehicle_id = l.vehicle_id AND t.planned_date BETWEEN f.periode_debut AND f.periode_fin
           AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED');
        IF v_livres = 0 THEN
          v_constat := 'Aucun voyage livre sur la periode : kilometres non verifiables';
        ELSIF v_valides < v_livres THEN
          v_constat := format('%s voyage(s) livre(s) sans distance validee : kilometres non verifiables', v_livres - v_valides);
        ELSIF v_retour IS NULL THEN
          v_constat := 'Regle du retour a vide non renseignee au tarif : kilometres non verifiables';
        ELSIF v_retour AND v_sans_retour > 0 THEN
          v_constat := format('%s voyage(s) sans distance de retour validee : kilometres non verifiables', v_sans_retour);
        ELSE
          v_quantite := v_charge + CASE WHEN v_retour THEN coalesce(v_retour_km, 0) ELSE 0 END;
        END IF;
      ELSIF v_unite IS NOT NULL THEN
        v_constat := concat_ws(' ; ', v_constat,
          format('Unite %s du tarif : controle automatique non prevu', v_unite));
      END IF;

      IF v_taux IS NULL THEN
        v_constat := concat_ws(' ; ', v_constat, 'Tarif du contrat introuvable pour cet engin');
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
      montant_attendu = CASE WHEN v_quantite IS NOT NULL AND v_taux IS NOT NULL THEN round(v_quantite * v_taux, 2) END,
      ecart = CASE WHEN v_quantite IS NOT NULL AND v_taux IS NOT NULL THEN round(l.montant_facture - v_quantite * v_taux, 2) END,
      constat = v_constat
    WHERE id = l.id;
  END LOOP;

  UPDATE public.factures_fournisseur SET
    statut = 'controlee', controle_le = now(), controle_par = auth.uid(),
    montant_attendu = (SELECT sum(montant_attendu) FROM public.factures_fournisseur_lignes WHERE facture_id = p_id),
    ecart_total = (SELECT sum(ecart) FROM public.factures_fournisseur_lignes WHERE facture_id = p_id),
    montant_reclame = (SELECT coalesce(sum(ecart) FILTER (WHERE ecart > 0), 0) FROM public.factures_fournisseur_lignes WHERE facture_id = p_id)
  WHERE id = p_id;
  RETURN (SELECT montant_reclame FROM public.factures_fournisseur WHERE id = p_id);
END;
$$;

-- =====================================================================
-- consolidation_production : reprise de 20261128110000 ; D-148 (I5) :
-- tonnage livre = accepte, sinon net de reception (ticket CBG) ; plus de
-- repli sur le poids KOGON au depart.
-- =====================================================================
CREATE OR REPLACE FUNCTION public.consolidation_production(
  p_debut date, p_fin date, p_site uuid DEFAULT NULL
)
RETURNS TABLE (
  dimension text, cle text, libelle text,
  tonnes_provisoires numeric, tonnes_validees numeric, tonnes_livrees numeric,
  voyages integer, voyages_valides integer, voyages_sans_poids integer,
  source text, fiabilite text, periode_debut date, periode_fin date, detail text
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $fn$
WITH base AS (
  SELECT t.id, t.planned_date AS jour, t.etat,
         t.vehicle_id, t.driver_id, t.shift_id,
         t.departure_site_id, t.arrival_site_id, v.contrat_id,
         coalesce(t.accepted_tonnage, t.net_weight_reception) AS tonnes,
         t.accepted_tonnage AS tonnes_validees,
         (t.etat IN ('ACCEPTED', 'CLOSED') AND t.accepted_tonnage IS NOT NULL) AS valide
    FROM public.trips t
    LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
   WHERE t.planned_date BETWEEN p_debut AND p_fin
     AND (p_site IS NULL OR t.departure_site_id = p_site)
     AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED', 'REJECTED')
),
lignes AS (
  SELECT 'camion'::text AS dimension, b.vehicle_id::text AS cle,
         coalesce(v.registration, 'Camion non renseigne') AS libelle,
         b.tonnes, b.tonnes_validees, b.valide
    FROM base b LEFT JOIN public.vehicles v ON v.id = b.vehicle_id
  UNION ALL
  SELECT 'chauffeur', b.driver_id::text,
         coalesce(d.name, 'Chauffeur non renseigne'),
         b.tonnes, b.tonnes_validees, b.valide
    FROM base b LEFT JOIN public.drivers d ON d.id = b.driver_id
  UNION ALL
  SELECT 'contrat', b.contrat_id::text,
         coalesce(c.reference || ' - ' || c.intitule, 'Contrat non renseigne'),
         b.tonnes, b.tonnes_validees, b.valide
    FROM base b LEFT JOIN public.contrats c ON c.id = b.contrat_id
  UNION ALL
  SELECT 'destination', b.arrival_site_id::text,
         coalesce(sa.name, 'Destination non renseignee'),
         b.tonnes, b.tonnes_validees, b.valide
    FROM base b LEFT JOIN public.sites sa ON sa.id = b.arrival_site_id
  UNION ALL
  SELECT 'jour', to_char(b.jour, 'YYYY-MM-DD'),
         to_char(b.jour, 'DD/MM/YYYY'),
         b.tonnes, b.tonnes_validees, b.valide
    FROM base b
  UNION ALL
  SELECT 'shift', b.shift_id::text,
         coalesce(ws.display_name, 'Shift non renseigne'),
         b.tonnes, b.tonnes_validees, b.valide
    FROM base b LEFT JOIN public.work_shifts ws ON ws.id = b.shift_id
  UNION ALL
  SELECT 'site', b.departure_site_id::text,
         coalesce(sd.name, 'Site non renseigne'),
         b.tonnes, b.tonnes_validees, b.valide
    FROM base b LEFT JOIN public.sites sd ON sd.id = b.departure_site_id
  UNION ALL
  SELECT 'total', 'total', 'Tout le perimetre',
         b.tonnes, b.tonnes_validees, b.valide
    FROM base b
)
SELECT l.dimension, l.cle, l.libelle,
       sum(l.tonnes) FILTER (WHERE NOT l.valide) AS tonnes_provisoires,
       sum(l.tonnes_validees) FILTER (WHERE l.valide) AS tonnes_validees,
       sum(l.tonnes) AS tonnes_livrees,
       count(*)::integer AS voyages,
       count(*) FILTER (WHERE l.valide)::integer AS voyages_valides,
       count(*) FILTER (WHERE l.tonnes IS NULL)::integer AS voyages_sans_poids,
       'trips (etats livre, accepte, cloture, en litige, rejete) ; tonnage accepte, sinon net de reception, sinon net, sinon charge'::text AS source,
       CASE
         WHEN count(*) = 0 THEN 'sans_donnees'
         WHEN count(*) FILTER (WHERE l.tonnes IS NULL) = count(*) THEN 'sans_donnees'
         WHEN count(*) FILTER (WHERE l.tonnes IS NULL) > 0 THEN 'partielle'
         ELSE 'mesure'
       END::text AS fiabilite,
       p_debut, p_fin,
       concat_ws(' ; ',
         count(*) FILTER (WHERE l.tonnes IS NULL) || ' voyage(s) sans poids',
         count(*) FILTER (WHERE l.valide) || ' voyage(s) valide(s)',
         count(*) FILTER (WHERE NOT l.valide) || ' voyage(s) provisoire(s)'
       ) AS detail
  FROM lignes l
 GROUP BY l.dimension, l.cle, l.libelle
 ORDER BY l.dimension, l.libelle;
$fn$;

-- =====================================================================
-- etat_mensuel_production_donnees : reprise de 20261201160000 ; D-148 (I5) :
-- tonnes declarees = releve de l'agent KOGON (source de controle, D-145)
-- seulement ; plus de repli sur le poids KOGON au depart.
-- =====================================================================
CREATE OR REPLACE FUNCTION public.etat_mensuel_production_donnees(
  p_site uuid, p_du date, p_au date, p_sections jsonb,
  OUT o_corps jsonb, OUT o_nb integer)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_dims jsonb; v_tot jsonb; v_info jsonb;
BEGIN
  WITH v AS (
    SELECT t.id, t.planned_date AS jour, t.vehicle_id, t.driver_id, t.shift_id, t.arrival_site_id,
           kg.net AS declarees,
           coalesce(rp.net_cbg, tk.net) AS documentees,
           coalesce(rp.ticket, tk.ticket) AS ticket,
           CASE WHEN rl.statut IS NULL THEN t.accepted_tonnage
                WHEN rl.statut = 'facturable' THEN rl.tonnage_base END AS retenues,
           (rl.statut IS NULL) AS hors_reconciliation,
           (coalesce(rl.statut IN ('a_examiner', 'exclue'), false)
            OR EXISTS (SELECT 1 FROM public.anomalies_pesee ap
                        WHERE (ap.trip_id = t.id OR t.id = ANY (ap.trips_concernes))
                          AND ap.statut <> 'cloturee')) AS en_anomalie
      FROM public.trips t
      LEFT JOIN LATERAL (
        SELECT coalesce(k.net, k.brut - k.tare) AS net
          FROM public.releves_terrain_kogon k
         WHERE k.trip_id = t.id
           AND NOT EXISTS (SELECT 1 FROM public.releves_terrain_kogon k2 WHERE k2.remplace_id = k.id)
         ORDER BY k.saisi_le DESC, k.id LIMIT 1) kg ON true
      LEFT JOIN LATERAL (
        SELECT x.net_cbg, x.ticket
          FROM public.v_rapprochements_pesee_courants x
          JOIN public.releves_cbg r ON r.id = x.releve_id AND r.annule_le IS NULL
         WHERE x.trip_id = t.id AND x.ligne_id IS NOT NULL
         ORDER BY x.passe_le DESC, x.id LIMIT 1) rp ON true
      LEFT JOIN public.v_tickets_pesee_cbg_effectifs tk ON tk.trip_id = t.id
      LEFT JOIN LATERAL (
        SELECT x.tonnage_base, public.statut_ligne(x.decision, x.anomalies) AS statut
          FROM public.reconciliation_lignes x
          JOIN public.reconciliations r ON r.id = x.reconciliation_id
         WHERE x.trip_id = t.id
         ORDER BY (r.statut = 'cloturee') DESC,
                  coalesce(r.cloturee_le, r.actualisee_le, r.ouverte_le) DESC, x.id
         LIMIT 1) rl ON true
     WHERE t.departure_site_id = p_site
       AND t.planned_date BETWEEN p_du AND p_au
       AND t.etat IN ('ACCEPTED', 'CLOSED')
  ),
  lignes AS (
    SELECT 'camion'::text AS dim, v.vehicle_id::text AS cle,
           coalesce(ve.registration, 'Camion non renseigne') AS libelle,
           coalesce(ve.registration, '~') AS tri, v.*
      FROM v LEFT JOIN public.vehicles ve ON ve.id = v.vehicle_id
    UNION ALL
    SELECT 'chauffeur', v.driver_id::text, coalesce(d.name, 'Chauffeur non renseigne'),
           coalesce(d.name, '~'), v.*
      FROM v LEFT JOIN public.drivers d ON d.id = v.driver_id
    UNION ALL
    SELECT 'jour', v.jour::text, to_char(v.jour, 'DD/MM/YYYY'), v.jour::text, v.*
      FROM v
    UNION ALL
    SELECT 'poste', v.shift_id::text, coalesce(ws.display_name, 'Poste non renseigne'),
           coalesce(ws.display_name, '~'), v.*
      FROM v LEFT JOIN public.work_shifts ws ON ws.id = v.shift_id
    UNION ALL
    SELECT 'destination', v.arrival_site_id::text, coalesce(sa.name, 'Destination non renseignee'),
           coalesce(sa.name, '~'), v.*
      FROM v LEFT JOIN public.sites sa ON sa.id = v.arrival_site_id
  ),
  agg AS (
    SELECT l.dim, l.tri,
           jsonb_build_object(
             'libelle', l.libelle, 'rotations', count(*),
             'tonnes_declarees', sum(l.declarees),
             'tonnes_documentees', sum(l.documentees),
             'tonnes_retenues', sum(l.retenues),
             'sans_ticket', count(*) FILTER (WHERE l.ticket IS NULL),
             'en_anomalie', count(*) FILTER (WHERE l.en_anomalie)) AS j
      FROM lignes l
     GROUP BY l.dim, l.cle, l.tri, l.libelle
  )
  SELECT (SELECT jsonb_object_agg(g.dim, g.arr)
            FROM (SELECT a.dim, jsonb_agg(a.j ORDER BY a.tri) AS arr FROM agg a GROUP BY a.dim) g),
         (SELECT jsonb_build_object(
                   'rotations', count(*),
                   'tonnes_declarees', sum(v.declarees),
                   'tonnes_documentees', sum(v.documentees),
                   'tonnes_retenues', sum(v.retenues),
                   'rotations_documentees', count(*) FILTER (WHERE v.documentees IS NOT NULL),
                   'rotations_retenues', count(*) FILTER (WHERE v.retenues IS NOT NULL),
                   'rotations_sans_ticket', count(*) FILTER (WHERE v.ticket IS NULL),
                   'rotations_en_anomalie', count(*) FILTER (WHERE v.en_anomalie),
                   'rotations_hors_reconciliation', count(*) FILTER (WHERE v.hors_reconciliation))
            FROM v),
         (SELECT count(*)::integer FROM v)
    INTO v_dims, v_tot, o_nb;

  -- Pour information : voyages livres du mois qui ne sont pas valides.
  SELECT jsonb_build_object(
           'voyages_livres_non_valides', count(*) FILTER (WHERE t.etat = 'DELIVERED'),
           'voyages_en_litige', count(*) FILTER (WHERE t.etat = 'DISPUTED'),
           'voyages_rejetes', count(*) FILTER (WHERE t.etat = 'REJECTED'))
    INTO v_info
    FROM public.trips t
   WHERE t.departure_site_id = p_site
     AND t.planned_date BETWEEN p_du AND p_au
     AND t.etat IN ('DELIVERED', 'DISPUTED', 'REJECTED');

  v_dims := coalesce(v_dims, '{}'::jsonb);
  o_corps := jsonb_build_object(
    'tableaux', jsonb_build_array(
      jsonb_build_object('cle', 'camion', 'titre', 'Par camion',
        'colonnes', public.document_colonnes(p_sections, 'camion'), 'lignes', coalesce(v_dims -> 'camion', '[]'::jsonb)),
      jsonb_build_object('cle', 'chauffeur', 'titre', 'Par chauffeur',
        'colonnes', public.document_colonnes(p_sections, 'chauffeur'), 'lignes', coalesce(v_dims -> 'chauffeur', '[]'::jsonb)),
      jsonb_build_object('cle', 'jour', 'titre', 'Par jour',
        'colonnes', public.document_colonnes(p_sections, 'jour'), 'lignes', coalesce(v_dims -> 'jour', '[]'::jsonb)),
      jsonb_build_object('cle', 'poste', 'titre', 'Par poste',
        'colonnes', public.document_colonnes(p_sections, 'poste'), 'lignes', coalesce(v_dims -> 'poste', '[]'::jsonb)),
      jsonb_build_object('cle', 'destination', 'titre', 'Par destination',
        'colonnes', public.document_colonnes(p_sections, 'destination'), 'lignes', coalesce(v_dims -> 'destination', '[]'::jsonb))),
    'totaux', coalesce(v_tot, '{}'::jsonb) || coalesce(v_info, '{}'::jsonb),
    'notes', jsonb_build_array(
      'Rotations : voyages du site de depart, date prevue dans le mois, valides (acceptes ou clotures).',
      'Tonnes declarees : releve terrain KOGON du voyage, a defaut tonnage de la rotation.',
      'Tonnes documentees : net du releve officiel CBG rapproche, a defaut ticket CBG du voyage.',
      'Tonnes retenues : base de la reconciliation quand la ligne est facturable (valeur CBG qui fait foi) ; voyage hors reconciliation : tonnage accepte ; ligne exclue ou a examiner : rien.',
      'Sans ticket, en anomalie et voyages non valides : pour information, ils ne modifient aucun total.'),
    'sources', jsonb_build_array('trips (etats ACCEPTED, CLOSED)', 'releves_terrain_kogon (D-081)',
      'v_rapprochements_pesee_courants, releves_cbg (D-081)', 'v_tickets_pesee_cbg_effectifs',
      'reconciliation_lignes, reconciliations (D-029)', 'anomalies_pesee'));
END;
$$;
