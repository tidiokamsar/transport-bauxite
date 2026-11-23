# 09. Catalogue cible des fonctionnalites

Groupe D. Etat constate sur `main` `ea79b53` (production `cb04383` plus documentation), 129 migrations, par lecture du depot seulement, le 2026-11-22. Aucun acces serveur. Aucune fonctionnalite n'est VALIDE AVEC PREUVES : aucun PV de recette, et la production a ete purgee le 2026-11-22 (D-190), elle ne contient aucune donnee metier reelle.

## 1. Conventions

| Element | Regle appliquee dans ce catalogue |
|---|---|
| Statut d'audit | Un seul par ligne, liste du document 00. EXISTANT ET FONCTIONNEL = fonction serveur presente, ecran branche, test pgTAP ou unitaire present ; jamais recette sur donnees reelles. A TESTER = code present sans test propre (lots D-170 a D-180 ecrits sous D-093 et D-097, tests alleges). |
| Preuve | Objet serveur (fonction, vue, table, migration), ecran `src/components/...`, numero de test pgTAP (`supabase/tests/database/NN_*`). |
| Classe de decision | Liste du document 00. |
| Priorite | P0 : necessaire pour que J1 (chaine CBG) passe a « utilisable » ; P1 : J2 couts ; P2 : J3 pilotage ; P3 : J4 et extensions a declencheur (bloc 1 section 9 ; D-190 pour les lots 16-17). |
| Piliers | PROPOSITION du groupe D, a arbitrer par la coordination : E Exploitation (04, 05, 06, 07, 14) ; R Ressources (08 a 13) ; A Approvisionnement (15, 16, 17) ; F Contrats et finance (19, 20) ; P Pilotage (01, 21, 24, 26) ; S Socle (02, 03, 18, 22, 23, 25). |

## 2. Pilier E, Exploitation

| Id | Module | Fonctionnalite | Statut | Preuve | Decision | Prio | Dependances |
|---|---|---|---|---|---|---|---|
| E-01 | 04 Planification | Objectifs de production versionnes par site et periode | EXISTANT ET FONCTIONNEL | `definir_objectif`, `annuler_objectif`, `objectifs_production` ; tests 10, 46 | CONSERVER | P0 | Sites (S-03), shifts (E-04) |
| E-02 | 04 | Realisation contre objectif | EXISTANT MAIS INCOMPLET | `v_realisation_objectifs`, `v_realisation_ventilation` ; base tonnage revue par D-155 | CORRIGER (aligner sur le tonnage retenu de D-146) | P0 | E-14 |
| E-03 | 04 | Besoins en camions et chargeuses | PARTIELLEMENT IMPLEMENTE | `rapport_production` (20261121090000) ; sans capacite saisie : « Aucune capacite » | AMELIORER | P2 | Capacites des points de chargement (S-03) |
| E-04 | 05 Postes | Modele de shift (horaires) | EXISTANT ET FONCTIONNEL | `definir_shift`, `desactiver_shift`, `journal_shifts`, `ShiftsView.tsx` ; test 61 | CONSERVER | P0 | - |
| E-05 | 05 | Poste : ouverture, passation, cloture validee | EXISTANT ET FONCTIONNEL | `postes`, `changer_etat_poste` ; test 31 ; cloture par la fiche FCS seulement (D-180) | CONSERVER | P0 | Fiches FCS, FPR |
| E-06 | 05 | Feuille de presence du poste | A TESTER | Fiche FPR au moteur generique (D-174), `v_presences` | CONSERVER puis tester | P1 | Employes RH (S-02) |
| E-07 | 06 Dispatch | Decision d'affectation tracee sous contraintes serveur | EXISTANT ET FONCTIONNEL | `decider_affectation`, `decisions_dispatch` ; tests 11, 49, 65 | CONSERVER | P0 | Tare obligatoire (D-120), habilitations |
| E-08 | 06 | Recommandation deterministe cote serveur | EXISTANT MAIS INCOMPLET | `recommander_affectations` (D-163, D-164) ; test 86 : 8 echecs sur 37, attentes non mises a jour (D-180) | CORRIGER (test 86) | P2 | Poids a confirmer par le proprietaire |
| E-09 | 06 | Simulation et reaffectation proposee | A TESTER | `20261207090000_simulation`, test 87 | CONSERVER hors chemin J1 | P3 | Positions GPS reelles |
| E-10 | 07 Voyages | Cycle du voyage controle, journal immuable | EXISTANT ET FONCTIONNEL | `creer_voyage`, `avancer_voyage`, `trips_garde_cycle`, `trip_events` ; test 09 | CONSERVER | P0 | - |
| E-11 | 07 | Rotation par fiche FR en quatre gestes | EXISTANT ET FONCTIONNEL | D-138 ; `fiches_catalogue` FR v2 `operationnel` ; test 71 | CONSERVER | P0 | E-07 |
| E-12 | 07 | Dossier de rotation (etapes, pesee, fiche, facture) | EXISTANT ET FONCTIONNEL | `dossier_rotation` (D-121), `v_journal_voyage`, `v_voyage_relations` | CONSERVER | P0 | E-17 |
| E-13 | 07 | Ecart de rotation a double controle | A TESTER | Fiche FER (D-179), aucun test propre | CONSERVER puis tester | P0 | E-11 |
| E-14 | 07 | Trois tonnages (declare, documente, retenu) et acceptation | EXISTANT MAIS INCOMPLET | `20261201170000_voyages_acceptation_tonnes`, `v_tonnage_voyages`, `v_tonnage_net_voyages`, `etat_mensuel_production_donnees` | CORRIGER : une seule definition du tonnage retenu, lue par rapports, KPI, pneus, carburant | P0 | E-16, E-17 |
| E-15 | 07 | Releves kilometriques et distances validees | EXISTANT ET FONCTIONNEL | `releves_compteur`, `v_distances_voyage` ; test 27 (D-043) | CONSERVER | P0 | FR, FKM |
| E-16 | 14 Pesee | Pesee a deux sources : releve CBG et releve de l'agent KOGON (FCBG) | EXISTANT MAIS INCOMPLET | D-081, D-145, `releves_terrain_kogon`, `v_pesees_agent` ; test 62 ; FCBG `operationnel` (20261206150000) sans test propre | CONSERVER, tester FCBG | P0 | Releve CBG reel |
| E-17 | 14 | Releve officiel CBG, rapprochement ticket a ticket, ecarts | EXISTANT ET FONCTIONNEL | `releves_cbg`, `releves_cbg_lignes`, `ecarts_releve_cbg`, `v_rapprochements_pesee_courants` ; test 33 | CONSERVER | P0 | Format du releve CBG reel |
| E-18 | 14 | Net SIGTB (brut CBG moins tare) et ecart au seuil | EXISTANT MAIS INCOMPLET | D-151, D-155, `v_tare_vehicule` ; seuil non saisi | CORRIGER : seuil a parametrer par le proprietaire | P0 | Tares validees (D-095) |
| E-19 | 14 | Rectification motivee d'un ticket | EXISTANT ET FONCTIONNEL | `rectifier_ticket_pesee_cbg`, `rectifications_tickets_pesee_cbg` | CONSERVER | P0 | MFA (D-040) inactive |
| E-20 | 14 | Import du releve CBG | PARTIELLEMENT IMPLEMENTE | Saisie du releve presente ; format CBG reel inconnu | AMELIORER apres echantillon | P0 | Echantillon CBG |

## 3. Pilier R, Ressources

| Id | Module | Fonctionnalite | Statut | Preuve | Decision | Prio | Dependances |
|---|---|---|---|---|---|---|---|
| R-01 | 08 Flotte | Registre des engins (propriete, categorie, capacite, tare) | EXISTANT MAIS INCOMPLET | `vehicles`, `v_vehicules`, `v_fiche_vehicule` ; test 45 ; charge utile et PTAC non distingues (matrice de couverture) | CORRIGER | P0 | Liste des engins Neemba |
| R-02 | 08 | Etats de flotte a quatre dimensions | EXISTANT ET FONCTIONNEL | `v_etats_flotte` (D-158) ; test 82 | CONSERVER | P2 | GPS de la tablette |
| R-03 | 08 | Pointage des engins (heures moteur, heures productives) | EXISTANT MAIS INCOMPLET | Fiche FP ; `pointages_engins.heures_productives` facultatif | CORRIGER : heures productives exigees pour les engins factures a l'heure | P0 | Definition contractuelle de l'heure productive |
| R-04 | 08 | Controle avant utilisation | A TESTER | Fiche FAV (D-171), `controles_depart` ; test 37 (regime anterieur) | CONSERVER puis tester | P1 | Droits des valideurs (D-180 point 3) |
| R-05 | 08 | Fiabilite par engin (MTTR, MTBF, disponibilite) | NON CONFORME AU METIER | `fiabilite_engins` : disponibilite = 1 - arrets toutes causes / heures calendaires ; MTBF sur heures calendaires, pas heures de marche | REFACTORISER : disponibilite mecanique et operationnelle distinctes (doc 12) | P1 | R-12 |
| R-06 | 09 Chauffeurs | Registre, habilitations, blocage au dispatch | EXISTANT ET FONCTIONNEL | `habilitations_chauffeur`, `v_habilitations_a_renouveler` ; test 34 | CONSERVER | P0 | - |
| R-07 | 09 | Performance des chauffeurs | EXISTANT MAIS INCOMPLET | `performance_chauffeurs` (revue D-155) | CORRIGER (tonnage retenu) | P2 | E-14 |
| R-08 | 10 Neemba | Immobilisations imputees (loueur, exploitant, a determiner) | EXISTANT ET FONCTIONNEL | `immobilisations`, `immobilisations_journal` ; test 12 ; saisie par FIMM seulement (D-180) | CONSERVER | P1 | FIMM |
| R-09 | 10 | Interventions du loueur, delai, remise en service | EXISTANT ET FONCTIONNEL | `interventions_loueur`, `v_interventions_loueur`, `v_remises_service` ; test 32 ; FM, FRET | CONSERVER | P1 | Delais contractuels Neemba |
| R-10 | 10 | Controle de la facture Neemba par engin et par unite | NON CONFORME AU METIER | `controler_facture_fournisseur` : quantite horaire = `sum(heures_marche)` (heures moteur), pas les heures productives eligibles ; version du contrat prise a `periode_fin` | CORRIGER | P1 | R-03, F-04 |
| R-11 | 10 | Etat contradictoire Neemba (officiel) | A TESTER | `etat_neemba_donnees`, modele `ETAT-NEEMBA` v2 (D-175) | CONSERVER | P1 | Engins loues marques au registre |
| R-12 | 11 Maintenance | Ordres de travail numerotes | EXISTANT MAIS INCOMPLET | `maintenance_orders` (heritee Bolt, `labor_cost` sans devise), numero OT (D-061) ; aucune fiche papier | AMELIORER | P1 | Partage KOGON / Neemba |
| R-13 | 11 | Situation maintenance | EXISTANT ET FONCTIONNEL | `situation_maintenance` (D-124) | CONSERVER | P1 | - |
| R-14 | 11 | Maintenance preventive | PARTIELLEMENT IMPLEMENTE | `maintenance_schedules` corrigee (D-061) ; preventif a la charge de Neemba (D-022) | AMELIORER : suivi du plan Neemba | P2 | Plan preventif Neemba |
| R-15 | 12 Pneus | Cycle de vie individuel, mouvements, inspections | A TESTER | D-052, D-091 ; tests 35, 72 ; FPN, FPM (D-172) sans test propre | CONSERVER | P1 | Parametres pneus (D-141) |
| R-16 | 12 | Couts pneus au km, a l'heure, a la tonne | EXISTANT MAIS INCOMPLET | `v_pneus_couts`, `v_pneus_indicateurs` ; tonnes au net du ticket, rectifications non reprises (`docs/SIGTB_TIRES_COST_MODEL.md`) | CORRIGER (tonnage retenu) | P1 | E-14 |
| R-17 | 13 Carburant | Registre des cuves et mouvements | EXISTANT ET FONCTIONNEL | `mouvements_carburant`, `v_stocks_carburant` ; test 25 ; FCL, FC, FJC, FTC | CONSERVER | P1 | - |
| R-18 | 13 | Livraisons et factures carburant CBG au prix reel | EXISTANT ET FONCTIONNEL | `livraisons_carburant_cbg.prix_litre`, `factures_carburant_cbg` ; test 16 | CONSERVER | P1 | Factures CBG reelles |
| R-19 | 13 | Consommation (L/km, L/h, L/t) | EXISTANT MAIS INCOMPLET | `consommation_carburant` (revue D-155) ; « Devise non enregistree sur les pleins » | CORRIGER | P1 | Compteurs valides |

## 4. Pilier A, Approvisionnement

| Id | Module | Fonctionnalite | Statut | Preuve | Decision | Prio | Dependances |
|---|---|---|---|---|---|---|---|
| A-01 | 15 Fournisseurs | Registre, evaluations, documents a echeance | EXISTANT ET FONCTIONNEL | test 42, `v_evaluations_fournisseurs_courantes` | CONSERVER | P1 | - |
| A-02 | 16 Achats | Demande de materiel (FDEM) | A TESTER | D-174 | CONSERVER puis tester | P1 | - |
| A-03 | 16 | Bon de commande, approbation, reception, solde | EXISTANT ET FONCTIONNEL | `enregistrer_bon_commande`, `decider_bon_commande`, `receptionner_bon_commande` ; test 36 | CONSERVER | P1 | - |
| A-04 | 16 | Rapprochement commande, reception, facture d'achat | MANQUANT | D-175 : facture du fournisseur d'achat hors perimetre | CREER | P1 | A-03 |
| A-05 | 16 | Devise du bon de commande | MANQUANT | D-175 : devise absente | CREER | P1 | - |
| A-06 | 17 Stocks | Registre magasin, lots, reservations, valorisation | EXISTANT ET FONCTIONNEL | tests 28, 50, `v_valorisation_stock` | CONSERVER | P1 | - |
| A-07 | 17 | Entree, sortie, retour, transfert, inventaire par fiche | A TESTER | FRE, FST, FRS, FTR, FINV (D-174, D-180) | CONSERVER puis tester | P1 | - |
| A-08 | 17 | Valorisation des ecarts d'inventaire | MANQUANT | D-175 : prix non fige | CREER | P2 | Methode de valorisation |

## 5. Pilier F, Contrats et finance

| Id | Module | Fonctionnalite | Statut | Preuve | Decision | Prio | Dependances |
|---|---|---|---|---|---|---|---|
| F-01 | 19 Contrats | Dossier contractuel versionne, tarifs par engin, avenants | EXISTANT ET FONCTIONNEL | `contrat_versions.date_effet`, `contrat_tarifs.engin` (D-033), `modifier_tarif_par_avenant`, `garde_tarif_en_vigueur` ; tests 13, 21, 48, 60 | CONSERVER | P0 | Contrats reels |
| F-02 | 19 | Engagements contractuels et realise | EXISTANT MAIS INCOMPLET | `contrat_engagements`, `realise_engagements`, `comparer_engagements` ; test 18 | CORRIGER : disponibilite et temps de cycle sur les definitions du doc 12 | P2 | Seuils du contrat |
| F-03 | 19 | Clauses calculees (bonus, penalites) | EXISTANT MAIS INCOMPLET | `definir_clause`, `calculer_clauses`, `calculs_clauses` | AMELIORER | P1 | Clauses reelles |
| F-04 | 19 | Version de tarif applicable a la date de l'operation | NON CONFORME AU METIER | `generer_facture` et `controler_facture_fournisseur` : version a `periode_fin` ; `dossier_financier` : version a `date_emission` ; un avenant en cours de periode n'est pas ventile | CORRIGER : version par date d'operation, regle unique | P0 | - |
| F-05 | 20 Finance | Reconciliation (decompte) CBG, facture numerotee signee par le DG, avoir | EXISTANT ET FONCTIONNEL | `ouvrir_reconciliation`, `generer_facture`, `avancer_facture`, `creer_avoir` ; tests 15, 70 | CONSERVER | P0 | F-04 |
| F-06 | 20 | Facture CBG officielle remontant aux rotations | A TESTER | `FACT-CBG` v2 (D-175) ; lien ligne / rotation exact pour les lignes au tonnage seulement | CONSERVER | P0 | F-05 |
| F-07 | 20 | Encaissements, relances, creances | EXISTANT ET FONCTIONNEL | `enregistrer_encaissement`, `relances`, `etat_creances`, `v_creances` ; test 18 | CONSERVER | P0 | Conditions de paiement CBG |
| F-08 | 20 | Paiements fournisseurs, controle a posteriori, ordre de paiement | EXISTANT ET FONCTIONNEL | `proposer_paiement`, `enregistrer_execution_paiement`, `ORDRE-PAIE` ; test 38 | CONSERVER | P1 | - |
| F-09 | 20 | Budgets et ecarts par nature et site | EXISTANT ET FONCTIONNEL | `budgets`, `v_suivi_budgets`, `v_depenses_budgetaires`, `FinanceView.tsx` ; test 48 | CONSERVER | P2 | Budgets reels |
| F-10 | 20 | Couts directs saisis | EXISTANT MAIS INCOMPLET | `enregistrer_cout`, `costs` (engin, site, devise) ; ni contrat ni rotation | AMELIORER (imputation, doc 15) | P1 | - |
| F-11 | 20 | Moteur de decompte horaire de location | NON CONNECTE AUX DONNEES | `src/domain/location/decompte.ts` : aucun import hors tests | DEPLACER cote serveur ou ABANDONNER (arbitrage) | P1 | Contrat Neemba reel |
| F-12 | 20 | Rentabilite par contrat, engin, site | MANQUANT | D-058 : rentabilite non calculee | CREER | P2 | Doc 15 |
| F-13 | 20 | Ecritures de gestion, plan comptable, comptes tiers | PARTIELLEMENT IMPLEMENTE | `ecritures_gestion`, `plan_comptable`, `comptes_tiers` | AMELIORER | P2 | Plan comptable reel |

## 6. Pilier P, Pilotage

| Id | Module | Fonctionnalite | Statut | Preuve | Decision | Prio | Dependances |
|---|---|---|---|---|---|---|---|
| P-01 | 01 Command Center | Indicateurs avec source, fiabilite, periode, heure | EXISTANT ET FONCTIONNEL | `indicateurs_pilotage`, `command_center`, `tracabilite_indicateur` ; test 40 | CONSERVER | P2 | - |
| P-02 | 01 | Tableau de bord d'accueil | A REFACTORISER | `DashboardView.tsx` lit `alerts` et `vehicle_tracking` (table de position heritee, hors source unique `positions_gps` de D-156) | REFACTORISER | P2 | R-02 |
| P-03 | 01 | Vues Direction, operations, dispatch, avec acces au dossier | PARTIELLEMENT IMPLEMENTE | `CentrePilotageView.tsx`, `ChaineIntegree.tsx`, `indicateurs_dispatch` ; aucune vue par direction | CREER (doc 12) | P2 | P-01 |
| P-04 | 21 Rapports | Rapports journalier, shift, mensuel, loueur, client | EXISTANT ET FONCTIONNEL | `rapport_journalier`, `rapport_shift`, `rapport_mensuel`, `rapport_loueur`, `rapport_client` (D-058) ; `ReportsView.tsx` ; test 41 | CONSERVER | P2 | - |
| P-05 | 21 | Rapports figes numerotes | EXISTANT ET FONCTIONNEL | `figer_rapport`, `rapports_figes` append-only | CONSERVER | P2 | - |
| P-06 | 21 | Rapports hebdomadaire et annuel | MANQUANT | Aucune fonction | CREER | P2 | P-04 |
| P-07 | 21 | Envoi planifie des rapports | MANQUANT | D-058 : hors perimetre | CREER | P3 | Messagerie |
| P-08 | 21 | Cycles, files d'attente, jumeau | EXISTANT ET FONCTIONNEL | `indicateurs_cycles`, `files_attente` ; test 85 | CONSERVER | P2 | GPS de la tablette |
| P-09 | 21 | Analyses flotte | A REFACTORISER | `AnalysesFlotte.tsx` lit `maintenance_orders`, `tires` en direct | REFACTORISER | P2 | R-05 |
| P-10 | 24 Workflow | Mes validations, notifications | EXISTANT ET FONCTIONNEL | `mes_validations` ; test 39 | CONSERVER | P2 | - |
| P-11 | 24 | Centre de controle (dossiers, delais, escalade) | EXISTANT MAIS INCOMPLET | `dossiers_controle` ; test 84 ; valeurs par defaut a confirmer (D-160) | CORRIGER | P2 | Delais du proprietaire |
| P-12 | 26 IA | Previsions, anomalies, recommandations calculees | MANQUANT | Declencheur D-190 : trois periodes facturees validees | CREER sur declencheur seulement (ne pas commencer avant, bloc 1 section 9) | P3 | Trois mois de donnees validees |

## 7. Pilier S, Socle

| Id | Module | Fonctionnalite | Statut | Preuve | Decision | Prio | Dependances |
|---|---|---|---|---|---|---|---|
| S-01 | 02 | Comptes, roles, droits par utilisateur, site obligatoire | EXISTANT ET FONCTIONNEL | tests 08, 20, 47, 60 | CONSERVER | P0 | - |
| S-02 | 02 | Fiche employe RH | EXISTANT MAIS INCOMPLET | D-094 ; aucun cout salarial | AMELIORER | P2 | Doc 15 |
| S-03 | 03 | Sites, infrastructures, zones, capacites | EXISTANT MAIS INCOMPLET | tests 30, 82 ; capacites non saisies | CONSERVER | P0 | Donnees du site pilote |
| S-04 | 23 | Pieces jointes privees | EXISTANT ET FONCTIONNEL | `pieces_jointes` ; test 64 | CONSERVER | P0 | - |
| S-05 | 23 | Moteur documentaire, circuits, cachets, PDF serveur | EXISTANT MAIS INCOMPLET | D-137, D-141, D-177 ; test 78 ; deux modeles d'etat mensuel (`ETAT-MENS-PROD` actif, `ETAT-PROD-MOIS` inactif) | FUSIONNER | P0 | - |
| S-06 | 22 HSE | Evenements, accidents, actions correctives | A TESTER | FEV, FACC (D-172) ; tests 37, 51 (regime anterieur) | CONSERVER | P3 | - |
| S-07 | 22 | Taux de frequence et de gravite | MANQUANT | Aucune heure travaillee enregistree | CREER apres FPR | P3 | E-06 |
| S-08 | 18 | Moyens generaux | EXISTANT MAIS INCOMPLET | test 43 ; decisions par `window.prompt` (matrice de couverture) | CORRIGER | P3 | - |
| S-09 | 25 | Portails partenaires | MANQUANT | Declencheur (bloc 1 section 9) | CREER sur declencheur seulement (ne pas commencer avant, bloc 1 section 9) | P3 | Accord du partenaire |

## 8. Synthese

| Constat | Lignes |
|---|---|
| Non conformes au metier, a corriger avant J1 et J2 | F-04 (version de tarif par date), R-10 (heures moteur au lieu d'heures productives), R-05 (disponibilite confondue) |
| Doublons | S-05 (deux etats mensuels) ; tonnage retenu recalcule a plusieurs endroits (E-14) |
| Non connectes | F-11 (moteur de decompte cote client) ; P-02 (positions heritees) |
| Manquants P0 et P1 | E-18 (seuil d'ecart), R-03 (heures productives exigees), A-04, A-05, F-10 (imputation) |
| A tester en priorite, sans test propre | FER, FCBG, FAV, FPN, FPM, FEV, FACC, FIMM, FM, FCL, FJC, FTC, FCS, FPR, FDEM, FRE, FST, FRS, FTR, FINV |
