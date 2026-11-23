# 06. Matrice RACI

Groupe C. R = realise, A = rend compte et decide (un seul A par etape), C = consulte, I = informe. Vide = non concerne.

## 1. Acteurs

| Code | Acteur | Source |
|---|---|---|
| ADM | `admin` | enum `user_role` (base de reference) |
| DG | `director` (Directeur General) | enum ; signature des factures (D-029), escalades (D-161) |
| OPS | `operations_manager` (chef d'exploitation, centre de controle) | enum ; visa trips, planning, reports (D-137) |
| CTR | `contract_manager` (charge de contrats et facturation) | `20261110230000` (D-026) |
| FLT | `fleet_manager` (chef de parc, dispatch) | enum ; visa vehicles (D-137) ; dispatch (D-161) |
| MNT | `maintenance_chief` | enum ; visa maintenance (D-137) |
| LOG | `logistician` | enum ; visa fuel, stock, purchases (D-137) |
| CPT | `accountant` (comptable) | enum ; visa invoices (D-137) |
| CHF | `driver` | enum ; tablette, code chauffeur (D-157) |
| NEE | Neemba (externe, sans compte) | D-022, D-049 |
| CBG | CBG (externe, sans compte) | D-037, D-081 |

Fonctions terrain sans role dans l'enum, rattachement **HYPOTHESE** a arbitrer (chaque compte doit avoir un role de l'enum) :

| Fonction | Rattachement suppose | Ce qui l'impose |
|---|---|---|
| Chef de poste | OPS (ou FLT) | ouvre et clot le poste, vise FR, FAV, FC |
| Agent de saisie | role du module de la fiche, droit d'ecriture seul | saisit les fiches, ne valide pas (separation) |
| Agent KOGON au pont | OPS ou role dedie a creer | FCBG (module trips) |
| Pompiste | LOG (droit d'ecriture fuel) | FCL, FC, FJC, FTC |
| Magasinier | LOG (droit d'ecriture stock) | FRE, FST, FRS, FTR, FINV |
| Mecanicien | MNT | FPN, FPM, FIMM |
| Responsable HSE | OPS (ecriture sous `trips`, D-054) | FEV, FACC, prevention |

Les droits reels viennent de `role_permissions` (D-012 : director <- manager, operations_manager et fleet_manager <- dispatcher, maintenance_chief <- mechanic ; contract_manager defini en `20261110230000`), surcharges par `droits_utilisateur` (D-036) et delegations (D-082). La matrice ci-dessous decrit la responsabilite metier, pas un droit technique ; les ecarts entre les deux sont listes en section 15.

## 2. P01 Planification et production

| Etape | ADM | DG | OPS | CTR | FLT | MNT | LOG | CPT | CHF | NEE | CBG |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Fixer l'objectif (`definir_objectif`) | | C | A/R | C | I | | | | | | |
| Ventiler par shift | | | A/R | | C | | | | | | |
| Cloturer la planification (causes) | | I | A/R | I | C | | | | | | |
| Consolider la production (lecture) | | I | A | R | I | | | I | | | |
| Rapport journalier RAPPORT-JOUR | | A (signe) | R (visa) | C | | | | | | | |
| Etat mensuel ETAT-MENS-PROD | | A (signe, cachet) | R (visa) | R (prepare) | | | | | | | I (destinataire) |

## 3. P02 Prise de poste et shift

| Etape | ADM | DG | OPS | CTR | FLT | MNT | LOG | CPT | CHF | NEE | CBG |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Definir les shifts types (`definir_shift`) | A/R | | C | | | | | | | | |
| Planifier, ouvrir le poste, passation | | | A/R (chef de poste) | | C | | | | I | | |
| Pointer la presence (FPR) | | | A | | R (saisie) | | | | I | | |
| Consigner les evenements | | | A/R | | R | C | | | | | |
| Clore le shift (FCS ou Dispatch) | | | R (chef de poste) | | R | | | | | | |
| Valider la cloture (`valider_cloture_poste`, autre personne) | | I | A | | | | | | | | |

Remarque : A est OPS pour la validation ; la cloture et la validation doivent etre deux personnes differentes (`separation_violee`). Si le chef de poste est aussi OPS, un second compte OPS est necessaire (HYPOTHESE sur l'effectif).

## 4. P03 Dispatch et affectation

| Etape | ADM | DG | OPS | CTR | FLT | MNT | LOG | CPT | CHF | NEE | CBG |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Parametres de recommandation (poids, D-164) | R | A | C | | C | | | | | | |
| Plan de shift (`confirmer_plan_shift`) | | | A | | R | | | | | | |
| Recommandation (systeme) | | | I | | I | | | | | | |
| Decider l'affectation (`decider_affectation`) | | | A | | R | C (dispo engins) | | | I | | |
| Derogation tare absente (motivee, journalisee) | C | | A | | R | | | | | | |
| Reaffecter, suspendre, reprendre | | | A | | R | | | | I | | |
| Imprimer les FR du poste | | | A | | R | | | | I | | |
| Enchainer la rotation suivante | | | A | | R | | | | I | | |
| Simulation (PROPOSITION, D-165) | | C | A/R | | R | | | | | | |

## 5. P04 Rotation de bout en bout

| Etape | ADM | DG | OPS | CTR | FLT | MNT | LOG | CPT | CHF | NEE | CBG |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Controle avant depart (FAV) | | | A (visa chef de poste) | | C | | | | R | | |
| Avancer les etapes (`avancer_voyage`) | | | A | | R | | | | R (tablette, declare) | | |
| Remplir la FR | | | A (visa chef de poste) | | | | | | R | | |
| Saisir la FR (agent de saisie) | | | A | | R | | | | | | |
| Valider la FR (`valider_fiche`, autre personne) | | | A/R | | | | | | | | |
| Verifier un evenement (`verifier_evenement_voyage`) | | | A | | R | | | | | | |
| Constater un ecart (FER) | | | A | R | R | | | | | | |
| Traiter l'ecart (`traiter_ecart_rotation`) | | | A/R | C | | | | | | | |
| Justifier l'absence de fiche | | | A | R | | | | | | | |
| Clore la rotation (`CLOSED`) | | | R | A | | | | I | | | |

## 6. P05 Pesee CBG et tonnage

| Etape | ADM | DG | OPS | CTR | FLT | MNT | LOG | CPT | CHF | NEE | CBG |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Pesee officielle, ticket | | | | | | | | | I | | A/R |
| Releve agent KOGON (FCBG) saisi | | | A | R | | | | | | | |
| Valider la FCBG (autre personne) | | | A/R | C | | | | | | | |
| Proposer la tare (`proposer_tare`) | | | | | A/R | | | | | | |
| Valider la tare (`valider_tare`, D-095) | A/R | I | | | C | | | | | | |
| Saisir la tolerance de pesee | A/R | C | C | C | | | | | | | |
| Importer le releve CBG (`importer_releve_cbg_v2`) | | | C | A/R | | | | | | | R (fournit) |
| Annuler un releve (autre personne, droit facturation) | | | | A | | | | R | | | |
| Rapprocher (`rapprocher_pesees`) | | | I | A/R | | | | | | | |
| Decider un ecart de releve ou une anomalie | | | R (rotation) | A | | | | C | | | C |
| Rectifier un ticket (autre utilisateur) | | | C | A/R | | | | | | | C |
| Reclamation a CBG (a produire) | | A (signe) | C | R | | | | | | | I |
| ETAT-CBG | | A (signe, cachet) | R (visa) | R (prepare) | | | | | | | I |

Ecart a la decision : D-081 fixe le droit trips pour l'import et le droit facturation pour l'annulation ; la revue (3.7 e) attribue l'import au charge de contrats et la decision d'ecart au chef d'exploitation. A est mis sur CTR ici ; arbitrage A2 (section 15).

## 7. P06 Flotte et equipement

| Etape | ADM | DG | OPS | CTR | FLT | MNT | LOG | CPT | CHF | NEE | CBG |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Creer, modifier un engin | C | | I | C (contrat) | A/R | C | | | | I | |
| Suspendre, reformer, remettre en service | | I | C | I | A/R | C | | | | I | |
| Habilitations chauffeur | | | C | | A/R | | | | I | | |
| Points de controle avant depart | A/R | | C | | C | | | | | | |
| Pointage horametre FP (saisie) | | | | | A | R (mecanicien) | | | | C | |
| Valider FP (autre personne) | | | | C | A/R | | | | | | |
| FKM hors rotation | | | | | A | R | | | | | |
| Tablettes et code chauffeur (D-152, D-157) | A/R | | C | | R (chef de parc) | | | | I | | |

## 8. P07 Maintenance et Neemba

| Etape | ADM | DG | OPS | CTR | FLT | MNT | LOG | CPT | CHF | NEE | CBG |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Declarer l'immobilisation (FIMM) | | | R (chef de poste) | | C | A | | | R | I | |
| Choisir l'imputation | | | C | C | | A/R | | | | C | |
| Demander l'intervention (FM) | | | I | | I | A/R | | | | I | |
| Intervenir, rapport | | | | | | C | | | | A/R | |
| Remise en service FRET (double signature) | | | I | | I | A (visa) | | | | R (signe) | |
| Valider la remise (`valider_remise_en_service`, autre personne) | | | I | | I | A/R | | | | | |
| Etat contradictoire Neemba | | A (signe) | | C | C | R (visa) | | | | C (contresigne papier) | |
| Ordres de travail internes | | | | | C | A/R | C (pieces) | | | | |

## 9. P08 Carburant

| Etape | ADM | DG | OPS | CTR | FLT | MNT | LOG | CPT | CHF | NEE | CBG |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Livrer, emettre le bon | | | | | | | I | | | | A/R |
| Enregistrer la livraison (quantite, prix du document) | | | | | | | A/R | C | | | |
| Reception en cuve FCL (pompiste) | | | | | | | A | | | | R (livreur) |
| Valider la FCL (decision) | | | | | | | A/R | | | | |
| Distribution FC | | | C | | | | A | | R (signe) | | |
| Valider la FC (sortie) | | | | | | | A/R | | | | |
| Inventaire FJC, transfert FTC | | | | | | | A/R | C | | | |
| Lever la separation saisie / decision (`carburant_validation_separee`) | A/R | C | | | | | C | | | | |
| Controler la facture carburant CBG | | I | | C | | | C | A/R | | | |
| PV d'inventaire de cuve | | | | | | | R (visa) | A (visa) | | | |

## 10. P09 Pneumatiques

| Etape | ADM | DG | OPS | CTR | FLT | MNT | LOG | CPT | CHF | NEE | CBG |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Configurations de positions, seuils | A/R | | | | C | C | | | | | |
| Creer la carcasse, entree en stock | | | | | | C | A/R | | | | |
| Inspection FPN | | | | | C | A | | | | | |
| Mouvement FPM (montage, demontage, permutation) | | | | | C | A | | | | | |
| Valider FPN, FPM (autre personne) | | | | | | A/R | | | | | |
| Intervention, rechapage, reforme | | I | | | C | A/R | C | | | | |

R terrain : mecanicien (rattache MNT, HYPOTHESE).

## 11. P10 Stocks, achats, fournisseurs

| Etape | ADM | DG | OPS | CTR | FLT | MNT | LOG | CPT | CHF | NEE | CBG |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Referentiel fournisseurs, evaluation | | | | C | | | A/R | C | | | |
| Demande FDEM | | | R | | R | R | A | | | | |
| Consultation, offres | | C | | | | | A/R | C | | | |
| Bon de commande (preparer, soumettre) | | | | | | | A/R | C | | | |
| Approuver le BC (autre personne, delegation possible) | | A/R | | | | | | C | | | |
| Reception FRE | | | | | | | A (magasinier R) | I | | | |
| Sortie FST, retour FRS, transfert FTR | | | | | | R (demandeur) | A | | | | |
| Inventaire FINV, PV-INV | | | | | | | R (visa) | A (visa) | | | |

Remarque : l'approbation du BC suit le droit `has_module_approve('purchases')` ; D-144 met le BC officiel au circuit logisticien, comptable, DG.

## 12. P11 Contrats, decomptes, facturation, encaissements, paiements

| Etape | ADM | DG | OPS | CTR | FLT | MNT | LOG | CPT | CHF | NEE | CBG |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Dossier contractuel, avenant, tarif par engin | | A (approuve, droit contracts) | C | R | C | C | | C | | C | C |
| Regle du retour a vide facturable (par contrat) | | A | C | R | | | | | | | C |
| Calculer, decider les clauses (penalites) | | A (approbation) | | R | | C | | C | | I | |
| Ouvrir, actualiser la reconciliation | | | C | A/R | | | | I | | | |
| Decider chaque ligne (facturable, exclue) | | C | C | A/R | | | | C | | | |
| Cloturer la reconciliation | | I | | A/R | | | | I | | | |
| Generer la facture, soumettre | | | | A/R | | | | C | | | |
| Signer la facture (director seul) | | A/R | | I | | | | I | | | |
| Emettre (numero) | | C | | A/R | | | | I | | | I |
| FACT-CBG (visa comptable, DG cachet) | | A | | C | | | | R | | | I |
| Avoir (meme circuit) | | A | | R | | | | C | | | I |
| Encaissement, relance | | I | | R | | | | A | | | C |
| Saisir et controler la facture Neemba | | I | | A/R | C | C | | C | | C | |
| Notifier l'ecart, regulariser | | C | | A/R | | | | C | | I | |
| Proposer un paiement | | | | R | | | | A/R | | | |
| Approuver le paiement (autre personne) | | A/R | | | | | | | | | |
| Saisir l'execution (releve bancaire) | | | | | | | | A/R | | | |
| Controle a posteriori (tiers) | | A | | | | | | R (si non proposant) | | | |

Ecart a la decision : D-029 attribue facture et reconciliation au charge de contrats (fiche de poste) ; la revue 2.1 attribue la preparation de la facture au comptable ; D-137 met le visa `invoices` au comptable. Les droits `invoices` sont accordes a CTR (ecriture) et a CPT ; arbitrage A3.

## 13. P12 HSE

| Etape | ADM | DG | OPS | CTR | FLT | MNT | LOG | CPT | CHF | NEE | CBG |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Declarer (FEV, tablette) | | | A | | R | R | R | | R | I | |
| Qualifier le dossier (centre de controle) | | I | A/R | | C | | | | | | |
| Accident FACC (double controle) | | I | A | | C | C | | | R | C | |
| Analyser, actions correctives | | C | A/R | | C | C | | | | | |
| Valider un dossier critique (tiers) | | A/R | R (si non auteur) | | | | | | | | |
| Plan de prevention (entreprise exterieure) | | A (signe) | R | | | C | | | | C | |
| Regles de controle, priorites | A/R | C | C | | | | | | | | |

## 14. P13 Documents

| Etape | ADM | DG | OPS | CTR | FLT | MNT | LOG | CPT | CHF | NEE | CBG |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Modeles et circuits (`definir_circuit_modele`) | A/R | C | C | C | C | C | C | C | | | |
| Cachets (D-141) | A/R | C | | | | | | | | | |
| Imprimer une fiche | | | R | R | R | R | R | | | | |
| Valider une fiche (autre personne) | | | A (son module) | A | A | A | A | | | | |
| Generer un document (droit d'ecriture du module) | | | R | R | R | R | R | R | | | |
| Visa du chef de module | | | A (trips, planning, reports) | | A (vehicles) | A (maintenance) | A (fuel, stock, purchases) | A (invoices) | | | |
| Signature et cachet officiel | | A/R | | | | | | | | | |
| Rattacher le retour papier | | | R | R | R | R | R | R | | | |
| Controler le retour (autre que celui qui rattache) | | | A | A | A | A | A | A | | | |
| Archiver | | | R | R | R | R | R | R | | | |

Le A d'une etape documentaire est le chef du module du modele ; la ligne est donc indexee par module (D-137 point 2).

## 15. Ecarts RACI et arbitrages

| Ref | Constat | Option recommandee | Decision a demander |
|---|---|---|---|
| A1 | Fonctions terrain sans role (section 1) | Garder l'enum ; rattacher chaque fonction a un role existant avec droits par utilisateur (D-036) | Valider le tableau de rattachement |
| A2 | Import et decision des ecarts de pesee : droit trips (D-081) contre responsabilite CTR (revue) | CTR importe et rapproche ; OPS decide les ecarts portant sur une rotation | Confirmer la repartition |
| A3 | Preparation de la facture : CTR (D-029) ou CPT (revue, D-137 visa) | CTR prepare, CPT vise le document, DG signe | Confirmer |
| A4 | Validation des distances sous droit `contracts` (D-043, `valider_distance_voyage`) alors que la FR, validee par OPS, applique les compteurs | OPS valide la FR ; CTR valide la distance facturable | Confirmer les deux niveaux |
| A5 | Separation cloture / validation du poste avec un seul OPS | Second compte OPS ou delegation (D-082) | Effectif a confirmer |
| A6 | Incidents ecrits sous `trips` | Module de droits `hse` (PROPOSITION P12-a) | Creer le module |
