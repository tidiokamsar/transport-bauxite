# R3 : cartographie de l'existant (2026-12-07)

Releve en lecture seule sur `lot-r2/hsec` (apres R2), avant tout developpement
R3. Source : agent d'exploration, verifie par sondage. Les fonctions citees sont
dans leur derniere definition (migration la plus recente par nom de fichier).

| Element (06_JOURNEE_DE_REFERENCE) | Existe | Ou | Manque |
| --- | --- | --- | --- |
| Objectif partage | Oui | `objectifs_production`, `definir_objectif` (20261121160000) | Une regle unique Planification et Dispatch |
| Rotations necessaires | Partiel | `simuler_objectif`, `statistiques_rotation` (20261202110000), `besoin_shift` (20261121210000) | `besoin_shift` = capacite x hypothese saisie ; `statistiques_rotation` lit `coalesce(accepted_tonnage, net_weight_reception)`, pas `v_tonnage_voyages` |
| Ouverture, cloture, passation | Oui | `planifier_poste`, `ouvrir_poste`, `changer_etat_poste`, `cloturer_shift`, `cloturer_poste` (20261121210000), `valider_cloture_poste` (20261121140000), `cloturer_poste_consignes` (20270113090000) | Ouverture validee par le chef de poste ; reprise des anomalies du poste precedent ; bilan consolide (retours, exceptions) |
| Shift traversant minuit | Partiel | `plage_shift`, `fenetre_planification` | Gardes HSE et D-277 sur `planned_date >= current_date` ; `garde_controle_depart` sur la date calendaire |
| Neuf compteurs de preparation | Non | Sources eparses : `postes_equipe.present`, `aptitudes_chauffeurs`, `etat_operationnel_engin`, `controle_depart_du_jour`, `ressources_dispatch` | Une fonction de preparation |
| Sortie et retour base vie | Non | Aucune table ni fonction ; QR d'engin = adresse de sa fiche (D-233) | Pointages, autorisation, heure reelle, exception attribuee |
| Postes de pointage | Partiel | Saisie rapide D-262 (`avancer_voyage`) | Base vie, pesee, carburant ; AT_LOADING obligatoire (pas activable par site) ; `avancer_voyage` hors liste blanche de synchronisation |
| Trois heures par evenement | Partiel | `trip_events.survenu_le`, `enregistre_le` | Heure de saisie de l'appareil ; horloge incoherente refusee, jamais signalee |
| Rotations enchainees | Oui | `enchainer_voyage` (20261121100000), gardes de double affectation | Rien de bloquant |
| Ticket CBG et doublon | Oui | `tickets_pesee_cbg` (index unique), `rattacher_ticket_cbg` (20261121160000), pieces jointes | Rattachement automatique non verifie |
| Cinq tonnages | Oui (sources distinctes) | declare `releves_terrain_kogon.net` ; net CBG `tickets_pesee_cbg.net` ; rapproche `rapprochements_pesee` ; admissible `reconciliation_lignes.tonnage_base` puis `trips.accepted_tonnage` ; facture `facture_lignes.quantite` | Sous-charge et surcharge par rotation contre la capacite autorisee |
| Tare absente | Oui | `decider_affectation` (refus `tare_validee`, derogation motivee), `classe_tare_voyage` | Absence de NaN a l'ecran non verifiee |
| Controle apres service | Non | `releves_camion` (chauffeur, a deprecier D-264) | Pointage par un agent, comparaison au controle de depart |
| Immobilisation et Dispatch | Partiel | Gardes, `recommander_affectations`, `DispatchView` | `ressources_dispatch` liste encore l'engin immobilise |
| Recommandation et HSE | Non | `recommander_affectations`, `ressources_dispatch` | Ignorent `blocage_hse` et l'aptitude (le refus serveur fonctionne) |
| Auteur hors connexion | Partiel | File PWA par compte, `sync_traiter_lot` | Changement d'agent sur tablette partagee (R6) |
| Citerne (aire, mouvement, stock) | Partiel | Inventaire theorique et mesure (`saisir_inventaire_carburant`) | Controle d'aire et de mouvement (R4, R5) |

Contradiction relevee : `etat_operationnel_calcule` rend un camion disponible a la
cloture du poste sans pointage de retour (contraire a la verification 5).

## Ordre retenu pour R3 (dependances)

1. Pointages base vie (sortie, retour), exceptions attribuees, aucune remise a
   disponible automatique a la cloture.
2. Preparation du poste (neuf compteurs) et ouverture validee par le chef de poste ;
   reprise structuree des anomalies du poste precedent.
3. Fenetre du poste au lieu de `current_date` dans les gardes (shift C traversant
   minuit).
4. `ressources_dispatch` et `recommander_affectations` lisent le blocage HSE et
   l'aptitude ; regle unique des rotations necessaires sur le tonnage retenu.
5. Journee de reference jouee contre une vraie base : la transaction pgTAP fige
   `now()` ; le jeu est rejoue par etapes validees dans le conteneur de rejeu
   (`--garder`).

Etapes 9 (citerne), 13 (hors connexion, tablette partagee) et 14 (stock de la
citerne) dependent de R4 a R6 : R3 se declare termine hors ces etapes.
