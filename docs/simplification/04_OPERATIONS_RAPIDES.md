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
| Navigation | `src/routes/catalogue.ts`, `src/routes/niveaux.ts`, `src/routes/RouteurApp.tsx` | Sept routes (page d'entrée et six écrans) ; « Saisies rapides » au niveau 1 de l'administrateur, du responsable des opérations, du responsable de flotte, du logisticien et du chauffeur. |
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
<!-- fin:s3-operations -->

### 5.2 Tous les parcours

<!-- debut:s3-parcours -->
<!-- fin:s3-parcours -->

### 5.3 Formulaires (téléphone, 375 x 812, compte admin)

« Restant à saisir » = champs affichés à l'ouverture moins champs préremplis.
Un champ replié sous « Plus d'options » n'est pas compté à l'ouverture (il
n'est pas affiché), comme dans l'audit.

<!-- debut:s3-formulaires -->
<!-- fin:s3-formulaires -->

### 5.4 Téléphone

<!-- debut:s3-mobile -->
<!-- fin:s3-mobile -->

### 5.5 Menu de niveau 1

<!-- debut:s3-menu -->
<!-- fin:s3-menu -->

## 6. Contrôles

(complété après exécution)

## 7. Restes

(complété après exécution)

## 8. Rejouer

```bash
MESURE_PARCOURS=1 MESURE_DOSSIER=apres-s3 E2E_PORT=5546 E2E_OUT_DIR=dist-e2e-s3m \
  npx playwright test e2e/mesure-parcours.spec.ts -g "A\. |B\. |C\. |D\. "
node docs/simplification/donnees/scripts/comparer-s3.mjs
```

## 9. Décision proposée D-262

(complété après exécution)
