# Revue R0, R1 et R2 du 7 décembre 2026

| Lot | Résultat | En production |
|---|---|---|
| R0 | Les écrans Contrats et Coûts utilisent un annuaire borné au site qui retourne uniquement l’identifiant et l’immatriculation. Le registre complet relève du droit Flotte. | Correctif local |
| R1 | Le lien web actif pointe vers la release 71de0c1. Le dépôt courant est bcc86c6. Les fichiers reçus par HTTP correspondent à la release web active. | L’ancienne interface est servie |
| R2 | La correction à heure égale est refusée. Une aptitude favorable ne prend effet qu’à partir de l’heure déclarée et de son enregistrement. Une inaptitude tardive reste opposable à son heure déclarée, même après une levée ultérieure. Les tests 325 et 326 passent. | Correctif local |

## Accès aux engins

Le menu Contrats a besoin de reconnaître l’engin sur le tarif et la ligne Neemba. Finance a le même besoin pour rattacher une dépense. Le répertoire public expose donc les mêmes deux champs pour ces deux usages. Une relation PostgREST relie chaque coût à son engin. L’accès direct à la table et aux vues du registre ne donne aucune ligne à un compte doté des seuls droits Contrats ou Finance. Un droit Flotte attribué séparément conserve son effet.

Trois solutions ont été examinées. Le filtrage côté écran laisse les autres champs consultables par API. Un droit SQL par colonne accordé au rôle partagé s’applique aussi au Parc. La migration 20270118140000 ferme donc la politique de lecture transversale de la table et utilise un annuaire serveur. Cinq calculs existants utilisent une projection interne pour la capacité, le type, le statut ou le rattachement au contrat. Leur rôle technique ne peut pas se connecter, ne contourne pas la RLS et ne donne aucun accès direct au schéma interne aux clients. Les indicateurs métier dérivés prévus par les contrats restent consultables, dont l’état synthétique d’un engin.

## Contre-revue HSE

Le scénario 325 utilise deux heures distinctes pour constater puis lever l’inaptitude. Le scénario 326 vérifie explicitement l’égalité, la saisie favorable initiale et corrective tardive, les départs et la chronologie après plusieurs corrections. L’heure de la requête sert de référence pour la lecture courante. Une consultation historique conserve la date demandée. Les 47 assertions de 325 et les 16 de 326 passent dans PostgreSQL. La contre-revue des règles temporelles demandées est close.

[Résultats des contrôles et identification de la release publique](R0_R1_R2_TEST_EVIDENCE.md)
