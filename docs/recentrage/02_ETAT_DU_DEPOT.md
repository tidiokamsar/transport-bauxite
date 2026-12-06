# 02 — État du dépôt (main, commit dc9c35a, 3 décembre 2026)

SIGTB n'a pas besoin de nouvelles fonctions : il a besoin d'enregistrer les décisions
récentes du propriétaire, de sortir la démonstration de la production et de faire
valider J1 par de vrais utilisateurs.

## Ampleur

| Élément | Constat |
| --- | --- |
| Historique | Environ 1 076 commits ; plus de 300 branches distantes, toutes fusionnées dans `main` |
| Décisions | D-001 à D-262 dans `docs/SIGTB_2.0_DECISIONS.md` |
| Base | 200 migrations ; PostGIS actif |
| Documentation | Plus de 100 fichiers dans `docs/`, dont 36 pour le plan directeur |
| Mobile | Android « SIGTB Terrain » 0.6 (`android/`) et PWA hors ligne |
| Production | https://sigtb.infranetgn.com, VPS partagé, Supabase auto-hébergé |

## Existant à réutiliser

| Domaine | Existant | Références |
| --- | --- | --- |
| Voyages et rotations | `avancer_voyage`, `trip_events`, `VoyageSuivant`, saisie des étapes | D-024, D-148, D-196 |
| Planification | `objectifs_production` versionnés, réalisation par shift | D-023 |
| Dispatch | Recommandation expliquée, `decider_affectation`, simulation | D-024, D-163 à D-165 |
| Shifts et postes | `PanneauShift`, `cloturer_shift`, `ChefPosteView`, Mon poste | D-240 |
| Pesée | Ticket CBG source, rectification tracée, net SIGTB de contrôle, OCR proposé | D-037, D-096, D-151, D-155, D-243 |
| Tare | Proposée, validée, figée par rotation | D-155 |
| Fiches | Moteur générique, catalogue, fiches par module, documents PDF serveur | D-104, D-144, D-170 à D-180 |
| Carburant | Livraisons CBG, réceptions, mouvements validés, citerne mobile, CMUP | D-034, D-041, D-237, D-238 |
| QR | Étiquettes engins et pneus, carburant par QR camion | D-219, D-233 |
| Maintenance | Immobilisations Neemba, demandes d'intervention | D-025, D-240 |
| Pneus | Cycle de vie complet | docs `SIGTB_TIRES_*` |
| GPS | PostGIS, `positions_gps`, `ingest_gps_data`, appareils et associations | D-152, D-156 |
| Géographie | Géorepérage, zones, plans de site, jumeau 2D, cycles et files | D-158, D-162, D-206, D-209 |
| Hors ligne | Synchronisation idempotente, file IndexedDB, saisies à corriger | D-103, D-154, D-198, D-205, D-210 |
| Interface | Charte par rôles, shell refait, table commune, mode sombre | D-202, D-222, D-252 |
| Navigation | Trois niveaux par rôle, Mon travail comme accueil | D-260 |
| Saisie rapide | Écran unique `/saisie-rapide` | D-262 |
| Pilotage | Tableaux de bord par rôle et par métier, rapports périodiques | D-223, D-251, D-253 |
| Standard module | Composants communs, catalogue `docs/catalogue/`, matrice de couverture | D-077 |

## Contradictions à corriger en R0

| Décision du propriétaire | Décisions en vigueur qui disent le contraire |
| --- | --- |
| Aucun chauffeur n'utilise l'application | D-157 (code chauffeur), D-213 (étapes déclarées par le chauffeur), D-214 (« mode camion »), D-215 (espace chauffeur), D-216, D-218, D-232, D-236 |
| Localisation par les GPS embarqués | D-151 point A9 et D-190 point 3 (« GPS de la tablette, pas de boîtier ») ; D-212 et D-258 (note d'information du chauffeur) |
| Fiches HSEC 1 à 5 du client | Aucune trace dans le dépôt ; HSE classé « extension J4 » dans `CLAUDE.md` section 9 |
| Contrats hors menu | D-026 et D-032 : tarifs et contrôle des factures Neemba reposent sur le dossier contractuel (garder la donnée, masquer le menu) |

Documents également contradictoires : `docs/transformation-directrice-sigtb/30_TELEMATIQUE_ET_MOBILITE.md`,
`docs/SIGTB_GPS_ANDROID_SPEC.md`, le cahier des charges DARI HOLDING / Nimba.

## Risques constatés

1. **Démonstration en production** : 11 253 lignes d'exemple rechargées le 24 novembre
   (D-257) à côté des données réelles (1 engin, 21 voyages, 7 comptes).
2. **J1 non validé** : PV de recette préparé, non signé (D-208).
3. **Version de migration en double** : `20270113100000` utilisée par
   `admin_borne_licence` et `terrain_carburant_stock_pneus`.
4. **`CLAUDE.md` périmé** : Nimba (corrigé par D-199), « mobile absent »,
   « démonstration purgée ».
5. **Statuts périmés au registre** : plusieurs entrées « non fusionnée, non déployée »
   alors qu'elles sont fusionnées.
6. **Dérive de périmètre** : programme SIGTB ENTERPRISE (licences, multi-organisations,
   centre éditeur) ajouté le 28 novembre.
7. **Parcours papier** : `FicheDuPoste.tsx` et le contrôle avant départ imposent encore
   d'imprimer, remplir et ressaisir ; la fiche de pesée affiche « NaN » quand la tare
   manque.
