# Lot T6. Mobilite : PWA, tablette, cartes du site

Redige le 2026-11-23 (`date -u`), commit `2118f4f`. Sources : doc 33 (T6), doc 22 (PWA), doc 23 (Android), doc 29 (cartographie), `docs/SIGTB_OFFLINE_SYNC_SPEC.md`, `docs/SIGTB_API_CONTRACTS.md` (contrat 6). Conventions : voir `T0_FONDATIONS.md`.

## 1. Objectif

Le terrain est utilisable sans reseau : la PWA conserve les saisies autorisees hors connexion dans IndexedDB et les envoie sans doublon ; l'application native SIGTB Terrain sort de son lot 3 sur une tablette reelle ; les cartes du site sont servies par le serveur de KOGON, sans tuiles publiques en exploitation.

## 2. Perimetre et hors perimetre

| Perimetre | Hors perimetre |
|---|---|
| PWA : manifeste, service worker maison etendu (precache versionne), mise a jour proposee, IndexedDB, copies de lecture datees, liste blanche alignee, verrou entre onglets, page des saisies hors ligne, tests de sortie 1 a 8 (doc 22) ; Android : A-1 a A-5 du doc 23, MDM et diagnostic ; tuiles raster du site sur le Caddy existant | Capacitor (rejete, doc 23) ; Web Push (KD-14 : non) ; cartes hors ligne dans la tablette (A3 : non par defaut, ticket conditionnel T6-15) ; boitiers et capteurs (T7) ; OSRM ou Valhalla (T7) |

## 3. Decisions KOGON prealables

| Decision | Tickets | Comportement par defaut |
|---|---|---|
| KD-15 Tablette de test et MDM (doc 23 A4) | T6-10 a T6-13 | Sans tablette : tickets Android developpes et testes en JVM, jamais "termines" (D-150, critere A8) |
| Architecture hybride (doc 23 A1 ; registre : TD-05) | tous | PWA partout, natif pour la tablette du camion |
| Outil MDM (doc 23 A2, absente du registre KD) | T6-13 | APK signe pour le pilote, reglages a la main par le chef de parc ; MDM apres la recette tablette |
| Cartes hors ligne dans la tablette (doc 23 A3, absente du registre KD) | T6-15 | Non : la tablette n'affiche pas de carte |
| Service worker maison ou vite-plugin-pwa (doc 22 P1 ; registre : TD-06) | T6-02 | Maison etendu, sans dependance |
| KD-14 Web Push | T6-03 | Non : notification systeme seulement application ouverte |
| Comportement a la deconnexion (doc 22 test 7, "decision P3" non decrite dans la section 13) | T6-04 | File non envoyee conservee avec avertissement explicite ; copies de lecture et brouillons effaces |
| Image aerienne du site (doc 29) | T6-14 | Tuiles generees depuis OSM seul (ODbL, attribution), sans fond aerien |
| Procedure du serveur partage (D-069) | T6-14 | Copie de la configuration, test de syntaxe, verification des autres sites, retour immediat |

## 4. Tickets

### T6-01. Manifeste cible

| Champ | Contenu |
|---|---|
| Description | Completer `public/manifest.webmanifest` selon le doc 22 section 2 (nom, icones, `start_url`, `display`, couleurs alignees sur les tokens du doc 18). |
| Fichiers | `public/manifest.webmanifest`, `index.html` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Installation |
| Droits | Sans objet |
| Acceptation | Test de sortie 1 (installation Chrome Android et Edge Windows) |
| Tests | Verification manuelle consignee ; Lighthouse local si disponible sans dependance |
| Dependances | T4-13 |
| Estimation, risque | S ; nul |
| Retour arriere | Revert |

### T6-02. Service worker maison etendu, precache versionne (TD-06)

| Champ | Contenu |
|---|---|
| Description | `public/sw.js` est partiel. Precache versionne de la coquille et des morceaux produits par `vite build` (liste generee par un script de construction sans dependance), strategies de cache du doc 22 section 5, nettoyage des anciennes versions ; navigation hors ligne servie par la coquille (comportement actuel conserve). |
| Fichiers | `public/sw.js`, A CREER `scripts/generer-precache.mjs` (ou equivalent), `package.json` (etape de build) |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Toutes |
| Droits | Sans objet |
| Acceptation | Test de sortie 2 ; aucune reponse d'API mise en cache sans regle explicite |
| Tests | E2E Playwright `context.setOffline(true)` |
| Dependances | T4-06 (mode historique) |
| Estimation, risque | M ; cache perime (controle par version) |
| Retour arriere | Version precedente de `sw.js` avec desinscription propre |

### T6-03. Mise a jour proposee

| Champ | Contenu |
|---|---|
| Description | Bandeau "Nouvelle version disponible" sans rechargement force ; saisie en cours conservee (doc 22 section 6). |
| Fichiers | `public/sw.js`, `src/components/Offline/` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | En-tete |
| Droits | Sans objet |
| Acceptation | Test de sortie 6 |
| Tests | E2E deux builds successifs |
| Dependances | T6-02 |
| Estimation, risque | S ; nul |
| Retour arriere | Revert |

### T6-04. IndexedDB pour la file et les brouillons

| Champ | Contenu |
|---|---|
| Description | `src/lib/offline.ts` stocke la file dans `localStorage` (l. 65, 128). Passer a IndexedDB (sans dependance) : file des operations, brouillons locaux des formulaires longs toutes les 10 s et a la sortie (doc 20 section 2.4), migration transparente de l'ancienne cle ; effacement a la deconnexion selon le defaut ci-dessus. |
| Fichiers | `src/lib/offline.ts`, `src/lib/accusesSync.ts`, `src/components/ui/PageFormulaire.tsx` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Formulaires FR, FP, FC, facture, contrat, inventaire |
| Droits | Sans objet |
| Acceptation | Tests de sortie 3 et 7 ; une file existante en `localStorage` est reprise sans perte |
| Tests | vitest (avec IndexedDB simulee en memoire, sans dependance si possible ; sinon decision) ; E2E |
| Dependances | T6-02 |
| Estimation, risque | L ; perte de saisie en cas d'erreur de migration (reprise testee) |
| Retour arriere | Revenir a `localStorage` (code conserve derriere une option jusqu'a la recette) |

### T6-05. Copies de lecture datees

| Champ | Contenu |
|---|---|
| Description | Liste et fiche affichent la derniere copie avec la mention "Copie du JJ/MM HH:MM, hors ligne" (doc 22 section 8.2, doc 20 section 2.2) ; perimetre limite aux listes declarees "hors ligne" dans la table des routes (T4-01). |
| Fichiers | `src/components/ui/PageListe.tsx`, `src/components/ui/PageDetail.tsx`, `src/routes/catalogue.ts` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Routes marquees hors ligne |
| Droits | La copie n'est jamais partagee entre comptes |
| Acceptation | Test de sortie 2 (copie datee) ; une donnee copiee n'est jamais presentee comme actuelle |
| Tests | E2E |
| Dependances | T6-04, T4-01 |
| Estimation, risque | M ; donnees personnelles sur l'appareil (effacement a la deconnexion) |
| Retour arriere | Revert |

### T6-06. Liste blanche alignee et boutons dependant du reseau

| Champ | Contenu |
|---|---|
| Description | La copie locale `LISTE_BLANCHE_INITIALE` (`src/lib/offline.ts` l. 45) ne contient pas `declarer_evenement_terrain`, `declarer_pause`, `declarer_arrivee` (doc 22 section 9) ; les aligner sur `sync_operations_autorisees`. Hors ligne, tout bouton de decision (validation, signature, emission, encaissement, cloture, affectation, droits) est desactive avec "Necessite une connexion". |
| Fichiers | `src/lib/offline.ts`, `src/components/ui/PageAction.tsx` |
| SQL | Lecture `sync_operations_autorisees` |
| Migration | Aucune |
| Ecrans, routes | Toutes les actions |
| Droits | Sans objet |
| Acceptation | Copie locale = liste serveur au moment du build (test) |
| Tests | vitest |
| Dependances | T6-04 |
| Estimation, risque | S ; nul |
| Retour arriere | Revert |

### T6-07. Synchronisation et page des saisies hors ligne

| Champ | Contenu |
|---|---|
| Description | Lots de 50, declencheurs (retour du reseau, 30 s, focus, manuel), verrou entre onglets (`navigator.locks` ou jeton IndexedDB), interpretation des accuses (`interpreterAccuse`, existant) ; page `/mon-travail/saisies-hors-ligne` : file, filtres par etat, conflits `a_arbitrer` cote a cote, corriger (nouveau `client_id`) ou retirer, export pour le support (doc 22 sections 10 et 11). |
| Fichiers | `src/lib/offline.ts`, `src/lib/accusesSync.ts`, `src/components/Offline/OfflineIndicator.tsx`, A CREER `src/components/Offline/SaisiesHorsLigneView.tsx` |
| SQL | `synchroniser_saisies_mobile` (inchangee) |
| Migration | Aucune |
| Ecrans, routes | `/mon-travail/saisies-hors-ligne` |
| Droits | Compte connecte, ses propres saisies |
| Acceptation | Tests de sortie 4, 5 et 8 |
| Tests | vitest `accusesSync.test.ts` ; E2E contre la pile reelle (T3-13) |
| Dependances | T6-04, T4-08 |
| Estimation, risque | M ; aucun ecrasement silencieux |
| Retour arriere | Revert |

### T6-08. Tests de sortie PWA contre une vraie base

| Champ | Contenu |
|---|---|
| Description | Automatiser les huit tests de sortie du doc 22 section 12 avec Playwright (`setOffline`) sur la pile complete jetable de T3-13 ; conflit simultane PWA et appareil sur le meme voyage en scenario pgTAP a deux sessions (doc 32 section 4). |
| Fichiers | A CREER `e2e/reel/hors-ligne.spec.ts` |
| SQL | `synchroniser_saisies_mobile`, `appareil_synchroniser` |
| Migration | Aucune |
| Ecrans, routes | Saisie FR, FP, FC |
| Droits | Comptes de test de la base jetable |
| Acceptation | 8 tests verts, rapport joint |
| Tests | Le fichier ; pgTAP `120_t6_conflits_sync.test.sql` |
| Dependances | T6-07, T3-13 |
| Estimation, risque | M ; nul |
| Retour arriere | Sans objet |

### T6-09. Diagnostic des appareils dans la PWA

| Champ | Contenu |
|---|---|
| Description | Vue "Appareils" enrichie : derniere communication, batterie, version, erreurs, refus (T0-09), niveau `ancien` si silence ; version minimale de l'application controlee par le serveur (parametre a fixer, aucune valeur par defaut). |
| Fichiers | `src/components/Appareils/` |
| SQL | Lecture `v_appareils`, `appareils_refus` ; parametre de version minimale A CREER dans `settings`, lu par `appareil_etat_service` (existante) ou `appareil_parametre` (existante) |
| Migration | `20261216100000_t6_version_minimale_appareil.sql` |
| Ecrans, routes | `/flotte/appareils/:id` |
| Droits | `vehicles` |
| Acceptation | Un appareil sous la version minimale recoit un refus explicite et journalise |
| Tests | pgTAP `121_t6_version_appareil.test.sql` |
| Dependances | T0-09 |
| Estimation, risque | S ; nul |
| Retour arriere | Parametre vide = aucun controle |

### T6-10. Android A-1 : sortie du lot 3 sur tablette reelle (KD-15)

| Champ | Contenu |
|---|---|
| Description | Executer les 13 tests sur tablette reelle de la spec (doc 23 section 5, A-1) : service ouvert par code chauffeur (D-157), politique D-151, file Room, WorkManager, reprise apres redemarrage, batterie sur un poste complet, Keystore. |
| Fichiers | `android/` (corrections constatees seulement) |
| SQL | `appareil_envoyer_positions`, `appareil_synchroniser` (inchangees) |
| Migration | Aucune |
| Ecrans, routes | Application SIGTB Terrain |
| Droits | Appareil enregistre, chauffeur avec note de geolocalisation signee |
| Acceptation | 13 tests consignes avec mesures ; aucune position interpolee |
| Tests | Tests instrumentes ajoutes au besoin ; 37 tests JVM verts |
| Dependances | KD-15 ; T0-09 |
| Estimation, risque | M ; bloque sans tablette |
| Retour arriere | APK precedent (meme cle, `versionCode` croissant) |

### T6-11. Android A-2 : ergonomie cabine

| Champ | Contenu |
|---|---|
| Description | Theme Compose aligne sur les tokens du doc 18 (couleur d'action, semantiques), texte 18 px et plus, boutons de declaration 64 px, mode plein soleil. |
| Fichiers | `android/app/src/main/java/gn/sigtb/terrain/` (paquet d'interface) |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Application SIGTB Terrain |
| Droits | Sans objet |
| Acceptation | Essai en cabine par un chauffeur, constat consigne |
| Tests | Tests d'interface Compose si presents |
| Dependances | T6-10, T4-13 |
| Estimation, risque | M ; faible |
| Retour arriere | APK precedent |

### T6-12. Android A-3 : affectations recues RI

| Champ | Contenu |
|---|---|
| Description | Voyage courant et suivant lus par une fonction d'appareil (contrat 6 de `docs/SIGTB_API_CONTRACTS.md`), perimetre de l'appareil (site, camion associe a l'instant), jamais d'ecriture. |
| Fichiers | `android/app/src/main/java/gn/sigtb/terrain/reseau/Routes.kt`, ecran d'affectation a creer dans l'application |
| SQL | A CREER `appareil_affectations_courantes(p_jeton text)` (`SECURITY DEFINER`, controle du jeton hache comme les autres fonctions d'appareil) ; lectures `trips`, `appareils_associations` |
| Migration | `20261216090000_t6_appareil_affectations.sql` |
| Ecrans, routes | Application SIGTB Terrain |
| Droits | Jeton d'appareil ; liste blanche `anon` du test 91 mise a jour avec decision citee |
| Acceptation | Un appareil ne voit que les voyages du camion qui lui est associe a l'instant |
| Tests | pgTAP 120 (partie isolation) ; tests JVM d'analyse des reponses |
| Dependances | T6-10 ; T0-11 |
| Estimation, risque | M ; securite (revue independante) |
| Retour arriere | `REVOKE` de la fonction ; APK precedent |

### T6-13. Android A-4 et A-5 : declarations d'etape et messages du dispatcher ; MDM

| Champ | Contenu |
|---|---|
| Description | Declarer depart, arrivee au chargement, charge, arrivee au dechargement comme indices soumis a validation (jamais des transitions directes, D-138) via `declarer_evenement_terrain` ; messages du dispatcher par interrogation periodique avec accuse de lecture ; preparation du passage au MDM (doc 23 section 7). |
| Fichiers | `android/` |
| SQL | `declarer_evenement_terrain`, `declarer_arrivee`, `declarer_pause` (existantes) |
| Migration | Aucune |
| Ecrans, routes | Application ; `/operations/evenements` cote web |
| Droits | Jeton d'appareil |
| Acceptation | Une declaration n'avance jamais `trips.etat` ; elle apparait dans les evenements terrain a qualifier |
| Tests | pgTAP 120 (declaration sans transition) |
| Dependances | T6-12 ; outil MDM (A2) pour la partie MDM |
| Estimation, risque | M ; faible |
| Retour arriere | APK precedent |

### T6-14. Tuiles raster du site sur le serveur de KOGON

| Champ | Contenu |
|---|---|
| Description | Generer une fois un extrait raster limite (zone du site et trajets vers CBG) depuis OSM (ODbL, attribution conservee), le servir en fichiers statiques par le Caddy existant, pointer `VITE_CARTE_TUILES_URL` dessus ; `urlTuiles` (`src/components/Carte/carte.ts`) deja en place. Fond aerien seulement si KOGON fournit une image et sa licence. |
| Fichiers | `deploy/vps/sigtb.caddy`, `.env` du serveur (variable publique `VITE_*` seulement), `src/components/Carte/carte.ts` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Toutes les cartes |
| Droits | Sans objet |
| Acceptation | Aucune requete vers les tuiles publiques OSM en exploitation (onglet reseau) ; attribution visible ; autres sites du serveur inchanges |
| Tests | vitest `carte.test.ts` ; E2E carte |
| Dependances | T4-19 ; procedure D-069 |
| Estimation, risque | M ; volume a mesurer a la generation |
| Retour arriere | Variable vide = tuiles par defaut ; configuration Caddy restauree |

### T6-15. Cartes hors ligne dans la tablette (conditionnel, A3)

| Champ | Contenu |
|---|---|
| Description | Seulement si A3 est accepte : MBTiles raster du site embarque, bibliotheque choisie apres essai (osmdroid ou MapLibre Native, decision de dependance a consigner). Non planifie par defaut. |
| Fichiers | `android/` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Application |
| Droits | Sans objet |
| Acceptation | Carte affichee en mode avion avec position et heure de capture |
| Tests | Test sur tablette |
| Dependances | A3 ; T6-14 |
| Estimation, risque | L ; dependance nouvelle |
| Retour arriere | APK precedent |

## 5. Ordre et dependances

```mermaid
flowchart LR
  T4[Lot T4] --> A[T6-01 manifeste]
  T4 --> B[T6-02 service worker] --> C[T6-03 mise a jour]
  B --> D[T6-04 IndexedDB] --> E[T6-05 copies]
  D --> F[T6-06 liste blanche]
  D --> G[T6-07 synchronisation] --> H[T6-08 tests de sortie]
  T0[Lot T0] --> I[T6-09 diagnostic]
  KD15[KD-15 tablette] --> J[T6-10 A-1] --> K[T6-11 A-2]
  J --> L[T6-12 A-3] --> M[T6-13 A-4 A-5]
  T4 --> N[T6-14 tuiles du site] --> O[T6-15 cartes tablette, conditionnel]
```

## 6. Synthese

| Tickets | Estimation | Migrations proposees | pgTAP |
|---|---|---|---|
| 15 dont 1 conditionnel (S x 4, M x 9, L x 2) | 43 a 73 jours (37 a 63 sans T6-15) | `20261216090000_t6_appareil_affectations.sql`, `20261216100000_t6_version_minimale_appareil.sql` | 120, 121 |

## 7. Definition de termine du lot

1. Les huit tests de sortie PWA sont verts contre une vraie base (T6-08).
2. Aucune saisie n'est perdue a la fermeture du navigateur ni dupliquee au renvoi (`client_id`).
3. L'application native a passe ses 13 tests sur tablette reelle ; sans tablette, le lot est declare "Teste" pour la PWA et "Developpe" pour le natif, jamais "termine".
4. Plus aucune tuile publique OSM en exploitation ; procedure du serveur partage consignee.
5. Aucune nouvelle dependance sans decision consignee (T6-15 seulement si A3).
