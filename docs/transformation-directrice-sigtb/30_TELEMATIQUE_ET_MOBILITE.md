# 30. Telematique et mobilite

> **Erratum du 2026-12-06 (lot R0, regle D-070).** Deux hypotheses de ce document sont remplacees : aucun chauffeur n'utilise l'application (D-264 : tablettes et telephones reserves aux agents, rattaches a un site, jamais a un camion) ; la localisation continue vient des GPS embarques des camions, recus par un connecteur independant du fournisseur (D-265), et non de la tablette. Le texte ci-dessous est conserve tel quel.

Groupe B. Redige le 2026-11-22 (`date -u` : 2026-11-22 23:36 UTC). Sources web consultees le 2026-11-22. Conventions **[PD]** publiquement documente, **[AN]** analyse, comme au document 03.

## 1. Position de depart : D-190

Decision D-190 (2026-11-22, `docs/SIGTB_2.0_DECISIONS.md`) : **pas de boitier sur les engins pour l'instant** ; la source de position est le GPS de la tablette (`appareil_envoyer_positions`, D-150, D-156) ; l'application fonctionne sans boitier ; le lot 18 est clos sans developpement tant que le proprietaire ne choisit pas de materiel.

Ce document ne propose donc **aucun developpement immediat**. Il fixe : ce qui existe deja pour accueillir un materiel futur, les ecarts a corriger le jour venu, les sources possibles par ordre de valeur, et les conditions de declenchement.

## 2. Existant verifie dans le depot (commit `ea79b53`)

| Objet | Ou | Constat |
|---|---|---|
| `iot_devices` | base de reference, etendue par `20261202090000_appareils.sql` | Registre unique des appareils (tablettes, boitiers, capteurs) ; `device_type` limite a `fuel_sensor`, `gps_tracker`, `telematic_unit`, `weight_sensor`, `tire_pressure_sensor` ; `type_appareil` derive (`boitier_gps`, `traceur`, `capteur`) ; `api_key` illisible des comptes |
| `appareils_associations` | `20261202090000` | Association appareil-camion **historisee** ; seule source qui fait foi (D-152 ecart c) |
| Edge Function `iot-ingestion` | `supabase/functions/iot-ingestion/index.ts` | Routes `/gps`, `/fuel`, `/telemetry` ; authentification par `X-Device-Id` et `X-Api-Key` ; boitier actif exige |
| `ingest_gps_data` | `20261203090000` | Heure de capture conservee, sinon `non_qualifiee` ; politique D-151 ; accuse par position ; ecrit dans `positions_gps` |
| `ingest_fuel_data` | `20261111150000_iot_carburant.sql` | Ecrit dans `iot_fuel_readings` avec **`reading_timestamp = now()`** (heure de reception presentee comme heure de mesure) et `vehicle_id` lu dans **`iot_devices.vehicle_id`** (association non historisee) |
| `iot_telemetry_raw` | `20261111150000` | Charge utile brute JSON, service seulement, drapeau `processed` ; aucun traitement en aval |
| Compteurs | `20261115150000_releves_kilometriques.sql` ; pointages d'engins (D-032) | Releves km et heures saisis ; base du controle de la facture Neemba |

Ecarts [AN] a corriger avant tout branchement de capteur (pas maintenant, D-190) :

1. `ingest_fuel_data` contredit les regles appliquees au GPS par D-156 : heure de mesure inventee (heure de reception) et rattachement par `iot_devices.vehicle_id`. Le jour d'un capteur carburant, aligner sur `ingest_gps_data` : `capture_le` fourni ou mesure non qualifiee, camion resolu par `appareils_associations` a l'heure de mesure.
2. `iot_telemetry_raw` est un depot sans traitement ni conservation definie : garder comme journal brut d'entree (preuve), avec une duree de conservation et une purge comme `gps_purger_positions`.
3. `device_type` n'a pas de valeur pour une passerelle tierce (API constructeur, serveur de traceurs) : prevoir une valeur `passerelle` le moment venu.

## 3. Sources telematiques possibles

| Source | Ce qui est documente [PD] | Source | Valeur pour KOGON [AN] | Limites [AN] |
|---|---|---|---|---|
| GPS de la tablette (actuel) | Collecte Fused ou LocationManager, service au premier plan, file Room, accuse par position (spec Android) | `docs/SIGTB_GPS_ANDROID_SPEC.md` | Position et indices de rotation sans materiel ; voie D-190 | Depend de la tablette (charge, arret force, optimisation batterie) ; aucune donnee moteur |
| Traceur GPS autonome alimente par le vehicule | Les serveurs ouverts comme Traccar annoncent plus de 200 protocoles et plus de 2 000 modeles ; API REST ; une application telephone peut remplacer un traceur | [traccar.org](https://traccar.org/), [Wikipedia, Traccar](https://en.wikipedia.org/wiki/Traccar), [Hostinger, Traccar](https://www.hostinger.com/in/applications/traccar) | Position continue meme sans tablette ni chauffeur connecte | Installation sur camions loues : accord de Neemba ; abonnement SIM ; politique D-151 a etendre (poste ouvert sur le camion, deja prevue) |
| Bus CAN, J1939, interface FMS | J1939 structure les donnees en PGN et SPN ; FMS (sur J1939) definit vitesse, regime, niveau de carburant, distance totale ; les heures moteur et le niveau figurent dans les parametres FMS d'un traceur, **selon le modele et la configuration du camion** ; certains parametres exigent une interpretation propre au constructeur | [Teltonika, guide CAN](https://www.teltonika-gps.com/blog/what-is-can-bus-a-fleet-management-guide), [Teltonika, FM6300 CAN](https://wiki.teltonika-gps.com/view/FM6300_Manual_CAN), [Teltonika, J1939 et FMS sur traceurs OBD](https://teltonika-gps.com/newsroom/j1939-fms-support-available-on-obd-data-reading-trackers) | Compteur kilometrique et heures moteur lus sans saisie : controle croise des releves Neemba | Disponibilite par modele de camion non garantie ; raccordement au faisceau d'un vehicule loue ; risque de garantie |
| Capteur de niveau carburant (sonde) | Projets avec materiel supplementaire, etalonnage, installation specialisee, parfois percage du reservoir ; lecture possible par Bluetooth sur certains traceurs | [Teltonika, guide CAN](https://www.teltonika-gps.com/blog/what-is-can-bus-a-fleet-management-guide), [flespi, Teltonika FMM640](https://flespi.com/devices/fmm640) | Detection de siphonnage, consommation par rotation | Percage d'un reservoir de camion loue : accord ecrit de Neemba indispensable ; etalonnage par reservoir |
| API constructeur ISO 15143-3 (AEMP 2.0), Cat VisionLink | Instantanes de flotte et d'engin, codes defaut ; la version NextGen ajoute des series d'heures de fonctionnement cumulees, heures de ralenti, carburant cumule consomme, ratio de carburant restant ; limite de 30 appels par seconde ; API en production seulement ; donnees historiques fournies en 3 a 7 jours ouvres ; une donnee invalide de carburant ou de ralenti peut venir d'une defaillance de memoire de l'ECM | [Cat Digital, AEMP](https://digital.cat.com/node/7281), [Cat Digital](https://digital.cat.com/) | Heures et carburant des **2 chargeuses Caterpillar** sans aucun materiel ajoute, si elles sont deja equipees et abonnees | Abonnement VisionLink Connect Pro ou superieur **et** acces API distinct, identifiants distincts (guide d'un integrateur) ; donnees appartenant au titulaire de l'abonnement, a priori le loueur : accord de Neemba |
| Norme AEMP (perimetre) | Une vingtaine de parametres communs : identification, position, heures ou distance, carburant consomme, temperatures, niveau, ralenti, puissance moyenne | [Trackunit](https://trackunit.com/?p=28454) | Format commun, independant de la marque | Le perimetre exact depend du constructeur |
| Integrateur tiers (exemple) | Une GMAO du marche documente un connecteur Caterpillar AEMP 2.0 et ses prerequis | [Fleetio, integration Caterpillar AEMP 2.0](https://help.fleetio.com/en_US/caterpillar-aemp20-integration) | Montre que le connecteur est une integration standard | Aucun interet a passer par un tiers : SIGTB peut appeler l'API lui-meme |

Constat [AN] : pour KOGON, la source telematique au meilleur rapport valeur sur effort serait l'**API AEMP des chargeuses Caterpillar** (aucun materiel, aucune installation), si elles sont equipees d'un module connecte et si Neemba ouvre l'acces. Ce point n'est pas verifie : a confirmer par le proprietaire aupres de Neemba. Les camions semi-remorques n'ont pas d'equivalent documente dans les pages consultees ; leur source serait un traceur CAN.

## 4. Architecture d'ingestion sans reconstruire les modules

Principe [AN] : un capteur n'ajoute **pas de module** ; il ajoute une **source** a des faits qui existent deja (position, releve de compteur, niveau carburant, defaut). Chaque fait garde sa table, sa qualification et son journal ; la source est un attribut. Les modules (rotation, pointage, carburant, controle Neemba) lisent le fait, pas le capteur.

```mermaid
flowchart LR
  subgraph Sources
    TAB[Tablette chauffeur]
    TRK[Traceur GPS ou CAN futur]
    API[API AEMP constructeur future]
    FUEL[Sonde carburant future]
    MAN[Saisie : fiche papier scannee, ecran]
  end
  subgraph Entree["Portes d'entree (existantes ou a etendre)"]
    R1[appareil_envoyer_positions]
    R2[iot-ingestion /gps /fuel /telemetry]
    R3[Collecteur AEMP planifie : nouvelle porte, service seulement]
    R4[Fonctions de saisie et synchroniser_saisies_mobile]
  end
  RAW[(iot_telemetry_raw : journal brut, conservation limitee)]
  subgraph Faits["Faits qualifies (une table par fait)"]
    F1[(positions_gps)]
    F2[(releves de compteurs : km, heures, source etiquetee)]
    F3[(mesures carburant : capture_le, source)]
    F4[(defauts engins : code, heure, source)]
  end
  subgraph Modules["Modules inchanges"]
    M1[Rotation et indices GPS]
    M2[Pointages engins et controle facture Neemba]
    M3[Carburant : recu, distribue, inventorie]
    M4[Immobilisations et demandes d'intervention]
  end
  TAB --> R1 --> F1
  TRK --> R2
  FUEL --> R2
  API --> R3
  MAN --> R4
  R2 --> RAW
  R3 --> RAW
  R2 --> F1
  R2 --> F2
  R2 --> F3
  R3 --> F2
  R3 --> F3
  R3 --> F4
  R4 --> F2
  R4 --> F3
  F1 --> M1
  F2 --> M2
  F3 --> M3
  F4 --> M4
```

Regles d'ingestion [AN], reprises de D-156 et du document 03 :

1. Heure de mesure fournie par la source, ou mesure `non_qualifiee` ; jamais l'heure de reception presentee comme mesure.
2. Rattachement au camion ou a l'engin par `appareils_associations` a l'heure de mesure.
3. Idempotence par cle de la source (identifiant de message, ou appareil et sequence).
4. Valeur brute conservee (`iot_telemetry_raw`), valeur normalisee dans le fait, unite fixe par compteur (document 03, P17).
5. Un compteur telematique ne remplace pas le releve contractuel : il le **controle**. Les heures facturables par Neemba restent les heures pointees eligibles du contrat (D-032, D-033) ; un ecart entre heures moteur AEMP et heures pointees cree une alerte motivee, jamais une correction.
6. Carburant : la livraison et la pesee CBG restent la reference ; une sonde ne fait que signaler.
7. Aucune donnee simulee non etiquetee ; un appareil d'essai est marque comme tel.
8. Politique D-151 : la collecte de position liee a un chauffeur suit le service ouvert ; une donnee moteur d'engin (heures, carburant) n'est pas une donnee de localisation de personne, mais sa position oui.

## 5. Conditions de declenchement

Rappel du bloc 1 section 9 : « GPS par tablette et telematique leves pour le developpement par D-150 ; capteurs carburant et boitiers apres choix du materiel ». D-190 suspend le boitier. Conditions proposees [AN] pour rouvrir chaque source :

| Source | Declencheur | Preuve attendue avant developpement |
|---|---|---|
| API AEMP des chargeuses | Le proprietaire confirme que les engins sont equipes et que Neemba accorde l'acces (identifiants API distincts) | Un echange de test reel (instantane d'un engin) ; accord ecrit sur la propriete et l'usage des donnees ; aucune activation d'integration externe payante sans accord (arret D-069) |
| Traceur sur camions | Constat chiffre pendant la recette J1 : part de rotations sans indice GPS (tablette absente, eteinte, arret force) superieure a un seuil fixe par le proprietaire | Modele choisi par le proprietaire, accord de Neemba pour l'installation, un traceur d'essai sur un camion, protocole reconnu |
| Lecture CAN (km, heures) | Ecarts repetes entre km compteur saisis et km contractuels, non expliques | Liste des modeles de camions et confirmation des parametres FMS disponibles sur ces modeles |
| Sonde carburant | Ecarts carburant chiffres a J2 (recu, distribue, inventorie) non expliques par les pieces | Accord ecrit de Neemba (percage, garantie) ; etalonnage par reservoir |
| Serveur de traceurs ouvert (type Traccar) en passerelle | Plusieurs modeles de traceurs ou protocole non HTTP | Evaluation de l'empreinte sur le VPS partage (D-069 : verifier les autres sites) ; sinon traceur capable d'envoyer en HTTP directement a `iot-ingestion` |

## 6. Couts et dependances a anticiper

| Poste | Nature | Dependance |
|---|---|---|
| Tablettes et forfaits donnees (actuel) | Achat, abonnement mensuel | Operateur mobile ; couverture du site |
| Traceurs | Achat par camion, SIM par traceur, installation | Fabricant, installateur, accord de Neemba |
| Sondes carburant | Achat, installation, etalonnage | Installateur, accord de Neemba |
| API AEMP | Abonnement VisionLink au niveau exige et acces API (prix non trouve) | Caterpillar et titulaire de l'abonnement (a priori Neemba) |
| Passerelle de traceurs | Service supplementaire sur le VPS | Charge du VPS partage |
| Developpement | Porte d'entree, normalisation, ecrans de controle d'ecarts | Aucune licence |

Risques [AN] : materiel installe sur des engins qui ne sont pas a KOGON (loues) ; donnees constructeur detenues par un tiers ; dette de qualite si les ecarts de la section 2 ne sont pas corriges avant le premier capteur ; dispersion des sources si une table par fournisseur est recreee (a proscrire, D-156).

## 7. Recommandation

1. **Maintenir D-190** : tablette seule, aucune ligne de code telematique avant un declencheur de la section 5.
2. **Consigner les ecarts** de `ingest_fuel_data` et de `iot_telemetry_raw` (section 2) dans le plan, a corriger au premier branchement, pas avant.
3. **Premiere source a evaluer le jour venu** : API AEMP des chargeuses Caterpillar (aucun materiel), sous reserve de l'equipement des engins et de l'accord de Neemba ; question a poser au proprietaire.
4. **Ne jamais faire d'un capteur une base de facturation** : il controle, la piece justifie.
