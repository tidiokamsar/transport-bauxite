# Benchmark terrain et mobile : pratiques du secteur et écarts SIGTB

Rédigé le 2026-11-24 (`date -u`), sur `main` 96268b0. Document de recherche,
sans valeur de décision : toute proposition retenue passe par une décision
consignée dans `docs/SIGTB_2.0_DECISIONS.md` avant d'être codée.

## 0. Objet, méthode et limites

But : guider les prochains lots mobiles et terrain de SIGTB (transport de
bauxite par camions loués à Neemba, client CBG) en comparant les pratiques des
systèmes de gestion de flotte minière (FMS) et des applications terrain
industrielles à ce que SIGTB fait aujourd'hui.

Méthode : lecture des documentations publiques, fiches produit et guides cités
en section 4 ; lecture de SIGTB sur `main` (décisions D-054, D-089, D-159,
D-162, D-197, D-213 à D-219, D-221 ; matrice de couverture ; `src/routes/catalogue.ts`).
On extrait des **pratiques**, jamais des interfaces.

Limites :
- Les FMS du secteur (Wenco, MineStar, DISPATCH, MineOperate) supposent des
  boîtiers embarqués, du GPS haute précision et un réseau de mine. KOGON n'a ni
  GPS embarqué ni capteurs, et des chauffeurs peu habitués aux outils
  numériques. Chaque proposition est donc ramenée à une tablette par camion
  (mode camion D-214) et à la saisie au bureau.
- Les manuels opérateur détaillés des éditeurs ne sont pas publics ; seules les
  fiches produit, les catalogues de formation et un guide de référence
  indépendant (GMG) sont exploitables.
- Les chiffres de gain cités en section 4 sont des **affirmations
  d'éditeurs** sur leurs propres clients ; ils ne valent ni engagement ni
  prévision pour KOGON. Aucun chiffre n'est avancé sans source.

## 1. Pratiques du secteur, état SIGTB, écart, proposition pour KOGON

| # | Pratique du secteur (source) | SIGTB aujourd'hui | Écart | Proposition adaptée à KOGON |
|---|---|---|---|---|
| 1 | **Cycle découpé en phases** : mise en place, chargement, transport chargé, déversement, retour ; temps de cycle et d'attente mesurés automatiquement [S5][S8][S11] | Étapes du voyage déclarées par le chauffeur et confirmées par le bureau (D-213) ; phases et indicateurs de cycle reconstitués depuis les sources réelles, chaque borne avec sa nature (D-162, écran « Cycles et files d'attente ») | Écart de sens constaté dans le code : D-162 (`20261205100000_jumeau_cycles.sql`, suivant D-142) lit le passage à `AT_LOADING` comme le **départ** du camion et cherche l'arrivée au chargement dans une entrée de zone GPS ou un événement `arrivee_declaree` ; or D-213 fait confirmer `AT_LOADING` par le bouton « Je suis arrivé au chargement ». Sans GPS, l'attente au chargement reste donc « inconnue ». Côté destination, `AT_DESTINATION` puis `UNLOADING` donnent déjà l'attente | Trancher par décision le sens de `AT_LOADING` pour KOGON ; puis lire l'étape confirmée D-213 comme arrivée au chargement (nature « déclarée, confirmée »), l'attente au chargement devenant `AT_LOADING` vers `LOADING` ; jamais estimée |
| 2 | **Statut et retards déclarés par l'opérateur** sur l'écran de bord (« activer un retard ») [S6] ; retards classés selon un modèle d'usage du temps [S1][S2] | Pause début et fin (`declarer_pause`), déclarations techniques (D-216), début et fin d'immobilisation (D-221) ; causes d'immobilisation figées à six valeurs ; cause d'arrêt en texte libre sur la fiche FP | Pas de catalogue unique de codes de temps ; pas de code pour les attentes, la relève, le ravitaillement, la météo, la piste fermée ; la cause libre de la FP n'est pas agrégeable | Catalogue de codes de temps paramétrable (section 3), aligné sur le modèle GMG ; bouton « J'ai un arrêt » sur la tablette (code + début, puis fin) ; même liste sur la FP papier |
| 3 | **Inspection avant poste** sur formulaire prédéfini, avec photos, commentaires, appréciation, et utilisable hors ligne [S9][S10] | Contrôle avant départ par type d'engin, saisi depuis la tablette, résultat calculé par le serveur, départ bloquable (D-054, D-217, D-218) | Un point non conforme non bloquant n'ouvre aucun suivi ; le chauffeur suivant ne voit pas les défauts ouverts | Boucle de défaut : point non conforme = défaut ouvert sur le camion, visible au contrôle suivant, levé par la maintenance ou Neemba avec preuve (voir 1.9) |
| 4 | **Défaut constaté = demande de travail** : l'inspecteur ou le technicien crée un travail de suivi, joint photos et notes [S12] ; le défaut signalé au tour du camion devient un ordre de travail [S15] | Déclarations techniques routées par type vers les rôles (D-216), dossiers du centre de contrôle (D-160, D-161) ; aucune immobilisation ni intervention créée automatiquement | Conforme au principe « le système recommande, l'humain décide » ; manque le lien explicite défaut d'inspection vers dossier et vers intervention Neemba | Rattacher le défaut d'inspection au même dossier que la déclaration technique ; décision humaine inchangée |
| 5 | **Affectation et consignes poussées à l'opérateur** ; messagerie opérateur vers salle de contrôle pour l'état des pistes, les urgences, les contrôles, les changements de statut [S6][S7] | Ma mission, consignes avec accusé de lecture, demande d'aide (D-215) | Le chauffeur ne peut envoyer que des déclarations ou une demande d'aide ; pas de messages courts prédéfinis | Messages prédéfinis du chauffeur (piste impraticable, attente anormale au chargement, pont-bascule fermé), chacun étant un événement à qualifier (D-159), sans texte libre obligatoire |
| 6 | **Relève de poste maîtrisée** : les systèmes visent à réduire l'impact des changements de poste et des arrêts carburant [S11] | Service ouvert par code chauffeur (D-157) ; consignes de passation du poste au bureau (`postes.consignes_*`) | Pas de passation camion à camion : compteur, carburant, défauts ouverts et consignes en cours ne sont pas remis au chauffeur suivant | Fiche de relève sur la tablette à la fermeture du service : compteur, niveau carburant déclaré, défauts ouverts, remarque ; affichée au chauffeur suivant à l'ouverture |
| 7 | **Charge utile** suivie à chaque chargement, conformité de charge recherchée [S3][S11] | Poids du ticket CBG saisi (D-221) ou importé ; rapprochement CBG | Pas d'indicateur de sous-charge ou de surcharge par camion | Indicateur « charge par rotation » depuis les tickets CBG, comparé à une charge cible saisie par engin dans le dossier contractuel ; aucune cible par défaut |
| 8 | **Carburant en quatre points de contrôle** : réception, mesure de cuve, distribution (compteur, opérateur, heure), affectation à l'engin (identifiant, compteur km ou heures) ; rapprochement stock initial + réceptions - sorties = stock attendu, écart expliqué [S16] ; identification de l'engin avant distribution [S17] | Réceptions, cuves et inventaires, distribution aux engins, livraisons CBG, anomalies (menu Carburant) ; fiche FC avec index pompe, compteur, confirmation du destinataire (D-089) ; carburant reçu déclaré par la tablette (D-221) | L'identification de l'engin à la pompe reste manuelle ; pas d'étiquette QR camion (D-219 couvre pneus et articles) | Étiquette QR sur chaque camion (même mécanisme que D-219) scannée par le pompiste ; compteur exigé à chaque distribution ; rapprochement par cuve et par jour présenté dans le vocabulaire des quatre points |
| 9 | **Pneus** : une fiche par pneu et par position ; pression à froid, coupures et usure relevées au contrôle avant poste avec photo ; rotations planifiées ; motif de dépose et destination (réparation, rechapage, rebut) ; coût par heure [S15][S18] ; surveillance de pression et température par capteurs [S13][S14] | Cycle de vie complet (D-091, D-067), inspections, QR et scan des pneus (D-219), seuils de profondeur et d'inspection | Le constat du chauffeur (`probleme_pneumatique`, D-216) n'est pas lié à la position du pneu ; le contrôle avant départ ne cible pas une position | Ajouter « position » (liste du plan d'essieux) à la déclaration pneumatique et aux points de contrôle de catégorie pneu ; le gestionnaire pneus rattache le constat à l'inspection du pneu |
| 10 | **Hors ligne** : saisies conservées sur l'appareil puis transmises au retour du réseau [S8] ; formulaires disponibles hors ligne [S10][S19] | File hors ligne idempotente, accusé par ligne, correction d'une saisie refusée (D-154, D-210, D-221) ; copies de lecture datées | Couvert | Conserver ; vérifier que tout nouvel écran terrain passe par la même file |
| 11 | **Identification et connexion** de l'opérateur sur l'écran de bord [S6] | Code chauffeur à 6 chiffres sur la tablette du camion (D-157) | Couvert | Conserver |
| 12 | **Indicateurs de temps normalisés** : disponibilité physique, mécanique, utilisation, efficacité opérationnelle, définis sur le modèle d'usage du temps [S1] | DM, DO, utilisation, MTBF et MTTR sur les immobilisations et les heures requises des postes (D-197) | Les attentes et retards opérationnels n'entrent dans aucun indicateur faute de codes | Une fois les codes en place : efficacité opérationnelle et part des attentes par camion et par poste, avec source, période et fiabilité (règle 5) |
| 13 | **Granularité raisonnable** : la plupart des sites retiennent trois ou quatre niveaux et 15 à 40 catégories terminales ; un code que l'opérateur ne distingue pas de son voisin est utilisé au hasard [S2] | Sans objet (pas de catalogue) | Risque de catalogue trop fin pour des chauffeurs peu habitués au numérique | Deux niveaux, une quinzaine de codes visibles par le chauffeur, pictogramme et libellé court ; les codes fins restent au bureau |

## 2. Les dix améliorations les plus rentables

Classement par valeur métier rapportée à l'effort, dans l'ordre des jalons
(J1 puis J2 puis J3). Effort : S (quelques jours, sans migration lourde),
M (une migration et un écran), L (plusieurs lots).

| Rang | Amélioration | Valeur métier | Effort | Dépendances | Jalon |
|---|---|---|---|---|---|
| 1 | **Cycles sur les étapes confirmées** (1.1) : décision sur le sens de `AT_LOADING` (départ selon D-142 et D-162, arrivée au chargement selon D-213), puis D-162 lit l'étape confirmée comme arrivée au chargement | Temps d'attente au chargement mesuré sans GPS embarqué (aujourd'hui « inconnu ») ; explique l'écart entre objectif et réalisé du poste | S | D-142, D-162, D-213 (fusionnés) ; décision préalable | J1 |
| 2 | **Catalogue des codes de temps** (section 3) : table paramétrable par l'administrateur, classe GMG, imputation (KOGON, Neemba, CBG, externe), aucune valeur métier imposée par le code | Base commune exploitation, maintenance, Neemba ; prérequis des rangs 3, 8 et 10 | M | D-197 (`classes_causes_arret`), causes d'immobilisation conservées | J2 |
| 3 | **Bouton « J'ai un arrêt »** sur la tablette : code, début, fin ; généralise `declarer_pause` ; même liste imprimée sur la FP | Rend visibles les attentes chargeuse, pesée CBG, piste, météo ; arguments chiffrés dans les comités Neemba et CBG | M | Rang 2 ; D-159, D-154 | J2 |
| 4 | **Attente au pont-bascule CBG** : étape ou code distinct « attente pesée CBG » | Isole un temps imputable au client, utile au rapprochement et aux engagements contractuels | S | Rang 1 ou 3 | J1 |
| 5 | **Boucle de défaut du contrôle avant départ** (1.3, 1.4) : défaut ouvert visible au contrôle suivant, rattaché au dossier, levé avec preuve | Évite qu'un défaut connu roule plusieurs postes ; preuve opposable à Neemba | M | D-054, D-217, D-160 | J2 |
| 6 | **QR camion pour la distribution carburant** (1.8) : étiquette camion, scan par le pompiste, compteur exigé | Supprime les erreurs d'engin à la pompe ; fiabilise L/km et L/h | S | D-219 (mécanisme d'étiquette et de scan) | J2 |
| 7 | **Fiche de relève camion** (1.6) : compteur, carburant déclaré, défauts ouverts, remarque, affichée au chauffeur suivant | Continuité entre postes ; responsabilité claire sur l'état du camion | M | D-157, rang 5 | J2 |
| 8 | **Charge par rotation** (1.7) depuis les tickets CBG contre une charge cible saisie par engin | Repère sous-charges et surcharges, donc tonnes facturables perdues et usure | S | Tickets CBG saisis ; charge cible à saisir par le propriétaire (aucune valeur par défaut) | J1 |
| 9 | **Messages prédéfinis du chauffeur** (1.5) et position du pneu dans la déclaration pneumatique (1.9) | Moins d'appels radio ; constats exploitables sans texte libre | S | D-215, D-216, plan d'essieux D-091 | J2 |
| 10 | **Rapport de poste par catégorie de temps** : heures par classe et par camion, efficacité opérationnelle, avec source, période et fiabilité | Pilotage sans tableur parallèle ; support des comités | M | Rangs 2 et 3 ; D-197 | J3 |

Principes transverses pour des chauffeurs peu habitués au numérique (déjà
appliqués par D-218, à conserver) : gros boutons avec pictogramme, une seule
action proposée à la fois, libellés courts en français simple, aucune saisie
libre obligatoire hors « autre », retour visible de l'état d'envoi.

**Reste soumis à déclencheur (CLAUDE.md section 9), hors de ces dix lots :**
- Lecture automatique des tickets (OCR) : échantillon de tickets réels et constat que l'import CSV du relevé CBG ne suffit pas.
- Saisie vocale, langues locales : demande des agents de terrain pendant la recette J1.
- Prévisions, détection d'anomalies, recommandations calculées (dont l'affectation automatique des camions [S6][S11]) : durée de données réelles validées fixée par le propriétaire.
- Portails Neemba et CBG : accord du partenaire et test d'isolation RLS vert.
- Capteurs carburant, jauges connectées, surveillance de pression des pneus [S13][S14], boîtiers télématiques : après choix du matériel ; l'application fonctionne sans.
- Signature électronique des PV et relevés : cadre juridique fourni par le propriétaire.

## 3. Codes de retards et d'arrêts proposés

Structure : la classe suit le modèle d'usage du temps du Global Mining
Guidelines Group (GMG) [S1], qui sépare temps d'indisponibilité (Downtime),
attente opérationnelle (Operating Standby), attente externe (External
Standby), retard opérationnel (Operating Delay), temps non productif
(Non-Productive) et temps productif (Productive). Le GMG précise que ses
catégories sont des recommandations, non une norme [S1]. Deux niveaux
seulement, conformément au conseil de granularité [S2]. Les libellés sont des
propositions à valider avec l'exploitation et Neemba ; leur classement est
paramétrable, comme `classes_causes_arret` (D-197).

| Code | Libellé chauffeur | Classe GMG | Exemple GMG correspondant [S1] | Source SIGTB actuelle |
|---|---|---|---|---|
| PR-CHG | Chargement | Productif | Trucks : load | Étape D-213 |
| PR-TRC | Transport chargé | Productif | Trucks : haul loaded | Étape D-213 |
| PR-DEC | Déchargement | Productif | Trucks : dump | Étape D-213 |
| PR-RET | Retour à vide | Productif | (cycle camion) | Étape D-213 |
| AT-CHG | Attente au chargement | Productif (attente) | Wait at loading unit | Calcul rang 1 |
| AT-DEC | Attente au déchargement | Productif (attente) | Wait at dump | Calcul rang 1 |
| AT-PES | Attente pesée CBG | Productif (attente) | Wait at dump (adapté) | Nouveau (rang 4) |
| NP-CAR | Ravitaillement carburant | Non productif | Fuelling | Carburant reçu D-221 |
| NP-INS | Attente d'instruction ou d'affectation | Non productif | Wait for assignment / instruction | Nouveau |
| NP-PST | Piste à dégager ou impraticable | Non productif | Stopped for road cleanup | Nouveau |
| NP-BEN | Nettoyage de benne | Non productif | Box cleaning | Nouveau |
| NP-MET | Pluie ou visibilité, chauffeur à bord | Non productif | Weather, if operator remains on unit | Nouveau |
| RO-REL | Relève de poste | Retard opérationnel | Shift change | Nouveau (rang 7) |
| RO-PAU | Pause repas | Retard opérationnel | Lunch / coffee breaks | `declarer_pause` |
| RO-PRI | Prière | Retard opérationnel | Prayer | Nouveau |
| RO-CTL | Contrôle avant départ | Retard opérationnel | Equipment checks | D-054, D-217 |
| RO-SEC | Causerie ou réunion sécurité | Retard opérationnel | Safety meeting | Nouveau |
| RO-CHF | Pas de chauffeur | Retard opérationnel | No operator | Nouveau |
| AO-CHA | Chargeuse indisponible | Attente opérationnelle | Loading unit out of digging | Nouveau |
| AO-NRQ | Camion non requis | Attente opérationnelle | Not required | Nouveau |
| AO-ZON | Zone de chargement inaccessible | Attente opérationnelle | Work area unavailable | Nouveau |
| AE-EXT | Arrêt imposé par CBG ou par l'extérieur | Attente externe | Work suspension by owner (SBO) ; force majeure, labour dispute (SBE) | Nouveau ; classe à trancher selon la cause |
| IN-PAN | Panne | Indisponible | Downtime | `immobilisations.cause` = panne |
| IN-MPL | Maintenance planifiée | Indisponible | Downtime | maintenance_planifiee |
| IN-PNE | Pneumatique | Indisponible | Downtime | pneumatique |
| IN-ACC | Accident | Indisponible | Downtime | accident |
| IN-PIE | Attente de pièce | Indisponible | Downtime | attente_piece |

Règles proposées :
- Le chauffeur ne voit qu'une quinzaine de codes (attentes, non productif,
  retards, chargeuse indisponible, panne) ; les classes externes et la
  qualification restent au bureau (D-159).
- Les codes IN-* ne créent pas d'immobilisation : ils alimentent un
  signalement que le bureau transforme ou non en immobilisation, comme
  `immobilisation_signalee` (D-216).
- Le GMG distingue l'attente opérationnelle de l'attente externe par une durée
  de 12 heures pour certaines causes (coupure d'accès, coupure de courant)
  [S1] ; ce seuil reste un paramètre, non une valeur codée.
- Imputation par code (KOGON, Neemba, CBG, externe) saisie par
  l'administrateur ; aucune imputation par défaut.

## 4. Sources

Consultées le 2026-11-24. Les chiffres marqués « éditeur » sont des
affirmations commerciales sur des clients nommés ou non, non vérifiées.

- [S1] Global Mining Guidelines Group, *A Standardized Time Classification Framework for Mobile Equipment in Surface Mining : Operational Definitions, Time Usage Model, and Key Performance Indicators*, version du 13 juillet 2020 : https://gmggroup.org/wp-content/uploads/2024/07/20200713_Time_Classification_Framework-GMG-DAU-v01-r01-1.pdf
- [S2] MiningFMS, *Time Usage Models in Mining* (granularité : trois ou quatre niveaux, 15 à 40 catégories terminales ; codes indiscernables utilisés au hasard) : https://miningfms.com/knowledge-base/time-models/time-usage-in-mining/
- [S3] Wenco, *Boost Mine Payloads and Productivity* (suivi des tonnes restantes par l'opérateur, attentes au chargement, au déversement et au ravitaillement ; éditeur : production accrue « d'au moins 11 % ») : https://www.wencomine.com/vision/boost-mine-payloads-and-productivity
- [S4] Komatsu, *DISPATCH* (réduction des temps morts, utilisation des engins) : https://www.komatsu.com/en-us/technology/smart-mining/loading-and-haulage/dispatch
- [S5] International Mining, rapport FMS de mai 2020, diffusé par iVolve (Wenco : listes de contrôle avant poste sur l'écran de bord ; éditeur Modular : TMPH passé de 958 à 1 238 entre mai et décembre 2019 chez un client ; GroundHog : stockage à bord et envoi au retour du réseau) : https://www.ivolve.com/wp-content/uploads/2020/05/International-Mining-FMS-Report-May-2020.pdf
- [S6] Caterpillar, catalogue de formation MineStar (cours Fleet : connexion, affectations, messages, activation des retards sur l'écran de bord) : http://s7d2.scene7.com/is/content/Caterpillar/CM20191106-f473a-8ac1c
- [S7] Hexagon, brochure OP Pro (communication opérateur et salle de contrôle sur l'état des pistes, urgences, contrôles, changements de statut ; affectation au ravitaillement sur seuil) : https://ichs-p-001.sitecorecontenthub.cloud/api/public/content/op-pro-brochure?v=13e46f34
- [S8] GroundHog, *Dispatch Operator Handbook* (temps de cycle chargement, trajet, déversement, retour ; files et temps morts ; retards, pannes et fermetures de pistes) : https://groundhogapps.com/dispatch-operator-handbook/
- [S9] Caterpillar, *Cat Inspect* (tâches d'inspection prédéfinies avec photos) : https://digital.cat.com/applications/cat-inspect et https://www.cat.com/en_US/articles/for-owners/Using-Cat-Inspect-for-Equipment-Inspections.html
- [S10] Caterpillar, vidéo *Cat Inspect App : Offline Mode Capabilities* : https://www.youtube.com/watch?v=BMWFsVUQILc
- [S11] Caterpillar, *Cat Fleet for Surface* (temps de cycle, charge utile, réduction des attentes au chargement et au ravitaillement, impact des relèves) : https://www.cat.com/en_US/products/new/technology/fleet/fleet/105120.html
- [S12] IBM, *Maximo Mobile overview* (inspections, relevés de compteurs, travaux de suivi, photos et notes jointes) : https://www.ibm.com/docs/en/maximo-manage/cd?topic=overview-maximo-mobile
- [S13] Michelin, *MEMS 4* (pression et température des pneus, alertes hors plage) : https://business.michelinman.com/services/mining/michelin-mems-4
- [S14] Bridgestone, *Toolbox* et *Tirematics* (gestion des pneus montés et des résultats d'inspection ; surveillance de pression et température) : https://www.bridgestone.com/technology_innovation/fleet_solution/
- [S15] HVI, *Haul Truck Tire Management Software for Mining* (fiche par pneu et position, relevés au contrôle avant poste, motif de dépose, défaut signalé devenant ordre de travail) : https://heavyvehicleinspection.com/industries/mining/haul-truck-tire-management-software
- [S16] HVI, *Mining Fuel Reconciliation and Loss Control Guide* (quatre points de contrôle ; formule de rapprochement ; exemple de l'auteur : écart inexpliqué de 1 600 L sur 40 000 L) : https://heavyvehicleinspection.com/industries/mining/fuel-reconciliation-and-loss-control-on-mine-sites
- [S17] Veridapt, articles sur Orpak (identification automatique du véhicule à la distribution ; saisie du compteur km et des heures par l'opérateur) : https://www.veridapt.com/news/articles/fuel-management-system-optimizing-operations-in-mining-and-railroads et https://www.veridapt.com/news/articles/fuel-management-reconciliation-and-emissions-tracking-are-at-the-core
- [S18] Magna Tyres, *How to Calculate the Cost per Hour of Mining and Earthmoving Tires* : https://magnatyres.com/us/academy/how-to-calculate-the-cost-per-hour-of-mining-and-earthmoving-tires/
- [S19] SAP, *SAP Service and Asset Manager* (formulaires saisis en ligne ou hors ligne ; relevés, notifications, inventaires) : https://www.sap.com/products/scm/asset-manager.html et https://help.sap.com/docs/service-asset-manager

Non retenus faute de documentation publique exploitable : manuels opérateur
détaillés de Wenco, DISPATCH et MineOperate, Fuelfix, TreadStat. Leurs
pratiques ne sont pas décrites ici plutôt que supposées.
