# 22. Specifications PWA

Groupe E. Base : commit `ea79b53`. La PWA sert les usages generaux (bureau, salle de controle, atelier, bureau de site, consultation sur smartphone). Le terrain embarque (chauffeur, collecte GPS en arriere-plan) releve de l'application native (doc 23).

## 1. Constat

| Element | Etat constate | Preuve | Statut |
|---|---|---|---|
| Manifeste | `name`, `short_name`, `lang: fr`, `start_url: /`, `display: standalone`, couleurs `#1a1411`, **une seule icone SVG** (`/favicon.svg`, `sizes: any`) | `public/manifest.webmanifest` | EXISTANT MAIS INCOMPLET (pas d'icones PNG 192 et 512, pas d'icone masquable, pas de captures, pas de raccourcis) |
| Service worker | Maison, cache `sigtb-coquille-v1` : navigation reseau d'abord avec copie de `/` en secours ; `/assets/` empreintes en cache a la demande ; jamais `/rest/`, `/auth/`, `/storage/`, `/functions/`, `/realtime/`, `/graphql/`, ni requete autre que GET ou d'une autre origine | `public/sw.js`, D-154 | EXISTANT ET FONCTIONNEL (coquille seulement) |
| Enregistrement | Production seulement, echec silencieux | `src/main.tsx` | EXISTANT ET FONCTIONNEL |
| Mise a jour | `skipWaiting` + `clients.claim` a l'installation : la nouvelle version prend la main sans prevenir ; `vite:preloadError` recharge une fois si un fichier de l'ancienne version manque | `public/sw.js`, `src/lib/rechargementModule.ts` | A REFACTORISER (un formulaire en cours peut etre perdu par un rechargement) |
| En-tetes serveur | `/assets/*` immuable un an ; reste `no-cache` (donc `sw.js` et `index.html` toujours revalides) ; repli `try_files {path} /index.html` | `deploy/vps/sigtb.caddy` | EXISTANT ET FONCTIONNEL |
| File hors ligne | `localStorage` (`sigtb_offline_queue_v3`), lots de 50 vers `synchroniser_saisies_mobile`, retrait seulement sur accuse `accepte`, etats `en_attente`, `envoye`, `refuse`, `a_arbitrer` ; nouvel essai toutes les 30 s et au retour du reseau | `src/lib/offline.ts`, `src/lib/accusesSync.ts` | EXISTANT ET FONCTIONNEL (stockage a remplacer) |
| Indicateur | Etats honnetes, jamais « synchronise » ; retrait manuel d'une saisie refusee (`window.confirm`) | `Offline/OfflineIndicator.tsx` | EXISTANT ET FONCTIONNEL (emplacement a revoir, doc 21) |
| Lecture hors ligne | Aucune : sans reseau, les ecrans n'ont pas de donnees | `sw.js` (exclusion de `/rest/`) | MANQUANT |
| Notifications systeme | Aucune | | MANQUANT |
| Tests | Non teste sur tablette (D-154 section 12) | | A TESTER |

## 2. Manifeste cible

| Champ | Valeur | Justification |
|---|---|---|
| `id` | `/` | Identite stable de l'application installee |
| `name` / `short_name` | « SIGTB, transport de bauxite » / « SIGTB » (actuels) | D-018 : nom du produit seul |
| `start_url` | `/mon-travail?source=pwa` (ou `/#/mon-travail` tant que le mode fragment est garde) | Arrivee sur l'espace personnel |
| `scope` | `/` | |
| `display` | `standalone` ; `display_override: ["standalone"]` | |
| `orientation` | absent (libre : tablette en paysage au bureau, portrait en atelier) | |
| `background_color` / `theme_color` | `#1a1411` (actuels) ; `theme_color` clair `#faf6f2` par `<meta name="theme-color" media="(prefers-color-scheme: light)">` si le mode clair de la barre est souhaite | |
| `icons` | SVG actuel + PNG 192 et 512 (`purpose: any`) + PNG 512 `purpose: maskable` (zone sure de 80 %) + 180 px pour iOS (`apple-touch-icon` dans `index.html`) | Plusieurs navigateurs et lanceurs Android exigent des PNG ; a produire depuis `Brand/` (embleme) |
| `shortcuts` | Mon travail, Validations, Scanner une fiche, Nouveau plein | Appui long sur l'icone |
| `screenshots` | 1 large et 1 etroite, ecrans sans donnees reelles (libelles « EXEMPLE ») | Fenetre d'installation enrichie |
| `categories` | `["business", "productivity"]` | |

## 3. Installation

- Pas de bandeau d'installation intrusif. Une entree « Installer l'application » dans le menu utilisateur, visible quand l'evenement `beforeinstallprompt` est disponible (Chromium, dont Android) ; sur iOS, une page d'aide (Partager, « Sur l'ecran d'accueil »).
- Parc cible : les postes du bureau et les tablettes d'atelier et de bureau de site ; les tablettes des camions utilisent l'application native (doc 23), pas la PWA.
- Gestion de flotte (MDM, si retenu pour les tablettes, doc 23) : la PWA peut etre poussee comme raccourci web gere ; a confirmer selon l'outil choisi.

## 4. Service worker : options

| Critere | Maison ameliore (recommande) | vite-plugin-pwa + Workbox |
|---|---|---|
| Dependance | Aucune | Dependance de construction (non UI) ; derogation a trancher |
| Liste de pre-cache | Generee apres `vite build` par un petit script lisant `dist/.vite/manifest.json` (option Vite `build.manifest: true`) et ecrivant `sw.js` avec la liste et une version | Generee automatiquement |
| Strategies (reseau d'abord, cache d'abord, revalidation) | A ecrire (le code actuel en contient deja deux) | Fournies |
| File de rejeu en arriere-plan | Pas utile : la file metier est dans l'application (`offline.ts`) et doit le rester, car elle interprete les accuses par ligne (D-154) | `workbox-background-sync` rejoue des requetes HTTP brutes sans comprendre les accuses : **inadapte** a la porte unique |
| Mise a jour controlee | A ecrire (section 6) | Assistant fourni |
| Risque | Petit code maison a tester | Configuration opaque, montees de version |
| Coherence avec D-154 (« jamais de donnee en cache comme actuelle ») | Totale, regle ecrite dans le code | A garantir par configuration |

Recommandation : **garder le service worker maison** (D-154) et l'etendre : pre-cache versionne de la coquille complete (toutes les routes chargees en differe, pour que la navigation hors ligne vers une page jamais ouverte fonctionne), mise a jour controlee, aucune mise en cache de donnees par le service worker. La lecture hors ligne passe par IndexedDB, sous le controle de l'application, ou chaque donnee porte son heure de copie (section 8). vite-plugin-pwa n'apporte pas l'essentiel (la file metier) et ajoute une dependance : non retenu, sauf decision contraire (P1).

## 5. Strategies de cache

| Ressource | Strategie | Cache |
|---|---|---|
| Navigation (toute adresse de l'interface) | Reseau d'abord, delai 4 s, puis coquille `index.html` en cache | `sigtb-coquille-<version>` |
| `/assets/*` (empreintes) | Pre-cache a l'installation, puis cache d'abord (immuables) | `sigtb-coquille-<version>` |
| `/favicon.svg`, icones, manifeste | Pre-cache | idem |
| `/aide/*` (pages d'aide statiques) | Revalidation en arriere-plan (cache servi, mise a jour pour la prochaine fois) | `sigtb-aide` |
| Tuiles de carte (OpenStreetMap ou autre fournisseur) | Non mises en cache par defaut (conditions d'usage du fournisseur, volume) ; cartes hors ligne : application native seulement, et sur decision | aucun |
| `/rest/`, `/auth/`, `/storage/`, `/functions/`, `/realtime/`, `/pg/`, `/graphql/` | **Jamais** (actuel) | aucun |
| Requetes autres que GET, autres origines | **Jamais** (actuel) | aucun |

Nettoyage : a l'activation, suppression des caches `sigtb-coquille-*` d'une autre version (actuel). Quota : la coquille pese quelques megaoctets ; demander `navigator.storage.persist()` sur les postes installes pour eviter l'eviction de la file et des copies.

## 6. Mise a jour

1. Le nouveau `sw.js` s'installe en arriere-plan et **attend** (retrait du `skipWaiting` automatique).
2. L'application detecte l'attente (`registration.waiting`) et affiche un bandeau `info` : « Nouvelle version disponible. [Recharger] ». Si une page de formulaire est modifiee ou si la file contient des saisies `envoye`, le bandeau dit « Rechargez apres avoir enregistre » et le bouton est desactive tant que la garde de sortie est active.
3. Sur clic : message `SKIP_WAITING` au service worker, puis rechargement a l'evenement `controllerchange`.
4. Version minimale : si le serveur annonce une version minimale (fichier `version.json` sans cache, ou reglage serveur), une version trop ancienne bloque les ecritures avec un bandeau `danger` jusqu'au rechargement (evite d'envoyer a une fonction serveur dont la signature a change). La file locale est conservee a travers la mise a jour.
5. `rechargerApresEchecModule` (actuel) reste le filet pour les onglets sans service worker.

## 7. Notifications

| Niveau | Mecanisme | Condition |
|---|---|---|
| Dans l'application | Compteurs et panneau (doc 19) ; lecture periodique de 60 s | Toujours |
| Systeme, application ouverte ou en arriere-plan recent | API `Notification` declenchee par l'application a la lecture d'une alerte `critique` | Permission accordee par l'utilisateur (demande au premier besoin, jamais au chargement) |
| Systeme, application fermee (Web Push) | Service worker `push`, cles VAPID, envoi par une fonction serveur ; transit par le service de push du navigateur (service tiers du fournisseur du navigateur) | **DECISION A DEMANDER** (P2) : integration externe au sens du mandat ; sur iOS, seulement pour une PWA installee et versions recentes |

Contenu d'une notification systeme : type et reference seulement (« Alerte critique : immobilisation CAM-... »), jamais de montant ni de donnee personnelle ; le clic ouvre la route du dossier.

## 8. Stockage local

### 8.1 IndexedDB a la place de localStorage

`localStorage` est synchrone, limite (quelques Mo), sans transaction : une file de saisies de fiches avec photos ne peut pas y vivre. Cible : IndexedDB par l'API native, enveloppe maison de quelques fonctions (`ouvrir`, `lire`, `ecrire`, `transaction`), sans dependance ; tests vitest avec une implementation en memoire.

| Magasin | Cle | Contenu | Duree de vie |
|---|---|---|---|
| `file` | `client_id` | Operation (fonction, args, capture_le, statut, motif, essais) ; reprise de `sigtb_offline_queue_v3` au premier lancement | Jusqu'a l'accuse `accepte` ou le retrait manuel |
| `pieces` | `client_id` de piece | Fichier (Blob compresse), empreinte SHA-256, objet rattache | Jusqu'a la confirmation de la piece |
| `brouillons` | route | Valeurs d'un formulaire long, heure | 7 jours ou envoi |
| `lecture` | `table:cle` | Copie de lecture (referentiels, objets ouverts) avec `copie_le` et identifiant de l'utilisateur | Selon table (8.2) ; effacee a la deconnexion |
| `meta` | cle | Liste blanche (`sync_operations_autorisees`), version, utilisateur courant | |

### 8.2 Copies de lecture (hors ligne)

| Donnee | Rafraichie | Usage hors ligne |
|---|---|---|
| Referentiels : engins, chauffeurs, sites, shifts, types de fiches, tolerances | A la connexion et toutes les heures | Listes de choix des formulaires autorises hors ligne |
| Fiches de mon poste en cours (FR, FP, FC) et leurs lignes deja saisies | A l'ouverture | Continuer une saisie |
| 50 derniers objets ouverts | A l'ouverture | Consultation, marquee « copie du JJ/MM HH:MM » (niveau `ancien`) |
| Indicateurs, Command Center, carte | Jamais copies | Ecran « Necessite une connexion », pour ne jamais montrer un chiffre ancien comme actuel |

Securite : les copies sont lisibles par quiconque utilise la session du navigateur ; elles sont effacees a la deconnexion et a l'expiration de session, limitees au perimetre RLS du compte (elles viennent de requetes faites sous sa session), et ne contiennent ni montants de factures ni donnees RH. Poste partage : deconnexion obligatoire en fin de shift (rappel dans la page de cloture du poste).

## 9. Operations autorisees hors connexion

Source de verite : la table serveur `sync_operations_autorisees` (D-154, D-159), lue par `offlineManager.chargerListeBlanche()` ; la copie locale `LISTE_BLANCHE_INITIALE` de `src/lib/offline.ts` ne sert qu'avant le premier chargement.

| Fonction (verifiee dans les migrations) | Famille | Regle de conflit | Emetteurs | Usage PWA |
|---|---|---|---|---|
| `saisir_ligne_rotation` (fiche FR) | cycle_fiches | arbitrage | compte | Agent de saisie |
| `saisir_pointage_fiche` (FP) | cycle_fiches | arbitrage | compte | Agent de saisie, atelier |
| `saisir_ligne_carburant` (FC) | cycle_fiches | arbitrage | compte | Logisticien a la cuve |
| `saisir_ligne_fiche` (FIMM, FRET, FM, FSEC, FACC, FINC, FENV) | declaration_terrain | arbitrage | compte | Atelier, HSE |
| `enregistrer_brouillon_fiche` | cycle_fiches | serveur_gagne | compte | Tous les saisissants |
| `saisir_releve_terrain_kogon` | declaration_terrain | arbitrage | compte | Releve de pesee KOGON |
| `declarer_evenement_terrain`, `declarer_pause`, `declarer_arrivee` | declaration_terrain | arbitrage | appareil et compte (`20261203110000_evenements_terrain.sql`) | Possibles depuis la PWA sous session ; usage principal : tablette native |

La copie locale initiale ne contient pas les trois dernieres fonctions : a aligner (sans effet tant que la liste serveur est chargee).

Tout le reste (validation, controle, emission de facture, signature, encaissement, cloture, affectation de dispatch, droits) **exige une connexion** : le bouton principal est desactive hors ligne avec le motif « Necessite une connexion : cette decision doit etre verifiee par le serveur au moment ou elle est prise ».

## 10. Synchronisation

Deux portes serveur, verifiees dans `supabase/migrations/20261203110000_evenements_terrain.sql` (l. 602 et 620), toutes deux `SECURITY DEFINER`, signature `(p_operations jsonb) RETURNS jsonb`, meme coeur de traitement :

| Porte | Authentification | Emetteur | Client |
|---|---|---|---|
| `synchroniser_saisies_mobile(p_operations)` | Session GoTrue d'un compte actif | `auteur:<uid>` (ou appareil si `sync_appareil_authentifie()` le resout) | **PWA** (`src/lib/offline.ts`) |
| `appareil_synchroniser(p_operations)` | Jeton d'appareil `X-SIGTB-Jeton`, sans session | `appareil:<id>` | Application Android (D-153, D-159) |

Regles de la PWA (conformes a `docs/SIGTB_OFFLINE_SYNC_SPEC.md`) :

1. Chaque operation recoit un `client_id` UUID v4 (`crypto.randomUUID`) a l'enregistrement local, jamais regenere pour un renvoi.
2. `capture_le` = heure du poste au moment de la saisie (ISO 8601 avec fuseau) ; l'ecart a l'heure du serveur est affiche au diagnostic si superieur a 2 min.
3. Envoi par lots de 50 (maximum serveur 200, corps limite a 1 Mo par Caddy) ; lots contenant des pieces : la declaration d'abord, la piece apres l'accuse (identifiant serveur requis).
4. Declencheurs : retour du reseau (`online`), toutes les 30 s s'il reste des operations (actuel), au retour du focus, et manuellement (« Envoyer maintenant »). Background Sync du service worker non utilise (non disponible partout, et la file doit interpreter les accuses dans l'application).
5. Verrou entre onglets : un seul onglet envoie (`navigator.locks` si disponible, sinon jeton dans IndexedDB avec expiration), pour eviter deux envois concurrents du meme lot (le serveur est idempotent, mais l'affichage serait trouble).
6. Interpretation des accuses : `interpreterAccuse` (actuel, teste).

Diagramme de synchronisation (ajout de la relecture du 2026-11-23 ; memes regles pour la porte `appareil_synchroniser` de l'application Android) :

```mermaid
sequenceDiagram
  participant U as Utilisateur
  participant F as File locale (IndexedDB)
  participant S as synchroniser_saisies_mobile
  participant M as Fonction metier (liste blanche)
  U->>F: saisie (client_id UUID v4, capture_le)
  F-->>U: etat "en attente"
  F->>S: lot (au plus 50 operations)
  S->>S: authentification, liste blanche, idempotence par client_id
  S->>M: appel de la fonction de saisie
  M-->>S: resultat ou refus metier
  S-->>F: accuse par operation (accepte, deja_recu, refuse, a_arbitrer)
  F-->>U: "confirmee par le serveur" ou motif a traiter
```

## 11. Conflits

| Accuse | Affichage | Action proposee |
|---|---|---|
| `accepte` | La saisie quitte la file ; compteur « acceptees par le serveur » de la session | aucune |
| `deja_recu` | Selon `statut_origine` | idem |
| `refuse` + `reessayable` | Reste « en attente », nouvel essai | aucune |
| `refuse` | Motif du serveur en clair (traduction des codes, doc 18 section 6.3), valeurs saisies visibles | « Corriger » ouvre le formulaire pre-rempli ; l'envoi corrige cree un **nouveau** `client_id` ; « Retirer » (confirmation) |
| `a_arbitrer` | Motif, valeurs saisies, etat serveur actuel lu a la demande (si connecte) cote a cote | Une personne decide : corriger (nouveau `client_id`) ou retirer ; jamais d'ecrasement silencieux |
| `serveur_gagne` (brouillon perime) | « La version du serveur est conservee » | Recharger la version serveur |

Page dediee : `/mon-travail/saisies-hors-ligne` (liste de la file, filtres par etat, export pour le support). L'indicateur de l'en-tete y mene.

## 12. Tests de sortie

| N° | Scenario | Attendu |
|---|---|---|
| 1 | Installation sur tablette Android (Chrome) et poste Windows (Edge) | Icone, ouverture en fenetre, `start_url` correcte |
| 2 | Coupure reseau, navigation vers une page jamais ouverte | Coquille servie, page affichee, donnees « necessite une connexion » ou copie datee |
| 3 | Saisie de 20 lignes FR hors ligne, fermeture du navigateur, reouverture, retour du reseau | File intacte, envoi, 20 accuses `accepte` |
| 4 | Reponse perdue (coupure pendant l'envoi) | Renvoi, `deja_recu`, aucun doublon en base |
| 5 | Conflit (fiche deja validee entre-temps) | `a_arbitrer`, motif affiche, rien d'ecrit |
| 6 | Deploiement d'une nouvelle version pendant une saisie | Bandeau, pas de rechargement force, saisie conservee |
| 7 | Deconnexion | Copies de lecture et brouillons effaces ; file non envoyee conservee avec avertissement explicite (decision P3) |
| 8 | Deux onglets ouverts | Un seul envoie |

## 13. Decisions a demander au proprietaire

| N° | Question | Option par defaut | Consequence |
|---|---|---|---|
| P1 | Service worker maison etendu (recommande) ou vite-plugin-pwa (dependance de construction) ? | Maison | Pas de dependance ; un script de construction a maintenir |
| P2 | Activer les notifications Web Push (passent par le service de push du navigateur) ? | Non ; notifications dans l'application et notification systeme application ouverte | Une alerte n'est vue qu'a l'ouverture de SIGTB |
| P3 | A la deconnexion, une file non envoyee est-elle conservee pour le meme compte ou effacee apres avertissement ? | Conservee (non chiffree), liee au compte ; renvoyee a la prochaine connexion du meme compte seulement | Pas de perte de saisie ; risque limite au poste |
