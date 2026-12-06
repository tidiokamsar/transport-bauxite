# SIGTB : spécification géospatiale (lots 5, 6 et 7 ; D-156, D-158)

> **Erratum du 2026-12-06 (lot R0, regle D-070).** La source de position continue est desormais le GPS embarque des camions, recu par un connecteur (D-265) ; la reception par tablette (`appareil_envoyer_positions`, politique D-151 point A9) n'est plus la voie prevue. `positions_gps` reste la source unique. Le texte ci-dessous est conserve tel quel.

Lots 6 et 7 (intelligence flotte, trajets, géorepérage, référentiel unique) : sections 10 à 16, D-158.

Statut du lot 5 : développé et testé (pgTAP `81_positions_gps`, 48 assertions), non fusionné, non déployé. Aucune position réelle tant qu'aucune tablette ni aucun boîtier n'est en service (critère de sortie du lot 3). Migration `supabase/migrations/20261203090000_positions_gps.sql`.

Références : CDC directeur 5.1, 5.3, 5.7, 6.4, 7, 13 ; D-151 (géolocalisation des chauffeurs) ; D-152 (appareils) ; D-154 (synchronisation) ; D-157 (connexion chauffeur, contrat 3.7) ; `docs/SIGTB_API_CONTRACTS.md` sections 3.7, 4 et 10 ; `docs/SIGTB_GPS_ANDROID_SPEC.md` section 7.

## 1. PostGIS

- Activé par la migration dans le schéma `extensions` (`CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions`), version 3.3.7 dans les images `supabase/postgres:17.6.1.106` (rejeu) et `17.6.1.136` (production).
- Colonne `positions_gps.geom` de type `extensions.geometry(Point, 4326)`, **générée** depuis `latitude` et `longitude` (jamais saisie), index GiST. La restauration crée les extensions du dump dans `extensions` avant `pg_restore` (correctif de main, PR « restauration avec les extensions du dump »).
- **Repli** si PostGIS est absent : la migration le signale (`NOTICE`) et ne crée pas `geom` ; latitude et longitude restent la source, les distances sont calculées par `gps_distance_m` (haversine, rayon moyen 6 371 008,8 m), qui ne dépend pas de PostGIS. Aucune fonction du lot 5 n'exige PostGIS.

## 2. Source unique : `positions_gps`

| Champ | Sens |
|---|---|
| `appareil_id` | Appareil émetteur (`iot_devices`, D-152) |
| `vehicle_id` | Camion résolu par l'association historisée de l'appareil **à l'heure de capture** (`gps_camion_a`) |
| `driver_id`, `service_id` | Chauffeur et service ouverts à l'heure de capture |
| `client_id` | Unique par appareil (`UNIQUE NULLS NOT DISTINCT (appareil_id, client_id)`) ; sans `client_id`, dérivé de `(appareil, sequence)` |
| `sequence`, `lot_client_id` | Séquence du terminal et lot (contrat 4) |
| `latitude`, `longitude`, `geom` | WGS 84 (4326) |
| `precision_m`, `vitesse_kmh`, `cap_deg`, `altitude_m` | Tels que fournis, NULL si absents (jamais 0 par défaut) |
| `capture_le` | Heure de capture fournie ; NULL = inconnue (boîtier sans horodatage, reprise) |
| `recu_le` | Heure de réception (`now()`) |
| `source` | `tablette`, `boitier`, `traceur`, `reprise` |
| `qualite`, `motifs_qualite` | Voir 3 |
| `details` | `fournisseur`, `qualite_terminal`, `odometre_km`, `envoye_le` du lot |

Écriture par les fonctions de réception seulement (aucun droit d'écriture des comptes). Aucune interpolation, aucun lissage, aucune position déplacée.

Tables concurrentes, marquées « Non reprise (D-156) » par commentaire, sans suppression : `iot_gps_readings` (reprise dans `positions_gps` en qualité `non_qualifiee`, son horodatage étant l'heure de réception ; plus écrite), `vehicle_tracking` (copie de la précédente ou héritage Bolt : non reprise, comptée au journal de migration, plus écrite), `trip_waypoints` et `trip_route_tracking` (sans producteur). Les écrans Intelligence flotte, Historique et Géorepérage les lisent encore ; ils seront refaits aux lots 6 et 7 sur `positions_gps`.

## 3. Qualification (à la réception, `gps_qualifier`)

| Qualité | Règle (réglage, défaut) |
|---|---|
| `aberrante` | capture dans le futur au-delà de `gps_tolerance_futur_secondes` (120) ; précision au-delà de `gps_precision_aberrante_m` (500) ; saut impossible : vitesse moyenne depuis la capture qualifiée précédente du même appareil au-delà de `gps_vitesse_max_kmh` (150) ; position simulée (`qualite_terminal` contient `simulee`) |
| `imprecise` | précision absente ou au-delà de `gps_precision_imprecise_m` (50) |
| `ancienne` | reçue plus de `gps_retard_ancienne_minutes` (60) après la capture (transmise en différé) |
| `non_qualifiee` | heure de capture inconnue |
| `bonne` | aucun des cas |

Tous les motifs sont conservés dans `motifs_qualite`. Les réglages sont des entiers dans `settings` (validés par `valider_reglage`, écran Paramètres > Réglages serveur), lus par `gps_parametre`.

## 4. Réception

- **Tablette et traceur** : RPC PostgREST `POST /rest/v1/rpc/appareil_envoyer_positions` `{ "p_positions": [...] }` ou `{ "p_positions": { "lot_client_id", "envoye_le", "positions": [...] } }`, clé `apikey` publique et jeton d'appareil dans l'en-tête `X-SIGTB-Jeton` (vérifié par `sync_appareil_authentifie`, D-152) ; appareil `actif` exigé. 500 positions au plus (`gps_lot_max`).
- **Boîtier** : `POST /functions/v1/iot-ingestion/gps` (inchangée côté authentification) appelle `ingest_gps_data(..., p_capture_le, p_precision, p_client_id)` ; l'heure de capture fournie (`capture_le` ISO 8601) est conservée ; sans elle, `non_qualifiee`. Réponse `{ ok, accuse }`.
- **Accusé** (les deux) : `{ lot_client_id, recu_le, acceptees, deja_recues, refusees, rejetees: [{ index, sequence, client_id, code }], derniere_sequence_acceptee, positions: [{ index, client_id, sequence, statut, motif | qualite, motifs }] }`. Statuts : `acceptee`, `deja_recue` (rien n'est réécrit), `refusee` (motif : `corps_invalide`, `champ_invalide`, `client_id_absent`, `coordonnees_invalides`, `capture_absente`, `appareil_non_associe`, `hors_service`). Une position refusée n'est **pas conservée**.
- Erreurs du lot entier : `28000` jeton absent ou invalide ; `P0001` `appareil_inactif` ; `22023` `corps_invalide` ; `54000` `lot_trop_grand`.
- Pas de nouvelle route Edge : la RPC suffit et évite une modification du Caddy partagé. La route `sigtb-terrain/v1/positions` du contrat 4, si elle est créée, appellera `gps_recevoir` (service seulement) avec le même accusé.

## 5. Politique D-151

- Une position n'est acceptée que si, **à l'heure de capture**, l'appareil est associé à un camion et un service est ouvert : tablette, son propre service (même camion) ; boîtier ou traceur, un service ouvert sur le camion ou le camion dans l'équipe d'un poste ouvert. Une position hors service est refusée et non conservée.
- Service (`services_appareil`) : ouvert par `appareil_ouvrir_service(p_driver_id, p_code)` (contrat 3.7), un seul ouvert par tablette et par chauffeur ; valable jusqu'à sa fermeture, la clôture du poste ou la fin prévue du poste plus `gps_service_tolerance_minutes` (30).
- Ouverture, dans l'ordre : jeton et tablette active associée (`28000`, `P0001`) ; chauffeur actif affecté au camion dans un poste ouvert (`42501`) ; au plus `chauffeur_code_essais_max` (5) échecs en `chauffeur_code_blocage_minutes` (15) par chauffeur ou par tablette, sinon refus temporaire ; code comparé à son hachage bcrypt, message unique « code chauffeur incorrect » ; note d'information signée de la version en vigueur, sinon service non ouvert et objet renvoyé avec `note_information_signee: false`. Les refus d'essai et de blocage sont renvoyés avec le statut HTTP 403 (`response.status`) et un corps au format des erreurs PostgREST (`code: 42501`) **sans lever d'exception**, pour que l'essai reste journalisé (écart (a) de D-152 corrigé pour les codes).
- Réponse : `{ "service": { en_service, session_id, collecte_autorisee, driver_id, chauffeur_nom, vehicle_id, immatriculation, poste_libelle, note_information_signee, ouvert_le, fin_prevue_le, trip_id, serveur_le } }`. `appareil_fermer_service()` et `appareil_etat_service()` renvoient le même objet ; `appareil_chauffeurs_affectes()` liste `driver_id`, `nom`.
- Codes chauffeur (`chauffeurs_codes`) : `definir_code_chauffeur(p_driver, p_code)` et `reinitialiser_code_chauffeur(p_driver, p_motif)`, droit d'écriture `drivers` et périmètre du site ; 6 chiffres, ni suite ni chiffres identiques ; seul le hachage bcrypt est conservé (`code_hash` illisible, `code_defini` dérivé) ; écran Chauffeurs > fiche > onglet « Code tablette » (saisie masquée, jamais réaffichée).
- Journal append-only `services_gps_journal` : `code_defini`, `code_reinitialise`, `essai_echoue`, `blocage`, `service_ouvert`, `service_refuse`, `service_ferme`. Le code n'est jamais journalisé.

## 6. Conservation (D-151)

`gps_purger_positions(p_avant)` (service seulement) : positions dont l'heure de capture (sinon de réception) précède `now() - gps_conservation_mois` (12) ; agrégats journaliers par camion recalculés puis conservés dans `positions_gps_agregats` (nombre de positions, positions qualifiées, distance entre positions qualifiées consécutives, première et dernière capture) ; suppression ; journal `positions_gps_purges`. Refus d'une limite postérieure à `now() - 1 jour`.

pg_cron (1.6.4) est disponible mais **non activé** : son activation modifie la pile partagée. Tâche documentée, à ajouter sur le VPS après le déploiement du lot, une fois par jour :

```bash
docker exec sigtb-db psql -U supabase_admin -d postgres -X -c "SELECT public.gps_purger_positions();"
```

(conteneur `sigtb-db`, comme les scripts de `deploy/vps/` ; sortie dans le journal de la sauvegarde). Tant qu'aucune position réelle n'existe, la purge n'a aucun effet.

## 7. Lecture

- `v_dernieres_positions` (security_invoker) : une ligne par camion ; dernière position qualifiée (capture la plus récente), sinon la dernière reçue ; `age_s` sur l'heure de **capture** ; `fraicheur` `recente` (≤ `gps_fraicheur_recente_secondes`, 120), `ancienne`, `hors_ligne` (> `gps_fraicheur_hors_ligne_secondes`, 900, ou capture inconnue) ; `est_actuelle` ; `etat_gps` (CDC 7.1) `mouvement` (vitesse ≥ `gps_arret_kmh`, 3), `arret`, `ancienne`, `non_qualifiee` (qualité ou vitesse inconnue), `anomalie` (dernière position reçue aberrante) ; qualité et motifs, source, appareil (identifiant, statut, dernière communication, batterie), chauffeur, service, poste, rotation en cours.
- Droits : `positions_lisibles()` = administrateur, ou rôle `director` ou `operations_manager` avec le droit de module `gps_tracking` (un retrait par droit utilisateur prévaut) ; plus `vehicule_permis` (site). Les autres rôles ayant `gps_tracking` (fleet_manager, logistician, contract_manager) ne voient pas les positions (D-151).
- `gps_parametres()` : seuils, cadence de rafraîchissement (`gps_rafraichissement_secondes`, 30), URL des tuiles et couleurs configurées.

## 8. Carte commune

- `src/components/Carte/CarteCommune.tsx` (Leaflet et react-leaflet déjà présents, aucune dépendance ajoutée) ; `src/components/Carte/carte.ts` (types, couleurs, formats).
- Icône de camion (SVG) orientée par le cap ; sans cap, aucune flèche et aucune rotation (jamais un cap à 0 inventé).
- Couleurs du CDC 7.1 par défaut (vert mouvement, orange arrêt, gris ancienne ou hors ligne, violet non qualifiée, rouge anomalie, bleu sélection), remplacées par le réglage `carte_couleurs` (`{"value": {"mouvement": "#rrggbb", ...}}`, validé).
- Fond de carte : `VITE_CARTE_TUILES_URL` (build), sinon réglage `carte_tuiles_url` (https avec `{z}`, `{x}`, `{y}`), sinon OSM public (source actuelle). Des tuiles auto-hébergées se branchent sans changement de code.
- Écran « Suivi GPS » réécrit (`src/components/Tracking/GPSTrackingView.tsx`) : carte, filtres par état GPS, liste avec âge, fiche contextuelle CDC 7.2 (immatriculation, chauffeur, shift, site, rotation, vitesse, cap, précision, heures de capture et de réception, qualité, source, état du terminal, état opérationnel ; liens fiche camion, voyage, historique, incidents, maintenance) ; « Sans données » quand rien n'est reçu ; « Dernière position connue, pas une position actuelle » au-delà du seuil ; relecture périodique (Realtime retiré, A11). `LiveMapView` et `VehicleDetailModal` ne sont plus utilisés par cet écran (non repris, conservés pour les lots 6 et 7).

## 9. Écarts et limites

1. Contrat 4 : RPC au lieu de la route Edge `sigtb-terrain/v1/positions` ; lot de 500 (mandat) au lieu de 200 ; table `positions_gps` au lieu de `positions_brutes` ; fonction `gps_recevoir` au lieu de `recevoir_positions`.
2. Refus d'essai de code en HTTP 403 sans exception (journalisation) ; les autres refus du contrat 3.7 sont des exceptions (`42501`, `P0001`).
3. Affectation chauffeur-camion lue dans l'équipe d'un poste ouvert (`postes_equipe`, chauffeur et camion sur la même ligne) ; la règle « shift à venir du jour » n'est pas couverte.
4. Boîtier : `iot_devices.vehicle_id` écrit sans association historisée n'est pas reconnu (D-152 écart c) ; seule `appareils_associations` fait foi.
5. Purge non planifiée tant que la tâche du VPS n'est pas posée ; pg_cron non activé.
6. Pas de revue indépendante (D-085) ; E2E non relancés (D-093) ; aucun matériel réel.

## 10. Lots 6 et 7 : socle (D-158)

Statut : développé et testé (pgTAP `82_flotte_georeperage`, 40 assertions ; `81_positions_gps` toujours vert), non fusionné, non déployé. Migration unique `supabase/migrations/20261203100000_flotte_georeperage.sql`, additive et idempotente (rejouée deux fois). **PostGIS est requis** : la migration s'arrête avec un message explicite s'il manque (le repli de la section 1 ne couvrait que la réception des positions).

**Position qualifiée** (`gps_position_qualifiee`) : qualité `bonne` ou `ancienne` (transmise en différé, heure de capture fiable). `imprecise`, `aberrante` et `non_qualifiee` n'entrent dans aucun calcul d'état, de trajet ni d'événement ; elles restent lisibles (anomalies).

Réglages ajoutés (entiers `gps_*`, déjà validés par `valider_reglage`, exposés par `gps_parametres()` et dans Paramètres > Réglages serveur) :

| Réglage | Défaut | Usage |
|---|---|---|
| `gps_immobilisation_prolongee_minutes` | 30 | Immobilisation prolongée (états) |
| `gps_rayon_arret_m` | 50 | Déplacement en deçà = pas de mouvement (états) |
| `gps_trajet_coupure_minutes` | 10 | Écart qui coupe un trajet en segments |
| `gps_arret_minimum_minutes` | 3 | Durée minimale d'un arrêt |
| `gps_trajet_periode_max_jours` | 7 | Période maximale d'une requête de trajet |
| `gps_hysteresis_positions` | 2 | Positions consécutives qui confirment une entrée ou une sortie |
| `gps_hysteresis_m` | 20 | Marge hors zone en deçà de laquelle une sortie n'est pas observée |

## 11. États de flotte (CDC 5.3)

Vue `v_etats_flotte` (security_invoker, une ligne par camion non vendu) : quatre dimensions **distinctes**.

| Dimension | Valeurs | Règle |
|---|---|---|
| Déplacement | `mouvement`, `arret`, `immobilisation_prolongee`, `inconnu` | Dernière position qualifiée ; `inconnu` si absente, plus vieille que `gps_fraicheur_hors_ligne_secondes` ou sans vitesse ni position précédente ; mouvement si vitesse ≥ `gps_arret_kmh` (sinon vitesse moyenne depuis la position qualifiée précédente) ; immobile depuis le dernier mouvement (vitesse ≥ seuil ou écart > `gps_rayon_arret_m`, fenêtre de 24 h) au-delà de `gps_immobilisation_prolongee_minutes` = immobilisation prolongée |
| GPS et communication | `actif`, `imprecis`, `ancien`, `indisponible`, `hors_ligne` | `hors_ligne` : aucune réception ni communication du terminal associé depuis le seuil hors ligne ; `indisponible` : terminal communiquant sans position qualifiée récente ; `imprecis` : dernière position reçue imprécise ; `ancien` : au-delà du seuil récent ; sinon `actif` |
| État opérationnel | `immobilise`, `indisponible`, `en_voyage`, `en_poste`, `disponible` | Immobilisation ouverte, statut de flotte (maintenance, immobilisé), voyage actif, équipe d'un poste ouvert : **jamais déduit du GPS** |
| Écart | `immobilise_en_mouvement`, `voyage_immobile`, `mouvement_hors_service` | Confrontation des deux premières dimensions, signalée sans rien modifier |

Sans droit de lecture des positions (D-151), les dimensions GPS valent `inconnu` / `hors_ligne` ou `indisponible` et `positions_visibles = false` ; l'écran le dit.

## 12. Trajets

- `trajet_positions(p_vehicle, p_debut, p_fin)` : positions qualifiées de la période dans l'ordre de capture, numéro de `segment` (nouveau segment après un écart > `gps_trajet_coupure_minutes` : un trou n'est **jamais** comblé) et numéro d'`arret` (positions immobiles consécutives couvrant au moins `gps_arret_minimum_minutes`). Période ≤ `gps_trajet_periode_max_jours`, sinon `22023`.
- `trajets_camion(...)` : par segment, début, fin, durée, nombre de positions, `distance_estimee_m` (longueur géodésique PostGIS de la ligne des positions qualifiées), `nature_distance = 'estimee_gps_non_facturable'` (D-033, D-150 : jamais une base de facturation), vitesse maximale fournie, arrêts, trace GeoJSON.
- `arrets_camion(...)` : début, fin, durée observés, coordonnées de la **première** position immobile (aucune moyenne).
- SECURITY INVOKER : la RLS D-151 de `positions_gps` s'applique (réponse vide pour un rôle non autorisé).

## 13. Référentiel géographique unique

- `infrastructures_site` (D-047) devient l'unique référentiel : ouvrages existants (point de chargement, dépôt de réception, pont-bascule, station carburant, atelier, zone de sécurité) ; **zones** `zone_attente`, `depot_engins`, `zone_interdite`, `zone_temporaire` (fin de validité obligatoire), `perimetre_site`, `poste_controle` (polygone obligatoire) ; **voies** `route`, `troncon` (ligne, ou polygone de corridor). Colonnes ajoutées : `geom extensions.geometry(Geometry, 4326)` (valide, index GiST), `statut` (`en_service`, `suspendue`, `archivee` ; `actif` = non archivé), `valide_du`, `valide_au`, `alerte_entree`, `alerte_sortie`, `presence_max_minutes`, `vitesse_max_kmh`, `couleur`, `description`, `modifie_par`, `modifie_le`, `geofence_zone_id`, `reprise`. Le site devient facultatif pour une zone ou une voie (lecture par les seuls profils globaux, règle `site_permis`).
- Écriture par `enregistrer_zone_site(p_id, p_site, p_type, p_code, p_libelle, p_geometrie GeoJSON, p_details, p_motif)` et `changer_statut_zone_site(p_id, p_statut, p_motif)` seulement : droit d'écriture `settings` ou `trips` (exploitation) ou administrateur, et `site_permis`. Site, type et code immuables ; modification et changement de statut motivés ; archivage définitif ; jamais de suppression. Une géométrie modifiée réinitialise le suivi des événements de la zone. Les politiques et privilèges d'écriture directe sont retirés.
- Historique append-only `infrastructures_site_versions` (état complet après chaque écriture, géométrie GeoJSON, motif, auteur).
- Lecture : `v_zones_site` (catégorie, géométrie GeoJSON, surface ou longueur géodésique, `en_vigueur`).
- **Reprise** de `geofence_zones` par `geo_reprendre_geofence_zones()` (service, rejouable) : cercle → polygone géodésique de 32 sommets ; polygone `[lat, lng]` ou `{lat, lng}` → polygone fermé ; type : loading → point_chargement, depot → depot_engins, parking → zone_attente, maintenance → atelier, restricted → zone_interdite, route → route, customs → poste_controle, mine → perimetre_site ; `is_active = false` → `suspendue` ; alertes, durée, vitesse, couleur reprises ; **ligne d'origine complète dans `reprise`** ; version `reprise`. Géométrie absente ou invalide : écartée, comptée, laissée dans `geofence_zones`. `geofence_zones`, `geofence_violations`, `geofence_alerts`, `geofence_zone_assignments`, `geofences` : commentées « Non reprise (D-158) », écritures retirées aux comptes, aucune suppression.
- Les cinq écritures directes de l'ancien écran Géorepérage et les deux de l'écran Infrastructures sont supprimées.

## 14. Événements géographiques

- Table `evenements_geographiques` (immuable) : camion, zone, `type` (`entree`, `sortie`), `survenu_le` = **heure de capture** de la première position confirmante, coordonnées de cette position, chauffeur, `entree_le` et `duree_presence_s` pour une sortie (NULL si l'entrée n'a pas été observée), `incertitude_s` (écart avec la position qualifiée précédente : le franchissement a eu lieu dans cet intervalle), `positions_confirmation`. Unicité (camion, zone, type, heure) : aucun doublon.
- Calcul **côté serveur** par `calculer_evenements_geographiques(p_vehicules)` : zones polygonales en service et valides à l'heure de capture ; observation dedans (`st_covers`), dehors (au-delà de `gps_hysteresis_m`), neutre dans la marge ; un changement n'est confirmé qu'après `gps_hysteresis_positions` observations consécutives ; le premier état d'un couple camion-zone n'émet rien. État incrémental dans `geo_curseurs`. Déclencheur d'instruction `geo_apres_positions` après chaque insertion dans `positions_gps` (un échec n'empêche pas la réception : avertissement, reprise au calcul suivant) ; recalcul à la demande `actualiser_evenements_geographiques()` (lecteurs des positions, écriture du référentiel, administrateur).
- Lecture : `v_evenements_geographiques` (zone, camion, chauffeur, `sous_alerte`, `trip_id` du voyage dont la fenêtre physique couvre l'heure, `nature = 'indice_gps'`), `v_presences_zones` (dernière transition = entrée), `v_voyage_fenetres` (du premier état après l'affectation au premier état terminal, `trip_events`). RLS : mêmes lecteurs que les positions (D-151).
- **Le GPS ne prouve jamais un chargement ni un déchargement** (CDC 10) : ces événements sont affichés comme indices dans l'onglet « Indices GPS » du voyage, jamais utilisés comme transition.
- **Alertes** par le registre D-068 : règles `geo_entree_zone` (critique) et `geo_sortie_zone` (avertissement) ajoutées au catalogue (`alerte_geo_*_active`, actives par défaut) ; une alerte n'est candidate que si la zone le demande (`alerte_entree`, vrai par défaut pour une zone interdite ; `alerte_sortie` pour une zone sensible) ; module `gps_tracking`, objet `evenement_geo` ; `alerte_objet_permis` borne sa lecture aux lecteurs des positions (D-151). L'alerte reste jusqu'à sa résolution motivée.

## 15. Écrans

- **Intelligence flotte** (`FleetIntelligenceView`) : synthèse des quatre dimensions, anomalies (sans position récente, terminaux hors ligne, positions aberrantes des 24 h, écarts), carte commune des dernières positions qualifiées, tableau par camion avec âge de la capture et terminal.
- **Historique des trajets** (`RouteHistoryView`) : camion et période, segments colorés sur la carte commune, arrêts, curseur temporel de relecture, distance « estimée GPS, non facturable », export CSV des positions.
- **Géorepérage** (`GeofencingView`) : carte commune avec la couche des zones et voies (`CoucheZones`), saisie par liste de coordonnées « latitude, longitude » ou import GeoJSON (aucun plugin de dessin ajouté ; une géométrie importée multi-parties est conservée telle quelle tant que le texte n'est pas modifié), aperçu, statut, présences en cours, événements filtrables (zone, type, camion, période), recalcul.
- **Sites > Infrastructures** : liste unique (ouvrages, zones, voies) avec forme, carte des zones et routes, écriture par les fonctions serveur.
- Carte commune : props `children` (couches) et `cadrage` / `centre` ; Suivi GPS inchangé.

## 16. Écarts et limites (D-158)

1. Une position reçue **après** le traitement de sa période (heure de capture antérieure au curseur du couple camion-zone) n'est pas rejouée ; un recalcul complet d'une zone passe par la modification de sa géométrie (réinitialisation) ou une opération de service.
2. Les voies (lignes) n'ont pas d'événements ; la durée de présence de référence (`presence_max_minutes`) et la vitesse maximale sont conservées sans alerte (à brancher sur besoin nommé).
3. `geofence-monitor` est laissée hors service (réponse 410, jamais déployée).
4. Zone sans site : visible des seuls profils globaux.
5. Écran Géorepérage : édition du premier anneau seulement par saisie de coordonnées (une géométrie multi-parties s'importe en GeoJSON).
6. Pas de revue indépendante (D-085), E2E non relancés (D-093), aucun matériel réel : « testé », jamais « terminé » (A8).
