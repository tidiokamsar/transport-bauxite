# Lot T4, ecrans : decisions du Dispatch en pages d'action, couleurs des voyages, km et carburant qualifies (branche `transfo/t4-ecrans`)

Redige le 2026-11-23 (`date -u`), depuis `origin/main` = `0b93a5c`. Front seulement : aucune migration, aucune fonction serveur modifiee, aucun appel d'ecriture change (memes fonctions, memes parametres). Une lecture ajoutee : `v_distances_voyage` dans la fiche du voyage. Fusion et deploiement : non faits.
Fichiers partages (EXECUTION_STATE, DECISIONS, `docs/SIGTB_2.0_DECISIONS.md`, matrice, CLAUDE.md) non modifies : la decision proposee D-211 (section 5) est a y reporter a la fusion. Le numero D-208, d'abord reserve, a ete pris par une autre session : D-211 le remplace partout.

## 1. Perimetre et etat

| Point du mandat (T4_RESTES, section 4) | Etat | Preuve |
|---|---|---|
| (1) Decisions du Dispatch par le dialogue commun, motif, chargement, erreurs serveur | TESTE | `PageAction` (bibliotheque `ui/`, D-090) pour decision (modifier, refuser, reaffecter), suspension et reprise, planifier, ouvrir, demarrer, annuler, cloturer et preparer le shift ; `FenetreEnPage` retire de `ui/Fenetre.tsx` ; e2e `dispatch`, `dispatch-control-center` (dont un test de refus du serveur) |
| (2) Couleurs de Voyages et du detail du voyage | DEVELOPPE (rendu verifie par e2e, sans revue visuelle humaine) | 0 teinte brute dans `TripsView.tsx` et `DetailVoyage.tsx` ; idem dans les panneaux de la fiche (`VoyageSuivant`, `IncidentVoyage`, `DossierRotation`, `EcartsRotation`, `RapportsVoyages`) |
| (3) Badges de fiabilite km et carburant | TESTE | `veriteKilometrage`, `natureKmDossier`, `veriteCarburant`, `natureCarburantFiche` (`ui/niveauxVerite.ts`), composant `ValeurVerite` (`ui/Verite.tsx`), vitest `veriteKmCarburant.test.ts` (6 tests) ; ecrans section 2.3 |

Aucun etat « Deploye », « Utilisable » ni « Valide ».

## 2. Changements

### 2.1 Decisions du Dispatch (reste 1)

- `PageAction` recoit quatre options additives, sans effet sur les 20 ecrans qui l'utilisent deja : `versRetour` (Annuler, fil d'Ariane, « Retour » d'une action impossible et page ouverte apres succes, pour une action sans fiche propre), `motifInitial` (raison de la reaffectation proposee comme motif), `libelleMotif` (« Consignes », « Motif de clôture avec voyages non terminés ») et `modifie` (garde de sortie sur les champs propres a l'action).
- Decision (`FenetreDecision.tsx`) : motif obligatoire, envoi bloque sans camion ni chauffeur (sauf refus), refus en bouton danger ; controles avant affectation : etat « en cours » visible, erreur de lecture affichee avec le message du serveur (avant : texte fixe). Le voyage absent du shift, le droit manquant et la lecture en cours passent par les etats de `PageAction` (chargement, « Action impossible » avec retour) ; l'adresse ouverte directement remonte la page une fois les donnees lues (choix proposes et motif repris).
- Suspension et reprise (`FenetreSuspension.tsx`) : meme page, motif obligatoire, etat du voyage verifie (deja suspendu, rien a reprendre).
- Shift (`FenetresShift.tsx`, `PanneauShift.tsx`) : planifier et ouvrir (consignes facultatives), demarrer (sans motif), annuler (motif obligatoire, bouton danger), cloturer (consignes obligatoires ; motif exige seulement si des voyages ne sont pas termines, comme le serveur), preparer (assistant en 4 etapes dans la page ; confirmation a la derniere etape seulement). Une action hors des transitions permises par l'etat du shift, ou sans droit, ou apres une erreur de lecture, est refusee d'avance avec la raison.
- Tout refus du serveur s'affiche « Action refusée par le serveur : ... » dans la page, saisie conservee ; apres succes, message et retour a la sous-page d'origine.
- Correction au passage : « Camions disponibles » de la preparation affichait 0 quand le serveur ne renvoyait rien ; il affiche « sans données ».
- Noms de fichiers et de composants conserves (`FenetreDecision`, ...) pour ne pas casser les references des documents de catalogue ; ce sont desormais des pages d'action.
- Recolores dans les memes fichiers : onglets, boutons « Tout accepter » (vert 600 a 3,3:1 remplace par `bg-action`, 5,89:1), survols, indicateur de chargement.

### 2.2 Couleurs (reste 4, partie Voyages)

Meme correspondance que D-203 (`text-stone-900` -> `text-texte`, `700/600` -> `texte-2`, `500/400` -> `texte-3`, `bg-white` -> `bg-surface`, `bg-stone-50` -> `surface-2`, `border-stone-*` -> `bordure`, rouge -> `danger-*`, ambre -> `attention-*`, orange d'action -> `action*`, lien -> `text-lien`). Script de remplacement par mots entiers ; reprises manuelles pour les boutons pleins.

| Fichier | Classes remplacees |
|---|---|
| `Trips/TripsView.tsx` | 51 |
| `Operations/DetailVoyage.tsx` | 27 |
| `Trips/EcartsRotation.tsx` | 37 |
| `Trips/DossierRotation.tsx` | 25 |
| `Trips/IncidentVoyage.tsx` | 19 |
| `Trips/RapportsVoyages.tsx` | 17 |
| `Trips/VoyageSuivant.tsx` | 15 |
| Dispatch (`DispatchView`, `PanneauShift`, fenetres) et `KilometrageView` (2 boutons) | 13 environ |

Contrastes : uniquement des paires de tokens deja verifiees AA par `charte.test.ts` ; les boutons pleins verts et orange 600 (3,1 a 3,3:1) deviennent `bg-action` (5,89:1) ou `bg-danger` (6,47:1). Un avertissement de « Enchaîner le voyage suivant » qui utilisait l'orange 800 passe en `attention-texte`.

### 2.3 Kilometrage et carburant qualifies (reste 3, partie km et carburant)

| Niveau | Kilometrage | Carburant |
|---|---|---|
| valide « Validé » (facturable) | distance validee par une autre personne (`v_distances_voyage`, D-043) | ligne d'une fiche FC validee (ou archivee) |
| saisi « Mesuré, non validé » / « Non validé » | difference des releves de compteur du voyage | fiche FC saisie non validee |
| provisoire « Déclaré » | `trips.km_start` / `km_end` sans releve | saisie unitaire anterieure aux fiches |
| provisoire « Référence » | distance de reference du trajet (jamais facturee d'office) | |
| saisi « Origine non lue » | | fiche d'origine illisible (erreur) : jamais supposee validee |
| estime « Estimé, non facturable » | prevu pour GPS ou distance prevue (aucun ecran ne l'affiche ici) | |
| absent « Sans données » / « Non validé » | aucun releve exploitable ; aucune distance validee | aucun volume |

Ecrans : fiche du voyage (« Kilométrage mesuré » qualifie, nouveau champ « Kilométrage validé » lu dans `v_distances_voyage`), dossier de rotation (panneau kilometrage), Kilometrage (colonnes Mesuré, Référence, Validé), Distribution aux engins (colonne Litres, colonne masquable « Fiabilité », tuile « Litres distribués aux engins (validés) » : **les litres declares ou non valides ne sont plus additionnes**, ils sont indiques a part « Hors total »), fiche d'un plein (Litres). La nature d'un kilometrage se lit dans le texte `source` de `dossier_rotation` ; un texte inconnu donne « Sans données », jamais « Mesuré ».

## 3. Controles

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur |
| `bash scripts/ci-qualite.sh` | 0 erreur lint, **12 avertissements (baseline abaissee de 14 a 12)** : `exportToExcel` retire (jamais appele), `exportToCSV` type `object[]` ; 0 ecriture directe ; migrations conformes |
| `npx vitest run` | 86 fichiers, 552 tests : 550 reussis, 2 a faire, 0 echec (+6 : `veriteKmCarburant.test.ts`) |
| Playwright, ecrans touches (`E2E_PORT=5401`, `E2E_OUT_DIR=dist-e2e-t4e`) | `dispatch`, `dispatch-control-center`, `dispatch-voyages`, `voyages`, `kilometrage`, `fenetres`, `stocks-carburant`, `charte-responsive` : **40/40** (2,5 min) ; `flotte`, `analyses`, `rapports`, `t3-restes`, `mes-validations`, `base-vide` : **17/17** (1,5 min) |
| Migrations, pgTAP | aucune migration ; plage 20261218000000-099999 et tests 170-174 non utilises |

Specs adaptees : les decisions sont des formulaires nommes (`getByRole('form', { name })`) au lieu d'un `article`, libelle « Motif * » ; un test ajoute : refus du serveur affiche dans la page de decision, motif conserve.

## 4. Restes

1. Recommandations du Dispatch (`PanneauRecommandations`) : « Accepter » et « Écarter » restent des actions en ligne avec motif dans la liste (erreurs serveur affichees) ; les passer en page d'action exigerait de recalculer `recommander_affectations` a l'ouverture, qui journalise ses propositions : laisse en l'etat, a decider.
2. Kilometrage : saisie et correction des releves et validation de distance encore en panneau dans la page et `window.prompt` (correction d'un releve, desactivation d'une reference) : a passer en `PageAction`.
3. Carburant : badges poses sur la distribution et la fiche d'un plein seulement ; cuves, livraisons CBG, analyses et anomalies a qualifier (stock calcule, reception mesuree a la jauge, ecart d'inventaire). Le cout des distributions additionne encore toutes les lignes ayant un prix.
4. Couleurs : ecrans J2 (carburant, Neemba, couts) et le reste de `KilometrageView`, `PleinsView` ; regle de lint interdisant les teintes brutes hors `ui/` toujours absente.
5. Fusion `MentionTonnage` + `Provenance` en `MentionIndicateur`, immobilisations et pointages Neemba qualifies : non traites.
6. Revue visuelle humaine des ecrans recolores non faite (verification par e2e et par les tokens AA uniquement).

## 5. Decision proposee D-211 (a reporter dans les registres a la fusion)

**D-211 (proposee). Decisions du Dispatch en pages d'action ; kilometrage et carburant toujours qualifies.** Toute decision ou action du Dispatch (modifier, refuser, reaffecter, suspendre, reprendre, planifier, ouvrir, demarrer, annuler, cloturer, preparer un shift) passe par la page d'action commune `PageAction` : motif quand le serveur l'exige, action impossible expliquee d'avance, refus du serveur affiche tel quel, saisie conservee ; `FenetreEnPage` est retire. Une distance affichee porte son niveau : « Validé » (distance validee par une autre personne, seule retenue au controle des factures au km, D-043), « Mesuré, non validé » (releves de compteur), « Déclaré » (compteurs du voyage), « Référence » (jamais facturee d'office) ; un volume de carburant porte « Validé » (fiche FC validee), « Non validé », « Déclaré » (saisie unitaire) ou « Origine non lue » ; une absence est « Sans données », jamais 0. Les litres valides et les autres ne sont jamais additionnes. Retour arriere : revert de la PR (aucune donnee ni migration touchee).
