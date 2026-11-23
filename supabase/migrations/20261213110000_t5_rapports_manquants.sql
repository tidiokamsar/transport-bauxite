/*
  # T5-03, T5-09 : rapports manquants prioritaires (doc 11 section 3)

  Trois rapports au format commun des rapports standard (D-058 : rang,
  section, indicateur, valeur, unite, manquants, source, remarque), lus par
  l'ecran Rapports (export CSV, impression) :

  1. `rapport_tickets_non_rapproches(debut, fin, site)` (P0) : voyages livres
     sans ticket CBG (`v_voyages_livres_sans_ticket`), ecarts du releve CBG
     non decides et en litige par nature (`ecarts_releve_cbg`, releves non
     annules), voyages sans tare (`v_voyages_sans_tare`) ; anciennete du plus
     ancien.
  2. `rapport_disponibilite(debut, fin, site)` (P1) : synthese et detail par
     engin depuis `disponibilite_engins` (DM, DO, utilisation, MTBF, MTTR).
  3. `rapport_couts_engin(debut, fin, site)` (P1) : postes, total et ratios
     par engin et devise depuis `couts_engin` et `ratios_couts_engin`.

  Lecture pure, SECURITY INVOKER (RLS et perimetre du lecteur). Valeur
  absente = NULL avec sa raison ; section non lisible = « Non visible avec
  vos droits de lecture », jamais 0. Additive et idempotente. Retour
  arriere : DROP FUNCTION des trois fonctions.
*/

CREATE OR REPLACE FUNCTION public.rapport_tickets_non_rapproches(p_debut date, p_fin date, p_site uuid DEFAULT NULL)
RETURNS TABLE (rang integer, section text, indicateur text, valeur numeric, unite text, manquants integer, source text, remarque text)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH dr AS (
    SELECT (public.is_admin() OR public.has_module_view('trips')) AS voyages,
           (public.is_admin() OR public.has_module_view('trips') OR public.has_module_view('invoices')) AS releves
  ),
  sans_ticket AS (
    SELECT count(*) AS n, min(v.planned_date) AS plus_ancien
      FROM public.v_voyages_livres_sans_ticket v
     WHERE v.planned_date BETWEEN p_debut AND p_fin
       AND (p_site IS NULL OR v.departure_site_id = p_site OR v.arrival_site_id = p_site)
  ),
  sans_tare AS (
    SELECT count(*) AS n, min(v.planned_date) AS plus_ancien
      FROM public.v_voyages_sans_tare v
      JOIN public.trips t ON t.id = v.id
     WHERE v.planned_date BETWEEN p_debut AND p_fin
       AND (p_site IS NULL OR t.departure_site_id = p_site OR t.arrival_site_id = p_site)
  ),
  natures(ordre, nature, libelle) AS (VALUES
    (1, 'absent_sigtb', 'Tickets CBG sans rotation SIGTB'),
    (2, 'manquant_releve', 'Rotations absentes du relevé CBG'),
    (3, 'doublon_releve', 'Tickets en doublon'),
    (4, 'ecart_poids', 'Écarts de poids'),
    (5, 'immatriculation_differente', 'Immatriculations différentes'),
    (6, 'date_differente', 'Dates différentes'),
    (7, 'ligne_illisible', 'Lignes illisibles')
  ),
  ecarts AS (
    SELECT e.nature,
           count(*) FILTER (WHERE e.decision IS NULL) AS ouverts,
           count(*) FILTER (WHERE e.decision = 'litige') AS litiges,
           min(r.periode_debut) FILTER (WHERE e.decision IS NULL) AS plus_ancien
      FROM public.ecarts_releve_cbg e
      JOIN public.releves_cbg r ON r.id = e.releve_id
     WHERE r.annule_le IS NULL AND r.periode_debut <= p_fin AND r.periode_fin >= p_debut
       AND (p_site IS NULL OR r.site_id = p_site)
     GROUP BY e.nature
  ),
  lignes AS (
    SELECT 10 AS rang, 'Voyages livrés sans ticket CBG'::text AS section, 'Voyages livrés sans ticket'::text AS indicateur,
           st.n::numeric AS valeur, 'voyages'::text AS unite, NULL::integer AS manquants,
           'v_voyages_livres_sans_ticket'::text AS source,
           CASE WHEN st.n > 0 THEN 'Plus ancien : ' || to_char(st.plus_ancien, 'DD/MM/YYYY') || ' (' || (current_date - st.plus_ancien) || ' jours)' END AS remarque,
           dr.voyages AS visible
      FROM sans_ticket st, dr
    UNION ALL
    SELECT 20 + n.ordre, 'Relevé CBG : écarts non décidés', n.libelle, coalesce(e.ouverts, 0)::numeric, 'écarts', NULL,
           'ecarts_releve_cbg (relevés non annulés)',
           concat_ws(' ; ',
             CASE WHEN e.ouverts > 0 THEN 'Relevé le plus ancien : ' || to_char(e.plus_ancien, 'DD/MM/YYYY') END,
             CASE WHEN e.litiges > 0 THEN e.litiges || ' en litige' END),
           dr.releves
      FROM natures n CROSS JOIN dr LEFT JOIN ecarts e ON e.nature = n.nature
    UNION ALL
    SELECT 40, 'Voyages sans tare', 'Voyages sans tare de référence', ta.n::numeric, 'voyages', NULL, 'v_voyages_sans_tare',
           CASE WHEN ta.n > 0 THEN 'Plus ancien : ' || to_char(ta.plus_ancien, 'DD/MM/YYYY') END,
           dr.voyages
      FROM sans_tare ta, dr
  )
  SELECT l.rang, l.section, l.indicateur, CASE WHEN l.visible THEN l.valeur END, l.unite, l.manquants, l.source,
         CASE WHEN NOT l.visible THEN 'Non visible avec vos droits de lecture' ELSE nullif(l.remarque, '') END
    FROM lignes l
   ORDER BY l.rang;
$$;
REVOKE EXECUTE ON FUNCTION public.rapport_tickets_non_rapproches(date, date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rapport_tickets_non_rapproches(date, date, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.rapport_disponibilite(p_debut date, p_fin date, p_site uuid DEFAULT NULL)
RETURNS TABLE (rang integer, section text, indicateur text, valeur numeric, unite text, manquants integer, source text, remarque text)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH d AS (SELECT * FROM public.disponibilite_engins(p_debut, p_fin, p_site)),
  vis AS (SELECT (public.is_admin() OR public.has_module_view('maintenance')) AS maint),
  s AS (
    SELECT count(*) AS engins,
           count(*) FILTER (WHERE d.heures_requises > 0 AND d.heures_arret_total IS NOT NULL) AS avec_postes,
           sum(d.heures_requises) FILTER (WHERE d.heures_requises > 0 AND d.heures_arret_total IS NOT NULL) AS req,
           sum(d.heures_arret_technique) FILTER (WHERE d.heures_requises > 0 AND d.heures_arret_total IS NOT NULL) AS tech,
           sum(d.heures_arret_total) FILTER (WHERE d.heures_requises > 0 AND d.heures_arret_total IS NOT NULL) AS tout,
           sum(d.heures_arret_loueur) FILTER (WHERE d.heures_requises > 0 AND d.heures_arret_total IS NOT NULL) AS loueur,
           sum(d.arrets_non_classes) AS non_cl,
           sum(d.heures_marche) AS marche,
           sum(d.pannes) FILTER (WHERE d.heures_marche IS NOT NULL) AS pannes_mesurees,
           sum(d.pannes) AS pannes,
           sum(d.mttr_heures * d.arrets_techniques_clos) AS mttr_x, sum(d.arrets_techniques_clos) AS clos
      FROM d
  ),
  synthese AS (
    SELECT l.* FROM s, vis, LATERAL (VALUES
      (10, 'Engins du périmètre', s.engins::numeric, 'engins', NULL::integer, NULL::text),
      (11, 'Engins avec heures requises (postes)', s.avec_postes::numeric, 'engins', (s.engins - s.avec_postes)::integer,
           CASE WHEN s.engins > s.avec_postes THEN (s.engins - s.avec_postes) || ' engin(s) sans poste sur leur site ou sans arrêts lisibles : exclus des taux' END),
      (12, 'Heures requises', round(s.req, 1), 'h', NULL, NULL),
      (13, 'Disponibilité mécanique (DM)', CASE WHEN s.req > 0 THEN round(greatest(0, 1 - s.tech / s.req) * 100, 1) END, '%',
           s.non_cl::integer, CASE WHEN s.non_cl > 0 THEN s.non_cl || ' arrêt(s) de cause non classée exclu(s) de la DM' END),
      (14, 'Disponibilité opérationnelle (DO)', CASE WHEN s.req > 0 THEN round(greatest(0, 1 - s.tout / s.req) * 100, 1) END, '%', NULL, NULL),
      (15, 'Heures d''arrêt technique', round(s.tech, 1), 'h', NULL, NULL),
      (16, 'Heures d''arrêt toutes causes', round(s.tout, 1), 'h', NULL, NULL),
      (17, 'Indisponibilité imputable au loueur', CASE WHEN s.req > 0 THEN round(s.loueur / s.req * 100, 1) END, '%', NULL, NULL),
      (18, 'Heures de marche (pointages validés)', round(s.marche, 1), 'h', NULL, NULL),
      (19, 'Pannes commencées (cause panne)', s.pannes::numeric, 'pannes', NULL, NULL),
      (20, 'MTBF (heures de marche / pannes)', CASE WHEN s.pannes_mesurees > 0 THEN round(s.marche / s.pannes_mesurees, 1) END, 'h', NULL,
           CASE WHEN coalesce(s.pannes_mesurees, 0) = 0 THEN 'Aucune panne sur un engin pointé' END),
      (21, 'MTTR (durée moyenne des pannes closes)', CASE WHEN s.clos > 0 THEN round(s.mttr_x / s.clos, 1) END, 'h', NULL,
           CASE WHEN coalesce(s.clos, 0) = 0 THEN 'Aucune panne close' END)
    ) AS l(rang, indicateur, valeur, unite, manquants, remarque)
  ),
  detail AS (
    SELECT 100 * (row_number() OVER (ORDER BY d.registration))::integer + k.r AS rang,
           'Engin ' || d.registration AS section, k.indicateur, k.valeur, k.unite,
           CASE WHEN k.r = 1 THEN nullif(d.arrets_non_classes, 0) END AS manquants,
           CASE WHEN k.r = 1 THEN d.raison END AS remarque
      FROM d, LATERAL (VALUES
        (1, 'Disponibilité mécanique (DM)', d.dm_pct, '%'),
        (2, 'Disponibilité opérationnelle (DO)', d.do_pct, '%'),
        (3, 'Utilisation (heures de marche / heures disponibles)', d.utilisation_pct, '%'),
        (4, 'MTBF', d.mtbf_heures, 'h'),
        (5, 'MTTR', d.mttr_heures, 'h')
      ) AS k(r, indicateur, valeur, unite)
  )
  SELECT x.rang, 'Synthèse', x.indicateur, CASE WHEN vis.maint THEN x.valeur END, x.unite, CASE WHEN vis.maint THEN nullif(x.manquants, 0) END,
         'disponibilite_engins : postes, immobilisations classées, pointages validés',
         CASE WHEN NOT vis.maint THEN 'Non visible avec vos droits de lecture'
              ELSE coalesce(x.remarque, CASE WHEN x.valeur IS NULL THEN 'Sans données' END) END
    FROM synthese x, vis
  UNION ALL
  SELECT x.rang, x.section, x.indicateur, CASE WHEN vis.maint THEN x.valeur END, x.unite, CASE WHEN vis.maint THEN x.manquants END,
         'disponibilite_engins',
         CASE WHEN NOT vis.maint THEN 'Non visible avec vos droits de lecture'
              ELSE coalesce(x.remarque, CASE WHEN x.valeur IS NULL THEN 'Non calculable' END) END
    FROM detail x, vis
   ORDER BY 1;
$$;
REVOKE EXECUTE ON FUNCTION public.rapport_disponibilite(date, date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rapport_disponibilite(date, date, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.rapport_couts_engin(p_debut date, p_fin date, p_site uuid DEFAULT NULL)
RETURNS TABLE (rang integer, section text, indicateur text, valeur numeric, unite text, manquants integer, source text, remarque text)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH c AS (SELECT * FROM public.couts_engin(p_debut, p_fin, p_site)),
  r AS (SELECT * FROM public.ratios_couts_engin(p_debut, p_fin, p_site)),
  engins AS (
    SELECT x.vehicle_id, x.registration, row_number() OVER (ORDER BY x.registration)::integer AS n
      FROM (SELECT DISTINCT c.vehicle_id, c.registration FROM c WHERE c.vehicle_id IS NOT NULL) x
  ),
  libelles(poste, ordre, libelle) AS (VALUES
    ('location', 1, 'Location (loueur)'), ('autres_factures', 2, 'Autres factures fournisseur'), ('carburant', 3, 'Carburant'),
    ('pneus', 4, 'Pneus'), ('maintenance', 5, 'Maintenance à la charge de KOGON'), ('couts_directs', 6, 'Coûts directs saisis'), ('budget', 7, 'Budget'))
  -- Rang : 10000 par engin, 100 par poste (99 lignes de devise au plus), ratios a 9000.
  SELECT 10000 * e.n + 100 * l.ordre + (row_number() OVER (PARTITION BY e.n, l.ordre ORDER BY c.nature DESC, c.devise))::integer,
         'Engin ' || e.registration,
         l.libelle || CASE c.nature WHEN 'contractuel' THEN ' (contractuel)' WHEN 'budgete' THEN ' (budgété)' ELSE '' END
           || CASE WHEN c.devise IS NOT NULL THEN ' ' || c.base || ' (' || c.devise || ')' ELSE '' END,
         c.montant, c.devise, NULL::integer,
         c.source,
         CASE c.statut WHEN 'sans_objet' THEN 'Sans objet : ' || c.raison
                       WHEN 'non_calculable' THEN 'Non calculable : ' || c.raison END
    FROM c JOIN engins e ON e.vehicle_id = c.vehicle_id JOIN libelles l ON l.poste = c.poste
  UNION ALL
  SELECT 10000 * e.n + 9000 + 10 * (row_number() OVER (PARTITION BY e.n ORDER BY r.devise NULLS LAST))::integer + k.o, 'Engin ' || e.registration,
         k.libelle || CASE WHEN r.devise IS NOT NULL THEN ' (' || r.devise || ')' ELSE '' END,
         k.v, k.u, CASE WHEN k.o = 0 THEN nullif(r.postes_non_calculables, 0) END, 'ratios_couts_engin', k.rq
    FROM r JOIN engins e ON e.vehicle_id = r.vehicle_id,
         LATERAL (VALUES
           (0, 'Coût total réel', r.total_reel, r.devise, r.raison_total),
           (1, 'Coût par km', r.cout_km, CASE WHEN r.devise IS NOT NULL THEN r.devise || '/km' END,
               CASE WHEN r.cout_km IS NULL THEN coalesce(r.raison_km, 'Non calculable') END),
           (2, 'Coût par heure productive', r.cout_heure_productive, CASE WHEN r.devise IS NOT NULL THEN r.devise || '/h' END,
               CASE WHEN r.cout_heure_productive IS NULL THEN coalesce(r.raison_heure, 'Non calculable') END),
           (3, 'Coût par rotation', r.cout_rotation, CASE WHEN r.devise IS NOT NULL THEN r.devise || '/rotation' END,
               CASE WHEN r.cout_rotation IS NULL THEN CASE WHEN r.total_reel IS NULL THEN 'total non publié' ELSE 'aucune rotation terminée' END END),
           (4, 'Coût par tonne retenue', r.cout_tonne, CASE WHEN r.devise IS NOT NULL THEN r.devise || '/t' END,
               CASE WHEN r.cout_tonne IS NULL THEN coalesce(r.raison_tonne, 'Non calculable') END)
         ) AS k(o, libelle, v, u, rq)
  UNION ALL
  SELECT 2000000000 + (row_number() OVER (ORDER BY c.poste, c.devise))::integer, 'Non imputé à un engin',
         CASE WHEN c.poste = 'location' THEN 'Lignes de facture du loueur sans engin' ELSE 'Lignes de facture fournisseur sans engin' END
           || ' (' || c.devise || ')', c.quantite, 'lignes', NULL, c.source, c.raison
    FROM c WHERE c.vehicle_id IS NULL
  ORDER BY 1;
$$;
REVOKE EXECUTE ON FUNCTION public.rapport_couts_engin(date, date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rapport_couts_engin(date, date, uuid) TO authenticated, service_role;
