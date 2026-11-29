# Architecture cible de sécurité SIGTB

**Statut : proposition pour décision** — version 1, 2026-11-27  
**Périmètre :** application web et Android, Supabase auto-hébergé, ingestion IoT, documents et exploitation.  
Cette cible ne prouve ni approbation, ni activation, ni déploiement.

## 1. Synthèse et décision proposée

Conserver le socle actuel à court terme et le faire évoluer vers une infrastructure dédiée à SIGTB : frontal public limité aux routes nécessaires, services applicatifs isolés, accès DB privé, secrets gérés séparément, journaux de sécurité et sauvegardes exportés vers un périmètre indépendant. Cette option réduit le rayon d'impact de la pile Supabase actuellement hébergée sur un VPS partagé sans imposer immédiatement une migration de plateforme.

La décision est **à soumettre** à Kogon Mining SARL et à l'exploitant. Capacités de l'hébergeur, résidence des données, coûts, objectifs de reprise et état réel du serveur restent à confirmer. Ne pas modifier les règles actives sans mesure de référence et fenêtre de changement approuvée.

## 2. Constats, hypothèses et recommandations

### Faits observés dans le dépôt

- `deploy/vps/docker-compose.yml` définit une pile SIGTB avec DB, Auth, REST, Envoy, Edge Functions et Storage. Le seul port publié par cette pile est lié à `127.0.0.1`; le commentaire signale une autre pile Supabase sur le serveur.
- `deploy/vps/sigtb.caddy` décrit le frontal HTTPS, une liste restreinte de routes API, des limites de taille et des routes refusées.
- `deploy/vps/installer.sh` copie sur le serveur le modèle Envoy du tag Supabase `self-hosted/v0.8.4`. Cette configuration générée n'est pas versionnée avec le dépôt applicatif.
- L'application s'appuie sur JWT, RLS, fonctions SQL et Edge Functions; certaines fonctions détiennent un secret de service. Voir [l'audit sécurité](AUDIT_SECURITE_2026-11.md) et le [modèle de menaces](MODELE_MENACES_SIGTB.md).
- Le dépôt ne prouve pas la configuration active de Caddy/Envoy, les règles réseau, la destination des journaux, la séparation des sauvegardes ni une restauration récente.

### Hypothèses à valider

- Le Caddy du VPS termine TLS et transmet les requêtes vers Envoy sur loopback, selon les fichiers versionnés.
- SIGTB peut évoluer sans interrompre l'autre pile auto-hébergée ni les applications qui partagent l'hôte.
- Les exigences de résidence, conservation, objectifs RPO/RTO et contraintes contractuelles seront confirmés avant le choix de site ou fournisseur.

### Recommandations

- Séparer la pile SIGTB des autres applications au niveau des hôtes, comptes d'administration, sauvegardes et journaux.
- Exposer seulement le frontal public; DB, Auth, REST, Edge Runtime, Storage et administration restent privés sauf route justifiée.
- Garder les décisions d'accès dans les fonctions serveur et RLS; le navigateur et les appareils ne sont pas des frontières de sécurité.
- Appliquer des contrôles anti-abus IoT avant tout appel d'authentification en base, après validation de l'adresse source fiable.
- Relier chaque livraison au commit, au SBOM, aux contrôles CI et à l'empreinte/signature de release.

## 3. Vue de contexte et frontières de confiance

```mermaid
flowchart LR
  U[Utilisateurs web] -->|HTTPS / JWT| Caddy
  A[Application Android] -->|HTTPS / JWT| Caddy
  D[Boitiers IoT] -->|HTTPS / cle appareil| Caddy
  Caddy -->|Routes autorisees| Envoy
  Envoy --> Auth[Auth]
  Envoy --> Rest[REST]
  Envoy --> Edge[Edge Functions]
  Envoy --> Storage[Storage prive]
  Rest --> DB[(PostgreSQL + RLS)]
  Auth --> DB
  Edge --> DB
  Edge --> Storage
  CI[Git + CI] -->|Artefact controle| Release[Deploiement]
  Release --> Caddy
  Release --> Envoy
  DB -->|Sauvegarde chiffree| Backup[Stockage independant]
  Caddy -->|Evenements minimises| Logs[Journal separe]
  Envoy -->|Evenements minimises| Logs
  Edge -->|Audit securite| Logs
```

**Frontière Internet :** tout client, y compris l'APK officielle, peut être compromis ou reproduit. Le contrôle d'accès ne repose pas sur le code client.

**Frontière passerelle :** Caddy applique TLS, l'allowlist de routes et les limites de taille; les protections de fréquence restent à concevoir après inspection active. Envoy ne doit faire confiance qu'au proxy explicitement configuré. Ne pas déduire l'adresse source d'un en-tête contrôlé par le client.

**Frontière données :** JWT et RLS limitent les accès utilisateurs. Une fonction n'utilise le secret de service qu'après validation et autorisation nécessaires. Les fichiers restent privés et ne sont délivrés qu'après vérification.

**Frontière d'exploitation :** comptes d'administration, sauvegardes, journaux et artefacts doivent survivre à la compromission du compte ou de l'hôte applicatif. Une copie sur le même disque ou sous le même compte ne suffit pas.

## 4. Options d'hébergement comparées

| Critère | A. VPS partagé, durci | B. Infrastructure dédiée SIGTB | C. Projet Supabase managé dédié |
|---|---|---|---|
| Sécurité / rayon d'impact | Cloisonnement logique; dépend d'autres piles et administration commune. | Services, sauvegardes et comptes séparables; dépend du durcissement et astreinte interne. | Moins de gestion de plateforme; IAM, RLS, clés et projet restent sous responsabilité SIGTB. |
| Souveraineté | Contrôle apparent élevé; lieu et fournisseur à vérifier. | Site et copies maîtrisables selon les capacités disponibles. | Dépend des régions, contrats, sous-traitants et garanties. |
| Disponibilité / reprise | Panne ou incident partagé; PRA indépendant non démontré. | Redondance possible avec coût opérationnel explicite. | Gestion de plateforme réduite; objectifs dépendent du contrat et de la configuration. |
| Coût | Faible coût marginal, risque concentré. | Hôte dédié, copies et supervision supplémentaires. | Abonnement et consommation variables à modéliser. |
| Compétences | Compétence existante; cohabitation à contrôler. | Forte responsabilité interne pour correctifs, supervision et restauration. | Moins d'administration système; gouvernance fournisseur reste requise. |
| Réversibilité | Élevée à court terme, isolation limitée. | Élevée si composants, données et exports restent portables. | Moyenne; services spécifiques et sortie de données peuvent coûter. |

**Recommandation : B, par étapes.** Cette option garde la pile sous contrôle de l'exploitant tout en permettant une séparation matérielle et administrative. Elle n'est pas approuvée. A n'est qu'une étape transitoire si séparation minimale, sauvegardes et configuration active sont démontrées. C reste à évaluer si l'exploitation interne ne peut assurer le service, après revue des contrats, de la résidence et des coûts.

## 5. Architecture cible par domaine

### Identité et autorisations

- Authentifier les utilisateurs avec le fournisseur existant; imposer MFA/AAL2 aux comptes privilégiés et aux opérations sensibles quand le parcours le permet.
- Garder les autorisations métier dans les fonctions serveur et RLS; refuser par défaut les appels sans périmètre entreprise/site/module explicite.
- Journaliser les changements de droits et tester les appels API directs, pas seulement l'affichage des menus.
- Séparer les comptes nominatifs d'administration, d'exploitation et les automatisations; prévoir révocation et rotation.

### Ingestion IoT

- Une identité par appareil, secret aléatoire vérifiable côté serveur, expiration, rotation, révocation et association au périmètre attendu.
- Valider taille, schéma, horodatage, identifiant et idempotence avant écriture.
- Limiter fréquence et volume par IP au frontal, puis par appareil avant RPC DB et insertion; ne jamais journaliser la clé.
- N'accepter les en-têtes proxy que depuis le proxy connu. Mesurer les IP réellement reçues et tester les faux secrets, appareil valide et limites légitimes.
- Fixer les seuils après mesure; cette proposition n'invente aucun quota. Décider le comportement si le stockage de quota tombe en panne.

### Données, documents et audit

- Appliquer RLS à toute donnée métier accessible via API; confiner le secret de service aux fonctions nécessaires.
- Pour les documents : contenu figé et empreinte, numéro traçable, versions et annulations explicites, vérification QR sans divulgation de données privées.
- Conserver l'acteur, la date, l'objet, le motif et la référence de correction. Copier les événements de sécurité vers un journal séparé à accès restreint.
- Exclure jetons, clés, paie et contenu documentaire des journaux techniques.

### Mobile et mode hors ligne

- Signer les APK de release et publier l'empreinte par canal officiel; vérifier l'absence de clés serveur.
- Stocker les secrets appareil dans Android Keystore; définir verrouillage, révocation et perte d'appareil.
- Chiffrer les données hors ligne sensibles selon le modèle d'appareil; régler l'attribution des files anonymes avant synchronisation.
- Évaluer l'APK distribuée selon MASVS/MASTG; un document d'architecture n'est pas une preuve sur l'APK.

### Livraison et exploitation

- CI à permissions minimales : tests, détection de secrets, contrôle des dépendances et SBOM attaché au commit.
- Protéger la branche et les environnements; exiger revue et provenance/signature vérifiable avant release.
- Déployer des versions immuables liées au commit et prévoir le retour à une version connue.
- Chiffrer les sauvegardes, séparer le compte/emplacement et l'accès de restauration de l'hôte primaire.
- Définir alertes et responsables pour disponibilité, saturation, refus d'accès, erreurs Auth, volume IoT, exports sensibles et ancienneté des sauvegardes.

## 6. Trajectoire et critères de sortie

| Incrément | Résultat et preuve minimale | État observé |
|---|---|---|
| 0. Baseline | Inventaire par actif, flux, propriétaire, données et environnement; revue métier/exploitant. | Partiel, local : audit et menaces initiaux; production et propriétaires à confirmer. |
| 1. Réduire les abus | Test de rafale IoT : 429 avant RPC, appareil valide sous budget; tests négatifs d'accès/paie. | Partiel, local : corps IoT borné et CORS retiré; quota actif et rejeu paie non démontrés. |
| 2. Prouver la chaîne | Run CI vert, SBOM conservé, provenance/signature et branche protégée vérifiées. | Partiel, local : pipeline/SBOM local; CI distante non exécutée dans cette preuve. |
| 3. Protéger la reprise | Événement reçu hors hôte, restauration isolée chronométrée, RPO/RTO approuvés. | Non démontré en exploitation; procédures locales présentes. |
| 4. Séparer l'infrastructure | Pile SIGTB dédiée avec plan de retour si l'option B est approuvée. | Proposé; aucune migration ou modification serveur effectuée. |
| 5. Assurance indépendante | Évaluation ASVS/MASVS et test d'intrusion autorisé; corrections rejouées. | À planifier; aucune certification ni pénétration revendiquée. |

### Portes d'état

- **Local** : changement présent dans le checkout et contrôle local exécuté avec résultat conservé.
- **Intégré** : changement fusionné et CI de la branche cible réussie.
- **Déployé** : commit retrouvé sur l'environnement, configuration active contrôlée et test observé.

Une procédure ou configuration Git ne prouve pas l'intégration ou l'activation.

## 7. Risques résiduels et décisions ouvertes

| Sujet | Risque résiduel | Décision ou preuve requise |
|---|---|---|
| Passerelle IoT | Appels répétés peuvent solliciter l'authentification DB ou remplir la télémétrie; IP client ambiguë derrière proxy. | Lire Caddy/Envoy actifs, valider les sauts XFF, mesurer le trafic et tester les quotas. |
| VPS partagé | Incident ou erreur d'exploitation peut affecter plusieurs piles. | Inventaire hôte, comptes, segmentation, règles actives et plan de séparation/retour par l'exploitant. |
| Journaux et sauvegardes | Un administrateur peut modifier données et copies accessibles. | Approuver destination indépendante, résidence, chiffrement, rétention et accès de secours. |
| Mobile hors ligne | Données sensibles sur appareil perdu ou partagé; effacement distant non prouvé. | Décider catégories hors ligne, modèle d'appareil et preuve MASVS/MASTG. |
| Conformité | Résidence, rétention et signature juridique à valider. | Revue juridique et métier avant choix fournisseur ou affirmation de conformité. |
| Coût / disponibilité | Budget, RPO/RTO et couverture d'astreinte inconnus. | Arbitrage Kogon/exploitant avant option B ou C. |

## 8. Références techniques

- Envoy documente le filtre local de limite de débit et sa réponse 429 : [documentation Envoy v1.39.6](https://www.envoyproxy.io/docs/envoy/v1.39.6/configuration/http/http_filters/local_rate_limit_filter).
- La confiance dans X-Forwarded-For dépend du nombre de proxies approuvés et de `use_remote_address` : [gestion des en-têtes client Envoy v1.39.6](https://www.envoyproxy.io/docs/envoy/v1.39.6/configuration/http/http_conn_man/headers).
- L'installateur copie le modèle Envoy Supabase épinglé par tag; l'état réellement utilisé sur le VPS doit être collecté avant modification.

## Verdict

**VALIDÉ SOUS RÉSERVES** comme proposition locale. B est une cible proportionnée et progressive, mais reste à arbitrer. État actif de la passerelle, besoins métier, résidence, budget et objectifs de reprise sont des conditions préalables à toute migration ou changement de production.

**Action suivante :** faire valider la cible, RPO/RTO et politique de débit IoT, puis recueillir en lecture seule la configuration active Caddy/Envoy avant de modifier les contrôles.

