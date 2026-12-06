# 06 — Journée de référence (recette)

Preuve de fin du lot R3, rejouée à chaque lot suivant. Exécutée sur un jeu de données
étiqueté (`dec0de00-` / `DEMO-`) dans le conteneur de rejeu, **jamais en production**.

## Jeu de données

20 bennes, 2 chargeuses, 1 pelle, 1 citerne, 25 chauffeurs, 8 agents (pointeur
chargement, peseur, pompiste, agent HSE, chef de poste, dispatcher, responsable
maintenance, superviseur), 1 zone de chargement, 1 dépôt CBG, 1 aire de ravitaillement
autorisée, 1 zone interdite, tarifs de test, 3 shifts (A, B, C).

## Scénario

1. Le chef de poste ouvre le shift A ; la vue de préparation affiche les neuf compteurs.
2. L'agent HSE remplit HSEC 1 : un chauffeur n'a pas fait l'alcoolémie → inapte.
3. HSEC 2 : un camion présente un défaut critique → bloqué.
4. Le Dispatch propose des affectations justifiées et **refuse** le chauffeur inapte et
   le camion bloqué (refus côté serveur).
5. Sortie base vie par scan QR ; heure réelle enregistrée.
6. Un camion fait **deux rotations** sans retour base vie.
7. Ticket CBG photographié et rattaché à la bonne rotation ; un second ticket identique
   est **refusé**.
8. Un camion sans tare validée : message clair, **aucun « NaN »**.
9. La citerne ravitaille une benne immobilisée sur l'aire autorisée ; une tentative en
   zone interdite ou sur un camion en mouvement est **refusée**.
10. Une benne tombe en panne : immobilisation déclarée, le camion **disparaît** du
    Dispatch.
11. Fin de shift : retours base vie pointés camion par camion ; un camion non revenu
    reste en **exception** attribuée.
12. Clôture du shift A, bilan consolidé, passation au shift B, puis au shift C qui
    **traverse minuit**.
13. Deux agents saisissent hors connexion sur **la même tablette** ; après
    synchronisation, chaque saisie garde son auteur, sans doublon.
14. La citerne revient : stock théorique et stock mesuré rapprochés, écart justifié.

## Vérifications obligatoires

| N° | Vérification |
| --- | --- |
| 1 | Un camion bloqué n'est pas affectable |
| 2 | Un chauffeur inapte n'est pas affectable |
| 3 | Aucune double affectation incompatible |
| 4 | Le Dispatch utilise les objectifs et disponibilités réels |
| 5 | La clôture ne déclare aucun camion revenu automatiquement |
| 6 | Plusieurs rotations par camion dans un shift |
| 7 | Le ticket CBG est rattaché à la bonne rotation |
| 8 | Les cinq tonnages restent distincts ; aucune erreur de facteur 1 000 |
| 9 | Une entrée GPS ne valide pas un chargement |
| 10 | Une position ancienne n'est jamais affichée comme actuelle |
| 11 | Les événements GPS ne créent pas d'événements métier |
| 12 | Aucun mouvement de carburant doublé |
| 13 | Le stock de la citerne est rapproché au retour |
| 14 | Aucune distribution sur un camion en mouvement ou en zone interdite |
| 15 | Une remise en service suit les validations requises |
| 16 | Une inspection HSE bloquante empêche l'affectation |
| 17 | Un changement de tarif ne réécrit pas le passé |
| 18 | Un appareil partagé conserve l'identité de chaque agent |
| 19 | Aucun chauffeur n'a besoin d'un compte |
| 20 | Les saisies hors connexion gardent leur auteur initial |
| 21 | Les rôles et la RLS limitent correctement les accès |
| 22 | Les anciennes tables et fonctions nécessaires restent compatibles |
| 23 | Les tableaux de bord affichent les mêmes chiffres et unités que les modules |

Commandes : `npm run typecheck`, `npm run lint`, `npm test`, `npm run test:rls:rejeu`,
`npm run test:e2e`, tests Gradle de `android/`, `npm run ci:locale`. Tout test non
exécuté est déclaré comme tel dans le compte rendu.
