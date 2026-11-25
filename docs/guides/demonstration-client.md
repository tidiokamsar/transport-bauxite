# Parcours de demonstration au DG
n> Version de presentation mise en forme pour le DG : `docs/guides/demonstration-client.pdf` (source `demonstration-client.html`).

Ce parcours presente SIGTB a partir du jeu d'exemple Sangaredi (`docs/guides/donnees-exemple-recette.md`). Toutes les donnees sont fictives et portent la mention « (exemple) » ; le bandeau « DONNEES DE DEMONSTRATION » est visible.

## Avant de commencer

**Adresse.** Recette : https://recette-sigtb.147-79-114-208.sslip.io. Production : https://sigtb.infranetgn.com, si le jeu y est charge.

**Dates.** Elles sont relatives au jour du chargement (J) :
- J-14 a J-8 : semaine A, facturee ;
- J-7 a J-1 : semaine B, en cours ;
- J : activite du jour ;
- J+1 a J+7 : planification.

**Sites.**
- Choisir « Sangaredi - plateau DEMO-P1 (exemple) », ou DEMO-P2, dans le selecteur de site.
- Le stock CBG est « Stock CBG DEMO-N'Dangara (exemple) ».

**Shift.** « Jour 06h-18h (exemple) » ou « Nuit 18h-06h (exemple) ».

**Comptes de la recette.** Les mots de passe sont dans `/opt/sigtb-recette/comptes-recette.txt`, sur le serveur.

| Compte | Role |
|---|---|
| `dg.j1test@exemple.invalid` | DG (signature, validations) |
| `exploitation.j1test@exemple.invalid` | Chef d'exploitation |
| `contrats.j1test@exemple.invalid` | Contrats et facturation |
| `parc.j1test@exemple.invalid` | Chef de parc |
| `pointeur.j1test@exemple.invalid` | Magasin et carburant |
| `admin.j1test@exemple.invalid` | Administration |

## Parcours, dans l'ordre metier

| # | Ecran (menu) | Compte | Filtre | A montrer |
|---|---|---|---|---|
| 1 | Accueil > Mon travail | DG | Aucun | Alertes du jour (DEMO-RC-0111 immobilise, permis a renouveler, visite technique), validations en attente, echeances |
| 2 | Accueil > Tableau de bord, puis Pilotage > Centre de pilotage | DG | Site DEMO-P1, periode J-14 a J | Tonnage livre (environ 9 900 t sur 2 semaines), rotations par jour, disponibilite de la flotte ; chaque indicateur porte sa source et son heure |
| 3 | Operations > Planification | Exploitation | Site DEMO-P1, J a J+7 | Objectifs par poste (tonnes, rotations, camions) et plans de poste des 7 jours a venir |
| 4 | Operations > Postes de travail | Exploitation | Date J, shift Jour | Poste ouvert, equipe affectee et pointee, evenements du poste. Ouvrir un poste de J-2 pour voir une cloture validee par le DG |
| 5 | Operations > Dispatch | Exploitation | Site DEMO-P1, date J, shift Jour | 6 voyages affectes (dont 3 en cours de chargement) et 2 voyages planifies. Le premier a ete affecte par une decision motivee : DEMO-RC-0112 retenu a la place de la recommandation. Le second reste a affecter : montrer la recommandation, puis la decision humaine |
| 6 | Operations > Voyages & Rotations | Exploitation | Periode J-14 a J-1 | Une rotation : etapes horodatees, pesee de depart, ticket CBG, releves km, fiche de rotation d'origine |
| 7 | Operations > Kilometrage | Contrats | Periode J-14 a J-1 | Distances validees par une autre personne que l'auteur des releves ; J-9, camion 0102 : distance de reference retenue avec motif |
| 8 | Operations > Pesee CBG | Contrats | Stock N'Dangara | Releves CBG importes (2 semaines) et rapprochement avec les tickets KOGON. Semaine B : une anomalie de 0,6 t a traiter (J-6, camion 0101) |
| 9 | Contrats et finance > Reconciliation mensuelle | Contrats | Contrat DEMO-CBG-2026-01 | Semaine A cloturee : ligne J-12 facturable sur motif (1,4 t), ligne J-11 exclue (ticket non remis). Semaine B ouverte |
| 10 | Contrats et finance > Facturation | DG | Contrat CBG | Facture de 23 676 USD HT (4 932,5 t x 4,80), preparee par la chargee de contrats, signee par le DG, emise ; avoir de 6,72 USD HT. Chaque ligne remonte aux rotations et aux tickets |
| 11 | Contrats et finance > Recouvrement | Contrats | Aucun | Creance CBG : 50 % encaisse, solde a echeance a 30 jours |
| 12 | Contrats et finance > Dossier contractuel, Engagements, Comites | Contrats | Contrat CBG | Engagements (18 rotations par jour, disponibilite de 90 %), clause de penalite, rapport de performance de la semaine A, comite tenu avec proces-verbal et 2 actions |
| 13 | Flotte > Vehicules et engins, Chauffeurs, Habilitations, Documents | Parc | Aucun | 12 tracteurs, 12 remorques, 2 chargeuses CAT 980 et 1 pelle loues a Neemba ; tares tracteur + remorque validees ; assurances et visites techniques (0104 a renouveler) ; 14 chauffeurs |
| 14 | Maintenance > Immobilisations, Interventions Neemba, Ordres de travail, Preventif | Parc | Aucun | DEMO-RC-0105 : demande, prise en charge, fin, remise en service validee. DEMO-RC-0111 en cours. 4 vidanges preventives avec sorties de stock. Plans preventifs des 12 tracteurs |
| 15 | Contrats et finance > Controle factures Neemba, puis Paiements fournisseurs | Contrats, puis DG | Contrat Neemba | Facture controlee contre les km valides et les pointages : ecart de 4 050 000 GNF (3 h de chargeuse), notifie, regularise par avoir. Paiement au montant controle : propose, approuve par le DG, execute, controle |
| 16 | Flotte > Pneus | Parc | Aucun | 124 pneus : 10 positions par tracteur et 4 de reserve. Inspections (profondeur, pression, un pneu sous-gonfle). Pneu coupe a J-6 : demonte, remplace, repare, cout |
| 17 | Carburant > Livraisons, Receptions et cuves, Distribution, Analyse, Anomalies | Magasin et carburant | Site DEMO-P1 | 5 livraisons CBG a 11 500 GNF/L ; cuve DEMO-CUVE-SGD avec son solde et l'inventaire final (ecart de 0,3 %) ; 14 fiches FC validees ; consommation par engin. Anomalie : plein de DEMO-RC-0111 alors qu'il est immobilise |
| 18 | Achats et stocks > Stocks, Achats, Fournisseurs, Moyens generaux | Magasin et carburant | Magasin DEMO-MAG-SGD | 2 bons de commande approuves par le DG et receptionnes ; stock et sorties vers les ordres de travail ; 2 demandes d'achat ; 4 biens de la base vie |
| 19 | Contrats et finance > Couts, Budgets et comptabilite | Contrats | Mois en cours | 5 couts du site ; budgets du mois (carburant, location Neemba) |
| 20 | RH et HSE > Employes, Presences | Admin | Periode J-14 a J-1 | 20 employes ; presences par poste coherentes avec les rotations ; une absence pour maladie |
| 21 | RH et HSE > Incidents, Prevention HSE | Exploitation | Site DEMO-P1 | 3 incidents (un clos apres analyse) ; inspection des pistes avec 2 constats et 2 actions correctives ; risques evalues ; plan de prevention Neemba signe par le DG ; EPI remis ; infraction et sanction |
| 22 | Pilotage > Rapports | DG | Periode J-14 a J-1 | Rapports figes : journaliers de J-2 et J-1, rapport client CBG et rapport loueur Neemba de la semaine A |
| 23 | Documents et signatures | DG | Aucun | Le jeu ne contient aucun document (voir les limites). Sur la recette, generer en direct la facture CBG en document depuis l'ecran Facturation, puis la signer |
| 24 | Application mobile | Aucun | Aucun | A presenter sur une tablette associee : rotations, arrets, releve de fin de service. Le jeu n'en associe aucune (voir les limites) |

## Complements du 2026-11-24 (modules restants)

- **Relances.** Une facture d'une periode anterieure (J-52 a J-50) a ete emise a J-45 et est echue a J-15. Elle porte deux relances, par email et par courrier.
- **Georeperage.** 5 zones : chargement DEMO-P1 et DEMO-P2, stock DEMO-N'Dangara, ponts-bascules DEMO-PB-P1 et DEMO-PB-ND.
- **Evenements terrain et messages.** Pause, arrivee declaree, demande d'assistance et 4 messages courts. Ils sont saisis sans appareil, emetteur « exemple:saisie-sans-appareil ».
- **Appareils.**
  - Une tablette DEMO-TAB-S001 en attente, sans jeton et sans engin.
  - 3 boitiers GPS d'exemple, actifs mais sans jeton (aucune connexion possible), associes aux camions 0101, 0102 et 0107.
- **GPS simule.** 765 positions recues par `gps_recevoir` avec le drapeau « simulee » : qualite « aberrante », motif `position_simulee`.
  - Intelligence flotte les liste parmi les positions aberrantes, avec ce motif.
  - Suivi GPS (dernieres positions) et Historique des trajets ecartent les positions aberrantes : ils restent vides. Une position simulee n'est jamais montree comme reelle.
- **Dispatch, jour et nuit.** Aujourd'hui, sur P1 et P2, les deux shifts ont un poste ouvert. On y trouve des voyages termines, en cours, affectes et a affecter. Les 7 jours a venir ont leurs plans de poste, objectifs et plans de shift confirmes, avec 105 voyages planifies.
- **Documents (recette seulement).** `bash scripts/documents-exemple-recette.sh` genere RAPPORT-JOUR, ETAT-CBG et un ordre de paiement. Avant une purge du jeu sur la recette, lancer `... retirer`.
  - ETAT-MENS-PROD demande un mois civil complet de fiches validees : le jeu n'en a pas.

## Ecrans sans donnees d'exemple, et pourquoi

- **Suivi GPS, Historique des trajets** : seules des positions simulees existent (voir les complements). Elles sont qualifiees aberrantes, donc ecartees de ces ecrans.

- **Controles avant depart, Habilitations requises, Evaluation Neemba (criteres), Centre des decisions (regles), Versions minimales d'application** : ce sont des parametres globaux. Ils s'appliqueraient aussi aux engins, chauffeurs et appareils reels : c'est au proprietaire de les definir.
  - Il n'existe pas de referentiel de types d'engin : `vehicle_type` est une liste fermee, partagee avec les camions reels. Les points de controle et les habilitations requises se reglent par type, et les criteres d'evaluation du loueur sont communs a tous les loueurs.
  - Aucun reglage ne peut donc etre limite aux camions DEMO.
- **Plans de site et zones** : il faut la cartographie reelle (import de plans ou de zones).
- **Documents officiels et facture carburant CBG** : leur numerotation officielle et leurs tables de liens n'ont pas d'identifiant purgeable. Les generer laisserait un trou dans la serie officielle apres la purge. A generer en direct sur la recette.

