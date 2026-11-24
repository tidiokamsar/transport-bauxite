/*
  # Tableaux de bord par role (D-223 proposee) : indicateurs J1 et J2

  `tableau_de_bord_indicateurs(debut, fin, site, engin)` : une ligne par
  indicateur, au format de `indicateurs_pilotage` (domaine, code, libelle,
  valeur, unite, source, fiabilite, detail, periode, heure de calcul,
  nature) plus `verite` (niveau de verite du lot T4 : officiel, valide,
  provisoire, calcule, absent). Le tableau de bord l'appelle deux fois
  (periode choisie et periode precedente de meme duree) pour les tendances.

  Contenu :
  1. reprise de `indicateurs_pilotage` (filtre engin passe tel quel) ;
  2. J1 : tonnes retenues (ligne de reconciliation facturable) et
     provisoires disjointes (`v_tonnage_voyages`, D-192), part retenue,
     rotations terminees, temps de cycle moyen (`indicateurs_cycles`),
     ecarts du releve CBG non decides, factures CBG emises et encaissements
     par devise, factures en retard et creances ouvertes par devise ;
  3. J2 : factures Neemba a controler, ecart des factures Neemba controlees
     (somme des ecarts de ligne) par devise, cout par tonne par devise
     (`ratios_couts_engin`, publie seulement sur les engins chiffres).

  Regles :
  - SECURITY INVOKER : RLS et `site_permis` du lecteur s'appliquent aux
    tables lues. Les montants (factures, encaissements, Neemba) ne portent
    pas de site : pour un lecteur limite a un site, seules comptent les
    factures CBG rattachees a une reconciliation d'un site permis et les
    lignes Neemba d'un engin d'un site permis ; une piece non rattachable
    n'est jamais attribuee a un site.
  - Un domaine non lisible ressort « Non visible avec vos droits de
    lecture », valeur NULL, jamais 0. Aucune somme entre devises.
  - Un filtre engin sans objet pour un indicateur le rend « sans donnees »
    avec le motif, jamais avec une valeur non filtree.

  Additive et idempotente (CREATE OR REPLACE), aucune table, aucune donnee
  ecrite. Retour arriere : DROP FUNCTION public.tableau_de_bord_indicateurs(date, date, uuid, uuid)
  et public.tdb_creances_ouvertes(uuid).
*/

-- Creances ouvertes du perimetre a l'heure du calcul (interne au tableau de
-- bord), meme regle que v_creances : reste = TTC + avoirs EMIS (montants
-- negatifs, creer_avoir) - encaissements ; en retard si echeance < current_date.
-- Une facture dont la reconciliation couvre deux sites compte pour chacun.
-- SECURITY INVOKER : RLS du lecteur ; perimetre global relu ici (jamais
-- passe par l'appelant).
CREATE OR REPLACE FUNCTION public.tdb_creances_ouvertes(p_site uuid)
RETURNS TABLE (devise text, solde numeric, en_retard boolean)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $fn$
SELECT x.devise, x.solde, x.en_retard FROM (
  SELECT f.devise, f.montant_ttc + coalesce(av.m, 0) - coalesce(enc.m, 0) AS solde,
         (f.date_echeance IS NOT NULL AND f.date_echeance < current_date) AS en_retard
    FROM public.factures f
    LEFT JOIN public.reconciliations rc ON rc.id = f.reconciliation_id
    LEFT JOIN LATERAL (SELECT sum(e.montant) AS m FROM public.encaissements e WHERE e.facture_id = f.id) enc ON true
    LEFT JOIN LATERAL (SELECT sum(a.montant_ttc) AS m FROM public.factures a
                        WHERE a.facture_origine_id = f.id AND a.type = 'avoir' AND a.statut = 'emise') av ON true
   WHERE f.type = 'facture' AND f.statut = 'emise' AND f.date_emission <= current_date
     AND CASE WHEN p_site IS NOT NULL THEN (rc.site_depart_id = p_site OR rc.site_arrivee_id = p_site) AND coalesce(public.site_permis(p_site), false)
              ELSE coalesce(public.site_permis(NULL), false) OR coalesce(public.site_permis(rc.site_depart_id), false) OR coalesce(public.site_permis(rc.site_arrivee_id), false) END
) x
WHERE x.solde > 0;
$fn$;
REVOKE EXECUTE ON FUNCTION public.tdb_creances_ouvertes(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.tdb_creances_ouvertes(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.tableau_de_bord_indicateurs(
  p_debut date, p_fin date, p_site uuid DEFAULT NULL, p_vehicule uuid DEFAULT NULL
)
RETURNS TABLE (
  domaine text, code text, libelle text, valeur numeric, unite text, source text, fiabilite text, detail text,
  periode_debut date, periode_fin date, calcule_le timestamptz, nature text, verite text
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $fn$
DECLARE
  v_adm boolean := public.is_admin();
  -- Perimetre global (profil sans site ni affectation) : site_permis(NULL)
  -- n'est vrai que pour ce cas (20261121140000_organisation.sql).
  v_global boolean := coalesce(public.site_permis(NULL), false);
  v_site_ok boolean;
  v_trips boolean; v_fact boolean; v_contrats boolean; v_couts boolean;
  v_n integer; v_ret integer; v_prov integer; v_exclus integer; v_sans integer; v_k integer;
  v_t_ret numeric; v_t_prov numeric; v_lisible boolean; v_sans_cout integer;
  c_masque constant text := 'Non visible avec vos droits de lecture';
  c_engin constant text := 'Filtre engin sans objet pour cet indicateur';
  c_hors constant text := 'Site hors de votre périmètre de lecture';
  r record;
BEGIN
  IF p_debut IS NULL OR p_fin IS NULL OR p_fin < p_debut THEN
    RAISE EXCEPTION 'Periode invalide' USING ERRCODE = '22023';
  END IF;
  IF p_fin - p_debut > 366 THEN RAISE EXCEPTION 'Periode limitee a un an' USING ERRCODE = '22023'; END IF;
  v_trips := v_adm OR public.has_module_view('trips');
  v_fact := v_adm OR public.has_module_view('invoices') OR public.has_module_view('contracts');
  v_contrats := v_adm OR public.has_module_view('contracts');
  v_couts := v_adm OR public.has_module_view('reports');
  v_site_ok := p_site IS NULL OR coalesce(public.site_permis(p_site), false);

  -- 1. Indicateurs de reference (D-057, D-068, D-192), niveau de verite ajoute.
  RETURN QUERY
  SELECT i.domaine, i.code, i.libelle, i.valeur, i.unite, i.source, i.fiabilite, i.detail,
         i.periode_debut, i.periode_fin, i.calcule_le, coalesce(i.nature, 'periode'),
         CASE WHEN i.valeur IS NULL THEN 'absent'
              WHEN i.code IN ('tonnes_livrees', 'tonnes_acceptees', 'realisation', 'litres_par_tonne') THEN 'provisoire'
              WHEN i.code = 'litres_distribues' THEN 'valide'
              ELSE 'calcule' END
    FROM public.indicateurs_pilotage(p_debut, p_fin, p_site, NULL, p_vehicule, NULL) i;

  periode_debut := p_debut; periode_fin := p_fin; calcule_le := now(); nature := 'periode';

  -- 2. J1 : tonnage retenu et provisoire, disjoints (D-149, D-192).
  domaine := 'Production';
  SELECT count(*)::integer,
         count(*) FILTER (WHERE v.tonnes_retenues IS NOT NULL)::integer,
         count(*) FILTER (WHERE v.tonnes_retenues IS NULL AND v.tonnes_provisoires IS NOT NULL)::integer,
         count(*) FILTER (WHERE v.statut_ligne = 'exclue')::integer,
         count(*) FILTER (WHERE v.source_tonnage = 'sans poids')::integer,
         sum(v.tonnes_retenues), sum(v.tonnes_provisoires) FILTER (WHERE v.tonnes_retenues IS NULL),
         bool_and(v.retenu_lisible)
    INTO v_n, v_ret, v_prov, v_exclus, v_sans, v_t_ret, v_t_prov, v_lisible
    FROM public.v_tonnage_voyages v
   WHERE v.jour BETWEEN p_debut AND p_fin AND (p_site IS NULL OR v.departure_site_id = p_site)
     AND (p_vehicule IS NULL OR v.vehicle_id = p_vehicule);
  -- Rapprochement lisible : colonne retenu_lisible de la vue (RLS des
  -- reconciliations) ; sans ligne, droit du lecteur.
  v_lisible := v_fact AND coalesce(v_lisible, true);

  code := 'tonnes_retenues'; libelle := 'Tonnes retenues (rapprochement)'; unite := 't';
  source := 'v_tonnage_voyages : lignes de réconciliation facturables (D-192)';
  IF NOT v_site_ok THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_hors; verite := 'absent';
  ELSIF NOT v_trips OR NOT v_lisible THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; verite := 'absent';
  ELSIF v_ret = 0 THEN
    valeur := NULL; fiabilite := 'sans_donnees'; verite := 'absent';
    detail := CASE WHEN v_n = 0 THEN 'Aucun voyage livré sur la période'
                   ELSE v_n || ' voyage(s) livré(s), aucun retenu par une réconciliation' END;
  ELSE
    valeur := round(v_t_ret, 2); verite := 'valide';
    fiabilite := CASE WHEN v_prov > 0 OR v_sans > 0 THEN 'partielle' ELSE 'mesure' END;
    detail := nullif(concat_ws(' ; ',
      v_ret || ' voyage(s) retenu(s)',
      CASE WHEN v_prov > 0 THEN v_prov || ' voyage(s) encore provisoire(s), non comptés' END,
      CASE WHEN v_sans > 0 THEN v_sans || ' voyage(s) sans poids' END,
      CASE WHEN v_exclus > 0 THEN v_exclus || ' voyage(s) exclu(s)' END), '');
  END IF;
  RETURN NEXT;

  code := 'tonnes_provisoires'; libelle := 'Tonnes provisoires (non rapprochées)'; unite := 't';
  source := 'v_tonnage_voyages : relevé CBG rapproché, ticket CBG, pesée d''arrivée ou relevé KOGON, non encore retenus (D-192)';
  IF NOT v_lisible THEN
    -- Sans lecture du rapprochement, rien ne peut etre dit provisoire ou
    -- retenu : tonnage livre, nomme comme tel.
    libelle := 'Tonnage livré (réconciliation non lisible avec vos droits)';
  END IF;
  IF NOT v_site_ok THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_hors; verite := 'absent';
  ELSIF NOT v_trips THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; verite := 'absent';
  ELSIF v_prov = 0 THEN
    valeur := NULL; fiabilite := 'sans_donnees'; verite := 'absent';
    detail := CASE WHEN v_n = 0 THEN 'Aucun voyage livré sur la période' ELSE 'Aucun voyage au tonnage provisoire' END;
  ELSE
    valeur := round(v_t_prov, 2); verite := 'provisoire'; fiabilite := 'mesure';
    detail := CASE WHEN v_lisible THEN v_prov || ' voyage(s) ; jamais additionné au retenu'
                   ELSE v_prov || ' voyage(s) ; part retenue non lisible avec vos droits' END;
  END IF;
  RETURN NEXT;

  code := 'part_retenue'; libelle := 'Part des voyages livrés retenus'; unite := '%';
  source := 'voyages retenus / voyages livrés non exclus (v_tonnage_voyages)';
  IF NOT v_site_ok THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_hors; verite := 'absent';
  ELSIF NOT v_trips OR NOT v_lisible THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; verite := 'absent';
  ELSIF v_n - v_exclus <= 0 THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := 'Aucun voyage livré sur la période'; verite := 'absent';
  ELSE
    valeur := round(100.0 * v_ret / (v_n - v_exclus), 1); fiabilite := 'mesure'; verite := 'calcule';
    detail := v_ret || ' sur ' || (v_n - v_exclus) || ' voyage(s)';
  END IF;
  RETURN NEXT;

  domaine := 'Opérations'; code := 'rotations_terminees'; libelle := 'Rotations terminées'; unite := 'rotations';
  source := 'trips.etat (livré, accepté, clôturé) et date prévue';
  IF NOT v_site_ok THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_hors; verite := 'absent';
  ELSIF NOT v_trips THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; verite := 'absent';
  ELSE
    SELECT count(*)::numeric INTO valeur FROM public.trips t
     WHERE t.planned_date BETWEEN p_debut AND p_fin AND t.etat IN ('DELIVERED', 'ACCEPTED', 'CLOSED')
       AND (p_site IS NULL OR t.departure_site_id = p_site)
       AND (p_vehicule IS NULL OR t.vehicle_id = p_vehicule);
    IF valeur = 0 THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := 'Aucune rotation terminée sur la période'; verite := 'absent';
    ELSE fiabilite := 'mesure'; detail := NULL; verite := 'calcule'; END IF;
  END IF;
  RETURN NEXT;

  code := 'temps_cycle'; libelle := 'Temps de cycle moyen'; unite := 'min';
  source := 'indicateurs_cycles (temps_cycle, dimension globale ; D-162)';
  IF NOT v_site_ok THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_hors; verite := 'absent';
  ELSIF NOT v_trips THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; verite := 'absent';
  ELSIF p_vehicule IS NOT NULL THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_engin; verite := 'absent';
  ELSE
    valeur := NULL; fiabilite := 'sans_donnees'; verite := 'absent'; detail := 'Aucune rotation au cycle mesurable sur la période';
    FOR r IN SELECT x.moyenne, x.rotations, x.couvertes, x.fiabilite_pct
               FROM public.indicateurs_cycles(p_debut, p_fin, 'global', p_site) x
              WHERE x.indicateur = 'temps_cycle' LIMIT 1 LOOP
      IF r.moyenne IS NOT NULL AND coalesce(r.couvertes, 0) > 0 THEN
        valeur := round(r.moyenne, 1); verite := 'calcule';
        fiabilite := CASE WHEN r.fiabilite_pct < 100 THEN 'partielle' ELSE 'mesure' END;
        detail := r.couvertes || ' rotation(s) mesurée(s) sur ' || coalesce(r.rotations, 0);
      END IF;
    END LOOP;
  END IF;
  RETURN NEXT;

  domaine := 'Tickets CBG'; code := 'ecarts_releve_ouverts'; libelle := 'Écarts du relevé CBG non décidés'; unite := 'écarts';
  source := 'ecarts_releve_cbg (relevés non annulés chevauchant la période, hors concordants)';
  IF NOT v_site_ok THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_hors; verite := 'absent';
  ELSIF NOT v_trips THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_masque; verite := 'absent';
  ELSIF p_vehicule IS NOT NULL THEN
    valeur := NULL; fiabilite := 'sans_donnees'; detail := c_engin; verite := 'absent';
  ELSE
    SELECT count(*) FILTER (WHERE e.decision IS NULL AND e.nature <> 'concordant')::numeric, count(DISTINCT rc.id)::integer
      INTO valeur, v_k
      FROM public.releves_cbg rc LEFT JOIN public.ecarts_releve_cbg e ON e.releve_id = rc.id
     WHERE rc.annule_le IS NULL AND rc.periode_debut <= p_fin AND rc.periode_fin >= p_debut
       AND (p_site IS NULL OR rc.site_id = p_site);
    IF v_k = 0 THEN valeur := NULL; fiabilite := 'sans_donnees'; detail := 'Aucun relevé CBG importé pour la période'; verite := 'absent';
    ELSE fiabilite := 'mesure'; detail := v_k || ' relevé(s) importé(s)'; verite := 'calcule'; END IF;
  END IF;
  RETURN NEXT;

  -- Facturation CBG et encaissements : par devise, jamais additionnes.
  -- Brut (factures emises), avoirs emis (montants negatifs, creer_avoir) et
  -- net = brut + avoirs, par date d'emission.
  domaine := 'Facturation';
  source := 'factures et avoirs émis, date d''émission ; site par la réconciliation (celle de la facture d''origine pour un avoir) ; une facture dont la réconciliation couvre deux sites compte pour chacun';
  IF NOT v_fact OR NOT v_site_ok OR p_vehicule IS NOT NULL THEN
    valeur := NULL; unite := NULL; fiabilite := 'sans_donnees'; verite := 'absent';
    detail := CASE WHEN NOT v_fact THEN c_masque WHEN NOT v_site_ok THEN c_hors ELSE c_engin END;
    code := 'factures_emises'; libelle := 'Factures CBG émises (TTC)'; RETURN NEXT;
    code := 'facturation_nette'; libelle := 'Facturation CBG nette (TTC, après avoirs)'; RETURN NEXT;
  ELSE
    v_k := 0;
    FOR r IN
      SELECT f.devise,
             sum(f.montant_ttc) FILTER (WHERE f.type = 'facture') AS brut,
             count(*) FILTER (WHERE f.type = 'facture')::integer AS n,
             sum(f.montant_ttc) FILTER (WHERE f.type = 'avoir') AS avoirs,
             count(*) FILTER (WHERE f.type = 'avoir')::integer AS na
        FROM public.factures f
        LEFT JOIN public.factures o ON o.id = f.facture_origine_id
        LEFT JOIN public.reconciliations rc ON rc.id = coalesce(f.reconciliation_id, o.reconciliation_id)
       WHERE f.type IN ('facture', 'avoir') AND f.statut = 'emise' AND f.date_emission BETWEEN p_debut AND p_fin
         AND CASE WHEN p_site IS NOT NULL THEN rc.site_depart_id = p_site OR rc.site_arrivee_id = p_site
                  ELSE v_global OR coalesce(public.site_permis(rc.site_depart_id), false) OR coalesce(public.site_permis(rc.site_arrivee_id), false) END
       GROUP BY f.devise ORDER BY f.devise
    LOOP
      v_k := v_k + 1;
      unite := r.devise; fiabilite := 'mesure'; verite := 'officiel';
      code := 'factures_emises_' || lower(r.devise); libelle := 'Factures CBG émises (TTC, ' || r.devise || ')';
      valeur := round(coalesce(r.brut, 0), 2);
      detail := r.n || ' facture(s) émise(s), montant brut avant avoirs';
      RETURN NEXT;
      code := 'facturation_nette_' || lower(r.devise); libelle := 'Facturation CBG nette (TTC, ' || r.devise || ', après avoirs)';
      valeur := round(coalesce(r.brut, 0) + coalesce(r.avoirs, 0), 2);
      detail := 'dont avoirs émis : ' || to_char(round(coalesce(r.avoirs, 0), 2), 'FM999999999999990.00') || ' ' || r.devise || ' (' || r.na || ' avoir(s))';
      RETURN NEXT;
    END LOOP;
    IF v_k = 0 THEN
      valeur := NULL; unite := NULL; fiabilite := 'sans_donnees'; verite := 'absent';
      detail := 'Aucune facture ni aucun avoir émis sur la période';
      code := 'factures_emises'; libelle := 'Factures CBG émises (TTC)'; RETURN NEXT;
      code := 'facturation_nette'; libelle := 'Facturation CBG nette (TTC, après avoirs)'; RETURN NEXT;
    END IF;
  END IF;

  source := 'encaissements (date d''encaissement) des factures émises ; site par la réconciliation ; une facture dont la réconciliation couvre deux sites compte pour chacun';
  IF NOT v_fact OR NOT v_site_ok OR p_vehicule IS NOT NULL THEN
    code := 'encaissements'; libelle := 'Encaissements'; valeur := NULL; unite := NULL; fiabilite := 'sans_donnees'; verite := 'absent';
    detail := CASE WHEN NOT v_fact THEN c_masque WHEN NOT v_site_ok THEN c_hors ELSE c_engin END;
    RETURN NEXT;
  ELSE
    v_k := 0;
    FOR r IN
      SELECT f.devise, sum(e.montant) AS montant, count(*)::integer AS n
        FROM public.encaissements e
        JOIN public.factures f ON f.id = e.facture_id
        LEFT JOIN public.reconciliations rc ON rc.id = f.reconciliation_id
       WHERE e.date_encaissement BETWEEN p_debut AND p_fin
         AND CASE WHEN p_site IS NOT NULL THEN rc.site_depart_id = p_site OR rc.site_arrivee_id = p_site
                  ELSE v_global OR coalesce(public.site_permis(rc.site_depart_id), false) OR coalesce(public.site_permis(rc.site_arrivee_id), false) END
       GROUP BY f.devise ORDER BY f.devise
    LOOP
      v_k := v_k + 1;
      code := 'encaissements_' || lower(r.devise); libelle := 'Encaissements (' || r.devise || ')';
      valeur := round(r.montant, 2); unite := r.devise; fiabilite := 'mesure'; verite := 'calcule';
      detail := r.n || ' encaissement(s) saisi(s)';
      RETURN NEXT;
    END LOOP;
    IF v_k = 0 THEN
      code := 'encaissements'; libelle := 'Encaissements'; valeur := NULL; unite := NULL;
      fiabilite := 'sans_donnees'; verite := 'absent'; detail := 'Aucun encaissement saisi sur la période';
      RETURN NEXT;
    END IF;
  END IF;

  -- Creances a l'heure du calcul (toutes dates d'emission du perimetre).
  nature := 'instantane';
  source := 'factures émises : TTC + avoirs émis (négatifs) - encaissements, comme v_creances ; échéance dépassée à la date du jour ; une facture dont la réconciliation couvre deux sites compte pour chacun';
  IF NOT v_fact OR NOT v_site_ok OR p_vehicule IS NOT NULL THEN
    code := 'factures_en_retard'; libelle := 'Factures CBG en retard de paiement'; valeur := NULL; unite := 'factures';
    fiabilite := 'sans_donnees'; verite := 'absent';
    detail := CASE WHEN NOT v_fact THEN c_masque WHEN NOT v_site_ok THEN c_hors ELSE c_engin END;
    RETURN NEXT;
    code := 'creances_ouvertes'; libelle := 'Créances clients ouvertes'; unite := NULL; RETURN NEXT;
  ELSE
    code := 'factures_en_retard'; libelle := 'Factures CBG en retard de paiement'; unite := 'factures';
    SELECT count(*) FILTER (WHERE c.en_retard)::numeric INTO valeur FROM public.tdb_creances_ouvertes(p_site) c;
    fiabilite := 'mesure'; verite := 'calcule'; detail := 'Une facture sans échéance saisie n''est jamais comptée en retard';
    RETURN NEXT;

    v_k := 0;
    FOR r IN SELECT c.devise, sum(c.solde) AS solde, count(*)::integer AS n FROM public.tdb_creances_ouvertes(p_site) c GROUP BY c.devise ORDER BY c.devise LOOP
      v_k := v_k + 1;
      code := 'creances_ouvertes_' || lower(r.devise); libelle := 'Créances clients ouvertes (' || r.devise || ')';
      valeur := round(r.solde, 2); unite := r.devise; fiabilite := 'mesure'; verite := 'calcule';
      detail := r.n || ' facture(s) non soldée(s)';
      RETURN NEXT;
    END LOOP;
    IF v_k = 0 THEN
      code := 'creances_ouvertes'; libelle := 'Créances clients ouvertes'; valeur := NULL; unite := NULL;
      fiabilite := 'sans_donnees'; verite := 'absent'; detail := 'Aucune facture émise non soldée';
      RETURN NEXT;
    END IF;
  END IF;

  -- 3. J2 : controle des factures Neemba (D-032, D-033). Une facture compte
  -- par ses lignes rattachees a un engin du perimetre ; une ligne sans engin
  -- ne compte que pour un lecteur global sans filtre.
  domaine := 'Neemba';
  code := 'factures_neemba_a_controler'; libelle := 'Factures Neemba à contrôler'; unite := 'factures'; nature := 'instantane';
  source := 'factures_fournisseur au statut saisie (à l''heure du calcul)';
  IF NOT v_contrats OR NOT v_site_ok THEN
    valeur := NULL; fiabilite := 'sans_donnees'; verite := 'absent'; detail := CASE WHEN NOT v_contrats THEN c_masque ELSE c_hors END;
  ELSE
    SELECT count(*)::numeric INTO valeur FROM public.factures_fournisseur ff
     WHERE ff.statut = 'saisie'
       AND ((v_global AND p_site IS NULL AND p_vehicule IS NULL)
            OR EXISTS (SELECT 1 FROM public.factures_fournisseur_lignes l JOIN public.vehicles ve ON ve.id = l.vehicle_id
                        WHERE l.facture_id = ff.id AND (p_site IS NULL OR ve.site_id = p_site)
                          AND (p_vehicule IS NULL OR ve.id = p_vehicule)));
    fiabilite := 'mesure'; verite := 'calcule'; detail := NULL;
  END IF;
  RETURN NEXT;

  nature := 'periode';
  source := 'factures_fournisseur contrôlées dont la période est comprise dans la période demandée : somme des écarts de ligne (facturé - attendu)';
  IF NOT v_contrats OR NOT v_site_ok THEN
    code := 'ecart_neemba'; libelle := 'Écart des factures Neemba contrôlées'; valeur := NULL; unite := NULL;
    fiabilite := 'sans_donnees'; verite := 'absent'; detail := CASE WHEN NOT v_contrats THEN c_masque ELSE c_hors END;
    RETURN NEXT;
  ELSE
    v_k := 0;
    FOR r IN
      SELECT ff.devise, sum(l.ecart) AS ecart, count(DISTINCT ff.id)::integer AS n,
             count(*) FILTER (WHERE l.ecart IS NULL)::integer AS lignes_sans_ecart
        FROM public.factures_fournisseur ff
        JOIN public.factures_fournisseur_lignes l ON l.facture_id = ff.id
        LEFT JOIN public.vehicles ve ON ve.id = l.vehicle_id
       WHERE ff.statut IN ('controlee', 'notifiee', 'regularisee', 'conforme')
         AND ff.periode_debut >= p_debut AND ff.periode_fin <= p_fin
         AND CASE WHEN v_global AND p_site IS NULL AND p_vehicule IS NULL THEN true
                  ELSE ve.id IS NOT NULL AND (p_site IS NULL OR ve.site_id = p_site) AND (p_vehicule IS NULL OR ve.id = p_vehicule) END
       GROUP BY ff.devise ORDER BY ff.devise
    LOOP
      v_k := v_k + 1;
      code := 'ecart_neemba_' || lower(r.devise); libelle := 'Écart des factures Neemba contrôlées (' || r.devise || ')';
      valeur := round(r.ecart, 2); unite := r.devise; verite := CASE WHEN r.ecart IS NULL THEN 'absent' ELSE 'calcule' END;
      fiabilite := CASE WHEN r.ecart IS NULL THEN 'sans_donnees' WHEN r.lignes_sans_ecart > 0 THEN 'partielle' ELSE 'mesure' END;
      detail := concat_ws(' ; ', r.n || ' facture(s) contrôlée(s)',
        CASE WHEN r.lignes_sans_ecart > 0 THEN r.lignes_sans_ecart || ' ligne(s) sans écart calculé' END,
        CASE WHEN NOT (v_global AND p_site IS NULL AND p_vehicule IS NULL) THEN 'lignes des engins du périmètre seulement' END);
      RETURN NEXT;
    END LOOP;
    IF v_k = 0 THEN
      code := 'ecart_neemba'; libelle := 'Écart des factures Neemba contrôlées'; valeur := NULL; unite := NULL;
      fiabilite := 'sans_donnees'; verite := 'absent';
      detail := 'Aucune facture Neemba contrôlée dont la période est comprise dans la période demandée';
      RETURN NEXT;
    END IF;
  END IF;

  -- Cout par tonne (D-197) : sur les engins dont le total reel et le tonnage
  -- retenu sont mesures ; les autres sont comptes, jamais estimes.
  domaine := 'Coûts';
  source := 'ratios_couts_engin : total réel / tonnes retenues, engins chiffrés seulement (D-197) ; engins sans coût mesuré comptés non chiffrés';
  IF NOT v_couts OR NOT v_site_ok THEN
    code := 'cout_par_tonne'; libelle := 'Coût par tonne'; valeur := NULL; unite := NULL;
    fiabilite := 'sans_donnees'; verite := 'absent'; detail := CASE WHEN NOT v_couts THEN c_masque ELSE c_hors END;
    RETURN NEXT;
  ELSE
    -- Engins sans aucun cout mesure (aucune ligne portant une devise) : non chiffres.
    SELECT count(*)::integer INTO v_sans_cout FROM (
      SELECT x.vehicle_id FROM public.ratios_couts_engin(p_debut, p_fin, p_site) x
       WHERE (p_vehicule IS NULL OR x.vehicle_id = p_vehicule)
       GROUP BY x.vehicle_id HAVING count(x.devise) = 0) z;
    v_k := 0;
    FOR r IN
      SELECT x.devise,
             sum(x.total_reel) FILTER (WHERE x.total_reel IS NOT NULL AND x.tonnes > 0) AS total,
             sum(x.tonnes) FILTER (WHERE x.total_reel IS NOT NULL AND x.tonnes > 0) AS tonnes,
             count(*) FILTER (WHERE x.total_reel IS NOT NULL AND x.tonnes > 0)::integer AS chiffres,
             count(*) FILTER (WHERE NOT (x.total_reel IS NOT NULL AND x.tonnes > 0))::integer AS non_chiffres
        FROM public.ratios_couts_engin(p_debut, p_fin, p_site) x
       WHERE x.devise IS NOT NULL AND (p_vehicule IS NULL OR x.vehicle_id = p_vehicule)
       GROUP BY x.devise ORDER BY x.devise
    LOOP
      v_k := v_k + 1;
      code := 'cout_par_tonne_' || lower(r.devise); libelle := 'Coût par tonne (' || r.devise || ')'; unite := r.devise || '/t';
      IF r.chiffres = 0 THEN
        valeur := NULL; fiabilite := 'sans_donnees'; verite := 'absent';
        detail := (r.non_chiffres + v_sans_cout) || ' engin(s) non chiffré(s) (sans total réel, sans tonnage retenu ou sans aucun coût mesuré)';
      ELSE
        valeur := round(r.total / r.tonnes, 2); verite := 'calcule';
        fiabilite := CASE WHEN r.non_chiffres + v_sans_cout > 0 THEN 'partielle' ELSE 'mesure' END;
        detail := concat_ws(' ; ', r.chiffres || ' engin(s) chiffré(s)',
          CASE WHEN r.non_chiffres + v_sans_cout > 0 THEN (r.non_chiffres + v_sans_cout) || ' engin(s) non chiffré(s), exclu(s), dont '
            || v_sans_cout || ' sans aucun coût mesuré' END);
      END IF;
      RETURN NEXT;
    END LOOP;
    IF v_k = 0 THEN
      code := 'cout_par_tonne'; libelle := 'Coût par tonne'; valeur := NULL; unite := NULL;
      fiabilite := 'sans_donnees'; verite := 'absent';
      detail := 'Aucun coût mesuré par engin sur la période' || CASE WHEN v_sans_cout > 0 THEN ' (' || v_sans_cout || ' engin(s) sans aucun coût mesuré)' ELSE '' END;
      RETURN NEXT;
    END IF;
  END IF;
END;
$fn$;

REVOKE EXECUTE ON FUNCTION public.tableau_de_bord_indicateurs(date, date, uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.tableau_de_bord_indicateurs(date, date, uuid, uuid) TO authenticated;
COMMENT ON FUNCTION public.tableau_de_bord_indicateurs(date, date, uuid, uuid) IS
  'D-223 (proposee) : indicateurs J1 et J2 des tableaux de bord par role, avec periode, source, fiabilite, niveau de verite et heure de calcul ; SECURITY INVOKER, montants par devise, perimetre de site du lecteur.';
