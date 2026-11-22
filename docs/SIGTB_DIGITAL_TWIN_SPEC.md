# SIGTB : jumeau numérique de l'exploitation (D-158, version 2D D-162)

Statut : première version rédigée aux lots 6 et 7 (D-158) ; vue d'ensemble 2D, cycles et files d'attente ajoutés aux lots 11 et 12 (D-162, section 7 ; développés et testés au rejeu, non fusionnés, non déployés). Aucun objet n'est simulé : un objet sans source affiche « sans données ».

Références : CDC directeur 4.2, 5.3, 5.7, 7.3, 8 ; `docs/SIGTB_GEOSPATIAL_SPEC.md` ; `docs/SIGTB_ARCHITECTURE_CIBLE.md` ; `docs/SIGTB_DATA_MODEL.md` ; D-151, D-156, D-158.

## 1. Principe

Le jumeau numérique est la représentation, à un instant donné, de l'état physique et opérationnel de l'exploitation, reconstituée **uniquement** à partir de données enregistrées et datées. Trois règles le gouvernent :

1. **Chaque valeur a une source, une heure et une fiabilité** (CDC 8). Une position ancienne n'est jamais affichée comme actuelle (CDC 15) ; un objet sans donnée est affiché « sans données ».
2. **Les dimensions ne se mélangent pas** : l'état opérationnel (déclaré par les personnes et les fonctions serveur) n'est jamais déduit du GPS ; le GPS fournit des indices (déplacement, présence en zone) que l'humain confronte (CDC 5.3, CDC 10).
3. **Aucune donnée inventée** : ni interpolation de trajectoire, ni position moyenne, ni distance facturable tirée du GPS (D-033, D-150).

## 2. Objets numériques

| Objet | Représentation | Source | Fiabilité affichée |
|---|---|---|---|
| Site | `sites` (coordonnées numériques) | Saisie administrateur | Saisie |
| Ouvrage, zone, voie | `infrastructures_site` + `geom` (polygone, ligne, point), statut, validité, historique `infrastructures_site_versions` ; `v_zones_site` | Saisie (fonctions serveur) ou reprise de `geofence_zones` | Saisie ; surface et longueur géodésiques calculées |
| Fermeture de site ou d'ouvrage | `fermetures_site` | Saisie | Saisie, contrainte serveur au dispatch |
| Camion, engin | `vehicles` (statut de flotte), immobilisations | Saisie, fonctions serveur | Déclaré |
| Terminal (tablette, boîtier) | `iot_devices`, `appareils_associations` | Enregistrement D-152 | Dernière communication datée |
| Position | `positions_gps` (capture et réception distinctes, qualité) ; `v_dernieres_positions` | Tablette, boîtier, traceur | Qualité (`bonne`, `imprecise`, `ancienne`, `aberrante`, `non_qualifiee`), âge sur la capture |
| État de flotte | `v_etats_flotte` : déplacement, GPS et communication, état opérationnel, écart | Positions qualifiées + déclarations | Calculé, seuils `gps_*` exposés |
| Trajet, arrêt | `trajet_positions`, `trajets_camion`, `arrets_camion` | Positions qualifiées | Distance « estimée GPS, non facturable » ; trous non comblés |
| Événement géographique | `evenements_geographiques` (entrée, sortie, présence) ; `v_presences_zones` | Positions qualifiées, calcul serveur | Indice ; heure de capture, incertitude |
| Voyage, rotation | `trips`, `trip_events` (journal immuable) ; fenêtre `v_voyage_fenetres` | Fonctions serveur du cycle | Déclaré, validé |
| Alerte | `alerts` (registre D-068) | Règles du catalogue | Calculée, résolution motivée |

## 3. Chaîne de fiabilité

1. **Capture** : heure de capture fournie par le terminal, jamais remplacée par la réception.
2. **Qualification** à la réception (D-156) ; seules les positions `bonne` et `ancienne` sont **qualifiées** pour les calculs (D-158).
3. **Calcul** côté serveur, déterministe et rejouable (états, trajets, événements), seuils dans `settings`.
4. **Présentation** : âge, source, qualité et heure de lecture affichés ; « sans données » quand rien.
5. **Décision humaine** : écarts et alertes signalent ; aucune donnée validée n'est modifiée automatiquement (CDC 11.5).

## 4. Fait (lots 5 à 7)

- Source unique des positions, qualification, réception par lot, politique D-151 (lot 5).
- États de flotte à quatre dimensions, trajets et arrêts, écrans Intelligence flotte et Historique des trajets (lot 6).
- Référentiel géographique unique avec géométrie PostGIS, reprise sans perte de l'ancien référentiel, événements géographiques côté serveur avec hystérésis, alertes par le registre D-068, écran Géorepérage, zones et routes dans Sites, indices GPS dans le voyage (lot 7).
- Carte commune réutilisée par tous les écrans géographiques.

## 5. À venir au lot 11

- **Vue d'ensemble** : une carte de pilotage qui superpose zones, voies, camions (couleur GPS) et état opérationnel, avec horodatage de chaque couche et rejeu à une heure passée (positions qualifiées seulement).
- **Files et occupation** : nombre de camions présents par zone (chargement, attente, déchargement) à partir des présences, comparé aux capacités saisies ; temps d'attente observés.
- **Cycles** : temps de cycle par rotation reconstitués à partir des fenêtres de voyage et des indices géographiques, toujours confrontés aux déclarations (aucune transition automatique).
- **Réseau** : sens, restrictions et intersections des tronçons (CDC 4.2), distance de référence par itinéraire confrontée à la distance estimée GPS.
- **Fiabilité agrégée** : taux de positions qualifiées par terminal et par période, couverture GPS par voyage.
- Toute prévision, détection d'anomalie apprise ou recommandation reste soumise au déclencheur de CLAUDE.md section 9 (durée de données réelles fixée par le propriétaire).

## 6. Limites de cette version

- Aucune donnée réelle tant qu'aucun terminal n'est en service (critère de sortie du lot 3) : tout est « testé », jamais « terminé » (A8).
- Les positions reçues après le calcul de leur période ne sont pas rejouées dans les événements (`docs/SIGTB_GEOSPATIAL_SPEC.md` section 16).
- Les voies n'ont pas encore de topologie (sens, intersections).

## 7. Lots 11 et 12 : vue d'ensemble 2D, cycles, files (D-162)

Migration `20261205100000_jumeau_cycles.sql` (lectures seulement, aucun stockage) ; détail des cycles : `docs/SIGTB_CYCLES_SPEC.md`.

**Écran « Jumeau numérique »** (Exploitation, droit `trips` ou `gps_tracking`), sur la carte commune `Carte/CarteCommune.tsx` :

| Couche ou panneau | Source | Fiabilité affichée |
|---|---|---|
| Zones, routes et tronçons, points de chargement et destinations (couches activables) | `v_zones_site` | Saisie ; « non localisé » sans géométrie ; capacité saisie ou « inconnue » |
| Camions, chargeuses et pelles (couches activables) | `v_etats_flotte` + `vehicles.vehicle_type` (`loader`, `excavator`) | Dernière position qualifiée avec son âge ; couleur = état GPS, jamais l'état opérationnel ; marqueurs absents hors D-151 (mention) ; capacité « inconnue » si non saisie |
| Files d'attente actuelles | `files_attente()` | Présents, dont sans position récente ; capacité ou « inconnue » ; camions actifs du site suivis par GPS |
| Rotations en cours | `v_etats_flotte` (voyage) | État déclaré, état GPS du camion |
| Alertes et dossiers ouverts | `v_file_controle` (D-160) | Priorité, délai dépassé |
| Objectifs du jour et réalisé | `v_realisation_objectifs` (D-155) | Tonnage livré non définitif tant que non accepté |

**Cycles et files** : phases reconstituées par rotation, chaque borne avec sa nature (observée GPS, déclarée, validée, ticket CBG), indicateurs par période, camion, chauffeur, shift, site, point de chargement et destination ; files à un instant à partir des présences en zones. Écran « Cycles et files d'attente » et panneau du tableau de bord.

**Reste à faire** (hors lots 11 et 12) : rejeu de la carte à une heure passée, topologie des voies et distance de référence par itinéraire, fiabilité agrégée par terminal, placement des dossiers sur la carte (aujourd'hui en liste). Aucune 3D tant que la donnée géographique n'est pas validée (CDC 8).
