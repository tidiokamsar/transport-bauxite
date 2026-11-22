# SIGTB : stratégie de tests

Livrable du CDC directeur (`docs/SIGTB_CAHIER_DES_CHARGES_DIRECTEUR.md`, sections 16 et 17 ; lot 19). Rédigé le 2026-11-22 (`date -u`) sur `origin/main` `2434ff5`, par lecture du dépôt. Décision : D-166. Plan historique : `docs/SIGTB_2.0_TEST_PLAN.md` (LOT 00, 2026-11-08) ; porte qualité : `docs/SIGTB_QUALITY_GATE.md`.

## 1. Niveaux de tests existants

| Niveau | Outil et commande | Contenu au 2026-11-22 | Contre quoi |
|---|---|---|---|
| Qualité statique | `npm run typecheck`, `npm run lint`, `bash scripts/ci-qualite.sh` (cliquet) | Baselines `.github/ci-baseline.env` : `TSC_BASELINE=0`, `LINT_WARN_BASELINE=41` | Code du dépôt |
| Unitaires | `npm test` (vitest, `src/**/*.test.ts`) | 69 fichiers `*.test.ts*` sous `src/` (exemples : `Decisions/centreControle.test.ts`, `Decisions/reglesCentre.test.ts`, `Dispatch/recommandation.test.ts`, `Dispatch/normaliserResultat.test.ts`) | Logique pure de l'interface |
| Base de données | pgTAP, `supabase/tests/database/*.test.sql` | 80 fichiers, de `01_profiles_garde_role` à `86_dispatch_recommandation` ; chaque test tourne dans une transaction annulée | Base réelle (rejeu ou serveur) |
| Rejeu | `npm run test:rls:rejeu` (`scripts/rejeu-migrations.sh --tests`) | Toutes les migrations sur une base vierge dans un conteneur Postgres Supabase jetable, puis pgTAP ; dernier rejeu complet consigné : 125 migrations, 0 échec, 80 fichiers pgTAP OK (D-177) ; 126 migrations au dépôt depuis `20261205120000` (D-164) | Conteneur jetable |
| E2E | `npm run test:e2e` (Playwright, `e2e/`) | 50 fichiers `*.spec.ts`, sur **API simulée** (`e2e/api-simulee.ts`) ; adaptés aux écrans actuels par D-178 (PR #166) | Interface, serveur simulé |
| Android | Gradle, tests JVM (`android/`) | `assembleDebug` et 37 tests JVM verts sur `lot-android/alignement` (`docs/SIGTB_GPS_ANDROID_SPEC.md` section 1) ; aucun test instrumenté | JVM du poste |
| CI locale | `npm run ci:locale` (`scripts/ci-locale.sh`, D-015) | Cliquet, unitaires, build, rejeu RLS, E2E ; `--rapide` = qualité, unitaires, build ; rapport `test-results/ci-locale.txt` | Poste de développement |
| Intégration stockage | `scripts/integration-stockage.sh` | Pile storage du service de pièces (D-083) | Conteneurs jetables |

La CI hébergée GitHub Actions reste indisponible (paiement refusé) : D-015 s'applique.

## 2. Consignes en vigueur

| Décision | Consigne | Effet |
|---|---|---|
| D-085 (2026-11-17) | Revues indépendantes suspendues à la demande du propriétaire | Aucune relecture séparée avant fusion ; reprise au plus tard avant la purge des données d'exemple ou la première opération financière réelle |
| D-093 (2026-11-17) | Plus de nouveaux tests ni de suites longues (E2E complète, rejeu pgTAP, CI locale) avant fusion | Restent obligatoires : typecheck, build, lint (cliquet), migrations additives, sauvegarde, **tests existants rejoués par le script de déploiement sur le serveur**, release précédente conservée, contrôles après déploiement |
| D-101 | Un test existant rendu faux par une évolution se corrige (ce n'est pas un nouveau test) | Exemples : tests 02, 08, 20, 44 (rattrapage du 2026-11-19), 51 (PR #153), 76 et 78 (D-176) |

En pratique, les lots du CDC directeur ont tout de même ajouté des fichiers pgTAP (80 à 86) et rejoué le conteneur de rejeu ; d'autres lots s'en sont tenus à des scénarios manuels annulés dans le conteneur (D-145, D-148, D-155, D-174). Les E2E n'ont pas été relancés par la plupart des lots (mention « E2E non relancés (D-093) » dans D-152 à D-163).

## 3. Tests exécutés au déploiement sur le serveur

`deploy/vps/appliquer-migrations.sh --tests` copie `supabase/migrations` et `supabase/tests` dans `sigtb-db`, applique chaque migration non enregistrée dans sa transaction (arrêt au premier échec), l'inscrit dans `supabase_migrations.schema_migrations`, puis exécute chaque fichier pgTAP en `psql` et affiche `OK <fichier> : <n> assertions` ou `ECHEC <fichier>`. Code de sortie non nul si un fichier échoue. Un test en échec bloque la bascule de la release web (précédent : rattrapage du 2026-11-19, `docs/SIGTB_2.0_HEBERGEMENT_VPS.md` section 11).

Contrôles après déploiement (journal du VPS) : `/` répond 200, `/rest/v1/<table>` répond 401 sans clé, bundle servi identique au bundle construit, seul JWT du bundle `role: anon`, conteneurs `sigtb-*` sains ; après une migration, `tester-restauration.sh` (restauration identique). Détail : `docs/SIGTB_DEPLOYMENT_RUNBOOK.md` sections 3 et 4.

Les tests dont un résultat agrégé dépend des données présentes utilisent une période vide (année 2001) pour rester vrais en production (CLAUDE.md, état connu).

## 4. Tests techniques du CDC 16 : couverture

| Exigence CDC 16 | Couverture actuelle | Manque |
|---|---|---|
| Authentification, permissions | pgTAP 01 à 04, 06, 08, 20, 22, 23, 29, 58, 59 ; 24 (aal2) ; E2E `connexion`, `droits-utilisateurs`, `perimetre-site`, `double-authentification` | MFA non activée en production |
| Collecte GPS | pgTAP 81 (réception, qualité, refus hors service) ; JVM Android | Aucune collecte sur tablette réelle (section 5) |
| Écran verrouillé, application fermée, redémarrage | Aucun | Tablette réelle |
| Perte et reprise réseau, synchronisation, doublons | pgTAP 75 (idempotence, accusés, AN-07), 81 (`client_id`, séquences) ; file web `src/lib/offline.ts` | Tablette réelle ; E2E hors ligne absent |
| Révocation de terminal | pgTAP 80 (`appareil_revoquer`, refus 28000) | Tablette réelle (scénario 11) |
| Erreurs | Messages serveur affichés ; pgTAP par refus attendus (`throws_ok`) | - |
| Performance | Aucun test de charge | À définir avec le pilote (volume réel de positions) |
| Sauvegarde et restauration | `tester-restauration.sh` exécuté après les migrations (journal du VPS) | Durée de restauration sur instance vierge à reconsigner après PostGIS |

## 5. Tests sur matériel réel (à faire)

Les lots 2 à 9 sont « testés », jamais « terminés », tant qu'ils n'ont pas été rejoués sur matériel physique (D-150, A8). Scénarios : `docs/SIGTB_GPS_ANDROID_SPEC.md` section 12 (13 scénarios : enregistrement par code et QR, ouverture de service avec mauvais code, hors shift et note non signée, intervalles de collecte à l'arrêt et en mouvement, écran verrouillé 30 min, application retirée des récentes, mode avion 20 min, redémarrage, arrêt forcé, batterie sur un shift, déclaration hors ligne avec photo, révocation, services Google absents, horloge décalée). Chaque test est consigné (date, tablette, version Android, version de l'application, résultat, captures du diagnostic) dans `docs/SIGTB_PILOT_REPORT.md`.

Prérequis : tablette réelle, clé de signature, routes serveur déployées et consignées, chauffeur avec code et note d'information enregistrée, shift ouvert.

## 6. Parcours de preuve de bout en bout (CDC 16, « Parcours de preuve »)

Le CDC exige le parcours avec « des données réelles de test identifiables, séparées de la démonstration ». Aucun rejeu de bout en bout du parcours complet n'est consigné à ce jour.

| Étape | Fonction ou écran | Test existant | Automatisable sans matériel | Exige des données réelles de test |
|---|---|---|---|---|
| Fiche camion | Flotte > Véhicules et engins | pgTAP 45 ; E2E `flotte` | Oui | Non |
| Tare validée | Tare de référence (D-095), `trips.tare_reference_tonnes` | pgTAP 49 (tare) | Oui | Non |
| Tablette associée | Flotte > Appareils, `appareil_creer_invitation`, association | pgTAP 80 | Oui côté serveur | Oui (tablette) |
| Planification | `definir_objectif` | pgTAP 10, 46 ; E2E `planification` | Oui | Non |
| Shift | Postes de travail | pgTAP 31 ; E2E `postes` | Oui | Non |
| Disponibilité | `ressources_dispatch` | pgTAP 86 | Oui | Non |
| Dispatch | `recommander_affectations`, `affecter_voyage`, `decider_affectation` | pgTAP 11, 49, 65, 86 ; E2E `dispatch`, `dispatch-voyages`, `dispatch-control-center` | Oui | Non |
| Rotation | `creer_voyage`, `avancer_voyage`, `trip_events` | pgTAP 09, 70, 71 | Oui | Non |
| Collecte GPS | `appareil_envoyer_positions` | pgTAP 81 (positions de test) | Partiellement (positions injectées) | Oui (tablette sur camion) |
| Chargement, transport, arrivée | États du voyage, `evenements_geographiques`, `declarer_arrivee`, `cycles_rotations` | pgTAP 82, 83, 85 | Partiellement | Oui pour les indices GPS |
| Ticket CBG | Pesée CBG, import CSV du relevé (D-050, D-081) | pgTAP 33, 62 ; E2E `tickets-cbg` | Oui | Un relevé CBG réel pour valider le format |
| Net calculé | `calcul_net_sigtb` (D-155) | Aucun pgTAP dédié (scénario manuel annulé, D-155) | Oui | Non |
| Contrôle, validation | Fiches (`controler_fiche`, `valider_fiche`), FCBG (D-145) | pgTAP 71, 76, 77 ; E2E `fiches` | Oui | Feuilles papier réelles pour la saisie |
| Consolidation | `v_tonnage_voyages`, `v_production_tonnage` (D-149) | Aucun dédié | Oui | Non |
| Rapprochement | `rapprocher_pesees`, `actualiser_reconciliation`, `decider_ligne_reconciliation` | pgTAP 15, 61, 62, 63 | Oui | Non |
| Reporting | Rapports, état mensuel de production (D-146), rapport journalier (D-175) | pgTAP 41, 78 ; E2E `rapports` | Oui | Non |
| Justificatifs financiers | Facture CBG, document officiel FACT-CBG, PDF serveur (D-175, D-177) | pgTAP 15, 78 ; scénario SQL de D-177 | Oui sauf signature physique | Signataires réels, cachet physique |

Ce qui est automatisable sans données réelles : toutes les étapes serveur, en chaînant les fonctions dans le conteneur de rejeu (J1 et J2 du mandat V2, D-069 réponse 3). Un tel test de chaîne n'est pas écrit (D-093) ; c'est le premier test à reprendre quand le propriétaire lèvera D-093. Ce qui exige des données réelles de test : la tablette sur un camion réel, un relevé CBG réel, les feuilles papier et les signatures. Le jeu d'exemple D-084 (`deploy/vps/demo/demo.sh charger`, identifiants `dec0de00-`) est fictif et ne vaut pas preuve du CDC 16.

## 7. Définition du terminé (CDC 16) et états

Une fonctionnalité n'est promue qu'avec sa preuve (CLAUDE.md, bloc 1 section 5) : développé (branche), testé (pgTAP, unitaires, E2E), fusionné (PR sur `main`), déployé (SHA constaté, migrations listées, contrôles), utilisable (comptes et référentiels réels, guide du rôle), validé (PV de l'acteur métier). À ce jour aucune fonctionnalité du CDC directeur n'est « utilisable » ni « validée ».

## 8. Points ouverts

1. Reprise des suites longues (E2E, rejeu complet, CI locale) et des revues indépendantes : décision du propriétaire (D-085, D-093), au plus tard avant la première opération financière réelle.
2. Test de chaîne J1 et J2 contre une vraie base : à écrire après levée de D-093.
3. E2E contre une vraie base : inexistants (toutes les suites utilisent l'API simulée).
4. Tablette réelle et campagne de la section 5.
5. Test pgTAP dédié au net SIGTB (D-155) et à la consolidation (D-149) : absents.
