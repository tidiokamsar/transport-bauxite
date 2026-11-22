/*
  # Dossier de rotation transversal et tonnage provisoire / retenu (D-149, I6 et I7)

  Lecture seule : trois vues security_invoker, aucune table, aucune fonction,
  aucune ecriture. La RLS et le perimetre de chaque table source s'appliquent
  au lecteur ; une relation hors de ses droits n'apparait pas (l'ecran le dit
  « non visible », jamais « aucune »).

  1. v_voyage_relations : une ligne par relation du voyage avec son module
     proprietaire (vue du menu, D-090) : distance validee (derniere version),
     ligne de reconciliation et decision, facture CBG de cette
     reconciliation, immobilisations du camion ou de la chargeuse survenues
     pendant le voyage, pleins relies au voyage (fuel_transactions.trip_id,
     aucun ecrivain a ce jour : liste vide, jamais estimee), poste du jour,
     shift et site de depart, derniere decision du Dispatch, ticket CBG
     effectif, releve officiel CBG rapproche, releve de l'agent KOGON (FCBG,
     D-145). Complete dossier_rotation (lot 3) sans le recopier.

  2. v_tonnage_voyages : un voyage livre (livre, accepte, cloture, en litige)
     et ses deux tonnages, disjoints :
     - retenu : base de la ligne de reconciliation courante quand elle est
       facturable (valeur CBG qui fait foi, D-096 ; meme regle que l'etat
       mensuel D-146) ;
     - provisoire : voyage sans ligne facturable ni exclue : net du releve
       officiel CBG rapproche, sinon ticket CBG saisi, sinon releve terrain
       KOGON (declare). Aucun repli sur la pesee au depart ni sur la charge
       (D-081, D-138).
     Une ligne exclue ne compte nulle part. retenu_lisible indique si le
     lecteur peut lire les lignes de reconciliation (invoices ou contracts) :
     sinon un voyage deja retenu apparaitrait provisoire, l'ecran le signale.

  3. v_production_tonnage : agregat de v_tonnage_voyages par jour, site de
     depart et dimension (total, camion, chauffeur, poste, destination),
     chaque voyage une seule fois par dimension.
*/

-- =====================================================================
-- 1. Relations du voyage
-- =====================================================================
CREATE OR REPLACE VIEW public.v_voyage_relations WITH (security_invoker = true) AS
-- Distance validee (derniere version)
SELECT d.trip_id, 'distance_validee'::text AS relation, d.id AS objet_id, 'kilometrage'::text AS vue,
       ('Version ' || d.version)::text AS reference, 'validee'::text AS etat,
       concat_ws(' ; ', 'charge ' || d.validee_charge_km || ' km',
                 CASE WHEN d.validee_retour_km IS NOT NULL THEN 'retour ' || d.validee_retour_km || ' km' END,
                 nullif(btrim(d.motif), ''))::text AS detail,
       (d.validee_charge_km + coalesce(d.validee_retour_km, 0))::numeric AS quantite, 'km'::text AS unite,
       d.valide_le AS survenu_le, pr.full_name::text AS auteur, 'distances_voyage'::text AS source
  FROM public.distances_voyage d
  LEFT JOIN public.profiles pr ON pr.id = d.valide_par
 WHERE d.version = (SELECT max(d2.version) FROM public.distances_voyage d2 WHERE d2.trip_id = d.trip_id)
UNION ALL
-- Ligne de reconciliation et decision
SELECT x.trip_id, 'reconciliation', r.id, 'reconciliation',
       'Du ' || to_char(r.periode_debut, 'DD/MM/YYYY') || ' au ' || to_char(r.periode_fin, 'DD/MM/YYYY')
         || CASE WHEN r.statut = 'cloturee' THEN ' (clôturée)' ELSE ' (ouverte)' END,
       public.statut_ligne(x.decision, x.anomalies),
       concat_ws(' ; ',
                 CASE WHEN cardinality(x.anomalies) > 0 THEN 'anomalies : ' || array_to_string(x.anomalies, ', ') END,
                 CASE WHEN x.decision IS NOT NULL THEN 'décision ' || x.decision || ' : ' || x.motif_decision END),
       x.tonnage_base, 't', coalesce(x.decide_le, r.actualisee_le, r.ouverte_le), pr.full_name,
       'reconciliation_lignes'
  FROM public.reconciliation_lignes x
  JOIN public.reconciliations r ON r.id = x.reconciliation_id
  LEFT JOIN public.profiles pr ON pr.id = x.decide_par
UNION ALL
-- Facture (ou avoir) issue de la reconciliation du voyage
SELECT x.trip_id, 'facture', f.id, 'invoices',
       coalesce(f.numero, 'Non numérotée'), f.statut,
       concat_ws(' ; ', CASE WHEN f.type = 'avoir' THEN 'avoir' END, f.objet),
       f.montant_ttc, f.devise, coalesce(f.emise_le, f.signee_le, f.soumise_le, f.prepare_le), NULL::text,
       'factures (reconciliation_id)'
  FROM public.reconciliation_lignes x
  JOIN public.factures f ON f.reconciliation_id = x.reconciliation_id
UNION ALL
-- Immobilisations du camion ou de la chargeuse pendant le voyage
SELECT t.id, 'immobilisation', i.id, 'immobilisations',
       coalesce(v.registration, 'Engin') || ' · ' || i.cause, i.statut,
       i.description, NULL::numeric, NULL::text, i.debut, NULL::text, 'immobilisations'
  FROM public.trips t
  JOIN LATERAL (
    SELECT coalesce(t.actual_departure_time,
                    (SELECT min(e.survenu_le) FROM public.trip_events e
                      WHERE e.trip_id = t.id AND e.etat_apres NOT IN ('DRAFT', 'PLANNED', 'ASSIGNED', 'CANCELLED'))) AS debut,
           coalesce(t.actual_arrival_time,
                    CASE WHEN t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED', 'REJECTED', 'CANCELLED', 'INTERRUPTED')
                         THEN t.etat_modifie_le END, now()) AS fin
  ) w ON w.debut IS NOT NULL
  JOIN public.immobilisations i
    ON i.vehicle_id IN (t.vehicle_id, t.loader_vehicle_id)
   AND i.statut <> 'annulee'
   AND i.debut < w.fin AND coalesce(i.fin, now()) > w.debut
  LEFT JOIN public.vehicles v ON v.id = i.vehicle_id
UNION ALL
-- Pleins relies au voyage
SELECT ft.trip_id, 'plein', ft.id, 'fuel', ft.reference, NULL::text, ft.supplier,
       ft.volume_liters, 'L', ft.transaction_date::timestamptz, NULL::text, 'fuel_transactions.trip_id'
  FROM public.fuel_transactions ft
 WHERE ft.trip_id IS NOT NULL
UNION ALL
-- Poste du jour (date prevue, shift, site de depart)
SELECT t.id, 'poste', p.id, 'postes',
       coalesce(ws.display_name, 'Poste') || ' du ' || to_char(p.date_poste, 'DD/MM/YYYY'), p.statut,
       NULL::text, NULL::numeric, NULL::text, p.ouvert_le, NULL::text, 'postes'
  FROM public.trips t
  JOIN public.postes p ON p.date_poste = t.planned_date AND p.shift_id = t.shift_id AND p.site_id = t.departure_site_id
  LEFT JOIN public.work_shifts ws ON ws.id = p.shift_id
UNION ALL
-- Derniere decision du Dispatch (non refusee)
SELECT dd.trip_id, 'decision_dispatch', dd.id, 'dispatch',
       dd.nature || ' ' || dd.decision, dd.decision, dd.motif,
       NULL::numeric, NULL::text, dd.decide_le, pr.full_name, 'decisions_dispatch'
  FROM public.decisions_dispatch dd
  LEFT JOIN public.profiles pr ON pr.id = dd.auteur
 WHERE dd.decision <> 'refusee'
   AND dd.decide_le = (SELECT max(d2.decide_le) FROM public.decisions_dispatch d2
                        WHERE d2.trip_id = dd.trip_id AND d2.decision <> 'refusee')
UNION ALL
-- Ticket CBG effectif (saisie KOGON du ticket CBG, rectifications comprises)
SELECT k.trip_id, 'ticket_cbg', k.id, 'tickets-cbg', k.ticket,
       CASE WHEN k.est_rectifie THEN 'rectifie' ELSE 'saisi' END, k.document_ref,
       k.net, 't', coalesce(k.mesure_le, k.cree_le), NULL::text, 'v_tickets_pesee_cbg_effectifs'
  FROM public.v_tickets_pesee_cbg_effectifs k
 WHERE k.trip_id IS NOT NULL
UNION ALL
-- Releve officiel CBG rapproche (derniere passe, releve non annule)
SELECT x.trip_id, 'releve_cbg', rc.id, 'tickets-cbg', rc.reference || ' · ticket ' || coalesce(x.ticket, '?'),
       'rapproche', x.detail, x.net_cbg, 't', x.passe_le, NULL::text, 'v_rapprochements_pesee_courants'
  FROM public.v_rapprochements_pesee_courants x
  JOIN public.releves_cbg rc ON rc.id = x.releve_id AND rc.annule_le IS NULL
 WHERE x.trip_id IS NOT NULL AND x.ligne_id IS NOT NULL
UNION ALL
-- Releve de l'agent KOGON (fiche FCBG, D-145)
SELECT pa.trip_id, 'releve_agent', pa.fiche_id, 'fiches', pa.numero, pa.etat_visible::text,
       concat_ws(' ; ', CASE WHEN pa.ticket IS NOT NULL THEN 'ticket ' || pa.ticket END,
                 CASE WHEN pa.releve_corrige THEN 'relevé corrigé' END),
       coalesce(pa.net, pa.brut - pa.tare), 't', pa.pese_le, pa.agent::text, 'v_pesees_agent'
  FROM public.v_pesees_agent pa
 WHERE pa.trip_id IS NOT NULL;

REVOKE ALL ON public.v_voyage_relations FROM PUBLIC, anon;
GRANT SELECT ON public.v_voyage_relations TO authenticated, service_role;

-- =====================================================================
-- 2. Tonnage provisoire et retenu par voyage
-- =====================================================================
CREATE OR REPLACE VIEW public.v_tonnage_voyages WITH (security_invoker = true) AS
SELECT t.id AS trip_id, t.reference, t.planned_date AS jour, t.etat,
       t.departure_site_id, t.arrival_site_id, t.vehicle_id, t.driver_id, t.shift_id,
       rl.reconciliation_id, rl.statut AS statut_ligne,
       (public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin()) AS retenu_lisible,
       CASE WHEN rl.statut = 'facturable' THEN rl.tonnage_base END AS tonnes_retenues,
       CASE WHEN rl.statut IS DISTINCT FROM 'facturable' AND rl.statut IS DISTINCT FROM 'exclue'
            THEN coalesce(rp.net_cbg, tk.net, kg.net) END AS tonnes_provisoires,
       CASE WHEN rl.statut = 'facturable' THEN 'retenu : ligne de reconciliation facturable'
            WHEN rl.statut = 'exclue' THEN 'exclu : ligne de reconciliation exclue'
            WHEN rp.net_cbg IS NOT NULL THEN 'provisoire : releve officiel CBG rapproche, non reconcilie'
            WHEN tk.net IS NOT NULL THEN 'provisoire : ticket CBG saisi'
            WHEN kg.net IS NOT NULL THEN 'provisoire : releve terrain KOGON (declare)'
            ELSE 'sans poids' END AS source_tonnage,
       greatest(t.updated_at, rl.maj_le, rp.passe_le, tk.cree_le, kg.saisi_le) AS maj_le
  FROM public.trips t
  LEFT JOIN LATERAL (
    SELECT coalesce(k.net, k.brut - k.tare) AS net, k.saisi_le
      FROM public.v_releves_terrain_kogon_effectifs k
     WHERE k.trip_id = t.id
     ORDER BY k.saisi_le DESC, k.id LIMIT 1) kg ON true
  LEFT JOIN LATERAL (
    SELECT x.net_cbg, x.passe_le
      FROM public.v_rapprochements_pesee_courants x
      JOIN public.releves_cbg r ON r.id = x.releve_id AND r.annule_le IS NULL
     WHERE x.trip_id = t.id AND x.ligne_id IS NOT NULL
     ORDER BY x.passe_le DESC, x.id LIMIT 1) rp ON true
  LEFT JOIN LATERAL (
    SELECT e.net, e.cree_le FROM public.v_tickets_pesee_cbg_effectifs e
     WHERE e.trip_id = t.id ORDER BY e.cree_le DESC LIMIT 1) tk ON true
  LEFT JOIN LATERAL (
    SELECT x.reconciliation_id, x.tonnage_base, public.statut_ligne(x.decision, x.anomalies) AS statut,
           coalesce(x.decide_le, r.cloturee_le, r.actualisee_le, r.ouverte_le) AS maj_le
      FROM public.reconciliation_lignes x
      JOIN public.reconciliations r ON r.id = x.reconciliation_id
     WHERE x.trip_id = t.id
     ORDER BY (r.statut = 'cloturee') DESC,
              coalesce(r.cloturee_le, r.actualisee_le, r.ouverte_le) DESC, x.id
     LIMIT 1) rl ON true
 WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED');

REVOKE ALL ON public.v_tonnage_voyages FROM PUBLIC, anon;
GRANT SELECT ON public.v_tonnage_voyages TO authenticated, service_role;

-- =====================================================================
-- 3. Agregat par jour, site et dimension
-- =====================================================================
CREATE OR REPLACE VIEW public.v_production_tonnage WITH (security_invoker = true) AS
WITH b AS (
  SELECT v.*, 'total'::text AS dimension, 'total'::text AS cle, 'Total'::text AS libelle
    FROM public.v_tonnage_voyages v
  UNION ALL
  SELECT v.*, 'camion', coalesce(v.vehicle_id::text, '-'), coalesce(ve.registration, 'Camion non renseigné')
    FROM public.v_tonnage_voyages v LEFT JOIN public.vehicles ve ON ve.id = v.vehicle_id
  UNION ALL
  SELECT v.*, 'chauffeur', coalesce(v.driver_id::text, '-'), coalesce(d.name, 'Chauffeur non renseigné')
    FROM public.v_tonnage_voyages v LEFT JOIN public.drivers d ON d.id = v.driver_id
  UNION ALL
  SELECT v.*, 'poste', coalesce(v.shift_id::text, '-'), coalesce(ws.display_name, 'Poste non renseigné')
    FROM public.v_tonnage_voyages v LEFT JOIN public.work_shifts ws ON ws.id = v.shift_id
  UNION ALL
  SELECT v.*, 'destination', coalesce(v.arrival_site_id::text, '-'), coalesce(s.name, 'Destination non renseignée')
    FROM public.v_tonnage_voyages v LEFT JOIN public.sites s ON s.id = v.arrival_site_id
)
SELECT b.jour, b.departure_site_id, b.dimension, b.cle, b.libelle,
       bool_and(b.retenu_lisible) AS retenu_lisible,
       count(*)::integer AS voyages,
       sum(b.tonnes_provisoires) AS tonnes_provisoires,
       count(b.tonnes_provisoires)::integer AS voyages_provisoires,
       sum(b.tonnes_retenues) AS tonnes_retenues,
       count(b.tonnes_retenues)::integer AS voyages_retenus,
       count(*) FILTER (WHERE b.statut_ligne = 'exclue')::integer AS voyages_exclus,
       count(*) FILTER (WHERE b.source_tonnage = 'sans poids')::integer AS voyages_sans_poids,
       max(b.maj_le) AS maj_le
  FROM b
 GROUP BY b.jour, b.departure_site_id, b.dimension, b.cle, b.libelle;

REVOKE ALL ON public.v_production_tonnage FROM PUBLIC, anon;
GRANT SELECT ON public.v_production_tonnage TO authenticated, service_role;
