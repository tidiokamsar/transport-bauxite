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
| `factures_fournisseur` (Neemba) | `has_module_view('contracts') OR is_admin()` ; plus `saisie_module` FOR ALL (statut saisie/controlee) qui ouvrait aussi la lecture | aucun : camions communs a tous les sites (section 2 ter) | profils globaux seulement |
| `factures_fournisseur_lignes` | idem (lecture + `saisie_module` FOR ALL) | facture Neemba | profils globaux seulement |
| `regularisations_fournisseur` | contracts | `facture_id` -> facture Neemba | profils globaux seulement |
| `paiements_fournisseur` | invoices ou contracts | `facture_fournisseur_id` -> facture Neemba (profils globaux), ou `purchase_order_id` -> `warehouses.site_id` | borne |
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

Fonctions d'aide (quatre ; SECURITY DEFINER, STABLE, `search_path = ''`, EXECUTE retire a PUBLIC et anon, accorde a authenticated et service_role) : elles lisent les tables jointes sans recursion RLS (un avoir lit sa facture d'origine dans la meme table) et sans dependre du droit `vehicles` du lecteur.

| Fonction | Regle |
|---|---|
| `reconciliation_site_permise(depart, arrivee)` | global, ou `site_permis` du depart ou de l'arrivee non NULL |
| `facture_site_permise(facture)` | global, ou sites de la reconciliation (avoir : celle de la facture d'origine) |
| `facture_fournisseur_site_permise(facture)` | profil global seulement (aucun rattachement fiable d'une facture Neemba a un site, section 2 ter) |
| `paiement_fournisseur_site_permis(facture_f, bon)` | global, ou facture Neemba permise, ou depot du bon dans un site permis |

| Table | Expression de `perimetre_site` |
|---|---|
| `reconciliations` | `reconciliation_site_permise(site_depart_id, site_arrivee_id)` |
| `factures` | `facture_site_permise(id)` |
| `facture_lignes`, `factures_journal`, `encaissements`, `relances` | `facture_site_permise(facture_id)` |
| `factures_fournisseur` | `facture_fournisseur_site_permise(id)` |
| `factures_fournisseur_lignes` | `facture_fournisseur_site_permise(facture_id)` |
| `regularisations_fournisseur` | `facture_fournisseur_site_permise(facture_id)` |
| `paiements_fournisseur` | `paiement_fournisseur_site_permis(facture_fournisseur_id, purchase_order_id)` |

`etat_creances` redefinie (meme signature, colonnes, droits et calcul D-224) : `AND facture_site_permise(f.id)` dans tous les cas, et un `p_site` donne doit etre permis (`site_permis(p_site)`), sinon resultat vide.

Profil global : `site_permis(NULL)`, vrai seulement pour un compte actif sans site ni affectation (20261121140000). Comme pour vehicles, trips et drivers (D-038), le perimetre s'applique aussi a un administrateur affecte a un site.

Pieces sans rattachement, visibles des seuls profils globaux (choix documente, jamais attribuees a un site par defaut) : facture sans reconciliation ; facture d'une reconciliation sans site ; avoir dont la facture d'origine n'est pas rattachee ; ligne Neemba sans engin ou d'un engin sans site ; facture Neemba sans aucune ligne d'engin de site ; paiement d'un bon dont le depot n'a pas de site.

Ecritures : aucune modifiee. Les fonctions d'ecriture (`generer_facture`, `avancer_facture`, `creer_avoir`, `enregistrer_encaissement`, `relancer`, `saisir_facture_fournisseur`, `controler_facture_fournisseur`, paiements) sont SECURITY DEFINER, proprietaire `supabase_admin`, tables sans FORCE RLS : la politique FOR SELECT ne s'y applique pas.

Retour arriere : `DROP POLICY perimetre_site` sur les dix tables, `DROP FUNCTION` des cinq fonctions d'aide, reprendre `etat_creances` de 20261224100000.

## 2 bis. Corrections apres la revue independante de la PR #223

Migration `supabase/migrations/20261225091000_perimetre_documents_reconciliation.sql` (additive : CREATE OR REPLACE, DROP POLICY IF EXISTS ; corps repris de la derniere definition, seules les lignes commentees D-225 changent ; droits d'execution inchanges).

| Constat | Correction |
|---|---|
| I1. Fuite par `documents` : `documents_lecture` accepte `site_id IS NULL` ; `facture_cbg_donnees` prenait le site de la reconciliation de la piece ; `creer_avoir` n'ecrit pas de `reconciliation_id` : tout document d'avoir etait sans site, donc lisible de tous les sites | `facture_cbg_donnees` : site = depart, sinon arrivee, de la reconciliation ; pour un avoir, celle de la facture d'origine. Politique RESTRICTIVE `documents.perimetre_site_facture` FOR SELECT : `reference_type IS DISTINCT FROM 'facture' OR facture_site_permise(reference_id)` (couvre aussi les documents deja emis sans site, et `documents_signatures` / `documents_journal`, qui lisent `documents`). `generer_document` refuse (42501, « Source hors de votre perimetre de site ») une facture hors perimetre, y compris une source sans site, avec le meme message (l'existence n'est pas revelee) |
| I2. `ouvrir_reconciliation` : un compte non global pouvait ouvrir une reconciliation sans site (puis ne plus la voir) ou sur un autre site | Pour un compte non global : au moins un site non NULL (42501) et `site_permis` sur chaque site fourni (42501, « Site hors de votre perimetre »). Ecran « Nouvelle reconciliation » : pour un compte rattache, la section devient « Trajet (au moins un site de votre perimetre) » et la saisie sans site est bloquee (`erreursOuvertureReconciliation(f, borne)`, vitest) |
| I3. Factures de clause (`decider_clause`) sans reconciliation : invisibles a un director rattache | Aucun site porte : ni `calculs_clauses`, ni `rapports_performance`, ni `contrats` n'ont de site. Rattachement impossible sans donnee inventee : elles restent lisibles des seuls profils globaux (documente), et la requete de controle les compte a part. Le director qui signe doit etre un profil global, ou le proprietaire decide d'un site par contrat (point 7.6) |
| M1. `est_facture_client` servait d'oracle (repond pour toute facture) | `AND facture_site_permise(f.id)` : NULL hors perimetre, comme une facture inexistante |
| M3. Requete de controle : nom des comptes affiche, pas de decompte des pieces non rattachees | Role et identifiant tronque (8 caracteres) seulement ; famille « documents de facture » ajoutee ; seconde partie : reconciliations sans site, factures sans reconciliation (hors clauses), factures de clause, factures d'une reconciliation sans site, avoirs d'origine non rattachee, lignes Neemba sans engin ou d'un engin sans site, factures Neemba sans ligne de site, documents de facture sans site |

### Contre-revue

| Constat | Correction (meme migration 20261225091000, non fusionnee) |
|---|---|
| B1 (bloquant). `document_permis` (SECURITY DEFINER) gardait « site NULL ou permis » : un compte du site A obtenait vrai, la ligne de `pieces_jointes`, l'acces au stockage (`piece_stockage_lecture_permis`) et `document_pdf_contenu` pour le document sans site d'un avoir du site B | Regle commune `document_perimetre_finance(reference_type, reference_id, modele_code, site_id)` (SECURITY DEFINER, STABLE) : document d'une facture -> `facture_site_permise` ; document financier sans site -> profil global. Appliquee par la politique restrictive `documents.perimetre_site_finance` (remplace `perimetre_site_facture`) et ajoutee a `document_permis` ; pieces jointes, stockage et PDF passent par `document_permis` |
| I-a. `generer_document` restait un oracle : la garde venait apres le controle « deja emis » (numero du document revele) et apres `document_donnees` (P0002 pour une facture inexistante) | Garde deplacee des que la source est connue, avant ces etapes : facture (`facture_site_permise`) et bon a payer (`paiement_fournisseur_site_permis` de sa piece) ; refus unique 42501 « Source hors de votre perimetre de site » pour une piece d'un autre site, sans site ou inexistante |
| I-b. Documents financiers sans site : `ordre_paiement_donnees` ne fixait aucun site pour un paiement sur facture Neemba | Le bon a payer d'une facture Neemba reste sans site (section 2 ter : la regle « site des engins » d'abord codee a ete retiree). Pour FACT-CBG, ETAT-NEEMBA et ORDRE-PAIE, un document sans site (dont l'etat Neemba « tous sites ») n'est lisible, et `document_permis` n'est vrai, que pour un profil global. `generer_document_periode` refusait deja a un compte non global un etat sans site (`site_permis(NULL)`) |

Consequence : un ancien document FACT-CBG sans site (avoir emis avant correction) n'est plus lisible que des profils globaux, meme pour le site de l'avoir ; le regenerer (`corriger_document` apres renvoi en correction) lui donne le site de la facture d'origine.

## 2 ter. Factures Neemba : aucun rattachement a un site (fait metier)

Fait du proprietaire (consigne par la PR #225) : les camions servent tous les sites, a des postes differents ; `vehicles.site_id` peut etre NULL ou ne refleter qu'un site. La premiere version de ce lot rattachait une ligne Neemba au site de son engin : elle masquait a tort des lignes aux comptes de site, ou les rattachait au mauvais site. Regles examinees :

| Regle | Donnee | Retenue |
|---|---|---|
| Site de l'engin (`vehicles.site_id`) | non fiable (fait metier) | non, retiree |
| Sites des voyages ou des pointages de l'engin sur la periode facturee | reelle, mais un camion sert plusieurs sites dans le mois : chaque site verrait la ligne entiere (montant de tous les sites), et une ligne a l'heure sans pointage ou au forfait n'a aucun site | non : fuite des montants des autres sites, ou ligne sans site |
| Site saisi a la creation de la facture Neemba | aucune colonne ni ecran aujourd'hui ; une facture Neemba couvre la flotte du contrat, pas un site | non dans ce lot (demande au proprietaire s'il veut des factures Neemba par site) |
| Factures Neemba reservees aux profils globaux | aucune donnee supposee | **oui** |

Consequences : `facture_fournisseur_site_permise` ne vaut que pour un profil global ; lignes, regularisations, paiements sur facture Neemba et bon a payer (ORDRE-PAIE, sans site) suivent ; `engin_site_permis` est retiree. Un paiement sur bon de commande reste rattache au depot du bon (`warehouses.site_id`, donnee physique). Le controle des factures Neemba est donc un travail de compte global (chef de maintenance, charge de contrats, comptable sans site). Ecran : l'etat vide des factures Neemba le dit a un compte de site. `tableau_de_bord_indicateurs` est redefinie dans 20261225091000 : les indicateurs Neemba (factures a controler, ecart) ne sont calcules que pour un profil global sans filtre de site ; sinon valeur NULL et motif « Factures Neemba reservees aux comptes sans site » ou « non rattachees a un site », jamais 0 ni filtre par `vehicles.site_id`. pgTAP 215 adapte (3 assertions reecrites sur la nouvelle regle, meme nombre).

### Deuxieme contre-revue

| Constat | Correction (meme migration 20261225091000, non fusionnee) |
|---|---|
| N1 (bloquant). L'etat contradictoire Neemba d'un site lisait toutes les factures Neemba : `etat_neemba_donnees` prend les factures des contrats des engins du site (contrat commun) ; `generer_document_periode` ne controlait que `site_permis(p_site)` ; le document, au site A, devenait lisible du site A | `generer_document_periode` exige un profil global pour ETAT-NEEMBA, meme avec un site ; `document_perimetre_finance` reserve ETAT-NEEMBA aux profils globaux quel que soit son site (documents deja generes compris) ; `corriger_document` applique la meme regle de lecture (une regeneration rendrait les donnees) |
| N2 (bloquant, regression). `couts_engin` affichait 0 / « sans objet » pour un compte de site : `v_lit_factures` ne testait que le droit contrats, la RLS masquait les lignes Neemba et le calcul concluait « aucune facture » | `v_lit_factures := (has_module_view('contracts') OR is_admin()) AND site_permis(NULL)` ; motif « factures du loueur / fournisseur reservees aux comptes sans site (camions communs a tous les sites) », statut non calculable, montant NULL. `ratios_couts_engin` et le cout par tonne du tableau de bord lisent `couts_engin` : corriges par lecture |

## 3. Tests

pgTAP `supabase/tests/database/230_perimetre_factures.test.sql`, 83 assertions, jeu isole (octobre 2001), tout annule :

- lecteur global (accountant sans site) : 7 factures et avoirs, 4 reconciliations, 2 encaissements, 4 factures Neemba, 6 lignes, 3 paiements, 4 creances (v_creances et etat_creances), `command_center` 3 200 USD ;
- lecteur du site A : sa facture, son avoir et sa facture a signer ; ni facture, avoir, lignes, journal, encaissement, relance du site B ; ni facture sans reconciliation, ni facture d'une reconciliation sans site ; aucune facture Neemba, aucune ligne, regularisation ni paiement sur facture Neemba, meme pour un engin marque site A ; `v_creances`, `etat_creances` (sans site : sa creance, solde 800 ; site B : vide), `command_center` (800 USD, 1 facture en retard), `tracabilite_indicateur('creances_solde')` : sa facture seulement ;
- lecteur sans droit (modules a « aucun ») : aucune facture, aucun encaissement, aucune facture Neemba, `etat_creances` vide, creances de `command_center` NULL (jamais 0) ;
- ecritures du site A inchangees : encaissement, avoir, signature par le director du site A, emission ; resultats lisibles (journal de signature et d'emission) ;
- documents (I1) : le document genere de l'avoir B porte le site B ; un document d'avoir sans site (situation d'avant) n'est lisible du site A que si l'avoir est du site A ; le site A ne voit pas le document de l'avoir B ; `generer_document` refuse au site A la facture B et une facture sans site (meme message) ;
- ouverture (I2) : sans site et sur le site B refusees au site A (42501) ; sur le site A acceptee et lisible ; un global ouvre toujours sans site ;
- oracle (M1) : `est_facture_client` NULL sur la facture B, vrai sur la sienne ;
- contre-revue : pour le document sans site d'un avoir du site B, le site A obtient `document_permis` faux, aucune ligne de piece jointe, `piece_stockage_lecture_permis` faux, `document_pdf_contenu` refuse (P0002 comme un document inexistant) ; `document_permis` vrai pour le document de sa facture ; `generer_document` : piece B deja documentee, facture inexistante et bon a payer du site B refuses en 42501 avec le meme message ; etat Neemba « tous sites » invisible et `document_permis` faux pour le site A, visibles pour le global ; bon a payer d'une facture Neemba : sans site (profils globaux) ;
- deuxieme contre-revue : etat Neemba de son site refuse au compte du site A (42501), etat Neemba deja genere au site A invisible et `document_permis` faux pour lui, visible du global ; `couts_engin` d'un engin loue pour le site A : non calculable avec motif « reservees aux comptes sans site », jamais 0 ; global : calcul sans ce motif ;
- structure : dix politiques restrictives et celle de `documents`, cinq fonctions SECURITY DEFINER STABLE a search_path vide, non executables par anon.

Rejeu des tests financiers existants (15, 18, 19, 21, 38, 41, 48, 54, 61, 95, 97, 215, 216 et les autres) : tous verts, sans modification (section 6).

Front (vitest) : `src/lib/perimetreFinance.test.ts` (4 cas). E2E : `e2e/perimetre-finance.spec.ts` (3 parcours).

## 4. Impact sur les comptes reels

Requete de controle en lecture seule : `deploy/vps/controles/perimetre_finance_d225.sql`, a lancer APRES application de la migration, par le proprietaire ou au deploiement :

```bash
docker exec -i <conteneur db> psql -U supabase_admin -d postgres -X < deploy/vps/controles/perimetre_finance_d225.sql
```

Pour chaque compte actif (role et identifiant tronque, jamais le nom) : site, perimetre (global, site, affectations) et, par famille (factures et avoirs, creances, encaissements, reconciliations, factures Neemba, lignes Neemba, paiements fournisseur, documents de facture), `avant` (regle d'avant : droit de module seul) et `apres` (lecture reelle sous RLS, dans la session du compte), avec « reduit » quand le nombre baisse. Rien n'est ecrit : lectures seules sur les tables metier, resultat en table temporaire, transaction annulee. Seconde partie : decompte des pieces sans rattachement (liste en section 2 bis, M3). Essai sur la base de rejeu avec le jeu du test 230 : global inchange (7/7, 4/4...), site A reduit (factures 7 -> 3, creances 4 -> 1, lignes Neemba 6 -> 2), sans droit 0 -> 0.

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
| `npx vitest run` | 93 fichiers, 625 tests verts (2 todo), dont la regle d'ouverture de reconciliation d'un compte rattache |
| E2E ecrans financiers (`E2E_PORT=5481 E2E_OUT_DIR=dist-e2e-perim`) : perimetre-finance, facturation, factures-neemba, suivi-recouvrement, centre-pilotage, contrats-finance, paiements, tableau-de-bord, perimetre-site | 29 verts (branche et fusion) |
| `bash scripts/rejeu-migrations.sh --tests`, seul, sur une fusion locale de #223 et #224 au-dessus de `origin/main` (`7fac30b`) | 168 migrations, 0 echec ; 115 fichiers pgTAP, 3 585 assertions, 0 echec (230 : 83, 231 : 45, 215 : 34, 121 : 28) ; code de sortie 0. Un rejeu d'une autre session a demarre pendant ce rejeu, dans son propre conteneur (aucun partage) ; aucun rejeu n'etait en cours au lancement. Passes precedentes : 3 504, 3 518, puis 3 574 assertions |

## 7. Points a relire

1. **Ecritures sans garde de site** (non modifie ici ; traite par la PR separee `secu/ecritures-perimetre-finance`, D-226) : `avancer_facture`, `creer_avoir`, `enregistrer_encaissement`, `relancer`, `controler_facture_fournisseur` et les fonctions de paiement controlent le droit de module, pas le site de la piece. Un compte du site A qui connait l'identifiant d'une piece du site B peut encore agir dessus. A traiter par un lot d'ecriture (garde `facture_site_permise` dans chaque fonction), avec revue.
2. **Factures Neemba reservees aux profils globaux** (section 2 ter) : un compte de site avec le droit contrats ne les voit plus. Si le proprietaire veut des factures Neemba par site, il faudra un site saisi a la creation (colonne et ecran nouveaux).
3. **Moteur documentaire** : les documents de facture sont bornes (section 2 bis). Restent a revoir : `corriger_document` verifie le droit sur `d.site_id` (NULL pour un ancien document d'avoir) sans `facture_site_permise` ; `etat_neemba_donnees` et `ordre_paiement_donnees` (documents Neemba et bons a payer) suivent le site calcule par leur jeu de donnees, non relu dans ce lot.
4. **Sans site porte** : `factures_carburant_cbg` (module fuel), `comites_contrat`, `comite_actions` (contrats) restent bornes par le module seul.
5. **Reconciliation sans site** : visible des seuls profils globaux ; depuis 20261225091000, seul un profil global peut encore en ouvrir une. Les reconciliations deja ouvertes sans site en production sont comptees par la requete de controle.
6. **Factures de clause sans site (I3)** : decision attendue du proprietaire si un director ou un charge de contrats est rattache a un site : soit ces comptes restent globaux, soit un site est porte par le contrat client (nouvelle colonne, hors lot).
7. **Cout des politiques (M4)** : une fonction SECURITY DEFINER par ligne lue (lecture du profil, de la reconciliation, de la facture d'origine) ; les listes paginees (`requetePaginee`) et `etat_creances` multiplient ces appels. Acceptable au volume actuel ; a mesurer (`EXPLAIN ANALYZE` sous role authenticated) au-dela de quelques milliers de factures ; piste : fonction renvoyant l'ensemble des reconciliations permises, jointe une fois.
8. **`calculs_clauses` (M2)** : politique de lecture `has_module_view('contracts' ou 'invoices') OR is_admin()`, sans site, alors qu'elle porte des montants proposes et `facture_id`. Aucun site rattachable (contrat sans site) : non borne dans ce lot ; meme decision que le point 6.
9. **Autres usages de `vehicles.site_id`** : `etat_neemba_donnees` filtre encore les engins par `v.site_id = p_site` (l'etat Neemba par site n'est plus accessible qu'aux profils globaux, N1) ; `couts_engin(p_site)` et `ratios_couts_engin` selectionnent les engins d'un site par `vehicles.site_id` pour un global qui filtre un site : liste d'engins a revoir avec le fait metier (le cout de chaque engin, lui, n'en depend pas). Hors lot ; a revoir avec le fait metier (camions communs a tous les sites).

## 8. Decision proposee D-225

| D-225 | 2026-11-24 | Proposee (branche `secu/perimetre-factures`, non fusionnee, non deployee) | **Perimetre site des pieces financieres en lecture** (constat de deux revues independantes). Migration `20261225090000_perimetre_site_finance` : politique RESTRICTIVE `perimetre_site` FOR SELECT sur `reconciliations`, `factures`, `facture_lignes`, `factures_journal`, `encaissements`, `relances`, `factures_fournisseur`, `factures_fournisseur_lignes`, `regularisations_fournisseur`, `paiements_fournisseur`, en ET avec les politiques de module inchangees ; quatre fonctions d'aide SECURITY DEFINER STABLE (`reconciliation_site_permise`, `facture_site_permise`, `facture_fournisseur_site_permise`, `paiement_fournisseur_site_permis`). Rattachement : facture -> reconciliation (depart ou arrivee) ; avoir -> reconciliation de la facture d'origine ; piece Neemba -> profils globaux ; paiement sur bon -> depot du bon. Piece non rattachee : profils globaux seulement. `etat_creances` borne par site meme sans p_site ; documents financiers : `document_perimetre_finance` dans la lecture et `document_permis` (pieces jointes, stockage, PDF), site NULL reserve aux profils globaux, bon a payer d'une facture Neemba sans site, `generer_document` sans oracle ; factures Neemba, lignes, regularisations et paiements sur facture Neemba reserves aux profils globaux (camions communs a tous les sites, `vehicles.site_id` non fiable : fait metier PR #225) ; `v_creances`, `command_center`, `tracabilite_indicateur` et les fonctions INVOKER bornes par lecture. Aucune ecriture modifiee (garde de site des ecritures : lot suivant). Suite apres revue (20261225091000) : site du document d'un avoir = reconciliation de la facture d'origine ; restrictive `documents.perimetre_site_facture` ; `generer_document` refuse une facture hors perimetre ; `ouvrir_reconciliation` exige pour un compte non global au moins un site, tous permis ; `est_facture_client` borne. Factures de clause et `calculs_clauses` sans site : profils globaux seulement. pgTAP 230 (83 assertions) ; ETAT-NEEMBA reserve aux profils globaux (generation, lecture, correction) ; `couts_engin` non calculable pour un compte de site (factures fournisseur reservees aux comptes sans site) ; controle d'impact par compte (sans nom) `deploy/vps/controles/perimetre_finance_d225.sql` a lancer au deploiement. Etats vides des ecrans financiers : mention du perimetre pour un compte borne. |
