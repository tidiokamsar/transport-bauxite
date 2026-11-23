# T4, tranche « charte graphique » : compte rendu

Branche `transfo/t4-charte` depuis `origin/main` (`ac32ad4`). Aucune migration. Etat : **developpe et teste** (non fusionne, non deploye). Reference courte de la charte : `docs/SIGTB_CHARTE_GRAPHIQUE.md`.

## 1. Livre

| Sujet | Contenu | Preuve |
|---|---|---|
| Tokens | Variables CSS en triplets RGB dans `src/index.css` (`:root`) : fond, surface, surface-2, bordure, texte 1 a 3, focus, menu, action (survol, doux), lien, danger, 7 teintes semantiques (doux, texte, point), 10 niveaux de verite (texte, doux) ; exposes par `tailwind.config.js` (`rgb(var(--x) / <alpha-value>)`) | `src/components/ui/charte.test.ts` lit `index.css` et `tailwind.config.js` |
| Mode sombre | Prepare, non active : bloc `.sombre`, `darkMode: ['selector', '.sombre']` ; aucune classe posee (DS2 : apres la migration J1) | test « mode sombre prepare » (contrastes AA) |
| Contrastes | Bouton principal et mentions de source corriges (section 2) ; `:focus-visible` commun (anneau 2 px) | 35 tests de contraste |
| Composants | `Bouton` + `classesBouton` (5 variantes, 3 tailles, etat chargement), `Badge` (7 teintes semantiques, icone pour danger, controle, annule), `BadgeVerite` et `Verite` (10 niveaux, `estime` « non facturable »), `Chargement`, `Bandeau`, `MessageErreur` ; `Puce` (130 ecrans) rapportee aux teintes semantiques, orange -> attention en ambre (KD-12) | `src/components/ui/` |
| Composants communs alignes | `Panneau`, `Provenance`, `SansDonnees` (action optionnelle), `ReferentielVide`, `BandeauNonRepris`, `Fenetre` (+ `CHAMP_FENETRE`, `BOUTON_*`), `PageListe`, `PageDetail`, `PageFormulaire`, `PageAction`, `Historique`, `PiecesJointes`, `AvisLimite`, `LienVue` : 206 teintes brutes remplacees par des roles ; plus de `text-[11px]` dans `ui/` | `grep` : 0 teinte brute dans `src/components/ui` |
| Ecrans visibles | Bouton principal : 61 degrades `from-orange-500 to-orange-700` remplaces par `bg-action` dans 58 ecrans ; menu lateral (fond `menu-*`, element actif `bg-action`), en-tete (pastilles de compteur `bg-action` / `bg-danger`, liens `text-lien`) : **classes de couleur seulement** ; tableau de bord : roles, ecarts en `succes`/`attention` (le vert 600 a 3,3:1 est retire du texte), axes des graphiques en `fill-texte-*` | diff |
| Responsive | `e2e/charte-responsive.spec.ts` : tableau de bord, liste et fiche des sites en 375, 768 et 1440 px, aucun defilement horizontal de page ; captures `test-results/charte-<ecran>-<largeur>.png` ; verification du fond et du bouton principal calcules | e2e |
| Documentation | `docs/SIGTB_CHARTE_GRAPHIQUE.md` (palette, roles, usage, exemples) | |

## 2. Contrastes mesures (WCAG 2.1, luminance relative)

| Element | Avant | Rapport | Apres | Rapport |
|---|---|---|---|---|
| Bouton principal (texte blanc 14 px gras) | degrade `#ec6b1b` -> `#ad4212` | **3,14:1** au debut du degrade | fond plein `#ad4212` (survol `#8a3616`) | **5,89:1** (8,02:1 au survol) |
| Mention de source `Provenance` (`text-[11px] text-stone-400`) | `#a8a29e` sur blanc / sur sable | **2,52:1** / 2,35:1 | `text-xs text-texte-3` `#6e6762` | **5,56:1** sur blanc, 5,03:1 sur le fond `#f6f3f0`, 5,09:1 sur `surface-2` |
| Element actif du menu | degrade `#ec6b1b` -> `#d45513` | 3,14:1 | `bg-action` | 5,89:1 |
| Pastille de notifications (en-tete) | blanc sur `#ef4444` | 3,76:1 | blanc sur `#b91c1c` | 6,47:1 |
| Texte « attention » | `#b45309` (doc 18) | 4,84:1 | `#92400e` | 6,84:1 |
| Ecart positif du tableau de bord | `text-green-600` `#16a34a` sur blanc | 3,30:1 | `text-succes-texte` `#15803d` | 5,02:1 |

Les rapports « apres » sont verifies a chaque execution de `npx vitest run` (`charte.test.ts`, une assertion par paire de tokens, clair et sombre).

## 3. Controles

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur |
| `bash scripts/ci-qualite.sh` | vert : typecheck 0, lint 0 erreur, 15 avertissements (baseline 15), 0 ecriture directe |
| `npx vitest run` | 77 fichiers, 491 tests verts (+35 de la charte) |
| `npx vite build` | OK ; CSS 77,10 kB (gzip 17,29) -> 86,42 kB (gzip 18,92), soit +9,3 kB : variables, roles et classes de verite |
| E2E Playwright complets | 179 verts sur 180 (dont les 10 de `charte-responsive`, 9 captures `test-results/charte-*.png`) ; 1 echec preexistant sur `origin/main` (`base-vide.spec.ts:106` attend le texte « Aucune fiche saisie en attente de validation », absent de `src` sur `ac32ad4`, sans lien avec la charte) |

## 4. Restes

- Ecrans metier : gardent leurs teintes brutes (`bg-white`, `text-stone-*`, 142 `text-stone-400`, 57 tailles arbitraires) hors bouton principal ; migration module par module (doc 18 section 8, DS-5), puis regle de lint interdisant les teintes brutes hors `ui/`.
- Registre unique des statuts `src/lib/statuts.ts` (doc 18, 2.4) non cree : les tables de libelles restent dans les modules ; `annule` n'est pas encore utilise par `Puce` (le rouge historique reste `danger`).
- `Verite` et `BadgeVerite` crees mais pas encore poses dans les ecrans (`MentionTonnage`, km estimes) : lot suivant.
- `Planning/CarteObjectif.tsx` : barre de progression en degrade orange -> vert (decorative, sans texte) laissee.
- Mode sombre : activation et selecteur Systeme / Clair / Sombre apres la migration J1 (DS2) ; texte du bouton danger a revoir alors.
- `App.tsx`, `Layout/*` (hors couleurs), `menu.ts`, `routeur.ts` non touches (travail parallele sur les routes).

## 5. Decision proposee : D-202

**D-202 (proposee). Charte graphique par roles.** Les couleurs de l'interface sont des roles (variables CSS de `src/index.css`, classes Tailwind `fond`, `surface`, `texte-*`, `action`, `succes`, `attention`, `danger`, `info`, `controle`, `neutre`, `annule`, `verite-*`) ; le bouton principal est un fond plein `#ad4212` (5,89:1) ; les mentions de source sont en `#6e6762` (>= 5:1) ; l'orange est reserve aux actions et « attention » passe a l'ambre (KD-12) ; dix niveaux de verite visibles dont `estime`, toujours etiquete « non facturable » (KD-21) ; tout nouveau composant utilise les roles, et chaque paire texte / fond reste AA, verifiee par `charte.test.ts`. Le mode sombre est prepare et reste desactive jusqu'a la migration des ecrans J1.
