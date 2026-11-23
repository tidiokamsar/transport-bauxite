# Lot T7. Telematique et intelligence (sous declencheurs)

Redige le 2026-11-23 (`date -u`), commit `2118f4f`. Sources : doc 33 (T7), doc 30 (telematique : sections 4 a 7), doc 29 (sections 3, 4, 6 et 7), doc 03 (progression regles, alertes, statistiques, modeles), doc 12, CLAUDE.md bloc 1 section 9, D-150, D-156, D-190. Conventions : voir `T0_FONDATIONS.md`.

**Ce lot n'est pas planifie.** Les tickets ci-dessous sont prepares pour qu'une equipe puisse demarrer le jour ou un declencheur est atteint ; aucun n'est commence avant (D-069 : "extensions a declencheur : ne pas les commencer" ; D-190 : tablette seule, pas de boitier). Les horodatages de migration seront fixes au declenchement (strictement superieurs au maximum du moment) ; les numeros pgTAP 122 et suivants sont reserves.

## 1. Objectif

Ajouter des sources (traceurs, API constructeur, sondes) a des faits qui existent deja, sans creer de module ; puis, sur donnees reelles validees, passer des regles deterministes aux alertes, aux statistiques et seulement ensuite aux modeles predictifs. Un capteur controle, la piece justifie : aucun capteur ne devient base de facturation.

## 2. Declencheurs et prerequis

| Declencheur | Source | Preuve attendue avant tout developpement | Tickets debloques |
|---|---|---|---|
| Trois mois de donnees reelles validees (D-190 ; duree fixee par le proprietaire, fiche point 14) | Bloc 1 section 9 | Periodes facturees avec PV J1 ; donnees de cycle et de couts sur la meme duree | T7-09, T7-10 |
| Choix du materiel (traceur, sonde) par le proprietaire | D-190, doc 30 section 5 | Modele choisi, un appareil d'essai etiquete, protocole reconnu | T7-01, T7-02, T7-05, T7-06 |
| Accord de Neemba (installation sur engins loues, acces API constructeur ISO 15143-3) | doc 30 sections 5 et 6 | Accord ecrit sur la propriete et l'usage des donnees ; identifiants API distincts ; un echange de test reel | T7-03, T7-04 |
| Part de rotations sans indice GPS superieure a un seuil fixe par le proprietaire, constatee pendant la recette J1 | doc 30 section 5 | Mesure chiffree sur la periode de recette | T7-05 |
| Graphe de pistes saisi et maintenu par KOGON | doc 29 sections 3 et 4 | Troncons et itineraires saisis dans `infrastructures_site` ; cartographie de l'existant faite (regle 6) | T7-07, T7-10 |
| Tablettes en service (lot T6 termine) | D-150, D-190 | Positions reelles dans `positions_gps` | T7-08 |
| Activation d'une integration externe payante | D-069 (arret) | Accord explicite du proprietaire | T7-04 et toute sonde externe |

## 3. Perimetre et hors perimetre

| Perimetre (prepare) | Hors perimetre |
|---|---|
| Corrections de l'ingestion existante au premier branchement ; journal brut ; compteurs, mesures carburant et defauts comme faits a source etiquetee ; collecteur AEMP ; traceurs par `iot-ingestion` ; itineraires contractuels de troncons et evenements geographiques complementaires ; vue unifiee des indices GPS par rotation ; regles d'anomalies, puis statistiques, puis modeles ; controle d'ecart par moteur d'itineraire | Toute facturation fondee sur un capteur ; toute table par fournisseur (interdit, D-156) ; OCR, voix, signature, portails (autres declencheurs du bloc 1 section 9) ; passerelle de traceurs sur le VPS partage sans evaluation d'empreinte (D-069) |

## 4. Decisions KOGON prealables

| Decision | Tickets | Comportement par defaut |
|---|---|---|
| Duree de donnees reelles validees avant previsions (fiche proprietaire, point 14) | T7-09, T7-10 | Trois mois (D-190) |
| Seuil de rotations sans indice GPS declenchant les traceurs | T7-05 | Aucun seuil : pas de traceur |
| Premiere source a evaluer (doc 30 recommandation 3) | T7-04 | API AEMP des chargeuses Caterpillar, sous reserve d'equipement et d'accord Neemba |
| KD-19 Transbordement et changement de destination | T7-07 | Signaler seulement (`destination_differente`), aucune correction automatique |

## 5. Tickets prepares

### T7-01. Corriger l'ingestion carburant existante (premier branchement) RI

| Champ | Contenu |
|---|---|
| Description | `ingest_fuel_data` (`20261111150000_iot_carburant.sql`) date la mesure a la reception (doc 04, ligne Telematique ; doc 30 section 2). Utiliser l'heure de mesure fournie par la source, sinon qualifier la mesure `non_qualifiee` ; rattachement a l'engin par `appareils_associations` a l'heure de mesure ; idempotence par cle de source. |
| Fichiers | `supabase/functions/iot-ingestion/` |
| SQL | `CREATE OR REPLACE FUNCTION public.ingest_fuel_data` ; tables `iot_fuel_readings`, `appareils_associations` |
| Migration | A horodater au declenchement : `<horodatage>_t7_ingestion_carburant_capture.sql` |
| Ecrans, routes | `/plus-tard/jauges` (hors menu) |
| Droits | Jeton d'appareil |
| Acceptation | Une mesure sans heure source n'est jamais presentee comme mesuree ; renvoi du meme message sans doublon |
| Tests | pgTAP 122 (reserve) |
| Dependances | Choix du materiel |
| Estimation, risque | M ; risque latent tant que non corrige (aucun appareil branche) |
| Retour arriere | Definition precedente reappliquee |

### T7-02. Journal brut a conservation limitee

| Champ | Contenu |
|---|---|
| Description | `iot_telemetry_raw` (base Bolt, politiques `20260903090100_restrict_open_rls_policies.sql`) devient le journal brut unique de `iot-ingestion` et du collecteur AEMP : valeur brute conservee, duree de conservation a parametrer, purge par tache serveur sur le modele de `gps_purger_positions`. |
| Fichiers | `supabase/functions/iot-ingestion/` |
| SQL | Table `iot_telemetry_raw` (colonnes additives si besoin) ; A CREER fonction de purge |
| Migration | A horodater au declenchement |
| Ecrans, routes | Aucun |
| Droits | Ecriture par la fonction d'ingestion seule ; lecture admin |
| Acceptation | Aucune donnee normalisee lue depuis le journal brut par un module |
| Tests | pgTAP 123 (reserve) |
| Dependances | T7-01 |
| Estimation, risque | S ; volume a mesurer |
| Retour arriere | Purge desactivee |

### T7-03. Compteurs telematiques comme source de controle

| Champ | Contenu |
|---|---|
| Description | Les releves de compteur (km, heures) recoivent une source etiquetee (`saisie`, `telematique`) et une unite fixe par compteur ; un ecart entre heures moteur constructeur et heures pointees cree un dossier de controle motive, jamais une correction (doc 30 regle 5) : les heures facturables Neemba restent les heures pointees eligibles (D-032, D-033). |
| Fichiers | Ecran de controle Neemba (`src/components/Contrats/DetailFactureNeemba.tsx`) |
| SQL | Tables `releves_compteur`, `pointages_engins` (colonnes de source additives) ; `dossier_inserer` |
| Migration | A horodater au declenchement |
| Ecrans, routes | `/finance/factures-neemba/:id/controler` (comparaison) |
| Droits | `contracts`, `maintenance` |
| Acceptation | Aucun montant attendu ne change du fait d'un compteur telematique |
| Tests | pgTAP 124 (reserve) |
| Dependances | T7-04 ou T7-05 ; T1-11 |
| Estimation, risque | M ; nul pour la facturation |
| Retour arriere | Source ignoree par les lecteurs |

### T7-04. Collecteur AEMP (ISO 15143-3) pour les chargeuses

| Champ | Contenu |
|---|---|
| Description | Collecteur planifie (service, pas de module) qui lit l'instantane constructeur et alimente le journal brut puis les faits (heures, carburant, defauts). Activation seulement apres accord Neemba et accord du proprietaire sur le cout (integration externe, arret D-069). |
| Fichiers | A CREER une fonction Edge ou une tache serveur (choix au declenchement, empreinte sur le VPS partage evaluee) |
| SQL | Faits existants ; table de defauts engins A CREER si aucune table existante ne convient (cartographie prealable, regle 6) |
| Migration | A horodater au declenchement |
| Ecrans, routes | Fiche engin, onglet telematique (route a ajouter au doc 20) |
| Droits | Service ; lecture `vehicles`, `maintenance` |
| Acceptation | Un echange de test reel consigne ; secrets hors git |
| Tests | pgTAP 125 (reserve) ; test d'integration sur jeu enregistre |
| Dependances | Accord Neemba ; T7-02 |
| Estimation, risque | L ; donnees detenues par un tiers |
| Retour arriere | Collecteur arrete ; donnees conservees |

### T7-05. Traceurs sur camions par `iot-ingestion`

| Champ | Contenu |
|---|---|
| Description | Traceur envoyant en HTTP a `iot-ingestion` (`/gps`) vers `ingest_gps_data` puis `positions_gps` (source unique, D-156), rattachement par `appareils_associations`, heure de capture distincte de la reception, aucun lissage. Passerelle de traceurs seulement si plusieurs protocoles l'exigent, apres evaluation de l'empreinte. |
| Fichiers | `supabase/functions/iot-ingestion/` |
| SQL | `ingest_gps_data` (`20261203090000_positions_gps.sql`), `positions_gps`, `appareils_associations` |
| Migration | A horodater au declenchement (si changement) |
| Ecrans, routes | Carte unique (T4-19) |
| Droits | Jeton de boitier |
| Acceptation | Un traceur d'essai etiquete sur un camion ; positions qualifiees, aucune donnee simulee non etiquetee |
| Tests | pgTAP 126 (reserve) |
| Dependances | Seuil du proprietaire ; choix du materiel ; accord Neemba (installation) |
| Estimation, risque | M ; materiel sur engins loues |
| Retour arriere | Appareil revoque (`appareil_revoquer`) |

### T7-06. Sondes carburant : signal seulement

| Champ | Contenu |
|---|---|
| Description | Mesures de niveau comme fait a source etiquetee ; la livraison et la pesee CBG restent la reference ; un ecart cree un dossier, jamais un mouvement de stock. |
| Fichiers | `src/components/Fuel/CapteursCarburantView.tsx` (hors menu aujourd'hui) |
| SQL | `iot_fuel_readings` ; `dossier_inserer` |
| Migration | A horodater au declenchement |
| Ecrans, routes | `/plus-tard/jauges` puis `/carburant/analyse` |
| Droits | `fuel` |
| Acceptation | Aucun inventaire modifie par une sonde |
| Tests | pgTAP 127 (reserve) |
| Dependances | Ecarts carburant J2 chiffres et non expliques ; accord Neemba ; etalonnage par reservoir |
| Estimation, risque | M ; etalonnage |
| Retour arriere | Sonde revoquee |

### T7-07. Itineraires contractuels et evenements geographiques complementaires

| Champ | Contenu |
|---|---|
| Description | Distance de reference opposable par itineraire de troncons (doc 29 section 4 : propositions `ITINERAIRES_CONTRACTUELS`, `ITINERAIRE_TRONCONS`, a cartographier contre `infrastructures_site` et `distances_reference` avant creation) ; evenements `hors_itineraire`, `destination_differente`, `ticket_sans_passage` comme indices, jamais corrections. |
| Fichiers | `src/components/Geofencing/GeofencingView.tsx`, carte unique |
| SQL | `infrastructures_site`, `evenements_geographiques`, `distances_reference` ; tables A CREER apres cartographie |
| Migration | A horodater au declenchement |
| Ecrans, routes | `/admin/infrastructures`, onglet indices GPS de la rotation |
| Droits | `trips` ; saisie des troncons : exploitation |
| Acceptation | Une distance contractuelle ne depend d'aucune position GPS |
| Tests | pgTAP 128 (reserve) |
| Dependances | Graphe de pistes saisi ; KD-19 |
| Estimation, risque | L ; saisie et maintenance du graphe par KOGON |
| Retour arriere | Indices desactives |

### T7-08. Vue unifiee des indices GPS par rotation

| Champ | Contenu |
|---|---|
| Description | Deux moteurs d'evenements existent (`calculer_evenements_geographiques` vers `evenements_geographiques`, `detecter_evenements_gps` vers `evenements_operationnels`) ; une lecture unique par rotation pour la fiche du voyage et le registre d'alertes (doc 29 section 6.3). Distinguer "jamais equipe" de "hors ligne" (etat GPS `inconnu`). |
| Fichiers | `src/components/Operations/DetailVoyage.tsx` |
| SQL | A CREER vue `v_indices_gps_rotation` |
| Migration | A horodater au declenchement |
| Ecrans, routes | `/operations/voyages/:id?onglet=indices-gps` |
| Droits | `trips`, positions limitees aux roles D-156 |
| Acceptation | Aucun trou comble ; incertitude exposee |
| Tests | pgTAP 129 (reserve) |
| Dependances | Tablettes en service (T6) |
| Estimation, risque | M ; nul |
| Retour arriere | `DROP VIEW` |

### T7-09. Regles d'anomalies, statistiques, puis modeles

| Champ | Contenu |
|---|---|
| Description | Progression imposee (doc 03, doc 12) : (1) regles deterministes parametrees qui ouvrent des dossiers de controle ; (2) statistiques descriptives par engin, chauffeur, piste ; (3) seulement ensuite, modeles predictifs dont chaque sortie est etiquetee estimee et jamais appliquee sans decision humaine (CDC 11.5). Les seuils sont fixes par KOGON. |
| Fichiers | Centre de pilotage (T5-11) |
| SQL | `regles_controle`, `dossiers_controle` (existants) ; fonctions statistiques A CREER au declenchement |
| Migration | A horodater au declenchement |
| Ecrans, routes | `/pilotage/controle/regles`, `/pilotage/analyses/*` |
| Droits | `reports` ; parametrage : admin |
| Acceptation | Aucune prevision affichee sans etiquette, periode d'apprentissage et date |
| Tests | pgTAP 130 et suivants (reserves) |
| Dependances | Trois mois de donnees reelles validees |
| Estimation, risque | L ; risque de fausse confiance |
| Retour arriere | Regles desactivees |

### T7-10. Controle d'ecart par moteur d'itineraire (OSRM ou Valhalla)

| Champ | Contenu |
|---|---|
| Description | Apres saisie d'un graphe complet : comparer km compteur, km GPS et km de troncons pour signaler les ecarts ; jamais pour facturer (TD-04). Service supplementaire sur le VPS partage seulement apres evaluation d'empreinte (D-069). |
| Fichiers | Aucun au stade de preparation |
| SQL | Lecture `v_distances_voyage`, itineraires de T7-07 |
| Migration | A horodater au declenchement |
| Ecrans, routes | Onglet indices GPS de la rotation |
| Droits | `trips` |
| Acceptation | Ecart affiche comme indice ; aucune distance facturable modifiee |
| Tests | A definir au declenchement |
| Dependances | T7-07 ; trois mois de donnees |
| Estimation, risque | L ; charge du serveur partage |
| Retour arriere | Service arrete |

## 6. Synthese

| Tickets prepares | Estimation indicative | Migrations | pgTAP |
|---|---|---|---|
| 10 (S x 1, M x 5, L x 4), non planifies | 40 a 67 jours, a reestimer au declenchement | A horodater au declenchement | 122 et suivants reserves |

## 7. Definition de termine (applicable a chaque ticket le moment venu)

1. Le declencheur est atteint et sa preuve est consignee dans `docs/SIGTB_2.0_DECISIONS.md`.
2. Aucune table par fournisseur ; la source est un attribut du fait.
3. Aucune facturation ni inventaire modifie par un capteur ; tout ecart ouvre un dossier motive.
4. Aucune integration externe payante activee sans accord du proprietaire.
5. Les conditions communes (CI locale verte, revue independante si RLS, `SECURITY DEFINER`, argent ou migration, accord avant deploiement) s'appliquent.
