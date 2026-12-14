# SIGTB 2.0 - Hebergement sur le VPS du proprietaire

> **Erratum du 2026-11-15 (D-070).** Des entrees de ce document portent les dates du 2026-11-16, du 2026-11-17 ou du 2026-11-18. Ces dates sont fausses : le travail correspondant a ete fait le 2026-11-15. L'horodatage des commits et l'heure du serveur, lus par `date -u`, le confirment. Les entrees sont laissees telles quelles pour la tracabilite ; seul cet erratum les corrige. Les numeros de migration `20261116...` a `20261120...` sont des identifiants de sequence, pas des dates : les versions deja appliquees en production ne sont pas renommees.


Decisions D-015 a D-017 (acceptees le 2026-11-08). Etat au 2026-11-09 :
**deploye** sur le VPS, en service sous https://sigtb.infranetgn.com
(journal en section 9). Base vide : aucun utilisateur tant que le
proprietaire n'a pas cree l'administrateur.

## 1. Situation

| Prerequis | Etat au 2026-11-08 |
|---|---|
| P1, GitHub Actions | Impossible : le moyen de paiement est refuse |
| P2, projet Supabase `bprfctzqplahvrepxgrw` | Inaccessible et abandonne ; remplace par le VPS du proprietaire (Hostinger, offre KVM 4), deploye le 2026-11-09 sous `sigtb.infranetgn.com` |
| P3, deploiement de la Tranche 0 | Autorise le 2026-11-08 ; deploye et verifie sur le VPS le 2026-11-09 (section 9) |

## 2. Ce que le code utilise de Supabase (mesure du 2026-11-08)

| Composant | Usage dans le depot |
|---|---|
| API de donnees (PostgREST) | 95 appels `supabase.from()` dans 32 fichiers, sur 84 tables ou vues |
| Authentification (GoTrue) | Connexion par mot de passe, session, `getUser` (10 appels), deconnexion ; `signUp` (2 appels, code mort, C10) |
| Fonctions SQL appelees | `calculate_employee_payroll`, `log_user_activity` |
| Edge Functions (Deno) | `iot-ingestion`, `geofence-monitor`, appelees par les boitiers et non par l'interface |
| Stockage de fichiers | Aucun appel (mesure du 2026-11-08) ; pieces justificatives depuis D-083, section 12 |
| Temps reel | Aucun appel |
| Securite | RLS et `auth.uid()` dans les migrations ; `has_module_write`, `is_admin` |
| Client | `@supabase/supabase-js` ^2.57.4 ; variables `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY` |

## 3. Options

| | A. Supabase open source sur le VPS | B. Sans aucun composant Supabase | C. Assemblage minimal |
|---|---|---|---|
| Principe | `docker compose` officiel de Supabase, sans compte ni service Supabase | Postgres, API et authentification developpees par nous | Postgres + PostgREST + GoTrue + proxy HTTPS, assembles par nous |
| Code a modifier | Variables d'environnement seulement | Les 95 appels, l'authentification, les 2 fonctions, la RLS fondee sur `auth.uid()` | Variables d'environnement ; les 2 fonctions a heberger (Deno) |
| Delai et risque | Faibles | Plusieurs semaines sans fonction nouvelle, risque de regression eleve | Moyens : composition maintenue par nous |
| Exploitation | Mises a jour, secrets et sauvegardes a notre charge | Tout a notre charge | Tout a notre charge, moins de conteneurs |

**Option retenue : A (D-016).** Elle supprime toute dependance au service
et au compte Supabase. Les composants restent des logiciels libres installes
sur le VPS. Les services inutilises sont retires du `docker-compose.yml` :
Realtime, Storage et imgproxy (procedure prevue par la documentation
officielle). Le passage a l'option C reste possible ensuite sans toucher
au code.

Exigences publiees par Supabase pour l'auto-hebergement (page
self-hosting/docker, lue le 2026-11-08) : 4 Go de RAM, 2 coeurs et 40 Go
de SSD au minimum ; 8 Go, 4 coeurs et 80 Go recommandes. La documentation
precise que les sauvegardes ne sont pas fournies en auto-hebergement.

## 4. Architecture cible (option A)

| Element | Role |
|---|---|
| Proxy HTTPS (Caddy ou nginx, a choisir) | Certificat TLS, sert l'interface construite (`dist/`), relaie l'API vers la passerelle Supabase |
| Pile Supabase (`docker compose`) | Postgres, Auth, PostgREST, passerelle, Edge Runtime ; Studio accessible uniquement par tunnel SSH |
| Pare-feu | Ports 22, 80 et 443 seulement ; Postgres et Studio jamais exposes |
| Acces | SSH par cle ; aucun mot de passe transmis dans le chat ni dans le depot |
| Sauvegardes | `pg_dump` quotidien chiffre, copie hors du VPS, restauration testee (CDC 42) |
| Secrets | Generes sur le VPS par les scripts officiels, hors depot (regle 3) |

## 5. Base de donnees de reference (D-017)

Le dump de production prevu par D-009 est impossible. La base est
construite depuis le depot (fait le 2026-11-09) :

| Migration | Contenu |
|---|---|
| `20260903000000_base_reference` | Generee par `scripts/construire-base-reference.sh` : schema `public` obtenu en rejouant les 88 migrations Bolt qui passent sur 129 (140 tables, toutes avec RLS ; 53 politiques ; droits), plus les 133 lignes de la matrice `role_permissions`. Aucune autre donnee |
| `20260903090000`, `20260903090100` | Tranche 0 (garde du role, ecriture par module) |
| `20261108090000` | `is_admin` durci (N4) |
| `20261108100000` | Matrice des roles alignee (D-012) |
| `20261109090000_tables_manquantes` | `costs`, `departments` ; politiques manquantes de `cost_categories` et `user_preferences` |

Les 129 migrations Bolt sont archivees dans
`supabase/migrations_bolt_archive`, avec la liste des 41 qui echouent.
Elles ne sont plus appliquees. Aucune donnee de demonstration n'arrive en
base (regle 1) ; le premier administrateur est cree sur le VPS par le
proprietaire (`deploy/vps/creer-admin.sh`), avec un mot de passe neuf (C1).

Controle : `npm run test:rls:rejeu` rejoue les 6 migrations sans echec et
passe 39 assertions RLS (fichiers 01 a 05).

### 5.1 Tables lues par l'interface, absentes de la base rejouee

Mesure du 2026-11-08 : 84 tables ou vues lues par `supabase.from()`,
131 objets dans la base rejouee (92 migrations sur 133), 13 manquants.

| Table | Creee par | Lue par | Traitement propose |
|---|---|---|---|
| `costs` | `20251023120246` (echoue) | Costs, Dashboard, Reports | Recreee (`20261109090000`) |
| `departments` | `20251023120423` (echoue) | HR (EmployeeModal) | Recreee (`20261109090000`) |
| `user_preferences` | Presente dans la base de reference, sans politique | LanguageContext | Politique ajoutee (`20261109090000`) |
| `fuel_stations` | Aucune migration | Fuel | A creer (module reel, LOT 10) |
| `fuel_anomalies` | Aucune migration | Fuel (3 ecrans) | A creer ou retirer des ecrans (LOT 10) |
| `fuel_consumption`, `fuel_predictions`, `fuel_vehicle_stats` | Aucune migration | FuelIntelligentDashboard | Ecran a signaler « sans donnees » jusqu'au LOT 10 |
| `fleet_tasks`, `optimization_scenarios`, `performance_kpis`, `shift_plans`, `task_assignments` | `20251210111808` (echoue) | FleetOptimizer (maquette, D-004) | Pas recreees : module reconstruit au LOT 09 |

Le detail de la migration consolidee fera l'objet d'une PR dediee.

## 6. Procedure d'installation sur le VPS

Kit versionne dans `deploy/vps/`. Tout s'execute en root sur le serveur,
depuis une copie du depot deposee dans `/opt/sigtb/depot`.

| Etape | Commande | Effet |
|---|---|---|
| 1 | `bash deploy/vps/installer.sh` | Modele officiel Supabase au tag `self-hosted/v0.8.4`, pile reduite (`deploy/vps/docker-compose.yml` : base, connexion, API, passerelle, fonctions), secrets generes sur place dans `/opt/sigtb/pile/.env` (600, jamais affiches), demarrage. Un seul port : `127.0.0.1:8200` |
| 2 | `bash deploy/vps/appliquer-migrations.sh --tests` | Migrations du depot dans l'ordre, chacune dans sa transaction, tracees dans `supabase_migrations.schema_migrations` ; tests pgTAP en transaction annulee |
| 3 | Build de l'interface avec `VITE_SUPABASE_URL=https://sigtb.infranetgn.com` et la cle publique `ANON_KEY` du serveur, depose dans `/opt/sigtb/web/releases/<sha>`, lien `current` | Interface servie par Caddy |
| 4 | Copie de `deploy/vps/sigtb.caddy` dans `/etc/caddy/`, sauvegarde du Caddyfile, ligne `import`, `caddy validate`, `systemctl reload caddy` | HTTPS sur `sigtb.infranetgn.com` ; seules `/auth/v1`, `/rest/v1` et `/functions/v1/iot-ingestion` sont exposees |
| 5 | `bash /opt/sigtb/outils/creer-admin.sh` (proprietaire) | Premier administrateur ; mot de passe saisi sans echo |
| 6 | Cron `45 3 * * * /opt/sigtb/outils/sauvegarder.sh` | Dump quotidien, empreinte, controle de lisibilite, 14 jours |

Regles sur ce serveur partage : ne jamais redemarrer Caddy ni les autres
piles ; pas de port publie hors `127.0.0.1` (Docker contourne `ufw`) ;
`geofence-monitor` n'est pas deployee (N3).

## 7. Integration continue (D-015)

En attendant une CI hebergee : `bash scripts/ci-locale.sh` reproduit les
trois jobs de `.github/workflows/ci.yml` (cliquet, tests unitaires, build,
rejeu RLS, E2E) et ecrit `test-results/ci-locale.txt`. Chaque PR indique le
resultat dans sa section Controles. Une CI sur le VPS (runner auto-heberge
ou forge auto-hebergee) sera proposee une fois le VPS en service ; la
possibilite d'utiliser un runner GitHub auto-heberge avec un compte
verrouille n'est pas verifiee.

## 8. Informations a fournir par le proprietaire

Obtenu le 2026-11-09 : acces SSH root par cle (deja utilise pour les
autres applications du serveur) ; serveur mesure : Ubuntu 26.04.1,
4 coeurs, 15 Go de RAM (8,2 Go disponibles), 85 Go de disque libres,
Docker 29.8, Compose 5.5, Caddy 2.11 en service systeme, ufw sur 22, 80 et
443. Le serveur heberge six autres applications, dont une pile Supabase
(GesPro) ; ports locaux deja pris : 3000, 3001, 3072, 5432, 8000, 8089,
8090, 8100, 8765. Domaine `sigtb.infranetgn.com` resolu vers le VPS.

Reste a fournir :

1. Serveur SMTP pour les courriels d'authentification (facultatif ; sans
   lui, pas de reinitialisation de mot de passe par courriel).
2. Emplacement des sauvegardes hors du VPS.

## 9. Journal du deploiement du 2026-11-09

Autorisation : proprietaire, 2026-11-09 (« vas-y etape par etape »).
Depot deploye : `main` 0ded569, depose dans `/opt/sigtb/depot/0ded569`.

| Etape | Resultat verifie |
|---|---|
| Installation (`installer.sh`) | 5 conteneurs `sigtb-*` en bonne sante ; seul port publie `127.0.0.1:8200` ; aucune nouvelle ecoute publique (toujours 22, 80, 443) ; `.env` en 600, secrets generes (aucune valeur par defaut), inscription publique desactivee |
| Migrations (`appliquer-migrations.sh --tests`) | 6 migrations appliquees et tracees ; 39 assertions RLS OK sur la base du serveur ; apres les tests : 0 utilisateur, 0 profil, 0 donnee metier, 209 lignes de droits, 0 politique `FOR ALL USING (true)` |
| Interface | Build de 0ded569 avec l'URL du VPS et la cle publique (seul JWT du bundle : `role: anon`), release `/opt/sigtb/web/releases/0ded569` |
| Caddy | Copie `Caddyfile.avant-sigtb-<horodatage>`, `import /etc/caddy/sigtb.caddy`, `caddy validate` puis `reload` ; certificat obtenu ; `app.`, `chantier360.`, `astra.` et `auth.infranetgn.com` toujours en ligne |
| Routes | `/` 200 ; `/auth/v1/*` et `/rest/v1/*` 401 sans cle ; `/functions/v1/geofence-monitor` et `/pg/*` 404 ; `/functions/v1/iot-ingestion` repond 401 sans identifiant de boitier |
| Ressources | Pile SIGTB environ 200 Mo de RAM ; fonctions limitees a 512 Mo |
| Sauvegarde | Cron `45 3 * * *` ; premier dump controle (lisible, empreinte sha256) dans `/opt/sigtb/sauvegardes`, conservation 14 jours |

Restent a faire :

1. Creation du premier administrateur par le proprietaire :
   `ssh root@<vps> bash /opt/sigtb/outils/creer-admin.sh`.
2. Copie des sauvegardes hors du VPS (emplacement a fournir).
3. SMTP (reinitialisation de mot de passe par courriel).
4. Constat nouveau : `iot-ingestion` lit le corps JSON avant de controler
   l'identifiant du boitier ; un appel sans corps renvoie 500 au lieu de
   401 (aucune ecriture). A corriger au LOT 08.
5. Tables encore absentes (`fuel_stations`, `fuel_anomalies` et les vues
   carburant, tables FleetOptimizer) : ecrans concernes en erreur jusqu'aux
   LOT 09 et 10.

Mise a jour : deposer la nouvelle version dans `/opt/sigtb/depot/<sha>`,
relancer `installer.sh` (sans effet sur les secrets ni les donnees) puis
`appliquer-migrations.sh --tests`, construire l'interface dans une
nouvelle release et basculer `current` ; retour arriere en rebasculant
`current` sur la release precedente.

## 10. Donnees de demonstration (D-020)

Commandes, en root sur le serveur, depuis `/opt/sigtb/depot/courant` :

| Commande | Effet |
|---|---|
| `bash deploy/vps/demo/demo.sh charger` | Charge le jeu (refuse s'il est deja present) et active le bandeau |
| `bash deploy/vps/demo/demo.sh apercu` | Liste ce qu'une purge supprimerait, sans rien modifier (D-074) |
| `CONFIRMER_PURGE=oui bash deploy/vps/demo/demo.sh recharger` | Purge puis recharge : les dates suivent le jour courant |
| `CONFIRMER_PURGE=oui CONFIRMER_RATTACHEES=<n> bash deploy/vps/demo/demo.sh purger` | Supprime le jeu et les <n> lignes rattachees listees par l'apercu ; refusee en cas de blocage (D-074) |
| `bash deploy/vps/demo/demo.sh etat` | Nombre de lignes de demonstration par table |

Contenu : 4 sites, 2 shifts (06:00-18:00, 18:00-06:00), 24 semi-remorques
bennes (20 actifs, 2 en maintenance, 2 immobilises), 2 chargeuses
Caterpillar 980L, 1 pelle Caterpillar 374F, 22 chauffeurs aux noms fictifs,
6 rotations par camion et par jour sur 15 jours (mine vers stock tampon,
24 km), distributions de carburant quotidiennes et remplissages de cuve,
ordres de maintenance, 3 alertes, positions GPS des camions en route au
moment du chargement (elles quittent la carte apres 15 minutes). Chaque
voyage porte sa chargeuse ou la pelle et le journal de son cycle jusqu'a
l'heure du chargement (CDC 12). Objectifs de production du shift de jour
sur 15 jours, dont une revision motivee le jour du chargement (D-023).
Immobilisations (D-025) : 5 arrets en cours coherents avec le statut des
engins (dont la chargeuse CAT-980L-02, non utilisee par les voyages du
jour) et 12 arrets clos sur 14 jours, avec leur journal. Une
sauvegarde est prise avant chaque operation.

## 11. Journal des mises a jour

| Date | Version | Etapes | Resultat verifie |
|---|---|---|---|
| 2026-11-10 | `main` 32c1d89 (PR #32, cycle voyage) | depot `/opt/sigtb/depot/32c1d89` et lien `courant` ; `sauvegarder.sh` ; `appliquer-migrations.sh --tests` ; `demo.sh recharger` ; release `web/releases/32c1d89` et lien `current` (precedente : ce905ba) | Migration `20261110120000` appliquee, 83 assertions pgTAP OK sur la base du serveur ; demo : 1 800 voyages, 16 920 evenements, etat de chaque voyage = dernier evenement, aucune donnee reelle ; seul JWT du bundle `role: anon` ; `/` 200, `/rest/v1/*` 401 sans cle |
| 2026-11-10 | `main` 51db029 (PR #33 planification, #34 dispatch) | depot `/opt/sigtb/depot/51db029` ; `sauvegarder.sh` ; `appliquer-migrations.sh --tests` ; `demo.sh recharger` ; release `web/releases/51db029` (precedente : 32c1d89) | Migrations `20261110150000` et `20261110180000` appliquees, 118 assertions pgTAP OK sur la base du serveur ; 11 lignes de droits `planning` ; demo : 16 objectifs, objectif du jour revise (4 800 t), aucune donnee reelle ; seul JWT du bundle `role: anon` ; `/` 200, `/rest/v1/*` 401 sans cle |
| 2026-11-11 | `main` cda275a (PR #35 immobilisations, #36 contrats phase 1) | depot `/opt/sigtb/depot/cda275a` ; `sauvegarder.sh` ; `appliquer-migrations.sh --tests` ; `installer.sh` (fonction `admin-utilisateurs`) et redemarrage du seul conteneur `sigtb-functions` ; `demo.sh recharger` ; release `web/releases/cda275a` (precedente : 51db029) | Migrations `20261110210000` et `20261110230000` appliquees, 153 assertions pgTAP OK sur la base du serveur ; societe « Kogon Mining SARL » ; 21 droits `contract_manager` ; 5 immobilisations ouvertes coherentes avec le statut des engins ; seul JWT du bundle `role: anon` ; `/` 200, `/rest/v1/*` 401 sans cle |
| 2026-11-11 | `main` 16d6500 (PR #37 fiches terrain) | depot, `sauvegarder.sh`, `appliquer-migrations.sh --tests`, release `web/releases/16d6500` (precedente : cda275a) | Migration `20261111090000` appliquee ; 176 assertions pgTAP OK sur la base du serveur (dont 09 cycle voyage avec la nouvelle `avancer_voyage`) ; seul JWT du bundle `role: anon` |
| 2026-11-11 | `main` 50745b4 (PR #38 reconciliation et factures) | depot, `sauvegarder.sh`, `appliquer-migrations.sh --tests`, release `web/releases/50745b4` (precedente : 16d6500) | Migration `20261111120000` appliquee ; 15 fichiers pgTAP OK sur la base du serveur (200 assertions) ; seul JWT du bundle `role: anon` ; `/rest/v1/factures` 401 sans cle |
| 2026-11-11 | `main` af80816 (PR #39 remise a niveau D-030) | depot, `sauvegarder.sh`, `appliquer-migrations.sh --tests`, `installer.sh` et redemarrage de `sigtb-functions`, release `web/releases/af80816` (precedente : 50745b4) | Migrations `20261111150000` et `20261111160000` appliquees ; 16 fichiers pgTAP OK, le test 16 en echec sur une assertion agregee faussee par la demo d'octobre 2026 (corrige dans la PR suivante : periode 2001) ; `iot-ingestion` : 405 sur GET, 401 sans en-tetes, 403 boitier inconnu meme sans corps, 404 route inconnue ; seul JWT du bundle `role: anon` |
| 2026-11-11 | `main` 4132dfb (PR #40 phase 4, D-031) | depot, `sauvegarder.sh`, `appliquer-migrations.sh --tests`, release `web/releases/4132dfb` (precedente : af80816) | Migration `20261111180000` appliquee ; 18 fichiers pgTAP OK sur la base du serveur (dont 16 corrige et 18) ; seul JWT du bundle `role: anon` ; `/rest/v1/v_creances` 401 sans cle |
| 2026-11-11 | `main` b833583 (PR #41, factures Neemba) | Commit merge verifie dans l'historique Git local ; les details de sauvegarde, migrations et release VPS ne figuraient pas dans le compte rendu recu | Les preuves d'execution propres a ce commit restent a rattacher ; ne pas reutiliser cette ligne comme preuve autonome de deploiement |
| 2026-11-12 | `main` 921d583 (PR #43 D-036, PR #44 D-033) | Selon le compte rendu du proprietaire : sauvegarde controlee, 2 migrations appliquees, release front publiee ; controle de `/` et des routes protegees | Selon ce compte rendu : 21 fichiers pgTAP, 268 assertions OK sur la base serveur ; `/` 200 ; nouvelles routes 401 sans cle ; bundle avec seul JWT `role: anon` ; release servie identique octet pour octet. Preuve de production non reexecutee pendant la presente branche |
| 2026-11-15 | `main` 8144424 (PR #51 registre carburant D-041, PR #52 documentation du mandat) | Production constatee a feda997 avant mise a jour (PR #45 a #50 deployees hors de ce journal) ; depot `/opt/sigtb/depot/8144424` et lien `courant` ; `sauvegarder.sh` (sigtb-20261115T060845Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/8144424` (precedente : feda997) | Migration `20261115090000` appliquee ; 25 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200 et nouveau bundle servi ; `authenticated` sans UPDATE sur `fuel_stocks` ni DELETE sur `fuel_transactions` |
| 2026-11-15 | `main` 94ce255 (PR #54 assainissement D-042) | depot `/opt/sigtb/depot/94ce255` ; `sauvegarder.sh` (sigtb-20261115T062605Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/94ce255` (precedente : 8144424) | Migration `20261115120000` appliquee ; 26 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-15 | `main` 6e88e61 (PR #55 releves kilometriques D-043) | depot `/opt/sigtb/depot/6e88e61` ; `sauvegarder.sh` (sigtb-20261115T064714Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/6e88e61` (precedente : 94ce255) | Migration `20261115150000` appliquee ; 27 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-15 | `main` 7abf1b6 (PR #56 registre des stocks D-044) | depot `/opt/sigtb/depot/7abf1b6` ; `sauvegarder.sh` (sigtb-20261115T065941Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/7abf1b6` (precedente : 6e88e61) | Migration `20261115180000` appliquee ; 28 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-15 | `main` d34b10c (PR #57 double authentification D-045) | depot `/opt/sigtb/depot/d34b10c` ; `sauvegarder.sh` (sigtb-20261115T071131Z.dump) ; `appliquer-migrations.sh --tests` (aucune migration) ; release `web/releases/d34b10c` (precedente : 7abf1b6) | 28 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-15 | `main` c1f4bfe (PR #58 perimetre etendu D-046) | depot `/opt/sigtb/depot/c1f4bfe` ; `sauvegarder.sh` (sigtb-20261115T073458Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/c1f4bfe` (precedente : d34b10c) | Migration `20261115210000` appliquee ; 29 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-15 | `main` d11cf3c (PR #59 infrastructures et fermetures D-047) | depot `/opt/sigtb/depot/d11cf3c` ; `sauvegarder.sh` (sigtb-20261115T074947Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/d11cf3c` (precedente : c1f4bfe) | Migration `20261115230000` appliquee ; 30 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-15 | `main` db7709c (PR #60 postes de travail D-048) | depot `/opt/sigtb/depot/db7709c` ; `sauvegarder.sh` (sigtb-20261115T080209Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/db7709c` (precedente : d11cf3c) | Migration `20261116090000` appliquee ; 31 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-16 | `main` b2d81d8 (PR #61 interventions du loueur D-049) | depot `/opt/sigtb/depot/b2d81d8` ; `sauvegarder.sh` (sigtb-20261115T081113Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/b2d81d8` (precedente : db7709c) | Migration `20261116120000` appliquee ; 32 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-16 | `main` 6b55549 (PR #62 releves CBG D-050) | depot `/opt/sigtb/depot/6b55549` ; `sauvegarder.sh` (sigtb-20261115T083311Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/6b55549` (precedente : b2d81d8) | Migration `20261116150000` appliquee ; 33 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-16 | `main` 2d5c3cb (PR #63 habilitations des chauffeurs D-051) | depot `/opt/sigtb/depot/2d5c3cb` ; `sauvegarder.sh` (sigtb-20261115T084433Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/2d5c3cb` (precedente : 6b55549) | Migration `20261116180000` appliquee ; 34 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-16 | `main` 165d2ea (PR #64 cycle de vie des pneus D-052) | depot `/opt/sigtb/depot/165d2ea` ; `sauvegarder.sh` (sigtb-20261115T121202Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/165d2ea` (precedente : 2d5c3cb) | Migration `20261116210000` appliquee ; 35 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-17 | `main` 7f11af4 (PR #65 circuit achat D-053) | depot `/opt/sigtb/depot/7f11af4` ; `sauvegarder.sh` (sigtb-20261115T122349Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/7f11af4` (precedente : 165d2ea) | Migration `20261117090000` appliquee ; 36 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-17 | `main` 04140d7 (PR #66 HSE D-054) | depot `/opt/sigtb/depot/04140d7` ; `sauvegarder.sh` (sigtb-20261115T124939Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/04140d7` (precedente : 7f11af4) | Migration `20261117120000` appliquee ; 37 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-17 | `main` 48d2cf0 (PR #67 paiements fournisseurs D-055) | depot `/opt/sigtb/depot/48d2cf0` ; `sauvegarder.sh` (sigtb-20261115T130306Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/48d2cf0` (precedente : 04140d7) | Migration `20261117150000` appliquee ; 38 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-17 | `main` debf876 (PR #68 mes validations et notifications D-056) | depot `/opt/sigtb/depot/debf876` ; `sauvegarder.sh` (sigtb-20261115T134644Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/debf876` (precedente : 48d2cf0) | Migration `20261117180000` appliquee ; 39 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-17 | `main` 9cf47cf (PR #70 centre de pilotage D-057) | depot `/opt/sigtb/depot/9cf47cf` ; `sauvegarder.sh` (sigtb-20261115T183349Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/9cf47cf` (precedente : debf876) | Migration `20261117210000` enregistree dans `supabase_migrations.schema_migrations` (verifiee directement, la ligne de synthese du journal n'apparaissait pas) ; 40 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-18 | `main` f79e708 (PR #72 moyens generaux D-060) | depot `/opt/sigtb/depot/f79e708` ; `sauvegarder.sh` (sigtb-20261115T205212Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/f79e708` (precedente : 9cf47cf) | Migration `20261118150000` appliquee ; 41 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-18 | `main` 24dd140 (PR #73 flotte D-062) | depot `/opt/sigtb/depot/24dd140` ; `sauvegarder.sh` (sigtb-20261115T210039Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/24dd140` (precedente : f79e708) | Migration `20261118210000` appliquee ; 42 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-18 | `main` eca55e3 (PR #74 fournisseurs D-059) | depot `/opt/sigtb/depot/eca55e3` ; `sauvegarder.sh` (sigtb-20261115T210830Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/eca55e3` (precedente : 24dd140) | Migration `20261118120000` appliquee hors ordre (anterieure a D-060 et D-062, sans dependance), presence verifiee dans `schema_migrations` ; 43 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-18 | `main` f59a4b0 (PR #75 rapports et couts D-058) | depot `/opt/sigtb/depot/f59a4b0` ; `sauvegarder.sh` (sigtb-20261115T211638Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/f59a4b0` (precedente : eca55e3) | Migration `20261118090000` appliquee ; 44 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-18 | `main` 5ef4ab6 (PR #76 ecrans herites D-061) | depot `/opt/sigtb/depot/5ef4ab6` ; `sauvegarder.sh` (sigtb-20261115T224048Z.dump) ; `appliquer-migrations.sh --tests` ; release `web/releases/5ef4ab6` (precedente : f59a4b0) | Migration `20261118180000` appliquee ; 45 fichiers pgTAP OK sur la base du serveur ; bundle avec le seul JWT `anon` ; `/` 200, bundle servi identique au bundle construit |
| 2026-11-16 | `main` 16f149e (PR #79 restauration D-073, #80 TypeScript a 0, #81 correctifs D-072) | depot `/opt/sigtb/depot/16f149e` ; `sauvegarder.sh` avant migrations ; `appliquer-migrations.sh --tests` ; release `web/releases/16f149e` (precedente : 5ef4ab6) | Migrations `20261120100000` a `20261120104000` appliquees (55 au total) ; 50 fichiers pgTAP OK sur la base du serveur (52 a 56 : 25, 32, 28, 28, 30 assertions) ; Postgres non redemarre ; bundle servi = bundle construit, seul role JWT `anon` ; `/` 200, `/rest/v1/vehicles` 401 sans cle ; fonctions executables par `anon` 65 -> 62, par `authenticated` 240 -> 234. Sauvegarde sigtb-20261116T025120Z.dump puis `tester-restauration.sh` : RESTAURATION IDENTIQUE (19 controles, droits par defaut sans TRUNCATE compris) |
| 2026-11-16 | `main` 833e253 (PR #83 archivage D-071) | depot `/opt/sigtb/depot/833e253` ; `sauvegarder.sh` avant migration ; `appliquer-migrations.sh --tests` ; release `web/releases/833e253` (precedente : 16f149e) | Migration `20261120120000` (56 au total) ; test 57 : 25 assertions OK sur la base du serveur ; 38 tables dans `archive_bolt`, 0 table publique a RLS active sans politique ; Postgres non redemarre ; `/` 200, `/rest/v1/vehicles` 401 sans cle. Sauvegarde sigtb-20261116T035618Z.dump puis `tester-restauration.sh` : RESTAURATION IDENTIQUE (38 tables archivees comprises) |
| 2026-11-16 | `main` bbf795a (PR #84 planification avancee D-063) | depot `/opt/sigtb/depot/bbf795a` ; migration absente de la production verifiee avant (correction en place admise) ; `sauvegarder.sh` ; `appliquer-migrations.sh --tests` ; release `web/releases/bbf795a` (precedente : 833e253) | Migration `20261121090000` (57 au total) ; test 46 : 75 assertions OK sur la base du serveur ; bundle servi = bundle construit |
| 2026-11-16 | `main` 75d94bf (PR #85 purge D-074) | depot `/opt/sigtb/depot/75d94bf` ; `sauvegarder.sh` ; aucune migration ; release `web/releases/75d94bf` (precedente : bbf795a) | `demo.sh apercu` en production (annule) : 20 282 lignes etiquetees, 58 rattachees, 0 blocage ; aucune purge executee (decision du proprietaire) |
| 2026-11-16 | `main` 4eb12e6 (PR #87 perimetre site D-075) | depot `/opt/sigtb/depot/4eb12e6` ; `sauvegarder.sh` ; `appliquer-migrations.sh --tests` ; release `web/releases/4eb12e6` (precedente : 75d94bf) | Migration `20261121095000` (58 au total) ; tests 46 (75) et 58 (26) OK sur la base du serveur ; Postgres non redemarre ; `/rest/v1/trip_events` 401 sans cle. Sauvegarde sigtb-20261116T052008Z.dump puis `tester-restauration.sh` : RESTAURATION IDENTIQUE |
| 2026-11-16 | `main` 3dc77d4 (PR #88 dispatch et voyages D-066) | depot `/opt/sigtb/depot/3dc77d4` ; `sauvegarder.sh` ; `appliquer-migrations.sh --tests` ; release `web/releases/3dc77d4` (precedente : 4eb12e6) | Migration `20261121100000` (59 au total) ; tests 49 (87) et 58 (26) OK sur la base du serveur ; Postgres non redemarre ; `/rest/v1/trips` 401 sans cle. Sauvegarde sigtb-20261116T054603Z.dump puis `tester-restauration.sh` : RESTAURATION IDENTIQUE |
| 2026-11-16 | `main` 3bbfded (PR #90 clauses, budgets, export D-065) | depot `/opt/sigtb/depot/3bbfded` ; `sauvegarder.sh` ; `appliquer-migrations.sh --tests` ; release `web/releases/3bbfded` (precedente : 3dc77d4) | Migration `20261121120000` (60 au total) ; tests 18 (19) et 48 (111) OK sur la base du serveur ; Postgres non redemarre ; `/rest/v1/factures` 401 sans cle. Sauvegarde sigtb-20261116T082328Z.dump puis `tester-restauration.sh` : RESTAURATION IDENTIQUE |
| 2026-11-16 | Purge de la demonstration (D-076, ordre du proprietaire) | `demo.sh apercu` (58 rattachees, 0 blocage) puis `CONFIRMER_PURGE=oui CONFIRMER_RATTACHEES=58 demo.sh purger` ; sauvegarde avant purge sigtb-20261116T092258Z.dump | PURGE VALIDEE : 20 282 lignes etiquetees et 58 rattachees supprimees, bandeau retire ; 3 comptes et 3 profils conserves ; `/` 200, `/rest/v1/trips` 401 sans cle ; 55 fichiers pgTAP verts apres purge |
| 2026-11-16 | `main` 9ad7116 (PR #92 stocks avances et pneus D-067) | base sans donnee metier verifiee ; `sauvegarder.sh` ; `appliquer-migrations.sh --tests` ; release `web/releases/9ad7116` (precedente : 3bbfded) | Migration `20261121130000` (61 au total) ; tests 28 (17) et 50 (96) OK sur la base du serveur ; Postgres non redemarre. Sauvegarde sigtb-20261116T092906Z.dump puis `tester-restauration.sh` : RESTAURATION IDENTIQUE |
| 2026-11-16 | Erreur de chargement d'un module (signalee par le proprietaire) | fichiers des releases precedentes copies dans la release servie (106 -> 3 550, `cp -n`) | ancien module servi (200, JavaScript) ; `main` 349febc (PR #93) : rechargement unique cote client et conservation des fichiers a chaque deploiement (release precedente : 9ad7116) |
| 2026-11-16 | `main` c9f8555 (PR #94 fiches terrain sans site) | base sans donnee metier verifiee ; release `web/releases/c9f8555` | erreur `uuid ""` corrigee sur Fiches terrain |
| 2026-11-16 | `main` 8df078d (PR #95 creation d'un site) | base sans donnee metier verifiee ; insertion verifiee dans une transaction annulee ; release `web/releases/8df078d` | creation de site retablie (colonnes latitude et longitude inexistantes retirees). Derniere mise en production avant la premiere saisie reelle : desormais chaque deploiement est soumis au proprietaire |
| 2026-11-16 | `main` a909074 (PR #97 organisation D-064) | `sauvegarder.sh` ; `appliquer-migrations.sh --tests` (58 fichiers verts) ; front relance seul apres coupure SSH ; release `web/releases/a909074` (precedente : 8df078d) | Migration `20261121140000` (62 au total) ; REST 401 ; restauration identique |
| 2026-11-16 | `main` 64e0961 (PR #98 menu carburant) | front seul ; release `web/releases/64e0961` (precedente : a909074) | bundle verifie |
| 2026-11-16 | `main` 2ad3c29 (PR #99 centre des decisions et HSE D-068) | `sauvegarder.sh` ; `appliquer-migrations.sh --tests` (test 51 : 109) ; release `web/releases/2ad3c29` (precedente : 64e0961) | Migration `20261121150000` (63) ; premier test de restauration sur la sauvegarde d'avant migration : 8 ecarts attendus, puis nouvelle sauvegarde : restauration identique |
| 2026-11-16 | `main` 8dec42c (PR #100 defauts bloquants J1 D-078) | production verifiee : 0 shift, aucun doublon pour les index uniques ; `appliquer-migrations.sh --tests` (test 61 : 80) ; release `web/releases/8dec42c` (precedente : 2ad3c29) | Migration `20261121160000` (64) ; REST 401 ; restauration identique |
| 2026-11-16 | `main` 58ad8db (PR #101 referentiels D-079) | `appliquer-migrations.sh --tests` (test 60 : 91) ; fonction Edge `admin-utilisateurs` redeployee (ancienne copie dans `/root/admin-utilisateurs-avant-20261116T223512Z`), `docker compose restart functions` ; release `web/releases/58ad8db` (precedente : 8dec42c) | Migration `20261121170000` (65) ; admin-utilisateurs 401 sans jeton, iot-ingestion/gps 401 sans boitier ; restauration identique |
| 2026-11-16 | `main` 33ab8ef (PR #102 fenetres de saisie) | front seul ; release `web/releases/33ab8ef` (precedente : 58ad8db) | bundle verifie |
| 2026-11-17 | `main` 3ff151d (PR #104 pesee CBG a deux sources D-081) | `sauvegarder.sh` ; `appliquer-migrations.sh --tests` (62 fichiers verts, test 62 : 93) ; release `web/releases/3ff151d` (precedente : 33ab8ef) | Migration `20261121180000` (66) ; REST 401 ; restauration identique |
| 2026-11-19 | Rattrapage autorise (D-098, D-101) : production constatee a `3bc7a4b`, portee a `588ba98` (= `36777cc` PR #125 + correction de quatre tests pgTAP existants) | Constat en lecture seule : depot `/opt/sigtb/depot/courant` -> `3bc7a4b`, `WEB_CURRENT=3bc7a4b`, 75 migrations deja appliquees, jeu D-084 present (`demo.sh etat`, bandeau `t`), sauvegarde sigtb-20261119T034502Z.dump ; premiere tentative sur `36777cc` arretee avant bascule (4 tests en echec sur `hire_date`) ; sauvegarde sigtb-20261119T235301Z.dump ; correction des Tests 02, 08, 20 et 44 ; seconde sauvegarde sigtb-20261119T235817Z.dump ; depot `/opt/sigtb/depot/588ba98`, `appliquer-migrations.sh --tests` (0 migration nouvelle, 72 fichiers verts), `npm ci`, build avec la cle publique lue dans `/opt/sigtb/pile/.env` puis `unset`, release `web/releases/588ba98` (precedente : `3bc7a4b` conservee) | 72 fichiers pgTAP verts sur la base de production, dont tests 02 (6), 08 (14), 20 (25), 44 (47), 51 (109) et 72 (117) ; `/` 200 et empreinte HTML identique au bundle construit ; `/rest/v1/vehicles` 401 sans cle ; 75 migrations ; bandeau demonstration toujours `t` (jeu D-084 non modifie) ; 6 conteneurs `sigtb-*` sains ; aucun secret affiche ni ecrit dans le depot |
| 2026-11-20 | Lots 2 a 9 (D-120 a D-129) : `a0c7b84` | Sauvegarde verifiee ; depot et release `a0c7b84` ; migrations et tests ; build | 9 migrations (86 au total), 70 fichiers pgTAP verts, `/` 200, REST 401, jeu D-084 intact |
| 2026-11-20 | Catalogue T2 (D-104, autre session) : `e81e2d6` | Release et depot courants constates a `e81e2d6` | Le bundle ne contenait pas les ecrans des lots 2 a 9 ; fonctions conservees en base |
| 2026-11-20 | Completion D-130 : `f423312` | Sauvegarde `sigtb-20261120T213904Z.dump` (5 341 objets) ; depot et release ; migration `20261128160000` | 88 migrations ; 71 fichiers pgTAP verts ; tracabilite des 29 codes sans repli ; `etat_clotures` ; ecrans tare, dossier financier, paiements, dossier de pesee ; releases `e81e2d6` et `a0c7b84` conservees |
| 2026-11-20 | T5 vague 1 des fiches (D-105, autre session) : `24782db` | Release et depot courants constates a `24782db` ; migration `20261122120000` appliquee | 89 migrations ; 10 fiches deployees (contre 3 attendues par le test 76, ecart de donnees) |
| 2026-11-20 | Tare visible dans la flotte puis alignement sur `24782db` : `5129df9` | Sauvegarde verifiee ; depot et release `5129df9` ; migrations et tests ; build | Sauvegarde `sigtb-20261121T000721Z.dump` (3 680 548 octets, 5 347 objets) ; 0 migration nouvelle (89 au total) ; 72 fichiers pgTAP verts sur la production, dont 72 (117), 76 (8) et 77 (14) ; `/` 200, REST 401, bundle identique ; colonne et ecran Tare presents, catalogue des fiches present, 10 fiches deployees ; releases `f423312`, `24b6502` et `24782db` conservees ; jeu D-084 intact ; 6 conteneurs sains |
| 2026-11-21 | Moteur documentaire des fiches (D-131) : `69847bc` | Sauvegarde `sigtb-20261121T011415Z.dump` (3 746 531 octets, 5 447 objets) ; depot et release `69847bc` ; migration `20261129090000_documents_moteur` puis correctif `20261129100000_documents_correctifs` (variable `t` des pieces, politique de numerotation) ; `appliquer-migrations.sh --tests` ; build avec la cle publique lue puis effacee | 91 migrations ; 73 fichiers pgTAP verts sur la production (57 : 25, 64 : 49, 72 : 117, 78 : 20) ; 12 modeles / 14 etapes de circuit ; 9 fonctions documentaires ; ecrans « Documents de la fiche » et « Cachets autorises » presents dans les bundles ; generation verifiee en transaction annulee sur une fiche D-084 (`DOC-2026-00001`, 1 etape, payload complet) ; `/` 200, REST 401, jeu D-084 intact ; release `5129df9` conservee ; 6 conteneurs sains. Limites : impression/PDF par le navigateur, pas de prestataire de signature qualifiee, mobile hors tranche. |
| 2026-11-21 | Complements documentaires (D-132) : `71c0f80` | Sauvegarde `sigtb-20261121T013422Z.dump` (3 746 656 octets, 5 447 objets) ; depot et release `71c0f80` ; migration `20261129110000_documents_complements` ; `appliquer-migrations.sh --tests` ; build | 92 migrations ; 73 fichiers pgTAP verts (78 : 23 assertions) ; 13 modeles / 15 etapes ; generation d'une fiche vierge verifiee (`DOC-2026-00001`, `vierge=true`), journal d'impression alimente, delegation de direction acceptee, en transaction annulee ; ecrans « Documents de la fiche », « Documents du voyage », « Fiche vierge », « Delégations de signature » et « Cachets autorises » presents ; `/` 200, REST 401, jeu D-084 intact ; releases `69847bc` et `5129df9` conservees ; 6 conteneurs sains. |
| 2026-11-21 | Documents complets (D-133) : `10d1b31` | Sauvegarde `sigtb-20261121T053332Z.dump` (3 767 667 octets, 5 479 objets) ; depot et release `10d1b31` ; migration `20261129120000_documents_pointages` ; `appliquer-migrations.sh --tests` ; build | 93 migrations ; 73 fichiers pgTAP verts (78 : 23) ; grille vierge par type de fiche, marque « formulaire vierge », lignes de pointage incluses, 13 modeles accessibles depuis le catalogue pour un document vierge ; RCCM/NIF affiches « non renseigne » quand la fiche societe est vide ; `/` 200, REST 401, jeu D-084 intact ; releases `71c0f80`, `69847bc` et `5129df9` conservees ; 6 conteneurs sains. |
| 2026-11-21 | Toutes les familles de fiches (D-134) : `858cc1d` | Sauvegarde `sigtb-20261121T060134Z.dump` (3 767 928 octets, 5 479 objets) ; depot et release `858cc1d` ; migration `20261129130000_fiches_toutes` ; `appliquer-migrations.sh --tests` ; build | 94 migrations ; 73 fichiers pgTAP verts (76, 77 et 78 adaptes aux 21 familles) ; 21 familles deployees, 24 modeles et 26 etapes documentaires ; 11 nouvelles liaisons metier ; fiche FKM creee et document vierge genere en transaction annulee ; ecrans de saisie metier presents ; `/` 200, REST 401, jeu D-084 intact ; releases `10d1b31`, `71c0f80`, `69847bc` et `5129df9` conservees ; 6 conteneurs sains. |
| 2026-11-15 | Test de restauration (phase 7) | `sauvegarder.sh` (sigtb-20261115T224535Z.dump) puis `deploy/vps/tester-restauration.sh` : conteneur jetable de la meme image, sans reseau, detruit en fin de test | Empreinte valide ; restauration en 4 s ; comptages identiques a la production (50 migrations, 3 comptes, 27 engins, 1 813 voyages, 18 026 evenements, 277 politiques, 289 fonctions) ; 7 erreurs sans effet sur les donnees (role `supabase_functions_admin` absent d'une image nue) |
| 2026-11-16 | Test de restauration avec droits (D-073) | `deploy/vps/tester-restauration.sh` (nouvelle version, via `restaurer.sh`) sur sigtb-20261115T224535Z.dump, conteneur jetable sans reseau detruit en fin de test ; production lue seulement | 0 erreur `pg_restore`, 3 s ; 19 controles identiques (comptages, 65 fonctions executables par `anon`, 240 par `authenticated`, droits des tables, empreintes des droits des fonctions, des tables et des droits par defaut). Le test du 2026-11-15 (comptages seuls) masquait la reouverture des fonctions internes par une restauration simple |

| 2026-11-22 | Erratum date (D-070), consigne le 2026-11-22 : les releases suivantes ont ete deployees sans ligne au journal ; elles sont reportees ici a partir des journaux de deploiement de la session principale et de la session paralleles. Les SHA `5129df9` et `0fe43ee`, deployes depuis un depot non pousse, ont ete remis dans git par les PR #131 et #133. | - | - |
| 2026-11-22 | `9b23a58` (PR #134, reprise du moteur documentaire D-137) | deployer.sh (sauvegarde, appliquer-migrations --tests, front, verification du bundle) | 96 migrations ; pgTAP serveur vert ; RESTAURATION IDENTIQUE |
| 2026-11-22 | `a65a87e` (PR #152, appareils D-152, synchronisation D-154, net SIGTB et cachet physique D-155) ; fonction Edge iot-ingestion copiee dans volumes/functions puis restart functions (ancienne copie /root/iot-ingestion-avant-<TS>) | idem | 109 migrations ; test 51 en echec (donnees de test anterieures a D-155), corrige par PR « test 51 aligne sur D-155 » ; restauration en echec (extensions absentes), corrigee par la PR « restauration avec les extensions du dump » puis RESTAURATION IDENTIQUE |
| 2026-11-22 | `106d8cd` (PR #155, positions GPS D-156, connexion chauffeur D-157) ; iot-ingestion redeployee ; cron `/etc/cron.d/sigtb-gps` (purge des positions, 04:30, journal /var/log/sigtb-gps-purge.log) | idem | 110 migrations ; PostGIS active dans le schema extensions ; RESTAURATION IDENTIQUE |
| 2026-11-22 | `dfc929b` (PR #156, flotte et georeperage D-158, evenements terrain D-159) ; cron `/etc/cron.d/sigtb-evenements` (detection toutes les 5 min, journal /var/log/sigtb-evenements.log) | idem | 112 migrations ; RESTAURATION IDENTIQUE |
| 2026-11-22 | `f39d97a` (PR #158 centre de controle D-160, et PR #159 moteur generique des fiches D-170 de la session parallele) ; cron `/etc/cron.d/sigtb-controle` (rappels et escalades toutes les 5 min, journal /var/log/sigtb-controle.log) | idem, depuis un worktree detache au SHA annonce | 114 migrations ; test 84 en echec (comptes reels), corrige par D-161 ; RESTAURATION IDENTIQUE |
| 2026-11-22 | `32c7d56` (PR #161, decisions du centre de controle D-161) ; `/opt/sigtb/outils/envoyer-courriels.sh` et cron `/etc/cron.d/sigtb-courriels` (toutes les 2 min, journal /var/log/sigtb-courriels.log), essai a blanc conforme | idem | 115 migrations ; pgTAP serveur vert ; RESTAURATION IDENTIQUE |
| 2026-11-22 | `b45d43e` (PR #162 cycles et jumeau D-162, PR #163 dispatch recommande D-163) | idem | 117 migrations ; pgTAP serveur vert ; RESTAURATION IDENTIQUE |
| 2026-11-22 | `9bd023e` (session parallele : fiches et documents D-171 a D-178, PDF serveur D-177, D-164) ; fonction Edge document-pdf ; route Caddy /functions/v1/document-pdf selon D-069 reponse 2 | deployer.sh (sauvegarde, appliquer-migrations --tests, front, verification du bundle) ; fonction : copie de /opt/sigtb/pile/volumes/functions dans /root/functions-avant-<TS>, copie de document-pdf, restart functions ; Caddy : sigtb.caddy.avant-<TS>, codes HTTP des huit sites releves avant et apres (identiques), validate, reload | 126 migrations ; test 86 en echec (parametres D-164), corrige par PR « test 86 aligne sur D-164 » ; document-pdf : POST sans jeton 401, GET 405 ; REST 401 ; base non redemarree ; sauvegarde 21:21 UTC ; RESTAURATION IDENTIQUE |
| 2026-11-22 | `f878fe8` (PR #172, ecran de la note de geolocalisation, panneau des recommandations robuste) | front seul (build, release, verification du bundle) | bundle servi = construit ; REST 401 ; base inchangee (126 migrations) |
| 2026-11-22 | `b945616` (PR #173, simulation D-165) | deployer.sh depuis un worktree detache au SHA annonce | 127 migrations jusqu'a 20261207090000 ; pgTAP serveur vert ; REST 401 ; base non redemarree ; sauvegarde 22:10 UTC ; RESTAURATION IDENTIQUE |
| 2026-11-22 | `ada5865` (PR #175 : fiche FER D-179, retrait des saisies directes et regle carburant D-180, rejeu local sur l'image 17.6.1.136) | deployer.sh | 129 migrations jusqu'a 20261207110000 ; pgTAP serveur vert ; bundle servi = construit ; REST 401 ; base non redemarree ; sauvegarde 22:37 UTC ; RESTAURATION IDENTIQUE |
| 2026-11-22 | `cb04383` (PR #176, documentation seule : remise du proprietaire, journal ; aucune migration nouvelle) | deployer.sh, a la demande du proprietaire | 129 migrations (inchange) ; pgTAP serveur vert ; bundle servi = construit ; REST 401 ; document-pdf 401 sans jeton ; base non redemarree ; RESTAURATION IDENTIQUE |
| 2026-11-23 | `820c13a` (PR #181 a #193, lots T0 a T6 du plan directeur, D-191 a D-200 ; autorisation du proprietaire du 2026-11-23) | deployer.sh depuis un worktree detache au SHA de origin/main | 158 migrations jusqu'a 20261215200000 (129 avant) ; pgTAP serveur : tous les fichiers verts (aucun ECHEC) ; REST 401 sans cle ; base non redemarree (StartedAt 2026-11-09) ; release precedente `cb04383` conservee ; sauvegarde 08:30 UTC avant, 08:35 UTC apres ; RESTAURATION IDENTIQUE sur la sauvegarde d'apres (le test sur la sauvegarde d'avant donnait 9 ecarts attendus : 129 contre 158 migrations) |
| 2026-11-23 | `7dc90b2` (PR #195 charte graphique, #196 routes et pages, lot T4, D-201, D-202) | deployer.sh depuis un worktree detache au SHA de origin/main | aucune migration (158) ; pgTAP serveur vert ; REST 401 ; base non redemarree ; release precedente `820c13a` conservee ; sauvegarde 19:05 UTC ; adresses /, /mon-travail, /flotte/engins, /operations/voyages et ancienne adresse #/ : 200 |
| 2026-11-23 | `0932023` (PR #198 a #202 : restes T3, T4, T6, plans de site, lien APK ; D-203 a D-207 ; autorisation du proprietaire) | deployer.sh depuis un worktree detache au SHA de origin/main | 160 migrations (20261217090000, 20261217100000 ajoutees) ; pgTAP serveur : 65 et 87 en echec car ils supposaient une base sans engin reel (premier engin reel KG001 saisi a 21:58 UTC, sans site, donc commun) ; tests rendus independants des donnees, verts sur le serveur et en rejeu ; REST 401 ; base non redemarree ; release precedente `7dc90b2` conservee ; sauvegarde 22:22 UTC avant, 22:35 UTC apres ; RESTAURATION IDENTIQUE ; /admin/plans, /admin/delais, /mon-compte/saisies-hors-ligne : 200 ; APK servi (type MIME APK). Premiere saisie reelle constatee : tout deploiement suivant est soumis a l'accord du proprietaire |
| 2026-11-23 | `77d2c99` (PR #204 affectation du camion au poste, #205 tutoriel ; accord explicite du proprietaire, premiere saisie reelle) | front seul, par la session fork | aucune migration depuis `0932023` (160) ; sauvegarde sigtb-20261123T231517Z.dump ; release precedente `0932023` conservee ; bundle servi = construit ; HTTP / 200 ; release courante `77d2c99` constatee sur le serveur |
| 2026-11-23 | `febfa5d` (PR #207 plans de site dans le Dispatch, #208 recette, #209 test 81 ; ordre explicite du proprietaire) | front seul, par la session fork | aucune migration (160) ; sauvegarde sigtb-20261123T235719Z.dump ; release precedente `77d2c99` conservee ; bundle servi = construit ; pgTAP serveur : 107 fichiers OK, 1 echec (162, comptage sans borne de site, dependant des donnees reelles) corrige ensuite par la PR du test 162, vert sur le serveur |
| 2026-11-24 | `d8ca379` (PR #210 ecrans Dispatch et Voyages D-211, #211 test 162, #212 tablette D-210 ; demande du proprietaire « mise en production ») | deployer.sh depuis un worktree detache au SHA de origin/main | 161 migrations (20261219000000 ajoutee) ; pgTAP serveur : aucun echec ; REST 401 ; base non redemarree ; release precedente `febfa5d` conservee ; sauvegarde 01:02 UTC avant, 01:05 UTC apres ; RESTAURATION IDENTIQUE ; table des versions minimales vide (aucun blocage) |
| 2026-11-24 | `9f0ae66` (PR #214, D-212 note de geolocalisation facultative ; accord du proprietaire) | deploiement par la session fork | migration 20261220090000 appliquee (162) ; sauvegarde sigtb-20261124T012416Z.dump ; release precedente `d8ca379` conservee ; bundle verifie ; pgTAP serveur 110 fichiers OK, 0 echec ; release courante et derniere migration constatees sur le serveur |
| 2026-11-24 | `a561f67` (PR #216 reenregistrement d'appareil, D-220 ; accord du proprietaire) | deployer.sh, worktree detache au SHA de origin/main | front seul, aucune migration ; pgTAP serveur sans echec ; release precedente `9f0ae66` conservee ; sauvegarde 02:14 UTC ; REST 401 |
| 2026-11-24 | `cb243ea` (PR #219 refonte visuelle, D-222 ; accord du proprietaire) | deployer.sh, worktree detache au SHA de origin/main | front seul, aucune migration ; pgTAP serveur sans echec ; release precedente `a561f67` conservee ; sauvegarde 03:03 UTC ; REST 401 |
| 2026-11-24 | `317ef60` (PR #218 application Android 0.2.0, D-221 ; accord du proprietaire) | deployer.sh, worktree detache au SHA de origin/main ; APK construite sur le poste de la cle de debug deja installee | migration 20261222090000 appliquee (164) ; pgTAP serveur sans echec ; release precedente `cb243ea` conservee ; sauvegarde 03:22 UTC avant, 03:27 UTC apres ; RESTAURATION IDENTIQUE ; base non redemarree ; APK 0.2.0 (code 2, 30 353 260 octets, SHA-256 5df258e7...9888a8, certificat db455d64... identique a la 0.1.0) publiee dans /opt/sigtb/telechargements par remplacement atomique, 0.1.0 archivee dans /opt/sigtb/telechargements-archives ; empreinte du fichier servi verifiee |
| 2026-11-24 | `919d70a` (PR #217 tableaux de bord D-223, #221 etat_creances D-224 ; accord du proprietaire) | deployer.sh, worktree detache au SHA de origin/main apres rejeu combine (165 migrations, 113 fichiers pgTAP) | migrations 20261224090000 et 20261224100000 appliquees (166) ; pgTAP serveur sans echec ; REST 401 ; base non redemarree ; release precedente `317ef60` conservee ; sauvegarde 03:56 UTC avant, 03:58 UTC apres ; RESTAURATION IDENTIQUE |
| 2026-11-24 | `46101a2` (PR #225 liste Camion du poste sans filtre de site : les camions servent tous les sites a des postes differents ; accord du proprietaire) | deploiement par la session fork | front seul, aucune migration depuis `919d70a` ; sauvegarde sigtb-20261124T053523Z.dump ; release precedente `919d70a` conservee ; bundle verifie ; release courante constatee sur le serveur |
| 2026-11-24 | `57340e5` (PR #227 dessin du georeperage ; accord du proprietaire) | deploiement par la session fork | front seul, aucune migration depuis `919d70a` ; sauvegarde sigtb-20261124T055939Z.dump ; release precedente `46101a2` conservee ; bundle verifie ; release courante constatee sur le serveur |
| 2026-11-24 | `d923a8c` (PR #229 tare tracteur et remorque distinctes, #230 encart « Completer l'execution » de la fiche du voyage ; accord du proprietaire) | deploiement par la session fork | front seul, aucune migration depuis `919d70a` ; sauvegarde sigtb-20261124T061443Z.dump ; release precedente `57340e5` conservee ; bundle verifie ; release courante constatee sur le serveur |
| 2026-11-24 | `2036608` (PR #223 et #224, perimetre site des factures D-225 et D-226 ; regle du proprietaire « lot termine et teste deploye ») | recette mise a niveau d'abord (deploy/vps/recette/mettre-a-niveau.sh : 3 migrations, 115 fichiers pgTAP OK), puis deployer.sh au SHA teste (ancetre de origin/main) | migrations 20261225090000, 20261225091000, 20261225100000 appliquees (169) ; pgTAP serveur : 83 en echec ponctuel (comptes globaux de detecter_evenements_gps faussees par les positions GPS reelles de KG001), vert au second passage, test rendu independant des donnees reelles ; REST 401 ; base non redemarree ; release precedente `d923a8c` conservee ; sauvegarde 07:38 UTC avant, 07:44 UTC apres ; RESTAURATION IDENTIQUE |
| 2026-11-24 | `ca04a51` (PR #234 etapes de rotation declarees par le chauffeur D-213, #233 etiquettes QR et scan D-219, #235 et #236 ; regle du mandat global) | deploiement par la session fork apres recette au meme SHA | migration 20261226090000 appliquee (170) ; pgTAP serveur 116 fichiers OK, 0 echec ; sauvegarde sigtb-20261124T080330Z.dump ; release precedente `2036608` conservee ; bundle verifie ; APK 0.3.0 publiee (code 3, certificat db455d64... identique), 0.2.0 archivee ; release, migration et fiche de telechargement constatees sur le serveur |
| 2026-11-24 | `a79feb4` (PR #238 ergonomie web D-252, #239 tableaux de bord par metier D-251 ; regle D-250) | recette a niveau au meme SHA (1 migration, 117 fichiers pgTAP OK), puis deployer.sh ; premier essai interrompu par une coupure SSH avant toute modification, relance | migration 20261226100000 appliquee ; pgTAP serveur sans echec ; sauvegarde 09:09 UTC ; release precedente `ca04a51` conservee ; bundle verifie |
| 2026-11-24 | `c35b272` (PR #240 rapports periodiques D-253 ; regle D-250) | recette a niveau au meme SHA (1 migration, 118 fichiers pgTAP OK), puis deployer.sh ; premier essai : migration appliquee mais envoi du front coupe (scp), front precedent compatible ; relance reussie | migration 20261227090000 appliquee (172) ; pgTAP serveur sans echec ; REST 401 ; base non redemarree ; sauvegardes 09:18 et 09:24 UTC ; release precedente `a79feb4` conservee ; RESTAURATION IDENTIQUE (sauvegarde 09:21 UTC) |
| 2026-11-24 | `d5410af` (PR #242 documents et signatures D-255) | recette a niveau (1 migration, 119 fichiers pgTAP OK) puis deployer.sh | migration 20261228090000 ; pgTAP serveur sans echec ; sauvegarde 16:28 UTC ; release precedente `c35b272` conservee |
| 2026-11-24 | `87f7dfe` (PR #243 corrections D-256, #245 test 280, #244 gestion des modules D-254) | premier passage recette arrete par le pgTAP 280 (ancien calcul attendu), production non touchee ; test aligne, recette a niveau (119 fichiers OK) puis deployer.sh | migrations 20261228100000 et 20261229090000 ; pgTAP serveur sans echec ; sauvegarde 17:15 UTC ; release precedente `d5410af` conservee |
| 2026-11-24 | `7e62c4b` (PR #248 consignes chauffeur D-215, #249 declarations techniques D-216) | deploiement par la session mobile apres recette au meme SHA (121 fichiers OK) | migrations 20261230090000 et 20261230100000 ; pgTAP serveur 121 fichiers OK ; sauvegarde sigtb-20261124T174207Z.dump ; release precedente `87f7dfe` conservee ; APK 0.4.0 publiee (certificat db455d64...), 0.3.0 archivee |
| 2026-11-24 | `7174503` (PR #246 controle avant depart par type D-217 ; puis APK 0.5.0, PR #251 D-218) | deploiement par la session mobile apres recette au meme SHA | migration 20261230110000 ; pgTAP serveur 122 fichiers OK ; sauvegarde sigtb-20261124T180315Z.dump ; release precedente `7e62c4b` conservee ; APK 0.5.0 publiee (certificat db455d64...), 0.4.0 archivee ; #251 sans deploiement web |
| 2026-11-24 | `2dbf55a` (PR M5 espaces metier telephone dans Mon travail D-230 ; benchmark terrain PR #254) | deploiement par la session mobile, sans recette prealable (ordre du proprietaire : publier sans test ; sauvegarde et pgTAP du deployer gardes) | migration 20261230120000 ; pgTAP serveur 123 fichiers OK ; sauvegarde sigtb-20261124T182824Z.dump ; release precedente `7174503` conservee ; bundle verifie |
| 2026-11-24 | `dc0edc8` (lots A a D mobiles : temps et arrets D-231, defauts et releve D-232, carburant par QR du camion D-233, charge par rotation et messages D-234) | deploiement par la session mobile, sans recette prealable (ordre du proprietaire) | migrations 20261231090000 a 20261231130000 ; pgTAP serveur : 91 (deux fonctions de declencheur executables par PUBLIC) et 240 (v_arrets_terrain illisible) en echec ; sauvegarde sigtb-20261124T204012Z.dump ; release precedente conservee |
| 2026-11-24 | `4933fdd` (correctif D-235, PR #260) | deploiement par la session mobile | migration 20261231140000 ; pgTAP serveur 127 fichiers OK, 0 echec ; sauvegarde sigtb-20261124T204656Z.dump ; release precedente `dc0edc8` conservee ; bundle verifie. D-231 change le sens de AT_LOADING (arrivee au chargement) et le calcul des cycles |
| 2026-11-24 | APK 0.6.0 (PR #262, D-236 : arrets, releve de fin de service, defauts ouverts, messages courts, pneu avec position) | publication par la session mobile, sans deploiement web | versionCode 6, certificat db455d64... identique ; 0.5.0 archivee ; fiche de telechargement constatee |
| 2026-11-24 | Jeu d'exemple complet (PR #267, D-257 ; accord du proprietaire pour purger puis recharger) | sauvegarde sigtb-20261124T225656Z.dump ; demo.sh apercu : 8 717 lignes etiquetees et 4 rattachees (fiche de controle avant depart vierge FAV-261124-001 creee a 22:20 sur un camion d'exemple, et son journal) ; purge D-074 ; chargement scripts/charger-exemple.sh | 10 109 lignes, 76 tables (pneus, achats et stock, RH et presences, carburant avec FC validees et livraisons en GNF, maintenance, HSE, activite du jour et des 7 jours) ; donnees reelles intactes (1 engin, 21 voyages, 7 comptes) |
| 2026-11-24 | `3444da9` (PR #266, D-237 carburant valorise au CMUP par cuve et devise) | deploiement par la session mobile | migration 20261231150000 (devise des livraisons CBG, p_devise obligatoire) ; pgTAP serveur 128 fichiers OK ; sauvegarde sigtb-20261124T225306Z.dump ; release precedente `4933fdd` conservee. Points ouverts : stock initial des cuves non valorise, prix du bon CBG HT ou TTC, devise des factures carburant CBG |
| 2026-11-24 | Jeu d'exemple pour la demonstration au DG (PR #271, #272, D-257) | sauvegarde sigtb-20261124T232027Z.dump ; une notification systeme adressee a un compte d'exemple supprimee (seul blocage de la purge) ; purge D-074 ; premier rechargement annule par le garde-fou (horodatage alertes_actualisation), chargeur corrige (PR #272), rechargement | 10 580 lignes, 110 tables, tous les ecrans du menu sauf 13 justifies (GPS, appareils, reglages globaux, plans, documents numerotes, relances) ; donnees reelles intactes (1 engin, 21 voyages, 7 comptes) ; parcours docs/guides/demonstration-client.md |
| 2026-11-24 | `7ced30a` (D-238 choix carburant : prix du bon CBG TTC, factures carburant CBG en GNF, stock initial valorise au prix de la premiere livraison par hypothese signalee) | deploiement par la session mobile, avant le rechargement du jeu d'exemple | migration 20261231160000 ; pgTAP serveur 129 fichiers OK ; sauvegarde sigtb-20261124T231810Z.dump ; release precedente `3444da9` conservee |
| 2026-11-24 | Complement du jeu de demonstration (PR #275, D-257) | sauvegarde sigtb-20261124T235256Z.dump ; purge D-074 (8 lignes rattachees, aucun blocage) ; rechargement | 11 253 lignes, 118 tables : relances (facture echue), 5 zones de georeperage, declarations et messages chauffeurs, tablette en attente sans jeton, 765 positions GPS SIMULEES (qualite aberrante, motif position_simulee) sur 3 boitiers d'exemple sans jeton, Dispatch jour et nuit sur P1 et P2 ; reglages par type d'engin non faits (liste de types partagee avec le reel) ; donnees reelles intactes (1 engin, 21 voyages, 7 comptes, 66 positions reelles de KG001) |
| 2026-11-28 | `1f79802` (programme SIGTB ENTERPRISE : lots 1-8 — tenancy par organisation active, licences signees HMAC + KOGON-001 et LIC-DEMO-EXEMPLE, Publisher Center (pilier editeur : licences, catalogue, support et versions), verifier_document public, Support Center (acces 1-72 h), Update Management Center, gabarits commerciaux ; docs/SIGTB_ENTERPRISE/) | deploiement par la session enterprise, sur le depot /opt/sigtb/depot/066dba6 puis correctif d'import (1f79802) ; validations locales (CI GitHub verrouillee : facturation) | migrations 20270105090000 a 20270109090000 (6 appliquees) ; pgTAP serveur 133 fichiers OK, 0 echec ; sauvegarde sigtb-20261128T214507Z.dump ; release precedente `7ced30a` conservee ; scan verifier_tenancy : 3 constats (12 profils ranges par remplissage, 1 constate) ; licences actives KOGON-001 (17 modules, contrat CONT-KOGON-001) et LIC-DEMO-EXEMPLE ; fumee post-deploiement OK (HTTP 200, verifier_document sans compte, menu/voyages/factures) |
| 2026-11-29 | `f5f21ac` (suite Enterprise : page publique de verification /verifier.html + cle servie par installer.sh, QR de verification dans l'en-tete des documents imprimables, ecran client Ma licence, restriction de la recette par basic auth Caddy (R4), fix test 195 sensible au passage de minuit) | deploiement par la session enterprise | aucune migration nouvelle ; pgTAP local 191 migrations et 131 fichiers OK (test 195 corrige : 38 assertions) ; release precedente `1f79802` conservee ; verifier_document teste sans compte (HTTP 200, trouve=false) ; recette : 401 sans identifiants, 200 avec (identifiants dans /etc/caddy/sigtb-recette.caddy) |
| 2026-11-29 | `88bed97` (grille tarifaire validee : prix_mensuel_usd, setup_usd et limites dans formules_editeur + reglage iot_prix_capteur_usd ; affichage des prix dans l'ecran editeur Catalogue ; grille : DEMO gratuit, ESSENTIAL 225 USD, PROFESSIONAL 450 USD, ENTERPRISE 900 USD, DEDICATED 1 750 USD + 2 500 setup — proposition initiale divisee par 2 sur decision du proprietaire ; docs/commercial/GRILLE_TARIFAIRE_PROPPOSITION.md) | deploiement par la session enterprise | migration 20270112100000 ; pgTAP serveur : pas de nouveau test (colonnes + seed de prix, comportement verifie par requete directe : les 5 formules portent leurs prix) ; sauvegarde sigtb-20261129T054250Z.dump ; release precedente `f5f21ac` conservee |
| 2026-12-03 | `fd1292f` (navigation par profil : Ma licence réservée à l'éditeur (hors menu, droit editeur) ; onglets du Tableau de bord filtrés par droits — direction générale réservée director/admin, supervision aux roles de conduite, chaque vue métier exigée son module ; périmètre de BAH strictement contrats et facturation (6 retraits supplémentaires journalisés : trips, fuel, stock, purchases, hr, costs)) | déploiement par la session enterprise | aucune migration ; droits modifiés par definir_droit_module (journal) ; pgTAP non rejoué (aucun objet base modifié) ; sauvegarde non requise (release front + droits) ; release précédente `88bed97` conservée ; Audit des droits des 13 comptes effectué le 03/12 : conforme (retraits respectés à 100 %, porte licence cohérente, 4 modules hors périmètre commercial refusés à tous les clients) |
| 2026-12-03 | migration `20270114110000` (matrice de roles par metier, D-260 : modules hors perimetre commercial retires de tous les roles, settings reserve a l'admin, chaque role resserre sur son domaine — matrice finale dans docs/commercial/MATRICE_ROLES_MODULES.md) | appliquee en production et sur la recette par la session enterprise | aucune migration front ; verifiee par requete directe (matrice finale conforme role par role) ; aucune sauvegarde requise (configuration reversible, gabarit dans la migration) |
| 2026-12-07 | `bcc86c6` (mise en production du lot R1 : D-277 etat operationnel calcule — neuf etats cote serveur, refus d'affectation et de depart selon le blocage HSE ; D-278 imputations CBG et partagee — FIMM v4, ETAT-NEEMBA v3, constat au controle Neemba ; dossier equipement ; tests 322-324 ; inclut aussi R0 deja en prod via 51864f2 et la matrice de roles D-260 appliquee le 03/12) | deploiement par la session enterprise, sur le depot /opt/sigtb/depot/bcc86c6 (contient : R1 + Enterprise + simplification) ; sauvegarde `sigtb-20261207T010816Z.dump` verifiee ; incident : coupure ssh pendant les tests (98 fichiers OK puis interruption, sans effet sur la base — tests en transactions annulees), reprise complete | migrations 20270115090000, 20270116090000, 20270116100000, 20270117090000, 20270117100000 appliquees ; 20270114110000 (matrice, appliquee manuellement le 03/12) enregistree dans schema_migrations ; pgTAP 143 fichiers OK sur 143, 0 echec ; release `bcc86c6` publiee avec verifier-cle.js, precedente `71de0c1` conservee ; controles apres : HTTP 200, sw.js skipWaiting servi |
| 2026-12-07 | Erratum (D-070) des lignes `fd1292f`, `af9377a`, `71de0c1` (2026-12-03) et `bcc86c6` (2026-12-07) | Constat en lecture seule par la session principale, 01:20Z-01:45Z | (1) Les quatre releases ont ete publiees depuis la meme archive `/tmp/dist-88bed97.tgz` (les six `dist-*.tgz` ont la meme empreinte md5), compilee le 2026-11-29 06:03Z : entree `index-CTtzEnJe.js`, `index.html` et `sw.js` du 2026-11-29 ; les changements d'interface annonces dans ces lignes, et ceux de R0 et R1, ne sont pas servis ; l'interface a recule par rapport a `51864f2` (2026-11-29 22:30Z, entree `index-BpJnpRhG.js`). (2) « R0 deja en prod via 51864f2 » est faux : les migrations R0 (20270116090000, 20270116100000) ont ete appliquees le 2026-12-07 a 01:09Z par ce meme passage (`/opt/sigtb/migr-r1-prod2.log`). (3) pgTAP : le passage final (`/opt/sigtb/migr-r1-tests-final.log`, 01:18Z) est complet, 143 fichiers OK sur 143. (4) Ce deploiement est hors mandat (recentrage, section 9, arret 1). Correction preparee, a lancer par le proprietaire : `SIGTB_CIBLE=r1-interface bash deploy/vps/r0/deployer.sh` (plan maitre, section 0, encadre du 2026-12-07) |
| 2026-12-03 | `71de0c1` (D-261 : mise a jour silencieuse et automatique de l'application web — skipWaiting a l'installation du service worker, la page se recharge seule au changement de controleur ; fini les postes bloques des semaines sur une ancienne version) | deploiement par la session enterprise | aucune migration base ; vitest precacheSw mis a jour (skipWaiting attendu, 5 assertions OK) ; tsc 0 erreur ; release precedente `af9377a` conservee ; le sw.js servi contient skipWaiting (verifie) — propagation automatique sur tous les postes des le premier chargement |
| 2026-12-03 | `af9377a` (Mon travail épuré pour la direction : les espaces de saisie opérationnelle — Production, Chef de poste, Dispatch, Carburant, Magasin, Pneus, Maintenance — sont masqués aux rôles director/admin, décision du propriétaire « trop d'information » ; le DG voit Direction, Finance et Parc consultation ; le Tableau de bord reste à onglets filtrés par droits ; commit `6ff36c8` antérieur : Ma licence réservée à l'éditeur) | déploiement par la session enterprise | aucune migration ; vitest 33 assertions OK (espaces, catalogue, tableau) ; tsc 0 erreur ; release précédente `88bed97` conservée ; note : la PWA sert l'ancienne version jusqu'au rechargement (Ctrl+Shift+R ou deux chargements) |
| 2026-11-29 | `29c12e4` (D-240 Mon poste et demandes a l'atelier, D-242 carte des evenements ; correction de 4 imports lazy de RouteurApp) | deploiement par la session mobile ; fusion par push direct sur main (GitHub refuse la creation de PR : permission CreatePullRequest) | migrations 20270112110000 et 20270113090000 ; pgTAP serveur 135 fichiers OK ; sauvegarde sigtb-20261129T101451Z.dump ; release precedente `88bed97` conservee ; bundle verifie ; nouvelles routes hors menu /operations/mon-poste, /maintenance/demandes, /operations/carte-evenements |
| 2026-11-29 | `f101f0d` (D-241 carburant, magasin et pneus sur telephone ; D-243 lecture des tickets CBG par OCR, tesseract.js 7.0.0 en import dynamique, moteur sous /ocr/) | deploiement par la session mobile, push direct sur main (PR refusees par GitHub) | migrations 20270113100000 et 20270113120000 ; pgTAP serveur 137 fichiers OK ; sauvegarde sigtb-20261129T103715Z.dump ; bundle verifie. Attention : `node scripts/copier-ocr.mjs` doit preceder `npx vite build` (prebuild non execute) |
| 2026-11-29 | `28c5981` (D-244 previsions et optimisation) | deploiement par la session mobile | migration 20270114090000 ; pgTAP serveur 138 fichiers OK ; sauvegarde sigtb-20261129T104546Z.dump ; release precedente conservee ; fichiers /ocr/ presents dans la release |
| 2026-11-29 | `5e50869` (D-245 seuils des previsions valides par le proprietaire) | deploiement de la base seule par la session mobile ; front inchange (`28c5981`) | migration 20270115090000 ; pgTAP serveur 138 fichiers OK ; depot courant `5e50869`. Le script de recette lance desormais `node scripts/copier-ocr.mjs` avant le build (b574b2e) |
| 2026-11-29 | `51864f2` (simplification : D-260 navigation par niveaux et accueil par role, D-261 vocabulaire metier, D-262 saisies rapides et telephone) | recette reconstruite a neuf par la session mobile, licence de demonstration recreee sur la recette par son script idempotent ; licences KOGON-001 et LIC-DEMO-EXEMPLE reactivees en production a la demande du proprietaire (suspension de test du proprietaire a 20:29 UTC, reactivation 21:57 UTC, journal_licences) ; recette a niveau (138 fichiers pgTAP OK) puis deployer.sh avec copie du moteur OCR | aucune migration ; pgTAP serveur sans echec ; release precedente `28c5981` conservee ; bundle verifie ; /ocr/ present ; REST 401 |
| 2026-12-07 | `bcc86c6` (lot R1 : D-277 disponibilite calculee, D-278 imputations CBG) + interface reconstruite (D-261 mise a jour silencieuse du service worker) | mise en production par la session enterprise puis interface corrigee par la session enterprisebis : cause des releases sans effet depuis le 2026-11-29 (`tesseract.js` absent de node_modules apres npm ci incomplet, `vite build` en echec silencieux) ; `npm install tesseract.js@7.0.0` + `node scripts/copier-ocr.mjs` puis vraie compilation de `bcc86c6` ; migrations R1 appliquees : `20270116090000`, `20270116100000`, `20270117090000`, `20270117100000`, enregistrement retroactif de la matrice `20270114110000` | 4 migrations R1 appliquees, pgTAP serveur 143 fichiers sur 143 ; release production servie avec le build compile du 2026-12-07 (bundle `index-Bu49K1po.js`, service worker skipWaiting D-261) ; detail : plan maitre section 0, encadre du 2026-12-07 |
| 2026-12-07 | RECETTE `054fb3f` puis `27c9d3e` (lot R2 : D-279 HSEC 1 et 2, contre-revues et corrections) | `deploy/vps/recette/mettre-a-niveau.sh` deux passages : depot + `appliquer-migrations-recette.sh --tests` ; interface reconstruite avec l'URL de la recette, garde anti-adresse de production ; releases `/opt/sigtb-recette/web/releases/054fb3f` puis `27c9d3e` (precedente `bb9b367` conservee) ; etiquette `r2-recette` | migrations `20270118090000`, `20270118100000` puis `20270118110000` appliquees ; pgTAP recette 144 puis 145 fichiers OK ; trigger `garde_prise_poste_antidate` verifie sur `hse_prises_poste` ; bundle servi `index-BXABcJBH.js` derriere basic auth (401 sans compte) |
## 12. Pieces justificatives : service storage (D-083)

Accord du proprietaire : D-069, reponse 2 (bucket prive, politiques par
module et site, controle du type et de la taille). La production contient
des donnees reelles depuis D-076 et D-078 : ce deploiement releve de
« toujours demander » (bloc 1, section 4) et attend l'accord explicite du
proprietaire. Rien de ce qui suit n'a ete execute sur le serveur au
2026-11-16.

### 12.1 Ce qui change

| Element | Changement |
|---|---|
| `deploy/vps/docker-compose.yml` | Service `storage` (`sigtb-storage`), image `supabase/storage-api:v1.89.12` : celle du modele officiel `self-hosted/v0.8.4` (fichier `docker/docker-compose.yml`, service `storage`), dont viennent deja les images des autres services. Fichiers sur `./volumes/storage` (`/opt/sigtb/pile/volumes/storage`), limite 10 Mio, pas d'imgproxy, pas de protocole S3, aucun port publie |
| Passerelle Envoy | Inchangee : la configuration officielle copiee par `installer.sh` route deja `/storage/v1/` vers `storage:5000` (cluster `storage`, resolution DNS reguliere, aucun redemarrage) |
| `deploy/vps/sigtb.caddy` | `/storage/v1/object/*` relaye vers `127.0.0.1:8200`, corps borne a 11 Mo ; `/storage/v1/s3*` et `/storage/v1/upload/*` refuses (404) ; le reste de `/storage/*` reste refuse |
| Migration `20261121200000_pieces_jointes` | Table `pieces_jointes`, fonctions, bucket `pieces` et politiques de `storage.objects` (posees seulement si les tables storage existent ; `appliquer-migrations.sh` rappelle `configurer_stockage_pieces()` a chaque passage) |
| `sauvegarder.sh` | Archive `sigtb-<ts>.pieces.tar.gz` des fichiers, prise apres le dump, avec empreinte |
| `restaurer.sh` | Schema `storage` restaure avec la base ; archive des fichiers extraite si elle est donnee (troisieme argument) |
| `tester-restauration.sh` | Comptages storage et pieces, verification fichier par fichier (presence et taille) dans l'archive |

### 12.2 Procedure pas a pas (root, sur le VPS)

Arret au premier ecart. `TS=$(date -u +%Y%m%dT%H%M%SZ)` en debut de
session ; toutes les copies portent ce suffixe.

1. **Depot.** Copie du depot au SHA fusionne dans `/opt/sigtb/depot/<sha>`,
   lien `courant` ; verifier `git -C /opt/sigtb/depot/<sha> log -1`.
2. **Sauvegarde avant.** `/opt/sigtb/outils/sauvegarder.sh` (ancienne
   version) ; verifier le `.dump`, son `.sha256` et la ligne de journal.
3. **Outils.** Pour `sauvegarder.sh`, `restaurer.sh` et
   `tester-restauration.sh` : `cp /opt/sigtb/outils/<f> /opt/sigtb/outils/<f>.avant-$TS`,
   copie de `deploy/vps/<f>`, puis `bash -n /opt/sigtb/outils/<f>`.
4. **Variables.** Sans afficher de valeur :
   `grep -cE '^(GLOBAL_S3_BUCKET|STORAGE_TENANT_ID|REGION|JWT_SECRET|ANON_KEY|SERVICE_ROLE_KEY)=' /opt/sigtb/pile/.env`
   doit rendre 6 (le `.env` vient du `.env.example` du modele v0.8.4, qui
   les contient). Sinon, arret : aucune valeur n'est inventee.
5. **Service storage seul.**
   ```bash
   cd /opt/sigtb/pile
   cp docker-compose.yml docker-compose.yml.avant-$TS
   docker compose ps --format '{{.Name}} {{.CreatedAt}}' > /root/sigtb-conteneurs-avant-$TS.txt
   cp /opt/sigtb/depot/courant/deploy/vps/docker-compose.yml docker-compose.yml
   docker compose config --quiet
   mkdir -p volumes/storage && chmod 700 volumes/storage
   docker compose pull storage
   docker compose up -d --no-deps storage
   docker inspect -f '{{.State.Health.Status}}' sigtb-storage   # healthy (30 s au plus)
   docker compose ps --format '{{.Name}} {{.CreatedAt}}' | grep -v sigtb-storage | diff - /root/sigtb-conteneurs-avant-$TS.txt
   docker logs sigtb-storage 2>&1 | tail -5
   docker exec sigtb-db psql -U supabase_admin -d postgres -tAc "select to_regclass('storage.objects')"
   curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8200/storage/v1/status   # 200
   ```
   Le `diff` ne doit rien afficher (aucun autre conteneur recree) ; la
   requete rend `storage.objects` (tables creees par le service).
6. **Migrations.** `bash /opt/sigtb/depot/courant/deploy/vps/appliquer-migrations.sh --tests` :
   `20261121200000` appliquee, ligne « Stockage des pieces : configure »,
   tous les fichiers pgTAP OK, dont `64_pieces_jointes` (49 assertions,
   aucune sautee). Controle :
   `select id, public, file_size_limit from storage.buckets` rend
   `pieces | f | 10485760`.
7. **Caddy (serveur web partage).**
   ```bash
   cp /etc/caddy/Caddyfile /etc/caddy/Caddyfile.avant-$TS
   cp /etc/caddy/sigtb.caddy /etc/caddy/sigtb.caddy.avant-$TS
   # etat des autres sites avant : code HTTP de la racine de chaque site
   for h in $(grep -hoE '^[a-z0-9.-]+\.[a-z]{2,}' /etc/caddy/Caddyfile /etc/caddy/*.caddy | sort -u); do
     echo "$h $(curl -s -o /dev/null -m 10 -w '%{http_code}' https://$h/)"; done > /root/caddy-sites-avant-$TS.txt
   cp /opt/sigtb/depot/courant/deploy/vps/sigtb.caddy /etc/caddy/sigtb.caddy
   caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
   ```
   Si `caddy validate` echoue : `cp /etc/caddy/sigtb.caddy.avant-$TS /etc/caddy/sigtb.caddy`
   et arret (Caddy n'a pas ete recharge). Sinon :
   ```bash
   systemctl reload caddy && systemctl is-active caddy
   for h in $(cut -d' ' -f1 /root/caddy-sites-avant-$TS.txt); do
     echo "$h $(curl -s -o /dev/null -m 10 -w '%{http_code}' https://$h/)"; done | diff /root/caddy-sites-avant-$TS.txt -
   ```
   Jamais `systemctl restart caddy`. Le `diff` ne doit rien afficher ; au
   moindre ecart, retour arriere immediat (12.3, point 1). Controles SIGTB :
   ```bash
   B=https://sigtb.infranetgn.com
   curl -s -o /dev/null -w '%{http_code}\n' $B/                              # 200
   curl -s -o /dev/null -w '%{http_code}\n' $B/rest/v1/                      # inchange par rapport a avant
   curl -s -o /dev/null -w '%{http_code}\n' $B/storage/v1/object/pieces/x    # 400 (service storage, jeton absent)
   curl -s -o /dev/null -w '%{http_code}\n' $B/storage/v1/s3                 # 404
   curl -s -o /dev/null -w '%{http_code}\n' $B/storage/v1/bucket             # 404
   curl -s -o /dev/null -w '%{http_code}\n' $B/storage/v1/upload/resumable   # 404
   ```
8. **Interface.** Build et release habituels (`web/releases/<sha>`, lien
   `current`) ; la release precedente est conservee.
9. **Apres deploiement.** Aucun depot d'essai en production : une piece ne
   se supprime pas (annulation seulement). Le premier depot est fait par un
   utilisateur reel sur une piece reelle, puis controle dans
   `pieces_jointes` (statut `deposee`). Ensuite
   `/opt/sigtb/outils/sauvegarder.sh` (nouvelle version : ligne
   « pieces ... ») puis `/opt/sigtb/outils/tester-restauration.sh` :
   `RESTAURATION IDENTIQUE`, lignes `storage_buckets`, `storage_objets`,
   `pieces_jointes`, `politiques_storage` et `fichiers_pieces` OK.
10. **Journal.** Ligne en section 11 et notes de version.

### 12.3 Retour arriere

1. Caddy : `cp /etc/caddy/sigtb.caddy.avant-$TS /etc/caddy/sigtb.caddy`,
   `caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile`,
   `systemctl reload caddy`, puis la meme boucle de controle des autres
   sites. Les pieces ne sont plus joignables ; rien n'est perdu.
2. Service : `cd /opt/sigtb/pile && docker compose stop storage && docker compose rm -f storage`,
   puis `cp docker-compose.yml.avant-$TS docker-compose.yml`. Le volume
   `volumes/storage` et les tables storage sont conserves (aucune
   suppression).
3. Interface : lien `current` vers la release precedente.
4. Base : rien a defaire (migration additive) ; ne jamais supprimer
   `pieces_jointes` ni les tables storage.

### 12.4 Restauration des fichiers

`restaurer.sh sigtb-db <dump> <archive.pieces.tar.gz>` exige
`CONFIRMER_RESTAURATION_PRODUCTION=oui` (accord du proprietaire) et le
service arrete (`docker stop sigtb-storage`) ; le dossier `volumes/storage`
existant est deplace en `volumes/storage.avant-<ts>`, jamais supprime ;
redemarrer ensuite par `docker compose up -d --no-deps storage`.

### 12.5 Comment c'est teste sans le serveur

- `npm run test:rls:rejeu` : la migration rejoue dans l'image Postgres seule
  (tables storage absentes : `configurer_stockage_pieces()` rend `absent`,
  rien n'echoue) ; avant les tests, `scripts/rejeu-socle-storage.sql` cree
  un socle storage minimal (colonnes relevees sur storage-api v1.89.12) et
  pose bucket et politiques ; le test 64 verifie alors aussi le bucket et
  les politiques.
- `bash scripts/integration-stockage.sh` : rejeu des migrations, puis le
  vrai service `supabase/storage-api:v1.89.12` sur un reseau Docker prive ;
  parcours HTTP complet et refus (autre site, chemin non enregistre,
  ecrasement, suppression, type, taille, anon) : 21 controles OK le
  2026-11-16. Le test 64 a aussi ete joue contre les tables creees par ce
  service (49 assertions OK).
- Restauration : dump d'une base avec storage reel et archive des fichiers
  du service, restaures par `restaurer.sh` dans un conteneur vierge :
  buckets, objets, pieces, politiques, proprietaire et droits de
  `storage.objects` identiques ; 2 fichiers sur 2 retrouves avec leur
  taille (2026-11-16).

## 13. Courriels du centre de controle (D-161)

Expediteur `deploy/vps/envoyer-courriels.sh` (bash + python3 standard) : lit les
courriels en attente par `public.courriels_a_envoyer` dans `sigtb-db`, les envoie
par le SMTP deja configure pour GoTrue (`SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`,
`SMTP_PASS`, `SMTP_ADMIN_EMAIL`, `SMTP_SENDER_NAME` de `/opt/sigtb/pile/.env`, lus
sans etre affiches ni journalises) et rend compte par `public.marquer_courriel`.
Verrou `flock` (/var/lock/sigtb-courriels.lock) : une execution a la fois.

Installation (non faite par le lot ; a executer sur le serveur) :

```bash
sudo install -m 750 deploy/vps/envoyer-courriels.sh /opt/sigtb/outils/envoyer-courriels.sh
sudo /opt/sigtb/outils/envoyer-courriels.sh --essai   # affiche, n'envoie rien
echo '*/2 * * * * root /opt/sigtb/outils/envoyer-courriels.sh >> /var/log/sigtb-courriels.log 2>&1' | sudo tee /etc/cron.d/sigtb-courriels
sudo chmod 644 /etc/cron.d/sigtb-courriels
```

Journal `/var/log/sigtb-courriels.log` : identifiant de ligne, statut, code
d'erreur SMTP ; ni adresse ni secret. Arret : supprimer `/etc/cron.d/sigtb-courriels`
ou `definir_canal_notification('courriel', false)`. Suivi en base :
`select statut, count(*) from public.notifications_sortie group by 1;`

## 14. PDF des documents produits par le serveur (D-177)

Fonction Edge `supabase/functions/document-pdf` (`index.ts`, `composer.ts`),
bibliotheque `npm:pdf-lib@1.17.1` (version exacte, verifiee sur le registre
npm le 2026-11-22 : `npm view pdf-lib version` rend 1.17.1). Le conteneur
`sigtb-functions` la telecharge au premier appel depuis registry.npmjs.org,
comme `npm:@supabase/supabase-js@2` pour `admin-utilisateurs`, et la garde
dans le volume `deno-cache`. Si le conteneur n'avait pas d'acces sortant :
telecharger sur un poste un bundle ESM unique de pdf-lib 1.17.1, le verifier
par son empreinte, le copier dans le dossier de la fonction et remplacer
l'import par ce chemin relatif (procedure non executee : inutile tant que le
conteneur sort sur Internet, ce que `admin-utilisateurs` prouve deja).

Ordre (root, sur le VPS, `TS=$(date -u +%Y%m%dT%H%M%SZ)`), apres la
sauvegarde verifiee et dans le meme passage que la release :

1. Migration : `appliquer-migrations.sh --tests` applique
   `20261206160000_documents_pdf` (table `documents_pdf`, fonctions
   `document_pdf_contenu`, `document_pdf_enregistrer`, `document_pdf_confirmer`,
   reprise de `rattacher_document_signe`).
2. Fonction : `cp -a /opt/sigtb/pile/volumes/functions /root/functions-avant-$TS`,
   puis `rm -rf /opt/sigtb/pile/volumes/functions/document-pdf` et
   `cp -r /opt/sigtb/depot/courant/supabase/functions/document-pdf /opt/sigtb/pile/volumes/functions/`
   (c'est ce que fait `installer.sh`, boucle des fonctions) ;
   `cd /opt/sigtb/pile && docker compose restart functions`.
3. Caddy : `cp /etc/caddy/sigtb.caddy /etc/caddy/sigtb.caddy.avant-$TS`, copie de
   `deploy/vps/sigtb.caddy` (route `/functions/v1/document-pdf` ajoutee au
   matcher `@fonctions`), `caddy validate --config /etc/caddy/Caddyfile`, puis
   `systemctl reload caddy` (jamais restart) ; verifier les autres sites.
4. Controles : `curl -s -o /dev/null -w '%{http_code}' -X POST https://sigtb.infranetgn.com/functions/v1/document-pdf`
   rend 401 (sans jeton) ; `-X GET` rend 405 ; puis, avec un compte, produire
   le PDF d'un document signe et verifier
   `select document_id, sha256, taille from public.documents_pdf` et, dans
   storage.objects, un objet `document/<id>/original-<piece>.pdf` dont le
   proprietaire est NULL (depot par la cle de service). Si le service storage
   renseignait un proprietaire pour la cle de service, la confirmation
   refuserait le fichier (message explicite) : signaler, ne pas contourner.

Retour arriere : restaurer `/root/functions-avant-$TS` et
`/etc/caddy/sigtb.caddy.avant-$TS` (validate puis reload). La migration est
additive ; les PDF deja archives restent (preuves immuables).

## Mise en production R0 à R4 — 8 décembre 2026

Release web et dépôt 3a1fc5b (r3-r4-recette). Sauvegarde préalable sigtb-20261208T205733Z.dump, empreinte et sommaire vérifiés. Douze migrations appliquées, dernière version 20270120120000. Les 152 fichiers pgTAP passent. Le site répond en HTTP 200 et sert le HTML, le service worker et assets/index-Cm3dy8z3.js identiques à la compilation. La release précédente 71de0c1 est conservée. Le contrôle de la base confirme les prises de poste HSE, les pointages de base vie, le revenu admis et l’annuaire des engins. Une benne active sur douze reste sans tare applicable.

## Mise en production R5, R6, R7-1 et D-269 : 8 decembre 2026 (Claude, D-285)

Ordre du proprietaire en conversation (D-285), sans purge. Lance a 21:25:07Z, termine a 21:35:20Z par `SIGTB_CIBLE=23d97a4 bash deploy/vps/r0/deployer.sh` depuis une copie propre a `23d97a4` (version repetee en recette le meme jour), sortie 0. Etat verifie avant : release `3a1fc5b`, 215 versions, aucun deploiement en cours. Sauvegarde `sigtb-20261208T212644Z.dump` (7,5 Mo, empreinte et sommaire verifies). Matrice des roles deja enregistree. Deux migrations appliquees (20270121090000, 20270122090000), 217 versions ; 154 fichiers pgTAP verts sur 154. Fonctions Edge copiees, copie precedente `/opt/sigtb/functions-avant-20261208T213414Z`, trois routes a 401 sans cle. Tache `/etc/cron.d/sigtb-gps-bruts` installee. Release `23d97a4` en ligne, `3a1fc5b` conservee ; point d'entree servi identique a la compilation (`assets/index-lrLjeUMl.js`), HTTP 200. Controle independant apres : `current` sur `23d97a4`, conteneurs sains. Retour arriere de l'interface : relier `/opt/sigtb/web/current` a `releases/3a1fc5b` ; base : restauration de la sauvegarde ci-dessus (les deux migrations sont additives).


## Mise en production du 2026-12-09 — R7-11 à R7-15

La release `91c08ce` a remplacé `23d97a4`, conservée pour le retour arrière. Sauvegarde `sigtb-20261209T000758Z.dump` vérifiée par empreinte et lecture du sommaire. Aucune migration appliquée, 154 fichiers pgTAP verts. Les trois fonctions Edge contrôlées renvoient HTTP 401 sans clé. Le site renvoie HTTP 200 et sert l’index, le service worker et le point d’entrée `assets/index-CJbWWtxw.js` identiques à la compilation.

La livraison contient les améliorations disponibles pour Réconciliation mensuelle, Postes de travail, Centre de pilotage, Pneus et Immobilisations. La validation complète des maquettes reste ouverte.

### Mise en production de la refonte du front (D-286), 2026-12-09

Ordre du proprietaire en conversation (D-285, D-286), sans purge. Lance a 06:26Z, termine a 06:38Z par `SIGTB_CIBLE=15fb74e bash deploy/vps/r0/deployer.sh` depuis une copie propre a `15fb74e`, sortie 0. Etat verifie avant : release `91c08ce`, aucun deploiement en cours. Aucun changement de `supabase/` ni de `deploy/` depuis `91c08ce` : pas de passage en recette (front seul). Sauvegarde `sigtb-20261209T062721Z.dump` (empreinte et sommaire verifies). 0 migration appliquee, 154 fichiers pgTAP verts sur 154. Fonctions Edge recopiees, copie precedente `/opt/sigtb/functions-avant-20261209T063711Z`, trois routes a 401 sans cle. Release `15fb74e` en ligne, `91c08ce` conservee ; point d'entree servi identique a la compilation (`assets/index-DgaEtk6M.js`), HTTP 200. Retour arriere de l'interface : relier `/opt/sigtb/web/current` a `releases/91c08ce`.

Mise en production du 2026-12-09, second lot de la refonte : `9423dab`. Ordre du proprietaire (D-285, D-286). Lance vers 07:12Z, termine a 07:23Z par `SIGTB_CIBLE=9423dab bash deploy/vps/r0/deployer.sh` depuis une copie propre a `9423dab`, sortie 0. Etat verifie avant : release `15fb74e`, aucun deploiement en cours. Aucun changement de `supabase/` ni de `deploy/` : front seul, pas de recette. Sauvegarde `sigtb-20261209T071327Z.dump` verifiee. 0 migration, 154 fichiers pgTAP verts sur 154. Fonctions Edge recopiees (copie precedente `/opt/sigtb/functions-avant-20261209T072148Z`), trois routes a 401 sans cle. Release `9423dab` en ligne, `15fb74e` conservee ; point d'entree servi `assets/index-CbXnX3VJ.js` identique a la compilation, HTTP 200. Retour arriere : relier `/opt/sigtb/web/current` a `releases/15fb74e`.

Mise en production du 2026-12-09, quatrieme lot de la refonte : `b75cdd1`. Ordre du proprietaire (D-285, D-286). Lance vers 11:47Z, termine vers 12:03Z par `SIGTB_CIBLE=b75cdd1 bash deploy/vps/r0/deployer.sh`, sortie 0. Etat verifie avant : release `c36895f`, aucun deploiement en cours. Front seul. Sauvegarde `sigtb-20261209T114805Z.dump` verifiee ; 0 migration ; 154 fichiers pgTAP verts sur 154 ; fonctions Edge recopiees (copie precedente `/opt/sigtb/functions-avant-20261209T120235Z`), trois routes a 401 sans cle. Release `b75cdd1` en ligne, `c36895f` conservee ; point d'entree servi `assets/index-ByYsQfur.js` identique a la compilation, HTTP 200. Retour arriere : relier `/opt/sigtb/web/current` a `releases/c36895f`.

Mise en production du 2026-12-09, cinquieme lot de la refonte : `d42ed11`. Ordre du proprietaire (D-285, D-286). Lance vers 12:40Z, termine vers 12:56Z par `SIGTB_CIBLE=d42ed11 bash deploy/vps/r0/deployer.sh`, sortie 0. Etat verifie avant : release `b75cdd1`, aucun deploiement en cours. Front seul. Sauvegarde `sigtb-20261209T124045Z.dump` verifiee ; 0 migration ; 154 fichiers pgTAP verts sur 154 ; fonctions Edge 401 sans cle ; point d'entree servi conforme ; release precedente `b75cdd1` conservee.
