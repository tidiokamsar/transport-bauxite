# Preuves de validation R0, R1 et R2

Contrôles réalisés le 7 décembre sur une base PostgreSQL locale dédiée.

| Vérification | Résultat observé |
|---|---|
| Annuaire, droits SQL, profils, périmètre et lectures des pièces (321) | 34 assertions |
| Indicateurs du parc (17), engagements (18), validations (112), disponibilité (120) | 6, 19, 21 et 25 assertions réussies |
| État synthétique autorisé, registre détaillé refusé (322) | 56 assertions réussies |
| Règles et confidentialité HSE (325), chronologie des décisions et départs (326) | 47 et 16 assertions réussies |
| Escalade, lecture et écriture de la paie, fonctions sensibles, permissions d’ingestion IoT (01, 02, 06, 16) | 7, 8, 9 et 16 assertions réussies. Le test IoT couvre les rôles PostgreSQL. |
| Vitest | 885 tests réussis, 2 à faire, avant la dernière modification R0 |

### R1 – Vérification du serveur et du site public, 7 décembre 2026

À 12 h 28 UTC, la lecture du lien web actif sur le serveur donne `/opt/sigtb/web/releases/71de0c1`. Le dépôt installé pointe vers `/opt/sigtb/depot/bcc86c6`. Le navigateur reçoit le point d'entrée `assets/index-CTtzEnJe.js`. Les trois réponses HTTP publiques sans cache ont le statut 200 et les mêmes empreintes SHA-256 que les fichiers de la release active.

| Fichier | SHA-256 serveur et public |
|---|---|
| index.html | dba84cbe9e436aa95060e2c62ef71a902eb114cc8abdd682858dc2d934609151 |
| assets/index-CTtzEnJe.js | f5b7419ccda5b560a18417738a14614df169288744ef56bbb7ccf9f368711b7d |
| sw.js | 93cbaa924fc055e342fc745af857585e4affe55269ee9b37e412a85a4fab71d4 |

Le contrôle de version est clos. L'interface R1 attendue reste à publier. Le nom de release identifie le répertoire actif. Pour répéter le contrôle, résoudre le lien web sur le serveur, lire le chemin du script module dans son index.html puis comparer les trois empreintes avec les réponses publiques. Pour une publication, conserver le dossier compilé et exécuter `bash deploy/vps/r0/verifier-front.sh <dossier-compile> https://sigtb.infranetgn.com`.

## Résultats complémentaires

Les sept parcours Chromium de contrats-finance et factures-neemba passent avec une API simulée. Le second contrôle SQL utilise PostgreSQL et les politiques réelles. Le test 323 compte 38 assertions réussies. Les tests 17, 322 et 323 ont été ajustés pour exercer la lecture avec les droits applicatifs attendus puis rejoués. Les tests de stockage 78 et 83 passent après installation du socle local de stockage.

Le passage large a donné 140 fichiers réussis sur 151 au premier essai. Parmi les onze échecs, les cinq fichiers 17, 322, 323, 78 et 83 ont ensuite passé individuellement. Les six fichiers 327 à 332 de R3/R4 restent en échec sur cette base de validation. Le typecheck de la branche partagée a également signalé des erreurs dans PreparationPoste.tsx. Aucun verdict global de mise en production.
