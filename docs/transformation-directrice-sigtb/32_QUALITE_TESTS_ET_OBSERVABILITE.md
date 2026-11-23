# 32. Qualite, tests et observabilite

Groupe F. Redige le 2026-11-22 (`date -u`) sur `main` `ea79b53`, par comptage dans le depot ; aucun test n'a ete execute dans cette session (mission d'etude). Reference : `docs/SIGTB_TEST_STRATEGY.md` (D-166) et `docs/SIGTB_QUALITY_GATE.md`, confrontes au depot.

## 1. Etat reel des tests

| Niveau | Comptage au 2026-11-22 | Methode | Contre quoi | Ecart avec les documents |
|---|---|---|---|---|
| Qualite statique | `TSC_BASELINE=0`, `LINT_WARN_BASELINE=41` | `.github/ci-baseline.env` | Code | `SIGTB_QUALITY_GATE.md` 1 affiche encore 37 / 165 : perime |
| Unitaires (vitest) | 69 fichiers `*.test.ts(x)` sous `src/`, 398 appels `it(`/`test(` | `find`, `grep` | Logique pure de l'interface | `CLAUDE.md` : « 81 unitaires » (perime) |
| pgTAP | 81 fichiers, 2774 assertions declarees (`plan(n)`) ; numerotation 01 a 87 avec trous (67 a 69, 73, 74, 79) | `grep plan(` | Base reelle (rejeu ou serveur) | `CLAUDE.md` : « 254 assertions » ; `SIGTB_TEST_STRATEGY.md` : 80 fichiers |
| Rejeu des migrations | Dernier rejeu complet consigne : 125 migrations, 80 fichiers verts (D-177) ; 129 migrations au depot | `SIGTB_TEST_STRATEGY.md` 1 | Conteneur jetable `supabase/postgres:17.6.1.136` (`scripts/rejeu-migrations.sh` l. 22) | 4 migrations et `87_simulation` sans rejeu complet consigne | Mise a jour coordination : rejeu complet refait le 2026-11-23 : 129 migrations sur 129, 81 fichiers pgTAP, 2 774 assertions vertes (`preuves/controles-2026-11-23.log`).
| E2E (Playwright) | 50 specs, 158 `test(` ; 49 importent `e2e/api-simulee.ts`, seule `connexion.spec.ts` ne l'importe pas | `grep -L api-simulee` | **API simulee** : `VITE_SUPABASE_URL=http://127.0.0.1:54321`, cle factice (`playwright.config.ts` l. 36 a 39) | Aucun parcours contre une vraie base |
| Android | 5 fichiers de test, 37 `@Test` (JVM) : `FileEnvoiTest`, `FrequenceAdaptativeTest`, `PolitiqueEtRepriseTest`, `QualificationLocaleTest`, `AnalyseReponsesTest` | `find android` | JVM du poste | Aucun test instrumente, jamais sur tablette |
| Restauration | `tester-restauration.sh` : meme image, sans reseau, empreintes des droits ; 3 a 4 s mesures (2026-11-15, 16) | `SIGTB_DEPLOYMENT_RUNBOOK.md` 6.2 | Dump de production | Pas refaite apres PostGIS et lots 2 a 14 |
| Integration stockage | `scripts/integration-stockage.sh` | script | Pile storage jetable | Transmission de `X-SIGTB-Jeton` par storage-api non verifiee (spec securite 11, point 6) |
| CI | `scripts/ci-locale.sh` (D-015) : cliquet, unitaires, build, rejeu RLS, E2E ; rapport `test-results/ci-locale.txt` | script l. 1 a 10 | Poste de developpement | GitHub Actions indisponible (paiement) |
| Au deploiement | `deploy/vps/appliquer-migrations.sh --tests` : pgTAP sur la base du serveur, chaque test dans une transaction annulee | script l. 8, 58 et suivantes | Base de production | Seul test contre une base peuplee de vraies structures |

## 2. Ce que les tests prouvent et ne prouvent pas

| Prouve | Ne prouve pas |
|---|---|
| Regles serveur : droits par module et site, separation des taches, gardes de cycle, immuabilite, idempotence, fonctions `SECURITY DEFINER` avec `search_path` vide (par lot) | Qu'un utilisateur reel peut enchainer J1 dans l'interface contre la vraie base |
| Absence de table publique a RLS active sans politique (test 57) | Que l'interface lit les bonnes colonnes (E2E sur API simulee : une colonne renommee cote serveur passe les E2E) |
| Que les migrations rejouent sur base vierge | Que l'ordre de production est identique a l'ordre du rejeu (doc 26, R-ARCH-1) |
| Logique de recommandation, de normalisation, d'exports (vitest) | Comportement hors ligne sur tablette, reseau intermittent, GPS reel |

## 3. Strategie cible par processus metier

Un test par **processus de bout en bout**, pas par ecran. Chaque processus a trois niveaux : regle serveur (pgTAP), parcours serveur complet (pgTAP de scenario, une transaction annulee, sur le modele du test 70), parcours interface contre une vraie base (Playwright).

| Processus (jalon) | Regles serveur existantes (exemples) | Scenario serveur bout en bout | Parcours interface vraie base | A creer |
|---|---|---|---|---|
| P1 Planning -> poste -> dispatch (J1) | 10, 11, 31, 46, 49, 65, 86 | Partiel | Non | Scenario : objectif, poste ouvert, affectation, cloture et validation par deux personnes |
| P2 Rotation -> releves km (J1) | 09, 27, 66 | Partiel | Non | Scenario : creer, avancer, enchainer, releve corrige, verification |
| P3 Ticket CBG -> releve CBG -> rapprochement (J1) | 33, 62, 15 | Partiel (70) | Non | Scenario : import CSV reel anonymise, rapprochement, anomalie traitee |
| P4 Reconciliation -> facture -> encaissement (J1) | 15, 18, 48, 70 | Partiel | Non | Scenario : periode complete, signature `director`, avoir, encaissement ; chaque ligne remonte a ses rotations, releves et tickets |
| P5 Pointages, immobilisations -> controle facture Neemba (J2) | 12, 19, 21 | Partiel | Non | Scenario : pointage, immobilisation, facture loueur controlee dans l'unite du tarif |
| P6 Carburant recu, distribue, inventorie (J2) | 25, 52 | Partiel | Non | Scenario avec contre-mouvement et ecart d'inventaire chiffre |
| P7 Pneus, achats -> stock (J2) | 35, 36, 50, 72 | Partiel | Non | Scenario de reception et sortie |
| P8 Fiches papier, quatre gestes (J1/J2) | 14, 71, 76, 77 | Partiel | Non | Imprimer, saisir, valider par une autre personne, rien ne compte avant validation |
| P9 Pilotage (J3) | 39, 40, 41, 84 | Partiel | Non | Semaine pilotee : notifications, centre de controle, rapports |

Execution : dans le conteneur jetable du rejeu (decision D-069, reponse 3), avec une pile complete (GoTrue, PostgREST, storage) pour les parcours interface. HYPOTHESE : la pile complete tient sur le poste de la CI locale ; sinon la raison est consignee (D-069).

### 3.1 Cas de tests par processus, numerotation du doc 05 (ajout de la relecture du 2026-11-23)

La table ci-dessus regroupe les processus en neuf chaines (P1 a P9) ; cette table reprend la numerotation P01 a P13 du doc 05. Chaque ligne liste les cas minimum : nominal, exception metier, refus de droit ou de perimetre, separation des taches, correction tracee.

| Processus (doc 05) | Cas nominal | Cas d'exception | Refus attendus | Tests existants a etendre |
|---|---|---|---|---|
| P01 Planification | objectif cree, version 2 motivee, ventilation, cloture avec causes | objectif annule ; site ferme | ecriture sans droit `planning` ; modification sans motif | 10, 46 |
| P02 Poste et shift | ouverture avec passation, FPR, cloture FCS, validation par un tiers | voyages non termines avec motif ; poste annule | cloture validee par son auteur (`separation_violee`) ; poste hors perimetre | 31, 59 |
| P03 Dispatch | recommandation v2, decision motivee, affectation | engin immobilise apres recommandation ; reaffectation | engin non disponible, habilitation absente, tare non validee, site ferme | 11, 49, 65, 86 |
| P04 Rotation | creation, etapes, enchainement, FR validee, statut administratif | interruption puis reprise ; ecart FER | transition interdite par `transition_voyage_autorisee` ; FR validee par son saisisseur | 09, 66, 71 |
| P05 Pesee CBG | import du releve, rapprochement concordant, decision facturable | ticket en double, autre camion, autre date, tare absente | reimport du meme fichier ; annulation par l'importateur ; rectification par son auteur | 33, 62 |
| P06 Flotte | mise en service, tare proposee puis validee, suspension, reforme | changement de tare apres rotation (aucun recalcul) | tare validee par son proposant ; ecriture hors perimetre | 45, 82 |
| P07 Maintenance et Neemba | FIMM, FM, FRET validee, heures imputees, etat contradictoire | intervention hors delai ; contestation | remise en service validee par son auteur | 12, 32, 19 |
| P08 Carburant | reception FCL, distribution FC, inventaire FJC, transfert FTC | contre-mouvement ; ecart d'inventaire | distribution sur cuve fermee ; validation par le saisisseur | 25, 52 |
| P09 Pneus | montage, inspection, permutation, rebut | position occupee | mouvement sans pneu identifie | 35, 72 |
| P10 Stocks et achats | demande, commande, reception, sortie, inventaire | reception partielle ; retour | sortie au-dela du disponible ; validation par le saisisseur | 28, 36, 50 |
| P11 Contrats et facturation | reconciliation, cloture, facture, signature DG, emission, encaissement, avoir | ligne contestee ; relance | signature par un autre role que `director` ; emission sans signature ; facture d'une periode non close | 15, 18, 21, 48, 70 |
| P12 HSE | FEV, qualification, action corrective, cloture | action en retard | cloture sans verification | 37, 51 |
| P13 Documents | generation, visa, signature DG, PDF, archivage | renvoi en correction | signature par l'auteur ; contournement administrateur | 78 |

### 3.2 Criteres de reception d'une fonctionnalite par dimension (ajout de la relecture)

| Dimension | Critere de reception | Preuve |
|---|---|---|
| Interface | chaque action visible aboutit ; etats vide, chargement et erreur explicites ; page dediee pour toute operation metier | capture ou E2E |
| API | ecriture par fonction serveur seulement ; contrat d'entree et de sortie documente | nom de la fonction, `COMMENT ON FUNCTION` |
| Persistance | relecture apres rechargement identique a la saisie | E2E contre une vraie base |
| Regles metier | chaque regle de la decision consignee testee, y compris les refus | pgTAP |
| Permissions | refus hors droit de module, hors perimetre site, et separation des taches | pgTAP (droits, site, `separation_violee`) |
| Audit | journal de l'objet alimente, auteur et horodatage, correction par evenement | pgTAP sur le journal |
| Erreurs | message serveur traduit, aucune erreur ignoree, valeurs saisies conservees | unitaire ou E2E |
| Documents | fiche ou document produit depuis les donnees validees, numerote, empreinte | test 78 etendu |
| Tests | pgTAP, unitaires et E2E du parcours principal verts dans `ci-locale.txt` | rapport de CI locale |
| Responsive | utilisable a 375 px et sur tablette selon le doc 21 | capture aux deux tailles |
| Documentation | guide du role mis a jour, notes de version | lien vers le guide |
| Preuves | etat atteint (bloc 1, section 5) avec sa preuve ; « Valide » seulement avec PV | PV, journal de deploiement |

## 4. Tests techniques specifiques

| Theme | Existant | Manquant | Proposition |
|---|---|---|---|
| Hors ligne PWA | file `src/lib/offline.ts`, accuses `accusesSync.test.ts` | Coupure reseau reelle, renvoi apres reponse perdue de bout en bout | Playwright `context.setOffline(true)` contre pile reelle |
| Synchronisation | test 75 (`synchroniser_saisies_mobile`), idempotence `client_id` | Conflit simultane PWA et tablette sur le meme voyage | Scenario pgTAP a deux sessions |
| GPS | tests 81, 82, 85 ; politique D-151 | Qualite sur traces reelles, fraicheur affichee par chaque ecran | Jeu de traces reelles anonymisees ; test des ecrans heritiers (doc 26, section 10) |
| Android | 37 tests JVM | Instrumentes, tablette reelle, batterie, Keystore, reprise apres redemarrage | Critere de sortie A8 (D-150) |
| Responsive | aucun test dedie (HYPOTHESE apres grep) | Largeurs 375, 768, 1280 | Projets Playwright par viewport sur les parcours P1 a P4 |
| Performance | `20261128150000_lot9_index_performance.sql` | Mesure des RPC lourdes (rapports, rapprochement) sur volume realiste | `EXPLAIN ANALYZE` dans le rejeu avec jeu volumineux genere et etiquete (jamais en production) |
| Securite | pgTAP droits, anon, `search_path` par lot | Test **global** : toute fonction `SECURITY DEFINER` de `public` a `search_path` fixe et n'est pas executable par `anon` hors liste blanche ; toute table a RLS et politique ; aucune politique `USING (true)` en ecriture | Un fichier pgTAP permanent (doc 31, S-6, S-10) |
| Ordre des migrations | aucun | Refus d'un fichier plus ancien que le dernier de `main` | Controle dans `scripts/ci-qualite.sh` |
| Restauration | `tester-restauration.sh` | Instance vierge complete apres PostGIS | Rejouer et consigner la duree (RTO, doc 31) |

## 5. CI locale (D-015)

```mermaid
flowchart LR
  A[ci-qualite.sh<br/>tsc <= 0, lint 0 erreur,<br/>avertissements <= 41] --> B[vitest]
  B --> C[vite build]
  C --> D[rejeu-migrations.sh --tests<br/>129 migrations + 81 pgTAP<br/>conteneur jetable]
  D --> E[Playwright<br/>API simulee]
  E --> F[test-results/ci-locale.txt<br/>joint a la PR]
```

Ecarts : (1) E2E sur API simulee seulement ; (2) aucun controle d'ordre des migrations ; (3) la porte qualite ecrite (`SIGTB_QUALITY_GATE.md`) n'est pas a jour ; (4) le rapport mentionne un arbre modifie mais n'empeche pas la fusion.

## 6. Observabilite

| Signal | Etat | Preuve | Cible minimale |
|---|---|---|---|
| Journaux applicatifs | Fichiers `/var/log/sigtb-sauvegarde.log`, `-gps-purge.log`, `-evenements.log`, `-controle.log`, `-courriels.log` | `SIGTB_DEPLOYMENT_RUNBOOK.md` 6.1 | Rotation `logrotate` (HYPOTHESE : non verifiee) |
| Journaux des conteneurs | `docker logs` | idem 6.3 | Conservation bornee |
| Sante des taches | Controle manuel (« une tache muette depuis plus de deux periodes est une panne ») | RUNBOOK 6.3 | Tache cron `sante` qui ecrit un dossier dans `dossiers_controle` et un courriel par `notifications_sortie` |
| Sauvegarde | Ligne de journal quotidienne | `sauvegarder.sh` | Alerte si dernier dump > 26 h ou taille anormale |
| Courriels | `select statut, count(*) from notifications_sortie` | RUNBOOK 6.3 | Alerte si echecs > 0 depuis 1 h |
| Base | aucun indicateur | - | Taille, connexions, requetes lentes (`pg_stat_statements` si disponible dans l'image, HYPOTHESE) |
| Disponibilite externe | aucune | - | Sonde HTTP externe gratuite sur `/` et `/auth/v1/health` (integration externe : accord requis si payante) |
| Erreurs interface | `ErrorBoundary` (`src/components/ErrorBoundary`) ; pas de remontee serveur | `src/components` | Table `erreurs_interface` ecrite par RPC bornee (sans donnees personnelles) |
| Fraicheur metier | `v_dernieres_positions` (age, fraicheur) ; KPI avec periode, source, heure (regle 5) | doc 29 | Indicateur de fraicheur par flux (GPS, import CBG, fiches) dans le Command Center |

## 7. Criteres de reception d'une fonctionnalite

Une fonctionnalite n'est promue qu'avec la preuve de son etat (bloc 1, section 5).

| Etat | Critere technique | Preuve a joindre |
|---|---|---|
| Developpe | Branche, decision consignee si derogation | Nom de branche, numero D-xxx |
| Teste | pgTAP de chaque regle serveur ; scenario serveur du processus ; unitaires de la logique d'interface ; E2E du parcours principal **contre une vraie base** des J1 ; test global de securite vert | Rapport `ci-locale.txt` |
| Fusionne | PR sur `main` ; revue independante si RLS, `SECURITY DEFINER`, argent ou migration | Lien PR, constats du relecteur |
| Deploye | SHA constate, migration listee, pgTAP verts sur le serveur, sauvegarde verifiee, release precedente conservee | Journal de deploiement |
| Utilisable | Comptes et role reels, referentiels charges, guide du role ecrit | Liste des comptes, guide |
| Valide | PV signe par l'acteur metier sur donnees reelles | PV |

Interdits maintenus (`SIGTB_QUALITY_GATE.md` 2) : bouton sans action, ecran sans persistance, donnee simulee presentee comme reelle, action sensible sans controle serveur, suppression physique d'un enregistrement metier.

## 8. Decisions a demander

1. Parcours J1 contre une vraie base (pile complete jetable) comme condition de « Teste » des J1. Defaut : adopte ; consigne si le poste ne tient pas la pile.
2. Test pgTAP global de securite (section 4) rendu bloquant. Defaut : adopte.
3. Mise a jour de `SIGTB_QUALITY_GATE.md` et de l'etat connu de `CLAUDE.md` (comptages perimes). Defaut : dans la premiere PR de mise en oeuvre.
4. Sonde de disponibilite externe : gratuite ou rien (activation d'une integration externe = accord). Defaut : tache de sante interne seulement.
