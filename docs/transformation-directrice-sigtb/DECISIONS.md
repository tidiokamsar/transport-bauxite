# Registre des decisions de la transformation

Deux familles : **TD** (choix techniques pris par l'agent, autonomes au sens du bloc 1) et **KD** (decisions qui reviennent a KOGON). Une decision retenue sera reportee dans `docs/SIGTB_2.0_DECISIONS.md` (numerotation D-191 et suivantes) au moment de son application.

## TD. Choix techniques recommandes (autonomes)

| Id | Sujet | Situation | Options etudiees | Recommandation | Justification | Impact | Risque |
|---|---|---|---|---|---|---|---|
| TD-01 | Architecture | Postgres + RLS + fonctions SECURITY DEFINER, clients minces (doc 26) | Monolithe modulaire ; microservices ; backend applicatif separe | Monolithe modulaire centre sur Postgres, 15 domaines logiques | Regles au plus pres des donnees, une equipe reduite, deja en place | Aucun changement de pile | Discipline des frontieres de modules |
| TD-02 | Routage | Routeur maison a fragments (D-090) | Faire evoluer le maison ; react-router ; TanStack | Faire evoluer le routeur maison (table declarative, gardes) | Pas de dependance ; 13 a 15 jours contre 15 a 19 (doc 20) | 125 fichiers inchanges au depart | Maintenance du code maison |
| TD-03 | Cartographie web | Leaflet, tuiles OSM publiques | Leaflet ; MapLibre GL ; Mapbox | Garder Leaflet ; tuiles raster du site hebergees (doc 29) | Leger, deja integre ; politique OSMF | Aucun cout de licence | Saisie des pistes par l'exploitation |
| TD-04 | Moteur geospatial | PostGIS actif | PostGIS ; GeoServer ; OSRM | PostGIS seul ; OSRM/Valhalla plus tard pour controler, jamais pour facturer | Distance contractuelle = referentiel de troncons | Aucun service nouveau | - |
| TD-05 | Mobile | PWA et app Kotlin existantes | PWA seule ; Capacitor ; natif | Hybride : PWA pour les usages generaux, natif pour la tablette du camion (doc 23) | GPS en arriere-plan et file locale fiables en natif | Deux clients, meme API et meme liste blanche | Double maintenance limitee au terrain |
| TD-06 | Service worker | Maison partiel | Maison ; vite-plugin-pwa/Workbox | Maison etendu (precache versionne, IndexedDB) | Accuses ligne par ligne non compris par background-sync | Pas de dependance | - |
| TD-07 | Alertes | 3 canaux | Garder les 3 ; fusionner | `dossiers_controle` file unique, `notifications` diffusion, `alerts` gelee | Une file, un responsable, un delai | Migration des lecteurs | - |
| TD-08 | Tonnage | 2 formules | - | Fonction unique de tonnage retenu (D-146, D-155) | Un chiffre par voyage | Chiffres visibles modifies | Notes de version |
| TD-09 | Listes | Pagination navigateur | - | Pagination serveur dans `PageListe` | Troncature a 1 000 lignes | - | - |
| TD-10 | Migrations | Dates futures | - | Horodatage strictement croissant, controle d'ordre | Rejeu fidele a la production | - | - |
| TD-11 | Piliers | Trois propositions (docs 08, 09, 19) | - | Cinq piliers et un socle pour l'architecture (doc 08) ; identifiants du catalogue (doc 09) conserves ; menu en dix sections rangees sous ces piliers (doc 19) | Une seule taxonomie, trois usages | Docs alignes par cette decision | - |
| TD-12 | Rotation | Objet ou rang ? | Table dediee ; vue | La rotation reste le voyage ; statut administratif calcule en vue | Pas de table nouvelle, pas de doublon (doc 05, doc 20) | - | - |

## KD. Decisions attendues de KOGON

L'option par defaut est celle que l'agent appliquera en l'absence de reponse, avec sa consequence.

| Id | Sujet | Options | Recommandation (defaut) | Consequence du defaut |
|---|---|---|---|---|
| KD-01 | Copie de sauvegarde hors serveur | Stockage objet ; second serveur ; disque externe | Stockage objet chiffre quotidien | Sans reponse : aucune copie, risque de perte totale consigne |
| KD-02 | Reprise des revues independantes (D-085) | Avant la premiere facture ; jamais | Avant la premiere facture reelle, sur documents, appareils, GPS, centre de controle | Sans reponse : facturation reelle bloquee par l'agent |
| KD-03 | Facture CBG : qui prepare, vise, signe | Contrats prepare, comptable vise, DG signe une fois ; autre | Signature unique du DG dans le circuit documentaire | Double signature supprimee |
| KD-04 | Une porte pour le ticket CBG | Import + fiche FCBG ; garder 5 portes | Import + fiche ; rattachement direct = correction motivee | Saisie directe retiree des ecrans |
| KD-05 | Fonctions terrain sans role (chef de poste, agent de saisie, agent au pont, pompiste, magasinier, mecanicien, HSE) | Nouveaux roles ; rattachement a des roles existants | Rattachement aux roles existants, droits par utilisateur (D-036) ; role "agent de saisie" a creer seulement si demande | Pas de nouveau role |
| KD-06 | Statut administratif de rotation et lien cloture/facture | Adopter ; non | Adopter (8 statuts calcules) | Rotations sans facture visibles |
| KD-07 | Delais des fiches et documents | Fixer par famille ; aucun | Delais par famille, depassement = dossier "moyenne" | Valeurs a fournir ; sans reponse, aucun delai |
| KD-08 | Module de droit HSE distinct de `trips` | Oui ; non | Oui | Droits HSE separes |
| KD-09 | Ordres de travail KOGON face a la maintenance Neemba | Garder pour petites interventions KOGON ; abandonner | Garder pour les interventions a charge KOGON (pneus, petites reparations) | Perimetre consigne |
| KD-10 | Dix sections de menu, Sites/Shifts/Infrastructures en Administration | Valider ; ajuster | Valider (doc 19) | Menu reorganise |
| KD-11 | Adresses sans `#` | Oui ; non | Oui (Caddy renvoie deja vers `index.html`) | Aucun changement serveur |
| KD-12 | Orange reserve aux actions, ambre pour "attention" | Oui ; non | Oui | Charte appliquee |
| KD-13 | Notifications en temps reel (`/realtime/*` sur le serveur partage) | Exposer ; non | Exposer apres copie de la configuration Caddy et verification des autres sites | Sans reponse : rafraichissement periodique |
| KD-14 | Notifications Web Push | Oui ; non | Non pour l'instant (passe par le service du navigateur) | Notifications dans l'application et par courriel |
| KD-15 | Tablette de test et MDM | Fournir ; differer | Fournir une tablette reelle | Sans tablette : lot T6 bloque |
| KD-16 | Deuxieme vague d'archivage (48 tables Bolt) | Deplacer en archive apres comptage ; laisser | Deplacer (reversible, jamais supprimer) | - |
| KD-17 | Double authentification obligatoire | Activer apres inscription ; differer | Activer pour admin et director apres inscription TOTP | - |
| KD-18 | Objectifs de reprise | 24 h de perte max, 4 h de remise en service ; autre | Adopter | Procedure dimensionnee en consequence |
| KD-19 | Transbordement et changement de destination en route | Modeliser ; non | Signaler seulement (pas de correction automatique) | Pas de nouvel etat |
| KD-20 | Paie | Retirer ; reconstruire | Retirer (hors metier) | Ecran supprime du menu |
| KD-21 | Niveau de verite "estime" visible mais jamais facturable (contradiction docs 05 et 18 levee par la relecture) | Adopter ; interdire | Adopter, avec le glossaire des dix niveaux (`CONTROLE_CONFORMITE.md`) | Une estimation GPS reste affichee comme telle |
| KD-22 | Binome d'administrateurs ou de valideurs pour la tare (apres T0-04, une personne ne peut plus proposer et valider) | Designer deux personnes ; deroger | Designer deux personnes par module | Sans binome : aucune tare validable, donc dispatch et J1 bloques |
| KD-23 | Decoupage des troncons contractuels et retour a vide facturable contrat par contrat (P05-a, H-03) | Saisir par contrat | Saisie dans le dossier contractuel | Km eligibles non calculables sans cela |
| KD-24 | Duree maximale d'une delegation, frequence de revue des comptes, procedure de depart d'un salarie, revocation des sessions a la suspension | Fixer ; laisser | Delegation bornee et revue periodique, valeurs a fournir | Sans reponse : aucune borne |
| KD-25 | Rapprochement commande, reception, facture des achats (ecart J2 sans lot, doc 34) | Ajouter au lot T5 ; differer | Ajouter a T5 apres la chaine Neemba et carburant | Sans reponse : differe, ecart consigne |
| KD-26 | Outil de gestion des tablettes, cartes hors ligne sur tablette, mode sombre, outil de test d'accessibilite (A2, A3, DS2, DS3 des docs 18 et 23) | - | Choix techniques pris par l'agent au moment du lot, sauf achat de licence | Aucun blocage |

Note de coherence : les docs 20 (R2, routeur) et 22 (P1, service worker) presentent ces points comme "a demander" ; ce registre les tranche comme choix techniques autonomes (TD-02, TD-06). Le registre prevaut. La "decision P3" citee au doc 22 correspond au sort de la file non envoyee a la deconnexion : conservee chiffree et rattachee au compte, envoyee a la reconnexion du meme compte (choix technique, TD-13).

| Id | Sujet | Situation | Recommandation | Justification | Options | Impact | Risque |
|---|---|---|---|---|---|---|---|
| TD-13 | File hors ligne a la deconnexion | - | Conserver, chiffrer, rattacher au compte | Aucune saisie perdue | - | - | Appareil partage : file visible du seul auteur |

## Revision a l'execution (2026-11-23)

| Id | Sujet | Constat dans le code | Revision |
|---|---|---|---|
| KD-04 (revise) | Une porte pour le ticket CBG | Les "cinq portes" du doc 07 ecrivent toutes dans la seule table `tickets_pesee_cbg` : un ticket par voyage (unicite `trip_id`), numero libre controle par la garde commune `controler_ticket_cbg_libre` (tickets effectifs, tickets, journal du voyage), saisie au dechargement seulement, rattachement tardif motive, gel apres reconciliation cloturee (`20261121160000`). Le releve CBG importe est une seconde source voulue, rapprochee et non recopiee (D-062). | Aucune porte supprimee : retirer la saisie au dechargement casserait le geste reel au pont (D-078). Restent utiles et non bloquants : regrouper les ecrans de pesee (T1-07) et exiger une piece pour le rattachement tardif (a decider avec le format reel du releve CBG, H-05). Tickets T1-05 et T1-06 clos sans changement de code. |
| P02-a et T1-14 (revises) | Cloture du poste par la seule FCS ; releves de compteur par la seule FR | D-180 (decision du proprietaire du 2026-11-22) laisse expressement en place la cloture du shift depuis le Dispatch et les releves de kilometrage par rotation. | Tickets T1-13 et T1-14 clos sans code : la decision du proprietaire prevaut sur le plan. A rouvrir seulement sur nouvelle decision. |
