# 13. Matrice CRUD et actions

Groupe C. Pour chaque objet : action, fonction serveur qui la porte, droit exige, roles metier (codes du document 06), etat. Actions : C creer, L lire, M modifier, CE corriger par evenement, V valider, A annuler, X exporter.

Etats : **EXISTANTE** (fonction relue dans `supabase/migrations`) ; **ECRITURE DIRECTE** (le navigateur ecrit la table sous RLS, sans fonction serveur ; relu dans `src/components`) ; **A CREER** (PROPOSITION, decision a demander) ; **NON APPLICABLE** (interdit par une decision).

Correspondance avec les statuts d'audit du cadre (ajout de la relecture du 2026-11-23) : ces etats qualifient une **operation**, pas une fonctionnalite. EXISTANTE correspond a EXISTANT ET FONCTIONNEL ou A TESTER selon la preuve (pgTAP cite ou non) ; ECRITURE DIRECTE a A REFACTORISER (decision REFACTORISER, doc 07 section 4) ; MIXTE a EXISTANT MAIS INCOMPLET ; A CREER a MANQUANT (decision CREER) ; NON APPLICABLE n'a pas de statut d'audit (interdit par decision).

Regles communes :
- Aucune suppression physique d'une piece metier (bloc 1 section 6, D-042) : la colonne « supprimer » n'existe pas ; l'annulation est un evenement motive.
- Lecture : RLS + perimetre `site_permis`, `vehicule_permis`, `voyage_permis` ; droit `has_module_view`.
- Export : par l'ecran (`ExportModal`, lecture sous RLS), aucune fonction serveur dediee. PROPOSITION X-1 : journaliser les exports des objets financiers et des positions (D-151). Decision a demander.
- Le droit cite est le droit technique ; les roles sont ceux qui le detiennent selon la RACI (06), sous reserve de `role_permissions`, `droits_utilisateur` (D-036) et delegations (D-082).

## 1. Socle

| Objet | Action | Fonction serveur | Droit | Roles | Etat |
|---|---|---|---|---|---|
| Organisation (`organisations`, `societe`) | C, M | ecriture `organisations.insert` (ecran) | administrateur | ADM | ECRITURE DIRECTE ; A CREER : fonction journalisee |
| Utilisateur, role | C, M, A | `activer_compte_cree`, `desactiver_compte`, `reactiver_compte`, `definir_site_compte` | administrateur | ADM | EXISTANTE |
| Droit par utilisateur | M | `definir_droit_module` (journal, garde aal2) | administrateur | ADM | EXISTANTE |
| Delegation | C, A | `deleguer_droit`, `retirer_delegation`, `revoquer_delegation`, `deleguer_signature` | titulaire en propre | DG, chefs de module | EXISTANTE |
| Site | C, M | `sites.insert/update` (ecran) | administrateur | ADM | ECRITURE DIRECTE ; A CREER : fonction journalisee |
| Zone, route, troncon | C, M, CE | `enregistrer_zone_site`, `changer_statut_zone_site` (versions) | `geofencing` ecriture | ADM, OPS | EXISTANTE |
| Fermeture de site | C, M | `fermetures_site.insert/update` (ecran) | ecriture du module | OPS | ECRITURE DIRECTE |
| Distance de reference | C, M | `distances_reference.insert/update` (ecran `KilometrageView`) | ecriture | OPS, CTR | ECRITURE DIRECTE ; A CREER : fonction serveur journalisee (revue 3.6) |
| Piece jointe | C, V, A | `enregistrer_piece_jointe`, `confirmer_piece_jointe`, `annuler_piece_jointe` | ecriture du module de l'objet | tous selon module | EXISTANTE |
| Reglages (`settings`) | M | `settings.upsert` (ecran), `valider_reglage` pour certains | administrateur | ADM | MIXTE |

## 2. Exploitation et production

| Objet | Action | Fonction serveur | Droit | Roles | Etat |
|---|---|---|---|---|---|
| Objectif de production | C, M (nouvelle version) | `definir_objectif` | `planning` ecriture | OPS | EXISTANTE |
| | A | `annuler_objectif` (motif) | `planning` | OPS | EXISTANTE |
| | CE | `ventiler_objectif`, `cloturer_planification`, `annuler_cloture_planification` | `planning` | OPS | EXISTANTE |
| Shift type | C, M, A | `definir_shift`, `desactiver_shift` | administrateur | ADM | EXISTANTE |
| Poste (instance) | C | `planifier_poste`, `ouvrir_poste` | `trips` ecriture | OPS (chef de poste) | EXISTANTE |
| | M | `changer_etat_poste`, `consigner_evenement_poste`, `pointer_presence`, `affecter_au_poste` | `trips` / `planning` | OPS, FLT | EXISTANTE |
| | V (cloture) | `cloturer_shift`, `cloturer_poste` ; FCS par `valider_fiche` | `trips`, `planning` | OPS | EXISTANTE (deux portes, P02-a) |
| | V (validation) | `valider_cloture_poste` (autre personne) | `planning` ecriture | OPS | EXISTANTE |
| | A | `changer_etat_poste(..., 'annule')` (motif, aucun voyage engage) | `trips` | OPS | EXISTANTE |
| Plan de shift | C, M | `confirmer_plan_shift` (version), `besoin_shift` (lecture) | `trips` | FLT, OPS | EXISTANTE |
| Voyage | C | `creer_voyage`, `preparer_voyages`, `enchainer_voyage` | `trips` | FLT, OPS | EXISTANTE |
| | M (etape) | `avancer_voyage` (garde `trips_garde_cycle`) | `trips` ecriture | FLT, OPS, CHF (tablette, sync) | EXISTANTE |
| | M (exception) | `suspendre_voyage`, `reprendre_voyage` (motif) | `trips` | FLT, OPS | EXISTANTE |
| | CE | `verifier_evenement_voyage` (declare, verifie, valide, conteste) | `trips` | OPS | EXISTANTE |
| | V (acceptation) | `decider_ligne_reconciliation` seul (D-148) | `invoices` approbation | CTR | EXISTANTE |
| | V (cloture CLOSED) | `avancer_voyage` (manuel) | `trips` | OPS, CTR | EXISTANTE ; PROPOSITION P04-b : lier a la facture emise |
| | A | `avancer_voyage` vers `CANCELLED` (motif) | `trips` | FLT, OPS | EXISTANTE |
| | L | `dossier_rotation`, `v_journal_voyage`, `controles_voyage`, `cycle_phases` | `trips` lecture | tous lecteurs | EXISTANTE |
| | L (statut administratif) | vue calculee | `trips` lecture | tous | A CREER (P04-a) |
| Affectation | C, M | `affecter_voyage`, `decider_affectation`, `affecter_en_groupe` | `trips` | FLT, OPS | EXISTANTE |
| | L | `recommander_affectations`, `ressources_dispatch`, `supervision_dispatch` | `trips` | FLT, OPS | EXISTANTE |
| | CE | reaffectation par `decider_affectation` (motif, `avant`) | `trips` | FLT, OPS | EXISTANTE |
| | A (refus) | `decider_affectation(..., 'refusee')`, `ecarter_recommandation` | `trips` | FLT, OPS | EXISTANTE |
| Simulation | C, L | `creer_scenario_simulation`, `lancer_simulation`, `simulation_propositions` | `trips` | OPS, FLT | EXISTANTE (PROPOSITION seulement) |
| Fiche de rotation FR | C (imprimer) | `imprimer_fiche`, `imprimer_fiches_rotation_poste`, `tracer_impression_fiche` | `trips` | FLT, OPS | EXISTANTE |
| | M (saisir) | `saisir_fiche_rotation`, `enregistrer_brouillon_fiche` | `trips` ecriture | agent de saisie | EXISTANTE |
| | V | `valider_fiche` (autre personne ; applique compteurs et ticket) | ecriture module + `separation_violee` | OPS | EXISTANTE |
| | CE | `renvoyer_fiche_correction` (motif) | idem | OPS | EXISTANTE |
| | A | `annuler_fiche` (motif) | idem | OPS | EXISTANTE |
| Ecart de rotation FER | C | `imprimer_fiche_ecart_rotation`, `enregistrer_ecart_rotation` | `trips` | OPS, CTR | EXISTANTE |
| | V | `traiter_ecart_rotation` (decision motivee) | `trips` | OPS | EXISTANTE |
| Releve de compteur | C | `saisir_releve_compteur` (FR validee ou ecran) | `trips` | agent, OPS | EXISTANTE (deux portes : FR et ecran Kilometrage) |
| | CE | `corriger_releve_compteur` (nouveau releve motive) | `trips` | OPS | EXISTANTE |
| Distance validee | V | `valider_distance_voyage` (autre personne que l'auteur des releves) | `contracts` ecriture | CTR | EXISTANTE (arbitrage A4) |

## 3. Pesee CBG

| Objet | Action | Fonction serveur | Droit | Roles | Etat |
|---|---|---|---|---|---|
| Releve CBG | C | `importer_releve_cbg_v2` (empreinte) | `trips` ecriture | CTR | EXISTANTE |
| | A | `annuler_releve_cbg` (autre personne, motif) | facturation (`invoices`) | CTR, CPT | EXISTANTE |
| | L | `releves_cbg`, `releves_cbg_lignes`, `dossier_pesee` | `trips` ou `invoices` lecture | CTR, OPS, CPT | EXISTANTE |
| | M | NON APPLICABLE (valeur originale jamais reecrite, D-037) | - | - | - |
| Ticket CBG rattache | C | `rattacher_ticket_cbg` (ecran `EtapeVoyage`) | `trips` | OPS | EXISTANTE ; PROPOSITION : correction motivee seulement |
| | CE | `rectifier_ticket_pesee_cbg` (autre utilisateur, garde aal2) | `trips` | CTR | EXISTANTE |
| Releve agent KOGON (FCBG) | C | `imprimer_fiche_pesee_agent` | `trips` | OPS | EXISTANTE |
| | M | `saisir_fiche_pesee_agent`, `enregistrer_brouillon_pesee_agent` | `trips` | agent au pont | EXISTANTE |
| | V | `valider_fiche` (autre personne) | `trips` | OPS | EXISTANTE |
| | CE | `corriger_releve_agent_pesee` (remplace, journal `corrections_pesee`) | `trips` | OPS | EXISTANTE |
| Rapprochement | C | `rapprocher_pesees`, `rapprocher_releve_cbg` | `trips` | CTR | EXISTANTE |
| | M | NON APPLICABLE (ligne immuable, D-155) | - | - | - |
| Ecart de releve / anomalie | V | `decider_ecart_releve_cbg`, `agir_anomalie_pesee` (separation) | `trips` ou `invoices` | CTR, OPS | EXISTANTE |
| Tare de reference | C | `proposer_tare` | `vehicles` ecriture | FLT | EXISTANTE |
| | V | `valider_tare` (motif ; pas de controle proposant != validateur, relu) | administrateur | ADM | EXISTANTE ; PROPOSITION S-2 (document 14) |
| | A | `retirer_tare` (motif) | administrateur | ADM | EXISTANTE |
| | CE | `constater_tare_manquante`, `signaler_tare_rapprochement` | `trips` | OPS | EXISTANTE |
| Tolerance de pesee | M | `definir_tolerance_pesee` | administrateur | ADM | EXISTANTE |
| Reclamation a CBG | C, V | - | - | CTR, DG | A CREER (modele documentaire) |

## 4. Ressources et actifs

| Objet | Action | Fonction serveur | Droit | Roles | Etat |
|---|---|---|---|---|---|
| Engin, camion | C, M | `vehicles.insert/update` (ecran `FormulaireVehicule`) ; `definir_propriete_vehicule`, `flotte_attributs` | `vehicles` ecriture | FLT | MIXTE (ECRITURE DIRECTE pour l'identite) ; A CREER : fonction journalisee |
| | CE | `suspendre_vehicule`, `remettre_en_service_vehicule` | `vehicles` | FLT | EXISTANTE |
| | A | `reformer_vehicule` (motif) | `vehicles` | FLT | EXISTANTE |
| Chauffeur | C, M | `drivers.insert/update` (ecran) ; `definir_code_chauffeur`, `reinitialiser_code_chauffeur` | `drivers` ecriture | FLT | MIXTE ; A CREER : fonction journalisee |
| Habilitation | C, M | `habilitations_chauffeur.insert/update` (ecran), `horodater_habilitation` | `drivers` | FLT | ECRITURE DIRECTE |
| Controle avant depart FAV | C, V | fiche FAV -> `enregistrer_controle_depart` a la validation | `trips` | CHF (R), OPS (V) | EXISTANTE |
| Points de controle | C, M | `points_controle_depart.insert/update` (ecran) | administrateur | ADM | ECRITURE DIRECTE |
| Pointage FP | M | `saisir_pointage_fiche` ; V `valider_fiche` | module de la fiche FP | mecanicien (R), FLT (V) | EXISTANTE |
| | CE | `pointage_engin_verifier` (lecture de controle) | - | FLT | EXISTANTE |
| Immobilisation | C | FIMM -> `declarer_immobilisation` a la validation (ecran direct retire, D-180) | `maintenance` | OPS, MNT | EXISTANTE |
| | CE | `corriger_immobilisation` (motif) | `maintenance` | MNT | EXISTANTE |
| | V (cloture) | `cloturer_immobilisation` (par `valider_remise_en_service`) | `maintenance` | MNT | EXISTANTE |
| | A | `annuler_immobilisation` (motif) | `maintenance` | MNT | EXISTANTE |
| Intervention Neemba | C | FM -> `demander_intervention_loueur` | `maintenance` | MNT | EXISTANTE |
| | M | `prendre_en_charge_intervention`, `terminer_intervention` | `maintenance` | MNT (saisie pour Neemba) | EXISTANTE |
| | V | `valider_remise_en_service` (autre personne) ; FRET `saisir_fiche_remise_service` + `valider_fiche` | `maintenance` | MNT | EXISTANTE |
| | A | - | - | - | A CREER si besoin (aujourd'hui refus motif = retour en prise en charge) |
| Ordre de travail | C, M, A | `numeroter_ordre_travail`, `annuler_ordre_travail` ; `maintenance_orders.update` (ecran) | `maintenance` | MNT | MIXTE |
| Livraison carburant CBG | C | `enregistrer_livraison_cbg` (prix du document) | `fuel` | LOG | EXISTANTE |
| Reception cuve FCL | M, V | `saisir_ligne_carburant` / fiche ; `receptionner_livraison_cbg` ; `fiche_decider_mouvement_cuve` | `fuel` | pompiste (R), LOG (V) | EXISTANTE |
| Distribution FC | M | `saisir_fiche_carburant` | `fuel` | pompiste | EXISTANTE |
| | V | `valider_fiche` (vaut decision, D-180) | `fuel` + separation | LOG | EXISTANTE |
| Plein direct | C | `saisir_plein` | `fuel` | - | EXISTANTE au serveur, retiree des ecrans (D-180) ; A VERIFIER : synchronisation mobile |
| Mouvement carburant | V | `decider_mouvement_carburant` (separation) | `fuel` | LOG | EXISTANTE |
| | A | `annuler_mouvement_carburant` (contre-mouvement a valider) | `fuel` | LOG | EXISTANTE |
| Inventaire de cuve FJC | C, V | `saisir_inventaire_carburant`, `decider_inventaire_carburant` | `fuel` | pompiste, LOG | EXISTANTE |
| Transfert FTC | C | `transferer_carburant` | `fuel` | LOG | EXISTANTE |
| Facture carburant CBG | C | `enregistrer_facture_carburant_cbg` | `fuel` / `invoices` | CPT | EXISTANTE |
| | V | `controler_facture_carburant_cbg` | idem | CPT | EXISTANTE |
| Cuve | C, M | `stockages_carburant.insert/update` (ecran) | `fuel` | LOG | ECRITURE DIRECTE |
| Pneu | C | `creer_carcasse_pneu`, `enregistrer_pneu` | pneus | LOG, MNT | EXISTANTE |
| | M | FPM -> `monter_pneu`, `demonter_pneu`, `permuter_pneu` ; FPN -> `inspecter_pneu_detail` | pneus | mecanicien (R), MNT (V) | EXISTANTE |
| | CE | `annuler_operation_pneu` (derniere operation), `corriger_caracteristiques_pneu` | pneus | MNT | EXISTANTE |
| | A | `reformer_pneu` (motif) | pneus | MNT | EXISTANTE |
| Article, depot | C, M | `stock_items.insert/update`, `warehouses.insert` (ecran) | `stock` | LOG | ECRITURE DIRECTE |
| Mouvement de stock | C | fiches FRE, FST, FRS, FTR -> `mouvement_stock` a la validation | `stock` | magasinier (R), LOG (V) | EXISTANTE |
| | A | `annuler_mouvement_stock` (contre-mouvement) | `stock` | LOG | EXISTANTE |
| | V (inventaire) | FINV -> `inventorier_stock` | `stock` | LOG | EXISTANTE |
| Demande d'approvisionnement | C, V | `enregistrer_demande_approvisionnement`, `traiter_demande_approvisionnement` | `purchases` | tout demandeur, LOG | EXISTANTE |
| Bon de commande | C, M | `enregistrer_bon_commande`, `soumettre_bon_commande` | `purchases` ecriture | LOG | EXISTANTE |
| | V | `decider_bon_commande` (separation, delegation) | `purchases` approbation | DG | EXISTANTE |
| | A | `annuler_bon_commande`, `solder_bon_commande` (motif) | `purchases` | LOG | EXISTANTE |
| Reception | C | `receptionner_bon_commande` | `stock` ecriture | magasinier | EXISTANTE |
| | A | `annuler_reception` (motif) | `stock` | LOG | EXISTANTE |
| Fournisseur | C, M | `enregistrer_fournisseur`, `enregistrer_contact_fournisseur` | `purchases` | LOG | EXISTANTE |
| | A, CE | `suspendre_fournisseur`, `reactiver_fournisseur` | `purchases` | LOG | EXISTANTE |

## 5. Gestion et performance

| Objet | Action | Fonction serveur | Droit | Roles | Etat |
|---|---|---|---|---|---|
| Contrat | C, M | `contrats.insert/update` (ecran `Contrats/Formulaires`) ; journal `journal_contrats` | `contracts` ecriture | CTR | ECRITURE DIRECTE ; A CREER : fonction serveur (argent, revue independante) |
| | CE | `creer_avenant`, `controler_date_avenant`, `modifier_tarif_par_avenant` | `contracts` | CTR | EXISTANTE |
| | A | `supprimer_element_contrat` | `contracts` | CTR | EXISTANTE (A VERIFIER : conforme a « aucune suppression physique ») |
| Tarif | C, M | `modifier_tarif_par_avenant` (versionne) | `contracts` | CTR | EXISTANTE |
| Clause | C, M, A | `definir_clause`, `desactiver_clause` | `contracts` | CTR | EXISTANTE |
| | C (calcul) | `calculer_clauses` | `contracts` | CTR | EXISTANTE |
| | V | `decider_clause` (separation) | `contracts` approbation | DG | EXISTANTE |
| Reconciliation | C | `ouvrir_reconciliation` (base recu) | `invoices` ecriture | CTR | EXISTANTE |
| | M | `actualiser_reconciliation` | `invoices` | CTR | EXISTANTE |
| | V (ligne) | `decider_ligne_reconciliation` (facturable, exclue ; separation) | `invoices` approbation | CTR | EXISTANTE |
| | V (cloture) | `cloturer_reconciliation` | `invoices` | CTR | EXISTANTE |
| | A | - | - | - | NON APPLICABLE apres cloture (avoir) ; A CREER avant cloture si besoin |
| Facture client | C | `generer_facture` | `invoices` ecriture | CTR | EXISTANTE |
| | M | `recalculer_facture` (brouillon) | `invoices` | CTR | EXISTANTE |
| | V | `avancer_facture` (a_signer, signee par director seul, emise) | `invoices` + role director | CTR, DG | EXISTANTE |
| | CE | `creer_avoir` (meme circuit) | `invoices` | CTR, DG | EXISTANTE |
| | A | `avancer_facture(..., annuler)` avant emission ; `rouvrir_clauses_facture_annulee` | `invoices` | CTR | EXISTANTE |
| | L | `dossier_financier`, `facture_cbg_donnees` | `invoices` ou `contracts` | CTR, CPT, DG | EXISTANTE |
| Encaissement | C | `enregistrer_encaissement` | `invoices` ecriture | CPT, CTR | EXISTANTE |
| | CE, A | - | - | - | A CREER (annulation motivee d'un encaissement mal saisi) |
| Relance | C | `relancer` | `invoices` | CPT, CTR | EXISTANTE |
| Creance | L | `etat_creances` | `invoices` ou `contracts` | CPT, DG | EXISTANTE |
| Facture fournisseur | C, M | `saisir_facture_fournisseur` | `contracts` | CTR | EXISTANTE |
| | V | `controler_facture_fournisseur`, `notifier_ecart_fournisseur` | `contracts` ecriture | CTR | EXISTANTE |
| | CE | `enregistrer_regularisation` | `contracts` | CTR | EXISTANTE |
| Paiement fournisseur | C | `proposer_paiement` | `invoices` ecriture | CPT | EXISTANTE |
| | V | `decider_paiement` (autre personne) | `invoices` approbation | DG | EXISTANTE |
| | M | `enregistrer_execution_paiement` | `invoices` ecriture | CPT | EXISTANTE |
| | V (a posteriori) | `controler_paiement` (tiers) | `invoices` approbation | DG ou tiers | EXISTANTE |
| | A | `annuler_paiement` (avant execution, motif) | `invoices` | CPT | EXISTANTE |
| Cout, budget | C, A | `enregistrer_cout`, `annuler_cout`, `definir_budget`, `annuler_budget` | `costs` | CPT | EXISTANTE |
| Rapport fige | C | `figer_rapport`, `marquer_rapport_remis` | `reports` | OPS, CTR | EXISTANTE |
| Decompte de location | C, V | - | - | CTR | A CREER (modele `SIGTB_2.0_LOCATION_MODEL`, parametres a saisir) |

## 6. Gouvernance et supervision

| Objet | Action | Fonction serveur | Droit | Roles | Etat |
|---|---|---|---|---|---|
| Evenement terrain | C | `declarer_evenement_terrain`, `declarer_arrivee`, `declarer_pause` | tablette (`appareil_*`) | CHF | EXISTANTE |
| | V | `qualifier_evenement`, `rejeter_evenement`, `marquer_doublon_evenement`, `rattacher_evenement` | capacite qualifier | OPS | EXISTANTE |
| Dossier de controle | V, M | `qualifier_dossier`, `acquitter_dossier`, `affecter_dossier`, `demarrer_intervention_dossier`, `executer_action_dossier`, `resoudre_dossier` | capacites D-161 | OPS, FLT, MNT, DG | EXISTANTE |
| | V | `valider_dossier`, `refuser_resolution_dossier` (separation) | capacite valider | OPS, DG | EXISTANTE |
| | A | `rejeter_dossier`, `cloturer_dossier_sans_action` (motif) | capacites | OPS, DG | EXISTANTE |
| Regle de controle | C, M | `enregistrer_regle_controle`, `definir_priorite_controle`, `definir_capacite_centre` | administrateur | ADM | EXISTANTE |
| Alerte | CE, A | `prendre_en_compte_alerte`, `resoudre_alerte` | module de l'alerte | OPS | EXISTANTE |
| Notification | M | `marquer_notifications_lues` | compte | tous | EXISTANTE |
| Tache (vue unifiee) | L | `mes_validations` (partielle) | RLS | tous | EXISTANTE ; A COMPLETER (document 14, section 9) |
| Incident | C | FEV, FACC -> `declarer_incident` | `trips` | OPS, CHF | EXISTANTE |
| | M | `analyser_incident`, `ajouter_action_corrective` | `trips` | OPS | EXISTANTE |
| | V | `cloturer_incident`, `solder_action_corrective` | `trips` | OPS | EXISTANTE |
| Plan de prevention | C, V, A | `enregistrer_plan_prevention`, `signer_plan_prevention`, `annuler_plan_prevention` | `trips` approbation | OPS, DG | EXISTANTE |
| Document | C | `generer_document`, `generer_document_periode`, `generer_etat_mensuel_production` | ecriture du module du modele | chefs de module | EXISTANTE |
| | V | `signer_document`, `rattacher_document_signe`, `controler_document_retourne`, `archiver_document` | role de l'etape + lecture du module + site | chefs de module, DG | EXISTANTE |
| | CE | `corriger_document` (version suivante) | idem | chefs de module | EXISTANTE |
| | A | `annuler_document` | idem | chefs de module | EXISTANTE |
| | X | `document-pdf` (Edge, PDF serveur immuable, D-177), `reimprimer_document` (copie) | lecture du module | tous lecteurs | EXISTANTE |
| Modele, circuit | M | `definir_circuit_modele`, `retirer_etape_circuit` | administrateur | ADM | EXISTANTE |
| Cachet | C, M, A | `enregistrer_cachet`, `modifier_cachet`, `retirer_cachet`, `associer_piece_cachet` | administrateur | ADM | EXISTANTE |
| Indicateurs | L | `indicateurs_pilotage`, `command_center`, `tracabilite_indicateur`, `indicateurs_cycles` | selon domaine | DG, OPS | EXISTANTE |

## 7. Synthese des actions a creer (PROPOSITIONS)

| Ref | Objet | Fonction a creer | Justification | Decision a demander |
|---|---|---|---|---|
| C-1 | Distances de reference | fonction serveur journalisee | base de controle ecrite sans journal (revue 3.6) | Oui |
| C-2 | Contrats (en-tete) | fonction serveur | ecriture directe sur un objet financier | Oui |
| C-3 | Engins, chauffeurs, sites, organisations | fonctions journalisees | referentiels ecrits sans fonction | Oui, par lot |
| C-4 | Statut administratif de rotation | vue de lecture | P04-a | Oui |
| C-5 | Encaissement | annulation motivee par contre-ecriture | aucune correction possible aujourd'hui | Oui |
| C-6 | Reclamation CBG, lettre de relance, lettre de contestation Neemba | modeles documentaires | papiers manquants (revue 2.1, 2.2) | Oui |
| C-7 | Decompte de location | calcul serveur | modele specifie, non construit | Apres saisie des parametres par le proprietaire |
| C-8 | Journal des exports | journalisation | finances et positions (D-151) | Oui |
