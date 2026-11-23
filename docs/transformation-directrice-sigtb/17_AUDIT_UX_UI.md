# 17. Audit UX et UI de l'interface reelle

Groupe A. Commit `ea79b53`, 2026-11-22. Audit par lecture du code (`src/components/ui`, `Layout`, ecrans) et mesures par grep. Aucune session navigateur ni test utilisateur pendant cet audit : les constats d'ergonomie vecue sont marques HYPOTHESE.

## 1. Synthese

| # | Constat | Gravite | Preuve | Recommandation |
|---|---|---|---|---|
| 1 | Bibliotheque de pages coherente et largement adoptee (D-090) : `PageListe` 32 ecrans, `PageDetail` 36, `PageFormulaire` 28, `PageAction` 36, `Historique` 35 | Positif | grep `<PageListe` etc. | CONSERVER, etendre |
| 2 | 10 modales metier restantes : 6 a convertir en pages adressables, 4 a retirer avec du code mort ou non repris | MOYENNE | section 3 | REFACTORISER |
| 3 | Etats vides et provenance generalises : `SansDonnees` dans 136 fichiers, `Provenance` (source, heure) | Positif | `ui/Panneau.tsx` | CONSERVER |
| 4 | Liste en cartes sous 640 px dans `PageListe` ; menu en tiroir sous 1024 px | Positif | `PageListe.tsx` l. 53, 175 ; `App.tsx` | CONSERVER |
| 5 | 15 confirmations et alertes natives (10 `window.confirm`, 1 `confirm`, 4 `alert` ; recompte de la relecture du 2026-11-23, 16 dans la premiere version), dont la signature d'un plan HSE et l'archivage d'un document | MOYENNE | section 6 | REMPLACER par `PageAction` |
| 6 | Texte tres petit frequent : `text-xs` 765 fois, `text-[11px]` 36, `text-[10px]` 21 ; cibles tactiles de 44 a 48 px rares (`h-11`/`h-12` : 11 occurrences) | HAUTE pour le terrain (tablette, gants, soleil) | grep | AMELIORER (echelle tactile pour les ecrans terrain) |
| 7 | Pas de mode sombre ni de theme haut contraste (`dark:` : 0) | FAIBLE | grep | AMELIORER, sous reserve de decision du proprietaire |
| 8 | PWA partielle : manifest avec une seule icone SVG, service worker coquille sans donnees | MOYENNE | `public/manifest.webmanifest`, `public/sw.js` | AMELIORER (icones PNG 192/512, `maskable`) |
| 9 | Huit points d'entree de pilotage et six ecrans carte : charge cognitive | MOYENNE | document 07, D1-D2 | FUSIONNER |

## 2. Composants communs (`src/components/ui/`)

| Composant | Role | Points forts | Ecarts |
|---|---|---|---|
| `routeur.ts` | adresse `#/<vue>/<id>/<action>` | retour navigateur, lien partageable, filtres dans l'adresse | aucune garde de droit |
| `PageListe.tsx` (15,7 Ko) | liste standard | recherche, filtres, tri, pagination, colonnes masquables, selection, actions groupees, export CSV, cartes sur telephone, etat dans l'adresse (`liste.ts`, teste) | pagination cote navigateur (document 25) ; aucune ecriture (actions par pages) |
| `PageDetail.tsx` (9,8 Ko) | fiche detaillee | onglets, historique, pieces jointes integrees | |
| `PageFormulaire.tsx` (5,6 Ko) | creation / modification pleine page | erreurs par champ, garde « modifie » | |
| `PageAction.tsx` (4,8 Ko) | action metier pleine page (motif) | | pas encore utilisee pour la signature HSE ni l'archivage des documents |
| `Fenetre.tsx` (10,2 Ko) | modale commune ; mode page via `FenetreEnPage` | focus initial et piege (`FOCUSABLES`), Echap (pile), plein ecran moins 16 px sur telephone, blocage pendant l'envoi | le mode page sans route laisse l'action non adressable (Dispatch shift) |
| `Panneau.tsx` | conteneur, `SansDonnees`, `Provenance`, `Puce` | provenance et heure visibles (regle 5) | |
| `Historique.tsx` | journal d'un objet | | |
| `PiecesJointes.tsx` (12,7 Ko) | depot et apercu de pieces | | apercu en superposition (acceptable) |
| `lecture.ts`, `evenements.ts`, `navigation.ts`, `referentiels.ts`, `pages.ts`, `LienVue.tsx` | aides | | |

Composants D-077 absents : `ImportWizard`, `CommentThread`, `AssignmentModal`, `BulkActionBar` (partiellement couvert par `actionsGroupees`), `ExportModal`, `DetailDrawer` (0 fichier).

## 3. Modales et superpositions metier

Le proprietaire demande que les modales metier deviennent des pages dediees (cadre). Inventaire complet des fichiers qui ouvrent une `Fenetre` ou un `fixed inset-0`.

### 3.1 A convertir en pages adressables

| # | Fichier | Usage | Ecrit | Cible proposee | Classe |
|---|---|---|---|---|---|
| M1 | `src/components/Trips/NouveauVoyage.tsx` (ouverte par `TripsView.tsx` l. 304) | creation d'un voyage | `creer_voyage` | `#/trips/nouveau` (`PageFormulaire`) | REFACTORISER |
| M2 | `src/components/Settings/UserModal.tsx` (22 Ko, ouverte par `AdminSettingsView.tsx` l. 407) | creation et modification de compte, site, droits | Edge `admin-utilisateurs`, `profiles` (direct) | `#/settings/comptes/nouveau`, `#/settings/comptes/<id>/modifier` | REFACTORISER |
| M3 | `src/components/Settings/AdminSettingsView.tsx` l. 374 | desactivation / reactivation d'un compte (motif) | `desactiver_compte`, `reactiver_compte` | `#/settings/comptes/<id>/desactiver` (`PageAction`) | REFACTORISER |
| M4 | `src/components/Contrats/ComitesView.tsx` l. 100 | creation et modification d'un comite | `comites_contrat` (direct) | `#/comites/nouveau`, `#/comites/<id>/modifier` + fonction serveur | REFACTORISER |
| M5 | `src/components/Documents/VehicleDocumentModal.tsx` (ouverte par `VehicleDocumentsView.tsx` l. 121) | creation et modification d'un document d'engin | `vehicle_documents` (direct) | page de l'engin, onglet pieces jointes avec echeance | FUSIONNER |
| M6 | `src/components/Dispatch/FenetresShift.tsx` (`FenetreEtatShift`, `FenetreClotureShift`, `FenetrePreparationShift`), rendues en mode page par `PanneauShift.tsx` l. 79-94 | planifier, preparer, cloturer un shift | `planifier_poste`, `confirmer_plan_shift`, `cloturer_shift` | deja en mode page mais pilote par un etat local : donner une route `#/dispatch/shift/<action>` | AMELIORER |

`FenetreDecision.tsx` et `FenetreSuspension.tsx` sont deja rendues en page et adressables par `DispatchView.tsx` l. 401-427 : CONSERVER.

### 3.2 A retirer avec leur ecran

| # | Fichier | Raison | Classe |
|---|---|---|---|
| M7 | `src/components/HR/PayrollModal.tsx` (20 Ko) | ecran paie non repris, fonction retiree, ecritures directes | ABANDONNER |
| M8 | `src/components/HR/PayrollDetailsModal.tsx` (21,5 Ko) | idem, `alert("... a implementer")` l. 100 | ABANDONNER |
| M9 | `src/components/Tracking/VehicleDetailModal.tsx` (45 Ko) | jamais importe | ABANDONNER |
| M10 | `src/components/Tracking/LiveMapView.tsx` l. 784 (fenetre de detail) | jamais importe | ABANDONNER |

### 3.3 Superpositions acceptables (non metier ou apercu)

| Fichier | Usage | Avis |
|---|---|---|
| `Search/GlobalSearchModal.tsx` | recherche globale | CONSERVER |
| `Layout/DeconnexionDialog.tsx` | confirmation de deconnexion | CONSERVER |
| `ui/PiecesJointes.tsx` l. 230 | apercu d'une piece | CONSERVER |
| `Fiches/socle/ApercuFeuilles.tsx` | apercu avant impression ; deja en `pleinePage` pour 7 appelants (plus `FicheImprimable` selon son parametre), en superposition pour `DispatchView` l. 687, `FichesVoyage` l. 53, `PeseeFichesKogon` l. 200, `LienFiche` l. 51, `ImprimerFicheEngin` l. 61 | AMELIORER : `pleinePage` partout |
| `Documents/DocumentImprimable.tsx` | apercu navigateur d'un document | FUSIONNER avec le PDF serveur (document 07, D4) |
| `Fiches/socle/LienFiche.tsx` l. 56 | origine d'une fiche (qui a imprime, saisi, valide) | AMELIORER : panneau lateral ou onglet de la fiche `#/fiches/<id>?onglet=origine` |

## 4. Tableaux, formulaires, etats

| Sujet | Constat | Preuve | Recommandation |
|---|---|---|---|
| Tableaux | 105 `<table>` ; 83 conteneurs `overflow-x-auto` ; les tableaux hors `PageListe` ne passent pas en cartes sur telephone | grep | REFACTORISER vers `PageListe` ou cartes |
| Formulaires | 526 `<input>`, 367 `<label>`, 6 `htmlFor` : la plupart des libelles enveloppent le champ (implicite, valide) ; formulaires en ligne dans 5 ecrans de liste | grep ; document 07, U2 | REFACTORISER en `PageFormulaire` |
| Saisie generique | champs « identifiant » et « JSON » dans `Fiches/SaisieMetier.tsx` l. 49-85 | fichier | REMPLACER (moteur generique D-170) |
| Etats vides | `SansDonnees` (136 fichiers), lien vers le parametrage manquant (D-078, `EVENEMENT_ALLER_A`) | `App.tsx` | CONSERVER |
| Chargement | `LoadingFallback` global (Suspense) ; `animate-spin` dans 22 fichiers ; `PageListe` affiche un etat `lignes === null` | `App.tsx`, `PageListe.tsx` l. 169 | CONSERVER ; squelettes pour les tableaux de bord (AMELIORER) |
| Erreurs | message serveur traduit (`messageServeur`) ; `ErrorBoundary` global ; lecture en erreur affichee par panneau (`resultat<T>()` du tableau de bord) | `ErrorBoundary/`, `DashboardView.tsx` | CONSERVER |
| Fraicheur | `Provenance` avec source et heure ; position ancienne distinguee dans les ecrans GPS (D-156) ; carte du tableau de bord sur table non reprise | `ui/Panneau.tsx`, `DashboardView.tsx` l. 198 | CORRIGER la carte |
| Troncature | lectures plafonnees a 1 000 lignes sans message (`StockView` l. 99, `DashboardView` l. 199, `PeseeFichesKogon` l. 48) ; seul `OperationsView` l. 201 l'annonce | grep `limit(1000)` | AMELIORER (annoncer, paginer) |

## 5. Coherence visuelle et responsive

| Sujet | Constat | Preuve |
|---|---|---|
| Charte | palette `orange` SIGTB et `bauxite` (D-018), neutres pierre, couleurs semantiques Tailwind standard | `tailwind.config.js` |
| Couleurs arbitraires | 12 valeurs hexadecimales en classes (`bg-[#1a1411]`...) hors palette | grep `\[#` |
| Typographie | densite elevee (`text-xs` 765) adaptee au bureau, peu au terrain (HYPOTHESE : lecture difficile en plein soleil sur tablette) | grep |
| Points de rupture | `sm:` 276, `lg:` 81, `md:` 28 : conception surtout telephone puis grand ecran, peu de mise en page tablette dediee | grep |
| Mode sombre | absent (`dark:` 0) ; l'icone soleil/lune de la barre est l'indicateur de shift jour/nuit (`TopBar.tsx` l. 131), pas un theme | grep, `TopBar.tsx` |
| Icones | `lucide-react` partout, coherent | `package.json` |
| Langue | interface en francais ; `LanguageContext` + `translations.ts` (14 Ko) ; selecteur `Language/LanguageSelector.tsx` jamais importe | detection des imports |

## 6. Accessibilite

| Sujet | Constat | Preuve | Recommandation |
|---|---|---|---|
| Attributs ARIA | 527 `aria-*`, 338 `role=` | grep | CONSERVER |
| Modale | focus initial, piege, Echap, `aria-label` | `Fenetre.tsx` l. 24, 87-94 | CONSERVER |
| Images | 6 `<img>`, 2 sans `alt` | grep | CORRIGER |
| Confirmations natives | `window.confirm` / `alert` (16) : `Auth/SecuriteCompte.tsx` l. 62, 71 ; `Documents/VehicleDocumentsView.tsx` l. 55 ; `Drivers/HabilitationsView.tsx` l. 68 ; `HR/PayrollDetailsModal.tsx` l. 97, 100 ; `HR/PayrollModal.tsx` l. 150 ; `Hse/ControlesDepartView.tsx` l. 83 ; `Hse/HsePreventionView.tsx` l. 233 (signature d'un plan) | grep | REMPLACER par `PageAction` avec motif (sauf securite du compte) |
| Cibles tactiles | peu de hauteurs >= 44 px explicites | grep `h-11`, `h-12` | AMELIORER pour les ecrans terrain |
| Contraste | non mesure (aucun outil execute) | | A TESTER (axe ou Lighthouse sur la recette) |

## 7. PWA et hors ligne

| Element | Constat | Preuve | Statut |
|---|---|---|---|
| Manifest | `name`, `short_name`, `start_url`, `display: standalone`, couleurs ; une icone SVG `sizes: any` | `public/manifest.webmanifest` ; lien dans `index.html` | PARTIELLEMENT IMPLEMENTE (Android exige des PNG 192 et 512 pour l'installation fiable : HYPOTHESE a verifier sur l'appareil) |
| Service worker | coquille : `/` reseau d'abord, `/assets/` en cache ; jamais `/rest`, `/auth`, `/storage`, `/functions`, `/realtime` | `public/sw.js` ; enregistre en production (`main.tsx` l. 16-22) | EXISTANT ET FONCTIONNEL (perimetre volontairement limite, D-154) |
| Saisie hors ligne web | file `lib/offline.ts` vers `synchroniser_saisies_mobile`, indicateur `Offline/OfflineIndicator` | T75 | A TESTER |
| Plugin PWA Vite | aucun (`vite.config.ts` ne declare que `@vitejs/plugin-react`) | `vite.config.ts` | sans objet |
| Application terrain | Android natif (`android/`) prevu pour les chauffeurs (D-153, D-157) | | A TESTER |

## 8. Recommandations UX

| # | Recommandation | Classe |
|---|---|---|
| X1 | Convertir M1 a M5 en pages adressables, donner une route aux fenetres de shift (M6) | REFACTORISER |
| X2 | Retirer M7 a M10 avec leurs ecrans | ABANDONNER |
| X3 | `ApercuFeuilles` toujours en pleine page ; origine de fiche en onglet | AMELIORER |
| X4 | Remplacer les `window.confirm` metier par `PageAction` | REMPLACER |
| X5 | Echelle « terrain » : texte de base 16 px, cibles 48 px, contraste eleve pour les ecrans Postes, Voyages, Pesee, Carburant | AMELIORER |
| X6 | Un Command Center a onglets a la place des huit points d'entree de pilotage | FUSIONNER |
| X7 | Icones PWA PNG 192/512 et `maskable` | AMELIORER |
| X8 | Annoncer toute troncature et paginer cote serveur | AMELIORER |
| X9 | Garde de route : page « acces refuse » plutot qu'un ecran vide | CREER |

## 9. Points incertains

- Aucune observation sur appareil reel : lisibilite au soleil, usage avec gants et temps de saisie sont des HYPOTHESES a verifier en recette J1.
- Le contraste des couleurs de la charte n'a pas ete mesure.
