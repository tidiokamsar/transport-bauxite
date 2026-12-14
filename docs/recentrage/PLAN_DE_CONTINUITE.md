# Plan de continuité du recentrage (R3 à R8) pour Codex et Z.AI

Rédigé le 2026-12-07 à 22:25Z (`date -u`) par la session Claude, intégratrice
du mandat de recentrage. Il sert à continuer le travail si la session Claude
s'arrête. Chaque agent qui reprend ajoute une ligne datée à la section 10
(relais) et au journal du plan maître.

## 0. À lire avant toute action, dans cet ordre

1. `CLAUDE.md` (règles non négociables, D-069).
2. `docs/recentrage/00_MISSION.md`, puis `05_PLAN_DES_LOTS.md` (contenu et critère de fin de chaque lot).
3. `docs/SIGTB_MASTER_EXECUTION_PLAN.md` : tableau des lots R0 à R8 (lignes 22 à 30) et fin du journal.
4. `docs/SIGTB_2.0_DECISIONS.md` : D-269 (Contrats hors menu, écran « Tarifs et coûts »), D-276, D-279, D-280 (R3 et R4), D-281 (annuaire des engins de Codex).
5. Ce document.

Priorité des sources : DECISIONS, puis CLAUDE.md, puis docs/recentrage.

## 1. Arrêts obligatoires (mandat du propriétaire, texte exact)

« Des données réelles existent en production. Prépare tout (sauvegarde,
script, contrôle après, retour arrière), mais ne déclenche jamais : 1. un
déploiement en production ; 2. la purge de la démonstration ou la première
saisie réelle ; 3. une suppression définitive (données, tables, branches) ;
4. une opération financière réelle ou une intégration payante ; 5. une
modification des droits d'un utilisateur réel. »

## 2. Règles de travail entre agents

| Sujet | Règle |
| --- | --- |
| Migrations | Écrites et intégrées par Claude seul (mandat). Si Claude est indisponible : un agent peut préparer une migration sur sa branche, jamais l'appliquer nulle part (ni recette, ni production). Claude la relit et l'intègre à son retour. |
| Fusion dans `main` | Claude seul, après revue indépendante (RLS, SECURITY DEFINER, argent, migration). GitHub refuse les PR : fusion locale `--no-ff` sur un `origin/main` à jour, puis push direct. Jamais de force-push. |
| Recette | Mise à niveau seulement par `deploy/vps/recette/mettre-a-niveau.sh`, depuis un `main` intégré et revu, par Claude ou sur ordre écrit du propriétaire. Jamais une migration appliquée à la main : base et écrans doivent rester de la même version. |
| Production | Jamais (arrêt 1). |
| Branches | Une par tâche : `codex/<lot>-<sujet>`, `zai/<lot>-<sujet>`, partant de `origin/main` une fois la section 4, tâche T1, fusionnée (sinon de `integration/r3-r4-codex`). Push à chaque étape. Jamais de suppression de branche (arrêt 3). |
| Git | Jamais de `git stash` nu. Commits conventionnels en français. |
| Secrets et serveur | `.env` jamais commité ni affiché. L'adresse IP du VPS n'apparaît jamais dans le dépôt ni dans une sortie (masquer par `sed`). Images de tickets CBG jamais commitées. |
| Données | Aucune donnée inventée ; écriture par fonction serveur ; RLS sur toute table ; SECURITY DEFINER avec `SET search_path = ''`. |
| Tests | Lancer réellement typecheck, lint, vitest, `test:rls:rejeu`, E2E ciblés et Gradle (pour Android). Déclarer par écrit ce qui n'a pas été lancé. |
| Langue | Français, sans emoji ni tiret long. Dates par `date -u` ; une erreur passée se corrige par un erratum daté (D-070). |
| Revue | Chaque agent peut servir de relecteur indépendant du travail d'un autre (il ne relit pas son propre travail). Le rapport de revue est joint au journal. |

## 3. Incidents du 2026-12-07 à ne pas reproduire

- Z.AI a fusionné dans `main` (48eae57) les lots R3 et R4 avant leur contre-revue : `main` contient donc des défauts corrigés seulement sur `integration/r3-r4-codex`. Ne rien déployer depuis `main` tant que la tâche T1 n'est pas fusionnée.
- Codex a appliqué ses migrations 20270118120000 à 20270118140000 à la recette sans les écrans correspondants : la recette (écrans 27c9d3e) est incohérente. Contrats et Coûts perdent les engins ; la fiche engin affiche un châssis vide et l'enregistrer l'effacerait. Ne pas enregistrer de fiche engin en recette avant la mise à niveau.
- L'adresse du serveur figurait dans dix fichiers : retirée le 2026-12-07 (`git grep` : 0 fichier). Ne jamais la réintroduire.

## 4. État exact au 2026-12-07 22:25Z

| Élément | État |
| --- | --- |
| Production | Migrations jusqu'à `20270117100000` (R1 compris, déployé par une autre session). Écrans `71de0c1` (retour arrière de 08:59Z, décision du propriétaire). R2, R3 et R4 attendent l'accord du propriétaire. |
| Recette | Migrations jusqu'à `20270118140000` (R2 et Codex D-281). Écrans `27c9d3e` (incohérents, voir section 3). |
| `origin/main` | `48eae57` : R3 et R4 non corrigés (fusion Z.AI). |
| `integration/r3-r4-codex` | Branche d'intégration : R3 et R4 corrigés, release Codex, `restaurer.sh` prouvé, écrans R4 (citernes, dérogations, manque à gagner), `definir_aire_distribution`, D-281. Plus les corrections de la contre-revue du soir (tâche T1). |
| Migrations R3 et R4 | `20270119090000`, `20270119100000`, `20270120090000`, `20270120100000` : appliquées nulle part, encore modifiables. `20270120110000` (vue des voyages sans tare) : nouvelle. Les migrations `20270118*` sont appliquées en recette : ne plus les modifier, corriger par une nouvelle migration. |
| Conteneurs de rejeu | Préfixe `claude-r3-rejeu-` (jetables). Script : `bash scripts/.rejeu-claude.sh --tests --garder`. |

**Erratum du 2026-12-08 (D-070), constaté à 03:20Z en lecture seule du serveur.** Codex a appliqué en recette le 2026-12-07 à 23:50Z (`migr-15e7eb1.log`) les cinq migrations `20270119090000` à `20270120110000`, dans leur version du commit `95fedf8`. La ligne « Migrations R3 et R4 : appliquées nulle part, encore modifiables » et la ligne de relais de Codex « La recette est à 20270118140000 » sont donc dépassées. **Règle désormais : `20270119090000` à `20270120110000` sont figées** ; toute correction passe par une nouvelle migration. Les correctifs de la sortie de base vie écrits après `95fedf8` sont portés par `20270120120000_r3_sortie_base_vie_contre_revues.sql` (`14d88fb`) et `20270119090000` est revenue à sa version appliquée. Le test 330 de ce passage a échoué en recette (E14, requête non bornée), corrigé par Codex (`1a9a204`).

## 5. File de travail ordonnée

### T1. Contre-revue R3 et R4 (Claude, en cours)

Dix constats d'une revue indépendante. Ils sont corrigés sur `integration/r3-r4-codex` :

1. Bloquant : sortie refusée pendant un poste démarré.
2. `sortie_base_vie_ouverte` appelable sans droit.
3. Contournement HSEC 1.
4. Auto-dérogation par correction.
5. Contrôle de tare toujours vrai : D-095 est désormais appliqué. Une affectation sans tare exige une dérogation motivée.
6. Comptable : prix « non lisible » distinct de « sans tarif ».
7. Engins invisibles pour les rôles contrats et finance.
8. Camion jamais revenu affiché « en poste ».
9. Stationnement antidaté.
10. Bouton d'ouverture sans le droit `trips`.

Preuves : `supabase/tests/database/333_r3_r4_contre_revue.test.sql` (25 assertions) et ajouts au test 332 (45 assertions).

Il reste, dans cet ordre :

1. Rejeu complet vert.
2. Nouvelle revue indépendante du correctif.
3. Fusion `--no-ff` dans `main`.
4. Mise à niveau de la recette, puis étiquette `r3-recette`.

Si Claude s'arrête avant la fin :
- un agent qui n'a pas écrit ces corrections en fait la revue (diff `9caefd4..integration/r3-r4-codex`) ;
- il relance le rejeu ;
- il consigne le résultat au journal.

La fusion et la recette attendent Claude, ou un ordre écrit du propriétaire.

### T2. Écran « Tarifs et coûts » (R4, D-269) : sans migration, confiable à Z.AI ou Codex

**Fait le 2026-12-08 par Claude** (`1d7b632`, E2E `r4-carburant` « tarifs et couts ») : ne pas reprendre.

- **Déjà écrit** : `src/components/Contrats/tarifsCouts.ts` et son test.
  - Lignes de tarif par contrat : la version en vigueur est marquée, l'historique reste affiché, les brouillons sont exclus, le revenu (client) passe avant le coût.
  - Prix moyen pondéré du litre par devise.
- **À faire** : la vue `src/components/Contrats/TarifsCoutsView.tsx` et la route `tarifs-couts` (`/finance/tarifs-couts`) dans `src/routes/catalogue.ts`, `RouteurApp.tsx`, `niveaux.ts` et `Aide/aide.ts`.
- **Lecture** :
  - `contrats`, `contrat_versions` et `contrat_tarifs` (droit `contracts`) ;
  - `livraisons_carburant_cbg` (`prix_litre`, `volume_litres`, `devise` ; une devise NULL reste « devise inconnue ») ;
  - `cmup_carburant_cuves()` (coût moyen pondéré par cuve, D-237).
- **Écriture** : aucune dans l'écran.
  - « Modifier par avenant » renvoie vers la page existante du dossier : `ecrireRoute({ vue: 'contrats', mode: 'action', id: <contrat>, action: 'tarif', requete: { version, tarif } })` (`src/components/ui/routeur.ts`). Elle appelle `modifier_tarif_par_avenant`, qui ne réécrit jamais le passé.
  - Bouton visible seulement avec l'écriture `contracts`.
- **Tests** : un E2E dans `e2e/r4-carburant.spec.ts`, sur l'API simulée.
- **Fin** : typecheck 0, lint sans hausse, vitest et E2E verts.

### T3. Clôture documentaire R3 et R4 (Claude, ou l'agent de T2 pour la partie écrans)

- Lignes R3 et R4 du plan maître : passer « en contre-revue » à l'état réel, avec les preuves.
- `docs/SIGTB_RELEASE_NOTES.md` : écrans R4, `definir_aire_distribution`, D-281, et le changement de comportement D-095 (tare avant la première affectation, sinon dérogation motivée).
- `docs/SIGTB_MODULE_COVERAGE_MATRIX.md`.

### T4. R5 : GPS embarqué et carte (contenu et fin : `05_PLAN_DES_LOTS.md`)

- **Codex** : adaptateur du transfert JSON de Traccar et adaptateur de test sur fichier anonymisé, branchés sur `ingest_gps_data`, `positions_gps` et `appareils_associations` (existants, D-156). Couvrir les cas suivants : terminal inconnu, remplacé, suspendu, hors période, doublon, données différées.
- **Claude** : toute migration (journal brut à durée limitée, débranchement des anciennes tables sans suppression).
- **Z.AI** : couches de la carte commune `src/components/Carte/` (flotte, zones, pistes, carburant, maintenance, HSE, historique) et import GeoJSON/KML avec géométries invalides signalées.
- **Interdit** : déclarer un fournisseur connecté sans position réelle reçue ; utiliser les tuiles publiques OSM en masse.

### T5. R6 : application Android des agents (Codex)

- **Contenu** : `05_PLAN_DES_LOTS.md`, section R6. Retrait du parcours chauffeur et de `ServiceCollecte.kt` ; droits venus du serveur ; cinq onglets ; historique à statuts ; « Fin de poste » ; données locales chiffrées par agent ; ViewModel éclaté par domaine.
- **Construction** : `cd android && ./gradlew --no-daemon assembleDebug testDebugUnitTest`. Réglages du poste : `docs/SIGTB_GPS_ANDROID_SPEC.md`, lignes 174 à 211 (`ANDROID_HOME`, JDK 21, `GRADLE_OPTS`, `local.properties` non commité, `SIGTB_ANON_KEY` factice).
- **Côté serveur** : la dépréciation, sans suppression, des fonctions chauffeur (`chauffeurs_codes`, `services_gps_journal`, `services_appareil`) est une migration, à écrire par Claude.
- **Fin** : APK construite ; tests JVM verts ; deux agents sur une tablette partagée hors connexion, sans perte ni changement d'auteur.

### T6. R7 : interfaces (Z.AI)

- **Retraits de menu** (D-269), dans `src/routes/niveaux.ts`, sans suppression d'écran ni de donnée : Contrats, Achats, Moyens généraux, Comptabilité, Paie, GED administrative. L'écran « Tarifs et coûts » remplace l'entrée Contrats pour les rôles habilités.
- Chaque écran touché passe les huit questions de `04_ARCHITECTURE.md`.
- Fin des parcours « imprimer, remplir, ressaisir » (`FicheDuPoste`, contrôle avant départ).
- Aucune action affichée sans effet.
- **Fin** : chaque ligne de la matrice de couverture a son écran, sa modale ou sa page.

### T7. R8 : HSEC 3 à 5 (`07_FICHES_TERRAIN.md`)

- Le circuit de l'incident jusqu'à la vérification d'efficacité, et le journal HSEC 4 sans ressaisie, demandent des migrations : Claude.
- Les écrans viennent ensuite (Z.AI).
- Fichiers HSEC du propriétaire attendus (voir section 8).

### T8. Remise finale (Claude)

Un seul document, qui contient :
- l'état par lot et par jalon, avec les preuves ;
- la matrice CRUD et les fiches ;
- les retraits de menu et l'APK ;
- les procédures de déploiement et de purge ;
- la liste, écran par écran, de ce que le propriétaire doit saisir.

Puis un compte rendu de quinze lignes.

## 6. Commandes

```bash
npm ci
npm run typecheck            # 0 erreur exigee
npm run lint                 # avertissements en baisse, jamais en hausse
npx vitest run
npx playwright test e2e/<fichier>.spec.ts
bash scripts/.rejeu-claude.sh --tests --garder   # rejeu complet + pgTAP sur base vierge
npm run ci:locale            # CI complete locale (D-015)
```

Un test pgTAP isolé dans un conteneur conservé :
1. `docker cp` du fichier, avec `MSYS_NO_PATHCONV=1` ;
2. `docker exec <conteneur> psql -U postgres -h localhost -d postgres -X -q -t -f /rejeu/tests/database/<test>`.

## 7. Protocole de passation

1. **Début** :
   - `git fetch` ;
   - lire la fin du journal du plan maître et la section 10 ci-dessous ;
   - `date -u`.
2. Annoncer la tâche prise par une ligne en section 10 : agent, tâche, branche, heure. Si une tâche est déjà prise, ne pas la reprendre.
3. **Fin d'étape**, consignée en section 10 et au journal :
   - commit et push ;
   - tests lancés, avec leurs comptes ;
   - tests non lancés ;
   - prochaine action.
4. **Blocage externe** (donnée du propriétaire, accès) : le consigner, puis passer à la tâche suivante non bloquée.

## 8. Attendu du propriétaire (inchangé, détail dans `10_A_FOURNIR_PAR_LE_PROPRIETAIRE.md`)

- Accord pour la production de R2, R3 et R4.
- Nom de domaine de la recette.
- Règle HSE de la formule, PDF HSEC, règle des stupéfiants, reliquats D-276.
- Rapports du `maintenance_chief`, D-263, KG001.
- Tare tracteur et remorque. Depuis T1, une affectation sans tare validée exige une dérogation motivée : les tares sont à saisir avant les premières affectations réelles.
- Pour R5 : serveur Traccar et terminaux. Pour R6 : tablettes réelles.

## 9. Demandes du propriétaire du 2026-12-07 (relayées par la session sœur)

Le propriétaire a transmis des maquettes statiques à données fictives et des captures. Copie durable, hors dépôt, lisible sur ce poste : `C:/Users/ELHAMADOUTIDIANEDIAL/Projets/maquettes-proprietaire-2026-12-07/`. Les archives `.zip` ne contiennent que les mêmes fichiers HTML. Les captures 35 à 37 montrent des logiciels miniers tiers : elles servent de référence et ne sont ni copiées dans le dépôt ni imitées à l'identique.

### Règles communes à toutes ces refontes

- **Ne rien perdre.** Garder toutes les fonctions et écritures serveur existantes : seule la présentation change.
- **Pas de nouvelle dépendance UI.** Réutiliser le design system et les composants communs (`src/components/ui/`).
- **Des chiffres traçables.** Chaque indicateur affiche sa définition, son unité, sa période, sa source, son heure et sa fiabilité. Une donnée manquante s'affiche « — » ou « non calculé », jamais 0, et n'est jamais une valeur fictive. On n'additionne jamais deux devises.
- **La pesée CBG fait foi.** Un tonnage déclaré n'est jamais présenté comme accepté (D-192). La saisie KOGON sert de contrôle, jamais de seconde pesée.
- **Pas de faux direct.** Une position n'est jamais montrée comme « temps réel » sans GPS frais : sinon sa fraîcheur est affichée (CDC 15). La disponibilité est calculée par le serveur, pas par le GPS.
- **Le système recommande, l'humain décide.** Aucune affectation automatique : toute décision passe par `decider_affectation`.
- **Droits réels.** Onglets et actions suivent les droits du serveur (`has_module_view` et `has_module_write`). Un onglet visible ne donne pas tous les droits du domaine.
- **Écritures.** Si un indicateur exige un nouvel agrégat serveur, c'est une migration : à demander à Claude, ne pas l'écrire ni l'appliquer soi-même.
- **Fin de chaque refonte.** Typecheck à 0, lint sans hausse, E2E du parcours principal sur l'API simulée, captures avant et après jointes au journal, revue par un autre agent.

### Ordre proposé (lot R7, chaîne J1 d'abord)

| Ordre | Refonte | Maquette ou capture | Code existant | Agent proposé |
| --- | --- | --- | --- | --- |
| R7-1 | **Pesée CBG et rapprochement** (voir le détail ci-dessous) | `SIGTB_Pesee_CBG_Interface_Amelioree.html` | `src/components/Fiches/TicketsCbgView.tsx`, `PeseeRelevesCbg.tsx`, `PeseeFichesKogon.tsx`, `PeseeRapprochement.tsx`, `PeseeAnomalies.tsx`, `DossierPeseeVoyage.tsx`, `LectureTicketOcr.tsx` (OCR D-243), `pesee.ts`, `releveCbg.ts` ; pièces jointes `ui/PiecesJointes` | Z.AI |
| R7-2 | **Voyages et rotations** devient un centre de suivi du cycle de transport (détail ci-dessous) | `captures/42.webp` | `src/components/Trips/` (`TripsView.tsx`), `creer_voyage`, `avancer_voyage`, `trip_events`, fiches, tickets, rapprochement | Z.AI |
| R7-3 | **Écran Dispatch refait en entier**, présentation seulement (détail ci-dessous) | page Dispatch de `SIGTB_Control_Tower_Decisionnel_KOGON.html` et de `SIGTB_Dashboards_KOGON.html` ; structure de `captures/39` à `41` | `src/components/Dispatch/` (recommandations, `decider_affectation`, dérogations, proposition optimisée D-244, journal, simulation) | Codex ou Z.AI |
| R7-4 | **Mon travail en espaces à onglets** (détail ci-dessous) | `captures/38.png` à `41.webp` | `src/components/MonTravail/` (`EspacesMetier.tsx`, `espaces.ts`, `sections.ts`, `compteurs.ts`) | Z.AI |
| R7-5 | **Navigation** (détail ci-dessous) | `SIGTB_Maquette_Navigation_KOGON.html` | `src/routes/niveaux.ts` (D-260), `src/routes/catalogue.ts` | Z.AI |
| R7-6 | **Tableaux de bord et tour de contrôle**, en 8 espaces : Direction, Exploitation, Dispatch, Production et CBG, Parc et moyens, HSE, Carburant, Rentabilité (détail ci-dessous) | `SIGTB_Dashboards_KOGON.html`, `SIGTB_Control_Tower_Decisionnel_KOGON.html` | `src/components/Dashboard/`, Centre de pilotage (`/pilotage/commandement`), `cycles` | Z.AI, et Claude pour les agrégats serveur manquants |

**R7-1, pesée CBG et rapprochement**
- Encart de règle : le ticket CBG est la source officielle, la saisie KOGON un contrôle, la décision humaine est tracée.
- Onglets : Vue d'ensemble, Relevés officiels CBG, Saisies KOGON, Rapprochement, Anomalies, Dossiers de pesée.
- Quatre indicateurs : tickets reçus, tonnage net officiel sans doublons, rapprochements conformes, écarts à traiter.
- Tableau des dernières pesées, avec recherche, filtres et export CSV.
- Import du relevé CBG : référence et date obligatoires, contrôle avant import, empreinte du fichier contre les doublons.
- Points nécessitant une action.
- Fenêtre du dossier de pesée.

**R7-2, centre de suivi du cycle de transport**
- Onglets : Vue d'ensemble, Voyages, Rotations, Étapes, Tickets CBG, Écarts et contrôles, Rapports.
- Voyage et rotation restent distincts : une rotation est un cycle fait d'étapes.
- Les cinq tonnages restent séparés : déclaré, transporté, sur tickets CBG, rapproché et validé, écarts à justifier.
  - Erratum du 2026-12-08 (D-070) : la liste ci-dessus paraphrasait la maquette ; la chaîne retenue est celle du kit (`01_CONTEXTE_METIER.md`, cartographie R3) et du tableau de bord du propriétaire : déclaré (relevé KOGON), net officiel CBG, rapproché, admissible facturation, plus le nombre de voyages à rapprocher. « Transporté » n'a pas de source distincte (KOGON ne pèse pas) ; le facturé se lit sur la facture.
- Exceptions avec dossier, responsable, justification et suivi.
- Carte branchée sur le GPS réel seulement.

**R7-3, écran Dispatch**
- Six indicateurs : camions éligibles, préaffectés, en rotation, en attente, bloqués ou immobilisés, chargeuses disponibles.
- Équilibrage des files, éligibilité des ressources par motif.
- Décision suggérée, jamais appliquée automatiquement.
- Tableau des missions à décider.
- Carte des ressources avec la fraîcheur du GPS.

**R7-4, Mon travail en espaces à onglets**
- Onglets : Production, Chef de poste, Dispatch, Carburant, Pneus, Maintenance, HSE, Autres.
- Structure commune à chaque onglet : barre haute (site, shift, recherche, notifications), indicateurs, tâches prioritaires, suivi opérationnel, alertes et blocages, actions rapides, performance, chiffres du shift, dernières opérations.

**R7-5, navigation**
- Groupes dépliables : Accueil, Exploitation, Parc et moyens, HSE, Performance, Paramètres (dont « Tarifs et coûts unitaires », tâche T2).
- Barre haute : recherche, site, cloche.
- Version mobile de l'agent : « Que souhaitez-vous faire ? », Scanner, Mes tâches, barre basse, à aligner avec R6.
- Respecter D-269 : Contrats, Achats, Moyens généraux, Comptabilité, Paie et GED administrative hors du menu opérationnel.

**R7-6, tableaux de bord et tour de contrôle**
- Filtres de période, de site, de shift et de destination, plus une comparaison.
- Graphiques : objectif et réalisé, chaîne des tonnages, files d'attente, causes d'immobilisation, mouvements carburant, structure des coûts.
- Priorités de décision, avec lien vers l'espace concerné.
- Export CSV.

### R5 : écrans de référence (captures 35 à 37), à ajouter à la tâche T4

- **Faisable sans matériel nouveau :**
  - zones dessinées et compteurs par zone (engins en chargement, en déchargement, en zone interdite) ;
  - alarmes à qualifier (heure, engin, type, gravité, prise en compte, acquittement) ;
  - liste des engins avec recherche et centrage ;
  - historique et consommation du registre carburant ;
  - échéances d'entretien (D-244) ;
  - cycles et affectations par pelle ou chargeuse (Dispatch, D-231).
- **Dépend du matériel ou de tiers :**
  - positions en direct : GPS embarqués via le connecteur ;
  - niveau de carburant en pourcentage : capteurs de réservoir ;
  - régime moteur, température, huile : télématique des engins loués, accord Neemba ou boîtier ;
  - durée de vie : date de mise en service et durée prévue, à saisir ;
  - fond satellite : licence du fournisseur à vérifier.

  Tant que la source manque : « sans données ».

### Demandes du 2026-12-08 (relayées par la session sœur) : R7-7 à R7-13

Mêmes règles communes que ci-dessus. Captures dans le même dossier hors dépôt (fichiers `*-maquette-sigtb-NN.webp` : cibles SIGTB à chiffres fictifs ; `*-reference-*.jpg` : produits tiers, inspiration seulement, jamais imités à l'identique). Pour chacune : seule la présentation change, les fonctions serveur existantes sont conservées, tout agrégat nouveau est une migration écrite par Claude (revue indépendante si argent), et une valeur absente s'affiche « sans données », jamais 0.

| Ordre | Refonte | Chaîne | Capture |
| --- | --- | --- | --- |
| R7-7 | Carburant : centre de gestion du carburant | J2 | `carburant-maquette-sigtb-44.webp`, référence `carburant-reference-reactore-43.jpg` |
| R7-8 | Planification : planification, prévision et pilotage de la production | J1 | `planification-maquette-sigtb-46.webp`, référence `planification-reference-devum-45.jpg` |
| R7-9 | Coût par engin : analyse des coûts et de la rentabilité | J2 | `cout-par-engin-maquette-sigtb-47.webp` |
| R7-10 | Kilométrage des voyages : centre de gestion du kilométrage | J1 (alimente J2) | `kilometrage-maquette-sigtb-48.webp`, référence `kilometrage-reference-thingsboard-49.jpg` |
| R7-11 | Réconciliation mensuelle : rapprochement commercial et validation des tonnages | J1 | `reconciliation-maquette-sigtb-50.webp` |
| R7-12 | Postes de travail : préparation, exécution, supervision et passation des équipes | J1 | `postes-de-travail-maquette-sigtb-51.webp` |
| R7-13 | Centre de pilotage : tableau de bord décisionnel de direction (même écran cible que R7-6) | J3 | `centre-de-pilotage-maquette-sigtb-52.webp` |

**R7-7, carburant**
- En-tête : date, sélecteur de poste, « Saisir une distribution ». Onglets : Vue d'ensemble, Distributions, Livraisons CBG, Cuves et inventaire, Analyse carburant, Anomalies et contrôles, Rapports.
- Parcours d'un litre en 6 étapes, existant conservé : livraison CBG (quantité, prix au litre, bon, facture) ; réception en cuve (volume mesuré, écart motivé) ; validation par une autre personne ; distribution (fiche FC, engin, chauffeur, quantité, compteur km ou heures) ; inventaire (théorique, physique, écart justifié) ; contrôle de la facture CBG.
- Indicateurs sur mouvements validés, en attente distingués : litres distribués du jour, engins servis, stock en cuve, consommation moyenne par engin, écarts à traiter, prix moyen du litre.
- Distributions du jour : référence FC, engin, chauffeur, litres, compteur, heure, statut (brouillon, attente, validée, rejetée), fiche (consulter, imprimer) ; chaque distribution reliée à une cuve et à un mouvement de stock.
- Analyse : par camion, L/km, L/h, par rotation, coût par engin, écart aux références validées ; L/km non calculé si les relevés km sont absents ou non fiables.
- Anomalies justifiées et historisées : écart déclaré et référence, distribution en attente, physique différent du théorique, livraison non rapprochée, prix inhabituel, engin non autorisé, compteur incohérent, doublon.
- Chiffres du shift : stock début, reçus, distribués, théorique fin (initial + réceptions - distributions), physique, écart, coût ; graphique 7 jours (litres et coût), derniers mouvements, actions rapides.
- Niveaux de cuve et télémétrie : matériel (R5), jamais simulés. Règles intangibles : prix propre à chaque livraison, deuxième personne pour valider, mouvement validé jamais supprimé, erreur = contre-mouvement motivé et validé, distribution non validée hors consommation définitive.

**R7-8, planification**
- En-tête : date, « Définir un objectif ». Cinq onglets existants conservés : Objectifs du jour, Registre des objectifs, Simulation et rattrapage, Clôture et rapport, Comparaison des shifts.
- Vue d'ensemble : objectif validé, livré réel, réalisation, prévision de fin ; courbe objectif cumulé et livré cumulé par heure ; répartition par poste ; plan par poste (objectif t et rotations, engins requis et disponibles, chauffeurs, livré, écart, prévision) ; ressources du shift ; alertes liées à une cause et une action ; actions rapides (l'affectation renvoie au Dispatch).
- Prévision de fin : rotations restantes, engins disponibles, temps de cycle, moteur de prévisions existant et ses seuils (D-244, D-245), « sans données » sous les seuils ; jamais d'extrapolation de la dernière cadence.
- Simulation étiquetée, jamais appliquée au plan réel sans validation. Modification d'objectif = nouvelle version par `definir_objectif` et `annuler_objectif` (D-023). La planification ne crée ni voyage ni affectation parallèle au Dispatch.

**R7-9, coût par engin**
- En-tête : site, période (mois), Exporter. Onglets : Vue d'ensemble, Détail par engin, Analyse des coûts, Comparaison des engins, Ratios et productivité, Rapports.
- Indicateurs : engins suivis, coût total, coût moyen par engin, par km, par heure productive, par rotation, **par tonne transportée et par tonne CBG rapprochée, jamais confondus**, évolution sur le mois précédent.
- Cinq catégories et leurs sources : location (contrats et factures Neemba), carburant (distributions validées seulement), maintenance (KOGON et Neemba distinguées, sans double comptage), pneus, autres (dépenses justifiées).
- Fiche économique par engin (fonction prioritaire) : coûts par poste, km, tonnage, rotations, heures productives, ratios.
- Marge = recettes transport - coûts imputables, recettes issues des contrats et tarifs de la période (unité par engin, D-033) ; recette estimée et facturée distinguées ; un km GPS n'est pas un km facturable. Tarif non saisi : « à saisir ».

**R7-10, kilométrage**
- En-tête : site, période, Exporter. Onglets : Vue d'ensemble, Voyages, Distances de référence, Écarts et anomalies, Réconciliations, Rapports.
- Fiche voyage : compteurs départ et arrivée, distance mesurée, distance de référence applicable, écart, source (compteur, GPS, relevé terrain), statut (à vérifier, conforme, validé, rejeté) ; valeur initiale et motif conservés après correction.
- Distances de référence versionnées (aller, retour, source, date de vérification, validateur) : une nouvelle version n'écrase pas celle des voyages passés.
- Réconciliation compteur, GPS (si disponible), référence et distance contractuellement éligible ; distance mesurée jamais facturable d'office.
- Fiches hors rotation (FKM) conservées, jamais ajoutées aux km facturables. Carte sur coordonnées réelles seulement (`positions_gps`, D-156). Jauges carburant, vitesse et charge de la référence : matériel (R5), jamais simulées.

**R7-11, réconciliation mensuelle**
- KOGON facture CBG : le texte relayé dit l'inverse (« facturées à KOGON »), ne pas le reprendre.
- En-tête : site, période, Exporter CSV, Actualiser, « Ouvrir une réconciliation ». Onglets : Vue d'ensemble, Voyages à rapprocher, Écarts et anomalies, Contrôles de cohérence, Historique et approbations, Rapports.
- Montant estimé seulement si tarif contractuel connu et quantités éligibles ; sinon « à saisir » ou « sans données ».
- Ligne voyage : tonnage déclaré (fiche), tonnage officiel (ticket CBG), distance mesurée, distance éligible, montant (D-033) ; statuts conforme, à justifier, en attente de ticket, écart de tonnage, écart km, non éligible, rejeté, validé.
- Dossier d'écart avec pièces jointes (D-083), décision et historique ; cycle ouverture, rapprochement, écarts, validation, clôture (gel), transmission à la facturation ; réouverture motivée et historisée. Facture signée par le director (D-029).

**R7-12, postes de travail**
- Le poste est le cadre d'un shift, jamais confondu avec voyage, rotation ou affectation.
- En-tête : site, date, shift, Exporter CSV, Imprimer, « Ouvrir un poste ». Onglets : Vue d'ensemble, Postes, Équipes et affectations, Événements, Cycles et files d'attente, Historique et clôtures, Rapports.
- Équipes contrôlées (disponibilité, habilitations, aptitude HSE), changements historisés ; événements jamais effacés ; cycles et files lus depuis voyages et événements, aucune rotation créée par Postes.
- Clôture : bilan, éléments manquants signalés, validation, passation au shift suivant. Pas d'ouverture double pour un même périmètre. Actions par rôle, contrôlées par le serveur ; hors connexion des agents par `synchroniser_saisies_mobile` (D-103, R6).

**R7-13, centre de pilotage (complète R7-6)**
- Conserver : indicateurs de référence, filtres site et shift, traçabilité des sources, chaîne intégrée.
- Corriger : regrouper et expliquer les cartes « sans données », synthèse exécutive puis espaces détaillés, KPI par domaine, source au clic, comparaison de périodes, sites et shifts.
- Légende qualité à 4 états : Mesuré, À confirmer, Non calculable, Non accessible (droits). Traçabilité au clic : source, périmètre, période, heure de calcul, formule, nombre d'enregistrements, exclusions et motif.
- Chaîne intégrée au centre : Planification, Dispatch, Voyages, Tickets CBG, Réconciliation, Facturation, Recouvrement ; pour chaque étape, statut, volume, bloquants, responsable, lien.
- Devise lue dans le contrat ou les paramètres, jamais figée à l'écran : les maquettes mêlent GNF et FCFA, aucune des deux n'est à reprendre telle quelle.

### Précision du propriétaire du 2026-12-08 sur la devise (D-284, proposée)

Ses mots, relayés par la session sœur : « la devise est lue dans le contrat en dollars convertible en gnf au taux du jour mais tout les contrat sont en dollard ». Il confirme que KOGON facture CBG. Conséquences pour R7-7 à R7-19 :
- Devise de référence USD, lue dans le contrat, jamais figée dans un écran. Montants contractuels, factures et créances restent dans la devise du contrat.
- GNF « au taux du jour » : un affichage équivalent, jamais une réécriture du montant d'origine. Chaque conversion montre le taux, sa date et sa source.
- Le taux du jour est saisi ou importé, puis historisé par date. Sans taux : « taux non saisi », aucune conversion. Une facture émise garde le taux de son jour.
- Une source de taux automatique payante est une intégration externe : à demander au propriétaire.
- Les FCFA des maquettes sont une illustration, pas une devise du projet. Une pièce d'achat en GNF garde sa devise, sans conversion implicite. On n'additionne jamais deux devises.

### Demandes du 2026-12-08, suite (relayées par la session sœur) : R7-14 à R7-19

Mêmes règles communes. Les prompts complets du propriétaire sont rangés hors dépôt dans le même dossier ; ce sont les références à lire, résumées ci-dessous.

| Ordre | Refonte | Chaîne | Référence |
| --- | --- | --- | --- |
| R7-14 | Pneus : cycle de vie de chaque pneu | J2 | `pneus-maquette-sigtb-53.webp` |
| R7-15 | Immobilisations : disponibilités, pannes et responsabilités contractuelles | J2 | `immobilisations-maquette-sigtb-54.webp` |
| R7-16 | Coûts directs : dépenses et imputation analytique, source du coût par engin (R7-9) | J2 | `couts-directs-maquette-sigtb-55.webp` |
| R7-17 | Mes validations : centre de validation transversal sur le moteur de workflow unique | J3 | `mes-validations-prompt-proprietaire-2026-12-08.md`, `centre-des-decisions-ecran-actuel-56.png` |
| R7-18 | Rapports : production documentaire et reporting | J3 | `rapports-maquette-sigtb-57.webp`, `rapports-prompt-proprietaire-2026-12-08.md` |
| R7-19 | Cycles et files d'attente : moteur d'intelligence opérationnelle | J1 à J3 | `cycles-intelligence-prompt-proprietaire-2026-12-08.md`, `cycles-files-attente-maquette-sigtb-58.webp` |
| R7-20 | Facturation : factures clients, avoirs, contrats et recettes | J1 | `facturation-prompt-proprietaire-2026-12-08.md`, `facturation-maquette-sigtb-59.webp` |

**R7-14, pneus**
- Conserver les dix onglets, l'impression FPN et FPM, « Saisir une fiche », les filtres et les actions rapides.
- À vérifier d'abord : ce que recouvre « dépenses 504 000 000 GNF » (achats, dépenses cumulées ou coût des pneus consommés). C'est probablement le jeu d'exemple : à confirmer et à étiqueter.
- Parc par état (actifs, en stock, en réparation, réformés) ; montés avec engin et position.
- Cycle tracé de bout en bout : réception, stock, montage, inspection, permutation ou démontage, réparation ou rechapage, remise en service ou réforme. Chaque étape est une opération, jamais une modification de champ.
- Montage : schéma des positions réelles et contrôle de compatibilité dimensionnelle. Inspection : seuils paramétrables par type de pneu, photos (D-083).
- Coût par km, par heure ou par tonne seulement avec un historique fiable ; sinon « Données insuffisantes ». Vies successives après rechapage distinguées. QR SIGTB par pneu.
- Anomalie critique : procédure de décision ; blocage de l'affectation proposé, jamais automatique (`pneus_propositions_immobilisation`).

**R7-15, immobilisations**
- Incohérences de l'écran actuel à corriger :
  - « 1/1, 100 % du parc » : le dénominateur doit être le parc réel ;
  - le graphique journalier dépasse 24 h par engin et par jour, à ne pas reproduire.
- Conserver :
  - FIMM et validation de l'arrêt par une autre personne ;
  - imputation loueur, exploitant ou à imputer ;
  - impression, export CSV, filtres, actions rapides.
- Onglets : Tableau de bord, Immobilisations, Demandes et validations, Analyse des causes, Coûts et impact, État contradictoire Neemba, Paramétrage.
- Aucune imputation automatique : le système propose, l'humain décide selon le contrat et les preuves.
- État contradictoire Neemba :
  - heures proposées, acceptées ou contestées, avec les observations des deux parties ;
  - une contestation n'efface jamais la déclaration ;
  - signature sur papier imprimé tant que le cadre juridique n'est pas fourni.
- Impact chiffré seulement avec les données, et l'estimation est étiquetée. Une heure d'arrêt n'est ni facturable ni une perte d'office.

**R7-16, coûts directs**
- Maintenance : seule la part à la charge de KOGON, la part Neemba séparée, sans double comptage.
- Fiche dépense :
  - montant et devise d'origine, taux utilisé, justificatif (D-083) ;
  - statuts de validation et de paiement distincts.
- Circuit : brouillon, soumission, contrôle, validation, comptabilisation analytique. Une saisie ne vaut ni validation, ni paiement, ni imputation. L'annulation est conservée, avec motif et contre-écriture.
- Consolidation par engin (carburant validé, pneus, maintenance, immobilisations imputables, location, autres) avec anti-doublon.
- Formules publiées :
  - coût par km, par rotation, par tonne ;
  - écart et consommation du budget ;
  - un ratio n'est pas publié si les données sont incomplètes.
- Totaux par devise.

**R7-17, mes validations**
- Garder les trois fonctions : à traiter, étapes déclarées par le chauffeur, notifications.
- Indicateurs cliquables. Onglets limités aux catégories accessibles.
- Fiche de décision : circuit, responsable, prochaine étape, délais.
- Actions : valider, rejeter (motif), demander des compléments, différer.
  - Calculées par le serveur, atomiques, sans double validation ni décision concurrente.
  - Validation multiple seulement si compatible et si la délégation l'autorise.
- Une déclaration du chauffeur n'est jamais confirmée automatiquement.
- « Marquer comme lu » ne change pas le statut métier. Une escalade n'est jamais une approbation.
- Pas de second moteur de workflow, aucune règle dans le front.
- Délais dépassés en jours et heures : l'écran actuel affiche « Dépassé de 20619 min ».
- Mon travail = mes tâches ; Mes validations = mes décisions ; Centre des décisions = supervision.

**R7-18, rapports**
- Conserver les rapports journaliers, les états mensuels et la règle « calculé sur les données enregistrées, sans inventer ni estimer ». La maquette porte des chiffres et des auteurs fictifs.
- Catalogue par domaine, générateur avec prévisualisation, rapports personnalisés dans le périmètre des droits.
- Planification : génération et mise à disposition dans SIGTB. Un envoi par courriel est une intégration externe, à demander au propriétaire.
- Document officiel sur le moteur documentaire existant (D-131 à D-137) : référence unique, version figée, une nouvelle génération n'écrase jamais un rapport validé.
- Chaque indicateur : valeur, unité, période, source, heure, fiabilité. Tonnages et km déclarés, mesurés, éligibles distincts.
- Excel seulement si une dépendance d'export existe déjà (aucune nouvelle dépendance).
- Générations et exports journalisés.

**R7-19, cycles et files d'attente**
- Ce n'est plus une refonte d'écran mais un moteur. Ordre imposé :
  1. fiabiliser les données ;
  2. descriptif ;
  3. prédictif après validation des historiques ;
  4. prescriptif ;
  5. optimisation et simulation ;
  6. économique.
- Lots A à I du prompt.
- Garde-fous :
  - aucune durée fabriquée ; cycle incomplet visible et exclu des définitifs ;
  - aucune capacité codée en dur ;
  - prévisions avec horizon, hypothèses, confiance et seuils (D-244, D-245) ;
  - simulation séparée du Dispatch actif ;
  - recommandation expliquée, jamais appliquée sans validation, HSE prioritaire ;
  - km GPS différent des km facturables ;
  - ticket CBG de référence.
- « Diagnostic opérationnel (IA) » doit décrire la méthode réelle : des règles explicables.
- À signaler au propriétaire :
  - il parle de « boîtiers GPS déjà présents sur les camions », alors que le plan retenait le GPS de la tablette. Il doit fournir fournisseur, modèle, API, protocole, authentification, fréquence et correspondance des véhicules avant le lot I (intégration externe, aucun secret dans git) ;
    > **Erratum du 2026-12-08 (15:37Z, règle D-070).** « Le plan retenait le GPS de la tablette » est faux. Ce choix est ancien (lot 18). Le lot R5 (D-282) a construit la réception des boîtiers embarqués par une passerelle Traccar, reconnus par leur identifiant matériel. R6 (D-283) retire la collecte de position par la tablette (D-265). Les boîtiers déjà présents sont donc la voie prévue. Reste à fournir par le propriétaire : marque et modèle, IMEI par camion, plateforme de suivi actuelle et ses accès (`10_A_FOURNIR_PAR_LE_PROPRIETAIRE.md`). Le raccordement à une plateforme tierce reste une intégration externe à son accord.
  - la rémunération (camions au km éligible, pelles et chargeuses aux heures productives) reste paramétrable par engin (D-033) ;
    > Complément du 2026-12-08 :
    > - le propriétaire confirme que la rémunération reste réglable engin par engin (au kilomètre, à l'heure, etc.), conforme à D-033 : point tranché ;
    > - les boîtiers GPS sont gérés par Neemba : les informations, l'accès et l'accord sont à obtenir de Neemba (liste `10_A_FOURNIR_PAR_LE_PROPRIETAIRE.md`) ;
    > - en attendant, aucune position continue (D-265 : la tablette n'en collecte plus).
  - les valeurs de la maquette sont incohérentes (8 000 à 9 100 t par rotation d'un camion) : à ne pas reprendre.

**R7-20, facturation (facture CBG jusqu'à l'encaissement)**
- Règle préservée (D-029) : une facture naît seulement d'une réconciliation mensuelle clôturée. Elle est préparée par le chargé de contrats, signée par le DG, numérotée à l'émission ; une correction se fait par avoir.
- Priorités :
  - P1 : génération depuis la réconciliation clôturée, circuit chargé de contrats puis DG, numérotation et PDF officiels ;
  - P2 : avoirs et intégration au Recouvrement ;
  - P3 : analyses.
- Sept onglets. Indicateurs : encaissé, créances, délai moyen (Recouvrement). Un brouillon n'est jamais compté comme émis.
- Chaque facture fige un instantané contractuel. Les tarifs sont datés, sans recalcul rétroactif.
- Contrôles bloquants avant émission : double facturation, contrat, tarif, quantités, calculs, pièces, devise, fiscalité.
- Paiements tenus dans le module de référence, sans seconde source. Factures émises, recettes comptabilisées et encaissements restent distincts.
- À signaler :
  - la maquette facture « Neemba » (contrat NEE-TR-004) et « Autres clients ». Neemba est le loueur que KOGON paie, pas un client ; le client facturé est CBG. Autre client seulement si le propriétaire saisit un contrat client ;
  - devise : D-284 (USD du contrat, GNF affiché avec taux daté et source, taux du jour de l'émission figé) ; les GNF de la maquette ne sont pas à reprendre ;
  - signature : la signature applicative existante (rôle director, `garde_aal2` si `mfa_exige`, D-040), liée à l'empreinte de la version exacte du document. Une signature électronique à valeur juridique attend le cadre légal fourni par le propriétaire ;
  - taxes et mentions obligatoires : paramètres saisis et validés par le responsable financier. Aucun taux inventé : « à paramétrer » sinon ;
  - transmission : PDF généré, archivé, transmission enregistrée à la main. Un envoi automatique par courriel est une intégration externe, à son accord.
- Revue indépendante obligatoire (argent, signature).

## 10. Relais (une ligne datée par prise ou fin d'étape)

| Date (UTC) | Agent | Tâche | Branche et SHA | Fait, tests, prochaine action |
| --- | --- | --- | --- | --- |
| 2026-12-07 22:25Z | Claude | T1 | `integration/r3-r4-codex` | Corrections des 10 constats écrites ; tests 333 (25) et 332 (45) ajoutés ; rejeu complet en cours ; ensuite revue indépendante du correctif, fusion, recette. |
| 2026-12-07 22:39Z | Claude | Section 9 | `integration/r3-r4-codex` | Demandes du propriétaire (pesée, voyages, dispatch, Mon travail, navigation, tableaux de bord, références R5) inscrites ; maquettes copiées hors dépôt. |
| 2026-12-07 | Codex | Reprise T1 | `codex/reprise-r34` / `a9dfccf` | Tares validées ajoutées aux jeux 11, 30, 34 et 330. Site de départ renseigné dans le rapprochement du 332. Tests ciblés sur la base locale du rejeu précédent : 11 (17), 30 (10), 34 (10), 330 (53), 332 (45), 333 (25). Nouveau rejeu complet lancé sur base neuve. Fusion et recette après bilan et revue. |
| 2026-12-07 | Codex | Contre-revue du jalon R3 | codex/reprise-r34 | La recette est à 20270118140000, donc aucune migration R3/R4 révisée ne sera ignorée. Le parcours de référence ouvre le poste puis enregistre la sortie par scan. L'ouverture constitue la condition d'autorisation serveur et le pointeur est l'auteur du scan. Le champ autorise_par désigne le responsable du poste ouvert, sans prouver une approbation individuelle. |
| 2026-12-08 02:41Z | Claude | T1, T2 | `integration/r3-r4-codex` `1d7b632` | Écran Tarifs et coûts livré (T2 fait). Seconde contre-revue : un majeur (sortie de base vie) et un mineur (enchaînement sans tare) corrigés. |
| 2026-12-08 03:15Z | Claude | T1 | `integration/r3-r4-codex` `7017cca` | Trois passes supplémentaires sur la sortie de base vie (voyage retenu par la fenêtre de planification, retard avant à venir, retour au poste de sa sortie, choix du voyage à l'écran). Rejeu complet et dernière relecture en cours ; ensuite fusion dans main et recette `r3-recette`. |
| 2026-12-08 03:40Z | Claude | T1, T3, T4 | `integration/r3-r4-codex` `14d88fb` | `origin/main` (reprise Codex) fusionné dans l'intégration (`71764b3`) : une seule tare par camion dans les jeux 11, 30, 34, 37, 49 et 330. Correctifs de la base vie déplacés dans `20270120120000` (voir l'erratum de la section 4). `codex/r4-tarifs-couts` (`1527ab8`) est **dépassée** : l'écran est livré par `1d7b632`. Le retrait de Contrats du menu relève de R7 (T6). `codex/pesee-cbg-maquette` (`f85049d`) n'est pas fusionnée ; elle sera relue avec R7. **T4 (R5) est pris par Claude**, côté serveur et adaptateur Traccar ; ne pas le commencer ailleurs sans une ligne de relais. |
| 2026-12-08 03:55Z | Claude | T4 (serveur et adaptateur) | `lot-r5/gps-passerelle` | Migration `20270121090000`, routes `/traccar` et `/fichier-test`, journal brut, `supervision_dispatch` sur `positions_gps`, ecran Capteurs ; pgTAP 334 (38) vert. Reste a Z.AI : couches de la carte commune et import GeoJSON/KML (ne pas toucher `iot-ingestion` ni la migration). Revue independante puis fusion. |
| 2026-12-08 14:31Z | Claude | T4, T5 | `main` `26cc183` ; `lot-r6/android-agents` `6b13b77` | R5 fusionné (`26cc183`), recette à niveau (153 fichiers pgTAP verts, 3 routes de fonctions contrôlées, tâche de purge du journal brut installée). **T5 (R6) est pris par Claude** : serveur et web faits (pgTAP 335 : 24), application Android en cours ; ne pas la commencer ailleurs. |
| 2026-12-08 14:31Z | Claude | Section 9 | `main` | Demandes du propriétaire du 2026-12-08 inscrites (R7-7 à R7-13 : carburant, planification, coût par engin, kilométrage, réconciliation, postes, centre de pilotage). |
| 2026-12-08 15:30Z | Claude | Section 9 | `main` | Précision du propriétaire sur la devise (D-284, proposée) et demandes R7-14 à R7-19 (pneus, immobilisations, coûts directs, mes validations, rapports, cycles et files d'attente) inscrites. R6 : branche `lot-r6/android-agents` `086de0a` en revue indépendante et rejeu. |
| 2026-12-08 19:55Z | Claude | T5, T6 | `main` `23d97a4` | Travail de Codex verifie : R6 fusionne (`29abbc5`, `eaa5db8`) sans revue de ses changements de la regle d'envoi, contre-verifie puis corrige (`lot-r6/file-paginee`) ; `codex/r7-pesee` relue et reprise (`lot-r7/pesee`) ; D-269 fait (`lot-r7/menu-d269`). **T6 (R7) est pris par Claude** a partir de R7-2 ; ne pas le commencer ailleurs sans une ligne de relais. |
| 2026-12-08 21:23Z | Claude | Production | `main` `23d97a4` | **Mise en production en cours par Claude** (ordre du proprietaire en conversation, D-285) : version `23d97a4` repetee en recette (R5, R6, R7-1, D-269), par `deploy/vps/r0/deployer.sh` ; sans purge. Ne lancer aucun autre deploiement en production avant la ligne de fin. |
| 2026-12-08 21:40Z | Claude | Production | `main` | **Fin de la mise en production** : `23d97a4` en ligne (217 versions, 154 pgTAP verts, `3a1fc5b` conservee). R0 a R4 avaient ete mis en production par Codex a 20:57Z sans ligne de relais : une mise en production s'annonce ici avant d'etre lancee. Codex travaille sur `codex/r7-j1` (reconciliation par site et periode) : branche a relire avant fusion ; R7-2 reste a Claude (correctifs de revue en cours). |
| 2026-12-09 00:40Z | Claude | T6 (R7), R8 | `lot-r7/refonte-maquettes` | **Refonte complete du front sur les maquettes prise par Claude** (D-286) : menu, en-tetes, cartes, et toutes les pages, y compris celles livrees par Codex (`91c08ce`). Codex et Z.ai : ne plus modifier `src/` ni deployer jusqu'a la ligne de fin de cette refonte ; signaler ici tout travail en cours. |
| 2026-12-09 06:25Z | Claude | Production | `main` | **Mise en production en cours par Claude** (D-285, D-286) : refonte du front sur les maquettes (`lot-r7/refonte-maquettes`, fusion `70f4e9b`), sans migration ni changement de `deploy/` depuis `91c08ce`. Ne lancer aucun autre deploiement en production avant la ligne de fin. |
| 2026-12-09 06:40Z | Claude | Production | `main` `15fb74e` | **Fin de la mise en production** : refonte du front en ligne (`15fb74e`, release `91c08ce` conservee, 154 pgTAP verts, 0 migration). La refonte continue sur `lot-r7/refonte-maquettes` (Claude) ; la consigne de la ligne du 2026-12-09 00:40Z reste en vigueur : Codex et Z.ai ne modifient pas `src/` et ne deploient pas. |
| 2026-12-09 07:11Z | Claude | Production | `main` | **Mise en production en cours par Claude** (D-285, D-286) : second lot de la refonte du front (dispatch, icones des panneaux, tuiles en lecture, synthese facturation corrigee, mode sombre des anneaux), sans migration. Ne lancer aucun autre deploiement avant la ligne de fin. |
| 2026-12-09 07:25Z | Claude | Production | `main` | **Fin de mise en production** : `9423dab` en ligne et verifiee (0 migration, 154 pgTAP verts, release precedente `15fb74e` conservee). Codex et Z.ai : toujours ne pas toucher `src/` pendant la refonte (D-286). |
| 2026-12-09 09:38Z | Claude | Production | `main` | **Mise en production en cours par Claude** (D-286) : troisieme lot de la refonte (Mon travail et Postes de travail sur maquette, fiches du kit dans Saisies rapides, Rapports, tableau de bord), sans migration. Ne lancer aucun autre deploiement avant la ligne de fin. |
| 2026-12-09 09:53Z | Claude | Production | `main` | **Fin de mise en production** : `c36895f` en ligne et verifiee (sauvegarde sigtb-20261209T094130Z.dump, 0 migration, pgTAP 154/154, fonctions 401, point d'entree index-K4NXyra0.js) ; release precedente 9423dab conservee. Deploiement libre. |
| 2026-12-09 11:46Z | Claude | Production | `main` | **Mise en production en cours par Claude** (D-286) : quatrieme lot de la refonte (voyages et rotations, tableau de bord en tour de controle), sans migration. Ne lancer aucun autre deploiement avant la ligne de fin. |
| 2026-12-09 12:05Z | Claude | Production | `main` | **Fin de mise en production** : `b75cdd1` en ligne et verifiee (sauvegarde sigtb-20261209T114805Z.dump, 0 migration, pgTAP 154/154, fonctions 401, point d'entree conforme) ; release precedente `c36895f` conservee. Deploiement libre. |
| 2026-12-09 12:38Z | Claude | Production | `main` | **Mise en production en cours par Claude** (D-286) : cinquieme lot de la refonte (carburant sur la maquette, centre de controle en tour de controle a huit espaces), sans migration. Ne lancer aucun autre deploiement avant la ligne de fin. |
| 2026-12-14 11:20Z | Claude | Production | `main` | **Fin de mise en production** (ecrite le 2026-12-14, deploiement du 2026-12-09 12:56Z) : `d42ed11` en ligne et verifiee (sauvegarde sigtb-20261209T124045Z.dump, 0 migration, pgTAP 154/154, fonctions 401, point d'entree conforme) ; release precedente `b75cdd1` conservee. Deploiement libre. |
| 2026-12-14 11:41Z | Claude | `main` | `main` | **Production suspendue** (ordre du proprietaire du 2026-12-14) : le serveur est injoignable (SSH 22 et HTTPS 443 sans reponse, ping perdu, DNS correct, Internet correct depuis le poste). Production restee sur `d42ed11`. `main` avance sans deploiement (sixieme lot de la refonte fusionne : espaces Flotte et HSE, onglets carburant). Deploiement a reprendre quand le serveur repond et sur accord du proprietaire. |
| 2026-12-14 12:57Z | Claude | `main` | `main` | **Septieme lot de la refonte fusionne, sans deploiement** (serveur toujours injoignable) : habillage des images Carburant/Voyages choisi par le proprietaire (barre du haut et menu bleu nuit, groupes en accordeon, pastilles, carte utilisateur), Carburant a l'identique de l'image u031 (cote a cote remis au proprietaire), espaces Dispatch, Carburant, Performance economique de la tour de controle ; D-288 consignee. Suite : Voyages (u032), Mon travail (u033), Planification (u029), puis les autres images une par une. Tests, rejeu et revues a la fin (D-286). |
