# Forms Engine — audit initial

Référence du dépôt : `d4e20fe`. Les états ci-dessous décrivent les raccordements repérés dans le code. La qualification sur appareil et la vérification des versions actives en production constituent des preuves distinctes.

| Fiche | Circuit et responsable | Registre métier | Reste à vérifier |
| --- | --- | --- | --- |
| HSEC 1 | Prise de poste par un agent HSE | Prises de poste HSE. Le Dispatch reçoit l'aptitude | Preuves hors connexion. Résoudre l'écart entre le parcours conducteur demandé et D-264 |
| HSEC 2 | Inspection par famille d'engin. Contrôle HSE | Inspections et disponibilité de l'engin | Photos hors connexion, défaut bloquant et remise en service |
| Pointage de chargement | Pointeur, dans les étapes de la fiche FR | Voyage et événements de rotation | Ordonnancement, rattachement au shift et reprise réseau |
| Pesée CBG | Pointeur, relevé FCBG et ticket | Relevé KOGON, ticket CBG et réconciliation | Unicité par passage avec deux saisies indépendantes. Photo, tare figée et historique |
| HSEC 3 | Déclaration agent et suivi HSE | Événements et incidents existants | Circuit R8 complet, rapport détaillé, analyse et clôture |
| HSEC 4 et 5 | HSE | Journal de fin de quart et formations ou audits | Parcours à qualifier. Gabarits client à confirmer |
| FIMM | Déclaration terrain, validation par une autre personne | Immobilisations | Effet unique, preuves et remise en service par FRET |
| FC | Agent de distribution et validateur | Distribution et mouvements carburant | Rejeu complet via la file mobile après interruption. Garder distincte la réception d'une livraison en cuve |
| Réception CBG | Agent carburant | Réception et mouvement de la cuve | Test 252 enrichi pour compter les mouvements et le volume crédité. Ne couvre pas la tablette physique |
| FPN et FPM | Inspection et mouvements par les agents habilités | Registre pneus | Démonstration par opération et vérification des pièces |
| FKM | Agent habilité et contrôle de la distance | Kilométrage et rapprochement | Tracer l'origine et le statut de la distance, puis qualifier la reprise hors connexion |

## Socle à conserver

- Catalogue versionné D-104/D-144, cycle D-089 et fonctions métier D-170. Voir la [matrice existante](../SIGTB_2.0_FICHES_MATRICE.md) et les [règles métier](07_FICHES_TERRAIN.md).
- File Android et PWA, accusés persistés et synchronisation serveur. Voir la [conception R6](R6_CONCEPTION.md). Vérifier séparément l'idempotence d'un envoi et l'unicité du fait métier.
- Les champs, preuves, auteurs, appareils, horodatages, versions et décisions doivent rester consultables depuis la fiche et son objet métier. L'audit de la preuve reste à faire pour chaque parcours.
- Aucun connecteur Kobo n'a été identifié dans le périmètre applicatif examiné. La mention des fiches Kobo du kit ne prouve pas une synchronisation.

## Preuve du test de réception CBG

Sur la base locale reconstruite par le script de rejeu, les 36 assertions du fichier pgTAP 252 ont passé. Les assertions 21 et 22 vérifient un seul mouvement physique et un seul crédit de 8 000 litres après rejeu. Le test exerce la fonction de réception terrain et le registre de la cuve. La persistance sur une tablette et la validation d'une fiche FC de distribution restent à qualifier.

## Distribution FC et synchronisation — preuves serveur

Le test pgTAP 71 a passé ses 111 assertions sur la base locale. Il vérifie l'absence de sortie avant validation et la protection du stock lors d'une validation répétée ou d'une ressaisie. Sa portée est le cycle serveur de la fiche. La file Android, les preuves locales et la reprise après perte de réseau restent à qualifier sur appareil.

Sur la même base, les tests de synchronisation serveur (75, 20 assertions), de compteurs carburant (244, 25 assertions) et du parcours agents Android côté serveur (335, 29 assertions) ont également passé.

## Préparation du constructeur

## Qualification complémentaire des fiches

Neuf suites serveur rejouées sur la base locale, sans assertion en échec.

| Périmètre | Suites pgTAP | Assertions |
| --- | --- | ---: |
| Immobilisations FIMM | 12 | 18 |
| Kilométrage FKM | 27 | 19 |
| Postes et circuits de pointage | 31 | 14 |
| Pneus et mouvements FPN/FPM | 35, 72 | 134 |
| Pesée à deux sources | 62 | 93 |
| Catalogue et première vague de fiches | 76, 77 | 23 |
| Prise de poste et inspection HSEC | 325 | 47 |

Qualification sur tablette en attente : aucun appareil détecté par ADB et aucun émulateur Android installé dans le SDK examiné. Pour clôturer cette vérification, soumettre sur un appareil avec un compte de recette une fiche et une photo hors ligne, redémarrer l'application, vérifier la présence du brouillon et de la preuve, puis rétablir le réseau et constater un seul objet métier ainsi que son accusé. Une erreur d'installation doit être relevée avec son message exact et la version Android de l'appareil.

Trois options examinées : moteur parallèle, écriture directe par un constructeur, ou constructeur versionné adossé aux fonctions métier existantes. La troisième préserve les registres et leurs validations. Pour la première tranche, limiter la configuration aux champs, règles déclaratives et destinations autorisées. Une nouvelle intégration doit disposer d'un contrat d'entrée et d'un test de transaction. Les versions publiées restent identifiables pendant les reprises hors connexion.
