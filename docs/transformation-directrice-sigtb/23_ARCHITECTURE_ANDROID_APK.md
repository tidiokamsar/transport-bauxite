# 23. Architecture Android (APK)

Groupe E. Base : commit `ea79b53`. Sources : `android/`, `docs/SIGTB_GPS_ANDROID_SPEC.md`, D-152 a D-157, D-159, D-190.

## 1. Existant

| Element | Etat constate | Preuve | Statut |
|---|---|---|---|
| Application « SIGTB Terrain » | Kotlin, Jetpack Compose (Material 3), une activite, un module `:app`, 28 fichiers source Kotlin dans `app/src/main` (33 avec les tests selon le cadre) ; minSdk 29, target 35 | `android/`, D-153 | PARTIELLEMENT IMPLEMENTE |
| Collecte de position | Service au premier plan de type `location`, Fused Location Provider avec repli `LocationManager`, frequence adaptative (10 s a 240 s), qualification locale, politique D-151 (service ouvert, shift, note signee) | `localisation/ServiceCollecte.kt`, `coeur/FrequenceAdaptative.kt`, `coeur/PolitiqueCollecte.kt` | A TESTER (jamais sur tablette reelle) |
| File locale | Room (`positions`, `declarations`, `photos`), purge seulement apres accuse | `donnees/`, `coeur/FileEnvoi.kt` | A TESTER |
| Envoi differe | WorkManager (contrainte reseau, reprise exponentielle), surveillance toutes les 15 min | `sync/Planificateur.kt` | A TESTER |
| Securite | Jeton d'appareil chiffre AES-256-GCM par cle Android Keystore ; revocation reconnue | `securite/CoffreSecrets.kt` | A TESTER |
| Declarations | Panne, accident, anomalie, probleme de chargement, pause, arrivee, 3 photos, par `appareil_synchroniser` | `coeur/Declarations.kt`, `Photos.kt` | A TESTER |
| Connexion chauffeur | Nom parmi les affectes + code a 6 chiffres (D-157) | `ui/Ecrans.kt` (`EcranConnexion`) | A TESTER |
| Ecrans | Enregistrement, accueil, connexion, declarer, diagnostic, parametres | `ui/Ecrans.kt` | EXISTANT MAIS INCOMPLET (pas d'affectations recues, pas d'etapes de rotation, pas de notifications terrain : spec section 13) |
| Permissions | Localisation fine, grossiere, arriere-plan ; service au premier plan `location` ; notifications ; demarrage ; exemption batterie | `AndroidManifest.xml` | EXISTANT |
| Cartes | Aucune carte dans l'application | | MANQUANT (non requis au lot 3) |
| Tests | `assembleDebug` et 37 tests JVM verts ; aucun test instrumente ni sur tablette | spec section 1 | A TESTER |
| Distribution | APK pour le pilote ; MDM cible non choisi | spec section 11 | DECISION en attente (spec section 14, point 4) |

## 2. Options comparees

| Capacite | PWA seule | PWA + Capacitor | Hybride (PWA pour les usages generaux + natif pour le terrain) | Natif Kotlin Compose pour tout le mobile |
|---|---|---|---|---|
| GPS en arriere-plan, ecran verrouille | Non (le navigateur suspend la page ; Geolocation seulement au premier plan) | Oui, via un greffon natif a ecrire ou a ajouter (le coeur est du Kotlin quand meme) | Oui (existant) | Oui |
| Service au premier plan, relance au demarrage | Non | Greffon natif | Oui (existant) | Oui |
| Camera, photos compressees | Oui (`<input capture>`, canvas) | Oui | Oui (natif terrain, PWA ailleurs) | Oui |
| Lecture de QR (enregistrement) | Possible (API BarcodeDetector inegale selon navigateurs) | Greffon | Oui (Play Services Code Scanner, existant) | Oui |
| Notifications | Web Push (decision P2, doc 22) | Natives par greffon | Natives pour le terrain | Natives |
| Stockage hors ligne fiable | IndexedDB (eviction possible sans `persist`) | IndexedDB ou SQLite par greffon | Room (existant) + IndexedDB | Room |
| Envoi differe application fermee | Non garanti | Greffon WorkManager | WorkManager (existant) | WorkManager |
| Cartes hors ligne | Non realiste (tuiles, quotas) | Greffon | Possible plus tard dans le natif (sur decision) | Possible |
| Optimisations batterie des constructeurs | Hors de controle | Comme le natif, plus une couche | Traitees (spec section 10) | Traitees |
| Gestion des appareils (MDM, kiosque) | Raccourci web gere | APK gere | APK gere (natif) | APK gere |
| Diagnostic visible (file, GPS, batterie, reseau) | Partiel | Greffons | Oui (existant `EcranDiagnostic`) | Oui |
| Reutilisation des ecrans web | Totale | Totale (webview) | Totale pour les usages generaux | Nulle : tout est reecrit en Compose |
| Dependances nouvelles | Aucune | Capacitor et ses greffons (dependances lourdes, contraires a la regle actuelle) | Aucune de plus que l'existant | Aucune de plus |
| Cout | Faible, mais ne remplit pas le besoin GPS | Reecrire la collecte en greffon : on refait ce qui existe | Faible : on garde les deux bases existantes | Eleve : dupliquer en Compose les ecrans de bureau |

## 3. Recommandation

**Hybride.**

1. **PWA** (doc 22) pour tous les usages generaux, y compris sur tablette d'atelier et de bureau de site, et sur smartphone de consultation : DG, chef d'exploitation, dispatcher, chef de parc, maintenance, logistique, finance, agents de saisie.
2. **Application native SIGTB Terrain** (existante) pour la tablette fixee dans le camion, seul cas ou il faut : collecte de position en arriere-plan sous service au premier plan, relance apres redemarrage, file Room, envoi differe par WorkManager, mode kiosque. Son perimetre reste etroit : service du chauffeur, declarations, etat de synchronisation, diagnostic, et plus tard affectations recues et etapes de rotation.
3. **Pas de Capacitor** : il ajouterait une dependance lourde pour obtenir, par greffon natif, ce que le natif fait deja ; et il pousserait a embarquer tout le web dans la tablette du chauffeur, ecran inadapte a la cabine.
4. **Pas de natif pour les usages de bureau** : la duplication des ecrans en Compose ne se justifie par aucune capacite manquante a la PWA.

Point de bascule a surveiller : si les ateliers ont besoin de la collecte de compteurs par Bluetooth ou d'une saisie terrain longue sans reseau pendant plusieurs jours, etendre le natif plutot que la PWA (decision au vu de la recette).

## 4. Memes API, memes regles

| Regle | Web (PWA) | Natif (SIGTB Terrain) |
|---|---|---|
| Ecriture | Fonctions serveur seulement (RPC PostgREST) | Idem : `ApiTerrain`, noms isoles dans `reseau/Routes.kt` |
| Saisies differees | `synchroniser_saisies_mobile` (session) | `appareil_synchroniser` (jeton d'appareil) ; meme coeur de traitement, meme liste blanche, memes accuses |
| Positions | Lecture seulement (`v_dernieres_positions`) | `appareil_envoyer_positions`, idempotence par `client_id` ou `(appareil, sequence)` |
| Pieces | `enregistrer_piece_jointe`, `confirmer_piece_jointe` | `appareil_enregistrer_piece`, `appareil_confirmer_piece` |
| Idempotence | `client_id` UUID v4 genere a l'enregistrement local | Idem, stocke dans Room avant envoi |
| Etats affiches | « en attente », « envoyee, accuse attendu », « refusee », « a arbitrer » ; jamais « synchronise » | Idem (« confirmee par le serveur » seulement sur `accepte`) |
| Heures | `capture_le` distincte de `recu_le` | Heure de capture GPS distincte de la reception ; horloge suspecte signalee |
| Aucune donnee inventee | Pas d'estimation | Aucune interpolation ni lissage ; position jointe a une declaration seulement si moins de 2 min |
| Droits | RLS et droits de module du compte | Perimetre de l'appareil (site, camion associe), politique D-151 serveur |

Le vocabulaire (libelles d'etats, types de declarations, gravites) vient du serveur ou d'un catalogue commun : `evenements_types` (D-159) pour les types, `sync_operations_autorisees` pour la liste blanche. Aucun libelle metier divergent entre web et natif.

## 5. Architecture cible du natif

Inchangee dans ses paquets (spec section 2). Ajouts proposes, par ordre :

| Ajout | Contenu | Prerequis |
|---|---|---|
| A-1 Sortie du lot 3 | 13 tests sur tablette reelle (spec section 12) | Tablette, routes deployees, chauffeur avec note signee |
| A-2 Ergonomie cabine | Theme Compose aligne sur les tokens du doc 18 (couleur d'action `#ad4212`, semantiques), texte 18 px et plus, boutons 64 px pour les declarations, mode plein soleil (contraste maximal) | doc 18 |
| A-3 Affectations recues | Voyage courant et suivant, lus par une fonction d'appareil a creer (contrat 6 de `docs/SIGTB_API_CONTRACTS.md`) | groupe F |
| A-4 Etapes de rotation | Declarer depart, arrivee au chargement, charge, arrivee au dechargement comme **indices** soumis a validation (pas des transitions directes, D-138) | A-3 |
| A-5 Notifications terrain | Message du dispatcher (lecture, accuse de lecture) | A-3, decision P2 non requise (canal natif par interrogation periodique) |
| A-6 Cartes hors ligne | Seulement sur decision (fournisseur de tuiles, volume, licence) | Decision A3 |

## 6. Permissions et batterie

Reprendre telles quelles les sections 4 et 10 de la spec : demande progressive avec explication de la finalite (D-151), arriere-plan apres la precise, exemption batterie permise hors Play Store, reglages constructeur documentes ; tablette branchee sur l'alimentation du camion recommandee ; consommation mesuree au pilote (test 9).

## 7. Gestion des appareils (MDM) et diagnostics

| Sujet | Pilote | Cible |
|---|---|---|
| Installation | APK signe copie sur la tablette | Android Enterprise, appareil dedie (kiosque), publication privee |
| Permissions | Accordees a la main | Pre-accordees par politique (localisation arriere-plan, notifications), liste blanche batterie |
| Mise a jour | APK, meme cle, `versionCode` croissant, file Room conservee | Poussee par le MDM ; version minimale controlee par le serveur (`appareil_etat_service` ou parametre) |
| Verrouillage | Ecran Parametres reserve au technicien, sans PIN (spec section 13) | Kiosque : seule SIGTB Terrain accessible |
| Diagnostic | Ecran local (file, GPS, batterie, reseau, dernieres erreurs) + `appareil_diagnostic` | Idem + vue « Appareils » de la PWA : derniere communication, batterie, version, erreurs, avec niveau `ancien` si silence |
| Perte, vol | Revocation par l'administrateur (`appareil_revoquer`) | Idem + effacement a distance par le MDM |

## 8. Decisions a demander au proprietaire

| N° | Question | Option par defaut | Consequence |
|---|---|---|---|
| A1 | Valider l'architecture hybride (PWA partout, natif pour la tablette du camion) et l'abandon de Capacitor ? | Oui | Deux bases a maintenir, mais aucune dependance nouvelle et aucun ecran duplique |
| A2 | Choisir l'outil MDM (Android Enterprise avec quel fournisseur) et le calendrier ? | APK pour le pilote, MDM apres la recette tablette | Pas de kiosque au pilote : reglages a la main par le chef de parc |
| A3 | Cartes hors ligne dans la tablette ? | Non | La tablette n'affiche pas de carte ; la carte est dans la PWA, en ligne |
| A4 | Fournir la tablette de test (modele, version Android, services Google) ? | Bloquant pour sortir le lot 3 | Tant qu'elle manque, le natif reste « teste », jamais « termine » (D-150, A8) |
