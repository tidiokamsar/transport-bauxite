-- Controle D-225 (lecture seule) : impact du perimetre site des pieces
-- financieres sur chaque compte. A lancer sur la base APRES application de
-- 20261225090000_perimetre_site_finance.sql, par le proprietaire ou au
-- deploiement :
--   docker exec -i <conteneur db> psql -U supabase_admin -d postgres -X \
--     < deploy/vps/controles/perimetre_finance_d225.sql
--
-- Par compte actif : role, site, perimetre (global, site, affectation) et,
-- pour chaque famille, le nombre de lignes lisibles
--   avant = regle de lecture d'avant D-225 (droit de module seul :
--           has_module_view('invoices' ou 'contracts') ou is_admin ;
--           factures Neemba : 'contracts' ou is_admin) ;
--   apres = lecture reelle sous la RLS, en se placant dans la session du
--           compte (role authenticated, auth.uid() du compte).
-- Rien n'est ecrit dans la base : seules des lectures portent sur les tables
-- metier ; le resultat va dans une table temporaire (une transaction READ
-- ONLY l'interdirait) et la transaction est annulee (ROLLBACK) a la fin ou a
-- la premiere erreur (ON_ERROR_STOP). Aucune donnee de compte n'est envoyee
-- hors du serveur.
\set ON_ERROR_STOP on
BEGIN;

CREATE TEMP TABLE d225_impact (
  compte uuid, nom text, role text, site text, perimetre text, famille text, avant integer, apres integer
) ON COMMIT DROP;
GRANT SELECT, UPDATE ON d225_impact TO authenticated;

-- Une instruction par compte et par mode, executee par \gexec.
SELECT format($q$
SELECT set_config('request.jwt.claim.sub', %1$L, true),
       set_config('request.jwt.claims', json_build_object('sub', %1$L, 'role', 'authenticated')::text, true);
INSERT INTO d225_impact
SELECT %1$L::uuid, %2$L, %3$L, %4$L, %5$L, x.famille, x.n, NULL FROM (
  SELECT 'factures et avoirs' AS famille, count(*) FILTER (WHERE public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())::integer AS n FROM public.factures
  UNION ALL SELECT 'creances (v_creances)', count(*) FILTER (WHERE public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())::integer FROM public.factures WHERE type = 'facture' AND statut = 'emise'
  UNION ALL SELECT 'encaissements', count(*) FILTER (WHERE public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())::integer FROM public.encaissements
  UNION ALL SELECT 'reconciliations', count(*) FILTER (WHERE public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())::integer FROM public.reconciliations
  UNION ALL SELECT 'factures Neemba', count(*) FILTER (WHERE public.has_module_view('contracts') OR public.is_admin())::integer FROM public.factures_fournisseur
  UNION ALL SELECT 'lignes Neemba', count(*) FILTER (WHERE public.has_module_view('contracts') OR public.is_admin())::integer FROM public.factures_fournisseur_lignes
  UNION ALL SELECT 'paiements fournisseur', count(*) FILTER (WHERE public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())::integer FROM public.paiements_fournisseur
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
) x WHERE d.compte = %1$L::uuid AND d.famille = x.famille;
RESET ROLE;
$q$, p.id, p.full_name, p.role::text, coalesce(s.name, '(aucun)'),
     CASE WHEN p.site_id IS NULL AND NOT coalesce(p.perimetre_affecte, false) THEN 'global'
          WHEN p.perimetre_affecte THEN 'affectations'
          ELSE 'site' END)
  FROM public.profiles p
  LEFT JOIN public.sites s ON s.id = p.site_id
 WHERE p.status = 'active'
 ORDER BY p.full_name
\gexec

SELECT nom, role, site, perimetre, famille, avant, apres,
       CASE WHEN apres IS DISTINCT FROM avant THEN 'reduit' ELSE '' END AS effet
  FROM d225_impact
 ORDER BY nom, famille;

ROLLBACK;
