# Guide de saisie J1 : de l'objectif du jour à l'encaissement CBG

Public : administrateur, chef d'exploitation, pointeur (logisticien), chef
de parc, chargé de contrats, Directeur Général, comptable de KOGON MINING.

Rédigé le 2026-11-23 (`date -u`) à partir du parcours J1 rejoué contre une
vraie base (`scripts/parcours-j1.sh`, rapport `test-results/parcours-j1.txt`,
lot T3, T3-13 / T3-14). Chaque étape ci-dessous a été exécutée par la
fonction serveur qu'appelle l'écran cité, sous le rôle cité, sur une base
jetable : rien n'est supposé. Les valeurs du parcours (5 USD/t, 50 km, 15 t
de tare...) sont des valeurs d'essai ; elles ne doivent jamais être
reprises : chaque valeur réelle est à saisir par KOGON (section 3).

## 1. Qui fait quoi (rôles réels et binômes)

La chaîne exige plusieurs personnes distinctes : le serveur refuse qu'une
même personne saisisse et valide (D-082). Avec un seul titulaire par acte,
la chaîne s'arrête.

| Acte | Rôle qui saisit | Rôle qui valide (autre personne) |
|---|---|---|
| Tare de référence d'un camion | Chef de parc (`fleet_manager`) | Administrateur (ou autre titulaire du droit) |
| Fiche de rotation (FR) | Pointeur (`logistician`) : retour et lignes | Chef d'exploitation (`operations_manager`) |
| Relevés kilométriques | Pointeur | Chargé de contrats (`contract_manager`) : validation de la distance |
| Clôture du poste (shift) | Chef d'exploitation | Directeur Général ou autre titulaire du droit des voyages |
| Facture CBG | Chargé de contrats (génère, soumet, émet) | Directeur Général (`director`) : seul signataire (D-029) |
| Encaissement | Comptable (`accountant`) | (enregistrement tracé) |

Constat du parcours : le chef de parc n'a pas le droit de valider une
distance (écriture des contrats exigée, D-043). La validation des distances
revient donc au chargé de contrats, qui ne doit pas être l'auteur des
relevés.

## 2. La chaîne, écran par écran

Les adresses sont celles du routeur (D-201). « Mes validations »
(`/validations`) liste à chacun ce qu'il doit faire, avec le lien vers la
page d'action ; l'en-tête de la fiche d'un voyage montre son statut
administratif et les pièces manquantes, chacune avec son lien.

### 2.1 Une fois : référentiels (administrateur, chef de parc, chargé de contrats)

| # | Écran | Adresse | Saisie | Fonction serveur |
|---|---|---|---|---|
| R1 | Sites | `/admin/sites` | Mine (type `mine`), port CBG (type `depot`) | `definir_site` |
| R2 | Shifts | `/admin/shifts` | Nom, libellé, heure de début et de fin, ordre | `definir_shift` |
| R3 | Véhicules et engins | `/flotte/engins` | Immatriculation, modèle, capacité, type, site | `definir_vehicule` |
| R4 | Chauffeurs | `/flotte/chauffeurs` | Nom, permis, catégorie, expiration, embauche, site | `definir_chauffeur` |
| R5 | Fiche de l'engin, onglet Tare | `/flotte/engins/<id>?onglet=tare` | Tare proposée (chef de parc), puis validée par une autre personne | `proposer_tare`, `valider_tare` |
| R6 | Kilométrage | `/operations/kilometrage` | Distance de référence de chaque trajet et sa source | `definir_distance_reference` |
| R7 | Dossier contractuel | `/finance/contrats` | Contrat CBG (référence, devise, **délai de paiement**), version 0, tarifs (unité par engin, D-033), puis activation motivée | `definir_contrat`, `definir_version_contrat`, `definir_tarif_contrat`, `changer_statut_contrat` |
| R8 | Utilisateurs | `/admin/utilisateurs` | Un compte par personne, rôle réel, site ; binômes de la section 1 | `changer_role_compte`, `definir_droit_module` |
| R9 | Délais des fiches (facultatif) | `/admin/delais` | Délai de retour, saisie, validation par famille ; motif obligatoire ; vide = aucun délai | `definir_delai_fiche` |

Sans délai de paiement au contrat, la facture émise n'a pas d'échéance
(constaté au parcours : « échéance non calculée ») et le recouvrement ne
peut pas compter de retard.

### 2.2 Chaque jour : exploitation (chef d'exploitation, pointeur)

| # | Écran | Adresse | Qui | Saisie | Fonction serveur |
|---|---|---|---|---|---|
| J1 | Planification | `/operations/planification` | Chef d'exploitation | Objectif du jour : tonnes, voyages, site, shift | `definir_objectif` |
| J2 | Dispatch, fenêtre du shift | `/operations/dispatch` | Chef d'exploitation | Planifier puis ouvrir le shift, affecter camions et chauffeurs | `planifier_poste`, `ouvrir_poste`, `affecter_au_poste` |
| J3 | Fiche de présence du poste | `/operations/postes/<id>` (fiches du poste) | Chef d'exploitation | Présence de chaque membre ; **obligatoire avant la clôture du shift** | `pointer_presence` (par la fiche) |
| J4 | Voyages & Rotations, Nouveau | `/operations/voyages` | Chef d'exploitation | Date, départ, arrivée, shift | `creer_voyage` |
| J5 | Dispatch | `/operations/dispatch` | Chef d'exploitation | Accepter (ou modifier avec motif) la recommandation | `affecter_voyage` |
| J6 | Fiches du shift | `/operations/fiches` (depuis le poste) | Chef d'exploitation | FR préparée, imprimée, attribuée et remise au pointeur | `creer_fiche`, `enregistrer_impression_fiches`, `remettre_fiches` |
| J7 | Fiche du voyage, Étape suivante | `/operations/voyages/<id>` | Pointeur | Arrivée au chargement, chargement, chargé, départ, arrivée, déchargement ; numéro de ticket CBG et BL ; livré | `avancer_voyage`, `rattacher_ticket_cbg` |
| J8 | Kilométrage | `/operations/kilometrage` | Pointeur | Compteur au départ chargé, à l'arrivée, en fin de rotation | `saisir_releve_compteur` |
| J9 | Fiche FR | `/operations/fiches/<id>` | Pointeur | Retour de la fiche, une ligne par rotation (voyage, ticket, km), fin de saisie, soumission | `enregistrer_retour_fiches`, `saisir_fiche_rotation`, `soumettre_fiche_controle` |
| J10 | Mes validations → FR | `/validations` | Chef d'exploitation | Contrôle, puis validation (motif si écarts) | `controler_fiche`, `valider_fiche` |
| J11 | Dispatch, Clôturer le shift | `/operations/dispatch` | Chef d'exploitation | Consignes de sortie, rapport | `cloturer_shift` |
| J12 | Fiche du poste | `/operations/postes/<id>` | Autre personne | Validation de la clôture | `valider_cloture_poste` |

Ordre des relevés : un relevé ne peut pas être antérieur ni inférieur au
précédent du même camion ; le relevé de fin de rotation se saisit à l'heure
de la livraison, avant le départ de la rotation suivante (constaté au
parcours : un relevé daté après la rotation suivante est refusé).

### 2.3 Fin de période : facturation (chargé de contrats, DG, comptable)

| # | Écran | Adresse | Qui | Saisie | Fonction serveur |
|---|---|---|---|---|---|
| F1 | Mes validations → distances | `/operations/kilometrage` | Chargé de contrats | Distance validée de chaque voyage livré | `valider_distance_voyage` |
| F2 | Pesée CBG, relevés | `/operations/pesee` | Chargé de contrats | Import du fichier du relevé CBG (colonnes ticket, date, immatriculation, net ou brut et tare) | `importer_releve_cbg_v2` |
| F3 | Pesée CBG, rapprochement | `/operations/pesee` | Chargé de contrats | Rapprochement ; examen des écarts | `rapprocher_pesees` |
| F4 | Réconciliation mensuelle, Nouvelle | `/finance/rapprochements` | Chargé de contrats | Contrat, période, base (`recu`), tolérance | `ouvrir_reconciliation` |
| F5 | Réconciliation, lignes | `/finance/rapprochements/<id>` | Chargé de contrats | Décision « facturable » par ligne (accepte le voyage), puis clôture | `decider_ligne_reconciliation`, `cloturer_reconciliation` |
| F6 | Réconciliation, Générer la facture | `/finance/rapprochements/<id>` | Chargé de contrats | Taux de taxe, objet ; soumission au DG | `generer_facture`, `avancer_facture` (soumettre) |
| F7 | Mes validations → facture à signer | `/finance/factures/<id>` | Directeur Général | Signature | `avancer_facture` (signer) |
| F8 | Facture | `/finance/factures/<id>` | Chargé de contrats | Émission (numéro `FAC-AAAA-NNNN`, échéance) | `avancer_facture` (emettre) |
| F9 | Recouvrement, créance | `/finance/recouvrement` | Comptable | Date, montant, mode, référence du virement | `enregistrer_encaissement` |
| F10 | Facture émise, Clôturer les rotations | `/finance/factures/<id>` | Chargé de contrats | Clôture groupée des voyages acceptés | `cloturer_rotations_facture` |

Statut administratif observé au parcours (en-tête du voyage) : `incomplete`
(FR non validée, distance non validée) après la livraison ; `incomplete`
(distance non validée) après la validation de la FR ; `a_controler`
(« rapprochement CBG ou décision de réconciliation à faire ») après la
validation des distances et encore après le rapprochement des pesées ;
`rapprochee` tant que la réconciliation est ouverte ; `validee` dès la
décision « facturable » (le voyage passe à ACCEPTED) ; `cloturee` après F10. Une facture remonte à chaque voyage
par la réconciliation : ticket CBG, ligne du relevé officiel au même net,
relevés kilométriques, distance validée (preuve du parcours, étape 14.1).

## 3. Ce que KOGON doit saisir ou fournir pour passer J1 à « utilisable »

Aucune de ces valeurs n'existe en production (D-190) ; aucune ne doit être
inventée.

1. **Comptes** (`/admin/utilisateurs`) : une personne par rôle de la
   section 1, avec au moins deux personnes pour chaque binôme (tare, FR,
   distance, clôture du poste, facture).
2. **Sites et shifts** (`/admin/sites`, `/admin/shifts`) : mine de
   Sangaredi, point de livraison CBG, horaires réels des shifts.
3. **Camions et chauffeurs** (`/flotte/engins`, `/flotte/chauffeurs`) :
   liste Neemba, capacités, permis.
4. **Tares de référence** (`/flotte/engins/<id>?onglet=tare`) : pesée à
   vide de chaque camion, proposée puis validée par deux personnes.
5. **Distances de référence** (`/operations/kilometrage`) : chaque trajet
   mine → point CBG, avec la source (mesure, contrat).
6. **Contrat CBG** (`/finance/contrats`) : référence, devise, délai de
   paiement, versions et avenants avec leur date d'effet, tarif par engin
   ou catégorie et son unité (D-033), puis activation.
7. **Relevé CBG** : un fichier réel du relevé (format, colonnes) pour
   vérifier l'import (`/operations/pesee`) ; tolérance de pesée
   (`tolerance_poids_cbg_t`, `/admin/reglages`) si CBG en fixe une.
8. **Délais des fiches** (`/admin/delais`), facultatif : à saisir seulement
   si l'exploitation veut des relances.

## 4. Limites connues

- Le parcours rejoue la chaîne par les fonctions serveur appelées par les
  écrans, sous les rôles réels, mais pas à l'écran (pas de navigateur sur
  une pile complète GoTrue/PostgREST : voir `docs/transformation-directrice-sigtb/livraisons/T3_RESTES.md`).
- La signature du document officiel FACT-CBG avec cachet (D-175) n'est pas
  rejouée : elle suit l'émission et ne change pas la facture (D-137 (10)).
