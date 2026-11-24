-- Controle D-225 (lecture seule) : impact du perimetre site des pieces
-- financieres sur chaque compte. A lancer sur la base APRES application de
-- 20261225090000_perimetre_site_finance.sql et
-- 20261225091000_perimetre_documents_reconciliation.sql, par le
-- proprietaire ou au deploiement :
--   docker exec -i <conteneur db> psql -U supabase_admin -d postgres -X \
--     < deploy/vps/controles/perimetre_finance_d225.sql
--
-- 1. Par compte actif (role et identifiant tronque, jamais le nom), site,
--    perimetre (global, site, affectations) et, par famille, le nombre de
--    lignes lisibles :
--      avant = regle de lecture d'avant D-225 (droit de module seul :
--              has_module_view('invoices' ou 'contracts') ou is_admin ;
--              factures Neemba : 'contracts' ; documents de facture : module
--              du document et site du document NULL ou permis) ;
--      apres = lecture reelle sous la RLS, dans la session du compte (role
--              authenticated, auth.uid() du compte).
-- 2. Pieces sans rattachement, lisibles des seuls profils globaux.
-- Rien n'est ecrit dans la base : seules des lectures portent sur les tables
-- metier ; le resultat va dans une table temporaire (une transaction READ
-- ONLY l'interdirait) et la transaction est annulee (ROLLBACK) a la fin ou a
-- la premiere erreur (ON_ERROR_STOP). Aucune donnee ne sort du serveur.
\set ON_ERROR_STOP on
BEGIN;

CREATE TEMP TABLE d225_impact (
  compte uuid, compte_court text, role text, site text, perimetre text, famille text, avant integer, apres integer
) ON COMMIT DROP;
GRANT SELECT, UPDATE ON d225_impact TO authenticated;

-- Une instruction par compte, executee par \gexec.
SELECT format($q$
SELECT set_config('request.jwt.claim.sub', %1$L, true),
       set_config('request.jwt.claims', json_build_object('sub', %1$L, 'role', 'authenticated')::text, true);
INSERT INTO d225_impact
SELECT %1$L::uuid, left(%1$L, 8), %2$L, %3$L, %4$L, x.famille, x.n, NULL FROM (
  SELECT 'factures et avoirs' AS famille, count(*) FILTER (WHERE public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())::integer AS n FROM public.factures
  UNION ALL SELECT 'creances (v_creances)', count(*) FILTER (WHERE public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())::integer FROM public.factures WHERE type = 'facture' AND statut = 'emise'
  UNION ALL SELECT 'encaissements', count(*) FILTER (WHERE public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())::integer FROM public.encaissements
  UNION ALL SELECT 'reconciliations', count(*) FILTER (WHERE public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())::integer FROM public.reconciliations
  UNION ALL SELECT 'factures Neemba', count(*) FILTER (WHERE public.has_module_view('contracts') OR public.is_admin())::integer FROM public.factures_fournisseur
  UNION ALL SELECT 'lignes Neemba', count(*) FILTER (WHERE public.has_module_view('contracts') OR public.is_admin())::integer FROM public.factures_fournisseur_lignes
  UNION ALL SELECT 'paiements fournisseur', count(*) FILTER (WHERE public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())::integer FROM public.paiements_fournisseur
  UNION ALL SELECT 'documents de facture', count(*) FILTER (WHERE (public.has_module_view(module) OR public.is_admin()) AND (site_id IS NULL OR public.site_permis(site_id)))::integer
              FROM public.documents WHERE reference_type = 'facture'
) x;
SET LOCAL ROLE authenticated;
UPDATE d225_impact d SET apres = x.n FROM (
  SELECT 'factures et avoirs' AS famille, count(*)::integer AS n FROM public.factures
  UNION ALL SELECT 'creances (v_creances)', count(*)::integer FROM public.v_creances
  UNION ALL SELECT 'encaissements', count(*)::integer FROM public.encaissements
  UNION ALL SELECT 'reconciliations', count(*)::integer FROM public.reconciliations
  UNION ALL SELECT 'factures Neemba', count(*)::integer FROM public.factures_fournisseur
  UNION ALL SELECT 'lignes Neemba', count(*)::integer FROM public.factures_fournisseur_lignes
  UNION ALL SELECT 'paiements fournisseur', count(*)::integer FROM public.paiements_fournisseur
  UNION ALL SELECT 'documents de facture', count(*)::integer FROM public.documents WHERE reference_type = 'facture'
) x WHERE d.compte = %1$L::uuid AND d.famille = x.famille;
RESET ROLE;
$q$, p.id, p.role::text, coalesce(s.name, '(aucun)'),
     CASE WHEN p.site_id IS NULL AND NOT coalesce(p.perimetre_affecte, false) THEN 'global'
          WHEN p.perimetre_affecte THEN 'affectations'
          ELSE 'site' END)
  FROM public.profiles p
  LEFT JOIN public.sites s ON s.id = p.site_id
 WHERE p.status = 'active'
 ORDER BY p.role, p.id
\gexec

SELECT compte_court, role, site, perimetre, famille, avant, apres,
       CASE WHEN apres IS DISTINCT FROM avant THEN 'reduit' ELSE '' END AS effet
  FROM d225_impact
 ORDER BY role, compte_court, famille;

-- 2. Pieces sans rattachement (lisibles des seuls profils globaux).
SELECT x.piece, x.nombre FROM (
  SELECT 1 AS rang, 'reconciliations sans site' AS piece, count(*)::integer AS nombre
    FROM public.reconciliations WHERE site_depart_id IS NULL AND site_arrivee_id IS NULL
  UNION ALL SELECT 2, 'factures sans reconciliation (hors clauses)', count(*)::integer
    FROM public.factures f WHERE f.type = 'facture' AND f.reconciliation_id IS NULL
     AND NOT EXISTS (SELECT 1 FROM public.facture_lignes l WHERE l.facture_id = f.id AND l.calcul_clause_id IS NOT NULL)
  UNION ALL SELECT 3, 'factures de clause sans reconciliation (decider_clause)', count(*)::integer
    FROM public.factures f WHERE f.type = 'facture' AND f.reconciliation_id IS NULL
     AND EXISTS (SELECT 1 FROM public.facture_lignes l WHERE l.facture_id = f.id AND l.calcul_clause_id IS NOT NULL)
  UNION ALL SELECT 4, 'factures d''une reconciliation sans site', count(*)::integer
    FROM public.factures f JOIN public.reconciliations r ON r.id = f.reconciliation_id
   WHERE r.site_depart_id IS NULL AND r.site_arrivee_id IS NULL
  UNION ALL SELECT 5, 'avoirs dont la facture d''origine n''est rattachee a aucun site', count(*)::integer
    FROM public.factures a JOIN public.factures o ON o.id = a.facture_origine_id
    LEFT JOIN public.reconciliations r ON r.id = o.reconciliation_id
   WHERE a.type = 'avoir' AND (r.id IS NULL OR (r.site_depart_id IS NULL AND r.site_arrivee_id IS NULL))
  UNION ALL SELECT 6, 'lignes Neemba sans engin ou d''un engin sans site', count(*)::integer
    FROM public.factures_fournisseur_lignes l LEFT JOIN public.vehicles v ON v.id = l.vehicle_id
   WHERE v.id IS NULL OR v.site_id IS NULL
  UNION ALL SELECT 7, 'factures Neemba sans ligne d''un engin de site', count(*)::integer
    FROM public.factures_fournisseur ff
   WHERE NOT EXISTS (SELECT 1 FROM public.factures_fournisseur_lignes l JOIN public.vehicles v ON v.id = l.vehicle_id
                      WHERE l.facture_id = ff.id AND v.site_id IS NOT NULL)
  UNION ALL SELECT 8, 'documents de facture sans site', count(*)::integer
    FROM public.documents WHERE reference_type = 'facture' AND site_id IS NULL
) x ORDER BY x.rang;

ROLLBACK;
