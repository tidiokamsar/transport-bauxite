# 21. Specifications responsive

Groupe E. Base : commit `ea79b53`. Principe : chaque format a ses parcours et ses priorites d'information ; on ne retrecit pas l'ecran desktop.

## 1. Constat

| Element | Etat constate | Preuve | Statut |
|---|---|---|---|
| Menu | Tiroir sous 1024 px, statique au-dessus | `Layout/Sidebar.tsx`, `App.tsx` (`lg:hidden`) | EXISTANT ET FONCTIONNEL |
| Listes | Cartes sous 640 px (`useEcranEtroit`, `(max-width: 639px)`) | `ui/PageListe.tsx` l. 52-63 | EXISTANT ET FONCTIONNEL (champs des cartes non priorises) |
| Regles telephone globales | Champs 16 px, cibles 40 px, tableaux hors conteneur defilants | `src/index.css` (`@media (max-width: 639px)`) | EXISTANT ET FONCTIONNEL (filet de securite, pas une conception) |
| Fenetres | Plein ecran moins 16 px sur telephone | `ui/Fenetre.tsx` | EXISTANT ET FONCTIONNEL |
| Indicateur hors ligne | Bouton fixe en bas a droite, `z-50`, au-dessus du contenu | `Offline/OfflineIndicator.tsx` | A REFACTORISER (masque le bouton principal des pieds de formulaire sur telephone) |
| Console dispatch, Command Center, cartes | Pas de disposition propre a la tablette ni au telephone constatee | `Dispatch/DispatchView.tsx` (41 Ko) | A REFACTORISER |
| E2E par format | Non constate | `e2e/` | MANQUANT (A TESTER) |

## 2. Points de rupture

Points de rupture Tailwind par defaut, conserves (aucune configuration a changer).

| Nom | Largeur | Appareil vise | Mise en page |
|---|---|---|---|
| base | < 640 px | Smartphone (portrait) | 1 colonne ; barre d'onglets basse ; en-tete compact ; listes en cartes |
| `sm` | >= 640 px | Smartphone paysage, petite tablette | 1 a 2 colonnes ; tableaux simples autorises |
| `md` | >= 768 px | Tablette portrait (terrain, atelier) | 2 colonnes ; tableaux avec colonnes prioritaires ; menu en tiroir |
| `lg` | >= 1024 px | Tablette paysage, portable | Menu lateral fixe (rail repliable) ; fiche + panneau lateral |
| `xl` | >= 1280 px | Desktop | 12 colonnes ; double panneau (liste + fiche) sur les ecrans de travail |
| `2xl` | >= 1536 px | Grand ecran, salle de controle | Command Center plein ecran, console dispatch a trois zones |

Hauteur : sous 600 px de haut (paysage telephone), l'en-tete se replie au defilement.

## 3. Priorites d'information par format

| Ecran | Desktop (>= 1280) | Tablette (768 a 1279) | Smartphone (< 640) |
|---|---|---|---|
| Mon travail | 6 blocs en grille 3 colonnes | 2 colonnes : alertes et validations a gauche, taches et echeances a droite | 1 colonne dans l'ordre : alertes, validations, taches ; indicateurs en carrousel horizontal ; actions rapides en barre basse |
| Command Center | Tuiles KPI, production horaire, carte, flux du jour, alertes, simultanes | Tuiles KPI (2 x 3), alertes, production ; carte sur onglet | KPI principaux (tonnage retenu et provisoire, voyages / plan, engins disponibles), alertes critiques ; le reste par lien |
| Console dispatch | Trois zones : voyages a affecter, ressources (camions, chauffeurs, engins), file et suivi | Deux zones (voyages, ressources), suivi en onglet | Lecture et action urgente seulement : voyages suspendus, reprendre ; affectation complete deconseillee (avertissement) |
| Liste | Tableau complet, colonnes configurables | Tableau avec colonnes prioritaires (`prioriteMobile` <= 2) | Cartes : reference, statut, 3 champs prioritaires, action principale |
| Fiche | En-tete de synthese + onglets + panneau lateral (relations, chronologie) | En-tete + onglets ; panneau lateral sous les onglets | En-tete compact (reference, statut, 2 faits), actions dans une barre basse collante, onglets defilants |
| Formulaire | 2 colonnes, sections | 2 colonnes | 1 colonne, sections repliables, bouton principal collant en bas |
| Page d'action | Rappel de l'objet a gauche, decision a droite | Empile | Empile ; consequence au-dessus du bouton |
| Controle (comparaison) | Cote a cote | Cote a cote si >= 1024, sinon alternance par onglet « Saisi / Reference / Ecarts » | Ecarts seulement, puis detail par ligne |
| Carte | Grande, filtres a gauche | Pleine largeur, filtres en tiroir | Plein ecran, liste des camions en feuille basse glissante |
| Saisie de fiche (agent) | Grille de lignes au clavier | Une ligne a la fois, gros champs, scan | Non cible (avertissement : utiliser une tablette ou un poste) |

## 4. Tableaux en cartes

Regles pour `PageListe` (extension de l'existant) :

1. Chaque `ColonneListe` declare `prioriteMobile` : 0 (toujours, reference), 1 (statut), 2 et 3 (champs de carte), absent (masque sur telephone, visible dans la fiche).
2. Carte : ligne 1 reference (`font-mono`) et badge de statut ; lignes 2 a 4 libelle et valeur des priorites 2 et 3 ; a droite, chevron d'ouverture ; action principale de la ligne en bouton plein largeur seulement si elle existe (ex. « Saisir » sur une fiche retournee).
3. Tri et filtres : bouton « Filtrer et trier » ouvrant une feuille basse (pas une modale centree) avec les memes filtres que le desktop ; nombre de filtres actifs dans le libelle.
4. Selection multiple : appui long sur une carte ; barre d'actions groupees en bas.
5. Pagination : « Charger 25 de plus » au bas de la liste (pas de numeros de page) ; l'etat reste dans l'adresse.
6. Export : masque sur telephone (le fichier CSV n'est pas exploitable sur ce format).

```
+--------------------------------------+
| VYG-EXEMPLE-001        [ En route ]  |
| Camion   CAM-EXEMPLE                 |
| Chauffeur  NOM EXEMPLE               |
| Depart   07:42                    >  |
+--------------------------------------+
```

## 5. Navigation par format

| Format | Navigation |
|---|---|
| Desktop | Menu lateral fixe (rail repliable >= 1280), en-tete complet, raccourcis clavier |
| Tablette | Menu en tiroir (actuel) ; en-tete avec recherche en icone ; fil d'Ariane reduit au parent |
| Smartphone | Barre d'onglets basse a 5 entrees : Mon travail, Validations (compteur), Rechercher, Alertes (compteur), Menu (ouvre le tiroir complet) ; en-tete : retour, titre, une action |

La barre basse respecte la zone de securite (`env(safe-area-inset-bottom)`) en mode installe (PWA). L'indicateur hors ligne quitte le coin inferieur droit pour l'en-tete (pastille) sur tous les formats.

## 6. Interactions tactiles

- Cibles 40 px partout, 48 px sur ecrans terrain ; espacement de 8 px entre cibles.
- Pas d'information accessible seulement au survol : l'infobulle de `Verite` s'ouvre au toucher.
- Glisser n'est jamais le seul moyen d'agir (toujours un bouton equivalent).
- Champs numeriques : `inputmode="decimal"` (virgule francaise acceptee et convertie) ; dates : selecteur natif.
- Scan : bouton camera a cote des champs de code-barres sur tablette et telephone ; la saisie manuelle reste possible.

## 7. Performances par format

Contexte : reseau mobile de qualite variable sur site minier (hypothese a confirmer par mesure au pilote).

| Exigence | Valeur cible | Moyen |
|---|---|---|
| Premier affichage de la coquille (cache) | < 2 s sur tablette milieu de gamme | Service worker (doc 22), code par route (`lazy`, actuel) |
| Poids d'une route (JS compresse) | < 150 Ko hors bibliotheques communes | Decoupage par route ; Leaflet charge seulement sur les pages carte |
| Liste | Pagination serveur au-dela de 500 lignes | Aujourd'hui `PageListe` pagine cote client : a revoir pour voyages, positions, journal |
| Images | Photos compressees avant envoi (Android : 1 600 px, JPEG 75, D-153) ; meme regle pour la PWA | Canvas natif, sans dependance |

## 8. Tests

- Playwright : trois profils de fenetre par parcours de jalon (390 x 844, 820 x 1180, 1440 x 900) ; captures comparees au lot design system.
- Recette sur materiel reel : une tablette terrain et un smartphone Android d'entree de gamme (modeles a fournir par le proprietaire, comme pour D-153).

## 9. Decisions a demander au proprietaire

| N° | Question | Option par defaut | Consequence |
|---|---|---|---|
| RS1 | L'affectation complete du dispatch sur smartphone est-elle exclue (lecture et reprise seulement) ? | Exclue | Moins de risque d'erreur ; le dispatcher travaille sur poste ou tablette |
| RS2 | Fournir un ecran mural pour le Command Center en salle de controle ? | Pas d'achat impose ; page concue pour >= 1536 px | Mode « salle de controle » plein ecran sans menu |
