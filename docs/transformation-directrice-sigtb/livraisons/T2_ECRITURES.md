# Livraison T2 : ecritures serveur des referentiels (premiere PR)

Redige le 2026-11-23 (`date -u`), branche `transfo/t2-ecritures` depuis `origin/main` `827e976`. Lot de reference : `lots/T2_ECRITURES_SERVEUR_PERFORMANCE.md` (tickets T2-01 a T2-08, T2-16). Etat : **developpe et teste**, non fusionne, non deploye.

## 1. Objectif

Remplacer les ecritures directes du navigateur (`supabase.from(<table>).insert/update/upsert/delete`) par des fonctions serveur qui controlent le droit de module, le perimetre de site, l'etat et le motif, et qui journalisent. Premiere PR : les referentiels de la chaine J1 (contrats et grille, distances de reference, engins, chauffeurs et habilitations, sites, fermetures, organisations) et les comites de contrat.

## 2. Tables migrees

| Table | Fonctions creees | Droit (inchange) | Motif exige | Journal |
|---|---|---|---|---|
| `contrats` | `definir_contrat`, `changer_statut_contrat` | `contracts` ecriture ou admin | modification d'un contrat non brouillon ; tout changement de statut | `journal_contrats` (declencheur existant, colonne `motif` ajoutee) |
| `contrat_versions` | `definir_version_contrat` | idem | contrat non brouillon | `journal_contrats` |
| `contrat_tarifs` | `definir_tarif_contrat` | idem | contrat non brouillon | `journal_contrats` |
| `contrat_engagements` | `definir_engagement_contrat` | idem | contrat non brouillon | `journal_contrats` |
| `comites_contrat` | `definir_comite` (creation a l'etat prevu seulement) | idem | comite tenu ou annule ; action ajoutee a un tel comite | `journal_contrats` (ligne explicite) |
| `comite_actions` | `definir_action_comite`, `changer_statut_action_comite` | idem | abandon ou reouverture | `journal_contrats` |
| `distances_reference` | `definir_distance_reference` (creation seule), `desactiver_distance_reference` | `contracts` ecriture ou admin | desactivation | `journal_referentiels` |
| `vehicles` | `definir_vehicule` | `vehicles` ecriture ou admin, site permis avant et apres | toute modification d'un engin enregistre | `journal_flotte` (actions `creation`, `modification` ajoutees) |
| `drivers` | `definir_chauffeur` (creation toujours active), `changer_statut_chauffeur` | `drivers` ecriture ou admin, site permis avant et apres | toute modification (dont transfert de site) ; changement de statut | `journal_referentiels` |
| `habilitations_chauffeur` | `definir_habilitation_chauffeur`, `revoquer_habilitation_chauffeur` | `drivers`, chauffeur sur site permis | revocation | `journal_referentiels` |
| `habilitations_requises` | `definir_habilitation_requise` | administrateur | retrait d'exigence | `journal_referentiels` |
| `sites` | `definir_site`, `changer_statut_site` | `settings` ecriture ou admin ; modification limitee aux sites permis | toute modification ; activation, desactivation | `journal_referentiels` |
| `fermetures_site` | `declarer_fermeture_site`, `lever_fermeture_site` | `settings`, site permis | levee (et motif de fermeture) | `journal_referentiels` |
| `organisations` | `definir_organisation` | administrateur | changement de statut | `journal_referentiels` |

Ecrans adaptes : `Contrats/Formulaires.tsx`, `Contrats/ActionContrat.tsx`, `Contrats/ComitesView.tsx`, `Trips/KilometrageView.tsx`, `Vehicles/FormulaireVehicule.tsx`, `Drivers/FormulaireChauffeur.tsx`, `Drivers/ActionChauffeur.tsx`, `Drivers/HabilitationsView.tsx`, `Sites/FormulaireSite.tsx`, `Sites/ActionSite.tsx`, `Sites/InfrastructuresView.tsx`, `Settings/AdminSettingsView.tsx` (creation d'organisation seulement). Motif ajoute a l'interface : statut d'un contrat, statut d'un chauffeur (leve l'ecart D-090), activation d'un site, desactivation d'une distance, levee d'une exigence d'habilitation, champ « Motif de la modification » sur les formulaires d'un contrat non brouillon.

## 2 bis. Corrections apres relecture independante (2026-11-23)

- **Fuite de perimetre par le journal (bloquant)** : la lecture de `journal_referentiels` est bornee par `journal_referentiel_visible(table, ligne)` (chauffeur et habilitation par le site du chauffeur, site, fermeture par son site, distance par l'un de ses sites, exigences sans restriction de site, organisations administrateur seulement). Les donnees personnelles des chauffeurs (salaire, naissance, telephone, courriel, adresse, contact d'urgence) ne sont plus journalisees en clair : seule la liste `champs_personnels_modifies` l'est (`chauffeur_pour_journal`). Test 102 : un profil borne au site A ne lit pas le journal d'un chauffeur du site B.
- Motif exige pour toute modification d'un engin, d'un chauffeur (dont transfert de site) ou d'un site enregistre ; champ « Motif * » ajoute aux formulaires (`ui/SectionMotif`).
- Comite : creation a l'etat prevu seulement ; action ajoutee a un comite tenu ou annule : motif.
- Chauffeur : creation a l'etat actif seulement.
- Contrat non brouillon : devise, nature, contrepartie et date de debut figees (avenant).
- Tests ajoutes : retrait d'exigence journalise, habilitation sur chauffeur d'un autre site refusee, transfert de chauffeur (refuse au profil borne, journalise avec motif pour l'administrateur), donnees personnelles absentes du journal ; test 103 : le refus du responsable inactif est verifie par son message (il etait masque par l'absence de motif une fois celui-ci exige).

## 3. Migrations (toutes additives et idempotentes)

| Fichier | Contenu |
|---|---|
| `20261211090000_t2_journal_referentiels.sql` | `journal_referentiels` (RLS, append-only, lecture admin ou ecrivain du module) ; `journaliser_referentiel`, `champs_saisie` (liste blanche), `motif_obligatoire`, `appel_api`, `ouvrir_ecriture_api` / `fermer_ecriture_api` (internes) ; gardes D-079 `garde_saisie_site`, `garde_tarif_en_vigueur`, `garde_version_en_vigueur`, `garde_retour_brouillon` redefinies a l'identique sauf la condition d'entree ; `journal_contrats.motif` ; CHECK de `journal_flotte.action` elargi |
| `20261211100000_t2_contrats_fonctions.sql` | contrat, versions, tarifs, engagements, comites |
| `20261211110000_t2_distances_reference.sql` | distances de reference |
| `20261211120000_t2_flotte_fonctions.sql` | engins, chauffeurs, habilitations |
| `20261211130000_t2_sites_fonctions.sql` | sites, fermetures, organisations |

Toutes les fonctions publiques : `SECURITY DEFINER`, `SET search_path = ''`, `REVOKE EXECUTE ... FROM PUBLIC, anon`, `GRANT ... TO authenticated, service_role`. Fonctions internes : `REVOKE ... FROM PUBLIC, anon, authenticated`. Aucune politique d'ecriture directe retiree (T2-15, migration ulterieure apres bascule de tous les ecrans et deploiement).

### Point de conception a relire : gardes et SECURITY DEFINER

Les gardes D-079 des sites et du dossier contractuel ne s'appliquaient qu'a l'appelant de l'API (`current_user IN ('authenticated','anon')`), pour laisser passer `creer_avenant` et `modifier_tarif_par_avenant`. Dans une fonction `SECURITY DEFINER`, `current_user` est le proprietaire : sans precaution, les nouvelles fonctions auraient contourne ces gardes (tarif en vigueur modifiable sur place, retour en brouillon, stock de site saisi). La condition d'entree devient `appel_api()`, vraie aussi quand une fonction du lot a pose l'indicateur de transaction `sigtb.ecriture_api = on` juste avant son ecriture (et l'efface juste apres). Les fonctions d'avenant ne le posent pas : comportement inchange. L'indicateur ne peut que durcir les controles ; PostgREST ne permet pas au client de le poser. Tests 100 et 103 : les gardes refusent bien les ecritures faites par les fonctions.

## 4. Tests

| Test | Assertions | Couvre |
|---|---|---|
| `100_t2_contrats_ecritures.test.sql` | 24 | droit refuse, liste blanche, brouillon a la creation, motif de statut au journal, gardes D-079 appliquees aux fonctions, comites |
| `101_t2_distances_reference.test.sql` | 10 | droit refuse, unicite du trajet actif, desactivation motivee, journal |
| `102_t2_flotte_ecritures.test.sql` | 32 | droit refuse, perimetre de site (creation, modification, transfert), motifs, statut initial, habilitations, exigence posee et levee, journal borne au perimetre, donnees personnelles hors journal |
| `103_t2_sites_ecritures.test.sql` | 16 | droit refuse, garde D-079 dans la fonction, perimetre, fermeture et levee, organisations admin, journal |

Resultats (voir la PR) : typecheck 0, `bash scripts/ci-qualite.sh` vert, vitest, rejeu des migrations avec pgTAP, E2E Playwright des ecrans touches (mocks adaptes aux appels RPC : `contrats`, `habilitations`, `infrastructures`, `pages-standard`, `saisie-referentiels`, `corrections-ecrans`, `defauts-bloquants`, `perimetre-site`).

## 5. Controle automatique (T2-16)

`scripts/compter-ecritures-directes.mjs` compte les `.from(<table>)` suivis de `.insert(`, `.update(`, `.upsert(` ou `.delete(` dans `src/` (hors tests, hors `storage.from`). `scripts/ci-qualite.sh` echoue si le compte depasse `ECRITURES_DIRECTES_BASELINE` (`.github/ci-baseline.env`, **27** apres cette PR), et invite a baisser la baseline quand il diminue. `--liste` affiche chaque ecriture restante.

Ecriture directe admise (non comptee) : `user_preferences` (`contexts/LanguageContext.tsx`), preference de langue de l'utilisateur sur sa propre ligne, sans donnee metier.

## 6. Ecritures restantes (27, a migrer dans les PR suivantes du lot)

| Table | Fichiers | Ticket |
|---|---|---|
| `vehicle_documents` | `Documents/VehicleDocumentModal.tsx`, `VehicleDocumentsView.tsx` | T2-07 |
| `stockages_carburant` | `Fuel/PagesStockage.tsx` | T2-09 |
| `maintenance_orders`, `maintenance_schedules` | `Maintenance/ActionOrdre.tsx`, `FormulaireOrdre.tsx`, `ActionPlanPreventif.tsx`, `FormulairePlanning.tsx` | T2-10 (KD-09) |
| `stock_items`, `warehouses` | `Stock/ActionStock.tsx`, `FormulaireStock.tsx` | T2-11 |
| `points_controle_depart`, `settings` | `Hse/ControlesDepartView.tsx`, `Settings/ReglagesServeur.tsx`, `Auth/SecuriteCompte.tsx` | T2-12 (KD-17, `mfa_exige`) |
| `societe`, `profiles` | `Settings/FicheSociete.tsx`, `Settings/UserModal.tsx` | T2-13 |
| `profiles` (`last_login`, `signUp` mort), `quick_actions_log` | `contexts/AuthContext.tsx`, `QuickActions/QuickActionsPanel.tsx` | T2-14 |

## 7. Ecarts au lot de reference

- Numerotation : migrations `20261211...` et tests 100 a 103 (plage attribuee a cette PR) au lieu de `20261210...` et 98 a 105 du lot.
- Distances de reference : le droit reste `contracts` (politiques existantes), et non `trips` comme ecrit au ticket T2-04 ; la separation « qui definit ne valide pas » n'a pas d'objet tant qu'aucune validation de distance de reference n'existe (la validation porte sur la distance d'un voyage, deja separee par D-043). Une distance ne se modifie jamais : desactivation motivee puis nouvelle saisie.
- `habilitations_requises` : la levee d'une exigence supprime la ligne de parametrage, dans la fonction serveur seulement, avec motif et contenu precedent au journal (la table n'a pas de colonne d'etat ; en ajouter une imposerait de modifier les controles du dispatch).
- Sites : creation ouverte a tout ecrivain du module `settings` (comme la politique existante) ; modification et activation limitees aux sites permis (`site_permis`), resserrement par rapport a la politique actuelle qui ne bornait pas.
- `journal_contrats` n'a pas de garde append-only (seuls les privileges l'empechent) : inchange ici, a traiter avec T2-15.

## 8. Risques et retour arriere

- Risque principal : une garde ou un controle oublie dans une fonction `SECURITY DEFINER` (la RLS ne s'y applique pas). Chaque fonction controle explicitement droit et perimetre ; revue independante demandee (RLS, SECURITY DEFINER, argent, migration).
- Les politiques d'ecriture directe restent : un client ancien continue de fonctionner, et un appel direct reste possible jusqu'a T2-15.
- Retour arriere : revert des ecrans ; les fonctions restent sans appelant ; `journal_referentiels` est conserve (additif). Les gardes redefinies restent compatibles (meme comportement pour l'API et les fonctions d'avenant).

## 9. Decision proposee (D-195, a consigner par le proprietaire du registre)

| D-195 | 2026-11-23 | Proposee (branche `transfo/t2-ecritures`, lot T2 ; non deployee) | **Ecritures des referentiels par fonctions serveur (lot T2, premiere livraison)**. (1) Les referentiels de la chaine J1 (contrats, versions, tarifs, engagements, comites, distances de reference, engins, chauffeurs, habilitations, sites, fermetures, organisations) ne s'ecrivent plus depuis le navigateur que par des fonctions `SECURITY DEFINER` (`definir_*`, `changer_statut_*`, `desactiver_*`, `lever_*`, `revoquer_*`) : droit de module, perimetre de site, liste blanche des champs, motif obligatoire pour toute modification d'une donnee enregistree ou engagee (engin, chauffeur, site, contrat non brouillon, statut, desactivation, levee, revocation), journal (`journal_contrats` avec motif, `journal_flotte`, nouveau `journal_referentiels` append-only, lisible dans le seul perimetre de site, sans donnee personnelle en clair). (2) Les gardes de saisie D-079 s'appliquent aux fonctions serveur comme aux appels directs (`appel_api()`, indicateur de transaction `sigtb.ecriture_api`) ; les fonctions d'avenant gardent leur contournement. (3) Cliquet `ECRITURES_DIRECTES_BASELINE` dans la CI locale (27 apres cette livraison) ; seule ecriture directe admise : la preference de langue (`user_preferences`). (4) Les politiques d'ecriture directe ne seront retirees (T2-15) qu'apres bascule de tous les ecrans et deploiement. |
