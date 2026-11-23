# 25. Performance du frontend

Groupe A. Commit `ea79b53`, 2026-11-22. Mesure executee : `npm ci` puis `vite build` (Vite 5.4.8, sortie dans le dossier temporaire de session, equivalent a `npm run build`), duree 31,81 s, aucune erreur. Aucune mesure en navigateur (temps de chargement, Lighthouse, reseau 3G) n'a ete faite : les gains annonces sont des estimations de taille, pas des temps mesures.

## 1. Resultat du build (mesure)

| Fichier | Taille minifiee | gzip |
|---|---|---|
| `index.html` | 0,69 kB | 0,40 kB |
| `assets/index-*.css` | 83,57 kB | 18,16 kB |
| `assets/index-*.js` (bundle initial) | **607,41 kB** | **180,43 kB** |
| 154 autres fichiers JS (ecrans et icones a la demande) | 1 971,93 kB | 624,71 kB |
| Total JS (155 fichiers) | 2 579,34 kB | 805,14 kB |
| Dossier `dist` complet (avec `aide/`, `images/`) | 3,5 Mo | |

Avertissement Vite : « Some chunks are larger than 500 kB after minification » (bundle initial).

### 1.1 Plus gros fichiers charges a la demande

| Ecran | Minifie | gzip |
|---|---|---|
| `DispatchView` | 111,97 kB | 30,77 kB |
| `AdminSettingsView` | 91,79 kB | 23,01 kB |
| `TripsView` | 87,43 kB | 24,71 kB |
| `SuppliersView` | 77,29 kB | 21,40 kB |
| `PlanificationView` | 66,66 kB | 18,73 kB |
| `PneusView` | 63,71 kB | 18,57 kB |
| `TicketsCbgView` | 62,18 kB | 16,47 kB |
| `StockView` | 51,77 kB | 14,33 kB |
| `ContratsView` | 45,54 kB | 13,04 kB |
| `VehiclesView` | 42,52 kB | 11,95 kB |
| `PayrollView` (ecran non repris) | 40,61 kB | 9,45 kB |
| `StocksCarburantView` | 40,57 kB | 11,98 kB |
| `DriversView` | 40,09 kB | 12,11 kB |

43 fichiers font moins de 1 kB (icones `lucide-react` et petites aides partagees) : sans effet notable en HTTP/2.

## 2. Code splitting

| Element | Constat | Preuve |
|---|---|---|
| Ecrans | 73 imports `lazy()` dans `App.tsx`, `Suspense` avec `LoadingFallback` | `App.tsx` l. 25-97 |
| Charges au demarrage | `AuthProvider`, `LanguageProvider` (+ `translations.ts` 14 Ko), `SiteProvider`, `LoginPage`, `VerificationMfa`, `Sidebar`, `menu`, `TopBar`, `OngletsVue`, `BandeauDemonstration`, `OfflineIndicator`, `ErrorBoundary`, **`DashboardView`** et ses dependances (`CarteFlotte` -> `react-leaflet` + `leaflet`, `Graphiques`, `Pilotage/pilotage`, `Cycles/PanneauCyclesFlotte`, `Planning/plan`) | imports en tete de `App.tsx` et `DashboardView.tsx` l. 1-17 |
| Leaflet | present dans le bundle initial (`grep leaflet` dans `index-*.js`) ; `leaflet.css` importe globalement | `src/index.css` l. 1 ; `Dashboard/CarteFlotte.tsx` |
| Ecran de connexion | l'utilisateur non connecte telecharge aussi le tableau de bord et Leaflet | `App.tsx` (import statique de `DashboardView`) |
| Rechargement apres deploiement | `vite:preloadError` recharge une fois la page (onglet ouvert sur une ancienne version) | `main.tsx` l. 9-13, `lib/rechargementModule.ts` |
| Decoupage des bibliotheques | aucun `manualChunks` : React, Supabase et Leaflet sont dans `index-*.js`, dont l'empreinte change a chaque deploiement | `vite.config.ts` |

### 2.1 Composition estimee du bundle initial

Estimation par la taille des fichiers minifies des bibliotheques dans `node_modules` (pas de carte de sources produite) :

| Contributeur | Taille minifiee de reference | Source |
|---|---|---|
| `react-dom` (production) | environ 132 kB | `react-dom/umd/react-dom.production.min.js` (131 835 o) |
| `@supabase/supabase-js` | environ 131 kB | `supabase-js/dist/umd/supabase.js` (131 061 o) |
| `leaflet` | environ 148 kB (42,6 kB gzip) | `leaflet/dist/leaflet.js` (147 552 o ; gzip mesure 42 578 o) |
| `react-leaflet` | environ 38 kB non minifie | `react-leaflet/lib/*.js` (38 534 o) |
| Code applicatif de demarrage (coquille, contextes, tableau de bord) | le reste, environ 160 a 200 kB | difference (HYPOTHESE) |

## 3. Requetes de donnees

Analyse statique de `src/` (hors tests), chaine `.from('x')...` jusqu'a la fin de l'instruction. Heuristique : une requete est « bornee » si elle porte `.range(`, `.limit(`, `.single(`, `.maybeSingle(`, `head: true` ou un filtre `eq('id', ...)`.

| Mesure | Valeur |
|---|---|
| Lectures `.from(...).select(` | 806 |
| Bornees selon l'heuristique | 289 |
| `select('*')` | 154 |
| `select('*')` non bornes | 96 |
| `.range(` (pagination serveur) | 1 |
| `.limit(` | 115 |
| `count: 'exact'` | 3 |
| Plafond serveur PostgREST | 1 000 lignes (`PGRST_DB_MAX_ROWS`, `deploy/vps/docker-compose.yml` l. 123 ; `supabase/config.toml` l. 18) |

Beaucoup de lectures non bornees sont filtrees par date, site ou objet parent (par exemple `TripsView.tsx` l. 92 : voyages d'une date) et restent petites aujourd'hui. Le risque apparait avec l'historique : une liste qui depasse 1 000 lignes est tronquee sans message.

### 3.1 Fichiers les plus concernes (`select('*')` non bornes)

| Fichier | Nombre |
|---|---|
| `Pneus/EspacesPneus.tsx` | 10 |
| `Pneus/DetailPneu.tsx` | 7 |
| `Facturation/DetailFacture.tsx` | 5 |
| `MoyensGeneraux/MoyensGenerauxView.tsx` | 5 |
| `Contrats/dossier.ts`, `ESG/ESGTrackingView.tsx`, `Facturation/DetailCreance.tsx`, `Finance/FinanceView.tsx`, `Pneus/FormulairesPneu.tsx` | 3 chacun |

### 3.2 Listes a croissance rapide

| Liste | Lecture actuelle | Risque |
|---|---|---|
| Mouvements de stock | `StockView.tsx` l. 99, `limit(1000)` | historique tronque |
| Positions du tableau de bord | `DashboardView.tsx` l. 199, `limit(1000)` sur 24 h (table non reprise) | inutile (a remplacer par `v_dernieres_positions`) |
| Releves agent de pesee | `PeseeFichesKogon.tsx` l. 48, `limit(1000)` | tronque au-dela d'environ un mois (HYPOTHESE de volume) |
| Anomalies de pesee | `OperationsView.tsx` l. 171, 1 000 dernieres (annonce a l'ecran) | acceptable si annonce |
| Toute `PageListe` (32 ecrans) | chargement complet, pagination dans le navigateur (`ui/liste.ts`) | troncature a 1 000, memoire |

### 3.3 Tableau de bord

`DashboardView` lance 8 lectures Supabase en parallele (un `Promise.all`), dont `actualiser_alertes` (ecriture serveur) avant la lecture des alertes, a chaque ouverture. La barre superieure appelle aussi `actualiser_alertes` (`TopBar.tsx`). HYPOTHESE : double calcul des alertes a l'ouverture de l'accueil.

## 4. Recommandations chiffrees

| # | Action | Gain estime | Effort | Classe |
|---|---|---|---|---|
| P1 | Charger `CarteFlotte` en `lazy()` et deplacer `import 'leaflet/dist/leaflet.css'` dans `Carte/` | bundle initial : environ -148 kB minifie de Leaflet (-42,6 kB gzip) plus `react-leaflet` ; CSS initial : -14,8 kB non minifie | S | CORRIGER |
| P2 | Charger `DashboardView` en `lazy()` (l'ecran de connexion ne le telecharge plus) | ecran de connexion sans le code du tableau de bord (taille non mesuree) | S | AMELIORER |
| P3 | `manualChunks` : `vendor-react` (react, react-dom), `vendor-supabase` | environ 260 kB qui restent en cache navigateur d'un deploiement a l'autre ; seul le code applicatif change | S | AMELIORER |
| P4 | Objectif : bundle initial sous 350 kB minifie (environ 110 kB gzip) apres P1 a P3 | sous le seuil d'avertissement de Vite (500 kB) | | objectif |
| P5 | Pagination serveur dans `PageListe` (`range` + `count: 'estimated'`), filtres et tri transmis au serveur | memoire et reseau proportionnels a une page (25 lignes) au lieu de la table ; fin de la troncature silencieuse | M | AMELIORER |
| P6 | Remplacer les 96 `select('*')` non bornes par des colonnes explicites, en commencant par `Pneus/`, `Facturation/DetailFacture`, `MoyensGeneraux` | non mesure | M | REFACTORISER |
| P7 | Annoncer a l'ecran toute lecture qui atteint sa limite (comme `OperationsView` l. 201) | fiabilite de l'affichage | S | CORRIGER |
| P8 | Decouper `DispatchView` (112 kB) et `AdminSettingsView` (92 kB) en sous-ecrans `lazy` par onglet ; retirer `PayrollView` (41 kB) | environ -40 a -60 kB par ouverture d'ecran (HYPOTHESE, depend du decoupage) | M | REFACTORISER |
| P9 | Supprimer le code mort (`LiveMapView`, `VehicleDetailModal`, `Placeholder/*`, `LanguageSelector`, `styles/theme.ts`) | sans effet sur les bundles (deja exclus par Vite) ; -99 Ko de source a maintenir | S | ABANDONNER |
| P10 | Un seul appel `actualiser_alertes` par ouverture (barre ou tableau de bord) | une ecriture serveur de moins par ouverture d'accueil | S | CORRIGER |
| P11 | Mesurer en conditions terrain : Lighthouse mobile, profil 3G lent, tablette de recette | base de comparaison avant et apres P1 a P5 | S | CREER |

## 5. Points incertains

- Aucun temps de chargement n'a ete mesure ; les gains sont exprimes en kilo-octets.
- La part exacte de chaque bibliotheque dans `index-*.js` est estimee (pas de `rollup-plugin-visualizer`, qui serait une nouvelle dependance de developpement : a decider).
- Le volume reel de donnees en production (7 comptes, 1 site, base purgee le 2026-11-22) ne permet pas d'observer la troncature aujourd'hui.
