# SIGTB : notes de version

## Mise en production du 2026-12-09, 07:23Z : `9423dab` (refonte du front, second lot, D-286)

Front seul, aucune migration. Contenu depuis `15fb74e` :
- Dispatch sur la maquette : quatre cartes a la une (voyages a affecter, camions disponibles, rotations engagees, anomalies a arbitrer), les autres indicateurs du shift dans un bloc repliable, onglets en pastilles orange ; onglets du stock en pastilles.
- Icone orange deduite du titre devant chaque panneau (regle commune aux maquettes).
- Tuiles : la lecture en cours affiche un squelette, plus « Sans donnees » ; synthese Facturation bornee au mois en cours et par devise (factures emises moins avoirs emis).
- Mode sombre : anneaux et jauges lisibles (texte et fond suivent le theme).
- Mon travail : une icone distincte par espace metier.
- Banc de captures : variantes par role, largeur 375 px et theme sombre.

Non verifie a ce stade (ordre du proprietaire : revues, tests et rejeu apres) : tests E2E du menu et des titres modifies, cliquet des avertissements lint, comparaison de Rapports, Pesee CBG (maquette HTML) et Connexion hors session.

## Mise en production du 2026-12-09, 06:38Z : `15fb74e` (refonte du front sur les maquettes, D-286)

> Erratum du 2026-12-09 (regle D-070) : la liste « pages refaites sur leur maquette » ci-dessous surestime le travail. Repartition exacte a 06:38Z :
> - refaites sur leur maquette (disposition, onglets, graphiques ou colonne d'actions) : Centre de pilotage, Cycles et files d'attente, Planification, Carburant (onglets et parcours), Couts, Mes validations, Mon travail, Pneus (en-tete et tuiles), Voyages et Rotations (R7-2) ;
> - composants communs et tuiles seulement (onglets, graphiques et colonne d'actions des maquettes non faits) : Postes de travail, Cout par engin, Reconciliation mensuelle, Facturation, Kilometrage, Immobilisations ;
> - pas encore comparees a leur maquette : Dispatch, Rapports (vue, laissee telle quelle), Tableau de bord, Connexion, Pesee CBG (maquette HTML), Voyages et Rotations (recontrole).
> L'aide d'ecran repliee est une derogation a D-261, consignee en D-287.

Mise en production sur ordre du proprietaire (D-285, D-286), sans purge ni migration (aucun changement de `supabase/` ni de `deploy/` depuis `91c08ce`) :
- interface `15fb74e` en ligne, release precedente `91c08ce` conservee ; sauvegarde `sigtb-20261209T062721Z.dump` verifiee (somme et sommaire) ; 0 migration appliquee, 154 fichiers pgTAP verts sur la base du serveur ; fonctions Edge recopiees (copie precedente conservee), trois routes a 401 sans cle ; point d'entree servi identique a la compilation (`assets/index-DgaEtk6M.js`), HTTP 200.

Contenu (front seul) :
- menu lateral par sections repliables (Accueil, Pilotage, Operations, Flotte, Maintenance, Carburant et stocks, Facturation et couts, HSE et personnel, Administration) ; entree active en pastille orange ;
- en-tete de page : pastille orange de l'icone du module, titre en gras, boutons a droite ; aide « A quoi sert cet ecran ? » repliee sous le titre ;
- cartes d'indicateurs teintees avec icone ronde et pastille de source ; tuiles teintees communes (`ui/TuileIndicateur`) sur les syntheses des listes ;
- onglets en pastilles ; panneaux arrondis avec icone ;
- pages refaites sur leur maquette : Centre de pilotage, Cycles et files d'attente, Planification, Postes, Pneus, Couts, Carburant (onglets du module et parcours d'un litre sous le titre), Reconciliation mensuelle, Facturation, Mes validations, Mon travail, Kilometrage, Cout par engin, Voyages et Rotations (R7-2).

Regle tenue : chaque chiffre affiche vient d'une source reelle ou s'affiche « Sans donnees » ; les widgets des maquettes sans source (previsions, diagnostics, cumul horaire, creances clients agregees, carte satellite) ne sont pas reproduits.

Non verifie a ce jour (revues, tests et rejeu apres la mise en production, ordre du proprietaire) :
- revue independante de la refonte ;
- tests unitaires et E2E : les tests du menu (`niveaux.test.ts`, parcours E2E du menu lateral) et ceux qui lisent les textes d'aide ou des titres modifies (« Couts directs » devenu « Couts ») sont a reprendre ;
- verification de chaque page en mode sombre et sur telephone, et du menu pour les roles autres qu'administrateur ;
- cliquet des avertissements lint (seules les erreurs ont ete controlees : 0) ;
- pages sans maquette : restylees par les composants communs seulement.

## Mise en production du 2026-12-08, 21:35Z : `23d97a4` (R5, R6, R7-1, D-269)

> Erratum du 2026-12-08 (regle D-070) : les sections ci-dessous titrees « Version non deployee » pour R3 et R4, R5, R6 et R7 (premieres livraisons) sont en production depuis ce jour : R0 a R4 par Codex a 20:57Z (`3a1fc5b`, journal de l'hebergement, section « Mise en production R0 a R4 »), R5, R6, R7-1 et D-269 par Claude a 21:35Z (`23d97a4`, D-285). Les titres sont laisses tels quels.

Mise en production sur ordre du proprietaire (D-285), sans purge des donnees :
- base : migrations `20270121090000_r5_passerelle_gps` et `20270122090000_r6_agents_android` (217 versions) ; 154 fichiers pgTAP verts sur la base du serveur ;
- fonctions Edge copiees (copie precedente conservee), trois routes controlees a 401 sans cle ; tache planifiee de purge du journal brut GPS installee (`/etc/cron.d/sigtb-gps-bruts`, 04:40 chaque jour) ;
- interface `23d97a4` en ligne, release precedente `3a1fc5b` conservee ; sauvegarde `sigtb-20261208T212644Z.dump` verifiee (somme et sommaire).

Effets a connaitre :
- **Tablettes 0.6.0** : les fonctions du parcours chauffeur a jeton de tablette repondent desormais PT410 (R6). Aucune APK 0.7.0 n'est publiee (celle construite vise `https://recette.invalid` et l'essai a deux agents sur tablette reste a faire) : jusqu'a la publication, les tablettes ne saisissent plus. Retour arriere sans migration : reglage `tablette_mode_camion_actif` a « true ». Derniere activite de tablette constatee en production : 2026-11-24.
- **GPS (R5)** : la passerelle est en place, aucun fournisseur n'est raccorde (integration externe, accord du proprietaire).
- **Non inclus** : R7-2 (Voyages & Rotations en centre de suivi), en correction apres revue independante.

## Version non deployee : lot R7, interfaces (premieres livraisons), 2026-12-08

Ce qui change a la mise en ligne (web seulement, sans migration ; mise en ligne par le proprietaire) :
- **Modules hors menu operationnel (D-269)** : Dossier contractuel, Achats, Moyens generaux et Budgets et comptabilite quittent le menu, sans suppression d'ecran ni de donnee : adresses conservees, ecrans listes dans « Tous les modules ». Le groupe « Contrats et couts » devient « Tarifs et couts » ; le charge de contrats a « Tarifs et couts » au niveau 1.
- **Pesee CBG, vue d'ensemble (R7-1)** : nouvel onglet d'arrivee. Quatre indicateurs avec periode, source, fiabilite et heure (tickets recus distincts ; tonnage net officiel sur le net CBG seul, un ticket une fois, releves annules exclus ; rapprochements conformes ; ecarts a traiter), periode filtree par le serveur (mois civil par defaut), liste des pesees rapprochees avec recherche, filtre d'etat et export CSV, depot du releve CSV, points necessitant une action, dossier de pesee en fenetre. Premiere version de Codex (`codex/r7-pesee`) reprise au design system (theme sombre, composants communs).
- **Voyages & Rotations devient un centre de suivi du cycle de transport (R7-2)** : sept onglets portes par l'adresse (`?onglet=`) : Vue d'ensemble, Voyages, Rotations, Etapes, Tickets CBG, Ecarts et controles, Rapports (le bouton « Rapports par axe » devient l'onglet Rapports). Une adresse qui porte un filtre (statut, phase, camion, chauffeur) ouvre la liste des voyages ; sinon la vue d'ensemble. Vue d'ensemble : phases du jour, derniers voyages, alertes et exceptions, chaine des tonnages du jour (declare KOGON, net officiel CBG, rapproche, admissible, a rapprocher : quatre tonnages jamais additionnes, chacun avec sa couverture « n voyages sur N livres »), positions GPS des camions en cours (positions reelles seulement, heure de capture, grisees si anciennes, rien si hors ligne). Rotations : rotations du jour par camion dans l'ordre du poste et du rang, statut administratif et charge comparee a la cible (retenu, provisoire a part). Tickets CBG : ticket, net officiel, classe du rapprochement, releve KOGON et retenu par voyage livre. Ecarts et controles : rotations a controler ou incompletes avec le lien vers la page qui leve chaque motif, exceptions du jour, ecarts FER. Aucune ecriture nouvelle, aucune migration.
- **Tonnage d'un voyage** : une valeur absente ou illisible dans la vue `v_tonnage_voyages` s'affiche « sans poids », jamais « NaN t ».

## Version non deployee : lot R6, application Android des agents (2026-12-08)

Ce qui change a la mise en ligne (apres R5 ; mise en ligne par le proprietaire, APK 0.7.0 publie sur le canal de mise a jour par lui seul) :
- **Fin de la tablette camion** : les fonctions a jeton de tablette du parcours chauffeur refusent tout nouvel appel (code PT410, HTTP 410) tant que le reglage `tablette_mode_camion_actif` ne vaut pas « true ». Retour arriere sans migration : passer ce reglage a « true » et reinstaller l'APK 0.6.0. Tables `chauffeurs_codes`, `services_appareil`, `services_gps_journal` conservees, lisibles, plus ecrites. Onglet web « Code tablette » retire de la fiche chauffeur.
- **Application des agents (APK 0.7.0)** : chaque agent se connecte avec son compte SIGTB (mot de passe jamais conserve) puis choisit un code de deverrouillage local ; plusieurs agents sur une meme tablette ; onglets Accueil, Scanner, Mes taches, Historique, Compte ; Fin de poste. Gestes de cette version : declarer un probleme, debut ou fin d'arret (motifs du catalogue `codes_temps`), demande a l'atelier, sortie ou retour base vie. Les gestes affiches suivent les droits lus sur le serveur.
- **Invariant d'auteur** : une saisie part avec le jeton de son auteur seulement, un lot par auteur ; la porte `synchroniser_saisies_mobile` ignore le jeton d'appareil en mode compte.
- **Donnees locales chiffrees par agent** : arguments, resume et motif de chaque saisie chiffres (AES-256-GCM, cle propre a l'agent gardee par l'Android Keystore) ; une saisie indechiffrable est gardee et jamais envoyee.
- **Permissions retirees de l'APK** : localisation (premier plan et arriere-plan), notifications, exemption batterie, service de collecte et recepteur de demarrage de l'application. Plus aucune collecte de position par la tablette (D-265). Restent, ajoutees par WorkManager pour l'envoi de la file : `WAKE_LOCK`, `RECEIVE_BOOT_COMPLETED`, `FOREGROUND_SERVICE` (jamais demande par l'application).
- **Verrouillage automatique** de l'espace d'un agent : application quittee, ecran eteint, ou 5 minutes sans action.
- **Ordre de mise en ligne** : vider d'abord les files des tablettes 0.6.0 (envoi en ligne), ou garder `tablette_mode_camion_actif` a « true » le temps de les vider ; ensuite seulement appliquer la migration et publier l'APK 0.7.0. `definir_code_chauffeur` et `reinitialiser_code_chauffeur` refusent aussi (PT410).
- **Serveur** : `mes_modules_ecriture()` et `mes_modules_lecture()` (droits du compte connecte) ; liste blanche du mode compte etendue a `pointer_base_vie`, `enregistrer_prise_poste_hse`, `enregistrer_controle_depart`.
- Migration : 20270122090000 (additive). Hors de cette version : releve compteur, controle avant depart et prise de poste HSE dans l'application (referentiels a lire, voir `docs/recentrage/R6_CONCEPTION.md`, section 8).
- Complement du 2026-12-08 (19:55Z) : fusion dans `main` par Codex (`29abbc5`, avec un changement de la regle d'envoi fait dans la fusion, puis `eaa5db8`), sans revue de ces deux changements ; recette ci-dessous. Ses notes, ajoutees en fin de fichier, sont reprises ici (erratum D-070) :
  - La version candidate introduit les comptes agents, une file hors connexion et le chiffrement local des saisies par agent. Les opérations qui peuvent dépendre d'une saisie illisible restent en attente. La publication de l'APK et l'essai sur tablette restent à valider.
  - Recette R6 le 8 décembre 2026. Migration 20270122090000 appliquée, 154 fichiers pgTAP verts, dont 29 assertions R6. Interface active eaa5db8, fichiers vérifiés par SHA-256. TypeScript, 920 Vitest et 180 tests JVM réussis. Lint sans erreur, neuf avertissements. APK de debug non publiée.
- Correctifs apres contre-verification independante (branche `lot-r6/file-paginee`, 7c82aa7 et suivant) :
  - **File d'envoi lue par pages** dans l'ordre de capture, sans relire une page : une tete de file qui ne peut pas partir (session a refaire, auteur hors ligne) n'empeche plus l'envoi de la suite ; les saisies retenues derriere une saisie non envoyee du meme engin le restent d'une page a l'autre.
  - **Saisie definitivement illisible** (cle de l'agent absente ou perdue, ligne alteree) : sortie de la file au statut local « illisible, a ressaisir », gardee et jamais envoyee ; elle ne retient plus les bases vie et arrets suivants. Une saisie seulement momentanement illisible (Keystore indisponible) reste en file et retient la suite du meme geste.
  - Deux saisies d'un meme engin ne partent jamais dans le meme lot ; saisies retenues comptees et annoncees ; fin de poste comptee sur toute la file de l'agent ; envoi en arriere-plan repris apres une erreur inattendue.
  - L'essai sur tablette se fait avec une APK construite apres ces correctifs (et non celle de `eaa5db8`).

## Version non deployee : lot R5, passerelle des GPS embarques (2026-12-08)

> Erratum du 2026-12-08 (19:55Z, regle D-070) : ce titre manquait depuis l'ajout de la section R6 au-dessus ; le contenu ci-dessous est celui de R5, inchange.

Ce qui change a la mise en ligne (apres R3 et R4 ; mise en ligne par le proprietaire) :
- **Passerelle Traccar** : la fonction `iot-ingestion` accepte le transfert JSON d'un serveur Traccar (`/functions/v1/iot-ingestion/traccar`). La route reste fermee (503) tant que la cle `SIGTB_PASSERELLE_TRACCAR_CLE` n'est pas reglee dans l'environnement du serveur. Mise en service : `docs/SIGTB_GPS_PASSERELLE_TRACCAR.md`.
- **Regles** : terminal reconnu par son identifiant materiel ; position rattachee au camion associe a l'heure de capture ; politique D-151 ; aucun doublon quand Traccar reessaie ; point invalide refuse ; donnee differee qualifiee `ancienne`.
- **Journal brut des passerelles** : chaque message recu et son resultat (terminal inconnu, inactif, refus et motif) ; administrateur seulement ; purge au-dela de 30 jours (reglage `gps_bruts_conservation_jours`).
- **Adaptateur de test sur fichier** (`/fichier-test`, cle `SIGTB_PASSERELLE_FICHIER_TEST_CLE`, fermee par defaut) : positions toujours marquees simulees.
- **Supervision du Dispatch** : la derniere position vient de `positions_gps` (elle venait d'une table que plus rien n'alimentait) ; une position simulee ou aberrante n'est jamais retenue.
- **Ecran Capteurs** (hors menu) : positions lues dans `positions_gps`, etat du boitier calcule sur sa derniere communication.
- Migration : 20270121090000 (additive). Configuration : deux variables vides par defaut dans `deploy/vps/docker-compose.yml` (service `functions`).
- Complement du 2026-12-08 apres revue independante (D-282, points 6 a 10) :
  - **Fonctions Edge copiees au deploiement** : nouveau script `deploy/vps/copier-fonctions.sh` (copie de l'existant, redemarrage du service, controle de la reponse 401 de la route, retour arriere automatique en cas d'echec), appele par `deploy/vps/r0/deployer.sh` et `deploy/vps/recette/mettre-a-niveau.sh`. Avant ce correctif, une mise a jour de `iot-ingestion` n'atteignait pas le serveur.
  - **Purge quotidienne du journal brut** : `deploy/vps/cron/sigtb-gps-bruts` (04:40), installe par `deployer.sh` ; reglage `gps_bruts_conservation_jours` modifiable dans l'ecran Reglages.
  - **Journal brut reduit** : seuls les champs utiles de la position et du terminal sont conserves (liste blanche) ; un message refuse est conserve sans coordonnees ni adresse ; troncature des tables refusee ; auteur de chaque purge enregistre.
  - **Enregistrement d'un terminal relie par Traccar** : ecran Appareils, bouton « Terminal relie par Traccar » (fonction `gps_enregistrer_terminal`, droit de gestion des appareils, motif obligatoire, statut « en attente » jusqu'a l'association a un camion).
  - **Controles renforces** : heure de capture obligatoire et datee avec fuseau ; lot de 500 messages au plus ; une valeur hors bornes (vitesse, precision, altitude) est mise a vide et signalee, la position est conservee ; seul un boitier ou un traceur passe par la passerelle (jamais une tablette) ; le fichier de test n'accepte que des terminaux `TEST-...`.
  - **Supervision du Dispatch** : seule une position qualifiee bonne ou ancienne est retenue (une position imprecise ne l'est plus).
  - **Contre-verification** : une panne pendant l'enregistrement d'une position (fonction ou droit absent, base indisponible) fait echouer l'appel (Traccar renvoie le lot) au lieu de refuser le message ; la cle d'une passerelle compte au moins 32 caracteres et differe de l'autre, sinon la route reste fermee ; le journal brut d'un terminal d'exemple part avec la purge de la demonstration ; la purge planifiee tourne aussi en recette ; les ecrans Capteurs et Enregistrement affichent leurs erreurs de lecture.

## Version non deployee : lots R3 et R4, complement du 2026-12-08 (ecrans, contre-revues)

Complete l'entree du 2026-12-07 ci-dessous, dont deux lignes sont depassees : les ecrans R4 sont desormais livres et les indicateurs de revenu ont un ecran. Ce qui change en plus a la mise en ligne (mise en ligne par le proprietaire) :
- **Ecrans R4** : Citernes et aires de distribution (`/carburant/citernes`, autorisation d'une aire par `definir_aire_distribution`), derogations HSE de distribution (`/rh-hse/derogations-carburant`), revenu admis et manque a gagner (`/finance/manque-a-gagner`), Tarifs et couts (`/finance/tarifs-couts`, lecture seule : tarifs en vigueur a une date, historique des versions, prix du litre de chaque livraison CBG et moyenne ponderee par devise, cout moyen par cuve ; une modification passe par un avenant du dossier contractuel).
- **Bareme de jauge des cuves** (fusion `dd2f2e6`) : onglet « Bareme de jauge » de la fiche cuve ; collage d'un tableau hauteur-volume controle avant envoi (memes regles que `definir_bareme_cuve`), essai d'une hauteur, baremes remplaces consultables. Sans migration.
- **Changement de comportement (D-095 desormais applique)** : le controle « tare de reference validee » est vrai seulement si une tare validee existe a la date du voyage. Une affectation d'un camion sans tare validee exige une derogation motivee au Dispatch ; l'enchainement direct d'un voyage est desactive pour ce camion, avec un avertissement. **Les tares des camions doivent etre validees avant les premieres affectations reelles.**
- **Base vie** : un poste demarre (« en cours ») autorise la sortie comme un poste ouvert. Le chauffeur controle est celui du voyage du camion dont la fenetre de poste contient l'heure de sortie (sinon le voyage du jour dont la fenetre vient de se terminer, en retard, sinon le prochain), quel que soit l'etat de son poste ; si ces voyages ont des chauffeurs differents, le chef choisit le voyage dans l'ecran (celui du poste affiche est propose). La sortie est rattachee au poste ouvert du voyage ; pointer depuis un autre poste ouvert est refuse. Le retour suit le poste de sa sortie. Un camion sorti a un poste anterieur et jamais revenu reste « sorti » dans l'equipe d'un autre poste.
- **Limite connue de la base vie** : la fenetre en cours l'emporte sur un voyage du jour en retard du meme camion ; pour sortir sur le voyage en retard, le chef le designe dans l'ecran (le depart reste controle par `garde_depart_ressources`).
- **Distribution de carburant** : une derogation HSE ne peut pas etre accordee par le saisisseur ni par l'auteur d'une correction ; un stationnement de citerne anterieur a une distribution deja saisie dans l'aire precedente est refuse (saisir l'heure reelle).
- **Revenu** : un voyage admis dont le tarif n'est pas lisible par l'utilisateur (droits sans le module contrats) est compte « tarif non lisible », jamais « sans tarif ».
- **Annuaire des engins (D-281)** : les immatriculations des voyages, releves et tickets sont lues dans `vehicles` ou, a defaut de droit Flotte, dans l'annuaire `engins_contrats_finance` ; la liste des voyages sans tare est lisible par les roles contrats et finance.
- Migrations : 20270119090000, 20270119100000, 20270120090000, 20270120100000, 20270120110000 (additives ; aucune n'est appliquee nulle part au 2026-12-08, sauf mise a niveau de la recette apres fusion).
- Erratum du 2026-12-08 (D-070) : les cinq migrations ci-dessus ont ete appliquees en recette le 2026-12-07 a 23:50Z par Codex (version du commit 95fedf8). Les correctifs ulterieurs de la sortie de base vie sont donc portes par une nouvelle migration, 20270120120000 (base_vie_voyages_retenus, pointer_base_vie) ; 20270119090000 est revenue a sa version appliquee. Aucune n'est appliquee en production.

## Version non deployee : lots R3 et R4 du recentrage (journee de shift, carburant), 2026-12-07

Ce qui change a la mise en ligne (apres R2 ; mise en ligne par le proprietaire) :
- Base vie : le chef de poste ouvre son poste ; une sortie de camion n'est acceptee que sur un poste ouvert, pour un camion operationnel, controle avant depart fait (si exige) et chauffeur apte ; une sortie sans voyage est acceptee mais apparait en exception. Un camion sorti sans retour pointe reste « Sorti de la base vie » sur la carte et n'est jamais propose au Dispatch.
- Cloture du poste : chaque camion non revenu devient une exception attribuee au chef de poste ; les exceptions non resolues passent au poste suivant.
- Preparation du poste : neuf compteurs calcules par le serveur, valeur absente affichee « — », source et heure du calcul.
- Carburant : bareme de cuve versionne et jauges a la reception ; citerne liee a son camion porteur du meme site ; distribution par la citerne seulement depuis une aire de distribution, refusee a un camion en mouvement, et soumise a une derogation HSE accordee par un autre compte pour un camion charge ou bloque HSE. Les ecrans de ces gestes ne sont pas encore livres (serveur seulement).
- Indicateurs : revenu admis par voyage et manque a gagner par motif (vues serveur, sans ecran a la date).
- Migrations : 20270119090000, 20270119100000, 20270120090000, 20270120100000 (additives ; retour arriere decrit en D-280, point 7).

## Version deployee hors mandat : lots R0 et R1 en base de production, 2026-12-07

- Deploiement fait par la session enterprise le 2026-12-07 de 01:08Z a 01:18Z, sans l'accord du proprietaire (mandat de recentrage, section 9, arret 1). Sauvegarde `sigtb-20261207T010816Z.dump`.
- Base : migrations 20270116090000 et 20270116100000 (R0), 20270117090000 (D-277, etat operationnel calcule et refus d'affectation et de depart sur blocage HSE), 20270117100000 (D-278, imputations CBG et partagee) ; pgTAP 143 fichiers sur 143.
- Interface : **non deployee**. La release `bcc86c6` sert l'interface compilee le 2026-11-29 06:03Z (comme les releases du 2026-12-03). Effet visible : etats de flotte D-277 affiches en code brut et absents des totaux (Flotte, Jumeau, Cycles, fiche GPS) ; ecrans R1 (etat calcule, dossier equipement, imputations) absents.
- A faire par le proprietaire : `SIGTB_CIBLE=r1-interface bash deploy/vps/r0/deployer.sh` (plan maitre, section 0, encadre du 2026-12-07).

## Version non deployee : lot R1 du recentrage (disponibilite et dossiers), 2026-12-06

Ce qui change a la mise en ligne (apres R0 ; mise en ligne par le proprietaire) :
- **Etat operationnel calcule** (D-277) : chaque engin a un etat parmi neuf (disponible, preaffecte, en poste, en rotation, en attente, immobilise, bloque HSE, indisponible, inconnu), avec motif et heure de debut quand elle est connue ; le statut du registre reste affiche a part. Carte, cycles de flotte, jumeau, suivi GPS, intelligence de flotte, Dispatch et fiche engin le montrent.
- **Refus du serveur** : un camion ou un engin de chargement bloque HSE (defaut bloquant ouvert, ou pneu critique si la regle est activee) ne peut plus etre affecte a un voyage du jour ou a venir, ni partir ; un camion sans statut au registre ne peut plus etre affecte. Le Dispatch explique le refus et la conduite a tenir.
- **Regle pneu** : Parametres > Pneus, « Blocage de l'affectation (Dispatch) », desactivee par defaut (a valider par le responsable maintenance).
- **Imputations d'immobilisation CBG et partagee** (D-278) : a la declaration et dans la fiche FIMM. Un arret CBG n'ouvre pas de demande Neemba ; un arret partage l'admet, sans repartition calculee. Rapport loueur, etat Neemba et disponibilite montrent ces heures a part ; le controle des factures Neemba signale le partage sans changer aucun montant.
- **Dossier equipement** dans la fiche engin (pneus montes, tare de reference, traceur GPS, maintenance, etiquette QR, defauts) ; **historique d'affectation** dans la fiche chauffeur.
- Migrations `20270117090000`, `20270117100000` (additives) ; aucune donnee modifiee.

## Version non deployee : lot R0 du recentrage (coherence), 2026-12-06

A mettre en ligne par le proprietaire avec `deploy/vps/r0/deployer.sh` (procedure et retour arriere en tete du script). Ce qui change a la mise en ligne :
- **Interface a jour** : la version servie depuis le 2026-12-03 est une ancienne compilation (index.html du 2026-11-29) ; la mise en ligne publie l'interface de `main`, dont la navigation par niveaux (D-260) et la saisie rapide (D-262), puis verifie octet pour octet ce que sert le site.
- **Matrice des roles (D-275)** : deja en vigueur en production ; sa version est seulement enregistree (aucun droit modifie par cette etape).
- **Lecture des pieces de leur domaine pour les roles contrats et finance (D-276)** : le charge de contrats et le comptable revoient les engins de leur site (releves kilometriques, validation des distances, remplissage des engagements) ; le comptable revoit les factures du loueur et les bons de commande a payer ; le charge de contrats revoit les immobilisations pour le controle du loueur. Lecture seule, sans les modules Flotte, Achats ou Maintenance.
- **Administrateur borne a la licence** (migration `20270116090000`) : deja en vigueur en production (posee hors migration) ; la migration la rend reproductible en recette et au rejeu, sans changement de comportement en production.
- **Mise hors ligne** : les fichiers de l'interface deja en cache restent servis hors reseau (service worker, `ignoreVary`).

## Version deployee : seuils des previsions valides (D-245), 2026-11-29

- Les 19 seuils, fenetres, poids et bornes de fiabilite des previsions (D-244) sont valides par le proprietaire a leur valeur proposee ; l'onglet « Seuils et poids » les affiche « confirme ». Validation tracee au journal des parametres ; migration `20270115090000_validation_seuils_previsions`.

## Version non deployee : lecture OCR des tickets CBG (D-243), 2026-11-29

- Pesee CBG, « Lire un ticket (photo) » et lien depuis la fiche voyage : la photo est lue dans le navigateur (tesseract.js 7.0.0, fra+eng), deposee en piece du voyage ; les champs proposes (ticket, date et heure, immatriculation, brut, tare, net, unite, site) portent un niveau de confiance ; la personne corrige puis confirme (ticket rattache par `rattacher_ticket_cbg`) ou rejette avec motif.
- Migration `20270113120000_ocr_tickets_cbg` : gabarits versionnes, lectures tracees ; pgTAP 256.
- Gabarit fourni : essai, non calibre ; calibrage a faire sur les premiers tickets reels (specification `docs/specs/SIGTB_OCR_TICKETS_CBG.md`, section 6).
- Premier usage sur un poste : environ 12 Mo de moteur (servi par SIGTB) et les donnees de langue (jsdelivr), gardes en cache ensuite.

## Version non deployee : lot T1, premiere livraison (D-192), 2026-11-23

Chiffres qui changent a la lecture (aucune facture reelle n'existe a ce jour, D-190) :
- **Tonnes livrees** (tableau de bord, planification, indicateurs) : meme regle que le centre de pilotage. Un voyage reconcilie compte pour son tonnage retenu ; sinon son tonnage provisoire (releve CBG rapproche, ticket CBG, pesee d'arrivee, releve KOGON) ; un voyage sans poids n'est jamais compte pour 0.
- **Facture CBG** : un avenant signe en cours de periode n'est plus applique aux voyages anterieurs ; une ligne par version du contrat.
- **Controle des factures Neemba** : les engins factures a l'heure sont controles sur les heures productives des fiches validees. Une fiche validee sans heures productives rend la ligne "a completer". Nouveau reglage : tolerance du controle (Parametres).


> **Erratum du 2026-11-15 (D-070).** Des entrees de ce document portent les dates du 2026-11-16, du 2026-11-17 ou du 2026-11-18. Ces dates sont fausses : le travail correspondant a ete fait le 2026-11-15. L'horodatage des commits et l'heure du serveur, lus par `date -u`, le confirment. Les entrees sont laissees telles quelles pour la tracabilite ; seul cet erratum les corrige. Les numeros de migration `20261116...` a `20261120...` sont des identifiants de sequence, pas des dates : les versions deja appliquees en production ne sont pas renommees.


Versions déployées sur https://sigtb.infranetgn.com. Le détail des étapes de chaque mise à jour est dans [SIGTB_2.0_HEBERGEMENT_VPS.md](SIGTB_2.0_HEBERGEMENT_VPS.md), section 11.

## 3ff151d (2026-11-17) : pesée CBG à deux sources (D-081, PR #104)

- Le relevé officiel CBG et la fiche terrain de l'agent KOGON sont conservés séparément, puis rapprochés automatiquement ; la fiche KOGON ne remplace jamais le ticket CBG.
- Menu « Pesée CBG » en quatre onglets : relevés officiels CBG, fiches terrain KOGON, rapprochement côte à côte, anomalies et validations.
- Import du relevé CBG contrôlé (colonnes, doublons, fichier déjà importé), annulation motivée réservée à la facturation.
- Une ligne de facture ne prend jamais en silence le poids KOGON : relevé CBG absent ou ambigu, la ligne est bloquée jusqu'à décision motivée.

## 33ab8ef (2026-11-16) : fenêtres de saisie (PR #102)

- Toutes les fenêtres de saisie et de détail : boutons du bas toujours visibles, contenu qui défile, fermeture par Échap, utilisables sur téléphone.
- La fiche voyage s'ouvre au centre de l'écran ; les erreurs s'affichent en haut de la fenêtre.

## 58ad8db (2026-11-16) : référentiels, comptes et contrats (D-079, PR #101)

- Modifier un site ne lui fait plus perdre son organisation ; coordonnées GPS facultatives.
- Un compte se crée avec un site (accès à tous les sites seulement avec motif) ; désactivation et réactivation motivées et tracées ; le dernier administrateur est protégé.
- Contrats : plus de suppression d'un tarif en vigueur ; un tarif change par avenant, jamais sur une période déjà facturée ; un contrat ne devient actif qu'avec au moins un tarif.

## 8dec42c (2026-11-16) : défauts bloquants de la chaîne J1 (D-078, PR #100)

- Écran des shifts (création, modification motivée, journal).
- Ticket CBG rattachable aux trajets entre sites ; une pesée sans ticket est refusée.
- Réconciliation : un poids supérieur à la capacité du camion n'est jamais facturable ; une décision « facturable » est annulée si une anomalie apparaît ; deux réconciliations ne couvrent plus les mêmes sites sur la même période.
- Montants en francs guinéens sans décimales ; menus Budgets et Évaluation Neemba visibles pour les bons rôles.

## 2ad3c29 (2026-11-16) : centre des décisions et prévention HSE (D-068, PR #99)

- Centre des décisions : alertes et validations selon votre site, comparaison de périodes, export.
- Prévention HSE : plans de prévention (signés par une autre personne que leurs rédacteurs), inspections, équipements de protection.

## 64e0961 (2026-11-16) : menu carburant (PR #98)

- « Pleins et cuves » devient « Distribution aux engins », « Stocks et cuves » devient « Réceptions, cuves et inventaires ».
- Bandeau du parcours d'un litre en six étapes en tête de chaque écran carburant.

## a909074 (2026-11-16) : organisation et délégations (D-064, PR #97)

- Affectations de sites, délégations temporaires de droits, journal des connexions.
- Séparation des tâches étendue aux délégations : on ne valide pas ce qu'a saisi la personne à qui l'on a délégué.

## Purge de la démonstration (2026-11-16, D-076)

- Les données de démonstration ont été supprimées et le bandeau retiré : la plateforme est vide et prête pour la première saisie réelle. Les comptes existants sont conservés.

## 3bbfded (2026-11-16) : clauses, budgets, export comptable et évaluation Neemba (D-065, PR #90)

- Contrats : clauses calculées (pénalités, bonus) proposées à partir des rapports de performance remis, appliquées par facture ou avoir, renonciation contrôlée par une seconde personne.
- Un avoir ne peut plus dépasser le reste de la facture.
- Budgets par site et suivi engagé / dépensé ; export comptable ; évaluation périodique de Neemba.

## 3dc77d4 (2026-11-16) : dispatch, voyages et infractions (D-066, PR #88)

- Dispatch : affectation de plusieurs voyages en une fois (chaque ligne acceptée ou refusée avec sa raison), enchaînement du voyage suivant d'un camion livré, avertissement quand le chauffeur fait l'objet d'une sanction de conduite active.
- Voyages : durées par étape, statistiques des trajets, rapport des voyages, selon votre site.
- Chauffeurs : registre des infractions et décisions de sanction, numérotées et journalisées.

## 4eb12e6 (2026-11-16) : cloisonnement par site renforcé (D-075, PR #87)

- Un utilisateur affecté à un site ne voit plus les événements de voyage, tickets CBG, immobilisations, pointages, objectifs, livraisons et stocks de carburant ni les positions GPS des autres sites ; un ticket reste visible du site de départ comme du site d'arrivée.
- Le dispatch refuse le camion, l'engin ou le chauffeur d'un autre site.
- Les positions GPS ne peuvent plus être saisies depuis le navigateur : elles viennent seulement des boîtiers.

## 75d94bf (2026-11-16) : purge de la démonstration (D-074, PR #85)

- La purge des données de démonstration suit désormais les liens entre tables : elle retire aussi ce qui a été créé sur la démonstration dans l'interface (voyages préparés, fiches, postes, objectifs de test), et s'arrête en listant toute donnée réelle qui y serait rattachée.
- `demo.sh apercu` montre ce qui serait supprimé, sans rien modifier ; la purge exige la confirmation du nombre de lignes affiché. La purge réelle reste une décision du propriétaire.

## bbf795a (2026-11-16) : planification avancée (D-063, PR #84)

- Planification : ventilation d'un objectif par destination et par contrat, simulation des besoins en camions à partir des durées de cycle observées, clôture de la journée avec causes d'écart, rapport de production, comparaison des shifts.
- La clôture exige une cause dès que le réalisé est sous l'objectif, ou qu'un objectif a été annulé ou révisé à la baisse ; la séparation des tâches est réglable (`planification_cloture_separee`).
- Chaque utilisateur ne voit que les objectifs et simulations de son site.

## 833e253 (2026-11-16) : tables héritées archivées (D-071, PR #83)

- 38 tables héritées de l'outil d'origine, vides et sans usage, sont archivées (réversible) ; les 9 tables encore lues (capteurs, trajets, géorepérage, actions rapides, déchets) ont des règles d'accès explicites par site.
- La clé d'authentification des boîtiers IoT n'est plus lisible depuis le navigateur.

## 16f149e (2026-11-16) : corrections de sécurité et d'intégrité (D-072, D-073, PR #79 à #81)

- Revue indépendante a posteriori des lots D-041 à D-062 : une quinzaine de défauts majeurs corrigés. Lectures et saisies bornées au site (carburant, stocks, relevés CBG, ordres de travail, rapports figés) ; fonctions internes plus appelables depuis le navigateur ; suppression et vidage de tables retirés aux comptes.
- Achats et paiements : l'approbateur d'un bon ne peut pas en être l'auteur ; un bon issu d'une consultation reprend exactement l'offre retenue ; paiement revérifié au moment de la décision et de l'exécution.
- Exploitation : habilitations du chauffeur contrôlées à toute affectation à un voyage ; une immobilisation avec intervention Neemba en cours ne s'annule ni ne se clôture sans validation de la remise en service ; une fermeture de site planifiée peut être levée avant son début ; relève de chauffeurs possible sur un même camion.
- Indicateurs : une immobilisation annulée n'est plus comptée ouverte ; un domaine non lisible est affiché « Non visible avec vos droits de lecture » au lieu de 0.
- Restauration des sauvegardes : les droits d'accès sont désormais restaurés à l'identique (auparavant, une restauration rouvrait les fonctions internes).
- Erreurs TypeScript à 0.

## 5ef4ab6 (2026-11-18) : écrans hérités corrigés (D-061, PR #76)

- Ordres de travail : numéro attribué par le serveur, annulation motivée, pièces sorties du registre des stocks (plus de second inventaire).
- Maintenance préventive, présences, recherche globale et géorepérage réécrits sur les colonnes réelles ; plus de suppression ni de valeur par défaut inventée.
- Paramètres : seuls les réglages réellement lus par le serveur, avec leur effet ; les réglages de séparation des tâches, de tolérance CBG et des fournisseurs deviennent réglables.

## f59a4b0 (2026-11-18) : rapports et coûts directs (D-058, PR #75)

- Rapports : journalier, de shift, mensuel avec tableau jour par jour, loueur (Neemba) et client (CBG), calculés par le serveur sur les données réelles, selon vos droits et votre site. Une donnée absente ou hors droits est signalée, jamais remplacée par 0.
- Export CSV et impression ; un rapport peut être figé et numéroté (RAP).
- Coûts : « Nouvelle dépense » enregistre réellement la dépense (devise obligatoire) ; une dépense s'annule avec motif ; totaux par devise.

## eca55e3 (2026-11-18) : fournisseurs (D-059, PR #74)

- Fournisseurs : répertoire et fiche détaillée (contacts, catégories, documents administratifs avec alerte d'échéance, évaluations, historique des commandes et des paiements, journal) ; aucune suppression physique.
- Évaluation périodique sur une grille pondérée définie par l'administrateur ; suspension et réactivation motivées : un fournisseur suspendu ne reçoit plus de bon de commande.
- Consultations de prix : offres de plusieurs fournisseurs, comparaison, sélection motivée qui prépare le bon de commande brouillon.

## 24dd140 (2026-11-18) : flotte (D-062, PR #73)

- Registre des véhicules réécrit : propriété (KOGON, loué, sous-traitant ; « non renseignée » tant qu'elle n'est pas saisie), loueur, exploitant, transporteur, contrat de location et statut opérationnel calculé.
- Fiche d'engin consolidée (immobilisations, interventions Neemba, pneus, pleins, contrôles) ; suspension, remise en service et réforme motivées et journalisées. Un engin suspendu est indisponible au dispatch.
- Alertes des documents de véhicule expirés ou expirant sous 30 jours ; archivage au lieu de la suppression.
- Plein isolé enregistré par le serveur ; le choix d'une cuve suivie crée la sortie à valider au registre carburant.

## f79e708 (2026-11-18) : moyens généraux et patrimoine (D-060, PR #72)

- Stocks & Achats > Moyens généraux et patrimoine : registre des biens (matériel, mobilier, équipements, outillage, véhicules administratifs) et fiche avec tout l'historique.
- Affectation, remise, restitution, transfert entre sites, constat d'état, réparation, réforme motivée ; la dernière opération s'annule avec motif.
- Inventaire physique par site : manquants, biens d'un autre site, réformés retrouvés, non référencés ; le registre n'est jamais corrigé automatiquement.
- Amortissement linéaire seulement si la valeur, la date d'acquisition et la durée sont saisies.

## 9cf47cf (2026-11-17) : centre de pilotage (D-057, PR #70)

- Centre de pilotage : indicateurs de production, tickets, flotte, carburant, maintenance, HSE, achats et finance, filtrés par période et site.
- Chaque indicateur affiche sa source, sa fiabilité (mesuré, partiel, sans données), sa période et son heure de calcul ; export CSV.

## debf876 (2026-11-17) : mes validations et notifications (D-056, PR #68)

- Mes validations : tout ce qui attend votre décision (bons de commande, paiements, carburant, postes, interventions Neemba, écarts CBG, factures à signer, actions en retard), selon vos droits ; compteur dans la barre supérieure.
- Notifications personnelles quand une décision vous concerne (bon ou paiement approuvé ou rejeté, anomalie au contrôle, clôture de poste validée).

## 48d2cf0 (2026-11-17) : paiements fournisseurs (D-055, PR #67)

- Contrats & Finance > Paiements fournisseurs : pièces payables (factures Neemba contrôlées, bons de commande reçus) avec reste à payer.
- Bon à payer plafonné au reste, approuvé par une autre personne, puis paiement exécuté saisi avec sa référence bancaire.
- Contrôle a posteriori par une troisième personne. SIGTB ne déclenche aucun paiement.

## 04140d7 (2026-11-17) : HSE (D-054, PR #66)

- RH & Sécurité > Contrôles avant départ : liste de points fixée par l'administrateur, résultat calculé (conforme, avec réserves, non conforme).
- Quand l'administrateur l'exige, un camion ne part pas au chargement sans contrôle du jour, ni après un contrôle non conforme.
- Incidents réécrits : déclaration numérotée, analyse de la cause, actions correctives suivies (retards signalés), clôture.

## 7f11af4 (2026-11-17) : circuit achat (D-053, PR #65)

- Achats : bon de commande en brouillon, soumis, puis approuvé ou rejeté (avec motif) par une autre personne que le demandeur.
- Réception partielle ou totale par le magasin : quantités reçues et refusées (motif), entrée automatique en stock au prix de la commande.
- Une réception erronée s'annule avec motif : le stock est corrigé. Un bon partiellement reçu peut être soldé.

## 165d2ea (2026-11-16) : cycle de vie des pneus (D-052, PR #64)

- Pneus : registre réécrit ; chaque pneu a son historique (entrée, montage, permutation, inspection, démontage, réparation, rechapage, réforme).
- Un seul pneu par position d'un engin ; une erreur se corrige en annulant la dernière opération, avec motif.
- Km parcourus et coût au km affichés seulement quand les compteurs et le prix sont saisis.
- Alertes de profondeur et d'inspection selon les seuils fixés par l'administrateur.

## 2d5c3cb (2026-11-16) : habilitations des chauffeurs (D-051, PR #63)

- Flotte > Habilitations chauffeurs : visites médicales, formations, habilitations engins, accès sites, avec échéances ; révocation motivée.
- Alertes des habilitations expirées ou expirant sous 30 jours.
- L'administrateur choisit les habilitations exigées : le dispatch refuse alors un chauffeur non habilité.

## 6b55549 (2026-11-16) : tickets et relevés CBG (D-050, PR #62)

- Exploitation > Tickets CBG : import du relevé CBG en CSV, conservé tel que reçu.
- Rapprochement ticket par ticket : écart de poids, autre camion, autre date, ticket inconnu, ticket absent du relevé ; décision motivée (accepté ou litige) sur chaque anomalie.
- Liste des voyages livrés sans ticket et registre des tickets intégrés.

## b2d81d8 (2026-11-16) : interventions Neemba (D-049, PR #61)

- Maintenance > Interventions Neemba : demande d'intervention depuis une immobilisation (canal, référence, délai contractuel), prise en charge, fin avec rapport et pièces.
- Délai de prise en charge affiché ; dépassement du délai contractuel signalé.
- Remise en service validée par une autre personne : l'immobilisation se clôt et l'engin redevient disponible.

## db7709c (2026-11-15) : postes de travail (D-048, PR #60)

- Exploitation > Postes de travail : ouverture d'un poste par shift et par site, avec les consignes du poste précédent.
- Équipe et présence (retard, absence motivée), journal des événements du poste.
- Clôture avec consignes pour le poste suivant et bilan figé (objectif, livré, voyages, présences) ; validation par une autre personne ; rapport imprimable.

## d11cf3c (2026-11-15) : infrastructures et fermetures de site (D-047, PR #59)

- Exploitation > Infrastructures et fermetures : points de chargement, dépôts, ponts-bascules, stations, ateliers, avec leur capacité.
- Fermeture temporaire d'un site, motivée et levée avec motif ; le dispatch refuse les affectations vers ou depuis un site fermé.

## c1f4bfe (2026-11-15) : périmètre site étendu (D-046, PR #58)

- Un administrateur affecté à un site ne voit plus les données des autres sites.
- Pleins, maintenance, pneus, documents, incidents, pesées et alertes suivent le périmètre du site.

## d34b10c (2026-11-15) : double authentification (D-045, PR #57)

- Menu du profil > Sécurité du compte : activer la double authentification avec une application (Google Authenticator, Microsoft Authenticator, Authy).
- À la connexion, le code à 6 chiffres est demandé aux comptes qui l'ont activée.
- L'administrateur peut ensuite exiger la double authentification pour les opérations sensibles (droits, rectification de ticket, signature de facture).

## 7abf1b6 (2026-11-15) : stocks magasin (D-044, PR #56)

- Quantités par article et par dépôt calculées depuis les mouvements ; plus aucune quantité saisie à la main.
- Entrées, sorties (bornées au stock disponible), transferts, retours, inventaires motivés, annulation par contre-mouvement.

## 6e88e61 (2026-11-15) : kilométrage des voyages (D-043, PR #55)

- Écran Exploitation > Kilométrage : relevés d'odomètre par voyage (départ chargé, arrivée dépôt, fin de rotation), corrections motivées, distance mesurée, distance de référence.
- Distance validée par une autre personne ; motif obligatoire si elle s'écarte de la mesure ou si la mesure manque.
- Contrôle des factures Neemba au km sur les seules distances validées ; règle du retour à vide à renseigner sur chaque tarif au km.

## 94ce255 (2026-11-15) : assainissement (D-042, PR #54)

- Plus de suppression d'enregistrements métier depuis l'application : annulation, désactivation, retrait ou clôture à la place.
- Bons de commande numérotés par le serveur ; écran achats sur les colonnes réelles.
- Portail client fabriqué et onglets pneus aux chiffres codés en dur retirés.

## 8144424 (2026-11-15) : registre carburant (D-041, PR #51)

- Stocks et cuves : le stock est calculé à partir des mouvements validés ; plus aucun solde saisi à la main.
- Réception d'une livraison CBG avec volume mesuré, volume accepté et motif d'écart.
- Transferts entre cuves et citernes, distributions depuis la fiche carburant, inventaires avec ajustement.
- Chaque saisie est validée par une autre personne ; une erreur se corrige par annulation (contre-mouvement).

## feda997 (constaté en production le 2026-11-15)

PR #45 à #50 : carburant livré par CBG et contrôle des factures (D-034), ticket de pesée CBG source et rectification auditée (D-037, remplace D-035), périmètre site en lecture et en écriture (D-038, D-039), socle MFA/AAL inactif par défaut (D-040).

## 921d583 (2026-11-12)

Droits par utilisateur (D-036), facturation par engin au kilomètre ou à l'heure (D-033).

## b833583 (2026-11-11)

Contrôle des factures Neemba sur les heures pointées et le tarif du contrat, notification d'écart, régularisations (D-032).

## 4132dfb (2026-11-11)

Engagements contre réalisé, rapport de performance, recouvrement et relances, comités, tableau de bord du chargé de contrats (D-031).

## af80816 (2026-11-11)

Remise à niveau sur données réelles : ingestion IoT durcie, analyses carburant et flotte, suppression des maquettes (D-030).

## 50745b4, 16d6500, cda275a (2026-11-11)

Réconciliation mensuelle et factures CBG signées par le DG (D-029) ; fiches terrain (D-028) ; immobilisations (D-025) et dossier contractuel (D-026).

## 51db029, 32c1d89 (2026-11-10)

Planification (D-023), dispatch (D-024), cycle de voyage à 18 états (LOT 06).

## 0ded569 (2026-11-09)

Première mise en production : pile Supabase auto-hébergée, base de référence (D-017), sécurité Tranche 0 et matrice des rôles (D-012).

## Mise en production du 2026-12-09, 09:53Z : `c36895f` (troisieme lot de la refonte D-286)

Mon travail et Postes de travail sur maquette ; fiches du kit (HSEC 1 et 2, pointage chargement, pesage) visibles dans Saisies rapides avec lieu de saisie, d'enregistrement et modules alimentes ; rapports rapides ; cartes du tableau de bord compactes. Sans migration. Sauvegarde sigtb-20261209T094130Z.dump, pgTAP 154/154, release precedente 9423dab conservee.

## Mise en production du 2026-12-09, 12:03Z : `b75cdd1` (quatrieme lot de la refonte D-286)

Voyages et Rotations sur maquette (tuiles par phase, chiffres cles du jour, performance des rotations) ; tableau de bord en tour de controle (resume executif en tuiles avec source, periode, fiabilite et heure ; production journaliere ; situation operationnelle des engins ; priorites de decision). Sans migration. Sauvegarde sigtb-20261209T114805Z.dump, pgTAP 154/154, release precedente c36895f conservee. Non verifie : campagne E2E arretee a 9/28 sur ordre du proprietaire (tests apres conception) ; specs du tableau de bord non relancees apres la correction de la courbe.

## Mise en production du 2026-12-09, 12:56Z : `d42ed11` (cinquieme lot de la refonte D-286)

Carburant sur la maquette : vue d'ensemble d'un jour choisi (six tuiles avec source et heure, distributions du jour, consommation sur sept jours en litres valides et non valides empiles, alertes, actions rapides dont « Saisir une distribution », jauges de performance, stock de debut et de fin de journee) et onglet « Distributions » pour la liste du mois. Centre de controle en tour de controle a huit espaces ; espaces Direction generale, Exploitation et shifts, Production et CBG remplis ; blocs historiques ranges par espace. Sans migration. Sauvegarde sigtb-20261209T124045Z.dump, pgTAP 154/154, release precedente b75cdd1 conservee.
