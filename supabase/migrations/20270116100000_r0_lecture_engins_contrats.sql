/*
  # Lot R0 du recentrage (2026-12-06) : lecture des engins pour les roles
  contrats et finance (D-276, precision de D-275)

  Constat (alignement des tests sur la matrice D-275) : la matrice retire le
  module `vehicles` au charge de contrats et au comptable. Or la table
  `vehicles` n'est lisible que par `has_module_view('vehicles')`
  (politique `lecture_module`, 20261114100000). Toute lecture du cote
  contrats qui passe par un engin sous RLS perd donc ses lignes :
    - politique de lecture de `releves_compteur` (EXISTS sur `vehicles`) :
      le charge de contrats, seul role metier qui valide les distances
      facturees au kilometre (D-033), ne voit plus aucun releve, ni
      `mesures_voyage`, ni l'element « Distance a valider » de
      `mes_validations` (test 112 rouge) ;
    - `realise_engagements` (SECURITY INVOKER, jointure sur `vehicles`) :
      remplissage « non mesurable » pour ce role (test 18).

  Correction : une politique de lecture supplementaire sur `vehicles`, pour
  les roles qui lisent les contrats, les factures ou les couts, bornee au
  perimetre du site comme `lecture_module`. Elle ne donne ni le module
  Flotte (menu, ecrans, ecriture), ni aucune ecriture : D-275 reste
  entiere pour les modules ; seules les lignes d'engins jointes aux pieces
  de contrat et de facturation redeviennent lisibles, comme avant D-275.

  Meme cause, meme regle (lecture seule des pieces de son domaine, bornee
  comme la politique d'origine), relevee par la revue independante du lot :
    - le comptable propose et execute les paiements (`proposer_paiement`,
      ecriture `invoices`) mais ne lit plus les factures du loueur
      (`factures_fournisseur`, lignes, regularisations : lecture par
      `contracts`) ni les bons de commande (`purchase_orders` : lecture par
      `purchases` ou `stock`), donc ni `v_reste_a_payer` : politiques
      `lecture_paiements` pour `has_module_view('invoices')`, le bon de
      commande borne par `bon_commande_permis` comme sa politique `lecture` ;
      les factures du loueur restent bornees par la politique RESTRICTIVE
      `perimetre_site` (D-225, combinee en ET a toute politique permissive) :
      sans site, elles ne sont lues que par un profil global ;
    - le charge de contrats controle les factures Neemba (chaine J2) mais ne
      lit plus les immobilisations (lecture par `maintenance`), d'ou une
      disponibilite sans donnees dans `mesures_loueur` (`fiabilite_engins`,
      SECURITY INVOKER) : politique `lecture_contrats` pour
      `has_module_view('contracts')`, bornee par `vehicule_permis` comme
      `lecture_module`. Le journal des immobilisations garde sa politique
      (module `maintenance`) : le controle du loueur ne le lit pas.
      `disponibilite_engins` (20261213090000, derniere definition, reprise a
      l'identique) decidait « immobilisations non lisibles » sur le seul
      module maintenance : son drapeau suit desormais la RLS (maintenance ou
      contrats), sinon le MTTR sortait calcule alors que DM, DO et arrets
      etaient declares non lisibles (test 120).

  Additive et idempotente : aucune politique existante n'est modifiee.
  Retour arriere : DROP POLICY de chacune des politiques creees ici.
*/

DROP POLICY IF EXISTS lecture_contrats_finance ON public.vehicles;
CREATE POLICY lecture_contrats_finance ON public.vehicles
  FOR SELECT TO authenticated
  USING ((public.has_module_view('contracts') OR public.has_module_view('invoices') OR public.has_module_view('costs'))
         AND public.site_permis(site_id));

COMMENT ON POLICY lecture_contrats_finance ON public.vehicles IS
  'D-276 : lecture des engins (identite, capacite) pour les roles contrats et finance, bornee au site ; '
  'sans module Flotte ni ecriture (D-275).';

DO $$
DECLARE
  t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['factures_fournisseur', 'factures_fournisseur_lignes', 'regularisations_fournisseur'] LOOP
    EXECUTE format('DROP POLICY IF EXISTS lecture_paiements ON public.%I', t);
    EXECUTE format('CREATE POLICY lecture_paiements ON public.%I FOR SELECT TO authenticated
      USING (public.has_module_view(''invoices''))', t);
    EXECUTE format('COMMENT ON POLICY lecture_paiements ON public.%I IS %L', t,
      'D-276 : lecture des factures du loueur par le module factures (paiements), sans ecriture (D-275).');
  END LOOP;
END $$;

DROP POLICY IF EXISTS lecture_paiements ON public.purchase_orders;
CREATE POLICY lecture_paiements ON public.purchase_orders
  FOR SELECT TO authenticated
  USING (public.has_module_view('invoices') AND public.bon_commande_permis(warehouse_id));
COMMENT ON POLICY lecture_paiements ON public.purchase_orders IS
  'D-276 : lecture des bons de commande a payer par le module factures, bornee au depot ; sans module Achats ni ecriture (D-275).';

DROP POLICY IF EXISTS lecture_contrats ON public.immobilisations;
CREATE POLICY lecture_contrats ON public.immobilisations
  FOR SELECT TO authenticated
  USING (public.has_module_view('contracts') AND public.vehicule_permis(vehicle_id));
COMMENT ON POLICY lecture_contrats ON public.immobilisations IS
  'D-276 : lecture des immobilisations pour le controle des factures du loueur (J2), bornee au site ; '
  'sans module Maintenance ni ecriture (D-275).';

-- Reprise de disponibilite_engins (20261213090000), seul changement : v_lit_maint.
CREATE OR REPLACE FUNCTION public.disponibilite_engins(p_debut date, p_fin date, p_site uuid DEFAULT NULL)
RETURNS TABLE (
  vehicle_id uuid, registration text, categorie text, site_id uuid,
  postes integer, heures_requises numeric,
  heures_arret_technique numeric, heures_arret_non_technique numeric, heures_arret_non_classees numeric,
  arrets_non_classes integer, heures_arret_total numeric,
  heures_arret_loueur numeric, heures_arret_exploitant numeric, heures_arret_a_determiner numeric,
  dm_pct numeric, do_pct numeric, indisponibilite_loueur_pct numeric,
  pointages integer, heures_marche numeric, utilisation_pct numeric,
  pannes integer, mtbf_heures numeric, arrets_techniques_clos integer, mttr_heures numeric,
  causes_non_classees text[],
  fiabilite text, raison text, periode text, source text, calcule_le timestamptz)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_t0 timestamptz := p_debut::timestamp AT TIME ZONE 'UTC';
  v_t1 timestamptz := least((p_fin + 1)::timestamp AT TIME ZONE 'UTC', now());
  -- Revue PR #192 : sans lecture des immobilisations (RLS maintenance), aucun
  -- arret n'est visible ; DM et DO seraient de 100 % a tort. Tout ce qui
  -- depend des arrets est alors NULL, avec la raison.
  -- D-276 : les immobilisations sont aussi lisibles par le module contrats
  -- (politique lecture_contrats) ; le drapeau suit la RLS, sinon le MTTR
  -- sortirait calcule alors que le reste serait declare non lisible.
  v_lit_maint boolean := public.has_module_view('maintenance') OR public.has_module_view('contracts') OR public.is_admin();
BEGIN
  IF p_debut IS NULL OR p_fin IS NULL OR p_fin < p_debut THEN
    RAISE EXCEPTION 'Periode invalide' USING ERRCODE = '22023';
  END IF;
  RETURN QUERY
  WITH engins AS (
    SELECT v.id, v.registration, v.vehicle_type, v.site_id
      FROM public.vehicles v
     WHERE v.status::text <> 'sold' AND (p_site IS NULL OR v.site_id = p_site)
  ),
  -- Intervalles des postes, bornes a la periode et a l'heure actuelle.
  intervalles_postes AS (
    SELECT p.site_id,
           tstzrange(greatest(d.debut, v_t0), least(d.debut + d.duree, v_t1)) AS r
      FROM public.postes p
      JOIN public.work_shifts ws ON ws.id = p.shift_id,
      LATERAL (SELECT (p.date_poste + ws.start_time) AT TIME ZONE 'UTC' AS debut,
                      CASE WHEN ws.end_time > ws.start_time THEN ws.end_time - ws.start_time
                           ELSE ws.end_time - ws.start_time + interval '24 hours' END AS duree) d
     WHERE p.date_poste BETWEEN p_debut - 1 AND p_fin
       AND d.debut < v_t1 AND d.debut + d.duree > v_t0
  ),
  requis AS (
    SELECT ip.site_id, count(*)::integer AS nb, range_agg(ip.r) AS mr
      FROM intervalles_postes ip WHERE NOT isempty(ip.r) GROUP BY ip.site_id
  ),
  classes AS (SELECT c.cause, c.classe FROM public.v_classes_causes_arret c),
  immo AS (
    SELECT i.id, i.vehicle_id, i.cause, i.imputation, i.debut, i.fin, i.statut,
           coalesce(cl.classe, 'non_classee') AS classe,
           tstzrange(i.debut, coalesce(i.fin, now())) AS r
      FROM public.immobilisations i
      JOIN engins e ON e.id = i.vehicle_id
      LEFT JOIN classes cl ON cl.cause = i.cause
     WHERE i.statut <> 'annulee' AND i.debut < v_t1 AND coalesce(i.fin, now()) > v_t0
  ),
  arrets AS (
    SELECT im.vehicle_id,
           range_agg(im.r) AS tout,
           range_agg(im.r) FILTER (WHERE im.classe = 'technique') AS tech,
           range_agg(im.r) FILTER (WHERE im.classe = 'non_technique') AS non_tech,
           range_agg(im.r) FILTER (WHERE im.classe = 'non_classee') AS non_cl,
           range_agg(im.r) FILTER (WHERE im.imputation = 'loueur') AS loueur,
           range_agg(im.r) FILTER (WHERE im.imputation = 'exploitant') AS exploitant,
           range_agg(im.r) FILTER (WHERE im.imputation = 'a_determiner') AS a_det,
           count(*) FILTER (WHERE im.classe = 'non_classee')::integer AS nb_non_cl,
           array_agg(DISTINCT im.cause) FILTER (WHERE im.classe = 'non_classee') AS causes_nc,
           count(*) FILTER (WHERE im.cause = 'panne' AND im.debut >= v_t0)::integer AS pannes,
           count(*) FILTER (WHERE im.cause = 'panne' AND im.debut >= v_t0 AND im.statut = 'cloturee')::integer AS clos,
           avg(extract(epoch FROM im.fin - im.debut) / 3600)
             FILTER (WHERE im.cause = 'panne' AND im.debut >= v_t0 AND im.statut = 'cloturee') AS mttr
      FROM immo im GROUP BY im.vehicle_id
  ),
  marche AS (
    SELECT pe.vehicle_id, count(*)::integer AS nb, sum(pe.heures_marche) AS heures
      FROM public.pointages_engins pe
      JOIN public.fiches_terrain fi ON fi.id = pe.fiche_id
      JOIN engins e ON e.id = pe.vehicle_id
     WHERE fi.etat IN ('validee', 'archivee') AND fi.date_fiche BETWEEN p_debut AND p_fin
     GROUP BY pe.vehicle_id
  ),
  calc AS (
    SELECT e.id, e.registration, e.vehicle_type, e.site_id, rq.nb,
           public.heures_intervalles(rq.mr) AS h_req,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.tech), 0) END AS h_tech,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.non_tech), 0) END AS h_non_tech,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.non_cl), 0) END AS h_non_cl,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.tout), 0) END AS h_tout,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.loueur), 0) END AS h_loueur,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.exploitant), 0) END AS h_exploitant,
           CASE WHEN rq.mr IS NOT NULL AND v_lit_maint THEN coalesce(public.heures_intervalles(rq.mr * a.a_det), 0) END AS h_a_det,
           coalesce(a.nb_non_cl, 0) AS nb_non_cl, a.causes_nc,
           CASE WHEN v_lit_maint THEN coalesce(a.pannes, 0) END AS pannes,
           CASE WHEN v_lit_maint THEN coalesce(a.clos, 0) END AS clos, a.mttr,
           coalesce(m.nb, 0) AS nb_pt, m.heures AS h_marche
      FROM engins e
      LEFT JOIN requis rq ON rq.site_id = e.site_id
      LEFT JOIN arrets a ON a.vehicle_id = e.id
      LEFT JOIN marche m ON m.vehicle_id = e.id
  )
  SELECT c.id, c.registration, c.vehicle_type, c.site_id,
         coalesce(c.nb, 0), round(c.h_req, 2),
         round(c.h_tech, 2), round(c.h_non_tech, 2), round(c.h_non_cl, 2), c.nb_non_cl, round(c.h_tout, 2),
         round(c.h_loueur, 2), round(c.h_exploitant, 2), round(c.h_a_det, 2),
         CASE WHEN c.h_req > 0 AND c.h_tech IS NOT NULL THEN round(greatest(0, 1 - c.h_tech / c.h_req) * 100, 1) END,
         CASE WHEN c.h_req > 0 AND c.h_tout IS NOT NULL THEN round(greatest(0, 1 - c.h_tout / c.h_req) * 100, 1) END,
         CASE WHEN c.h_req > 0 AND c.h_loueur IS NOT NULL THEN round(c.h_loueur / c.h_req * 100, 1) END,
         c.nb_pt, round(c.h_marche, 2),
         CASE WHEN c.h_marche IS NOT NULL AND c.h_req - c.h_tout > 0 THEN round(c.h_marche / (c.h_req - c.h_tout) * 100, 1) END,
         c.pannes,
         CASE WHEN c.pannes > 0 AND c.h_marche IS NOT NULL THEN round(c.h_marche / c.pannes, 1) END,
         c.clos,
         round(c.mttr::numeric, 1),
         coalesce(c.causes_nc, ARRAY[]::text[]),
         CASE WHEN NOT v_lit_maint OR NOT coalesce(c.h_req > 0, false) THEN 'sans_donnees'
              WHEN c.nb_non_cl > 0 OR c.h_marche IS NULL THEN 'partielle'
              ELSE 'mesure' END,
         nullif(concat_ws(' ; ',
           CASE WHEN NOT v_lit_maint THEN 'immobilisations non lisibles avec vos droits : arrets, DM, DO, utilisation, MTBF et MTTR non calculables' END,
           CASE WHEN c.site_id IS NULL THEN 'engin sans site : aucun poste de rattachement, DM et DO non calculables'
                WHEN NOT coalesce(c.h_req > 0, false) THEN 'aucun poste sur le site de l''engin dans la periode (non saisi ou non lisible avec vos droits) : DM et DO non calculables' END,
           CASE WHEN c.nb_non_cl > 0 THEN c.nb_non_cl || ' arret(s) de cause non classee (' || array_to_string(c.causes_nc, ', ')
                || ') exclu(s) de la DM : classement a parametrer' END,
           CASE WHEN c.h_marche IS NULL THEN 'aucun pointage valide : heures de marche, utilisation et MTBF non calculables' END,
           CASE WHEN c.h_marche IS NOT NULL AND c.pannes = 0 THEN 'aucune panne (cause panne) commencee dans la periode : MTBF non calculable' END,
           CASE WHEN c.clos = 0 AND c.pannes > 0 THEN 'aucune panne cloturee : MTTR non calculable' END), ''),
         to_char(p_debut, 'DD/MM/YYYY') || ' au ' || to_char(p_fin, 'DD/MM/YYYY'),
         'postes et work_shifts (heures requises) ; immobilisations et classes_causes_arret (arrets) ; pointages_engins des fiches validees (heures de marche)',
         now()
    FROM calc c
   ORDER BY c.registration;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.disponibilite_engins(date, date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.disponibilite_engins(date, date, uuid) TO authenticated, service_role;
