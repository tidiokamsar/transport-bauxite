# 10. Catalogue des fiches et des documents

Groupe D. Etat constate sur `main` `ea79b53` (production `cb04383`), le 2026-11-22, par lecture de `supabase/migrations` (`fiches_catalogue`, `v_fiches_catalogue_actives`, `fiches_types_generiques`, `documents_modeles`, `documents_circuits`) et des decisions D-131 a D-146, D-170 a D-180. Le catalogue de reference est celui de D-144 (24 fiches) complete par FCBG maintenue (erratum de D-144, migration `20261201140000`) : 25 fiches actives.

## 1. Regles communes (decisions consignees)

| Regle | Source |
|---|---|
| Quatre gestes dans le module proprietaire : imprimer vierge ou preremplie (numero unique `<CODE>-AAAA-NNNNN`, code-barres Code 128), remplir sur papier, saisir avec scan, valider par une autre personne | D-138, D-170 |
| Rien ne compte avant validation : la saisie range les lignes (`fiches_lignes_generiques`), la validation applique chaque ligne par la fonction metier existante, en transaction | D-170 (4)(5) |
| Pas de registre global des fiches ; une fiche = une reference papier et ecran ; les etapes du voyage sont des sections de la FR | D-144 |
| Niveau T (terrain : saisisseur puis valideur) ou D (double controle) | D-144, `fiches_catalogue.niveau` |
| Familles documentaires : collecte (fiche T), controle (fiche D et controles), officiel (documents produits sans ressaisie) | `20261201140000` point 3 |
| Visa du chef du module pour la collecte et le controle ; officiel : chef du module puis DG avec cachet physique ; un cachet electronique interne par service ; pas de signature electronique qualifiee | D-137, D-141, D-144, D-175 |
| Corrections : ligne corrigee avec motif journalise ; document errone renvoye en correction puis `corriger_document` ; reimpression = copie identifiee | D-170, D-175, D-177 |
| PDF produit cote serveur, archive immuable, empreintes `hash_contenu` et `hash_final` | D-177 |
| Saisies directes retirees des ecrans au profit des fiches (fonctions serveur conservees) | D-180 (1) |

Circuits de visa des fiches par module (`20261201140000` lignes 376 a 383) : trips, planning, reports = `operations_manager` ; vehicles = `fleet_manager` ; maintenance = `maintenance_chief` ; fuel, stock, purchases = `logistician`.

## 2. Correspondance demandee -> fiche ou document

| Objet demande | Existe | Code (catalogue / modele) | Nature | Module proprietaire | Commentaire |
|---|---|---|---|---|---|
| Camion | Oui (fiche referentiel, pas papier) | `v_fiche_vehicule` | Fiche objet | vehicles | Charge utile et PTAC non distingues (R-01 du doc 09) |
| Conducteur | Oui (fiche referentiel) | `drivers`, `habilitations_chauffeur` | Fiche objet | drivers | - |
| Equipement (chargeuse, pelle) | Oui (meme registre que les camions) | `vehicles` categorie `loader`, `excavator` | Fiche objet | vehicles | Unite de facturation par engin dans le contrat (D-033) |
| Prise de poste | Partiel | Ouverture de poste par ecran (gardee, D-180) ; presence par FPR | Ecran + fiche T | planning | Pas de fiche d'ouverture ; D-144 exclut FSHIFT, FDEP |
| Shift | Oui (modele, pas fiche) | `work_shifts` | Objet web | planning | - |
| Affectation | Oui (decision, pas fiche) | `decider_affectation`, `decisions_dispatch` | Objet web | dispatch | D-144 exclut FTRAN ; la FR est preremplie depuis le Dispatch |
| Rotation | Oui | FR | Collecte T | trips | Operationnelle (D-138) |
| Chargement | Oui (section de la FR) | FR section etapes ; FP pour les heures de l'engin | Section | trips | D-144 : pas de FCH |
| Ticket | Oui | Numero du ticket sur la FR ; FCBG releve de l'agent KOGON ; releve officiel CBG importe | Section + collecte T | trips | Pesee officielle CBG, KOGON ne re-pese pas (D-081, D-145) |
| Rapprochement | Oui | CONTROLE-PESEE (controle) ; ETAT-CBG (officiel) | Documents | trips | Reconciliation = decompte CBG (F-05) |
| Incident | Oui | FEV categorie incident (FINC desactivee) | Collecte T | reports | - |
| Panne | Oui | FIMM cause panne | Collecte T | maintenance | Bloque le dispatch (D-025, D-039) |
| Intervention | Oui | FM demande a Neemba (D) ; FRET remise en service (D) ; DEM-INTERV (officiel) | Controle | maintenance | - |
| Ordre de travail | Non (pas de fiche) | `maintenance_orders` numero OT | Objet web | maintenance | MANQUANT si l'atelier KOGON travaille sur papier (HYPOTHESE a confirmer) |
| Carburant | Oui | FCL, FC, FJC, FTC ; BR-CARB (controle) | Controle D | fuel | FC operationnelle (D-140) |
| Pneu | Oui | FPN (T), FPM (D) | Collecte, controle | maintenance | - |
| Inspection | Oui | FAV (engin), FPN (pneu) ; `programmes_inspection`, `constats_inspection` | Collecte T | vehicles, maintenance | - |
| HSE | Oui | FEV (T), FACC (D) | Collecte, controle | reports | - |
| Reception | Oui | FRE (magasin), FCL (carburant) | Controle D | stock, fuel | - |
| Demande d'achat | Oui | FDEM (T) ; DEM-APPRO | Collecte | purchases | - |
| Bon de commande | Oui | BON-CMD (officiel) | Officiel | purchases | Devise absente (D-175) |
| Bon d'entree | Oui | FRE | Controle D | stock | - |
| Bon de sortie | Oui | FST | Controle D | stock | Sortie vers un ordre de travail : FST, retour : FRS |
| Decompte | Partiel | Reconciliation CBG + FACT-CBG ; aucun modele « decompte » Neemba | Objet web + officiel | invoices | Le decompte Neemba est le controle de facture (R-10) |
| Controle facture | Oui | `controler_facture_fournisseur` ; ETAT-NEEMBA (officiel) | Objet web + officiel | maintenance, invoices | Non conforme sur l'unite horaire (doc 09 R-10) |
| Validation | Oui (geste, pas fiche) | `valider_fiche`, `mes_validations` | Geste | tous | D-144 exclut FVALID |

## 3. Fiches de collecte et de controle (25 actives)

Champs : liste resumee ; la source de verite est le gabarit (`v_fiches_gabarits`, `fiches_catalogue.champs`). Etat catalogue = `fiches_catalogue.etat_integration` (auto-declare par migration). Statut d'audit = constat du groupe D.

| Code | Libelle | Niv. | Module | Champs principaux | Calculs a la validation | Pieces | Visa | Fonction metier appliquee | Lien au dossier | Etat catalogue | Statut d'audit |
|---|---|---|---|---|---|---|---|---|---|---|---|
| FR | Rotation camion | T | trips | voyage prerempli, etapes horodatees (heures lues), km depart et arrivee, numero du ticket CBG | km parcourus ; voyage avance par `avancer_voyage` | scan de la feuille | operations_manager | cycle voyage, releves km | dossier de rotation (`dossier_rotation`) | operationnel | EXISTANT ET FONCTIONNEL (test 71) |
| FER | Ecart de rotation | D | trips | voyage, nature (temps, km, pesee, trajet), constat, valeurs lues | aucun en place ; decision motivee tracee | aucune | operations_manager | fonction de ligne D-179 | dossier de rotation | operationnel | A TESTER |
| FCBG | Releve de pesee de l'agent KOGON | T | trips | agent, site, poste, numero du ticket, heure, camion, brut, tare, net | source 2 du rapprochement | feuille signee | operations_manager | releve terrain KOGON (D-081, D-145) | dossier de pesee (`dossier_pesee`) | operationnel | A TESTER |
| FCS | Cloture et passation de poste | T | planning | poste, bilan, evenements, passation | bilan fige du poste | PV signe | operations_manager | `cloturer_poste` | rapport de shift, PV-POSTE | operationnel | A TESTER |
| FPR | Feuille de presence du poste | T | planning | poste, personne, fonction, arrivee, depart, absence, remplacement | aucun (presence lue, jamais deduite) | feuille signee par le chef de poste | operations_manager | presences (D-174) | poste | operationnel | A TESTER |
| FP | Pointage des engins | T | vehicles | engin, index debut et fin, heures productives (facultatif), arrets | heures moteur = index fin - debut (colonne generee) | scan | fleet_manager (circuit vehicles) | `pointages_engins` | controle Neemba, decompte heures | operationnel | EXISTANT MAIS INCOMPLET (heures productives facultatives) |
| FKM | Releve kilometrique hors rotation | T | trips | camion, compteur, contexte | distance entre releves | scan | operations_manager | releve de compteur (D-043) | engin | operationnel | A TESTER |
| FCL | Livraison CBG et reception en cuve | D | fuel | cuve, livraison, litres mesures, prix du justificatif | ecart mesure / bon | bon de livraison CBG, facture CBG | logistician | reception puis decision (D-041, D-180 (2)) | livraison CBG, facture carburant | operationnel | A TESTER |
| FC | Distribution aux engins | D | fuel | engin, cuve, litres, index pompe | sortie de stock unique a la validation | scan | logistician | transaction + mouvement distribution | consommation par engin | operationnel | EXISTANT ET FONCTIONNEL (pilote D-140) |
| FJC | Inventaire de cuve | D | fuel | cuve, methode, volume mesure, moment | ecart registre ; ajustement si cuve ouverte | feuille de jaugeage | logistician | `decider_inventaire_carburant` | registre carburant, PV-INV | operationnel | A TESTER |
| FTC | Transfert entre cuves | D | fuel | cuves source et destination, litres, index | sortie + entree, jamais consommation | aucune | logistician | `decider_mouvement_carburant` | registre carburant | operationnel | A TESTER |
| FAV | Controle avant utilisation | T | vehicles | engin, checklist, habilitation du chauffeur | point bloquant = engin bloque | scan | fleet_manager | controle avant depart (D-054) | engin, dispatch | operationnel | A TESTER (valideurs `maintenance_chief`, `mechanic` refuses, D-180 (3)) |
| FPN | Inspection pneumatique | T | maintenance | pneu, position, profondeur de sculpture | usure, seuils pneus (D-141) | scan | maintenance_chief | inspection pneu (D-052) | cycle du pneu | operationnel | A TESTER |
| FPM | Mouvement de pneu | D | maintenance | pneu, mouvement, engin, position, km ou heures | position occupee refusee | reference du pneu | maintenance_chief | montage, demontage, permutation | cycle du pneu, couts pneus | operationnel | A TESTER |
| FIMM | Immobilisation | T | maintenance | engin, cause, debut, imputation | heures d'immobilisation | scan | maintenance_chief | `declarer_immobilisation` | etat Neemba, disponibilite | operationnel | A TESTER |
| FM | Demande d'intervention a Neemba | D | maintenance | engin, immobilisation, nature | delai de prise en charge | DEM-INTERV | maintenance_chief | `demander_intervention_loueur` | etat Neemba | operationnel | A TESTER |
| FRET | Remise en service | D | maintenance | engin, intervention, essais | cloture de l'immobilisation | scan | maintenance_chief | remise en service validee (D-049, D-143) | etat Neemba | operationnel | A TESTER |
| FEV | Constat d'evenement | T | reports | categorie (securite, incident, environnement, observation), lieu, moment, description, gravite | aucun ; complete par action corrective | photo si disponible | operations_manager | `declarer_incident` | dossier HSE | operationnel | A TESTER |
| FACC | Rapport d'accident | D | reports | accident, personnes, engins, circonstances | aucun | photos, constat | operations_manager | incidents HSE (D-054) | dossier HSE | operationnel | A TESTER |
| FDEM | Demande de materiel | T | purchases | articles, quantites, motif | aucun | aucune | logistician | `enregistrer_bon_commande` puis `soumettre_bon_commande` | bon de commande | operationnel | A TESTER |
| FRE | Reception de commande | D | stock | bon de commande, articles, quantites recues | reste a recevoir | bon de livraison | logistician | `receptionner_bon_commande` | BON-CMD, ORDRE-PAIE | operationnel | A TESTER |
| FST | Sortie de stock | D | stock | article, quantite, destination (engin, OT) | stock disponible | aucune | logistician | sortie magasin (D-044) | OT, couts | operationnel | A TESTER |
| FRS | Retour en stock | D | stock | article, quantite, sortie d'origine, etat | rattachement a la sortie | aucune | logistician | retour magasin | OT | operationnel | A TESTER |
| FTR | Transfert entre magasins | D | stock | article, depots source et destination | stock disponible | aucune | logistician | transfert magasin | registre magasin | operationnel | A TESTER |
| FINV | Inventaire de magasin | D | stock | magasin, article, quantite comptee | ecart registre par `inventorier_stock` | feuille de comptage | logistician | `inventorier_stock` | PV-INV | operationnel | A TESTER |

Codes historiques desactives, jamais supprimes : FCB-L (remplacee par FCL), FSEC, FINC, FENV (fusionnees dans FEV) ; types anterieurs conserves pour l'historique (`20261201140000` points 1.3 et 2).

## 3 bis. Signatures, validations et formats (ajout de la relecture du 2026-11-23)

Regles communes, verifiees dans le code :

| Aspect | Regle | Preuve |
|---|---|---|
| Format papier | A4, orientation portrait ou paysage fixee par modele (`documents_modeles.orientation`) | `20261129090000_documents_moteur.sql` l. 18 ; `supabase/functions/document-pdf/composer.ts` l. 348 |
| Identification | numero unique `<CODE>-AAAA-NNNNN` imprime avec code-barres Code 128 (jeu B), relu au scan lors de la saisie | `src/components/Fiches/socle/code128.ts` ; D-138 |
| Production | PDF compose cote serveur, archive immuable, empreintes `hash_contenu` et `hash_final` ; reimpression = copie identifiee | D-177 |
| Signatures sur papier (fiche T) | signature manuscrite de celui qui remplit (chauffeur, agent, pompiste) et visa du chef de poste ou du chef de module sur la feuille ; la feuille scannee devient piece jointe | D-138, D-144 ; colonne « Pieces » de la section 3 |
| Validation a l'ecran (fiche T) | saisie par l'agent, validation par une autre personne ; la fonction metier n'est appliquee qu'a la validation | `valider_fiche`, `separation_violee` ; D-170 (4)(5) |
| Validation a l'ecran (fiche D) | double controle : saisie, controle des ecarts (`controler_fiche`), validation par une personne distincte du saisisseur | D-144, `fiches_catalogue.niveau` |
| Documents officiels | visa du chef du module, puis DG avec cachet physique du service ; aucun auteur ne signe son propre document ; pas de signature electronique qualifiee | D-137, D-141, D-175 |

Correspondance des 26 objets demandes (section 2) avec ces exigences. Champs, calculs et pieces des fiches papier : section 3 ; des documents : section 4.

| Objet | Support | Champs essentiels, calculs, pieces | Signatures | Validation | Format |
|---|---|---|---|---|---|
| Camion | fiche objet `v_fiche_vehicule` | immatriculation, categorie, propriete, contrat, tare validee, capacite, configuration pneus ; tare applicable a la date ; pieces : documents d'engin en pieces jointes | aucune | tare par l'administrateur (`valider_tare`) ; identite : fonction journalisee a creer (ecriture directe aujourd'hui) | page ecran, export |
| Conducteur | fiche objet `drivers`, `habilitations_chauffeur` | identite, code chauffeur (D-157), habilitations et echeances ; pieces : permis, habilitations | note d'information GPS signee (FD-09, a creer) | habilitation horodatee (`horodater_habilitation`) | page ecran |
| Equipement | fiche objet `vehicles` (chargeuse, pelle) | comme le camion, plus compteur horaire et unite de facturation du contrat (D-033) ; heures par FP | aucune | comme le camion | page ecran |
| Prise de poste | ecran d'ouverture + FPR | responsable, consignes recues, presences ; presents et absents comptes, jamais deduits | chef de poste sur la FPR | FPR validee par une autre personne | FPR A4 |
| Shift | objet `work_shifts` | horaires types | aucune | administrateur | page ecran |
| Affectation | decision `decider_affectation` | engin, chauffeur, chargeuse, motif d'ecart a la recommandation | aucune (decideur trace) | controles bloquants serveur | page ecran |
| Rotation | FR | section 3 | chauffeur et chef de poste sur la feuille | FR validee par une autre personne | FR A4 |
| Chargement | section de la FR ; FP pour l'engin | section 3 | idem FR, FP | idem | A4 |
| Ticket | numero sur la FR ; FCBG ; releve CBG importe | brut, tare, net ; net recalcule (P05) ; pieces : scan du ticket, feuille FCBG | agent KOGON sur la FCBG | FCBG validee ; releve annule seulement par une autre personne | FCBG A4 ; releve CSV |
| Rapprochement | CONTROLE-PESEE, ETAT-CBG | section 4 | visa du chef d'exploitation ; DG avec cachet pour ETAT-CBG | circuit documentaire fige | PDF A4 |
| Incident | FEV categorie incident | section 3 | declarant sur la feuille | FEV validee | A4 |
| Panne | FIMM cause panne | section 3 | declarant | FIMM validee (engin bloque) | A4 |
| Intervention | FM, FRET, DEM-INTERV | sections 3 et 4 | technicien Neemba sur la FRET | FRET validee par une autre personne | A4, PDF |
| Ordre de travail | objet `maintenance_orders` | numero OT, engin, travaux ; pas de fiche papier | aucune | transitions en ecriture directe aujourd'hui (doc 07 section 4) | page ecran ; fiche papier MANQUANT si besoin (FD-06) |
| Carburant | FCL, FC, FJC, FTC ; BR-CARB | section 3 | livreur et receptionnaire (FCL), beneficiaire (FC) | double controle (fiches D) | A4 |
| Pneu | FPN, FPM | section 3 | inspecteur, monteur | FPN validee ; FPM double controle | A4 |
| Inspection | FAV, FPN | section 3 | chauffeur ou inspecteur | validee ; valideurs FAV a arbitrer (FD-08) | A4 |
| HSE | FEV, FACC | section 3 | declarant, temoins (FACC) | FACC double controle | A4 |
| Reception | FRE, FCL | section 3 | receptionnaire | double controle | A4 |
| Demande d'achat | FDEM, DEM-APPRO | sections 3 et 4 | demandeur | validee, puis circuit DEM-APPRO | A4, PDF |
| Bon de commande | BON-CMD | section 4 ; devise absente (D-175) | logisticien, comptable, DG avec cachet | circuit documentaire | PDF A4 |
| Bon d'entree | FRE | section 3 | receptionnaire | double controle | A4 |
| Bon de sortie | FST | section 3 | magasinier et beneficiaire | double controle | A4 |
| Decompte | reconciliation CBG + FACT-CBG ; decompte Neemba a creer (FD-05) | tonnage retenu x tarif de la version applicable ; aucun tarif saisi a ce jour (a parametrer) | comptable puis DG avec cachet | decision par ligne, cloture | PDF A4 |
| Controle facture | `controler_facture_fournisseur` ; ETAT-NEEMBA | heures validees x tarif dans l'unite du tarif ; ecart par ligne | chef de maintenance puis DG avec cachet | controle trace (`controle_par`) | PDF A4 |
| Validation | geste `valider_fiche`, `mes_validations` | sans objet | sans objet | separation des taches | sans objet |

## 4. Documents de controle et officiels

| Code modele | Libelle | Famille | Module | Source des donnees | Circuit | Cachet | Statut d'audit |
|---|---|---|---|---|---|---|---|
| CONTROLE-PESEE | Controle de pesee et de rapprochement | controle | trips | rapprochement des pesees | operations_manager (visa) | non | EXISTANT ET FONCTIONNEL (test 78) |
| BR-CARB | Bon de reception de carburant | controle | fuel | reception carburant | logistician | non | A TESTER |
| DEM-APPRO | Demande d'approvisionnement | controle | purchases | demande d'achat | logistician | non | A TESTER |
| PV-POSTE | Proces-verbal de cloture de poste | controle | planning | poste clos | operations_manager | non | A TESTER |
| DEM-INTERV | Demande d'intervention au loueur | officiel | maintenance | intervention loueur | maintenance_chief | selon circuit | A TESTER |
| ETAT-CBG | Etat des tickets CBG rapproches | officiel | trips | reconciliation | operations_manager puis director | physique | EXISTANT ET FONCTIONNEL (test 78) |
| RAPPORT-PROD | Rapport de production (v2) | officiel | reports | voyages valides | operations_manager puis director | physique | DOUBLON (avec RAPPORT-JOUR et ETAT-MENS-PROD, a arbitrer) |
| RAPPORT-JOUR | Rapport journalier de production | officiel | reports | `rapport_journalier_donnees` : rotations ACCEPTED/CLOSED, trois tonnages, engins pointes valides, immobilisations, evenements des postes clos | operations_manager puis director | physique (D-175) | A TESTER |
| ETAT-MENS-PROD | Etat mensuel de production | officiel | trips | `etat_mensuel_production_donnees` (D-146) | operations_manager puis director | physique | A TESTER |
| ETAT-PROD-MOIS | Etat mensuel de production (D-144) | officiel | reports | aucune (inactif, D-175) | operations_manager puis director | physique | DOUBLON |
| FACT-CBG | Facture CBG | officiel | invoices | facture emise, lignes et rotations de la reconciliation cloturee | accountant puis director | physique | A TESTER |
| PV-INV | PV d'inventaire magasin ou cuve | officiel | stock | FINV validee ou inventaire de cuve valide ; sans valorisation | logistician puis accountant | aucun | A TESTER |
| BON-CMD | Bon de commande | officiel | purchases | bon soumis a solde | logistician, accountant, director | physique (D-175) | A TESTER |
| ORDRE-PAIE | Ordre de paiement | officiel | purchases | bon a payer rapproche (facture loueur controlee, ou commande et receptions) | logistician, accountant, director | physique (D-175) | A TESTER |
| ETAT-NEEMBA | Etat contradictoire Neemba | officiel | maintenance | engins loues, heures validees, immobilisations, interventions, factures controlees | maintenance_chief puis director | physique (D-175) | A TESTER |

## 5. Manques et arbitrages

| Id | Manque | Classe | Prio | Condition |
|---|---|---|---|---|
| FD-01 | Un seul etat mensuel de production : fusionner ETAT-MENS-PROD, ETAT-PROD-MOIS et RAPPORT-PROD v2 | FUSIONNER | P0 | Arbitrage coordination |
| FD-02 | Heures productives obligatoires sur la FP pour les engins factures a l'heure | CORRIGER | P0 | Definition contractuelle |
| FD-03 | Seuil d'ecart net CBG / net SIGTB a saisir (D-151) | CORRIGER | P0 | Valeur du proprietaire |
| FD-04 | Tests de bout en bout des 20 fiches au moteur generique | CREER (tests) | P0 pour FER, FCBG ; P1 pour les autres | Levee de D-093 / D-097 par le proprietaire, ou rejeu J1 et J2 |
| FD-05 | Decompte Neemba officiel distinct de l'etat contradictoire (si le contrat l'exige) | CREER | P1 | Contrat Neemba |
| FD-06 | Fiche papier d'ordre de travail atelier | CREER si besoin terrain demontre | P2 | Observation terrain |
| FD-07 | Facture d'achat fournisseur et rapprochement a trois voies | CREER | P1 | - |
| FD-08 | Droits de validation FAV pour `maintenance_chief` et `mechanic` | CORRIGER (decision) | P1 | Point ouvert de D-180 (3) |
| FD-09 | Note d'information GPS signee par le chauffeur (D-151) : document a prevoir | CREER | P2 | Cadre legal guineen a fournir |
