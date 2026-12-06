# 04 — Architecture et principes

Objectif : un produit simple à utiliser et à maintenir. Réutiliser, relier,
simplifier ; ne rien ajouter qui ne serve pas la production, la sécurité, la
disponibilité, la traçabilité ou la rentabilité.

## Cinq principes

| Principe | Règle | Conséquence |
| --- | --- | --- |
| P1 | Un fait = une saisie = une fonction serveur | Aucun statut écrit par l'interface ; toute correction est un nouvel événement tracé |
| P2 | Scanner → contexte → action | Une seule fonction `contexte_scan` pour le Web et Android |
| P3 | Quatre dossiers qui agrègent sans copier | Équipement, chauffeur, rotation, shift : chacun mène à tout ce qui le concerne |
| P4 | Une fiche décrite une fois | Gabarit du moteur de fiches, rendu Web et Android |
| P5 | Pas de nouvelle abstraction générale | Pas de moteur de workflow générique ; pas de table si une existe ; composant extrait au deuxième usage |

## Contrat de `contexte_scan(equipement_id, poste_id)`

- Entrée : identifiant lu dans le QR (`SIGTB:EQ:<uuid>` ou format existant de D-219) et
  poste de l'agent ; à défaut de QR, recherche manuelle confirmée par le serveur.
- Sortie : équipement, état opérationnel, shift en cours, chauffeur affecté (lecture
  seule), rotation en cours et dernier événement, anomalies ouvertes, dernière
  position GPS avec son âge, **liste des actions autorisées** pour cet agent à ce poste.
- Règles : le QR n'authentifie personne et ne donne aucun droit ; si plusieurs
  rotations sont possibles, la fonction le dit et l'agent choisit ; jamais de choix
  silencieux.

## Disponibilité opérationnelle (calculée côté serveur)

| État | Signification |
| --- | --- |
| Disponible | Affectable sous réserve des contrôles du shift |
| Préaffecté | Retenu pour un plan, pas encore engagé |
| En poste | Affecté à une équipe et à un shift ouvert |
| En rotation | Une mission est en cours |
| En attente | Arrêt opérationnel constaté |
| Immobilisé | Panne ou intervention ouverte |
| Bloqué HSE | Non autorisé pour raison de sécurité |
| Indisponible | Hors exploitation pour un autre motif |
| Inconnu | Informations insuffisantes |

Partir de D-197 et `v_etats_flotte`. Le statut administratif (actif au parc) reste
distinct. Le GPS ne décide jamais d'un état.

## Sources de référence par information

| Information | Source qui fait foi |
| --- | --- |
| Arrivée en zone de chargement | Pointage confirmé |
| Départ chargé | Pointage confirmé |
| Déplacements et arrêts | GPS embarqué, si les positions sont qualifiées |
| Poids officiel | Ticket CBG |
| Déchargement | Événement constaté |
| Immobilisation | Déclaration et cycle de maintenance |
| Rotation terminée | Règle de cycle côté serveur |
| Litres distribués | Compteur de la pompe |

Une entrée GPS dans une zone ne valide jamais un chargement, une pesée ou une
distribution. Une perte de signal n'est jamais une sortie de zone.

## Tonnages

Cinq valeurs distinctes, jamais fusionnées : déclaré, net CBG, rapproché, admissible,
facturé. Auditer toutes les conversions kg et tonnes et tous les exports (risque de
facteur 1 000).

## Interfaces

- **Modale** : action courte (valider, refuser, confirmer).
- **Panneau latéral** : consulter ou modifier sans perdre le contexte.
- **Page** : dossier ou formulaire long.
- Toute modale : titre, contexte, validation, confirmation si l'action est sensible,
  état d'erreur, état de chargement, double soumission bloquée.
- Chaque écran répond à huit questions : pourquoi l'ouvrir, quelle information, quelle
  action, combien d'étapes, quoi préremplir, quoi reprendre, quel contexte afficher,
  que faire sans réseau.
- Une pièce financière, HSE ou de stock ne se supprime jamais : elle s'annule ou se
  corrige avec un motif.
- Design system existant (D-202, D-222, D-252) appliqué partout ; pas de nouvelle
  bibliothèque d'interface.

## Mobile

- Une application Android pour les agents ; aucun parcours chauffeur.
- Trois identités séparées : agent connecté, appareil, équipement scanné.
- L'auteur d'une saisie hors ligne ne change jamais, même si un autre agent se connecte.
- Données locales chiffrées et isolées par agent ; validation sensible seulement en ligne.
- Room, WorkManager et la file de synchronisation existante (D-103) sont conservés.
