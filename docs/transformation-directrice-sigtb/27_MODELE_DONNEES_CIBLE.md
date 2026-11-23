# 27. Modele de donnees cible

Groupe F. Redige le 2026-11-22 (`date -u`) sur `main` `ea79b53`, par lecture des 129 fichiers de `supabase/migrations` (base de reference `20260903000000_base_reference.sql` lue par recherche), du code `src/`, `supabase/functions/`, `android/` et des tests `supabase/tests/database/`. Complete `docs/SIGTB_DATA_MODEL.md` et `docs/SIGTB_2.0_DATABASE_MODEL.md` sans les remplacer. Les comptages viennent de commandes `grep` rejouables (section 9).

## 1. Chiffres de reference

| Mesure | Valeur | Methode |
|---|---|---|
| Tables creees par les migrations | 353 noms distincts | `CREATE TABLE` (213 `IF NOT EXISTS`, 140 dans la base de reference) |
| Tables supprimees | 1 (`pesees_doubles`) | `20261113120000_retire_table_pesees_doubles.sql` l. 20 |
| Tables deplacees dans `archive_bolt` | 38 | `20261120120000_archive_tables_sans_politique.sql` ; test 57 |
| Tables du schema `public` | **314** | 353 - 1 - 38 |
| Vues | 90 noms distincts | `CREATE [OR REPLACE] VIEW` |
| Tables lues ou ecrites par `src`/Edge via `.from('x')` | 188 tables publiques sur 314 | intersection avec la liste des `.from(` (260 noms, vues comprises) |
| Tables publiques jamais citees par `.from(` | 126 | dont une majorite lue par fonctions et vues (journaux, lignes) ; voir section 6 |
| Tables publiques a RLS active sans politique | 0 attendu | assertion du test `57_archive_tables_sans_politique.test.sql` (« plus aucune table publique a RLS active sans politique ») ; non verifie en production dans cette session |
| Schemas | `public`, `archive_bolt`, `extensions` (uuid-ossp, pgcrypto, btree_gist, PostGIS si disponible), `auth` et `storage` (services Supabase) | migrations citees |

## 2. Niveaux de verite (provenance)

Chaque donnee porte un niveau de verite ; une valeur d'un niveau inferieur ne remplace jamais une valeur d'un niveau superieur, elle est rapprochee et l'ecart est trace.

| Niveau | Definition | Exemples de tables | Regle |
|---|---|---|---|
| N1 Officiel externe | Document emis par un tiers faisant foi | `releves_cbg`, `releves_cbg_lignes` (import CBG), `factures_fournisseur` (Neemba), `livraisons_carburant_cbg` | Jamais modifie ; annulation par nouvelle ligne |
| N2 Preuve interne validee | Saisie d'une piece, validee par une autre personne (D-138) | `tickets_pesee_cbg` + `pieces_jointes`, `fiches_terrain` validees, `releves_compteur` | Rectification par evenement (`rectifications_tickets_pesee_cbg`, `remplace_releve_id`) |
| N3 Declaration terrain | Saisie non encore validee | `evenements_operationnels` (`statut = a_qualifier`), `releves_terrain_kogon`, `sync_mobile_operations` | « Rien ne compte avant validation » |
| N4 Detection | Calcul serveur ou capteur | `positions_gps` (qualite calculee), `evenements_geographiques`, `trip_events.origine = 'detecte'` | Etiquetee, jamais promue sans decision humaine |
| N5 Parametrage | Regle ou referentiel | `contrat_tarifs`, `parametres_tolerance_pesee`, `settings`, `regles_controle` | Versionne et journalise |
| N6 Derive | Agregat recalculable | vues d'indicateurs, `positions_gps_agregats`, `rapports_figes` (fige mais derive) | Expose periode, source, heure (regle 5) |

## 3. Objets metier cibles (chaine J1 et J2)

| Objet | Table | Identifiant | Proprietaire (module, droit) | Etats | Historique | Contraintes cles | Verite |
|---|---|---|---|---|---|---|---|
| Objectif de production | `objectifs_production` | uuid, version | planning | versionne, annule | versions conservees | `definir_objectif`/`annuler_objectif` (D-023) | N5 |
| Poste | `postes` | uuid ; `shift_id` vers `work_shifts` (modele d'horaire) | planning | ouvert, clos, valide | `postes_journal`, `postes_evenements` | cloture et validation par deux personnes (`separation_violee`) | N2 |
| Decision de dispatch | `decisions_dispatch` | uuid | trips | proposee, refusee, appliquee | ligne par decision | contraintes serveur de `decider_affectation` (D-024) | N2 |
| Voyage (rotation) | `trips` | uuid + `reference` | trips | `etat` pilote ; `status` (enum Bolt) derive par declencheur (`statut_depuis_etat`, `20261110120000_cycle_voyage.sql` l. 127, 162) | `trip_events` immuable | `creer_voyage`/`avancer_voyage` seuls (garde `trips_garde_cycle`) | N2 |
| Releve kilometrique | `releves_compteur` | uuid | trips | actif, remplace | `remplace_releve_id` | un releve remplace reste lisible | N2 |
| Ticket de pesee CBG | `tickets_pesee_cbg` | uuid + numero | trips | saisi, rectifie | `rectifications_tickets_pesee_cbg` | lie a `trip_id`, `fiche_id`, `site_id` | N2 |
| Releve CBG | `releves_cbg`, `releves_cbg_lignes` | uuid | invoices | importe, annule | annulation tracee | import CSV (D-050, `20261116150000_releves_cbg.sql`) ; pesee a deux sources D-081 | N1 |
| Rapprochement | `rapprochements_pesee` (+ `passes_rapprochement_pesee`) | uuid | invoices | concordant, ecart, anomalie | `anomalies_pesee`, `journal_anomalies_pesee` | tolerances `parametres_tolerance_pesee` | N4 puis N2 |
| Reconciliation de periode | `reconciliations`, `reconciliation_lignes` | uuid | invoices | ouverte, cloturee | lignes decidees (`decide_par`) | `contrat_id`, sites | N2 |
| Facture CBG | `factures`, `facture_lignes` | uuid, numero a l'emission | invoices | brouillon, signee, emise, avoir | `factures_journal` ; `facture_origine_id` pour l'avoir | signature par `director` seulement (D-029) ; `garde_aal2` si `mfa_exige` | N2 |
| Encaissement | `encaissements` (+ `relances`) | uuid | invoices | saisi, annule | journal | lie a `facture_id` | N2 |
| Contrat | `contrats`, `contrat_versions`, `contrat_tarifs` | uuid ; tarif par engin, categorie ou unique (D-033) | contracts | versionne | `journal_contrats` | unite parametrable, aucun taux code | N5 |
| Pointage engin | `pointages_engins` | uuid | maintenance | saisi | via `fiches_terrain` | garde `site_permis` (D-039) | N2 |
| Immobilisation | `immobilisations` | uuid | maintenance | declaree, cloturee | `immobilisations_journal` | met a jour le statut de l'engin (D-022) | N2 |
| Facture loueur | `factures_fournisseur`, `_lignes` | uuid | invoices | saisie, controlee | journal | controle dans l'unite du tarif (D-032, D-033) | N1 |
| Carburant | `stockages_carburant`, `receptions_carburant`, `mouvements_carburant`, `inventaires_carburant`, `livraisons_carburant_cbg`, `factures_carburant_cbg` | uuid | fuel | saisi, annule par contre-mouvement (`annule_mouvement_id`) | `journal_factures_carburant_cbg` | aucun solde modifiable directement | N1/N2 |
| Pneu | `tires` (registre repris, `20261116210000_cycle_vie_pneus.sql` l. 4) + `pneus_*` | uuid | maintenance | monte, demonte, rechape, rebut | `pneus_operations` | pneumatiques a la charge de KOGON | N2 |
| Piece justificative | `pieces_jointes` + bucket `pieces` | uuid + chemin | module de l'objet | en_attente, confirmee, annulee | jamais supprimee | type et taille controles | N2 |
| Appareil | `iot_devices` (registre unique, D-152) | uuid, `device_id` | gps_tracking | en_attente, actif, suspendu, revoque, remplace | `appareils_evenements` immuable | jeton hache (`jeton_hash`), exclusion d'association | N5 |
| Position | `positions_gps` | uuid, `client_id` | gps_tracking | brute, qualifiee | purge journalisee (`positions_gps_purges`) | heure de capture et de reception, jamais d'interpolation (D-156) | N4 |

## 4. Diagrammes entite-relation par domaine

### 4.1 Chaine J1 : exploitation, pesee, facturation

```mermaid
erDiagram
  sites ||--o{ postes : "site_id"
  work_shifts ||--o{ postes : "shift_id (modele)"
  work_shifts ||--o{ objectifs_production : "shift_id"
  trips ||--o{ trip_events : "journal immuable"
  trips ||--o{ decisions_dispatch : "trip_id"
  vehicles ||--o{ decisions_dispatch : "vehicle_id, loader_vehicle_id"
  drivers ||--o{ decisions_dispatch : "driver_id"
  trips ||--o{ releves_compteur : "trip_id"
  trips ||--o{ tickets_pesee_cbg : "trip_id"
  fiches_terrain ||--o{ tickets_pesee_cbg : "fiche_id"
  fiches_terrain ||--o{ fiches_rotations_lignes : "fiche_id"
  trips ||--o{ fiches_rotations_lignes : "trip_id"
  releves_cbg ||--o{ releves_cbg_lignes : "releve_id"
  releves_cbg_lignes ||--o{ rapprochements_pesee : "ligne_id"
  trips ||--o{ rapprochements_pesee : "trip_id"
  releves_terrain_kogon ||--o{ rapprochements_pesee : "releve_kogon_id"
  contrats ||--o{ reconciliations : "contrat_id"
  reconciliations ||--o{ reconciliation_lignes : "reconciliation_id"
  trips ||--o{ reconciliation_lignes : "trip_id"
  reconciliations ||--o{ factures : "reconciliation_id"
  factures ||--o{ facture_lignes : "facture_id"
  factures ||--o{ factures : "facture_origine_id (avoir)"
  factures ||--o{ encaissements : "facture_id"
```

Preuves : colonnes `REFERENCES` des `CREATE TABLE` (`20261113100000`, `20261116150000`, `20261121180000`, `20261111120000`, `20261111180000`, `20261116090000`, `20261110180000`, `20261115150000`, `20261121215000`, `20261110150000`).

### 4.2 Chaine J2 : couts

```mermaid
erDiagram
  contrats ||--o{ contrat_versions : "contrat_id"
  contrat_versions ||--o{ contrat_tarifs : "version_id"
  vehicles ||--o{ contrat_tarifs : "engin (D-033)"
  fiches_terrain ||--o{ pointages_engins : "fiche_id"
  vehicles ||--o{ pointages_engins : "vehicle_id"
  vehicles ||--o{ immobilisations : "vehicle_id"
  contrats ||--o{ factures_fournisseur : "contrat_id"
  factures_fournisseur ||--o{ factures_fournisseur_lignes : "facture_id"
  vehicles ||--o{ factures_fournisseur_lignes : "vehicle_id"
  factures_fournisseur ||--o{ paiements_fournisseur : "facture_fournisseur_id"
  purchase_orders ||--o{ paiements_fournisseur : "purchase_order_id"
  stockages_carburant ||--o{ mouvements_carburant : "stockage_id"
  receptions_carburant ||--o{ mouvements_carburant : "reception_id"
  inventaires_carburant ||--o{ mouvements_carburant : "inventaire_id"
  fuel_transactions ||--o| mouvements_carburant : "fuel_transaction_id"
  mouvements_carburant ||--o| mouvements_carburant : "annule_mouvement_id"
```

### 4.3 Terrain, appareils, controle

```mermaid
erDiagram
  iot_devices ||--o{ appareils_associations : "appareil_id"
  vehicles ||--o{ appareils_associations : "vehicle_id"
  iot_devices ||--o{ appareils_evenements : "journal immuable"
  iot_devices ||--o{ services_appareil : "appareil_id"
  drivers ||--o{ services_appareil : "driver_id"
  postes ||--o{ services_appareil : "poste_id"
  services_appareil ||--o{ positions_gps : "service_id"
  iot_devices ||--o{ positions_gps : "appareil_id"
  evenements_types ||--o{ evenements_operationnels : "type"
  services_appareil ||--o{ evenements_operationnels : "service_id"
  trips ||--o{ evenements_operationnels : "trip_id"
  evenements_operationnels ||--o{ dossiers_controle : "evenement_id"
  alerts ||--o{ dossiers_controle : "alerte_id"
  regles_controle ||--o{ dossiers_controle : "regle_id"
```

### 4.4 Identite et droits

```mermaid
erDiagram
  profiles ||--o{ droits_utilisateur : "utilisateur"
  profiles ||--o{ delegations_droits : "delegant, delegue"
  delegations_droits ||--o{ journal_delegations : "trace"
  droits_utilisateur ||--o{ journal_droits_modules : "trace"
  role_permissions }o--|| profiles : "role (enum user_role)"
  sites ||--o{ profiles : "site_id"
  profiles ||--o{ affectations_sites : "perimetre_affecte"
```

## 5. Inventaire par domaine (314 tables publiques)

Classement par prefixe et module, rejouable (section 9). Les tables en *italique* sont des heritages Bolt sans lecteur applicatif constate (candidates a l'archive, section 6).

| Domaine | Nb | Tables |
|---|---|---|
| Exploitation | 36 | affectations_sites, clotures_planification(_causes), controles_depart(_points), decisions_dispatch, deliveries, *dispatch_assignments*, dispatch_reco_parametres(_journal), *dispatch_rules*, *dispatch_simulations*, distances_reference, distances_voyage, ecarts_rotation(_journal), journal_affectations_sites, journal_shifts, *mission_requirements*, objectifs_production, objectifs_ventilation, *optimization_history*, plans_shift, points_controle_depart, postes, postes_equipe, postes_evenements, postes_journal, recommandations_dispatch, suspensions_voyage, trip_events, trip_route_tracking, trip_waypoints, trips, verifications_evenements_voyage, work_shifts |
| Pesee et releves | 16 | anomalies_pesee, corrections_pesee, ecarts_releve_cbg, journal_anomalies_pesee, journal_tare, parametres_tolerance_pesee, passes_rapprochement_pesee, rapprochements_pesee, rectifications_tickets_pesee_cbg, releves_cbg, releves_cbg_lignes, releves_compteur, releves_terrain_kogon, tare_references, tickets_pesee_cbg, *weighings* |
| Fiches papier | 14 | fiches_carburant_lignes, fiches_catalogue, fiches_ecarts, fiches_journal, fiches_lignes_generiques, fiches_lots, fiches_pesee_lignes, fiches_remise_service, fiches_remises, fiches_retours, fiches_rotations_lignes, fiches_terrain, fiches_types_generiques, justifications_absence_fiche |
| Contrats et tiers | 16 | calculs_clauses(_journal), clients, comite_actions, comites_contrat, comptes_tiers, contrat_clauses, contrat_engagements, contrat_tarifs, contrat_versions, contrats, contrats_echeances, *customers*, journal_contrats, societe, suppressions_contrats |
| Finance | 28 | budgets, cost_categories, costs, devises, encaissements, *expenses*, facture_lignes, factures, factures_carburant_cbg(_livraisons), factures_fournisseur(_lignes), factures_journal, imputations_budgetaires, *invoice_items*, *invoices*, journal_factures_carburant_cbg, natures_depense, paiements_fournisseur, *payments*, plan_comptable, rapports_performance, reconciliation_lignes, reconciliations, regularisations_fournisseur, relances, *tco_analysis*, *vehicle_costs* |
| Flotte et maintenance | 21 | constats_inspection, *fleet_health_scores*, immobilisations(_journal), inspections, interventions_journal, interventions_loueur, interventions_pieces, journal_flotte, maintenance_orders, maintenance_parts, maintenance_schedules, parts_inventory, pointages_engins, *predictive_maintenance_models*, programmes_inspection, *spare_parts_catalog*, *trailers*, vehicle_documents, vehicle_tracking, vehicles |
| Pneus | 23 | pneus_configuration_positions, pneus_configurations, pneus_criteres_rechapage, pneus_inspections, pneus_interventions, pneus_operations, pneus_parametres_journal, pneus_propositions_immobilisation, pneus_requetes_client, pneus_seuils, receptions_achat_pneus, *tire_alerts*, *tire_installations*, *tire_inventory*, *tire_maintenance_events*, tire_models, *tire_po_items*, *tire_purchase_orders*, *tire_removals*, *tire_retreads*, *tire_suppliers*, *tire_transfers*, tires |
| Carburant | 8 | *fuel_stocks*, fuel_transactions, *fuel_types*, inventaires_carburant, livraisons_carburant_cbg, mouvements_carburant, receptions_carburant, stockages_carburant |
| Achats et stocks | 29 | achats_journal, categories_fournisseurs, consultations_fournisseurs/_invites/_journal/_lignes, contacts_fournisseurs, criteres_evaluation_fournisseur, demandes_approvisionnement(_journal), documents_fournisseurs, evaluations_fournisseurs(_notes), fournisseurs_categories, fournisseurs_journal, offres_fournisseurs, offres_lignes, purchase_order_items, purchase_orders, receptions_achat_lignes, reservations_stock, retours_stock, stock_categories, stock_items, stock_mouvements_lots, stock_movements, suppliers, unites_mesure, warehouses |
| RH et chauffeurs | 24 | *attendance*, chauffeurs_codes, departments, *driver_availability*, *driver_behavior_scores*, drivers, *driving_time_regulations*, *eco_driving_scores*, employee_attendance, employees, fatigue_alerts, habilitations_chauffeur, habilitations_requises, infractions_chauffeur, journal_employes, *leave_requests*, *payroll*, *payroll_bonuses*, *payroll_deductions*, *payroll_items*, payroll_records, *performance_scores*, rest_periods, sanctions_infraction |
| HSE, moyens generaux, ESG | 16 | actions_correctives, biens, biens_operations, carbon_emissions, dotations_epi, environmental_incidents, *esg_reports*, incidents, incidents_journal, inventaires_biens(_lignes), plans_prevention, risques, risques_versions, sustainability_kpis, waste_management |
| Terrain, GPS, appareils, sites | 29 | appareils_associations, appareils_evenements, appareils_invitations, evenements_geographiques, fermetures_site, geo_curseurs, geofence_alerts, geofence_violations, geofence_zone_assignments, geofence_zones, *geofences*, infrastructures_site(_versions), iot_devices, iot_fuel_readings, iot_gps_readings, iot_telemetry_raw, iot_tire_readings, iot_weight_readings, notes_information_geoloc, positions_gps, positions_gps_agregats, positions_gps_purges, services_appareil, services_gps_journal, sites, sync_mobile_operations, sync_operations_autorisees, *tracking_events* |
| Documents et preuves | 19 | documents, documents_cachets(_journal, _utilisation), documents_circuits(_journal), documents_delegations, documents_etapes, documents_impressions, documents_journal, documents_modeles, documents_numerotation, documents_pdf, documents_signatures, dossiers_controle(_journal, _objets), pieces_jointes, rapports_figes |
| Evenements, controle, notifications | 19 | *alert_notifications*, *alert_rules*, *alert_thresholds*, alertes_actualisation, alerts, canaux_notification, centre_controle_capacites, centre_controle_priorites, evenements_operationnels(_journal), evenements_types, gabarits_notification, notifications, notifications_sortie, regles_controle(_journal), simulation_hypotheses, simulation_resultats, simulation_scenarios |
| Identite, droits, parametres | 16 | delegations_droits, droits_utilisateur, journal_comptes, journal_delegations, journal_droits_modules, organisations, profiles, quick_actions_log, retours_perimetre_global, role_permissions, settings, sigtb_demonstration, *system_parameters*, user_activity_logs, *user_permissions*, user_preferences |

## 6. Tables mortes et schema d'archive

### 6.1 Deja archivees (D-071)

38 tables dans `archive_bolt` (liste dans `20261120120000_archive_tables_sans_politique.sql` l. 54 a 62), schema ferme a `anon` et `authenticated`, retour par `ALTER TABLE archive_bolt.<t> SET SCHEMA public`, restauration prise en charge par `deploy/vps/restaurer.sh` (commentaire de la migration, point 4). Statut : EXISTANT ET FONCTIONNEL (test 57, 25 assertions).

### 6.2 Candidates a une deuxieme vague (A VERIFIER)

Critere applique : aucun `.from('t')` dans `src` ni `supabase/functions`, aucune mention dans `android/`, aucune reference qualifiee `public.t` ou `FROM t` / `JOIN t` dans une migration autre que la base de reference, les migrations de droits generiques (`20260903090100_restrict_open_rls_policies.sql`, `20261110090000_droits_par_role.sql`, `20261108100000`, `20261109090000_tables_manquantes.sql`) et les politiques ; aucun test pgTAP qui la cite.

| Groupe | Tables (48) |
|---|---|
| Alertes Bolt | alert_notifications, alert_rules, alert_thresholds |
| Dispatch et optimisation Bolt | dispatch_assignments, dispatch_rules, dispatch_simulations, mission_requirements, optimization_history |
| Conduite et RH Bolt | attendance, driver_availability, driver_behavior_scores, driving_time_regulations, eco_driving_scores, leave_requests, payroll, payroll_bonuses, payroll_deductions, payroll_items, performance_scores |
| Finance Bolt | customers, expenses, invoices, invoice_items, payments, tco_analysis, vehicle_costs |
| Flotte Bolt | fleet_health_scores, predictive_maintenance_models, spare_parts_catalog, trailers, tracking_events, weighings |
| Pneus Bolt (remplaces par `tires` + `pneus_*`) | tire_alerts, tire_installations, tire_inventory, tire_maintenance_events, tire_po_items, tire_purchase_orders, tire_removals, tire_retreads, tire_suppliers, tire_transfers |
| Carburant et geo Bolt | fuel_stocks, fuel_types, geofences |
| Parametres et ESG Bolt | esg_reports, system_parameters, user_permissions |

Reserves avant tout deplacement :
- `invoice_items` et `fuel_stocks` ont recu une politique explicite recente (`20261121205000_fermeture_chaine_j1.sql` l. 131 a 135 ; `20261121095000_perimetre_site_lectures.sql` l. 90 a 96) : leur maintien a peut-etre ete voulu ; relire D-071 et D-082.
- `payroll` : 7 mentions du mot dans `src` (libelles probables, HYPOTHESE) ; `tests=1`.
- `trips.client_id` reference `clients` (base de reference) : `clients` n'est **pas** candidate.
- `fatigue_alerts`, `rest_periods`, `tire_models` ont des cles vers `archive_bolt` (test 57) : exclues.
- Fonctions Bolt de la base de reference qui lisent ces tables : a lister par `pg_depend` en production avant le deplacement (HYPOTHESE : quelques fonctions non appelees).

Procedure proposee (decision du proprietaire D-069 point 4 deja acquise pour le principe) : comptage des lignes en production, sauvegarde verifiee, migration additive `ALTER TABLE ... SET SCHEMA archive_bolt` idempotente, `REVOKE` des fonctions dependantes, test pgTAP calque sur le test 57, aucune suppression.

### 6.3 Tables vivantes mais nourries par une source abandonnee

| Table | Lecteurs | Ecrivain actuel | Constat |
|---|---|---|---|
| `vehicle_tracking` | `DashboardView.tsx` l. 198 | ancienne `ingest_gps_data` (`20261111150000_iot_carburant.sql` l. 64), remplacee par D-156 | Plus alimentee : carte du tableau de bord figee |
| `iot_gps_readings` | `LiveMapView.tsx` l. 129, `VehicleDetailModal.tsx` l. 119 et 180, `IoTDashboardView.tsx` l. 32 | idem l. 60 | Plus alimentee ; doublon de `positions_gps` |

Classe : CORRIGER (rebrancher sur `v_dernieres_positions`) puis geler.

## 7. Doublons conceptuels

| Concept | Tables concurrentes | Source a retenir | Classe |
|---|---|---|---|
| Position d'un engin | `positions_gps`, `iot_gps_readings`, `vehicle_tracking`, `trip_route_tracking`, `trip_waypoints` | `positions_gps` (D-156) | FUSIONNER (lecture) |
| Alerte a traiter | `alerts`, `notifications`, `dossiers_controle`, `alert_*` Bolt | `dossiers_controle` (action), `notifications` (boite) | FUSIONNER |
| Etat du voyage | `trips.etat` et `trips.status` | `etat` ; `status` derive par declencheur (`20261110120000` l. 127) | CONSERVER (compatibilite) |
| Poids d'un voyage | `trips.gross_weight/tare_weight/net_weight/load_weight`, `net_weight_reception`, `accepted_tonnage`, `tickets_pesee_cbg`, `releves_cbg_lignes` | Releve CBG (N1) puis ticket (N2) ; colonnes de `trips` = projection documentee | REFACTORISER (documenter la regle de projection) |
| Registre des appareils | `iot_devices` (seul) ; colonne `api_key` obsolete | `iot_devices.jeton_hash` (D-152) | CONSERVER |
| Pieces jointes | `pieces_jointes`, `vehicle_documents`, `documents_fournisseurs` (metadonnees), `documents` (moteur) | `pieces_jointes` pour le fichier | FUSIONNER (fichier) |
| Clients et tiers | `clients`, `customers`, `comptes_tiers` | `clients` (FK de `trips`) + `comptes_tiers` (finance) | ABANDONNER `customers` |
| Horaire et poste | `work_shifts` (modele), `plans_shift`, `postes` (instance) | `work_shifts` + `postes` (`20261116090000_postes.sql` l. 5) | CONSERVER ; verifier `plans_shift` |
| Fiche papier | `fiches_terrain` (cycle D-089) et lignes specialisees ; moteur generique `fiches_types_generiques`, `fiches_lignes_generiques` (`20261204090000`) | Moteur generique avec lignes specialisees pour J1 | A TESTER (deux modeles en parallele) |
| Parametres | `settings`, `system_parameters` | `settings` (valide par `valider_reglage`) | ABANDONNER `system_parameters` |
| Droits | `role_permissions`, `droits_utilisateur`, `user_permissions` | les deux premiers | ABANDONNER `user_permissions` |

## 8. Regles transverses du modele cible

| Regle | Enonce | Etat |
|---|---|---|
| M1 | Toute table metier a RLS active et au moins une politique ; pas de `FOR ALL USING (true)` | Assertion test 57 ; a etendre en test permanent sur toutes les tables (pas seulement celles de 2026-11-20) |
| M2 | Ecriture par fonction serveur uniquement ; `authenticated` n'a que `SELECT` | Non tenu : ecritures directes sur 27 tables, 44 sites d'appel (doc 07 section 4) |
| M3 | Colonnes d'audit : `*_par uuid REFERENCES auth.users`, `*_le timestamptz` par transition | Tenu sur les tables des lots (exemples section 4) ; absent des tables Bolt |
| M4 | Correction par nouvelle ligne citant la precedente (`remplace_*`, `annule_*`, `facture_origine_id`) | Tenu sur J1 et carburant |
| M5 | Journal append-only par objet a etats, protege par declencheur (15 messages « immuable » dans les migrations) | Tenu sur les objets recents |
| M6 | Deux dates pour tout fait terrain : date metier et date de reception | `trip_events` (`survenu_le`, `enregistre_le`), `evenements_operationnels` (`capture_le`, `recu_le`), `positions_gps` |
| M7 | Identifiant client idempotent pour toute saisie hors ligne | `client_id` sur `sync_mobile_operations`, `evenements_operationnels`, `positions_gps` |
| M8 | Aucune suppression physique d'une piece metier | `pieces_jointes` sans suppression ; `habilitations_requises` supprimee depuis l'interface (`delete`) : a verifier contre la regle |

## 9. Commandes de verification

```bash
grep -ohiE 'create table (if not exists )?[a-z_."]+' supabase/migrations/*.sql | sed -E 's/create table (if not exists )?//I; s/"//g; s/^public\.//' | sort -u   # 353
grep -rhoE "from\(['\"][a-z_]+['\"]\)" src supabase/functions | sort -u                                                              # lecteurs
grep -lE "public\.<t>\b|FROM <t>\b|JOIN <t>\b" supabase/migrations/*.sql | grep -v base_reference                                     # lecteurs SQL
```

En production (lecture seule, a faire par l'exploitation) : `select relname from pg_class c where relnamespace='public'::regnamespace and relkind='r' and relrowsecurity and not exists (select 1 from pg_policy p where p.polrelid=c.oid);` et `select relname, n_live_tup from pg_stat_user_tables where relname in (<candidates 6.2>);`.

## 10. Decisions a demander

1. Deuxieme vague d'archivage (48 candidates, section 6.2) apres comptage en production. Defaut : preparee comme migration, deployee apres revue, aucune suppression.
2. Source unique de position pour tous les ecrans (section 6.3). Defaut : `v_dernieres_positions`.
3. Regle de projection des poids sur `trips` (section 7). Defaut : releve CBG puis ticket, colonnes de `trips` en lecture seule.
