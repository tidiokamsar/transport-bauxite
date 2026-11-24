/*
  # Perimetre site des pieces financieres en lecture (D-225 proposee)

  Constat (deux revues independantes, 2026-11-24) : les politiques de
  lecture de `factures` (factures CBG et avoirs), `facture_lignes`,
  `factures_journal`, `encaissements`, `relances`, `reconciliations`,
  `factures_fournisseur`, `factures_fournisseur_lignes`,
  `regularisations_fournisseur` et `paiements_fournisseur` ne portaient que
  le droit de module (`has_module_view`, `is_admin`). Un compte affecte a un
  site, avec le droit de lecture du module, lisait les pieces de tous les
  sites (table, `v_creances`, `etat_creances`, `command_center`).

  Regle (D-038, meme chemin que `tableau_de_bord_indicateurs`,
  20261224090000) :
  - une reconciliation appartient a son site de depart et a son site
    d'arrivee ;
  - une facture CBG appartient aux sites de sa reconciliation ; un avoir aux
    sites de la reconciliation de sa facture d'origine ; lignes, journal,
    encaissements et relances suivent leur facture ;
  - une ligne de facture Neemba appartient au site de son engin
    (`vehicles.site_id`) ; une facture Neemba est lisible si au moins une de
    ses lignes l'est ; regularisations et paiements suivent leur facture
    Neemba (un paiement sur bon de commande suit le depot du bon,
    `bon_commande_permis`) ;
  - une piece sans rattachement (facture sans reconciliation, avoir sans
    origine rattachee, reconciliation sans site, ligne sans engin, engin
    sans site, paiement sans piece) n'est lisible que par un profil global
    (`site_permis(NULL)`, profil sans site ni affectation). Elle n'est
    jamais attribuee a un site par defaut.

  Mise en oeuvre : une politique RESTRICTIVE `perimetre_site` FOR SELECT par
  table, combinee (ET) avec les politiques permissives existantes, qui ne
  sont ni supprimees ni modifiees : les droits de module restent exactement
  les memes, la politique ne fait que retirer les lignes hors perimetre. La
  politique permissive FOR ALL `saisie_module` des factures Neemba ouvrait
  aussi la lecture : la restrictive la borne de meme.
  Les fonctions d'aide sont SECURITY DEFINER (search_path vide, STABLE) pour
  lire les tables jointes sans recursion RLS (un avoir lit sa facture
  d'origine dans la meme table) et sans dependre du droit `vehicles` du
  lecteur.

  Ecritures : aucune modification. Les fonctions d'ecriture sont SECURITY
  DEFINER, proprietaire supabase_admin, tables sans FORCE ROW LEVEL
  SECURITY : la politique restrictive FOR SELECT ne s'y applique pas.
  `etat_creances` est redefinie (meme signature, memes colonnes, meme
  calcul que D-224) pour borner aussi par site quand p_site est NULL et
  refuser un p_site hors perimetre.

  Additive et idempotente : aucune table, aucune donnee. Retour arriere :
  DROP POLICY perimetre_site sur les dix tables, DROP FUNCTION des cinq
  fonctions d'aide, reprendre etat_creances de 20261224100000.
*/

-- Profil global : site_permis(NULL) n'est vrai que pour un compte actif sans
-- site ni affectation (20261121140000_organisation.sql).

CREATE OR REPLACE FUNCTION public.reconciliation_site_permise(p_depart uuid, p_arrivee uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT public.site_permis(NULL)
      OR (p_depart IS NOT NULL AND public.site_permis(p_depart))
      OR (p_arrivee IS NOT NULL AND public.site_permis(p_arrivee));
$fn$;

CREATE OR REPLACE FUNCTION public.facture_site_permise(p_facture uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT public.site_permis(NULL) OR coalesce((
    SELECT public.reconciliation_site_permise(r.site_depart_id, r.site_arrivee_id)
      FROM public.factures f
      LEFT JOIN public.factures o ON o.id = f.facture_origine_id
      JOIN public.reconciliations r
        ON r.id = CASE WHEN f.type = 'avoir' THEN o.reconciliation_id ELSE f.reconciliation_id END
     WHERE f.id = p_facture), false);
$fn$;

CREATE OR REPLACE FUNCTION public.engin_site_permis(p_vehicule uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT public.site_permis(NULL) OR coalesce((
    SELECT v.site_id IS NOT NULL AND public.site_permis(v.site_id)
      FROM public.vehicles v WHERE v.id = p_vehicule), false);
$fn$;

CREATE OR REPLACE FUNCTION public.facture_fournisseur_site_permise(p_facture uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT public.site_permis(NULL) OR EXISTS (
    SELECT 1 FROM public.factures_fournisseur_lignes l
      JOIN public.vehicles v ON v.id = l.vehicle_id
     WHERE l.facture_id = p_facture AND v.site_id IS NOT NULL AND public.site_permis(v.site_id));
$fn$;

CREATE OR REPLACE FUNCTION public.paiement_fournisseur_site_permis(p_facture_fournisseur uuid, p_bon uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT public.site_permis(NULL)
      OR (p_facture_fournisseur IS NOT NULL AND public.facture_fournisseur_site_permise(p_facture_fournisseur))
      OR (p_facture_fournisseur IS NULL AND p_bon IS NOT NULL AND coalesce((
            SELECT w.site_id IS NOT NULL AND public.site_permis(w.site_id)
              FROM public.purchase_orders po JOIN public.warehouses w ON w.id = po.warehouse_id
             WHERE po.id = p_bon), false));
$fn$;

DO $do$
DECLARE f text;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'reconciliation_site_permise(uuid, uuid)', 'facture_site_permise(uuid)', 'engin_site_permis(uuid)',
    'facture_fournisseur_site_permise(uuid)', 'paiement_fournisseur_site_permis(uuid, uuid)']
  LOOP
    EXECUTE format('REVOKE EXECUTE ON FUNCTION public.%s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO authenticated, service_role', f);
  END LOOP;
END
$do$;

-- Politiques restrictives de lecture (ET avec les permissives existantes).
DO $do$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('reconciliations',             'public.reconciliation_site_permise(site_depart_id, site_arrivee_id)'),
    ('factures',                    'public.facture_site_permise(id)'),
    ('facture_lignes',              'public.facture_site_permise(facture_id)'),
    ('factures_journal',            'public.facture_site_permise(facture_id)'),
    ('encaissements',               'public.facture_site_permise(facture_id)'),
    ('relances',                    'public.facture_site_permise(facture_id)'),
    ('factures_fournisseur',        'public.facture_fournisseur_site_permise(id)'),
    ('factures_fournisseur_lignes', 'public.engin_site_permis(vehicle_id)'),
    ('regularisations_fournisseur', 'public.facture_fournisseur_site_permise(facture_id)'),
    ('paiements_fournisseur',       'public.paiement_fournisseur_site_permis(facture_fournisseur_id, purchase_order_id)')
  ) AS t(tbl, expr)
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS perimetre_site ON public.%I', r.tbl);
    EXECUTE format('CREATE POLICY perimetre_site ON public.%I AS RESTRICTIVE FOR SELECT TO authenticated USING (%s)', r.tbl, r.expr);
  END LOOP;
END
$do$;

-- etat_creances : calcul D-224 inchange ; perimetre explicite (defense en
-- profondeur au-dessus de la RLS des factures).
CREATE OR REPLACE FUNCTION public.etat_creances(
  p_debut date, p_fin date, p_site uuid DEFAULT NULL
)
RETURNS TABLE (
  facture_id uuid, numero text, contrat_reference text, contrepartie text,
  devise text, date_emission date, date_echeance date,
  montant_ttc numeric, encaisse numeric, avoirs numeric, solde numeric,
  jours_retard integer, statut_recouvrement text, nb_relances integer,
  source text, fiabilite text
)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $fn$
SELECT f.id, f.numero, c.reference, c.contrepartie, f.devise,
       f.date_emission, f.date_echeance, f.montant_ttc,
       coalesce(enc.montant, 0) AS encaisse,
       coalesce(av.montant, 0) AS avoirs,
       CASE WHEN f.montant_ttc IS NULL THEN NULL
            ELSE round(f.montant_ttc + coalesce(av.montant, 0) - coalesce(enc.montant, 0), 2) END AS solde,
       CASE WHEN f.date_echeance IS NULL THEN NULL
            ELSE greatest(0, current_date - f.date_echeance) END AS jours_retard,
       CASE
         WHEN f.montant_ttc IS NULL THEN 'sans_donnees'
         WHEN f.montant_ttc + coalesce(av.montant, 0) - coalesce(enc.montant, 0) <= 0 THEN 'soldee'
         WHEN f.date_echeance IS NOT NULL AND f.date_echeance < current_date THEN 'en_retard'
         ELSE 'en_cours'
       END AS statut_recouvrement,
       coalesce(rel.nb, 0)::integer AS nb_relances,
       'factures emises, encaissements, avoirs emis (montants negatifs), relances'::text AS source,
       CASE WHEN f.montant_ttc IS NULL THEN 'sans_donnees' ELSE 'mesure' END AS fiabilite
  FROM public.factures f
  LEFT JOIN public.contrats c ON c.id = f.contrat_id
  LEFT JOIN LATERAL (
    SELECT sum(e.montant) AS montant FROM public.encaissements e WHERE e.facture_id = f.id
  ) enc ON true
  LEFT JOIN LATERAL (
    SELECT sum(a.montant_ttc) AS montant FROM public.factures a
     WHERE a.facture_origine_id = f.id AND a.type = 'avoir' AND a.statut = 'emise'
  ) av ON true
  LEFT JOIN LATERAL (
    SELECT count(*) AS nb FROM public.relances rl WHERE rl.facture_id = f.id
  ) rel ON true
 WHERE f.type = 'facture' AND f.statut = 'emise'
   AND f.date_emission BETWEEN p_debut AND p_fin
   AND (p_site IS NULL OR (public.site_permis(p_site) AND EXISTS (
     SELECT 1 FROM public.reconciliations r
      WHERE r.id = f.reconciliation_id
        AND (r.site_depart_id = p_site OR r.site_arrivee_id = p_site))))
   AND public.facture_site_permise(f.id)
   AND (public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())
 ORDER BY f.date_echeance NULLS LAST, f.numero;
$fn$;
REVOKE EXECUTE ON FUNCTION public.etat_creances(date, date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.etat_creances(date, date, uuid) TO authenticated;
COMMENT ON FUNCTION public.etat_creances(date, date, uuid) IS
  'D-224, D-225 (proposees) : creances des factures emises du perimetre site du lecteur ; solde = TTC + avoirs emis (negatifs) - encaissements.';
