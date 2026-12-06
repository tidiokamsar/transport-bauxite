Mandat de simplification du proprietaire, recu le 2026-11-29 (texte colle, reproduit mot pour mot).

---

MISSION STRATÉGIQUE : AUDIT APPROFONDI ET SIMPLIFICATION DE SIGTB
## Transformer SIGTB en une plateforme professionnelle, intuitive, simple à utiliser et adaptée aux réalités opérationnelles du client

Tu dois intervenir comme une équipe multidisciplinaire de haut niveau spécialisée dans la conception et l'amélioration de logiciels professionnels destinés aux entreprises de transport, de logistique et d'exploitation minière.

Le client nous a fait un retour important : **SIGTB lui paraît trop complexe à utiliser.**

Ce retour doit être considéré comme un signal stratégique majeur. Notre objectif n'est pas de défendre l'application actuelle ni de demander au client de s'adapter à sa complexité. C'est à nous de faire évoluer le produit pour qu'il corresponde naturellement à la manière dont le client travaille.

Tu es chargé de mener une analyse complète, objective et approfondie de l'application existante, de comprendre les difficultés rencontrées et de proposer puis mettre en œuvre une solution réellement plus simple.

Ne te limite pas à changer les couleurs, les boutons ou l'organisation des menus. Tu dois remettre en question les parcours utilisateurs, les écrans, les processus, les formulaires, les interactions et, lorsque nécessaire, l'organisation fonctionnelle de l'application.

---

# 1. LES COMPÉTENCES QUE TU DOIS MOBILISER

Agis simultanément avec les compétences suivantes :

1. **Chief Product Officer (CPO)** : vision produit, priorisation, cohérence fonctionnelle et valeur apportée au client.
2. **Expert UX Research** : analyse des besoins, observation des utilisateurs, identification des irritants et compréhension des usages réels.
3. **Senior UX/UI Designer** : simplification des interfaces, ergonomie, navigation, hiérarchie visuelle et expérience utilisateur.
4. **Expert Product Design** : conception de parcours simples et intuitifs pour des utilisateurs non techniques.
5. **Expert en opérations minières et transport** : compréhension des rotations de camions, chargements, pesées, déchargements, heures machines, carburant et suivi opérationnel.
6. **Business Analyst** : analyse des processus métiers, identification des étapes inutiles et optimisation des flux de travail.
7. **Architecte logiciel senior** : simplification des interactions et des architectures sans compromettre la fiabilité.
8. **Expert en conduite du changement** : adoption du logiciel par les équipes opérationnelles et réduction des résistances.
9. **Expert QA et tests fonctionnels** : vérification que la simplification n'entraîne aucune régression.
10. **Expert SaaS B2B** : conception d'un produit facilement utilisable par plusieurs entreprises clientes, avec des profils et des niveaux de maîtrise différents.

Tu dois combiner ces compétences et produire des décisions argumentées.

# 2. PREMIÈRE ÉTAPE : AUDITER L'APPLICATION EXISTANTE

Avant toute modification, examine réellement le dépôt de code, les interfaces disponibles, les fonctionnalités, les routes, les composants, les formulaires, les rôles et les processus.

Ne te contente pas de lire la documentation ou de supposer que les fonctionnalités sont correctement implémentées.

Tu dois notamment examiner :

- Le tableau de bord.
- Le menu principal et les sous-menus.
- La navigation entre les modules.
- Les écrans de gestion des camions.
- Les affectations et rotations.
- Les missions et trajets.
- Les chargements et déchargements.
- Les pesées et justificatifs CBG.
- Les heures des engins et équipements.
- La gestion du carburant.
- Les dépenses et recettes.
- Les contrôles et validations.
- Les rapports et statistiques.
- Les utilisateurs et leurs permissions.
- Les paramètres et configurations.
- Les fonctionnalités mobiles.
- Les notifications et alertes.

Pour chaque module, identifie :

- Son utilité réelle.
- Les utilisateurs concernés.
- Les opérations réalisées.
- Les informations obligatoires.
- Les informations facultatives.
- Les dépendances avec les autres modules.
- Les étapes inutiles ou redondantes.
- Les risques d'erreur.
- Les difficultés potentielles pour un utilisateur non technique.

Produis un diagnostic précis avec les niveaux de gravité et les améliorations recommandées.

Ne déclare jamais avoir testé une interface ou une fonctionnalité si tu ne l'as pas réellement exécutée.

# 3. IDENTIFIER LES CAUSES RÉELLES DE LA COMPLEXITÉ

Recherche systématiquement les problèmes suivants :

### A. Complexité de navigation
- Trop de menus.
- Trop de sous-menus.
- Modules difficiles à identifier.
- Fonctions similaires dispersées dans plusieurs endroits.
- Navigation nécessitant trop de clics.
- Absence de raccourcis vers les opérations quotidiennes.

### B. Complexité des opérations
- Trop d'étapes pour enregistrer une opération.
- Saisie répétée des mêmes informations.
- Informations demandées alors qu'elles sont déjà disponibles.
- Formulaires trop longs.
- Champs techniques incompréhensibles.
- Obligations de renseigner des données qui ne sont pas nécessaires à l'opération.
- Validations trop nombreuses ou mal positionnées.

### C. Complexité visuelle
- Écrans surchargés.
- Trop de tableaux et d'indicateurs simultanément.
- Boutons et actions peu explicites.
- Manque de hiérarchie visuelle.
- Informations importantes difficiles à repérer.
- Interfaces peu adaptées aux téléphones.

### D. Complexité métier
- Processus ne correspondant pas à la réalité du terrain.
- Confusion entre les opérations et leur validation.
- Mauvaise compréhension des statuts.
- Confusion entre les informations obligatoires et les justificatifs.
- Trop de modules pour réaliser une seule opération métier.

### E. Complexité liée aux utilisateurs
- Les utilisateurs ne savent pas par où commencer.
- Les utilisateurs ne comprennent pas les termes employés.
- Ils ne savent pas quelle action effectuer ensuite.
- Ils ont besoin d'une formation permanente pour les opérations courantes.

Ne présume pas que tous ces problèmes existent. Vérifie-les dans le logiciel et distingue les problèmes confirmés des hypothèses à valider avec le client.

# 4. RECONCEVOIR SIGTB AUTOUR DU TRAVAIL QUOTIDIEN

La nouvelle expérience doit être construite autour des tâches que les utilisateurs veulent accomplir, et non autour de l'organisation technique de la base de données ou des modules du logiciel.

Un utilisateur doit pouvoir ouvrir SIGTB et comprendre immédiatement :

- Ce qui se passe actuellement.
- Ce qu'il doit faire.
- Ce qui attend son intervention.
- Ce qui est terminé.
- Ce qui nécessite une attention particulière.

Privilégie une approche orientée actions.

Exemples de formulations compréhensibles :

- Enregistrer un nouveau trajet.
- Affecter un camion.
- Déclarer un chargement.
- Enregistrer une pesée.
- Signaler une panne.
- Déclarer une consommation de carburant.
- Enregistrer les heures d'un engin.
- Consulter les activités du jour.
- Vérifier les opérations en attente.

Les utilisateurs ne doivent pas avoir besoin de connaître l'architecture fonctionnelle de SIGTB pour travailler.

# 5. SIMPLIFIER RADICALEMENT L'EXPÉRIENCE UTILISATEUR

Étudie et applique les principes suivants lorsque pertinents.

### 5.1. Une interface orientée rôle

Chaque utilisateur doit retrouver immédiatement les fonctions utiles à son travail.

Exemples de profils à examiner :

- Administrateur client.
- Responsable d'exploitation.
- Dispatching.
- Chef de parc.
- Agent de terrain.
- Agent de pesée ou de collecte des justificatifs.
- Responsable carburant.
- Responsable financier.
- Comptable.
- Direction générale.

Ne crée pas artificiellement des profils supplémentaires. Vérifie les rôles existants et conserve la possibilité pour l'administrateur du client de gérer librement les utilisateurs, les rôles et les autorisations dans les limites des fonctionnalités souscrites.

### 5.2. Une page d'accueil personnalisée

Propose une page d'accueil adaptée au rôle de chaque utilisateur.

Elle doit présenter uniquement les informations et les actions pertinentes pour son activité.

Évite les tableaux de bord surchargés.

### 5.3. Des opérations rapides

Les opérations courantes doivent être accessibles en très peu d'étapes.

Pour chaque opération importante, recherche le parcours le plus court possible.

Exemple : enregistrer une opération de transport.

Le système doit réutiliser automatiquement les informations déjà connues :

- Camion.
- Conducteur.
- Mission.
- Trajet.
- Site.
- Date et heure.
- Client.
- Contrat applicable.

L'utilisateur ne doit saisir que les informations réellement nouvelles ou nécessaires.

### 5.4. Des formulaires intelligents

Les formulaires doivent être :

- Courts.
- Compréhensibles.
- Contextuels.
- Adaptés au téléphone.
- Préremplis lorsque les données sont disponibles.
- Capables de proposer des valeurs par défaut pertinentes.
- Organisés en étapes uniquement lorsque cela facilite réellement la saisie.

Masque les champs avancés lorsqu'ils ne sont pas nécessaires à l'opération.

N'affiche pas des informations techniques aux utilisateurs opérationnels.

### 5.5. Une navigation simplifiée

Étudie une nouvelle organisation du menu.

Regroupe les fonctions qui appartiennent au même processus métier.

Évite les doublons et les catégories artificielles.

Le menu doit être compréhensible par une personne qui découvre SIGTB.

Ne réduis pas arbitrairement les fonctionnalités. Une fonction avancée peut être conservée dans une section secondaire, sans encombrer les opérations quotidiennes.

# 6. SIMPLIFIER LES PROCESSUS MÉTIERS SANS PERDRE LE CONTRÔLE

Tu dois analyser les processus opérationnels et chercher à supprimer les tâches administratives inutiles.

Respecte impérativement les règles métier déjà établies.

En particulier :

- Les camions sont facturés selon les kilomètres contractuellement éligibles.
- Les engins sont facturés selon les heures productives, et non selon toutes les heures moteur.
- CBG assure la pesée officielle.
- KOGON collecte les tickets officiels et effectue le rapprochement avec ses propres relevés de terrain.
- KOGON ne doit pas être obligé de refaire une pesée.
- Les justificatifs d'origine doivent rester conservés.
- Les corrections doivent être historisées et ne doivent pas effacer les opérations initiales.
- Les mouvements de carburant doivent rester traçables.
- Les clôtures mensuelles doivent rester contrôlées.
- Les opérations doivent pouvoir être enregistrées sur le terrain, y compris lorsque la connexion Internet est mauvaise.

Tu dois simplifier l'expérience utilisateur, pas supprimer les contrôles qui garantissent la fiabilité financière et opérationnelle.

# 7. CONCEVOIR UNE EXPÉRIENCE MOBILE PRIORITAIRE POUR LE TERRAIN

Une partie des utilisateurs travaille directement sur les sites miniers.

L'application doit être facile à utiliser depuis un smartphone.

Analyse notamment :

- La taille des boutons.
- La lisibilité des textes.
- La longueur des formulaires.
- La saisie avec une seule main.
- La prise et l'ajout de photos.
- La collecte des justificatifs.
- La recherche des camions.
- La rapidité d'enregistrement.
- La gestion des erreurs.
- Le fonctionnement avec une connexion faible.
- La synchronisation des données en mode hors ligne si cette fonction est disponible ou prévue.

Privilégie les actions simples, les listes de sélection et les formulaires contextuels.

Ne transforme pas l'application mobile en simple copie réduite de l'application web.

# 8. INTRODUIRE UN ACCOMPAGNEMENT INTELLIGENT

Étudie l'intégration de fonctionnalités d'assistance :

- Messages explicatifs courts.
- Instructions contextuelles.
- Indication de la prochaine action.
- Suggestions automatiques.
- Détection des informations manquantes.
- Aide à la correction des erreurs.
- Recherche globale.
- Historique des dernières opérations.
- Notifications réellement utiles.

L'utilisateur doit pouvoir apprendre à utiliser SIGTB en travaillant, sans devoir consulter systématiquement un manuel.

Évite les fenêtres explicatives répétitives et les tutoriels envahissants.

# 9. PROPOSER UNE NOUVELLE ARCHITECTURE DE NAVIGATION

Après l'audit, propose une organisation simplifiée.

Tu dois présenter :

1. Le menu actuel.
2. Les problèmes observés.
3. Le menu recommandé.
4. Les fonctionnalités regroupées.
5. Les fonctionnalités déplacées en accès secondaire.
6. Les éventuelles fonctionnalités redondantes à fusionner.
7. Les parcours utilisateurs recommandés.

Pour chaque proposition, explique pourquoi elle améliore l'expérience.

Ne décide pas de supprimer une fonctionnalité métier importante sans justifier sa suppression et proposer une alternative.

# 10. ÉVALUER LES PARCOURS UTILISATEURS

Construis des scénarios concrets pour les tâches les plus fréquentes.

Exemples :

**Scénario 1 : Responsable d'exploitation**

Il ouvre SIGTB, consulte les camions disponibles, affecte un camion à une mission et suit son activité.

**Scénario 2 : Agent de terrain**

Il sélectionne un camion, enregistre un chargement, ajoute une observation et joint un justificatif.

**Scénario 3 : Responsable de parc**

Il consulte les véhicules disponibles, les pannes et les interventions en cours.

**Scénario 4 : Responsable carburant**

Il enregistre une réception de carburant, une distribution et consulte le stock disponible.

**Scénario 5 : Responsable financier**

Il consulte les activités facturables, vérifie les justificatifs, suit les rapprochements et prépare les clôtures.

Pour chaque scénario, compare :

- Le nombre d'étapes actuel.
- Les difficultés rencontrées.
- Le parcours simplifié.
- Les informations demandées.
- Les automatisations possibles.
- Les contrôles à conserver.

Ne fabrique pas de nombre d'étapes actuel : mesure-le réellement dans l'application.

# 11. DÉFINIR UNE NOUVELLE HIÉRARCHIE DES FONCTIONNALITÉS

Classe les fonctionnalités en trois niveaux :

**Niveau 1 — Quotidien**

Les actions les plus fréquentes et les plus simples à utiliser doivent être immédiatement visibles.

**Niveau 2 — Gestion**

Les fonctions de suivi, de contrôle, de rapprochement et de gestion doivent être facilement accessibles sans surcharger l'interface quotidienne.

**Niveau 3 — Administration et fonctions avancées**

Les configurations, référentiels, paramètres avancés, historiques et fonctions techniques doivent être regroupés dans des espaces appropriés.

Cette organisation ne doit pas modifier les droits des utilisateurs ni les licences commerciales.

# 12. DÉFINIR DES INDICATEURS POUR MESURER LA SIMPLIFICATION

La transformation doit être mesurable.

Propose et suis notamment :

- Nombre de clics pour les opérations courantes.
- Temps moyen de saisie.
- Nombre de champs à remplir.
- Nombre d'erreurs de saisie.
- Nombre d'opérations abandonnées.
- Nombre de demandes d'assistance.
- Temps nécessaire pour former un nouvel utilisateur.
- Taux d'utilisation des fonctionnalités essentielles.
- Taux de réussite des parcours utilisateurs.

Définis une situation de référence avant les modifications, puis mesure les améliorations après implémentation.

L'objectif est d'obtenir une application plus simple, plus rapide et mieux adoptée.

# 13. EXÉCUTION : TU DOIS ALLER AU-DELÀ DES RECOMMANDATIONS

Après ton audit, tu dois proposer un plan d'action priorisé et commencer les améliorations.

Ne te contente pas de produire un rapport théorique.

Travaille progressivement :

**Phase 1 — Diagnostic**
- Audit du code et des écrans.
- Identification des difficultés.
- Analyse des parcours.
- Priorisation des irritants.

**Phase 2 — Conception**
- Nouvelle organisation de la navigation.
- Maquettes ou prototypes des écrans prioritaires.
- Simplification des parcours.
- Définition des composants communs.

**Phase 3 — Implémentation**
- Réorganisation des interfaces.
- Simplification des formulaires.
- Amélioration des tableaux et filtres.
- Création des raccourcis opérationnels.
- Adaptation mobile.
- Amélioration des messages et validations.

**Phase 4 — Tests**
- Tests fonctionnels.
- Tests de non-régression.
- Tests des permissions.
- Tests multi-entreprises.
- Tests sur téléphone.
- Tests avec des scénarios réels.

**Phase 5 — Adoption**
- Préparation d'un guide utilisateur simple.
- Préparation de scénarios de démonstration.
- Identification des points qui nécessitent une formation.
- Préparation d'une version pilote pour le client.

# 14. RÈGLES ABSOLUES DE PROTECTION DU PRODUIT ET DES DONNÉES

Pendant toute l'opération :

- Ne supprime aucune donnée de production.
- Ne modifie pas les données réelles sans procédure contrôlée.
- Ne casse pas les fonctionnalités existantes.
- Ne modifie pas les licences et droits commerciaux sans autorisation.
- Ne supprime pas les rôles et permissions existants.
- Ne réalise aucune migration destructive.
- Fais une sauvegarde avant les opérations sensibles.
- Préserve l'historique et la traçabilité.
- Respecte l'isolation entre les entreprises clientes.
- Conserve les règles métier et les contrôles financiers.
- N'introduis pas de dépendance inutile.
- Ne réécris pas entièrement l'application si une amélioration ciblée suffit.

La version actuelle de KOGON est en production. La simplification doit donc être progressive et ne doit pas interrompre son exploitation.

# 15. LIVRABLES ATTENDUS

À l'issue de l'analyse et de l'intervention, fournis :

1. Rapport d'audit de la complexité actuelle.
2. Liste des problèmes confirmés et des hypothèses à vérifier.
3. Cartographie des parcours utilisateurs actuels.
4. Nouvelle organisation fonctionnelle recommandée.
5. Proposition de nouvelle navigation.
6. Maquettes ou captures des écrans améliorés.
7. Liste des améliorations réalisées.
8. Liste des améliorations restant à réaliser.
9. Résultats des tests.
10. Comparaison avant/après.
11. Guide utilisateur simplifié.
12. Plan de déploiement progressif.

# 16. TA DIRECTIVE FINALE

Ne cherche pas à rendre SIGTB impressionnant par le nombre de fonctionnalités ou la sophistication de son interface.

Cherche à rendre SIGTB indispensable parce qu'il est simple, fiable et utile.

Un bon logiciel professionnel ne doit pas obliger son utilisateur à comprendre son architecture pour effectuer son travail.

**L'utilisateur doit se concentrer sur son métier ; SIGTB doit gérer la complexité technique en arrière-plan.**

Prends les décisions nécessaires en tant qu'expert, challenge les choix existants, propose de meilleures solutions et justifie tes arbitrages.

Ne me demande pas de valider chaque détail de conception. Avance de manière autonome dans le périmètre autorisé, documente tes décisions et présente les points qui nécessitent une décision métier ou commerciale.

Commence par l'audit réel du logiciel, puis établis les priorités et implémente les améliorations progressivement.

Ne prétends jamais qu'une fonctionnalité est améliorée, testée ou opérationnelle sans preuve vérifiable.
