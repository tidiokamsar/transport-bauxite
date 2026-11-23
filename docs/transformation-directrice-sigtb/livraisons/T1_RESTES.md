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
- `lignes[].contrat_version` : version de chaque ligne ; `contrat.lignes_sans_version` : nombre de lignes sans version, affiche a l'ecran.
- Defaut corrige au passage : la clause d'une ligne etait jointe par `contrat_clauses.id = facture_lignes.calcul_clause_id`, or cette colonne reference `calculs_clauses` (20261121120000 l. 342) ; le dossier n'affichait donc jamais la clause d'une ligne. Elle est lue par son calcul (test 98).

### 2.2 Clauses : un rapport de performance par version (20261210100000)

Les engagements d'un rapport fige sont mesures sur toute sa periode : la mesure ne se ventile pas par version. Un rapport ne couvre donc qu'une version, garanti a chaque porte (corrige apres la revue independante : le premier mecanisme proposait de scinder un rapport deja remis, ce que `generer_rapport_performance` refuse, la premiere moitie du mois d'avenant n'aurait jamais ete calculable) :

- `decoupe_periode_versions(contrat, du, au)` : NULL si une seule version, sinon le message exact des periodes a generer ;
- `generer_rapport_performance` refuse une periode a cheval (« generer les periodes du 01/06 au 15/06, du 16/06 au 30/06 ») ; un brouillon de meme debut se regenere avec une fin plus courte, la seconde periode commence a la date d'effet ;
- `marquer_rapport_remis` refuse un brouillon a cheval (genere avant la garde) ;
- `controler_date_avenant` refuse un avenant dont la date d'effet tombe dans un rapport deja remis (meme regle que les periodes facturees) ;
- `calculer_clauses` lit la version par `version_contrat_applicable` et refuse un rapport remis a cheval (possible seulement avant ces gardes ; aucun en production, D-076) ;
- contrat entrant en vigueur en cours de mois : la periode avant la premiere version est refusee ; le premier rapport commence a la date d'effet de la premiere version (message exact, test 98).

Parcours complet teste (test 98) : mois d'avenant refuse ; premiere moitie generee, remise, calculee (version 0) ; seconde moitie generee, remise, calculee (version 1).

### 2.3 Heures productives (20261210110000)

- `heures_productives_exigees(engin, date)` (SECURITY DEFINER, renvoie un booleen) : tarif propre a l'engin dans la version en vigueur a la date d'un contrat actif, limite au contrat de l'engin s'il est renseigne ; sinon tarif general unique du contrat actif de l'engin (`vehicles.contrat_id`) ; deux tarifs generaux : non exige. Un tarif par categorie ne se rattache pas a un engin (la categorie est sur la ligne de facture du loueur) : non pris en compte.
- `saisir_pointage` (saisie heritee, sans heures productives ni `pointage_engin_verifier`) restait executable par `authenticated` : contournement constate par la revue. Droit retire (`20261210130000`) ; aucun appelant (`src/`, `e2e/`, `sync_operations_autorisees`). Tests 14 et 71 ajustes (logique testee hors role ; liste des fonctions accordees).
- Controle de la fiche : ecart `heures_productives_nulles` (alerte) quand zero heure productive est saisie pour des heures moteur sur un engin facture a l'heure.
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
| `20261210100000_t1_clauses_version_periode.sql` | fonction ajoutee `decoupe_periode_versions` ; `CREATE OR REPLACE` de `calculer_clauses`, `generer_rapport_performance`, `marquer_rapport_remis`, `controler_date_avenant` |
| `20261210110000_t1_heures_productives_fp.sql` | fonction ajoutee `heures_productives_exigees` ; `CREATE OR REPLACE` de `pointage_engin_verifier`, `fiche_ecarts_pointage_engins` |
| `20261210120000_t1_colonnes_heritees_trips.sql` | `COMMENT ON COLUMN` (6) |
| `20261210130000_t1_saisir_pointage_ferme.sql` | `REVOKE EXECUTE` de `saisir_pointage` aux comptes |

Toutes additives et rejouables ; aucune migration existante modifiee ; aucune donnee ecrite.

## 4. Tests

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur |
| `bash scripts/ci-qualite.sh` | typecheck 0 (baseline 0), lint 0 erreur, 28 avertissements (baseline 28), ordre des migrations conforme |
| `npx vitest run` | 70 fichiers, 408 tests verts |
| `bash scripts/rejeu-migrations.sh --tests` | apres revue : 141 migrations sur 141, 90 fichiers pgTAP, 2879 assertions, 0 echec (97 : 17, 98 : 31) |
| e2e Playwright | `voyages`, `dispatch`, `double-authentification`, `facturation`, `fiches`, `operations-transport`, `flotte`, `contrats-finance` : 32 verts |

## 5. Decision proposee : D-193 (a consigner dans `docs/SIGTB_2.0_DECISIONS.md`)

**D-193. Restes du lot T1 : version appliquee dans le dossier financier, clauses par periode, heures productives exigees, colonnes heritees.**

1. Le dossier financier d'une facture affiche les versions du contrat portees par ses lignes ; la version a la date d'emission n'est qu'un repli nomme comme tel.
2. Un rapport de performance ne couvre qu'une version du contrat : sa generation et sa remise sont refusees a cheval sur un avenant (ou avant la premiere version), avec les periodes a generer ; un avenant ne prend pas effet a l'interieur d'un rapport remis. Une clause chiffree se calcule a la version de son rapport ; aucune ventilation supposee d'une mesure d'engagement.
3. Les heures productives sont exigees sur la FP, a la saisie et a la validation, quand le tarif applicable a l'engin a la date de la fiche est a l'heure (tarif de l'engin, sinon tarif general unique du contrat de l'engin). Un tarif par categorie ne declenche pas l'exigence ; le controle du loueur rend alors la ligne « a completer ».
4. Les colonnes de poids de `trips` sont heritees : aucun lecteur nouveau ; leur retrait suppose de retirer les bases « charge » et « accepte » de la reconciliation (decision du proprietaire, non prise ici).

5. La saisie heritee `saisir_pointage` n'est plus executable par les comptes.

Option par defaut retenue sans reponse : les cinq points ci-dessus. Consequence : le mois d'un avenant (ou d'entree en vigueur) donne deux rapports de performance, ou un rapport commencant a la date d'effet.

## 6. Non fait et pourquoi

- `SaisiesFiche.tsx` (page `SaisiePointagePage`) n'appelle pas `erreursPointage` avec l'exigence : la page n'est plus montee (aucun appelant depuis D-171) ; non modifiee.
- Controle du loueur : une ligne a zero heure productive n'y est pas signalee (signal porte par le controle de la fiche, `heures_productives_nulles`) ; `controler_facture_fournisseur` non repris.
- Validation d'une FP de l'ancienne saisie (pointage ecrit avant la validation) : la regle s'applique a la saisie ; un pointage saisi avant l'entree d'un tarif horaire n'est pas re-verifie a la validation (`controler_fiche`, fonction longue non reprise). Le controle du loueur le rend « a completer ». Production sans donnee reelle (D-076).
- Scenario 97 : voyages poses en fixture (creation et avancement couverts par les tests 09 et 61) ; controle Neemba sur heures productives couvert par le test 95, pas rejoue dans 97.
- Lecteurs serveur des colonnes heritees hors facturation (indicateurs, rapports) : non realignes.
- T1-07, T1-12, T1-16 : hors perimetre de cette branche.

## 7. A faire relire (argent)

- Rapports de performance et clauses : refus a cheval sur un avenant a la generation, a la remise, au calcul ; garde sur la date d'effet d'un avenant (tests 48, 18, 60 verts).
- `dossier_financier` : montants par version = somme des lignes ; correctif de jointure de la clause.
- `heures_productives_exigees` : regle de priorite des tarifs, identique a `controler_facture_fournisseur` sauf la categorie.

## 8. Retour arriere

`GRANT EXECUTE ON FUNCTION public.saisir_pointage(...) TO authenticated` ; reappliquer les definitions precedentes : `dossier_financier` (20261128130000), `calculer_clauses`, `generer_rapport_performance`, `marquer_rapport_remis` (20261121120000), `controler_date_avenant` (20261121170000), `pointage_engin_verifier` et `fiche_ecarts_pointage_engins` (20261206100000) ; `COMMENT ON COLUMN ... IS NULL` ; revert du commit d'interface. La fonction `heures_productives_exigees` peut rester sans appelant.
