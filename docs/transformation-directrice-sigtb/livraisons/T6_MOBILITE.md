# Lot T6 : mobilite, PWA, tablette, cartes (branche `transfo/t6-mobilite`)

Redige le 2026-11-23 (`date -u`), depuis `origin/main` = `1729099`. Fusion et deploiement : non faits (hors mandat de cette branche). Aucun APK installe sur un appareil.
Fichiers partages (EXECUTION_STATE, EXECUTION_LOG, DECISIONS, `docs/SIGTB_2.0_DECISIONS.md`, CLAUDE.md) non modifies : la decision proposee (section 6) est a y reporter a la fusion. Aucune migration.

## 1. Perimetre et etat

| Ticket | Objet | Etat | Preuve |
|---|---|---|---|
| T6-01 | Manifeste complet, icones PNG 192, 512, masquable 512, apple-touch 180 generees depuis l'embleme du depot | TESTE (e2e) ; installation sur tablette et Edge : A TESTER a la main | `public/manifest.webmanifest`, `public/icones/`, `scripts/generer-icones.mjs` ; e2e « manifeste installable » |
| T6-02 | Service worker maison etendu (TD-06) : precache versionne de tout le build, reseau d'abord (4 s) pour la navigation, cache d'abord pour `/assets/`, revalidation pour `/aide/`, aucune donnee ni tuile en cache | TESTE | `public/sw.js`, plugin `precacheServiceWorker` (`vite.config.ts`), `src/lib/precacheSw.ts` + vitest ; e2e « coquille precachee » (180 fichiers, 2,81 Mo mesures sur le build e2e) |
| T6-03 | Mise a jour proposee, jamais imposee : plus de `skipWaiting` a l'installation ; bandeau « Nouvelle version disponible », bouton desactive pendant un envoi de file ; la garde `beforeunload` des formulaires reste active au rechargement | DEVELOPPE (vitest de la regle de report ; e2e « deux builds successifs » non ecrit) | `src/lib/miseAJour.ts`, `OfflineIndicator.tsx` |
| T6-04 | File hors ligne en IndexedDB (sans dependance), reprise transparente des files `localStorage` v3 et v2, repli `localStorage` conserve (retour arriere), rattachement au compte et conservation a la deconnexion (TD-13) | TESTE | `src/lib/stockageHorsLigne.ts`, `src/lib/fileHorsLigne.ts`, `src/lib/offline.ts` ; 17 tests vitest ; e2e « reprise IndexedDB » |
| T6-05 (partiel) | Aucune donnee presentee comme actuelle hors connexion : bandeau « Hors connexion. Donnees du JJ/MM HH:MM au plus tard (dernier contact avec le serveur) : elles ne sont pas actualisees » | TESTE (e2e `setOffline`) | `OfflineIndicator.tsx` ; copies de lecture IndexedDB par liste : NON FAIT (depend de T4-01, routes « hors ligne ») |
| T6-06 (partiel) | Liste blanche locale alignee sur `sync_operations_autorisees` (9 fonctions, ajout de `declarer_evenement_terrain`, `declarer_pause`, `declarer_arrivee`) ; test qui relit les migrations | TESTE | `LISTE_BLANCHE_INITIALE`, test « Liste blanche locale alignee » ; boutons de decision desactives hors ligne (`PageAction.tsx`) : NON FAIT |
| T6-07 (partiel) | Verrou entre onglets (`navigator.locks`), relecture du stockage avant envoi et sur message `BroadcastChannel`, declencheur au retour du focus ; un appel pendant un envoi attend l'envoi en cours | TESTE (vitest) | `fileHorsLigne.ts`, `offline.ts` ; page `/mon-travail/saisies-hors-ligne` : NON FAIT |
| T6-14 | Procedure des tuiles raster de la zone de Sangaredi servies par le Caddy existant, sans deploiement ; attribution OSM conservee pour un fond auto-heberge (ODbL) | DOCUMENTE ; attribution TESTEE (vitest) | `docs/SIGTB_CARTES_TUILES_SITE.md`, `attributionTuiles` (`carte.ts`) |
| Android | Compilation et tests JVM ; APK de debug signe par la cle de debug ; synthese du diagnostic (derniere synchro, file, GPS) a l'accueil et en tete du diagnostic, sans changement de protocole | TESTE (JVM) | `android/construire-apk-debug.ps1`, `coeur/SyntheseDiagnostic.kt` + 6 tests, `ui/Ecrans.kt` |

## 2. Changements

### 2.1 File hors ligne (T6-04, TD-13)

- `FileHorsLigne` (coeur sans navigateur, dependances injectees) remplace la classe de `offline.ts` ; l'API publique (`offlineManager`, `saisirHorsLigne`, `etatHorsLigne`) est inchangee pour ses appelants (`Fiches/SaisiesFiche.tsx`).
- Une operation est ecrite dans IndexedDB **avant** d'etre annoncee « en file » : une fermeture du navigateur juste apres ne la perd pas.
- Reprise : les cles `sigtb_offline_queue_v3` et `v2` sont ecrites dans IndexedDB puis effacees ; une erreur d'ecriture laisse les cles intactes (nouvel essai au chargement suivant). Les elements repris n'ont pas de compte : ils sont rattaches au premier compte qui se connecte (comportement anterieur : file liee a aucun compte).
- Compte : suivi par `onAuthStateChange`. Seul le compte auteur voit et envoie ses operations ; la porte `synchroniser_saisies_mobile` attribue l'operation a `auth.uid()`, donc envoyer la file d'un autre compte l'aurait mal attribuee (risque supprime). A la deconnexion, la file reste sur le poste, invisible ; le panneau indique « N saisie(s) non envoyee(s) d'un autre compte restent sur ce poste ».
- Chiffrement de la file (mentionne par TD-13) : **non fait**. Une cle WebCrypto non extractible serait stockee dans la meme base IndexedDB que la file et ne protegerait pas d'une copie du profil ; la protection utile est le chiffrement du disque de l'appareil et la deconnexion en fin de poste. Proposition en section 6.
- Repli : IndexedDB indisponible, la file vit dans `localStorage` (comportement anterieur) ; le panneau affiche le stockage utilise.
- Diagnostic dans le panneau : derniere synchronisation du compte sur ce poste, stockage de la file.

### 2.2 Service worker et mise a jour (T6-02, T6-03)

- `public/sw.js` est un modele : `vite build` y injecte `VERSION` (empreinte du contenu) et `PRECACHE` (tous les fichiers du build sauf `sw.js`, cartes de source et `/aide/`). Le cache `sigtb-coquille-<version>` et la version precedente sont conserves (un onglet ancien retrouve ses morceaux charges en differe), les autres supprimes.
- La coquille precachee n'est jamais remplacee par une version plus recente que ses fichiers (correction d'un risque de l'ancien code, qui ecrasait `/` par la page du reseau a chaque navigation).
- Exclusions inchangees et elargies a `/pg/` : `/rest/`, `/auth/`, `/storage/`, `/functions/`, `/realtime/`, `/graphql/`, autres origines (tuiles), requetes autres que GET.
- `vite:preloadError` ne recharge plus la page hors connexion (le rechargement la vidait sans pouvoir la recharger).
- Saisie a mettre en file mais stockage local en echec : la saisie est rendue avec l'erreur « NON enregistree sur ce poste » (auparavant, la file restait en memoire seulement, sans le dire).
- `enregistrerServiceWorker` (production) verifie une mise a jour toutes les 30 min et au retour du focus ; le rechargement n'a lieu qu'apres clic sur « Recharger » (message `SKIP_WAITING`, puis `controllerchange`).

### 2.3 Android

- `testDebugUnitTest assembleDebug` vert (avant et apres modification). 43 tests JVM, 0 echec (37 existants + 6 de la synthese).
- APK de debug : `android/app/build/outputs/apk/debug/app-debug.apk`, 30 264 191 octets, SHA-256 `695dbc4f41f4c2c089724c9f1d733d48ebfa8adcfaf45ee46821580e90c42e2f`, signe par le certificat « CN=Android Debug » (verifie par `apksigner verify`). Non commite, non installe.
- Commande : `cd android; .\construire-apk-debug.ps1 [-AnonKey <cle anon publique>] [-Url <serveur>]` (cree `local.properties` local si absent, regle `TMP`, `TEMP`, `GRADLE_OPTS`, lance tests et assemblage, verifie la signature, affiche taille et empreinte).
- Synthese du diagnostic : trois voyants (synchronisation, file en attente, GPS) calcules par `Diagnostic.synthese`, fonction pure ; une information absente est dite « jamais » ou « aucune », jamais remplacee. Seuils d'affichage : 15 min et 1 h sans envoi avec file non vide, position ancienne a 5 min.

## 3. Verifications

| Controle | Resultat |
|---|---|
| `npx tsc --noEmit -p tsconfig.app.json` | 0 erreur |
| `bash scripts/ci-qualite.sh` | 0 erreur typecheck, 0 erreur lint, 15 avertissements (baseline 15), ordre des migrations conforme |
| `npx vitest run` | 74 fichiers, 441 tests verts (+2 a faire, existants) ; dont 22 nouveaux (file, stockage, precache, mise a jour, liste blanche) et 1 d'attribution |
| E2E `hors-ligne.spec.ts` (4 tests : reprise IndexedDB et compte, bandeau hors connexion `setOffline`, coquille precachee servie hors ligne, manifeste) | 4 verts |
| E2E `hors-ligne`, `fiches`, `tableau-de-bord`, `connexion`, `stocks-carburant`, `flotte` (build de production servi par `vite preview`, service worker actif) | 18 verts. Un passage precedent, lance pendant la compilation Android, avait 2 echecs de delai (`fiches`, `hors-ligne`) : le second revelait un rechargement automatique hors connexion apres `vite:preloadError`, corrige (pas de rechargement sans reseau, `src/main.tsx`) |
| Android `gradlew.bat testDebugUnitTest assembleDebug` | BUILD SUCCESSFUL, 43 tests, 0 echec |

## 4. Bloque et non fait

| Point | Raison |
|---|---|
| T6-10 a T6-13 (13 tests sur tablette, ergonomie cabine, affectations, declarations et messages, MDM) | **BLOQUE PAR DEPENDANCE EXTERNE** : tablette reelle et outil MDM (KD-15, doc 23 A2, A4). Seuls les tests JVM sont possibles ; le natif reste « Developpe », jamais « termine » (D-150, critere A8). |
| Test de sortie 1 (installation Chrome Android, Edge Windows) | Verification manuelle sur appareil : a consigner a la recette. |
| T6-08 (8 tests de sortie contre une vraie base) | Depend de la pile jetable T3-13 ; les e2e de cette branche utilisent l'API simulee. |
| T6-05 copies de lecture datees par liste, T6-06 boutons « Necessite une connexion », T6-07 page des saisies hors ligne | Dependent de la table des routes (T4-01) et des composants `PageListe`, `PageAction` ; non touches pour ne pas croiser les lots paralleles. |
| T6-09 version minimale de l'appareil | Migration et pgTAP necessaires ; hors de ce perimetre (aucune migration). |
| T6-14 mise en service des tuiles | Procedure ecrite ; generation et deploiement apres accord (serveur partage, D-069). |
| Avertissement explicite sur la page de connexion apres deconnexion avec file non envoyee | Le panneau de la file l'annonce avant la deconnexion ; l'ecran de connexion n'est pas modifie. |

## 5. Risques et retour arriere

- Premier deploiement : les postes ayant l'ancien `sw.js` (avec `skipWaiting`) installent le nouveau, qui attend ; le bandeau « Nouvelle version disponible » apparait une fois. Aucune saisie perdue : la file est reprise de `localStorage`.
- Quota : le precache pese environ 3 Mo ; `navigator.storage.persist()` est demande pour eviter l'eviction de la file.
- Retour arriere : revert de la PR. La file deja migree dans IndexedDB n'est pas relue par l'ancien code : avant un revert en production, envoyer les files en attente (aucune n'existe tant qu'aucune saisie hors ligne reelle n'a eu lieu). Le service worker precedent se reinstalle par `sw.js` (meme URL) et nettoie les caches `sigtb-coquille-*`.

## 6. Decision proposee : D-198

> **D-198 (proposee, 2026-11-23, branche `transfo/t6-mobilite`, lot T6 ; non deployee). PWA hors ligne et diagnostic de la tablette.** (1) La file des saisies hors ligne de la PWA est stockee dans IndexedDB (`sigtb-hors-ligne`, API native, sans dependance), avec repli `localStorage` conserve jusqu'a la recette ; reprise automatique des files `localStorage` v3 et v2. (2) TD-13 applique : chaque operation porte le compte qui l'a saisie ; seul ce compte la voit et l'envoie ; a la deconnexion elle reste sur le poste et repart a la reconnexion du meme compte. Le chiffrement local n'est pas mis en oeuvre (cle stockee sur le meme appareil, sans gain reel) ; la protection repose sur le chiffrement du disque des appareils et la deconnexion en fin de poste. (3) Service worker maison etendu (TD-06) : precache versionne de tout le build injecte par un plugin Vite sans dependance ; aucune donnee ni tuile en cache ; mise a jour proposee, jamais imposee. (4) Hors connexion, un bandeau date les donnees affichees (dernier contact avec le serveur) : aucune copie presentee comme actuelle. (5) Liste blanche locale = `sync_operations_autorisees` (9 fonctions), verifiee par un test qui relit les migrations. (6) Fond de carte du site : procedure des tuiles raster generees depuis OSM (ODbL, attribution conservee) et servies par le Caddy existant, documentee dans `docs/SIGTB_CARTES_TUILES_SITE.md`, non deployee. (7) Android : APK de debug par `android/construire-apk-debug.ps1` ; synthese du diagnostic (synchronisation, file, GPS) sans changement de protocole. Les tickets tablette et MDM (T6-10 a T6-13) restent bloques par dependance externe (KD-15).
