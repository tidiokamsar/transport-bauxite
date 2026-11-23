# 08. Modele fonctionnel cible

Groupe C. Base : CDC directeur section 3.4 (source unique de verite), `docs/SIGTB_2.0_CHAINE_INTEGREE.md` (un seul module proprietaire par domaine, lectures sans copie), decisions D-088, D-120 a D-130, D-137, D-144. Ce document propose une organisation ; il ne modifie aucune regle consignee. Les points nouveaux sont marques PROPOSITION.

## 1. Organisation en piliers

Les cinq piliers du mandat sont repris, avec deux ajustements (PROPOSITION P08-a) : un **socle commun** sous les piliers (referentiels et moteurs partages par tous), et le **HSE** place en gouvernance (il traite le risque et l'evenement, il ne produit pas de tonnage). Decision a demander : valider cette structure comme base du menu (groupe E) et de l'architecture (groupe F).

```mermaid
flowchart TB
  subgraph P1["1. Exploitation et production"]
    PL["Planification"] --- PO["Postes et shifts"] --- DI["Dispatch"] --- VO["Voyages et rotations"] --- KM["Kilometrage"] --- PE["Pesee CBG"] --- PR["Production consolidee"]
  end
  subgraph P2["2. Ressources et actifs"]
    FL["Flotte et tares"] --- CH["Chauffeurs et habilitations"] --- MA["Maintenance et Neemba"] --- CA["Carburant"] --- PN["Pneus"] --- ST["Stocks"] --- AC["Achats et fournisseurs"] --- MG["Moyens generaux"]
  end
  subgraph P3["3. Gestion et performance"]
    CO["Contrats et tarifs"] --- RE["Reconciliation et facturation CBG"] --- RC["Recouvrement"] --- CF["Controle factures Neemba"] --- PA["Paiements fournisseurs"] --- CB["Couts et budgets"] --- RP["Rapports"]
  end
  subgraph P4["4. Gouvernance et supervision"]
    CC["Centre de controle"] --- TA["Centre de taches (vue)"] --- NO["Notifications"] --- HS["HSE"] --- DO["Documents officiels"] --- PI["Centre de pilotage"]
  end
  subgraph P5["5. Intelligence et mobilite"]
    GP["Localisation (tablette)"] --- CY["Cycles et files"] --- JU["Jumeau numerique"] --- RO["Recommandation et simulation"] --- MO["Application terrain"]
  end
  subgraph S0["Socle commun"]
    ORG["Organisation, sites, zones, routes"] --- USR["Utilisateurs, droits, delegations"] --- FI["Socle des fiches (4 gestes)"] --- MD["Moteur documentaire"] --- PJ["Pieces jointes"] --- AP["Appareils"]
  end
  P1 --> P3
  P2 --> P3
  P1 --> P4
  P2 --> P4
  P3 --> P4
  P5 --> P1
  S0 --> P1
  S0 --> P2
  S0 --> P3
  S0 --> P4
  S0 --> P5
```

| Pilier | Finalite | Jalon | Modules (identifiant de droit) |
|---|---|---|---|
| Socle commun | Referentiels, droits, fiches, documents, pieces | J1 | `settings`, administration ; tables `organisations`, `sites`, `profiles`, `fiches_terrain`, `documents`, `pieces_jointes`, `iot_devices` |
| 1. Exploitation et production | Produire et prouver la rotation | J1 | `planning`, `trips` |
| 2. Ressources et actifs | Disposer des moyens et en connaitre le cout | J2 | `vehicles`, `drivers`, `maintenance`, `fuel`, `stock`, `purchases` |
| 3. Gestion et performance | Facturer, encaisser, controler, payer | J1 (CBG), J2 (couts) | `contracts`, `invoices`, `costs`, `reports` |
| 4. Gouvernance et supervision | Decider, valider, superviser | J3 | `dashboard`, centre de controle (capacites D-161), HSE (sous `trips`, D-054) |
| 5. Intelligence et mobilite | Observer et recommander, jamais decider | Extensions (section 9 de CLAUDE.md, D-150, D-190) | `gps_tracking`, `geofencing`, `iot` |

## 2. Matrice de propriete des donnees

Regle : un seul module ecrit l'objet, par ses fonctions serveur ; les autres lisent la table source ou une vue. Une copie est interdite sauf **instantane fige** explicitement decide (colonne « Copie admise »).

| Objet | Module proprietaire | Table source | Ecriture (fonctions) | Consommateurs | Copie admise | Interdiction de copie / constat |
|---|---|---|---|---|---|---|
| Organisation | Socle (administration) | `societe` (ligne unique), `organisations` | administrateur | Documents (en-tete), Contrats, Cachets | Raison sociale figee dans `documents.donnees` a l'emission | Aucune autre table de raison sociale |
| Utilisateurs et droits | Socle (administration) | `profiles`, `role_permissions`, `droits_utilisateur`, delegations (`20261121140000`) | `definir_droit_module`, `deleguer_droit`, `definir_site_compte` | Tous | Nom et role du signataire figes dans le PDF (D-177) | Adresse courriel lue a l'envoi dans `auth.users`, jamais recopiee (D-161) |
| Sites | Socle | `sites` | administrateur | Tous (perimetre `site_permis`) | Non | - |
| Zones | Socle (Sites et infrastructures) | `infrastructures_site` (vue `v_zones_site`, D-158), `infrastructures_site_versions`, `fermetures_site` ; `geofence_zones` (Bolt) n'est plus une source : lue seulement par le code mort, a archiver (doc 07 T2 ; correction de la relecture du 2026-11-23) | `enregistrer_zone_site`, `changer_statut_zone_site` | Dispatch (site ferme), Cycles, Centre de controle | Instantane de zone versionne | Pas de zone dans les modules consommateurs |
| Pistes et routes | Socle (Sites et infrastructures) | `infrastructures_site` (types `route`, `troncon`), `distances_reference` | `enregistrer_zone_site` ; distances de reference : ecriture directe depuis l'ecran (revue 3.6) | Kilometrage, Dispatch, Contrats | Distance de reference figee dans `distances_voyage` a la decision (D-043) | Ecriture directe de `distances_reference` : PROPOSITION fonction serveur journalisee |
| Equipements (chargeuses, pelle) | Flotte | `vehicles` | fonctions flotte (D-062) | Dispatch (`loader_vehicle_id`), Maintenance, Contrats, Carburant | Non | - |
| Camions | Flotte | `vehicles` | idem | Tous | Non | `vehicles.current_km` (heritee) concurrence `releves_compteur` ; `vehicles.contrat_id` a confronter au dossier contractuel : A VERIFIER |
| Conducteurs | Chauffeurs | `drivers`, `habilitations_chauffeur`, `employees` (RH) | fonctions chauffeurs (D-051), code chauffeur (D-157) | Dispatch, Postes, Tablette, HSE | Non | Deux registres de personnes (`drivers`, `employees`) : relation a verifier (groupe A) |
| Tares | Flotte (proposition) ; validation administrateur | `tare_references` | `proposer_tare`, `valider_tare`, `retirer_tare` | Dispatch (controle), Pesee (net SIGTB) | Oui : `trips.tare_reference_tonnes` fige a la rotation (D-095) | `trips.tare_weight` (heritee) n'est pas une source |
| Capacites | Flotte | `vehicles.capacity_tonnes` | fonctions flotte | Dispatch (besoin du shift), Recommandation | Non | La capacite ne remplace jamais la tare (CDC directeur 12) |
| Affectations | Dispatch | `trips.vehicle_id`, `driver_id`, `loader_vehicle_id` (courant) + `decisions_dispatch` (historique) ; `postes_equipe` (equipe du poste) | `affecter_voyage`, `decider_affectation`, `affecter_en_groupe`, `affecter_au_poste` | Voyages, Fiches (FR preremplie), Tablette, Cycles | Non | Equipe du poste et affectation au voyage : deux objets distincts, a ne pas fusionner |
| Shifts | Postes | `work_shifts` (modele), `postes` (instance), `plans_shift` | `definir_shift`, `planifier_poste`, `ouvrir_poste`, `cloturer_shift`, `confirmer_plan_shift` | Dispatch, Planification, Production | Bilan fige a la cloture | Le filtre du Dispatch n'est jamais un shift actif (D-087) |
| Rotations | Voyages et rotations | `trips`, `trip_events` | `creer_voyage`, `avancer_voyage`, `enchainer_voyage`, `suspendre_voyage` | Tous | Non | Aucun module ne cree de copie du voyage (D-088) |
| Evenements | Selon la source : Voyages (`trip_events`), Centre de controle (`evenements_operationnels`, `dossiers_controle`), Localisation (`evenements_geographiques`), Postes (`postes_evenements`) | idem | fonctions de chaque source | Centre de controle, Pilotage | Non | La vue `v_journal_voyage` lit sans recopier |
| Positions GPS | Localisation | `positions_gps` | `appareil_envoyer_positions`, `ingest_gps_data` | Cycles, Jumeau, Supervision, Centre de controle | Agregats conserves apres purge (D-151) | Jamais d'interpolation ; lecture limitee (D-151) |
| Tickets CBG | Pesee CBG | Officiel : `releves_cbg`, `releves_cbg_lignes`, `tickets_pesee_cbg` + `rectifications_tickets_pesee_cbg` ; declare : `releves_terrain_kogon` | `importer_releve_cbg_v2`, `rattacher_ticket_cbg`, `rectifier_ticket_pesee_cbg`, `saisir_fiche_pesee_agent` | Rapprochement, Reconciliation, Facture, Production | Oui : valeurs figees dans `rapprochements_pesee` (immuable) et `reconciliation_lignes` (figee a la cloture) | `trips.gross_weight`, `net_weight`, `load_weight` (heritees) ne sont pas des sources |
| Carburant | Carburant | `stockages_carburant`, `livraisons_carburant_cbg`, `mouvements_carburant`, `inventaires_carburant`, `factures_carburant_cbg` | fonctions D-041, fiches FCL, FC, FJC, FTC | Couts, Pilotage, Maintenance (L/h) | Non | `fuel_stocks` heritee en lecture seule (D-041) |
| Pneus | Pneus | `tires`, `pneus_operations` | fonctions D-052, D-091 ; FPN, FPM | Maintenance, Couts, Flotte | `tires` = cache recalcule depuis le journal | - |
| Stocks | Stocks | `stock_items`, `stock_movements`, `warehouses`, reservations | `mouvement_stock`, `inventorier_stock`, fiches de stock | Achats, Maintenance (OT), Couts | `stock_items.quantity_in_stock` cache illisible (D-086) | - |
| Interventions | Maintenance | `immobilisations`, `interventions_loueur`, ordres de travail | fonctions D-025, D-049, D-061 ; FIMM, FM, FRET | Flotte (statut), Dispatch, Contrats (heures, penalites) | `vehicles.status` synchronise par la maintenance | Statut d'engin jamais saisi a la main hors fonctions |
| Contrats | Contrats | `contrats`, `contrat_versions`, `contrat_engagements`, `contrat_clauses`, `journal_contrats` | `creer_avenant`, `definir_clause` | Facturation, Controle Neemba, Dispatch (contrat applicable) | Version de contrat referencee par la facture | - |
| Tarifs | Contrats | `contrat_tarifs` (unite par engin, D-033) | `modifier_tarif_par_avenant` | Facturation, Controle Neemba | Taux fige sur la ligne de facture | Aucun tarif en dur (D-013) |
| Decomptes | Contrats (calcul) / Facturation (cote client) | Client : `reconciliations`, `reconciliation_lignes` ; clauses : `calculs_clauses` ; location : non construit (modele specifie) | `ouvrir_reconciliation`, `decider_ligne_reconciliation`, `calculer_clauses` | Facture, Pilotage | Tonnage facturable fige a la cloture | Un voyage dans une seule reconciliation (D-086) |
| Factures | Facturation (client) ; Controle fournisseurs (cout) | `factures`, `facture_lignes`, `factures_journal` ; `factures_fournisseur`, `factures_fournisseur_lignes` | `generer_facture`, `avancer_facture`, `creer_avoir` ; `saisir_facture_fournisseur`, `controler_facture_fournisseur` | Recouvrement, Paiements, Documents (FACT-CBG) | Donnees figees dans `documents.donnees` | Tables Bolt `invoices`, `invoice_items` hors circuit (D-029) |
| Creances | Recouvrement | Calcul : `etat_creances` sur `factures`, `encaissements`, avoirs, `relances` | `enregistrer_encaissement`, `relancer` | Pilotage, DG | Non (solde calcule a la lecture) | Solde jamais saisi (bloc 1, section 6) |
| Paiements | Paiements fournisseurs | `paiements_fournisseur` ; encaissements clients : `encaissements` | `proposer_paiement`, `decider_paiement`, `enregistrer_execution_paiement`, `controler_paiement` | Couts, Pilotage | Non | Table heritee `payments` non utilisee (D-055) |
| Incidents | HSE (droit `trips`, D-054) | `incidents`, `actions_correctives` | `declarer_incident`, `analyser_incident`, `cloturer_incident` | Centre de controle, Pilotage, Voyages | Non | Proprietaire de droit (`trips`) different du proprietaire metier (HSE) : PROPOSITION P12-a |
| Documents | Moteur documentaire (socle) ; contenu = module du modele | `documents_modeles`, `documents`, `documents_etapes`, `documents_signatures`, `documents_pdf` ; fiches : `fiches_terrain` | `generer_document`, `signer_document`, fiches : `imprimer_fiche`, `valider_fiche` | Tous | Donnees figees a la generation (empreinte) | Pas de registre global des fiches (D-137 point 4) |
| KPI | Pilotage (calcul) | Fonctions `indicateurs_pilotage`, `command_center`, `indicateurs_cycles` ; rapports figes (`20261118090000`) | Calcul a la lecture ; `figer_rapport` | DG, exploitation | Rapport fige (instantane date) | KPI sans periode, source, fiabilite et heure interdit (regle 5) |

## 3. Objets a proprietaire multiple ou a double source

| Objet | Sources concurrentes | Risque | Option recommandee |
|---|---|---|---|
| Numero de ticket cote KOGON | Ligne de FR, FCBG, `rattacher_ticket_cbg` (ecran `EtapeVoyage`) | Trois saisies du meme numero | Une source declaree (FCBG pour le poids, FR pour le numero), rattachement direct reserve a la correction motivee (PROPOSITION, revue 3.7 g) |
| Tonnage | `trips` (colonnes heritees), `tickets_pesee_cbg`, `releves_cbg_lignes`, `releves_terrain_kogon`, `rapprochements_pesee`, `reconciliation_lignes`, `trips.accepted_tonnage` | Lecture d'une colonne heritee comme source | Niveaux de verite (05, section 0) ; heritees declarees non sources |
| Kilometres | `releves_compteur` + `distances_voyage` (source), `trips.km_start`/`km_end` (lus par les engagements D-031), `vehicles.current_km` | Deux valeurs pour un meme engagement | Aligner D-031 sur les distances validees (deja prevu par D-043) |
| Tare | `tare_references`, `trips.tare_reference_tonnes` (instantane), `trips.tare_weight` (heritee), tare du ticket | Confusion tare ticket / tare SIGTB | Tare ticket conservee comme valeur CBG ; tare SIGTB seule base du net SIGTB |
| Statut d'engin | `vehicles.status` (cache), `immobilisations` (source), `vehicles.statut_admin` | Statut saisi a la main | Statut derive des fonctions seulement |
| Cloture du shift | FCS validee, cloture directe du Dispatch | Deux bilans | Une porte (PROPOSITION P02-a) |
| Signature de la facture CBG | `avancer_facture` (director), circuit FACT-CBG | Deux signatures | Une signature (PROPOSITION P11-a) |
| Incidents | Droit `trips` / module HSE | Gouvernance floue | Module `hse` (PROPOSITION P12-a) |
| Personnes | `drivers`, `employees`, `profiles` | Doublons d'identite | Cle de rattachement unique (groupe A) |

## 4. Flux entre modules

```mermaid
flowchart LR
  PL["Planification<br/>objectifs_production"] -->|objectif| DI["Dispatch<br/>decisions_dispatch"]
  PO["Postes<br/>postes"] -->|instance ouverte| DI
  FL["Flotte<br/>vehicles, tare_references"] -->|ressources, tare| DI
  CH["Chauffeurs<br/>drivers, habilitations"] -->|habilitation| DI
  MA["Maintenance<br/>immobilisations"] -->|indisponibilite| DI
  DI -->|affectation| VO["Voyages<br/>trips, trip_events"]
  VO -->|FR preremplie| FI["Fiches<br/>fiches_terrain"]
  FI -->|validee : compteurs, ticket| KM["Kilometrage<br/>releves_compteur, distances_voyage"]
  FI -->|validee : releve KOGON| PE["Pesee CBG<br/>releves_cbg, rapprochements_pesee"]
  CBG(["CBG"]) -->|releve CSV| PE
  PE -->|net CBG, anomalies| RE["Reconciliation<br/>reconciliations"]
  KM -->|km valides| RE
  RE -->|decision facturable| VO
  RE -->|tonnage fige| FA["Facturation<br/>factures"]
  CO["Contrats<br/>contrat_tarifs"] -->|tarif| FA
  FA -->|emise| RC["Recouvrement<br/>encaissements"]
  FA -->|donnees figees| DO["Documents<br/>documents"]
  FI -->|FP validee : heures| CN["Controle Neemba<br/>factures_fournisseur"]
  KM -->|km valides| CN
  MA -->|heures d'immobilisation| CN
  CO -->|tarif par engin| CN
  NEE(["Neemba"]) -->|facture| CN
  CN -->|conforme| PA["Paiements<br/>paiements_fournisseur"]
  AC["Achats<br/>purchase_orders"] -->|recu| ST["Stocks<br/>stock_movements"]
  AC -->|BC recu| PA
  CBG -->|livraison carburant| CA["Carburant<br/>mouvements_carburant"]
  CA -->|litres par engin| CT["Couts<br/>costs"]
  PN["Pneus<br/>pneus_operations"] -->|cout| CT
  ST -->|sorties| CT
  GP["Localisation<br/>positions_gps"] -.->|indices, jamais preuve seule| VO
  GP -.-> CC["Centre de controle<br/>dossiers_controle"]
  VO -->|evenements| CC
  MA --> CC
  CC -->|action humaine| MA
  CT --> PI["Pilotage<br/>indicateurs_pilotage"]
  RE --> PI
  VO --> PI
```

Regle des fleches : une fleche pleine est une lecture de la table source du module amont ou un appel de sa fonction serveur ; aucune n'est une copie, sauf les instantanes figes listes en section 2. Une fleche pointillee est un indice qui ne prouve rien seul (CDC directeur 10 : le GPS peut detecter une arrivee mais ne prouve pas un chargement).

## 5. Principes du modele cible

1. Un objet, un proprietaire, une porte d'ecriture ; les autres modules ouvrent la meme saisie (revue, changement 8).
2. Les fiches vivent dans leur module (D-138, D-144) ; aucun module « Fiches » transversal.
3. Les vues de dossier (`dossier_rotation`, `dossier_pesee`, `dossier_financier`) sont la lecture transversale, jamais une copie.
4. Le cycle physique (etat du voyage) et la validation administrative (fiche, rapprochement, decision) restent separes (D-138 point 7).
5. Les piliers 5 (intelligence) ne decident rien : ils alimentent des recommandations et des dossiers que l'humain traite (regle 4).
