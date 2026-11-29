# SIGTB : audit de la complexité (phase 1 du mandat de simplification)

Mandat du propriétaire reçu le 2026-11-29 (« le client trouve SIGTB trop complexe »).
Ce document est le diagnostic de la phase 1 : il ne modifie aucun écran. Il fixe la
situation de référence qui servira à mesurer la simplification (section 12 du mandat).

- Date de l'audit : 2026-11-29 (`date -u`).
- Code audité : `origin/main` au commit `28c5981`, fusionné dans la branche
  `simplification/audit`. Main a avancé deux fois pendant l'audit (`88bed97`,
  puis `29c12e4`, puis `28c5981` avec les lots D-241, D-243 et D-244) : tout a
  été mesuré de nouveau à chaque fois, et les chiffres de ce document sont
  ceux du dernier état. L'écart est signalé quand il compte.
- Aucune donnée de production n'a été lue ni modifiée. Aucun écran applicatif
  n'a été modifié : la branche n'ajoute que ce document, des scripts de mesure,
  leurs résultats et une spec Playwright ignorée par la suite habituelle.

## Niveaux de preuve

Chaque constat porte l'un de ces trois niveaux, jamais un autre.

| Niveau | Ce que cela veut dire |
| --- | --- |
| **Mesuré (exécuté)** | Le front réel a été construit et exécuté dans un navigateur (Playwright), avec l'API simulée du dépôt (`e2e/api-simulee.ts`). Les clics, champs saisis, changements d'écran, tailles et débordements sont comptés dans la page. Ou bien la donnée a été lue dans une base où les 197 migrations ont été rejouées. |
| **Compté dans le code (statique)** | Un script lit le code (arbre syntaxique TypeScript, catalogue des routes) et compte. Rien n'est exécuté à l'écran. |
| **Hypothèse à valider avec le client** | Lecture du code ou raisonnement, sans preuve d'usage. À confirmer en observant les utilisateurs. |

Limites de cette phase, à garder en tête en lisant les chiffres :

- L'API est simulée : les refus du serveur, les droits par ligne (RLS), la porte
  de licence et les temps de réponse réels ne sont pas exercés.
- Aucun utilisateur n'a été observé. Les temps de saisie, les erreurs, les
  abandons et les demandes d'assistance ne sont pas mesurés (voir 1.1).
- Un parcours mesuré compte les gestes du chemin le plus court trouvé par
  l'auditeur. Un utilisateur qui hésite en fait davantage.
- L'application Android n'a pas été exécutée : elle est décrite par lecture du
  code (section 6.2).

Tous les tableaux de chiffres de ce document sont écrits par
`docs/simplification/donnees/scripts/generer-tableaux.mjs` à partir des fichiers
JSON de `docs/simplification/donnees/` : aucun n'est recopié à la main. La
section 8 dit comment tout rejouer.

---

## 1. Synthèse

### 1.1 Situation de référence chiffrée (section 12 du mandat)

<!-- debut:reference -->
| Indicateur | Valeur de référence | Nature de la preuve | Fichier |
| --- | --- | --- | --- |
| Entrées de menu visibles, par rôle | admin 74 ; director 71 ; operations_manager 53 ; fleet_manager 53 ; maintenance_chief 18 ; logistician 60 ; accountant 63 ; driver 39 ; contract_manager 71 | mesuré (exécuté), égal au compte statique | mesure-menu-par-role.json |
| Hauteur de la liste du menu, en zones visibles (1440 x 900, sections dépliées à l'arrivée) | admin x 4,6 ; director x 4,3 ; operations_manager x 3,4 ; fleet_manager x 3,4 ; maintenance_chief x 1,3 ; logistician x 3,7 ; accountant x 3,9 ; driver x 2,5 ; contract_manager x 4,3 | mesuré (exécuté) | mesure-menu-par-role.json |
| Espace de Mon travail affiché à l'arrivée, par rôle | admin : Production (9 tuile(s)) ; director : Production (9 tuile(s)) ; operations_manager : Production (9 tuile(s)) ; fleet_manager : Production (9 tuile(s)) ; maintenance_chief : Magasin (1 tuile(s)) ; logistician : Production (9 tuile(s)) ; accountant : Production (5 tuile(s)) ; driver : Production (5 tuile(s)) ; contract_manager : Production (9 tuile(s)) | mesuré (exécuté) | mesure-menu-par-role.json |
| Sections et entrées du menu ; adresses déclarées | 11 sections, 74 entrées ; 104 adresses | compté dans le code | menu-par-role.json |
| Menu en tiroir sur téléphone (compte admin) | 88 cibles, liste haute de 4,4 écrans | mesuré (exécuté) | mesure-ecrans-mobile.json |
| Parcours 1a : Responsable d'exploitation (menu, recommandation acceptée, 1440 x 900) | 5 clic(s), 0 champ(s) saisi(s), 0 liste(s), 0 fichier(s), 0 touche(s), 4 changement(s) d'écran : 5 geste(s) | mesuré (exécuté) | mesure-parcours.json |
| Parcours 1b : Responsable d'exploitation (menu, camion choisi à la main, 1440 x 900) | 6 clic(s), 1 champ(s) saisi(s), 1 liste(s), 0 fichier(s), 0 touche(s), 6 changement(s) d'écran : 8 geste(s) | mesuré (exécuté) | mesure-parcours.json |
| Parcours 1c : Responsable d'exploitation (depuis Mon travail (tuiles et actions rapides seulement), 1440 x 900) | arrêt après 0 clic(s), 0 champ(s) saisi(s), 0 liste(s), 0 fichier(s), 0 touche(s), 0 changement(s) d'écran : 0 geste(s). Aucune tuile ni action rapide de Mon travail ne mène à l'affectation d'un camion (Dispatch) : le menu reste obligatoire. | mesuré (exécuté) | mesure-parcours.json |
| Parcours 2a : Agent de terrain (menu, sur téléphone, 375 x 812) | 11 clic(s), 1 champ(s) saisi(s), 0 liste(s), 1 fichier(s), 0 touche(s), 8 changement(s) d'écran : 13 geste(s) | mesuré (exécuté) | mesure-parcours.json |
| Parcours 2b : Agent de terrain (depuis Mon travail (tuile Rotations en cours), sur téléphone, 375 x 812) | 10 clic(s), 1 champ(s) saisi(s), 0 liste(s), 1 fichier(s), 0 touche(s), 8 changement(s) d'écran : 12 geste(s) | mesuré (exécuté) | mesure-parcours.json |
| Parcours 3a : Chef de parc (menu, 1440 x 900) | 3 clic(s), 0 champ(s) saisi(s), 1 liste(s), 0 fichier(s), 0 touche(s), 3 changement(s) d'écran : 4 geste(s) | mesuré (exécuté) | mesure-parcours.json |
| Parcours 3b : Chef de parc (depuis Mon travail (espace Maintenance), 1440 x 900) | arrêt après 2 clic(s), 0 champ(s) saisi(s), 0 liste(s), 0 fichier(s), 0 touche(s), 3 changement(s) d'écran : 2 geste(s). Aucune tuile de Mon travail ne montre les véhicules disponibles : le menu (Flotte, Véhicules et engins) reste obligatoire. | mesuré (exécuté) | mesure-parcours.json |
| Parcours 4a : Responsable carburant (menu, 1440 x 900) | 12 clic(s), 11 champ(s) saisi(s), 4 liste(s), 0 fichier(s), 0 touche(s), 8 changement(s) d'écran : 27 geste(s) | mesuré (exécuté) | mesure-parcours.json |
| Parcours 4b : Responsable carburant (depuis Mon travail (espace Carburant), 1440 x 900) | arrêt après 5 clic(s), 3 champ(s) saisi(s), 2 liste(s), 0 fichier(s), 0 touche(s), 4 changement(s) d'écran : 10 geste(s). Aucune tuile de l'espace Carburant n'ouvre le stock des cuves (liste) : les tuiles ouvrent des saisies ; le menu reste obligatoire pour consulter le stock. | mesuré (exécuté) | mesure-parcours.json |
| Parcours 4c : Responsable carburant (depuis Mon travail, saisie sur le terrain (D-241), sur téléphone, 375 x 812) | 3 clic(s), 2 champ(s) saisi(s), 2 liste(s), 0 fichier(s), 0 touche(s), 2 changement(s) d'écran : 7 geste(s) | mesuré (exécuté) | mesure-parcours.json |
| Parcours 5a : Responsable financier (menu, 1440 x 900) | 7 clic(s), 0 champ(s) saisi(s), 0 liste(s), 0 fichier(s), 0 touche(s), 6 changement(s) d'écran : 7 geste(s) | mesuré (exécuté) | mesure-parcours.json |
| Parcours 5b : Responsable financier (depuis Mon travail (tuiles et actions rapides seulement), 1440 x 900) | arrêt après 0 clic(s), 0 champ(s) saisi(s), 0 liste(s), 0 fichier(s), 0 touche(s), 0 changement(s) d'écran : 0 geste(s). Mon travail du rôle accountant ne mène qu'à 1 des 3 écrans du parcours (/finance/rapprochements) : aucun espace Finance, le menu reste obligatoire. | mesuré (exécuté) | mesure-parcours.json |
| Parcours N : Notifications (rôle sans droit de lecture des rapports (chauffeur), 1440 x 900) | arrêt après 1 clic(s), 0 champ(s) saisi(s), 0 liste(s), 0 fichier(s), 0 touche(s), 1 changement(s) d'écran : 1 geste(s). La cloche, affichée à tous les rôles, ouvre la page « Accès non autorisé » pour ce rôle (le Centre des décisions exige la lecture du module reports). | mesuré (exécuté) | mesure-parcours.json |
| Parcours R : Raccourci (chercher un camion par son immatriculation et l'ouvrir, 1440 x 900) | arrêt après 0 clic(s), 1 champ(s) saisi(s), 0 liste(s), 0 fichier(s), 2 touche(s), 1 changement(s) d'écran : 3 geste(s). La recherche ouvre la liste du module (/flotte/engins), pas la fiche du camion trouvé : il faut le rechercher une seconde fois dans la liste. | mesuré (exécuté) | mesure-parcours.json |
| Champs à l'ouverture (dont marqués obligatoires, dont préremplis), formulaires clés | Nouveau voyage 8 (3, 1) ; Affectation modifiée (Dispatch) 4 (1, 3) ; Étape du voyage (arrivée au chargement) 2 (1, 1) ; Livraison de carburant CBG 7 (6, 1) ; Déclarer un problème 4 (3, 1) ; Coût 11 (4, 1) ; Facture Neemba 13 (7, 1) | mesuré (exécuté) | mesure-formulaires.json |
| Champs préremplis à l'ouverture, 25 formulaires rendus | 30 sur 292 (10 %) | mesuré (exécuté) | mesure-formulaires.json |
| Cases à recopier du papier à l'écran pour une feuille pleine (colonnes x lignes + relevés) | FR 10 x 3 + 0 = 30 ; FP 8 x 5 + 0 = 40 ; FC 6 x 14 + 2 = 86 ; FCBG 9 x 16 + 3 = 147 ; FKM 4 x 8 + 0 = 32 ; FCL 13 ; FIMM 8 | lu dans la base rejouée | gabarits-fiches.json |
| Cibles tactiles sous 44 px, 28 écrans quotidiens (375 x 812) | 529 sur 610 (87 %), dont 293 sous 40 px et 207 sous 24 px | mesuré (exécuté) | mesure-ecrans-mobile.json |
| Écrans avec une zone à défilement horizontal ; hauteur maximale d'un écran | 8 sur 28 ; 9,8 écrans (Tableau de bord) | mesuré (exécuté) | mesure-ecrans-mobile.json |
| Distance de l'action principale au haut de la page (téléphone) | Dispatch : premier bouton Accepter une affectation à 2,8 écran(s) ; Voyage (fiche) : bloc Étape suivante à 1,3 écran(s) | mesuré (exécuté) | mesure-ecrans-mobile.json |
| États d'un voyage ; états d'une fiche ; onglets de la fiche voyage | 18 ; 16 ; 14 | compté dans le code | structure-ecrans.json |
| Chaînes affichées citant un nom de table, de vue ou de fonction ; un renvoi à une décision interne ; un code de fiche | 182 ; 99 ; 94 (sur 10081 chaînes) | compté dans le code | vocabulaire.json |
| Temps moyen de saisie, erreurs de saisie, opérations abandonnées, demandes d'assistance, temps de formation, taux d'utilisation, taux de réussite | non mesuré : aucune mesure d'usage dans l'application, aucune observation d'utilisateur dans cette phase | à instrumenter, hypothèse à valider avec le client | - |
<!-- fin:reference -->

Lecture rapide :

- **Menu.** 74 entrées en 11 sections. Un chauffeur, qui n'a que des droits de
  lecture, en voit 39. Un responsable d'exploitation en voit 53, un comptable
  63. Toutes les sections sont dépliées à l'arrivée : la liste fait plus de trois
  fois la hauteur de sa zone visible pour sept rôles sur neuf.
- **Affecter un camion** en acceptant la recommandation demande peu de gestes
  (parcours 1a). Choisir soi-même le camion ajoute un motif obligatoire
  (parcours 1b).
- **Enregistrer un chargement** sur téléphone demande une douzaine de gestes et
  huit changements d'écran (parcours 2a et 2b) : trois étapes distinctes, chacune
  sur sa page, puis un onglet à aller chercher pour le justificatif.
- **Carburant** : une réception, une distribution d'une seule ligne et la
  consultation du stock demandent 27 gestes (parcours 4a), sans compter la
  validation par une deuxième personne ni la mise en cuve. La saisie directe
  sur téléphone ajoutée le jour même de l'audit (D-241) fait la mise en cuve en
  7 gestes (parcours 4c) ; la distribution aux engins reste par fiche.
- **Téléphone.** Près de neuf cibles tactiles sur dix sont sous 44 px sur les
  écrans quotidiens ; les grilles de saisie des fiches défilent horizontalement.

### 1.2 Causes de la complexité (catégories A à E de la section 3 du mandat)

Statut : **C** = confirmée (preuve citée), **H** = hypothèse à valider avec le
client. Une ligne peut être confirmée sur le fait et rester une hypothèse sur
la gêne ressentie : c'est alors dit.

#### A. Navigation

| Problème recherché | Statut | Constat et preuve |
| --- | --- | --- |
| Trop de menus | C | 74 entrées, 11 sections (compté dans le code, `src/routes/catalogue.ts`). Entre 18 et 74 entrées visibles selon le rôle, 39 pour le rôle en lecture seule (mesuré, tableau 2.3). Le menu grossit : 72 entrées au commit `88bed97` (première mesure, conservée dans le commit `2980801` de cette branche), 73 à `29c12e4` (« Carte des événements »), 74 à `28c5981` (« Prévisions et optimisation »), le même jour. |
| Trop de sous-menus | C | Le menu n'a que deux niveaux, mais les écrans en ajoutent un troisième : 8 sous-pages dans le Dispatch (`src/components/Dispatch/pagesDispatch.ts:10`), 5 « espaces » lettrés de A à E dans la Pesée CBG (`src/components/Fiches/TicketsCbgView.tsx:33`), 14 onglets dans la fiche d'un voyage (`src/components/Operations/DetailVoyage.tsx:197`), 9 pages derrière « Paramètres » (`src/routes/catalogue.ts`, entrées `admin-*`). |
| Modules difficiles à identifier | C sur les libellés, H sur la gêne | Quatre « centres » : « Centre de pilotage », « Centre des décisions » (menu), « Centre de Contrôle Opérationnel » (titre du tableau de bord, `src/components/Dashboard/DashboardView.tsx:318`), « Centre de contrôle » (sous-titre du Dispatch, `src/components/Dispatch/DispatchView.tsx:421`). Libellés d'ingénieur au menu : « Jumeau numérique », « Intelligence flotte », « Cycles et files d'attente », « Géorepérage », « Publisher Center ». |
| Fonctions similaires dispersées | C | Voir 2.4 : les anomalies sont à cinq endroits, les validations et contrôles à cinq, la réception de carburant à deux, le suivi financier d'un mois à trois écrans de deux sections. Trois écrans se présentent comme l'accueil : Mon travail, Tableau de bord (13 vues par métier, `src/components/Dashboard/tableauRole.ts:184`), Centre de pilotage. |
| Trop de clics | C pour le chargement et le carburant, non confirmé pour l'affectation | Mesuré, section 5. L'affectation par recommandation est courte (2 clics depuis l'accueil). Le chargement (6 clics et 6 changements d'écran pour trois étapes) et le carburant (27 gestes) sont longs. |
| Absence de raccourcis | C en partie | Des raccourcis existent : Mon travail (6 espaces, 38 tuiles), 8 actions rapides, recherche Ctrl K, deux pastilles dans la barre du haut. Mais ils ne couvrent ni l'affectation, ni la finance, ni la consultation du stock ou des véhicules (parcours 1c, 3b, 4b, 5b : mesurés). La recherche ouvre la liste du module, pas l'objet trouvé (parcours R, mesuré). |

#### B. Opérations

| Problème recherché | Statut | Constat et preuve |
| --- | --- | --- |
| Trop d'étapes pour une opération | C | Un chargement = trois étapes du voyage (`src/components/Trips/cycle.ts:49` : affecté, au chargement, en chargement, chargé), chacune sur une page d'action. Une distribution de carburant ou une immobilisation = imprimer une fiche, la faire remplir, la recopier à l'écran, la faire valider par une autre personne : la saisie directe a été retirée (`src/components/Fuel/PleinsView.tsx:47`, `src/components/Maintenance/ImmobilisationsView.tsx:82`, `src/components/Fuel/StocksCarburantView.tsx:38`). Le lot D-241, fusionné le jour de l'audit, la rétablit sur téléphone pour la mise en cuve, l'inventaire, le transfert, les mouvements de magasin et les pneus (`src/components/Terrain/TerrainView.tsx`) ; le plein d'un engin, l'immobilisation et le pointage restent par fiche. |
| Saisie répétée des mêmes informations | C dans le code, H sur la pratique | La fiche de rotation FR demande pour chaque rotation les heures d'arrivée au chargement, de départ chargé, d'arrivée au dépôt et de déchargement (gabarit FR, tableau 4.3). Ce sont les mêmes événements que les étapes du voyage saisies à l'écran ou déclarées par la tablette. L'écran le dit lui-même : « Les heures et le compteur ne modifient pas le suivi en direct du voyage » (`src/components/Fiches/socle/SaisieFiche.tsx:51`). La quantité d'une livraison de carburant figure dans deux saisies : « Quantité livrée (L) » de la livraison CBG (`src/components/Fuel/PagesLivraison.tsx:215`) et « Litres annoncés sur le bon » de la fiche FCL (gabarit FCL). Reste à savoir si le client fait réellement les deux. |
| Informations déjà disponibles redemandées | C | Mesuré : 30 champs préremplis sur 292 dans les 25 formulaires rendus, et 23 sur 143 hors fiches (tableau 4.1). Le site courant, choisi dans la barre du haut, n'est repris ni dans la livraison de carburant (`PagesLivraison.tsx:165`, `site: ''`) ni dans l'origine d'un nouveau voyage (`src/components/Trips/NouveauVoyage.tsx:34`). La devise est à rechoisir à chaque livraison. |
| Formulaires trop longs | C pour les fiches | Mesuré : la saisie d'une fiche tient sur 1,5 à 2,4 écrans de téléphone et la grille défile horizontalement jusqu'à 4 fois sa largeur (tableau 4.1). Une feuille FR pleine = 30 cases à recopier, une FC = 86, une FCBG = 147 (tableau 4.3). Les formulaires de création courants restent courts (2 à 17 champs à l'ouverture). |
| Champs techniques incompréhensibles | C sur les libellés, H sur la gêne | Libellés relevés à l'écran : « Heure réelle de l'événement », « Hors SIGTB » (valeur par défaut de la colonne Voyage), « Site d'affectation (D-038) », « Motif du périmètre global », « Photo URL » (`src/components/Settings/PageCompte.tsx:273`). Voir aussi la section 7. |
| Données exigées sans nécessité | C sur le fait, H sur la nécessité | Choisir un autre camion que celui recommandé exige un motif (`src/components/Dispatch/FenetreDecision.tsx:123`). C'est une règle de contrôle voulue (le système recommande, l'humain décide) : à garder ou à alléger, la décision revient au client. |
| Validations trop nombreuses ou mal placées | C sur le nombre, H sur l'excès | Toute fiche saisie « ne compte qu'après validation par une autre personne » (`SaisieFiche.tsx:242`). Une étape déclarée par la tablette doit être confirmée par le bureau (`android/.../coeur/EtapesVoyage.kt:14`). Un mouvement de carburant est « à valider ». Ces contrôles protègent la facturation ; lesquels pèsent trop est une question pour le client. |

#### C. Visuel

| Problème recherché | Statut | Constat et preuve |
| --- | --- | --- |
| Écrans surchargés | C | Mesuré sur téléphone (tableau 6.1) : tableau de bord de 9,8 écrans de haut, 53 liens et boutons ; Dispatch de 4,2 écrans, 52 cibles, 24 indicateurs avant la table des affectations (`src/components/Dispatch/TableauDeBordDispatch.tsx:21`) ; fiche d'un voyage : 14 onglets, 33 cibles. |
| Trop de tableaux et d'indicateurs | C | 24 indicateurs en tête du Dispatch ; 13 vues par métier dans le tableau de bord ; 18 états de voyage et 16 états de fiche affichés en pastilles (`src/components/Trips/cycle.ts:19`, `src/components/Fiches/cycleFiche.ts:9`). |
| Boutons et actions peu explicites | C | Les tuiles et boutons portent des codes de fiche : « Saisir une fiche FR », « Distribution (FC) », « Remise en service (FRET) », « Signaler un écart (FER) ». 94 chaînes affichées contiennent un tel code (section 7). |
| Manque de hiérarchie visuelle | H | Indice mesuré : sur la fiche d'un voyage au téléphone, l'action principale (« Étape suivante ») vient après le formulaire des consignes au chauffeur (ligne « distance de l'action principale » du tableau 1.1). Le reste demande une revue de maquette avec des utilisateurs. |
| Informations importantes difficiles à repérer | H | Non mesurable sans utilisateur. |
| Interfaces peu adaptées aux téléphones | C | Mesuré : 87 % des cibles sous 44 px sur 28 écrans quotidiens, dont 293 sous 40 px et 207 sous 24 px ; 8 écrans avec une zone à défilement horizontal ; menu en tiroir de 88 cibles et 4,4 écrans de haut (tableau 6.1). Exception : les trois écrans de saisie de terrain de D-241, sans aucune cible sous 40 px. |

#### D. Métier

| Problème recherché | Statut | Constat et preuve |
| --- | --- | --- |
| Processus éloigné du terrain | H | Le détour par le papier (imprimer, remplir, recopier, valider) est imposé par le code pour le carburant, les immobilisations, les réceptions et les pointages. Est-ce la pratique voulue par le client, ou préférerait-il saisir directement sur le téléphone ? À lui de le dire. |
| Confusion entre l'opération et sa validation | C dans la structure, H sur la confusion | Une même opération existe sous trois formes successives : déclarée (tablette), saisie (fiche), validée (autre personne). La boîte « Mes validations » mélange fiches à contrôler, étapes de tablette à confirmer et décisions. |
| Mauvaise compréhension des statuts | C sur le nombre, H sur la compréhension | 18 états de voyage, 16 états de fiche, plus un « statut administratif » calculé du voyage et des niveaux de fiabilité du tonnage (provisoire, retenu, exclu). La recherche affiche des codes anglais bruts (« PLANNED », « ASSIGNED », « tipper », « active » : capture `captures/recherche-resultats.jpg`). |
| Confusion entre informations obligatoires et justificatifs | C | Le justificatif n'est jamais dans le formulaire : il se joint après l'enregistrement, dans un onglet de la fiche (« Joignez le bon de livraison dans l'onglet Pièces jointes », `PagesLivraison.tsx:181`). La livraison a aussi un champ texte « Bon / justificatif » qui n'est pas la pièce. Dans les grilles de fiches, une colonne que le gabarit déclare obligatoire (il y en a dans FAV, FDEM, FER, FEV : tableau 4.3) n'est pas signalée dans la grille : le refus arrive à l'enregistrement (`SaisieFiche.tsx:295`, compté dans le code). |
| Trop de modules pour une opération | C | Carburant : « Livraisons et factures CBG » puis « Réceptions, cuves et inventaires » puis « Distribution aux engins » (parcours 4a). Mois à facturer : « Réconciliation mensuelle » (Finance), « Pesée CBG » et « Contrôles et clôtures » (Opérations) : 4 entrées de menu, 6 changements d'écran (parcours 5a). |

#### E. Utilisateurs

| Problème recherché | Statut | Constat et preuve |
| --- | --- | --- |
| Ne savent pas par où commencer | C en partie | L'arrivée se fait sur Mon travail, ce qui est un bon point de départ. Mais l'espace affiché n'est pas celui du métier : le comptable et le chef de parc arrivent sur « Production », le chef de maintenance sur « Magasin » avec une seule tuile (mesuré, tableau 1.1). Cause : le premier espace de la liste est pris par défaut (`src/components/MonTravail/espaces.ts:199`). |
| Ne comprennent pas les termes | C sur la présence, H sur la compréhension | 182 chaînes affichées citent un nom de table, de vue ou de fonction ; 99 renvoient à une décision interne (« D-213 ») ; 112 parlent du « serveur » ; le rôle s'affiche sous son code (« profil fleet_manager », `src/components/MonTravail/MonTravailView.tsx:79`). Deux mots pour un même objet : shift et poste, voyage et rotation. Section 7. |
| Ne savent pas quelle action faire ensuite | H, avec deux contre-exemples mesurés | Le voyage affiche bien une « Étape suivante ». En revanche la cloche de la barre du haut mène un chauffeur à « Accès non autorisé » (parcours N), et la recherche ramène à une liste où il faut chercher de nouveau (parcours R). |
| Formation permanente nécessaire | H | Aucune mesure possible dans cette phase. |

### 1.3 Les dix irritants, par ordre de priorité

Gravité : critique = bloque ou décourage une opération quotidienne ; majeur =
ralentit ou trompe ; mineur = gêne sans conséquence.

| N° | Irritant | Gravité | Preuve | Piste (à concevoir en phase 2) |
| --- | --- | --- | --- | --- |
| 1 | **Le terrain passe par le papier, puis par une recopie.** Plein d'un engin, immobilisation, pointage des heures, rotations : pas de saisie directe. Il faut imprimer la fiche, la remplir, la recopier case par case, puis la faire valider. | Critique | Mesuré : parcours 4a, 27 gestes pour une réception et une distribution d'une ligne, validation non comprise. Compté : 25 gabarits, 16 états de fiche. Contre-exemple mesuré : la mise en cuve en saisie directe (D-241), 7 gestes sur téléphone (parcours 4c). | Étendre la voie ouverte par D-241 au plein, à la panne et aux heures : la saisie sur téléphone devient la source, la feuille une sortie. Garder la validation par une autre personne et l'historique. Décision métier à faire prendre par le client. |
| 2 | **Le menu montre tout à tout le monde.** 74 entrées ; 39 pour un rôle qui ne peut rien écrire ; toutes les sections dépliées ; deux entrées de plus dans la journée de l'audit. | Critique | Mesuré : tableau 2.3 ; menu en tiroir de 4,4 écrans sur téléphone. | Menu par rôle en trois niveaux (quotidien, gestion, administration), sans toucher aux droits. |
| 3 | **Enregistrer un chargement = trois pages d'action.** Arrivée, début, fin : six clics et six changements d'écran, puis le justificatif dans le neuvième onglet sur quatorze. | Critique | Mesuré : parcours 2a (13 gestes) et 2b (12 gestes) sur téléphone. | Un seul écran « chargement » avec les trois heures préremplies, la note et la photo. |
| 4 | **Aucun profil étroit pour l'agent de terrain sur le web.** Le rôle `driver` ne peut rien écrire ; un agent qui saisit reçoit un rôle large (53 à 60 entrées de menu). L'espace « Chef de poste » exige un droit d'approbation que seuls `admin` et `director` ont. | Majeur | Lu dans la base rejouée : tableau 2.2. Mesuré : espaces proposés par rôle. | Sans créer de rôle : limiter l'affichage par un profil d'accueil, comme le fait déjà la tablette (3 profils). Quel rôle ont les agents du client aujourd'hui : à lui demander. |
| 5 | **Mon travail n'est pas encore l'accueil par rôle.** Bon socle (tuiles larges, compteurs réels), mais l'espace par défaut est le premier de la liste, il n'y a pas d'espace pour l'exploitation, la finance ou la direction, et les tuiles ne raccourcissent pas les opérations. | Majeur | Mesuré : parcours 1c, 3b, 4b, 5b ; espace d'arrivée par rôle. Voir 1.4. | Espace par défaut déduit du rôle et enregistré sur le compte ; espaces Exploitation, Finance, Direction ; tuiles en langage d'action. |
| 6 | **Le vocabulaire de l'équipe technique est à l'écran.** Noms de tables, numéros de décision, « serveur », codes de fiche, états en anglais, code du rôle. | Majeur | Compté : section 7. Mesuré : captures `parcours-3b.jpg` et `recherche-resultats.jpg`. | Lexique métier unique ; les mentions de source restent accessibles, mais repliées. |
| 7 | **Le téléphone n'est pas le premier écran.** Cibles de 40 px ou moins, cases de 20 px, grilles de fiche à défilement horizontal, barre de 14 onglets, tableau de bord de près de dix écrans. | Majeur | Mesuré : tableaux 4.1 et 6.1. | Cibles de 48 px comme sur les écrans de D-241, une ligne de fiche = une carte verticale, actions principales en haut. |
| 8 | **Les mêmes fonctions sont à plusieurs endroits.** Anomalies, validations, réception de carburant, suivi du mois ; quatre « centres » ; trois accueils. | Majeur | Compté : 2.4. Mesuré : parcours 4a et 5a. | Regrouper par processus : « À valider », « Problèmes », « Mois à facturer ». |
| 9 | **Les formulaires réutilisent peu ce que le système sait.** Site courant, devise, origine du voyage, camion du contexte ; colonnes obligatoires non marquées dans les grilles. | Majeur | Mesuré : 30 champs préremplis sur 292. | Préremplir depuis le site courant, le poste ouvert, le voyage en cours et la dernière saisie ; marquer l'obligatoire. |
| 10 | **Des raccourcis qui déçoivent.** La recherche ouvre la liste et non l'objet, ne trouve pas les écrans, affiche « Aucun résultat » pendant la frappe ; la cloche mène à « Accès non autorisé » pour deux rôles ; l'administrateur du client voit « Publisher Center » ; la page « Actions rapides » n'a plus de lien. | Mineur à majeur | Mesuré : parcours R et N, menu du rôle `admin`. Compté : `src/components/Search/GlobalSearchModal.tsx:80`, `src/components/Layout/TopBar.tsx:245`, `src/contexts/AuthContext.tsx:204`. | Corrections ciblées, peu coûteuses. |

### 1.4 Mon travail et ses espaces par métier (D-230) : ce qu'ils apportent, ce qui manque

Depuis le 24 novembre, Mon travail propose six espaces déduits des droits
(Production, Chef de poste, Carburant, Magasin, Pneus, Maintenance), des tuiles
de 72 px avec un compteur réel, et un espace par défaut mémorisé sur l'appareil
(`src/components/MonTravail/espaces.ts`, `EspacesMetier.tsx`). Les fusions du 29
ont ajouté « Mon poste », « Carte des événements », les demandes à l'atelier, puis
trois tuiles de saisie directe sur le terrain (D-241).

**Ce que la mesure montre.**

| Parcours | Par le menu | Par Mon travail | Écart |
| --- | --- | --- | --- |
| 2. Chargement, sur téléphone | 13 gestes (2a) | 12 gestes (2b) | Un geste de moins : le tiroir du menu n'est pas ouvert. Les trois pages d'étape restent. |
| 3. Pannes et interventions | 3 clics de menu pour voir trois listes (3a) | 1 clic (choisir l'espace Maintenance) pour lire les trois compteurs (3b) | Gain net pour consulter. Les véhicules disponibles n'y sont pas. |
| 4. Livraison de carburant (prix) | 2 clics pour ouvrir le formulaire (menu, puis « Nouvelle livraison ») | 2 clics (espace Carburant, puis tuile) | Égal sur ordinateur, un clic de moins sur téléphone. Le stock des cuves n'a pas de tuile. |
| 4. Mise en cuve, sur téléphone | Fiche FCL : imprimer, recopier (20 champs à l'ouverture), faire valider | 7 gestes par la tuile « Saisie sur le terrain » (4c) | Le seul parcours où l'opération elle-même est raccourcie : c'est l'effet de D-241, pas de la tuile. |
| 1. Affecter un camion | 2 clics | Aucun accès | Non couvert. |
| 5. Suivi financier du mois | 4 entrées de menu | Une action rapide sur trois écrans utiles | Non couvert : pas d'espace Finance. |

Conclusion mesurée : les espaces raccourcissent l'accès, pas l'opération.
Le gain est réel pour consulter (compteurs visibles sans ouvrir de liste) et
sur téléphone (pas de tiroir). Il est nul sur le nombre de champs, de pages
d'étape et de validations, sauf là où un écran de saisie directe a été conçu
pour le téléphone (D-241) : c'est cette combinaison, tuile plus écran dédié,
qui simplifie.

**Ce qui manque pour en faire la vraie page d'accueil par rôle.**

1. **Le bon espace à l'arrivée.** Aujourd'hui, le premier espace de la liste
   (`espaces.ts:199`). Mesuré : comptable et chef de parc sur « Production »,
   chef de maintenance sur « Magasin » (une tuile). Le choix se corrige à la
   main, mais il n'est gardé que sur l'appareil (stockage local), pas sur le
   compte.
2. **Des espaces pour ceux qui n'en ont pas.** Aucun pour l'exploitation et le
   dispatching (affecter, suivre), la finance (mois à facturer, justificatifs,
   clôtures), la direction, le parc (véhicules disponibles). L'espace « Chef de
   poste » n'est proposé qu'aux rôles `admin` et `director` (droit d'approbation
   sur les voyages), pas au responsable d'exploitation.
3. **Des tuiles en mots d'action.** « Saisir une fiche FR », « Distribution
   (FC) », « Clôture du poste (FCS) » supposent de connaître les codes. Les
   aides citent des numéros de décision (« D-213 », `espaces.ts:87`).
4. **Les cinq questions du mandat** (que se passe-t-il, que dois-je faire, qui
   m'attend, qu'est-ce qui est fini, qu'est-ce qui demande attention) : la page
   répond à « qui m'attend » (bloc À traiter) et à « attention » (alertes, si
   le rôle lit les rapports). Elle ne dit pas ce qui est terminé ni ce qui se
   passe en ce moment.
5. **Une page allégée.** 3,3 écrans de haut sur téléphone. Mentions techniques
   visibles (« Source : comptes exacts des tables et vues existantes (droits et
   périmètre de site appliqués par le serveur) »), code du rôle affiché. Sur
   ordinateur, le titre « Actions rapides » chevauche la ligne de source des
   blocs du dessus (capture `captures/parcours-3b.jpg`, 1440 x 900).
6. **Un menu qui s'efface.** L'accueil par rôle cohabite avec le menu complet,
   déplié : 53 entrées restent à l'écran pour un responsable d'exploitation.
7. **Un seul accueil.** Mon travail, le Tableau de bord et le Centre de
   pilotage se disputent le rôle.

### 1.5 Ce qui n'a pas pu être exécuté

| Élément | Pourquoi | Ce qui est donné à la place |
| --- | --- | --- |
| Validation d'une fiche par une deuxième personne | Demande un second compte ; l'API simulée n'a pas de serveur pour appliquer la séparation des tâches. | Compté dans le code, étiqueté « non exécuté » (parcours 4a). |
| Mise en cuve par la fiche FCL (imprimer, saisir, valider) | Même raison ; le formulaire de saisie FCL a été rendu et mesuré (tableau 4.1). | Champs mesurés, enchaînement non exécuté. La mise en cuve par saisie directe (D-241) est exécutée au parcours 4c. |
| Lecture d'un ticket par OCR (D-243), prévisions (D-244) | Fusionnés pendant l'audit ; l'OCR demande une photo et son moteur, non fournis ici. | L'écran des prévisions est mesuré en état vide (tableau 6.1) ; l'OCR n'est pas mesuré. |
| Clôture d'une réconciliation, émission et signature de la facture | Le lien « Clôturer » n'apparaît que sans ligne à examiner ; la signature est réservée au rôle `director`. | Compté dans le code (parcours 5a). |
| Étapes sur papier (remise de la feuille, remplissage, signature, retour) | Hors application. | Citées, non comptées. |
| Application Android | Lecture seule demandée ; pas d'émulateur dans cette phase. | Description par lecture du code (6.2). |
| Mode hors connexion | Non exercé. | Signalé comme existant (`src/lib/offline.ts:79`, liste blanche de fonctions). |
| Temps de saisie, erreurs, abandons, assistance, formation, taux d'utilisation, taux de réussite | Aucune mesure d'usage dans l'application ; aucun utilisateur observé. | À instrumenter ou à observer chez le client. |
| Écran « Mon poste » et écran « Contrôles et clôtures » avec des données | Le jeu de test ne remplit pas leurs fonctions serveur : ils s'affichent en état vide. | Mesurés tels quels, signalés dans le tableau 6.1. |
| Formulaire « Paiement fournisseur » | L'adresse de création ouvre « Bon à payer » sans formulaire : il faut partir d'une pièce payable. | Signalé au tableau 4.2. |

---

## 2. Navigation

### 2.1 Le menu actuel

Compté dans le code (`src/routes/catalogue.ts`). Le droit entre parenthèses est
le module dont la lecture ouvre l'écran ; « tout compte » = aucun droit exigé.

<!-- debut:menu-sections -->
| Section | Entrées | Écrans (droit de lecture exigé) |
| --- | --- | --- |
| Accueil | 4 | Mon travail (tout compte) ; Tableau de bord (tout compte) ; Mes validations (dashboard) ; Ma licence (tout compte) |
| Pilotage | 8 | Centre de pilotage (dashboard) ; Centre des décisions (reports) ; Rapports (reports) ; Analyses de la flotte (reports) ; Coût par engin (reports) ; Cycles et files d'attente (trips) ; Jumeau numérique (trips ou gps_tracking) ; Prévisions et optimisation (trips ou planning ou maintenance ou fuel) |
| Opérations | 13 | Planification (planning) ; Postes de travail (trips) ; Dispatch (trips) ; Voyages & Rotations (trips) ; Kilométrage (trips) ; Pesée CBG (trips) ; Événements terrain (trips ou maintenance ou gps_tracking) ; Carte des événements (trips ou maintenance ou gps_tracking) ; Anomalies et écarts (trips ou invoices) ; Journal des événements (trips) ; Contrôles et clôtures (trips) ; Charge par rotation (trips) ; Messages des chauffeurs (trips) |
| Flotte | 10 | Véhicules et engins (vehicles) ; Chauffeurs (drivers) ; Habilitations chauffeurs (drivers) ; Documents (vehicles) ; Appareils (vehicles) ; Pneus (vehicles) ; Suivi GPS (gps_tracking) ; Intelligence flotte (gps_tracking) ; Historique des trajets (gps_tracking) ; Géorepérage (gps_tracking) |
| Maintenance | 4 | Immobilisations (maintenance) ; Interventions Neemba (maintenance) ; Ordres de travail (maintenance) ; Préventif (maintenance) |
| Carburant | 5 | Distribution aux engins (fuel) ; Livraisons et factures CBG (fuel) ; Réceptions, cuves et inventaires (fuel) ; Analyse carburant (fuel) ; Anomalies (fuel) |
| Achats et stocks | 4 | Stocks (stock) ; Achats (purchases) ; Fournisseurs (purchases) ; Moyens généraux et patrimoine (stock) |
| Contrats et finance | 11 | Dossier contractuel (contracts) ; Engagements et rapport (contracts) ; Comités de contrat (contracts) ; Réconciliation mensuelle (invoices) ; Facturation (invoices) ; Recouvrement (invoices) ; Contrôle factures Neemba (contracts) ; Évaluation Neemba (contracts) ; Paiements fournisseurs (invoices) ; Budgets et comptabilité (costs ou invoices ou reports ou contracts) ; Coûts (costs) |
| RH et HSE | 5 | Employés (hr) ; Présences (hr) ; Contrôles avant départ (trips) ; Incidents (reports) ; Prévention HSE (trips) |
| Administration | 7 | Paramètres (settings) ; Sites (settings) ; Shifts (settings ou planning ou trips) ; Infrastructures et fermetures (trips) ; Plans de site (settings ou trips) ; Délais des fiches (settings) ; Versions minimales d'application (settings) |
| Publisher Center | 3 | Licences (editeur) ; Catalogue (editeur) ; Support et versions (editeur) |

Total : 11 sections, 74 entrées au menu, 104 adresses déclarées dont 30 hors menu (26 cache, 2 non-repris, 2 plus-tard).
<!-- fin:menu-sections -->

Le filtrage du menu se fait en un point : une entrée s'affiche si le rôle lit
l'un des modules de sa route (`src/components/Layout/Sidebar.tsx:70`,
`src/contexts/AuthContext.tsx:203`). Le rôle `admin` voit tout, y compris la
section « Publisher Center » réservée à l'éditeur (`AuthContext.tsx:204` ;
confirmé par la mesure : 11 sections pour `admin`). La porte de licence
appliquée par le serveur (`has_module_view`, migration
`20270107090000_editeur_licences.sql:541`) n'est pas reprise dans le menu :
c'est une lecture du code, non exercée sur l'API simulée.

### 2.2 Les rôles existants et leurs droits

Neuf rôles (`public.user_role`), 21 modules. Matrice lue dans la base rejouée.

<!-- debut:matrice-roles -->
| Rôle | ai_analytics | client_portal | contracts | costs | dashboard | drivers | esg | fuel | geofencing | gps_tracking | hr | invoices | iot | maintenance | planning | purchases | reports | settings | stock | trips | vehicles |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| admin | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA |
| director | LEA | LEA | LA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LEA | LE | LEA | LEA | LEA |
| operations_manager | L | - | - | - | L | LE | L | LE | L | L | - | - | L | LE | LE | - | L | - | L | LE | LE |
| fleet_manager | L | - | - | - | L | LE | L | LE | L | L | - | - | L | LE | LE | - | L | - | L | LE | LE |
| maintenance_chief | L | - | - | - | L | - | - | - | - | - | - | - | L | LE | - | - | - | - | L | - | LE |
| logistician | L | - | - | L | L | L | L | LE | L | L | - | L | L | LE | L | LE | L | - | LE | LE | LE |
| accountant | L | L | L | LEA | L | L | L | L | - | - | LEA | LEA | - | L | L | LEA | LE | - | L | L | L |
| driver | - | - | - | - | L | - | - | L | - | - | - | - | - | L | L | - | - | - | - | L | L |
| contract_manager | L | L | LE | LE | L | LE | L | LE | L | L | LE | LE | - | LE | LE | LE | LE | LE | L | LE | LE |

L : lecture, E : écriture (création ou modification), A : approbation, - : aucun droit. Source : base rejouee dans un conteneur jetable (scripts/rejeu-migrations.sh) ; bilan du rejeu : 197 passent, 0 echouent ; depot : 197 fichiers de migration, dernier 20270114090000_previsions_optimisation.sql, commit 05c6cbc ; table public.role_permissions et enum public.user_role.
<!-- fin:matrice-roles -->

Correspondance avec les profils cités par le mandat (section 5.1). Aucun rôle
n'est à créer ; la colonne de droite dit ce que l'audit constate.

| Profil du mandat | Rôle existant le plus proche | Constat |
| --- | --- | --- |
| Administrateur client | `admin` | Voit 74 entrées, dont les 3 de « Publisher Center ». |
| Responsable d'exploitation | `operations_manager` | 53 entrées. Pas d'approbation sur les voyages, donc pas d'espace « Chef de poste ». |
| Dispatching | aucun rôle propre | Utilise `operations_manager`. |
| Chef de parc | `fleet_manager` | Matrice strictement identique à `operations_manager` (vérifié sur `matrice-roles.json`). `maintenance_chief` (18 entrées) couvre l'atelier. |
| Agent de terrain | aucun rôle web en écriture restreinte | `driver` lit 6 modules et n'écrit dans aucun : 39 entrées de menu en lecture seule. La saisie de terrain passe par la tablette (jeton d'appareil, 6.2) ou par un rôle large. |
| Agent de pesée ou de collecte des justificatifs | aucun rôle propre | Profil « peseur » de la tablette (3 boutons). Sur le web : rôle large. |
| Responsable carburant | aucun rôle propre | `logistician` (60 entrées) ou `operations_manager`. |
| Responsable financier, comptable | `accountant` | 63 entrées, dont les 13 de la section Opérations en lecture. |
| Direction générale | `director` | 71 entrées. |
| (hors mandat) Chargé de contrats | `contract_manager` | 71 entrées. |

Quel rôle porte chacun des comptes réels du client : hypothèse à valider avec
lui. La production n'a pas été consultée.

### 2.3 Entrées visibles par rôle

Deux méthodes, qui donnent le même résultat pour les neuf rôles : le compte
statique (catalogue des routes et matrice) et la mesure exécutée (un compte par
rôle, menu réellement affiché).

<!-- debut:menu-roles -->
| Rôle | Entrées de menu (compte statique) | Entrées de menu (mesure exécutée) | Sections | Modules lus / écrits | Mon travail : espaces | Mon travail : tuiles (tous espaces) | Mon travail : actions rapides |
| --- | --- | --- | --- | --- | --- | --- | --- |
| admin | 74 | 74 | 11 (mesuré : 11) | 21 / 21 | 6 (mesuré : 6) | 38 | 8 (mesuré : 8) |
| director | 71 | 71 | 10 (mesuré : 10) | 21 / 20 | 6 (mesuré : 6) | 38 | 7 (mesuré : 7) |
| operations_manager | 53 | 53 | 10 (mesuré : 10) | 14 / 6 | 5 (mesuré : 5) | 23 | 3 (mesuré : 3) |
| fleet_manager | 53 | 53 | 10 (mesuré : 10) | 14 / 6 | 5 (mesuré : 5) | 23 | 3 (mesuré : 3) |
| maintenance_chief | 18 | 18 | 6 (mesuré : 6) | 6 / 2 | 3 (mesuré : 3) | 9 | 1 (mesuré : 1) |
| logistician | 60 | 60 | 10 (mesuré : 10) | 17 / 6 | 5 (mesuré : 5) | 28 | 4 (mesuré : 4) |
| accountant | 63 | 63 | 10 (mesuré : 10) | 17 / 5 | 4 (mesuré : 4) | 14 | 1 (mesuré : 1) |
| driver | 39 | 39 | 8 (mesuré : 8) | 6 / 0 | 3 (mesuré : 3) | 12 | 0 (mesuré : 0) |
| contract_manager | 71 | 71 | 10 (mesuré : 10) | 20 / 13 | 5 (mesuré : 5) | 26 | 8 (mesuré : 8) |
<!-- fin:menu-roles -->

Détail par rôle (compte statique) :

<!-- debut:menu-roles-detail -->
- **admin** : Accueil 4, Pilotage 8, Opérations 13, Flotte 10, Maintenance 4, Carburant 5, Achats et stocks 4, Contrats et finance 11, RH et HSE 5, Administration 7, Publisher Center 3. Espaces de Mon travail : Production (9 tuiles), Chef de poste (8 tuiles), Carburant (5 tuiles), Magasin (6 tuiles), Pneus (4 tuiles), Maintenance (6 tuiles).
- **director** : Accueil 4, Pilotage 8, Opérations 13, Flotte 10, Maintenance 4, Carburant 5, Achats et stocks 4, Contrats et finance 11, RH et HSE 5, Administration 7. Espaces de Mon travail : Production (9 tuiles), Chef de poste (8 tuiles), Carburant (5 tuiles), Magasin (6 tuiles), Pneus (4 tuiles), Maintenance (6 tuiles).
- **operations_manager** : Accueil 4, Pilotage 8, Opérations 13, Flotte 10, Maintenance 4, Carburant 5, Achats et stocks 2, Contrats et finance 1, RH et HSE 3, Administration 3. Espaces de Mon travail : Production (9 tuiles), Carburant (5 tuiles), Magasin (1 tuiles), Pneus (2 tuiles), Maintenance (6 tuiles).
- **fleet_manager** : Accueil 4, Pilotage 8, Opérations 13, Flotte 10, Maintenance 4, Carburant 5, Achats et stocks 2, Contrats et finance 1, RH et HSE 3, Administration 3. Espaces de Mon travail : Production (9 tuiles), Carburant (5 tuiles), Magasin (1 tuiles), Pneus (2 tuiles), Maintenance (6 tuiles).
- **maintenance_chief** : Accueil 4, Pilotage 2, Opérations 2, Flotte 4, Maintenance 4, Achats et stocks 2. Espaces de Mon travail : Magasin (1 tuiles), Pneus (2 tuiles), Maintenance (6 tuiles).
- **logistician** : Accueil 4, Pilotage 8, Opérations 13, Flotte 10, Maintenance 4, Carburant 5, Achats et stocks 4, Contrats et finance 6, RH et HSE 3, Administration 3. Espaces de Mon travail : Production (9 tuiles), Carburant (5 tuiles), Magasin (6 tuiles), Pneus (2 tuiles), Maintenance (6 tuiles).
- **accountant** : Accueil 4, Pilotage 8, Opérations 13, Flotte 6, Maintenance 4, Carburant 5, Achats et stocks 4, Contrats et finance 11, RH et HSE 5, Administration 3. Espaces de Mon travail : Production (5 tuiles), Magasin (2 tuiles), Pneus (2 tuiles), Maintenance (5 tuiles).
- **driver** : Accueil 4, Pilotage 4, Opérations 13, Flotte 4, Maintenance 4, Carburant 5, RH et HSE 2, Administration 3. Espaces de Mon travail : Production (5 tuiles), Pneus (2 tuiles), Maintenance (5 tuiles).
- **contract_manager** : Accueil 4, Pilotage 8, Opérations 13, Flotte 10, Maintenance 4, Carburant 5, Achats et stocks 4, Contrats et finance 11, RH et HSE 5, Administration 7. Espaces de Mon travail : Production (9 tuiles), Carburant (5 tuiles), Magasin (2 tuiles), Pneus (4 tuiles), Maintenance (6 tuiles).
<!-- fin:menu-roles-detail -->

### 2.4 Doublons et fonctions voisines dispersées

Entrées de menu qui ouvrent le même composant : « Anomalies et écarts »,
« Journal des événements » et « Contrôles et clôtures » (un seul écran,
`OperationsView`, `src/routes/RouteurApp.tsx`). Hors menu : « Mes validations »
et « Notifications » ouvrent le même écran (`RouteurApp.tsx:211`).

Mots repris par plusieurs entrées (compté dans le code) :

<!-- debut:menu-doublons -->
| Mot repris | Entrées | Sections | Où |
| --- | --- | --- | --- |
| travail | 3 | 3 | Accueil > Mon travail ; Opérations > Postes de travail ; Maintenance > Ordres de travail |
| engin | 3 | 3 | Pilotage > Coût par engin ; Flotte > Véhicules et engins ; Carburant > Distribution aux engins |
| evenement | 3 | 1 | Opérations > Événements terrain ; Opérations > Carte des événements ; Opérations > Journal des événements |
| controle | 3 | 3 | Opérations > Contrôles et clôtures ; Contrats et finance > Contrôle factures Neemba ; RH et HSE > Contrôles avant départ |
| chauffeur | 3 | 2 | Opérations > Messages des chauffeurs ; Flotte > Chauffeurs ; Flotte > Habilitations chauffeurs |
| neemba | 3 | 2 | Maintenance > Interventions Neemba ; Contrats et finance > Contrôle factures Neemba ; Contrats et finance > Évaluation Neemba |
| licence | 2 | 2 | Accueil > Ma licence ; Publisher Center > Licences |
| centre | 2 | 1 | Pilotage > Centre de pilotage ; Pilotage > Centre des décisions |
| rapport | 2 | 2 | Pilotage > Rapports ; Contrats et finance > Engagements et rapport |
| analyse | 2 | 2 | Pilotage > Analyses de la flotte ; Carburant > Analyse carburant |
| flotte | 2 | 2 | Pilotage > Analyses de la flotte ; Flotte > Intelligence flotte |
| cout | 2 | 2 | Pilotage > Coût par engin ; Contrats et finance > Coûts |
| rotation | 2 | 1 | Opérations > Voyages & Rotations ; Opérations > Charge par rotation |
| cbg | 2 | 2 | Opérations > Pesée CBG ; Carburant > Livraisons et factures CBG |
| anomalie | 2 | 2 | Opérations > Anomalies et écarts ; Carburant > Anomalies |
| facture | 2 | 2 | Carburant > Livraisons et factures CBG ; Contrats et finance > Contrôle factures Neemba |
| fournisseur | 2 | 2 | Achats et stocks > Fournisseurs ; Contrats et finance > Paiements fournisseurs |
| site | 2 | 1 | Administration > Sites ; Administration > Plans de site |
| version | 2 | 2 | Administration > Versions minimales d'application ; Publisher Center > Support et versions |
<!-- fin:menu-doublons -->

Fonctions voisines, relevées à la lecture du menu et des écrans :

| Sujet | Où on le trouve | Nombre d'endroits |
| --- | --- | --- |
| Anomalies | Opérations > Anomalies et écarts ; Carburant > Anomalies ; Pesée CBG > D. Anomalies et validations ; fiche du voyage, onglet Anomalies ; Pilotage > Centre des décisions | 5 |
| Validations et contrôles | Accueil > Mes validations ; Pilotage > Centre des décisions ; Opérations > Contrôles et clôtures ; RH et HSE > Contrôles avant départ ; Finance > Contrôle factures Neemba | 5 |
| Événements et incidents | Opérations > Événements terrain, Journal des événements, Carte des événements ; RH et HSE > Incidents ; fiche du voyage, onglet Incidents | 5 |
| Réception de carburant | Carburant > Livraisons et factures CBG (prix) ; Carburant > Réceptions, cuves et inventaires (mise en cuve, fiche FCL) ; Mon travail > Saisie sur le terrain (mise en cuve directe, D-241) | 3 |
| Mois à facturer | Finance > Réconciliation mensuelle ; Opérations > Pesée CBG (rapprochement) ; Opérations > Contrôles et clôtures ; Finance > Facturation | 4 |
| Pannes | Maintenance > Immobilisations, Interventions Neemba, Ordres de travail ; Opérations > Événements terrain ; Mon travail > Signaler une panne à l'atelier | 5 |
| Accueil | Mon travail ; Tableau de bord ; Centre de pilotage | 3 |
| Actions rapides | Bloc de Mon travail (8 actions, `MonTravailView.tsx:22`) ; page `/actions-rapides` (autres actions, plus aucun lien vers elle) | 2 |
| Heures des engins | Aucune entrée de menu ne les nomme : fiche FP depuis Flotte > Véhicules et engins, ou tuile « Saisir une fiche FP » | 0 au menu |

### 2.5 Profondeur des écrans

Compté dans le code (`structure-ecrans.json`) ; c'est un minimum, les onglets
passés par une variable ne sont pas vus.

<!-- debut:structure -->
| Écran | Onglets (minimum) |
| --- | --- |
| src/components/Operations/DetailVoyage.tsx:197 | 14 |
| src/components/Dispatch/pagesDispatch.ts:10 | 8 |
| src/components/Fiches/PagesFiche.tsx:97 | 6 |
| src/components/Previsions/PrevisionsView.tsx:23 | 6 |
| src/components/Stock/stock.ts:128 | 6 |
| src/components/Fiches/TicketsCbgView.tsx:33 | 5 |
| src/components/Pilotage/ChaineIntegree.tsx:54 | 5 |
| src/components/Planning/PlanificationView.tsx:26 | 5 |

| Table d'états | États | Fichier:ligne |
| --- | --- | --- |
| ETATS | 18 | src/components/Trips/cycle.ts:19 |
| ETATS_FICHE | 16 | src/components/Fiches/cycleFiche.ts:9 |
| STATUTS_DOCUMENT | 10 | src/components/Documents/documents.ts:6 |
| ETATS_DOSSIER | 8 | src/components/Decisions/centreControle.ts:38 |
| STATUTS_BON | 8 | src/components/Purchases/achats.ts:9 |
| STATUTS_EVENEMENT | 7 | src/components/Evenements/carteEvenements.ts:35 |
| STATUTS_ANOMALIE | 7 | src/components/Fiches/pesee.ts:92 |
| STATUTS_PRESENCE | 7 | src/components/HR/AttendanceView.tsx:21 |
| ETATS_PLAN | 7 | src/components/Reports/rapportsAProduire.ts:25 |
| ETATS_POSTE | 6 | src/components/Dispatch/controle.ts:30 |
<!-- fin:structure -->

### 2.6 Raccourcis existants

| Raccourci | Ce qu'il fait | Limite constatée |
| --- | --- | --- |
| Mon travail | Page d'arrivée ; espaces par métier, bloc « À traiter », alertes, actions rapides. | Voir 1.4. |
| Actions rapides (8) | Ouvrent un formulaire de création, selon le droit d'écriture. | Aucune pour le voyage, le chargement, l'affectation, la distribution de carburant. Un chauffeur n'en a aucune. |
| Recherche globale, Ctrl K | Cherche engins, chauffeurs, voyages, ordres, factures, sites. | Ouvre la liste du module, pas l'objet (`GlobalSearchModal.tsx:80`, parcours R). Ne cherche pas les écrans du menu. L'indication « Ctrl K » n'est visible qu'à partir de 1536 px de large (`TopBar.tsx:190`). Affiche des codes bruts. |
| Barre du haut | Site courant, état du réseau, shift en cours (ouvre le Dispatch), validations en attente, alertes. | La cloche ouvre « Accès non autorisé » pour les rôles sans lecture des rapports (`driver`, `maintenance_chief`) : parcours N. |
| Fil d'Ariane, « Étape suivante » | Présents sur les pages standard et la fiche du voyage. | L'étape suivante vient après d'autres blocs sur téléphone. |

---

## 3. Modules (section 2 du mandat)

Rôles en écriture : lus dans la matrice (2.2). « Fiche » = feuille numérotée
imprimée, remplie, recopiée puis validée. Les règles métier à conserver
(kilomètres éligibles, heures productives, pesée officielle CBG, corrections
historisées, traçabilité du carburant, clôtures contrôlées) ne sont remises en
cause par aucune recommandation.

| Module | Utilité réelle et utilisateurs | Opérations et informations demandées | Dépendances | Étapes redondantes, risques d'erreur, difficultés pour un non-technicien | Gravité | Recommandation | Preuves |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Tableau de bord | Vue d'ensemble du jour. Tout compte connecté. | Lecture seule. 13 vues par métier au choix, filtres de période. | Voyages, flotte, alertes, tonnage. | 9,8 écrans de haut sur téléphone, 53 cibles. Titre « Centre de Contrôle Opérationnel ». Fait double emploi avec Mon travail et le Centre de pilotage. | Majeur | Un seul accueil ; le tableau de bord devient la vue « chiffres » d'un espace. | `Dashboard/DashboardView.tsx:318`, `Dashboard/tableauRole.ts:184` ; tableau 6.1 |
| Menu principal et sous-menus | Accès à tout. Tous les rôles. | 74 entrées, 11 sections, toutes dépliées. | Droits de lecture par module. | Un rôle en lecture seule voit 39 entrées. Libellés techniques. 88 cibles sous 44 px dans le tiroir du téléphone. | Critique | Menu par rôle en trois niveaux ; sections repliées ; recherche des écrans. | `routes/catalogue.ts`, `Layout/Sidebar.tsx:40` ; tableaux 2.1 et 2.3 |
| Camions (véhicules et engins) | Référentiel du parc, statut, tare, documents. Écriture : 7 rôles. | Créer un engin : 9 champs, 4 obligatoires, aucun prérempli. Filtrer par statut, imprimer ou saisir une fiche (pointage FP). | Contrats (tarif par engin), immobilisations, appareils. | Liste de 4 engins : 51 cibles toutes sous 44 px sur téléphone, dont 29 sous 24 px. La disponibilité se lit ici, dans le Dispatch (onglet Ressources) et dans le tableau de bord. | Majeur | Vue « Mon parc aujourd'hui » : disponibles, en panne, en intervention, sur un écran. | `Vehicles/VehiclesView.tsx:97` ; parcours 3a ; tableaux 4.1 et 6.1 |
| Affectations et rotations | Affecter camion, chauffeur et chargeuse à un voyage ; préparer le poste. Écriture : rôles ayant `trips`. | Accepter une recommandation (1 clic) ou la modifier (3 listes préremplies, motif obligatoire). Refuser avec motif. | Planification, postes, habilitations, immobilisations. | 24 indicateurs avant la table ; 8 sous-pages. Le bouton « Accepter » est à plus de deux écrans du haut sur téléphone. Vocabulaire : dispatch, shift, simulation, supervision. | Majeur | Écran « Affecter » centré sur la table ; indicateurs repliés ; sous-pages avancées en accès secondaire. | `Dispatch/DispatchView.tsx:421`, `Dispatch/TableauDeBordDispatch.tsx:21`, `Dispatch/FenetreDecision.tsx:123` ; parcours 1a, 1b |
| Missions et trajets | Créer et suivre un voyage. Écriture : rôles ayant `trips`. | Nouveau voyage : 8 champs, 3 obligatoires (date, origine, destination), 1 prérempli (date). | Sites, shifts, flotte, chauffeurs. | Fiche du voyage : 14 onglets, 18 états. Origine et destination à rechoisir alors que le site courant est connu. | Majeur | Voyage type prérempli (site courant, trajet habituel) ; fiche en trois onglets (suivi, preuves, historique). | `Trips/NouveauVoyage.tsx:34`, `Operations/DetailVoyage.tsx:197`, `Trips/cycle.ts:19` |
| Chargements et déchargements | Horodater les étapes du voyage. Écriture : rôles ayant `trips` ; tablette du camion. | Web : une page par étape (heure préremplie, motif facultatif), 2 clics par étape. Tablette : un bouton par étape, à confirmer par le bureau. Papier : fiche FR, 10 colonnes par rotation. | Voyages, fiches, tablettes, Mes validations. | Trois saisies possibles des mêmes heures (tablette, écran, fiche). Trois pages pour un chargement. Risque : étapes oubliées ou saisies après coup avec une heure fausse. | Critique | Un écran « chargement » (ou « déchargement ») par camion ; une seule source pour les heures. | `Operations/EtapeVoyage.tsx:56`, `Trips/cycle.ts:49`, `android/.../coeur/EtapesVoyage.kt:14` ; parcours 2a, 2b |
| Pesées et justificatifs CBG | Relever les tickets officiels CBG, les rapprocher des relevés de l'agent, garder les preuves. Lecture : rôles ayant `trips`. | Cinq espaces lettrés A à E. Fiche FCBG : 9 colonnes par pesée, 16 lignes par feuille. Pièces jointes par ticket, par relevé, par fiche. Lecture d'un ticket par photo (OCR, D-243) fusionnée pendant l'audit, non mesurée. | Voyages, réconciliation, pièces jointes. | Vocabulaire : source 1, source 2, rapprochement, niveaux de vérité. La règle « KOGON ne pèse pas » est bien respectée (brut, tare et net sont relevés, jamais pesés). | Majeur | Garder les deux sources ; présenter « tickets reçus », « à comparer », « écarts à décider ». | `Fiches/TicketsCbgView.tsx:33` ; gabarit FCBG ; parcours 5a |
| Heures des engins | Pointer horamètre et heures productives, base de la facture du loueur. Écriture : rôles ayant `vehicles` ou `trips`. | Fiche FP : 8 colonnes par ligne (opérateur, index début, index fin, heures productives, arrêts, cause). | Flotte, contrats, immobilisations, contrôle des factures Neemba. | Aucune entrée de menu ne nomme les heures : on passe par « Véhicules et engins ». Saisie par recopie d'une feuille. La distinction heures moteur et heures productives est respectée. | Majeur | Action « Enregistrer les heures d'un engin » visible ; saisie directe par engin et par poste. | `Fiches/SaisiesFiche.tsx:138`, `Vehicles/ImprimerFicheEngin.tsx:112` ; gabarit FP |
| Carburant | Recevoir, distribuer, inventorier, contrôler. Écriture : 6 rôles ayant `fuel`. | Livraison CBG : 7 champs, 6 obligatoires, 1 prérempli. Distribution : fiche FC, 6 colonnes par plein plus 2 index. Mise en cuve : fiche FCL (20 champs) ou, depuis D-241, saisie directe sur téléphone (7 champs, 2 préremplis). | Flotte, cuves, livraisons CBG, coûts. | Trois entrées de menu pour une réception et une distribution. Pas de saisie directe d'un plein, l'opération la plus fréquente. Quantité du bon saisie deux fois si l'on passe par la fiche FCL. Terme CMUP. | Critique | « Donner du carburant » en un écran sur téléphone, sur le modèle de la mise en cuve de D-241 ; traçabilité et validation conservées. | `Fuel/PleinsView.tsx:47`, `Fuel/PagesLivraison.tsx:165`, `Fuel/StocksCarburantView.tsx:38`, `Terrain/TerrainView.tsx:203` ; parcours 4a, 4b, 4c |
| Dépenses et recettes | Coûts, budgets, factures CBG, factures Neemba, paiements, recouvrement. Écriture : `admin`, `director`, `accountant`, `contract_manager`. | Coût : 11 champs, 4 obligatoires. Facture Neemba : 13 champs, 7 obligatoires. Réconciliation : 6 champs. La facture CBG naît de la réconciliation. | Contrats, voyages validés, pesée, kilométrage. | 11 entrées dans la section. Vocabulaire : réconciliation, recouvrement, engagements, avoir. « Paiement fournisseur » n'a pas de création directe. | Majeur | Regrouper par flux : « Ce que CBG nous doit », « Ce que nous devons ». | `Costs/FormulaireCout.tsx`, `Contrats/FormulaireFactureNeemba.tsx`, `Facturation/FormulaireReconciliation.tsx` ; tableau 4.1 |
| Contrôles et validations | Séparer la saisie de sa validation. Approbation des voyages : `admin`, `director`. | Valider ou renvoyer une fiche (motif), confirmer une étape de tablette, décider une ligne de réconciliation, valider un mouvement de carburant. | Tous les modules de saisie. | Cinq endroits. 16 états de fiche. Une saisie « ne compte pas » tant qu'elle n'est pas validée : difficile à comprendre sans explication. | Majeur | Une seule boîte « À valider », triée par urgence, avec la décision en un geste. Aucun contrôle supprimé. | `Fiches/cycleFiche.ts:9`, `Fiches/socle/SaisieFiche.tsx:242`, `Notifications/MesValidationsView.tsx` |
| Rapports et statistiques | Rapports journaliers, mensuels, analyses. Lecture : rôles ayant `reports`. | 4 onglets dans Rapports ; analyses de la flotte, coût par engin, cycles, prévisions (D-244). | Toutes les données validées. | Huit entrées dans « Pilotage ». Mentions de source techniques sous chaque chiffre. | Mineur | Garder ; déplacer en niveau « gestion » ; replier les mentions de source. | `routes/RouteurApp.tsx` (onglets de `reports`) ; tableau 6.1 |
| Utilisateurs et permissions | Comptes, rôles, droits par module, sites, délégations. `admin`. | Compte : 9 champs à l'ouverture, 6 obligatoires ; motif à chaque changement. Droit par module : lecture, écriture, aucun. | Rôles, sites, organisation. | Libellés « Site d'affectation (D-038) », « Motif du périmètre global », « Photo URL ». Les droits fins existent et doivent rester à la main de l'administrateur du client. | Mineur | Garder les capacités ; reformuler les libellés. | `Settings/PageCompte.tsx:273`, `Settings/AdminSettingsView.tsx:62` |
| Paramètres et configurations | Sites, shifts, plans, délais, référentiels, versions. `admin`, `director`, `contract_manager`. | 7 entrées au menu, 9 pages derrière « Paramètres ». | Tous les modules. | « Shifts », « Infrastructures et fermetures », « Plans de site » sont visibles par un chauffeur (droit `trips`). | Mineur | Niveau 3, replié ; ne montrer aux rôles de terrain que ce qu'ils utilisent. | `routes/catalogue.ts` (section admin) ; tableau 2.3 |
| Fonctionnalités mobiles | Web adaptatif pour l'agent connecté ; application Android pour la tablette du camion. | Voir section 6. | Voyages, fiches, pièces jointes, file hors connexion. | Web : cibles petites, grilles à défilement horizontal, sauf les trois écrans de saisie de terrain de D-241 (une colonne, cibles de 48 px). Android : boutons larges, mais chaque étape est à confirmer par le bureau. | Critique | Parcours de terrain conçus d'abord pour le téléphone, en généralisant le gabarit de D-241. | Tableaux 4.1 et 6.1 ; `Terrain/TerrainView.tsx:30` ; `android/.../coeur/Profils.kt:33` |
| Notifications et alertes | Signaler ce qui attend une décision. Tous. | Deux pastilles (validations, alertes), bloc « À traiter », Centre des décisions. | Mes validations, alertes calculées par le serveur. | La cloche mène à une page refusée pour deux rôles. « Notifications » et « Mes validations » sont le même écran. L'envoi hors de l'application (SMS, courriel) n'a pas été recherché dans cette phase. | Majeur | Une seule boîte, lisible par chaque rôle, avec l'action attendue. | `Layout/TopBar.tsx:245`, `routes/RouteurApp.tsx:211` ; parcours N |

---

## 4. Formulaires

### 4.1 Formulaires rendus et mesurés (téléphone, 375 x 812)

Mesuré : chaque formulaire est ouvert sur le front réel, compte `admin`. Les
champs sont ceux affichés à l'ouverture. « Marqués obligatoires » = signalés
comme tels à l'écran (astérisque ou attribut). Pour une fiche, le gabarit est
le vrai gabarit lu dans la base rejouée, et la grille est celle que l'écran
propose à l'ouverture (une à trois lignes) : une feuille pleine en compte
davantage (4.3).

<!-- debut:formulaires-rendus -->
| Formulaire (adresse) | Champs à l'ouverture | Marqués obligatoires | Préremplis | Listes | Cases | Lignes de grille affichées | Hauteur (écrans de 812 px) | Cibles sous 44 px / cibles | Défilement horizontal |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Nouveau voyage `/operations/voyages/nouveau` | 8 | 3 | 1 | 6 | 0 | - | 1,2 | 9 / 10 | non |
| Affectation modifiée (Dispatch) `/operations/dispatch/t2/modifiee` | 4 | 1 | 3 | 3 | 0 | - | 0,9 | 4 / 5 | non |
| Étape du voyage (arrivée au chargement) `/operations/voyages/t4/etape` | 2 | 1 | 1 | 0 | 0 | - | 0,5 | 3 / 4 | non |
| Fiche de rotation FR (saisie) (FR v3) `/operations/voyages/fiche/saisir` | 13 | 0 | 1 | 1 | 0 | 1 | 1,5 | 16 / 17 | oui, x 4 |
| Relevé de pesée de l'agent FCBG (saisie) (FCBG v3) `/operations/pesee/fiche/saisir` | 33 | 0 | 1 | 0 | 2 | 3 | 2 | 37 / 38 | oui, x 3,5 |
| Relevé kilométrique FKM (saisie) (FKM v3) `/operations/kilometrage/fiche/saisir` | 15 | 0 | 1 | 3 | 0 | 3 | 1,6 | 18 / 19 | oui, x 1,8 |
| Pointage des engins FP (saisie) (FP v3) `/flotte/engins/fiche/saisir` | 27 | 0 | 1 | 0 | 0 | 3 | 1,6 | 30 / 31 | oui, x 3,7 |
| Distribution de carburant FC (saisie) (FC v3) `/carburant/distribution/fiche/saisir` | 23 | 0 | 1 | 0 | 3 | 3 | 2 | 27 / 28 | oui, x 2,4 |
| Fiche de distribution FC (impression) `/carburant/distribution/fiche/imprimer` | 4 | 3 | 1 | 2 | 0 | - | 0,9 | 5 / 5 | non |
| Livraison de carburant CBG `/carburant/livraisons/nouveau` | 7 | 6 | 1 | 2 | 0 | - | 0,9 | 9 / 9 | non |
| Réception en cuve sur le terrain (D-241) `/carburant/terrain` | 7 | 0 | 2 | 3 | 0 | - | 1,6 | 4 / 10 | oui, x 1,1 |
| Réception en cuve FCL (saisie) (FCL v2) `/carburant/cuves/fiche/saisir` | 20 | 5 | 1 | 0 | 5 | - | 2,4 | 21 / 23 | non |
| Immobilisation FIMM (saisie) (FIMM v3) `/maintenance/immobilisations/fiche/saisir` | 18 | 2 | 1 | 0 | 9 | - | 2,1 | 19 / 21 | non |
| Ordre de travail `/maintenance/ordres/nouveau` | 14 | 3 | 2 | 5 | 0 | - | 1,8 | 15 / 16 | non |
| Déclarer un problème `/operations/evenements/nouveau` | 4 | 3 | 1 | 2 | 0 | - | 0,8 | 5 / 6 | non |
| Signaler une panne à l'atelier `/maintenance/demandes/nouveau` | 6 | 5 | 1 | 3 | 1 | - | 1,2 | 3 / 9 | non |
| Ouvrir un poste `/operations/postes/nouveau` | 4 | 3 | 1 | 2 | 0 | - | 0,7 | 5 / 6 | non |
| Coût `/finance/couts/nouveau` | 11 | 4 | 1 | 6 | 0 | - | 1,5 | 13 / 13 | non |
| Facture Neemba `/finance/factures-neemba/nouveau` | 13 | 7 | 1 | 4 | 0 | - | 1,7 | 17 / 17 | non |
| Réconciliation `/finance/rapprochements/nouveau` | 6 | 4 | 1 | 4 | 0 | - | 0,9 | 8 / 8 | non |
| Véhicule ou engin `/flotte/engins/nouveau` | 9 | 4 | 0 | 2 | 0 | - | 1,3 | 11 / 11 | non |
| Chauffeur `/flotte/chauffeurs/nouveau` | 17 | 7 | 2 | 3 | 0 | - | 2,3 | 18 / 19 | non |
| Bon de commande `/achats/commandes/nouveau` | 9 | 2 | 1 | 3 | 0 | 1 | 1,3 | 12 / 12 | non |
| Objectif de production `/operations/planification/nouveau` | 9 | 3 | 1 | 2 | 0 | - | 1,4 | 10 / 11 | non |
| Compte utilisateur `/admin/utilisateurs/nouveau` | 9 | 6 | 2 | 3 | 1 | - | 1,3 | 12 / 12 | non |

Sur ces 25 formulaires rendus : 292 champs à l'ouverture, 72 marqués obligatoires, 30 préremplis (10 %) ; 331 cibles sous 44 px sur 360 (92 %).
<!-- fin:formulaires-rendus -->

### 4.2 Adresses de création qui n'ouvrent pas de formulaire

<!-- debut:formulaires-non-rendus -->
| Adresse ouverte | Ce que l'écran affiche | Motif |
| --- | --- | --- |
| Immobilisation (ancienne déclaration directe) `/maintenance/immobilisations/nouveau` | Déclarer une immobilisation | aucun formulaire a cette adresse : « ← Immobilisations Déclarer une immobilisation Les immobilisations se déclarent par la fiche FIMM : Imprimer, puis Saisir une fiche. L'engin n'est arrêté qu'à la » |
| Paiement fournisseur `/finance/paiements/nouveau` | Bon à payer | aucun formulaire a cette adresse : « Accueil Contrats et finance Paiements fournisseurs Bon à payer Bon à payer Pièce payable non précisée : ouvrez le bon à payer depuis la liste des pièces payable » |
<!-- fin:formulaires-non-rendus -->

### 4.3 Fiches : ce que l'on recopie du papier

Lu dans la base rejouée (`public.v_fiches_gabarits`). « Feuille pleine » =
colonnes multipliées par les lignes prévues, plus les relevés et le formulaire.

<!-- debut:gabarits -->
| Fiche | Nom | Colonnes à saisir par ligne | Lignes de la feuille | Champs de relevé | Champs de formulaire | Marqués obligatoires dans le gabarit | Cases à recopier pour une feuille pleine | Libellés |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| FACC v3 | Rapport d'accident | - | - | - | 11 | 4 | 11 | Date et heure de l'accident ; Lieu précis ; Engin impliqué (immatriculation) ; Chauffeur (nom) ; Circonstances (déroulé des faits) ; Tiers impliqués (nom, véhicule, assurance) ; Blessés (nombre, noms, nature des blessures) ; Dégâts matériels constatés ; Mesures immédiates prises ; Témoins (nom, contact) ; Gravité |
| FAV v3 | Contrôle avant utilisation | 3 | 4 | 4 | - | 2 | 16 | Point de contrôle ; Résultat ; Observation (obligatoire si non conforme) |
| FC v3 | Distribution de carburant | 6 | 14 | 2 | - | 0 | 86 | Heure ; Engin (immatriculation) ; Chauffeur ou opérateur ; Compteur (km) ou horamètre (h) ; Litres ; Signature du bénéficiaire |
| FCBG v3 | Relevé de pesée de l'agent KOGON | 9 | 16 | 3 | - | 0 | 147 | Heure de pesée ; Immatriculation ; Chauffeur (si connu) ; N° ticket CBG ; Brut (t) ; Tare (t) ; Net (t) ; Observation ; Anomalie déclarée |
| FCL v2 | Livraison CBG et réception en cuve | - | - | - | 13 | 6 | 13 | N° du bon de livraison CBG ; Camion-citerne CBG (immatriculation) ; Chauffeur CBG (nom) ; Date et heure de la réception ; Scellés intacts à l'arrivée ; Litres annoncés sur le bon ; Jauge de la cuve avant dépotage (L) ; Jauge de la cuve après dépotage (L) ; Température (°C), si notée ; Mesure des litres reçus ; Litres mesurés reçus en cuve ; Litres acceptés ; Motif de l'écart (si litres mesurés ou acceptés différents du bon) |
| FCS v3 | Clôture et passation de poste | - | - | - | 9 | 1 | 9 | Événements du poste (heure, nature, engin) ; Engins immobilisés en fin de poste (immatriculation, cause) ; Consignes pour le poste suivant (même « rien à signaler ») ; Rapport du chef de poste ; Voyages non terminés à la clôture : motif ; Chef de poste sortant (nom) ; Signature du chef de poste sortant ; Chef de poste entrant (nom) ; Signature du chef de poste entrant (passation reçue) |
| FDEM v3 | Demande de matériel ou d'approvisionnement | 6 | 10 | 2 | - | 3 | 62 | Article (code ou désignation) ; Quantité ; Unité ; Engin concerné ; Besoin ou motif ; Délai souhaité |
| FER v2 | Écart de rotation | 6 | 6 | 5 | - | 2 | 41 | Heure du constat ; Type d'écart ; Prévu ou déclaré ; Constaté ; Observation ; Pièce (n° de ticket, bon, photo) |
| FEV v2 | Constat d'événement | 8 | 6 | - | - | 5 | 48 | Heure ; Catégorie ; Lieu ; Engin ; Chauffeur (nom) ; Description ; Gravité ; Mesure immédiate prise |
| FIMM v3 | Immobilisation | - | - | - | 8 | 4 | 8 | Date et heure du début de l'arrêt ; Cause ; Imputation ; Constat : panne, symptôme ou motif de l'arrêt ; Lieu de l'arrêt ; Compteur (km) ou horamètre (h) à l'arrêt ; Référence Neemba (si connue) ; Signalé par (conducteur ou opérateur) |
| FINV v3 | Inventaire de magasin | 4 | 20 | 1 | - | 2 | 81 | Article (code) ; Lot ou n° de série (article suivi) ; Quantité comptée ; Observation |
| FJC v2 | Inventaire de cuve | - | - | - | 7 | 3 | 7 | Date et heure de la mesure ; Méthode ; Hauteur lue (cm) ; Volume mesuré (L) ; Température (°C), si notée ; Index de la pompe au moment de la mesure ; Distribution arrêtée pendant la mesure |
| FKM v3 | Relevé kilométrique hors rotation | 4 | 8 | - | - | 3 | 32 | Heure ; Compteur (km) ; Contexte ; Observation |
| FM v3 | Demande d'intervention à Neemba | - | - | - | 6 | 3 | 6 | Date et heure de la demande ; Canal ; Interlocuteur Neemba joint ; Panne constatée et intervention demandée ; Référence Neemba de la demande (n° d'appel ou de ticket) ; Délai contractuel de prise en charge (h), s'il est fixé au contrat |
| FP v3 | Pointage d'engin | 8 | 5 | - | - | 0 | 40 | Opérateur ; Index horamètre début (h) ; Index horamètre fin (h) ; Heures productives (si notées) ; Arrêt : début ; Arrêt : fin ; Cause de l'arrêt ; Observations |
| FPM v2 | Mouvement de pneu | 10 | 8 | - | - | 3 | 80 | Heure ; N° du pneu lu (code SIGTB ou série) ; Mouvement ; Engin ; Position (montage : posée ; permutation : nouvelle) ; Km ou horamètre relevé ; Sculpture (mm) ; État au démontage ; Rechapeur ; Motif |
| FPN v3 | Inspection pneumatique | 10 | 4 | 3 | - | 1 | 43 | Position ; N° du pneu lu (code SIGTB ou série) ; Sculpture ext. (mm) ; Sculpture centre (mm) ; Sculpture int. (mm) ; Pression (bar) ; Température (°C) ; Constat ; Gravité du constat ; Recommandation |
| FPR v2 | Feuille de présence du poste | 8 | 20 | - | - | 1 | 160 | Nom et prénom ; Fonction ; Heure d'arrivée ; Heure de départ ; Absent ; Motif d'absence ; Remplace (nom) ; Signature |
| FR v3 | Rotations camion | 10 | 3 | - | - | 0 | 30 | Voyage ; Départ à vide ; Arrivée chargement ; Départ chargé ; Arrivée dépôt ; Déchargement ; Compteur départ (km) ; Compteur arrivée (km) ; N° ticket CBG ; Observations |
| FRE v3 | Réception de commande | 5 | 12 | 3 | - | 1 | 63 | Article (code ou désignation du bon) ; Quantité reçue ; Quantité refusée ; Motif du refus ; Lots, n° de série ou n° des pneus |
| FRET v3 | Remise en service | - | - | - | 10 | 0 | 10 | Date et heure de fin des travaux ; Compteur (km) ou horamètre (h) à la remise ; Essais réalisés ; Pièces remplacées ; Réserves éventuelles ; Décision ; Technicien Neemba (nom) ; Signature du technicien Neemba ; Chef de maintenance (nom) ; Visa du chef de maintenance |
| FRS v2 | Retour en stock | 8 | 10 | 1 | - | 4 | 81 | Article (code) ; Quantité ; Sortie d'origine (n° FST et ligne, ou n° de mouvement) ; État de l'article ; Engin d'origine ; Lots ou n° de série ; Rapporté par (nom) ; Signature |
| FST v3 | Sortie de stock | 9 | 12 | 1 | - | 2 | 109 | Heure ; Article (code) ; Quantité ; Engin destinataire ; Ordre de travail ; Réservation (n°) ; Remis à (nom) ; Lots ou n° de série ; Signature du receveur |
| FTC v2 | Transfert entre cuves | 7 | 6 | - | - | 3 | 42 | Heure ; Cuve destination (code) ; Index pompe début ; Index pompe fin ; Litres transférés ; Visa du receveur ; Observation |
| FTR v3 | Transfert entre magasins | 4 | 12 | 2 | - | 2 | 50 | Article (code) ; Quantité ; Lots ou n° de série ; Observation |

25 gabarits. Source : base rejouee dans un conteneur jetable (scripts/rejeu-migrations.sh) ; bilan du rejeu : 197 passent, 0 echouent ; depot : 197 fichiers de migration, dernier 20270114090000_previsions_optimisation.sql, commit 05c6cbc ; vue public.v_fiches_gabarits.
<!-- fin:gabarits -->

### 4.4 Comptage statique de tous les formulaires

Compté dans le code, règles en tête de `scripts/compter-formulaires.mjs`. Les
30 composants les plus chargés ; un composant d'action regroupe les champs de
toutes ses variantes, d'où des totaux supérieurs à ce qu'un écran montre.

<!-- debut:formulaires-statique -->
| Composant | Fichier:ligne | Champs | Obligatoires | Conditionnels | Libellés citant une donnée déjà connue |
| --- | --- | --- | --- | --- | --- |
| TerrainCarburantView | src/components/Terrain/TerrainView.tsx:148 | 18 | 0 | 18 | 4 (date ou heure, trajet) |
| ActionSurPneu | src/components/Pneus/ActionPneu.tsx:68 | 16 | 7 | 1 | 2 (trajet, site) |
| ActionFournisseurVue | src/components/Suppliers/ActionFournisseur.tsx:27 | 15 | 5 | 2 | 4 (voyage ou mission, date ou heure) |
| FormulaireOrdre | src/components/Maintenance/FormulaireOrdre.tsx:26 | 14 | 3 | 0 | 3 (camion ou engin, site, date ou heure) |
| FormulaireFactureNeemba | src/components/Contrats/FormulaireFactureNeemba.tsx:21 | 13 | 6 | 1 | 4 (contrat, date ou heure, camion ou engin) |
| PageCompte | src/components/Settings/PageCompte.tsx:91 | 13 | 7 | 5 | 1 (site) |
| FormulaireContrat | src/components/Contrats/Formulaires.tsx:99 | 12 | 6 | 0 | 1 (date ou heure) |
| FormulaireRegle | src/components/Decisions/ReglesControle.tsx:171 | 12 | 0 | 0 | 2 (trajet, site) |
| FormulaireBon | src/components/Purchases/FormulaireBon.tsx:28 | 12 | 2 | 4 | 0 (aucun) |
| FormulaireCout | src/components/Costs/FormulaireCout.tsx:18 | 11 | 4 | 0 | 3 (date ou heure, site, camion ou engin) |
| SaisieFiche | src/components/Fiches/socle/SaisieFiche.tsx:126 | 11 | 1 | 10 | 0 (aucun) |
| FormulaireConfiguration | src/components/Pneus/FormulairesPneu.tsx:232 | 11 | 3 | 1 | 1 (camion ou engin) |
| ActionConsultationVue | src/components/Suppliers/ActionConsultation.tsx:24 | 11 | 5 | 2 | 0 (aucun) |
| PageDocumentVehicule | src/components/Documents/PageDocumentVehicule.tsx:30 | 10 | 4 | 1 | 3 (camion ou engin, voyage ou mission, date ou heure) |
| ChefPosteView | src/components/Postes/ChefPosteView.tsx:68 | 10 | 0 | 10 | 2 (shift ou poste) |
| PreparationFiches | src/components/Fiches/ListeFiches.tsx:188 | 9 | 4 | 4 | 5 (date ou heure, site, shift ou poste, camion ou engin) |
| ActionInterventionVue | src/components/Maintenance/ActionIntervention.tsx:32 | 9 | 5 | 0 | 1 (date ou heure) |
| FormulairePlanning | src/components/Maintenance/FormulairePlanning.tsx:22 | 9 | 3 | 0 | 2 (camion ou engin, date ou heure) |
| FormulaireObjectif | src/components/Planning/PagesObjectif.tsx:106 | 9 | 3 | 0 | 2 (date ou heure, site) |
| TerrainMagasinView | src/components/Terrain/TerrainView.tsx:274 | 9 | 0 | 5 | 3 (camion ou engin, date ou heure) |
| TerrainPneusView | src/components/Terrain/TerrainView.tsx:377 | 9 | 0 | 9 | 3 (site, camion ou engin, date ou heure) |
| ActionContrat | src/components/Contrats/ActionContrat.tsx:26 | 8 | 7 | 1 | 2 (date ou heure) |
| EvaluationLoueurView | src/components/Contrats/EvaluationLoueurView.tsx:26 | 8 | 3 | 6 | 2 (contrat, date ou heure) |
| PageComite | src/components/Contrats/PageComite.tsx:20 | 8 | 4 | 1 | 3 (contrat, date ou heure) |
| FormulaireBudget | src/components/Finance/FormulaireBudget.tsx:20 | 8 | 6 | 1 | 1 (site) |
| NouveauVoyage | src/components/Trips/NouveauVoyage.tsx:19 | 8 | 3 | 0 | 7 (date ou heure, shift ou poste, trajet, camion ou engin, chauffeur) |
| PageNouveauScenario | src/components/Dispatch/PanneauSimulation.tsx:104 | 7 | 0 | 1 | 4 (site, date ou heure, shift ou poste, trajet) |
| ActionReconciliation | src/components/Facturation/ActionReconciliation.tsx:21 | 7 | 5 | 1 | 0 (aucun) |
| ActionCreance | src/components/Facturation/DetailCreance.tsx:112 | 7 | 1 | 0 | 1 (date ou heure) |
| FormulaireLivraison | src/components/Fuel/PagesLivraison.tsx:161 | 7 | 6 | 0 | 2 (date ou heure, site) |

Ensemble du code : 99 composants de formulaire, 520 champs dont 193 obligatoires ; 13 formulaires de plus de 10 champs.
<!-- fin:formulaires-statique -->

### 4.5 Champs déjà connus du système et redemandés

Le mandat (5.3) cite ce que le système doit réutiliser : camion, conducteur,
mission, trajet, site, date et heure, client, contrat. Constats qualifiés à
la lecture du code, après le signalement par mot-clé du tableau 4.4 :

| Formulaire | Champ redemandé | Ce que le système sait déjà | Preuve |
| --- | --- | --- | --- |
| Nouveau voyage | Origine, destination | Le site courant choisi dans la barre du haut ; les trajets des voyages précédents. | `Trips/NouveauVoyage.tsx:34` |
| Nouveau voyage | Shift | Le poste ouvert du jour. | `Trips/NouveauVoyage.tsx:34` |
| Livraison de carburant | Site | Le site courant ; le site des cuves. | `Fuel/PagesLivraison.tsx:165` |
| Livraison de carburant | Devise du prix | La devise de la livraison précédente ou du contrat. | `Fuel/PagesLivraison.tsx:165` |
| Impression de la fiche FC | Poste (shift), cuve | Le poste ouvert ; la cuve unique du site quand il n'y en a qu'une. | `Fuel/ImpressionFicheCarburant.tsx:77` |
| Déclarer un problème | Camion | Le camion du voyage ou de la fiche d'où l'on vient. | `Evenements/DeclarerProbleme.tsx:31` |
| Fiche FR | Les quatre heures d'étape de chaque rotation | Les étapes déjà horodatées du voyage (écran ou tablette). | `Fiches/socle/SaisieFiche.tsx:51` ; gabarit FR |
| Fiche FCL | Litres annoncés sur le bon, numéro du bon | La livraison CBG déjà enregistrée. | gabarit FCL ; `Fuel/PagesLivraison.tsx:215` |

Bons exemples à généraliser : la mise en cuve sur le terrain (D-241) préremplit
la date et la méthode, ne propose que les livraisons pas encore reçues et
affiche le volume du bon (`Terrain/TerrainView.tsx:203`) ; l'heure de l'étape
du voyage est préremplie à l'instant présent (`Operations/EtapeVoyage.tsx:56`) ; la décision d'affectation
reprend la recommandation dans ses trois listes (`Dispatch/FenetreDecision.tsx:71`) ;
la date du jour est préremplie partout.

### 4.6 Libellés des champs mesurés

<!-- debut:formulaires-libelles -->
- **Nouveau voyage** : Date prévue * [obligatoire] [prérempli] ; Shift ; Origine * [obligatoire] ; Destination * [obligatoire] ; Camion ; Chauffeur ; Chargeuse ou pelle ; Note
- **Affectation modifiée (Dispatch)** : Camion [prérempli] ; Chauffeur [prérempli] ; Chargeuse ou pelle [prérempli] ; Motif * [obligatoire]
- **Étape du voyage (arrivée au chargement)** : Heure réelle de l'événement * [obligatoire] [prérempli] ; Motif (facultatif)
- **Fiche de rotation FR (saisie)** : Numéro de la fiche [prérempli] ; Voyage ligne 1 ; Départ à vide ligne 1 ; Arrivée chargement ligne 1 ; Départ chargé ligne 1 ; Arrivée dépôt ligne 1 ; Déchargement ligne 1 ; Compteur départ (km) ligne 1 ; Compteur arrivée (km) ligne 1 ; N° ticket CBG ligne 1 ; Observations ligne 1 ; Observations générales ; Fichier à joindre
- **Relevé de pesée de l'agent FCBG (saisie)** : Numéro de la fiche [prérempli] ; Signature de l'agent KOGON ; Chef de poste (nom) ; Visa du chef de poste ; Heure de pesée ligne 1 ; Immatriculation ligne 1 ; Chauffeur (si connu) ligne 1 ; N° ticket CBG ligne 1 ; Brut (t) ligne 1 ; Tare (t) ligne 1 ; Net (t) ligne 1 ; Observation ligne 1 ; Anomalie déclarée ligne 1 ; Heure de pesée ligne 2 ; Immatriculation ligne 2 ; Chauffeur (si connu) ligne 2 ; N° ticket CBG ligne 2 ; Brut (t) ligne 2 ; Tare (t) ligne 2 ; Net (t) ligne 2 ; Observation ligne 2 ; Anomalie déclarée ligne 2 ; Heure de pesée ligne 3 ; Immatriculation ligne 3 ; Chauffeur (si connu) ligne 3 ; N° ticket CBG ligne 3 ; Brut (t) ligne 3 ; Tare (t) ligne 3 ; Net (t) ligne 3 ; Observation ligne 3 ; Anomalie déclarée ligne 3 ; Observations ; Fichier à joindre
- **Relevé kilométrique FKM (saisie)** : Numéro de la fiche [prérempli] ; Heure ligne 1 ; Compteur (km) ligne 1 ; Contexte ligne 1 ; Observation ligne 1 ; Heure ligne 2 ; Compteur (km) ligne 2 ; Contexte ligne 2 ; Observation ligne 2 ; Heure ligne 3 ; Compteur (km) ligne 3 ; Contexte ligne 3 ; Observation ligne 3 ; Observations ; Fichier à joindre
- **Pointage des engins FP (saisie)** : Numéro de la fiche [prérempli] ; Opérateur ligne 1 ; Index horamètre début (h) ligne 1 ; Index horamètre fin (h) ligne 1 ; Heures productives (si notées) ligne 1 ; Arrêt : début ligne 1 ; Arrêt : fin ligne 1 ; Cause de l'arrêt ligne 1 ; Observations ligne 1 ; Opérateur ligne 2 ; Index horamètre début (h) ligne 2 ; Index horamètre fin (h) ligne 2 ; Heures productives (si notées) ligne 2 ; Arrêt : début ligne 2 ; Arrêt : fin ligne 2 ; Cause de l'arrêt ligne 2 ; Observations ligne 2 ; Opérateur ligne 3 ; Index horamètre début (h) ligne 3 ; Index horamètre fin (h) ligne 3 ; Heures productives (si notées) ligne 3 ; Arrêt : début ligne 3 ; Arrêt : fin ligne 3 ; Cause de l'arrêt ligne 3 ; Observations ligne 3 ; Observations ; Fichier à joindre
- **Distribution de carburant FC (saisie)** : Numéro de la fiche [prérempli] ; Index pompe en début de poste ; Index pompe en fin de poste ; Heure ligne 1 ; Engin (immatriculation) ligne 1 ; Chauffeur ou opérateur ligne 1 ; Compteur (km) ou horamètre (h) ligne 1 ; Litres ligne 1 ; Signature du bénéficiaire ligne 1 ; Heure ligne 2 ; Engin (immatriculation) ligne 2 ; Chauffeur ou opérateur ligne 2 ; Compteur (km) ou horamètre (h) ligne 2 ; Litres ligne 2 ; Signature du bénéficiaire ligne 2 ; Heure ligne 3 ; Engin (immatriculation) ligne 3 ; Chauffeur ou opérateur ligne 3 ; Compteur (km) ou horamètre (h) ligne 3 ; Litres ligne 3 ; Signature du bénéficiaire ligne 3 ; Observations ; Fichier à joindre
- **Fiche de distribution FC (impression)** : Cuve source [obligatoire] ; Date * [obligatoire] [prérempli] ; Poste [obligatoire] ; Pompiste
- **Livraison de carburant CBG** : Référence livraison * [obligatoire] ; Date * [obligatoire] [prérempli] ; Site * [obligatoire] ; Bon / justificatif ; Quantité livrée (L) * [obligatoire] ; Prix facturé par litre, TTC * [obligatoire] ; Devise du prix * [obligatoire]
- **Réception en cuve sur le terrain (D-241)** : Livraison CBG (bon)Livraisons enregistrées et pas encore réceptionnées ; Cuve de réception ; Date et heure de réception [prérempli] ; Volume mesuré (L) ; Volume accepté (L)Au plus égal au volume mesuré. ; Méthode de mesure [prérempli] ; Motif de l'écartExigé si les volumes diffèrent du bon CBG.
- **Réception en cuve FCL (saisie)** : Numéro de la fiche [prérempli] ; N° du bon de livraison CBG * [obligatoire] ; Camion-citerne CBG (immatriculation) ; Chauffeur CBG (nom) ; Date et heure de la réception * [obligatoire] ; Scellés intacts à l'arrivée ; Scellés intacts à l'arrivée : observation ; Litres annoncés sur le bon * [obligatoire] ; Jauge de la cuve avant dépotage (L) ; Jauge de la cuve après dépotage (L) ; Température (°C), si notée ; Jauge ; Pige ; Compteur ; Autre ; Litres mesurés reçus en cuve * [obligatoire] ; Litres acceptés * [obligatoire] ; Motif de l'écart (si litres mesurés ou acceptés différents du bon) ; Observations ; Fichier à joindre
- **Immobilisation FIMM (saisie)** : Numéro de la fiche [prérempli] ; Date et heure du début de l'arrêt * [obligatoire] ; Panne ; Maintenance planifiée ; Pneumatique ; Accident ; Attente de pièce ; Autre ; Neemba (loueur) ; KOGON (exploitant) ; À déterminer ; Constat : panne, symptôme ou motif de l'arrêt * [obligatoire] ; Lieu de l'arrêt ; Compteur (km) ou horamètre (h) à l'arrêt ; Référence Neemba (si connue) ; Signalé par (conducteur ou opérateur) ; Observations ; Fichier à joindre
- **Ordre de travail** : Engin * [obligatoire] ; Intitulé * [obligatoire] ; Type * [obligatoire] ; Priorité [prérempli] ; Atelier [prérempli] ; Site ; Date prévue ; Compteur (km) ; Description ; Heures de main d'œuvre ; Coût main d'œuvre (GNF) ; Coût estimé (GNF) ; Coût réel constaté (GNF) ; Notes
- **Déclarer un problème** : Type de problème * [obligatoire] ; Camion * [obligatoire] ; Survenu le * [obligatoire] [prérempli] ; Description
- **Signaler une panne à l'atelier** : Camion * [obligatoire] ; Catégorie * [obligatoire] ; Gravité * [obligatoire] ; Constaté le * [obligatoire] [prérempli] ; Description * [obligatoire] ; Le camion ne peut plus rouler
- **Ouvrir un poste** : Date * [obligatoire] [prérempli] ; Shift * [obligatoire] ; Site * [obligatoire] ; Consignes complémentaires
- **Coût** : Date * [obligatoire] [prérempli] ; Description * [obligatoire] ; Montant TTC * [obligatoire] ; Devise * [obligatoire] ; Catégorie ; Site ; Engin ; Référence de la pièce ; Mode de paiement ; Reprend une pièce du circuit fournisseur ; Notes
- **Facture Neemba** : Contrat * [obligatoire] ; N° de facture * [obligatoire] ; Date * [obligatoire] ; Période du * [obligatoire] ; au * [obligatoire] ; Montant HT facturé * [obligatoire] ; Ligne 1 engin ; Ligne 1 catégorie ; Ligne 1 quantité ; Ligne 1 unité [prérempli] ; Ligne 1 taux ; Ligne 1 montant [obligatoire] ; Ligne 1 libellé
- **Réconciliation** : Contrat client * [obligatoire] ; Mois * [obligatoire] [prérempli] ; Base de tonnage facturé * [obligatoire] ; Tolérance d'écart chargé / reçu (%) * [obligatoire] ; Site de départ ; Site d'arrivée
- **Véhicule ou engin** : Immatriculation * [obligatoire] ; Marque et modèle * [obligatoire] ; Type * [obligatoire] ; Capacité (t) * [obligatoire] ; Année ; Numéro de châssis ; Site d'affectation ; Expiration assurance ; Expiration visite technique
- **Chauffeur** : Nom complet * [obligatoire] ; ID Employé * [obligatoire] ; Téléphone ; Email ; Date de naissance ; Adresse ; Nom du contact ; Téléphone d'urgence ; Numéro de permis * [obligatoire] ; Catégorie * [obligatoire] [prérempli] ; Date d'expiration du permis * [obligatoire] ; Expiration certificat médical ; Date d'embauche * [obligatoire] ; Type de contrat * [obligatoire] [prérempli] ; Salaire de base (GNF) ; Site d'affectation ; Notes
- **Bon de commande** : Fournisseur * [obligatoire] ; Dépôt de livraison * [obligatoire] ; Livraison prévue ; Taxes (GNF) [prérempli] ; Note ; Article ligne 1 ; Désignation ligne 1 ; Quantité ligne 1 ; Prix ligne 1
- **Objectif de production** : Date * [obligatoire] [prérempli] ; Site de chargement * [obligatoire] ; Portée ; Objectif (tonnes) * [obligatoire] ; Voyages visés ; Camions prévus ; Chargeuses et pelles prévues ; Motif (obligatoire si un objectif a déjà existé à cette date) ; Note
- **Compte utilisateur** : Email * [obligatoire] ; Mot de passe * [obligatoire] ; Nom complet * [obligatoire] ; Téléphone ; Photo URL ; Rôle * [obligatoire] [prérempli] ; Département * [obligatoire] [prérempli] ; Site d'affectation (D-038) * [obligatoire] ; Compte global (lit tous les sites)
<!-- fin:formulaires-libelles -->

---

## 5. Parcours mesurés (section 10 du mandat)

Mesuré par `e2e/mesure-parcours.spec.ts`. Chaque parcours part de l'ouverture
de SIGTB (arrivée sur Mon travail) avec un compte du rôle indiqué, dont les
droits sont ceux de la matrice réelle. Les gestes sont comptés dans la page :
un clic est un événement `click` réel, un champ saisi est un champ distinct
ayant reçu une frappe, une liste est une liste déroulante changée, un
changement d'écran est un changement d'adresse (un onglet de fiche n'en est pas
un). Geste = clic + champ + liste + fichier + touche de raccourci. Sur
téléphone, une liste demande en réalité deux touchers : elle est comptée pour
un. Deux exécutions consécutives ont donné les mêmes compteurs.

<!-- debut:parcours -->
| N° | Variante | Rôle | Écran | Exécuté jusqu'au bout | Clics | Champs saisis | Listes | Fichiers | Touches | Changements d'écran | Gestes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1a | menu, recommandation acceptée | operations_manager | 1440 x 900 | oui | 5 | 0 | 0 | 0 | 0 | 4 | 5 |
| 1b | menu, camion choisi à la main | operations_manager | 1440 x 900 | oui | 6 | 1 | 1 | 0 | 0 | 6 | 8 |
| 1c | depuis Mon travail (tuiles et actions rapides seulement) | operations_manager | 1440 x 900 | non, voir ci-dessous | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 2a | menu, sur téléphone | logistician | 375 x 812 | oui | 11 | 1 | 0 | 1 | 0 | 8 | 13 |
| 2b | depuis Mon travail (tuile Rotations en cours), sur téléphone | logistician | 375 x 812 | oui | 10 | 1 | 0 | 1 | 0 | 8 | 12 |
| 3a | menu | fleet_manager | 1440 x 900 | oui | 3 | 0 | 1 | 0 | 0 | 3 | 4 |
| 3b | depuis Mon travail (espace Maintenance) | fleet_manager | 1440 x 900 | non, voir ci-dessous | 2 | 0 | 0 | 0 | 0 | 3 | 2 |
| 4a | menu | logistician | 1440 x 900 | oui | 12 | 11 | 4 | 0 | 0 | 8 | 27 |
| 4b | depuis Mon travail (espace Carburant) | logistician | 1440 x 900 | non, voir ci-dessous | 5 | 3 | 2 | 0 | 0 | 4 | 10 |
| 4c | depuis Mon travail, saisie sur le terrain (D-241), sur téléphone | logistician | 375 x 812 | oui | 3 | 2 | 2 | 0 | 0 | 2 | 7 |
| 5a | menu | accountant | 1440 x 900 | oui | 7 | 0 | 0 | 0 | 0 | 6 | 7 |
| 5b | depuis Mon travail (tuiles et actions rapides seulement) | accountant | 1440 x 900 | non, voir ci-dessous | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| N | rôle sans droit de lecture des rapports (chauffeur) | driver | 1440 x 900 | non, voir ci-dessous | 1 | 0 | 0 | 0 | 0 | 1 | 1 |
| R | chercher un camion par son immatriculation et l'ouvrir | operations_manager | 1440 x 900 | non, voir ci-dessous | 0 | 1 | 0 | 0 | 2 | 1 | 3 |
<!-- fin:parcours -->

Un parcours « non exécuté jusqu'au bout » n'est pas une panne de la mesure :
il s'arrête là où l'application n'offre pas de chemin, et le motif le dit.
Captures de fin de parcours : `docs/simplification/captures/parcours-<n°>.jpg`.

### Détail par parcours

<!-- debut:parcours-detail -->
**1a. 1. Responsable d'exploitation : camions disponibles, affecter un camion à une mission, suivre** (menu, recommandation acceptée ; rôle operations_manager ; 1440 x 900)

| Étape | Exécutée | Clics | Champs | Listes | Fichiers | Changements d'écran | Adresse atteinte |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Ouvrir SIGTB (arrivée sur Mon travail) | oui | 0 | 0 | 0 | 0 | 0 | / |
| 2. Menu : Dispatch | oui | 1 | 0 | 0 | 0 | 1 | /operations/dispatch |
| 3. Voir les camions disponibles (onglet Ressources du Dispatch) | oui | 1 | 0 | 0 | 0 | 1 | /operations/dispatch/ressources |
| 4. Affecter : revenir aux Affectations et accepter la recommandation du voyage | oui | 2 | 0 | 0 | 0 | 1 | /operations/dispatch |
| 5. Suivre : ouvrir le voyage affecté | oui | 1 | 0 | 0 | 0 | 1 | /operations/voyages/t1 |

Parcours exécuté jusqu'au bout.

**1b. 1. Responsable d'exploitation : camions disponibles, affecter un camion à une mission, suivre** (menu, camion choisi à la main ; rôle operations_manager ; 1440 x 900)

| Étape | Exécutée | Clics | Champs | Listes | Fichiers | Changements d'écran | Adresse atteinte |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Ouvrir SIGTB (arrivée sur Mon travail) | oui | 0 | 0 | 0 | 0 | 0 | / |
| 2. Menu : Dispatch | oui | 1 | 0 | 0 | 0 | 1 | /operations/dispatch |
| 3. Voir les camions disponibles (onglet Ressources du Dispatch) | oui | 1 | 0 | 0 | 0 | 1 | /operations/dispatch/ressources |
| 4. Affecter : Modifier, choisir le camion, motif obligatoire, enregistrer | oui | 3 | 1 | 1 | 0 | 3 | /operations/dispatch |
| 5. Suivre : ouvrir le voyage affecté | oui | 1 | 0 | 0 | 0 | 1 | /operations/voyages/t2 |

Parcours exécuté jusqu'au bout.

**1c. 1. Responsable d'exploitation : camions disponibles, affecter un camion à une mission, suivre** (depuis Mon travail (tuiles et actions rapides seulement) ; rôle operations_manager ; 1440 x 900)

| Étape | Exécutée | Clics | Champs | Listes | Fichiers | Changements d'écran | Adresse atteinte |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Ouvrir SIGTB (arrivée sur Mon travail) | oui | 0 | 0 | 0 | 0 | 0 | / |
| 2. Chercher sur Mon travail un accès à l'affectation (lien vers le Dispatch dans la page) | non | 0 | 0 | 0 | 0 | 0 | / |

Arrêt à l'étape « Chercher sur Mon travail un accès à l'affectation (lien vers le Dispatch dans la page) » : Aucune tuile ni action rapide de Mon travail ne mène à l'affectation d'un camion (Dispatch) : le menu reste obligatoire.

**2a. 2. Agent de terrain : choisir un camion, enregistrer un chargement, observation, justificatif** (menu, sur téléphone ; rôle logistician ; 375 x 812)

| Étape | Exécutée | Clics | Champs | Listes | Fichiers | Changements d'écran | Adresse atteinte |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Ouvrir SIGTB (arrivée sur Mon travail) | oui | 0 | 0 | 0 | 0 | 0 | / |
| 2. Menu : Voyages & Rotations | oui | 2 | 0 | 0 | 0 | 1 | /operations/voyages |
| 3. Choisir le camion : ouvrir son voyage du jour dans la liste | oui | 1 | 0 | 0 | 0 | 1 | /operations/voyages/t4 |
| 4. Étape du voyage : Arrivé au chargement | oui | 2 | 0 | 0 | 0 | 2 | /operations/voyages/t4 |
| 5. Étape du voyage : Début du chargement | oui | 2 | 0 | 0 | 0 | 2 | /operations/voyages/t4 |
| 6. Étape du voyage : Fin du chargement (avec observation) | oui | 2 | 1 | 0 | 0 | 2 | /operations/voyages/t4 |
| 7. Joindre un justificatif au voyage (onglet Documents et preuves) | oui | 2 | 0 | 0 | 1 | 0 | /operations/voyages/t4 |

Parcours exécuté jusqu'au bout.

**2b. 2. Agent de terrain : choisir un camion, enregistrer un chargement, observation, justificatif** (depuis Mon travail (tuile Rotations en cours), sur téléphone ; rôle logistician ; 375 x 812)

| Étape | Exécutée | Clics | Champs | Listes | Fichiers | Changements d'écran | Adresse atteinte |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Ouvrir SIGTB (arrivée sur Mon travail) | oui | 0 | 0 | 0 | 0 | 0 | / |
| 2. Mon travail : tuile Rotations en cours | oui | 1 | 0 | 0 | 0 | 1 | /operations/voyages |
| 3. Choisir le camion : ouvrir son voyage du jour dans la liste | oui | 1 | 0 | 0 | 0 | 1 | /operations/voyages/t4 |
| 4. Étape du voyage : Arrivé au chargement | oui | 2 | 0 | 0 | 0 | 2 | /operations/voyages/t4 |
| 5. Étape du voyage : Début du chargement | oui | 2 | 0 | 0 | 0 | 2 | /operations/voyages/t4 |
| 6. Étape du voyage : Fin du chargement (avec observation) | oui | 2 | 1 | 0 | 0 | 2 | /operations/voyages/t4 |
| 7. Joindre un justificatif au voyage (onglet Documents et preuves) | oui | 2 | 0 | 0 | 1 | 0 | /operations/voyages/t4 |

Parcours exécuté jusqu'au bout.

**3a. 3. Chef de parc : véhicules disponibles, pannes, interventions en cours** (menu ; rôle fleet_manager ; 1440 x 900)

| Étape | Exécutée | Clics | Champs | Listes | Fichiers | Changements d'écran | Adresse atteinte |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Ouvrir SIGTB (arrivée sur Mon travail) | oui | 0 | 0 | 0 | 0 | 0 | / |
| 2. Menu : Véhicules et engins | oui | 1 | 0 | 0 | 0 | 1 | /flotte/engins |
| 3. Filtrer les véhicules sur le statut | oui | 0 | 0 | 1 | 0 | 0 | /flotte/engins |
| 4. Menu : Immobilisations | oui | 1 | 0 | 0 | 0 | 1 | /maintenance/immobilisations |
| 5. Menu : Interventions Neemba | oui | 1 | 0 | 0 | 0 | 1 | /maintenance/interventions |

Parcours exécuté jusqu'au bout.

**3b. 3. Chef de parc : véhicules disponibles, pannes, interventions en cours** (depuis Mon travail (espace Maintenance) ; rôle fleet_manager ; 1440 x 900)

| Étape | Exécutée | Clics | Champs | Listes | Fichiers | Changements d'écran | Adresse atteinte |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Ouvrir SIGTB (arrivée sur Mon travail) | oui | 0 | 0 | 0 | 0 | 0 | / |
| 2. Mon travail : choisir l'espace Maintenance (compteurs des immobilisations et interventions visibles) | oui | 1 | 0 | 0 | 0 | 1 | /mon-travail |
| 3. Ouvrir la liste des pannes (tuile Immobilisations ouvertes) | oui | 1 | 0 | 0 | 0 | 1 | /maintenance/immobilisations |
| 4. Chercher sur Mon travail un accès aux véhicules disponibles | non | 0 | 0 | 0 | 0 | 1 | /mon-travail |

Arrêt à l'étape « Chercher sur Mon travail un accès aux véhicules disponibles » : Aucune tuile de Mon travail ne montre les véhicules disponibles : le menu (Flotte, Véhicules et engins) reste obligatoire.

**4a. 4. Responsable carburant : réception, distribution, stock** (menu ; rôle logistician ; 1440 x 900)

| Étape | Exécutée | Clics | Champs | Listes | Fichiers | Changements d'écran | Adresse atteinte |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Ouvrir SIGTB (arrivée sur Mon travail) | oui | 0 | 0 | 0 | 0 | 0 | / |
| 2. Menu : Livraisons et factures CBG | oui | 1 | 0 | 0 | 0 | 1 | /carburant/livraisons |
| 3. Réception : Nouvelle livraison, champs obligatoires, enregistrer | oui | 2 | 3 | 2 | 0 | 2 | /carburant/livraisons/l1 |
| 4. Menu : Distribution aux engins | oui | 1 | 0 | 0 | 0 | 1 | /carburant/distribution |
| 5. Distribution : imprimer la fiche FC (cuve, date, poste) | oui | 2 | 0 | 2 | 0 | 1 | /carburant/distribution/fiche/imprimer |
| 6. Distribution : saisir la fiche FC revenue du terrain (une ligne) | oui | 5 | 8 | 0 | 0 | 2 | /carburant/distribution/fiche/saisir |
| 7. Menu : Réceptions, cuves et inventaires | oui | 1 | 0 | 0 | 0 | 1 | /carburant/cuves |

Parcours exécuté jusqu'au bout.

Reste du parcours réel, non exécuté (compte dans le code) :
- Validation de la fiche FC par une autre personne que celle qui l'a saisie (compte différent) : 1 écran, 1 clic au minimum, motif obligatoire s'il y a un écart (SaisieFiche.tsx, bloc « Contrôle »).
- Réception en cuve : la livraison CBG enregistrée ci-dessus ne met pas le carburant en cuve. Deux chemins : la fiche FCL (imprimer, saisir, valider par une autre personne), ou la saisie directe sur téléphone ajoutée par D-241 (parcours 4c).
- Remise de la feuille au pompiste, remplissage et signature sur papier, retour de la feuille : hors application.

**4b. 4. Responsable carburant : réception, distribution, stock** (depuis Mon travail (espace Carburant) ; rôle logistician ; 1440 x 900)

| Étape | Exécutée | Clics | Champs | Listes | Fichiers | Changements d'écran | Adresse atteinte |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Ouvrir SIGTB (arrivée sur Mon travail) | oui | 0 | 0 | 0 | 0 | 0 | / |
| 2. Mon travail : choisir l'espace Carburant | oui | 1 | 0 | 0 | 0 | 1 | /mon-travail |
| 3. Réception : tuile Réception CBG, champs obligatoires, enregistrer | oui | 2 | 3 | 2 | 0 | 2 | /carburant/livraisons/l1 |
| 4. Revenir à Mon travail, espace Carburant, et y chercher un accès au stock des cuves | non | 2 | 0 | 0 | 0 | 1 | /mon-travail |

Arrêt à l'étape « Revenir à Mon travail, espace Carburant, et y chercher un accès au stock des cuves » : Aucune tuile de l'espace Carburant n'ouvre le stock des cuves (liste) : les tuiles ouvrent des saisies ; le menu reste obligatoire pour consulter le stock.

**4c. 4. Responsable carburant : réception, distribution, stock** (depuis Mon travail, saisie sur le terrain (D-241), sur téléphone ; rôle logistician ; 375 x 812)

| Étape | Exécutée | Clics | Champs | Listes | Fichiers | Changements d'écran | Adresse atteinte |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Ouvrir SIGTB (arrivée sur Mon travail) | oui | 0 | 0 | 0 | 0 | 0 | / |
| 2. Mon travail : choisir l'espace Carburant | oui | 1 | 0 | 0 | 0 | 1 | /mon-travail |
| 3. Tuile Saisie sur le terrain | oui | 1 | 0 | 0 | 0 | 1 | /carburant/terrain |
| 4. Réception en cuve : livraison, cuve, volumes, méthode, enregistrer | oui | 1 | 2 | 2 | 0 | 0 | /carburant/terrain |

Parcours exécuté jusqu'au bout.

Reste du parcours réel, non exécuté (compte dans le code) :
- La livraison CBG (référence, quantité, prix) doit avoir été enregistrée avant, dans « Livraisons et factures CBG » : mesurée au parcours 4a.
- La distribution aux engins n'a pas de saisie directe sur téléphone : elle reste par la fiche FC (parcours 4a).

**5a. 5. Responsable financier : activités facturables, justificatifs, rapprochements, clôtures** (menu ; rôle accountant ; 1440 x 900)

| Étape | Exécutée | Clics | Champs | Listes | Fichiers | Changements d'écran | Adresse atteinte |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Ouvrir SIGTB (arrivée sur Mon travail) | oui | 0 | 0 | 0 | 0 | 0 | / |
| 2. Menu : Réconciliation mensuelle | oui | 1 | 0 | 0 | 0 | 1 | /finance/rapprochements |
| 3. Activités facturables : ouvrir la réconciliation du mois, onglet Lignes | oui | 2 | 0 | 0 | 0 | 1 | /finance/rapprochements/r1 |
| 4. Menu : Pesée CBG | oui | 1 | 0 | 0 | 0 | 1 | /operations/pesee |
| 5. Justificatifs : espace E. Dossier de pesée | oui | 1 | 0 | 0 | 0 | 1 | /operations/pesee/dossier |
| 6. Rapprochements : espace C. Rapprochement | oui | 1 | 0 | 0 | 0 | 1 | /operations/pesee/rapprochement |
| 7. Menu : Contrôles et clôtures | oui | 1 | 0 | 0 | 0 | 1 | /operations/controles |

Parcours exécuté jusqu'au bout.

Reste du parcours réel, non exécuté (compte dans le code) :
- Clôture de la réconciliation : le lien « Clôturer » n'apparaît que lorsqu'aucune ligne ne reste à examiner (jeu de test : 1 ligne hors tolérance) ; décision motivée par ligne puis clôture (ActionReconciliation.tsx).
- Émission et signature de la facture (signature réservée au rôle director, D-029).

**5b. 5. Responsable financier : activités facturables, justificatifs, rapprochements, clôtures** (depuis Mon travail (tuiles et actions rapides seulement) ; rôle accountant ; 1440 x 900)

| Étape | Exécutée | Clics | Champs | Listes | Fichiers | Changements d'écran | Adresse atteinte |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Ouvrir SIGTB (arrivée sur Mon travail) | oui | 0 | 0 | 0 | 0 | 0 | / |
| 2. Chercher sur Mon travail un accès à la réconciliation, à la pesée ou aux clôtures | non | 0 | 0 | 0 | 0 | 0 | / |

Arrêt à l'étape « Chercher sur Mon travail un accès à la réconciliation, à la pesée ou aux clôtures » : Mon travail du rôle accountant ne mène qu'à 1 des 3 écrans du parcours (/finance/rapprochements) : aucun espace Finance, le menu reste obligatoire.

**N. Notifications : cloche des alertes de la barre du haut** (rôle sans droit de lecture des rapports (chauffeur) ; rôle driver ; 1440 x 900)

| Étape | Exécutée | Clics | Champs | Listes | Fichiers | Changements d'écran | Adresse atteinte |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Ouvrir SIGTB (arrivée sur Mon travail) | oui | 0 | 0 | 0 | 0 | 0 | / |
| 2. Cliquer la cloche des alertes | oui | 1 | 0 | 0 | 0 | 1 | /pilotage/controle |
| 3. Vérifier que la cloche ouvre un écran lisible par ce rôle | non | 0 | 0 | 0 | 0 | 0 | /pilotage/controle |

Arrêt à l'étape « Vérifier que la cloche ouvre un écran lisible par ce rôle » : La cloche, affichée à tous les rôles, ouvre la page « Accès non autorisé » pour ce rôle (le Centre des décisions exige la lecture du module reports).

**R. Raccourci : recherche globale (Ctrl K)** (chercher un camion par son immatriculation et l'ouvrir ; rôle operations_manager ; 1440 x 900)

| Étape | Exécutée | Clics | Champs | Listes | Fichiers | Changements d'écran | Adresse atteinte |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1. Ouvrir SIGTB (arrivée sur Mon travail) | oui | 0 | 0 | 0 | 0 | 0 | / |
| 2. Ctrl K, taper l'immatriculation, Entrée | oui | 0 | 1 | 0 | 0 | 1 | /flotte/engins |
| 3. Vérifier que la recherche ouvre la fiche du camion trouvé | non | 0 | 0 | 0 | 0 | 0 | /flotte/engins |

Arrêt à l'étape « Vérifier que la recherche ouvre la fiche du camion trouvé » : La recherche ouvre la liste du module (/flotte/engins), pas la fiche du camion trouvé : il faut le rechercher une seconde fois dans la liste.
<!-- fin:parcours-detail -->

### Lecture des cinq scénarios

**Scénario 1, responsable d'exploitation.** Le chemin le plus court pour
affecter est bon : menu, puis « Accepter » sur la recommandation, soit 2 clics
depuis l'accueil (les 5 clics du parcours 1a comprennent le détour par l'onglet
Ressources pour voir les camions disponibles et l'ouverture du voyage pour le
suivre). Les difficultés sont ailleurs : les camions disponibles sont sur une
autre sous-page que l'affectation ; choisir un camion précis exige un motif ;
Mon travail n'y mène pas ; sur téléphone, le bouton « Accepter » est loin sous
les indicateurs. Contrôles à conserver : habilitation du chauffeur, engin non
immobilisé, décision historisée.

**Scénario 2, agent de terrain.** Exécuté jusqu'au bout sur téléphone avec le
rôle `logistician`, faute de rôle de terrain en écriture. Le chargement
demande trois allers et retours entre la fiche du voyage et une page d'étape.
L'observation se met dans le champ « Motif » de la dernière étape, ce que rien
n'indique. Le justificatif se joint dans l'onglet « Documents et preuves »,
neuvième de quatorze, hors de l'écran sans défilement de la barre d'onglets.
Automatisations possibles : heure prise au toucher (déjà le cas), camion et
voyage déduits du poste ou de l'étiquette QR, photo dans le même geste.
Contrôles à conserver : ordre des étapes, heure réelle, pièce d'origine gardée.

**Scénario 3, chef de parc.** Trois listes dans deux sections du menu. Mon
travail, espace Maintenance, donne les trois compteurs en un clic : c'est le
meilleur résultat de la série. Il manque les véhicules disponibles, et l'espace
n'est pas celui affiché à l'arrivée pour ce rôle.

**Scénario 4, responsable carburant.** Le parcours le plus lourd. La réception
se fait en deux endroits (la livraison CBG pour le prix, la fiche FCL pour la
mise en cuve). La distribution passe par l'impression d'une fiche puis sa
recopie : pour une seule ligne, 8 champs. La validation par une autre personne
s'ajoute. Depuis D-241, la mise en cuve se fait aussi en saisie directe sur
téléphone : 7 gestes, deux listes et deux volumes (parcours 4c), à condition
que la livraison ait déjà été enregistrée. Le plein d'un engin n'a pas encore
cet écran. Contrôles à conserver : traçabilité de chaque mouvement, index de la
pompe, compteur de l'engin, signature, validation séparée. Ce qui peut
disparaître sans perte de contrôle : la recopie, si la saisie se fait au
moment du plein.

**Scénario 5, responsable financier.** Consultation seule : 7 clics et 6
changements d'écran pour voir les lignes facturables, les justificatifs, le
rapprochement et les clôtures, répartis entre « Contrats et finance » et
« Opérations ». Mon travail n'offre au comptable qu'une action (« Préparer une
réconciliation ») et l'espace Production. Contrôles à conserver : décision
motivée par ligne, clôture bloquée tant qu'une ligne reste à examiner,
signature de la facture réservée à la direction.

---

## 6. Mobile

### 6.1 Écrans des opérations quotidiennes sur téléphone (375 x 812)

Mesuré, compte `admin` pour ouvrir tous les écrans. Cible = lien, bouton,
onglet ou champ actif. Une case à cocher est mesurée avec son libellé quand
elle en a un. Seuil de 44 px : celui que demande le mandat ; 24 px : minimum
d'accessibilité courant.

<!-- debut:ecrans-mobile -->
| Écran | Lignes de données affichées | Hauteur (écrans) | Liens, boutons et champs | Cibles sous 44 px | dont sous 24 px | Zones à défilement horizontal | Plus grand défilement | Éléments coupés à droite | Onglets | Colonnes (max) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Mon travail | 0 | 3,3 | 27 | 10 | 0 | 1 | x 1,8 | 0 | 0 | 0 |
| Tableau de bord | 3 | 9,8 | 53 | 53 | 21 | 1 | x 1 | 2 | 0 | 5 |
| Mes validations | 0 | 1,4 | 2 | 2 | 0 | 0 | - | 0 | 0 | 0 |
| Dispatch | 2 | 4,2 | 52 | 28 | 2 | 1 | x 2 | 0 | 8 | 5 |
| Voyages & Rotations (liste) | 3 | 1,6 | 15 | 8 | 0 | 1 | x 2,7 | 0 | 0 | 10 |
| Voyage (fiche) | 0 | 3,1 | 33 | 33 | 8 | 1 | x 4,5 | 0 | 14 | 0 |
| Mon poste (chef de poste) (état vide sur le jeu de test) | 0 | 0,9 | 1 | 0 | 0 | 0 | - | 0 | 0 | 0 |
| Carte des événements | 0 | 1,9 | 10 | 10 | 2 | 0 | - | 3 | 0 | 0 |
| Postes de travail | 1 | 1,4 | 31 | 31 | 15 | 0 | - | 0 | 0 | 0 |
| Kilométrage | 3 | 1,7 | 13 | 13 | 0 | 1 | x 2,1 | 0 | 0 | 8 |
| Pesée CBG | 0 | 1,7 | 12 | 11 | 0 | 0 | - | 0 | 5 | 0 |
| Événements terrain | 0 | 1,3 | 38 | 38 | 27 | 0 | - | 0 | 0 | 0 |
| Contrôles et clôtures (état vide sur le jeu de test) | 0 | 0,9 | 2 | 0 | 0 | 0 | - | 0 | 0 | 0 |
| Véhicules et engins (liste) | 4 | 2,8 | 51 | 51 | 29 | 0 | - | 0 | 0 | 0 |
| Immobilisations | 2 | 2,3 | 34 | 34 | 18 | 0 | - | 0 | 0 | 4 |
| Interventions Neemba | 1 | 1,7 | 24 | 24 | 11 | 0 | - | 0 | 0 | 0 |
| Distribution aux engins | 0 | 2 | 29 | 23 | 13 | 0 | - | 0 | 0 | 0 |
| Livraisons et factures CBG | 1 | 2,3 | 28 | 22 | 10 | 0 | - | 0 | 0 | 0 |
| Réceptions, cuves et inventaires | 2 | 3 | 37 | 31 | 14 | 1 | x 1,8 | 0 | 0 | 7 |
| Carburant sur le terrain (D-241) | 0 | 1,6 | 10 | 4 | 0 | 1 | x 1,1 | 0 | 0 | 0 |
| Magasin sur le terrain (D-241) | 0 | 1,4 | 10 | 5 | 0 | 0 | - | 0 | 0 | 0 |
| Pneus sur le terrain (D-241) (état vide sur le jeu de test) | 0 | 0,9 | 1 | 1 | 0 | 0 | - | 0 | 0 | 0 |
| Réconciliation mensuelle | 1 | 1,2 | 20 | 20 | 8 | 0 | - | 0 | 0 | 0 |
| Facturation | 0 | 1 | 25 | 25 | 16 | 0 | - | 0 | 0 | 0 |
| Coûts | 0 | 1,4 | 21 | 21 | 12 | 0 | - | 0 | 0 | 0 |
| Rapports | 0 | 2 | 8 | 8 | 0 | 0 | - | 0 | 4 | 0 |
| Centre de pilotage | 0 | 1,6 | 15 | 15 | 1 | 0 | - | 0 | 7 | 0 |
| Prévisions et optimisation (D-244) (état vide sur le jeu de test) | 0 | 0,9 | 8 | 8 | 0 | 0 | - | 0 | 6 | 0 |

Sur ces 28 écrans : 610 liens, boutons et champs, dont 529 sous 44 px (87 %) et 207 sous 24 px ; 0 écran(s) où la page entière défile horizontalement ; 8 écran(s) avec au moins une zone à défilement horizontal ; 2 écran(s) avec du contenu coupé à droite. Barre du haut : 5 cibles dont 5 sous 44 px. Menu en tiroir : 88 cibles dont 88 sous 44 px, liste haute de 4,4 écrans.
<!-- fin:ecrans-mobile -->

Lecture :

- La hauteur standard des boutons et des champs est de 40 px
  (`src/components/ui/Fenetre.tsx:206` à `212`, classe `min-h-10` ; entrées du
  menu : `src/components/Layout/Sidebar.tsx:83`). Une part des cibles « sous
  44 px » est donc à 4 px du seuil ; le reste est franchement petit (cases de
  20 px des listes, liens dans le texte, filtres).
- Les tuiles de Mon travail font 72 px et passent le seuil : le composant
  existe déjà pour faire mieux (`src/components/MonTravail/EspacesMetier.tsx:31`).
  Les écrans les plus récents vont dans ce sens : « Signaler une panne à
  l'atelier » (3 cibles sur 9 sous 44 px) et les trois écrans de saisie de
  terrain de D-241 (aucune cible sous 40 px, `Terrain/TerrainView.tsx:30`).
- Aucun écran ne fait défiler la page entière horizontalement. Les tableaux et
  la barre d'onglets défilent dans leur bloc ; sur la fiche d'un voyage, la
  barre d'onglets fait 4,5 fois la largeur de l'écran.
- La colonne « lignes de données » dit sur combien de lignes de test l'écran a
  été mesuré. À 0, la liste était vide : les cibles comptées sont celles des
  filtres et des actions de l'écran, et une liste remplie en ajoute. « Mon
  poste » et « Contrôles et clôtures » sont mesurés en état vide : leurs chiffres
  ne sont pas représentatifs.
- Captures : `docs/simplification/captures/telephone-*.jpg`.

Points du mandat (section 7) non mesurables sans appareil ni utilisateur :
saisie à une main, lisibilité au soleil, prise de photo, rapidité réelle,
connexion faible. La prise de photo passe par un champ de fichier standard
(`src/components/ui/PiecesJointes.tsx`) ; une file hors connexion existe pour
une liste blanche de saisies (`src/lib/offline.ts:79`). Ni l'un ni l'autre n'a été
exercé ici.

### 6.2 Application Android (lecture du code, non exécutée)

Dossier `android/` (Kotlin, environ 10 000 lignes, paquet `gn.sigtb.terrain`).
Non modifié, non compilé, non lancé dans cette phase.

- **Ce que c'est.** Une tablette attachée à un camion. Elle écrit par un jeton
  d'appareil, pas par un compte ; le serveur fixe le camion, le chauffeur et
  le site (`coeur/Profils.kt:29`).
- **Trois profils d'accueil**, qui ne changent que les boutons affichés
  (`coeur/Profils.kt:33`) : chauffeur (14 boutons), pointeur (6), peseur (3).
- **Gros boutons en mots simples** (libellés du code, écrits sans accents) :
  « Je suis arrive au chargement », « Le chargement commence », « Je suis
  charge », « J'ai un arret », « Message au bureau », « Demander de l'aide » (`coeur/EtapesVoyage.kt:19`, `coeur/Profils.kt:4`). C'est le ton
  que le mandat demande pour toute l'application.
- **Ce qu'elle ne fait pas.** Une étape déclarée ne fait pas avancer le
  voyage : elle attend la confirmation du pointeur ou du chef d'exploitation
  (`coeur/EtapesVoyage.kt:14`). Chaque geste du chauffeur crée donc un geste au
  bureau (tuile « Étapes à confirmer »).
- **Collecte** : positions GPS, file d'envoi locale, reprise après coupure
  (`sync/`, `coeur/FileEnvoi.kt`), photos (`Photos.kt`).
- **Espace agent** : le bouton « Me connecter » ouvre l'application web dans le
  navigateur du téléphone (`coeur/EspaceAgent.kt:4`). L'agent qui a un compte
  travaille donc dans les écrans web mesurés en 6.1.

Ce que cela implique : la bonne expérience de terrain existe, mais seulement
pour la tablette du camion. L'agent connecté retombe sur des écrans conçus
pour l'ordinateur.

---

## 7. Vocabulaire

Compté dans le code : chaînes affichées (texte entre balises, libellés, aides,
titres) relevées dans l'arbre syntaxique de `src/`. C'est un minimum : les
textes produits par le serveur et les gabarits de fiches ne sont pas vus. Un
terme est compté une fois par chaîne qui le contient. Les propositions sont
des points de départ à faire valider par le client, dans ses mots.

<!-- debut:vocabulaire -->
| Terme affiché | Chaînes affichées qui le contiennent | Fichiers | Entrées de menu | Proposition en mots du métier |
| --- | --- | --- | --- | --- |
| immobilisation | 121 | 46 | Immobilisations | Engin à l'arrêt (panne) |
| rotation | 117 | 53 | Voyages & Rotations ; Charge par rotation | Voyage (un seul mot pour voyage et rotation) |
| serveur / fonction serveur | 112 | 85 | - | Le système (ne pas nommer la technique) |
| shift | 104 | 40 | Shifts | Poste (jour ou nuit) : un seul mot pour shift et poste |
| clôture / clôturer | 102 | 44 | Contrôles et clôtures | Fin de poste, fin de mois |
| écart | 94 | 39 | Anomalies et écarts | Différence constatée |
| journal (journal des événements, journalisé) | 83 | 58 | Journal des événements | Historique |
| provisoire / retenu (tonnage) | 54 | 27 | - | Tonnage estimé / tonnage confirmé par CBG |
| périmètre | 45 | 31 | - | Vos sites (sites que vous avez le droit de voir) |
| réconciliation | 37 | 19 | Réconciliation mensuelle | Contrôle du mois avant facture |
| rapprochement / rapprocher | 37 | 20 | - | Comparaison des tickets CBG et des relevés du terrain |
| anomalie | 37 | 19 | Anomalies et écarts ; Anomalies | Problème à vérifier |
| dispatch | 35 | 24 | Dispatch | Affectation des camions |
| cycle (durée de cycle, cycles) | 35 | 25 | Cycles et files d'attente | Durée d'un tour (aller, chargement, retour) |
| module | 30 | 19 | - | Rubrique |
| référentiel | 28 | 19 | - | Listes de base (sites, engins, chauffeurs) |
| synchronisation / hors ligne | 24 | 12 | - | Sans réseau : envoi au retour du réseau |
| avoir (facture) | 23 | 15 | - | Facture d'annulation |
| pointage | 23 | 16 | - | Heures de l'engin (terme du métier, à conserver) |
| habilitation | 21 | 7 | Habilitations chauffeurs | Permis et autorisations des chauffeurs |
| SIMULATED / simulation | 20 | 5 | - | Essai (sans effet) |
| engagement | 18 | 6 | Engagements et rapport | Objectifs prévus au contrat |
| centre des décisions / de contrôle | 13 | 10 | Centre des décisions | Alertes à traiter |
| ventilation / ventiler | 12 | 2 | - | Répartition |
| délégation | 10 | 3 | - | Remplacement temporaire |
| statut administratif | 9 | 3 | - | Dossier complet ou incomplet |
| géorepérage | 8 | 6 | Géorepérage | Zones du site |
| gabarit | 8 | 4 | - | Modèle de fiche |
| séparation des tâches | 5 | 5 | - | Validation par une autre personne |
| Publisher Center | 4 | 4 | Publisher Center | Espace éditeur (hors application du client) |
| horamètre | 3 | 3 | - | Compteur d'heures de l'engin |
| dérogation | 3 | 3 | - | Exception autorisée avec motif |
| recouvrement | 3 | 3 | Recouvrement | Suivi des paiements du client |
| dossier transversal | 3 | 2 | - | Tout sur ce voyage |
| pilotage / centre de pilotage | 2 | 2 | Pilotage ; Centre de pilotage | Vue d'ensemble de la journée |
| source A / source B | 2 | 1 | - | Ticket CBG / relevé du terrain |
| CMUP | 1 | 1 | - | Prix moyen du carburant en stock |
| niveau de vérité / vérité | 1 | 1 | - | Fiabilité du chiffre (mesuré, déclaré, validé) |
| jumeau numérique | 1 | 1 | Jumeau numérique | Carte du site en direct |
<!-- fin:vocabulaire -->

Marques techniques affichées :

<!-- debut:vocabulaire-marques -->
| Marque technique affichée | Chaînes | Fichiers | Exemple |
| --- | --- | --- | --- |
| renvoi a une decision interne (D-123) | 99 | 64 | src/components/Facturation/ActionReconciliation.tsx:76 « t (net CBG, D-148). » |
| code de fiche (FR, FP, FC, FKM, FCBG...) | 94 | 43 | src/components/MonTravail/espaces.ts:119 « Fiche FTC » |
| nom de table, de vue ou de fonction (snake_case) | 182 | 112 | src/components/Tracking/RouteHistoryView.tsx:158 « positions_gps » |
| code d'etat en anglais (PLANNED, IN_TRANSIT...) | 5 | 1 | src/components/Dispatch/PanneauSimulation.tsx:285 « SIMULATED » |
| reference au cahier des charges (CDC, lot, T4...) | 0 | 0 | - |

10081 chaînes affichées relevées dans 499 fichiers.
<!-- fin:vocabulaire-marques -->

Constats :

- **Deux mots pour un objet.** « Shift » et « poste » (le menu a « Postes de
  travail » en Opérations et « Shifts » en Administration) ; « voyage » et
  « rotation » (« Voyages & Rotations »).
- **Des lettres et des codes à apprendre.** Espaces A à E de la pesée, 25 codes
  de fiche, sources 1 et 2.
- **De l'anglais.** Dispatch, shift, Publisher Center, et des valeurs brutes
  dans la recherche (PLANNED, ASSIGNED, tipper, active, immobilized).
- **Le fonctionnement interne expliqué à l'utilisateur.** Les mentions
  « Source : ... » sous les chiffres répondent à une règle du projet (tout
  indicateur cite sa source, sa période et son heure) : la règle est à garder,
  la formulation peut dire « Chiffres mis à jour à 10 h 42 » et replier le
  reste.
- **Termes du métier à conserver** : pointage, tare, brut, net, horamètre (ou
  « compteur d'heures »), immobilisation si le client l'emploie.

---

## 8. Rejouer les mesures

Tout est dans `docs/simplification/donnees/`.

| Fichier | Contenu | Niveau | Produit par |
| --- | --- | --- | --- |
| `matrice-roles.json` | Rôles et droits par module | lu dans la base rejouée | `scripts/extraire-base-rejouee.sh` |
| `gabarits-fiches.json` | 25 gabarits de fiches | lu dans la base rejouée | `scripts/extraire-base-rejouee.sh` |
| `menu-par-role.json` | Menu, entrées par rôle, doublons | statique | `scripts/menu-par-role.mjs` |
| `formulaires-statique.json` | Champs de tous les formulaires | statique | `scripts/compter-formulaires.mjs` |
| `structure-ecrans.json` | Onglets, tables d'états | statique | `scripts/structure-ecrans.mjs` |
| `vocabulaire.json` | Termes et marques techniques | statique | `scripts/vocabulaire.mjs` |
| `mesure-menu-par-role.json` | Menu et Mon travail affichés, par rôle | mesuré | `e2e/mesure-parcours.spec.ts`, bloc A |
| `mesure-parcours.json` | Gestes des parcours | mesuré | bloc B |
| `mesure-ecrans-mobile.json` | 28 écrans à 375 x 812 | mesuré | bloc C |
| `mesure-formulaires.json` | Formulaires rendus | mesuré | bloc D |
| `../captures/*.jpg` | État de l'écran en fin de parcours, écrans de téléphone | mesuré | blocs B, C, D |

Commandes, depuis la racine du dépôt :

```bash
# 1. Base rejouée (Docker) : matrice des rôles et gabarits
bash scripts/rejeu-migrations.sh --garder          # note le bilan et le nom du conteneur
bash docs/simplification/donnees/scripts/extraire-base-rejouee.sh <conteneur> "<bilan>"
docker rm -f <conteneur>

# 2. Comptages statiques
node docs/simplification/donnees/scripts/menu-par-role.mjs
node docs/simplification/donnees/scripts/compter-formulaires.mjs
node docs/simplification/donnees/scripts/structure-ecrans.mjs
node docs/simplification/donnees/scripts/vocabulaire.mjs

# 3. Mesures exécutées (construit le front, API simulée, port dédié)
MESURE_PARCOURS=1 E2E_PORT=5521 E2E_OUT_DIR=dist-e2e-mesure \
  npx playwright test e2e/mesure-parcours.spec.ts

# 4. Tableaux de ce document
node docs/simplification/donnees/scripts/generer-tableaux.mjs

# 5. Preuves : relit chaque référence fichier:ligne écrite à la main dans ce document
node docs/simplification/donnees/scripts/verifier-references.mjs
```

La spec `e2e/mesure-parcours.spec.ts` est ignorée par `npm run test:e2e` tant
que `MESURE_PARCOURS` ne vaut pas 1. Après la simplification, les mêmes
commandes donneront la comparaison avant et après demandée par le mandat.

Conditions de cette exécution : base rejouée de 197 migrations sans échec
(les extractions précédentes, sur 192 puis 194 migrations, ont donné la même
matrice et les mêmes gabarits) ; front construit sur la fusion de `28c5981`
dans la branche ; Chromium de Playwright 1.64.1 ; poste Windows 11.
