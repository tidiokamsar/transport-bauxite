# Ergonomie web : actions mortes, table de donnees, ecrans et mode sombre (branche `transfo/ergonomie-web`, lot D-252)

Redige le 2026-11-24 (`date -u`), branche partie de `origin/main` = `66e34d6`, rebasee sur `ca04a51`. Front seulement : **aucune migration**, aucune fonction serveur, aucune ecriture ajoutee ou modifiee. Fusion et deploiement : non faits. Etat : **developpe et teste** (aucun etat « Deploye », « Utilisable » ni « Valide »).

Mandat : partie 9 (« toutes les actions affichees doivent etre fonctionnelles », tables de donnees avancees, filtres, exports) et partie 11 (recherche avancee, filtres multicriteres, actions groupees, export). Perimetre exclu et non touche : tableaux de bord (`Dashboard`, `Pilotage`), rapports (`Reports`), `android/`, espaces telephone.

Fichiers partages (EXECUTION_STATE, DECISIONS, `docs/SIGTB_2.0_DECISIONS.md`, matrice, CLAUDE.md) non modifies : la decision proposee D-252 (section 8) est a y reporter a la fusion.

## 1. Audit des actions mortes

### Methode

Analyse statique de tout `src/` (309 fichiers `.tsx`, 514 boutons, 373 appels `.rpc` vers 298 fonctions distinctes, 256 tables ou vues lues), par l'arbre syntaxique TypeScript, contre la table des routes (`src/routes/catalogue.ts`, 110 ecrans) et les 169 migrations (`supabase/migrations`, 1 099 fonctions creees) :

| Controle | Resultat avant correction |
|---|---|
| Bouton sans `onClick`, hors envoi de formulaire, non desactive | 4 (Environnement) |
| Gestionnaire de clic vide, `alert()`, `console.*`, lien `href="#"` | 0 |
| Navigation litterale (`allerA`, `onAllerA`, `routeDetail`, `routeListe`, `naviguer({ vue })`) vers un ecran absent des routes | 0 |
| Lien `href="/..."` hors des chemins de la table des routes | 0 |
| `.rpc('f')` vers une fonction absente des migrations | 0 sur 298 fonctions distinctes |
| `.rpc('f', { ... })` dont les cles ne correspondent a aucune signature (parametres et valeurs par defaut) | 0 |
| `.from('t')` vers une table ou vue absente (ou archivee dans `archive_bolt`, D-071) | 0 sur 256 (seul `pieces` : bucket de stockage, attendu) |
| Bouton toujours desactive | 1 (Planification sans site : motif affiche par `ReferentielVide`, conforme) |
| Libelle d'action qui ne fait pas ce qu'il annonce (relecture des ecrans de raccourcis) | 3 (Actions rapides) |

Les quatre premiers controles et celui des tables et fonctions sont desormais une garde permanente : `src/components/ui/actionsMortes.test.ts` (vitest, 4 tests). Un bouton decoratif, une navigation vers un ecran inconnu ou un appel a une fonction serveur absente fait echouer `npx vitest run`.

### Liste des constats et corrections

| Ecran | Action | Constat | Correction |
|---|---|---|---|
| Environnement (non repris, `/non-repris/environnement`) | « Voir les incidents » | Bouton sans effet | Retire ; lien « Incidents » dans le bandeau (ecran reel des evenements environnementaux) |
| Environnement | « Rapport ESG mensuel / Générer PDF » | Bouton sans effet, aucune generation n'existe | Retire |
| Environnement | « Bilan carbone / Consulter » | Bouton sans effet | Retire |
| Environnement | « Gestion déchets / Gérer » | Bouton sans effet | Retire |
| Environnement | Objectifs RSE et taux (« 45/45 chauffeurs formés », 58 %, 65 %, 72 %, 100 %) | **Valeurs ecrites en dur** (regle 1 : aucune donnee inventee) | Retires ; l'ecran n'affiche que le nombre de lignes reellement presentes dans les 4 tables lues, avec source et heure |
| Actions rapides (`/actions-rapides`) | « Nouveau voyage » | Ouvrait la liste des voyages | Ouvre le formulaire de creation (`trips`, mode `nouveau`) ; propose seulement avec le droit `trips` creation |
| Actions rapides | « Planifier une maintenance » | Ouvrait la liste des ordres | Ouvre le formulaire d'ordre de travail (`maintenance`, `nouveau`) ; droit `maintenance` creation |
| Actions rapides | « Saisir un coût » | Ouvrait la liste des couts | Ouvre le formulaire de cout (`costs`, `nouveau`) ; droit `costs` creation |
| Actions rapides | Toutes | Texte blanc sur jaune 500 (contraste 1,9:1) | Cartes de la charte (texte AA) |
| Capteurs IoT (plus tard) | Carte d'un traceur | Position nulle : erreur d'execution (`toFixed` sur `null`) revelee par le typage | « Sans position » |

Aucune autre action morte trouvee : les ecrans de la chaine J1 et J2 avaient deja ete repris par les lots D-090, D-139, D-200 et D-211.

## 2. Table de donnees commune (`ui/PageListe`, 34 ecrans)

Sans changement des props existantes ; tout ecran sur `PageListe` en beneficie :

| Fonction | Detail |
|---|---|
| Colonnes affichees memorisees | Par utilisateur et par ecran (`sigtb.liste.<utilisateur>.<vue>`, `localStorage` en `try/catch` : stockage refuse = choix du module) ; « Colonnes par défaut » ; la premiere colonne (lien d'ouverture) reste visible ; une colonne disparue est ignoree |
| Densite | « Lignes confortables / compactes » (`aria-pressed`), memorisee comme les colonnes ; `TABLEAU_COMPACT` dans `ui/tableau.ts` |
| Filtres multicriteres | Panneau « Filtres multiples » : plusieurs valeurs d'un meme filtre (« l'une ou l'autre »), filtres differents cumules ; valeurs jointes par `|` dans l'adresse (lien partageable) ; cote serveur, `in.()` entre guillemets sur un filtre d'egalite de colonne (un filtre a fonction propre reste a valeur unique) ; pastilles « Type : Mine × » retirables ; les listes deroulantes existantes restent (les tests et l'usage courant ne changent pas) |
| Selection | Bouton « Sélectionner » (ou cases d'office si le module declare des actions groupees) ; selection gardee d'une page a l'autre (y compris en pagination serveur) |
| Export | « Exporter CSV » (filtre courant, toutes pages, inchange) et **« Exporter la sélection (CSV) »** (`<nom>_selection.csv`, colonnes visibles) |
| Actions groupees | Seulement celles que le module declare (`actionsGroupees`), chacune adossee a une fonction serveur : aujourd'hui « Fiches terrain » (`ListeFiches`). Aucune action groupee ajoutee sans fonction serveur groupee ou unitaire existante |

Tests : `src/components/ui/tableDonnees.test.ts` (9 tests : valeurs multiples, « ou » et « et », requete serveur `in.()`, preferences, stockage refuse, theme) ; `e2e/table-donnees.spec.ts` (2 parcours : filtres multiples et pastilles, colonnes et densite gardees apres rechargement, export de la selection ; bascule du theme gardee apres rechargement).

## 3. Ecrans passes sur les composants communs

| Lot | Volume | Detail |
|---|---|---|
| Teintes brutes -> roles de la charte | 2 241 remplacements, environ 175 fichiers | `bg-white` -> `bg-surface`, `text-stone-900/700/500` -> `text-texte / -2 / -3`, `border-stone-200` -> `border-bordure`, `bg-red-50 text-red-700` -> `bg-danger-doux text-danger-texte` (succes, attention, info, controle de meme), boutons `bg-stone-900 text-white` -> `bg-texte text-surface`, boutons orange -> `bg-action text-action-texte`, boutons rouges -> `bg-danger`. Chaine J1 (Planification, Postes, Dispatch, Voyages, Kilometrage, Pesee CBG, Reconciliation, Facturation, Recouvrement) puis J2 (Carburant, Pneus, Maintenance, Immobilisations, Stocks, Achats) inclus |
| Tableaux faits main -> `ui/tableau.ts` | 1 248 balises, 63 fichiers (sur 64 examines) | `TABLEAU`, `ENTETE_COLONNE` (petites capitales sur `surface-2`), `LIGNE_TABLEAU` (lignes alternees, survol), `CELLULE` ; alignements, graisses et largeurs conserves |
| Laisses a dessein | | Documents imprimables (feuilles blanches : factures, fiches, rapports, etiquettes), tableaux de bord et rapports (autres agents), teintes semi-transparentes sur le menu graphite, pastilles pleines `green-700` (texte blanc AA dans les deux modes) |

Apres le lot : 0 `bg-white` opaque hors documents imprimables et teintes du menu ; 45 teintes brutes restantes hors perimetre exclu (pastilles pleines, degrades d'ecrans « plus tard »). Les tuiles de synthese propres a certains ecrans ne sont pas passees sur `CarteIndicateur` (reste 2).

## 4. Mode sombre

Active. Conditions remplies : plus aucun fond blanc en dur sur les ecrans de la chaine J1.

- Bascule **Système / Clair / Sombre** dans l'en-tete (icone ecran, soleil, lune ; nom accessible « Thème : Système (choisir clair) », `data-testid="bascule-theme"`) a partir de 1024 px ; sous 1024 px, entree « Thème » dans le menu du compte (l'en-tete ne deborde pas a 768 px).
- `src/lib/theme.ts` : choix garde dans le navigateur (`sigtb.theme`, `try/catch`), applique avant le premier rendu (`main.tsx`, pas d'eclair clair), « Système » suit `prefers-color-scheme` en direct.
- Jetons sombres completes : dix niveaux de verite, bouton danger (`220 38 38`, texte blanc 4,83:1). Feuilles imprimables (`.zone-impression`, `.document-officiel`) gardees en valeurs claires.
- Contrastes : `charte.test.ts` verifie desormais **toutes** les paires texte / fond en clair et en sombre (toutes les paires du fichier, en clair et en sombre), plus le texte blanc du bouton danger et des boutons inverses ; toutes >= 4,5:1.

## 5. Captures avant / apres

Dossier `captures-ergonomie/` (jeu de test fictif de l'API simulee, aucune donnee reelle), produites par `e2e/captures-ergonomie.spec.ts` (`CAPTURES_ERGONOMIE=avant|apres`, ignore par le passage e2e ordinaire), 1440 px. « Avant » pris sur `ca04a51` (main, sans ce lot).

| Ecran | Avant | Apres | Ce qui change |
|---|---|---|---|
| Liste des sites (`PageListe`) | `avant-liste-sites-1440.png` | `apres-liste-sites-1440.png` | Filtres multiples, densite, selection exportable |
| Kilometrage (tableau fait main, chaine J1) | `avant-kilometrage-1440.png` | `apres-kilometrage-1440.png` | En-tete en petites capitales sur `surface-2`, lignes alternees, boutons inverses sur roles |
| Actions rapides | `avant-actions-rapides-1440.png` | `apres-actions-rapides-1440.png` | Cartes de la charte (texte AA), creation directe |
| Environnement (non repris) | `avant-environnement-1440.png` | `apres-environnement-1440.png` | Taux ecrits en dur et boutons sans effet retires, comptes reels seulement |
| Liste des sites, mode sombre | (absent avant) | `apres-liste-sites-sombre-1440.png` | Theme « Système » sur un appareil en sombre |

9 images, de 76 a 190 Ko (fenetre visible). La version affichee dans l'en-tete des images « avant » est celle du depot au moment du build (commit de la branche) : le code servi etait bien celui de `ca04a51` (`src/` restaure ensuite).

## 6. Controles

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur |
| `bash scripts/ci-qualite.sh` | 0 erreur lint, **9 avertissements (baseline abaissee de 12 a 9)** : `IoTDashboardView` type, sans `any` ; 0 ecriture directe ; migrations conformes (aucune migration) |
| `npx vitest run` | 97 fichiers, 699 tests : **697 reussis, 2 a faire, 0 echec** (nouveaux : 4 de la garde des actions mortes, 9 de la table de donnees et du theme, les paires de contraste en sombre de `charte.test.ts`, 82 tests dans ce fichier) |
| Playwright complet (`E2E_PORT=5499 E2E_OUT_DIR=dist-e2e-ergo`) | **241 tests : 223 reussis, 0 echec, 18 ignores** (13 captures de la refonte, 5 captures de ce lot, hors passage ordinaire), 15,2 min, sur `2f33b77` ; aucun test supprime ni modifie |
| Captures (`CAPTURES_ERGONOMIE=apres`, puis `avant` sur `src/` de `ca04a51`) | 5/5 et 4/4 (+1 ignoree : sombre absent avant) |

## 7. Restes

1. Tuiles de synthese propres a certains ecrans (Analyses, Cycles, Moyens generaux) : a passer sur `CarteIndicateur` (periode, source, heure) ecran par ecran ; tableaux de bord et rapports : autres agents.
2. Vues enregistrees et filtres favoris (standard D-077) : non faits ; la memorisation actuelle couvre colonnes et densite, pas les filtres (portes par l'adresse, partageables).
3. Actions groupees nouvelles : aucune ajoutee faute de fonction serveur groupee ; candidats si une fonction est ecrite (validation de lots de tickets, cloture de plusieurs immobilisations).
4. Revue visuelle humaine du mode sombre sur tablette reelle non faite (captures, e2e et tests de contraste uniquement) ; cartes Leaflet gardent leur fond de tuiles clair.
5. Audit dynamique : l'audit est statique (arbre syntaxique, routes, migrations) ; une action dont le gestionnaire appelle une fonction existante mais inadaptee au libelle n'est detectable qu'a la relecture (trois trouvees ici dans Actions rapides).

## 8. Decision proposee D-252

**D-252 (proposee). Aucune action affichee sans effet ; table de donnees commune ; mode sombre active.** Toute action affichee est branchee sur une fonction serveur ou une navigation existante, ou retiree : une garde vitest (`actionsMortes.test.ts`) refuse tout bouton sans effet, gestionnaire vide, navigation vers un ecran inconnu et appel `.rpc` ou `.from` absent des migrations. `PageListe` est la table de donnees commune : colonnes et densite memorisees par utilisateur et par ecran (navigateur), filtres a plusieurs valeurs portes par l'adresse, selection exportable en CSV, actions groupees seulement si le module en declare une adossee a une fonction serveur. Les ecrans metier utilisent les roles de la charte et `ui/tableau.ts`, jamais une teinte brute ; les documents imprimables restent des feuilles blanches. Le mode sombre est active (Systeme par defaut, Clair, Sombre ; bascule dans l'en-tete), toutes les paires texte / fond AA dans les deux modes (`charte.test.ts`). Retour arriere : revert de la PR (aucune donnee ni migration touchee).
