# Refonte visuelle du shell et des pages communes (branche `transfo/refonte-visuelle`)

Redige le 2026-11-24 (`date -u`), depuis `origin/main` = `d8ca379`. Front seulement : aucune migration, aucune fonction serveur, aucun appel d'ecriture modifie. Fusion et deploiement : non faits. Etat : **developpe et teste** (aucun etat « Deploye », « Utilisable » ni « Valide »).

Constat de depart (proprietaire) : « dans le design de la plateforme je ne vois aucun changement ». Les lots T4 (D-202, D-203, D-211) avaient remplace des teintes par des roles et routé les pages : la mise en page, le menu, l'en-tete et les tableaux etaient restes identiques a l'oeil. Cette tranche change ce que l'on voit.

Fichiers partages (EXECUTION_STATE, DECISIONS, `docs/SIGTB_2.0_DECISIONS.md`, matrice, CLAUDE.md) non modifies : la decision proposee D-222 (section 6) est a y reporter a la fusion. Les vues de tableau de bord (Dashboard, Centre de pilotage, Command Center, rapports) ne sont pas touchees : un autre agent les refait avec les composants ci-dessous (API existantes conservees, ajouts seulement).

## 1. Choix

| Sujet | Avant | Apres |
|---|---|---|
| Menu lateral | Degrade brun `#3d1f15` a `#24120b`, 280 px, entrees en 15 px, element actif en pave orange plein, selecteur de site en bas | Graphite `#1c1b1a`, 256 px ; titres de section en petites capitales repliables ; entree active : barre orange a gauche, fond `menu-survol`, texte gras et `aria-current="page"` (jamais la couleur seule) ; **repliable en rail d'icones de 72 px** (ordinateur, choix garde sur le poste) ; tiroir sous 1024 px (tablette, telephone) avec cibles de 40 px ; version en pied |
| En-tete | 88 px, salutation en 24 px, date et shift en pastilles, avatar rond en degrade | 64 px (56 sur telephone) : salutation et contexte de l'ecran, **recherche** (Ctrl K), **site courant** (selecteur « Site courant »), **voyant reseau** (En ligne, Réseau lent si le navigateur le signale, Envoi en attente, Hors connexion), shift (>= 1024 px), **version** (`v2.0.0`, et `· <commit>` >= 1280 px ; detail complet dans le menu du compte et en pied du menu lateral), validations, alertes, aide, compte. Sous 1024 px, les libelles se replient en icones (nom accessible conserve) |
| Mise a jour | Bandeau bleu flottant en haut de l'ecran, dans le bouton reseau | **Bandeau pleine largeur sous l'en-tete** (`bandeau-mise-a-jour`), fond `action-doux`, version actuelle, bouton principal « Recharger » ; pastille orange sur la version de l'en-tete |
| Bouton reseau flottant | Toujours visible en bas a droite, vert « En ligne » ; il masquait le bouton d'envoi des formulaires | **Dans l'en-tete** : voyant reseau quand tout est confirme ; sinon le bouton de la file (« Saisies non confirmées », « Hors ligne », « Saisies à traiter ») a la meme place, detail ouvert sous l'en-tete ; teintes de la charte |
| Fond | Sable `#f6f3f0` | Gris neutre `#f0f1f3`, cartes blanches bordees, ombre courte |
| Titres | `font-black` 24 px | En-tete de page commun `EnTetePage` : fil d'Ariane, h1 `text-xl sm:text-2xl font-bold tracking-tight`, sous-titre, actions a droite, filet ; panneaux en `text-base font-semibold` |
| Tableaux | Lignes simples, en-tete en texte gris | **En-tete fixe** au defilement (conteneur borne a 70 % de la hauteur), libelles en petites capitales sur `surface-2`, **lignes alternees**, survol `action-doux`, chiffres a chasse fixe (`tabular-nums`), ligne selectionnee marquee |
| Etats | Spinner texte ; vide en pointilles | Chargement de liste en **squelette** (lignes grisees, annonce « Chargement… ») ; vide avec pictogramme ; bandeaux avec liseré |
| Fiches | Onglets soulignes | Onglets en pastilles (onglet actif sur carte), groupes d'informations a en-tete separe, tableaux de relations au format commun |
| Formulaires et actions | Titre noir, barre d'envoi sur fond | `EnTetePage` ; sections a en-tete separe ; barre d'envoi collante sur carte blanche avec ombre ; champs de 40 px |
| Boutons | Coins 8 px, « secondaire » sans bordure dans les fenetres | Coins 6 px, une seule definition (`classesBouton`) : `BOUTON_PRINCIPAL`, `BOUTON_SECONDAIRE`, `BOUTON_DANGER` y sont alignes (test) ; variante `danger-contour` ajoutee |
| Connexion | Photo plein ecran, carte arrondie 32 px, slogan « en temps reel » | Panneau graphite avec photo assombrie, chaine J1 decrite sans promesse (« planning, postes et dispatch », « tickets de pesee et rapprochement »...), carte de connexion sobre, version affichee |
| Ouverture de session | Embleme et spinner sur fond brun | Embleme, barre de progression, « Ouverture de la session… » (annonce) |
| Accessibilite | | Bouton d'evitement « Aller au contenu » (clavier), `aria-expanded` sur les sections du menu et les menus de l'en-tete, `aria-current` sur l'entree active |

Mode sombre : **non active**. Les tokens sombres restent prets (`.sombre`), mais les ecrans metier gardent encore des teintes brutes (`bg-white`, `text-stone-*`) : les activer donnerait des cartes blanches sur fond sombre. Cout juge deraisonnable pour cette tranche (reste 1).

### Composants ajoutes (API pour les autres ecrans, sans changement des props existantes)

| Composant | Fichier | Usage |
|---|---|---|
| `EnTetePage`, `FilAriane` | `src/components/ui/EnTetePage.tsx` | En-tete de page ; `FilAriane` reste exporte par `PageDetail` |
| `CarteIndicateur` | `src/components/ui/CarteIndicateur.tsx` | Indicateur : `periode`, `source` obligatoires, `heure`, `fiabilite` (`BadgeVerite`) ; `valeur` nulle = « Sans données », jamais 0 |
| `CONTENEUR_TABLEAU`, `TABLEAU`, `ENTETE_COLONNE`, `LIGNE_TABLEAU`, `CELLULE` | `src/components/ui/tableau.ts` | Tableau commun |
| `SqueletteTableau` | `src/components/ui/Etats.tsx` | Chargement d'un tableau |
| `classesBouton('danger-contour')` | `src/components/ui/classesBouton.ts` | Action destructive secondaire |
| `BandeauMiseAJour`, `VoyantReseau` | `src/components/Layout/` | Shell |
| `versionAffichee()`, `etatReseau()` | `src/lib/versionAffichee.ts`, `src/lib/etatReseau.ts` | Fonctions pures testees |

Version : `VERSION_PWA` (D-210) et la construction (commit court et date UTC du build) injectee par `vite.config.ts` (`__SIGTB_CONSTRUCTION__`, lue par `git rev-parse --short HEAD` ; « inconnu » hors depot, alors seul le numero est affiche).

## 2. Mise a jour visible et jamais forcee

Le service worker (`public/sw.js`, inchange) installe la nouvelle version et attend `SKIP_WAITING`. Le bandeau du shell la signale tant qu'elle n'est pas installee. « Recharger » :
- est desactive pendant un envoi de saisies (`motifReportMiseAJour`, motif affiche) ;
- est refuse, avec la raison, si une saisie non enregistree est ouverte (garde unique du routeur, `gardeActive()`) : la saisie reste a l'ecran ;
- sinon envoie `SKIP_WAITING` ; la page se recharge a `controllerchange`.
L'ecran bloquant de version refusee (`GardeVersion`, D-210) est inchange.

## 3. Contrastes (WCAG 2.1, verifies par `src/components/ui/charte.test.ts`)

| Paire | Rapport |
|---|---|
| Texte `#181716` sur fond `#f0f1f3` | 15,84:1 |
| Texte secondaire `#524f4b` sur fond / sur `surface-2` (en-tetes de colonnes) | 7,21:1 / 7,53:1 |
| Mention `#69645f` sur fond / blanc / `surface-2` (lignes alternees) | 5,18:1 / 5,85:1 / 5,41:1 |
| Lien `#ad4212` sur ligne alternee / ligne survolee | 5,45:1 / 5,48:1 |
| Menu : entree `#e7e5e4` sur graphite / sur survol | 13,70:1 / 11,39:1 |
| Menu : titre de section `#a19d98` sur graphite | 6,38:1 |
| Menu : barre et icone actives `#f6853a` (objet graphique, >= 3:1) | 6,83:1 sur graphite, 5,67:1 sur survol |
| Bouton principal (inchange) | 5,89:1 |

## 4. Captures avant / apres

Dossier `captures-refonte/` (jeu de test fictif de l'API simulee, aucune donnee reelle), produites par `e2e/captures-refonte.spec.ts` (`CAPTURES_REFONTE=avant|apres`, ignore par le passage e2e ordinaire). Les « avant » ont ete prises sur `d8ca379` avant toute modification.

| Ecran | 1440 px | 768 px |
|---|---|---|
| Connexion | `avant-connexion-1440.png`, `apres-connexion-1440.png` | `avant-connexion-768.png`, `apres-connexion-768.png` |
| Accueil (Mon travail) | `avant-tableau-de-bord-1440.png`, `apres-tableau-de-bord-1440.png` | `avant-tableau-de-bord-768.png`, `apres-tableau-de-bord-768.png` |
| Liste des sites (`PageListe`) | `avant-liste-sites-1440.png`, `apres-liste-sites-1440.png` | `avant-liste-sites-768.png`, `apres-liste-sites-768.png` |
| Liste des camions (`PageListe`, 8 lignes) | `avant-liste-camions-1440.png`, `apres-liste-camions-1440.png` | `avant-liste-camions-768.png`, `apres-liste-camions-768.png` |
| Fiche d'un site (`PageDetail`) | `avant-fiche-site-1440.png`, `apres-fiche-site-1440.png` | `avant-fiche-site-768.png`, `apres-fiche-site-768.png` |
| Nouveau site (`PageFormulaire`) | `avant-formulaire-site-1440.png`, `apres-formulaire-site-1440.png` | `avant-formulaire-site-768.png`, `apres-formulaire-site-768.png` |
| Menu en tiroir (tablette) | | `avant-menu-ouvert-768.png`, `apres-menu-ouvert-768.png` |

26 images, de 57 a 904 Ko (fenetre visible, pas de page entiere).

## 5. Controles

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur |
| `bash scripts/ci-qualite.sh` | 0 erreur lint, **12 avertissements (baseline 12, inchangee)**, 0 ecriture directe, migrations conformes (aucune migration) |
| `npx vitest run` | 89 fichiers, 593 tests : 591 reussis, 2 a faire, 0 echec (+11 : contrastes du menu et des lignes alternees, boutons historiques alignes sur `classesBouton`, `etatReseau`, `versionAffichee`) |
| Playwright complet (`E2E_PORT=5461 E2E_OUT_DIR=dist-e2e-refonte`) | **216 tests : 203 reussis, 0 echec, 13 ignores** (les 13 captures, hors passage ordinaire), 15,3 min, sur le commit `6efa37a` |
| Captures (`CAPTURES_REFONTE=apres`) | 13/13 |

Premier passage complet (commit `93a3fdf`) : 7 echecs, tous corriges avant le second passage, sans supprimer de test ; un seul test modifie (`charte-responsive` : fond attendu `rgb(240, 241, 243)` au lieu de `rgb(246, 243, 240)`) :
- defilement horizontal de 11 px a 768 px (en-tete trop large) : libelles du voyant reseau et de la version repliés sous 1024 / 1280 px ;
- nom et role affiches dans le bouton du compte, en double avec le menu (`contrats`, `planification-avancee`) : retires de l'en-tete ;
- shift visible seulement a 1536 px (`tableau-de-bord`) : visible des 1024 px ;
- bouton flottant de la file posé sur le bouton d'envoi d'un formulaire (`t6-tablette`) : la file passe dans l'en-tete.

## 6. Restes

1. Mode sombre : activation et selecteur Systeme / Clair / Sombre apres la migration des ecrans metier vers les roles (teintes brutes restantes hors `ui/`).
2. Ecrans metier : ils heritent de l'en-tete de page, des tableaux et des boutons quand ils passent par `PageListe`, `PageDetail`, `PageFormulaire`, `PageAction`, `Panneau` et `BOUTON_*` ; leurs tableaux propres (hors `PageListe`) et leurs tuiles de synthese gardent leur style : a reprendre avec `tableau.ts` et `CarteIndicateur`, module par module.
3. « Mon travail » (accueil) : le bloc « Actions rapides » chevauche la mention de source des deux panneaux du dessus (constate aussi sur la capture « avant » : defaut preexistant, ecran hors perimetre, laisse a l'agent des tableaux de bord).
4. Rail du menu : les sections n'y ont pas de titre (separateur seulement) ; infobulle native (`title`) pour le libelle.
5. Revue visuelle humaine sur tablette reelle et sur reseau lent non faite (captures et e2e uniquement).

## 7. Decision proposee D-222

**D-222 (proposee). Shell et pages communes refaits ; une seule grammaire visuelle.** Le shell de SIGTB est : menu lateral graphite par sections, repliable en rail sur ordinateur et en tiroir sous 1024 px ; en-tete de 64 px portant le site courant, l'etat du reseau, la version (numero PWA et commit de construction) et les files de decision ; bandeau pleine largeur « Nouvelle version disponible » sous l'en-tete, dont le rechargement n'est jamais force (refuse pendant un envoi ou une saisie non enregistree). Toute page commence par `EnTetePage` ; tout tableau utilise `ui/tableau.ts` (en-tete fixe, lignes alternees, chiffres a chasse fixe) ; tout indicateur nouveau passe par `CarteIndicateur` (periode, source, fiabilite, heure ; « Sans données » si absent) ; les boutons n'ont qu'une definition (`classesBouton`). Fond neutre `#f0f1f3`, orange reserve aux actions et a l'element actif ; chaque paire texte / fond reste AA, verifiee par `charte.test.ts`. Mode sombre toujours prepare et non active. Retour arriere : revert de la PR (aucune donnee ni migration touchee).
