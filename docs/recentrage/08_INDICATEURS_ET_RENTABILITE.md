# 08 — Indicateurs et rentabilité

Règle générale : chaque indicateur affiche sa formule, sa source, sa période, son heure
de calcul et sa complétude (règle 5 de `CLAUDE.md`). Une donnée manquante donne
« incomplet » ou « non calculable », jamais un chiffre supposé. Une estimation est
étiquetée comme telle.

## Tarifs et coûts (écran « Tarifs et coûts »)

| Paramètre | Unité | Nature |
| --- | --- | --- |
| Tarif CBG | GNF par tonne admissible | Revenu |
| Bennes louées | GNF par kilomètre éligible | Coût |
| Chargeuses et pelle | GNF par heure éligible | Coût |
| Carburant CBG | GNF par litre, saisi à chaque livraison | Coût |
| Pneus, réparations, autres | Coût réel documenté | Coût |

Chaque valeur : montant, devise, unité, date d'effet, date de fin, engin ou catégorie si
justifié, justificatif, auteur, validateur. Le tarif applicable est figé sur chaque
opération ; une modification ne recalcule jamais le passé. L'écran écrit dans le
dossier contractuel existant (D-026, D-033).

## Formules

```
Revenu admis            = tonnes admissibles × tarif CBG applicable
Coût des bennes         = kilomètres éligibles × coût par km
Coût des engins         = heures éligibles × coût horaire
Coût du carburant       = litres attribuables × prix applicable par litre
Stock final (citerne)   = stock initial + entrées − sorties ± ajustements validés
Rotations nécessaires   = objectif en tonnes ÷ charge moyenne réelle validée
Manque à gagner         = (net CBG des tickets × tarif) − revenu admis, par motif
Production perdue (est.) = heures perdues × tonnes par heure × tarif
```

Distinctions obligatoires : revenu estimé, rapproché, admissible, facturé ; coûts
engagés et coûts affectés ; marge opérationnelle estimée avec sa fiabilité. Une
distance GPS n'est jamais facturable. Un litre distribué n'est jamais une seconde
dépense.

## Indicateurs de pilotage

- Production : objectif, net CBG, rapproché, admissible, rotations faites et en cours,
  tonnes par heure, taux d'atteinte.
- Temps : prise de poste → premier départ productif, temps de cycle, attentes par poste
  (chargement, dépôt CBG, ravitaillement), temps perdu au changement de shift.
- Disponibilité : bennes aptes, immobilisations (durée, cause, imputation), engins de
  chargement utilisés ou en attente.
- Charge utile : sous-charge et surcharge comparées à la capacité autorisée.
- Carburant : litres par tonne, par heure, par km ; écarts de jauge et de distribution.
- Pneus : coût au km, durée de vie, performance par marque.
- Coût par tonne et résultat opérationnel estimé.
- Pistes : état et dégradations enregistrés.

Axes d'analyse : camion, chauffeur, shift, jour, site, chargeuse, zone de chargement,
destination, responsable, période. Ne pas comparer des trajets non comparables
(distance, conditions).

## Questions auxquelles les tableaux de bord doivent répondre

1. Pourquoi ce quart est-il sous l'objectif ?
2. Quels camions ont le plus attendu au chargement ?
3. Quelle chargeuse cause le plus d'attente ?
4. Quel camion est immobilisé sans intervention terminée ?
5. Quelles rotations n'ont pas encore de ticket CBG ?
6. Quel est le coût de transport par tonne sur la période ?
7. Quelle part du tonnage reste en rapprochement ?
8. Combien de camions ne sont pas revenus en fin de shift ?

Chaque chiffre ouvre les données qui le composent.

## Équilibrage de la production

Signaler : chargeuse sans camion, trop de camions sur une chargeuse, attente anormale,
destination saturée, rotation trop longue, ressources sous-utilisées. Proposer une
réaffectation expliquée ; le dispatcher décide ; jamais au détriment d'une règle HSE.
S'appuyer sur les cycles et files (D-162) et la simulation (D-165).

## Situation de référence

Avant toute optimisation, mesurer sur une période réelle : heures récupérables, tonnes
supplémentaires possibles, coûts évitables. Les gains se mesurent ensuite contre cette
référence.
