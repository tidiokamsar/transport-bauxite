# Lot T5 : couts, disponibilite, pilotage (branche `transfo/t5-couts-pilotage`)

Redige le 2026-11-23 (`date -u`), depuis `origin/main` = `1729099`. Fusion et deploiement : non faits (hors mandat de cette branche).
Fichiers partages (EXECUTION_STATE, EXECUTION_LOG, DECISIONS, `docs/SIGTB_2.0_DECISIONS.md`, CLAUDE.md) non modifies : la decision proposee D-197 (section 6) est a y reporter a la fusion.

Numerotation : le plan du lot (`lots/T5_COUTS_PILOTAGE.md`) proposait les migrations `20261214*` et les tests 114 a 119 ; le mandat de cette branche fixe `20261213090000` a `20261213235959` et les tests 120 a 129. Le mandat prevaut.

## 1. Perimetre et etat

Premiere PR coherente : points (1), (2), (3) du mandat ; point (4) analyse et documente sans code ; points (5) et (6) non faits (section 5).

| Point du mandat | Tickets du plan | Etat | Preuve |
|---|---|---|---|
| (1) Causes d'arret classees, DM et DO distinctes, MTBF et MTTR sur heures de marche | T5-01, T5-02 | TESTE | migration `20261213090000`, pgTAP 120 (25 assertions), vitest `disponibilite.test.ts`, e2e `analyses.spec.ts` |
| (2) Cout par engin, nature (reel, contractuel, estime, budgete), ratios par km, heure productive, rotation, tonne | T5-05, T5-07 (partie engin) | TESTE | migration `20261213100000`, pgTAP 121 (28 assertions), e2e `analyses.spec.ts` |
| (3) Rapports : tickets non rapproches, disponibilite, cout par engin | T5-03, T5-09 (2 sur 3) | TESTE | migration `20261213110000`, pgTAP 122 (13 assertions), vitest `rapports.test.ts`, e2e `rapports.spec.ts` |
| (4) Un modele officiel de rapport de production | T5-15 | DOCUMENTE, non code | section 4 |
| (5) File d'alertes unique | T5-12 | NON FAIT | section 5 |
| (6) Points d'entree de pilotage regroupes | T5-11 | NON FAIT | section 5 |

Aucun etat « Utilisable » ni « Valide » : production sans donnees reelles (D-076, D-190) ; le classement des causes et les donnees de cout restent a fournir (section 7).

## 2. Changements

### 2.1 Disponibilite (20261213090000) : correction de R-05 du doc 12

- `classes_causes_arret` : classement technique / non technique par cause d'immobilisation (valeurs de `immobilisations.cause` inchangees), versionne, immuable (declencheur), lecture `maintenance` ou `reports`. **Aucune valeur inseree** : le doc 12 (K-30) cite « panne, attente de piece, accident » comme causes techniques, mais le plan du lot exige un parametrage ; l'administrateur classe par `definir_classe_cause_arret(cause, classe, motif)` (SECURITY DEFINER, `is_admin()`, motif obligatoire, verrou par cause, classe identique refusee). Vue `v_classes_causes_arret` = version en vigueur.
- `disponibilite_engins(debut, fin, site)` (SECURITY INVOKER, RLS et `site_permis` du lecteur), par engin :
  - heures requises = union (`range_agg`) des intervalles des postes du site de l'engin (`postes` + horaires `work_shifts`, poste de nuit gere), bornee a l'heure actuelle ;
  - arrets = immobilisations non annulees **intersectees avec ces heures** (une panne de nuit hors poste ne compte pas), par classe et par imputation ;
  - DM = 1 - arrets techniques / requises ; DO = 1 - arrets toutes causes / requises ; indisponibilite imputable au loueur (K-32) ;
  - heures de marche = pointages des fiches `validee` ou `archivee` ; utilisation = marche / (requises - arrets) ;
  - MTBF = heures de marche / pannes (cause `panne` seulement : une attente de piece prolonge une panne, une maintenance planifiee n'est pas une defaillance) commencees dans la periode ; MTTR = duree moyenne de ces pannes cloturees ;
  - lecteur sans droit sur les immobilisations (`maintenance`, administrateur) : arrets, DM, DO, utilisation, MTBF et MTTR NULL, fiabilite `sans_donnees`, raison « immobilisations non lisibles avec vos droits » (revue de la PR #192 : sinon DM = DO = 100 % a tort) ;
  - cause non classee : exclue de la DM, comptee (`arrets_non_classes`, `causes_non_classees`), fiabilite `partielle` ;
  - chaque ligne porte periode, source, fiabilite (`mesure`, `partielle`, `sans_donnees`), raison et heure de calcul ; engin sans site, periode sans poste ou postes non lisibles : DM et DO NULL avec la raison, jamais 100 %.
- `fiabilite_engins` conservee (lue par `realise_engagements`, `suivi_contrats`, `rapport_client`) ; commentaire SQL : ne mesure ni DM ni DO. Les ecrans de la flotte ne la lisent plus.
- Ecran `Analyses de la flotte > Fiabilite des engins` : DM, DO, MTBF, MTTR, synthese par categorie (taux recalcules sur les sommes d'heures), detail par engin avec raison et fiabilite, panneau « Classement des causes d'arret » (lecture pour tous, classement par l'administrateur). `Sante de la flotte` affiche la DO sur 30 jours.

### 2.2 Cout par engin (20261213100000)

`couts_engin(debut, fin, site)` : une ligne par engin, poste, nature et devise ; statut `mesure`, `sans_objet` ou `non_calculable` avec raison ; base HT ou TTC. Aucune cle de repartition, aucune devise ni methode supposee :

| Poste | Regle | Resultat aujourd'hui |
|---|---|---|
| Location (reel, contractuel) | lignes portant l'engin des factures du loueur controlees (`controlee`, `notifiee`, `regularisee`, `conforme`) dont la periode est **incluse** dans la periode demandee ; reel = `montant_facture` (HT), contractuel = `montant_attendu` | Mesure si la facture existe ; facture a cheval (aucun prorata decide), non controlee, facture portant une regularisation (avoir, deduction, remboursement non ventiles par engin : reel non calculable, contractuel conserve), engin loue sans facture, propriete inconnue ou sous-traitant : non calculable. Ligne sans engin : listee « non imputee », jamais repartie |
| Carburant | litres des distributions validees non annulees | Non calculable des qu'un litre est distribue : methode de valorisation et devise non decidees (doc 15 section 7) |
| Pneus | montages couvrant la periode | Non calculable si montage : repartition d'un cout de pneu entre ses montages non decidee, devise non portee |
| Maintenance KOGON | sorties de stock vers l'engin ou ses OT, OT chiffres | Non calculable s'il y en a : devise du registre et des OT non consignee (doc 15 section 7). La vue `v_valorisation_stock` affiche GNF par convention (`20261121130000`) ; cette convention n'est pas reprise pour un cout tant que la devise n'est pas decidee |
| Autres factures fournisseur | lignes portant l'engin des factures d'un contrat de nature autre que location ; memes regles que la location | Poste distinct : jamais ignorees (engin de KOGON) ni additionnees a la location (revue PR #192) |
| Couts directs | `costs` enregistres de l'engin, par devise, TTC ; un cout reprenant une facture du loueur est exclu (deja compte par ses lignes), un cout reprenant un bon de commande compte (le bon n'est impute a aucun engin ailleurs, D-082) | Mesure ; sans devise : non calculable |
| Budget (budgete) | aucun budget par engin | Non calculable (doc 15 P2) |
| Estime | jamais produit | - |

Une source non lisible avec les droits du lecteur est dite non lisible (non calculable), jamais 0. « Sans objet » (aucun mouvement, 0) n'est rendu qu'a un lecteur au perimetre global : pour un lecteur limite a son site, les mouvements d'une cuve, d'un depot ou d'un site non permis sont invisibles, le poste est non calculable avec la raison. Location d'un engin de KOGON : sans objet seulement s'il n'a aucune ligne de location.

`ratios_couts_engin(debut, fin, site)` : par engin et devise, total reel NULL si un poste est non calculable (postes listes) ou si HT et TTC se melent ; km valides en charge (`v_distances_voyage`), heures productives des fiches validees, rotations terminees (ACCEPTED, CLOSED), tonnes retenues (`v_tonnage_voyages`) ; chaque ratio publie seulement si numerateur et denominateur sont mesures (un voyage sans km valide, un pointage sans heures productives, un voyage au tonnage provisoire suffisent a ne pas publier), sinon NULL avec la raison.

Ecran `Cout par engin` (ancien « Cout direct par tonne », meme adresse `#/tco-analysis`) : il additionnait des devises differentes, les prix saisis des pleins et des OT sans devise, rapportes au tonnage livre (C3 du doc 07). Remplace par les deux fonctions : postes par engin (puce mesure / sans objet / non calculable et raison), location contractuelle, total et ratios, lignes non imputees. Libelle du menu modifie.

### 2.3 Rapports (20261213110000)

Format commun des rapports standard (D-058), donc export CSV et impression de l'ecran Rapports sans code nouveau :

- `rapport_tickets_non_rapproches` (P0) : voyages livres sans ticket CBG (filtre site depart ou arrivee, plus ancien et anciennete), ecarts du releve CBG non decides par nature et en litige (releves annules exclus, concordants exclus), voyages sans tare ;
- `rapport_disponibilite` (P1) : synthese (DM, DO, loueur, MTBF, MTTR sur les sommes) et detail par engin avec raison ;
- `rapport_couts_engin` (P1) : postes, total et ratios par engin et devise, section « Non impute a un engin ».

Section non lisible : « Non visible avec vos droits de lecture », jamais 0. Ces trois rapports ne se figent pas : `rapports_figes.type` est contraint aux cinq types existants ; le bouton « Figer » est masque pour eux (etendre la contrainte = migration a decider).

Le rapport « qualite des donnees » (T5-09, P2) n'est pas fait.

## 3. Migrations et tests

| Fichier | Nature |
|---|---|
| `20261213090000_t5_disponibilite_engins.sql` | table `classes_causes_arret` (RLS, immuable), vue, `definir_classe_cause_arret` (SECURITY DEFINER), `heures_intervalles`, `disponibilite_engins` ; commentaire sur `fiabilite_engins` |
| `20261213100000_t5_couts_engin.sql` | `couts_engin`, `ratios_couts_engin` (SECURITY INVOKER) |
| `20261213110000_t5_rapports_manquants.sql` | `rapport_tickets_non_rapproches`, `rapport_disponibilite`, `rapport_couts_engin` (SECURITY INVOKER) |

Toutes additives et rejouables ; aucune migration existante modifiee ; aucune donnee ecrite ; aucune fonction existante redefinie.

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur |
| `bash scripts/ci-qualite.sh` | typecheck 0 (baseline 0), lint 0 erreur, 15 avertissements (baseline 15), ordre des migrations conforme |
| `npx vitest run` | 72 fichiers, 428 tests verts (2 a faire, preexistants) |
| `bash scripts/rejeu-migrations.sh --tests` | 144 migrations sur 144 ; 93 fichiers pgTAP verts (120 : 25, 121 : 28, 122 : 13) ; test 91 (securite globale) vert apres revocation de `classes_causes_arret_immuable` a PUBLIC |
| e2e Playwright `analyses.spec.ts`, `rapports.spec.ts` | 10 verts (dont 3 nouveaux) |

## 4. Modele officiel de rapport de production (point 4, documente)

Etat en base (rejeu du 2026-11-23) :

| Modele | Versions actives | Periodicite | Point d'entree a l'ecran | Impose par |
|---|---|---|---|---|
| `RAPPORT-JOUR` | v2 (v1 inactive) | jour, site obligatoire | Rapports > Rapport journalier | D-144 (catalogue valide par le proprietaire : « rapport journalier de production »), D-175 |
| `ETAT-MENS-PROD` | v1 | mois civil, site | Rapports > Etat mensuel | D-144 (« etat mensuel de production »), D-146 |
| `RAPPORT-PROD` | **v1 et v2 toutes deux actives** | periode libre | **aucun** (seuls `generer_document_periode` et le test 78 l'appellent) | D-137 (choix de l'agent, consolidation D-123), cachet DG D-155 |
| `ETAT-PROD-MOIS` | aucune | mois | aucun | inactif depuis D-146 |

Constats : les deux modeles imposes par le proprietaire (D-144) sont les seuls produits depuis l'interface, un par periodicite ; aucun n'est desactive. `RAPPORT-PROD` n'est impose par aucune decision du proprietaire, mais il porte le scenario generique du circuit documentaire du test 78 (generation, cachet physique et electronique, retour, controle, archivage) et figure dans les types du cachet de la Direction generale (D-155). Le desactiver ici obligerait a reecrire ce scenario sur `ETAT-MENS-PROD` : non fait dans cette PR pour ne pas casser le test 78 (critere d'acceptation du ticket T5-15). Proposition en D-197 (point 4).

## 5. Non fait et pourquoi

| Point | Raison | Ce qui reste |
|---|---|---|
| (5) File d'alertes unique | Volume ; lecteurs `alerts` partages avec le lot T3 (validations) | Ecrivains SQL de `alerts` recenses au rejeu : `actualiser_alertes`, `alerter_voyages_engin_immobilise` ; lecteurs : `Layout/TopBar.tsx`, `Dashboard/DashboardView.tsx`, `Pneus/socle.ts`. A faire : `CREATE OR REPLACE` de ces deux fonctions vers `dossier_inserer`, declencheur qui convertit (ou refuse) toute insertion dans `alerts`, rejeu des alertes ouvertes en dossiers, bascule des trois lecteurs ; table conservee, aucune suppression |
| (6) Pilotage regroupe | Volume ; touche `Notifications/MesValidationsView.tsx` et `Decisions/CentreDecisionsView.tsx` (perimetre T3) | Centre a vues Direction, Operations, Dispatch ; redirections des huit anciennes adresses ; depend de T4-15 et T4-08 |
| Rapport qualite des donnees (T5-09) | Priorite P2 | Fonction sur `dossiers_controle`, `v_fiches_ecarts_courants`, fiches non validees |
| Imputation a la rotation (T5-06), rentabilite par contrat (T5-08) | Hors mandat de la branche ; dependent de decisions (cle du carburant par km = HYPOTHESE du doc 15) | - |
| Valorisation du carburant (T5-04) | Methode et devise non decidees : aucune methode codee (plan du lot, section 3) | Decision du proprietaire, puis parametrage et calcul |
| Saisie du classement dans `/admin/referentiels` | Ecran des referentiels en cours de modification par le lot T2 | Classement place dans l'ecran de disponibilite, lecture pour tous, ecriture administrateur |

## 6. Decision proposee : D-197 (a consigner dans `docs/SIGTB_2.0_DECISIONS.md`)

**D-197. Lot T5, premiere partie : disponibilite sur les heures des postes, cout par engin sans estimation, rapports manquants.**

1. La disponibilite d'un engin se mesure sur les heures requises des postes du site de l'engin, jamais sur les heures calendaires. DM = arrets de cause technique ; DO = toutes causes ; MTBF sur heures de marche pointees validees ; MTTR = duree moyenne des arrets techniques clos. Le classement technique / non technique de chaque cause est un referentiel versionne, sans valeur par defaut, fixe par l'administrateur apres avis de la maintenance et de Neemba ; une cause non classee est exclue de la DM et comptee. `fiabilite_engins` reste la mesure contractuelle heritee jusqu'a la revue des definitions d'engagement (K-71).
2. Le cout par engin se compose par poste, nature (reel, contractuel, estime, budgete) et devise. Aucune repartition au prorata, aucune devise, aucune methode de valorisation n'est supposee : le poste est non calculable avec sa raison. Un total n'est publie que si aucun poste n'est inconnu et si les bases HT et TTC ne se melent pas. Un ratio n'est publie que si numerateur et denominateur sont mesures (km valides, heures productives saisies, tonnage retenu).
3. Rapports ajoutes : tickets non rapproches, disponibilite, cout par engin, au format commun D-058 ; non figeables tant que `rapports_figes.type` n'est pas etendu.
4. Rapport de production : `RAPPORT-JOUR` (jour) et `ETAT-MENS-PROD` (mois) sont les modeles officiels (D-144). `RAPPORT-PROD` (periode libre, aucun point d'entree) est propose a la desactivation, sans suppression, quand le scenario generique du test 78 aura ete porte sur `ETAT-MENS-PROD` ; ses deux versions actives sont une anomalie a lever au meme lot.

Options pour le point 4 (recommandation en premier) : (a) desactiver `RAPPORT-PROD` au lot suivant apres portage du test 78 ; (b) le garder comme rapport de periode libre et lui donner un point d'entree ; (c) ne rien changer.

## 7. Ce que le proprietaire doit fournir

| Donnee | Ecran | Debloque |
|---|---|---|
| Classement technique / non technique des six causes d'arret (avis maintenance et Neemba) | Analyses de la flotte > Fiabilite des engins > Classement des causes d'arret (administrateur) | DM (sinon tous les arrets sont « non classes ») |
| Site de chaque engin et postes ouverts chaque jour | Flotte > fiche engin ; Postes de travail | Heures requises, DM, DO |
| Propriete de chaque engin (KOGON, loue, sous-traitant) | Flotte > fiche engin | Poste location |
| Factures du loueur saisies et controlees, une ligne par engin, periode mensuelle | Contrats > factures du loueur | Location reelle et contractuelle |
| Methode de valorisation du carburant distribue et devise des livraisons | Decision a consigner | Poste carburant |
| Regle d'imputation d'un cout de pneu a ses montages et devise des couts pneus | Decision a consigner | Poste pneus |
| Devise du registre de stock et des ordres de travail | Decision a consigner | Poste maintenance |
| Base de gestion des couts saisis (HT ou TTC) | Decision a consigner | Total quand location (HT) et couts saisis (TTC) coexistent |
| Heures productives sur les FP des engins factures a l'heure, km valides des voyages | Fiches FP ; releves kilometriques | Ratios par heure productive et par km |

## 8. Points a faire relire (revue independante, bloc 1 section 7)

- Argent : `couts_engin` et `ratios_couts_engin` (inclusion des factures, exclusion des pieces reprises, refus du melange HT / TTC, publication des ratios).
- Securite : `definir_classe_cause_arret` (SECURITY DEFINER, `search_path ''`, `is_admin()`) ; toutes les autres fonctions sont SECURITY INVOKER (RLS du lecteur) ; table `classes_causes_arret` sans droit d'ecriture pour `authenticated`.
- Regle des heures requises (tous les postes du site de l'engin) a valider avec la maintenance et Neemba (T5-02) ; l'equipe du poste (`postes_equipe`) n'est pas utilisee.

## 9. Retour arriere

`DROP FUNCTION` de `rapport_couts_engin`, `rapport_disponibilite`, `rapport_tickets_non_rapproches`, `ratios_couts_engin`, `couts_engin`, `disponibilite_engins`, `definir_classe_cause_arret`, `heures_intervalles` ; table `classes_causes_arret` et vue conservees ; revert du code de l'interface (les ecrans relisent alors `fiabilite_engins`).

## 10. Revue independante de la PR #192 (2026-11-23) et corrections

| Constat | Gravite | Correction | Preuve |
|---|---|---|---|
| `disponibilite_engins` : lecteur des postes sans droit sur les immobilisations, aucun arret vu, DM = DO = 100 % | BLOQUANT | sans `has_module_view('maintenance')` ni `is_admin()` : arrets, DM, DO, utilisation, MTBF, MTTR NULL, fiabilite `sans_donnees`, raison ; synthese de l'ecran et du rapport : engin sans arrets lisibles exclu des taux | test 120 (assertion 24), vitest `disponibilite.test.ts` |
| `couts_engin` : factures d'un contrat de nature autre ignorees (engin de KOGON) ou additionnees a la location | A CORRIGER | poste `autres_factures` distinct ; location limitee aux contrats `location` ; sans objet seulement sans aucune ligne | test 121 (3 assertions) |
| Couts reprenant un bon de commande exclus sans etre comptes ailleurs | A CORRIGER | comptes dans les couts directs ; seule la reprise d'une facture du loueur reste exclue | test 121 (K1 : 125 GNF) |
| `v_classes_causes_arret` sans revocation a anon | MINEUR | `REVOKE ALL ... FROM anon` | migration |
| MTBF compte toutes les causes techniques | MINEUR | pannes = cause `panne` seulement (documente) | test 120 inchange (2 pannes) |
| Sources hors perimetre de site affichees « sans objet, 0 » | MINEUR | non calculable pour un lecteur non global, raison | test 121 |
| `rapport_couts_engin` : rangs pouvant se chevaucher | MINEUR | 10000 par engin, 100 par poste, ratios a 9000 | test 122 (rangs uniques) |
| Ecran « Par categorie » sans les arrets non classes | MINEUR | colonne « Arrets non classes » | e2e `analyses.spec.ts` |
