/*
  # T5-05, T5-07 : cout par engin et ratios unitaires (D-197 proposee)

  Constat (doc 15 sections 2 et 6, doc 12 K-66 a K-69, doc 07 C3) : aucun
  cout par engin ; l'ecran « Cout direct par tonne » additionne des montants
  de devises differentes, des prix de pleins saisis et des ordres de travail
  sans devise, rapportes au tonnage livre (non retenu).

  1. `couts_engin(debut, fin, site)` : une ligne par engin, poste de cout,
     nature et devise :
     - poste : location, carburant, pneus, maintenance, couts_directs,
       budget ;
     - nature : reel, contractuel, estime, budgete (doc 12 section 1 ;
       aucune valeur estimee n'est produite) ;
     - statut : mesure (montant connu), sans_objet (poste qui ne s'applique
       pas ou aucun mouvement enregistre), non_calculable (raison) ;
     - base : HT ou TTC du montant.
     Regles (aucune cle de repartition inventee, aucune devise supposee) :
     - location : lignes, portant l'engin, des factures du loueur controlees
       (controlee, notifiee, regularisee, conforme) dont la periode est
       incluse dans la periode demandee ; reel = montant facture (HT, non
       calculable si la facture porte une regularisation, qui n'est pas
       ventilee par engin),
       contractuel = montant attendu du controle. Engin loue sans telle
       facture, facture a cheval ou non controlee : non calculable. Ligne
       sans engin : non imputee (aucune cle), listee sans engin.
     - carburant : litres des distributions validees (non annulees) ; methode
       de valorisation non decidee et devise non enregistree (doc 15
       section 7) : non calculable des qu'un litre est distribue.
     - pneus : imputation d'un cout de pneu a ses montages non decidee (doc 15
       section 4.2) et devise non portee : non calculable si un montage
       couvre la periode.
     - maintenance a la charge de KOGON : sorties de stock vers l'engin ou
       ses ordres de travail, couts des ordres ; devise du registre non
       consignee (doc 15 section 7) : non calculable s'il y en a.
     - autres factures : lignes fournisseur rattachees a l'engin d'un contrat
       de nature autre que location ; poste distinct, memes regles ; jamais
       ignorees ni additionnees a la location (revue de la PR #192).
     - couts directs : `costs` enregistres de l'engin, par devise (TTC saisi,
       D-082) ; un cout reprenant une facture du loueur est exclu (deja compte
       par ses lignes), un cout reprenant un bon de commande compte (le bon
       n'est impute a aucun engin ailleurs) ; sans devise : non calculable.
     - « sans objet » (aucun mouvement) seulement pour un lecteur au
       perimetre global ; un lecteur limite a son site ne voit pas les
       mouvements d'autres sites : non calculable, raison dite.
     - budget : aucun budget par engin (doc 15 section 6, P2).
     SECURITY INVOKER ; une source non lisible est dite non lisible, jamais 0.
  2. `ratios_couts_engin(debut, fin, site)` : par engin et devise, total
     reel (NULL si un poste est non calculable ou si les bases HT et TTC se
     melent), km valides, heures productives, rotations terminees, tonnes
     retenues ; cout par km, par heure productive, par rotation, par tonne,
     publies seulement si numerateur et denominateur sont mesures (doc 15
     section 6), sinon NULL avec la raison.

  Additive et idempotente. Retour arriere : DROP FUNCTION des deux fonctions.
*/

CREATE OR REPLACE FUNCTION public.couts_engin(p_debut date, p_fin date, p_site uuid DEFAULT NULL)
RETURNS TABLE (
  vehicle_id uuid, registration text, poste text, nature text, statut text,
  montant numeric, devise text, base text, quantite numeric, unite text,
  raison text, source text, calcule_le timestamptz)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_t0 timestamptz := p_debut::timestamp AT TIME ZONE 'UTC';
  v_t1 timestamptz := (p_fin + 1)::timestamp AT TIME ZONE 'UTC';
  v_lit_factures boolean := public.has_module_view('contracts') OR public.is_admin();
  v_lit_carburant boolean := public.has_module_view('fuel') OR public.is_admin();
  v_lit_pneus boolean := public.has_module_view('vehicles') OR public.has_module_view('maintenance') OR public.is_admin();
  v_lit_stock boolean := public.has_module_view('stock') OR public.is_admin();
  v_lit_maint boolean := public.has_module_view('maintenance') OR public.is_admin();
  v_lit_couts boolean := public.has_module_view('costs') OR public.has_module_view('reports') OR public.is_admin();
  -- Perimetre global (profil sans site ni affectation, regle de site_permis) :
  -- sinon les mouvements d'une cuve, d'un depot ou d'un site non permis sont
  -- invisibles et une absence de mouvement ne prouve pas un cout nul.
  v_global boolean := EXISTS (SELECT 1 FROM public.profiles pr
                               WHERE pr.id = auth.uid() AND pr.status = 'active'
                                 AND pr.site_id IS NULL AND NOT pr.perimetre_affecte);
  v_hors_perimetre constant text := 'perimetre limite a votre site : les mouvements d''autres sites ne sont pas lisibles, une absence ne prouve pas un cout nul';
BEGIN
  IF p_debut IS NULL OR p_fin IS NULL OR p_fin < p_debut THEN
    RAISE EXCEPTION 'Periode invalide' USING ERRCODE = '22023';
  END IF;
  RETURN QUERY
  WITH engins AS (
    SELECT v.id, v.registration,
           CASE WHEN v.propriete = 'loue' OR c.nature = 'location' THEN 'loue'
                WHEN v.propriete = 'kogon' THEN 'kogon'
                WHEN v.propriete = 'sous_traitant' THEN 'sous_traitant'
                ELSE 'inconnue' END AS propriete
      FROM public.vehicles v
      LEFT JOIN public.contrats c ON c.id = v.contrat_id
     WHERE v.status::text <> 'sold' AND (p_site IS NULL OR v.site_id = p_site)
  ),
  -- Location : lignes de facture du loueur rattachees a l'engin
  lignes_loueur AS (
    SELECT l.vehicle_id, f.devise, f.statut AS statut_facture, l.montant_facture, l.montant_attendu,
           (f.periode_debut >= p_debut AND f.periode_fin <= p_fin) AS incluse,
           EXISTS (SELECT 1 FROM public.regularisations_fournisseur rg WHERE rg.facture_id = f.id) AS regularisee,
           (ct.nature = 'location') AS est_location
      FROM public.factures_fournisseur_lignes l
      JOIN public.factures_fournisseur f ON f.id = l.facture_id
      JOIN public.contrats ct ON ct.id = f.contrat_id
     WHERE f.periode_debut <= p_fin AND f.periode_fin >= p_debut
  ),
  loc AS (
    SELECT ll.vehicle_id, ll.est_location, count(*) AS nb,
           count(*) FILTER (WHERE ll.incluse AND ll.statut_facture <> 'saisie') AS controlees,
           count(*) FILTER (WHERE NOT ll.incluse) AS a_cheval,
           count(*) FILTER (WHERE ll.incluse AND ll.statut_facture = 'saisie') AS non_controlees,
           count(*) FILTER (WHERE ll.incluse AND ll.regularisee) AS regularisees
      FROM lignes_loueur ll WHERE ll.vehicle_id IS NOT NULL GROUP BY ll.vehicle_id, ll.est_location
  ),
  loc_devise AS (
    SELECT ll.vehicle_id, ll.est_location, ll.devise, sum(ll.montant_facture) AS reel,
           CASE WHEN bool_and(ll.montant_attendu IS NOT NULL) THEN sum(ll.montant_attendu) END AS attendu,
           count(*) FILTER (WHERE ll.montant_attendu IS NULL)::integer AS sans_attendu
      FROM lignes_loueur ll
     WHERE ll.vehicle_id IS NOT NULL AND ll.incluse AND ll.statut_facture <> 'saisie'
     GROUP BY ll.vehicle_id, ll.est_location, ll.devise
  ),
  carb AS (
    SELECT ft.vehicle_id, sum(-m.variation) AS litres
      FROM public.mouvements_carburant m
      JOIN public.fuel_transactions ft ON ft.id = m.fuel_transaction_id
     WHERE m.type = 'distribution' AND m.statut = 'valide'
       AND m.date_mouvement >= v_t0 AND m.date_mouvement < v_t1
       AND NOT EXISTS (SELECT 1 FROM public.mouvements_carburant a
                        WHERE a.annule_mouvement_id = m.id AND a.statut = 'valide')
     GROUP BY ft.vehicle_id
  ),
  pneus AS (
    SELECT pm.vehicle_id, count(*) AS montages
      FROM public.v_pneus_montages pm
     WHERE pm.monte_le < v_t1 AND coalesce(pm.demonte_le, now()) > v_t0
     GROUP BY pm.vehicle_id
  ),
  sorties AS (
    SELECT coalesce(sm.vehicle_id, mo.vehicle_id) AS vehicle_id, count(*) AS n, sum(sm.total_value) AS valeur
      FROM public.stock_movements sm
      LEFT JOIN public.maintenance_orders mo ON mo.id = sm.maintenance_order_id
     WHERE sm.movement_type = 'exit' AND sm.movement_date >= v_t0 AND sm.movement_date < v_t1
       AND NOT EXISTS (SELECT 1 FROM public.stock_movements a WHERE a.annule_mouvement_id = sm.id)
     GROUP BY 1
  ),
  ot AS (
    SELECT mo.vehicle_id, count(*) AS n
      FROM public.maintenance_orders mo
     WHERE mo.annule_le IS NULL AND coalesce(mo.completion_date, mo.request_date) BETWEEN p_debut AND p_fin
       AND (coalesce(mo.actual_cost, 0) > 0 OR coalesce(mo.labor_cost, 0) > 0)
     GROUP BY mo.vehicle_id
  ),
  directs AS (
    SELECT c.vehicle_id, c.devise, sum(c.amount) AS montant, count(*) AS n
      FROM public.costs c
     WHERE c.statut = 'enregistre' AND c.vehicle_id IS NOT NULL
       -- D-082 : un cout reprenant une facture du loueur est deja compte par
       -- ses lignes (location ou autres factures) ; un cout reprenant un bon
       -- de commande est la seule imputation du bon a l'engin : il compte.
       AND (c.piece_reprise_id IS NULL OR c.piece_reprise_source = 'bon_commande')
       AND c.date BETWEEN p_debut AND p_fin
     GROUP BY c.vehicle_id, c.devise
  ),
  lignes AS (
    -- Location, reel et contractuel
    SELECT e.id, e.registration, k.nature, ld.reel AS m0, ld.attendu AS m1, ld.devise,
           ld.sans_attendu, l.a_cheval, l.non_controlees, l.regularisees, e.propriete
      FROM engins e
      LEFT JOIN loc l ON l.vehicle_id = e.id AND l.est_location
      LEFT JOIN loc_devise ld ON ld.vehicle_id = e.id AND ld.est_location
      CROSS JOIN (VALUES ('reel'::text), ('contractuel'::text)) k(nature)
  ),
  -- Lignes fournisseur d'un contrat qui n'est pas une location (nature autre)
  autres AS (
    SELECT e.id, e.registration, l.nb, l.a_cheval, l.non_controlees, l.regularisees, ld.devise, ld.reel
      FROM engins e
      LEFT JOIN loc l ON l.vehicle_id = e.id AND NOT l.est_location
      LEFT JOIN loc_devise ld ON ld.vehicle_id = e.id AND NOT ld.est_location
  )
  -- 1. Location
  SELECT x.id, x.registration, 'location'::text, x.nature,
         CASE WHEN NOT v_lit_factures OR x.propriete IN ('inconnue', 'sous_traitant') THEN 'non_calculable'
              WHEN x.propriete = 'kogon' AND x.devise IS NULL AND coalesce(x.a_cheval, 0) + coalesce(x.non_controlees, 0) = 0 THEN 'sans_objet'
              WHEN x.propriete = 'kogon' THEN 'non_calculable'
              WHEN coalesce(x.a_cheval, 0) > 0 OR coalesce(x.non_controlees, 0) > 0 OR x.devise IS NULL THEN 'non_calculable'
              WHEN x.nature = 'reel' AND coalesce(x.regularisees, 0) > 0 THEN 'non_calculable'
              WHEN x.nature = 'contractuel' AND x.m1 IS NULL THEN 'non_calculable'
              ELSE 'mesure' END,
         CASE WHEN v_lit_factures AND x.propriete = 'kogon' AND x.devise IS NULL AND coalesce(x.a_cheval, 0) + coalesce(x.non_controlees, 0) = 0 THEN 0::numeric
              WHEN v_lit_factures AND x.propriete = 'loue' AND coalesce(x.a_cheval, 0) = 0 AND coalesce(x.non_controlees, 0) = 0
                   AND NOT (x.nature = 'reel' AND coalesce(x.regularisees, 0) > 0)
              THEN CASE WHEN x.nature = 'reel' THEN x.m0 ELSE x.m1 END END,
         x.devise, CASE WHEN x.devise IS NOT NULL THEN 'HT' END, NULL::numeric, NULL::text,
         CASE WHEN NOT v_lit_factures THEN 'factures du loueur non lisibles avec vos droits'
              WHEN x.propriete = 'inconnue' THEN 'propriete de l''engin non renseignee (fiche engin)'
              WHEN x.propriete = 'sous_traitant' THEN 'engin sous-traitant : cout de sous-traitance non modelise'
              WHEN x.propriete = 'kogon' AND x.devise IS NULL AND coalesce(x.a_cheval, 0) + coalesce(x.non_controlees, 0) = 0 THEN 'engin de KOGON : aucune location'
              WHEN x.propriete = 'kogon' THEN 'ligne(s) de facture de location rattachee(s) a un engin de KOGON : propriete ou facture a verifier'
              WHEN coalesce(x.a_cheval, 0) > 0 THEN x.a_cheval || ' ligne(s) de facture du loueur a cheval sur la periode : aucune repartition au prorata n''est decidee'
              WHEN coalesce(x.non_controlees, 0) > 0 THEN x.non_controlees || ' ligne(s) de facture du loueur non controlee(s)'
              WHEN x.devise IS NOT NULL AND x.nature = 'reel' AND coalesce(x.regularisees, 0) > 0
                THEN 'facture du loueur regularisee (avoir, deduction ou remboursement au niveau de la facture) : aucune repartition par engin decidee'
              WHEN x.devise IS NULL THEN 'aucune facture controlee du loueur couvrant la periode'
              WHEN x.nature = 'contractuel' AND x.m1 IS NULL THEN x.sans_attendu || ' ligne(s) sans montant attendu au controle'
              END,
         CASE WHEN x.nature = 'reel' THEN 'factures_fournisseur_lignes.montant_facture (factures controlees)'
              ELSE 'factures_fournisseur_lignes.montant_attendu (controle du tarif de la version, D-032, D-033)' END,
         now()
    FROM lignes x
  UNION ALL
  -- 1 bis. Autres factures fournisseur rattachees a l'engin (contrat de nature
  -- autre que location) : jamais ignorees ni additionnees a la location.
  SELECT a.id, a.registration, 'autres_factures', 'reel',
         CASE WHEN NOT v_lit_factures THEN 'non_calculable'
              WHEN coalesce(a.nb, 0) = 0 THEN 'sans_objet'
              WHEN coalesce(a.a_cheval, 0) > 0 OR coalesce(a.non_controlees, 0) > 0 OR coalesce(a.regularisees, 0) > 0 OR a.devise IS NULL THEN 'non_calculable'
              ELSE 'mesure' END,
         CASE WHEN v_lit_factures AND coalesce(a.nb, 0) = 0 THEN 0::numeric
              WHEN v_lit_factures AND coalesce(a.a_cheval, 0) = 0 AND coalesce(a.non_controlees, 0) = 0 AND coalesce(a.regularisees, 0) = 0 THEN a.reel END,
         a.devise, CASE WHEN a.devise IS NOT NULL THEN 'HT' END, a.nb::numeric, 'lignes',
         CASE WHEN NOT v_lit_factures THEN 'factures fournisseur non lisibles avec vos droits'
              WHEN coalesce(a.nb, 0) = 0 THEN 'aucune autre facture fournisseur sur l''engin'
              WHEN coalesce(a.a_cheval, 0) > 0 THEN a.a_cheval || ' ligne(s) de facture fournisseur a cheval sur la periode : aucune repartition au prorata n''est decidee'
              WHEN coalesce(a.non_controlees, 0) > 0 THEN a.non_controlees || ' ligne(s) de facture fournisseur non controlee(s)'
              WHEN coalesce(a.regularisees, 0) > 0 THEN 'facture fournisseur regularisee au niveau de la facture : aucune repartition par engin decidee'
              WHEN a.devise IS NULL THEN 'facture fournisseur sans devise' END,
         'factures_fournisseur_lignes des contrats de nature autre que location', now()
    FROM autres a
  UNION ALL
  -- Lignes fournisseur sans engin, jamais reparties
  SELECT NULL::uuid, NULL::text, CASE WHEN ll.est_location THEN 'location' ELSE 'autres_factures' END, 'reel', 'non_calculable', NULL::numeric,
         ll.devise, 'HT', count(*)::numeric, 'lignes',
         'ligne(s) de facture ' || CASE WHEN ll.est_location THEN 'du loueur' ELSE 'fournisseur (contrat autre que location)' END
           || ' sans engin pour ' || round(sum(ll.montant_facture), 2) || ' ' || ll.devise || ' HT : aucune cle de repartition decidee',
         'factures_fournisseur_lignes (vehicle_id vide)', now()
    FROM lignes_loueur ll
   WHERE v_lit_factures AND ll.vehicle_id IS NULL AND ll.incluse AND ll.statut_facture <> 'saisie'
   GROUP BY ll.est_location, ll.devise
  UNION ALL
  -- 2. Carburant
  SELECT e.id, e.registration, 'carburant', 'reel',
         CASE WHEN NOT v_lit_carburant THEN 'non_calculable' WHEN coalesce(cb.litres, 0) = 0 AND v_global THEN 'sans_objet' ELSE 'non_calculable' END,
         CASE WHEN v_lit_carburant AND coalesce(cb.litres, 0) = 0 AND v_global THEN 0::numeric END, NULL::text, NULL::text,
         CASE WHEN v_lit_carburant THEN round(coalesce(cb.litres, 0), 2) END, 'L',
         CASE WHEN NOT v_lit_carburant THEN 'distributions de carburant non lisibles avec vos droits'
              WHEN coalesce(cb.litres, 0) = 0 AND NOT v_global THEN v_hors_perimetre
              WHEN coalesce(cb.litres, 0) = 0 THEN 'aucune distribution validee sur la periode'
              ELSE 'methode de valorisation du carburant distribue non decidee et devise des livraisons non enregistree (doc 15 section 7)' END,
         'mouvements_carburant (distributions validees, non annulees)', now()
    FROM engins e LEFT JOIN carb cb ON cb.vehicle_id = e.id
  UNION ALL
  -- 3. Pneus
  SELECT e.id, e.registration, 'pneus', 'reel',
         CASE WHEN NOT v_lit_pneus THEN 'non_calculable' WHEN coalesce(pn.montages, 0) = 0 AND v_global THEN 'sans_objet' ELSE 'non_calculable' END,
         CASE WHEN v_lit_pneus AND coalesce(pn.montages, 0) = 0 AND v_global THEN 0::numeric END, NULL, NULL,
         CASE WHEN v_lit_pneus THEN coalesce(pn.montages, 0)::numeric END, 'montages',
         CASE WHEN NOT v_lit_pneus THEN 'registre des pneus non lisible avec vos droits'
              WHEN coalesce(pn.montages, 0) = 0 AND NOT v_global THEN v_hors_perimetre
              WHEN coalesce(pn.montages, 0) = 0 THEN 'aucun montage de pneu enregistre sur la periode'
              ELSE 'repartition du cout d''un pneu entre ses montages non decidee et devise non portee par les couts pneus (doc 15 sections 2 et 4.2)' END,
         'v_pneus_montages, v_pneus_couts', now()
    FROM engins e LEFT JOIN pneus pn ON pn.vehicle_id = e.id
  UNION ALL
  -- 4. Maintenance a la charge de KOGON
  SELECT e.id, e.registration, 'maintenance', 'reel',
         CASE WHEN NOT (v_lit_stock AND v_lit_maint) THEN 'non_calculable'
              WHEN coalesce(so.n, 0) = 0 AND coalesce(o.n, 0) = 0 AND v_global THEN 'sans_objet' ELSE 'non_calculable' END,
         CASE WHEN v_lit_stock AND v_lit_maint AND coalesce(so.n, 0) = 0 AND coalesce(o.n, 0) = 0 AND v_global THEN 0::numeric END, NULL, NULL,
         CASE WHEN v_lit_stock AND v_lit_maint THEN (coalesce(so.n, 0) + coalesce(o.n, 0))::numeric END, 'pieces',
         CASE WHEN NOT (v_lit_stock AND v_lit_maint) THEN 'sorties de stock ou ordres de travail non lisibles avec vos droits'
              WHEN coalesce(so.n, 0) = 0 AND coalesce(o.n, 0) = 0 AND NOT v_global THEN v_hors_perimetre
              WHEN coalesce(so.n, 0) = 0 AND coalesce(o.n, 0) = 0 THEN 'aucune sortie de stock ni ordre de travail chiffre sur la periode'
              ELSE concat_ws(' et ', CASE WHEN so.n > 0 THEN so.n || ' sortie(s) de stock' END, CASE WHEN o.n > 0 THEN o.n || ' ordre(s) de travail chiffre(s)' END)
                   || ' : devise du registre de stock et des ordres de travail non consignee (doc 15 section 7)' END,
         'stock_movements (sorties vers l''engin ou ses ordres de travail), maintenance_orders', now()
    FROM engins e LEFT JOIN sorties so ON so.vehicle_id = e.id LEFT JOIN ot o ON o.vehicle_id = e.id
  UNION ALL
  -- 5. Couts directs saisis : une ligne par devise, ou une ligne sans objet
  SELECT e.id, e.registration, 'couts_directs', 'reel',
         CASE WHEN NOT v_lit_couts THEN 'non_calculable' WHEN d.vehicle_id IS NULL AND NOT v_global THEN 'non_calculable'
              WHEN d.vehicle_id IS NULL THEN 'sans_objet'
              WHEN d.devise IS NULL THEN 'non_calculable' ELSE 'mesure' END,
         CASE WHEN v_lit_couts AND d.vehicle_id IS NULL AND v_global THEN 0::numeric WHEN v_lit_couts AND d.devise IS NOT NULL THEN d.montant END,
         d.devise, CASE WHEN d.devise IS NOT NULL THEN 'TTC' END,
         CASE WHEN v_lit_couts THEN coalesce(d.n, 0)::numeric END, 'couts',
         CASE WHEN NOT v_lit_couts THEN 'couts non lisibles avec vos droits'
              WHEN d.vehicle_id IS NULL AND NOT v_global THEN v_hors_perimetre
              WHEN d.vehicle_id IS NULL THEN 'aucun cout saisi pour l''engin sur la periode'
              WHEN d.devise IS NULL THEN d.n || ' cout(s) sans devise pour ' || round(d.montant, 2) END,
         'costs enregistres ; un cout reprenant une facture du loueur est exclu (deja compte par ses lignes), un cout reprenant un bon de commande compte (D-082)', now()
    FROM engins e LEFT JOIN directs d ON d.vehicle_id = e.id
  UNION ALL
  -- 6. Budget : aucun budget par engin
  SELECT e.id, e.registration, 'budget', 'budgete', 'non_calculable', NULL::numeric, NULL, NULL, NULL::numeric, NULL,
         'aucun budget par engin (budgets par nature et site seulement ; doc 15 section 6, P2)', 'budgets', now()
    FROM engins e
  ORDER BY 2 NULLS LAST, 3, 4, 7;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.couts_engin(date, date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.couts_engin(date, date, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.ratios_couts_engin(p_debut date, p_fin date, p_site uuid DEFAULT NULL)
RETURNS TABLE (
  vehicle_id uuid, registration text, devise text,
  total_reel numeric, postes_non_calculables integer, raison_total text,
  km numeric, heures_productives numeric, rotations integer, tonnes numeric,
  cout_km numeric, cout_heure_productive numeric, cout_rotation numeric, cout_tonne numeric,
  raison_km text, raison_heure text, raison_tonne text,
  fiabilite text, periode text, source text, calcule_le timestamptz)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
BEGIN
  IF p_debut IS NULL OR p_fin IS NULL OR p_fin < p_debut THEN
    RAISE EXCEPTION 'Periode invalide' USING ERRCODE = '22023';
  END IF;
  RETURN QUERY
  WITH c AS (SELECT * FROM public.couts_engin(p_debut, p_fin, p_site) x WHERE x.vehicle_id IS NOT NULL AND x.nature = 'reel'),
  etat AS (
    SELECT c.vehicle_id, min(c.registration) AS registration,
           count(*) FILTER (WHERE c.statut = 'non_calculable')::integer AS nc,
           string_agg(c.poste || ' : ' || c.raison, ' ; ' ORDER BY c.poste) FILTER (WHERE c.statut = 'non_calculable') AS raisons,
           count(DISTINCT c.base) FILTER (WHERE c.statut = 'mesure' AND c.montant <> 0) AS bases
      FROM c GROUP BY c.vehicle_id
  ),
  devises AS (
    SELECT c.vehicle_id, c.devise, sum(c.montant) AS montant
      FROM c WHERE c.statut = 'mesure' AND c.devise IS NOT NULL GROUP BY c.vehicle_id, c.devise
  ),
  lignes AS (
    SELECT e.vehicle_id, e.registration, d.devise,
           CASE WHEN e.nc = 0 AND e.bases <= 1 THEN d.montant END AS total,
           e.nc,
           CASE WHEN e.nc > 0 THEN e.raisons
                WHEN e.bases > 1 THEN 'montants HT (factures du loueur) et TTC (couts saisis, D-082) meles : total non publie'
                WHEN d.devise IS NULL THEN 'aucun cout mesure sur la periode' END AS raison
      FROM etat e LEFT JOIN devises d ON d.vehicle_id = e.vehicle_id
  ),
  trajets AS (
    SELECT t.vehicle_id, t.id, t.etat
      FROM public.trips t
     WHERE t.planned_date BETWEEN p_debut AND p_fin AND t.vehicle_id IN (SELECT e.vehicle_id FROM etat e)
       AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED')
  ),
  km AS (
    SELECT tr.vehicle_id, count(*) AS voyages,
           count(dv.trip_id) FILTER (WHERE dv.validee_charge_km IS NOT NULL) AS avec_km,
           sum(dv.validee_charge_km) AS km
      FROM trajets tr LEFT JOIN public.v_distances_voyage dv ON dv.trip_id = tr.id
     GROUP BY tr.vehicle_id
  ),
  ton AS (
    SELECT tr.vehicle_id,
           count(*) FILTER (WHERE tr.etat IN ('ACCEPTED', 'CLOSED')) AS terminees,
           count(*) AS livres,
           count(tv.tonnes_retenues) AS retenus,
           sum(tv.tonnes_retenues) AS tonnes
      FROM trajets tr LEFT JOIN public.v_tonnage_voyages tv ON tv.trip_id = tr.id
     GROUP BY tr.vehicle_id
  ),
  hp AS (
    SELECT pe.vehicle_id, count(*) AS pointages, count(pe.heures_productives) AS avec_hp, sum(pe.heures_productives) AS heures
      FROM public.pointages_engins pe JOIN public.fiches_terrain fi ON fi.id = pe.fiche_id
     WHERE fi.etat IN ('validee', 'archivee') AND fi.date_fiche BETWEEN p_debut AND p_fin
       AND pe.vehicle_id IN (SELECT e.vehicle_id FROM etat e)
     GROUP BY pe.vehicle_id
  ),
  denom AS (
    SELECT e.vehicle_id,
           CASE WHEN k.voyages > 0 AND k.avec_km = k.voyages THEN k.km END AS km,
           CASE WHEN coalesce(k.voyages, 0) = 0 THEN 'aucun voyage livre sur la periode'
                WHEN k.avec_km < k.voyages THEN (k.voyages - k.avec_km) || ' voyage(s) livre(s) sans km valide' END AS r_km,
           CASE WHEN h.pointages > 0 AND h.avec_hp = h.pointages THEN h.heures END AS hp,
           CASE WHEN coalesce(h.pointages, 0) = 0 THEN 'aucun pointage valide sur la periode'
                WHEN h.avec_hp < h.pointages THEN (h.pointages - h.avec_hp) || ' pointage(s) sans heures productives' END AS r_hp,
           coalesce(tn.terminees, 0)::integer AS rot,
           CASE WHEN tn.livres > 0 AND tn.retenus = tn.livres THEN tn.tonnes END AS tonnes,
           CASE WHEN coalesce(tn.livres, 0) = 0 THEN 'aucun voyage livre sur la periode'
                WHEN tn.retenus < tn.livres THEN (tn.livres - tn.retenus) || ' voyage(s) livre(s) sans tonnage retenu (provisoire ou non lisible avec vos droits)' END AS r_t
      FROM etat e LEFT JOIN km k ON k.vehicle_id = e.vehicle_id LEFT JOIN hp h ON h.vehicle_id = e.vehicle_id
      LEFT JOIN ton tn ON tn.vehicle_id = e.vehicle_id
  )
  SELECT l.vehicle_id, l.registration, l.devise, round(l.total, 2), l.nc, l.raison,
         d.km, d.hp, d.rot, d.tonnes,
         CASE WHEN l.total IS NOT NULL AND d.km > 0 THEN round(l.total / d.km, 2) END,
         CASE WHEN l.total IS NOT NULL AND d.hp > 0 THEN round(l.total / d.hp, 2) END,
         CASE WHEN l.total IS NOT NULL AND d.rot > 0 THEN round(l.total / d.rot, 2) END,
         CASE WHEN l.total IS NOT NULL AND d.tonnes > 0 THEN round(l.total / d.tonnes, 2) END,
         coalesce(d.r_km, CASE WHEN l.total IS NULL THEN 'total non publie' END),
         coalesce(d.r_hp, CASE WHEN l.total IS NULL THEN 'total non publie' END),
         coalesce(d.r_t, CASE WHEN l.total IS NULL THEN 'total non publie' END),
         CASE WHEN l.total IS NULL THEN 'sans_donnees'
              WHEN d.km IS NULL OR d.hp IS NULL OR d.tonnes IS NULL THEN 'partielle' ELSE 'mesure' END,
         to_char(p_debut, 'DD/MM/YYYY') || ' au ' || to_char(p_fin, 'DD/MM/YYYY'),
         'couts_engin (postes reels) ; v_distances_voyage (km valides en charge) ; pointages_engins des fiches validees (heures productives) ; v_tonnage_voyages (tonnage retenu)',
         now()
    FROM lignes l JOIN denom d ON d.vehicle_id = l.vehicle_id
   ORDER BY l.registration, l.devise NULLS LAST;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.ratios_couts_engin(date, date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ratios_couts_engin(date, date, uuid) TO authenticated, service_role;
