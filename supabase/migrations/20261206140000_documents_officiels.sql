/*
  # Documents officiels branches sur leurs donnees (D-175)

  Les six documents officiels de D-144 restes « a brancher » (modele
  version 1 inactif, sans source, migration 20261201140000) recoivent une
  version 2 ACTIVE alimentee par les sources VALIDEES de leur module
  proprietaire. La version 1 reste en base, inactive. ETAT-PROD-MOIS reste
  desactive (remplace par ETAT-MENS-PROD, D-146).

  Additive et idempotente : aucune table metier ecrite, aucune migration
  existante modifiee. Fonctions internes de donnees (service_role), puis
  trois fonctions reprises depuis leur DERNIERE definition, seul le point
  indique change :
  - `document_donnees` (20261202110000_tonnage_net_sigtb) : six branches ;
  - `generer_document` (20261130090000_documents_reprise) : un seul
    document actif par modele et par objet pour les documents de ce lot
    (une erreur se renvoie en correction puis corriger_document) ;
  - `generer_document_periode` (20261201160000_etat_mensuel_production) :
    un seul rapport journalier par site et par jour, un seul etat Neemba
    par perimetre et par periode.

  | Document     | Source (validee seulement)                               | Circuit (D-144)                              |
  |--------------|----------------------------------------------------------|----------------------------------------------|
  | RAPPORT-JOUR | voyages ACCEPTED / CLOSED du jour, pointages des fiches  | chef d'exploitation, puis DG (cachet phys.)  |
  |              | validees, immobilisations, evenements des postes clos    |                                              |
  | FACT-CBG     | facture emise (D-029), lignes, rotations facturables de  | comptable, puis DG (cachet physique)         |
  |              | la reconciliation, releve CBG, ticket, km valides         |                                              |
  | PV-INV       | fiche FINV validee ou inventaire de cuve valide (D-041)  | logisticien, puis comptable                  |
  | BON-CMD      | bon de commande soumis ou au-dela (D-053)                | logisticien, comptable, DG (cachet physique) |
  | ORDRE-PAIE   | bon a payer approuve ou execute (D-055) : facture du     | logisticien, comptable, DG (cachet physique) |
  |              | loueur controlee ou bon de commande recu et receptions   |                                              |
  | ETAT-NEEMBA  | engins loues : heures des fiches validees, immobilisa-   | chef de maintenance, puis DG (cachet phys.)  |
  |              | tions, interventions du loueur, factures du loueur       |                                              |

  Cachet physique : exige a l'etape du directeur general sur chaque document
  qu'il signe (consigne du lot ; parametrable par definir_circuit_modele).
  Aucune valeur n'est estimee : une source absente donne une valeur nulle ;
  une periode ou un objet sans donnee validee est refuse.
*/

-- =====================================================================
-- 1. Donnees des documents (fonctions internes, service_role)
-- =====================================================================

-- 1.1 Rapport journalier de production : un site, un jour.
CREATE OR REPLACE FUNCTION public.rapport_journalier_donnees(
  p_site uuid, p_jour date, p_sections jsonb,
  OUT o_corps jsonb, OUT o_nb integer)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_prod jsonb; v_nb_rot integer;
  v_engins jsonb; v_nb_eng integer; v_heures numeric;
  v_immo jsonb; v_nb_immo integer; v_h_immo numeric;
  v_evts jsonb; v_nb_evts integer;
  v_d0 timestamptz := (p_jour::timestamp AT TIME ZONE 'UTC');
  v_d1 timestamptz := ((p_jour + 1)::timestamp AT TIME ZONE 'UTC');
BEGIN
  -- Rotations et tonnes : memes regles que l'etat mensuel (D-146), sur un jour.
  SELECT x.o_corps, x.o_nb INTO v_prod, v_nb_rot
    FROM public.etat_mensuel_production_donnees(p_site, p_jour, p_jour, p_sections) x;

  -- Engins : pointages des fiches VALIDEES (ou archivees apres validation).
  SELECT coalesce(jsonb_agg(e.j ORDER BY e.tri), '[]'::jsonb), count(*)::integer, sum(e.h)
    INTO v_engins, v_nb_eng, v_heures
    FROM (
      SELECT coalesce(v.registration, '~') AS tri, sum(p.heures_marche) AS h,
             jsonb_build_object(
               'engin', v.registration,
               'operateurs', string_agg(DISTINCT p.operateur, ', '),
               'index_debut', min(p.index_debut), 'index_fin', max(p.index_fin),
               'heures_marche', sum(p.heures_marche),
               'fiches', string_agg(DISTINCT fi.numero, ', ')) AS j
        FROM public.pointages_engins p
        JOIN public.fiches_terrain fi ON fi.id = p.fiche_id
        LEFT JOIN public.vehicles v ON v.id = p.vehicle_id
       WHERE fi.site_id = p_site AND fi.date_fiche = p_jour AND fi.etat IN ('validee', 'archivee')
       GROUP BY p.vehicle_id, v.registration) e;

  -- Immobilisations des engins du site qui chevauchent le jour (hors annulees).
  SELECT coalesce(jsonb_agg(i.j ORDER BY i.debut), '[]'::jsonb), count(*)::integer, sum(i.h)
    INTO v_immo, v_nb_immo, v_h_immo
    FROM (
      SELECT im.debut,
             round((extract(epoch FROM least(coalesce(im.fin, now()), v_d1) - greatest(im.debut, v_d0)) / 3600)::numeric, 2) AS h,
             jsonb_build_object(
               'engin', v.registration,
               'debut', to_char(im.debut AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
               'fin', to_char(im.fin AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
               'cause', im.cause, 'imputation', im.imputation, 'statut', im.statut,
               'heures_jour', round((extract(epoch FROM least(coalesce(im.fin, now()), v_d1) - greatest(im.debut, v_d0)) / 3600)::numeric, 2)) AS j
        FROM public.immobilisations im
        JOIN public.vehicles v ON v.id = im.vehicle_id
       WHERE v.site_id = p_site AND im.statut <> 'annulee'
         AND im.debut < v_d1 AND coalesce(im.fin, now()) > v_d0
         AND least(coalesce(im.fin, now()), v_d1) > greatest(im.debut, v_d0)) i;

  -- Evenements des postes CLOS ou VALIDES du jour.
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'survenu_le', to_char(ev.survenu_le AT TIME ZONE 'UTC', 'HH24:MI'),
           'poste', w.display_name, 'categorie', ev.categorie, 'description', ev.description,
           'engin', (SELECT v.registration FROM public.vehicles v WHERE v.id = ev.vehicle_id))
           ORDER BY ev.survenu_le, ev.id), '[]'::jsonb), count(*)::integer
    INTO v_evts, v_nb_evts
    FROM public.postes po
    JOIN public.postes_evenements ev ON ev.poste_id = po.id
    LEFT JOIN public.work_shifts w ON w.id = po.shift_id
   WHERE po.site_id = p_site AND po.date_poste = p_jour AND po.statut IN ('cloture', 'valide');

  o_nb := coalesce(v_nb_rot, 0) + coalesce(v_nb_eng, 0);
  o_corps := jsonb_build_object(
    'tableaux',
      coalesce((SELECT jsonb_agg(t ORDER BY n) FROM jsonb_array_elements(coalesce(v_prod -> 'tableaux', '[]'::jsonb)) WITH ORDINALITY AS x(t, n)
                 WHERE jsonb_array_length(coalesce(t -> 'colonnes', '[]'::jsonb)) > 0), '[]'::jsonb)
      || jsonb_build_array(
        jsonb_build_object('cle', 'engins', 'titre', 'Engins pointes (fiches validees)',
          'colonnes', public.document_colonnes(p_sections, 'engins'), 'lignes', v_engins),
        jsonb_build_object('cle', 'immobilisations', 'titre', 'Immobilisations du jour',
          'colonnes', public.document_colonnes(p_sections, 'immobilisations'), 'lignes', v_immo),
        jsonb_build_object('cle', 'evenements', 'titre', 'Evenements des postes clos',
          'colonnes', public.document_colonnes(p_sections, 'evenements'), 'lignes', v_evts)),
    'totaux', coalesce(v_prod -> 'totaux', '{}'::jsonb) || jsonb_build_object(
      'engins_pointes', coalesce(v_nb_eng, 0), 'heures_marche', v_heures,
      'immobilisations', coalesce(v_nb_immo, 0), 'heures_immobilisation', v_h_immo,
      'evenements', coalesce(v_nb_evts, 0)),
    'notes', coalesce(v_prod -> 'notes', '[]'::jsonb) || jsonb_build_array(
      'Engins : pointages des fiches validees du jour et du site ; une fiche non validee ne compte pas.',
      'Immobilisations : engins du site, hors annulees ; heures comprises dans le jour (UTC), une immobilisation ouverte compte jusqu''a l''heure de generation.',
      'Evenements : postes du jour clos ou valides.'),
    'sources', coalesce(v_prod -> 'sources', '[]'::jsonb) || jsonb_build_array(
      'pointages_engins, fiches_terrain (validee, archivee)', 'immobilisations', 'postes, postes_evenements'));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.rapport_journalier_donnees(uuid, date, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.rapport_journalier_donnees(uuid, date, jsonb) TO service_role;

-- 1.2 Etat contradictoire Neemba : engins loues d'un perimetre sur une periode.
-- Engin loue = registre Flotte : propriete loue ou contrat de location.
CREATE OR REPLACE FUNCTION public.etat_neemba_donnees(
  p_site uuid, p_du date, p_au date, p_sections jsonb,
  OUT o_corps jsonb, OUT o_nb integer)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_t0 timestamptz := (p_du::timestamp AT TIME ZONE 'UTC');
  v_t1 timestamptz := ((p_au + 1)::timestamp AT TIME ZONE 'UTC');
  v_engins jsonb; v_tot jsonb; v_immo jsonb; v_interv jsonb; v_fact jsonb;
  v_nb_loues integer; v_ids uuid[];
BEGIN
  SELECT coalesce(array_agg(v.id), '{}'::uuid[]) INTO v_ids
    FROM public.vehicles v
    LEFT JOIN public.contrats c ON c.id = v.contrat_id
   WHERE (v.propriete = 'loue' OR c.nature = 'location')
     AND (p_site IS NULL OR v.site_id = p_site);
  v_nb_loues := cardinality(v_ids);

  WITH h AS (
    SELECT p.vehicle_id,
           sum(p.heures_marche) FILTER (WHERE fi.etat IN ('validee', 'archivee')) AS valides,
           sum(p.heures_marche) FILTER (WHERE fi.etat NOT IN ('validee', 'archivee')) AS non_valides
      FROM public.pointages_engins p
      JOIN public.fiches_terrain fi ON fi.id = p.fiche_id
     WHERE fi.date_fiche BETWEEN p_du AND p_au
       AND p.vehicle_id = ANY (v_ids)
     GROUP BY p.vehicle_id),
  im AS (
    SELECT x.vehicle_id,
           sum(x.episodes)::integer AS episodes,
           sum(x.heures) FILTER (WHERE x.imputation = 'loueur') AS h_loueur,
           sum(x.heures) FILTER (WHERE x.imputation = 'exploitant') AS h_exploitant,
           sum(x.heures) FILTER (WHERE x.imputation = 'a_determiner') AS h_a_determiner
      FROM public.heures_immobilisation(v_t0, v_t1) x
     WHERE x.vehicle_id = ANY (v_ids)
     GROUP BY x.vehicle_id),
  it AS (
    SELECT i.vehicle_id, count(*)::integer AS demandes,
           count(*) FILTER (WHERE i.statut = 'remise_validee')::integer AS remises_validees
      FROM public.interventions_loueur i
     WHERE i.demande_le >= v_t0 AND i.demande_le < v_t1
       AND i.vehicle_id = ANY (v_ids)
     GROUP BY i.vehicle_id),
  l AS (
    SELECT e.registration, h.valides, h.non_valides, im.episodes, im.h_loueur, im.h_exploitant, im.h_a_determiner,
           it.demandes, it.remises_validees,
           (h.valides IS NOT NULL OR im.episodes IS NOT NULL OR it.demandes IS NOT NULL) AS actif,
           jsonb_build_object(
             'engin', e.registration, 'contrat', c.reference,
             'heures_marche', h.valides, 'heures_non_validees', h.non_valides,
             'immobilisations', im.episodes, 'heures_immo_loueur', im.h_loueur,
             'heures_immo_exploitant', im.h_exploitant, 'heures_immo_a_determiner', im.h_a_determiner,
             'interventions', it.demandes, 'interventions_remises', it.remises_validees) AS j
      FROM public.vehicles e
      LEFT JOIN public.contrats c ON c.id = e.contrat_id
      LEFT JOIN h ON h.vehicle_id = e.id
      LEFT JOIN im ON im.vehicle_id = e.id
      LEFT JOIN it ON it.vehicle_id = e.id
     WHERE e.id = ANY (v_ids))
  SELECT coalesce(jsonb_agg(l.j ORDER BY l.registration), '[]'::jsonb),
         jsonb_build_object(
           'engins_loues', count(*), 'engins_actifs', count(*) FILTER (WHERE l.actif),
           'heures_marche', sum(l.valides), 'heures_non_validees', sum(l.non_valides),
           'immobilisations', sum(l.episodes), 'heures_immo_loueur', sum(l.h_loueur),
           'heures_immo_exploitant', sum(l.h_exploitant), 'heures_immo_a_determiner', sum(l.h_a_determiner),
           'interventions', sum(l.demandes), 'interventions_remises', sum(l.remises_validees)),
         count(*) FILTER (WHERE l.actif)::integer
    INTO v_engins, v_tot, o_nb
    FROM l;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'engin', e.registration,
           'debut', to_char(i.debut AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
           'fin', to_char(i.fin AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
           'cause', i.cause, 'imputation', i.imputation, 'statut', i.statut,
           'reference_loueur', i.reference_loueur,
           'heures_periode', round((extract(epoch FROM least(coalesce(i.fin, now()), v_t1) - greatest(i.debut, v_t0)) / 3600)::numeric, 2))
           ORDER BY i.debut, e.registration), '[]'::jsonb)
    INTO v_immo
    FROM public.immobilisations i
    JOIN public.vehicles e ON e.id = i.vehicle_id AND e.id = ANY (v_ids)
   WHERE i.statut <> 'annulee' AND i.debut < v_t1 AND coalesce(i.fin, now()) > v_t0
     AND least(coalesce(i.fin, now()), v_t1) > greatest(i.debut, v_t0);

  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'numero', i.numero, 'engin', e.registration,
           'demande_le', to_char(i.demande_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
           'prise_en_charge_le', to_char(i.prise_en_charge_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
           'fin_le', to_char(i.fin_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
           'remise_validee_le', to_char(i.remise_validee_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
           'delai_contractuel_h', i.delai_contractuel_heures,
           'delai_prise_en_charge_h', CASE WHEN i.prise_en_charge_le IS NOT NULL
             THEN round((extract(epoch FROM i.prise_en_charge_le - i.demande_le) / 3600)::numeric, 2) END,
           'statut', i.statut)
           ORDER BY i.demande_le, i.numero), '[]'::jsonb)
    INTO v_interv
    FROM public.interventions_loueur i
    JOIN public.vehicles e ON e.id = i.vehicle_id AND e.id = ANY (v_ids)
   WHERE i.demande_le >= v_t0 AND i.demande_le < v_t1;

  -- Factures du loueur controlees (D-032) qui chevauchent la periode, pour
  -- les contrats des engins du perimetre.
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'numero', f.numero_fournisseur, 'contrat', c.reference,
           'periode', to_char(f.periode_debut, 'DD/MM/YYYY') || ' au ' || to_char(f.periode_fin, 'DD/MM/YYYY'),
           'montant_facture', f.montant_ht_facture, 'montant_attendu', f.montant_attendu,
           'ecart', f.ecart_total, 'statut', f.statut)
           ORDER BY f.periode_debut, f.numero_fournisseur), '[]'::jsonb)
    INTO v_fact
    FROM public.factures_fournisseur f
    JOIN public.contrats c ON c.id = f.contrat_id
   WHERE f.statut <> 'saisie'
     AND f.periode_debut <= p_au AND f.periode_fin >= p_du
     AND f.contrat_id IN (SELECT e.contrat_id FROM public.vehicles e WHERE e.id = ANY (v_ids) AND e.contrat_id IS NOT NULL);

  o_corps := jsonb_build_object(
    'tableaux', jsonb_build_array(
      jsonb_build_object('cle', 'engins', 'titre', 'Par engin loue',
        'colonnes', public.document_colonnes(p_sections, 'engins'), 'lignes', v_engins),
      jsonb_build_object('cle', 'immobilisations', 'titre', 'Immobilisations sur la periode',
        'colonnes', public.document_colonnes(p_sections, 'immobilisations'), 'lignes', v_immo),
      jsonb_build_object('cle', 'interventions', 'titre', 'Interventions demandees au loueur',
        'colonnes', public.document_colonnes(p_sections, 'interventions'), 'lignes', v_interv),
      jsonb_build_object('cle', 'factures', 'titre', 'Factures du loueur controlees (D-032)',
        'colonnes', public.document_colonnes(p_sections, 'factures'), 'lignes', v_fact)),
    'totaux', v_tot,
    'engins_loues', v_nb_loues,
    'notes', jsonb_build_array(
      'Engins loues : registre Flotte (propriete loue ou contrat de location) ; un engin non renseigne au registre n''apparait pas.',
      'Heures de marche : pointages des fiches validees de la periode ; heures non validees pour information, jamais comptees.',
      'Immobilisations : hors annulees, heures comprises dans la periode (UTC) par imputation ; une immobilisation ouverte compte jusqu''a l''heure de generation.',
      'Interventions : demandes au loueur de la periode, tous etats ; delai de prise en charge mesure entre la demande et la prise en charge.',
      'Factures : factures du loueur controlees (hors saisie) qui chevauchent la periode ; ecart = facture moins attendu (D-032).'),
    'sources', jsonb_build_array('vehicles (propriete, contrat_id), contrats', 'pointages_engins, fiches_terrain (validee, archivee)',
      'heures_immobilisation, immobilisations', 'interventions_loueur', 'factures_fournisseur'));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.etat_neemba_donnees(uuid, date, date, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.etat_neemba_donnees(uuid, date, date, jsonb) TO service_role;

-- 1.3 Facture CBG : facture (ou avoir) EMISE, ses lignes et, pour une facture
-- issue d'une reconciliation cloturee, chaque rotation facturable avec son
-- ticket, sa ligne de releve CBG et ses kilometres valides.
CREATE OR REPLACE FUNCTION public.facture_cbg_donnees(
  p_facture uuid, p_sections jsonb,
  OUT o_corps jsonb, OUT o_site uuid, OUT o_etat text, OUT o_nb integer)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  f public.factures; c public.contrats; r public.reconciliations;
  v_lignes jsonb; v_rot jsonb; v_tot_rot jsonb; v_origine text;
BEGIN
  SELECT * INTO f FROM public.factures WHERE id = p_facture;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Facture introuvable' USING ERRCODE = 'P0002';
  END IF;
  SELECT * INTO c FROM public.contrats WHERE id = f.contrat_id;
  IF f.reconciliation_id IS NOT NULL THEN
    SELECT * INTO r FROM public.reconciliations WHERE id = f.reconciliation_id;
  END IF;
  SELECT x.numero INTO v_origine FROM public.factures x WHERE x.id = f.facture_origine_id;
  o_site := r.site_depart_id; o_etat := f.statut;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'libelle', l.libelle, 'quantite', l.quantite, 'unite', l.unite,
           'prix_unitaire', l.prix_unitaire, 'montant', l.montant,
           'origine', CASE WHEN f.type = 'avoir' THEN 'avoir'
                           WHEN l.calcul_clause_id IS NOT NULL THEN 'clause contractuelle'
                           WHEN f.reconciliation_id IS NOT NULL THEN 'reconciliation (rotations ci-dessous)'
                           ELSE 'saisie de la facture' END)
           ORDER BY l.ordre, l.id), '[]'::jsonb), count(*)::integer
    INTO v_lignes, o_nb
    FROM public.facture_lignes l WHERE l.facture_id = f.id;

  SELECT coalesce(jsonb_agg(x.j ORDER BY x.date_voyage, x.reference), '[]'::jsonb),
         jsonb_build_object(
           'rotations_facturees', count(*),
           'tonnage_rotations', sum(x.tonnage_base),
           'rotations_sans_ticket', count(*) FILTER (WHERE x.ticket IS NULL),
           'rotations_sans_releve_cbg', count(*) FILTER (WHERE x.releve IS NULL),
           'rotations_sans_km_valide', count(*) FILTER (WHERE x.km IS NULL))
    INTO v_rot, v_tot_rot
    FROM (
      SELECT rl.date_voyage, rl.reference, rl.tonnage_base, rl.ticket,
             rc.reference || ' / ligne ' || rcl.rang AS releve, d.validee_charge_km AS km,
             jsonb_build_object(
               'date', to_char(rl.date_voyage, 'DD/MM/YYYY'), 'voyage', rl.reference,
               'camion', v.registration, 'ticket', rl.ticket,
               'releve_cbg', rc.reference || ' / ligne ' || rcl.rang,
               'net_cbg', rl.net_cbg, 'tonnage_facture', rl.tonnage_base,
               'km_charge', d.validee_charge_km, 'fiche', rl.fiche) AS j
        FROM public.reconciliation_lignes rl
        LEFT JOIN public.vehicles v ON v.id = rl.vehicle_id
        LEFT JOIN public.releves_cbg_lignes rcl ON rcl.id = rl.releve_cbg_ligne_id
        LEFT JOIN public.releves_cbg rc ON rc.id = rcl.releve_id
        LEFT JOIN public.v_distances_voyage d ON d.trip_id = rl.trip_id
       WHERE f.reconciliation_id IS NOT NULL
         AND rl.reconciliation_id = f.reconciliation_id
         AND public.statut_ligne(rl.decision, rl.anomalies) = 'facturable') x;

  o_corps := jsonb_build_object(
    'entete', jsonb_build_array(
      jsonb_build_object('libelle', CASE WHEN f.type = 'avoir' THEN 'Avoir' ELSE 'Facture' END, 'valeur', f.numero),
      jsonb_build_object('libelle', 'Date d''emission', 'valeur', to_char(f.date_emission, 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Echeance', 'valeur', to_char(f.date_echeance, 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Client', 'valeur', c.contrepartie),
      jsonb_build_object('libelle', 'Contrat', 'valeur', c.reference),
      jsonb_build_object('libelle', 'Objet', 'valeur', f.objet),
      jsonb_build_object('libelle', 'Periode', 'valeur',
        to_char(f.periode_debut, 'DD/MM/YYYY') || ' au ' || to_char(f.periode_fin, 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Devise', 'valeur', f.devise),
      jsonb_build_object('libelle', 'Taux de taxe (%)', 'valeur', f.taux_taxe_pct),
      jsonb_build_object('libelle', 'Facture d''origine', 'valeur', v_origine),
      jsonb_build_object('libelle', 'Signee le', 'valeur', to_char(f.signee_le AT TIME ZONE 'UTC', 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Reconciliation', 'valeur', CASE WHEN r.id IS NOT NULL THEN
        to_char(r.periode_debut, 'DD/MM/YYYY') || ' au ' || to_char(r.periode_fin, 'DD/MM/YYYY')
        || ', base ' || r.base_tonnage END)),
    'tableaux', jsonb_build_array(
      jsonb_build_object('cle', 'lignes', 'titre', 'Lignes de la facture',
        'colonnes', public.document_colonnes(p_sections, 'lignes'), 'lignes', v_lignes))
      || CASE WHEN f.reconciliation_id IS NOT NULL THEN jsonb_build_array(
        jsonb_build_object('cle', 'rotations', 'titre', 'Rotations facturees (reconciliation cloturee)',
          'colonnes', public.document_colonnes(p_sections, 'rotations'), 'lignes', v_rot))
         ELSE '[]'::jsonb END,
    'totaux', jsonb_build_object(
      'montant_ht', f.montant_ht, 'montant_taxe', f.montant_taxe, 'montant_ttc', f.montant_ttc,
      'tonnage_facturable', r.tonnage_facturable) || v_tot_rot,
    'observations', f.motif,
    'notes', jsonb_build_array(
      'Facture emise (D-029) : numero definitif attribue a l''emission, signee par le directeur general ; une correction passe par un avoir.',
      'Lignes au tonnage : quantite = tonnage facturable fige a la cloture de la reconciliation, prix = tarif de la version du contrat en vigueur a la fin de la periode.',
      'Rotations : lignes facturables de la reconciliation, avec ticket CBG, ligne du releve officiel CBG rapprochee, net CBG et kilometres en charge valides (sans valeur si absents).'),
    'sources', jsonb_build_array('factures, facture_lignes (D-029)', 'contrats', 'reconciliations, reconciliation_lignes',
      'releves_cbg, releves_cbg_lignes (D-081)', 'v_distances_voyage (D-043)'));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.facture_cbg_donnees(uuid, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.facture_cbg_donnees(uuid, jsonb) TO service_role;

-- 1.4 PV d'inventaire : fiche FINV (magasin et cuves) ou inventaire de cuve
-- du registre carburant (D-041). L'identifiant designe l'un ou l'autre.
CREATE OR REPLACE FUNCTION public.pv_inventaire_donnees(
  p_id uuid, p_sections jsonb,
  OUT o_corps jsonb, OUT o_site uuid, OUT o_etat text, OUT o_source text, OUT o_nb integer)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  fi public.fiches_terrain; ic record;
  v_art jsonb; v_cuv jsonb; v_nb_art integer := 0; v_nb_cuv integer := 0;
  v_ecart_art integer; v_ecart_l numeric; v_entete jsonb; v_tab jsonb := '[]'::jsonb; v_obs text;
BEGIN
  SELECT * INTO fi FROM public.fiches_terrain WHERE id = p_id AND type = 'inventaire';
  IF FOUND THEN
    o_source := 'fiche_inventaire'; o_site := fi.site_id; o_etat := fi.etat; v_obs := fi.note;
    -- Lignes article : quantite comptee lue sur la fiche ; ecart = ajustement
    -- inscrit par inventorier_stock a l'application de la ligne (aucun
    -- mouvement = ecart nul, regle de inventorier_stock).
    SELECT coalesce(jsonb_agg(x.j ORDER BY x.rang), '[]'::jsonb), count(*)::integer,
           count(*) FILTER (WHERE coalesce(x.ecart, 0) <> 0)::integer
      INTO v_art, v_nb_art, v_ecart_art
      FROM (
        SELECT l.rang, mv.quantity AS ecart,
               jsonb_build_object(
                 'rang', l.rang,
                 'article', concat_ws(' - ', si.item_code, si.name),
                 'depot', w.name, 'unite', si.unit_of_measure,
                 'quantite_comptee', public.fiche_val_num(l.donnees, 'quantite_comptee'),
                 'stock_theorique', CASE WHEN l.appliquee_le IS NOT NULL
                   THEN public.fiche_val_num(l.donnees, 'quantite_comptee') - coalesce(mv.quantity, 0) END,
                 'ecart', CASE WHEN l.appliquee_le IS NOT NULL THEN coalesce(mv.quantity, 0) END,
                 'motif', coalesce(mv.motif, l.donnees ->> 'motif')) AS j
          FROM public.fiches_lignes_generiques l
          LEFT JOIN public.stock_items si ON si.id = nullif(l.donnees ->> 'article_id', '')::uuid
          LEFT JOIN public.warehouses w ON w.id = nullif(l.donnees ->> 'depot_id', '')::uuid
          LEFT JOIN LATERAL (
            SELECT m.quantity, m.motif FROM public.stock_movements m
             WHERE l.appliquee_le IS NOT NULL AND m.movement_type = 'adjustment'
               AND m.stock_item_id = si.id AND m.to_warehouse_id = w.id
               AND m.movement_date = l.appliquee_le
             ORDER BY m.id LIMIT 1) mv ON true
         WHERE l.fiche_id = fi.id AND NOT (l.donnees ? 'stockage_id')) x;
    -- Lignes cuve : inventaire du registre carburant cree a l'application.
    SELECT coalesce(jsonb_agg(x.j ORDER BY x.rang), '[]'::jsonb), count(*)::integer, sum(x.ecart)
      INTO v_cuv, v_nb_cuv, v_ecart_l
      FROM (
        SELECT l.rang, i.ecart,
               jsonb_build_object(
                 'rang', l.rang, 'cuve', concat_ws(' - ', s.code, s.libelle),
                 'date_mesure', to_char(i.date_mesure AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
                 'methode', coalesce(i.methode_mesure, l.donnees ->> 'methode'),
                 'volume_mesure', coalesce(i.volume_mesure, public.fiche_val_num(l.donnees, 'volume_mesure')),
                 'solde_theorique', i.solde_theorique, 'ecart', i.ecart, 'statut', i.statut) AS j
          FROM public.fiches_lignes_generiques l
          LEFT JOIN public.inventaires_carburant i ON i.id = l.objet_id
          LEFT JOIN public.stockages_carburant s ON s.id = coalesce(i.stockage_id, nullif(l.donnees ->> 'stockage_id', '')::uuid)
         WHERE l.fiche_id = fi.id AND l.donnees ? 'stockage_id') x;
    v_entete := jsonb_build_array(
      jsonb_build_object('libelle', 'Fiche', 'valeur', fi.numero),
      jsonb_build_object('libelle', 'Date', 'valeur', to_char(fi.date_fiche, 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Site', 'valeur', (SELECT s.name FROM public.sites s WHERE s.id = fi.site_id)),
      jsonb_build_object('libelle', 'Agent', 'valeur', fi.agent),
      jsonb_build_object('libelle', 'Etat de la fiche', 'valeur', fi.etat));
  ELSE
    SELECT i.*, s.code, s.libelle, s.site_id AS stockage_site, pr.full_name AS decideur INTO ic
      FROM public.inventaires_carburant i
      JOIN public.stockages_carburant s ON s.id = i.stockage_id
      LEFT JOIN public.profiles pr ON pr.id = i.decide_par
     WHERE i.id = p_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Inventaire introuvable : fiche FINV ou inventaire de cuve attendu' USING ERRCODE = 'P0002';
    END IF;
    o_source := 'inventaire_carburant'; o_site := ic.stockage_site; o_etat := ic.statut;
    v_obs := coalesce(ic.motif_decision, ic.note);
    v_nb_cuv := 1; v_ecart_l := ic.ecart;
    v_cuv := jsonb_build_array(jsonb_build_object(
      'rang', 1, 'cuve', concat_ws(' - ', ic.code, ic.libelle),
      'date_mesure', to_char(ic.date_mesure AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI'),
      'methode', ic.methode_mesure, 'volume_mesure', ic.volume_mesure,
      'solde_theorique', ic.solde_theorique, 'ecart', ic.ecart, 'statut', ic.statut));
    v_entete := jsonb_build_array(
      jsonb_build_object('libelle', 'Cuve', 'valeur', concat_ws(' - ', ic.code, ic.libelle)),
      jsonb_build_object('libelle', 'Site', 'valeur', (SELECT s.name FROM public.sites s WHERE s.id = ic.stockage_site)),
      jsonb_build_object('libelle', 'Mesure le', 'valeur', to_char(ic.date_mesure AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI "UTC"')),
      jsonb_build_object('libelle', 'Decision', 'valeur', ic.statut),
      jsonb_build_object('libelle', 'Decide par', 'valeur', ic.decideur),
      jsonb_build_object('libelle', 'Decide le', 'valeur', to_char(ic.decide_le AT TIME ZONE 'UTC', 'DD/MM/YYYY HH24:MI "UTC"')));
  END IF;

  o_nb := coalesce(v_nb_art, 0) + coalesce(v_nb_cuv, 0);
  IF coalesce(v_nb_art, 0) > 0 THEN
    v_tab := v_tab || jsonb_build_array(jsonb_build_object('cle', 'articles', 'titre', 'Articles comptes (magasin)',
      'colonnes', public.document_colonnes(p_sections, 'articles'), 'lignes', v_art));
  END IF;
  IF coalesce(v_nb_cuv, 0) > 0 THEN
    v_tab := v_tab || jsonb_build_array(jsonb_build_object('cle', 'cuves', 'titre', 'Cuves mesurees',
      'colonnes', public.document_colonnes(p_sections, 'cuves'), 'lignes', v_cuv));
  END IF;
  o_corps := jsonb_build_object(
    'entete', v_entete,
    'tableaux', v_tab,
    'totaux', jsonb_build_object(
      'articles_comptes', coalesce(v_nb_art, 0), 'articles_en_ecart', coalesce(v_ecart_art, 0),
      'cuves_mesurees', coalesce(v_nb_cuv, 0), 'ecart_litres', v_ecart_l),
    'observations', v_obs,
    'notes', jsonb_build_array(
      'Magasin : quantite comptee lue sur la fiche FINV validee ; ecart = ajustement inscrit au registre des stocks a la validation (D-044), aucun mouvement = ecart nul.',
      'Cuve : volume mesure, solde theorique fige a la saisie et ecart du registre carburant (D-041), avec la decision de l''inventaire.',
      'Aucune valorisation : le prix des articles n''est pas fige a l''inventaire.'),
    'sources', CASE WHEN o_source = 'fiche_inventaire'
      THEN jsonb_build_array('fiches_terrain (inventaire), fiches_lignes_generiques (D-170)', 'stock_movements (D-044)', 'inventaires_carburant (D-041)')
      ELSE jsonb_build_array('inventaires_carburant, stockages_carburant (D-041)') END);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.pv_inventaire_donnees(uuid, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.pv_inventaire_donnees(uuid, jsonb) TO service_role;

-- 1.5 Bon de commande (D-053) : en-tete fournisseur, articles, quantites
-- commandees et recues, totaux calcules par le serveur a l'enregistrement.
CREATE OR REPLACE FUNCTION public.bon_commande_officiel_donnees(
  p_bon uuid, p_sections jsonb,
  OUT o_corps jsonb, OUT o_site uuid, OUT o_etat text, OUT o_nb integer)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_r record; v_lignes jsonb;
BEGIN
  SELECT po.*, su.supplier_number, su.company_name, su.address AS su_adresse, su.ville AS su_ville, su.pays AS su_pays,
         su.identifiant_fiscal, su.registre_commerce, su.payment_terms,
         w.name AS depot, w.site_id AS depot_site,
         (SELECT pr.full_name FROM public.profiles pr WHERE pr.id = coalesce(po.decide_par, po.approved_by)) AS approbateur,
         (SELECT pr.full_name FROM public.profiles pr WHERE pr.id = coalesce(po.soumis_par, po.requested_by)) AS demandeur
    INTO v_r
    FROM public.purchase_orders po
    JOIN public.suppliers su ON su.id = po.supplier_id
    LEFT JOIN public.warehouses w ON w.id = po.warehouse_id
   WHERE po.id = p_bon;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bon de commande introuvable' USING ERRCODE = 'P0002';
  END IF;
  o_site := v_r.depot_site; o_etat := v_r.status;
  SELECT coalesce(jsonb_agg(jsonb_build_object(
           'code', si.item_code, 'designation', coalesce(it.item_description, si.name),
           'quantite', it.quantity, 'unite', si.unit_of_measure,
           'prix_unitaire', it.unit_price, 'montant', it.total_price,
           'quantite_recue', it.quantity_received) ORDER BY it.created_at, it.id), '[]'::jsonb),
         count(*)::integer
    INTO v_lignes, o_nb
    FROM public.purchase_order_items it
    LEFT JOIN public.stock_items si ON si.id = it.stock_item_id
   WHERE it.purchase_order_id = v_r.id;
  o_corps := jsonb_build_object(
    'entete', jsonb_build_array(
      jsonb_build_object('libelle', 'Bon de commande', 'valeur', v_r.po_number),
      jsonb_build_object('libelle', 'Date', 'valeur', to_char(v_r.po_date, 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Fournisseur', 'valeur', concat_ws(' - ', v_r.supplier_number, v_r.company_name)),
      jsonb_build_object('libelle', 'Adresse', 'valeur', nullif(concat_ws(', ', v_r.su_adresse, v_r.su_ville, v_r.su_pays), '')),
      jsonb_build_object('libelle', 'NIF', 'valeur', v_r.identifiant_fiscal),
      jsonb_build_object('libelle', 'RCCM', 'valeur', v_r.registre_commerce),
      jsonb_build_object('libelle', 'Conditions de paiement', 'valeur', v_r.payment_terms),
      jsonb_build_object('libelle', 'Depot de livraison', 'valeur', v_r.depot),
      jsonb_build_object('libelle', 'Livraison prevue', 'valeur', to_char(v_r.expected_delivery_date, 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Demandeur', 'valeur', v_r.demandeur),
      jsonb_build_object('libelle', 'Soumis le', 'valeur', to_char(v_r.soumis_le AT TIME ZONE 'UTC', 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Approuve par', 'valeur', v_r.approbateur),
      jsonb_build_object('libelle', 'Approuve le', 'valeur', to_char(coalesce(v_r.decide_le, v_r.approved_at) AT TIME ZONE 'UTC', 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Etat', 'valeur', v_r.status)),
    'tableaux', jsonb_build_array(jsonb_build_object(
      'cle', 'articles', 'titre', 'Articles commandes',
      'colonnes', public.document_colonnes(p_sections, 'articles'), 'lignes', v_lignes)),
    'totaux', jsonb_build_object('lignes', o_nb, 'sous_total', v_r.subtotal, 'taxes', v_r.tax_amount, 'total', v_r.total_amount),
    'observations', v_r.notes,
    'notes', jsonb_build_array(
      'Totaux calcules par le serveur a l''enregistrement du bon (D-053) ; prix unitaires et taxes saisis.',
      'Quantite recue : receptions enregistrees a la date du document.'),
    'sources', jsonb_build_array('purchase_orders, purchase_order_items (D-053)', 'suppliers', 'warehouses', 'stock_items'));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.bon_commande_officiel_donnees(uuid, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.bon_commande_officiel_donnees(uuid, jsonb) TO service_role;

-- 1.6 Ordre de paiement : bon a payer (D-055) APPROUVE ou EXECUTE, rapproche
-- de sa piece : facture du loueur controlee (D-032) ou bon de commande recu
-- et ses receptions (D-053). SIGTB n'execute aucun paiement.
CREATE OR REPLACE FUNCTION public.ordre_paiement_donnees(
  p_paiement uuid, p_sections jsonb,
  OUT o_corps jsonb, OUT o_site uuid, OUT o_etat text, OUT o_nb integer)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  p public.paiements_fournisseur; ra record;
  v_rappro jsonb; v_lignes jsonb; v_decideur text; v_proposant text;
BEGIN
  SELECT * INTO p FROM public.paiements_fournisseur WHERE id = p_paiement;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Bon a payer introuvable' USING ERRCODE = 'P0002';
  END IF;
  o_etat := p.statut;
  SELECT pr.full_name INTO v_decideur FROM public.profiles pr WHERE pr.id = p.decide_par;
  SELECT pr.full_name INTO v_proposant FROM public.profiles pr WHERE pr.id = p.propose_par;
  SELECT * INTO ra FROM public.reste_a_payer(p.facture_fournisseur_id, p.purchase_order_id);

  IF p.facture_fournisseur_id IS NOT NULL THEN
    SELECT jsonb_build_array(jsonb_build_object(
             'piece', 'Facture du loueur', 'reference', f.numero_fournisseur,
             'date', to_char(f.date_facture, 'DD/MM/YYYY'),
             'detail', 'Contrat ' || c.reference || ', periode du ' || to_char(f.periode_debut, 'DD/MM/YYYY')
                       || ' au ' || to_char(f.periode_fin, 'DD/MM/YYYY') || ', controle : ' || f.statut,
             'montant', coalesce(f.montant_ttc_facture, f.montant_ht_facture)))
           || coalesce((SELECT jsonb_agg(jsonb_build_object(
                'piece', 'Regularisation (' || g.mode || ')', 'reference', g.reference,
                'date', to_char(g.date_regularisation, 'DD/MM/YYYY'), 'detail', g.note, 'montant', -g.montant)
                ORDER BY g.date_regularisation, g.id)
                FROM public.regularisations_fournisseur g WHERE g.facture_id = f.id), '[]'::jsonb)
      INTO v_rappro
      FROM public.factures_fournisseur f JOIN public.contrats c ON c.id = f.contrat_id
     WHERE f.id = p.facture_fournisseur_id;
    SELECT coalesce(jsonb_agg(jsonb_build_object(
             'libelle', l.libelle, 'engin', v.registration,
             'quantite_facturee', coalesce(l.quantite_facturee, l.heures_facturees),
             'quantite_attendue', coalesce(l.quantite_attendue, l.heures_attendues),
             'montant_facture', l.montant_facture, 'montant_attendu', l.montant_attendu,
             'ecart', l.ecart) ORDER BY l.libelle, l.id), '[]'::jsonb), count(*)::integer
      INTO v_lignes, o_nb
      FROM public.factures_fournisseur_lignes l LEFT JOIN public.vehicles v ON v.id = l.vehicle_id
     WHERE l.facture_id = p.facture_fournisseur_id;
  ELSE
    SELECT w.site_id INTO o_site
      FROM public.purchase_orders po LEFT JOIN public.warehouses w ON w.id = po.warehouse_id
     WHERE po.id = p.purchase_order_id;
    SELECT jsonb_build_array(jsonb_build_object(
             'piece', 'Bon de commande', 'reference', po.po_number,
             'date', to_char(po.po_date, 'DD/MM/YYYY'), 'detail', 'Etat : ' || po.status,
             'montant', po.total_amount))
           || coalesce((SELECT jsonb_agg(jsonb_build_object(
                'piece', 'Reception', 'reference', d.delivery_number,
                'date', to_char(d.delivery_date, 'DD/MM/YYYY'),
                'detail', 'Bon de livraison ' || coalesce(d.bon_livraison, 'non renseigne'),
                'montant', (SELECT sum(rl.quantite_recue * it.unit_price)
                              FROM public.receptions_achat_lignes rl
                              JOIN public.purchase_order_items it ON it.id = rl.po_item_id
                             WHERE rl.delivery_id = d.id))
                ORDER BY d.delivery_date, d.delivery_number)
                FROM public.deliveries d WHERE d.purchase_order_id = po.id AND d.annule_le IS NULL), '[]'::jsonb)
      INTO v_rappro
      FROM public.purchase_orders po WHERE po.id = p.purchase_order_id;
    SELECT coalesce(jsonb_agg(jsonb_build_object(
             'libelle', coalesce(it.item_description, si.name),
             'quantite_facturee', it.quantity, 'quantite_attendue', it.quantity_received,
             'montant_facture', it.total_price, 'montant_attendu', it.quantity_received * it.unit_price)
             ORDER BY it.created_at, it.id), '[]'::jsonb), count(*)::integer
      INTO v_lignes, o_nb
      FROM public.purchase_order_items it LEFT JOIN public.stock_items si ON si.id = it.stock_item_id
     WHERE it.purchase_order_id = p.purchase_order_id;
  END IF;

  o_nb := greatest(coalesce(o_nb, 0), 1);
  o_corps := jsonb_build_object(
    'entete', jsonb_build_array(
      jsonb_build_object('libelle', 'Bon a payer', 'valeur', p.numero),
      jsonb_build_object('libelle', 'Beneficiaire', 'valeur', p.beneficiaire),
      jsonb_build_object('libelle', 'Objet', 'valeur', p.objet),
      jsonb_build_object('libelle', 'Devise', 'valeur', p.devise),
      jsonb_build_object('libelle', 'Montant a payer', 'valeur', p.montant_propose),
      jsonb_build_object('libelle', 'Propose par', 'valeur', v_proposant),
      jsonb_build_object('libelle', 'Propose le', 'valeur', to_char(p.propose_le AT TIME ZONE 'UTC', 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Approuve par', 'valeur', v_decideur),
      jsonb_build_object('libelle', 'Approuve le', 'valeur', to_char(p.decide_le AT TIME ZONE 'UTC', 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Etat', 'valeur', p.statut),
      jsonb_build_object('libelle', 'Execute le', 'valeur', to_char(p.execute_le, 'DD/MM/YYYY')),
      jsonb_build_object('libelle', 'Mode et reference', 'valeur', nullif(concat_ws(' ', p.mode, p.reference_execution), ''))),
    'tableaux', jsonb_build_array(
      jsonb_build_object('cle', 'rapprochement', 'titre', 'Pieces rapprochees',
        'colonnes', public.document_colonnes(p_sections, 'rapprochement'), 'lignes', coalesce(v_rappro, '[]'::jsonb)),
      jsonb_build_object('cle', 'lignes', 'titre',
        CASE WHEN p.facture_fournisseur_id IS NOT NULL THEN 'Lignes de la facture controlees (facture / attendu)'
             ELSE 'Lignes de la commande (commande / recu)' END,
        'colonnes', public.document_colonnes(p_sections, 'lignes'), 'lignes', coalesce(v_lignes, '[]'::jsonb))),
    'totaux', jsonb_build_object(
      'montant_ordre', p.montant_propose, 'montant_execute', p.montant_execute,
      'base_payable', ra.base, 'engage', ra.engage, 'paye', ra.paye, 'reste', ra.reste),
    'observations', p.motif_decision,
    'notes', jsonb_build_array(
      'SIGTB n''execute aucun paiement : le document ordonne le paiement decide (D-055) ; l''execution est saisie apres coup avec sa reference.',
      'Base payable : facture du loueur controlee moins avoirs et deductions, et moins la part reclamee si l''ecart est notifie (D-032) ; ou quantites recues du bon de commande au prix commande plus taxes (D-053).',
      'Achat : la facture du fournisseur n''est pas geree par SIGTB (hors perimetre D-053) ; le rapprochement porte sur la commande et ses receptions.'),
    'sources', jsonb_build_array('paiements_fournisseur, reste_a_payer (D-055)',
      CASE WHEN p.facture_fournisseur_id IS NOT NULL
        THEN 'factures_fournisseur, factures_fournisseur_lignes, regularisations_fournisseur (D-032)'
        ELSE 'purchase_orders, purchase_order_items, deliveries, receptions_achat_lignes (D-053)' END));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.ordre_paiement_donnees(uuid, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.ordre_paiement_donnees(uuid, jsonb) TO service_role;

-- =====================================================================
-- 2. document_donnees (derniere definition : 20261202110000_tonnage_net_sigtb)
--    Branches ajoutees : rapport_journalier et etat_neemba (periode) ;
--    facture_cbg, pv_inventaire, bon_commande_officiel, ordre_paiement
--    (objet). Le reste est inchange.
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
    ELSIF m.jeu_donnees = 'rapport_journalier' THEN
      -- Rapport journalier de production (D-175) : un site, un seul jour,
      -- donnees VALIDEES ; jour sans rotation validee ni pointage valide = refus.
      IF p_site IS NULL THEN
        RAISE EXCEPTION 'Rapport journalier : site obligatoire' USING ERRCODE = '22023';
      END IF;
      IF p_du <> p_au THEN
        RAISE EXCEPTION 'Rapport journalier : la periode doit etre un seul jour' USING ERRCODE = '22023';
      END IF;
      SELECT x.o_corps, x.o_nb INTO v_corps, o_nb
        FROM public.rapport_journalier_donnees(p_site, p_du, m.sections) x;
      IF coalesce(o_nb, 0) = 0 THEN
        RAISE EXCEPTION 'Aucune donnee validee le % : rapport journalier de production non genere',
          to_char(p_du, 'DD/MM/YYYY') USING ERRCODE = 'P0002';
      END IF;
      v_corps := v_corps || jsonb_build_object(
        'jour', to_char(p_du, 'DD/MM/YYYY'),
        'emetteur', (SELECT jsonb_build_object('nom', pr.full_name, 'role', pr.role::text)
                       FROM public.profiles pr WHERE pr.id = auth.uid()));
    ELSIF m.jeu_donnees = 'etat_neemba' THEN
      -- Etat contradictoire Neemba (D-175) : engins loues du perimetre ;
      -- periode sans heure validee, immobilisation ni intervention = refus.
      SELECT x.o_corps, x.o_nb INTO v_corps, o_nb
        FROM public.etat_neemba_donnees(p_site, p_du, p_au, m.sections) x;
      IF coalesce((v_corps ->> 'engins_loues')::integer, 0) = 0 THEN
        RAISE EXCEPTION 'Aucun engin loue dans ce perimetre (registre Flotte : propriete loue ou contrat de location) : etat Neemba non genere'
          USING ERRCODE = 'P0002';
      END IF;
      IF coalesce(o_nb, 0) = 0 THEN
        RAISE EXCEPTION 'Aucune heure validee, immobilisation ni intervention du loueur du % au % : etat Neemba non genere',
          to_char(p_du, 'DD/MM/YYYY'), to_char(p_au, 'DD/MM/YYYY') USING ERRCODE = 'P0002';
      END IF;
      v_corps := (v_corps - 'engins_loues') || jsonb_build_object(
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

  ELSIF p_objet_type = 'facture' AND p_objet_id IS NOT NULL AND m.jeu_donnees = 'facture_cbg' THEN
    -- Facture CBG (D-175) : facture ou avoir emis (etat controle par etats_source).
    SELECT x.o_corps, x.o_site, x.o_etat, x.o_nb INTO v_corps, o_site, o_etat, o_nb
      FROM public.facture_cbg_donnees(p_objet_id, m.sections) x;
    o_source := 'facture';

  ELSIF p_objet_type = 'inventaire' AND p_objet_id IS NOT NULL AND m.jeu_donnees = 'pv_inventaire' THEN
    -- PV d'inventaire (D-175) : fiche FINV validee ou inventaire de cuve valide.
    SELECT x.o_corps, x.o_site, x.o_etat, x.o_source, x.o_nb INTO v_corps, o_site, o_etat, o_source, o_nb
      FROM public.pv_inventaire_donnees(p_objet_id, m.sections) x;
    IF coalesce(o_nb, 0) = 0 THEN
      RAISE EXCEPTION 'Inventaire sans ligne comptee : PV non genere' USING ERRCODE = 'P0002';
    END IF;

  ELSIF p_objet_type = 'bon_commande' AND p_objet_id IS NOT NULL AND m.jeu_donnees = 'bon_commande_officiel' THEN
    -- Bon de commande (D-175) : commande soumise ou au-dela (etats_source).
    SELECT x.o_corps, x.o_site, x.o_etat, x.o_nb INTO v_corps, o_site, o_etat, o_nb
      FROM public.bon_commande_officiel_donnees(p_objet_id, m.sections) x;
    o_source := 'bon_commande';
    IF coalesce(o_nb, 0) = 0 THEN
      RAISE EXCEPTION 'Bon de commande sans ligne : document non genere' USING ERRCODE = 'P0002';
    END IF;

  ELSIF p_objet_type = 'paiement_fournisseur' AND p_objet_id IS NOT NULL AND m.jeu_donnees = 'ordre_paiement' THEN
    -- Ordre de paiement (D-175) : bon a payer approuve ou execute (etats_source).
    SELECT x.o_corps, x.o_site, x.o_etat, x.o_nb INTO v_corps, o_site, o_etat, o_nb
      FROM public.ordre_paiement_donnees(p_objet_id, m.sections) x;
    o_source := 'paiement_fournisseur';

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
-- 3. generer_document (derniere definition : 20261130090000)
--    Ajout : un seul document actif par modele et par objet pour les
--    documents officiels de ce lot (facture, inventaire, bon de commande,
--    bon a payer) ; une erreur se renvoie en correction puis
--    corriger_document, ou s'annule.
-- =====================================================================
CREATE OR REPLACE FUNCTION public.generer_document(
  p_modele text, p_fiche uuid DEFAULT NULL, p_objet_type text DEFAULT NULL,
  p_objet_id uuid DEFAULT NULL, p_motif text DEFAULT NULL, p_vierge boolean DEFAULT false
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  m public.documents_modeles;
  r record;
  v_type text; v_objet uuid; v_hash text; v_existant text;
BEGIN
  IF coalesce(p_vierge, false) THEN
    RAISE EXCEPTION 'Une fiche vierge n''est pas un document : imprimer la fiche numerotee du cycle (creer_fiche puis enregistrer_impression_fiches) ; gabarit de secours non numerote : tracer_impression_vierge'
      USING ERRCODE = '22023';
  END IF;
  SELECT * INTO m FROM public.documents_modeles WHERE code = p_modele AND actif ORDER BY version DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Modele documentaire inconnu' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.has_module_write(m.module) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur le module % requis pour generer ce document', m.module USING ERRCODE = '42501';
  END IF;
  IF m.periodique THEN
    RAISE EXCEPTION 'Le document % porte sur une periode : utiliser generer_document_periode', m.code USING ERRCODE = '22023';
  END IF;

  IF p_fiche IS NOT NULL THEN
    IF m.type_fiche IS NULL THEN
      RAISE EXCEPTION 'Le modele % ne se genere pas depuis une fiche', m.code USING ERRCODE = '22023';
    END IF;
    v_type := NULL; v_objet := NULL;
  ELSIF p_objet_type IS NOT NULL AND p_objet_id IS NOT NULL THEN
    IF m.objet_type IS NULL OR m.objet_type <> p_objet_type THEN
      RAISE EXCEPTION 'Le modele % ne se genere pas depuis un objet de type %', m.code, p_objet_type USING ERRCODE = '22023';
    END IF;
    v_type := p_objet_type; v_objet := p_objet_id;
  ELSE
    RAISE EXCEPTION 'Document sans source : indiquer la fiche ou l''objet du module (fiche vierge : fiche numerotee du cycle, enregistrer_impression_fiches)'
      USING ERRCODE = '22023';
  END IF;

  -- D-175 : un seul document actif par objet pour les documents officiels du lot.
  IF v_objet IS NOT NULL AND m.jeu_donnees IN ('facture_cbg', 'pv_inventaire', 'bon_commande_officiel', 'ordre_paiement') THEN
    SELECT x.document_number || ' (' || x.statut || ')' INTO v_existant FROM public.documents x
     WHERE x.modele_code = m.code AND x.reference_type = v_type AND x.reference_id = v_objet
       AND x.statut NOT IN ('annule', 'remplace')
     ORDER BY x.genere_le DESC LIMIT 1;
    IF FOUND THEN
      RAISE EXCEPTION 'Document % deja emis pour cet objet : % ; le renvoyer en correction puis corriger_document, ou l''annuler', m.code, v_existant
        USING ERRCODE = '23505';
    END IF;
  END IF;

  SELECT * INTO r FROM public.document_donnees(m.code, m.version, p_fiche, v_type, v_objet, NULL, NULL, NULL);
  IF r.o_site IS NOT NULL AND NOT public.site_permis(r.o_site) THEN
    RAISE EXCEPTION 'Source hors de votre perimetre de site' USING ERRCODE = '42501';
  END IF;
  IF r.o_source = 'fiche' AND NOT public.has_module_view(public.fiche_module(m.type_fiche)) THEN
    RAISE EXCEPTION 'Droit de lecture sur le module de la fiche requis' USING ERRCODE = '42501';
  END IF;
  PERFORM public.document_verifier_etat_source(m.code, m.version, r.o_source, r.o_etat);

  v_hash := public.document_hash(r.o_donnees);
  SELECT x.document_number INTO v_existant FROM public.documents x
   WHERE x.modele_code = m.code AND x.hash_contenu = v_hash AND x.statut NOT IN ('annule', 'remplace')
   LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'Document identique deja emis (%) : reimprimer_document pour une copie, corriger_document pour une nouvelle version', v_existant
      USING ERRCODE = '23505';
  END IF;

  RETURN public.document_emettre(m.code, m.version, r.o_donnees, r.o_site, p_fiche, v_type, v_objet,
    NULL, NULL, p_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.generer_document(text, uuid, text, uuid, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.generer_document(text, uuid, text, uuid, text, boolean) TO authenticated;

-- =====================================================================
-- 4. generer_document_periode (derniere definition : 20261201160000)
--    Ajout : un seul rapport journalier par site et par jour, un seul etat
--    Neemba par perimetre et par periode, hors annulation et remplacement.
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
  IF m.jeu_donnees IN ('etat_mensuel_production', 'rapport_journalier', 'etat_neemba') THEN
    SELECT x.document_number || ' (' || x.statut || ')' INTO v_existant FROM public.documents x
     WHERE x.modele_code = m.code AND x.site_id IS NOT DISTINCT FROM p_site
       AND x.periode_du = p_du AND x.periode_au = p_au
       AND x.statut NOT IN ('annule', 'remplace')
     ORDER BY x.genere_le DESC LIMIT 1;
    IF FOUND THEN
      RAISE EXCEPTION '% deja emis pour ce site et cette periode : % ; le renvoyer en correction puis corriger_document, ou l''annuler',
        CASE m.jeu_donnees WHEN 'etat_mensuel_production' THEN 'Etat mensuel'
                           WHEN 'rapport_journalier' THEN 'Rapport journalier'
                           ELSE 'Etat contradictoire Neemba' END,
        v_existant USING ERRCODE = '23505';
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
-- 5. Modeles : version suivante ACTIVE (version max + 1), la version 1
--    « a brancher » reste en base, inactive. Idempotent : rien n'est cree
--    si une version branchee sur le meme jeu de donnees existe deja.
-- =====================================================================
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif, sections,
  cachet_physique_requis, type_fiche, objet_type, jeu_donnees, periodique, etats_source, actif)
SELECT x.code, (SELECT coalesce(max(m.version), 0) + 1 FROM public.documents_modeles m WHERE m.code = x.code),
       x.nom, 'officiel', x.module, x.orientation, x.objectif, x.sections::jsonb, x.cachet, NULL, x.objet_type,
       x.jeu, x.periodique, x.etats::jsonb, true
  FROM (VALUES
   ('RAPPORT-JOUR', 'Rapport journalier de production', 'reports', 'portrait', false, NULL, 'rapport_journalier', true, '{}',
    'Production validee d''un site sur un jour : rotations et tonnes, engins pointes, immobilisations, evenements des postes clos.',
    '[{"type":"entete","champs":["reference","periode","site","emetteur"]},
      {"type":"tableau","cle":"camion","titre":"Par camion","colonnes":[
        {"cle":"libelle","libelle":"Camion"},{"cle":"rotations","libelle":"Rotations"},
        {"cle":"tonnes_declarees","libelle":"Declarees (t)"},{"cle":"tonnes_documentees","libelle":"Documentees CBG (t)"},
        {"cle":"tonnes_retenues","libelle":"Retenues (t)"},{"cle":"sans_ticket","libelle":"Sans ticket"},
        {"cle":"en_anomalie","libelle":"En anomalie"}]},
      {"type":"tableau","cle":"chauffeur","titre":"Par chauffeur","colonnes":[
        {"cle":"libelle","libelle":"Chauffeur"},{"cle":"rotations","libelle":"Rotations"},
        {"cle":"tonnes_declarees","libelle":"Declarees (t)"},{"cle":"tonnes_documentees","libelle":"Documentees CBG (t)"},
        {"cle":"tonnes_retenues","libelle":"Retenues (t)"}]},
      {"type":"tableau","cle":"poste","titre":"Par poste","colonnes":[
        {"cle":"libelle","libelle":"Poste"},{"cle":"rotations","libelle":"Rotations"},
        {"cle":"tonnes_declarees","libelle":"Declarees (t)"},{"cle":"tonnes_documentees","libelle":"Documentees CBG (t)"},
        {"cle":"tonnes_retenues","libelle":"Retenues (t)"}]},
      {"type":"tableau","cle":"destination","titre":"Par destination","colonnes":[
        {"cle":"libelle","libelle":"Destination"},{"cle":"rotations","libelle":"Rotations"},
        {"cle":"tonnes_retenues","libelle":"Retenues (t)"}]},
      {"type":"tableau","cle":"engins","titre":"Engins pointes","colonnes":[
        {"cle":"engin","libelle":"Engin"},{"cle":"operateurs","libelle":"Operateur(s)"},
        {"cle":"index_debut","libelle":"Index debut"},{"cle":"index_fin","libelle":"Index fin"},
        {"cle":"heures_marche","libelle":"Heures de marche"},{"cle":"fiches","libelle":"Fiche(s)"}]},
      {"type":"tableau","cle":"immobilisations","titre":"Immobilisations du jour","colonnes":[
        {"cle":"engin","libelle":"Engin"},{"cle":"debut","libelle":"Debut (UTC)"},{"cle":"fin","libelle":"Fin (UTC)"},
        {"cle":"cause","libelle":"Cause"},{"cle":"imputation","libelle":"Imputation"},{"cle":"statut","libelle":"Etat"},
        {"cle":"heures_jour","libelle":"Heures dans le jour"}]},
      {"type":"tableau","cle":"evenements","titre":"Evenements des postes clos","colonnes":[
        {"cle":"survenu_le","libelle":"Heure (UTC)"},{"cle":"poste","libelle":"Poste"},
        {"cle":"categorie","libelle":"Categorie"},{"cle":"description","libelle":"Description"},{"cle":"engin","libelle":"Engin"}]},
      {"type":"totaux","champs":[
        {"cle":"rotations","libelle":"Rotations validees"},
        {"cle":"tonnes_declarees","libelle":"Tonnes declarees"},
        {"cle":"tonnes_documentees","libelle":"Tonnes documentees (ticket CBG)"},
        {"cle":"tonnes_retenues","libelle":"Tonnes retenues"},
        {"cle":"engins_pointes","libelle":"Engins pointes"},
        {"cle":"heures_marche","libelle":"Heures de marche"},
        {"cle":"immobilisations","libelle":"Immobilisations"},
        {"cle":"heures_immobilisation","libelle":"Heures d''immobilisation"},
        {"cle":"evenements","libelle":"Evenements"},
        {"cle":"rotations_sans_ticket","libelle":"Rotations sans ticket (information)"},
        {"cle":"rotations_en_anomalie","libelle":"Rotations en anomalie (information)"},
        {"cle":"voyages_livres_non_valides","libelle":"Voyages livres non valides (information)"}]},
      {"type":"observations"},{"type":"signatures","source":"circuit"}]'),
   ('FACT-CBG', 'Facture CBG', 'invoices', 'portrait', true, 'facture', 'facture_cbg', false, '{"facture":["emise"]}',
    'Facture emise adressee a CBG ; chaque ligne au tonnage remonte aux rotations facturables de la reconciliation, a leurs tickets et releves CBG.',
    '[{"type":"entete","champs":["reference","facture","emission","echeance","client","contrat","periode","devise"]},
      {"type":"tableau","cle":"lignes","titre":"Lignes de la facture","colonnes":[
        {"cle":"libelle","libelle":"Designation"},{"cle":"quantite","libelle":"Quantite"},{"cle":"unite","libelle":"Unite"},
        {"cle":"prix_unitaire","libelle":"Prix unitaire"},{"cle":"montant","libelle":"Montant HT"},{"cle":"origine","libelle":"Origine"}]},
      {"type":"tableau","cle":"rotations","titre":"Rotations facturees","colonnes":[
        {"cle":"date","libelle":"Date"},{"cle":"voyage","libelle":"Voyage"},{"cle":"camion","libelle":"Camion"},
        {"cle":"ticket","libelle":"Ticket CBG"},{"cle":"releve_cbg","libelle":"Releve CBG"},
        {"cle":"net_cbg","libelle":"Net CBG (t)"},{"cle":"tonnage_facture","libelle":"Tonnage facture (t)"},
        {"cle":"km_charge","libelle":"Km en charge valides"},{"cle":"fiche","libelle":"Fiche"}]},
      {"type":"totaux","champs":[
        {"cle":"montant_ht","libelle":"Montant HT"},{"cle":"montant_taxe","libelle":"Taxe"},{"cle":"montant_ttc","libelle":"Montant TTC"},
        {"cle":"tonnage_facturable","libelle":"Tonnage facturable de la reconciliation (t)"},
        {"cle":"tonnage_rotations","libelle":"Somme des rotations (t)"},
        {"cle":"rotations_facturees","libelle":"Rotations facturees"},
        {"cle":"rotations_sans_ticket","libelle":"Rotations sans ticket"},
        {"cle":"rotations_sans_releve_cbg","libelle":"Rotations sans ligne de releve CBG"},
        {"cle":"rotations_sans_km_valide","libelle":"Rotations sans km valide"}]},
      {"type":"observations"},{"type":"signatures","source":"circuit"}]'),
   ('PV-INV', 'Proces-verbal d''inventaire magasin ou cuve', 'stock', 'portrait', false, 'inventaire', 'pv_inventaire', false,
    '{"fiche_inventaire":["validee","archivee"],"inventaire_carburant":["valide"]}',
    'Resultat d''un inventaire valide de magasin (fiche FINV) ou de cuve (registre carburant) et ecarts constates.',
    '[{"type":"entete","champs":["reference","fiche","date","site","agent"]},
      {"type":"tableau","cle":"articles","titre":"Articles comptes (magasin)","colonnes":[
        {"cle":"rang","libelle":"No"},{"cle":"article","libelle":"Article"},{"cle":"depot","libelle":"Depot"},
        {"cle":"unite","libelle":"Unite"},{"cle":"quantite_comptee","libelle":"Compte"},
        {"cle":"stock_theorique","libelle":"Theorique"},{"cle":"ecart","libelle":"Ecart"},{"cle":"motif","libelle":"Motif"}]},
      {"type":"tableau","cle":"cuves","titre":"Cuves mesurees","colonnes":[
        {"cle":"rang","libelle":"No"},{"cle":"cuve","libelle":"Cuve"},{"cle":"date_mesure","libelle":"Mesure (UTC)"},
        {"cle":"methode","libelle":"Methode"},{"cle":"volume_mesure","libelle":"Mesure (L)"},
        {"cle":"solde_theorique","libelle":"Theorique (L)"},{"cle":"ecart","libelle":"Ecart (L)"},{"cle":"statut","libelle":"Decision"}]},
      {"type":"totaux","champs":[
        {"cle":"articles_comptes","libelle":"Articles comptes"},{"cle":"articles_en_ecart","libelle":"Articles en ecart"},
        {"cle":"cuves_mesurees","libelle":"Cuves mesurees"},{"cle":"ecart_litres","libelle":"Ecart cuves (L)"}]},
      {"type":"observations"},{"type":"signatures","source":"circuit"}]'),
   ('BON-CMD', 'Bon de commande', 'purchases', 'portrait', false, 'bon_commande', 'bon_commande_officiel', false,
    '{"bon_commande":["submitted","approved","partially_received","received","closed"]}',
    'Commande adressee a un fournisseur : articles, quantites, prix et totaux du bon soumis.',
    '[{"type":"entete","champs":["reference","bon","date","fournisseur","depot","livraison_prevue","etat"]},
      {"type":"tableau","cle":"articles","titre":"Articles commandes","colonnes":[
        {"cle":"code","libelle":"Code"},{"cle":"designation","libelle":"Designation"},{"cle":"quantite","libelle":"Quantite"},
        {"cle":"unite","libelle":"Unite"},{"cle":"prix_unitaire","libelle":"Prix unitaire"},{"cle":"montant","libelle":"Montant"},
        {"cle":"quantite_recue","libelle":"Recu"}]},
      {"type":"totaux","champs":[
        {"cle":"lignes","libelle":"Lignes"},{"cle":"sous_total","libelle":"Sous-total"},{"cle":"taxes","libelle":"Taxes"},{"cle":"total","libelle":"Total"}]},
      {"type":"observations"},{"type":"signatures","source":"circuit"}]'),
   ('ORDRE-PAIE', 'Ordre de paiement', 'purchases', 'portrait', false, 'paiement_fournisseur', 'ordre_paiement', false,
    '{"paiement_fournisseur":["approuve","execute"]}',
    'Ordre de payer un bon a payer approuve, rapproche de la facture du loueur controlee ou de la commande et de ses receptions.',
    '[{"type":"entete","champs":["reference","bon_a_payer","beneficiaire","objet","montant","etat"]},
      {"type":"tableau","cle":"rapprochement","titre":"Pieces rapprochees","colonnes":[
        {"cle":"piece","libelle":"Piece"},{"cle":"reference","libelle":"Reference"},{"cle":"date","libelle":"Date"},
        {"cle":"detail","libelle":"Detail"},{"cle":"montant","libelle":"Montant"}]},
      {"type":"tableau","cle":"lignes","titre":"Lignes","colonnes":[
        {"cle":"libelle","libelle":"Designation"},{"cle":"engin","libelle":"Engin"},
        {"cle":"quantite_facturee","libelle":"Quantite facturee ou commandee"},{"cle":"quantite_attendue","libelle":"Quantite attendue ou recue"},
        {"cle":"montant_facture","libelle":"Montant facture ou commande"},{"cle":"montant_attendu","libelle":"Montant attendu ou recu"},
        {"cle":"ecart","libelle":"Ecart"}]},
      {"type":"totaux","champs":[
        {"cle":"montant_ordre","libelle":"Montant de l''ordre"},{"cle":"base_payable","libelle":"Base payable"},
        {"cle":"engage","libelle":"Engage (proposes et approuves)"},{"cle":"paye","libelle":"Deja paye"},
        {"cle":"reste","libelle":"Reste a payer"},{"cle":"montant_execute","libelle":"Montant execute"}]},
      {"type":"observations"},{"type":"signatures","source":"circuit"}]'),
   ('ETAT-NEEMBA', 'Etat contradictoire Neemba', 'maintenance', 'paysage', false, NULL, 'etat_neemba', true, '{}',
    'Etat contradictoire des heures validees, immobilisations et interventions du loueur sur la periode, engin par engin, avec les factures du loueur controlees.',
    '[{"type":"entete","champs":["reference","periode","site","emetteur"]},
      {"type":"tableau","cle":"engins","titre":"Par engin loue","colonnes":[
        {"cle":"engin","libelle":"Engin"},{"cle":"contrat","libelle":"Contrat"},
        {"cle":"heures_marche","libelle":"Heures validees"},{"cle":"heures_non_validees","libelle":"Heures non validees (info)"},
        {"cle":"immobilisations","libelle":"Immobilisations"},{"cle":"heures_immo_loueur","libelle":"Arret imputable loueur (h)"},
        {"cle":"heures_immo_exploitant","libelle":"Arret imputable exploitant (h)"},{"cle":"heures_immo_a_determiner","libelle":"Arret a determiner (h)"},
        {"cle":"interventions","libelle":"Interventions"},{"cle":"interventions_remises","libelle":"Remises validees"}]},
      {"type":"tableau","cle":"immobilisations","titre":"Immobilisations","colonnes":[
        {"cle":"engin","libelle":"Engin"},{"cle":"debut","libelle":"Debut (UTC)"},{"cle":"fin","libelle":"Fin (UTC)"},
        {"cle":"cause","libelle":"Cause"},{"cle":"imputation","libelle":"Imputation"},{"cle":"statut","libelle":"Etat"},
        {"cle":"reference_loueur","libelle":"Reference loueur"},{"cle":"heures_periode","libelle":"Heures sur la periode"}]},
      {"type":"tableau","cle":"interventions","titre":"Interventions du loueur","colonnes":[
        {"cle":"numero","libelle":"Demande"},{"cle":"engin","libelle":"Engin"},{"cle":"demande_le","libelle":"Demandee (UTC)"},
        {"cle":"prise_en_charge_le","libelle":"Prise en charge (UTC)"},{"cle":"fin_le","libelle":"Fin (UTC)"},
        {"cle":"remise_validee_le","libelle":"Remise validee (UTC)"},{"cle":"delai_contractuel_h","libelle":"Delai contractuel (h)"},
        {"cle":"delai_prise_en_charge_h","libelle":"Delai de prise en charge (h)"},{"cle":"statut","libelle":"Etat"}]},
      {"type":"tableau","cle":"factures","titre":"Factures du loueur controlees","colonnes":[
        {"cle":"numero","libelle":"Facture"},{"cle":"contrat","libelle":"Contrat"},{"cle":"periode","libelle":"Periode"},
        {"cle":"montant_facture","libelle":"Facture HT"},{"cle":"montant_attendu","libelle":"Attendu"},
        {"cle":"ecart","libelle":"Ecart"},{"cle":"statut","libelle":"Controle"}]},
      {"type":"totaux","champs":[
        {"cle":"engins_loues","libelle":"Engins loues"},{"cle":"engins_actifs","libelle":"Engins avec donnees"},
        {"cle":"heures_marche","libelle":"Heures validees"},{"cle":"heures_non_validees","libelle":"Heures non validees (information)"},
        {"cle":"immobilisations","libelle":"Immobilisations"},{"cle":"heures_immo_loueur","libelle":"Arret imputable loueur (h)"},
        {"cle":"heures_immo_exploitant","libelle":"Arret imputable exploitant (h)"},{"cle":"heures_immo_a_determiner","libelle":"Arret a determiner (h)"},
        {"cle":"interventions","libelle":"Interventions"},{"cle":"interventions_remises","libelle":"Remises validees"}]},
      {"type":"observations"},{"type":"signatures","source":"circuit"}]')
  ) AS x(code, nom, module, orientation, cachet, objet_type, jeu, periodique, etats, objectif, sections)
 WHERE NOT EXISTS (SELECT 1 FROM public.documents_modeles m WHERE m.code = x.code AND m.jeu_donnees = x.jeu);

-- Circuits (D-144) de la version branchee ; cachet physique du DG sur la
-- facture CBG seulement, comme D-144 (integration D-176).
INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, groupe, role_requis, libelle,
  type_etape, cachet_requis, cachet, obligatoire)
SELECT m.code, m.version, x.ordre, x.ordre, x.role, x.libelle, x.type_etape, x.cachet <> 'aucun', x.cachet, true
  FROM (VALUES
    ('RAPPORT-JOUR', 'rapport_journalier', 1, 'operations_manager', 'Visa du chef d''exploitation', 'visa', 'aucun'),
    ('RAPPORT-JOUR', 'rapport_journalier', 2, 'director', 'Signature du directeur general', 'signature', 'aucun'),
    ('FACT-CBG', 'facture_cbg', 1, 'accountant', 'Visa du comptable', 'visa', 'aucun'),
    ('FACT-CBG', 'facture_cbg', 2, 'director', 'Signature du directeur general', 'signature', 'physique'),
    ('PV-INV', 'pv_inventaire', 1, 'logistician', 'Visa du logisticien', 'visa', 'aucun'),
    ('PV-INV', 'pv_inventaire', 2, 'accountant', 'Visa du comptable', 'visa', 'aucun'),
    ('BON-CMD', 'bon_commande_officiel', 1, 'logistician', 'Visa du logisticien', 'visa', 'aucun'),
    ('BON-CMD', 'bon_commande_officiel', 2, 'accountant', 'Visa du comptable', 'visa', 'aucun'),
    ('BON-CMD', 'bon_commande_officiel', 3, 'director', 'Signature du directeur general', 'signature', 'aucun'),
    ('ORDRE-PAIE', 'ordre_paiement', 1, 'logistician', 'Visa du logisticien', 'visa', 'aucun'),
    ('ORDRE-PAIE', 'ordre_paiement', 2, 'accountant', 'Visa du comptable', 'visa', 'aucun'),
    ('ORDRE-PAIE', 'ordre_paiement', 3, 'director', 'Signature du directeur general', 'signature', 'aucun'),
    ('ETAT-NEEMBA', 'etat_neemba', 1, 'maintenance_chief', 'Visa du chef de maintenance', 'visa', 'aucun'),
    ('ETAT-NEEMBA', 'etat_neemba', 2, 'director', 'Signature du directeur general', 'signature', 'aucun')
  ) AS x(code, jeu, ordre, role, libelle, type_etape, cachet)
  JOIN public.documents_modeles m ON m.code = x.code AND m.jeu_donnees = x.jeu
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

-- ETAT-PROD-MOIS reste inactif (remplace par ETAT-MENS-PROD, D-146) : non touche.
