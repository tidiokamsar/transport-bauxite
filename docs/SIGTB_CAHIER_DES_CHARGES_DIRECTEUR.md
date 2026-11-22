# KOGON MINING SARL
# SIGTB — CAHIER DES CHARGES DIRECTEUR CONSOLIDÉ

**Système Intégré de Gestion du Transport de Bauxite**

Version 1.0 — Novembre 2026. Document de référence fonctionnel, technique et opérationnel, transmis par le propriétaire le 2026-11-22.

> Statut dans le dépôt : mandat du propriétaire, consigné dans `docs/SIGTB_2.0_DECISIONS.md`. Il complète le CDC 2.0 (`docs/SIGTB_2.0_CAHIER_DES_CHARGES.md`) et prévaut sur lui en cas de contradiction, sauf décision plus récente. Les écarts entre ce texte et l'existant, et les arbitrages retenus, sont tenus dans `docs/SIGTB_AUDIT_EXISTANT.md` et `docs/SIGTB_ARCHITECTURE_CIBLE.md`.

---

## 1. Vision et objectifs stratégiques

### 1.1. Présentation du projet

SIGTB est la plateforme intégrée de gestion des activités de KOGON MINING SARL. Sa vocation est de couvrir l'ensemble de la chaîne opérationnelle, administrative, technique et financière liée à l'exploitation et au transport de bauxite.

SIGTB doit permettre de :

- planifier les objectifs de production ;
- organiser les ressources humaines et matérielles ;
- gérer les camions et les équipements ;
- affecter les camions et les chauffeurs ;
- suivre les rotations et les déplacements ;
- contrôler les chargements et les déchargements ;
- exploiter les tickets de pesée CBG ;
- calculer et rapprocher les tonnages ;
- contrôler les coûts et les consommations ;
- gérer les pannes et les interventions ;
- superviser les opérations en temps réel ;
- optimiser progressivement les affectations ;
- préparer les données justificatives de facturation ;
- piloter la performance opérationnelle et financière.

SIGTB doit évoluer vers une plateforme intelligente de gestion des opérations minières et du transport, inspirée des principes des systèmes professionnels Wenco, Caterpillar MineStar et Komatsu Modular DISPATCH. Il ne s'agit pas de reproduire ces solutions, mais de construire une architecture adaptée aux réalités, aux équipements, aux processus et aux moyens de KOGON MINING.

### 1.2. Résultat final attendu

La plateforme relie quatre dimensions :

1. La réalité physique : camions, chauffeurs, routes, sites, chargeuses, dépôts et équipements.
2. La réalité opérationnelle : planification, dispatch, chargement, transport, déchargement, pesée et production.
3. La réalité technique : GPS, tablettes, disponibilité, maintenance, carburant, pneumatiques et télématique.
4. La réalité économique : contrats, distances facturables, heures productives, tonnages acceptés, coûts, factures et paiements.

Questions auxquelles SIGTB doit répondre : où se trouve chaque camion ; quelle opération il effectue ; s'il est réellement disponible ; depuis combien de temps il attend ; quelle rotation il exécute ; quelle chargeuse doit le prendre en charge ; quelle destination lui est affectée ; quel tonnage il a transporté ; quelle quantité a été acceptée ; pourquoi l'objectif de production n'est pas atteint ; où sont les goulots d'étranglement ; quelle affectation améliorerait la production ; quels coûts et justificatifs sont associés à l'opération.

### 1.3. Principes non négociables

- SIGTB n'est pas une collection de logiciels indépendants.
- Chaque donnée possède une source de vérité.
- Une donnée est saisie une fois et réutilisée dans les processus autorisés.
- Les règles métier et les calculs financiers sont appliqués et contrôlés côté serveur.
- Les actions sensibles sont auditées ; les données originales sont conservées.
- Les corrections ne sont jamais silencieuses ; les données manquantes ne sont jamais inventées.
- Les données GPS anciennes ne sont jamais présentées comme actuelles ; les événements GPS ne remplacent pas les validations opérationnelles.
- Les fonctions automatisées restent explicables et contrôlables.
- Les données fictives sont isolées des données d'exploitation.
- Les évolutions préservent les fonctionnalités existantes conformes.

---

## 2. Périmètre fonctionnel global

### 2.1. Les 26 modules

| N° | Module | Responsabilité principale |
|---|---|---|
| 01 | Command Center | Pilotage général et indicateurs consolidés |
| 02 | Organisation et Administration | Utilisateurs, rôles, permissions et référentiels |
| 03 | Sites et Infrastructures | Sites, zones, installations et routes |
| 04 | Planification de Production | Objectifs, besoins et programmes |
| 05 | Shift Management | Équipes, horaires, affectations et clôtures |
| 06 | Dispatch et Affectation | Répartition et régulation des ressources |
| 07 | Voyages et Rotations | Exécution et traçabilité des transports |
| 08 | Fleet Management | Référentiel et disponibilité des camions |
| 09 | Gestion des Chauffeurs | Dossiers, habilitations et disponibilité |
| 10 | Gestion Neemba | Location et obligations contractuelles |
| 11 | Maintenance et Fiabilité | Pannes, interventions et immobilisations |
| 12 | Pneumatiques | Cycle de vie individuel des pneus |
| 13 | Carburant | Réception, distribution et consommation |
| 14 | Pesée et Rapprochement CBG | Tickets, tonnage et rapprochement |
| 15 | Fournisseurs | Référentiel et gestion des partenaires |
| 16 | Achats et Approvisionnements | Demandes, commandes et réceptions |
| 17 | Stocks et Magasins | Articles, mouvements et inventaires |
| 18 | Moyens Généraux et Patrimoine | Actifs et équipements généraux |
| 19 | Contrats et Engagements | Contrats, tarifs, avenants et obligations |
| 20 | Finance et Facturation | Factures, créances, paiements et coûts |
| 21 | Reporting et BI | Analyse et restitution des performances |
| 22 | HSE | Sécurité, incidents et actions correctives |
| 23 | Documents et GED | Gestion documentaire |
| 24 | Bureau Numérique et Workflow | Tâches, validations et délégations |
| 25 | Portails Partenaires | Accès contrôlés aux partenaires |
| 26 | Intelligence Opérationnelle et IA | Analyse, prévisions et recommandations |

Cette liste est le périmètre de référence ; elle n'impose pas une base, un moteur ou une application par module.

### 2.2. Modules existants à préserver et améliorer en priorité

Suivi GPS, Intelligence flotte, Historique des trajets, Géorepérage, Sites, Shifts, Centre des décisions, Flotte, Dispatch, Rotations, Pesée CBG, Production, Maintenance, Carburant, Pneumatiques. Les menus existants sont conservés lorsque leur fonction est pertinente ; les nouvelles capacités s'intègrent à leur périmètre.

---

## 3. Architecture cible

### 3.1. Architecture générale

**A. SIGTB Web / PWA** : système central de gestion pour la Direction, l'exploitation, les dispatchers, les chefs de shift, la flotte, la maintenance, la finance, les achats et magasins, le HSE et les administrateurs. Responsive, avec un mode hors ligne limité aux fonctions réellement nécessaires.

**B. SIGTB Android Terrain** : application Android native, de préférence Kotlin et Jetpack Compose, spécialisée dans la collecte et la transmission GPS, la gestion des tablettes, le fonctionnement écran verrouillé, la synchronisation hors ligne, les déclarations des chauffeurs, les photos et justificatifs, la réception des affectations, les événements de rotation et les notifications terrain. La PWA et Android ne sont pas deux applications concurrentes.

**C. Backend central SIGTB** : données métier, référentiels, utilisateurs, permissions, règles de calcul, événements, workflows, notifications, historiques, intégrations et données géospatiales. Toutes les applications utilisent les mêmes règles et référentiels.

**Sources externes**, intégrées progressivement : tablettes Android, boîtiers GPS professionnels, traceurs autonomes, CAN/OBD, capteurs de carburant, données machine, fichiers CBG, systèmes des partenaires, services cartographiques. Le remplacement d'une source GPS ne doit pas obliger à reconstruire les modules fonctionnels.

### 3.2. Architecture logique

Interface Web ; application Android ; couche d'API ; authentification et autorisation ; services métier ; services géospatiaux ; collecte et normalisation GPS ; moteur d'événements ; moteur de règles ; moteur de workflow ; centre de notifications ; synchronisation ; service documentaire ; audit ; base transactionnelle ; stockage géospatial ; stockage documentaire ; reporting et agrégation. Ces composants peuvent être des modules internes du backend existant, sans microservices obligatoires.

### 3.3. Architecture de données

Utiliser la base et les technologies existantes lorsqu'elles sont conformes. Avec PostgreSQL, évaluer et activer PostGIS. Index sur les positions GPS, les identifiants de camions, les dates, les rotations, les événements, les zones et les relations équipements / terminaux. Distinguer données de référence, transactionnelles, brutes, calculées, validées, historiques et de démonstration.

### 3.4. Source unique de vérité

| Donnée | Module propriétaire |
|---|---|
| Camions | Flotte |
| Chauffeurs | Chauffeurs |
| Tablettes | Administration des appareils |
| Affectations | Dispatch |
| Rotations | Voyages et Rotations |
| Positions GPS | Service de localisation |
| Routes et zones | Sites et Infrastructures |
| Objectifs de production | Planification |
| Tickets CBG | Pesée CBG |
| Tares des camions | Flotte |
| Interventions | Maintenance / Neemba |
| Contrats et tarifs | Contrats |
| Factures et paiements | Finance |
| Événements et traitement des alertes | Centre des décisions |
| Documents originaux | GED |

Un module consommateur ne recrée jamais une seconde version de la donnée.

---

## 4. Évolution détaillée des modules existants

**4.1. Command Center** : production planifiée et réalisée, tonnage accepté, rotations, camions disponibles, en mouvement, immobilisés, chargeuses disponibles, retards, temps d'attente, disponibilité, incidents critiques, coûts, écarts aux objectifs. Vues Direction, Exploitation, Finance et Technique. Chaque KPI a une définition, une formule, une source, une unité et une règle de fiabilité.

**4.2. Sites et Infrastructures** : référentiel géographique du jumeau numérique : sites, zones, routes, tronçons, intersections, points de chargement et de déchargement, dépôts, stocks, ateliers, stations carburant, zones d'attente, de sécurité, interdites et temporaires, routes fermées, restrictions. Coordonnées, géométrie, statut, capacité éventuelle et historique. Étendre l'existant plutôt que créer un second référentiel.

**4.3. Planification** : objectifs journaliers, par shift, site, destination, produit ; besoins de transport ; rotations estimées ; ressources nécessaires ; capacités ; contraintes ; planifié / réalisé ; révision contrôlée.

**4.4. Shift Management** : horaires, équipes, responsables, chauffeurs, camions, engins, consignes, incidents, début et fin de service, rapports, clôture. Rapprochement automatique des rotations et événements avec le shift selon les règles de temps configurées.

**4.5. Dispatch** : camions disponibles, affectés, en rotation, immobilisés ; chauffeurs ; chargeuses ; points de chargement ; destinations ; files d'attente ; routes ; objectifs ; alertes. Affectation manuelle, groupée, réaffectation, contrôles de disponibilité, de capacité et contractuels, recommandations, simulation, historique. Le dispatcher garde la décision finale pendant les premières phases.

**4.6. Voyages et Rotations** : dossier central de l'opération (camion, chauffeur, shift, site, point de chargement, destination, produit, contrat, affectation, tare applicable, capacité maximale, horodatages, événements, distances, ticket CBG, tonnage, incidents, justificatifs, validation). Cycle : affectation → départ → arrivée chargement → attente → chargement → transport → arrivée destination → pesée → déchargement → retour éventuel → clôture. Chaque événement a une source et un horodatage.

**4.7. Fleet Management** : identification, immatriculation, châssis, propriété KOGON ou location Neemba, type, capacité, tare, documents, contrats, disponibilité, affectations, compteurs, historique, immobilisations. Référentiel de poids distinguant poids à vide de référence, charge utile maximale, poids brut, poids net, tonnage déclaré, tonnage accepté. Tare versionnée (date d'effet, source, justificatif, validation), figée dans l'instantané de chaque rotation ; la capacité maximale n'est jamais la tare.

**4.8. Chauffeurs** : dossier, permis, habilitations, formations, documents, disponibilité, affectations, historique des rotations, incidents, déclarations, shifts. Le dispatch bloque ou signale les affectations incompatibles.

**4.9. Neemba** : équipements loués, contrats, tarifs, compteurs, immobilisations, obligations, interventions, délais, factures, litiges, justificatifs. Responsabilités KOGON / Neemba distinctes ; aucune responsabilité contractuelle attribuée automatiquement à partir d'un événement GPS.

**4.10. Maintenance et Fiabilité** : panne → déclaration → diagnostic → affectation → intervention → contrôle → remise en service. Indicateurs : disponibilité, temps d'immobilisation, MTBF, MTTR, coût par équipement, répétition des pannes, retards d'intervention.

**4.11. Pneumatiques** : suivi individuel de l'identification à la mise au rebut, coûts et cycles de vie reliés aux camions.

**4.12. Carburant** : CBG fournit le carburant. Réceptions, quantités reçues et acceptées, stock, distribution, affectation, consommation, écarts, justificatifs. Aucune consommation réelle calculée à partir de positions GPS ; litres/heure et litres/tonne seulement si les données suffisent.

**4.13. Pesée et rapprochement CBG** : CBG réalise la pesée physique ; SIGTB ne crée pas de seconde pesée. TONNAGE NET = POIDS BRUT CBG − TARE DE RÉFÉRENCE DU CAMION. Si CBG fournit sa tare et son net : conserver les originaux, comparer tare CBG et tare SIGTB, comparer net calculé et net fourni, détecter les écarts, demander une validation au-delà d'un seuil. Distinguer tonnage déclaré, calculé, indiqué par CBG, accepté, rapproché et facturable ; le net n'est pas automatiquement facturable. Imports Excel, CSV, PDF, images, OCR assisté ; association aux rotations ; doublons ; tickets orphelins et manquants ; litiges ; corrections auditées ; validation ; rapprochement.

**4.14. Contrats et Finance** : camions facturés au kilomètre selon le contrat applicable ; chargeuses et excavatrices selon les heures productives contractuelles ; tonnage seulement si le contrat le prévoit. Distances de référence, déclarée, mesurée, validée, facturable. Heures de présence, de fonctionnement, productives, d'arrêt, de maintenance, facturables. Aucun événement GPS ne crée directement une écriture financière.

**4.15. Reporting, HSE, GED, Workflow, Portails** : exploitent les données validées ; liens entre événements et incidents HSE, interventions et documents, validations et workflows, factures et pièces, rapports et données opérationnelles, portails et documents autorisés.

---

## 5. Moteurs transversaux

Capacités partagées, pas nécessairement des menus.

1. **Localisation et normalisation GPS** : réception, normalisation des sources, association terminal / camion, contrôle qualité, horodatage, historisation, positions anciennes, comparaison des sources.
2. **Synchronisation hors ligne** : file locale, synchronisation, accusés, idempotence, doublons, reprise, conflits, diagnostic. Rien de non confirmé par le serveur n'est présenté comme synchronisé.
3. **États et événements**, quatre dimensions distinctes : déplacement (mouvement, arrêt, immobilisation prolongée, inconnu) ; GPS et communication (actif, imprécis, ancien, indisponible, hors ligne) ; état opérationnel (disponible, affecté, en rotation, chargement, déchargement, attente, pause, panne, maintenance, immobilisé, hors service) ; alerte (information, à qualifier, anomalie, critique, en traitement, résolu, clôturé).
4. **Règles** : identifiant, nom, type, source, conditions, seuils, durée, périmètre, priorité, destinataires, actions, délai de prise en charge, escalade, conditions de clôture ; seuils configurables.
5. **Notifications** : Web, Android, e-mail, SMS si disponible, sonnerie pour le critique ; destinataires, accusés, rappels, escalades, anti-doublons, historique. Une notification envoyée n'est pas un événement traité.
6. **Workflows** : transitions, validations, délégations, interventions, clôtures ; permissions côté serveur.
7. **Cartographie et géospatial** : cartes, calculs, géorepérage, intersections, distances, proximité, routes, zones, entrées et sorties ; PostGIS si compatible.
8. **Cycles opérationnels** : reconstitution des phases à partir des événements, déclarations, positions, validations et tickets ; temps de cycle, chargement, transport, attente, déchargement, retour ; durées observées, déclarées et calculées distinguées.
9. **Dispatch intelligent** : disponibilité, affectations possibles, contraintes, recommandation, simulation, réaffectation, historique ; explicable, sans décision non autorisée.
10. **Jumeau numérique opérationnel** : représentation cohérente des routes, zones, sites, camions, chauffeurs, chargeuses, dépôts, stocks, affectations, production et événements, avec leur niveau de fiabilité ; jamais de ressource fictive affichée comme réelle.
11. **Intelligence opérationnelle et IA** : anomalies, retards, prévisions de production et de cycles, files d'attente, recommandations, consommations, pertes de productivité ; explicable, validée selon les droits ; ne remplace ni les règles métier, ni les validations contractuelles, ni les décisions de sécurité.

---

## 6. Application Android et géolocalisation par tablette

**6.1. Technologie** : Android natif Kotlin ; à évaluer : Jetpack Compose, Fused Location Provider (LocationManager en alternative), Foreground Service, Room / SQLite, WorkManager, Android Keystore, Android Enterprise. Choix confirmé après audit des appareils et des versions Android réellement utilisés.

**6.2. Fonctionnement GPS** : collecte, écran verrouillé dans les conditions Android autorisées, PWA fermée, conservation hors ligne, détection des pertes GPS et réseau, reprise, diagnostic, notification permanente si Android l'exige. Aucune promesse de collecte après arrêt forcé ou restriction système.

**6.3. Fréquence adaptative initiale**, configurable et à ajuster après pilote : mouvement 10 s ; mouvement lent 15 s ; arrêt confirmé 60 s ; immobilisation prolongée 3 à 5 min.

**6.4. Qualité GPS** : latitude, longitude, précision, vitesse, direction, heure de capture, heure de réception, source, terminal ; positions brutes conservées ; qualification pour les calculs ; aucune interpolation présentée comme réelle.

**6.5. Tablettes** : identifiées, enregistrées, affectées à un camion, authentifiées, surveillées, révocables, remplaçables ; jamais sur deux camions à la fois ; inventaire, versions, batterie, dernières communications, erreurs.

**6.6. Déclarations terrain**, hors ligne : panne, accident, pause, anomalie, arrivée, problème de chargement, photo, observation.

---

## 7. Représentation cartographique des camions

**7.1. Icônes** de poids lourds ; couleurs configurables : vert (mouvement, position récente et fiable), orange (arrêt, GPS fonctionnel), gris (position ancienne ou terminal hors ligne), violet (GPS indisponible ou position non qualifiée), rouge (anomalie), bleu (sélection). La couleur GPS n'est pas l'état opérationnel.

**7.2. Fiche contextuelle** : identifiant, immatriculation, photo, chauffeur, shift, site, rotation, vitesse, direction, précision, heures de capture et de réception, source, état du terminal, état opérationnel ; accès à la fiche camion, à l'historique GPS, au trajet, à la rotation, aux incidents et à la maintenance.

**7.3. Cartes par module** (même service géospatial) : Suivi GPS (positions et déplacements), Intelligence flotte (disponibilité et anomalies), Historique (trajets et relecture), Géorepérage (zones et événements), Sites (installations et ressources), Shifts (camions et opérations affectés).

---

## 8. Jumeau numérique opérationnel

Représentation numérique de l'environnement : réseau routier (tronçons, intersections, distances, sens, restrictions, fermetures, état, temps estimés) ; zones (extraction, chargement, attente, déchargement, stockage, maintenance, carburant, sécurité) ; équipements (camions, chargeuses, excavatrices, engins, terminaux) ; ressources (chauffeurs, shifts, équipes, points de chargement, dépôts, destinations) ; production (objectifs, réalisations, matériaux, tonnages, stocks, destinations). Priorité à une carte 2D fiable ; ensuite couches, trajectoires, simulation ; la 3D seulement si elle apporte une valeur réelle, après la fiabilité des données géographiques.

---

## 9. Moteur de dispatch et optimisation

**Données d'entrée** : plan de production, carte, positions, états des camions, chauffeurs, chargeuses, destinations, capacités, files, routes, restrictions, contrats, matériaux, objectifs, contraintes de sécurité.

**Critères** : temps d'approche, d'attente, de cycle, distance, kilomètres à vide, capacité, disponibilité, saturation des points de chargement et des destinations, objectifs, consommation estimée, contraintes contractuelles et de sécurité, interactions entre camions. Le plus proche n'est pas toujours le meilleur.

**Niveaux** : 1 dispatch assisté (décision manuelle) ; 2 recommandations expliquées ; 3 réaffectation dynamique proposée ; 4 automatisation contrôlée dans des périmètres autorisés, reprise humaine toujours possible.

**Explicabilité** : camion, chauffeur, point de chargement, destination, temps estimé, contraintes vérifiées, critères favorables et défavorables, alternatives ; toute décision humaine divergente peut être motivée.

---

## 10. Cycle opérationnel intégré

1 référentiels et contrats ; 2 planification ; 3 préparation des ressources ; 4 disponibilité ; 5 dispatch ; 6 affectation ; 7 déplacement vers chargement ; 8 arrivée ; 9 chargement ; 10 transport ; 11 arrivée destination ; 12 pesée CBG ; 13 déchargement ; 14 retour éventuel ; 15 clôture de rotation ; 16 consolidation de production ; 17 rapprochement ; 18 facturation ; 19 reporting ; 20 réoptimisation. Le GPS peut détecter une arrivée mais ne prouve pas seul un chargement ou un déchargement.

---

## 11. Centre de contrôle et gestion des événements

Le Centre des décisions devient le poste de commandement opérationnel ; il centralise les événements du GPS, des tablettes, des chauffeurs, du Dispatch, des Rotations, de la Maintenance, du HSE, du Géorepérage et des autres processus.

**Cycle** : détection ou déclaration → contrôle → qualification → alerte → notification → acquittement → affectation → intervention → résolution → validation → clôture.

**Priorités** (seuils configurables) : critique (accident, incident HSE grave, danger immédiat) ; élevée (panne, immobilisation anormale, sortie de zone sensible) ; moyenne (arrêt prolongé, retard, incohérence de rotation) ; information (arrivée, départ, reprise GPS).

**Rôles** : chauffeur (déclaration) ; dispatch (affectation, régulation) ; centre de contrôle (qualification, coordination) ; maintenance (diagnostic, intervention) ; Neemba (obligations contractuelles) ; responsable d'exploitation (supervision, validation selon délégation) ; administrateur (configuration).

**Traçabilité** : identifiant, source, camion, rotation, dates de capture et de réception, auteur, gravité, description, affectation, notifications, actions, justificatifs, résolution, validateur, date de clôture. Une alerte ne disparaît jamais sans traitement.

---

## 12. Production, pesée et tonnage

**Tare** dans la fiche camion : valeur, unité, source, date de mesure, date d'effet, justificatif, auteur, validateur, historique ; jamais de modification rétroactive des rotations.

**Calcul** côté serveur : TONNAGE NET = POIDS BRUT CBG − TARE APPLICABLE À LA ROTATION ; la capacité maximale ne remplace jamais la tare.

**Consolidation** à la validation de la pesée : production par camion, chauffeur, shift, site, destination, période, contrat, sans double comptage.

**Indicateurs** définis et sourcés : tonnage déclaré, calculé, CBG, accepté, rapproché, facturable ; rotations ; charge moyenne ; utilisation de capacité ; tickets manquants et en anomalie ; écart à l'objectif.

---

## 13. Sécurité et gouvernance

Authentification centralisée ; rôles ; permissions par module, site et action ; authentification sécurisée et révocation des terminaux ; audit ; journalisation ; sauvegarde et restauration ; sessions ; protection des données personnelles. Permissions côté serveur. La géolocalisation est utilisée dans un cadre opérationnel défini, avec information des personnes, accès limités et durées de conservation adaptées.

---

## 14. Plan de développement par lots

| Lot | Objectif | Critère de sortie |
|---|---|---|
| 0 | Audit général (26 modules, bases, API, GPS, cartographie, PWA, notifications, sécurité, données fictives) | Chaque fonctionnalité classée selon son état réel |
| 1 | Architecture cible (Web / Android / backend, GPS, événements, appareils, géospatial, synchronisation, jumeau, dispatch) | Responsabilités et dépendances définies |
| 2 | Sécurité et administration des appareils | Une tablette réelle enregistrée et associée à un camion |
| 3 | Application Android GPS | Positions réelles collectées sur matériel physique |
| 4 | Hors ligne et synchronisation | Aucune donnée non confirmée perdue à la coupure et à la reprise |
| 5 | Backend GPS et cartographie | Déplacement réel d'un camion visible sur la carte |
| 6 | Intelligence flotte et historique | États et historiques calculés sur positions réelles qualifiées |
| 7 | Géorepérage et sites | Événements géographiques vérifiables côté serveur |
| 8 | Événements et déclarations terrain | Événements réels et déclarations hors ligne enregistrés |
| 9 | Centre de contrôle | Traitement complet d'un incident réel |
| 10 | Intégration transversale métier | Circulation des informations sans duplication ni incohérence |
| 11 | Jumeau numérique | Représentation cartographique cohérente |
| 12 | Cycles et files d'attente | Indicateurs calculés sur données vérifiables |
| 13 | Dispatch assisté | Dispatch de bout en bout avec ressources réelles |
| 14 | Recommandation intelligente | Recommandations compréhensibles, comparables aux décisions humaines |
| 15 | Simulation et réaffectation | Simulation fiable sans toucher aux opérations réelles |
| 16 | Optimisation de production | Recommandations évaluées sur données historiques et réelles |
| 17 | Dispatch automatique contrôlé | Pilote avec désactivation immédiate possible |
| 18 | Télématique professionnelle | Source télématique réelle intégrée sans réécriture des modules |
| 19 | Généralisation et industrialisation | Exploitation stable et acceptée |

---

## 15. Priorisation

Niveau A fondations (sécurité, données, référentiels, intégrité, audit, appareils, synchronisation) ; niveau B opérations fiables (GPS, cartes, rotations, pesées, maintenance, événements, centre de contrôle) ; niveau C intelligence (jumeau, cycles, files, KPI, recommandations) ; niveau D automatisation (réaffectation dynamique, dispatch contrôlé, IA, télématique avancée). Les fonctions avancées ne précèdent pas la fiabilité des données fondamentales.

---

## 16. Tests et réception

**Techniques** : authentification, permissions, collecte GPS, écran verrouillé, application fermée, perte et reprise réseau, redémarrage, synchronisation, doublons, révocation de terminal, erreurs, performance, sauvegarde et restauration.

**Métier** : création camion, validation de tare, affectation, rotation, déplacement, arrêt, déclaration chauffeur, import ticket CBG, calcul du net, contrôle de capacité, rapprochement, production, maintenance, intervention, notification, clôture, facturation, reporting.

**Parcours de preuve** : fiche camion → tare validée → tablette associée → planification → shift → disponibilité → dispatch → rotation → collecte GPS → chargement → transport → arrivée → ticket CBG → net calculé → contrôle → validation → consolidation → rapprochement → reporting → justificatifs financiers ; avec des données réelles de test identifiables, séparées de la démonstration.

**Définition du terminé** : besoin compris, interface fonctionnelle, persistance, validations, permissions, audit, intégrations, tests, documentation, matrice à jour, preuves fournies.

---

## 17. Livrables obligatoires

`SIGTB_CAHIER_DES_CHARGES_DIRECTEUR.md`, `SIGTB_AUDIT_EXISTANT.md`, `SIGTB_ARCHITECTURE_CIBLE.md`, `SIGTB_MODULE_COVERAGE_MATRIX.md`, `SIGTB_DATA_MODEL.md`, `SIGTB_API_CONTRACTS.md`, `SIGTB_GPS_ANDROID_SPEC.md`, `SIGTB_OFFLINE_SYNC_SPEC.md`, `SIGTB_GEOSPATIAL_SPEC.md`, `SIGTB_DIGITAL_TWIN_SPEC.md`, `SIGTB_DISPATCH_ENGINE_SPEC.md`, `SIGTB_EVENT_ENGINE_SPEC.md`, `SIGTB_CONTROL_CENTER_SPEC.md`, `SIGTB_SECURITY_SPEC.md`, `SIGTB_TEST_STRATEGY.md`, `SIGTB_PILOT_REPORT.md`, `SIGTB_CHANGELOG.md`, `SIGTB_DEPLOYMENT_RUNBOOK.md`. Chaque lot fournit aussi : fichiers créés et modifiés, migrations, tests, résultats, captures, démonstration, anomalies restantes, plan de correction.

---

## 18. Gouvernance et protection de la production

Aucune modification destructive sans analyse d'impact. Avant toute migration de production : vérification, sauvegarde, restauration vérifiée, rollback préparé, contrôle des données, autorisation explicite. Pas de modification des règles de facturation sans validation métier ; pas de dispatch automatique sans validation humaine et pilote concluant ; pas de remplacement des données CBG par des valeurs calculées ; le GPS n'est jamais une preuve financière autonome. Les opérations critiques restent réversibles et auditées.

---

## 19. Orientation finale

SIGTB devient progressivement le système de pilotage intelligent des opérations de KOGON MINING SARL, en reliant ressources physiques, données géographiques, opérations, équipes, rotations, pesées, production, coûts, contrats et décisions ; de la visibilité à l'analyse, de l'analyse à la recommandation, puis à l'automatisation contrôlée. La priorité absolue reste la fiabilité des données, la cohérence des modules, la traçabilité et la continuité des opérations.
