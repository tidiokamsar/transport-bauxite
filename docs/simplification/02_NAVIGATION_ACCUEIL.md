# SIGTB : navigation par niveaux et accueil par rôle (lot S1)

Mandat de simplification du 2026-11-29 (sections 4, 5, 9 et 11), phase 2, lot
S1. Ce document décrit ce qui a été changé, pourquoi, et mesure l'effet avec
les outils de l'audit (`01_AUDIT_COMPLEXITE.md`).

- Date : 2026-11-29 (`date -u`). Branche `simplification/navigation-accueil`,
  partie de `origin/main` après la fusion de l'audit (`a8ac199`).
- Ni droit, ni rôle, ni matrice rôle x module, ni licence n'est modifié.
  Aucune migration. Aucune fonction n'est retirée : ce qui sort du menu reste
  accessible (niveaux repliés, page « Tous les modules », recherche).
- Les libellés des écrans de modules ne sont pas modifiés (lot vocabulaire,
  D-259, mené à part).

## 1. Le menu actuel (avant S1)

Rappel de l'audit (section 2.1) : 74 entrées en 11 sections (Accueil,
Pilotage, Opérations, Flotte, Maintenance, Carburant, Achats et stocks,
Contrats et finance, RH et HSE, Administration, Publisher Center), toutes
dépliées à l'arrivée. Une entrée s'affiche si le rôle lit l'un des modules de
sa route. Mesuré : entre 18 et 74 entrées visibles selon le rôle, 39 pour le
chauffeur qui ne peut rien écrire, une liste haute de 3 à 4,6 fois la zone
visible pour sept rôles sur neuf ; sur téléphone, un tiroir de 88 cibles et
4,4 écrans de haut.

## 2. Les problèmes observés (audit, irritants 2, 5, 8 et 10)

| Problème | Preuve (audit) |
| --- | --- |
| Le menu montre tout à tout le monde, au même niveau. | 74 entrées, 11 sections dépliées ; tableau 2.3. |
| Le rôle ne décide pas de l'arrivée. | Mon travail ouvre le premier espace de la liste : comptable et chef de parc sur « Production », chef de maintenance sur « Magasin » (1 tuile). |
| Pas d'accès direct aux opérations du rôle. | Parcours 1c, 3b, 4b, 5b : pas d'affectation, pas de véhicules disponibles, pas de stock des cuves, pas d'espace Finance dans Mon travail. |
| Mêmes fonctions à plusieurs endroits. | Anomalies (5 endroits), validations (5), mois à facturer (4), trois accueils. |
| Raccourcis qui déçoivent. | La recherche ouvre la liste et non l'objet (parcours R) ; la cloche mène un chauffeur à « Accès non autorisé » (parcours N) ; l'administrateur du client voit le « Publisher Center » ; la page « Actions rapides » n'a plus de lien. |

## 3. Le menu recommandé et livré : trois niveaux

Le classement est un fichier de configuration lisible,
`src/routes/niveaux.ts`. Il range les écrans de la table des routes
(`src/routes/catalogue.ts`, inchangée sauf l'ajout de la route
`/tous-les-modules`) ; il ne décide d'aucun droit.

| Niveau | Contenu | Affichage |
| --- | --- | --- |
| 1. Mon travail | L'accueil, puis 4 à 8 écrans quotidiens du rôle (`QUOTIDIEN_PAR_ROLE`). | En tête, toujours visible. |
| 2. Suivi et contrôle | Gestion, rapprochements, validations, rapports, tableaux de bord, regroupés par processus (`SUIVI_ET_CONTROLE`). | Replié à l'arrivée ; s'ouvre de lui-même quand l'écran courant y est. |
| 3. Administration et avancé | Référentiels, paramètres, licence, Publisher Center, historiques et outils techniques (`ADMINISTRATION_ET_AVANCE`). | Replié, en bas. |
| Tous les modules | Page `/tous-les-modules` : tous les écrans que le compte peut ouvrir, rangés par les anciennes sections, avec un filtre par nom. | Lien sous le niveau 1. |

### 3.1 Niveau 1 par rôle

| Rôle | Écrans quotidiens après « Mon travail » |
| --- | --- |
| admin | Mes validations, Tableau de bord, Dispatch, Voyages & Rotations, Réconciliation mensuelle, Paramètres |
| director | Tableau de bord, Centre de pilotage, Centre des décisions, Rapports, Coût par engin, Facturation, Mes validations |
| operations_manager | Planification, Mon poste, Dispatch, Voyages & Rotations, Pesée CBG, Événements terrain, Véhicules et engins, Mes validations |
| fleet_manager | Véhicules et engins, Immobilisations, Interventions Neemba, Ordres de travail, Chauffeurs, Pneus, Documents, Mes validations |
| maintenance_chief | Demandes d'intervention interne, Ordres de travail, Immobilisations, Interventions Neemba, Préventif, Véhicules et engins, Stocks, Mes validations |
| logistician | Livraisons et factures CBG, Réceptions, cuves et inventaires, Distribution aux engins, Carburant sur le terrain, Stocks, Achats, Voyages & Rotations, Mes validations |
| accountant | Réconciliation mensuelle, Pesée CBG, Facturation, Recouvrement, Paiements fournisseurs, Contrôle factures Neemba, Coûts, Mes validations |
| driver | Voyages & Rotations, Postes de travail, Kilométrage, Véhicules et engins, Mes validations |
| contract_manager | Dossier contractuel, Engagements et rapport, Réconciliation mensuelle, Facturation, Contrôle factures Neemba, Évaluation Neemba, Comités de contrat, Mes validations |

Pourquoi : chaque rôle retrouve d'abord les écrans de son travail du jour
(mandat 5.1), le reste ne disparaît pas mais ne s'impose plus. Les écrans
quotidiens sont choisis dans ce que la matrice rejouée permet au rôle de lire ;
un test le vérifie pour les neuf rôles (`src/routes/niveaux.test.ts`).

### 3.2 Les routes récentes de la session mobile

| Route | Place |
| --- | --- |
| `/operations/mon-poste` (Mon poste du chef de poste) | Niveau 1 du responsable des opérations ; tuile de l'espace Chef de poste ; Tous les modules. |
| `/maintenance/demandes` (demandes à l'atelier) | Niveau 1 du chef de maintenance ; tuiles des espaces Maintenance et Parc ; section « En cours ». |
| `/operations/carte-evenements` | Niveau 2, groupe « Problèmes et anomalies » ; tuiles Chef de poste et Maintenance. |
| `/carburant/terrain` | Niveau 1 du logisticien ; tuile de l'espace Carburant. |
| `/achats/magasin-terrain`, `/flotte/pneus-terrain` | Tuiles des espaces Magasin et Pneus ; Tous les modules. |
| `/pilotage/previsions` | Niveau 2, groupe « Tableaux de bord et rapports ». |
| Lecture d'un ticket (OCR, D-243) | Bouton dans Pesée CBG et dans la fiche du voyage : rien à placer au menu. |

## 4. Les fonctionnalités regroupées (niveau 2)

| Groupe | Écrans | Pourquoi |
| --- | --- | --- |
| Validations et contrôles | Mes validations, Contrôles et clôtures, Contrôles avant départ, Prévention HSE | Tout ce qui attend une vérification, au même endroit (irritant 8). |
| Problèmes et anomalies | Événements terrain, Carte des événements, Anomalies et écarts, Anomalies (carburant), Incidents, Centre des décisions | Les cinq endroits des anomalies relevés par l'audit, réunis. |
| Mois à facturer | Pesée CBG, Réconciliation mensuelle, Facturation, Recouvrement, Contrôle factures Neemba, Paiements fournisseurs | Le parcours 5 traversait deux sections ; il tient dans un groupe. |
| Transport | Planification, Postes de travail, Dispatch, Voyages & Rotations, Kilométrage, Charge par rotation, Messages des chauffeurs | La chaîne J1, dans l'ordre. |
| Parc et maintenance | Véhicules et engins, Chauffeurs, Habilitations, Documents, Pneus, Suivi GPS, Immobilisations, Interventions Neemba, Ordres de travail, Préventif | Un engin, ses pannes et ses interventions. |
| Carburant et stocks | Distribution aux engins, Livraisons et factures CBG, Réceptions, cuves et inventaires, Analyse carburant, Stocks, Achats, Moyens généraux | Ce qui entre et sort. |
| Contrats et coûts | Dossier contractuel, Engagements, Comités, Évaluation Neemba, Budgets et comptabilité, Coûts | Le cadre contractuel et financier. |
| Personnel | Employés, Présences | |
| Tableaux de bord et rapports | Tableau de bord, Centre de pilotage, Rapports, Analyses de la flotte, Coût par engin, Cycles et files d'attente, Prévisions et optimisation | Le pilotage, hors du quotidien. |

Un écran quotidien d'un rôle sort de son groupe pour ce rôle (pas de doublon) ;
un groupe vide n'est pas affiché.

## 5. Les fonctionnalités en accès secondaire (niveau 3)

| Groupe | Écrans |
| --- | --- |
| Référentiels | Fournisseurs, Sites, Shifts, Infrastructures et fermetures, Plans de site, Appareils |
| Paramètres et licence | Paramètres, Délais des fiches, Versions minimales d'application, Ma licence |
| Suivi technique et historiques | Journal des événements, Historique des trajets, Intelligence flotte, Géorepérage, Jumeau numérique |
| Publisher Center | Licences, Catalogue, Support et versions (comptes de l'éditeur seulement, voir 6.4) |

## 6. Redondances traitées et raccourcis corrigés

### 6.1 Un seul accueil

Mon travail est l'accueil (`/` et `/mon-travail`). Le Tableau de bord et le
Centre de pilotage restent des tableaux de bord, rangés au niveau 2 (ou au
niveau 1 du directeur) ; ils ne sont plus présentés comme un accueil dans le
menu. La page `/actions-rapides`, qui n'avait plus de lien, est atteinte par
« Toutes les actions » du bloc Actions rapides de Mon travail et par Tous les
modules. Aucune adresse n'est retirée : `/tableau-de-bord`,
`/pilotage/commandement`, `/actions-rapides` et `/notifications` répondent comme
avant.

### 6.2 Recherche (Ctrl K)

Un résultat ouvre la fiche de l'objet trouvé (engin, chauffeur, voyage, ordre
de travail, facture, site : six écrans qui ont une page détail). Les écrans
autorisés dont le nom correspond sont proposés en tête. « Aucun résultat »
n'est affiché qu'une fois la recherche terminée.

### 6.3 Barre du haut

La cloche n'est affichée que si le compte peut ouvrir le Centre des décisions ;
la boîte des validations, que s'il peut ouvrir Mes validations ; la puce du
shift n'est un lien que vers un écran autorisé. Sans droit, les alertes ne sont
plus lues. Le rôle s'affiche par son nom (« Responsable de flotte »), plus par
son code.

### 6.4 Écrans de l'éditeur

Côté serveur, rien ne change : toutes les opérations du Publisher Center
exigent déjà `est_editeur()` (migration `20270107090000_editeur_licences.sql`),
et le module `editeur` n'est accordé par aucune ligne de la matrice ni par
aucune licence (`code <> 'editeur'`, migrations `20270108090000` et
`20270108091000`). Côté interface, le rôle `admin` voyait pourtant tout. Le
contexte d'authentification lit maintenant `est_editeur()` (fonction existante,
accordée à `authenticated`) et le menu, Tous les modules, la recherche et Mon
travail ne montrent les trois écrans éditeur qu'à un compte de l'éditeur.
C'est un masquage d'interface seulement : la garde des routes reste
`canAccessModule`, et le serveur reste seul juge.

## 7. Mon travail, accueil par rôle

| Élément | Avant | Après |
| --- | --- | --- |
| Espace à l'arrivée | Le premier de la liste. | Celui du rôle (`ESPACE_PAR_ROLE`) : comptable et chargé de contrats sur Finance, chef de parc sur Parc, chef de maintenance sur Maintenance, responsable des opérations sur Chef de poste, logisticien sur Carburant, chauffeur sur Production, direction et administrateur sur Direction. Un choix « Espace par défaut » mémorisé sur l'appareil reste prioritaire. |
| Espaces | Production, Chef de poste, Carburant, Magasin, Pneus, Maintenance. | En plus : Dispatch, Parc, Finance, Direction. Chef de poste proposé aussi au responsable des opérations (rôle d'exploitation), sans droit d'approbation ajouté : chaque tuile reste filtrée par les droits et le serveur refuse ce qui n'est pas permis. |
| Raccourcis ajoutés | - | « Affecter un camion » (Dispatch du jour ouvert sur le premier voyage sans camion, ligne mise en évidence), « Véhicules disponibles » (liste filtrée), « Stock des cuves », « Activités facturables », « Justificatifs de pesée », « Rapprochement des tickets », « Contrôles et clôtures », « Factures à signer », « Encaissements à suivre », « Paiements à décider », « Factures Neemba à contrôler ». |
| Sections | À traiter, Alertes et échéances. | « À faire maintenant » (file `mes_validations`, lien direct sur chaque objet), « En cours », « Terminé aujourd'hui », « À surveiller » (comptes exacts, chacun avec le lien de son écran, `src/components/MonTravail/sections.ts`). |

Aucun compteur n'est inventé : chaque nombre est un compte exact d'une table ou
d'une vue existante, lu avec les droits du compte ; un compteur illisible
affiche « - » et son motif ; une section sans écran autorisé dit « Sans données
pour votre profil » ; tout à zéro, elle dit « Rien en cours » (ou équivalent).
Un test vérifie que chaque table et chaque colonne lues figurent dans les
migrations (`sections.test.ts`).

## 8. Parcours recommandés

| Besoin | Chemin après S1 |
| --- | --- |
| Affecter un camion (exploitation) | Mon travail, espace Chef de poste : le compteur « Véhicules disponibles » se lit sans clic ; tuile « Affecter un camion », puis « Accepter ». |
| Véhicules disponibles, pannes, interventions (chef de parc) | Mon travail, espace Parc : trois compteurs à l'arrivée ; une tuile par liste. Pour parcourir les trois listes, le menu de niveau 1 reste le plus court. |
| Réception et stock de carburant (logisticien) | Mon travail, espace Carburant : « Réception CBG », puis « Stock des cuves ». La mise en cuve sur téléphone reste « Saisie sur le terrain ». |
| Mois à facturer (comptable) | Mon travail, espace Finance : « Activités facturables », « Justificatifs de pesée », « Rapprochement des tickets », « Contrôles et clôtures ». |
| Trouver un écran rarement utilisé | Niveau 2 ou 3 du menu, ou « Tous les modules » avec le filtre, ou Ctrl K. |
| Ouvrir un camion, un voyage, une facture connue | Ctrl K, taper la référence, Entrée : la fiche s'ouvre. |

## 9. Chiffres avant et après

Mesures exécutées par les mêmes outils que l'audit (front réel construit, API
simulée, comptes aux droits de la matrice rejouée) :
`e2e/mesure-parcours.spec.ts` avec `MESURE_DOSSIER=apres-s1` (blocs A, B, C),
`docs/simplification/donnees/scripts/menu-par-niveau.mjs` (compte statique par
niveau), puis `comparer-s1.mjs` pour les tableaux ci-dessous. La référence
« avant » est celle de l'audit, au commit `28c5981`.

### 9.1 Menu par rôle (1440 x 900)

<!-- debut:s1-menu -->
| Rôle | Entrées visibles à l'arrivée, avant | Niveau 1 après (Mon travail compris) | Écart | Niveaux 2 + 3 (repliés) | Écrans au total, après | Hauteur du menu à l'arrivée (zones visibles), avant → après | Espace à l'arrivée, avant → après |
| --- | --- | --- | --- | --- | --- | --- | --- |
| admin | 74 | 7 | -67 | 50 + 14 | 71 | 4,6 → 1 | Espace Production → Espace Direction |
| director | 71 | 8 | -63 | 48 + 15 | 71 | 4,3 → 1 | Espace Production → Espace Direction |
| operations_manager | 53 | 9 | -44 | 35 + 10 | 54 | 3,4 → 1 | Espace Production → Espace Chef de poste |
| fleet_manager | 53 | 9 | -44 | 34 + 10 | 53 | 3,4 → 1 | Espace Production → Espace Parc |
| maintenance_chief | 18 | 9 | -9 | 8 + 2 | 19 | 1,3 → 1 | Espace Magasin → Espace Maintenance |
| logistician | 60 | 9 | -51 | 41 + 11 | 61 | 3,7 → 1 | Espace Production → Espace Carburant |
| accountant | 63 | 9 | -54 | 46 + 8 | 63 | 3,9 → 1 | Espace Production → Espace Finance |
| driver | 39 | 6 | -33 | 26 + 7 | 39 | 2,5 → 1 | Espace Production → Espace Production |
| contract_manager | 71 | 9 | -62 | 47 + 15 | 71 | 4,3 → 1 | Espace Production → Espace Finance |

Sources : avant, `docs/simplification/donnees/*.json` (audit, mesuré le 2026-11-29) ; après, `docs/simplification/donnees/apres-s1/*.json` (mesuré le 2026-11-29). Généré par `comparer-s1.mjs`.
<!-- fin:s1-menu -->

Lecture : « Niveau 1 » compte les entrées visibles à l'arrivée, « Mon travail »
compris ; les niveaux 2 et 3 sont repliés à l'arrivée. Le total après S1 est le
même qu'avant pour chaque rôle, sauf : un écran de plus quand un écran ouvert
autrefois depuis Mon travail seulement est entré au niveau 1 (Mon poste,
Demandes d'intervention interne, Carburant sur le terrain) ; trois de moins pour
l'administrateur du client (écrans de l'éditeur, voir 6.4). Rien d'autre ne
quitte le menu.

### 9.2 Parcours (section 10 du mandat)

<!-- debut:s1-parcours -->
| N° | Rôle | Variante (après) | Avant | Après | Écart de gestes |
| --- | --- | --- | --- | --- | --- |
| 1a | operations_manager | menu, recommandation acceptée | 5 clic(s), 0 champ(s), 0 liste(s), 4 écran(s) : **5 geste(s)** | 5 clic(s), 0 champ(s), 0 liste(s), 4 écran(s) : **5 geste(s)** | 0 |
| 1b | operations_manager | menu, camion choisi à la main | 6 clic(s), 1 champ(s), 1 liste(s), 6 écran(s) : **8 geste(s)** | 6 clic(s), 1 champ(s), 1 liste(s), 6 écran(s) : **8 geste(s)** | 0 |
| 1c | operations_manager | depuis Mon travail (tuile Affecter un camion, espace Chef de poste à l'arrivée depuis S1) | 0 clic(s), 0 champ(s), 0 liste(s), 0 écran(s) : **0 geste(s)** (arrêt : pas de chemin) | 3 clic(s), 0 champ(s), 0 liste(s), 2 écran(s) : **3 geste(s)** | chemin ouvert par S1 |
| 2a | logistician | menu, sur téléphone | 11 clic(s), 1 champ(s), 0 liste(s), 8 écran(s) : **13 geste(s)** | 11 clic(s), 1 champ(s), 0 liste(s), 8 écran(s) : **13 geste(s)** | 0 |
| 2b | logistician | depuis Mon travail (espace Production, tuile Rotations en cours), sur téléphone | 10 clic(s), 1 champ(s), 0 liste(s), 8 écran(s) : **12 geste(s)** | 11 clic(s), 1 champ(s), 0 liste(s), 9 écran(s) : **13 geste(s)** | +1 |
| 3a | fleet_manager | menu | 3 clic(s), 0 champ(s), 1 liste(s), 3 écran(s) : **4 geste(s)** | 3 clic(s), 0 champ(s), 1 liste(s), 3 écran(s) : **4 geste(s)** | 0 |
| 3b | fleet_manager | depuis Mon travail (espace Parc, à l'arrivée depuis S1) | 2 clic(s), 0 champ(s), 0 liste(s), 3 écran(s) : **2 geste(s)** (arrêt : pas de chemin) | 5 clic(s), 0 champ(s), 0 liste(s), 5 écran(s) : **5 geste(s)** | chemin ouvert par S1 |
| 4a | logistician | menu | 12 clic(s), 11 champ(s), 4 liste(s), 8 écran(s) : **27 geste(s)** | 12 clic(s), 11 champ(s), 4 liste(s), 8 écran(s) : **27 geste(s)** | 0 |
| 4b | logistician | depuis Mon travail (espace Carburant) | 5 clic(s), 3 champ(s), 2 liste(s), 4 écran(s) : **10 geste(s)** (arrêt : pas de chemin) | 4 clic(s), 3 champ(s), 2 liste(s), 4 écran(s) : **9 geste(s)** | chemin ouvert par S1 |
| 4c | logistician | depuis Mon travail, saisie sur le terrain (D-241), sur téléphone | 3 clic(s), 2 champ(s), 2 liste(s), 2 écran(s) : **7 geste(s)** | 3 clic(s), 2 champ(s), 2 liste(s), 2 écran(s) : **7 geste(s)** | 0 |
| 5a | accountant | menu | 7 clic(s), 0 champ(s), 0 liste(s), 6 écran(s) : **7 geste(s)** | 8 clic(s), 0 champ(s), 0 liste(s), 6 écran(s) : **8 geste(s)** | +1 |
| 5b | accountant | depuis Mon travail (espace Finance, à l'arrivée depuis S1) | 0 clic(s), 0 champ(s), 0 liste(s), 0 écran(s) : **0 geste(s)** (arrêt : pas de chemin) | 8 clic(s), 0 champ(s), 0 liste(s), 7 écran(s) : **8 geste(s)** | chemin ouvert par S1 |
| N | driver | rôle sans droit de lecture des rapports (chauffeur) | 1 clic(s), 0 champ(s), 0 liste(s), 1 écran(s) : **1 geste(s)** (arrêt : pas de chemin) | 0 clic(s), 0 champ(s), 0 liste(s), 0 écran(s) : **0 geste(s)** | chemin ouvert par S1 |
| R | operations_manager | chercher un camion par son immatriculation et l'ouvrir | 0 clic(s), 1 champ(s), 0 liste(s), 1 écran(s) : **3 geste(s)** (arrêt : pas de chemin) | 0 clic(s), 1 champ(s), 0 liste(s), 1 écran(s) : **3 geste(s)** | chemin ouvert par S1 |

Sources : avant, `docs/simplification/donnees/*.json` (audit, mesuré le 2026-11-29) ; après, `docs/simplification/donnees/apres-s1/*.json` (mesuré le 2026-11-29). Généré par `comparer-s1.mjs`.
<!-- fin:s1-parcours -->

Lecture honnête :

- Les quatorze parcours vont au bout après S1 ; six s'arrêtaient avant faute de
  chemin (1c, 3b, 4b, 5b, N, R).
- Affecter un camion depuis Mon travail (1c) : 3 gestes, contre 5 par le menu
  (1a). Le nombre de camions disponibles se lit sur la tuile, sans clic.
- Les parcours par le menu gardent leur nombre de gestes quand l'écran est au
  niveau 1 du rôle (1a, 1b, 2a, 3a, 4a). Un écran du niveau 2 coûte un clic de
  plus pour déplier le niveau : 5a passe de 7 à 8 gestes (« Contrôles et
  clôtures » est au niveau 2 du comptable).
- Le logisticien arrive maintenant sur l'espace Carburant (son rôle) : le
  parcours de chargement par Mon travail (2b) demande de choisir l'espace
  Production, un geste de plus (13 au lieu de 12). Par le menu (2a), rien ne
  change.
- Chef de parc (3b) : les trois compteurs (véhicules disponibles,
  immobilisations, interventions) se lisent à l'arrivée sans clic ; ouvrir les
  trois listes depuis Mon travail coûte 5 gestes, le menu de niveau 1 reste le
  plus court pour les parcourir (3a, 4 gestes).
- Carburant (4b) et finance (5b) vont au bout depuis Mon travail (9 et 8
  gestes) ; la cloche n'est plus montrée au chauffeur (N) ; la recherche ouvre
  la fiche du camion (R, 3 gestes).
- S1 ne raccourcit pas les opérations elles-mêmes (chargement en trois étapes,
  fiches carburant) : c'est l'objet des lots suivants (irritants 1 et 3).

### 9.3 Téléphone (375 x 812)

<!-- debut:s1-mobile -->
| Mesure (375 x 812, compte admin) | Avant | Après |
| --- | --- | --- |
| Menu en tiroir : cibles | 88 | 13 |
| Menu en tiroir : hauteur de la liste, en écrans | 4,4 | 0,8 |
| Mon travail : hauteur, en écrans | 3,3 | 4,8 |
| Mon travail : liens et boutons | 27 | 49 |
| Mon travail : cibles sous 44 px | 10 | 11 |

Sources : avant, `docs/simplification/donnees/*.json` (audit, mesuré le 2026-11-29) ; après, `docs/simplification/donnees/apres-s1/*.json` (mesuré le 2026-11-29). Généré par `comparer-s1.mjs`.
<!-- fin:s1-mobile -->

Lecture : le menu en tiroir passe de 88 cibles sur 4,4 écrans à 13 cibles sur
moins d'un écran. En contrepartie, Mon travail s'allonge sur téléphone
(4,8 écrans au lieu de 3,3) : l'espace Direction de l'administrateur et les
quatre sections ajoutent des lignes. Reste à traiter dans un lot suivant :
replier sur téléphone les sections « Terminé aujourd'hui » et « À surveiller »
sous l'espace, et alléger les mentions de source (lot vocabulaire D-259).

### 9.4 Captures

Avant (`captures/avant-s1/`) et après (`captures/apres-s1/`), à 1440 x 900
(menu et Mon travail à l'arrivée) et à 375 x 812 (menu en tiroir ouvert), pour
trois rôles :

| Rôle | Avant | Après |
| --- | --- | --- |
| Responsable des opérations | `avant-s1/menu-operations_manager-1440.jpg`, `avant-s1/menu-operations_manager-375.jpg` | `apres-s1/menu-operations_manager-1440.jpg`, `apres-s1/menu-operations_manager-375.jpg` |
| Comptable | `avant-s1/menu-accountant-1440.jpg`, `avant-s1/menu-accountant-375.jpg` | `apres-s1/menu-accountant-1440.jpg`, `apres-s1/menu-accountant-375.jpg` |
| Administrateur | `avant-s1/menu-admin-1440.jpg`, `avant-s1/menu-admin-375.jpg` | `apres-s1/menu-admin-1440.jpg`, `apres-s1/menu-admin-375.jpg` |

Les captures de fin de parcours après S1 sont dans `captures/apres-s1/parcours-<n°>.jpg`.

## 10. Contrôles

| Contrôle | Résultat |
| --- | --- |
| Typecheck | 0 erreur (baseline 0) |
| `scripts/ci-qualite.sh` | 0 erreur de lint, 9 avertissements (baseline 9) ; ordre des migrations conforme ; 0 écriture directe |
| Tests unitaires (`npx vitest run`) | 119 fichiers, 827 tests verts (2 à faire) ; garde des actions mortes verte ; nouveaux : `niveaux.test.ts`, `sections.test.ts`, `catalogueEcrans.test.ts`, `espaces.test.ts` étendu |
| E2E de navigation (`e2e/navigation-niveaux.spec.ts`) | 8 tests verts |
| Suite E2E complète (port 5531) | 244 verts, 4 en échec, 23 ignorés. Deux échecs existent sur `origin/main` avant S1 (même poste, même jour : `fiches.spec.ts` saisie FC, `hors-ligne.spec.ts` coquille précachée). Deux échecs sont des délais sous charge (`achats.spec.ts` rejet motivé, `consignes-chauffeur.spec.ts`) : verts relancés seuls. Avant S1, la même suite donnait 236 verts et 4 échecs, dont deux tests corrigés par ce lot (`espaces-metier` chef de poste, `routes` menu). |

Les specs qui ouvraient un écran par le menu passent par l'aide
`menuLateral` (`e2e/api-simulee.ts`), qui déplie le niveau de l'entrée comme
le ferait l'utilisateur ; aucun test n'est supprimé.

## 11. Rejouer

```bash
node docs/simplification/donnees/scripts/menu-par-niveau.mjs
MESURE_PARCOURS=1 MESURE_DOSSIER=apres-s1 E2E_PORT=5531 E2E_OUT_DIR=dist-e2e-s1 \
  npx playwright test e2e/mesure-parcours.spec.ts -g "A\. |B\. |C\. |E\. "
node docs/simplification/donnees/scripts/comparer-s1.mjs
```

Les captures « avant » se prennent contre un build du commit d'origine
(`MESURE_DOSSIER=avant-s1`, bloc E seul).

## 12. Décision proposée D-258

Numéro à confirmer à la fusion : dans `docs/SIGTB_2.0_DECISIONS.md` de
`origin/main`, D-258 (note de géolocalisation facultative, compte éditeur) et
D-259 (gabarits commerciaux) sont déjà prises par des décisions du propriétaire
du 2026-11-29. Le numéro de cette décision, cité « D-258 proposée » dans le
code et ce document, est à remplacer par le prochain numéro libre au moment de
la consigner. La décision D-258 existante confirme d'ailleurs le comportement
du point 4 : le compte éditeur déclaré dans `comptes_editeur` garde le Publisher
Center (`est_editeur()` vrai), les autres administrateurs ne le voient plus.

**D-258 (proposée, lot S1 du mandat de simplification) : navigation par
niveaux et accueil par rôle.**

1. Le menu latéral a trois niveaux : « Mon travail » et 4 à 8 écrans quotidiens
   du rôle, toujours visibles ; « Suivi et contrôle », regroupé par processus,
   replié ; « Administration et avancé », replié, en bas. Le lien « Tous les
   modules » ouvre la liste complète des écrans autorisés, filtrable.
2. Le classement par rôle vit dans `src/routes/niveaux.ts`. Il est une
   présentation : il ne donne ni ne retire aucun droit, ne touche ni à la
   matrice rôle x module, ni aux droits par utilisateur, ni aux délégations,
   ni aux licences. Un écran lisible reste toujours atteignable (niveau 2 ou
   3, Tous les modules, recherche).
3. Mon travail est l'unique accueil. L'espace d'arrivée se déduit du rôle ; le
   choix mémorisé par l'utilisateur prime. Les espaces Dispatch, Parc, Finance
   et Direction s'ajoutent ; l'espace Chef de poste est proposé au responsable
   des opérations. Quatre sections : À faire maintenant, En cours, Terminé
   aujourd'hui, À surveiller, sur des comptes exacts.
4. La recherche ouvre l'objet trouvé ; la cloche et les liens de la barre du
   haut ne mènent qu'à des écrans autorisés ; les écrans du Publisher Center ne
   s'affichent qu'aux comptes de l'éditeur (`est_editeur()`), sans changement
   des droits serveur.

À valider par le propriétaire : la liste des écrans quotidiens de chaque rôle
(section 3.1) et l'espace d'arrivée de l'administrateur (Direction, faute
d'usage connu). Option par défaut retenue sans réponse : la configuration
livrée, modifiable dans `niveaux.ts` sans toucher au reste du code.
