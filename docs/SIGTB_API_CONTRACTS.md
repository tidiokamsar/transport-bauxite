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

## 3. Enregistrement et gestion des appareils (lot 2, D-152, implémenté)

Registre : `iot_devices` étendu (type, numéro de série, versions, site, statut `en_attente`, `actif`, `suspendu`, `revoque`, `remplace`, dernière communication, batterie, dernière erreur). Lecture : vue `v_appareils` (droits de l'appelant : module `vehicles`, `gps_tracking` ou `iot`, périmètre du camion associé, sinon du site), `appareils_associations` (historique), `appareils_evenements` (journal append-only). Aucune colonne secrète n'est lisible : ni `jeton_hash`, ni le hachage du code d'invitation ; `api_key` est toujours NULL (hachée puis effacée par un déclencheur). Aucune écriture directe : fonctions serveur seules.

### 3.1 Créer une invitation (administrateur ou chef de parc, RPC)

`POST /rest/v1/rpc/appareil_creer_invitation`

```json
{ "p_type": "tablette", "p_site": "uuid ou null", "p_libelle": "Tablette camion", "p_duree_minutes": 15, "p_appareil": null }
```

Réponse : `[{ "invitation_id": "uuid", "code": "XXXX-XXXX-XXXX", "expire_le": "..." }]`. Code de 12 caractères (alphabet de 32 signes sans I ni O, 60 bits), usage unique, montré une seule fois ; seul son hachage SHA-256 est conservé. Durée : `p_duree_minutes` (1 à 1440), sinon réglage `appareils_invitation_duree_minutes`, sinon 15 min. `p_appareil` : invitation de réenregistrement d'un appareil existant (même identifiant matériel). Droit : `is_admin()` ou `has_module_write('vehicles')`, site dans le périmètre. Journal : `invitation`. Annulation : `appareil_annuler_invitation(p_invitation, p_motif)`.

### 3.2 Échanger le code contre un jeton (application, sans session)

`POST /rest/v1/rpc/appareil_echanger_invitation` (clé `apikey` publique seulement)

```json
{ "p_code": "XXXX-XXXX-XXXX", "p_identifiant_materiel": "ANDROID_ID ou n° boîtier", "p_modele": "...", "p_numero_serie": "...", "p_version_android": "14", "p_version_application": "1.0.0" }
```

Réponse : `[{ "appareil_id": "uuid", "jeton": "sigtb_app_<64 hex>", "jeton_expire_le": "..." }]`, appareil en `en_attente`. Le jeton n'est renvoyé qu'ici (et par la rotation) ; seul son hachage est stocké ; l'application le garde dans Android Keystore. Erreurs : `28000` code invalide, expiré ou déjà utilisé (même message pour les trois), `23505` identifiant matériel déjà enregistré, `22023` identifiant absent. Durée du jeton : réglage `appareils_jeton_duree_jours` (90 jours par défaut).

### 3.3 Associer, transférer, suspendre, révoquer, remplacer (RPC, comptes)

| Fonction | Paramètres | Effet | Erreurs |
|---|---|---|---|
| `appareil_associer` | `p_appareil`, `p_vehicule`, `p_motif`, `p_date_effet` (défaut maintenant, jamais future) | Clôt l'association en cours (transfert tracé) et ouvre la nouvelle ; statut `actif` | `23P01` camion déjà doté d'une tablette (ou d'un boîtier GPS) active, `P0001` statut incompatible, `P0002` hors périmètre |
| `appareil_dissocier` | `p_appareil`, `p_motif` | Clôt l'association ; `actif` vers `en_attente` | `P0001` sans association |
| `appareil_suspendre`, `appareil_reactiver` | `p_appareil`, `p_motif` | `suspendu` (jeton refusé) ; réactivation vers `actif` si associé, sinon `en_attente` | `P0001` |
| `appareil_revoquer` | `p_appareil`, `p_motif` | Immédiat et définitif : hachage du jeton effacé, association close, invitations en attente annulées | `P0001` déjà révoqué |
| `appareil_remplacer` | `p_ancien`, `p_nouveau`, `p_motif` | Ancien : `remplace`, jeton effacé, quitte le camion ; nouveau (même type, libre) : associé au même camion à la même heure | `P0001`, `22023` |

Toutes : motif obligatoire (3 caractères), journal `appareils_evenements`, droit `is_admin()` ou `has_module_write('vehicles')`, périmètre `vehicule_permis` et `site_permis`. Contraintes d'exclusion (btree_gist) : un appareil sur un seul camion à la fois ; une seule tablette et un seul boîtier GPS actifs par camion.

### 3.4 Vérification du jeton pour les API appareil

- `appareil_authentifier(p_jeton text)` (RPC ou fonction Edge en service) : renvoie `appareil_id`, `identifiant_materiel`, `type_appareil`, `statut`, `site_id`, `vehicle_id`, `immatriculation` (camion associé en cours), `jeton_expire_le` ; met à jour la dernière communication ; refuse (`28000`) un jeton inconnu, expiré, ou un appareil suspendu, révoqué ou remplacé. Une API qui exige un appareil actif contrôle en plus `statut = 'actif'`. `iot-ingestion` l'utilise : `X-Api-Key` porte le jeton, `X-Device-Id` doit égaler `identifiant_materiel`, sinon `403`.
- `sync_appareil_authentifie()` (fonctions serveur, lot 4) : identifiant de l'appareil de la requête en cours, ou NULL. Le jeton est lu dans l'en-tête `X-SIGTB-Jeton` (`current_setting('request.headers')`, clé `x-sigtb-jeton`), jamais dans le corps ; vérifié par son hachage ; NULL si absent, inconnu, expiré, ou appareil suspendu, révoqué ou remplacé. Sans effet de bord.
- `appareil_renouveler_jeton(p_jeton)` : rotation ; renvoie le nouveau jeton et sa nouvelle expiration, l'ancien est refusé immédiatement. Journal `rotation`.

Note D-151 : `enregistrer_note_geolocalisation(p_driver, p_version, p_signee_le, p_piece)` et `annuler_note_geolocalisation(p_note, p_motif)` (droit d'écriture `drivers`) ; `chauffeur_note_geoloc_valide(p_driver)` ; `appareil_controler_chauffeur(p_appareil, p_driver)` (service, lot 5) refuse l'activation d'une tablette pour un chauffeur sans note signée de la version en vigueur (réglage `geoloc_note_version_en_vigueur`).

### 3.5 Configuration de l'appareil (Edge)

`GET /functions/v1/sigtb-terrain/v1/appareils/configuration`

Réponse : `{ "appareil_id", "etat", "vehicle_id", "immatriculation", "frequences": { "mouvement_s": 10, "lent_s": 15, "arret_s": 60, "immobilisation_s": 240 }, "lot_max": 200, "version_min": "1.0.0", "serveur_le": "..." }`. Les fréquences viennent des réglages serveur ; les valeurs affichées ici sont les valeurs initiales du CDC-D 6.3, paramétrables. `serveur_le` permet au terminal de mesurer la dérive de son horloge.

### 3.6 Santé de l'appareil (Edge, à venir)

`POST /functions/v1/sigtb-terrain/v1/appareils/sante`

```json
{ "capture_le": "...", "batterie_pct": 64, "gps_actif": true, "reseau": "4g", "file_en_attente": 12, "version_app": "1.0.0", "derniere_erreur": null }
```

Réponse `204`. En attendant cette route, `appareil_diagnostic(p_jeton, p_niveau_batterie, p_version_application, p_version_android, p_erreur)` (RPC) alimente batterie, versions, dernière erreur et dernière communication, journal `diagnostic`.

### 3.7 Ouverture du service par le chauffeur : code chauffeur et tablette (lot 5, contrat cible)

Décision du propriétaire du 2026-11-22 : la tablette est enregistrée une fois par le chef de parc (code d'invitation, 3.2) ; au début du service, le chauffeur choisit son nom dans la liste des chauffeurs affectés au camion de la tablette et tape un **code personnel à 6 chiffres**. Aucun e-mail, aucun mot de passe, aucune session GoTrue pour les chauffeurs. Les trois fonctions sont des RPC appelées avec la clé `apikey` publique et le jeton d'appareil dans l'en-tête `X-SIGTB-Jeton` (même mécanisme que `sync_appareil_authentifie()`, lot 4) ; un jeton refusé lève `28000`. Elles seront écrites au lot 5, avec leurs tests pgTAP.

**Liste des chauffeurs** : `POST /rest/v1/rpc/appareil_chauffeurs_affectes` `{}`

Réponse : `[{ "driver_id": "uuid", "nom": "Prénom Nom" }]`, chauffeurs actifs affectés au camion associé à l'appareil (shift ouvert ou à venir du jour, selon la règle d'affectation du lot 5), triés par nom. Rien d'autre n'est exposé (ni téléphone, ni matricule, ni état de la note). Appareil sans camion : liste vide.

**Ouverture** : `POST /rest/v1/rpc/appareil_ouvrir_service` `{ "p_driver_id": "uuid", "p_code": "042117" }`

Contrôles, dans cet ordre : jeton valide et appareil `actif` associé à un camion (`28000`, sinon `P0001`) ; chauffeur affecté à ce camion (`42501`) ; code comparé à son hachage (jamais stocké en clair, jamais journalisé), refus `42501` avec un message unique (« code chauffeur incorrect ») ; au-delà de 5 échecs en 15 minutes pour un même chauffeur ou un même appareil, refus `42501` temporaire, journalisé ; note d'information D-151 signée de la version en vigueur (`appareil_controler_chauffeur`, lot 2). Effet : ouvre une session de service (appareil, chauffeur, camion, poste) et ferme la précédente du même appareil, journalisées.

Réponse :

```json
{ "service": { "en_service": true, "session_id": "uuid", "driver_id": "uuid", "chauffeur_nom": "Prénom Nom",
  "poste_libelle": "Poste A du 22/11", "note_information_signee": true, "fin_prevue_le": "2026-11-22T18:00:00Z", "trip_id": null } }
```

`en_service` : camion dans un shift ouvert. `note_information_signee` à `false` : service non ouvert pour la collecte, l'application l'affiche et ne collecte pas. La configuration de l'appareil (3.4) peut renvoyer le même objet `service` pour le tenir à jour ; tout champ absent vaut « non » côté tablette (collecte fermée par défaut).

**Fermeture** : `POST /rest/v1/rpc/appareil_fermer_service` `{}` : clôt la session de service en cours de l'appareil (journalisée) ; sans session ouverte, sans effet.

Administration des codes (PWA, lot 5) : `definir_code_chauffeur(p_driver, p_code)` et `reinitialiser_code_chauffeur(p_driver, p_motif)`, droit d'écriture `drivers`, code de 6 chiffres haché, journalisés ; le code est remis au chauffeur par le chef de parc.

## 4. Envoi des positions par lot (lot 5)

> **Implémenté (D-156, `20261203090000_positions_gps.sql`, non déployé)** : RPC `POST /rest/v1/rpc/appareil_envoyer_positions` `{ "p_positions": { "lot_client_id", "envoye_le", "positions": [...] } }` (ou le tableau seul), jeton dans l'en-tête `X-SIGTB-Jeton`, appareil `actif`, **500** positions au plus ; table `positions_gps` (et non `positions_brutes`), cœur `gps_recevoir` (service). Champs acceptés en plus : `client_id` (idempotence par appareil ; sans lui, `(appareil, sequence)`), `fournisseur`, `qualite_terminal` (`simulee` rend la position aberrante). Accusé : celui ci-dessous, avec `refusees` et le détail `positions` par position (`acceptee`, `deja_recue`, `refusee` et motif, dont `hors_service` et `appareil_non_associe` pour D-151). Erreurs : `28000`, `P0001 appareil_inactif`, `22023 corps_invalide`, `54000 lot_trop_grand`. La route Edge ci-dessous n'est pas créée. Boîtier : `iot-ingestion/gps` accepte `capture_le`, `precision_m`, `client_id`. Spécification : `docs/SIGTB_GEOSPATIAL_SPEC.md`.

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

> **Remplacé le 2026-11-22 pour l'application Android** (décision du propriétaire : « code chauffeur + tablette ») : le chauffeur n'a ni e-mail ni mot de passe ; il ouvre son service par son nom et un code à 6 chiffres, sous le jeton d'appareil (3.7). Le texte ci-dessous reste valable pour un compte `driver` qui utiliserait la PWA.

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
| `declarer_evenement_terrain` | arbitrage (22023, 23505, 23503, 40001) | **Implémentée (D-159)**, émetteurs `appareil` et `compte` : écrit `evenements_operationnels` (source `chauffeur`), statut « à qualifier » ; aucune immobilisation, aucun incident, aucune demande d'intervention créés (décision humaine au lot 9) |
| `declarer_pause`, `declarer_arrivee` | arbitrage (mêmes codes) | **Implémentées (D-159)** : événements `pause_debut`, `pause_fin` (paramètre `p_phase`), `arrivee_declaree` (indice dans le voyage, jamais une transition) |

Accusé par opération (`accuse`, répété dans `statut`) :

| Accusé | Sens | Action du terminal |
|---|---|---|
| `accepte` | Exécutée et archivée | Retirer de la file |
| `deja_recu` | Déjà reçue du même émetteur ; `statut_origine`, `resultat` et `motif` d'origine renvoyés | Appliquer le statut d'origine |
| `refuse` | Paramètre invalide ou inconnu, droit, fonction hors liste, `client_id_conflit` (identifiant d'un autre émetteur), conflit sous règle `serveur_gagne` | Afficher le motif ; corriger = nouveau `client_id` |
| `refuse` + `reessayable: true` | Erreur technique passagère, non archivée | Renvoyer plus tard avec le même `client_id` |
| `a_arbitrer` | Conflit sous règle `arbitrage` (codes de la liste blanche : 22023, 23505, 23503, 23P01, 40001) | Afficher ; une personne décide ; corriger = nouveau `client_id` |

Le refus de droit ou de périmètre (`42501`) n'est plus un arbitrage (D-154). Les statuts `ok`, `rejouee`, `erreur_definitive`, `erreur_temporaire` de la version cible précédente sont remplacés par ce tableau.

### 7.1 Porte de la tablette : `appareil_synchroniser` (D-159, implémentée)

La tablette n'a pas de session (D-157) : `synchroniser_saisies_mobile` exige un compte actif et reste fermée au rôle anon. Elle envoie donc ses lots à :

`POST /rest/v1/rpc/appareil_synchroniser` `{ "p_operations": [ ... ] }`, en-têtes `apikey`, `Authorization: Bearer <clé anon>`, `X-SIGTB-Jeton`.

Même format d'opération, même accusé par ligne que la section 7, même table de suivi (émetteur `appareil:<id>`, `auteur` NULL). Seules les opérations dont `sync_operations_autorisees.emetteurs` contient `appareil` sont admises (aujourd'hui : `declarer_evenement_terrain`, `declarer_pause`, `declarer_arrivee`) ; les autres reviennent `refuse`, code `operation_interdite`. Jeton absent, inconnu, expiré ou révoqué : erreur `28000` sur tout le lot ; appareil non actif : `P0001` `appareil_inactif`.

### 7.2 Déclarations (D-159, implémentées)

Appel direct possible (`POST /rest/v1/rpc/declarer_evenement_terrain`, mêmes en-têtes) ou par la porte 7.1 (`args`). Réponse : l'identifiant `uuid` de l'événement ; par la porte : `resultat.id`, cible des photos.

```json
{ "client_id": "uuid-op", "fonction": "declarer_evenement_terrain", "capture_le": "2026-11-22T07:37:00Z",
  "args": { "p_client_id": "uuid-evenement", "p_type": "panne", "p_capture_le": "2026-11-22T07:37:00Z",
            "p_description": "Fuite hydraulique", "p_gravite": null,
            "p_latitude": 7.61, "p_longitude": -8.42, "p_precision_m": 6, "p_position_capture_le": "2026-11-22T07:36:30Z",
            "p_trip_id": "uuid ou absent", "p_driver_id": "uuid du service ou absent" } }
```

| Paramètre | Règle |
|---|---|
| `p_client_id` (obligatoire) | UUID de la déclaration ; idempotence (appareil, `p_client_id`) : un renvoi rend le même identifiant |
| `p_type` (obligatoire) | `panne`, `accident`, `anomalie`, `probleme_chargement`, `observation`, `pause` (avec `p_phase` = `debut` ou `fin`), `arrivee` |
| `p_capture_le` (obligatoire) | Heure du fait sur la tablette ; refusée au-delà de `gps_tolerance_futur_secondes` dans le futur |
| `p_description` | Obligatoire pour `observation` et `anomalie` ; 2 000 caractères au plus |
| `p_gravite` | Proposition (`information`, `moyenne`, `elevee`, `critique`) ; sinon gravité par défaut du type (`evenements_types`) |
| Position | `p_latitude` et `p_longitude` ensemble, avec `p_position_capture_le` obligatoire ; jamais estimée |
| `p_trip_id`, `p_driver_id` | Contrôlés : un voyage d'un autre camion ou un chauffeur différent du service ouvert à l'heure de capture est conservé dans `donnees` (`voyage_declare`, `chauffeur_declare`, `incoherences`), jamais substitué |

Le camion est celui de l'association de la tablette à l'heure de capture (`P0001 appareil_non_associe` sinon) ; le chauffeur et le service sont ceux du service ouvert à l'heure de capture (aucun si aucun service). `declarer_pause(p_client_id, p_phase, p_capture_le, ...)` et `declarer_arrivee(p_client_id, p_capture_le, ...)` appellent la même fonction. Erreurs de contenu : `22023` (préfixes `parametre_manquant`, `corps_invalide`, `coordonnees_invalides`), qui deviennent `a_arbitrer` par la porte.

### 7.3 Contrôle avant départ depuis la tablette (D-217, développé, non déployé)

**Lecture des points** (jeton, utilisable en ligne) : `POST /rest/v1/rpc/appareil_points_controle_depart` `{}`. Réponse :

```json
{ "serveur_le": "2026-11-24T06:00:00Z",
  "vehicule": { "id": "uuid", "immatriculation": "RC-1234-A", "type": "tipper" },
  "controle_depart_exige": true,
  "points": [ { "id": "uuid", "libelle": "Freins", "categorie": "freinage", "bloquant": true, "ordre": 1 } ],
  "dernier_controle_du_jour": { "id": "uuid", "effectue_le": "...", "resultat": "conforme", "source": "tablette" } }
```

`points` : points actifs applicables au type du camion associé (un point sans type s'applique à tous), dans l'ordre ; tableau vide si aucun point n'est paramétré (le formulaire l'affiche, rien n'est inventé). `dernier_controle_du_jour` : `null` si aucun. Hors ligne : la même liste figure dans `appareil_listes_terrain` (`points_controle_depart`, `controle_depart_exige`, et `vehicule.type`), champs ajoutés sans retrait.

**Enregistrement** (porte 7.1 seulement ; appel direct refusé `42501`) :

```json
{ "client_id": "uuid-op", "fonction": "appareil_enregistrer_controle_depart", "capture_le": "2026-11-24T05:50:00Z",
  "params": { "client_id": "uuid-controle", "capture_le": "2026-11-24T05:50:00Z", "compteur_km": 120345, "note": "texte ou absent",
              "points": [ { "point": "uuid", "resultat": "conforme" },
                          { "point": "uuid", "resultat": "non_conforme", "observation": "Pédale molle" },
                          { "point": "uuid", "resultat": "sans_objet" } ] } }
```

| Paramètre | Règle |
|---|---|
| `client_id` (obligatoire) | UUID du contrôle ; idempotence (appareil, `client_id`) : un renvoi rend le même contrôle, `deja_recu: true` |
| `capture_le` (obligatoire) | Heure du contrôle sur la tablette ; refusée au-delà de `gps_tolerance_futur_secondes` dans le futur |
| `points` (obligatoire) | Une réponse par point applicable : `conforme`, `non_conforme` (observation obligatoire, 1 000 caractères au plus) ou `sans_objet` ; point manquant : `22023` ; point non applicable ou inconnu : ignoré ; 200 au plus |
| `compteur_km` | Facultatif, fini (NaN et Infinity refusés), positif ou nul |
| `note` | Facultative, 2 000 caractères au plus |

Camion : association de la tablette à `capture_le` (`P0001 appareil_non_associe`) ; chauffeur : service ouvert à `capture_le` (`P0001 service_non_ouvert` sinon) ; voyage : voyage affecté (`ASSIGNED`) du camion et du chauffeur s'il existe. Résultat calculé par le serveur (règle D-054 commune au bureau). Réponse par la porte : `resultat.valeur` = `{ "controle_id": "uuid", "evenement_id": "uuid", "resultat": "conforme" | "reserves" | "non_conforme", "deja_recu": false }`. Un contrôle `non_conforme` produit l'alerte `controle_non_conforme` comme au bureau et, si `controle_depart_exige` est vrai, interdit le départ au chargement jusqu'à un nouveau contrôle conforme ou avec réserves.

### 7.4 Défauts ouverts et fiche de relève camion (D-232, développé, non déployé)

**Défauts ouverts.** Chaque point `non_conforme` d'un contrôle (bureau, fiche FAV ou tablette) ouvre un défaut du camion ; un défaut déjà ouvert pour le même point est reconstaté (pas de doublon). Il reste ouvert jusqu'à sa levée au bureau. La tablette le lit, sans écrire, dans `appareil_points_controle_depart` (champ ajouté `defauts_ouverts`), `appareil_listes_terrain` (champ ajouté `defauts_ouverts`) et `appareil_derniere_releve` :

```json
"defauts_ouverts": [ { "id": "uuid", "point_id": "uuid", "libelle": "Freins", "bloquant": true,
  "observation": "Pédale molle", "constate_le": "...", "derniere_observation": "Toujours molle",
  "dernier_constat_le": "...", "nb_constats": 2 } ]
```

Tableau vide si aucun défaut ouvert. Un point de nouveau `conforme` ne lève pas le défaut.

**Lecture de la dernière relève** (chauffeur entrant ; jeton) : `POST /rest/v1/rpc/appareil_derniere_releve` `{}`. Réponse :

```json
{ "serveur_le": "...", "vehicule": { "id": "uuid", "immatriculation": "RC-1234-A", "type": "tipper" },
  "derniere_releve": { "id": "uuid", "capture_le": "...", "recu_le": "...",
    "chauffeur": { "id": "uuid", "nom": "..." }, "compteur": { "valeur": 120400, "unite": "km" },
    "niveau_carburant": "moitie", "declaratif": true, "defauts_constates": ["uuid"],
    "remarque": "texte ou null", "incoherences": [] },
  "defauts_ouverts": [ ... ] }
```

`derniere_releve` : `null` si aucune ; dernière par `capture_le`, toutes tablettes du camion. Hors ligne : `appareil_listes_terrain` ajoute `derniere_releve` (même objet) et `niveaux_carburant` (`reserve`, `quart`, `moitie`, `trois_quarts`, `plein`, avec libellés), sans retirer de champ. Toujours afficher compteur et niveau comme déclarés par le chauffeur précédent.

**Déclaration de la relève** (chauffeur sortant ; porte 7.1 seulement, appel direct refusé `42501`) :

```json
{ "client_id": "uuid-op", "fonction": "appareil_declarer_releve", "capture_le": "2026-11-24T17:55:00Z",
  "params": { "client_id": "uuid-releve", "capture_le": "2026-11-24T17:55:00Z",
              "compteur": 120400, "unite_compteur": "km", "niveau_carburant": "moitie",
              "defauts_constates": ["uuid-defaut"], "remarque": "texte ou absent" } }
```

| Paramètre | Règle |
|---|---|
| `client_id` (obligatoire) | UUID de la relève ; idempotence (appareil, `client_id`) : un renvoi rend la même relève, `deja_recu: true` |
| `capture_le` (obligatoire) | Heure de la relève ; refusée au-delà de `gps_tolerance_futur_secondes` dans le futur |
| `compteur` (obligatoire) | Fini (NaN et Infinity refusés), positif ou nul ; déclaratif |
| `unite_compteur` (obligatoire) | `km` ou `heure` |
| `niveau_carburant` | Facultatif : `reserve`, `quart`, `moitie`, `trois_quarts`, `plein` ; autre valeur `22023` ; estimation, jamais convertie en litres |
| `defauts_constates` | Facultatif : identifiants des défauts ouverts lus sur la tablette (100 au plus, doublons retirés) ; un identifiant inconnu ou d'un autre camion : `22023` ; un défaut levé entre-temps est accepté et renvoyé dans `defauts_deja_leves` |
| `remarque` | Facultative, 2 000 caractères au plus |

Camion : association de la tablette à `capture_le` (`P0001 appareil_non_associe`) ; chauffeur : service ouvert à `capture_le` (`P0001 service_non_ouvert` sinon). Réponse par la porte : `resultat.valeur` = `{ "releve_id": "uuid", "evenement_id": "uuid", "deja_recu": false, "incoherences": [], "defauts_deja_leves": [] }`. `incoherences` : `compteur_inferieur_a_la_releve_precedente` (avec `valeur_precedente`), `service_sur_un_autre_camion` ; consignées, jamais refusées ni corrigées. La relève n'alimente ni `releves_compteur` (facturation) ni le carburant.

### 7.5 Messages courts et position du pneu (D-234, développé, non déployé)

**Listes hors ligne** : `appareil_listes_terrain` ajoute deux champs, aucun retiré :

```json
{ "messages_courts": [ { "code": "j_arrive", "libelle": "J'arrive" }, { "code": "file_pesee", "libelle": "File à la pesée" } ],
  "positions_pneus": { "configuration": "CFG-6X4" | null, "a_verifier": false | null,
                       "positions": [ { "code": "E1-G", "libelle": "Essieu 1 gauche", "essieu": 1, "cote": "gauche", "rang": "simple", "secours": false } ],
                       "note": null | "Aucun plan d'essieux pour le modele de cet engin : position facultative, non verifiee." } }
```

`messages_courts` : messages actifs du catalogue, dans l'ordre fixé par l'administrateur (tableau vide possible). `positions_pneus.positions` : positions actives du plan d'essieux du modèle du camion (D-091), roue de secours en dernier ; tableau vide et `note` si l'engin n'a pas de plan.

**Message court** (porte 7.1 seulement ; appel direct refusé `42501`) :

```json
{ "client_id": "uuid-op", "fonction": "appareil_envoyer_message_court", "capture_le": "2026-11-24T06:10:00Z",
  "params": { "client_id": "uuid-message", "capture_le": "2026-11-24T06:10:00Z", "code": "file_pesee",
              "trip_id": "uuid ou absent", "driver_id": "uuid ou absent" } }
```

| Paramètre | Règle |
|---|---|
| `client_id` (obligatoire) | UUID ; idempotence (appareil, `client_id`) : un renvoi rend le même événement ; un `client_id` déjà employé pour un autre type : `23505` |
| `capture_le` (obligatoire) | Heure d'envoi sur la tablette ; refusée au-delà de `gps_tolerance_futur_secondes` dans le futur (`22023`) |
| `code` (obligatoire) | Code actif du catalogue ; inconnu ou désactivé : `22023 message_inconnu` |
| `trip_id`, `driver_id` | Facultatifs, jamais substitués : le serveur dérive le voyage engagé du camion et le chauffeur du service ouvert ; une valeur différente est conservée comme incohérence |

Réponse par la porte : `resultat.id` = identifiant de l'événement `message_chauffeur` (information, statut `non_requise`, aucun dossier au centre de contrôle). Le libellé est figé dans l'événement au moment de l'envoi. Sans service ouvert, le message est accepté sans chauffeur.

**Problème pneumatique avec position** (porte 7.1 seulement) : `appareil_declarer_probleme_pneu` remplace, pour le type `probleme_pneumatique`, l'appel à `declarer_evenement_terrain` quand une position est choisie (l'ancien appel reste accepté, sans position).

```json
{ "client_id": "uuid-op", "fonction": "appareil_declarer_probleme_pneu", "capture_le": "2026-11-24T06:20:00Z",
  "params": { "client_id": "uuid-declaration", "capture_le": "2026-11-24T06:20:00Z", "position": "E2-GE",
              "description": "texte ou absent", "latitude": 7.6, "longitude": -8.4, "precision_m": 9,
              "position_capture_le": "2026-11-24T06:19:50Z", "trip_id": "uuid ou absent", "driver_id": "uuid ou absent" } }
```

| Paramètre | Règle |
|---|---|
| `client_id`, `capture_le` | Comme ci-dessus (idempotence par type `probleme_pneumatique`) |
| `position` | Facultative ; code de `positions_pneus.positions` (casse et espaces normalisés) ; absente du plan du camion : `22023 position_inconnue` ; camion sans plan : conservée telle quelle, marquée `verifiee: false` ; 40 caractères au plus |
| `description` | Facultative, 2 000 caractères au plus |
| `latitude`, `longitude`, `precision_m`, `position_capture_le` | Comme `declarer_evenement_terrain` (ensemble, bornées, heure de la position exigée avec la position) |
| `trip_id`, `driver_id` | Voyage du camion seulement (sinon conservé comme incohérence `voyage_hors_camion`) ; chauffeur du service ouvert |

Réponse : `resultat.id` = événement `probleme_pneumatique` à qualifier (D-159), même routage que D-216 ; `donnees.position_pneu` = `{ code, libelle, essieu, cote, rang, secours, configuration, verifiee }`. Photos : rattachées à l'événement comme pour les autres déclarations (D-083).

## 8. Photos et justificatifs (lot 8)

**Implémenté pour la tablette (D-159)** : type d'objet `evenement_operationnel`, trois temps sous le jeton d'appareil :

1. `POST /rest/v1/rpc/appareil_enregistrer_piece` `{ "p_evenement_id": "uuid", "p_nom": "photo1.jpg", "p_type_mime": "image/jpeg", "p_taille": 183245, "p_sha256": "hex64" }` → `{ "id", "chemin", "bucket": "pieces", "statut", "deja_enregistree" }`. L'événement doit avoir été émis par cette tablette et porter le camion auquel elle est associée (sinon `P0002 ressource_inconnue`). Trois photos au plus par événement ; types et taille de D-083 inchangés (PDF, JPEG, PNG, WebP ; 10 Mio). Même empreinte : la pièce existante est renvoyée (reprise après coupure).
2. `POST /storage/v1/object/pieces/<chemin>` avec le fichier, en-têtes `apikey`, `Authorization: Bearer <clé anon>`, `X-SIGTB-Jeton`, `Content-Type` du fichier. Politiques `sigtb_pieces_depot` et `sigtb_pieces_lecture` ouvertes au rôle anon pour les pièces de l'appareil seulement (dépôt dans l'heure, pièce en attente). **À vérifier sur la pile** : le service storage doit transmettre les en-têtes de la requête à Postgres (`request.headers`) ; contrôle par `scripts/integration-stockage.sh` avant la mise en service. À défaut, une route Edge de dépôt sera ajoutée (écart consigné dans D-159).
3. `POST /rest/v1/rpc/appareil_confirmer_piece` `{ "p_id": "uuid" }` → `deposee` (taille et type du fichier stocké vérifiés).

Comptes (PWA) : contrat inchangé ci-dessous.


Réutilise D-083 : `enregistrer_piece_jointe(module, objet, nom, type, taille, empreinte)` renvoie l'identifiant et le chemin ; téléversement dans le bucket privé `pieces` par `/storage/v1/object/pieces/<chemin>` (chemin déjà exposé : `@stockage path /storage/v1/object/*`, `deploy/vps/sigtb.caddy` l. 31 ; S3 et téléversement reprenable refusés, l. 27) ; `confirmer_piece_jointe` après téléversement. Hors ligne : la photo est conservée dans Room avec son empreinte SHA-256 ; la déclaration référence la pièce par son `client_id`, résolu au moment de la synchronisation. Une déclaration n'est pas « synchronisée » tant que ses pièces ne sont pas confirmées.

## 9. Notifications vers le terminal (lot 9)

- Lecture : `GET /rest/v1/notifications?lu=is.false` (existant, lecture personnelle).
- Accusé : `POST /rest/v1/rpc/accuser_notification` `{ "p_notification": "uuid", "p_le": "..." }` (alimente `notifications_envois.accuse_le`).
- Poussée : si Firebase Cloud Messaging est retenu (intégration externe, décision du propriétaire), le serveur envoie un message sans contenu sensible (`{ "type": "notification", "id": "uuid" }`) et le terminal relit la notification par l'API ; enregistrement du jeton FCM par `enregistrer_jeton_push(p_appareil, p_jeton)`. Sans FCM : interrogation au premier plan.

## 10. Lectures pour la PWA et les intégrations

| Ressource | Contenu | Lot |
|---|---|---|
| `v_dernieres_positions` | Dernière position par camion, âge et fraîcheur sur l'heure de capture, `etat_gps`, qualité, appareil, chauffeur, service, rotation en cours (implémentée, D-156 ; lecture D-151) | 5 |
| `trajectoire_rotation(p_trip)` | Trajectoire fiable, distance calculée étiquetée, trous de collecte | 6 |
| `v_presences_zone` | Entrées et sorties de zones | 7 |
| `v_evenements_operationnels` | Événements par période et périmètre ; position visible des seuls lecteurs D-151 (implémentée, D-159) | 8 |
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
