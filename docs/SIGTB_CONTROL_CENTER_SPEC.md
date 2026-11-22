# SIGTB : centre de contrôle (lot 9)

Date : 2026-11-22 (`date -u`). Décision : D-160. Migration : `supabase/migrations/20261203120000_centre_controle.sql` (additive, idempotente, appliquée deux fois au rejeu). Tests : `supabase/tests/database/84_centre_controle.test.sql` (39 assertions), `src/components/Decisions/centreControle.test.ts`. État : développé et testé au rejeu ; non fusionné, non déployé.

## 1. Rôle

Le « Centre des décisions » (D-068, vue `alerts`) devient le poste de commandement opérationnel (CDC directeur 11), sans second module. Il traite dans **une file unique** :

- les événements opérationnels du lot 8 (`evenements_operationnels`, D-159) : déclarations des tablettes, détections GPS ;
- les alertes D-068 (`alerts`, écrites par `actualiser_alertes`) ;
- plus tard les événements géographiques (lot 7, `20261203100000`) et les types à venir (incident HSE grave, danger immédiat, retard, incohérence de rotation, départ) : ils entrent par `evenements_operationnels` avec leur type et leur source ; leurs règles existent déjà (type texte, sans dépendance à leur migration).

Le système signale et notifie ; une personne décide. Aucune opération métier n'est déclenchée automatiquement.

## 2. Modèle

| Objet | Contenu |
|---|---|
| `dossiers_controle` | Un dossier par événement à traiter ou par alerte : numéro `CC-AAAA-nnnnnn`, origine, type, source, règle, priorité, camion, chauffeur, voyage, site, heure du fait (`detecte_le`, jamais remplacée), ouverture, échéance de prise en charge, état, auteurs et heures de chaque étape, affectation (personne ou rôle) et consigne, résolution, validation, clôture et motif, niveau de relance |
| `dossiers_controle_journal` | Chronologie append-only : ouverture, qualification, rejet, doublon, priorité, notification, rappel, escalade, acquittement, affectation, intervention, action métier, résolution, refus, validation, clôture, clôture sans action |
| `dossiers_controle_objets` | Objets métier créés ou rattachés depuis le dossier (immobilisation, incident, intervention du loueur, voyage), append-only |
| `regles_controle` (+ journal) | Règles configurables (section 4) |
| `centre_controle_capacites` | Capacités par rôle (section 5) |
| `canaux_notification`, `gabarits_notification`, `notifications_sortie` | Canaux, gabarits, file de sortie des canaux externes (section 6) |
| `v_file_controle` | Lecture (security_barrier) : périmètre de l'objet source, libellés, délai dépassé, `pour_moi`, position masquée hors D-151, photos, objets liés |

Intégrité : écriture par fonctions serveur seulement ; aucune suppression (déclencheurs) ; un dossier clos ou rejeté ne change plus ; origine immuable ; contraintes de table : motif de 5 caractères pour rejeter ou clore sans action, résolution décrite, séparation `valide_par <> resolu_par` quand la règle l'exige. Purge de démonstration : tables ajoutées à `deploy/vps/demo/purger.sql`.

## 3. Cycle

```
détection / déclaration (événement D-159, alerte D-068)
  -> a_qualifier (événement à qualifier)  --rejeter (motif) / doublon-->  rejete
  -> ouvert (alerte, notification)
  -> acquitte (prise en charge : arrête les relances)
  -> affecte (personne ou rôle, consigne ; notification)
  -> en_intervention (démarrage ou première action métier)
  -> resolu (résolution décrite)  --refuser (motif)-->  en_intervention
  -> cloture (validation par un tiers si la règle l'exige ; directe sinon)
clôture sans action (motif) possible avant la résolution, si aucune action n'a été engagée
```

| Fonction | Capacité | Effet |
|---|---|---|
| `qualifier_dossier(id, priorite, commentaire)` | qualifier | a_qualifier -> ouvert ; événement qualifié (gravité = priorité retenue), journal D-159 |
| `rejeter_dossier(id, motif)` | qualifier | -> rejete ; événement rejeté |
| `marquer_doublon_dossier(id, original, motif)` | qualifier | -> rejete ; événement doublon de l'original |
| `changer_priorite_dossier(id, priorite, motif)` | qualifier | priorité révisée, motif au journal |
| `acquitter_dossier(id)` | acquitter (ou affecté) | ouvert -> acquitte ; alerte D-068 `acknowledged` |
| `affecter_dossier(id, utilisateur, role, consigne)` | affecter | -> affecte (réaffectation possible) ; personne active du périmètre, ou rôle |
| `demarrer_intervention_dossier(id, commentaire)` | intervenir (ou affecté) | -> en_intervention |
| `executer_action_dossier(id, action, parametres)` | intervenir (ou affecté) | voir section 7 |
| `resoudre_dossier(id, resolution)` | intervenir (ou affecté) | -> resolu (validateurs notifiés) ou cloture si pas de validation |
| `valider_dossier(id, commentaire)` | valider | resolu -> cloture ; refus si séparation et même personne ; alerte résolue |
| `refuser_resolution_dossier(id, motif)` | valider | resolu -> en_intervention ; auteur notifié |
| `cloturer_dossier_sans_action(id, motif)` | cloturer | -> cloture sans action ; alerte résolue avec le motif |

Hors périmètre : `P0002` (« Dossier introuvable », sans le révéler) ; capacité absente : `42501` ; état incompatible : `22023`. Les fonctions D-159 (`qualifier_evenement`...) et D-068 (`prendre_en_compte_alerte`, `resoudre_alerte`) restent valides : un déclencheur fait suivre le dossier (qualification, rejet, acquittement ; une alerte résolue avec motif clôt le dossier, traçé « via resoudre_alerte »).

## 4. Règles et priorités

Champs (CDC 5.4) : `code`, `libelle`, `origine` (événement ou alerte), `type_evenement`, `source` (NULL = toute source), `conditions` (reconnue : `{"gravites": [...]}`), `seuil` et `unite_seuil` (documentaires ; la détection reste celle de la source, réglages `gps_*` et seuils D-068), `duree_minutes`, `site_id` (périmètre ; NULL = tous), `priorite`, `ouvrir_dossier`, `roles_destinataires`, `delai_prise_en_charge_minutes`, `escalade_roles`, `escalade_delai_minutes`, `validation_requise`, `separation_resolution_validation`, `actif`, `a_confirmer`. Choix de la règle : la plus spécifique (site, puis source, puis conditions). Écriture : `enregistrer_regle_controle(jsonb)` (administrateur, journal `regles_controle_journal`).

Priorité d'un dossier : celle de la règle, sauf si la gravité déclarée par la source est plus sévère (jamais abaissée). Sans règle : gravité de l'événement, ou pour une alerte `critical` -> critique, `warning` -> moyenne, `info` -> information ; destinataire par défaut l'exploitation ; validation et séparation pour critique et élevée.

**Valeurs confirmées par le propriétaire le 2026-11-22 (D-161)** ; plancher par priorité `centre_controle_priorites` appliqué à chaque dossier (déclencheur `dossiers_controle_exigences` : délai le plus court de la règle et de la priorité, validation par un tiers jamais abaissée, y compris quand la priorité est relevée à la qualification ou par changement motivé) :

| Priorité | Règles | Délai de prise en charge | Escalade | Clôture |
|---|---|---|---|---|
| Critique | accident, incident HSE grave, danger immédiat | 15 min | direction après 15 min | validation par un tiers |
| Élevée | panne, immobilisation anormale (alerte `immobilisation_longue`), sortie de zone sensible (géorepérage) | 30 min | direction après 30 min | validation par un tiers |
| Moyenne | arrêt prolongé, perte de communication, retard, incohérence de rotation, anomalie, problème de chargement | 60 min | direction après 60 min | directe |
| Information | observation (dossier, sans délai) ; arrivée, départ, reprise GPS, pauses (pas de dossier) | aucun | aucune | directe |

## 5. Rôles (CDC 11.4)

| Rôle CDC | Rôle SIGTB | Capacités (confirmées, D-161) |
|---|---|---|
| Chauffeur | `driver` | Déclaration par la tablette (D-159) seulement |
| Centre de contrôle | `operations_manager` | qualifier, acquitter, affecter, intervenir, valider, clôturer |
| Dispatch | `fleet_manager` (et `operations_manager`, D-012) | acquitter, affecter, intervenir |
| Maintenance | `maintenance_chief` | acquitter, intervenir (et tout dossier qui lui est affecté) |
| Responsable d'exploitation (escalades) | `director` (Directeur Général) | acquitter, affecter, valider, clôturer |
| Administrateur | `admin` | toutes, plus la configuration (règles, capacités, canaux) |

Neemba (obligations contractuelles) : par la demande d'intervention au loueur ; pas de compte Neemba (portail sur déclencheur, CLAUDE.md section 9). `definir_capacite_centre(role, capacite, accorde)` (administrateur). Lecture : `site_permis` et `vehicule_permis` partout (via le périmètre de l'événement ou de l'alerte) ; un dossier affecté est lisible par son affecté dans son site.

## 6. Notifications

- **Application** (actif) : table `notifications` (D-056), accusé de lecture par `marquer_notifications_lues`. Anti-doublon : `cle_unicite` unique par destinataire (`dossier:<id>:ouverture`, `:rappel`, `:escalade`, `:affectation:<instant>`...). L'auteur d'un geste n'est pas notifié de son propre geste. Historique : journal du dossier (niveau, nombre de destinataires, courriel ou non).
- Destinataires : comptes actifs des rôles de la règle, dans le périmètre du site (même règle que `site_permis`). Un rôle sans compte dans le périmètre ne produit aucune notification inventée ; la relance est tout de même journalisée (`destinataires: 0`).
- **Rappel et escalade** : `verifier_delais_controle(p_instant)` (service) et `actualiser_file_controle()` (écran) : dossier non acquitté après l'échéance -> rappel aux destinataires (niveau 1) ; après le délai d'escalade -> escalade aux rôles d'escalade (niveau 2). Une seule fois chacun.
- **Courriel** (actif, D-161) : pour les dossiers **critiques et élevés** (toutes leurs notifications) et pour **toute escalade** ; moyenne et information : application seulement. Une ligne `notifications_sortie` au gabarit `dossier_controle` (objet `[SIGTB] <titre>`, corps en français, lien `https://sigtb.infranetgn.com/#/alerts/<dossier>`, aucune position, D-151) ; l'adresse est celle du compte, lue à l'envoi dans `auth.users`, jamais recopiée ni inventée. Paramètres techniques : `canaux_notification.parametres` (`url_application`, `tentatives_max` 5, `delai_reprise_minutes` 5, `peremption_heures` 24, `courriel_escalade`). Désactivation : `definir_canal_notification('courriel', false)` (administrateur).
- **Expéditeur** `deploy/vps/envoyer-courriels.sh` : `courriels_a_envoyer(lot)` réserve (FOR UPDATE SKIP LOCKED, verrou de 10 min) et rend destinataire, objet, texte ; envoi par le SMTP de GoTrue (variables `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASS`, `SMTP_ADMIN_EMAIL`, `SMTP_SENDER_NAME` du `.env` de la pile, jamais affichées) ; `marquer_courriel(id, envoye, erreur)` : envoyé ; échec avec reprise après 5 min × essai ; abandon après 5 essais. Une notification = un courriel au plus : un verrou expiré sans compte rendu (arrêt pendant l'envoi) abandonne la ligne au lieu de la renvoyer ; lignes de plus de 24 h et comptes sans adresse ou inactifs abandonnés. Fonctions réservées au service (`service_role`, `supabase_admin`). Journal sans adresse ni secret (identifiant de ligne, code d'erreur SMTP). `--essai` affiche les courriels en attente sans réserver ni envoyer.
- **SMS** (payant, arrêt D-069) et **push Android** (Firebase Cloud Messaging externe) : non activables (contrainte de table) ; à activer par décision du propriétaire et développement.

### Tâche du serveur

pg_cron n'est pas activé. Comme la détection GPS (D-159), dans la crontab de l'hôte :

```cron
* * * * * docker exec sigtb-db psql -U supabase_admin -d postgres -qAtc "select public.verifier_delais_controle()" >> /var/log/sigtb/centre-controle.log 2>&1
```

Expéditeur des courriels, toutes les 2 minutes (installé le 2026-11-22 : `/etc/cron.d/sigtb-courriels`, journal `/var/log/sigtb-courriels.log` ; rappels et escalades : `/etc/cron.d/sigtb-controle`, journal `/var/log/sigtb-controle.log`) :

```bash
sudo install -m 750 deploy/vps/envoyer-courriels.sh /opt/sigtb/outils/envoyer-courriels.sh
sudo /opt/sigtb/outils/envoyer-courriels.sh --essai
echo '*/2 * * * * root /opt/sigtb/outils/envoyer-courriels.sh >> /var/log/sigtb-courriels.log 2>&1' | sudo tee /etc/cron.d/sigtb-courriels
sudo chmod 644 /etc/cron.d/sigtb-courriels
```

Sortie JSON : `rappels`, `escalades`, `dossiers_ouverts` (rattrapage), `instant` ; `{"occupe": true}` si une vérification est déjà en cours. Non installée par ce lot. Sans la tâche, l'écran déclenche la même vérification à chaque ouverture (`actualiser_file_controle`). Les alertes D-068 ne sont recalculées que par un compte connecté (`actualiser_alertes` exige un profil).

## 7. Actions depuis un dossier

`executer_action_dossier(id, action, parametres)`, toujours sur décision humaine, par les fonctions existantes (leurs droits et contrôles s'appliquent) :

| Action | Fonction | Paramètres |
|---|---|---|
| `immobilisation` | `declarer_immobilisation` (droit maintenance) | `cause`, `imputation`, `description`, `reference_loueur` ; camion et début = ceux du dossier par défaut |
| `incident` | `declarer_incident` (droit exploitation) | `type`, `gravite`, `description`, `lieu` ; camion, chauffeur, voyage, site du dossier |
| `intervention_loueur` | `demander_intervention_loueur` (droit maintenance) | `canal`, `description`, `reference`, `delai_contractuel_heures` ; immobilisation = la dernière liée au dossier |
| `voyage` | rattachement | `trip_id` (périmètre `voyage_permis`) |

Le lien est conservé dans `dossiers_controle_objets` et, la première fois, sur l'événement (`objet_type`, `objet_id`, journal D-159 « rattachement »). Un dossier avec action engagée ne se clôt pas « sans action ».

## 8. Écran

Menu existant « Centre des décisions » (`#/alerts`), pages D-090 :

- **File** : triée par priorité puis ancienneté (clos à la fin) ; compteurs par priorité, délai dépassé, à qualifier, affectés à moi ; filtres (traitement, priorité, état, délai, affectation, origine), recherche, export ; panneau des autres décisions en attente (`mes_validations` hors centre).
- **Fiche** `#/alerts/<id>` : informations (fait, traitement, règle et mention « à confirmer »), chronologie, objets liés, position (`CarteCommune`, position passée, D-151), photos de l'événement ; actions autorisées selon capacités, état et affectation.
- **Pages d'action** `#/alerts/<id>/<action>` : qualifier, rejeter, doublon, priorité, acquitter, affecter (page d'affectation : personne ou rôle, consigne), démarrer, résoudre, valider, refuser, clore sans action (page de résolution et de clôture), immobilisation, incident, intervention, voyage.
- **Règles et notifications** `#/alerts/regles` : liste (recherche, filtres priorité et état, export), création `#/alerts/regles/nouvelle`, modification et réactivation `#/alerts/regles/modifier?code=`, désactivation motivée `#/alerts/regles/desactiver?code=` (pages D-090, `enregistrer_regle_controle`, journal avec motif) ; plancher par priorité ; canaux.
- **Mes validations** : « Dossier affecté à traiter » et « Résolution à valider » (séparation respectée).

## 9. Écarts et suites

- Saisie des règles : faite (D-161). Réglage par priorité : par `definir_priorite_controle` (administrateur), sans écran.
- Expéditeur courriel écrit (D-161) ; tâches cron (`verifier_delais_controle`, `envoyer-courriels.sh`) à installer sur le serveur ; envoi réel non éprouvé contre le SMTP de production.
- `resoudre_alerte` (D-068) : alignée sur D-161 (critique et élevée : « résolu, à valider », alerte résolue à la validation par un tiers).
- Sonnerie pour le critique (CDC 5.5) : non faite (l'application web n'a pas de canal sonore validé).
- Aucune donnée d'exemple (D-084).
