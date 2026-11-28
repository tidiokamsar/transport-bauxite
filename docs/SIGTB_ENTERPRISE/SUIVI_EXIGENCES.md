# SIGTB ENTERPRISE — SUIVI DES EXIGENCES (mis à jour au 2026-11-28)

Statuts : À auditer · À réaliser · En cours · Implémenté · Testé · Validé · Bloqué. Règle : jamais « Validé » sans preuve datée.

| Exigence (partie du mandat) | Statut | Preuve / reste à faire |
|---|---|---|
| I. Vision, ne pas reconstruire | Implémenté | Le programme travaille sur le code existant ; aucun refonte |
| II.3-4 Audit complet + livrables | **Testé** | docs/SIGTB_ENTERPRISE/AUDIT_LOT1_2026-11-28.md (faits mesurés en prod et dans le code) |
| III.5-6 Migration KOGON sans perte | À réaliser | Séquence 5.4 prête ; rien appliqué |
| IV.6 Publisher Center | À réaliser | Lot 3 |
| IV.7 Administration client autonome | Implémenté (socle) | Écran Administration existant (comptes, droits par utilisateur et module, périmètres, référentiels) |
| V.8 Moteur de licences | À réaliser | Lot 4 ; aucune table licence en prod (vérifié) |
| V.8.2 Signature cryptographique | À réaliser | Lot 4 (Ed25519, clé privée en coffre serveur) |
| V.8.3 Cache + période de grâce | À réaliser | Lot 4 (configurable) |
| VI.9 Formules (DEMO→DEDICATED) | À réaliser | Lot 4 ; périmètres à décider par le propriétaire |
| VI.10 Catalogue modules | **En cours** | Cartographie faite (audit §3) ; codes stables et dépendances à consigner |
| VII.11 Autorisation 3 niveaux | Implémenté (niveaux 2-3) / À réaliser (niveau 1) | has_module_view + RLS existants ; contrôle licence à ajouter serveur |
| VIII.12 Isolation multi-entreprises | **En cours** | Lot 2a fait : ancre `profiles.organisation_id` + journal_tenancy append-only + `verifier_tenancy()` en MODE OBSERVATION (migration 20270105090000, 18 assertions pgTAP, déployée sur la recette, 3 constats journalisés) ; activation des policies bornées = Lot 2b après période d'observation |
| IX.13 Protection PI | Implémenté (base) / À réaliser (durcissement) | Dépôt privé, sourcemaps off, SaaS sans distribution backend ; branche Codex à fusionner |
| IX.14 Protection mobile | Implémenté (base) | Keystore externe, pas de secret dans l'APK, jetons par appareil |
| X.15 Journal anti-falsification | Implémenté (métier) / À réaliser (infrastructure) | Journaux append-only métier ; export vers stockage séparé à faire |
| X.16 Corrections contrôlées | Implémenté | Correction = nouvel événement motivé (règle produit) |
| X.17 Vérification documents | Implémenté (base) | SHA-256, numérotation sans trou ; QR/service officiel à ajouter |
| XI.18-21 Sécurité, surveillance, sauvegardes | Partiel | MFA prévu (D-040), sauvegardes quotidiennes vérifiées ; centre de sécurité et copies hors site à faire |
| XII.22 Update Management Center | À réaliser | Lot 7 (versions minimales d'app existent déjà côté mobile, D-210/D-221) |
| XIII.23 Support Center | À réaliser | Lot 7 (accès temporaires journalisés, jamais de compte partagé) |
| XIV.24 Modèle de données et API | En cours | Inventaire fait ; conventions Lot 2 respectées (migrations additives, SECURITY DEFINER search_path vide, journaux append-only) |
| XV.25-27 Tests | À réaliser (nouveaux) | pgTAP de séparation inter-clients, OWASP ASVS/MASVS ; CI bloquée (facturation) |
| XVI.28 Contrats commerciaux | **Bloqué** | Validation juridique au droit guinéen (propriétaire) |
| XVII.29-31 Ordre des lots, rapport, suivi | En cours | Ce tableau + audit ; Lots 2-8 planifiés |
| CI/CD | **Bloqué** | Compte GitHub verrouillé (facturation) — action propriétaire |

## Journal des travaux

- 2026-11-28 — Lot 2a : migration 20270105090000_tenancy_organisation.sql (mode observation) testée localement (130 fichiers pgTAP OK, dont test 99 : 18 assertions) puis appliquée sur la RECETTE uniquement ; premier scan verifier_tenancy : 3 constats journalisés (profils sans organisation, périmètres traversant les organisations, sites sans organisation). Production non touchée. Branche lot-02/tenancy-organisation.
- 2026-11-28 — Lot 1 : audit exécuté et consigné (AUDIT_LOT1_2026-11-28.md) ; aucune modification de production ; aucun droit KOGON touché ; sauvegardes vérifiées (27/11 03:45).
