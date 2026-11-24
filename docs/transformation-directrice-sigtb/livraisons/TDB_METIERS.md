# Tableaux de bord par metier (branche `transfo/tdb-metiers`)

Redige le 2026-11-24 (`date -u`), depuis `origin/main` = `ca04a51`. Fusion et deploiement : non faits (hors mandat de cette session).
Fichiers partages (EXECUTION_STATE, EXECUTION_LOG, DECISIONS, `docs/SIGTB_2.0_DECISIONS.md`, CLAUDE.md) non modifies : la decision proposee (section 7) est a reporter a la fusion.

Demande : mandat global du proprietaire du 2026-11-24, partie 10 (tableaux de bord par profil : Dispatch, Production, Parc, Maintenance, Carburant, Pneumatiques, Stocks, Achats, HSE, Finance, Supervision ; formules, sources et regles de calcul des KPI ; alertes) et partie 9 (tableaux de bord professionnels). Etend D-223 sans le dupliquer.

Numero : le lot etait annonce D-250 ; `main` a pris D-250 entre-temps (regle de livraison du mandat, commit `4e77c26` : « les lots web prennent la suite »). Ce lot prend donc **D-251** (proposee).

## 1. Perimetre et etat

| Attendu | Etat | Preuve |
|---|---|---|
| Neuf vues metier : Dispatch, Production, Maintenance, Carburant, Pneumatiques, Stocks, Achats, HSE, Supervision (chef de poste) | TESTE | `tableauRole.ts` (catalogue), vitest `tableauMetiers.test.ts` (6 a 10 cartes par vue, ecrans existants), e2e `tableaux-de-bord-metiers.spec.ts` |
| 6 a 10 indicateurs par vue, sur tables et vues reelles cartographiees | TESTE | `tableau_de_bord_metiers` (59 indicateurs ; les dettes fournisseurs sortent une ligne par devise), pgTAP 280 (24 assertions) |
| Formule, source, periode, fiabilite, niveau de verite, heure ; comparaison a la periode precedente | TESTE | meme format que D-223 ; pied de chaque carte ; tendance pour les indicateurs de periode (e2e : « +4 mouvements (+50 %) ») |
| Alertes actionnables vers l'ecran de traitement | TESTE | 22 nouvelles regles ; une vue metier ne montre que les alertes de ses cartes (vitest, e2e) |
| Etat vide qui dit quoi saisir, avec lien | TESTE | chaque carte porte « A saisir » et l'ecran de saisie (vitest : routes du catalogue ; e2e) |
| Vue par defaut selon le role | TESTE | `maintenance_chief` -> Maintenance, `logistician` -> Stocks ; autres roles inchanges (vitest) |
| Document des formules `docs/SIGTB_KPI_FORMULES.md` (D-223 compris) | FAIT | vitest : chaque code affiche et chaque code produit par la migration y figure |

Aucun etat « Deploye », « Utilisable » ni « Valide ».

## 2. Cartographie et indicateurs

Les indicateurs deja produits par `indicateurs_pilotage` ou D-223 sont repris, pas recalcules (tonnage, rotations, cycle, sans ticket, carburant distribue, L/t, immobilisations, interventions, incidents, controles, actions, bons a approuver, reste a payer). Les nouveaux viennent d'une seule fonction serveur, `tableau_de_bord_metiers(debut, fin, site, engin)`, au format de D-223.

| Vue | Nouveaux indicateurs (sources) | Repris |
|---|---|---|
| Dispatch | voyages planifies, % affectes, annules, interrompus, suspendus (`trips`, `suspensions_voyage`) ; recommandations suivies (`decisions_dispatch`) ; attente au chargement et au dechargement (`trip_events`) | rotations, temps de cycle |
| Production | charge par voyage, tonnage par jour de production, voyages sans poids (`v_tonnage_voyages`) ; objectifs journaliers atteints (`objectifs_production`, `v_realisation_objectifs`) | tonnes retenues et provisoires, objectif, realisation, voyages livres, part retenue |
| Maintenance | DM, DO, MTBF, MTTR (`disponibilite_engins`, D-197) ; ordres ouverts, en retard, termines (`maintenance_orders`) ; preventif echu (`maintenance_schedules`) | immobilisations, interventions Neemba |
| Carburant | stock en cuves, cuves sous seuil, mouvements a valider (`v_stocks_carburant`) ; receptions (`mouvements_carburant`) ; ecart d'inventaire (`inventaires_carburant`) ; L par heure de marche (distributions validees / `pointages_engins`) | litres distribues, L/t |
| Pneumatiques | montes, en stock (`tires`) ; a surveiller (`v_pneus_a_surveiller`) ; propositions d'immobilisation ; inspections, reformes (`v_pneus_operations_effectives`) ; cout au km (`v_pneus_indicateurs`) | |
| Stocks | articles sous seuil, en rupture (`v_stock_disponibilite`) ; valeur CMP (`v_valorisation_stock`) ; reservations (`v_reservations_stock`) ; sorties (`stock_movements`) ; demandes d'approvisionnement (`demandes_approvisionnement`) | |
| Achats | bons approuves, montant engage, bons en retard de livraison (`purchase_orders`) ; consultations ouvertes ; dettes de plus de 30 jours par devise (`v_dettes_fournisseurs`) | bons a approuver, reste a payer, demandes |
| HSE | incidents graves, non clos (`incidents`) ; inspections realisees / prevues, en retard (`inspections`) ; EPI et habilitations a renouveler ; infractions (`infractions_chauffeur`) | incidents, actions en retard, controles non conformes |
| Supervision | postes echus clotures, ouverts, a valider (`postes`) ; fiches a controler, en correction, non retournees (`fiches_terrain`) ; ecarts de rotation (`ecarts_rotation`) ; anomalies de pesee (`anomalies_pesee`) | sans ticket, rotations |

Formules detaillees, unites, nature et niveau de verite : `docs/SIGTB_KPI_FORMULES.md`.

## 3. Changements

- Migration `20261226100000_tableau_de_bord_metiers.sql` (au-dessus du maximum de `main`, `20261226090000`) : `tableau_de_bord_metiers(date, date, uuid, uuid)`, `tdb_qualifier(...)` (qualification commune d'une mesure) et `tdb_dans_perimetre(uuid, uuid)` (perimetre de site d'un objet), toutes SECURITY INVOKER, `search_path` vide, EXECUTE retire a PUBLIC et anon, accorde a `authenticated`. Aucune table, aucune donnee, aucune fonction existante redefinie.
- `Dashboard/tableauRole.ts` : 9 vues, 59 cartes metier, 22 regles d'alerte, filtrage des alertes par vue metier, vue par defaut.
- `Dashboard/TableauParRole.tsx` : selecteur en deux groupes (Direction et fonctions, Metiers) ; une vue metier appelle aussi `tableau_de_bord_metiers` (periode et periode precedente) ; un echec de lecture metier rend « Indicateurs indisponibles » et « Alertes indisponibles » ; la courbe de tonnage s'affiche aussi en Production. Les vues D-223 n'appellent pas la fonction metier (e2e).
- Non modifies : `src/components/ui/`, le shell, `android/`, les rapports.

## 4. Controles

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur |
| `bash scripts/ci-qualite.sh` | 0 erreur lint, 12 avertissements (baseline 12), 0 ecriture directe ; ordre des migrations conforme apres renommage en `20261226100000` (le premier passage signalait `20261225110000` sous le nouveau maximum de `main`) |
| `npx vitest run` | 96 fichiers, 653 tests verts, 2 a faire (preexistants) ; nouveau `tableauMetiers.test.ts` : 7 tests |
| e2e `tableaux-de-bord-metiers.spec.ts` (3 nouveaux), `tableaux-de-bord-roles.spec.ts`, `tableau-de-bord.spec.ts`, `centre-pilotage.spec.ts` (`E2E_PORT=5491 E2E_OUT_DIR=dist-e2e-tdbm`) | 12 sur 12 |
| `bash scripts/rejeu-migrations.sh --tests` (seul, aucun autre conteneur `sigtb-rejeu`) | 170 migrations sur 170 ; 117 fichiers pgTAP verts, statut 0, aucune ligne `::error` ; 280 : 24 assertions ; 215 : 34 ; 216 : 12 |

### 4 bis. Rejeu

Rejeu final sur l'arbre rebase (`ca04a51` + ce lot), lance seul apres verification `docker ps` : 170 migrations, 117 fichiers pgTAP, statut 0. Un premier rejeu (avant rebase) avait un echec dans le seul test 280 : un lecteur du site A ne voyait pas l'ordre de travail du site A pose sur un camion du site B (RLS `ordre_travail_permis`, voir section 5) ; le jeu de test utilise desormais un engin du site A, et le constat est consigne.

Capture 1440 px (donnees de test de l'API simulee) : `captures-tdb/tdb-metier-stocks.png`.

## 5. Points de securite a relire (revue independante, bloc 1 section 7 : migration)

- SECURITY INVOKER partout : RLS du lecteur sur chaque table ; `tdb_dans_perimetre` relit `site_permis` (SECURITY DEFINER existante), jamais un perimetre passe par l'appelant.
- Site : celui de l'objet, jamais `vehicles.site_id` dans les nouvelles requetes (camions communs a tous les sites). Pieces sans site (plans preventifs, dettes fournisseurs, bons sans depot) : profil global sans filtre seulement (pgTAP 280).
- Argent : `achat_montant_engage` (GNF, convention du module Achats, le bon ne porte pas de devise : a confirmer), `stock_valeur` (GNF, `v_valorisation_stock`), `pneus_cout_km` (GNF/km), `achat_dettes_30j_<devise>` (par devise). Aucune somme entre devises.
- Constat hors lot (non corrige, RLS) : la lecture de `maintenance_orders` passe par `ordre_travail_permis(site_id, vehicle_id)`, qui exige aussi `vehicule_permis` : un ordre du site A sur un camion rattache au site B est invisible a un lecteur du site A. Meme cause que D-225 (rattachement du camion non fiable) ; a traiter dans un lot RLS revu. Les indicateurs Maintenance d'un lecteur de site en heritent.
- `disponibilite_engins` (D-197) borne les heures requises par le site de l'engin : DM, DO, MTBF, MTTR heritent de cette regle (deja signalee « a valider » en T5-02).

## 6. Restes

1. Supervision : aucun role « chef de poste » dans l'enum `UserRole` ; la vue est un onglet, sans defaut par role.
2. Neemba : aucun indicateur Neemba dans les vues metier ; ceux de D-223 suivent D-225 (profil global seulement).
3. Taux de frequence et de gravite HSE : non calcules (heures travaillees non saisies).
4. Couts carburant, pneus et maintenance par tonne : toujours dependants des methodes de D-197 (non decidees).
5. Centre des decisions et tableau du poste : non modifies.

## 7. Decision proposee D-251 (a reporter dans les registres a la fusion)

**D-251 (proposee). Tableaux de bord par metier.** Le tableau de bord ajoute neuf vues metier (Dispatch, Production, Maintenance, Carburant, Pneumatiques, Stocks, Achats, HSE, Supervision) aux quatre vues de D-223 ; vue par defaut : `maintenance_chief` -> Maintenance, `logistician` -> Stocks, les autres roles comme D-223. Les indicateurs deja produits par `indicateurs_pilotage` ou `tableau_de_bord_indicateurs` sont repris tels quels ; les nouveaux viennent d'une seule fonction serveur, `tableau_de_bord_metiers`, SECURITY INVOKER, au meme format (periode, source, fiabilite, niveau de verite, heure). Le site d'un indicateur est celui de l'objet (voyage, poste, fiche, cuve, depot, pneu, ordre, incident), jamais celui du camion ; une piece sans site ne compte que pour un profil global sans filtre ; population vide = « sans donnees » avec le motif, jamais 0 ; montants par devise. Une vue metier ne montre que les alertes de ses propres indicateurs. Formules : `docs/SIGTB_KPI_FORMULES.md`, tenu a jour dans toute PR qui change une formule. Retour arriere : revert de la PR et `DROP FUNCTION public.tableau_de_bord_metiers(date, date, uuid, uuid), public.tdb_qualifier(text, text, numeric, text, boolean, text), public.tdb_dans_perimetre(uuid, uuid)`.
