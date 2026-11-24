# SIGTB : formules des indicateurs des tableaux de bord

Redige le 2026-11-24 (`date -u`). Reference des indicateurs affiches par le tableau de bord (`/tableau-de-bord`) :
vues par role (D-223 : Direction generale, Exploitation, Chef de parc, Finances) et vues par metier (D-251 proposee :
Dispatch, Production, Maintenance, Carburant, Pneumatiques, Stocks, Achats, HSE, Supervision).

Toute modification d'une formule passe par une migration additive et met ce document a jour dans la meme PR
(le test `src/components/Dashboard/tableauMetiers.test.ts` verifie que chaque code affiche ou produit par
`tableau_de_bord_metiers` figure ici).

## 1. Regles communes

| Regle | Application |
|---|---|
| Source serveur unique | Trois fonctions SECURITY INVOKER, `search_path` vide, executables par `authenticated` seulement : `indicateurs_pilotage` (D-057, D-068, D-192), `tableau_de_bord_indicateurs` (D-223, reprend la precedente), `tableau_de_bord_metiers` (D-251). Le navigateur ne calcule aucun indicateur ; il calcule seulement l'ecart a la periode precedente et a l'objectif. |
| Format de chaque ligne | domaine, code, libelle, valeur, unite, source, fiabilite, detail, periode (debut, fin), heure de calcul, nature (`periode` ou `instantane`), niveau de verite. |
| Absence de donnee | Population vide (aucun voyage, aucune cuve, aucun pneu...) : valeur NULL, fiabilite `sans_donnees`, detail qui dit pourquoi ; la carte dit quoi saisir et ouvre l'ecran de saisie. Jamais 0. Un compteur d'alerte sur une population non vide peut valoir 0 : c'est une mesure. |
| Droits | Domaine non lisible (`has_module_view` du lecteur, ou administrateur) : NULL « Non visible avec vos droits de lecture ». La RLS de chaque table lue s'applique (SECURITY INVOKER). |
| Site | Toujours le site de l'objet : voyage (site de depart), poste, fiche, cuve, depot, pneu, ordre de travail, incident, inspection, demande. Jamais `vehicles.site_id` dans D-251 : les camions servent tous les sites. Fonction `tdb_dans_perimetre(site_objet, site_filtre)` : avec un filtre, objet de ce site et site permis ; sans filtre, lecteur global (`site_permis(NULL)`, profil sans site ni affectation) ou site de l'objet permis. Un objet sans site ne compte que pour un lecteur global sans filtre (« Pieces sans site : lisibles par un profil global, sans filtre de site »). Un site filtre hors perimetre : NULL « Site hors de votre perimetre de lecture ». |
| Filtre engin | Un indicateur sans dimension engin rend NULL « Filtre engin sans objet pour cet indicateur », jamais une valeur non filtree. |
| Devises | Un montant par devise (une carte par devise, code suffixe `_<devise>`), jamais additionne entre devises. |
| Periode | Bornes comprises, un an au plus (erreur `22023` sinon). Bornes horaires : `[debut 00:00, fin + 1 jour 00:00)` en UTC de la base. |
| Nature | `periode` : calcule sur la periode, compare a la periode precedente de meme duree. `instantane` : etat a l'heure du calcul, sans tendance. |
| Niveau de verite | `officiel` (piece emise, signee), `valide` (rapproche ou valide par un humain), `provisoire` (saisi, non rapproche), `calcule` (derive de donnees saisies), `absent`. |
| Fiabilite | `mesure` (population complete), `partielle` (une partie de la population est exclue et comptee dans le detail), `sans_donnees`. |
| Tendance | Ecart et ecart en % a la periode precedente si les deux mesures existent ; couleur selon le sens favorable de la carte (hausse, baisse, neutre). |
| Alertes | Un compteur non nul d'une regle d'alerte mene a l'ecran de traitement. Vue metier : seulement les alertes de ses propres cartes. |

## 2. Indicateurs repris de `indicateurs_pilotage` (via D-223)

| Code | Formule et regle | Source | Unite | Nature | Verite |
|---|---|---|---|---|---|
| `voyages_livres` | nombre de voyages livres, acceptes, clotures ou en litige, date prevue dans la periode, site de depart | `trips` | voyages | periode | calcule |
| `tonnes_livrees` | somme du tonnage retenu, sinon provisoire, des voyages livres ; sans poids non comptes (fiabilite partielle). Melange retenu et provisoire : conserve tel quel (D-256) car il alimente la realisation des objectifs (D-023), la cloture de journee et `litres_par_tonne` ; toujours etiquete provisoire, jamais presente comme retenu | `v_tonnage_voyages` (D-192) | t | periode | provisoire |
| `tonnes_acceptees` | somme de `accepted_tonnage` des voyages acceptes ou clotures | `trips` | t | periode | provisoire |
| `objectif` | somme des tonnes cibles des objectifs actifs de journee (ou du shift) | `objectifs_production` (D-023) | t | periode | calcule |
| `realisation` | 100 x tonnes livrees / objectif | idem | % | periode | provisoire |
| `livres_sans_ticket` | voyages livres sans ticket CBG | `v_voyages_livres_sans_ticket` (D-050) | voyages | periode | calcule |
| `engins_actifs` | engins au statut actif (a l'heure du calcul) | `vehicles` | engins | instantane | calcule |
| `immobilisations_ouvertes` | immobilisations ouvertes sans fin | `immobilisations` (D-022) | engins | instantane | calcule |
| `heures_immobilisation` | somme des durees d'immobilisation comprises dans la periode (en cours : jusqu'a l'heure du calcul) | `immobilisations` | h | periode | calcule |
| `litres_distribues` | - somme des variations des distributions validees non annulees, cuve du site | `mouvements_carburant` (D-041) | L | periode | valide |
| `litres_par_tonne` | litres distribues / tonnes livrees | idem et `v_tonnage_voyages` | L/t | periode | provisoire |
| `interventions_en_retard` | interventions du loueur hors delai contractuel, non remises | `v_interventions_loueur` (D-049) | interventions | instantane | calcule |
| `incidents` | incidents survenus dans la periode | `incidents` | incidents | periode | calcule |
| `controles_non_conformes` | controles avant depart non conformes de la periode | `controles_depart` (D-054) | controles | periode | calcule |
| `actions_en_retard` | actions correctives echues non soldees | `v_actions_correctives_en_retard` | actions | instantane | calcule |
| `bons_a_approuver` | bons de commande soumis | `purchase_orders` (D-053) | bons | instantane | calcule |
| `paiements_a_controler` | paiements a controler a posteriori | `v_paiements_a_controler` (D-055) | paiements | instantane | calcule |
| `reste_a_payer` | reste a payer par devise (`reste_a_payer_<devise>`) | `v_reste_a_payer` (D-055) | devise | instantane | calcule |

## 3. Indicateurs D-223 (`tableau_de_bord_indicateurs`)

| Code | Formule et regle | Source | Unite | Nature | Verite |
|---|---|---|---|---|---|
| `tonnes_retenues` | somme du tonnage des lignes de reconciliation facturables ; partielle si des voyages restent provisoires ou sans poids | `v_tonnage_voyages` (D-192) | t | periode | valide |
| `tonnes_provisoires` | somme du tonnage provisoire des voyages non retenus (jamais additionne au retenu) | idem | t | periode | provisoire |
| `part_retenue` | 100 x voyages retenus / voyages livres non exclus | idem | % | periode | calcule |
| `rotations_terminees` | voyages livres, acceptes ou clotures, date prevue dans la periode | `trips` | rotations | periode | calcule |
| `temps_cycle` | temps de cycle moyen, dimension globale ; partielle si toutes les rotations ne sont pas mesurees | `indicateurs_cycles` (D-162) | min | periode | calcule |
| `ecarts_releve_ouverts` | ecarts non concordants sans decision des releves CBG non annules chevauchant la periode | `ecarts_releve_cbg` | ecarts | periode | calcule |
| `factures_emises` | somme TTC des factures CBG emises (date d'emission), par devise | `factures` | devise | periode | officiel |
| `facturation_nette` | factures emises + avoirs emis (montants negatifs), par devise | `factures` | devise | periode | officiel |
| `encaissements` | somme des encaissements (date d'encaissement), par devise | `encaissements` | devise | periode | calcule |
| `factures_en_retard` | factures emises non soldees dont l'echeance est passee | `tdb_creances_ouvertes` | factures | instantane | calcule |
| `creances_ouvertes` | TTC + avoirs emis - encaissements des factures non soldees, par devise (comme `v_creances`) | `tdb_creances_ouvertes` | devise | instantane | calcule |
| `factures_neemba_a_controler` | factures du loueur au statut saisie | `factures_fournisseur` | factures | instantane | calcule |
| `ecart_neemba` | somme des ecarts de ligne (facture - attendu) des factures controlees dont la periode est incluse, par devise | `factures_fournisseur_lignes` (D-032, D-033) | devise | periode | calcule |
| `cout_par_tonne` | total reel / tonnes retenues des engins chiffres, par devise ; engins non chiffres exclus et comptes | `ratios_couts_engin` (D-197) | devise/t | periode | calcule |

Perimetre des pieces financieres (D-225, migrations `20261225090000` et `20261225091000`) : les factures Neemba n'ont pas de site (les camions servent tous les sites) ; `factures_neemba_a_controler` et `ecart_neemba` ne sont calcules que pour un profil global sans filtre de site, sinon NULL avec le motif « Factures Neemba reservees aux comptes sans site ». Les factures CBG et encaissements suivent le site de leur reconciliation. D-251 ne lit aucune facture Neemba.

## 4. Indicateurs par metier (D-251, `tableau_de_bord_metiers`)

### 4.1 Dispatch

Population : voyages dont la date prevue est dans la periode, site de depart = site filtre (RLS des voyages), engin filtre.

| Code | Formule et regle | Source | Unite | Nature | Verite |
|---|---|---|---|---|---|
| `disp_voyages_crees` | nombre de voyages planifies, tous etats ; detail : annules ou rejetes | `trips` | voyages | periode | calcule |
| `disp_taux_affectation` | 100 x voyages non annules portant un camion ET un chauffeur / voyages non annules ; sans objet avec un filtre engin | `trips` | % | periode | calcule |
| `disp_voyages_annules` | voyages annules ou rejetes ; detail : part des voyages planifies | `trips` | voyages | periode | calcule |
| `disp_voyages_interrompus` | voyages interrompus ou en litige | `trips` | voyages | periode | calcule |
| `disp_voyages_suspendus` | voyages non termines de la periode dont la derniere action est « suspension » | `suspensions_voyage` | voyages | instantane | calcule |
| `disp_suivi_recommandations` | 100 x decisions « acceptee » / toutes decisions d'affectation dont la date de decision est dans la periode (voyages lisibles) | `decisions_dispatch` (D-024) | % | periode | calcule |
| `disp_attente_chargement` | moyenne des durees entre l'evenement « arrivee au chargement » et l'evenement suivant « chargement » du meme voyage | `trip_events` | min | periode | calcule |
| `disp_attente_dechargement` | moyenne des durees entre « arrivee a destination » et l'evenement suivant « dechargement » | `trip_events` | min | periode | calcule |

### 4.2 Production

Population : voyages livres de `v_tonnage_voyages` (D-192), lignes de reconciliation exclues ecartees. Retenu et provisoire ne sont jamais additionnes (D-223, D-256) : un indicateur sur le retenu, un indicateur provisoire separe.

| Code | Formule et regle | Source | Unite | Nature | Verite |
|---|---|---|---|---|---|
| `prod_tonnes_par_voyage` | somme des tonnes retenues / voyages retenus ; partielle si des voyages sont provisoires ou sans poids (non comptes, au detail) ; masque sans lecture de la reconciliation | `v_tonnage_voyages` | t/voyage | periode | valide |
| `prod_tonnes_par_jour` | somme des tonnes retenues / jours ayant au moins un voyage retenu | `v_tonnage_voyages` | t/jour | periode | valide |
| `prod_tonnes_par_voyage_provisoire` | somme des tonnes provisoires (voyages non retenus) / ces voyages ; sans lecture de la reconciliation : « tonnage livre », nomme comme tel | `v_tonnage_voyages` | t/voyage | periode | provisoire |
| `prod_tonnes_par_jour_provisoire` | somme des tonnes provisoires / jours ayant au moins un voyage provisoire | `v_tonnage_voyages` | t/jour | periode | provisoire |
| `prod_voyages_sans_poids` | voyages livres sans ticket, pesee ni releve | `v_tonnage_voyages` | voyages | periode | calcule |
| `prod_objectifs_atteints` | 100 x objectifs de journee actifs echus (jusqu'a aujourd'hui) dont les tonnes livrees atteignent la cible / objectifs de journee echus ; sans objet avec un filtre engin | `objectifs_production`, `v_realisation_objectifs` | % | periode | provisoire |

### 4.3 Maintenance

| Code | Formule et regle | Source | Unite | Nature | Verite |
|---|---|---|---|---|---|
| `maint_dm` | 100 x (1 - somme des arrets techniques / somme des heures requises) sur les engins aux heures et causes mesurees ; partielle si un engin a une mesure partielle (cause non classee, poste illisible) | `disponibilite_engins` (D-197, T5-02) | % | periode | calcule |
| `maint_do` | 100 x (1 - somme des arrets toutes causes / somme des heures requises) | idem | % | periode | calcule |
| `maint_mtbf` | somme des heures de marche des engins ayant eu une panne / nombre de pannes commencees dans la periode | idem | h | periode | calcule |
| `maint_mttr` | moyenne des durees des pannes cloturees, ponderee par le nombre de pannes cloturees de chaque engin | idem | h | periode | calcule |

D-256 : `disponibilite_engins` borne les engins par `vehicles.site_id`, rattachement non fiable (les camions servent tous les sites). `maint_dm`, `maint_do`, `maint_mtbf` et `maint_mttr` sont donc `partielle`, motif au detail, des qu'un site est filtre ou que le lecteur n'est pas global.
| `maint_ot_ouverts` | ordres de travail ouverts ou en cours, non annules, site de l'ordre | `maintenance_orders` | ordres | instantane | calcule |
| `maint_ot_en_retard` | ordres ouverts ou en cours dont la date planifiee est passee (sans date : jamais en retard) | `maintenance_orders` | ordres | instantane | calcule |
| `maint_ot_clotures` | ordres termines dont la date de fin est dans la periode | `maintenance_orders` | ordres | periode | calcule |
| `maint_preventif_echu` | plans preventifs actifs dont la prochaine date est passee ; plans sans site : lecteur global sans filtre de site | `maintenance_schedules` | plans | instantane | calcule |

Limite : `disponibilite_engins` borne les heures requises par le site de l'engin (regle T5-02 a valider avec la maintenance et Neemba) ; avec un filtre de site, un camion rattache a un autre site n'y est pas compte.

### 4.4 Carburant

Site : celui de la cuve (`stockages_carburant.site_id`).

| Code | Formule et regle | Source | Unite | Nature | Verite |
|---|---|---|---|---|---|
| `carb_stock_cuves` | somme des soldes (mouvements valides) des cuves actives deja inventoriees ; partielle si une cuve n'a aucun inventaire valide (solde inconnu, exclue) | `v_stocks_carburant` | L | instantane | valide |
| `carb_cuves_sous_seuil` | cuves inventoriees dont le solde est inferieur au seuil d'alerte saisi | `v_stocks_carburant` | cuves | instantane | calcule |
| `carb_mouvements_a_valider` | mouvements au statut a valider (D-041) | `v_stocks_carburant` | mouvements | instantane | calcule |
| `carb_receptions` | somme des receptions validees non annulees, date du mouvement dans la periode | `mouvements_carburant` | L | periode | valide |
| `carb_ecart_inventaire` | somme des ecarts (mesure - theorique) des inventaires valides de la periode, signee | `inventaires_carburant` | L | periode | valide |
| `carb_litres_par_heure` | litres distribues valides / heures de marche des fiches validees ou archivees, sur les engins ayant les deux ; engins pointes sans distribution comptes et exclus | `mouvements_carburant`, `fuel_transactions`, `pointages_engins`, `fiches_terrain` | L/h | periode | calcule |

### 4.5 Pneumatiques

Site : celui du pneu (`tires.site_id`), ou de l'operation.

| Code | Formule et regle | Source | Unite | Nature | Verite |
|---|---|---|---|---|---|
| `pneus_montes` | pneus non reformes au statut monte | `tires` | pneus | instantane | calcule |
| `pneus_en_stock` | pneus au statut en stock ; sans objet avec un filtre engin | `tires` | pneus | instantane | calcule |
| `pneus_a_surveiller` | profondeur sous le seuil `pneu_profondeur_min_mm` ou inspection plus ancienne que `pneu_inspection_max_jours` | `v_pneus_a_surveiller` | pneus | instantane | calcule |
| `pneus_propositions_immobilisation` | propositions d'immobilisation au statut proposee (decision humaine attendue) | `pneus_propositions_immobilisation` | propositions | instantane | calcule |
| `pneus_inspections` | inspections non annulees de la periode | `v_pneus_operations_effectives` | inspections | periode | calcule |
| `pneus_reformes` | reformes non annulees de la periode | `v_pneus_operations_effectives` | pneus | periode | calcule |
| `pneus_cout_km` | somme des couts (achat + rechapages et reparations) / somme des km des pneus dont les deux sont connus, vie entiere ; pneus montes non chiffres exclus et comptes | `v_pneus_indicateurs` | GNF/km | instantane | calcule |

### 4.6 Stocks

Site : celui du depot (`warehouses.site_id`) ; les vues de stock ne lisent que les depots visibles.

| Code | Formule et regle | Source | Unite | Nature | Verite |
|---|---|---|---|---|---|
| `stock_articles_sous_seuil` | articles actifs a seuil minimal saisi dont la quantite libre (stock - reserve) des depots du perimetre est > 0 et <= seuil | `v_stock_disponibilite`, `stock_items` | articles | instantane | calcule |
| `stock_articles_en_rupture` | articles actifs a seuil minimal saisi dont la quantite libre est <= 0 | idem | articles | instantane | calcule |
| `stock_valeur` | somme de la quantite valorisee x cout moyen pondere ; partielle si une ligne est non ou partiellement valorisee | `v_valorisation_stock` | GNF | instantane | calcule |
| `stock_reservations_actives` | reservations au statut active | `v_reservations_stock` | reservations | instantane | calcule |
| `stock_sorties` | mouvements de sortie non annules de la periode, depot d'origine du perimetre | `stock_movements` | mouvements | periode | calcule |
| `demandes_appro_a_traiter` | demandes d'approvisionnement au statut a traiter, site de la demande | `demandes_approvisionnement` | demandes | instantane | calcule |

### 4.7 Achats

Site : celui du depot de livraison du bon ; un bon sans depot ne compte que pour un lecteur global sans filtre. Montants en GNF : convention du module Achats (`montantGnf`), le bon ne porte pas de devise.

| Code | Formule et regle | Source | Unite | Nature | Verite |
|---|---|---|---|---|---|
| `achat_bc_approuves` | bons approuves dont la date de decision est dans la periode (y compris recus ou soldes depuis) | `purchase_orders` | bons | periode | calcule |
| `achat_montant_engage` | somme des totaux calcules par le serveur des memes bons | `purchase_orders` | GNF | periode | officiel |
| `achat_livraisons_en_retard` | bons approuves ou partiellement recus dont la date de livraison prevue est passee | `purchase_orders` | bons | instantane | calcule |
| `achat_consultations_ouvertes` | consultations ouvertes ; detail : dont la date limite est passee | `consultations_fournisseurs` | consultations | instantane | calcule |
| `achat_dettes_30j` | du (base - paye) des pieces de plus de 30 jours, par devise (`achat_dettes_30j_` + devise) ; pieces sans site : lecteur global sans filtre | `v_dettes_fournisseurs` | devise | instantane | calcule |

### 4.8 HSE

| Code | Formule et regle | Source | Unite | Nature | Verite |
|---|---|---|---|---|---|
| `hse_incidents_graves` | incidents de gravite grave ou critique survenus dans la periode, site de l'incident | `incidents` | incidents | periode | calcule |
| `hse_incidents_ouverts` | incidents ouverts ou en analyse | `incidents` | incidents | instantane | calcule |
| `hse_inspections_realisees` | 100 x inspections realisees / inspections prevues dans la periode (jusqu'a aujourd'hui), non annulees | `inspections` | % | periode | calcule |
| `hse_inspections_en_retard` | inspections planifiees dont la date prevue est passee | `inspections` | inspections | instantane | calcule |
| `hse_epi_a_renouveler` | dotations remises dont l'echeance de renouvellement tombe dans 30 jours ou est passee | `v_epi_a_renouveler` | dotations | instantane | calcule |
| `hse_habilitations_a_renouveler` | habilitations non revoquees expirant sous 30 jours sans renouvellement enregistre, site du chauffeur | `v_habilitations_a_renouveler` | habilitations | instantane | calcule |
| `hse_infractions` | infractions enregistrees (non annulees) survenues dans la periode, site de l'infraction | `infractions_chauffeur` | infractions | periode | calcule |

### 4.9 Supervision (chef de poste)

| Code | Formule et regle | Source | Unite | Nature | Verite |
|---|---|---|---|---|---|
| `sup_postes_clotures` | 100 x postes clotures ou valides / postes non annules des jours echus (avant aujourd'hui) de la periode | `postes` | % | periode | calcule |
| `sup_postes_ouverts` | postes ouverts ou en cours | `postes` | postes | instantane | calcule |
| `sup_postes_a_valider` | postes clotures en attente de validation | `postes` | postes | instantane | calcule |
| `sup_fiches_a_controler` | fiches a l'etat saisie terminee ou a controler (cycle D-089) | `fiches_terrain` | fiches | instantane | calcule |
| `sup_fiches_a_corriger` | fiches a l'etat a corriger | `fiches_terrain` | fiches | instantane | calcule |
| `sup_fiches_non_retournees` | fiches remises a l'agent ou en utilisation dont le jour est passe | `fiches_terrain` | fiches | instantane | calcule |
| `sup_ecarts_rotation` | ecarts de rotation au statut a traiter, voyage du perimetre (depart ou arrivee) | `ecarts_rotation` | ecarts | instantane | calcule |
| `sup_anomalies_pesee` | anomalies de pesee non cloturees ; detail : dont gravite haute | `anomalies_pesee` (D-081) | anomalies | instantane | calcule |

## 5. Vues et indicateurs affiches

| Vue | Par defaut pour | Cartes |
|---|---|---|
| Direction generale | `director`, `admin` | tonnes retenues et provisoires, realisation, rotations, facturation brute et nette, encaissements, creances, cout par tonne, ecart Neemba, L/t |
| Exploitation | `operations_manager`, autres | tonnes, objectif, realisation, rotations, cycle, sans ticket, ecarts CBG, part retenue |
| Chef de parc | `fleet_manager` | engins, immobilisations, heures d'immobilisation, interventions, carburant, L/t, cout par tonne, incidents |
| Finances | `accountant`, `contract_manager` | facturation, encaissements, creances, retards, part retenue, Neemba, reste a payer, cout par tonne |
| Dispatch | (onglet) | 4.1 + `rotations_terminees`, `temps_cycle` |
| Production | (onglet) | `tonnes_retenues`, `tonnes_provisoires`, `objectif`, `realisation`, `voyages_livres`, `part_retenue` + 4.2 |
| Maintenance | `maintenance_chief` | 4.3 + `immobilisations_ouvertes`, `interventions_en_retard` |
| Carburant | (onglet) | `litres_distribues`, `litres_par_tonne` + 4.4 |
| Pneumatiques | (onglet) | 4.5 |
| Stocks | `logistician` | 4.6 |
| Achats | (onglet) | `bons_a_approuver`, `reste_a_payer` + 4.7 + `demandes_appro_a_traiter` |
| HSE | (onglet) | `incidents`, `actions_en_retard`, `controles_non_conformes` + 4.8 |
| Supervision | (onglet ; aucun role « chef de poste » dans l'enum) | 4.9 + `livres_sans_ticket`, `rotations_terminees` |
