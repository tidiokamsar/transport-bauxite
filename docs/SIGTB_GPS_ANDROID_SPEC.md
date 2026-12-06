# SIGTB Terrain : application Android (lot 3)

> **Erratum du 2026-12-06 (lot R0, regle D-070).** Le parcours chauffeur (code chauffeur, mode camion, espace chauffeur) est remplace par D-264 : aucun chauffeur n'utilise l'application, qui devient l'outil des agents (lot R6). La collecte continue de position par la tablette est remplacee par D-265 (GPS embarques via connecteur, lot R5). Le texte ci-dessous est conserve tel quel.

Date : 2026-11-22 (`date -u`). Branches `lot-android/sigtb-terrain` (création, base `0906aa4`), puis `lot-android/alignement` (alignement sur la production `dfc929b`, base `f1c1fa6`). Décision : D-153. Références : CDC directeur 3.1 B, 5.2, 6 et 7 ; `docs/SIGTB_ARCHITECTURE_CIBLE.md` 3.2, 4, 7 et 8 ; `docs/SIGTB_API_CONTRACTS.md` ; `docs/SIGTB_DATA_MODEL.md` 3.1 et 3.2 ; D-150 et D-151.

## 1. Statut

| État (CLAUDE.md, bloc 1 section 5) | Atteint | Preuve |
|---|---|---|
| Développé | Oui | Dossier `android/` sur la branche |
| Testé (JVM) | Oui, partiellement | `assembleDebug` et 37 tests JVM verts sur `lot-android/alignement` (2026-11-22) ; aucun test instrumenté ni sur tablette (section 12) |
| Fusionné, déployé, utilisable, validé | Non | Alignement non fusionné (pas de PR, consigne) ; fonctions serveur déployées en production (`dfc929b`) ; aucune tablette |

Critère de sortie du lot 3 (CDC directeur 14) : **positions réelles collectées sur matériel physique**. Il ne peut être atteint qu'avec une tablette réelle et les routes serveur des lots 2 (appareils) et 5 (positions). Un lot livré sans matériel reste au mieux « testé », jamais « terminé » (D-150, A8).

## 2. Architecture

Application Kotlin, Jetpack Compose, une seule activité, un module Gradle `:app`, aucun framework d'injection (conteneur manuel `SigtbTerrainApp`).

| Paquet | Rôle | Dépend d'Android |
|---|---|---|
| `coeur` | Règles pures : fréquence adaptative, qualification locale des positions, politique de collecte D-151, décision de purge après accusé, classement des échecs, reprise, statuts de synchronisation, catalogue des déclarations | Non (testé sur JVM) |
| `donnees` | Room (`positions`, `declarations`, `photos`), état local non secret (`DepotEtat`, JSON dans des préférences privées, publié en `StateFlow`) | Oui |
| `securite` | `CoffreSecrets` : jeton d'appareil et jetons de session chiffrés AES-256-GCM par une clé non exportable de l'Android Keystore | Oui |
| `reseau` | Interface `ApiTerrain` (seule porte vers le serveur), `Routes` (seul endroit où figurent les noms de routes et de fonctions), `ApiTerrainHttp` (OkHttp, JSON sans réflexion) | Non pour l'interface |
| `localisation` | `ServiceCollecte` (service au premier plan de type `location`), sources Fused et `LocationManager`, `Capteurs` (batterie, réseau, GPS, permissions), relance au démarrage | Oui |
| `sync` | `Planificateur` (WorkManager) : envoi différé, surveillance périodique | Oui |
| `ui` | Écrans Compose : enregistrement, accueil, déclarer, connexion du chauffeur, diagnostic, paramètres (réservé) | Oui |
| racine | `Terrain` (cas d'usage partagés par l'interface, le service et les workers), `Photos` (compression) | Oui |

Flux principal :

```
Fused / LocationManager -> ServiceCollecte -> QualificationLocale -> Room (positions)
                                   |                                     |
                         PolitiqueCollecte (D-151)        Terrain.envoyerPositions (service + WorkManager)
                                   |                                     |
                   configuration de l'appareil (Edge)      POST positions -> accusé -> purge jusqu'à
                                                            derniere_sequence_acceptee seulement
```

Isolation réseau : quand les lots 2 et 5 fixeront leurs noms définitifs, seuls `reseau/Routes.kt` et `reseau/ApiTerrainHttp.kt` changent.

## 3. Versions Android

| Réglage | Valeur | Justification |
|---|---|---|
| `minSdk` | 29 (Android 10) | Exigence du mandat (au moins Android 10). Android 10 introduit la permission de localisation en arrière-plan distincte et le type `location` des services au premier plan ; en dessous, le comportement batterie des constructeurs est trop variable pour une collecte sérieuse. `ImageDecoder` (API 28) applique l'orientation EXIF des photos sans dépendance. À confirmer par l'audit des tablettes réelles (architecture 3.2, A2) |
| `targetSdk`, `compileSdk` | 35 (Android 15) | Niveau courant connu et stable des outils retenus ; impose les règles récentes (type de service obligatoire, `FOREGROUND_SERVICE_LOCATION`, `POST_NOTIFICATIONS`, restrictions de démarrage en arrière-plan), toutes traitées |
| Outils | AGP 8.7.3, Gradle 8.11.1, Kotlin 2.0.21, KSP 2.0.21-1.0.28, JDK 17 ou 21 | Combinaison compatible ; chaque version constatée le 2026-11-22 dans le `maven-metadata.xml` officiel (Google Maven, Maven Central) ; empreinte SHA-256 de la distribution Gradle relevée sur services.gradle.org et inscrite dans `gradle-wrapper.properties` |

Dépendances (aucune exotique) : AndroidX Core, Activity Compose, Lifecycle, Compose BOM 2024.12.01 (Material 3), Room 2.6.1, WorkManager 2.10.0, Play Services Location 21.3.0, Play Services Code Scanner 16.1.0 (lecture du QR sans permission caméra), OkHttp 4.12.0, kotlinx.serialization 1.7.3, kotlinx.coroutines 1.9.0, JUnit 4.13.2.

## 4. Permissions

| Permission | Pourquoi | Quand |
|---|---|---|
| `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION` | Position précise du camion | Bouton « Autoriser la position précise » de l'accueil, avec explication de la finalité (D-151) |
| `ACCESS_BACKGROUND_LOCATION` | Collecte écran verrouillé et application fermée | Après la précise ; Android 11+ ouvre la page système où choisir « Toujours autoriser » |
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_LOCATION` | Service au premier plan de type `location` | Déclarées, sans dialogue |
| `POST_NOTIFICATIONS` (Android 13+) | Notification permanente qui signale la collecte | Bouton dédié |
| `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | Demande d'exemption d'optimisation batterie | Bouton dédié ; permis hors Play Store (APK ou MDM) |
| `RECEIVE_BOOT_COMPLETED` | Relance du service après redémarrage | Déclarée |
| `INTERNET`, `ACCESS_NETWORK_STATE` | Envoi et diagnostic réseau | Déclarées |

Non demandées : caméra (l'appareil photo du système écrit dans un fichier privé par `FileProvider`), téléphone (le type exact 3G/4G n'est pas lu, le réseau est rapporté « cellulaire »), numéro de série matériel (inaccessible depuis Android 10 : il est saisi à l'enregistrement, comme prévu par l'architecture 7).

## 5. Collecte

### 5.1 Service au premier plan

- Démarré par le bouton « Démarrer le service terrain » ; tourne tant que la tablette est enregistrée, non révoquée, et qu'il n'a pas été arrêté depuis l'écran Paramètres (réservé au technicien).
- Notification permanente (canal « Collecte de position », importance basse) : « Collecte active : camion X » ou « Collecte arrêtée : motif ».
- Boucle de veille : toutes les 60 s hors collecte, 120 s en collecte : configuration de l'appareil, décision D-151, santé (5 min en collecte, 15 min sinon), envoi direct de la file si le réseau est là.
- Relances : `START_STICKY` (le système relance le service s'il l'a tué), récepteur `BOOT_COMPLETED` et `MY_PACKAGE_REPLACED`, worker de surveillance toutes les 15 min. Chaque relance refusée par Android (démarrage en arrière-plan interdit, permission retirée) est consignée comme dernière erreur, jamais masquée.
- **Aucune promesse après un arrêt forcé** (Paramètres, Forcer l'arrêt) : Android ne livre plus aucun événement à l'application tant qu'elle n'est pas rouverte. Le trou de collecte n'est jamais comblé ; il est visible côté serveur (séquences et heures de capture) et dans le diagnostic (dernier arrêt, dernier démarrage).

### 5.2 Sources

Fused Location Provider (`PRIORITY_HIGH_ACCURACY`) si les services Google sont présents ; sinon `LocationManager` (GPS matériel, à défaut réseau). La source utilisée est affichée au diagnostic et envoyée (`fournisseur`) avec chaque position.

### 5.3 Fréquence adaptative

| État | Intervalle par défaut | Source |
|---|---|---|
| Inconnu, mouvement | 10 s | CDC directeur 6.3 |
| Mouvement lent, arrêt à confirmer | 15 s | CDC directeur 6.3 |
| Arrêt confirmé | 60 s | CDC directeur 6.3 |
| Immobilisation prolongée | 240 s (CDC : 3 à 5 min) | CDC directeur 6.3 |

Les intervalles reçus du serveur (`frequences` de la configuration, contrats 3.4) remplacent les défauts dès réception, bornés à [5 s, 3 600 s]. Les seuils de vitesse et de durée ne sont pas fixés par le CDC ; les valeurs du code sont des **réglages techniques initiaux, à ajuster au pilote** : arrêt sous 3 km/h, lent sous 15 km/h, arrêt confirmé après 120 s d'arrêt continu, immobilisation après 900 s. Ils ne servent qu'à choisir l'intervalle de collecte et ne sont jamais envoyés comme une donnée métier. Une vitesse absente ne change pas l'état.

### 5.4 Position envoyée et qualification locale

Chaque position porte : latitude, longitude, précision (m), vitesse (km/h), cap, altitude, **heure de capture** (`Location.getTime()`, horloge GPS ou système), séquence croissante par appareil (clé auto-incrémentée SQLite, jamais réutilisée), `client_id` (UUID v4), source `tablette`, fournisseur ; le lot porte `lot_client_id` et `envoye_le` (heure d'envoi du terminal). L'heure de réception est celle du serveur. La dérive d'horloge (`serveur_le` moins l'heure locale) est affichée, **jamais appliquée** aux captures.

Qualification locale (`coeur/QualificationLocale.kt`), indicative, la qualification qui fait foi est celle du serveur (architecture 4.2) :

| Cas | Effet |
|---|---|
| Coordonnées hors bornes ou non numériques | Ignorée, jamais corrigée |
| Fix en cache de plus de 30 s à sa réception | Ignoré : ce n'est pas une nouvelle capture |
| Même heure de capture et mêmes coordonnées que la précédente | Doublon ignoré |
| Précision absente ou au-delà de 50 m | Enregistrée, drapeau `sans_precision` ou `imprecise` |
| Capture à plus de 2 min de l'horloge de la tablette, ou antérieure à la précédente | Enregistrée, drapeau `horloge_suspecte` |
| Position fournie par une application de simulation | Enregistrée, drapeau `simulee` (jamais mêlée au réel sans étiquette) |

Aucune interpolation, aucun lissage.

### 5.5 Politique D-151

`coeur/PolitiqueCollecte.kt`. La collecte ne démarre que si, à la fois : tablette enregistrée, non révoquée, version acceptée, permission précise accordée, configuration reçue, appareil `actif`, associé à un camion, camion **en service** (shift ouvert), fin de shift prévue non dépassée, **note d'information du chauffeur signée**. Tout champ absent vaut « non » : la collecte est fermée par défaut. Hors ligne, la dernière configuration reçue reste valable au plus 12 h (réglage technique initial) et jamais au-delà de la fin prévue du shift : une coupure réseau en cours de shift n'interrompt pas la collecte, une configuration périmée ne l'autorise pas.

## 6. File locale et synchronisation

### 6.1 Positions

- Insertion dans Room à chaque mesure retenue ; envoi par `appareil_envoyer_positions(p_positions)` en lots de 1 à 500 (plafond `gps_lot_max` du serveur, 500 par défaut).
- Un lot constitué garde son `lot_client_id` et son contenu jusqu'à l'accusé ; il est renvoyé à l'identique après une coupure. Idempotence serveur par `client_id` de position (à défaut `(appareil, sequence)`).
- Après l'accusé : chaque position est traitée selon son statut (`acceptee` ou `deja_recue` : purgée ; `refusee` : conservée localement avec son motif, par exemple `hors_service`, jamais renvoyée corrigée ; absente de l'accusé : remise en file). Sans accusé par position, purge jusqu'à `derniere_sequence_acceptee` seulement. Un accusé d'un autre lot ne purge rien.
- Le serveur refuse une position de tablette capturée hors d'un service ouvert sur cette tablette (`hors_service`) ou sans camion associé (`appareil_non_associe`), D-151 et D-157.
- `lot_trop_grand` (SQLSTATE `54000`) : lot divisé par deux et renvoyé. `28000` : jeton refusé, voir 7. `appareil_inactif` (`P0001`) : file conservée, nouvel essai plus tard. Réseau, `404`, `408`, `429`, `5xx` : nouvel essai avec attente croissante. Autre refus (`22023` corps invalide) : lot marqué rejeté localement avec le code.
- Deux chemins d'envoi partagent un verrou et la même idempotence : le service (direct, quand le réseau est là) et WorkManager (contrainte réseau, reprise exponentielle à partir de 30 s), filet en cas de Doze ou de service tué.
- Les positions d'un ancien enregistrement (tablette révoquée puis réenregistrée) restent en base, comptées à part au diagnostic, jamais envoyées sous le nouvel identifiant.

### 6.2 Déclarations et photos

- Types : panne, accident, anomalie, problème de chargement (`declarer_evenement_terrain`, paramètre `type`), début et fin de pause (`declarer_pause`, paramètre `phase`), arrivée (`declarer_arrivee`). Observation libre, jusqu'à 3 photos, position jointe seulement si la dernière capture a moins de 2 min (sinon aucune, jamais estimée), voyage en cours et chauffeur du service ouvert si connus.
- Enregistrées dans Room immédiatement, hors ligne ; envoyées par la porte des appareils `appareil_synchroniser(p_operations)` (D-159), sous le jeton d'appareil (`X-SIGTB-Jeton`), avec leur `client_id`. `synchroniser_saisies_mobile` reste réservée aux sessions. La porte transforme chaque clé `k` des paramètres en `p_k` et refuse une clé inconnue : l'application n'envoie que les clés de la signature de chaque fonction (`reseau/ParametresDeclaration.kt`).
- Accusés : `accepte` : confirmée (l'identifiant de l'événement, `resultat.id`, est conservé pour les photos) ; `deja_recu` : selon `statut_origine` ; `a_arbitrer` : affichée avec son motif, corriger crée une nouvelle déclaration ; `refuse` avec `reessayable` : renvoyée plus tard avec le même `client_id` ; `refuse` sinon : affichée, non renvoyée.
- Photos compressées (côté le plus long 1 600 px, JPEG qualité 75, orientation appliquée), empreinte SHA-256, envoyées **après** la déclaration : `appareil_enregistrer_piece(p_evenement_id, p_nom, p_type_mime, p_taille, p_sha256)` (trois photos au plus par événement ; même empreinte = même pièce renvoyée), téléversement dans le bucket privé `pieces`, `appareil_confirmer_piece(p_id)`. Une déclaration n'est « confirmée par le serveur » qu'une fois toutes ses photos confirmées ; une photo refusée par la base la fait passer « à arbitrer ». Un refus du **stockage** garde la photo en file (statut « enregistrée »), affiche le motif et réessaie ; elle n'est jamais présentée comme envoyée.

### 6.3 Diagnostic visible

Positions en attente et âge de la plus ancienne, positions rejetées, positions d'un ancien enregistrement, déclarations en attente et en erreur, dernier envoi réussi (positions, déclarations, santé), dernière erreur et son heure, localisation système, récepteur GPS, collecte et motif de blocage, source, état de déplacement, intervalle, dernière capture et précision, réseau, batterie et charge, optimisation batterie, permissions, service (dernier démarrage, dernier arrêt), dérive d'horloge, âge de la configuration, expiration du jeton, version. Bouton « Envoyer maintenant ».

## 7. Contrats utilisés (production `dfc929b`)

Alignement du 2026-11-22 (branche `lot-android/alignement`) sur les migrations déployées : `20261202090000_appareils.sql` (D-152), `20261203090000_positions_gps.sql` (D-157), `20261203110000_evenements_terrain.sql` (D-159). Toutes les fonctions sont des RPC PostgREST (`/rest/v1/rpc/...`) ; aucune route Edge n'est utilisée. Toutes les requêtes portent `apikey` et `Authorization: Bearer <clé anon>` ; les requêtes d'appareil portent en plus `X-SIGTB-Appareil` et `X-SIGTB-Jeton`, et `p_jeton` dans le corps pour les fonctions de D-152.

| Usage | Fonction | État |
|---|---|---|
| Enregistrement | `appareil_echanger_invitation(p_code, p_identifiant_materiel, p_modele, p_numero_serie, p_version_android, p_version_application)` ; identifiant matériel = ANDROID_ID ; code XXXX-XXXX-XXXX saisi ou lu dans un QR | Alignée |
| État de l'appareil | `appareil_authentifier(p_jeton)` | Alignée |
| Rotation du jeton | `appareil_renouveler_jeton(p_jeton)`, à moins de 14 jours de l'expiration | Alignée |
| Santé | `appareil_diagnostic(p_jeton, p_niveau_batterie, p_version_application, p_version_android, p_erreur)` | Alignée |
| Positions | `appareil_envoyer_positions(p_positions)` : objet `{ lot_client_id, envoye_le, positions: [...] }`, 500 au plus | Alignée (remplace la route Edge `sigtb-terrain/v1/positions`, retirée) |
| Liste des chauffeurs | `appareil_chauffeurs_affectes()` | Alignée |
| Ouverture du service | `appareil_ouvrir_service(p_driver_id, p_code)` ; mauvais code, trop d'essais, chauffeur non affecté, poste terminé : HTTP 403 (ou 401) avec corps `42501`, **refus du code, jamais une révocation** ; note non signée : objet `service` sans session | Alignée |
| Fermeture, état du service | `appareil_fermer_service()`, `appareil_etat_service()` (interrogé à chaque cycle de configuration) ; l'objet `service` du serveur remplace l'état local | Alignée |
| Déclarations | `appareil_synchroniser(p_operations)` → `declarer_evenement_terrain`, `declarer_pause`, `declarer_arrivee` | Alignée |
| Photos | `appareil_enregistrer_piece`, `POST /storage/v1/object/pieces/<chemin>`, `appareil_confirmer_piece` | RPC alignées ; **téléversement à vérifier** : la politique de stockage reconnaît l'appareil par `X-SIGTB-Jeton` (`piece_stockage_depot_permis`), il reste à constater que le service de stockage transmet cet en-tête à la base, et le dépôt n'est permis que dans l'heure qui suit l'enregistrement de la pièce |
| Paramètres GPS | `gps_parametres()` (seuil d'arrêt, précision imprécise) | **En attente** : accordée aux comptes seulement, pas au rôle anon ; essai au plus toutes les 6 h, échec silencieux, valeurs par défaut conservées. Les fréquences de collecte restent celles du CDC (aucune clé de fréquence dans `gps_parametres`) |

Collecte (D-151, D-157) : autorisée seulement si l'objet `service` porte `collecte_autorisee = true` (session ouverte sur la tablette), `en_service`, la note signée et une fin de poste non dépassée ; sinon fermée par défaut.

Refus du jeton : SQLSTATE `28000` (jeton inconnu ou expiré, appareil suspendu, révoqué ou remplacé, sans distinction). La tablette cesse alors d'envoyer et de collecter et l'affiche ; la surveillance continue d'appeler `appareil_authentifier`, qui lève le refus si l'administrateur réactive l'appareil. Un `401` sans code SQL (passerelle) n'est pas un refus du jeton ; un `401` ou `403` portant un code SQL est un refus métier de la fonction.

Écarts restants côté serveur : (1) `gps_parametres()` non accordée à `anon` ; (2) téléversement par jeton à constater sur la pile réelle ; (3) aucune fréquence de collecte paramétrable côté serveur pour la tablette.

## 8. Sécurité

- Jeton d'appareil (seul secret de la tablette) chiffré par une clé AES-256-GCM non exportable de l'Android Keystore, sans exigence d'authentification (la collecte doit fonctionner écran verrouillé). Une clé invalidée par le système rend les secrets illisibles : réenregistrement.
- Jeton jamais dans une URL ; `usesCleartextTraffic=false` ; `allowBackup=false` (ni le jeton ni la file ne partent dans une sauvegarde).
- Aucune clé `service_role` : seule la clé publique anon, fournie **au build** (`SIGTB_ANON_KEY`), jamais commitée ; sans elle l'application affiche un bandeau rouge.
- Refus du jeton (`28000`) : la tablette cesse d'envoyer et de collecter, arrête le service, et l'affiche en rouge ; les données locales sont conservées pour le diagnostic ; une réactivation par l'administrateur lève le refus, sinon un nouveau code d'invitation la remet en service sous un nouvel identifiant.
- Code chauffeur à 6 chiffres jamais stocké sur la tablette ni journalisé ; vérifié par le serveur contre son hachage, 5 essais au plus en 15 minutes.

## 9. Construction

### 9.1 Compilation et tests

Kit installé par la session principale avec l'accord direct du propriétaire ; première compilation sur `main` `f1c1fa6` (PR #157). Sur la branche `lot-android/alignement`, `./gradlew --no-daemon assembleDebug testDebugUnitTest` passe (résultat dans le compte rendu de la branche). Réglages du poste : `ANDROID_HOME=C:/Users/ELHAMADOUTIDIANEDIAL/android-sdk`, `JAVA_HOME` vers le JDK 21 Adoptium, `TMP`, `TEMP` et `GRADLE_OPTS='-Djava.io.tmpdir=C:/sdktmp -Djdk.net.unixdomain.tmpdir=C:/sdktmp'`, `android/local.properties` (`sdk.dir=...`, non commité), `SIGTB_ANON_KEY` factice pour les builds de test.

### 9.2 Procédure

Prérequis : JDK 17 ou 21 ; Android SDK (plateforme `android-35`, `platform-tools`) installé hors dépôt, depuis <https://developer.android.com/studio#command-tools> (`commandlinetools-win-*_latest.zip`), licences acceptées par le propriétaire (`sdkmanager --licenses`) ; `ANDROID_HOME` ou `android/local.properties` (`sdk.dir=...`, non commité).

Installation hors dépôt sur le poste Windows (Git Bash), à lancer par la session principale ou le propriétaire. Versions constatées le 2026-11-22 : outils de ligne de commande `16111833` (dernier listé dans `repository2-3.xml`), Gradle 8.11.1 :

```bash
mkdir -p /c/Users/ELHAMADOUTIDIANEDIAL/android-sdk/cmdline-tools /c/Users/ELHAMADOUTIDIANEDIAL/gradle
cd /c/Users/ELHAMADOUTIDIANEDIAL/android-sdk
curl -fLO https://dl.google.com/android/repository/commandlinetools-win-16111833_latest.zip
unzip -q commandlinetools-win-16111833_latest.zip -d cmdline-tools && mv cmdline-tools/cmdline-tools cmdline-tools/latest
export ANDROID_HOME=/c/Users/ELHAMADOUTIDIANEDIAL/android-sdk
yes | cmdline-tools/latest/bin/sdkmanager.bat --licenses          # acceptation des licences
cmdline-tools/latest/bin/sdkmanager.bat "platforms;android-35" "platform-tools" "build-tools;35.0.0"
cd /c/Users/ELHAMADOUTIDIANEDIAL/gradle
curl -fLO https://services.gradle.org/distributions/gradle-8.11.1-bin.zip
echo "f397b287023acdba1e9f6fc5ea72d22dd63669d59ed4a289a29b1a76eee151c6  gradle-8.11.1-bin.zip" | sha256sum -c
unzip -q gradle-8.11.1-bin.zip
cd <depot>/android && /c/Users/ELHAMADOUTIDIANEDIAL/gradle/gradle-8.11.1/bin/gradle wrapper --gradle-version 8.11.1 --distribution-type bin
```


Wrapper : `gradle/wrapper/gradle-wrapper.properties` est suivi (Gradle 8.11.1, empreinte SHA-256 vérifiée). Le jar et les scripts (`gradlew`, `gradlew.bat`, `gradle/wrapper/gradle-wrapper.jar`) se génèrent une fois par `gradle wrapper` et se commitent (pratique standard, décision du coordinateur du 2026-11-22) :

```bash
cd android
gradle wrapper --gradle-version 8.11.1 --distribution-type bin   # Gradle 8.x installé hors dépôt
# ou : ouvrir le dossier android/ dans Android Studio, qui lit gradle-wrapper.properties
```

Construction et tests (la clé anon n'est jamais écrite dans un fichier du dépôt) :

```bash
cd android
export SIGTB_ANON_KEY='<cle publique anon de la pile, voir /opt/sigtb>'   # facultatif : SIGTB_URL
./gradlew assembleDebug testDebugUnitTest
# APK : app/build/outputs/apk/debug/app-debug.apk ; rapports : app/build/reports/tests/
```

Tests JVM fournis (`app/src/test`) : paquet `coeur` (fréquence adaptative, qualification locale, décision de purge par position, politique D-151 et D-157, classement des erreurs de production, statuts de `appareil_synchroniser`, codes, catalogue) et paquet `reseau` (analyse des réponses des RPC déployées, paramètres de déclaration limités à chaque signature).

### 9.3 Signature

La clé de signature est **fournie et conservée par le propriétaire**, jamais dans git (`*.jks`, `*.keystore`, `signature.properties` sont ignorés). Création, par le propriétaire, sur son poste :

```bash
keytool -genkeypair -v -keystore sigtb-terrain.jks -alias sigtb-terrain -keyalg RSA -keysize 4096 -validity 10000
```

Fichier de propriétés hors dépôt (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`), désigné au build : `./gradlew assembleRelease -PSIGTB_SIGNATURE=/chemin/signature.properties`. Sans lui, la version release n'est pas signée. Toutes les mises à jour doivent être signées par la même clé : sa perte oblige à désinstaller l'application sur chaque tablette (la file locale non envoyée serait perdue). Sauvegarde de la clé hors serveur, sous la responsabilité du propriétaire.

## 10. Batterie et constructeurs

Android limite les applications en arrière-plan (Doze, compartiments App Standby, restrictions de démarrage des services). Le service au premier plan et l'exemption d'optimisation batterie couvrent Android pur ; les surcouches des constructeurs ajoutent leurs propres arrêts. À régler sur chaque tablette (ou par politique MDM), puis à vérifier par les tests de la section 12 :

| Constructeur | Réglages |
|---|---|
| Tous | Optimisation de batterie : « Non optimisée » ou « Sans restriction » ; localisation « Toujours autoriser », « Position exacte » activée ; notifications autorisées ; économiseur d'énergie désactivé en service ; ne jamais « Forcer l'arrêt » |
| Samsung (One UI) | Batterie > Limites d'utilisation en arrière-plan : retirer l'application des « Applications en veille » et « en veille prolongée », l'ajouter aux « Applications jamais en veille » ; désactiver « Mettre en veille les applications inutilisées » |
| Xiaomi, Redmi, Poco (MIUI, HyperOS) | Démarrage automatique activé ; Économiseur de batterie : « Aucune restriction » ; verrouiller l'application dans les applications récentes |
| Huawei, Honor | Lancement d'applications : gestion manuelle, les trois options activées (lancement auto, lancement secondaire, exécution en arrière-plan) |
| Oppo, Realme, OnePlus (ColorOS, OxygenOS) | Autoriser l'activité en arrière-plan et le démarrage automatique ; « Optimiser l'utilisation de la batterie » désactivé |
| Lenovo, autres | Équivalents « gestion de l'arrière-plan », « démarrage automatique » |

Consommation : en mouvement, une position toutes les 10 s par GPS haute précision ; tablette **branchée sur l'alimentation du camion** recommandée. À mesurer au pilote (section 12, test 9).

## 11. Installation

- **APK (pilote)** : construire et signer la version release, copier l'APK sur la tablette, autoriser l'installation depuis la source utilisée, installer, ouvrir, enregistrer avec un code d'invitation, accorder les permissions, appliquer les réglages de la section 10, démarrer le service.
- **MDM (cible, choix du propriétaire)** : Android Enterprise en appareil dédié (kiosque) ; publication privée de l'APK ; permissions de localisation (y compris arrière-plan) et notifications pré-accordées par politique ; application ajoutée à la liste blanche batterie ; interdiction de l'arrêt forcé et de la désinstallation ; mises à jour poussées par le MDM.
- **Mise à jour** : même clé de signature, `versionCode` croissant ; la file Room est conservée (aucune migration destructive : toute évolution de schéma exige une migration écrite).

## 12. Tests sur tablette réelle (sortie du lot 3)

Prérequis : routes serveur des lots 2 et 5 déployées, une tablette réelle enregistrée et associée à un camion (sortie du lot 2), un chauffeur avec note d'information signée, un shift ouvert.

| N° | Scénario | Résultat attendu |
|---|---|---|
| 1 | Enregistrement par code saisi, puis par QR | `appareil_id` reçu, jeton dans le Keystore, état « en attente » puis « actif » après validation |
| 2 | Ouverture du service : nom choisi, mauvais code puis bon code ; hors shift ; note non signée | Mauvais code refusé ; positions seulement avec service ouvert, shift ouvert et note signée ; motif affiché sinon |
| 3 | Shift ouvert, camion à l'arrêt puis en mouvement | Intervalle 60 s puis 240 s à l'arrêt, 10 s en mouvement ; positions réelles reçues par le serveur (**critère de sortie**) |
| 4 | Écran verrouillé 30 min en roulant | Positions continues, sans trou au-delà de l'intervalle |
| 5 | Application retirée des applications récentes | Collecte poursuivie (notification présente) |
| 6 | Mode avion 20 min puis retour | Positions conservées, envoyées au retour ; serveur : séquences sans perte ni doublon |
| 7 | Redémarrage de la tablette | Service relancé ; heure du trou visible |
| 8 | Arrêt forcé | Collecte arrêtée, aucune relance prétendue ; trou visible au diagnostic et au serveur |
| 9 | Batterie sur un shift complet, débranchée puis branchée | Consommation mesurée et consignée |
| 10 | Déclaration hors ligne avec photo | Conservée, envoyée au retour du réseau, photo confirmée, « confirmée par le serveur » seulement alors |
| 11 | Révocation par l'administrateur | Arrêt des envois et de la collecte, bandeau rouge |
| 12 | Services Google absents (si une tablette sans GMS existe) | Source `location_manager`, collecte fonctionnelle |
| 13 | Horloge de la tablette décalée de 10 min | Positions marquées `horloge_suspecte`, dérive affichée, captures non corrigées |

Chaque test est consigné (date, tablette, version Android, version de l'application, résultat, captures du diagnostic).

## 13. Limites

- Aucun appel réel contre la production depuis une tablette : l'alignement repose sur la lecture des migrations déployées et sur des tests JVM d'analyse des réponses.
- Téléversement des photos par jeton d'appareil et lecture de `gps_parametres()` : en attente (section 7).
- Affectations reçues, étapes de rotation et notifications terrain (contrats 6 et 9) : hors de ce lot.
- Pas de PIN pour l'écran Paramètres : il ne contient que des lectures, des liens vers les réglages système et l'arrêt du service, avec confirmation ; la protection réelle est le mode kiosque du MDM.
- Sans service ouvert par un chauffeur (nom et code), aucune collecte ; le serveur refuse aussi les positions capturées hors service (D-151, D-157).
- La note d'information est signée hors application (D-151) ; l'application ne fait que lire son état.
- Seuils techniques (5.3, 5.4, 5.5) non validés : à ajuster au pilote.
- Après un arrêt forcé ou une restriction système, aucune collecte n'est garantie.

## 14. À fournir par le propriétaire

1. Une ou plusieurs tablettes réelles (modèle, version d'Android, présence des services Google), pour l'audit A2 et la sortie du lot.
2. (Fait le 2026-11-22 : kit Android installé par la session principale.)
3. La clé de signature de l'application et sa sauvegarde (9.3).
4. Le mode de distribution : APK pour le pilote, MDM retenu ensuite (lequel).
5. Le texte de la note d'information des chauffeurs et le cadre légal guinéen applicable (D-151).
6. Les codes chauffeurs à 6 chiffres, saisis dans la PWA par le chef de parc (lot 5), et les affectations des chauffeurs aux camions.
