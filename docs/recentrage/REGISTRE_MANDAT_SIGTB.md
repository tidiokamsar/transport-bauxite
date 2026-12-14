# Registre d’exécution du mandat SIGTB 2.0

Ce registre suit le mandat général de Kogon Mining SARL. Les références existantes restent le plan maître et le plan de continuité. « À qualifier » indique qu'une fonctionnalité existe ou est documentée et que sa preuve de conformité reste à établir.

| ID | Chantier et priorité | État et preuve | Dépendance ou blocage | Responsable technique | Critère d’acceptation et prochaine action |
| --- | --- | --- | --- | --- | --- |
| A | Socle et intégrité · P0 | En cours de test. 259 assertions locales sur profils, droits, périmètres et isolation. Restauration locale et rejeu d’un reçu FKM confirmés | Accès à la recette indisponible lors du contrôle | Socle | Vérifier les routes et politiques avec les comptes de recette, puis qualifier la restauration de leurs pièces |
| B | Mon travail et validations · P1 | En cours de test. 62 assertions serveur locales (39, 59, 112) et deux parcours Chromium avec API simulée : compteurs, notification lue, cible, rôle attendu et ancienneté | Matrice des droits et circuits métier | Workflow | Vérifier les décisions, rejets et compléments depuis l’interface pour chaque rôle |
| C | Planification et postes · P2 | Parcours existants, conformité à la maquette ouverte | Sites, postes, shifts et objectifs | Exploitation | Vérifier ouverture, affectations, passation, clôture et rapport du même shift |
| D | Dispatch · P1 | En cours de test. Trois parcours Chromium avec API simulée réussis : supervision, clôture motivée, conflit de version et fraîcheur GPS | Parc, habilitations HSE et objectifs | Exploitation | Vérifier la recommandation expliquée et la décision autorisée |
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

## Point de reprise — 13 décembre 2026

### Facturation et recouvrement

Le test 343 suit le même voyage jusqu’à son encaissement intégral (`ba92074`). Les 21 assertions PostgreSQL passent dans une transaction annulée. Le tarif est celui de la date du voyage. La préparation et la signature sont distinctes. Les versements de 75 et 125 soldent une créance de 200 et un dépassement du solde est refusé.

Les suites serveur 18 et 216 ont passé 31 assertions sur le recouvrement et les avoirs. Deux parcours Chromium avec API simulée ont passé sur la relance et l’encaissement. La transmission réelle au client et la validation intégrée en recette restent à vérifier.

### Vague d’exécution parallèle

Six agents ont été mobilisés pour l’intégrité FKM, les validations, la planification, le Dispatch et le carburant. Les changements intégrés restent en développement.

- **A/G/H — FKM** : une correction admissible reçoit une clé métier distincte et conserve son lien vers l’envoi initial (`c054f1f`). Suite de file locale : 16 tests réussis. Suite serveur 337 : 21 assertions réussies. Validation intégrée de recette toujours en attente.
- **B — Validations** : recherche et filtre d’ancienneté sur la file autorisée par le serveur (`4ba1b59`). Trois parcours Chromium avec API simulée réussis.
- **C/D/I — Planification, Dispatch, carburant** : heures de Conakry, exclusion des mesures de cycle hors périmètre ou invalides et présentation des coûts et tonnages incomplets (`926bc4b`). Les suites ciblées ont passé. Développé, à qualifier en recette.
- **D/E/N — Chaîne métier** : 251 assertions serveur locales réussies (15, 49, 65, 86, 92, 329). La suite 343 ajoute 9 assertions réussies sur le même voyage, préparé et affecté par le Dispatch, livré par la fiche, rapproché avec le ticket CBG puis rattaché à la réconciliation clôturée. Six parcours Chromium de réconciliation et facturation passent avec API simulée. La preuve continue jusqu’à la facture et au recouvrement reste ouverte.
- **Intégration Web** : 52 tests unitaires ciblés et contrôle TypeScript réussis. Le test Chromium Dispatch supplémentaire vérifie le cycle estimé avec des mesures hors périmètre et incohérentes.

Les quatre commits FKM (`8205234`, `07f1748`, `297e48a`, `862ffa5`) sont présents. Le point de contrôle `6b97c8f` ne change que le registre et le test 337. Les 18 assertions ont été rejouées sur une base locale restaurée.

La recette documentée exige `SIGTB_RECETTE_URL`, absente de la session. Le contrôle SSH avec vérification stricte de l’hôte échoue avant authentification. Aucun résultat Chromium avec API simulée ne valide cette recette.

La restauration utilise un dump complet d’une base locale et une cible neuve sans réseau. Un essai de restauration sur cible déjà peuplée a échoué avec `out of shared memory`, transaction annulée. Sur la cible neuve, le dump contenant un reçu FKM version 2 a été restauré sans erreur. Le rejeu a renvoyé `deja_recu`, avec un seul reçu et un seul relevé dans `v_releves_compteur`.

## Qualification locale du 14 décembre 2026

| Chantier | Vérification observée | Qualification restante |
|---|---|---|
| B · Validations | Chromium avec API simulée distingue les listes vides des lectures en erreur. Parcours de notification et traitement vérifié. | Parcours avec API de recette et profils réels. |
| G/H · Terrain | La reprise conserve les files illisibles ou mixtes. Les 30 tests ciblés passent. | Tablette et chaîne distante. |
| I/M · Carburant et coûts | Test PostgreSQL 348, 10 assertions. Validation et rejeu d’une fiche, débit unique de 300 litres, coût de 3 000 GNF TTC. Réception initiale injectée. | Chaîne depuis la réception effective. |
| K/D · Immobilisations et Dispatch | 122 assertions PostgreSQL dans les suites 12, 65 et 86. L’arrêt exclut le camion des affectations et des recommandations. | Recette fonctionnelle. |
| N · Factures et paiements | Suites locales 343 et 344 rejouées indépendamment, 21 et 15 assertions. Suite 346, 9 assertions. Suite 349, 9 assertions. Sur une copie isolée, deux sessions rejouant la même clé obtiennent un seul versement. Deux versements distincts dépassant ensemble le disponible conduisent à un seul succès. | Rapprochement bancaire et contrôle de bout en bout des justificatifs. La clé de paiement du navigateur survit au rechargement du même onglet. |
| N · Transmission client | Suite SQL 347, 13 assertions. Préparation et mise en attente accessibles sur la facture émise. PDF lié à son empreinte, historique et états distincts. Worker SMTP désactivé par défaut, 19 tests locaux. Le destinataire doit être autorisé pour la facture. | Qualification intégrée sur services réels, configuration du canal, preuves de remise et d’accusé de réception. Aucun envoi client. |
| N · Recouvrement et impression | Chromium vérifie la somme sur 1 001 créances, le masquage du total si la deuxième page échoue, la reprise de paiement et le blocage d’impression d’une facture émise sans lignes visibles. | Les API Chromium sont simulées. |

Première exécution Chromium ciblée : 17 réussites sur 20. Les trois échecs portaient sur les assertions de test (libellé ambigu et requêtes supplémentaires du tableau de bord). Les trois parcours corrigés ont réussi au rejeu. TypeScript a réussi sur les écrans financiers. Les changements restent locaux.

## Sauvegarde GitHub vérifiée le 14 décembre 2026

Remote origin vérifié sur https://github.com/tidiokamsar/transport-bauxite.git. Branche codex/forms-engine publiée sans force, SHA distant observé par git ls-remote égal au HEAD local 78bb651eaed415d2f8b5f76bf5fc162c8d8c430f. Les commits 82fb8c0, 77482ab, 1cb9800, 47129b2 et les quatre commits du pilote FKM sont ancêtres de cette version publiée. Le suivi local pointe désormais vers origin/codex/forms-engine.

La branche main distante d42ed11f95968a116ece1c4927394cbe69e6bca7 contient cinq commits supplémentaires depuis la base commune. Leur intégration reste à qualifier. La branche de développement conserve ses 45 commits spécifiques. Les changements Android, pilotage, exports et un test Chromium en cours sont sauvegardés localement avec le patch et les fichiers nouveaux dans .codex/sigtb-backup-20261214. Le bundle history.bundle conserve toutes les références locales et distantes récupérées. Aucun conflit Git non résolu détecté. Ces modifications en cours restent à qualifier avant publication.

Chaque lot validé doit être commité puis poussé sur la branche de développement et son SHA distant vérifié. La publication de cette branche constitue une sauvegarde de développement. La mise en production exige sa qualification distincte.
