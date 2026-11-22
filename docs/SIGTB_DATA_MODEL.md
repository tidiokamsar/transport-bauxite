# SIGTB : modèle de données cible (CDC directeur)

Date : 2026-11-22 (`date -u`). Base : `origin/main` `65dd61f`. Complète `docs/SIGTB_2.0_DATABASE_MODEL.md` (modèle existant) sans le remplacer. Architecture : `docs/SIGTB_ARCHITECTURE_CIBLE.md`. Constats : `docs/SIGTB_AUDIT_EXISTANT.md`.

Conventions : toute table nouvelle a la RLS active, aucune politique `FOR ALL USING (true)`, aucune écriture directe par `authenticated` (écriture par fonctions `SECURITY DEFINER` avec `SET search_path = ''`), journal append-only quand l'objet change d'état, migration additive et idempotente (`IF NOT EXISTS`). Les noms sont des propositions ; ils seront fixés par la migration du lot qui les crée. Types géographiques : `geometry(..., 4326)` si PostGIS est activé (architecture 6.1), sinon plan B (6.4) avec `jsonb` GeoJSON et colonnes numériques.

## 1. Sources de vérité (CDC-D 3.4)

| Donnée | Module propriétaire | Table de vérité | Écriture | Consommateurs (lecture seule) |
|---|---|---|---|---|
| Camions | Flotte | `vehicles` | Fonctions du module flotte | Dispatch, voyages, localisation, Neemba |
| Chauffeurs | Chauffeurs | `drivers`, habilitations | Fonctions du module chauffeurs | Dispatch (gardes), voyages, Android |
| Tablettes et boîtiers | Administration des appareils | `appareils`, `associations_appareil` (à créer) | `enregistrer_appareil`, `associer_appareil`, `revoquer_appareil` | Localisation, Android |
| Affectations | Dispatch | `trips` (colonnes d'affectation) et `decisions_dispatch` | `decider_affectation` | Voyages, Android |
| Rotations | Voyages et rotations | `trips`, `trip_events` | `creer_voyage`, `avancer_voyage` | Pesée, production, finance, centre des décisions |
| Positions GPS | Service de localisation | `positions_brutes` (à créer) | `recevoir_positions` | Géospatial, cycles, cartes |
| Routes et zones | Sites et infrastructures | `sites`, `infrastructures_site`, `zones_site`, `troncons` | Fonctions du module sites | Géospatial, dispatch, jumeau |
| Objectifs de production | Planification | `objectifs_production`, `objectifs_ventilation` | `definir_objectif`, `ventiler_objectif` | Dispatch, Command Center |
| Tickets CBG | Pesée CBG | `releves_cbg`, `releves_cbg_lignes` (source A), `releves_terrain_kogon` (source B) | `importer_releve_cbg_v2`, `saisir_releve_terrain_kogon` | Rapprochement, production, finance |
| Tares des camions | Flotte | `tare_references` (figée sur `trips.tare_reference_*`) | Proposition puis validation administrateur (D-095) | Pesée, dispatch |
| Interventions | Maintenance et Neemba | `immobilisations`, interventions loueur | Fonctions maintenance | Dispatch (gardes), voyages, finance |
| Contrats et tarifs | Contrats | dossier contractuel, `contrat_tarifs` | Fonctions contrats (avenant journalisé) | Finance, contrôle Neemba |
| Factures et paiements | Finance | factures, encaissements, paiements | Fonctions finance | Reporting |
| Événements et alertes | Centre des décisions | `evenements_operationnels` (à créer), `alerts` | Moteur de règles, déclarations | Tous les modules en lecture |
| Documents originaux | GED | `pieces_jointes`, `documents` | `enregistrer_piece_jointe`, moteur documentaire | Tous |

Règle : un module consommateur lit une vue ou une fonction ; il ne crée jamais de copie (les quatre tables de positions héritées sont gelées, section 5).

## 2. Tables existantes réutilisées ou étendues

| Table | Usage cible | Extension proposée (additive) |
|---|---|---|
| `trips` | Dossier central de la rotation | Aucune colonne GPS ; `distance_mesuree_proposee_km` reste dans `distances_voyage` |
| `trip_events` | Journal des transitions ; `origine` déclaré, détecté, validé déjà présente | Colonne `evenement_id uuid` facultative vers `evenements_operationnels` (lien de la proposition qui a motivé la transition) |
| `distances_voyage` | Distances de référence, déclarée, mesurée, validée | Colonne `source_mesure text` (`saisie`, `gps`), `trajectoire_id uuid` |
| `sites` | Référentiel géographique | `emprise geometry(MultiPolygon,4326)`, `position geography(Point,4326)` générée depuis `latitude`, `longitude` ; index GiST |
| `infrastructures_site` | Points de chargement, dépôts, ponts-bascules, stations, ateliers, zones de sécurité | `geometrie geometry(Geometry,4326)`, `rayon_m numeric`, `capacite_file integer` ; index GiST |
| `fermetures_site` | Fermetures temporaires | `troncon_id uuid` facultatif |
| `alerts` (D-068) | Registre des alertes | `etat text` (information, a_qualifier, anomalie, critique, en_traitement, resolu, cloture), `priorite`, `regle_id`, `evenement_id`, `affectee_a`, `acquittee_par`, `acquittee_le`, `echeance_prise_en_charge`, `niveau_escalade`, `valide_par`, `cloturee_le` |
| `notifications` | Boîte personnelle | `alerte_id uuid`, `cle_anti_doublon text` (unique par utilisateur) |
| `sync_mobile_operations` (D-103) | Journal de synchronisation | `appareil_id uuid`, `capture_le timestamptz`, statut `erreur_temporaire` non archivé ; clé unique `(auteur, client_id)` à la place de la clé primaire globale (AN-07), clé technique `id uuid` |
| `iot_devices` | Boîtiers existants | Reprise dans `appareils` (type `boitier`) ; `api_key` remplacée par une empreinte, colonne vidée après transition |
| `vehicles` | Flotte | `charge_utile_max_t numeric`, `poids_brut_max_t numeric` distincts de `capacity_tonnes` (CDC-D 4.7), sans modifier `capacity_tonnes` |
| `tare_references` | Tare versionnée | `date_effet date` (aujourd'hui déduite de la validation), `piece_id uuid` (justificatif), `source text` |
| `rapprochements_pesee` | Rapprochement | `net_cbg_t`, `net_sigtb_t` (brut CBG - tare figée), `ecart_net_t`, `base_facturable text` (selon la décision A7) |

## 3. Tables à créer

### 3.1 Appareils (lot 2)

| Table | Colonnes principales | Clés et contraintes | Index | RLS |
|---|---|---|---|---|
| `appareils` | `id uuid PK`, `type text` (`tablette`, `boitier`, `telematique`), `libelle`, `fabricant`, `modele`, `numero_serie`, `version_os`, `version_app`, `etat text` (en_attente, actif, suspendu, revoque, refuse), `site_id`, `cree_par`, `cree_le` | `numero_serie` unique par type ; `etat` par fonctions seulement | `(etat)`, `(site_id)` | Lecture : `has_module_view('appareils')` et `site_permis(site_id)` ; aucune écriture directe |
| `appareils_codes_activation` | `id`, `empreinte_code bytea`, `expire_le`, `utilise_le`, `appareil_id`, `cree_par` | Usage unique ; durée courte | `(empreinte_code)` | Administrateur seulement |
| `appareils_jetons` | `id`, `appareil_id`, `empreinte bytea` (SHA-256), `emis_le`, `revoque_le`, `motif_revocation` | Un seul jeton actif par appareil (index unique partiel `WHERE revoque_le IS NULL`) | `(empreinte) WHERE revoque_le IS NULL` | Aucune lecture par `authenticated` (service seulement) |
| `associations_appareil` | `id`, `appareil_id`, `vehicle_id`, `principal boolean`, `debut timestamptz`, `fin timestamptz`, `motif`, `auteur` | Exclusion : `EXCLUDE USING gist (appareil_id WITH =, tstzrange(debut, fin) WITH &&)` et même chose sur `vehicle_id WHERE principal` (extension `btree_gist`, présente dans l'image `17.6.1.106`, constaté le 2026-11-22, à activer) ; à défaut, déclencheur de contrôle | `(vehicle_id, debut)` | Lecture module `appareils` ou `vehicles` |
| `appareils_journal` | `id`, `appareil_id`, `action`, `avant jsonb`, `apres jsonb`, `motif`, `auteur`, `le` | Append-only (déclencheur refusant UPDATE et DELETE) | `(appareil_id, le)` | Lecture module `appareils` |
| `appareils_sante` | `appareil_id`, `recu_le`, `batterie_pct`, `gps_actif`, `reseau`, `file_en_attente`, `version_app`, `derniere_erreur` | Append-only, purge selon conservation | `(appareil_id, recu_le DESC)` | Lecture module `appareils` |

### 3.2 Localisation (lot 5)

| Table | Colonnes principales | Clés et contraintes | Index | RLS |
|---|---|---|---|---|
| `positions_brutes` | `id bigint` (identité), `appareil_id`, `vehicle_id` (résolu à la capture, peut être nul), `capture_le timestamptz NOT NULL`, `recu_le timestamptz NOT NULL DEFAULT now()`, `latitude numeric(9,6)`, `longitude numeric(9,6)`, `geom geography(Point,4326)` générée, `precision_m numeric`, `vitesse_kmh numeric`, `cap_deg numeric`, `altitude_m numeric`, `source text`, `sequence bigint`, `lot_client_id uuid` | Unique `(appareil_id, sequence)` (idempotence) ; latitude et longitude bornées ; jamais modifiée | Partition mensuelle sur `capture_le` (`pg_partman` si activé, sinon partitions créées par fonction) ; `(vehicle_id, capture_le DESC)`, `(appareil_id, capture_le DESC)`, GiST `(geom)` ; BRIN `(capture_le)` | Lecture : module `localisation` et `site_permis` du site du camion ; écriture : `recevoir_positions` seulement |
| `positions_qualification` | `position_id`, `qualite text` (fiable, imprecise, saut, doublon, horloge_suspecte, non_associee), `regle_version`, `calcule_le` | PK `position_id` | `(qualite)` partiel sur `fiable` | Comme `positions_brutes` |
| `dernieres_positions` | `vehicle_id PK`, `position_id`, `capture_le`, `recu_le`, `geom`, `vitesse_kmh`, `cap_deg`, `precision_m`, `appareil_id`, `derniere_communication_le` | Mise à jour par la réception seulement (la seule table « dernier état » du modèle, dérivée et reconstructible) | GiST `(geom)` | Comme `positions_brutes` |
| `trajectoires` | `id`, `vehicle_id`, `trip_id`, `debut`, `fin`, `geom geometry(LineString,4326)`, `distance_km`, `nb_positions`, `calcule_le`, `methode` | Une par rotation et version de calcul ; étiquetée « calculée » | `(trip_id)`, GiST | Lecture module `trips` |

Vue `v_dernieres_positions` (security_invoker) : dernière position, âge, état GPS (architecture 4.3), état de déplacement, état opérationnel (`v_etat_operationnel`), chauffeur et rotation en cours.

### 3.3 Géospatial (lot 7)

| Table | Colonnes principales | Contraintes | Index | RLS |
|---|---|---|---|---|
| `zones_site` | `id`, `site_id`, `type` (attente, chargement, dechargement, stockage, maintenance, carburant, securite, interdite, temporaire, extraction), `libelle`, `geometrie`, `actif`, `valide_du`, `valide_au`, `cree_par` | Versionnée par `valide_du`/`valide_au` ; écriture par fonction journalisée | GiST, `(site_id)` | Lecture module `sites` et `site_permis` |
| `troncons` | `id`, `site_id`, `origine_intersection_id`, `destination_intersection_id`, `geom LineString`, `longueur_m`, `sens` (double, aller, retour), `vitesse_max_kmh`, `restrictions jsonb`, `etat` (praticable, degrade, ferme), `valide_du`, `valide_au` | Longueur positive | GiST | Comme ci-dessus |
| `intersections` | `id`, `site_id`, `geom Point`, `libelle` | - | GiST | Comme ci-dessus |
| `presences_zone` | `id`, `vehicle_id`, `zone_ref` (type et id de zone, infrastructure ou site), `entree_le`, `sortie_le`, `entree_position_id`, `sortie_position_id` | Une présence ouverte par camion et zone (index unique partiel `WHERE sortie_le IS NULL`) | `(vehicle_id, entree_le)` | Lecture module `trips` |
| `sites_journal` | journal append-only des écritures sur sites, infrastructures, zones, tronçons, fermetures | Append-only | `(objet, le)` | Lecture module `sites` |

### 3.4 Événements et états (lot 8)

| Table | Colonnes principales | Contraintes | Index | RLS |
|---|---|---|---|---|
| `evenements_operationnels` | `id`, `type text`, `source text` (gps, geofence, chauffeur, dispatch, maintenance, hse, systeme, telematique), `vehicle_id`, `driver_id`, `trip_id`, `site_id`, `zone_ref`, `capture_le`, `recu_le`, `auteur`, `appareil_id`, `client_id`, `fiabilite text` (observe, declare, calcule), `donnees jsonb` | Append-only ; unique `(appareil_id, client_id)` quand fourni | `(vehicle_id, capture_le DESC)`, `(trip_id)`, `(type, capture_le)` | Lecture selon le module du type et `site_permis` |
| `etats_ressources` | `id`, `ressource_type` (camion, chargeuse, appareil), `ressource_id`, `dimension` (deplacement, gps), `valeur`, `depuis`, `jusqu_a`, `evenement_id` | Un état ouvert par ressource et dimension (index unique partiel) | `(ressource_id, dimension, depuis DESC)` | Lecture module `vehicles` |

La dimension opérationnelle n'est pas stockée : vue `v_etat_operationnel` sur `trips.etat`, `immobilisations`, `vehicles.status`, `postes`. La dimension alerte est `alerts.etat`.

### 3.5 Règles et notifications (lot 9)

| Table | Colonnes principales | Contraintes | RLS |
|---|---|---|---|
| `regles_alertes` | `id`, `code`, `version`, `nom`, `type`, `source`, `conditions jsonb`, `seuils jsonb`, `duree_min interval`, `perimetre jsonb` (sites, types d'engin), `priorite`, `destinataires jsonb` (rôles, modules), `delai_prise_en_charge interval`, `escalade jsonb`, `cloture jsonb`, `actif`, `cree_par`, `motif` | Unique `(code, version)` ; inactive tant que les seuils requis sont nuls ; append-only par version | Lecture module `alerts` ; écriture administrateur par fonction |
| `alerts_journal` | `id`, `alerte_id`, `etat_avant`, `etat_apres`, `auteur`, `motif`, `le` | Append-only | Lecture module `alerts` |
| `notifications_envois` | `id`, `notification_id`, `canal` (app, android, email, sms), `etat` (a_envoyer, envoye, echec, accuse), `tentatives`, `dernier_essai_le`, `accuse_le`, `erreur` | Unique `(notification_id, canal)` | Service seulement ; lecture administrateur |

Les 9 règles codées de `catalogue_regles_alertes()` (D-068) deviennent les premières lignes de `regles_alertes` (version 1), sans changer leur comportement.

### 3.6 Dispatch (lots 13 à 17)

| Table | Colonnes principales | RLS |
|---|---|---|
| `recommandations_dispatch` | `id`, `poste_id`, `trip_id`, `calcule_le`, `version_moteur`, `candidats jsonb` (camion, chauffeur, chargeuse, score, critères favorables et défavorables, contraintes vérifiées), `decision_id` (lien vers `decisions_dispatch`), `suivie boolean` | Lecture module `dispatch` |
| `dispatch_automatisation` | `id`, `site_id`, `shift_id`, `type_affectation`, `actif boolean`, `active_par`, `active_le`, `desactive_le`, `motif` | Écriture administrateur et director par fonction ; journal |

### 3.7 Données personnelles (A9)

`parametres_conservation` : `objet` (positions_brutes, appareils_sante, evenements_operationnels), `duree interval`, `decide_par`, `decide_le`, `motif`. La purge (`purger_donnees_localisation()`) supprime les partitions échues de `positions_brutes`, journalise le nombre de lignes et la période, et n'est activée qu'après décision du propriétaire. `acces_historique_localisation` journalise chaque lecture d'historique d'un camion au-delà de la journée courante.

## 4. Index et volumétrie

Hypothèse de dimensionnement à confirmer par le relevé du parc : N camions x une position toutes les 10 s en mouvement sur un shift de 12 h, soit au plus 4 320 positions par camion et par shift. À 50 camions et deux shifts, de l'ordre de 430 000 lignes par jour au maximum, d'où le partitionnement mensuel, l'index BRIN sur `capture_le` et le maintien de `dernieres_positions` pour ne jamais parcourir l'historique en supervision. Ces nombres sont un ordre de grandeur de conception, pas une donnée d'exploitation.

## 5. Tables héritées gelées puis archivées

`iot_gps_readings`, `vehicle_tracking`, `trip_waypoints`, `trip_route_tracking`, `geofence_zones`, `geofence_violations`, `geofence_alerts`, `geofences`, `iot_fuel_readings`, `iot_tire_readings`, `iot_weight_readings`, `smart_notifications`, `alert_notifications` : retrait des écritures, migration éventuelle des lignes vers les tables cibles (aucune ligne de position à ce jour selon l'audit), puis déplacement dans le schéma d'archive (D-069 point 4, réversible). Aucune suppression.

## 6. Démonstration et données de test

Les positions de test sont étiquetées : `source = 'simulation'` et appareil de type `simulation`, jamais affichés hors d'un mode d'essai ; identifiants `dec0de00-` pour le jeu D-084. Une position simulée n'entre jamais dans `dernieres_positions` de la production.
