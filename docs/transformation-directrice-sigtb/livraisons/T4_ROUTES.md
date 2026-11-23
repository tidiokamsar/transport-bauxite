# Lot T4, premiere tranche : routes et pages (branche `transfo/t4-routes`)

Redige le 2026-11-23 (`date -u`), depuis `origin/main` = `ac32ad4`. Front seulement : aucune migration, aucune fonction serveur modifiee. Fusion et deploiement : non faits.
Fichiers partages (EXECUTION_STATE, EXECUTION_LOG, DECISIONS, `docs/SIGTB_2.0_DECISIONS.md`, CLAUDE.md) non modifies : la decision proposee D-201 (section 5) est a y reporter a la fusion. Fichiers de style (tokens, `tailwind.config`, `index.css`, composants visuels) non touches (charte graphique menee en parallele).

## 1. Perimetre et etat

| Point du mandat | Tickets du plan | Etat | Preuve |
|---|---|---|---|
| (1) Table declarative des routes par pilier, droit par route, chargement differe, titre, fil d'Ariane | T4-01, T4-02, T4-06 (partie) | TESTE | `src/routes/catalogue.ts`, `src/routes/RouteurApp.tsx`, vitest `catalogue.test.ts`, `routeur.test.ts`, e2e `routes.spec.ts` |
| (2) Adresses sans `#`, redirection de toutes les anciennes adresses `#/...` | T4-04, T4-06 | TESTE | `src/components/ui/routeur.ts`, vitest (liens SQL), e2e `routes.spec.ts` et 24 specs adaptees |
| (3) Garde unique des changements non enregistres | T4-05 | TESTE | `useGardeSortie` (routeur), `PageFormulaire`, `PageAction`, e2e `pages-standard.spec.ts` (Annuler, fil d'Ariane, precedent et suivant du navigateur) |
| (4) Operations en fenetre converties en pages ; `window.confirm`/`alert` remplaces | T4-05, T4-09 a T4-11 (partie) | TESTE en partie | voir 2.4 ; `grep -rn "window.confirm\|window.alert\|alert(" src` vide hors commentaires |
| (5) Espace « Mon travail » | T4-08 | TESTE | `src/components/MonTravail/MonTravailView.tsx`, e2e `routes.spec.ts` |
| (6) Menu en dix sections, Sites/Shifts/Infrastructures en Administration | T4-07 | TESTE | `menu.ts` construit depuis la table, vitest et e2e `routes.spec.ts` |

Aucun etat « Deploye », « Utilisable » ni « Valide ».

## 2. Changements

### 2.1 Table des routes et aiguillage

- `src/routes/catalogue.ts` (sans React, teste) : 75 routes avec chemin francais (doc 20 section 3), pilier, libelle, droit de lecture (`connecte` ou liste de modules lus par `has_module_view`), mention hors menu ; dix piliers (doc 19) ; alias (`/flotte/camions`, `/operations/rotations/:id`, `/admin/utilisateurs`, `/admin/reglages`...) ; anciennes vues D-139 ; prefixes reserves au serveur (`/auth`, `/rest`, `/storage`, `/functions`, `/realtime`, `/pg`, `/graphql`, `/assets`, `/aide`).
- Droits repris a l'identique de l'ancienne table `modulePermissionMap` d'`AuthContext` (qui lit desormais la table) ; seul changement : `dashboard` (tableau de bord) est ouvert a tout compte connecte, comme le rendait deja l'ancien `switch` (cas par defaut) et le menu.
- `src/routes/RouteurApp.tsx` remplace le `switch` d'`App.tsx` : ecran inconnu -> page « Introuvable ou hors de votre perimetre » ; droit absent -> page « Acces non autorise » (ecran, pilier, droit requis, qui contacter) **sans monter l'ecran, donc sans requete de donnees** (verifie par l'E2E) ; sinon rendu `lazy`. Titre du navigateur lu dans la table. La RLS reste la protection reelle.
- Fil d'Ariane : Accueil > pilier > module > reference > page (pilier lu dans la table).

### 2.2 Adresses sans `#` (KD-11)

- Le routeur garde son API (`routeDetail(vue, id)`, `naviguer`, `useRoute` : 125 fichiers appelants inchanges) et produit `/flotte/engins/v1` au lieu de `#/vehicles/v1`. `history.pushState`/`replaceState` ; `popstate` pour precedent et suivant.
- Anciennes adresses : `lireRoute` lit encore `#/<vue>/...` ; a l'ouverture (favori, courriel), sur `hashchange` (code qui ecrit `window.location.hash`), dans `naviguer` et dans les liens `<a href="#/...">` (interception globale des clics internes) l'adresse est remplacee par la forme sans `#`. Vues retirees D-139 redirigees.
- Liens produits par le serveur : `grep "#/" supabase/migrations` releve `#/alerts`, `#/fiches`, `#/invoices`, `#/kilometrage`, `#/reconciliation`, `#/reports`, `#/tickets-cbg`, `#/trips`, `#/vehicles` (mes_validations D-196, courriel du centre de controle D-160). Aucune migration modifiee : `lienAction` et `adresseCanonique` lisent les deux formes ; test vitest qui convertit chacune de ces vues.
- Serveur web : aucun changement (`deploy/vps/sigtb.caddy` sert deja `try_files {path} /index.html`) ; service worker inchange (copie de `/` pour toute navigation hors ligne).

### 2.3 Garde de sortie et confirmation commune

- `useGardeSortie(modifie)` (routeur) : confirmation sur toute navigation interne (`naviguer`, liens, menu, fil d'Ariane), sur precedent/suivant du navigateur (adresse remise puis confirmation) et `beforeunload`. `forcer` apres un enregistrement reussi. Branchee dans `PageFormulaire` (remplace le `beforeunload` local et le `window.confirm` du bouton Annuler) et `PageAction` (motif saisi).
- `ui/confirmation.ts` + `ui/DemandeConfirmation.tsx` (hote unique monte par `App`) : `demanderConfirmation`, `informer`. Remplacent les `window.confirm` de `SecuriteCompte` (2), `HabilitationsView`, `ControlesDepartView`, `HsePreventionView`, `MoyensGenerauxView`, `OfflineIndicator`, et les `alert` de `lib/exports.ts`. Les `window.prompt` (motifs) ne sont pas dans ce perimetre.

### 2.4 Operations en pages

| Operation | Adresse | Etat |
|---|---|---|
| Creation de voyage (`NouveauVoyage`) | `/operations/voyages/nouveau` | Page dediee |
| Comite de contrat (creation, modification) | `/finance/comites/nouveau`, `/finance/comites/:id/modifier` | Page dediee |
| Document d'engin (creation, modification) | `/flotte/documents/nouveau`, `/flotte/documents/:id/modifier` | Page dediee |
| Compte utilisateur (creation, modification) | `/admin/parametres/nouveau`, `/admin/parametres/:id/modifier` (onglet Utilisateurs) | Page dediee |
| Dispatch : decision, suspension, plan de shift | `/operations/dispatch/:voyage/:decision`, `.../suspendre`, `/operations/dispatch/shift/...` | Deja en pages (D-088 suite), adresse sans `#` |

Ces pages reutilisent le formulaire existant en mode page (`FenetreEnPage` : article, titre, Retour, ni superposition ni piege du focus) ; le formulaire n'est pas encore reecrit en `PageFormulaire` (pas de garde de sortie sur ces quatre formulaires).

### 2.5 Mon travail et menu

- `/` ouvre `/mon-travail` : file serveur `mes_validations` (8 plus anciens, lien de la page d'action), alertes et echeances actives (`alerts`, calculees par `actualiser_alertes`, si le droit du centre des decisions est present), actions rapides de creation selon le droit d'ecriture, et le poste du charge de contrats (ancien onglet « Mon poste », droit `contracts`). Chaque bloc porte source et heure. `#/mon-poste` redirige ici.
- Menu construit depuis la table : Accueil, Pilotage, Operations, Flotte, Maintenance, Carburant, Achats et stocks, Contrats et finance, RH et HSE, Administration ; sections ouvertes a l'arrivee, repliables. Entrees GPS de la tablette (D-147) conservees en Flotte ; hors menu : paie, capteurs, jauges, environnement, fiches (adresse conservee).

## 3. Controles

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur |
| `bash scripts/ci-qualite.sh` | 0 erreur lint, 15 avertissements (baseline 15), 0 ecriture directe |
| `npx vitest run` | 505 reussis, 2 a faire, 0 echec |
| E2E Playwright complets (`playwright test`, API simulee) | 185 reussis, 0 echec (10,7 min), apres fusion de `main` (#195, charte graphique) |

E2E adaptes : adresses attendues sans `#` (regles des `toHaveURL` et `href`), clics de groupe retires (sections ouvertes), fenetres devenues pages (`fenetres`, `voyages`, `flotte`), confirmations communes (`decisions-hse`, `moyens-generaux`, `pages-standard`), page d'accueil (`tableau-de-bord`, `planification`, `suivi-recouvrement`). `base-vide` : assertion d'un texte deja retire de `main` (echec preexistant) alignee sur l'etat vide actuel. Nouveau `e2e/routes.spec.ts` : acces direct, actualisation, retour du navigateur, anciennes adresses `#/`, adresse inconnue, droit refuse sans requete, menu en dix sections.

## 4. Restes (tranche suivante)

1. Reecrire `NouveauVoyage`, `ComitesView`, `VehicleDocumentModal`, `UserModal` et les fenetres du Dispatch en `PageFormulaire`/`PageAction` (garde de sortie, retrait de `FenetreEnPage`) ; desactivation de compte (fenetre a motif court d'`AdminSettingsView`) vers `/admin/utilisateurs/:id/desactiver`.
2. Decoupage d'`AdminSettingsView` en pages `/admin/*` (les alias pointent aujourd'hui vers les onglets) et de `DispatchView` (T4-09, T4-11, R-20).
3. Hierarchie fine du doc 20 sous un module (`/operations/pesee/tickets/:id`, `/flotte/engins/fiches/:action`) : les sous-adresses suivent encore la forme D-090 apres le chemin du module.
4. Garde d'ecriture par route (`nouveau`, `modifier`, actions : « Action non disponible » avec lien vers la fiche) ; module de droit `hse` (T4-03, migration, revue independante).
5. Les chaines `#/...` encore ecrites dans le code (23 fichiers) sont converties a la source par `adresseCanonique` : les remplacer par les constructeurs d'adresse ; renommage des `VUE_*` (T4-12).
6. Recette generee de toutes les routes (T4-21) ; `/notifications` separe de Validations ; recherche de pages lue dans la table.

## 5. Decision proposee D-201 (a reporter dans les registres a la fusion)

**D-201. Routeur v2 du lot T4 : adresses francaises sans `#`, table des routes, garde de sortie unique.** Options retenues par defaut : TD-02 (routeur maison, aucune dependance), KD-10 (dix sections ; Sites, Shifts, Infrastructures en Administration), KD-11 (mode historique ; Caddy inchange). La table `src/routes/catalogue.ts` est la source unique des adresses, libelles, piliers et droits de lecture d'ecran ; `AuthContext.canAccessModule` la lit. Les anciennes adresses `#/...` restent lues indefiniment (liens deja envoyes par le serveur et favoris) ; le serveur peut continuer a produire `#/...` jusqu'a une migration ulterieure. La page d'arrivee devient « Mon travail ». La garde cote client n'est pas une securite : la RLS et les fonctions serveur restent juges. Retour arriere : revert de la PR (aucune donnee ni migration touchee).
