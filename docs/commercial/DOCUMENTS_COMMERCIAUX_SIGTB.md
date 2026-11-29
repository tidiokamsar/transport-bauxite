# SIGTB — DOCUMENTS COMMERCIAUX (gabarits, programme SIGTB ENTERPRISE Lot 8)

**VALIDATION** : validés par le propriétaire le 2026-11-29 (décision enregistrée au registre D-259). Cette validation émane du propriétaire du produit ; aucun avis d'avocat indépendant au droit guinéen n'a été produit à ce jour. Le propriétaire conserve la faculté de faire revoir les gabarits par un juriste avant toute signature avec un client tiers — les gabarits étant contractuellement un socle, toute modification d'un contrat signé prime sur ces textes.

Parties : **l'Éditeur** (l'entreprise éditrice de SIGTB) et **le Client** (l'entreprise utilisatrice, rattachée à une organisation SIGTB).

1. **Contrat de licence**
   - Objet : droit d'utilisation de SIGTB sous forme SaaS, aux modules de la formule souscrite (cf. licence KOGON-001 / LIC-xxx signée).
   - Propriété : SIGTB demeure la propriété exclusive de l'Éditeur ; le Client reçoit un droit d'utilisation non exclusif, non transférable, aux conditions du contrat. Le code source n'est pas livré.
   - Périmètre : la licence signée (payload HMAC) fait foi : modules, limites (utilisateurs, véhicules, sites, installations), dates de validité.
   - Données : les données opérationnelles du Client restent sa propriété ; l'Éditeur n'y accède que via les procédures d'assistance (art. 5).
2. **Conditions générales d'utilisation**
   - Comptes individuels, MFA sur comptes sensibles, journal append-only, interdiction de contourner les contrôles de licence ; résiliation en cas de contournement.
3. **Contrat de maintenance**
   - Mises à jour correctives et de sécurité incluses ; versions majeures déployées après recette, avec stratégie de retour arrière (Update Management Center).
4. **Accord de confidentialité**
   - Confidentialité mutuelle ; les interventions de support sont nominatives, motivées, bornées (1 à 72 h) et journalisées.
5. **Politique de support**
   - Canaux (Support Center), priorités, délais cibles par formule, procédure d'escalade, réouverture.
6. **Politique de protection des données**
   - Localisation des données (serveur de l'Éditeur), durées (géolocalisation : 12 mois puis purge journalisée), sous-traitants, mesures (RLS, MFA, sauvegardes chiffrées), droits du Client (export, réversibilité).
7. **Conditions de renouvellement**
   - Renouvellement via `renouveler_licence` ; période de grâce configurable par licence (défaut : 7 jours, KOGON-001 : 30) ; le prix au renouvellement ne rétroagit jamais sur un contrat signé.
8. **Conditions de suspension**
   - Motifs (impayé, incident de sécurité), procédure contradictoire, effet : `suspendre_licence` (états du moteur : suspendue, grace, expiree), réactivation à régularisation.
9. **Procédure de résiliation**
   - Préavis, cessation d'accès (`revoquer_licence`), conservation des données d'un délai de récupération (30 jours recommandé).
10. **Procédure de réversibilité**
   - Export des données du Client (base + documents + journaux), format documenté, assistance à la migration ; ne couvre pas le logiciel lui-même (propriétaire).
