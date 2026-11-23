# 12. Tableaux de bord et indicateurs

Groupe D. Etat constate sur `main` `ea79b53` (production `cb04383`) le 2026-11-22. Aucun seuil numerique n'est fixe ici : tout seuil est « seuil a parametrer » (valeur du proprietaire ou du contrat, `contrat_engagements.seuil`, reglages `settings`).

## 1. Regles de tout indicateur

| Regle | Mise en oeuvre existante | Cible |
|---|---|---|
| Expose periode, source, fiabilite, heure de calcul | `indicateurs_pilotage` : domaine, valeur, unite, source, fiabilite (`mesure`, `partielle`, `sans_donnees`), periode, heure (D-057) ; `indicateurs_cycles` : fiabilite = part des rotations couvertes (D-162) | Generaliser a tout KPI, y compris ceux du tableau d'accueil |
| Ne calcule rien sans donnee fiable | Valeur NULL et raison ; domaine non lisible = `sans_donnees` (D-126) | Idem |
| Nature de la valeur | Non portee aujourd'hui | Ajouter un attribut : REEL (mesure validee), PROVISOIRE (non valide), ESTIME (GPS, D-033 : km a vide « estimes »), BUDGETE (`budgets`), CONTRACTUEL (`contrat_engagements`, `contrat_tarifs`) |
| Acces au detail | `tracabilite_indicateur` (D-126, D-130) | Chaque tuile ouvre la liste des dossiers (rotation, pesee, immobilisation, facture) qui la composent |
| Perimetre | SECURITY INVOKER ou `site_permis` | Idem |
| Positions | `v_dernieres_positions` qualifiees, jamais d'ancienne position affichee en direct (regle 5) | Le tableau d'accueil doit cesser de lire `vehicle_tracking` (doc 09 P-02) |

## 2. Catalogue des indicateurs

Statut : CALCULE (fonction existante, sous reserve de donnees) ; A CORRIGER ; NON CALCULABLE (donnee absente) ; A CREER (donnees presentes, calcul absent).

### 2.1 Production et transport

| Id | KPI | Definition | Formule | Source | Nature | Statut |
|---|---|---|---|---|---|---|
| K-01 | Tonnage retenu | Tonnage qui fonde la facturation | somme base reconciliation des lignes facturables ; CBG fait foi (D-096) ; hors reconciliation : accepte | `etat_mensuel_production_donnees`, `reconciliation_lignes` | REEL | CALCULE (dans le document seulement) ; A CORRIGER : exposer en KPI unique |
| K-02 | Tonnage documente | Net du releve CBG rapproche | somme net releve CBG, a defaut ticket effectif | `releves_cbg_lignes`, `v_tickets_pesee_cbg_effectifs` | REEL | CALCULE |
| K-03 | Tonnage declare | Releve terrain KOGON | somme releve courant | `v_releves_terrain_kogon_effectifs` | PROVISOIRE | CALCULE |
| K-04 | Tonnage provisoire | Rotations non validees | somme hors ACCEPTED/CLOSED | `consolidation_production`, `TonnageProvisoireRetenu.tsx` | PROVISOIRE | CALCULE |
| K-05 | Ecart net CBG / net SIGTB | Net CBG moins (brut CBG - tare SIGTB) | par ligne, compte au-dela du seuil | `v_tonnage_net_voyages` (D-155) | REEL | CALCULE ; seuil a parametrer |
| K-06 | Rotations terminees | Voyages ACCEPTED ou CLOSED | compte | `indicateurs_pilotage` (`rotations_terminees`) | REEL | CALCULE |
| K-07 | Rotations en cours | Voyages entre ASSIGNED et AT_DESTINATION | compte a l'instant | `indicateurs_pilotage` | REEL | CALCULE |
| K-08 | Realisation de l'objectif | Tonnage / objectif de la periode | K-01 / objectif ; sans objectif : `sans_donnees` | `v_realisation_objectifs` | REEL / BUDGETE | A CORRIGER (base tonnage a aligner sur K-01) |
| K-09 | Voyages livres sans ticket | Rotations livrees sans ticket CBG | compte | `v_voyages_livres_sans_ticket` | REEL | CALCULE |
| K-10 | Tickets non rapproches | Lignes de releve sans rotation, doublons, poids incoherent | compte par nature | `ecarts_releve_cbg` | REEL | CALCULE |
| K-11 | Km parcourus en charge | Distances validees des voyages livres | somme km valides | `v_distances_voyage` (D-043) | REEL | CALCULE |
| K-12 | Km a vide | Distance GPS du dechargement au chargement suivant | somme positions qualifiees | `indicateurs_cycles` (`km_vide`) | ESTIME, non facturable | CALCULE si GPS ; sinon NON CALCULABLE |
| K-13 | Km contractuellement eligibles | Km facturables selon le tarif de l'engin | K-11 (+ retour a vide si `km_retour_vide_facturable`) | `contrat_tarifs` | CONTRACTUEL | A CREER |

### 2.2 Cycle et attentes (onze phases de `catalogue_indicateurs_cycles`)

| Id | KPI | Formule | Source | Nature | Statut |
|---|---|---|---|---|---|
| K-20 | Temps de cycle | depart a l'arrivee suivante au chargement | `trip_events`, GPS, declarations | REEL ou ESTIME selon nature de borne | CALCULE |
| K-21 | Delai affectation-depart | depart - affectation | `trip_events` | REEL | CALCULE |
| K-22 | Temps d'approche | arrivee au chargement - depart | idem | REEL / ESTIME | CALCULE |
| K-23 | Attente au chargement | debut chargement - arrivee | idem | REEL | CALCULE |
| K-24 | Temps de chargement | charge - debut chargement | idem | REEL | CALCULE |
| K-25 | Transport charge | arrivee destination - charge | idem | REEL | CALCULE |
| K-26 | Attente a destination | debut dechargement - arrivee | idem | REEL | CALCULE |
| K-27 | Temps de dechargement | fin - debut dechargement | idem | REEL | CALCULE |
| K-28 | Temps de retour | arrivee au chargement suivante - fin dechargement | idem | REEL / ESTIME | CALCULE |
| K-29 | Files d'attente | camions dont la derniere transition est une entree en zone d'attente | `files_attente` | ESTIME (GPS) | CALCULE si GPS |

Une borne sans source rend la phase « inconnue », jamais estimee (D-162). Sans GPS ni declaration de tablette, seules les phases bornees par les etats du voyage sont mesurees.

### 2.3 Flotte, disponibilite, utilisation

| Id | KPI | Definition | Formule | Source | Nature | Statut |
|---|---|---|---|---|---|---|
| K-30 | Disponibilite mecanique (DM) | Part du temps ou l'engin n'est pas arrete pour cause technique | 1 - heures d'immobilisation cause technique (panne, attente de piece, accident) / heures requises du poste | `immobilisations` (cause, imputation), `postes` | REEL | A CREER : `fiabilite_engins` divise par les heures calendaires et compte toutes les causes |
| K-31 | Disponibilite operationnelle (DO) | Part du temps ou l'engin est utilisable (technique et non technique) | 1 - heures d'immobilisation toutes causes / heures requises | idem | REEL | A CORRIGER (base calendaire aujourd'hui) |
| K-32 | Disponibilite imputable au loueur | Arrets imputes au loueur | heures imputation `loueur` / heures requises | `immobilisations.imputation` | REEL | A CREER (heures loueur deja sommees dans `fiabilite_engins`) |
| K-33 | Utilisation (camion) | Temps en rotation / temps disponible | somme durees de cycle / (heures requises - arrets) | cycles, postes | REEL | A CREER |
| K-34 | Heures productives (engin de chargement) | Heures productives pointees validees | somme `heures_productives` fiches validees | `pointages_engins` | REEL | NON CALCULABLE tant que le champ est facultatif |
| K-35 | Heures moteur | index fin - index debut | `pointages_engins.heures_marche` | REEL | CALCULE |
| K-36 | Engins disponibles, immobilises | Etat a l'instant | `indicateurs_pilotage` (`engins_disponibles`, `engins_immobilises`) | REEL | CALCULE |
| K-37 | Ecart etat declare / etat GPS | Engin declare en service sans mouvement, ou l'inverse | `v_etats_flotte` | ESTIME | CALCULE si GPS |

### 2.4 Maintenance

| Id | KPI | Formule | Source | Nature | Statut |
|---|---|---|---|---|---|
| K-40 | MTTR | heures de panne / nombre de pannes | `fiabilite_engins` | REEL | CALCULE |
| K-41 | MTBF | heures de marche / nombre de pannes | `pointages_engins`, `immobilisations` | REEL | A CORRIGER (heures calendaires moins arrets aujourd'hui) |
| K-42 | Interventions Neemba en retard | intervention ouverte au-dela du delai contractuel | `interventions_loueur` | REEL / CONTRACTUEL | CALCULE ; delai a parametrer |
| K-43 | Part du preventif | heures ou nombre preventif / total | `maintenance_schedules`, `maintenance_orders` | REEL | NON CALCULABLE (preventif Neemba non saisi) |
| K-44 | Delai de remise en service | remise en service - debut immobilisation | `v_remises_service` | REEL | A CREER |

### 2.5 Carburant, pneus, stocks, achats

| Id | KPI | Formule | Source | Nature | Statut |
|---|---|---|---|---|---|
| K-50 | Litres distribues valides | somme distributions validees | `indicateurs_pilotage` (`litres_distribues`) | REEL | CALCULE |
| K-51 | L/km, L/h, L/t | litres / km valides, heures, K-01 | `consommation_carburant` | REEL | A CORRIGER (tonnage et validation, I7) |
| K-52 | Ecart d'inventaire de cuve | mesure - registre | `inventaires_carburant` | REEL | CALCULE |
| K-53 | Ecart livraison / reception | litres bon - litres mesures | FCL, `receptions_carburant` | REEL | CALCULE |
| K-54 | Cout pneu au km, a l'heure, a la tonne | couts pneus / denominateur | `v_pneus_indicateurs` | REEL | A CORRIGER (tonnage) |
| K-55 | Pneus a surveiller | sous seuil de sculpture ou inspection en retard | `v_pneus_a_surveiller`, reglages pneus | REEL | CALCULE ; seuils a parametrer |
| K-56 | Valeur du stock | quantite x prix de valorisation | `v_valorisation_stock` | REEL | CALCULE |
| K-57 | Ruptures et reservations | disponible <= 0, reserve | `v_stock_disponibilite` | REEL | CALCULE |
| K-58 | Bons a approuver, receptions en attente | compte | `indicateurs_pilotage` | REEL | CALCULE |

### 2.6 Finance et contrats

| Id | KPI | Definition | Formule | Source | Nature | Statut |
|---|---|---|---|---|---|---|
| K-60 | Revenus eligibles | Montant facturable a CBG sur la periode | tonnage retenu x tarif de la version applicable a la date de l'operation | `reconciliation_lignes`, `contrat_tarifs` | CONTRACTUEL | A CORRIGER (version prise a `periode_fin`, doc 09 F-04) |
| K-61 | Facture emise | Total des factures emises | somme TTC par devise | `factures` | REEL | CALCULE |
| K-62 | Creances et retards | solde non encaisse, factures en retard | `etat_creances` (`creances_solde`, `factures_en_retard`) | REEL | CALCULE |
| K-63 | Decompte Neemba attendu / facture | montant attendu - facture par engin | `factures_fournisseur_lignes.montant_attendu`, `ecart` | CONTRACTUEL / REEL | A CORRIGER (unite horaire) |
| K-64 | Reste a payer | par devise | `v_reste_a_payer` | REEL | CALCULE |
| K-65 | Execution budgetaire | engage / budget par nature et site | `v_suivi_budgets` | REEL / BUDGETE | CALCULE |
| K-66 | Cout par km | couts imputes a l'engin / km | doc 15 | REEL | NON CALCULABLE (imputation absente) |
| K-67 | Cout par heure productive | couts imputes / K-34 | doc 15 | REEL | NON CALCULABLE |
| K-68 | Cout par rotation | couts imputes / rotations terminees | doc 15 | REEL | NON CALCULABLE |
| K-69 | Cout par tonne | couts imputes / K-01, seulement si fiabilite = mesure | doc 15 ; aujourd'hui `indicateurs_exploitation` hors location et carburant | REEL | A CORRIGER |
| K-70 | Rentabilite par contrat | revenus eligibles - couts imputes, par devise | doc 15 | REEL | NON CALCULABLE |
| K-71 | Respect des engagements | realise contre seuil (minimum, maximum) | `realise_engagements`, `comparer_engagements` | CONTRACTUEL | A CORRIGER (definitions K-30, K-20) |

### 2.7 HSE, sites, qualite des donnees

| Id | KPI | Formule | Source | Nature | Statut |
|---|---|---|---|---|---|
| K-80 | Incidents, dont severes ou critiques | compte | `indicateurs_pilotage` (domaine HSE) | REEL | CALCULE |
| K-81 | Controles avant depart non conformes | compte | `controles_depart` | REEL | CALCULE |
| K-82 | Actions correctives en retard | compte | `v_actions_correctives_en_retard` | REEL | CALCULE |
| K-83 | Taux de frequence, taux de gravite | accidents avec arret x facteur / heures travaillees | presences FPR | REEL | NON CALCULABLE (aucune heure travaillee) |
| K-84 | Infrastructures fermees | zones et points fermes | `infrastructures_site` | REEL | CALCULE |
| K-85 | Fiches en attente de validation | par module et anciennete | `v_fiches_etats_visibles` | REEL | A CREER (agregat) |
| K-86 | Ecarts de fiche ouverts | compte | `v_fiches_ecarts_courants` | REEL | CALCULE |
| K-87 | Dossiers de controle ouverts, hors delai | compte | `v_file_controle` | REEL | CALCULE ; delais a parametrer |
| K-88 | Voyages sans tare | compte | `v_voyages_sans_tare` | REEL | CALCULE |
| K-89 | Couverture GPS | part des camions actifs avec position qualifiee recente | `files_attente` fiabilite, `v_etats_flotte` | REEL | CALCULE si tablette |

## 3. Tableaux de bord par direction

Chaque tableau : filtres site (perimetre), periode (jour, poste, semaine, mois), engin ou contrat quand pertinent ; frequence de rafraichissement = a la lecture (calcul a la demande), heure affichee ; seuils = seuil a parametrer ; action = lien vers le dossier ou la file de travail.

| Tableau | Objectif | Utilisateur | KPI | Action principale | Existant |
|---|---|---|---|---|---|
| DG | Piloter production, argent et risques sans tableur | director | K-01, K-08, K-60, K-61, K-62, K-64, K-65, K-70, K-30, K-80 | Ouvrir la facture, la creance, le contrat | Partiel : `CentrePilotageView`, `ChaineIntegree` |
| Operations | Tenir le plan du jour | operations_manager | K-06, K-07, K-08, K-09, K-20 a K-28, K-36, K-80 | Ouvrir la rotation, le poste | Partiel : Centre de pilotage, Cycles |
| Production | Tonnage par source | operations_manager, contract_manager | K-01 a K-05, K-08, K-11 | Ouvrir le dossier de pesee | Partiel : `TonnageProvisoireRetenu` |
| Dispatch | Affecter et debloquer | `fleet_manager`, `operations_manager` (pas de role `dispatcher` dans l'enum `user_role` ; correspondance D-012) | K-07, K-21, K-23, K-29, K-36, K-88 | Ouvrir la recommandation, l'affectation | Partiel : `indicateurs_dispatch`, Jumeau |
| Flotte | Disponibilite et etat | fleet_manager | K-30 a K-37 | Ouvrir l'engin, l'immobilisation | Partiel : Analyses flotte (non conforme) |
| Maintenance | Pannes, delais, preventif | maintenance_chief | K-40 a K-44, K-55 | Ouvrir l'immobilisation, l'intervention | Partiel : `situation_maintenance` |
| Neemba | Contrat de location | maintenance_chief, director | K-32, K-42, K-63, K-34 | Ouvrir l'etat contradictoire | Partiel : rapport loueur |
| Carburant | Stock et consommation | logistician | K-50 a K-53 | Ouvrir la cuve, l'inventaire | Partiel : Carburant |
| Pneus | Usure et couts | maintenance_chief | K-54, K-55 | Ouvrir le pneu | Partiel : Pneus |
| Stocks | Disponibilite et valeur | logistician | K-56, K-57 | Ouvrir l'article | Partiel |
| Achats | Cycle de commande | logistician, accountant | K-58, K-64 | Ouvrir le bon | Partiel |
| Finance | Creances, dettes, budgets | accountant, director | K-60 a K-65 | Ouvrir la facture, le bon a payer | Partiel : Facturation, Paiements, Finance |
| Contrats | Engagements et tarifs | contract_manager | K-60, K-63, K-71 | Ouvrir la version, la clause | Partiel : Contrats |
| HSE | Evenements et actions | a rattacher : aucun role HSE dans l'enum (HYPOTHESE, PROPOSITION P12-a du doc 05) ; `operations_manager` et `director` en attendant | K-80 a K-83 | Ouvrir l'evenement | Partiel |
| Sites | Infrastructures et capacites | operations_manager | K-84, K-29 | Ouvrir la zone | Partiel |
| Qualite des donnees | Fiches et dossiers en souffrance | administrateur, chefs de module | K-85 a K-89, K-09, K-10 | Ouvrir la fiche, le dossier | Partiel : centre de controle |

### 3.1 Fiche complete de chaque tableau (ajout de la relecture du 2026-11-23)

Regles valables pour tout indicateur des tableaux ci-dessus : la **frequence** est le calcul a la lecture (aucune valeur stockee hors rapports figes), l'heure de calcul et l'heure de la donnee la plus recente sont affichees ; tout **seuil** non consigne dans une decision est « a parametrer » (aucune valeur proposee) ; l'**acces au detail** passe par `tracabilite_indicateur` (D-126, D-130) vers les dossiers qui composent la valeur ; le **statut** reprend celui du catalogue (section 2).

| Tableau | Filtres | Periode par defaut | Seuils | Statut global | Acces au detail |
|---|---|---|---|---|---|
| DG | site, periode, contrat, devise | mois en cours | a parametrer (aucun seuil consigne) | Partiel ; K-70 NON CALCULABLE | facture, creance, reconciliation, contrat |
| Operations | site, poste, engin | poste en cours | delais de prise en charge des dossiers 15, 30, 60 min selon priorite (D-161, `20261203120000_centre_controle.sql`) ; autres a parametrer | Partiel | `dossier_rotation`, poste, dossier du centre de controle |
| Production | site, periode, source du tonnage, destination | jour et mois | ecart net CBG / net SIGTB : a saisir (D-151) | Partiel ; K-01 A CORRIGER | `dossier_pesee`, ligne de reconciliation |
| Dispatch | site, shift, engin, point de chargement | shift en cours | a parametrer | Partiel | recommandation, decision, engin |
| Flotte | site, categorie, engin | semaine | a parametrer | NON CONFORME AU METIER (disponibilite calendaire, doc 11) | engin, immobilisation |
| Maintenance | site, engin, imputation | mois | delai contractuel d'intervention : a saisir dans le contrat | Partiel | immobilisation, intervention |
| Neemba | contrat, engin, periode | mois facture | selon contrat (a saisir) | Partiel ; K-63 A CORRIGER | etat contradictoire, ligne de facture loueur |
| Carburant | site, cuve, engin | semaine | consommation et ecart d'inventaire : a parametrer | Partiel ; K-51 A CORRIGER | cuve, inventaire, distribution |
| Pneus | engin, position | mois | seuils pneus (D-141) | Partiel | pneu, operation |
| Stocks | depot, article | mois | seuils de reapprovisionnement : a parametrer | Partiel | article, mouvement |
| Achats | fournisseur, periode | mois | a parametrer | Partiel | bon de commande, reception |
| Finance | client, fournisseur, devise, periode | semaine | aucune conversion entre devises (D-125) ; anciennete des creances a parametrer | Partiel | facture, encaissement, bon a payer |
| Contrats | contrat, version, periode | mois | minimum et maximum des engagements de la version (`contrat_engagements`) | Partiel | version, clause, engagement |
| HSE | site, gravite, periode | mois | a parametrer | Partiel ; K-83 NON CALCULABLE | evenement, action corrective |
| Sites | site, zone | jour | regles d'alerte par zone (`infrastructures_site`) | Partiel | zone, fermeture |
| Qualite des donnees | site, module, anciennete | jour | delais D-161 pour les dossiers ; delai de validation des fiches a fixer | Partiel | fiche, dossier |

Correspondance entre la colonne « Nature » du catalogue et les niveaux de verite : doc 05, section 0 bis.

## 4. Command Center par vues

| Vue | Contenu | Chaque indicateur mene a | Etat |
|---|---|---|---|
| Direction | K-01, K-08, K-60, K-62, K-30, K-80, K-70 (quand calculable) | facture, reconciliation, creance, immobilisation, evenement | A CREER sur `command_center` |
| Operations | K-06, K-07, K-09, K-10, K-20, K-36, K-85 | rotation (`dossier_rotation`), pesee (`dossier_pesee`), fiche | Partiel (`ChaineIntegree`) |
| Dispatch | K-07, K-21, K-23, K-29, K-37, K-88 | recommandation, affectation, engin | Partiel (Dispatch, Jumeau) |

## 5. Indicateurs non calculables aujourd'hui

| KPI | Raison | Ce qui le debloque |
|---|---|---|
| K-34 heures productives, K-67 cout par heure productive | `heures_productives` facultatif sur la FP | Champ exige pour les engins factures a l'heure, definition contractuelle |
| K-30 DM, K-33 utilisation | Heures requises du poste non utilisees comme base ; causes non classees technique / non technique | Classement des causes, base = heures des postes |
| K-43 part du preventif | Plan preventif Neemba non saisi | Plan Neemba |
| K-66, K-68, K-69, K-70 couts unitaires et rentabilite | Aucune imputation des couts par engin, rotation ou contrat ; factures CBG non ventilees par site ; devises multiples (D-058) | Modele du doc 15 |
| K-83 TF/TG | Aucune heure travaillee | FPR validees, facteur de calcul a fixer |
| K-12, K-29, K-37, K-89 | Aucune tablette en service (D-190 : GPS de la tablette, pas de boitier) | Deploiement des tablettes |
| Tous les KPI | Production purgee : aucune donnee reelle (D-190) | Premiere saisie reelle |
