# Etat de reprise de l'execution

A lire en premier a chaque reprise de session.

| Champ | Valeur |
|---|---|
| Mandat | Transformation autonome du 2026-11-23 (remplace les instructions precedentes ; seules les operations reelles irreversibles, les depenses, les engagements contractuels et le deploiement en production attendent une autorisation) |
| Depot de travail | `C:/Users/ELHAMADOUTIDIANEDIAL/Projets/wt-transfo` (worktree git ; le checkout principal est partage avec une autre session) |
| Branche en cours | `transfo/t2-performance` (depuis `main` apres PR #183) |
| Lot en cours | T2 (`lots/T2_ECRITURES_SERVEUR_PERFORMANCE.md`) ; restes de T1 : `dossier_financier` et calcul des clauses par version, heures productives exigees a la saisie FP (T1-10), T1-12, T1-15, T1-16 |
| Decision ouverte | D-192 (consignee dans `docs/SIGTB_2.0_DECISIONS.md`) |
| Production | Non touchee. Version `cb04383` ; lots T0 et T1 fusionnes ou en cours, non deployes (autorisation requise) |

## Lots

| Lot | Etat | Preuve |
|---|---|---|
| T0 Fondations | FUSIONNE (PR #181), non deploye | rejeu 132/132, pgTAP 84 fichiers, vitest 403, revue independante |
| T1 premiere livraison | FUSIONNE apres revue independante, non deploye | voir ci-dessous |

## Etat des tickets T1

| Ticket | Etat | Preuve |
|---|---|---|
| T1-01 tonnage retenu unique | TESTE | migration `20261209090000`, test 92 (10 assertions) |
| T1-02 vues de realisation | TESTE | meme migration ; tests 10, 41, 46 inchanges et verts |
| T1-03 lecteurs d'interface | TESTE (tableau de bord, liste des voyages) ; `Operations/EtapeVoyage.tsx` reste sur les colonnes du voyage | `src/lib/tonnage.ts`, vitest 407, e2e verts |
| T1-04 colonnes heritees declarees non sources | A FAIRE | |
| T1-05, T1-06 une porte pour le ticket CBG | CLOS SANS CODE | garde unique deja en place, voir `DECISIONS.md` KD-04 revise |
| T1-07 regrouper les ecrans de pesee | A FAIRE (lot T4, routes) | |
| Correctif facture CBG : un tarif par voyage | FUSIONNE apres revue independante, non deploye | migration `20261209150000`, test 96 |
| T1-08 tarif a la date d'operation (facture CBG) | TESTE | migration `20261209130000`, test 94 (9 assertions) |
| T1-09 meme regle controle loueur | TESTE pour le controle ; `dossier_financier` A FAIRE | migration `20261209140000`, test 95 |
| T1-10 heures productives exigees a la saisie FP | A FAIRE | le controle rend deja la ligne "a completer" sans elles |
| T1-11 controle sur heures productives et tolerance | TESTE | test 95 (8 assertions) ; tests 19 et 21 ajustes (heures productives = heures de marche) ; reglage expose dans Parametres |
| T1-13, T1-14 | CLOS SANS CODE | conserves par D-180 (decision du proprietaire), voir `DECISIONS.md` |
| T1-12, T1-15, T1-16 | A FAIRE | |

## Lot T2

| Ticket | Etat | Preuve |
|---|---|---|
| Chargement differe du tableau de bord et de la carte | TESTE, FUSIONNE | bundle initial 408 kB (avant 614 kB) |
| Pagination serveur dans `PageListe` | A FAIRE | |
| Fonctions serveur pour les 44 ecritures directes | A FAIRE | doc 07 R-03 |
| Retrait du code mort (7 fichiers) | A FAIRE | doc 07 R-15 |

## Prochaine action exacte (mise a jour)

1. T2 : pagination serveur dans `src/components/ui/PageListe` (`.range()`, compte exact, filtres et tri serveur), puis ecritures directes par fonctions serveur, referentiel par referentiel, avec revue independante.
2. Restes de T1 listes ci-dessus.

## Prochaine action exacte (historique)

1. Lire `test-results/rejeu-t1.log` (rejeu complet) ; corriger toute regression.
2. Relecture independante (argent) de `20261209130000` et `20261209140000`.
3. Commit, PR, fusion de la premiere livraison T1 ; puis T1-05 a T1-07 (une porte pour le ticket CBG), T1-13, T1-14, `dossier_financier`, T1-10, T1-03 restant.

## Commande de reprise

```
cd C:/Users/ELHAMADOUTIDIANEDIAL/Projets/wt-transfo && git status && git log --oneline -5 && bash scripts/ci-qualite.sh && bash scripts/rejeu-migrations.sh --tests
```
