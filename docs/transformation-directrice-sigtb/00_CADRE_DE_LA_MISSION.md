# 00. Cadre de la mission de transformation directrice

Mandat recu du proprietaire le 2026-11-22 (date `date -u` : 2026-11-22 23:34 UTC). Mission d'etude : audit, benchmark, reconception, plan directeur. Pendant l'etude : aucun code modifie, aucune migration, aucun deploiement, aucune donnee de production touchee.

## Etat de depart constate (phase 0)

| Element | Valeur | Preuve |
|---|---|---|
| Commit de reference | `ea79b53` (main) | `git log -1` |
| Production | version `cb04383`, 129 migrations ; donnees d'exemple purgees le 2026-11-22 (D-190) ; 7 comptes reels, 1 site | `docs/SIGTB_2.0_HEBERGEMENT_VPS.md` journal ; D-190 |
| Migrations | 129 fichiers dans `supabase/migrations` (base de reference `20260903000000` + migrations additives) | `ls supabase/migrations` |
| Tests base | 81 fichiers pgTAP dans `supabase/tests/database` | `ls` |
| Frontend | React 18 + TypeScript + Vite + Tailwind ; 276 fichiers `.tsx`, 175 `.ts` ; 53 dossiers de composants (erratum de la relecture du 2026-11-23 : 51 dans la premiere version ; `ls -d src/components/*/` donne 53 a `ea79b53`) ; Leaflet ; routeur maison a fragments `src/components/ui/routeur.ts` (D-090), adresses `#/vue/id/action` (erratum du 2026-11-23 : la phase 0 supposait l absence de routeur, le groupe E l a constate) | `src/`, `package.json` |
| E2E | 51 fichiers dans `e2e/` : 50 specs Playwright (158 `test(`) et l'aide `api-simulee.ts` ; API simulee + parcours | `e2e/` |
| Android | `android/` Kotlin, Compose, Room, WorkManager, Keystore ; 33 fichiers `.kt` ; compile, 37 tests, jamais essaye sur tablette | `android/`, D-152 a D-157 |
| Edge Functions | 4 | `supabase/functions` |
| Decisions | 167 lignes `D-xxx` | `docs/SIGTB_2.0_DECISIONS.md` |
| Documentation | 94 entrees dans `docs/` | `ls docs` |

## Responsabilites metier a respecter (decisions consignees)

- KOGON MINING exploite ; Neemba Guinee loue les engins et assure la maintenance selon contrat ; CBG fournit le carburant et fait la pesee officielle ; KOGON collecte les tickets CBG et rapproche.
- Camions loues a Neemba ; pneumatiques a la charge de KOGON.
- Unite de facturation parametrable engin par engin (D-033) : camions au kilometre contractuellement eligible, engins de chargement aux heures productives eligibles ; aucune unite figee dans le code.
- Rotations successives sans retour obligatoire a KOGON.
- GPS et capteurs facultatifs ; mode manuel toujours possible (D-150, D-156, D-190 : GPS de la tablette, pas de boitier).
- Fiches papier (D-138 a D-180) : quatre gestes dans le module (imprimer vierge ou preremplie avec numero unique et code-barres, remplir sur papier, saisir avec scan, valider par une autre personne) ; pas de registre global des fiches ; rien ne compte avant validation.
- Documents : familles collecte, controle, officiel ; visas par le chef du module puis DG pour l'officiel ; un cachet par service ; pas de signature electronique qualifiee.
- Le proprietaire a demande que les modales metier deviennent des pages dediees.
- Regles non negociables : aucune donnee inventee ; securite serveur (RLS, fonctions SECURITY DEFINER) ; corrections par evenement trace ; une position ancienne n'est jamais affichee comme en direct ; chaque KPI expose periode, source, fiabilite, heure.

## Statuts d'audit (exclusifs)

EXISTANT ET FONCTIONNEL ; EXISTANT MAIS INCOMPLET ; A REFACTORISER ; PARTIELLEMENT IMPLEMENTE ; INTERFACE SANS FONCTION REELLE ; NON CONNECTE AUX DONNEES ; NON CONFORME AU METIER ; DOUBLON ; MANQUANT ; A TESTER ; VALIDE AVEC PREUVES.

Note : aucune fonctionnalite n'est VALIDE AVEC PREUVES au sens du mandat, puisque aucun PV de recette par un acteur reel n'existe (bloc 1, section 5).

## Classes de decision

CONSERVER ; CORRIGER ; AMELIORER ; REFACTORISER ; FUSIONNER ; DEPLACER ; REMPLACER ; RECONSTRUIRE ; CREER ; ABANDONNER.

## Organisation du travail

| Groupe | Documents |
|---|---|
| A. Audit technique et fonctionnel | 01, 02, 07, 17, 25 |
| B. Benchmark, GPS, telematique | 03, 29, 30 |
| C. Processus et workflows | 05, 06, 08, 13, 14 |
| D. Catalogues et pilotage | 09, 10, 11, 12, 15 |
| E. Experience, design, mobilite | 16, 18, 19, 20, 21, 22, 23, 24 |
| F. Architecture technique | 26, 27, 28, 31, 32 |
| Coordination | 04, 33, 34, 35, 36, PROGRESS, DECISIONS, HYPOTHESES_ET_POINTS_A_CONFIRMER, README |

Chaque groupe a ete confie a un agent distinct ; la coordination consolide et arbitre les contradictions.
