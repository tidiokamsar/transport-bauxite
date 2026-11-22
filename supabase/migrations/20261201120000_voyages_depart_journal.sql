/*
  # Voyages : ressources recontrolees au depart, alerte en route, journal
  # metier lisible (D-142, changements I2 et I8 de
  # docs/SIGTB_INTERCONNEXION_VOYAGES_2026_11_22.md)

  1. I2, garde au depart. Le depart d'une rotation est le passage
     « affecte » vers « au chargement » (ASSIGNED -> AT_LOADING, premier
     mouvement physique, transition_voyage_autorisee). Une garde sur
     l'insertion de l'evenement du cycle (`trip_events`, meme point
     d'accroche que `garde_controle_depart`, 20261120102000) refuse ce
     passage, quelle que soit la voie (avancer_voyage, synchronisation
     mobile) :
     - camion a immobilisation ouverte, ou statut different de `active`
       (indisponible, suspendu) ;
     - chargeuse ou pelle affectee a immobilisation ouverte ;
     - chauffeur au permis expire ou dont une habilitation exigible manque,
       a expire ou a ete retiree a la date du depart
       (`habilitations_manquantes`, meme regle que l'affectation).
     Memes regles que `controles_avant_affectation` et
     `garde_dispatch_disponibilite` (immobilisation ouverte, statut
     `active`), appliquees a l'heure du depart et non plus seulement a
     l'affectation. Aucune derogation (decision du proprietaire, D-142) ;
     le message dit quoi faire : reaffecter depuis le Dispatch. Contexte
     sans JWT (purge, reprise) : pas de controle, comme les autres gardes.
     `avancer_voyage` n'est pas redefinie.
  2. I2, alerte en route. A l'ouverture d'une immobilisation (toute voie :
     `declarer_immobilisation`, fiche FIMM), chaque voyage physiquement en
     cours (AT_LOADING a WEIGHED_IN, ou INTERRUPTED) dont le camion ou la
     chargeuse est l'engin immobilise recoit une alerte critique dans le
     registre `alerts` (D-068), module `trips`, objet `trip` (perimetre du
     voyage, `alerte_objet_permis`). Le voyage n'est ni bloque ni modifie.
     Fait immediat, sans seuil : aucun seuil invente. L'alerte n'entre pas
     dans le catalogue calcule (`catalogue_regles_alertes`,
     `v_alertes_candidates`, regle NULL) : elle reste jusqu'a sa resolution
     motivee (`resoudre_alerte`). Type `vehicle_maintenance` (deja admis
     par `alerts_alert_type_check`, contrainte non modifiee).
  3. I8, `v_journal_metier` (security_invoker, aucune table) : chaque ligne
     des journaux existants nommee dans le vocabulaire du metier (quand,
     objet, reference lisible, evenement, code stable, auteur, lien vers
     l'objet). Sources : trip_events, decisions_dispatch,
     suspensions_voyage, tickets_pesee_cbg, rectifications_tickets_pesee_cbg,
     releves_terrain_kogon, rapprochements_pesee, reconciliation_lignes
     (decision courante), fiches_journal, immobilisations_journal,
     journal_flotte, habilitations_chauffeur, documents_journal. Lecture
     bornee par la RLS de chaque table source et des tables de reference
     jointes (trips, vehicles, drivers, fiches_terrain, documents) :
     droits de module et perimetre de site du lecteur.

  Additive et idempotente.
*/

-- ---------------------------------------------------------------------------
-- 1. Garde au depart
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.garde_depart_ressources()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  t public.trips;
  v public.vehicles;
  d public.drivers;
  v_cause text;
  v_jour date;
  v_manque text;
  v_quoi text := ' : reaffecter le voyage depuis le Dispatch';
BEGIN
  IF auth.uid() IS NULL OR NOT (NEW.etat_avant = 'ASSIGNED' AND NEW.etat_apres = 'AT_LOADING') THEN
    RETURN NEW;
  END IF;
  SELECT * INTO t FROM public.trips WHERE id = NEW.trip_id;
  IF NOT FOUND THEN RETURN NEW; END IF;
  v_jour := coalesce(NEW.survenu_le, now())::date;

  IF t.vehicle_id IS NOT NULL THEN
    SELECT i.cause INTO v_cause FROM public.immobilisations i
     WHERE i.vehicle_id = t.vehicle_id AND i.statut = 'ouverte' LIMIT 1;
    SELECT * INTO v FROM public.vehicles WHERE id = t.vehicle_id;
    IF v_cause IS NOT NULL THEN
      RAISE EXCEPTION 'Depart refuse : camion % immobilise (%)%, ou attendre sa remise en service',
        coalesce(v.registration, '?'), v_cause, v_quoi USING ERRCODE = '22023';
    END IF;
    IF v.status::text IS DISTINCT FROM 'active' THEN
      RAISE EXCEPTION 'Depart refuse : camion % indisponible (statut %)%',
        coalesce(v.registration, '?'), coalesce(v.status::text, 'inconnu'), v_quoi USING ERRCODE = '22023';
    END IF;
  END IF;

  IF t.loader_vehicle_id IS NOT NULL THEN
    v_cause := NULL;
    SELECT i.cause INTO v_cause FROM public.immobilisations i
     WHERE i.vehicle_id = t.loader_vehicle_id AND i.statut = 'ouverte' LIMIT 1;
    IF v_cause IS NOT NULL THEN
      SELECT * INTO v FROM public.vehicles WHERE id = t.loader_vehicle_id;
      RAISE EXCEPTION 'Depart refuse : engin de chargement % immobilise (%)%',
        coalesce(v.registration, '?'), v_cause, v_quoi USING ERRCODE = '22023';
    END IF;
  END IF;

  IF t.driver_id IS NOT NULL THEN
    SELECT * INTO d FROM public.drivers WHERE id = t.driver_id;
    IF d.license_expiry IS NOT NULL AND d.license_expiry < v_jour THEN
      RAISE EXCEPTION 'Depart refuse : permis du chauffeur % expire (%)%',
        coalesce(d.name, '?'), to_char(d.license_expiry, 'DD/MM/YYYY'), v_quoi USING ERRCODE = '22023';
    END IF;
    v_manque := public.habilitations_manquantes(t.driver_id, v_jour);
    IF v_manque IS NOT NULL THEN
      RAISE EXCEPTION 'Depart refuse : chauffeur % non habilite le % (% manquant, expire ou retire)%',
        coalesce(d.name, '?'), to_char(v_jour, 'DD/MM/YYYY'), v_manque, v_quoi USING ERRCODE = '22023';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.garde_depart_ressources() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS garde_depart_ressources ON public.trip_events;
CREATE TRIGGER garde_depart_ressources BEFORE INSERT ON public.trip_events
  FOR EACH ROW EXECUTE FUNCTION public.garde_depart_ressources();

-- ---------------------------------------------------------------------------
-- 2. Alerte : voyage en cours sur un engin qui vient d'etre immobilise
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.alerter_voyages_engin_immobilise()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_engin text;
BEGIN
  IF NEW.statut IS DISTINCT FROM 'ouverte' THEN RETURN NEW; END IF;
  SELECT registration INTO v_engin FROM public.vehicles WHERE id = NEW.vehicle_id;
  INSERT INTO public.alerts (alert_type, severity, title, message, reference_type, reference_id, vehicle_id, driver_id,
                             site_id, module, ecran, survenu_le, status)
  SELECT 'vehicle_maintenance', 'critical',
         'Voyage en cours sur un engin immobilisé : ' || coalesce(t.reference, t.id::text),
         CASE WHEN t.vehicle_id = NEW.vehicle_id THEN 'Camion ' ELSE 'Engin de chargement ' END
           || coalesce(v_engin, '?') || ' immobilisé le ' || to_char(NEW.debut, 'DD/MM/YYYY HH24:MI')
           || ' (' || NEW.cause || ') pendant le voyage (état ' || t.etat || '). '
           || 'Le voyage n''est pas bloqué : décider de l''interrompre avec un motif ou de le poursuivre.',
         'trip', t.id, NEW.vehicle_id, t.driver_id, t.departure_site_id, 'trips', 'trips', NEW.debut, 'active'
    FROM public.trips t
   WHERE (t.vehicle_id = NEW.vehicle_id OR t.loader_vehicle_id = NEW.vehicle_id)
     AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION',
                    'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')
     AND NOT EXISTS (SELECT 1 FROM public.alerts a
                      WHERE a.regle IS NULL AND a.alert_type = 'vehicle_maintenance' AND a.reference_type = 'trip'
                        AND a.reference_id = t.id AND a.vehicle_id = NEW.vehicle_id AND a.status <> 'resolved');
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.alerter_voyages_engin_immobilise() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS alerter_voyages_engin_immobilise ON public.immobilisations;
CREATE TRIGGER alerter_voyages_engin_immobilise AFTER INSERT ON public.immobilisations
  FOR EACH ROW EXECUTE FUNCTION public.alerter_voyages_engin_immobilise();

-- ---------------------------------------------------------------------------
-- 3. Journal metier lisible (lecture seule)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW public.v_journal_metier WITH (security_invoker = true) AS
WITH fiches_voyage AS (
  SELECT l.fiche_id, min(l.trip_id::text)::uuid AS trip_id
    FROM public.fiches_rotations_lignes l WHERE l.trip_id IS NOT NULL GROUP BY l.fiche_id
),
u AS (
  -- Cycle du voyage
  SELECT 'trip_event:' || e.id AS id, e.survenu_le AS quand, 'voyage'::text AS objet, e.trip_id AS objet_id,
         t.reference AS reference,
         CASE e.etat_apres
           WHEN 'DRAFT' THEN 'Voyage créé'
           WHEN 'PLANNED' THEN CASE WHEN e.etat_avant IS NULL THEN 'Voyage créé' ELSE 'Voyage planifié' END
           WHEN 'ASSIGNED' THEN 'Voyage affecté'
           WHEN 'AT_LOADING' THEN 'Arrivée au chargement'
           WHEN 'LOADING' THEN 'Début du chargement'
           WHEN 'LOADED' THEN 'Fin du chargement'
           WHEN 'WEIGHED_OUT' THEN 'Pesée au départ'
           WHEN 'IN_TRANSIT' THEN 'Départ'
           WHEN 'AT_DESTINATION' THEN 'Arrivée à destination'
           WHEN 'UNLOADING' THEN 'Début du déchargement'
           WHEN 'WEIGHED_IN' THEN 'Pesée à l''arrivée'
           WHEN 'DELIVERED' THEN 'Livraison terminée'
           WHEN 'ACCEPTED' THEN 'Tonnage accepté'
           WHEN 'CLOSED' THEN 'Voyage clôturé'
           WHEN 'CANCELLED' THEN 'Voyage annulé'
           WHEN 'INTERRUPTED' THEN 'Voyage interrompu'
           WHEN 'DISPUTED' THEN 'Voyage contesté'
           WHEN 'REJECTED' THEN 'Voyage rejeté'
           ELSE 'Étape ' || e.etat_apres END AS evenement,
         'voyage_' || lower(e.etat_apres) AS code,
         e.note AS detail, e.auteur, 'voyage'::text AS lien_type, e.trip_id AS lien_id,
         e.trip_id, t.vehicle_id, t.driver_id, 'trip_events'::text AS table_source
    FROM public.trip_events e JOIN public.trips t ON t.id = e.trip_id
  UNION ALL
  -- Decisions du Dispatch
  SELECT 'decision_dispatch:' || d.id, d.decide_le, 'voyage', d.trip_id, t.reference,
         CASE WHEN d.decision = 'refusee' THEN 'Recommandation refusée'
              WHEN d.nature = 'reaffectation' THEN 'Réaffectation décidée'
              ELSE 'Affectation décidée' END,
         CASE WHEN d.decision = 'refusee' THEN 'affectation_refusee'
              WHEN d.nature = 'reaffectation' THEN 'reaffectation_decidee' ELSE 'affectation_decidee' END,
         d.motif, d.auteur, 'voyage', d.trip_id, d.trip_id, d.vehicle_id, d.driver_id, 'decisions_dispatch'
    FROM public.decisions_dispatch d JOIN public.trips t ON t.id = d.trip_id
  UNION ALL
  -- Suspensions et reprises
  SELECT 'suspension:' || s.id, s.cree_le, 'voyage', s.trip_id, t.reference,
         CASE s.action WHEN 'reprise' THEN 'Voyage repris' ELSE 'Voyage suspendu' END,
         CASE s.action WHEN 'reprise' THEN 'voyage_repris' ELSE 'voyage_suspendu' END,
         s.motif, s.auteur, 'voyage', s.trip_id, s.trip_id, t.vehicle_id, t.driver_id, 'suspensions_voyage'
    FROM public.suspensions_voyage s JOIN public.trips t ON t.id = s.trip_id
  UNION ALL
  -- Ticket CBG transcrit et rattache au voyage
  SELECT 'ticket_cbg:' || k.id, coalesce(k.mesure_le, k.cree_le), 'voyage', k.trip_id, t.reference,
         'Ticket CBG rattaché', 'ticket_rattache', 'Ticket ' || k.ticket, k.saisi_par, 'voyage', k.trip_id,
         k.trip_id, t.vehicle_id, t.driver_id, 'tickets_pesee_cbg'
    FROM public.tickets_pesee_cbg k JOIN public.trips t ON t.id = k.trip_id
  UNION ALL
  SELECT 'rectification_ticket:' || r.id, r.corrige_le, 'voyage', k.trip_id, t.reference,
         'Ticket CBG rectifié', 'ticket_rectifie', r.ancien_ticket || ' -> ' || r.nouveau_ticket || ' · ' || r.motif,
         r.corrige_par, 'voyage', k.trip_id, k.trip_id, t.vehicle_id, t.driver_id, 'rectifications_tickets_pesee_cbg'
    FROM public.rectifications_tickets_pesee_cbg r
    JOIN public.tickets_pesee_cbg k ON k.id = r.ticket_id
    JOIN public.trips t ON t.id = k.trip_id
  UNION ALL
  SELECT 'releve_kogon:' || k.id, coalesce(k.heure_pesee_observee, k.saisi_le), 'voyage', k.trip_id, t.reference,
         'Relevé terrain KOGON saisi', 'releve_terrain_saisi', 'Ticket ' || coalesce(k.ticket, 'non noté'),
         k.saisi_par, 'voyage', k.trip_id, k.trip_id, t.vehicle_id, t.driver_id, 'releves_terrain_kogon'
    FROM public.releves_terrain_kogon k JOIN public.trips t ON t.id = k.trip_id
  UNION ALL
  SELECT 'rapprochement:' || r.id, r.cree_le, 'voyage', r.trip_id, t.reference,
         'Pesée rapprochée du relevé CBG', 'ticket_rapproche', array_to_string(r.classes, ', '),
         NULL::uuid, 'voyage', r.trip_id, r.trip_id, t.vehicle_id, t.driver_id, 'rapprochements_pesee'
    FROM public.rapprochements_pesee r JOIN public.trips t ON t.id = r.trip_id
  UNION ALL
  -- Decision courante de la ligne de reconciliation
  SELECT 'reconciliation_ligne:' || l.id, l.decide_le, 'voyage', l.trip_id, t.reference,
         CASE l.decision WHEN 'facturable' THEN 'Ligne facturable' ELSE 'Ligne exclue' END,
         CASE l.decision WHEN 'facturable' THEN 'ligne_facturable' ELSE 'ligne_exclue' END,
         l.motif_decision, l.decide_par, 'reconciliation', l.reconciliation_id,
         l.trip_id, t.vehicle_id, t.driver_id, 'reconciliation_lignes'
    FROM public.reconciliation_lignes l JOIN public.trips t ON t.id = l.trip_id
   WHERE l.decision IS NOT NULL AND l.decide_le IS NOT NULL
  UNION ALL
  -- Cycle des fiches
  SELECT 'fiche_journal:' || j.id, j.survenu_le, 'fiche', f.id, f.numero,
         'Fiche ' || split_part(f.numero, '-', 1) || ' ' ||
         CASE WHEN j.action = 'creation' THEN 'créée'
              ELSE CASE j.etat_apres
                WHEN 'validee' THEN 'validée'
                WHEN 'annulee' THEN 'annulée'
                WHEN 'a_corriger' THEN 'renvoyée en correction'
                WHEN 'saisie_terminee' THEN 'saisie'
                WHEN 'a_controler' THEN 'soumise au contrôle'
                WHEN 'imprimee' THEN 'imprimée'
                WHEN 'remise_agent' THEN 'remise à l''agent'
                WHEN 'retournee' THEN 'retournée'
                WHEN 'archivee' THEN 'archivée'
                ELSE ': ' || replace(j.action, '_', ' ') END END,
         'fiche_' || j.action, j.motif, j.auteur, 'fiche', f.id,
         coalesce(f.trip_id, fv.trip_id), f.vehicle_id, f.driver_id, 'fiches_journal'
    FROM public.fiches_journal j
    JOIN public.fiches_terrain f ON f.id = j.fiche_id
    LEFT JOIN fiches_voyage fv ON fv.fiche_id = f.id
  UNION ALL
  -- Immobilisations et remises en service
  SELECT 'immobilisation_journal:' || j.id, j.le, 'camion', i.vehicle_id, v.registration,
         CASE j.action WHEN 'declaration' THEN 'Engin immobilisé' WHEN 'cloture' THEN 'Remise en service'
                       WHEN 'annulation' THEN 'Immobilisation annulée' ELSE 'Immobilisation corrigée' END,
         CASE j.action WHEN 'declaration' THEN 'engin_immobilise' WHEN 'cloture' THEN 'engin_remis_en_service'
                       WHEN 'annulation' THEN 'immobilisation_annulee' ELSE 'immobilisation_corrigee' END,
         coalesce(j.motif, i.cause || ' · ' || i.description), j.auteur, 'immobilisation', i.id,
         NULL::uuid, i.vehicle_id, NULL::uuid, 'immobilisations_journal'
    FROM public.immobilisations_journal j
    JOIN public.immobilisations i ON i.id = j.immobilisation_id
    JOIN public.vehicles v ON v.id = i.vehicle_id
  UNION ALL
  SELECT 'journal_flotte:' || j.id, j.le, 'camion', j.vehicle_id, v.registration,
         CASE j.action WHEN 'suspension' THEN 'Camion suspendu' WHEN 'remise_en_service' THEN 'Remise en service administrative'
                       WHEN 'reforme' THEN 'Camion réformé' ELSE 'Propriété du camion modifiée' END,
         'flotte_' || j.action, j.motif, j.auteur, 'camion', j.vehicle_id,
         NULL::uuid, j.vehicle_id, NULL::uuid, 'journal_flotte'
    FROM public.journal_flotte j JOIN public.vehicles v ON v.id = j.vehicle_id
  UNION ALL
  -- Habilitations du chauffeur
  SELECT 'habilitation:' || h.id, h.saisi_le, 'chauffeur', h.driver_id, dr.name,
         'Habilitation enregistrée', 'habilitation_enregistree',
         h.libelle || ' · du ' || to_char(h.delivre_le, 'DD/MM/YYYY') || coalesce(' au ' || to_char(h.expire_le, 'DD/MM/YYYY'), ''),
         h.saisi_par, 'chauffeur', h.driver_id, NULL::uuid, NULL::uuid, h.driver_id, 'habilitations_chauffeur'
    FROM public.habilitations_chauffeur h JOIN public.drivers dr ON dr.id = h.driver_id
  UNION ALL
  SELECT 'habilitation_retrait:' || h.id, h.revoque_le, 'chauffeur', h.driver_id, dr.name,
         'Habilitation retirée', 'habilitation_retiree', h.libelle || ' · ' || h.motif_revocation,
         NULL::uuid, 'chauffeur', h.driver_id, NULL::uuid, NULL::uuid, h.driver_id, 'habilitations_chauffeur'
    FROM public.habilitations_chauffeur h JOIN public.drivers dr ON dr.id = h.driver_id
   WHERE h.revoque_le IS NOT NULL
  UNION ALL
  -- Documents du moteur documentaire
  SELECT 'document_journal:' || j.id, j.le, 'document', d.id, d.document_number,
         CASE j.action WHEN 'genere' THEN 'Document généré' WHEN 'signature' THEN 'Document visé ou signé'
                       WHEN 'annule' THEN 'Document annulé' WHEN 'archive' THEN 'Document archivé'
                       WHEN 'reimpression' THEN 'Document réimprimé' WHEN 'remplace' THEN 'Document remplacé'
                       WHEN 'retour_recu' THEN 'Original signé reçu' ELSE 'Document : ' || replace(j.action, '_', ' ') END,
         'document_' || j.action, j.motif, j.auteur, 'document', d.id,
         CASE WHEN d.reference_type IN ('voyage', 'trip') THEN d.reference_id END, d.vehicle_id, d.driver_id,
         'documents_journal'
    FROM public.documents_journal j JOIN public.documents d ON d.id = j.document_id
)
SELECT u.id, u.quand, u.objet, u.objet_id, u.reference, u.evenement, u.code, u.detail, u.auteur,
       u.lien_type, u.lien_id, u.trip_id, u.vehicle_id, u.driver_id, u.table_source
  FROM u
 WHERE u.quand IS NOT NULL;

COMMENT ON VIEW public.v_journal_metier IS
  'Journal metier lisible (D-142, I8) : evenements des journaux existants nommes dans le vocabulaire du metier, sans recopie ; droits et perimetre du lecteur (security_invoker).';
REVOKE ALL ON public.v_journal_metier FROM PUBLIC, anon;
GRANT SELECT ON public.v_journal_metier TO authenticated, service_role;
