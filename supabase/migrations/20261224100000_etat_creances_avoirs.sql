/*
  # Correction de etat_creances : signe et statut des avoirs (D-224 proposee)

  `etat_creances` (20261128130000_lot7_chaine_financiere.sql), deployee,
  calculait solde = TTC - encaissements - avoirs en sommant les avoirs non
  annules. Or :
  - un avoir porte un montant NEGATIF (creer_avoir ecrit -p_montant_ht,
    20261111120000_reconciliation_factures.sql) ; v_creances fait
    reste = TTC + avoirs - encaissements (20261111180000) ;
  - seul un avoir EMIS reduit la creance (v_creances : statut = 'emise') ;
    un avoir en brouillon, a signer ou signe n'a pas d'effet.
  Consequence avant correction : facture 1000 echue, avoir emis -200,
  encaissement 800 -> v_creances.reste = 0 mais etat_creances.solde = 400,
  statut en_retard (creance gonflee de deux fois l'avoir) ; un avoir en
  brouillon reduisait (ou gonflait) deja le solde.

  Correction : meme signature, memes colonnes, memes droits, meme filtre ;
  avoirs = somme des avoirs EMIS (negatifs, comme v_creances.avoirs) ;
  solde = TTC + avoirs - encaissements ; statut de recouvrement sur ce solde.
  Les fonctions qui lisent etat_creances (command_center, tracabilite)
  lisent le solde : corrigees sans redefinition ; leur texte de source
  « TTC - encaissements - avoirs » reste une description (avoirs negatifs).

  Additive (CREATE OR REPLACE), aucune donnee ecrite. Retour arriere :
  reprendre le corps de 20261128130000 (deconseille : erreur de signe).
*/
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
   AND (p_site IS NULL OR EXISTS (
     SELECT 1 FROM public.reconciliations r
      WHERE r.id = f.reconciliation_id
        AND (r.site_depart_id = p_site OR r.site_arrivee_id = p_site)))
   AND (public.has_module_view('invoices') OR public.has_module_view('contracts') OR public.is_admin())
 ORDER BY f.date_echeance NULLS LAST, f.numero;
$fn$;
REVOKE EXECUTE ON FUNCTION public.etat_creances(date, date, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.etat_creances(date, date, uuid) TO authenticated;
COMMENT ON FUNCTION public.etat_creances(date, date, uuid) IS
  'D-224 (proposee) : creances des factures emises ; solde = TTC + avoirs emis (negatifs) - encaissements, comme v_creances.';
