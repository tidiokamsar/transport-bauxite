# Lot T2. Ecritures serveur, pagination, performance

Redige le 2026-11-23 (`date -u`), commit `2118f4f`. Sources : doc 33 (T2), doc 07 (R-03 et section 4 : inventaire ligne a ligne des 44 ecritures directes ; R-04, R-07, R-15, R-24, L2), doc 25, doc 31 (S-4), doc 27 (section 6.2). Conventions : voir `T0_FONDATIONS.md`.

## 1. Objectif

Toute ecriture metier passe par une fonction serveur qui controle le droit, le perimetre de site, l'etat et journalise ; toute liste est complete (pagination serveur, compte exact) ; l'interface demarre vite sur reseau faible (bundle initial inferieur a 250 kB, cible du doc 33).

## 2. Perimetre et hors perimetre

| Perimetre | Hors perimetre |
|---|---|
| Les 44 ecritures directes du doc 07 section 4, par ordre de gravite (contrats et distances d'abord) ; journal commun des referentiels ; retrait des politiques d'ecriture directe apres bascule ; controle automatique dans `scripts/ci-qualite.sh` ; pagination serveur dans `PageListe` ; chargement differe de Leaflet et des vues lourdes ; code mort (R-15) et dependance de types (R-24) ; remplacement du moteur de recommandation v1 par v2 (L2) ; deuxieme vague d'archivage (KD-16) | Conversion des modales et `window.confirm` en pages (T4) ; decoupage de `AdminSettingsView.tsx` et `DispatchView.tsx` (T4) ; paie (retiree en T0-07, aucune fonction creee pour `payroll_records`) ; fusion des documents d'engin dans le moteur documentaire (T5) |

## 3. Decisions KOGON prealables

| Decision | Tickets | Comportement par defaut |
|---|---|---|
| KD-09 Ordres de travail KOGON face a Neemba | T2-10 | Garder les ordres pour les interventions a charge KOGON (pneus, petites reparations) ; fonctions creees pour ce perimetre |
| KD-16 Deuxieme vague d'archivage | T2-20 | Deplacement vers `archive_bolt` apres comptage et preuve d'absence de lecteur ; jamais de suppression |
| KD-17 Double authentification | T2-11 | La fonction de reglage refuse toute modification de `mfa_exige` hors administrateur, journalise, et l'ecran rappelle que l'activation est "toujours demander" |
| Dependances (regle CLAUDE.md) | T2-18 | Aucune nouvelle dependance ; `@types/leaflet` deplace en `devDependencies` |

## 4. Modele commun des fonctions d'ecriture

Chaque fonction A CREER suit le meme gabarit, deja utilise par `definir_objectif`, `definir_shift`, `definir_budget` :

| Element | Regle |
|---|---|
| Signature | `definir_<objet>(p_id uuid DEFAULT NULL, p_donnees jsonb, p_motif text DEFAULT NULL) RETURNS uuid` ; `p_id` NULL = creation |
| Securite | `SECURITY DEFINER SET search_path = ''` ; `REVOKE ... FROM PUBLIC, anon` ; `GRANT ... TO authenticated` |
| Controles | `has_module_write('<module>')` ; `site_permis(site)` pour les objets rattaches a un site (D-038, D-039) ; transition d'etat autorisee ; motif obligatoire pour desactivation, levee, statut |
| Journal | Journal metier existant quand il existe (`journal_contrats`, `journal_flotte`, `journal_comptes`) ; sinon `journal_referentiels` (T2-01) : table, identifiant, operation, avant, apres, auteur, horodatage, motif ; append-only (`garde_journal_append_only`) |
| Suppression | Jamais de `DELETE` metier : desactivation ou archivage motive |

## 5. Tickets

### T2-01. Journal commun des referentiels RI

| Champ | Contenu |
|---|---|
| Description | Creer le journal append-only des referentiels sans journal propre, et la fonction interne d'ecriture appelee par les fonctions `definir_*` de ce lot. |
| Fichiers | Aucun |
| SQL | A CREER table `journal_referentiels` (RLS active, lecture admin et chef du module, aucune ecriture directe) ; A CREER fonction interne `public.journaliser_referentiel(p_table text, p_id uuid, p_operation text, p_avant jsonb, p_apres jsonb, p_motif text)` non executable par `authenticated` ; declencheur `garde_journal_append_only` (existant) |
| Migration | `20261210090000_t2_journal_referentiels.sql` |
| Ecrans, routes | Onglet Historique des fiches de referentiel (`?onglet=historique`) |
| Droits | Lecture : admin ; chef du module pour ses tables |
| Acceptation | `UPDATE` et `DELETE` sur le journal refuses ; une ligne par operation, avant et apres renseignes |
| Tests | pgTAP `98_t2_contrats_journal.test.sql` (partie journal) |
| Dependances | T0 |
| Estimation, risque | S ; faible |
| Retour arriere | Table conservee (additive) ; fonctions appelantes revertees si besoin |

### T2-02. Contrats, versions, tarifs, engagements par fonctions serveur RI

| Champ | Contenu |
|---|---|
| Description | Remplacer les ecritures directes `Contrats/ActionContrat.tsx:83` (statut de `contrats`) et `Contrats/Formulaires.tsx:75, 97, 102` et `ecrire()` l. 170, 270, 319 (`contrats`, `contrat_versions`, `contrat_tarifs`, `contrat_engagements`). Les tarifs en vigueur restent proteges par `garde_tarif_en_vigueur` et modifiables par `modifier_tarif_par_avenant` (D-079) ; les avenants par `creer_avenant`. |
| Fichiers | `src/components/Contrats/ActionContrat.tsx`, `src/components/Contrats/Formulaires.tsx` |
| SQL | A CREER `definir_contrat`, `changer_statut_contrat(p_contrat uuid, p_statut text, p_motif text)`, `definir_tarif_brouillon` (version non en vigueur seulement), `definir_engagement_contrat` ; journal `journal_contrats` (declencheur `journaliser_contrats` existant) |
| Migration | `20261210100000_t2_contrats_fonctions.sql` |
| Ecrans, routes | `/finance/contrats/nouveau`, `/finance/contrats/:id/modifier`, `/finance/contrats/:id/tarifs`, `/finance/contrats/:id/resilier` |
| Droits | `contracts` ecriture ; role `contract_manager` (D-026) |
| Acceptation | `grep -n "from('contrat" src/components/Contrats` ne trouve plus d'`insert`, `update`, `upsert` ; un tarif d'une version en vigueur ne peut etre modifie que par avenant ; chaque operation dans `journal_contrats` |
| Tests | pgTAP 98 (droit, statut motive, tarif en vigueur refuse) ; E2E `e2e/contrats.spec.ts`, `e2e/contrats-finance.spec.ts` |
| Dependances | T2-01 |
| Estimation, risque | L ; argent (tarifs de facturation) |
| Retour arriere | Revert de l'interface ; les fonctions restent sans appelant ; les politiques directes ne sont retirees qu'en T2-15 |

### T2-03. Comites de contrat

| Champ | Contenu |
|---|---|
| Description | `Contrats/ComitesView.tsx:47, 59, 64` ecrit `comites_contrat`, `comite_actions`. |
| Fichiers | `src/components/Contrats/ComitesView.tsx` |
| SQL | A CREER `definir_comite`, `definir_action_comite`, `cloturer_action_comite` ; journal `journal_contrats` ou `journal_referentiels` |
| Migration | `20261210100000_t2_contrats_fonctions.sql` |
| Ecrans, routes | `/finance/comites` (conversion en pages : T4) |
| Droits | `contracts` ecriture |
| Acceptation | Plus aucune ecriture directe dans le fichier ; actions journalisees |
| Tests | pgTAP 98 |
| Dependances | T2-01 |
| Estimation, risque | S ; faible |
| Retour arriere | Revert |

### T2-04. Distances de reference RI

| Champ | Contenu |
|---|---|
| Description | `Trips/KilometrageView.tsx:124, 129` insere et desactive `distances_reference`, base de la facturation au km (D-033). Fonction serveur avec motif, version et separation : la personne qui definit une distance ne la valide pas (meme principe que `kilometrage_validation_separee`, D-043). |
| Fichiers | `src/components/Trips/KilometrageView.tsx` |
| SQL | A CREER `definir_distance_reference`, `desactiver_distance_reference(p_id uuid, p_motif text)` ; table `distances_reference` (`20261115150000_releves_kilometriques.sql`) ; `journal_referentiels` |
| Migration | `20261210110000_t2_distances_reference.sql` |
| Ecrans, routes | `/operations/kilometrage` |
| Droits | `trips` ecriture ; separation par `separation_violee` |
| Acceptation | Desactivation sans motif refusee ; une distance utilisee par une facture emise n'est jamais modifiee (nouvelle version) |
| Tests | pgTAP `99_t2_distances_reference.test.sql` ; E2E `e2e/kilometrage.spec.ts` |
| Dependances | T2-01 |
| Estimation, risque | M ; argent |
| Retour arriere | Revert ; fonctions sans appelant |

### T2-05. Engins

| Champ | Contenu |
|---|---|
| Description | `Vehicles/FormulaireVehicule.tsx:45, 48` ecrit `vehicles`. Les actions existantes (`suspendre_vehicule`, `reformer_vehicule`, `remettre_en_service_vehicule`, `definir_propriete_vehicule`) sont conservees. |
| Fichiers | `src/components/Vehicles/FormulaireVehicule.tsx` |
| SQL | A CREER `definir_vehicule` ; garde de site D-039 existante ; journal `journal_flotte` |
| Migration | `20261210120000_t2_flotte_fonctions.sql` |
| Ecrans, routes | `/flotte/engins/nouveau`, `/flotte/engins/:id/modifier` |
| Droits | `vehicles` ecriture, `site_permis` |
| Acceptation | Creation et modification journalisees ; hors perimetre de site refuse |
| Tests | pgTAP `100_t2_flotte.test.sql` ; E2E `e2e/flotte.spec.ts` |
| Dependances | T2-01 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T2-06. Chauffeurs et habilitations

| Champ | Contenu |
|---|---|
| Description | `Drivers/FormulaireChauffeur.tsx:47, 50`, `Drivers/ActionChauffeur.tsx:58` (`drivers`) ; `Drivers/HabilitationsView.tsx:58, 65, 69` (`habilitations_chauffeur`, `habilitations_requises`, dont un `delete`). Les habilitations sont des contraintes d'affectation du dispatch. |
| Fichiers | Les trois fichiers cites |
| SQL | A CREER `definir_chauffeur`, `changer_statut_chauffeur(p_id uuid, p_statut text, p_motif text)`, `definir_habilitation_chauffeur`, `retirer_habilitation_chauffeur` (desactivation motivee, remplace le `delete`), `definir_habilitation_requise` ; garde `garde_archivage_chauffeur` existante |
| Migration | `20261210120000_t2_flotte_fonctions.sql` |
| Ecrans, routes | `/flotte/chauffeurs/*`, `/flotte/habilitations/*` |
| Droits | `drivers` ecriture, `site_permis` |
| Acceptation | Plus aucun `delete` client ; retrait d'habilitation motive et journalise |
| Tests | pgTAP 100 ; E2E `e2e/habilitations.spec.ts` |
| Dependances | T2-01 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T2-07. Documents des engins

| Champ | Contenu |
|---|---|
| Description | `Documents/VehicleDocumentModal.tsx:59, 60` et `VehicleDocumentsView.tsx:56` ecrivent `vehicle_documents` (table Bolt). Fonction serveur ; la piece passe par `enregistrer_piece_jointe`. La fusion complete avec le moteur documentaire (doc 07 D6) est reportee en T5-14. |
| Fichiers | Les deux fichiers cites |
| SQL | A CREER `definir_document_vehicule`, `archiver_document_vehicule(p_id uuid, p_motif text)` |
| Migration | `20261210120000_t2_flotte_fonctions.sql` |
| Ecrans, routes | `/flotte/documents/*` |
| Droits | `vehicles` ecriture |
| Acceptation | Archivage motive ; piece jointe obligatoire si le type de document l'exige (parametrage existant) |
| Tests | pgTAP 100 |
| Dependances | T2-01 |
| Estimation, risque | S ; faible |
| Retour arriere | Revert |

### T2-08. Sites, fermetures, organisations RI

| Champ | Contenu |
|---|---|
| Description | `Sites/FormulaireSite.tsx:60, 63`, `Sites/ActionSite.tsx:57` (`sites`) ; `Sites/InfrastructuresView.tsx:72, 79` (`fermetures_site`, contrainte du dispatch via `garde_dispatch_site_ferme`) ; `Settings/AdminSettingsView.tsx:67` (`organisations`). |
| Fichiers | Les quatre fichiers cites |
| SQL | A CREER `definir_site`, `changer_statut_site`, `declarer_fermeture_site`, `lever_fermeture_site(p_id uuid, p_motif text)`, `definir_organisation` ; `auteur_infrastructure_site` existante |
| Migration | `20261210130000_t2_sites_fonctions.sql` |
| Ecrans, routes | `/admin/sites/*`, `/admin/infrastructures`, `/admin/organisations` |
| Droits | `settings` ecriture (sites), `trips` (fermetures, doc 20), admin (organisations) |
| Acceptation | Levee de fermeture motivee ; une fermeture active bloque toujours l'affectation (test existant 30 vert) |
| Tests | pgTAP `101_t2_sites_cuves.test.sql` ; E2E `e2e/infrastructures.spec.ts` |
| Dependances | T2-01 |
| Estimation, risque | M ; RLS de perimetre |
| Retour arriere | Revert |

### T2-09. Cuves de carburant

| Champ | Contenu |
|---|---|
| Description | `Fuel/PagesStockage.tsx:197, 206, 294` ecrit `stockages_carburant` (creation, modification, activation). |
| Fichiers | `src/components/Fuel/PagesStockage.tsx` |
| SQL | A CREER `definir_stockage_carburant`, `changer_statut_stockage_carburant(p_id uuid, p_actif boolean, p_motif text)` ; `stockage_ecrivable` existante |
| Migration | `20261210130000_t2_sites_fonctions.sql` |
| Ecrans, routes | `/carburant/cuves/*` |
| Droits | `fuel` ecriture |
| Acceptation | Desactivation refusee si solde non nul (`solde_stockage_carburant`), sinon motivee |
| Tests | pgTAP 101 ; E2E `e2e/stocks-carburant.spec.ts` |
| Dependances | T2-01 |
| Estimation, risque | S ; faible |
| Retour arriere | Revert |

### T2-10. Ordres de travail et plans preventifs (KD-09)

| Champ | Contenu |
|---|---|
| Description | `Maintenance/ActionOrdre.tsx:133, 134` (demarrage, fin), `FormulaireOrdre.tsx:49, 55` (`maintenance_orders`) ; `ActionPlanPreventif.tsx:53`, `FormulairePlanning.tsx:42, 47` (`maintenance_schedules`). Existants conserves : `annuler_ordre_travail`, `numeroter_ordre_travail`, `garde_ordre_travail`, `ordre_travail_permis`. |
| Fichiers | Les quatre fichiers cites |
| SQL | A CREER `definir_ordre_travail`, `demarrer_ordre_travail`, `cloturer_ordre_travail` (sortie de stock des pieces consommees, regle doc 20), `definir_plan_preventif`, `changer_statut_plan_preventif` |
| Migration | `20261210140000_t2_maintenance_stocks_fonctions.sql` |
| Ecrans, routes | `/maintenance/ordres/*`, `/maintenance/preventif/*` |
| Droits | `maintenance` ecriture |
| Acceptation | Transitions controlees serveur (cree, demarre, cloture, annule) ; cloture sans pieces declarees possible, avec pieces : mouvement de stock cree |
| Tests | pgTAP `102_t2_maintenance_stocks.test.sql` ; E2E existants maintenance |
| Dependances | T2-01 ; KD-09 |
| Estimation, risque | M ; perimetre metier a confirmer |
| Retour arriere | Revert |

### T2-11. Articles et depots de stock

| Champ | Contenu |
|---|---|
| Description | `Stock/FormulaireStock.tsx:74, 79, 128` et `Stock/ActionStock.tsx:75` ecrivent `stock_items`, `warehouses` (les mouvements passent deja par le serveur). |
| Fichiers | Les deux fichiers cites |
| SQL | A CREER `definir_article_stock`, `definir_depot`, `changer_statut_article_stock` |
| Migration | `20261210140000_t2_maintenance_stocks_fonctions.sql` |
| Ecrans, routes | `/achats/stocks/*` |
| Droits | `stock` ecriture |
| Acceptation | Desactivation refusee si stock disponible non nul (`stock_disponible`) |
| Tests | pgTAP 102 ; E2E `e2e/stocks-magasin.spec.ts` |
| Dependances | T2-01 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T2-12. Controles avant depart et reglages serveur RI

| Champ | Contenu |
|---|---|
| Description | `Hse/ControlesDepartView.tsx:75, 79, 84` (`points_controle_depart`, `settings`) ; `Settings/ReglagesServeur.tsx:36` et `Auth/SecuriteCompte.tsx:72` (`settings`, dont `mfa_exige`). Une fonction unique de reglage, liste blanche des cles modifiables par module, `mfa_exige` reservee a l'administrateur et journalisee. |
| Fichiers | Les trois fichiers cites |
| SQL | A CREER `definir_point_controle_depart`, `definir_reglage(p_cle text, p_valeur jsonb, p_motif text)` ; `valider_reglage` existante (controle de valeur) reutilisee |
| Migration | `20261210150000_t2_reglages_admin_fonctions.sql` |
| Ecrans, routes | `/rh-hse/controles-depart`, `/admin/reglages`, `/mon-compte/securite` |
| Droits | `trips` (points de controle, doc 20) ; admin (reglages) |
| Acceptation | Cle hors liste blanche refusee ; toute modification journalisee avec avant et apres |
| Tests | pgTAP `103_t2_reglages_admin.test.sql` ; E2E `e2e/double-authentification.spec.ts` |
| Dependances | T2-01 ; KD-17 |
| Estimation, risque | M ; securite |
| Retour arriere | Revert |

### T2-13. Fiche societe et profils RI

| Champ | Contenu |
|---|---|
| Description | `Settings/FicheSociete.tsx:58` (`societe`, mentions de facture) ; `Settings/UserModal.tsx:212` (`profiles`). La garde `20260903090000_protect_profiles_role_escalation.sql` reste. |
| Fichiers | Les deux fichiers cites |
| SQL | A CREER `definir_societe`, `modifier_profil_utilisateur` (champs non sensibles ; role et droits restent par `definir_droit_module` et les fonctions de compte existantes) ; journal `journal_comptes` |
| Migration | `20261210150000_t2_reglages_admin_fonctions.sql` |
| Ecrans, routes | `/admin/reglages` (fiche societe), `/admin/utilisateurs/:id` |
| Droits | admin |
| Acceptation | Changement de role par cette fonction refuse ; mentions de facture journalisees |
| Tests | pgTAP 103 ; E2E `e2e/organisation.spec.ts` |
| Dependances | T2-01 |
| Estimation, risque | S ; securite |
| Retour arriere | Revert |

### T2-14. Ecritures techniques restantes

| Champ | Contenu |
|---|---|
| Description | `contexts/AuthContext.tsx:153` (`profiles.last_login`) ; `contexts/LanguageContext.tsx:49` (`user_preferences`) ; `QuickActions/QuickActionsPanel.tsx:43` (`quick_actions_log`, ABANDONNER) ; `contexts/AuthContext.tsx:314` (`signUp` jamais appele, code mort). |
| Fichiers | Les trois fichiers cites |
| SQL | A CREER `marquer_connexion()` (met `last_login` de `auth.uid()` seulement), `definir_preference(p_cle text, p_valeur jsonb)` |
| Migration | `20261210150000_t2_reglages_admin_fonctions.sql` |
| Ecrans, routes | Connexion, preferences |
| Droits | Compte connecte, sur ses propres lignes |
| Acceptation | `signUp` et `QuickActionsPanel` retires ; `last_login` d'un autre compte non modifiable |
| Tests | pgTAP 103 ; E2E `e2e/connexion.spec.ts` |
| Dependances | T2-01 |
| Estimation, risque | S ; nul |
| Retour arriere | Revert |

### T2-15. Retrait des politiques d'ecriture directe RI

| Champ | Contenu |
|---|---|
| Description | Apres bascule de tous les ecrans (T2-02 a T2-14), retirer, pour les tables converties, les politiques generiques `ecriture_module FOR ALL USING has_module_write(...)` posees en boucle par `20261110090000_droits_par_role.sql` (l. 100 a 103), en conservant les politiques de lecture. Migration distincte, apres deploiement des ecrans. |
| Fichiers | Aucun |
| SQL | `DROP POLICY IF EXISTS ecriture_module ON public.<table>` pour la liste exacte des tables converties ; `CREATE POLICY` de lecture inchangees |
| Migration | `20261210190000_t2_retrait_ecriture_directe.sql` |
| Ecrans, routes | Tous ceux du lot |
| Droits | Ecriture uniquement par fonctions `SECURITY DEFINER` |
| Acceptation | Given un compte avec `has_module_write('contracts')`, When `insert` direct sur `contrats` via PostgREST, Then refus RLS ; lecture inchangee ; tous les E2E verts |
| Tests | pgTAP `104_t2_ecriture_directe_fermee.test.sql` (une assertion par table : aucune politique d'ecriture pour `authenticated`) |
| Dependances | T2-02 a T2-14 deployes |
| Estimation, risque | M ; RLS : revue independante obligatoire ; un ecran oublie casserait en production |
| Retour arriere | Migration inverse recreant les politiques `ecriture_module` a l'identique |

### T2-16. Controle automatique des ecritures directes

| Champ | Contenu |
|---|---|
| Description | Ajouter a `scripts/ci-qualite.sh` un controle qui echoue si `src/` contient `.insert(`, `.update(`, `.upsert(` ou `.delete(` sur une table metier hors liste blanche documentee (stockage des pieces par l'API storage, tables techniques eventuelles). |
| Fichiers | `scripts/ci-qualite.sh`, `.github/ci-baseline.env` (compteur a 0) |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Aucun |
| Droits | Sans objet |
| Acceptation | Branche de test reintroduisant un `.insert` sur `contrats` : CI rouge |
| Tests | Le controle lui-meme |
| Dependances | T2-14 |
| Estimation, risque | S ; nul |
| Retour arriere | Retrait du controle |

### T2-17. Pagination, filtres et tri serveur dans `PageListe`

| Champ | Contenu |
|---|---|
| Description | `ui/PageListe.tsx` (274 lignes) charge tout et tronque a 1 000 lignes sans avertissement (R-04). Requete paginee `.range()`, `count: 'exact'`, filtres et tri traduits en requete PostgREST depuis l'etat d'adresse de `ui/liste.ts` (`?q=&f.statut=&tri=&page=&taille=`, doc 20) ; message explicite si un module ne peut pas etre pagine (fonction RPC non paginee) ; export CSV par lots. Migrer les 32 modules sur `PageListe`. |
| Fichiers | `src/components/ui/PageListe.tsx`, `src/components/ui/liste.ts` ; modules utilisateurs (constat `grep -rl "ui/PageListe" src`) |
| SQL | Index de tri manquants constates par `EXPLAIN` dans le rejeu (aucun index suppose) ; `20261128150000_lot9_index_performance.sql` existe deja |
| Migration | `20261210160000_t2_index_listes.sql` (seulement si des index manquent) |
| Ecrans, routes | Toutes les listes |
| Droits | Inchanges (RLS) |
| Acceptation | Liste de 5 000 lignes generees et etiquetees dans le rejeu : compte exact affiche, page 50 atteignable, filtre serveur ; aucune troncature silencieuse |
| Tests | vitest `liste.test.ts` (traduction filtres vers requete) ; E2E `e2e/pages-standard.spec.ts` |
| Dependances | T0 |
| Estimation, risque | L ; regression d'ecran couverte par E2E |
| Retour arriere | Revert ; index conserves |

### T2-18. Chargement differe de Leaflet et des vues lourdes

| Champ | Contenu |
|---|---|
| Description | Bundle initial 607 kB (doc 25), Leaflet et `leaflet.css` importes au demarrage (`src/index.css` l. 1, `Dashboard/CarteFlotte.tsx`). Charger Leaflet et `react-leaflet` uniquement dans les ecrans cartographiques (`lazy`), ainsi que `DispatchView`, `AdminSettingsView`, `TripsView`, `SuppliersView` (plus gros morceaux, doc 07 section 9). Deplacer `@types/leaflet` en `devDependencies` (R-24) et completer `allowScripts` pour `esbuild` (doc 07 section 10). |
| Fichiers | `src/index.css`, `src/components/Dashboard/CarteFlotte.tsx`, `src/components/Carte/CarteCommune.tsx`, `src/App.tsx`, `package.json` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Toutes (demarrage) |
| Droits | Sans objet |
| Acceptation | `npm run build` : morceau d'entree inferieur a 250 kB (mesure avant et apres jointe a la PR) ; aucune nouvelle dependance |
| Tests | E2E `e2e/tableau-de-bord.spec.ts` (carte chargee a la demande) |
| Dependances | T0-06 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T2-19. Code mort et fonction aleatoire residuelle (R-15)

| Champ | Contenu |
|---|---|
| Description | Retirer les 7 fichiers morts identifies par le doc 07 R-15 (dont `Tracking/LiveMapView.tsx` 46 566 o et `Tracking/VehicleDetailModal.tsx` 45 299 o) ; liste exacte reconstituee par analyse des imports avant suppression, jointe a la PR. Les lectures de `geofence_zones` disparaissent avec eux (doc 07 T2). |
| Fichiers | `src/components/Tracking/LiveMapView.tsx`, `src/components/Tracking/VehicleDetailModal.tsx`, autres selon l'analyse ; `src/App.tsx` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | `/plus-tard/*` (adresses conservees avec bandeau, doc 20 section 3.11) |
| Droits | Sans objet |
| Acceptation | `tsc` et build verts ; aucune importation residuelle ; avertissements lint en baisse (cliquet) |
| Tests | Suite existante |
| Dependances | T0-06 |
| Estimation, risque | S ; nul |
| Retour arriere | Revert |

### T2-20. Recommandation de dispatch : v2 serveur seule (L2)

| Champ | Contenu |
|---|---|
| Description | Deux moteurs actifs dans `Dispatch/DispatchView.tsx` : v1 navigateur (`Dispatch/recommandation.ts`, importe l. 20, appele l. 259) et v2 serveur (`recommander_affectations`, D-163). Garder v2 seul ; conserver de `recommandation.ts` uniquement les types ; realigner le test 86 (doc 09 E-08). |
| Fichiers | `src/components/Dispatch/DispatchView.tsx`, `src/components/Dispatch/recommandation.ts` et son test |
| SQL | Lecture `recommander_affectations` ; decision par `decider_affectation` (inchange) |
| Migration | Aucune |
| Ecrans, routes | `/operations/dispatch` |
| Droits | `trips` |
| Acceptation | Une seule source de recommandation affichee ; decision humaine inchangee (CDC 11.5) |
| Tests | pgTAP `86_dispatch_recommandation.test.sql` realigne ; E2E `e2e/dispatch.spec.ts` |
| Dependances | T0 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T2-21. Deuxieme vague d'archivage des tables Bolt (KD-16) RI

| Champ | Contenu |
|---|---|
| Description | Le doc 27 section 6.2 liste des candidates (A VERIFIER). Pour chaque table : comptage en production (lecture seule, sur autorisation), preuve d'absence de lecteur (`grep` dans `src`, `supabase/functions`, `android`, fonctions SQL), sauvegarde verifiee, puis `ALTER TABLE ... SET SCHEMA archive_bolt` (reversible, meme procede que D-071). Aucune suppression. |
| Fichiers | Aucun |
| SQL | Tables listees au doc 27 apres verification ; schema `archive_bolt` existant |
| Migration | `20261210200000_t2_archive_bolt_vague2.sql` |
| Ecrans, routes | Aucun |
| Droits | Sans objet |
| Acceptation | Liste finale jointe a la PR avec comptage et preuve de non-lecture par table ; test 57 toujours vert |
| Tests | pgTAP `105_t2_archive_vague2.test.sql` (tables absentes de `public`, presentes dans `archive_bolt`) |
| Dependances | T2-15 ; KD-16 |
| Estimation, risque | M ; risque : lecteur oublie (verification par E2E complets) |
| Retour arriere | Migration inverse `SET SCHEMA public` |

## 6. Ordre et dependances

```mermaid
flowchart LR
  T0[Lot T0] --> J[T2-01 journal]
  J --> C[T2-02 a T2-14 fonctions par domaine]
  C --> P[T2-15 retrait politiques] --> A[T2-21 archivage]
  C --> Q[T2-16 controle CI]
  T0 --> L[T2-17 pagination]
  T0 --> B[T2-18 bundle]
  T0 --> M[T2-19 code mort]
  T0 --> R[T2-20 reco v2]
```

T2 se deroule en parallele de T1 (deux developpeurs). Les tickets T2-02 et T2-04 (montants factures) passent en premier.

## 7. Synthese

| Tickets | Estimation | Migrations proposees | pgTAP |
|---|---|---|---|
| 21 (S x 8, M x 11, L x 2) | 53 a 91 jours | `20261210090000` a `20261210200000` (10 fichiers dont 1 conditionnel) | 98 a 105 |

## 8. Definition de termine du lot

1. Le controle T2-16 est actif et vert : plus aucune ecriture client sur une table metier.
2. Les politiques d'ecriture directe des tables converties sont retirees (test 104) apres deploiement des ecrans et accord du proprietaire.
3. Toute liste affiche un compte exact et se pagine cote serveur.
4. Morceau d'entree du build inferieur a 250 kB, mesure jointe.
5. Tickets RI relus par un agent distinct ; rejeu complet vert ; aucune table supprimee.
