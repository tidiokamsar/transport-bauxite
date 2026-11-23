# 33. Plan de refactorisation par lots

> **Decoupage en tickets (ajout du 2026-11-23).** Chaque lot ci-dessous est detaille, ticket par ticket, dans le dossier [`lots/`](lots/) : fichiers a modifier, fonctions et tables (noms verifies dans `supabase/migrations`), migration proposee, routes (doc 20), droits, criteres d'acceptation, tests (pgTAP numerotes a partir de 88), dependances, estimation, risque, retour arriere, decisions KOGON prealables et definition de termine. Les conventions communes (horodatage strictement superieur a `20261207110000`, plages pgTAP, echelle d'estimation par ticket : S = 1 a 2 j, M = 3 a 5 j, L = 6 a 10 j) sont en tete de [`lots/T0_FONDATIONS.md`](lots/T0_FONDATIONS.md). Les tableaux par lot de ce document restent la reference de cadrage ; en cas d'ecart de detail, le fichier du lot prevaut.

| Lot | Fichier | Tickets | Estimation (jours, un developpeur) | Depend de | Decisions KOGON prealables |
|---|---|---|---|---|---|
| T0 Fondations | [`lots/T0_FONDATIONS.md`](lots/T0_FONDATIONS.md) | 12 | 18 a 33 | - | KD-20, KD-18, KD-02 ; binome d'administrateurs (doc 14 S-1) |
| T1 Une porte par donnee | [`lots/T1_UNE_PORTE_PAR_DONNEE.md`](lots/T1_UNE_PORTE_PAR_DONNEE.md) | 16 | 41 a 70 | T0 | KD-04 ; P02-a et P05-a (doc 05) ; definition de l'heure productive et tolerance Neemba (donnees) |
| T2 Ecritures serveur, performance | [`lots/T2_ECRITURES_SERVEUR_PERFORMANCE.md`](lots/T2_ECRITURES_SERVEUR_PERFORMANCE.md) | 21 | 53 a 91 | T0 (en parallele de T1) | KD-09, KD-16, KD-17 |
| T3 Validations, rotation, facture | [`lots/T3_VALIDATIONS_ROTATION_FACTURE.md`](lots/T3_VALIDATIONS_ROTATION_FACTURE.md) | 14 | 50 a 84 | T1 ; T2-17 (pagination) pour T3-02 | KD-03, KD-06, KD-07, KD-05, KD-02 ; binomes (S-1) |
| T4 Routes, pages, design | [`lots/T4_ROUTES_PAGES_DESIGN.md`](lots/T4_ROUTES_PAGES_DESIGN.md) | 21 | 68 a 115 | T2 ; T3-06 pour T4-08 | KD-08, KD-10, KD-11, KD-12 ; R2 et R3 (doc 20) |
| T5 Couts, pilotage | [`lots/T5_COUTS_PILOTAGE.md`](lots/T5_COUTS_PILOTAGE.md) | 18 | 58 a 98 | T1, T3, T4 | KD-09, KD-13, KD-14 ; methode de valorisation du carburant, devises, cle de frais generaux, couts du personnel, seuils (doc 15 section 7) ; FD-01 (doc 10) |
| T6 Mobilite | [`lots/T6_MOBILITE.md`](lots/T6_MOBILITE.md) | 15 dont 1 conditionnel | 43 a 73 | T4 ; T3-13 pour T6-08 | KD-15, KD-14 ; A2, A3 (doc 23) ; image aerienne (doc 29) |
| T7 Telematique, intelligence | [`lots/T7_TELEMATIQUE_INTELLIGENCE.md`](lots/T7_TELEMATIQUE_INTELLIGENCE.md) | 10 prepares, non planifies | 40 a 67 (indicatif) | Declencheurs : 3 mois de donnees reelles validees, choix du materiel, accord Neemba | Duree de donnees (fiche point 14), seuil de rotations sans GPS, KD-19 |
| **Total planifie (T0 a T6)** | | **117** | **331 a 564** | | |

Chemin critique J1 : T0-01, puis T0-02, T0-03, T0-04, T0-09, puis T0-10 (rejeu et restauration) ; T1-01, T1-08 (version de tarif a la date d'operation, L), T1-09, T1-10, T1-11, T1-15 (scenario) ; en parallele T2-17 (pagination, L) ; puis T3-04, T3-05, T3-07 (signature unique, L), T3-12 (scenario J1), T3-13 (parcours interface contre une vraie base, L), T3-14 (guide de saisie J1). Les donnees du proprietaire (contrat CBG, tarifs, tares validees, releve CBG) restent le prealable de l'etat "Utilisable".

Principe : transformer sans reconstruire. Le socle serveur est conserve ; on supprime les doublons, on ferme les portes paralleles, on unifie les indicateurs, puis on refond l'experience. Ordre dicte par les jalons du bloc 1 (J1 recette, J2 couts, J3 pilotage, J4 extensions) et par les dependances constatees. Estimation relative : S (moins d'une semaine), M (1 a 2 semaines), L (3 a 4 semaines), XL (plus de 4 semaines), pour un developpeur.

```mermaid
gantt
  title Ordre des lots (relatif, sans dates)
  dateFormat X
  axisFormat %s
  section Fondations
  T0 Securite, ordre des migrations, corrections urgentes :t0, 0, 2
  section J1 Recette
  T1 Une porte par donnee, tonnage et tarifs : t1, after t0, 4
  T2 Ecritures serveur, pagination, performance : t2, after t0, 5
  T3 Validations, rotation administrative, facture : t3, after t1, 3
  section Produit
  T4 Routes par pilier, pages, design system : t4, after t2, 6
  section J2 J3
  T5 Couts, disponibilite, centre de pilotage : t5, after t3, 5
  section Mobilite
  T6 PWA, tablette, cartes du site : t6, after t4, 5
  section J4
  T7 Telematique et intelligence (sur declencheur) : t7, after t6, 4
```

## T0. Fondations et corrections urgentes (P0, S a M)

| Champ | Contenu |
|---|---|
| Objectif | Retirer les risques qui faussent la preuve ou la securite avant toute saisie reelle |
| Perimetre | Voir `CORRECTIONS_URGENTES.md` (C-01 a C-09) |
| Problemes | Test unitaire rouge ; `generate_random_position_in_zone` executable par `anon` ; `log_user_activity` sans `search_path` ; `valider_tare` sans separation ; ordre des migrations ; ecrans GPS sur tables abandonnees ; ecran paie casse ; restauration non refaite apres PostGIS ; parcours J1 non rejoue sur vraie base |
| Fichiers | `src/components/Search/recherche.test.ts`, `src/components/Dashboard/DashboardView.tsx`, ecrans `Tracking`, `IoT`, `HR` (paie), `src/components/Layout/menu.ts`, `deploy/vps/appliquer-migrations.sh` |
| Tables, API | Nouvelle migration additive : `REVOKE EXECUTE ... FROM anon` ; `ALTER FUNCTION log_user_activity SET search_path = ''` ; garde de separation dans `valider_tare` |
| Dependances | Aucune |
| Risques | Faibles ; aucune donnee touchee |
| Tests | pgTAP : anon refuse ; tare proposee et validee par la meme personne refusee. Vitest vert. Rejeu complet et restauration mesuree |
| Validation | CI locale verte ; restauration IDENTIQUE apres rejeu des 129+ migrations |
| Migration et retour arriere | Migration additive ; retour par `GRANT` inverse si besoin |

## T1. Une porte par donnee, une formule par indicateur (P0, L)

| Champ | Contenu |
|---|---|
| Objectif | Qu'une donnee de la chaine J1 n'ait qu'une entree et qu'un indicateur n'ait qu'une formule |
| Perimetre | Ticket CBG (5 portes vers 2 : import du releve, fiche FCBG ; correction motivee) ; tonnage retenu unique ; ventilation des tarifs par date d'operation ; controle Neemba sur heures productives eligibles ; cloture du shift par la seule fiche FCS ; releves de compteur sur la seule fiche FR |
| Fichiers | `src/components/Operations/EtapeVoyage.tsx` (rattachement direct), `Dispatch` (bouton de cloture), ecrans Kilometrage, Planification, Dashboard, Pilotage |
| Tables, API | Fonction `tonnage_retenu_voyage` (A CREER) lisant `v_tonnage_voyages`, source unique, sur laquelle `v_realisation_objectifs` est realignee ; `generer_facture`, `controler_facture_fournisseur`, `dossier_financier` alignes sur la version applicable a la date d'operation ; `heures_productives` obligatoire sur FP pour les engins dont le tarif est a l'heure |
| Ecrans | Pesee CBG, Voyages, Facturation, Controle Neemba |
| Dependances | T0 |
| Risques | Changement de chiffre visible : documente par notes de version ; aucune facture reelle emise a ce jour (D-190) |
| Tests | pgTAP : meme tonnage par les deux vues ; avenant en cours de periode ventile ; ticket deja importe refuse en saisie manuelle |
| Validation | Rejeu J1 de bout en bout en conteneur jetable |
| Migration et retour arriere | `CREATE OR REPLACE` dans une nouvelle migration ; retour en reappliquant la definition precedente (conservee dans la migration d'origine) |

## T2. Ecritures serveur, pagination, performance (P0, L)

| Champ | Contenu |
|---|---|
| Objectif | Toute ecriture metier par fonction serveur journalisee ; listes completes ; demarrage rapide |
| Perimetre | Remplacer les 44 ecritures directes (doc 07 R-03) par des fonctions `definir_*` ; pagination serveur dans `PageListe` (`.range()`, `count: 'exact'`, filtres et tri serveur) ; chargement differe de Leaflet et des vues lourdes ; retrait du code mort (7 fichiers, doc 07 R-15) |
| Tables, API | Fonctions par referentiel : contrats, tarifs, distances de reference, engins, chauffeurs, sites, cuves, ordres de travail ; journal par table ou `journal_referentiels` commun |
| Dependances | T0 |
| Risques | Regression d'ecran : couverte par E2E |
| Tests | pgTAP par fonction (droit, perimetre site, journal) ; mesure du bundle avant/apres |
| Validation | Plus aucun `.insert/.update` client sur tables metier (controle par grep dans `scripts/ci-qualite.sh`) ; bundle initial inferieur a 250 kB |
| Migration et retour arriere | Additive ; les politiques d'ecriture directe sont retirees apres bascule des ecrans (dans une migration distincte) |

## T3. Validations, rotation administrative, facture (P0, M)

| Champ | Contenu |
|---|---|
| Objectif | Chaque valideur a sa file ; aucune rotation orpheline ; une seule signature de facture |
| Perimetre | `mes_validations` etendue (fiches, documents, distances, tares, reconciliation, anomalies, ecarts) ; vue `v_rotations_statut` (ouverte, en cours, incomplete, interrompue, a controler, rapprochee, validee, cloturee) ; lien cloture du voyage et facture emise ; signature unique de la facture dans le circuit documentaire ; delais par famille de fiche et etape de document avec relance par le centre de controle |
| Dependances | T1 ; arbitrages KD-03, KD-06, KD-07 |
| Tests | pgTAP : chaque categorie apparait dans la file du bon role ; une facture signee une fois |
| Validation | Rejeu J1 : periode facturee, chaque ligne remontant a ses rotations, releves et tickets |

## T4. Routes par pilier, pages, design system (P2, XL)

| Champ | Contenu |
|---|---|
| Objectif | Experience coherente, adresses stables, aucune operation metier en fenetre |
| Perimetre | Table declarative des routes (doc 20), gardes de droits, garde de changements non enregistres, redirections des anciennes adresses ; les modales metier restantes et les confirmations natives (10 `window.confirm`, 1 `confirm`, 4 `alert` mesures par la relecture, `CONTROLE_CONFORMITE.md`) converties (docs 17, 20) ; tokens et roles CSS, badges de niveau de verite, contrastes corriges (doc 18) ; navigation par piliers et "Mon travail" (docs 16, 19) ; `AdminSettingsView.tsx` (19 580 octets mesures : la decoupe annoncee par `CLAUDE.md` n'est plus necessaire) |
| Dependances | T2 (pagination dans `PageListe`) ; decisions KD-10 a KD-12 |
| Risques | Volume ; menes ecran par ecran, sans big bang |
| Tests | E2E par route (acces direct, actualisation, retour, droit refuse) ; contraste verifie |
| Estimation | Routage 13 a 15 jours (doc 20) ; pages et design 4 a 6 semaines |

## T5. Couts, disponibilite, centre de pilotage (J2 puis J3, L)

| Champ | Contenu |
|---|---|
| Objectif | Cout par engin et par unite produite ; KPI fiables ; un centre de pilotage |
| Perimetre | Classement des causes d'arret ; disponibilite mecanique et operationnelle ; MTBF/MTTR sur heures de marche ; imputation des couts (location, carburant, pneus, maintenance) ; rapports manquants (tickets non rapproches, disponibilite, cout par engin) ; fusion des 8 points d'entree de pilotage en un centre a vues ; `dossiers_controle` file unique d'alertes ; un seul modele de rapport de production (doc 11) |
| Dependances | T1, T3 ; donnees du proprietaire (contrats Neemba, couts) |
| Tests | pgTAP des formules sur periode vide et sur jeu de test isole |

## T6. Mobilite (P2, L)

| Champ | Contenu |
|---|---|
| Objectif | Terrain utilisable sans reseau |
| Perimetre | PWA : precache versionne, IndexedDB, mise a jour proposee, liste explicite de l'hors ligne (doc 22) ; Android : essai sur tablette reelle, MDM, cartes du site en MBTiles (doc 23) ; tuiles raster du site servies par le Caddy existant (doc 29) |
| Dependances | T4 ; tablette reelle (KD-15) ; image aerienne du site |
| Tests | Mode avion, reprise, doublons par `client_id`, batterie sur un poste complet |

## T7. Telematique et intelligence (J4, sur declencheur)

Non commence avant les declencheurs : trois mois de donnees reelles validees (D-190) pour les previsions et anomalies ; choix de materiel pour les boitiers ; accord Neemba pour l'API constructeur ISO 15143-3 (doc 30). Progression : regles deterministes, alertes, statistiques, puis seulement modeles predictifs (doc 03, doc 12).

## Classement des modules (synthese)

| Decision | Elements |
|---|---|
| CONSERVER | Cycle du voyage, fiches en quatre gestes, moteur documentaire, centre de controle, planification, postes, dispatch v2 serveur, pneus, immobilisations, encaissements |
| CORRIGER | Tonnage, versions de tarif, controle Neemba, `valider_tare`, recherche globale |
| FUSIONNER | Pilotage (8 en 1), cartes (6 en 1), ticket CBG (5 en 2 portes), alertes (3 en 1), impression (6 chaines en 1), evenements terrain et incidents, evaluations fournisseurs et Neemba, documents d'engin dans le moteur documentaire |
| REFACTORISER | Ecritures directes, listes, cycles de fiche (5 et 16 etats en 1), gros fichiers |
| REMPLACER | Moteur de recommandation v1 navigateur par v2 serveur ; tables GPS abandonnees par `positions_gps` |
| CREER | Gardes de route, module de droit HSE, centre de taches complet, statut administratif de rotation, imputation des couts, supervision technique |
| ABANDONNER | Paie (hors metier), code mort, fonction de position aleatoire, deuxieme vague de tables Bolt vers `archive_bolt` (deplacement reversible, jamais suppression) |
