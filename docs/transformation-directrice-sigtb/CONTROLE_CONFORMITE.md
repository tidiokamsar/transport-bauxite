# Controle de conformite du dossier au mandat

Relecture independante du 2026-11-23 (date `date -u` : 2026-11-23 00:30 UTC), sur la branche `docs/transformation-approfondie` (HEAD `2118f4f`, contenu de code identique a `ea79b53` pour `src`, `supabase`, `e2e`). Lecture du depot seulement : aucun code, aucun serveur, aucun commit. Les corrections portees dans les documents sont signalees par la mention « relecture du 2026-11-23 » (erratum visible, D-070).

Etats : **conforme** (rien a ajouter) ; **complete** (ecart corrige ou complete par la relecture) ; **ecart restant** (non corrige ici, action proposee).

## 1. Checklist du mandat

| # | Exigence | Etat | Document | Preuve ou correction |
|---|---|---|---|---|
| 1 | Statuts d'audit exclusivement dans la liste du cadre ; aucun VALIDE AVEC PREUVES | complete | 02, 07, 09, 13, 17 | Les statuts des matrices 02 et 09 sont dans la liste (controle par script) ; aucun VALIDE AVEC PREUVES. Ligne « Heritage Bolt » du doc 02 : DOUBLON remplace par NON CONFORME AU METIER et INTERFACE SANS FONCTION REELLE. Doc 13 : correspondance de ses etats d'operation avec les statuts ajoutee. Doc 12 : statuts propres aux KPI (CALCULE, A CORRIGER, NON CALCULABLE, A CREER) conserves, car ils qualifient un indicateur, pas une fonctionnalite |
| 2 | Chaque constat avec preuve (fichier, fonction, table, migration, test) | conforme | 01, 02, 07, 27 | Sondage de 30 affirmations (section 2) |
| 3 | Matrice 02 couvrant tous les dossiers de `src/components` | complete | 00, 01, 02, 26, 36 | `ls -d src/components/*/` = 53 dossiers (51 annonces) ; les 53 figurent dans la matrice (controle nom par nom) ; comptes corriges |
| 4 | Decisions par fonctionnalite dans la liste du cadre, justifiees | complete | 02, 07, 09, 17 | « A ETUDIER » (02 F10, 07 T4), « A DECIDER » (07 R-23, U5 ; 17 constat 7), « Ne pas commencer » (09 P-12, S-09) remplaces par une classe normalisee avec sa justification |
| 5 | Matrice de propriete couvrant les 29 objets demandes | complete | 08 section 2 | Les 29 objets sont presents ; ligne Zones corrigee (`geofence_zones` n'est plus une source, `infrastructures_site` et vue `v_zones_site`) |
| 6 | Niveaux de verite distingues (planifiee a facturee) | complete | 05 section 0 et 0 bis, 18 section 2.5 | Incoherence doc 05 (dix niveaux dont « estimee ») et doc 18 (« estime » interdit) signalee ; correspondance explicite 05 / 18 / 12 / 27 ajoutee ; proposition P-0 bis : niveau visible `estime`, jamais facturable (le code produit deja `estimee_gps_non_facturable`) |
| 7 | Processus : 16 rubriques chacun | complete | 05 | Rubrique 4 (processus cible) absente des 13 processus, rubrique 6 (RACI) absente de 12 : ajoutees (controle par script : 16 sur 16 partout) |
| 8 | Etats de rotation et niveaux de poids, exemple tare 18 t, brut 62 t, net 44 t | complete | 05 P04, P05 | Etats et onze niveaux de poids presents ; exemple chiffre (illustratif) ajoute avec cas concordant, non concordant et tare absente |
| 9 | Benchmark : URL, date de consultation, principe, transposition, distinction documente / analyse | conforme | 03 sections 1, 4, 7 | 25 principes avec URL, date unique 2026-11-22, marques PD / AN / ND ; echecs de lecture listes (section 2) |
| 10 | Dashboards : objectif, utilisateur, KPI, definition, formule, source, filtres, periode, frequence, seuil, statut, action, detail | complete | 12 sections 2, 3, 3.1 | Section 3.1 ajoutee (filtres, periode, seuils, statut, acces au detail par tableau) ; seuils non consignes = « a parametrer » ; roles `dispatcher` et « HSE » remplaces par des valeurs de l'enum ou une hypothese |
| 11 | Fiches : 26 avec champs, calculs, pieces, signatures, validations, formats | complete | 10 sections 2, 3, 3 bis | 26 objets demandes, 25 fiches papier, 15 documents ; section 3 bis ajoutee (formats A4 par modele, Code 128, signatures, validations T et D, table des 26 objets) |
| 12 | Rapports : modele, sources, filtres, calculs, destinataires, periodicite | conforme | 11 sections 2 et 3 | Colonnes presentes pour les rapports existants et a creer |
| 13 | Evenements metier : identifiant, objet, dates metier et reception, acteur, source, donnees, statut, correlation, audit | complete | 28 section 4.1 | Champ `audit` ajoute a l'enveloppe |
| 14 | Mermaid pour architecture, modules, processus, donnees, workflows, interactions, synchronisation, cycle de vie, roadmap | complete | 01, 26 ; 02, 08 ; 05 ; 27 ; 14 ; 05, 28 ; 22 ; 05, 14, 29 ; 33, README | Synchronisation absente : diagramme de sequence ajoute au doc 22 section 10. 44 blocs controles : tous fermes, types valides (flowchart, stateDiagram-v2, sequenceDiagram, erDiagram, gantt, quadrantChart) |
| 15 | Securite : objectifs de disponibilite et de restauration | complete | 31 section 6 | RTO « 4 h » et RPO renforce « 1 h » non consignes retires (« a parametrer ») ; RPO 24 h conserve (consequence de la copie quotidienne) ; ligne disponibilite ajoutee |
| 16 | Gouvernance des utilisateurs (delegation, remplacement, suspension, revocation) | complete | 31 sections 1, 2, 6.1 | Section 6.1 ajoutee : arrivee, changement, delegation, interim, suspension (session GoTrue encore valide), revocation (procedure de depart a ecrire), revue periodique |
| 17 | Tests : cas par processus metier | complete | 32 section 3.1 | Table P01 a P13 ajoutee (nominal, exception, refus, tests existants) ; la numerotation P1 a P9 du doc 32 differait de celle du doc 05 |
| 18 | Criteres de reception (interface, API, persistance, regles, permissions, audit, erreurs, documents, tests, responsive, documentation, preuves) | complete | 32 section 3.2 | Table des douze dimensions ajoutee |
| 19 | Contradictions de nombres, piliers, routes, roles | complete pour 01 a 32 et 36 ; ecart restant pour 33 | 00, 01, 04, 07, 16, 17, 18, 19, 20, 26, 27, 28, 31, 36 | Voir section 3 |
| 20 | Sondage d'au moins 25 affirmations de 01, 02, 07, 27 | complete | 01, 02, 07, 27 | 30 affirmations verifiees, 7 fausses corrigees (section 2) |
| 21 | Aucune donnee inventee, francais, sans emojis ni tirets cadratins | complete | tous | Aucune valeur chiffree ajoutee hors comptages du depot et exemple de pesee impose par le mandat (marque illustratif) ; recherche du tiret cadratin : 0 |

## 2. Sondage des affirmations (verification par grep, 2026-11-23)

| # | Doc | Affirmation | Resultat | Preuve |
|---|---|---|---|---|
| 1 | 01 | `App.tsx` : 73 imports `lazy`, switch de 70 cas, 22,2 Ko | exact | `grep -c "lazy("` = 73, `case '` = 70, 22 243 octets |
| 2 | 01 | Le tableau de bord lit `vehicle_tracking` l. 198 | exact | `DashboardView.tsx` l. 198 |
| 3 | 01 | `vehicle_tracking` declaree non reprise, l. 1088 | exact | `20261203090000_positions_gps.sql` l. 1088 |
| 4 | 01 | `PayrollModal` appelle `calculate_employee_payroll` l. 96, retiree a `authenticated` | exact | `PayrollModal.tsx` l. 96 ; `20261109120000` l. 35 |
| 5 | 01 | `PGRST_DB_MAX_ROWS` 1000 l. 123, un seul `.range(` | exact | `docker-compose.yml` l. 123 ; grep = 1 |
| 6 | 01 | Politique generique `ecriture_module FOR ALL` l. 100-102 | exact | `20261110090000_droits_par_role.sql` l. 100 a 103 |
| 7 | 01 | 49 fichiers E2E sur 51 referencent l'API simulee | exact | `grep -l api-simulee e2e/*` = 49 ; `ls e2e` = 51 |
| 8 | 01 | `ui/` : 18 fichiers, 88,9 Ko | exact | 18 fichiers, 88 916 octets |
| 9 | 01 | `CarteFlotte` importe `react-leaflet`, `DashboardView` importe en dur | exact | `CarteFlotte.tsx` l. 2 ; `App.tsx` l. 16 |
| 10 | 01 | `LiveMapView` 46,5 Ko et `VehicleDetailModal` 45,2 Ko jamais importes | exact | tailles 46 566 et 45 299 ; aucun import hors du dossier |
| 11 | 01 | `DISABLE_SIGNUP` regle a l'installation | exact | `installer.sh` l. 63 ; `docker-compose.yml` l. 85 |
| 12 | 01 | `geofence-monitor` repond 410 | exact | `index.ts` l. 68 |
| 13 | 01 | 32 tables de journal | **faux** : 37 publiques (38 avec la table archivee) | motif de nom sur les `CREATE TABLE` ; corrige |
| 14 | 01 | 190 declencheurs | approximatif : 185 couples nom-table | analyse statique ; precise |
| 15 | 01, 02 | 51 dossiers de composants | **faux** : 53 | `ls -d src/components/*/` a `ea79b53` ; corrige (00, 01, 02, 26, 36) |
| 16 | 02 | `generate_random_position_in_zone` executable par `anon` et `authenticated` | exact | base de reference l. 1084, 10716, 10717 |
| 17 | 02 | `calculate_employee_payroll` et `generate_payroll_record` appelees par `PayrollModal` | **faux** pour `generate_payroll_record` (aucun appelant dans `src/`) | grep ; corrige |
| 18 | 02 | 13 fonctions appelees par Android | exact | `reseau/Routes.kt` : 13 noms |
| 19 | 02 | `DispatchView` 41 Ko, `PanneauSimulation` 34 Ko, moteur v1 appele l. 259 | exact | 41 055 et 34 373 octets ; l. 259 `recommander(` |
| 20 | 07 | 8 points d'entree de pilotage (cas `dashboard`, `centre-pilotage`, `alerts`, `mes-validations`, `jumeau-numerique`, `cycles`) | exact | un cas chacun dans `App.tsx` |
| 21 | 07 | `PanneauRecommandations` l. 593, import du moteur v1 l. 17-20 | exact | `DispatchView.tsx` |
| 22 | 07 | Table `zones_site` (D-158) | **faux** : vue `v_zones_site` sur `infrastructures_site` | `20261203100000_flotte_georeperage.sql` l. 418 ; corrige |
| 23 | 07 | Liste des ecritures directes, numeros de ligne | **faux sur 8 references** (decalage d'une ligne) ; total 44 sites sur 27 tables exact | recherche multi-lignes ; corrige |
| 24 | 07 | « Paie (non reprise) » dans le menu ; aucune classe `dark:` | exact | `menu.ts` l. 133 ; grep = 0 |
| 25 | 07 | `cycleFiche.ts` et `socle.ts` sont des miroirs du serveur | exact | en-tetes des deux fichiers |
| 26 | 27 | `pesees_doubles` supprimee l. 20 ; 90 vues ; 140 tables dans la base de reference ; 260 noms `.from(` | exact | migration l. 20 ; comptages |
| 27 | 27 | `status` derive par `statut_depuis_etat` l. 127 et 162 | exact | `20261110120000_cycle_voyage.sql` |
| 28 | 27 | `ingest_gps_data` ecrivait `iot_gps_readings` l. 60 et `vehicle_tracking` l. 64 | exact | `20261111150000_iot_carburant.sql` |
| 29 | 27 | Deux dates `survenu_le`, `enregistre_le` et `capture_le`, `recu_le` | exact | `20261110120000` l. 70-71 ; `20261203110000` l. 102 |
| 30 | 27, 26 | Ecritures directes sur « environ 30 tables » ; 38 tables `archive_bolt` ; 314 tables publiques | **imprecis** pour les ecritures (27 tables) ; exact pour 38 et 314 | doc 07 section 4 ; `20261120120000` l. 50 a 58 ; corrige |

Autres affirmations fausses relevees hors sondage et corrigees : roles `manager`, `dispatcher`, `mechanic` presentes comme valeurs de l'enum `user_role` (doc 16 ; ce sont d'anciens libelles de `role_permissions`, base de reference l. 153 a 162 et `20261108100000`) ; « 181 lignes » de decisions (doc 31 ; 167 lignes, 162 identifiants, `grep '^| D-'`) ; comptes de `window.confirm` (13 ou 16 annonces ; 10 effectifs, 1 `confirm`, 4 `alert`) ; « 26 fiches » (doc 36 ; 25 fiches et 15 documents pour 26 objets).

## 3. Contradictions harmonisees

| Sujet | Valeurs trouvees | Valeur retenue | Source la plus fiable |
|---|---|---|---|
| Dossiers de composants | 51 | 53 | `ls -d src/components/*/` |
| Fonctions | 959, 960 | 959 distinctes (derniere definition) ; 960 en comptage brut | doc 01 ; methode precisee dans 26, 28, 31 |
| Tables de journal | 32, 38 | 37 publiques | motif de nom, hors `reoptimization_events` archivee |
| Ecritures directes | 44 ; environ 30 tables ; au moins 30 tables | 44 sites d'appel sur 27 tables | doc 07 section 4, revu |
| Tests unitaires | 398, 405 | 398 appels statiques, 405 executes | docs 32 et 01 |
| E2E | 40, 51 fichiers, 50 specs, 158 | 158 `test(` dans 50 specs ; 51 fichiers avec l'aide | `ls e2e`, grep |
| Modales | 10, 14 | 14 fichiers a fenetre, dont 10 modales metier | docs 20 et 17 |
| Confirmations natives | 13, 16 | 10 `window.confirm` + 1 `confirm` + 4 `alert` | grep |
| Piliers | 5 (doc 08), 10 (doc 19) | pas de contradiction : 5 piliers fonctionnels, 10 piliers de navigation ; correspondance ajoutee au doc 19 | docs 08 et 19 |
| Roles | `dispatcher`, « HSE » cites comme roles | enum `user_role` (9 valeurs) ; fonctions terrain sans role = hypothese | base de reference, `20261110230000` |
| Niveaux de verite | 10 (05), 9 visibles (18), 5 natures (12), N1 a N6 (27) | 10 niveaux de reference, correspondance doc 05 section 0 bis | doc 05 |
| Decisions | 167 lignes, 181 lignes | 167 lignes, 162 identifiants, derniere D-190 | `docs/SIGTB_2.0_DECISIONS.md` |

## 4. Ecarts restants

| Ecart | Document | Raison | Action proposee |
|---|---|---|---|
| « 14 modales metier et 16 `window.confirm` » | 33 (T4) | document reserve a un autre agent | remplacer par « 10 modales metier (14 fichiers a fenetre), 10 `window.confirm`, 1 `confirm`, 4 `alert` » |
| Numerotation des processus de test P1 a P9 differente du doc 05 | 32 section 3, 34 | 34 reserve | aligner 34 sur P01 a P13 |
| Statuts propres aux KPI (doc 12) et aux operations (doc 13) | 12, 13 | taxonomies d'objets differents | conserves, correspondance ecrite (13) ; a confirmer par la coordination |
| Orientation papier par fiche non listee | 10 | lecture statique fiable seulement par modele (`documents_modeles.orientation`, plusieurs versions) | lire la valeur en vigueur par requete sur une base rejouee |
| Comptage `SECURITY DEFINER` approximatif (environ 650) | 01, 07 | H-13 deja ouverte | requete `pg_proc` sur base rejouee |
| Tests et numeros cites par fonctionnalite (ex. T61 pour Shifts) non tous verifies | 02, 09 | volume | sondage complementaire lors du lot T0 |
