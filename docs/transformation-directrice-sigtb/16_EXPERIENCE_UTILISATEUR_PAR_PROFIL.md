# 16. Experience utilisateur par profil

Groupe E. Base : commit `ea79b53`. Ce document fixe, pour chaque profil reel, l'espace de travail personnel (`/mon-travail`, doc 19 section 5.8), les parcours quotidiens et l'appareil principal. Les heures citees sont des reperes de deroulement, pas des horaires reels de l'exploitation (a confirmer avec les acteurs pendant la recette J1).

## 1. Profils et roles techniques

Roles constates dans les migrations (`user_role` : `admin`, `director`, `operations_manager`, `fleet_manager`, `maintenance_chief`, `logistician`, `accountant`, `driver` (base de reference l. 153 a 162) et `contract_manager` (`20261110230000`). Erratum de la relecture du 2026-11-23 : `manager`, `dispatcher`, `mechanic` ne sont pas des valeurs de l'enum mais d'anciens libelles de `role_permissions`, recopies vers director, operations_manager et fleet_manager, maintenance_chief par `20261108100000` (D-010, D-012, D-026)). Production au 2026-11-22 : 7 comptes reels (admin, DG, contract manager, 4 postes), 1 site (D-190).

| Profil | Role technique | Appareil principal | Appareil secondaire | Frequence | Jalon |
|---|---|---|---|---|---|
| Directeur general (DG) | `director` | Desktop (bureau), grand ecran | Smartphone (consultation, visas) | Plusieurs fois par jour, courtes | J1 (signature facture), J3 |
| Chef d'exploitation | `operations_manager` | Desktop ou portable en salle de controle | Tablette sur le terrain | Toute la journee | J1 |
| Dispatcher | `fleet_manager` ou `operations_manager` (D-012 ; aucun role `dispatcher` dans l'enum) | Desktop, double ecran recommande | Tablette | Par shift, en continu | J1 |
| Chef de parc | `fleet_manager` | Desktop | Tablette (tour du parc, enregistrement des tablettes) | Quotidien | J1, J2 |
| Chef de maintenance | `maintenance_chief` (et `mechanic`) | Tablette en atelier | Desktop (ordres, preventif) | Quotidien | J2 |
| Logisticien, carburant | `logistician` | Desktop (bureau carburant) | Tablette a la cuve | Quotidien | J2 |
| Contract manager, finance | `contract_manager`, `accountant` | Desktop | aucun | Quotidien, pics en fin de mois | J1 (rapprochement, facture), J2 |
| Agent de saisie (postes) | A confirmer : aucun role dedie dans l'enum ; les 4 comptes « postes » ont un role a lire en base | Desktop ou tablette au bureau de site | Scanner de code-barres (douchette USB, emule un clavier) | Par shift | J1 |
| Chauffeur | Aucun compte : tablette du camion + code chauffeur a 6 chiffres (D-157) | Tablette Android dans le camion, application native SIGTB Terrain | aucun | Par shift | J1 (declarations), extensions GPS |
| Neemba (loueur), CBG (client) | Aucun aujourd'hui ; portail sur declencheur (accord du partenaire et test d'isolation RLS vert, CLAUDE.md section 9) | Desktop | | Mensuel | J4 |
| Administrateur | `admin` | Desktop | | Ponctuel | Socle |

## 2. Structure commune de l'espace « Mon travail »

Six blocs standard, ordonnes de haut en bas par urgence. Chaque profil choisit les blocs actifs dans la limite de ses droits ; l'ordre est fixe pour que tout le monde lise la page de la meme facon.

| Bloc | Contenu | Source (existante ou a creer) | Regle |
|---|---|---|---|
| 1. Alertes critiques | Dossiers `elevee` et `critique` de mon perimetre non acquittes | `dossiers_controle` (D-160) | Bandeau persistant ; acquitter = page d'action |
| 2. A valider | Objets qui attendent ma decision (separation des taches) | `rpc('mes_validations')` (existant) | Chaque ligne : objet, auteur, age, bouton « Ouvrir » vers `/.../:id/valider` |
| 3. Mes taches | Objets dont je suis l'auteur ou l'affecte et qui attendent mon action (a corriger, a saisir, a cloturer) | A creer : fonction `mes_taches()` agregeant les etats « a l'auteur » par module | Tri par echeance puis anciennete |
| 4. Echeances | Documents d'engins, habilitations, preventif, factures, contrats qui arrivent a echeance dans N jours | Tables existantes (`vehicle_documents`, habilitations, plans preventifs, factures) ; agregat a creer | N parametrable par profil (defaut 30 j) |
| 5. Indicateurs du jour | 3 a 4 tuiles KPI propres au profil, avec mention (periode, source, fiabilite, heure) | Vues existantes (`v_production_tonnage`, cycles, etc.) | Clic = liste filtree ; pas de tuile sans source |
| 6. Actions rapides et raccourcis | 4 a 6 boutons vers des routes `nouveau` ou d'action ; favoris (doc 19) | Table des routes | Une action rapide ouvre une page, jamais une modale |

Etat vide de chaque bloc : phrase explicite (« Aucune validation en attente. Derniere lecture 07:42 »), jamais un bloc vide muet.

## 3. Profils

### 3.1 Directeur general

- **Mission dans SIGTB** : savoir si la journee et le mois sont tenus ; signer les factures CBG (seul role autorise, D-029) ; viser les documents officiels (visa du chef du module puis DG) ; arbitrer.
- **Appareil** : desktop au bureau ; smartphone pour consulter et viser. Le visa sur smartphone est permis (page d'action en lecture claire, motif court), la signature de facture aussi si `mfa_exige` le permet (code TOTP).

| Bloc | Contenu specifique |
|---|---|
| Alertes critiques | Accidents, immobilisations longues, ecarts de pesee hors seuil, factures echues |
| A valider | Factures a signer, documents officiels a viser, delegations a approuver |
| Mes taches | Comites a tenir, decisions demandees par le Centre de controle |
| Echeances | Contrats et avenants, factures CBG a echeance |
| Indicateurs | Tonnage du jour (retenu / provisoire, en deux colonnes D-149), voyages livres contre plan, disponibilite des engins, encours client |
| Actions rapides | Centre de commandement, Factures a signer, Rapport journalier, Etat mensuel |

Parcours quotidiens :

| Moment | Parcours | Routes |
|---|---|---|
| Debut de journee | Lit Mon travail sur smartphone : alertes de la nuit, tonnage du shift de nuit | `/mon-travail`, `/pilotage/commandement` |
| Matin | Ouvre le rapport journalier de la veille, vise le document officiel | `/pilotage/rapports/journalier?date=`, `/pilotage/documents/:id/viser` |
| Dans la journee | Recoit une alerte critique, ouvre le dossier, affecte au chef d'exploitation | `/pilotage/controle/:id/affecter` |
| Fin de mois | Controle la facture issue du rapprochement (chaque ligne remonte aux voyages et tickets), signe | `/finance/factures/:id`, `/finance/factures/:id/signer` |

### 3.2 Chef d'exploitation

- **Mission** : tenir le plan de production ; superviser postes, dispatch, voyages, pesee ; qualifier les evenements terrain ; cloturer les postes et la journee.
- **Appareil** : desktop ou portable en salle de controle (ecran large, Command Center ouvert en permanence) ; tablette pour le terrain.

| Bloc | Contenu specifique |
|---|---|
| Alertes critiques | Evenements terrain a qualifier (panne, accident), camions en attente au-dela du seuil, tablettes muettes |
| A valider | Distances a valider, fiches a controler, anomalies de pesee a decider, remises en service |
| Mes taches | Postes a ouvrir et a cloturer, objectifs du lendemain a definir, controles de cloture en ecart |
| Echeances | Habilitations chauffeurs, fermetures d'infrastructure programmees |
| Indicateurs | Voyages livres / plan du shift, temps de cycle moyen (avec fiabilite), engins disponibles, ecarts net SIGTB / net CBG |
| Actions rapides | Ouvrir un poste, Dispatch du shift, Definir l'objectif, Journal du jour, Controles et clotures |

Parcours :

| Moment | Parcours | Routes |
|---|---|---|
| Veille | Definit l'objectif du lendemain par site et shift | `/operations/planification/nouveau` |
| Prise de shift | Ouvre le poste, verifie les engins disponibles et les immobilisations en cours | `/operations/postes/:id/ouvrir`, `/maintenance/immobilisations?statut=en_cours` |
| Pendant le shift | Suit la console de dispatch et le journal ; qualifie un evenement terrain | `/operations/dispatch`, `/operations/evenements/:id/qualifier` |
| Fin de shift | Controle les fiches retournees, valide les distances, cloture le poste | `/operations/fiches/:id/controler`, `/operations/kilometrage/:voyage/valider`, `/operations/postes/:id/cloturer` |
| Fin de journee | Controles et clotures : tout ecart est explique ou laisse ouvert avec motif | `/operations/controles` |

### 3.3 Dispatcher

- **Mission** : affecter chaque voyage (camion, chauffeur, engin de chargement) ; suivre l'avancement ; reagir aux suspensions.
- **Appareil** : desktop, double ecran recommande (console de dispatch a gauche, fiche du voyage a droite). La console est la seule page dense autorisee (doc 24).

| Bloc | Contenu specifique |
|---|---|
| Alertes critiques | Voyages suspendus, camions sans chauffeur, chargeuse immobilisee |
| A valider | Aucun en principe (le dispatcher decide, il ne valide pas) |
| Mes taches | Voyages du shift non affectes, affectations a reprendre apres suspension |
| Echeances | Fin de shift (compte a rebours), fermetures d'infrastructure |
| Indicateurs | Voyages affectes / plan, file d'attente au chargement, camions disponibles |
| Actions rapides | Console du shift, Nouveau voyage, Plan de shift |

Parcours : prise du shift (`/operations/dispatch?date=&shift=`) ; affectation voyage par voyage avec recommandation deterministe affichee et decision humaine (`/operations/dispatch/affecter?voyage=`) ; suspension et reprise (`/operations/voyages/:id/suspendre`, `/reprendre`) ; passation au shift suivant (journal).

### 3.4 Chef de parc

- **Mission** : tenir le referentiel des engins et chauffeurs, documents et habilitations a jour ; enregistrer les tablettes (invitation D-152) ; saisir les codes chauffeurs (D-157) ; tare de reference.
- **Appareil** : desktop ; tablette pour le tour du parc et l'enregistrement des tablettes (scan du QR d'invitation par la tablette du camion).

| Bloc | Contenu specifique |
|---|---|
| Alertes critiques | Documents d'engin echus (engin non autorise), tablette revoquee ou muette |
| A valider | Habilitations, tares de reference proposees |
| Mes taches | Engins sans tablette associee, chauffeurs sans code, notes D-151 non signees |
| Echeances | Assurances, visites techniques, permis, habilitations a 30 j |
| Indicateurs | Engins par statut, tablettes actives / associees, documents a jour (%) |
| Actions rapides | Nouvel engin, Inviter une tablette, Code chauffeur, Nouveau document |

Parcours : revue des echeances (`/mon-travail`), mise a jour d'un document avec piece (`/flotte/documents/nouveau`), enregistrement d'une tablette (`/flotte/appareils/inviter` puis association), code chauffeur (`/flotte/chauffeurs/:id/code-tablette`).

### 3.5 Chef de maintenance

- **Mission** : declarer et suivre les immobilisations, piloter les interventions Neemba (location avec maintenance au contrat), ordres de travail internes, preventif, pneus (a la charge de KOGON).
- **Appareil** : tablette en atelier (photos, saisie au pied de l'engin) ; desktop pour la planification.

| Bloc | Contenu specifique |
|---|---|
| Alertes critiques | Immobilisations au-dela du delai contractuel Neemba, panne declaree par un chauffeur |
| A valider | Remises en service (validees par une autre personne que le declarant), ordres a cloturer |
| Mes taches | Interventions Neemba a relancer, ordres en cours, plans preventifs dus |
| Echeances | Preventif a 7 j, pneus a controler |
| Indicateurs | Engins immobilises (nombre, duree cumulee, imputation), disponibilite, interventions en retard |
| Actions rapides | Declarer une immobilisation, Demande Neemba, Nouvel ordre, Monter un pneu |

Parcours : panne signalee depuis la tablette du chauffeur (evenement D-159) -> qualification -> immobilisation (`/maintenance/immobilisations/nouveau?depuis=`) -> demande Neemba (`/:id/demande-neemba`) -> suivi -> remise en service (`/:id/remise-service`) par une autre personne.

### 3.6 Logisticien, carburant

- **Mission** : receptions CBG (carburant fourni par CBG), distribution aux engins, inventaires de cuve, anomalies ; stocks et achats.
- **Appareil** : desktop au bureau ; tablette a la cuve pour la saisie des pleins et le releve des jauges (fiche FC, saisie hors ligne autorisee par la liste blanche).

| Bloc | Contenu specifique |
|---|---|
| Alertes critiques | Ecart d'inventaire hors tolerance, consommation anormale |
| A valider | Fiches FC a controler, receptions a confirmer |
| Mes taches | Livraisons CBG sans piece, inventaire du jour, demandes d'approvisionnement |
| Echeances | Inventaire periodique, factures carburant CBG |
| Indicateurs | Stock par cuve (avec heure du dernier inventaire), litres distribues du jour, consommation par engin |
| Actions rapides | Saisir un plein, Nouvelle livraison, Nouvel inventaire, Demande d'achat |

### 3.7 Contract manager et finance

- **Mission** : dossier contractuel (tarifs par engin, unite parametrable D-033), engagements, rapprochement mensuel, factures CBG (preparation ; signature par le DG), recouvrement, controle des factures Neemba, paiements fournisseurs.
- **Appareil** : desktop exclusivement (tableaux larges, imports CSV, impressions).

| Bloc | Contenu specifique |
|---|---|
| Alertes critiques | Factures echues non encaissees, facture Neemba en ecart |
| A valider | Rapprochements a controler, factures Neemba a valider, paiements a approuver |
| Mes taches | Releve CBG du mois a importer, lignes de rapprochement en ecart, relances a envoyer |
| Echeances | Fin de periode de facturation, echeances clients et fournisseurs, avenants |
| Indicateurs | Tonnage retenu du mois / engage, montant facturable, encours, ecart Neemba chiffre |
| Actions rapides | Importer le releve CBG, Nouveau rapprochement, Preparer la facture, Controler une facture Neemba |

Parcours de fin de mois (J1) :

| Etape | Route |
|---|---|
| Importer le releve CBG (assistant, empreinte anti doublon) | `/operations/pesee/releves/import` |
| Rapprocher releve CBG et releves KOGON ; decider les anomalies | `/operations/pesee/rapprochement?periode=`, `/operations/pesee/anomalies/:id/decider` |
| Creer et controler le rapprochement mensuel | `/finance/rapprochements/nouveau?periode=`, `/:id/controler` |
| Preparer la facture (numerotee a l'emission) | `/finance/factures/nouveau?rapprochement=`, `/:id/emettre` |
| Transmettre au DG pour signature | notification -> DG `/finance/factures/:id/signer` |
| Suivre l'encaissement | `/finance/recouvrement/:id/encaisser` |

### 3.8 Agent de saisie

- **Mission** : imprimer les fiches vierges ou preremplies (numero unique et code-barres), les remettre, les saisir au retour avec scan, soumettre ; corriger ce qui est renvoye. Il ne valide jamais sa propre saisie (D-138 a D-180 : quatre gestes, validation par une autre personne).
- **Appareil** : desktop ou tablette au bureau de site ; douchette code-barres (emule un clavier : aucun pilote, aucune dependance).
- **Exigence d'ergonomie** : saisie au clavier sans souris (tabulation logique, Entree passe a la ligne suivante, raccourci de validation de ligne), scan qui ouvre directement la fiche, brouillon local permanent, tolerance aux coupures (operation filee si la fonction est en liste blanche).

| Bloc | Contenu specifique |
|---|---|
| Alertes critiques | Saisies hors ligne refusees ou a arbitrer (`OfflineIndicator`) |
| A valider | Aucun |
| Mes taches | Fiches retournees a saisir, fiches renvoyees pour correction, fiches a imprimer pour le shift suivant |
| Echeances | Fin de shift |
| Indicateurs | Fiches saisies / retournees du jour, saisies non confirmees |
| Actions rapides | Scanner une fiche, Imprimer les fiches du shift, Mes brouillons |

Parcours : scanner le code-barres d'une fiche retournee (recherche globale, saut direct) -> `/operations/fiches/:id/saisir-ligne` -> `/terminer-saisie` -> `/soumettre` ; correction d'une fiche renvoyee depuis Mes taches.

### 3.9 Chauffeur (tablette du camion)

- **Mission** : ouvrir son service (nom choisi parmi les chauffeurs affectes au camion, code a 6 chiffres, D-157) ; declarer panne, accident, anomalie, probleme de chargement, pause, arrivee, avec photo (D-159) ; la position est collectee en arriere-plan seulement si la politique D-151 est satisfaite.
- **Appareil** : tablette Android fixee dans la cabine, alimentee par le camion, application native SIGTB Terrain (`android/`, D-153). Pas de navigateur, pas de compte e-mail.
- **Exigences** : gros boutons (48 px minimum, ecran actuel `GrosBouton`), texte 18 px et plus, contraste fort en plein soleil, une action par ecran, aucune saisie de texte obligatoire (observation libre facultative), fonctionnement hors ligne complet, etat de synchronisation toujours visible et honnete (« en attente », « confirmee par le serveur », jamais « synchronise » sans accuse). Icone et libelle sur chaque bouton (lecture difficile possible : la langue et l'assistance vocale sont des extensions sur demande exprimee pendant la recette, CLAUDE.md section 9).

Ecrans (existants dans `android/app/src/main/java/gn/sigtb/terrain/ui/Ecrans.kt`) : enregistrement, accueil, connexion du chauffeur, declarer, diagnostic, parametres (technicien). Cible : doc 23 et maquette doc 24.

### 3.10 Neemba et CBG en lecture

- **Statut** : extension J4 sur declencheur (accord du partenaire et test d'isolation RLS vert). Rien n'est construit avant.
- **Cible si declenchee** : portail en lecture seule, perimetre limite a leurs objets.

| Partenaire | Ce qu'il verrait | Ce qu'il pourrait faire |
|---|---|---|
| Neemba | Immobilisations et interventions de ses engins, pointages et heures retenues, controle de ses factures (ecarts) | Prendre en charge une intervention, deposer un justificatif, contester une ligne (motif) |
| CBG | Voyages livres et tonnage retenu de la periode, factures emises, rapprochement de pesee | Accuser reception d'une facture, signaler une contestation |

Appareil : desktop. Pas d'espace Mon travail complet : une page d'accueil partenaire (factures, ecarts, contestations).

### 3.11 Administrateur

Mon travail limite a : comptes en attente, appareils en attente d'activation, delegations a echeance, journal de connexion anormal, sante des services (version deployee, derniere sauvegarde connue si exposee). Desktop.

## 4. Matrice profil x appareil x pilier (lecture / ecriture principale)

| Profil | Accueil | Pilotage | Operations | Flotte | Maintenance | Carburant | Achats | Finance | RH-HSE | Admin |
|---|---|---|---|---|---|---|---|---|---|---|
| DG | E | E | L | L | L | L | L | E (signature) | L | |
| Chef d'exploitation | E | E | E | L | L | L | | L | E (controles, incidents) | L (sites, shifts) |
| Dispatcher | E | L | E (dispatch, voyages) | L | L | | | | L | |
| Chef de parc | E | | L | E | L | | | | | E (appareils) |
| Chef de maintenance | E | | L | L (pneus E) | E | | E (demandes) | | | |
| Logisticien | E | | L | L | | E | E | | | |
| Contract manager, finance | E | L | L (pesee E) | | | L | L | E | | |
| Agent de saisie | E | | E (fiches) | | | E (FC) | | | | |
| Chauffeur | tablette seulement : service, declarations | | | | | | | | | |

E = ecriture principale, L = lecture. Les droits reels restent ceux de `role_permissions` et `droits_utilisateur` (D-012, D-036) ; cette matrice decrit l'usage attendu, a confronter a la matrice des droits par le groupe D (doc 09 a 12).

## 5. Decisions a demander au proprietaire

| N° | Question | Option par defaut | Consequence |
|---|---|---|---|
| U1 | Quel role technique pour les agents de saisie (aucun role dedie dans l'enum) ? | Creer un role `agent_saisie` (migration additive) aux droits limites aux fiches et pleins | Separation des taches lisible ; sinon les postes gardent un role plus large |
| U2 | Le DG peut-il signer une facture depuis un smartphone ? | Oui, avec code TOTP si `mfa_exige` est active | Signature possible en deplacement |
| U3 | Fournir une douchette code-barres par bureau de site ? | Oui (materiel standard USB, aucun logiciel) | Saisie des fiches plus rapide et sans erreur de numero |
