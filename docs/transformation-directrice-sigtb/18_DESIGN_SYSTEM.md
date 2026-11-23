# 18. Design system SIGTB

Groupe E. Base : commit `ea79b53`. Objectif : une equipe implemente chaque ecran sans reinventer couleurs, tailles, composants ni regles de verite. Contraintes : React 18, Tailwind 3, lucide-react, aucune nouvelle dependance UI (graphiques en SVG maison, deja la pratique de `Dashboard/Graphiques.tsx`).

## 1. Constat

| Element | Etat constate | Preuve | Decision |
|---|---|---|---|
| Palette de marque | `orange` (bauxite claire, 50 a 950) et `bauxite` (bruns) redefinis ; `slate` et `gray` remplaces par `stone` ; fond `sable` `#faf6f2` | `tailwind.config.js`, D-018 | CONSERVER |
| Fichier de theme | `src/styles/theme.ts` : palette bleue et `statusColors` en anglais, **importe nulle part** | `grep -rl styles/theme src` : 0 | ABANDONNER (supprimer : il contredit la charte) |
| Couleurs de statut | `Puce` a 6 teintes (vert, bleu, orange, rouge, gris, violet) ; chaque module tient sa table libelle et teinte (ex. `Fiches/cycleFiche.ts` l. 9-24) | `ui/Panneau.tsx` l. 60-76 | REFACTORISER (teintes semantiques, registre unique) |
| Boutons | Constantes `BOUTON_PRINCIPAL` (degrade orange 500 a 700, texte blanc 14 px gras), `BOUTON_SECONDAIRE`, `BOUTON_DANGER` dans `Fenetre.tsx` ; variantes locales dans `PageDetail` (`TONS`) et `PageListe` (`BOUTON_OUTIL`) | `ui/Fenetre.tsx` l. 236-238 | REFACTORISER (un composant `Bouton`) |
| Champs | `CHAMP_FENETRE` importe par plus de 60 fichiers, y compris des pages sans fenetre | imports `ui/Fenetre` | DEPLACER vers `ui/champs` |
| Rayons | `rounded-lg` 742 occurrences, `rounded-xl` 200, `rounded-2xl` 77 | `grep` | Normaliser (section 4.4) |
| Tailles arbitraires | `text-[11px]` et voisines : 57 occurrences ; `bg-[#...]` : 3 | `grep` | Remplacer par l'echelle |
| Mode sombre | Aucune classe `dark:`, pas de `darkMode` dans la configuration | `grep "dark:"` : 0 | CREER (tokens d'abord) |
| Graphiques | Anneau, barres, donut en SVG, couleurs en dur (`#16a34a`, `#ec6b1b`, `#f1e4d8`) | `Dashboard/Graphiques.tsx` | CONSERVER la technique, REFACTORISER les couleurs en tokens |
| Confirmations | 10 `window.confirm` effectifs + 1 `confirm` (13 occurrences du texte, dont 3 commentaires ; relecture du 2026-11-23) | `grep` | REMPLACER par `Confirmation` |
| Accessibilite du texte secondaire | `Provenance` en `text-[11px] text-stone-400` sur blanc : contraste d'environ 2,5:1 | `ui/Panneau.tsx` l. 29 | CORRIGER (section 2.6) |
| Contraste du bouton principal | Texte blanc sur `#ec6b1b` (orange 500, debut du degrade) : environ 3,1:1, sous le seuil de 4,5:1 pour un texte de 14 px | calcul de luminance relative WCAG | CORRIGER (fond plein `#ad4212`, environ 5,9:1) |

## 2. Tokens de couleur

Principe : les composants n'utilisent jamais une teinte brute (`bg-green-50`) mais un **role** (`bg-succes-doux`). Les roles sont des variables CSS definies dans `src/index.css` (`:root` et `.sombre`), exposees a Tailwind par `theme.extend.colors` avec `rgb(var(--...) / <alpha-value>)`. Les palettes brutes restent disponibles pour l'illustration (`Brand/`).

### 2.1 Palettes brutes (existantes, conservees)

| Palette | 50 | 100 | 200 | 300 | 400 | 500 | 600 | 700 | 800 | 900 | 950 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| `orange` (marque) | `#fff5ed` | `#ffe8d5` | `#fdcaa5` | `#fba56b` | `#f6853a` | `#ec6b1b` | `#d45513` | `#ad4212` | `#8a3616` | `#702f16` | `#3d1508` |
| `bauxite` | `#fbf4f1` | `#f4e3dc` | `#e7c3b3` | `#d49a82` | `#bb6f52` | `#9c5236` | `#7e3f28` | `#62301f` | `#4a2418` | `#361a12` | `#22100b` |
| `stone` (neutres, alias `slate`, `gray`) | `#fafaf9` | `#f5f5f4` | `#e7e5e4` | `#d6d3d1` | `#a8a29e` | `#78716c` | `#57534e` | `#44403c` | `#292524` | `#1c1917` | `#0c0a09` |

Palettes semantiques (Tailwind 3 par defaut) : `green` (`#f0fdf4`, `#dcfce7`, `#16a34a`, `#15803d`, `#14532d`), `blue` (`#eff6ff`, `#dbeafe`, `#2563eb`, `#1d4ed8`, `#1e3a8a`), `amber` (`#fffbeb`, `#fef3c7`, `#f59e0b`, `#b45309`, `#78350f`), `red` (`#fef2f2`, `#fee2e2`, `#dc2626`, `#b91c1c`, `#7f1d1d`), `purple` (`#faf5ff`, `#f3e8ff`, `#9333ea`, `#7e22ce`, `#581c87`), `sky` (`#f0f9ff`, `#0284c7`, `#075985`), `teal` (`#f0fdfa`, `#0d9488`, `#115e59`).

### 2.2 Roles de surface et de texte

| Role (classe Tailwind) | Variable | Clair | Sombre | Usage |
|---|---|---|---|---|
| `fond` | `--fond` | `#faf6f2` (sable) | `#141110` | Fond de l'application |
| `surface` | `--surface` | `#ffffff` | `#1f1a17` | Cartes, panneaux, tableaux |
| `surface-2` | `--surface-2` | `#f5f5f4` | `#292421` | En-tetes de tableau, zones secondaires |
| `bordure` | `--bordure` | `#e7e5e4` | `#3a332e` | Bordures standard |
| `bordure-forte` | `--bordure-forte` | `#d6d3d1` | `#57534e` | Champs, separateurs |
| `texte` | `--texte` | `#1c1917` | `#f5f5f4` | Texte principal |
| `texte-2` | `--texte-2` | `#57534e` | `#d6d3d1` | Texte secondaire, libelles (contraste 7,1:1 sur blanc) |
| `texte-3` | `--texte-3` | `#78716c` | `#a8a29e` | Aide, mentions, a partir de 14 px seulement (environ 4,5:1, limite) |
| `menu` | `--menu` | degrade `#3d1f15` a `#24120b` (actuel) | `#1a1411` | Menu lateral |
| `menu-texte` | `--menu-texte` | `#e7e5e4` | `#e7e5e4` | |
| `focus` | `--focus` | `#ec6b1b` | `#f6853a` | Anneau de focus 2 px, decale de 2 px |

### 2.3 Roles d'action

| Role | Clair (fond / texte) | Survol | Sombre | Usage |
|---|---|---|---|---|
| `action` (principal) | `#ad4212` / `#ffffff` (5,9:1) | `#8a3616` | `#f6853a` / `#1c1917` | Un seul bouton principal par zone |
| `action-doux` | `#fff5ed` / `#8a3616` | `#ffe8d5` | `#3d1508` / `#fba56b` | Bouton secondaire de marque, element actif du menu sur fond clair |
| `neutre` (secondaire) | `#ffffff` bordure `#d6d3d1` / `#44403c` | `#f5f5f4` | `#292421` / `#e7e5e4` | Annuler, Retour, outils |
| `danger` | `#b91c1c` / `#ffffff` (6,5:1) | `#991b1b` | `#f87171` / `#1c1917` | Annuler un objet, reformer, rejeter |
| `lien` | texte `#ad4212`, souligne au survol | | `#fba56b` | |

L'element actif du menu lateral garde le degrade orange actuel (fond sombre, texte blanc 15 px gras : contraste suffisant sur `#d45513` et au-dela ; a verifier au debut du degrade `#ec6b1b`, sinon commencer a `#d45513`).

### 2.4 Couleurs semantiques des statuts

Sept teintes semantiques remplacent les six teintes de `Puce`. **L'orange de marque n'est plus une couleur de statut** : il signifie « action ». Le statut « attention » passe a l'ambre.

| Teinte semantique | Ancienne teinte `Puce` | Fond doux | Texte | Point / bordure | Sens | Exemples d'etats |
|---|---|---|---|---|---|---|
| `neutre` | gris | `#f5f5f4` | `#44403c` | `#a8a29e` | Pas encore engage, archive | a_preparer, preparee, archivee, brouillon |
| `info` | bleu | `#eff6ff` | `#1d4ed8` | `#2563eb` | En cours normal | imprimee, remise_agent, en_utilisation, planifie, en route |
| `attention` | orange | `#fffbeb` | `#b45309` | `#f59e0b` | Attend une action ordinaire | retournee, a_saisir, saisie_en_cours, echeance proche |
| `controle` | violet | `#faf5ff` | `#7e22ce` | `#9333ea` | Attend un controle par une autre personne | saisie_terminee, a_controler, a_valider |
| `succes` | vert | `#f0fdf4` | `#15803d` | `#16a34a` | Valide, termine, conforme | validee, livre, cloture, dans_seuil |
| `danger` | rouge | `#fef2f2` | `#b91c1c` | `#dc2626` | Bloquant, refuse, hors seuil | a_corriger, refuse, hors_seuil, immobilise, echu |
| `annule` | rouge (aujourd'hui) | `#f5f5f4` | `#78716c` barre | `#a8a29e` | Annule (neutralise, conserve) | annulee, avoir emis sur facture |

Regles :

1. **Jamais la couleur seule** : chaque badge porte un libelle ; les etats `danger`, `controle` et `annule` portent aussi une icone (section 5).
2. **Registre unique** `src/lib/statuts.ts` : `{ objet, etat } -> { libelle, teinte, icone }`, alimente par les tables actuelles des modules (`cycleFiche.ts`, `Trips/cycle.ts`, etc.) ; teste. Un etat inconnu s'affiche « etat inconnu : <code> » en `neutre`, jamais masque.
3. Annule n'est pas danger : un objet annule n'est plus une alerte.

### 2.5 Niveaux de verite

Regle non negociable du projet : aucune donnee inventee ; chaque KPI expose periode, source, fiabilite et heure ; une position ancienne n'est jamais affichee comme en direct ; rien ne compte avant validation. Les niveaux de verite rendent ces regles **visibles** par une meme grammaire dans tous les ecrans. Ils qualifient une **valeur** (chiffre, position, ligne), pas un objet.

| Niveau | Code | Signification | Rendu | Icone lucide | Couleur |
|---|---|---|---|---|---|
| Officiel | `officiel` | Valeur qui fait foi : ticket et releve CBG, document vise, facture emise, net CBG (D-096) | Valeur normale + pastille « Officiel » au survol ou en legende | `BadgeCheck` | texte `#1e3a8a`, pastille `#dbeafe` |
| Valide | `valide` | Saisie validee par une autre personne (separation des taches) | Valeur normale | `CheckCircle2` | `#15803d` |
| Saisi, non valide | `saisi` | Enregistre, en attente de controle : ne compte pas encore | Valeur en italique + pastille « Non valide » | `CircleDashed` | `#7e22ce` |
| Provisoire | `provisoire` | Declare ou livre, pas encore retenu par le rapprochement (D-149) | Colonne ou serie distincte, libelle « provisoire », jamais additionne au retenu | `Hourglass` | `#b45309` |
| Calcule | `calcule` | Derive par une regle serveur nommee (net SIGTB = brut CBG - tare, D-155) | Valeur + lien « regle » vers la definition | `Sigma` | `#44403c` |
| Non confirme | `en_file` | Saisie hors ligne non accusee par le serveur (D-154) | Ligne hachuree, pastille « Non confirmee » | `CloudOff` | `#b45309` |
| Ancien | `ancien` | Donnee au-dela de son seuil de fraicheur (position, compteur, flux) | Opacite 60 %, heure absolue affichee (« 07:42, il y a 38 min ») ; un marqueur de carte ancien est creux et gris | `Clock` | `#78716c` |
| Simule | `simule` | Scenario, simulation | Bandeau ou cadre hachure « SIMULE », jamais dans un total reel | `FlaskConical` | `#7e22ce` sur `#faf5ff` |
| Sans donnees | `absent` | Aucune donnee pour la periode | Texte « Sans donnees » (`SansDonnees`, actuel), pas de zero | `Minus` | `#78716c` |

Ajout de la relecture du 2026-11-23 (correspondance complete : doc 05, section 0 bis) : la premiere version interdisait un niveau « estime », alors que le code produit deja des valeurs estimees etiquetees (`estimee_gps_non_facturable`, km a vide, D-033, D-162) et que les docs 05 et 12 les nomment. Proposition : ajouter un dixieme niveau visible `estime` (code `estime`, icone `Waves` (presente dans `lucide-react` 0.344 installe : `node_modules/lucide-react/dist/esm/icons/waves.js`), couleur des semantiques « attention »), rendu en italique avec la mention « estime, non facturable », jamais additionne a une valeur mesuree ni a un total facturable. Decision a demander (P-0 bis du doc 05).

Interdit : une valeur estimee sans etiquette ou dans un total facturable ; une valeur `absent` affichee `0` ; un total qui melange `provisoire` et `officiel` ; un marqueur de position plein si la position est `ancien`.

Composant `Verite` (CREER) : `<Verite niveau="provisoire" source="v_production_tonnage" heure={...}>1 234 t</Verite>` ; il rend la valeur, l'icone, et une infobulle avec source, regle et heure. Le bloc `MentionTonnage` (`Pilotage/TonnageProvisoireRetenu.tsx`) et `Provenance` deviennent des cas d'un composant unique `MentionIndicateur` : periode, source, fiabilite (part couverte, deja calculee dans `Cycles/cycles.ts`), heure de la donnee la plus recente, heure de lecture.

### 2.6 Qualite des positions GPS (D-156)

| Qualite serveur | Marqueur de carte | Liste |
|---|---|---|
| `bonne` | Plein, couleur de l'etat du camion | normal |
| `imprecise` | Plein + halo de precision (rayon = precision en m) | pastille « imprecise » |
| `ancienne` (transmise en differe) | Plein, contour pointille | « recue en differe a HH:MM » |
| `aberrante` | Non affiche sur la carte ; liste de diagnostic seulement | pastille `danger` |
| `non_qualifiee` | Creux gris | pastille `neutre` |
| Fraicheur depassee (calcul client sur l'heure de capture) | Creux gris, heure absolue | niveau `ancien` |

### 2.7 Mode sombre

- Strategie Tailwind `darkMode: 'class'` ; classe `sombre` sur `<html>`. Les roles (2.2 a 2.4) changent de valeur ; les composants n'ont pas de classes `dark:` (sauf exception documentee).
- Choix : « Systeme » (par defaut, `prefers-color-scheme`), « Clair », « Sombre », dans le menu utilisateur ; memorise sur le poste.
- Cas d'usage : salle de controle et shift de nuit (l'en-tete affiche deja le shift jour ou nuit, `TopBar` l. 131).
- Les documents imprimables, fiches papier et apercus PDF restent toujours en clair.
- Cartes Leaflet : tuiles inchangees en phase 1 (pas de second fond de carte sans decision) ; seuls les controles et marqueurs suivent le theme.
- Mise en oeuvre apres la migration vers les roles (sinon double travail). DECISION A DEMANDER (DS2) sur la priorite.

## 3. Typographie

Pile systeme actuelle conservee : `"Segoe UI", Roboto, "Helvetica Neue", Arial, system-ui, sans-serif` (aucune police telechargee : fonctionne hors ligne, rapide sur reseau faible). Chiffres : `font-variant-numeric: tabular-nums` (classe `tabular-nums`) dans tous les tableaux, KPI et montants.

| Style | Classe | Taille / interligne | Graisse | Usage |
|---|---|---|---|---|
| Titre de page | `text-2xl` | 24 / 32 px | 700 | `h1` unique par page |
| Titre de section | `text-lg` | 18 / 28 px | 700 | `h2` de panneau (actuel `Panneau`) |
| Sous-titre | `text-base` | 16 / 24 px | 600 | `h3` |
| Corps | `text-sm` | 14 / 20 px | 400 | Texte courant, cellules |
| Corps tablette terrain | `text-base` | 16 / 24 px | 400 | Ecrans de saisie terrain |
| Libelle de champ | `text-sm` | 14 / 20 px | 500 | Toujours visible au-dessus du champ |
| Mention | `text-xs` | 12 / 16 px | 400 | Provenance, aide ; minimum absolu, plus de `text-[11px]` |
| KPI | `text-3xl` | 30 / 36 px | 700 | Valeur d'une tuile |
| Reference | `font-mono text-sm` | 14 px | 500 | `VYG-...`, numeros de fiche, de facture |

Telephone : champs a 16 px minimum (deja impose par `index.css`, pas de zoom iOS).

## 4. Espacement, grille, formes

### 4.1 Echelle d'espacement

Base 4 px (echelle Tailwind). Valeurs autorisees : 1 (4), 2 (8), 3 (12), 4 (16), 5 (20), 6 (24), 8 (32), 10 (40), 12 (48), 16 (64). Interne d'un panneau : 16 px telephone, 20 px a partir de 640 px (actuel `p-4 sm:p-5`). Espace entre panneaux : 16 px telephone, 24 px desktop.

### 4.2 Grille

| Format | Colonnes | Gouttiere | Marge de page | Largeur de lecture |
|---|---|---|---|---|
| Telephone (< 640) | 4 | 16 px | 16 px | pleine |
| Tablette (640 a 1023) | 8 | 16 px | 24 px | pleine |
| Desktop (1024 a 1535) | 12 | 24 px | 24 px | formulaires 768 px max |
| Grand ecran (>= 1536) | 12 | 24 px | 32 px | contenu 1600 px max, centre ; Command Center sans limite |

### 4.3 Hauteurs et cibles

Cible tactile 40 px minimum partout (impose sous 640 px par `index.css`), 48 px sur les ecrans terrain (tablette chauffeur, saisie de fiche). Champ : 40 px desktop, 44 px tablette. Ligne de tableau : 44 px (dense 36 px en option sur la console dispatch).

### 4.4 Rayons et ombres

| Element | Rayon | Ombre |
|---|---|---|
| Champ, bouton, badge rectangulaire | `rounded-lg` (8 px) | aucune ; bouton principal `shadow-sm` |
| Badge de statut | `rounded-full` | aucune |
| Panneau, carte, tableau | `rounded-2xl` (16 px, actuel `Panneau`) | `shadow-carte` (actuelle) |
| Fenetre de confirmation, popover | `rounded-xl` (12 px) | `shadow-xl` |

`rounded-xl` n'est plus utilise pour les panneaux (aujourd'hui melange avec `rounded-2xl`).

## 5. Iconographie (lucide-react)

- Bibliotheque unique : `lucide-react` (`^0.344.0` dans `package.json`). Trait 1,75 (menu actuel `strokeWidth={1.7}` : aligner sur 1,75), tailles 16 px (dans le texte, boutons), 20 px (menu, en-tete), 24 px (tuiles, terrain). Icones decoratives `aria-hidden`, icones seules dans un bouton avec `aria-label`.
- Une icone = un concept, dans toute l'application :

| Concept | Icone | Concept | Icone |
|---|---|---|---|
| Engin, camion | `Truck` | Pesee, ticket CBG | `Scale` |
| Chauffeur | `User` | Voyage | `Route` |
| Dispatch | `Waypoints` | Planification | `CalendarDays` |
| Poste, shift | `Timer` | Carburant | `Fuel` |
| Maintenance, ordre | `Wrench` | Immobilisation | `PauseOctagon` |
| Facture | `FileText` | Avoir | `FileMinus` |
| Paiement, encaissement | `Wallet` | Contrat | `FileSignature` |
| Validation a faire | `Inbox` | Alerte | `Bell` |
| Anomalie | `AlertTriangle` | Incident HSE | `ShieldAlert` |
| Piece jointe | `Paperclip` | Historique | `History` |
| Imprimer | `Printer` | Scanner un code-barres | `ScanLine` |
| Hors ligne | `WifiOff` | Non confirme | `CloudOff` |
| Officiel | `BadgeCheck` | Simule | `FlaskConical` |

Toutes les icones citees ont ete verifiees presentes dans `lucide-react` 0.344.0 installe (`node_modules/lucide-react/dist/esm/icons`) le 2026-11-22 ; une montee de version doit reverifier les noms (plusieurs icones ont ete renommees dans les versions ulterieures).

## 6. Composants

Notation : **Actuel** = fichier existant ; **Decision** = CONSERVER, REFACTORISER, CREER, ABANDONNER.

### 6.1 Socle

| Composant | Specification | Actuel | Decision |
|---|---|---|---|
| `Bouton` | Variantes `principal`, `secondaire`, `danger`, `fantome`, `lien` ; tailles `sm` (32), `md` (40), `lg` (48, terrain) ; etat `chargement` (spinner + libelle conserve, bouton desactive) ; icone a gauche optionnelle ; `type` explicite | Constantes `BOUTON_*` (`Fenetre.tsx`), `TONS` (`PageDetail`), `BOUTON_OUTIL` (`PageListe`) | CREER `ui/Bouton.tsx`, retirer les constantes |
| `Champ` | Libelle au-dessus, aide sous le champ, erreur sous le champ en `danger` avec icone, marque « obligatoire » par le mot et non par l'asterisque seul ; `aria-describedby` | `ChampFenetre`, `ChampPage`, `CHAMP_FENETRE` | REFACTORISER en un seul `ui/Champ.tsx` |
| Saisies specialisees | Nombre avec unite et separateur francais (`1 234,5 t`), date et heure (natif `type="date"`, `type="time"`), selecteur de reference (engin, chauffeur) avec recherche, code-barres (champ + bouton `ScanLine`, lecture par camera si disponible, saisie manuelle toujours possible) | dispersees | CREER `ui/saisies/` |
| `Badge` (statut) | Teinte semantique (2.4), libelle, icone selon teinte ; lit le registre `statuts.ts` | `Puce` | REFACTORISER (`Puce` devient `Badge`, alias temporaire) |
| `Verite` et `MentionIndicateur` | Section 2.5 | `Provenance`, `MentionTonnage` | CREER, fusionner |
| `Carte` (panneau) | Titre, action, contenu ; variante `tuile KPI` (valeur, unite, variation, mention obligatoire) | `Panneau` | CONSERVER, ajouter `TuileKpi` |
| `Onglets` | Portes par l'adresse (`?onglet=`), compteurs, defilement horizontal sur telephone | `OngletsVue`, onglets de `PageDetail` | REFACTORISER en un composant |

### 6.2 Pages (bibliotheque D-077 sous forme de pages, D-090)

| Composant | Specification | Actuel | Decision |
|---|---|---|---|
| `PageListe` | Recherche, filtres, tri, pagination, colonnes, export CSV, etats vide, chargement, erreur, cartes sous 640 px, actions groupees | `ui/PageListe.tsx` (15,7 Ko) | CONSERVER ; ajouter vues enregistrees et favoris (doc 19), densite |
| `PageDetail` (fiche) | En-tete de synthese (reference, statut, 3 a 6 faits cles, actions autorisees), onglets Informations, Relations, Chronologie, Documents, Historique, Pieces | `ui/PageDetail.tsx` | REFACTORISER (en-tete de synthese et chronologie, doc 24) |
| `PageFormulaire` | Sections, etapes optionnelles, garde de sortie (routeur), brouillon local, resume des erreurs en tete avec liens vers les champs | `ui/PageFormulaire.tsx` | REFACTORISER (garde via routeur au lieu de `window.confirm`) |
| `PageAction` | Rappel de l'objet, consequences (« la facture sera numerotee et ne pourra plus etre modifiee »), motif selon `ExigenceMotif`, pieces requises, bouton principal au verbe exact | `ui/PageAction.tsx` | CONSERVER |
| `PageControle` | Deux colonnes comparees (saisi / reference), ecarts surlignes en `danger`, decision par ligne ou globale | absent | CREER (rapprochement pesee, controle fiche, facture Neemba) |
| `AssistantImport` | Etapes : fichier, correspondance des colonnes, prevalidation avec erreurs par ligne, apercu, confirmation ; empreinte anti doublon | partiel dans `PeseeRelevesCbg` | CREER (ImportWizard D-077) |
| `Historique` | Chronologie des evenements avec auteur, motif, source | `ui/Historique.tsx` | CONSERVER |
| `Chronologie` | Frise metier (etapes d'un voyage, cycle d'une fiche) distincte de l'historique technique | partiel dans `DetailVoyage` | CREER |
| `PiecesJointes` | Liste, depot, apercu, annulation motivee, jamais de suppression | `ui/PiecesJointes.tsx` | CONSERVER ; `AttachmentModal` reste une modale (depot simple) |
| `FilAriane` | Doc 19 section 5.3 | `PageDetail.tsx` | REFACTORISER (lit la table des routes) |

### 6.3 Retours et etats

| Composant | Specification | Actuel | Decision |
|---|---|---|---|
| `Confirmation` | Modale simple : titre au verbe, consequence en une phrase, bouton principal au verbe (« Retirer la saisie ») et `Annuler` ; focus initial sur `Annuler` pour les actions destructrices ; Echap ferme | `window.confirm` (13), `DeconnexionDialog` | CREER, remplacer les 13 |
| `Fenetre` | Reservee aux confirmations, apercus, selecteurs (doc 20 section 2.5) | `ui/Fenetre.tsx` | CONSERVER, perimetre reduit ; `FenetreEnPage` ABANDONNER apres conversion du Dispatch |
| `Bandeau` | Niveaux `info`, `succes`, `attention`, `danger` ; persistant (hors ligne, nouvelle version, demonstration) ou annonce apres action (`poserAnnonce`) ; `role="status"` ou `role="alert"` | `BandeauDemonstration`, `BandeauNonRepris`, `ReferentielVide`, annonces | REFACTORISER en un `Bandeau` |
| `Toast` | Non retenu : les confirmations passent par le bandeau d'annonce de la page suivante (pas de message fugace sur une action metier) | | Non cree |
| Etat vide | Icone 24 px, phrase qui dit pourquoi, action qui resout (lien vers l'ecran de parametrage, D-078) | `SansDonnees`, `ReferentielVide` | CONSERVER, unifier |
| Chargement | Squelette de la forme du contenu pour listes et fiches ; spinner seulement dans un bouton ; jamais d'ecran blanc ; au-dela de 10 s, message « le serveur tarde a repondre » avec Reessayer | `LoadingFallback` (`App.tsx`), 23 `animate-spin` | REFACTORISER |
| Erreur | Message en francais metier (pas le message SQL brut), code technique repliable, action « Reessayer » ; erreur de droit (`42501`) : « Vous n'avez pas le droit de ... » ; refus metier : motif du serveur affiche tel quel | variable | CREER `ui/Erreur.tsx` et table de traduction des codes |
| Indicateur hors ligne | Pastille de l'en-tete (pas en bas a droite sur telephone, ou elle masque les boutons du pied) ; detail de la file | `Offline/OfflineIndicator.tsx` | DEPLACER dans l'en-tete, CONSERVER la logique |

### 6.4 Navigation

`Menu lateral`, `En-tete`, `RechercheGlobale`, `PanneauNotifications`, `BarreOngletsBas` (telephone), `MenuUtilisateur` : specifies dans le doc 19. Actuels : `Sidebar`, `TopBar`, `GlobalSearchModal` (REFACTORISER) ; `BarreOngletsBas` (CREER).

### 6.5 Tableaux

- En-tete collant, tri par clic avec icone de sens, colonne de reference en `font-mono`, montants et quantites alignes a droite en `tabular-nums` avec unite dans l'en-tete (« Tonnage (t) »).
- Une ligne cliquable ouvre la fiche (actuel) ; les actions par ligne sont dans un menu `MoreHorizontal`, pas en icones multiples.
- Selection multiple : barre d'actions groupees collante en bas (BulkActionBar D-077), actions filtrees par droit.
- Ligne en niveau `en_file` hachuree ; ligne `annule` en texte barre gris.
- Sous 640 px : cartes (actuel `useEcranEtroit` dans `PageListe`) : reference et statut en tete, 3 champs prioritaires declares par colonne (`prioriteMobile`), action principale a droite.

### 6.6 Graphiques (SVG maison)

- Composants : `Barres`, `BarresEmpilees`, `Ligne`, `Anneau` (actuel), `Donut` (actuel), `Jauge`, `Sparkline`. Aucune bibliotheque.
- Palette categorielle de 6 couleurs distinguables par daltoniens : `#1d4ed8`, `#b45309`, `#0d9488`, `#7e22ce`, `#be123c`, `#57534e` ; au-dela de 6 series, regrouper « autres ».
- Series de verite : `officiel` plein, `provisoire` hachure, `simule` contour pointille, `absent` trou dans la courbe (jamais de zero ni d'interpolation).
- Toujours : titre, unite, axe a zero pour les barres, legende textuelle, valeur au survol et au focus clavier, tableau de donnees equivalent accessible (`<details>`), mention indicateur (2.5).

### 6.7 Notifications et alertes

| Gravite | Couleur | Icone | Comportement |
|---|---|---|---|
| `information` | `info` | `Info` | Liste seulement |
| `moyenne` | `attention` | `AlertTriangle` | Compteur de l'en-tete |
| `elevee` | `danger` | `AlertOctagon` | Compteur + bandeau dans Mon travail |
| `critique` | `danger` fond plein | `Siren` | Compteur + bandeau persistant jusqu'a acquittement ; notification systeme si autorisee (doc 22) |

Gravites reprises de `evenements_types.gravite_defaut` (D-159).

## 7. Regles d'usage

1. Un seul bouton `principal` par zone ; il porte le verbe exact de l'action serveur (« Emettre la facture », pas « Valider »).
2. Les actions destructrices ou irreversibles sont des pages d'action avec consequence ecrite, jamais un bouton direct.
3. Tout chiffre affiche porte son unite ; tout KPI porte sa mention (periode, source, fiabilite, heure).
4. Formats francais : `1 234,56`, dates `22/11/2026`, heures `07:42` ; fuseau de l'exploitation affiche si different du navigateur.
5. Libelles en francais metier, sans anglicisme (« Shift » reste, terme consacre par le glossaire).
6. Accessibilite cible : WCAG 2.1 AA (contraste, clavier, focus visible, libelles, annonces) ; test automatique par Playwright et axe a envisager (dependance de test, non UI : a confirmer).
7. Animations : 150 a 200 ms, `prefers-reduced-motion` respecte ; supprimer les animations decoratives inutilisees de `index.css` (`pulse-glow`, `slideIn*`, `scaleUp`) apres verification de leur usage.

## 8. Correspondance Tailwind

Extrait de configuration cible (a ecrire au lot design system, illustratif) :

```js
// tailwind.config.js (extrait)
darkMode: 'class',
theme: { extend: { colors: {
  fond: 'rgb(var(--fond) / <alpha-value>)',
  surface: { DEFAULT: 'rgb(var(--surface) / <alpha-value>)', 2: 'rgb(var(--surface-2) / <alpha-value>)' },
  texte: { DEFAULT: 'rgb(var(--texte) / <alpha-value>)', 2: 'rgb(var(--texte-2) / <alpha-value>)', 3: 'rgb(var(--texte-3) / <alpha-value>)' },
  action: { DEFAULT: 'rgb(var(--action) / <alpha-value>)', survol: 'rgb(var(--action-survol) / <alpha-value>)', doux: 'rgb(var(--action-doux) / <alpha-value>)' },
  succes: { doux: '...', texte: '...', point: '...' }, // idem info, attention, controle, danger, neutre, annule
}}}
```

```css
/* src/index.css (extrait) : valeurs en triplets RGB */
:root   { --fond: 250 246 242; --surface: 255 255 255; --texte: 28 25 23; --action: 173 66 18; }
.sombre { --fond: 20 17 16;    --surface: 31 26 23;    --texte: 245 245 244; --action: 246 133 58; }
```

Migration : remplacement mecanique par module (`bg-white` -> `bg-surface`, `text-stone-900` -> `text-texte`, `text-stone-500` -> `text-texte-3`), verifie par capture visuelle Playwright avant et apres ; une regle de lint (motif interdit `bg-green-50` etc. hors `ui/`) empeche la regression.

## 9. Ordre de mise en oeuvre

| Etape | Contenu | Prerequis |
|---|---|---|
| DS-1 | Tokens (variables, configuration), suppression de `theme.ts`, corrections de contraste (bouton principal, mentions) | aucun |
| DS-2 | `Bouton`, `Champ`, `Badge` + registre `statuts.ts`, `Confirmation`, `Bandeau`, `Erreur` | DS-1 |
| DS-3 | `Verite`, `MentionIndicateur`, `TuileKpi`, graphiques sur tokens | DS-2 |
| DS-4 | `PageDetail` nouvelle generation, `PageControle`, `AssistantImport`, `Chronologie` | DS-2, routeur R-1 |
| DS-5 | Migration des ecrans de la chaine J1, puis J2 | DS-4 |
| DS-6 | Mode sombre | DS-5 |

## 10. Decisions a demander au proprietaire

| N° | Question | Option par defaut | Consequence |
|---|---|---|---|
| DS1 | L'orange de marque devient exclusivement la couleur d'action ; « attention » passe a l'ambre. D'accord ? | Oui | Les puces orange actuelles (a saisir, retournee) deviennent ambre |
| DS2 | Priorite du mode sombre : apres la migration J1 (recommande) ou plus tot pour la salle de controle ? | Apres J1 | Pas de double migration des classes |
| DS3 | Accepter un outil de test d'accessibilite en dependance de developpement (non UI) ? | Non tant que non decide ; controles manuels et Playwright | Couverture AA verifiee a la main |
