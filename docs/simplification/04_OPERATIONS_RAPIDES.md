# SIGTB : opérations rapides, formulaires intelligents et téléphone (lot S3)

Mandat de simplification du 2026-11-29 (sections 5.3, 5.4, 6, 7, 10 et 14),
lot S3, sur la base de l'audit (`01_AUDIT_COMPLEXITE.md`, irritants 1, 3, 7
et 9), de la navigation par niveaux (`02_NAVIGATION_ACCUEIL.md`, D-260) et du
vocabulaire (`03_VOCABULAIRE.md`, D-261). Décision proposée : D-262 (fin de
ce document).

- Date : 2026-11-29 (`date -u`). Branche `simplification/operations-rapides`,
  partie de `origin/main` `4d7bcb5`.
- Aucune migration, aucune fonction serveur nouvelle ou modifiée, aucun
  droit, rôle, licence ni matrice modifié. Chaque écriture passe par une
  fonction serveur qui existait déjà et garde tous ses contrôles.
- Règles métier conservées, vérifiées par les tests : aucune pesée KOGON
  (aucune donnée de poids envoyée par les écrans rapides, la pesée officielle
  reste celle de CBG) ; justificatif d'origine conservé (pièce jointe D-083,
  jamais supprimée) ; correction historisée (une étape refusée n'efface rien,
  une correction reste un nouvel événement) ; pleins et pointages par la
  fiche validée par une autre personne (règle « une seule porte » de la
  distribution, aucun pointage hors fiche) ; kilomètres validés et heures
  productives inchangés ; mouvements de carburant inchangés.

## 1. Ce qui a été livré

| Élément | Fichier | Rôle |
| --- | --- | --- |
| Saisies rapides | `src/components/OperationsRapides/` | Six écrans courts, une colonne, cibles de 48 px, action principale fixée en bas : chargement, déchargement, relevé kilométrique, panne, pleins du poste, pointage des engins. Page d'entrée « Saisies rapides » (`/saisie-rapide`). |
| Règles des saisies rapides | `OperationsRapides/operationsRapides.ts` | Déductions pures (voyage du jour, étapes restantes, moment du relevé, contrôle des heures) ; testées (`operationsRapides.test.ts`). |
| Contexte de saisie | `src/lib/contexteSaisie.ts`, `src/components/ui/contexteSaisie.ts` | Valeurs déjà connues : site (barre du haut, compte, seul site), poste ouvert du jour, shift des horaires, valeur unique d'un référentiel, dernière saisie. Testé (`contexteSaisie.test.ts`). |
| Champs avancés repliés | `src/components/ui/PlusDOptions.tsx` | « Plus d'options » dans une section de formulaire ; rien n'est retiré, une valeur saisie reste envoyée. |
| Sections repliables | `src/components/ui/PanneauRepliable.tsx` | Mon travail sur téléphone : seule « À faire maintenant » est dépliée à l'arrivée ; tout reste déplié au-delà de 768 px. |
| Cibles tactiles | `src/index.css` (`cible-tactile`, `cible-tactile-sm`, `cible-telephone`), `ui/classesBouton.ts`, `ui/Fenetre.tsx`, `ui/PageDetail.tsx`, `ui/PageListe.tsx`, `ui/PiecesJointes.tsx`, `ui/InfoBulle.tsx`, `Layout/OngletsVue.tsx`, `Layout/Sidebar.tsx`, `Layout/TopBar.tsx` | 44 px au moins sur téléphone pour les boutons, champs, onglets, puces de filtre, cases, lignes de liste et liens d'action ; hauteurs de bureau inchangées (40 px, 32 px en petite taille). |
| Navigation | `src/routes/catalogue.ts`, `src/routes/niveaux.ts`, `src/routes/RouteurApp.tsx` | Sept routes (page d'entrée et six écrans) ; « Saisies rapides » au niveau 1 de l'administrateur, du responsable des opérations, du responsable de flotte, du logisticien et du chauffeur. À la demande de la session mobile : « Pneus sur le terrain » au menu (niveau 1 du responsable de flotte, niveau 2 « Parc et maintenance » sinon) et « Magasin sur le terrain » au niveau 1 du logisticien. Pour rester à huit écrans quotidiens : « Véhicules et engins » passe au niveau 2 du responsable des opérations (tuile « Véhicules disponibles » dans Mon travail), « Documents » et « Achats » au niveau 2 du responsable de flotte et du logisticien, « Mes validations » au niveau 2 de ces deux rôles (toujours dans la barre du haut et sous « À faire maintenant »). |
| Raccourcis | `MonTravail/MonTravailView.tsx`, `MonTravail/espaces.ts`, `Vehicles/DetailVehicule.tsx`, `Operations/DetailVoyage.tsx` | Bloc « Saisies rapides » en tête de Mon travail (rôles de terrain) ; tuiles des espaces Production, Parc et Carburant ; bloc sur la fiche du camion ; lien depuis l'étape suivante du voyage. |

## 2. Opérations rapides

Chaque écran dit ce qu'il a repris, ne demande que le nouveau, et montre le
justificatif au premier plan. Le camion vient de l'adresse (`?camion=`, fiche
du camion, voyage) ou se choisit d'un toucher dans une liste filtrée par
l'immatriculation, ou par le scan de l'étiquette QR (D-233).

| Opération | Repris par le système | Saisi par l'utilisateur | Fonction serveur (inchangée) | Contrôles conservés |
| --- | --- | --- | --- | --- |
| Déclarer un chargement | Voyage du jour du camion (affecté, au chargement ou en chargement ; la veille au soir comprise pour le poste de nuit), chauffeur, trajet, étapes restantes, heures préremplies à l'heure présente | Heures si l'étape a eu lieu plus tôt, observation, photo | `avancer_voyage`, une fois par étape (arrivée, début, fin) | Ordre des étapes, heure jamais dans le futur ni avant la dernière étape (contrôle aussi à l'écran), droit d'écriture sur les voyages, sites autorisés ; une étape refusée arrête la suite et l'écran dit ce qui est enregistré. Aucune pesée. |
| Déclarer un déchargement | Voyage chargé du camion, étapes restantes (départ, arrivée, déchargement, livraison) | Heures si besoin, observation, photo du ticket CBG | `avancer_voyage` | Mêmes contrôles ; le numéro du ticket se note sur la fiche de rotation, le poids officiel vient du relevé CBG (rappel à l'écran). |
| Relevé kilométrique | Voyage du jour, moment du relevé (premier manquant que l'état permet), dernier compteur connu, heure présente | Compteur au clavier numérique, photo du compteur | `saisir_releve_compteur` (file hors ligne) | Cohérence du compteur, unicité du moment par voyage, droit, site ; un recul du compteur est signalé, jamais bloqué à l'écran. Validation des distances inchangée (autre personne). |
| Signaler une panne | Camion du contexte, heure du constat | Catégorie et gravité d'un toucher, description, « ne peut plus rouler », photo | `creer_demande_atelier` (file hors ligne) | Ni immobilisation ni ordre de travail créés : l'atelier décide (D-240). |
| Pleins du poste | Fiches de distribution imprimées du jour et de la veille, avec leur cuve | Toucher la fiche : la saisie s'ouvre avec son numéro | Saisie de la fiche (`saisir_fiche_carburant`), validation par une autre personne | Une seule porte pour distribuer ; la sortie de cuve n'est écrite qu'à la validation. Sans fiche : impression préremplie (seule cuve, poste). |
| Pointer les heures des engins | Fiches de pointage du jour (filtrées sur l'engin du contexte) | Toucher la fiche : la saisie s'ouvre avec son numéro | Saisie de la fiche (moteur générique), validation | Aucun pointage hors fiche ; seules les fiches validées comptent pour le contrôle des factures Neemba (heures productives). |

Pourquoi les pleins et les pointages restent sur la fiche : la saisie
directe n'existe pas côté serveur (la fonction de la fiche FC refuse une fiche
non imprimée ; `pointages_engins.fiche_id` est obligatoire), et la retirer
serait une dérogation aux règles du carburant et des heures. L'écran rapide
raccourcit le chemin sans y toucher ; la saisie directe est un point de
décision pour le propriétaire (section 9).

## 3. Formulaires

Préremplissage d'une valeur que le système connaît déjà ; jamais d'une valeur
supposée. La source est dite sous le champ (« Repris du site choisi en haut de
l'écran », « Seul choix possible : prérempli », « Reprend votre dernière
saisie »...). Un champ déjà rempli (par l'adresse ou par l'utilisateur) n'est
jamais remplacé, et le préremplissage ne marque pas la saisie comme modifiée.

| Formulaire | Prérempli | Replié sous « Plus d'options » |
| --- | --- | --- |
| Nouveau voyage | Origine (site du contexte), destination (seul autre site), shift du poste ouvert | Chargeuse ou pelle, note |
| Livraison de carburant CBG | Site (contexte), devise de la dernière livraison | - |
| Fiche de distribution (impression) | Seule cuve du site, shift du poste ouvert ou des horaires | - |
| Ouvrir un poste | Site (contexte), shift dont les horaires contiennent l'heure présente | - |
| Déclarer un problème | Camion du contexte (`?camion=`) | - |
| Ordre de travail | Engin du contexte | Site, date prévue, compteur ; main d'œuvre et coûts (dépliés en modification) |
| Coût | Engin du contexte, site (contexte) | Référence, mode de paiement, pièce reprise, notes |
| Réconciliation | Seul contrat client, seule base de tonnage admise | Trajet, quand il est facultatif |
| Véhicule ou engin | Site choisi dans la barre du haut (« engin global » reste possible) | Année, châssis, expirations (dépliés en modification) |
| Chauffeur | Site choisi dans la barre du haut | Courriel, naissance, adresse, contact d'urgence, salaire, notes (dépliés en modification) |
| Bon de commande | Seul dépôt de livraison | - |

Ordre des champs selon la saisie réelle : le nouveau voyage commence par le
trajet ; la fiche d'un voyage montre l'étape suivante avant les consignes et
messages (audit : l'action principale était à 1,3 écran sur téléphone).

Volontairement non préremplis : la devise d'un coût (le test qui exige un
choix explicite est conservé), le site d'un compte utilisateur (choix de
périmètre de sécurité), la date d'une facture du loueur (date du document
reçu), la tolérance d'une réconciliation (valeur contractuelle).

## 4. Téléphone

- Composants communs : boutons (`classesBouton`, `BOUTON_*`), champs
  (`CHAMP_FENETRE`), onglets des fiches et des vues, puces de filtre, cases
  des listes, bouton d'ouverture des lignes en mode carte, boutons des pièces
  jointes, info-bulle « D'où vient ce chiffre ? », entrées du menu et
  boutons de la barre du haut : 44 px au moins sous 768 px. Les hauteurs de
  bureau ne changent pas. Une classe posée par un écran (48 px des saisies de
  terrain D-241) reste prioritaire : ces écrans ne sont pas modifiés.
- Mon travail : saisies rapides en tête pour les rôles de terrain ; sections
  repliables, seule « À faire maintenant » ouverte à l'arrivée sur téléphone ;
  liens « Ouvrir » et « Tout voir » à 44 px.
- Formulaires courts : une colonne sur téléphone (déjà le cas), clavier
  numérique pour les compteurs (`inputMode`), bouton d'enregistrement fixé en
  bas (déjà le cas dans les pages de formulaire, ajouté aux saisies rapides).
- Non touchés, comme demandé : `android/`, `/carburant/terrain`,
  `/achats/magasin-terrain`, `/flotte/pneus-terrain`, Mon poste (seules les
  classes communes s'y appliquent, sans baisser leurs 48 px).

## 5. Mesures avant et après

Mesures exécutées par les outils de l'audit (front réel construit, API
simulée, comptes aux droits de la matrice rejouée) :
`e2e/mesure-parcours.spec.ts` avec `MESURE_DOSSIER=apres-s3` (blocs A, B, C
et D), puis `docs/simplification/donnees/scripts/comparer-s3.mjs` pour les
tableaux ci-dessous. « Avant » : la référence de l'audit et l'état après S1.
Trois paires de parcours ont été ajoutées : 2c (chargement par la saisie
rapide, à comparer à 2a et 2b), Pa et Pb (panne : page d'origine, puis saisie
rapide), Ka et Kb (relevé kilométrique : écran Kilométrage, puis saisie
rapide). Pa et Ka sont mesurés sur la même construction que Pb et Kb : ces
écrans d'origine n'ont pas été modifiés par le lot.

### 5.1 Opérations courantes

<!-- debut:s3-operations -->
| Besoin | Chemin d'avant (mesuré) | Gestes avant | Écrans avant | Saisie rapide | Gestes après | Écrans après | Écart de gestes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Déclarer un chargement avec observation et justificatif (téléphone) | 2a (menu, sur téléphone) | 13 | 8 | 2c | 6 | 1 | -7 |
| Signaler une panne avec une photo (téléphone, formulaire ouvert) | Pa (page « Signaler une panne à l'atelier » (D-240), formulaire ouvert, sur téléphone) | 6 | 1 | Pb | 6 | 0 | 0 |
| Relevé kilométrique au départ chargé (téléphone) | Ka (menu, écran Kilométrage (relevés du voyage), sur téléphone) | 7 | 1 | Kb | 4 | 1 | -3 |

Sources : audit, `docs/simplification/donnees/*.json` ; après S1, `donnees/apres-s1/` ; après S3, `donnees/apres-s3/` (mesuré le 2026-11-29). Généré par `comparer-s3.mjs`.
<!-- fin:s3-operations -->

Lecture honnête :

- **Chargement** (irritant 3) : de 13 gestes et 8 changements d'écran (2a) à
  6 gestes et 1 changement d'écran (2c), observation et justificatif compris.
  Les trois heures restent enregistrées une à une par le serveur, préremplies
  à l'heure présente : un chargement déclaré après coup demande de corriger
  les heures (un champ par heure, compté s'il est touché).
- **Relevé kilométrique** : de 7 à 4 gestes ; le moment du relevé et l'heure
  ne sont plus à choisir, le voyage est retrouvé à partir du camion.
- **Panne** : même nombre de gestes (6) mesuré à partir du formulaire ouvert,
  parce que la méthode de l'audit compte une liste déroulante pour un geste
  alors qu'elle demande deux touchers sur téléphone : la saisie rapide
  remplace deux listes par deux touchers sur des boutons de 48 px, garde la
  photo sur le même écran (un changement d'écran de moins). Le gain se lit
  surtout dans l'accès (tuile de Mon travail, fiche du camion) et sur le
  téléphone ; les cibles encore sous 44 px de cet écran sont les liens du
  fil d'Ariane et le bouton de scan (tableau 5.3).
- **Carburant (4a)** : 26 gestes au lieu de 27. Seule l'impression de la
  fiche de distribution gagne (cuve et poste préremplis : 3 champs sur 4 au
  tableau 5.3) ; dans le parcours, une liste reste choisie à la main parce
  que le poste ouvert se lit après l'ouverture de l'écran. La règle de la
  fiche est gardée, la saisie directe reste une décision (section 9).

### 5.2 Tous les parcours

<!-- debut:s3-parcours -->
| N° | Rôle | Variante | Audit | Après S1 | Après S3 |
| --- | --- | --- | --- | --- | --- |
| 1a | operations_manager | menu, recommandation acceptée | 5 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 4 écran(s) : **5 geste(s)** | 5 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 4 écran(s) : **5 geste(s)** | 5 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 4 écran(s) : **5 geste(s)** |
| 1b | operations_manager | menu, camion choisi à la main | 6 clic(s), 1 champ(s), 1 liste(s), 0 fichier(s), 6 écran(s) : **8 geste(s)** | 6 clic(s), 1 champ(s), 1 liste(s), 0 fichier(s), 6 écran(s) : **8 geste(s)** | 6 clic(s), 1 champ(s), 1 liste(s), 0 fichier(s), 6 écran(s) : **8 geste(s)** |
| 1c | operations_manager | depuis Mon travail (tuile Affecter un camion, espace Chef de poste à l'arrivée depuis S1) | 0 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 0 écran(s) : **0 geste(s)** (arrêt) | 3 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 2 écran(s) : **3 geste(s)** | 3 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 2 écran(s) : **3 geste(s)** |
| 2a | logistician | menu, sur téléphone | 11 clic(s), 1 champ(s), 0 liste(s), 1 fichier(s), 8 écran(s) : **13 geste(s)** | 11 clic(s), 1 champ(s), 0 liste(s), 1 fichier(s), 8 écran(s) : **13 geste(s)** | 11 clic(s), 1 champ(s), 0 liste(s), 1 fichier(s), 8 écran(s) : **13 geste(s)** |
| 2b | logistician | depuis Mon travail (espace Production, tuile Rotations en cours), sur téléphone | 10 clic(s), 1 champ(s), 0 liste(s), 1 fichier(s), 8 écran(s) : **12 geste(s)** | 11 clic(s), 1 champ(s), 0 liste(s), 1 fichier(s), 9 écran(s) : **13 geste(s)** | 11 clic(s), 1 champ(s), 0 liste(s), 1 fichier(s), 9 écran(s) : **13 geste(s)** |
| 2c | logistician | depuis Mon travail (saisie rapide Déclarer un chargement, lot S3), sur téléphone | - | - | 4 clic(s), 1 champ(s), 0 liste(s), 1 fichier(s), 1 écran(s) : **6 geste(s)** |
| Pa | logistician | page « Signaler une panne à l'atelier » (D-240), formulaire ouvert, sur téléphone | - | - | 2 clic(s), 1 champ(s), 2 liste(s), 1 fichier(s), 1 écran(s) : **6 geste(s)** |
| Pb | logistician | saisie rapide « Signaler une panne » (lot S3), écran ouvert, sur téléphone | - | - | 4 clic(s), 1 champ(s), 0 liste(s), 1 fichier(s), 0 écran(s) : **6 geste(s)** |
| Ka | operations_manager | menu, écran Kilométrage (relevés du voyage), sur téléphone | - | - | 5 clic(s), 2 champ(s), 0 liste(s), 0 fichier(s), 1 écran(s) : **7 geste(s)** |
| Kb | operations_manager | depuis Mon travail (saisie rapide Relevé kilométrique, lot S3), sur téléphone | - | - | 3 clic(s), 1 champ(s), 0 liste(s), 0 fichier(s), 1 écran(s) : **4 geste(s)** |
| 3a | fleet_manager | menu | 3 clic(s), 0 champ(s), 1 liste(s), 0 fichier(s), 3 écran(s) : **4 geste(s)** | 3 clic(s), 0 champ(s), 1 liste(s), 0 fichier(s), 3 écran(s) : **4 geste(s)** | 3 clic(s), 0 champ(s), 1 liste(s), 0 fichier(s), 3 écran(s) : **4 geste(s)** |
| 3b | fleet_manager | depuis Mon travail (espace Parc, à l'arrivée depuis S1) | 2 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 3 écran(s) : **2 geste(s)** (arrêt) | 5 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 5 écran(s) : **5 geste(s)** | 5 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 5 écran(s) : **5 geste(s)** |
| 4a | logistician | menu | 12 clic(s), 11 champ(s), 4 liste(s), 0 fichier(s), 8 écran(s) : **27 geste(s)** | 12 clic(s), 11 champ(s), 4 liste(s), 0 fichier(s), 8 écran(s) : **27 geste(s)** | 12 clic(s), 11 champ(s), 3 liste(s), 0 fichier(s), 8 écran(s) : **26 geste(s)** |
| 4b | logistician | depuis Mon travail (espace Carburant) | 5 clic(s), 3 champ(s), 2 liste(s), 0 fichier(s), 4 écran(s) : **10 geste(s)** (arrêt) | 4 clic(s), 3 champ(s), 2 liste(s), 0 fichier(s), 4 écran(s) : **9 geste(s)** | 4 clic(s), 3 champ(s), 2 liste(s), 0 fichier(s), 4 écran(s) : **9 geste(s)** |
| 4c | logistician | depuis Mon travail, saisie sur le terrain (D-241), sur téléphone | 3 clic(s), 2 champ(s), 2 liste(s), 0 fichier(s), 2 écran(s) : **7 geste(s)** | 3 clic(s), 2 champ(s), 2 liste(s), 0 fichier(s), 2 écran(s) : **7 geste(s)** | 3 clic(s), 2 champ(s), 2 liste(s), 0 fichier(s), 2 écran(s) : **7 geste(s)** |
| 5a | accountant | menu | 7 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 6 écran(s) : **7 geste(s)** | 8 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 6 écran(s) : **8 geste(s)** | 8 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 6 écran(s) : **8 geste(s)** |
| 5b | accountant | depuis Mon travail (espace Finance, à l'arrivée depuis S1) | 0 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 0 écran(s) : **0 geste(s)** (arrêt) | 8 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 7 écran(s) : **8 geste(s)** | 8 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 7 écran(s) : **8 geste(s)** |
| N | driver | rôle sans droit de lecture des rapports (chauffeur) | 1 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 1 écran(s) : **1 geste(s)** (arrêt) | 0 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 0 écran(s) : **0 geste(s)** | 0 clic(s), 0 champ(s), 0 liste(s), 0 fichier(s), 0 écran(s) : **0 geste(s)** |
| R | operations_manager | chercher un camion par son immatriculation et l'ouvrir | 0 clic(s), 1 champ(s), 0 liste(s), 0 fichier(s), 1 écran(s) : **3 geste(s)** (arrêt) | 0 clic(s), 1 champ(s), 0 liste(s), 0 fichier(s), 1 écran(s) : **3 geste(s)** | 0 clic(s), 1 champ(s), 0 liste(s), 0 fichier(s), 1 écran(s) : **3 geste(s)** |

Sources : audit, `docs/simplification/donnees/*.json` ; après S1, `donnees/apres-s1/` ; après S3, `donnees/apres-s3/` (mesuré le 2026-11-29). Généré par `comparer-s3.mjs`.
<!-- fin:s3-parcours -->

### 5.3 Formulaires (téléphone, 375 x 812, compte admin)

« Restant à saisir » = champs affichés à l'ouverture moins champs préremplis.
Un champ replié sous « Plus d'options » n'est pas compté à l'ouverture (il
n'est pas affiché), comme dans l'audit.

<!-- debut:s3-formulaires -->
| Formulaire | Champs à l'ouverture, avant → après (repliés) | Préremplis, avant → après | Restant à saisir, avant → après | Écart | Restant à saisir, site choisi en haut | Cibles sous 44 px, avant → après |
| --- | --- | --- | --- | --- | --- | --- |
| Nouveau voyage | 8 → 6 (+ 2) | 1 → 1 | 7 → 5 | -2 | 3 | 9 / 10 → 1 / 8 |
| Affectation modifiée (Dispatch) | 4 → 4 | 3 → 3 | 1 → 1 | 0 | 1 | 4 / 5 → 0 / 5 |
| Étape du voyage (arrivée au chargement) | 2 → 2 | 1 → 1 | 1 → 1 | 0 | 1 | 3 / 4 → 1 / 4 |
| Fiche de rotation FR (saisie) | 13 → 13 | 1 → 1 | 12 → 12 | 0 | 12 | 16 / 17 → 15 / 17 |
| Relevé de pesée de l'agent FCBG (saisie) | 33 → 33 | 1 → 1 | 32 → 32 | 0 | 32 | 37 / 38 → 37 / 38 |
| Relevé kilométrique FKM (saisie) | 15 → 15 | 1 → 1 | 14 → 14 | 0 | 14 | 18 / 19 → 15 / 19 |
| Pointage des engins FP (saisie) | 27 → 27 | 1 → 1 | 26 → 26 | 0 | 26 | 30 / 31 → 30 / 31 |
| Distribution de carburant FC (saisie) | 23 → 23 | 1 → 1 | 22 → 22 | 0 | 22 | 27 / 28 → 26 / 28 |
| Fiche de distribution FC (impression) | 4 → 4 | 1 → 3 | 3 → 1 | -2 | 1 | 5 / 5 → 4 / 6 |
| Livraison de carburant CBG | 7 → 7 | 1 → 1 | 6 → 6 | 0 | 5 | 9 / 9 → 5 / 9 |
| Réception en cuve sur le terrain (D-241) | 7 → 7 | 2 → 2 | 5 → 5 | 0 | 5 | 4 / 10 → 4 / 11 |
| Réception en cuve FCL (saisie) | 20 → 20 | 1 → 1 | 19 → 19 | 0 | 19 | 21 / 23 → 21 / 23 |
| Immobilisation FIMM (saisie) | 18 → 18 | 1 → 1 | 17 → 17 | 0 | 17 | 19 / 21 → 19 / 21 |
| Immobilisation (ancienne déclaration directe) | - → - | - → - | - → - | - | - | - → - |
| Ordre de travail | 14 → 6 (+ 8) | 2 → 2 | 12 → 4 | -8 | 4 | 15 / 16 → 2 / 8 |
| Déclarer un problème | 4 → 4 | 1 → 1 | 3 → 3 | 0 | 3 | 5 / 6 → 1 / 6 |
| Signaler une panne à l'atelier | 6 → 6 | 1 → 1 | 5 → 5 | 0 | 5 | 3 / 9 → 1 / 9 |
| Ouvrir un poste | 4 → 4 | 1 → 2 | 3 → 2 | -1 | 1 | 5 / 6 → 1 / 6 |
| Coût | 11 → 7 (+ 4) | 1 → 1 | 10 → 6 | -4 | 5 | 13 / 13 → 3 / 9 |
| Facture Neemba | 13 → 13 | 1 → 1 | 12 → 12 | 0 | 12 | 17 / 17 → 11 / 17 |
| Réconciliation | 6 → 4 (+ 2) | 1 → 3 | 5 → 1 | -4 | 1 | 8 / 8 → 2 / 6 |
| Paiement fournisseur | - → - | - → - | - → - | - | - | - → - |
| Véhicule ou engin | 9 → 5 (+ 4) | 0 → 0 | 9 → 5 | -4 | 4 | 11 / 11 → 3 / 7 |
| Chauffeur | 17 → 10 (+ 7) | 2 → 2 | 15 → 8 | -7 | 7 | 18 / 19 → 7 / 12 |
| Bon de commande | 9 → 9 | 1 → 1 | 8 → 8 | 0 | 8 | 12 / 12 → 7 / 12 |
| Objectif de production | 9 → 9 | 1 → 1 | 8 → 8 | 0 | 7 | 10 / 11 → 6 / 11 |
| Compte utilisateur | 9 → 9 | 2 → 2 | 7 → 7 | 0 | 7 | 12 / 12 → 7 / 12 |
| Déclarer un chargement (saisie rapide) | - → 5 | - → 3 | - → 2 | - | 2 | - → 7 / 10 |
| Relevé kilométrique (saisie rapide) | - → 2 | - → 1 | - → 1 | - | 1 | - → 4 / 10 |
| Signaler une panne (saisie rapide) | - → 3 | - → 1 | - → 2 | - | 2 | - → 3 / 21 |

Sur les 25 formulaires rendus avant et après : 292 → 265 champs à l'ouverture, 30 → 35 préremplis, 262 → 230 restant à saisir ; cibles sous 44 px 331 / 360 → 229 / 335 ; 27 champs facultatifs repliés sous « Plus d'options » ; avec un site choisi en haut de l'écran : 222 restant à saisir.

Sources : audit, `docs/simplification/donnees/*.json` ; après S1, `donnees/apres-s1/` ; après S3, `donnees/apres-s3/` (mesuré le 2026-11-29). Généré par `comparer-s3.mjs`.
<!-- fin:s3-formulaires -->

### 5.4 Téléphone

<!-- debut:s3-mobile -->
| Mesure (375 x 812, compte admin) | Audit | Après S1 | Après S3 |
| --- | --- | --- | --- |
| Cibles sous 44 px, écrans quotidiens | 529 / 610 (87 %) | 530 / 632 (84 %) | 201 / 692 (29 %) |
| Mon travail : hauteur (écrans) | 3,3 | 4,8 | 3,4 |
| Mon travail : cibles sous 44 px | 10 / 27 | 11 / 49 | 0 / 67 |
| Menu en tiroir : cibles sous 44 px | 88 / 88 | 13 / 13 | 1 / 14 |
| Barre du haut : cibles sous 44 px | 5 / 5 | 5 / 5 | 2 / 5 |

| Écran (375 x 812) | Cibles sous 44 px : audit | après S1 | après S3 | Hauteur (écrans) : audit → S1 → S3 |
| --- | --- | --- | --- | --- |
| Mon travail | 10 / 27 | 11 / 49 | 0 / 67 | 3,3 → 4,8 → 3,4 |
| Tableau de bord | 53 / 53 | 53 / 53 | 34 / 69 | 9,8 → 9,8 → 10,3 |
| Mes validations | 2 / 2 | 2 / 2 | 2 / 4 | 1,4 → 1,4 → 1,3 |
| Dispatch | 28 / 52 | 28 / 52 | 28 / 55 | 4,2 → 4,2 → 4,5 |
| Voyages & Rotations (liste) | 8 / 15 | 8 / 15 | 8 / 16 | 1,6 → 1,6 → 1,8 |
| Voyage (fiche) | 33 / 33 | 33 / 33 | 12 / 35 | 3,1 → 3,1 → 3,2 |
| Mon poste (chef de poste) | 0 / 1 | 0 / 1 | 0 / 1 | 0,9 → 0,9 → 0,9 |
| Carte des événements | 10 / 10 | 10 / 10 | 10 / 11 | 1,9 → 1,9 → 1,9 |
| Postes de travail | 31 / 31 | 31 / 31 | 5 / 32 | 1,4 → 1,4 → 1,5 |
| Kilométrage | 13 / 13 | 13 / 13 | 13 / 13 | 1,7 → 1,7 → 1,8 |
| Pesée CBG | 11 / 12 | 11 / 12 | 11 / 12 | 1,7 → 1,7 → 1,9 |
| Événements terrain | 38 / 38 | 38 / 38 | 3 / 39 | 1,3 → 1,3 → 1,5 |
| Contrôles et clôtures | 0 / 2 | 0 / 2 | 0 / 3 | 0,9 → 0,9 → 0,9 |
| Véhicules et engins (liste) | 51 / 51 | 51 / 51 | 6 / 52 | 2,8 → 2,8 → 2,9 |
| Immobilisations | 34 / 34 | 34 / 34 | 6 / 35 | 2,3 → 2,3 → 2,5 |
| Interventions Neemba | 24 / 24 | 24 / 24 | 4 / 25 | 1,7 → 1,7 → 1,8 |
| Distribution aux engins | 23 / 29 | 23 / 29 | 5 / 30 | 2 → 2 → 2,2 |
| Livraisons et factures CBG | 22 / 28 | 22 / 28 | 4 / 29 | 2,3 → 2,3 → 2,5 |
| Réceptions, cuves et inventaires | 31 / 37 | 31 / 37 | 9 / 38 | 3 → 3 → 3,2 |
| Carburant sur le terrain (D-241) | 4 / 10 | 4 / 10 | 4 / 11 | 1,6 → 1,6 → 1,5 |
| Magasin sur le terrain (D-241) | 5 / 10 | 5 / 10 | 3 / 11 | 1,4 → 1,4 → 1,4 |
| Pneus sur le terrain (D-241) | 1 / 1 | 1 / 1 | 0 / 2 | 0,9 → 0,9 → 0,9 |
| Réconciliation mensuelle | 20 / 20 | 20 / 20 | 3 / 21 | 1,2 → 1,2 → 1,4 |
| Facturation | 25 / 25 | 25 / 25 | 2 / 26 | 1 → 1 → 1,1 |
| Coûts | 21 / 21 | 21 / 21 | 4 / 23 | 1,4 → 1,4 → 1,5 |
| Rapports | 8 / 8 | 8 / 8 | 4 / 9 | 2 → 2 → 2,1 |
| Centre de pilotage | 15 / 15 | 15 / 15 | 13 / 15 | 1,6 → 1,6 → 1,7 |
| Prévisions et optimisation (D-244) | 8 / 8 | 8 / 8 | 8 / 8 | 0,9 → 0,9 → 0,9 |

Sources : audit, `docs/simplification/donnees/*.json` ; après S1, `donnees/apres-s1/` ; après S3, `donnees/apres-s3/` (mesuré le 2026-11-29). Généré par `comparer-s3.mjs`.
<!-- fin:s3-mobile -->

Lecture : sur les 28 écrans quotidiens de l'audit, la part des cibles sous
44 px passe de 87 % (audit) et 84 % (après S1) à 29 %. Mon travail redescend
de 4,8 à 3,4 écrans de haut sur téléphone, saisies rapides comprises, et n'a
plus aucune cible sous 44 px. Ce qui reste sous 44 px vient de boutons et de
liens écrits avec des classes propres à chaque écran (Dispatch, Centre de
pilotage, Kilométrage, Pesée CBG, Prévisions : à reprendre écran par écran,
section 7). Contrepartie mesurée : des écrans un peu plus hauts (le tableau
de bord de 9,8 à 10,3 écrans), parce que chaque cible est plus haute.

### 5.5 Menu de niveau 1

<!-- debut:s3-menu -->
| Rôle | Entrées du niveau 1 à l'arrivée (Mon travail compris) | Espace à l'arrivée |
| --- | --- | --- |
| admin | 8 | Espace Direction |
| director | 8 | Espace Direction |
| operations_manager | 9 | Espace Chef de poste |
| fleet_manager | 9 | Espace Parc |
| maintenance_chief | 9 | Espace Maintenance |
| logistician | 9 | Espace Carburant |
| accountant | 9 | Espace Finance |
| driver | 7 | Espace Production |
| contract_manager | 9 | Espace Finance |

Sources : audit, `docs/simplification/donnees/*.json` ; après S1, `donnees/apres-s1/` ; après S3, `donnees/apres-s3/` (mesuré le 2026-11-29). Généré par `comparer-s3.mjs`.
<!-- fin:s3-menu -->

### 5.6 Captures

`docs/simplification/captures/apres-s3/` : fin de chaque parcours
(`parcours-2c.jpg` : chargement enregistré, justificatif déposé, départ et
relevé proposés ; `parcours-Pb.jpg`, `parcours-Kb.jpg`), saisies rapides au
téléphone (`telephone-saisie-chargement.jpg`, `telephone-saisie-releve-km.jpg`,
`telephone-saisie-panne.jpg`) et écrans quotidiens (`telephone-mon-travail.jpg`,
`telephone-voyage.jpg`...), à comparer aux captures de même nom de l'audit
(`captures/`) et du lot S1 (`captures/apres-s1/`).

## 6. Contrôles

Exécutés le 2026-11-29 sur la branche (poste Windows 11, Chromium de
Playwright 1.64.1).

| Contrôle | Résultat |
| --- | --- |
| `npm run typecheck` | 0 erreur (baseline 0) |
| `bash scripts/ci-qualite.sh` | 0 erreur de lint, 9 avertissements (baseline 9) ; ordre des migrations conforme (aucune migration ajoutée) ; 0 écriture directe |
| `npx vitest run` | 123 fichiers, 857 tests verts, 2 à faire ; garde des actions mortes verte (tables et fonctions appelées présentes dans les migrations) ; nouveaux : `operationsRapides.test.ts`, `contexteSaisie.test.ts` |
| E2E des écrans touchés (`saisies-rapides`, `navigation-niveaux`, `espaces-metier`) | 21 verts sur 21 |
| Après fusion de `origin/main` (`4f2f02f`, script SQL du jeu d'exemple seulement) et ajout des saisies terrain au niveau 1 : `navigation-niveaux`, `espaces-metier`, `saisies-rapides`, `routes`, `mes-validations`, `pneus`, `stocks-magasin`, `voyages`, `postes`, `rapports` | 45 verts sur 45 |
| Suite E2E complète (`E2E_PORT=5545 E2E_OUT_DIR=dist-e2e-s3`) | 281 tests : 256 verts, 23 sautés, 2 en échec : `fiches.spec.ts:163` (saisie FC au gabarit) et `hors-ligne.spec.ts:67` (coquille précachée), les deux échecs déjà constatés sur `origin/main` avant les lots S1 et S2 (documents 02 et 03, section Contrôles) ; même nature d'erreur ici |

Nouveau test E2E : `e2e/saisies-rapides.spec.ts` (8 tests, téléphone
375 x 812, droits de la matrice rejouée) : voyage déduit, trois étapes par
`avancer_voyage` sans donnée de poids, observation sur la dernière, arrêt
sur la première étape refusée, déchargement depuis la fiche du camion,
moment du relevé déduit et clavier numérique, panne avec camion du contexte
et photo ensuite, fiche de distribution ouverte avec son numéro, opérations
proposées selon le rôle, sections repliées de Mon travail, raccourcis de la
fiche du camion. Test adapté, aucun supprimé : `navigation-niveaux.spec.ts`
(« Saisies rapides » remplace « Véhicules et engins » au niveau 1 du
responsable des opérations).

## 7. Restes

| Reste | Pourquoi | Suite proposée |
| --- | --- | --- |
| Saisie directe d'un plein et d'un pointage sur téléphone, sans feuille | La règle actuelle l'interdit (fiche de distribution, une seule porte ; aucun pointage hors fiche). Le lot raccourcit le chemin sans y toucher. | Décision du propriétaire (point 2 de D-262) ; puis fonctions serveur `_terrain` idempotentes, comme pour la mise en cuve (D-241), validation par une autre personne conservée. |
| Chargement et déchargement rapides en ligne seulement | `avancer_voyage` n'est pas dans la liste blanche hors ligne (les étapes déclarées par la tablette passent par une confirmation du bureau, D-213). | Décider si une étape saisie au web sans réseau doit être mise en file puis confirmée, comme celles de la tablette. |
| Grilles des fiches (rotations, distribution, pointage, pesée de l'agent) toujours en tableau sur téléphone, avec défilement horizontal | Socle commun des fiches (`SaisieFiche`), à reprendre d'un bloc. | Lot suivant : une ligne de fiche = une carte verticale (audit, irritant 7). |
| Cibles sous 44 px qui restent | Boutons et liens écrits avec des classes propres à chaque écran (`px-2 py-1 text-xs`), tableaux de bureau ; mesure en 5.4. | Les reprendre écran par écran avec `cible-telephone`, en commençant par les écrans du tableau 5.4 les plus chargés. |
| Photo hors connexion | La file hors ligne ne transporte pas de fichier (D-241, point 4). | Inchangé : l'écran dit que la photo se joint une fois la saisie reçue. |
| Codes de fiche seuls dans les tuiles « Saisir une fiche FR », « Saisir une fiche FP » | Libellés vérifiés par des tests E2E existants (espaces métier). | Renommer avec `libelleFiche` en adaptant ces tests (lot vocabulaire suivant). |
| « Déclarer un problème » et « Signaler une panne » voisins dans l'espace Production | Deux circuits distincts (qualification par l'exploitation, D-216 ; demande à l'atelier, D-240). | Au client de dire s'il veut un seul geste « Signaler un problème » qui oriente. |
| Mesures d'usage (temps de saisie, erreurs, abandons) | Aucune instrumentation d'usage ; aucun utilisateur observé. | À mesurer avec les équipes de KOGON pendant le pilote. |

## 8. Rejouer

```bash
MESURE_PARCOURS=1 MESURE_DOSSIER=apres-s3 E2E_PORT=5546 E2E_OUT_DIR=dist-e2e-s3m \
  npx playwright test e2e/mesure-parcours.spec.ts -g "A\. |B\. |C\. |D\. "
# Formulaires avec un site choisi dans la barre du haut (colonne « site choisi » du tableau 5.3)
MESURE_SITE_CHOISI=1 MESURE_PARCOURS=1 MESURE_DOSSIER=apres-s3 E2E_PORT=5546 E2E_OUT_DIR=dist-e2e-s3m \
  npx playwright test e2e/mesure-parcours.spec.ts -g "D\. "
node docs/simplification/donnees/scripts/comparer-s3.mjs
```

Méthode du bloc D complétée par ce lot : un champ d'un bloc replié (« Plus
d'options ») n'est pas compté à l'ouverture, il est compté à part
(`champs_replies`). Aucun formulaire de l'audit n'avait de champ dans un bloc
replié (vérifié sur `origin/main` : aucun `<details>` dans ces formulaires),
la référence n'est donc pas changée. Le jeu de mesure a deux sites et aucun
site choisi : le site n'y est pas prérempli ; la colonne « site choisi »
montre l'effet quand le site est choisi en haut de l'écran (ou, en
production, quand un seul site existe).

## 9. Décision proposée D-262

**D-262 (proposée, 2026-11-29, lot S3 du mandat de simplification) :
opérations rapides, formulaires intelligents et téléphone.**

1. **Saisies rapides.** Les opérations les plus fréquentes du terrain ont
   chacune un écran court (`/saisie-rapide/...`) : déclarer un chargement,
   déclarer un déchargement, relevé kilométrique, signaler une panne, pleins
   du poste, pointage des engins. Le système reprend ce qu'il sait (camion
   du contexte, voyage du jour, chauffeur, trajet, étapes restantes, moment
   du relevé, heure présente) ; l'utilisateur ne saisit que le nouveau
   (heures corrigées, observation, compteur, panne) et joint la photo sur le
   même écran. Accès : page « Saisies rapides » au niveau 1 des rôles de
   terrain, bloc en tête de Mon travail, tuiles des espaces, fiche du camion,
   étape suivante du voyage.
2. **Mêmes fonctions serveur, aucune règle contournée.** Chargement et
   déchargement par `avancer_voyage` (une étape après l'autre, ordre et heure
   contrôlés par le serveur, aucune pesée KOGON) ; relevé par
   `saisir_releve_compteur` ; panne par `creer_demande_atelier` ; pleins et
   pointages par la fiche du poste, validée par une autre personne. **À
   décider par le propriétaire** : ouvrir ou non la saisie directe d'un plein
   et d'un pointage sur téléphone, sans feuille (dérogation du même type que
   D-241). Option par défaut retenue sans réponse : la fiche reste la seule
   porte, l'écran rapide retrouve la fiche du jour.
3. **Formulaires.** Une valeur déjà connue est préremplie, avec sa source
   affichée sous le champ (site de la barre du haut, du compte ou seul site ;
   poste ouvert ; seule cuve, seul contrat, seul dépôt, seule base admise ;
   dernière devise ; camion du contexte) ; jamais une valeur supposée, jamais
   un champ déjà rempli remplacé. Les champs facultatifs sont repliés sous
   « Plus d'options » (dépliés en modification) ; rien n'est retiré.
4. **Téléphone.** Les composants communs offrent des cibles de 44 px au
   moins sous 768 px (`cible-tactile`, `cible-tactile-sm`,
   `cible-telephone`), sans changer le bureau ; Mon travail ne déplie à
   l'arrivée que « À faire maintenant » ; les saisies rapides gardent leur
   action principale fixée en bas, au pouce.
5. **Menu.** « Saisies rapides » entre au niveau 1 des rôles de terrain ;
   « Pneus sur le terrain » (niveau 1 du responsable de flotte, au menu pour
   tous les comptes qui lisent la flotte) et « Magasin sur le terrain »
   (niveau 1 du logisticien) aussi, à la demande de la session mobile. Le
   niveau 1 reste de 4 à 8 écrans par rôle ; ce qui en sort reste au
   niveau 2.
6. Aucune migration, aucun droit, rôle, licence ni matrice modifié ; la
   navigation par niveaux (D-260) et le vocabulaire (D-261) sont repris.

Points pour le propriétaire : la saisie directe des pleins et des pointages
(point 2) ; la mise en file hors connexion des étapes de chargement saisies
au web (section 7) ; la liste des rôles qui ont « Saisies rapides » au
niveau 1 (option par défaut : administrateur, responsable des opérations,
responsable de flotte, logisticien, chauffeur).
