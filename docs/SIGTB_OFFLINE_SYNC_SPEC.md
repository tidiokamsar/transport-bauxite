# SIGTB : synchronisation hors ligne (spécification, lot 4)

Date : 2026-11-22 (`date -u`). Décision : D-154 (reprend D-100, D-103, D-105 ; corrige AN-07 de `docs/SIGTB_AUDIT_EXISTANT.md`). Migration : `supabase/migrations/20261202100000_synchro_hors_ligne.sql`. Tests : pgTAP 75 (20 assertions) et 77 ; vitest `src/lib/accusesSync.test.ts`. État : **développé, testé sur conteneur jetable** ; non fusionné, non déployé ; sortie du lot sur tablette réelle (A8).

## 1. Porte unique

`POST /rest/v1/rpc/synchroniser_saisies_mobile` avec `{ "p_operations": [ ... ] }`, session GoTrue d'un compte actif. Même porte pour la PWA (`src/lib/offline.ts`) et l'application Android (lot 3). Signature inchangée depuis D-103.

Une opération :

```json
{ "client_id": "uuid v4 du terminal", "fonction": "saisir_ligne_rotation",
  "capture_le": "2026-11-22T07:37:00Z",
  "args": { "p_fiche_id": "uuid", "p_rang": 1, "p_ligne": { "trip_id": "uuid", "km_depart": 1000 } } }
```

- `args` : arguments nommés exactement comme ceux de la fonction serveur (`p_...`). Types lus dans le catalogue ; un paramètre inconnu est refusé (`42P02`) ; un paramètre absent prend sa valeur par défaut, ou NULL si la fonction n'en a pas (la fonction décide alors).
- Format historique D-103 accepté : `fiche_id` + `params` sans préfixe (`rang`, `ligne`) ; traduit en `p_fiche_id`, `p_rang`, `p_ligne`.
- `capture_le` : heure du terminal, conservée telle quelle dans le suivi ; jamais remplacée par `recu_le`.
- Lot : 200 opérations au plus (la PWA envoie par 50). Corps HTTP limité à 1 Mo par Caddy.

## 2. Liste blanche unique

Table `sync_operations_autorisees` (lecture par tout compte connecté, écriture par migration seulement). Colonnes : `fonction`, `famille`, `regle_conflit`, `codes_conflit`, `description`, `decision`, `actif`.

| Fonction | Famille | Règle de conflit | Codes de conflit |
|---|---|---|---|
| `saisir_ligne_rotation` (FR) | cycle_fiches | arbitrage | 22023, 23505, 23503, 23P01, 40001 |
| `saisir_pointage_fiche` (FP) | cycle_fiches | arbitrage | idem |
| `saisir_ligne_carburant` (FC) | cycle_fiches | arbitrage | idem |
| `saisir_ligne_fiche` (FIMM, FRET, FM, FSEC, FACC, FINC, FENV) | declaration_terrain | arbitrage | idem |
| `enregistrer_brouillon_fiche` | cycle_fiches | serveur_gagne | 22023, 40001 |
| `saisir_releve_terrain_kogon` | declaration_terrain | arbitrage | 22023, 23505, 23503, 40001 |

Ajouter une opération = une migration qui insère une ligne (et la fonction serveur qui fait le travail, avec ses droits de module, son périmètre site et son cycle). `declarer_incident` et `declarer_immobilisation` ne sont pas ouvertes directement : une déclaration terrain passe par une fiche métier (`saisir_ligne_fiche`) ou, au lot 8, par `declarer_evenement_terrain` (contrat `docs/SIGTB_API_CONTRACTS.md` section 7), jamais par création directe sans validation par une autre personne (D-138).

La PWA charge cette liste au démarrage (`offlineManager.chargerListeBlanche`) et la garde en cache local ; sa copie initiale ne sert qu'à refuser tôt. Le serveur décide.

## 3. Idempotence

- Clé : `(emetteur, client_id)` (index unique `uq_sync_mobile_emetteur_client`). `emetteur` = `appareil:<id>` si un appareil est authentifié, sinon `auteur:<uid>`.
- Un `client_id` déjà reçu du même émetteur n'est jamais réexécuté : accusé `deja_recu` avec le statut, le résultat et le motif d'origine.
- Un `client_id` déjà utilisé par un autre émetteur est refusé **pour cette ligne seulement** (code `client_id_conflit`) ; le reste du lot est traité (correction d'AN-07 : l'ancienne clé primaire globale faisait échouer tout le lot).
- Verrou consultatif par `client_id` : deux lots concurrents ne l'exécutent pas deux fois.

## 4. Accusés

Une entrée par ligne, dans l'ordre du lot :

```json
{ "rang": 1, "client_id": "...", "fonction": "...", "accuse": "accepte",
  "statut": "accepte", "code": null, "motif": null, "resultat": { "id": "uuid", "valeur": "uuid" },
  "reessayable": false, "regle_conflit": "arbitrage" }
```

| `accuse` | Sens | Archivé | Action du terminal |
|---|---|---|---|
| `accepte` | Exécutée | Oui | Retirer de la file |
| `deja_recu` | Déjà reçue ; voir `statut_origine` | Déjà | Appliquer le statut d'origine |
| `refuse` | Paramètres, droit, fonction hors liste, `client_id_conflit`, ou conflit sous règle `serveur_gagne` | Oui | Afficher le motif ; corriger = nouveau `client_id` |
| `refuse` + `reessayable: true` | Erreur technique passagère (40P01, 55P03, 57014, classes 08 et 53) | **Non** | Renvoyer plus tard avec le **même** `client_id` |
| `a_arbitrer` | Conflit sous règle `arbitrage` | Oui | Afficher ; une personne décide ; corriger = nouveau `client_id` |

`statut` répète `accuse` pour compatibilité. `resultat` contient `code` et `message` SQL en cas d'échec. Les anciens statuts archivés `ok` et `erreur` (D-103) sont renvoyés comme `accepte` et `refuse` dans `statut_origine`.

## 5. Sous-transactions

Chaque ligne s'exécute dans son propre bloc (point de sauvegarde) : l'échec d'une ligne annule ses seules écritures. Seules les erreurs du lot entier lèvent une exception : compte inactif (`42501`), lot non tableau ou de plus de 200 opérations (`22023`). Une ligne sans `client_id` ou sans `fonction` reçoit un accusé `refuse` (code `operation_invalide`) non archivé.

## 6. Conflits

- `serveur_gagne` : l'état du serveur est conservé, la saisie est refusée avec le motif « la version du serveur est conservée ». Exemple : brouillon de fiche d'une version périmée.
- `arbitrage` : la saisie est archivée `a_arbitrer` avec le message de la fonction ; rien n'est écrit ; une personne corrige (motif de correction, nouvelle saisie).
- Jamais d'écrasement silencieux : aucune règle ne réécrit une donnée existante ; une correction passe par la fonction métier et son motif.
- `42501` (droit, périmètre) est un refus, jamais un arbitrage (changement par rapport à D-103).

## 7. Suivi et diagnostic

Table `sync_mobile_operations` : `id`, `client_id`, `fonction`, `fiche_id`, `auteur`, `appareil_id`, `emetteur`, `recu_le`, `capture_le`, `statut` (`accepte`, `refuse`, `a_arbitrer`, et historiques `ok`, `erreur`), `resultat`, `motif`, `regle_conflit`. Lecture : l'auteur et les administrateurs (`lecture_auteur`) ; aucune écriture directe, aucune suppression.

Diagnostic : `select client_id, fonction, statut, motif, recu_le, capture_le from sync_mobile_operations order by recu_le desc` (l'administrateur voit tout, l'agent voit les siennes). Renvoyer un lot dont la réponse est perdue est sans risque : chaque ligne revient en `deja_recu`.

## 8. Reprise

1. Le terminal garde chaque opération avec son `client_id` tant qu'aucun accusé définitif n'est reçu.
2. Coupure pendant l'envoi : les opérations restent « envoyées » et repartent au prochain essai avec le même `client_id`.
3. Accusé `accepte` (ou `deja_recu` d'origine acceptée) : retrait de la file. Seul ce cas retire une opération.
4. Accusé `refuse` ou `a_arbitrer` : l'opération reste affichée avec son motif jusqu'au retrait explicite par la personne.
5. `reessayable` : retour en attente, même `client_id`.

## 9. Appareil authentifié (raccordement du lot 2)

`public.sync_appareil_authentifie()` renvoie l'identifiant de l'appareil authentifié, NULL sinon. La migration du lot 4 la crée **seulement si elle n'existe pas** (renvoie NULL). Le lot 2 la redéfinit (`CREATE OR REPLACE`, même signature `() RETURNS uuid`) pour lire le jeton d'appareil vérifié (par exemple une valeur posée par la fonction Edge après comparaison de l'empreinte SHA-256 de `X-SIGTB-Jeton`, ou une revendication du JWT), sans modifier `synchroniser_saisies_mobile`. L'appareil n'est jamais lu dans le corps du lot. Tant que la fonction renvoie NULL, l'émetteur est l'auteur.

## 10. PWA

- `src/lib/offline.ts` : file locale (`localStorage`, clé `sigtb_offline_queue_v3`, reprise de la clé v2), envoi par lots de 50 à la porte unique, interprétation des accusés par `interpreterAccuse` (`src/lib/accusesSync.ts`), retrait après accusé seulement.
- `src/components/Offline/OfflineIndicator.tsx` : états « en attente d'envoi », « envoyée, accusé attendu », « refusée », « à arbitrer », motif et identifiant client ; aucun état « synchronisé » : une saisie confirmée quitte la liste et n'est comptée que comme « acceptée par le serveur ».
- `public/sw.js` : coquille hors ligne (page d'accueil réseau d'abord, `/assets/` empreintes) ; ne met jamais en cache `/rest/`, `/auth/`, `/storage/`, `/functions/`, `/realtime/` ni une requête autre que GET. Enregistré en production seulement (`src/main.tsx`). Manifeste `public/manifest.webmanifest`.

## 11. Contrat pour l'application Android (lot 3)

- Générer un `client_id` UUID v4 par opération, le stocker avec l'opération (Room) avant tout envoi ; ne jamais le régénérer pour un renvoi.
- Envoyer par lots (≤ 200, recommandé 50) au format `args` ; porter `capture_le` en ISO 8601 avec fuseau.
- Appliquer la table de la section 4 ; ne jamais afficher « synchronisé » sans accusé `accepte`.
- Lire la liste blanche dans `sync_operations_autorisees` à chaque connexion.
- Pièces jointes : D-083 ; une déclaration n'est pas confirmée tant que ses pièces ne le sont pas (contrat section 8).

## 12. Écarts

- Stockage local : `localStorage` conservé ; le passage à IndexedDB prévu par `docs/SIGTB_ARCHITECTURE_CIBLE.md` n'est pas fait.
- Canal des positions (lot 5) et `avancer_voyage`, `declarer_evenement_terrain`, `declarer_pause`, `declarer_arrivee` (lot 8) : hors de ce lot, non ouverts dans la liste blanche.
- Pas d'écran d'arbitrage dédié : l'arbitrage se fait dans les écrans métier existants à partir du motif.
- Pas de E2E ni de test sur tablette (D-093, A8).
