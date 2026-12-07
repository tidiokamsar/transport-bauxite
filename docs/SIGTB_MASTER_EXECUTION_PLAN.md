# SIGTB : plan maître d'exécution

> **Erratum du 2026-11-15 (D-070).** Des entrees de ce document portent les dates du 2026-11-16, du 2026-11-17 ou du 2026-11-18. Ces dates sont fausses : le travail correspondant a ete fait le 2026-11-15. L'horodatage des commits et l'heure du serveur, lus par `date -u`, le confirment. Les entrees sont laissees telles quelles pour la tracabilite ; seul cet erratum les corrige. Les numeros de migration `20261116...` a `20261120...` sont des identifiants de sequence, pas des dates : les versions deja appliquees en production ne sont pas renommees.


**Mandat :** prompt maître global du 2026-11-15 (26 modules, phases 0 à 9). **Point de départ :** production `feda997`, toutes migrations appliquées (vérifié sur le serveur le 2026-11-15) ; comptes administrateur, DG et chargé de contrats créés.

Documents liés : [matrice de couverture](SIGTB_MODULE_COVERAGE_MATRIX.md) (état par fonctionnalité), [architecture cible](SIGTB_ARCHITECTURE_TARGET.md), [blueprint fonctionnel](SIGTB_FUNCTIONAL_BLUEPRINT.md), [porte qualité](SIGTB_QUALITY_GATE.md), [notes de version](SIGTB_RELEASE_NOTES.md), [suivi par LOT](SIGTB_2.0_PROGRESS.md), [décisions](SIGTB_2.0_DECISIONS.md).

Ce plan ordonne les lots. Les lots du CDC 2.0 (LOT 00 à 19) restent la nomenclature du suivi ; chaque lot ci-dessous indique le LOT CDC auquel il se rattache.

## 0. Mandat de recentrage du 5 decembre 2026 (lots R0 a R8)

> **Erratum du 2026-12-06 (regle D-070).** Le journal de la section 5 n'a pas ete tenu apres le 2026-11-17 ; le travail du 2026-11-17 au 2026-12-03 est consigne dans `docs/SIGTB_2.0_PROGRESS.md`, le registre des decisions (D-090 a D-262) et `docs/SIGTB_RELEASE_NOTES.md`. A partir du 2026-12-06, l'avancement du mandat de recentrage est tenu ici, apres chaque etape.

Mandat : `docs/recentrage/00_MISSION.md` (remplace le mandat global du 24 novembre et le mandat de simplification du 29 novembre, archives dans `docs/archive/mandats-externes/`, D-272). Ordre : R0 a R8. Arrets obligatoires (section 9 du mandat) : aucun deploiement en production, aucune purge ni premiere saisie reelle, aucune suppression definitive, aucune operation financiere reelle, aucune modification des droits d'un utilisateur reel ; l'agent prepare, le proprietaire declenche.

Point de depart constate (lecture seule) : `main` `dc9c35a` ; production web `71de0c1`, 198 versions de migration enregistrees (max `20270115090000`) ; 200 fichiers de migration dans le depot (199 versions).

| Lot | Contenu | Etat | Preuve |
|---|---|---|---|
| R0 | Coherence (decisions, CLAUDE.md, migrations) et inventaire | Termine (fusionne, repete en recette ; non deploye en production, lancement par le proprietaire) | `main` 9019eff, etiquette `r0-recette` ; recette : 2 migrations, 140 fichiers pgTAP verts, 4 367 assertions |
| R1 | Disponibilite calculee, dossiers equipement et chauffeur | **Termine** (fusion `54cc17a` dans main, repete en recette le 2026-12-07 ; production a valider) | Rejeu de la fusion : 204 migrations, 143 fichiers pgTAP verts ; etiquette `r1-recette` |
| R2 | HSEC 1 et 2 qui bloquent le Dispatch | A faire | |
| R3 | Journee de shift complete, journee de reference en E2E contre une vraie base | A faire | |
| R4 | Carburant, tarifs, couts et performance | A faire | |
| R5 | GPS embarques via connecteur et carte unique | A faire | |
| R6 | Application Android des agents | A faire | |
| R7 | Interfaces et design | A faire | |
| R8 | HSEC 3 a 5 | A faire | |

### Journal du recentrage

| Date (`date -u`) | Lot | Etape | Resultat et preuve |
|---|---|---|---|
| 2026-12-06 | R0 | Kit du proprietaire verse au depot | `docs/recentrage/`, `docs/fiches-client/LISEZ-MOI.md` (aucun PDF fourni) ; commit 8502521 |
| 2026-12-06 | R0 | Registre | D-264 a D-272 (D1 a D9), D-273 et D-274 (renumerotation des doublons D-102 et D-261), D-275 (matrice des roles appliquee sans decision ni enregistrement) ; errata dates des doublons D-037 et D-144 et de 51 statuts perimes (branches verifiees ancetres de `main` et de `71de0c1`) ; mentions « Remplacee par » ajoutees aux statuts, aucune entree reecrite ; commit f3ec1b1 |
| 2026-12-06 | R0 | CLAUDE.md et mandats externes | Etat connu au 2026-12-06 (Sangaredi, Android 0.6.0 et PWA reserves aux agents, donnees reelles et jeu d'exemple en production, deploiement « toujours demander », GPS embarques, ENTERPRISE gele) ; section 9 : HSE leve pour HSEC 1 et 2, GPS par tablette remplace ; mandats du 24 et du 29 novembre archives ; commit 637c829 |
| 2026-12-06 | R0 | Version de migration en double `20270113100000` | Constat : `admin_borne_licence` et `terrain_carburant_stock_pneus` ; le script d'application enregistre une version une fois ; production : borne de licence presente (appliquee a la main), recette : absente ; base neuve : fonctions terrain absentes. Correction : migration additive `20270116090000_r0_is_admin_borne_licence.sql` (is_admin a l'identique), pgTAP 320 (7 assertions, aucun test ne couvrait la borne), `appliquer-migrations.sh` applique tous les fichiers d'une version non enregistree, `controle-ordre-migrations.sh` refuse toute nouvelle version en double ; commit 352efae |
| 2026-12-06 | R0 | Matrice des roles `20270114110000` | Effets en vigueur en production et en recette, version non enregistree : le prochain `appliquer-migrations.sh` s'arreterait (code 3). Script pret, non lance : `deploy/vps/r0/enregistrer-matrice-roles.sh` (apercu par defaut, `CONFIRMER=oui` pour ecrire, controle des 11 effets, controle apres, retour arriere documente). A lancer par le proprietaire avant tout deploiement (D-275) |
| 2026-12-06 | R0 | Catalogue des fiches | `docs/catalogue/FICHES_CLIENT_HSEC_PESAGE_POINTAGE.md` : HSEC 1 a 5, Pesage, Pointage rattaches aux fiches existantes (FAV, FEV, FACC, FCBG, FR, FP), gabarits « a confirmer » faute de PDF |
| 2026-12-06 | R0 | Documents contradictoires | Errata dates en tete de `30_TELEMATIQUE_ET_MOBILITE.md`, `SIGTB_GPS_ANDROID_SPEC.md`, `SIGTB_GEOSPATIAL_SPEC.md` (D-264, D-265) |
| 2026-12-06 | R0 | Branches | `docs/recentrage/R0_BRANCHES_FUSIONNEES.md` : 311 branches distantes fusionnees, proposees a la suppression, rien supprime ; seule non fusionnee : `simplification/saisie-directe` (D-263, garee, R3 ou R4) |
| 2026-12-06 | R0 | Rejeu et attribution des rouges | Rejeu de la branche : 201 migrations sur 201 ; pgTAP 111 fichiers verts, 27 rouges identiques a ceux de `main` `dc9c35a` (rejeu de reference le meme jour : 200 migrations, 111 verts, memes 27 rouges) ; ils viennent de la matrice des roles `20270114110000` (D-275), aucun test n'ayant ete aligne. Ligne de base des rouges pour R1 a R8 : 02, 08, 09, 10, 13, 14, 18, 20, 25, 27, 32, 36, 38, 39, 42, 47, 48, 51, 52, 53, 54, 56, 71, 103, 112, 142, 244. Aucun droit modifie (arret 5) : question au proprietaire |
| 2026-12-06 | R0 | Typecheck et unitaires | `main` avait 4 erreurs TypeScript depuis le 2026-12-03 (imports `RoleTdb` et `KeyRound` retires) : corrige (0 erreur, lint 9 avertissements, cliquet vert). Vitest : 1 rouge preexistant (`src/routes/niveaux.test.ts` : « ma-licence », masquee par a95e296 (D-259), restait classee dans la section Parametres) corrige ; 857 verts. Second rejeu apres corrections : 201 migrations, 112 fichiers verts dont le 320 (8 assertions), memes 27 rouges que `main` |
| 2026-12-06 | R0 | **Interface en ligne perimee** (lecture seule) | Les releases web `fd1292f`, `af9377a` et `71de0c1` (mises en ligne le 2026-12-03, 15:46) portent un `index.html` du 2026-11-29 06:03 qui charge `assets/index-CTtzEnJe.js` : l'interface servie n'a ni la navigation par niveaux (D-260) ni la saisie rapide (D-262), et ses quatre ecrans editeur pointent vers des composants non definis. La base, elle, est a jour. L'ancien controle apres deploiement comparait le premier `index-*.js` alphabetique, pas le point d'entree. Controle fiable ajoute : `deploy/vps/r0/verifier-front.sh` (lecture seule ; constate ECHEC sur la production). Redeploiement prepare, non declenche (arret 1) |
| 2026-12-06 | R0 | E2E | Suite complete : 256 verts, 2 rouges preexistants (aussi rouges sur `main`) : test FC sans le compteur exige par D-233 (test aligne) ; hors ligne, fichiers precaches non servis quand la reponse porte `Vary: Origin` (service worker : `ignoreVary` pour les fichiers a empreinte). Les deux fichiers E2E repasses : 8 verts |
| 2026-12-06 | R0 | **Reponses du proprietaire** (question groupee unique de la session) | (1) interface : Claude prepare, le proprietaire lance -> `deploy/vps/r0/deployer.sh` ; (2) matrice des roles confirmee -> D-275 acceptee, 27 tests alignes ; (3) 311 branches fusionnees supprimees (verifiees une a une, noms et SHA dans `docs/recentrage/R0_BRANCHES_SUPPRIMEES.tsv`) ; (4) la session « Transport Bauxite (fork) » s'arrete, la session principale reprend son perimetre (consigne transmise) |
| 2026-12-06 | R0 | Inventaire par entite | `docs/SIGTB_MODULE_COVERAGE_MATRIX.md` section 6 : 108 entites (69 fonctionne, 31 partiel, 5 manquant, 2 demonstration, 1 doublon), doublons, ecrans et fonctions morts, manques rattaches aux lots R1 a R8, points non verifies ; commit ae3e429 |
| 2026-12-06 | R0 | Mise en ligne preparee (non lancee) | `deploy/vps/r0/deployer.sh` (compilation avant toute ecriture serveur, sauvegarde verifiee, matrice, migrations et pgTAP avec nombre de fichiers verts = nombre de fichiers, bascule atomique, retour arriere reverifie) ; `verifier-front.sh` compare index.html, sw.js et point d'entree octet pour octet (constat : le site sert les fichiers du serveur sans transformation) ; `appliquer-migrations.sh` : un fichier pgTAP sans assertion est un echec ; revue independante (4 importants, 6 mineurs) puis contre-revue conforme ; commit 5b64363 |
| 2026-12-06 | R0 | Matrice enregistree en recette | `enregistrer-matrice-roles.sh sigtb-recette-db` : 12 controles a 0 ecart, version `20270114110000` enregistree (06:00 UTC) ; production : apercu seulement, l'enregistrement est l'etape 4 de `deployer.sh` lance par le proprietaire |
| 2026-12-06 | R0 | Tests alignes sur D-275 | 26 fichiers pgTAP alignes (aucun plan ni aucune assertion retires, aucun test saute) ; revue independante : acteurs coherents avec la matrice, trois droits individuels de contournement signales puis retires (18, 27, 38, 53) ; commit f8fba89 |
| 2026-12-06 | R0 | **D-276** (defaut revele par l'alignement) | Le charge de contrats et le comptable ne lisaient plus les pieces de leur domaine (engins sous les releves et le remplissage, factures du loueur et bons de commande a payer, immobilisations du controle Neemba) : migration `20270116100000` (lectures seules bornees, `disponibilite_engins` alignee), test 321 ; revue et contre-revue conformes |
| 2026-12-06 | R0 | Rejeu final de la branche | 202 migrations sur 202 ; 140 fichiers pgTAP verts sur 140, 4 367 assertions (log `rejeu-r0-final4`, apres l'assertion negative du test 321 demandee par la revue de securite) ; E2E 258 verts, 23 sautes, 0 echec (API simulee) ; typecheck 0, lint 9 avertissements (cliquet tenu), ecritures directes 0 ; vitest 857 verts (123 fichiers) |
| 2026-12-06 | R0 | Fusion dans `main` | `--no-ff` sur `origin/main` a jour (dc9c35a) : `main` 9019eff, poussee directe (creation de PR refusee par GitHub) ; aucun deploiement |
| 2026-12-06 | R0 | Repetition sur la recette | Sauvegarde `recette-avant-r0-20261206T072433Z.dump` verifiee (sha256 OK, `pg_restore --list` 9 045 entrees) ; depot `/opt/sigtb-recette/depot/9019eff` ; `SIGTB_CONTENEUR=sigtb-recette-db bash deploy/vps/appliquer-migrations.sh --tests` : 2 migrations appliquees (20270116090000, 20270116100000), 140 fichiers pgTAP OK sur 140, 4 367 assertions, code 0, 07:29:24Z a 07:32:46Z (log `/opt/sigtb-recette/migr-9019eff.log`) ; recette a 201 versions, max 20270116100000 |
| 2026-12-06 | R0 | Version a lancer par le proprietaire | Etiquette annotee `r0-recette` sur 9019eff, poussee. Commande : `git checkout r0-recette` puis `SIGTB_HOTE=... SIGTB_CLE=... SIGTB_CIBLE=r0-recette bash deploy/vps/r0/deployer.sh` (sauvegarde, migrations et pgTAP, publication atomique, controle apres, retour arriere automatique) |
| 2026-12-06 | R0 | **Lot termine** | Toutes les etapes de fin (`05_PLAN_DES_LOTS.md`) : rejeu complet vert, registre et `CLAUDE.md` concordants, chaque manque de l'inventaire rattache a un lot (matrice, section 6). Production inchangee (71de0c1), conformement a l'arret 1 du mandat |
| 2026-12-06 | R1 | **D-277** etat operationnel calcule | Migration `20270117090000_r1_etat_operationnel` (branche `lot-r1/disponibilite`) : neuf etats calcules cote serveur (`etat_operationnel_engin`, `v_etats_flotte`, `v_dernieres_positions`), refus d'affectation (camion ou engin bloque HSE, statut absent) et de depart (blocage HSE anterieur au depart), regle pneu critique parametrable (desactivee par defaut, `a_verifier`). pgTAP 322 (55 assertions) ; 37 et 195 alignes. Revue independante : 15 constats, tous corriges (a9ad711) ; contre-revue : conforme, 4 mineurs (61d2a1e). Rejeu complet sur a9ad711 : 203 migrations, 141 fichiers pgTAP verts (log `rejeu-r1-a9ad711`). Fusionnee dans main le 2026-12-06 (a8ef43d) ; repete en recette le 2026-12-07 |
| 2026-12-06 | R1 | **D-278** imputations CBG et partagee | Migration `20270117100000_r1_imputations_cbg_partagee` (branche `lot-r1/imputations`, 163bbec) : contrainte elargie, arret CBG sans intervention du loueur, arret partage jamais reparti par le systeme, heures a part (rapport loueur, etat Neemba, disponibilite), constat d'information au controle des factures du loueur sans changement de montant ; FIMM v4 et ETAT-NEEMBA v3. pgTAP 323 (25 assertions) vert ; 14 fichiers voisins verts dans le conteneur du rejeu. Contre-revue faite par la session enterprise le 2026-12-03 (les 8 constats verifies, aucun nouveau constat bloquant). Fusionnee dans main le 2026-12-06 (a8ef43d) ; repete en recette le 2026-12-07 |
| 2026-12-06 | R1 | Interface (etats et dossiers) | Terminee : etat calcule sur la carte, le Dispatch et la fiche engin, dossier equipement, affectations du chauffeur, regle pneu dans le parametrage |
| 2026-12-06 | R1 | Contre-revue D-278 (reprise de la sous-agent interrompue : limite d'usage) | Faite par la session enterprise le 2026-12-03 sur le diff `886a2a4` : les 8 constats verifies un a un (ordre des controles de l'impression FM, constat de partage unique par ligne sans calcul de part, numero de version = max+1 avec garde anti double-application, perimetre avant imputation). Aucun nouveau constat bloquant |
| 2026-12-07 | R1 | Fusion dans `main` et repetition sur la recette | `--no-ff` de `54cc17a` dans main a jour : `main` a8ef43d, poussee directe ; etiquette annotee `r1-recette` poussee. Sauvegarde `recette-avant-r1-20261207T002225Z.dump` verifiee (sha256 OK) ; depot `/opt/sigtb-recette/depot/a8ef43d` ; migrations 20270117090000 et 20270117100000 appliquees ; 143 fichiers pgTAP OK sur 143, 0 echec (log `/opt/sigtb-recette/tests-r1-final.log`, run detache) ; web recette publie (release precedente conservee, verifier-cle.js pose) ; controle : HTTP 200 avec identifiants de recette (basic auth R4 actif) |
| 2026-12-07 | R1 | **Lot termine (recette)** | Toutes les etapes de fin : contre-revue faite, rejeu local et recette verts, fusion poussee, etiquette posee. Production inchangee (71de0c1), conformement a l'arret 1 du mandat ; mise en production de R1 a valider apres la recette |

## 1. Phase 0 : reprise (réalisée le 2026-11-15)

| Contrôle | Résultat |
|---|---|
| Branches et PR | PR #32 à #50 fusionnées ; aucune PR ouverte avant ce plan |
| Production | `feda997` côté code et front ; 29 migrations appliquées ; 3 comptes (admin, director, contract_manager) |
| Données en production | Démonstration D-020 (identifiants `dec0de00-`), purge obligatoire avant la première saisie réelle ; aucun réglage dans `settings` |
| Tests locaux | 24 fichiers pgTAP, unitaires Vitest, E2E Playwright sur API simulée ; CI locale `npm run ci:locale` |
| CI distante | GitHub Actions ne démarre pas (compte bloqué pour facturation) : aucun résultat distant possible |
| Typecheck / lint | 37 erreurs TypeScript (cliquet), 0 erreur lint |
| Audit des écrans hérités | Voir les constats transverses de la matrice (colonnes inexistantes, écritures directes, trois régimes RLS, pas de stockage de fichiers) |

## 2. Ordre d'exécution

Chaque lot : branche, migration idempotente, pgTAP, unitaires et E2E pertinents, décision consignée, PR, CI locale verte, fusion, sauvegarde, déploiement, vérification post-déploiement, mise à jour de ce plan, de la matrice et des notes de version.

### Phase 2 : sécurité et intégrité (P0)

| # | Lot | Modules | LOT CDC | Contenu | Statut |
|---|---|---|---|---|---|
| 1 | Registre carburant (D-041) | 13 | 10 | Stock calculé depuis les mouvements validés, réception mesurée, transferts, distributions, inventaires, annulation, séparation saisie / décision | Déployé le 2026-11-15 (8144424) |
| 2 | Assainissement des écrans non conformes | 12, 16, 17, 20, 25, divers | 01 | Retirer du menu le portail client fabriqué ; retirer les chiffres et recommandations codés en dur des pneus ; supprimer le numéro aléatoire des achats ; retirer le droit DELETE du navigateur sur les enregistrements métier (commandes, paie, présences, pneus, ordres de travail, mouvements de stock, alertes) | Déployé le 2026-11-15 (94ce255) |
| 3 | Relevés kilométriques (lot K) | 06, 07, 08, 10, 20 | 07, 12 | Relevés d'odomètre append-only (source, auteur, heure, justificatif) ; distances référence, déclarée, mesurée, validée, facturable ; contrôle Neemba et facture au km sur la seule distance validée | Déployé le 2026-11-15 (6e88e61) |
| 4 | Registre des stocks magasin (lot M) | 17 | 11 | Mouvements append-only, solde calculé, entrées, sorties, transferts, inventaires, ajustements autorisés ; correction des colonnes de l'écran | Déployé le 2026-11-15 (7abf1b6) |
| 5 | MFA côté client | 02 | 01 | Inscription TOTP, écran des facteurs, puis activation de `mfa_exige` par l'administrateur | Déployé le 2026-11-15 (d34b10c) ; activation : décision du propriétaire |
| 6 | Périmètre site étendu | 02 | 02 | `site_permis` sur les tables restantes porteuses d'un site (stocks, achats, maintenance, RH) | Déployé le 2026-11-15 (c1f4bfe) ; RH et achats hors champ |

### Phase 3 et 4 : modules opérationnels essentiels (P1)

| # | Lot | Modules | LOT CDC | Contenu |
|---|---|---|---|---|
| 7 | Infrastructures de site (lot I, D-047 déployé le 2026-11-15, d11cf3c) | 03, 06 | 02 | Points de chargement, dépôts, ponts-bascules, stations ; capacités, horaires, fermetures temporaires ; contraintes du dispatch (dépôt fermé, saturé) |
| 8 | Shifts opérables (lot S, D-048 déployé le 2026-11-15, db7709c) | 05 | 03 | Instance de shift, responsable, équipe, affectations, passation, événements, clôture validée, rapport |
| 9 | Interventions Neemba (lot N, D-049 déployé le 2026-11-16, b2d81d8) | 10, 11 | 11 | Déclaration de panne, notification, demande d'intervention, suivi, rapport, pièces, validation de remise en service, calcul d'indisponibilité ; heures présence / productives / arrêt / facturables |
| 10 | Registre des tickets CBG (lot T, D-050 déployé le 2026-11-16, 6b55549) | 14 | 07 | Registre, tickets manquants et orphelins, contrôles immatriculation / date / poids, litiges, réconciliation journalière, export |
| 11 | Chauffeurs habilités (lot C, D-051 déployé le 2026-11-16, 2d5c3cb) | 09, 06 | 05 | Permis, qualifications, habilitations, alertes d'expiration ; contrainte serveur au dispatch |
| 12 | Pneumatiques (lot P, D-052 déployé le 2026-11-16, 165d2ea) | 12 | 11 | Cycle de vie individuel par fonctions serveur, politiques d'accès, coût par km (après lot K) |
| 13 | Achats et fournisseurs (lot A, D-053 déployé le 2026-11-17, 7f11af4) | 15, 16 | 11 | Demande, validation, commande, réception vers stock, facture, avoir |
| 14 | GED et stockage de fichiers (lot D) | 23, 08, 14 | 06 | Bucket privé, table documentaire polymorphe, politiques par module et site, versions ; pièces jointes des modules |
| 15 | HSE (lot H, D-054 déployé le 2026-11-17, 04140d7) | 22 | 15 | Contrôle avant départ lié au dispatch, incidents (écran corrigé), actions correctives |
| 16 | Paiements et contrôle a posteriori (lot F, D-055 déployé le 2026-11-17, 48d2cf0) | 20 | 12 | Paiements exécutés, pièces, validation séparée ; source de données à fournir par le propriétaire |

### Phase 1 (transverse, menée au fil des lots) et phases 5 à 6 (P2-P3)

| # | Lot | Modules | Contenu |
|---|---|---|---|
| 17 | Centre de notifications et boîte de validations (lots T3, W) (D-056 déployé le 2026-11-17, debf876) | 24, 01 | Une table de notifications avec politique par destinataire, générée par les fonctions serveur ; boîte « Mes validations » agrégeant les files existantes |
| 18 | Composants communs | tous | DataTable, filtres, exports, dialogues de décision, historique, au fil des écrans repris (pas de refonte globale) |
| 19 | Command Center et KPI de référence (D-057 déployé le 2026-11-17, 9cf47cf) | 01, 21 | Vues SQL de référence avec source, période, fraîcheur ; dashboards par domaine |
| 20 | Reporting (D-058 déployé le 2026-11-18, f59a4b0) | 21 | Rapports journaliers, de shift, mensuels, partenaires ; exports |
| 21 | Moyens généraux (lot G) (D-060 déployé le 2026-11-18, f79e708) | 18 | Patrimoine, affectations, inventaires |
| 22 | Portails partenaires | 25 | Identité partenaire, cloisonnement strict, dépôt documentaire |
| 23 | Intelligence (P3) | 26 | Prévisions et recherche avancée sur données réelles suffisantes |

### Phase 7 à 9 : industrialisation

Scénarios obligatoires du mandat (dépôt fermé, odomètre manquant, ticket en doublon, écart carburant, double soumission, échec de synchronisation...) couverts par pgTAP et E2E au fil des lots ; test de restauration de sauvegarde ; guides (administrateur, terrain, carburant, financier, déploiement, restauration) ; notes de version par déploiement.

## 3. Blocages externes (intervention du propriétaire)

| Blocage | Effet | Contournement |
|---|---|---|
| GitHub Actions bloqué (facturation) | Aucune CI distante | CI locale `npm run ci:locale`, rapport joint à chaque PR (D-015) |
| Contrats CBG et Neemba réels, tarifs | Facturation et contrôles sans paramètres réels | Paramétrage complet, aucune valeur inventée |
| Fiche société (RCCM, NIF, adresse, signataire) | Documents imprimés incomplets | Champs affichés vides |
| Source des paiements exécutés | Lot F sans données | Modèle prêt, saisie manuelle |
| SMTP, sauvegarde hors serveur | Pas d'e-mail, sauvegarde locale au VPS seulement | Notifications internes ; sauvegarde quotidienne locale |
| Purge des données de démonstration | Données fictives visibles en production (bandeau) | `deploy/vps/demo/demo.sh purger`, sur autorisation explicite du propriétaire |
| Recette métier (PV) | Aucune fonctionnalité au statut VALIDÉ | Scénarios préparés, à rejouer avec les acteurs |

## 4. Règles de conduite

- Une donnée manquante reste « sans données » ; aucune valeur par défaut fictive (CLAUDE.md, règle 1).
- Toute écriture sensible passe par une fonction serveur ; une correction est un nouvel événement, jamais une réécriture.
- Opérations nécessitant l'accord explicite du propriétaire : migration destructive, suppression de données, purge de la démonstration, opération financière réelle, activation d'une intégration externe.
- Développé, testé, fusionné, déployé et validé sont des états distincts, chacun avec sa preuve.

## 5. Journal d'exécution

| Date | Lot | Résultat |
|---|---|---|
| 2026-11-15 | Phase 0 | Reprise, audit des écrans hérités, matrice de couverture, ce plan |
| 2026-11-15 | 1. Registre carburant (D-041) | PR #51 fusionnée ; déployé (8144424) : sauvegarde, migration `20261115090000`, 25 fichiers pgTAP OK sur la base du serveur, release front (précédente feda997) |
| 2026-11-15 | 2. Assainissement (D-042) | PR #54 fusionnée ; déployé (94ce255) : 26 fichiers pgTAP OK sur la base du serveur |
| 2026-11-15 | 3. Relevés kilométriques (D-043) | PR #55 fusionnée ; déployé (6e88e61) : 27 fichiers pgTAP OK sur la base du serveur |
| 2026-11-15 | 4. Registre des stocks (D-044) | PR #56 fusionnée ; déployé (7abf1b6) : 28 fichiers pgTAP OK sur la base du serveur |
| 2026-11-15 | 5. MFA côté client (D-045) | PR #57 fusionnée ; déployé (d34b10c), aucune migration |
| 2026-11-15 | 6. Périmètre étendu (D-046) | PR #58 fusionnée ; déployé (c1f4bfe) : 29 fichiers pgTAP OK sur la base du serveur |
| 2026-11-15 | 7. Infrastructures de site (D-047) | PR #59 fusionnée ; déployé (d11cf3c) : 30 fichiers pgTAP OK sur la base du serveur |
| 2026-11-16 | 8. Postes de travail (D-048) | PR #60 fusionnée ; déployé (db7709c) : 31 fichiers pgTAP OK sur la base du serveur |
| 2026-11-16 | 9. Interventions Neemba (D-049) | PR #61 fusionnée ; déployé (b2d81d8) : 32 fichiers pgTAP OK sur la base du serveur |
| 2026-11-16 | 10. Relevés CBG (D-050) | PR #62 fusionnée ; déployé (6b55549) : 33 fichiers pgTAP OK sur la base du serveur |
| 2026-11-16 | 11. Habilitations chauffeurs (D-051) | PR #63 fusionnée ; déployé (2d5c3cb) : 34 fichiers pgTAP OK sur la base du serveur |
| 2026-11-16 | 12. Pneumatiques (D-052) | PR #64 fusionnée ; déployé (165d2ea) : 35 fichiers pgTAP OK sur la base du serveur |
| 2026-11-17 | 13. Circuit achat (D-053) | PR #65 fusionnée ; déployé (7f11af4) : 36 fichiers pgTAP OK sur la base du serveur |
| 2026-11-17 | 14. GED et stockage (lot D) | Reporté : le service Storage n'est pas dans la pile de production (D-016) et `/storage/*` est bloqué au Caddy partagé ; activation soumise à la validation du propriétaire |
| 2026-11-17 | 15. HSE (D-054) | PR #66 fusionnée ; déployé (04140d7) : 37 fichiers pgTAP OK sur la base du serveur |
| 2026-11-17 | 16. Paiements fournisseurs (D-055) | PR #67 fusionnée ; déployé (48d2cf0) : 38 fichiers pgTAP OK sur la base du serveur |
| 2026-11-17 | 17. Mes validations et notifications (D-056) | PR #68 fusionnée ; déployé (debf876) : 39 fichiers pgTAP OK sur la base du serveur |
| 2026-11-17 | Organisation multi-agents | Six agents en worktrees isolés : lots 20 (reporting, coûts), 15b (fournisseurs), 21 (moyens généraux), 18 (écrans hérités à corriger), 08 (flotte), guides de la phase 8 ; intégration, CI complète, fusion et déploiement par l'intégrateur, lot par lot |
| 2026-11-17 | 19. Centre de pilotage (D-057) | PR #70 fusionnée ; déployé (9cf47cf) : 40 fichiers pgTAP OK sur la base du serveur |
| 2026-11-17 | Phase 8 : guides | PR #71 fusionnée : 11 guides dans `docs/guides/` (agent documentation), avec leurs limites connues |
| 2026-11-18 | Coupure réseau | Cinq agents interrompus (API injoignable), relancés avec leur contexte ; aucun travail perdu |
| 2026-11-18 | 21. Moyens généraux (D-060) | PR #72 fusionnée ; déployé (f79e708) : 41 fichiers pgTAP OK sur la base du serveur |
| 2026-11-18 | Flotte, module 08 (D-062) | PR #73 fusionnée ; déployé (24dd140) : 42 fichiers pgTAP OK sur la base du serveur |
| 2026-11-18 | 15b. Fournisseurs (D-059) | PR #74 fusionnée ; déployé (eca55e3) : 43 fichiers pgTAP OK sur la base du serveur, migration `20261118120000` vérifiée appliquée |
| 2026-11-18 | 20. Reporting et coûts (D-058) | PR #75 fusionnée ; déployé (f59a4b0) : 44 fichiers pgTAP OK sur la base du serveur |
| 2026-11-18 | 18. Écrans hérités corrigés (D-061) | PR #76 fusionnée ; déployé (5ef4ab6) : 45 fichiers pgTAP OK sur la base du serveur ; aucune ligne À CORRIGER dans la matrice ; typecheck 37 -> 29, lint 115 -> 68 |
| 2026-11-15 | Phase 7 : test de restauration | Sauvegarde restaurée dans un conteneur jetable, comptages identiques à la production ; script `deploy/vps/tester-restauration.sh`, guide mis à jour |
| 2026-11-18 | Deuxième vague d'agents | Six agents : planification avancée (D-063), organisation et délégations (D-064), clauses, budgets et export comptable (D-065), dispatch et voyages (D-066), stocks avancés et pneus (D-067), centre des décisions et HSE (D-068) |
| 2026-11-15 | Mandat V2 (D-069) et erratum des dates (D-070) | Bloc 1 et décisions permanentes intégrés à `CLAUDE.md` ; mandat archivé sous `docs/specs/` ; ordre retenu : revue a posteriori D-041 à D-062, puis intégration de la deuxième vague branche par branche, chacune après revue indépendante |
| 2026-11-16 | Restauration avec conservation des droits (D-073) | Constat : une restauration simple rouvrait les fonctions internes à `anon` et `authenticated` (289 exécutables par `anon` contre 65 en production) ; nouveau `deploy/vps/restaurer.sh` (droits par défaut neutralisés puis rétablis), `tester-restauration.sh` compare aussi droits et empreintes : 19 contrôles identiques, 0 erreur `pg_restore` ; guide corrigé par erratum daté |
| 2026-11-16 | Erreurs TypeScript à 0 | Les 29 dernières erreurs étaient toutes dans un bloc mort de `HR/EmployeesView.tsx` (ancienne fiche Bolt, `{false && ...}`) : bloc, imports et état inutilisés retirés ; cliquet `TSC_BASELINE=0`, `LINT_WARN_BASELINE=65` |
| 2026-11-16 | Revue a posteriori D-041 à D-062 corrigée (D-072) | Quatre revues indépendantes, contre-revue puis seconde revue des correctifs ; migrations `20261120100000` à `20261120104000`, tests 52 à 56 ; PR #81 fusionnée ; déployé (16f149e) : 50 fichiers pgTAP OK sur la base du serveur, restauration de la sauvegarde post-déploiement identique à la production. Suite : deuxième vague (D-063, D-066, puis D-064, D-065, D-067, D-068), une branche à la fois, renumérotée au-dessus de `20261120104000` |
| 2026-11-16 | Tables sans politique (D-071) | 38 tables archivées dans `archive_bolt`, 9 dotées d'une politique, `api_key` IoT masquée ; deux revues indépendantes ; PR #83 ; déployé (833e253), restauration post-déploiement identique |
| 2026-11-16 | Deuxième vague, D-063 planification avancée | Intégration renumérotée `20261121090000`, rebasée sur D-072 ; revue (1 majeure, 9 mineures) puis contre-revue « fusionnable » ; PR #84 ; déployé (bbf795a), test 46 (75 assertions) vert sur le serveur |
| 2026-11-16 | Purge de la démonstration (D-074) | Purge par les clés étrangères, aperçu et confirmation chiffrée ; deux revues indépendantes ; testée sur copie restaurée ; PR #85 ; déployée (75d94bf), aperçu de production : 58 lignes rattachées, 0 blocage ; purge non exécutée (arrêt propriétaire) |
| 2026-11-16 | Périmètre site des lectures et affectations (D-075) | Neuf tables de la chaîne lisibles hors site et dispatch acceptant les ressources d'un autre site (constat en production et revue de D-066) ; revue puis contre-revue ; PR #87 ; déployé (4eb12e6), test 58 (26) vert sur le serveur, restauration identique |
| 2026-11-16 | Deuxième vague, D-066 dispatch, voyages, infractions | Renumérotée `20261121100000` ; revue (1 majeure corrigée par D-075, 7 mineures) puis contre-revue « fusionnable » ; PR #88 ; déployé (3dc77d4), test 49 (87) vert sur le serveur, restauration identique |
| 2026-11-16 | Deuxième vague, D-065 clauses, budgets, export, évaluation Neemba | Renumérotée `20261121120000` ; revue (3 majeures), contre-revue (R1 introduit), vérification ciblée (R4) ; `creer_avoir` plafonné ; PR #90 ; déployé (3bbfded), test 48 (111) vert sur le serveur, restauration identique |
| 2026-11-16 | Purge de la démonstration (D-076) | Ordre du propriétaire ; aperçu puis purge confirmée (58 rattachées) ; sauvegarde avant purge ; 3 comptes conservés ; 55 fichiers pgTAP verts. Bascule : dès la première saisie réelle, déploiement en production sur demande |
| 2026-11-16 | Erreur de chargement après déploiement | Signalée par le propriétaire (« Failed to fetch dynamically imported module », onglet resté sur la release 5ef4ab6). Correctif immédiat : fichiers des releases précédentes copiés dans la release servie (106 -> 3 550 fichiers, sans écraser) ; durable : copie à chaque déploiement et rechargement unique de la page par l'application sur `vite:preloadError` (tests unitaires) |
| 2026-11-17 | Fermeture de la chaîne J1 (D-086) | Branche `lot-j1/fermeture-chaine`, migration `20261121205000` : un voyage dans une seule réconciliation (garde serveur, tous contrats), lecture bornée au site de `reconciliation_lignes`, `iot_fuel_readings`, `invoice_items` ; cache `quantity_in_stock` illisible par les comptes. pgTAP 70. Développé et testé ; non fusionné, revue indépendante requise. |
| 2026-11-18 | 15b (historique d'intégration) | Agent : branche `lot-15b/fournisseurs` ; pgTAP 42 (42 assertions), 10 unitaires, 2 E2E ; intégration `lot-15b/fournisseurs-integration` ; migration antérieure en horodatage à D-060 et D-062, sans dépendance (le script serveur applique toute version non enregistrée) ; nom du conteneur de rejeu rendu unique |
| 2026-11-16 | 23. Pièces justificatives (D-083) | Branche `lot-23/pieces-jointes` (non fusionnée, non déployée) : service storage, route Caddy, migration `20261121200000`, composant `ui/PiecesJointes`, sauvegarde et restauration des fichiers ; pgTAP 64 (49), 6 unitaires, 3 E2E, intégration contre storage-api v1.89.12 (21 contrôles). Revue indépendante requise (RLS, SECURITY DEFINER, migration) ; déploiement sur accord du propriétaire (production avec données réelles) |
| 2026-11-16 | D-064 organisation et delegations | Contre-revue V4 (cloture de poste relevant de trips) ; PR #97 ; deploye (a909074) ; D-080 (mise en production au fil de l'eau) consignee |
| 2026-11-16 | Menu carburant | Demande du proprietaire (libelles et parcours en six etapes) ; PR #98 ; deploye (64e0961) |
| 2026-11-16 | D-068 centre des decisions et HSE | Revue, correctifs, contre-revue (contributeurs d'un plan, droit RH pour le nom d'un employe) ; PR #99 ; deploye (2ad3c29) |
| 2026-11-16 | D-078 defauts bloquants J1 | Deux revues, deux contre-revues (decision facturable perimee, garde de pesee differee, chevauchement de sites) ; separation D-064 conservee a l'integration ; PR #100 ; deploye (8dec42c) |
| 2026-11-16 | D-079 referentiels, comptes, contrats | Revue et deux contre-revues (avenant retroactif, grille figee, activation journalisee dans la meme transaction) ; PR #101 ; deploye (58ad8db) avec la fonction Edge admin-utilisateurs |
| 2026-11-16 | Fenetres de saisie | Demande du proprietaire (boutons hors de l'ecran) : composant commun `ui/Fenetre`, toutes les fenetres migrees, test `e2e/fenetres.spec.ts` ; PR #102 ; deploye (33ab8ef) |
| 2026-11-17 | Outil de rejeu sans faux vert | Constat d'un relecteur ; PR #103 (outil de test, pas de deploiement) |
| 2026-11-17 | D-081 pesee CBG a deux sources | Demande du proprietaire ; revue (4 majeures) puis contre-revue « fusionnable » ; PR #104 ; deploye (3ff151d). D-085 : revues independantes suspendues a la demande du proprietaire |
| 2026-11-17 | D-090 pages standard (socle et pilote) | Demande du proprietaire (details et actions introuvables, fenetres) : routeur par adresse, `PageListe`, `PageDetail`, `PageFormulaire`, `PageAction`, `Historique` ; Sites, Vehicules et Chauffeurs convertis ; guide `docs/guides/guide-pages-standard.md` ; branche `lot-ui/pages-detail-socle` (developpe, teste ; ni fusionne ni deploye) |
| 2026-11-17 | D-090 complement J1 | Planification (registre, fiche d'objectif et de cloture), Postes de travail, Dossier contractuel (versions, tarifs, avenants, clauses), Reconciliation, Factures et avoirs, Recouvrement convertis : listes, fiches (relations reelles, historique depuis les journaux), saisies et actions motivees en pleine page, fenetres et window.prompt retires ; ecritures inchangees, aucune migration ; ecarts : pieces jointes hors D-083 pour ces objets, pas de journal propre des reconciliations ni des sites, Engagements et Paiements fournisseurs non convertis ; branche `lot-ui/pages-j1` (developpe, teste ; ni fusionne ni deploye) |
| 2026-11-17 | D-091 pneus, cycle de vie (serveur) | Specification « Tire Management System » du proprietaire : migration `20261121230000`, pgTAP 72 (117 assertions), docs `SIGTB_TIRES_*` ; branche `lot-12/pneus-cycle-de-vie` poussee, sans PR ; ecran au lot suivant ; configurations, seuils et criteres de rechapage a fournir |
| 2026-11-17 | D-090 complement J2 | Neemba (factures du loueur et controle, lettre de notification en page ; immobilisations ; interventions du loueur), Carburant (distributions, livraisons et factures CBG, stockages, receptions, transferts, inventaires, mouvements), Achats (bons et receptions), Stocks (articles, depots, mouvements, reservations), Fournisseurs et consultations, Maintenance (ordres, preventif), Couts, Budgets, Paiements fournisseurs et remise du rapport de performance (Engagements) convertis : listes, fiches, saisies et actions motivees en pleine page ; fenetres, superpositions et window.prompt retires (FenetresImmobilisation, FicheFournisseur, ConsultationsFournisseurs, ReservationsStock supprimes) ; ecritures par les fonctions serveur existantes, aucune migration ; ecarts : ecriture directe sous RLS conservee pour articles, depots, stockages carburant, ordres de travail et preventif (aucune fonction serveur), pas de journal pour ces objets ni pour factures du loueur, paiements, couts et budgets (historique depuis les horodatages), pieces jointes hors D-083 sauf livraisons CBG, aucune modification possible d'une facture du loueur, d'un plein, d'un cout ou d'un paiement, pointages engins sans ecran propre (fiches terrain) ; E2E adaptees non rejouees (D-093) ; branche `lot-ui/pages-j2` (developpe ; ni fusionne ni deploye) |
| 2026-11-17 | D-091 pneus, ecrans (socle D-090) | Ecran Pneus remplace : dix espaces (tableau de bord cliquable, registre avec douchette, montage et schema des positions par engin, inspections, maintenance pneumatique avec separation des taches, stocks et mouvements, anomalies et propositions d'immobilisation, performance, couts, parametrage des configurations, seuils et criteres) ; fiche pneu en 12 onglets ; 15 actions et 5 saisies en pleine page sur les fonctions serveur D-091 ; pieces jointes `pneu`, `pneu_inspection`, `pneu_intervention` ; aucune migration ; ecarts : E2E `e2e/pneus.spec.ts` non adaptees ni rejouees (D-093), budget pneus sans enveloppe (renvoi Finance), reglages `pneu_*` de l'ancien ecran non repris ; branche `lot-12/pneus-ecrans` (developpe ; ni fusionne ni deploye) |
