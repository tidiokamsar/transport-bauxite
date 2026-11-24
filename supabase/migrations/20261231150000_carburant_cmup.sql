/*
  # Carburant : devise des livraisons CBG et cout moyen unitaire pondere (D-237)

  Decision du proprietaire du 2026-11-24 : le litre distribue a un engin est
  valorise au cout moyen unitaire pondere (CMUP) des livraisons CBG recues
  dans la cuve, pondere par les litres, recalcule a chaque entree, par cuve
  et par devise. Aucune conversion entre devises (D-125, D-058).

  1. `livraisons_carburant_cbg.devise` (code ISO a trois lettres). Les
     livraisons anterieures restent sans devise (« devise inconnue ») : aucune
     valeur n'est supposee, elles ne valorisent rien. `enregistrer_livraison_cbg`
     exige desormais la devise (nouveau parametre `p_devise`).

  2. `cmup_carburant_mouvements()` rejoue, dans l'ordre chronologique
     (date du mouvement, puis numero ; l'entree d'un transfert apres sa
     sortie), les mouvements valides et non annules de chaque cuve lisible :
     - entree (reception d'une livraison CBG) : valeur = litres acceptes x prix
       au litre du bon ; l'ecart de reception (litres non acceptes) n'entre
       pas dans le CMUP ;
       nouveau CMUP = (litres avant x CMUP + valeur entree) / (litres avant +
       litres entree) ;
     - entree d'un transfert : valorisee au CMUP de la cuve source au moment
       de la sortie, dans sa devise ;
     - sorties (distributions, sorties de transfert) : au CMUP courant, qui
       ne change pas ;
     - ajustements d'inventaire : changent les litres, jamais le CMUP.
     Le CMUP est fonde par une entree valorisee dans une cuve vide (litres
     avant <= 0). Il est inconnu (NULL, avec motif) tant qu'aucune entree
     valorisee ne l'a fonde, et il le devient, jusqu'a la prochaine entree
     valorisee dans la cuve vide, si :
     - le stock de depart de la cuve n'est pas valorise (litres ouverts par
       inventaire, sans prix) ;
     - une livraison entree n'a pas de devise ;
     - une entree arrive dans une devise differente du stock en place ;
     - l'origine d'un transfert est inconnue ou non lisible.
     Aucune estimation : un litre sans prix ne recoit jamais celui d'une autre
     livraison. Une annulation validee retire le mouvement annule du calcul
     (recalcul complet a chaque appel, SECURITY INVOKER : la RLS du carburant
     s'applique).
     `cmup_carburant_cuves()` donne l'etat courant par cuve.

  3. `couts_engin` (derniere definition : 20261225091000, D-225), poste
     carburant : somme des litres distribues x CMUP de la cuve au moment de la
     distribution, une ligne par devise (statut mesure, base « prix bon
     CBG ») ; non calculable seulement si une distribution n'a pas de CMUP,
     avec le motif. Memes colonnes et types ; jamais 0 pour une absence.
     `ratios_couts_engin` : seul le libelle du melange de bases change (le
     prix du bon CBG est une base distincte du HT et du TTC : le total d'un
     engin qui les mele n'est pas publie).

  Idempotent. Revue independante a posteriori (decision du proprietaire du
  2026-11-24).
*/

-- 1. Devise des livraisons CBG ------------------------------------------------

ALTER TABLE public.livraisons_carburant_cbg
  ADD COLUMN IF NOT EXISTS devise text CHECK (devise IS NULL OR devise ~ '^[A-Z]{3}$');
COMMENT ON COLUMN public.livraisons_carburant_cbg.devise IS
  'Devise du prix au litre du bon CBG (D-237). NULL = devise inconnue (livraison anterieure a D-237) : la livraison ne valorise rien.';

DROP FUNCTION IF EXISTS public.enregistrer_livraison_cbg(text, date, uuid, numeric, numeric, text, text);

CREATE OR REPLACE FUNCTION public.enregistrer_livraison_cbg(
  p_reference text, p_date date, p_site_id uuid, p_volume_litres numeric,
  p_prix_litre numeric, p_document_ref text DEFAULT NULL, p_note text DEFAULT NULL,
  p_devise text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_id uuid; v_devise text := upper(btrim(coalesce(p_devise, '')));
BEGIN
  IF NOT public.has_module_write('fuel') THEN
    RAISE EXCEPTION 'Droit d''ecriture sur le carburant requis' USING ERRCODE = '42501';
  END IF;
  IF nullif(btrim(coalesce(p_reference, '')), '') IS NULL OR p_date IS NULL OR p_site_id IS NULL
     OR p_volume_litres IS NULL OR p_volume_litres <= 0 OR p_prix_litre IS NULL OR p_prix_litre <= 0 THEN
    RAISE EXCEPTION 'Reference, date, site, litres et prix unitaire positifs requis' USING ERRCODE = '22023';
  END IF;
  IF v_devise !~ '^[A-Z]{3}$' THEN
    RAISE EXCEPTION 'Devise du prix au litre requise (code ISO a trois lettres, D-237)' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.livraisons_carburant_cbg
    (reference, date_livraison, site_id, volume_litres, prix_litre, devise, document_ref, note, cree_par)
  VALUES (btrim(p_reference), p_date, p_site_id, p_volume_litres, p_prix_litre, v_devise,
          nullif(btrim(coalesce(p_document_ref, '')), ''), nullif(btrim(coalesce(p_note, '')), ''), auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.enregistrer_livraison_cbg(text, date, uuid, numeric, numeric, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.enregistrer_livraison_cbg(text, date, uuid, numeric, numeric, text, text, text) TO authenticated, service_role;

-- 2. CMUP par cuve et par devise ----------------------------------------------

CREATE OR REPLACE FUNCTION public.cmup_carburant_mouvements()
RETURNS TABLE (
  mouvement_id uuid, stockage_id uuid, type_mouvement text, date_mouvement timestamptz,
  variation numeric, litres_avant numeric, cmup numeric, devise text, motif text,
  fuel_transaction_id uuid, ordre integer)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
#variable_conflict use_column
DECLARE
  r record;
  etats jsonb := '{}'::jsonb;      -- par cuve : litres, CMUP, devise, motif
  transferts jsonb := '{}'::jsonb; -- par transfert : CMUP, devise, motif de la sortie
  e jsonb; t jsonb;
  v_l numeric; v_c numeric; v_d text; v_m text;
  v_ec numeric; v_ed text; v_em text;
  n integer := 0;
  c_initial constant text := 'aucune livraison valorisee n''a encore fonde le CMUP de la cuve';
BEGIN
  FOR r IN
    SELECT m.id, m.stockage_id AS cuve, m.type AS t, m.date_mouvement AS quand, m.variation AS v,
           m.transfert_id, m.fuel_transaction_id AS ft, m.reception_id,
           l.reference AS liv_ref, l.prix_litre AS liv_prix, l.devise AS liv_devise
      FROM public.mouvements_carburant m
      LEFT JOIN public.receptions_carburant rc ON rc.id = m.reception_id
      LEFT JOIN public.livraisons_carburant_cbg l ON l.id = rc.livraison_id
     WHERE m.statut = 'valide' AND m.type <> 'annulation'
       AND NOT EXISTS (SELECT 1 FROM public.mouvements_carburant a
                        WHERE a.annule_mouvement_id = m.id AND a.statut = 'valide')
     ORDER BY m.date_mouvement, (m.type = 'transfert_entree'), m.numero
  LOOP
    n := n + 1;
    e := etats -> r.cuve::text;
    v_l := coalesce((e ->> 'l')::numeric, 0);
    v_c := (e ->> 'c')::numeric;
    v_d := e ->> 'd';
    v_m := CASE WHEN e IS NULL THEN c_initial ELSE e ->> 'm' END;

    IF r.t IN ('reception', 'transfert_entree') THEN
      -- Valeur unitaire de l'entree, dans sa devise.
      v_ec := NULL; v_ed := NULL; v_em := NULL;
      IF r.t = 'reception' THEN
        IF r.liv_prix IS NULL THEN
          v_em := 'livraison CBG de la reception non lisible';
        ELSIF r.liv_devise IS NULL THEN
          v_em := 'livraison CBG ' || r.liv_ref || ' sans devise enregistree (devise inconnue)';
        ELSE
          v_ec := r.liv_prix; v_ed := r.liv_devise;
        END IF;
      ELSE
        t := transferts -> r.transfert_id::text;
        IF t IS NULL THEN
          v_em := 'sortie du transfert absente, annulee ou non lisible';
        ELSIF t ->> 'c' IS NULL THEN
          v_em := 'transfert depuis une cuve au CMUP inconnu (' || coalesce(t ->> 'm', c_initial) || ')';
        ELSE
          v_ec := (t ->> 'c')::numeric; v_ed := t ->> 'd';
        END IF;
      END IF;

      IF v_ec IS NULL THEN
        v_c := NULL; v_d := NULL; v_m := v_em;
      ELSIF v_l <= 0 THEN
        v_c := v_ec; v_d := v_ed; v_m := NULL;            -- cuve vide : l'entree fonde le CMUP
      ELSIF v_c IS NULL THEN
        NULL;                                              -- stock en place sans valeur : reste inconnu
      ELSIF v_d <> v_ed THEN
        v_m := 'entrees de devises differentes dans la cuve (' || v_d || ' puis ' || v_ed
               || ') : aucune conversion (D-125, D-058)';
        v_c := NULL; v_d := NULL;
      ELSE
        v_c := (v_l * v_c + r.v * v_ec) / (v_l + r.v);
      END IF;
      mouvement_id := r.id; stockage_id := r.cuve; type_mouvement := r.t; date_mouvement := r.quand;
      variation := r.v; litres_avant := v_l; cmup := v_c; devise := v_d;
      motif := CASE WHEN v_c IS NULL THEN v_m END; fuel_transaction_id := r.ft; ordre := n;
      RETURN NEXT;
      v_l := v_l + r.v;
    ELSE
      -- Sorties et ajustements : au CMUP courant, qui ne change pas.
      IF r.t = 'ajustement_inventaire' AND r.v > 0 AND v_c IS NULL AND v_m = c_initial THEN
        v_m := 'stock de depart de la cuve non valorise (litres d''inventaire sans prix) : CMUP inconnu '
               || 'jusqu''a une livraison valorisee recue dans la cuve vide';
      END IF;
      mouvement_id := r.id; stockage_id := r.cuve; type_mouvement := r.t; date_mouvement := r.quand;
      variation := r.v; litres_avant := v_l; cmup := v_c; devise := v_d;
      motif := CASE WHEN v_c IS NULL THEN v_m END; fuel_transaction_id := r.ft; ordre := n;
      RETURN NEXT;
      IF r.t = 'transfert_sortie' THEN
        transferts := transferts || jsonb_build_object(r.transfert_id::text,
          jsonb_build_object('c', v_c, 'd', v_d, 'm', v_m));
      END IF;
      v_l := v_l + r.v;
    END IF;
    etats := etats || jsonb_build_object(r.cuve::text, jsonb_build_object('l', v_l, 'c', v_c, 'd', v_d, 'm', v_m));
  END LOOP;
  RETURN;
END;
$$;
COMMENT ON FUNCTION public.cmup_carburant_mouvements() IS
  'D-237 : CMUP par cuve et par devise, mouvement par mouvement (CMUP apres une entree, CMUP courant pour une sortie ou un ajustement). NULL avec motif si inconnu ; jamais estime.';
REVOKE EXECUTE ON FUNCTION public.cmup_carburant_mouvements() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cmup_carburant_mouvements() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.cmup_carburant_cuves()
RETURNS TABLE (stockage_id uuid, code text, litres_registre numeric, cmup numeric, devise text,
               motif text, dernier_mouvement timestamptz, calcule_le timestamptz)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH m AS (
    SELECT x.*, row_number() OVER (PARTITION BY x.stockage_id ORDER BY x.ordre DESC) AS rang
      FROM public.cmup_carburant_mouvements() x
  )
  SELECT s.id, s.code,
         CASE WHEN m.mouvement_id IS NOT NULL THEN m.litres_avant + m.variation END,
         m.cmup, m.devise,
         CASE WHEN m.mouvement_id IS NULL THEN 'aucun mouvement valide dans la cuve'
              WHEN m.cmup IS NULL THEN m.motif END,
         m.date_mouvement, now()
    FROM public.stockages_carburant s
    LEFT JOIN m ON m.stockage_id = s.id AND m.rang = 1
   ORDER BY s.code;
$$;
COMMENT ON FUNCTION public.cmup_carburant_cuves() IS
  'D-237 : etat courant du CMUP de chaque cuve lisible (litres du registre valide, CMUP, devise, motif si inconnu).';
REVOKE EXECUTE ON FUNCTION public.cmup_carburant_cuves() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cmup_carburant_cuves() TO authenticated, service_role;

-- 3. Cout par engin : poste carburant au CMUP -----------------------------------

CREATE OR REPLACE FUNCTION public.couts_engin(p_debut date, p_fin date, p_site uuid DEFAULT NULL::uuid)
 RETURNS TABLE(vehicle_id uuid, registration text, poste text, nature text, statut text, montant numeric, devise text, base text, quantite numeric, unite text, raison text, source text, calcule_le timestamp with time zone)
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
DECLARE
  v_t0 timestamptz := p_debut::timestamp AT TIME ZONE 'UTC';
  v_t1 timestamptz := (p_fin + 1)::timestamp AT TIME ZONE 'UTC';
  -- D-225 : factures fournisseur (Neemba) reservees aux comptes sans site
  -- (camions communs a tous les sites) ; pour un compte de site, la RLS les
  -- masque : cout « non calculable » avec motif, jamais 0.
  v_lit_factures boolean := (public.has_module_view('contracts') OR public.is_admin()) AND public.site_permis(NULL);
  v_motif_factures text := CASE WHEN NOT (public.has_module_view('contracts') OR public.is_admin())
                                THEN 'non lisibles avec vos droits'
                                ELSE 'reservees aux comptes sans site (camions communs a tous les sites)' END;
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
  -- D-237 : chaque distribution validee non annulee est valorisee au CMUP de
  -- sa cuve au moment de la distribution (cmup_carburant_mouvements).
  carb_mvt AS (
    SELECT ft.vehicle_id, -cm.variation AS litres, cm.cmup, cm.devise, cm.motif
      FROM public.cmup_carburant_mouvements() cm
      JOIN public.fuel_transactions ft ON ft.id = cm.fuel_transaction_id
     WHERE cm.type_mouvement = 'distribution'
       AND cm.date_mouvement >= v_t0 AND cm.date_mouvement < v_t1
  ),
  carb AS (
    SELECT cm.vehicle_id, sum(cm.litres) AS litres,
           count(*) FILTER (WHERE cm.cmup IS NULL) AS nb_inconnus,
           sum(cm.litres) FILTER (WHERE cm.cmup IS NULL) AS litres_inconnus,
           string_agg(DISTINCT cm.motif, ' ; ') FILTER (WHERE cm.cmup IS NULL) AS motifs
      FROM carb_mvt cm GROUP BY cm.vehicle_id
  ),
  carb_devise AS (
    SELECT cm.vehicle_id, cm.devise, sum(cm.litres * cm.cmup) AS montant, sum(cm.litres) AS litres
      FROM carb_mvt cm WHERE cm.cmup IS NOT NULL GROUP BY cm.vehicle_id, cm.devise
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
         CASE WHEN NOT v_lit_factures THEN 'factures du loueur ' || v_motif_factures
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
         CASE WHEN NOT v_lit_factures THEN 'factures fournisseur ' || v_motif_factures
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
  -- 2. Carburant (D-237) : litres distribues x CMUP de la cuve au moment de
  -- la distribution, une ligne par devise ; une seule distribution sans CMUP
  -- rend le poste non calculable (motif precis), jamais estime ni 0.
  SELECT e.id, e.registration, 'carburant', 'reel',
         CASE WHEN NOT v_lit_carburant THEN 'non_calculable'
              WHEN coalesce(cb.litres, 0) = 0 AND v_global THEN 'sans_objet'
              WHEN coalesce(cb.litres, 0) = 0 THEN 'non_calculable'
              WHEN cb.nb_inconnus > 0 THEN 'non_calculable'
              ELSE 'mesure' END,
         CASE WHEN NOT v_lit_carburant THEN NULL::numeric
              WHEN coalesce(cb.litres, 0) = 0 AND v_global THEN 0::numeric
              WHEN cb.nb_inconnus = 0 THEN round(cd.montant, 2) END,
         CASE WHEN v_lit_carburant AND cb.nb_inconnus = 0 THEN cd.devise END,
         CASE WHEN v_lit_carburant AND cb.nb_inconnus = 0 AND cd.devise IS NOT NULL THEN 'prix bon CBG' END,
         CASE WHEN v_lit_carburant THEN round(coalesce(CASE WHEN cb.nb_inconnus = 0 THEN cd.litres ELSE cb.litres END, 0), 2) END, 'L',
         CASE WHEN NOT v_lit_carburant THEN 'distributions de carburant non lisibles avec vos droits'
              WHEN coalesce(cb.litres, 0) = 0 AND NOT v_global THEN v_hors_perimetre
              WHEN coalesce(cb.litres, 0) = 0 THEN 'aucune distribution validee sur la periode'
              WHEN cb.nb_inconnus > 0 THEN cb.nb_inconnus || ' distribution(s) sans CMUP (' || round(cb.litres_inconnus, 2) || ' L sur '
                   || round(cb.litres, 2) || ' L) : ' || coalesce(cb.motifs, 'CMUP de la cuve inconnu') END,
         'mouvements_carburant (distributions validees, non annulees) valorisees au CMUP de la cuve et de la devise (cmup_carburant_mouvements, D-237)', now()
    FROM engins e LEFT JOIN carb cb ON cb.vehicle_id = e.id
    LEFT JOIN carb_devise cd ON cd.vehicle_id = e.id AND v_lit_carburant AND cb.nb_inconnus = 0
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
$function$;

-- Libelle du melange de bases (prix du bon CBG distinct du HT et du TTC).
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
                WHEN e.bases > 1 THEN 'bases de montant differentes melees (HT des factures du loueur, TTC des couts saisis D-082, prix du bon CBG pour le carburant D-237) : total non publie'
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

-- Droits d'execution de couts_engin et ratios_couts_engin : inchanges (CREATE OR REPLACE conserve les privileges).
