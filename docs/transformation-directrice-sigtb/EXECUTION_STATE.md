# Etat de reprise de l'execution

A lire en premier a chaque reprise de session.

| Champ | Valeur |
|---|---|
| Mandat | Transformation autonome du 2026-11-23 ; seules les operations reelles irreversibles, les depenses, les engagements contractuels et le deploiement en production attendent une autorisation |
| Methode | Un agent par lot, chacun dans sa copie git (worktree) avec plages de migrations et de tests reservees ; relecture independante par agent avant toute fusion touchant RLS, SECURITY DEFINER, argent ou migration ; rejeu complet seul avant fusion ; fusion par la coordination |
| Production | DEPLOYEE : derniere version `919d70a` le 2026-11-24 03:56 UTC (166 migrations, restauration IDENTIQUE), APK 0.2.0 publiee. Donnees reelles depuis le 2026-11-23 21:58 UTC : tout deploiement attend l'accord du proprietaire |
| CI GitHub | Ne demarre pas (compte bloque pour facturation, D-015) : seule la CI locale fait foi |

## Livraisons fusionnees (2026-11-23)

| PR | Lot | Decision | Preuve |
|---|---|---|---|
| #181 | T0 fondations de securite | D-191 | rejeu, pgTAP 88/89/91, revue |
| #182 | T1 tonnage unique, tarif a la date, controle loueur | D-192 | pgTAP 92/94/95, revue |
| #183 | Correctif facture CBG, un tarif par voyage | D-192 | pgTAP 96, revue |
| #184 | T2 chargement differe du tableau de bord | - | bundle initial 614 vers 408 kB |
| #185 | Restes T1 (clauses, dossier financier, heures productives FP, saisie heritee fermee) | D-193 | pgTAP 97/98, revue |
| #186 | T2 pagination serveur, code mort | D-194 | 162 e2e, baseline lint 15 |
| #188 | T2 ecritures serveur des referentiels | D-195 | pgTAP 100-103, revue (fuite du journal corrigee) |
| #187 | T3 validations, statut de rotation, cloture liee a la facture, delais | D-196 | pgTAP 110-113, revue |
| #189 | Carte toujours affichee, cadrage Sangaredi | D-199 | e2e |
| #190 | T6 PWA, file hors ligne IndexedDB par compte, APK de debug | D-198 | vitest 441, e2e hors ligne, 43 tests Android |

Dernier rejeu complet : 165 migrations, 113 fichiers pgTAP verts.

## En cours

| Lot | Etat |
|---|---|
| T5 couts et pilotage | FUSIONNE (PR #192, D-197) et DEPLOYE |
| T4 routes, pages, charte graphique | FUSIONNE et DEPLOYE (PR #195, #196, #199 ; D-201 a D-203) |
| T3, T6 restes ; plans de site ; lien APK | FUSIONNE et DEPLOYE (PR #198, #200, #201, #202 ; D-204 a D-207) |
| Plans dans le Dispatch, ecrans Dispatch/Voyages, tablette | FUSIONNE et DEPLOYE (PR #207, #210, #212 ; D-209 a D-211) |
| Reenregistrement d'appareil, application Android, refonte visuelle | FUSIONNE et DEPLOYE (PR #216, #218, #219 ; D-220 a D-222) |
| Tableaux de bord ; correctif etat_creances (signe des avoirs) | FUSIONNE et DEPLOYE (PR #217, #221 ; D-223, D-224) |
| Bornage par site des factures et des creances | A FAIRE (constat de revue : un lecteur de site voit les factures et creances de tous les sites) |

## Restes identifies (a planifier)

- T2 : 27 ecritures directes restantes (documents d'engin, cuves, ordres de travail et plans preventifs selon KD-09, articles et magasins, controles de depart et reglages, fiche societe et profils, techniques) ; retrait des politiques d'ecriture directe apres bascule (T2-15) ; 6 listes encore chargees en entier.
- T3 : badge de statut dans la fiche du voyage, ecran de saisie des delais, separation pages Validations et Notifications, T3-11 a T3-14 (binomes, scenario J1, parcours contre vraie base, guide). Signature unique de la facture CBG non codee : D-137 et D-175 l'interdisent, choix au proprietaire (D-196).
- T6 : copies de lecture par liste et page des saisies hors ligne (apres T4) ; version minimale d'appareil (migration) ; tablette reelle et MDM BLOQUES PAR DEPENDANCE EXTERNE.
- T7 : sur declencheurs (trois mois de donnees reelles validees, choix de boitier, accord Neemba).

## Prochaine action exacte

1. T2 restes fusionnes et deployes (PR #193, D-200).
2. Lancer T4 (routes par pilier, pages, charte graphique, Mon travail) en tranches par pilier.
3. Puis les restes ci-dessus, dans l'ordre T2, T3, T6.

## Commande de reprise

```
cd C:/Users/ELHAMADOUTIDIANEDIAL/Projets/wt-carte && git fetch && git status && git log --oneline -8 origin/main && bash scripts/ci-qualite.sh && bash scripts/rejeu-migrations.sh --tests
```
