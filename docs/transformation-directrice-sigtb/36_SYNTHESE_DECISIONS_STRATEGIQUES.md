# 36. Synthese et decisions strategiques

Mission d'etude du 2026-11-22 au 2026-11-23. Aucun code, aucune donnee, aucun deploiement modifie. 36 documents, un prototype isole, trois registres.

## 1. Le verdict en une page

**SIGTB n'a pas besoin d'etre reconstruit. Il a besoin d'etre unifie.** Le socle serveur est reel et correct dans son principe : chaque ecran s'appuie sur des tables et des fonctions existantes ; le cycle du voyage, les fiches en quatre gestes, le moteur documentaire, le centre de controle et la synchronisation mobile sont en production (doc 01). Les meilleures solutions minieres (MineStar, Wenco, DISPATCH, Pitram, Maximo) ne different pas de SIGTB par le nombre de modules, mais par trois disciplines que SIGTB n'applique pas encore partout (doc 03) :

1. **Une seule porte par donnee** : aujourd'hui le ticket CBG entre par cinq portes, le tonnage a deux formules, la cloture du shift deux boutons.
2. **Une seule file par responsable** : trois canaux d'alerte, une boite de validations incomplete, huit points d'entree de pilotage.
3. **Une regle serveur derriere chaque ecriture** : 44 ecritures partent encore du navigateur sans fonction ni journal metier.

Le produit visible (navigation, pages, design, performance, mobile) doit ensuite etre mis au niveau, sans nouvelle dependance et sans big bang.

## 2. Reponses aux 30 questions du mandat

| # | Question | Reponse | Document |
|---|---|---|---|
| 1 | Ce que SIGTB possede | 129 migrations, 314 tables publiques en 15 domaines, environ 959 fonctions, 53 dossiers d'ecran (erratum de la relecture du 2026-11-23 : 51), app Android, 81 fichiers pgTAP, 398 tests unitaires comptes statiquement (405 executes par vitest), 158 tests E2E dans 50 specs | 01, 02, 27 |
| 2 | Ce qui fonctionne ou non | Chaine J1 developpee et deployee ; aucun element utilisable ni valide (pas de donnees reelles, pas de PV) ; ecrans casses : paie, cartes sur tables GPS abandonnees | 02, 07 |
| 3 | Defauts | 24 risques classes (R-01 a R-24), 9 corrections urgentes | 07, CORRECTIONS_URGENTES |
| 4 | Doublons | Pilotage 8, cartes 6, ticket CBG 5, impression 6, alertes 3, cycles de fiche 2, moteurs de recommandation 2 | 07, 33 |
| 5 | Processus mal organises | Double signature facture, rotation sans statut administratif, cloture sans lien facture, valideurs sans file, aucun delai | 05, 14 |
| 6 | Meilleures pratiques | 20 pratiques classees, sources consultees le 2026-11-22 | 03 |
| 7 | Fonctionnalites a ajouter | Statut administratif de rotation, centre de taches complet, imputation des couts, disponibilite mecanique et operationnelle, rapports tickets non rapproches et cout par engin, gardes de route, module de droit HSE | 09, 11, 33 |
| 8 | A fusionner | Voir 4 ; documents d'engin dans le moteur documentaire ; evaluations fournisseurs et Neemba | 33 |
| 9 | A reconstruire | Aucun module entier ; les listes (pagination serveur), les referentiels (ecriture serveur) | 33 |
| 10 | Nouvelles procedures | Une porte par donnee, signature unique, delais et relances, fin de poste guidee, separation proposant/validateur sur la tare | 05, 14 |
| 11 | Ecrans a concevoir | Mon travail, centre de pilotage a vues, fiche engin nouvelle generation, console dispatch, rapprochement | 16, 24 |
| 12 | Pages et routes | Catalogue complet par pilier, en francais, gardes de droits | 20 |
| 13 | Design system | Tokens en variables CSS, roles semantiques, niveaux de verite visibles (neuf, plus `estime` propose par la relecture ; correspondance doc 05 section 0 bis), orange reserve aux actions | 18 |
| 14 | Tableaux de bord | 16 tableaux par direction, chaque KPI avec formule, source, periode, fraicheur | 12 |
| 15 | Rapports a automatiser | Catalogue journalier a annuel ; prioritaires : tickets non rapproches, disponibilite, cout par engin ; un seul modele de rapport de production | 11 |
| 16 | Fiches | les 26 objets demandes sont couverts par 25 fiches papier actives du modele des quatre gestes et 15 documents de controle ou officiels, avec signatures, validations et formats (doc 10, sections 2 a 4 ; precision de la relecture du 2026-11-23) | 10 |
| 17 | Outils de gestion | Rapprochement avec tolerance et motif, imputation des couts, budgets et ecarts | 15 |
| 18 | Regles et workflows | Circuits par famille, delegations, delais, centre de taches | 14 |
| 19 | Responsabilites | RACI par processus ; fonctions terrain a rattacher (KD-05) | 06 |
| 20 | Modele de donnees | Modele conceptuel par domaine, proprietaire unique par objet, niveaux de verite | 08, 27 |
| 21 | API | Inventaire RPC, evenements metier normalises sur les journaux existants | 28 |
| 22 | PWA | Service worker maison etendu, IndexedDB, liste explicite de l'hors ligne | 22 |
| 23 | Android | Hybride : natif pour la tablette du camion, PWA ailleurs | 23 |
| 24 | GPS et cartographie | Leaflet, tuiles du site hebergees, PostGIS seul moteur, pistes en referentiel propre | 29 |
| 25 | Dispatch | Modes manuel, assiste (v2 serveur), simulation etiquetee ; jamais automatique | 05, 33 |
| 26 | Telematique | Premiere source : API constructeur ISO 15143-3 des chargeuses (accord Neemba) ; boitiers sur declencheur | 30 |
| 27 | Innovations utiles | Rejeu de poste sur frise, signalement de destination inattendue, alertes sans correction automatique | 03 |
| 28 | Couts et dependances | Pas de licence miniere ; abonnement constructeur et SIM si telematique ; stockage objet pour la sauvegarde | 03, 30, 31 |
| 29 | Risques et securite | Sauvegarde hors serveur absente, revues suspendues, MFA inactive, ordre des migrations, fonction aleatoire exposee | 31, CORRECTIONS_URGENTES |
| 30 | Ordre des travaux | T0 fondations, T1 une porte par donnee, T2 ecritures et performance, T3 validations, T4 produit, T5 couts et pilotage, T6 mobilite, T7 sur declencheur | 33 |

## 3. Decisions strategiques recommandees

1. **Unifier avant d'etendre** : aucun nouveau module avant la fermeture des lots T0 a T3 (chaine J1 coherente et prouvee).
2. **Monolithe modulaire sur Postgres** (TD-01) ; pas de microservices, pas de nouvelle pile.
3. **Principes des grands systemes, pas leurs licences** (doc 03, H-15).
4. **Experience refondue par evolution** : routeur maison etendu, design system par tokens, pages dediees, ecran par ecran (TD-02, T4).
5. **Mobilite hybride** (TD-05) et cartographie souveraine (TD-03, TD-04).
6. **Intelligence par paliers** : regles, alertes, statistiques, puis modeles predictifs apres trois mois de donnees reelles validees (D-190).

## 4. Arbitrages qui reviennent a KOGON

Vingt decisions, chacune avec une option par defaut et sa consequence : `DECISIONS.md` section KD. Les cinq qui bloquent le plus :

| Id | Decision | Defaut |
|---|---|---|
| KD-01 | Cible de la copie de sauvegarde hors serveur | Stockage objet chiffre quotidien |
| KD-02 | Reprise des revues independantes avant la premiere facture reelle | Oui |
| KD-03 | Facture CBG : signature unique du DG | Oui |
| KD-04 | Une seule porte pour le ticket CBG | Import du releve et fiche FCBG |
| KD-15 | Tablette de test reelle et outil de gestion des tablettes | A fournir |

Et les donnees metier sans lesquelles J1 et J2 ne peuvent devenir utilisables : contrats CBG et Neemba (versions, tarifs, definition de l'heure productive, retour a vide), tares validees, echantillon du releve CBG, couts et seuils (`HYPOTHESES_ET_POINTS_A_CONFIRMER.md`, doc 15 section 7).

## 5. Ce qui n'a pas ete fait pendant l'etude

- Aucune correction appliquee, y compris les urgentes (mandat, partie XIX).
- Controles relances le 2026-11-23 (`preuves/controles-2026-11-23.log`) : typecheck 0 erreur ; lint 0 erreur, 41 avertissements ; vitest 402 reussis, 1 echec connu (C-01) ; rejeu de 129 migrations sur 129 ; pgTAP 81 fichiers, 2 774 assertions vertes. Non relances : tests de bout en bout et build Android.
- Relecture independante du dossier : `CONTROLE_CONFORMITE.md` (30 affirmations reverifiees, 11 corrigees).
- Plan detaille : `lots/` (117 tickets planifies de T0 a T6, 10 prepares pour T7 ; 331 a 564 jours pour un developpeur).
- Aucune mesure de temps de chargement reel ni d'usage sur tablette.
- Plusieurs pages d'editeurs n'ont pu etre lues (doc 03, fin) ; leurs principes ne sont pas retenus.
