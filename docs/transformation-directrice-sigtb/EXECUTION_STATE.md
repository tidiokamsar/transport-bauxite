# Etat de reprise de l'execution

A lire en premier a chaque reprise de session.

| Champ | Valeur |
|---|---|
| Mandat | Transformation autonome du 2026-11-23 (remplace les instructions precedentes ; seules les operations reelles irreversibles, les depenses, les engagements contractuels et le deploiement en production attendent une autorisation) |
| Depot de travail | `C:/Users/ELHAMADOUTIDIANEDIAL/Projets/wt-transfo` (worktree git ; le checkout principal est partage avec une autre session) |
| Branche en cours | `transfo/t0-fondations` (depuis `origin/main` `8cd7c65`) |
| Lot en cours | T0 Fondations (`lots/T0_FONDATIONS.md`) |
| Ticket en cours | T0-11 (verification du test global de securite au rejeu) |
| Decision ouverte par le lot | D-191 (a reporter dans `docs/SIGTB_2.0_DECISIONS.md` a la fusion) |
| Production | Non touchee. Version `cb04383` ; aucun deploiement sans autorisation |

## Etat des tickets T0

| Ticket | Etat | Preuve |
|---|---|---|
| T0-01 test de la recherche | TESTE | vitest 69 fichiers verts (403 tests) |
| T0-02 fonction de positions aleatoires | IMPLEMENTE | migration `20261208090000`, test 88 |
| T0-03 `log_user_activity` | IMPLEMENTE | migration `20261208090000`, test 88 |
| T0-04 separation sur la tare | IMPLEMENTE | migration `20261208100000`, test 89 |
| T0-05 ordre des migrations | TESTE | `scripts/controle-ordre-migrations.sh` (cas hors ordre refuse), branche dans `ci-qualite.sh` et `deploy/vps/appliquer-migrations.sh` |
| T0-06 ecrans sur sources GPS abandonnees | IMPLEMENTE | `DashboardView.tsx` lit `v_dernieres_positions` ; `CarteFlotte.tsx` sur `urlTuiles` ; e2e mis a jour |
| T0-07 paie retiree du menu | IMPLEMENTE | entree retiree, `PayrollView` en bandeau "non repris", deux modales supprimees |
| T0-08 `geofence-monitor` | IMPLEMENTE | dossier supprime (jamais deploye) |
| T0-09 CSP et refus d'appareil | A FAIRE | touche le serveur partage : la partie Caddy attend une autorisation de deploiement |
| T0-10 rejeu et restauration | EN COURS | rejeu local ; restauration serveur au prochain deploiement autorise |
| T0-11 securite globale | IMPLEMENTE | migration `20261208110000` (revocations `anon`), test 91 |
| T0-12 porte qualite et etat connu | A FAIRE | |

## Prochaine action exacte

1. Lire le resultat du rejeu de diagnostic (`test-results/rejeu-t0.log`) ; si les tests 88, 89, 91 echouent, corriger ; si l'echec en cascade se reproduit, diagnostiquer le conteneur (`docker logs`).
2. E2E du tableau de bord : `npx playwright test e2e/tableau-de-bord.spec.ts`.
3. Commit, PR, fusion du lot T0 (partie sans serveur), puis T1.

## Commande de reprise

```
cd C:/Users/ELHAMADOUTIDIANEDIAL/Projets/wt-transfo && git status && git log --oneline -5 && bash scripts/ci-qualite.sh && bash scripts/rejeu-migrations.sh --tests
```
