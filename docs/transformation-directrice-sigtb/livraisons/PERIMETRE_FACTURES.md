# Perimetre site des pieces financieres (branche `secu/perimetre-factures`)

Redige le 2026-11-24 (`date -u`), depuis `origin/main` = `7fac30b`. Fusion et deploiement : non faits (hors mandat ; la production contient des donnees et 7 comptes reels : deploiement soumis a l'accord du proprietaire).
Fichiers partages (`docs/SIGTB_2.0_DECISIONS.md`, plan maitre, CLAUDE.md) non modifies : la decision proposee D-225 (section 8) est a y reporter a la fusion.

Constat de deux revues independantes : les pieces financieres n'etaient bornees que par le droit de module ; un compte affecte a un site, avec ce droit, lisait factures, avoirs, encaissements, creances et factures Neemba de tous les sites, en lisant la table, `v_creances`, `etat_creances` (p_site NULL) ou `command_center`.

## 1. Cartographie (etat d'avant, base rejouee depuis `origin/main`)

Lecture constatee par `pg_policies` sur la base rejouee (165 migrations). Proprietaire de toutes les tables : `supabase_admin`, aucune en FORCE ROW LEVEL SECURITY. Privilege `authenticated` : SELECT seulement (ecritures retirees, 20261121160000 et 20261215200000).

| Objet | Lecture d'avant | Chemin vers un site | Apres D-225 |
|---|---|---|---|
| `reconciliations` | `has_module_view('invoices' ou 'contracts') OR is_admin()` | `site_depart_id`, `site_arrivee_id` (tous deux facultatifs) | borne |
| `reconciliation_lignes` | module ET `voyage_permis(trip_id)` | voyage | inchange (deja borne) |
| `factures` (factures CBG, avoirs) | module | facture : `reconciliation_id` ; avoir : reconciliation de `facture_origine_id` | borne |
| `facture_lignes` | module | `facture_id` | borne |
| `factures_journal` | module | `facture_id` | borne |
| `encaissements` | module | `facture_id` | borne |
| `relances` | module | `facture_id` | borne |
| `factures_fournisseur` (Neemba) | `has_module_view('contracts') OR is_admin()` ; plus `saisie_module` FOR ALL (statut saisie/controlee) qui ouvrait aussi la lecture | lignes -> `vehicle_id` -> `vehicles.site_id` | borne |
| `factures_fournisseur_lignes` | idem (lecture + `saisie_module` FOR ALL) | `vehicle_id` -> `vehicles.site_id` | borne |
| `regularisations_fournisseur` | contracts | `facture_id` -> facture Neemba | borne |
| `paiements_fournisseur` | invoices ou contracts | `facture_fournisseur_id` -> facture Neemba, ou `purchase_order_id` -> `warehouses.site_id` | borne |
| `v_creances` | vue `security_invoker` | factures | bornee par la RLS des factures |
| `etat_creances(debut, fin, site)` | SECURITY INVOKER ; p_site NULL : aucun bornage propre | reconciliation | borne explicitement (section 2) |
| `command_center`, `tracabilite_indicateur` | SECURITY INVOKER, lisent `etat_creances` | idem | bornes par lecture |
| `tableau_de_bord_indicateurs`, `tdb_creances_ouvertes` | INVOKER, bornage deja ecrit (20261224090000) | idem | inchanges, coherents |
| `dossier_financier`, `ecritures_gestion`, `etat_clotures`, `etat_paiements_fournisseur`, `indicateurs_charge_contrats`, `mes_validations`, `rapport_client`, `rapport_loueur`, `couts_engin`, `mesures_loueur` | SECURITY INVOKER | lisent ces tables | bornes par la RLS, sans redefinition |
| Exports d'ecran (`nomExport` des listes) | exportent les lignes lues | idem | bornes par la RLS |
| `facture_cbg_donnees`, `etat_neemba_donnees`, `ordre_paiement_donnees` | SECURITY DEFINER, non executables par `authenticated` (moteur documentaire) | `o_site`, `p_site` | hors lot (point 7.3) |
| `factures_carburant_cbg`, `comites_contrat`, `comite_actions` | module seul | aucun site porte | hors lot (point 7.4) |

## 2. Politiques et fonctions touchees

Migration `supabase/migrations/20261225090000_perimetre_site_finance.sql` (additive, idempotente, aucune table, aucune donnee).

Principe : une politique **RESTRICTIVE** `perimetre_site` FOR SELECT TO authenticated par table, combinee (ET) avec les politiques permissives existantes, qui ne sont ni supprimees ni modifiees. Les droits de module restent donc exactement les memes ; la restrictive retire seulement les lignes hors perimetre (elle borne aussi la lecture que `saisie_module` FOR ALL ouvrait sur les factures Neemba).

Fonctions d'aide (SECURITY DEFINER, STABLE, `search_path = ''`, EXECUTE retire a PUBLIC et anon, accorde a authenticated et service_role) : elles lisent les tables jointes sans recursion RLS (un avoir lit sa facture d'origine dans la meme table) et sans dependre du droit `vehicles` du lecteur.

| Fonction | Regle |
|---|---|
| `reconciliation_site_permise(depart, arrivee)` | global, ou `site_permis` du depart ou de l'arrivee non NULL |
| `facture_site_permise(facture)` | global, ou sites de la reconciliation (avoir : celle de la facture d'origine) |
| `engin_site_permis(vehicule)` | global, ou engin d'un site permis (engin absent ou sans site : global seulement) |
| `facture_fournisseur_site_permise(facture)` | global, ou au moins une ligne d'un engin d'un site permis |
| `paiement_fournisseur_site_permis(facture_f, bon)` | global, ou facture Neemba permise, ou depot du bon dans un site permis |

| Table | Expression de `perimetre_site` |
|---|---|
| `reconciliations` | `reconciliation_site_permise(site_depart_id, site_arrivee_id)` |
| `factures` | `facture_site_permise(id)` |
| `facture_lignes`, `factures_journal`, `encaissements`, `relances` | `facture_site_permise(facture_id)` |
| `factures_fournisseur` | `facture_fournisseur_site_permise(id)` |
| `factures_fournisseur_lignes` | `engin_site_permis(vehicle_id)` |
| `regularisations_fournisseur` | `facture_fournisseur_site_permise(facture_id)` |
| `paiements_fournisseur` | `paiement_fournisseur_site_permis(facture_fournisseur_id, purchase_order_id)` |

`etat_creances` redefinie (meme signature, colonnes, droits et calcul D-224) : `AND facture_site_permise(f.id)` dans tous les cas, et un `p_site` donne doit etre permis (`site_permis(p_site)`), sinon resultat vide.

Profil global : `site_permis(NULL)`, vrai seulement pour un compte actif sans site ni affectation (20261121140000). Comme pour vehicles, trips et drivers (D-038), le perimetre s'applique aussi a un administrateur affecte a un site.

Pieces sans rattachement, visibles des seuls profils globaux (choix documente, jamais attribuees a un site par defaut) : facture sans reconciliation ; facture d'une reconciliation sans site ; avoir dont la facture d'origine n'est pas rattachee ; ligne Neemba sans engin ou d'un engin sans site ; facture Neemba sans aucune ligne d'engin de site ; paiement d'un bon dont le depot n'a pas de site.

Ecritures : aucune modifiee. Les fonctions d'ecriture (`generer_facture`, `avancer_facture`, `creer_avoir`, `enregistrer_encaissement`, `relancer`, `saisir_facture_fournisseur`, `controler_facture_fournisseur`, paiements) sont SECURITY DEFINER, proprietaire `supabase_admin`, tables sans FORCE RLS : la politique FOR SELECT ne s'y applique pas.

Retour arriere : `DROP POLICY perimetre_site` sur les dix tables, `DROP FUNCTION` des cinq fonctions d'aide, reprendre `etat_creances` de 20261224100000.

## 3. Tests

pgTAP `supabase/tests/database/230_perimetre_factures.test.sql`, 47 assertions, jeu isole (octobre 2001), tout annule :

- lecteur global (accountant sans site) : 7 factures et avoirs, 4 reconciliations, 2 encaissements, 4 factures Neemba, 6 lignes, 2 paiements, 4 creances (v_creances et etat_creances), `command_center` 3 200 USD ;
- lecteur du site A : sa facture, son avoir et sa facture a signer ; ni facture, avoir, lignes, journal, encaissement, relance du site B ; ni facture sans reconciliation, ni facture d'une reconciliation sans site ; factures Neemba ayant une ligne de son site ; lignes de ses engins seulement (ni site B, ni sans engin, ni engin sans site) ; ni regularisation ni paiement du site B ; `v_creances`, `etat_creances` (sans site : sa creance, solde 800 ; site B : vide), `command_center` (800 USD, 1 facture en retard), `tracabilite_indicateur('creances_solde')` : sa facture seulement ;
- lecteur sans droit (modules a « aucun ») : aucune facture, aucun encaissement, aucune facture Neemba, `etat_creances` vide, creances de `command_center` NULL (jamais 0) ;
- ecritures du site A inchangees : encaissement, avoir, signature par le director du site A, emission ; resultats lisibles (journal de signature et d'emission) ;
- structure : dix politiques restrictives, cinq fonctions SECURITY DEFINER STABLE a search_path vide, non executables par anon.

Rejeu des tests financiers existants (15, 18, 19, 21, 38, 41, 48, 54, 61, 95, 97, 215, 216 et les autres) : tous verts, sans modification (section 6).

Front (vitest) : `src/lib/perimetreFinance.test.ts` (4 cas). E2E : `e2e/perimetre-finance.spec.ts` (3 parcours).

## 4. Impact sur les comptes reels

Requete de controle en lecture seule : `deploy/vps/controles/perimetre_finance_d225.sql`, a lancer APRES application de la migration, par le proprietaire ou au deploiement :

```bash
docker exec -i <conteneur db> psql -U supabase_admin -d postgres -X < deploy/vps/controles/perimetre_finance_d225.sql
```

Pour chaque compte actif : role, site, perimetre (global, site, affectations) et, par famille (factures et avoirs, creances, encaissements, reconciliations, factures Neemba, lignes Neemba, paiements fournisseur), `avant` (regle d'avant : droit de module seul) et `apres` (lecture reelle sous RLS, dans la session du compte), avec « reduit » quand le nombre baisse. Rien n'est ecrit : lectures seules sur les tables metier, resultat en table temporaire, transaction annulee. Essai sur la base de rejeu avec le jeu du test 230 : global inchange (7/7, 4/4...), site A reduit (factures 7 -> 3, creances 4 -> 1, lignes Neemba 6 -> 2), sans droit 0 -> 0.

Je ne me suis pas connecte au serveur : l'impact reel sur les 7 comptes n'est pas mesure. A regarder au premier lancement :
- tout compte de production avec `site_id` renseigne perd la vue des pieces non rattachees ; en particulier, une reconciliation ouverte sans site (les champs site de « Nouvelle reconciliation » sont facultatifs) rend sa facture, ses avoirs, encaissements et relances invisibles a ce compte ;
- la production n'a qu'un site : un compte de ce site ne perd que les pieces sans rattachement.

## 5. Front

Etats vides honnetes : pour un compte borne (`profiles.site_id` ou `perimetre_affecte`), le detail de l'etat vide ajoute « Votre compte est limité à son site : les pièces des autres sites, et celles qui ne sont rattachées à aucun site (...), ne sont pas affichées. » Ecrans : Facturation (`FacturesView`), Recouvrement (`RecouvrementView`), Controle des factures Neemba (`FacturesNeembaView`), onglet Creances du Centre de pilotage (`ChaineIntegree`). Le tableau de bord par role affichait deja le motif du serveur. La mention ne remplace pas la RLS, qui fait foi.

Fichiers : `src/lib/perimetreFinance.ts` (regle pure, testee), `src/lib/usePerimetreBorne.ts` (crochet), `Profile.perimetre_affecte` ajoute au type (`src/lib/supabase.ts`).

## 6. Controles

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur (baseline 0) |
| `bash scripts/ci-qualite.sh` | 0 erreur lint, 12 avertissements (baseline 12), ordre des migrations conforme, 0 ecriture directe |
| `npx vitest run` | 93 fichiers, 625 tests verts (2 todo) |
| E2E ecrans financiers (`E2E_PORT=5481 E2E_OUT_DIR=dist-e2e-perim`) : perimetre-finance, facturation, factures-neemba, suivi-recouvrement, centre-pilotage, contrats-finance, paiements, tableau-de-bord, perimetre-site | 29 verts |
| `bash scripts/rejeu-migrations.sh --tests` (seul, aucun autre conteneur sigtb-rejeu) | 166 migrations rejouees, 0 echec ; 114 fichiers pgTAP, 3 504 assertions, 0 echec (dont 230 : 47, 215 : 34, 216 : 12) ; code de sortie 0 |

## 7. Points a relire

1. **Ecritures sans garde de site** (non modifie, hors mandat) : `avancer_facture`, `creer_avoir`, `enregistrer_encaissement`, `relancer`, `controler_facture_fournisseur` et les fonctions de paiement controlent le droit de module, pas le site de la piece. Un compte du site A qui connait l'identifiant d'une piece du site B peut encore agir dessus. A traiter par un lot d'ecriture (garde `facture_site_permise` dans chaque fonction), avec revue.
2. **En-tete Neemba multi-sites** : une facture Neemba dont une ligne est d'un engin du site A est lisible en entier (montant total facture, ecart total) par le site A, meme si d'autres lignes sont d'autres sites ; seules les lignes sont filtrees. Alternative plus stricte : reserver ces factures aux profils globaux.
3. **Fonctions du moteur documentaire** (`facture_cbg_donnees`, `etat_neemba_donnees`, `ordre_paiement_donnees`) : SECURITY DEFINER, non executables directement ; leur bornage depend de `generer_document` (droit d'ecriture et site du document). A verifier dans un lot dedie.
4. **Sans site porte** : `factures_carburant_cbg` (module fuel), `comites_contrat`, `comite_actions` (contrats) restent bornes par le module seul.
5. **Reconciliation sans site** : visible des seuls profils globaux. Si l'exploitation ouvre des reconciliations « tous sites », il faudra soit rendre le site obligatoire a l'ouverture, soit accepter que seuls les comptes globaux les voient.
6. **Cout des politiques** : une fonction par ligne lue (lecture de profil et de reconciliation) ; acceptable au volume actuel, a mesurer si les factures se comptent en milliers.

## 8. Decision proposee D-225

| D-225 | 2026-11-24 | Proposee (branche `secu/perimetre-factures`, non fusionnee, non deployee) | **Perimetre site des pieces financieres en lecture** (constat de deux revues independantes). Migration `20261225090000_perimetre_site_finance` : politique RESTRICTIVE `perimetre_site` FOR SELECT sur `reconciliations`, `factures`, `facture_lignes`, `factures_journal`, `encaissements`, `relances`, `factures_fournisseur`, `factures_fournisseur_lignes`, `regularisations_fournisseur`, `paiements_fournisseur`, en ET avec les politiques de module inchangees ; cinq fonctions d'aide SECURITY DEFINER STABLE (`reconciliation_site_permise`, `facture_site_permise`, `engin_site_permis`, `facture_fournisseur_site_permise`, `paiement_fournisseur_site_permis`). Rattachement : facture -> reconciliation (depart ou arrivee) ; avoir -> reconciliation de la facture d'origine ; ligne Neemba -> site de l'engin ; facture Neemba -> au moins une ligne permise ; paiement -> facture Neemba ou depot du bon. Piece non rattachee : profils globaux seulement. `etat_creances` borne par site meme sans p_site ; `v_creances`, `command_center`, `tracabilite_indicateur` et les fonctions INVOKER bornes par lecture. Aucune ecriture modifiee (garde de site des ecritures : lot suivant). pgTAP 230 (47 assertions) ; controle d'impact par compte `deploy/vps/controles/perimetre_finance_d225.sql` a lancer au deploiement. Etats vides des ecrans financiers : mention du perimetre pour un compte borne. |
