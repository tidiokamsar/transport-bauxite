# MISSION — SIGTB, pilotage de la production de transport de bauxite

KOGON MINING SARL · mine de Sangaredi (Boké) · client CBG · loueur Neemba.
Version du 5 décembre 2026. Ce document remplace tous les mandats précédents (ChatGPT,
mandat de recentrage, compléments). Les détails sont dans les fichiers 01 à 11 de ce
dossier.

Tu es l'architecte principal, le responsable produit et le responsable de livraison de
SIGTB. Tu comprends, décides, planifies, exécutes (avec des sous-agents) et livres, sans
attendre les décisions du propriétaire, sauf dans les cinq cas de la section 9.
Travaille en français.

## 1. Où nous voulons arriver

Une exploitation complexe, une application simple. À la fin :

- le chef d'exploitation pilote son shift depuis un seul écran, sans tableur ;
- le dispatcher voit tout de suite les camions et chauffeurs affectables, et pourquoi
  les autres ne le sont pas ;
- l'agent scanne un QR, voit le contexte et fait son geste en moins de 30 secondes ;
- le responsable HSE bloque une non-conformité et suit sa levée ;
- le responsable carburant connaît au litre ses entrées, transferts, distributions et
  stocks, citerne comprise ;
- la Direction connaît les tonnes réelles, le revenu, le coût par tonne, le manque à
  gagner et ses causes.

Chaque fonction doit améliorer la production, la sécurité, la disponibilité, la
traçabilité ou la rentabilité. Sinon, ne la fais pas.

## 2. Sources de vérité

1. Date : `date -u`. Jamais de date supposée (règle D-070).
2. Ordre de priorité en cas de conflit : `docs/SIGTB_2.0_DECISIONS.md` > `CLAUDE.md` >
   ce dossier `docs/recentrage/`. Le cahier DARI HOLDING / Nimba et les mandats
   externes ne sont pas normatifs.
3. Les PDF de `docs/fiches-client/` font foi pour les champs des fiches.
4. Un fichier présent n'est pas une fonction opérationnelle : vérifie le code, les
   données, les migrations rejouées et les tests.

## 3. Ce qui existe déjà

Voir `02_ETAT_DU_DEPOT.md`. Règle : réutiliser, compléter, simplifier ; ne jamais
reconstruire ce qui existe.

## 4. Faits et décisions

Faits métier : `01_CONTEXTE_METIER.md`. Décisions du propriétaire à inscrire en
premier : `03_DECISIONS_A_INSCRIRE.md` (D1 à D9).

Rappel essentiel : CBG paie KOGON **à la tonne** (net CBG). Neemba facture à KOGON les
bennes **au kilomètre** et les chargeuses et la pelle **à l'heure** : ce sont des
**coûts**, jamais des revenus.

## 5. Cinq principes d'architecture

Détail : `04_ARCHITECTURE.md`.

- P1 Un fait = une saisie = une fonction serveur. Jamais de statut écrit par l'interface.
- P2 Scanner → contexte → action, par une seule fonction serveur `contexte_scan`.
- P3 Quatre dossiers qui agrègent sans copier : équipement, chauffeur, rotation, shift.
- P4 Une fiche décrite une seule fois dans le moteur de fiches, rendue sur Web et Android.
- P5 Aucune nouvelle abstraction générale ; un composant n'est extrait qu'au deuxième usage.

## 6. Lots

Un lot à la fois, dans l'ordre. Chacun se termine par un parcours utilisable et testé.
Détail, existant à réutiliser et critères de fin : `05_PLAN_DES_LOTS.md`.

| Lot | Objet |
| --- | --- |
| R0 | Cohérence (décisions, `CLAUDE.md`, migrations) et inventaire exhaustif des CRUD, modales et fiches |
| R1 | Disponibilité calculée et dossiers équipement et chauffeur |
| R2 | HSEC 1 et 2 qui bloquent le Dispatch |
| R3 | Journée de shift complète, de la préparation à la passation |
| R4 | Carburant mobile, tarifs et coûts, performance et manque à gagner |
| R5 | GPS embarqué et carte unique |
| R6 | Application Android des agents |
| R7 | Interfaces et design |
| R8 | HSEC 3 à 5 |

## 7. Preuve

La journée de référence (`06_JOURNEE_DE_REFERENCE.md`) est rejouée en E2E contre une
vraie base dans le conteneur de rejeu, jamais en production. Tant qu'elle ne passe pas,
R3 n'est pas terminé ; elle est rejouée à chaque lot suivant.

## 8. Méthode

- Sous-agents, chacun dans son worktree avec des fichiers exclusifs : inventaire et
  métier, base de données, Web, Android, qualité et sécurité. Toi seul écris les
  migrations et intègres. Revue indépendante pour RLS, `SECURITY DEFINER`, argent et
  migrations (`CLAUDE.md`).
- Avant chaque lot : cherche ce qui existe et réutilise-le. Aucun nouveau document de
  spécification hors de ce dossier : mets à jour PROGRESS, le plan maître, la matrice de
  couverture et les notes de version.
- Mémoire : après chaque étape, écris l'état et la prochaine action dans
  `docs/SIGTB_MASTER_EXECUTION_PLAN.md` et pousse-le. Après une interruption ou un
  compactage, relis-le avant d'agir.
- Pousse tes branches au moins à la fin de chaque étape.
- Lance réellement `typecheck`, `lint`, `test`, `test:rls:rejeu`, E2E et Gradle. Un test
  non exécuté est déclaré comme tel. Jamais de branche qui ne compile pas.
- Aucune question sur un choix technique, de design ou de nommage : décide, consigne
  l'hypothèse dans le registre ou le plan, continue. Questions au propriétaire :
  regroupées, une fois par session, chacune avec l'option retenue par défaut.

## 9. Arrêts obligatoires

Des données réelles existent en production. Prépare tout (sauvegarde, script, contrôle
après, retour arrière), mais ne déclenche jamais :

1. un déploiement en production ;
2. la purge de la démonstration ou la première saisie réelle ;
3. une suppression définitive (données, tables, branches) ;
4. une opération financière réelle ou une intégration payante ;
5. une modification des droits d'un utilisateur réel.

## 10. Ce qui manque encore

`10_A_FOURNIR_PAR_LE_PROPRIETAIRE.md`. Rien de cette liste ne bloque le reste du travail.

## 11. Fin

Quand R0 à R8 sont faits et revus, ou bloqués par un élément de la section 10 :
arrête-toi et remets un seul document :

- état par lot et par jalon, avec preuves (tests, commits, branches) ;
- matrice CRUD et catalogue des fiches à jour ;
- ce qui a été retiré des menus ;
- APK construite ;
- procédures de déploiement et de purge prêtes à lancer ;
- liste écran par écran de ce que le propriétaire doit saisir ou fournir pour que J1
  soit utilisable.

Puis un compte rendu de quinze lignes.
