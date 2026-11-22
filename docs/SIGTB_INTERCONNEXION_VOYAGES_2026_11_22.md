# SIGTB : « Voyages et rotations », pivot du cycle de transport

Date : 2026-11-22 (`date -u`). État lu : `main`, commit `32a48ce`.
Nature : audit d'architecture fonctionnelle et technique, sans aucune modification du code.
Complète `docs/SIGTB_REVUE_FONCTIONNELLE_2026_11_22.md` (validée) sans la contredire : les fiches, le menu, les gabarits et les documents officiels restent traités par ses lots ; ce document ne traite que les liens entre le voyage et les autres modules.

Conventions. Le corps du texte s'adresse à un dirigeant ; les preuves techniques sont en fin de section. Tailles : S = quelques heures à un jour, M = deux à quatre jours, L = une semaine ou plus. Aucun chiffre, seuil ni nom réel n'est proposé. Limite : tout a été lu dans le code ; rien n'a été rejoué sur le serveur.

Principe retenu, déjà écrit dans D-088 : le voyage (`trips`) est l'objet central, aucun module n'en fait de copie, et chaque module garde sa responsabilité. Ce document vérifie si cette promesse est tenue de bout en bout.

---

## 1. Synthèse

### Ce qui est déjà interconnecté et fonctionne

Le voyage est déjà le pivot, côté serveur. Il ne change d'état que par deux fonctions contrôlées, chaque étape est inscrite dans un journal qui ne s'efface pas, et une vue unique rassemble pour un voyage tout ce que les autres modules en disent (décisions du Dispatch, suspensions, fiches, tickets, relevé CBG, rapprochement, anomalies, pièces, vérifications). Au moment de l'affectation, le serveur refuse un camion immobilisé ou suspendu, un chauffeur au permis expiré ou non habilité, un engin de chargement immobilisé, une ressource déjà engagée, et un camion sans tare validée sauf dérogation motivée. Le ticket CBG est obligatoire pour enregistrer la pesée à l'arrivée ; un même ticket ne peut servir deux voyages ; un voyage ne peut entrer que dans une seule réconciliation ; la valeur CBG fait foi. Le contrôle de la facture Neemba au kilomètre refuse tout kilomètre non validé. Le cycle physique est bien séparé de la validation : un camion est libéré dès la livraison et peut enchaîner un nouveau voyage pendant que le précédent attend son rapprochement.

### Les ruptures réelles

1. **Deux « acceptations » qui s'ignorent.** Le voyage passe à « accepté » par un bouton, avec un tonnage tapé à la main, par toute personne qui a le droit d'écrire sur les voyages, sans regarder le rapprochement. La réconciliation, elle, décide « facturable » ou « exclue » ligne par ligne, sans jamais mettre à jour le voyage. La production « validée » et la facture peuvent donc diverger, et l'indicateur « Tonnes acceptées par CBG » affiche en réalité une saisie KOGON.
2. **Une panne après l'affectation n'arrête rien.** Le contrôle d'immobilisation et d'habilitation n'a lieu qu'au moment de l'affectation. Un camion immobilisé ou un chauffeur dont l'habilitation expire après l'affectation peut encore partir. Le Dispatch le signale dans un compteur « à réaffecter », mais le serveur laisse faire ; pendant le trajet, rien n'est même signalé.
3. **Le contrôle de la facture Neemba à l'heure compte des heures de fiches annulées ou non validées.**
4. **La fiche de rotation (FR) et le voyage vivent en parallèle.** La FR saisie n'alimente pas le voyage ; elle est seulement comparée à lui. La réconciliation cherche la fiche dans l'ancien circuit et signale « sans fiche » un voyage pourtant couvert par une FR du nouveau cycle.
5. **Une « pesée au départ » KOGON reste proposée à l'écran**, alors que KOGON ne pèse pas (D-081) ; son poids sert ensuite de repli dans les indicateurs.
6. **La page du voyage ne mène nulle part.** Camion, chauffeur et chargeuse sont du texte, pas des liens ; la ligne de réconciliation, la décision, la facture, la distance validée et les immobilisations pendant le voyage n'y figurent pas ; les compteurs affichés lisent deux colonnes que plus rien n'alimente.
7. **Plusieurs tableaux de bord mélangent provisoire et validé** (tonnes livrées, litres par tonne, coût du pneu à la tonne), et le bloc « litres rattachés à la rotation » ne peut jamais s'afficher : aucun plein n'est relié à un voyage.

Il n'y a pas de rupture qui justifie un bus d'événements : tous les modules vivent dans la même base et s'enchaînent par des fonctions transactionnelles. Ce qui manque, ce sont quelques contrôles au bon moment et quelques liens.

### Les 8 changements prioritaires

1. **L'acceptation des tonnes devient la décision de rapprochement** : décider « facturable » une ligne de réconciliation fait passer le voyage à « accepté » avec le tonnage retenu ; le bouton manuel disparaît. Taille M.
2. **Recontrôler les ressources au départ** : départ refusé si le camion ou la chargeuse est immobilisé, si le camion n'est plus disponible ou si le chauffeur n'est plus habilité ; alerte serveur pour un voyage en cours dont l'engin vient d'être immobilisé. Taille S.
3. **Contrôle Neemba à l'heure sur les seuls pointages de fiches non annulées et validées.** Taille S.
4. **La réconciliation reconnaît la FR du nouveau cycle et les justifications d'absence**, une fois que le lot B a fixé quelle source fait foi. Taille S.
5. **Retirer de l'écran la « pesée au départ »** et ne plus utiliser ce poids comme repli dans les indicateurs. Taille S.
6. **Dossier de rotation transversal** : chaque relation du voyage affichée avec un lien vers son module propriétaire. Taille M.
7. **Indicateurs à deux colonnes, provisoire et retenu**, partout où un tonnage sert de base ; retrait du bloc carburant par rotation. Taille M.
8. **Un journal métier lisible** : une vue de lecture qui nomme, dans le vocabulaire du métier, les événements déjà inscrits dans les journaux existants, sans nouvelle table. Taille S.

Preuves de la synthèse : `trips_garde_cycle`, `creer_voyage`, `avancer_voyage` (`20261110120000_cycle_voyage.sql`, redéfinie dans `20261111090000_fiches_terrain.sql`) ; `v_journal_voyage` (`20261121220000_operations_transport.sql`) ; `decider_affectation` et `controles_avant_affectation` (`20261127000000_lot2_controles_dispatch.sql`) ; `garde_dispatch_disponibilite` (`20261121210000_dispatch_control_center.sql`) ; `garde_habilitations_voyage` (`20261120101000_correctifs_revue_r2.sql`) ; `garde_reception_cbg` (D-078) ; `garde_voyage_une_reconciliation` (D-086) ; `actualiser_reconciliation` (`20261121180000_pesee_deux_sources.sql`) ; `cloturer_reconciliation` (`20261121190000_derogations_d082.sql`, aucune écriture sur `trips`) ; `controler_facture_fournisseur` (`20261115150000_releves_kilometriques.sql`) ; `saisir_ligne_rotation` et `controler_fiche` (`20261121215000_fiches_terrain_cycle.sql`) ; `src/components/Operations/DetailVoyage.tsx`, `EtapeVoyage.tsx`, `src/components/Trips/cycle.ts`.

---

## 2. Matrice d'interconnexion AVANT

États : **opérationnel** (règle serveur en place et branchée), **partiel** (en place avec un trou constaté), **absent**, **simulé** (aucun cas constaté).

| Paire | Ce qui circule | Mécanisme | État | Défaut constaté |
|---|---|---|---|---|
| Voyages <-> Dispatch | Création des voyages du plan, affectation camion, chauffeur, chargeuse ; réaffectation motivée ; suspension, reprise ; enchaînement après livraison | `preparer_voyages`, `confirmer_plan_shift`, `decider_affectation`, `affecter_voyage`, `affecter_en_groupe`, `enchainer_voyage`, `suspendre_voyage` ; journaux `decisions_dispatch`, `suspensions_voyage` ; garde `garde_dispatch_suspension` | Opérationnel | L'affectation ne change plus après le départ (voulu). Aucun défaut d'interconnexion. |
| Voyages <-> Flotte | Disponibilité du camion et de la chargeuse, tare de référence figée sur le voyage, capacité | `decider_affectation` (statut `active`, type), déclencheur `synchroniser_statut_vehicule` (un engin suspendu n'est jamais `active`), `figer_tare_voyage`, `tare_applicable` | Partiel | Contrôlé à l'affectation seulement. Un camion suspendu ou immobilisé après l'affectation peut encore partir (rupture 2). La fiche du voyage n'ouvre pas la fiche du camion. |
| Voyages <-> Chauffeurs | Permis valide et habilitations exigibles à la date du voyage ; un chauffeur, un camion par shift | `garde_habilitations_voyage` (sur `driver_id`, `planned_date`), `garde_dispatch_habilitations`, `habilitations_manquantes` | Partiel | Recontrôle absent au départ. Une révocation ou une expiration entre l'affectation et le départ n'est que signalée (« à réaffecter »). |
| Voyages <-> Maintenance | Immobilisation ouverte = affectation refusée ; remise en service = camion de nouveau disponible | `garde_dispatch_disponibilite`, `declarer_immobilisation`, `cloturer_immobilisation`, `valider_remise_en_service` | Partiel | Aucun effet sur un voyage déjà affecté ou en cours. Sans intervention Neemba, la même personne peut déclarer et clore l'immobilisation. |
| Voyages <-> Pneus | Coût du pneu au kilomètre, à l'heure, à la tonne ; proposition d'immobilisation après inspection, décidée par une personne | `v_pneus_indicateurs`, `pneus_propositions_immobilisation`, puis `declarer_immobilisation` | Partiel | La tonne vient des tickets saisis par KOGON, non rapprochés ; les heures des pointages de fiches non validées. |
| Voyages <-> Engins (chargeuses, pelle) | Chargeuse affectée au voyage ; heures pointées | `trips.loader_vehicle_id` ; `pointages_engins` (fiche FP) | Partiel | Aucun lien entre les voyages chargés par un engin et son pointage. Le contrôle Neemba à l'heure compte des pointages de fiches annulées (rupture 3). |
| Voyages <-> Carburant | Litres par camion et par période ; litres par rotation | `mouvements_carburant` validés, `situation_maintenance`, `indicateurs_de_rotation` (via `fuel_transactions.trip_id`) | Partiel (camion) ; absent (rotation) | Aucun écrivain ne renseigne `fuel_transactions.trip_id` : le bloc « litres de la rotation » est mort. Le bon grain est le camion sur la période, déjà calculé. |
| Voyages <-> Pesée CBG | Ticket au déchargement, pesée à l'arrivée, relevé officiel, rapprochement, anomalies, tolérance, tare de contrôle | `rattacher_ticket_cbg`, `saisir_rotation`, `garde_reception_cbg`, `importer_releve_cbg_v2`, `rapprocher_pesees`, `agir_anomalie_pesee`, `dossier_pesee` | Opérationnel | Interconnexion solide. Reste la « pesée au départ » KOGON (rupture 5) et les portes multiples du ticket (traitées par la revue, lot 4). |
| Voyages <-> Production | Rotations, tonnes provisoires et validées par camion, chauffeur, contrat, jour, shift, site | `consolidation_production`, `indicateurs_pilotage`, `command_center` | Partiel | « Validé » = voyage passé à la main en « accepté » (rupture 1). « Tonnes livrées » mélange accepté, reçu et poids de départ sous la fiabilité « mesuré ». |
| Voyages <-> Finance | Ligne de réconciliation par voyage, décision facturable ou exclue, facture ; kilomètres validés pour Neemba | `actualiser_reconciliation`, `decider_ligne_reconciliation`, `garde_voyage_une_reconciliation`, `controler_facture_fournisseur`, `valider_distance_voyage`, `dossier_financier` | Partiel | La décision de réconciliation ne revient pas sur le voyage. En base « accepté », la facture repose sur un tonnage tapé à la main. Le voyage n'affiche ni sa ligne, ni sa décision, ni sa facture. |
| Voyages <-> Mobile | Saisie des lignes de fiches (rotation, pointage, carburant, fiches métier) par lot idempotent | `synchroniser_saisies_mobile` (liste blanche) | Absent côté client | La fonction serveur existe, aucun écran ni application ne l'appelle. Le voyage lui-même n'avance pas par le mobile (`avancer_voyage` hors liste blanche). Application mobile hors ligne : plus tard. |

Preuves : `20261121210000_dispatch_control_center.sql` (`garde_dispatch_disponibilite`, `a_reaffecter` dans `indicateurs_dispatch`, ne regarde que l'état `ASSIGNED`) ; `20261118210000_flotte.sql` (`synchroniser_statut_vehicule`, `remettre_en_service_vehicule`) ; `20261110210000_immobilisations.sql` (`declarer_immobilisation` : aucune lecture de `trips`) ; `20261120101000_correctifs_revue_r2.sql` (`cloturer_immobilisation` : séparation exigée seulement si une intervention Neemba est ouverte) ; `20261121230000_pneus_cycle_de_vie.sql` (`v_pneus_indicateurs`, tonnes depuis `tickets_pesee_cbg.net`, pointages `f.statut <> 'annulee'`) ; `20261121215000_fiches_terrain_cycle.sql` (`saisir_carburant`, `valider_fiche`), `20261120100000_correctifs_revue.sql` et `20261118210000_flotte.sql` (`saisir_plein`) : insertions `fuel_transactions` sans `trip_id` ; `20261128140000_lot8_command_center_tracabilite.sql` (`indicateurs_de_rotation`, jointure sur `ft.trip_id`) ; `20261128110000_lot5_consolidation_production.sql` (valide = `ACCEPTED`/`CLOSED`) ; `20261122090000_sync_mobile_idempotent.sql` et `20261122120000_fiches_t5_vague1.sql` (liste blanche) ; aucune occurrence de `synchroniser_saisies_mobile` dans `src/`.

---

## 3. Contrôles croisés demandés

| Contrôle | Où il est appliqué aujourd'hui | Ce qui manque |
|---|---|---|
| Camion immobilisé | Serveur, à l'affectation : `garde_dispatch_disponibilite` refuse un camion ou une chargeuse à immobilisation ouverte ; `decider_affectation` refuse un camion non `active`. Le Dispatch compte les voyages affectés à réaffecter. | Aucun refus au départ (`ASSIGNED` vers `AT_LOADING`), aucun signal pour un voyage en cours. |
| Chauffeur non habilité | Serveur, à l'affectation et à tout changement de chauffeur ou de date : `garde_habilitations_voyage`, `garde_dispatch_habilitations` ; permis contrôlé par `decider_affectation`. | Aucun recontrôle au départ ; la révocation après affectation n'est que comptée. |
| Ticket incohérent | Serveur : brut supérieur à la tare (`avancer_voyage`), ticket unique par voyage, pesée à l'arrivée impossible sans ticket (`garde_reception_cbg`), anomalies `ticket_double`, `net_superieur_capacite`, `ecart_releve_cbg`, `releve_cbg_ambigu`, `tare_non_validee` qui bloquent la ligne de réconciliation (`ligne_bloquee`). | Rien de bloquant. Le contrôle est complet. |
| Véhicule indisponible | Serveur, à l'affectation : statut `active` et type benne (`decider_affectation`), suspension administrative forcée hors `active` (`synchroniser_statut_vehicule`), affectation concurrente refusée. | Même trou qu'à la ligne 1 : rien après l'affectation. |
| Remise en service | Serveur : avec intervention Neemba, validation par une autre personne que celle qui a saisi la fin (`valider_remise_en_service`) ; la clôture remet le camion `active`. Remise en service administrative motivée et journalisée (`remettre_en_service_vehicule`). | Sans intervention Neemba, la même personne déclare et clôt. Relève du pilote FRET déjà prévu (revue, lot 10). |
| Carburant non validé | Serveur : seuls les mouvements `valide` comptent dans `situation_maintenance`, `indicateurs_pilotage` (« Litres distribués (validés) ») et `indicateurs_de_rotation`. La fiche FC ne sort du stock qu'à sa validation. | Un plein saisi sans cuve crée une transaction sans mouvement, donc sans validation (dépannage traité par la revue, lot 8). |
| Tonne non acceptée | Serveur : en base « accepté », la ligne d'un voyage non accepté porte `non_accepte` et est bloquée. | L'acceptation elle-même n'est pas contrôlée : bouton manuel, tonnage libre, aucune séparation, aucun lien avec le rapprochement (rupture 1). |
| Kilométrage estimé non facturable | Serveur : `controler_facture_fournisseur` n'additionne que des distances validées ; un voyage sans distance validée ou sans règle de retour à vide rend la quantité « non vérifiable », rien n'est estimé. `valider_distance_voyage` exige un motif si la distance diffère de la mesure ou si la mesure manque. | Rien de bloquant. La page du voyage n'affiche pas la distance validée. |

Preuves : `20261110120000_cycle_voyage.sql` (`transition_voyage_autorisee`) et `20261111090000_fiches_terrain.sql` (`avancer_voyage` : aucun contrôle d'immobilisation, d'habilitation ni de statut du camion) ; `20261117120000_hse.sql` (contrôle avant départ exigé au passage `ASSIGNED` vers `AT_LOADING` seulement si le réglage `controle_depart_exige` vaut vrai) ; `20261121160000_defauts_bloquants_j1.sql` (`garde_reception_cbg`) ; `20261127100000_controle_tare_rapprochement.sql` ; `20261121180000_pesee_deux_sources.sql` (`ligne_bloquee`) ; `20261115150000_releves_kilometriques.sql` ; `20261118210000_flotte.sql` (`saisir_plein` : mouvement créé seulement si une cuve est donnée).

---

## 4. Événements métier

### Ce qui existe

SIGTB n'a pas de table d'événements générique ni de file de sortie. Il a mieux pour son usage : chaque domaine écrit son propre journal, dans la même transaction que l'opération, et ce journal ne se modifie ni ne s'efface.

| Événement cité par le propriétaire | Où il est déjà écrit |
|---|---|
| Mission affectée | `decisions_dispatch` (recommandation, affectation retenue, motif, auteur, heure) |
| Rotation démarrée, chargée, arrivée, déchargée, livrée | `trip_events` (état avant, état après, heure réelle, heure de saisie, auteur, origine, ticket, fiche) |
| Voyage suspendu, repris | `suspensions_voyage` |
| Ticket saisi, rectifié | `tickets_pesee_cbg`, `rectifications_tickets_pesee_cbg`, `releves_terrain_kogon` |
| Ticket rapproché | `rapprochements_pesee`, `passes_rapprochement_pesee`, `anomalies_pesee` et `journal_anomalies_pesee` |
| Production acceptée | `trip_events` (passage à `ACCEPTED`) ; décision de ligne dans `reconciliation_lignes` |
| Engin immobilisé, remis en service | `immobilisations_journal`, journal des interventions Neemba, `journal_flotte` |
| Carburant validé | `mouvements_carburant` (statut), journal des fiches |
| Fiche saisie, contrôlée, validée | `fiches_journal` |

La vue `v_journal_voyage` rassemble déjà, pour un voyage, une ligne par événement de ces sources, sans recopie. Les notifications existent (`notifications`, `notifier`) mais ne sont écrites que pour les achats, les paiements et la clôture de poste. Les alertes sont calculées à la lecture (`actualiser_alertes`) sur un catalogue de règles ; aucune ne porte sur un voyage engagé avec un engin immobilisé.

### Recommandation

**Ne pas créer de table d'événements avec consommateurs.** Une file d'événements se justifie quand un consommateur est hors de la base, quand un traitement doit être différé, ou quand plusieurs systèmes doivent recevoir le même fait. Aucun de ces cas n'existe : tous les modules lisent la même base, les réactions utiles doivent être immédiates et dans la même transaction (refuser un départ, faire passer un voyage à « accepté »), et toute intégration externe est soumise à l'accord du propriétaire. Une file ajouterait des consommateurs à rendre idempotents, des reprises sur erreur et un décalage entre l'opération et sa conséquence, c'est-à-dire exactement le risque que le système évite aujourd'hui.

Les ruptures constatées se ferment par trois moyens déjà utilisés dans le dépôt :
- **un appel direct dans la fonction transactionnelle** quand un fait doit en entraîner un autre (décision de rapprochement, puis acceptation du voyage : changement 1) ;
- **une garde** quand un fait doit en interdire un autre (immobilisation ouverte, puis départ refusé : changement 2) ;
- **une règle d'alerte** quand le fait dépend du temps ou doit seulement être porté à la connaissance de quelqu'un (voyage en cours sur un engin immobilisé : changement 2).

Pour le vocabulaire demandé, une **vue de lecture** `v_evenements_metier` (changement 8) donne à chaque ligne des journaux existants un code stable, en français et en minuscules comme le reste du dépôt (par exemple `voyage_affecte`, `rotation_demarree`, `ticket_rapproche`, `production_acceptee`, `engin_immobilise`, `engin_remis_en_service`, `carburant_valide`), avec l'objet, l'heure réelle, l'heure de saisie, l'auteur et le lien vers l'écran propriétaire. Elle sert au journal du Centre de pilotage et aux rapports, sans rien stocker.

Plus tard, si une intégration externe est décidée (portails, GPS), une table de sortie alimentée par cette même vue pourra être ajoutée à ce moment-là.

Preuves : aucune occurrence de `outbox`, `pg_notify` ni de table d'événements générique dans `supabase/migrations` ; `20261117180000_validations_notifications.sql` (`notifier` appelé par `notifier_decision_achat`, `notifier_decision_paiement`, `notifier_validation_poste` seulement) ; `20261121150000_decisions_hse.sql` et `20261121230000_pneus_cycle_de_vie.sql` (`catalogue_regles_alertes`, `actualiser_alertes`) ; `20261121220000_operations_transport.sql` (`v_journal_voyage`).

---

## 5. Séparation cycle physique / validation administrative

### État actuel

La séparation est en place et elle est correcte.
- Le camion et le chauffeur sont libérés dès que le voyage est livré : les gardes d'affectation ne considèrent comme engagés que les états du chargement au déchargement. `enchainer_voyage` part d'un voyage livré, accepté, clôturé, en litige ou rejeté.
- La livraison n'exige pas le ticket : un voyage peut passer du déchargement à « livré » sans pesée enregistrée ; seule la pesée à l'arrivée exige un ticket existant.
- La clôture du poste ne bloque que sur les voyages non terminés ; un voyage livré compte comme terminé.
- Le rapprochement, la réconciliation et l'acceptation se font ensuite, à n'importe quel moment, sans toucher au camion.

### Blocages ou fragilités

1. **L'acceptation est rangée dans le cycle physique.** Le bouton « Accepter le tonnage » est proposé sur la page du voyage, au même endroit que « Départ » ou « Livraison terminée ». C'est un acte administratif présenté comme une étape terrain (rupture 1, changement 1).
2. **Le départ à vide et le retour n'ont pas d'étape propre.** Le passage d'« affecté » à « au chargement » horodate l'arrivée au chargement, pas le départ à vide ; le retour à vide n'existe que comme distance validée (`validee_retour_km`). Ce n'est pas un blocage : l'heure de départ figure sur la FR. Ajouter des états changerait les transitions, les écrans et les tests pour un gain faible ; défaut proposé : ne pas en ajouter (section 9).
3. **Un voyage avancé à la main puis saisi par FR** : la FR ne réécrit pas le voyage, elle est comparée à lui (`controler_fiche` produit des écarts). Aucun blocage, mais deux sources sans règle de priorité affichée ; la revue la traite (lot 3, pilote FR).

Preuves : `20261121210000_dispatch_control_center.sql` (`garde_dispatch_disponibilite`, états engagés `AT_LOADING` à `WEIGHED_IN` et `INTERRUPTED` ; `cloturer_poste`) ; `20261121100000_dispatch_voyages.sql` (`enchainer_voyage`) ; `20261110120000_cycle_voyage.sql` (transition `UNLOADING` vers `DELIVERED`) ; `src/components/Trips/cycle.ts` (`ACCEPTED` : « Accepter le tonnage », phase `livre`) ; `src/components/Operations/EtapeVoyage.tsx` (champ tonnage accepté) ; `20261115150000_releves_kilometriques.sql` (`distances_voyage`).

---

## 6. Dossier de rotation transversal

### Ce qu'affiche aujourd'hui la page du voyage

La page `#/trips/<id>` compte douze onglets : synthèse (étape suivante, ticket et ses pièces, enchaînement, informations), dossier intégré (kilométrage mesuré, contrôle de pesée CBG, contribution aux indicateurs, pièces et fiches), affectations, étapes, chronologie, fiches métiers, tickets CBG (ticket saisi, relevé officiel, relevé KOGON), documents et preuves, incidents, anomalies, contrôles, historique. Deux boutons renvoient vers le Dispatch et vers les fiches.

### Ce qui manque

| Relation | Aujourd'hui | Cible : lien vers le module propriétaire |
|---|---|---|
| Camion, chauffeur, chargeuse | Nom en texte | Lien vers la fiche du véhicule, du chauffeur, de l'engin |
| Habilitations du chauffeur à la date | Seulement dans l'onglet contrôles | État affiché, lien vers les habilitations |
| Immobilisations pendant le voyage | Absent | Liste avec lien vers chaque immobilisation |
| Compteur au départ et à l'arrivée | Lit `km_start` et `km_end`, colonnes que plus rien n'alimente | Lire les relevés de compteur (le dossier intégré le fait déjà), retirer les deux champs |
| Distance validée, aller et retour | Absent | Valeur, auteur, motif, lien vers Kilométrage |
| FR qui couvre le voyage | Liste dans « fiches métiers » | Numéro cliquable et état de la fiche (revue, lot 2) |
| Ligne de réconciliation et décision | Absent | Anomalies, décision, motif, auteur, lien vers la réconciliation |
| Facture | Absent | Numéro et état, lien vers la facture |
| Carburant | Bloc par rotation, jamais alimenté | Retirer ; renvoyer vers les litres du camion sur la période |

La règle reste celle de D-121 et de la chaîne intégrée : une seule fonction de lecture, `dossier_rotation`, étendue par ajout ; aucune donnée recopiée ; un bloc hors des droits du lecteur vaut « non visible », jamais zéro.

Preuves : `src/components/Operations/DetailVoyage.tsx` (onglets, `nom(noms.vehicule, ...)` en texte, `voyage.km_start`, `voyage.km_end`) ; `routeDetail` utilisé par `Maintenance/DetailImmobilisation.tsx`, `Postes/DetailPoste.tsx` et d'autres pages, pas par `DetailVoyage.tsx` ; `src/components/Trips/DossierRotation.tsx` ; `20261128000000_lot3_dossier_rotation.sql` (aucune lecture de `distances_voyage`, `reconciliation_lignes`, `factures`, `immobilisations`) ; en-tête de `20261115150000_releves_kilometriques.sql` (« `trips.km_start` / `km_end` jamais alimentées »).

---

## 7. Tableaux de bord transversaux

| Tableau | Données | Calcul sur données non validées |
|---|---|---|
| Tableau de bord (accueil) | `indicateurs_pilotage`, lectures directes de `trips`, alertes | Oui : « Tonnes livrées » (accepté, sinon reçu, sinon poids de départ, sinon chargé) affiché « mesuré » ; « Tonnes acceptées par CBG » = saisie KOGON manuelle. |
| Centre de pilotage | `command_center` (indicateurs de pilotage et compteurs), `tracabilite_indicateur`, onglets de la chaîne intégrée | Mêmes indicateurs ; la consolidation distingue bien provisoire et validé, mais « validé » dépend de l'acceptation manuelle. |
| Tableau de bord du Dispatch | `indicateurs_dispatch` | « Tonnes transportées (tickets CBG saisis) » : non rapprochées, mais le libellé le dit. Acceptable. |
| Litres par tonne | Litres validés / « Tonnes livrées » | Oui : numérateur validé, dénominateur mélangé. |
| Pneus : coût à la tonne, à l'heure | `v_pneus_indicateurs` | Oui : tonnes des tickets saisis, non rapprochés ; heures de pointages non validés. |
| Contrôle de la facture Neemba à l'heure | Pointages | Oui, et plus grave : pointages de fiches annulées compris. |
| Situation maintenance | `situation_maintenance` | Non : litres validés, tonnes acceptées (sous réserve du changement 1), coûts par devise. |
| Vue générale des Opérations transport, « Mon tableau de bord » | Renvois et compteurs | Doublons traités par la revue (lots 1 et 15). |

À corriger : chaque tonnage qui sert de base affiche deux valeurs, « provisoire » (tickets saisis) et « retenu » (après décision de rapprochement), avec leur source ; aucun repli sur le poids de départ ; les ratios ne divisent que du retenu par du retenu ou du validé par du validé.

Preuves : `20261121150000_decisions_hse.sql` (`indicateurs_pilotage` : `tonnes_livrees`, `tonnes_acceptees`, `litres_distribues`, ratio litres par tonne) ; `20261121210000_dispatch_control_center.sql` (`indicateurs_dispatch`, `tonnes_transportees`) ; `20261121230000_pneus_cycle_de_vie.sql` (`v_pneus_indicateurs`) ; `20261115150000_releves_kilometriques.sql` (`controler_facture_fournisseur`, jointure `fiches_terrain` sans filtre de statut) ; `20261128120000_lot6_situation_maintenance.sql`.

---

## 8. Matrice APRÈS et plan en lots courts

### Matrice cible

| Paire | Cible | Changement |
|---|---|---|
| Voyages <-> Dispatch | Inchangé | Aucun |
| Voyages <-> Flotte | Disponibilité recontrôlée au départ ; liens vers la fiche du véhicule | I2, I6 |
| Voyages <-> Chauffeurs | Habilitations recontrôlées au départ ; lien vers le dossier | I2, I6 |
| Voyages <-> Maintenance | Départ refusé sur immobilisation ouverte ; alerte pour un voyage en cours ; remise en service à double contrôle (pilote FRET) | I2, I6, pilote FRET |
| Voyages <-> Pneus | Coûts calculés sur tonnes retenues et heures validées | I7 |
| Voyages <-> Engins | Contrôle Neemba sur pointages validés | I3 |
| Voyages <-> Carburant | Grain camion sur la période ; bloc par rotation retiré | I7 |
| Voyages <-> Pesée CBG | Inchangé, sans pesée au départ à l'écran | I5 |
| Voyages <-> Production | « Validé » = retenu au rapprochement | I1, I7 |
| Voyages <-> Finance | Décision de réconciliation = acceptation du voyage ; ligne et facture visibles sur le voyage | I1, I4, I6 |
| Voyages <-> Mobile | Inchangé ; client mobile plus tard | Aucun |

### Ordre

Les lots ci-dessous viennent **après** les lots déjà engagés de la revue fonctionnelle : lot A (menu), lot B (socle des fiches et pilote FR), puis pilotes FC, FRET et état mensuel de production. Ils ne touchent ni aux fiches, ni au menu, ni aux documents officiels.

| Lot | Contenu | Taille | Dépendances |
|---|---|---|---|
| I1. Acceptation par le rapprochement | `decider_ligne_reconciliation` fait passer le voyage livré à « accepté » avec le tonnage retenu, dans la même transaction, et « exclue » le fait passer en litige avec le motif ; `avancer_voyage` refuse le passage manuel à « accepté » ; le bouton disparaît de la page du voyage ; la base « accepté » n'est plus proposée pour une nouvelle réconciliation. Migration additive (redéfinition depuis la dernière définition). | M | Lot B (règle de priorité FR) ; décision 1 du propriétaire ; revue indépendante (argent, SECURITY DEFINER) |
| I2. Ressources au départ | Garde sur le passage « affecté » vers « au chargement » : camion et chargeuse sans immobilisation ouverte et disponibles, chauffeur habilité et au permis valide à l'heure du départ ; nouvelle règle d'alerte « voyage engagé sur un engin immobilisé » dans le catalogue existant. | S | Aucune ; revue indépendante (garde, SECURITY DEFINER) |
| I3. Contrôle Neemba sur pointages validés | `controler_facture_fournisseur` ne compte que les pointages des fiches validées ; les autres sont comptés à part et signalés « non vérifiable ». | S | Lot B (état « validée » des fiches) ; revue indépendante (argent) |
| I4. Fiche reconnue par la réconciliation | L'anomalie « sans fiche » lit la FR du cycle actuel et les justifications d'absence, plus l'ancien circuit seulement. | S | Lot B, pilote FR |
| I5. Pas de pesée KOGON à l'écran | Étape « pesée au départ » retirée de l'écran ; la transition reste lisible pour l'historique ; aucun repli sur ce poids dans les indicateurs. | S | Décision 2 du propriétaire |
| I6. Dossier de rotation transversal | Extension de `dossier_rotation` (distance validée, immobilisations pendant le voyage, ligne de réconciliation et décision, facture, habilitations à la date) ; liens vers les modules propriétaires ; compteurs lus dans les relevés ; retrait de `km_start`, `km_end` et du bloc carburant. | M | I1 pour la décision affichée ; lot B pour le lien vers la FR |
| I7. Indicateurs provisoire et retenu | `indicateurs_pilotage`, `command_center`, `v_pneus_indicateurs` : tonnes provisoires et retenues séparées, ratios homogènes, libellés exacts. | M | I1 |
| I8. Journal métier lisible | Vue `v_evenements_metier` (security_invoker, aucune table) sur les journaux existants, codes stables ; utilisée par le journal du Centre de pilotage. | S | Aucune |

Ordre conseillé : I2 et I8 dès la fin du lot A (indépendants) ; I3, I4, I1 après le lot B ; I5 sur décision ; I6 et I7 après I1. Tous restent dans J1 (recette) sauf I3 (J2, coûts) et I8 (J3, pilotage).

### Tests de bout en bout à rejouer dans le conteneur jetable

À écrire en pgTAP et rejouer par `npm run test:rls:rejeu` (rejeu des migrations sur base vierge). Les lots 2 à 9 de la chaîne intégrée (D-120 à D-130) n'ont aucun test propre (D-097) ; ces scénarios les couvrent aussi.

1. **Chaîne J1 complète** : affectation, départ, chargement, arrivée CBG, ticket, livraison ; enchaînement du camion sur un second voyage pendant que le premier attend ; import du relevé CBG, rapprochement, réconciliation, décision « facturable » ; le premier voyage passe à « accepté » avec le tonnage retenu ; clôture, facture ; la ligne de facture remonte au voyage, au ticket et au relevé.
2. **Panne après affectation** : camion affecté puis immobilisé ; départ refusé ; voyage compté à réaffecter ; remise en service validée par une autre personne ; départ accepté.
3. **Panne en route** : voyage en route, immobilisation déclarée ; alerte levée ; interruption motivée possible ; aucune acceptation automatique.
4. **Habilitation expirée entre affectation et départ** : départ refusé avec le motif.
5. **Ticket incohérent** : ticket en double, net supérieur à la capacité, écart avec le relevé CBG ; chaque cas bloque la ligne ; décision motivée seulement.
6. **Acceptation manuelle impossible** : passage direct à « accepté » refusé ; décision « exclue » : voyage en litige, tonnage non compté en production validée.
7. **Kilomètres et heures Neemba** : voyage sans distance validée, contrôle « non vérifiable » ; pointage d'une fiche annulée ou non validée non compté.
8. **Carburant non validé** : absent des litres et des ratios ; présent après validation.
9. **Indicateurs** : sur une période vide (année 2001), puis sur le scénario 1, tonnes provisoires et retenues distinctes et cohérentes avec la consolidation.

---

## 9. Ce que le propriétaire doit décider ou fournir

| N° | Point | Valeur par défaut proposée |
|---|---|---|
| 1 | L'acceptation des tonnes = décision « facturable » au rapprochement, et retrait de la base « accepté » pour les nouvelles réconciliations | Oui ; base « reçu » (valeur CBG, D-096). |
| 2 | La « pesée au départ » à l'écran | Retirée : KOGON ne pèse pas (D-081). À garder seulement si un pont-bascule existe au chargement. |
| 3 | Refus du départ pour camion immobilisé ou chauffeur non habilité au moment du départ | Refus sans dérogation pour l'immobilisation ; refus pour l'habilitation, la réaffectation restant possible. |
| 4 | Le contrôle avant départ obligatoire (réglage `controle_depart_exige`) | Laissé désactivé tant que la liste des points n'est pas saisie ; à activer ensuite. |
| 5 | Le retour à vide facturable, contrat par contrat | À fournir dans le dossier contractuel ; sans réponse, les kilomètres restent « non vérifiables ». |
| 6 | Les seuils des alertes (voyage livré sans ticket, immobilisation longue) | Aucun seuil inventé : alertes inactives tant qu'ils ne sont pas saisis. |
| 7 | Ajouter des étapes « départ à vide » et « retour » au cycle | Non : l'heure de départ est sur la FR, le retour est une distance validée. |
