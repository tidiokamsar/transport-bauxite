# SIGTB : document de remise au propriétaire

KOGON MINING SARL. Rédigé le 2026-11-22 à 22:17 UTC (`date -u`), sur `origin/main` `b945616`, par lecture du dépôt (aucun accès au serveur) ; mis à jour le 2026-11-22 vers 22:45 UTC après le déploiement de `ada5865` (fiche FER D-179, décisions des fiches D-180), contrôlé sur le serveur. C'est le document unique prévu par la « Condition d'arrêt » de `CLAUDE.md` : l'état par jalon, les preuves, et la liste exacte de ce que le propriétaire doit saisir ou fournir pour que le jalon J1 devienne « utilisable ».

Vocabulaire (CLAUDE.md, bloc 1, section 5). Six états, chacun avec sa preuve :

| État | Ce que cela veut dire pour vous | Preuve |
|---|---|---|
| Développé | Le code existe | Branche |
| Testé | Les règles sont vérifiées par des tests automatiques | Tests pgTAP (base de données), unitaires, E2E |
| Fusionné | Le code est dans la version de référence | PR sur `main` |
| Déployé | Le code tourne sur https://sigtb.infranetgn.com | SHA constaté, migrations, contrôles après déploiement |
| Utilisable | Vos équipes peuvent travailler avec : comptes réels, données réelles saisies, guide du rôle | Comptes et référentiels réels |
| Validé | Vos acteurs métier ont rejoué le scénario et signé un PV | PV signé |

**« Déployé » ne veut dire ni « livré » ni « utilisable ».** Au 2026-11-22, aucune fonctionnalité n'est « utilisable » ni « validée » : aucune donnée réelle n'est saisie et aucun PV n'existe.

---

## 1. Synthèse

**En production.** La plateforme tourne sur https://sigtb.infranetgn.com, version `ada5865` (129 migrations, jusqu'à `20261207110000`), déployée le 2026-11-22 vers 22:35 UTC (journal `docs/SIGTB_2.0_HEBERGEMENT_VPS.md` section 11). Chaque déploiement de la série du 2026-11-22 a été précédé d'une sauvegarde, a rejoué les tests de la base sur le serveur et s'est terminé par un test de restauration « identique ». Sont en production : toute la chaîne J1 (planification, postes, dispatch, voyages, relevés kilométriques, pesée et relevés CBG, rapprochement, facture CBG signée par le Directeur Général, recouvrement) ; les registres J2 (Neemba, carburant, pneus, achats, stocks) ; le pilotage J3 (centre de pilotage, mes validations, centre des décisions devenu centre de contrôle) ; les lots 2 et 4 à 15 du cahier directeur (appareils, synchronisation, GPS et carte, flotte et géorepérage, événements terrain, centre de contrôle, cycles et jumeau 2D, dispatch recommandé, simulation) ; les **25 fiches du catalogue D-144**, chacune imprimée, saisie et validée dans son module, l'effet métier n'ayant lieu qu'à la validation par une autre personne (D-138, D-170 à D-176, D-179), les saisies directes qu'elles remplacent étant retirées des écrans (D-180) ; les documents officiels branchés sur leurs données (D-146, D-175) et leur PDF produit et archivé par le serveur (D-177). La base contient le jeu de **données d'exemple** D-084 (identifiants `dec0de00-`, numéros `DEMO-`, bandeau visible), désigné comme état de référence par D-099.

**Testé, mais en attente de matériel.** L'application Android « SIGTB Terrain » (lot 3) est compilée et passe 37 tests automatiques. En revanche, aucune tablette réelle n'a été enregistrée et aucune position réelle n'a été reçue. Les lots 2 à 9 ne peuvent donc pas atteindre leur critère de sortie (D-150, A8) : ils restent « testés et déployés », jamais « terminés ». Le lot 18 (télématique) attend le choix d'un boîtier.

**En attente d'une décision ou de données du propriétaire.** Sans vos données, rien n'est calculable : contrats CBG et Neemba avec tarifs par engin, engins et tares validées, chauffeurs et habilitations, sites, zones et routes, shifts, objectifs, tolérance de pesée, comptes réels. Décisions attendues : cible de la sauvegarde hors serveur, activation de la double authentification, texte de la note d'information et cadre légal de la géolocalisation, tablette, clé de signature et distribution de l'application, échantillon de tickets CBG (OCR), durée de données réelles avant les lots 16 et 17, boîtier télématique, reprise des revues indépendantes et des tests longs (section 4).

**Conditions pour démarrer l'exploitation réelle.**
1. Votre accord explicite pour purger les données d'exemple (D-099, arrêt D-069).
2. Avant cette purge, la reprise des revues indépendantes et des suites de tests longues, comme le prévoient D-085 et D-093.
3. La purge, par la commande de la section 3, étape 0.
4. La saisie des référentiels dans l'ordre de la section 3.
5. Le rejeu d'une période complète par vos acteurs réels, puis le PV (J1 « validé »).

Dès la première saisie réelle, tout déploiement en production passe en « toujours demander » (CLAUDE.md, bloc 1, section 4).

---

## 2. État par jalon et par lot

### 2.1 Jalons

| Jalon | Développé | Testé | Fusionné | Déployé | Utilisable | Validé |
|---|---|---|---|---|---|---|
| J1 Recette CBG | Oui | Oui (pgTAP ; E2E sur API simulée seulement) | Oui | Oui | **Non** : référentiels, contrats, comptes réels absents | Non |
| J2 Coûts | Oui, avec manques (ci-dessous) | Oui | Oui | Oui | Non | Non |
| J3 Pilotage | Oui | Oui | Oui | Oui | Non (sans données réelles, les indicateurs sont vides) | Non |
| J4 Extensions | Partiel, sur déclencheur | Partiel | Partiel | Partiel | Non | Non |

**J1. Recette** (planning, poste, dispatch, rotation, relevés kilométriques, ticket CBG, rapprochement, facture CBG, encaissement).
- Écrans : Planification, Postes de travail, Dispatch, Voyages & Rotations, Kilométrage, Pesée CBG, Contrats & Finance > Réconciliation mensuelle, Facturation, Recouvrement (`src/components/Layout/menu.ts`).
- Règles serveur clés :
  - cycle du voyage par `creer_voyage` et `avancer_voyage`, journal immuable `trip_events` ;
  - tare versionnée, figée dans chaque rotation (D-095) ;
  - import du relevé CBG par `importer_releve_cbg_v2` ;
  - acceptation des tonnes au rapprochement (D-148) ;
  - net SIGTB conservé à côté du net CBG, avec l'écart au seuil (D-151, D-155) ;
  - facture signée par le seul Directeur Général, avoir pour corriger (D-029) ;
  - pièces jointes privées (D-083).
- Preuves de déploiement : journal `docs/SIGTB_2.0_HEBERGEMENT_VPS.md` section 11, releases depuis `32c1d89` (2026-11-10) jusqu'à `9bd023e`.
- Manques pour « utilisable » : section 3.
- Manques techniques :
  - aucun parcours J1 de bout en bout rejoué contre une vraie base : tous les E2E utilisent l'API simulée `e2e/api-simulee.ts` ;
  - aucun test pgTAP dédié au net SIGTB ni à la consolidation (`docs/SIGTB_TEST_STRATEGY.md` section 8).

**J2. Coûts.**
- Écrans : Maintenance (Immobilisations, Interventions Neemba), Contrats & Finance > Contrôle factures Neemba, Carburant (cinq écrans), Pneus, Stocks & Achats.
- Manques constatés :
  - le moteur de décompte de location (`src/domain/location/decompte.ts`, 27 tests) n'est branché à aucun écran ;
  - le contrôle des factures Neemba se fait sur les heures pointées et les km validés, sans franchise, minimum ni plafond (`docs/guides/guide-financier.md` section 2) ;
  - le rapprochement bon de commande, réception, facture est absent (`docs/SIGTB_MODULE_COVERAGE_MATRIX.md`, section 2, J2, écart 2).

**J3. Pilotage.**
- Écrans : Tableau de bord, Mes validations, Centre de pilotage, Centre des décisions, Rapports.
- Le Centre des décisions est devenu le centre de contrôle (D-160, D-161) : prise en charge sous 15, 30 ou 60 min selon la priorité, escalade au Directeur Général, courriels pour les priorités critique et élevée. Les courriels partent par une tâche planifiée (`/etc/cron.d/sigtb-courriels`).
- Aucun pilotage d'une semaine sans tableur n'a été rejoué.

**J4. Extensions.**
- Déployés : HSE de base, moyens généraux, documents officiels et PDF produits par le serveur (D-175, D-177).
- Non commencés, faute de déclencheur (D-150, A3 et A4) : OCR des tickets, prévisions et IA, dispatch automatique, portails partenaires, signature électronique qualifiée.
- Écrans retirés du menu : Capteurs IoT, Jauges connectées, Environnement (non repris).

### 2.2 Lots du cahier directeur (`docs/SIGTB_CAHIER_DES_CHARGES_DIRECTEUR.md` section 14)

La colonne « Déployé » renvoie au journal `docs/SIGTB_2.0_HEBERGEMENT_VPS.md` section 11 : sauvegarde, migrations, tests de la base sur le serveur, restauration identique. Aucune ligne n'est « utilisable » ni « validée ».

| Lot | Objet | Décision | Testé (preuve) | Fusionné | Déployé | Critère de sortie |
|---|---|---|---|---|---|---|
| 0 | Audit | D-150 | Sans objet (document `docs/SIGTB_AUDIT_EXISTANT.md`) | PR #147 | Sans objet | Atteint sur le papier : 16 anomalies classées |
| 1 | Architecture cible | D-150 | Sans objet (`docs/SIGTB_ARCHITECTURE_CIBLE.md`) | PR #147 | Sans objet | Atteint sur le papier |
| 2 | Appareils (tablettes, boîtiers) | D-152 | pgTAP 80 (48 assertions) | PR #152 | `a65a87e` (109 migrations) | **Ouvert** : aucune tablette réelle enregistrée |
| 3 | Application Android | D-153, D-157 | Compilation et 37 tests JVM ; aucun test sur appareil | PR #151, #157, #160 | Sans objet (application non distribuée) | **Ouvert** : aucune position réelle collectée |
| 4 | Hors ligne et synchronisation | D-154 | pgTAP 75 | PR #152 | `a65a87e` | **Ouvert** : coupure et reprise non testées sur tablette |
| 5 | Backend GPS et carte | D-156, D-157 | pgTAP 81 (48) | PR #155 | `106d8cd` (110 ; PostGIS actif) | **Ouvert** : aucun déplacement réel visible |
| 6, 7 | Intelligence flotte, historique, géorepérage | D-158 | pgTAP 82 | PR #156 | `dfc929b` (112) | **Ouvert** : aucune position réelle |
| 8 | Événements et déclarations terrain | D-159 | pgTAP 83 (47) | PR #156 | `dfc929b` | **Ouvert** : aucune déclaration réelle |
| 9 | Centre de contrôle | D-160, D-161 | pgTAP 84 (54), vitest | PR #158, #161 | `f39d97a` (114), `32c7d56` (115) | **Ouvert** : aucun incident réel traité |
| 10 | Intégration métier (tonnage) | D-148, D-149, D-155 | Scénario manuel consigné, pgTAP existants mis à jour ; pas de pgTAP dédié | PR #150, #152 | `a65a87e` | Ouvert : à vérifier sur données réelles |
| 11, 12 | Jumeau numérique 2D, cycles et files | D-162 | pgTAP 85 (29) | PR #162 | `b45d43e` (117) | Ouvert : indicateurs sans données vérifiables |
| 13, 14 | Dispatch assisté et recommandé | D-163, D-164 | pgTAP 86 | PR #163, #167, #168, #169 | `b45d43e`, puis `9bd023e` (126) | Ouvert : aucun dispatch avec ressources réelles |
| 15 | Simulation et réaffectation proposée | D-165 | pgTAP 87 (47) | PR #173 | `b945616` (127) | Ouvert : à rejouer sur données réelles |
| 16 | Optimisation de production | - | - | - | - | Non commencé : durée de données réelles à fixer (D-150, A4) |
| 17 | Dispatch automatique contrôlé | - | - | - | - | Non commencé : même condition, plus un pilote concluant (CDC 18) |
| 18 | Télématique professionnelle | - | - | - | - | Non commencé : choix du boîtier |
| 19 | Industrialisation | D-166 | Volet documentaire : sécurité, tests, runbook, changelog, rapport de pilote, 3 guides | PR #170, #171 | Sans objet | **Ouvert** : aucun pilote exécuté (`docs/SIGTB_PILOT_REPORT.md` section 0) |

État de la qualité au 2026-11-22 :
- 0 erreur TypeScript et 41 avertissements lint (`.github/ci-baseline.env`) ;
- 81 fichiers pgTAP (rejeu local sur l'image Postgres de la production, 17.6.1.136), 69 fichiers de tests unitaires et 160 tests E2E (50 fichiers) sur API simulée, tous verts au 2026-11-22.

### 2.3 Fiches terrain et documents officiels (D-137 à D-180)

| Objet | Décisions | Testé (preuve) | Fusionné | Déployé | Utilisable |
|---|---|---|---|---|---|
| Socle des fiches (quatre gestes, numéro et code-barres, rien ne compte avant validation) | D-138, D-170, D-176 | pgTAP 71, 76, 77 ; E2E fiches | PR #136, #159, #164 | `f39d97a`, `9bd023e` | Non : comptes et référentiels réels absents |
| 25 fiches : FR, FC, FRET, FCBG (pilotes) ; FP, FAV, FKM ; FPN, FPM, FEV, FACC ; FIMM, FM, FCL, FJC, FTC ; FCS, FPR, FDEM, FRE, FST, FRS, FTR, FINV ; FER | D-138 à D-145, D-171 à D-174, D-179 | pgTAP 76 (liste des 25 opérationnelles) ; scénarios de bout en bout rejoués en conteneur jetable par lot ; E2E | PR #164, #175 | `9bd023e`, `ada5865` | Non |
| Retrait des saisies directes couvertes par une fiche ; validation d'une fiche de cuve = décision du registre carburant si la cuve est ouverte | D-180 | E2E 160/160 ; scénario carburant en conteneur jetable | PR #175 | `ada5865` | Non |
| Documents officiels : état mensuel, état CBG, rapport de production, rapport journalier, facture CBG, PV d'inventaire, bon de commande, ordre de paiement, état contradictoire Neemba | D-137, D-146, D-175, D-176 | pgTAP 78 (54) | PR #134, #164 | `9bd023e` | Non : cachet physique DG à enregistrer (étape 7) |
| PDF des documents produit et archivé par le serveur (empreinte, jamais remplacé) | D-177 | Scénario SQL en conteneur ; composition vérifiée hors serveur ; fonction en ligne (401 sans jeton, 405 en GET) | PR #165 | `9bd023e` | Non : premier PDF réel à produire (section 4, point 12) |

---

## 3. Ce qu'il faut saisir pour que J1 devienne « utilisable », écran par écran

L'ordre suit les dépendances : chaque étape suppose les précédentes faites. Les champs marqués * sont obligatoires à l'écran. « Guide » désigne le document à lire avant l'étape. Aucune valeur n'est proposée à votre place : un champ vide reste « à saisir » et le calcul qui en dépend est « non calculable ».

### Étape 0. Purge des données d'exemple (sur le serveur, en root)

À faire **après votre accord explicite** (D-099 ; arrêt D-069 : purge et première saisie réelle), et après la reprise des revues (section 4, point 9).

```bash
bash deploy/vps/demo/demo.sh etat      # constat : lignes d'exemple par table, bandeau actif
bash deploy/vps/demo/demo.sh apercu    # liste ce que la purge supprimera, et le total <n> des lignes rattachées
CONFIRMER_PURGE=oui CONFIRMER_RATTACHEES=<n> bash deploy/vps/demo/demo.sh purger
bash deploy/vps/demo/demo.sh etat      # contrôle : plus aucune ligne dec0de00-, bandeau inactif
```

- Le script fait une sauvegarde avant de purger (`/opt/sigtb/outils/sauvegarder.sh`).
- Il refuse sans les deux confirmations (D-074).
- La purge retire aussi les preuves immuables et les comptes d'exemple (D-084).
- Guide : `docs/guides/guide-deploiement-sauvegarde-restauration.md`.

### Étape 1. Fiche société

- **Menu** : Paramètres > Général, bloc « Fiche société ».
- **Champs** : Raison sociale *, RCCM, NIF, adresse, ville, pays, téléphone (`src/components/Settings/FicheSociete.tsx`). Ces mentions sont imprimées sur les documents ; un champ vide est imprimé « à saisir ».
- **Droit** : administrateur ou écriture `settings`.
- **Guide** : `docs/guides/guide-administrateur.md` section 7.

### Étape 2. Organisations

- **Menu** : Paramètres > Organisations.
- **Champ** : raison sociale.
- **À créer** : KOGON MINING SARL, CBG, Neemba Guinée, et tout autre partenaire. Chaque site s'y rattache (D-038).
- **Droit** : administrateur seulement.

### Étape 3. Sites

- **Menu** : Exploitation > Sites, « Nouveau site ».
- **Champs** : Nom *, Type de site *, Adresse *, Ville *, Pays *. Facultatifs : organisation, responsable (compte actif, renseignable après l'étape 6), latitude et longitude (ensemble, en degrés décimaux), capacité de stockage, notes (`src/components/Sites/saisieSite.ts`, `FormulaireSite.tsx`).
- **À créer** : au minimum le site de chargement pilote et la destination CBG. Un site se désactive, il ne se supprime pas.
- **Droit** : écriture `settings`.

### Étape 4. Zones, routes et géométries du site

- **Menu** :
  - Exploitation > Infrastructures et fermetures, pour les zones et routes : Site *, Type *, Libellé *, code, capacité et unité ;
  - Exploitation > Géorepérage, pour la géométrie : liste de coordonnées ou import GeoJSON (D-158).
- **Dépend de** : étape 3.
- **Utilité pour J1** : points de chargement et de déchargement, détection des entrées et sorties de zone, cycles. Sans géométrie, la zone est « non localisée » et aucun événement géographique n'est produit.
- **Guide** : `docs/guides/guide-exploitation.md`.

### Étape 5. Distances de référence site à site

- **Menu** : Kilométrage, distances de référence : site de départ, site d'arrivée, distance en km, source.
- **Dépend de** : étape 3.
- **Droit** : écriture `contracts` ou administrateur.
- **Utilité pour J1** : km facturable des camions et contrôle des relevés kilométriques.
- **Guide** : `docs/guides/guide-exploitation.md` section 6.

### Étape 6. Comptes et rôles réels

- **Menu** : Paramètres > Utilisateurs (création par la fonction serveur `admin-utilisateurs`).
- **Champs** : adresse e-mail, nom complet, rôle, mot de passe de 12 caractères minimum, **site d'affectation obligatoire** (ou « compte global » avec un motif) ; droits par module, avec un motif.
- **Rôles disponibles** : administrateur, directeur, responsable des opérations, responsable de flotte, chef de maintenance, logisticien, comptable, chargé de contrats et facturation, chauffeur (`docs/guides/guide-administrateur.md` section 2). Il n'existe pas de rôle « dispatcher » ni « centre de contrôle » distinct : le chef d'exploitation (`operations_manager`) porte ces capacités (D-161).
- **Déjà présent, à vérifier dans cet écran** (constat de la session de déploiement, non vérifiable dans le dépôt) :
  - les comptes des cinq responsables de visa : Directeur Général, chef d'exploitation, chef de parc, chef de maintenance, logisticien ;
  - l'administrateur et le chargé de contrats.

  Pour chacun, contrôler le nom réel, le rôle, le site et le statut actif.
- **Chauffeurs** : ils n'ont **pas** de compte. Ils se connectent à la tablette par un code (étape 13).
- **À créer au moins pour J1** :
  - l'agent de pesée KOGON ;
  - le comptable, pour l'encaissement ;
  - pour chaque validation à séparation des tâches (carburant, kilométrage, achats, paiements, clôture de poste), une personne distincte de l'auteur.
- **Guide** : `docs/guides/guide-administrateur.md` sections 2 à 5.

### Étape 7. Cachets (vérification)

- **Menu** : Paramètres > Catalogue des fiches et cachets (administrateur).
- **À vérifier** : les cinq cachets électroniques internes créés par D-141 (Direction générale, Exploitation, Parc, Maintenance, Logistique).
- Un cachet dont le responsable n'a pas été trouvé à la création est **inactif**. Lui désigner son responsable (`modifier_cachet`, avec un motif) le rend actif.
- Les documents officiels (état CBG, rapport de production, demande d'intervention) gardent le **cachet physique** du Directeur Général : un cachet électronique ne le remplace jamais.
- **Dépend de** : étape 6.

### Étape 8. Shifts

- **Menu** : Exploitation > Shifts.
- **Champs** : Nom et libellé *, heures de début et de fin * (HH:MM). Exemple de D-078, à confirmer et non imposé : Jour 06:00-18:00, Nuit 18:00-06:00.
- Une modification ou une désactivation exige un motif.
- **Droit** : administrateur, ou droit Paramètres sur un profil sans site. Les shifts sont communs à tous les sites.

### Étape 9. Contrats CBG et Neemba (brouillon, version, tarifs par catégorie)

- **Menu** : Contrats & Finance > Dossier contractuel.
- **Contrat** : Référence *, Contrepartie *, Intitulé *, Nature * (client pour CBG, location pour Neemba), Devise * (code ISO à 3 lettres), Début *. Facultatifs : fin, délai de paiement, préavis, renouvellement.
- **Version** : Numéro * (0 = contrat initial), Date d'effet *, date de signature, référence du document. Joindre le contrat signé en pièce jointe.
- **Tarifs** : Libellé *, Unité * (tonne, heure, km, jour, mois, forfait), Prix unitaire *, catégorie de matériel ou engin précis (D-033), conditions, retour à vide facturable (oui, non, à confirmer ; D-043).
- **Engagements et clauses**, si le contrat en prévoit : indicateur, seuil, unité, sens, périodicité, conséquence.
- **Ordre** :
  - laisser le contrat en **brouillon** à cette étape ;
  - les tarifs propres à un engin se saisissent à l'étape 11, une fois les engins créés ;
  - une fois le contrat actif, un tarif en vigueur ne change que par avenant.
- **Droit** : écriture `contracts` (chargé de contrats).
- **Guide** : `docs/guides/guide-financier.md` sections 1 et 2 ; `docs/SIGTB_2.0_LOCATION_MODEL.md`.

### Étape 10. Engins, propriété et tares de référence

- **Menu** : Flotte > Véhicules et engins.
- **Fiche** : Immatriculation *, Marque et modèle *, Type *, Capacité *, site d'affectation (`src/components/Vehicles/saisieVehicule.ts`).
- **Propriété** (action de la fiche) : KOGON ou location. Pour un engin loué, le **contrat Neemba** de l'étape 9 est exigé (`definir_propriete_vehicule`, journalisé).
- **Tare de référence** (onglet Tare) : tracteur, remorque, tare en tonnes, motif.
  - La proposition ne s'applique qu'après **validation par l'administrateur KOGON** (motif de 5 caractères au moins).
  - Sans tare validée, le dispatch et le rapprochement CBG la signalent absente ; aucune valeur n'est supposée.
  - La capacité n'est jamais la tare (CDC 4.7).
- **Dépend de** : étapes 3 et 9.
- **Guide** : `docs/guides/guide-flotte-maintenance.md` section 1.

### Étape 11. Tarifs par engin, puis activation des contrats

1. **Menu** : Contrats & Finance > Dossier contractuel, version du contrat, tarifs. Utiliser le champ « Engin (tarif propre à cet engin, D-033) ». Priorité de calcul : l'engin, puis sa catégorie, puis le tarif unique de la version.
2. Action « Changer le statut » du contrat : passer de brouillon à actif.
3. Demander à l'administrateur de repasser **bloquant** le critère « contrat applicable » du dispatch. Il vaut aujourd'hui `contrat_exige` = 0 (D-164) et se règle par la fonction `definir_parametre_recommandation`, sans écran.

- **Dépend de** : étape 10.

### Étape 12. Chauffeurs et habilitations

- **Menu** : Flotte > Chauffeurs, « Nouveau chauffeur » : ID employé *, Nom *, Numéro de permis *, Expiration du permis *, Date d'embauche *, salaire de base en GNF (facultatif, nombre entier).
- **Menu** : Flotte > Habilitations chauffeurs : Chauffeur *, Type *, Libellé *, Délivrée le *, numéro, expiration, référence de la pièce. L'administrateur y fixe aussi les types d'habilitation **exigés** pour être affecté ; sans type exigé, aucune contrainte ne s'applique.
- **Dépend de** : étape 3. Un chauffeur créé par un profil rattaché à un site est enregistré sur ce site.
- **Guide** : `docs/guides/guide-flotte-maintenance.md` sections 1 et 7.

### Étape 13. Note d'information de géolocalisation et code tablette (pour l'usage de la tablette)

- **Note** : Flotte > Chauffeurs, fiche du chauffeur, onglet « Note de géolocalisation » : date de signature * (au plus aujourd'hui), version de la note *. Faire signer le papier avant, et en conserver l'original. Sans note enregistrée, le chauffeur ne peut pas ouvrir de service sur la tablette (D-151, D-157).
- **Code** : même fiche, onglet « Code tablette » : code à 6 chiffres saisi deux fois (ni suite ni chiffres identiques), remis de la main à la main. Il n'est jamais réaffiché.
- **Dépend de** : l'étape 12, et le **texte de la note** que vous devez fournir (section 4, point 3).
- **Guide** : `docs/guides/guide-chef-de-parc-tablettes.md` sections 5 et 5 bis.
- **Non obligatoire pour J1** si la recette se fait sans tablette (saisie au bureau).

### Étape 14. Tablettes (enregistrement)

- **Menu** : Flotte > Appareils, « Inviter un appareil » : Type d'appareil *, site, libellé, validité en minutes (15 par défaut).
  - Le code d'invitation s'affiche une seule fois ; le saisir dans SIGTB Terrain.
  - Puis, depuis la fiche de l'appareil : « Associer à un camion », avec un motif.
- **Dépend de** : l'étape 10, et une **tablette réelle** avec l'application signée (section 4, points 4 et 5).
- **Guide** : `docs/guides/guide-chef-de-parc-tablettes.md` sections 2 à 4.
- **Non obligatoire pour J1** sans tablette.

### Étape 15. Paramètres de pesée (tolérance)

- **Menu** :
  - Pesée CBG, espace de rapprochement (espace C), en bas de page : tolérance en tonnes et en %, par site ou globale, avec un motif. Elle est versionnée (`definir_tolerance_pesee`).
  - Réglage global de repli : Paramètres > Général, « Paramètres lus par le serveur », `tolerance_poids_cbg_t`.
- **Sans saisie** : seul un écart nul est dans la tolérance ; tout autre écart demande une validation (D-155).
- **Droit** : écriture `settings` pour la tolérance par site ; administrateur pour le réglage global.
- **Guide** : `docs/guides/guide-pesee.md`.

### Étape 16. Autres réglages lus par le serveur (à confirmer)

- **Menu** : Paramètres > Général, « Paramètres lus par le serveur » (administrateur).
- **À décider** :
  - les seuils d'alerte : immobilisation longue, écart carburant, voyage sans ticket. Sans valeur, la règle est inactive ;
  - le contrôle avant départ obligatoire (`controle_depart_exige`). Ne l'activer qu'après la saisie des points de contrôle dans RH & Sécurité > Contrôles avant départ (D-142) ;
  - la séparation de la clôture de planification ;
  - les réglages GPS : conservation 12 mois par défaut (D-151).
- **Guide** : `docs/guides/guide-administrateur.md` section 8.

### Étape 17. Postes de travail et affectations

- **Menu** : Postes de travail, « Ouvrir un poste » : Date *, Shift *, Site *, consignes.
- Puis : affecter chauffeurs, camions et engins au poste, et pointer les présences. À la fin, clôture, puis validation par une autre personne.
- L'affectation d'un chauffeur à un camion dans un poste ouvert est aussi ce qui l'autorise à ouvrir son service sur la tablette.
- **Dépend de** : étapes 8, 10 et 12.
- **Guide** : `docs/guides/guide-exploitation.md` section 2.

### Étape 18. Objectifs de production

- **Menu** : Planification, « Définir un objectif » : Date *, Site de chargement *, Objectif (tonnes) *, voyages visés, camions et engins prévus, note.
- Une révision exige un motif et crée une nouvelle version.
- **Dépend de** : l'étape 3, et l'étape 9 si l'objectif est rattaché au contrat.
- **Guide** : `docs/guides/guide-exploitation.md` section 1.

### Après la saisie : rejouer J1 et signer le PV

Rejouer une période complète :
1. dispatch et voyages ;
2. relevés kilométriques ;
3. import du relevé CBG réel (Pesée CBG) ;
4. rapprochement, puis réconciliation mensuelle ;
5. facture CBG signée par le Directeur Général ;
6. encaissement (Recouvrement).

Chaque ligne de facture doit remonter à ses rotations, relevés et tickets. Modèle du PV : `docs/SIGTB_PILOT_REPORT.md` sections 5.1 et 9.

### Pour J2 (après J1, non bloquant pour J1)

| Écran | Ce qu'il faut saisir | Guide |
|---|---|---|
| Paramètres > Pneus | Configurations, seuils et critères marqués « valeur par défaut à vérifier » : valeurs usuelles de D-141, à confirmer avec le fournisseur et le constructeur. Les blocages sont désactivés par défaut | `docs/guides/guide-flotte-maintenance.md` section 4 |
| Stocks & Achats > Fournisseurs | Fournisseurs (Type *), contacts, documents et leurs échéances | `docs/guides/guide-carburant-stocks-achats.md` |
| Stocks & Achats > Stocks | Articles et inventaire d'ouverture (`inventorier_stock`) | idem |
| Carburant > Réceptions, cuves et inventaires | Cuves et citernes par site, stock d'ouverture | idem |
| Contrats & Finance > Contrôle factures Neemba | Factures réelles du loueur, contrôlées contre les heures pointées et le tarif | `docs/guides/guide-financier.md` |

---

## 4. Ce que le propriétaire doit fournir ou décider

| N° | Sujet | Ce qui est attendu | Défaut appliqué sans réponse | Conséquence du défaut |
|---|---|---|---|---|
| 1 | Sauvegarde hors serveur | Une cible (serveur, stockage externe) | Sauvegarde quotidienne locale au VPS, conservée 14 jours | Une perte du VPS emporte aussi les sauvegardes (`docs/SIGTB_SECURITY_SPEC.md` section 10) |
| 2 | Double authentification | Activer `mfa_exige` après inscription des facteurs des comptes administrateur, directeur et chargé de contrats (D-045) | Désactivée | Signature de facture, droits et rectifications de tickets sans second facteur |
| 3 | Géolocalisation | Texte de la note d'information des chauffeurs et cadre légal guinéen (D-151) | Règles D-151 : collecte en service seulement ; accès exploitation, direction et administrateur ; conservation 12 mois | Aucune tablette ne peut servir sans note signée ; le cadre légal peut modifier ces règles |
| 4 | Tablette réelle | Modèle, version d'Android, présence des services Google (`docs/SIGTB_GPS_ANDROID_SPEC.md` section 14) | Aucune | Lots 2 à 9 bloqués à « testé » |
| 5 | Application | Clé de signature et sa sauvegarde ; distribution par APK pour le pilote, puis par MDM (lequel) | Aucune | Application non installable de façon sûre |
| 6 | OCR des tickets | Un échantillon de tickets CBG réels | Import CSV du relevé CBG, et pièces jointes PDF ou image (D-150, A3) | Pas de lecture automatique des tickets |
| 7 | Lots 16 et 17 | Durée de données réelles validées avant l'optimisation et le dispatch automatique | Non commencés | Dispatch limité à la recommandation et à la simulation, décision humaine |
| 8 | Lot 18 | Choix du boîtier télématique | Non commencé ; l'application fonctionne sans | Positions par tablette seulement |
| 9 | Revues et tests longs | Reprise des revues indépendantes (D-085) et des suites longues : E2E, rejeu complet, CI locale (D-093) | Suspendues | D-085 fixe la reprise au plus tard avant la purge des données d'exemple ou la première opération financière réelle. Aucun regard séparé n'a porté sur les lots D-137 à D-177 |
| 10 | Purge et première saisie réelle | Votre accord explicite (D-099, arrêt D-069) | Données d'exemple conservées | Aucune saisie réelle possible |
| 11 | Droits des valideurs de la FAV | Les rôles `maintenance_chief` et `mechanic` écrivent sur les véhicules mais pas sur l'exploitation : ils peuvent saisir une FAV, pas la valider (D-180) | Aucun droit élargi ; la FAV est validée par le chef de parc (`fleet_manager`), viseur de son circuit | Si le chef de maintenance doit valider des FAV, lui donner le droit d'exploitation (Paramètres > Utilisateurs, D-036) |
| 12 | Premier PDF réel | Faire signer un premier document officiel réel jusqu'au bout, puis produire son PDF | Rien n'est produit sans document signé | Contrôle restant du stockage : l'objet déposé par le serveur doit avoir un propriétaire vide ; sinon la confirmation refuse le fichier avec un message clair (D-177) |

---

## 5. Points de vigilance et dette connue

**Gravité haute**
- Aucune revue indépendante depuis D-085 sur les fonctions `SECURITY DEFINER`, les politiques RLS, les calculs d'argent et les migrations des lots D-137 à D-177 (`docs/SIGTB_SECURITY_SPEC.md` section 11, point 1).
- Aucune copie des sauvegardes hors du serveur (section 4, point 1).
- Aucun parcours J1 ou J2 rejoué contre une vraie base : tous les E2E tournent sur API simulée (`docs/SIGTB_TEST_STRATEGY.md` section 8).
- Double authentification non activée (section 4, point 2).

**Gravité moyenne**
- Le test de restauration après PostGIS n'a pas de durée consignée (`docs/SIGTB_DEPLOYMENT_RUNBOOK.md` section 9, point 4).
- Le décompte de location n'est pas branché ; le contrôle Neemba se fait sans franchise, minimum ni plafond (`docs/guides/guide-financier.md` section 2).
- Pas de test pgTAP dédié au net SIGTB (D-155) ni à la consolidation (D-149).
- Les refus d'authentification d'une tablette ne sont pas journalisés, et l'invitation n'a pas de limitation de débit (D-152, écarts a et e).
- Le critère « contrat applicable » du dispatch reste non bloquant (D-164) tant que les contrats ne sont pas saisis et que le réglage n'est pas repassé (étape 11).
- Le réglage `geoloc_note_version_en_vigueur` n'a pas d'écran. Tant qu'il n'est pas défini, toute note signée non annulée est acceptée, quelle que soit sa version (`supabase/migrations/20261202090000_appareils.sql`, section 8 du fichier).

**Gravité basse**
- Documents en retard sur le code :
  - `docs/SIGTB_SECURITY_SPEC.md` section 6 et `docs/SIGTB_PILOT_REPORT.md` section 10.2 disent absent l'écran de la note de géolocalisation, alors qu'il existe depuis la PR #172 (`src/components/Drivers/NoteGeolocalisation.tsx`) ;
  - le texte d'aide du panneau de recommandations dit encore les poids « à confirmer », alors que D-164 les a confirmés.
- Dans la liste des comptes, les rôles `director`, `operations_manager`, `maintenance_chief`, `logistician` et `contract_manager` s'affichent sous leur code brut. La fenêtre de création utilise les bons libellés.
- 41 avertissements lint ; écran Paie marqué « non repris » ; tables héritées sans producteur (AN-15).
