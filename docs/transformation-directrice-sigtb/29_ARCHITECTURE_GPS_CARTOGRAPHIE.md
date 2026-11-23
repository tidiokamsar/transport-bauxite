# 29. Architecture GPS et cartographie

Groupe B. Redige le 2026-11-22 (`date -u` : 2026-11-22 23:36 UTC). Sources web consultees le 2026-11-22. Conventions **[PD]** publiquement documente, **[AN]** analyse, comme au document 03.

## 1. Existant verifie dans le depot (commit `ea79b53`)

Verifie par lecture de `supabase/migrations`, `src/components/Carte/` et de `docs/SIGTB_GEOSPATIAL_SPEC.md`. Les 129 fichiers de migrations correspondent en nombre aux 129 migrations de la production indiquees au cadre (document 00) ; le deploiement de chaque objet est a confirmer par le groupe A.

| Objet | Ou | Constat |
|---|---|---|
| PostGIS | `20261203090000_positions_gps.sql` | Extension dans le schema `extensions` (3.3.7 selon la spec) ; repli haversine `gps_distance_m` si absente ; la migration `20261203100000` exige PostGIS |
| `positions_gps` | `20261203090000` | Source unique ; heure de capture et de reception distinctes ; `source` (`tablette`, `boitier`, `traceur`, `reprise`) ; `qualite` (`bonne`, `imprecise`, `ancienne`, `non_qualifiee`, `aberrante`) et `motifs_qualite` ; aucune interpolation |
| `appareil_envoyer_positions` | `20261203090000` | RPC des tablettes, jeton `X-SIGTB-Jeton`, lot de 500 au plus, accuse par position, politique D-151 (service ouvert) |
| `ingest_gps_data` | `20261111150000`, redefinie en `20261203090000` | Reception boitier via l'Edge Function `iot-ingestion` (routes `/gps`, `/fuel`, `/telemetry`), heure de capture conservee |
| `v_dernieres_positions` | `20261203090000` | Derniere position par camion, `fraicheur` (`recente`, `ancienne`, `hors_ligne`), `etat_gps` |
| `v_etats_flotte` | `20261203100000` | Quatre dimensions distinctes : deplacement, GPS et communication (`actif`, `imprecis`, `ancien`, `indisponible`, `hors_ligne`), etat operationnel (jamais deduit du GPS), ecarts |
| `infrastructures_site` | `20261115230000`, etendue en `20261203100000` | Referentiel unique ; types `point_chargement`, `depot_reception`, `pont_bascule`, `station_carburant`, `atelier`, `zone_securite`, `zone_attente`, `depot_engins`, `zone_interdite`, `zone_temporaire`, `perimetre_site`, `poste_controle`, `route`, `troncon` ; `geom` 4326, statut, validite, alertes, historique `infrastructures_site_versions` ; ecriture par `enregistrer_zone_site` et `changer_statut_zone_site` |
| `evenements_geographiques` | `20261203100000` | Entree et sortie de zone polygonale, hysteresis, `incertitude_s`, immuable, calcul serveur `calculer_evenements_geographiques` declenche apres insertion |
| `detecter_evenements_gps` | `20261203110000_evenements_terrain.sql` | Tache serveur (service_role) : `arret_prolonge`, `perte_communication`, `reprise_communication` dans `evenements_operationnels` (D-159) |
| Carte web | `src/components/Carte/CarteCommune.tsx`, `carte.ts` | Leaflet et react-leaflet ; tuiles : `VITE_CARTE_TUILES_URL`, sinon reglage `carte_tuiles_url`, sinon OSM public |
| Ecart releve | `src/components/Dashboard/CarteFlotte.tsx` ligne 37 | URL des tuiles OSM publiques **ecrite en dur**, hors de la regle commune `urlTuiles` |
| Android | `android/` | Aucune bibliotheque de carte (collecte et declarations seulement) |

Remarque [AN] : la demande mentionnait `detecter_evenements_gps` ; elle existe, mais les entrees et sorties de zone sont produites par une autre fonction, `calculer_evenements_geographiques`. Deux moteurs d'evenements coexistent donc (zones dans `evenements_geographiques`, etats temporels dans `evenements_operationnels`) : a unifier en lecture (section 6.3), sans fusionner les tables.

## 2. Comparatif des briques cartographiques

| Brique | Constat [PD] | Source | Cout et dependance [AN] | Verdict [AN] |
|---|---|---|---|---|
| Leaflet (actuel) | Environ 40 Ko de JS ; tuiles, WMS, GeoJSON, superpositions ; extensions par plugins ; la page annonce une 2.0 en beta (19 novembre 2026), pas de vecteur natif mentionne | [leafletjs.com](https://leafletjs.com/) | Gratuit, aucune dependance de fournisseur ; deja integre | **Conserver** pour le web ; ne pas migrer vers la 2.0 beta avant sa version stable |
| MapLibre GL JS | Fork communautaire de Mapbox GL JS 1.13 sous licence BSD-3, rendu vectoriel GPU, activement publie | [MapTiler, annonce du fork](https://www.maptiler.com/news/2021/01/mapbox-gl-open-source-fork/), [README MapLibre](https://raw.githubusercontent.com/maplibre/maplibre-gl-js/main/README.md) | Gratuit ; exige des tuiles vectorielles et un style ; nouvelle dependance UI (interdite sans decision par `CLAUDE.md`) | Option future seulement si un besoin vectoriel est nomme (rotation, 3D, gros volumes) |
| Mapbox GL JS et API | Facturation au chargement de carte ; interactions sans surcout ; sources secondaires : 50 000 chargements gratuits par mois puis 5 USD les 1 000 ; Map Matching : chiffres contradictoires selon les sources | [docs Mapbox, tarification GL JS](https://docs.mapbox.com/mapbox-gl-js/guides/pricing/), [Woosmap](https://www.woosmap.com/blog/mapbox-pricing), [usagepricing](https://www.usagepricing.com/blueprint/mapbox) | Licence non libre depuis decembre 2020, compte et cle, cout variable ; la grille officielle n'a pas pu etre lue | **Ecarter** |
| Tuiles OSM publiques (`tile.openstreetmap.org`) | Usage intensif bloquable sans preavis ; hors ligne et telechargement en masse interdits ; attribution visible obligatoire ; User-Agent identifiant ; aucune garantie de service | [Politique d'usage des tuiles OSMF](https://operations.osmfoundation.org/policies/tiles/) | Gratuit mais sans garantie et interdit hors ligne | **Remplacer** par des tuiles auto-hebergees avant tout usage terrain |
| PMTiles et Protomaps | Archive de tuiles en un seul fichier, lue par requetes HTTP de plage, sans serveur de tuiles ; licence BSD-3 ; hors ligne : embarquer le fichier dans l'application ; generation possible depuis OSM (Planetiler) ou conversion MBTiles | [GitHub PMTiles](https://github.com/protomaps/PMTiles), [Protomaps, deploiement](https://docs.protomaps.com/deploy/), [MapLibre Flutter, PMTiles](https://maplibre.org/flutter-maplibre-gl/advanced/pmtiles/) | Gratuit ; un fichier statique servi par le Caddy existant (pas de nouveau service) ; extrait limite a la region du site | **Retenir** pour le web (via MapLibre seulement, voir 7) ou fournir des tuiles raster |
| MBTiles | Format SQLite de tuiles ; lu par osmdroid nativement, et par MapLibre via une source `mbtiles://` | [wiki osmdroid](https://github.com/osmdroid/osmdroid/wiki/Offline-Map-Tiles), [MapLibre, travail hors ligne](https://maplibre.org/maplibre-native-ffi/guides/work-offline/) | Gratuit ; un fichier par site | **Retenir** pour la tablette (raster MBTiles) |
| osmdroid (Android) | Plusieurs caches hors ligne, dont MBTiles ; archives detectees dans le repertoire de base | [wiki osmdroid](https://github.com/osmdroid/osmdroid/wiki/Offline-Map-Tiles) | Gratuit ; vue Android classique a integrer dans Compose | Candidat Android, a confirmer par un essai |
| MapLibre Native (Android) | Regions hors ligne en boite englobante stockees en SQLite (documentation du plugin Flutter ; API Android native non lue) | [MapLibre Flutter, regions hors ligne](https://maplibre.org/flutter-maplibre-gl/advanced/offline-regions/) | Gratuit ; plus lourd | Candidat Android alternatif |
| Mapbox SDK Android | Regions hors ligne documentees | [docs Mapbox, hors ligne Android](https://docs.mapbox.com/android/maps/guides/offline) | Compte, cle, facturation | Ecarter |
| PostGIS | Deja active ; geometrie, index GiST, `st_covers` utilises | `20261203100000_flotte_georeperage.sql` | Gratuit ; deja en place | **Conserver** comme moteur unique de calcul |
| GeoServer | Publie une table ou une vue PostGIS en WMS et WFS, edition WFS-T ; vues a declarer dans `geometry_columns` ; cle primaire immuable via WFS-T | [GeoServer, demarrage PostGIS](https://docs.geoserver.org/latest/en/user/gettingstarted/postgis-quickstart/), [GeoServer, PostGIS](https://docs.geoserver.org/main/en/user/data/database/postgis.html) | Service Java supplementaire sur le VPS partage ; contournerait les fonctions serveur d'ecriture et la RLS si mal configure | **Ecarter** : l'ecriture passe par `enregistrer_zone_site`, la lecture par vues RLS |
| OSRM | Services `route`, `nearest`, `table` (matrice de durees et distances), `match` (timestamps croissants, `radiuses` = precision GPS, `gaps`, `tidy`, confiance 0 a 1), `trip`, `tile` | [OSRM API v5.24](https://project-osrm.org/docs/v5.24.0/api/) | Gratuit, auto-hebergeable ; exige un graphe routier | Utile **seulement** si les pistes privees sont saisies comme graphe ; sinon aucune valeur (pistes minieres absentes d'OSM ou incompletes) |
| Valhalla (Meili) | Map matching : `trace_route` et `trace_attributes` ; modes dont `map_snap` | [Valhalla, API map matching](https://valhalla.github.io/valhalla/api/map-matching/api-reference), [Meili](https://valhalla.github.io/valhalla/meili/overview) | Gratuit, auto-hebergeable, plus lourd qu'OSRM | Meme reserve qu'OSRM |
| Mapbox Map Matching | Payant a la requete (montants contradictoires selon les sources) | [usagepricing](https://www.usagepricing.com/blueprint/mapbox) | Dependance et cout | Ecarter |

## 3. Pistes minieres privees : referentiel propre

[AN] Les pistes d'un site minier sont privees, evoluent avec l'avancement et ne sont ni completes ni a jour dans OSM. Un moteur de calcul d'itineraire public (OSRM, Valhalla, Mapbox) ne connait donc pas le reseau reel : un map matching sur OSM produirait des distances fausses, et une distance fausse ne doit jamais approcher la facturation (D-033 : km contractuellement eligible). Consequence :

1. Le reseau de pistes est un **referentiel KOGON** saisi dans `infrastructures_site` (types `route`, `troncon`), versionne, motive.
2. La distance de reference d'un trajet est une **distance contractuelle de troncons** (somme des longueurs de troncons, ou distance convenue par trajet origine-destination dans le dossier contractuel), jamais une distance GPS. La distance GPS reste `estimee_gps_non_facturable` (deja le cas dans `trajets_camion`).
3. Un map matching ne devient utile qu'apres la saisie d'un graphe complet ; il servirait alors a **controler** (ecart entre km compteur, km GPS et km de troncons), jamais a facturer.

## 4. Referentiel geospatial cible

[AN] Le referentiel existant couvre deja l'essentiel. Le complement porte sur la structure du reseau et les distances contractuelles, sans nouvelle table de zones.

| Objet | Etat | Cible |
|---|---|---|
| Site, perimetre | `sites`, type `perimetre_site` | Conserver |
| Aire de chargement | `point_chargement` (polygone) | Conserver ; rattacher l'engin de chargement affecte au poste |
| Aire de dechargement, depot CBG | `depot_reception` | Conserver ; lier au ticket CBG (lieu de pesee) |
| Pont-bascule CBG | `pont_bascule` | Conserver ; point de controle de la rotation |
| Station carburant CBG | `station_carburant` | Conserver |
| Zones (attente, interdite, temporaire, depot engins, securite) | Types existants | Conserver |
| Point de controle | `poste_controle` (polygone obligatoire) | Conserver |
| Piste, troncon | `route`, `troncon` (ligne ou corridor) | **Ajouter** : noeuds d'extremite (troncon de A vers B), sens de circulation, longueur de reference saisie (la longueur geodesique calculee reste affichee a cote), vitesse de reference ; statut existant |
| Itineraire contractuel | Absent | **Creer** : origine (aire de chargement), destination (depot), suite ordonnee de troncons, distance contractuelle, version et validite ; reference du dossier contractuel (D-033) |
| Geofence | `infrastructures_site` + alertes | Conserver (aucune table de geofence separee : D-158) |

```mermaid
erDiagram
  SITES ||--o{ INFRASTRUCTURES_SITE : contient
  INFRASTRUCTURES_SITE ||--o{ INFRASTRUCTURES_SITE_VERSIONS : historise
  INFRASTRUCTURES_SITE ||--o{ EVENEMENTS_GEOGRAPHIQUES : "zone franchie"
  ITINERAIRES_CONTRACTUELS }o--|| INFRASTRUCTURES_SITE : "origine (chargement)"
  ITINERAIRES_CONTRACTUELS }o--|| INFRASTRUCTURES_SITE : "destination (depot)"
  ITINERAIRES_CONTRACTUELS ||--o{ ITINERAIRE_TRONCONS : "suite ordonnee"
  ITINERAIRE_TRONCONS }o--|| INFRASTRUCTURES_SITE : "troncon"
  POSITIONS_GPS }o--|| VEHICLES : "camion a l'heure de capture"
  POSITIONS_GPS ||--o{ EVENEMENTS_GEOGRAPHIQUES : "position confirmante"
```

Les tables `ITINERAIRES_CONTRACTUELS` et `ITINERAIRE_TRONCONS` sont des propositions [AN] a cartographier contre l'existant (regle 6 de `CLAUDE.md`) par le groupe F avant toute creation.

## 5. Modele de collecte GPS

### 5.1 Champs

Le modele de `positions_gps` est conforme aux bonnes pratiques observees (heure de capture distincte de la reception, precision fournie, source etiquetee, idempotence par `client_id`) [AN]. Complement propose :

| Champ | Existe | Proposition [AN] |
|---|---|---|
| `latitude`, `longitude`, `geom`, `precision_m`, `vitesse_kmh`, `cap_deg`, `altitude_m` | Oui | Conserver ; NULL si absent |
| `capture_le`, `recu_le` | Oui | Conserver |
| `source` | Oui | Ajouter la valeur `saisie_manuelle` pour une position indiquee sur la carte par un utilisateur (ex. lieu d'une panne sans GPS), jamais melee aux calculs de trajets |
| `details.fournisseur` | Oui | Conserver (Fused, GPS, reseau) |
| Nombre de satellites, HDOP | Non | Facultatif dans `details` si le terminal le fournit ; jamais exige |
| `details.simulee` | Oui (drapeau local) | Conserver : qualite `aberrante` au serveur |

### 5.2 Qualite de la position et etat du signal

Deux notions a ne pas confondre [AN] : la **qualite d'une position** (attribut de la ligne, figee a la reception) et l'**etat GPS d'un camion** (calcule a l'instant de lecture). Correspondance avec les six etats demandes :

| Etat demande | Niveau | Regle existante |
|---|---|---|
| Actif | Camion | `v_etats_flotte` : `actif` (derniere position qualifiee recente) |
| Imprecis | Position et camion | Qualite `imprecise` (precision absente ou au-dela de 50 m) ; camion `imprecis` |
| Ancien | Position et camion | Qualite `ancienne` (recue plus de 60 min apres capture) ; camion `ancien` (au-dela du seuil recent, 120 s) |
| Indisponible | Camion | `indisponible` : terminal communiquant sans position qualifiee recente (GPS coupe, permission retiree) |
| Hors ligne | Camion | `hors_ligne` : aucune reception ni communication depuis 900 s |
| Inconnu | Camion | Deplacement `inconnu` ; a ajouter comme etat GPS explicite quand **aucun terminal n'est associe** au camion (aujourd'hui confondu avec `hors_ligne`) |

```mermaid
stateDiagram-v2
  [*] --> Inconnu : aucun terminal associe
  Inconnu --> Actif : terminal associe et position qualifiee recente
  Actif --> Imprecis : derniere position imprecise
  Imprecis --> Actif : position qualifiee
  Actif --> Ancien : age > gps_fraicheur_recente_secondes
  Ancien --> Actif : nouvelle position qualifiee
  Actif --> Indisponible : terminal communique, pas de position qualifiee
  Indisponible --> Actif : position qualifiee
  Ancien --> HorsLigne : age > gps_fraicheur_hors_ligne_secondes et aucune communication
  Indisponible --> HorsLigne : aucune communication
  HorsLigne --> Actif : reprise (evenement reprise_communication)
  Actif --> Inconnu : terminal dissocie
```

Regle d'affichage maintenue : au-dela du seuil recent, « Derniere position connue, pas une position actuelle » ; aucun etat calcule ne modifie l'etat operationnel (D-158).

## 6. Geofencing et evenements

### 6.1 Evenements existants et a completer

| Evenement demande | Existant | Proposition [AN] |
|---|---|---|
| Entree de zone | `evenements_geographiques.type = 'entree'` (hysteresis, incertitude) | Conserver |
| Sortie de zone | `type = 'sortie'` avec duree de presence | Conserver |
| Arret prolonge | `evenements_operationnels.type = 'arret_prolonge'` (`detecter_evenements_gps`) | Conserver |
| Presence prolongee dans une zone | `presence_max_minutes` stocke, sans alerte (limite 2 de D-158) | Brancher sur besoin nomme (attente au chargement ou a la pesee) |
| Hors zone (hors piste, hors perimetre) | Absent | Corridor de troncons : position qualifiee hors de tout corridor en service pendant N positions = evenement `hors_itineraire` ; signalement seulement |
| Perte et reprise GPS | `perte_communication`, `reprise_communication` | Conserver |
| Incoherence | `v_etats_flotte.ecart` (`immobilise_en_mouvement`, `voyage_immobile`, `mouvement_hors_service`) | Ajouter : `destination_differente` (dechargement observe dans une autre zone que la destination affectee, principe misroute du document 03) ; `ticket_sans_passage` (ticket CBG sans entree observee au depot pendant la fenetre de la rotation, si GPS actif) ; toujours un indice, jamais une preuve |

### 6.2 Principes non negociables (rappel de l'existant)

- Le GPS ne prouve jamais un chargement ni un dechargement (CDC 10) : evenements = indices.
- Seules les positions `bonne` et `ancienne` entrent dans les calculs.
- Un trou n'est jamais comble ; l'incertitude est exposee.

### 6.3 Flux cible

```mermaid
flowchart TB
  T[Tablette : appareil_envoyer_positions] --> P[(positions_gps)]
  B[Boitier futur : iot-ingestion /gps -> ingest_gps_data] --> P
  P -->|declencheur geo_apres_positions| G[calculer_evenements_geographiques]
  G --> EG[(evenements_geographiques)]
  CRON[Tache serveur periodique] --> D[detecter_evenements_gps]
  D --> EO[(evenements_operationnels)]
  P --> V1[v_dernieres_positions]
  P --> V2[v_etats_flotte]
  EG --> L[Vue de lecture unifiee proposee : indices GPS d'une rotation]
  EO --> L
  L --> R[Fiche rotation, onglet Indices GPS]
  L --> A[Registre d'alertes D-068]
```

Point d'attention (corrige par la coordination, preuve : `docs/SIGTB_DEPLOYMENT_RUNBOOK.md`, etat verifie sur le VPS le 2026-11-22) : pg_cron n'est pas active, mais les taches sont posees par cron systeme : `/etc/cron.d/sigtb-evenements` lance `detecter_evenements_gps()` toutes les 5 minutes et `/etc/cron.d/sigtb-gps` lance `gps_purger_positions(NULL)` a 04:30 ; journaux `/var/log/sigtb-*`. Elles tournent a vide tant qu'aucune tablette n'emet de positions.

## 7. Recommandation

| Decision | Classe | Argument [AN] |
|---|---|---|
| Leaflet reste la bibliotheque web | CONSERVER | Deja integree, legere, sans fournisseur ; les besoins (marqueurs, polygones, traces) n'exigent pas de vecteur ; `CLAUDE.md` interdit une nouvelle dependance UI sans decision |
| Fin de l'usage des tuiles OSM publiques en exploitation | REMPLACER | La politique OSMF interdit le hors ligne et le telechargement en masse, et n'offre aucune garantie ; une salle de controle qui affiche la flotte toute la journee releve d'un usage soutenu |
| Tuiles raster auto-hebergees de la region du site | CREER | Un extrait raster limite (zone du site et trajets vers CBG), genere une fois depuis les donnees OSM (licence ODbL, attribution conservee : [OSM, copyright](https://www.openstreetmap.org/copyright)) puis servi en fichiers statiques par le Caddy existant via `VITE_CARTE_TUILES_URL` ; aucun code a changer (spec section 8) ; option vectorielle PMTiles seulement si MapLibre est un jour decide |
| Image aerienne du site | A confirmer | Les pistes privees n'apparaissent que sur une image recente ; source et licence a fournir par le proprietaire (drone, leve topographique, image achetee) ; ne pas utiliser de fond satellite commercial sans licence |
| Corriger `CarteFlotte.tsx` | CORRIGER | Utiliser `urlTuiles` comme les autres ecrans |
| Carte sur tablette | CREER (lot ulterieur) | MBTiles raster du site embarque, bibliotheque a choisir apres essai (osmdroid ou MapLibre Native) ; inutile pour la collecte, utile pour la navigation et la declaration localisee |
| PostGIS comme moteur unique | CONSERVER | Deja en place ; aucun service geographique supplementaire |
| GeoServer, Mapbox | ABANDONNER | Service en plus sur un VPS partage ou dependance payante, sans besoin |
| OSRM ou Valhalla | Sur declencheur | Seulement apres saisie d'un graphe de pistes complet, pour controle d'ecarts, jamais pour facturer |
| Itineraires contractuels de troncons | CREER (apres cartographie) | Donne une distance de reference opposable, coherente avec D-033, independante du GPS |
| Etat GPS `inconnu` (aucun terminal) | AMELIORER | Distinguer « jamais equipe » de « hors ligne » |
| Vue unifiee des indices GPS par rotation | AMELIORER | Deux moteurs d'evenements existent ; une seule lecture pour l'utilisateur |

Couts a anticiper [AN] : stockage et bande passante des tuiles sur le VPS (un extrait regional reste modeste, a mesurer a la generation) ; temps de generation des tuiles ; saisie initiale des pistes et des itineraires par l'exploitation ; aucune licence.

Dependances a anticiper : donnees OSM (licence ODbL, attribution obligatoire) ; image aerienne a fournir ; graphe de pistes a maintenir par KOGON a chaque modification de piste.
