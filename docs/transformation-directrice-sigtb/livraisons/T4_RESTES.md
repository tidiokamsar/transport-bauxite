# Lot T4, restes : formulaires en pages, decoupages, niveaux de verite, couleurs (branche `transfo/t4-restes`)

Redige le 2026-11-23 (`date -u`), depuis `origin/main` = `3e733e3` (merge de `origin/main` refait avant la PR : deja a jour). Front seulement : aucune migration, aucune fonction serveur modifiee, aucun appel serveur change. Fusion et deploiement : non faits.
Fichiers partages (EXECUTION_STATE, EXECUTION_LOG, DECISIONS, `docs/SIGTB_2.0_DECISIONS.md`, CLAUDE.md) non modifies : la decision proposee D-203 (section 5) est a y reporter a la fusion.

Note de session : entre 20:01 et 20:05 UTC, une session sœur a ecrit dans la meme copie (commit `69f1d5d` : nouveau voyage en `PageFormulaire`, `pagesAdmin.ts` et son test ; puis comite et document d'engin non commites). Le coordinateur l'a arretee ; son travail a ete relu, corrige (imports inutilises, relecture de la liste au retour d'une page de saisie) et commite ici (`f58c1b6`).

## 1. Perimetre et etat

| Point du mandat | Etat | Preuve |
|---|---|---|
| (1) Quatre formulaires en `PageFormulaire` avec garde de sortie ; desactivation de compte en page d'action motivee | TESTE | `Trips/NouveauVoyage.tsx`, `Contrats/PageComite.tsx`, `Documents/PageDocumentVehicule.tsx`, `Settings/PageCompte.tsx`, `Settings/PageStatutCompte.tsx` ; `FenetreEnPage` n'est plus utilise que par les fenetres du Dispatch ; e2e `saisie-referentiels`, `droits-utilisateurs`, `perimetre-site`, `fenetres`, `flotte` |
| (2) `AdminSettingsView` en pages `/admin/*` ; `DispatchView` en sous-pages routees | TESTE | `routes/catalogue.ts` (9 routes `admin-*`, 7 routes `dispatch-*`, champ `parent`), vitest `pagesAdmin.test.ts`, `pagesDispatch.test.ts`, `routeur.test.ts`, `catalogue.test.ts` ; e2e `catalogue-fiches`, `dispatch*` |
| (3) Badges de niveau de verite sur les chiffres J1 et J2 | TESTE en partie | `ui/Verite.tsx` (`TonnageVerite`), `ui/niveauxVerite.ts` (`veriteTonnage`), vitest `veriteTonnage.test.ts` ; ecrans : voir 2.3 |
| (4) Couleurs codees en dur retirees des ecrans J1 | DEVELOPPE | 345 classes remplacees par les roles (2.4) ; aucune regle de lint encore |

Aucun etat « Deploye », « Utilisable » ni « Valide ».

## 2. Changements

### 2.1 Formulaires en pages (T4-05 suite)

- Compte utilisateur : `/admin/utilisateurs/nouveau`, `/admin/utilisateurs/:id/modifier` (`PageCompte`, remplace `UserModal`, supprime). Memes ecritures : `admin-utilisateurs` (creation, mot de passe), `modifier_profil_utilisateur`, `changer_role_compte`, `definir_site_compte`, `definir_droit_module`, chacune avec son motif. La validation (site ou compte global motive, motif des droits et du profil, mot de passe de 12 caracteres) bloque l'envoi et s'affiche dans la page.
- Desactivation et reactivation : `/admin/utilisateurs/:id/desactiver` et `/reactiver` (`PageAction`, motif obligatoire, `desactiver_compte` / `reactiver_compte`), refusees d'avance sur son propre compte et sur un statut deja atteint ; le refus du serveur (dernier administrateur actif) s'affiche dans la page.
- Comite de contrat : `PageComite` (`definir_comite`) ; le motif d'un comite deja tenu ou annule est saisi dans la page (plus de `window.prompt`).
- Document d'engin : `PageDocumentVehicule` (`definir_document_vehicule`, motif obligatoire en modification) ; `VehicleDocumentModal` supprime.
- Nouveau voyage : `PageFormulaire` (`creer_voyage`).
- Les listes (comites, documents) sont relues au retour d'une page de saisie (le composant reste monte d'une page a l'autre).

### 2.2 Decoupages (T4-09, T4-11, R-20)

- Administration : `/admin/utilisateurs`, `/admin/organisations`, `/admin/affectations`, `/admin/delegations`, `/admin/journal-connexions`, `/admin/referentiels`, `/admin/catalogue-fiches`, `/admin/pneus`, `/admin/reglages`. Navigation par liens (`aria-current`), entree « Parametres » du menu mise en evidence (champ `parent` de la table). `/admin/parametres`, `?onglet=...`, `/admin/parametres/:id/modifier` et `#/catalogue-fiches` redirigent vers la page equivalente. Les alias `/admin/*` de la tranche precedente deviennent des routes.
- Dispatch : `/operations/dispatch` (affectations), `/recommandations`, `/ressources`, `/simulation` (et `/simulation/nouveau`, `/simulation/:id`), `/voyages`, `/supervision`, `/shift` (et `/shift/:action`), `/journal`. Toutes rendent le meme composant a la meme place : date, site, shift et donnees chargees sont conserves d'une sous-page a l'autre, comme avec les onglets. `?onglet=` redirige. Journal et impression des FR extraits (`JournalDispatch.tsx`, `ImpressionFichesPoste.tsx`) ; `DispatchView.tsx` passe de 41 a 37 Ko. Les fenetres de decision, suspension et shift restent en `FenetreEnPage` (reste 1).

### 2.3 Niveaux de verite (doc 18 section 2.5, KD-21)

| Ecran | Chiffre | Niveau |
|---|---|---|
| Tableau de bord | Tuile tonnes du jour ; derniers voyages ; tonnage provisoire / retenu ; etat de la flotte | provisoire ; retenu / provisoire / sans poids ; provisoire « Non definitif », valide « Base facturable » ; calcule « Disponibilite calculee » |
| Voyages (liste) | Tonnage par voyage ; total des livres | retenu / provisoire / sans poids ; **retenu et provisoire separes** (l'ancien total les additionnait) |
| Fiche voyage | Tonnage provisoire, tonnage retenu | provisoire ; retenu ou exclu ; sans poids (jamais 0). Seuls les badges de tonnage ont ete touches |
| Pesee CBG | Legende des sources | officiel (releve CBG), saisi (releve KOGON), valide (retenu) |
| Rapprochement | Facturable ; fige a la cloture | valide « Retenu » ; officiel « Fige » ou absent « Non cloture » |
| Facture CBG | TTC | officiel a l'emission, calcule avant |
| Controle Neemba | Attendu ; ecart par ligne | calcule « pointages x tarif » ou absent « Non controle » / « Non controlable » |
| Cout par engin | Total reel, ratios | calcule ; absent « Non publie » |
| Cycles ; historique des trajets | Km a vide ; distance GPS | **estime, non facturable** |

### 2.4 Couleurs (DS-5, suite de D-202)

Classes brutes remplacees par les roles (`text-texte*`, `border-bordure*`, `bg-surface*`, `*-doux`, `*-texte`, `*-point`) sur : Dispatch (`DispatchView` et 6 panneaux), pesee (`TicketsCbgView`, `PeseeReleves`, `PeseeRapprochement`, `PeseeAnomalies`, `PeseeFichesKogon`), rapprochement et facture, postes, planification, kilometrage, tonnage provisoire / retenu, tuiles et legende de flotte du tableau de bord, Administration. `TripsView` et `DetailVoyage` non recolores (travail parallele T3).

## 3. Controles

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur |
| `bash scripts/ci-qualite.sh` | 0 erreur lint, 14 avertissements (baseline abaissee de 15 a 14), 0 ecriture directe, migrations conformes |
| `npx vitest run` | 514 tests : 512 reussis, 2 a faire, 0 echec (delai du test qui lit tout `src/` porte a 30 s : 6 a 8 s mesures sur disque lent) |
| Playwright complet (API simulee, `E2E_PORT=5293`) | 185 tests : 179 reussis au premier passage (21,4 min) ; les 6 echecs (onglets de l'Administration devenus des liens, formulaire du nouveau voyage) corriges dans les specs puis rejoues : `voyages`, `organisation`, `perimetre-site`, `corrections-ecrans` 17/17 |

Le port par defaut 5174 est partage avec les autres copies (`reuseExistingServer`) : un premier passage a vise le serveur d'une autre copie, puis s'est arrete (connexion refusee) ; il a ete abandonne et relance sur un port propre.

## 4. Restes

1. Fenetres du Dispatch (decision, suspension, actions de shift) en `PageFormulaire`/`PageAction`, puis retrait de `FenetreEnPage`.
2. Affectations du Dispatch encore dans `DispatchView` (37 Ko) : extraire le panneau des affectations.
3. Niveaux de verite : kilometrage (mesure / valide), carburant (J2), immobilisations et pointages Neemba ; fusion `MentionTonnage` + `Provenance` en `MentionIndicateur`.
4. Couleurs : `TripsView`, `DetailVoyage` et ecrans J2 ; regle de lint interdisant les teintes brutes hors `ui/`.
5. Garde d'ecriture par route (`nouveau`, `modifier`, actions) restee a faire (T4-03).

## 5. Decision proposee D-203 (a reporter dans les registres a la fusion)

**D-203 (proposee). Pages routees pour l'Administration et le Dispatch ; tonnage toujours qualifie.** Chaque ancien onglet de « Parametres » et du Dispatch a une adresse propre declaree dans `src/routes/catalogue.ts` (champ `parent` pour le menu) ; les anciennes adresses (`?onglet=`, `/admin/parametres/...`) restent lues et redirigees. Toute saisie ou action d'Administration se fait en page (`PageFormulaire`, `PageAction` avec motif), jamais en fenetre. Un tonnage affiche porte son niveau (retenu, provisoire, exclu, sans poids) ; retenu et provisoire ne sont jamais additionnes ; une valeur estimee est toujours marquee « non facturable ». Retour arriere : revert de la PR (aucune donnee ni migration touchee).
