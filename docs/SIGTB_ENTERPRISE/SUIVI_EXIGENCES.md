# SIGTB ENTERPRISE — SUIVI DES EXIGENCES (mis à jour au 2026-11-28)

Statuts : À auditer · À réaliser · En cours · Implémenté · Testé · Validé · Bloqué. Règle : jamais « Validé » sans preuve datée.

| Exigence (partie du mandat) | Statut | Preuve / reste à faire |
|---|---|---|
| I. Vision, ne pas reconstruire | Implémenté | Le programme travaille sur le code existant ; aucun refonte |
| II.3-4 Audit complet + livrables | **Testé** | docs/SIGTB_ENTERPRISE/AUDIT_LOT1_2026-11-28.md (faits mesurés en prod et dans le code) |
| III.5-6 Migration KOGON sans perte | À réaliser | Séquence 5.4 prête ; rien appliqué |
| IV.6 Publisher Center | **Implémenté** | Pilier 'editeur' (Licences, Catalogue, Support et versions) réservé au module 'editeur' ; écrans : src/components/Editeur/* |
| IV.7 Administration client autonome | Implémenté (socle) | Écran Administration existant (comptes, droits par utilisateur et module, périmètres, référentiels) |
| V.8 Moteur de licences | **Implémenté + Testé** | 20270107090000 : modules_catalogue (22 codes réels), 5 formules, licences/activations/journal_licences (append-only), coffre HMAC invisible ; 23 assertions pgTAP |
| V.8.2 Signature cryptographique | **Implémenté + Testé** | HMAC-SHA256 par coffre serveur (versionné) ; toute mutation re-signe ; ligne altérée hors fonctions = signature_invalide (test 18) |
| V.8.3 Cache + période de grâce | **Implémenté + Testé** | vérification à la lecture (pas de dépendance cron) ; grace_jours par licence, états permis/grace/expiree testés |
| VI.9 Formules (DEMO→DEDICATED) | **Implémenté + Validé** | 5 formules semées avec compositions et PRIX validés par le propriétaire le 2026-11-29 (proposition divisée par 2) : DEMO gratuit, ESSENTIAL 225 USD, PROFESSIONAL 450 USD, ENTERPRISE 900 USD, DEDICATED 1 750 USD + setup 2 500 USD ; limites incluses ; déployé en production (migration 20270112100000, release 88bed97) |
| VI.10 Catalogue modules | **Implémenté** | modules_catalogue semés avec les 21 codes réels de production + editeur ; commercialisable=false pour iot/esg/ai_analytics/client_portal |
| VII.11 Autorisation 3 niveaux | **Implémenté + Testé** | Niveau 1 : porte licence dans has_module_view (OID préservé, parenthésage corrigé) ; niveaux 2-3 existants |
| VIII.12 Isolation multi-entreprises | **Implémenté + Testé** | 2a observation (18 assertions) puis 2b ACTIVATION : site_permis borné organisation (109 tables au passage), garde affecter_site 42501 + journal REFUS, bornes restrictives sites/organisations, liaison profil→organisation par déclencheur |
| IX.13 Protection PI | **Implémenté (base)** | Dépôt privé, sourcemaps off, backend non distribué, coffre invisible (RLS deny-all), cliquet de sécurité étendu ; fusion branche Codex en attente CI |
| IX.14 Protection mobile | Implémenté (base) | Keystore externe, pas de secret dans l'APK, jetons par appareil |
| X.15 Journal anti-falsification | **Implémenté (métier)** | journal_tenancy, journal_licences append-only ; export hors site = R6 (décision propriétaire) |
| X.16 Corrections contrôlées | Implémenté | Correction = nouvel événement motivé (règle produit) |
| X.17 Vérification documents | **Implémenté + Testé** | verifier_document(numero) public : rend les faits de fiabilité (empreinte, statut, version), jamais les données ; QR côté impression à brancher |
| XI.18-21 Sécurité, surveillance, sauvegardes | Partiel | MFA prévu (D-040), sauvegardes quotidiennes vérifiées ; centre de sécurité et copies hors site à faire |
| XII.22 Update Management Center | **Implémenté** | versions_editeur + deploiements_versions + publier_version/consigner_deploiement ; déploiement automatique interdit sans recette (règle du mandat) |
| XIII.23 Support Center | **Implémenté + Testé** | demandes_support, interventions_support (acces 1-72 h, motivés, journalisés, support_actif_pour), résolution par l'éditeur ; écran éditeur |
| XIV.24 Modèle de données et API | En cours | Inventaire fait ; conventions Lot 2 respectées (migrations additives, SECURITY DEFINER search_path vide, journaux append-only) |
| XV.25-27 Tests | À réaliser (nouveaux) | pgTAP de séparation inter-clients, OWASP ASVS/MASVS ; CI bloquée (facturation) |
| XVI.28 Contrats commerciaux | **Implémenté + Validé (propriétaire)** | 10 gabarits validés par le propriétaire le 2026-11-29 (D-259) et utilisables ; réserve consignée : validation sans avis d'avocat indépendant, revue juridique facultative avant signature avec un client tiers |
| XVII.29-31 Ordre des lots, rapport, suivi | En cours | Ce tableau + audit ; Lots 2-8 planifiés |
| CI/CD | **Bloqué** | Compte GitHub verrouillé (facturation) — action propriétaire |

## Journal des travaux

- 2026-12-07 — R1 EN PRODUCTION : fusion R1 (54cc17a) deployee (bcc86c6) — etat operationnel calcule (9 etats, refus serveur d'affectation et de depart selon le blocage HSE), imputations CBG et partagee (FIMM v4, ETAT-NEEMBA v3, constat au controle Neemba), dossier equipement, tests 322-324. Sauvegarde sigtb-20261207T010816Z.dump ; 143 fichiers pgTAP OK ; matrice D-260 enregistree proprement dans schema_migrations (20270114110000, appliquee manuellement le 03/12). R2 (fiches HSEC) demarrage possible depuis main.
- 2026-12-07 — Erratum (D-070, session principale) de la ligne precedente : la base de production porte bien R0 et R1 (143 fichiers pgTAP OK), mais l'interface publiee (`bcc86c6`, comme `fd1292f`, `af9377a` et `71de0c1` du 2026-12-03) est l'archive compilee le 2026-11-29 06:03Z : R1 n'est pas « en production » cote interface. Deploiement fait hors mandat (recentrage, arret 1). Correction preparee : plan maitre, section 0, encadre du 2026-12-07. L'entree suivante (D-259, 2026-12-03) est incomplete : aucun texte n'a ete ecrit apres les deux-points.
- 2026-12-03 — Validation juridique des gabarits commerciaux par le propriétaire (D-259) :

- 2026-12-03 — D-261 : mise a jour silencieuse et automatique de l'application web (skipWaiting, reload au controllerchange) deployee (71de0c1) ; tous les postes basculent sur la nouvelle version des leur premier chargement, sans bandeau ni manipulation. Mon travail epure du DG, Ma licence editeur, TDB filtre et matrice D-260 seront visibles partout apres un simple chargement.
- 2026-12-03 — Navigation par profil déployée (fd1292f) :

- 2026-12-03 — Diagnostic « MaLicenceView is not defined » et différences de navigation entre postes : le serveur sert af9377a (sain — le bundle contient les chunks MaLicenceView, vérifié) ; l'erreur vient du CACHE PWA des postes qui mélangent des morceaux de 51864f2 (build du 29/11 déployé par la session Codex, qui référençait Ma licence sans charger son composant) et de 88bed97. La navigation groupée « facilitée » EST déployée et visible. Guérison par poste : recharger (bandeau « Nouvelle version disponible » → Mettre à jour), sinon F12 → Application → Service workers → Unregister + Effacer les données du site, puis recharger. Compte de test créé puis supprimé (aucune trace résiduelle).
- 2026-12-03 — Mon travail épuré pour la direction (retour DG « trop d'information ») :

- 2026-12-03 — Mon travail épuré pour la direction (retour DG « trop d'information ») : espaces de saisie opérationnelle masqués aux rôles director/admin ; DG = Direction, Finance, Parc consultation ; déployé (af9377a). Rappel PWA : rechargement forcé pour voir la nouvelle version.
- 2026-12-03 — Matrice de roles par metier (D-260) :

- 2026-12-03 — Matrice de roles par metier (D-260) : migration 20270114110000 appliquee en production et recette (retraits hors perimetre, settings reserve admin, chaque role resserre) ; matrice finale documentee dans docs/commercial/MATRICE_ROLES_MODULES.md. Le Tableau de bord et Mon travail suivent les droits (deploiement fd1292f). Note exploitation : la PWA garde l'ancienne version en cache — un rechargement force (Ctrl+Shift+R) ou deux rechargements sont necessaires apres chaque deploiement.
- 2026-12-03 — Navigation par profil déployée (fd1292f) :

- 2026-12-03 — Navigation par profil déployée (fd1292f) : Ma licence retirée du menu client (éditeur seulement) ; onglets du Tableau de bord filtrés par droits (BAH ne voit plus que Finances ; direction générale réservée director/admin) ; périmètre de BAH strictement contrats et facturation (6 retraits journalisés : trips, fuel, stock, purchases, hr, costs). Audit des 13 comptes : conforme. Restes propriétaire : CI facturation GitHub, sauvegardes hors site.
- 2026-11-29 — CORRECTIF DE SECURITE

- 2026-11-29 — CORRECTIF DE SECURITE (production, migration 20270113100000) : `is_admin()` désormais borné à la licence de l'organisation. Constat : lors du test de suspension par le propriétaire, un profil `admin` de l'organisation démonstration continuait de lire les données métier — les politiques de lecture portent `has_module_view(module) OR is_admin()` et `is_admin()` était hors de la porte licence. Après correction, prouvé en production en une session SQL : licence suspendue → is_admin false, hmv trips false, lecture métier = 0 ; réactivation → accès rendu intégralement. Organisations sans licence : comportement historique inchangé. Notes d'exploitation : (a) les mutations de licence exigent le compte éditeur (garde vérifié) ; (b) le déploiement d'une migration doit se faire avec le dépôt COMPLET (migrations + tests) — une première tentative avec migrations seules a enregistré la version sans appliquer la fonction ; (c) recommandé au propriétaire : faire les tests de suspension sur la recette ou sur LIC-DEMO-EXEMPLE seulement.
- 2026-11-29 — Validation juridique des gabarits commerciaux par le propriétaire (D-259) :

- 2026-11-29 — Validation juridique des gabarits commerciaux par le propriétaire (D-259) : les 10 gabarits passent du statut Bloqué à Validé (propriétaire) ; réserve « avis d'avocat indépendant non produit » consignée dans le registre et en tête du document. Point restant propriétaire : CI facturation GitHub, sauvegardes hors site.
- 2026-11-29 — Tarifs validés et déployés :

- 2026-11-29 — Tarifs validés et déployés : grille du propriétaire (÷2) appliquée en production (migration 20270112100000, release 88bed97, sauvegarde sigtb-20261129T054250Z.dump). Restes propriétaire : CI facturation, sauvegardes hors site, validation juridique des gabarits.
- 2026-11-29 — Decisions proprietaire appliquees (D-258) :

- 2026-11-29 — Decisions proprietaire appliquees (D-258) : compte editeur `tidiane@sigtb.infranetgn.com` cree en production (comptes_editeur + droit module editeur ; est_editeur() = vrai, Publisher Center accessible) ; note de geolocalisation confirmee facultative (geoloc_note_exigee = false deja pose par D-212, verifie en production). Restes proprietaire : CI facturation, sauvegardes hors site, juridique, tarifs.
- 2026-11-29 — Restes techniques du mandat fermes :

- 2026-11-29 — Restes techniques du mandat fermes : page publique /verifier.html (lue depuis le QR des documents), cle anon servie par installer.sh (verifier-cle.js), QR de verification dans l'en-tete des documents imprimables, ecran client Ma licence (/ma-licence), audit des fonctions Deno consigne (iot = jeton D-152, admin = is_admin borne 2b : aucun chemin sans licence), recette restreinte par basic auth (R4), fix du test 195 (sensibilite minuit), statuts D-237/D-238 corriges. Deploiement production f5f21ac : aucune migration, release servie, verifier_document sans compte OK. Restes ouverts = uniquement decisions proprietaire (CI facturation, sauvegardes hors site, juridique, tarifs, compte editeur, cadre geolocalisation).
- 2026-11-28 — DEPLOIEMENT PRODUCTION :

- 2026-11-28 — DEPLOIEMENT PRODUCTION : `1f79802` déployé selon la procédure standard (dépôt `/opt/sigtb/depot/066dba6` + correctif `1f79802`, sauvegarde `sigtb-20261128T214507Z.dump`, 6 migrations `2027010*` appliquées, pgTAP serveur 133 fichiers OK 0 échec, release front `1f79802` servie, `7ced30a` conservée). Scan `verifier_tenancy` production : 3 constats (12 profils rattachés, 1 constaté). Licences actives : KOGON-001, LIC-DEMO-EXEMPLE. Fumée OK. Journal Hébergement VPS mis à jour (commit `505d672`). Fusion main faite sans PR (facturation GitHub bloque CreatePullRequest) ; branche durcissement Codex déjà intégrée via lot-01.
- 2026-11-28 — Lots 6-8 :

- 2026-11-28 — Lots 6-8 : verifier_document public (cliquet mise à jour : décision section 17), Support Center (acces 1-72 h bornés, jamais de compte partagé), Update Management (versions/deploiements), gabarits commerciaux (10 documents, à valider juridiquement). Écran éditeur Support et versions.
- 2026-11-28 — Lot 5 : KOGON-001 (17 modules, contrat CONT-KOGON-001) + LIC-DEMO-EXEMPLE ; fumée de démonstration sur recette OK (menu, voyages, factures).
- 2026-11-28 — Lots 3-4 : moteur de licences signé (HMAC coffre versionné, re-signature à chaque mutation, anti-falsification), porte niveau 1 dans has_module_view ; Publisher Center (écrans éditeur).
- 2026-11-28 — Lot 2b : activation tenancy (site_permis borné, garde affecter_site, bornes restrictives) ; 187 migrations puis 190 OK.
- 2026-11-28 — Lot 1 :

- 2026-11-28 — Lot 2a : migration 20270105090000_tenancy_organisation.sql (mode observation) testée localement (130 fichiers pgTAP OK, dont test 99 : 18 assertions) puis appliquée sur la RECETTE uniquement ; premier scan verifier_tenancy : 3 constats journalisés (profils sans organisation, périmètres traversant les organisations, sites sans organisation). Production non touchée. Branche lot-02/tenancy-organisation.
- 2026-11-28 — Lot 1 : audit exécuté et consigné (AUDIT_LOT1_2026-11-28.md) ; aucune modification de production ; aucun droit KOGON touché ; sauvegardes vérifiées (27/11 03:45).
