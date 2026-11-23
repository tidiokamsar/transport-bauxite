# 05. Analyse des processus metier

Groupe C (processus). Etat de reference : `main` = `ea79b53`, production `cb04383`, 129 migrations (document 00). Sources : `docs/SIGTB_2.0_DECISIONS.md` (la decision la plus recente prevaut), specifications citees, fonctions serveur relues dans `supabase/migrations`, appels relus dans `src/components`. Aucune valeur chiffree n'est inventee : un delai, un seuil ou un tarif absent des decisions est ecrit « a fixer par le proprietaire ».

Conventions :
- **PROPOSITION** : evolution suggeree, non decidee ; la decision a demander est nommee.
- **HYPOTHESE** : point suppose, a confirmer.
- Les roles cites sont ceux de l'enum `user_role` (base de reference `20260903000000` + `contract_manager`, `20261110230000`) : `admin`, `director`, `operations_manager`, `contract_manager`, `fleet_manager`, `maintenance_chief`, `logistician`, `accountant`, `driver`. Neemba et CBG sont des acteurs externes sans compte (portails sur declencheur, CLAUDE.md section 9).
- Fonctions terrain sans role propre dans l'enum : chef de poste, agent de saisie, agent KOGON au pont, pompiste, magasinier, mecanicien. Leur rattachement est une HYPOTHESE (voir 06, section 1) et un arbitrage a demander.

## 0. Typologie des niveaux de verite d'une donnee

Une meme grandeur (tonnage, kilometres, heures, litres) passe par plusieurs niveaux. Le niveau n'est jamais promu sans la preuve du niveau suivant, et un niveau inferieur n'ecrase jamais un niveau superieur.

| Niveau | Definition | Ou il vit dans le modele (preuve) | Peut alimenter une facture ? |
|---|---|---|---|
| Planifiee | Intention : objectif, plan, voyage prevu | `objectifs_production` (versions, `definir_objectif`), `plans_shift` (append-only), `trips` a l'etat `DRAFT`/`PLANNED`, `besoin_shift` | Non |
| Declaree | Affirmation d'un acteur, sans preuve externe | `trip_events.origine = 'declare'` ; `evenements_operationnels` (tablette, D-159) ; lignes de fiches saisies non validees (`fiches_rotations_lignes`, `fiches_pesee_lignes`) ; `releves_terrain_kogon` (agent au pont, D-081, D-145) | Non |
| Estimee | Valeur calculee faute de mesure, etiquetee | km a vide `estimee_gps_non_facturable` (`cycles_rotations`, D-162) ; besoin du shift (hypothese de charge saisie, D-087) ; projections de `simulation_*` (D-165, mode PROPOSITION) ; tonnage « estimee » sans pont-bascule (modele de location 2.6, non code) | Jamais (D-033, D-043) |
| Mesuree | Mesure d'un instrument ou d'un tiers | `releves_compteur` (odometre, append-only), `pointages_engins` (horametre), `tickets_pesee_cbg` (brut, tare, net CBG), `positions_gps` qualifiees (D-156), `mouvements_carburant` (volume mesure a la reception) | Oui, apres validation |
| Importee | Mesure recue d'un tiers par fichier, conservee telle que recue | `releves_cbg`, `releves_cbg_lignes` (empreinte SHA-256, `importer_releve_cbg_v2`, D-081) | Oui, apres rapprochement |
| Controlee | Confrontee a des regles, ecarts listes sans correction | fiche `a_controler` (`controler_fiche`, `fiche_*_ecarts_socle`) ; `controles_voyage` ; `controler_facture_fournisseur` ; `verifications_evenements_voyage` (statut `verifie`) | Non, etape intermediaire |
| Rapprochee | Deux sources independantes confrontees | `rapprochements_pesee` (net CBG, net KOGON, net SIGTB, ecarts, classes ; ligne immuable, D-155) ; `ecarts_releve_cbg` ; `reconciliation_lignes` (tonnage_base, anomalies) | Oui, apres decision |
| Validee | Decision humaine d'une autre personne que l'auteur | fiche `validee` (`valider_fiche`, `separation_violee`) ; `distances_voyage` validee (`valider_distance_voyage`) ; `tare_references.statut` valide (`valider_tare`, administrateur) ; mouvement carburant decide ; `trips.etat = 'ACCEPTED'` | Oui |
| Eligible | Retenue par la regle contractuelle | ligne `facturable` (`decider_ligne_reconciliation`, D-148) ; km facturables = trajet charge + retour a vide si `contrat_tarifs.km_retour_vide_facturable` (D-043, D-142) ; heures de fiches FP validees (D-148 I3) ; `calculs_clauses` propose puis decide | Oui |
| Facturee | Portee sur une facture emise numerotee | `reconciliations.tonnage_facturable` fige a la cloture ; `facture_lignes` d'une facture `emise` (FAC-AAAA-NNNN) ; `factures_fournisseur` controlees cote cout | Definitif ; correction par avoir |

Regles transverses deja consignees : rien ne compte avant validation (D-138 point 6) ; la valeur CBG fait foi (D-096) ; une correction est un evenement trace (regle 4) ; une position ancienne n'est jamais montree comme en direct (regle 5).

PROPOSITION P-0 : exposer le niveau de verite comme attribut lisible de chaque valeur affichee (colonne `niveau` dans les vues de lecture `dossier_rotation`, `dossier_pesee`, `consolidation_production`) au lieu de le deduire de la table. Decision a demander : adopter ce vocabulaire de dix niveaux comme glossaire officiel (impact documentation et ecrans, pas de migration destructive).

### 0 bis. Correspondance entre les vocabulaires de verite (ajout de la relecture du 2026-11-23)

Quatre vocabulaires coexistent dans le dossier : les dix niveaux ci-dessus (doc 05), les neuf niveaux visibles du design system (doc 18, section 2.5), la nature des indicateurs (doc 12, section 1 : REEL, PROVISOIRE, ESTIME, BUDGETE, CONTRACTUEL) et les niveaux de provenance N1 a N6 (doc 27, section 2). **Incoherence constatee** : le doc 18 interdit un niveau « estime », alors que le doc 05, le doc 12 et le code l'utilisent (`estimee_gps_non_facturable` dans `20261203100000_flotte_georeperage.sql` l. 935 et `20261205100000_jumeau_cycles.sql` l. 376 ; km a vide estimes, D-033, D-162). Correspondance proposee :

| Niveau (doc 05, reference) | Rendu visible (doc 18) | Nature d'un KPI (doc 12) | Provenance (doc 27) | Compte dans un total facturable |
|---|---|---|---|---|
| Planifiee | hors grammaire de verite : libelle « objectif » ou « prevu », jamais additionne au realise | BUDGETE (budgets) ou objectif | N5 Parametrage | Non |
| Declaree | `saisi` (non valide) ; `en_file` tant que le serveur n'a pas accuse | PROVISOIRE | N3 Declaration terrain | Non |
| Estimee | `estime` (niveau a ajouter au doc 18, voir ci-dessous) | ESTIME | N4 Detection | Jamais (D-033, D-043) |
| Mesuree | `saisi` avant validation, `valide` apres | REEL apres validation, PROVISOIRE avant | N2 (ticket, compteur) ou N4 (position qualifiee) | Oui, apres validation |
| Importee | `officiel` | REEL | N1 Officiel externe | Oui, apres rapprochement |
| Controlee | `saisi` + mention « controle, ecarts listes » | PROVISOIRE | N3 puis N2 | Non |
| Rapprochee | `provisoire` jusqu'a la decision | PROVISOIRE | N4 puis N2 (doc 27, ligne Rapprochement) | Non, avant decision |
| Validee | `valide` | REEL | N2 Preuve interne validee | Oui |
| Eligible | `calcule` (regle contractuelle nommee, lien vers la clause) | CONTRACTUEL | N6 Derive de N5 | Oui |
| Facturee | `officiel` (facture emise numerotee) | REEL / CONTRACTUEL | document emis, assimile N1 | Definitif ; correction par avoir |

Qualificatifs orthogonaux du doc 18, qui ne sont pas des niveaux de verite mais s'appliquent a toute valeur : `ancien` (fraicheur), `en_file` (transmission), `simule` (univers de simulation, jamais melange au reel), `absent` (aucune donnee).

PROPOSITION P-0 bis : retenir les dix niveaux du doc 05 comme glossaire unique de la donnee, la grammaire du doc 18 comme rendu, et ajouter au doc 18 un niveau visible `estime` (interdit dans tout total facturable, toujours etiquete), plutot que d'interdire l'estimation que le code produit deja. Decision a demander (meme decision que P-0).

---

## P01. Planification et production

| Rubrique | Contenu |
|---|---|
| 1. Situation actuelle | Objectif en tonnes (voyages en option) par date x site x shift, versionne : `objectifs_production`, `definir_objectif`, `annuler_objectif` (D-023). Ventilation et cloture de planification : `ventiler_objectif`, `objectifs_ventilation`, `cloturer_planification`, `clotures_planification(_causes)` (D-063, `20261121090000`). Simulation d'objectif `simuler_objectif`. Realisation lue par `v_realisation_objectifs`. Consolidation `consolidation_production(date, date, site)` (D-123) : un voyage compte une fois par dimension. Etat mensuel `generer_etat_mensuel_production` (D-146) et rapport journalier RAPPORT-JOUR (D-175) sur donnees validees seulement. |
| 2. Problemes | Ecran charge pour un besoin simple (revue 2.1, maillon 1). La production « validee » depend de `ACCEPTED`/`CLOSED`, donc de la reconciliation mensuelle : en cours de mois, seule la production provisoire est disponible. Pas de lien explicite entre objectif et contrat client (engagements D-031 compares a part). |
| 3. Pratiques de reference | Plan glissant (mois, semaine, jour, shift) ; objectif versionne avec motif ; suivi de l'ecart a l'objectif par shift ; distinction stricte provisoire / valide ; cloture de periode qui fige les chiffres. |
| 4. Processus cible | Plan glissant (mois, semaine, jour, shift) ; objectif versionne par site et shift (`definir_objectif`), ventile, lu par le Dispatch ; production affichee en deux colonnes, provisoire et validee, jamais additionnees ; cloture de planification avec causes d'ecart ; engagements contractuels (D-031) lus a cote de l'objectif, sans copie. Date limite de saisie de l'objectif : a fixer. (rubrique ajoutee par la relecture du 2026-11-23) |
| 5. Acteurs | `operations_manager` (fixe l'objectif), `director` (consulte, arbitre), `fleet_manager` (dispatch, consommateur), `contract_manager` (engagements). |
| 6. RACI | 06, P01. |
| 7. Donnees | `objectifs_production`, `objectifs_ventilation`, `clotures_planification`, `durees_cycle_observees`, `v_realisation_objectifs`, `trips` (lecture). |
| 8. Formulaires | Page objectif (creation, nouvelle version motivee, annulation motivee) ; page cloture de planification (causes). |
| 9. Documents | RAPPORT-JOUR (chef d'exploitation puis DG, D-144) ; ETAT-MENS-PROD (chef d'exploitation puis DG avec cachet, D-146). |
| 10. Validations | Modification d'objectif motivee ; cloture de planification. Separation cloture / validation : a fixer (HYPOTHESE, pas de regle consignee). |
| 11. Notifications | Aucune consignee. PROPOSITION : ecart a l'objectif en fin de shift vers `operations_manager` (seuil a fixer). |
| 12. Exceptions | Aucun objectif : besoin non calcule, motif exige au plan de shift (D-087) ; site ferme (`fermetures_site`) ; objectif annule. |
| 13. Delais | Non consignes. A fixer : date limite de saisie de l'objectif avant le shift. |
| 14. Indicateurs | `objectif`, `realisation`, `tonnes_livrees`, `tonnes_acceptees` (`indicateurs_pilotage`), chacun avec periode, source, fiabilite, heure. |
| 15. Resultat | Un objectif par site et shift, connu du Dispatch ; une production consolidee sans double comptage, provisoire puis validee. |
| 16. Criteres d'acceptation | Un objectif modifie garde sa version precedente ; la consolidation d'un mois egale la somme des voyages `ACCEPTED`/`CLOSED` du site ; aucun tonnage pour un voyage sans poids (`voyages_sans_poids`). |

```mermaid
flowchart LR
  A["Objectif (definir_objectif)"] --> B["Ventilation par shift"]
  B --> C["Plan de shift (P02/P03)"]
  C --> D["Voyages executes (P04)"]
  D --> E["Production provisoire (DELIVERED)"]
  E --> F["Rapprochement et acceptation (P05/P11)"]
  F --> G["Production validee (ACCEPTED, CLOSED)"]
  G --> H["Rapport journalier, etat mensuel (P13)"]
  G --> I["Cloture de planification (causes d'ecart)"]
```

---

## P02. Prise de poste et shift

| Rubrique | Contenu |
|---|---|
| 1. Situation actuelle | `work_shifts` = horaires types ; `postes` = instance par date x shift x site (D-048, D-087). Etats planifie, ouvert, en_cours, cloture, valide, annule ; `planifier_poste`, `ouvrir_poste` (passation des consignes du dernier poste clos), `changer_etat_poste`, `cloturer_shift` (motif si voyages non termines), `cloturer_poste`, `valider_cloture_poste` (autre personne, droit planning). Journal `postes_journal`, `postes_evenements`, version optimiste (40001). Equipe `postes_equipe`, presence (`pointer_presence`). Fiches FCS (cloture et passation) et FPR (presence) au moteur generique (D-174), validees par une autre personne ; a la validation de FCS : `cloturer_shift` puis `cloturer_poste`. |
| 2. Problemes | Deux portes pour clore le shift : FCS validee et cloture directe du Dispatch, conservee par D-180 (« Non touches : Dispatch (cloture du shift) »). Deux ecrans voisins Shifts / Postes (revue 2.1). Le chef de poste n'a pas de role propre. |
| 3. Pratiques de reference | Passation ecrite obligatoire ; liste de presence signee ; cloture par le chef sortant, validation par un superieur ; bilan fige ; un seul point d'entree de cloture. |
| 4. Processus cible | Ouverture avec passation (consignes recues), pointage par FPR, evenements consignes ; fin de poste guidee (rotations en cours avec motif, releves de fin, carburant) ; une seule porte de cloture, la FCS validee (PROPOSITION P02-a) ; validation par une autre personne ; bilan fige et PV-POSTE. (rubrique ajoutee par la relecture du 2026-11-23) |
| 5. Acteurs | Chef de poste (HYPOTHESE : compte `operations_manager` ou poste dedie), `operations_manager` (valide la cloture), `driver` (present), `fleet_manager` (dispatch). |
| 6. RACI | doc 06, section 3 (P02) ; ecarts et arbitrages : doc 06, section 15 (rubrique ajoutee par la relecture) |
| 7. Donnees | `postes`, `postes_equipe`, `postes_evenements`, `postes_journal`, `fiches_terrain` (FCS, FPR). |
| 8. Formulaires | Ouverture (responsable, consignes recues), pointage, evenement, cloture (consignes de sortie, rapport, motif des voyages non termines). |
| 9. Documents | PV-POSTE (poste cloture, D-137) ; FCS, FPR (fiches T). |
| 10. Validations | Cloture validee par une autre personne que celle qui a clos (`separation_violee`). |
| 11. Notifications | `notifier_validation_poste` (existe). |
| 12. Exceptions | Voyages non termines a la cloture (motif, restent a leur etat) ; poste annule (aucun voyage engage) ; version perimee ; chauffeur absent (motif obligatoire). |
| 13. Delais | Non consignes. A fixer : delai de validation de la cloture. |
| 14. Indicateurs | Presents, absents, voyages et voyages livres du poste, tonnes cible et livrees (bilan fige), `voyages_non_termines`. |
| 15. Resultat | Un poste ouvert avec equipe pointee, clos avec passation, valide par un tiers. |
| 16. Criteres d'acceptation | Impossible de clore sans presence pointee et consignes ; un poste clos ne change plus ; la FCS validee et la cloture du Dispatch produisent le meme bilan (ou une seule porte, voir PROPOSITION). |

PROPOSITION P02-a : une seule porte de cloture (FCS validee), le bouton du Dispatch ouvrant la saisie de la FCS. Decision a demander : retirer la cloture directe du Dispatch (modifie D-180 sur ce point).

```mermaid
stateDiagram-v2
  [*] --> planifie: planifier_poste
  planifie --> ouvert: ouvrir_poste (passation)
  [*] --> ouvert: ouvrir_poste
  ouvert --> en_cours: changer_etat_poste
  ouvert --> cloture: cloturer_shift / FCS validee
  en_cours --> cloture: cloturer_shift / FCS validee
  cloture --> valide: valider_cloture_poste (autre personne)
  planifie --> annule: motif, aucun voyage engage
  ouvert --> annule
  en_cours --> annule
```

---

## P03. Dispatch et affectation

| Rubrique | Contenu |
|---|---|
| 1. Situation actuelle | Preparation : `besoin_shift`, `confirmer_plan_shift` qui cree les voyages par `preparer_voyages`, `plans_shift` versionne (D-087). Recommandation deterministe `recommander_affectations` (D-163, poids D-164), ressources `ressources_dispatch`. Decision humaine : `affecter_voyage`, `decider_affectation` (acceptee, modifiee avec motif, refusee avec motif, reaffectation), `affecter_en_groupe` ; historique `decisions_dispatch` (`avant`). Controles serveur avant affectation `controles_avant_affectation` (tare validee D-095/D-120, habilitations, immobilisation, permis, perimetre, site ferme). Enchainement `enchainer_voyage` (rotations successives sans retour, D-066). Suspension `suspendre_voyage`, `reprendre_voyage`. Simulation `lancer_simulation` (PROPOSITION seulement, D-165). Impression des FR du poste depuis le Dispatch (`DispatchView.tsx` -> `imprimer_fiches_rotation_poste`). |
| 2. Problemes | Le contrat applicable n'est pas bloquant (`contrat_exige` = 0, D-164) tant que les contrats ne sont pas saisis. La recommandation et la simulation produisent des propositions qui ne sont pas des taches dans `mes_validations`. |
| 3. Pratiques de reference | Le systeme propose, l'humain decide ; motif sur tout ecart a la recommandation ; controles bloquants avant score ; journal immuable des decisions ; reaffectation tracee avec ressource remplacee. |
| 4. Processus cible | Plan de shift, puis controles bloquants serveur (engin disponible, habilitation, tare validee, site ouvert, contrat si `contrat_exige`), puis recommandation v2 serveur seule (v1 client retiree, doc 02 F12), puis decision humaine motivee (`decider_affectation`), poussee telle quelle vers la tablette ; recommandations et simulations non decidees deviennent des taches de la file du responsable. (rubrique ajoutee par la relecture du 2026-11-23) |
| 5. Acteurs | `fleet_manager` et `operations_manager` (dispatch, D-012, D-161), `driver` (informe), `maintenance_chief` (immobilisations, en amont), `admin` (poids et regles). |
| 6. RACI | doc 06, section 4 (P03) ; ecarts et arbitrages : doc 06, section 15 (rubrique ajoutee par la relecture) |
| 7. Donnees | `trips`, `decisions_dispatch`, `plans_shift`, `suspensions_voyage`, `parametres de recommandation` (`definir_parametre_recommandation`), `scenarios de simulation`. |
| 8. Formulaires | Plan de shift en 4 etapes ; page de decision (accepter, modifier, refuser, reaffecter) ; suspension/reprise motivee. |
| 9. Documents | FR preremplies du poste (fiches numerotees, code-barres, D-138). |
| 10. Validations | Decision unique par personne habilitee ; motif obligatoire si ecart ; aucune seconde validation consignee. |
| 11. Notifications | Alerte critique si l'engin d'un voyage en cours est immobilise (`alerter_voyages_engin_immobilise`, D-142). |
| 12. Exceptions | Ressource indisponible, version perimee (40001), chauffeur deja engage, tare absente (derogation motivee D-082/D-095), depart refuse sans derogation si engin immobilise ou chauffeur non habilite (D-142 (3)). |
| 13. Delais | Enchainement le jour meme ou le lendemain (`enchainer_voyage`). Autres : a fixer. |
| 14. Indicateurs | `indicateurs_dispatch`, `bilan_recommandations` (taux d'acceptation des recommandations), voyages a affecter. |
| 15. Resultat | Chaque voyage du shift a un camion, un chauffeur (et une chargeuse le cas echeant) decides et traces. |
| 16. Criteres d'acceptation | Aucune affectation sans controles verts ou derogation journalisee ; une reaffectation conserve l'ancienne ressource dans `decisions_dispatch.avant` ; le registre et le Dispatch montrent le meme camion courant. |

```mermaid
flowchart TD
  A["Poste planifie ou ouvert"] --> B["besoin_shift"]
  B --> C["confirmer_plan_shift -> preparer_voyages (PLANNED)"]
  C --> D["recommander_affectations"]
  D --> E{"Decision humaine"}
  E -->|accepter| F["affecter_voyage (ASSIGNED)"]
  E -->|modifier + motif| F
  E -->|refuser + motif| C
  F --> G["controles_avant_affectation (serveur)"]
  G -->|refus| E
  G -->|ok| H["Impression FR du poste"]
  H --> I["Execution (P04)"]
  I -->|livre| J["enchainer_voyage (rotation suivante)"]
  J --> F
```

---

## P04. Rotation de bout en bout

### 1. Situation actuelle

Etat physique du voyage : `trips.etat`, change seulement par `avancer_voyage` (garde `trips_garde_cycle`), journal immuable `trip_events`. Graphe autorise (`transition_voyage_autorisee`, `20261110120000`) : DRAFT, PLANNED, ASSIGNED, AT_LOADING, LOADING, LOADED, (WEIGHED_OUT retire de l'ecran, D-142 (2)), IN_TRANSIT, AT_DESTINATION, UNLOADING, WEIGHED_IN, DELIVERED, puis ACCEPTED (seulement par `decider_ligne_reconciliation`, D-148), DISPUTED, REJECTED, CLOSED ; CANCELLED et INTERRUPTED. La FR n'avance jamais l'etat (D-138 (7)) ; elle est validee par une autre personne et applique compteurs et numero de ticket. Journal consolide `v_journal_voyage` (D-088), verification `verifier_evenement_voyage`, dossier `dossier_rotation` (D-121), ecart FER `ecarts_rotation` (D-179), justification d'absence de fiche `justifier_absence_fiche`.

### Correspondance des statuts demandes avec le modele

| Statut metier demande | Etat ou condition dans le modele | Constat |
|---|---|---|
| Ouverte | `PLANNED` ou `ASSIGNED` | Existe |
| En cours | `AT_LOADING` a `WEIGHED_IN` | Existe (etat physique) |
| Interrompue | `INTERRUPTED` (reprise vers IN_TRANSIT ou AT_DESTINATION, ou CANCELLED) ; suspension `suspensions_voyage` | Existe |
| Incomplete | `DELIVERED` sans FR validee, sans ticket ou sans distance validee : anomalies `sans_fiche`, `sans pesee` de la reconciliation, `v_voyages_livres_sans_ticket` | Calcule a plusieurs endroits, pas un statut |
| A controler | `DELIVERED` avec FR saisie non validee, ou ecart FER `a_traiter`, ou anomalie de pesee ouverte | Disperse |
| Rapprochee | ligne `rapprochements_pesee` concordante et ligne de reconciliation sans anomalie bloquante | Calcule, pas un statut |
| Validee | `ACCEPTED` (ligne declaree facturable, tonnage = net CBG) | Existe |
| Cloturee | `CLOSED` (transition manuelle depuis ACCEPTED ou REJECTED) | Existe, non relie a l'emission de la facture |

PROPOSITION P04-a : un **statut administratif calcule** (vue de lecture, aucune table nouvelle, aucune transition automatique) a cote de l'etat physique : `ouverte`, `en_cours`, `interrompue`, `incomplete`, `a_controler`, `rapprochee`, `validee`, `cloturee`, avec la liste des pieces manquantes. Il respecte D-138 (7) (separation du cycle physique et de la validation administrative). Decision a demander : adopter ces huit statuts comme vocabulaire d'ecran.

PROPOSITION P04-b : la cloture `CLOSED` devient conditionnee a l'emission de la facture qui porte la ligne (ou a un rejet motive). Decision a demander, car `CLOSED` est aujourd'hui manuel.

### Scenarios legitimes multiples

| Scenario | Traitement actuel | Constat |
|---|---|---|
| Rotations successives sans retour a KOGON | `enchainer_voyage` cree le voyage suivant, meme camion et chauffeur, decision `enchainement` | Conforme au cadre |
| Changement de chauffeur ou de camion avant depart | Reaffectation motivee, ressource remplacee historisee | Conforme |
| Panne en route | INTERRUPTED, alerte critique (D-142), immobilisation (P07), reprise ou annulation | Transbordement de la charge sur un autre camion : non modele (HYPOTHESE, a arbitrer) |
| Dechargement sans pesee immediate | UNLOADING -> DELIVERED autorise ; ticket arrive par le releve CBG | Conforme, ligne `sans pesee` |
| Ticket CBG sur un autre camion ou une autre date | Classes `autre camion`, `autre date` du rapprochement (D-050) | Conforme, decision motivee |
| Depot ferme | `fermetures_site`, refus a l'affectation | Changement de destination en cours de route : non modele (HYPOTHESE) |
| Rotation a cheval sur deux shifts | Rattachee a la date prevue et au shift du voyage (`SIGTB_CYCLES_SPEC` section 7) | A confirmer par le proprietaire |
| Plusieurs rotations par feuille | Une FR par camion et par poste, une ligne par rotation (D-138) | Conforme |
| Rotation sans voyage, voyage sans rotation | Fiche FER (types fermes, D-179) puis `traiter_ecart_rotation` | Conforme |

| Rubrique | Contenu |
|---|---|
| 2. Problemes | Quatre portes pour le numero de ticket cote KOGON : ligne de FR, FCBG de l'agent, `rattacher_ticket_cbg` dans `Operations/EtapeVoyage.tsx`, releve CBG importe (revue 3.7 ; la FR et la FCBG sont des sources declarees distinctes, le rattachement direct reste une saisie hors fiche). Statut administratif disperse (tableau ci-dessus). `CLOSED` non relie a la facture. |
| 3. Pratiques de reference | Separation execution / preuve / validation ; dossier de rotation unique ; chaque rotation remonte a ses pieces ; une seule porte de saisie par donnee ; ecarts traites par fiche contradictoire. |
| 4. Processus cible | Etat physique par `avancer_voyage` ; statut administratif calcule a cote (PROPOSITION P04-a) avec liste des pieces manquantes ; preuve par la FR validee, seule porte du numero de ticket cote KOGON (le releve CBG reste la source officielle) ; ecarts par FER ; `CLOSED` conditionne a l'emission de la facture ou a un rejet motive (PROPOSITION P04-b). (rubrique ajoutee par la relecture du 2026-11-23) |
| 5. Acteurs | `driver` (execute, remplit la FR), chef de poste (vise), agent de saisie (saisit la FR), `operations_manager` (valide la FR, traite les ecarts), `fleet_manager` (dispatch), `contract_manager` (rapprochement). |
| 6. RACI | doc 06, section 5 (P04) ; ecarts et arbitrages : doc 06, section 15 (rubrique ajoutee par la relecture) |
| 7. Donnees | `trips`, `trip_events`, `fiches_terrain`, `fiches_rotations_lignes`, `releves_compteur`, `distances_voyage`, `ecarts_rotation`, `verifications_evenements_voyage`, `pieces_jointes`, `positions_gps` (facultatif). |
| 8. Formulaires | Page d'etape (`EtapeVoyage`), suspension, verification, saisie FR (`SaisieFiche`, numero tape ou scanne), FER. |
| 9. Documents | FR (T), FER (D), scan de la FR (type de piece `fiche`). |
| 10. Validations | FR validee par une autre personne (`valider_fiche`) ; verification d'evenement : auteur != verificateur != validateur ; FER traitee par le chef d'exploitation. |
| 11. Notifications | Alerte engin immobilise ; dossiers du centre de controle (retard, incoherence de rotation : priorite moyenne, 60 min, D-161). |
| 12. Exceptions | Voir scenarios ; depart refuse (D-142) ; controle avant depart non conforme si `controle_depart_exige` (desactive tant que la liste n'est pas saisie). |
| 13. Delais | Prise en charge des dossiers : 15/30/60 min selon priorite (D-161). Retour et validation de la FR : a fixer. |
| 14. Indicateurs | `voyages_livres`, `livres_sans_ticket`, indicateurs de cycles (`indicateurs_cycles`, onze indicateurs, fiabilite), `indicateurs_de_rotation`. |
| 15. Resultat | Une rotation physiquement tracee, documentee par une FR validee, rapprochee, acceptee puis cloturee. |
| 16. Criteres d'acceptation | Chaque ligne de facture remonte a ses rotations, releves et tickets (jalon J1) ; aucune rotation `ACCEPTED` sans decision facturable ; une rotation dechargee en attente de FR ne bloque pas le camion (D-138 (7)). |

```mermaid
stateDiagram-v2
  [*] --> PLANNED: preparer_voyages / creer_voyage
  PLANNED --> ASSIGNED: affecter_voyage
  ASSIGNED --> AT_LOADING: depart (garde ressources D-142)
  AT_LOADING --> LOADING
  LOADING --> LOADED
  LOADED --> IN_TRANSIT
  IN_TRANSIT --> AT_DESTINATION
  AT_DESTINATION --> UNLOADING
  UNLOADING --> WEIGHED_IN: ticket CBG
  UNLOADING --> DELIVERED
  WEIGHED_IN --> DELIVERED
  DELIVERED --> ACCEPTED: ligne facturable (D-148)
  DELIVERED --> DISPUTED
  DELIVERED --> REJECTED
  DISPUTED --> ACCEPTED
  DISPUTED --> REJECTED
  ACCEPTED --> CLOSED
  REJECTED --> CLOSED
  LOADING --> INTERRUPTED
  IN_TRANSIT --> INTERRUPTED
  INTERRUPTED --> IN_TRANSIT
  INTERRUPTED --> CANCELLED
  PLANNED --> CANCELLED
  ASSIGNED --> CANCELLED
```

```mermaid
flowchart LR
  subgraph Physique
    A["avancer_voyage"] --> B["trip_events"]
  end
  subgraph Preuve
    C["FR saisie"] --> D["controle FR (ecarts)"] --> E["FR validee (autre personne)"]
    E --> F["releves_compteur, releve terrain (ticket)"]
    G["Releve CBG importe"] --> H["rapprochements_pesee"]
    F --> H
  end
  subgraph Administratif
    H --> I["reconciliation_lignes"] --> J["decision facturable"] --> K["ACCEPTED"] --> L["Facture emise"] --> M["CLOSED (PROPOSITION P04-b)"]
  end
  B -. confrontation des heures .-> D
```

---

## P05. Pesee CBG et tonnage

### Niveaux du tonnage

| Niveau | Definition | Ou il vit | Regle |
|---|---|---|---|
| Brut | Poids camion charge pese par CBG | `releves_cbg_lignes.brut`, `tickets_pesee_cbg.brut`, `rapprochements_pesee.brut_cbg`, `reconciliation_lignes.brut_cbg` | Valeur originale, jamais reecrite (D-037) |
| Tare vehicule historisee | Tare de reference de l'engin, versionnee | `tare_references` (proposee par la flotte `proposer_tare`, validee par l'administrateur `valider_tare`, retrait motive) | D-095 |
| Tare figee de la rotation | Tare applicable a la date de la rotation | `trips.tare_reference_tonnes`, `tare_reference_id`, `tare_reference_configuration`, `tare_figee_le` (`figer_tare_voyage`) | Jamais recalculee (D-095, D-155) |
| Tare ticket | Tare imprimee par CBG | `releves_cbg_lignes.tare`, `tickets_pesee_cbg.tare`, `rapprochements_pesee.tare_cbg` | Conservee |
| Net indique | Net communique par CBG | `releves_cbg_lignes.net`, `rapprochements_pesee.net_cbg`, `reconciliation_lignes.net_cbg` | Fait foi (D-096) |
| Net recalcule | Brut CBG - tare figee SIGTB | `rapprochements_pesee.net_sigtb`, `reconciliation_lignes.net_sigtb`, `calcul_net_sigtb` | Controle independant ; NULL si brut ou tare absent (D-155) |
| Declare | Net observe par l'agent KOGON au pont | `releves_terrain_kogon.net` (source B, FCBG validee) ; `rapprochements_pesee.net_kogon` | Jamais un ticket officiel (D-081, D-145) |
| Mesure | Pesee officielle CBG | Ticket ou ligne de releve CBG | KOGON ne pese pas (D-081) |
| Rapproche | Confrontation des sources avec tolerance | `rapprochements_pesee` (classes, ecart_t, ecart_pct, statut_net_sigtb), `ecarts_releve_cbg`, `anomalies_pesee` | Tolerance `tolerance_pesee_applicable` ; sans parametre, tout ecart non nul est une anomalie (D-155) |
| Valide | Decision facturable sur la ligne | `reconciliation_lignes.decision`, `trips.accepted_tonnage`, etat `ACCEPTED` | `decider_ligne_reconciliation` (D-148) |
| Facturable | Somme figee a la cloture | `reconciliations.tonnage_facturable` -> `facture_lignes.quantite` | Base net CBG sauf clause contraire (D-151) |

Colonnes heritees encore presentes dans `trips` : `gross_weight`, `tare_weight`, `net_weight`, `load_weight`, `net_weight_reception`. PROPOSITION P05-a : les declarer « heritees, non sources » dans la documentation et les ecrans (aucune suppression). Decision a demander : confirmer qu'aucun calcul de facturation ne les lit (A VERIFIER par le groupe A).

**Exemple illustratif (relecture du 2026-11-23 ; valeurs pedagogiques, pas des donnees)** : camion dont la tare de reference validee est 18 t, pese a 62 t brut par CBG.

| Niveau | Valeur | Origine | Regle appliquee |
|---|---|---|---|
| Brut (mesure, importe) | 62 t | ligne du releve CBG ou ticket | Jamais reecrit (D-037) |
| Tare vehicule historisee | 18 t | `tare_references` version validee (`valider_tare`) | Version en vigueur a la date de la rotation |
| Tare figee de la rotation | 18 t | `trips.tare_reference_tonnes` (`figer_tare_voyage`) | Jamais recalculee, meme si la tare change ensuite |
| Tare ticket | valeur imprimee par CBG (18 t si CBG utilise la meme tare) | ticket ou releve | Conservee telle quelle |
| Net indique | net imprime par CBG (44 t dans le cas concordant) | ticket ou releve | Fait foi (D-096) |
| Net recalcule | 62 - 18 = 44 t | `calcul_net_sigtb` | Controle independant ; NULL si brut ou tare absent (D-155) |
| Declare | net releve par l'agent KOGON sur la FCBG | `releves_terrain_kogon` | Source B, jamais un ticket officiel |
| Rapproche | ecart = net indique - net recalcule (0 t dans le cas concordant) | `rapprochements_pesee` | Classe selon la tolerance du site (a parametrer, D-151) ; ligne immuable |
| Valide | decision facturable de la ligne | `decider_ligne_reconciliation` | Decision humaine motivee si ecart |
| Facturable | net CBG retenu (44 t dans le cas concordant) | `reconciliations.tonnage_facturable` a la cloture | Base net CBG sauf clause contraire |
| Facture | quantite portee sur la facture emise | `facture_lignes.quantite` | Correction par avoir seulement |

Cas non concordant : si CBG imprime une tare differente de 18 t, le net indique differe de 44 t ; l'ecart est calcule et classe, la valeur retenue reste le net CBG sauf decision motivee contraire, et l'ecart sert de preuve pour une eventuelle reclamation. Si la tare de reference n'est pas validee, le net recalcule vaut NULL (`tare_absente`) : aucun net SIGTB n'est fabrique.

| Rubrique | Contenu |
|---|---|
| 1. Situation actuelle | Source A : `importer_releve_cbg_v2` (CSV, empreinte, doublons marques, lignes rejetees conservees), `annuler_releve_cbg` (droit facturation, autre personne, motif). Source B : FCBG de l'agent KOGON (`imprimer_fiche_pesee_agent`, `saisir_fiche_pesee_agent`, `corriger_releve_agent_pesee`, D-145). Rapprochement continu `rapprocher_pesees`, `rapprocher_releve_cbg`, decisions `decider_ecart_releve_cbg`, `agir_anomalie_pesee` (separation). Rectification `rectifier_ticket_pesee_cbg` (autre utilisateur, garde MFA si `mfa_exige`). Dossier `dossier_pesee` (D-122). Etat des tickets rapproches ETAT-CBG (`generer_document_periode`). |
| 2. Problemes | Portes multiples pour le ticket (P04). Le rapprochement depend de la tare validee : sans tare, `tare_absente`, net SIGTB NULL. Aucune tolerance saisie = toute difference est une anomalie (charge de travail a anticiper). Reclamation ecrite a CBG non produite (revue 3.7 f). |
| 3. Pratiques de reference | Pesee officielle par le tiers ; double source independante ; empreinte du fichier recu ; tolerance parametree par site ; aucune fusion automatique ; reclamation formelle tracee. |
| 4. Processus cible | Deux sources independantes (releve CBG importe, officiel ; FCBG validee, declaree) et tare figee de la rotation ; rapprochement avec tolerance parametree par site (valeur a parametrer, D-151) ; decision motivee de chaque anomalie ; ligne de reconciliation puis decision facturable ; reclamation a CBG produite par un modele documentaire (a creer). (rubrique ajoutee par la relecture du 2026-11-23) |
| 5. Acteurs | CBG (pese, emet le releve), agent KOGON au pont (releve), `contract_manager` (importe, rapproche), `operations_manager` (decide les ecarts de rotation), `admin` (valide la tare, saisit la tolerance), `accountant` (consomme). |
| 6. RACI | doc 06, section 6 (P05) ; ecarts et arbitrages : doc 06, section 15 (rubrique ajoutee par la relecture) |
| 7. Donnees | Tableau ci-dessus. |
| 8. Formulaires | Import CSV, FCBG, page de decision d'anomalie, rectification motivee. |
| 9. Documents | Ticket CBG (piece externe scannee), releve CBG (fichier), FCBG, ETAT-CBG (chef d'exploitation puis DG avec cachet). |
| 10. Validations | Annulation de releve par une autre personne ; rectification par un autre utilisateur ; FCBG validee par une autre personne ; decision d'anomalie motivee. |
| 11. Notifications | Ecarts de releve dans `mes_validations` (« Ecart de releve a decider »). Anomalies de pesee : non presentes dans `mes_validations` (constat). |
| 12. Exceptions | Ticket en double, ticket sans rotation, autre camion, autre date, poids illisible ou nul, tare absente, net CBG absent, ecart net SIGTB hors seuil. |
| 13. Delais | Frequence du releve CBG : non consignee (a fixer avec CBG). |
| 14. Indicateurs | `livres_sans_ticket`, tickets en anomalie, ecart net SIGTB / net CBG, taux de rapprochement (CDC directeur 12). |
| 15. Resultat | Chaque tonne facturee porte un net CBG source, un net SIGTB de controle et une decision. |
| 16. Criteres d'acceptation | Aucune valeur CBG ecrasee ; une tare modifiee ne recalcule aucune rotation ; reimport d'un meme fichier refuse ; une ligne rapprochee est immuable. |

```mermaid
flowchart TD
  CBG["CBG pese au depot"] --> T["Ticket CBG (piece)"]
  CBG --> R["Releve periodique CSV"]
  AG["Agent KOGON au pont"] --> FC["FCBG saisie puis validee"]
  R --> IMP["importer_releve_cbg_v2 (empreinte)"]
  IMP --> RAP["rapprocher_pesees"]
  FC --> RAP
  TAR["Tare figee de la rotation"] --> RAP
  RAP --> C{"Concordant ?"}
  C -->|oui| REC["reconciliation_lignes"]
  C -->|non| AN["anomalie / ecart : decision motivee"]
  AN -->|accepte| REC
  AN -->|litige| RECL["Reclamation CBG (PROPOSITION)"]
  REC --> DEC["decider_ligne_reconciliation"] --> ACC["ACCEPTED, tonnage = net CBG"]
```

---

## P06. Flotte et cycle de vie de l'equipement

| Rubrique | Contenu |
|---|---|
| 1. Situation actuelle | `vehicles` (propriete kogon, loue, sous_traitant, D-062 ; `definir_propriete_vehicule`, `suspendre_vehicule`, `reformer_vehicule`, `remettre_en_service_vehicule`), tare (P05), habilitations chauffeurs (`habilitations_chauffeur`, D-051), controle avant depart FAV (`enregistrer_controle_depart`, D-054), pointage horametre FP (`saisir_pointage_fiche`, D-171), releve hors rotation FKM. Statut d'engin synchronise par les immobilisations (`synchroniser_statut_vehicule`). Appareils (tablettes) : `iot_devices` etendu, `appareil_*` (D-152), code chauffeur (D-157). |
| 2. Problemes | Rattachement de FP : rangee en Flotte au catalogue D-144, droits historiques du module maintenance (revue 2.2 A) : A VERIFIER apres D-171. Liste des points de controle avant depart non saisie : controle non exige (D-142 (4)). |
| 3. Pratiques de reference | Fiche unique de l'equipement (identite, propriete, contrat, tare, configuration pneus, documents) ; cycle mise en service, actif, suspendu, immobilise, reforme ; controle quotidien avant utilisation. |
| 4. Processus cible | Fiche engin unique (identite, propriete, contrat, tare versionnee, capacite, configuration pneus, documents en pieces jointes) ; cycle mise en service, actif, suspendu, immobilise, reforme par fonctions serveur ; statut derive, jamais saisi ; identite ecrite par une fonction journalisee (remplace l'ecriture directe sur `vehicles`, doc 07 section 4). (rubrique ajoutee par la relecture du 2026-11-23) |
| 5. Acteurs | `fleet_manager` (referentiel, propose la tare, valide FP/FKM), `admin` (valide la tare), `driver` (FAV), Neemba (loueur, proprietaire des engins loues). |
| 6. RACI | doc 06, section 7 (P06) ; ecarts et arbitrages : doc 06, section 15 (rubrique ajoutee par la relecture) |
| 7. Donnees | `vehicles`, `tare_references`, `pointages_engins`, `controles_depart`, `points_controle_depart`, `habilitations_chauffeur`, `drivers`, `iot_devices`. |
| 8. Formulaires | Fiche engin (pages D-090), FAV, FP, FKM, proposition de tare. |
| 9. Documents | Documents du vehicule (pieces jointes), FAV, FP, FKM. |
| 10. Validations | Tare : administrateur ; FP, FAV, FKM : autre personne (socle D-138). |
| 11. Notifications | Habilitations et documents expires (alertes D-068 selon seuils saisis). |
| 12. Exceptions | Engin sans tare (affectation refusee sauf derogation), sans configuration de pneus, sans contrat (non bloquant, D-164). |
| 13. Delais | Validite des habilitations : saisie par chauffeur. |
| 14. Indicateurs | `engins_actifs`, disponibilite, `fiabilite_engins`. |
| 15. Resultat | Un referentiel d'equipements fiable, consomme sans copie par Dispatch, Maintenance, Pneus, Carburant, Contrats. |
| 16. Criteres d'acceptation | Une tare validee par engin avant affectation ; un engin reforme n'est plus affectable ; un pointage FP ne compte qu'apres validation (D-148 I3). |

```mermaid
stateDiagram-v2
  [*] --> active: creation et tare validee
  active --> immobilise: declarer_immobilisation (FIMM)
  immobilise --> active: remise en service (FRET validee)
  active --> suspendu: suspendre_vehicule
  suspendu --> active: remettre_en_service_vehicule
  active --> reforme: reformer_vehicule (motif)
  suspendu --> reforme
```

---

## P07. Maintenance et Neemba

| Rubrique | Contenu |
|---|---|
| 1. Situation actuelle | Maintenance a la charge de Neemba pour les engins loues (D-022, D-025, D-049). Immobilisation : `declarer_immobilisation`, `cloturer_immobilisation`, `corriger_immobilisation`, `annuler_immobilisation`, une seule ouverte par engin, imputation choisie (loueur, exploitant, a determiner). Saisie directe retiree au profit de FIMM (D-180). Intervention Neemba : `demander_intervention_loueur` (FM), `prendre_en_charge_intervention`, `terminer_intervention`, `valider_remise_en_service` (autre personne ; cloture l'immobilisation), FRET a double controle signee par le technicien Neemba et visee par le chef de maintenance (D-143). Ordres de travail internes (OT-AAAA-NNNNN, D-061). Controle de la facture Neemba (P11). Etat contradictoire Neemba (`etat_neemba_donnees`, D-175 ; chef de maintenance puis DG). Situation `situation_maintenance` (D-124). |
| 2. Problemes | Delai contractuel d'intervention saisi a la demande : sans lui, le retard n'est pas evalue (`en_retard` NULL). L'accord de Neemba sur l'etat contradictoire n'est trace que sur papier (pas de compte Neemba). La contestation de facture nait apres la facture si l'etat contradictoire n'est pas produit avant (revue 2.2 C). |
| 3. Pratiques de reference | Bon de demande d'intervention date ; prise en charge et fin horodatees ; PV de remise en service signe des deux parties ; imputation des arrets ; etat contradictoire mensuel avant facture ; penalites selon contrat. |
| 4. Processus cible | FIMM validee, puis immobilisation (engin bloque au dispatch), puis FM avec delai contractuel (a saisir), prise en charge et fin horodatees, puis FRET validee par une autre personne, puis heures imputees (loueur ou KOGON), puis ETAT-NEEMBA contradictoire avant la facture, puis controle de la facture dans l'unite du tarif (D-032, D-033). (rubrique ajoutee par la relecture du 2026-11-23) |
| 5. Acteurs | Chef de poste ou agent (declare), `maintenance_chief` (demande, valide la remise), Neemba (intervient, signe la FRET), `contract_manager` (penalites, controle facture), `director` (signe l'etat contradictoire). |
| 6. RACI | doc 06, section 8 (P07) ; ecarts et arbitrages : doc 06, section 15 (rubrique ajoutee par la relecture) |
| 7. Donnees | `immobilisations`, `interventions_loueur`, `interventions_pieces`, `interventions_journal`, ordres de travail, `heures_immobilisation`. |
| 8. Formulaires | FIMM, FM, FRET ; page d'immobilisation et d'intervention. |
| 9. Documents | FIMM (T), FM (D), FRET (D), DEM-INTERV, etat contradictoire Neemba (officiel). |
| 10. Validations | Remise en service par une autre personne que celle qui a saisi la fin ; FRET validee par une autre personne. |
| 11. Notifications | « Remise en service a valider » (`mes_validations`) ; dossiers du centre de controle : panne, immobilisation anormale (priorite elevee, 30 min, D-161) ; alerte voyages de l'engin. |
| 12. Exceptions | Immobilisation imputee a l'exploitant (pas d'intervention loueur), refus de remise (retour en prise en charge), inapte a la FRET. |
| 13. Delais | Delai contractuel par intervention (saisi) ; prise en charge des dossiers selon D-161. |
| 14. Indicateurs | `immobilisations_ouvertes`, `heures_immobilisation`, `interventions_en_retard`, disponibilite contractuelle (engagements D-031). |
| 15. Resultat | Heures d'indisponibilite imputees et prouvees, opposables a Neemba. |
| 16. Criteres d'acceptation | Une seule immobilisation ouverte par engin ; heures bornees a la periode ; remise en service signee des deux parties avant cloture. |

```mermaid
sequenceDiagram
  participant T as Terrain (FIMM)
  participant M as maintenance_chief
  participant N as Neemba
  participant S as SIGTB
  T->>S: FIMM saisie
  M->>S: valider_fiche -> declarer_immobilisation (engin immobilise)
  M->>S: FM -> demander_intervention_loueur
  S-->>N: demande (hors systeme, papier ou canal saisi)
  N->>S: prise en charge, fin (saisies par KOGON)
  N->>T: FRET signee technicien
  M->>S: valider_remise_en_service (autre personne) -> cloturer_immobilisation
  S->>S: heures_immobilisation -> etat contradictoire -> controle facture Neemba
```

---

## P08. Carburant

| Rubrique | Contenu |
|---|---|
| 1. Situation actuelle | CBG fournit le carburant (cadre). Livraison `enregistrer_livraison_cbg` (quantite et prix du document, D-034), reception physique `receptionner_livraison_cbg` (volume mesure, accepte, motif si ecart), FCL ; distribution FC (`saisir_fiche_carburant`, D-140, aucun prix) ; inventaire FJC ; transfert FTC ; decisions `decider_mouvement_carburant`, `decider_inventaire_carburant` (separation, reglage `carburant_validation_separee`) ; stock = somme des mouvements valides, NULL sans inventaire d'ouverture (D-041). Facture carburant CBG `enregistrer_facture_carburant_cbg`, `controler_facture_carburant_cbg`. D-180 : registre sans second avis apres une fiche de cuve (la validation de la fiche vaut decision). |
| 2. Problemes | `saisir_plein` existe encore cote serveur (appel retire des ecrans, D-180 ; synchronisation mobile possible) : une seconde porte reste ouverte au niveau serveur (A VERIFIER : liste blanche de `synchroniser_saisies_mobile`). Valorisation : litres FC valorises au prix des livraisons de la periode (D-034) ; pas de cout moyen pondere. |
| 3. Pratiques de reference | Reception contradictoire (livreur, receptionnaire) ; distribution signee par le beneficiaire ; inventaire periodique avec ecart decide ; separation saisie / decision ; consommation L/h et L/t sur denominateur mesure. |
| 4. Processus cible | FCL (reception contradictoire), FC seule porte de distribution (fermeture de `saisir_plein` dans la liste blanche si la verification le confirme), FJC (inventaire, ecart decide), FTC (transfert) ; consommation L/km, L/h, L/t sur denominateurs valides ; regle de valorisation a fixer par le proprietaire. (rubrique ajoutee par la relecture du 2026-11-23) |
| 5. Acteurs | CBG (livre, facture), pompiste (FCL, FC, FJC, FTC), `logistician` (valide), `driver` (signe la distribution), `accountant` (controle la facture). |
| 6. RACI | doc 06, section 9 (P08) ; ecarts et arbitrages : doc 06, section 15 (rubrique ajoutee par la relecture) |
| 7. Donnees | `stockages_carburant`, `livraisons_carburant_cbg`, `mouvements_carburant`, `inventaires_carburant`, `factures_carburant_cbg`, fiches FC/FCL/FJC/FTC. |
| 8. Formulaires | FCL, FC, FJC, FTC ; page livraison CBG (avec prix). |
| 9. Documents | Bon de livraison CBG (piece), BR-CARB (D-137), PV d'inventaire de cuve (logisticien puis comptable, D-144). |
| 10. Validations | Fiche validee par une autre personne ; mouvement et inventaire decides avec separation. |
| 11. Notifications | « Mouvement de carburant a valider », « Inventaire de cuve a valider » (`mes_validations`). Seuil de cuve (`stockages_carburant.seuil`) : alerte si saisi. |
| 12. Exceptions | Ecart reception / document (motif), ecart d'inventaire (ajustement decide), cuve sans inventaire d'ouverture (stock « sans donnees »), engin inconnu sur la FC. |
| 13. Delais | Livraison au moins hebdomadaire (D-034). Inventaire : frequence a fixer. |
| 14. Indicateurs | `litres_distribues`, `litres_par_tonne`, `anomalies_carburant`, `consommation_carburant`. |
| 15. Resultat | Chaque litre recu, distribue et inventorie est prouve ; cout par engin et par tonne calculable sur la periode. |
| 16. Criteres d'acceptation | Aucun stock negatif ; aucun prix saisi sur la FC ; facture CBG carburant confrontee aux livraisons. |

```mermaid
flowchart LR
  L["Livraison CBG (document, prix)"] --> R["FCL : reception mesuree"]
  R --> V1["Validation (autre personne) = entree cuve"]
  V1 --> S[("Stock cuve = somme mouvements")]
  S --> D["FC : distribution par engin"] --> V2["Validation = sortie"]
  S --> I["FJC : inventaire"] --> V3["Decision d'ajustement"]
  S --> X["FTC : transfert entre cuves"]
  F["Facture carburant CBG"] --> C["controler_facture_carburant_cbg"]
  L --> C
  V2 --> K["Cout par engin et par tonne (J2)"]
```

---

## P09. Pneumatiques

| Rubrique | Contenu |
|---|---|
| 1. Situation actuelle | Pneus a la charge de KOGON (cadre). Registre `tires`, journal `pneus_operations` append-only (D-052, D-067, D-091) : `creer_carcasse_pneu`, `monter_pneu`, `demonter_pneu`, `permuter_pneu`, `inspecter_pneu_detail`, `reparer_pneu`, `rechaper_pneu`, `reformer_pneu`, `transferer_pneu`, interventions (`envoyer_pneu_intervention`, `controler_intervention_pneu`, `enregistrer_retour_intervention`), immobilisation proposee (`proposer_immobilisation_pneu`, `decider_proposition_immobilisation`), configurations par modele (`definir_configuration_pneus`). Fiches FPN (inspection) et FPM (mouvement, double controle) (D-172) ; saisies directes de montage, demontage, permutation, inspection retirees des ecrans (D-180). |
| 2. Problemes | Configurations de positions par modele non saisies : position libre sauf reglage `pneu_configuration_exigee`. Cout au km seulement si toutes les mesures existent. |
| 3. Pratiques de reference | Identifiant permanent de carcasse ; historique par position ; inspection periodique (profondeur, pression) ; seuils de reforme ; cout par km et par tonne. |
| 4. Processus cible | Pneu identifie a vie ; FPM pour chaque mouvement (position occupee refusee) ; FPN avec seuils parametres (D-141) ; configuration des positions par modele saisie ; cout au km, a l'heure, a la tonne seulement si toutes les mesures existent, sinon « donnees insuffisantes ». (rubrique ajoutee par la relecture du 2026-11-23) |
| 5. Acteurs | Mecanicien (FPN, FPM), `maintenance_chief` (valide, decide), `logistician` (stock de pneus), `admin` (seuils, configurations). |
| 6. RACI | doc 06, section 10 (P09) ; ecarts et arbitrages : doc 06, section 15 (rubrique ajoutee par la relecture) |
| 7. Donnees | `tires`, `pneus_operations`, configurations, inspections, `v_pneus`, `v_pneus_a_surveiller`. |
| 8. Formulaires | FPN, FPM ; pages de transfert, intervention, reforme (gardees). |
| 9. Documents | FPN (T), FPM (D), PV de reforme (revue 2.2 H, a produire). |
| 10. Validations | FPN et FPM validees par une autre personne ; reforme motivee. |
| 11. Notifications | Pneus a surveiller si seuils saisis (`pneu_profondeur_min_mm`, `pneu_inspection_max_jours`). |
| 12. Exceptions | Pneu inconnu, pneu lu different du pneu monte, position occupee, dimension incompatible, defaut critique (proposition d'immobilisation). |
| 13. Delais | Intervalle d'inspection : reglage a saisir. |
| 14. Indicateurs | Cout au km, cout par tonne-km (`calculate_tire_cost_per_tonne_km`, heritee, A VERIFIER), pneus a surveiller. |
| 15. Resultat | Chaque pneu a un historique complet, chaque cout est rattache a un engin. |
| 16. Criteres d'acceptation | Un seul pneu par position ; correction par annulation de la derniere operation ; aucun prix sans source. |

```mermaid
stateDiagram-v2
  [*] --> en_stock: creer_carcasse_pneu
  en_stock --> monte: FPM montage (validee)
  monte --> en_stock: FPM demontage
  monte --> monte: permutation, inspection FPN
  en_stock --> en_intervention: envoyer_pneu_intervention
  en_intervention --> en_stock: retour (repare, rechape)
  en_stock --> reforme: reformer_pneu (motif)
  monte --> reforme
```

---

## P10. Stocks, achats et fournisseurs

| Rubrique | Contenu |
|---|---|
| 1. Situation actuelle | Fournisseurs `enregistrer_fournisseur`, `suspendre_fournisseur`, `evaluer_fournisseur` (D-059). Demande FDEM `enregistrer_demande_approvisionnement`, `traiter_demande_approvisionnement` ; consultations et offres (`creer_consultation`, `enregistrer_offre`, `selectionner_offre`). Bon de commande `enregistrer_bon_commande`, `soumettre_bon_commande`, `decider_bon_commande` (approbation, separation, delegation D-082), `annuler_bon_commande`, `solder_bon_commande`. Reception FRE `receptionner_bon_commande` -> `mouvement_stock` (D-053). Stocks : `mouvement_stock`, `inventorier_stock`, `annuler_mouvement_stock`, reservations (`reserver_stock`), fiches FST, FRS, FTR, FINV (D-174), saisies directes retirees (D-180). |
| 2. Problemes | Pas de separation saisie / validation des mouvements de magasin dans le registre (D-044), mais les fiches FST, FRS, FTR, FINV sont a double controle (D-144) : les deux regles coexistent selon la porte (A VERIFIER : plus de porte directe depuis D-180). Valorisation au prix saisi, pas de cout moyen pondere. |
| 3. Pratiques de reference | Demande, approbation, commande, reception, facture, paiement (rapprochement a trois voies) ; separation demandeur / approbateur / receptionnaire ; inventaire tournant avec ecart decide. |
| 4. Processus cible | Demande (FDEM), approbation, bon de commande (BON-CMD), reception (FRE), facture fournisseur, rapprochement a trois voies (a creer, doc 10 FD-07), ORDRE-PAIE ; sorties FST, retours FRS, transferts FTR et inventaires FINV a double controle ; referentiel articles et depots ecrit par fonctions serveur (fin des ecritures directes `stock_items`, `warehouses`). (rubrique ajoutee par la relecture du 2026-11-23) |
| 5. Acteurs | Demandeur (tout role), `logistician` (BC, reception), `director` (approbation selon droit), magasinier (FRE, FST, FRS, FTR, FINV), `accountant` (facture, paiement). |
| 6. RACI | doc 06, section 11 (P10) ; ecarts et arbitrages : doc 06, section 15 (rubrique ajoutee par la relecture) |
| 7. Donnees | `suppliers`, `demandes_approvisionnement`, `purchase_orders`, receptions, `stock_items`, `stock_movements`, `warehouses`, reservations, `achats_journal`. |
| 8. Formulaires | FDEM, page BC, FRE, FST, FRS, FTR, FINV. |
| 9. Documents | Bon de commande (logisticien, comptable, DG), PV-INV (logisticien puis comptable), ordre de paiement (P11). |
| 10. Validations | Approbation BC par une autre personne que le demandeur et le soumetteur ; fiches de stock a double controle. |
| 11. Notifications | « Bon de commande a approuver », « a receptionner » (`mes_validations`) ; `notifier_decision_achat`. |
| 12. Exceptions | Sortie superieure au stock (refus), reliquat (solde motive), reception partielle, refus de lignes (motif), fournisseur suspendu. |
| 13. Delais | Non consignes. |
| 14. Indicateurs | `bons_a_approuver`, valorisation des stocks, ruptures. |
| 15. Resultat | Chaque article recu provient d'un BC approuve, chaque sortie est rattachee a un engin ou un OT. |
| 16. Criteres d'acceptation | Aucun stock negatif ; reception jamais au-dela de la commande ; un mouvement issu d'une reception ne s'annule que par l'annulation de la reception. |

```mermaid
flowchart LR
  A["FDEM"] --> B["Consultation, offres"] --> C["BC brouillon"] --> D["Soumis"]
  D --> E{"Approbation (autre personne)"}
  E -->|rejet motive| C
  E -->|approuve| F["FRE reception"] --> G["mouvement_stock (entree)"]
  G --> H["FST sortie, FTR, FRS"] --> I["FINV inventaire"]
  F --> J["Facture fournisseur -> paiement (P11)"]
```

---

## P11. Contrats, decomptes, facturation, encaissements, paiements

| Rubrique | Contenu |
|---|---|
| 1. Situation actuelle | Dossier contractuel journalise : `contrats`, `contrat_versions`, `contrat_tarifs` (unite par engin, D-033 ; `km_retour_vide_facturable`, D-043), `contrat_clauses`, `contrat_engagements`, `creer_avenant`, `modifier_tarif_par_avenant`. Clauses calculees `calculer_clauses`, decidees `decider_clause` (separation). Cote client CBG : `ouvrir_reconciliation` (base « recu » seulement, D-148), `actualiser_reconciliation`, `decider_ligne_reconciliation` (facturable ou exclue, motif ; acceptation du voyage), `cloturer_reconciliation`, garde un voyage = une reconciliation (D-086), `generer_facture` (une ligne par tarif a la tonne), `avancer_facture` (brouillon, a_signer, signee par `director` seulement, emise avec numero sans trou), `creer_avoir`, `enregistrer_encaissement`, `relancer`, `etat_creances`. Cote cout Neemba : `saisir_facture_fournisseur`, `controler_facture_fournisseur` (heures des FP validees, km des distances validees), `notifier_ecart_fournisseur`, `enregistrer_regularisation`. Paiements : `proposer_paiement`, `decider_paiement`, `enregistrer_execution_paiement`, `controler_paiement` (D-055 ; SIGTB n'execute aucun paiement). Decompte de location complet (minimum, franchise, arrondi, plafond) : modele specifie (`SIGTB_2.0_LOCATION_MODEL`), non applique tant que les parametres ne sont pas saisis (D-032). Document FACT-CBG (comptable puis DG avec cachet, D-175). |
| 2. Problemes | Deux signatures pour la facture CBG : `avancer_facture` (director, avant emission) puis document FACT-CBG sur facture `emise` (visa comptable, signature DG avec cachet). Contrats, tarifs et regle du retour a vide non saisis : km « non verifiables » (D-142 (5)), contrat non bloquant au Dispatch (D-164). Le rapport d'engagements D-031 lit encore `trips.km_start`/`km_end` (D-043 : « a aligner »). Factures fournisseurs saisies a la main (aucun import). |
| 3. Pratiques de reference | Contrat versionne avec date d'effet ; decompte calcule cote serveur, fonction pure des segments ; une ligne de facture remonte a ses pieces ; separation preparation / signature / emission ; avoir pour corriger ; rapprochement trois voies cote fournisseur ; controle a posteriori des paiements. |
| 4. Processus cible | Contrat versionne, tarifs par engin (D-033) saisis par avenant via fonction serveur ; reconciliation de periode, decision par ligne, cloture ; facture generee, une seule signature du DG par le circuit FACT-CBG (PROPOSITION P11-a), emission numerotee ; encaissement et relances ; cote fournisseur : facture Neemba controlee, bon a payer, decision, execution, controle a posteriori. (rubrique ajoutee par la relecture du 2026-11-23) |
| 5. Acteurs | `contract_manager` (dossier, reconciliation, facture, controle Neemba), `accountant` (visa des documents finance, encaissements selon droit), `director` (signature, approbation des paiements selon droit), CBG (client), Neemba (fournisseur). |
| 6. RACI | doc 06, section 12 (P11) ; ecarts et arbitrages : doc 06, section 15 (rubrique ajoutee par la relecture) |
| 7. Donnees | Tables citees ; `reste_a_payer`, `v_reste_a_payer`, `v_paiements_a_controler`, `etat_creances`, `dossier_financier`. |
| 8. Formulaires | Pages contrat, avenant, tarif par engin, reconciliation (decision par ligne), facture (actions), avoir, encaissement, relance, facture fournisseur, paiement. |
| 9. Documents | FACT-CBG, avoir, lettre de relance (a produire), ordre de paiement, etat contradictoire Neemba, lettre de contestation (a produire). |
| 10. Validations | Ligne de reconciliation : droit d'approbation `invoices` et separation ; facture : director seulement, jamais le preparateur ; paiement : approbation par une autre personne que le proposant, controle a posteriori par une troisieme. |
| 11. Notifications | « Facture a signer » (role director), paiements a approuver, a executer, a controler, clauses a decider, echeances de contrat (`mes_validations`). |
| 12. Exceptions | Anomalies bloquantes de reconciliation (base absente, ecart hors tolerance, litige, ticket en double, `acceptation_ecart`, `ecart_net_sigtb`), facture annulee (clauses rouvertes), ecart Neemba notifie, paiement rejete. |
| 13. Delais | Echeance = emission + delai du contrat (D-029) ; une facture sans echeance n'est jamais en retard. Periodicite de la reconciliation : mensuelle (D-029). |
| 14. Indicateurs | Creances, retards, ecarts Neemba detectes et recouvres, `paiements_a_controler`, `reste_a_payer_*`. |
| 15. Resultat | Une periode facturee a CBG, chaque ligne remontant a ses rotations, releves et tickets ; chaque paiement fournisseur justifie. |
| 16. Criteres d'acceptation | Un voyage dans une seule reconciliation ; tonnage facturable fige a la cloture ; facture emise immuable ; aucun montant sans tarif saisi. |

PROPOSITION P11-a : une seule signature du DG pour la facture CBG, portee par le circuit documentaire FACT-CBG, l'etat `signee` de la facture etant atteint par cette signature. Decision a demander (touche D-029 et D-175).

```mermaid
flowchart TD
  K["Contrat CBG, version, tarif tonne"] --> O["ouvrir_reconciliation (base recu)"]
  O --> A["actualiser_reconciliation (photo des voyages livres)"]
  A --> D["decider_ligne_reconciliation (facturable / exclue, motif)"]
  D --> CL["cloturer_reconciliation (tonnage fige)"]
  CL --> G["generer_facture (brouillon)"]
  G --> S["a_signer"] --> SG["signee (director)"] --> E["emise (FAC-AAAA-NNNN)"]
  E --> DOC["FACT-CBG : visa comptable, DG + cachet"]
  E --> EN["enregistrer_encaissement / relancer"]
  E --> AV["creer_avoir (meme circuit)"]
  subgraph Couts
    FF["Facture Neemba saisie"] --> CF["controler_facture_fournisseur"] --> NE["notifier_ecart / regularisation"]
    CF --> PP["proposer_paiement"] --> DP["decider_paiement (autre)"] --> EX["execution saisie"] --> CP["controler_paiement (tiers)"]
  end
```

---

## P12. HSE

| Rubrique | Contenu |
|---|---|
| 1. Situation actuelle | Incidents (numero INC) : `declarer_incident`, `analyser_incident`, `cloturer_incident` (cause et actions soldees), actions correctives `ajouter_action_corrective`, `solder_action_corrective` (D-054). Prevention : `programmes_inspection`, `inspections`, `constats_inspection`, `plans_prevention` (`signer_plan_prevention`, separation), `risques`, `dotations_epi` (D-068). Fiches FEV (constat : securite, incident, environnement, observation) et FACC (accident, double controle) (D-172). Centre de controle : accident, incident HSE grave, danger immediat en priorite critique, 15 min, validation par un tiers (D-161). Ecriture sous le module `trips` (D-054). |
| 2. Problemes | Propriete du module : les incidents s'ecrivent sous le droit `trips` alors que les fiches FEV/FACC sont rangees dans le module Incidents/HSE : deux proprietaires. Ecran Environnement lisant des tables non alimentees (revue constat 10). |
| 3. Pratiques de reference | Declaration immediate, qualification de gravite, enquete, actions correctives avec responsable et echeance, verification d'efficacite, plan de prevention signe avant intervention d'une entreprise exterieure. |
| 4. Processus cible | FEV (declaration immediate), qualification de gravite, FACC si accident, actions correctives avec responsable et echeance, verification d'efficacite, cloture ; module de droits `hse` (PROPOSITION P12-a) ; taux de frequence et de gravite seulement apres enregistrement des heures travaillees (FPR). (rubrique ajoutee par la relecture du 2026-11-23) |
| 5. Acteurs | `driver` (declare par tablette), chef de poste, `operations_manager` (qualifie, centre de controle), `director` (escalade, validation des critiques), responsable HSE (HYPOTHESE : pas de role HSE dans l'enum). |
| 6. RACI | doc 06, section 13 (P12) ; ecarts et arbitrages : doc 06, section 15 (rubrique ajoutee par la relecture) |
| 7. Donnees | `incidents`, `actions_correctives`, `inspections`, `plans_prevention`, `risques`, `dotations_epi`, `evenements_operationnels`, `dossiers_controle`. |
| 8. Formulaires | FEV, FACC, pages incident, action corrective, plan de prevention. |
| 9. Documents | FEV (T), FACC (D), plan de prevention signe. |
| 10. Validations | Cloture d'incident avec cause et actions soldees ; plan de prevention signe par un autre que le redacteur et les contributeurs ; dossier critique valide par un tiers. |
| 11. Notifications | Courriel pour critique, eleve et escalade (D-161) ; « Action corrective en retard », « Plan de prevention a signer » (`mes_validations`). |
| 12. Exceptions | Accident grave (escalade direction 15 min), danger immediat, action corrective non realisable (annulation motivee). |
| 13. Delais | 15 min critique, 30 min eleve, 60 min moyen (D-161) ; echeance de chaque action saisie. |
| 14. Indicateurs | `incidents`, `controles_non_conformes`, `actions_en_retard`. |
| 15. Resultat | Tout evenement HSE est declare, qualifie, traite et clos avec preuve. |
| 16. Criteres d'acceptation | Aucun incident clos sans cause ; aucun dossier critique clos sans validation par un tiers. |

PROPOSITION P12-a : un module de droits `hse` distinct de `trips`. Decision a demander (cree un module de droits ; migration additive).

```mermaid
flowchart LR
  D["FEV / FACC / tablette"] --> E["evenement_operationnel"] --> Q["Dossier centre de controle (qualification)"]
  Q --> I["declarer_incident"] --> A["analyser_incident"] --> AC["actions correctives"] --> S["solder (preuve)"] --> C["cloturer_incident"]
  Q -->|critique| V["validation par un tiers"] --> C
```

---

## P13. Documents

| Rubrique | Contenu |
|---|---|
| 1. Situation actuelle | Deux objets distincts (D-137) : la **fiche** (papier numerote du cycle D-089/D-138, quatre gestes : imprimer, remplir, saisir avec scan, valider par une autre personne ; etats visibles imprimee, saisie, validee, annulee, a corriger) et le **document** (moteur documentaire : familles collecte, controle, officiel ; modele versionne, circuit fige `documents_etapes`, numerotation `<CODE>-AAAA-NNNNN`, etats genere, en_signature, signe, attente_retour, retourne, controle, archive, a_corriger, remplace, annule ; `generer_document`, `generer_document_periode`, `signer_document`, `rattacher_document_signe`, `controler_document_retourne`, `archiver_document`, `corriger_document`, `annuler_document`). Visa du chef du module puis DG avec cachet physique pour l'officiel (D-137) ; cachets electroniques internes par service (D-141) ; PDF serveur immuable `documents_pdf` (D-177) ; pas de signature electronique qualifiee. Pieces jointes : bucket prive, `enregistrer_piece_jointe`, `confirmer_piece_jointe`, `annuler_piece_jointe` (D-083). |
| 2. Problemes | `mes_validations` ne contient ni fiches a valider ni documents a signer (fonction relue, `20261203120000`) : les signataires n'ont pas de file. Facture CBG signee deux fois (P11). Pas de registre global des fiches (voulu, D-137 point 4) : la vue d'ensemble passe par `v_fiches_origine` et les modules. |
| 3. Pratiques de reference | Un document = un numero, une version, une empreinte ; circuit fige a l'emission ; aucun auteur ne signe son document ; archivage apres retour du papier signe ; preuve distinguee (visa, signature manuscrite, cachet, image). |
| 4. Processus cible | Document genere sans ressaisie depuis des donnees validees ; circuit fige a la generation (visa du chef du module, puis DG avec cachet pour l'officiel) ; taches de visa et de signature dans la file unique (`mes_validations` completee) ; PDF serveur avec empreintes ; retour du papier signe scanne puis archivage ; correction par `corriger_document`. (rubrique ajoutee par la relecture du 2026-11-23) |
| 5. Acteurs | Chef du module (visa : `operations_manager`, `fleet_manager`, `maintenance_chief`, `logistician`, `accountant` selon le module, D-137), `director` (signature et cachet des officiels), `admin` (circuits, cachets), agents (fiches). |
| 6. RACI | doc 06, section 14 (P13) ; ecarts et arbitrages : doc 06, section 15 (rubrique ajoutee par la relecture) |
| 7. Donnees | `fiches_terrain`, `fiches_journal`, `documents_modeles`, `documents`, `documents_etapes`, `documents_signatures`, `documents_pdf`, `pieces_jointes`, cachets. |
| 8. Formulaires | `SaisieFiche` commune, pages d'action document (signer, refuser, retour correction, rattacher le retour, controler, archiver). |
| 9. Documents | 24 fiches (D-144, erratum FCBG maintenue D-145) ; officiels : rapport journalier, etat mensuel, etat de rapprochement CBG, facture CBG, PV d'inventaire, bon de commande, ordre de paiement, etat contradictoire Neemba. |
| 10. Validations | Fiche : autre personne que le saisisseur. Document : l'auteur ne signe pas, une personne ne tient pas deux etapes, celui qui rattache le retour ne le controle pas, garde MFA si `mfa_exige`. |
| 11. Notifications | `document_notifier` (existe) ; absent de `mes_validations` (constat). |
| 12. Exceptions | Document a corriger (version suivante), annule, refus de signature, retour non conforme, fiche annulee, reimpression = copie (meme numero). |
| 13. Delais | Delai par etape de circuit parametrable (D-137) ; valeurs non saisies. |
| 14. Indicateurs | Documents en attente de signature, de retour, d'archivage ; fiches saisies non validees par module. |
| 15. Resultat | Chaque donnee comptee vient d'une fiche validee ; chaque officiel est signe, cachete, retourne et archive. |
| 16. Criteres d'acceptation | Aucun document identique emis deux fois ; aucun archivage sans retour controle ; aucun contournement administrateur a la signature. |

```mermaid
flowchart LR
  subgraph Fiche
    F1["Imprimer (numero, code-barres)"] --> F2["Remplir sur papier"] --> F3["Saisir + scan"] --> F4{"Valider (autre personne)"}
    F4 -->|renvoi motive| F3
    F4 -->|validee| F5["Application par les fonctions metier"]
  end
  subgraph Document
    D1["generer_document (donnees figees, SHA-256)"] --> D2["Visa chef du module"] --> D3["Signature DG + cachet (officiel)"] --> D4["Attente retour papier"] --> D5["Retour rattache"] --> D6["Controle (autre personne)"] --> D7["Archive (PDF immuable)"]
  end
  F5 --> D1
```

---

## Synthese transverse

| Constat | Processus | Nature |
|---|---|---|
| Numero de ticket saisi par quatre portes | P04, P05 | Ressaisie |
| Cloture du shift par FCS et par le Dispatch | P02 | Ressaisie |
| Facture CBG signee deux fois | P11, P13 | Rupture de circuit |
| Statut administratif de rotation non materialise | P04 | Rupture de lisibilite |
| `CLOSED` non relie a la facture emise | P04, P11 | Rupture |
| `mes_validations` sans fiches, documents, distances, tares, lignes de reconciliation, anomalies de pesee, ecarts FER | Tous | Rupture de pilotage |
| km d'engagements sur `km_start`/`km_end`, controle sur distances validees | P04, P11 | Double source |
| Incidents sous droit `trips`, fiches HSE sous module HSE | P12 | Proprietaire multiple |
| Fonctions terrain sans role | Tous | Gouvernance |
