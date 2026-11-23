# 28. API et integrations

Groupe F. Redige le 2026-11-22 (`date -u`) sur `main` `ea79b53`, par lecture du depot. Reference contractuelle existante : `docs/SIGTB_API_CONTRACTS.md` (contrats Android), confrontee ici au code. Rien n'a ete appele sur le serveur.

## 1. Portes d'entree constatees

| Porte | Chemin public (Caddy) | Authentification | Usage | Preuve |
|---|---|---|---|---|
| PostgREST, vues et tables | `/rest/v1/<objet>` | JWT GoTrue (`authenticated`) ; RLS | Lectures de l'interface | `sigtb.caddy` `@api` |
| PostgREST, RPC comptes | `/rest/v1/rpc/<fonction>` | JWT GoTrue ; controles dans la fonction | Toutes les ecritures cibles | idem |
| PostgREST, RPC appareil | `/rest/v1/rpc/appareil_*` | cle `anon` + en-tete `X-SIGTB-Jeton`, verifie par `sync_appareil_authentifie()` (hachage, expiration, statut) | Tablette Android | `20261202090000_appareils.sql` l. 959 a 984 |
| Auth | `/auth/v1/*` | GoTrue | Connexion, MFA TOTP | `sigtb.caddy` |
| Stockage | `/storage/v1/object/*` (corps 11 Mo ; `/s3` et `/upload` refuses) | JWT ; politiques `storage.objects` ; `piece_stockage_*_permis` pour la tablette | Pieces justificatives | `sigtb.caddy` `@stockage` |
| Edge `iot-ingestion` | `/functions/v1/iot-ingestion*` (1 Mo) | jeton de boitier verifie par `appareil_authentifier` (service_role cote fonction) | Boitiers (aucun deploye, D-190) | `supabase/functions/iot-ingestion/index.ts` l. 41 a 47 |
| Edge `admin-utilisateurs` | `/functions/v1/admin-utilisateurs` | JWT de l'appelant + `is_admin` | Creation de comptes, mot de passe | `admin-utilisateurs/index.ts` l. 28 a 36 |
| Edge `document-pdf` | `/functions/v1/document-pdf` | JWT de l'appelant ; droits verifies par SQL | PDF des documents | `document-pdf/index.ts` l. 15, 42, 62 |
| Edge `geofence-monitor` | non exposee (404) | aucune verification d'appelant, `service_role` | Heritage | `geofence-monitor/index.ts` l. 73 ; `sigtb.caddy` commentaire |
| Fermes | `/pg`, `/graphql`, `/realtime`, reste de `/storage`, `/functions` | - | - | `sigtb.caddy` `@autres_api` |

## 2. Inventaire des fonctions RPC

| Mesure | Valeur | Methode |
|---|---|---|
| Noms de fonctions crees | 960 (comptage brut ; 959 distinctes en derniere definition, doc 01) | `CREATE [OR REPLACE] FUNCTION` dans les 129 migrations |
| Fonctions avec `GRANT EXECUTE ... TO authenticated` litteral | 281 noms | grep ; les octrois par boucle `FOREACH ... EXECUTE format('GRANT ...')` s'y ajoutent (non comptes ici ; mesure exacte en production : `select count(*) from pg_proc where pronamespace='public'::regnamespace and has_function_privilege('authenticated', oid, 'EXECUTE')`) |
| Fonctions executables par `anon` (portes d'appareil) | 11 : `appareil_chauffeurs_affectes`, `appareil_confirmer_piece`, `appareil_enregistrer_piece`, `appareil_envoyer_positions`, `appareil_etat_service`, `appareil_fermer_service`, `appareil_ouvrir_service`, `appareil_synchroniser`, `piece_stockage_depot_permis`, `piece_stockage_lecture_permis`, `sync_appareil_authentifie` ; plus par boucle `appareil_echanger_invitation`, `appareil_authentifier`, `appareil_renouveler_jeton`, `appareil_diagnostic` | `20261202090000_appareils.sql` l. 1007 a 1013 ; `20261203090000` l. 630, 951 a 954 ; `20261203110000` l. 427, 632, 904, 905, 929, 930 |
| RPC distinctes appelees par `src` | 240 | `.rpc('...')` ; toutes existent dans les migrations |
| RPC appelee mais non executable | `calculate_employee_payroll` (`src/components/HR/PayrollModal.tsx` l. 96), revoquee pour `authenticated` (`20261109120000_fermer_fonctions_definer.sql` l. 35) | ecran inoperant connu ; a retirer |

Repartition des 240 RPC de l'interface par verbe : `enregistrer` 22, `annuler` 14, `definir` 10, `imprimer` 8, `creer` 8, `retirer` 7, `generer` 6, `valider` 5, `indicateurs` 5, puis `decider`, `changer`, `actualiser`, `saisir`, `corriger`, `controler`, `affecter`...

### 2.1 RPC de la chaine J1 (extrait verifie dans `src`)

| Etape | Fonctions |
|---|---|
| Planning | `definir_objectif`, `annuler_objectif`, `ventiler_objectif`, `simuler_objectif`, `cloturer_planification` |
| Poste | `planifier_poste`, `ouvrir_poste`, `changer_etat_poste`, `affecter_au_poste`, `consigner_evenement_poste`, `valider_cloture_poste` |
| Dispatch | `recommander_affectations`, `controles_avant_affectation`, `affecter_voyage`, `affecter_en_groupe`, `ecarter_recommandation`, `supervision_dispatch` |
| Rotation | `creer_voyage`, `avancer_voyage`, `enchainer_voyage`, `suspendre_voyage`, `reprendre_voyage`, `verifier_evenement_voyage`, `dossier_rotation` |
| Releves | `saisir_releve_compteur`, `corriger_releve_compteur`, `valider_distance_voyage` |
| Pesee | `rattacher_ticket_cbg`, `rectifier_ticket_pesee_cbg`, `enregistrer_brouillon_pesee_agent`, `corriger_releve_agent_pesee`, `importer_releve_cbg_v2`, `rapprocher_pesees`, `agir_anomalie_pesee`, `dossier_pesee` |
| Facturation | `ouvrir_reconciliation`, `actualiser_reconciliation`, `decider_ligne_reconciliation`, `generer_facture`, `avancer_facture`, `creer_avoir` |
| Encaissement | `enregistrer_encaissement`, `relancer`, `etat_creances` |
| Preuves | `enregistrer_piece_jointe`, `confirmer_piece_jointe`, `annuler_piece_jointe` |

## 3. Conventions

| Sujet | Convention constatee | Preuve | Cible |
|---|---|---|---|
| Nommage | `verbe_objet` en francais (`creer_voyage`, `annuler_mouvement_carburant`) ; heritages anglais Bolt (`calculate_*`, `log_user_activity`) | liste section 2 | Garder ; retirer les heritages non appeles |
| Securite | `SECURITY DEFINER`, `SET search_path = ''`, `REVOKE ... FROM PUBLIC, anon` puis `GRANT ... TO authenticated` | tests 47, 48, 49, 64, 66, 71, 72 | Test pgTAP global (doc 32) |
| Versionnement | Suffixe `_vN` et revocation de l'ancienne signature : `importer_releve_cbg_v2` cree, `importer_releve_cbg` reserve a `service_role` (`20261121180000_pesee_deux_sources.sql` l. 103, 1063 a 1064) | idem | Regle generale : signature publique immuable ; changement incompatible = nouveau nom `_vN`, ancien revoque apres bascule des clients (PWA et Android) |
| Erreurs | SQLSTATE stables : `22023` donnee invalide (2229 occurrences), `42501` droit (727), `P0002` introuvable (227), `23505` doublon (50), `40001` concurrence (18), `28000` authentification d'appareil (6) | grep `ERRCODE` | Table de codes publiee (deja `SIGTB_API_CONTRACTS.md` 12) ; message en francais |
| Introuvable et perimetre | Meme message pour objet inconnu et objet hors perimetre (« Evenement introuvable ») | `SIGTB_OPERATIONS_TRANSPORT_EVENT_MODEL.md` | Generaliser (pas de fuite d'existence) |
| Idempotence | `client_id` pour toute saisie terrain ; reponse « deja_recu » | `src/lib/offline.ts` en-tete | Obligatoire pour toute RPC rejouable |
| Taille | Lots de positions 500 au plus ; corps 1 Mo (Edge) et 11 Mo (stockage) | `20261203090000` en-tete ; `sigtb.caddy` | Pas de borne sur `/rest/v1` : a ajouter (HYPOTHESE : borne par defaut de Caddy absente) |

## 4. Evenements metier normalises

### 4.1 Enveloppe cible

Aucune table nouvelle n'est requise pour lire les evenements : une vue d'enveloppe au-dessus des tables existantes, sur le modele de `v_journal_voyage` (14 sources, `security_invoker = true`).

| Champ | Definition | Source dans l'existant |
|---|---|---|
| `id` | `<table>:<uuid>` | convention de `v_journal_voyage` |
| `type` | nom normalise (4.2) | derive de la table et de l'etat |
| `objet_type`, `objet_id` | voyage, engin, facture... | colonne FK de la ligne |
| `date_metier` | quand le fait a eu lieu | `trip_events.survenu_le`, `evenements_operationnels.capture_le`, `positions_gps.capture_le` |
| `date_reception` | quand le serveur l'a recu | `trip_events.enregistre_le`, `evenements_operationnels.recu_le` |
| `acteur` | compte ou appareil | `auteur`, `*_par`, `appareil_id` |
| `source` | canal | `evenements_operationnels.source` (chauffeur, gps, dispatch, voyage, maintenance, hse, georeperage, systeme) ; `v_journal_voyage.source` (dispatch, agent_kogon, import_cbg, systeme, autre) |
| `donnees` | charge utile | `donnees jsonb` |
| `statut` | declare, a_qualifier, verifie, valide, rejete, annule | `evenements_operationnels.statut`, `v_journal_voyage.statut` |
| `correlation` | voyage, poste, service, lot d'import | `trip_id`, `poste_id`, `service_id`, `passe_id`, `client_id` |
| `corrige_ref` | evenement corrige | `v_journal_voyage.corrige_ref` |
| `audit` | trace de la ligne source : table de journal, immuabilite par declencheur, auteur et horodatage serveur, empreinte quand elle existe (ajout de la relecture du 2026-11-23) | journaux par objet (`factures_journal`, `immobilisations_journal`, `appareils_evenements`...), messages « immuable » des declencheurs (doc 27, regle M5), `documents.hash_final` |

### 4.2 Table de correspondance

| Evenement normalise | Table et condition | Etat |
|---|---|---|
| `ObjectiveDefined` | `objectifs_production` (nouvelle version) | EXISTANT |
| `ShiftOpened`, `ShiftClosed`, `ShiftValidated` | `postes_journal`, `postes_evenements` | EXISTANT |
| `TruckAssigned`, `TruckReassigned` | `decisions_dispatch` (appliquee) ; `v_journal_voyage.type in (affectation, reaffectation)` | EXISTANT |
| `RotationCreated`, `RotationStarted`, `RotationArrived`, `RotationClosed` | `trip_events` (`etat_apres`) | EXISTANT ; noms d'etat a mapper |
| `RotationSuspended`, `RotationResumed` | `suspensions_voyage` | EXISTANT |
| `OdometerRead`, `OdometerCorrected` | `releves_compteur` (`remplace_releve_id`) | EXISTANT |
| `WeighbridgeTicketReceived` | `tickets_pesee_cbg` | EXISTANT |
| `WeighbridgeTicketRectified` | `rectifications_tickets_pesee_cbg` | EXISTANT |
| `CbgStatementImported` | `releves_cbg` (+ lignes) | EXISTANT |
| `TicketReconciled`, `WeighingAnomalyRaised` | `rapprochements_pesee`, `anomalies_pesee` | EXISTANT |
| `ReconciliationLineDecided` | `reconciliation_lignes.decide_par` | EXISTANT |
| `InvoiceApproved`, `InvoiceIssued`, `CreditNoteIssued` | `factures_journal` ; `factures.facture_origine_id` | EXISTANT |
| `PaymentReceived` | `encaissements` | EXISTANT |
| `BreakdownDeclared` | `evenements_operationnels.type = 'panne'` (terrain) puis `immobilisations` (decision) | EXISTANT ; deux etapes distinctes, a conserver |
| `DowntimeClosed` | `immobilisations_journal` | EXISTANT |
| `FuelReceived` | `receptions_carburant`, `livraisons_carburant_cbg` | EXISTANT |
| `FuelDispensed`, `FuelInventoried` | `mouvements_carburant`, `inventaires_carburant` | EXISTANT |
| `LessorInvoiceChecked` | `factures_fournisseur` (`controle_par`) | EXISTANT |
| `DeviceEnrolled`, `DeviceRevoked` | `appareils_evenements` | EXISTANT |
| `PositionReceived` | `positions_gps` | EXISTANT (volume : ne pas inclure dans la vue d'enveloppe, lire a part) |
| `GeofenceEntered`, `GeofenceExited` | `evenements_geographiques` | EXISTANT |
| `IncidentDeclared` | `incidents` (+ `incidents_journal`) | EXISTANT |
| `ProofAttached` | `pieces_jointes` | EXISTANT |

Ecart : pas de vue d'enveloppe transverse ; chaque ecran lit son journal. Classe : CREER (vue seulement, lot J3).

## 5. Integrations externes

| Integration | Etat | Mecanisme | Declencheur / condition | Classe |
|---|---|---|---|---|
| Releve CBG (CSV) | EXISTANT | Analyse cote client, envoi en lot a `importer_releve_cbg_v2` (empreinte du fichier, rejets conserves, doublons comptes) | Format reel a confirmer sur un echantillon CBG | A TESTER |
| Courriels sortants | EXISTANT | File `notifications_sortie`, cron hote `envoyer-courriels.sh`, SMTP de GoTrue | Canal active par `definir_canal_notification` | CONSERVER |
| Tablette Android | DEVELOPPE | RPC `appareil_*` + `X-SIGTB-Jeton` | Tablette reelle (A8, D-150) | A TESTER |
| Boitier telematique | PARTIEL | Edge `iot-ingestion` -> `ingest_gps_data` -> `positions_gps` | Choix du materiel ; D-190 retient le GPS de la tablette | Sous declencheur |
| API Neemba (pointages, factures) | MANQUANT | Aucun code | Accord du partenaire et format | Sous declencheur ; d'ici la : saisie et import CSV |
| API CBG (pesees, carburant) | MANQUANT | Aucun code | Accord du partenaire | Sous declencheur |
| Portails partenaires | MANQUANT | - | Accord + test d'isolation RLS vert (bloc 1, section 9) | Sous declencheur |
| Comptabilite (export) | PARTIEL | `ecritures_gestion` (RPC appelee par `src`) | Format du logiciel comptable a fournir | AMELIORER |

Patron cible d'une integration entrante : fonction Edge adaptatrice (authentification propre au partenaire, jamais la cle `service_role` cote partenaire) -> RPC d'import idempotente (empreinte, `client_id`, rejets conserves) -> donnees de niveau N1 (doc 27, section 2) -> rapprochement, jamais d'ecrasement. Chaque nouvelle Edge exige l'ajout de son chemin dans `sigtb.caddy` selon la procedure D-069 point 2.

```mermaid
sequenceDiagram
  participant P as Partenaire ou fichier
  participant E as Edge adaptatrice
  participant R as RPC import_vN
  participant T as Tables N1
  participant X as Rapprochement
  P->>E: lot signe (jeton partenaire)
  E->>R: appel service ou jeton utilisateur
  R->>R: empreinte, doublons, rejets
  R->>T: insertion (jamais de mise a jour)
  R-->>E: accuse {acceptes, doublons, rejets}
  T->>X: rapprocher (fonction dediee)
  X-->>T: ecarts traces, decision humaine
```

## 6. Ecarts et risques

| Id | Constat | Preuve | Mesure |
|---|---|---|---|
| R-API-1 | Pas de limitation de debit sur les RPC `anon` (echange d'invitation, authentification d'appareil) ; refus non journalises | `SIGTB_SECURITY_SPEC.md` 11, point 5 | Journal des refus + limite par Caddy (`rate_limit` n'est pas dans Caddy standard : HYPOTHESE, a verifier) ou compteur en base |
| R-API-2 | `geofence-monitor` lit en `service_role` sans controle d'appelant ; non exposee mais joignable depuis l'hote | `geofence-monitor/index.ts` l. 73 | Retirer ou proteger |
| R-API-3 | Ecritures directes par PostgREST sur 27 tables (doc 07 section 4) | doc 26, section 3 | Remplacer par RPC |
| R-API-4 | Deux portes de synchronisation avec deux listes blanches | doc 26, section 10 | Liste unique |
| R-API-5 | Absence de contrat ecrit pour les RPC de la PWA (seuls les contrats Android sont rediges) | `SIGTB_API_CONTRACTS.md` | Generer un catalogue depuis `pg_proc` (commentaire `COMMENT ON FUNCTION` obligatoire) |

## 7. Decisions a demander

1. Regle de versionnement `_vN` (section 3). Defaut : adoptee.
2. Vue d'enveloppe des evenements metier (section 4) en J3. Defaut : creee, sans table nouvelle.
3. Format des futurs echanges Neemba et CBG : CSV signe par empreinte d'abord, API ensuite. Defaut : CSV.
