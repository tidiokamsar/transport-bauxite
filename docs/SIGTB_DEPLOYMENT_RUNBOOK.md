# SIGTB : runbook de déploiement et d'exploitation

Livrable du CDC directeur (`docs/SIGTB_CAHIER_DES_CHARGES_DIRECTEUR.md`, sections 17 et 18 ; lot 19). Rédigé le 2026-11-22 (`date -u`) sur `origin/main` `2434ff5`, sans accès au serveur. Décision : D-166. Il rassemble la procédure réellement suivie, telle que consignée dans `docs/SIGTB_2.0_HEBERGEMENT_VPS.md` (sections 6, 9, 11 à 14) et `docs/guides/guide-deploiement-sauvegarde-restauration.md`, qui restent les références détaillées. Tout s'exécute en root sur le VPS.

## 1. Cadre

| Élément | Valeur | Source |
|---|---|---|
| Serveur | VPS partagé avec d'autres applications ; Caddy commun | D-016, HEBERGEMENT section 6 |
| Pile | `/opt/sigtb/pile` : `docker-compose.yml`, `.env` (600), `volumes/` ; conteneurs `sigtb-db` (`supabase/postgres:17.6.1.136`), `sigtb-auth`, `sigtb-rest`, `sigtb-functions`, `sigtb-storage`, `sigtb-envoy` ; un seul port `127.0.0.1:8200` | `deploy/vps/docker-compose.yml`, `installer.sh` |
| Dépôt | `/opt/sigtb/depot/<sha>`, lien `courant` | journal section 11 |
| Interface | `/opt/sigtb/web/releases/<sha>`, lien `current` | idem |
| Outils | `/opt/sigtb/outils/` (`sauvegarder.sh`, `creer-admin.sh`, `envoyer-courriels.sh`) | idem |
| Sauvegardes | `/opt/sigtb/sauvegardes/sigtb-<horodatage>.dump` (+ `.sha256`, `.pieces.tar.gz`) | `sauvegarder.sh` |
| Autorisation | Depuis la première saisie réelle, tout déploiement en production est soumis au propriétaire (CLAUDE.md, bloc 1 section 4 ; D-080 pour le rythme) | CLAUDE.md |

Interdits sur ce serveur : redémarrer Caddy (seulement `reload`) ou les piles des autres applications ; publier un port hors `127.0.0.1` ; afficher ou écrire un secret ; déployer `geofence-monitor`.

## 2. Coordination entre sessions

Plusieurs sessions de développement travaillent en parallèle sur le même dépôt et la même production.

1. **Un déploiement à la fois.** Une session annonce le SHA de `main` qu'elle déploie avant de commencer, et le SHA effectivement servi à la fin.
2. **Constater avant d'agir** : `readlink /opt/sigtb/depot/courant`, `readlink /opt/sigtb/web/current`, et `select max(version), count(*) from supabase_migrations.schema_migrations;` ; écart avec le plan = arrêt et consignation.
3. **Numérotation des migrations** : toute nouvelle migration prend un horodatage strictement supérieur au maximum déjà appliqué en production et à ceux des branches ouvertes connues. `appliquer-migrations.sh` applique tout fichier non enregistré, même plus ancien (précédent : `20261118120000` appliquée hors ordre, journal du 2026-11-18) ; un fichier antérieur au maximum rompt l'ordre de rejeu identique à la production (D-176).
4. **Plages réservées** de numéros de décision par session quand l'ordre en est donné (exemple : D-170 à D-189, D-170).
5. **Consigner** chaque déploiement dans le journal (HEBERGEMENT section 11) et les notes (`docs/SIGTB_RELEASE_NOTES.md`) ; un déploiement non consigné n'est pas « déployé » au sens de CLAUDE.md (section 5 du bloc 1).

## 3. Procédure de mise à jour

`TS=$(date -u +%Y%m%dT%H%M%SZ)` en début de passage.

| N° | Étape | Commande | Contrôle |
|---|---|---|---|
| 1 | Accord du propriétaire pour ce SHA | - | Réponse écrite |
| 2 | Déposer la version | `/opt/sigtb/depot/<sha>` puis `ln -sfn` du lien `courant` | `git -C ... rev-parse --short HEAD` = SHA annoncé |
| 3 | Sauvegarde vérifiée | `/opt/sigtb/outils/sauvegarder.sh` | Nom du dump noté ; empreinte écrite ; `pg_restore --list` passé (fait par le script) |
| 4 | Migrations et tests | `bash deploy/vps/appliquer-migrations.sh --tests` | « Migrations appliquees : n » ; chaque fichier pgTAP « OK » ; tout « ECHEC » arrête le passage avant la bascule web |
| 5 | Fonctions Edge (si `supabase/functions/<f>` a changé) | `cp -a /opt/sigtb/pile/volumes/functions /root/functions-avant-$TS` ; copie de `supabase/functions/<f>` dans `/opt/sigtb/pile/volumes/functions/` (ce que fait la boucle de `installer.sh` pour `iot-ingestion`, `admin-utilisateurs`, `document-pdf`) ; `cd /opt/sigtb/pile && docker compose restart functions` | Codes HTTP attendus (section 4) |
| 6 | Build de l'interface | `npm ci` puis `VITE_SUPABASE_URL=https://sigtb.infranetgn.com VITE_SUPABASE_ANON_KEY="$(grep '^ANON_KEY=' /opt/sigtb/pile/.env \| cut -d= -f2-)" npm run build` ; variable effacée après usage | Seule `ANON_KEY` entre dans le bundle |
| 7 | Release | `mkdir -p /opt/sigtb/web/releases/<sha>` ; `cp -r dist/. .../<sha>/` ; `cp -n "$(readlink /opt/sigtb/web/current)"/assets/* .../<sha>/assets/` ; `ln -sfn .../<sha> /opt/sigtb/web/current` | Release précédente conservée ; anciens modules toujours servis (PR #93) |
| 8 | Caddy (si `deploy/vps/sigtb.caddy` a changé) | Section 7 | Autres sites vérifiés |
| 9 | Tâches cron (si une nouvelle tâche est livrée) | Section 6 | Fichier dans `/etc/cron.d/`, première exécution lue au journal |
| 10 | Contrôles après déploiement | Section 4 | Tous verts |
| 11 | Test de restauration (si migration) | `bash deploy/vps/tester-restauration.sh` | « RESTAURATION IDENTIQUE » |
| 12 | Consigner | Journal HEBERGEMENT section 11, `docs/SIGTB_RELEASE_NOTES.md`, `docs/SIGTB_CHANGELOG.md` | SHA, dump, migrations, tests, release précédente |

## 4. Contrôles après déploiement

| Contrôle | Commande | Attendu |
|---|---|---|
| Page d'accueil | `curl -s -o /dev/null -w '%{http_code}' https://sigtb.infranetgn.com/` | 200 |
| API protégée | `curl ... https://sigtb.infranetgn.com/rest/v1/vehicles` sans clé | 401 |
| Bundle | Empreinte de `index.html` servi = construit ; JWT présents dans `assets/*.js` | Seul `role: anon` |
| Fonctions | `iot-ingestion` : 405 en GET, 401 sans en-têtes ; `admin-utilisateurs` : 401 sans jeton ; `document-pdf` : 401 en POST sans jeton, 405 en GET | Codes indiqués (journal du 2026-11-11 et du 2026-11-16 ; HEBERGEMENT section 14) |
| Conteneurs | `docker ps --filter name=sigtb-` | Tous `healthy` |
| Migrations | `select count(*), max(version) from supabase_migrations.schema_migrations;` | Égal au nombre de fichiers du dépôt déployé |
| Stockage | `select public.configurer_stockage_pieces()` (affiché par `appliquer-migrations.sh`) | Bucket `pieces` privé |

## 5. Retour arrière

- **Interface** : `ln -sfn /opt/sigtb/web/releases/<sha_precedent> /opt/sigtb/web/current` ; vérifier que `/` sert l'ancien bundle (`index.html` non mis en cache).
- **Fonction Edge** : restaurer `/root/functions-avant-$TS` dans `/opt/sigtb/pile/volumes/functions`, puis `docker compose restart functions`.
- **Caddy** : restaurer `/etc/caddy/sigtb.caddy.avant-$TS`, `caddy validate --config /etc/caddy/Caddyfile`, `systemctl reload caddy`.
- **Base** : aucune migration descendante. Les migrations sont additives ; si une ancienne interface est incompatible, le seul retour arrière est la restauration du dump pris à l'étape 3, avec perte des saisies postérieures (suppression de données : accord du propriétaire, D-069).

## 6. Plan de continuité et d'exploitation

### 6.1 Tâches planifiées

pg_cron est présent dans l'image mais **non activé** (son activation modifie la pile partagée ; `docs/SIGTB_GEOSPATIAL_SPEC.md` section 6). Les tâches passent par la crontab de l'hôte et `docker exec sigtb-db psql`.

| Fichier | Rythme | Commande documentée | Journal | Source |
|---|---|---|---|---|
| crontab root (sauvegarde) | `45 3 * * *` | `/opt/sigtb/outils/sauvegarder.sh` | `/var/log/sigtb-sauvegarde.log` | `sauvegarder.sh` l. 3, HEBERGEMENT section 6 |
| `/etc/cron.d/sigtb-gps` | quotidien | `select public.gps_purger_positions();` (D-151, 12 mois) | voir note | `docs/SIGTB_GEOSPATIAL_SPEC.md` section 6 |
| `/etc/cron.d/sigtb-evenements` | chaque minute | `select public.detecter_evenements_gps()` | voir note | `docs/SIGTB_EVENT_ENGINE_SPEC.md`, « Tâche du serveur » |
| `/etc/cron.d/sigtb-controle` | chaque minute | `select public.verifier_delais_controle()` (rappels, escalades) | voir note | `docs/SIGTB_CONTROL_CENTER_SPEC.md`, « Tâche du serveur » |
| `/etc/cron.d/sigtb-courriels` | `*/2 * * * *` | `/opt/sigtb/outils/envoyer-courriels.sh` | `/var/log/sigtb-courriels.log` | HEBERGEMENT section 13 |

**État constaté dans le dépôt** : les spécifications disent ces quatre dernières tâches « documentées, non installées » par leur lot. Leur installation sous ces noms est annoncée par la session de déploiement du 2026-11-22 mais n'est consignée dans aucun journal du dépôt ; les journaux proposés par les spécifications sont `/var/log/sigtb/detection-gps.log` et `/var/log/sigtb/centre-controle.log`, alors que la convention annoncée est `/var/log/sigtb-*`. À constater et consigner (point ouvert 3) : `ls -l /etc/cron.d/sigtb-*`, `cat` de chaque fichier, `ls -l /var/log/sigtb*`.

### 6.2 Sauvegarde et restauration

| Mesure | État | Preuve |
|---|---|---|
| Sauvegarde locale quotidienne | En place : dump `-Fc` complet (public, auth, storage), empreinte sha256, contrôle de lisibilité, archive des pièces, 14 jours | `sauvegarder.sh` ; dumps cités au journal |
| Copie hors du serveur | **Non configurée** : aucune cible fournie (« emplacement non défini au 2026-11-09 ») | `sauvegarder.sh` l. 9 et 10 ; CLAUDE.md, section 7 du bloc 1 |
| Restauration avec droits | `restaurer.sh` (D-073) ; extensions du dump créées avant `pg_restore` (PR #154, btree_gist et PostGIS) | `restaurer.sh` étape 0 |
| Restauration mesurée | 4 s le 2026-11-15, 3 s le 2026-11-16 (19 contrôles identiques), dans un conteneur jetable de la même image | Journal section 11, deux dernières lignes |
| Restauration sur instance vierge après PostGIS et les lots 2 à 14 | Non consignée | Point ouvert 4 |

### 6.3 Supervision

Pas d'outil de supervision externe. Contrôles manuels à chaque passage et en cas de doute :

- conteneurs : `docker ps --filter name=sigtb-` ;
- sauvegarde du jour : `tail -n 3 /var/log/sigtb-sauvegarde.log` et présence de `sigtb-<date>*.dump` ;
- tâches : dernière ligne de chaque journal `/var/log/sigtb*` ; une tâche muette depuis plus de deux périodes est une panne ;
- courriels : `select statut, count(*) from public.notifications_sortie group by 1;` ;
- file du centre de contrôle : sans la tâche `verifier_delais_controle`, l'écran relance la vérification à chaque ouverture (`actualiser_file_controle`), mais les rappels et escalades ne partent pas hors écran.

### 6.4 Procédure en cas d'incident

1. **Constater** sans modifier : SHA servi, conteneurs, derniers journaux, dernière sauvegarde.
2. **Protéger** : `sauvegarder.sh` immédiatement, même sur un état dégradé.
3. **Classer** : interface seule (retour arrière du lien `current`), fonction Edge (copie `functions-avant-*`), Caddy (copie `.avant-*`, autres sites vérifiés aussitôt), base (restauration : accord du propriétaire, perte des saisies postérieures au dump).
4. **Arrêter une tâche** : retirer son fichier de `/etc/cron.d/` ; pour les courriels, aussi `definir_canal_notification('courriel', false)`.
5. **Consigner** au journal : date `date -u`, constat, action, résultat, SHA avant et après.
6. **Informer** le propriétaire, et ne pas reprendre de déploiement avant consignation.

## 7. Caddy partagé (D-069, réponse 2)

1. `cp /etc/caddy/sigtb.caddy /etc/caddy/sigtb.caddy.avant-$TS` (copie avant modification) ;
2. copie de `deploy/vps/sigtb.caddy` dans `/etc/caddy/sigtb.caddy` (importé par `import /etc/caddy/sigtb.caddy` dans le Caddyfile) ;
3. `caddy validate --config /etc/caddy/Caddyfile` (syntaxe avant rechargement) ;
4. `systemctl reload caddy`, jamais `restart` ;
5. vérifier aussitôt les autres sites servis par ce Caddy (code HTTP de leur page d'accueil) ;
6. au moindre écart : restaurer la copie, `validate`, `reload`.

## 8. Fonction Edge `document-pdf` (D-177)

Procédure particulière : HEBERGEMENT section 14 (migration `20261206160000_documents_pdf`, copie de la fonction, route `/functions/v1/document-pdf` déjà présente dans `deploy/vps/sigtb.caddy`, contrôles 401 et 405, puis production d'un PDF signé et vérification d'un objet storage au propriétaire NULL). La bibliothèque `npm:pdf-lib@1.17.1` est téléchargée par le conteneur au premier appel. D-177 la dit « non déployée » à sa rédaction.

## 9. Points ouverts

1. Copie hors serveur des sauvegardes : cible à fournir par le propriétaire.
2. Dernière production consignée dans le dépôt : `858cc1d` au journal (2026-11-21) ; `dfc929b` cité comme production par `docs/SIGTB_GPS_ANDROID_SPEC.md`. Les déploiements postérieurs (lots 9 à 14, fiches, documents, PDF) ne sont pas consignés : SHA servi, migrations, tests et contrôles à reporter au journal par la session qui a déployé.
3. Tâches cron de la section 6.1 : contenu et journaux à constater et consigner.
4. Test de restauration après les lots 2 à 14 (PostGIS, btree_gist) : à exécuter et consigner avec sa durée.
5. Commande exacte de build non versionnée (forme standard ci-dessus) ; un script `deploy/vps/publier-interface.sh` éviterait les écarts (proposition, non faite : ce lot ne modifie pas de script).
