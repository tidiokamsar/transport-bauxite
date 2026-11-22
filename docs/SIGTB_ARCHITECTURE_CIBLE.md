# SIGTB : architecture cible (LOT 1)

Date : 2026-11-22 (`date -u`). Base : `origin/main` `65dd61f`. Référence : `docs/SIGTB_CAHIER_DES_CHARGES_DIRECTEUR.md` (CDC-D). Constats d'entrée : `docs/SIGTB_AUDIT_EXISTANT.md` (anomalies AN-xx, arbitrages Ax). Modèle de données : `docs/SIGTB_DATA_MODEL.md`. Contrats d'API : `docs/SIGTB_API_CONTRACTS.md`.

Ce document définit les responsabilités et les dépendances (critère de sortie du lot 1, CDC-D 14). Il ne code rien. Toute règle nouvelle qu'il propose devient une décision du registre avant d'être codée.

## 1. Principes d'architecture

1. **Un seul backend, des modules internes.** La pile Supabase auto-hébergée (D-016 : Postgres 17, PostgREST, GoTrue, Edge Runtime, Storage, Caddy partagé) reste le backend central. Pas de microservice ; chaque « moteur » du CDC-D 5 est un ensemble de tables, de fonctions SQL et, au besoin, d'une fonction Edge.
2. **Les règles vivent dans la base.** Écriture par fonctions `SECURITY DEFINER` contrôlées (droit de module, `site_permis`, cycle), lecture sous RLS. La PWA et Android appellent les mêmes fonctions : aucune règle dupliquée côté client (A10).
3. **Brut, qualifié, validé : trois couches séparées.** Une position brute n'est jamais modifiée ; sa qualification est une donnée dérivée ; seule une validation humaine ou une règle autorisée produit un fait opérationnel (CDC-D 1.3, 10).
4. **Le GPS informe, il ne prouve pas.** Un événement détecté propose ; un chargement, un déchargement, une pesée, une écriture financière exigent une déclaration ou une validation (CDC-D 10, 18).
5. **Remplacer une source ne touche pas les modules.** Toute source (tablette, boîtier, télématique) passe par une normalisation unique vers `positions_brutes` (CDC-D 3.1).
6. **Réutiliser avant de créer.** `trip_events`, `alerts` (D-068), `sync_mobile_operations` (D-103), `pieces_jointes` (D-083), `sites` et `infrastructures_site`, `tare_references` sont étendus, pas remplacés.

## 2. Vue d'ensemble

```mermaid
flowchart TB
  subgraph Clients
    PWA[SIGTB Web / PWA<br/>React, Vite, Leaflet]
    AND[SIGTB Android Terrain<br/>Kotlin, Compose, Room, WorkManager]
    EXT[Sources externes<br/>boîtiers, télématique, fichiers CBG]
  end
  subgraph Bord[Caddy partagé + Envoy api-gw]
  end
  subgraph Backend[Backend central sur le VPS]
    AUTH[GoTrue<br/>comptes, sessions]
    REST[PostgREST<br/>vues et RPC]
    EDGE[Edge Runtime<br/>appareils, positions, iot-ingestion]
    STO[Storage<br/>bucket privé pieces]
    subgraph PG[Postgres 17 + PostGIS]
      MET[Modules métier existants<br/>voyages, dispatch, pesée, finance...]
      LOC[Localisation<br/>positions_brutes, qualification, dernieres_positions]
      GEO[Géospatial<br/>zones, tronçons, détection]
      EVT[Événements<br/>evenements_operationnels, etats_ressources]
      REG[Règles et alertes<br/>catalogue, alerts, notifications]
      SYN[Synchronisation<br/>sync_mobile_operations]
      APP[Appareils<br/>appareils, jetons, associations]
      AUD[Audit et journaux]
    end
  end
  PWA --> Bord
  AND --> Bord
  EXT --> Bord
  Bord --> AUTH & REST & EDGE & STO
  EDGE --> PG
  REST --> PG
```

Flux d'une position : Android ou boîtier -> Edge `positions` (authentification de l'appareil) -> RPC `recevoir_positions` -> `positions_brutes` -> qualification (déclencheur ou tâche `pg_cron`) -> `dernieres_positions` et détection géographique -> `evenements_operationnels` -> règles -> `alerts` et `notifications` -> centre des décisions. Aucun maillon n'écrit dans `trips`, la pesée ou la finance.

## 3. Applications

### 3.1 SIGTB Web / PWA (existant, étendu)

- Postes : Direction, exploitation, dispatch, chefs de shift, flotte, maintenance, finance, achats, HSE, administrateurs.
- Ajouts : manifeste et service worker limités au **cache de la coquille** (l'application s'ouvre sans réseau et affiche « hors ligne ») ; les données ne sont jamais servies depuis le cache comme actuelles. La file `src/lib/offline.ts` est raccordée à `synchroniser_saisies_mobile` (lot 4, AN-08) ; stockage IndexedDB à la place de `localStorage`.
- Cartographie : un composant commun `CarteSIGTB` (couches, légende des couleurs du CDC-D 7.1, fiche contextuelle 7.2) utilisé par Suivi GPS, Intelligence flotte, Historique, Géorepérage, Sites, Shifts. Le menu de ces écrans est réglé par D-147 ; seul leur contenu est réécrit (lots 5 à 7).
- Fond de carte : serveur de tuiles maîtrisé (voir 6.4), icônes embarquées (AN-09).
- Supervision : interrogation d'une vue `v_dernieres_positions` toutes les 10 à 15 s, une seule requête pour toute la flotte (AN-14) ; Realtime non réactivé en v1 (A11).

### 3.2 SIGTB Android Terrain (à créer)

| Couche | Choix proposé | À confirmer par l'audit des appareils (A2) |
|---|---|---|
| Langage, UI | Kotlin, Jetpack Compose | Version minimale d'Android des tablettes |
| Localisation | Fused Location Provider (Google Play Services) ; `LocationManager` en repli si les tablettes n'ont pas les services Google | Présence des services Google |
| Collecte continue | Foreground Service de type `location`, notification permanente | Restrictions d'économie d'énergie du constructeur |
| Stockage local | Room (SQLite) : positions, déclarations, photos, accusés | Capacité de stockage |
| Envoi différé | WorkManager (contrainte réseau, reprise exponentielle) | - |
| Secrets | Android Keystore (jeton d'appareil, jeton de session) | - |
| Flotte de tablettes | Android Enterprise en mode appareil dédié (kiosque) si un MDM est retenu | Choix du MDM par le propriétaire |

Modules de l'application : enregistrement de l'appareil ; connexion du chauffeur ; collecte GPS ; file locale et synchronisation ; affectation reçue et étapes de rotation ; déclarations terrain (panne, accident, pause, anomalie, arrivée, problème de chargement, observation) ; photos ; notifications ; diagnostic (GPS, réseau, batterie, file, version).

Fréquence adaptative initiale (CDC-D 6.3), paramètres serveur poussés à l'appareil : mouvement 10 s, mouvement lent 15 s, arrêt confirmé 60 s, immobilisation prolongée 180 à 300 s ; envoi par lots de 1 à 200 positions. Aucune promesse de collecte après arrêt forcé ; un trou de collecte est signalé, jamais comblé.

Android et la PWA ne sont pas concurrents : Android porte la collecte et la saisie du chauffeur ; la PWA porte tout le reste, y compris les écrans de saisie des chefs de poste.

### 3.3 Backend central (existant, étendu)

Modules internes nouveaux, chacun avec ses tables, fonctions, droits de module et tests pgTAP :

| Module interne | Responsabilité | Droit de module proposé |
|---|---|---|
| Appareils | Enregistrement, jeton, association camion, révocation, inventaire, santé | `appareils` (administrateur, flotte en lecture) |
| Localisation | Réception, normalisation, qualification, dernière position, trajectoires | `localisation` |
| Géospatial | Zones, tronçons, détection d'entrée et de sortie, distances | `sites` (existant) |
| Événements | Événements opérationnels, états des ressources à quatre dimensions | lecture selon le module de l'objet |
| Règles et notifications | Catalogue, seuils, destinataires, escalade, envoi, accusé | `alerts` (droit du centre des décisions) |
| Cycles | Reconstitution des phases, files d'attente | `trips` (lecture) |
| Dispatch | Recommandation serveur, simulation, réaffectation proposée | `dispatch` (existant) |

## 4. Modèle GPS

### 4.1 Positions brutes

Une ligne par position reçue, jamais modifiée ni supprimée hors purge de conservation (A9) : appareil, camion associé **au moment de la capture** (résolu par l'association en vigueur), latitude, longitude, précision (m), vitesse, cap, altitude, heure de capture (horloge de l'appareil), heure de réception (serveur), source (`tablette`, `boitier`, `telematique`, `saisie`), identifiant client du lot, numéro de séquence de l'appareil. Détail : `SIGTB_DATA_MODEL.md` 3.2.

Correction de AN-01 : la capture vient du terminal, la réception du serveur ; un écart de capture dans le futur (au-delà d'une tolérance d'horloge paramétrée) qualifie la position « horloge suspecte » sans la rejeter.

### 4.2 Qualification

Calculée par le serveur à la réception, stockée à part (`positions_qualification`) pour que les règles évoluent sans toucher au brut :

| Qualité | Règle (seuils paramétrables, aucun inventé) |
|---|---|
| `fiable` | Précision sous le seuil, vitesse plausible, pas de saut |
| `imprecise` | Précision au-delà du seuil |
| `saut` | Vitesse implicite depuis la position précédente au-delà du maximum paramétré |
| `doublon` | Même appareil, même heure de capture, mêmes coordonnées |
| `horloge_suspecte` | Capture dans le futur ou avant la précédente au-delà de la tolérance |
| `non_associee` | Aucun camion associé à l'appareil à l'heure de capture |

Seules les positions `fiable` servent aux calculs (distances, géorepérage, cycles). Aucune interpolation n'est stockée comme position ; une trajectoire lissée est étiquetée « calculée ».

### 4.3 Fraîcheur

`v_dernieres_positions` expose pour chaque camion : dernière position fiable, âge (`now() - capture`), dernière communication de l'appareil, état GPS calculé :

| État GPS (CDC-D 5.3, dimension 2) | Règle |
|---|---|
| `actif` | Position fiable plus récente que le seuil « récent » |
| `imprecis` | Dernière position imprécise |
| `ancien` | Dernière position fiable plus vieille que le seuil « récent » |
| `indisponible` | L'appareil communique mais ne fournit pas de position |
| `hors_ligne` | Aucune communication depuis le seuil « hors ligne » |

Les seuils sont des réglages serveur (`settings`), saisis par l'administrateur ; tant qu'ils ne sont pas saisis, l'état affiché est « seuil non paramétré » et la couleur grise, jamais verte.

### 4.4 Sources et terminal

Normalisation unique : `recevoir_positions(appareil, lot)` reçoit un tableau normalisé, quelle que soit la source. Un adaptateur par source (Edge Function) traduit le format natif. `iot-ingestion` devient un adaptateur « boîtier HTTP » qui appelle la même fonction ; `ingest_gps_data` est conservée pour compatibilité puis retirée aux comptes. Les quatre tables héritées (AN-03) passent en lecture seule puis en schéma d'archive (D-069 point 4), après migration éventuelle de leurs lignes (aucune à ce jour).

## 5. Modèle d'événements à quatre dimensions

Les quatre dimensions sont **indépendantes** et ne se déduisent pas l'une de l'autre (CDC-D 5.3, 7.1) :

| Dimension | Valeurs | Producteur | Stockage |
|---|---|---|---|
| Déplacement | mouvement, arret, immobilisation_prolongee, inconnu | Calcul sur positions fiables | `etats_ressources` (dimension `deplacement`) |
| GPS et communication | actif, imprecis, ancien, indisponible, hors_ligne | Calcul de fraîcheur (4.3) | `etats_ressources` (dimension `gps`) |
| État opérationnel | disponible, affecte, en_rotation, chargement, dechargement, attente, pause, panne, maintenance, immobilise, hors_service | Voyages, dispatch, immobilisations, déclarations | Vue `v_etat_operationnel` sur les sources existantes (`trips.etat`, `immobilisations`, `vehicles.status`), pas de copie |
| Alerte | information, a_qualifier, anomalie, critique, en_traitement, resolu, cloture | Moteur de règles | `alerts` étendue (D-068) |

Événement opérationnel (`evenements_operationnels`) : un fait daté, immuable, avec type (entrée de zone, sortie de zone, arrêt prolongé, perte GPS, reprise GPS, déclaration de panne, accident, pause, arrivée déclarée...), source (`gps`, `geofence`, `chauffeur`, `dispatch`, `maintenance`, `hse`, `systeme`), objet (camion, rotation, zone), heures de capture et de réception, auteur, données. Il **ne change pas** l'état d'un voyage : un événement « entrée en zone de chargement » peut proposer `AT_LOADING` ; le passage reste fait par `avancer_voyage`, avec `trip_events.origine = 'detecte'` seulement si une règle autorisée et consignée le permet (D-138 « rien ne compte avant validation »).

```mermaid
sequenceDiagram
  participant T as Tablette
  participant L as Localisation
  participant G as Géospatial
  participant E as Événements
  participant R as Règles
  participant C as Centre des décisions
  participant V as Voyages
  T->>L: lot de positions
  L->>L: qualification, dernière position
  L->>G: positions fiables
  G->>E: entrée zone chargement (camion, rotation)
  E->>R: évaluation des règles
  R->>C: alerte « à qualifier » si attente > seuil
  E-->>V: proposition AT_LOADING (affichée au chef de poste)
  Note over V: passage par avancer_voyage seulement
```

## 6. Géospatial

### 6.1 Faisabilité de PostGIS

| Élément | Constat | Preuve |
|---|---|---|
| Image de production | `supabase/postgres:17.6.1.136` | `deploy/vps/docker-compose.yml` l. 161 |
| Image du rejeu et de la base de référence | `public.ecr.aws/supabase/postgres:17.6.1.106` | `scripts/rejeu-migrations.sh` l. 19, `scripts/construire-base-reference.sh` l. 23 |
| Extensions livrées dans l'image du rejeu | `postgis` 3.3.7 (et `postgis_raster`, `postgis_topology`, `postgis_sfcgal`), `pgrouting` 3.4.1, `pg_partman` 5.3.1, `pg_cron` | `docker run --rm --entrypoint sh public.ecr.aws/supabase/postgres:17.6.1.106 -c 'ls $(pg_config --sharedir)/extension'`, 2026-11-22 |
| Extensions activées par les migrations | `uuid-ossp` et `pgcrypto` seulement ; ni `postgis`, ni `pg_cron`, ni `pg_partman` | `grep -hi "CREATE EXTENSION" supabase/migrations/*.sql` |

`pg_cron` (rappels, escalades, purge, qualification par lot) et `pg_partman` (partitionnement mensuel de `positions_brutes`) sont présents dans l'image mais à activer par la même migration additive ; `pg_cron` exige aussi `cron.database_name` dans la configuration de Postgres de la pile, à vérifier avant (modification de la pile : sauvegarde de la configuration, D-069 point 2). Sans `pg_cron`, les traitements périodiques passent par une tâche planifiée du VPS qui appelle une fonction serveur.

Conclusion : faisable sans changer d'image. À vérifier sur le serveur avant la migration : `SELECT name, default_version, installed_version FROM pg_available_extensions WHERE name IN ('postgis','pgrouting','pg_partman');`. Activation par migration additive : `CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions;` (schéma `extensions` comme les autres extensions de la pile), sauvegarde vérifiée avant, rejeu pgTAP. La version 3.3.7 suffit (types `geometry`/`geography`, `ST_DWithin`, `ST_Contains`, index GiST).

### 6.2 Modèle géographique (référentiel unique, CDC-D 4.2)

- `sites` : ajout d'une colonne `emprise geometry(MultiPolygon, 4326)` et d'un point `position geography(Point)` calculé depuis latitude et longitude existantes.
- `infrastructures_site` : ajout d'une géométrie (point ou polygone) ; les types existants (point de chargement, dépôt, pont-bascule, station, atelier, zone de sécurité) couvrent la plupart des zones du CDC-D 8.
- `zones_site` (nouvelle) : zones sans infrastructure (attente, interdite, temporaire, extraction, stockage) rattachées à un site, versionnées.
- `troncons` et `intersections` (nouvelles) : réseau de pistes, sens, longueur, restrictions, état ; fermeture par `fermetures_site` étendue au tronçon.
- `geofence_zones` : **gelée** ; ses lignes sont migrées en `zones_site` puis la table passe en lecture seule et en archive (AN-04). Écriture par fonctions serveur journalisées seulement.

### 6.3 Calculs

Détection par déclencheur `AFTER INSERT` sur `positions_qualification` (positions fiables seulement) ou par lot `pg_cron` chaque minute si la charge l'exige : `ST_Contains`/`ST_DWithin` sur index GiST, état précédent du camion par zone pour n'émettre qu'à l'entrée et à la sortie (hystérésis : durée minimale paramétrée). Distances parcourues : `ST_Length` sur la trajectoire fiable d'une rotation, stockée comme « distance mesurée » candidate dans `distances_voyage.mesure_charge_km` **par une fonction de proposition**, la validation restant humaine (D-033, CDC-D 4.14).

### 6.4 Plan B sans PostGIS

Si l'extension n'est pas disponible sur l'image de production : géométries en `jsonb` GeoJSON et colonnes numériques ; zones circulaires et polygones convexes calculés en PL/pgSQL (haversine, point dans polygone par lancer de rayon) ; pré-filtre par boîte englobante indexée (B-tree sur latitude et longitude) ; aucune route calculée (distances de référence saisies, `distances_reference`). Les contrats d'API et les tables restent identiques ; seul le type de colonne change, ce qui rend le passage ultérieur à PostGIS additif.

### 6.5 Fond de carte

Options à faire choisir par le propriétaire (intégration externe ou ressource du VPS partagé) : (a) tuiles OSM servies depuis un fournisseur à usage commercial (externe, peut être payant) ; (b) serveur de tuiles auto-hébergé sur un extrait de la zone de Nimba (fichier MBTiles ou PMTiles, quelques centaines de Mo, servi par Caddy) ; (c) imagerie fournie par le propriétaire. Recommandation : (b), sans dépendance externe, utilisable par la tablette hors ligne avec le même fichier.

## 7. Modèle des appareils

```mermaid
stateDiagram-v2
  [*] --> en_attente: demande d'enregistrement (code d'activation)
  en_attente --> actif: validation administrateur
  en_attente --> refuse: refus motivé
  actif --> suspendu: suspension motivée
  suspendu --> actif: réactivation motivée
  actif --> revoque: révocation (perte, vol, remplacement)
  suspendu --> revoque
  revoque --> [*]
```

- **Enregistrement** : l'administrateur crée un code d'activation à usage unique et à durée courte ; la tablette l'échange contre un identifiant d'appareil et un **jeton d'appareil** opaque (32 octets aléatoires), dont le serveur ne garde que l'empreinte (SHA-256) ; inventaire (fabricant, modèle, version Android, version de l'application, numéro de série saisi).
- **Association camion** : `associations_appareil` (appareil, camion, début, fin) avec contrainte d'exclusion : un appareil sur un seul camion à la fois, un camion sur un seul appareil principal à la fois (CDC-D 6.5). Changement par fonction journalisée, jamais d'écrasement.
- **Authentification** : les positions et la santé sont envoyées avec le jeton d'appareil seul (collecte possible sans chauffeur connecté, écran verrouillé) ; les déclarations et les étapes de rotation exigent en plus la session du chauffeur (GoTrue), dont l'identité est contrôlée contre l'affectation.
- **Révocation** : immédiate (l'empreinte n'est plus acceptée) ; les positions déjà reçues restent ; un remplacement crée un nouvel appareil et une nouvelle association.
- **Santé** : dernière communication, batterie, état GPS, version, taille de la file, dernière erreur, alimentent l'état « GPS et communication ».
- Les boîtiers `iot_devices` sont repris dans le même modèle (type `boitier`) ; la clé en clair est remplacée par une empreinte (AN-02) avec une période de transition documentée.

## 8. Synchronisation

Reprise de D-103, généralisée :

1. **Idempotence** : chaque opération porte un `client_id` (UUID v4 généré par le terminal). Correction de AN-07 : unicité sur `(auteur_ou_appareil, client_id)`, et l'archivage de l'opération dans le même bloc protégé que son exécution, pour qu'un échec n'annule pas le lot.
2. **Accusé** : la réponse renvoie, par opération, `ok`, `rejouee`, `a_arbitrer`, `erreur_definitive` ou `erreur_temporaire`. Seules `ok` et `rejouee` autorisent le terminal à marquer « synchronisé » ; `erreur_temporaire` n'est pas archivée et peut être renvoyée avec le même `client_id`.
3. **Positions** : canal séparé, par lots, idempotent par `(appareil, sequence)` ; l'accusé renvoie la dernière séquence acceptée, le terminal purge jusqu'à elle.
4. **Conflits** : jamais résolus automatiquement. Version de l'objet (`version` des fiches, D-089 ; `postes.version`, D-087) transmise ; écart = `a_arbitrer`, visible sur le terminal et dans un écran d'arbitrage.
5. **Ordre** : les opérations d'un même objet sont rejouées dans l'ordre du terminal ; l'heure de capture est conservée et distincte de l'heure de réception.
6. **Diagnostic** : `sync_mobile_operations` sert de journal ; un écran administrateur liste les opérations par appareil, statut et motif.

Liste blanche serveur unique, partagée par la PWA et Android (AN-08) ; toute nouvelle fonction fileable est ajoutée par migration et testée.

## 9. Jumeau numérique

Pas de nouveau stockage : le jumeau est une **vue cohérente** de données existantes, chacune avec sa fiabilité.

| Couche | Source unique |
|---|---|
| Réseau (tronçons, intersections, fermetures) | Sites et infrastructures (6.2) |
| Zones | Sites et infrastructures |
| Équipements et terminaux | Flotte, appareils, `v_dernieres_positions` |
| Ressources (chauffeurs, shifts, points de chargement) | Chauffeurs, `postes`, `infrastructures_site` |
| Production | `objectifs_production`, `consolidation_production` |
| Événements | `evenements_operationnels`, `alerts` |

Chaque élément affiché porte sa source, son heure et sa fiabilité ; une ressource sans position récente est grisée, jamais placée (CDC-D 5.10). Ordre : carte 2D fiable (lot 11), couches et relecture, simulation (lot 15) ; 3D hors périmètre tant que la donnée géographique n'est pas validée.

## 10. Moteur de dispatch

| Niveau | Contenu | État | Lot |
|---|---|---|---|
| 1 Assisté | Disponibilités, contraintes serveur, décision manuelle tracée | Existant (D-024, D-087, I2) | 13 (ajout des positions et files) |
| 2 Recommandé expliqué | Score par critère (approche, attente, cycle, km à vide, capacité, saturation, objectifs, contraintes), critères favorables et défavorables, alternatives | Partiel, dans le navigateur (A10) | 13 puis 14 |
| 3 Réaffectation dynamique proposée | Proposition pendant le shift sur événement (panne, file saturée) | Inexistant | 15 |
| 4 Automatisation contrôlée | Application automatique dans un périmètre autorisé, désactivation immédiate | Inexistant | 17 |

Architecture : `recommander_affectations(poste, instant)` en SQL, déterministe, qui renvoie les candidats classés et leur explication ; `decider_affectation` inchangée comme seule porte d'écriture ; chaque recommandation affichée est archivée avec la décision humaine (comparaison du lot 14). Le niveau 4 exige un réglage serveur par périmètre (site, shift, type d'affectation), désactivé par défaut, journalisé, et un interrupteur général.

## 11. Moteur de règles et notifications

- **Catalogue** : `catalogue_regles_alertes()` (D-068, 9 règles en code) devient une table `regles_alertes` versionnée : identifiant, nom, type, source, conditions, seuils, durée, périmètre, priorité, destinataires (rôles et module), délai de prise en charge, escalade, conditions de clôture (CDC-D 5.4). Aucune règle n'est active sans seuil saisi (D-142 point 6).
- **Cycle de l'alerte** (CDC-D 11) : détection, qualification, alerte, notification, acquittement, affectation, intervention, résolution, validation, clôture ; colonnes ajoutées à `alerts` et journal `alerts_journal` ; une alerte ne se ferme que par une fonction motivée.
- **Notifications** : table `notifications` étendue d'une table d'envois `notifications_envois` (canal, état, tentatives, accusé). Canaux : in-app (existant) ; Android par **Firebase Cloud Messaging** (service externe Google, gratuit, intégration externe : décision du propriétaire) ou, à défaut, interrogation par l'application toutes les N secondes quand elle est au premier plan ; e-mail par le SMTP déjà configuré pour GoTrue (même fournisseur, à confirmer) ; SMS seulement si un fournisseur payant est choisi (arrêt prévu par D-069). Anti-doublon par clé (règle, objet, fenêtre) ; rappel et escalade par `pg_cron`.
- Une notification envoyée n'est pas une alerte traitée : l'état de l'alerte reste indépendant.

## 12. Sécurité

- Rôles ajoutés au besoin par décision : `dispatcher` (aujourd'hui `operations_manager`), `controle` (centre de contrôle), `chauffeur` déjà présent (`driver`). Aucun droit nouveau sans décision (D-012).
- Droits de module nouveaux : `appareils`, `localisation` ; lecture des positions limitée au périmètre site (`site_permis`) et aux rôles d'exploitation ; un chauffeur ne lit que ses propres affectations et déclarations.
- Jeton d'appareil haché, révocable, à rotation ; jamais de clé `service_role` sur la tablette ; Edge Functions avec vérification du jeton avant lecture du corps (comme D-030).
- Données de géolocalisation (A9) : conservation paramétrée, purge par `pg_cron` journalisée (seule suppression admise, décidée et consignée), accès journalisé à l'historique d'un camion, information des chauffeurs avant mise en service.
- MFA : activation de `mfa_exige` pour administrateurs et signataires avant la mise en service des appareils (décision du propriétaire, « toujours demander »).

## 13. Réutilisé et créé

| Réutilisé tel quel | Étendu | Créé | Gelé puis archivé |
|---|---|---|---|
| `trips`, `trip_events`, `avancer_voyage`, `decider_affectation`, `tare_references`, `releves_cbg`, `rapprochements_pesee`, `consolidation_production`, `pieces_jointes`, `postes`, `site_permis`, `has_module_*` | `alerts` (cycle complet), `notifications` (envois), `sync_mobile_operations` (clé composite, statuts), `sites` et `infrastructures_site` (géométrie), `fermetures_site` (tronçon), `distances_voyage` (proposition mesurée), `iot-ingestion` (adaptateur), `offline.ts` | `appareils`, `appareils_jetons`, `associations_appareil`, `appareils_sante`, `positions_brutes`, `positions_qualification`, `etats_ressources`, `evenements_operationnels`, `zones_site`, `troncons`, `intersections`, `regles_alertes`, `alerts_journal`, `notifications_envois`, `recommandations_dispatch`, application Android | `iot_gps_readings`, `vehicle_tracking`, `trip_waypoints`, `trip_route_tracking`, `geofence_zones`, `geofence_violations`, `geofence_alerts`, `geofences`, `ingest_gps_data` |

## 14. Plan ajusté des lots 2 à 19

Tailles : S (un jour), M (deux à quatre jours), L (une semaine ou plus). « Sortie testée » = critère atteignable sans matériel ; « sortie CDC-D » = critère du CDC-D 14. Les lots J1 en cours (fiches en quatre gestes, pilotes, I1 à I8 de l'interconnexion) continuent en parallèle : le lot 10 les absorbe.

| Lot | Contenu ajusté à l'existant | Taille | Dépend de | Sortie testée | Prérequis matériel | Décision du propriétaire |
|---|---|---|---|---|---|---|
| 2 | Appareils : tables, enregistrement par code, jeton haché, association exclusive, révocation, santé ; reprise de `iot_devices` (AN-02) ; écran Administration des appareils | M | Décision A1, A2 | pgTAP (exclusivité, révocation, empreinte) | Une tablette pour la sortie CDC-D | Levée des déclencheurs (A1, A2) ; politique de géolocalisation (A9) |
| 3 | Application Android : enregistrement, connexion chauffeur, Foreground Service, Room, collecte adaptative, diagnostic | L | 2 | Émulateur Android, tests instrumentés | Tablettes réelles (modèle, version Android), compte de signature de l'application | Choix MDM et mode kiosque ; distribution (MDM ou APK) |
| 4 | Hors ligne et synchronisation : correction de AN-07, liste blanche unique, canal positions, accusés, arbitrage ; PWA (manifeste, service worker coquille, IndexedDB) | M | 2, 3 | Coupure et reprise simulées, rejeu idempotent | Tablette pour la sortie CDC-D | - |
| 5 | Backend GPS et cartographie : PostGIS (6.1) ou plan B, `positions_brutes`, qualification, `v_dernieres_positions`, adaptateur `iot-ingestion`, composant `CarteSIGTB`, fond de carte, réécriture du contenu de Suivi GPS (menu réglé par D-147) | L | 2 | Positions simulées étiquetées `SIMULATED` en base jetable | Tablette en déplacement réel | Fond de carte (6.5) ; activation PostGIS sur la production (après première saisie réelle : « toujours demander ») |
| 6 | Intelligence flotte et historique : états déplacement et GPS, trajectoires par rotation, relecture ; réécriture des deux écrans | M | 5 | pgTAP sur trajectoires de test | Positions réelles | Seuils de fraîcheur et d'arrêt |
| 7 | Géorepérage et sites : géométries des sites, zones, tronçons ; migration de `geofence_zones` ; détection serveur ; écriture journalisée ; réécriture de Géorepérage | L | 5 | pgTAP entrée et sortie | Relevé terrain des zones (coordonnées) | Zones et tronçons réels à saisir |
| 8 | Événements et déclarations terrain : `evenements_operationnels`, `etats_ressources`, déclarations Android raccordées aux fonctions existantes (`declarer_immobilisation`, `declarer_incident`), photos (D-083) | M | 4, 7 | pgTAP, E2E | Tablette | Liste des déclarations et des catégories |
| 9 | Centre de contrôle : `regles_alertes`, cycle complet de l'alerte, notifications multicanal, escalade ; rôle `controle` | L | 8 | pgTAP du cycle | - | FCM (intégration externe) ; SMS (payant, arrêt D-069) ; destinataires et délais |
| 10 | Intégration transversale : I1, I3 à I7 de l'interconnexion, net SIGTB persisté (A7, AN-05), recommandation serveur | M | Décision A7 | pgTAP de bout en bout (interconnexion, 8) | - | Base facturable du tonnage (A7) |
| 11 | Jumeau numérique 2D | M | 6, 7 | Revue de cohérence sur base jetable | - | - |
| 12 | Cycles et files d'attente : phases reconstituées (déclaré, détecté, validé distingués), temps d'attente, files par point de chargement | M | 8, 11 | pgTAP sur scénarios | Données réelles d'au moins un shift | - |
| 13 | Dispatch assisté : positions, files et disponibilités dans le Dispatch ; `recommander_affectations` serveur | M | 12 | E2E dispatch | Ressources réelles | - |
| 14 | Recommandation intelligente : score expliqué, archivage, comparaison aux décisions humaines | M | 13 | Rejeu sur historique | Durée de données réelles (A4) | Durée minimale de données (déclencheur section 9) |
| 15 | Simulation et réaffectation proposée : bac à sable sans écriture réelle | L | 14 | Simulation sans effet vérifiée par pgTAP | - | - |
| 16 | Optimisation de production | L | 15 | Évaluation sur historique | Historique réel | Objectifs d'optimisation |
| 17 | Dispatch automatique contrôlé : réglage par périmètre, interrupteur, pilote | M | 16 | Désactivation immédiate testée | - | Accord explicite et périmètre du pilote (CDC-D 18) |
| 18 | Télématique professionnelle : adaptateur par source sans réécriture des modules | M par source | 5 | Adaptateur testé sur trames d'exemple fournies par le fabricant | Boîtier choisi, protocole | Choix du fournisseur (intégration externe, payante probable) |
| 19 | Généralisation et industrialisation : instance de recette, supervision, sauvegarde hors serveur, restauration mesurée | L | Tous | Restauration chronométrée | - | Cible de sauvegarde hors serveur ; instance de recette |

Ordre conseillé : 2, 4 (partie serveur et PWA), 5 en parallèle du 3 ; puis 6, 7, 8, 9 ; 10 dès la décision A7 (indépendant du GPS) ; 11 à 13 ; 14 à 17 sur déclencheur ; 18 sur choix du matériel ; 19 en continu. Conformément au CDC-D 15, le niveau A (lots 2, 4, 10) précède le niveau B (5 à 9), qui précède C (11 à 14) et D (15 à 18).

## 15. Décisions à consigner au titre du lot 1

1. **Levée des déclencheurs GPS et mobile hors ligne** de `CLAUDE.md` section 9 pour le développement, critère de sortie maintenu sur matériel réel (A1, A2, A8), avec correction de `CLAUDE.md` dans la même PR.
2. Déclencheurs OCR, prévisions, IA, portails, signature maintenus (A3, A4).
3. Recommandation de dispatch calculée au serveur (A10) ; Realtime non réactivé en v1 (A11) ; PostGIS au lot 5 (A12, remplace l'échéance de D-006).
4. Modèle d'appareil (jeton haché, association exclusive) et liste blanche de synchronisation unique.
5. Base facturable du tonnage (A7) et politique de géolocalisation (A9) : réservées au propriétaire.
