# Décision — versions des définitions de fiches

Le catalogue documentaire décrit les raccordements existants. Le constructeur doit conserver des brouillons, permettre la publication d'une définition et restituer les versions précédentes.

Trois options ont été examinées. Étendre immédiatement toutes les lignes du catalogue couplerait le déploiement des formulaires à celui du référencement documentaire. Stocker les brouillons dans le navigateur laisserait chaque poste avec sa propre copie. Des définitions persistées à côté du catalogue permettent de borner le premier changement à l'administration des schémas.

La table `definitions_fiches` conserve un brouillon par code et des instantanés numérotés. L'écriture passe par une fonction serveur réservée aux administrateurs. Un verrou par code sérialise les modifications et une révision détecte les écrasements entre sessions. Les instantanés sont consultables depuis le constructeur. Le catalogue existant continue de décrire les raccordements métier effectifs.

La publication d'une définition n'active aucune collecte terrain. L'exécution et la distribution restent à raccorder aux fonctions métier du socle, avec leurs règles d'autorisation et d'unicité.
