# Lot T5. Couts, disponibilite, centre de pilotage (J2 puis J3)

Redige le 2026-11-23 (`date -u`), commit `2118f4f`. Sources : doc 33 (T5), doc 15 (modele de couts, imputation, section 7 : donnees a fournir), doc 12 (sections 3 a 5), doc 11 (section 3 : rapports a creer), doc 07 (D1, D3 a D6, T3, T5, C3, R-08 a R-10, section 7), doc 32 (section 6). Conventions : voir `T0_FONDATIONS.md`.

## 1. Objectif

Cout par engin et par unite produite de la periode facturee (J2), disponibilite et fiabilite calculees sur des bases correctes, puis un centre de pilotage unique a vues et une file unique d'alertes (J3). Tout indicateur expose periode, source, fiabilite et heure ; un cout inconnu rend le total NULL et est compte, jamais estime (D-057, D-091).

## 2. Perimetre et hors perimetre

| Perimetre | Hors perimetre |
|---|---|
| Classement des causes d'arret ; disponibilite mecanique et operationnelle, utilisation, MTBF et MTTR sur heures de marche ; valorisation du carburant distribue selon la methode decidee ; cout par engin ; imputation a la rotation ; ratios unitaires ; rentabilite par contrat ; rapports manquants (tickets non rapproches, disponibilite, cout par engin, qualite des donnees) ; formule unique du cout par tonne (C3) ; centre de pilotage a vues (8 entrees en 1) ; `dossiers_controle` file unique, `alerts` gelee ; saisies multiples restantes (carburant, incidents, immobilisations) ; documents d'engin sur `pieces_jointes` ; un modele de rapport de production ; une chaine d'impression ; evaluations fournisseurs et Neemba fusionnees ; supervision technique | Rentabilite par site (P3, exige la ventilation des factures CBG par site) ; cout du personnel tant que KOGON ne fournit pas de cout horaire ; previsions et detection d'anomalies (T7, declencheur) ; budgets de production et par engin (P2 du doc 15, sur besoin nomme) |

## 3. Decisions KOGON prealables et donnees a fournir

| Decision ou donnee | Tickets | Comportement par defaut |
|---|---|---|
| Methode de valorisation du carburant distribue et traitement de la facture carburant CBG (doc 15 section 7) | T5-04, T5-05 | Aucune methode codee par defaut : cout carburant NULL et compte dans `couts_inconnus` |
| Devise des pleins et des bons de commande (doc 15 section 7, D-125) | T5-04, T5-05 | Agregats par devise ; une ligne sans devise est exclue et comptee |
| KD-09 Ordres de travail KOGON | T5-05 | Seules les interventions a charge KOGON sont imputees ; Neemba sans cout sauf clause |
| Contrat Neemba : definition de l'heure productive, repartition de la maintenance (doc 15 section 7) | T5-02, T5-06 | Imputation de la location au prorata des heures productives validees ; sans donnee : NULL |
| Cle de repartition des frais generaux | T5-08 | Rentabilite publiee "hors frais generaux", mention explicite |
| Couts du personnel | T5-08 | Exclus, mention explicite |
| Seuils de pilotage (disponibilite, temps de cycle, attentes, stocks, pneus) | T5-02, T5-11 | Aucune alerte sur seuil ; valeurs affichees sans couleur de seuil |
| KD-13 Temps reel | T5-11 | Rafraichissement periodique (60 s pour le commandement, doc 20) |
| KD-14 Web Push | T5-12 | Non : notifications dans l'application et par courriel |
| Fusion des modeles de rapport de production (doc 10 FD-01 ; absente du registre KD) | T5-15 | Garder ETAT-MENS-PROD et RAPPORT-JOUR, desactiver par version les doublons ; aucune suppression |

## 4. Tickets

### T5-01. Classement des causes d'arret RI

| Champ | Contenu |
|---|---|
| Description | `immobilisations.cause` (`panne`, `maintenance_planifiee`, `pneumatique`, `accident`, `attente_piece`, `autre`) et `imputation` (`loueur`, `exploitant`, `a_determiner`) existent (`20261110210000_immobilisations.sql` l. 29 et 30). Ajouter le classement technique / non technique, parametrable par cause (referentiel), sans modifier les valeurs existantes. |
| Fichiers | `src/components/Maintenance/ImmobilisationsView.tsx`, formulaire et detail d'immobilisation dans `src/components/Maintenance/` |
| SQL | A CREER table `classes_causes_arret` (cause, classe `technique` ou `non_technique`, version ; RLS, ecriture par A CREER `definir_classe_cause_arret`) ; aucune valeur inseree par la migration (a parametrer) |
| Migration | `20261214090000_t5_causes_arret.sql` |
| Ecrans, routes | `/maintenance/immobilisations`, `/admin/referentiels` |
| Droits | `maintenance` lecture ; parametrage : admin |
| Acceptation | Une cause sans classe est affichee "non classee" et exclue de la DM avec compteur |
| Tests | pgTAP `114_t5_disponibilite.test.sql` (partie referentiel) |
| Dependances | T3 termine |
| Estimation, risque | S ; nul |
| Retour arriere | Table conservee ; fonction sans appelant |

### T5-02. Disponibilite mecanique et operationnelle, utilisation, MTBF, MTTR RI

| Champ | Contenu |
|---|---|
| Description | La disponibilite actuelle est calendaire toutes causes (doc 12 R-05). Calculer DM (arrets techniques) et DO (toutes causes) sur la base des heures des postes, l'utilisation sur heures de marche, MTBF et MTTR sur heures de marche (`pointages_engins.heures_marche`). Sortie par engin, categorie, imputation, avec periode, source et fiabilite. |
| Fichiers | `src/components/Analyses/AnalysesFlotte.tsx` |
| SQL | A CREER `disponibilite_engins(p_debut date, p_fin date, p_site uuid DEFAULT NULL)` ; lectures `immobilisations`, `classes_causes_arret`, `postes`, `pointages_engins` |
| Migration | `20261214090000_t5_causes_arret.sql` |
| Ecrans, routes | `/pilotage/analyses/flotte` |
| Droits | `reports` lecture, `site_permis` |
| Acceptation | Jeu isole : un engin, un poste de 12 h, 2 h d'arret technique et 1 h non technique : DM et DO conformes a la formule du doc 12 ; periode sans poste : NULL |
| Tests | pgTAP 114 |
| Dependances | T5-01 |
| Estimation, risque | M ; formule a valider avec la maintenance et Neemba |
| Retour arriere | `DROP FUNCTION` |

### T5-03. Rapport de disponibilite (doc 11, P1)

| Champ | Contenu |
|---|---|
| Description | Rapport hebdomadaire et mensuel par engin, categorie, imputation ; export CSV ; document officiel si un modele est decide (moteur documentaire). |
| Fichiers | `src/components/Reports/ReportsView.tsx` |
| SQL | Lecture `disponibilite_engins` |
| Migration | Aucune |
| Ecrans, routes | A CREER `/pilotage/rapports/disponibilite?periode=` (route a ajouter au doc 20) |
| Droits | `reports` |
| Acceptation | Chaque chiffre porte sa mention de periode, source et heure |
| Tests | E2E `e2e/rapports.spec.ts` |
| Dependances | T5-02, T4-15 |
| Estimation, risque | S ; nul |
| Retour arriere | Revert |

### T5-04. Valorisation du carburant distribue RI

| Champ | Contenu |
|---|---|
| Description | La methode de valorisation n'est pas decidee et la devise des pleins n'est pas enregistree (doc 15 section 2). Creer le parametrage de la methode (choix parmi les methodes que KOGON fixera) et la devise des mouvements de distribution ; calculer le cout des litres FC valides selon la methode active a la date du plein. |
| Fichiers | `src/components/Fuel/PleinsView.tsx`, `src/components/Fuel/PagesPlein.tsx` |
| SQL | Colonne A CREER `devise` sur `mouvements_carburant` (additive, `IF NOT EXISTS`) ; reglage A CREER dans `settings` ; A CREER `cout_carburant_engin(p_debut date, p_fin date)` ; lectures `livraisons_carburant_cbg` (`prix_litre`), `mouvements_carburant` |
| Migration | `20261214100000_t5_valorisation_carburant.sql` |
| Ecrans, routes | `/carburant/analyse`, `/admin/reglages` |
| Droits | `fuel` ; reglage : admin |
| Acceptation | Sans methode : cout NULL, litres et compteur `couts_inconnus` affiches ; avec methode : cout par engin et par devise |
| Tests | pgTAP `115_t5_cout_engin.test.sql` (partie carburant) |
| Dependances | T3 ; decision du proprietaire |
| Estimation, risque | M ; argent |
| Retour arriere | Reglage desactive ; colonne conservee |

### T5-05. Cout par engin RI

| Champ | Contenu |
|---|---|
| Description | Somme par engin, periode et devise : location (lignes de facture Neemba controlees, `factures_fournisseur_lignes`), carburant (T5-04), pneus (`v_pneus_couts`), maintenance a charge KOGON (sorties de stock vers ordres de travail valorisees), couts directs (`costs`, sans double compte : `deja_compte_achats`, `piece_reprise_*`). NULL si un poste est inconnu, avec la liste des postes manquants. |
| Fichiers | `src/components/Costs/CostsView.tsx` |
| SQL | A CREER `couts_engin(p_debut date, p_fin date, p_site uuid DEFAULT NULL) RETURNS TABLE (...)` ; lectures citees |
| Migration | `20261214110000_t5_couts_engin_imputation.sql` |
| Ecrans, routes | `/finance/couts` |
| Droits | `costs` lecture |
| Acceptation | Jeu isole avec une facture Neemba controlee, 2 pleins, 1 pneu, 1 sortie OT : total = somme des postes ; un poste sans devise : total NULL et poste liste |
| Tests | pgTAP 115 |
| Dependances | T5-04 ; T1-11 (controle Neemba sur heures productives) |
| Estimation, risque | L ; argent : revue independante |
| Retour arriere | `DROP FUNCTION` |

### T5-06. Imputation a la rotation RI

| Champ | Contenu |
|---|---|
| Description | Repartir chaque poste de cout de l'engin sur ses rotations au prorata de l'unite du tarif de l'engin (km valides pour un camion, heures productives pour une chargeuse), selon la table 4.2 du doc 15. Calculee et rejouable, jamais saisie ; chaque imputation garde piece source, regle et date. La repartition du carburant par km est une HYPOTHESE du doc 15 a valider. |
| Fichiers | Aucun dans ce ticket |
| SQL | A CREER `imputations_rotation(p_debut date, p_fin date) RETURNS TABLE (trip_id uuid, poste text, montant numeric, devise text, regle text, source text)` ; lectures `couts_engin`, `v_distances_voyage`, `pointages_engins`, `version_contrat_applicable` (T1-08) |
| Migration | `20261214110000_t5_couts_engin_imputation.sql` |
| Ecrans, routes | Onglet couts de `/operations/voyages/:id` |
| Droits | `costs` lecture |
| Acceptation | Somme des imputations d'un engin = cout de l'engin (par devise) ; rotation sans km valide : imputation NULL comptee |
| Tests | pgTAP `116_t5_imputation_ratios.test.sql` |
| Dependances | T5-05 |
| Estimation, risque | L ; regle a valider par KOGON |
| Retour arriere | `DROP FUNCTION` |

### T5-07. Ratios unitaires (K-66 a K-70)

| Champ | Contenu |
|---|---|
| Description | Cout par km, par heure productive, par rotation, par tonne retenue (`tonnage_retenu_voyage`, T1-01), publies seulement si numerateur et denominateur sont de fiabilite `mesure` (doc 15 section 6). Remplace le cout direct par tonne de `indicateurs_exploitation` et unifie la formule de `CoutTonneView` (C3). |
| Fichiers | `src/components/Analyses/AnalysesFlotte.tsx` (`CoutTonneView`), `src/components/Costs/CostsView.tsx` |
| SQL | A CREER `ratios_couts(p_debut date, p_fin date, p_dimension text)` |
| Migration | `20261214110000_t5_couts_engin_imputation.sql` |
| Ecrans, routes | `/pilotage/analyses/cout-tonne`, `/finance/couts` |
| Droits | `reports`, `costs` |
| Acceptation | Un seul calcul du cout par tonne dans le depot (grep) ; ratio non publie si tonnage provisoire |
| Tests | pgTAP 116 ; E2E `e2e/analyses.spec.ts` |
| Dependances | T5-06 |
| Estimation, risque | M ; chiffres visibles modifies (notes de version) |
| Retour arriere | Revert ; fonction sans appelant |

### T5-08. Rentabilite par contrat RI

| Champ | Contenu |
|---|---|
| Description | Revenus eligibles (factures, avoirs) moins couts imputes, par contrat, periode et devise ; NULL si une devise manque de cout ou si un poste est inconnu ; mentions "hors frais generaux" et "hors personnel" tant que les donnees manquent. |
| Fichiers | `src/components/Finance/` (ecran budgets et comptabilite) |
| SQL | A CREER `rentabilite_contrat(p_contrat uuid, p_debut date, p_fin date)` ; lectures `factures`, `facture_lignes`, `imputations_rotation`, `reconciliation_lignes` |
| Migration | `20261214120000_t5_rentabilite_contrat.sql` |
| Ecrans, routes | A CREER `/finance/rentabilite?contrat=&periode=` (route a ajouter au doc 20) |
| Droits | `invoices` ou `costs` lecture ; role director pour l'ecran (a confirmer) |
| Acceptation | Jeu isole : marge = revenus - couts par devise ; aucune conversion de devise (D-125) |
| Tests | pgTAP `117_t5_rentabilite.test.sql` |
| Dependances | T5-06 |
| Estimation, risque | M ; argent |
| Retour arriere | `DROP FUNCTION` |

### T5-09. Rapports manquants : tickets non rapproches, cout par engin, qualite des donnees

| Champ | Contenu |
|---|---|
| Description | Trois rapports du doc 11 section 3 : tickets non rapproches (P0, sources `v_voyages_livres_sans_ticket`, `ecarts_releve_cbg`, `v_voyages_sans_tare`), cout par engin (P1, `couts_engin`), qualite des donnees (P2, `dossiers_controle`, `v_fiches_ecarts_courants`, fiches non validees). Le premier peut etre avance en T3 si la recette J1 le demande. |
| Fichiers | `src/components/Reports/ReportsView.tsx`, `src/lib/rapports.ts` |
| SQL | Lectures citees ; A CREER `rapport_tickets_non_rapproches(p_debut date, p_fin date, p_site uuid DEFAULT NULL)` |
| Migration | `20261214120000_t5_rentabilite_contrat.sql` (meme fichier) |
| Ecrans, routes | `/pilotage/rapports` |
| Droits | `reports` |
| Acceptation | Chaque rapport filtre par periode et site, export CSV, mentions de fraicheur |
| Tests | vitest `rapports.test.ts` ; E2E `e2e/rapports.spec.ts` |
| Dependances | T5-05 |
| Estimation, risque | M ; nul |
| Retour arriere | Revert |

### T5-10. Ecran des couts unifie

| Champ | Contenu |
|---|---|
| Description | `Costs/CostsView.tsx` (saisie manuelle `costs`, D-058) et `CoutTonneView` presentent des couts calcules autrement (T5 du doc 07). Un ecran : couts saisis avec piece citee, couts calcules par poste, totaux par devise, postes inconnus listes. |
| Fichiers | `src/components/Costs/CostsView.tsx`, `src/components/Analyses/AnalysesFlotte.tsx` |
| SQL | Lectures `couts_engin`, `ratios_couts`, `costs` ; `enregistrer_cout`, `annuler_cout` (existants) |
| Migration | Aucune |
| Ecrans, routes | `/finance/couts`, `/finance/couts/:id/ventiler` |
| Droits | `costs` |
| Acceptation | Aucune addition entre devises ; un cout deja passe par les achats n'apparait pas deux fois |
| Tests | E2E couts |
| Dependances | T5-07 ; T4-17 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T5-11. Centre de pilotage unique a vues (D1, R-08)

| Champ | Contenu |
|---|---|
| Description | Huit points d'entree (tableau de bord, centre de pilotage et onglet operations du jour, centre des decisions, mes validations, tableau de bord dispatch, supervision dispatch, jumeau, cycles) deviennent un centre a vues Direction, Operations, Dispatch, avec indicateur de fraicheur par flux (GPS, import CBG, fiches, doc 32 section 6) ; chaque tuile ouvre une liste filtree. Mes validations reste dans "Mon travail" (T4-08). |
| Fichiers | `src/components/Pilotage/CentrePilotageView.tsx`, `src/components/Dashboard/DashboardView.tsx`, `src/components/Decisions/CentreDecisionsView.tsx`, `src/components/Dispatch/TableauDeBordDispatch.tsx`, `src/components/Dispatch/SupervisionDispatch.tsx`, `src/components/Jumeau/JumeauView.tsx`, `src/components/Cycles/CyclesView.tsx`, `src/components/Operations/OperationsView.tsx` (`VueGeneraleOperations`) |
| SQL | Lectures `tracabilite_indicateur`, `indicateurs_cycles`, `files_attente`, `v_file_controle`, `v_etats_flotte` |
| Migration | Aucune |
| Ecrans, routes | `/pilotage/commandement?vue=direction|operations|dispatch`, `/pilotage/cycles` |
| Droits | `dashboard`, `trips`, `reports` selon la vue |
| Acceptation | Une entree "Pilotage" au menu ; anciennes adresses redirigees ; chaque tuile avec periode, source, fiabilite, heure |
| Tests | E2E `e2e/centre-pilotage.spec.ts`, `e2e/tableau-de-bord.spec.ts` |
| Dependances | T4-15, T4-08 |
| Estimation, risque | L ; adoption par le DG (scenario J3 : une semaine sans tableur parallele) |
| Retour arriere | Redirections inversees ; anciens composants conserves jusqu'a la recette J3 |

### T5-12. File unique d'alertes (TD-07, T3 du doc 07) RI

| Champ | Contenu |
|---|---|
| Description | `dossiers_controle` devient la file unique ; `notifications` reste le canal de diffusion ; `alerts` est gelee : plus aucune nouvelle ecriture hors passage par `dossier_ouvrir_alerte` (existante), lecteurs (`Layout/TopBar.tsx`, `Notifications/MesValidationsView.tsx`, `Decisions/CentreDecisionsView.tsx`) bascules sur les dossiers. |
| Fichiers | `src/components/Layout/TopBar.tsx`, `src/components/Notifications/MesValidationsView.tsx`, `src/components/Decisions/CentreDecisionsView.tsx` |
| SQL | Declencheur A CREER sur `alerts` qui convertit toute insertion en dossier (ou la refuse) ; recensement des fonctions ecrivant `alerts` (grep des migrations) et `CREATE OR REPLACE` vers `dossier_inserer` |
| Migration | `20261214130000_t5_alertes_file_unique.sql` |
| Ecrans, routes | `/pilotage/controle`, en-tete |
| Droits | `reports` |
| Acceptation | Aucune ecriture nouvelle dans `alerts` apres migration (test) ; chaque alerte produit un dossier avec priorite et delai (D-161) |
| Tests | pgTAP `118_t5_file_unique_portes.test.sql` ; test 84 vert |
| Dependances | T3-10 |
| Estimation, risque | M ; risque d'alerte perdue pendant la bascule (rejouer les alertes ouvertes en dossiers) |
| Retour arriere | Supprimer le declencheur par migration inverse ; reappliquer les definitions precedentes |

### T5-13. Saisies multiples restantes : carburant, incidents, immobilisations (doc 07 section 7)

| Champ | Contenu |
|---|---|
| Description | Distribution carburant : `Fuel/PagesPlein.tsx` et fiche FC ; incidents : `Incidents/IncidentsView.tsx`, `Trips/IncidentVoyage.tsx`, fiches FACC/FINC, evenements Android ; immobilisation : ecran et fiche FIMM. Une porte par donnee : le bouton du module ouvre la fiche ou la page commune ; meme fonction serveur ; registre unique des evenements (D5). |
| Fichiers | `src/components/Fuel/PagesPlein.tsx`, `src/components/Incidents/IncidentsView.tsx`, `src/components/Incidents/FichesHse.tsx`, `src/components/Trips/IncidentVoyage.tsx`, `src/components/Evenements/EvenementsTerrainView.tsx`, `src/components/Maintenance/ImmobilisationsView.tsx` |
| SQL | Fonctions existantes : `saisir_fiche_carburant`, `declarer_incident`, `declarer_immobilisation`, `saisir_ligne_fiche` ; garde de doublon si une meme declaration arrive par deux portes (cle a definir au developpement : engin, instant, type) |
| Migration | `20261214140000_t5_portes_uniques_j2.sql` (si garde serveur) |
| Ecrans, routes | `/carburant/distribution/nouveau`, `/rh-hse/incidents/nouveau`, `/maintenance/immobilisations/nouveau`, `/operations/evenements` |
| Droits | `fuel`, `hse` (T4-03), `maintenance` |
| Acceptation | Une seule action de saisie par donnee dans l'interface ; doublon signale |
| Tests | pgTAP 118 ; E2E `e2e/stocks-carburant.spec.ts`, `e2e/hse.spec.ts`, `e2e/immobilisations.spec.ts` |
| Dependances | T4-03, T4-17 |
| Estimation, risque | L ; usage terrain a valider |
| Retour arriere | Revert ; migration inverse |

### T5-14. Documents d'engin sur `pieces_jointes` et echeances (D6)

| Champ | Contenu |
|---|---|
| Description | `vehicle_documents` (Bolt, fonctions creees en T2-07), moteur `documents` et `pieces_jointes` coexistent. Les documents d'engin deviennent des pieces jointes typees avec date d'echeance ; `v_documents_vehicule_a_renouveler` (existante) lit la nouvelle source ; reprise des lignes existantes par migration additive (copie, jamais suppression). |
| Fichiers | `src/components/Documents/VehicleDocumentsView.tsx`, `src/components/Documents/VehicleDocumentModal.tsx` (deja en page apres T4-10) |
| SQL | Colonnes A CREER de type et d'echeance sur `pieces_jointes` si absentes ; `CREATE OR REPLACE VIEW public.v_documents_vehicule_a_renouveler` |
| Migration | `20261214150000_t5_documents_engin_pieces.sql` |
| Ecrans, routes | `/flotte/documents`, onglet pieces de `/flotte/engins/:id` |
| Droits | `vehicles` |
| Acceptation | Echeances identiques avant et apres reprise (comptage joint) |
| Tests | pgTAP 118 (vue d'echeances) |
| Dependances | T2-07, T4-10 |
| Estimation, risque | M ; reprise de donnees (sauvegarde verifiee avant) |
| Retour arriere | Vue precedente reappliquee ; `vehicle_documents` intacte |

### T5-15. Un seul modele de rapport de production (doc 11 section 4, FD-01)

| Champ | Contenu |
|---|---|
| Description | RAPPORT-PROD v2, RAPPORT-JOUR, ETAT-MENS-PROD coexistent (ETAT-PROD-MOIS inactif). Garder un modele journalier et un mensuel ; desactiver les autres par version dans `documents_modeles` (D-131), sans suppression. |
| Fichiers | `src/components/Reports/RapportJournalier.tsx`, `src/components/Reports/ReportsView.tsx` |
| SQL | `documents_modeles` (nouvelle version inactive) ; `rapport_journalier_donnees`, `etat_mensuel_production_donnees` sur le tonnage retenu (T1) |
| Migration | `20261214160000_t5_modeles_production.sql` |
| Ecrans, routes | `/pilotage/rapports/journalier`, `/pilotage/rapports/mensuel` |
| Droits | `reports` |
| Acceptation | Un modele actif par periodicite ; documents deja generes intacts |
| Tests | pgTAP 118 ; test 78 vert |
| Dependances | T1-03 ; FD-01 |
| Estimation, risque | S ; nul |
| Retour arriere | Reactiver la version precedente |

### T5-16. Une chaine d'impression (D4, R-10)

| Champ | Contenu |
|---|---|
| Description | Six chaines (`Fiches/socle/ApercuFeuilles` et `FeuilleFiche`, `Documents/DocumentImprimable`, `Documents/PdfDocument` via Edge `document-pdf`, `Facturation/FactureImprimable`, `Contrats/DocumentRapport`, `lib/exports.imprimerTableau`). Cible : PDF serveur pour l'officiel (D-177), gabarit unique de fiche, impression navigateur pour les listes. |
| Fichiers | Les fichiers cites |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | `/.../:id/imprimer` |
| Droits | Ceux des modules |
| Acceptation | Trois chemins d'impression au plus, documentes |
| Tests | vitest `exports.test.ts` ; E2E impression |
| Dependances | T4-16 |
| Estimation, risque | M ; rendu papier a valider sur l'imprimante du site |
| Retour arriere | Revert |

### T5-17. Evaluations fournisseurs et Neemba fusionnees (D3)

| Champ | Contenu |
|---|---|
| Description | `Contrats/EvaluationLoueurView.tsx` et `Suppliers/` partagent `criteres_evaluation_fournisseur` ; un ecran d'evaluation avec filtre par type de partenaire. |
| Fichiers | `src/components/Contrats/EvaluationLoueurView.tsx`, `src/components/Suppliers/` |
| SQL | `definir_critere_evaluation`, `definir_critere_loueur` (existantes) ; vues `v_evaluations_fournisseurs_courantes`, `v_evaluations_loueur_courantes` |
| Migration | Aucune |
| Ecrans, routes | `/achats/fournisseurs/:id?onglet=evaluation`, `/finance/evaluation-neemba` (alias) |
| Droits | `purchases`, `contracts` |
| Acceptation | Un composant d'evaluation |
| Tests | E2E `e2e/fournisseurs.spec.ts` |
| Dependances | T4-17 |
| Estimation, risque | S ; nul |
| Retour arriere | Revert |

### T5-18. Supervision technique (doc 32 section 6, R-ARCH-5)

| Champ | Contenu |
|---|---|
| Description | Tache de sante qui ouvre un dossier de controle et un courriel (`notifications_sortie`) si : une tache cron est muette depuis plus de deux periodes (regle du runbook), le dernier dump est trop ancien (seuil propose par le doc 32 : 26 h, a confirmer par KOGON), des courriels sont en echec. Table `erreurs_interface` alimentee par une RPC bornee depuis `ErrorBoundary`, sans donnees personnelles. Aucune sonde externe payante. |
| Fichiers | `src/components/ErrorBoundary/`, `deploy/vps/` (tache systeme), `docs/SIGTB_DEPLOYMENT_RUNBOOK.md` |
| SQL | A CREER table `erreurs_interface` (RLS, lecture admin, ecriture par A CREER `signaler_erreur_interface(p jsonb)` bornee en taille) ; A CREER `verifier_sante_technique()` |
| Migration | `20261214170000_t5_supervision_technique.sql` |
| Ecrans, routes | `/pilotage/controle` (dossiers techniques) |
| Droits | admin |
| Acceptation | Arret simule de la tache de sauvegarde dans la pile de recette : un dossier ; erreur d'ecran : une ligne sans donnee personnelle |
| Tests | pgTAP `119_t5_supervision.test.sql` |
| Dependances | T3-10 |
| Estimation, risque | M ; serveur partage : tache systeme posee selon la procedure D-069 |
| Retour arriere | Tache retiree ; tables conservees |

## 5. Ordre et dependances

```mermaid
flowchart LR
  T3[Lot T3] --> A[T5-01 causes] --> B[T5-02 disponibilite] --> C[T5-03 rapport]
  T3 --> D[T5-04 carburant] --> E[T5-05 cout engin] --> F[T5-06 imputation] --> G[T5-07 ratios] --> J[T5-10 ecran couts]
  F --> H[T5-08 rentabilite]
  E --> I[T5-09 rapports]
  T4[Lot T4] --> K[T5-11 centre de pilotage]
  T3 --> L[T5-12 alertes]
  T4 --> M[T5-13 portes uniques J2]
  T4 --> N[T5-14 documents engin]
  T1[Lot T1] --> O[T5-15 modeles production]
  T4 --> P[T5-16 impression]
  T4 --> Q[T5-17 evaluations]
  T3 --> R[T5-18 supervision]
```

J2 (T5-01 a T5-10, T5-13, T5-14) precede J3 (T5-11, T5-12, T5-15 a T5-18), conformement a l'ordre des jalons.

## 6. Synthese

| Tickets | Estimation | Migrations proposees | pgTAP |
|---|---|---|---|
| 18 (S x 4, M x 10, L x 4) | 58 a 98 jours | `20261214090000` a `20261214170000` (9 fichiers, dont 1 conditionnel) | 114 a 119 |

## 7. Definition de termine du lot

1. Cout par engin et par tonne calcule pour une periode de test isolee, NULL et postes manquants affiches quand une donnee manque (tests 115, 116) ; revue independante (argent).
2. DM, DO, MTBF, MTTR sur bases correctes (test 114).
3. Un centre de pilotage, une file d'alertes (test 118), une formule de cout par tonne.
4. Aucune valeur de valorisation, de seuil ou de cle de repartition inventee : chaque manque est liste dans le guide du proprietaire.
5. J2 et J3 restent "Deploye" au mieux tant que les donnees reelles et les PV manquent.
