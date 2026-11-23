# 24. Maquettes et prototypes

Groupe E. Base : commit `ea79b53`. Maquettes filaires des ecrans cles. Toutes les valeurs affichees sont des **exemples** (libelles `EXEMPLE`, `X`, `000`) : aucune n'est une donnee reelle. Conventions : `[Bouton]`, `(Badge)`, `{onglet}`, `v` liste deroulante, `>` lien, `###` zone hachuree (provisoire, non confirmee ou simulee), `o` marqueur plein, `( )` marqueur creux (position ancienne).

Prototype HTML isole : `prototypes/fiche-engin-et-mon-travail.html` (autonome, aucun import du code de l'application, aucun appel reseau, donnees fictives marquees EXEMPLE).

## 1. Espace de travail personnel (`/mon-travail`)

Desktop (>= 1280 px), profil chef d'exploitation :

```
+-------------------------------------------------------------------------------------------+
| Accueil > Mon travail                                       Espace : [Exploitation v]     |
| Bonjour EXEMPLE. Shift : JOUR (06:00-18:00 EXEMPLE). Site : EXEMPLE                       |
+-------------------------------------------------------------------------------------------+
| ! 2 alertes critiques non acquittees                                   [Voir les dossiers] |
|   Accident declare CAM-EXEMPLE-07 (il y a 12 min)  ·  Pesee hors seuil VYG-EXEMPLE-031     |
+------------------------------+------------------------------+-----------------------------+
| A VALIDER (5)                | MES TACHES (7)               | ECHEANCES (30 j)            |
| Fiche FR-EXEMPLE  Agent X    | Ouvrir le poste de nuit      | Habilitation NOM X  J-4     |
|   (A controler) 2 h [Ouvrir] | Cloturer poste du 21  (Ret.) | Fermeture piste X   J-9     |
| Distance VYG-EXEMPLE-012     | Objectif du 23 a definir     | Document CAM-X      J-12    |
|   (A valider) 40 min [Ouvrir]| 3 ecarts de cloture ouverts  |                             |
| > Tout voir                  | > Tout voir                  | > Tout voir                 |
+------------------------------+------------------------------+-----------------------------+
| INDICATEURS DU JOUR                                                                       |
| Voyages livres / plan    Tonnage retenu   Tonnage provisoire   Engins disponibles         |
|     00 / 00                  000 t          ### 000 t ###          00 / 00                |
| Periode : shift en cours · Source : v_production_tonnage · fiabilite 00 % · donnee 07:41 |
+-------------------------------------------------------------------------------------------+
| ACTIONS RAPIDES  [Ouvrir un poste] [Dispatch du shift] [Definir l'objectif] [Journal]     |
| MES RACCOURCIS   * Rapprochement EXEMPLE   * Liste voyages suspendus                      |
+-------------------------------------------------------------------------------------------+
```

Smartphone (< 640 px) :

```
+----------------------------+
| Mon travail          (2 !) |
+----------------------------+
| ! Accident CAM-EXEMPLE-07  |
|   il y a 12 min      [>]   |
+----------------------------+
| A VALIDER (5)              |
| FR-EXEMPLE  A controler [>]|
| VYG-EX-012  A valider   [>]|
+----------------------------+
| MES TACHES (7)             |
| Ouvrir le poste de nuit [>]|
+----------------------------+
| < KPI : 00/00 voyages >    |  (carrousel horizontal)
+----------------------------+
|[Travail][Valid 5][Rech][Al 2][Menu]|
+----------------------------+
```

## 2. Centre de commandement Direction (`/pilotage/commandement`)

Grand ecran (>= 1536 px), lecture seule, rafraichi toutes les 60 s :

```
+--------------------------------------------------------------------------------------------------------+
| Pilotage > Centre de commandement     Site [Tous v]  Periode [Aujourd'hui v]   Lu a 07:42  [Plein ecran]|
+------------------+------------------+------------------+------------------+---------------------------+
| TONNAGE RETENU   | TONNAGE PROVIS.  | VOYAGES LIVRES   | ENGINS DISPO.    | ALERTES OUVERTES          |
| 000 t (Officiel) | ### 000 t ###    | 00 / plan 00     | 00 / 00          | 0 critiques  0 elevees    |
| vs objectif 00 % | non additionne   | cycle moyen 00 mn| 0 immobilises    | > Centre de controle      |
| src · per · 07:40| src · per · 07:40| fiab. 00 % 07:40 | src · 07:38      |                           |
+------------------+------------------+------------------+------------------+---------------------------+
| PRODUCTION PAR HEURE (barres : retenu plein, provisoire hachure)  | CARTE (si positions disponibles)    |
|  t                                                                |   o CAM-01   o CAM-02              |
|  |   ##  ##                                                       |       ( ) CAM-05  derniere 06:58    |
|  | ## ## ## ##  ##                                                |   Legende : o recente, ( ) ancienne |
|  +--------------------------------- h                             |   Positions : v_dernieres_positions |
+-------------------------------------------------------------------+-------------------------------------+
| CHAINE DU JOUR (plan > poste > dispatch > voyage > releve > ticket > rapprochement)                     |
| Objectif 00 | Postes ouverts 0/0 | Affectes 00 | Livres 00 | Releves valides 00 | Tickets 00 | Rappr. 00   |
+--------------------------------------------------------------------------------------------------------+
| ECARTS A ARBITRER : net SIGTB / net CBG hors seuil (0) · distances non validees (0) · fiches a corriger |
+--------------------------------------------------------------------------------------------------------+
```

Regles : chaque tuile ouvre la liste filtree correspondante ; aucune tuile sans mention ; « Sans donnees » si la source est vide ; la carte disparait (et non une carte vide) si aucune position n'est disponible ; le provisoire n'est jamais additionne au retenu (D-149).

Tablette : tuiles 2 x 3, production, alertes ; carte et chaine en onglets `{Production} {Carte} {Chaine}`. Smartphone : 4 tuiles empilees et alertes critiques.

## 3. Console de dispatch (`/operations/dispatch?date=&shift=`)

Desktop, double ecran recommande. Trois zones :

```
+------------------------------------------------------------------------------------------------------------+
| Operations > Dispatch   Date [22/11 EXEMPLE]  Site [EXEMPLE v]  Shift [JOUR v]   Plan 00 voyages  [Plan >] |
+------------------------------+--------------------------------------+--------------------------------------+
| A AFFECTER (00)   [Filtrer]  | RESSOURCES                           | EN COURS / SUIVI                     |
| VYG-EX-041 Chgt EX > Dep EX  | Camions  {Disponibles 0} {Tous}      | (En route) VYG-EX-033 CAM-EX-03 07:10|
|  prevu 08:00      [Affecter] |  CAM-EX-04  (Disponible) chauffeur ok| (Au chargement) VYG-EX-034  07:22    |
| VYG-EX-042 ...    [Affecter] |  CAM-EX-06  (Immobilise) > immob.    | (Suspendu) VYG-EX-029  motif X [Rep.]|
|                              | Chauffeurs {Disponibles} {En service}| File au chargement : 0 camions       |
| RECOMMANDATION (deterministe)|  NOM EXEMPLE  habilitation ok        |  attente moyenne 00 mn (fiab. 00 %)  |
| VYG-EX-041 : CAM-EX-04 +     | Chargeuses                           |                                      |
|  NOM EXEMPLE + CHG-EX-01     |  CHG-EX-01 (En service)  CHG-EX-02   | Journal du shift (5 derniers)        |
|  pourquoi : regles A, B  [?] |                                      |  07:31 affectation VYG-EX-040 par X  |
+------------------------------+--------------------------------------+--------------------------------------+
```

Page d'affectation (`/operations/dispatch/affecter?voyage=VYG-EX-041`), remplace `FenetreDecision` :

```
+-----------------------------------------------------------------------------+
| Operations > Dispatch > VYG-EX-041 > Affecter                       [Retour]|
| Voyage : chargement EXEMPLE -> dechargement EXEMPLE, prevu 08:00            |
+-------------------------------------+---------------------------------------+
| RECOMMANDATION DE SIGTB             | DECISION                              |
| Camion CAM-EX-04                    | Camion      [CAM-EX-04 v]             |
| Chauffeur NOM EXEMPLE               | Chauffeur   [NOM EXEMPLE v]           |
| Chargeuse CHG-EX-01                 | Chargeuse   [CHG-EX-01 v]             |
| Regles appliquees : (liste)         | Motif si different de la recommandation|
| Contraintes serveur verifiees a     | [______________________________]      |
| l'enregistrement                    |                                       |
+-------------------------------------+---------------------------------------+
|                                  [Annuler]   [Affecter le voyage]           |
+-----------------------------------------------------------------------------+
```

## 4. Fiche engin nouvelle generation (`/flotte/engins/:id`)

Desktop :

```
+--------------------------------------------------------------------------------------------------+
| Flotte > Engins > CAM-EXEMPLE-04                                         [*] [Imprimer] [...]    |
+--------------------------------------------------------------------------------------------------+
| [icone camion]  CAM-EXEMPLE-04   (Disponible)     Semi-remorque · Loue (Neemba) · Site EXEMPLE    |
|  Immatriculation EX-0000-X   Tare de reference 00,0 t (v2, 01/11)   Unite de facturation : km    |
|  Tablette : TAB-EX-02 (active, derniere com. 07:40)   Chauffeurs affectes : 2                    |
|  [Modifier] [Declarer une immobilisation] [Suspendre]  (actions filtrees par droit et etat)      |
+--------------------------------------------------------------------------------------------------+
| ALERTES : Document "assurance" echeance J-12 (attention)                                        |
+--------------------------------------------------------------------------------------------------+
| {Synthese} {Informations} {Chronologie} {Voyages} {Maintenance} {Carburant} {Pneus} {Documents}  |
| {Relations} {Historique} {Pieces 3}                                                              |
+---------------------------------------------------------------+----------------------------------+
| SYNTHESE (30 derniers jours, source et heure en pied)         | CHRONOLOGIE RECENTE              |
| Voyages livres 00   km valides 0 000   Heures 00              | 07:40 position recue (bonne)     |
| Disponibilite 00 %  Immobilisations 0 (00 h, imputation X)    | 06:05 service ouvert par NOM X   |
| Carburant 0 000 L   Consommation 00 L/100 km (fiab. 00 %)     | 21/11 voyage VYG-EX-030 livre    |
| Cout direct 0 000 (Calcule, regle >)                          | 19/11 fin immobilisation IMM-EX  |
| Periode : 23/10-22/11 · Sources : trips, fuel_transactions... | > Toute la chronologie           |
+---------------------------------------------------------------+----------------------------------+
| RELATIONS : contrat CTR-EX (tarif engin) · tablette TAB-EX-02 · pneus montes 0/0 · OT ouverts 0  |
+--------------------------------------------------------------------------------------------------+
```

Regles : l'en-tete de synthese tient en trois lignes et repond a « l'engin peut-il travailler maintenant et sinon pourquoi » ; la chronologie melange evenements metier (voyage, immobilisation, plein, service) en ordre inverse ; l'historique technique (qui a modifie quoi) reste un onglet separe.

Smartphone :

```
+------------------------------+
| < Engins        CAM-EX-04  * |
| (Disponible) Loue · km       |
| Tablette active 07:40        |
| ! Assurance J-12             |
+------------------------------+
| {Synthese}{Chrono}{Voyages}> |
| Voyages 00 · Dispo 00 %      |
| ...                          |
+------------------------------+
| [Declarer immob.] [ ... ]    |  (barre basse collante)
+------------------------------+
```

## 5. Voyage (fiche operationnelle, `/operations/voyages/:id`)

```
+---------------------------------------------------------------------------------------------+
| Operations > Voyages > VYG-EXEMPLE-031                         [Imprimer] [...]              |
| (Livre)  Rang 3 du shift JOUR · CAM-EX-04 · NOM EXEMPLE · CHG-EX-01 · 22/11 EXEMPLE          |
| [Avancer] [Suspendre] [Declarer un incident]                                                 |
+---------------------------------------------------------------------------------------------+
| ETAPES  o Affecte 06:10 -- o Charge 06:42 -- o Pese 07:20 -- o Livre 07:31 -- ( ) Rapproche   |
+---------------------------------------------------------------------------------------------+
| {Synthese}{Affectations}{Etapes}{Chronologie}{Fiches 1}{Tickets 1}{Pieces 2}{Incidents 0}    |
| {Anomalies 1}{Controles}{Historique}                                                        |
+----------------------------------------------+----------------------------------------------+
| PESEE                                        | KILOMETRAGE                                  |
| Brut CBG     00,00 t  (Officiel)             | Depart 0 000  Arrivee 0 000 (fiche FR-EX)    |
| Tare SIGTB   00,00 t  (fige au voyage)       | Distance declaree 00 km  (Saisi, non valide) |
| Net SIGTB    00,00 t  (Calcule)              | [Valider la distance]                        |
| Net CBG      00,00 t  (Officiel)             | GPS : indices 00 km (positions bonnes 00 %)  |
| Ecart        +0,00 t / 0,0 %  (Hors seuil)   |                                              |
| [Decider l'anomalie]                         |                                              |
+----------------------------------------------+----------------------------------------------+
```

## 6. Ticket CBG et rapprochement

Fiche ticket (`/operations/pesee/tickets/:id`) : en-tete (numero de ticket, `(Officiel)`, voyage lie, date, poste de pesee), valeurs brut, tare et net CBG, piece justificative (photo du ticket) ; actions : `[Rectifier]` (page d'action, motif obligatoire, garde aal2 si activee) ; pas de bouton Modifier.

Rapprochement (`/operations/pesee/rapprochement?periode=`), page de controle :

```
+----------------------------------------------------------------------------------------------------+
| Operations > Pesee CBG > Rapprochement      Periode [01/11-30/11 EXEMPLE v]  Releve CBG : RCBG-EX  |
| Lignes : 000 · Appariees 000 · Ecarts 00 · Sans voyage 0 · Voyages sans ticket 0   [Exporter]      |
+----------------------------------------------------------------------------------------------------+
| Filtre : {Toutes} {Ecarts 00} {Sans voyage 0} {Sans ticket 0} {Decidees}                           |
+------------+-----------------------------+-----------------------------+----------------+---------+
| Ticket     | Releve CBG (officiel)       | Releve KOGON / SIGTB        | Ecart          | Decision|
+------------+-----------------------------+-----------------------------+----------------+---------+
| TK-EX-0101 | 22/11 07:20 net 00,00 t     | VYG-EX-031 net SIGTB 00,00 t| +0,00 t (ok)   | -       |
| TK-EX-0102 | 22/11 07:48 net 00,00 t     | VYG-EX-032 net SIGTB 00,00 t| +0,00 t (HORS) |[Decider]|
| TK-EX-0103 | 22/11 08:05 net 00,00 t     | (aucun voyage)              | (sans voyage)  |[Decider]|
+------------+-----------------------------+-----------------------------+----------------+---------+
| Tolerance du site : 0,00 t ou 0,0 % (version du 01/11 EXEMPLE). La valeur CBG fait foi (D-096).    |
+----------------------------------------------------------------------------------------------------+
```

Tablette : colonnes Releve CBG et SIGTB fusionnees en une cellule sur deux lignes ; smartphone : liste des ecarts seulement.

## 7. Ordre de travail (`/maintenance/ordres/:id`)

```
+------------------------------------------------------------------------------------------+
| Maintenance > Ordres de travail > OT-EXEMPLE-0012                          [Imprimer]     |
| (En cours)  CAM-EX-06 · ouvert le 21/11 par X · origine IMM-EX-0004 (immobilisation)      |
| [Cloturer l'ordre] [Ajouter une piece consommee] [Annuler]                                |
+------------------------------------------------------------------------------------------+
| {Travaux} {Pieces et main d'oeuvre} {Chronologie} {Pieces jointes 2} {Historique}         |
| TRAVAUX                                   | PIECES CONSOMMEES (sortie de stock a la cloture)|
| 1. Diagnostic  (Fait, X, 21/11)           | ART-EX filtre  2 u   stock dispo 00            |
| 2. Remplacement (En cours)                | ART-EX joint   1 u   stock dispo 00            |
| Imputation : KOGON / loueur / a determiner| Cout estime : non affiche (prix non connu)     |
+------------------------------------------------------------------------------------------+
```

Page de cloture (`/maintenance/ordres/:id/cloturer`) : rappel, consequences (« les pieces seront sorties du stock ; l'engin restera immobilise tant que la remise en service n'est pas validee par une autre personne »), compte rendu obligatoire, pieces jointes, `[Cloturer l'ordre]`.

## 8. Facture CBG (`/finance/factures/:id`)

```
+-----------------------------------------------------------------------------------------------+
| Contrats et finance > Factures CBG > FAC-EXEMPLE (non emise : brouillon)                       |
| (Brouillon)  Client CBG · Periode 01/11-30/11 EXEMPLE · Rapprochement RAP-EX (valide)          |
| [Emettre la facture]  (signature ensuite par le DG)                                            |
+-----------------------------------------------------------------------------------------------+
| {Lignes} {Justification} {Documents} {Encaissements} {Historique}                              |
+--------------+------------------+----------+---------+------------+---------------------------+
| Engin        | Unite (contrat)  | Quantite | Tarif   | Montant    | Justification             |
+--------------+------------------+----------+---------+------------+---------------------------+
| CAM-EX-04    | km               | 0 000    | 0,00    | 0 000 000  | > 00 voyages, 00 releves  |
| CHG-EX-01    | heure productive | 000      | 0,00    | 0 000 000  | > pointages FP-EX ...     |
+--------------+------------------+----------+---------+------------+---------------------------+
| Total HT 0 000 000 · taxes selon fiche societe · Total 0 000 000                               |
| Chaque ligne remonte aux voyages, releves et tickets (onglet Justification).                   |
+-----------------------------------------------------------------------------------------------+
```

Etats et actions : brouillon -> `[Emettre]` (numerotee a l'emission, plus de modification) -> `[Signer]` (role `director`, TOTP si `mfa_exige`) -> encaissements ; correction par `[Etablir un avoir]` uniquement.

## 9. Application chauffeur sur tablette (SIGTB Terrain, Compose)

Paysage, tablette fixee en cabine, gros boutons, lisible en plein soleil :

```
+---------------------------------------------------------------------------------+
| SIGTB Terrain        CAM-EXEMPLE-04        Service : NOM EXEMPLE      [Reseau o] |
| Collecte active (10 s) · derniere position 07:40 · en attente d'envoi : 0        |
+---------------------------------------------------------------------------------+
|  VOYAGE EN COURS : VYG-EXEMPLE-031  (affecte)    [plus tard, ajout A-3]          |
+--------------------+--------------------+--------------------+------------------+
|                    |                    |                    |                  |
|   [  PANNE  ]      |  [ ACCIDENT ]      |  [ ANOMALIE ]      | [ CHARGEMENT ]   |
|   (icone, 64 px)   |  (rouge)           |                    |   probleme       |
+--------------------+--------------------+--------------------+------------------+
|   [ DEBUT PAUSE ]                       |   [ ARRIVEE ]                           |
+-----------------------------------------+---------------------------------------+
| Declarations : 1 en attente (hors ligne) · 3 confirmees par le serveur aujourd'hui|
| [Fermer mon service]                                           [Diagnostic]      |
+---------------------------------------------------------------------------------+
```

Ecran de declaration (une etape par ecran) : type choisi -> photo facultative (jusqu'a 3) -> observation facultative (dictee clavier systeme) -> `[ENVOYER]` ; retour « Enregistree sur la tablette, en attente d'envoi » puis « Confirmee par le serveur » a l'accuse ; jamais « envoyee » sans accuse.

Connexion du chauffeur : liste des noms affectes au camion en grosses tuiles -> clavier numerique a 6 chiffres -> refus explicite apres code faux, nombre d'essais restants.

## 10. Prototype HTML

Fichier : `prototypes/fiche-engin-et-mon-travail.html`. Contenu : tokens du doc 18 (variables CSS clair et sombre), en-tete de synthese de la fiche engin, onglets, badges de statut et niveaux de verite, bloc Mon travail, bascule de theme. Ouverture directe dans un navigateur, sans serveur. Aucune police, aucun script externe, aucune donnee reelle.
