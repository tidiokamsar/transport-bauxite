# 07. Catalogue des problemes et des risques

Groupe A. Commit `ea79b53`, 2026-11-22. Chaque risque porte un identifiant, une gravite (CRITIQUE, HAUTE, MOYENNE, FAIBLE), une preuve verifiable et une recommandation (classe de decision du cadre). Aucun risque CRITIQUE n'a ete constate : la RLS et les fonctions serveur couvrent les chemins d'ecriture ; les risques HAUTS portent sur la justesse des chiffres, la tracabilite et la tenue en charge.

Gravite : CRITIQUE = perte ou fuite de donnees, ou facture fausse probable ; HAUTE = chiffre metier faux ou non tracable, ou blocage terrain ; MOYENNE = dette qui ralentit ou trompe ; FAIBLE = proprete.

## 1. Tableau de synthese

| ID | Risque | Gravite | Recommandation |
|---|---|---|---|
| R-01 | Deux formules de tonnage pour la meme realisation | HAUTE | CORRIGER |
| R-02 | Tableau de bord sur une table GPS non reprise | HAUTE | REMPLACER |
| R-03 | Ecritures directes sur tables metier (44) sans fonction serveur ni journal | HAUTE | REFACTORISER |
| R-04 | Listes non paginees cote serveur, troncature silencieuse a 1 000 lignes | HAUTE | AMELIORER |
| R-05 | Saisies multiples d'une meme donnee (ticket CBG, carburant, evenements) | HAUTE | FUSIONNER |
| R-06 | Ecran paie actif sur fonction retiree et ecritures directes | HAUTE | ABANDONNER ou RECONSTRUIRE |
| R-07 | Bundle initial 607 kB avec Leaflet | HAUTE | CORRIGER |
| R-08 | Doublons de tableaux de bord et de cartes | MOYENNE | FUSIONNER |
| R-09 | Trois canaux d'alerte | MOYENNE | FUSIONNER |
| R-10 | Plusieurs chaines d'impression | MOYENNE | FUSIONNER |
| R-11 | Deux cycles de fiche affiches (5 et 16 etats) | MOYENNE | REFACTORISER |
| R-12 | Saisie metier generique en JSON et identifiants | HAUTE | REMPLACER |
| R-13 | Aucune garde de route cote client | MOYENNE | CREER |
| R-14 | Pas de module de droit HSE | MOYENNE | CREER |
| R-15 | Code mort (7 fichiers, 99 Ko) et fonction de position aleatoire | MOYENNE | ABANDONNER |
| R-16 | Test unitaire rouge sur `main` | MOYENNE | CORRIGER |
| R-17 | E2E navigateur seulement sur API simulee | MOYENNE | CREER |
| R-18 | Sauvegarde sans copie hors VPS | HAUTE | CREER |
| R-19 | Documentation d'etat perimee (CLAUDE.md, registre des decisions, commentaire du menu) | MOYENNE | CORRIGER |
| R-20 | Gros fichiers (> 40 Ko) | FAIBLE | REFACTORISER |
| R-21 | `window.confirm` pour des actions metier | MOYENNE | REMPLACER |
| R-22 | Composants de la bibliotheque D-077 manquants (import, commentaires, affectation) | MOYENNE | CREER |
| R-23 | Perimetre des ordres de travail KOGON face a Neemba | MOYENNE | CORRIGER (perimetre a arbitrer par KOGON avant toute refactorisation ; classe normalisee par la relecture du 2026-11-23, « A DECIDER » dans la premiere version) |
| R-24 | Dependance de types en production | FAIBLE | DEPLACER |

## 2. Doublons

### 2.1 Doublons de modules et d'ecrans

| ID | Doublon | Preuve | Gravite | Recommandation |
|---|---|---|---|---|
| D1 | 8 points d'entree de pilotage : Tableau de bord, Centre de pilotage (+ onglet Operations du jour), Centre des decisions, Mes validations, Tableau de bord dispatch, Supervision dispatch, Jumeau, Cycles | `App.tsx` cas `dashboard`, `centre-pilotage`, `alerts`, `mes-validations`, `jumeau-numerique`, `cycles` ; `Dispatch/TableauDeBordDispatch.tsx`, `SupervisionDispatch.tsx` | MOYENNE | FUSIONNER en un Command Center a onglets par public |
| D2 | 6 ecrans carte : Suivi GPS, Intelligence flotte, Historique des trajets, Georeperage, carte du tableau de bord, Capteurs IoT ; plus 2 ecrans morts (`LiveMapView`, `VehicleDetailModal`) | `menu.ts` groupe Exploitation ; `Dashboard/CarteFlotte.tsx` ; `IoT/IoTDashboardView.tsx` | MOYENNE | FUSIONNER en un ecran carte (direct, historique, zones) |
| D3 | Evaluation Neemba et evaluation fournisseurs | `Contrats/EvaluationLoueurView.tsx` et `Suppliers/` partagent `criteres_evaluation_fournisseur` | FAIBLE | FUSIONNER |
| D4 | Impression : `Fiches/socle/ApercuFeuilles` + `FeuilleFiche`, `Documents/DocumentImprimable`, `Documents/PdfDocument` (Edge `document-pdf`), `Facturation/FactureImprimable`, `Contrats/DocumentRapport`, `lib/exports.imprimerTableau` | grep des composants ; `DocumentsFiche.tsx` l. 125-126 | MOYENNE | FUSIONNER (PDF serveur pour l'officiel, gabarit unique de fiche) |
| D5 | Evenements : `Incidents/IncidentsView`, `Trips/IncidentVoyage`, `Evenements/EvenementsTerrainView`, `Incidents/FichesHse` | tables `incidents`, `evenements_operationnels_journal` | MOYENNE | FUSIONNER en un registre |
| D6 | Documents d'engin : `vehicle_documents` (Bolt, ecriture directe) vs moteur `documents` vs `pieces_jointes` | `Documents/VehicleDocumentModal.tsx` l. 59-60 | MOYENNE | FUSIONNER sur `pieces_jointes` + echeances |
| D7 | Composants de pesee ranges dans `Fiches/` (`TicketsCbgView`, `Pesee*`, `DossierPeseeVoyage`) | arborescence | FAIBLE | DEPLACER dans un dossier `Pesee/` |

### 2.2 Doublons de tables

| ID | Tables | Preuve | Gravite | Recommandation |
|---|---|---|---|---|
| T1 | Positions : `positions_gps` (reference D-156), `vehicle_tracking` (non reprise, encore lue), `iot_gps_readings` (brut boitier), `trip_waypoints`, `trip_route_tracking` | `20261203090000_positions_gps.sql` l. 14-17, 1088 ; `DashboardView.tsx` l. 198 | HAUTE | REMPLACER les lectures par `positions_gps` / `v_dernieres_positions` ; archiver les autres apres decision |
| T2 | Zones : `infrastructures_site` lue par la vue `v_zones_site` (D-158, PostGIS ; erratum de la relecture du 2026-11-23 : il n'existe pas de table `zones_site`) vs `geofence_zones` (Bolt, lue seulement par le code mort) | `Geofencing/GeofencingView.tsx` (`v_zones_site`) ; `Tracking/LiveMapView.tsx` | FAIBLE | ABANDONNER `geofence_zones` (archive) |
| T3 | Alertes : `alerts` (Bolt), `notifications` (Bolt), `dossiers_controle_*` (D-161) | `TopBar.tsx`, `MesValidationsView.tsx`, `CentreDecisionsView.tsx` | MOYENNE | FUSIONNER |
| T4 | Personnes : `employees` et `drivers` (Bolt, separees) | `HR/`, `Drivers/` | MOYENNE | FUSIONNER (referentiel personne unique, perimetre a etudier avant migration) |
| T5 | Couts : `costs` (saisie manuelle, D-058) a cote de `factures_fournisseur`, `fuel_transactions`, `pneus_*` | `Costs/CostsView.tsx` | MOYENNE | FUSIONNER dans le calcul J2 |
| T6 | Shifts et postes : `work_shifts` (referentiel), `plans_shift` (dispatch), `postes` (instance) | `Shifts/`, `Dispatch/PanneauShift.tsx`, `Postes/` | FAIBLE | CONSERVER (roles distincts), documenter |

### 2.3 Doublons de logique

| ID | Logique | Preuve | Gravite | Recommandation |
|---|---|---|---|---|
| L1 | Tonnage realise : `v_realisation_objectifs` somme `coalesce(trips.accepted_tonnage, trips.net_weight_reception)` ; `v_tonnage_voyages` retient la ligne de reconciliation facturable, sinon releve CBG rapproche, ticket, releve KOGON | `20261202110000_tonnage_net_sigtb.sql` (vue `v_realisation_objectifs`) ; `20261201180000_voyages_dossier_indicateurs.sql` (vue `v_tonnage_voyages`) | HAUTE | CORRIGER : une seule source (`v_tonnage_voyages`) pour toute realisation affichee |
| L2 | Deux moteurs de recommandation actifs dans le meme ecran : v1 client deterministe (`Dispatch/recommandation.ts`, D-024, appele `DispatchView.tsx` l. 259) et v2 serveur (`recommander_affectations`, D-163, `PanneauRecommandations` l. 593) | `DispatchView.tsx` l. 17-20, 259, 593 ; T86 | MOYENNE | REMPLACER v1 par v2 (le serveur propose, `decider_affectation` controle), garder seulement les constantes de types |
| L3 | Transitions de fiche miroir cote client (`cycleFiche.ts`, « miroir de transition_fiche_autorisee ») et socle (`socle.ts`, « miroir de fiche_etat_visible ») | en-tetes des deux fichiers | MOYENNE | REFACTORISER : une seule table d'etats lue du serveur |

## 3. Ecrans herites de Bolt

Tables d'origine Bolt verifiees dans `20260903000000_base_reference.sql`.

| Ecran | Tables Bolt | Etat | Mention « non repris » | Gravite | Recommandation |
|---|---|---|---|---|---|
| Paie (`HR/PayrollView`, `PayrollModal`, `PayrollDetailsModal`) | `payroll_records`, `employees` | calcul inoperant (fonction retiree), ecritures directes, `alert("... a implementer")` | oui, dans le menu (« Paie (non reprise) ») et l'ecran | HAUTE | ABANDONNER (retrait du menu) ou RECONSTRUIRE |
| Environnement (`ESG/ESGTrackingView`) | `carbon_emissions`, `environmental_incidents`, `sustainability_kpis`, `waste_management` | aucune alimentation | oui, hors menu | FAIBLE | ABANDONNER |
| Capteurs IoT, jauges connectees (`IoT/IoTDashboardView`, `Fuel/CapteursCarburantView`) | `iot_devices`, `iot_*_readings` | sans materiel | « plus tard », hors menu | FAIBLE | CONSERVER hors menu (declencheur) |
| Actions rapides (`QuickActions/QuickActionsPanel`) | `quick_actions_log` | journal d'usage | non | FAIBLE | ABANDONNER |
| Documents des vehicules (`Documents/VehicleDocumentsView`, `VehicleDocumentModal`) | `vehicle_documents` | ecriture directe, modale | non | MOYENNE | FUSIONNER (D6) |
| Ordres de travail, preventif (`Maintenance/MaintenanceView`, `PreventiveMaintenanceView`) | `maintenance_orders`, `maintenance_schedules` | repris en pages D-090 mais transitions en ecriture directe | non | MOYENNE | REFACTORISER apres R-23 |
| Stocks : articles et depots | `stock_items`, `warehouses` | mouvements par serveur, referentiel en direct | non | MOYENNE | REFACTORISER |
| Carte en direct (`Tracking/LiveMapView`, `VehicleDetailModal`) | `iot_gps_readings`, `geofence_zones` | code mort | sans objet | FAIBLE | ABANDONNER |

## 4. Ecritures directes cote client sur des tables metier

Toutes sont soumises a la RLS (`ecriture_module FOR ALL USING has_module_write(...)`, `20261110090000_droits_par_role.sql` l. 100-102, et gardes de site D-039 sur `vehicles`, `drivers`). Le risque n'est donc pas l'acces mais l'absence de regle metier serveur, de journal metier et de controle de transition (CLAUDE.md, regle 2 et standard « ecriture par fonction serveur »).

| Fichier : ligne | Table | Operation | Domaine | Gravite |
|---|---|---|---|---|
| `Contrats/ActionContrat.tsx:83` | `contrats` | update statut | finance | HAUTE |
| `Contrats/Formulaires.tsx:75, 97, 102` (+ `ecrire()` l. 170, 270, 319) | `contrats`, `contrat_versions`, `contrat_tarifs`, `contrat_engagements` | insert, update | finance (tarifs de facturation) | HAUTE |
| `Contrats/ComitesView.tsx:47, 59, 64` | `comites_contrat`, `comite_actions` | insert, update | contrats | MOYENNE |
| `HR/PayrollModal.tsx:132, 152, 164` | `payroll_records` | insert, update | argent | HAUTE |
| `Vehicles/FormulaireVehicule.tsx:45, 48` | `vehicles` | insert, update | flotte | MOYENNE |
| `Drivers/FormulaireChauffeur.tsx:47, 50` ; `Drivers/ActionChauffeur.tsx:58` | `drivers` | insert, update, statut | chauffeurs | MOYENNE |
| `Drivers/HabilitationsView.tsx:58, 65, 69` | `habilitations_chauffeur`, `habilitations_requises` | insert, update, delete | dispatch (contrainte d'affectation) | MOYENNE |
| `Documents/VehicleDocumentModal.tsx:59, 60` ; `VehicleDocumentsView.tsx:56` | `vehicle_documents` | insert, update, archivage | flotte | MOYENNE |
| `Fuel/PagesStockage.tsx:197, 205, 294` | `stockages_carburant` | insert, update, activation | carburant | MOYENNE |
| `Hse/ControlesDepartView.tsx:75, 79, 84` | `points_controle_depart`, `settings` | insert, update, upsert | HSE | MOYENNE |
| `Maintenance/ActionOrdre.tsx:133, 134` ; `FormulaireOrdre.tsx:49, 54` | `maintenance_orders` | demarrage, fin, insert, update | maintenance | MOYENNE |
| `Maintenance/ActionPlanPreventif.tsx:53` ; `FormulairePlanning.tsx:42, 47` | `maintenance_schedules` | insert, update | maintenance | FAIBLE |
| `Sites/FormulaireSite.tsx:60, 63` ; `ActionSite.tsx:57` | `sites` | insert, update | referentiel | MOYENNE |
| `Sites/InfrastructuresView.tsx:72, 79` | `fermetures_site` | insert, levee | dispatch | MOYENNE |
| `Stock/FormulaireStock.tsx:74, 79, 128` ; `ActionStock.tsx:75` | `stock_items`, `warehouses` | insert, update | stocks | MOYENNE |
| `Trips/KilometrageView.tsx:124, 129` | `distances_reference` | insert, desactivation | facturation au km (D-033) | HAUTE |
| `Settings/AdminSettingsView.tsx:67` | `organisations` | insert | admin | FAIBLE |
| `Settings/FicheSociete.tsx:57` | `societe` | update | admin (mentions de facture) | MOYENNE |
| `Settings/UserModal.tsx:211` | `profiles` | update | admin | MOYENNE |
| `Settings/ReglagesServeur.tsx:36` ; `Auth/SecuriteCompte.tsx:72` | `settings` | upsert (dont `mfa_exige`) | securite | MOYENNE |
| `QuickActions/QuickActionsPanel.tsx:43` | `quick_actions_log` | insert | journal d'usage | FAIBLE |
| `contexts/AuthContext.tsx:152` | `profiles.last_login` | update | technique | FAIBLE |
| `contexts/AuthContext.tsx:313` (`signUp`, jamais appele) | `profiles` | insert avec role choisi | securite (code mort ; inscription fermee `DISABLE_SIGNUP`, garde `20260903090000_protect_profiles_role_escalation.sql`) | FAIBLE |
| `contexts/LanguageContext.tsx:48` | `user_preferences` | upsert | preference | FAIBLE |

Numeros de ligne revus par la relecture du 2026-11-23 (decalage d'une ligne sur huit references dans la premiere version) ; total : 44 sites d'appel sur 27 tables.

Recommandation : REFACTORISER par ordre de gravite (contrats et distances de reference d'abord, car ils fixent les montants factures), une fonction serveur par operation, avec journal (`journal_contrats` existe deja).

## 5. RLS et fonctions serveur

| ID | Constat | Preuve | Gravite | Recommandation |
|---|---|---|---|---|
| S1 | Tables publiques a RLS active sans politique : 0 attendu apres D-071 (38 tables archivees, 9 dotees d'une politique) | `20261120120000_archive_tables_sans_politique.sql` ; assertion `57_*.test.sql` l. 37-39 ; journal VPS du 2026-11-16 | FAIBLE (a surveiller a chaque migration) | CONSERVER l'assertion dans la porte qualite |
| S2 | Plus aucune politique `FOR ALL USING (true)` ; restent des lectures `USING (true)` sur referentiels (`societe`, `habilitations_requises`, `points_controle_depart`, `work_shifts`, `documents_modeles`, `documents_circuits`, `fiches_types_generiques`) | grep `USING (true)` ; `20261121160000` l. 64-68 | FAIBLE | CONSERVER (referentiels non sensibles), revue ponctuelle |
| S3 | `generate_random_position_in_zone` (positions aleatoires) executable par `anon` et `authenticated`, sans appelant : contraire a l'esprit de la regle 1 | `20260903000000_base_reference.sql` l. 1084, 10716-10717 | MOYENNE | ABANDONNER (REVOKE puis archive) |
| S4 | Garde de route absente : un compte voit l'ecran d'un module non autorise (vide ou en erreur RLS) | `App.tsx` `renderView` | MOYENNE | CREER une garde |
| S5 | HSE sans module de droit : `incidents` et `alerts` sous `reports`, prevention et controles sous `trips` | `AuthContext.tsx` `modulePermissionMap` | MOYENNE | CREER le module `hse` (matrice D-012) |
| S6 | Environ 650 fonctions `SECURITY DEFINER` : surface large ; controle par `06_fonctions_definer.test.sql` et D-039 | analyse statique | MOYENNE | CONSERVER le test, inventaire `pg_proc` des fonctions sans appelant |

## 6. Calculs contradictoires

| ID | Calcul | Sources divergentes | Preuve | Gravite | Recommandation |
|---|---|---|---|---|---|
| C1 | Tonnes livrees du jour | Tableau de bord et Planification (`v_realisation_objectifs`) vs Centre de pilotage (`v_production_tonnage` sur `v_tonnage_voyages`) | voir L1 | HAUTE | CORRIGER |
| C2 | Positions affichees | Tableau de bord (`vehicle_tracking`) vs Suivi GPS (`v_dernieres_positions`) | `DashboardView.tsx` l. 198 ; `GPSTrackingView.tsx` l. 45 | HAUTE | REMPLACER |
| C3 | Cout par tonne | `CoutTonneView` (`consommation_carburant`, immobilisations, `tires`, `maintenance_orders`) vs `costs` saisis vs factures Neemba | `Analyses/AnalysesFlotte.tsx` ; `Costs/` | MOYENNE | FUSIONNER dans J2 (une formule documentee) |

## 7. Saisies multiples

| Donnee | Portes constatees | Preuve | Gravite | Recommandation |
|---|---|---|---|---|
| Ticket CBG | fiche de rotation (`saisir_ligne_fiche`), import du releve (`importer_releve_cbg_v2`), releve agent KOGON (`enregistrer_brouillon_pesee_agent`), rattachement depuis le voyage (`rattacher_ticket_cbg`), rectification (`rectifier_ticket_pesee_cbg`) | `Fiches/`, `Operations/DetailVoyage.tsx`, `Facturation/ActionReconciliation.tsx` | HAUTE | FUSIONNER : releve CBG + fiche de rotation |
| Distribution carburant | `Fuel/PagesPlein.tsx` (mouvement) et fiche FC (`fiches_carburant_lignes`) | `Fuel/` | MOYENNE | FUSIONNER en une saisie (bouton du module ouvrant la fiche) |
| Incident | `IncidentsView`, `IncidentVoyage` (`declarer_incident`), fiches FACC/FINC, evenements Android | D5 | MOYENNE | FUSIONNER |
| Immobilisation | ecran (`FormulaireImmobilisation`) et fiche FIMM | `Maintenance/`, D-105 | MOYENNE | FUSIONNER (meme fonction serveur, une porte) |

## 8. Composants incoherents

| ID | Constat | Preuve | Gravite | Recommandation |
|---|---|---|---|---|
| U1 | Modales metier restantes au lieu de pages D-090 | liste au document 17, section 3 | MOYENNE | REFACTORISER |
| U2 | Formulaires en ligne dans des listes (habilitations, fermetures, distances, points de controle, comites) | `HabilitationsView.tsx`, `InfrastructuresView.tsx`, `KilometrageView.tsx`, `ControlesDepartView.tsx`, `ComitesView.tsx` | FAIBLE | REFACTORISER en `PageFormulaire` |
| U3 | `window.confirm` / `alert` (16) dont signature d'un plan HSE | document 17, section 6 | MOYENNE | REMPLACER par `PageAction` |
| U4 | Aucun composant d'import, de commentaire, d'affectation ou d'actions groupees dediees malgre D-077 | grep (0 fichier) ; `PageListe` porte `actionsGroupees` | MOYENNE | CREER au deuxieme usage (import de referentiels d'abord) |
| U5 | Mode sombre : aucune classe `dark:` ; contraste en plein soleil non traite | grep `dark:` (0) | FAIBLE | AMELIORER, sous reserve de decision du proprietaire (document 17) |

## 9. Gros fichiers (> 40 Ko)

| Fichier | Taille | Etat | Recommandation |
|---|---|---|---|
| `src/components/Tracking/LiveMapView.tsx` | 46 566 | mort | ABANDONNER |
| `src/components/Tracking/VehicleDetailModal.tsx` | 45 299 | mort | ABANDONNER |
| `src/components/Dispatch/DispatchView.tsx` | 41 055 | actif | REFACTORISER (onglets en fichiers) |
| `src/components/Pneus/EspacesPneus.tsx` | 40 116 | actif | REFACTORISER (un fichier par espace) |
| `supabase/migrations/20260903000000_base_reference.sql` | 398 594 | genere, ne pas editer | CONSERVER |

Plus gros bundles (minifies) : `DispatchView` 111,97 kB, `AdminSettingsView` 91,79 kB, `TripsView` 87,43 kB, `SuppliersView` 77,29 kB (document 25).

## 10. Dependances

| Dependance | Constat | Gravite | Recommandation |
|---|---|---|---|
| `@types/leaflet` en `dependencies` | types sans usage a l'execution | FAIBLE | DEPLACER en `devDependencies` |
| `leaflet` + `leaflet.css` | importes au demarrage (`index.css` l. 1, `CarteFlotte`) | HAUTE (poids) | CORRIGER (chargement differe) |
| Autres | `react`, `react-dom`, `@supabase/supabase-js`, `react-leaflet`, `lucide-react` : toutes utilisees | | CONSERVER |
| `npm ci` | avertissement : `esbuild@0.21.5` postinstall non couvert par `allowScripts` (build OK) | FAIBLE | CORRIGER la liste `allowScripts` |

## 11. Qualite, tests, exploitation

| ID | Constat | Preuve | Gravite | Recommandation |
|---|---|---|---|---|
| Q1 | 1 test unitaire rouge sur `main` (7 cles GPS manquantes dans la liste fermee) | `npx vitest run` : 402/405, echec `Search/recherche.test.ts` | MOYENNE | CORRIGER avant toute fusion (la CI locale echoue) |
| Q2 | E2E navigateur sur API simulee seulement | `e2e/api-simulee.ts`, 49 fichiers l'utilisent | MOYENNE | CREER un parcours J1 contre la base jetable |
| Q3 | Sauvegarde locale au VPS, aucune copie externe | `deploy/vps/sauvegarder.sh` l. 9 | HAUTE | CREER (cible a fournir par le proprietaire) |
| Q4 | `CLAUDE.md` etat connu perime (81 unitaires vs 405 executes par vitest, 398 appels `it`/`test` comptes statiquement ; 65 avertissements vs 41 ; 40 E2E vs 158 `test(` dans 50 specs, 51 fichiers avec `api-simulee.ts`) | `CLAUDE.md` ; mesures du 2026-11-22 | MOYENNE | CORRIGER |
| Q5 | Registre des decisions : D-152 a D-180 marques « non fusionnee, non deployee » alors que le code est sur `main` (et en production `cb04383` selon le cadre) | `docs/SIGTB_2.0_DECISIONS.md` l. 153-180 ; presence de `20261203090000_positions_gps.sql` sur `main` | MOYENNE | CORRIGER par erratum date (D-070) |
| Q6 | Commentaire de `menu.ts` contraire au contenu (entrees GPS dites retirees, remises par D-147) | `menu.ts` l. 22-26 et 41-45 | FAIBLE | CORRIGER |
| Q7 | `geofence-monitor` (410) conserve | `supabase/functions/geofence-monitor/index.ts` | FAIBLE | ABANDONNER par decision consignee |

## 12. Points incertains

- R-23 : la part de maintenance a la charge de KOGON (hors Neemba) n'est pas tranchee dans les documents lus ; HYPOTHESE : pneus et petits travaux.
- La RLS des tables a ecriture directe a ete verifiee sur le principe (politique generique en boucle) et non table par table sur une base rejouee.
