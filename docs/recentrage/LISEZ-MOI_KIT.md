# Kit de démarrage Claude Code — SIGTB (KOGON MINING)

Ce kit contient tout ce dont Claude Code a besoin pour reprendre SIGTB en autonomie :
la mission, le contexte métier, l'état réel du dépôt, les décisions à inscrire, les
principes d'architecture, le plan des lots, la journée de référence, les fiches terrain
et les indicateurs. Il complète `CLAUDE.md` et le registre des décisions, sans les
remplacer.

État de référence : dépôt `tidiokamsar/transport-bauxite`, branche `main`, commit
`dc9c35a` du 3 décembre 2026 (262 décisions, 200 migrations, Android 0.6).

## Contenu

| Fichier | Rôle |
| --- | --- |
| `PROMPT_DEMARRAGE.md` | Le texte court à coller dans Claude Code |
| `docs/recentrage/00_MISSION.md` | La mission complète : objectif, principes, lots, arrêts, fin |
| `docs/recentrage/01_CONTEXTE_METIER.md` | KOGON, CBG, Neemba, cycle de production, argent, carburant, HSE |
| `docs/recentrage/02_ETAT_DU_DEPOT.md` | Ce qui existe, ce qui se contredit, les risques |
| `docs/recentrage/03_DECISIONS_A_INSCRIRE.md` | Les 9 décisions du propriétaire, au format du registre |
| `docs/recentrage/04_ARCHITECTURE.md` | Cinq principes, quatre dossiers, disponibilité, tonnages, interfaces |
| `docs/recentrage/05_PLAN_DES_LOTS.md` | Lots R0 à R8 : contenu, existant à réutiliser, critère de fin |
| `docs/recentrage/06_JOURNEE_DE_REFERENCE.md` | Le scénario de recette et les vérifications |
| `docs/recentrage/07_FICHES_TERRAIN.md` | Champs et règles des fiches HSEC 1 à 5 et des fiches terrain |
| `docs/recentrage/08_INDICATEURS_ET_RENTABILITE.md` | Formules, indicateurs, questions de pilotage |
| `docs/recentrage/09_ECARTE.md` | Ce qui a été volontairement écarté, et pourquoi |
| `docs/recentrage/10_A_FOURNIR_PAR_LE_PROPRIETAIRE.md` | La liste de ce que le propriétaire doit fournir |
| `docs/recentrage/11_CORRECTIFS_CLAUDE_MD.md` | Les corrections à apporter à `CLAUDE.md` |
| `docs/fiches-client/LISEZ-MOI.md` | L'endroit où déposer les 7 fiches PDF du client |

## Démarrer en 6 étapes

1. Mettre à jour la copie locale du dépôt (`git pull` sur `main`).
2. Copier le contenu de ce kit à la racine du dépôt : les dossiers `docs/recentrage/` et
   `docs/fiches-client/` rejoignent `docs/`.
3. Déposer les 7 fiches PDF du client dans `docs/fiches-client/` (facultatif au départ :
   sans elles, Claude marque les gabarits « à confirmer »).
4. Faire un commit sur une branche `docs/recentrage-kit` et l'envoyer sur GitHub.
5. Ouvrir Claude Code à la racine du dépôt et coller le contenu de `PROMPT_DEMARRAGE.md`.
6. Approuver les demandes d'accès qui s'affichent (dépôt, commandes), puis laisser
   travailler. Claude s'arrête seul dans cinq cas (voir `00_MISSION.md`, section 9).

## Reprendre après une interruption

Coller : « Reprends la mission depuis docs/SIGTB_MASTER_EXECUTION_PLAN.md et
docs/recentrage/00_MISSION.md. »
