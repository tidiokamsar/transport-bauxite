# Guide du dispatcher : ressources et recommandations

Public : chef d'exploitation (`operations_manager`) et chef de parc (`fleet_manager`), qui portent le dispatch (D-161). État décrit : `origin/main` `2434ff5` (2026-11-22), décisions D-163 et D-164. Rédigé à partir de `src/components/Dispatch/PanneauRecommandations.tsx`, `RessourcesDispatch.tsx` et `DispatchView.tsx`. Spécification : `docs/SIGTB_DISPATCH_ENGINE_SPEC.md`. Décision : D-166. Le parcours d'affectation existant est décrit dans `docs/guides/guide-exploitation.md`.

**Le système recommande, le dispatcher décide.** Aucune affectation n'est faite sans votre geste ; `affecter_voyage` et `decider_affectation` gardent tous leurs contrôles.

## 1. Onglet Ressources

**Dispatch**, choisir la date, le site et le shift, onglet **Ressources** (`ressources_dispatch`). Sections, chacune avec sa source :

- camions par état : immobilisé, indisponible, en rotation, affecté, disponible ; dernière position qualifiée et sa fraîcheur, seulement si vous lisez les positions (D-151) ;
- chauffeurs : indisponible, non habilité, en rotation, affecté, disponible ;
- **Chargeuses, pelles et files** (voyages au chargement) ;
- **Points de chargement et destinations** (distance de référence, fermeture, camions en route) ;
- **Routes fermées et dossiers ouverts** (référentiel géographique, centre de contrôle) ;
- **Objectif du shift** et réalisé (Planification).

Une section vide l'annonce (« Aucun objectif saisi », « Aucun point de chargement au référentiel du site ») : rien n'est supposé.

## 2. Onglet Recommandations

Bouton **Recalculer** (`recommander_affectations`). Pour chaque voyage préparé (brouillon ou planifié, non suspendu), ordonné par priorité (objectif non atteint, saturation de la destination) :

- camion, chauffeur, engin, point de chargement, destination, temps estimé et sa source (temps de cycle mesuré, sinon « inconnu ») ;
- **Explication** : contraintes vérifiées, critères pondérés favorables, défavorables et non évalués, **Alternatives classées** ;
- bloc **Camions écartés (contraintes bloquantes)** : site fermé, camion inactif, immobilisé, en rotation, capacité absente ; chauffeur inactif, permis expiré, non habilité, déjà engagé ;
- bloc **Voyages sans recommandation**.

Un critère sans donnée est « non évalué », jamais supposé. Le camion le plus proche n'est pas retenu d'office.

## 3. Décider

- **Accepter** : affecte le voyage avec les ressources proposées, par `affecter_voyage` (mêmes contrôles qu'une affectation manuelle). Si la tare n'est pas validée, un motif de dérogation est demandé.
- **Écarter** : motif obligatoire ; la recommandation est close « écartée ».
- Affecter autrement par le parcours habituel : la recommandation est suivie automatiquement « divergente », avec l'écart et le motif.

Chaque recommandation est journalisée (`recommandations_dispatch` : proposée, acceptée, divergente, écartée, périmée ; contenu immuable). `bilan_recommandations` compare recommandations et décisions humaines (critère de sortie du lot 14).

## 4. Réglages (choix du propriétaire, D-164)

| Réglage | Valeur |
|---|---|
| Contrat applicable | Non bloquant (`contrat_exige` = 0) : critère défavorable affiché ; à repasser bloquant quand les contrats seront saisis |
| Poids des critères | Disponibilité 25, approche 20, capacité 15, tare validée 10, continuité du chauffeur 15, documents 15 |
| Priorité du besoin | Objectif 60, saturation 40 |

Modifiables par l'administrateur ou le droit `settings`, avec motif et journal (`definir_parametre_recommandation`).

## 5. Limites connues

- Le texte d'aide du panneau dit encore les poids « proposés par défaut, à confirmer par le propriétaire » alors que D-164 les a confirmés (libellé d'écran à mettre à jour, hors de ce lot documentaire).
- L'approche GPS n'est évaluée que pour un camion ayant une position qualifiée récente ; sans tablette réelle, ce critère reste « non évalué » ou repose sur la distance de référence.
- Niveaux 3 et 4 (réaffectation dynamique, dispatch automatique) non commencés (déclencheur D-150).
