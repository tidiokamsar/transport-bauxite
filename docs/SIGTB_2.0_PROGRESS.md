# SIGTB 2.0 - Suivi de progression et etat de reference

> **Erratum du 2026-11-15 (D-070).** Des entrees de ce document portent les dates du 2026-11-16, du 2026-11-17 ou du 2026-11-18. Ces dates sont fausses : le travail correspondant a ete fait le 2026-11-15. L'horodatage des commits et l'heure du serveur, lus par `date -u`, le confirment. Les entrees sont laissees telles quelles pour la tracabilite ; seul cet erratum les corrige. Les numeros de migration `20261116...` a `20261120...` sont des identifiants de sequence, pas des dates : les versions deja appliquees en production ne sont pas renommees.


Reference : [SIGTB_2.0_CAHIER_DES_CHARGES.md](SIGTB_2.0_CAHIER_DES_CHARGES.md) (CDC 2.0).
Etablissement : 2026-11-06, commit de base `aa67ccc` (branche `main`).
Ce document est le livrable du LOT 00 (audit et etat de reference) et le
tableau de suivi exige par le CDC section 44.

## 1. Statuts utilises (CDC section 44)

Un statut n'est jamais promu sans preuve. On ne confond pas developpe,
teste, valide et deploye.

| Statut | Signification | Preuve exigee |
|---|---|---|
| Absent | Rien dans le code ni le schema | - |
| Maquette | Ecran present mais donnees inventees (`Math.random`) ou calcul fictif | - |
| Existant | Code et schema reels, non confrontes au CDC 2.0 | - |
| A corriger | Existant mais ecart identifie au CDC 2.0 | Ligne d'ecart dans ce document |
| En developpement | Branche ouverte | Branche, PR en cours |
| Teste | Tests automatises verts | Fichiers de test, run CI |
| Valide | Scenarios AT-xxx rejoues avec le metier | PV de recette |
| Deploye | Migrations et fonctions appliquees sur l'environnement cible | Sortie `supabase db push` / `functions deploy`, date |

## 2. Etat du socle au 2026-11-06

| Indicateur | Valeur mesuree | Exigence CDC 41 |
|---|---|---|
| `npm run typecheck` | 37 erreurs (baseline cliquet 37) | 0 erreur |
| `npm run lint` | 0 erreur, 243 avertissements au 2026-11-08 (baseline 243) | 0 erreur bloquante : OK |
| `npm run build` | OK | OK |
| Tests automatises | Outillage installe (D-007, PR #15) : Vitest 46 tests + 2 `todo`, Playwright 2 tests E2E, pgTAP 39 assertions RLS au 2026-11-09. Tests RLS executes par `npm run test:rls:rejeu` sur une base rejouee (pas encore via `supabase test db`, D-009) | Unitaires, integration, RLS, E2E, charge, offline, restauration |
| CI GitHub Actions | Jamais executee : tous les runs en `startup_failure` (facturation Actions, depot prive) | GitHub Actions operationnelle |
| Migrations | 2026-11-09 (D-017) : base de reference generee depuis les 88 migrations Bolt qui rejouent sur 129 (140 tables, toutes avec RLS ; 53 politiques), puis Tranche 0, N4, D-012 et tables manquantes : 6 migrations, 0 echec. Les 129 migrations Bolt sont archivees (`supabase/migrations_bolt_archive`) | Rejouables (CDC 33) : OK |
| PostGIS | Non installe (seule extension : `uuid-ossp`) ; les geofences calculent sans PostGIS | Obligatoire (CDC 5, 29, 30) |
| Projet Supabase de l'app | `bprfctzqplahvrepxgrw`, absent du compte Supabase connecte | Acces requis pour deployer |
| Tranche 0 securite | **Deployee et verifiee le 2026-11-09** sur le VPS (avec N4 et D-012) : 39 assertions RLS sur la base du serveur (HEBERGEMENT_VPS section 9) | RLS restrictive, anti-escalade |
| `Math.random` dans `src/` | 36 occurrences dans 13 fichiers (AI, Analytics, FleetOptimizer, Invoices, Notifications, Purchases, QuickActions) | CDC 27 et 32 : aucune donnee inventee |
| Application mobile | Absente | React Native / Expo + SQLite (CDC 24) |
| Hors ligne web | `src/lib/offline.ts` : file en `localStorage`, identifiant fictif renvoye (C11) | SQLite, idempotence, PENDING_SYNC |

Incidents de poste traites le 2026-11-06 (non lies au code) :
`src/components/Trips/TripsView.tsx` vide dans l'arbre de travail (restaure
depuis git) et `node_modules` partiellement corrompu (12 fichiers JS a
0 octet, dont le plugin ESLint `unused-imports`, reinstalle par `npm ci`).

## 3. Matrice exigences CDC 2.0 -> existant

Evaluation sur le schema (migrations) et le code, sans base distante.
Colonne « LOT » : lot du CDC section 39 qui portera le travail.

| CDC | Exigence | Existant verifie | Statut | LOT |
|---|---|---|---|---|
| 3, 4.1 | Multi-societes, filiales, BU, centres de couts | Tables `sites`, `departments` ; pas de `organizations` ni `business_units` ; aucune donnee rattachee a une organisation | Absent | 02 |
| 4.2 | Utilisateurs : MFA, historique connexions, sessions | `profiles`, `user_activity_logs` ; aucun MFA | A corriger | 01, 02 |
| 4.3 | Droits role x organisation x site x perimetre | `role_permissions` + `has_module_write(module)` : role x module seulement ; pas de `user_site_scopes` | A corriger | 02 |
| 5 | Referentiel sites (code, coordonnees, fronts, pistes, ponts-bascules...) | `sites` : nom, type, `location` texte libre, actif. Geofences polygone/cercle sans PostGIS | A corriger | 02, 08 |
| 6 | Production Planning (objectifs, ressources, rattrapage) | Migration `20261110150000` (D-023) : `objectifs_production` versionnes (plan initial et revise, revision et annulation motivees), `definir_objectif` / `annuler_objectif`, vue `v_realisation_objectifs` (tonnes livrees par date, site, shift), `statistiques_rotation` ; ecran Planification (realisation, projection au rythme constate, rythme requis, camions necessaires sur 14 jours, ressources disponibles) ; objectif repris par le tableau de bord. Absents : objectifs par destination, contrat, transporteur, materiau ; scenarios de rattrapage (6.4) ; causes de retard | En developpement | 03 |
| 7 | Shift Management (responsable, equipe, passation, rapport de cloture) | `work_shifts` = definitions horaires (nom, debut, fin) ; `trips.shift_id` ; pas d'instance de shift ni de cloture | A corriger | 03 |
| 8 | Command Center (source, fiabilite, fraicheur par indicateur) | `Dashboard` nettoye en Vague A (KPI reels) ; aucune metadonnee source / fiabilite / heure | A corriger | 04 |
| 9.1 | Referentiel vehicules complet | `vehicles` existant ; pas de proprietaire / exploitant / transporteur / contrat | A corriger | 05 |
| 9.2 | 11 statuts vehicule | enum `vehicle_status` : `active`, `maintenance`, `immobilized`, `sold` (4) | A corriger | 05 |
| 9.3, 10 | Flotte sous-traitants, gestion transporteurs | Aucune table `transporters`, aucune colonne de propriete | Absent | 05 |
| 11 | Smart Dispatch (deterministe puis OR-Tools, decision humaine historisee) | Migration `20261110180000` (D-024) : `decisions_dispatch` (recommandation, decision, motif, auteur), `preparer_voyages`, `decider_affectation` (contraintes serveur : camion actif benne, chauffeur actif au permis valide, engin actif, un chauffeur par camion et par shift) ; ecran Dispatch : preparation du shift depuis l'objectif, recommandations deterministes expliquees (camion le moins charge, chauffeur habituel, file de chargement la plus courte), acceptation, modification, refus, voyages a reaffecter apres panne, journal. Absents : position, distance, files reelles, carburant, pistes, objectifs configurables, OR-Tools. `dispatch_assignments` (Bolt) non reprise ; registre des stocks magasin D-044 deploye le 2026-11-15 (7abf1b6) (pgTAP 28, 17 assertions) ; interventions du loueur D-049 deployees le 2026-11-16 (b2d81d8) (pgTAP 32, 13 assertions) | En developpement | 09 |
| 12 | Cycle voyage 14 etats + 4 exceptionnels, evenements detectes / declares / valides | Migration `20261110120000` : `trips.etat` (18 etats), journal immuable `trip_events`, transitions par `creer_voyage` / `avancer_voyage` seulement (garde sur la table) ; `trip_status` deduit de l'etat ; ecran Voyages & Rotations (liste du jour, fiche, chronologie). Evenements « detectes » (GPS) et « valides » non produits | En developpement | 06 |
| 13 | Ponts-bascules, tickets, controles de doublon, tonnes chargees / livrees / acceptees | `weighings` (trip, ticket, brut, tare, net, photo) ; `ticket_number` sans contrainte d'unicite ; pas de referentiel pont-bascule ni de calibration ; une seule notion de poids net | A corriger | 07 |
| 14 | Tracabilite matiere (lots, stockpiles) | Aucune table | Absent | 07 |
| 15 | GPS : precision, source, qualite, fraicheur ; pas de position ancienne affichee en direct | Positions reelles depuis PR #7 (« sans donnees » sinon) ; Edge Function `iot-ingestion` ; champs precision / qualite / fraicheur non verifies | A corriger | 08 |
| 16 | Road Intelligence | Aucune table de troncons | Absent | 15 |
| 17 | Fuel 360 (cuves, stations, reconciliation, anomalies) | Ecrans sur donnees reelles (D-030) : pleins et cuves au prix saisi, `consommation_carburant` (L/t, L/h), `anomalies_carburant` (regles affichees, seuil saisi), jauges connectees ; plus de valeurs fixes. Absents : reconciliation cuve / distributions, stations | En developpement | 10 |
| 18 | Maintenance, immobilisations, blocage dispatch | Migration `20261110210000` (D-022, D-025) : `immobilisations` (engin, debut, fin, cause, imputation loueur / exploitant / a determiner, reference du loueur), journal immuable, fonctions declarer / cloturer / corriger / annuler (motif), statut de l'engin mis a jour, donc dispatch et planification bloques ; `heures_immobilisation` par imputation ; ecran Immobilisations (arrets en cours, heures du mois, disponibilite, export). `maintenance_orders` (ordres d'atelier Bolt) laissee hors perimetre | En developpement | 11 |
| 19 | Pneus individuels | registre `tires` et journal `pneus_operations` (D-052), ecran Pneus ; tables `tire_*` de Bolt inutilisees | Deploye (D-052) | 11 |
| 20 | Stocks et achats | registre des stocks D-044 ; circuit achat par fonctions serveur, reception vers stock (D-053) | Deploye (D-044, D-053) | 11 |
| 21 | Engins (chargeuses, pelles) : a Nimba, 2 chargeuses Caterpillar et 1 pelle (D-011) | Aucune table `equipment` | Absent | 03, 05, 11 |
| 22 | Chauffeurs, RH, securite | habilitations D-051 ; controle avant depart, incidents et actions correctives D-054 deployes le 2026-11-17 (04140d7) ; paie a revoir | En developpement | 05, 15 |
| 23 | Contrats, decomptes, rentabilite | `invoices`, `payments`, module Costs ; pas de `contracts`, `settlements`, `cost_entries` ; `Math.random` dans Invoices | A corriger | 12 |
| 24 | Mobile Offline-First (Expo, SQLite) | Aucune application ; `offline.ts` web non conforme (C11) | Absent | 13 |
| 25 | Portails sous-traitants et clients isoles | `ClientPortal` (1 fichier, filtrage par client non verifie) ; pas de portail sous-traitant | A corriger | 17 |
| 26 | Digital Twin, replay, what-if | Aucun | Absent | 14 |
| 27 | AI Copilot sans donnees inventees | Maquettes `AI` supprimees (D-030) ; analyses reelles a la place : fiabilite des engins (pannes, MTTR, MTBF), performance des chauffeurs ; aucun copilote | A construire (LOT 16) | 16 |
| 28, 37 | KPI centralises dans des vues de reference | KPI recalcules ecran par ecran ; Analytics en maquette | A corriger | 04 |
| 31 | Event Engine, outbox, idempotence | `tracking_events`, `user_activity_logs` seulement | Absent | 06 |
| 32 | Statuts de qualite de donnee | Aucun | Absent | 04, 06 |
| 34 | API versionnee `/api/v1/...` | Acces PostgREST direct ; 2 Edge Functions (`iot-ingestion`, `geofence-monitor`) | Absent | 06+ |
| 35 | Securite (RLS restrictive, multi-sites, MFA, rate limit, sauvegardes) | Tranche 0 mergee non deployee ; pas de MFA, pas de cloisonnement site | A corriger | 01, 02 |
| 41 | Tests et CI | 0 test ; CI jamais executee | Absent | 01, 18 |

## 4. Lecture

1. Le code Bolt couvre surtout la gestion administrative de flotte (CDC 9,
   17, 18, 19, 20, 22, 23 partiels). Le coeur du CDC 2.0 (planification,
   cycle voyage, pesee et acceptation, dispatch, evenements, qualite de
   donnee, multi-organisation) est absent ou en maquette.
2. Trois ecarts structurants touchent le schema existant et doivent etre
   traites avant toute nouvelle fonctionnalite : dimension organisation /
   site sur les donnees et les droits (LOT 02), cycle voyage et journal
   d'evenements (LOT 06), PostGIS (LOT 02 / 08).
3. Les modules en maquette (AI, FleetOptimizer, Analytics, une partie de
   Dashboard historique) sont contraires aux CDC 27 et 32. Ils seront
   reconstruits par les LOT 09 et 16 : les polir en l'etat (Vague D du plan
   de revue) n'a pas de valeur.
4. Le LOT 01 n'est pas termine tant que la Tranche 0 n'est pas deployee et
   verifiee et que la CI ne s'execute pas : c'est le premier bloqueur.

## 5. Tableau de suivi par lot

| LOT | Intitule | Statut | Dependances | Bloqueurs / risques | PR |
|---|---|---|---|---|---|
| 00 | Audit et etat de reference | En developpement : livrables CDC 43 merges (MASTER_PLAN, ARCHITECTURE, DATABASE_MODEL, SECURITY, DEPLOYMENT, TEST_PLAN) ; contexte Nimba (D-011) | - | Base distante non inspectee (acces Supabase) ; cartographie a refaire sur le dump D-009 ; modele de location parametrable (D-013) | #19 |
| 01 | Securite et qualite du socle | Deploye le 2026-11-09 sur le VPS (Tranche 0, N4, D-012, base de reference D-017, PR #25) ; outillage de test (PR #15), correctif Tranche 0 (D-008, PR #16), rejeu des migrations (PR #18), durcissement `is_admin` (PR #20) merges ; alignement `role_permissions` (D-012, PR #22) merges ; droits d'acces aux modules par utilisateur (D-036) : attribution specifique prime sur la matrice du role, journalisee, pgTAP 20 (25 assertions), 3 E2E ; assainissement D-042 deploye le 2026-11-15 (94ce255 : plus de suppression d'enregistrements metier depuis le navigateur, ecrans fabriques retires) ; MFA cote client D-045 deploye le 2026-11-15 (d34b10c) (inscription TOTP, verification a la connexion, activation de l'exigence par l'administrateur) ; revue a posteriori de D-041 a D-062 corrigee (D-072) et restauration avec conservation des droits (D-073), deployees le 2026-11-16 (16f149e) : pgTAP 52 a 56 (143 assertions), 50 fichiers OK sur la base du serveur ; erreurs TypeScript a 0 (PR #80) | 00 | Facturation GitHub Actions ; acces projet Supabase ; rotation mot de passe admin ; 41 migrations Bolt non rejouables (D-009, apres P2) ; droits d'acces aux modules par utilisateur, au-dessus de la matrice role x module (D-036) | #2, #4, #7 a #11, #15, #16, #18, #20, #22 |
| 02 | Organisation Enterprise et referentiels | En developpement : phase 1 perimetre site (D-038) ; referentiel `organisations`, rattachement des sites, `drivers.site_id`, `site_permis`, lectures et ecritures bornees par site (vehicles, trips, drivers, fiches_terrain) ; pgTAP 22 (18 assertions), 2 E2E ; phase 2 gardes d'ecriture (D-039 : declencheurs site_permis sur trips, vehicles, drivers, fiches, pointages, immobilisations, pgTAP 23) et socle MFA/AAL (D-040 : garde_aal2 activee par le reglage mfa_exige, pgTAP 24) ; phase 3 D-046 deployee le 2026-11-15 (c1f4bfe) : perimetre etendu (pleins, maintenance, pneus, documents, incidents, pesees, alertes) et retrait des politiques administrateur non bornees ; infrastructures et fermetures de site D-047 deployees le 2026-11-15 (d11cf3c) | 01 | Inscription TOTP et ecran de facteurs a faire ; le reste du referentiel Enterprise a construire | en cours |
| 03 | Production Planning et Shift Management | Deploye le 2026-11-10 (#33) : planification v1 (etape 3 de la reprise, D-023), pgTAP 10 (18 assertions), 5 unitaires, 5 E2E ; shift management (CDC 7 : responsable, passation, cloture) non commence ; postes de travail D-048 deployes le 2026-11-15 (db7709c) (ouverture, passation, equipe, evenements, cloture validee ; pgTAP 31, 14 assertions) | 02 | Remplace la partie planification de FleetOptimizer ; droits `planning` a confirmer par le proprietaire ; perimetre par site (LOT 02) | #33 |
| 04 | Command Center et KPI | A corriger | 03, 06 | KPI a centraliser en vues SQL | - |
| 05 | Flotte mixte et sous-traitants | Absent ; habilitations des chauffeurs D-051 deployees le 2026-11-16 (2d5c3cb) (pgTAP 34, 10 assertions) | 02 | Enum `vehicle_status` a etendre sans casser l'existant ; flotte louee : camions bennes au km, chargeuses et pelle a l'heure, type de facturation et tarif par engin (D-033) ; tracteurs et semi-remorques, 2 chargeuses et 1 pelle (D-011) | - |
| 06 | Cycle de transport et Event Engine | En developpement : cycle voyage v1 (etape 2 de la reprise) : 18 etats, journal `trip_events`, fonctions serveur, ecran Voyages & Rotations, demo avec chronologie ; pgTAP 09 (16 assertions), 4 E2E | 02, 05 | Perimetre par site (LOT 02) ; tickets de pesee et unicite (LOT 07) ; evenements detectes (LOT 08) ; outbox (CDC 31) | #32 (deployee le 2026-11-10) |
| 07 | Pesee, livraison et tracabilite | En developpement : D-037 remplace D-035 ; ticket de pesee CBG au depot integre au voyage et a la fiche FR, preuve append-only (ticket, brut, tare, net calcule, date, document) ; rectification motivee par un autre utilisateur, conservee en historique et signalee a examiner ; aucune nouvelle pesee physique par Kogon ; releves kilometriques et distances validees D-043 deploye le 2026-11-15 (6e88e61) (pgTAP 27, 19 assertions ; 4 unitaires ; 2 E2E) ; releves CBG et rapprochement des tickets D-050 deployes le 2026-11-16 (6b55549) (pgTAP 33, 11 assertions) ; pieces justificatives D-083 developpees et testees le 2026-11-16 (branche `lot-23/pieces-jointes`, pgTAP 64, 49 assertions), non fusionnees ni deployees | 06 | Unicite des tickets sur donnees existantes ; recette metier avant premiere saisie reelle ; devise du justificatif CBG a confirmer | #45 |
| 08 | GPS, IoT et cartographie | A corriger | 02, 06 | PostGIS ; protocoles traceurs reels inconnus | - |
| 09 | Smart Dispatch et Optimization Engine | Deploye le 2026-11-10 (#34) : dispatch v1 deterministe (etape 4 de la reprise, D-024), pgTAP 11 (17 assertions), 5 unitaires, 4 E2E | 05, 06, 08 | Service Python OR-Tools a cadrer ; position et files reelles (LOT 08) | #34 |
| 10 | Fuel Intelligence 360 | Deploye : D-034 (livraisons CBG, prix reel, controle des factures, valorisation ponderee) ; registre des mouvements D-041 deploye le 2026-11-15 (8144424) (stockages, reception mesuree et acceptee, transferts, distributions par fiche, inventaires, annulation par contre-mouvement, separation saisie / decision ; pgTAP 25, 25 assertions ; 4 unitaires ; 2 E2E) | 02, 06 | Valorisation par stockage, import des documents CBG et jauges connectees a venir | #51 |
| 11 | Maintenance, pneus et stocks | En developpement : immobilisations des engins loues (D-025), pgTAP 12 (18 assertions), 5 unitaires, 3 E2E ; cycle de vie des pneus D-052 deploye le 2026-11-16 (165d2ea) (pgTAP 35, 17 assertions) ; circuit achat D-053 deploye le 2026-11-17 (7f11af4) (pgTAP 36, 15 assertions) ; registre des stocks magasin D-044 deploye le 2026-11-15 (7abf1b6) (pgTAP 28, 17 assertions) ; interventions du loueur D-049 deployees le 2026-11-16 (b2d81d8) (pgTAP 32, 13 assertions) | 05 | Branchement des heures d'immobilisation au decompte de location (LOT 12) | branche `lot-11/immobilisations` |
| 12 | Finance, contrats et rentabilite | En developpement : phase 5 (D-032 : controle des factures Neemba, notification, regularisation ; pgTAP 19, 17 assertions ; 2 E2E) ; facturation par engin (D-033 : tarif et unite par engin au dossier contractuel, controle loueur au km sur les releves des voyages et a l heure sur les pointages, pgTAP 21, E2E etendues) ; phase 4 deployee le 2026-11-11 (#40, D-031) ; phase 3 deployee le 2026-11-11 (#38, reconciliation mensuelle et factures, D-029) ; phase 2 deployee le 2026-11-11 (#37, fiches terrain, D-028) ; phase 1 deployee le 2026-11-11 (#36) : role `contract_manager`, fiche `societe`, dossier contractuel (contrats, avenants, tarifs, engagements, journal), pgTAP 13 (17 assertions), 2 unitaires, 3 E2E ; moteur de decompte v1 (#23) ; 05, 07 ; paiements fournisseurs et controle a posteriori D-055 deployes le 2026-11-17 (48d2cf0) (pgTAP 38, 14 assertions) ; mes validations et notifications D-056 deployees le 2026-11-17 (debf876) (pgTAP 39, 8 assertions) ; centre de pilotage D-057 deploye le 2026-11-17 (9cf47cf) (pgTAP 40, 6 assertions) | Moteur de decompte v1 developpe et teste, non branche (D-013, LOCATION_MODEL section 7) ; valeurs des contrats a saisir par DARI ; extensions demandees le 2026-11-11 : controle loueur par engin au km et a l'heure (D-033), facture carburant CBG et cout carburant (D-034), ticket CBG de destination integre et rapproche (D-037) | #23 |
| 13 | Mobile et Offline-First | En cadrage : matrice fiches/modules et architecture adoptees (D-102, `docs/SIGTB_2.0_FICHES_MATRICE.md`) ; socle deja deploye cote web : cycle des fiches a 13 etats (D-089), file hors ligne D-100, provenance, perimetre site, TOTP. T1 faite (D-103 : synchroniser_saisies_mobile idempotent, pgTAP 75) ; T2 faite (D-104) ; T5 vague 1 faite (D-105 : FIMM, FRET, FM, FSEC, FACC, FINC, FENV deployees, pgTAP 77) ; reste : T5 vagues 2-3 (FKM, FCBG, FCB-L, FINV, FPN, FAV, FRE, FST, FTR, FDEM, FCS), T3 application Expo | 06, 07 | appareils et connectivite du terrain a confirmer | D-102 |
| 14 | Digital Twin et Simulation | Absent | 06, 08, 09 | - | - |
| 15 | Road Intelligence et Safety Intelligence | Absent | 08 | - | - |
| 16 | AI Operations Copilot et Analytics | Maquette signalee, plus d'ecriture aleatoire (D-004) | 04, 06 | Donnees fictives deja en base a purger (acces Supabase) | #14 |
| 17 | Portails partenaires | A corriger | 02, 05, 12 | Isolation RLS a tester | - |
| 18 | Tests integres et pilote | Absent | tous | Site pilote Nimba (D-011) | - |
| 19 | Preparation et validation de production | Absent | 18 | - | - |

## 6. Audit de transformation selon le prompt operationnel du 2026-11-12

Le prompt operationnel le plus recent complete les exigences du CDC et sert de cible pour les prochains lots. L'audit du depot `main` (`921d583`) et de la branche D-034/D-035 (`d807159`, PR #45 ouverte, non integree) est consigne dans :

- [Audit technique](SIGTB_AUDIT_TECHNIQUE.md)
- [Audit fonctionnel](SIGTB_AUDIT_FONCTIONNEL.md)
- [Ecarts et priorites](SIGTB_ECARTS_ET_PRIORITES.md)
- [Plan de transformation](SIGTB_PLAN_TRANSFORMATION.md)

La decision D-037 remplace D-035 : CBG pese au depot et Kogon integre la piece CBG sans refaire la pesee. La migration D-035 candidate de la PR #45 doit etre adaptee avant fusion ou deploiement. Aucun constat de cet audit ne constitue une recette terrain ou une preuve nouvelle de production. La CI locale de la branche a passe 83 tests unitaires, 44 E2E, le build, 24 migrations et 302 assertions pgTAP; la baseline demeure a 37 erreurs TypeScript et 165 avertissements lint. Les checks GitHub de la PR se sont termines sans etapes executees.

## 7. Transformation integree du 2026-11-19 (lots 0 a 9)

Reference : audit de `origin/main` au commit `36777cc` et six decisions du proprietaire consignees en D-095 a D-100. Les statuts ci-dessous distinguent explicitement preparation, verification et deploiement (CDC 44).

| Lot | Objet | Etat | Preuves | Reste a faire |
|---|---|---|---|---|
| 0 | Decisions, alignement du poste, rattrapage autorise | **Deployee** | D-095 a D-101 ; typecheck 0 erreur, lint 0 erreur / 48 avertissements, build OK ; production portee de `3bc7a4b` a `588ba98` apres sauvegarde, 72 fichiers pgTAP verts sur le serveur, release precedente conservee, journal VPS mis a jour | Rien pour ce lot |
| 1 | Tare de reference versionnee, validee par l'administrateur, figee par rotation | **Deployee le 2026-11-20** (`fef06f5`, D-102 ; ecran avec D-120) | Migration `20261120000000_tare_reference.sql` appliquee ; scenario complet verifie en transaction annulee ; ecran de proposition, validation et retrait ; colonne et filtre Tare dans le registre | Verification par l'administrateur sur un engin reel |
| 1 bis | File hors ligne existante corrigee et cablee | **Deployee le 2026-11-20** (`fef06f5`, D-102) | `src/lib/offline.ts` : identifiant client, arbitrage des conflits, indicateur fonde sur la file ; cable sur `SaisiesFiche.tsx` et `PeseeFichesKogon.tsx` | Verification navigateur hors ligne |
| 2 | Planification, Shifts et Dispatch : tare obligatoire avant affectation | **Deployee le 2026-11-20** (`f423312`, D-120) | `controles_avant_affectation`, tare et capacite bloquantes, derogation motivee, ecran de tare | Verification sur un engin reel |
| 3 | Dossier de rotation consultable | **Deployee le 2026-11-20** (`f423312`, D-121) | `dossier_rotation` ; SECURITY INVOKER, NULL sans droit | Verification utilisateur |
| 4 | Dossier de pesee et de rapprochement | **Deployee le 2026-11-20** (`f423312`, D-122) | `dossier_pesee` ; net CBG fait foi ; espace de la Pesee CBG | Verification utilisateur |
| 5 | Consolidation de la production | **Deployee le 2026-11-20** (`f423312`, D-123) | `consolidation_production` ; anti double comptage | Verification utilisateur |
| 6 | Situation de maintenance et de carburant | **Deployee le 2026-11-20** (`f423312`, D-124) | `situation_maintenance` ; couts par devise, ratios si denominateur | Verification utilisateur |
| 7 | Chaine contractuelle et financiere | **Deployee le 2026-11-20** (`f423312`, D-125) | `dossier_financier`, `etat_creances`, `etat_paiements_fournisseur` ; ecrans | Verification utilisateur |
| 8 | Command Center et tracabilite bidirectionnelle | **Deployee le 2026-11-20** (`f423312`, D-126, D-130) | `command_center`, `tracabilite_indicateur` (29 codes, chaine complete), `indicateurs_de_rotation` | Verification utilisateur |
| 9 | Index, clotures et ecrans | **Deployee le 2026-11-20** (`f423312`, D-127, D-128, D-130) | 14 index, `etat_clotures`, onglets du Centre de pilotage et dossier integre | Verification utilisateur |
| 10 | Moteur documentaire des fiches (D-131) | **Deployee le 2026-11-21** (`10d1b31`) | Modeles et circuits, documents figes avec empreinte, signatures/visas/refus, cachets habilites, retour du signe, controle, archivage, reimpression ; onglet Documents de la fiche et registre des cachets ; pgTAP 78 (23 assertions) ; fiche vierge, cachet physique, delegations, journal des impressions, documents du voyage (D-132) | Verification par les signataires sur une fiche reelle |
| 11 | Toutes les familles de fiches et leurs liaisons metier (D-134) | **Deployee le 2026-11-21** (858cc1d) | 21 familles deployees ; 11 nouvelles liaisons (controle depart, livraison carburant, tickets CBG, cloture poste, achat, inventaire, kilometrage, pneu, stock entree/sortie/transfert) ; saisie generique par type ; 24 modeles et 26 etapes documentaires | Verification par les modules proprietaires |

Le deploiement groupe des lots 2 a 9 est autorise par D-129 ; il reste soumis a sauvegarde verifiee, tests verts sur le serveur, release precedente conservee et controles apres deploiement.

## 2026-11-22 - Reprise du moteur documentaire (D-137)

- Etat : **Developpe et teste** (branche `lot-23/documents-reprise`), non fusionne, non deploye.
- Migration `20261130090000_documents_reprise.sql` (additive, idempotente) ; test pgTAP 78 reecrit (43 assertions).
- Serveur seulement ; l'integration des documents dans les modules est le lot suivant.

## 2026-12-06 - Recentrage, lot R0 (coherence et inventaire)

- Mandat : `docs/recentrage/00_MISSION.md` (5 decembre 2026) ; suivi detaille par etape dans `docs/SIGTB_MASTER_EXECUTION_PLAN.md`, section 0.
- Etat : **Developpe** sur la branche `docs/recentrage-kit` ; fusionne dans `main` le 2026-12-06 avec le lot R1 (54cc17a) ; contre-revue des corrections faite par la session enterprise (aucun nouveau constat bloquant) ; mise en ligne recette en cours.
- Registre : D-264 a D-275 ; errata des doublons et de 51 statuts perimes. `CLAUDE.md` : etat au 2026-12-06.
- Migration `20270116090000_r0_is_admin_borne_licence.sql` (additive, idempotente) ; pgTAP 320 (8 assertions) ; `appliquer-migrations.sh` et `controle-ordre-migrations.sh` corriges ; revue independante faite, constats corriges.
- Rejeu : 201 migrations sur 201 ; pgTAP rouge sur `main` depuis la matrice des roles du 2026-12-03 (D-275), liste dans le plan maitre.
- Erratum du 2026-12-06 (D-070) a la ligne precedente : les 27 fichiers rouges sont alignes sur la matrice D-275 confirmee (commit f8fba89) ; l'alignement a revele D-276 (lecture des pieces de leur domaine pour contrats et finance, migration `20270116100000`, pgTAP 321). Rejeu final : 202 migrations, 140 fichiers pgTAP verts, 4 367 assertions ; E2E 258 verts (API simulee).
- Mise en ligne preparee, non lancee (arret obligatoire du mandat) : `deploy/vps/r0/deployer.sh` (version repetee en recette, `SIGTB_CIBLE`), `verifier-front.sh`, notes de version.
- Erratum du 2026-12-06 (D-070) a la ligne « Etat » : **Fusionne** dans `main` (9019eff) et **repete en recette** le 2026-12-06 (2 migrations appliquees, 140 fichiers pgTAP verts, 4 367 assertions, code 0) ; etiquette `r0-recette` a lancer par le proprietaire. Production inchangee (71de0c1). Lot R0 termine.

## 2026-12-06 - Recentrage, lot R1 (disponibilite et dossiers)

- Mandat : `docs/recentrage/05_PLAN_DES_LOTS.md`, R1 ; suivi par etape dans `docs/SIGTB_MASTER_EXECUTION_PLAN.md`, section 0.
- Etat : **Developpe et teste** sur `lot-r1/disponibilite` (D-277, serveur et web) et `lot-r1/imputations` (D-278) ; fusion et repetition en recette a suivre ; aucun deploiement en production (arret obligatoire du mandat).
- D-277 : etat operationnel calcule cote serveur en neuf etats (`etat_operationnel_engin`, `v_etats_flotte`, `v_dernieres_positions`), statut administratif distinct ; refus serveur d'affectation (camion ou engin bloque HSE, statut absent, pour un voyage du jour ou a venir) et de depart (blocage HSE anterieur au depart) ; regle pneu critique parametrable, desactivee par defaut. Migration `20270117090000` ; pgTAP 322 (55 assertions) ; revue (15 constats) et contre-revue (4 mineurs) traitees.
- D-278 : imputations CBG et partagee ; migration `20270117100000` ; pgTAP 323 (36 assertions) ; revue (8 constats) traitee ; interface livree dans le meme lot.
- Interface : etat calcule sur la carte, les cycles de flotte, le jumeau, l'intelligence de flotte, le suivi GPS et le Dispatch (raison d'exclusion, refus serveur explique) ; dossier equipement (etat et conduite a tenir, pneus montes, tare de reference, traceur GPS, maintenance, etiquette QR, defauts) ; fiche chauffeur (historique d'affectation, permis expire a la date) ; reglage pneu dans le parametrage.
- Inventaire R1 : test pgTAP 324 de la fiche employe (16 assertions), jusque-la absent.
- Controles : typecheck 0, lint 0 erreur et 9 avertissements (baseline 9), vitest 875 verts, build OK, E2E 258 verts (API simulee) ; rejeu complet vert (204 migrations, 142 fichiers pgTAP) avant les corrections de la revue D-278, a refaire sur la version fusionnee.
- Restes nommes : tableau de bord et liste des chauffeurs encore sur le statut du registre ; tare tracteur et remorque non distinguee ; aptitude du conducteur par shift (HSEC 1) au lot R2.

## 2026-12-07 - Revue du travail de la session enterprise sur R1 (erratum D-070)

- R0 et R1 ont ete mis en production par la session enterprise le 2026-12-07 (01:08Z a 01:18Z), hors mandat (recentrage, section 9, arret 1) : 4 migrations, pgTAP 143 fichiers sur 143, release `bcc86c6`.
- L'interface en ligne n'est pas celle de ces versions : les releases du 2026-12-03 et du 2026-12-07 republient l'archive compilee le 2026-11-29 06:03Z. Etat R1 en production : **base deployee, interface non deployee**.
- Recette corrigee le 2026-12-07 (compilation fraiche de `bb9b367`, 143 fichiers pgTAP OK). Correction de la production preparee (etiquette `r1-interface`, `deploy/vps/r0/deployer.sh`), a lancer par le proprietaire.
- Detail, preuves et commande : `docs/SIGTB_MASTER_EXECUTION_PLAN.md`, section 0, encadre du 2026-12-07.

## 2026-12-07 - Erratum : production R1 avec le vrai build ; lot R2 contre-revu, fusionne et livre en recette

- Erratum de la section precedente : l'interface de production sert depuis le 2026-12-07 le vrai build compile de `bcc86c6` (cause des releases sans effet depuis le 2026-11-29 : `tesseract.js` absent de `node_modules` apres un `npm ci` incomplet, `vite build` en echec silencieux ; correction : `npm install tesseract.js@7.0.0` + `node scripts/copier-ocr.mjs` avant toute compilation). Service worker en mise a jour silencieuse (D-261 : skipWaiting, rechargement reporte tant qu'un envoi hors ligne est en cours). Note utilisateurs PWA livree (`docs/commercial/NOTE_UTILISATEURS_MISE_A_JOUR.md`).
- R2 (D-279) : travail de la session parallele (branche `lot-r2/hsec`) contre-revu puis fusionne dans `main` (`a03e5de`) : HSEC 1 prises de poste du conducteur (`hse_prises_poste`, append-only, correction = nouvelle ligne motivee, detail confidentiel au droit `hse`, le Dispatch ne lit qu'apte, inapte ou en attente) ; HSEC 2 inspection pre-operationnelle (familles, compteur horaire, saisie bureau) ; chauffeur inapte refuse a l'affectation et au depart ; reglage `prise_poste_hse_exigee`.
- Contre-revue front de `PrisesPosteView` (aucun bloquant, 1 majeur corrige) : l'erreur de l'appel de droits est desormais affichee dans la branche sans droit, « Actualiser » relit les droits, erreurs des referentiels conservees. Contre-revue securite des migrations (1 majeur corrige) : `20270118110000_r2_contre_revues` pose le trigger `garde_prise_poste_antidate` — une correction ne peut pas antidater la ligne remplacee (sinon une levee antidatee faisait disparaitre une inaptitude a une heure ou elle tenait encore) ; test 326 (7 assertions) ; reserves mineures consignees au plan maitre (oracle d'existence sur 3 fonctions, `reglage_generique` IMMUTABLE, GRANT service_role).
- Licences verifiees en production : toutes les formules (ESSENTIAL a DEDICATED) couvrent `trips`, donc `hse` est permis pour KOGON des le deploiement ; les 2 licences actives sont ENTERPRISE.
- Controles : rejeu complet vert (207 migrations, 145 fichiers pgTAP) ; typecheck 0 erreur, vitest 885 verts, E2E ciblees 8/8 (prises de poste 3/3, HSE, postes), lint propre.
- Recette : 3 migrations (`20270118090000`, `20270118100000`, `20270118110000`), pgTAP serveur 144 puis 145 fichiers OK, releases `054fb3f` puis `27c9d3e`, trigger et bundle verifies ; etiquette `r2-recette`. **Production a valider par le proprietaire.**
- Restes nommes R2 : chemin tablette non relie a HSEC 1 (lot R6) ; gabarits PDF client a confirmer ; regle « hse couvert par toute formule couvrant trips » a confirmer par le proprietaire ; constats mineurs de contre-revue a reprendre au prochain lot concerné.

## 2026-12-07 - Lots R3 et R4 : revue du travail de Z.AI, corrections, D-280

- Travail pousse par Z.AI sur `lot-r4/carburant` (migrations `20270119090000`, `20270119100000`, `20270120090000`, `20270120100000`, tests 327 a 332) relu par une revue independante : non fusionnable en l'etat (34 constats R3, 28 constats R4). Corrections dans la branche (`16633e1`) ; regles consignees en D-280 (proposee).
- R3 : pointage de sortie et de retour de base vie (autorisation du chef de poste ouvert, engin operationnel, HSEC 2 sur la fenetre du poste, chauffeur apte, sortie sans voyage tracee en exception) ; dixieme etat calcule `sorti_base_vie` ; ouverture du poste reservee au chef designe ou a la direction ; cloture par l'union des engins sortis ; reprise des exceptions en chaine ; preparation en neuf compteurs (ecran `PreparationPoste`).
- R4 serveur : bareme de cuve versionne et jauges de reception (non etalonnee : lectures sans conversion), chargement de la citerne avec compteurs, liaison citerne a un engin du meme site, aires de distribution, stationnement et retrait de la citerne, distribution refusee en transit et soumise a derogation HSE pour un camion charge ou bloque, vues `v_revenu_voyages`, `v_revenu_admis`, `v_manque_a_gagner`.
- Controles : rejeu complet 151 fichiers pgTAP verts ; reapplication idempotente des quatre migrations ; typecheck 0 ; lint 0 erreur, 9 avertissements ; E2E postes 3/3. Gradle non lance (pas de changement Android).
- Non fait a la date : ecrans R4 (aires, citerne, derogations, bareme et jauges, manque a gagner, tarifs et couts) ; fusion, recette et production (production : decision du proprietaire).

## 2026-12-07 (soir) - Revue du travail de Z.AI et de Codex, integration R0 a R4 (erratum D-070)

- Erratum : l'interface de production sert `71de0c1` (compilee le 2026-11-29) depuis le 2026-12-07 08:59Z ; la ligne « vrai build de `bcc86c6` » de la section precedente est fausse a compter de cette heure. Base de production inchangee depuis R1.
- `main` 48eae57 (fusion de Z.AI) portait R3 et R4 sans les corrections de la revue independante et les migrations de Codex sans ses ecrans ; Codex avait applique ses trois migrations a la recette sans republier l'interface. Branche d'integration `integration/r3-r4-codex` : corrections R3 et R4, ecrans de Codex, restauration corrigee, ecrans R4, autorisation des aires de distribution ; D-281.
- Preuves : rejeu 214 migrations et 151 fichiers pgTAP verts ; restauration reelle sur instance vierge (55 s) identique a la source ; typecheck 0, lint 9 avertissements, vitest et E2E verts.
