/*
  # Rapports periodiques (D-253 proposee) : journalier, hebdomadaire,
  # mensuel de direction, periode libre, et rapports a produire

  Complete l'existant sans le recopier :
  - `indicateurs_exploitation` (D-058, reprise D-155) reste la base des
    rapports d'exploitation ; `rapport_journalier`, `rapport_mensuel`,
    `rapport_shift` et `figer_rapport` ne sont PAS modifies ;
  - `tableau_de_bord_indicateurs` (D-223) fournit les indicateurs J1 et J2
    (tonnage retenu et provisoire, cycle, ecarts du releve CBG,
    facturation, encaissements, creances, Neemba, cout par tonne) ;
  - les documents officiels restent ceux du moteur (D-137, D-175) :
    RAPPORT-JOUR, ETAT-MENS-PROD, ETAT-NEEMBA, generes par
    `generer_document_periode` / `generer_etat_mensuel_production`.

  1. `rapport_periodique(debut, fin, site, portee)` : lignes au format des
     rapports standard (rang, section, indicateur, valeur, unite,
     manquants, source, remarque).
     - portee 'exploitation' : indicateurs d'exploitation + tonnes
       provisoires et retenues, part retenue, temps de cycle, ecarts du
       releve CBG non decides ;
     - portee 'direction' : la meme chose + registre carburant (livraisons,
       receptions, distribution validee, ecarts d'inventaire valides),
       facturation CBG, encaissements et creances par devise, Neemba,
       cout par tonne par devise.
     Neemba : reserve aux profils sans site (site_permis(NULL)) et sans
     filtre de site (camions communs a tous les sites) ; pour un
     profil limite a un site, une ligne « Reservee aux comptes sans site »,
     jamais une valeur partielle.
  2. `rapports_a_produire(debut, fin, site)` : rapports attendus par
     periode et etat (genere, a_generer, en_cours, a_venir, sans_donnees,
     non_visible, reserve) : rapports de poste figes, RAPPORT-JOUR par site
     et jour, ETAT-MENS-PROD par site et mois, ETAT-NEEMBA par mois
     (perimetre global). Aucun envoi, aucune generation automatique.

  Regles : SECURITY INVOKER (RLS et perimetre du lecteur), search_path vide,
  aucune ecriture, aucune valeur estimee (absence = NULL et remarque), aucune
  somme entre devises, periode limitee a un an, site hors perimetre refuse.
  Additive et idempotente (CREATE OR REPLACE). Retour arriere :
  DROP FUNCTION public.rapport_periodique(date, date, uuid, text) ;
  DROP FUNCTION public.rapports_a_produire(date, date, uuid).
*/

CREATE OR REPLACE FUNCTION public.rapport_periodique(
  p_debut date, p_fin date, p_site uuid DEFAULT NULL, p_portee text DEFAULT 'exploitation'
)
RETURNS TABLE (rang integer, section text, indicateur text, valeur numeric, unite text, manquants integer, source text, remarque text)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $fn$
#variable_conflict use_column
DECLARE
  v_adm boolean := public.is_admin();
  -- Perimetre global : profil sans site ni affectation (20261121140000_organisation.sql).
  v_global boolean := coalesce(public.site_permis(NULL), false);
  v_fuel boolean;
  v_tdb jsonb;
  c_masque constant text := 'Non visible avec vos droits de lecture';
BEGIN
  IF p_debut IS NULL OR p_fin IS NULL OR p_fin < p_debut THEN
    RAISE EXCEPTION 'Periode invalide : dates de debut et de fin requises, dans l''ordre' USING ERRCODE = '22023';
  END IF;
  IF p_fin - p_debut > 366 THEN RAISE EXCEPTION 'Periode limitee a un an' USING ERRCODE = '22023'; END IF;
  IF p_portee IS NULL OR p_portee NOT IN ('exploitation', 'direction') THEN
    RAISE EXCEPTION 'Portee de rapport inconnue (exploitation ou direction)' USING ERRCODE = '22023';
  END IF;
  IF p_site IS NOT NULL AND NOT coalesce(public.site_permis(p_site), false) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre de lecture' USING ERRCODE = '42501';
  END IF;
  v_fuel := v_adm OR public.has_module_view('fuel');

  -- 1. Indicateurs d'exploitation (D-058), inchanges.
  RETURN QUERY SELECT i.rang, i.section, i.indicateur, i.valeur, i.unite, i.manquants, i.source, i.remarque
                 FROM public.indicateurs_exploitation(p_debut, p_fin, p_site, NULL) i;

  -- 2. Indicateurs J1 et J2 du tableau de bord (D-223), calcules une fois.
  SELECT coalesce(jsonb_agg(to_jsonb(x) || jsonb_build_object('ordre', n) ORDER BY n), '[]'::jsonb) INTO v_tdb
    FROM public.tableau_de_bord_indicateurs(p_debut, p_fin, p_site, NULL) WITH ORDINALITY AS x(domaine, code, libelle, valeur, unite, source,
           fiabilite, detail, periode_debut, periode_fin, calcule_le, nature, verite, n);

  RETURN QUERY
  SELECT CASE t.code WHEN 'tonnes_provisoires' THEN 14 WHEN 'tonnes_retenues' THEN 15 WHEN 'part_retenue' THEN 16
                     WHEN 'temps_cycle' THEN 26 ELSE 43 END,
         CASE WHEN t.code IN ('tonnes_provisoires', 'tonnes_retenues', 'part_retenue') THEN 'Production'
              WHEN t.code = 'temps_cycle' THEN 'Voyages' ELSE 'Tickets CBG' END,
         t.libelle, t.valeur, t.unite, NULL::integer, t.source,
         CASE WHEN t.valeur IS NULL THEN coalesce(t.detail, 'Sans données') ELSE t.detail END
    FROM jsonb_to_recordset(v_tdb) AS t(code text, libelle text, valeur numeric, unite text, source text, detail text)
   WHERE t.code IN ('tonnes_provisoires', 'tonnes_retenues', 'part_retenue', 'temps_cycle', 'ecarts_releve_ouverts');

  IF p_portee = 'exploitation' THEN RETURN; END IF;

  -- 3. Registre carburant (D-041) : livraisons CBG, receptions, distribution
  -- validee, ecarts d'inventaire valides (mesure - theorique ; negatif =
  -- manquant en cuve). Site : site de la livraison ou du stockage.
  RETURN QUERY
  WITH l AS (
    SELECT lv.volume_litres, rc.volume_accepte
      FROM public.livraisons_carburant_cbg lv
      LEFT JOIN public.receptions_carburant rc ON rc.livraison_id = lv.id
     WHERE lv.date_livraison BETWEEN p_debut AND p_fin AND (p_site IS NULL OR lv.site_id = p_site)
  ),
  la AS (
    SELECT count(*) AS n, sum(l.volume_litres) AS livre, sum(l.volume_accepte) AS accepte,
           count(*) FILTER (WHERE l.volume_accepte IS NULL) AS sans_reception,
           sum(l.volume_litres - l.volume_accepte) FILTER (WHERE l.volume_accepte IS NOT NULL) AS ecart
      FROM l
  ),
  di AS (
    SELECT sum(-m.variation) FILTER (WHERE m.statut = 'valide') AS litres,
           count(*) FILTER (WHERE m.statut = 'a_valider') AS a_valider
      FROM public.mouvements_carburant m
      JOIN public.stockages_carburant s ON s.id = m.stockage_id
     WHERE m.type = 'distribution'
       AND m.date_mouvement >= p_debut::timestamptz AND m.date_mouvement < (p_fin + 1)::timestamptz
       AND (p_site IS NULL OR s.site_id = p_site)
       AND NOT EXISTS (SELECT 1 FROM public.mouvements_carburant a
                        WHERE a.annule_mouvement_id = m.id AND a.statut = 'valide')
  ),
  iv AS (
    SELECT count(*) FILTER (WHERE i.statut = 'valide') AS valides,
           count(*) FILTER (WHERE i.statut = 'a_valider') AS a_valider,
           sum(i.ecart) FILTER (WHERE i.statut = 'valide') AS ecart
      FROM public.inventaires_carburant i
      JOIN public.stockages_carburant s ON s.id = i.stockage_id
     WHERE i.date_mesure >= p_debut::timestamptz AND i.date_mesure < (p_fin + 1)::timestamptz
       AND (p_site IS NULL OR s.site_id = p_site)
  )
  SELECT x.rang, 'Carburant', x.indicateur,
         CASE WHEN v_fuel THEN x.valeur END, 'L',
         CASE WHEN v_fuel THEN x.manquants::integer END, x.source,
         CASE WHEN NOT v_fuel THEN c_masque WHEN x.valeur IS NULL THEN coalesce(x.vide, 'Sans données') ELSE x.remarque END
    FROM la, di, iv, LATERAL (VALUES
      (53, 'Livraisons CBG (bons de livraison)', la.livre, NULL::bigint, 'livraisons_carburant_cbg (date de livraison)',
           la.n || ' livraison(s)', 'Aucune livraison enregistrée sur la période'),
      (54, 'Volume accepté à la réception', la.accepte, la.sans_reception, 'receptions_carburant',
           CASE WHEN la.sans_reception > 0 THEN la.sans_reception || ' livraison(s) sans réception enregistrée' END,
           CASE WHEN la.n > 0 THEN 'Aucune réception enregistrée' END),
      (55, 'Écart livraison - réception', la.ecart, NULL::bigint, 'livraisons et réceptions (livré - accepté)',
           'Livraisons réceptionnées seulement ; positif : volume livré non accepté', NULL),
      (56, 'Distribution validée au registre', di.litres, di.a_valider, 'mouvements_carburant (distribution validée, hors annulées)',
           CASE WHEN di.a_valider > 0 THEN di.a_valider || ' distribution(s) à valider, non comptée(s)' END, NULL),
      (57, 'Écarts d''inventaire validés', iv.ecart, iv.a_valider, 'inventaires_carburant (validés ; mesuré - théorique)',
           iv.valides || ' inventaire(s) validé(s) ; négatif : manquant en cuve', 'Aucun inventaire validé sur la période')
    ) AS x(rang, indicateur, valeur, manquants, source, remarque, vide);

  -- 4. Facturation CBG, encaissements et creances (par devise, jamais additionnees).
  RETURN QUERY
  SELECT 200 + (row_number() OVER (ORDER BY t.ordre))::integer, 'Facturation CBG', t.libelle, t.valeur, t.unite, NULL::integer, t.source,
         CASE WHEN t.valeur IS NULL THEN coalesce(t.detail, 'Sans données')
              ELSE concat_ws(' ; ', t.detail, CASE WHEN t.nature = 'instantane' THEN 'à l''heure du calcul' END) END
    FROM jsonb_to_recordset(v_tdb) AS t(domaine text, libelle text, valeur numeric, unite text, source text, detail text, nature text, ordre integer)
   WHERE t.domaine = 'Facturation';

  -- 5. Neemba : factures lisibles par les seuls profils globaux, sans filtre
  -- de site (camions communs a tous les sites, PR #225 ; regle reprise de
  -- tableau_de_bord_indicateurs, 20261225091000).
  IF v_global AND p_site IS NOT NULL THEN
    RETURN QUERY SELECT 301, 'Neemba (loueur)', 'Factures Neemba et écarts de contrôle', NULL::numeric, NULL::text, NULL::integer,
      'factures_fournisseur'::text, 'Factures Neemba non rattachées à un site (camions communs à tous les sites) : choisir tous les sites'::text;
  ELSIF v_global THEN
    RETURN QUERY
    SELECT 300 + (row_number() OVER (ORDER BY t.ordre))::integer, 'Neemba (loueur)', t.libelle, t.valeur, t.unite, NULL::integer, t.source,
           CASE WHEN t.valeur IS NULL THEN coalesce(t.detail, 'Sans données')
                ELSE concat_ws(' ; ', t.detail, CASE WHEN t.nature = 'instantane' THEN 'à l''heure du calcul' END) END
      FROM jsonb_to_recordset(v_tdb) AS t(domaine text, libelle text, valeur numeric, unite text, source text, detail text, nature text, ordre integer)
     WHERE t.domaine = 'Neemba';
  ELSE
    RETURN QUERY SELECT 301, 'Neemba (loueur)', 'Factures Neemba et écarts de contrôle', NULL::numeric, NULL::text, NULL::integer,
      'factures_fournisseur'::text, 'Réservée aux comptes sans site : les factures Neemba ne sont lisibles que par les profils globaux'::text;
  END IF;

  -- 6. Cout par tonne (D-197), par devise.
  RETURN QUERY
  SELECT 400 + (row_number() OVER (ORDER BY t.ordre))::integer, 'Coût par tonne', t.libelle, t.valeur, t.unite, NULL::integer, t.source,
         CASE WHEN t.valeur IS NULL THEN coalesce(t.detail, 'Sans données') ELSE t.detail END
    FROM jsonb_to_recordset(v_tdb) AS t(domaine text, libelle text, valeur numeric, unite text, source text, detail text, ordre integer)
   WHERE t.domaine = 'Coûts';
END;
$fn$;

REVOKE EXECUTE ON FUNCTION public.rapport_periodique(date, date, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rapport_periodique(date, date, uuid, text) TO authenticated;
COMMENT ON FUNCTION public.rapport_periodique(date, date, uuid, text) IS
  'D-253 (proposee) : rapport d''exploitation ou de direction sur une periode libre (jour, semaine, mois, periode) ; indicateurs_exploitation + J1/J2 de tableau_de_bord_indicateurs + registre carburant ; SECURITY INVOKER, Neemba reserve aux profils globaux.';

CREATE OR REPLACE FUNCTION public.rapports_a_produire(p_debut date, p_fin date, p_site uuid DEFAULT NULL)
RETURNS TABLE (
  rang integer, famille text, code text, libelle text, site_id uuid, site text, periode_debut date, periode_fin date,
  etat text, reference text, document_id uuid, statut_document text, detail text, calcule_le timestamptz
)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $fn$
#variable_conflict use_column
DECLARE
  v_adm boolean := public.is_admin();
  v_global boolean := coalesce(public.site_permis(NULL), false);
  v_rep boolean; v_trips boolean; v_maint boolean; v_fiches boolean;
  c_masque constant text := 'Non visible avec vos droits de lecture';
BEGIN
  IF p_debut IS NULL OR p_fin IS NULL OR p_fin < p_debut THEN
    RAISE EXCEPTION 'Periode invalide : dates de debut et de fin requises, dans l''ordre' USING ERRCODE = '22023';
  END IF;
  IF p_fin - p_debut > 366 THEN RAISE EXCEPTION 'Periode limitee a un an' USING ERRCODE = '22023'; END IF;
  IF p_site IS NOT NULL AND NOT coalesce(public.site_permis(p_site), false) THEN
    RAISE EXCEPTION 'Site hors de votre perimetre de lecture' USING ERRCODE = '42501';
  END IF;
  v_rep := v_adm OR public.has_module_view('reports');
  v_trips := v_adm OR public.has_module_view('trips');
  v_maint := v_adm OR public.has_module_view('maintenance');
  v_fiches := v_trips OR v_maint;

  -- 1. Rapports de poste : un rapport fige par poste clos ou valide (figer_rapport, type shift).
  RETURN QUERY
  SELECT 1, 'poste', 'RAPPORT-SHIFT', 'Rapport de poste (figé)', p.site_id, s.name::text, p.date_poste, p.date_poste,
         CASE WHEN NOT v_rep THEN 'non_visible' WHEN rf.id IS NOT NULL THEN 'genere'
              WHEN p.statut = 'ouvert' THEN 'en_cours' ELSE 'a_generer' END,
         CASE WHEN v_rep THEN rf.numero::text END, NULL::uuid, NULL::text,
         CASE WHEN NOT v_rep THEN c_masque
              ELSE concat_ws(' ; ', coalesce(w.display_name::text, 'Shift'),
                CASE p.statut WHEN 'ouvert' THEN 'poste ouvert : se fige après sa clôture' WHEN 'cloture' THEN 'poste clos' ELSE 'poste validé' END) END,
         now()
    FROM public.postes p
    JOIN public.sites s ON s.id = p.site_id
    LEFT JOIN public.work_shifts w ON w.id = p.shift_id
    LEFT JOIN LATERAL (SELECT x.id, x.numero FROM public.rapports_figes x WHERE x.poste_id = p.id AND x.type = 'shift'
                        ORDER BY x.fige_le DESC LIMIT 1) rf ON true
   WHERE p.date_poste BETWEEN p_debut AND p_fin AND (p_site IS NULL OR p.site_id = p_site);

  -- 2. Rapport journalier de production (RAPPORT-JOUR) : un par site et par jour.
  -- Donnees : rotations validees (ACCEPTED, CLOSED) ou pointages de fiches
  -- validees, comme le refus de generer_document_periode.
  RETURN QUERY
  SELECT 2, 'journalier', 'RAPPORT-JOUR', 'Rapport journalier de production', s.id, s.name::text, j.jour, j.jour,
         CASE WHEN NOT v_rep THEN 'non_visible' WHEN d.id IS NOT NULL THEN 'genere'
              WHEN j.jour > current_date THEN 'a_venir' WHEN j.jour = current_date THEN 'en_cours'
              WHEN NOT v_fiches THEN 'non_visible'
              WHEN NOT (rot.n > 0 OR pt.n > 0) THEN 'sans_donnees' ELSE 'a_generer' END,
         d.document_number::text, d.id, d.statut::text,
         CASE WHEN NOT v_rep OR (d.id IS NULL AND j.jour < current_date AND NOT v_fiches) THEN c_masque
              WHEN d.id IS NOT NULL THEN NULL
              WHEN j.jour >= current_date THEN 'Journée non terminée'
              ELSE concat_ws(' ; ', rot.n || ' rotation(s) validée(s)', pt.n || ' pointage(s) de fiche validée') END,
         now()
    FROM public.sites s
    CROSS JOIN LATERAL (SELECT g::date AS jour FROM generate_series(p_debut, p_fin, interval '1 day') g) j
    LEFT JOIN LATERAL (SELECT x.id, x.document_number, x.statut FROM public.documents x
                        WHERE x.modele_code = 'RAPPORT-JOUR' AND x.site_id = s.id AND x.periode_du = j.jour AND x.periode_au = j.jour
                          AND x.statut NOT IN ('annule', 'remplace')
                        ORDER BY x.genere_le DESC LIMIT 1) d ON true
    LEFT JOIN LATERAL (SELECT count(*) AS n FROM public.trips t
                        WHERE t.departure_site_id = s.id AND t.planned_date = j.jour AND t.etat IN ('ACCEPTED', 'CLOSED')) rot ON true
    LEFT JOIN LATERAL (SELECT count(*) AS n FROM public.pointages_engins pe JOIN public.fiches_terrain fi ON fi.id = pe.fiche_id
                        WHERE fi.site_id = s.id AND fi.date_fiche = j.jour AND fi.etat IN ('validee', 'archivee')) pt ON true
   WHERE (p_site IS NULL OR s.id = p_site) AND coalesce(public.site_permis(s.id), false);

  -- 3. Etat mensuel de production (ETAT-MENS-PROD) : un par site et par mois civil.
  RETURN QUERY
  SELECT 3, 'mensuel', 'ETAT-MENS-PROD', 'État mensuel de production', s.id, s.name::text, m.du, m.au,
         CASE WHEN NOT v_trips THEN 'non_visible' WHEN d.id IS NOT NULL THEN 'genere'
              WHEN m.du > current_date THEN 'a_venir' WHEN m.au > current_date THEN 'en_cours'
              WHEN rot.n = 0 THEN 'sans_donnees' ELSE 'a_generer' END,
         d.document_number::text, d.id, d.statut::text,
         CASE WHEN NOT v_trips THEN c_masque WHEN d.id IS NOT NULL THEN NULL
              WHEN m.au > current_date THEN 'Mois non échu'
              ELSE rot.n || ' rotation(s) validée(s)' END,
         now()
    FROM public.sites s
    CROSS JOIN LATERAL (SELECT g::date AS du, (g + interval '1 month - 1 day')::date AS au
                          FROM generate_series(date_trunc('month', p_debut), date_trunc('month', p_fin), interval '1 month') g) m
    LEFT JOIN LATERAL (SELECT x.id, x.document_number, x.statut FROM public.documents x
                        WHERE x.modele_code = 'ETAT-MENS-PROD' AND x.site_id = s.id AND x.periode_du = m.du AND x.periode_au = m.au
                          AND x.statut NOT IN ('annule', 'remplace')
                        ORDER BY x.genere_le DESC LIMIT 1) d ON true
    LEFT JOIN LATERAL (SELECT count(*) AS n FROM public.trips t
                        WHERE t.departure_site_id = s.id AND t.planned_date BETWEEN m.du AND m.au AND t.etat IN ('ACCEPTED', 'CLOSED')) rot ON true
   WHERE (p_site IS NULL OR s.id = p_site) AND coalesce(public.site_permis(s.id), false);

  -- 4. Etat contradictoire Neemba (ETAT-NEEMBA) : un par mois, perimetre
  -- global ; reserve aux comptes sans site (factures Neemba).
  RETURN QUERY
  SELECT 4, 'neemba', 'ETAT-NEEMBA', 'État contradictoire Neemba', NULL::uuid, NULL::text, m.du, m.au,
         CASE WHEN NOT v_global OR p_site IS NOT NULL THEN 'reserve' WHEN NOT v_maint THEN 'non_visible'
              WHEN d.id IS NOT NULL THEN 'genere'
              WHEN m.du > current_date THEN 'a_venir' WHEN m.au > current_date THEN 'en_cours' ELSE 'a_generer' END,
         d.document_number::text, d.id, d.statut::text,
         CASE WHEN NOT v_global OR p_site IS NOT NULL THEN 'Réservée aux comptes sans site, tous sites (factures Neemba)'
              WHEN NOT v_maint THEN c_masque WHEN d.id IS NOT NULL THEN NULL
              WHEN m.au > current_date THEN 'Mois non échu'
              ELSE 'La génération refuse un périmètre sans engin loué ou une période sans donnée' END,
         now()
    FROM (SELECT g::date AS du, (g + interval '1 month - 1 day')::date AS au
            FROM generate_series(date_trunc('month', p_debut), date_trunc('month', p_fin), interval '1 month') g) m
    LEFT JOIN LATERAL (SELECT x.id, x.document_number, x.statut FROM public.documents x
                        WHERE v_global AND p_site IS NULL
                          AND x.modele_code = 'ETAT-NEEMBA' AND x.site_id IS NULL AND x.periode_du = m.du AND x.periode_au = m.au
                          AND x.statut NOT IN ('annule', 'remplace')
                        ORDER BY x.genere_le DESC LIMIT 1) d ON true;
END;
$fn$;

REVOKE EXECUTE ON FUNCTION public.rapports_a_produire(date, date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rapports_a_produire(date, date, uuid) TO authenticated;
COMMENT ON FUNCTION public.rapports_a_produire(date, date, uuid) IS
  'D-253 (proposee) : rapports attendus par periode (postes figes, RAPPORT-JOUR, ETAT-MENS-PROD, ETAT-NEEMBA) et etat genere / a generer ; lecture seule, SECURITY INVOKER, sans envoi.';
