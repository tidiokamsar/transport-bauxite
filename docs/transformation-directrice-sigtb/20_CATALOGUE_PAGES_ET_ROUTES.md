# 20. Catalogue des pages et des routes

Groupe E. Base : commit `ea79b53`. Decision ferme du proprietaire : les operations metier sont des pages dediees avec route (liste, nouveau, fiche, edition, controle, validation, historique) ; les modales sont reservees aux confirmations simples.

## 1. Point de depart reel

La decision n'est pas a partir de zero : D-090 (2026-11-17) a deja installe un routeur par adresse et une bibliotheque de pages.

| Mesure sur `ea79b53` | Valeur | Preuve |
|---|---|---|
| Fichiers qui lisent la route (`useRoute`) | 52 | `grep -rl useRoute src` |
| Fichiers qui naviguent (`naviguer(`) | 27 | idem |
| Fichiers qui construisent des adresses (`routeDetail`, `routeListe`, `routeModifier`, `routeNouveau`, `routeAction`) | 125 | idem |
| Modules sur `PageListe` | 32 | imports `ui/PageListe` |
| Imports de `PageDetail` / `PageFormulaire` / `PageAction` | 50 / 48 / 36 | imports `ui/` |
| Fenetres modales metier restantes (`<Fenetre`) | 14 fichiers : `Dispatch/DispatchView`, `FenetreDecision`, `FenetresShift`, `FenetreSuspension`, `PanneauShift` (mode page via `FenetreEnPage`), `Contrats/ComitesView`, `Documents/VehicleDocumentModal`, `HR/PayrollModal`, `HR/PayrollDetailsModal`, `Settings/AdminSettingsView`, `Settings/UserModal`, `Tracking/LiveMapView`, `Tracking/VehicleDetailModal`, `Trips/NouveauVoyage` | `grep -rln "<Fenetre" src/components` |
| Confirmations par `window.confirm` | 13 occurrences | `grep window.confirm` |
| Adresses `#/` dans les tests E2E | 88 lignes | `grep "#/" e2e/*.ts` |

Conclusion : la decision du proprietaire est aux trois quarts appliquee sur la structure (liste, nouveau, fiche, modifier, action), mais avec des **adresses plates et en partie anglaises** (`#/vehicles/<id>`, `#/invoices/<id>/signer`). Le travail restant est (1) la hierarchie francaise par pilier, (2) une table declarative des routes avec droits et gardes, (3) la conversion des 14 fenetres metier restantes, (4) le remplacement de `window.confirm` par une boite de confirmation du design system (doc 18).

## 2. Comportements communs a toute route

Definis une fois ; chaque ligne des tableaux suivants n'indique que ses exceptions.

### 2.1 Gabarit d'adresse

| Geste | Gabarit | Page standard | Composant commun actuel |
|---|---|---|---|
| Liste | `/pilier/module` (+ `?q=&f.statut=&tri=&page=&taille=`) | Liste | `PageListe` (CONSERVER) |
| Creation | `/pilier/module/nouveau` (+ `?depuis=<route>` pour le pre-remplissage) | Formulaire | `PageFormulaire` (CONSERVER) |
| Fiche | `/pilier/module/:id` (+ `?onglet=`) | Fiche | `PageDetail` (REFACTORISER : en-tete de synthese, doc 18 et 24) |
| Edition | `/pilier/module/:id/modifier` | Formulaire | `PageFormulaire` |
| Action metier | `/pilier/module/:id/:action` (verbes a l'infinitif : `valider`, `rejeter`, `cloturer`, `suspendre`, `reprendre`, `annuler`, `rectifier`, `imprimer`) | Action | `PageAction` (CONSERVER) |
| Controle | `/pilier/module/:id/controler` | Action avec comparaison cote a cote | `PageAction` + bloc ecarts (CREER) |
| Validation | `/pilier/module/:id/valider` | Action avec motif et separation des taches | `PageAction` |
| Historique | `/pilier/module/:id?onglet=historique` (onglet, pas une page) | Onglet de fiche | `Historique` (CONSERVER) |
| Pieces | `/pilier/module/:id?onglet=pieces` | Onglet | `OngletPieces` (CONSERVER) |
| Impression | `/pilier/module/:id/imprimer` | Apercu imprimable | `DocumentImprimable` (CONSERVER) |

Segments reserves (jamais un identifiant) : `nouveau`, `modifier`, `import`, `export`, `parametres`, `tableau-de-bord`. Les identifiants sont des UUID (`identifiantSur`, actuel) ; une reference lisible (`VYG-...`) dans l'adresse est resolue en UUID par la page puis l'adresse est remplacee (`remplacer: true`).

### 2.2 Acces direct (adresse collee, lien, favori, rechargement)

| Situation | Comportement |
|---|---|
| Non connecte | Page de connexion ; l'adresse demandee est conservee et rouverte apres connexion et, le cas echeant, apres le code TOTP (comportement actuel du fragment a conserver en mode historique) |
| Droit de lecture absent | Page « Acces non autorise » : module, droit requis, qui contacter ; aucune requete de donnees lancee. Jamais de redirection silencieuse vers l'accueil |
| Droit d'ecriture absent sur `nouveau`, `modifier` ou une action | Meme page, avec lien vers la fiche en lecture |
| Objet inexistant **ou** hors perimetre (RLS) | « Introuvable ou hors de votre perimetre » (les deux cas ne sont pas distingues, pour ne rien reveler) ; lien vers la liste |
| Action impossible dans l'etat courant | Page d'action en lecture seule : « Action non disponible : l'objet est a l'etat X », lien vers la fiche. Le serveur reste juge (la fonction refuserait) |
| Identifiant mal forme | Meme message qu'introuvable, sans requete |
| Hors ligne | Liste et fiche : derniere copie de lecture si elle existe, avec mention « Copie du JJ/MM HH:MM, hors ligne » (doc 22) ; formulaire d'une operation autorisee hors ligne : saisie filee ; sinon « Necessite une connexion » |
| Ancienne adresse (`#/vehicles/<id>`, alias D-139) | Redirection par remplacement vers la nouvelle (table `ANCIENNES_VUES` etendue) ; jamais de page blanche |

### 2.3 Retour arriere

- Bouton « Retour » de la page : parent logique (action -> fiche, fiche -> liste avec filtres memorises, liste -> pilier). Il ne depend pas de l'historique : un acces direct a un retour sense.
- Bouton du navigateur : historique reel. Les changements de filtres, d'onglet et de pagination **remplacent** l'entree (pas d'empilement), comme aujourd'hui (`remplacer: true`).
- Apres enregistrement (creation, edition, action) : remplacement de l'entree du formulaire par la fiche, pour que « precedent » ne rouvre pas un formulaire deja soumis.

### 2.4 Changements non enregistres

| Cas | Comportement |
|---|---|
| Formulaire ou action modifie, navigation interne (menu, lien, retour, autre route) | Garde du routeur : boite de confirmation du design system « Quitter sans enregistrer ? Les modifications seront perdues. [Rester] [Quitter] ». Aujourd'hui : `window.confirm` dans `PageFormulaire` sur le seul bouton Retour (l. 76), pas sur le menu ni sur le bouton du navigateur : **a corriger** |
| Fermeture de l'onglet, rechargement | `beforeunload` (actuel, `PageFormulaire` l. 68-72) |
| Bouton precedent du navigateur | En mode fragment, `hashchange` n'est pas annulable : la garde remet l'adresse precedente puis demande confirmation. En mode historique, meme mecanisme sur `popstate` |
| Formulaires longs (saisie de fiche FR, FP, FC, facture, contrat, inventaire) | Brouillon automatique local (IndexedDB, doc 22) toutes les 10 s et a la sortie ; a la reouverture « Reprendre le brouillon du JJ/MM HH:MM ? ». Le brouillon n'est jamais une saisie : il n'est pas envoye au serveur sans action explicite (sauf `enregistrer_brouillon_fiche`, operation serveur existante) |
| Envoi en cours | Navigation bloquee jusqu'a la reponse ; bouton principal en etat chargement |

### 2.5 Ce qui reste en modale

Uniquement : confirmation simple sans saisie autre qu'un motif court (archiver une vue, retirer une saisie de la file hors ligne, deconnexion `DeconnexionDialog`), recherche globale, panneau de notifications, apercu d'une piece jointe (visionneuse), selecteurs (date, engin) ouverts depuis un champ. Toute decision metier avec motif, controle, pieces ou consequences financieres est une page.

## 3. Catalogue des routes par pilier

Colonnes : **Route** (cible) ; **Page** ; **Actuel** (composant et adresse actuelle) ; **Droit** (module lu par `has_module_view` / ecrit par `has_module_write`, ou role) ; **Notes** (exceptions aux regles de la section 2). Les verbes d'action cites existent dans le code quand ils sont marques (E), sont a creer quand ils sont marques (C).

### 3.1 Accueil

| Route | Page | Actuel | Droit | Notes |
|---|---|---|---|---|
| `/` | Redirection vers `/mon-travail` | `dashboard` | connecte | |
| `/mon-travail` | Espace de travail du profil (doc 16) | partiel : onglet `MonPosteView`, `MesValidationsView` | connecte | `?espace=` si plusieurs roles |
| `/tableau-de-bord` | Vue globale | `DashboardView` (`#/dashboard`) | `dashboard` | |
| `/validations` | File de mes validations | `MesValidationsView` (`#/mes-validations`) | `dashboard` | Chaque ligne ouvre la page d'action de l'objet (`/.../:id/valider`) |
| `/notifications` | Toutes mes notifications | `MesValidationsView` (`#/notifications`) | connecte | Separer de Validations (C) |
| `/mon-compte/securite` | Securite du compte, TOTP | `SecuriteCompte` (`#/securite-compte`) | connecte | |
| `/mon-compte/notifications` | Preferences | MANQUANT | connecte | C |
| `/acces-refuse`, `/introuvable` | Pages d'erreur | MANQUANT (traitement par page) | | C, communes |

### 3.2 Pilotage

| Route | Page | Actuel | Droit | Notes |
|---|---|---|---|---|
| `/pilotage/commandement` | Centre de commandement Direction | `CentrePilotageView` + `VueGeneraleOperations` (`#/centre-pilotage`) | `dashboard` | Lecture seule ; rafraichissement 60 s ; chaque tuile ouvre une liste filtree |
| `/pilotage/controle` | File des dossiers de controle | `CentreDecisionsView` (`#/alerts`) | `reports` | |
| `/pilotage/controle/:id` | Dossier de controle | dans `CentreDecisionsView` | `reports` | C (page dediee) |
| `/pilotage/controle/:id/acquitter`, `/affecter`, `/cloturer` | Actions du dossier (D-160) | idem | `reports` ecriture | C |
| `/pilotage/controle/regles` | Regles de controle | `ReglesControle` | `settings` | |
| `/pilotage/rapports` | Catalogue des rapports | `ReportsView` (`#/reports`) | `reports` | |
| `/pilotage/rapports/journalier?date=` | Rapport journalier | `RapportJournalier` (onglet) | `reports` | |
| `/pilotage/rapports/mensuel?mois=` | Etat mensuel de production | `EtatMensuelProduction` (onglet) | `reports` | |
| `/pilotage/documents/:id` | Document officiel de periode | `PageDocument` (`#/reports/<id>`) | selon modele | Visas : `/pilotage/documents/:id/viser` (E dans `ActionsDocument`) |
| `/pilotage/analyses/flotte` | Sante, fiabilite, chauffeurs | `AnalysesFlotte` (`#/fleet-health`) | `reports` | Onglets par adresse |
| `/pilotage/analyses/cout-tonne` | Cout direct par tonne | `CoutTonneView` (`#/tco-analysis`) | `reports` | |
| `/pilotage/cycles` | Cycles et files d'attente | `CyclesView` (`#/cycles`) | `trips` | |

### 3.3 Operations

| Route | Page | Actuel | Droit | Notes |
|---|---|---|---|---|
| `/operations/planification` | Objectifs | `PlanificationView` (`#/planification`) | `planning` | |
| `/operations/planification/nouveau`, `/:id`, `/:id/modifier`, `/:id/annuler`, `/:id/ventiler` | Objectif | `PagesObjectif`, `VentilationObjectif` | `planning` | Version : la modification cree une version (D-023) |
| `/operations/postes` | Instances de shift | `PostesView` (`#/postes`) | `trips` | |
| `/operations/postes/nouveau`, `/:id`, `/:id/ouvrir`, `/:id/cloturer` | Poste | `FormulairePoste`, `DetailPoste`, `ActionPoste` | `trips` | Cloture : bilan fige |
| `/operations/dispatch?date=&site=&shift=` | Console de dispatch | `DispatchView` (`#/dispatch`) | `trips` | Page de travail dense (doc 24) |
| `/operations/dispatch/affecter?voyage=` | Decision d'affectation | `FenetreDecision` en fenetre | `trips` ecriture | **Convertir en page** (C) ; recommandation affichee, decision humaine (CDC 11.5) |
| `/operations/dispatch/suspendre?voyage=` | Suspension | `FenetreSuspension` | `trips` ecriture | Convertir (C) |
| `/operations/dispatch/shift/:instance` | Plan de shift | `PanneauShift`, `FenetresShift` (mode page `FenetreEnPage`) | `trips` | Remplacer `FenetreEnPage` par `PageAction` |
| `/operations/dispatch/simulation` | Simulation de scenarios | `SimulationScenarios`, `PanneauSimulation` | `trips` | Etiquette SIMULE obligatoire |
| `/operations/voyages?date=&etat=` | Registre des voyages par phase | `TripsView` (`#/trips`) | `trips` | |
| `/operations/voyages/nouveau` | Creation de voyage | `NouveauVoyage` en fenetre | `trips` ecriture | Convertir (C) |
| `/operations/voyages/:id` | Fiche operationnelle du voyage | `DetailVoyage` (`#/trips/<id>`) | `trips` | Onglets existants : synthese, affectations, etapes, chronologie, fiches, tickets, pieces, incidents, anomalies, controles, historique |
| `/operations/voyages/:id/avancer`, `/suspendre`, `/reprendre`, `/verifier`, `/annuler` | Actions du cycle | `ActionVoyage`, `EtapeVoyage` | `trips` ecriture | `avancer_voyage` seule porte (LOT 06) |
| `/operations/voyages/:id/incident` | Declarer un incident | `IncidentVoyage` | `trips` ecriture | |
| `/operations/rotations/:id` | Alias | | | Redirection vers `/operations/voyages/:id` : au glossaire, la rotation est le rang d'un voyage dans le shift du camion, pas un objet distinct |
| `/operations/kilometrage` | Releves kilometriques et distances validees | `KilometrageView` (`#/kilometrage`) | `trips` | |
| `/operations/kilometrage/:voyage/valider` | Validation de distance | dans `KilometrageView` | `trips` ecriture | C (page) ; separation des taches |
| `/operations/pesee` | Tableau de pesee (onglets tickets, releves, rapprochement, anomalies, fiches KOGON) | `TicketsCbgView` (`#/tickets-cbg`) | `trips` | |
| `/operations/pesee/tickets/:id` | Ticket CBG | `DossierPeseeVoyage` | `trips` | Pas de `modifier` : correction par `/rectifier` (E, `rectifier`) sous garde aal2 si `mfa_exige` |
| `/operations/pesee/releves/import` | Import du releve CBG (CSV) | `PeseeRelevesCbg` | `trips` ecriture | Assistant en etapes : fichier, controle, apercu, confirmation ; empreinte SHA-256 |
| `/operations/pesee/releves/:id` | Releve CBG | `PeseeRelevesCbg` | `trips` | |
| `/operations/pesee/rapprochement?periode=` | Rapprochement releve CBG / releves KOGON | `PeseeRapprochement` | `trips` | |
| `/operations/pesee/anomalies/:id/decider` | Decision sur anomalie | `PeseeAnomalies` | `trips` ecriture | C (page) |
| `/operations/fiches/:id` | Fiche terrain (FR, FP, FC, metier) | `PagesFiche` (`#/fiches/<id>`) | `trips` | Atteinte depuis les modules et Validations, pas de liste globale (D-138 a D-180) |
| `/operations/fiches/:id/:action` | `imprimer`, `remettre`, `retour`, `saisir-ligne`, `terminer-saisie`, `soumettre`, `controler`, `renvoyer`, `valider`, `archiver`, `annuler` (E) | `PagesFiche`, `SaisieFiche` | `trips` ecriture | Saisie avec scan du code-barres ; brouillon local ; operation filee hors ligne (liste blanche) |
| `/operations/evenements` | Evenements terrain | `EvenementsTerrainView` (`#/evenements-terrain`) | `trips`, `maintenance` ou `gps_tracking` | |
| `/operations/evenements/:id`, `/:id/qualifier`, `/:id/rejeter`, `/:id/rattacher` | Evenement (D-159) | idem | `trips` ecriture | C (pages) |
| `/operations/anomalies` | Anomalies et ecarts | `OperationsView` (`#/operations-anomalies`) | `trips` ou `invoices` | |
| `/operations/journal` | Journal des evenements | `OperationsView` (`#/operations-journal`) | `trips` | |
| `/operations/controles` | Controles et clotures | `OperationsView` (`#/operations-controles`) | `trips` | |

### 3.4 Flotte

| Route | Page | Actuel | Droit | Notes |
|---|---|---|---|---|
| `/flotte/engins?categorie=camion` | Liste des engins | `VehiclesView` (`#/vehicles`) | `vehicles` | Une seule table pour camions, chargeuses, pelle : la categorie est un filtre |
| `/flotte/camions` | Alias | | | Redirection vers `/flotte/engins?categorie=camion` |
| `/flotte/engins/nouveau`, `/:id`, `/:id/modifier` | Engin | `FormulaireVehicule`, `DetailVehicule` | `vehicles` | Fiche nouvelle generation (doc 24) |
| `/flotte/engins/:id/suspendre`, `/remettre-en-service`, `/reformer`, `/propriete` | Actions (E) | `ActionVehicule` | `vehicles` ecriture | Reforme : pas de suppression physique |
| `/flotte/engins/:id?onglet=tare` | Tare de reference | `TareEngin` | `vehicles` | Valeur versionnee (D-095) |
| `/flotte/engins/fiche/saisir`, `/fiche/imprimer` | Fiche flotte papier | `VehiclesView` (cas speciaux l. 33-36) | `vehicles` | Renommer `/flotte/engins/fiches/:action` (le segment `fiche` occupe la place d'un identifiant) |
| `/flotte/chauffeurs`, `/nouveau`, `/:id`, `/:id/modifier`, `/:id/desactiver` | Chauffeurs | `DriversView`, `FormulaireChauffeur`, `DetailChauffeur`, `ActionChauffeur` | `drivers` | |
| `/flotte/chauffeurs/:id/code-tablette` | Code chauffeur a 6 chiffres (D-157) | `CodeTablette` | `drivers` ecriture | Le code n'est jamais reaffiche apres creation |
| `/flotte/chauffeurs/:id/note-geolocalisation` | Etat de la note D-151 | `NoteGeolocalisation` | `drivers` | |
| `/flotte/habilitations` (+ `/nouveau`, `/:id`) | Habilitations | `HabilitationsView` | `drivers` | |
| `/flotte/documents` (+ `/nouveau`, `/:id`, `/:id/modifier`, `/:id/archiver`) | Documents d'engins | `VehicleDocumentsView` + `VehicleDocumentModal` en fenetre | `vehicles` | Convertir la fenetre (C) |
| `/flotte/appareils` (+ `/:id`, `/inviter`, `/:id/suspendre`, `/:id/revoquer`, `/:id/associer`) | Tablettes et boitiers | `AppareilsView`, `DetailAppareil`, `InvitationAppareil`, `ActionAppareil` | `vehicles` | Code d'invitation affiche une fois (QR) |
| `/flotte/pneus` (+ espaces : `?espace=stock`, `montes`, `performance`) | Pneus | `PneusView`, `EspacesPneus` | `vehicles` | |
| `/flotte/pneus/nouveau`, `/:id`, `/:id/monter`, `/:id/demonter`, `/:id/reformer` | Pneu | `FormulairesPneu`, `DetailPneu`, `ActionPneu` | `vehicles` ecriture | Verbes a aligner sur `ActionPneu` |

### 3.5 Maintenance

| Route | Page | Actuel | Droit | Notes |
|---|---|---|---|---|
| `/maintenance/immobilisations` (+ `/nouveau`, `/:id`) | Immobilisations | `ImmobilisationsView`, `FormulaireImmobilisation`, `DetailImmobilisation` | `maintenance` | La declaration met l'engin a l'arret (D-022) |
| `/maintenance/immobilisations/:id/cloturer`, `/demande-neemba` (E), `/remise-service` (E) | Actions | `ActionImmobilisation`, `DemandeNeemba`, `RemiseService` | `maintenance` ecriture | Remise en service validee par une autre personne |
| `/maintenance/interventions` (+ `/:id`, `/:id/prendre-en-charge`, `/:id/terminer`, `/:id/valider-remise`) | Interventions Neemba | `InterventionsLoueurView`, `DetailIntervention`, `ActionIntervention` | `maintenance` | |
| `/maintenance/ordres` (+ `/nouveau`, `/:id`, `/:id/modifier`) | Ordres de travail | `MaintenanceView`, `FormulaireOrdre`, `DetailOrdre` | `maintenance` | |
| `/maintenance/ordres/:id/demarrer`, `/cloturer`, `/annuler` | Actions | `ActionOrdre` | `maintenance` ecriture | Cloture : pieces consommees -> sortie de stock |
| `/maintenance/preventif` (+ `/nouveau`, `/:id`, `/:id/modifier`, `/:id/suspendre`) | Plans preventifs | `PreventiveMaintenanceView`, `FormulairePlanning`, `DetailPlanPreventif`, `ActionPlanPreventif` | `maintenance` | |

### 3.6 Carburant

| Route | Page | Actuel | Droit | Notes |
|---|---|---|---|---|
| `/carburant/distribution` (+ `/nouveau`, `/:id`, `/:id/annuler`) | Pleins aux engins | `PleinsView`, `PagesPlein` | `fuel` | Saisie FC hors ligne possible (liste blanche) |
| `/carburant/livraisons` (+ `/nouveau`, `/:id`, `/:id/controler`, `/:id/annuler-reception` (E)) | Livraisons et factures CBG | `LivraisonsCbgView`, `PagesLivraison` | `fuel` | Piece justificative obligatoire |
| `/carburant/cuves` (+ `/:id`, `/inventaires/nouveau`, `/inventaires/:id`, `/mouvements/:id/annuler-mouvement` (E)) | Cuves, receptions, inventaires | `StocksCarburantView`, `PagesStockage`, `PagesMouvement` | `fuel` | Correction par contre-mouvement |
| `/carburant/analyse` | Analyse | `AnalyseCarburantView` (`#/fuel-dashboard`) | `fuel` | |
| `/carburant/anomalies` (+ `/:id`, `/:id/decider`) | Anomalies | `AnomaliesCarburantView` | `fuel` | |

### 3.7 Achats et stocks

| Route | Page | Actuel | Droit | Notes |
|---|---|---|---|---|
| `/achats/stocks` (+ `/nouveau`, `/:id`, `/:id/modifier`, `/:id/mouvement`, `/:id/inventaire`) | Articles et mouvements | `StockView`, `FormulaireStock`, `DetailStock`, `ActionStock`, `LotsStock` | `stock` | Valorisation CMP (`ValorisationStock`) |
| `/achats/demandes` (+ `/nouveau`, `/:id`, `/:id/approuver`) | Demandes d'approvisionnement | `DemandesApprovisionnement` | `purchases` | Approbation = droit distinct (D-082) |
| `/achats/commandes` (+ `/nouveau`, `/:id`, `/:id/modifier`, `/:id/approuver`, `/:id/receptionner`, `/:id/annuler`) | Bons de commande | `PurchasesView`, `FormulaireBon`, `DetailBon`, `ActionBon` | `purchases` | |
| `/achats/fournisseurs` (+ `/nouveau`, `/:id`, `/:id/modifier`, `/:id/desactiver`) | Fournisseurs | `SuppliersView`, `FormulaireFournisseur`, `DetailFournisseur`, `ActionFournisseur` | `purchases` | |
| `/achats/consultations` (+ `/nouveau`, `/:id`, `/:id/attribuer`) | Consultations | `ListeConsultations`, `FormulaireConsultation`, `DetailConsultation`, `ActionConsultation` | `purchases` | |
| `/achats/moyens-generaux` | Moyens generaux et patrimoine | `MoyensGenerauxView` | `stock` | |

### 3.8 Contrats et finance

| Route | Page | Actuel | Droit | Notes |
|---|---|---|---|---|
| `/finance/contrats` (+ `/nouveau`, `/:id`, `/:id/avenant`, `/:id/tarifs`, `/:id/resilier`) | Dossier contractuel | `ContratsView`, `Formulaires`, `DetailContrat`, `ActionContrat` | `contracts` | Une modification = avenant versionne, jamais une reecriture |
| `/finance/engagements` (+ `/rapports/:id`, `/rapports/:id/figer`) | Engagements et rapport de performance | `EngagementsView`, `DetailRapportPerformance`, `ActionRapportPerformance` | `contracts` | |
| `/finance/comites` (+ `/nouveau`, `/:id`) | Comites | `ComitesView` (fenetre) | `contracts` | Convertir (C) |
| `/finance/rapprochements` (+ `/nouveau?periode=`, `/:id`, `/:id/controler`, `/:id/valider`, `/:id/rouvrir`) | Reconciliation mensuelle | `ReconciliationView`, `FormulaireReconciliation`, `DetailReconciliation`, `ActionReconciliation` | `invoices` | Chaque ligne remonte aux voyages, releves et tickets (J1) |
| `/finance/factures` (+ `/nouveau?rapprochement=`, `/:id`) | Factures CBG | `FacturesView`, `DetailFacture` (`#/invoices`) | `invoices` | Pas de `modifier` apres emission |
| `/finance/factures/:id/emettre`, `/signer`, `/avoir`, `/imprimer` | Actions | `ActionFacture`, `FactureImprimable` | `invoices` ecriture ; signature : role `director` (D-029) | Avoir pour corriger ; garde aal2 si `mfa_exige` |
| `/finance/recouvrement` (+ `/:id`, `/:id/relancer`, `/:id/lettre` (E), `/:id/encaisser`) | Creances et encaissements | `RecouvrementView`, `DetailCreance` | `invoices` | Encaissement = operation financiere reelle tracee |
| `/finance/factures-neemba` (+ `/nouveau`, `/:id`, `/:id/controler`, `/:id/contester`, `/:id/valider`) | Controle factures Neemba | `FacturesNeembaView`, `FormulaireFactureNeemba`, `DetailFactureNeemba`, `ActionFactureNeemba` | `contracts` | Confrontation dans l'unite du tarif (D-033) |
| `/finance/evaluation-neemba` (+ `/nouveau`, `/:id`) | Evaluation du loueur | `EvaluationLoueurView` | `contracts` | |
| `/finance/paiements` (+ `/nouveau`, `/:id`, `/:id/approuver`, `/:id/executer`, `/:id/annuler`) | Paiements fournisseurs | `PaiementsView`, `FormulairePaiement`, `DetailPaiement`, `ActionPaiement` | `invoices` | |
| `/finance/budgets` (+ `/nouveau`, `/:id`, `/:id/modifier`) | Budgets et comptabilite | `FinanceView`, `FormulaireBudget`, `DetailBudget`, `ActionBudget` | `costs`, `invoices`, `reports` ou `contracts` | |
| `/finance/couts` (+ `/nouveau`, `/:id`, `/:id/ventiler`) | Couts | `CostsView`, `FormulaireCout`, `DetailCout`, `ActionCout` | `costs` | |

### 3.9 RH et HSE

| Route | Page | Actuel | Droit | Notes |
|---|---|---|---|---|
| `/rh-hse/employes` (+ `/nouveau`, `/:id`, `/:id/modifier`, `/:id/desactiver`) | Employes | `EmployeesView`, `FormulaireEmploye`, `DetailEmploye`, `ActionEmploye` | `hr` | |
| `/rh-hse/presences` | Presences | `AttendanceView` | `hr` | |
| `/rh-hse/paie` | Paie (non reprise) | `PayrollView`, `PayrollModal`, `PayrollDetailsModal` | `hr` | Hors menu, bandeau non repris ; fenetres non converties tant que non reprise |
| `/rh-hse/controles-depart` (+ `/nouveau`, `/:id`) | Controles avant depart | `ControlesDepartView` | `trips` | |
| `/rh-hse/incidents` (+ `/nouveau`, `/:id`, `/:id/enqueter`, `/:id/cloturer`) | Incidents | `IncidentsView`, `FichesHse` | `reports` | |
| `/rh-hse/prevention` | Prevention HSE | `HsePreventionView` | `trips` | |

### 3.10 Administration

| Route | Page | Actuel | Droit | Notes |
|---|---|---|---|---|
| `/admin/utilisateurs` (+ `/nouveau`, `/:id`, `/:id/droits`, `/:id/desactiver`) | Comptes et droits | `AdminSettingsView` onglet `users` + `UserModal` en fenetre | `settings` ; droits : admin (`definir_droit_module`) | Convertir `UserModal` (C) ; decouper `AdminSettingsView` (19,6 Ko) en pages |
| `/admin/organisations` | Organisations | onglet `organisations` | admin | |
| `/admin/affectations` | Affectations multisites | `AffectationsSites` | admin | |
| `/admin/delegations` (+ `/nouveau`, `/:id/revoquer`) | Delegations | `Delegations` | admin | |
| `/admin/sites` (+ `/nouveau`, `/:id`, `/:id/modifier`, `/:id/desactiver`) | Sites | `SitesView`, `FormulaireSite`, `DetailSite`, `ActionSite` | `settings` | |
| `/admin/shifts` | Shifts | `ShiftsView` | ecriture `settings` ; lecture tous | |
| `/admin/infrastructures` | Infrastructures et fermetures | `InfrastructuresView` | `trips` | |
| `/admin/referentiels` | Referentiels et numerotation | `Referentiels` | `settings` | |
| `/admin/catalogue-fiches` | Catalogue des fiches et cachets | `CatalogueFichesView`, `CachetsAdmin` | admin | |
| `/admin/reglages` | Reglages serveur, fiche societe | `ReglagesServeur`, `FicheSociete` | admin | `mfa_exige` : toujours demander au proprietaire |
| `/admin/journal-connexions` | Journal | `JournalConnexions` | admin | |

### 3.11 Hors menu, adresse conservee

`/plus-tard/suivi-gps` (`GPSTrackingView`), `/plus-tard/intelligence-flotte`, `/plus-tard/historique-trajets`, `/plus-tard/georeperage`, `/plus-tard/capteurs`, `/plus-tard/jauges`, `/plus-tard/jumeau`, `/non-repris/environnement` : bandeau obligatoire, aucune entree de menu. `Tracking/LiveMapView` et `VehicleDetailModal` restent en fenetre tant que l'extension GPS n'est pas reprise ; la reprise suivra la carte commune `src/components/Carte/` (D-156).

## 4. Comparaison des options de routage

| Critere | Routeur maison actuel etendu (v2) | react-router (mode donnees) | TanStack Router |
|---|---|---|---|
| Dependance | Aucune | Une dependance d'execution (non UI) | Une dependance (plus un generateur optionnel) |
| Conformite a la regle « pas de nouvelle dependance UI » | Oui | A trancher : ce n'est pas une dependance d'interface, mais c'est une dependance structurante | Idem, plus lourde |
| Routes imbriquees, parametres | A ecrire : correspondance de motifs `/:id` (environ 60 lignes, testees) | Natif | Natif, parametres types |
| Garde de sortie (non enregistre) | A ecrire sur `hashchange` / `popstate` | `useBlocker` natif | Natif |
| Chargement differe | `lazy` deja en place dans `App.tsx` | Natif (`lazy` par route) | Natif |
| Chargeurs de donnees par route | Non (chaque page lit, comme aujourd'hui avec `lire()`) | Oui (loaders) ; changerait le modele de lecture de 50 pages | Oui, avec cache |
| Recherche typee (`?f.statut=`) | `liste.ts` deja en place et teste | A adapter | Natif et type |
| Compatibilite avec les 125 fichiers qui construisent des adresses | Totale : on change l'implementation de `routeDetail`, `routeListe`, etc., pas leurs appels | Faible : remplacement de `naviguer`, `useRoute` par l'API de la bibliotheque dans 52 a 125 fichiers | Faible, et types a declarer pour chaque route |
| Tests existants (`routeur.test.ts`, 88 adresses E2E) | Etendus | Reecrits en partie | Reecrits |
| Risque | Maintenance d'un petit module maison | Montee de version majeure a suivre | Bibliotheque plus jeune, montees de version frequentes |

### 4.1 Recommandation

**Routeur maison v2, sans dependance**, en deux temps :

1. **Table declarative des routes** `src/routes/catalogue.ts` : pour chaque route, motif (`/flotte/engins/:id/:action`), pilier, module, libelle, droit de lecture, droit d'ecriture si geste d'ecriture, composant `lazy`, autorisation hors ligne, ancienne adresse. Un `RouteurApp` remplace le `switch` d'`App.tsx` ; il applique dans l'ordre : redirection d'ancienne adresse, authentification, droit (page « Acces non autorise »), puis rendu. Le fil d'Ariane, le titre du navigateur, le menu et la recherche de pages lisent cette meme table : une seule source.
2. **Hierarchie francaise** : `routeDetail(vue, id)` et consorts gardent leur signature mais produisent les nouvelles adresses a partir de la table ; les anciennes adresses `#/vehicles/...` deviennent des redirections. Les 125 fichiers appelants ne changent pas dans un premier temps ; les constantes `VUE_*` (34) sont renommees ensuite, module par module.
3. **Garde de sortie** dans le routeur (`useGardeSortie(modifie)`), branchee dans `PageFormulaire` et `PageAction`, remplacant `window.confirm`.
4. **Mode d'adresse** : garder le fragment `#/` pendant la migration des routes (R-1 a R-3), puis passer au mode historique (`/flotte/engins/...` sans `#`) au lot R-4. Constat : `deploy/vps/sigtb.caddy` sert deja l'interface avec `try_files {path} /index.html` et `Cache-Control: no-cache` hors `/assets/` ; aucune modification du serveur web partage n'est necessaire. Le service worker repond deja a toute navigation hors ligne par la copie de `/` (`public/sw.js`), ce qui couvre toute adresse profonde. Restent : prefixes reserves (`/auth`, `/rest`, `/storage`, `/functions`, `/realtime`, `/pg`, `/graphql`, `/assets`, `/aide`) qu'aucune route d'interface ne doit utiliser, et redirection des anciennes adresses `#/...` au chargement. **DECISION A DEMANDER** (R1).

Pourquoi pas react-router : le gain principal (chargeurs, garde, routes imbriquees) se paie par la reecriture de 52 a 125 fichiers deja conformes au modele D-090 et par un changement du modele de lecture des donnees, sans benefice metier ; la garde de sortie et les motifs `/:id` coutent moins cher a ecrire et a tester que la migration. Si le proprietaire prefere une bibliotheque standard pour la maintenabilite a long terme, react-router est le second choix (le plus repandu, garde native) ; ce serait une derogation a la regle des dependances : **DECISION A DEMANDER** (R2).

### 4.2 Cout de migration estime (routeur maison v2)

Estimation de l'etude, en jours de developpement d'un agent ou developpeur experimente, hors recette ; a reestimer par le groupe F au decoupage des lots.

| Lot | Contenu | Estimation |
|---|---|---|
| R-1 | Correspondance de motifs, table des routes, `RouteurApp`, pages acces refuse et introuvable, tests unitaires | 2 j |
| R-2 | Hierarchie francaise par la table, redirections des anciennes adresses, mise a jour des 88 adresses E2E | 2 j |
| R-3 | Garde de sortie (fragment et historique), boite de confirmation commune, retrait des 10 `window.confirm` effectifs et du `confirm` de `PayrollModal` (13 occurrences, dont 3 commentaires) | 1,5 j |
| R-4 | Fil d'Ariane, titre du navigateur, menu et recherche de pages lus dans la table ; passage au mode historique (si R1) | 1,5 j |
| R-5 | Conversion des fenetres metier : Dispatch (4 fichiers), `NouveauVoyage`, `ComitesView`, `VehicleDocumentModal`, `UserModal` et decoupage d'`AdminSettingsView` | 5 a 7 j |
| R-6 | Renommage des constantes `VUE_*` et nettoyage d'`App.tsx` | 1 j |
| Total | | 13 a 15 j |

Pour comparaison, react-router : R-1 et R-3 plus courts (environ 1,5 j au total), mais remplacement de `useRoute` et `naviguer` dans 52 et 27 fichiers et adaptation des 125 constructeurs d'adresses (environ 5 a 7 j supplementaires), plus le meme R-5 : total estime 15 a 19 j.

## 5. Decisions a demander au proprietaire

| N° | Question | Option par defaut | Consequence |
|---|---|---|---|
| R1 | Passer aux adresses sans `#` (mode historique) apres la migration des routes ? | Oui, au lot R-4 (le serveur web le permet deja par `try_files`) | Adresses lisibles ; anciennes adresses `#/` redirigees ; aucun changement du serveur web partage |
| R2 | Routeur maison v2 (recommande) ou react-router (derogation a la regle des dependances) ? | Routeur maison v2 | Pas de dependance, migration progressive sans casser les 125 appels |
| R3 | Route des engins : `/flotte/engins` avec filtre de categorie (recommande) ou routes separees `/flotte/camions`, `/flotte/chargeuses` ? | `/flotte/engins` + alias `/flotte/camions` | Une seule table, une seule fiche, filtres enregistrables |
