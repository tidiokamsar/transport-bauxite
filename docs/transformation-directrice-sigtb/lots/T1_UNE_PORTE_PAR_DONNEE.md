# Lot T1. Une porte par donnee, une formule par indicateur

Redige le 2026-11-23 (`date -u`), commit `2118f4f`. Sources : doc 33 (T1), doc 04 (ecarts Tonnage, Ticket CBG, Versions de tarif, Controle Neemba), doc 05 (P02, P04, P05, propositions P02-a et P05-a), doc 07 (R-01, R-05, L1, C1), doc 12 (section 5), doc 15 (section 5). Conventions (horodatage, pgTAP, estimation, RI) : voir `T0_FONDATIONS.md`, section "Conventions communes".

## 1. Objectif

Qu'une donnee de la chaine J1 n'ait qu'une entree et qu'un indicateur n'ait qu'une formule : un tonnage retenu par voyage lu par tous les ecrans ; un ticket CBG entre une seule fois ; une operation facturee ou controlee au tarif de sa date ; des heures productives eligibles pour les engins factures a l'heure ; une seule porte de cloture de poste et de saisie des releves de compteur.

## 2. Perimetre et hors perimetre

| Perimetre | Hors perimetre |
|---|---|
| Tonnage retenu unique (R-01, L1, C1) ; ticket CBG : cinq portes vers deux (import du releve, fiche FCBG ; rattachement direct devenu correction motivee) ; version de tarif a la date d'operation dans `generer_facture`, `controler_facture_fournisseur`, `dossier_financier` ; heures productives exigees sur la FP pour les engins dont le tarif applicable est a l'heure ; controle Neemba sur ces heures ; cloture du poste par la seule FCS (P02-a) ; releves de compteur par la seule FR ; colonnes heritees de `trips` declarees non sources (P05-a) | Signature unique de la facture et statut de rotation (T3) ; saisies multiples carburant, incidents, immobilisations (doc 07 section 7, traitees en T5) ; pagination et ecritures directes de referentiels (T2) ; saisie des tarifs et contrats reels (proprietaire) |

## 3. Decisions KOGON prealables

| Decision | Tickets | Comportement par defaut |
|---|---|---|
| KD-04 Une porte pour le ticket CBG | T1-05, T1-06, T1-07 | Import du releve et fiche FCBG ; le rattachement direct depuis le voyage devient une correction motivee avec piece |
| P02-a Une seule porte de cloture de poste (doc 05 ; absente du registre KD, modifie D-180 sur ce point) | T1-13 | Le bouton du Dispatch ouvre la saisie de la FCS ; la cloture directe reste possible pour l'administrateur avec motif journalise, le temps de la recette |
| P05-a Colonnes heritees de `trips` (doc 05 ; absente du registre KD) | T1-04 | Commentaire "heritee, non source" en base et retrait des ecrans ; aucune suppression |
| Definition contractuelle de l'heure productive eligible (doc 15 section 7) | T1-10, T1-11 | Sans definition : le champ est exige, la valeur saisie est celle du pointeur ; le controle Neemba affiche "definition contractuelle a fournir" |
| Tolerance du controle Neemba (doc 04, ligne Controle Neemba) | T1-11 | Sans valeur : tout ecart non nul est signale, jamais accepte automatiquement |
| Notes de version des chiffres modifies (doc 33 T1, risques) | T1-03 | Publiees dans `docs/SIGTB_RELEASE_NOTES.md` ; aucune facture reelle n'existe a ce jour (D-190) |

## 4. Tickets

### T1-01. Fonction unique de tonnage retenu par voyage RI

| Champ | Contenu |
|---|---|
| Description | Deux formules coexistent : `v_realisation_objectifs` somme `coalesce(trips.accepted_tonnage, trips.net_weight_reception)` (`20261202110000_tonnage_net_sigtb.sql`), `v_tonnage_voyages` retient la ligne de reconciliation facturable, sinon le releve CBG rapproche, le ticket, le releve KOGON (`20261201180000_voyages_dossier_indicateurs.sql`). Retenir la regle de `v_tonnage_voyages` (doc 07 L1, D-146, D-155) et l'exposer par une fonction pour les lecteurs SQL, avec la source et le niveau de verite (doc 05 section 0). |
| Fichiers | Aucun fichier d'interface dans ce ticket |
| SQL | A CREER `public.tonnage_retenu_voyage(p_trip uuid) RETURNS TABLE (tonnes numeric, source text, niveau text)`, `STABLE`, `SECURITY INVOKER`, lisant `v_tonnage_voyages` (nom choisi pour ne pas confondre avec la cle JSON `tonnage_retenu` des documents, qui est une somme de lignes de reconciliation : `20261206140000_documents_officiels.sql` l. 705) |
| Migration | `20261209090000_t1_tonnage_retenu_unique.sql` |
| Ecrans, routes | Aucun |
| Droits | Ceux de `v_tonnage_voyages` (RLS des tables sous-jacentes, `site_permis`) |
| Acceptation | Pour tout voyage, `tonnage_retenu_voyage(id)` = ligne de `v_tonnage_voyages` ; voyage sans pesee : tonnes NULL, source "aucune", jamais 0 |
| Tests | pgTAP `92_t1_tonnage_unique.test.sql` sur jeu isole (annee 2001) : quatre sources, priorite respectee, NULL sans source |
| Dependances | T0 termine |
| Estimation, risque | M ; risque : un ecran lisait une colonne heritee, constate par T1-03 |
| Retour arriere | `DROP FUNCTION` dans une migration inverse (aucun lecteur avant T1-02) |

### T1-02. Realigner les vues de realisation sur la source unique RI

| Champ | Contenu |
|---|---|
| Description | Redefinir `v_realisation_objectifs` et `v_realisation_ventilation` (derniere definition `20261202110000`) pour sommer le tonnage de `v_tonnage_voyages` ; meme colonnes en sortie, plus `source` et `fiabilite` (regle 5). |
| Fichiers | Aucun |
| SQL | `CREATE OR REPLACE VIEW public.v_realisation_objectifs`, `public.v_realisation_ventilation` (`security_invoker`) ; lecture `v_tonnage_voyages`, `objectifs_production` |
| Migration | `20261209090000_t1_tonnage_retenu_unique.sql` |
| Ecrans, routes | `/operations/planification` (actuel `#/planification`), `/pilotage/commandement` |
| Droits | `planning` lecture (inchange) |
| Acceptation | Given un jeu isole, When on lit la realisation d'un objectif et `v_production_tonnage` sur la meme periode, Then les tonnages sont egaux |
| Tests | pgTAP 92 : egalite des deux lectures ; colonnes inchangees (`has_column`) |
| Dependances | T1-01 |
| Estimation, risque | M ; chiffre visible modifie (notes de version, T1-03) |
| Retour arriere | Reappliquer la definition de `20261202110000` |

### T1-03. Lecteurs d'interface et indicateurs derives sur le tonnage retenu

| Champ | Contenu |
|---|---|
| Description | Inventorier et realigner tous les lecteurs : `src/components/Pilotage/tonnage.ts`, `Pilotage/pilotage.ts`, `Pilotage/TonnageProvisoireRetenu.tsx`, `Pilotage/ChaineIntegree.tsx`, `Dashboard/DashboardView.tsx`, `Planning/PlanificationView.tsx`, `Planning/PagesObjectif.tsx`, `Jumeau/JumeauView.tsx`, `Operations/DetailVoyage.tsx` (constat `grep -rln "v_realisation_objectifs\|v_production_tonnage\|v_tonnage_voyages" src`). Cote serveur, verifier `indicateurs_exploitation` et les ratios carburant et pneus (doc 11, observation E-14) : remplacer toute lecture de `accepted_tonnage`, `net_weight_reception` ou du net de ticket par `tonnage_retenu_voyage`. Chaque tuile affiche periode, source, fiabilite, heure. Rediger les notes de version. |
| Fichiers | Les neuf fichiers cites ; `docs/SIGTB_RELEASE_NOTES.md` |
| SQL | `CREATE OR REPLACE FUNCTION public.indicateurs_exploitation` (derniere definition `20261202110000`) si elle lit une colonne heritee ; `v_pneus_indicateurs` si elle lit le net du ticket (A VERIFIER) |
| Migration | `20261209100000_t1_indicateurs_tonnage_retenu.sql` (seulement si une fonction ou vue serveur est touchee) |
| Ecrans, routes | `/tableau-de-bord`, `/pilotage/commandement`, `/operations/planification`, `/operations/voyages/:id` |
| Droits | Inchanges |
| Acceptation | Les tonnes du jour sont identiques au tableau de bord, a la planification et au centre de pilotage pour une meme periode et un meme site ; aucun KPI sans mention de periode, source et heure |
| Tests | vitest de `Pilotage/tonnage.ts` ; E2E `e2e/centre-pilotage.spec.ts` et `e2e/planification.spec.ts` (meme valeur affichee sur les deux ecrans) |
| Dependances | T1-02 |
| Estimation, risque | M ; regression visuelle |
| Retour arriere | Revert du commit d'interface ; migration inverse si une fonction serveur a ete touchee |

### T1-04. Colonnes heritees de `trips` declarees non sources (P05-a)

| Champ | Contenu |
|---|---|
| Description | `trips.gross_weight`, `tare_weight`, `net_weight`, `load_weight`, `net_weight_reception` subsistent. Prouver par grep (migrations et `src/`) qu'aucun calcul de facturation ne les lit apres T1-03 ; poser un commentaire de colonne ; retirer leur affichage comme valeur de reference dans les ecrans. Aucune suppression. |
| Fichiers | Ecrans qui les affichent (constat par `grep -rn "net_weight\|gross_weight\|tare_weight\|load_weight" src`) |
| SQL | `COMMENT ON COLUMN public.trips.<colonne> IS 'Heritee, non source (P05-a)'` |
| Migration | `20261209110000_t1_colonnes_heritees_trips.sql` |
| Ecrans, routes | `/operations/voyages/:id` |
| Droits | Sans objet |
| Acceptation | Liste des lecteurs SQL des cinq colonnes jointe a la PR, vide pour toute fonction de facturation (`generer_facture`, `decider_ligne_reconciliation`, `facture_cbg_donnees`) |
| Tests | pgTAP 92 : `col_has_comment` (ou equivalent) sur les cinq colonnes |
| Dependances | T1-03 ; P05-a |
| Estimation, risque | S ; nul |
| Retour arriere | `COMMENT ... IS NULL` |

### T1-05. Rattachement direct du ticket CBG devenu correction motivee (KD-04) RI

| Champ | Contenu |
|---|---|
| Description | Cinq portes ecrivent un ticket : `saisir_ligne_fiche`/FR, `importer_releve_cbg_v2`, `enregistrer_brouillon_pesee_agent`, `rattacher_ticket_cbg` (appele par `Operations/EtapeVoyage.tsx` l. 78 dans le geste d'etape, D-078), `rectifier_ticket_pesee_cbg`. Cible : deux portes de saisie (import du releve CBG, fiche FCBG validee) ; `rattacher_ticket_cbg` exige desormais un motif et une piece jointe, journalise "correction", et n'est plus propose dans le geste d'etape. |
| Fichiers | `src/components/Operations/EtapeVoyage.tsx` (retrait de la saisie du ticket dans l'etape), `src/components/Operations/DetailVoyage.tsx` (onglet tickets : lien vers la pesee et action "corriger le rattachement") |
| SQL | `CREATE OR REPLACE FUNCTION public.rattacher_ticket_cbg` (derniere definition `20261121160000_defauts_bloquants_j1.sql`) : motif obligatoire, piece `pieces_jointes` confirmee exigee, refus si le voyage a deja un ticket issu d'un releve importe |
| Migration | `20261209120000_t1_ticket_cbg_une_porte.sql` |
| Ecrans, routes | `/operations/voyages/:id/avancer` (sans ticket), `/operations/pesee/tickets/:id/rectifier` |
| Droits | `trips` ecriture ; garde `garde_aal2` si `mfa_exige` (inchange) |
| Acceptation | Given un voyage livre, When on avance l'etape, Then aucun champ ticket ; When on rattache sans motif ou sans piece, Then refus ; When avec motif et piece, Then ligne journalisee type correction |
| Tests | pgTAP `93_t1_ticket_une_porte.test.sql` ; E2E `e2e/voyages.spec.ts` et `e2e/tickets-cbg.spec.ts` mis a jour |
| Dependances | T0 ; KD-04 |
| Estimation, risque | M ; risque d'usage : la saisie au pont depend de l'import et de la FCBG (frequence du releve CBG non consignee, doc 05 P05) |
| Retour arriere | Reappliquer la definition de `20261121160000` ; revert de l'interface |

### T1-06. Refus de doublon de ticket entre les portes RI

| Champ | Contenu |
|---|---|
| Description | Un ticket deja connu par le releve CBG importe doit etre refuse en saisie manuelle (FCBG, rattachement) et inversement signale a l'import (doublon marque, jamais ecrase). Garde serveur commune appelee par chaque porte. |
| Fichiers | Aucun (messages serveur affiches par les ecrans existants) |
| SQL | A CREER `public.ticket_cbg_connu(p_numero text, p_site uuid) RETURNS jsonb` (source, date, voyage) ; appel dans `saisir_fiche_pesee_agent`, `rattacher_ticket_cbg` ; lecture `releves_cbg_lignes`, `tickets_pesee_cbg`, `releves_terrain_kogon` |
| Migration | `20261209120000_t1_ticket_cbg_une_porte.sql` |
| Ecrans, routes | `/operations/pesee/releves/import`, `/operations/fiches/:id/saisir-ligne` |
| Droits | `trips` ecriture |
| Acceptation | Given un ticket importe par releve, When il est saisi dans une FCBG, Then la ligne est refusee avec "deja importe le JJ/MM" ; reimport du meme fichier refuse (empreinte, existant) |
| Tests | pgTAP 93 : doublon releve puis fiche, fiche puis releve (doublon marque), reimport refuse |
| Dependances | T1-05 |
| Estimation, risque | M ; risque : faux doublon si deux sites partagent une numerotation (cle `numero` + site + date, a confirmer avec le format du releve CBG fourni par le proprietaire) |
| Retour arriere | Migration inverse reappliquant les definitions precedentes |

### T1-07. Pesee : regrouper les entrees d'interface

| Champ | Contenu |
|---|---|
| Description | Les composants de pesee sont ranges dans `Fiches/` (doc 07 D7). Faire de `/operations/pesee` l'unique entree (onglets tickets, releves, rapprochement, anomalies, fiches KOGON) ; le voyage n'affiche que l'etat et un lien. Le deplacement de dossier `Pesee/` est fait ici sans changement de comportement. |
| Fichiers | `src/components/Fiches/TicketsCbgView.tsx`, `PeseeRelevesCbg.tsx`, `PeseeRapprochement.tsx`, `PeseeAnomalies.tsx`, `DossierPeseeVoyage.tsx`, `pesee.ts` (vers `src/components/Pesee/`) ; `src/App.tsx` (imports) |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | `/operations/pesee` (actuel `#/tickets-cbg`) |
| Droits | `trips` |
| Acceptation | Aucun autre ecran n'appelle `rattacher_ticket_cbg` hors action de correction ; E2E pesee verts |
| Tests | E2E `e2e/tickets-cbg.spec.ts` |
| Dependances | T1-05 |
| Estimation, risque | S ; faible |
| Retour arriere | Revert |

### T1-08. Version de contrat applicable a la date d'operation dans la facture CBG RI

| Champ | Contenu |
|---|---|
| Description | `generer_facture` (`20261111120000_reconciliation_factures.sql` l. 387) prend la derniere version dont `date_effet <= periode_fin`. Ventiler chaque ligne par version applicable a `reconciliation_lignes.date_voyage` : une ligne de facture par (tarif, version) ; un avenant en cours de periode decoupe la quantite. Unite et prix suivent la version (D-033, priorite engin, categorie, unique). |
| Fichiers | `src/components/Facturation/DetailFacture.tsx` (affichage de la version par ligne), `src/components/Facturation/FactureImprimable.tsx` (version par ligne a l'impression) |
| SQL | A CREER `public.version_contrat_applicable(p_contrat uuid, p_date date) RETURNS uuid` (lecture `contrat_versions`) ; `CREATE OR REPLACE FUNCTION public.generer_facture` ; tables `facture_lignes` (colonne A CREER `contrat_version_id` si absente, additive, `IF NOT EXISTS`), `contrat_tarifs`, `reconciliation_lignes` |
| Migration | `20261209130000_t1_tarif_date_operation.sql` |
| Ecrans, routes | `/finance/factures/nouveau?rapprochement=`, `/finance/factures/:id` |
| Droits | `invoices` ecriture (inchange) |
| Acceptation | Given un contrat avec version 1 jusqu'au 14 et version 2 a partir du 15, et des voyages du 1er au 30, When `generer_facture`, Then deux lignes par tarif, quantites egales aux sommes par plage de dates, prix de chaque version ; facture sans avenant : resultat identique a l'existant |
| Tests | pgTAP `94_t1_version_tarif.test.sql` (avenant en cours de periode, sans avenant, unite changee par avenant) |
| Dependances | T0 ; T1-01 |
| Estimation, risque | L ; argent : revue independante obligatoire |
| Retour arriere | Reappliquer la definition de `20261111120000` ; la colonne ajoutee reste (additive) |

### T1-09. Meme regle dans le controle Neemba et le dossier financier RI

| Champ | Contenu |
|---|---|
| Description | `controler_facture_fournisseur` (derniere definition `20261201170000_voyages_acceptation_tonnes.sql`) prend aussi la version a `periode_fin` ; `dossier_financier` (`20261128130000_lot7_chaine_financiere.sql`) la version a `date_emission`. Appliquer `version_contrat_applicable` a la date de chaque pointage ou voyage. |
| Fichiers | `src/components/Contrats/DetailFactureNeemba.tsx` |
| SQL | `CREATE OR REPLACE FUNCTION public.controler_facture_fournisseur`, `public.dossier_financier` ; tables `factures_fournisseur_lignes`, `pointages_engins` |
| Migration | `20261209130000_t1_tarif_date_operation.sql` |
| Ecrans, routes | `/finance/factures-neemba/:id/controler` |
| Droits | `contracts` ecriture |
| Acceptation | Meme scenario d'avenant que T1-08 : `montant_attendu` par ligne = somme par plage de version ; `dossier_financier` affiche les versions par periode |
| Tests | pgTAP 94 |
| Dependances | T1-08 |
| Estimation, risque | M ; argent |
| Retour arriere | Reappliquer les definitions precedentes |

### T1-10. Heures productives exigees sur la FP pour les engins factures a l'heure RI

| Champ | Contenu |
|---|---|
| Description | `pointages_engins.heures_productives` est facultatif (doc 12 section 5). L'exiger a la saisie et a la validation de la FP lorsque le tarif applicable a l'engin (D-033, date du pointage) a l'unite `heure` ; sinon facultatif. L'ecart "heures productives > heures de marche" est refuse (controle client deja present dans `Fiches/cycleFiche.ts` `erreursPointage`, a porter cote serveur). |
| Fichiers | `src/components/Fiches/cycleFiche.ts` (aligner sur la regle serveur), `src/components/Fiches/socle/SaisieFiche.tsx` |
| SQL | `CREATE OR REPLACE FUNCTION public.saisir_pointage_fiche` (derniere definition `20261206100000_fiches_flotte.sql`), `public.fiche_ecarts_pointage_engins`, `public.fiche_ligne_pointage_engins` ; lecture `contrat_tarifs` via `version_contrat_applicable` |
| Migration | `20261209140000_t1_heures_productives.sql` |
| Ecrans, routes | `/flotte/engins/fiches/:action` (actuel `VehiclesView` cas speciaux), `/operations/fiches/:id/saisir-ligne` |
| Droits | `maintenance` (inchange) ; validation par une autre personne (inchangee) |
| Acceptation | Given une chargeuse au tarif horaire, When la ligne FP n'a pas d'heures productives, Then ecart bloquant a la validation ; Given un camion au km, Then champ facultatif |
| Tests | pgTAP `95_t1_heures_productives.test.sql` ; vitest `cycleFiche.test.ts` complete |
| Dependances | T1-08 (fonction de version) |
| Estimation, risque | M ; donnee manquante : definition contractuelle a fournir |
| Retour arriere | Reappliquer les definitions precedentes |

### T1-11. Controle Neemba sur les heures productives eligibles RI

| Champ | Contenu |
|---|---|
| Description | `controler_facture_fournisseur` somme `pointages_engins.heures_marche` (`20261112100000_facturation_par_engin.sql` l. 117). Remplacer par la somme des heures productives des FP validees pour les tarifs a l'heure ; un pointage sans heures productives rend la quantite attendue NULL et la ligne "a completer", jamais estimee. Tolerance d'ecart a parametrer (A CREER dans `settings`, aucune valeur par defaut ; sans valeur, tout ecart non nul est signale). |
| Fichiers | `src/components/Contrats/DetailFactureNeemba.tsx`, `src/components/Contrats/ActionFactureNeemba.tsx` (l. 81 et 97) |
| SQL | `CREATE OR REPLACE FUNCTION public.controler_facture_fournisseur` ; `settings` (cle de tolerance A CREER, nom propose `tolerance_controle_loueur_pct`) |
| Migration | `20261209140000_t1_heures_productives.sql` |
| Ecrans, routes | `/finance/factures-neemba/:id/controler` |
| Droits | `contracts` ecriture |
| Acceptation | Given 10 h de marche et 8 h productives validees, When controle, Then quantite attendue 8 ; Given une FP sans heures productives, Then ligne "a completer" et montant attendu NULL |
| Tests | pgTAP 95 ; E2E `e2e/factures-neemba.spec.ts` |
| Dependances | T1-10, T1-09 |
| Estimation, risque | M ; argent |
| Retour arriere | Reappliquer la definition precedente |

### T1-12. Pages de saisie et de controle alignees (interface FP et Neemba)

| Champ | Contenu |
|---|---|
| Description | Afficher sur la FP, pour chaque engin, l'unite du tarif applicable et l'exigence des heures productives ; sur le controle Neemba, la base utilisee (heures productives, km livres), la version de tarif et la tolerance appliquee ou "non parametree". |
| Fichiers | `src/components/Fiches/socle/SaisieFiche.tsx`, `src/components/Contrats/DetailFactureNeemba.tsx` |
| SQL | Lecture seule |
| Migration | Aucune |
| Ecrans, routes | `/flotte/engins/fiches/:action`, `/finance/factures-neemba/:id` |
| Droits | Inchanges |
| Acceptation | Chaque montant attendu affiche sa base, sa version et son unite |
| Tests | E2E `e2e/factures-neemba.spec.ts`, `e2e/fiches.spec.ts` |
| Dependances | T1-10, T1-11 |
| Estimation, risque | S ; faible |
| Retour arriere | Revert |

### T1-13. Cloture du poste par la seule FCS (P02-a) RI

| Champ | Contenu |
|---|---|
| Description | Deux portes : la FCS validee (`fiche_ligne_cloture_poste`, derniere definition `20261207110000_fiches_decisions_proprietaire.sql`) et la cloture directe du Dispatch (`Dispatch/FenetresShift.tsx` l. 58, `changer_etat_poste` ; `cloturer_shift`, `20261121210000_dispatch_control_center.sql`). Le bouton du Dispatch ouvre la saisie de la FCS ; `cloturer_shift` et `changer_etat_poste` vers l'etat clos refusent sans FCS validee, sauf administrateur avec motif journalise (defaut de P02-a). |
| Fichiers | `src/components/Dispatch/FenetresShift.tsx`, `src/components/Dispatch/PanneauShift.tsx`, `src/components/Postes/ActionPoste.tsx` |
| SQL | `CREATE OR REPLACE FUNCTION public.cloturer_shift`, `public.changer_etat_poste` ; tables `postes`, `postes_journal`, `fiches_terrain` |
| Migration | `20261209150000_t1_cloture_poste_fcs.sql` |
| Ecrans, routes | `/operations/postes/:id/cloturer`, `/operations/dispatch/shift/:instance` |
| Droits | `trips` ecriture ; derogation : `is_admin()` avec motif |
| Acceptation | Given un poste ouvert sans FCS validee, When cloture depuis le Dispatch par un chef de poste, Then refus et ouverture de la FCS ; Given une FCS validee, Then poste clos et bilan identique a celui de la FCS |
| Tests | pgTAP `96_t1_portes_uniques.test.sql` ; E2E `e2e/postes.spec.ts`, `e2e/dispatch-control-center.spec.ts` |
| Dependances | T0 ; P02-a |
| Estimation, risque | M ; risque d'usage si la FCS n'est pas imprimee en debut de poste |
| Retour arriere | Reappliquer les definitions de `20261121210000` |

### T1-14. Releves de compteur par la seule fiche FR

| Champ | Contenu |
|---|---|
| Description | `Trips/KilometrageView.tsx` (l. 108) saisit les releves par `saisir_releve_compteur` alors que la FR les applique a sa validation (`fiche_ligne_releve_kilometrique`). Retirer la saisie directe de l'ecran ; garder la validation de distance (`valider_distance_voyage`, l. 120) et la correction (`corriger_releve_compteur`). Cote serveur, `saisir_releve_compteur` n'est plus executable par `authenticated` hors fonction d'application de fiche si le controle est retenu (A VERIFIER : appelants Android et sync dans `sync_operations_autorisees`). |
| Fichiers | `src/components/Trips/KilometrageView.tsx` |
| SQL | `REVOKE EXECUTE ON FUNCTION public.saisir_releve_compteur(...) FROM authenticated` seulement apres verification des appelants ; sinon garde d'origine dans la fonction |
| Migration | `20261209160000_t1_releves_porte_fr.sql` |
| Ecrans, routes | `/operations/kilometrage`, `/operations/fiches/:id/saisir-ligne` |
| Droits | `trips` |
| Acceptation | Aucun bouton de saisie de releve hors fiche ; une correction reste possible, journalisee |
| Tests | pgTAP 96 (appel direct refuse si revocation retenue) ; E2E `e2e/kilometrage.spec.ts` |
| Dependances | T0 |
| Estimation, risque | S ; risque : rupture d'un appelant mobile non inventorie (verifier `android/app/src/main/java/gn/sigtb/terrain/reseau/Routes.kt`) |
| Retour arriere | `GRANT` inverse ; revert interface |

### T1-15. Scenario serveur J1 partiel et rejeu

| Champ | Contenu |
|---|---|
| Description | Scenario pgTAP sur le modele du test 70 (transaction annulee) : objectif, poste ouvert, voyage cree et avance, FR validee par une autre personne, releve CBG importe, rapprochement, reconciliation, facture brouillon a deux versions de tarif, controle Neemba sur heures productives. Rejouer toutes les migrations. |
| Fichiers | `scripts/ci-locale.sh` (inclusion automatique) |
| SQL | Fonctions existantes de la chaine |
| Migration | Aucune |
| Ecrans, routes | Aucun |
| Droits | Comptes de test crees dans la transaction |
| Acceptation | Scenario vert ; chaque ligne de facture remonte a ses voyages, releves et tickets par requete |
| Tests | pgTAP `97_t1_scenario_j1.test.sql` |
| Dependances | T1-01 a T1-14 |
| Estimation, risque | M ; aucun |
| Retour arriere | Sans objet |

### T1-16. Notes de version et documents de reference

| Champ | Contenu |
|---|---|
| Description | Consigner les decisions appliquees (D-191 et suivantes : tonnage unique, une porte ticket, version a la date d'operation, heures productives, cloture FCS, releves FR) ; notes de version des chiffres modifies ; mise a jour de `docs/SIGTB_MODULE_COVERAGE_MATRIX.md`. |
| Fichiers | `docs/SIGTB_2.0_DECISIONS.md`, `docs/SIGTB_RELEASE_NOTES.md`, `docs/SIGTB_MODULE_COVERAGE_MATRIX.md`, `docs/SIGTB_MASTER_EXECUTION_PLAN.md` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Aucun |
| Droits | Sans objet |
| Acceptation | Chaque decision citee par le ticket qui l'applique |
| Tests | Aucun |
| Dependances | T1-15 |
| Estimation, risque | S ; nul |
| Retour arriere | Revert |

## 5. Ordre et dependances

```mermaid
flowchart LR
  T0[Lot T0] --> A[T1-01 tonnage] --> B[T1-02 vues] --> C[T1-03 lecteurs] --> D[T1-04 colonnes heritees]
  T0 --> E[T1-05 ticket correction] --> F[T1-06 doublon] 
  E --> G[T1-07 pesee]
  A --> H[T1-08 version facture] --> I[T1-09 Neemba et dossier]
  H --> J[T1-10 heures productives] --> K[T1-11 controle Neemba] --> L[T1-12 pages]
  I --> K
  T0 --> M[T1-13 cloture FCS]
  T0 --> N[T1-14 releves FR]
  C & D & F & G & L & M & N --> O[T1-15 scenario] --> P[T1-16 docs]
```

## 6. Synthese

| Tickets | Estimation | Migrations proposees | pgTAP |
|---|---|---|---|
| 16 (S x 5, M x 10, L x 1) | 41 a 70 jours | `20261209090000` a `20261209160000` (7 fichiers) | 92 a 97 |

## 7. Definition de termine du lot

1. Une seule source de tonnage : egalite prouvee par le test 92 et par l'E2E des deux ecrans.
2. Plus aucun geste d'etape ne saisit de ticket ; doublon refuse entre portes (test 93).
3. Une facture ou un controle chevauchant un avenant est ventile par version (test 94), relu par un agent distinct (argent).
4. Controle Neemba sur heures productives, montant NULL si la donnee manque (test 95).
5. Cloture de poste et releves de compteur par une seule porte (test 96).
6. Scenario 97 vert dans le rejeu complet ; notes de version publiees ; aucune valeur de tolerance ou de tarif inventee.
