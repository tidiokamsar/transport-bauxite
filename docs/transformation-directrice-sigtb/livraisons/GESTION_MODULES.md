# Gestion des modules J1/J2 (branche `transfo/gestion-modules`)

Redige le 2026-11-24 (`date -u`), depuis `origin/main` = `b7c1599`. Fusion et deploiement : non faits (production avec donnees reelles : deploiement soumis a l'accord du proprietaire). Controles executes, sur ordre du proprietaire (budget) : `npm run typecheck`, `bash scripts/ci-qualite.sh`, `src/components/ui/actionsMortes.test.ts`. Ni revue independante, ni E2E, ni rejeu pgTAP : la migration n'est **pas rejouee** ; a rejouer avant fusion (elle touche une fonction SECURITY DEFINER).

## 1. Methode

Releve par grep des composants communs (`PageListe`, `PageFormulaire`, `PageAction`, `Historique`, `OngletPieces`/`ListePieces`) et des appels `.rpc('annuler_|archiver_|retirer_|cloturer_...')` par dossier de `src/components`. `PageListe` porte recherche, filtres, tri, pagination et export CSV : un module liste par `PageListe` a donc filtres et export. Releve rapide, non exhaustif ecran par ecran.

## 2. Matrice (avant / apres)

Legende : O = present ; - = non releve ; S = non pris en charge par le serveur (l'onglet le disait) ; A = ajoute par ce lot.

| Module (dossier) | Creation | Modification | Annulation / archivage trace | Filtres + export | Historique | Pieces jointes avant | Pieces jointes apres |
|---|---|---|---|---|---|---|---|
| Voyages (Operations, Trips) | O | O (PageAction) | O (cycle `avancer_voyage`) | O | O | O (voyage) | O |
| Postes | O | O | - | O | O | S | S |
| Fiches terrain | O | O | O (`annuler_fiche`, `archiver_fiche`) | O | O | O (fiche) | O |
| Tickets CBG et pesee | O | O (rectification) | O (`annuler_releve_cbg`) | O | O | O (ticket, releve CBG) | O |
| Reconciliation | O | O | O (`cloturer_rotations_facture`) | O | O | S (pieces sur chaque ticket) | S |
| Facture CBG / avoir | O | avoir | O (avoir) | O | O | S | **A** (`facture`) |
| Facture du loueur (Neemba) | O | O | O (regularisation) | O | O | S | **A** (`facture_fournisseur`) |
| Paiement fournisseur | O | O | O (decision) | O | O | S | **A** (`paiement_fournisseur`) |
| Flotte (engins) | O | O | O (`retirer_tare`, statut) | O | O | S | S |
| Carburant | O | O | O (`annuler_mouvement_carburant`) | O | O | O (livraison CBG) ; S (plein, mouvement) | inchange |
| Pneus | O | O | O (intervention) | O | O | O (pneu, inspection, intervention) | O |
| Maintenance (ordres, immobilisations) | O | O | O (`annuler_ordre_travail`, `annuler_immobilisation`) | O | O | S | **A** (`ordre_travail`) ; immobilisation S |
| Stocks / achats | O | O | O (`annuler_mouvement_stock`, `annuler_bon_commande`, `annuler_reception`) | O | O | S | S |

Constat : creation, modification, annulation tracee, filtres, export et historique sont presents dans les modules des chaines J1 et J2 (lots T2, T4 et D-077). Le manque le plus net etait la preuve jointe aux pieces d'argent : facture CBG, facture Neemba et paiement n'acceptaient aucune piece, alors que la finalite exige que chaque franc facture ou paye soit justifiable par une piece.

## 3. Ajouts

- Migration additive `supabase/migrations/20261229090000_pieces_jointes_finance_maintenance.sql` (au-dessus du maximum `20261228090000`) : contrainte de type d'objet elargie a `facture`, `facture_fournisseur`, `paiement_fournisseur`, `ordre_travail` ; `piece_resoudre_objet` (SECURITY DEFINER, `search_path = ''`) et `piece_objet_lisible` reprises de `20261217090000` avec quatre branches. Perimetre : regles existantes D-225 (`facture_site_permise`, `facture_fournisseur_site_permise`, `paiement_fournisseur_site_permis`) et `ordre_travail_permis` ; droit d'ecriture du module renvoye (`invoices`, `contracts`, `invoices`, `maintenance`) et controle par `enregistrer_piece_jointe` existante. Aucune suppression : annulation tracee D-083.
- `src/lib/piecesJointes.ts` : quatre types d'objet.
- Onglet Pieces jointes actif (`OngletPieces` / `ListePieces`) dans `DetailFacture`, `DetailFactureNeemba`, `DetailPaiement`, `DetailOrdre`, depot reserve au droit d'ecriture du module.

## 4. Restes (non faits, par economie)

Pieces jointes encore non prises en charge : poste, reconciliation, engin, plein et mouvement de carburant, immobilisation, intervention du loueur, bon de commande, mouvement de stock, creance (la preuve d'encaissement suit la facture). Chacune demande une branche de plus dans les deux fonctions, sur le meme modele.

## 5. Decision proposee D-254

Les pieces justificatives (D-083) s'etendent aux factures CBG et avoirs, aux factures du loueur, aux paiements fournisseur et aux ordres de travail, avec le perimetre de lecture de chaque piece (D-225, `ordre_travail_permis`) et le droit d'ecriture de son module ; aucune suppression, annulation tracee. Les autres objets restent signales « non pris en charge » jusqu'a un lot suivant. Migration a rejouer (`npm run test:rls:rejeu`) avant fusion.
