# Garde de site des ecritures financieres (branche `secu/ecritures-perimetre-finance`)

Redige le 2026-11-24 (`date -u`), depuis `origin/main` = `7fac30b`. Fusion et deploiement : non faits (production avec donnees et 7 comptes reels : deploiement soumis a l'accord du proprietaire). Lot compagnon de la PR #223 (D-225, lecture), demande par sa revue independante (I4) et complete apres contre-revue (W1 a W3) et apres le fait metier de la PR #225 (camions communs a tous les sites).
Fichiers partages (`docs/SIGTB_2.0_DECISIONS.md`, plan maitre, CLAUDE.md) non modifies : la decision proposee D-226 (section 6) est a y reporter a la fusion.

## 1. Constat

Les fonctions d'ecriture financieres sont SECURITY DEFINER et ne controlaient que le droit de module (et le role pour la signature). Un compte du site A connaissant l'identifiant d'une piece du site B pouvait la soumettre, la signer (director), l'emettre, l'annuler, l'encaisser, la relancer, lui faire un avoir, actualiser ou clore sa reconciliation (constate en contre-revue), en decider une ligne, saisir, controler, notifier ou regulariser une facture Neemba, proposer, decider, controler, executer ou annuler un paiement, ou y appliquer une clause.

## 2. Regle

Migration `supabase/migrations/20261225100000_garde_site_ecritures_finance.sql` (additive : CREATE OR REPLACE ; aucune table, aucune donnee ; droits d'execution conserves).

En tete du bloc de chaque fonction, avant toute autre verification : `PERFORM public.exiger_perimetre_piece(<piece permise>)`. Refus unique, 42501 « Piece hors de votre perimetre », pour une piece d'un autre site, sans rattachement ou inexistante : ni l'existence, ni un montant, un numero ou un etat ne sont reveles (le controle passe avant la lecture de la piece et avant les messages metier). Un profil global passe toujours : comportement et messages inchanges (« Facture introuvable », « Ligne introuvable »).

| Fonction | Piece controlee |
|---|---|
| `avancer_facture` (soumettre, signer, renvoyer, emettre, annuler) | `facture_site_permise(p_id)` |
| `creer_avoir`, `enregistrer_encaissement`, `relancer` | `facture_site_permise(p_facture_id)` |
| `generer_facture`, `actualiser_reconciliation`, `cloturer_reconciliation` | `reconciliation_id_site_permise(...)` |
| `decider_ligne_reconciliation` | reconciliation de la ligne |
| `cloturer_rotations_facture` | facture du perimetre, ou ayant au moins un voyage du perimetre ; les voyages restent clos site par site (pgTAP 111 inchange) |
| `saisir_facture_fournisseur`, `controler_facture_fournisseur`, `notifier_ecart_fournisseur`, `enregistrer_regularisation` | facture Neemba : profil global seulement |
| `proposer_paiement` | `paiement_fournisseur_site_permis(p_facture, p_bon)` |
| `decider_paiement`, `controler_paiement`, `enregistrer_execution_paiement`, `annuler_paiement` | `paiement_id_site_permis(p_id)` |
| `imputer_depense` (source `facture_loueur`), `enregistrer_cout` (piece `facture_loueur`) | facture Neemba : profil global seulement, controle avant le test d'existence (aucun oracle ; deuxieme contre-revue N3, N4) |
| `decider_clause` | facture visee : `facture_site_permise(p_facture)` ; sans facture visee (application **ou renonciation**), la piece n'a pas de site : profil global seulement |

**Factures Neemba.** Fait metier du proprietaire (PR #225) : les camions servent tous les sites, a des postes differents ; `vehicles.site_id` peut etre NULL ou ne refleter qu'un site. La premiere version de W3 (garde `engin_site_permis` par ligne a la saisie) aurait bloque la saisie d'une facture Neemba par un compte de site des qu'un camion etait sans site ou marque d'un autre site, et autorise sur une donnee non fiable. Regles examinees : site de l'engin (non fiable), sites des voyages ou pointages de l'engin sur la periode (une facture couvre la flotte du contrat ; un camion sert plusieurs sites : rattachement multiple et fuite des montants), site saisi a la creation (aucune colonne ni ecran ; une facture Neemba couvre la flotte). Retenu, sans donnee supposee : saisie, controle, notification, regularisation et paiement d'une facture Neemba reserves aux profils globaux, comme leur lecture (D-225). Un paiement sur bon de commande reste rattache au depot du bon.

Rattachement identique a D-225 : facture -> reconciliation (depart ou arrivee) ; avoir -> reconciliation de la facture d'origine ; piece Neemba -> profils globaux ; paiement sur bon -> depot. Les quatre fonctions d'aide de D-225 (`reconciliation_site_permise`, `facture_site_permise`, `facture_fournisseur_site_permise`, `paiement_fournisseur_site_permis`) sont reprises strictement a l'identique (verifie par comparaison du texte) : les deux lots se fusionnent dans n'importe quel ordre. Ajouts : `reconciliation_id_site_permise`, `paiement_id_site_permis` (SECURITY DEFINER, STABLE, `search_path=''`) et la garde interne `exiger_perimetre_piece` (non executable par les comptes).

Les corps sont repris de leur derniere definition par `pg_get_functiondef` sur la base rejouee ; seule la garde commentee D-226 est ajoutee.

## 3. Tests

pgTAP `supabase/tests/database/231_ecritures_perimetre_finance.test.sql`, 45 assertions, jeu isole (octobre 2001), tout annule :
- compte du site A : refus 42501 « Piece hors de votre perimetre » sur les pieces du site B pour chaque fonction ; facture sans site ; clause sans facture ; facture, ligne de reconciliation et facture de rotations inexistantes (meme message) ; actualisation, cloture et decision de ligne d'une reconciliation du site B ; cloture des rotations d'une facture du site B (sans numero ni etat) ; controle d'une facture Neemba d'un engin marque site A et saisie d'une facture Neemba (profils globaux) ; imputation et cout rattaches a une facture Neemba, existante ou non (meme refus) ; aucun encaissement ecrit, facture et reconciliation du site B inchangees ;
- director du site A : signature d'une facture du site B refusee, de son site acceptee ;
- compte du site A sur son site : emission, encaissement, avoir, relance acceptes ;
- compte global : encaissement sur le site B et sur une facture sans site acceptes ; facture et ligne inexistantes : messages d'avant (P0002) ;
- structure : garde presente dans les vingt et une fonctions, garde non executable par `authenticated`, aides SECURITY DEFINER STABLE a search_path vide.

Les tests financiers existants (15, 18, 19, 21, 38, 48, 61, 70, 95, 97, 111, ...) rejouent sans modification.

## 4. Controles

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur (baseline 0) |
| `bash scripts/ci-qualite.sh` | 0 erreur lint, 12 avertissements (baseline 12), ordre des migrations conforme, 0 ecriture directe |
| `npx vitest run` | 93 fichiers, 625 tests verts (2 todo) sur la fusion ; aucun changement front dans ce lot |
| E2E ecrans financiers (`E2E_PORT=5481`) | 29 verts sur la fusion (perimetre-finance, facturation, factures-neemba, suivi-recouvrement, centre-pilotage, contrats-finance, paiements, tableau-de-bord, perimetre-site) |
| `bash scripts/rejeu-migrations.sh --tests`, seul, sur une fusion locale de #223 et #224 au-dessus de `origin/main` | 168 migrations, 0 echec ; 115 fichiers pgTAP, 3 585 assertions, 0 echec (230 : 83, 231 : 45, 215 : 34, 121 : 28) ; code de sortie 0. Un rejeu d'une autre session a demarre pendant ce rejeu, dans son propre conteneur (aucun partage) ; aucun rejeu n'etait en cours au lancement |

## 5. Points a relire

1. `rectifier_ticket_pesee_cbg` et `ouvrir_reconciliation` : la seconde est bornee par D-225 (#223) ; la premiere n'est pas gardee ici (piece rattachee au voyage, perimetre a confirmer).
2. `calculer_clauses`, `generer_rapport_performance` : par contrat, sans site.
3. Un compte rattache qui doit agir sur des pieces sans site (factures Neemba, factures de clause, reconciliations « tous sites ») doit etre global ; la requete de controle de D-225 les compte.
4. Si le proprietaire veut des factures Neemba par site, il faudra un site saisi a la creation (colonne et ecran nouveaux) ; la regle se changera dans `facture_fournisseur_site_permise` sans toucher aux appelants.

## 6. Decision proposee D-226

| D-226 | 2026-11-24 | Proposee (branche `secu/ecritures-perimetre-finance`, non fusionnee, non deployee) | **Garde de site des ecritures financieres** (revue independante de la PR #223, I4 ; contre-revue W1 a W3). Migration `20261225100000_garde_site_ecritures_finance` : en tete de `avancer_facture` (dont signature), `creer_avoir`, `enregistrer_encaissement`, `relancer`, `generer_facture`, `actualiser_reconciliation`, `cloturer_reconciliation`, `decider_ligne_reconciliation`, `cloturer_rotations_facture`, `saisir_facture_fournisseur`, `controler_facture_fournisseur`, `notifier_ecart_fournisseur`, `enregistrer_regularisation`, `proposer_paiement`, `decider_paiement`, `controler_paiement`, `enregistrer_execution_paiement`, `annuler_paiement`, `decider_clause`, et de `imputer_depense` / `enregistrer_cout` pour une piece `facture_loueur`, la piece doit etre dans le perimetre du compte (rattachement D-225) ; refus 42501 « Piece hors de votre perimetre » identique pour une piece d'un autre site, sans site ou inexistante (ni existence, montant, numero ni etat reveles) ; profil global inchange. Factures Neemba (camions communs a tous les sites, fait metier PR #225, `vehicles.site_id` non fiable) : saisie, controle, notification, regularisation et paiement reserves aux profils globaux. Clause sans facture visee, application ou renonciation : profils globaux seulement. `cloturer_rotations_facture` : facture du perimetre ou ayant un voyage du perimetre, voyages clos site par site. Aides D-225 reprises a l'identique, `reconciliation_id_site_permise`, `paiement_id_site_permis`, garde interne `exiger_perimetre_piece`. pgTAP 231 (45 assertions). |
