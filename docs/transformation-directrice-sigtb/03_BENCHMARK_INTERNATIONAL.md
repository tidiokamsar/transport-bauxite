# 03. Benchmark international

Groupe B. Redige le 2026-11-22 (`date -u` : 2026-11-22 23:36 UTC). Toutes les pages citees ont ete consultees le 2026-11-22 par recherche web ou lecture directe. Aucune information du projet n'a ete transmise dans les requetes (requetes generiques seulement).

## 1. Objet et methode

Objet : identifier, dans les logiciels de reference du transport minier, de la maintenance, de la pesee, des TMS, de la BI et de la collecte terrain, les principes transposables a SIGTB pour une PME (une dizaine de camions semi-remorques loues, 2 chargeuses Caterpillar, 1 pelle, un site pilote, pas de budget de licence d'un systeme de gestion de flotte minier).

Conventions :

| Marque | Sens |
|---|---|
| **[PD]** | Publiquement documente : affirme par une page consultee (souvent une page commerciale de l'editeur, donc une affirmation de l'editeur, non verifiee independamment) |
| **[AN]** | Analyse du groupe B : deduction, transposition ou jugement, sans source qui l'affirme |
| **ND** | Non documente publiquement dans les pages consultees : aucune hypothese n'est faite sur la fonction proprietaire |

Regle suivie : aucune fonction proprietaire n'est decrite au-dela de ce que les pages consultees affirment. Les chiffres de gain (pourcentages, millions de dollars) sont des affirmations commerciales et ne servent jamais d'objectif chiffre pour SIGTB.

## 2. Limites de la recherche (echecs et lacunes)

| Recherche ou lecture | Resultat |
|---|---|
| Lecture directe `cat.com` (Fleet for Surface) par le premier outil | Echec (delai de 60 s depasse) ; page lue ensuite par un second outil (resume et description seulement) |
| Page Hexagon `hxgn-mineoperate/fleet-management` | 404 (page retiree) ; page `hexagon.com/products/hexagon-op-pro` lue (redirigee vers `/products/op-pro`), resume seulement |
| Fiche Pitram sur `mining-technology.com` | Echec (connexion reinitialisee) ; Pitram documente par les resultats de recherche seulement |
| Article SME sur les tablettes a bas cout (`onemine.org`) | 403 ; seul l'extrait du moteur de recherche est disponible |
| Tarifs des systemes de gestion de flotte miniers (MineStar, Wenco, DISPATCH, OP Pro, Pitram) | Aucun tarif public trouve |
| Regles de validation de fin de poste dans Pitram | Non trouvees |
| Grille officielle de tarifs Mapbox (Map Matching) | Page officielle non lue ; sources secondaires contradictoires (voir document 29) |
| Prix d'un abonnement VisionLink et de l'API ISO 15143-3 | Non trouve ; seul le niveau d'abonnement exige est documente par un integrateur (document 30) |

## 3. Fiches par solution

### 3.1 Caterpillar MineStar (Fleet, Edge, Command)

Sources : [Cat Fleet for Surface](https://www.cat.com/en_US/products/new/technology/fleet/fleet/105120.html) ; [WesTrac, MineStar Fleet](https://westrac.com.au/technology/minestar/minestar-fleet) ; [E&MJ, fleet dispatch systems](https://www.e-mj.com/features/fleet-dispatch-systems-accelerate-mine-productivity/) ; [Cat MineStar Edge](https://www.cat.com/en_US/products/new/technology/edge/edge/114700.html) ; [WesTrac, MineStar Edge](https://westrac.com.au/technology/minestar/minestar-fleet/minestar-edge) ; [Toromont Cat, brochure Edge](https://toromontcat.com/docs/default-source/mining/minestar-edge_cm20220204-256db-beedb.pdf) ; [Cat, Command for hauling](https://www.cat.com/en_US/news/machine-press-releases/cat-minestar-command-for-hauling-manages-the-autonomous-ecosystem.html).

| Dimension | Constat |
|---|---|
| Modules | [PD] Fleet decoupe en paquets (affectation et optimisation, position et matiere selon WesTrac) ; Edge (enregistrement de production, suivi d'equipement) ; Command (autonomie) |
| Planification | [PD] gestion des changements de poste ; scenarios « what-if » (affirmation commerciale) |
| Affectation | [PD] affectation automatique des camions ; l'article E&MJ (ancien) indique que le moteur respecte les regles de circulation lors d'une reaffectation |
| Suivi | [PD] temps de cycle, charge utile, position des engins, mouvements de matiere |
| Exceptions | [PD] alertes de « misroute » (matiere envoyee au mauvais endroit), alertes de codes defaut |
| Controle des donnees | [PD] Edge : rejeu detaille d'un poste pour les questions de production et les enquetes ; « store and forward » (brochure Toromont 2021) |
| Maintenance | [PD] codes defaut ; ND au-dela |
| Rapports | [PD] tableaux de bord temps reel et rapports personnalises (WesTrac) |
| Mobile, hors ligne | [PD] afficheur embarque ; stockage puis transmission (Edge) |
| Integration | [PD] Edge recueille les heures compteur (SMU) de tous les engins, pas seulement Cat (WesTrac) ; ND sur les API |
| Taille cible | [PD] Edge presente comme plus simple, moins cher, en nuage, pour carrieres et petites exploitations (WesTrac) ; aucun prix public |

### 3.2 Wenco (groupe Hitachi Construction Machinery, renomme LANDCROS)

Sources : [Wenco, brochure Fleet Management System](https://wencomine.com/digital-brochures/wencomine-fleet-management-system) ; [Wenco, mining fleet management](https://www.wencomine.com/our-solutions/mining-fleet-management) ; [Canadian Mining Journal, Activity Dispatch](https://canadianminingjournal.com/news/fleet-management-activity-dispatch-from-wenco-controls-tie-downs-automatically) ; [Mining Magazine, Wenco System 6](https://www.miningmagazine.com/innovation/news/1264385/updates-coming-wenco) ; [Wenco, LANDCROS](https://www.wencomine.com/news/hitachi-construction-machinery-becomes-landcros-corporation) ; [Wenco, a propos](https://wencomine.com/about) ; [Mining Technology, Hitachi (Wencolite)](https://www.mining-technology.com/contractors/fleet-management-software/hitachi/).

| Dimension | Constat |
|---|---|
| Modules | [PD] Fleet Control (repartition par glisser-deposer), Asset Health, Data & Reporting, tableau de bord mobile, journal de bord electronique (System 6) |
| Affectation | [PD] le repartiteur affecte camions et engins par glisser-deposer ; l'operateur recoit la meme affectation sur l'ecran embarque ; « Dynamic Dispatch » reagit a une indisponibilite (exemple : concasseur arrete) |
| Exceptions | [PD] camions hors itineraire, chargements mal diriges, temps d'attente |
| Activites non productives | [PD] « Activity Dispatch » (2016) : changements de poste, pauses, ravitaillements, immobilisations courtes |
| Controle des donnees | ND (la brochure ne decrit ni validation ni audit des cycles) |
| Maintenance | [PD] Asset Health et alertes constructeur ; pas de module de GMAO decrit |
| Mobile | [PD] tableau de bord mobile ; mises a jour a distance du materiel embarque |
| Taille cible | [PD] « de trois a 300 camions » ; Wencolite cite pour petits et moyens sites ; preuve de concept Hitachi en nuage pour reduire les couts de demarrage des petites mines (resultats de recherche) ; aucun prix public |

### 3.3 Komatsu Modular Mining DISPATCH

Sources : [Komatsu, DISPATCH](https://www.komatsu.com/en-us/technology/smart-mining/loading-and-haulage/dispatch) ; [Mining Weekly, mine de charbon sud-africaine, 2021](https://www.miningweekly.com/print-version/modular-minings-dispatch-fleet-management-system-optimises-further-down-the-value-chain-at-large-s-african-coal-mine-2021-09-17) ; [Komatsu, etude de cas AGD Russie 2017](https://komatsu.com/-/media/case-studies/agd_russia_decreased-idle-time_increased-utilization-2017.ashx).

| Dimension | Constat |
|---|---|
| Affectation | [PD] optimisation de site : affectation dynamique des camions aux points de chargement et de dechargement pour reduire attente et files |
| Itineraires | [PD] jumeau numerique vivant (engins, lieux, routes de roulage), optimisation continue des itineraires |
| Modules | [PD] Parkup (fin de poste), Fueling (files de ravitaillement), Blending (melange au concasseur et aux stocks) |
| Extensions | [PD] Roadways (detection automatique de l'etat des routes), Replenish (ravitaillement et recharge), Adaptive Config (reglage assiste) |
| Controle des donnees | [PD] seule mention : la precision des donnees de roulage conditionne le benefice ; ND sur les regles |
| Constat de tiers | [PD] Mining Weekly souligne que le resultat depend fortement de la configuration et de l'usage par les repartiteurs |

### 3.4 Hexagon (OP Pro, ex Jigsaw / Jmineops)

Sources : [Hexagon OP Pro](https://hexagon.com/products/hexagon-op-pro) ; [Hexagon OP Pro HP](https://hexagon.com/products/hxgn-mineoperate-op-pro-hp) ; [Hexagon OP Fleet Analytics](https://hexagon.com/products/hxgn-mineoperate-op-fleet-analytics) ; [DirectIndustry, OP Pro LP](https://directindustry.com/prod/hexagon-ppm/product-123785-2643730.html) ; [Hexagon et BUMA, 2023](https://hexagon.com/company/newsroom/press-releases/2023/hexagon-and-buma-successfully-deploy-mineoperate-op-pro-in-indonesia) ; [Leica Geosystems, Jigsaw](https://leica-geosystems.com/about-us/news-room/customer-magazine/reporter-75/turning-data-into-knowledge-with-jigsaw/turning-data-into-knowledge-with-jigsaw_1) ; [Mining Magazine, mise a jour Jigsaw](https://www.miningmagazine.com/fleets/news/1261930/major-software-update-jigsaw-fms) ; [blog Hexagon, OP Pro](https://blog.hexagon.com/commanding-mine-fleet-op-pro/).

| Dimension | Constat |
|---|---|
| Modules | [PD] OP Pro LP (gestion de flotte, flux de travail configurables), OP Pro HP (guidage haute precision), OP Fleet Analytics (consolide les donnees de n'importe quel systeme de flotte) |
| Suivi | [PD] historique par engin, operateur ou activite ; cycle de production automatise |
| Architecture | [PD] Jigsaw : traitement distribue a bord (l'engin calcule sa position et son etat), par opposition a un ordinateur central |
| Exceptions | [PD] limites de vitesse et etat des routes affiches (mise a jour 2015) ; superviseurs destinataires des depassements de vitesse |
| Donnees | [PD] OP Fleet Analytics consolide et dedoublonne les donnees embarquees quelle que soit la source |
| Integration | [PD] integration avec l'anticollision MineProtect |
| Reseau | [PD] materiel durci, plusieurs protocoles de communication ; ND sur le fonctionnement hors reseau |

### 3.5 Micromine Pitram

Sources (resultats de recherche, la fiche detaillee n'a pas pu etre lue) : [Mining Magazine, Micromine et MST](https://miningmagazine.com/technology/news/1263281/micromine-mst-increase-pitrams-capabilities) ; [mining.com, Pitram a Oyu Tolgoi](https://www.mining.com/web/micromine-implements-its-fleet-management-and-mine-control-solution-pitram-at-one-of-the-worlds-largest-copper-gold-mines-oyu-tolgoi/) ; [International Mining, Pitram Mobile](https://im-mining.com/tag/pitram-mobile) ; [International Mining, Pitram Connect](https://im-mining.com/tag/pitram-connect) ; [App Store, Pitram Connect](https://apps.apple.com/be/app/pitram-connect/id1222465741).

| Dimension | Constat |
|---|---|
| Perimetre | [PD] enregistre engins, personnel, lieux et matieres ; salle de controle et mobile ; surtout souterrain, aussi surface |
| Saisie | [PD] Pitram Mobile : saisie manuelle sur ecran tactile **ou** automatique par integration aux systemes embarques ; formulaires de prise de poste configurables ; messagerie bidirectionnelle |
| Hors ligne | [PD] Pitram Connect : planificateur de poste avec mise en cache automatique hors ligne |
| Integration | [PD] services REST (PRIS) : une donnee tierce est traitee comme une donnee saisie en salle de controle et disponible immediatement en rapport |
| Matieres | [PD] soldes de stocks en temps reel a partir de la conception, des leves et de la production |
| Controle des donnees | ND (aucune regle de validation de fin de poste trouvee) |

### 3.6 IBM Maximo et Maximo Mobile

Sources : [IBM, nouveautes Maximo Mobile 9.0](https://www.ibm.com/docs/SSLPL8_cd/com.ibm.mam.doc/overview/c_wn_mobile_9.0.html) ; [IBM Community, travail d'equipe en Maximo Mobile, 2026](https://community.ibm.com/community/user/blogs/rajnikumar-jarsaniya/2026/08/14/maximo-mobile-technician-crew-work-execution) ; [IBM Community, emplacements multi-actifs](https://community.ibm.com/community/user/blogs/vishal-brahmbhatt/2026/08/05/multi-asset-locations-in-maximo-mobile) ; [IBM Community, hors ligne Anywhere](https://community.ibm.com/community/user/discussion/anywhere-wt-offline-is-there-any-functionality-that-only-works-online) ; [IBM, maintenance preventive et surveillance d'etat, 2012](https://public.dhe.ibm.com/software/tivoli_support/misc/STE/2012_08_23_STE_Preventive_Maintenance_and_Condition_Monitoring.pdf).

| Dimension | Constat |
|---|---|
| Maintenance | [PD] maintenance preventive declenchee par compteur, par date ou les deux ; toute jauge exige une moyenne d'usage pour la prevision ; la qualite depend des releves saisis (document de 2012, Maximo 7.5) |
| Mobile | [PD] base locale sur l'appareil ; ordres de travail, main-d'oeuvre, matieres, emplacements depuis l'appareil |
| Hors ligne | [PD] actions d'equipe (debut et fin de trajet, debut et fin de travail) hors ligne, synchronisees au retour du reseau ; certaines actions exigent le reseau (creation de defaut ; carte masquee si non prechargee) ; l'approbation est hors du perimetre hors ligne (fil communautaire 2021) ; la 9.0 surveille le stockage hors ligne |

### 3.7 SAP S/4HANA (maintenance) et SAP Service and Asset Manager

Sources : [SAP Learning, points de mesure et compteurs](https://learning.sap.com/courses/managing-technical-objects-in-sap-s-4hana-asset-management/working-with-measuring-points-and-counters) ; [SAP Help, saisie des mesures](https://help.sap.com/saphelp_46c/helpdata/en/5b/ae38a04b8611d182ba0000e829fbfe/content.htm) ; [SAP blog, maintenance conditionnelle S/4HANA Cloud 2202](https://blogs.sap.com/2022/02/15/condition-based-maintenance-in-sap-s-4hana-cloud-2202-maintenance-management/) ; [SAP KBA 3468134](https://userapps.support.sap.com/sap/support/knowledge/en/3468134) ; [SAP Service and Asset Manager, fonctions](https://www.sap.com/products/scm/asset-manager/features.html) ; [SAP Learning, MAIF](https://learning.sap.com/courses/implementing-sap-service-and-asset-manager-jp/explaining-the-mobile-application-integration-framework-maif-).

| Dimension | Constat |
|---|---|
| Referentiel | [PD] chaque point de mesure ou compteur est rattache a une caracteristique qui fixe son unite (kilometre, litre, heures de marche) |
| Saisie | [PD] releves saisis directement, depuis un avis ou un ordre de maintenance, ou en masse a la confirmation d'un ordre |
| Declenchement | [PD] un releve de compteur declenche l'echeance d'un plan de maintenance ; depuis 2202, un document de mesure hors tolerance cree automatiquement un avis |
| Controle | [PD] cas d'un releve inferieur au precedent traite par une note de support (KBA 3468134) |
| Mobile, hors ligne | [PD] acces en ligne et hors ligne aux donnees de travail ; synchronisation initiale puis cycles ; regles de distribution qui limitent les donnees telechargees sur l'appareil |
| Dependance | [PD] exige S/4HANA avec services mobiles |

### 3.8 Logiciels de pont-bascule

Sources : [Avery Weigh-Tronix, ERP Integration Software](https://www.averyweigh-tronix.com/en-in/product/erp-integration-software/) ; [Avery Weigh-Tronix, Weighman 8](https://www.averyweigh-tronix.com/en/product/weighman-8-weighbridge-software/) ; [Access Group, weighbridge](https://www.theaccessgroup.com/en-gb/waste-management/software/weighbridge/) ; [Waybiller](https://waybiller.com/weighbridge-software/).

| Dimension | Constat |
|---|---|
| Ticket | [PD] brut, tare, net captures depuis l'indicateur sans ressaisie ; ticket numerique |
| Identification | [PD] RFID et lecture de plaques (ANPR) declenchent la pesee sans saisie |
| Integration | [PD] flux unidirectionnels ou bidirectionnels vers l'ERP par API, tables de transit, echanges de fichiers ou services web |
| Transposition | [AN] la pesee officielle est faite par CBG : SIGTB n'est pas un logiciel de pont-bascule ; il **recoit** le ticket CBG (import CSV, saisie, piece jointe) et le rapproche. Principes utiles : « aucune ressaisie quand un fichier source existe », « ticket non modifiable, correction tracee » |

### 3.9 TMS : rapprochement de facture transporteur (Oracle OTM, Dynamics 365)

Sources : [Oracle OTM, regle de rapprochement](https://docs.oracle.com/en/cloud/saas/transportation/24a/otmol/settlement/match_rule_manager/match_rule.htm) ; [Oracle OTM, reglement de facture](https://docs.oracle.com/en/cloud/saas/transportation/25c/otmol/configuration/invoice_settlement.htm) ; [Microsoft Learn, rapprochement du fret, Dynamics 365](https://learn.microsoft.com/en-us/dynamics365/supply-chain/transportation/reconcile-freight-transportation-management) (page mise a jour le 2026-11-19).

| Dimension | Constat |
|---|---|
| Deux modes | [PD] OTM : « match and pay » (facture du transporteur rapprochee de l'expedition) ou paiement automatique (facture generee depuis l'expedition) |
| Regles | [PD] OTM : regles de rapprochement par numeros de reference ; Dynamics : criteres obligatoires et facultatifs par type de facture |
| Tolerances | [PD] Dynamics : « audit master » avec tolerances minimale et maximale ; hors tolerance, pas de rapprochement automatique |
| Ecarts | [PD] Dynamics : chaque ecart recoit un code motif ; la facture est soumise a approbation une fois tout l'ecart justifie ; les factures non rapprochees automatiquement sont traitees manuellement avant paiement |
| Transposition | [AN] modele direct pour le controle de la facture Neemba (D-032, D-033) et pour la pre-facture CBG : estimation interne (heures pointees, km eligibles, tonnes des tickets) contre facture, tolerance parametree par contrat, motif obligatoire par ecart, approbation par un autre role |

### 3.10 BI : Power BI

Sources : [Microsoft Learn, actualisation incrementielle](https://learn.microsoft.com/power-bi/connect-data/incremental-refresh-overview) ; [Microsoft Learn, securite au niveau des lignes](https://learn.microsoft.com/power-bi/create-reports/desktop-rls) ; [Microsoft Learn, RLS dans le service](https://learn.microsoft.com/lb-lu/fabric/security/service-admin-row-level-security).

| Dimension | Constat |
|---|---|
| Securite | [PD] roles a filtres DAX ; securite dynamique par `username()` ou `userprincipalname()` |
| Volumetrie | [PD] actualisation incrementielle definie dans Desktop et appliquee par le service ; disponible en Pro, Premium par utilisateur, Premium, Embedded |
| Transposition | [AN] la RLS de SIGTB est dans PostgreSQL ; un outil de BI externe qui lit avec un compte de service la contourne et oblige a redefinir la securite. Donc : pas d'outil BI externe avant J3 ; si necessaire plus tard, lecture de vues agregees dediees, sans donnees personnelles, perimetre site reproduit et documente |

### 3.11 Collecte terrain hors ligne : Fulcrum

Sources : [Fulcrum, plateforme](https://fulcrumapp.com/platform/) ; [Fulcrum, collecte hors ligne](https://fulcrumapp.com/blog/accurate-offline-data-collection) ; [Fulcrum, fiche « Offline GIS »](https://www.fulcrumapp.com/resources/data-sheet/offline-gis-built-for-the-field/) ; [G2, avis Fulcrum](https://www.g2.com/products/fulcrum/reviews).

| Dimension | Constat |
|---|---|
| Hors ligne | [PD] saisie et stockage sans reseau puis synchronisation ; fonds de carte telecharges avant le depart (dont tuiles personnalisees) |
| Position | [PD] position de chaque fiche capturee par le GPS de l'appareil ou un GPS externe appaire, modifiable manuellement |
| Validation | [PD] regles de validation executees pendant la saisie |
| Limite | [PD] avis d'utilisateurs : formulaires et rapports complexes limites |
| Transposition | [AN] SIGTB a deja la porte unique `synchroniser_saisies_mobile` et l'application Android (Room, WorkManager) : retenir la validation a la saisie, le prechargement explicite des fonds de carte, et l'**etiquetage de la position saisie manuellement** (distincte d'une position GPS) |

## 4. Principes retenus, avec source et transposition

Toutes les sources : consultees le 2026-11-22.

| # | Principe observe | Statut | Source | Transposition SIGTB [AN] |
|---|---|---|---|---|
| P1 | L'operateur voit sur son terminal la meme affectation que celle decidee par le repartiteur | PD | [Wenco](https://wencomine.com/digital-brochures/wencomine-fleet-management-system) | La decision `decider_affectation` est poussee vers la tablette du camion (configuration de l'appareil) ; le chauffeur ne recoit jamais une recommandation non decidee |
| P2 | Les activites non productives (changement de poste, pause, ravitaillement) sont des etats geres | PD | [CMJ](https://canadianminingjournal.com/news/fleet-management-activity-dispatch-from-wenco-controls-tie-downs-automatically) | Pause, ravitaillement CBG, attente au chargement, attente a la pesee : etats de rotation horodates (`declarer_pause` existe) ; le temps de cycle se decompose |
| P3 | Signaler la matiere envoyee au mauvais endroit (misroute) | PD | [Cat Fleet](https://www.cat.com/en_US/products/new/technology/fleet/fleet/105120.html), [WesTrac](https://westrac.com.au/technology/minestar/minestar-fleet) | Ecart signale si le dechargement observe (zone GPS ou ticket CBG) ne correspond pas a la destination affectee ; jamais corrige automatiquement |
| P4 | Rejouer un poste en detail pour une enquete de production ou d'incident | PD | [Cat Edge](https://www.cat.com/en_US/products/new/technology/edge/edge/114700.html) | Relecture d'un poste sur une frise : trajets, evenements, decisions de dispatch, fiches ; base existante `trajet_positions`, `v_evenements_geographiques`, `decisions_dispatch` |
| P5 | Stocker puis transmettre en cas de coupure | PD | [Toromont](https://toromontcat.com/docs/default-source/mining/minestar-edge_cm20220204-256db-beedb.pdf) | Deja retenu (Room, accuse par position, `derniere_sequence_acceptee`) ; a conserver |
| P6 | Collecter les heures compteur de tous les engins, quelle que soit la marque | PD | [WesTrac Edge](https://westrac.com.au/technology/minestar/minestar-fleet/minestar-edge) | Releve d'heures compteur des 3 engins par fiche aujourd'hui ; source telematique facultative demain (document 30) ; une seule table de releves, source etiquetee |
| P7 | L'affectation dynamique reagit a l'indisponibilite d'un point | PD | [Wenco](https://wencomine.com/digital-brochures/wencomine-fleet-management-system), [Komatsu](https://www.komatsu.com/en-us/technology/smart-mining/loading-and-haulage/dispatch) | Une immobilisation de chargeuse (D-022) declenche une nouvelle recommandation proposee au dispatcher (niveau 3 du moteur, sur declencheur) |
| P8 | Le resultat depend de la configuration et de l'usage par les repartiteurs | PD | [Mining Weekly](https://www.miningweekly.com/print-version/modular-minings-dispatch-fleet-management-system-optimises-further-down-the-value-chain-at-large-s-african-coal-mine-2021-09-17) | Poids du moteur « a confirmer » ; mesurer le taux d'acceptation des recommandations et les motifs de derogation avant tout reglage |
| P9 | Referentiel des routes tenu a jour | PD | [Komatsu](https://www.komatsu.com/en-us/technology/smart-mining/loading-and-haulage/dispatch) | Troncons de piste dans `infrastructures_site` avec statut motive et historise ; etat de piste saisi par l'exploitation, pas detecte |
| P10 | Fin de poste geree (Parkup) | PD | [Komatsu](https://www.komatsu.com/en-us/technology/smart-mining/loading-and-haulage/dispatch) | Cloture de poste guidee : rotations en cours, releves de fin, carburant, passation ; aucune rotation laissee ouverte sans motif |
| P11 | Consolider et dedoublonner les donnees quelle que soit la source | PD | [Hexagon Fleet Analytics](https://hexagon.com/products/hxgn-mineoperate-op-fleet-analytics) | Une table par fait (positions, releves, tickets) avec `source` et cle d'idempotence ; jamais une table par fournisseur (correction engagee par D-156 sur `iot_gps_readings`) |
| P12 | Historique par engin, operateur ou activite | PD | [DirectIndustry OP Pro LP](https://directindustry.com/prod/hexagon-ppm/product-123785-2643730.html) | Fiche camion, chauffeur, engin : memes indicateurs filtres par axe |
| P13 | Saisie manuelle ou automatique, meme modele de donnees | PD | [International Mining](https://im-mining.com/tag/pitram-mobile) | Une rotation saisie sur fiche papier puis scannee, sur tablette, ou indicee par GPS aboutit au meme enregistrement avec sa source ; le mode manuel reste possible (D-150) |
| P14 | Formulaire de prise de poste configurable | PD | [International Mining](https://im-mining.com/tag/pitram-mobile) | Controle de prise de poste (etat du camion, pneus, niveaux) par fiche configurable ; anomalie bloquante = demande d'intervention Neemba |
| P15 | Donnee tierce traitee comme une saisie interne, disponible aussitot | PD | [International Mining](https://im-mining.com/tag/pitram-connect) | Import du releve CBG (CSV) par fonction serveur, meme validation et meme journal qu'une saisie |
| P16 | Maintenance declenchee par compteur, date ou les deux | PD | [IBM 2012](https://public.dhe.ibm.com/software/tivoli_support/misc/STE/2012_08_23_STE_Preventive_Maintenance_and_Condition_Monitoring.pdf) | Echeances d'entretien Neemba suivies (lecture, alerte) sur heures et km releves ; SIGTB ne planifie pas la maintenance du loueur, il la verifie |
| P17 | Un compteur a une unite fixee ; un releve inferieur au precedent est traite | PD | [SAP Learning](https://learning.sap.com/courses/managing-technical-objects-in-sap-s-4hana-asset-management/working-with-measuring-points-and-counters), [SAP KBA](https://userapps.support.sap.com/sap/support/knowledge/en/3468134) | Releves km et horametres : unite par compteur, regression mise a arbitrer, remplacement de compteur trace (nouvelle base) |
| P18 | Releve hors tolerance cree un avis | PD | [SAP blog 2202](https://blogs.sap.com/2022/02/15/condition-based-maintenance-in-sap-s-4hana-cloud-2202-maintenance-management/) | Seuils parametres (consommation, ecart km GPS contre compteur) creent une alerte du registre D-068, jamais une correction |
| P19 | Hors ligne : liste explicite de ce qui fonctionne ; l'approbation reste en ligne | PD | [IBM Community](https://community.ibm.com/community/user/blogs/rajnikumar-jarsaniya/2026/08/14/maximo-mobile-technician-crew-work-execution), [IBM multi-actifs](https://community.ibm.com/community/user/blogs/vishal-brahmbhatt/2026/08/05/multi-asset-locations-in-maximo-mobile) | Deja conforme (`sync_operations_autorisees`, validation par une autre personne en ligne) ; a afficher a l'utilisateur dans l'application |
| P20 | Regles de distribution : seules les donnees utiles sont sur l'appareil | PD | [SAP MAIF](https://learning.sap.com/courses/implementing-sap-service-and-asset-manager-jp/explaining-the-mobile-application-integration-framework-maif-) | La tablette ne recoit que son camion, son poste, ses chauffeurs affectes (deja le cas pour la configuration) |
| P21 | Ticket de pesee capture sans ressaisie, vehicule identifie automatiquement | PD | [Weighman 8](https://www.averyweigh-tronix.com/en/product/weighman-8-weighbridge-software/), [Access Group](https://www.theaccessgroup.com/en-gb/waste-management/software/weighbridge/) | Ticket CBG importe, jamais ressaisi quand le fichier existe ; immatriculation rapprochee automatiquement du camion |
| P22 | Rapprochement facture : criteres obligatoires, tolerance, motif par ecart, approbation | PD | [Microsoft Learn](https://learn.microsoft.com/en-us/dynamics365/supply-chain/transportation/reconcile-freight-transportation-management), [Oracle OTM](https://docs.oracle.com/en/cloud/saas/transportation/24a/otmol/settlement/match_rule_manager/match_rule.htm) | Controle de la facture Neemba et pre-facture CBG : tolerance parametree par contrat, motif obligatoire, approbation par un autre role |
| P23 | Securite des lignes reprise dans la BI | PD | [Microsoft Learn RLS](https://learn.microsoft.com/power-bi/create-reports/desktop-rls) | Rapports dans SIGTB sous la RLS ; export vers un outil tiers seulement par vues agregees |
| P24 | Fonds de carte telecharges avant le depart, position manuelle possible | PD | [Fulcrum](https://www.fulcrumapp.com/resources/data-sheet/offline-gis-built-for-the-field/) | Paquet de tuiles du site embarque dans l'application (document 29) ; position manuelle etiquetee, jamais melee au GPS |
| P25 | Des tablettes a bas cout peuvent fournir une capacite de mesure comparable au materiel embarque dedie | PD (extrait seul) | [SME, onemine](https://onemine.org/documents/rethinking-fleet-and-personnel-management-in-the-era-of-iot-big-data-gamification-and-low-cost-tablet-technology) | Conforte la voie D-190 (GPS de la tablette) ; article non lu en entier (403) |

## 5. Matrice de benchmark

| Solution | Domaine | Fonction observee | Processus | Valeur | Limite | Pertinence KOGON | Adaptation SIGTB |
|---|---|---|---|---|---|---|---|
| Cat MineStar Fleet | Gestion de flotte | Affectation automatique, misroute, cycle et charge utile | Chargement, roulage, dechargement | Production mesuree en continu | Licence et materiel embarque, cible grandes mines | Moyenne (principes) | P3, P10 |
| Cat MineStar Edge | Enregistrement de production | Rejeu de poste, heures compteur multimarques, stockage puis envoi | Preuve de production | Enquete et justification | Abonnement en nuage, prix non public | Elevee (principes) | P4, P5, P6 |
| Cat Command | Autonomie | Camions autonomes | Roulage | Securite | Camions de 190 t et plus | Nulle | Aucune |
| Wenco | Gestion de flotte | Glisser-deposer, Activity Dispatch, alertes OEM | Dispatch, activites non productives | Temps non productif visible | Prix non public ; ND sur la validation | Elevee (principes) | P1, P2, P7 |
| Komatsu DISPATCH | Optimisation | Affectation dynamique, meilleur chemin, Parkup, Roadways | Dispatch, routes | Reduction des files | Depend de la configuration ; materiel | Moyenne | P8, P9, P10 |
| Hexagon OP Pro | Gestion de flotte | Flux configurables, analytique multisource | Cycle, analyse | Donnees consolidees | Materiel durci, grands comptes | Moyenne | P11, P12 |
| Micromine Pitram | Controle de mine | Saisie manuelle ou automatique, prise de poste, REST | Poste, saisie terrain | Continuite manuel et automatique | Oriente souterrain ; ND sur la validation | Elevee | P13, P14, P15 |
| IBM Maximo / Mobile | GMAO | PM par compteur, hors ligne explicite | Maintenance | Rigueur des compteurs | Lourdeur, cout ; maintenance faite par Neemba | Moyenne | P16, P19 |
| SAP S/4 PM / SSAM | GMAO, ERP | Points de mesure, avis sur seuil, regles de distribution | Maintenance, mobile | Unite par compteur | Exige S/4HANA | Moyenne | P17, P18, P20 |
| Ponts-bascules | Pesee | Ticket automatique, ANPR, API ERP | Pesee | Zero ressaisie | Pesee faite par CBG | Elevee pour l'import | P21 |
| Oracle OTM / D365 | TMS | Match and pay, tolerances, motifs d'ecart | Facture transporteur | Facture justifiee ligne a ligne | ERP complet requis | Elevee (Neemba, CBG) | P22 |
| Power BI | BI | RLS DAX, actualisation incrementielle | Rapports | Diffusion | Double securite ; licence | Faible avant J3 | P23 |
| Fulcrum | Collecte terrain | Hors ligne, cartes prechargees, validation a la saisie | Saisie terrain | Simplicite | Formulaires complexes limites | Moyenne | P24 |

## 6. Cout, dependance et faisabilite pour une PME

| Option | Cout | Dependance | Faisabilite pour une dizaine de camions et 3 engins [AN] |
|---|---|---|---|
| Systeme de flotte minier complet (MineStar Fleet, Wenco, DISPATCH, OP Pro, Pitram) | Aucun prix public ; materiel embarque, reseau, integration, abonnement | Editeur et integrateur ; donnees au format de l'editeur | Faible : dimensionne pour des mines a flotte importante ; ne traite ni la facturation CBG ni le controle Neemba |
| Offres « petits sites » (Edge, Wencolite) | Abonnement non public | Constructeur | A n'etudier que si la preuve par tablette, tickets CBG et releves ne suffit plus ; ne remplace pas le rapprochement |
| GMAO (Maximo, SAP PM) | Licence, hebergement, projet | Editeur ; S/4HANA pour SSAM | Inadaptee : la maintenance est contractuellement a Neemba ; SIGTB n'a qu'a suivre et verifier |
| TMS ou ERP (OTM, D365) | Licence et projet | Editeur | Inadaptee pour le transport interne ; principes de rapprochement repris |
| BI externe (Power BI) | Licence par utilisateur | Microsoft ; securite a maintenir en double | A differer apres J3 |
| SIGTB (existant) et tablettes Android | Tablettes, forfaits donnees, temps de developpement | Aucune licence ; pile Supabase auto-hebergee | Elevee : la plupart des principes utiles sont des regles de donnees et d'ecrans, pas du materiel |

Conclusion [AN] : la valeur des logiciels de reference pour KOGON est dans leurs **principes** (etats de cycle, exceptions, preuve, rapprochement, compteurs), pas dans leur achat. Le besoin propre de KOGON est la **justification financiere** (facture CBG, controle des factures Neemba) que les systemes de flotte miniers consultes ne decrivent pas, et que SIGTB couvre deja en grande partie (rapprochement, facture signee, controle Neemba).

```mermaid
flowchart LR
  subgraph FMS["Logiciels de flotte miniers (principes)"]
    A[Affectation visible a bord] --> B[Etats de cycle et activites non productives]
    B --> C[Exceptions : misroute, attente, arret]
    C --> D[Rejeu et preuve de production]
  end
  subgraph FIN["TMS et GMAO (principes)"]
    E[Compteurs a unite fixe] --> F[Seuils et alertes]
    G[Rapprochement, tolerance] --> H[Motif d'ecart et approbation]
  end
  subgraph SIGTB["SIGTB cible"]
    S1[Planning, poste, dispatch] --> S2[Rotation et releves]
    S2 --> S3[Ticket CBG importe]
    S3 --> S4[Rapprochement, facture CBG]
    S2 --> S5[Controle facture Neemba]
  end
  A -.-> S1
  B -.-> S2
  C -.-> S2
  D -.-> S4
  E -.-> S2
  F -.-> S5
  H -.-> S4
  H -.-> S5
```

## 7. Les 20 meilleures pratiques transposables, classees

Classement [AN] : contribution au jalon J1 puis J2, cout faible, absence de materiel.

| Rang | Pratique | Principe et source | Jalon | Cout |
|---|---|---|---|---|
| 1 | Rapprochement avec criteres obligatoires, tolerance parametree, motif obligatoire par ecart, approbation par un autre role | P22, [Microsoft Learn](https://learn.microsoft.com/en-us/dynamics365/supply-chain/transportation/reconcile-freight-transportation-management) | J1, J2 | Faible |
| 2 | Ticket de pesee importe, jamais ressaisi quand un fichier existe ; camion identifie par l'immatriculation | P21, P15 | J1 | Faible |
| 3 | Saisie manuelle et automatique dans le meme modele, source etiquetee | P13, [International Mining](https://im-mining.com/tag/pitram-mobile) | J1 | Faible |
| 4 | Compteurs (km, heures) a unite fixe, regression mise a arbitrer, remplacement de compteur trace | P17, [SAP Learning](https://learning.sap.com/courses/managing-technical-objects-in-sap-s-4hana-asset-management/working-with-measuring-points-and-counters) | J1, J2 | Faible |
| 5 | Activites non productives en etats horodates (pause, attente chargement, attente pesee, ravitaillement) | P2, [CMJ](https://canadianminingjournal.com/news/fleet-management-activity-dispatch-from-wenco-controls-tie-downs-automatically) | J1, J3 | Faible |
| 6 | Affectation decidee visible telle quelle sur la tablette du chauffeur | P1, [Wenco](https://wencomine.com/digital-brochures/wencomine-fleet-management-system) | J1 | Moyen |
| 7 | Stocker puis transmettre, accuse par element | P5, [Toromont](https://toromontcat.com/docs/default-source/mining/minestar-edge_cm20220204-256db-beedb.pdf) | J1 | Fait |
| 8 | Une table par fait, dedoublonnee, quelle que soit la source | P11, [Hexagon](https://hexagon.com/products/hxgn-mineoperate-op-fleet-analytics) | J1 | Faible |
| 9 | Fin de poste guidee, aucune rotation laissee ouverte sans motif | P10, [Komatsu](https://www.komatsu.com/en-us/technology/smart-mining/loading-and-haulage/dispatch) | J1 | Faible |
| 10 | Ecart de destination signale (misroute), jamais corrige automatiquement | P3, [Cat Fleet](https://www.cat.com/en_US/products/new/technology/fleet/fleet/105120.html) | J1 | Faible |
| 11 | Rejeu d'un poste sur une frise (positions, evenements, decisions, fiches) | P4, [Cat Edge](https://www.cat.com/en_US/products/new/technology/edge/edge/114700.html) | J3 | Moyen |
| 12 | Controle de prise de poste configurable, anomalie bloquante vers Neemba | P14, [International Mining](https://im-mining.com/tag/pitram-mobile) | J2 | Faible |
| 13 | Liste explicite de ce qui fonctionne hors ligne, approbation en ligne | P19, [IBM Community](https://community.ibm.com/community/user/blogs/rajnikumar-jarsaniya/2026/08/14/maximo-mobile-technician-crew-work-execution) | J1 | Fait (a afficher) |
| 14 | Donnees de l'appareil limitees a son camion et son poste | P20, [SAP MAIF](https://learning.sap.com/courses/implementing-sap-service-and-asset-manager-jp/explaining-the-mobile-application-integration-framework-maif-) | J1 | Fait |
| 15 | Seuil depasse cree une alerte, jamais une correction | P18, [SAP blog](https://blogs.sap.com/2022/02/15/condition-based-maintenance-in-sap-s-4hana-cloud-2202-maintenance-management/) | J2, J3 | Faible |
| 16 | Suivi des echeances d'entretien du loueur par compteur et date | P16, [IBM](https://public.dhe.ibm.com/software/tivoli_support/misc/STE/2012_08_23_STE_Preventive_Maintenance_and_Condition_Monitoring.pdf) | J2 | Faible |
| 17 | Referentiel des pistes et troncons a statut historise | P9, [Komatsu](https://www.komatsu.com/en-us/technology/smart-mining/loading-and-haulage/dispatch) | J1 (minimal) | Faible |
| 18 | Historique et indicateurs par camion, chauffeur, engin | P12 | J3 | Faible |
| 19 | Mesurer l'acceptation des recommandations avant de regler un moteur | P8, [Mining Weekly](https://www.miningweekly.com/print-version/modular-minings-dispatch-fleet-management-system-optimises-further-down-the-value-chain-at-large-s-african-coal-mine-2021-09-17) | J3 | Faible |
| 20 | Fonds de carte du site embarques, position manuelle etiquetee | P24, [Fulcrum](https://www.fulcrumapp.com/resources/data-sheet/offline-gis-built-for-the-field/) | J1 | Faible |

Pratiques ecartees [AN] : autonomie (Command), optimisation continue des itineraires et du melange (DISPATCH Blending), guidage haute precision (OP Pro HP), detection automatique de l'etat des routes (Roadways) : hors echelle, ou soumises aux declencheurs du bloc 1 section 9.
