# SIGTB : moteur d'événements opérationnels (lot 8)

Date : 2026-11-22 (`date -u`). Décision : D-159. Migration : `supabase/migrations/20261203110000_evenements_terrain.sql`. Tests : `supabase/tests/database/83_evenements_terrain.test.sql` (47 assertions). Contrats Android : `docs/SIGTB_API_CONTRACTS.md` sections 7.1, 7.2 et 8. État : développé et testé sur le rejeu des migrations ; non fusionné, non déployé ; sortie du lot sur tablette réelle (A8 de D-150).

## 1. Rôle

Un événement opérationnel est un **fait daté** venu du terrain ou d'un calcul serveur, conservé tel que reçu et **qualifié par une personne** avant toute décision. Il ne crée jamais d'objet métier et ne change jamais l'état d'un voyage (CDC directeur 11, D-138 « rien ne compte avant validation »). Le traitement (acquittement, affectation, escalade, création d'une immobilisation, d'un incident HSE ou d'une demande d'intervention par les fonctions existantes) relève du Centre des décisions (lot 9).

Existant vérifié et conservé : `trip_events` (transitions d'un voyage), `alerts` (registre des alertes, D-068), `incidents` (HSE), `immobilisations` (pièce de facturation Neemba), `postes_evenements` (main courante du poste). Aucun ne porte un fait brut à qualifier : la nouvelle table est en amont, sans les modifier.

## 2. Modèle

| Objet | Contenu |
|---|---|
| `evenements_types` | Catalogue écrit par migration : type, libellé, sources admises, module de lecture, gravité par défaut, qualification requise, déclarable par la tablette |
| `evenements_operationnels` | Type, source (`chauffeur`, `gps`, `dispatch`, `voyage`, `maintenance`, `hse`, `georeperage`, `systeme`), gravité, module, camion, chauffeur, rotation, service, appareil, site, description, `donnees`, position éventuelle (avec son heure de capture), `capture_le` (heure du fait, jamais remplacée), `recu_le` (serveur), auteur, émetteur et `client_id`, `source_table` et `source_id`, qualification, objet rattaché, levée de condition |
| `evenements_operationnels_journal` | Append-only : création, qualification, rejet, doublon, rattachement, levée |
| `v_evenements_operationnels` | Lecture (security_barrier) : périmètre, libellés, nombre de photos ; position masquée hors lecteurs D-151 |

Types livrés : `panne` (maintenance, élevée), `accident` (critique), `anomalie`, `probleme_chargement` (moyenne), `observation`, `pause_debut`, `pause_fin`, `arrivee_declaree` (information), `arret_prolonge`, `perte_communication` (GPS, moyenne), `reprise_communication` (GPS, information). Les types sans qualification requise (pauses, arrivée, reprise) naissent `non_requise`.

**Événements géographiques (lot parallèle, `20261203100000`)** : ils s'inscrivent sans changer ce modèle : ajout de leurs types (`entree_zone`, `sortie_zone`...) dans `evenements_types`, source `georeperage`, `source_table` = table des présences de zone, `source_id` = identifiant de la ligne ; l'index unique `(source_table, source_id, type)` garantit un événement par ligne source.

**Règles d'intégrité** : écriture par fonctions serveur seulement ; seules la qualification, le rattachement (une fois) et la levée (une fois) changent ; `rejete` et `doublon` sont définitifs ; aucune suppression (déclencheur), sauf la purge de démonstration (D-074, tables ajoutées à la liste opérationnelle de `deploy/vps/demo/purger.sql`).

**Idempotence** : `(emetteur, client_id)` unique (`appareil:<id>`, `compte:<uid>`, `systeme`), comme D-154.

## 3. Déclarations de la tablette

`declarer_evenement_terrain`, `declarer_pause`, `declarer_arrivee` (contrat 7.2), sous le jeton `X-SIGTB-Jeton` :

1. appareil actif (`gps_appareil_requete`) ;
2. camion = association à l'heure de capture ; chauffeur et service = service ouvert à l'heure de capture (D-157) ;
3. un chauffeur ou un voyage déclaré incohérent est conservé dans `donnees.incoherences`, jamais substitué ;
4. position seulement avec son heure de capture ; heure future refusée ;
5. statut `a_qualifier` (ou `non_requise`), journal de création, dernière communication de l'appareil mise à jour.

Hors ligne : liste blanche `sync_operations_autorisees` (colonne `emetteurs` : `compte`, `appareil`), porte `appareil_synchroniser` (contrat 7.1). Le cœur du traitement des lots est `sync_traiter_lot`, partagé avec `synchroniser_saisies_mobile` (comportement des comptes inchangé, test 75 vert).

## 4. Photos

Type `evenement_operationnel` ajouté à `pieces_jointes` (`piece_resoudre_objet`, `piece_objet_lisible`). La tablette dépose par `appareil_enregistrer_piece`, téléversement storage, `appareil_confirmer_piece` (contrat 8) ; `pieces_jointes.appareil_id` désigne le déposant (`depose_par` NULL). Les politiques `sigtb_pieces_depot` et `sigtb_pieces_lecture` gardent leurs noms et leurs commandes ; elles passent par `piece_stockage_depot_permis` et `piece_stockage_lecture_permis` (règles des comptes inchangées, appareil limité à ses pièces). Taille et types inchangés.

## 5. Détection GPS

`detecter_evenements_gps(p_instant DEFAULT now())`, réservée au service, verrou consultatif, sur les positions qualifiées (`bonne`, `imprecise`, `ancienne`) de `positions_gps` :

| Détection | Règle | Heures |
|---|---|---|
| Arrêt prolongé | Dernière position du camion sous `gps_arret_kmh` (3) ; remontée des positions consécutives dans `gps_arret_rayon_m` (50 m) et sous la vitesse d'arrêt ; au moins 2 positions et `gps_arret_prolonge_minutes` (20) entre la première et la dernière capture ; fenêtre `gps_detection_fenetre_heures` (12) | `capture_le` = première capture de l'arrêt ; durée mesurée entre captures, jamais jusqu'à « maintenant » |
| Levée d'arrêt | Première position qualifiée en mouvement (vitesse ou sortie du rayon) après la dernière capture d'arrêt | Capture de cette position |
| Perte de communication | Tablette en service ouvert, aucune position reçue depuis `gps_perte_communication_minutes` (15) (référence : dernière réception, sinon ouverture du service) | `capture_le` = dernière capture reçue (NULL si aucune) ; `donnees.constate_le` = instant du constat |
| Reprise | Première position reçue après la perte : perte levée, événement `reprise_communication` | Réception et capture de cette position |
| Fin de service | Perte levée à la fermeture du service (motif `service_ferme`), ou au constat si le service a expiré (motif `service_echu_constat`) | Heure de fermeture, sinon constat |

Déduplication : un seul événement ouvert par camion pour `arret_prolonge` et `perte_communication` (index unique partiel), un événement par position d'origine (`source_table`, `source_id`). Les seuils sont des réglages `gps_*` (entiers, validés par `valider_reglage`). Les boîtiers sans service de tablette ne déclenchent pas de perte de communication (pas de service à surveiller) : à reprendre au lot télématique si nécessaire.

### Tâche du serveur

pg_cron n'est pas activé. Le script d'exploitation appelle la fonction chaque minute, par exemple dans la crontab de l'hôte :

```cron
* * * * * docker exec sigtb-db psql -U supabase_admin -d postgres -qAtc "select public.detecter_evenements_gps()" >> /var/log/sigtb/detection-gps.log 2>&1
```

(conteneur `sigtb-db`, comme `deploy/vps/creer-admin.sh` ; la purge `gps_purger_positions` attend la même tâche). La sortie JSON (`arrets`, `pertes`, `reprises`, `levees`, `instant`) sert de trace. La tâche n'est pas installée par ce lot.

## 6. Qualification et lecture

| Fonction | Effet |
|---|---|
| `qualifier_evenement(p_id, p_gravite, p_commentaire)` | `qualifie`, gravité révisée |
| `rejeter_evenement(p_id, p_motif)` | `rejete`, motif de 5 caractères au moins ; impossible si rattaché |
| `marquer_doublon_evenement(p_id, p_original, p_motif)` | `doublon` de l'événement d'origine (pas d'un doublon) |
| `rattacher_evenement(p_id, p_objet_type, p_objet_id, p_commentaire)` | Lien vers un objet existant (`immobilisation`, `incident`, `intervention_loueur`, `voyage`, `fiche`, `alerte`) créé par une décision humaine ; une fois |

Droits : exploitation (`operations_manager`) et administrateur, dans le périmètre site et camion ; sinon `42501` (rôle) ou `P0002` (hors périmètre, sans le révéler). Chaque décision est journalisée.

Lecture : types GPS selon D-151 (`positions_lisibles`) ; autres types : administrateur, module `trips` ou module du type ; toujours `site_permis` et `vehicule_permis`. Position masquée pour qui ne lit pas les positions.

Écran : Exploitation → « Événements terrain » (`#/evenements-terrain`), liste filtrable (qualification, gravité, type, source), fiche (informations, position sur `CarteCommune`, photos, historique). Lecture seule : les actions viennent au lot 9.

## 7. Écarts et suites

- Transmission de `X-SIGTB-Jeton` par storage-api à Postgres non vérifiée sur la pile : contrôle à faire avec `scripts/integration-stockage.sh` ; repli : route Edge de dépôt.
- Tâche de détection installée le 2026-11-22 : `/etc/cron.d/sigtb-evenements`, toutes les 5 minutes, journal `/var/log/sigtb-evenements.log`.
- Qualification et traitement dans le Centre des décisions : lot 9.
- Aucune donnée d'exemple d'événement (D-084) : les données de démonstration se chargent et se purgent sans changement.
