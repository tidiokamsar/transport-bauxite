# 01. Audit complet de SIGTB (technique et fonctionnel)

Groupe A. Etat examine : commit `ea79b53` (main, 2026-11-22 23:17 UTC), worktree `docs/transformation-directrice`. Date de l'audit (`date -u`) : 2026-11-22 23:48 UTC. Aucun acces au serveur : l'etat de production est repris des journaux du depot et signale comme tel.

Mesures executees pendant l'audit (dans le worktree, sortie dans le dossier temporaire de session) : `npm ci`, `vite build`, `bash scripts/ci-qualite.sh`, `npx vitest run`. Non executes : `npm run test:e2e`, `npm run test:rls:rejeu` (conteneur Docker), build Android.

Statuts et classes de decision : ceux de `00_CADRE_DE_LA_MISSION.md`. Aucun element n'est VALIDE AVEC PREUVES (aucun PV de recette).

## 1. Synthese

| # | Constat | Gravite | Preuve |
|---|---|---|---|
| 1 | Le socle serveur est reel et dense : 959 fonctions SQL distinctes, dont environ 650 `SECURITY DEFINER`, 37 tables de journal publiques (motif `*journal*`, `*_evenements`, `*events`, hors `reoptimization_events` archivee ; erratum de la relecture du 2026-11-23 : 32 dans la premiere version), environ 190 declencheurs (185 couples nom-table a l'analyse statique de la relecture) ; toutes les tables et RPC appelees par l'ecran existent dans les migrations | Positif | analyse statique de `supabase/migrations/*.sql` ; croisement `.rpc(`/`.from(` de `src/` (0 manquant hors bucket `pieces`) |
| 2 | Navigation par fragment d'URL (`#/<vue>/<id>/<action>`), routeur maison sans dependance, aucune garde de droit au niveau de la route | Moyenne | `src/components/ui/routeur.ts` ; `src/App.tsx` `renderView()` sans `canAccessModule` ; la RLS reste la barriere reelle |
| 3 | Bundle initial de 607,41 kB (180,43 kB gzip) : Leaflet charge au demarrage via le tableau de bord | Haute (terrain 3G) | sortie `vite build` ; `src/components/Dashboard/CarteFlotte.tsx` importe `react-leaflet`, importe en dur par `App.tsx` |
| 4 | Deux formules de tonnage coexistent : `v_realisation_objectifs` (trips `accepted_tonnage`/`net_weight_reception`) et `v_tonnage_voyages` (reconciliation, releve CBG, ticket, releve KOGON) | Haute | `20261202110000_tonnage_net_sigtb.sql` ; `20261201180000_voyages_dossier_indicateurs.sql` |
| 5 | Le tableau de bord lit `vehicle_tracking`, table declaree non reprise par D-156 (source unique `positions_gps`) | Haute | `DashboardView.tsx` l. 198 ; `COMMENT ON TABLE public.vehicle_tracking` dans `20261203090000_positions_gps.sql` l. 1088 |
| 6 | 44 ecritures directes (sites d'appel, sur 27 tables ; 55 occurrences si l'on compte separement les deux branches des appels ternaires insert/update, recompte de la relecture du 2026-11-23) `.from().insert/update/upsert/delete` cote client sur des tables metier (contrats, chauffeurs, vehicules, sites, ordres de travail, paie...) : protegees par la RLS `ecriture_module`, mais sans fonction serveur ni journal metier | Haute | grep `src/` (liste au document 07, section 4) ; politique generique `20261110090000_droits_par_role.sql` l. 100-102 |
| 7 | La paie (ecran non repris) appelle `calculate_employee_payroll`, dont l'execution est retiree a `authenticated` : ecran inoperant, et ecrit `payroll_records` en direct | Haute | `HR/PayrollModal.tsx` l. 96, 133-164 ; `20261109120000_fermer_fonctions_definer.sql` l. 35 |
| 8 | Test unitaire rouge sur `main` : 7 cles GPS nouvelles absentes de la liste fermee des parametres | Moyenne | `npx vitest run` : 1 echec / 405 (`Search/recherche.test.ts`, « liste fermee des cles lues par les fonctions SQL ») |
| 9 | Code mort : 7 fichiers jamais importes, dont `Tracking/LiveMapView.tsx` (46,5 Ko) et `Tracking/VehicleDetailModal.tsx` (45,2 Ko) | Moyenne | detection des imports relatifs (section 3.5) ; absents des bundles |
| 10 | Listes chargees en entier puis paginees cote navigateur, plafond PostgREST de 1 000 lignes sans avertissement | Haute a l'echelle | `ui/liste.ts` (pagination client) ; `PGRST_DB_MAX_ROWS` 1000 (`deploy/vps/docker-compose.yml` l. 123) ; 1 seul `.range(` dans `src/` |
| 11 | Les E2E navigateur tournent sur API simulee (49 fichiers sur 51 la referencent) ; la chaine J1 n'est rejouee contre une vraie base qu'en SQL (pgTAP 70) | Moyenne | `e2e/api-simulee.ts` ; `supabase/tests/database/70_fermeture_chaine_j1.test.sql` |
| 12 | Sauvegarde quotidienne locale au VPS seulement ; restauration testee et chronometree (4 s) le 2026-11-15 | Moyenne | `deploy/vps/sauvegarder.sh` l. 9 ; `docs/SIGTB_2.0_HEBERGEMENT_VPS.md` l. 272 |

## 2. Architecture

### 2.1 Vue d'ensemble

```mermaid
flowchart LR
  subgraph Client
    W[Navigateur React 18 SPA<br/>routeur #/vue]
    A[Android SIGTB Terrain<br/>Kotlin, Room, WorkManager]
  end
  subgraph VPS["VPS partage /opt/sigtb (Caddy)"]
    K[Kong / PostgREST<br/>max_rows 1000]
    G[GoTrue Auth<br/>DISABLE_SIGNUP]
    S[Storage API<br/>bucket prive pieces]
    E[Edge Functions Deno<br/>admin-utilisateurs, document-pdf, iot-ingestion<br/>geofence-monitor = 410]
    P[(PostgreSQL + PostGIS<br/>RLS, 650 SECURITY DEFINER)]
  end
  W -- JWT utilisateur --> K
  W --> G
  W --> S
  W -- functions.invoke --> E
  A -- cle publique + X-SIGTB-Jeton --> K
  A --> S
  K --> P
  E -- service_role apres controle --> P
  E --> S
```

### 2.2 Arborescence utile

| Chemin | Contenu | Volume constate |
|---|---|---|
| `src/App.tsx` | Coquille, 73 imports `lazy`, `switch` de 70 cas | 22,2 Ko |
| `src/components/` | 53 dossiers d'ecrans (erratum de la relecture du 2026-11-23 : 51) | 276 `.tsx`, 175 `.ts` dans `src/` (cadre) |
| `src/components/ui/` | Bibliotheque commune : `PageListe`, `PageDetail`, `PageFormulaire`, `PageAction`, `Fenetre`, `Historique`, `PiecesJointes`, `Panneau`, `routeur` | 18 fichiers, 88,9 Ko |
| `src/contexts/` | `AuthContext` (droits role x module + `droits_utilisateur`), `SiteContext`, `LanguageContext` | 3 fichiers |
| `src/lib/` | `supabase.ts`, `offline.ts` (file vers `synchroniser_saisies_mobile`), `exports.ts`, `piecesJointes.ts`, `rapports.ts` | 14 fichiers |
| `supabase/migrations/` | Base de reference `20260903000000` (398 Ko) + 128 migrations additives | 129 fichiers |
| `supabase/migrations_bolt_archive/` | 129 migrations Bolt archivees (D-017) | non rejouees |
| `supabase/tests/database/` | pgTAP | 81 fichiers |
| `supabase/functions/` | 4 Edge Functions | 26 Ko |
| `e2e/` | Playwright + `api-simulee.ts` | 51 fichiers, environ 160 `test(` |
| `android/` | Application terrain | 33 `.kt`, dont 5 de test |
| `deploy/vps/` | Installation, migrations, sauvegarde, restauration, test de restauration, Caddy, demo | 9 scripts + compose |
| `public/` | `manifest.webmanifest`, `sw.js`, `aide/*.html`, images | PWA coquille |

### 2.3 Stack et dependances (`package.json`)

| Dependance | Version declaree | Usage constate | Avis |
|---|---|---|---|
| `react`, `react-dom` | ^18.3.1 | coeur | CONSERVER |
| `@supabase/supabase-js` | ^2.57.4 | toutes les lectures et RPC | CONSERVER |
| `leaflet`, `react-leaflet` | ^1.9.4, ^4.2.1 | 6 fichiers (`Carte/`, `Dashboard/CarteFlotte`, `Tracking/`) | CONSERVER, charger a la demande |
| `@types/leaflet` | ^1.9.21 | types | DEPLACER en `devDependencies` (types inutiles a l'execution) |
| `lucide-react` | ^0.344.0 | icones, decoupees en petits fichiers par Vite | CONSERVER |
| dev : `vite` ^5.4.2, `vitest` 3.2.7, `@playwright/test` 1.64.1, `supabase` 2.98.2, `typescript` ^5.5.3, `eslint` ^9.9.1, `tailwindcss` ^3.4.1 | outillage | CONSERVER |

Aucune dependance UI tierce (regle « pas de nouvelle dependance UI » respectee). Le nom du paquet reste `vite-react-typescript-starter` (heritage Bolt, sans effet).

### 2.4 Navigation et routage reels

| Element | Constat | Preuve |
|---|---|---|
| Routeur | Maison, par fragment : `#/<vue>`, `#/<vue>/nouveau`, `#/<vue>/<id>`, `#/<vue>/<id>/modifier`, `#/<vue>/<id>/<action>`, filtres en requete | `ui/routeur.ts` (`lireRoute`, `ecrireRoute`, `naviguer`, `useRoute`), teste par `routeur.test.ts` |
| Aiguillage | `switch (currentView)` de 70 cas dans `App.tsx` ; vue inconnue -> `DashboardView` | `App.tsx` `renderView()` |
| Anciennes adresses | Redirection D-139 (`op-*`, `fiches`, `catalogue-fiches`, `mon-poste`...) | `Layout/menu.ts` `ANCIENNES_VUES`, `redirectionAdresse` |
| Contexte transport | Date, site, shift, camion, chauffeur suivent dans l'adresse entre ecrans de la chaine | `VUES_OPERATIONS`, `Operations/journal.ts` |
| Garde de droit | Uniquement dans le menu (`Sidebar.accessible`) ; une adresse tapee ouvre l'ecran, les donnees restent filtrees par RLS | `Sidebar.tsx` l. 59 ; `App.tsx` sans controle |
| Onglets | `OngletsVue` (onglet en requete) pour tableau de bord, rapports, analyses, centre de pilotage | `Layout/OngletsVue.tsx` |
| Ecrans hors menu atteignables | `iot-dashboard`, `fuel-sensors`, `esg-tracking`, `quick-actions`, `securite-compte`, `notifications` | `menu.ts` `HORS_MENU`, `App.tsx` |
| Incoherence documentaire | Le commentaire de `menu.ts` dit les six entrees GPS retirees ; D-147 les a remises (Suivi GPS, Intelligence flotte, Historique des trajets, Georeperage sont dans `MENU`) | `menu.ts` l. 22-26 vs l. 41-45 ; commit `dd24192` |

### 2.5 Layout et menu

- `Sidebar` (6,7 Ko) : 20 entrees de premier niveau dont 8 groupes, 63 ecrans au total (12 directs + 51 dans les groupes) ; tiroir sous 1024 px ; recherche globale (`Search/GlobalSearchModal`).
- `TopBar` (12,5 Ko) : shift courant, alertes (`actualiser_alertes` + `alerts`), compteur `mes_validations`, aide, langue, deconnexion.
- `BandeauDemonstration` lit `sigtb_demonstration` (D-020, demo purgee D-190).
- Correspondance vue -> module de droits : `AuthContext.canAccessModule` (`modulePermissionMap`). Ecarts : `incidents` et `alerts` -> `reports`, `hse-prevention` et `controles-depart` -> `trips`, `sites` -> `settings` : pas de module de droit HSE dedie.

## 3. Frontend

### 3.1 Volumes par dossier (source, octets)

| Rang | Dossier | Fichiers | Taille | Rang | Dossier | Fichiers | Taille |
|---|---|---|---|---|---|---|---|
| 1 | Fiches | 33 | 297 882 | 11 | Settings | 11 | 114 396 |
| 2 | Dispatch | 21 | 218 878 | 12 | Trips | 17 | 110 136 |
| 3 | Contrats | 24 | 197 815 | 13 | Documents | 13 | 106 267 |
| 4 | Maintenance | 27 | 182 846 | 14 | HR | 9 | 99 113 |
| 5 | Pneus | 12 | 175 235 | 15 | Stock | 10 | 96 698 |
| 6 | Fuel | 19 | 168 262 | 16 | Operations | 11 | 91 769 |
| 7 | Suppliers | 16 | 139 516 | 17 | ui | 18 | 88 916 |
| 8 | Facturation | 17 | 131 763 | 18 | Drivers | 14 | 84 486 |
| 9 | Tracking | 5 | 128 873 | 19 | Vehicles | 10 | 77 432 |
| 10 | Planning | 13 | 123 027 | 20 | Decisions | 8 | 69 656 |

Les 31 autres dossiers sont sous 60 Ko. Detail module par module : document 02.

### 3.2 Fichiers de plus de 40 Ko

| Fichier | Taille | Etat |
|---|---|---|
| `Tracking/LiveMapView.tsx` | 46 566 | Jamais importe : code mort |
| `Tracking/VehicleDetailModal.tsx` | 45 299 | Jamais importe : code mort |
| `Dispatch/DispatchView.tsx` | 41 055 | Actif, a decouper |
| `Pneus/EspacesPneus.tsx` | 40 116 | Actif, a decouper |

`AdminSettingsView.tsx` (vise par le bloc 1, section 7) n'est plus au-dessus de 60 Ko dans le source ; son bundle fait 91,79 kB minifie (il embarque `UserModal`, `Referentiels`, `AffectationsSites`, `Delegations`).

### 3.3 Patrons de code constates

| Patron | Constat | Preuve |
|---|---|---|
| Acces aux donnees | Appels Supabase directs depuis les composants ; 806 `.select(` (heuristique), 241 noms de RPC distincts | grep `src/` |
| Ecriture | Majoritairement par RPC ; 44 ecritures directes restantes | document 07 section 4 |
| Lecture standard | `useLecture`, `lire<T>()`, `Panneau` + `SansDonnees` (136 fichiers) + `Provenance` (source, heure) | `ui/lecture.ts`, `ui/Panneau.tsx` |
| Pages standard D-090 | `PageListe` (32 ecrans), `PageDetail` (36), `PageFormulaire` (28), `PageAction` (36), `Historique` (35) | grep `<PageListe` etc. |
| Composants D-077 absents | `ImportWizard`, `CommentThread`, `AssignmentModal`, `BulkActionBar`, `ExportModal`, `DetailDrawer` : aucun fichier | grep des noms (0) |
| Hors ligne web | `lib/offline.ts` : file `localStorage`, liste blanche, envoi par lot a `synchroniser_saisies_mobile`, accuses par `client_id` | `offline.ts` l. 7, 192-207 |
| Donnees simulees | Aucun `Math.random` dans `src/` ; simulation de dispatch etiquetee (D-165) | grep |
| `window.confirm` / `alert` | 16 occurrences, dont la signature d'un plan HSE et l'archivage d'un document vehicule | document 17 |
| Code mort | `Language/LanguageSelector.tsx`, `Placeholder/DemoBanner.tsx`, `Placeholder/PlaceholderView.tsx`, `Tracking/LiveMapView.tsx`, `Tracking/VehicleDetailModal.tsx`, `styles/theme.ts` (environ 99 Ko) ; `AuthContext.signUp` jamais appele | detection des imports relatifs |

### 3.4 Qualite mesuree

| Mesure | Resultat | Commande |
|---|---|---|
| Typecheck | 0 erreur (baseline 0) | `bash scripts/ci-qualite.sh` |
| Lint | 0 erreur, 41 avertissements (baseline 41) | idem |
| Unitaires | 69 fichiers, 405 tests : 402 OK, 1 echec, 2 `todo` | `npx vitest run` |
| Build | OK en 31,8 s, 155 fichiers JS | `vite build` |

L'etat connu de `CLAUDE.md` (81 unitaires, 65 avertissements lint, 40 E2E) est perime.

## 4. Backend

### 4.1 Base de donnees (analyse statique des migrations)

| Objet | Nombre | Remarque |
|---|---|---|
| Noms de tables crees | 353 | dont 38 deplacees dans `archive_bolt` (D-071) |
| Vues | 90 | 105 mentions `security_invoker` |
| Fonctions distinctes | 959 | derniere definition retenue |
| Fonctions `SECURITY DEFINER` | environ 650 | 5 sans `search_path` explicite selon l'analyse : `generate_random_position_in_zone` (en fait non definer, faux positif), `is_authenticated`, `log_user_activity`, `update_sustainability_kpis`, `update_user_password` (execution retiree) |
| `ENABLE ROW LEVEL SECURITY` | 301 occurrences | |
| `CREATE POLICY` | 351 occurrences | politique generique `lecture_module` / `ecriture_module` posee en boucle |
| Politiques `USING (true)` | lecture seule : `societe`, `habilitations_requises`, `points_controle_depart`, `work_shifts`, `documents_modeles`, `documents_circuits`, `fiches_types_generiques` et quelques referentiels | aucune `FOR ALL USING (true)` restante : `"Admins full access"` de `work_shifts` retiree par `20261121160000_defauts_bloquants_j1.sql` l. 65 |
| Tables RLS sans politique | 0 attendu | assertion de `57_archive_tables_sans_politique.test.sql` l. 37-39 ; verifiee en production le 2026-11-16 selon le journal VPS (l. 244) |
| Tables de journal | 32 | `trip_events` (immuable) en plus ; liste : `*_journal`, `journal_*` |
| Declencheurs | 190 | gardes de cycle (`trips_garde_cycle`), gardes de site (D-039), immutabilite |

### 4.2 Fonctions serveur par famille (exemples verifies)

| Famille | Fonctions (extrait) | Migration de reference |
|---|---|---|
| Droits | `has_module_view`, `has_module_write`, `is_admin`, `site_permis`, `garde_aal2`, `definir_droit_module`, `deleguer_droit` | `20261110090000`, `20261112060000`, `20261114100000`, `20261114130000` |
| Cycle voyage | `creer_voyage`, `avancer_voyage`, `enchainer_voyage`, `suspendre_voyage`, `reprendre_voyage`, `controles_voyage` | `20261110120000_cycle_voyage.sql`, `20261121100000_dispatch_voyages.sql` |
| Planification, postes, dispatch | `definir_objectif`, `ventiler_objectif`, `ouvrir_poste`, `valider_cloture_poste`, `decider_affectation`, `affecter_voyage`, `recommander_affectations`, `lancer_simulation` | `20261110150000`, `20261110180000`, migrations D-163/D-165 |
| Releves et pesee | `saisir_releve_compteur`, `valider_distance_voyage`, `importer_releve_cbg_v2`, `rapprocher_pesees`, `rectifier_ticket_pesee_cbg`, `rattacher_ticket_cbg` | `20261112231927`, `20261113100000`, migrations D-082 |
| Facturation | `ouvrir_reconciliation`, `decider_ligne_reconciliation`, `generer_facture`, `avancer_facture`, `creer_avoir`, `enregistrer_encaissement`, `relancer` | `20261111120000`, `20261111180000` |
| Couts | `controler_facture_fournisseur`, `decider_mouvement_carburant`, `decider_inventaire_carburant`, `reserver_stock`, `enregistrer_bon_commande`, `proposer_paiement` | `20261111200000`, `20261115090000`, migrations D-044 a D-067 |
| Fiches et documents | `creer_fiche`, `saisir_ligne_fiche`, `valider_fiche`, `generer_document`, `generer_document_periode`, `document_pdf_*` | `20261121215000`, `20261129090000`, `20261130090000`, `20261206160000` |
| Terrain et GPS | `appareil_*` (13 appeles par Android), `gps_recevoir`, `synchroniser_saisies_mobile`, `calculer_evenements_geographiques` | `20261202090000`, `20261203090000`, D-103 |
| Heritage Bolt encore present | `generate_random_position_in_zone` (positions aleatoires, executable par `anon` et `authenticated`, aucun appelant), `calculate_employee_payroll` (retiree aux comptes, encore appelee par `HR/PayrollModal.tsx` l. 96), `generate_payroll_record` (retiree aux comptes, aucun appelant dans `src/`) | `20260903000000_base_reference.sql` l. 1084, 10716-10717 ; `20261109120000` |

### 4.3 Edge Functions

| Fonction | Role | Appelant | Etat |
|---|---|---|---|
| `admin-utilisateurs` | creation de compte, reinitialisation, controle `is_admin` avec le jeton de l'appelant puis cle de service | `Settings/UserModal.tsx` l. 78 | EXISTANT ET FONCTIONNEL |
| `document-pdf` | PDF compose cote serveur depuis donnees figees, SHA-256, archive dans `pieces` (D-177) | `Documents/PdfDocument.tsx` l. 72, 94 | A TESTER (pas de PV ; deploiement a verifier dans le journal VPS) |
| `iot-ingestion` | reception boitiers, GPS vers `gps_recevoir` (D-156) | boitiers (aucun choisi, D-190 : GPS tablette) | PARTIELLEMENT IMPLEMENTE (sans materiel) |
| `geofence-monitor` | repond 410, hors service (D-158) | aucun | ABANDONNER (suppression par decision consignee) |

### 4.4 Historisation, immutabilite, corrections

- Corrections par operation tracee : `corriger_immobilisation`, `corriger_releve_compteur`, `rectifier_ticket_pesee_cbg`, `creer_avoir`, `annuler_*` (pas de suppression physique ; `26_assainissement_suppressions.test.sql`).
- Journal du voyage `trip_events` immuable ; transitions par `avancer_voyage` seulement (`09_cycle_voyage.test.sql`).
- Exceptions : les tables ecrites en direct (document 07) n'ont pas de journal metier propre, hormis l'audit generique s'il existe (non verifie table par table : A TESTER).

## 5. Exploitation

| Sujet | Constat | Preuve | Statut |
|---|---|---|---|
| Imports | Un seul import metier : releve CBG (`importer_releve_cbg_v2`, `<input type="file">` de `PeseeRelevesCbg.tsx`) ; import de zones dans `GeofencingView.tsx` ; aucun import de referentiels (engins, chauffeurs, tarifs) | grep `type="file"` ; liste des fonctions `importer_*` | EXISTANT MAIS INCOMPLET |
| Exports | CSV et impression de tableau (`lib/exports.ts`, `exportToCSV`, `imprimerTableau`) dans 18 ecrans ; export integre a `PageListe` | `exports.test.ts` | EXISTANT ET FONCTIONNEL |
| Documents officiels | Moteur versionne, circuits par module, numerotation `<CODE>-AAAA-NNNNN`, cachets, delegations, PDF serveur | `Documents/*`, `20261130090000`, `20261206160000` | A TESTER |
| Impression des fiches | `Fiches/socle/ApercuFeuilles`, `FeuilleFiche`, code-barres `code128` ; parallelement `DocumentImprimable` et `FactureImprimable` | document 07, doublon D4 | A REFACTORISER |
| Stockage des pieces | Bucket prive `pieces`, `pieces_jointes` (enregistrer, confirmer, annuler ; jamais supprimer), composant `ui/PiecesJointes` | `64_pieces_jointes.test.sql`, `lib/piecesJointes.ts` | EXISTANT ET FONCTIONNEL |
| GPS | Source unique `positions_gps`, qualite calculee, `v_dernieres_positions` ; ecrans Suivi GPS, Intelligence flotte, Historique, Georeperage, Jumeau ; tableau de bord encore sur `vehicle_tracking` | `81_positions_gps.test.sql`, `82_flotte_georeperage.test.sql`, `DashboardView.tsx` l. 198 | EXISTANT MAIS INCOMPLET |
| Synchronisation | Web : `offline.ts` -> `synchroniser_saisies_mobile` (idempotence `client_id`, `75_sync_mobile.test.sql`) ; Android : `appareil_synchroniser` (13 RPC, toutes presentes dans les migrations) | `android/.../reseau/Routes.kt` | A TESTER |
| Android | 33 fichiers Kotlin (Compose, Room, WorkManager, coffre Keystore) ; 5 fichiers de test ; jamais essaye sur tablette (cadre) | `android/app/src` | A TESTER |
| PWA | `manifest.webmanifest` (icone SVG unique), `sw.js` coquille hors ligne (jamais de donnees en cache), enregistre en production | `public/`, `main.tsx` l. 16-22 | PARTIELLEMENT IMPLEMENTE |

## 6. Qualite et tests

| Niveau | Volume | Contre quoi | Preuve | Limite |
|---|---|---|---|---|
| Unitaires (vitest) | 405 tests, 69 fichiers | regles pures (`liste.ts`, `routeur.ts`, `exports.ts`, moteurs de decompte, recommandation) | execution du 2026-11-22 | 1 echec sur `main` |
| E2E (Playwright) | 51 fichiers, environ 160 tests | build `vite preview` + `e2e/api-simulee.ts` | `playwright.config.ts` l. 29-30 | aucun parcours navigateur contre une vraie base |
| pgTAP | 81 fichiers | base rejouee dans un conteneur jetable (`rejeu-migrations.sh --tests`) et base du serveur au deploiement | `supabase/tests/database/` ; journal VPS | non execute pendant cet audit |
| Cliquet | TSC 0, lint 41 | `scripts/ci-qualite.sh` + `.github/ci-baseline.env` | execution du 2026-11-22 | |
| CI distante | `.github/workflows/ci.yml` present (qualite, vitest, build) | GitHub Actions bloque par la facturation (D-015) | `CLAUDE.md` | CI locale `scripts/ci-locale.sh` seule |

## 7. Sauvegarde et restauration

| Element | Constat | Preuve |
|---|---|---|
| Sauvegarde | Cron 03:45, `pg_dump -Fc` complet (public, auth, storage), archive des fichiers storage, SHA-256, retention 14 jours | `deploy/vps/sauvegarder.sh` l. 3-32 |
| Copie hors serveur | Absente (« a organiser par le proprietaire ») | `sauvegarder.sh` l. 9 ; plan maitre l. 78 |
| Restauration | `restaurer.sh` neutralise les droits par defaut avant restauration (D-073 : 289 fonctions rouvertes a `anon` sans ce correctif) ; restaure `archive_bolt` | `restaurer.sh` en-tete |
| Test de restauration | `tester-restauration.sh` : conteneur jetable sans reseau, comparaison des comptages et des droits ; « RESTAURATION IDENTIQUE » a chaque deploiement du 2026-11-16 ; duree mesuree 4 s le 2026-11-15 | journal VPS l. 243-272 |
| Risque | Perte du VPS = perte des sauvegardes | |

## 8. Recommandations de l'audit (classes de decision)

| # | Recommandation | Classe |
|---|---|---|
| R1 | Garde de droit au niveau de `renderView` (meme table que le menu), page « acces refuse » | CREER |
| R2 | Charger `CarteFlotte` (et Leaflet, et `leaflet.css`) a la demande ; lire `v_dernieres_positions` au lieu de `vehicle_tracking` | CORRIGER |
| R3 | Une seule formule de tonnage (celle de `v_tonnage_voyages`) reprise par `v_realisation_objectifs` | CORRIGER |
| R4 | Remplacer les 44 ecritures directes par des fonctions serveur journalisees, en commencant par contrats, vehicules, chauffeurs, sites, ordres de travail | REFACTORISER |
| R5 | Retirer l'ecran paie du menu ou le reconstruire sur fonction serveur controlee | ABANDONNER ou RECONSTRUIRE (decision du proprietaire) |
| R6 | Corriger la liste fermee des cles de `recherche.test.ts` (7 cles GPS) | CORRIGER |
| R7 | Supprimer les 7 fichiers morts et `generate_random_position_in_zone` (revoquer puis archiver) | ABANDONNER |
| R8 | Pagination serveur (`range` + `count`) dans `PageListe` pour les listes volumineuses (voyages, mouvements, positions, journaux) | AMELIORER |
| R9 | Un parcours E2E navigateur J1 contre la base jetable du rejeu (D-069 point 3) | CREER |
| R10 | Copie de sauvegarde hors VPS des que la cible est fournie | CREER (depend du proprietaire) |
| R11 | Module de droit `hse` distinct de `trips` et `reports` | CREER |
| R12 | Mettre a jour l'etat connu de `CLAUDE.md` et les statuts du registre des decisions (D-152 a D-180 portent « non fusionnee » alors que le code est sur `main` et, selon le cadre, en production `cb04383`) | CORRIGER |

## 9. Points incertains

- HYPOTHESE : la production `cb04383` contient exactement le code de `ea79b53` hors documentation (les commits entre les deux sont `docs:` selon `git log`). Non verifie sur le serveur.
- Le decompte des fonctions `SECURITY DEFINER` est une analyse statique par expression reguliere (derniere definition) ; un controle `pg_proc` sur une base rejouee donnerait le chiffre exact.
- La conformite des colonnes lues par chaque ecran n'est verifiee que par l'existence des tables et fonctions ; la verification colonne par colonne repose sur les E2E simules et n'est pas prouvee contre la base.
