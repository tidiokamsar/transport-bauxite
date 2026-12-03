# SIGTB — Matrice des accès par rôle (décision architecte D-260, appliquée en production le 2026-12-03)

Principes : un rôle voit strictement son métier ; la lecture d'un module ouvre ses écrans ; l'écriture fine reste gérée par les droits par utilisateur (D-036) et les fonctions serveur ; « Ma licence » est réservé à l'éditeur ; les paramètres sont réservés à l'administration.

| Rôle | Modules en lecture | Onze du Tableau de bord | Espace Mon travail |
|---|---|---|---|
| **admin** (tidiane) | tout, y compris settings et Publisher Center | tous les onglets | tous les espaces |
| **director** (dg@) | 16 modules : production, flotte, finance complète, RH, GPS — hors settings | tous les onglets (direction) | tous les espaces métier |
| **manager** | comme director | idem | idem |
| **contract_manager** (bah@) | contracts, invoices, costs, reports, trips (consultation pesée/km), dashboard | **Finances seulement** | **Finance seulement** |
| **accountant** | invoices, costs, reports, trips, dashboard | **Finances seulement** | **Finance seulement** |
| **operations_manager** (chef.exploitation@) | planning, trips, vehicles, drivers, fuel, maintenance, stock, reports, GPS (suivi + géorepérage), dashboard | Exploitation, Dispatch, Production, HSE, Supervision, Carburant, Stocks | Production, Dispatch, Chef de poste |
| **fleet_manager** (chef.parc@) | vehicles, drivers, maintenance, fuel, stock, planning, reports, GPS, dashboard | Chef de parc, Carburant, Pneumatiques, Stocks, Maintenance | Parc, Pneus |
| **maintenance_chief** (chef.maintenance@) | maintenance, vehicles, stock, dashboard | Maintenance, Pneumatiques, Stocks | Maintenance |
| **logistician** (logisticien@) | fuel, stock, purchases, trips, vehicles, drivers, maintenance, reports, GPS, dashboard | Carburant, Stocks, Achats | Carburant, Magasin |
| **dispatcher** | planning, trips, vehicles, drivers, reports, GPS, dashboard | Dispatch, Exploitation | Dispatch |
| **mechanic** | maintenance, vehicles, stock, dashboard | Maintenance, Stocks | Maintenance |
| **driver** | dashboard seulement (son outil terrain est l'application Android) | — | — |

Retraits transverses pour tous les rôles clients : client_portal, ai_analytics, iot, esg (hors périmètre commercial) et settings (réservé à l'administration).

Réserve : la matrice est la configuration PAR DÉFAUT du rôle ; les droits individuels (écran Administration > Utilisateurs, D-036) priment dans les deux sens — le cas BAH (retraits explicites) en est l'exemple.

Source : migration 20270114110000_matrice_roles_metier.sql, appliquée en production (vérifiée par requête) et sur la recette.
