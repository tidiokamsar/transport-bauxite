# Lot T1 : restes (branche `transfo/t1-restes`)

Redige le 2026-11-23 (`date -u`), depuis `origin/main` = `827e976`. Fusion et deploiement : non faits (hors mandat de cette branche).
Fichiers partages (EXECUTION_STATE, EXECUTION_LOG, DECISIONS, `docs/SIGTB_2.0_DECISIONS.md`, CLAUDE.md) non modifies : la decision proposee ci-dessous est a y reporter a la fusion.

## 1. Perimetre et etat

| Point | Ticket | Etat | Preuve |
|---|---|---|---|
| `dossier_financier` : versions effectivement appliquees par la facture | T1-09 (reste) | TESTE | migration `20261210090000`, test 97 (assertions 14 a 17), test 98 (repli, clause d'une ligne) ; ecran `Facturation/DossierFinancier.tsx` |
| Clauses chiffrees a la version de leur periode | T1-09 (reste) | TESTE | migration `20261210100000`, test 98 (3 assertions) ; test 48 inchange et vert |
| Heures productives exigees sur la FP (engin au tarif horaire) | T1-10 | TESTE | migration `20261210110000`, test 98 (11 assertions) ; `Fiches/cycleFiche.ts` + vitest |
| `Operations/EtapeVoyage.tsx` lit le tonnage a la source unique | T1-03 (reste) | TESTE | `chargerTonnages` (`v_tonnage_voyages`) ; e2e `voyages.spec.ts` vert |
| Colonnes heritees de `trips` commentees | T1-04 | TESTE | migration `20261210120000`, test 98 (1 assertion) |
| Scenario serveur J1 partiel | T1-15 | TESTE | test 97 (17 assertions) |

## 2. Changements

### 2.1 `dossier_financier` (20261210090000)

- `contrat.versions_appliquees` : une entree par version portee par les lignes (`facture_lignes.contrat_version_id` pour un tarif ; version de la clause pour une ligne de clause), avec nombre de lignes et montant HT. Repli sur la version a la date d'emission seulement si aucune ligne ne porte de version, et dit comme tel (`base` = « repli : ... »).
- `contrat.version_applicable` : la version si elle est seule, `null` si la facture en ventile plusieurs.
- `lignes[].contrat_version` : version de chaque ligne.
- Defaut corrige au passage : la clause d'une ligne etait jointe par `contrat_clauses.id = facture_lignes.calcul_clause_id`, or cette colonne reference `calculs_clauses` (20261121120000 l. 342) ; le dossier n'affichait donc jamais la clause d'une ligne. Elle est lue par son calcul (test 98).

### 2.2 `calculer_clauses` (20261210100000)

Version lue par `version_contrat_applicable` a la fin de la periode du rapport. Si la version au debut de la periode differe (avenant en cours de periode, ou contrat sans version au debut), le calcul est **refuse** avec la liste des avenants : les engagements d'un rapport fige sont mesures sur toute la periode, la mesure ne se ventile pas par version. Le rapport se regenere sur deux periodes coupees a la date d'effet (`generer_rapport_performance` accepte toute periode). Ancien comportement : version de plus grand numero a la fin de periode, appliquee sans signal.

### 2.3 Heures productives (20261210110000)

- `heures_productives_exigees(engin, date)` (SECURITY DEFINER, renvoie un booleen) : tarif propre a l'engin dans la version en vigueur a la date d'un contrat signe ; sinon tarif general unique du contrat de l'engin (`vehicles.contrat_id`). Un tarif par categorie ne se rattache pas a un engin (la categorie est sur la ligne de facture du loueur) : non pris en compte.
- `pointage_engin_verifier` (commun a `saisir_pointage_fiche` et a `fiche_ligne_pointage_engins`) refuse un pointage sans heures productives quand la fonction ci-dessus est vraie, a la date de la fiche. Le refus « heures productives > heures de marche » existait deja ; il est conserve et teste.
- `fiche_ecarts_pointage_engins` : ecart `heures_productives_requises` en alerte avant validation.
- `erreursPointage(saisie, heuresExigees)` aligne sur la regle serveur (vitest). Constat : la page `SaisiePointagePage` qui l'appelait n'est plus montee (D-171, gabarit generique) ; la regle est donc portee par le serveur et par l'ecart du controle de la fiche.

### 2.4 Tonnage (T1-03, T1-04)

- `EtapeVoyage.tsx` : tonnage lu par `chargerTonnages` ; voyage absent de la vue = « non pesé » ; erreur de lecture = « indisponible », aucun repli sur les colonnes du voyage.
- Commentaires sur `gross_weight`, `tare_weight`, `net_weight`, `load_weight`, `net_weight_reception`, `accepted_tonnage`.
- Inventaire des lecteurs SQL (pg_proc et vues, rejeu du 2026-11-23) : `generer_facture`, `decider_ligne_reconciliation` et `facture_cbg_donnees` n'en lisent aucune. **Constat** : `actualiser_reconciliation` les lit encore pour constituer la base de la reconciliation (`net_weight` puis `load_weight` pour la base « charge », `net_weight_reception` en dernier repli de la base « recu », `accepted_tonnage` pour la base « accepte », retiree a l'ouverture depuis D-148). Ce sont des sources amont, pas des lecteurs a realigner ; les commentaires le disent. Autres lecteurs (indicateurs, rapports : `indicateurs_exploitation`, `rapport_client`, `production_journee`, etc.) : hors perimetre, a traiter avec T1-03 cote serveur.

## 3. Migrations

| Fichier | Nature |
|---|---|
| `20261210090000_t1_dossier_financier_versions.sql` | `CREATE OR REPLACE FUNCTION dossier_financier` (lecture seule) |
| `20261210100000_t1_clauses_version_periode.sql` | `CREATE OR REPLACE FUNCTION calculer_clauses` |
| `20261210110000_t1_heures_productives_fp.sql` | fonction ajoutee `heures_productives_exigees` ; `CREATE OR REPLACE` de `pointage_engin_verifier`, `fiche_ecarts_pointage_engins` |
| `20261210120000_t1_colonnes_heritees_trips.sql` | `COMMENT ON COLUMN` (6) |

Toutes additives et rejouables ; aucune migration existante modifiee ; aucune donnee ecrite.

## 4. Tests

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur |
| `bash scripts/ci-qualite.sh` | typecheck 0 (baseline 0), lint 0 erreur, 28 avertissements (baseline 28), ordre des migrations conforme |
| `npx vitest run` | 70 fichiers, 408 tests verts |
| `bash scripts/rejeu-migrations.sh --tests` | 140 migrations sur 140, 90 fichiers pgTAP, 2867 assertions, 0 echec (97 : 17, 98 : 19) |
| e2e Playwright | `voyages`, `dispatch`, `double-authentification`, `facturation`, `fiches`, `operations-transport`, `flotte`, `contrats-finance` : 32 verts |

## 5. Decision proposee : D-193 (a consigner dans `docs/SIGTB_2.0_DECISIONS.md`)

**D-193. Restes du lot T1 : version appliquee dans le dossier financier, clauses par periode, heures productives exigees, colonnes heritees.**

1. Le dossier financier d'une facture affiche les versions du contrat portees par ses lignes ; la version a la date d'emission n'est qu'un repli nomme comme tel.
2. Une clause chiffree se calcule a la version en vigueur sur toute la periode de son rapport. Un rapport dont la periode chevauche un avenant (ou le debut du contrat) est refuse : on le regenere sur des periodes coupees a la date d'effet. Aucune ventilation supposee d'une mesure d'engagement.
3. Les heures productives sont exigees sur la FP, a la saisie et a la validation, quand le tarif applicable a l'engin a la date de la fiche est a l'heure (tarif de l'engin, sinon tarif general unique du contrat de l'engin). Un tarif par categorie ne declenche pas l'exigence ; le controle du loueur rend alors la ligne « a completer ».
4. Les colonnes de poids de `trips` sont heritees : aucun lecteur nouveau ; leur retrait suppose de retirer les bases « charge » et « accepte » de la reconciliation (decision du proprietaire, non prise ici).

Option par defaut retenue sans reponse : les quatre points ci-dessus. Consequence : un rapport de performance mensuel sur un mois d'avenant doit etre scinde.

## 6. Non fait et pourquoi

- Validation d'une FP de l'ancienne saisie (pointage ecrit avant la validation) : la regle s'applique a la saisie ; un pointage saisi avant l'entree d'un tarif horaire n'est pas re-verifie a la validation (`controler_fiche`, fonction longue non reprise). Le controle du loueur le rend « a completer ». Production sans donnee reelle (D-076).
- Scenario 97 : voyages poses en fixture (creation et avancement couverts par les tests 09 et 61) ; controle Neemba sur heures productives couvert par le test 95, pas rejoue dans 97.
- Lecteurs serveur des colonnes heritees hors facturation (indicateurs, rapports) : non realignes.
- T1-07, T1-12, T1-16 : hors perimetre de cette branche.

## 7. A faire relire (argent)

- `calculer_clauses` : refus sur avenant chevauchant (changement de comportement voulu ; le test 48 reste vert).
- `dossier_financier` : montants par version = somme des lignes ; correctif de jointure de la clause.
- `heures_productives_exigees` : regle de priorite des tarifs, identique a `controler_facture_fournisseur` sauf la categorie.

## 8. Retour arriere

Reappliquer les definitions precedentes : `dossier_financier` (20261128130000), `calculer_clauses` (20261121120000), `pointage_engin_verifier` et `fiche_ecarts_pointage_engins` (20261206100000) ; `COMMENT ON COLUMN ... IS NULL` ; revert du commit d'interface. La fonction `heures_productives_exigees` peut rester sans appelant.
