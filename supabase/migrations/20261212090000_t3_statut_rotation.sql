-- Lot T3, ticket T3-01 (KD-06, option par defaut ; doc 05 P04-a) : statut
-- administratif calcule de chaque voyage, a cote de l'etat physique
-- `trips.etat`. Aucune table nouvelle, aucune transition automatique : vue de
-- lecture seulement (D-138 (7) : cycle physique et validation administrative
-- separes).
--
-- Huit statuts : ouverte, en_cours, interrompue, incomplete, a_controler,
-- rapprochee, validee, cloturee. Correspondance (doc 05, P04) :
--   ouverte      DRAFT, PLANNED, ASSIGNED
--   en_cours     AT_LOADING a WEIGHED_IN
--   interrompue  INTERRUPTED, CANCELLED, ou suspension en cours (suspensions_voyage)
--   a_controler  DELIVERED / DISPUTED avec un controle ouvert (FR saisie non
--                validee, ecart FER a traiter, anomalie de pesee ouverte,
--                litige), REJECTED (cloture motivee a decider), ou livre complet
--                sans ligne de reconciliation facturable (rapprochement a faire)
--   incomplete   DELIVERED / DISPUTED sans controle ouvert mais avec une piece
--                manquante (FR non validee, ticket CBG, distance validee, tare figee)
--   rapprochee   DELIVERED complet avec une ligne de reconciliation facturable
--   validee      ACCEPTED
--   cloturee     CLOSED
-- La vue est security_invoker : chaque piece est lue avec les droits et le
-- perimetre du lecteur (RLS des tables sous-jacentes, site_permis D-038). Un
-- lecteur sans droit sur la facturation ne voit pas la reconciliation : le
-- voyage reste pour lui « a_controler » (rapprochement non visible), jamais
-- « rapprochee » par supposition.
-- Migration additive et idempotente. Retour arriere : DROP VIEW (aucun
-- lecteur serveur).

CREATE OR REPLACE VIEW public.v_rotations_statut WITH (security_invoker = true) AS
WITH base AS (
  SELECT t.id AS trip_id, t.reference, t.planned_date, t.vehicle_id, t.driver_id,
         t.departure_site_id, t.arrival_site_id, t.etat,
         t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED') AS livre,
         fr.fiche_id, fr.numero AS fiche_numero, fr.etat AS fiche_etat,
         (SELECT s.action FROM public.suspensions_voyage s WHERE s.trip_id = t.id
           ORDER BY s.rang DESC LIMIT 1) = 'suspension' AS suspendu,
         (EXISTS (SELECT 1 FROM public.tickets_pesee_cbg k WHERE k.trip_id = t.id)
          OR EXISTS (SELECT 1 FROM public.rapprochements_pesee r WHERE r.trip_id = t.id)) AS a_ticket,
         EXISTS (SELECT 1 FROM public.distances_voyage d WHERE d.trip_id = t.id) AS a_distance,
         t.tare_reference_id IS NOT NULL AS a_tare,
         EXISTS (SELECT 1 FROM public.ecarts_rotation e WHERE e.trip_id = t.id AND e.statut = 'a_traiter') AS ecart_ouvert,
         EXISTS (SELECT 1 FROM public.anomalies_pesee a
                  WHERE (a.trip_id = t.id OR t.id = ANY (coalesce(a.trips_concernes, '{}'::uuid[])))
                    AND a.statut <> 'cloturee') AS anomalie_ouverte,
         EXISTS (SELECT 1 FROM public.reconciliation_lignes l
                  WHERE l.trip_id = t.id AND public.statut_ligne(l.decision, l.anomalies) = 'facturable') AS rapproche,
         (SELECT f.id FROM public.reconciliation_lignes l
            JOIN public.factures f ON f.reconciliation_id = l.reconciliation_id AND f.type = 'facture' AND f.statut = 'emise'
           WHERE l.trip_id = t.id AND public.statut_ligne(l.decision, l.anomalies) = 'facturable'
           ORDER BY f.emise_le LIMIT 1) AS facture_emise_id
    FROM public.trips t
    LEFT JOIN public.v_voyages_fiches fr ON fr.trip_id = t.id
), pieces AS (
  SELECT b.*,
         CASE WHEN NOT b.livre THEN '{}'::text[] ELSE
           array_remove(ARRAY[
             CASE WHEN b.fiche_etat IS NULL OR b.fiche_etat NOT IN ('validee', 'archivee') THEN 'FR non validée' END,
             CASE WHEN NOT b.a_ticket THEN 'Ticket CBG absent' END,
             CASE WHEN NOT b.a_distance THEN 'Distance non validée' END,
             CASE WHEN NOT b.a_tare THEN 'Tare non figée' END], NULL) END AS pieces_manquantes,
         CASE WHEN b.etat NOT IN ('DELIVERED', 'DISPUTED') THEN '{}'::text[] ELSE
           array_remove(ARRAY[
             CASE WHEN b.fiche_etat IN ('saisie_terminee', 'a_controler', 'a_corriger') THEN 'FR saisie à valider' END,
             CASE WHEN b.ecart_ouvert THEN 'Écart de rotation (FER) à traiter' END,
             CASE WHEN b.anomalie_ouverte THEN 'Anomalie de pesée ouverte' END,
             CASE WHEN b.etat = 'DISPUTED' THEN 'Voyage en litige' END], NULL) END AS controles
    FROM base b
)
SELECT p.trip_id, p.reference, p.planned_date, p.vehicle_id, p.driver_id, p.departure_site_id, p.arrival_site_id,
       p.etat, p.fiche_id, p.fiche_numero, p.fiche_etat,
       CASE
         WHEN p.etat = 'CLOSED' THEN 'cloturee'
         WHEN p.etat = 'ACCEPTED' THEN 'validee'
         WHEN p.etat IN ('INTERRUPTED', 'CANCELLED') THEN 'interrompue'
         WHEN coalesce(p.suspendu, false) AND p.etat NOT IN ('DELIVERED', 'DISPUTED', 'REJECTED') THEN 'interrompue'
         WHEN p.etat IN ('DRAFT', 'PLANNED', 'ASSIGNED') THEN 'ouverte'
         WHEN p.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN')
           THEN 'en_cours'
         WHEN p.etat = 'REJECTED' THEN 'a_controler'
         WHEN cardinality(p.controles) > 0 THEN 'a_controler'
         WHEN cardinality(p.pieces_manquantes) > 0 THEN 'incomplete'
         WHEN p.rapproche THEN 'rapprochee'
         ELSE 'a_controler'
       END AS statut_administratif,
       p.pieces_manquantes,
       CASE
         WHEN p.etat = 'REJECTED' THEN ARRAY['Voyage rejeté : clôture motivée à décider']
         WHEN p.etat IN ('DELIVERED', 'DISPUTED') AND cardinality(p.controles) = 0 AND cardinality(p.pieces_manquantes) = 0
              AND NOT p.rapproche THEN ARRAY['Rapprochement CBG ou décision de réconciliation à faire']
         ELSE p.controles
       END AS controles_ouverts,
       p.facture_emise_id,
       (p.etat = 'ACCEPTED' AND p.facture_emise_id IS NOT NULL) AS cloture_possible
  FROM pieces p;

COMMENT ON VIEW public.v_rotations_statut IS
  'T3-01 (KD-06) : statut administratif calcule de chaque voyage (8 statuts), pieces manquantes et controles ouverts ; lecture seule, security_invoker.';

REVOKE ALL ON public.v_rotations_statut FROM PUBLIC, anon;
GRANT SELECT ON public.v_rotations_statut TO authenticated, service_role;
