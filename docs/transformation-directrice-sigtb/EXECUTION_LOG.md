# Journal d'execution

Une ligne par action significative ; dates par `date -u`.

| Date (UTC) | Lot / ticket | Action | Resultat |
|---|---|---|---|
| 2026-11-23 | - | Mandat de transformation autonome recu ; branche `transfo/t0-fondations` creee depuis `8cd7c65` | - |
| 2026-11-23 | T0-01 | Attentes du test des reglages mises a jour (10 cles GPS ajoutees par D-156 a D-158) | vitest 69/69 fichiers, 403 tests verts |
| 2026-11-23 | T0-02, T0-03 | Migration `20261208090000` : fonction de positions aleatoires revoquee et archivee ; `log_user_activity` a chemin fige et session obligatoire | rejeu 131/131 |
| 2026-11-23 | T0-04 | Migration `20261208100000` : `valider_tare` refuse le proposant, son delegant et son delegue | rejeu 131/131 |
| 2026-11-23 | T0-11 | Mesure sur base rejouee : 630 fonctions SECURITY DEFINER dont 2 sans `search_path` ; 98 fonctions executables par `anon` dont 26 SECURITY DEFINER ; 0 table sans RLS ; 0 table RLS sans politique ; 0 politique d'ecriture ouverte | constat |
| 2026-11-23 | T0-11 | Migration `20261208110000` : revocation `anon` hors liste blanche (fonctions d'appareil a jeton, gardes du stockage), droits `authenticated` rendus explicites ; `search_path` des 2 fonctions ; test permanent 91 | rejeu 132/132 migrations |
| 2026-11-23 | T0 | Rejeu avec tests : echec en cascade a partir du test 50 (sortie vide : conteneur probablement indisponible) ; meme symptome qu'au premier passage du 2026-11-23 matin ; diagnostic en cours | a diagnostiquer |
| 2026-11-23 | T0-06 | Tableau de bord rebranche sur `v_dernieres_positions` ; position ancienne grisee et annoncee ; fond de carte par `urlTuiles` | typecheck 0, lint 0 erreur |
| 2026-11-23 | T0-07 | Paie retiree du menu, ecran remplace par un bandeau "non repris", `PayrollModal` et `PayrollDetailsModal` supprimees | lint 41 vers 28 avertissements, baseline abaissee a 28 |
| 2026-11-23 | T0-05 | `scripts/controle-ordre-migrations.sh` + arret dans `deploy/vps/appliquer-migrations.sh` + branche dans `ci-qualite.sh` | cas factice refuse, cas reel conforme |
| 2026-11-23 | T0-08 | `supabase/functions/geofence-monitor` retire (jamais deploye, `installer.sh`) | - |
| 2026-11-23 | T0 | Relecture independante : aucun bloquant ; corrige : droit `anon` par defaut du schema `public` retire, controle d'ordre etendu (index, renommages, clone superficiel), date affichee pour une position non du jour, position non qualifiee distinguee, libelle "aucune position visible avec vos droits", `service_role` retire de la fonction archivee, test 89 avec message et chemin de delegation | rejeu 132/132, pgTAP 84 fichiers verts, vitest 403, e2e flotte et tableau de bord verts |
| 2026-11-23 | T0 | Ecart : retrait global du droit PUBLIC par defaut essaye puis abandonne (cassait les extensions, dont pgTAP, et toucherait les schemas de la pile Supabase) ; le test 91 bloque les oublis au rejeu | consigne |
| 2026-11-23 | T0 | Constat D-064 confirme par le test 89 : un administrateur delegue valide en son nom propre ; seul le proposant est exclu | consigne |
| 2026-11-23 | T0 | PR #181 fusionnee (`ed0a068`), non deployee | - |
| 2026-11-23 | T1-01, T1-02 | Migration `20261209090000` : source unique du tonnage, pesee d'arrivee et tonnage accepte comme niveaux provisoires, vues de realisation et indicateur realignes ; test 92 | 10 assertions |
| 2026-11-23 | T1-08 | Migration `20261209130000` : facture CBG ventilee par version du contrat a la date du voyage ; test 94 | 9 assertions |
| 2026-11-23 | T1-09, T1-11 | Migration `20261209140000` : controle loueur ventile par version, heures productives, tolerance validee par le serveur (0 a 100) ; test 95 ; tests 19 et 21 ajustes | 12 assertions |
| 2026-11-23 | T1-03 | `src/lib/tonnage.ts`, `tonnageVue.ts` : tableau de bord et liste des voyages lisent `v_tonnage_voyages` | vitest 407, e2e tableau de bord et voyages verts |
| 2026-11-23 | T1 | Relecture independante (argent) : aucun bloquant ; corrige : segment sans version sans activite compte 0, reglage de tolerance valide par le serveur, tonnage accepte en tete des provisoires, constat km corrige, libelles ; tests completes | rejeu 135/135, pgTAP 87 fichiers verts |
| 2026-11-23 | T1 | PR #182 fusionnee (`0632185`), non deployee | - |
| 2026-11-23 | Correctif facture CBG | Defaut anterieur (revue) : le tonnage total etait applique a chaque tarif a la tonne de la version. Migration `20261209150000` : un tarif par voyage (engin, sinon general unique), refus si ambiguite ou absence de tarif ; test 96 ; relecture independante (correctif : deux tarifs d'un meme engin refuses, libelle avec immatriculation) | rejeu 136/136, pgTAP 88 fichiers verts |
| 2026-11-23 | T1-05, T1-06, T1-13, T1-14 | Clos sans code : garde unique du ticket deja en place (KD-04 revise) ; cloture du shift au Dispatch et releves par rotation conserves par D-180 | consigne dans `DECISIONS.md` |
| 2026-11-23 | Correctif facture | PR #183 fusionnee, non deployee | - |
| 2026-11-23 | T2 (performance) | Tableau de bord et carte Leaflet en chargement differe | bundle initial 613,56 kB vers 407,97 kB (gzip 182,72 vers 120,68 kB, `vite build`) ; 13 e2e verts |
| 2026-11-23 | T0 a T6 | Livraisons paralleles par agents (worktrees), revues independantes : PR #185, #186, #187, #188, #189, #190 fusionnees ; conflits de fusion resolus (baseline, ecran Mes validations) ; ordre des migrations respecte (#188 avant #187) | rejeu 150 migrations, 98 fichiers pgTAP verts |
| 2026-11-23 | D-199 | Erratum : site d'exploitation Sangaredi (pas Nimba), signale par le proprietaire | CLAUDE.md et registre des decisions |
| 2026-11-23 | T5, T2 suite | PR #192 (D-197) et #193 (D-200) fusionnees apres revues independantes (disponibilite masquee sans droit maintenance, nature du contrat dans les couts, levee de mfa_exige en aal2) | rejeu 158 migrations, 105 fichiers pgTAP |
| 2026-11-23 | Deploiement | `820c13a` en production sur autorisation du proprietaire | pgTAP serveur vert, REST 401, base non redemarree, RESTAURATION IDENTIQUE |
| 2026-11-23 | T4 | PR #195 (charte) et #196 (routes, pages, Mon travail) fusionnees ; deploiement `7dc90b2` | pgTAP serveur vert, REST 401, nouvelles adresses 200 |
| 2026-11-23 | T3, T4, T6 restes, plans de site, APK | PR #198 a #202 fusionnees ; deploiement `0932023` | rejeu 160 migrations et 108 fichiers pgTAP ; e2e 191/192 (echec instable, 3/3 en isole) ; restauration IDENTIQUE |
| 2026-11-23 | Tests pgTAP | 65 et 87 rendus independants des donnees reelles (premier engin reel KG001) | verts sur le serveur et en rejeu |
| 2026-11-24 | Ecrans, plans Dispatch, tablette | PR #207, #210, #212 fusionnees (#212 apres revue et contre-revue independantes) ; deploiement `d8ca379` | rejeu 161 migrations et 109 fichiers pgTAP ; e2e combines 30/30 ; restauration IDENTIQUE |
| 2026-11-24 | Correctifs de tests | pgTAP 65, 87 (donnees reelles), 81 (heure), 162 (perimetre) rendus independants de l'etat de la base | verts sur le serveur |
| 2026-11-24 | Reenregistrement, refonte, Android | PR #216, #219, #218 fusionnees (#218 apres revue et contre-revue) ; deploiements `a561f67`, `cb243ea`, `317ef60` ; APK 0.2.0 publiee | restauration IDENTIQUE ; empreinte de l'APK servie verifiee |
| 2026-11-24 | Tableaux de bord | Revue independante de la PR #217 : erreur de signe des avoirs dans les creances (prouvee), meme erreur dans etat_creances deja en production ; corrections demandees | test de preuve 2/3 en echec |
| 2026-11-24 | Tableaux de bord, creances | PR #217 et #221 fusionnees apres revue et contre-revue ; deploiement `919d70a` | rejeu combine 165 migrations, 113 fichiers ; restauration IDENTIQUE |
