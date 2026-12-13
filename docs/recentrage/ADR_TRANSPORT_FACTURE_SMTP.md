# Transport SMTP des factures archivées

Décision locale du 13 décembre 2026. Le traitement serveur utilise la file SQL et reste désactivé par défaut.

## Options

- Le navigateur exposerait les identifiants du relais et ne pourrait garantir la provenance du PDF.
- Le script envoyer-courriels.sh possède une file de notifications. Son verrou temporaire ne résout pas la perte de réponse après remise du document.
- Retenir un module Python standard indépendant, appelé depuis un traitement serveur dédié. Cette isolation préserve les notifications existantes et permet de tester les réponses SMTP sans relais extérieur. Elle exige une orchestration persistante distincte.

## Conditions avant activation

1. Contrôler côté serveur le droit de transmission, le périmètre, le statut de la facture et le destinataire client approuvé. Charger les octets depuis une archive privée et l’empreinte depuis une référence de confiance. Le préfixe PDF et le hachage ne valident ni le contenu ni la provenance. Limiter la taille avant lecture.
2. Réserver atomiquement une transmission par clé métier unique, figer la version, l’empreinte, l’expéditeur et le destinataire. Enregistrer durablement chaque tentative avant l’appel. Conserver le même UUID et domaine pour les reprises. Le Message-ID facilite le rapprochement sans garantir la déduplication.
3. Fournir à send une fonction sans argument appelant smtp_connection avec SMTP_HOST, SMTP_PORT entier, SMTP_USER et SMTP_PASS côté serveur. Utiliser SMTP_ADMIN_EMAIL comme expéditeur. TLS implicite sur 465, STARTTLS obligatoire ailleurs, certificat vérifié et authentification obligatoire. Adresses ASCII simples avec domaine à plusieurs labels. Ne journaliser ni identifiants, ni contenu, ni réponse brute.
4. Persister le reçu sur la tentative réservée. Seul 250 après DATA signifie acceptation par le relais. La livraison au client et la lecture restent inconnues. Un échec avec retry_safe vrai permet une reprise bornée et différée après vérification de la cause. Suspendre toute autre reprise, notamment après interruption du processus ou perte du reçu. Vérifier manuellement les traces du relais avant toute nouvelle soumission ambiguë. L’expiration d’un verrou ne vaut jamais autorisation de renvoyer.

## Vérification

Exécuter python -B -m unittest discover -s deploy/vps. Les tests utilisent un serveur local et des doublures. Avant déploiement, vérifier sur une infrastructure de recette autorisée les droits intersites, la concurrence, la reprise après interruption et la négociation TLS réelle. Aucun ordonnanceur, schéma SQL ni secret n’est installé par ce module.

## Exécution ponctuelle

FACTURE_SMTP_RECIPIENTS est obligatoire. Fournir un objet JSON non vide associant chaque UUID canonique de facture à une adresse unique, par exemple `{"70000000-0000-4000-8000-000000000001":"client@example.invalid"}`. Un responsable indépendant doit vérifier le rattachement et l’adresse auprès du client par un canal établi, documenter l’accord, puis retirer les autorisations périmées. Ne jamais produire cette liste à partir de la saisie de la file. Une liste globale permettrait de confondre deux clients. Une liste par contrat étendrait l’accord aux factures futures. Le contrôle par facture limite chaque accord au prix d’une gestion manuelle adaptée aux petits volumes.

Le processus lit cette liste au démarrage. Il ignore les tentatives déjà réservées, puis compare exactement l’adresse approuvée et celle de la file avant tout accès au PDF. Un désaccord est enregistré en échec pour libérer la file. Une nouvelle mise en file manuelle reste possible après vérification. Le worker ne vérifie pas lui-même la propriété de la boîte.

Après validation en recette, exécuter python3 deploy/vps/facture_worker.py dans un compte serveur dédié. Le processus exige FACTURE_SMTP_ENABLED=1, SUPABASE_URL (origine HTTPS de confiance), SUPABASE_SERVICE_ROLE_KEY (JWT privilégié) et les variables SMTP indiquées ci-dessus. Injecter les secrets dans un environnement protégé. Retirer le drapeau pour désactiver les prochaines exécutions. Aucun cron installé.

Chaque passage sélectionne au plus dix lignes email queued de transmissions_facture, réserve chaque identifiant avec reserver_transmission_facture, charge uniquement le chemin canonique document/<uuid>/original-<uuid>.pdf du bucket pieces (10 Mio maximum), puis transmet le jeton au RPC constater_transmission_facture. Le contrat SQL exige des champs document_id, chemin, sha256 et destinataire immuables et une réservation exclusive. L’expéditeur vient de la configuration, à maintenir stable entre tentatives. Le traitement ne remet jamais une ligne en file lui-même.

Un retour non nul exige de contrôler les événements et les réservations, y compris si la demande SQL a abouti sans réponse. Une archive inaccessible suspend également les reprises. Résoudre les refus persistants de réservation pour éviter que dix lignes bloquées empêchent de traiter les suivantes. La clé service_role dispose de privilèges étendus. Restreindre les accès au compte serveur et les sorties réseau. Les tests Python simulent PostgREST et Storage.
