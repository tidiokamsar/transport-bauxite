/*
  # T1-04 : colonnes de poids heritees de `trips` declarees non sources (P05-a, D-193)

  Le tonnage d'un voyage se lit a la source unique `v_tonnage_voyages`
  (fonction `tonnage_retenu_voyage`, D-192, migration 20261209090000) :
  ligne de reconciliation facturable, sinon releve CBG rapproche, ticket CBG,
  releve KOGON. Les colonnes de poids de `trips` subsistent : elles recoivent
  un commentaire qui le dit. Aucune suppression, aucune donnee modifiee.

  Constat (inventaire pg_proc, rejeu du 2026-11-23) : aucune des fonctions de
  facturation `generer_facture`, `decider_ligne_reconciliation`,
  `facture_cbg_donnees` ne lit ces colonnes. `actualiser_reconciliation` les
  lit encore pour constituer la base d'une reconciliation : `net_weight` puis
  `load_weight` pour la base « charge », `net_weight_reception` en dernier
  repli de la base « recu », `accepted_tonnage` pour la base « accepte ». Ce
  sont donc des sources de la reconciliation, pas des lecteurs a realigner ;
  leur retrait suppose de retirer ces bases (decision a prendre, D-193). Les
  commentaires le disent.

  Retour arriere : COMMENT ON COLUMN ... IS NULL.
*/

COMMENT ON COLUMN public.trips.gross_weight IS
  'Heritee (P05-a, D-193) : brut saisi sur le voyage. Ne pas lire pour un tonnage : source unique v_tonnage_voyages (tonnage_retenu_voyage).';
COMMENT ON COLUMN public.trips.tare_weight IS
  'Heritee (P05-a, D-193) : tare saisie sur le voyage. Ne pas lire pour un tonnage : source unique v_tonnage_voyages (tonnage_retenu_voyage).';
COMMENT ON COLUMN public.trips.net_weight IS
  'Heritee (P05-a, D-193) : net saisi sur le voyage. Ne pas lire pour un tonnage : source unique v_tonnage_voyages. Encore lue par actualiser_reconciliation (base « charge »).';
COMMENT ON COLUMN public.trips.load_weight IS
  'Heritee (P05-a, D-193) : charge declaree. Ne pas lire pour un tonnage : source unique v_tonnage_voyages. Encore lue par actualiser_reconciliation (repli de la base « charge »).';
COMMENT ON COLUMN public.trips.net_weight_reception IS
  'Heritee (P05-a, D-193) : net de reception recopie. Ne pas lire pour un tonnage : source unique v_tonnage_voyages. Dernier repli de la base « recu » dans actualiser_reconciliation.';
COMMENT ON COLUMN public.trips.accepted_tonnage IS
  'Heritee (P05-a, D-193) : tonnage accepte recopie. Tonnage retenu = ligne de reconciliation facturable lue par v_tonnage_voyages. Encore lue par actualiser_reconciliation (base « accepte »).';
