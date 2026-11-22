# SIGTB : historique des évolutions

Livrable du CDC directeur (`docs/SIGTB_CAHIER_DES_CHARGES_DIRECTEUR.md`, section 17 ; lot 19). Reconstitué le 2026-11-22 (`date -u`) depuis `git log --merges --first-parent origin/main` (168 fusions, dernière `2434ff5`) et le journal `docs/SIGTB_2.0_HEBERGEMENT_VPS.md` sections 9 et 11. Décision : D-166.

Ce document est l'index chronologique par release. Le contenu fonctionnel de chaque release (ce qui change pour l'utilisateur) est dans `docs/SIGTB_RELEASE_NOTES.md`, qui n'est pas réécrit ici ; le détail technique de chaque lot est dans `docs/SIGTB_2.0_DECISIONS.md`.

Règle de lecture : une ligne de la section 1 est une release **consignée** au journal du serveur (SHA, sauvegarde, migrations, tests). Une fusion sans ligne de journal n'est pas « déployée » au sens de CLAUDE.md (bloc 1, section 5), même si elle a pu être mise en production. Les dates du journal antérieures au 2026-11-16 sont à lire avec l'erratum D-070.

## 1. Releases consignées

| Date (journal) | SHA servi | Contenu (décisions, PR) | Migrations au total | Tests sur le serveur |
|---|---|---|---|---|
| 2026-11-09 | `0ded569` | Première installation : Tranche 0, N4, D-012 (journal section 9) | base de référence | - |
| 2026-11-10 | `32c1d89` | Cycle voyage (PR #32) | - | 83 assertions |
| 2026-11-10 | `51db029` | Planification, dispatch (PR #33, #34) | - | 118 assertions |
| 2026-11-11 | `cda275a` | Immobilisations, contrats phase 1 (PR #35, #36) ; fonction `admin-utilisateurs` | - | 153 assertions |
| 2026-11-11 | `16d6500` | Fiches terrain (PR #37) | - | 176 assertions |
| 2026-11-11 | `50745b4` | Réconciliation et factures (PR #38) | - | 15 fichiers |
| 2026-11-11 | `af80816` | Remise à niveau D-030 (PR #39) | - | 16 fichiers (1 échec corrigé ensuite) |
| 2026-11-11 | `4132dfb` | Phase 4, D-031 (PR #40) | - | 18 fichiers |
| 2026-11-11 | `b833583` | Factures Neemba (PR #41) ; preuves d'exécution non rattachées | - | - |
| 2026-11-12 | `921d583` | D-036, D-033 (PR #43, #44), selon le compte rendu du propriétaire | - | 21 fichiers |
| 2026-11-15 | `8144424` | Registre carburant D-041 (PR #51) ; production constatée avant à `feda997` | - | 25 fichiers |
| 2026-11-15 | `94ce255` à `db7709c` | D-042 à D-048 (PR #54 à #60), une release par lot | - | 26 à 31 fichiers |
| 2026-11-16 | `b2d81d8` à `165d2ea` | D-049 à D-052 (PR #61 à #64) | - | 32 à 35 fichiers |
| 2026-11-17 | `7f11af4` à `9cf47cf` | D-053 à D-057 (PR #65 à #70) | - | 36 à 40 fichiers |
| 2026-11-18 | `f79e708` à `5ef4ab6` | D-058 à D-062 (PR #72 à #76) | - | 41 à 45 fichiers |
| 2026-11-16 | `16f149e` | Restauration D-073, TypeScript à 0, correctifs D-072 (PR #79 à #81) | 55 | 50 fichiers |
| 2026-11-16 | `833e253` | Archivage des tables héritées D-071 (PR #83) | 56 | test 57 |
| 2026-11-16 | `bbf795a`, `75d94bf`, `4eb12e6`, `3dc77d4`, `3bbfded` | D-063, D-074, D-075, D-066, D-065 (PR #84 à #90) | 57 à 60 | tests ciblés |
| 2026-11-16 | Purge de la démonstration (D-076) | 20 282 lignes étiquetées et 58 rattachées supprimées ; 3 comptes conservés | - | 55 fichiers |
| 2026-11-16 | `9ad7116`, `349febc`, `c9f8555`, `8df078d` | D-067 et correctifs (PR #92 à #95) | 61 | tests 28, 50 |
| 2026-11-16 | `a909074`, `64e0961`, `2ad3c29`, `8dec42c`, `58ad8db`, `33ab8ef` | D-064, menu carburant, D-068, D-078, D-079, fenêtres (PR #97 à #102) | 62 à 65 | 58 fichiers et tests ciblés |
| 2026-11-17 | `3ff151d` | Pesée CBG à deux sources D-081 (PR #104) | 66 | 62 fichiers |
| 2026-11-19 | `588ba98` | Rattrapage D-098, D-101 : `main` jusqu'à PR #125 et correction de quatre tests | 75 | 72 fichiers |
| 2026-11-20 | `a0c7b84` | Lots 2 à 9 (D-120 à D-129) | 86 | 70 fichiers |
| 2026-11-20 | `e81e2d6` | Catalogue T2 (D-104, PR #129), autre session ; constaté, bundle sans les écrans des lots 2 à 9 | - | - |
| 2026-11-20 | `f423312` | Complétion D-130 | 88 | 71 fichiers |
| 2026-11-20 | `24782db` | Fiches T5 vague 1 (D-105, PR #130), autre session ; constaté | 89 | - |
| 2026-11-21 | `5129df9` | Tare dans la flotte, alignement sur `24782db` | 89 | 72 fichiers |
| 2026-11-21 | `69847bc`, `71c0f80`, `10d1b31`, `858cc1d` | Moteur documentaire et fiches D-131 à D-134 | 91 à 94 | 73 fichiers |

Les SHA `588ba98`, `a0c7b84`, `f423312`, `5129df9`, `69847bc`, `71c0f80`, `10d1b31` et `858cc1d` ne sont pas présents dans l'historique de `origin/main` (`git cat-file --batch-check` : « missing ») : ils ont été construits hors de `main` puis le code a été rapatrié (PR #131 `integ/recup-prod-5129df9`, PR #133 `audit/prod-0fe43ee` ; erratum D-137 du registre).

Contrôles communs à chaque ligne : `/` 200, REST 401 sans clé, seul JWT du bundle `role: anon`, release précédente conservée ; tests de restauration consignés aux lignes `16f149e`, `833e253`, `4eb12e6`, `3dc77d4`, `3bbfded`, `9ad7116`, `a909074`, `2ad3c29`, `8dec42c`, `58ad8db`, `3ff151d` et aux deux tests isolés des 2026-11-15 et 2026-11-16.

## 2. Fusionné sur `main` après la dernière release consignée

`docs/SIGTB_GPS_ANDROID_SPEC.md` cite la production `dfc929b` (PR #156) comme base d'alignement de l'application Android, sans ligne de journal. Rien d'autre n'est consigné dans le dépôt pour les fusions ci-dessous.

| Fusion | Date (commit) | PR | Contenu | Migration ajoutée |
|---|---|---|---|---|
| `9b23a58` | 2026-11-22 | #134 | Reprise du moteur documentaire D-137 | `20261130090000` |
| `744274a` | 2026-11-22 | #136 | Menu et écrans hérités D-139 | - |
| `d82c01e`, `dc7f1b1`, `00cffe0`, `9e805c6`, `ac3519c` | 2026-11-22 | #138 à #141, #143 | Socle des fiches D-138, FC D-140, cachets et pneus D-141, voyages I2 et I8 D-142, FRET D-143 | `20261130100000`, `20261130110000`, `20261201100000` à `20261201130000` |
| `65dd61f` | 2026-11-22 | #144 | Cahier des charges directeur (D-150) | - |
| `4032376`, `8d34286`, `7131634` | 2026-11-22 | #145, #146, #148 | Menu GPS D-147, catalogue D-144, pesée agent KOGON D-145 et état mensuel D-146 | `20261201140000` à `20261201160000` |
| `6067d35`, `0b6c969` | 2026-11-22 | #147, #149 | Audit lot 0, architecture lot 1, D-151 | - |
| `0906aa4` | 2026-11-22 | #150 | Voyages I1, I3 à I7 (D-148, D-149) | `20261201170000`, `20261201180000` |
| `67cb1c4` | 2026-11-22 | #151 | Application Android SIGTB Terrain (D-153) | - |
| `a65a87e` | 2026-11-22 | #152 | Appareils D-152, synchronisation D-154, net SIGTB D-155 (lots 2, 4, 10) | `20261202090000` à `20261202110000` |
| `7d10688`, `0e78cc1` | 2026-11-22 | #153, #154 | Test 51 aligné sur D-155 ; restauration avec extensions du dump | - |
| `106d8cd` | 2026-11-22 | #155 | Positions GPS et carte, D-156, D-157 (lot 5) | `20261203090000` |
| `dfc929b` | 2026-11-22 | #156 | Flotte et géorepérage D-158, événements terrain D-159 (lots 6, 7, 8) | `20261203100000`, `20261203110000` |
| `f1c1fa6`, `5b2c229` | 2026-11-22 | #157, #160 | Compilation et alignement Android | - |
| `94148ca`, `32c7d56` | 2026-11-22 | #158, #161 | Centre de contrôle D-160 et décisions D-161 (lot 9) | `20261203120000`, `20261205090000` |
| `f39d97a` | 2026-11-22 | #159 | Moteur générique des fiches D-170 | `20261204090000` |
| `05afd35` | 2026-11-22 | #162 | Jumeau et cycles D-162 (lots 11, 12) | `20261205100000` |
| `b45d43e` | 2026-11-22 | #163 | Dispatch recommandé D-163 (lots 13, 14) | `20261205110000` |
| `cf8e43b` | 2026-11-22 | #164 | Fiches D-171 à D-175, intégration D-176 | `20261206090000` à `20261206150000` |
| `8d82bec` | 2026-11-22 | #165 | PDF serveur des documents D-177 | `20261206160000` |
| `f8a81bf` | 2026-11-22 | #166 | Adaptation E2E et deux défauts d'écran D-178 | - |
| `9bd023e` | 2026-11-22 | #167 | Choix du propriétaire sur le dispatch D-164 | `20261205120000` |
| `2434ff5` | 2026-11-22 | #168 | Panneau des recommandations protégé contre une réponse inattendue | - |

Remarque d'ordre : `20261205120000` (PR #167) est fusionnée après `20261206090000` à `20261206160000` (PR #164, #165) ; une base qui aurait déjà reçu ces dernières l'appliquera hors ordre (`appliquer-migrations.sh` l'accepte). À vérifier au prochain constat de production.

## 3. À compléter

- Reporter au journal du serveur, puis ici, chaque déploiement postérieur à `858cc1d` (SHA servi, dump, migrations, tests, contrôles).
- `docs/SIGTB_RELEASE_NOTES.md` s'arrête à `3ff151d` (2026-11-17) : les notes utilisateur des releases `588ba98` et suivantes restent à écrire par la session qui déploie.
