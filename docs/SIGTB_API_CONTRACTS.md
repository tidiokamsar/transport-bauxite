# SIGTB : contrats d'API (Android et intégrations)

Date : 2026-11-22 (`date -u`). Base : `origin/main` `65dd61f`. Architecture : `docs/SIGTB_ARCHITECTURE_CIBLE.md` ; tables : `docs/SIGTB_DATA_MODEL.md`. Statut : **contrats cibles**, rien n'est codé ; chaque contrat est implémenté par le lot indiqué, avec ses tests pgTAP et, pour les fonctions Edge, un test d'appel.

## 1. Principes

1. **Deux portes seulement.** PostgREST pour les RPC et les vues (`/rest/v1/rpc/<fonction>`, `/rest/v1/<vue>`), session GoTrue de l'utilisateur. Edge Functions pour ce qui exige une authentification d'appareil ou un adaptateur de source (`/functions/v1/<fonction>`). Aucune écriture directe sur une table.
2. **Exposition par Caddy.** Le Caddy partagé n'expose que les chemins listés (`deploy/vps/sigtb.caddy` l. 17, 31 et 44 : `/auth/v1/*`, `/rest/v1/*`, `/storage/v1/object/*`, `/functions/v1/iot-ingestion*`, `/functions/v1/admin-utilisateurs`). Chaque nouvelle fonction Edge exige d'ajouter son chemin, avec la procédure du serveur partagé (copie de la configuration, test de syntaxe, rechargement, vérification des autres sites, retour arrière : D-069 point 2). Taille maximale du corps : 1 Mo (même fichier, l. 47) ; les lots de positions sont dimensionnés en conséquence.
3. **Versionnement.** Fonctions Edge : chemin versionné `/functions/v1/sigtb-terrain/v1/...` ; une version incompatible crée `/v2/...`, la précédente reste servie jusqu'à la mise à jour de toutes les tablettes inventoriées (`appareils.version_app`). RPC : une signature n'est jamais modifiée de façon incompatible ; une nouvelle signature porte un suffixe `_v2` (précédent : `importer_releve_cbg_v2`, D-081). L'application envoie `X-SIGTB-App-Version` ; le serveur peut répondre `426` avec la version minimale.
4. **Heures.** Toutes les heures sont en ISO 8601 avec fuseau (`2026-11-22T07:37:00Z`). `capture_le` vient du terminal, `recu_le` du serveur ; le serveur ne remplace jamais l'une par l'autre.
5. **Idempotence.** Toute écriture terrain porte un `client_id` (UUID v4 du terminal) ; les positions portent une `sequence` croissante par appareil.
6. **Erreurs.** Corps JSON `{ "code": "...", "message": "...", "details": {...} }`, message en français, sans donnée d'un autre périmètre.

## 2. En-têtes

| En-tête | Usage | Obligatoire |
|---|---|---|
| `Authorization: Bearer <jwt>` | Session GoTrue (chauffeur, chef de poste, administrateur) | RPC ; Edge pour les déclarations |
| `apikey: <clé publique anon>` | Clé publique de la pile (déjà utilisée par la PWA) | RPC |
| `X-SIGTB-Appareil: <appareil_id>` | Identifiant de l'appareil | Edge terrain |
| `X-SIGTB-Jeton: <jeton opaque>` | Jeton d'appareil (comparé à son empreinte SHA-256) | Edge terrain |
| `X-SIGTB-App-Version: <semver>` | Version de l'application | Edge terrain |
| `X-Device-Id`, `X-Api-Key` | Boîtiers existants (`iot-ingestion`), conservés pendant la transition (AN-02) | Route boîtier |

Le jeton d'appareil n'est jamais placé dans l'URL.

## 3. Enregistrement et gestion des appareils (lot 2)

### 3.1 Créer un code d'activation (administrateur, RPC)

`POST /rest/v1/rpc/creer_code_activation_appareil`

```json
{ "p_type": "tablette", "p_site_id": "uuid", "p_libelle": "Tablette camion", "p_validite_minutes": 30 }
```

Réponse `200` : `{ "code": "8 caractères lisibles", "expire_le": "..." }`. Le code n'est montré qu'une fois ; seule son empreinte est conservée. Droit : administrateur (`is_admin()`), journalisé.

### 3.2 Activer l'appareil (tablette, Edge)

`POST /functions/v1/sigtb-terrain/v1/appareils/activer` (sans jeton, avec le code)

```json
{ "code": "XXXX-XXXX", "fabricant": "...", "modele": "...", "numero_serie": "...", "version_os": "Android 13", "version_app": "1.0.0" }
```

Réponse `201` : `{ "appareil_id": "uuid", "jeton": "opaque, 43 caractères base64url", "etat": "en_attente" }`. Le jeton est stocké dans Android Keystore. Erreurs : `400 code_invalide`, `410 code_expire`, `409 code_deja_utilise`. Limitation de débit par adresse.

### 3.3 Valider, associer, suspendre, révoquer (administrateur, RPC)

| Fonction | Paramètres | Effet | Erreurs |
|---|---|---|---|
| `valider_appareil` | `p_appareil`, `p_motif` | `en_attente` vers `actif` | `22023` état incompatible |
| `associer_appareil` | `p_appareil`, `p_vehicle`, `p_debut`, `p_principal`, `p_motif` | Clôt l'association en cours de l'appareil et ouvre la nouvelle ; refuse si le camion a déjà un appareil principal actif | `23P01` chevauchement (exclusion), `42501` hors périmètre |
| `dissocier_appareil` | `p_appareil`, `p_fin`, `p_motif` | Clôt l'association | - |
| `suspendre_appareil`, `reactiver_appareil` | `p_appareil`, `p_motif` | Bascule `actif` et `suspendu` | - |
| `revoquer_appareil` | `p_appareil`, `p_motif` | Révoque le jeton et l'appareil, définitif | - |
| `renouveler_jeton_appareil` | `p_appareil` | Émet un nouveau jeton (renvoyé une seule fois), révoque l'ancien | - |

Toutes : motif obligatoire, journal `appareils_journal`, droit `appareils` en écriture.

### 3.4 Configuration de l'appareil (Edge)

`GET /functions/v1/sigtb-terrain/v1/appareils/configuration`

Réponse : `{ "appareil_id", "etat", "vehicle_id", "immatriculation", "frequences": { "mouvement_s": 10, "lent_s": 15, "arret_s": 60, "immobilisation_s": 240 }, "lot_max": 200, "version_min": "1.0.0", "serveur_le": "..." }`. Les fréquences viennent des réglages serveur ; les valeurs affichées ici sont les valeurs initiales du CDC-D 6.3, paramétrables. `serveur_le` permet au terminal de mesurer la dérive de son horloge.

### 3.5 Santé de l'appareil (Edge)

`POST /functions/v1/sigtb-terrain/v1/appareils/sante`

```json
{ "capture_le": "...", "batterie_pct": 64, "gps_actif": true, "reseau": "4g", "file_en_attente": 12, "version_app": "1.0.0", "derniere_erreur": null }
```

Réponse `204`. Alimente `appareils_sante` et la dernière communication.

## 4. Envoi des positions par lot (lot 5)

`POST /functions/v1/sigtb-terrain/v1/positions`

```json
{
  "lot_client_id": "uuid",
  "positions": [
    { "sequence": 10452, "capture_le": "2026-11-22T07:36:50Z", "latitude": 8.123456, "longitude": -8.654321,
      "precision_m": 6.5, "vitesse_kmh": 32.4, "cap_deg": 118, "altitude_m": 512, "source": "tablette" }
  ]
}
```

Contrôles : jeton actif, appareil `actif`, 1 à 200 positions, latitude dans [-90, 90], longitude dans [-180, 180], `capture_le` présent. La fonction Edge appelle `recevoir_positions(p_appareil, p_lot)` (service seulement), qui insère dans `positions_brutes`, ignore les séquences déjà reçues, résout le camion associé à `capture_le` et lance la qualification.

Réponse `200` (accusé) :

```json
{ "lot_client_id": "uuid", "acceptees": 198, "deja_recues": 2, "rejetees": [ { "sequence": 10460, "code": "coordonnees_invalides" } ],
  "derniere_sequence_acceptee": 10651, "recu_le": "2026-11-22T07:37:01Z" }
```

Le terminal ne purge sa file que jusqu'à `derniere_sequence_acceptee`, et seulement après cette réponse. Une position rejetée est conservée localement avec son motif pour diagnostic, jamais renvoyée corrigée en silence. Erreurs du lot entier : `401` jeton absent ou invalide, `403 appareil_inactif`, `413 lot_trop_grand`, `426 version_trop_ancienne`, `503` indisponibilité (le terminal réessaie avec attente croissante).

Route boîtier de transition : `POST /functions/v1/iot-ingestion/gps` (existant, corps `{ latitude, longitude, speed, heading, odometer }`) devient un adaptateur qui appelle `recevoir_positions` avec `capture_le` facultatif ajouté au corps ; sans `capture_le`, la position est qualifiée `horloge_suspecte` (heure de capture inconnue), jamais datée de la réception comme si c'était la capture.

## 5. Connexion du chauffeur (lot 3)

Connexion GoTrue standard (`POST /auth/v1/token?grant_type=password`), session rafraîchie par `refresh_token`. Puis :

`POST /rest/v1/rpc/ouvrir_session_terrain` `{ "p_appareil": "uuid" }`

Contrôles : profil actif rôle `driver` lié à `drivers.profile_id`, appareil actif et associé à un camion. Réponse : `{ "session_terrain_id", "vehicle_id", "driver_id", "poste_id", "affectation_en_cours": {...} | null }`. Une session terrain est fermée par `fermer_session_terrain` ou à l'ouverture d'une autre sur le même appareil (journalisée).

## 6. Affectations reçues (lot 8, puis 13)

`GET /rest/v1/v_mes_affectations` (security_invoker, filtre `driver_id` du profil) : voyage, état, camion, chargeuse, point de chargement (avec géométrie), destination, objectif du poste, consignes, `version` du voyage.

Accusé de lecture : `POST /rest/v1/rpc/accuser_affectation` `{ "p_trip": "uuid", "p_client_id": "uuid", "p_lu_le": "..." }`. Journalisé dans `evenements_operationnels` (type `affectation_lue`, source `chauffeur`). L'accusé n'accepte ni ne refuse l'affectation : la décision reste au dispatch (`decider_affectation`).

## 7. Déclarations terrain et étapes de rotation (lots 4 et 8)

Toutes les écritures terrain passent par la porte de synchronisation, en ligne comme hors ligne :

`POST /rest/v1/rpc/synchroniser_saisies_mobile` (D-103, reprise au lot 4 par D-154 ; **implémenté**, migration `20261202100000_synchro_hors_ligne.sql`). Spécification complète : `docs/SIGTB_OFFLINE_SYNC_SPEC.md`.

```json
{ "p_operations": [
  { "client_id": "uuid", "fonction": "saisir_ligne_rotation", "capture_le": "2026-11-22T07:37:00Z",
    "args": { "p_fiche_id": "uuid", "p_rang": 1, "p_ligne": { "trip_id": "uuid", "km_depart": 1000 } } }
] }
```

`args` porte les arguments nommés de la fonction serveur (`p_...`) ; le format D-103 `fiche_id` + `params` reste accepté. Idempotence par (émetteur, `client_id`), l'émetteur étant l'appareil authentifié (`sync_appareil_authentifie()`, raccordée par le lot 2) ou, à défaut, l'auteur. Chaque ligne s'exécute dans sa sous-transaction.

Liste blanche unique pour la PWA et Android (AN-08) : table `sync_operations_autorisees`, lisible par tout compte connecté, écrite par migration.

| Fonction | Règle de conflit | État |
|---|---|---|
| `saisir_ligne_rotation`, `saisir_pointage_fiche`, `saisir_ligne_carburant` | arbitrage | Ouvertes (D-103) |
| `saisir_ligne_fiche` (fiches métier, déclarations terrain) | arbitrage | Ouverte (D-105) |
| `enregistrer_brouillon_fiche` | serveur_gagne | Ouverte (D-154) |
| `saisir_releve_terrain_kogon` | arbitrage | Ouverte (D-154) |
| `avancer_voyage` | À fixer au lot 8 | Cible : étape déclarée (`trip_events.origine = 'declare'`, `survenu_le = capture_le`), contrôle de version |
| `declarer_evenement_terrain` | À fixer au lot 8 | Cible : écrit `evenements_operationnels` (source `chauffeur`) ; propose `declarer_immobilisation` ou `declarer_incident`, jamais de création sans validation par une autre personne (D-138) |
| `declarer_pause`, `declarer_arrivee` | À fixer au lot 8 | Cible : événements `pause_debut`, `pause_fin`, `arrivee_declaree` |

Accusé par opération (`accuse`, répété dans `statut`) :

| Accusé | Sens | Action du terminal |
|---|---|---|
| `accepte` | Exécutée et archivée | Retirer de la file |
| `deja_recu` | Déjà reçue du même émetteur ; `statut_origine`, `resultat` et `motif` d'origine renvoyés | Appliquer le statut d'origine |
| `refuse` | Paramètre invalide ou inconnu, droit, fonction hors liste, `client_id_conflit` (identifiant d'un autre émetteur), conflit sous règle `serveur_gagne` | Afficher le motif ; corriger = nouveau `client_id` |
| `refuse` + `reessayable: true` | Erreur technique passagère, non archivée | Renvoyer plus tard avec le même `client_id` |
| `a_arbitrer` | Conflit sous règle `arbitrage` (codes de la liste blanche : 22023, 23505, 23503, 23P01, 40001) | Afficher ; une personne décide ; corriger = nouveau `client_id` |

Le refus de droit ou de périmètre (`42501`) n'est plus un arbitrage (D-154). Les statuts `ok`, `rejouee`, `erreur_definitive`, `erreur_temporaire` de la version cible précédente sont remplacés par ce tableau.

## 8. Photos et justificatifs (lot 8)

Réutilise D-083 : `enregistrer_piece_jointe(module, objet, nom, type, taille, empreinte)` renvoie l'identifiant et le chemin ; téléversement dans le bucket privé `pieces` par `/storage/v1/object/pieces/<chemin>` (chemin déjà exposé : `@stockage path /storage/v1/object/*`, `deploy/vps/sigtb.caddy` l. 31 ; S3 et téléversement reprenable refusés, l. 27) ; `confirmer_piece_jointe` après téléversement. Hors ligne : la photo est conservée dans Room avec son empreinte SHA-256 ; la déclaration référence la pièce par son `client_id`, résolu au moment de la synchronisation. Une déclaration n'est pas « synchronisée » tant que ses pièces ne sont pas confirmées.

## 9. Notifications vers le terminal (lot 9)

- Lecture : `GET /rest/v1/notifications?lu=is.false` (existant, lecture personnelle).
- Accusé : `POST /rest/v1/rpc/accuser_notification` `{ "p_notification": "uuid", "p_le": "..." }` (alimente `notifications_envois.accuse_le`).
- Poussée : si Firebase Cloud Messaging est retenu (intégration externe, décision du propriétaire), le serveur envoie un message sans contenu sensible (`{ "type": "notification", "id": "uuid" }`) et le terminal relit la notification par l'API ; enregistrement du jeton FCM par `enregistrer_jeton_push(p_appareil, p_jeton)`. Sans FCM : interrogation au premier plan.

## 10. Lectures pour la PWA et les intégrations

| Ressource | Contenu | Lot |
|---|---|---|
| `v_dernieres_positions` | Dernière position par camion, âge, états GPS et déplacement, état opérationnel, rotation | 5 |
| `trajectoire_rotation(p_trip)` | Trajectoire fiable, distance calculée étiquetée, trous de collecte | 6 |
| `v_presences_zone` | Entrées et sorties de zones | 7 |
| `v_evenements_operationnels` | Événements par période et périmètre | 8 |
| `recommander_affectations(p_poste, p_instant)` | Candidats classés et explication | 13 |
| `v_appareils_inventaire` | Inventaire, version, santé, dernière communication | 2 |

## 11. Intégrations externes

| Source | Entrée | Contrat |
|---|---|---|
| Fichier CBG | Écran d'import (CSV), `importer_releve_cbg_v2` (D-081), pièce originale par D-083 | Inchangé ; PDF et image comme pièces, OCR sur déclencheur (A3) |
| Boîtier GPS ou télématique | Adaptateur Edge par fournisseur, `/functions/v1/sigtb-telematique/v1/<fournisseur>` | Traduit la trame vers le format de la section 4 et appelle `recevoir_positions` ; authentification propre au fournisseur, secret hors git ; lot 18 |
| Partenaires (portails) | Aucun | Déclencheur maintenu (A4) |

## 12. Codes d'erreur

| HTTP | Code | Sens |
|---|---|---|
| 400 | `corps_invalide`, `coordonnees_invalides`, `parametre_manquant` | Requête mal formée |
| 401 | `jeton_absent`, `jeton_invalide`, `session_absente` | Authentification |
| 403 | `appareil_inactif`, `appareil_non_associe`, `hors_perimetre` | Autorisation |
| 404 | `ressource_inconnue` | Objet inexistant ou non visible (même réponse, rien n'est révélé) |
| 409 | `conflit_version`, `deja_utilise` | Concurrence ou doublon |
| 410 | `code_expire` | Code d'activation échu |
| 413 | `lot_trop_grand` | Plus de 200 positions ou corps au-delà de 1 Mo |
| 426 | `version_trop_ancienne` | Mise à jour de l'application requise |
| 429 | `trop_de_requetes` | Limitation de débit |
| 500, 503 | `erreur_serveur`, `indisponible` | Réessayer plus tard ; jamais présenté comme synchronisé |
