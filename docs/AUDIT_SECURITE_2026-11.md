# Audit initial de sécurisation SIGTB

Date de relevé : 2026-11-27. Périmètre : dépôt local et artefacts de build; aucun accès de production ni test d'intrusion n'a été effectué. Les statuts ci-dessous décrivent uniquement les preuves citées.

## Cartographie et frontières de confiance

| Zone | Composants observés | Frontière / donnée sensible | Preuve disponible |
|---|---|---|---|
| Navigateur | React/Vite, Supabase JS, IndexedDB/service worker | Le navigateur est non fiable; seules l'URL et la clé anon peuvent y être exposées | `.env.example`, `vite.config.ts`, `src/lib/precacheSw.ts` |
| API | Supabase REST/Auth et fonctions Edge | JWT utilisateur ou clé d'appareil; fonctions privilégiées doivent revalider l'appelant | `deploy/vps/sigtb.caddy`, `supabase/functions/iot-ingestion/index.ts`, `supabase/functions/document-pdf/index.ts` |
| Données | PostgreSQL/RLS, Storage privé | Paie, finance, données personnelles, preuves documentaires | Migrations `supabase/migrations/`, fonction PDF D-177 |
| Entrée IoT | Boîtiers via `/functions/v1/iot-ingestion` | Secret de boîtier et télémétrie; Caddy limite le corps à 1 Mo | `deploy/vps/sigtb.caddy`, Edge Function |
| Infrastructure | VPS, Docker Compose, Caddy | Secrets d'environnement, volumes DB/Storage, sauvegardes | `deploy/vps/`, `docs/guides/guide-deploiement-sauvegarde-restauration.md` |
| Chaîne logicielle | Git, npm lockfile, GitHub Actions | Dépendances, artefacts et droits de publication | `.github/workflows/ci.yml`, `package-lock.json` |

## Registre des risques

| ID | Gravité | Constat et preuve | Mesure / prochaine action | Statut et risque résiduel |
|---|---|---|---|---|
| SEC-01 | Haute | L'audit npm initial identifiait `ws@8.18.3` via `@supabase/realtime-js`; `npm audit --omit=dev` retournait une vulnérabilité élevée. | Correctifs non majeurs du lockfile; CI contrôle maintenant `npm audit --audit-level=high`. | Corrigé localement; audit production 0 vulnérabilité. Non intégré/déployé; vérifier CI distante. |
| SEC-02 | Haute | L'audit npm initial trouvait des vulnérabilités dans `ws`, Vite/esbuild, le CLI Supabase et Vitest/tinypool. Les mises à jour compatibles ont fait passer les racines de build à Vite 6.4.6, le CLI à 2.122.1 et Vitest à 4.1.12 (compatible Node 20). | Maintenir `npm audit` dans la CI; réévaluer les advisories à chaque mise à jour. | Corrigé localement : `npm audit` retourne 0 vulnérabilité; non encore intégré/déployé. |
| SEC-03a | Faible | Caddy avait HSTS, `nosniff`, anti-cadrage et referrer, mais aucune `Permissions-Policy`. | Caddy versionne `camera=(self)` pour le scanner et refuse microphone/géolocalisation navigateur. | Syntaxe validée par `caddy validate` dans Docker; effet production non vérifié. |
| SEC-03 | Moyenne | `vite.config.ts` ne rendait pas explicite la politique de source maps; Caddy retourne 404 pour `*.map`. | `build.sourcemap=false`; build effectué, aucun `.map` sous `dist`, `dist/sw.js` présent. | Vérifié localement; contrôle Caddy de production non rejoué. |
| SEC-04 | Moyenne | `iot-ingestion` émet `Access-Control-Allow-Origin: *`; l'API s'authentifie par `X-Device-Id`/`X-Api-Key`. | Inventorier les clients d'ingestion et décider si CORS peut être supprimé/resserré; ajouter tests OPTIONS et origine. | Ouvert; CORS n'est pas une authentification, mais autorise les appels navigateur de toute origine. |
| SEC-05 | Haute | Les documents de sécurité historiques décrivent à certains endroits les clés IoT comme stockées en clair, tandis que les commentaires de l'Edge Function indiquent un hachage/rotation par `appareil_authentifier`. | Vérifier la migration effectivement présente et l'état du schéma distant; planifier rotation des secrets sans exposer les valeurs. | Inconnu en production; aucune attestation de rotation ou de révocation n'a été obtenue. |
| SEC-06 | Haute | Caddy versionné ajoute HSTS, `nosniff`, `DENY`, limite les routes publiques et borne les corps; aucune preuve de lecture de la configuration active du serveur dans cet audit. | Comparer le fichier versionné à la configuration active, vérifier TLS, pare-feu, MFA administrateur, sauvegardes chiffrées et restauration. | Documenté/local seulement; configuration et résilience réelles non vérifiées. |
| SEC-07 | Haute | La CI versionnée exécute typecheck/lint/tests/build et `npm audit --audit-level=high` sur toutes les dépendances; pas de preuve consultée de protection de branche, revue obligatoire, signature/SBOM ou scan secrets. | Vérifier les règles GitHub et ajouter progressivement secret scanning et provenance d'artefact. | Audit de dépendances localement validé; règles et exécution distante à confirmer. |
| SEC-08 | Haute | Des documents annoncent des journaux append-only métier; l'export vers stockage séparé, intégrité externe, rétention et alertes ne sont pas démontrés. | Définir journal central, séparation d'accès, rétention et surveillance des événements sensibles. | Non vérifié; un administrateur BD pourrait potentiellement altérer les journaux locaux. |
| SEC-09 | Haute | MFA et séparation des tâches administrateur/opérations/finance non prouvées par les fichiers consultés ni par une recette. | Vérifier paramètres Auth, rôles effectifs et scénarios d'accès (paie, droits, IoT) dans un environnement isolé. | Non vérifié. |
| SEC-10 | Haute | Le prompt exige audits ASVS/MASVS, tests de pénétration, restauration et réponse aux incidents; aucune preuve de ces exercices n'a été collectée. | Planifier tests autorisés et consigner périmètre, résultats, preuves et corrections. | Non effectué. |

## Menaces et priorités

Acteurs considérés : attaquant Internet, détenteur d'un compte volé, utilisateur interne malveillant, administrateur privilégié, prestataire CI/hébergement, boîtier compromis et appareil de terrain perdu. Actifs : secrets d'accès, paie, montants/factures, tonnage/tickets, coordonnées GPS, documents signés, base et artefacts de livraison.

Ordre recommandé : (1) prouver protections d'accès/MFA et séparation des rôles; (2) vérifier/faire tourner les clés IoT et limiter abus/rejeu; (3) vérifier l'isolation des sauvegardes et restaurer en exercice; (4) protéger journaux/artefacts CI et surveiller exports et changements d'accès; (5) resserrer CORS IoT après validation du contrat client; (6) exécuter les tests d'intrusion et restauration autorisés.

## Preuves de validation disponibles

- `npm audit` et `npm audit --audit-level=high` : 0 vulnérabilité après mises à jour locales.
- Versions vérifiées : Supabase CLI 2.122.1, Vite 6.4.6, Vitest 4.1.12; typecheck, lint, 755 unitaires (2 todo) et build réussis.
- `npm test -- --run` : 106 fichiers, 755 réussis, 2 todo.
- `npm run build` : réussi; politique `sourcemap: false`; contrôle manuel de `dist` : aucun `.map`, `sw.js` présent.
- E2E ciblés après les mises à jour d'outillage : 10/13 passent; les mêmes 3 échecs (`fiches.spec.ts`, `hors-ligne.spec.ts`, `routes.spec.ts`) ont été reproduits sur le parent `e372d17`, donc préexistants. CI distante, intégration, configuration de production, exercice de restauration et recette métier : non vérifiés.

Ce rapport est une première photographie, pas une certification ni un audit exhaustif. Les changements associés demeurent locaux jusqu'à revue, intégration et déploiement séparés.
