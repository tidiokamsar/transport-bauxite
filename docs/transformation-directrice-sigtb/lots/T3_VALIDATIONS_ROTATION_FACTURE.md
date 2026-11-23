# Lot T3. Validations, statut administratif de rotation, facture

Redige le 2026-11-23 (`date -u`), commit `2118f4f`. Sources : doc 33 (T3), doc 04 (lignes Validations, Facture CBG, Rotation), doc 05 (P04 propositions P04-a et P04-b, P05 rubrique 11, P11 proposition P11-a), doc 14 (sections 2 a 4, 9 et 10), doc 32 (section 3, decision 1). Conventions : voir `T0_FONDATIONS.md`.

## 1. Objectif

Chaque valideur a sa file ; aucune rotation ne reste orpheline (statut administratif visible, cloture liee a la facture) ; une seule signature de facture par le DG ; delais et relances sur les fiches et documents ; la chaine J1 est rejouee de bout en bout contre une vraie base.

## 2. Perimetre et hors perimetre

| Perimetre | Hors perimetre |
|---|---|
| Vue `v_rotations_statut` (8 statuts, pieces manquantes) ; cloture `CLOSED` conditionnee a la facture emise ; `mes_validations` etendue aux fiches, documents, distances, tares, lignes de reconciliation, anomalies de pesee, ecarts FER ; page Validations separee des Notifications ; signature unique de la facture CBG dans le circuit FACT-CBG ; delais par famille de fiche et relance par le centre de controle ; controle des binomes de separation ; scenario serveur et parcours interface J1 contre une vraie base | Reclamation ecrite a CBG (doc 05 P05, non decidee) ; centre de pilotage a vues (T5) ; notifications temps reel (KD-13) et Web Push (KD-14) ; tout delai chiffre (KD-07 : valeurs a fournir) |

## 3. Decisions KOGON prealables

| Decision | Tickets | Comportement par defaut |
|---|---|---|
| KD-03 Facture CBG : qui prepare, vise, signe | T3-07, T3-08 | Le contract manager prepare, le comptable vise, le DG signe une fois dans le circuit FACT-CBG (circuit existant : `20261201140000_catalogue_reference.sql` l. 436 et 437) ; l'etat `signee` de la facture est atteint par cette signature |
| KD-06 Statut administratif de rotation et lien cloture/facture | T3-01, T3-02, T3-03 | Adopter les 8 statuts calcules ; `CLOSED` refuse tant que la facture portant la ligne n'est pas emise, sauf rejet motive |
| KD-07 Delais des fiches et documents | T3-09, T3-10 | Parametrage cree, aucune valeur saisie ; sans valeur, aucun delai et aucune relance ; depassement = dossier de priorite "moyenne" quand une valeur existe |
| KD-05 Fonctions terrain sans role | T3-04, T3-11 | Rattachement aux roles existants et droits par utilisateur (D-036) ; la file suit le droit, pas un role nouveau |
| Binomes par module (doc 14 PROPOSITION S-1, absente du registre KD) | T3-11 | Liste calculee et affichee a l'administrateur ; aucun blocage automatique |
| KD-02 Revues independantes | T3-03, T3-04, T3-07, T3-10 | Facturation reelle bloquee par l'agent tant que la revue n'a pas eu lieu |

## 4. Tickets

### T3-01. Vue du statut administratif de rotation (P04-a, TD-12) RI

| Champ | Contenu |
|---|---|
| Description | La rotation reste le voyage (TD-12, aucune table nouvelle). Vue de lecture calculant, a cote de `trips.etat`, l'un des huit statuts `ouverte`, `en_cours`, `interrompue`, `incomplete`, `a_controler`, `rapprochee`, `validee`, `cloturee`, et la liste des pieces manquantes (FR validee, ticket, distance validee, tare figee), selon la table de correspondance du doc 05 P04. Aucune transition automatique. |
| Fichiers | Aucun |
| SQL | A CREER vue `public.v_rotations_statut` (`security_invoker = true`) ; lectures : `trips`, `v_voyages_fiches`, `v_voyages_livres_sans_ticket`, `v_voyages_sans_tare`, `v_distances_voyage`, `rapprochements_pesee`, `anomalies_pesee`, `ecarts_rotation`, `reconciliation_lignes`, `suspensions_voyage` |
| Migration | `20261211090000_t3_statut_rotation.sql` |
| Ecrans, routes | Aucun dans ce ticket |
| Droits | RLS des tables sous-jacentes (`site_permis`, D-038) |
| Acceptation | Given un voyage `DELIVERED` sans FR validee, Then `incomplete` avec "FR non validee" ; Given une FR saisie non validee, Then `a_controler` ; Given une ligne rapprochee sans anomalie bloquante, Then `rapprochee` ; `ACCEPTED` = `validee` ; `CLOSED` = `cloturee` ; aucun voyage sans statut |
| Tests | pgTAP `106_t3_statut_rotation.test.sql` (un cas par statut, sur jeu isole annee 2001) |
| Dependances | T1 termine (tonnage et ticket unifies) ; KD-06 |
| Estimation, risque | L ; risque de performance (vue lourde) : `EXPLAIN ANALYZE` sur jeu volumineux etiquete dans le rejeu |
| Retour arriere | `DROP VIEW` dans une migration inverse (aucun lecteur serveur) |

### T3-02. Statut administratif dans le registre et la fiche du voyage

| Champ | Contenu |
|---|---|
| Description | Filtre par statut administratif dans le registre des voyages, badge et liste des pieces manquantes dans la fiche, chaque piece manquante menant a la page qui la produit (fiche, pesee, kilometrage). Badges selon le registre de statuts du design system (doc 18 section 2.4). |
| Fichiers | `src/components/Trips/TripsView.tsx`, `src/components/Operations/DetailVoyage.tsx` |
| SQL | Lecture `v_rotations_statut` |
| Migration | Aucune |
| Ecrans, routes | `/operations/voyages?statut=` (actuel `#/trips`), `/operations/voyages/:id` |
| Droits | `trips` lecture |
| Acceptation | Le filtre est porte par l'adresse (`liste.ts`) ; le nombre affiche correspond au compte serveur (pagination T2-17) |
| Tests | E2E `e2e/voyages.spec.ts` (filtre, badge, lien vers la piece manquante) |
| Dependances | T3-01 ; T2-17 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T3-03. Cloture de rotation liee a la facture emise (P04-b) RI

| Champ | Contenu |
|---|---|
| Description | `CLOSED` est manuel depuis `ACCEPTED` ou `REJECTED` (`transition_voyage_autorisee`, `20261110120000`). Conditionner `ACCEPTED -> CLOSED` dans `avancer_voyage` a l'existence d'une facture emise portant la ligne de reconciliation du voyage ; `REJECTED -> CLOSED` exige un motif. Fournir une action humaine de cloture groupee apres emission (aucune cloture automatique, regle 4). |
| Fichiers | `src/components/Operations/ActionVoyage.tsx`, `src/components/Facturation/DetailFacture.tsx` (bouton "cloturer les rotations de cette facture") |
| SQL | `CREATE OR REPLACE FUNCTION public.avancer_voyage` (garde supplementaire) ; A CREER `cloturer_rotations_facture(p_facture uuid, p_motif text DEFAULT NULL) RETURNS integer` ; tables `trips`, `trip_events`, `reconciliation_lignes`, `facture_lignes`, `factures` |
| Migration | `20261211100000_t3_cloture_rotation_facture.sql` |
| Ecrans, routes | `/operations/voyages/:id/avancer`, `/finance/factures/:id` |
| Droits | `trips` ecriture pour la cloture unitaire ; `invoices` ecriture pour la cloture groupee |
| Acceptation | Given un voyage `ACCEPTED` dont la facture est en brouillon, When cloture, Then refus "facture non emise" ; Given la facture emise, When cloture groupee, Then tous ses voyages `CLOSED`, un `trip_events` par voyage |
| Tests | pgTAP `107_t3_cloture_facture.test.sql` |
| Dependances | T3-01 ; KD-06 |
| Estimation, risque | M ; risque : rotations historiques deja `CLOSED` (aucune en production apres D-190) |
| Retour arriere | Reappliquer la definition de `avancer_voyage` de `20261201170000_voyages_acceptation_tonnes.sql` (derniere definition) |

### T3-04. File de validations etendue RI

| Champ | Contenu |
|---|---|
| Description | `mes_validations` (derniere definition `20261203120000_centre_controle.sql`) couvre achats, paiements, carburant, cloture de poste, factures a signer, ecarts de releve, contrats, centre de controle. Ajouter : fiches a valider (`fiches_terrain` a l'etat de saisie terminee, par module), etapes de document a viser ou signer (`documents_etapes`), distances a valider (`v_distances_voyage`), tares proposees (`tare_references`), lignes de reconciliation a decider (`reconciliation_lignes`), anomalies de pesee ouvertes (`anomalies_pesee`), ecarts FER a traiter (`ecarts_rotation`). Chaque ligne porte la route de la page d'action (doc 20 : `/.../:id/valider`). |
| Fichiers | Aucun dans ce ticket |
| SQL | `CREATE OR REPLACE FUNCTION public.mes_validations` (meme signature, categories ajoutees) |
| Migration | `20261211110000_t3_mes_validations_etendue.sql` |
| Ecrans, routes | `/validations` |
| Droits | Chaque categorie filtree par `has_module_write` ou le role du circuit (D-137 pour les documents), et par `site_permis` |
| Acceptation | Given une FR saisie par A, When B (droit `trips` ecriture) lit sa file, Then la FR apparait ; When A lit sa file, Then elle n'apparait pas ; meme regle pour chaque categorie ajoutee |
| Tests | pgTAP `108_t3_mes_validations.test.sql` (une assertion par categorie et par role, et exclusion de l'auteur) ; le test 39 reste vert |
| Dependances | T1 ; KD-05 |
| Estimation, risque | L ; performance de la fonction (une requete par categorie) a mesurer |
| Retour arriere | Reappliquer la definition de `20261203120000` |

### T3-05. Exclusion de l'auteur et du delegue dans la file RI

| Champ | Contenu |
|---|---|
| Description | La file ne doit proposer que ce que l'utilisateur peut effectivement valider : ni son propre acte, ni celui de son delegant (D-082, `separation_violee`). Aligner chaque categorie de T3-04 et les categories existantes sur la meme regle, pour qu'aucun element de la file ne soit refuse a l'execution. |
| Fichiers | Aucun |
| SQL | `public.mes_validations` ; lecture des delegations (journal `journal_delegations` et table de delegations de `20261121140000_organisation.sql`) ; `separation_violee` est reservee a `service_role` (l. 1421 et 1422) : appel depuis la fonction `SECURITY DEFINER` |
| Migration | `20261211110000_t3_mes_validations_etendue.sql` |
| Ecrans, routes | `/validations` |
| Droits | Inchanges |
| Acceptation | Pour un echantillon de 3 roles et 2 delegations dans le scenario, aucun element affiche n'est refuse par la fonction d'action correspondante |
| Tests | pgTAP 108 (cas de delegation) |
| Dependances | T3-04 |
| Estimation, risque | M ; faible |
| Retour arriere | Idem T3-04 |

### T3-06. Page Validations separee des Notifications

| Champ | Contenu |
|---|---|
| Description | `MesValidationsView` sert a `#/mes-validations` et `#/notifications` (doc 20, 3.1 : separer). Page Validations : regroupement par categorie, anciennete, delai depasse (T3-10), chaque ligne ouvre la page d'action ; page Notifications : diffusion seule. Le bloc "Mes validations" de `Contrats/MonPosteView.tsx` lit la meme source. |
| Fichiers | `src/components/Notifications/MesValidationsView.tsx`, `src/components/Contrats/MonPosteView.tsx`, `src/components/Layout/menu.ts`, `src/App.tsx` |
| SQL | Lecture `mes_validations`, `notifications` ; `marquer_notifications_lues` (existante) |
| Migration | Aucune |
| Ecrans, routes | `/validations`, `/notifications` (actuels `#/mes-validations`, `#/notifications`) |
| Droits | Connecte ; `dashboard` pour la page Validations (doc 20) |
| Acceptation | Chaque categorie de T3-04 visible avec son compteur ; un clic ouvre la bonne page d'action |
| Tests | E2E `e2e/mes-validations.spec.ts` complete |
| Dependances | T3-04 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T3-07. Signature unique de la facture CBG (P11-a, KD-03) RI

| Champ | Contenu |
|---|---|
| Description | Le DG signe deux fois : `avancer_facture` vers `signee` (role `director`, D-029) puis l'etape 2 du document FACT-CBG. Cible : la soumission de la facture genere le document FACT-CBG (`generer_document`) ; la signature de l'etape `director` par `signer_document` fait passer la facture a `signee` dans la meme transaction ; `avancer_facture` refuse la transition directe vers `signee`. Garde `garde_aal2` si `mfa_exige` (D-040) conservee ; aucun contournement administrateur (D-137 point 8). |
| Fichiers | Aucun dans ce ticket |
| SQL | `CREATE OR REPLACE FUNCTION public.avancer_facture` (derniere definition `20261121140000_organisation.sql`), `public.signer_document` (derniere definition `20261130090000_documents_reprise.sql`) ; tables `factures`, `factures_journal`, `documents`, `documents_etapes`, `documents_journal` |
| Migration | `20261211120000_t3_signature_unique_facture.sql` |
| Ecrans, routes | `/finance/factures/:id/signer` |
| Droits | Signature : role `director`, non delegable (D-082 point 2) ; preparateur exclu |
| Acceptation | Given une facture soumise, Then un document FACT-CBG existe en signature ; When le DG signe l'etape 2, Then facture `signee` et document signe, une seule action ; When `avancer_facture` vise `signee` directement, Then refus ; facture numerotee a l'emission sans trou (inchange) |
| Tests | pgTAP `109_t3_signature_unique.test.sql` (une signature, refus de la voie directe, preparateur refuse, garde aal2 si `mfa_exige`) ; tests 15, 48, 70, 78 verts |
| Dependances | T1-08 ; KD-03 |
| Estimation, risque | L ; argent et signature : revue independante obligatoire |
| Retour arriere | Reappliquer les definitions precedentes des deux fonctions |

### T3-08. Parcours de facture dans l'interface

| Champ | Contenu |
|---|---|
| Description | `Facturation/ActionFacture.tsx` (appel `avancer_facture` l. 82) : le bouton "Signer" mene a la page de visa du document FACT-CBG ; `DetailFacture.tsx` montre le circuit (visa comptable, signature DG, cachet), l'etat et le retour papier attendu. |
| Fichiers | `src/components/Facturation/ActionFacture.tsx`, `src/components/Facturation/DetailFacture.tsx`, composants d'actions du moteur documentaire (`src/components/Documents/`) |
| SQL | Lecture |
| Migration | Aucune |
| Ecrans, routes | `/finance/factures/:id`, `/finance/factures/:id/signer`, `/pilotage/documents/:id/viser` |
| Droits | Inchanges |
| Acceptation | Aucun ecran ne propose deux signatures ; le DG voit la facture dans sa file (T3-04) une seule fois |
| Tests | E2E `e2e/facturation.spec.ts` |
| Dependances | T3-07 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T3-09. Parametrage des delais par famille de fiche (KD-07)

| Champ | Contenu |
|---|---|
| Description | Les documents ont deja un delai par etape (`documents_circuits.delai_heures`, parametrable par `definir_circuit_modele`, D-137) ; les fiches n'en ont aucun (doc 14 section 10). Creer le parametrage par famille (retour du papier, saisie, validation) et son ecran ; aucune valeur saisie par le lot. |
| Fichiers | `src/components/Fiches/CatalogueFichesView.tsx` |
| SQL | A CREER table `fiches_delais` (famille, etape, delai_heures, actif ; RLS active, lecture connectee, ecriture par fonction) et A CREER `definir_delai_fiche(p_famille text, p_etape text, p_delai_heures integer, p_motif text)` ; reference `fiches_catalogue` |
| Migration | `20261211130000_t3_delais_fiches.sql` |
| Ecrans, routes | `/admin/catalogue-fiches` |
| Droits | admin |
| Acceptation | Ecran vide par defaut avec la mention "aucun delai : aucune relance" ; chaque modification journalisee |
| Tests | pgTAP `110_t3_delais_relances.test.sql` (partie parametrage) |
| Dependances | T0 ; KD-07 |
| Estimation, risque | M ; nul |
| Retour arriere | Table conservee ; fonction sans appelant |

### T3-10. Relance des fiches et documents par le centre de controle RI

| Champ | Contenu |
|---|---|
| Description | Etendre la verification des delais : une fiche ou une etape de document en depassement ouvre un dossier de controle (priorite "moyenne" par defaut de KD-07) par `dossier_inserer`, une seule fois par objet ; rappel puis escalade selon les regles D-160/D-161 existantes. Execution par la tache systeme deja posee pour le centre de controle (doc 14 section 7) ou a l'ouverture de l'ecran. |
| Fichiers | Aucun (affichage par le centre de controle existant) |
| SQL | `CREATE OR REPLACE FUNCTION public.verifier_delais_controle` ou A CREER `verifier_delais_fiches_documents()` appelee par elle ; tables `dossiers_controle`, `regles_controle`, `fiches_terrain`, `documents_etapes`, `fiches_delais` |
| Migration | `20261211140000_t3_relances_fiches_documents.sql` |
| Ecrans, routes | `/pilotage/controle` |
| Droits | Lecture : `reports` ; ecriture : fonction serveur seule |
| Acceptation | Given un delai de saisie parametre et une fiche imprimee depuis plus longtemps, When verification, Then un dossier ; second passage : aucun doublon ; sans delai parametre : aucun dossier |
| Tests | pgTAP 110 (parametre absent, depassement, idempotence) ; test 84 vert |
| Dependances | T3-09 |
| Estimation, risque | M ; risque de bruit si les delais sont trop courts (valeurs du proprietaire) |
| Retour arriere | Reappliquer la definition de `20261203120000` |

### T3-11. Controle des binomes de separation (doc 14 S-1)

| Champ | Contenu |
|---|---|
| Description | Avec 7 comptes reels (D-190), plusieurs separations exigent deux personnes du meme module. Fonction de lecture listant, par module et par acte separe (cloture et validation de poste, saisie et validation de FR, proposition et validation de tare, proposition et approbation de paiement), le nombre de personnes habilitees ; ecran administrateur qui signale "separation impossible". |
| Fichiers | `src/components/Settings/` (onglet utilisateurs ou page dediee) |
| SQL | A CREER `binomes_separation() RETURNS TABLE (module text, acte text, habilites integer)` ; lectures `profiles`, `droits_utilisateur`, `role_permissions`, `has_module_write` |
| Migration | `20261211150000_t3_binomes_separation.sql` |
| Ecrans, routes | `/admin/utilisateurs?vue=binomes` |
| Droits | admin |
| Acceptation | Un module avec un seul habilite apparait en alerte ; aucune ecriture |
| Tests | pgTAP `111_t3_scenario_j1.test.sql` (partie binomes) |
| Dependances | T0 |
| Estimation, risque | S ; nul |
| Retour arriere | `DROP FUNCTION` |

### T3-12. Scenario serveur J1 complet

| Champ | Contenu |
|---|---|
| Description | Prolonger le scenario 97 (T1-15) jusqu'a la fin de J1 : statut administratif a chaque etape, file de validations de chaque role, facture signee une fois, emise, rotations cloturees, encaissement enregistre (`enregistrer_encaissement`), requete de tracabilite prouvant que chaque ligne remonte a ses rotations, releves et tickets. |
| Fichiers | Aucun |
| SQL | Fonctions de la chaine |
| Migration | Aucune |
| Ecrans, routes | Aucun |
| Droits | Comptes de test crees dans la transaction annulee |
| Acceptation | Scenario vert dans le rejeu complet |
| Tests | pgTAP 111 |
| Dependances | T3-01 a T3-10 |
| Estimation, risque | M ; nul |
| Retour arriere | Sans objet |

### T3-13. Parcours interface J1 contre une vraie base (doc 32 decision 1, R-17)

| Champ | Contenu |
|---|---|
| Description | Les 50 specs E2E utilisent `e2e/api-simulee.ts`. Monter une pile complete jetable (Postgres du rejeu, GoTrue, PostgREST, storage) dans le conteneur de rejeu (D-069 reponse 3) et rejouer le parcours J1 a l'ecran : planning, poste, dispatch, voyage, FR, import du releve CBG, rapprochement, reconciliation, facture, signature, encaissement. Si le poste de CI ne tient pas la pile, la raison est consignee. |
| Fichiers | A CREER `playwright.reel.config.ts` (projet distinct), A CREER `e2e/reel/j1.spec.ts` ; `scripts/ci-locale.sh` ; `scripts/rejeu-migrations.sh` (demarrage de la pile) |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Toutes celles de la chaine J1 |
| Droits | Comptes de test crees par script dans la base jetable, jamais en production |
| Acceptation | Parcours vert ; rapport joint a `test-results/ci-locale.txt` ; aucune donnee reelle utilisee |
| Tests | Le parcours lui-meme ; largeurs 375, 768 et 1280 sur les etapes de saisie (doc 32 section 4) |
| Dependances | T3-12 ; T3-08 |
| Estimation, risque | L ; risque technique (pile complete sur le poste) |
| Retour arriere | Projet desactive dans la CI, raison consignee |

### T3-14. Guide de saisie J1 et mise a jour des references

| Champ | Contenu |
|---|---|
| Description | Liste exacte, ecran par ecran, de ce que KOGON doit saisir ou fournir pour passer J1 a "utilisable" (contrat CBG et versions, tarifs par engin, tares de reference validees par un binome, format et echantillon du releve CBG, tolerance de pesee, comptes et binomes) ; decisions D-191 et suivantes ; matrice de couverture ; notes de version. |
| Fichiers | `docs/SIGTB_2.0_DECISIONS.md`, `docs/SIGTB_MODULE_COVERAGE_MATRIX.md`, `docs/SIGTB_RELEASE_NOTES.md`, guide de role existant dans `docs/` (a localiser) |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Aucun |
| Droits | Sans objet |
| Acceptation | Chaque saisie citee renvoie a sa route (doc 20) et a la donnee du doc 15 section 7 |
| Tests | Aucun |
| Dependances | T3-13 |
| Estimation, risque | S ; nul |
| Retour arriere | Revert |

## 5. Ordre et dependances

```mermaid
flowchart LR
  T1[Lot T1] --> A[T3-01 statut] --> B[T3-02 ecrans]
  A --> C[T3-03 cloture facture]
  T1 --> D[T3-04 file] --> E[T3-05 exclusion] --> F[T3-06 page]
  T1 --> G[T3-07 signature unique] --> H[T3-08 interface facture]
  T0[Lot T0] --> I[T3-09 delais] --> J[T3-10 relances]
  T0 --> K[T3-11 binomes]
  B --> L[T3-12 scenario]
  C --> L
  F --> L
  H --> L
  J --> L
  K --> L
  L --> M[T3-13 E2E vraie base] --> N[T3-14 guide J1]
```

## 6. Synthese

| Tickets | Estimation | Migrations proposees | pgTAP |
|---|---|---|---|
| 14 (S x 2, M x 8, L x 4) | 50 a 84 jours | `20261211090000` a `20261211150000` (7 fichiers) | 106 a 111 |

## 7. Definition de termine du lot

1. Chaque categorie de validation apparait dans la file du bon role et jamais dans celle de l'auteur (test 108).
2. Aucune rotation sans statut administratif ; `CLOSED` refuse sans facture emise (tests 106, 107).
3. Une facture n'est signee qu'une fois, dans le circuit documentaire (test 109), revue independante faite.
4. Delais parametrables, relance sans doublon, aucune valeur inventee (test 110).
5. Scenario serveur J1 (111) et parcours interface contre une vraie base verts : la chaine J1 atteint l'etat "Teste" au sens du bloc 1.
6. Guide de saisie J1 remis ; deploiement apres accord du proprietaire ; J1 reste "Deploye" tant que les donnees reelles et le PV manquent.
