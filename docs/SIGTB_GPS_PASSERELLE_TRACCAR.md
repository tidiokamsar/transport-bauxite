# Positions GPS par passerelle Traccar (R5, D-282)

Ce guide explique comment brancher un serveur Traccar sur SIGTB. Aucun fournisseur n'est déclaré connecté tant qu'aucune vraie position n'a été reçue et rattachée à un camion.

Revue indépendante du 2026-12-08 intégrée : déploiement du code commun `_shared` (B1), message en erreur isolé (M1), simulation réservée aux terminaux de test (M2), journal brut réduit et purge planifiée (M3), règle de précision (M4), remplacement (M5), enregistrement d'un terminal (M6), performance de la supervision (M7).

## 1. Principe

- Les traceurs des camions envoient leurs positions à un serveur Traccar (plus de 200 protocoles).
- Traccar transfère chaque position décodée à SIGTB, au format JSON (`forward.type json`).
- SIGTB reconnaît le terminal par son identifiant matériel : le champ `device.uniqueId` de Traccar, en général l'IMEI. Il doit être identique à l'identifiant du terminal enregistré dans SIGTB (Flotte, Appareils, « Terminal relié par Traccar »).
- SIGTB rattache la position au camion associé à ce terminal à l'heure de capture. Il applique la politique de géolocalisation (D-151 : camion en poste ou service ouvert), puis qualifie la position (bonne, imprécise, ancienne, aberrante).
- Chaque message reçu est inscrit au journal brut, compris ou non, avec son résultat. Ce journal est lisible par l'administrateur seulement. Une tâche planifiée le purge chaque jour au-delà de 30 jours (réglage « GPS : conservation du journal des passerelles », `gps_bruts_conservation_jours`).

Format vérifié le 2026-12-08 dans la documentation (https://www.traccar.org/forward/) et dans le code source de Traccar :
- `PositionForwarderJson` envoie `{ "position": ..., "device": ... }` ; un objet absent n'est pas envoyé ;
- les dates sont au format ISO 8601, avec fuseau ;
- la vitesse est en nœuds (convertie en km/h par SIGTB) ;
- `accuracy` vaut 0 quand la précision est inconnue ;
- `valid` indique si le point est valide.

## 2. Ce que fait SIGTB de chaque message

| Cas | Résultat au journal brut | Position enregistrée |
| --- | --- | --- |
| Terminal inconnu de SIGTB | `terminal_inconnu` | Non. Enregistrer le terminal (section 3), puis l'associer à un camion. |
| Terminal enregistré mais pas encore associé | `terminal_inactif`, motif `en_attente` | Non |
| Terminal suspendu, révoqué ou remplacé | `terminal_inactif` (avec le statut) | Non, même pour un point capturé avant le remplacement (voir plus bas) |
| Terminal de type tablette | `refusee`, motif `type_non_passerelle` | Non : une tablette s'authentifie par son jeton |
| Capture hors de la période d'association du terminal | `refusee`, motif `appareil_non_associe` | Non |
| Camion hors poste et sans service ouvert (D-151) | `refusee`, motif `hors_service` | Non |
| Point marqué invalide par le terminal | `refusee`, motif `fix_invalide` | Non ; la dernière communication du terminal est mise à jour |
| Heure de capture absente | `invalide`, motif `capture_absente` | Non |
| Heure de capture illisible ou sans fuseau | `invalide`, motif `champ_invalide` | Non |
| Message déjà reçu (Traccar réessaie) | `deja_recue` | Non (aucun doublon) |
| Donnée transmise en différé (plus de 60 minutes) avec précision | `acceptee`, qualité `ancienne` | Oui, rattachée au camion associé à l'heure de capture |
| Point sans précision (`accuracy` à 0) | `acceptee`, qualité `imprecise` | Oui, mais non retenu par la supervision ni par les états de flotte (voir 2.1) |
| Vitesse, précision ou altitude au-delà des bornes de stockage | `acceptee` | Oui, sans cette valeur ; nommée dans `details.qualite_terminal.hors_bornes`, valeur reçue gardée au journal brut |
| Erreur d'enregistrement imprévue sur un message | `refusee`, motif `erreur_enregistrement_<code>` | Non ; les autres messages du lot sont traités |
| Message illisible (sans terminal, champ invalide) | `invalide` | Non |

Tout message compris reçoit la réponse HTTP 200, même refusé. Les autres réponses : 503 (passerelle fermée, clé non réglée sur le serveur), 401 (clé absente ou fausse), 400 (corps illisible), 413 (corps de plus de 1 Mo), 500 (erreur du serveur, y compris concurrence ou ressources : l'appel entier est annulé).

### 2.1 Règles tranchées (D-282)

- **Précision absente.** Beaucoup de boîtiers ne transmettent pas la précision. SIGTB n'en invente pas : la position est enregistrée `imprecise`. La supervision du Dispatch et les états de flotte ne retiennent que les positions `bonne` ou `ancienne` (`gps_position_qualifiee`). Conséquence pour le choix du matériel : préférer un boîtier et un protocole qui transmettent la précision, sinon ses positions resteront consultables mais jamais présentées comme position de travail. Une donnée différée sans précision reste `imprecise` (la précision prime sur le retard).
- **Remplacement d'un boîtier.** `appareil_remplacer` passe l'ancien terminal au statut `remplace` : tous ses messages sont ensuite refusés, y compris les points en mémoire capturés avant le remplacement. Avant de remplacer un boîtier, laisser Traccar vider sa mémoire et vérifier au journal brut que ses derniers messages sont `acceptee`.
- **Vitesse et cap à 0.** Traccar met 0 quand la valeur manque ; SIGTB ne peut pas distinguer ce 0 d'un arrêt ou d'un cap nord réels et le conserve. Précision et altitude à 0 deviennent « inconnues ».

### 2.2 Réessais de Traccar

Vérifié dans le code source (`PositionForwardingHandler`) :
- le réessai est **désactivé par défaut** : il faut `forward.retry.enable=true` ;
- activé, Traccar réessaie sur toute réponse autre que 2xx et sur toute erreur réseau : 10 essais au plus, délai doublé à partir de 100 ms (environ 100 s au total), 100 envois en attente au plus, puis abandon ;
- une coupure de SIGTB plus longue perd donc des points. Rattrapage : exporter les positions de la période depuis Traccar et les renvoyer par lots au format Traccar sur `/traccar` (même clé) ; les doublons sont reconnus (`deja_recue`).

## 3. Mise en service (à faire par le propriétaire ou son prestataire)

1. **Déploiement.** La mise à niveau du serveur copie les fonctions Edge, dossier commun `_shared` compris (`deploy/vps/copier-fonctions.sh`, appelé par `deploy/vps/r0/deployer.sh`), puis contrôle que `iot-ingestion` répond 401 sans clé. Elle installe aussi la tâche de purge `/etc/cron.d/sigtb-gps-bruts` (journal `/var/log/sigtb-gps-bruts.log`).
2. **Clé de passerelle.**
   - Générer une clé longue et aléatoire, par exemple `openssl rand -hex 32`.
   - La clé compte au moins 32 caractères et diffère de celle du fichier de test ; sinon la route reste fermée (503).
   - L'inscrire dans le fichier `.env` de la pile SIGTB : `SIGTB_PASSERELLE_TRACCAR_CLE=<clé>`.
   - Vérifier que le service `functions` de `docker-compose.yml` reçoit la variable (ligne `SIGTB_PASSERELLE_TRACCAR_CLE: "${SIGTB_PASSERELLE_TRACCAR_CLE:-}"`, présente dans `deploy/vps/docker-compose.yml` ; copier l'ancien fichier avant de le remplacer), puis `docker compose up -d functions`.
   - Ne jamais la mettre dans le dépôt, ni dans une URL.
   - Sans cette clé, la route répond 503 : la passerelle est fermée.
3. **Traccar** : dans `traccar.xml`, renseigner les clés suivantes, toutes documentées par Traccar.
   ```xml
   <entry key='forward.url'>https://<adresse SIGTB>/functions/v1/iot-ingestion/traccar</entry>
   <entry key='forward.type'>json</entry>
   <entry key='forward.header'>X-SIGTB-Passerelle: <clé></entry>
   <entry key='forward.retry.enable'>true</entry>
   ```
   L'en-tête n'est envoyé que vers l'URL globale `forward.url`. Ne pas régler d'URL propre à un terminal.
4. **Terminaux** (Flotte, Appareils) :
   - bouton « Terminal relié par Traccar » : identifiant égal au `uniqueId` déclaré dans Traccar, type (boîtier GPS ou traceur), site, motif. Le terminal est créé en attente, sans jeton (`gps_enregistrer_terminal`, journalisé) ;
   - sur sa fiche, action « Associer » : camion et date d'effet. Le terminal devient actif ;
   - une tablette ne s'enregistre jamais ainsi : elle passe par une invitation.
5. **Contrôle** :
   - premier message réel : vérifier au journal brut le résultat `acceptee` et le bon camion ;
   - vérifier aussi la position sur la carte et sa qualité (`bonne` attendue ; `imprecise` si le boîtier ne transmet pas la précision, voir 2.1).
   - Le fournisseur n'est déclaré « connecté » qu'après ce contrôle.

## 4. Adaptateur de test sur fichier

- Route `/functions/v1/iot-ingestion/fichier-test`. Clé : `SIGTB_PASSERELLE_FICHIER_TEST_CLE`, absente par défaut (route fermée).
- **Terminaux de test seulement** : l'identifiant doit commencer par `TEST-`, sinon le message est refusé (`terminal_non_test`). Un terminal `TEST-` s'associe à un camion d'essai, jamais à un camion réel : il met à jour la dernière communication de son terminal.
- Le fichier contient un tableau de messages au format Traccar ; l'heure de capture est obligatoire.
- Les positions reçues par cette route sont **toujours marquées simulées** : qualité `aberrante`, motif `position_simulee`. Elles ne comptent jamais comme réelles et ne s'affichent jamais comme position actuelle ; l'écran Capteurs les libelle « Simulée (fichier de test) ».
- Envoi, par lots de 500 messages et 900 000 octets au plus :
  ```
  SIGTB_PASSERELLE_FICHIER_TEST_CLE=<clé> node scripts/gps-fichier-test.mjs https://<adresse SIGTB>/functions/v1/iot-ingestion <fichier.json>
  ```
- Exemple synthétique, sans aucune position réelle (terminal `TEST-EXEMPLE-SYNTHETIQUE-1`) : `supabase/functions/iot-ingestion/exemples/traccar-synthetique.json`.
- Un fichier réel anonymisé est attendu du propriétaire après la mise en service de Traccar. Pour l'anonymiser : remplacer les identifiants par des `TEST-…`, retirer noms et contacts, décaler les coordonnées.

## 5. Confidentialité

- **Finalités** : suivi des rotations et des camions en poste, contrôle des distances facturées, sécurité. Jamais de suivi d'une personne hors poste (D-151).
- **Accès** :
  - positions : selon `positions_lisibles` (D-151, D-156) ;
  - journal brut des passerelles : administrateur seulement.
- **Données conservées au journal brut** : liste blanche de champs techniques (heures, validité, coordonnées, vitesse, cap, précision, altitude, satellites, HDOP, odomètre, contact moteur, alarme, batterie ; identifiant, statut et modèle du terminal). Jamais le nom, le téléphone, le contact ni les attributs du terminal, ni l'adresse, ni l'identifiant du conducteur. Les coordonnées et l'adresse d'un message **refusé** sont retirées : une position refusée n'est pas conservée (D-151).
- **Conservation** :
  - positions brutes : 12 mois (`gps_conservation_mois`), puis agrégats journaliers ;
  - journal brut : 30 jours (`gps_bruts_conservation_jours`), purge quotidienne `/etc/cron.d/sigtb-gps-bruts`.
  - Les purges sont journalisées (auteur, limite, nombre) et jamais déclenchées par une migration.

## 6. Engins Caterpillar (API AEMP)

Non branché : aucun accès AEMP n'est disponible à la date. L'accès doit être demandé au loueur ou à Caterpillar. Le connecteur se fera sur le même modèle : terminal reconnu, journal brut, mêmes règles.
