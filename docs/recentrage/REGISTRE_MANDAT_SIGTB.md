# Registre d’exécution du mandat SIGTB 2.0

Ce registre suit le mandat général de Kogon Mining SARL. Les références existantes restent le plan maître et le plan de continuité. « À qualifier » indique qu'une fonctionnalité existe ou est documentée et que sa preuve de conformité reste à établir.

| ID | Chantier et priorité | État et preuve | Dépendance ou blocage | Responsable technique | Critère d’acceptation et prochaine action |
| --- | --- | --- | --- | --- | --- |
| A | Socle et intégrité · P0 | En cours de test. 259 assertions locales sur profils, droits, périmètres site/finance et isolation organisation (01, 08, 20, 22, 23, 29, 58, 99, 230, 231). Trois vérifications FKM supplémentaires sur la compatibilité, l’accès aux reçus et l’API anonyme | Accès à la recette et restauration à vérifier | Socle | Vérifier les routes sur la recette et rejouer une restauration isolée |
| B | Mon travail et validations · P1 | En cours de test. 62 assertions locales réussies sur validations, notifications, séparation et délégation (39, 59, 112) | Matrice des droits et circuits métier | Workflow | Vérifier les décisions, rejets et compléments depuis l’interface pour chaque rôle |
| C | Planification et postes · P2 | Parcours existants, conformité à la maquette ouverte | Sites, postes, shifts et objectifs | Exploitation | Vérifier ouverture, affectations, passation, clôture et rapport du même shift |
| D | Dispatch · P1 | Affectations et contrôles existants, propositions à qualifier | Parc, habilitations HSE et objectifs | Exploitation | Vérifier la recommandation expliquée et la décision autorisée |
| E | Voyages, rotations et files · P2 | Cycle existant, couverture des événements à qualifier | Horodatages terrain et rapprochement | Exploitation | Reconstituer un voyage et calculer les temps avec couverture explicite |
| F | Flotte et GPS · P1 | Passerelle documentée, flux fournisseur à confirmer | Accès fournisseur et IMEI associés aux camions | Flotte et SIG | Vérifier une position réelle attribuée au bon camion puis l’historique et les zones |
| G | Kilométrage · P1 | En cours de test. FKM testé localement : Chromium avec API simulée, 18 assertions PostgreSQL | Recette intégrée en attente : connexion SSH à l’hôte configuré expirée avant authentification. Une version compatible et le contexte voyage doivent être chargés avant la coupure | Flotte et Forms Engine | Confirmer la version servie et les migrations de recette, puis rejouer Chromium avec API réelle et vérifier le relevé unique dans la vue Web |
| H | Fiches terrain et Android · P1/P3 | Constructeur et versions présents, pilote FKM en ligne sur branche de travail | Appareil physique reporté, accès Kobo à qualifier | Forms Engine | Compléter les raccordements, les preuves, la compatibilité des versions et la reprise hors connexion |
| I | Carburant · P1 | Réception et distribution couvertes localement par les suites 252 et 71 | Documents CBG et volumes constatés | Carburant | Vérifier l’enchaînement réception, validation, distribution, inventaire et rapprochement facture |
| J | Pneus · P2 | Registre et cycle présents, suites 35 et 72 rejouées | Activité et coûts exploitables | Flotte | Vérifier le cycle complet du QR jusqu’au coût et à la réforme |
| K | Maintenance · P2 | FIMM et arrêt présents, suite 12 rejouée | Circuits Neemba et imputations | Maintenance | Vérifier l’arrêt, la remise en service et l’impact Dispatch |
| L | HSE · P1 | HSEC 1/2 testés côté serveur, autres parcours à qualifier | Gabarits et habilitations HSE | HSE | Vérifier les blocages de départ, preuves et clôtures |
| M | Coûts · P2 | Sources et écrans existants, rapprochement des coûts à qualifier | Activité validée et clauses Neemba | Finance | Prouver l’absence de double comptabilisation et expliquer chaque ratio |
| N | Facturation et recouvrement · P1 | Circuit existant, recette intégrée à refaire | Tonnage retenu et contrats valides | Finance | Vérifier la clôture, la signature DG, l’émission et l’encaissement |
| O | Pilotage et rapports · P5 | Écrans présents, correspondance indicateur-source à vérifier | Données métier qualifiées | Pilotage | Vérifier calculs, exports et programmation avec données autorisées |
| P | Jumeau numérique · P4 | Cartographie et sources partielles à qualifier | Flux GPS, zones et événements fiables | SIG | Animer une situation réelle et isoler les simulations explicables |

Références : [plan maître](../SIGTB_MASTER_EXECUTION_PLAN.md), [plan de continuité](PLAN_DE_CONTINUITE.md) et [preuves Forms Engine](FORMS_ENGINE_LOT_A.md).
