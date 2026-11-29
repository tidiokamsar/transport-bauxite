# Plan de réponse aux incidents de sécurité SIGTB

Version de travail : 2026-11-27. Public : propriétaire du service, administrateur système et responsable métier désigné. Ce guide décrit une procédure à préparer et à exercer; il ne prouve ni une surveillance active ni un accès effectif aux systèmes.

## 1. Principes de conduite

1. **Protéger les personnes et limiter l'impact.** Toute personne qui observe un incident le signale au propriétaire du service et à l'administrateur technique par le canal interne convenu. En cas de danger pour les personnes, appliquer d'abord la procédure d'urgence du site.
2. **Préserver les preuves.** Noter heures UTC, symptômes, comptes, appareils, versions et actions. Conserver les journaux et copies en lecture seule lorsque possible. Ne pas effacer, réinstaller, purger les files hors ligne ou restaurer la base avant d'avoir décidé quelles preuves conserver.
3. **Confiner avec le changement minimum.** Le responsable technique choisit une mesure réversible, note l'heure et le périmètre, puis vérifie les effets. Sur le VPS partagé, ne pas redémarrer Caddy ni une autre pile; suivre `guide-deploiement-sauvegarde-restauration.md`.
4. **Rétablir à partir d'une source vérifiée.** Une restauration de base ou de fichiers peut perdre des opérations récentes. Elle requiert l'autorisation du propriétaire, une sauvegarde vérifiée, un relevé de l'état courant et une validation métier avant remise en service.
5. **Communiquer de façon coordonnée.** Le propriétaire décide des notifications aux employés, clients, autorités, hébergeur ou assureur, selon les obligations applicables. Ne pas publier de détails techniques ni de données personnelles dans un canal public.

## 2. Rôles et journal de l'incident

| Rôle | Responsabilité |
|---|---|
| Propriétaire / directeur de l'incident | Déclenche la procédure, évalue l'impact métier, autorise les actions à risque et coordonne les communications. Un remplaçant doit être nommé hors de ce document. |
| Administrateur technique | Préserve les preuves, confine l'accès, vérifie VPS, conteneurs, base, DNS, dépôt et CI; consigne chaque commande et résultat. |
| Responsable métier concerné | Identifie les opérations affectées, rapproche les originaux et valide les corrections/reprises. |
| Référent RH / finance / contrats | Confirme le périmètre des données sensibles et les validations attendues pour son domaine. |

Le propriétaire doit compléter avant adoption : noms et coordonnées de garde, canal hors bande, fournisseur VPS, registrar/DNS, responsables de notification, emplacement séparé des preuves, et autorité de reprise. Ne pas mettre de mot de passe, clé API ou secret de récupération dans ce document.

Ouvrir une fiche d'incident avec : identifiant, déclarant, première observation UTC, détection, systèmes/versions, comptes/appareils concernés, classification provisoire, chronologie, preuves et empreintes, actions et approbateur, impact estimé, décisions de communication, critères de reprise, validations métier, cause racine et actions préventives. Garder un journal append-only séparé des systèmes suspects, avec accès restreint; tant que ce stockage n'existe pas, exporter les éléments disponibles vers un support approuvé, chiffré et distinct.

## 3. Niveaux et critères d'escalade

| Niveau | Exemples | Réponse initiale |
|---|---|---|
| P1 critique | Compromission probable du serveur ou d'un secret `service_role`/JWT; accès à la paie ou extraction de données; corruption de la base; code malveillant en production; rançongiciel. | Alerter immédiatement le propriétaire et l'administrateur; isoler le système ou révoquer l'accès compromis selon le scénario; préserver les preuves; suspendre les opérations sensibles si leur intégrité n'est plus démontrable. |
| P2 élevé | Compte privilégié compromis; modifications de droits inexpliquées; appareil IoT ou clé d'appareil compromis; document approuvé falsifié; disponibilité dégradée touchant les opérations. | Alerter sans délai; désactiver/suspendre le compte ou appareil concerné; borner les données et opérations affectées; maintenir les autres services si les frontières sont vérifiées. |
| P3 limité | Tentatives échouées sans signe d'accès; poste utilisateur suspect sans privilège; anomalie isolée contenue. | Enregistrer et examiner; surveiller les répétitions; reclasser dès qu'une preuve augmente la portée. |

Ces délais sont des objectifs de triage, pas des engagements de service mesurés. Une suspicion crédible d'accès à des données sensibles est P1 jusqu'à preuve contraire.

## 4. Procédure commune

1. **Déclarer et horodater** : recueillir le signal initial, ne pas partager de secrets et attribuer un responsable.
2. **Qualifier** : déterminer si l'incident touche identité, application, API, données, fichiers, hôte, dépôt/CI ou fournisseur; noter ce qui est confirmé et ce qui reste hypothèse.
3. **Préserver** : copier les journaux pertinents, journaux d'authentification, événements métier, état des versions et empreintes. Capturer les horloges et écarts de synchronisation. Ne pas redémarrer le système suspect avant d'avoir évalué la perte de preuves volatiles.
4. **Contenir** : révoquer ou désactiver uniquement les identités/clés compromises; isoler le composant s'il continue l'exfiltration ou la corruption. Pour une clé d'environnement, utiliser une procédure de rotation documentée et vérifier la propagation avant réactivation.
5. **Éradiquer et rétablir** : déployer une version connue et revue, corriger la cause, restaurer uniquement si nécessaire. Vérifier la sauvegarde et les empreintes; respecter le guide de restauration et l'autorisation propriétaire.
6. **Vérifier avant reprise** : santé des services, routes et droits; essais de connexion/refus; comparaison des journaux et données; validation du responsable métier; surveillance renforcée et fenêtre de suivi consignées.
7. **Clore et apprendre** : établir portée, cause racine, données/opérations affectées, notifications, actions, propriétaire et échéance; ajouter tests et contrôles de non-régression.

## 5. Fiches par scénario

### Compte utilisateur compromis

- **Confinement** : administrateur désactive le compte depuis le contrôle d'accès; révoque les sessions/tokens selon les capacités du fournisseur Auth; bloque temporairement la MFA perdue si nécessaire. Ne pas supprimer le compte ou ses opérations.
- **Vérifications** : connexions, changements de rôle/droits, exports, validations, opérations hors ligne synchronisées; comparer à l'activité et aux sites habituels.
- **Reprise** : vérifier l'identité par un canal distinct, renouveler les facteurs d'authentification, réactiver avec droits minimaux et MFA; les opérations contestées sont corrigées par une nouvelle écriture motivée, pas effacées.

### Serveur ou secret serveur compromis

- **Confinement** : propriétaire et administrateur évaluent l'isolation réseau ou l'arrêt des seuls services SIGTB concernés, sans affecter les autres applications du VPS. Préserver journaux système et conteneurs. Révoquer/rotater les secrets compromis depuis un canal sûr; si le JWT est compromis, planifier la rotation coordonnée de toutes les clés et sessions.
- **Vérifications** : accès SSH, comptes sudo, tâches planifiées, images et empreintes de conteneurs, fichiers déployés, journaux Caddy/Docker, pare-feu et sorties réseau; comparer au commit et à la release approuvés.
- **Reprise** : reconstruire depuis un hôte/image approuvés, rétablir les secrets sans les afficher, restaurer la base uniquement si intégrité compromise, vérifier les routes 404/401 et la version servie. Si l'intégrité du VPS n'est pas démontrable, ne pas le considérer assaini par un simple redémarrage.

### Fuite ou extraction de données

- **Confinement** : désactiver le compte ou la clé impliquée; limiter temporairement l'export ou la route concernée si possible sans couper les autres domaines.
- **Vérifications** : tables/sites/champs, périodes, comptes, journaux de lecture disponibles, documents Storage, sauvegardes, copies locales et destinataires connus. Les journaux applicatifs ne garantissent pas actuellement une preuve exhaustive de chaque lecture.
- **Reprise** : conserver une estimation documentée, demander l'avis du propriétaire et du conseil compétent sur notifications applicables, communiquer par canal approuvé et surveiller les accès résiduels.

### Faux domaine, fausse application ou usurpation SIGTB

- **Confinement** : préserver URL, certificat, horodatage et captures sans télécharger ni exécuter le logiciel; avertir les utilisateurs par le canal interne officiel; signaler au registrar/hébergeur/plateforme via leurs procédures.
- **Vérifications** : noms de domaine proches, magasins d'applications, signatures et empreintes des APK officielles, comptes ayant installé ou fourni des identifiants.
- **Reprise** : révoquer les identifiants exposés, publier l'empreinte attendue par canal vérifié, remplacer les artefacts officiels si nécessaire. La surveillance de domaines et la signature/vérification des APK ne sont pas encore attestées par l'audit.

### Document falsifié ou altération métier

- **Confinement** : suspendre l'utilisation/validation du document ou de l'opération contestée; préserver l'original reçu, sa pièce jointe et ses empreintes avant toute correction.
- **Vérifications** : identité émetteur/validateur, numéro, versions, horodatages serveur, journal append-only, signature et chaîne de transmission; distinguer image de signature/cachet et signature électronique fiable.
- **Reprise** : responsable métier établit l'état faisant foi, crée une correction motivée ou marque annulé/remplacé sans écraser l'original; informer les destinataires connus. La vérification publique QR et la signature juridiquement qualifiée ne sont pas démontrées comme disponibles.

### Rançongiciel, destruction ou corruption de données

- **Confinement** : isoler le poste/hôte affecté du réseau lorsque cela n'interrompt pas la collecte de preuves; ne pas brancher de supports de sauvegarde accessibles au système compromis. Ne pas restaurer avant inventaire des systèmes infectés.
- **Vérifications** : périmètre des volumes, conteneurs, dépôts et copies; vérifier hors de l'hôte compromis les empreintes SHA-256, la lisibilité du dump et l'archive des pièces.
- **Reprise** : suivre la procédure de restauration testée dans `guide-deploiement-sauvegarde-restauration.md`; préserver l'état courant avant restauration, obtenir l'autorisation propriétaire, comparer les droits et comptages, vérifier les opérations postérieures et faire valider par les responsables métier. Les sauvegardes sont locales au VPS dans l'état documenté : leur isolation hors hôte/immutabilité n'est pas prouvée.

### Modification frauduleuse de base ou calcul

- **Confinement** : limiter les écritures du rôle ou service impliqué; suspendre la clôture, facturation ou paie affectée tant que le calcul fiable n'est pas établi.
- **Vérifications** : journaux de corrections, fonctions/migrations et version, tarifs et paramètres en vigueur, données source et rapport de sauvegarde; comparer sur copie isolée avec un recalcul indépendant.
- **Reprise** : corriger par écriture append-only autorisée, réconcilier les documents déjà émis et obtenir le visa d'une seconde personne; exiger une revue technique indépendante de la correction du calcul.

### Clé cryptographique ou clé d'appareil IoT compromise

- **Confinement** : suspendre/révoquer l'appareil avec la procédure serveur, identifier son `device_id` et conserver les événements. Pour JWT/clé serveur, appliquer le scénario serveur plutôt que révoquer une seule clé d'appareil.
- **Vérifications** : derniers événements, appareil/source, horodatages, doublons/rejeu, état expiration/révocation et historique de rotation; ne jamais inscrire la valeur secrète dans la fiche incident.
- **Reprise** : émettre une nouvelle clé par canal d'enrôlement approuvé, confirmer qu'elle n'est présentée qu'une fois et que l'ancienne est refusée. Les migrations/tests de rotation existent dans le dépôt; leur rejeu et l'état des boîtiers réels restent à établir.

### Déploiement malveillant ou version non autorisée

- **Confinement** : arrêter la promotion suivante; capturer le commit, l'artefact servi, les traces CI et l'approbation. Revenir à la dernière release vérifiée uniquement avec accord du propriétaire et après évaluation des migrations déjà appliquées.
- **Vérifications** : comparer commit, revue, empreinte du bundle, migrations, images, actions CI et contrôles de l'URL servie. Ne pas supposer qu'un rollback du front annule une migration.
- **Reprise** : restaurer la release connue selon le journal de déploiement; migrations correctives et restauration DB suivent leurs procédures dédiées. Ajouter une protection de branche, revue obligatoire et signature d'artefact si disponibles; leur état GitHub n'est pas prouvé par cet audit.

## 6. Critères de reprise du service

La reprise exige une décision documentée du propriétaire et, selon le domaine, du responsable métier. Vérifier au minimum :

- identité/secret compromis révoqué ou renouvelé, autres comptes sûrs;
- release, image, migrations et configuration identifiées par empreinte/version;
- routes nécessaires disponibles, routes non publiques refusées, permissions vérifiées;
- base et documents restaurés ou réconciliés, sans perte silencieuse;
- connexion, droits refusés/accordés, principales opérations métiers et synchronisation hors ligne validés;
- surveillance renforcée, responsable et durée de suivi définis;
- notifications et obligations externes évaluées par le propriétaire.

## 7. Exercices et limites connues

Avant mise en production de ce plan, désigner les titulaires/remplaçants et canaux d'astreinte. Exercer sur un environnement isolé : (1) révocation d'un compte et vérification du refus; (2) révocation/rotation d'un appareil IoT; (3) détection d'une altération de document; (4) restauration de base et pièces; (5) déploiement d'une release antérieure avec migration déjà appliquée. Pour chaque exercice, noter date, participants, scénario, preuves, durée, écarts et responsable d'action.

État au relevé : procédures documentées dans le dépôt uniquement. Aucun SOC/SIEM, journal externe immuable, surveillance de domaines, preuve active de MFA administrateur, coffre de secrets, copie de sauvegarde isolée, test d'intrusion ou exercice de ce plan n'est attesté par ce document. Ces éléments restent des actions à réaliser et vérifier.
