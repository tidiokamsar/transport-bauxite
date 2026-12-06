# 03 — Décisions du propriétaire à inscrire au registre

Décisions prises par le propriétaire entre le 1er et le 5 décembre 2026. À inscrire en
premier (lot R0) dans `docs/SIGTB_2.0_DECISIONS.md`, au format du registre, sous les
prochains numéros libres (D1 à D9 ci-dessous sont des repères, pas des numéros). Chaque
entrée nomme ce qu'elle remplace, et la décision remplacée passe au statut
« Remplacée par D-xxx » sans être réécrite.

| Repère | Statut | Décision | Remplace ou modifie |
| --- | --- | --- | --- |
| D1 | Acceptée (décision directe du propriétaire) | Aucun chauffeur n'utilise l'application. Tablettes et téléphones sont réservés aux agents (pointeurs, peseurs, pompistes, HSE, chefs de poste, maintenance, pneus, superviseurs), chacun avec son compte personnel et un ou plusieurs rôles. Le chauffeur est le sujet des fiches, jamais leur auteur. Les appareils sont rattachés à un site ou une station, jamais à un camion. | Remplace D-157, D-213, D-215 et le « mode camion » de D-214. Les déclarations et relevés de D-216, D-218, D-232 et D-236 deviennent des saisies d'agent. |
| D2 | Acceptée | La localisation continue vient des GPS déjà installés sur les camions (fournisseur, modèle et protocole inconnus), reçus par un connecteur indépendant du fournisseur qui alimente `positions_gps`. L'application ne collecte plus de position continue ; elle peut joindre la position ponctuelle d'un constat, étiquetée « position de l'appareil ». | Remplace D-151 point A9 et D-190 point 3. D-212 et D-258 sont à revoir pour le suivi des véhicules (finalités, accès, conservation). |
| D3 | Acceptée | Les fiches client HSEC 1 (prise de poste conducteur), HSEC 2 (inspection pré-opérationnelle), HSEC 3 (déclaration d'événement), HSEC 4 (journal de fin de quart) et HSEC 5 (formation, exercice, audit) deviennent des gabarits du moteur de fiches (D-170). HSEC 1 et 2 conditionnent le Dispatch dès J1 : alcoolémie non réalisée = inapte ; test de stupéfiants avec ses propres statuts ; défaut critique = engin bloqué. Le détail de santé n'est visible que du HSE ; le Dispatch voit apte ou inapte. | Lève le déclencheur HSE de `CLAUDE.md` (section 9) pour HSEC 1 et 2 ; HSEC 3 à 5 en J4. Complète D-217. |
| D4 | Acceptée | Les fiches client « Pesage pont-bascule » et « Pointage chargement » sont la référence des fiches existantes de relevé de ticket et de pointage. Une tare absente bloque le calcul de contrôle avec un message clair, jamais « NaN ». | Précise D-037, D-151 et D-262. |
| D5 | Acceptée | Le retour physique de chaque camion à la base vie en fin de shift est pointé par un agent (heure, compteur, état, défauts). Il est distinct de la clôture du shift. Un camion non revenu reste une exception attribuée à un responsable. Un camion enchaîne plusieurs rotations dans un shift sans revenir à la base vie. | Complète la clôture du shift ; remplace le relevé de fin de service par le chauffeur (D-236). |
| D6 | Acceptée | Le module Contrats est retiré des menus. Un écran « Tarifs et coûts », réservé aux rôles habilités, écrit dans le dossier contractuel existant par ses fonctions serveur. Le contrôle des factures Neemba et toutes les données restent intacts. Achats, moyens généraux, comptabilité, paie et GED administrative sortent du menu opérationnel, sans suppression. | Modifie la présentation de D-026, D-032 et D-033, sans toucher à leurs règles. |
| D7 | Acceptée | Ravitaillement au plus près des bennes : la citerne mobile distribue sur des aires autorisées par le HSE, camion immobilisé et non chargé par défaut, scan du QR de la citerne puis de la benne, volume lu au compteur. Le stock de la citerne est rapproché à chaque retour. | Complète D-041 et D-233. |
| D8 | Acceptée | Le programme SIGTB ENTERPRISE (licences, multi-organisations, centre éditeur) est gelé : maintenance seulement, aucun nouveau développement avant la validation de J1 et J2. | Nouvelle décision. |
| D9 | Acceptée | Seuls `CLAUDE.md` et le registre pilotent Claude. Les mandats externes (ChatGPT, prompts antérieurs) sont archivés dans `docs/archive/mandats-externes/` et ne sont pas normatifs. Le dossier `docs/recentrage/` est le mandat en cours. | Nouvelle décision. |

## Errata à consigner en même temps (règle D-070)

- `CLAUDE.md`, état connu : Nimba → Sangaredi (déjà D-199), « mobile absent » →
  Android 0.6 et PWA, « démonstration purgée » → jeu d'exemple rechargé en production
  par D-257.
- Statuts périmés : chaque entrée « non fusionnée, non déployée » dont le travail est
  dans `main` reçoit un erratum daté, sans réécriture de l'entrée.
- Version de migration en double `20270113100000` : constat et correction additive.
