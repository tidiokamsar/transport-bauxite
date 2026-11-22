# SIGTB : rapport de pilote

Livrable du CDC directeur (`docs/SIGTB_CAHIER_DES_CHARGES_DIRECTEUR.md`, sections 14, 16 et 17 ; lot 19). Créé le 2026-11-22 (`date -u`) sur `origin/main` `2434ff5`. Décision : D-166.

## 0. État au 2026-11-22

**Aucun pilote réel n'a été exécuté.** Aucune tablette n'a été enregistrée, aucune position réelle reçue, aucun scénario du CDC 16 rejoué par les acteurs réels. Les lots 2 à 14 sont au mieux « testés » (D-150, A8 : un lot livré sans matériel n'est jamais « terminé »). Les sections 1 à 9 sont le modèle à remplir pendant le pilote ; la section 10 dit ce qui est prêt et ce qui attend.

## 1. Périmètre

| Rubrique | À renseigner |
|---|---|
| Site pilote | (site du référentiel `sites`) |
| Camions | (immatriculations, au moins un camion équipé) |
| Engins de chargement | (chargeuses, pelle) |
| Chauffeurs | (noms, code tablette défini, note d'information enregistrée) |
| Comptes et rôles | chef de parc (`fleet_manager`), chef d'exploitation (`operations_manager`), Directeur Général (`director`), administrateur (`admin`), agent de pesée KOGON, chargé de contrats (`contract_manager`) |
| Modules couverts | (liste des étapes du parcours de preuve, section 5) |
| Hors périmètre | Dispatch automatique (niveaux 3 et 4, déclencheur D-150), OCR, télématique, portails |

## 2. Matériel

| Rubrique | À renseigner |
|---|---|
| Tablette(s) | modèle, version d'Android, services Google présents ou non, numéro de série |
| Application | version de SIGTB Terrain, signature (clé du propriétaire), mode de distribution (APK ou MDM) |
| Boîtier GPS | (si utilisé) modèle, identifiant |
| Connectivité | couverture constatée sur le circuit, zones blanches |
| Alimentation | branchement dans la cabine, autonomie mesurée |

## 3. Période

Date et heure de début et de fin (UTC, `date -u`), shifts couverts, interruptions.

## 4. Données

| Rubrique | À renseigner |
|---|---|
| Identification des données de test réelles | préfixe ou marque permettant de les distinguer (CDC 16 : « données réelles de test identifiables, séparées de la démonstration ») |
| Jeu d'exemple D-084 | présent ou absent en production (`demo.sh etat`) |
| Référentiels chargés | sites, zones et voies (`infrastructures_site`), camions et tares validées, chauffeurs et habilitations, contrats et tarifs |
| Relevé CBG | fichier réel de la période |
| Volumes | positions reçues, refusées (motifs), rotations, tickets, fiches |

## 5. Scénarios

### 5.1 Parcours de preuve (CDC 16)

| N° | Étape | Écran ou fonction | Résultat attendu | Résultat constaté | Preuve |
|---|---|---|---|---|---|
| 1 | Fiche camion | Flotte > Véhicules et engins | Camion actif, capacité renseignée | | |
| 2 | Tare validée | Tare de référence (D-095) | Tare validée, figée dans l'instantané du voyage | | |
| 3 | Tablette associée | Flotte > Appareils | Appareil actif, associé au camion | | |
| 4 | Planification | Planification | Objectif du shift | | |
| 5 | Shift | Postes de travail | Poste ouvert, équipe pointée | | |
| 6 | Disponibilité | Dispatch > Ressources | Camion et chauffeur disponibles, position qualifiée avec fraîcheur | | |
| 7 | Dispatch | Dispatch > Recommandations | Recommandation acceptée ou écartée avec motif ; décision journalisée | | |
| 8 | Rotation | Voyages & Rotations | Voyage créé et avancé, journal `trip_events` | | |
| 9 | Collecte GPS | SIGTB Terrain, Suivi GPS | Positions qualifiées « bonne », heure de capture distincte de la réception | | |
| 10 | Chargement | Cycles et files d'attente | Phase bornée par une source réelle | | |
| 11 | Transport | Historique des trajets | Trajet sans interpolation, trous visibles | | |
| 12 | Arrivée | Événements terrain, indices GPS du voyage | Entrée de zone et arrivée déclarée | | |
| 13 | Ticket CBG | Pesée CBG (import du relevé) | Ligne rattachée à la rotation | | |
| 14 | Net calculé | Détail de réconciliation | Net CBG, net SIGTB, écart et statut | | |
| 15 | Contrôle | Fiches (FR, FCBG) | Écarts listés, jamais corrigés | | |
| 16 | Validation | Fiches | Validée par une autre personne | | |
| 17 | Consolidation | Rapports, Centre de pilotage | Tonnage provisoire et retenu distincts | | |
| 18 | Rapprochement | Réconciliation | Ligne facturable, voyage accepté (D-148) | | |
| 19 | Reporting | Rapports (journalier, état mensuel) | Document généré sur données validées | | |
| 20 | Justificatifs financiers | Facture CBG, document officiel, PDF | Chaque ligne remonte à ses rotations, relevés et tickets | | |

### 5.2 Tests techniques sur tablette

Les 13 scénarios de `docs/SIGTB_GPS_ANDROID_SPEC.md` section 12, consignés chacun avec date, tablette, version d'Android, version de l'application, résultat et captures du diagnostic.

### 5.3 Centre de contrôle

Un incident réel traité de bout en bout (critère de sortie du lot 9) : déclaration ou détection, qualification, acquittement dans le délai de sa priorité (D-161), affectation, intervention, résolution, validation par une autre personne pour une priorité critique ou élevée, clôture ; courriel reçu pour une priorité critique ou élevée.

## 6. Résultats

Indicateurs constatés, avec période, source et fiabilité : part des positions qualifiées, trous de collecte, consommation de batterie, temps de cycle et d'attente mesurés, part des recommandations acceptées, divergentes, écartées (`bilan_recommandations`), écarts net CBG / net SIGTB.

## 7. Anomalies

| N° | Date | Étape | Description | Gravité | Contournement | Correction prévue |
|---|---|---|---|---|---|---|

## 8. Décision

Pilote concluant ou non, par lot (2 à 14) ; lots promus « utilisable » ; conditions de généralisation ; seuils à ajuster (fréquences de collecte, `gps_*`, tolérance de pesée, poids de la recommandation).

## 9. PV

Signataires (nom, rôle, date), conformément à l'état « validé » (CLAUDE.md, bloc 1 section 5).

## 10. Prêt et en attente

### 10.1 Prêt (dans le dépôt, fusionné sur `main`)

| Élément | Décision | Preuve |
|---|---|---|
| Registre, invitation, association, révocation des appareils | D-152 | pgTAP 80 ; écran Flotte > Appareils |
| Application Android SIGTB Terrain (compilée, 37 tests JVM) | D-153 | `docs/SIGTB_GPS_ANDROID_SPEC.md` section 1 |
| Synchronisation hors ligne par accusé de réception | D-154 | pgTAP 75 |
| Net SIGTB et écart au seuil | D-155 | scénario manuel consigné |
| Positions GPS qualifiées, carte commune, codes chauffeurs | D-156, D-157 | pgTAP 81 ; onglet « Code tablette » |
| États de flotte, trajets, géorepérage serveur | D-158 | pgTAP 82 |
| Événements terrain | D-159 | pgTAP 83 |
| Centre de contrôle, délais et courriels | D-160, D-161 | pgTAP 84 ; `envoyer-courriels.sh` |
| Cycles, files, jumeau 2D | D-162 | pgTAP 85 |
| Ressources et recommandations du dispatch | D-163, D-164 | pgTAP 86 |
| Guides des rôles | D-166 | `docs/guides/guide-chef-de-parc-tablettes.md`, `guide-centre-controle.md`, `guide-dispatch-recommandations.md` |

Déploiement : voir `docs/SIGTB_CHANGELOG.md` section 2 (consignation à compléter).

### 10.2 En attente

| Élément | Porteur | Source |
|---|---|---|
| Tablette(s) réelle(s) | Propriétaire | `docs/SIGTB_GPS_ANDROID_SPEC.md` section 14, point 1 |
| Clé de signature de l'application et sa sauvegarde ; mode de distribution (APK, MDM) | Propriétaire | idem, points 3 et 4 |
| Texte de la note d'information et cadre légal guinéen (D-151) | Propriétaire | idem, point 5 |
| Écran d'enregistrement de la note d'information (aujourd'hui : fonction serveur `enregistrer_note_geolocalisation` seulement) | Développement | `docs/SIGTB_SECURITY_SPEC.md` section 6 |
| Comptes réels des rôles du pilote, codes chauffeurs, affectations chauffeurs et camions | Propriétaire, administrateur | idem, point 6 |
| Zones et voies du site pilote (géométries) | Propriétaire, exploitation | D-158 |
| Données réelles de test identifiables et décision sur le jeu D-084 | Propriétaire | CDC 16 |
| Consignation des déploiements des lots 2 à 14 et des tâches cron | Session de déploiement | `docs/SIGTB_DEPLOYMENT_RUNBOOK.md` section 9 |
