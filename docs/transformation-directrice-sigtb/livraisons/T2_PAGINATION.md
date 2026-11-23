# Livraison T2. Pagination serveur, avertissement de limite, code mort

Redige le 2026-11-23 (`date -u`), branche `transfo/t2-pagination` partie de `origin/main` `827e976`. Tickets : T2-17 (pagination, R-04), T2-19 (code mort, R-15), mesure du bundle (doc 25). Front seulement : aucune migration, aucun appel d'ecriture (`insert`, `update`, `rpc` d'ecriture) modifie. Etat atteint : **developpe et teste** (ni fusionne, ni deploye).

## 1. Ce qui change

### 1.1 `PageListe` en deux modes

| Mode | Declencheur | Comportement |
|---|---|---|
| Client (inchange) | prop `lignes` | Le module charge la liste ; filtre, tri et pagination dans le navigateur. **Nouveau** : si la lecture atteint `limite` (1 000 par defaut, plafond `PGRST_DB_MAX_ROWS`), un avertissement « Affichage limite aux N lignes les plus recentes : la liste peut etre incomplete » s'affiche. Plus de troncature silencieuse sur les 32 ecrans `PageListe`. |
| Serveur (nouveau) | prop `serveur` (`requete`, `definition`) | `PageListe` lit la page demandee : `.range()`, `count: 'exact'`, recherche (`.or` ilike entre guillemets), filtres (`.eq` ou fonction), tri (`.order`, tri par defaut en second). Total exact affiche (« 5 000 resultats », « 4 901 a 5 000 sur 5 000 »). Recherche differee de 300 ms, reponses perimees ignorees, page hors limites ramenee a la derniere page (y compris l'erreur PostgREST `PGRST103`). Export CSV par lots de 1 000 (plafond 50 000, annonce). Seuls les filtres et tris traduits en requete sont proposes. |

Fichiers : `src/components/ui/PageListe.tsx`, `src/components/ui/listeServeur.ts` (regles pures), `src/components/ui/requeteListe.ts` (requete de base, conversion de type unique), `src/components/ui/AvisLimite.tsx`, `src/components/ui/PageDetail.tsx` (`Relation` accepte `limite`).

L'etat reste porte par l'adresse (`?q=&f.statut=&tri=&sens=&page=&taille=`, doc 20) : un lien vers la page 50 fonctionne.

### 1.2 Listes migrees en pagination serveur

| Ecran | Table ou vue | Avant | Apres |
|---|---|---|---|
| Facturation (`invoices`) | `factures` | tout charge, tronque a 1 000 | page serveur ; compte « a signer » par requete `head` |
| Evenements terrain | `v_evenements_operationnels` | 500 plus recents, synthese calculee sur ces 500 | page serveur ; synthese par 4 comptes exacts du serveur ; types depuis `evenements_types` |
| Stocks magasin, onglet Mouvements | `stock_movements` | 300 derniers | page serveur ; contre-mouvements et lots lus pour la page affichee |

### 1.3 Listes lues en entier par lots (totaux justes)

| Ecran | Lecture | Raison |
|---|---|---|
| Distribution aux engins (pleins du mois) | `fuel_transactions` du mois, `fiches_carburant_lignes` du mois | les totaux (litres, cout, cuves) portaient sur une liste amputee au-dela de 1 000 lignes |
| Sante de la flotte | `trips` livres des 30 jours | le comptage de voyages par engin portait sur 1 000 voyages au plus |

Helper `lireTout` : lots de 1 000, ordre stable par `id` en second, plafond 50 000 annonce.

### 1.4 Avertissement de limite (listes encore bornees)

`PageListe` (`limite`) : Centre des decisions (500), Interventions loueur (500), Ordres de travail (500), Objectifs de production (500), Postes (500), Pneus inspections et mouvements (500), Reservations de stock (300) ; toute autre `PageListe` a 1 000 par defaut.
`Relation` (`limite`) : journal metier du voyage (300), registre d'un stockage carburant (500), mouvements d'un article et d'un depot (200), episodes de pneus (300), journal du parametrage des pneus (100).
`AvisLimite` : stocks carburant (300 mouvements, 100 inventaires : elements a valider et export), Mes validations (200 fiches, 200 documents), Kilometrage (300 voyages), Fiches de pesee KOGON (1 000), Anomalies de pesee (500), Incidents (200), Passages de zone (500), HSE (300 dotations, 200 plans).

### 1.5 Code mort retire (R-15)

Analyse des imports (script : chaque fichier `src/**/*.ts(x)` non importe par un autre, hors tests et `main.tsx`) : six fichiers, 99 110 octets, aucune reference residuelle dans `src/`, `e2e/`, `scripts/`.

| Fichier | Octets |
|---|---|
| `src/components/Tracking/LiveMapView.tsx` | 46 566 |
| `src/components/Tracking/VehicleDetailModal.tsx` | 45 299 |
| `src/styles/theme.ts` | 4 065 |
| `src/components/Placeholder/DemoBanner.tsx` | 1 226 |
| `src/components/Placeholder/PlaceholderView.tsx` | 1 107 |
| `src/components/Language/LanguageSelector.tsx` | 847 |

Le doc 07 annonce 7 fichiers et 99 Ko : l'analyse n'en trouve que 6 (99,1 Ko) ; aucun septieme fichier non importe n'existe sur `827e976`. Les lectures de `geofence_zones` et `iot_gps_readings` par le code mort disparaissent avec lui ; il ne reste aucun `Math.random` dans `src/`.

## 2. Mesures

`npx vite build` (Vite 5.4.8), sortie dans le dossier temporaire de session, avant (`827e976`) et apres.

| Fichier | Avant | Apres |
|---|---|---|
| Bundle initial `index-*.js` | 407,97 kB (gzip 120,68 kB) | 408,37 kB (gzip 120,79 kB) |
| CSS `index-*.css` | 82,64 kB (gzip 18,03 kB) | 75,91 kB (gzip 17,07 kB) |
| `PageListe-*.js` (a la demande) | 12,08 kB | 14,39 kB |
| Dossier `assets` | 2 647 046 o | 2 651 510 o |

Lecture : le code mort etait deja exclu des bundles JS par Vite ; sa suppression retire 6,7 kB de classes Tailwind du CSS initial. Le bundle initial prend 0,4 kB (`AvisLimite` via `Relation`, charge au demarrage). L'objectif de 250 kB du lot T2 reste a atteindre par d'autres tickets (T2-18).

Lint : 15 avertissements (baseline 28), baseline abaissee a 15 dans `.github/ci-baseline.env`.

## 3. Tests

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur |
| `bash scripts/ci-qualite.sh` | 0 erreur lint, 15 avertissements, ordre des migrations conforme |
| `npx vitest run` | 71 fichiers, 417 tests verts (dont 10 nouveaux : `src/components/ui/listeServeur.test.ts`) |
| E2E nouveau `e2e/pagination-serveur.spec.ts` | 5 000 factures generees (`TEST-`) : compte exact, page suivante (`offset=25`), page 50 par l'adresse, tri (`order=numero.asc...`), filtre (`statut=eq.emise`), recherche (`or=(numero.ilike...)`) ; limite de 500 postes annoncee |
| E2E complet (`npx playwright test`, API simulee) | 162 tests verts (15,4 min). L'API simulee expose desormais `Content-Range` (`e2e/api-simulee.ts`), comme la passerelle Supabase : sans cela le compte « a signer » du DG restait a 0 (seul echec de la premiere execution, 161/162) |

Les tests unitaires couvrent : bornes de `.range()`, echappement de la recherche (virgules, parentheses, guillemets, jokers), traduction de l'etat en requete, tri non traduit ignore, 5 000 lignes et page 50, page hors limites, seuil de limite, export par lots (lots, plafond, erreur), lecture complete avec ordre stable.

## 4. Risques et retour arriere

| Risque | Parade |
|---|---|
| Le compte exact lit `Content-Range` : l'en-tete doit etre expose par la passerelle | deja le cas (Kong Supabase ; la barre superieure utilise `count` en `head`) ; sinon le total retombe sur le nombre de lignes de la page, sans erreur |
| `count: 'exact'` coute un `count(*)` par page | constat dans les migrations : `evenements_operationnels (recu_le DESC)` indexe ; aucun index sur `factures.prepare_le` ni `stock_movements.movement_date` (tables petites aujourd'hui). Mesurer par `EXPLAIN` sur 5 000 lignes dans le rejeu ; migration `20261210160000_t2_index_listes.sql` seulement si le plan le justifie (hors perimetre de cette branche front) |
| Recherche serveur limitee aux colonnes de la table ou vue | colonnes calculees cote client (client d'une facture, libelles de site) non cherchables ni triables en mode serveur : en-tetes non cliquables |
| Conversion de type unique (`requeteListe.ts`) | la verification complete des types postgrest-js depasse la profondeur de TypeScript (TS2589) ; interface reduite `RequetePaginable` testee |

Retour arriere : revert du commit ; aucune donnee ni migration touchee.

## 5. Restes

- Migrer les autres `PageListe` a forte croissance en mode serveur (Postes, Ordres de travail, Objectifs, Centre des decisions, Interventions loueur, Pneus) : leurs filtres derives des lignes chargees (dates, libelles) doivent d'abord devenir des referentiels ou des plages de dates.
- Listes hors `PageListe` encore bornees (voyages de `TicketsCbgView` pour le dossier de pesee, 500 ; lectures de choix dans les formulaires) : selecteurs, pas des listes ; a remplacer par une recherche serveur.
- `PreventiveMaintenanceView` lit `v_releves_compteur` avec `.limit(2000)`, plafonne a 1 000 par le serveur : dernier releve par engin a lire par une vue dediee (migration, hors perimetre front).
- `DispatchView` lit les sanctions de conduite avec `.limit(1000)` : contrainte de dispatch, a passer en lecture complete ou en fonction serveur.
- Index de tri : `EXPLAIN` sur 5 000 lignes dans le rejeu (acceptation T2-17), en particulier `factures.prepare_le` et `stock_movements.movement_date`.
