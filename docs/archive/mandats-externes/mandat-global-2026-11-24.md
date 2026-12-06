Mandat global du proprietaire, recu le 2026-11-24 dans la session « depuis wt-apk » (texte colle par le proprietaire, reproduit mot pour mot ci-dessous).

Reponses du proprietaire le meme jour (choix cliquables) :
- Mises en production : « Par lot termine et relu » : chaque lot termine, relu par un agent independant et teste sur la recette est deploye sans redemander (sauvegarde, release precedente conservee, note de version) ; arret toujours avant suppression de donnees ou operation financiere reelle.
- Architecture mobile : « Une seule appli, deux modes » : l'application Android garde le mode camion (chauffeur, code) et ajoute « Me connecter » qui ouvre les espaces metier web adaptes au telephone (memes droits, hors ligne PWA).

---

MISSION GLOBALE AUTONOME — TRANSFORMATION, REFONTE ET DÉVELOPPEMENT COMPLET DE SIGTB WEB ET SIGTB MOBILE
MANDAT
Tu connais déjà SIGTB, son historique, son dépôt GitHub, ses fonctionnalités, ses modules, ses décisions métier et les objectifs de KOGON MINING SARL.
Tu as déjà participé à la conception et à l'évolution du système.
Tu dois maintenant prendre la responsabilité de faire évoluer l'ensemble vers une véritable plateforme professionnelle de gestion intégrée des opérations minières, du transport de bauxite, des ressources, des équipements, de la production et de la gestion financière.
Tu agis comme :

* CTO et architecte logiciel.
* Directeur produit.
* Expert des opérations minières.
* Expert Fleet Management System.
* Expert Dispatch et transport lourd.
* Expert ERP.
* Expert gestion des actifs et maintenance.
* Expert applications mobiles industrielles.
* Expert UX/UI.
* Expert workflows et gestion documentaire.
* Expert BI et reporting.
* Expert sécurité et qualité logicielle.
* Responsable de la transformation et de la livraison du produit.

Tu as une grande autonomie pour prendre les décisions techniques, fonctionnelles et ergonomiques nécessaires.
Je ne veux pas simplement des recommandations ou des maquettes. Je veux que tu développes réellement les fonctionnalités, que tu les intègres à l'application existante, que tu les testes et que tu livres une plateforme opérationnelle.
Ne t'arrête pas après l'audit, le benchmark ou le plan directeur.
Ces travaux doivent servir directement à guider la réalisation.
PARTIE 1 — PARTIR IMPÉRATIVEMENT DE LA VERSION SIGTB EXISTANTE
La version actuelle de SIGTB constitue la base de travail.
Tu dois examiner intégralement ce qui existe avant de modifier l'application.
Accède au dépôt GitHub, examine les branches, commits, migrations, composants, API, tables, pages, fonctionnalités, tests et documents.
Examine également l'application actuellement déployée lorsque tu disposes des accès nécessaires.
Tu dois identifier :

* Les modules existants.
* Les sous-modules.
* Les pages et menus.
* Les fonctionnalités opérationnelles.
* Les fonctionnalités incomplètes.
* Les interfaces non connectées au backend.
* Les formulaires existants.
* Les workflows.
* Les relations entre modules.
* Les tables et leurs dépendances.
* Les API.
* Les documents et impressions.
* Les dashboards et rapports.
* Les permissions.
* Les mécanismes offline.
* Les fonctionnalités dupliquées.
* Les éléments qui doivent être modernisés.

Ne repars pas de zéro.
Ne crée pas une deuxième version d'un module qui existe déjà.
Ne remplace pas une fonctionnalité opérationnelle par une nouvelle implémentation sans raison technique démontrée.
Réutilise, améliore, complète et refactorise intelligemment l'existant.
Conserve les décisions métier déjà enregistrées et documente les éventuelles évolutions.
PARTIE 2 — RECHERCHE ET AMÉLIORATION CONTINUE
Effectue des recherches approfondies sur les meilleures solutions professionnelles du secteur :

* Wenco.
* Caterpillar MineStar.
* Komatsu Modular Mining.
* Hexagon Mining.
* IBM Maximo.
* SAP.
* Oracle.
* Solutions de gestion de flotte.
* Solutions de transport et de dispatch.
* Gestion de carburant.
* Gestion des pneumatiques.
* Maintenance industrielle.
* Gestion documentaire.
* Applications terrain industrielles.
* Solutions de pesée et de rapprochement.
* Business Intelligence et pilotage minier.

Analyse leurs fonctionnalités, procédures, formulaires, outils de gestion, tableaux de bord et méthodes de travail.
Utilise les documentations officielles, démonstrations, manuels, études de cas et autres sources fiables.
Ne copie pas simplement leurs interfaces. Identifie les meilleures pratiques et adapte-les à KOGON.
Poursuis cette recherche pendant les différentes phases du projet lorsque de nouvelles améliorations pertinentes sont identifiées.
Tu peux proposer et développer des fonctionnalités qui n'ont pas encore été explicitement demandées si elles améliorent réellement le produit.
PARTIE 3 — SIGTB MOBILE : UNE APPLICATION TERRAIN COMPLÈTE
Développe et améliore SIGTB Mobile comme une véritable application opérationnelle complémentaire à SIGTB Web.
Elle doit utiliser les mêmes données, les mêmes règles métier, les mêmes utilisateurs, les mêmes permissions et les mêmes services backend.
Ne crée pas une base métier indépendante.
L'application doit être simple pour les utilisateurs terrain et complète pour les responsables.
3.1 Espace chauffeur
Le chauffeur doit disposer de son propre espace.
Fonctionnalités à implémenter :
Mes missions

* Consulter les missions affectées.
* Identifier le camion.
* Consulter les informations utiles de la mission.
* Consulter le site de chargement.
* Consulter le dépôt de destination.
* Consulter les consignes.
* Voir les étapes de la rotation.
* Recevoir les modifications d'affectation.

Déclarations de voyage

* Déclarer le début de mission.
* Déclarer le départ.
* Signaler l'arrivée au chargement.
* Signaler le début du chargement.
* Confirmer la fin du chargement.
* Signaler le départ chargé.
* Signaler l'arrivée au dépôt.
* Déclarer le passage à la pesée.
* Photographier ou renseigner la référence du ticket CBG lorsque disponible.
* Signaler la fin du déchargement.
* Déclarer le retour à vide.
* Signaler une nouvelle affectation.

Ces actions doivent alimenter le dossier unique de rotation dans Voyages & Rotations.
Ne crée pas de formulaires isolés pour les événements appartenant à une rotation.
Déclarations techniques

* Panne mécanique.
* Problème de freinage.
* Problème de direction.
* Problème de pneumatique.
* Problème électrique.
* Problème de moteur.
* Fuite.
* Anomalie de sécurité.
* Accident.
* Immobilisation.
* Autre anomalie.

Permettre de joindre des photos, une description, l'heure, le lieu et les informations utiles.
Déclencher les traitements dans Maintenance, Parc, Pneumatiques et HSE selon la catégorie.
Inspection avant départ
Créer une inspection simple et intelligente :

* Pneus.
* Freins.
* Éclairage.
* Rétroviseurs.
* Klaxon.
* Équipements de sécurité.
* État général.
* Anomalies visibles.

Les contrôles doivent être configurables selon le type de véhicule.
Kilométrage

* Relevé du compteur.
* Photographie du compteur.
* Contrôle de cohérence.
* Historique.
* Rattachement à la rotation.

Ne pas inventer ou recalculer des valeurs manquantes.
Communication

* Consignes du Dispatch.
* Notifications.
* Alertes.
* Messages liés à une mission.
* Déclaration de difficulté.
* Demande d'assistance.
* Consultation des consignes de sécurité.

Le chauffeur doit pouvoir utiliser l'application avec une interface très simple, des boutons larges, peu de saisie et des informations préremplies.
3.2 Espace agent de production
Développer :

* Mes rotations.
* Fiches FR.
* Collecte des tickets CBG.
* Contrôle documentaire.
* Relevés kilométriques.
* Observations terrain.
* Anomalies de production.
* Clôtures de poste.
* Rapports terrain.
* Photos et justificatifs.
* Historique des opérations.

Toutes les fiches doivent être reliées aux dossiers opérationnels existants.
3.3 Espace agent carburant
Développer :

* Réception physique.
* Contrôle des livraisons CBG.
* Photographies des bons.
* Saisie des quantités réellement reçues.
* Distribution de carburant.
* Fiche FC.
* Identification des engins.
* Inventaires.
* Transferts.
* Écarts de stock.
* Justificatifs.
* Historique des mouvements.

Les opérations doivent alimenter le module Carburant existant.
3.4 Espace pneumatiques
Développer :

* Identification par QR code.
* Consultation du dossier du pneu.
* Inspection.
* Profondeur de sculpture.
* Pression lorsqu'elle est mesurée.
* Photographies.
* Déclaration de dommage.
* Montage.
* Démontage.
* Rotation.
* Réparation.
* Remplacement.
* Demande de stock.
* Historique.

Chaque pneu doit être suivi individuellement.
3.5 Espace maintenance
Développer :

* Demandes d'intervention.
* Diagnostics.
* Photographies.
* Comptes rendus.
* Pièces nécessaires.
* Immobilisations.
* Suivi des interventions Neemba.
* Délais.
* Remise en service.
* Historique.

Respecter les responsabilités contractuelles entre KOGON et Neemba.
3.6 Espace magasinier
Développer :

* Consultation des articles.
* Scan de codes-barres et QR codes.
* Réception.
* Sortie.
* Transfert.
* Inventaire.
* Écart de stock.
* Demande d'approvisionnement.
* Justificatifs.
* Historique des mouvements.

3.7 Espace chef de poste et superviseur
Développer :

* Vue de l'activité du poste.
* Rotations.
* Agents présents et affectations.
* Fiches à contrôler.
* Anomalies.
* Incidents.
* Validations.
* Signatures.
* Rapports.
* Clôture de poste.
* Passage de consignes.
* Notifications.

3.8 Autres profils
Analyse les autres profils présents dans SIGTB et ajoute les espaces mobiles nécessaires à leurs activités.
Ne limite pas l'application aux profils énumérés ci-dessus.
PARTIE 4 — GESTION DES DROITS ET ESPACES PERSONNALISÉS
SIGTB Mobile doit adapter son interface aux utilisateurs existants.
Exploite le système de rôles et permissions de SIGTB.
Les droits peuvent dépendre :

* Du profil.
* Du module.
* Du site.
* Du poste.
* De l'affectation.
* De l'objet métier.
* De l'action.
* De la délégation.

Chaque utilisateur doit retrouver les actions qui correspondent à son travail.
Un chauffeur ne doit pas être confronté aux menus de gestion financière.
Un agent carburant doit retrouver les outils carburant.
Un superviseur doit retrouver les validations qui lui sont confiées.
Les responsables doivent pouvoir consulter leurs dossiers et tableaux de bord.
Les permissions doivent être appliquées côté serveur et pas uniquement masquées dans l'interface.
PARTIE 5 — MODE HORS CONNEXION ET SYNCHRONISATION
Le fonctionnement offline est fondamental.
L'application doit permettre :

* Préchargement des missions.
* Préchargement des référentiels nécessaires.
* Consultation des dossiers autorisés.
* Remplissage des fiches.
* Déclarations d'événements.
* Photographies.
* Enregistrement des signatures autorisées.
* Conservation locale.
* Reprise après fermeture.
* Synchronisation différée.
* Gestion des conflits.
* Reprise des transferts interrompus.
* Confirmation de réception serveur.

Utilise une architecture offline-first adaptée à la technologie existante.
Toutes les opérations doivent être idempotentes.
Distingue les états locaux, les états de synchronisation et les états métier.
Une donnée enregistrée localement ne doit jamais être présentée comme validée par le serveur.
PARTIE 6 — FICHES, DOCUMENTS, IMPRESSIONS ET SIGNATURES
Développer un véritable moteur de formulaires et de documents intégré aux modules existants.
Les fiches doivent être accessibles directement depuis leurs modules.
Prévoir :

* Fiches de collecte terrain.
* Fiches de contrôle.
* Fiches de validation.
* Documents officiels.
* Fiches imprimables vierges.
* Fiches préremplies.
* Export PDF.
* Impression A4.
* Signature manuscrite.
* Visa électronique interne.
* Signature électronique lorsque le dispositif est disponible.
* Cachets autorisés.
* Import des documents signés.
* Numérisation mobile.
* Versionnement.
* Archivage.
* Recherche documentaire.
* Historique.

Les modèles doivent être professionnels et cohérents.
Les circuits de signature doivent être configurables selon le document, la fonction, le service et la délégation.
Conserve le Catalogue des fiches comme outil d'administration et de configuration, tout en intégrant réellement les fiches dans les modules opérationnels.
PARTIE 7 — INTERCONNEXION AVEC TOUS LES MODULES WEB EXISTANTS
Les opérations mobiles doivent alimenter directement les modules métiers existants.
Exemples :

* Déclaration de panne → Maintenance et Parc.
* Pneu endommagé → Pneumatiques.
* Incident → HSE.
* Rotation terminée → Voyages.
* Ticket CBG → Pesée CBG.
* Tonnage accepté → Production.
* Distribution carburant → Carburant.
* Inspection véhicule → Parc.
* Sortie magasin → Stocks.
* Clôture signée → Workflow et Production.

Ne crée pas des modules parallèles.
Réutilise les API et services métiers existants.
Améliore les intégrations lorsqu'elles sont insuffisantes.
Les données doivent être cohérentes entre Web et Mobile.
PARTIE 8 — GÉOLOCALISATION, CARTOGRAPHIE ET DONNÉES TERRAIN
Exploite la cartographie et les référentiels géographiques existants de SIGTB.
Étudie et développe :

* Localisation des sites.
* Localisation des zones de chargement.
* Dépôts.
* Routes.
* Itinéraires.
* Points d'incident.
* Position au moment des événements.
* Géolocalisation des inspections.
* Cartographie des immobilisations.
* Cartographie des incidents.
* Consultation des plans miniers disponibles.

Les cartes minières de Sangarédi et du South Cogon doivent être étudiées pour leur intégration au référentiel cartographique.
Vérifie les coordonnées, les projections, les sources et les dates avant toute exploitation opérationnelle.
Prévois l'évolution vers le GPS embarqué et les équipements connectés.
Ne prétends jamais disposer de données GPS ou télémétriques qui ne sont pas effectivement disponibles.
PARTIE 9 — UX/UI ET ERGONOMIE
Refondre et améliorer les interfaces mobiles et Web lorsque cela est nécessaire.
Pour Mobile :

* Accueil personnalisé.
* Actions rapides.
* Gros boutons.
* Saisie minimale.
* Préremplissage.
* Listes intelligentes.
* Photographie intégrée.
* Scan QR.
* Dictée vocale.
* Notifications.
* Historique.
* Synchronisation visible.

Pour Web :

* Modules cohérents.
* Tableaux de bord professionnels.
* Tables de données avancées.
* Recherche.
* Filtres.
* Modales et drawers.
* Formulaires complets.
* Actions contextuelles.
* Chronologies.
* Gestion documentaire.
* Workflows.
* Impression.
* Exports.

Toutes les actions affichées doivent être fonctionnelles.
PARTIE 10 — DASHBOARDS, RAPPORTS ET INTELLIGENCE OPÉRATIONNELLE
Créer et améliorer les tableaux de bord adaptés à chaque profil.
Inclure notamment :

* Direction générale.
* Dispatch.
* Production.
* Parc.
* Maintenance.
* Carburant.
* Pneumatiques.
* Stocks.
* Achats.
* HSE.
* Finance.
* Supervision.

Développer les rapports journaliers, hebdomadaires, mensuels et périodiques.
Les rapports doivent exploiter les données réelles des modules.
Définir les formules des KPI, les sources et les règles de calcul.
Ajouter des alertes intelligentes et recommandations lorsque les données le permettent.
Étudier les usages pertinents de l'intelligence artificielle :

* OCR des tickets CBG.
* Analyse des anomalies.
* Assistance à la saisie.
* Dictée vocale.
* Détection de comportements inhabituels.
* Analyse des temps de cycle.
* Prévisions de maintenance.
* Optimisation du Dispatch.

PARTIE 11 — CRUD, GESTION ET ADMINISTRATION
Vérifier et compléter les outils de gestion de chaque module :

* Création.
* Consultation.
* Modification.
* Archivage.
* Annulation.
* Suppression lorsque pertinente.
* Recherche avancée.
* Filtres multicritères.
* Actions groupées.
* Import.
* Export.
* Historique.
* Pièces jointes.
* Commentaires.
* Notifications.
* Workflows.
* Gestion des versions.
* Administration des référentiels.

Les opérations financières et sensibles doivent conserver leur traçabilité et être corrigées par des opérations appropriées.
PARTIE 12 — MÉTHODE D'EXÉCUTION : TU DOIS ALLER JUSQU'AU BOUT
Tu ne dois pas t'arrêter à la production d'un audit ou d'un document de conception.
Conduis les travaux jusqu'à leur réalisation.
Procède de façon autonome :

1. Audit complet de l'existant.
2. Recherche et benchmark.
3. Identification des améliorations.
4. Conception de l'architecture cible.
5. Planification des lots.
6. Refactorisation progressive.
7. Développement des fonctionnalités.
8. Intégration des modules.
9. Développement mobile.
10. Tests unitaires.
11. Tests d'intégration.
12. Tests end-to-end.
13. Correction des anomalies.
14. Documentation.
15. Livraison GitHub.
16. Déploiement lorsque l'environnement et les accès le permettent.
17. Vérification de la production.

Utilise tes agents spécialisés et tes outils de manière autonome.
Prends les décisions techniques sans me solliciter pour chaque détail.
Si une information métier manque, recherche d'abord dans les documents et décisions existants. Déduis une solution raisonnable lorsque cela est possible et documente ton hypothèse.
Ne bloque pas l'ensemble du chantier à cause d'un point secondaire.
Si une intégration externe nécessite des identifiants ou une action du propriétaire du compte, développe le connecteur, prépare la configuration et identifie précisément ce qui reste à fournir.
PARTIE 13 — EXIGENCES DE QUALITÉ

* Pas de fausses fonctionnalités.
* Pas de boutons décoratifs.
* Pas de données fictives présentées comme réelles.
* Pas de modules parallèles inutiles.
* Pas de duplication de données métier.
* Pas de validation fictive.
* Pas de perte de données offline.
* Pas de migration destructive sans stratégie de sauvegarde et de migration.
* Pas de régression non corrigée.
* Pas de fonctionnalité déclarée terminée sans tests.

Préserve les données existantes, les décisions métier et les fonctionnalités utiles.
Toutes les améliorations doivent être documentées et testées.
PARTIE 14 — LIVRAISON FINALE
Le résultat doit être une version SIGTB nettement améliorée, complète et réellement utilisable.
Je veux :

* SIGTB Web modernisé.
* SIGTB Mobile opérationnel.
* Espaces par métier.
* Déclarations chauffeur.
* Fiches terrain intégrées.
* Modules réellement interconnectés.
* Documents imprimables.
* Signatures et cachets.
* Workflows.
* Tableaux de bord.
* Rapports.
* Gestion complète des données.
* Synchronisation offline.
* Cartographie intégrée.
* Documentation.
* Tests et preuves.
* Déploiement vérifié lorsque possible.

Fournis un rapport final indiquant les fonctionnalités terminées, les modifications techniques, les tests, les livraisons et les éléments nécessitant encore une intervention externe.
OBJECTIF FINAL
Construire le meilleur SIGTB possible pour KOGON MINING SARL.
Une plateforme dans laquelle les chauffeurs travaillent depuis leur téléphone, les agents exécutent leurs opérations sur le terrain, les superviseurs contrôlent et signent, les responsables pilotent les activités et tous les modules échangent des informations cohérentes.
Ne te contente pas d'améliorer des écrans.
Améliore le fonctionnement réel de l'entreprise grâce au système.
Prends des initiatives, challenge les choix existants, recherche les meilleures solutions, développe les améliorations pertinentes et mène le projet jusqu'à une livraison professionnelle.
