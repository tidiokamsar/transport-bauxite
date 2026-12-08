# Positions GPS par passerelle Traccar (R5, D-282)

Ce guide explique comment brancher un serveur Traccar sur SIGTB. Aucun fournisseur n'est déclaré connecté tant qu'aucune vraie position n'a été reçue et rattachée à un camion.

## 1. Principe

- Les traceurs des camions envoient leurs positions à un serveur Traccar (plus de 200 protocoles).
- Traccar transfère chaque position décodée à SIGTB, au format JSON (`forward.type json`).
- SIGTB reconnaît le terminal par son identifiant matériel. C'est le champ `device.uniqueId` de Traccar, en général l'IMEI. Il doit être identique à l'« identifiant matériel » de l'appareil dans SIGTB (Paramètres, Appareils).
- SIGTB rattache ensuite la position au camion associé à ce terminal à l'heure de capture. Il applique la politique de géolocalisation (D-151 : camion en poste ou service ouvert), puis la qualifie (bonne, imprécise, ancienne, aberrante).
- Chaque message reçu est inscrit au journal brut, compris ou non, avec son résultat. Ce journal est lisible par l'administrateur seulement et purgé après 30 jours. Le réglage `gps_bruts_conservation_jours` permet de changer cette durée.

Format vérifié le 2026-12-08 dans la documentation (https://www.traccar.org/forward/) et dans le code source de Traccar :
- `PositionForwarderJson` envoie `{ "position": ..., "device": ... }` ;
- les dates sont au format ISO 8601 ;
- la vitesse est en nœuds ;
- `accuracy` vaut 0 quand la précision est inconnue ;
- `valid` indique si le point est valide.

## 2. Ce que fait SIGTB de chaque message

| Cas | Résultat au journal brut | Position enregistrée |
| --- | --- | --- |
| Terminal inconnu de SIGTB | `terminal_inconnu` | Non. Enregistrer le terminal dans Appareils, puis l'associer à un camion. |
| Terminal suspendu, révoqué ou remplacé | `terminal_inactif` (avec le statut) | Non |
| Terminal non associé à un camion à l'heure de capture (remplacé, hors période) | `refusee`, motif `appareil_non_associe` | Non |
| Camion hors poste et sans service ouvert (D-151) | `refusee`, motif `hors_service` | Non |
| Point marqué invalide par le terminal | `refusee`, motif `fix_invalide` | Non |
| Message déjà reçu (Traccar réessaie après une erreur) | `deja_recue` | Non (aucun doublon) |
| Donnée transmise en différé (plus de 60 minutes) | `acceptee`, qualité `ancienne` | Oui, rattachée au camion associé à l'heure de capture |
| Message correct | `acceptee`, qualité calculée | Oui |
| Message illisible (sans terminal, champ invalide) | `invalide` | Non |

Tout message compris reçoit la réponse HTTP 200, même refusé : Traccar ne réessaie pas inutilement. Seules les erreurs d'authentification (401), de taille (413) et du serveur (500) font réessayer Traccar.

## 3. Mise en service (à faire par le propriétaire ou son prestataire)

1. **Clé de passerelle.**
   - Générer une clé longue et aléatoire, par exemple `openssl rand -hex 32`.
   - L'inscrire dans le fichier `.env` du serveur SIGTB : `SIGTB_PASSERELLE_TRACCAR_CLE=<clé>`.
   - Redémarrer le service `functions`.
   - Ne jamais la mettre dans le dépôt, ni dans une URL.
   - Sans cette clé, la route répond 503 : la passerelle est fermée.
2. **Traccar** : dans `traccar.xml`, renseigner les clés suivantes. Ce sont les seules utilisées, toutes documentées par Traccar.
   ```xml
   <entry key='forward.url'>https://<adresse SIGTB>/functions/v1/iot-ingestion/traccar</entry>
   <entry key='forward.type'>json</entry>
   <entry key='forward.header'>X-SIGTB-Passerelle: <clé></entry>
   <entry key='forward.retry.enable'>true</entry>
   ```
   L'en-tête n'est envoyé que vers l'URL globale `forward.url`. Ne pas régler d'URL propre à un terminal.
3. **Appareils** :
   - pour chaque traceur, créer l'appareil dans SIGTB (type « boîtier GPS » ou « traceur ») avec l'identifiant matériel égal au `uniqueId` déclaré dans Traccar ;
   - l'associer à son camion, avec la date d'effet.
4. **Contrôle** :
   - premier message réel : vérifier au journal brut le résultat `acceptee` et le bon camion ;
   - vérifier aussi la position sur la carte.
   - Le fournisseur n'est déclaré « connecté » qu'après ce contrôle.

## 4. Adaptateur de test sur fichier

- Route `/functions/v1/iot-ingestion/fichier-test`. Clé : `SIGTB_PASSERELLE_FICHIER_TEST_CLE`, absente par défaut (route fermée).
- Le fichier contient un tableau de messages au format Traccar.
- Les positions reçues par cette route sont **toujours marquées simulées** : qualité `aberrante`, motif `position_simulee`. Elles ne comptent jamais comme réelles et ne s'affichent jamais comme position actuelle.
- Envoi :
  ```
  SIGTB_PASSERELLE_FICHIER_TEST_CLE=<clé> node scripts/gps-fichier-test.mjs https://<adresse SIGTB>/functions/v1/iot-ingestion <fichier.json>
  ```
- Exemple synthétique, sans aucune position réelle : `supabase/functions/iot-ingestion/exemples/traccar-synthetique.json`.
- Un fichier réel anonymisé est attendu du propriétaire après la mise en service de Traccar. Pour l'anonymiser, remplacer les identifiants, les noms et le contact, et décaler les coordonnées.

## 5. Confidentialité

- **Finalités** : suivi des rotations et des camions en poste, contrôle des distances facturées, sécurité. Jamais de suivi d'une personne hors poste (D-151).
- **Accès** :
  - positions : selon `positions_lisibles` (D-151, D-156) ;
  - journal brut des passerelles : administrateur seulement.
- **Conservation** :
  - positions brutes : 12 mois (`gps_conservation_mois`), puis agrégats journaliers ;
  - journal brut : 30 jours (`gps_bruts_conservation_jours`).
  - Les purges sont des fonctions de service, journalisées, jamais déclenchées automatiquement par une migration.
- **Données retirées** : le téléphone et le contact du terminal ne sont pas conservés.

## 6. Engins Caterpillar (API AEMP)

Non branché : aucun accès AEMP n'est disponible à la date. L'accès doit être demandé au loueur ou à Caterpillar. Le connecteur se fera sur le même modèle : terminal reconnu, journal brut, mêmes règles.
