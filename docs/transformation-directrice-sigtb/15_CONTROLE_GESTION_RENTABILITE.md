# 15. Controle de gestion et rentabilite

Groupe D. Etat constate sur `main` `ea79b53` (production `cb04383`) le 2026-11-22. Aucun tarif, taux ni seuil n'est donne ici : aucun n'est consigne. Toute valeur manquante est listee en section 7.

## 1. Principes

| Principe | Source |
|---|---|
| Une operation passee garde la regle (version de contrat, tarif, unite) applicable a sa date | Demande du mandat ; `contrat_versions.date_effet` ; changement d'unite par avenant journalise (D-033) |
| Aucune addition ni conversion entre devises ; chaque agregat financier est donne par devise | D-125, D-058 |
| Un cout inconnu rend le total NULL et est compte (`couts_inconnus`) ; rien n'est estime | D-091 (pneus), D-057 |
| Une depense deja passee par le circuit achats n'est pas recomptee | `deja_compte_achats` (D-091), `costs.piece_reprise_*` (D-082) |
| Unite de facturation par engin, aucune unite figee | D-033 |
| Base du tonnage facturable : net CBG, sauf clause contraire | D-096, D-151 |
| Cout par tonne publie seulement si le tonnage est fiable (fiabilite `mesure`) | Regle 1 et 5 ; D-057 |

## 2. Modele de couts

| Poste de cout | Payeur | Piece source | Objet en base | Cle d'imputation native | Valorisation | Statut |
|---|---|---|---|---|---|---|
| Location des engins Neemba | KOGON | facture du loueur, controlee | `factures_fournisseur`, `factures_fournisseur_lignes` (`vehicle_id`, `montant_facture`, `montant_attendu`, `ecart`) | engin, periode, contrat | montant facture ; attendu = quantite x tarif de la version | EXISTANT MAIS INCOMPLET : attendu horaire calcule sur les heures moteur, pas les heures productives (doc 09 R-10) |
| Carburant fourni par CBG | KOGON (facture CBG) | bon de livraison, facture carburant CBG | `livraisons_carburant_cbg` (`prix_litre`, `montant`), `factures_carburant_cbg` | site, cuve | prix reel du justificatif | EXISTANT ET FONCTIONNEL a l'achat |
| Carburant consomme par engin | - | fiche FC validee | `mouvements_carburant` (distribution), `fuel_transactions` | engin, jour | CMUP de la cuve, par devise, au moment de la distribution (D-237, `cmup_carburant_mouvements`) ; devise exigee sur les livraisons CBG, inconnue sur les livraisons anterieures | IMPLEMENTE (branche D-237, non deploye) |
| Pneumatiques | KOGON | bon de commande, facture, saisie justifiee | `v_pneus_couts` (acquisition, reparation, rechapage, prestations, autres) | pneu, puis engin par montage | prix d'achat obligatoire avec source ; GNF | EXISTANT MAIS INCOMPLET (tonnage au net du ticket) |
| Maintenance a la charge de Neemba | Neemba | contrat | `interventions_loueur` (sans montant) | engin | sans cout pour KOGON, sauf clause | Conforme ; repartition contractuelle a confirmer |
| Maintenance a la charge de KOGON (pieces, main d'oeuvre) | KOGON | sortie de stock FST, OT, facture | `stock` (valorisation), `maintenance_orders.labor_cost` (sans devise), `costs` | engin, OT | stock valorise ; main d'oeuvre non valorisee de facon fiable | PARTIELLEMENT IMPLEMENTE |
| Achats divers | KOGON | bon de commande, reception | `purchase_orders`, `receptions_achat_lignes` | depot, article ; pas d'engin | prix commande ; devise du bon absente (D-175) | EXISTANT MAIS INCOMPLET |
| Couts directs saisis | KOGON | piece citee (numero CST) | `costs` (`vehicle_id`, `site_id`, `devise`, `category_id`) | engin, site, categorie | montant saisi | EXISTANT ET FONCTIONNEL |
| Personnel | KOGON | paie | `employees` (D-094) sans salaire | personne, poste | aucune | MANQUANT |
| Frais generaux, moyens generaux | KOGON | factures, biens | `v_biens`, `costs` | site | saisie | PARTIELLEMENT IMPLEMENTE |

## 3. Revenus

| Revenu | Piece | Objet | Regle | Statut |
|---|---|---|---|---|
| Transport facture a CBG | reconciliation cloturee, facture signee par le DG | `reconciliations`, `reconciliation_lignes`, `factures`, `facture_lignes` | tonnage retenu (ou km, heure selon le tarif de l'engin) x tarif ; lignes de clause (`calcul_clause_id`) ; avoir pour corriger | EXISTANT ET FONCTIONNEL ; version de tarif a corriger (section 5) |
| Encaissements | releve bancaire | `encaissements` | rattaches a la facture | EXISTANT ET FONCTIONNEL |
| Penalites et bonus contractuels | clauses | `contrat_clauses`, `calculs_clauses` | calcul par clause, decision tracee | EXISTANT MAIS INCOMPLET |

## 4. Imputation

### 4.1 Cles et disponibilite des denominateurs

| Cle | Denominateur | Source | Fiabilite actuelle |
|---|---|---|---|
| Engin | - | `vehicle_id` sur factures loueur, FC, montages pneus, costs, OT | Bonne sur les sources qui la portent ; absente sur achats divers |
| Kilometre | km valides des voyages livres | `v_distances_voyage`, `releves_compteur` (D-043) | Mesure si releves valides ; km a vide = estime GPS, jamais facturable (D-033, D-150) |
| Heure productive | heures productives pointees validees | `pointages_engins.heures_productives` | Insuffisante : champ facultatif |
| Heure moteur | index fin - debut | `pointages_engins.heures_marche` | Mesure |
| Rotation | rotations ACCEPTED ou CLOSED | `trips` | Mesure |
| Tonne | tonnage retenu | reconciliation, `etat_mensuel_production_donnees` | Mesure apres reconciliation ; provisoire avant |
| Contrat | - | `factures.contrat_id`, version applicable | Revenus : oui ; couts : aucune cle contrat sur `costs` ni sur les achats |
| Site | - | `site_id` | Bonne ; factures CBG non ventilees par site (D-058) |

### 4.2 Regles d'imputation cibles

| Poste | Vers l'engin | Vers la rotation | Vers le contrat | Vers la tonne |
|---|---|---|---|---|
| Location Neemba | ligne de facture par engin (directe) | au prorata de l'unite du tarif de l'engin : km valides (camion) ou heures productives (chargeuse) de chaque rotation | contrat de location de l'engin, puis contrat client servi par la rotation | via la rotation |
| Carburant | litres FC valides x prix de valorisation (methode a decider) | litres de l'engin repartis par km de la rotation (HYPOTHESE, a valider) | via la rotation | via la rotation |
| Pneus | montages (episodes) de l'engin | km de la rotation | via la rotation | via la rotation |
| Maintenance KOGON | sortie FST vers OT de l'engin, OT valorise | km ou heures de l'engin | via la rotation | via la rotation |
| Personnel | presences FPR x cout horaire (a fournir) | HYPOTHESE : non imputable a la rotation sans affectation horaire | site | site |
| Frais generaux | non impute a l'engin | non | cle de repartition a fixer par le proprietaire | non |

Chaque imputation garde la piece source, la regle et la date (meme exigence de tracabilite que `tracabilite_indicateur`). Une imputation n'est jamais saisie a la main : elle est calculee et rejouable.

## 5. Versions de tarifs et avenants

| Element | Existant | Ecart | Cible |
|---|---|---|---|
| Version du contrat | `contrat_versions` (`numero`, `date_effet`, `date_signature`) | - | Conserver |
| Tarif par engin, categorie ou unique | `contrat_tarifs` (`engin`, `categorie_materiel`, `unite`, `prix`, `km_retour_vide_facturable`) ; priorite engin > categorie > unique (D-033) | - | Conserver |
| Modification d'un tarif en vigueur | `modifier_tarif_par_avenant`, `garde_tarif_en_vigueur`, `journal_contrats` (D-079) | - | Conserver |
| Choix de la version a la facturation CBG | `generer_facture` : derniere version dont `date_effet <= periode_fin` | Une periode qui chevauche un avenant est facturee entierement au nouveau tarif | Ventiler chaque ligne par date d'operation (date du voyage) et par version ; une ligne de facture par version |
| Choix de la version au controle Neemba | `controler_facture_fournisseur` : idem `periode_fin` | Meme ecart | Meme regle |
| Choix de la version au dossier financier | `dossier_financier` : version a `date_emission` | Regle differente des deux precedentes | Regle unique : date d'operation |
| Changement d'unite d'un engin | avenant journalise (D-033) | - | Conserver ; l'unite applicable suit la version de la date d'operation |

## 6. Budgets, ecarts, rentabilite

| Element | Existant | Cible | Prio |
|---|---|---|---|
| Budget par nature de depense, site, devise, periode | `budgets` (revision par `remplace_id` et motif, annulation motivee), `definir_budget`, `annuler_budget` | Ajouter budget de production (tonnage, rotations) et budget par engin | P2 |
| Execution budgetaire | `v_suivi_budgets`, `v_depenses_budgetaires`, `imputations_budgetaires` | Ecart = engage - budget, par devise ; seuil d'alerte a parametrer | P2 |
| Ecart Neemba | `factures_fournisseur_lignes.ecart`, `rapport_loueur`, ETAT-NEEMBA | Ecart chiffre par engin dans l'unite du tarif, sur heures productives | P1 |
| Ecart carburant | inventaires de cuve (FJC), ecart livraison / mesure (FCL) | Ecart valorise par devise | P1 |
| Cout par engin | aucun | Somme des postes imputes par engin et par devise | P1 |
| Cout par km, heure productive, rotation, tonne | Cout direct par tonne livree hors location et carburant (`indicateurs_exploitation`) | Les quatre ratios, publies seulement si numerateur et denominateur sont de fiabilite `mesure` | P1 |
| Rentabilite par contrat | aucune (D-058) | Revenus eligibles - couts imputes, par contrat, periode et devise ; NULL si une devise manque de cout ou si un poste est inconnu | P2 |
| Rentabilite par site | aucune | Exige la ventilation des factures CBG par site | P3 |

Ordre de construction propose : (1) heures productives exigees et version par date ; (2) cout par engin ; (3) imputation a la rotation ; (4) ratios unitaires ; (5) rentabilite par contrat. Chaque etape depend de donnees reelles d'au moins une periode facturee (J1 utilisable).

## 7. Donnees a fournir par le proprietaire

| Donnee | Ecran ou objet ou la saisir | Debloque |
|---|---|---|
| Contrat CBG signe : versions, dates d'effet, tarifs par unite et par engin ou categorie, clauses, conditions de paiement, taxes, devise | Contrats > dossier contractuel (`contrat_versions`, `contrat_tarifs`, `contrat_clauses`) | Facturation J1, revenus eligibles |
| Contrat Neemba : tarifs par engin et unite, definition de l'heure productive eligible, delais d'intervention, franchise, minimum garanti, repartition de la maintenance | Contrats ; reglages du loueur | Controle de facture, ETAT-NEEMBA, decompte |
| Liste des engins loues avec propriete `loue` ou contrat de location | Flotte > fiche engin | Etat Neemba (D-175) |
| Tare de reference validee de chaque camion | Flotte > tare (D-095) | Net SIGTB, dispatch (tare obligatoire D-120) |
| Seuil d'ecart net CBG / net SIGTB | Reglages (D-151) | Validation des ecarts de pesee |
| Format et echantillon du releve CBG | Pesee > import | Rapprochement J1 |
| Methode de valorisation du carburant distribue : decidee (CMUP par cuve et par devise, D-237). Restent : valorisation du stock de depart d'une cuve deja pleine, nature HT ou TTC du prix du bon CBG, traitement de la facture carburant CBG (paiement ou compensation sur la facture transport) | Decision a consigner | Cout carburant par engin publie dans un total |
| Devise des pleins et des bons de commande | Decision a consigner | Agregats carburant et achats |
| Couts du personnel (cout horaire ou mensuel par fonction) si la rentabilite doit l'inclure | A creer (aucun ecran) | Cout complet, TF/TG via FPR |
| Cle de repartition des frais generaux | Decision a consigner | Rentabilite complete |
| Budgets de la periode (nature, site, devise) | Finance > budgets | Ecarts budgetaires |
| Plan comptable et comptes tiers retenus | Finance > plan comptable | Ecritures de gestion |
| Plan de maintenance preventive Neemba | Maintenance > plannings | Part du preventif |
| Seuils de pilotage (disponibilite, temps de cycle, attentes, stocks minimum, pneus) | Reglages et `contrat_engagements` | Alertes des tableaux de bord |
