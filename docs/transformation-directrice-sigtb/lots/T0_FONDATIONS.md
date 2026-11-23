# Lot T0. Fondations et corrections urgentes

Redige le 2026-11-23 (`date -u`) sur le depot `wt-transfo`, commit `2118f4f`. Sources : `33_PLAN_REFACTORISATION.md` (T0), `CORRECTIONS_URGENTES.md` (C-01 a C-09), docs 07, 14, 26, 31, 32. Aucun code ni migration n'a ete modifie pour produire ce document.

## Conventions communes a tous les lots

| Sujet | Regle |
|---|---|
| Horodatage des migrations | Maximum constate le 2026-11-23 : `20261207110000_fiches_decisions_proprietaire.sql` (129 fichiers). Tout horodatage propose dans `lots/` est strictement superieur. Il est revalide par `ls supabase/migrations \| sort \| tail -1` au moment de creer le fichier : si un autre lot a deja pris un horodatage plus grand, prendre le suivant (regle C-05, TD-10). Une migration ne modifie jamais une migration existante ; toute redefinition passe par `CREATE OR REPLACE` dans un nouveau fichier idempotent. |
| Numeros pgTAP | Maximum constate : `87_simulation.test.sql` (81 fichiers, trous 67 a 69, 73, 74, 79 laisses libres). Plages reservees : T0 88 a 91, T1 92 a 97, T2 98 a 105, T3 106 a 111, T4 112 a 113, T5 114 a 119, T6 120 a 121, T7 122 et suivants. Les trous historiques ne sont pas reutilises. |
| Estimation d'un ticket | S = 1 a 2 jours, M = 3 a 5 jours, L = 6 a 10 jours, pour un developpeur experimente, hors recette. Les totaux de lot sont donnes en fourchette. Cette echelle par ticket est distincte de l'echelle par lot du doc 33. |
| Etats | Six etats du bloc 1 (section 5). Un ticket termine est au mieux Fusionne ; Deploye exige l'accord du proprietaire (production reelle depuis D-190) ; Utilisable et Valide exigent comptes reels, donnees et PV. |
| Revue independante | Obligatoire avant fusion pour tout ticket marque RI (RLS, `SECURITY DEFINER`, argent, migration). D-085 l'a suspendue ; KD-02 propose sa reprise avant la premiere facture reelle. |
| Donnees | Aucun tarif, seuil, delai ni tolerance n'est fixe par un ticket : valeur "a parametrer" par l'ecran prevu, fournie par KOGON. |
| Routes | Les routes citees sont les cibles du doc 20 ; tant que T4 n'est pas livre, l'adresse actuelle (`#/...`) est indiquee entre parentheses. |

## 1. Objectif

Retirer, avant toute saisie reelle, les risques qui faussent la preuve (tests, ordre des migrations, restauration) ou la securite (fonctions exposees, separation des taches absente, ecrans sur sources abandonnees).

## 2. Perimetre et hors perimetre

| Perimetre | Hors perimetre |
|---|---|
| C-01 a C-09 de `CORRECTIONS_URGENTES.md` ; test pgTAP global de securite (doc 32 section 4) ; mise a jour des comptages perimes de `docs/SIGTB_QUALITY_GATE.md` et de `CLAUDE.md` (doc 32 decision 3) | Copie de sauvegarde hors serveur (KD-01 : cible a fournir, aucun ticket de code tant qu'elle manque) ; activation de `mfa_exige` (KD-17, toujours demander) ; archivage de la deuxieme vague de tables Bolt (KD-16, lot T2) ; reecriture des ecrans cartographiques (lot T4, carte commune) |

## 3. Decisions KOGON prealables

| Decision | Tickets concernes | Comportement par defaut si pas de reponse |
|---|---|---|
| KD-20 Paie | T0-07 | Retrait du menu, ecran conserve hors menu avec mention "non repris" ; aucune table touchee |
| KD-18 Objectifs de reprise | T0-10 | Mesure faite et consignee ; sans objectif valide, le resultat est publie sans verdict "conforme" |
| KD-02 Revues independantes | tous les tickets RI | Fusion apres CI locale verte ; facturation reelle bloquee par l'agent tant que la revue n'a pas eu lieu |
| Procedure du serveur partage (D-069, reponse 2) | T0-09 | Copie de `sigtb.caddy`, test de syntaxe, verification des autres sites, retour immediat au moindre ecart |
| Binome d'administrateurs (doc 14, PROPOSITION S-1, absente du registre KD) | T0-04 | Sans second administrateur, aucune tare ne peut plus etre validee : le dispatch exige une tare (D-120), donc J1 est bloque jusqu'a la nomination |

## 4. Tickets

### T0-01. Remettre le test unitaire de la recherche au vert (C-01)

| Champ | Contenu |
|---|---|
| Description | `npx vitest run` echoue (402/405) : la liste fermee attendue par `recherche.test.ts` ne contient pas les sept cles GPS remises au menu par D-147. Mettre a jour les attentes, sans changer le comportement de la recherche. |
| Fichiers | `src/components/Search/recherche.test.ts` ; lecture des cles : `src/components/Layout/menu.ts` (l. 40 `gps-tracking` et suivantes) |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Recherche globale (en-tete) |
| Droits | Sans objet |
| Acceptation | Given `main` a jour, When `npx vitest run`, Then 0 echec ; `bash scripts/ci-qualite.sh` vert ; aucune cle retiree de la liste existante |
| Tests | Le test lui-meme |
| Dependances | Aucune ; a fusionner en premier (debloque la CI locale de tous les autres tickets) |
| Estimation, risque | S ; nul |
| Retour arriere | Revert du commit |

### T0-02. Fermer la fonction de positions aleatoires (C-02, S3) RI

| Champ | Contenu |
|---|---|
| Description | `public.generate_random_position_in_zone(numeric, numeric, integer)` (base de reference l. 1084, droits l. 10715 a 10718) est executable par `anon` et `authenticated` sans appelant. Revoquer puis deplacer dans le schema `archive_bolt` (cree par D-071, `20261120120000_archive_tables_sans_politique.sql`). |
| Fichiers | Aucun (aucun appelant : verifier par `grep -rn generate_random_position_in_zone src supabase/functions android`) |
| SQL | `REVOKE EXECUTE ON FUNCTION public.generate_random_position_in_zone(numeric, numeric, integer) FROM PUBLIC, anon, authenticated` puis `ALTER FUNCTION ... SET SCHEMA archive_bolt`, chaque instruction gardee par un test d'existence (idempotent) |
| Migration | `20261208090000_t0_fermeture_fonctions_heritees.sql` (partagee avec T0-03) |
| Ecrans, routes | Aucun |
| Droits | Plus aucun role applicatif n'execute la fonction |
| Acceptation | Fonction absente de `public` ; aucun droit `anon` ni `authenticated` sur la fonction archivee ; rejeu complet vert |
| Tests | pgTAP `88_t0_fonctions_heritees.test.sql` |
| Dependances | T0-01 |
| Estimation, risque | S ; faible (aucun appelant) |
| Retour arriere | Migration inverse : `SET SCHEMA public` puis `GRANT` d'origine (aucune donnee en jeu) |

### T0-03. Durcir `log_user_activity` (C-03, S-6) RI

| Champ | Contenu |
|---|---|
| Description | `public.log_user_activity(text, jsonb)` (base de reference l. 1174) est `SECURITY DEFINER` sans `search_path`, executable par `anon` (l. 10756), auteur falsifiable. Seul appelant : `src/components/Settings/UserModal.tsx` (l. 238 et 267). Fixer `search_path = ''`, qualifier la table cible, forcer l'auteur a `auth.uid()`, revoquer `PUBLIC` et `anon`. |
| Fichiers | `src/components/Settings/UserModal.tsx` (aucun changement si la signature est conservee) |
| SQL | `CREATE OR REPLACE FUNCTION public.log_user_activity(p_action text, p_details jsonb DEFAULT '{}'::jsonb) ... SECURITY DEFINER SET search_path = ''` ; `REVOKE EXECUTE ... FROM PUBLIC, anon` |
| Migration | `20261208090000_t0_fermeture_fonctions_heritees.sql` |
| Ecrans, routes | `/admin/utilisateurs` (actuel `AdminSettingsView`, onglet `users`) |
| Droits | `authenticated` seulement |
| Acceptation | `proconfig` contient `search_path=""` ; appel par `anon` refuse ; la ligne ecrite porte l'auteur de la session quelle que soit la valeur transmise |
| Tests | pgTAP 88 (meme fichier) |
| Dependances | T0-01 |
| Estimation, risque | S ; faible |
| Retour arriere | Reappliquer la definition de la base de reference dans une migration inverse |

### T0-04. Separation des taches sur la tare (C-04) RI

| Champ | Contenu |
|---|---|
| Description | `public.valider_tare(uuid, text)` (`20261120000000_tare_reference.sql` l. 159) n'exige que `is_admin()` et ne compare pas `tare_references.propose_par` (l. 31) a l'appelant. Ajouter le refus "validateur = proposant" (code `42501`, message explicite), et appliquer `public.separation_violee(uuid, text, text, timestamptz)` pour couvrir la delegation (D-082). |
| Fichiers | `src/components/Vehicles/TareEngin.tsx` (l. 85 : afficher le message serveur, masquer le bouton si l'utilisateur est le proposant) |
| SQL | `CREATE OR REPLACE FUNCTION public.valider_tare(p_reference uuid, p_motif text DEFAULT NULL)` ; tables `tare_references`, `journal_tare` |
| Migration | `20261208100000_t0_separation_tare.sql` |
| Ecrans, routes | `/flotte/engins/:id?onglet=tare` (actuel `#/vehicles/<id>`) |
| Droits | Validation : administrateur different du proposant et non delegue du proposant |
| Acceptation | Given une tare proposee par l'admin A, When A appelle `valider_tare`, Then refus `42501` ; When l'admin B appelle, Then statut `validee`, `valide_par` = B, ligne dans `journal_tare` |
| Tests | pgTAP `89_t0_separation_tare.test.sql` (refus meme personne, refus delegue, succes autre personne) ; E2E `e2e/flotte.spec.ts` : bouton masque pour le proposant |
| Dependances | T0-01 ; binome d'administrateurs |
| Estimation, risque | S ; risque d'organisation (7 comptes reels, D-190) |
| Retour arriere | Reappliquer la definition de `20261120000000` dans une migration inverse |

### T0-05. Controle d'ordre des migrations (C-05, R-ARCH-1)

| Champ | Contenu |
|---|---|
| Description | `deploy/vps/appliquer-migrations.sh` (l. 34 a 45) applique tout fichier non enregistre quel que soit son rang. Ajouter : (1) avant toute application, refus d'un fichier non applique dont la version est inferieure a la plus grande version deja enregistree dans `supabase_migrations.schema_migrations` ; (2) le meme controle dans `scripts/ci-qualite.sh` contre `main`. |
| Fichiers | `deploy/vps/appliquer-migrations.sh`, `scripts/ci-qualite.sh` |
| SQL | Lecture de `supabase_migrations.schema_migrations` |
| Migration | Aucune |
| Ecrans, routes | Aucun |
| Droits | Exploitation |
| Acceptation | Given une branche qui ajoute `20261201000000_x.sql`, When `ci-qualite.sh`, Then echec citant le fichier ; Given une base dont le maximum est M, When un fichier de version inferieure a M n'est pas applique, Then le script s'arrete sans rien appliquer |
| Tests | Cas factice joue dans le conteneur du rejeu (`scripts/rejeu-migrations.sh`), resultat dans `test-results/ci-locale.txt` |
| Dependances | Aucune |
| Estimation, risque | S ; verifier une fois, en lecture, que l'ordre enregistre en production est croissant |
| Retour arriere | Revert du script (release precedente conservee) |

### T0-06. Ecrans sur sources GPS abandonnees (C-06, R-02)

| Champ | Contenu |
|---|---|
| Description | `DashboardView.tsx` (l. 198) et `IoT/IoTDashboardView.tsx` lisent `vehicle_tracking` / `iot_gps_readings`, non alimentees depuis D-156. Rebrancher le tableau de bord sur `v_dernieres_positions` (age et fraicheur affiches, regle 5) ; "sans donnees" si vide. `IoTDashboardView` reste hors menu avec bandeau "plus tard". Les fichiers morts `Tracking/LiveMapView.tsx` et `Tracking/VehicleDetailModal.tsx` sont traites en T2-17. |
| Fichiers | `src/components/Dashboard/DashboardView.tsx`, `src/components/Dashboard/CarteFlotte.tsx` (utiliser `urlTuiles` comme les autres ecrans, doc 29), `src/components/IoT/IoTDashboardView.tsx` |
| SQL | Lecture `public.v_dernieres_positions` (`20261203090000_positions_gps.sql`) |
| Migration | Aucune |
| Ecrans, routes | `/tableau-de-bord` (actuel `#/dashboard`) |
| Droits | Lecture des positions : admin, director, operations_manager (D-156) ; les autres profils ne voient aucune position |
| Acceptation | `grep -rln "vehicle_tracking\|iot_gps_readings" src --include=*.tsx` ne renvoie que les deux fichiers morts ; une position ancienne est affichee "ancienne" avec son heure de capture |
| Tests | E2E `e2e/tableau-de-bord.spec.ts` : base vide = "sans donnees" ; position ancienne = badge ancienne |
| Dependances | T0-01 |
| Estimation, risque | M ; faible |
| Retour arriere | Revert |

### T0-07. Retirer l'ecran paie du menu (C-07, R-06, KD-20)

| Champ | Contenu |
|---|---|
| Description | `menu.ts` l. 133 expose `hr-payroll` "Paie (non reprise)" sur une fonction retiree, avec ecritures directes `payroll_records` (`HR/PayrollModal.tsx` l. 133, 153, 164). Retirer l'entree ; l'adresse reste joignable avec bandeau "non repris" et sans bouton d'ecriture. |
| Fichiers | `src/components/Layout/menu.ts`, `src/components/HR/PayrollView.tsx`, `src/components/HR/PayrollModal.tsx` |
| SQL | Aucun (`payroll_records` non touchee) |
| Migration | Aucune |
| Ecrans, routes | `/rh-hse/paie` (actuel `#/hr-payroll`) |
| Droits | `hr` lecture |
| Acceptation | Entree absente du menu pour tout role ; acces direct : bandeau, aucun `insert` ni `update` declenchable |
| Tests | E2E : menu sans "Paie" ; acces direct affiche le bandeau |
| Dependances | T0-01 ; KD-20 |
| Estimation, risque | S ; nul |
| Retour arriere | Revert |

### T0-08. Retrait de `geofence-monitor` (C-09 partie 1, S-8, Q7)

| Champ | Contenu |
|---|---|
| Description | `supabase/functions/geofence-monitor/index.ts` tourne en `service_role` sans controle d'appelant (l. 73) et repond 410. Retirer la fonction par decision consignee (D-191 ou suivante) ; a defaut, controler le jeton appelant. |
| Fichiers | `supabase/functions/geofence-monitor/` ; `deploy/vps/docker-compose.yml` si la fonction y est referencee |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Aucun |
| Droits | Sans objet |
| Acceptation | Appel sur la pile de recette : 404, ou 401 sans jeton valide |
| Tests | Verification consignee au journal VPS |
| Dependances | Aucune |
| Estimation, risque | S ; nul |
| Retour arriere | Release precedente |

### T0-09. En-tete CSP et journal des refus d'appareil (C-09 partie 2, S-5, S-7) RI

| Champ | Contenu |
|---|---|
| Description | (1) Ajouter `Content-Security-Policy` stricte (`default-src 'self'`, source des tuiles autorisee, `connect-src` vers l'API du site) dans le bloc `header` de `deploy/vps/sigtb.caddy`, selon la procedure du serveur partage. (2) Journaliser les refus des RPC appelees avec `X-SIGTB-Jeton` et poser une limite par appareil, dont la fenetre et le plafond sont a parametrer (sans parametre : aucun plafond, refus journalises seulement). |
| Fichiers | `deploy/vps/sigtb.caddy` |
| SQL | Table A CREER `appareils_refus` (appareil, rpc, motif, recu_le ; RLS active, lecture admin, ecriture par les fonctions d'appareil seules) ; `CREATE OR REPLACE` de `appareil_envoyer_positions` et `appareil_synchroniser` ; parametres dans `settings` |
| Migration | `20261208110000_t0_journal_refus_appareils.sql` |
| Ecrans, routes | `/flotte/appareils/:id` (onglet diagnostic : derniers refus) |
| Droits | Lecture des refus : admin |
| Acceptation | `caddy validate` OK avant rechargement ; les autres sites repondent comme avant ; aucun message CSP en console sur les parcours J1 ; un jeton invalide cree une ligne de refus |
| Tests | pgTAP `90_t0_refus_appareils.test.sql` ; E2E existants rejoues avec ecoute de la console |
| Dependances | T0-01 |
| Estimation, risque | M ; risque eleve sur le serveur partage (procedure D-069 obligatoire) |
| Retour arriere | Copie de `sigtb.caddy` restauree et rechargee ; migration inverse reappliquant les definitions de `20261203090000_positions_gps.sql` et `20261203110000_evenements_terrain.sql` ; la table reste (additive) |

### T0-10. Rejeu complet et restauration mesuree (C-08)

| Champ | Contenu |
|---|---|
| Description | Le dernier rejeu consigne date de 125 migrations ; la restauration n'a pas ete refaite apres PostGIS. Rejouer toutes les migrations et les 81 fichiers pgTAP (plus ceux de T0) dans le conteneur jetable (`scripts/rejeu-migrations.sh`), puis restaurer un dump de production sur instance vierge (`deploy/vps/tester-restauration.sh`) et mesurer la duree. |
| Fichiers | Aucun changement attendu ; consignation dans `docs/SIGTB_TEST_STRATEGY.md` et le journal de `docs/SIGTB_2.0_HEBERGEMENT_VPS.md` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Aucun |
| Droits | Exploitation |
| Acceptation | Rejeu : 0 echec, nombre de migrations et d'assertions consigne ; restauration : empreintes des droits identiques, duree consignee et comparee a KD-18 si decidee |
| Tests | Ceux du rejeu |
| Dependances | T0-02, T0-03, T0-04, T0-09 fusionnes |
| Estimation, risque | S ; le dump contient des donnees reelles et ne quitte pas le serveur |
| Retour arriere | Sans objet (lecture) |

### T0-11. Test pgTAP global de securite (doc 32 section 4, S-10) RI

| Champ | Contenu |
|---|---|
| Description | Fichier permanent qui echoue si : une fonction `SECURITY DEFINER` de `public` n'a pas de `search_path` fixe ; une fonction de `public` est executable par `anon` hors liste blanche explicite (fonctions d'appareil a jeton, D-153, D-159) ; une table de `public` a RLS desactivee ou active sans politique (reprend l'assertion du test 57) ; une politique d'ecriture `USING (true)` existe. |
| Fichiers | `scripts/ci-locale.sh` (test bloquant) |
| SQL | Lecture de `pg_proc`, `pg_policies`, `pg_class` |
| Migration | `20261208120000_t0_revocations_complementaires.sql`, seulement si le test revele des fonctions heritees executables (liste constatee au rejeu, jamais supposee) |
| Ecrans, routes | Aucun |
| Droits | Sans objet |
| Acceptation | Test vert au rejeu ; chaque entree de la liste blanche `anon` justifiee par une decision citee |
| Tests | pgTAP `91_securite_globale.test.sql` |
| Dependances | T0-02, T0-03 |
| Estimation, risque | M ; decouverte possible de nombreuses fonctions Bolt executables (960 fonctions creees) : revocation, jamais suppression |
| Retour arriere | Retirer le caractere bloquant ; migration inverse de `GRANT` si une revocation casse un ecran (constat E2E) |

### T0-12. Porte qualite et etat connu a jour (doc 32 decision 3, R-19)

| Champ | Contenu |
|---|---|
| Description | `docs/SIGTB_QUALITY_GATE.md` affiche 37 / 165 alors que `.github/ci-baseline.env` porte `TSC_BASELINE=0` et `LINT_WARN_BASELINE=41`. Mettre a jour les comptages (unitaires, E2E, pgTAP, migrations) dans la porte qualite et l'etat connu de `CLAUDE.md`, par erratum date (D-070) ; erratum D-152 a D-180 dans le registre (Q5) ; commentaire de `menu.ts` l. 22 a 26 (Q6). |
| Fichiers | `docs/SIGTB_QUALITY_GATE.md`, `CLAUDE.md`, `docs/SIGTB_2.0_DECISIONS.md`, `src/components/Layout/menu.ts` |
| SQL | Aucun |
| Migration | Aucune |
| Ecrans, routes | Aucun |
| Droits | Sans objet |
| Acceptation | Chaque chiffre cite la commande qui le produit ; erratum date et visible |
| Tests | Aucun |
| Dependances | T0-10 |
| Estimation, risque | S ; nul |
| Retour arriere | Revert |

## 5. Ordre et dependances

```mermaid
flowchart LR
  A[T0-01 test vert] --> B[T0-02]
  A --> C[T0-03]
  A --> D[T0-04]
  A --> E[T0-06]
  A --> F[T0-07]
  A --> G[T0-09]
  B --> H[T0-11 securite globale]
  C --> H
  B --> I[T0-10 rejeu et restauration]
  C --> I
  D --> I
  G --> I
  I --> J[T0-12 docs]
  K[T0-05 ordre des migrations]
  L[T0-08 geofence-monitor]
```

## 6. Synthese

| Tickets | Estimation | Migrations proposees | pgTAP |
|---|---|---|---|
| 12 (S x 9, M x 3) | 18 a 33 jours | `20261208090000`, `20261208100000`, `20261208110000`, `20261208120000` (conditionnelle) | 88 a 91 |

## 7. Definition de termine du lot

1. Les 12 tickets sont Fusionnes, CI locale verte (`npm run ci:locale`, rapport joint), tickets RI relus par un agent distinct (ou motif consigne si KD-02 non tranchee).
2. Rejeu complet et restauration consignes avec durees (T0-10).
3. Test 91 bloquant dans la CI locale ; controle d'ordre des migrations actif (T0-05).
4. Aucun ecran du menu ne lit `vehicle_tracking` ni `iot_gps_readings`, aucun n'ecrit `payroll_records`.
5. Deploiement seulement apres accord du proprietaire, sauvegarde verifiee, pgTAP verts sur le serveur, release precedente conservee, controle apres deploiement.
