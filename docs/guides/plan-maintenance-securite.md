# Plan de maintenance de sécurité SIGTB

Version de travail : 2026-11-27. Périmètre : SIGTB web/PWA, Android Terrain, Supabase auto-hébergé, VPS/Caddy, dépôt Git, CI/CD et sauvegardes. Ce plan définit des contrôles à adopter; il ne prouve pas qu'ils soient planifiés, attribués ou opérés. Les titulaires, canaux et échéances calendrier doivent être nommés par le propriétaire du service avant mise en vigueur.

## 1. Objectif et règles de preuve

Maintenir les contrôles après les corrections ponctuelles, détecter les dérives et garder des preuves permettant de distinguer :

- **Local** : source ou validation dans le checkout.
- **Intégré** : changement fusionné et contrôle exécuté par la CI de référence.
- **Déployé** : version/configuration identifiée sur l'environnement actif, contrôlée après mise en service.
- **Opéré** : procédure récurrente attribuée, exécutée à la date prévue et preuve conservée.

Une migration versionnée, un test écrit ou un job CI configuré n'est pas à lui seul une preuve d'intégration, de déploiement ou d'exploitation. Les secrets et données personnelles ne doivent pas être copiés dans les rapports; conserver les identifiants masqués, horodatages UTC, version/commit, procédure, résultat, approbateur et lien vers la preuve protégée.

## 2. Rôles à attribuer

| Rôle fonctionnel | Responsabilité proposée | Attribution |
|---|---|---|
| Propriétaire du service / responsable de risque | Approuve la politique, accepte les risques résiduels, autorise les changements de production et communications d'incident. | À désigner; titulaire et remplaçant. |
| Responsable technique / administrateur système | Suit VPS, Caddy, Docker, Supabase, secrets, sauvegardes, correctifs et restauration. | À désigner; accès et canal hors bande à confirmer. |
| Responsable livraison / dépôt | Protège Git/CI, révise les changements sensibles, vérifie SBOM et provenance/version livrée. | À désigner; séparation avec le déployeur à confirmer. |
| Responsable sécurité ou personne mandatée | Tient le registre de risques, contrôle l'échéancier, examine alertes et vérifie les preuves. | À désigner; revue indépendante sur contrôles privilégiés. |
| Responsables métier RH/paie, finance, opérations, contrats | Revoient les droits et valident les scénarios de recette de leurs données/processus. | Représentant et suppléant par domaine à désigner. |

Une personne peut cumuler des fonctions au démarrage, mais ne devrait pas approuver seule son propre accès privilégié, sa propre correction financière ou la preuve de sa propre restauration. Si l'effectif ne permet pas la séparation, consigner une revue compensatoire par le propriétaire.

## 3. Calendrier de contrôle proposé

| Fréquence / déclencheur | Contrôle et couverture | Preuve d'exécution et critère de sortie | Responsable / revue |
|---|---|---|---|
| Chaque pull request | CI : typecheck, lint/baseline, tests unitaires, build, audit des dépendances, Gitleaks historique et pgTAP; revue de portée des migrations et droits. | URL du run liée au commit; contrôles obligatoires réussis ou exception écrite avec propriétaire/expiration; aucun secret dans les journaux. | Auteur puis réviseur indépendant; responsable livraison suit les exceptions. |
| Chaque release / migration / changement d'infrastructure | Ticket et approbation, sauvegarde préalable vérifiée, recette, plan de retour, migration compatible, SHA d'artefact, publication et contrôles post-déploiement. | Enregistrement de changement : commits, migrations appliquées, tests, empreinte/version servie, heures UTC, approbateur, résultat des routes/santé et retour disponible. | Responsable technique exécute; propriétaire ou délégué autorise les actions de production. |
| Hebdomadaire (automatisé) | Revoir PR Dependabot, résultat CI, secrets détectés et vulnérabilités critiques/hautes; vérifier qu'aucun échec n'est masqué par une baseline. | Alertes ouvertes/fermées, décision et échéance; alerte critique ou fuite confirmée suit immédiatement le plan d'incident. | Responsable livraison; escalade au propriétaire si CI/protection est désactivée. |
| Mensuel | Disponibilité des preuves CI et sauvegardes; versions OS, Docker, Supabase, Caddy et dépendances; comptes actifs/inactifs, admins, MFA/AAL2, changements de droits; versions applicatives en service. | Liste datée avec sources consultées, comptes revus sans secrets, écarts/risques assignés. Un état production inconnu reste **non vérifié**, pas « conforme ». | Responsable sécurité coordonne; administrateur et responsables métier fournissent leurs résultats. |
| Trimestriel | Revue nominative des droits RH/paie, finance, administration, sites et exports; appareils/jetons IoT et expiration; test de refus d'accès et de révocation en recette; politiques Storage et échantillon de journaux. | Matrice compte × module/site × approbateur; preuves d'accès permis/refusé; résultat de révocation; anomalies corrigées ou risque accepté avec durée limitée. | Responsable métier valide les besoins; administrateur exécute; approbateur distinct confirme. |
| Semestriel | Restaurer une sauvegarde récente dans un environnement isolé; vérifier intégrité et application; exercice incident (compte compromis, clé IoT ou falsification) et chronométrer la reprise. | Rapport avec âge de sauvegarde, empreintes, durée, pertes, RPO/RTO observés, décisions, chronologie et actions correctives. Ne pas restaurer en production pour cet exercice. | Administrateur conduit; propriétaire autorise; responsable métier valide la cohérence. |
| Annuel et lors d'un changement majeur | Revue du modèle STRIDE, inventaire d'actifs/flux, architecture et risques résiduels; évaluation ASVS 5.0 web et MASVS/MASTG sur la version Android réellement distribuée; exercice de crise. | Version révisée du modèle, couverture exigences/contrôles/preuves/écarts, rapport d'évaluation et plan daté. Une analyse documentaire seule n'est pas un test d'intrusion. | Responsable sécurité et responsables métier; évaluation indépendante selon budget et périmètre autorisés. |
| Immédiat après événement | Compte ou secret compromis, vulnérabilité exploitée, départ/changement de rôle, appareil perdu, anomalie d'accès paie, document falsifié, échec de sauvegarde, changement CI/hébergeur ou déploiement non reconnu. | Ouvrir la fiche incident/changement; préserver les preuves; révoquer/restreindre selon le plan; réévaluer les risques et contrôles avant retour à la normale. | Premier observateur alerte; propriétaire coordonne selon le plan d'incident. |

Les périodicités sont des **cibles proposées** à adapter à la capacité de l'équipe et au risque après approbation. Un contrôle manqué est enregistré en retard avec motif et nouvelle date, il n'est pas marqué comme réussi.

## 4. Seuils de traitement proposés

Ces seuils sont une politique interne à approuver, pas des obligations légales ni une capacité déjà configurée.

| Événement | Traitement proposé |
|---|---|
| Secret actif exposé ou compromission probable d'admin/service-role | P1 immédiat : préserver les éléments, révoquer/rotater par canal sûr, rechercher l'usage et toutes les copies/versions affectées. |
| Vulnérabilité critique exploitable ou accès non autorisé confirmé aux données paie/finance | Escalade immédiate au propriétaire; confiner la surface touchée; prioriser la correction; confirmer les obligations de notification avec le responsable compétent. |
| Vulnérabilité haute sans exploitation observée | Évaluer l'exposition sous 1 jour ouvrable; correction/mesure de réduction visée sous 7 jours ou exception motivée, approuvée, datée et limitée. |
| Vulnérabilité moyenne | Plan de traitement visé sous 30 jours; accélérer si l'actif est sensible ou exposé à Internet. |
| CI sécurité, sauvegarde ou journalisation indisponible | Traiter comme perte de contrôle : ouvrir un écart le jour même, documenter la période sans preuve et rétablir le contrôle avant de déclarer le cycle conforme. |

Le propriétaire doit confirmer ces seuils et peut les rendre plus stricts. Aucune échéance ne rend acceptable une exploitation active ou une fuite confirmée.

## 5. Registre, indicateurs et conservation

Maintenir une ligne par constat : identifiant, actif, scénario, gravité, preuve, environnement, état (local/intégré/déployé/opéré), propriétaire, mesure, date cible, risque résiduel, approbateur et référence de vérification. Les exceptions expirent; elles sont réévaluées à échéance et à tout changement pertinent.

Indicateurs à examiner mensuellement, après mise en place des sources opérationnelles :

- changements de droits privilégiés revus dans le délai convenu;
- vulnérabilités critiques/hautes ouvertes et âge du plus ancien;
- succès des migrations/test pgTAP par release;
- âge et succès des dernières sauvegarde et restauration;
- couverture MFA et nombre de comptes administrateurs;
- clés/appareils expirant ou révoqués, sans valeur de secret;
- releases dont commit et artefact sont reliés;
- incidents/actions correctives échues et contrôles périodiques en retard.

Le dépôt ne démontre pas de SIEM ni de copie de journaux indépendante. Jusqu'à la décision et la mise en service d'un contrôle hors hôte, déposer les preuves dans un espace approuvé avec accès distinct et rétention définie par le propriétaire; un journal dans PostgreSQL seul ne satisfait pas l'indépendance demandée par le programme.

## 6. Conditions d'adoption

Avant de qualifier le plan d'**opéré**, le propriétaire doit :

1. nommer titulaires/remplaçants, approbateurs, contact d'urgence et canal hors bande;
2. approuver fréquence, délais de correction, rétention et lieu de conservation des preuves;
3. établir un calendrier de 12 mois et inscrire les contrôles dans le suivi de livraison;
4. exécuter un premier cycle mensuel et un test de restauration isolé;
5. confirmer la revue indépendante des accès privilégiés et résultats sensibles;
6. lier au registre les preuves CI, configuration active et version déployée.

Tant que ces éléments ne sont pas accomplis, le document est un **plan local prêt à adoption**, pas une procédure en vigueur. Il complète [le plan de réponse aux incidents](plan-reponse-incidents.md), le [guide de sécurité](guide-securite.md), le [modèle de menaces](../MODELE_MENACES_SIGTB.md) et la [matrice de couverture](../SECURISATION_PROGRAMME_COUVERTURE.md).
