# Rapports periodiques (branche `transfo/rapports-periodiques`, lot D-253)

Redige le 2026-11-24 (`date -u`), depuis `origin/main` = `66e34d6`, puis fusion de `origin/main` (merge). Fusion et deploiement : non faits (hors mandat).
Registres partages (`docs/SIGTB_2.0_DECISIONS.md`, plan maitre, matrice, CLAUDE.md) non modifies : la decision proposee D-253 (section 6) est a y reporter a la fusion.

Mandat global du 2026-11-24, parties 6 (documents, impressions) et 10 (rapports journaliers, hebdomadaires, mensuels et periodiques alimentes par les modules). Jalons : J1 (recette) et J2 (couts), au service de J3 (pilotage).

## 1. Cartographie de l'existant (avant le lot)

| Rapport ou document | Ecran | Source serveur | Etat constate |
|---|---|---|---|
| Rapport journalier (indicateurs d'exploitation) | Rapports > Rapports | `rapport_journalier` = `indicateurs_exploitation` (D-058, reprise D-155) | Fonctionne ; sans temps de cycle ni tonnage retenu dans les lignes (tonnage provisoire / retenu dans un panneau separe, D-149) |
| Rapport de shift (poste) | Rapports > Rapports | `rapport_shift` (D-048, D-058) | Fonctionne, figeable apres cloture du poste |
| Rapport mensuel + jour par jour | Rapports > Rapports | `rapport_mensuel`, `rapport_mensuel_par_jour` | Fonctionne ; production seulement (ni facturation, ni couts, ni Neemba) |
| Rapport loueur, rapport client, tickets non rapproches, disponibilite, cout par engin | Rapports > Rapports | `rapport_loueur`, `rapport_client`, `rapport_tickets_non_rapproches`, `rapport_disponibilite`, `rapport_couts_engin` | Fonctionnent (D-058, T5) |
| Rapports figes numerotes (RAP-AAAA-NNNNN) | Rapports > Rapports | `figer_rapport` (SECURITY DEFINER), `rapports_figes` append-only | Fonctionne pour journalier, shift, mensuel, loueur, client |
| Rapport journalier de production officiel (RAPPORT-JOUR) | Rapports > Rapport journalier | `generer_document_periode`, `rapport_journalier_donnees` (D-175) | Fonctionne (document numerote, circuit visa + DG) |
| Etat mensuel de production (ETAT-MENS-PROD) | Rapports > Etat mensuel de production | `apercu_etat_mensuel_production`, `generer_etat_mensuel_production` (D-146) | Fonctionne |
| Etat contradictoire Neemba (ETAT-NEEMBA) | Immobilisations | `generer_document_periode`, `etat_neemba_donnees` (D-175) | Fonctionne |
| Tableau de bord par role (J1, J2) | Tableau de bord | `tableau_de_bord_indicateurs` (D-223) | Fonctionne (hors perimetre de ce lot, autre agent) |
| Rapports par axe des voyages | Voyages | `rapport_voyages` | Fonctionne |
| Rapport de performance contractuel | Contrats | `rapports_performance` (D-031) | Fonctionne |
| Exports CSV et impression | Tous les ecrans ci-dessus | `lib/exports.ts` (`exportToCSV`, `exportToPDF`, `imprimerTableau`) | Fonctionne ; impression sans format A4 declare |
| Rapport hebdomadaire | aucun | aucun | **Absent** |
| Rapport mensuel de direction (J1 + J2) | aucun | morceaux disperses (rapports, tableau de bord) | **Absent** |
| Rapport sur periode libre (exploitation) | aucun (seuls loueur, client, tickets, dispo, couts acceptent une periode) | `indicateurs_exploitation` accepte une periode mais n'etait expose que par jour et par mois | **Partiel** |
| Liste des rapports a produire, genere / a generer | aucun | aucun | **Absent** |
| Ecarts carburant du registre (livraison / reception, inventaires) dans un rapport | aucun (ecrans Carburant seulement) | tables du registre (D-041) | **Absent des rapports** |

## 2. Livre

| Attendu | Etat | Preuve |
|---|---|---|
| Rapport journalier d'exploitation : rotations, tonnage provisoire et retenu, cycle, ecarts CBG, incidents, immobilisations, carburant | TESTE | `rapport_periodique(jour, jour, site, 'exploitation')` ; ecran Rapports > Rapport journalier ; pgTAP 290 ; e2e `rapports.spec.ts` |
| Rapport de poste | deja present, conserve | `rapport_shift`, figeable ; suivi « a figer » dans Rapports a produire |
| Rapport hebdomadaire (semaine ISO, lundi a dimanche) | TESTE | type `hebdomadaire`, `bornesSemaine` (vitest), e2e |
| Rapport mensuel de direction (J1 + J2) | TESTE | `rapport_periodique(mois, 'direction')` : production, retenu / provisoire, cycle, registre carburant, facturation CBG, encaissements, creances, Neemba, cout par tonne ; pgTAP 290, e2e |
| Rapport sur periode libre (exploitation ou direction, un an au plus) | TESTE | type `periode` + choix « Contenu » ; refus serveur au-dela d'un an (pgTAP) |
| Periode, site, sources, heure de calcul affiches ; sections vides honnetes | TESTE | colonne source par ligne, `Provenance` ; impression : periode, perimetre, source, heure de calcul et d'impression en tete ; periode vide 2001 (pgTAP) |
| Impression A4 et export CSV | TESTE | `imprimerTableau` (mentions) + `@page{size:A4}` dans `documentImpression` ; e2e verifie periode et A4 dans le document imprime |
| Document officiel numerote par le moteur existant | conserve, relie | RAPPORT-JOUR, ETAT-MENS-PROD, ETAT-NEEMBA restent generes par leurs onglets ; l'ecran cite le document officiel du rapport choisi ; aucun nouveau modele |
| Planification legere : rapports a produire par periode, genere / a generer | TESTE | `rapports_a_produire` ; onglet Rapports > Rapports a produire (`PlanRapports.tsx`), synthese par etat, lien vers le document, export CSV ; pgTAP 290, vitest, e2e |
| Neemba reserve aux comptes sans site | TESTE | section Neemba : une ligne « Reservee aux comptes sans site » pour un lecteur de site, « non rattachées à un site » pour un profil global filtré sur un site (règle de tableau_de_bord_indicateurs reprise de 20261225091000), jamais une valeur partielle ; ETAT-NEEMBA « reserve » dans le plan (pgTAP) |

Aucun etat « Deploye », « Utilisable » ni « Valide ».

## 3. Regles de calcul (source par ligne)

`rapport_periodique(debut, fin, site, portee)`, SECURITY INVOKER, `search_path = ''`, lecture seule :

| Rangs | Section | Source |
|---|---|---|
| 10 a 100+ | Production, Voyages, Tonnages, Tickets CBG, Carburant (pleins), Incidents, Immobilisations, Engins, Postes, Couts directs | `indicateurs_exploitation` inchange (D-058, D-155) |
| 14, 15, 16 | Production : tonnes provisoires, tonnes retenues, part retenue | `tableau_de_bord_indicateurs` (`v_tonnage_voyages`, D-149, D-192) ; disjoints, jamais additionnes |
| 26 | Voyages : temps de cycle moyen | `indicateurs_cycles` via le tableau de bord (D-162) |
| 43 | Tickets CBG : ecarts du releve non decides | `ecarts_releve_cbg` via le tableau de bord |
| 53 a 57 (direction) | Carburant : livraisons CBG, volume accepte a la reception (manquants = livraisons sans reception), ecart livre - accepte, distribution validee (hors annulees ; manquants = a valider), ecarts d'inventaire valides (mesure - theorique ; manquants = inventaires a valider) | `livraisons_carburant_cbg`, `receptions_carburant`, `mouvements_carburant`, `inventaires_carburant` (D-041) ; site de la livraison ou du stockage |
| 201+ (direction) | Facturation CBG : emises, nettes apres avoirs, encaissements, factures en retard, creances (instantane) | `tableau_de_bord_indicateurs` ; par devise |
| 301+ (direction) | Neemba : factures a controler, ecart des factures controlees | idem ; **profils globaux sans filtre de site seulement** (`site_permis(NULL)`, `p_site` NULL) ; camions communs à tous les sites |
| 401+ (direction) | Cout par tonne | `ratios_couts_engin` via le tableau de bord (D-197) ; par devise |

Regles communes : valeur absente = NULL avec motif (« Sans donnees », « Non visible avec vos droits de lecture », motif du tableau de bord) ; aucune somme entre devises ; periode d'un an au plus ; site hors perimetre refuse (42501) ; portee inconnue refusee (22023).

`rapports_a_produire(debut, fin, site)`, SECURITY INVOKER, lecture seule, sans envoi :

| Famille | Attendu | Etats |
|---|---|---|
| poste | un rapport fige par poste | genere (numero RAP-), a_generer (poste clos ou valide non fige), en_cours (poste ouvert) |
| journalier | RAPPORT-JOUR par site et par jour | genere (reference et statut du document), a_generer (rotation ACCEPTED/CLOSED ou pointage de fiche validee, comme le refus de `generer_document_periode`), sans_donnees, en_cours (jour courant), a_venir |
| mensuel | ETAT-MENS-PROD par site et mois civil | genere, a_generer, sans_donnees, en_cours (mois non echu), a_venir |
| neemba | ETAT-NEEMBA par mois, tous sites | genere, a_generer, en_cours, a_venir, reserve (profil de site, ou filtre de site) |

Droits : `reports` (postes, RAPPORT-JOUR), `trips` (ETAT-MENS-PROD, donnees du jour), `maintenance` (ETAT-NEEMBA) ; sans droit : non_visible, jamais « a generer ».

## 4. Fichiers

- `supabase/migrations/20261227090000_rapports_periodiques.sql` (nouvelle, additive, idempotente ; deux fonctions)
- `supabase/tests/database/290_rapports_periodiques.test.sql` (31 assertions)
- `src/lib/rapports.ts` (+ tests) : types hebdomadaire, direction, periode ; `bornesSemaine`, `semaineDe`, `periodeRapport`, `dureeJours`
- `src/lib/exports.ts` : `@page{size:A4}` dans le document imprimable
- `src/components/Reports/ReportsView.tsx` : nouveaux types, impression avec mentions, renvoi au document officiel
- `src/components/Reports/PlanRapports.tsx`, `rapportsAProduire.ts` (+ test) : rapports a produire
- `src/routes/RouteurApp.tsx` : un onglet ajoute aux Rapports
- `e2e/rapports.spec.ts` : journalier sur `rapport_periodique`, direction, hebdomadaire, rapports a produire

Non modifies (consigne) : `src/components/ui/`, shell, tableaux de bord, `android/`, `figer_rapport` et les fonctions de rapport existantes.

## 5. Controles

Executes le 2026-11-24 apres fusion de `origin/main` (`a79feb4`, ergonomie web D-252 et tableaux de bord metiers inclus) :

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur (baseline 0) |
| `bash scripts/ci-qualite.sh` | vert : 0 erreur lint, 9 avertissements (baseline 9, aucun ajoute), ordre des migrations conforme (maximum de main 20261226100000), 0 ecriture directe |
| `npx vitest run` | 99 fichiers, 711 tests verts (2 todo) ; dont 7 nouveaux (`rapports.test.ts`, `rapportsAProduire.test.ts`) |
| E2E (`E2E_PORT=5495 E2E_OUT_DIR=dist-e2e-rapports`) | 228 verts, 18 ignores (preexistants), 0 echec ; `rapports.spec.ts` : 7 tests dont 2 nouveaux |
| `bash scripts/rejeu-migrations.sh --tests` (seul, aucun autre conteneur de rejeu) | 171 migrations rejouees, 0 echec ; 118 fichiers pgTAP, 3694 assertions vertes, dont 290 : 32 |

Migration : `20261227090000_rapports_periodiques.sql` (au-dessus de 20261226100000). Les messages « test-results/rejeu-migrations.txt: No such file » du journal de rejeu viennent du nettoyage de `test-results/` par Playwright lance en parallele ; ils ne portent que sur le fichier de detail, le resultat (171 / 0) est lu dans la sortie.

## 6. Decision proposee D-253 (a reporter dans les registres a la fusion)

**D-253 (proposee). Rapports periodiques sur les donnees des modules.** Les rapports journalier, hebdomadaire, mensuel de direction et sur periode libre sont calcules par une seule fonction serveur, `rapport_periodique(debut, fin, site, portee)`, SECURITY INVOKER, qui reprend sans les recopier `indicateurs_exploitation` (D-058) et les indicateurs J1/J2 de `tableau_de_bord_indicateurs` (D-223), et ajoute le registre carburant (livraisons, receptions, distribution validee, ecarts d'inventaire valides) ; portee « exploitation » ou « direction » ; chaque ligne porte sa source, une valeur absente reste NULL avec son motif, aucune somme entre devises, un an au plus, site hors perimetre refuse. La section Neemba n'est servie qu'aux profils sans site et sans filtre de site (camions communs à tous les sites) ; un profil de site lit « Reservee aux comptes sans site », un profil global filtré lit « non rattachées à un site ». Le rapport journalier de l'ecran passe sur cette fonction (lignes D-058 inchangees, plus tonnage provisoire et retenu, cycle, ecarts CBG) ; le rapport fige journalier conserve les seules lignes D-058 (`figer_rapport` non modifie). Les documents officiels restent RAPPORT-JOUR, ETAT-MENS-PROD et ETAT-NEEMBA (moteur D-137) ; aucun nouveau modele. `rapports_a_produire(debut, fin, site)` liste les rapports attendus (postes figes, RAPPORT-JOUR, ETAT-MENS-PROD, ETAT-NEEMBA) et leur etat, sans envoi ni generation automatique. Impression A4 avec periode, perimetre, source et heure de calcul. Retour arriere : revert de la PR et `DROP FUNCTION public.rapport_periodique(date, date, uuid, text), public.rapports_a_produire(date, date, uuid)`.

Options laissees au proprietaire (defaut applique en l'absence de reponse) :
1. Figer les nouveaux rapports (hebdomadaire, direction, periode) et les complements du journalier : (a, defaut) non, consultation, export et impression seulement ; (b) etendre `figer_rapport` et la contrainte de `rapports_figes` (SECURITY DEFINER : revue independante requise).
2. Document officiel du rapport mensuel de direction : (a, defaut) aucun, l'ETAT-MENS-PROD reste le document signe du mois ; (b) nouveau modele dans le moteur, avec son circuit.
3. Rapport hebdomadaire dans « Rapports a produire » : (a, defaut) non, il n'a ni document ni figement ; (b) l'ajouter apres l'option 1 (b).

## 7. Limites connues

- Le rapport journalier fige ne contient pas les complements (option 1).
- Les ecarts carburant sont ceux du registre des cuves ; les pleins saisis hors registre restent la ligne 50 (`fuel_transactions`), sans rapprochement automatique entre les deux.
- `rapports_a_produire` ne sait pas si un etat Neemba aurait des donnees (le serveur le refuse a la generation) : « a generer » avec ce motif.
- Pas de revue independante (D-085) ; la migration ne touche ni RLS, ni SECURITY DEFINER, ni ecriture.
