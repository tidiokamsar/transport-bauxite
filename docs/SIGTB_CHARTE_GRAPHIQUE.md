# Charte graphique SIGTB (reference courte)

Etat du code au lot T4 (branche `transfo/t4-charte`), mis a jour par la refonte visuelle (branche `transfo/refonte-visuelle`, D-222 proposee, compte rendu `docs/transformation-directrice-sigtb/livraisons/REFONTE_VISUELLE.md`). Specification complete : `docs/transformation-directrice-sigtb/18_DESIGN_SYSTEM.md`. Ce document decrit ce qui est **code** ; en cas d'ecart, le code et son test (`src/components/ui/charte.test.ts`) font foi.

## 1. Principe

Un composant n'utilise pas une teinte brute (`bg-green-50`, `text-stone-500`) mais un **role** (`bg-succes-doux`, `text-texte-3`). Les roles sont des variables CSS en triplets RGB (`src/index.css`, `:root`), exposees a Tailwind par `tailwind.config.js` (`rgb(var(--x) / <alpha-value>)`, l'opacite reste disponible : `bg-action/90`). Les palettes brutes (`orange`, `bauxite`, `stone`) restent pour l'illustration (`Brand/`) et les ecrans pas encore migres.

## 2. Roles

| Classe Tailwind | Variable | Clair | Usage |
|---|---|---|---|
| `bg-fond` | `--fond` | `#f0f1f3` | Fond de l'espace de travail (`body`, shell) ; ancien sable `#f6f3f0` |
| `bg-surface` | `--surface` | `#ffffff` | Panneaux, cartes, tableaux, champs |
| `bg-surface-2` | `--surface-2` | `#f6f6f5` | En-tetes de tableau, lignes alternees, zones secondaires, survol |
| `border-bordure` / `border-bordure-forte` | `--bordure`, `--bordure-forte` | `#e4e4e2` / `#d1d0cd` | Bordures ; champs et separateurs |
| `text-texte` | `--texte` | `#181716` | Texte principal (15,84:1 sur le fond) |
| `text-texte-2` | `--texte-2` | `#524f4b` | Libelles, en-tetes de colonnes, texte secondaire (7,21:1 sur le fond, 7,53:1 sur `surface-2`) |
| `text-texte-3` | `--texte-3` | `#69645f` | Mentions de source, aide, `Provenance` (5,18:1 sur le fond, 5,85:1 sur blanc, 5,41:1 sur `surface-2`) |
| `bg-action` / `hover:bg-action-survol` | `--action`, `--action-survol` | `#ad4212` / `#8a3616` | Bouton principal, element actif du menu (texte blanc 5,89:1 et 8,02:1) |
| `bg-action-doux` + `text-action-doux-texte` | | `#fff5ed` / `#8a3616` | Selection, barre d'actions groupees (7,46:1) |
| `text-lien` | `--lien` | `#ad4212` | Liens, references cliquables (5,89:1) |
| `ring-focus` | `--focus` | `#ec6b1b` | Anneau de focus (`:focus-visible` global, 2 px, decale de 2 px) |
| `bg-menu-haut`, `text-menu-texte`, `text-menu-texte-2`, `bg-menu-survol`, `bg-menu-accent` | `--menu-*` | graphite `#1c1b1a`, texte `#e7e5e4` (13,70:1), titres `#a19d98` (6,38:1), survol `#2c2a28`, accent `#f6853a` (6,83:1) | Menu lateral (refonte : graphite au lieu du degrade brun `#3d1f15` a `#24120b`) |
| `bg-danger` / `hover:bg-danger-survol` | `--danger` | `#b91c1c` / `#991b1b` | Bouton danger (texte blanc 6,47:1) |

## 3. Teintes semantiques des statuts (`Badge`)

L'orange de marque est reserve aux actions (KD-12) ; « attention » est en ambre. Classes : `bg-<teinte>-doux`, `text-<teinte>-texte`, `bg-<teinte>-point`.

| Teinte | Doux | Texte | Contraste | Sens | Icone |
|---|---|---|---|---|---|
| `neutre` | `#f5f5f4` | `#44403c` | 9,42:1 | Pas engage, archive | point |
| `info` | `#eff6ff` | `#1d4ed8` | 6,16:1 | En cours normal | point |
| `attention` | `#fffbeb` | `#92400e` | 6,84:1 | Attend une action ordinaire | point |
| `controle` | `#faf5ff` | `#7e22ce` | 6,51:1 | Attend un controle par une autre personne | `ShieldQuestion` |
| `succes` | `#f0fdf4` | `#15803d` | 4,79:1 | Valide, termine, conforme | point |
| `danger` | `#fef2f2` | `#b91c1c` | 5,91:1 | Bloquant, refuse, hors seuil | `AlertOctagon` |
| `annule` | `#f5f5f4` | `#6e6762` barre | 5,09:1 | Annule (neutralise, conserve) | `Ban` |

Ecart au doc 18 : le texte « attention » est `#92400e` (amber 800, 6,84:1) au lieu de `#b45309` (4,84:1), pour garder la marge AA sur le fond de page.

`Puce` (130 ecrans) est conservee et rapportee aux teintes : `vert` -> `succes`, `bleu` -> `info`, `orange` -> `attention`, `rouge` -> `danger`, `gris` -> `neutre`, `violet` -> `controle`. Nouveau code : `<Badge teinte="attention">A saisir</Badge>`.

## 4. Niveaux de verite (`BadgeVerite`, `Verite`)

Dix niveaux (doc 18 section 2.5, KD-21, glossaire `CONTROLE_CONFORMITE.md`), definis dans `src/components/ui/niveauxVerite.ts`. Classes `bg-verite-<niveau>-doux` et `text-verite-<niveau>-texte`.

| Code | Libelle affiche | Icone | Facturable | Rendu |
|---|---|---|---|---|
| `officiel` | Officiel | `BadgeCheck` | oui | valeur normale, pastille en legende |
| `valide` | Valide | `CheckCircle2` | oui | valeur normale |
| `saisi` | Non valide | `CircleDashed` | non | italique + pastille |
| `provisoire` | Provisoire | `Hourglass` | non | pastille, jamais additionne au retenu |
| `estime` | Estime, non facturable | `Waves` | **jamais** | italique + pastille |
| `calcule` | Calcule | `Sigma` | oui | pastille (regle serveur nommee) |
| `en_file` | Non confirme | `CloudOff` | non | italique + pastille |
| `ancien` | Ancien | `Clock` | non | opacite 70 % + pastille |
| `simule` | Simule | `FlaskConical` | non | pastille a bord pointille |
| `absent` | Sans donnees | `Minus` | non | pastille seule, jamais 0 |

Exemples :

```tsx
<BadgeVerite niveau="provisoire" />
<Verite niveau="estime" source="v_km_estimes">12,4 km</Verite>
<Verite niveau="absent" />
```

## 5. Composants communs (`src/components/ui`)

| Composant | Fichier | Usage |
|---|---|---|
| `Bouton`, `classesBouton(variante, taille)` | `Bouton.tsx`, `classesBouton.ts` | Variantes `principal`, `secondaire`, `danger`, `fantome`, `lien` ; tailles `sm` 32 px, `md` 40 px, `lg` 48 px (terrain) ; `chargement` (spinner, libelle conserve) |
| `BOUTON_PRINCIPAL`, `BOUTON_SECONDAIRE`, `BOUTON_DANGER` | `Fenetre.tsx` | Constantes historiques, alignees sur les roles |
| `Badge` | `Badge.tsx` | Statut d'un objet |
| `Puce` | `Panneau.tsx` | Alias historique de `Badge` |
| `BadgeVerite`, `Verite` | `Verite.tsx` | Niveau de verite d'une valeur |
| `Chargement`, `Bandeau`, `MessageErreur` | `Etats.tsx` | Etats : chargement (`role="status"`), bandeau `info`/`succes`/`attention`/`danger`, erreur (`role="alert"`) |
| `SansDonnees` | `Panneau.tsx` | Etat vide, avec `action` optionnelle qui le resout |
| `Panneau`, `Provenance`, `ReferentielVide`, `BandeauNonRepris` | `Panneau.tsx` | Sur roles |
| `PageListe`, `PageDetail`, `PageFormulaire`, `PageAction`, `Fenetre`, `Historique`, `PiecesJointes`, `AvisLimite` | | Sur roles |
| `EnTetePage`, `FilAriane` | `EnTetePage.tsx` | En-tete de page commun : fil d'Ariane, titre h1, sous-titre, statut, actions a droite, filet (refonte) |
| `CarteIndicateur` | `CarteIndicateur.tsx` | Indicateur avec periode, source, fiabilite (`BadgeVerite`) et heure obligatoires ; `null` = « Sans données » (refonte) |
| `CONTENEUR_TABLEAU`, `TABLEAU`, `ENTETE_COLONNE`, `LIGNE_TABLEAU`, `CELLULE` | `tableau.ts` | Tableau : en-tete fixe, libelles en petites capitales, lignes alternees, chiffres a chasse fixe (refonte) |
| `SqueletteTableau` | `Etats.tsx` | Chargement d'un tableau (lignes grisees, annonce « Chargement… ») (refonte) |

## 6. Typographie et densite

Pile systeme inchangee (`Segoe UI`, Roboto, ...), aucune police telechargee. Echelle (refonte) : titre de page `text-xl sm:text-2xl` `font-bold tracking-tight` (plus de `font-black`), titre de panneau `text-base font-semibold`, titre de groupe et en-tete de colonne `text-xs` en petites capitales, corps `text-sm`, mention `text-xs` (minimum ; `text-[11px]` retire des composants communs). Chiffres en `tabular-nums` dans `Verite`. Cibles : boutons `md` 40 px, terrain `lg` 48 px ; telephone : champs 16 px et cibles 40 px (`index.css`).

## 7. Mode sombre (prepare, non active)

Valeurs sombres dans `.sombre` (`src/index.css`), strategie Tailwind `darkMode: ['selector', '.sombre']`. Aucune classe n'est posee : il faudra la poser sur `<html>` (choix Systeme / Clair / Sombre, doc 18 section 2.7) apres la migration des ecrans J1 vers les roles (DS2), sinon les ecrans qui gardent `bg-white` ou `text-stone-*` resteraient clairs. Le bouton `danger` garde un texte blanc : a revoir a l'activation.

## 8. Regles

1. Un seul bouton `principal` par zone, au verbe exact de l'action serveur.
2. Jamais la couleur seule : libelle toujours, icone pour danger, controle, annule et tous les niveaux de verite.
3. Texte normal : 4,5:1 minimum, verifie par `src/components/ui/charte.test.ts` pour chaque paire de tokens.
4. Nouveau code : roles uniquement ; les ecrans metier migrent module par module (doc 18 section 8).
