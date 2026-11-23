# 04. Analyse des ecarts

Consolidation par la coordination (2026-11-23) des constats des groupes A a F. Chaque ligne renvoie au document qui porte la preuve. Gravite : HAUTE (bloque J1 ou fausse une donnee financiere), MOYENNE (degrade l'usage ou la tracabilite), FAIBLE.

## 1. Lecture d'ensemble

Le socle serveur est solide (doc 01 : chaque table et fonction appelee par un ecran existe ; cycle du voyage, fiches en quatre gestes, documents, centre de controle). L'ecart avec les meilleures pratiques (doc 03) ne tient pas a un manque de modules. Il tient a **la coherence** (plusieurs portes pour une meme donnee, plusieurs formules pour un meme indicateur, plusieurs ecrans pour une meme fonction) et a **la finition du produit** (pages, navigation, performance, mobile, supervision).

```mermaid
quadrantChart
  title Ecarts par effort et valeur
  x-axis Effort faible --> Effort fort
  y-axis Valeur faible --> Valeur forte
  quadrant-1 Grands chantiers
  quadrant-2 A faire en premier
  quadrant-3 Opportunites
  quadrant-4 A reporter
  Une porte par donnee: [0.35, 0.92]
  Formule de tonnage unique: [0.2, 0.9]
  Pagination serveur: [0.3, 0.75]
  Ecritures par fonctions serveur: [0.65, 0.85]
  Centre de pilotage unique: [0.55, 0.7]
  Routes par pilier: [0.6, 0.6]
  Design system: [0.45, 0.55]
  Copie hors VPS: [0.15, 0.95]
  Telematique constructeur: [0.8, 0.35]
  Previsions: [0.9, 0.25]
```

## 2. Ecarts par domaine

| Domaine | Existant (preuve) | Pratique de reference (doc 03) | Cible | Ecart | Gravite | Lot (doc 33) |
|---|---|---|---|---|---|---|
| Tonnage | Deux formules : `v_realisation_objectifs` (tonnage du voyage) et `v_tonnage_voyages` (reconciliation puis releve CBG, ticket, releve) (doc 07 R-01) | Une table par fait, dedoublonnee, source etiquetee (Hexagon OP Fleet Analytics) | Une seule fonction de tonnage retenu (D-146, D-155) lue par tous les ecrans | Indicateurs contradictoires | HAUTE | T1 |
| Ticket CBG | Cinq portes de saisie (doc 07 R-05 ; doc 05 P05) | Ticket jamais ressaisi si un fichier existe (Weighman 8) | Une porte : import du releve CBG ou fiche FCBG ; rattachement direct = correction motivee | Ressaisie, doublons | HAUTE | T1 |
| Versions de tarif | `generer_facture` et `controler_facture_fournisseur` prennent la version en fin de periode ; `dossier_financier` celle a l'emission (doc 15 F-04) | Regle applicable a la date de l'operation | Ventilation par date d'operation ; avenant en cours de periode decoupe | Montant potentiellement faux | HAUTE | T1 |
| Controle Neemba | Compte les heures de marche, pas les heures productives eligibles (doc 12 R-10) | Rapprochement avec tolerance, motif, approbation par un autre role (Dynamics 365, Oracle OTM) | Heures productives obligatoires sur FP pour les engins factures a l'heure ; tolerance parametree | Controle non conforme a D-033 | HAUTE | T1 |
| Disponibilite | Disponibilite calendaire toutes causes (doc 12 R-05) | Disponibilite mecanique et operationnelle distinctes ; MTBF sur heures de marche | Causes d'arret classees technique / non technique ; base heures de poste | KPI faux | MOYENNE | T5 |
| Ecritures | 44 ecritures directes depuis le navigateur (doc 07 R-03 ; doc 31 S-4) | Toute ecriture metier par une regle serveur journalisee | Fonctions serveur pour contrats, tarifs, distances, engins, chauffeurs, sites, cuves, ordres | Tracabilite incomplete | HAUTE | T2 |
| Listes | Chargement complet, troncature silencieuse a 1 000 lignes (doc 07 R-04) | Pagination et filtres serveur | `.range()` et compte exact dans `PageListe` | Donnees manquantes sans avertissement | HAUTE | T2 |
| Pilotage | 8 points d'entree (doc 07 R-08) | Un centre de commande par role (MineStar Command, Wenco) | Un centre de pilotage a vues (Direction, operations, dispatch) et "Mon travail" | Dispersion | MOYENNE | T5 |
| Alertes | 3 canaux : `alerts`, `notifications`, `dossiers_controle` (doc 07 R-09 ; doc 27) | Un seuil cree une alerte, jamais une correction (SAP) | `dossiers_controle` file unique ; `notifications` canal de diffusion ; `alerts` gelee | Alertes perdues | MOYENNE | T5 |
| Validations | `mes_validations` ignore fiches, documents, distances, tares, ecarts (doc 05) | Boite unique de taches (Maximo) | Centre de taches couvrant toutes les files de validation | Valideurs sans file | HAUTE | T3 |
| Separation des taches | `valider_tare` sans controle proposant different du validateur (doc 14) | Approbation par une autre personne | Controle `separation_violee` sur la tare | Fraude possible | HAUTE | T0 |
| Facture CBG | Double signature du DG (`avancer_facture` puis document FACT-CBG) (doc 05) | Une signature, un circuit | Signature unique dans le circuit documentaire | Double geste | MOYENNE | T3 |
| Rotation | Etats administratifs deduits ; `CLOSED` manuel sans lien avec la facture (doc 05) | Fin de poste guidee, aucune rotation ouverte sans motif (DISPATCH) | Statut administratif calcule (8 etats) en vue ; cloture liee a la facture | Rotations orphelines | MOYENNE | T3 |
| GPS | Ecrans sur `vehicle_tracking` et `iot_gps_readings` abandonnees (docs 07, 27) | Une source de positions | `positions_gps` seule via `v_dernieres_positions` | Positions figees affichees | HAUTE | T0 |
| Paie | Ecran actif sur fonction retiree (doc 07 R-06) | Hors metier transport | Retrait du menu, mention "non repris" | Ecran casse | MOYENNE | T0 |
| Navigation | Routeur maison a fragments, adresses plates et anglaises (doc 20) | Routes profondes stables | Table de routes par pilier, gardes de droits, redirections | Pas de garde, liens peu lisibles | MOYENNE | T4 |
| Pages | 14 fichiers a fenetre `<Fenetre*` (doc 20), dont 10 modales metier (doc 17 : 6 a convertir, 4 a retirer) ; 10 `window.confirm` effectifs, 1 `confirm` et 4 `alert` (recompte de la relecture du 2026-11-23 ; les autres occurrences de `window.confirm` sont des commentaires) | Operation complexe = page | Pages dediees, confirmations normalisees | Decision du proprietaire non appliquee partout | MOYENNE | T4 |
| Performance | Bundle initial 607 kB, Leaflet charge au demarrage (doc 25) | Chargement differe | Cartes et vues lourdes en chargement differe ; cible inferieure a 250 kB initial | Lenteur sur reseau faible | HAUTE | T2 |
| Design | Couleurs en dur, contrastes insuffisants (doc 18) | Tokens et roles semantiques | Variables CSS, niveaux de verite visibles, mode sombre prepare | Incoherences | MOYENNE | T4 |
| PWA | Service worker maison partiel, `localStorage` (doc 22) | Liste explicite de l'hors ligne (Maximo Mobile) | Precache versionne, IndexedDB, mise a jour proposee | Hors ligne fragile | MOYENNE | T6 |
| Android | Compile, 37 tests, jamais essaye sur tablette (doc 23) | Stocker et transmettre (Cat Edge) | Essai terrain, MDM, cartes hors ligne | Non utilisable | HAUTE pour le GPS | T6 |
| Cartographie | Tuiles OSM publiques en dur (doc 29) | Tuiles du site hebergees | Tuiles raster du site sur le Caddy existant | Hors ligne interdit par la politique OSMF | MOYENNE | T6 |
| Sauvegarde | Copie locale seulement (doc 31 S-1) | Copie hors site quotidienne | Cible fournie par le proprietaire | Perte totale possible | HAUTE | T0 (bloque proprietaire) |
| Tests | E2E sur API simulee ; rejeu complet refait le 2026-11-23 : 129 migrations sur 129, 81 fichiers pgTAP, 2 774 assertions vertes (`preuves/controles-2026-11-23.log`) ; restauration testee IDENTIQUE sur le serveur le 2026-11-22 a `b945616` (journal VPS), a refaire a `cb04383` | Parcours rejoue contre une vraie base | J1 et J2 rejoues en conteneur jetable | Etat "Teste" non prouve | HAUTE | T0 |
| Migrations | 50 migrations datees dans le futur ; application de tout fichier non passe quel que soit le rang (doc 26 R-ARCH-1) | Ordre strictement croissant | Horodatage au-dela du maximum present, controle d'ordre dans `appliquer-migrations.sh` | Ordre different entre production et rejeu | HAUTE | T0 |
| Couts | Aucune imputation par engin, rotation, contrat (doc 15) | Cout par actif et par unite produite | Imputation parametree ; reel, estime, budgete, contractuel distingues | J2 inatteignable | HAUTE pour J2 | T5 |
| Telematique | Ingestion carburant datee a la reception (doc 30) | Heure de capture, historique des associations | Correction au premier capteur (D-190) | Latent | FAIBLE | T7 |

## 3. Ecarts que l'etude ne comble pas

- Donnees metier manquantes (contrats, tarifs, tares validees, releve CBG, couts) : a saisir par le proprietaire (doc 15 section 7 ; `HYPOTHESES_ET_POINTS_A_CONFIRMER.md`).
- Recette par les acteurs reels : aucun PV n'existe, donc aucune fonctionnalite n'est VALIDE AVEC PREUVES.
