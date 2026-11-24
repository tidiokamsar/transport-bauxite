# Garde de site des ecritures financieres (branche `secu/ecritures-perimetre-finance`)

Redige le 2026-11-24 (`date -u`), depuis `origin/main` = `7fac30b`. Fusion et deploiement : non faits (production avec donnees et 7 comptes reels : deploiement soumis a l'accord du proprietaire). Lot compagnon de la PR #223 (D-225, lecture), demande par sa revue independante (constat I4).
Fichiers partages (`docs/SIGTB_2.0_DECISIONS.md`, plan maitre, CLAUDE.md) non modifies : la decision proposee D-226 (section 6) est a y reporter a la fusion.

## 1. Constat

Les fonctions d'ecriture financieres sont SECURITY DEFINER et ne controlaient que le droit de module (et le role pour la signature). Un compte du site A connaissant l'identifiant d'une piece du site B pouvait la soumettre, la signer (director), l'emettre, l'annuler, l'encaisser, la relancer, lui faire un avoir, controler, notifier ou regulariser une facture Neemba, proposer, decider, controler, executer ou annuler un paiement, ou y appliquer une clause.

## 2. Regle

Migration `supabase/migrations/20261225100000_garde_site_ecritures_finance.sql` (additive : CREATE OR REPLACE ; aucune table, aucune donnee ; droits d'execution conserves).

En tete du bloc de chaque fonction, avant toute autre verification : `PERFORM public.exiger_perimetre_piece(<piece permise>)`. Refus unique, 42501 « Piece hors de votre perimetre », pour une piece d'un autre site, sans rattachement ou inexistante : ni l'existence ni un montant ne sont reveles (le controle passe avant la lecture de la piece et avant les messages metier qui citent un reste du). Un profil global passe toujours : comportement et messages inchanges (y compris « Facture introuvable »).

| Fonction | Piece controlee |
|---|---|
| `avancer_facture` (soumettre, signer, renvoyer, emettre, annuler) | `facture_site_permise(p_id)` |
| `creer_avoir`, `enregistrer_encaissement`, `relancer` | `facture_site_permise(p_facture_id)` |
| `generer_facture` | `reconciliation_id_site_permise(p_reconciliation_id)` |
| `controler_facture_fournisseur`, `notifier_ecart_fournisseur`, `enregistrer_regularisation` | `facture_fournisseur_site_permise(p_id)` |
| `proposer_paiement` | `paiement_fournisseur_site_permis(p_facture, p_bon)` |
| `decider_paiement`, `controler_paiement`, `enregistrer_execution_paiement`, `annuler_paiement` | `paiement_id_site_permis(p_id)` |
| `decider_clause` | facture visee : `facture_site_permise(p_facture)` ; sans facture, la piece creee n'a pas de site : profil global seulement |

`cloturer_rotations_facture` n'est pas gardee par la facture : elle borne deja chaque voyage clos par `site_permis` (pgTAP 111 : une facture couvrant deux sites ne clot, pour un compte de site, que les voyages de son site) ; une garde par facture casserait ce fonctionnement.

Rattachement identique a D-225 : facture -> reconciliation (depart ou arrivee) ; avoir -> reconciliation de la facture d'origine ; facture Neemba -> au moins une ligne d'un engin d'un site permis ; paiement -> facture Neemba ou depot du bon de commande. Les cinq fonctions d'aide de D-225 sont reprises a l'identique (les deux lots se fusionnent dans n'importe quel ordre) ; ajout de `reconciliation_id_site_permise`, `paiement_id_site_permis` (SECURITY DEFINER, STABLE, `search_path=''`) et de la garde interne `exiger_perimetre_piece` (non executable par les comptes).

Les corps sont repris de leur derniere definition par `pg_get_functiondef` sur la base rejouee ; seule la garde commentee D-226 est ajoutee.

## 3. Tests

pgTAP `supabase/tests/database/231_ecritures_perimetre_finance.test.sql`, 31 assertions, jeu isole (octobre 2001), tout annule :
- compte du site A : 17 refus 42501 « Piece hors de votre perimetre » (les quatorze fonctions sur des pieces du site B, une facture sans site, une clause sans facture, une facture inexistante avec le meme message) ; aucun encaissement ecrit, facture du site B inchangee ;
- director du site A : signature d'une facture du site B refusee, de son site acceptee ;
- compte du site A sur son site : emission, encaissement, avoir, relance acceptes ;
- compte global : encaissement sur le site B et sur une facture sans site acceptes ; facture inexistante : « Facture introuvable » (P0002), comme avant ;
- structure : garde presente dans les quatorze fonctions, garde non executable par `authenticated`, aides SECURITY DEFINER STABLE a search_path vide.

Les tests financiers existants (15, 18, 19, 21, 38, 48, 61, 95, 97, 111, ...) rejouent sans modification. Premier rejeu : 111 echouait avec une garde sur `cloturer_rotations_facture` ; la garde y a ete retiree (voir section 2), le test est inchange.

## 4. Controles

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur (baseline 0) |
| `bash scripts/ci-qualite.sh` | 0 erreur lint, 12 avertissements (baseline 12), ordre des migrations conforme, 0 ecriture directe |
| `npx vitest run` | 92 fichiers, 621 tests verts (2 todo) ; aucun changement front |
| E2E ecrans financiers (`E2E_PORT=5481`) | facturation, factures-neemba, suivi-recouvrement, centre-pilotage, contrats-finance, paiements : 21 verts |
| `bash scripts/rejeu-migrations.sh --tests` (seul) | 166 migrations, 0 echec ; 114 fichiers pgTAP, 3 488 assertions, 0 echec (231 : 31, 111 : 18) ; code de sortie 0 |

## 5. Points a relire

1. Fonctions de reconciliation non gardees dans ce lot : `actualiser_reconciliation`, `cloturer_reconciliation`, `decider_ligne_reconciliation`, `rectifier_ticket_pesee_cbg` (perimetre a confirmer : les lignes sont deja bornees par `voyage_permis` en lecture). A traiter avec la meme garde (`reconciliation_id_site_permise`).
2. `saisir_facture_fournisseur` n'est pas gardee : la saisie d'une facture Neemba recue n'a pas de site avant ses lignes ; une garde pourrait exiger que chaque ligne vise un engin du perimetre.
3. `calculer_clauses`, `generer_rapport_performance` : par contrat, sans site (comme D-225, point 6).
4. Un compte rattache qui doit agir sur des pieces sans site (factures de clause, reconciliations « tous sites ») doit etre global ; la requete de controle de D-225 les compte.

## 6. Decision proposee D-226

| D-226 | 2026-11-24 | Proposee (branche `secu/ecritures-perimetre-finance`, non fusionnee, non deployee) | **Garde de site des ecritures financieres** (revue independante de la PR #223, I4). Migration `20261225100000_garde_site_ecritures_finance` : en tete de `avancer_facture` (dont signature), `creer_avoir`, `enregistrer_encaissement`, `relancer`, `generer_facture`, `controler_facture_fournisseur`, `notifier_ecart_fournisseur`, `enregistrer_regularisation`, `proposer_paiement`, `decider_paiement`, `controler_paiement`, `enregistrer_execution_paiement`, `annuler_paiement`, `decider_clause`, la piece doit etre dans le perimetre du compte (rattachement D-225) ; refus 42501 « Piece hors de votre perimetre » identique pour une piece d'un autre site, sans site ou inexistante (ni existence ni montant reveles) ; profil global inchange. Aides D-225 reprises a l'identique, `reconciliation_id_site_permise`, `paiement_id_site_permis`, garde interne `exiger_perimetre_piece`. `cloturer_rotations_facture` reste bornee voyage par voyage. pgTAP 231 (31 assertions). Restent : fonctions de reconciliation et saisie Neemba (section 5). |
