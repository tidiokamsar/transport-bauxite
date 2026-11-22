# SIGTB : spécification de sécurité

Livrable du CDC directeur (`docs/SIGTB_CAHIER_DES_CHARGES_DIRECTEUR.md`, sections 13, 17 et 18 ; lot 19). Rédigé le 2026-11-22 (`date -u`) sur `origin/main` `2434ff5`, par lecture du dépôt seulement (aucun accès au serveur dans cette session). Décision : D-166. Chaque affirmation cite le fichier, la fonction ou la décision qui la porte ; ce qui n'a pas été vérifié est marqué comme tel.

Documents antérieurs : `docs/SIGTB_2.0_SECURITY.md` (état du 2026-11-08, LOT 00) reste l'historique ; `docs/SECURITY.md` est hérité de Bolt et n'est pas une référence. Guide utilisateur : `docs/guides/guide-securite.md`.

## 1. Principes

| Principe | Où il est appliqué |
|---|---|
| Le serveur est seul juge | Toute écriture passe par une politique RLS ou une fonction serveur ; l'interface ne fait que proposer (CLAUDE.md, règle 2) |
| Aucune politique `FOR ALL USING (true)` | Règle 2 de CLAUDE.md ; tables héritées sans politique archivées dans `archive_bolt` (D-071, migration `20261120120000`, 38 tables, 0 table publique à RLS active sans politique constatée au déploiement `833e253`) |
| Corriger par un nouvel événement | Journaux append-only (section 9) ; aucune suppression physique d'une pièce métier (CLAUDE.md, section 6 du bloc 1) |
| Pas de secret dans git | `.gitignore` exclut `.env`, `.env.local`, `.env.*.local` ; seules les clés `VITE_*` publiques vont côté client (règle 3) |
| Le GPS n'est jamais une preuve financière autonome | CDC directeur 18 ; distances GPS marquées `estimee_gps_non_facturable` (D-158, D-162) |

## 2. Authentification

| Sujet | État | Source |
|---|---|---|
| Fournisseur | GoTrue auto-hébergé (`supabase/gotrue:v2.197.0`, conteneur `sigtb-auth`) | `deploy/vps/docker-compose.yml` |
| Inscription libre | Fermée : `DISABLE_SIGNUP=true`, `ENABLE_ANONYMOUS_USERS=false`, inscription par téléphone fermée | `deploy/vps/installer.sh`, étape 3 |
| Création des comptes | Par l'administrateur, fonction Edge `admin-utilisateurs` (jeton d'un administrateur actif vérifié par la fonction) ; premier administrateur par `deploy/vps/creer-admin.sh` (mot de passe saisi sans écho) | D-021, D-079, `deploy/vps/sigtb.caddy` |
| Comptes en production | 3 comptes conservés après la purge du 2026-11-16 (D-076) ; dernier état lu dans le dépôt, non revérifié | `docs/SIGTB_2.0_HEBERGEMENT_VPS.md` section 11 |
| Chauffeurs sur tablette | Aucun compte e-mail ni mot de passe : la tablette est enregistrée une fois, le chauffeur choisit son nom et saisit un code personnel à 6 chiffres (D-157) | section 6 |

### 2.1 Double authentification (MFA)

- Socle serveur (D-040) : déclencheur `garde_aal2` (migration `20261114130000_garde_aal2.sql`) qui exige la revendication `aal2` du jeton pour les écritures de `droits_utilisateur`, les rectifications de tickets CBG et la signature d'une facture, **seulement si** le réglage `settings.mfa_exige` vaut `true`.
- Client (D-045) : écran « Sécurité du compte » (inscription TOTP, QR code, saisie du code à la connexion pour un compte ayant un facteur vérifié).
- **État : exigence non activée.** L'activation de `mfa_exige` est dans « toujours demander » (CLAUDE.md, bloc 1 section 4) et attend l'inscription des facteurs des comptes administrateur, directeur et chargé de contrats. L'architecture cible (`docs/SIGTB_ARCHITECTURE_CIBLE.md` section 12) la place avant la mise en service des appareils.

## 3. Rôles et droits

### 3.1 Rôles

Enum `public.user_role` : `admin`, `director`, `operations_manager`, `fleet_manager`, `maintenance_chief`, `logistician`, `accountant`, `driver` (base de référence `20260903000000_base_reference.sql`), plus `contract_manager` (D-026, `ALTER TYPE ... ADD VALUE`). Matrice rôle x module alignée sur l'enum : D-010, D-012, migration `20261108100000`. Aucun rôle `dispatcher` ni `controle` n'a été créé : le dispatch relève de `operations_manager` et `fleet_manager`, le centre de contrôle de `operations_manager` (D-161).

### 3.2 Droits par module, site et action

| Niveau | Mécanisme | Source |
|---|---|---|
| Module, lecture | `has_module_view(module)` | `20261110090000_droits_par_role.sql`, reprise `20261112060000_droits_par_utilisateur.sql` |
| Module, écriture | `has_module_write(module)` | `20260903090100_restrict_open_rls_policies.sql`, reprise D-036 |
| Par utilisateur | `droits_utilisateur` prime sur le rôle (lecture, écriture, aucun, retour au rôle) ; écriture par `definir_droit_module` (administrateur), journal `journal_droits_modules` | D-036, `20261112060000_droits_par_utilisateur.sql` |
| Site | `site_permis(site)` : un profil sans site est global, un profil affecté ne voit que son site ; gardes d'écriture par déclencheurs sur trips, vehicles, drivers, fiches_terrain, pointages_engins, immobilisations | D-038, D-039, `20261114100000_perimetre_site.sql` |
| Engin | `vehicule_permis(...)` | D-046, `20261115210000_perimetre_etendu.sql` ; D-075 |
| Administration | `is_admin()` | base de référence |
| Délégations | `delegations_droits` et `journal_delegations` (organisation, D-064, `20261121140000_organisation.sql`) ; `documents_delegations` (signature des documents, D-132) | migrations citées |
| Action | Fonctions serveur dédiées par geste (exemple : `acquitter_dossier`, `valider_dossier`, `affecter_voyage`), séparation des tâches par contrainte (validation par une autre personne que l'auteur : fiches D-138, documents D-137, centre de contrôle D-161) | migrations des lots |

### 3.3 Fonctions `SECURITY DEFINER`

Les écritures métier passent par des fonctions `SECURITY DEFINER` qui contournent la RLS : elles doivent donc vérifier elles-mêmes le droit de module, le périmètre (`site_permis`, `vehicule_permis`) et l'état de l'objet. Règle posée par D-039 ; revue a posteriori de D-041 à D-062 corrigée par D-072 (migrations `20261120100000` à `20261120104000`). Au déploiement `16f149e`, le nombre de fonctions exécutables par `anon` est passé de 65 à 62 et par `authenticated` de 240 à 234 (journal du VPS, section 11).

Les mots `SECURITY DEFINER` apparaissent sur 849 lignes des 126 fichiers de `supabase/migrations` (comptage `grep -c`, redéfinitions comprises : ce n'est pas le nombre de fonctions distinctes). Depuis D-085, aucune revue indépendante n'a relu les fonctions ajoutées par les lots D-137 à D-177 (point ouvert 1).

### 3.4 RLS des objets du CDC directeur

| Objet | Lecture | Écriture |
|---|---|---|
| `iot_devices` (registre des appareils), `appareils_associations`, `appareils_evenements` | Droit `vehicles`, `gps_tracking` ou `iot`, périmètre du camion sinon du site ; colonnes secrètes (`jeton_hash`) non lisibles | Aucune écriture directe ; fonctions `appareil_*` (D-152) |
| `positions_gps`, `v_dernieres_positions` | `positions_lisibles()` : administrateur, ou `director` ou `operations_manager` avec le droit `gps_tracking` (un retrait par droit utilisateur prévaut), plus `vehicule_permis` | `appareil_envoyer_positions` (jeton d'appareil), `ingest_gps_data` (boîtier) (D-156) |
| `infrastructures_site` (zones, voies) | Périmètre site | `enregistrer_zone_site`, `changer_statut_zone_site` seulement ; écritures directes retirées (D-158) |
| `evenements_operationnels` | Périmètre de l'objet | Déclarations par jeton d'appareil ; qualification par `operations_manager` et administrateur (D-159) |
| `dossiers_controle`, `v_file_controle` | Périmètre de l'objet source ; position masquée hors D-151 | Fonctions du cycle du dossier (D-160, D-161) |
| `documents_pdf` | `document_permis` (module et site du document) | Aucune écriture directe ; `document_pdf_enregistrer`, `document_pdf_confirmer` ; table immuable (D-177) |

## 4. Appareils et jetons (D-152)

- Registre : `iot_devices` étendu (`type_appareil`, `numero_serie`, `statut` en_attente / actif / suspendu / revoque / remplace, `jeton_hash`, `jeton_emis_le`, `jeton_expire_le`). Migration `20261202090000_appareils.sql`.
- Clé de boîtier : l'ancienne `api_key` en clair a été hachée (SHA-256, pgcrypto) puis effacée ; contrainte `api_key IS NULL` ; toute clé écrite par le service est hachée par déclencheur (anomalie AN-02 de `docs/SIGTB_AUDIT_EXISTANT.md`).
- Enregistrement en deux temps : `appareil_creer_invitation` (administrateur ou droit d'écriture `vehicles`, site dans le périmètre ; code de 12 caractères, usage unique, 15 min par défaut, réglage `appareils_invitation_duree_minutes`, seul son hachage est conservé) puis `appareil_echanger_invitation` (code contre jeton `sigtb_app_` de 256 bits, hachage seul stocké).
- Expiration obligatoire (réglage `appareils_jeton_duree_jours`, 90 jours par défaut) ; rotation `appareil_renouveler_jeton` (l'ancien est refusé aussitôt).
- Révocation immédiate `appareil_revoquer` (hachage effacé, association close, invitations annulées), suspension et réactivation ; journal append-only `appareils_evenements`.
- Vérification : `appareil_authentifier(p_jeton)` (refus SQLSTATE 28000 si inconnu, expiré, suspendu, révoqué, remplacé) ; jeton lu dans l'en-tête `X-SIGTB-Jeton`, jamais dans le corps.
- Association exclusive (contraintes d'exclusion btree_gist) : un appareil sur un seul camion à la fois, une seule tablette et un seul boîtier GPS actifs par camion.
- Côté tablette (D-153) : jeton chiffré par une clé AES-GCM de l'Android Keystore ; révocation reconnue sur un 401 portant un code SIGTB ; jamais de clé `service_role` sur l'appareil.
- Écarts consignés par D-152, non corrigés : refus d'authentification non journalisés (la transaction est annulée par l'erreur) ; pas de limitation de débit de l'échange d'invitation ; annulation d'invitation sans écran.

## 5. Ouverture de service du chauffeur (D-157, D-156)

`appareil_ouvrir_service(p_driver_id, p_code)` : chauffeur affecté au camion dans un poste ouvert, code haché par bcrypt, 5 échecs en 15 minutes par chauffeur ou par tablette, note d'information D-151 signée ; journal append-only `services_gps_journal`. Codes définis ou réinitialisés par `definir_code_chauffeur` et `reinitialiser_code_chauffeur` (droit d'écriture `drivers`), écran « Code tablette » de la fiche chauffeur (`src/components/Drivers/CodeTablette.tsx`). Un essai refusé rend HTTP 403 sans exception pour que l'essai reste journalisé.

## 6. Géolocalisation et données personnelles (D-151)

| Règle | Mise en oeuvre | État |
|---|---|---|
| Finalité : exploitation, heures de service seulement | Position acceptée seulement si l'appareil est associé et un service ouvert à l'heure de capture (boîtier : service sur le camion ou camion dans un poste ouvert), sinon refusée et non conservée (D-156) ; l'application ne collecte pas hors service (D-153) | Codé, testé (pgTAP 81) ; aucune tablette réelle |
| Accès : exploitation, direction, administrateur | `positions_lisibles()` ; positions masquées dans les dossiers du centre de contrôle, les cycles et les recommandations pour les autres lecteurs (D-160, D-162, D-163) ; alertes géographiques bornées par `alerte_objet_permis` (D-158) | Codé |
| Information des chauffeurs | `notes_information_geoloc`, `enregistrer_note_geolocalisation`, `annuler_note_geolocalisation`, `chauffeur_note_geoloc_valide` (D-152) ; état affiché sur l'onglet « Code tablette » | Fonctions présentes ; écran de saisie de la note (onglet « Note géoloc. » de la fiche chauffeur, PR #172, déployé le 2026-11-22) ; texte de la note à fournir |
| Conservation 12 mois puis purge journalisée | `gps_purger_positions(p_avant)` (service seulement ; réglage `gps_conservation_mois` = 12 ; agrégats conservés dans `positions_gps_agregats` ; journal `positions_gps_purges`) | Fonction présente ; tâche quotidienne : voir `docs/SIGTB_DEPLOYMENT_RUNBOOK.md` section 6 |
| Cadre légal guinéen | Non fourni | Point ouvert du propriétaire ; peut modifier ces règles (D-151) |

La purge des positions est la seule suppression de données prévue par une décision (D-151) ; elle reste une suppression définitive et son premier passage sur des positions réelles relève des arrêts de D-069 si le propriétaire le juge ainsi (point ouvert 4).

## 7. Exposition réseau

Caddy partagé (`deploy/vps/sigtb.caddy`) : seules `/auth/v1/*`, `/rest/v1/*`, `/storage/v1/object/*` (corps 11 Mo), `/functions/v1/iot-ingestion`, `/functions/v1/admin-utilisateurs` et `/functions/v1/document-pdf` sont relayées vers `127.0.0.1:8200` ; `/storage/v1/s3`, `/storage/v1/upload/*`, `/functions/*` (autres), `/pg/*`, `/graphql/*`, `/realtime/*` rendent 404 ; en-têtes HSTS, `nosniff`, `X-Frame-Options DENY` ; fichiers `.map` refusés. Aucun port publié hors `127.0.0.1` (Docker contourne `ufw`). `geofence-monitor` n'est pas déployée (rend 410, D-158).

Écart consigné par D-156 : la réception des positions de la tablette est un RPC PostgREST (`/rest/v1/rpc/appareil_envoyer_positions`) et non une route Edge comme le prévoyait le contrat 4 de `docs/SIGTB_API_CONTRACTS.md`.

## 8. Secrets

- Générés sur le serveur par `installer.sh` dans `/opt/sigtb/pile/.env` (mode 600, jamais affichés) ; un `.env` existant n'est jamais régénéré.
- Le bundle web ne contient que la clé publique `ANON_KEY` (`role: anon`) ; chaque déploiement contrôle que le seul JWT du bundle est `role: anon` (journal du VPS).
- La clé de service n'est fournie qu'au conteneur `functions` (`SUPABASE_SERVICE_ROLE_KEY`, `docker-compose.yml`) ; `document-pdf` l'utilise pour déposer l'original du PDF (D-177).
- L'expéditeur des courriels lit les variables SMTP de GoTrue sans les afficher ni les journaliser (`deploy/vps/envoyer-courriels.sh`, D-161).
- Clé de signature de l'application Android : à fournir et à sauvegarder par le propriétaire (`docs/SIGTB_GPS_ANDROID_SPEC.md` section 14).

## 9. Journaux et audit

Journaux append-only (déclencheurs d'immuabilité) par domaine, notamment : `journal_droits_modules`, `journal_comptes`, `journal_delegations`, `journal_affectations_sites`, `trip_events`, `documents_journal`, `fiches_journal`, `appareils_evenements`, `services_gps_journal`, `positions_gps_purges`, `evenements_operationnels_journal`, `dossiers_controle_journal`, `regles_controle_journal`, `dispatch_reco_parametres_journal`, `journal_anomalies_pesee`, `corrections_pesee`. Lecture transversale d'un voyage : vue `v_journal_metier` (`20261201120000_voyages_depart_journal.sql`). Il n'existe pas de table d'audit générique unique : chaque module tient le sien.

Journaux du serveur : `/var/log/sigtb-sauvegarde.log` (sauvegarde), `/var/log/sigtb-courriels.log` (courriels, ni adresse ni secret) ; autres journaux des tâches : voir le runbook, section 6.

## 10. Sauvegarde et restauration

Sauvegarde quotidienne `deploy/vps/sauvegarder.sh` (dump complet `pg_dump -Fc`, empreinte sha256, contrôle de lisibilité, archive des pièces du service storage, 14 jours). Restauration `deploy/vps/restaurer.sh` avec conservation des droits (D-073 : neutralisation des droits par défaut du schéma `public`, sinon une restauration simple rouvrait 289 fonctions à `anon`) et création préalable des extensions du dump (btree_gist, PostGIS ; PR #154). Test `deploy/vps/tester-restauration.sh` dans un conteneur jetable sans réseau. Copie hors du serveur : **non configurée** (point ouvert 2). Procédure : runbook, sections 5 et 6.

## 11. Points ouverts

| N° | Point | Porteur | Effet tant qu'il reste ouvert |
|---|---|---|---|
| 1 | Revues indépendantes suspendues (D-085) pour toutes les fonctions `SECURITY DEFINER`, politiques et migrations depuis D-085 ; elles reprennent au plus tard avant la première opération financière réelle | Propriétaire | Aucun regard séparé sur les lots D-137 à D-177 |
| 2 | Copie hors serveur des sauvegardes : cible non fournie | Propriétaire | Une perte du VPS emporte les 14 jours de sauvegardes |
| 3 | Activation de `mfa_exige` après inscription des facteurs TOTP | Propriétaire | Signature de facture, droits et rectifications sans second facteur |
| 4 | Cadre légal guinéen de la géolocalisation, texte de la note d'information, écran de saisie de la note | Propriétaire (texte, cadre) ; développement (écran) | Aucune tablette ne peut être activée pour un chauffeur sans note enregistrée par la fonction serveur |
| 5 | Refus d'authentification d'appareil non journalisés ; pas de limitation de débit de l'échange d'invitation (D-152, écarts a et e) | Développement | Tentatives répétées invisibles au journal |
| 6 | Transmission de `X-SIGTB-Jeton` par storage-api à Postgres pour les photos de la tablette, à vérifier sur la pile (`scripts/integration-stockage.sh`) (D-159) | Exploitation | Photos de la tablette non garanties |
| 7 | Rôles `dispatcher` et `controle` non créés ; capacités portées par les rôles existants (D-161) | Propriétaire, si besoin nommé | Le chef d'exploitation cumule dispatch et centre de contrôle |
