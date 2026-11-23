# Hypotheses et points a confirmer

Aucune de ces hypotheses n'est codee comme regle metier.

| Id | Hypothese | Motif | Impact | Risque | Confirmation | Responsable |
|---|---|---|---|---|---|---|
| H-01 | La production `cb04383` correspond au code de `ea79b53` (seuls des commits de documentation les separent) | Non verifie sur le serveur pendant l'etude | Constats d'audit valables en production | Faible | Comparer le SHA servi | Agent, au prochain deploiement |
| H-02 | Une definition contractuelle de l'heure productive existe dans le contrat Neemba | Le controle de facture en depend (doc 12 R-10) | Facture Neemba | Fort | Lecture du contrat | Proprietaire |
| H-03 | Le retour a vide est ou non facturable selon le contrat | Variable par contrat (doc 05) | Km eligibles | Fort | Clause par contrat | Proprietaire |
| H-04 | Les tares de chaque camion sont connues et validables | Tonnage net (D-155) | Tonnage | Fort | Fiche de tare par camion | Chef de parc |
| H-05 | Le releve CBG est disponible en fichier exploitable (CSV ou Excel) | Une seule porte pour le ticket (KD-04) | Ressaisie | Moyen | Echantillon reel | Proprietaire |
| H-06 | La facture carburant CBG est payee a part ou compensee sur la facture transport | Imputation des couts (doc 15) | Rentabilite | Moyen | Contrat CBG | Proprietaire |
| H-07 | Les chargeuses Caterpillar disposent d'un abonnement VisionLink et Neemba en detient les donnees | Premiere source telematique (doc 30) | Heures moteur automatiques | Faible | Question a Neemba | Proprietaire |
| H-08 | Une image aerienne recente du site peut etre fournie | Tuiles du site, saisie des pistes (doc 29) | Cartographie | Moyen | Fourniture du fichier | Proprietaire |
| H-09 | Les agents de terrain travaillent sur tablette fournie par KOGON, sous gestion centralisee | Architecture Android (doc 23) | Deploiement terrain | Moyen | Choix du materiel et du MDM | Proprietaire |
| H-10 | Le reseau mobile sur les pistes est intermittent | Hors ligne prioritaire | Conception PWA et Android | Moyen | Mesure sur site | Chef d'exploitation |
| H-11 | Les seuils de pilotage (disponibilite, temps de cycle, attente, stock minimum, usure pneu) seront fournis | Aucun seuil invente (doc 12) | Alertes | Moyen | Saisie dans Parametres | Proprietaire |
| H-12 | Les couts du personnel et la cle de repartition des frais generaux seront fournis | Cout par tonne (doc 15) | J2 | Fort pour J2 | Comptabilite | Proprietaire |
| H-13 | Le comptage SECURITY DEFINER (environ 650 sur 959 fonctions) est approximatif | Lecture statique (doc 01) | Revue de securite | Faible | Requete sur base rejouee | Agent |
| H-14 | Les colonnes lues par les ecrans existent toutes | Seules les tables ont ete verifiees (doc 01) | Erreurs a l'execution | Moyen | E2E contre vraie base (T0) | Agent |
| H-15 | Les tarifs des systemes miniers commerciaux sont hors de portee d'une flotte de cette taille | Aucun prix public (doc 03) | Strategie "principes, pas licences" | Faible | Demande de devis si souhaite | Proprietaire |
| H-16 | Un role existant peut porter la fonction HSE | Aucun role HSE dans l'enum (relecture) | Droits HSE (KD-08) | Moyen | Decision KD-05 | Proprietaire |
| H-17 | L'orientation papier en vigueur de chaque fiche est celle du modele en base | Lisible seulement par requete sur une base rejouee | Impression | Faible | Requete sur `fiches_catalogue` | Agent |
| H-18 | Une session reste valide apres la suspension d'un compte jusqu'a expiration du jeton | Non verifie | Securite | Moyen | Essai sur base de test | Agent (T0) |
| H-19 | Les numeros de tests cites par fonctionnalite dans les docs 02 et 09 sont exacts | Sondage partiel seulement | Matrice de preuves | Faible | Sondage complementaire (T0) | Agent |
| H-20 | Le premier passage rate des tests de base du 2026-11-23 venait d'une execution concurrente | Second passage seul entierement vert ; cause non etablie | Fiabilite de la CI locale | Faible | Relancer isolement ; surveiller | Agent |
