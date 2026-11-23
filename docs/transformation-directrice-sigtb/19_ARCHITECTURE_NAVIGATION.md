# 19. Architecture de navigation

Groupe E. Base : commit `ea79b53`. Etude seulement : aucun code modifie.

## 1. Constat sur le code reel

| Element | Etat constate | Preuve | Statut d'audit |
|---|---|---|---|
| Routeur | Routeur maison par fragment (`#/<vue>/<id>/<action>?cle=valeur`), sans dependance, teste | `src/components/ui/routeur.ts`, `routeur.test.ts`, D-090 | EXISTANT ET FONCTIONNEL (structure plate) |
| Aiguillage des ecrans | `switch (currentView)` d'environ 90 cas dans `App.tsx` ; chaque module aiguille lui-meme `route.mode` et `route.action` | `src/App.tsx`, `Vehicles/VehiclesView.tsx` l. 33-43 | A REFACTORISER |
| Identifiants de route | Identifiants du menu, en anglais pour une partie (`vehicles`, `trips`, `invoices`, `tires`, `purchases`, `hr-employees`) et en francais pour d'autres (`planification`, `immobilisations`, `tickets-cbg`) | `src/components/Layout/menu.ts` | NON CONFORME (decision du proprietaire : routes francaises coherentes) |
| Menu | 4 entrees de tete, 7 entrees isolees de la chaine transport, 8 groupes | `menu.ts` | A REFACTORISER |
| Redirections | Table `ANCIENNES_VUES` (13 alias) et `redirectionAdresse` | `menu.ts` | EXISTANT ET FONCTIONNEL |
| Contexte transport | Cles `date`, `site`, `shift`, `camion`, `chauffeur`, `voyage`, `rotation` reportees entre ecrans de `VUES_OPERATIONS` | `docs/SIGTB_OPERATIONS_TRANSPORT_NAVIGATION.md` | PARTIELLEMENT IMPLEMENTE (seule `date` est lue partout) |
| Fil d'Ariane | `FilAriane` + `arianeModule` : Accueil > module > reference > page | `ui/PageDetail.tsx`, `ui/pages.ts` | EXISTANT MAIS INCOMPLET (pas de niveau pilier) |
| Recherche globale | Fenetre Ctrl K, requetes `.or(ilike)` client sur quelques tables, 5 resultats par source | `Search/GlobalSearchModal.tsx` l. 60, `Search/recherche.ts` | EXISTANT MAIS INCOMPLET (pas de numero de fiche, ticket, facture, code-barres) |
| Notifications | Compteurs dans l'en-tete : validations (`rpc('mes_validations')`) et alertes ; la page `mes-validations` lit `notifications` (100 dernieres) | `Layout/TopBar.tsx` l. 102-180, `Notifications/MesValidationsView.tsx` l. 60-61 | EXISTANT MAIS INCOMPLET (pas de temps reel, pas de preferences) |
| Favoris, historique recent | Absents | aucune occurrence dans `src/` | MANQUANT |
| Espace de travail personnel | Onglet « Mon poste (contrats) » du tableau de bord pour le seul droit `mon-poste` ; « Mes validations » pour tous | `App.tsx` cas `dashboard`, `mes-validations` | PARTIELLEMENT IMPLEMENTE |
| Tiroir mobile | Menu en tiroir sous 1024 px, fermeture par fond, Echap, navigation | `Layout/Sidebar.tsx` | EXISTANT ET FONCTIONNEL |
| Site courant | Selecteur en pied de menu (`SiteContext`) | `Sidebar.tsx` | EXISTANT ET FONCTIONNEL |

Ecart a signaler a la coordination : D-139 annonce le retrait du menu de six entrees de materiel non choisi ; sur `ea79b53`, le tableau `MENU` liste encore `gps-tracking`, `fleet-intelligence`, `route-history`, `geofencing` sous Exploitation, alors que le commentaire de tete de `menu.ts` les dit retirees. A trancher par le groupe A (contradiction commentaire et code, ou branche D-139 non fusionnee).

## 2. Principes

1. **Un pilier = une question metier.** Le menu suit les questions et non les tables : « que se passe-t-il ? » (Pilotage), « que faisons-nous ? » (Operations), « avec quoi ? » (Flotte, Maintenance, Carburant), « combien ? » (Finance).
2. **Une adresse par objet et par geste** (doc 20) : toute fiche, tout formulaire, toute action metier a une URL partageable ; les modales ne servent qu'aux confirmations simples.
3. **Le travail vient a la personne** : l'espace « Mon travail » (doc 16) est la page d'arrivee de chaque profil ; le menu n'est qu'un second chemin.
4. **Le menu ne montre que ce que le droit permet** (`canAccessModule`, deja en place) et jamais une entree sans fonction reelle : un ecran « non repris » ou « plus tard » sort du menu et garde son adresse avec bandeau (`BandeauNonRepris`).
5. **Le contexte suit** : site, date, shift, camion et voyage se propagent dans l'adresse entre ecrans d'un meme pilier.
6. **Deux niveaux au plus dans le menu lateral** ; le troisieme niveau (sous-vues d'un module) passe par des onglets de page portes par l'adresse (`?onglet=`).

## 3. Piliers et menu principal

Dix piliers, dont deux transverses (Accueil, Administration). L'ordre suit les jalons (chaine J1 d'abord).

| # | Pilier | Segment d'URL | Entrees du menu lateral (niveau 2) | Profils principaux |
|---|---|---|---|---|
| 1 | Accueil | `/`, `/mon-travail` | Mon travail ; Tableau de bord ; Validations ; Notifications | Tous |
| 2 | Pilotage | `/pilotage` | Centre de commandement ; Centre de controle ; Rapports ; Analyses ; Cycles et attentes | DG, chef d'exploitation |
| 3 | Operations | `/operations` | Planification ; Postes ; Dispatch ; Voyages ; Kilometrage ; Pesee CBG ; Evenements terrain ; Anomalies et ecarts ; Journal ; Controles et clotures | Chef d'exploitation, dispatcher, agent de saisie |
| 4 | Flotte | `/flotte` | Engins ; Chauffeurs ; Habilitations ; Documents d'engins ; Appareils ; Pneus | Chef de parc |
| 5 | Maintenance | `/maintenance` | Immobilisations ; Interventions Neemba ; Ordres de travail ; Preventif | Chef de maintenance |
| 6 | Carburant | `/carburant` | Distribution ; Livraisons CBG ; Cuves et inventaires ; Analyse ; Anomalies | Logisticien carburant |
| 7 | Achats et stocks | `/achats` | Stocks ; Achats ; Fournisseurs ; Moyens generaux | Logisticien, finance |
| 8 | Contrats et finance | `/finance` | Contrats ; Engagements ; Comites ; Rapprochement mensuel ; Factures CBG ; Recouvrement ; Factures Neemba ; Evaluation Neemba ; Paiements ; Budgets ; Couts | Contract manager, comptable, DG |
| 9 | RH et HSE | `/rh-hse` | Employes ; Presences ; Controles avant depart ; Incidents ; Prevention | RH, HSE |
| 10 | Administration | `/admin` | Utilisateurs et droits ; Sites ; Shifts ; Infrastructures ; Referentiels ; Catalogue des fiches et cachets ; Appareils (enregistrement) ; Reglages ; Journal de connexion | Administrateur |

Correspondance avec les piliers fonctionnels du doc 08 (ajout de la relecture du 2026-11-23). Les deux documents ne se contredisent pas : le doc 08 decrit cinq piliers **fonctionnels** et un socle commun (proprietaires des donnees) ; le present document decrit dix piliers de **navigation** (entrees du menu). Correspondance :

| Pilier de navigation (doc 19) | Pilier fonctionnel (doc 08) |
|---|---|
| 1 Accueil | transverse : 4 Gouvernance et supervision (taches, notifications) |
| 2 Pilotage | 4 Gouvernance et supervision (centre de pilotage, centre de controle, rapports) ; 5 Intelligence et mobilite (cycles) |
| 3 Operations | 1 Exploitation et production |
| 4 Flotte | 2 Ressources et actifs ; appareils : 5 Intelligence et mobilite |
| 5 Maintenance | 2 Ressources et actifs |
| 6 Carburant | 2 Ressources et actifs |
| 7 Achats et stocks | 2 Ressources et actifs |
| 8 Contrats et finance | 3 Gestion et performance |
| 9 RH et HSE | 2 Ressources et actifs (personnes) ; 4 Gouvernance et supervision (HSE) |
| 10 Administration | Socle commun |

Changements par rapport au menu actuel :

| Changement | Avant (`menu.ts`) | Apres | Classe |
|---|---|---|---|
| Chaine transport | 7 entrees isolees + groupe Exploitation | Pilier Operations | FUSIONNER |
| Sites, Shifts, Infrastructures | Exploitation | Administration ; le dispatcher garde la lecture des shifts dans Postes | DEPLACER |
| Centre de pilotage, Centre des decisions, Reporting | Entrees de tete + groupe Reporting | Pilier Pilotage | FUSIONNER |
| Pneus | Entree isolee | Flotte | DEPLACER |
| Mes validations, Tableau de bord | Entrees de tete | Accueil | CONSERVER (regroupe) |
| « Mon poste (contrats) » | Onglet du tableau de bord | Espace contract manager de Mon travail | DEPLACER |
| Ecrans de materiel non choisi (GPS, intelligence, trajets, georeperage, IoT, jauges), Jumeau numerique, Paie | Menu ou adresse | Hors menu, adresse conservee avec bandeau | CONSERVER hors menu |

## 4. Arborescence (Mermaid)

```mermaid
flowchart LR
  R[SIGTB] --> A[Accueil]
  R --> P[Pilotage]
  R --> O[Operations]
  R --> F[Flotte]
  R --> M[Maintenance]
  R --> C[Carburant]
  R --> AS[Achats et stocks]
  R --> FI[Contrats et finance]
  R --> RH[RH et HSE]
  R --> AD[Administration]

  A --> A1[Mon travail]
  A --> A2[Tableau de bord]
  A --> A3[Validations]
  A --> A4[Notifications]

  P --> P1[Centre de commandement]
  P --> P2[Centre de controle]
  P --> P3[Rapports]
  P --> P4[Analyses]
  P --> P5[Cycles et attentes]

  O --> O1[Planification]
  O --> O2[Postes]
  O --> O3[Dispatch]
  O --> O4[Voyages]
  O --> O5[Kilometrage]
  O --> O6[Pesee CBG]
  O6 --> O61[Tickets]
  O6 --> O62[Releves CBG]
  O6 --> O63[Rapprochement]
  O --> O7[Evenements terrain]
  O --> O8[Anomalies et ecarts]
  O --> O9[Journal]
  O --> O10[Controles et clotures]

  F --> F1[Engins]
  F --> F2[Chauffeurs]
  F --> F3[Habilitations]
  F --> F4[Documents d'engins]
  F --> F5[Appareils]
  F --> F6[Pneus]

  M --> M1[Immobilisations]
  M --> M2[Interventions Neemba]
  M --> M3[Ordres de travail]
  M --> M4[Preventif]

  C --> C1[Distribution]
  C --> C2[Livraisons CBG]
  C --> C3[Cuves et inventaires]
  C --> C4[Analyse]
  C --> C5[Anomalies]

  AS --> AS1[Stocks]
  AS --> AS2[Achats]
  AS --> AS3[Fournisseurs]
  AS --> AS4[Moyens generaux]

  FI --> FI1[Contrats]
  FI --> FI2[Engagements]
  FI --> FI3[Comites]
  FI --> FI4[Rapprochement mensuel]
  FI --> FI5[Factures CBG]
  FI --> FI6[Recouvrement]
  FI --> FI7[Factures Neemba]
  FI --> FI8[Evaluation Neemba]
  FI --> FI9[Paiements]
  FI --> FI10[Budgets]
  FI --> FI11[Couts]

  RH --> RH1[Employes]
  RH --> RH2[Presences]
  RH --> RH3[Controles avant depart]
  RH --> RH4[Incidents]
  RH --> RH5[Prevention]

  AD --> AD1[Utilisateurs et droits]
  AD --> AD2[Sites]
  AD --> AD3[Shifts]
  AD --> AD4[Infrastructures]
  AD --> AD5[Referentiels]
  AD --> AD6[Catalogue des fiches]
  AD --> AD7[Reglages]
```

Structure d'une page objet, identique dans tous les modules :

```mermaid
flowchart TB
  L["Liste /pilier/module"] -->|clic sur une ligne| D["Fiche /pilier/module/:id"]
  L -->|Nouveau| N["/pilier/module/nouveau"]
  D -->|Modifier| E["/pilier/module/:id/modifier"]
  D -->|Action metier| X["/pilier/module/:id/:action"]
  D -->|Onglet| H["?onglet=historique, pieces, relations"]
  N -->|Enregistre| D
  E -->|Enregistre| D
  X -->|Confirme| D
```

## 5. Cadre de l'application (desktop)

```
+---------------------------------------------------------------------------------------------+
| SIGTB | Operations > Voyages > VYG-EXEMPLE    [Rechercher  Ctrl K]  Site v  Shift  (V 3) (A 2) (?) (Moi) |
+-------------+-------------------------------------------------------------------------------+
| MENU        | Bandeau d'etat (hors ligne, nouvelle version, saisies non confirmees)          |
| Accueil   v +-------------------------------------------------------------------------------+
|  Mon travail|                                                                               |
|  Tableau    |   ZONE DE TRAVAIL (page routee)                                               |
| Pilotage  > |                                                                               |
| Operations v|                                                                               |
|  Planif.    |                                                                               |
|  Dispatch   |                                                                               |
|  Voyages    |                                                                               |
| ...         |                                                                               |
| FAVORIS     |                                                                               |
| RECENTS     |                                                                               |
+-------------+-------------------------------------------------------------------------------+
```

### 5.1 Navigation laterale

- Largeur 280 px (actuelle `w-[17.5rem]`), repliable en rail d'icones de 64 px au-dessus de 1280 px ; etat memorise par poste (`localStorage`, lecture protegee, repli sur deplie).
- Niveau 1 = piliers (icone et libelle) ; niveau 2 = modules. Sur tablette, un seul pilier deplie a la fois ; sur desktop, plusieurs (comportement actuel `ouverts`).
- Sections en bas du menu : **Favoris** (5 visibles) et **Recents** (5 derniers objets ouverts), puis le selecteur de site sous 1024 px (au-dessus, il passe dans l'en-tete).
- Compteurs sur les entrees qui portent du travail : Validations (a traiter), Centre de controle (dossiers critiques ouverts), Pesee CBG (anomalies a decider). Un compteur montre son heure de lecture au survol ; aucun compteur sans source.
- Tiroir sous 1024 px (actuel) ; sur smartphone, barre d'onglets basse en plus (doc 21).

### 5.2 En-tete

De gauche a droite : bouton menu (sous 1024 px) ; fil d'Ariane ; recherche globale ; selecteur de site (deplace du pied de menu vers l'en-tete au-dessus de 1024 px, car il change la portee de tout l'ecran) ; shift courant (deja present, `libelleShiftCourant`) ; Validations ; Alertes ; Aide contextuelle (`adresseAide`, deja present) ; menu utilisateur (securite du compte, langue, deconnexion).

### 5.3 Fil d'Ariane

Forme : `Pilier > Module > Reference > Geste`, par exemple `Maintenance > Ordres de travail > OT-EXEMPLE > Cloturer`. Chaque niveau sauf le dernier est un lien ; le lien du module rouvre la liste avec ses filtres memorises (`routeListe`, deja en place). Sur smartphone, seul le parent immediat est affiche (« < Ordres de travail »). Construit a partir du catalogue des routes (doc 20) et non a la main : `arianeModule(vue, module, ...)` est remplace par `ariane(route, reference?)` qui lit pilier et module dans la table des routes.

### 5.4 Recherche globale

| Aspect | Specification |
|---|---|
| Ouverture | Ctrl K ou Cmd K (actuel), champ de l'en-tete, loupe sur smartphone |
| Portee | Engin (immatriculation, code parc), chauffeur (nom, matricule), voyage (`VYG-...`), fiche (numero, code-barres scanne), ticket CBG, facture et avoir (`AV-AAAA-NNNN`), ordre de travail, immobilisation, contrat, fournisseur, document officiel (`<CODE>-AAAA-NNNNN`) ; pages et actions du menu (« declarer une immobilisation ») |
| Saut direct | Un motif reconnu (`VYG-`, `AV-`, `<CODE>-AAAA-NNNNN`, code-barres) avec une seule correspondance ouvre directement la fiche |
| Execution | Cote serveur : une fonction de recherche en SECURITY INVOKER (RLS du lecteur) remplace les requetes multiples du client. Contrat a specifier par le groupe F |
| Resultats | Groupes par type, 5 par groupe ; Entree ouvre le premier ; chaque resultat montre reference, libelle, badge de statut et site |
| Hors ligne | Pages, favoris, recents et objets en cache de lecture seulement (doc 22), mention « resultats hors ligne partiels » |

### 5.5 Notifications

- Deux compteurs distincts dans l'en-tete, deja presents : **Validations** (travail qui attend ma decision, source `mes_validations`) et **Alertes** (evenements, source Centre de controle D-160). Ne jamais les fusionner : l'un est une file de travail, l'autre une information.
- Panneau deroulant : 10 dernieres notifications, lien « Tout voir » vers `/notifications`. Le marquage « lu » passe par une fonction serveur.
- Temps reel : `deploy/vps/sigtb.caddy` repond 404 sur `/realtime/*` ; un abonnement Realtime exige donc d'exposer ce chemin sur le serveur web partage (procedure D-069 reponse 2 ; decision N3, avec le groupe F). Par defaut : lecture toutes les 60 s et au retour du focus, heure de derniere lecture affichee.
- Preferences (`/mon-compte/notifications`) : type, gravite minimale ; les notifications critiques ne sont pas desactivables.
- Notifications systeme (Web Push) : doc 22 section 7.

### 5.6 Favoris

- Etoile dans l'en-tete de toute fiche et de toute liste filtree (une liste filtree enregistree = « vue enregistree », capacite transverse D-077).
- Stockage serveur recommande (table `favoris_utilisateur` : utilisateur, route, libelle, ordre ; RLS proprietaire ; ecriture par fonction), pour suivre la personne d'un poste a l'autre. Repli : `localStorage`. Decision N2.
- Affichage : section Favoris du menu et bloc « Mes raccourcis » de Mon travail.

### 5.7 Historique recent

- 20 dernieres fiches ouvertes par utilisateur, en `localStorage` (cle par utilisateur) : route, reference, libelle lus a l'ouverture ; aucune autre donnee.
- Affichage : section Recents du menu (5), recherche globale a vide (10).
- Effacement a la deconnexion (postes partages en salle de controle).

### 5.8 Espaces de travail

Un espace = page d'accueil par profil (doc 16), composee de blocs standard : taches, validations, alertes, echeances, actions rapides, raccourcis. Route unique `/mon-travail` ; le contenu depend du role (`profiles.role`) et des droits ; un compte a plusieurs casquettes choisit l'espace par onglet (`/mon-travail?espace=maintenance`). Page d'arrivee apres connexion : `/mon-travail`, sauf adresse demandee avant connexion (doc 20 section 2).

## 6. Regles de comportement communes

| Regle | Detail |
|---|---|
| Retour | Le bouton « Retour » d'une page va au parent logique (fiche vers liste, action vers fiche) et non `history.back()`, pour qu'un acces direct ait un retour sense. Le bouton du navigateur reste l'historique reel |
| Defilement | Haut de page a chaque changement de route (actuel, `cleRoute`) ; position restauree au retour vers une liste (a ajouter) |
| Titre du navigateur | `Reference · Module · SIGTB` (a ajouter : aujourd'hui fixe dans `index.html`) |
| Focus | Apres navigation, focus sur le `h1` de la page (lecteur d'ecran) |
| Annonce | Message de confirmation apres creation ou action (`poserAnnonce`, actuel), en bandeau de succes sur la page suivante, annonce `role="status"` |
| Raccourcis clavier | Ctrl K recherche ; `g` puis lettre pour un pilier (`g o` Operations, `g f` Flotte) ; `n` nouveau sur une liste ; Echap ferme un panneau ; `?` affiche la liste |

## 7. Decisions a demander au proprietaire

| N° | Question | Option par defaut | Consequence |
|---|---|---|---|
| N1 | Validez-vous les dix piliers et le deplacement de Sites, Shifts et Infrastructures en Administration ? | Oui | Le dispatcher garde la lecture des shifts dans Postes |
| N2 | Favoris stockes cote serveur (suivent la personne) ou sur le poste ? | Serveur | Une table et une fonction (migration additive) |
| N3 | Exposer `/realtime/*` sur le serveur web partage (notifications et Command Center en temps reel) ? | Non ; lecture periodique de 60 s | Une alerte peut mettre jusqu'a 60 s a s'afficher |
