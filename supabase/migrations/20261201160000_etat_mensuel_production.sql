/*
  # Etat mensuel de production (D-146, pilote 4 du moteur documentaire)

  Document officiel produit sans ressaisie (D-144) sur le moteur D-137 :
  un site, un mois civil complet, donnees VALIDEES uniquement. Additive et
  idempotente : un modele et son circuit (ON CONFLICT DO NOTHING), une
  fonction interne de donnees, un apercu, une generation par mois ; deux
  fonctions reprises depuis leur DERNIERE definition (20261130090000) :
  `document_donnees` (nouvelle branche `etat_mensuel_production`, le reste
  inchange) et `generer_document_periode` (un seul etat par site et par mois
  hors annulation et remplacement). Aucune table metier n'est ecrite.

  Donnees (par voyage valide, puis par camion, chauffeur, jour, poste et
  destination, et total) :
  - rotation executee validee : voyage du site de depart, date prevue dans
    le mois, etat ACCEPTED ou CLOSED ;
  - tonnes declarees : releve terrain KOGON courant du voyage (D-081), a
    defaut tonnage de la rotation (net, sinon charge) ;
  - tonnes documentees : net du releve officiel CBG rapproche (derniere
    passe, releve non annule), a defaut ticket CBG effectif du voyage ;
  - tonnes retenues : base de la reconciliation courante quand la ligne est
    facturable (valeur CBG qui fait foi, D-096), rien si la ligne est exclue
    ou a examiner ; voyage hors reconciliation : tonnage accepte ;
  - pour information : rotations sans ticket, rotations en anomalie (ligne
    a examiner ou exclue, anomalie de pesee ouverte), rotations hors
    reconciliation, voyages livres non valides du mois (livre, en litige,
    rejete).
  Aucune valeur n'est estimee : une source absente donne une valeur nulle.

  Circuit (D-144) : visa du chef d'exploitation, puis signature du directeur
  general avec cachet PHYSIQUE ; archivage seulement apres retour du papier
  signe et cachete, controle conforme (regles D-137 inchangees).
*/

-- =====================================================================
-- 1. Donnees de l'etat (interne)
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
           coalesce(kg.net, t.net_weight, t.load_weight) AS declarees,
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
REVOKE EXECUTE ON FUNCTION public.etat_mensuel_production_donnees(uuid, date, date, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.etat_mensuel_production_donnees(uuid, date, date, jsonb) TO service_role;

-- =====================================================================
-- 2. document_donnees (derniere definition : 20261130090000), branche
--    `etat_mensuel_production` ajoutee ; le reste est inchange.
-- =====================================================================
CREATE OR REPLACE FUNCTION public.document_donnees(
  p_code text, p_version integer, p_fiche uuid, p_objet_type text, p_objet_id uuid,
  p_site uuid, p_du date, p_au date,
  OUT o_donnees jsonb, OUT o_site uuid, OUT o_source text, OUT o_etat text, OUT o_nb integer)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  m public.documents_modeles;
  f public.fiches_terrain;
  v_corps jsonb;
  v_lignes jsonb;
  v_tot jsonb;
  v_r record;
BEGIN
  SELECT * INTO m FROM public.documents_modeles WHERE code = p_code AND version = p_version;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Modele documentaire inconnu' USING ERRCODE = 'P0002';
  END IF;
  o_nb := 1; o_etat := NULL; o_site := NULL;

  IF m.periodique THEN
    o_source := 'periode'; o_site := p_site;
    IF p_du IS NULL OR p_au IS NULL OR p_du > p_au THEN
      RAISE EXCEPTION 'Periode invalide' USING ERRCODE = '22023';
    END IF;
    IF m.jeu_donnees = 'etat_tickets_cbg' THEN
      -- Tickets du releve CBG rapproches (derniere passe, releve non annule) ;
      -- tonnage retenu = base de la reconciliation du voyage quand elle existe.
      SELECT coalesce(jsonb_agg(l.j ORDER BY l.date_cbg, l.ticket), '[]'::jsonb), count(*)::integer,
             jsonb_build_object(
               'tickets', count(*),
               'tickets_concordants', count(*) FILTER (WHERE l.concordant),
               'tickets_avec_ecart', count(*) FILTER (WHERE NOT l.concordant),
               'net_cbg', sum(l.net_cbg), 'net_kogon', sum(l.net_kogon), 'ecart_t', sum(l.ecart_t),
               'tonnage_retenu', sum(l.tonnage_base) FILTER (WHERE l.decision IS DISTINCT FROM 'exclue'),
               'tonnage_exclu', sum(l.tonnage_base) FILTER (WHERE l.decision = 'exclue'),
               'tickets_sans_reconciliation', count(*) FILTER (WHERE l.sans_reconciliation))
        INTO v_lignes, o_nb, v_tot
        FROM (
          SELECT rp.date_cbg, rp.ticket, rp.net_cbg, rp.net_kogon, rp.ecart_t, rl.tonnage_base, rl.decision,
                 (rp.classes && ARRAY['concordant', 'concordant_avec_reserve']) AS concordant,
                 (rl.trip_id IS NULL) AS sans_reconciliation,
                 jsonb_build_object(
                   'date_cbg', rp.date_cbg, 'ticket', rp.ticket, 'immatriculation', rp.immatriculation_cbg,
                   'voyage', t.reference, 'net_cbg', rp.net_cbg, 'net_kogon', rp.net_kogon,
                   'ecart_t', rp.ecart_t, 'ecart_pct', rp.ecart_pct,
                   'classes', array_to_string(rp.classes, ', '),
                   'tonnage_retenu', rl.tonnage_base, 'decision', rl.decision) AS j
            FROM public.v_rapprochements_pesee_courants rp
            JOIN public.releves_cbg r ON r.id = rp.releve_id AND r.annule_le IS NULL
            LEFT JOIN public.trips t ON t.id = rp.trip_id
            LEFT JOIN LATERAL (
              SELECT x.trip_id, x.tonnage_base, x.decision
                FROM public.reconciliation_lignes x
               WHERE x.trip_id = rp.trip_id
               ORDER BY x.decide_le DESC NULLS LAST, x.id LIMIT 1) rl ON true
           WHERE rp.ligne_id IS NOT NULL
             AND rp.date_cbg BETWEEN p_du AND p_au
             AND (p_site IS NULL OR rp.site_id = p_site)) l;
      v_corps := jsonb_build_object(
        'tableaux', jsonb_build_array(jsonb_build_object(
          'cle', 'tickets', 'titre', 'Tickets CBG rapproches',
          'colonnes', public.document_colonnes(m.sections, 'tickets'), 'lignes', v_lignes)),
        'totaux', v_tot,
        'sources', jsonb_build_array('v_rapprochements_pesee_courants', 'releves_cbg', 'reconciliation_lignes'));
    ELSIF m.jeu_donnees = 'rapport_production' THEN
      -- Consolidation du lot 5 (D-123) : memes regles, memes sources.
      SELECT jsonb_build_object(
               'camion', coalesce(jsonb_agg(x.j ORDER BY x.libelle) FILTER (WHERE x.dimension = 'camion'), '[]'::jsonb),
               'chauffeur', coalesce(jsonb_agg(x.j ORDER BY x.libelle) FILTER (WHERE x.dimension = 'chauffeur'), '[]'::jsonb),
               'site', coalesce(jsonb_agg(x.j ORDER BY x.libelle) FILTER (WHERE x.dimension = 'site'), '[]'::jsonb)),
             (jsonb_agg(x.j) FILTER (WHERE x.dimension = 'total')) -> 0
        INTO v_lignes, v_tot
        FROM (
          SELECT c.dimension, c.libelle,
                 jsonb_build_object(
                   'libelle', c.libelle, 'voyages', c.voyages, 'voyages_valides', c.voyages_valides,
                   'voyages_sans_poids', c.voyages_sans_poids, 'tonnes_livrees', c.tonnes_livrees,
                   'tonnes_validees', c.tonnes_validees, 'tonnes_provisoires', c.tonnes_provisoires,
                   'fiabilite', c.fiabilite) AS j
            FROM public.consolidation_production(p_du, p_au, p_site) c
           WHERE c.dimension IN ('camion', 'chauffeur', 'site', 'total')) x;
      o_nb := coalesce((v_tot ->> 'voyages')::integer, 0);
      v_corps := jsonb_build_object(
        'tableaux', jsonb_build_array(
          jsonb_build_object('cle', 'camion', 'titre', 'Par camion',
            'colonnes', public.document_colonnes(m.sections, 'camion'), 'lignes', v_lignes -> 'camion'),
          jsonb_build_object('cle', 'chauffeur', 'titre', 'Par chauffeur',
            'colonnes', public.document_colonnes(m.sections, 'chauffeur'), 'lignes', v_lignes -> 'chauffeur'),
          jsonb_build_object('cle', 'site', 'titre', 'Par site de depart',
            'colonnes', public.document_colonnes(m.sections, 'site'), 'lignes', v_lignes -> 'site')),
        'totaux', v_tot,
        'sources', jsonb_build_array('consolidation_production (D-123)'));
    ELSIF m.jeu_donnees = 'etat_mensuel_production' THEN
      -- Etat mensuel de production (D-146) : un site, un mois civil complet,
      -- donnees VALIDEES uniquement ; mois sans donnee validee = refus.
      IF p_site IS NULL THEN
        RAISE EXCEPTION 'Etat mensuel de production : site obligatoire' USING ERRCODE = '22023';
      END IF;
      IF p_du <> date_trunc('month', p_du)::date
         OR p_au <> (date_trunc('month', p_du) + interval '1 month - 1 day')::date THEN
        RAISE EXCEPTION 'Etat mensuel de production : la periode doit etre un mois civil complet' USING ERRCODE = '22023';
      END IF;
      SELECT x.o_corps, x.o_nb INTO v_corps, o_nb
        FROM public.etat_mensuel_production_donnees(p_site, p_du, p_au, m.sections) x;
      IF coalesce(o_nb, 0) = 0 THEN
        RAISE EXCEPTION 'Aucune donnee validee sur la periode du % au % : etat mensuel de production non genere',
          to_char(p_du, 'DD/MM/YYYY'), to_char(p_au, 'DD/MM/YYYY') USING ERRCODE = 'P0002';
      END IF;
      -- Emetteur fige avec les donnees (compte qui genere ou corrige).
      v_corps := v_corps || jsonb_build_object(
        'mois', to_char(p_du, 'MM/YYYY'),
        'emetteur', (SELECT jsonb_build_object('nom', pr.full_name, 'role', pr.role::text)
                       FROM public.profiles pr WHERE pr.id = auth.uid()));
    ELSE
      RAISE EXCEPTION 'Jeu de donnees de periode non pris en charge pour le modele %', m.code USING ERRCODE = '22023';
    END IF;
    v_corps := v_corps || jsonb_build_object(
      'periode', jsonb_build_object('debut', p_du, 'fin', p_au),
      'entete', jsonb_build_array(
        jsonb_build_object('libelle', 'Periode du', 'valeur', to_char(p_du, 'DD/MM/YYYY')),
        jsonb_build_object('libelle', 'au', 'valeur', to_char(p_au, 'DD/MM/YYYY')),
        jsonb_build_object('libelle', 'Site', 'valeur',
          coalesce((SELECT s.name FROM public.sites s WHERE s.id = p_site), 'Tous les sites'))));

  ELSIF p_fiche IS NOT NULL THEN
    SELECT * INTO f FROM public.fiches_terrain WHERE id = p_fiche;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Fiche introuvable' USING ERRCODE = 'P0002';
    END IF;
    IF m.type_fiche IS NULL OR m.type_fiche <> f.type THEN
      RAISE EXCEPTION 'Le modele % ne correspond pas a une fiche de type %', m.code, f.type USING ERRCODE = '22023';
    END IF;
    o_source := 'fiche'; o_site := f.site_id; o_etat := f.etat;
    v_lignes := CASE f.type
      WHEN 'rotations' THEN (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
                 'rang', l.rang, 'trip_reference', t.reference, 'depart_le', l.depart_le, 'arrivee_le', l.arrivee_le,
                 'km_depart', l.km_depart, 'km_arrivee', l.km_arrivee, 'ticket_cbg', l.ticket_cbg,
                 'observations', l.observations) ORDER BY l.rang), '[]'::jsonb)
          FROM public.fiches_rotations_lignes l LEFT JOIN public.trips t ON t.id = l.trip_id
         WHERE l.fiche_id = f.id)
      WHEN 'carburant' THEN (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
                 'rang', l.rang, 'engin', v.registration, 'litres', l.litres,
                 'index_pompe_debut', l.index_pompe_debut, 'index_pompe_fin', l.index_pompe_fin,
                 'compteur_km', l.compteur_km, 'horametre', l.horametre,
                 'destinataire', l.destinataire_nom, 'observations', l.observations) ORDER BY l.rang), '[]'::jsonb)
          FROM public.fiches_carburant_lignes l LEFT JOIN public.vehicles v ON v.id = l.vehicle_id
         WHERE l.fiche_id = f.id)
      WHEN 'pointage_engins' THEN (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
                 'engin', v.registration, 'operateur', p.operateur, 'index_debut', p.index_debut,
                 'index_fin', p.index_fin, 'heures_marche', p.heures_marche, 'heures_arret', p.heures_arret,
                 'observations', p.observations) ORDER BY p.saisi_le, p.id), '[]'::jsonb)
          FROM public.pointages_engins p LEFT JOIN public.vehicles v ON v.id = p.vehicle_id
         WHERE p.fiche_id = f.id)
      ELSE '[]'::jsonb END;
    v_corps := jsonb_build_object(
      'voyage', NULL,
      'fiche', jsonb_build_object(
        'id', f.id, 'numero', f.numero, 'type', f.type, 'date_fiche', f.date_fiche,
        'etat', f.etat, 'agent', f.agent, 'note', f.note,
        'site', (SELECT s.name FROM public.sites s WHERE s.id = f.site_id),
        'shift', (SELECT w.display_name FROM public.work_shifts w WHERE w.id = f.shift_id),
        'camion', (SELECT v.registration FROM public.vehicles v WHERE v.id = f.vehicle_id),
        'chauffeur', (SELECT dr.name FROM public.drivers dr WHERE dr.id = f.driver_id),
        'contenu', f.contenu, 'lignes', v_lignes));

  ELSIF p_objet_type = 'voyage' AND p_objet_id IS NOT NULL AND m.jeu_donnees IN ('voyage', 'pesee_voyage') THEN
    SELECT t.departure_site_id, t.etat INTO o_site, o_etat FROM public.trips t WHERE t.id = p_objet_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Voyage introuvable' USING ERRCODE = 'P0002';
    END IF;
    IF NOT public.voyage_permis(p_objet_id) THEN
      RAISE EXCEPTION 'Voyage hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
    o_source := 'voyage';
    SELECT jsonb_build_object(
             'id', t.id, 'reference', t.reference, 'date', t.planned_date, 'etat', t.etat,
             'camion', v.registration, 'chauffeur', dr.name, 'depart', sd.name, 'arrivee', sa.name,
             'net', coalesce(t.net_weight_reception, t.net_weight, t.load_weight),
             'tonnes_acceptees', t.accepted_tonnage, 'tare', t.tare_reference_tonnes,
             'ticket', k.ticket, 'ticket_net', k.net, 'ticket_brut', k.brut, 'ticket_tare', k.tare)
      INTO v_lignes
      FROM public.trips t
      LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
      LEFT JOIN public.drivers dr ON dr.id = t.driver_id
      LEFT JOIN public.sites sd ON sd.id = t.departure_site_id
      LEFT JOIN public.sites sa ON sa.id = t.arrival_site_id
      LEFT JOIN LATERAL (
        SELECT e.ticket, e.net, e.brut, e.tare FROM public.v_tickets_pesee_cbg_effectifs e
         WHERE e.trip_id = t.id ORDER BY e.mesure_le DESC NULLS LAST, e.cree_le DESC LIMIT 1) k ON true
     WHERE t.id = p_objet_id;
    v_corps := jsonb_build_object('fiche', NULL, 'voyage', v_lignes);
    IF m.jeu_donnees = 'pesee_voyage' THEN
      IF (v_lignes ->> 'ticket') IS NULL THEN
        RAISE EXCEPTION 'Aucune pesee CBG rattachee a ce voyage : rien a controler' USING ERRCODE = '22023';
      END IF;
      v_corps := v_corps || jsonb_build_object('pesee', public.dossier_pesee(p_objet_id));
    END IF;

  ELSIF p_objet_type = 'livraison_carburant_cbg' AND p_objet_id IS NOT NULL AND m.jeu_donnees = 'livraison_carburant' THEN
    SELECT l.*, s.name AS site_nom INTO v_r
      FROM public.livraisons_carburant_cbg l JOIN public.sites s ON s.id = l.site_id
     WHERE l.id = p_objet_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Livraison de carburant introuvable' USING ERRCODE = 'P0002';
    END IF;
    o_source := 'livraison_carburant_cbg'; o_site := v_r.site_id;
    v_corps := jsonb_build_object(
      'entete', jsonb_build_array(
        jsonb_build_object('libelle', 'Livraison', 'valeur', v_r.reference),
        jsonb_build_object('libelle', 'Date', 'valeur', to_char(v_r.date_livraison, 'DD/MM/YYYY')),
        jsonb_build_object('libelle', 'Site', 'valeur', v_r.site_nom),
        jsonb_build_object('libelle', 'Justificatif du fournisseur', 'valeur', v_r.document_ref)),
      'tableaux', jsonb_build_array(jsonb_build_object(
        'cle', 'livraison', 'titre', 'Carburant recu',
        'colonnes', public.document_colonnes(m.sections, 'livraison'),
        'lignes', jsonb_build_array(jsonb_build_object(
          'reference', v_r.reference, 'volume_litres', v_r.volume_litres,
          'prix_litre', v_r.prix_litre, 'montant', v_r.montant)))),
      'observations', v_r.note,
      'pieces_source', (SELECT count(*) FROM public.pieces_jointes pj
                         WHERE pj.objet_type = 'livraison_carburant_cbg' AND pj.objet_id = v_r.id AND pj.annule_le IS NULL),
      'sources', jsonb_build_array('livraisons_carburant_cbg'));

  ELSIF p_objet_type = 'intervention_loueur' AND p_objet_id IS NOT NULL AND m.jeu_donnees = 'intervention_loueur' THEN
    SELECT i.*, v.registration, v.site_id AS engin_site, im.cause, im.imputation, im.debut AS immobilise_le
      INTO v_r
      FROM public.interventions_loueur i
      JOIN public.vehicles v ON v.id = i.vehicle_id
      JOIN public.immobilisations im ON im.id = i.immobilisation_id
     WHERE i.id = p_objet_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Intervention du loueur introuvable' USING ERRCODE = 'P0002';
    END IF;
    IF NOT public.vehicule_permis(v_r.vehicle_id) THEN
      RAISE EXCEPTION 'Engin hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
    o_source := 'intervention_loueur'; o_site := v_r.engin_site; o_etat := v_r.statut;
    v_corps := jsonb_build_object(
      'entete', jsonb_build_array(
        jsonb_build_object('libelle', 'Demande', 'valeur', v_r.numero),
        jsonb_build_object('libelle', 'Engin', 'valeur', v_r.registration),
        jsonb_build_object('libelle', 'Demandee le', 'valeur', to_char(v_r.demande_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI "UTC"')),
        jsonb_build_object('libelle', 'Canal', 'valeur', v_r.canal),
        jsonb_build_object('libelle', 'Reference de la demande', 'valeur', v_r.reference_demande),
        jsonb_build_object('libelle', 'Delai contractuel (h)', 'valeur', v_r.delai_contractuel_heures),
        jsonb_build_object('libelle', 'Immobilisation depuis', 'valeur', to_char(v_r.immobilise_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI "UTC"')),
        jsonb_build_object('libelle', 'Cause', 'valeur', v_r.cause),
        jsonb_build_object('libelle', 'Imputation', 'valeur', v_r.imputation),
        jsonb_build_object('libelle', 'Etat de la demande', 'valeur', v_r.statut)),
      'description', v_r.description,
      'sources', jsonb_build_array('interventions_loueur', 'immobilisations'));

  ELSIF p_objet_type = 'bon_commande' AND p_objet_id IS NOT NULL AND m.jeu_donnees = 'bon_commande' THEN
    SELECT po.*, su.company_name, w.name AS depot, w.site_id AS depot_site INTO v_r
      FROM public.purchase_orders po
      JOIN public.suppliers su ON su.id = po.supplier_id
      LEFT JOIN public.warehouses w ON w.id = po.warehouse_id
     WHERE po.id = p_objet_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Bon de commande introuvable' USING ERRCODE = 'P0002';
    END IF;
    o_source := 'bon_commande'; o_site := v_r.depot_site; o_etat := v_r.status;
    SELECT coalesce(jsonb_agg(jsonb_build_object(
             'designation', it.item_description, 'quantite', it.quantity,
             'prix_unitaire', it.unit_price, 'montant', it.total_price) ORDER BY it.created_at, it.id), '[]'::jsonb),
           count(*)::integer
      INTO v_lignes, o_nb
      FROM public.purchase_order_items it WHERE it.purchase_order_id = v_r.id;
    v_corps := jsonb_build_object(
      'entete', jsonb_build_array(
        jsonb_build_object('libelle', 'Demande', 'valeur', v_r.po_number),
        jsonb_build_object('libelle', 'Date', 'valeur', to_char(v_r.po_date, 'DD/MM/YYYY')),
        jsonb_build_object('libelle', 'Fournisseur', 'valeur', v_r.company_name),
        jsonb_build_object('libelle', 'Depot', 'valeur', v_r.depot),
        jsonb_build_object('libelle', 'Livraison prevue', 'valeur', to_char(v_r.expected_delivery_date, 'DD/MM/YYYY')),
        jsonb_build_object('libelle', 'Etat', 'valeur', v_r.status)),
      'tableaux', jsonb_build_array(jsonb_build_object(
        'cle', 'articles', 'titre', 'Articles demandes',
        'colonnes', public.document_colonnes(m.sections, 'articles'), 'lignes', v_lignes)),
      'totaux', jsonb_build_object('sous_total', v_r.subtotal, 'taxes', v_r.tax_amount, 'total', v_r.total_amount),
      'observations', v_r.notes,
      'sources', jsonb_build_array('purchase_orders', 'purchase_order_items'));

  ELSIF p_objet_type = 'poste' AND p_objet_id IS NOT NULL AND m.jeu_donnees = 'poste' THEN
    SELECT p.*, w.display_name AS shift, s.name AS site_nom, pr.full_name AS responsable INTO v_r
      FROM public.postes p
      JOIN public.work_shifts w ON w.id = p.shift_id
      JOIN public.sites s ON s.id = p.site_id
      LEFT JOIN public.profiles pr ON pr.id = p.responsable_id
     WHERE p.id = p_objet_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Poste introuvable' USING ERRCODE = 'P0002';
    END IF;
    o_source := 'poste'; o_site := v_r.site_id; o_etat := v_r.statut;
    SELECT coalesce(jsonb_agg(jsonb_build_object(
             'survenu_le', to_char(ev.survenu_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
             'categorie', ev.categorie, 'description', ev.description,
             'engin', (SELECT v.registration FROM public.vehicles v WHERE v.id = ev.vehicle_id))
             ORDER BY ev.survenu_le, ev.id), '[]'::jsonb)
      INTO v_lignes
      FROM public.postes_evenements ev WHERE ev.poste_id = v_r.id;
    v_corps := jsonb_build_object(
      'entete', jsonb_build_array(
        jsonb_build_object('libelle', 'Poste du', 'valeur', to_char(v_r.date_poste, 'DD/MM/YYYY')),
        jsonb_build_object('libelle', 'Shift', 'valeur', v_r.shift),
        jsonb_build_object('libelle', 'Site', 'valeur', v_r.site_nom),
        jsonb_build_object('libelle', 'Responsable', 'valeur', v_r.responsable),
        jsonb_build_object('libelle', 'Etat', 'valeur', v_r.statut),
        jsonb_build_object('libelle', 'Cloture le', 'valeur', to_char(v_r.cloture_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI "UTC"'))),
      'tableaux', jsonb_build_array(jsonb_build_object(
        'cle', 'evenements', 'titre', 'Evenements du poste',
        'colonnes', public.document_colonnes(m.sections, 'evenements'), 'lignes', v_lignes)),
      'bilan', v_r.bilan,
      'consignes_recues', v_r.consignes_recues,
      'consignes_sortie', v_r.consignes_sortie,
      'observations', v_r.rapport,
      'sources', jsonb_build_array('postes', 'postes_evenements'));

  ELSE
    RAISE EXCEPTION 'Source non prise en charge par le modele % : %', m.code,
      coalesce(p_objet_type, 'aucune source') USING ERRCODE = '22023';
  END IF;

  o_donnees := jsonb_build_object(
    'societe', public.document_societe(),
    'vierge', false,
    'modele', jsonb_build_object('code', m.code, 'version', m.version, 'nom', m.nom, 'famille', m.famille),
    'source', jsonb_build_object('type', o_source, 'id', coalesce(p_fiche, p_objet_id), 'etat', o_etat)
  ) || v_corps;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_donnees(text, integer, uuid, text, uuid, uuid, date, date) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.document_donnees(text, integer, uuid, text, uuid, uuid, date, date) TO service_role;

-- =====================================================================
-- 3. generer_document_periode (derniere definition : 20261130090000)
--    Ajout : un seul etat mensuel de production par site et par mois hors
--    annulation et remplacement (une erreur se corrige par corriger_document).
-- =====================================================================
CREATE OR REPLACE FUNCTION public.generer_document_periode(
  p_modele text, p_site uuid, p_du date, p_au date, p_motif text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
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
  IF p_du IS NULL OR p_au IS NULL OR p_du > p_au THEN
    RAISE EXCEPTION 'Periode invalide : dates de debut et de fin requises, dans l''ordre' USING ERRCODE = '22023';
  END IF;
  IF p_au > current_date THEN
    RAISE EXCEPTION 'Periode non echue : la date de fin depasse la date du jour' USING ERRCODE = '22023';
  END IF;
  IF m.jeu_donnees = 'etat_mensuel_production' THEN
    SELECT x.document_number || ' (' || x.statut || ')' INTO v_existant FROM public.documents x
     WHERE x.modele_code = m.code AND x.site_id IS NOT DISTINCT FROM p_site
       AND x.periode_du = p_du AND x.periode_au = p_au
       AND x.statut NOT IN ('annule', 'remplace')
     ORDER BY x.genere_le DESC LIMIT 1;
    IF FOUND THEN
      RAISE EXCEPTION 'Etat mensuel deja emis pour ce site et ce mois : % ; le renvoyer en correction puis corriger_document, ou l''annuler', v_existant
        USING ERRCODE = '23505';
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
$$;
REVOKE EXECUTE ON FUNCTION public.generer_document_periode(text, uuid, date, date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.generer_document_periode(text, uuid, date, date, text) TO authenticated;

-- =====================================================================
-- 4. Apercu et generation par mois
-- =====================================================================
-- Apercu des chiffres avant generation : lecture seule, droit de lecture du
-- module du modele et site du perimetre (les memes bornes que la RLS des
-- voyages). Aucun document, aucun numero, aucune trace.
CREATE OR REPLACE FUNCTION public.apercu_etat_mensuel_production(p_site uuid, p_mois date)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  m public.documents_modeles;
  r record;
  v_du date; v_au date;
BEGIN
  SELECT * INTO m FROM public.documents_modeles
   WHERE jeu_donnees = 'etat_mensuel_production' AND actif ORDER BY version DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Modele de l''etat mensuel de production absent' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.has_module_view(m.module) THEN
    RAISE EXCEPTION 'Droit de lecture sur le module % requis', m.module USING ERRCODE = '42501';
  END IF;
  IF p_site IS NULL OR p_mois IS NULL THEN
    RAISE EXCEPTION 'Site et mois obligatoires' USING ERRCODE = '22023';
  END IF;
  IF NOT public.site_permis(p_site) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  v_du := date_trunc('month', p_mois)::date;
  v_au := (date_trunc('month', p_mois) + interval '1 month - 1 day')::date;
  SELECT * INTO r FROM public.etat_mensuel_production_donnees(p_site, v_du, v_au, m.sections);
  RETURN jsonb_build_object(
    'modele', jsonb_build_object('code', m.code, 'version', m.version, 'nom', m.nom, 'module', m.module),
    'site', jsonb_build_object('id', p_site, 'nom', (SELECT s.name FROM public.sites s WHERE s.id = p_site)),
    'periode', jsonb_build_object('debut', v_du, 'fin', v_au),
    'rotations', coalesce(r.o_nb, 0),
    'mois_echu', v_au <= current_date,
    'peut_generer', public.has_module_write(m.module),
    'documents', coalesce((SELECT jsonb_agg(jsonb_build_object('id', x.id, 'reference', x.document_number,
        'statut', x.statut, 'genere_le', x.genere_le) ORDER BY x.genere_le DESC)
      FROM public.documents x
     WHERE x.modele_code = m.code AND x.site_id = p_site AND x.periode_du = v_du AND x.periode_au = v_au
       AND public.document_permis(x.id)), '[]'::jsonb)
  ) || coalesce(r.o_corps, '{}'::jsonb);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.apercu_etat_mensuel_production(uuid, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.apercu_etat_mensuel_production(uuid, date) TO authenticated;

-- Generation d'un mois : bornes du mois civil, puis generer_document_periode
-- (droit d'ecriture, perimetre, mois echu, refus d'un mois sans donnee
-- validee, un seul etat par site et par mois).
CREATE OR REPLACE FUNCTION public.generer_etat_mensuel_production(p_site uuid, p_mois date, p_motif text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE v_code text;
BEGIN
  IF p_site IS NULL OR p_mois IS NULL THEN
    RAISE EXCEPTION 'Site et mois obligatoires' USING ERRCODE = '22023';
  END IF;
  SELECT m.code INTO v_code FROM public.v_documents_modeles_courants m
   WHERE m.jeu_donnees = 'etat_mensuel_production' LIMIT 1;
  IF v_code IS NULL THEN
    RAISE EXCEPTION 'Modele de l''etat mensuel de production absent' USING ERRCODE = 'P0002';
  END IF;
  RETURN public.generer_document_periode(v_code, p_site,
    date_trunc('month', p_mois)::date,
    (date_trunc('month', p_mois) + interval '1 month - 1 day')::date,
    p_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.generer_etat_mensuel_production(uuid, date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.generer_etat_mensuel_production(uuid, date, text) TO authenticated;

-- =====================================================================
-- 5. Modele et circuit initial (D-144 ; parametrables par
--    definir_circuit_modele). Module `trips` : prepare par l'exploitation
--    (ecriture sur les voyages), vise par le chef d'exploitation, qui n'en
--    est pas l'auteur (separation des taches D-137).
-- =====================================================================
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source)
VALUES
 ('ETAT-MENS-PROD', 1, 'Etat mensuel de production', 'officiel', 'trips', 'portrait',
  'Rotations executees et tonnes validees d''un site sur un mois : declarees, documentees par ticket CBG, retenues pour la facturation.',
  '[{"type":"entete","champs":["reference","periode","site","emetteur"]},
    {"type":"tableau","cle":"camion","titre":"Par camion","colonnes":[
      {"cle":"libelle","libelle":"Camion"},{"cle":"rotations","libelle":"Rotations"},
      {"cle":"tonnes_declarees","libelle":"Declarees (t)"},{"cle":"tonnes_documentees","libelle":"Documentees CBG (t)"},
      {"cle":"tonnes_retenues","libelle":"Retenues (t)"},{"cle":"sans_ticket","libelle":"Sans ticket"},
      {"cle":"en_anomalie","libelle":"En anomalie"}]},
    {"type":"tableau","cle":"chauffeur","titre":"Par chauffeur","colonnes":[
      {"cle":"libelle","libelle":"Chauffeur"},{"cle":"rotations","libelle":"Rotations"},
      {"cle":"tonnes_declarees","libelle":"Declarees (t)"},{"cle":"tonnes_documentees","libelle":"Documentees CBG (t)"},
      {"cle":"tonnes_retenues","libelle":"Retenues (t)"},{"cle":"sans_ticket","libelle":"Sans ticket"},
      {"cle":"en_anomalie","libelle":"En anomalie"}]},
    {"type":"tableau","cle":"jour","titre":"Par jour","colonnes":[
      {"cle":"libelle","libelle":"Jour"},{"cle":"rotations","libelle":"Rotations"},
      {"cle":"tonnes_declarees","libelle":"Declarees (t)"},{"cle":"tonnes_documentees","libelle":"Documentees CBG (t)"},
      {"cle":"tonnes_retenues","libelle":"Retenues (t)"},{"cle":"sans_ticket","libelle":"Sans ticket"},
      {"cle":"en_anomalie","libelle":"En anomalie"}]},
    {"type":"tableau","cle":"poste","titre":"Par poste","colonnes":[
      {"cle":"libelle","libelle":"Poste"},{"cle":"rotations","libelle":"Rotations"},
      {"cle":"tonnes_declarees","libelle":"Declarees (t)"},{"cle":"tonnes_documentees","libelle":"Documentees CBG (t)"},
      {"cle":"tonnes_retenues","libelle":"Retenues (t)"},{"cle":"sans_ticket","libelle":"Sans ticket"},
      {"cle":"en_anomalie","libelle":"En anomalie"}]},
    {"type":"tableau","cle":"destination","titre":"Par destination","colonnes":[
      {"cle":"libelle","libelle":"Destination"},{"cle":"rotations","libelle":"Rotations"},
      {"cle":"tonnes_declarees","libelle":"Declarees (t)"},{"cle":"tonnes_documentees","libelle":"Documentees CBG (t)"},
      {"cle":"tonnes_retenues","libelle":"Retenues (t)"},{"cle":"sans_ticket","libelle":"Sans ticket"},
      {"cle":"en_anomalie","libelle":"En anomalie"}]},
    {"type":"totaux","champs":[
      {"cle":"rotations","libelle":"Rotations validees"},
      {"cle":"tonnes_declarees","libelle":"Tonnes declarees"},
      {"cle":"tonnes_documentees","libelle":"Tonnes documentees (ticket CBG)"},
      {"cle":"tonnes_retenues","libelle":"Tonnes retenues"},
      {"cle":"rotations_documentees","libelle":"Rotations documentees"},
      {"cle":"rotations_retenues","libelle":"Rotations retenues"},
      {"cle":"rotations_sans_ticket","libelle":"Rotations sans ticket (information)"},
      {"cle":"rotations_en_anomalie","libelle":"Rotations en anomalie (information)"},
      {"cle":"rotations_hors_reconciliation","libelle":"Rotations hors reconciliation (information)"},
      {"cle":"voyages_livres_non_valides","libelle":"Voyages livres non valides (information)"},
      {"cle":"voyages_en_litige","libelle":"Voyages en litige (information)"},
      {"cle":"voyages_rejetes","libelle":"Voyages rejetes (information)"}]},
    {"type":"observations"},{"type":"signatures","source":"circuit"}]'::jsonb,
  true, NULL, NULL, 'etat_mensuel_production', true, '{}'::jsonb)
ON CONFLICT (code, version) DO NOTHING;

INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
  type_etape, cachet_requis, cachet, obligatoire)
VALUES
  ('ETAT-MENS-PROD', 1, 1, 1, 'operations_manager', 'Visa du chef d''exploitation', 'visa', false, 'aucun', true),
  ('ETAT-MENS-PROD', 1, 2, 2, 'director', 'Signature du directeur general', 'signature', true, 'physique', true)
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

-- Integration avec le catalogue D-144 (migration 20261201140000) : celui-ci
-- avait cree un modele ETAT-PROD-MOIS « a brancher » (inactif). Le modele
-- fonctionnel est ETAT-MENS-PROD (ce lot) : le doublon reste inactif, avec une
-- note de remplacement ; aucune suppression.
UPDATE public.documents_modeles
   SET actif = false,
       objectif = coalesce(objectif, '') || ' Remplace par ETAT-MENS-PROD (D-146).'
 WHERE code = 'ETAT-PROD-MOIS'
   AND (actif OR coalesce(objectif, '') NOT LIKE '%Remplace par ETAT-MENS-PROD%');
