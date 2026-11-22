# SIGTB : audit de l'existant au regard du CDC directeur (LOT 0)

Date : 2026-11-22 (`date -u` : `Sun Nov 22 07:37:00 UTC 2026`). État lu : `origin/main` `65dd61f` (fusion de la PR #144 qui dépose `docs/SIGTB_CAHIER_DES_CHARGES_DIRECTEUR.md`). Nature : audit documentaire et lecture du code, sans aucune modification du code, des migrations ni du serveur. Aucun accès SSH : l'état de production est celui consigné dans `docs/SIGTB_2.0_HEBERGEMENT_VPS.md` section 11.

Référence auditée : `docs/SIGTB_CAHIER_DES_CHARGES_DIRECTEUR.md` (ci-après « CDC-D », sections citées « CDC-D 4.13 »). Décisions : `docs/SIGTB_2.0_DECISIONS.md` (la plus récente prévaut). Documents livrés avec celui-ci : `SIGTB_ARCHITECTURE_CIBLE.md`, `SIGTB_DATA_MODEL.md`, `SIGTB_API_CONTRACTS.md`, section de tête de `SIGTB_MODULE_COVERAGE_MATRIX.md`.

## 0. Synthèse

1. **La chaîne métier (J1 recette, J2 coûts) est réelle et serveur d'abord.** Cycle du voyage (`trips_garde_cycle`, `avancer_voyage`, `trip_events` immuable), dispatch contrôlé (`decider_affectation`, D-024, D-087), pesée à deux sources et rapprochement (D-081), tare versionnée (D-095), consolidation de production (D-123), réconciliation, facture, encaissement, Neemba, carburant, pneus, stocks, achats : tout passe par des fonctions serveur journalisées. C'est l'actif principal, à ne pas reconstruire.
2. **La couche « réalité physique et technique » du CDC-D (GPS, tablettes, géospatial, événements terrain, centre de contrôle) est quasi inexistante.** Il y a du code hérité de Bolt (5 écrans Tracking, IoT, Géorepérage) et une réception HTTP de boîtier (`iot-ingestion`), mais aucune source réelle, aucun terminal enregistré, aucune application Android, pas de PostGIS, pas d'horodatage de capture.
3. **Aucune donnée GPS fictive n'est écrite** (aucun `Math.random` dans `src/` ni `supabase/functions/`), mais les écrans GPS affichent « temps réel » sans qualification de fraîcheur et fabriquent deux valeurs d'affichage (cap à 0, horodatage de repli `new Date()`).
4. **Quatre stockages de positions et deux référentiels géographiques coexistent** : contraire à la source unique (CDC-D 3.4).
5. **PostGIS est disponible dans l'image Postgres, pas activé.** `postgis` 3.3.7, `pgrouting` 3.4.1 et `pg_partman` 5.3.1 sont présents dans `public.ecr.aws/supabase/postgres:17.6.1.106` (image du rejeu `scripts/rejeu-migrations.sh` l. 19, vérifié par `docker run` le 2026-11-22). La production tourne `supabase/postgres:17.6.1.136` (`deploy/vps/docker-compose.yml` l. 161) : même famille d'image, à confirmer sur le serveur par `SELECT name, default_version FROM pg_available_extensions WHERE name = 'postgis'`. D-006 (« PostGIS dès le LOT 02 ») n'a jamais été exécutée.
6. **Le hors ligne existe en deux morceaux non raccordés** : file du navigateur `src/lib/offline.ts` (localStorage, appels directs) et porte serveur idempotente `synchroniser_saisies_mobile` (D-103), qu'aucun client n'appelle.
7. **Les notifications sont internes à l'application** (table `notifications`, alertes `alerts` écrites par `actualiser_alertes()`, D-068) : ni push, ni e-mail métier, ni SMS.
8. **Production consignée : `858cc1d`** (2026-11-21, 94 migrations jusqu'à `20261129130000`). Sur `main` depuis : D-137 à D-144 (moteur documentaire repris, menu D-139, fiches en quatre gestes, pilotes FC et FRET, cachets, voyages I2 et I8), fusionnés, déploiement non consigné.
9. **Douze arbitrages** entre le CDC-D et les décisions (section 11). Un est déjà réglé : le retour au menu des quatre écrans GPS (A5, D-147). La levée des déclencheurs GPS et mobile hors ligne (A1, A2) est proposée comme décision du lot 1. Deux exigent le propriétaire : base facturable du tonnage (A7) ; matériel et cadre des données de géolocalisation (A1, A2, A9).

## 1. Classement utilisé

| Classe | Sens | Preuve exigée |
|---|---|---|
| Inexistant | Rien dans le code ni en base | Recherche négative citée |
| Maquette | Écran ou code sans source réelle, valeur fixe ou table sans producteur | Fichier |
| Partiel | Cœur présent mais incomplet face au CDC-D | Fichier, fonction, manque |
| Opérationnel | Cœur couvert sur `main`, règles serveur, tests nommés | Fonction, test pgTAP |
| Opérationnel et déployé | Idem, release consignée au journal | SHA de release |

« Opérationnel » ne veut pas dire utilisable : aucun compte réel par rôle, aucun PV de recette (bloc 1 du mandat, section 5). Un module « opérationnel et déployé » peut avoir des écarts au CDC-D, listés.

## 2. État des 26 modules

Colonnes : état réel ; conforme au CDC-D ; écarts au CDC-D (section citée). Les preuves détaillées par bloc sont dans `SIGTB_MODULE_COVERAGE_MATRIX.md` et `docs/catalogue/MODULE_NN_*.md` ; seules les preuves nouvelles ou décisives sont reprises ici.

| N° | Module | État réel | Conforme au CDC-D | Écarts au CDC-D |
|---|---|---|---|---|
| 01 | Command Center | Opérationnel et déployé | KPI tracés (`tracabilite_indicateur`, 29 codes, D-130, release `5129df9`), `indicateurs_pilotage` (D-057), centre des décisions (D-068) | Pas de camions en mouvement, temps d'attente ni chargeuses disponibles en direct (aucune position) ; vues Direction, Exploitation, Finance, Technique partielles ; provisoire et retenu mélangés (interconnexion, rupture 7) (4.1) |
| 02 | Organisation et administration | Opérationnel et déployé | Rôles (`user_role`), matrice rôle x module (D-012), droits par utilisateur (D-036), périmètre site (D-038, D-039), comptes (`admin-utilisateurs`) | **Administration des appareils inexistante** (aucune table d'appareil hors `iot_devices`) ; permissions par action partielles ; MFA prête mais inactive (`mfa_exige`, D-040) (3.4, 6.5, 13) |
| 03 | Sites et infrastructures | Partiel (déployé) | `sites` (latitude, longitude numériques, `20261121170000`), `infrastructures_site` (6 types), `fermetures_site`, `distances_reference` | Aucune géométrie ; aucun tronçon, intersection, route, sens, restriction ; zones dans un second référentiel (`geofence_zones`) ; infrastructures et fermetures écrites en direct depuis l'écran (revue fonctionnelle 3.9) (4.2, 8) |
| 04 | Planification | Opérationnel et déployé | Objectifs versionnés (D-023), ventilation destination et contrat, durées de cycle observées, `simuler_objectif` (D-063) | Besoins en ressources et capacités partiels ; aucun lien aux files d'attente (4.3) |
| 05 | Shift Management | Opérationnel et déployé | Shift configuré et instance `postes`, journal `postes_journal`, clôture (D-087) | Rapprochement des événements au shift par règles de temps : partiel (rattachement par poste à la création du voyage) (4.4) |
| 06 | Dispatch et affectation | Opérationnel et déployé (niveau 1 ; niveau 2 partiel) | Décision humaine motivée historisée (`decisions_dispatch`), contraintes serveur (`controles_avant_affectation`, `garde_dispatch_disponibilite`), simulation de scénarios | Recommandation calculée **dans le navigateur** (`src/components/Dispatch/recommandation.ts`), sans position ni file d'attente ; niveaux 3 et 4 inexistants (4.5, 9) |
| 07 | Voyages et rotations | Opérationnel et déployé | 18 états (`trips_etat_check`, `20261110120000`), `trip_events` avec `origine` déclaré, détecté, validé et `survenu_le` distinct de `enregistre_le`, tare figée (`trips.tare_reference_id`), dossier de rotation (D-122), garde au départ I2 (D-142, sur `main`) | Acceptation des tonnes manuelle, hors rapprochement (I1 ouvert) ; distance mesurée saisie, jamais calculée (`distances_voyage.mesure_charge_km`) ; aucun événement « détecté » n'est produit (4.6, 10) |
| 08 | Fleet Management | Opérationnel et déployé | Registre, fiche engin, tare versionnée et validée (`tare_references`, D-095), `capacity_tonnes` distincte de la tare, documents | Ni poids brut maximal ni charge utile distincts de `capacity_tonnes` ; justificatif de tare non obligatoire ; aucune association de terminal (4.7) |
| 09 | Chauffeurs | Opérationnel et déployé | Habilitations, garde à l'affectation et au départ (`garde_habilitations_voyage`, I2) | `drivers.profile_id` existe, mais aucun parcours de connexion du chauffeur sur tablette (4.8, 6.6) |
| 10 | Neemba | Opérationnel et déployé | Immobilisations, interventions, contrôle des factures par engin et par unité (D-032, D-033) | Contrôle à l'heure sur pointages non validés (I3 ouvert) ; aucune responsabilité attribuée par GPS : conforme par absence (4.9) |
| 11 | Maintenance et fiabilité | Opérationnel et déployé | Immobilisation, intervention Neemba, remise en service (FRET D-143, sur `main`), `fiabilite_engins` (MTBF, MTTR en lecture, `Analyses/AnalysesFlotte.tsx`) | FRET non déployée ; retard d'intervention seulement via l'alerte D-068 (4.10) |
| 12 | Pneumatiques | Opérationnel et déployé | Cycle de vie individuel (D-052, D-067, `20261121230000`) | Coût par tonne calculé sur tonnage provisoire (I7) (4.11) |
| 13 | Carburant | Opérationnel et déployé | Réception, cuve, distribution, inventaire (D-041) ; aucune consommation calculée par GPS ; pilote FC (D-140, sur `main`) | Ratios calculés sur données non validées (I7) (4.12) |
| 14 | Pesée et rapprochement CBG | Opérationnel et déployé | Deux sources (D-081), empreinte du fichier, doublons, orphelins, tolérance versionnée, classes `tare_non_reference` et `tare_non_validee` (`20261127100000`), net SIGTB calculé dans `dossier_pesee` | **Net SIGTB = brut CBG - tare SIGTB ni persisté ni confronté au rapprochement** ; base facturable = net CBG (D-096) ; CSV seul, ni PDF, ni image, ni OCR (4.13, 12) |
| 15 | Fournisseurs | Opérationnel et déployé | Référentiel, évaluation | Hors du périmètre GPS et dispatch du CDC-D |
| 16 | Achats | Opérationnel et déployé (partiel) | Demande, commande, réception (D-053) | Facture d'achat et rapprochement trois voies (matrice, J2 écart 2) |
| 17 | Stocks et magasins | Opérationnel et déployé | Registre unique, réservations (D-044, D-067) | Hors du périmètre GPS et dispatch du CDC-D |
| 18 | Moyens généraux | Opérationnel et déployé (partiel) | D-060 | `window.prompt`, pièces et PV (matrice, J4) |
| 19 | Contrats et engagements | Opérationnel et déployé | Dossier contractuel versionné, tarif par engin et par unité (D-033) | Distance « mesurée » et heures « de fonctionnement » sans source machine (4.14) |
| 20 | Finance et facturation | Opérationnel et déployé | Facture signée par le director (D-029), encaissements, paiements ; aucune écriture financière issue d'un événement GPS (conforme par absence) | Ligne de facture non visible depuis le voyage (I6) (4.14) |
| 21 | Reporting et BI | Partiel (déployé) | Rapports et coûts directs (D-058) | Indicateurs GPS, cycles et files absents (4.15) |
| 22 | HSE | Partiel (déployé) | Incidents, prévention, EPI, inspections (D-054, D-068) | « Environnement » maquette, retiré du menu (D-139) ; aucun lien événement terrain vers incident (4.15) |
| 23 | Documents et GED | Partiel (déployé) | Pièces jointes en bucket privé (D-083, `20261121200000`), moteur documentaire (D-131 à D-134 déployés, D-137 sur `main`) | Photos terrain hors ligne absentes (6.6) |
| 24 | Bureau numérique et workflow | Partiel (déployé) | Mes validations, délégations (D-056, D-064) | Délais, rappels et escalades absents (5.6) |
| 25 | Portails partenaires | Inexistant | - | Tout (4.15) ; déclencheur maintenu (A4) |
| 26 | Intelligence opérationnelle et IA | Partiel | Recommandation déterministe expliquée, fiabilité des engins, simulation d'objectif | Ni détection d'anomalie sur positions, ni prévision (5.11) ; déclencheur maintenu (A4) |

Comptage : inexistant 1 (25) ; partiel 6 (03, 21, 22, 23, 24, 26) ; opérationnel et déployé 19, dont 06, 16 et 18 avec des écarts notables. Aucun module entier n'est une maquette ; les maquettes restantes sont des écrans (section 9).

Les « modules existants à préserver » du CDC-D 2.2 qui ne figurent pas dans la liste des 26 (Suivi GPS, Intelligence flotte, Historique des trajets, Géorepérage) relèvent du service de localisation et des modules 03, 06 et 08. Leur état est **maquette** (code présent, aucune source réelle, sections 3 à 5). Leur présence au menu est réglée par D-147 (retour sous Exploitation, branche `lot-ui/menu-gps`).

## 3. GPS et localisation

### 3.1 Sources

| Source | Code | État | Preuve |
|---|---|---|---|
| Boîtier HTTP (`X-Device-Id`, `X-Api-Key`) | `supabase/functions/iot-ingestion/index.ts` (92 lignes) | Déployée (`deploy/vps/installer.sh` l. 47), jamais alimentée | Clé contrôlée avant lecture du corps (D-030) ; RPC `ingest_gps_data`, `ingest_fuel_data` ; trace brute `iot_telemetry_raw` |
| Tablette Android | - | Inexistant | Aucun projet Android dans le dépôt |
| Position saisie à la main | `saisir_releve_terrain_kogon` (position facultative saisie, D-081) | Opérationnel | Aucune capture GPS, conforme à D-081 |
| CAN, OBD, capteurs, télématique tierce | - | Inexistant | - |

### 3.2 Tables de positions (quatre, concurrentes)

| Table | Écrivain | Lecteurs | Constat |
|---|---|---|---|
| `iot_gps_readings` (`base_reference` l. 2553) | `ingest_gps_data` (`20261111150000_iot_carburant.sql` l. 44) | `GPSTrackingView`, `LiveMapView`, `VehicleDetailModal`, `IoTDashboardView`, `geofence-monitor` | Ni précision, ni cap, ni source, ni heure de réception distincte ; `reading_timestamp = now()` à l'insertion |
| `vehicle_tracking` (l. 4721) | `ingest_gps_data` (copie si l'engin est connu) | `FleetIntelligenceView` (15 dernières minutes), `RouteHistoryView` | Doublon de la précédente ; `accuracy` et `heading` jamais renseignés par l'ingestion |
| `trip_waypoints` (l. 4573) | Aucun | `LiveMapView`, `RouteHistoryView`, `VehicleDetailModal` | Table sans producteur |
| `trip_route_tracking` (l. 4533) | Aucun | `RouteHistoryView` | Table sans producteur (`progress_percentage`, `estimated_arrival_time` hérités de Bolt) |

Lecture : politiques `lecture` (`20261120120000_archive_tables_sans_politique.sql`) et `lecture_module` (`vehicle_tracking`) ; aucune écriture du navigateur. `iot_devices.api_key` n'est plus lisible par `authenticated` (même migration, l. 96 à 100).

### 3.3 Fraîcheur et qualification

- **Heure de capture absente** : `ingest_gps_data` n'accepte aucun horodatage de capture et écrit `now()` (`20261111150000` l. 60 à 61). Une position transmise après une coupure serait datée de sa réception : contraire au CDC-D 6.4. Gravité haute avant tout lot GPS.
- **Fraîcheur non affichée** : `GPSTrackingView.tsx` (l. 238, 248) et `LiveMapView.tsx` (l. 418, 991) titrent « temps réel » sans âge de position ni seuil. Seul `IoTDashboardView.tsx` (l. 47 à 50) classe un boîtier « avertissement » au-delà de 10 min et « hors ligne » au-delà de 30 min, seuils codés en dur.
- **Valeurs fabriquées à l'affichage** : `GPSTrackingView.tsx` l. 91 `heading: 0` ; l. 92 `timestamp: gpsData.reading_timestamp || new Date().toISOString()`. Rien n'est écrit en base, mais une position sans heure prendrait l'heure du navigateur : contraire à la règle 5 de `CLAUDE.md`.
- **Aucune qualification** (précision, saut, vitesse impossible, doublon) ; aucune position marquée « non qualifiée ».
- **Rafraîchissement par interrogation** (10 et 15 s, `setInterval`) avec une requête par engin (`GPSTrackingView.tsx` l. 48 à 56). Realtime est retiré de la pile (`docker-compose.yml` l. 8, D-016).

### 3.4 Données fictives GPS

Aucune écriture fictive : aucun `Math.random` dans `src/` et `supabase/functions/` hors tests. Sans boîtier, les écrans sont vides (revue fonctionnelle 3.9). Le jeu d'exemple D-084 ne charge aucune position.

## 4. Cartographie

- Bibliothèque : `leaflet` ^1.9.4, `react-leaflet` ^4.2.1 (`package.json` l. 22, 26). Cartes dans `FleetIntelligenceView`, `LiveMapView`, `RouteHistoryView`, `VehicleDetailModal` et `GeofencingView`.
- Fond : **tuiles publiques `tile.openstreetmap.org`** dans tous ces écrans (ex. `GeofencingView.tsx` l. 185) ; icônes de marqueur chargées depuis `unpkg.com` (`LiveMapView.tsx` l. 15 à 17). Dépendance à Internet sur site et à la politique d'usage du serveur public OSM, inadaptée à une exploitation.
- Couches : marqueurs, cercles et polygones de `geofence_zones`, polylignes de `trip_waypoints` (vides). Aucune couche de routes, de tronçons, de files, ni de couleur d'état GPS distincte de l'état opérationnel (CDC-D 7.1).
- Aucun composant de carte commun : chaque écran instancie sa carte (contraire au « même service géospatial », CDC-D 7.3).

## 5. Géorepérage

- Référentiel `geofence_zones` (cercle ou polygone en `jsonb`, vitesse, durée, horaires) distinct de `sites` et `infrastructures_site` : second référentiel géographique (contraire au CDC-D 4.2, « étendre l'existant »).
- Écran `GeofencingView.tsx` : **cinq écritures directes** (`insert`, `update` sur `geofence_zones`, `geofence_violations`, `geofence_alerts`, l. 115 à 131), sous politiques de module (`creation_module`, `modification_module`) : ni fonction serveur ni journal.
- Détection : `geofence-monitor` (215 lignes, haversine en Deno) **non déployée** (`installer.sh` l. 44 à 46) ; `is_point_in_geofence` retirée aux comptes (D-061). Aucune violation n'est jamais produite.

## 6. PWA et hors ligne

- **PWA** : ni manifeste ni service worker (`public/` : `aide`, `favicon.svg`, `images` ; aucune référence `serviceWorker` dans `src/`, `index.html`, `vite.config.ts`). L'application n'est ni installable ni disponible sans réseau.
- **File du navigateur** `src/lib/offline.ts` (D-100) : `localStorage`, identifiant client par opération, statut `a_arbitrer`, liste blanche de 5 fonctions (l. 33 à 39 : `saisir_pointage_fiche`, `saisir_ligne_carburant`, `enregistrer_brouillon_fiche`, `saisir_releve_terrain_kogon`, `saisir_ligne_rotation`), appelées **directement** par `supabase.rpc` (l. 153, 260). Utilisée par `Fiches/PeseeFichesKogon.tsx`, `Fiches/SaisiesFiche.tsx`, `Offline/OfflineIndicator.tsx`.
- **Porte serveur** `synchroniser_saisies_mobile` (D-103, dernière définition `20261122120000_fiches_t5_vague1.sql` l. 256) : idempotence par `client_id`, archive `sync_mobile_operations`, liste blanche de 4 fonctions (`saisir_ligne_rotation`, `saisir_pointage_fiche`, `saisir_ligne_carburant`, `saisir_ligne_fiche`). **Aucun client ne l'appelle.**
- Écarts relevés dans la porte serveur :
  - `client_id` est la clé primaire **globale** alors que la recherche du rejeu filtre sur l'auteur ; un `client_id` déjà utilisé par un autre auteur fait échouer l'`INSERT` (l. 319), placé hors du bloc `EXCEPTION` (l. 314), et annule **tout le lot**.
  - Une erreur technique transitoire (hors codes 42501, 22023, 23505, 23503, 40001) est archivée « erreur » puis rejouée telle quelle : le même `client_id` ne peut plus réussir.
  - Les deux listes blanches diffèrent (client seul : `saisir_releve_terrain_kogon`, `enregistrer_brouillon_fiche` ; serveur seul : `saisir_ligne_fiche`).
- Positions GPS, photos et déclarations terrain hors ligne : inexistant.

## 7. Notifications

| Canal | État | Preuve |
|---|---|---|
| Interne (cloche, « Mes validations ») | Opérationnel et déployé | Table `notifications` (lecture `user_id = auth.uid()`), écrite par des fonctions serveur (`20261117180000_validations_notifications.sql`, moteur documentaire `20261129110000` à `20261130090000`) |
| Registre des alertes | Opérationnel et déployé (D-068) | `alerts` écrite seulement par `actualiser_alertes()` (SECURITY DEFINER, 9 règles de `catalogue_regles_alertes()`), résolution motivée, `condition_levee_le` |
| E-mail métier | Inexistant | SMTP configuré pour GoTrue seulement (`docker-compose.yml` l. 95 à 100) |
| SMS | Inexistant | - |
| Push Android ou Web | Inexistant | Aucun service de push dans le code ni dans la pile |
| Sonnerie critique, rappel, escalade | Inexistant | Acquittement présent sur `alerts` ; ni rappel ni escalade |
| Tables héritées | Maquette | `smart_notifications`, `alert_notifications`, `fatigue_alerts`, `tire_alerts` : aucun écrivain constaté hors base de référence |

## 8. Sécurité

- **RLS** : active sur les tables lues ; régime « active sans politique » traité (D-069 point 4, `20261120120000`). Lecture par module et site (`has_module_view`, `site_permis`), écriture par fonction serveur ou `has_module_write`.
- **Rôles** : `admin`, `director`, `operations_manager`, `fleet_manager`, `maintenance_chief`, `logistician`, `accountant`, `driver` (enum de base, `base_reference` l. 153), `contract_manager` (D-026). Aucun rôle « centre de contrôle », « dispatcher » distinct ni « Neemba » (rôles du CDC-D 11).
- **Appareils** : le boîtier s'authentifie par une clé **stockée en clair** (`iot_devices.api_key`, comparée par égalité dans `iot-ingestion` l. 38 à 41), sans expiration, sans journal de révocation, sans garantie qu'un boîtier ne soit associé qu'à un engin à la fois (aucune contrainte d'exclusivité temporelle sur `iot_devices.vehicle_id`).
- **MFA** : socle présent (D-040, `garde_aal2`), désactivé (`mfa_exige`).
- **Données personnelles de géolocalisation** : ni politique de conservation, ni purge, ni information des personnes ; aucun cloisonnement des positions par rôle au-delà du droit de module (CDC-D 13).
- **Secrets** : non audités exhaustivement par ce lot.

## 9. Données fictives

- Démonstration D-020 purgée le 2026-11-16 (D-076).
- Jeu d'exemple D-084 (`dec0de00-`, numéros `DEMO-`) : le journal de production le dit présent le 2026-11-20 (« jeu D-084 intact », `HEBERGEMENT_VPS.md` l. 263), alors que `CLAUDE.md` (« Données d'exemple ») le dit « non chargé en production ». **Contradiction à lever** par une lecture du serveur (`demo.sh coherence`) puis un erratum D-070 du document fautif.
- Maquettes restantes : `ESGTrackingView` (Environnement, tables sans producteur, D-139) ; écrans GPS sans source (sections 3 à 5) ; tables héritées sans producteur (`trip_waypoints`, `trip_route_tracking`, `smart_notifications`, `alert_notifications`).

## 10. Dépendances entre modules (vue CDC-D)

```mermaid
flowchart LR
  ADM[02 Admin et appareils] --> GPS[Service de localisation]
  FLT[08 Flotte et tare] --> GPS
  SIT[03 Sites et zones] --> GEO[Géospatial]
  GPS --> GEO
  GEO --> EVT[Moteur d'événements]
  GPS --> EVT
  EVT --> CC[Centre des décisions]
  EVT --> CYC[Cycles et files]
  PLN[04 Planification] --> DSP[06 Dispatch]
  SFT[05 Shifts] --> DSP
  CYC --> DSP
  DSP --> VOY[07 Voyages]
  EVT --> VOY
  VOY --> PES[14 Pesée CBG]
  FLT --> PES
  PES --> PROD[Consolidation production]
  PROD --> FIN[19 et 20 Contrats et finance]
  VOY --> NEE[10 Neemba et 11 Maintenance]
```

Règle structurante (CDC-D 10 et 18) : le GPS et les événements détectés alimentent le voyage, le centre des décisions et les cycles, **jamais** directement la pesée, la production validée ni la finance.

## 11. Arbitrages entre le CDC-D et les décisions existantes

Chaque arbitrage doit être consigné en décision dans `docs/SIGTB_2.0_DECISIONS.md` **avant** d'être codé (règle de `CLAUDE.md`). Ce lot ne l'écrit pas (périmètre de fichiers imposé).

| N° | Sujet | CDC-D | Décision ou règle existante | Recommandation |
|---|---|---|---|---|
| A1 | Déclencheur GPS et capteurs | Lots 3, 5, 18 | `CLAUDE.md` section 9 : pas avant le choix du matériel | **Décision proposée au titre du lot 1** (avec A2) : **levé pour le développement** (spécifications, schéma, ingestion, application Android) ; **maintenu pour les critères de sortie** (une tablette réelle, des positions réelles). Corriger `CLAUDE.md` section 9 dans la PR de la décision |
| A2 | Déclencheur mobile hors ligne | Lots 3, 4 | Section 9 : pas avant le relevé de connectivité et d'appareils (fiche propriétaire, point 10) | Levé pour le développement ; le relevé (modèles, versions Android, couverture réseau par zone) devient le prérequis du choix technique du lot 3 (Compose, Fused, Android Enterprise, CDC-D 6.1) |
| A3 | Déclencheur OCR | 4.13 « OCR assisté » | Section 9 : échantillon de tickets réels et constat que le CSV ne suffit pas | **Maintenu** : importer d'abord PDF et image comme pièce jointe du relevé (D-083), l'OCR assisté après l'échantillon |
| A4 | Déclencheurs prévisions, IA, portails, signature | 5.11, lots 14 à 17, 4.15 | Section 9 | **Maintenus** : le CDC-D 15 interdit que les fonctions avancées précèdent la fiabilité des données ; lots 14 à 17 conditionnés à une durée de données réelles fixée par le propriétaire ; portails à l'accord du partenaire et à un test d'isolation RLS |
| A5 | Menus Suivi GPS, Intelligence flotte, Historique, Géorepérage | 2.2 : conservés et améliorés | D-139 : retirés du menu ; puis **D-147** (demande directe du propriétaire, branche locale `lot-ui/menu-gps`, livrée avec le déploiement de fin de série de l'autre session) : les quatre entrées reviennent au menu sous Exploitation ; Capteurs IoT et Jauges connectées restent hors menu | **Réglé par D-147**, aucune action de menu à prévoir dans les lots. Reste au périmètre des lots 5 à 7 la réécriture du contenu de ces écrans sur le service de localisation (fraîcheur, état vide explicite tant qu'aucun terminal n'est actif, AN-06), sans toucher au menu |
| A6 | Unités de facturation | 4.14 : camions au km, chargeuses et pelles aux heures productives, tonne si le contrat le prévoit | D-033 : unité paramétrable par engin, configuration déclarée identique | **Compatible** : le CDC-D décrit la configuration initiale, D-033 la rend paramétrable ; garder D-033. Préciser que « heures productives » = `heures_productives` des pointages FP validés (I3) et que le contrat CBG (recette) a sa propre unité, à confirmer par le propriétaire |
| A7 | Tonnage net | 4.13, 12 : net = brut CBG - tare SIGTB calculé au serveur ; net CBG conservé et comparé ; net non automatiquement facturable | D-081, D-096 : le net CBG fait foi pour le rapprochement et la facturation ; tare SIGTB = contrôle (`20261127100000`, en-tête) | **Conflit sur la base facturable, à trancher par le propriétaire.** Proposition : persister trois valeurs par ligne rapprochée (net CBG reçu, net SIGTB = brut CBG - tare figée de la rotation, écart) ; écart au-delà de la tolérance (D-081 point 3) = anomalie à décision motivée ; base facturable par défaut = net CBG (D-096) tant que le propriétaire n'en décide pas autrement ; jamais de remplacement d'une valeur CBG (CDC-D 18) |
| A8 | Critères de sortie exigeant du matériel réel (lots 2, 3, 5, 18) | 14 | Bloc 1, section 5 (six états) | Distinguer « développé, testé » (sans matériel : émulateur Android, rejeu pgTAP) de « terminé » (matériel physique, preuve, PV). Un lot sans matériel est livré « testé », son critère de sortie reste ouvert |
| A9 | Données personnelles de géolocalisation | 13 | Aucune | Avant toute collecte réelle : finalité écrite, information des chauffeurs, durées de conservation, accès limités par rôle, purge planifiée. Le cadre légal guinéen applicable est à fournir par le propriétaire. Valeurs de conservation à fixer par lui ; aucune n'est imposée par ce document |
| A10 | Recommandation de dispatch | 9 : explicable, commune | D-024 : calculée dans l'interface | Déplacer le calcul dans une fonction serveur (même règle pour la PWA et Android), garder l'explication ; la décision reste `decider_affectation` |
| A11 | Supervision en direct | 7, 11 | D-016 : Realtime retiré | Interrogation périodique d'une vue serveur des dernières positions en v1 ; réactiver Realtime seulement si la mesure le justifie (modification de la pile partagée, D-069 point 2) |
| A12 | PostGIS | 3.3, 5.7 | D-006 (dès le LOT 02), jamais exécutée | Activer au lot 5 par migration additive après vérification sur l'image de production ; plan B documenté (`SIGTB_ARCHITECTURE_CIBLE.md` section 6) |

## 12. Anomalies classées par gravité

| Gravité | N° | Anomalie | Preuve | Lot |
|---|---|---|---|---|
| Haute | AN-01 | Position datée à la réception (`now()`), aucune heure de capture | `20261111150000` l. 60 | 5 |
| Haute | AN-02 | Clé de boîtier en clair, sans expiration, révocation tracée ni exclusivité engin | `iot_devices.api_key`, `iot-ingestion` l. 38 à 41 | 2 |
| Haute | AN-03 | Quatre tables de positions concurrentes, dont deux sans producteur | Section 3.2 | 5 |
| Haute | AN-04 | Second référentiel géographique (`geofence_zones`) écrit en direct par le navigateur | `GeofencingView.tsx` l. 115 à 131 | 7 |
| Haute | AN-05 | Net SIGTB ni persisté ni confronté au rapprochement (CDC-D 4.13) | `dossier_pesee` seul (`20261128100000` l. 78) | 10, après A7 |
| Moyenne | AN-06 | Écrans « temps réel » sans âge de position ; cap 0 et heure de repli fabriqués à l'affichage | `GPSTrackingView.tsx` l. 91, 92, 238 | 5, 6 |
| Moyenne | AN-07 | `client_id` global : collision entre auteurs qui annule tout le lot ; erreur transitoire archivée définitivement | `20261122120000` l. 314, 319 | 4 |
| Moyenne | AN-08 | File du navigateur non raccordée à la porte serveur, listes blanches divergentes | `offline.ts` l. 33 à 39, 153 | 4 |
| Moyenne | AN-09 | Tuiles OSM publiques et icônes `unpkg.com` en production | `GeofencingView.tsx` l. 185, `LiveMapView.tsx` l. 15 | 5 |
| Moyenne | AN-10 | Acceptation des tonnes manuelle, hors rapprochement | Interconnexion, I1 | 10 |
| Moyenne | AN-11 | Recommandation de dispatch calculée dans le navigateur | `Dispatch/recommandation.ts` | 13 |
| Moyenne | AN-12 | Contradiction sur la présence du jeu D-084 en production | `HEBERGEMENT_VPS.md` l. 263 contre `CLAUDE.md` | Prochaine session avec accès au serveur |
| Basse | AN-13 | `geofence-monitor` non déployée, calcul haversine hors base | `installer.sh` l. 44 | 7 (remplacée) |
| Basse | AN-14 | Une requête par engin dans les écrans GPS | `GPSTrackingView.tsx` l. 48 | 5 |
| Basse | AN-15 | Tables héritées sans producteur | Sections 3.2 et 7 | Archivage réversible (D-069 point 4) |
| Info | AN-16 | D-137 à D-144 fusionnés sur `main`, déploiement non consigné ; les statuts « non fusionnée » de D-139 et D-143 sont devenus faux | `git log origin/main` (PR #136, #143) | Erratum D-070 du registre par la session qui déploie |

## 13. Ce qui est conforme et doit être préservé

Cycle du voyage et `trip_events` (porteur de la dimension « origine » déclaré, détecté, validé, et de deux horodatages) ; tare versionnée figée par rotation ; pesée à deux sources ; consolidation sans double comptage ; dispatch à décision humaine tracée ; alertes écrites par le serveur ; pièces jointes privées ; porte de synchronisation idempotente ; périmètre site ; journaux append-only. L'architecture cible (`SIGTB_ARCHITECTURE_CIBLE.md`) s'appuie sur ces éléments sans les dupliquer.
