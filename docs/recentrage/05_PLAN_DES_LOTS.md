# 05 — Plan des lots R0 à R8

Un lot à la fois, dans l'ordre. Chaque lot finit par un parcours utilisable, testé et
documenté (PROGRESS, plan maître, matrice de couverture, notes de version). Avant
chaque lot : relire l'existant indiqué et le réutiliser.

## R0 — Cohérence et inventaire

**Contenu**
- Inscrire D1 à D9 et les errata (`03_DECISIONS_A_INSCRIRE.md`).
- Appliquer `11_CORRECTIFS_CLAUDE_MD.md`.
- Archiver les mandats externes dans `docs/archive/mandats-externes/`.
- Doublon de version `20270113100000` : constater par le rejeu (et la liste des
  migrations du serveur si lisible), corriger par une migration additive.
- Inventaire exhaustif dans `docs/SIGTB_MODULE_COVERAGE_MATRIX.md`, pour chaque entité :
  liste, création, fiche détaillée, modification, actions métier, annulation ou
  correction tracée, modale / panneau / page, droits, fonction serveur, mobile, hors
  ligne, historique, test, état réel (fonctionne, partiel, doublon, démo, manquant).
- Catalogue des fiches (`docs/catalogue/`) complété par HSEC 1 à 5, Pesage et Pointage.
- Liste des branches distantes fusionnées, proposée à la suppression (sans supprimer).

**Fin** : rejeu complet des migrations vert ; aucune contradiction entre `CLAUDE.md`
et le registre ; chaque manque de l'inventaire est rattaché à un lot ou justifié.

## R1 — Disponibilité et dossiers

**Contenu**
- État opérationnel calculé côté serveur (neuf états, `04_ARCHITECTURE.md`), lu par le
  Dispatch ; statut administratif distinct.
- Dossier équipement : identité, capacité autorisée, tare (tracteur et remorque si le
  modèle le prévoit), QR, traceur GPS (champs inconnus acceptés), HSE, pneus,
  maintenance, carburant, rotations.
- Dossier chauffeur : permis et validité, habilitations, HSEC 1 par shift, historique
  d'affectation ; aucune double affectation incompatible.
- Défaut critique de pneu bloquant selon une règle paramétrable.
- Imputations d'immobilisation : ajouter CBG et partagée.

**Existant** : D-024, D-025, D-155, D-197, D-219, `v_etats_flotte`.
**Fin** : tests pgTAP sur les neuf états et sur le refus d'affectation.

## R2 — HSEC 1 et 2

**Contenu** : gabarits du moteur de fiches selon `07_FICHES_TERRAIN.md` ; blocage dans
`decider_affectation` ; levée d'un blocage par une personne habilitée avec motif ;
distinction constat, alerte automatique, non-conformité confirmée, décision validée ;
remplaçant du chauffeur et remplaçant de l'agent HSE.

**Existant** : D-170 à D-180, D-217.
**Fin** : un chauffeur inapte et un camion bloqué sont refusés par le serveur (pgTAP).

## R3 — Journée de shift complète

**Contenu**
- Plan partagé Planification et Dispatch (`objectifs_production`) ; rotations
  nécessaires = objectif ÷ charge moyenne réelle validée, hypothèses affichées.
- Préparation : vue en neuf compteurs (présents, aptes, inaptes, en attente de
  contrôle, camions aptes, à vérifier, immobilisés, engins disponibles, déjà affectés) ;
  ouverture validée par le chef de poste, jamais automatique ; reprise des anomalies du
  shift précédent.
- Sortie base vie par scan (autorisation et heure réelle).
- Postes de pointage (base vie, chargement, pesée, déchargement, carburant) construits
  sur la saisie rapide (D-262) ; « début de chargement » activable par site.
- Trois heures par événement (réelle, saisie, serveur) ; horloges incohérentes
  signalées.
- Rotations enchaînées ; ticket CBG en photo rattaché à la bonne rotation ; doublon
  refusé ; cinq tonnages ; sous-charge et surcharge comparées à la capacité autorisée.
- Fin de shift : retours organisés par le Dispatch sans interrompre une rotation ;
  retour base vie pointé ; exceptions attribuées ; contrôle après service comparé au
  contrôle de départ.
- Clôture consolidée et passation.

**Existant** : D-023, D-148, D-196, D-240, D-262, `PanneauShift`, `cloturer_shift`.
**Fin** : `06_JOURNEE_DE_REFERENCE.md` passe en E2E contre une vraie base.

## R4 — Carburant, tarifs et performance

**Contenu** : selon `07_FICHES_TERRAIN.md` (réception, citerne, distribution) et
`08_INDICATEURS_ET_RENTABILITE.md` (tarifs, performance, manque à gagner,
équilibrage, questions de pilotage).

**Existant** : D-034, D-041, D-197, D-223, D-233, D-237, D-238, D-251, D-253.
**Fin** : stock de la citerne juste au litre près dans la journée de référence ; revenu
et coûts d'une période traçables jusqu'aux pièces ; un changement de tarif ne réécrit
pas le passé.

## R5 — GPS embarqué et carte

**Contenu**
- Interface d'adaptateur ; adaptateur pour le transfert JSON de Traccar
  (`forward.type json`) ; adaptateur de test sur fichier anonymisé. Réutiliser
  `ingest_gps_data`, `positions_gps`, `appareils_associations`.
- Cas : terminal inconnu, remplacé, suspendu, hors période, doublon, données différées.
- Clés du fournisseur côté serveur ; journal brut à durée limitée ; confidentialité
  (finalités, accès, conservation). API AEMP pour les engins Caterpillar si accessible.
- Anciennes tables GPS et géofencing (`vehicle_tracking`, `iot_gps_readings`,
  `geofence_zones`) débranchées des écrans, sans suppression.
- Une carte commune avec couches (flotte, zones, pistes, carburant, maintenance, HSE,
  historique) ; zones versionnées ; import GeoJSON, KML, QGIS avec géométries invalides
  signalées ; temps passé par zone et par rotation ; alertes après validation des
  règles ; fond de carte servi par KOGON (`SIGTB_CARTES_TUILES_SITE.md`), jamais les
  tuiles publiques OSM en masse ; jumeau numérique comme vue de pilotage.

**Existant** : D-152, D-156, D-158, D-162, D-206, D-209.
**Fin** : un message de test qualifié et rattaché au bon camion ; aucun fournisseur
réel déclaré connecté sans vraie position reçue.

## R6 — Application Android des agents

**Contenu** : retrait de tout parcours chauffeur et de `ServiceCollecte.kt` ; droits
venus du serveur (`Profils.kt` n'est qu'un affichage) ; onglets Accueil, Scanner,
Mes tâches, Historique, Compte ; historique avec statuts (local, en attente, transmis,
reçu, à qualifier, validé, rejeté, à corriger) ; écran « Fin de poste » ; données
locales chiffrées par agent ; utilisable avec des gants, à une main, en plein soleil ;
ViewModel central éclaté par domaine ; fonctions serveur chauffeur dépréciées sans
suppression (`chauffeurs_codes`, `services_gps_journal`, `services_appareil`).

**Existant** : `android/`, D-152, D-198, D-205, D-210, D-214 (espace agent), D-221.
**Fin** : APK construite ; tests JVM verts ; deux agents sur une tablette partagée hors
connexion sans perte ni changement d'auteur.

## R7 — Interfaces et design

**Contenu** : chaque écran touché passe les huit questions (`04_ARCHITECTURE.md`) ;
design system existant appliqué partout ; écrans dispersés regroupés (cartes et GPS,
pesée, Dispatch) ; contrats, achats et moyens généraux hors menu ; règles des modales ;
fin des parcours « imprimer, remplir, ressaisir » (`FicheDuPoste`, contrôle avant
départ) ; PDF seulement pour un justificatif officiel.

**Existant** : D-202, D-222, D-252, D-260, D-262.
**Fin** : chaque ligne de la matrice de couverture a son écran, sa modale ou sa page ;
aucune action affichée sans effet.

## R8 — HSEC 3 à 5

**Contenu** : selon `07_FICHES_TERRAIN.md`.
**Fin** : un incident déclaré suit son circuit jusqu'à la vérification d'efficacité ;
le journal HSEC 4 se remplit sans ressaisie.
