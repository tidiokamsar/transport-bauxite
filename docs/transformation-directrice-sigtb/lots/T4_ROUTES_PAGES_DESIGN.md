# Lot T4. Routes par pilier, pages dediees, design system

Redige le 2026-11-23 (`date -u`), commit `2118f4f`. Sources : doc 33 (T4), doc 20 (routes, sections 2 a 5, lots R-1 a R-6), doc 18 (design system, etapes DS-1 a DS-6), docs 16, 17, 19, doc 07 (R-11, R-13, R-14, R-20, R-21, D2, L3, U1 a U4). Conventions : voir `T0_FONDATIONS.md`. Detail moins fin que T0 a T3 : les specifications de chaque route sont au doc 20 et ne sont pas recopiees.

## 1. Objectif

Une experience coherente : adresses stables et lisibles par pilier, gardes de droits avant toute requete, aucune operation metier en fenetre modale, confirmations normalisees, tokens et composants du design system, niveaux de verite visibles.

## 2. Perimetre et hors perimetre

| Perimetre | Hors perimetre |
|---|---|
| Routeur maison v2 (TD-02) : table declarative, gardes, redirections, garde de sortie, mode historique ; module de droit `hse` ; navigation en dix sections et "Mon travail" ; conversion des 14 fichiers a fenetre metier et des `window.confirm` ; decoupage d'`AdminSettingsView.tsx`, `DispatchView.tsx`, `EspacesPneus.tsx` ; cycle de fiche unique lu du serveur (L3) ; ecran carte unique (D2) ; etapes DS-1 a DS-5 | Mode sombre DS-6 (DS2 : apres J1) ; outil d'accessibilite en dependance (DS3, non decide) ; ecrans hors menu `/plus-tard/*` et paie (fenetres non converties tant que non repris, doc 20 3.9 et 3.11) ; PWA (T6) |

## 3. Decisions KOGON prealables

| Decision | Tickets | Comportement par defaut |
|---|---|---|
| KD-10 Dix sections de menu, Sites/Shifts/Infrastructures en Administration | T4-07 | Valider (doc 19) |
| KD-11 Adresses sans `#` (doc 20 R1) | T4-06 | Oui, au lot R-4 ; `deploy/vps/sigtb.caddy` sert deja `try_files {path} /index.html`, aucun changement du serveur partage |
| KD-12 Orange reserve aux actions, ambre pour "attention" (doc 18 DS1) | T4-13, T4-14 | Oui |
| KD-08 Module de droit HSE (P12-a) | T4-03 | Oui, module `hse` distinct de `trips` |
| Routeur maison v2 ou react-router (doc 20 R2 ; registre : TD-02 autonome) | T4-01 a T4-06 | Routeur maison v2, sans dependance ; react-router serait une derogation a consigner |
| Route des engins (doc 20 R3, absente du registre KD) | T4-04 | `/flotte/engins` avec filtre de categorie et alias `/flotte/camions` |
| DS2 Mode sombre | hors lot | Apres la migration J1 |

## 4. Tickets

### T4-01. Table declarative des routes et `RouteurApp` (R-1)

| Champ | Contenu |
|---|---|
| Description | Correspondance de motifs `/:id` (environ 60 lignes testees), table `src/routes/catalogue.ts` (motif, pilier, module, libelle, droit de lecture, droit d'ecriture du geste, composant `lazy`, autorisation hors ligne, ancienne adresse), `RouteurApp` remplacant le `switch` de `renderView` dans `App.tsx`, pages communes acces refuse et introuvable (doc 20 section 2.2). |
| Fichiers | `src/components/ui/routeur.ts`, `src/components/ui/routeur.test.ts`, `src/App.tsx` ; A CREER `src/routes/catalogue.ts`, `src/routes/RouteurApp.tsx` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | `/acces-refuse`, `/introuvable` et toutes les routes du doc 20 section 3 |
| Droits | Lus de la table, verifies par `AuthContext` (`canAccessModule`, l. 201) |
| Acceptation | Given un compte sans droit `invoices`, When il colle `/finance/factures/<id>`, Then page "Acces non autorise" et aucune requete de donnees (verifie par l'onglet reseau dans l'E2E) ; identifiant mal forme = introuvable sans requete |
| Tests | vitest `routeur.test.ts` etendu (motifs, segments reserves) ; E2E acces direct |
| Dependances | T2-17 (pagination dans `PageListe`) |
| Estimation, risque | M ; risque de regression de navigation couvert par les 88 adresses E2E |
| Retour arriere | Revert ; l'ancien `switch` reste dans l'historique git |

### T4-02. Gardes de droits par route (R-13, S4)

| Champ | Contenu |
|---|---|
| Description | Remplacer `modulePermissionMap` de `contexts/AuthContext.tsx` (l. 206) par la table des routes ; garde de lecture et garde d'ecriture (`nouveau`, `modifier`, actions) avec lien vers la fiche en lecture. Le serveur reste juge. |
| Fichiers | `src/contexts/AuthContext.tsx`, `src/routes/catalogue.ts` |
| SQL | Lecture `v_droits_modules` (existante) |
| Migration | Aucune |
| Ecrans, routes | Toutes |
| Droits | `has_module_view`, `has_module_write`, `droits_utilisateur` (D-036) |
| Acceptation | Chaque route a un droit declare (test unitaire qui parcourt la table) ; un compte en lecture voit "Action non disponible" sur une action |
| Tests | vitest (table complete) ; E2E `e2e/droits-utilisateurs.spec.ts` |
| Dependances | T4-01 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T4-03. Module de droit HSE (KD-08, P12-a, S5) RI

| Champ | Contenu |
|---|---|
| Description | `incidents` et `alerts` sont sous `reports`, prevention et controles sous `trips`. Creer le module `hse` dans la matrice role x module (D-012) et les droits par utilisateur (D-036), basculer les politiques et fonctions HSE (`enregistrer_plan_prevention`, `ajouter_action_corrective`, `enregistrer_controle_depart`, fonctions d'incident) sur `has_module_write('hse')`, avec reprise des droits actuels (un role qui ecrit aujourd'hui en HSE garde ce droit). |
| Fichiers | `src/contexts/AuthContext.tsx`, `src/routes/catalogue.ts`, ecrans `src/components/Hse/`, `src/components/Incidents/` |
| SQL | `role_permissions` (insertion idempotente du module `hse`), `CREATE OR REPLACE` des fonctions HSE (derniere definition a relever, `20261121150000_decisions_hse.sql` notamment), politiques des tables HSE |
| Migration | `20261212090000_t4_module_hse.sql` |
| Ecrans, routes | `/rh-hse/controles-depart`, `/rh-hse/incidents`, `/rh-hse/prevention` |
| Droits | `hse` lecture et ecriture |
| Acceptation | Given un compte `trips` ecriture sans `hse`, When il enregistre un plan de prevention, Then refus ; tests 37 et 51 verts apres adaptation |
| Tests | pgTAP `112_t4_module_hse.test.sql` |
| Dependances | T4-02 ; KD-08 |
| Estimation, risque | M ; RLS : revue independante ; risque de perte de droit pour un compte reel (reprise explicite et verifiee) |
| Retour arriere | Migration inverse reappliquant les definitions et politiques precedentes ; la ligne `hse` de `role_permissions` reste sans effet |

### T4-04. Hierarchie francaise et redirections (R-2)

| Champ | Contenu |
|---|---|
| Description | `routeDetail`, `routeListe`, `routeModifier`, `routeNouveau`, `routeAction` gardent leur signature et produisent les adresses du doc 20 a partir de la table ; les anciennes adresses (`#/vehicles/<id>`, alias D-139) deviennent des redirections par remplacement (table `ANCIENNES_VUES` de `menu.ts` etendue). Les 125 fichiers appelants ne changent pas. Mise a jour des 88 adresses E2E. |
| Fichiers | `src/components/ui/routeur.ts`, `src/components/Layout/menu.ts`, `e2e/*.spec.ts` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Toutes ; alias `/operations/rotations/:id` vers `/operations/voyages/:id`, `/flotte/camions` vers `/flotte/engins?categorie=camion` |
| Droits | Sans objet |
| Acceptation | Chaque ancienne adresse des E2E redirige vers la nouvelle sans page blanche |
| Tests | E2E de redirection (une par module) |
| Dependances | T4-01 |
| Estimation, risque | S (2 j, doc 20) ; liens favoris des utilisateurs couverts par les redirections |
| Retour arriere | Revert |

### T4-05. Garde de sortie et confirmation commune (R-3, R-21, U3)

| Champ | Contenu |
|---|---|
| Description | `useGardeSortie(modifie)` dans le routeur (fragment puis historique, doc 20 section 2.4), branche dans `PageFormulaire` et `PageAction` ; boite de confirmation du design system ; retrait des `window.confirm` (constat du 2026-11-23 : 15 fichiers, dont `ui/PageFormulaire.tsx`, `Offline/OfflineIndicator.tsx`, `Hse/HsePreventionView.tsx`, `Maintenance/ActionOrdre.tsx`, `Trips/KilometrageView.tsx`) ; brouillon local des formulaires longs reporte en T6-03 (IndexedDB). |
| Fichiers | `src/components/ui/PageFormulaire.tsx` (l. 68 a 76), `src/components/ui/PageAction.tsx`, les 15 fichiers listes par `grep -rln "window.confirm" src` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Toutes |
| Droits | Sans objet |
| Acceptation | `grep -rn "window.confirm\|window.alert" src` vide ; navigation par le menu depuis un formulaire modifie : confirmation |
| Tests | E2E `e2e/pages-standard.spec.ts` (menu, retour, bouton du navigateur) |
| Dependances | T4-01, T4-14 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T4-06. Fil d'Ariane, titre, menu et recherche lus dans la table ; mode historique (R-4, KD-11)

| Champ | Contenu |
|---|---|
| Description | Une seule source pour le fil d'Ariane, le titre du navigateur, le menu et la recherche de pages ; passage aux adresses sans `#` ; redirection des adresses `#/...` au chargement ; prefixes reserves (`/auth`, `/rest`, `/storage`, `/functions`, `/realtime`, `/pg`, `/graphql`, `/assets`, `/aide`) interdits aux routes d'interface (test). |
| Fichiers | `src/routes/catalogue.ts`, `src/components/Layout/Sidebar.tsx`, `src/components/Layout/TopBar.tsx`, `src/components/Search/` , `public/sw.js` (navigation hors ligne inchangee) |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Toutes |
| Droits | Sans objet |
| Acceptation | Rechargement d'une adresse profonde sans `#` : page affichee ; aucun changement de `sigtb.caddy` |
| Tests | vitest (prefixes reserves) ; E2E rechargement |
| Dependances | T4-04 ; KD-11 |
| Estimation, risque | S ; faible |
| Retour arriere | Rester en mode fragment (option de la table) |

### T4-07. Navigation en dix sections sous cinq piliers (KD-10, TD-11)

| Champ | Contenu |
|---|---|
| Description | Reorganiser le menu selon le doc 19 (dix sections rangees sous les cinq piliers du doc 08) ; Sites, Shifts, Infrastructures en Administration ; entrees hors menu conservees avec bandeau. |
| Fichiers | `src/components/Layout/menu.ts`, `src/components/Layout/Sidebar.tsx` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Menu |
| Droits | Le menu n'affiche que les entrees autorisees (table des routes) |
| Acceptation | Libelles et ordre conformes au doc 19 ; aucun module accessible avant ne disparait sans redirection |
| Tests | E2E menu par role (3 roles) |
| Dependances | T4-06 ; KD-10 |
| Estimation, risque | S ; changement d'habitudes (note aux utilisateurs) |
| Retour arriere | Revert |

### T4-08. Espace "Mon travail" par profil (doc 16)

| Champ | Contenu |
|---|---|
| Description | `/mon-travail` regroupe pour le profil : file de validations (T3-06), postes et fiches en cours, saisies hors ligne (T6), alertes affectees ; `?espace=` si plusieurs roles. Remplace l'onglet `MonPosteView` et la page d'accueil `dashboard`. |
| Fichiers | `src/components/Contrats/MonPosteView.tsx` (deplacement), A CREER `src/components/MonTravail/MonTravailView.tsx` |
| SQL | Lecture `mes_validations`, `dossier_pour_moi`, `v_file_controle` |
| Migration | Aucune |
| Ecrans, routes | `/`, `/mon-travail` |
| Droits | Connecte |
| Acceptation | Contenu par profil conforme au doc 16 pour DG, chef d'exploitation, dispatcher, agent de saisie, comptable |
| Tests | E2E par profil |
| Dependances | T3-06, T4-07 |
| Estimation, risque | M ; faible |
| Retour arriere | Redirection de `/` vers `/tableau-de-bord` |

### T4-09. Dispatch : fenetres converties en pages (R-5 partie 1)

| Champ | Contenu |
|---|---|
| Description | `Dispatch/FenetreDecision.tsx`, `FenetreSuspension.tsx`, `FenetresShift.tsx`, `PanneauShift.tsx` (mode `FenetreEnPage`) deviennent des `PageAction` ; recommandation affichee, decision humaine (CDC 11.5) ; decoupage de `DispatchView.tsx` (41 Ko, 111,97 kB minifie) en un fichier par onglet (R-20). |
| Fichiers | Les quatre fichiers cites, `src/components/Dispatch/DispatchView.tsx`, `src/components/ui/Fenetre.tsx` (usage `FenetreEnPage` retire) |
| SQL | `decider_affectation`, `affecter_voyage`, `changer_etat_poste` (inchanges) |
| Migration | Aucune |
| Ecrans, routes | `/operations/dispatch/affecter?voyage=`, `/operations/dispatch/suspendre?voyage=`, `/operations/dispatch/shift/:instance` |
| Droits | `trips` ecriture |
| Acceptation | Aucune `<Fenetre` dans `Dispatch/` ; morceau `DispatchView` reduit (mesure jointe) |
| Tests | E2E `e2e/dispatch.spec.ts`, `e2e/dispatch-voyages.spec.ts`, `e2e/dispatch-control-center.spec.ts` |
| Dependances | T4-05, T2-20 |
| Estimation, risque | L ; ecran dense, a valider avec le dispatcher |
| Retour arriere | Revert |

### T4-10. Voyage, comites, documents d'engin en pages (R-5 partie 2)

| Champ | Contenu |
|---|---|
| Description | `Trips/NouveauVoyage.tsx`, `Contrats/ComitesView.tsx`, `Documents/VehicleDocumentModal.tsx` deviennent des pages (formulaires en ligne de listes U2 inclus : habilitations, fermetures, distances, points de controle). |
| Fichiers | Les trois fichiers cites ; `Drivers/HabilitationsView.tsx`, `Sites/InfrastructuresView.tsx`, `Trips/KilometrageView.tsx`, `Hse/ControlesDepartView.tsx` |
| SQL | Fonctions creees en T2 |
| Migration | Aucune |
| Ecrans, routes | `/operations/voyages/nouveau`, `/finance/comites/nouveau`, `/flotte/documents/nouveau`, `/flotte/habilitations/nouveau`, `/operations/kilometrage/:voyage/valider` |
| Droits | Ceux des modules |
| Acceptation | `grep -rln "<Fenetre" src/components` ne renvoie plus que les ecrans hors menu non repris (paie, `/plus-tard/*`) |
| Tests | E2E des modules concernes |
| Dependances | T4-05 ; T2-03, T2-04, T2-07 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T4-11. Administration : pages utilisateurs et decoupage d'`AdminSettingsView` (R-5 partie 3)

| Champ | Contenu |
|---|---|
| Description | `Settings/UserModal.tsx` devient une page ; `Settings/AdminSettingsView.tsx` (19 580 octets mesures, 91,79 kB minifie) est decoupe en pages `/admin/*` (doc 20 section 3.10). |
| Fichiers | `src/components/Settings/UserModal.tsx`, `src/components/Settings/AdminSettingsView.tsx` |
| SQL | Fonctions de compte existantes ; `definir_droit_module` |
| Migration | Aucune |
| Ecrans, routes | `/admin/utilisateurs/*`, `/admin/organisations`, `/admin/affectations`, `/admin/delegations/*`, `/admin/referentiels`, `/admin/reglages`, `/admin/journal-connexions` |
| Droits | admin ; `settings` |
| Acceptation | Une route par onglet ; aucune fenetre metier |
| Tests | E2E `e2e/organisation.spec.ts`, `e2e/droits-utilisateurs.spec.ts` |
| Dependances | T4-05 ; T2-13 |
| Estimation, risque | L ; securite des droits (aucune regle serveur modifiee) |
| Retour arriere | Revert |

### T4-12. Renommage des constantes de vue et nettoyage d'`App.tsx` (R-6)

| Champ | Contenu |
|---|---|
| Description | Renommer les 35 constantes `export const VUE_*` module par module, retirer le code de routage residuel d'`App.tsx`. |
| Fichiers | `src/App.tsx`, fichiers declarant `VUE_*` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Aucun changement visible |
| Droits | Sans objet |
| Acceptation | `tsc` 0 erreur ; avertissements lint en baisse |
| Tests | Suite complete |
| Dependances | T4-09, T4-10, T4-11 |
| Estimation, risque | S ; nul |
| Retour arriere | Revert |

### T4-13. Tokens de couleur et contrastes (DS-1, KD-12)

| Champ | Contenu |
|---|---|
| Description | Variables CSS et configuration Tailwind selon le doc 18 sections 2 et 8 ; suppression de `src/styles/theme.ts` ; corrections de contraste (bouton principal, mentions) ; orange reserve aux actions, ambre pour attention. |
| Fichiers | `src/index.css`, `tailwind.config.js`, `src/styles/theme.ts`, lecteurs de `theme.ts` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Toutes |
| Droits | Sans objet |
| Acceptation | Contraste AA verifie a la main sur les couples du doc 18 (aucun outil ajoute, DS3) ; aucune couleur en dur dans les composants touches |
| Tests | E2E captures de reference sur 3 pages |
| Dependances | Aucune dans T4 ; KD-12 |
| Estimation, risque | M ; visuel |
| Retour arriere | Revert |

### T4-14. Composants de base (DS-2)

| Champ | Contenu |
|---|---|
| Description | `Bouton`, `Champ`, `Badge` et registre `statuts.ts` (A CREER), `Confirmation`, `Bandeau`, `Erreur` (traduction des codes serveur, doc 18 section 6.3). |
| Fichiers | `src/components/ui/` (A CREER les composants cites) |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Toutes |
| Droits | Sans objet |
| Acceptation | Chaque statut de `trips.etat`, de fiche et de facture a une entree unique dans `statuts.ts` |
| Tests | vitest du registre |
| Dependances | T4-13 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T4-15. Niveaux de verite et mentions d'indicateur (DS-3, regle 5)

| Champ | Contenu |
|---|---|
| Description | `Verite` (mesure, declaree, estimee, simulee : doc 05 section 0, doc 18 section 2.5), `MentionIndicateur` (periode, source, fiabilite, heure), `TuileKpi`, graphiques SVG sur tokens. Toute donnee simulee porte `SIMULATED` (regle 1). |
| Fichiers | `src/components/ui/` ; tuiles du tableau de bord et du centre de pilotage |
| SQL | Lecture de `tracabilite_indicateur` (`20261128140000_lot8_command_center_tracabilite.sql`) |
| Migration | Aucune |
| Ecrans, routes | `/tableau-de-bord`, `/pilotage/*` |
| Droits | Sans objet |
| Acceptation | Aucune tuile sans mention ; simulation toujours etiquetee |
| Tests | vitest ; E2E `e2e/centre-pilotage.spec.ts` |
| Dependances | T4-14 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T4-16. Pages de nouvelle generation (DS-4, U4)

| Champ | Contenu |
|---|---|
| Description | `PageDetail` avec en-tete de synthese (doc 18, doc 24), `PageControle` (comparaison cote a cote, bloc ecarts), `AssistantImport` (fichier, controle, apercu, confirmation ; premier usage : releve CBG et referentiels), `Chronologie`. |
| Fichiers | `src/components/ui/PageDetail.tsx`, A CREER `PageControle.tsx`, `AssistantImport.tsx`, `Chronologie.tsx` ; `src/components/Fiches/PeseeRelevesCbg.tsx` (premier utilisateur de l'assistant) |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | `/operations/pesee/releves/import`, `/.../:id/controler` |
| Droits | Sans objet |
| Acceptation | Import du releve CBG en quatre etapes avec empreinte SHA-256 affichee |
| Tests | vitest ; E2E `e2e/tickets-cbg.spec.ts` |
| Dependances | T4-14, T4-01 |
| Estimation, risque | L ; faible |
| Retour arriere | Revert |

### T4-17. Migration des ecrans J1 puis J2 sur le design system (DS-5)

| Champ | Contenu |
|---|---|
| Description | Ecrans de la chaine J1 (planification, postes, dispatch, voyages, fiches, pesee, rapprochements, factures, recouvrement), puis J2 (pointages, immobilisations, factures Neemba, carburant, pneus, stocks, achats), sans big bang, ecran par ecran. |
| Fichiers | Dossiers `Planning/`, `Postes/`, `Dispatch/`, `Trips/`, `Operations/`, `Fiches/`, `Facturation/`, `Contrats/`, puis `Maintenance/`, `Fuel/`, `Pneus/`, `Stock/`, `Purchases/` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Chaine J1 puis J2 |
| Droits | Sans objet |
| Acceptation | Aucune couleur en dur ni composant ad hoc dans les ecrans migres (grep) ; E2E verts |
| Tests | E2E existants ; largeurs 375, 768, 1280 sur J1 |
| Dependances | T4-16 |
| Estimation, risque | L ; volume |
| Retour arriere | Revert par ecran |

### T4-18. Cycle de fiche unique lu du serveur (L3, R-11)

| Champ | Contenu |
|---|---|
| Description | `Fiches/cycleFiche.ts` ("miroir de transition_fiche_autorisee") et `Fiches/socle/socle.ts` ("miroir de fiche_etat_visible", l. 12 et 23) dupliquent les regles serveur. Lire les etats et transitions de `v_fiches_etats_visibles` et `transition_fiche_autorisee` ; afficher les cinq etats visibles (D-138) partout. |
| Fichiers | `src/components/Fiches/cycleFiche.ts`, `src/components/Fiches/socle/socle.ts`, `src/components/Fiches/PagesFiche.tsx` |
| SQL | Lecture `v_fiches_etats_visibles` ; `transition_fiche_autorisee` |
| Migration | Aucune |
| Ecrans, routes | `/operations/fiches/:id/:action` |
| Droits | Sans objet |
| Acceptation | Plus aucune table d'etats en dur cote client ; boutons d'action derives du serveur |
| Tests | vitest adaptes ; E2E `e2e/fiches.spec.ts` |
| Dependances | T4-14 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T4-19. Ecran carte unique (D2)

| Champ | Contenu |
|---|---|
| Description | Six ecrans carte (suivi GPS, intelligence flotte, historique des trajets, georeperage, carte du tableau de bord, capteurs) fusionnes en un ecran a onglets (direct, historique, zones) sur `src/components/Carte/CarteCommune.tsx` ; fraicheur visible, position ancienne jamais affichee comme en direct. Les entrees `/plus-tard/*` redirigent vers les onglets. |
| Fichiers | `src/components/Carte/`, `src/components/Tracking/GPSTrackingView.tsx`, `src/components/Geofencing/GeofencingView.tsx`, `src/components/Dashboard/CarteFlotte.tsx`, `src/components/Layout/menu.ts` |
| SQL | Lecture `v_dernieres_positions`, `trajets_camion` (fonction), `v_zones_site`, `v_etats_flotte` |
| Migration | Aucune |
| Ecrans, routes | A CREER `/flotte/carte?onglet=direct|historique|zones` (route a ajouter au doc 20 par la coordination) |
| Droits | `gps_tracking` ; positions limitees aux roles D-156 |
| Acceptation | Une seule entree cartographique au menu ; tuiles par `urlTuiles` |
| Tests | vitest `carte.test.ts` ; E2E carte |
| Dependances | T2-18, T4-01 |
| Estimation, risque | L ; sans donnees GPS reelles tant que les tablettes ne sont pas en service (D-190) |
| Retour arriere | Revert ; anciennes routes restaurees |

### T4-20. Decoupage des autres gros fichiers (R-20)

| Champ | Contenu |
|---|---|
| Description | `Pneus/EspacesPneus.tsx` (40 116 octets) : un fichier par espace ; tout fichier actif de plus de 40 Ko constate au moment du ticket. |
| Fichiers | `src/components/Pneus/EspacesPneus.tsx` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | `/flotte/pneus?espace=` |
| Droits | Sans objet |
| Acceptation | Aucun fichier actif de plus de 40 Ko dans `src/components` |
| Tests | E2E `e2e/pneus.spec.ts` |
| Dependances | T4-14 |
| Estimation, risque | S ; nul |
| Retour arriere | Revert |

### T4-21. Recette des routes

| Champ | Contenu |
|---|---|
| Description | Pour chaque route du doc 20 section 3 : acces direct, actualisation, retour, droit refuse, objet introuvable ; generation des cas a partir de la table des routes. |
| Fichiers | A CREER `e2e/routes.spec.ts` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Toutes |
| Droits | 3 profils de test |
| Acceptation | Couverture de 100 % des routes declarees |
| Tests | Le fichier lui-meme |
| Dependances | T4-06 a T4-12 |
| Estimation, risque | M ; nul |
| Retour arriere | Sans objet |

## 5. Ordre et dependances

```mermaid
flowchart LR
  T2[Lot T2] --> R1[T4-01] --> R2[T4-02] --> H[T4-03 module hse]
  R1 --> R4[T4-04] --> R6[T4-06] --> N[T4-07 menu] --> MT[T4-08 mon travail]
  DS1[T4-13 tokens] --> DS2[T4-14 composants] --> DS3[T4-15 verite]
  DS2 --> GS[T4-05 garde de sortie]
  R1 --> GS
  GS --> P1[T4-09 dispatch]
  GS --> P2[T4-10 pages]
  GS --> P3[T4-11 admin]
  P1 --> R6b[T4-12 nettoyage]
  P2 --> R6b
  P3 --> R6b
  DS2 --> DS4[T4-16 pages nouvelle generation] --> DS5[T4-17 migration J1 J2]
  DS2 --> F[T4-18 cycle de fiche]
  DS2 --> G[T4-20 gros fichiers]
  R1 --> C[T4-19 carte unique]
  R6b --> REC[T4-21 recette routes]
```

Les etapes DS-1 et DS-2 peuvent commencer pendant T2 (aucune dependance serveur).

## 6. Synthese

| Tickets | Estimation | Migrations proposees | pgTAP |
|---|---|---|---|
| 21 (S x 5, M x 11, L x 5) | 68 a 115 jours | `20261212090000_t4_module_hse.sql` | 112 (113 reserve) |

Pour memoire, le doc 20 estime le routage seul (R-1 a R-6) a 13 a 15 jours ; l'ecart avec ce total vient du design system, de la carte unique, du module HSE et de la recette des routes.

## 7. Definition de termine du lot

1. Toute route du doc 20 est declaree dans `src/routes/catalogue.ts` avec son droit ; aucune requete n'est lancee sans droit de lecture.
2. Aucune fenetre metier ni `window.confirm` dans les ecrans du menu.
3. Adresses sans `#` si KD-11 est accepte ; anciennes adresses redirigees.
4. Tokens et composants du design system utilises par tous les ecrans J1 ; niveaux de verite et mentions d'indicateur visibles.
5. Module `hse` en place, droits repris sans perte (test 112), revue independante faite.
6. Recette des routes (T4-21) verte.
