# 11. Catalogue des rapports

Groupe D. Etat constate sur `main` `ea79b53` (production `cb04383`) le 2026-11-22. Les rapports existants sont calcules a chaque lecture par des fonctions SECURITY INVOKER (RLS et perimetre du lecteur), format commun rang, section, indicateur, valeur, unite, manquants, source, remarque (D-058). Une valeur absente reste NULL avec sa raison ; une section hors droits affiche « Non visible avec vos droits de lecture », jamais 0. Un rapport peut etre fige (`figer_rapport`, numero RAP, `rapports_figes` append-only). Un document officiel est une photographie autorisee produite par le moteur documentaire (doc 10).

## 1. Regles de conception des rapports cibles

| Regle | Application |
|---|---|
| Sources validees seulement pour un rapport officiel | Rotations ACCEPTED ou CLOSED, fiches validees ou archivees, releves CBG non annules (D-146, D-175) |
| Trois tonnages toujours distincts | declare (releve terrain KOGON), documente (net du releve CBG rapproche), retenu (base de reconciliation, CBG fait foi D-096) |
| Aucune addition ni conversion entre devises | D-125 |
| Aucun chiffre estime | Valeur NULL et « donnees insuffisantes » (D-091, D-057) |
| Chaque rapport expose periode, sources, heure de calcul, fiabilite | CDC 8, regle 5 |
| Filtre de perimetre | site (borne par `site_permis`), periode ; shift, engin, chauffeur, contrat selon le rapport |
| Un rapport n'ecrit rien | Lecture pure ; figer ou generer un document seulement |

## 2. Rapports existants

| Rapport | Modele / fonction | Sources reelles | Filtres | Calculs | Destinataires | Periodicite | Ecran | Statut |
|---|---|---|---|---|---|---|---|---|
| Rapport journalier (lecture) | `rapport_journalier` | `trips`, `trip_events`, tickets, `fuel_transactions`, `incidents`, `immobilisations` | jour, site | voyages, tonnes, carburant, incidents, immobilisations | exploitation | quotidien | Rapports | EXISTANT ET FONCTIONNEL (test 41) |
| Rapport journalier de production (officiel) | `RAPPORT-JOUR`, `rapport_journalier_donnees` | rotations ACCEPTED/CLOSED, trois tonnages par camion, chauffeur, poste, destination ; engins pointes valides ; immobilisations ; evenements des postes clos | jour, site (obligatoire) | totaux par dimension ; refus si aucune donnee validee | chef d'exploitation, DG | quotidien | Rapports > Rapport journalier | A TESTER |
| Rapport de shift | `rapport_shift(poste)` ; PV-POSTE | `postes`, `postes_evenements`, voyages du shift | poste | bilan fige (D-048), equipe, evenements, voyages | chef de poste, exploitation | par poste | Rapports | EXISTANT ET FONCTIONNEL (test 41) |
| Rapport mensuel | `rapport_mensuel`, `rapport_mensuel_par_jour` | memes sources que le journalier | mois, site | indicateurs du mois, tableau jour x indicateur | direction, exploitation | mensuel | Rapports | EXISTANT ET FONCTIONNEL |
| Etat mensuel de production (officiel) | `ETAT-MENS-PROD`, `etat_mensuel_production_donnees` | voyages valides, releves CBG rapproches, reconciliation | mois civil, site | trois tonnages par camion, chauffeur, jour, poste, destination ; rotations sans ticket en information | chef d'exploitation, DG (cachet) | mensuel | Rapports > Etat mensuel | A TESTER ; DOUBLON avec ETAT-PROD-MOIS et RAPPORT-PROD |
| Rapport des rotations | `rapport_voyages` (20261121100000) ; `consolidation_production` | `trips`, `trip_events` | periode, site, camion, chauffeur, contrat, destination, jour, shift | provisoire, valide, livre, voyages sans poids, anti double comptage | dispatch, exploitation | a la demande | Voyages, Centre de pilotage | EXISTANT ET FONCTIONNEL |
| Cycles et files | `indicateurs_cycles`, `cycles_rotations`, `files_attente` | `trip_events`, `evenements_geographiques`, `evenements_operationnels`, tickets | periode, dimension (global, camion, chauffeur, shift, site, point de chargement, destination) | onze phases (doc 12), fiabilite = part couverte | exploitation, dispatch | a la demande | Cycles, Jumeau | EXISTANT ET FONCTIONNEL (test 85) |
| Rapport client CBG | `rapport_client` | livraisons, tonnes acceptees, tickets, `ecarts_releve_cbg`, `factures` | periode, site | tonnes livrees et acceptees, ecarts, factures emises | direction, contract manager | mensuel | Rapports | EXISTANT ET FONCTIONNEL |
| Etat des tickets CBG rapproches (officiel) | `ETAT-CBG` | `reconciliations`, `reconciliation_lignes`, `releves_cbg_lignes` | reconciliation | lignes rapprochees, ecarts | chef d'exploitation, DG (cachet) | par periode facturee | Reconciliation | EXISTANT ET FONCTIONNEL (test 78) |
| Tickets non rapproches | `v_voyages_livres_sans_ticket`, `ecarts_releve_cbg`, `v_rapprochements_pesee_courants` | trips, tickets, releves | periode, site | voyages livres sans ticket ; tickets sans rotation ; doublons | exploitation | quotidien | Pesee, Centre de pilotage | EXISTANT MAIS INCOMPLET : pas de rapport consolide unique |
| Rapport loueur Neemba | `rapport_loueur` | `pointages_engins`, `immobilisations`, `interventions_loueur`, `factures_fournisseur` | periode, site | heures pointees, immobilisations par imputation, interventions hors delai, factures controlees par devise | chef de maintenance, DG | mensuel | Rapports | EXISTANT ET FONCTIONNEL |
| Etat contradictoire Neemba (officiel) | `ETAT-NEEMBA` | engins loues, heures des fiches validees, immobilisations, interventions, factures controlees | periode, site facultatif | heures validees et non validees separees | chef de maintenance, DG ; partage Neemba | mensuel | Immobilisations | A TESTER |
| Disponibilite et fiabilite | `fiabilite_engins` | `immobilisations` | periode | MTTR, MTBF, disponibilite (calendaire, toutes causes) | maintenance, flotte | a la demande | Analyses flotte | NON CONFORME AU METIER (doc 12, section 3) |
| Situation maintenance | `situation_maintenance` | immobilisations, interventions, incidents, km, litres, tonnes, couts | periode, site | retards, L/km et L/t si denominateur, couts par devise | maintenance, direction | hebdomadaire (cible) | Centre de pilotage > chaine | EXISTANT ET FONCTIONNEL |
| Consommation carburant | `consommation_carburant` ; `v_stocks_carburant` | mouvements, distributions, km, heures, tonnes | periode, engin, site | L/km, L/h, L/t ; stocks par cuve | logisticien, direction | hebdomadaire | Carburant, Analyses | EXISTANT MAIS INCOMPLET (devise des pleins absente) |
| Pneus | `v_pneus_indicateurs`, `v_pneus_couts_synthese`, `v_pneus_a_surveiller` | pneus, montages, couts, compteurs, pointages, tickets | periode, engin | cout au km, a l'heure, a la tonne ; « donnees insuffisantes » sinon | chef de maintenance | mensuel | Pneus | EXISTANT MAIS INCOMPLET (tonnes au net du ticket) |
| Stock | `v_valorisation_stock`, `v_stock_disponibilite`, `v_reservations_stock` | registre magasin | depot, article | valorisation, disponible, reserve | logisticien, comptable | mensuel | Stocks | EXISTANT ET FONCTIONNEL |
| PV d'inventaire (officiel) | `PV-INV`, `pv_inventaire_donnees` | FINV validee, inventaire de cuve valide | inventaire | compte, theorique, ecart ; sans valorisation | logisticien, comptable | par inventaire | Stocks, Carburant | A TESTER |
| Incidents HSE | `indicateurs_pilotage` (domaine HSE), `v_actions_correctives_en_retard`, `v_risques_courants` | incidents, controles, actions | periode, site | incidents, gravite severe ou critique, controles non conformes, actions en retard | HSE, DG | mensuel | HSE, Centre de pilotage | EXISTANT MAIS INCOMPLET (pas de rapport HSE dedie) |
| Financier : creances | `etat_creances`, `v_creances`, `dossier_financier` | factures, encaissements, avoirs, relances | date, client | solde par facture et devise, retard | comptable, DG | hebdomadaire | Facturation | EXISTANT ET FONCTIONNEL |
| Financier : dettes et paiements | `etat_paiements_fournisseur`, `v_dettes_fournisseurs`, `v_reste_a_payer`, `v_paiements_a_controler` | factures fournisseur, paiements | periode, fournisseur | engage, paye, reste par devise | comptable, DG | hebdomadaire | Paiements | EXISTANT ET FONCTIONNEL |
| Budgets | `v_suivi_budgets`, `v_depenses_budgetaires` | budgets, imputations | periode, nature, site | budget, engage, ecart par devise | DG, comptable | mensuel | Finance | EXISTANT ET FONCTIONNEL |
| Facturation | `FACT-CBG` ; `generer_facture` | reconciliation cloturee, tarifs | facture | lignes, rotations, HT, taxe, TTC | comptable, DG, CBG | par periode facturee | Facturation | A TESTER (document) |
| Performance des contrats | `generer_rapport_performance`, `comparer_engagements`, `realise_engagements`, `indicateurs_charge_contrats` | engagements de la version, realise | contrat, periode | realise contre seuil, sens minimum ou maximum | contract manager, DG, comite | mensuel | Contrats | EXISTANT MAIS INCOMPLET (definitions de disponibilite et cycle a aligner) |
| Couts directs | `indicateurs_exploitation` (section couts) ; `costs` | couts saisis | periode, site | cout direct par tonne livree, hors location Neemba et carburant valorise | DG, comptable | mensuel | Couts | EXISTANT MAIS INCOMPLET (base tonnes livrees, a revoir) |

## 3. Rapports a creer

| Rapport | Modele cible | Sources reelles | Filtres | Calculs | Destinataires | Periodicite | Prio |
|---|---|---|---|---|---|---|---|
| Rapport hebdomadaire d'exploitation | Agregat de `rapport_journalier` sur sept jours + `situation_maintenance` + `etat_creances` | memes que journalier | semaine ISO, site | production, disponibilite, carburant, creances | DG, comite | hebdomadaire | P2 |
| Rapport annuel | Agregat des etats mensuels figes | `rapports_figes`, documents officiels archives | annee, site | cumuls, comparaison mensuelle | DG, proprietaire | annuel | P3 |
| Rapport consolide des tickets non rapproches | Vue unique | `v_voyages_livres_sans_ticket`, `ecarts_releve_cbg`, `v_voyages_sans_tare` | periode, site, nature d'ecart | compte et liste par nature, anciennete | exploitation, contract manager | quotidien | P0 |
| Rapport de disponibilite mecanique et operationnelle | Nouvelle fonction (doc 12, section 3) | `immobilisations` par cause et imputation, `postes`, affectations | periode, engin, categorie, imputation | DM, DO, utilisation | maintenance, Neemba, DG | hebdomadaire et mensuel | P1 |
| Rapport de rentabilite par contrat | Nouvelle fonction (doc 15) | factures, reconciliation, couts imputes | contrat, periode, devise | revenus eligibles, couts imputes, marge par devise | DG | mensuel | P2 |
| Rapport de cout par engin | Nouvelle fonction (doc 15) | factures Neemba controlees, distributions, pneus, couts | engin, periode, devise | cout par km, par heure productive, par rotation | DG, flotte | mensuel | P1 |
| Rapport HSE mensuel | Nouvelle fonction ; TF/TG apres FPR | incidents, FACC, actions, presences | mois, site | nombres, gravite, actions ; taux seulement si heures travaillees enregistrees | HSE, DG | mensuel | P3 |
| Rapport d'achats | Nouvelle fonction | bons de commande, receptions | periode, fournisseur | commande, recu, reste, delais | logisticien, comptable | mensuel | P2 |
| Qualite des donnees | Vue sur `dossiers_controle`, `v_fiches_ecarts_courants`, fiches non validees | fiches, dossiers, voyages | periode, site, module | fiches en attente, ecarts ouverts, delais | administrateur, chefs de module | quotidien | P2 |

## 4. Observations

| Constat | Consequence |
|---|---|
| Trois modeles de production mensuelle ou journaliere officiels coexistent (RAPPORT-PROD v2, RAPPORT-JOUR, ETAT-MENS-PROD ; ETAT-PROD-MOIS inactif) | Fusion a arbitrer (doc 10 FD-01) |
| L'envoi planifie, l'export Excel natif et le generateur libre sont hors perimetre (D-058) ; export CSV et impression navigateur existent (`ReportsView.tsx`) ; PDF serveur pour les documents (D-177) | P-07 au doc 09 |
| Les ratios carburant et pneus utilisent des tonnages differents du tonnage retenu | Correction E-14 au doc 09 |
