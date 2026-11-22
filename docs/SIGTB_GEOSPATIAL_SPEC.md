# SIGTB : spécification géospatiale (lot 5, D-156)

Statut : développé et testé (pgTAP `81_positions_gps`, 48 assertions), non fusionné, non déployé. Aucune position réelle tant qu'aucune tablette ni aucun boîtier n'est en service (critère de sortie du lot 3). Migration `supabase/migrations/20261203090000_positions_gps.sql`.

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
