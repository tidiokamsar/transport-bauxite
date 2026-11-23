# 33. Plan de refactorisation par lots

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
| Fichiers | `src/components/Trips/EtapeVoyage.tsx` (rattachement direct), `Dispatch` (bouton de cloture), ecrans Kilometrage, Planification, Dashboard, Pilotage |
| Tables, API | Fonction `tonnage_retenu(trip)` source de `v_realisation_objectifs` et `v_tonnage_voyages` ; `generer_facture`, `controler_facture_fournisseur`, `dossier_financier` alignes sur la version applicable a la date d'operation ; `heures_productives` obligatoire sur FP pour les engins dont le tarif est a l'heure |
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
| Perimetre | Table declarative des routes (doc 20), gardes de droits, garde de changements non enregistres, redirections des anciennes adresses ; 14 modales metier et 16 `window.confirm` convertis (docs 17, 20) ; tokens et roles CSS, badges de niveau de verite, contrastes corriges (doc 18) ; navigation par piliers et "Mon travail" (docs 16, 19) ; decoupe de `AdminSettingsView.tsx` |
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
