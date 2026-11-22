/*
  # Tonnage net SIGTB, source unique des tonnages, cachet physique de la
  # Direction generale (D-155 ; D-096, D-145, D-148, D-149, D-150, D-151)

  Migration additive et idempotente. Chaque fonction ou vue reprise l'est
  depuis sa DERNIERE definition (fichier cite en tete de chaque bloc) ; seul
  le point indique change.

  1. D-151 : pour chaque voyage pese et chaque ligne rapprochee, trois
     valeurs calculees cote serveur et conservees : net CBG (valeur originale,
     jamais modifiee), net SIGTB = brut CBG - tare SIGTB figee dans
     l'instantane du voyage (trips.tare_reference_tonnes, D-095), ecart en
     tonnes et en pourcentage. Seuil : tolerance de pesee existante
     (parametres_tolerance_pesee, repli global puis reglage
     tolerance_poids_cbg_t ; sans parametre, seul un ecart nul est dans le
     seuil : regle existante, aucune valeur inventee). Au-dela du seuil :
     classe et anomalie de pesee « ecart_net_sigtb » (circuit existant
     agir_anomalie_pesee) et anomalie de ligne « ecart_net_sigtb »
     (bloquante, forcable, levee par la cloture motivee de l'anomalie de
     pesee). Brut ou tare manquant : net SIGTB NULL, mention « brut absent »
     ou « tare absente », jamais d'estimation. La base facturable reste le
     net CBG (aucune clause contraire au dossier contractuel). Instantane :
     une ligne d'une reconciliation cloturee et un rapprochement (immuable)
     ne sont jamais recalcules ; la tare figee du voyage ne change pas si la
     reference change.
  2. Restes de D-148 / D-149 : plus de repli silencieux sur net_weight /
     load_weight (pesee KOGON au depart) ; tonnage = accepte, sinon net de
     reception CBG ; NULL si absent, compteurs « sans poids » existants.
  3. Cachet PHYSIQUE de la Direction generale au registre documents_cachets
     (tampon materiel, sans image).
*/

-- =====================================================================
-- 1. Calcul du net SIGTB : une seule regle, sans estimation.
-- =====================================================================
CREATE OR REPLACE FUNCTION public.calcul_net_sigtb(
  p_brut numeric, p_net_cbg numeric, p_tare numeric, p_seuil_t numeric, p_seuil_pct numeric
) RETURNS TABLE (net_sigtb numeric, ecart_t numeric, ecart_pct numeric, statut text, hors_seuil boolean, mention text)
LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT x.n, x.e,
         CASE WHEN x.e IS NOT NULL AND p_net_cbg > 0 THEN round(100 * x.e / p_net_cbg, 3) END,
         x.s, x.s = 'hors_seuil',
         CASE x.s
           WHEN 'brut_absent' THEN 'brut absent : net SIGTB non calcule'
           WHEN 'tare_absente' THEN 'tare absente : net SIGTB non calcule'
           WHEN 'net_cbg_absent' THEN 'net CBG absent : ecart non calculable'
           WHEN 'dans_seuil' THEN 'ecart net SIGTB / net CBG dans le seuil'
           ELSE 'ecart net SIGTB / net CBG hors seuil : anomalie a valider ; le net CBG fait foi (D-096, D-151)'
         END
    FROM (SELECT y.n, y.e,
                 CASE WHEN p_brut IS NULL OR p_brut <= 0 THEN 'brut_absent'
                      WHEN p_tare IS NULL THEN 'tare_absente'
                      WHEN p_net_cbg IS NULL THEN 'net_cbg_absent'
                      WHEN public.ecart_dans_tolerance(y.e, p_net_cbg, p_seuil_t, p_seuil_pct) THEN 'dans_seuil'
                      ELSE 'hors_seuil' END AS s
            FROM (SELECT z.n, CASE WHEN z.n IS NOT NULL AND p_net_cbg IS NOT NULL THEN round(z.n - p_net_cbg, 3) END AS e
                    FROM (SELECT CASE WHEN p_brut > 0 AND p_tare IS NOT NULL THEN round(p_brut - p_tare, 3) END AS n) z) y) x;
$$;
REVOKE ALL ON FUNCTION public.calcul_net_sigtb(numeric, numeric, numeric, numeric, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.calcul_net_sigtb(numeric, numeric, numeric, numeric, numeric) TO authenticated, service_role;
COMMENT ON FUNCTION public.calcul_net_sigtb(numeric, numeric, numeric, numeric, numeric) IS
  'D-151 : net SIGTB = brut CBG - tare SIGTB figee ; ecart = net SIGTB - net CBG ; NULL si brut ou tare absent (D-155).';

-- =====================================================================
-- 2. Classes et categories : ajout de ecart_net_sigtb (surplus compatible).
-- =====================================================================
DO $$
BEGIN
  ALTER TABLE public.rapprochements_pesee DROP CONSTRAINT IF EXISTS rapprochements_pesee_classes_check;
  ALTER TABLE public.rapprochements_pesee ADD CONSTRAINT rapprochements_pesee_classes_check
    CHECK (cardinality(classes) > 0 AND classes <@ ARRAY['concordant', 'concordant_avec_reserve', 'ecart_poids',
      'ticket_sans_fiche', 'fiche_sans_ticket', 'ticket_duplique', 'camion_non_reconnu', 'rotation_non_retrouvee',
      'donnees_incompletes', 'a_examiner', 'tare_non_reference', 'tare_non_validee', 'ecart_net_sigtb']);
  ALTER TABLE public.anomalies_pesee DROP CONSTRAINT IF EXISTS anomalies_pesee_categorie_check;
  ALTER TABLE public.anomalies_pesee ADD CONSTRAINT anomalies_pesee_categorie_check
    CHECK (categorie IN ('concordant_avec_reserve', 'ecart_poids', 'ticket_sans_fiche', 'fiche_sans_ticket',
      'ticket_duplique', 'camion_non_reconnu', 'rotation_non_retrouvee', 'donnees_incompletes', 'a_examiner',
      'tare_non_reference', 'tare_non_validee', 'ecart_net_sigtb'));
END;
$$;

-- =====================================================================
-- 3. Valeurs conservees : rapprochement de pesee (voyage pese, immuable).
-- =====================================================================
ALTER TABLE public.rapprochements_pesee ADD COLUMN IF NOT EXISTS brut_cbg numeric;
ALTER TABLE public.rapprochements_pesee ADD COLUMN IF NOT EXISTS tare_cbg numeric;
ALTER TABLE public.rapprochements_pesee ADD COLUMN IF NOT EXISTS tare_sigtb numeric;
ALTER TABLE public.rapprochements_pesee ADD COLUMN IF NOT EXISTS net_sigtb numeric;
ALTER TABLE public.rapprochements_pesee ADD COLUMN IF NOT EXISTS ecart_net_sigtb_t numeric;
ALTER TABLE public.rapprochements_pesee ADD COLUMN IF NOT EXISTS ecart_net_sigtb_pct numeric;
ALTER TABLE public.rapprochements_pesee ADD COLUMN IF NOT EXISTS statut_net_sigtb text;
ALTER TABLE public.rapprochements_pesee DROP CONSTRAINT IF EXISTS rapprochements_pesee_statut_net_sigtb_check;
ALTER TABLE public.rapprochements_pesee ADD CONSTRAINT rapprochements_pesee_statut_net_sigtb_check
  CHECK (statut_net_sigtb IS NULL OR statut_net_sigtb IN ('brut_absent', 'tare_absente', 'net_cbg_absent', 'dans_seuil', 'hors_seuil'));
COMMENT ON COLUMN public.rapprochements_pesee.net_sigtb IS
  'D-151 : brut CBG de la ligne du releve - tare SIGTB figee du voyage, calcule a l''insertion, jamais recalcule (D-155).';

-- Calcul a l'insertion (le rapprochement est immuable). Seuil = tolerance
-- deja retenue par le rapprochement. Au-dela : classe ecart_net_sigtb, donc
-- une anomalie de pesee par la boucle existante de rapprocher_pesees.
CREATE OR REPLACE FUNCTION public.calculer_net_sigtb_rapprochement()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
DECLARE l public.releves_cbg_lignes; v_tare numeric; c record;
BEGIN
  IF NEW.ligne_id IS NULL THEN RETURN NEW; END IF;  -- releve KOGON seul : aucune pesee CBG
  SELECT * INTO l FROM public.releves_cbg_lignes WHERE id = NEW.ligne_id;
  SELECT t.tare_reference_tonnes INTO v_tare FROM public.trips t WHERE t.id = NEW.trip_id;
  SELECT * INTO c FROM public.calcul_net_sigtb(l.brut, NEW.net_cbg, v_tare, NEW.tolerance_t, NEW.tolerance_pct);
  NEW.brut_cbg := l.brut;
  NEW.tare_cbg := l.tare;
  NEW.tare_sigtb := v_tare;
  NEW.net_sigtb := c.net_sigtb;
  NEW.ecart_net_sigtb_t := c.ecart_t;
  NEW.ecart_net_sigtb_pct := c.ecart_pct;
  NEW.statut_net_sigtb := c.statut;
  IF c.hors_seuil AND NOT ('ecart_net_sigtb' = ANY (NEW.classes)) THEN
    NEW.classes := array_remove(NEW.classes, 'concordant'::text) || 'ecart_net_sigtb'::text;
    NEW.detail := concat_ws(' ; ', NEW.detail,
      format('Net SIGTB %s t (brut CBG %s - tare SIGTB %s) / net CBG %s t : ecart %s t hors seuil ; le net CBG fait foi (D-096, D-151)',
             c.net_sigtb, l.brut, v_tare, NEW.net_cbg, c.ecart_t));
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.calculer_net_sigtb_rapprochement() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS calculer_net_sigtb_rapprochement ON public.rapprochements_pesee;
CREATE TRIGGER calculer_net_sigtb_rapprochement BEFORE INSERT ON public.rapprochements_pesee
  FOR EACH ROW EXECUTE FUNCTION public.calculer_net_sigtb_rapprochement();

-- =====================================================================
-- 4. Valeurs conservees : ligne rapprochee (reconciliation).
-- =====================================================================
ALTER TABLE public.reconciliation_lignes ADD COLUMN IF NOT EXISTS net_cbg numeric;
ALTER TABLE public.reconciliation_lignes ADD COLUMN IF NOT EXISTS brut_cbg numeric;
ALTER TABLE public.reconciliation_lignes ADD COLUMN IF NOT EXISTS source_pesee text;
ALTER TABLE public.reconciliation_lignes ADD COLUMN IF NOT EXISTS tare_sigtb numeric;
ALTER TABLE public.reconciliation_lignes ADD COLUMN IF NOT EXISTS net_sigtb numeric;
ALTER TABLE public.reconciliation_lignes ADD COLUMN IF NOT EXISTS ecart_net_sigtb_t numeric;
ALTER TABLE public.reconciliation_lignes ADD COLUMN IF NOT EXISTS ecart_net_sigtb_pct numeric;
ALTER TABLE public.reconciliation_lignes ADD COLUMN IF NOT EXISTS statut_net_sigtb text;
ALTER TABLE public.reconciliation_lignes ADD COLUMN IF NOT EXISTS seuil_net_sigtb_t numeric;
ALTER TABLE public.reconciliation_lignes ADD COLUMN IF NOT EXISTS seuil_net_sigtb_pct numeric;
ALTER TABLE public.reconciliation_lignes ADD COLUMN IF NOT EXISTS source_seuil_net_sigtb text;
ALTER TABLE public.reconciliation_lignes DROP CONSTRAINT IF EXISTS reconciliation_lignes_statut_net_sigtb_check;
ALTER TABLE public.reconciliation_lignes ADD CONSTRAINT reconciliation_lignes_statut_net_sigtb_check
  CHECK (statut_net_sigtb IS NULL OR statut_net_sigtb IN ('sans_pesee', 'brut_absent', 'tare_absente', 'net_cbg_absent', 'dans_seuil', 'hors_seuil'));
COMMENT ON COLUMN public.reconciliation_lignes.net_cbg IS
  'D-151 : net communique par CBG (releve officiel rapproche, sinon ticket CBG), valeur originale ; base facturable sauf clause contraire.';
COMMENT ON COLUMN public.reconciliation_lignes.net_sigtb IS
  'D-151 : brut CBG - tare SIGTB figee du voyage ; NULL si brut ou tare absent ; controle independant (D-096).';

-- Calcul a chaque ecriture d'une ligne d'une reconciliation ouverte ; une
-- reconciliation cloturee garde ses valeurs (instantane). Meme source que
-- actualiser_reconciliation : releve officiel CBG de la ligne, sinon ticket
-- CBG effectif ; brut et net de la meme source. L'anomalie ecart_net_sigtb
-- tombe quand l'anomalie de pesee correspondante a ete cloturee avec une
-- decision motivee (circuit existant, D-081, D-145).
CREATE OR REPLACE FUNCTION public.calculer_net_sigtb_ligne()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  l public.releves_cbg_lignes; k record; tol record; c record;
  v_site uuid; v_tare numeric; v_brut numeric; v_net numeric; v_source text;
BEGIN
  IF TG_OP = 'UPDATE' AND NOT EXISTS (SELECT 1 FROM public.reconciliations r
                                       WHERE r.id = NEW.reconciliation_id AND r.statut = 'ouverte') THEN
    NEW.net_cbg := OLD.net_cbg; NEW.brut_cbg := OLD.brut_cbg; NEW.source_pesee := OLD.source_pesee;
    NEW.tare_sigtb := OLD.tare_sigtb; NEW.net_sigtb := OLD.net_sigtb;
    NEW.ecart_net_sigtb_t := OLD.ecart_net_sigtb_t; NEW.ecart_net_sigtb_pct := OLD.ecart_net_sigtb_pct;
    NEW.statut_net_sigtb := OLD.statut_net_sigtb; NEW.seuil_net_sigtb_t := OLD.seuil_net_sigtb_t;
    NEW.seuil_net_sigtb_pct := OLD.seuil_net_sigtb_pct; NEW.source_seuil_net_sigtb := OLD.source_seuil_net_sigtb;
    RETURN NEW;
  END IF;
  SELECT t.tare_reference_tonnes, t.arrival_site_id INTO v_tare, v_site FROM public.trips t WHERE t.id = NEW.trip_id;
  IF NEW.releve_cbg_ligne_id IS NOT NULL THEN
    SELECT * INTO l FROM public.releves_cbg_lignes WHERE id = NEW.releve_cbg_ligne_id;
    v_source := 'releve_cbg'; v_brut := l.brut; v_net := coalesce(l.net, l.brut - l.tare);
  ELSE
    SELECT e.brut, coalesce(e.net, e.brut - e.tare) AS net INTO k
      FROM public.v_tickets_pesee_cbg_effectifs e WHERE e.trip_id = NEW.trip_id
     ORDER BY e.cree_le DESC, e.id LIMIT 1;
    IF FOUND THEN v_source := 'ticket_cbg'; v_brut := k.brut; v_net := k.net; END IF;
  END IF;
  SELECT * INTO tol FROM public.tolerance_pesee_applicable(v_site);
  SELECT * INTO c FROM public.calcul_net_sigtb(v_brut, v_net, v_tare, tol.tolerance_t, tol.tolerance_pct);
  NEW.source_pesee := v_source;
  NEW.net_cbg := v_net;
  NEW.brut_cbg := v_brut;
  NEW.tare_sigtb := v_tare;
  NEW.net_sigtb := c.net_sigtb;
  NEW.ecart_net_sigtb_t := c.ecart_t;
  NEW.ecart_net_sigtb_pct := c.ecart_pct;
  NEW.statut_net_sigtb := CASE WHEN v_source IS NULL THEN 'sans_pesee' ELSE c.statut END;
  NEW.seuil_net_sigtb_t := tol.tolerance_t;
  NEW.seuil_net_sigtb_pct := tol.tolerance_pct;
  NEW.source_seuil_net_sigtb := tol.source;
  NEW.anomalies := array_remove(coalesce(NEW.anomalies, '{}'::text[]), 'ecart_net_sigtb'::text);
  IF v_source IS NOT NULL AND c.hors_seuil AND NOT EXISTS (
       SELECT 1 FROM public.anomalies_pesee a
        WHERE (a.trip_id = NEW.trip_id OR NEW.trip_id = ANY (a.trips_concernes))
          AND a.categorie = 'ecart_net_sigtb' AND a.statut = 'cloturee'
          AND a.decision IN ('ecart_justifie', 'concordance_confirmee')) THEN
    NEW.anomalies := NEW.anomalies || 'ecart_net_sigtb'::text;
  END IF;
  RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION public.calculer_net_sigtb_ligne() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS calculer_net_sigtb_ligne ON public.reconciliation_lignes;
CREATE TRIGGER calculer_net_sigtb_ligne BEFORE INSERT OR UPDATE ON public.reconciliation_lignes
  FOR EACH ROW EXECUTE FUNCTION public.calculer_net_sigtb_ligne();

-- ligne_bloquee : reprise de 20261201170000 ; D-155 : ecart_net_sigtb
-- bloque (decision humaine) et reste forcable (ligne_non_forcable inchangee).
CREATE OR REPLACE FUNCTION public.ligne_bloquee(p_anomalies text[])
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT p_anomalies && ARRAY['base_absente', 'litige', 'rejet', 'ecart_hors_tolerance',
    'ecart_double_pesee', 'sans_double_pesee', 'sans_ticket_cbg', 'ticket_rectifie',
    'ticket_double', 'non_accepte', 'net_superieur_capacite',
    'releve_cbg_ambigu', 'ecart_releve_cbg', 'anomalie_pesee_ouverte', 'sans_releve_cbg', 'releve_non_rapproche',
    'acceptation_ecart', 'ecart_net_sigtb'];
$$;

-- =====================================================================
-- 5. Voyage pese : net CBG, net SIGTB, ecart et statut (lecture, source
--    unique des ecrans et des dossiers). Entrees toutes figees : valeurs
--    originales CBG (immuables) et tare figee du voyage.
-- =====================================================================
CREATE OR REPLACE VIEW public.v_tonnage_net_voyages WITH (security_invoker = true) AS
SELECT t.id AS trip_id, t.reference, t.planned_date AS jour, t.etat::text AS etat,
       s.source_pesee, s.ticket, s.brut_cbg, s.tare_cbg, s.net_cbg,
       t.tare_reference_id, t.tare_reference_tonnes AS tare_sigtb, t.tare_figee_le,
       c.net_sigtb, c.ecart_t AS ecart_net_sigtb_t, c.ecart_pct AS ecart_net_sigtb_pct,
       CASE WHEN s.source_pesee IS NULL THEN 'sans_pesee' ELSE c.statut END AS statut_net_sigtb,
       CASE WHEN s.source_pesee IS NULL THEN 'aucune pesee CBG rattachee' ELSE c.mention END AS mention,
       tol.tolerance_t AS seuil_t, tol.tolerance_pct AS seuil_pct, tol.source AS source_seuil,
       t.accepted_tonnage AS tonnes_acceptees,
       'net_cbg'::text AS base_facturable,
       CASE WHEN s.source_pesee IS NULL THEN 'sans_donnees' WHEN c.net_sigtb IS NULL THEN 'partielle' ELSE 'mesure' END AS fiabilite
  FROM public.trips t
  LEFT JOIN LATERAL (
    SELECT x.ticket, x.net_cbg, l.brut, l.tare
      FROM public.v_rapprochements_pesee_courants x
      JOIN public.releves_cbg r ON r.id = x.releve_id AND r.annule_le IS NULL
      JOIN public.releves_cbg_lignes l ON l.id = x.ligne_id
     WHERE x.trip_id = t.id
     ORDER BY x.passe_le DESC, x.id LIMIT 1) rp ON true
  LEFT JOIN LATERAL (
    SELECT e.ticket, e.brut, e.tare, coalesce(e.net, e.brut - e.tare) AS net
      FROM public.v_tickets_pesee_cbg_effectifs e
     WHERE e.trip_id = t.id ORDER BY e.cree_le DESC, e.id LIMIT 1) tk ON true
  LEFT JOIN LATERAL (
    SELECT CASE WHEN rp.net_cbg IS NOT NULL OR rp.brut IS NOT NULL THEN 'releve_cbg'
                WHEN tk.ticket IS NOT NULL OR tk.brut IS NOT NULL OR tk.net IS NOT NULL THEN 'ticket_cbg' END AS source_pesee,
           CASE WHEN rp.net_cbg IS NOT NULL OR rp.brut IS NOT NULL THEN rp.ticket ELSE tk.ticket END AS ticket,
           CASE WHEN rp.net_cbg IS NOT NULL OR rp.brut IS NOT NULL THEN rp.brut ELSE tk.brut END AS brut_cbg,
           CASE WHEN rp.net_cbg IS NOT NULL OR rp.brut IS NOT NULL THEN rp.tare ELSE tk.tare END AS tare_cbg,
           CASE WHEN rp.net_cbg IS NOT NULL OR rp.brut IS NOT NULL THEN rp.net_cbg ELSE tk.net END AS net_cbg) s ON true
  LEFT JOIN LATERAL (SELECT * FROM public.tolerance_pesee_applicable(t.arrival_site_id)) tol ON true
  LEFT JOIN LATERAL (SELECT * FROM public.calcul_net_sigtb(s.brut_cbg, s.net_cbg, t.tare_reference_tonnes,
                                                            tol.tolerance_t, tol.tolerance_pct)) c ON true;
REVOKE ALL ON public.v_tonnage_net_voyages FROM PUBLIC, anon;
GRANT SELECT ON public.v_tonnage_net_voyages TO authenticated, service_role;
COMMENT ON VIEW public.v_tonnage_net_voyages IS
  'D-151 / D-155 : net CBG (base facturable), net SIGTB (brut CBG - tare figee), ecart, statut et fiabilite par voyage.';

-- =====================================================================
-- 6. Dossiers du voyage (lecture) et restes de D-148 : chaque objet repris
--    de sa derniere definition.
-- =====================================================================
-- dossier_pesee : reprise de 20261128100000_lot4_dossier_pesee.sql ; D-155 : net SIGTB lu dans v_tonnage_net_voyages.
CREATE OR REPLACE FUNCTION public.dossier_pesee(p_trip uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $fn$
DECLARE
  v_t record;
  v_ticket record;
  v_rap record;
  v_tol record;
  v_net_sigtb numeric;
  v_net_cbg numeric;
  v_ecart numeric;
  v_ecart_pct numeric;
  v_dans_tolerance boolean;
  v_statut text;
  v_n record;
  v_detail text;
BEGIN
  IF p_trip IS NULL OR NOT (public.has_module_view('trips') OR public.is_admin()) THEN
    RETURN NULL;
  END IF;

  SELECT t.id, t.reference, t.planned_date, t.etat, t.departure_site_id, t.arrival_site_id,
         t.vehicle_id, t.driver_id, t.gross_weight, t.tare_weight, t.net_weight,
         t.net_weight_reception, t.accepted_tonnage,
         t.tare_reference_id, t.tare_reference_tonnes, t.tare_reference_configuration, t.tare_figee_le,
         v.registration
    INTO v_t
    FROM public.trips t
    LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
   WHERE t.id = p_trip;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  SELECT k.id, k.ticket, k.brut, k.tare, k.net, k.mesure_le, k.document_ref,
         k.origine, k.motif_rattachement, k.saisi_par, k.cree_le
    INTO v_ticket
    FROM public.tickets_pesee_cbg k
   WHERE k.trip_id = p_trip
   ORDER BY k.mesure_le DESC NULLS LAST, k.cree_le DESC
   LIMIT 1;

  SELECT rp.id, rp.ticket, rp.net_cbg, rp.net_kogon, rp.ecart_t, rp.ecart_pct,
         rp.tolerance_t, rp.tolerance_pct, rp.source_tolerance, rp.classes, rp.detail,
         rp.date_cbg, rp.cree_le
    INTO v_rap
    FROM public.rapprochements_pesee rp
   WHERE rp.trip_id = p_trip
   ORDER BY rp.cree_le DESC
   LIMIT 1;

  -- D-155 : controle lu dans la source unique v_tonnage_net_voyages (releve
  -- officiel CBG rapproche, sinon ticket CBG ; tare figee de la rotation ;
  -- seuil = tolerance de pesee du site d'arrivee, comme la reconciliation).
  SELECT * INTO v_tol FROM public.tolerance_pesee_applicable(v_t.arrival_site_id);
  SELECT * INTO v_n FROM public.v_tonnage_net_voyages n WHERE n.trip_id = p_trip;
  v_net_cbg := v_n.net_cbg;
  v_net_sigtb := v_n.net_sigtb;
  v_ecart := v_n.ecart_net_sigtb_t;
  v_ecart_pct := v_n.ecart_net_sigtb_pct;
  v_dans_tolerance := CASE v_n.statut_net_sigtb WHEN 'dans_seuil' THEN true WHEN 'hors_seuil' THEN false END;
  v_statut := CASE v_n.statut_net_sigtb WHEN 'sans_pesee' THEN 'sans_ticket' WHEN 'dans_seuil' THEN 'dans_tolerance'
                                        WHEN 'hors_seuil' THEN 'ecart' ELSE coalesce(v_n.statut_net_sigtb, 'sans_ticket') END;
  v_detail := coalesce(v_n.mention, 'Aucun ticket CBG rattache a ce voyage');

  RETURN jsonb_build_object(
    'lisible', true,
    'voyage', jsonb_build_object(
      'id', v_t.id, 'reference', v_t.reference, 'date_planifiee', v_t.planned_date,
      'etat', v_t.etat, 'site_depart_id', v_t.departure_site_id,
      'site_arrivee_id', v_t.arrival_site_id, 'immatriculation', v_t.registration
    ),
    'tare_applicable', jsonb_build_object(
      'reference_id', v_t.tare_reference_id,
      'tonnes', v_t.tare_reference_tonnes,
      'configuration', v_t.tare_reference_configuration,
      'figee_le', v_t.tare_figee_le,
      'statut_reference', (SELECT tr.statut FROM public.tare_references tr WHERE tr.id = v_t.tare_reference_id),
      'valide_le', (SELECT tr.valide_le FROM public.tare_references tr WHERE tr.id = v_t.tare_reference_id)
    ),
    'poids_rotation', jsonb_build_object(
      'brut', v_t.gross_weight, 'tare_saisie', v_t.tare_weight, 'net', v_t.net_weight,
      'net_reception', v_t.net_weight_reception, 'tonnes_acceptees', v_t.accepted_tonnage
    ),
    'ticket', CASE WHEN v_ticket.id IS NULL THEN NULL ELSE jsonb_build_object(
      'id', v_ticket.id, 'ticket', v_ticket.ticket, 'brut', v_ticket.brut,
      'tare', v_ticket.tare, 'net', v_ticket.net, 'mesure_le', v_ticket.mesure_le,
      'document_ref', v_ticket.document_ref, 'origine', v_ticket.origine,
      'motif_rattachement', v_ticket.motif_rattachement, 'saisi_par', v_ticket.saisi_par,
      'cree_le', v_ticket.cree_le
    ) END,
    'rectifications', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', rc.id, 'ancien_ticket', rc.ancien_ticket, 'ancien_brut', rc.ancien_brut,
        'ancienne_tare', rc.ancienne_tare, 'ancien_net', rc.ancien_net,
        'ancien_document_ref', rc.ancien_document_ref,
        'nouveau_ticket', rc.nouveau_ticket, 'nouveau_brut', rc.nouveau_brut,
        'nouvelle_tare', rc.nouvelle_tare, 'nouveau_net', rc.nouveau_net,
        'nouveau_document_ref', rc.nouveau_document_ref,
        'motif', rc.motif, 'corrige_par', rc.corrige_par, 'corrige_le', rc.corrige_le
      ) ORDER BY rc.corrige_le)
      FROM public.rectifications_tickets_pesee_cbg rc
      JOIN public.tickets_pesee_cbg k2 ON k2.id = rc.ticket_id
     WHERE k2.trip_id = p_trip
    ), '[]'::jsonb),
    'rapprochement', CASE WHEN v_rap.id IS NULL THEN NULL ELSE jsonb_build_object(
      'id', v_rap.id, 'ticket', v_rap.ticket, 'net_cbg', v_rap.net_cbg,
      'net_kogon', v_rap.net_kogon, 'ecart_t', v_rap.ecart_t, 'ecart_pct', v_rap.ecart_pct,
      'tolerance_t', v_rap.tolerance_t, 'tolerance_pct', v_rap.tolerance_pct,
      'source_tolerance', v_rap.source_tolerance, 'classes', v_rap.classes,
      'detail', v_rap.detail, 'date_cbg', v_rap.date_cbg, 'cree_le', v_rap.cree_le
    ) END,
    'anomalies', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', a.id, 'categorie', a.categorie, 'gravite', a.gravite,
        'description', a.description, 'statut', a.statut, 'decision', a.decision,
        'commentaire', a.commentaire, 'preuve_ref', a.preuve_ref,
        'soumis_le', a.soumis_le, 'conclu_le', a.conclu_le, 'cloture_le', a.cloture_le
      ) ORDER BY a.cree_le)
      FROM public.anomalies_pesee a WHERE a.trip_id = p_trip
    ), '[]'::jsonb),
    'ecarts_releve', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', er.id, 'nature', er.nature, 'detail', er.detail,
        'ecart_net', er.ecart_net, 'decision', er.decision, 'motif', er.motif,
        'decide_le', er.decide_le
      ) ORDER BY er.id)
      FROM public.ecarts_releve_cbg er
      JOIN public.tickets_pesee_cbg k3 ON k3.id = er.ticket_id
     WHERE k3.trip_id = p_trip
    ), '[]'::jsonb),
    'controle', jsonb_build_object(
      'brut_cbg', v_n.brut_cbg,
      'source_pesee', v_n.source_pesee,
      'mention', v_n.mention,
      'tare_applicable', v_t.tare_reference_tonnes,
      'net_cbg', v_net_cbg,
      'net_sigtb', v_net_sigtb,
      'ecart_t', v_ecart,
      'ecart_pct', v_ecart_pct,
      'tolerance_t', v_tol.tolerance_t,
      'tolerance_pct', v_tol.tolerance_pct,
      'source_tolerance', v_tol.source,
      'dans_tolerance', v_dans_tolerance,
      'statut', v_statut,
      'regle', 'TONNAGE NET = POIDS BRUT CBG - TARE APPLICABLE DU VEHICULE',
      'detail', v_detail,
      'source', 'v_tonnage_net_voyages : releve officiel CBG rapproche, sinon ticket CBG (valeurs originales) ; trips.tare_reference_* (tare figee a la rotation) ; parametres_tolerance_pesee (D-151, D-155)'
    )
  );
END;
$fn$;

-- dossier_rotation : reprise de 20261128000000_lot3_dossier_rotation.sql ; D-155 : bloc tonnage_net.
CREATE OR REPLACE FUNCTION public.dossier_rotation(p_trip uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $fn$
DECLARE
  v_t record;
  v_nb_releves integer;
  v_km_min numeric;
  v_km_max numeric;
  v_km_parcourus numeric;
  v_source_km text;
BEGIN
  IF p_trip IS NULL OR NOT (public.has_module_view('trips') OR public.is_admin()) THEN
    RETURN NULL;
  END IF;

  SELECT t.id, t.reference, t.etat, t.status, t.planned_date, t.start_date,
         t.vehicle_id, t.driver_id, t.trailer_id, t.shift_id, t.client_id, t.loader_vehicle_id,
         t.departure_site_id, t.arrival_site_id,
         t.estimated_distance_km, t.actual_departure_time, t.actual_arrival_time,
         t.km_start, t.km_end, t.gross_weight, t.tare_weight, t.net_weight, t.load_weight,
         t.net_weight_reception, t.accepted_tonnage, t.material_type, t.notes,
         t.tare_reference_id, t.tare_reference_tonnes, t.tare_reference_configuration, t.tare_figee_le,
         t.etat_modifie_le, t.created_at, t.updated_at,
         v.registration, v.brand_model, v.capacity_tonnes, v.proprietaire, v.transporteur, v.contrat_id,
         d.name AS chauffeur_nom, d.license_number,
         sd.name AS site_depart, sa.name AS site_arrivee,
         ws.display_name AS shift_libelle,
         c.reference AS contrat_reference, c.intitule AS contrat_intitule, c.nature AS contrat_nature
    INTO v_t
    FROM public.trips t
    LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
    LEFT JOIN public.drivers d ON d.id = t.driver_id
    LEFT JOIN public.sites sd ON sd.id = t.departure_site_id
    LEFT JOIN public.sites sa ON sa.id = t.arrival_site_id
    LEFT JOIN public.work_shifts ws ON ws.id = t.shift_id
    LEFT JOIN public.contrats c ON c.id = v.contrat_id
   WHERE t.id = p_trip;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  SELECT count(*), min(r.valeur_km), max(r.valeur_km)
    INTO v_nb_releves, v_km_min, v_km_max
    FROM public.releves_compteur r
   WHERE r.trip_id = p_trip;

  IF v_nb_releves >= 2 AND v_km_min IS NOT NULL AND v_km_max IS NOT NULL THEN
    v_km_parcourus := v_km_max - v_km_min;
    v_source_km := 'releves_compteur du voyage (maximum - minimum)';
  ELSIF v_t.km_start IS NOT NULL AND v_t.km_end IS NOT NULL THEN
    v_km_parcourus := v_t.km_end - v_t.km_start;
    v_source_km := 'trips.km_start et trips.km_end';
  ELSE
    v_km_parcourus := NULL;
    v_source_km := 'sans releve kilometrique exploitable pour ce voyage';
  END IF;

  RETURN jsonb_build_object(
    'lisible', true,
    'voyage', jsonb_build_object(
      'id', v_t.id, 'reference', v_t.reference, 'etat', v_t.etat, 'statut_enum', v_t.status,
      'date_planifiee', v_t.planned_date, 'date_debut', v_t.start_date,
      'depart_effectif', v_t.actual_departure_time, 'arrivee_effective', v_t.actual_arrival_time,
      'materiau', v_t.material_type, 'note', v_t.notes,
      'etat_modifie_le', v_t.etat_modifie_le, 'cree_le', v_t.created_at, 'modifie_le', v_t.updated_at
    ),
    'camion', CASE WHEN v_t.vehicle_id IS NULL THEN NULL ELSE jsonb_build_object(
      'id', v_t.vehicle_id, 'immatriculation', v_t.registration, 'modele', v_t.brand_model,
      'capacite_tonnes', v_t.capacity_tonnes, 'proprietaire', v_t.proprietaire,
      'transporteur', v_t.transporteur
    ) END,
    'chauffeur', CASE WHEN v_t.driver_id IS NULL THEN NULL ELSE jsonb_build_object(
      'id', v_t.driver_id, 'nom', v_t.chauffeur_nom, 'permis', v_t.license_number
    ) END,
    'shift', CASE WHEN v_t.shift_id IS NULL THEN NULL ELSE jsonb_build_object(
      'id', v_t.shift_id, 'libelle', v_t.shift_libelle
    ) END,
    'sites', jsonb_build_object(
      'depart', CASE WHEN v_t.departure_site_id IS NULL THEN NULL ELSE jsonb_build_object('id', v_t.departure_site_id, 'nom', v_t.site_depart) END,
      'arrivee', CASE WHEN v_t.arrival_site_id IS NULL THEN NULL ELSE jsonb_build_object('id', v_t.arrival_site_id, 'nom', v_t.site_arrivee) END
    ),
    'contrat', CASE WHEN v_t.contrat_id IS NULL THEN NULL ELSE jsonb_build_object(
      'id', v_t.contrat_id, 'reference', v_t.contrat_reference, 'intitule', v_t.contrat_intitule,
      'nature', v_t.contrat_nature
    ) END,
    'chargement', CASE WHEN v_t.loader_vehicle_id IS NULL THEN NULL ELSE jsonb_build_object(
      'engin_id', v_t.loader_vehicle_id
    ) END,
    'kilometrage', jsonb_build_object(
      'km_parcourus', v_km_parcourus, 'source', v_source_km,
      'km_debut_saisi', v_t.km_start, 'km_fin_saisi', v_t.km_end,
      'nb_releves', v_nb_releves,
      'releves', coalesce((
        SELECT jsonb_agg(jsonb_build_object(
          'id', r.id, 'moment', r.moment, 'valeur_km', r.valeur_km, 'releve_le', r.releve_le,
          'source', r.source, 'reference_piece', r.reference_piece, 'motif', r.motif
        ) ORDER BY r.releve_le)
        FROM public.releves_compteur r WHERE r.trip_id = p_trip
      ), '[]'::jsonb)
    ),
    'evenements', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'etat_avant', e.etat_avant, 'etat_apres', e.etat_apres,
        'survenu_le', e.survenu_le, 'enregistre_le', e.enregistre_le,
        'origine', e.origine, 'auteur', e.auteur, 'note', e.note, 'donnees', e.donnees
      ) ORDER BY e.survenu_le, e.enregistre_le)
      FROM public.trip_events e WHERE e.trip_id = p_trip
    ), '[]'::jsonb),
    'verifications', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'evenement', x.evenement_id, 'statut', x.statut, 'motif', x.motif,
        'rang', x.rang, 'cree_le', x.cree_le
      ) ORDER BY x.rang)
      FROM public.verifications_evenements_voyage x WHERE x.trip_id = p_trip
    ), '[]'::jsonb),
    'incidents', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', i.id, 'numero', i.numero, 'type', i.type, 'gravite', i.severity,
        'survenu_le', i.incident_time, 'lieu', i.lieu, 'description', i.description,
        'statut', i.statut, 'cout_estime', i.estimated_cost, 'cause', i.cause,
        'conclusion', i.conclusion
      ) ORDER BY i.incident_time)
      FROM public.incidents i WHERE i.trip_id = p_trip
    ), '[]'::jsonb),
    'pesee', jsonb_build_object(
      'tare_reference', jsonb_build_object(
        'reference_id', v_t.tare_reference_id, 'tonnes', v_t.tare_reference_tonnes,
        'configuration', v_t.tare_reference_configuration, 'figee_le', v_t.tare_figee_le
      ),
      'poids', jsonb_build_object(
        'brut', v_t.gross_weight, 'tare_saisie', v_t.tare_weight, 'net', v_t.net_weight,
        'charge', v_t.load_weight, 'net_reception', v_t.net_weight_reception,
        'tonnes_acceptees', v_t.accepted_tonnage
      ),
      'tickets', coalesce((
        SELECT jsonb_agg(jsonb_build_object(
          'id', k.id, 'ticket', k.ticket, 'brut', k.brut, 'tare', k.tare, 'net', k.net,
          'mesure_le', k.mesure_le, 'document_ref', k.document_ref, 'origine', k.origine,
          'motif_rattachement', k.motif_rattachement
        ) ORDER BY k.mesure_le)
        FROM public.tickets_pesee_cbg k WHERE k.trip_id = p_trip
      ), '[]'::jsonb),
      -- D-155 : net CBG, net SIGTB, ecart et statut (source unique).
      'tonnage_net', (SELECT to_jsonb(x) - 'trip_id' FROM public.v_tonnage_net_voyages x WHERE x.trip_id = p_trip),
      'rapprochements', coalesce((
        SELECT jsonb_agg(jsonb_build_object(
          'id', rp.id, 'ticket', rp.ticket, 'net_cbg', rp.net_cbg, 'net_kogon', rp.net_kogon,
          'ecart_t', rp.ecart_t, 'ecart_pct', rp.ecart_pct, 'classes', rp.classes,
          'detail', rp.detail, 'date_cbg', rp.date_cbg
        ) ORDER BY rp.cree_le)
        FROM public.rapprochements_pesee rp WHERE rp.trip_id = p_trip
      ), '[]'::jsonb)
    ),
    'fiches', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', f.id, 'numero', f.numero, 'type', f.type, 'date_fiche', f.date_fiche,
        'statut', f.statut, 'etat', f.etat, 'site_id', f.site_id, 'shift_id', f.shift_id
      ) ORDER BY f.date_fiche)
      FROM public.fiches_terrain f WHERE f.trip_id = p_trip
    ), '[]'::jsonb),
    'pieces', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', p.id, 'nom', p.nom, 'type_mime', p.type_mime, 'module', p.module,
        'objet_type', p.objet_type, 'statut', p.statut, 'depose_le', p.depose_le
      ) ORDER BY p.depose_le)
      FROM public.pieces_jointes p
     WHERE p.objet_id = p_trip AND p.objet_type IN ('trip', 'voyage', 'rotation')
       AND p.annule_le IS NULL
    ), '[]'::jsonb)
  );
END;
$fn$;

-- v_pneus_indicateurs : reprise de 20261121230000_pneus_cycle_de_vie.sql ; D-155 : tonnes = accepte, sinon net du ticket CBG effectif (un seul par voyage).
CREATE OR REPLACE VIEW public.v_pneus_indicateurs WITH (security_invoker = true) AS
WITH m AS (
  SELECT m.tire_id, m.vehicle_id, m.monte_le, coalesce(m.demonte_le, now()) AS fin, m.km_parcourus,
         h.nb_pointages, h.heures, v.nb_voyages, v.nb_sans_ticket, v.tonnes
    FROM public.v_pneus_montages m
    LEFT JOIN LATERAL (
      SELECT count(*)::int AS nb_pointages, sum(p.heures_marche) AS heures
        FROM public.pointages_engins p JOIN public.fiches_terrain f ON f.id = p.fiche_id
       WHERE p.vehicle_id = m.vehicle_id AND f.statut <> 'annulee'
         AND f.date_fiche BETWEEN m.monte_le::date AND coalesce(m.demonte_le, now())::date) h ON true
    LEFT JOIN LATERAL (
      SELECT count(*)::int AS nb_voyages,
             count(*) FILTER (WHERE coalesce(tr.accepted_tonnage, k.net) IS NULL)::int AS nb_sans_ticket,
             sum(coalesce(tr.accepted_tonnage, k.net)) AS tonnes
        FROM public.trips tr
        LEFT JOIN LATERAL (SELECT e.net FROM public.v_tickets_pesee_cbg_effectifs e
                            WHERE e.trip_id = tr.id ORDER BY e.cree_le DESC, e.id LIMIT 1) k ON true
       WHERE tr.vehicle_id = m.vehicle_id AND tr.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
         AND tr.planned_date BETWEEN m.monte_le::date AND coalesce(m.demonte_le, now())::date) v ON true
), a AS (
  SELECT m.tire_id, count(*)::int AS nb_montages,
         CASE WHEN bool_and(m.km_parcourus IS NOT NULL) THEN sum(m.km_parcourus) END AS km,
         CASE WHEN bool_and(m.nb_pointages > 0) THEN sum(m.heures) END AS heures,
         CASE WHEN bool_and(m.nb_voyages > 0 AND m.nb_sans_ticket = 0) THEN sum(m.tonnes) END AS tonnes
    FROM m GROUP BY m.tire_id
)
SELECT t.id AS tire_id, t.code_sigtb, c.total AS cout_total, a.nb_montages, a.km, a.heures, a.tonnes,
       CASE WHEN c.total IS NOT NULL AND a.km > 0 THEN round(c.total / a.km, 2) END AS cout_km,
       CASE WHEN c.total IS NOT NULL AND a.heures > 0 THEN round(c.total / a.heures, 2) END AS cout_heure,
       CASE WHEN c.total IS NOT NULL AND a.tonnes > 0 THEN round(c.total / a.tonnes, 2) END AS cout_tonne,
       CASE WHEN c.total IS NULL OR NOT a.km > 0 OR a.km IS NULL THEN 'donnees insuffisantes' END AS libelle_km,
       CASE WHEN c.total IS NULL OR NOT a.heures > 0 OR a.heures IS NULL THEN 'donnees insuffisantes' END AS libelle_heure,
       CASE WHEN c.total IS NULL OR NOT a.tonnes > 0 OR a.tonnes IS NULL THEN 'donnees insuffisantes' END AS libelle_tonne
  FROM public.tires t
  LEFT JOIN public.v_pneus_couts_synthese c ON c.tire_id = t.id
  LEFT JOIN a ON a.tire_id = t.id;

-- indicateurs_pilotage : reprise de 20261121150000_decisions_hse.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE FUNCTION public.indicateurs_pilotage(
  p_debut date, p_fin date, p_site uuid DEFAULT NULL, p_shift uuid DEFAULT NULL, p_vehicule uuid DEFAULT NULL, p_partenaire text DEFAULT NULL
) RETURNS TABLE (domaine text, code text, libelle text, valeur numeric, unite text, source text, fiabilite text, detail text,
                 periode_debut date, periode_fin date, calcule_le timestamptz, nature text)
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  v_livres integer; v_sans_poids integer; v_tonnes numeric; v_acceptees numeric; v_cible numeric;
  v_litres numeric; v_debut timestamptz; v_fin timestamptz; r record;
  v_part text := lower(nullif(btrim(coalesce(p_partenaire, '')), ''));
  v_engin boolean;
  -- Visibilite par domaine (memes droits que la RLS des tables lues) : un
  -- domaine illisible ressort « sans donnees », jamais 0 mesure (R3-6).
  v_adm boolean := public.is_admin();
  v_trips boolean; v_plan boolean; v_veh boolean; v_maint boolean; v_fuel boolean; v_interv boolean;
  v_inc boolean; v_ctrl boolean; v_achats boolean; v_pay boolean;
  c_masque constant text := 'Non visible avec vos droits de lecture';
  v_na_shift constant text := 'Filtre shift sans objet pour cet indicateur';
  v_na_engin constant text := 'Filtre véhicule ou partenaire sans objet pour cet indicateur';
  v_na_filtre constant text := 'Indicateur global : sans objet avec un filtre shift, véhicule ou partenaire';
BEGIN
  IF p_debut IS NULL OR p_fin IS NULL OR p_fin < p_debut THEN
    RAISE EXCEPTION 'Periode invalide' USING ERRCODE = '22023';
  END IF;
  IF p_fin - p_debut > 366 THEN RAISE EXCEPTION 'Periode limitee a un an' USING ERRCODE = '22023'; END IF;
  v_trips := v_adm OR public.has_module_view('trips');
  v_plan := v_adm OR public.has_module_view('planning');
  v_veh := v_adm OR public.has_module_view('vehicles');
  v_maint := v_adm OR public.has_module_view('maintenance');
  v_fuel := v_adm OR public.has_module_view('fuel');
  v_interv := v_adm OR public.has_module_view('maintenance') OR public.has_module_view('contracts');
  v_inc := v_adm OR public.has_module_view('trips') OR public.has_module_view('reports');
  v_ctrl := v_adm OR public.has_module_view('trips') OR public.has_module_view('vehicles');
  v_achats := v_adm OR public.has_module_view('purchases') OR public.has_module_view('stock');
  v_pay := v_adm OR public.has_module_view('invoices') OR public.has_module_view('contracts');
  v_engin := p_vehicule IS NOT NULL OR v_part IS NOT NULL;
  v_debut := p_debut::timestamptz;
  v_fin := (p_fin + 1)::timestamptz;
  periode_debut := p_debut; periode_fin := p_fin; calcule_le := now();

  -- Production
  SELECT count(*) FILTER (WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')),
         count(*) FILTER (WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
                          AND coalesce(t.accepted_tonnage, t.net_weight_reception) IS NULL),
         sum(coalesce(t.accepted_tonnage, t.net_weight_reception))
           FILTER (WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')),
         sum(t.accepted_tonnage) FILTER (WHERE t.etat IN ('ACCEPTED', 'CLOSED'))
    INTO v_livres, v_sans_poids, v_tonnes, v_acceptees
    FROM public.trips t
   WHERE t.planned_date BETWEEN p_debut AND p_fin AND (p_site IS NULL OR t.departure_site_id = p_site)
     AND (p_shift IS NULL OR t.shift_id = p_shift)
     AND (NOT v_engin OR public.engin_retenu(t.vehicle_id, p_vehicule, v_part));
  -- Objectif : de journee sans filtre shift (D-023), du shift sinon ; aucun
  -- objectif n'est rattache a un engin ou a un partenaire.
  IF NOT v_engin THEN
    SELECT sum(o.tonnes_cible) INTO v_cible FROM public.objectifs_production o
     WHERE o.statut = 'actif' AND o.date_plan BETWEEN p_debut AND p_fin AND (p_site IS NULL OR o.site_id = p_site)
       AND (CASE WHEN p_shift IS NULL THEN o.shift_id IS NULL ELSE o.shift_id = p_shift END);
  END IF;

  nature := 'periode';
  domaine := 'Production'; code := 'voyages_livres'; libelle := 'Voyages livrés'; valeur := v_livres; unite := 'voyages';
  source := 'trips (états livré, accepté, clôturé, en litige ; date prévue ; site de départ)';
  fiabilite := CASE WHEN v_livres = 0 THEN 'sans_donnees' ELSE 'mesure' END; detail := NULL;
  IF NOT v_trips THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'tonnes_livrees'; libelle := 'Tonnes livrées'; valeur := round(v_tonnes, 2); unite := 't';
  source := 'trips : tonnage accepté, sinon net de réception CBG (aucun repli sur la pesée KOGON, D-155)';
  fiabilite := CASE WHEN v_livres = 0 THEN 'sans_donnees' WHEN v_sans_poids > 0 THEN 'partielle' ELSE 'mesure' END;
  detail := CASE WHEN v_sans_poids > 0 THEN v_sans_poids || ' voyage(s) livré(s) sans poids, non comptés' END;
  IF NOT v_trips THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'tonnes_acceptees'; libelle := 'Tonnes acceptées par CBG'; valeur := round(v_acceptees, 2); unite := 't';
  source := 'trips.accepted_tonnage (voyages acceptés ou clôturés)';
  fiabilite := CASE WHEN v_acceptees IS NULL THEN 'sans_donnees' ELSE 'mesure' END; detail := NULL;
  IF NOT v_trips THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'objectif'; libelle := 'Objectif de production'; valeur := round(v_cible, 2); unite := 't';
  source := CASE WHEN p_shift IS NULL THEN 'objectifs_production actifs de journée (D-023)' ELSE 'objectifs_production actifs du shift (D-023)' END;
  fiabilite := CASE WHEN v_cible IS NULL THEN 'sans_donnees' ELSE 'mesure' END;
  detail := CASE WHEN v_engin THEN v_na_engin END;
  IF NOT v_plan THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'realisation'; libelle := 'Réalisation de l''objectif'; unite := '%';
  valeur := CASE WHEN v_cible > 0 AND v_tonnes IS NOT NULL THEN round(100 * v_tonnes / v_cible, 1) END;
  source := 'tonnes livrées / objectif';
  fiabilite := CASE WHEN valeur IS NULL THEN 'sans_donnees' WHEN v_sans_poids > 0 THEN 'partielle' ELSE 'mesure' END;
  detail := CASE WHEN v_engin THEN v_na_engin END;
  IF NOT (v_trips AND v_plan) THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  -- Tickets
  domaine := 'Tickets CBG'; code := 'livres_sans_ticket'; libelle := 'Voyages livrés sans ticket CBG'; unite := 'voyages';
  SELECT count(*) INTO valeur FROM public.v_voyages_livres_sans_ticket v JOIN public.trips t ON t.id = v.id
   WHERE v.planned_date BETWEEN p_debut AND p_fin AND (p_site IS NULL OR v.departure_site_id = p_site)
     AND (p_shift IS NULL OR t.shift_id = p_shift)
     AND (NOT v_engin OR public.engin_retenu(v.vehicle_id, p_vehicule, v_part));
  source := 'v_voyages_livres_sans_ticket (D-050)'; fiabilite := CASE WHEN v_livres = 0 THEN 'sans_donnees' ELSE 'mesure' END; detail := NULL;
  IF NOT v_trips THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  -- Flotte (instantanes, a l'heure du calcul)
  domaine := 'Flotte'; code := 'engins_actifs'; libelle := 'Engins en service'; unite := 'engins'; nature := 'instantane'; detail := NULL;
  source := 'vehicles (statut actif, à l''heure du calcul)';
  IF p_shift IS NOT NULL THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_shift;
  ELSE
    SELECT count(*) INTO valeur FROM public.vehicles v WHERE v.status = 'active' AND (p_site IS NULL OR v.site_id = p_site)
       AND (NOT v_engin OR public.engin_retenu(v.id, p_vehicule, v_part));
    fiabilite := CASE WHEN valeur = 0 THEN 'sans_donnees' ELSE 'mesure' END;
  END IF;
  IF NOT v_veh THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'immobilisations_ouvertes'; libelle := 'Immobilisations en cours'; unite := 'engins'; detail := NULL;
  source := 'immobilisations ouvertes, sans fin (D-022)';
  IF p_shift IS NOT NULL THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_shift;
  ELSE
    SELECT count(*) INTO valeur FROM public.immobilisations i JOIN public.vehicles v ON v.id = i.vehicle_id
     WHERE i.statut = 'ouverte' AND i.fin IS NULL AND (p_site IS NULL OR v.site_id = p_site)
       AND (NOT v_engin OR public.engin_retenu(v.id, p_vehicule, v_part));
    fiabilite := 'mesure';
  END IF;
  IF NOT v_maint THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'heures_immobilisation'; libelle := 'Heures d''immobilisation sur la période'; unite := 'h'; nature := 'periode'; detail := NULL;
  source := 'immobilisations non annulées : durée comprise dans la période (en cours : jusqu''à l''heure du calcul)';
  IF p_shift IS NOT NULL THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_shift;
  ELSE
    SELECT round(sum(extract(epoch FROM (least(coalesce(i.fin, now()), v_fin) - greatest(i.debut, v_debut))) / 3600)::numeric, 1)
      INTO valeur
      FROM public.immobilisations i JOIN public.vehicles v ON v.id = i.vehicle_id
     WHERE i.statut <> 'annulee' AND i.debut < v_fin AND coalesce(i.fin, now()) > v_debut AND (p_site IS NULL OR v.site_id = p_site)
       AND (NOT v_engin OR public.engin_retenu(v.id, p_vehicule, v_part));
    fiabilite := CASE WHEN valeur IS NULL THEN 'sans_donnees' ELSE 'mesure' END;
  END IF;
  IF NOT v_maint THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  -- Carburant
  domaine := 'Carburant'; code := 'litres_distribues'; libelle := 'Litres distribués (validés)'; unite := 'L'; detail := NULL;
  source := 'mouvements_carburant : distributions validées, sans annulation validée (D-041)';
  IF p_shift IS NOT NULL THEN v_litres := NULL; valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_shift;
  ELSE
    SELECT -sum(m.variation) INTO v_litres FROM public.mouvements_carburant m JOIN public.stockages_carburant s ON s.id = m.stockage_id
      LEFT JOIN public.fuel_transactions ft ON ft.id = m.fuel_transaction_id
     WHERE m.type = 'distribution' AND m.statut = 'valide' AND m.date_mouvement >= v_debut AND m.date_mouvement < v_fin
       AND NOT EXISTS (SELECT 1 FROM public.mouvements_carburant a WHERE a.annule_mouvement_id = m.id AND a.statut = 'valide')
       AND (p_site IS NULL OR s.site_id = p_site)
       AND (NOT v_engin OR public.engin_retenu(ft.vehicle_id, p_vehicule, v_part));
    valeur := round(v_litres, 1);
    fiabilite := CASE WHEN v_litres IS NULL THEN 'sans_donnees' ELSE 'mesure' END;
  END IF;
  IF NOT v_fuel THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'litres_par_tonne'; libelle := 'Litres par tonne livrée'; unite := 'L/t';
  valeur := CASE WHEN v_litres > 0 AND v_tonnes > 0 THEN round(v_litres / v_tonnes, 3) END;
  source := 'litres distribués / tonnes livrées';
  fiabilite := CASE WHEN valeur IS NULL THEN 'sans_donnees' WHEN v_sans_poids > 0 THEN 'partielle' ELSE 'mesure' END;
  detail := CASE WHEN p_shift IS NOT NULL THEN v_na_shift END;
  IF NOT (v_fuel AND v_trips) THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  -- Maintenance (instantane)
  domaine := 'Maintenance'; code := 'interventions_en_retard'; libelle := 'Interventions Neemba en retard'; unite := 'interventions';
  nature := 'instantane';
  source := 'v_interventions_loueur (délai contractuel saisi, D-049) ; tout le périmètre lisible';
  IF p_shift IS NOT NULL THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_shift;
  ELSE
    SELECT count(*) INTO valeur FROM public.v_interventions_loueur i WHERE i.en_retard AND i.statut <> 'remise_validee'
       AND (NOT v_engin OR public.engin_retenu(i.vehicle_id, p_vehicule, v_part));
    fiabilite := 'mesure'; detail := 'Sans délai contractuel saisi, une intervention n''est jamais comptée en retard';
  END IF;
  IF NOT v_interv THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  -- HSE
  domaine := 'HSE'; detail := NULL; code := 'incidents'; libelle := 'Incidents déclarés'; unite := 'incidents'; nature := 'periode';
  source := 'incidents (heure de survenue) ; tout le périmètre lisible';
  IF p_shift IS NOT NULL THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_shift;
  ELSE
    SELECT count(*) INTO valeur FROM public.incidents i WHERE i.incident_time >= v_debut AND i.incident_time < v_fin
       AND (NOT v_engin OR public.engin_retenu(i.vehicle_id, p_vehicule, v_part));
    fiabilite := 'mesure';
  END IF;
  IF NOT v_inc THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'controles_non_conformes'; libelle := 'Contrôles avant départ non conformes'; unite := 'contrôles'; detail := NULL;
  source := 'controles_depart (D-054)';
  IF p_shift IS NOT NULL THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_shift;
  ELSE
    SELECT count(*) INTO valeur FROM public.controles_depart c JOIN public.vehicles v ON v.id = c.vehicle_id
     WHERE c.resultat = 'non_conforme' AND c.effectue_le >= v_debut AND c.effectue_le < v_fin AND (p_site IS NULL OR v.site_id = p_site)
       AND (NOT v_engin OR public.engin_retenu(c.vehicle_id, p_vehicule, v_part));
    fiabilite := CASE WHEN NOT EXISTS (SELECT 1 FROM public.controles_depart c WHERE c.effectue_le >= v_debut AND c.effectue_le < v_fin)
                      THEN 'sans_donnees' ELSE 'mesure' END;
  END IF;
  IF NOT v_ctrl THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'actions_en_retard'; libelle := 'Actions correctives en retard'; unite := 'actions'; nature := 'instantane'; detail := NULL;
  source := 'v_actions_correctives_en_retard (incidents et inspections, à l''heure du calcul)';
  IF p_shift IS NOT NULL OR v_engin THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_filtre;
  ELSE SELECT count(*) INTO valeur FROM public.v_actions_correctives_en_retard; fiabilite := 'mesure';
  END IF;
  IF NOT v_inc THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  -- Achats et finance (indicateurs globaux, instantanes)
  domaine := 'Achats et finance'; code := 'bons_a_approuver'; libelle := 'Bons de commande à approuver'; unite := 'bons'; detail := NULL;
  source := 'purchase_orders soumis (D-053)';
  IF p_shift IS NOT NULL OR v_engin THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_filtre;
  ELSE SELECT count(*) INTO valeur FROM public.purchase_orders po WHERE po.status = 'submitted'; fiabilite := 'mesure';
  END IF;
  IF NOT v_achats THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  code := 'paiements_a_controler'; libelle := 'Paiements à contrôler a posteriori'; unite := 'paiements'; detail := NULL;
  source := 'v_paiements_a_controler (D-055)';
  IF p_shift IS NOT NULL OR v_engin THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := v_na_filtre;
  ELSE SELECT count(*) INTO valeur FROM public.v_paiements_a_controler; fiabilite := 'mesure';
  END IF;
  IF NOT v_pay THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; END IF; RETURN NEXT;

  -- Reste a payer : une ligne par devise lue (D-072 R3, inchange) ; avec un
  -- filtre, une seule ligne « sans donnees » (masquee sans droit des paiements).
  source := 'v_reste_a_payer : factures du loueur contrôlées et bons reçus (D-055)';
  IF p_shift IS NOT NULL OR v_engin THEN
    code := 'reste_a_payer'; libelle := 'Reste à payer aux fournisseurs'; valeur := NULL; unite := '';
    fiabilite := 'sans_donnees'; detail := CASE WHEN v_pay THEN v_na_filtre ELSE c_masque END; RETURN NEXT;
  ELSE
    detail := NULL;
    FOR r IN SELECT v.devise, sum(v.reste) AS reste FROM public.v_reste_a_payer v GROUP BY v.devise ORDER BY v.devise LOOP
      code := 'reste_a_payer_' || lower(r.devise); libelle := 'Reste à payer aux fournisseurs (' || r.devise || ')';
      valeur := round(r.reste, 2); unite := r.devise; fiabilite := 'mesure'; RETURN NEXT;
    END LOOP;
  END IF;
END;
$$;

-- indicateurs_de_rotation : reprise de 20261128140000_lot8_command_center_tracabilite.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE FUNCTION public.indicateurs_de_rotation(p_trip uuid)
RETURNS TABLE (
  code text, libelle text, periode_debut date, periode_fin date,
  contribution numeric, unite text, source text
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $fn$
DECLARE
  v_t record;
  v_litres numeric;
  v_incidents integer;
BEGIN
  IF p_trip IS NULL OR NOT (public.has_module_view('trips') OR public.is_admin()) THEN
    RETURN;
  END IF;

  SELECT t.id, t.planned_date, t.etat,
         coalesce(t.accepted_tonnage, t.net_weight_reception) AS tonnes,
         t.accepted_tonnage
    INTO v_t
    FROM public.trips t WHERE t.id = p_trip;
  IF NOT FOUND THEN
    RETURN;
  END IF;

  IF v_t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED', 'REJECTED') THEN
    code := 'voyages_livres'; libelle := 'Voyages livres';
    periode_debut := v_t.planned_date; periode_fin := v_t.planned_date;
    contribution := 1; unite := 'voyages';
    source := 'trips (etats livre, accepte, cloture, en litige, rejete)';
    RETURN NEXT;

    code := 'tonnes_livrees'; libelle := 'Tonnes livrees';
    contribution := v_t.tonnes; unite := 't';
    source := 'trips : accepte, sinon net de reception CBG ; NULL si absent (D-155)';
    RETURN NEXT;
  END IF;

  IF v_t.etat IN ('ACCEPTED', 'CLOSED') AND v_t.accepted_tonnage IS NOT NULL THEN
    code := 'tonnes_acceptees'; libelle := 'Tonnes acceptees par CBG';
    periode_debut := v_t.planned_date; periode_fin := v_t.planned_date;
    contribution := v_t.accepted_tonnage; unite := 't';
    source := 'trips.accepted_tonnage';
    RETURN NEXT;
  END IF;

  SELECT round(-sum(m.variation), 1) INTO v_litres
    FROM public.mouvements_carburant m
    JOIN public.fuel_transactions ft ON ft.id = m.fuel_transaction_id
   WHERE ft.trip_id = p_trip AND m.type = 'distribution' AND m.statut = 'valide'
     AND NOT EXISTS (SELECT 1 FROM public.mouvements_carburant a
                      WHERE a.annule_mouvement_id = m.id AND a.statut = 'valide');
  IF v_litres IS NOT NULL THEN
    code := 'litres_distribues'; libelle := 'Litres distribues rattaches a la rotation';
    periode_debut := v_t.planned_date; periode_fin := v_t.planned_date;
    contribution := v_litres; unite := 'L';
    source := 'mouvements_carburant via fuel_transactions.trip_id';
    RETURN NEXT;
  END IF;

  SELECT count(*)::integer INTO v_incidents FROM public.incidents i WHERE i.trip_id = p_trip;
  IF v_incidents > 0 THEN
    code := 'incidents'; libelle := 'Incidents declares sur la rotation';
    periode_debut := v_t.planned_date; periode_fin := v_t.planned_date;
    contribution := v_incidents; unite := 'incidents';
    source := 'incidents.trip_id';
    RETURN NEXT;
  END IF;
END;
$fn$;

-- tracabilite_indicateur : reprise de 20261128160000_lot8_tracabilite_complete.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE FUNCTION public.tracabilite_indicateur(
  p_code text, p_debut date, p_fin date, p_site uuid DEFAULT NULL
)
RETURNS TABLE (
  niveau text, objet text, reference text, objet_id uuid, date_objet date,
  quantite numeric, unite text, source text, detail text,
  vehicule text, chauffeur text, shift text, ticket text,
  tare_t numeric, pieces integer, validation text
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $fn$
DECLARE
  v_code text := lower(btrim(coalesce(p_code, '')));
BEGIN
  -- Production : voyages livres, tonnes livrees, realisation
  IF v_code IN ('voyages_livres', 'tonnes_livrees', 'realisation') THEN
    RETURN QUERY
    SELECT 'operation'::text, 'voyage'::text, t.reference, t.id, t.planned_date,
           CASE WHEN v_code = 'voyages_livres' THEN 1
                ELSE coalesce(t.accepted_tonnage, t.net_weight_reception) END,
           CASE WHEN v_code = 'voyages_livres' THEN 'voyages' ELSE 't' END,
           'trips'::text,
           'etat ' || t.etat::text ||
             CASE WHEN v_code = 'realisation' THEN ' (numerateur de la realisation)' ELSE '' END,
           v.registration, d.name, ws.display_name,
           k.ticket, t.tare_reference_tonnes,
           (SELECT count(*)::integer FROM public.pieces_jointes pj
             WHERE pj.objet_type = 'voyage' AND pj.objet_id = t.id AND pj.annule_le IS NULL),
           t.etat::text
      FROM public.trips t
      LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
      LEFT JOIN public.drivers d ON d.id = t.driver_id
      LEFT JOIN public.work_shifts ws ON ws.id = t.shift_id
      LEFT JOIN public.tickets_pesee_cbg k ON k.trip_id = t.id
     WHERE t.planned_date BETWEEN p_debut AND p_fin
       AND t.etat::text IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED', 'REJECTED')
       AND (p_site IS NULL OR t.departure_site_id = p_site)
     ORDER BY t.planned_date, t.reference;
    RETURN;
  END IF;

  IF v_code = 'tonnes_acceptees' THEN
    RETURN QUERY
    SELECT 'operation'::text, 'voyage'::text, t.reference, t.id, t.planned_date,
           t.accepted_tonnage, 't'::text, 'trips.accepted_tonnage'::text,
           'etat ' || t.etat::text,
           v.registration, d.name, ws.display_name, k.ticket, t.tare_reference_tonnes,
           (SELECT count(*)::integer FROM public.pieces_jointes pj
             WHERE pj.objet_type = 'voyage' AND pj.objet_id = t.id AND pj.annule_le IS NULL),
           t.etat::text
      FROM public.trips t
      LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
      LEFT JOIN public.drivers d ON d.id = t.driver_id
      LEFT JOIN public.work_shifts ws ON ws.id = t.shift_id
      LEFT JOIN public.tickets_pesee_cbg k ON k.trip_id = t.id
     WHERE t.planned_date BETWEEN p_debut AND p_fin
       AND t.etat::text IN ('ACCEPTED', 'CLOSED') AND t.accepted_tonnage IS NOT NULL
       AND (p_site IS NULL OR t.departure_site_id = p_site)
     ORDER BY t.planned_date, t.reference;
    RETURN;
  END IF;

  IF v_code = 'objectif' THEN
    RETURN QUERY
    SELECT 'regle'::text, 'objectif_production'::text,
           to_char(o.date_plan, 'DD/MM/YYYY') || coalesce(' / ' || ws.display_name, ''),
           o.id, o.date_plan, o.tonnes_cible, 't'::text,
           'objectifs_production (version active)'::text,
           'version ' || o.version || ', statut ' || o.statut::text,
           NULL::text, NULL::text, ws.display_name, NULL::text, NULL::numeric, NULL::integer,
           o.statut::text
      FROM public.objectifs_production o
      LEFT JOIN public.work_shifts ws ON ws.id = o.shift_id
     WHERE o.statut::text = 'actif' AND o.date_plan BETWEEN p_debut AND p_fin
       AND (p_site IS NULL OR o.site_id = p_site)
     ORDER BY o.date_plan, ws.shift_order;
    RETURN;
  END IF;

  IF v_code = 'livres_sans_ticket' THEN
    RETURN QUERY
    SELECT 'anomalie'::text, 'voyage'::text, x.reference, x.id, x.planned_date,
           NULL::numeric, NULL::text, 'v_voyages_livres_sans_ticket'::text, x.etat::text,
           NULL::text, NULL::text, NULL::text, NULL::text, NULL::numeric, NULL::integer, x.etat::text
      FROM public.v_voyages_livres_sans_ticket x
     WHERE x.planned_date BETWEEN p_debut AND p_fin
       AND (p_site IS NULL OR x.departure_site_id = p_site)
     ORDER BY x.planned_date, x.reference;
    RETURN;
  END IF;

  -- Carburant
  IF v_code IN ('litres_distribues', 'litres_par_tonne') THEN
    RETURN QUERY
    SELECT 'operation'::text, 'mouvement_carburant'::text, m.numero::text, m.id, m.date_mouvement::date,
           round(-m.variation, 1), 'L'::text,
           'mouvements_carburant (distribution validee, sans annulation validee)'::text,
           CASE WHEN v_code = 'litres_par_tonne'
                THEN 'numerateur ; denominateur = tonnes livrees de la periode' ELSE NULL END,
           v.registration,
           (SELECT d.name FROM public.drivers d WHERE d.id = ft.driver_id),
           NULL::text, NULL::text, NULL::numeric, NULL::integer, m.statut::text
      FROM public.mouvements_carburant m
      JOIN public.stockages_carburant s ON s.id = m.stockage_id
      LEFT JOIN public.fuel_transactions ft ON ft.id = m.fuel_transaction_id
      LEFT JOIN public.vehicles v ON v.id = ft.vehicle_id
     WHERE m.type = 'distribution' AND m.statut::text = 'valide'
       AND m.date_mouvement >= p_debut::timestamptz AND m.date_mouvement < (p_fin + 1)::timestamptz
       AND NOT EXISTS (SELECT 1 FROM public.mouvements_carburant a
                        WHERE a.annule_mouvement_id = m.id AND a.statut::text = 'valide')
       AND (p_site IS NULL OR s.site_id = p_site)
     ORDER BY m.date_mouvement, m.numero;
    RETURN;
  END IF;

  -- HSE
  IF v_code = 'incidents' THEN
    RETURN QUERY
    SELECT 'operation'::text, 'incident'::text, i.numero, i.id, i.incident_time::date,
           NULL::numeric, NULL::text, 'incidents'::text, i.type::text || ' / ' || i.statut::text,
           v.registration,
           (SELECT d.name FROM public.drivers d WHERE d.id = i.driver_id),
           NULL::text, NULL::text, NULL::numeric, NULL::integer, i.statut::text
      FROM public.incidents i
      LEFT JOIN public.vehicles v ON v.id = i.vehicle_id
     WHERE i.incident_time >= p_debut::timestamptz AND i.incident_time < (p_fin + 1)::timestamptz
       AND (p_site IS NULL OR i.site_id = p_site)
     ORDER BY i.incident_time;
    RETURN;
  END IF;

  IF v_code = 'actions_en_retard' THEN
    RETURN QUERY
    SELECT 'action'::text, 'action_corrective'::text, a.numero, a.id, a.echeance,
           a.jours_de_retard::numeric, 'jours'::text, 'v_actions_correctives_en_retard'::text,
           a.libelle || ' / responsable ' || coalesce(a.responsable, 'non renseigne'),
           NULL::text, NULL::text, NULL::text, NULL::text, NULL::numeric, NULL::integer, 'en_retard'
      FROM public.v_actions_correctives_en_retard a
      JOIN public.incidents i ON i.id = a.incident_id
     WHERE a.echeance BETWEEN p_debut AND p_fin
       AND (p_site IS NULL OR i.site_id = p_site)
     ORDER BY a.echeance;
    RETURN;
  END IF;

  IF v_code = 'controles_non_conformes' THEN
    RETURN QUERY
    SELECT 'operation'::text, 'controle_depart'::text, c.id::text, c.id, c.effectue_le::date,
           NULL::numeric, NULL::text, 'controles_depart'::text, 'non conforme',
           v.registration, NULL::text, NULL::text, NULL::text, NULL::numeric, NULL::integer,
           c.resultat::text
      FROM public.controles_depart c
      JOIN public.vehicles v ON v.id = c.vehicle_id
     WHERE c.resultat::text = 'non_conforme'
       AND c.effectue_le >= p_debut::timestamptz AND c.effectue_le < (p_fin + 1)::timestamptz
       AND (p_site IS NULL OR v.site_id = p_site)
     ORDER BY c.effectue_le;
    RETURN;
  END IF;

  -- Flotte et maintenance
  IF v_code IN ('engins_actifs', 'engins_disponibles') THEN
    RETURN QUERY
    SELECT 'actif'::text, 'engin'::text, v.registration, v.id, NULL::date,
           1::numeric, 'engins'::text,
           CASE WHEN v_code = 'engins_disponibles'
                THEN 'vehicles actifs sans immobilisation ouverte'
                ELSE 'vehicles.status = active' END,
           v.brand_model, v.registration, NULL::text, NULL::text, NULL::text, NULL::numeric,
           NULL::integer, v.status::text
      FROM public.vehicles v
     WHERE v.status::text = 'active'
       AND (p_site IS NULL OR v.site_id = p_site)
       AND (v_code <> 'engins_disponibles' OR NOT EXISTS (
             SELECT 1 FROM public.immobilisations i
              WHERE i.vehicle_id = v.id AND i.statut::text = 'ouverte' AND i.fin IS NULL))
     ORDER BY v.registration;
    RETURN;
  END IF;

  IF v_code IN ('engins_immobilises', 'immobilisations_ouvertes') THEN
    RETURN QUERY
    SELECT 'immobilisation'::text, 'engin'::text, v.registration, v.id, i.debut::date,
           1::numeric, 'engins'::text, 'immobilisations (statut ouverte, sans fin)'::text,
           i.cause::text || ' / imputation ' || i.imputation::text,
           v.registration, NULL::text, NULL::text, NULL::text, NULL::numeric, NULL::integer, i.statut::text
      FROM public.immobilisations i
      JOIN public.vehicles v ON v.id = i.vehicle_id
     WHERE i.statut::text = 'ouverte' AND i.fin IS NULL
       AND (p_site IS NULL OR v.site_id = p_site)
     ORDER BY i.debut;
    RETURN;
  END IF;

  IF v_code IN ('heures_immobilisation', 'immobilisations_panne') THEN
    RETURN QUERY
    SELECT 'immobilisation'::text, 'engin'::text, v.registration, v.id, i.debut::date,
           round(extract(epoch FROM (least(coalesce(i.fin, now()), (p_fin + 1)::timestamptz)
                                     - greatest(i.debut, p_debut::timestamptz))) / 3600.0, 2),
           'h'::text, 'immobilisations (chevauchement de la periode)'::text,
           i.cause::text || ' / imputation ' || i.imputation::text,
           v.registration, NULL::text, NULL::text, NULL::text, NULL::numeric, NULL::integer, i.statut::text
      FROM public.immobilisations i
      JOIN public.vehicles v ON v.id = i.vehicle_id
     WHERE i.statut::text <> 'annulee'
       AND (v_code <> 'immobilisations_panne' OR i.cause::text = 'panne')
       AND i.debut < (p_fin + 1)::timestamptz
       AND coalesce(i.fin, now()) > p_debut::timestamptz
       AND (p_site IS NULL OR v.site_id = p_site)
     ORDER BY i.debut;
    RETURN;
  END IF;

  IF v_code = 'interventions_en_retard' THEN
    RETURN QUERY
    SELECT 'operation'::text, 'intervention_loueur'::text, i.numero, i.id, i.demande_le::date,
           i.delai_heures, 'h'::text, 'v_interventions_loueur'::text,
           'delai contractuel ' || i.delai_contractuel_heures || ' h, statut ' || i.statut::text,
           v.registration, NULL::text, NULL::text, NULL::text, NULL::numeric, NULL::integer, i.statut::text
      FROM public.v_interventions_loueur i
      LEFT JOIN public.vehicles v ON v.id = i.vehicle_id
     WHERE i.en_retard AND i.statut::text <> 'remise_validee'
       AND (p_site IS NULL OR v.site_id = p_site)
     ORDER BY i.demande_le;
    RETURN;
  END IF;

  -- Operations en cours et terminees
  IF v_code IN ('rotations_en_cours', 'rotations_terminees', 'rotations_interrompues') THEN
    RETURN QUERY
    SELECT 'operation'::text, 'voyage'::text, t.reference, t.id, t.planned_date,
           1::numeric, 'rotations'::text,
           CASE WHEN v_code = 'rotations_en_cours' THEN 'etat a l''heure du calcul'
                ELSE 'trips.etat sur la periode' END,
           t.etat::text, v.registration, d.name, ws.display_name, k.ticket, t.tare_reference_tonnes,
           (SELECT count(*)::integer FROM public.pieces_jointes pj
             WHERE pj.objet_type = 'voyage' AND pj.objet_id = t.id AND pj.annule_le IS NULL),
           t.etat::text
      FROM public.trips t
      LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
      LEFT JOIN public.drivers d ON d.id = t.driver_id
      LEFT JOIN public.work_shifts ws ON ws.id = t.shift_id
      LEFT JOIN public.tickets_pesee_cbg k ON k.trip_id = t.id
     WHERE (p_site IS NULL OR t.departure_site_id = p_site)
       AND CASE
             WHEN v_code = 'rotations_en_cours' THEN t.etat::text IN
               ('ASSIGNED', 'AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT',
                'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN')
             WHEN v_code = 'rotations_terminees' THEN
               t.planned_date BETWEEN p_debut AND p_fin AND t.etat::text IN ('DELIVERED', 'ACCEPTED', 'CLOSED')
             ELSE t.planned_date BETWEEN p_debut AND p_fin AND t.etat::text IN ('INTERRUPTED', 'DISPUTED', 'REJECTED')
           END
     ORDER BY t.planned_date DESC, t.reference;
    RETURN;
  END IF;

  -- Pesee
  IF v_code = 'tickets_en_attente' THEN
    RETURN QUERY
    SELECT 'ticket'::text, 'ticket_cbg'::text, k.ticket, k.id, k.mesure_le::date,
           k.net, 't'::text, 'tickets_pesee_cbg sans rapprochement'::text,
           NULL::text, v.registration, d.name, ws.display_name, k.ticket, t.tare_reference_tonnes,
           (SELECT count(*)::integer FROM public.pieces_jointes pj
             WHERE pj.objet_type = 'ticket_pesee_cbg' AND pj.objet_id = k.id AND pj.annule_le IS NULL),
           NULL::text
      FROM public.tickets_pesee_cbg k
      JOIN public.trips t ON t.id = k.trip_id
      LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
      LEFT JOIN public.drivers d ON d.id = t.driver_id
      LEFT JOIN public.work_shifts ws ON ws.id = t.shift_id
     WHERE k.mesure_le::date BETWEEN p_debut AND p_fin
       AND (p_site IS NULL OR k.site_id = p_site)
       AND NOT EXISTS (SELECT 1 FROM public.rapprochements_pesee rp WHERE rp.trip_id = k.trip_id)
     ORDER BY k.mesure_le, k.ticket;
    RETURN;
  END IF;

  IF v_code = 'anomalies_pesee_ouvertes' THEN
    RETURN QUERY
    SELECT 'anomalie'::text, 'anomalie_pesee'::text, a.cle, a.id, a.cree_le::date,
           NULL::numeric, NULL::text, 'anomalies_pesee (statut autre que cloturee)'::text,
           a.categorie || ' / ' || a.statut::text,
           v.registration, d.name, ws.display_name, rp.ticket, t.tare_reference_tonnes,
           NULL::integer, a.statut::text
      FROM public.anomalies_pesee a
      LEFT JOIN public.trips t ON t.id = a.trip_id
      LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
      LEFT JOIN public.drivers d ON d.id = t.driver_id
      LEFT JOIN public.work_shifts ws ON ws.id = t.shift_id
      LEFT JOIN public.rapprochements_pesee rp ON rp.id = a.rapprochement_id
     WHERE a.statut::text <> 'cloturee'
       AND (p_site IS NULL OR a.site_id = p_site)
     ORDER BY a.cree_le;
    RETURN;
  END IF;

  IF v_code = 'ecarts_pesee' THEN
    RETURN QUERY
    SELECT 'rapprochement'::text, 'rapprochement_pesee'::text, rp.ticket, rp.id, rp.date_cbg,
           abs(rp.ecart_t), 't'::text,
           'rapprochements_pesee.classes contient ecart_poids'::text,
           'net CBG ' || rp.net_cbg || ' t, net KOGON ' || rp.net_kogon || ' t, tolérance ' ||
             coalesce(rp.tolerance_t::text || ' t / ', '') || coalesce(rp.tolerance_pct::text || ' %', '') ||
             ' (' || coalesce(rp.source_tolerance, 'non paramétrée') || ')',
           v.registration, d.name, ws.display_name, rp.ticket, t.tare_reference_tonnes,
           NULL::integer, 'ecart'
      FROM public.rapprochements_pesee rp
      LEFT JOIN public.trips t ON t.id = rp.trip_id
      LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
      LEFT JOIN public.drivers d ON d.id = t.driver_id
      LEFT JOIN public.work_shifts ws ON ws.id = t.shift_id
     WHERE rp.cree_le::date BETWEEN p_debut AND p_fin
       AND 'ecart_poids' = ANY (rp.classes)
       AND (p_site IS NULL OR rp.site_id = p_site)
     ORDER BY rp.cree_le;
    RETURN;
  END IF;

  -- Achats et finance
  IF v_code = 'bons_a_approuver' THEN
    RETURN QUERY
    SELECT 'operation'::text, 'bon_commande'::text, po.po_number, po.id, po.po_date,
           po.total_amount::numeric, 'montant'::text, 'purchase_orders (soumis)'::text,
           'fournisseur ' || coalesce(s.company_name, 'non renseigne'),
           NULL::text, NULL::text, NULL::text, NULL::text, NULL::numeric, NULL::integer, po.status::text
      FROM public.purchase_orders po
      LEFT JOIN public.suppliers s ON s.id = po.supplier_id
     WHERE po.status::text = 'submitted'
     ORDER BY po.soumis_le NULLS LAST;
    RETURN;
  END IF;

  IF v_code = 'paiements_a_controler' THEN
    RETURN QUERY
    SELECT 'operation'::text, 'paiement_fournisseur'::text, p.numero, p.id, p.execute_le,
           p.montant_execute, p.devise, 'v_paiements_a_controler'::text, p.beneficiaire,
           NULL::text, NULL::text, NULL::text, NULL::text, NULL::numeric, NULL::integer,
           'a_controler'::text
      FROM public.v_paiements_a_controler p
     ORDER BY p.execute_le;
    RETURN;
  END IF;

  IF v_code LIKE 'reste_a_payer%' THEN
    RETURN QUERY
    SELECT 'operation'::text, 'reste_a_payer'::text, x.piece, x.piece_id, x.date_piece,
           x.reste, x.devise, 'v_reste_a_payer'::text, x.beneficiaire,
           NULL::text, NULL::text, NULL::text, NULL::text, NULL::numeric, NULL::integer,
           CASE WHEN x.reste <= 0 THEN 'soldee' ELSE 'ouverte' END
      FROM public.v_reste_a_payer x
     WHERE x.reste IS NOT NULL AND x.reste > 0
     ORDER BY x.date_piece, x.piece;
    RETURN;
  END IF;

  IF v_code IN ('creances_solde', 'factures_en_retard') THEN
    RETURN QUERY
    SELECT 'creance'::text, 'facture'::text, c.numero, c.facture_id, c.date_emission,
           c.solde, c.devise,
           'etat_creances : solde = TTC - encaissements - avoirs'::text,
           'echeance ' || coalesce(c.date_echeance::text, 'non renseignee') ||
             ', retard ' || coalesce(c.jours_retard::text, 'sans echeance') || ' j',
           NULL::text, NULL::text, NULL::text, NULL::text, NULL::numeric, NULL::integer,
           c.statut_recouvrement
      FROM public.etat_creances(p_debut, p_fin, p_site) c
     WHERE c.solde IS NOT NULL
       AND (v_code <> 'factures_en_retard'
            OR (c.statut_recouvrement = 'en_retard'))
     ORDER BY c.date_echeance NULLS LAST, c.numero;
    RETURN;
  END IF;

  RETURN QUERY
  SELECT 'information'::text, 'code_indicateur'::text, p_code, NULL::uuid, NULL::date,
         NULL::numeric, NULL::text, 'tracabilite_indicateur'::text,
         'Aucune chaine de tracabilite definie pour ce code'::text,
         NULL::text, NULL::text, NULL::text, NULL::text, NULL::numeric, NULL::integer, NULL::text;
END;
$fn$;

-- document_donnees : reprise de 20261201160000_etat_mensuel_production.sql ; D-155 : plus de repli sur net_weight / load_weight.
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
             'net', t.net_weight_reception,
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

-- realise_engagements : reprise de 20261111180000_suivi_contrats_recouvrement.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE FUNCTION public.realise_engagements(p_du date, p_au date)
RETURNS TABLE (
  disponibilite_pct numeric, engins_observes integer,
  temps_chargement_min numeric, temps_cycle_min numeric, voyages_chronometres integer,
  taux_remplissage_pct numeric, voyages_peses integer,
  rotations_par_camion_jour numeric, camions_jours integer,
  km_parcourus numeric, voyages_km integer,
  litres_par_tonne numeric, litres_par_heure numeric)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH livres AS (
    SELECT t.* FROM public.trips t
    WHERE t.planned_date BETWEEN p_du AND p_au AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
  ),
  temps AS (
    SELECT e.trip_id,
           extract(epoch FROM max(e.survenu_le) FILTER (WHERE e.etat_apres = 'LOADED')
                            - min(e.survenu_le) FILTER (WHERE e.etat_apres = 'LOADING')) / 60 AS chargement,
           extract(epoch FROM max(e.survenu_le) FILTER (WHERE e.etat_apres = 'DELIVERED')
                            - min(e.survenu_le) FILTER (WHERE e.etat_apres = 'AT_LOADING')) / 60 AS cycle
    FROM public.trip_events e WHERE e.trip_id IN (SELECT id FROM livres) GROUP BY e.trip_id
  ),
  fiab AS (SELECT * FROM public.fiabilite_engins(p_du::timestamptz, (p_au + 1)::timestamptz)),
  conso AS (SELECT * FROM public.consommation_carburant(p_du, p_au))
  SELECT
    (SELECT round(avg(disponibilite_pct), 1) FROM fiab WHERE disponibilite_pct IS NOT NULL),
    (SELECT count(*)::integer FROM fiab WHERE disponibilite_pct IS NOT NULL),
    (SELECT round(avg(chargement)::numeric, 1) FROM temps WHERE chargement > 0),
    (SELECT round(avg(cycle)::numeric, 1) FROM temps WHERE cycle > 0),
    (SELECT count(*)::integer FROM temps WHERE cycle > 0),
    (SELECT round(avg(coalesce(l.accepted_tonnage, l.net_weight_reception) / v.capacity_tonnes * 100), 1)
       FROM livres l JOIN public.vehicles v ON v.id = l.vehicle_id
      WHERE coalesce(l.accepted_tonnage, l.net_weight_reception) IS NOT NULL AND v.capacity_tonnes > 0),
    (SELECT count(*)::integer FROM livres l JOIN public.vehicles v ON v.id = l.vehicle_id
      WHERE coalesce(l.accepted_tonnage, l.net_weight_reception) IS NOT NULL AND v.capacity_tonnes > 0),
    (SELECT round(count(*)::numeric / nullif(count(DISTINCT (vehicle_id, planned_date)), 0), 2) FROM livres WHERE vehicle_id IS NOT NULL),
    (SELECT count(DISTINCT (vehicle_id, planned_date))::integer FROM livres WHERE vehicle_id IS NOT NULL),
    (SELECT round(sum(km_end - km_start), 1) FROM livres WHERE km_end IS NOT NULL AND km_start IS NOT NULL AND km_end >= km_start),
    (SELECT count(*)::integer FROM livres WHERE km_end IS NOT NULL AND km_start IS NOT NULL AND km_end >= km_start),
    (SELECT round(sum(litres) FILTER (WHERE tonnes > 0) / nullif(sum(tonnes) FILTER (WHERE tonnes > 0), 0), 3) FROM conso),
    (SELECT round(sum(litres) FILTER (WHERE heures_marche > 0) / nullif(sum(heures_marche) FILTER (WHERE heures_marche > 0), 0), 2) FROM conso);
$$;

-- performance_chauffeurs : reprise de 20261111160000_analyses_flotte.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE FUNCTION public.performance_chauffeurs(p_du date, p_au date)
RETURNS TABLE (
  driver_id uuid, voyages integer, tonnes numeric, cycle_moyen_min numeric, chargement_moyen_min numeric,
  ecart_moyen_pct numeric, litiges integer, interruptions integer)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH v AS (
    SELECT t.id, t.driver_id, t.etat, t.net_weight, t.net_weight_reception,
           coalesce(t.accepted_tonnage, t.net_weight_reception) AS tonnage
    FROM public.trips t
    WHERE t.planned_date BETWEEN p_du AND p_au AND t.driver_id IS NOT NULL
  ),
  temps AS (
    SELECT e.trip_id,
           extract(epoch FROM max(e.survenu_le) FILTER (WHERE e.etat_apres = 'DELIVERED')
                            - min(e.survenu_le) FILTER (WHERE e.etat_apres = 'AT_LOADING')) / 60 AS cycle,
           extract(epoch FROM max(e.survenu_le) FILTER (WHERE e.etat_apres = 'LOADED')
                            - min(e.survenu_le) FILTER (WHERE e.etat_apres = 'LOADING')) / 60 AS chargement,
           bool_or(e.etat_apres = 'INTERRUPTED') AS interrompu
    FROM public.trip_events e WHERE e.trip_id IN (SELECT id FROM v) GROUP BY e.trip_id
  )
  SELECT v.driver_id,
         count(*) FILTER (WHERE v.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED'))::integer,
         round(sum(v.tonnage) FILTER (WHERE v.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')), 2),
         round(avg(t.cycle) FILTER (WHERE t.cycle > 0)::numeric, 0),
         round(avg(t.chargement) FILTER (WHERE t.chargement > 0)::numeric, 0),
         round(avg(abs(v.net_weight_reception - v.net_weight) / v.net_weight * 100)
               FILTER (WHERE v.net_weight > 0 AND v.net_weight_reception IS NOT NULL)::numeric, 2),
         count(*) FILTER (WHERE v.etat IN ('DISPUTED', 'REJECTED'))::integer,
         count(*) FILTER (WHERE t.interrompu)::integer
  FROM v LEFT JOIN temps t ON t.trip_id = v.id
  GROUP BY v.driver_id;
$$;

-- indicateurs_exploitation : reprise de 20261118090000_reporting.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE FUNCTION public.indicateurs_exploitation(
  p_debut date, p_fin date, p_site uuid DEFAULT NULL, p_shift uuid DEFAULT NULL
) RETURNS TABLE (rang integer, section text, indicateur text, valeur numeric, unite text, manquants integer, source text, remarque text)
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH dr AS (
    SELECT (a OR public.has_module_view('trips')) AS trips,
           (a OR public.has_module_view('planning')) AS planning,
           (a OR public.has_module_view('fuel')) AS fuel,
           (a OR public.has_module_view('maintenance')) AS maint,
           (a OR ((public.has_module_view('maintenance') OR public.has_module_view('contracts'))
                  AND (public.has_module_view('trips') OR public.has_module_view('maintenance') OR public.has_module_view('fuel')))) AS pointages,
           (a OR public.has_module_view('trips') OR public.has_module_view('reports')) AS incidents,
           (a OR public.has_module_view('trips')) AS tickets,
           (a OR public.has_module_view('trips') OR public.has_module_view('planning')) AS postes,
           (a OR public.has_module_view('costs') OR public.has_module_view('reports')) AS couts
      FROM (SELECT public.is_admin() AS a) x
  ),
  b AS (SELECT p_debut::timestamptz AS du, (p_fin + 1)::timestamptz AS au),
  v AS (
    SELECT t.id, t.etat, t.net_weight, t.net_weight_reception, t.accepted_tonnage, t.load_weight,
           t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED') AS livre
      FROM public.trips t
     WHERE t.planned_date BETWEEN p_debut AND p_fin
       AND (p_site IS NULL OR t.departure_site_id = p_site)
       AND (p_shift IS NULL OR t.shift_id = p_shift)
  ),
  va AS (
    SELECT count(*) AS total,
           count(*) FILTER (WHERE etat IN ('DRAFT', 'PLANNED', 'ASSIGNED')) AS prevus,
           count(*) FILTER (WHERE etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT',
                                           'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')) AS en_cours,
           count(*) FILTER (WHERE livre) AS livres,
           count(*) FILTER (WHERE etat = 'DISPUTED') AS litiges,
           count(*) FILTER (WHERE etat IN ('CANCELLED', 'REJECTED')) AS annules,
           sum(net_weight) FILTER (WHERE livre) AS t_chargees,
           count(*) FILTER (WHERE livre AND net_weight IS NULL) AS sans_chargee,
           sum(net_weight_reception) FILTER (WHERE livre) AS t_recues,
           count(*) FILTER (WHERE livre AND net_weight_reception IS NULL) AS sans_recue,
           sum(accepted_tonnage) FILTER (WHERE etat IN ('ACCEPTED', 'CLOSED')) AS t_acceptees,
           count(*) FILTER (WHERE etat IN ('ACCEPTED', 'CLOSED') AND accepted_tonnage IS NULL) AS sans_acceptee,
           count(*) FILTER (WHERE etat IN ('DELIVERED', 'DISPUTED')) AS non_acceptes,
           sum(coalesce(accepted_tonnage, net_weight_reception)) FILTER (WHERE livre) AS t_livrees,
           count(*) FILTER (WHERE livre AND coalesce(accepted_tonnage, net_weight_reception) IS NULL) AS sans_poids
      FROM v
  ),
  tk AS (
    SELECT count(k.id) AS tickets,
           count(*) FILTER (WHERE k.est_rectifie) AS rectifies,
           count(*) FILTER (WHERE v.livre AND k.id IS NULL) AS livres_sans_ticket
      FROM v LEFT JOIN public.v_tickets_pesee_cbg_effectifs k ON k.trip_id = v.id
  ),
  ob AS (
    SELECT sum(c) AS cible FROM (
      SELECT CASE WHEN p_shift IS NOT NULL THEN sum(o.tonnes_cible) FILTER (WHERE o.shift_id = p_shift)
                  ELSE coalesce(max(o.tonnes_cible) FILTER (WHERE o.shift_id IS NULL),
                                sum(o.tonnes_cible) FILTER (WHERE o.shift_id IS NOT NULL)) END AS c
        FROM public.objectifs_production o
       WHERE o.statut = 'actif' AND o.date_plan BETWEEN p_debut AND p_fin
         AND (p_site IS NULL OR o.site_id = p_site)
       GROUP BY o.date_plan, o.site_id) x
  ),
  ca AS (
    SELECT sum(f.volume_liters) AS litres,
           sum(coalesce(f.total_cost, f.total_amount)) AS cout,
           count(*) FILTER (WHERE coalesce(f.total_cost, f.total_amount) IS NULL) AS sans_prix,
           count(*) AS pleins
      FROM public.fuel_transactions f
     WHERE f.transaction_date BETWEEN p_debut AND p_fin AND f.transaction_type = 'refuel'
       AND (p_site IS NULL OR coalesce(f.site_id, public.site_engin(f.vehicle_id)) = p_site)
  ),
  inc AS (
    SELECT count(*) AS declares,
           count(*) FILTER (WHERE i.type IN ('accident', 'blessure')) AS accidents,
           count(*) FILTER (WHERE i.severity IN ('severe', 'critical')) AS graves,
           count(*) FILTER (WHERE i.statut <> 'clos') AS non_clos
      FROM public.incidents i
     WHERE i.incident_time::date BETWEEN p_debut AND p_fin
       AND (p_site IS NULL OR public.site_rattache(i.site_id, i.trip_id, i.vehicle_id) = p_site)
       AND (p_shift IS NULL OR i.trip_id IN (SELECT v.id FROM v))
  ),
  im AS (
    SELECT count(*) FILTER (WHERE m.debut >= b.du AND m.debut < b.au) AS declarees,
           count(*) FILTER (WHERE m.fin IS NULL OR m.fin >= least(b.au, now())) AS en_cours,
           round(sum(greatest(0, extract(epoch FROM least(coalesce(m.fin, now()), b.au, now()) - greatest(m.debut, b.du)) / 3600)), 1) AS heures,
           round(sum(greatest(0, extract(epoch FROM least(coalesce(m.fin, now()), b.au, now()) - greatest(m.debut, b.du)) / 3600))
                 FILTER (WHERE m.imputation = 'loueur'), 1) AS heures_loueur
      FROM public.immobilisations m, b
     WHERE m.statut <> 'annulee' AND m.debut < b.au AND (m.fin IS NULL OR m.fin > b.du)
       AND (p_site IS NULL OR public.site_engin(m.vehicle_id) = p_site)
  ),
  pt AS (
    SELECT sum(pe.heures_marche) AS heures, count(DISTINCT pe.vehicle_id) AS engins
      FROM public.pointages_engins pe JOIN public.fiches_terrain fi ON fi.id = pe.fiche_id
     WHERE fi.date_fiche BETWEEN p_debut AND p_fin AND fi.statut <> 'annulee'
       AND (p_site IS NULL OR fi.site_id = p_site)
       AND (p_shift IS NULL OR fi.shift_id = p_shift)
  ),
  po AS (
    SELECT count(*) AS total,
           count(*) FILTER (WHERE p.statut = 'ouvert') AS ouverts,
           count(*) FILTER (WHERE p.statut = 'cloture') AS clos,
           count(*) FILTER (WHERE p.statut = 'valide') AS valides
      FROM public.postes p
     WHERE p.date_poste BETWEEN p_debut AND p_fin AND (p_site IS NULL OR p.site_id = p_site)
  ),
  co AS (
    SELECT c.devise, sum(c.amount) AS montant, count(*) AS n
      FROM public.costs c
     WHERE c.statut = 'enregistre' AND c.date BETWEEN p_debut AND p_fin
       AND (p_site IS NULL OR c.site_id = p_site)
     GROUP BY c.devise
  ),
  lignes AS (
    SELECT l.* FROM dr, va, tk, ob, ca, inc, im, pt, po, LATERAL (VALUES
      (10, 'Production', 'Objectif de production', ob.cible, 't', NULL::bigint, 'objectifs_production (version active)',
           CASE WHEN ob.cible IS NULL THEN 'Sans objectif saisi' END, dr.planning),
      (11, 'Production', 'Tonnes livrées (convention D-023)', va.t_livrees, 't', va.sans_poids, 'voyages livrés',
           'Tonnage accepté, sinon net de réception CBG (D-155)', dr.trips),
      (12, 'Production', 'Taux de réalisation', CASE WHEN ob.cible > 0 AND va.t_livrees IS NOT NULL THEN round(100 * va.t_livrees / ob.cible, 1) END,
           '%', NULL, 'objectif et voyages livrés', CASE WHEN ob.cible IS NULL THEN 'Sans objectif saisi' END, dr.planning AND dr.trips),
      (20, 'Voyages', 'Voyages du périmètre', va.total, 'voyages', NULL, 'trips', NULL, dr.trips),
      (21, 'Voyages', 'Prévus ou affectés', va.prevus, 'voyages', NULL, 'trips', NULL, dr.trips),
      (22, 'Voyages', 'En cours ou interrompus', va.en_cours, 'voyages', NULL, 'trips', NULL, dr.trips),
      (23, 'Voyages', 'Livrés', va.livres, 'voyages', NULL, 'trips', NULL, dr.trips),
      (24, 'Voyages', 'Dont en litige', va.litiges, 'voyages', NULL, 'trips', NULL, dr.trips),
      (25, 'Voyages', 'Annulés ou rejetés', va.annules, 'voyages', NULL, 'trips', NULL, dr.trips),
      (30, 'Tonnages', 'Tonnes chargées (pesée départ)', va.t_chargees, 't', va.sans_chargee, 'voyages livrés', NULL, dr.trips),
      (31, 'Tonnages', 'Tonnes reçues (pesée arrivée)', va.t_recues, 't', va.sans_recue, 'voyages livrés', NULL, dr.trips),
      (32, 'Tonnages', 'Tonnes acceptées', va.t_acceptees, 't', va.sans_acceptee, 'voyages acceptés ou clos',
           CASE WHEN va.non_acceptes > 0 THEN va.non_acceptes || ' voyage(s) livré(s) non encore accepté(s)' END, dr.trips),
      (40, 'Tickets CBG', 'Tickets de pesée', tk.tickets, 'tickets', NULL, 'tickets de pesée effectifs (D-037)', NULL, dr.trips AND dr.tickets),
      (41, 'Tickets CBG', 'Dont rectifiés', tk.rectifies, 'tickets', NULL, 'rectifications de tickets', NULL, dr.trips AND dr.tickets),
      (42, 'Tickets CBG', 'Voyages livrés sans ticket', tk.livres_sans_ticket, 'voyages', NULL, 'voyages livrés', NULL, dr.trips AND dr.tickets),
      (50, 'Carburant', 'Gasoil distribué (pleins)', CASE WHEN p_shift IS NULL THEN ca.litres END, 'L', NULL, 'fuel_transactions (pleins)',
           CASE WHEN p_shift IS NOT NULL THEN 'Non rattaché au poste' END, dr.fuel),
      (51, 'Carburant', 'Montant des pleins valorisés', CASE WHEN p_shift IS NULL THEN ca.cout END, 'devise de saisie',
           CASE WHEN p_shift IS NULL THEN ca.sans_prix END, 'fuel_transactions (pleins)',
           CASE WHEN p_shift IS NOT NULL THEN 'Non rattaché au poste' ELSE 'Devise non enregistrée sur les pleins' END, dr.fuel),
      (52, 'Carburant', 'Litres par tonne livrée', CASE WHEN p_shift IS NULL AND va.t_livrees > 0 AND ca.litres IS NOT NULL THEN round(ca.litres / va.t_livrees, 3) END,
           'L/t', NULL, 'pleins et voyages livrés', CASE WHEN p_shift IS NOT NULL THEN 'Non rattaché au poste' END, dr.fuel AND dr.trips),
      (60, 'Incidents', 'Incidents déclarés', inc.declares, 'incidents', NULL, 'incidents (D-054)',
           CASE WHEN p_shift IS NOT NULL THEN 'Incidents rattachés aux voyages du poste' END, dr.incidents AND (p_shift IS NULL OR dr.trips)),
      (61, 'Incidents', 'Dont accidents et blessures', inc.accidents, 'incidents', NULL, 'incidents (D-054)', NULL, dr.incidents AND (p_shift IS NULL OR dr.trips)),
      (62, 'Incidents', 'Dont gravité sévère ou critique', inc.graves, 'incidents', NULL, 'incidents (D-054)', NULL, dr.incidents AND (p_shift IS NULL OR dr.trips)),
      (63, 'Incidents', 'Non clos à ce jour', inc.non_clos, 'incidents', NULL, 'incidents (D-054)', NULL, dr.incidents AND (p_shift IS NULL OR dr.trips)),
      (70, 'Immobilisations', 'Immobilisations déclarées', CASE WHEN p_shift IS NULL THEN im.declarees END, 'immobilisations', NULL, 'immobilisations (D-022)',
           CASE WHEN p_shift IS NOT NULL THEN 'Non rattaché au poste' END, dr.maint),
      (71, 'Immobilisations', 'En cours à la fin de la période', CASE WHEN p_shift IS NULL THEN im.en_cours END, 'engins', NULL, 'immobilisations (D-022)',
           CASE WHEN p_shift IS NOT NULL THEN 'Non rattaché au poste' END, dr.maint),
      (72, 'Immobilisations', 'Heures d''immobilisation', CASE WHEN p_shift IS NULL THEN im.heures END, 'h', NULL, 'immobilisations (D-022)',
           CASE WHEN p_shift IS NOT NULL THEN 'Non rattaché au poste' ELSE 'Bornées à la période et à l''heure actuelle' END, dr.maint),
      (73, 'Immobilisations', 'Dont imputables au loueur', CASE WHEN p_shift IS NULL THEN im.heures_loueur END, 'h', NULL, 'immobilisations (D-022)',
           CASE WHEN p_shift IS NOT NULL THEN 'Non rattaché au poste' END, dr.maint),
      (80, 'Engins', 'Heures pointées', pt.heures, 'h', NULL, 'pointages des fiches terrain (D-028)', NULL, dr.pointages),
      (81, 'Engins', 'Engins pointés', pt.engins, 'engins', NULL, 'pointages des fiches terrain (D-028)', NULL, dr.pointages),
      (90, 'Postes', 'Postes ouverts sur la période', CASE WHEN p_shift IS NULL THEN po.total END, 'postes', NULL, 'postes (D-048)',
           CASE WHEN p_shift IS NOT NULL THEN 'Voir la section Poste' END, dr.postes),
      (91, 'Postes', 'Dont validés', CASE WHEN p_shift IS NULL THEN po.valides END, 'postes', NULL, 'postes (D-048)',
           CASE WHEN p_shift IS NOT NULL THEN 'Voir la section Poste' WHEN po.ouverts + po.clos > 0 THEN (po.ouverts + po.clos) || ' poste(s) non validé(s)' END, dr.postes)
    ) AS l(rang, section, indicateur, valeur, unite, manquants, source, remarque, visible)
    UNION ALL
    SELECT 100 + (row_number() OVER (ORDER BY co.devise NULLS LAST))::integer * 2, 'Coûts directs',
           'Coûts directs saisis (' || coalesce(co.devise, 'devise non renseignée') || ')', co.montant, coalesce(co.devise, '?'), NULL::bigint,
           'costs (non annulés)', co.n || ' dépense(s) ; hors location des engins', dr.couts
      FROM co, dr WHERE p_shift IS NULL
    UNION ALL
    SELECT 101 + (row_number() OVER (ORDER BY co.devise NULLS LAST))::integer * 2, 'Coûts directs',
           'Coût direct par tonne livrée (' || coalesce(co.devise, 'devise non renseignée') || ')',
           CASE WHEN va.t_livrees > 0 THEN round(co.montant / va.t_livrees, 2) END, coalesce(co.devise, '?') || '/t', NULL::bigint,
           'costs et voyages livrés', CASE WHEN NOT dr.trips THEN 'Tonnes non visibles avec vos droits' WHEN coalesce(va.t_livrees, 0) = 0 THEN 'Sans tonnes livrées' END,
           dr.couts AND dr.trips
      FROM co, dr, va WHERE p_shift IS NULL
    UNION ALL
    SELECT 100, 'Coûts directs', 'Coûts directs saisis', NULL::numeric, NULL, NULL::bigint, 'costs (non annulés)',
           CASE WHEN p_shift IS NOT NULL THEN 'Non rattaché au poste' END, dr.couts
      FROM dr WHERE p_shift IS NOT NULL OR NOT EXISTS (SELECT 1 FROM co)
  )
  SELECT l.rang, l.section, l.indicateur,
         CASE WHEN l.visible THEN l.valeur END,
         l.unite,
         CASE WHEN l.visible THEN l.manquants::integer END,
         l.source,
         CASE WHEN NOT l.visible THEN 'Non visible avec vos droits de lecture'
              ELSE coalesce(l.remarque, CASE WHEN l.valeur IS NULL THEN 'Sans données' END) END
    FROM lignes l
   ORDER BY l.rang;
$$;

-- rapport_mensuel_par_jour : reprise de 20261118090000_reporting.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE FUNCTION public.rapport_mensuel_par_jour(p_mois date, p_site uuid DEFAULT NULL)
RETURNS TABLE (jour date, voyages integer, voyages_livres integer, tonnes_livrees numeric, tonnes_acceptees numeric,
               litres numeric, incidents integer, immobilisations_declarees integer, heures_pointees numeric)
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  WITH dr AS (
    SELECT (a OR public.has_module_view('trips')) AS trips,
           (a OR public.has_module_view('fuel')) AS fuel,
           (a OR public.has_module_view('trips') OR public.has_module_view('reports')) AS incidents,
           (a OR public.has_module_view('maintenance')) AS maint,
           (a OR ((public.has_module_view('maintenance') OR public.has_module_view('contracts'))
                  AND (public.has_module_view('trips') OR public.has_module_view('maintenance') OR public.has_module_view('fuel')))) AS pointages
      FROM (SELECT public.is_admin() AS a) x
  ),
  j AS (
    SELECT g::date AS jour FROM generate_series(date_trunc('month', p_mois), date_trunc('month', p_mois) + interval '1 month - 1 day', interval '1 day') g
  ),
  j0 AS (SELECT min(jour) AS du, max(jour) AS au FROM j),
  t AS (
    SELECT t.planned_date AS jour, count(*) AS n,
           count(*) FILTER (WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')) AS livres,
           sum(coalesce(t.accepted_tonnage, t.net_weight_reception))
             FILTER (WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')) AS tonnes,
           sum(t.accepted_tonnage) FILTER (WHERE t.etat IN ('ACCEPTED', 'CLOSED')) AS acceptees
      FROM public.trips t, j0
     WHERE t.planned_date BETWEEN j0.du AND j0.au AND (p_site IS NULL OR t.departure_site_id = p_site)
     GROUP BY t.planned_date
  ),
  f AS (
    SELECT f.transaction_date AS jour, sum(f.volume_liters) AS litres
      FROM public.fuel_transactions f, j0
     WHERE f.transaction_date BETWEEN j0.du AND j0.au AND f.transaction_type = 'refuel'
       AND (p_site IS NULL OR coalesce(f.site_id, public.site_engin(f.vehicle_id)) = p_site)
     GROUP BY f.transaction_date
  ),
  i AS (
    SELECT i.incident_time::date AS jour, count(*) AS n
      FROM public.incidents i, j0
     WHERE i.incident_time::date BETWEEN j0.du AND j0.au
       AND (p_site IS NULL OR public.site_rattache(i.site_id, i.trip_id, i.vehicle_id) = p_site)
     GROUP BY i.incident_time::date
  ),
  m AS (
    SELECT m.debut::date AS jour, count(*) AS n
      FROM public.immobilisations m, j0
     WHERE m.statut <> 'annulee' AND m.debut::date BETWEEN j0.du AND j0.au
       AND (p_site IS NULL OR public.site_engin(m.vehicle_id) = p_site)
     GROUP BY m.debut::date
  ),
  p AS (
    SELECT fi.date_fiche AS jour, sum(pe.heures_marche) AS heures
      FROM public.pointages_engins pe JOIN public.fiches_terrain fi ON fi.id = pe.fiche_id, j0
     WHERE fi.date_fiche BETWEEN j0.du AND j0.au AND fi.statut <> 'annulee' AND (p_site IS NULL OR fi.site_id = p_site)
     GROUP BY fi.date_fiche
  )
  SELECT j.jour,
         CASE WHEN dr.trips THEN coalesce(t.n, 0)::integer END,
         CASE WHEN dr.trips THEN coalesce(t.livres, 0)::integer END,
         CASE WHEN dr.trips THEN t.tonnes END,
         CASE WHEN dr.trips THEN t.acceptees END,
         CASE WHEN dr.fuel THEN f.litres END,
         CASE WHEN dr.incidents THEN coalesce(i.n, 0)::integer END,
         CASE WHEN dr.maint THEN coalesce(m.n, 0)::integer END,
         CASE WHEN dr.pointages THEN p.heures END
    FROM j CROSS JOIN dr
    LEFT JOIN t ON t.jour = j.jour
    LEFT JOIN f ON f.jour = j.jour
    LEFT JOIN i ON i.jour = j.jour
    LEFT JOIN m ON m.jour = j.jour
    LEFT JOIN p ON p.jour = j.jour
   ORDER BY j.jour;
$$;

-- production_journee : reprise de 20261121090000_planification_avancee.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE FUNCTION public.production_journee(p_date date, p_site_id uuid)
RETURNS TABLE (
  tonnes_cible numeric,
  tonnes_livrees numeric,
  voyages_livres integer,
  voyages_sans_poids integer,
  tonnes_livrees_site numeric,
  voyages_non_termines integer,
  perimetre text
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH ob AS (
    SELECT o.shift_id, o.tonnes_cible FROM public.objectifs_production o
     WHERE o.date_plan = p_date AND o.site_id = p_site_id AND o.statut = 'actif'
       AND public.site_permis(o.site_id)
  ),
  niveau AS (
    SELECT CASE WHEN EXISTS (SELECT 1 FROM ob WHERE ob.shift_id IS NULL) THEN 'journee'
                WHEN EXISTS (SELECT 1 FROM ob) THEN 'shifts'
                ELSE 'sans_objectif' END AS n
  ),
  t AS (
    SELECT tr.shift_id, tr.etat,
           coalesce(tr.accepted_tonnage, tr.net_weight_reception) AS tonnes,
           tr.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED') AS livre
      FROM public.trips tr
     WHERE tr.planned_date = p_date AND tr.departure_site_id = p_site_id
  ),
  retenus AS (
    SELECT t.* FROM t, niveau
     WHERE niveau.n <> 'shifts' OR t.shift_id IN (SELECT ob.shift_id FROM ob WHERE ob.shift_id IS NOT NULL)
  )
  SELECT
    (SELECT CASE niveau.n WHEN 'journee' THEN (SELECT max(ob.tonnes_cible) FROM ob WHERE ob.shift_id IS NULL)
                          WHEN 'shifts' THEN (SELECT sum(ob.tonnes_cible) FROM ob) END FROM niveau),
    (SELECT round(coalesce(sum(r.tonnes) FILTER (WHERE r.livre), 0), 2) FROM retenus r),
    (SELECT count(*) FILTER (WHERE r.livre) FROM retenus r)::integer,
    (SELECT count(*) FILTER (WHERE r.livre AND r.tonnes IS NULL) FROM retenus r)::integer,
    (SELECT round(coalesce(sum(t.tonnes) FILTER (WHERE t.livre), 0), 2) FROM t),
    (SELECT count(*) FROM t WHERE t.etat IN ('DRAFT', 'PLANNED', 'ASSIGNED', 'AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT',
                                             'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED'))::integer,
    (SELECT CASE niveau.n WHEN 'journee' THEN 'objectif de journée ; réalisé : tous les voyages du site'
                          WHEN 'shifts' THEN 'somme des objectifs de shift ; réalisé : voyages des shifts planifiés'
                          ELSE 'sans objectif ; réalisé : tous les voyages du site' END FROM niveau);
$$;

-- comparer_shifts : reprise de 20261121090000_planification_avancee.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE FUNCTION public.comparer_shifts(p_debut date, p_fin date, p_site uuid DEFAULT NULL)
RETURNS TABLE (
  shift_id uuid,
  shift text,
  ordre integer,
  jours integer,
  voyages integer,
  voyages_livres integer,
  tonnes_livrees numeric,
  voyages_sans_poids integer,
  tonnes_par_voyage numeric,
  rotations_mesurees integer,
  duree_rotation_min numeric,
  trajets_mesures integer,
  duree_trajet_min numeric,
  tonnes_cible numeric,
  tonnes_livrees_objectif numeric,
  realisation_pct numeric,
  postes integer,
  postes_clos integer,
  incidents integer,
  arrets integer,
  retards integer,
  presences integer,
  absences integer,
  retard_minutes integer
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH bornes AS (
    SELECT p_debut AS d, least(p_fin, p_debut + 366) AS f
  ),
  v AS (
    SELECT t.id, t.shift_id, t.vehicle_id, t.planned_date, t.actual_departure_time, t.actual_arrival_time,
           t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED') AS livre,
           coalesce(t.accepted_tonnage, t.net_weight_reception) AS tonnes
      FROM public.trips t, bornes b
     WHERE t.planned_date BETWEEN b.d AND b.f
       AND (p_site IS NULL OR t.departure_site_id = p_site)
       AND t.etat IS DISTINCT FROM 'CANCELLED'
  ),
  tv AS (
    SELECT v.shift_id,
           count(DISTINCT v.planned_date) AS jours,
           count(*) AS voyages,
           count(*) FILTER (WHERE v.livre) AS livres,
           sum(v.tonnes) FILTER (WHERE v.livre) AS tonnes,
           count(*) FILTER (WHERE v.livre AND v.tonnes IS NULL) AS sans_poids,
           avg(v.tonnes) FILTER (WHERE v.livre) AS par_voyage,
           count(*) FILTER (WHERE v.livre AND v.actual_arrival_time > v.actual_departure_time) AS trajets,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY extract(epoch FROM v.actual_arrival_time - v.actual_departure_time)::double precision / 60)
             FILTER (WHERE v.livre AND v.actual_arrival_time > v.actual_departure_time) AS trajet
      FROM v GROUP BY v.shift_id
  ),
  rot AS (
    SELECT x.shift_id, count(*) AS n, percentile_cont(0.5) WITHIN GROUP (ORDER BY x.minutes) AS mediane
      FROM (SELECT v.shift_id,
                   extract(epoch FROM lead(v.actual_departure_time) OVER (
                     PARTITION BY v.vehicle_id, v.planned_date, v.shift_id ORDER BY v.actual_departure_time)
                     - v.actual_departure_time)::double precision / 60 AS minutes
              FROM v WHERE v.livre AND v.vehicle_id IS NOT NULL AND v.actual_departure_time IS NOT NULL) x
     WHERE x.minutes > 0
     GROUP BY x.shift_id
  ),
  ob AS (
    SELECT r.shift_id, sum(r.tonnes_cible) AS cible, sum(r.tonnes_livrees) AS livre
      FROM public.v_realisation_objectifs r, bornes b
     WHERE r.shift_id IS NOT NULL AND r.date_plan BETWEEN b.d AND b.f AND (p_site IS NULL OR r.site_id = p_site)
       AND public.site_permis(r.site_id)
     GROUP BY r.shift_id
  ),
  po AS (
    SELECT p.shift_id,
           count(*) AS postes,
           count(*) FILTER (WHERE p.statut IN ('cloture', 'valide')) AS clos,
           sum((SELECT count(*) FROM public.postes_evenements e WHERE e.poste_id = p.id AND e.categorie IN ('incident', 'securite'))) AS incidents,
           sum((SELECT count(*) FROM public.postes_evenements e WHERE e.poste_id = p.id AND e.categorie = 'arret')) AS arrets,
           sum((SELECT count(*) FROM public.postes_evenements e WHERE e.poste_id = p.id AND e.categorie = 'retard')) AS retards,
           sum((SELECT count(*) FROM public.postes_equipe q WHERE q.poste_id = p.id AND q.present)) AS presences,
           sum((SELECT count(*) FROM public.postes_equipe q WHERE q.poste_id = p.id AND q.present = false)) AS absences,
           sum((SELECT coalesce(sum(q.retard_minutes), 0) FROM public.postes_equipe q WHERE q.poste_id = p.id)) AS retard_minutes
      FROM public.postes p, bornes b
     WHERE p.date_poste BETWEEN b.d AND b.f AND (p_site IS NULL OR p.site_id = p_site)
     GROUP BY p.shift_id
  ),
  cles AS (
    SELECT tv.shift_id FROM tv UNION SELECT po.shift_id FROM po UNION SELECT ob.shift_id FROM ob
  )
  SELECT k.shift_id,
         coalesce(s.display_name, CASE WHEN k.shift_id IS NULL THEN 'Sans shift' ELSE 'Shift inconnu' END),
         s.shift_order,
         coalesce(tv.jours, 0)::integer,
         coalesce(tv.voyages, 0)::integer,
         coalesce(tv.livres, 0)::integer,
         round(coalesce(tv.tonnes, 0), 2),
         coalesce(tv.sans_poids, 0)::integer,
         round(tv.par_voyage, 2),
         coalesce(rot.n, 0)::integer,
         round(rot.mediane::numeric, 1),
         coalesce(tv.trajets, 0)::integer,
         round(tv.trajet::numeric, 1),
         round(ob.cible, 2),
         round(ob.livre, 2),
         round(100 * ob.livre / nullif(ob.cible, 0), 1),
         coalesce(po.postes, 0)::integer,
         coalesce(po.clos, 0)::integer,
         po.incidents::integer,
         po.arrets::integer,
         po.retards::integer,
         po.presences::integer,
         po.absences::integer,
         po.retard_minutes::integer
    FROM cles k
    LEFT JOIN public.work_shifts s ON s.id = k.shift_id
    LEFT JOIN tv ON tv.shift_id IS NOT DISTINCT FROM k.shift_id
    LEFT JOIN rot ON rot.shift_id IS NOT DISTINCT FROM k.shift_id
    LEFT JOIN ob ON ob.shift_id IS NOT DISTINCT FROM k.shift_id
    LEFT JOIN po ON po.shift_id IS NOT DISTINCT FROM k.shift_id
   ORDER BY s.shift_order NULLS LAST, 2;
$$;

-- simuler_objectif : reprise de 20261121090000_planification_avancee.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE FUNCTION public.simuler_objectif(p_objectif_id uuid, p_instant timestamptz DEFAULT NULL)
RETURNS TABLE (
  rang integer,
  groupe text,
  code text,
  libelle text,
  valeur numeric,
  unite text,
  source text,
  remarque text
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
#variable_conflict use_column
DECLARE
  o public.objectifs_production;
  v_debut timestamptz; v_fin timestamptz; v_instant timestamptz;
  st record; du record;
  v_charge numeric; v_src_charge text;
  v_capacite numeric; v_nb_capacite integer;
  v_camions integer; v_engins integer;
  v_cap_t numeric; v_cap_v numeric; v_infra_ok text; v_infra_autres text; v_nb_points integer;
  v_ferme text;
  v_livre numeric; v_voyages integer; v_sans_poids integer; v_en_cours integer;
  v_heures numeric; v_reste numeric; v_voy_restants integer;
  v_rot numeric; v_charg numeric;
  v_rotations numeric; v_camions_nec integer; v_engins_nec integer; v_rythme numeric;
  v_par_camions numeric; v_par_engins numeric; v_par_infra numeric; v_atteignable numeric; v_limite text;
  c_min_jours constant integer := 3;
  c_min_voyages constant integer := 10;
  c_min_mesures constant integer := 10;
  c_insuffisant constant text := 'Données insuffisantes';
  c_fmt constant text := 'DD/MM HH24:MI';
BEGIN
  SELECT * INTO o FROM public.objectifs_production op WHERE op.id = p_objectif_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Objectif introuvable' USING ERRCODE = 'P0002';
  END IF;
  -- Les objectifs ne sont pas bornes au site (D-023) : la simulation l'est.
  IF NOT public.site_permis(o.site_id) THEN
    RAISE EXCEPTION 'Hors perimetre : objectif d''un autre site' USING ERRCODE = '42501';
  END IF;
  SELECT f.debut, f.fin INTO v_debut, v_fin FROM public.fenetre_planification(o.date_plan, o.shift_id) f;
  v_instant := least(greatest(coalesce(p_instant, now()), v_debut), v_fin);
  SELECT * INTO st FROM public.statistiques_rotation(o.site_id, o.shift_id, o.date_plan, 14);
  SELECT * INTO du FROM public.durees_cycle_observees(o.site_id, o.shift_id, o.date_plan, 14);

  -- Hypotheses
  SELECT round(avg(v.capacity_tonnes), 2), count(*) INTO v_capacite, v_nb_capacite
    FROM public.vehicles v
   WHERE v.site_id = o.site_id AND v.status = 'active' AND v.vehicle_type IN ('tipper', 'flatbed') AND v.capacity_tonnes > 0;
  IF st.jours_observes >= c_min_jours AND st.voyages >= c_min_voyages AND st.charge_moyenne > 0 THEN
    v_charge := st.charge_moyenne;
    v_src_charge := format('observée : %s voyages livrés avec tonnage sur %s jours (14 jours précédents)', st.voyages, st.jours_observes);
  ELSIF v_capacite IS NOT NULL THEN
    v_charge := v_capacite;
    v_src_charge := format('capacité déclarée de %s camion(s) actif(s) du site (historique insuffisant : %s voyages sur %s jours)',
                           v_nb_capacite, coalesce(st.voyages, 0), coalesce(st.jours_observes, 0));
  END IF;
  v_rot := CASE WHEN du.rotations_mesurees >= c_min_mesures THEN du.duree_rotation_min END;
  v_charg := CASE WHEN du.chargements_mesures >= c_min_mesures THEN du.duree_chargement_min END;

  SELECT count(*) FILTER (WHERE v.vehicle_type IN ('tipper', 'flatbed')),
         count(*) FILTER (WHERE v.vehicle_type IN ('loader', 'excavator'))
    INTO v_camions, v_engins
    FROM public.vehicles v WHERE v.site_id = o.site_id AND v.status = 'active';

  SELECT sum(i.capacite) FILTER (WHERE public.unite_debit(i.unite_capacite) = 'tonnes_heure'),
         sum(i.capacite) FILTER (WHERE public.unite_debit(i.unite_capacite) = 'voyages_heure'),
         string_agg(i.code, ', ') FILTER (WHERE public.unite_debit(i.unite_capacite) IS NOT NULL),
         string_agg(i.code || ' (' || i.capacite || ' ' || i.unite_capacite || ')', ', ')
           FILTER (WHERE i.capacite IS NOT NULL AND public.unite_debit(i.unite_capacite) IS NULL),
         count(*)
    INTO v_cap_t, v_cap_v, v_infra_ok, v_infra_autres, v_nb_points
    FROM public.infrastructures_site i
   WHERE i.site_id = o.site_id AND i.type = 'point_chargement' AND i.actif
     AND NOT EXISTS (SELECT 1 FROM public.fermetures_site f
                      WHERE f.infrastructure_id = i.id AND f.debut <= v_instant
                        AND coalesce(least(f.fin, f.levee_le), 'infinity'::timestamptz) > v_instant);
  -- Meme regle que site_ferme_le, lue avec les droits de l'appelant :
  -- site_ferme_le n'est plus executable par les comptes (D-072, R1-7) et la
  -- RLS de fermetures_site borne le motif au perimetre.
  SELECT f.motif INTO v_ferme FROM public.fermetures_site f
   WHERE f.site_id = o.site_id AND f.infrastructure_id IS NULL
     AND f.debut < (o.date_plan + 1)::timestamptz
     AND coalesce(least(f.fin, f.levee_le), 'infinity'::timestamptz) > o.date_plan::timestamptz
   ORDER BY f.debut DESC LIMIT 1;

  -- Situation a l'instant
  SELECT coalesce(sum(coalesce(t.accepted_tonnage, t.net_weight_reception)), 0),
         count(*),
         count(*) FILTER (WHERE coalesce(t.accepted_tonnage, t.net_weight_reception) IS NULL)
    INTO v_livre, v_voyages, v_sans_poids
    FROM public.trips t
   WHERE t.planned_date = o.date_plan AND t.departure_site_id = o.site_id
     AND (o.shift_id IS NULL OR t.shift_id = o.shift_id)
     AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
     AND (coalesce(t.actual_arrival_time, t.etat_modifie_le) <= v_instant
          OR (t.actual_arrival_time IS NULL AND t.etat_modifie_le IS NULL AND v_instant >= now()));
  SELECT count(*) INTO v_en_cours
    FROM public.trips t
   WHERE t.planned_date = o.date_plan AND t.departure_site_id = o.site_id
     AND (o.shift_id IS NULL OR t.shift_id = o.shift_id)
     AND t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN');

  v_heures := round((extract(epoch FROM v_fin - v_instant) / 3600)::numeric, 2);
  v_reste := greatest(o.tonnes_cible - v_livre, 0);
  v_voy_restants := CASE WHEN v_charge > 0 THEN ceil(v_reste / v_charge)::integer END;
  v_rythme := CASE WHEN v_heures > 0 THEN round(v_reste / v_heures, 1) END;
  v_rotations := CASE WHEN v_rot > 0 AND v_heures > 0 THEN round(v_heures * 60 / v_rot, 2) END;
  v_camions_nec := CASE WHEN v_voy_restants IS NOT NULL AND v_rotations > 0 THEN ceil(v_voy_restants / v_rotations)::integer END;
  v_engins_nec := CASE WHEN v_voy_restants IS NOT NULL AND v_charg > 0 AND v_heures > 0
                       THEN ceil(v_voy_restants * v_charg / (v_heures * 60))::integer END;

  -- Tonnage atteignable sur le temps restant avec les moyens disponibles :
  -- la contrainte la plus basse parmi celles qui sont connues.
  v_par_camions := CASE WHEN v_rotations IS NOT NULL AND v_charge IS NOT NULL THEN v_camions * v_rotations * v_charge END;
  v_par_engins := CASE WHEN v_charg > 0 AND v_charge IS NOT NULL AND v_heures > 0 THEN v_engins * (v_heures * 60 / v_charg) * v_charge END;
  v_par_infra := least(CASE WHEN v_cap_t IS NOT NULL THEN v_cap_t * v_heures END,
                       CASE WHEN v_cap_v IS NOT NULL AND v_charge IS NOT NULL THEN v_cap_v * v_heures * v_charge END);
  IF v_par_camions IS NOT NULL THEN
    v_atteignable := v_par_camions; v_limite := 'camions disponibles';
    IF v_par_engins IS NOT NULL AND v_par_engins < v_atteignable THEN
      v_atteignable := v_par_engins; v_limite := 'engins de chargement disponibles';
    END IF;
    IF v_par_infra IS NOT NULL AND v_par_infra < v_atteignable THEN
      v_atteignable := v_par_infra; v_limite := 'capacité des points de chargement';
    END IF;
    IF v_ferme IS NOT NULL THEN
      v_atteignable := 0; v_limite := 'site fermé : ' || v_ferme;
    END IF;
    v_atteignable := round(v_livre + v_atteignable, 0);
  END IF;

  -- Restitution
  rang := 1; groupe := 'Hypothèses'; code := 'periode'; libelle := 'Période'; unite := 'h';
  valeur := round((extract(epoch FROM v_fin - v_debut) / 3600)::numeric, 2);
  source := CASE WHEN o.shift_id IS NULL THEN 'work_shifts actifs (journée)' ELSE 'work_shifts (horaire du shift)' END;
  remarque := to_char(v_debut AT TIME ZONE 'Africa/Conakry', c_fmt) || ' – ' || to_char(v_fin AT TIME ZONE 'Africa/Conakry', c_fmt);
  RETURN NEXT;

  rang := 2; code := 'charge_par_voyage'; libelle := 'Charge par voyage'; unite := 't'; valeur := v_charge;
  source := coalesce(v_src_charge, 'ni historique ni camion actif sur le site');
  remarque := CASE WHEN v_charge IS NULL THEN c_insuffisant END;
  RETURN NEXT;

  rang := 3; code := 'capacite_declaree'; libelle := 'Capacité déclarée moyenne des camions'; unite := 't'; valeur := v_capacite;
  source := format('vehicles.capacity_tonnes, %s camion(s) actif(s) du site', coalesce(v_nb_capacite, 0));
  remarque := CASE WHEN v_capacite IS NULL THEN 'Aucun camion actif sur le site' END;
  RETURN NEXT;

  rang := 4; code := 'duree_rotation'; libelle := 'Durée de rotation (médiane)'; unite := 'min'; valeur := v_rot;
  source := format('intervalle entre deux départs successifs d''un même camion, %s mesure(s) sur 14 jours', coalesce(du.rotations_mesurees, 0));
  remarque := CASE WHEN v_rot IS NULL THEN format('%s : il faut %s mesures', c_insuffisant, c_min_mesures) END;
  RETURN NEXT;

  rang := 5; code := 'duree_chargement'; libelle := 'Durée de chargement (médiane)'; unite := 'min'; valeur := v_charg;
  source := format('journal des voyages (chargement -> chargé), %s mesure(s) sur 14 jours', coalesce(du.chargements_mesures, 0));
  remarque := CASE WHEN v_charg IS NULL THEN format('%s : il faut %s mesures', c_insuffisant, c_min_mesures) END;
  RETURN NEXT;

  rang := 6; code := 'camions_disponibles'; libelle := 'Camions disponibles'; unite := 'camions'; valeur := v_camions;
  source := 'vehicles actifs du site (benne, plateau)'; remarque := NULL;
  RETURN NEXT;

  rang := 7; code := 'engins_disponibles'; libelle := 'Engins de chargement disponibles'; unite := 'engins'; valeur := v_engins;
  source := 'vehicles actifs du site (chargeuse, pelle)'; remarque := NULL;
  RETURN NEXT;

  rang := 8; code := 'capacite_chargement'; libelle := 'Capacité saisie des points de chargement';
  valeur := coalesce(v_cap_t, v_cap_v); unite := CASE WHEN v_cap_t IS NOT NULL THEN 't/h' WHEN v_cap_v IS NOT NULL THEN 'voyages/h' END;
  source := format('infrastructures_site (D-047), %s point(s) de chargement actif(s) et ouvert(s)%s', coalesce(v_nb_points, 0),
                   CASE WHEN v_infra_ok IS NOT NULL THEN ' : ' || v_infra_ok ELSE '' END);
  remarque := concat_ws(' ; ',
    CASE WHEN v_cap_t IS NOT NULL AND v_cap_v IS NOT NULL THEN format('aussi %s voyages/h', v_cap_v) END,
    CASE WHEN v_infra_autres IS NOT NULL THEN 'unité non exploitable pour le calcul : ' || v_infra_autres END,
    CASE WHEN v_cap_t IS NULL AND v_cap_v IS NULL THEN 'Aucune capacité en t/h ou en camions/h saisie' END);
  RETURN NEXT;

  IF v_ferme IS NOT NULL THEN
    rang := 9; code := 'site_ferme'; libelle := 'Site fermé'; valeur := NULL; unite := NULL;
    source := 'fermetures_site (D-047)'; remarque := v_ferme;
    RETURN NEXT;
  END IF;

  rang := 10; groupe := 'Situation'; code := 'instant'; libelle := 'Instant de la simulation'; unite := 'h';
  valeur := round((extract(epoch FROM v_instant - v_debut) / 3600)::numeric, 2);
  source := 'heures écoulées depuis le début de la période';
  remarque := to_char(v_instant AT TIME ZONE 'Africa/Conakry', c_fmt);
  RETURN NEXT;

  rang := 11; code := 'tonnes_cible'; libelle := 'Objectif'; unite := 't'; valeur := o.tonnes_cible;
  source := format('objectifs_production, version %s', o.version); remarque := NULL;
  RETURN NEXT;

  rang := 12; code := 'tonnes_livrees'; libelle := 'Livré à l''instant'; unite := 't'; valeur := round(v_livre, 2);
  source := format('%s voyage(s) livré(s) arrivé(s) avant l''instant ; tonnage accepté, sinon net de réception CBG (D-155)', v_voyages);
  remarque := CASE WHEN v_sans_poids > 0 THEN v_sans_poids || ' voyage(s) livré(s) sans poids, non comptés' END;
  RETURN NEXT;

  rang := 13; code := 'tonnes_restantes'; libelle := 'Tonnes restantes'; unite := 't'; valeur := round(v_reste, 2);
  source := 'objectif - livré'; remarque := NULL;
  RETURN NEXT;

  rang := 14; code := 'heures_restantes'; libelle := 'Temps restant'; unite := 'h'; valeur := v_heures;
  source := 'fin de la période - instant';
  remarque := CASE WHEN v_heures = 0 THEN 'Période terminée' END;
  RETURN NEXT;

  rang := 15; code := 'voyages_restants'; libelle := 'Voyages restants'; unite := 'voyages'; valeur := v_voy_restants;
  source := 'tonnes restantes / charge par voyage';
  remarque := CASE WHEN v_voy_restants IS NULL THEN c_insuffisant
                   WHEN v_en_cours > 0 THEN v_en_cours || ' voyage(s) en cours, non encore livrés' END;
  RETURN NEXT;

  rang := 16; code := 'rythme_requis'; libelle := 'Rythme requis'; unite := 't/h'; valeur := v_rythme;
  source := 'tonnes restantes / temps restant';
  remarque := CASE
    WHEN v_heures = 0 THEN 'Période terminée'
    WHEN v_cap_t IS NOT NULL AND v_rythme > v_cap_t THEN format('Au-dessus de la capacité saisie des points de chargement (%s t/h)', v_cap_t)
    WHEN v_cap_v IS NOT NULL AND v_voy_restants IS NOT NULL AND v_voy_restants / v_heures > v_cap_v
      THEN format('Au-dessus de la capacité saisie des points de chargement (%s voyages/h)', v_cap_v)
  END;
  RETURN NEXT;

  rang := 20; groupe := 'Besoin'; code := 'rotations_par_camion'; libelle := 'Rotations possibles par camion'; unite := 'rotations';
  valeur := v_rotations; source := 'temps restant / durée de rotation';
  remarque := CASE WHEN v_rotations IS NULL THEN c_insuffisant END;
  RETURN NEXT;

  rang := 21; code := 'camions_necessaires'; libelle := 'Camions nécessaires'; unite := 'camions'; valeur := v_camions_nec;
  source := 'voyages restants / rotations possibles par camion';
  remarque := CASE WHEN v_camions_nec IS NULL THEN c_insuffisant END;
  RETURN NEXT;

  rang := 22; code := 'ecart_camions'; libelle := 'Écart camions (nécessaires - disponibles)'; unite := 'camions';
  valeur := v_camions_nec - v_camions; source := 'camions nécessaires - camions disponibles';
  remarque := CASE WHEN v_camions_nec IS NULL THEN c_insuffisant END;
  RETURN NEXT;

  rang := 23; code := 'engins_necessaires'; libelle := 'Engins de chargement nécessaires'; unite := 'engins'; valeur := v_engins_nec;
  source := 'voyages restants x durée de chargement / temps restant (minimum, sans attente)';
  remarque := CASE WHEN v_engins_nec IS NULL THEN c_insuffisant END;
  RETURN NEXT;

  rang := 24; code := 'ecart_engins'; libelle := 'Écart engins (nécessaires - disponibles)'; unite := 'engins';
  valeur := v_engins_nec - v_engins; source := 'engins nécessaires - engins disponibles';
  remarque := CASE WHEN v_engins_nec IS NULL THEN c_insuffisant END;
  RETURN NEXT;

  rang := 30; groupe := 'Scénario'; code := 'tonnes_atteignables'; libelle := 'Tonnage atteignable en fin de période'; unite := 't';
  valeur := v_atteignable;
  source := 'livré + moyens disponibles sur le temps restant, au rythme observé';
  remarque := CASE WHEN v_atteignable IS NULL THEN c_insuffisant ELSE 'limité par : ' || v_limite END;
  RETURN NEXT;

  rang := 31; code := 'objectif_propose'; libelle := 'Objectif révisé proposé'; unite := 't';
  valeur := CASE WHEN v_atteignable IS NOT NULL AND v_atteignable < o.tonnes_cible AND v_atteignable > 0 THEN v_atteignable END;
  source := 'tonnage atteignable, si inférieur à l''objectif';
  remarque := CASE WHEN v_atteignable IS NULL THEN c_insuffisant
                   WHEN v_atteignable >= o.tonnes_cible THEN 'Objectif tenable avec les moyens disponibles'
                   WHEN v_atteignable = 0 THEN 'Aucune production possible sur le temps restant' END;
  RETURN NEXT;

  rang := 32; code := 'renfort_camions'; libelle := 'Renfort de camions pour tenir l''objectif'; unite := 'camions';
  valeur := greatest(v_camions_nec - v_camions, 0); source := 'écart camions, s''il est positif';
  remarque := CASE WHEN v_camions_nec IS NULL THEN c_insuffisant END;
  RETURN NEXT;

  rang := 33; code := 'renfort_engins'; libelle := 'Renfort d''engins de chargement pour tenir l''objectif'; unite := 'engins';
  valeur := greatest(v_engins_nec - v_engins, 0); source := 'écart engins, s''il est positif';
  remarque := CASE WHEN v_engins_nec IS NULL THEN c_insuffisant END;
  RETURN NEXT;
END;
$$;

-- statistiques_rotation : reprise de 20261110150000_planification.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE FUNCTION public.statistiques_rotation(
  p_site_id uuid,
  p_shift_id uuid,
  p_jusqua date,
  p_jours integer DEFAULT 14
)
RETURNS TABLE (
  jours_observes integer,
  voyages integer,
  charge_moyenne numeric,
  rotations_par_camion numeric,
  camions_par_jour numeric
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH base AS (
    SELECT t.planned_date, t.vehicle_id,
           coalesce(t.accepted_tonnage, t.net_weight_reception) AS tonnes
    FROM public.trips t
    WHERE t.departure_site_id = p_site_id
      AND (p_shift_id IS NULL OR t.shift_id = p_shift_id)
      AND t.planned_date >= p_jusqua - greatest(1, least(p_jours, 90))
      AND t.planned_date < p_jusqua
      AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
      AND t.vehicle_id IS NOT NULL
  ),
  par_jour AS (
    SELECT planned_date, count(*) AS voyages, count(DISTINCT vehicle_id) AS camions
    FROM base GROUP BY planned_date
  )
  SELECT
    (SELECT count(*) FROM par_jour)::integer,
    (SELECT count(*) FROM base)::integer,
    (SELECT round(avg(tonnes), 2) FROM base WHERE tonnes IS NOT NULL),
    (SELECT round(sum(voyages)::numeric / nullif(sum(camions), 0), 2) FROM par_jour),
    (SELECT round(avg(camions), 1) FROM par_jour);
$$;

-- v_realisation_objectifs : reprise de 20261110150000_planification.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE VIEW public.v_realisation_objectifs
WITH (security_invoker = true) AS
SELECT
  o.id, o.date_plan, o.site_id, o.shift_id, o.version, o.tonnes_cible, o.voyages_cible,
  o.camions_prevus, o.chargeuses_prevues, o.motif, o.note, o.cree_le,
  initial.tonnes_cible AS tonnes_cible_initial,
  round(coalesce(r.tonnes_livrees, 0), 2) AS tonnes_livrees,
  round(coalesce(r.tonnes_acceptees, 0), 2) AS tonnes_acceptees,
  coalesce(r.voyages_livres, 0) AS voyages_livres,
  coalesce(r.voyages_sans_poids, 0) AS voyages_sans_poids,
  coalesce(r.voyages_en_cours, 0) AS voyages_en_cours,
  coalesce(r.voyages_prevus, 0) AS voyages_prevus,
  r.derniere_livraison
FROM public.objectifs_production o
LEFT JOIN public.objectifs_production initial
  ON initial.date_plan = o.date_plan AND initial.site_id = o.site_id
 AND initial.shift_id IS NOT DISTINCT FROM o.shift_id AND initial.version = 1
LEFT JOIN LATERAL (
  SELECT
    sum(coalesce(t.accepted_tonnage, t.net_weight_reception))
      FILTER (WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')) AS tonnes_livrees,
    sum(t.accepted_tonnage) FILTER (WHERE t.etat IN ('ACCEPTED', 'CLOSED')) AS tonnes_acceptees,
    count(*) FILTER (WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')) AS voyages_livres,
    count(*) FILTER (WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
      AND coalesce(t.accepted_tonnage, t.net_weight_reception) IS NULL) AS voyages_sans_poids,
    count(*) FILTER (WHERE t.etat IN ('AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT',
      'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED')) AS voyages_en_cours,
    count(*) FILTER (WHERE t.etat IN ('DRAFT', 'PLANNED', 'ASSIGNED')) AS voyages_prevus,
    max(t.actual_arrival_time) FILTER (WHERE t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')) AS derniere_livraison
  FROM public.trips t
  WHERE t.planned_date = o.date_plan
    AND t.departure_site_id = o.site_id
    AND (o.shift_id IS NULL OR t.shift_id = o.shift_id)
) r ON true
WHERE o.statut = 'actif';

-- v_realisation_ventilation : reprise de 20261121090000_planification_avancee.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE VIEW public.v_realisation_ventilation
WITH (security_invoker = true) AS
SELECT
  v.id, v.objectif_id, o.date_plan, o.site_id, o.shift_id, o.version,
  v.destination_id, v.contrat_id, c.reference AS contrat_reference,
  v.tonnes_cible, v.voyages_cible, v.note, v.cree_le,
  (v.destination_id IS NOT NULL) AS mesurable,
  (SELECT count(*) FROM public.objectifs_ventilation w
    WHERE w.objectif_id = v.objectif_id AND w.destination_id IS NOT DISTINCT FROM v.destination_id) > 1 AS realise_partage,
  CASE WHEN v.destination_id IS NOT NULL THEN round(coalesce(r.tonnes_livrees, 0), 2) END AS tonnes_livrees,
  CASE WHEN v.destination_id IS NOT NULL THEN coalesce(r.voyages_livres, 0) END AS voyages_livres,
  CASE WHEN v.destination_id IS NOT NULL THEN coalesce(r.voyages_sans_poids, 0) END AS voyages_sans_poids
FROM public.objectifs_ventilation v
JOIN public.objectifs_production o ON o.id = v.objectif_id
LEFT JOIN public.contrats c ON c.id = v.contrat_id
LEFT JOIN LATERAL (
  SELECT
    sum(coalesce(t.accepted_tonnage, t.net_weight_reception)) AS tonnes_livrees,
    count(*) AS voyages_livres,
    count(*) FILTER (WHERE coalesce(t.accepted_tonnage, t.net_weight_reception) IS NULL) AS voyages_sans_poids
  FROM public.trips t
  WHERE v.destination_id IS NOT NULL
    AND t.planned_date = o.date_plan
    AND t.departure_site_id = o.site_id
    AND t.arrival_site_id = v.destination_id
    AND (o.shift_id IS NULL OR t.shift_id = o.shift_id)
    AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
) r ON true
WHERE o.statut = 'actif';

-- durees_voyages : reprise de 20261121100000_dispatch_voyages.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE FUNCTION public.durees_voyages(p_debut date, p_fin date)
RETURNS TABLE (
  trip_id uuid, vehicle_id uuid, driver_id uuid, planned_date date, shift_id uuid,
  departure_site_id uuid, arrival_site_id uuid, etat text, livre boolean, tonnes numeric,
  debut_chargement timestamptz, livre_le timestamptz, cycle_min numeric, rotation_min numeric)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH t AS (
    SELECT t.id, t.vehicle_id, t.driver_id, t.planned_date, t.shift_id, t.departure_site_id, t.arrival_site_id, t.etat,
           t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED') AS livre,
           coalesce(t.accepted_tonnage, t.net_weight_reception) AS tonnes
      FROM public.trips t
     WHERE t.planned_date BETWEEN p_debut AND p_fin
  ),
  ev AS (
    SELECT e.trip_id,
           min(e.survenu_le) FILTER (WHERE e.etat_apres = 'AT_LOADING') AS debut,
           max(e.survenu_le) FILTER (WHERE e.etat_apres = 'DELIVERED') AS fin
      FROM public.trip_events e
     WHERE e.trip_id IN (SELECT id FROM t)
     GROUP BY e.trip_id
  ),
  j AS (
    SELECT t.*, ev.debut, ev.fin,
           CASE WHEN t.vehicle_id IS NOT NULL AND ev.debut IS NOT NULL THEN
             lead(ev.debut) OVER (PARTITION BY t.vehicle_id, t.planned_date, t.shift_id, (ev.debut IS NULL) ORDER BY ev.debut)
           END AS suivant
      FROM t LEFT JOIN ev ON ev.trip_id = t.id
  )
  SELECT j.id, j.vehicle_id, j.driver_id, j.planned_date, j.shift_id, j.departure_site_id, j.arrival_site_id, j.etat,
         j.livre, j.tonnes, j.debut, j.fin,
         CASE WHEN j.livre AND j.fin > j.debut THEN round((extract(epoch FROM j.fin - j.debut) / 60)::numeric, 1) END,
         CASE WHEN j.livre AND j.fin > j.debut AND j.suivant >= j.fin
              THEN round((extract(epoch FROM j.suivant - j.debut) / 60)::numeric, 1) END
    FROM j;
$$;

-- consommation_carburant : reprise de 20261112225739_carburant_livraisons_cbg.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE FUNCTION public.consommation_carburant(p_du date, p_au date)
RETURNS TABLE (
  vehicle_id uuid, litres numeric, cout numeric, pleins integer, tonnes numeric, voyages integer,
  heures_marche numeric, litres_par_tonne numeric, litres_par_heure numeric)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH prix AS (
    SELECT sum(l.volume_litres * l.prix_litre) / nullif(sum(l.volume_litres), 0) AS moyen
    FROM public.livraisons_carburant_cbg l WHERE l.date_livraison BETWEEN p_du AND p_au
  ),
  pleins AS (
    SELECT f.vehicle_id, sum(coalesce(f.volume_liters, f.quantity)) AS litres,
           count(*)::integer AS n
    FROM public.fuel_transactions f
    WHERE f.transaction_date BETWEEN p_du AND p_au AND f.transaction_type = 'refuel' AND f.vehicle_id IS NOT NULL
    GROUP BY f.vehicle_id
  ),
  transports AS (
    SELECT t.vehicle_id, sum(coalesce(t.accepted_tonnage, t.net_weight_reception)) AS tonnes,
           count(*)::integer AS n
    FROM public.trips t
    WHERE t.planned_date BETWEEN p_du AND p_au AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
      AND t.vehicle_id IS NOT NULL
    GROUP BY t.vehicle_id
  ),
  heures AS (
    SELECT p.vehicle_id, sum(p.heures_marche) AS h
    FROM public.pointages_engins p JOIN public.fiches_terrain fi ON fi.id = p.fiche_id
    WHERE fi.date_fiche BETWEEN p_du AND p_au GROUP BY p.vehicle_id
  )
  SELECT pl.vehicle_id, round(pl.litres, 2),
         CASE WHEN prix.moyen IS NOT NULL THEN round(pl.litres * prix.moyen, 2) END,
         pl.n, round(tr.tonnes, 2), coalesce(tr.n, 0), round(he.h, 2),
         CASE WHEN tr.tonnes > 0 THEN round(pl.litres / tr.tonnes, 3) END,
         CASE WHEN he.h > 0 THEN round(pl.litres / he.h, 2) END
         FROM pleins pl CROSS JOIN prix
         LEFT JOIN transports tr ON tr.vehicle_id = pl.vehicle_id
         LEFT JOIN heures he ON he.vehicle_id = pl.vehicle_id;
$$;

-- cloturer_planification : reprise de 20261121140000_organisation.sql ; D-155 : plus de repli sur net_weight / load_weight.
CREATE OR REPLACE FUNCTION public.cloturer_planification(
  p_date date,
  p_site_id uuid,
  p_causes jsonb DEFAULT '[]'::jsonb,
  p_commentaire text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_fin timestamptz;
  v_separee boolean;
  p record;
  v_bilan jsonb;
  v_id uuid;
  l jsonb;
  v_obj uuid;
  v_causes jsonb := coalesce(p_causes, '[]'::jsonb);
BEGIN
  IF NOT public.has_module_write('planning') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la planification requis' USING ERRCODE = '42501';
  END IF;
  IF p_date IS NULL OR p_site_id IS NULL THEN
    RAISE EXCEPTION 'Date et site requis' USING ERRCODE = '22023';
  END IF;
  IF NOT public.site_permis(p_site_id) THEN
    RAISE EXCEPTION 'Hors perimetre : site non autorise' USING ERRCODE = '42501';
  END IF;
  IF jsonb_typeof(v_causes) <> 'array' THEN
    RAISE EXCEPTION 'Causes : liste attendue' USING ERRCODE = '22023';
  END IF;
  SELECT f.fin INTO v_fin FROM public.fenetre_planification(p_date, NULL) f;
  IF v_fin > now() THEN
    RAISE EXCEPTION 'La journee n''est pas terminee (fin %)', to_char(v_fin AT TIME ZONE 'Africa/Conakry', 'DD/MM/YYYY HH24:MI')
      USING ERRCODE = '22023';
  END IF;

  -- Verrou de la journee et du site, pris aussi par ventiler_objectif et par
  -- la garde de objectifs_production (creation, revision, annulation) : ces
  -- ecritures et la cloture sont serialisees, sans verrou de ligne (pas
  -- d'interblocage avec definir_objectif).
  PERFORM pg_advisory_xact_lock(hashtext('cloture_planification|' || p_date::text || '|' || p_site_id::text));
  IF EXISTS (SELECT 1 FROM public.clotures_planification c
              WHERE c.date_plan = p_date AND c.site_id = p_site_id AND c.statut = 'close') THEN
    RAISE EXCEPTION 'Planification deja close pour ce site et cette date' USING ERRCODE = '22023';
  END IF;

  -- Separation : toutes les versions de la journee comptent, quel que soit
  -- leur statut (auteur d'une version, auteur d'une revision ou d'une
  -- annulation) ; une annulation ou une revision ne la contourne pas.
  SELECT coalesce((SELECT (s.value ->> 'value') = 'true' FROM public.settings s WHERE s.key = 'planification_cloture_separee'), false)
    INTO v_separee;
  IF v_separee AND EXISTS (SELECT 1 FROM public.objectifs_production o
                            WHERE o.date_plan = p_date AND o.site_id = p_site_id
                              AND (public.separation_violee(o.cree_par, 'planning', 'planning', o.cree_le)
                                   OR public.separation_violee(o.clos_par, 'planning', 'planning', o.clos_le))) THEN
    RAISE EXCEPTION 'La cloture revient a une autre personne que les auteurs des objectifs de la journee (reglage planification_cloture_separee)'
      USING ERRCODE = '42501';
  END IF;

  -- Cause d'ecart exigee : realise sous l'objectif en vigueur, objectif de
  -- la journee annule, ou version remplacee dont la cible depasse le realise
  -- de son perimetre (une revision a la baisse ne dispense pas de cause).
  SELECT * INTO p FROM public.production_journee(p_date, p_site_id);
  IF jsonb_array_length(v_causes) = 0 THEN
    IF p.tonnes_cible IS NOT NULL AND p.tonnes_livrees < p.tonnes_cible THEN
      RAISE EXCEPTION 'Realise sous l''objectif (% t sur % t) : au moins une cause d''ecart requise', p.tonnes_livrees, p.tonnes_cible
        USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM public.objectifs_production o
                WHERE o.date_plan = p_date AND o.site_id = p_site_id AND o.statut = 'annule') THEN
      RAISE EXCEPTION 'Objectif de la journee annule : au moins une cause d''ecart requise' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM public.objectifs_production o
                WHERE o.date_plan = p_date AND o.site_id = p_site_id AND o.statut = 'remplace'
                  AND o.tonnes_cible > (
                    SELECT coalesce(sum(coalesce(t.accepted_tonnage, t.net_weight_reception)), 0)
                      FROM public.trips t
                     WHERE t.planned_date = p_date AND t.departure_site_id = p_site_id
                       AND (o.shift_id IS NULL OR t.shift_id = o.shift_id)
                       AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED'))) THEN
      RAISE EXCEPTION 'Objectif revise sous une cible non atteinte : au moins une cause d''ecart requise' USING ERRCODE = '22023';
    END IF;
  END IF;

  SELECT jsonb_build_object(
    'perimetre', p.perimetre,
    'tonnes_cible', p.tonnes_cible,
    'tonnes_livrees', p.tonnes_livrees,
    'ecart', p.tonnes_livrees - p.tonnes_cible,
    'voyages_livres', p.voyages_livres,
    'voyages_sans_poids', p.voyages_sans_poids,
    'tonnes_livrees_site', p.tonnes_livrees_site,
    'voyages_non_termines', p.voyages_non_termines,
    'objectifs', coalesce((SELECT jsonb_agg(jsonb_build_object(
        'id', r.id, 'shift_id', r.shift_id, 'version', r.version, 'tonnes_cible', r.tonnes_cible,
        'tonnes_cible_initial', r.tonnes_cible_initial, 'tonnes_livrees', r.tonnes_livrees,
        'tonnes_acceptees', r.tonnes_acceptees, 'voyages_cible', r.voyages_cible, 'voyages_livres', r.voyages_livres,
        'voyages_sans_poids', r.voyages_sans_poids, 'motif', r.motif) ORDER BY r.shift_id NULLS FIRST)
      FROM public.v_realisation_objectifs r WHERE r.date_plan = p_date AND r.site_id = p_site_id), '[]'::jsonb),
    'ventilation', coalesce((SELECT jsonb_agg(jsonb_build_object(
        'objectif_id', w.objectif_id, 'destination_id', w.destination_id, 'contrat_id', w.contrat_id,
        'contrat_reference', w.contrat_reference, 'tonnes_cible', w.tonnes_cible, 'tonnes_livrees', w.tonnes_livrees,
        'voyages_livres', w.voyages_livres, 'mesurable', w.mesurable, 'realise_partage', w.realise_partage))
      FROM public.v_realisation_ventilation w WHERE w.date_plan = p_date AND w.site_id = p_site_id), '[]'::jsonb),
    'postes', coalesce((SELECT jsonb_agg(jsonb_build_object('id', x.id, 'shift_id', x.shift_id, 'statut', x.statut))
      FROM public.postes x WHERE x.date_poste = p_date AND x.site_id = p_site_id), '[]'::jsonb),
    'fige_le', now())
  INTO v_bilan;

  INSERT INTO public.clotures_planification (date_plan, site_id, tonnes_cible, tonnes_livrees, ecart, bilan, commentaire, cloture_par)
  VALUES (p_date, p_site_id, p.tonnes_cible, p.tonnes_livrees, p.tonnes_livrees - p.tonnes_cible, v_bilan,
          nullif(btrim(coalesce(p_commentaire, '')), ''), auth.uid())
  RETURNING id INTO v_id;

  FOR l IN SELECT * FROM jsonb_array_elements(v_causes) LOOP
    v_obj := nullif(l ->> 'objectif_id', '')::uuid;
    IF v_obj IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.objectifs_production o
                                          WHERE o.id = v_obj AND o.date_plan = p_date AND o.site_id = p_site_id) THEN
      RAISE EXCEPTION 'Cause rattachee a un objectif d''une autre journee ou d''un autre site' USING ERRCODE = '22023';
    END IF;
    IF nullif(btrim(coalesce(l ->> 'description', '')), '') IS NULL THEN
      RAISE EXCEPTION 'Cause : description requise' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.clotures_planification_causes (cloture_id, objectif_id, categorie, description, tonnes_impact, saisi_par)
    VALUES (v_id, v_obj, l ->> 'categorie', btrim(l ->> 'description'), nullif(l ->> 'tonnes', '')::numeric, auth.uid());
  END LOOP;
  RETURN v_id;
END;
$$;

-- =====================================================================
-- 7. Cachet PHYSIQUE de la Direction generale (tampon materiel : aucune
--    image). Sans lui, signer_document refuse l'etape du director des
--    modeles officiels (« Cachet obligatoire » ou « Cachet non autorise »).
--    Organisation lue dans societe ; responsable = compte
--    dg@sigtb.infranetgn.com retrouve par adresse (sans UUID en dur) ;
--    types = modeles courants dont une etape active exige un cachet
--    physique ; valide a partir du jour. Compte absent ou inactif : cachet
--    INACTIF avec une note (meme regle que D-141). Idempotent : rien n'est
--    cree si un cachet physique non retire de ce service existe deja.
-- =====================================================================
DO $$
DECLARE
  v_resp uuid; v_role text; v_types text[]; v_note text;
  v_org text := coalesce((SELECT nullif(btrim(s.raison_sociale), '') FROM public.societe s ORDER BY s.modifie_le DESC NULLS LAST LIMIT 1),
                         'KOGON MINING SARL');
BEGIN
  IF EXISTS (SELECT 1 FROM public.documents_cachets c
              WHERE c.type_cachet = 'physique' AND lower(c.service) = lower('Direction generale') AND c.retire_le IS NULL) THEN
    RETURN;
  END IF;
  SELECT p.id, p.role::text INTO v_resp, v_role
    FROM auth.users u JOIN public.profiles p ON p.id = u.id
   WHERE lower(u.email) = lower('dg@sigtb.infranetgn.com') AND p.status = 'active'
   LIMIT 1;
  SELECT coalesce(array_agg(DISTINCT m.code ORDER BY m.code), '{}'::text[]) INTO v_types
    FROM public.v_documents_modeles_courants m
   WHERE EXISTS (SELECT 1 FROM public.documents_circuits ci
                  WHERE ci.modele_code = m.code AND ci.modele_version = m.version
                    AND ci.actif AND ci.cachet = 'physique');
  IF v_resp IS NULL THEN
    v_note := 'Compte dg@sigtb.infranetgn.com introuvable ou inactif lors de la migration D-155 : cachet inactif, '
           || 'designer le responsable dans Parametres pour l''activer.';
  ELSIF v_role IS DISTINCT FROM 'director' THEN
    v_note := 'Responsable de role ' || v_role || ' (attendu : director) : a verifier.';
  END IF;
  v_note := concat_ws(' ', v_note, 'Tampon materiel : aucune image ; le papier tamponne revient par le retour controle du document.');
  PERFORM set_config('sigtb.motif_cachet', 'creation initiale D-155 (cachet physique de la Direction generale)', true);
  INSERT INTO public.documents_cachets (libelle, organisation, service, responsable, types_documents, valide_du, valide_au,
                                        actif, type_cachet, note)
  VALUES ('Cachet physique - Direction generale', v_org, 'Direction generale', v_resp, v_types, current_date, NULL,
          v_resp IS NOT NULL, 'physique', v_note);
  PERFORM set_config('sigtb.motif_cachet', '', true);
END $$;
