# 34. Matrice de couverture et de preuves

Referentiel central : Exigence -> Processus (doc 05) -> Module -> Objet metier -> Table -> API -> Page cible (doc 20) -> Action -> Permission -> Test -> Preuve / etat. Les routes sont celles proposees par le doc 20 (cibles, non encore en place). Les numeros de test sont les fichiers `supabase/tests/database/NN_*.test.sql`. "A CREER" signale un element absent aujourd'hui.

Etat selon les six etats du bloc 1 (section 5) : D = developpe, T = teste, F = fusionne, P = deploye ; aucun element n'est Utilisable ni Valide (aucune donnee reelle, aucun PV).

## J1. Recette

| Exigence | Proc. | Module | Objet | Table | API | Page cible | Action | Permission | Test | Etat / preuve |
|---|---|---|---|---|---|---|---|---|---|---|
| Objectif de production versionne | P01 | Planification | Objectif | `objectifs_production` | `definir_objectif`, `annuler_objectif` | `/operations/planification` | Definir, annuler | `planning` ecriture | 10, 46 | P ; doc 09 E-01 |
| Realisation contre objectif sur le tonnage retenu | P01 | Planification | Realisation | `v_realisation_objectifs` | lecture | `/pilotage` | Lire | `planning` lecture | A CREER (T1) | Ecart : formule differente du pilotage (doc 04) |
| Shift et poste ouverts, passes, clotures | P02 | Postes | Poste | `postes`, `journal_shifts` | `definir_shift`, `changer_etat_poste` | `/admin/shifts`, `/operations/postes` | Ouvrir, passer, cloturer par FCS | `planning` / administration | 31, 61 | P ; deux portes de cloture (T1) |
| Affectation decidee par l'humain sous contraintes | P03 | Dispatch | Decision | `decisions_dispatch` | `decider_affectation` | `/operations/dispatch/shift/:instance` | Decider | `dispatch` ecriture | 11, 49, 65 | P |
| Recommandation deterministe | P03 | Dispatch | Recommandation | `recommandations_dispatch` | `recommander_affectations` | idem | Proposer | `dispatch` lecture | 86 | P ; test 86 a realigner (doc 09 E-08) |
| Cycle du voyage controle et journal immuable | P04 | Voyages | Voyage | `trips`, `trip_events` | `creer_voyage`, `avancer_voyage` | `/operations/voyages/:id` | Creer, avancer | `trips` ecriture | 09 | P |
| Rotation saisie par fiche FR (quatre gestes) | P04 | Voyages | Fiche FR | `fiches_terrain`, `fiches_rotations_lignes` | `creer_fiche_metier`, `saisir_ligne_fiche` | `/operations/fiches/:id/:action` | Imprimer, saisir, valider | `trips` ; validateur different | 14, 71 | P |
| Statut administratif de la rotation | P04 | Voyages | Rotation | A CREER `v_rotations_statut` | lecture | `/operations/voyages` | Filtrer | `trips` lecture | A CREER | MANQUANT (T3, KD-06) |
| Releves kilometriques | P04 | Voyages | Releve | `releves_kilometriques` | fonctions de releve | `/operations/kilometrage` | Saisir, valider | `trips` | 27 | P ; double porte avec FR (T1) |
| Ticket CBG importe ou saisi une seule fois | P05 | Pesee | Ticket | `tickets_pesee_cbg`, releves CBG | import du releve, fiche FCBG | `/operations/pesee` | Importer, rattacher, rectifier | `contracts` / `trips` | 33 | P ; cinq portes (T1, KD-04) |
| Tonnage net SIGTB | P05 | Pesee | Tonnage | `trips` | `calcul_net_sigtb` | `/operations/voyages/:id` | Calculer | lecture | 51 | P (D-155) |
| Tare historisee et validee par une autre personne | P05 | Flotte | Tare | tares de reference | `valider_tare` | `/flotte/engins/:id` | Proposer, valider | `fleet` | A CREER (C-04) | Separation absente |
| Rapprochement et reconciliation | P05 | Facturation | Reconciliation | tables de reconciliation (D-029) | fonctions de reconciliation | `/finance/rapprochements` | Rapprocher, arbitrer | `contracts` | 15, 62, 70 | P |
| Facture CBG numerotee, signee une fois | P11 | Facturation | Facture | `factures`, `facture_lignes`, `factures_journal` | `generer_facture`, `avancer_facture` | `/finance/factures/:id/emettre` | Generer, viser, signer | director pour la signature | 15, 48, 70 | P ; double signature (T3, KD-03) ; tarif a la date d'operation (T1) |
| Encaissement et relance | P11 | Recouvrement | Encaissement | `encaissements` | fonctions de recouvrement (D-031) | `/finance/recouvrement` | Enregistrer, relancer | `invoices` | 18 | P |
| Piece justificative attachee | P13 | Socle | Piece | `pieces_jointes`, bucket `pieces` | `enregistrer_piece_jointe`, `confirmer_piece_jointe` | onglet Documents de chaque fiche | Joindre, annuler | droit du module | 64 | P |
| Document officiel vise et signe | P13 | Documents | Document | `documents`, `documents_etapes`, `documents_journal` | `generer_document`, `corriger_document`, `annuler_document` | onglet Documents | Generer, viser, signer | circuit par modele | 78 | P |

## J2. Couts

| Exigence | Proc. | Module | Objet | Table | API | Page cible | Action | Permission | Test | Etat / preuve |
|---|---|---|---|---|---|---|---|---|---|---|
| Pointage des engins (heures marche et productives) | P07 | Maintenance | Pointage | `pointages_engins` | fiche FP, `saisir_ligne_fiche` | `/flotte/engins/fiches/:action` | Saisir, valider | `maintenance` | 71, 77 | P ; heures productives facultatives (T1) |
| Immobilisation et remise en service | P07 | Maintenance | Immobilisation | `immobilisations` | `declarer_immobilisation`, `cloturer_immobilisation` | `/maintenance/immobilisations/:id/cloturer` | Declarer, cloturer | `maintenance` | 12, 32 | P |
| Controle de la facture Neemba | P07, P11 | Facturation | Facture fournisseur | `factures_fournisseur`, lignes | `controler_facture_fournisseur` | `/finance/factures-neemba` | Controler | `contracts` | 19, 21 | P ; heures de marche au lieu des heures productives (T1) |
| Carburant recu, distribue, inventorie | P08 | Carburant | Mouvement | `fuel_transactions`, `stockages_carburant` | fiches FC et livraisons | `/carburant/distribution`, `/carburant/livraisons`, `/carburant/cuves` | Recevoir, distribuer, inventorier | `fuel` | 16, 25, 52 | P ; double porte ecran et fiche FC (doc 07) |
| Pneu suivi individuellement | P09 | Pneus | Pneu | tables du module pneus (`docs/SIGTB_TIRES_DATA_MODEL.md`) | fonctions pneus | `/flotte/pneus` | Monter, permuter, deposer, inspecter | `tires` | 35, 72 | P |
| Achat jusqu'au stock | P10 | Achats | Commande, mouvement | `achats_journal`, `stock_movements` | circuit d'achat | `/achats/commandes`, `/achats/stocks` | Demander, commander, recevoir | `purchases`, `stock` | 28, 36 | P ; rapprochement commande, reception, facture absent (doc 11) |
| Cout par engin et par tonne | J2 | Couts | Imputation | A CREER | A CREER | `/finance/couts` | Calculer | `costs` | A CREER | MANQUANT (T5) |

## J3. Pilotage

| Exigence | Module | Table / vue | API | Page cible | Test | Etat |
|---|---|---|---|---|---|---|
| File unique de validations | Notifications | `notifications` | `mes_validations` | `/mon-travail` | 39 (a completer) | EXISTANT MAIS INCOMPLET (T3) |
| Centre de controle (dossiers, delais, escalade) | Pilotage | `dossiers_controle`, `regles_controle` | fonctions du cycle D-160 | `/pilotage` | 84 | P |
| Cycles et files d'attente | Pilotage | `cycles_rotations`, `indicateurs_cycles`, `files_attente` | D-162 | `/pilotage` | 85 | P ; sans donnees GPS |
| Etat de la flotte et positions | Flotte | `v_etats_flotte`, `v_dernieres_positions` | D-156, D-158 | carte commune | 81, 82 | P ; ecrans herites a rebrancher (C-06) |
| Evenements terrain | Operations | `evenements_operationnels` | `declarer_evenement_terrain` | `/operations/evenements/:id` | 83 | P |
| Simulation (etiquetee SIMULATED) | Dispatch | tables D-165 | D-165 | `/operations/dispatch/simulation` | 87 | P |

## Mobilite

| Exigence | Objet | Table | API | Client | Test | Etat |
|---|---|---|---|---|---|---|
| Appareil enregistre, jeton hache | Appareil | `iot_devices` | `appareil_*`, `X-SIGTB-Jeton` | Android | 80 | P |
| Saisie hors connexion idempotente | Operation | `sync_operations_autorisees` | `synchroniser_saisies_mobile`, `appareil_synchroniser` | PWA, Android | 75 | P ; jamais essaye sur tablette |
| Position GPS avec heure de capture et qualite | Position | `positions_gps` | `appareil_envoyer_positions` | Android | 81 | P |
| Note d'information geolocalisation | Note | `notes_information_geoloc` | `enregistrer_note_geolocalisation` | web | 80 | P ; texte a fournir |
