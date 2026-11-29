# SIGTB — Grille tarifaire (validée par le propriétaire le 2026-11-29, prix = proposition divisée par 2)

Grille validée. Fondée sur : la composition réelle des formules (vérifiée en production), les volumes du jeu de démonstration (1 client = ~10 000 t/mois, ~12 camions, ~700 voyages/mois), et les prix pratiqués par les SaaS de gestion de flotte/mines sur le marché ouest-africain (ordres de grandeur : 30-80 $/véhicule/mois pour un suivi de flotte simple ; 500-2 000 $/mois pour un TMS minier complet).

Devise de facturation recommandée : **USD** (stable, référence du secteur minier) ; paiement en GNF possible au cours du jour. Hors taxes.

---

## Les 5 formules

| Formule | Cible | Prix proposé | Limite utilisateurs | Limite véhicules | Limite sites | Modules |
|---|---|---|---|---|---|---|
| **DEMO** | Prospect, auto-évaluation | **Gratuit** (30 jours, non renouvelable) | 3 | 5 | 1 | dashboard, trips, reports (données d'exemple seulement) |
| **ESSENTIAL** | Transporteur 1-10 camions, 1 site | **225 USD / mois** | 10 | 10 | 1 | la chaîne de la recette : planning, dispatch/voyages/km/pesée, véhicules, chauffeurs, rapports |
| **PROFESSIONAL** | Exploitant 10-40 camions, 1-3 sites | **450 USD / mois** | 25 | 40 | 3 | + maintenance, carburant (CMUP), stocks, achats |
| **ENTERPRISE** | Mine ou grand transporteur multi-sites | **900 USD / mois** | 60 | 120 | 10 | + contrats/finance complète, RH-HSE, GPS (suivi, intelligence, historique, géorepérage) |
| **DEDICATED** | Client exigeant infrastructure dédiée | **1 750 USD / mois** + setup 2 500 USD | illimité | illimité | illimité | = ENTERPRISE sur VPS dédié, sauvegardes hors site incluses |

## Options (additionnelles, même grille pour toutes les formules)

| Option | Prix proposé | Note |
|---|---|---|
| Utilisateur supplémentaire | 7,5 USD / mois | au-delà de la limite de la formule |
| Véhicule supplémentaire | 6 USD / mois | au-delà de la limite |
| Site supplémentaire | 25 USD / mois | au-delà de la limite |
| Tablette Android (application terrain) | incluse | limitée aux véhicules licenciés |
| Installation et formation initiale | 250 USD (une fois) | offert au-delà de 12 mois d'engagement |
| Engagement annuel | **-2 mois** (soit -16,7 %) | paiement annuel anticipé |
| Module IoT (capteurs réels, quand disponible) | 4 USD / capteur / mois | formule ENTERPRISE et DEDICATED seulement |

## Justification des paliers (montants initialement proposés, divisés par 2 sur décision du propriétaire)

- **ESSENTIAL à 225 USD** : couvre le besoin n°1 du marché (prouver chaque tonne facturée : planning → dispatch → voyage → pesée → rapport). Un transporteur qui livre 100 000 t/mois à 5 $/t y trouve son budget ramené à moins de 0,01 $/t : l'argument de vente central.
- **PROFESSIONAL à 450 USD** : ajoute la maîtrise des coûts (CMUP carburant, maintenance, pneus, stocks) — valeur démontrée : détection d'un écart de 4,05 M GNF sur une seule facture loueur (jeu de démo). Le ROI se joue sur une seule facture contrôlée.
- **ENTERPRISE à 900 USD** : ajoute la finance complète (facturation justifiée pièce par pièce, recouvrement, budgets) et le GPS qualifié. C'est la formule de référence pour un client du profil KOGON.
- **DEDICATED à 1 750 USD** : le prix couvre un VPS dédié + ses sauvegardes hors site + isolation renforcée ; coûts réels de l'éditeur ~800-1 200 USD/mois, marge saine.
- **DEMO gratuite** : outil commercial ; 30 jours, données d'exemple, non renouvelable, sans support.

## Règles de mise en œuvre (déjà supportées par le système)

1. Les limites (utilisateurs, véhicules, sites) sont portées par chaque **licence signée** : le dépassement se détecte à l'activation (moteur déjà en place).
2. Les prix ne se saisissent **pas dans le code** : ils vivront dans le catalogue éditeur (et dans le contrat signé du client). Un changement de grille ne touche jamais un client existant (règle contractuelle D-258/gabarits).
3. Période de grâce : 7 jours par défaut ; 30 jours pour les clients historiques (comme KOGON-001).

## Mise en oeuvre (validée, à appliquer)

1. Ajouter les colonnes `prix_mensuel_usd` et `setup_usd` au catalogue (migration additive) et les saisir pour les 5 formules — visible dans le Publisher Center.
2. Ajouter la grille dans le gabarit commercial « Conditions de renouvellement » (Annexe prix).
3. Générer la page tarifs publique (optionnelle, si vous voulez vendre en ligne).
