# 26. Architecture technique cible

Groupe F. Redige le 2026-11-22 (`date -u` : 23:51 UTC) sur `main` `ea79b53`, par lecture du depot seulement (aucun acces au serveur). Les documents `docs/SIGTB_ARCHITECTURE_CIBLE.md`, `docs/SIGTB_API_CONTRACTS.md` et `docs/SIGTB_EVENT_ENGINE_SPEC.md` ont ete confrontes au code ; les ecarts sont signales. Ce qui n'a pas pu etre verifie est marque HYPOTHESE.

## 1. Recommandation

**Conserver et consolider un monolithe modulaire centre sur la base** : Postgres porte les regles (fonctions `SECURITY DEFINER`, RLS, declencheurs de garde, journaux append-only), PostgREST les expose, React/PWA et Android sont des clients minces, les Edge Functions Deno ne servent que d'adaptateurs (authentification d'appareil, PDF, administration GoTrue). Pas de microservices, pas de service par mode (GPS, documents, dispatch) : un seul VPS partage (7 applications, `CLAUDE.md` etat connu), une equipe d'une personne plus des agents, 7 comptes reels (`00_CADRE`). Une separation physique multiplierait la surface d'exposition Caddy (`deploy/vps/sigtb.caddy`), les secrets et les procedures de sauvegarde sans benefice mesurable.

| Option | Verdict | Raison principale |
|---|---|---|
| Monolithe modulaire en base (existant) | CONSERVER, CONSOLIDER | Regles et droits au plus pres des donnees ; une transaction par geste ; un seul dump restaure tout (`deploy/vps/sauvegarder.sh`) |
| Backend applicatif separe (Node, Java) devant Postgres | ABANDONNER | Double les regles (serveur + RLS) ; aucun besoin non couvert par PostgREST |
| Microservices par domaine | ABANDONNER | VPS partage, pas d'equipe d'exploitation, pas de bus de messages |
| Extraction ciblee future | Sous declencheur | Seuls candidats : reception GPS a haut debit (si boitiers, D-190 l'exclut aujourd'hui) et generation PDF (deja Edge) |

## 2. Vue d'ensemble constatee

```mermaid
flowchart LR
  subgraph Clients
    W[SIGTB Web / PWA<br/>React 18 + Vite<br/>sw.js coquille]
    A[SIGTB Terrain Android<br/>Kotlin, Room, WorkManager]
  end
  subgraph VPS partage
    C[Caddy partage<br/>sigtb.caddy]
    subgraph Pile /opt/sigtb docker-compose
      K[Envoy passerelle<br/>127.0.0.1:8200]
      G[GoTrue v2.197.0]
      P[PostgREST v14.18]
      E[Edge runtime v1.77.9<br/>iot-ingestion, admin-utilisateurs,<br/>document-pdf, geofence-monitor]
      S[storage-api v1.89.12<br/>bucket prive pieces]
      DB[(Postgres 17.6.1.136<br/>public, archive_bolt, extensions)]
    end
    CR[crontab hote<br/>sauvegarde, gps, evenements,<br/>controle, courriels]
  end
  W -->|/auth /rest /storage/v1/object /functions| C
  A -->|/rest/v1/rpc appareil_* + X-SIGTB-Jeton| C
  C --> K
  K --> G & P & E & S
  P --> DB
  E --> DB
  S --> DB
  CR -->|docker exec psql| DB
```

Preuves : images `deploy/vps/docker-compose.yml` l. 29, 67, 110, 135, 161, 204 ; port lie a `127.0.0.1` l. 47 ; chemins exposes `deploy/vps/sigtb.caddy` (`@api`, `@stockage`, `@fonctions`, refus 404 de `/pg`, `/graphql`, `/realtime`, `/storage/v1/s3`) ; taches `docs/SIGTB_DEPLOYMENT_RUNBOOK.md` 6.1.

## 3. Couches et responsabilites

| Couche | Etat constate | Preuve | Cible | Classe |
|---|---|---|---|---|
| Frontend web | React 18, TS, Tailwind ; 276 `.tsx`, 175 `.ts` ; 53 dossiers (erratum de la relecture du 2026-11-23 : 51) sous `src/components` ; navigation par hash (`lireRoute(window.location.hash)`, `src/App.tsx` l. 23) et `switch` de vues (l. 172 et suivantes) ; 73 `lazy(` dans `App.tsx` | `src/` | Routeur declaratif interne (sans nouvelle dependance) ; une page par geste (D-090) | AMELIORER |
| Acces aux donnees web | Client unique `src/lib/supabase.ts` ; 866 appels `.from(` et 240 RPC distinctes appelees depuis `src` | grep | Lecture par vues `security_invoker`, ecriture par RPC uniquement | REFACTORISER |
| Ecritures directes depuis l'interface | 27 tables ecrites (liste nominative doc 07 section 4 ; « au moins 30 » dans la premiere version) par `.from(x).insert/update/delete/upsert` (ex. `settings`, `vehicles`, `drivers`, `sites`, `contrats`, `maintenance_orders`, `stock_items`, `payroll_records`, `habilitations_requises` en `delete`) | grep `src/components` | Remplacer par fonctions serveur journalisees ; RLS d'ecriture retiree ensuite | CORRIGER |
| PWA hors ligne | `public/sw.js` : coquille seulement, jamais `/rest`, `/auth`, `/storage`, `/functions` ; file `src/lib/offline.ts` vers `synchroniser_saisies_mobile` (liste blanche `sync_operations_autorisees`, idempotence `client_id`) | fichiers cites | CONSERVER | CONSERVER |
| Android | 33 fichiers `.kt`, 37 `@Test` ; en-tete `X-SIGTB-Jeton` (`reseau/ApiTerrainHttp.kt`, `Routes.kt`) | `android/` | Sortie sur tablette reelle (A8 de D-150) | A TESTER |
| API | PostgREST RPC et vues, session GoTrue ; 11 fonctions `appareil_*`/pieces executables par `anon` avec jeton d'appareil | `docs/28` | Deux portes seulement (`SIGTB_API_CONTRACTS.md` 1) | CONSERVER |
| Services metier | 960 noms de fonctions crees (comptage brut ; 959 en ne retenant que la derniere definition, doc 01) crees dans les migrations ; 860 occurrences `SECURITY DEFINER` ; `SET search_path = ''` verifie par pgTAP lot par lot (tests 03, 47, 48, 49, 64, 66, 71, 72) | grep | Un schema logique par domaine (voir 4), convention de nommage verbe_objet deja suivie | CONSOLIDER |
| Edge Functions | 4 fonctions, 1141 lignes ; `geofence-monitor` non exposee par Caddy et sans controle d'appelant, lit en `service_role` | `supabase/functions` | Retirer ou rebrancher `geofence-monitor` sur `positions_gps` | CORRIGER |
| Taches planifiees | crontab hote + `docker exec psql` ; `pg_cron` present mais non active | RUNBOOK 6.1 | CONSERVER tant que la pile est partagee | CONSERVER |
| Stockage | bucket prive `pieces`, `pieces_jointes` (jamais de suppression), corps borne a 11 Mo par Caddy | `20261121200000_pieces_jointes.sql`, `sigtb.caddy` | CONSERVER ; verifier `X-SIGTB-Jeton` via storage-api (point ouvert 6 de la spec securite) | A TESTER |
| Geospatial | PostGIS installe dans `extensions` si disponible, repli sans colonne `geom` sinon | `20261203090000_positions_gps.sql` l. 41 a 50 | CONSERVER le repli ; voir doc 29 | CONSERVER |

## 4. Frontieres de modules (bounded contexts)

Les 314 tables du schema `public` (doc 27) se regroupent en 15 domaines. La frontiere est logique (prefixe, droit `has_module_*`, fonctions proprietaires), pas physique : un schema Postgres par domaine est **deconseille** a ce stade (toutes les politiques, vues et 960 fonctions referencent `public.`, une migration de schema serait massive et non additive).

```mermaid
flowchart TB
  ID[Identite, droits, parametres<br/>profiles, droits_utilisateur,<br/>delegations_droits, settings]
  REF[Referentiels<br/>sites, vehicles, drivers,<br/>suppliers, contrats]
  EXP[Exploitation<br/>objectifs, postes, decisions_dispatch,<br/>trips, trip_events]
  PES[Pesee et releves<br/>tickets_pesee_cbg, releves_cbg,<br/>rapprochements_pesee, releves_compteur]
  FIC[Fiches papier<br/>fiches_terrain, fiches_*_lignes]
  FIN[Facturation et finance<br/>reconciliations, factures,<br/>encaissements, factures_fournisseur]
  COU[Couts<br/>pointages_engins, immobilisations,<br/>carburant, pneus, stocks, achats]
  TER[Terrain<br/>iot_devices, services_appareil,<br/>positions_gps, evenements_operationnels]
  DOC[Documents et preuves<br/>documents*, pieces_jointes, rapports_figes]
  PIL[Pilotage et controle<br/>dossiers_controle, regles_controle,<br/>notifications, alerts]
  ID --> REF --> EXP
  TER --> EXP
  FIC --> EXP & PES & COU
  EXP --> PES --> FIN
  REF --> FIN
  COU --> FIN
  EXP & PES & FIN & COU --> DOC
  EXP & PES & FIN & COU & TER --> PIL
```

Regles de frontiere proposees (a consigner en decision avant code) :

| Regle | Contenu | Etat |
|---|---|---|
| F1 | Un domaine n'ecrit jamais dans les tables d'un autre ; il appelle sa fonction publique (exemple : `saisir_ligne_fiche` appelle `declarer_immobilisation`, D-105) | Suivie pour les fiches ; non verifiee globalement |
| F2 | Les lectures transverses passent par des vues `security_invoker = true` (90 vues, 105 mentions de `security_invoker` dans les migrations) | Majoritairement suivie |
| F3 | La chaine J1 ne depend d'aucun domaine J4 (HSE, ESG, MG) | A verifier par graphe `pg_depend` (HYPOTHESE) |
| F4 | Les tables Bolt sans lecteur sortent de `public` vers `archive_bolt` (doc 27, section 6) | 38 deja deplacees (D-071) ; vague 2 a decider |

## 5. Transactions et concurrence

| Mecanisme | Usage constate | Preuve |
|---|---|---|
| Une fonction = une transaction | Chaque RPC PostgREST s'execute dans sa transaction ; chaque migration aussi (`psql -1`, `appliquer-migrations.sh` l. 41) | scripts cites |
| Verrous de ligne | `FOR UPDATE` sur l'objet pilote (ex. `appareil_echanger_invitation`, `20261202090000_appareils.sql` l. 547) ; `FOR UPDATE SKIP LOCKED` pour la file des courriels | `envoyer-courriels.sh` en-tete |
| Concurrence optimiste | Chaine lineaire de verifications, refus 40001 sur verification concurrente | `SIGTB_OPERATIONS_TRANSPORT_EVENT_MODEL.md`, section Corrections |
| Exclusion temporelle | Contraintes d'exclusion `btree_gist` sur les associations appareil/camion | `20261202090000_appareils.sql` l. 196 a 203 |
| Idempotence | `client_id` des saisies mobiles et des evenements terrain | `sync_mobile_operations`, `evenements_operationnels.client_id` |

Ecart : l'enregistrement d'une migration dans `schema_migrations` est une instruction separee apres le fichier (`appliquer-migrations.sh` l. 41 a 43) ; une coupure entre les deux reapplique le fichier au passage suivant. Sans effet tant que les migrations restent idempotentes (regle 6 de `CLAUDE.md`).

## 6. Evenements

Trois familles coexistent, sans enveloppe commune (detail doc 28, section 4) :

| Famille | Tables | Nature |
|---|---|---|
| Journal d'etat du voyage | `trip_events` (immuable, `survenu_le` / `enregistre_le`, `origine` declare/detecte/valide) | Fait valide du cycle |
| Faits terrain a qualifier | `evenements_operationnels` (+ `_journal`, `evenements_types`, 11 types) | Fait brut, ne change jamais l'etat d'un voyage (D-159) |
| Journaux par objet | 37 tables publiques (38 avec `reoptimization_events`, archivee dans `archive_bolt` ; relecture du 2026-11-23) `*journal*` / `*_evenements` / `*events` (ex. `factures_journal`, `immobilisations_journal`, `appareils_evenements`) | Audit metier |
| Vue de lecture unifiee | `v_journal_voyage` (14 sources) | Lecture seulement |

Cible : pas de bus externe. Une **vue d'enveloppe** `v_evenements_metier` (identifiant, type normalise, objet, date metier, date de reception, acteur, source, statut, correlation) au-dessus des journaux existants, sur le modele de `v_journal_voyage`, plus une table de sortie (outbox) seulement le jour ou une integration externe l'exige (declencheur : accord partenaire, section 9 du bloc 1).

## 7. Permissions (resume ; detail doc 31)

```mermaid
flowchart LR
  U[auth.uid] --> PR{profiles.status = active}
  PR -->|non| REF[refus]
  PR --> DU{droits_utilisateur<br/>ligne pour le module ?}
  DU -->|oui| N[niveau de la ligne]
  DU -->|non| RP[role_permissions du role]
  N & RP --> W[has_module_view / has_module_write]
  DL[delegations_droits en vigueur<br/>delegation_effective] --> W
  W --> SP[site_permis / voyage_permis / vehicule_permis]
  SP --> SEP[separation_violee<br/>auteur ou delegant != validateur]
  SEP --> AAL[garde_aal2 si mfa_exige]
```

Preuves : `has_module_write` `20261121140000_organisation.sql` l. 894 a 921 ; `site_permis` l. 318 a 334 ; `delegation_effective` l. 814 a 829 ; `separation_violee` l. 1403 a 1419 ; `garde_aal2` `20261114130000_garde_aal2.sql`.

## 8. Notifications et alertes

| Canal | Ecriture | Lecture | Preuve |
|---|---|---|---|
| `alerts` (table Bolt reprise) | `actualiser_alertes`, insertions par `decisions_hse` et `voyages_depart_journal` | `TopBar.tsx` l. 94, `DashboardView.tsx` l. 195, `Pneus/socle.ts` l. 220 | grep |
| `notifications` | fonctions de validation (D-056, `20261117180000_validations_notifications.sql`) | `MesValidationsView.tsx` l. 61 | grep |
| `notifications_sortie` | file des courriels du centre de controle | cron `envoyer-courriels.sh` toutes les 2 minutes, SMTP de GoTrue | `deploy/vps/envoyer-courriels.sh` |
| `dossiers_controle`, `regles_controle` | `verifier_delais_controle` (cron minute) | Centre de controle | RUNBOOK 6.1 |

Ecart : **trois boites d'alerte concurrentes** (`alerts`, `notifications`, dossiers du centre de controle). Cible : `dossiers_controle` comme file unique de ce qui demande une action, `notifications` comme boite personnelle derivee, `alerts` gelee puis lue par une vue de compatibilite. Classe : FUSIONNER.

## 9. Documents et stockage

Moteur documentaire en base (`documents_modeles` versionnes, `documents_etapes` figees par document, numerotation `<CODE>-AAAA-NNNNN`, cachets, signatures internes) et rendu PDF par la fonction Edge `document-pdf` (droits verifies par les fonctions SQL avec le jeton de l'appelant, `document-pdf/index.ts` l. 15 et 62). Fichiers dans le bucket prive `pieces`. Cible : CONSERVER ; une seule table de pieces (`pieces_jointes`) pour toutes les preuves (tickets, releves, livraisons, photos tablette), `documents_fournisseurs` et `vehicle_documents` en metadonnees pointant vers elle.

## 10. Geospatial, mobile et synchronisation

| Sujet | Constat | Ecart | Cible |
|---|---|---|---|
| Source GPS | `positions_gps` est la source unique (D-156) ; `ingest_gps_data` n'ecrit plus que dans `positions_gps` (`20261203090000_positions_gps.sql` l. 556 et 1095) | `DashboardView.tsx` l. 198 lit `vehicle_tracking` ; `LiveMapView.tsx` l. 129, `VehicleDetailModal.tsx` l. 119 et 180, `IoTDashboardView.tsx` l. 32 lisent `iot_gps_readings`, deux tables qui ne sont plus alimentees depuis D-156 | Rebrancher ces ecrans sur `v_dernieres_positions` ; geler les deux tables (CORRIGER) |
| Fraicheur | `v_dernieres_positions` expose age, fraicheur, qualite | Les ecrans heritiers n'exposent pas la fraicheur selon la meme regle (HYPOTHESE, non relu ecran par ecran) | Regle 5 de `CLAUDE.md` |
| Sync | Deux portes : `synchroniser_saisies_mobile` (PWA, comptes) et `appareil_synchroniser` (tablette, jeton) | Deux listes blanches a maintenir (`sync_operations_autorisees` et liste de `appareil_synchroniser`) | Une liste blanche partagee (AMELIORER) |
| Hors ligne Android | Room + WorkManager | Jamais essaye sur tablette (`00_CADRE`) | Critere de sortie A8 |

## 11. Reporting et observabilite (resume ; detail doc 32)

Reporting en base : vues d'indicateurs, `rapports_figes` (instantanes), export cote client (`src/lib/exports.ts`, `src/lib/rapports.ts`). Observabilite : journaux fichiers `/var/log/sigtb*`, aucun outil de supervision ni d'alerte technique (RUNBOOK 6.3). Cible minimale : une tache cron de sante (conteneurs, age de la derniere sauvegarde, derniere ligne de chaque journal, file `notifications_sortie` en echec) qui ecrit dans `dossiers_controle` et envoie un courriel par la file existante.

## 12. Ecarts entre documents et code

| Document | Affirmation | Constat |
|---|---|---|
| `SIGTB_QUALITY_GATE.md` 1 | Baselines 37 tsc / 165 lint | `.github/ci-baseline.env` : `TSC_BASELINE=0`, `LINT_WARN_BASELINE=41` ; la porte est perimee |
| `CLAUDE.md` etat connu | 81 unitaires, 40 E2E, 254 assertions pgTAP | 69 fichiers `*.test.ts(x)` (398 `it`/`test`), 50 specs E2E (158 `test(`), 81 fichiers pgTAP (2774 assertions declarees par `plan(n)`) |
| `CLAUDE.md` etat connu | « 129 migrations Bolt archivees » | `supabase/migrations_bolt_archive` contient 130 fichiers ; 129 fichiers actifs dans `supabase/migrations` |
| `SIGTB_ARCHITECTURE_CIBLE.md` 3.2 | Android « a creer » | `android/` existe (33 `.kt`) |
| Horodatage des migrations | Convention « nouveau fichier horodate » | 50 migrations portent une date posterieure au 2026-11-22 (jusqu'a `20261207110000`) ; voir risque R-ARCH-1 |

## 13. Risques d'architecture

| Id | Risque | Preuve | Mesure proposee |
|---|---|---|---|
| R-ARCH-1 | Ordre des migrations divergent entre production et rejeu : `appliquer-migrations.sh` applique tout fichier non enregistre, quel que soit son rang (l. 34 a 45). Une migration datee du calendrier reel (ex. `20261123...`) serait appliquee en dernier en production mais avant les `202612xx` au rejeu ; un `CREATE OR REPLACE` de la meme fonction donnerait deux versions differentes | Noms de fichiers ; script | Regle : horodatage strictement superieur au dernier fichier ; controle dans `ci-qualite.sh` (refus d'un fichier plus ancien que le dernier de `main`) |
| R-ARCH-2 | Ecritures directes de l'interface sur 27 tables (44 sites d'appel, liste doc 07 section 4) (contournement du journal) | Section 3 | Lot de remplacement par RPC, ecran par ecran |
| R-ARCH-3 | Sources GPS heritees lues par 4 ecrans | Section 10 | CORRIGER avant J3 |
| R-ARCH-4 | 959 fonctions distinctes, dont des heritages Bolt encore executables (ex. `log_user_activity`) | doc 31 | Inventaire `pg_proc` en production et revocation des non appelees |
| R-ARCH-5 | Pas de supervision technique | RUNBOOK 6.3 | Section 11 |

## 14. Decisions a demander

1. Adopter formellement le monolithe modulaire en base (sections 1 et 4) comme architecture de reference. Defaut : adopte, aucune consequence de code.
2. Regle d'horodatage monotone des migrations (R-ARCH-1). Defaut : appliquee des la prochaine migration.
3. Fusion des boites d'alerte (section 8). Defaut : `dossiers_controle` file unique, `alerts` gelee.
