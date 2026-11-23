# Lot T6, restes : saisies hors connexion, « Necessite une connexion », copies de lecture (branche `transfo/t6-restes`)

Redige le 2026-11-23 (`date -u`), depuis `origin/main` = `3e733e3`. Front seulement, aucune migration. Fusion et deploiement : non faits.
Fichiers partages (EXECUTION_STATE, EXECUTION_LOG, DECISIONS, `docs/SIGTB_2.0_DECISIONS.md`, CLAUDE.md) non modifies : la decision proposee (section 5) est a y reporter a la fusion.

## 1. Perimetre et etat

| Ticket | Objet | Etat | Preuve |
|---|---|---|---|
| T6-07 | Page « Saisies hors connexion » `/mon-compte/saisies-hors-ligne` (cachee du menu, lien depuis l'indicateur hors ligne) : saisies du compte connecte seulement, etat (en attente, en cours d'envoi, envoyee avec accuse attendu, refusee avec motif serveur, a arbitrer, abandonnee), filtre par etat, relance manuelle, abandon confirme et trace, export JSON pour l'assistance | TESTE (vitest + e2e `setOffline`) | `src/components/Offline/SaisiesHorsLigneView.tsx`, `src/lib/saisiesHorsLigne.ts` ; e2e `saisies-hors-ligne.spec.ts` (test 1) |
| T6-07 | Abandon trace : nouvel etat `abandonne` de la file ; jamais de suppression, plus jamais envoye, conserve dans IndexedDB avec `abandonneLe` et `statutAvantAbandon` ; refuse pour une saisie partie sans accuse (le serveur a pu l'enregistrer) et pendant un envoi. `retirer` (suppression) est remplace par `abandonner`, y compris dans l'indicateur | TESTE | `src/lib/fileHorsLigne.ts` ; 3 tests vitest |
| T6-06 | « Necessite une connexion » : crochet commun `useNecessiteConnexion` applique a `PageFormulaire` et `PageAction` (seul l'etat hors connexion y est ajoute) : hors connexion, le bouton principal est desactive, libelle « Necessite une connexion », motif de la doc 22 section 9 affiche. Exception : prop `fonctionHorsLigne` (fonction de la liste blanche passee a `saisirHorsLigne`), posee sur les deux formulaires de `SaisiesFiche` (pointage FP, distribution FC) | TESTE (vitest de la regle) ; rendu verifie par l'e2e de la page | `src/lib/connexionRequise.ts`, `src/components/ui/horsConnexion.ts`, `PageFormulaire.tsx`, `PageAction.tsx` |
| T6-05 | Copies de lecture par liste : derniere liste lue en ligne copiee dans IndexedDB (`sigtb-copies-lecture`, base distincte de la file), rattachee au compte ; hors connexion, liste non lue : copie affichee avec « Hors connexion, donnees du JJ/MM HH:MM : copie locale de cette liste, elle n'est pas actualisee ». Referentiels seulement (engins, chauffeurs, sites, shifts, doc 22 section 8.2), 2 000 lignes au plus, effacees a la deconnexion et a l'expiration de session | TESTE (vitest + e2e) | `src/lib/copiesLecture.ts`, `useCopieLecture`, `PageListe.tsx` ; e2e `saisies-hors-ligne.spec.ts` (test 2) |

## 2. Choix et limites

- Adresse : la consigne du lot fixe `/mon-compte/saisies-hors-ligne` ; la doc 22 (section 11) disait `/mon-travail/saisies-hors-ligne`. La page est personnelle au compte, comme `/mon-compte/securite` : la doc 22 est a aligner.
- Etats affiches : la file n'a pas d'etat « envoyee et acceptee » (une saisie acceptee quitte la file, D-154). « Envoyee » signifie lot parti, accuse attendu ; « en cours d'envoi » est affiche pendant l'envoi. Les saisies acceptees sont comptees pour la session.
- Relance manuelle : globale (`syncQueue`), desactivee hors connexion. Une saisie refusee ou a arbitrer n'est pas relancable avec le meme identifiant client (le serveur repondrait « deja recu » avec le meme refus) : la correction passe par une nouvelle saisie (doc 22 section 11), formulaire pre-rempli non fait.
- Abandons : conserves sans limite de duree sur le poste ; aucun bouton de purge (ce serait une suppression). A revoir si le volume devient genant.
- Export : JSON (`sigtb-saisies-hors-ligne-AAAAMMJJ-HHMM.json`) avec le compte, le diagnostic du poste et les saisies du compte (valeurs comprises) ; le nombre de saisies d'autres comptes n'y figure pas.
- Boutons : la regle est centralisee dans `PageFormulaire` et `PageAction`. Les ecrans qui ecrivent hors de ces composants (boutons propres, fenetres heritees, `BoutonBrouillon` de `SaisiesFiche`, `SaisieMetier` qui appelle `saisir_ligne_fiche` sans passer par la file) ne sont pas touches : ils echouent hors connexion avec l'erreur du serveur, comme avant. `SaisieMetier` est donc desactive hors connexion ; le faire passer par `saisirHorsLigne` est un reste.
- Copies : mode client de `PageListe` seulement (les listes en mode serveur, paginees, ne sont pas copiees) ; seules les listes de la doc 22 sont copiees. Un rendu de colonne qui depend d'une autre lecture du module (libelle de site, par exemple) peut afficher « — » sur la copie. Les 50 derniers objets ouverts (pages detail) ne sont pas copies.

## 3. Verifications

| Controle | Resultat |
|---|---|
| `npx tsc --noEmit -p tsconfig.app.json` | 0 erreur |
| `bash scripts/ci-qualite.sh` | 0 erreur typecheck, 0 erreur lint, 15 avertissements (baseline 15), migrations conformes, 0 ecriture directe |
| `npx vitest run` | 79 fichiers, 519 tests verts (+2 a faire, existants), dont 14 dans `horsConnexionT6.test.ts` et 3 tests d'abandon dans `fileHorsLigne.test.ts` (remplacent le test du retrait) |
| E2E complet, premier passage (build de production, `vite preview`) | 179 verts, 0 echec (43,6 min) |
| E2E complet, second passage apres reprise de `saisies-hors-ligne.spec.ts` (4 tests) | interrompu par l'arret du serveur de previsualisation (port partage avec le premier passage, `ERR_CONNECTION_REFUSED`) : 159 verts, 30 echecs ; les 30 rejoues (`--last-failed`, port dedie) : 27 verts, 3 echecs (2 de ce fichier : abandon attendu sur une saisie partie sans accuse, delai d'ouverture ; 1 `stocks-avances` sous charge) |
| Apres correction du test (envoi simule sans accuse : la saisie revient « en attente ») : `saisies-hors-ligne` (4), `hors-ligne` (4), `stocks-avances` (4) | 12 verts |

## 4. Restes

| Point | Raison |
|---|---|
| « Corriger » une saisie refusee (formulaire pre-rempli, nouvel identifiant client) | Depend de chaque formulaire de fiche ; hors de ce lot |
| `SaisieMetier` et `BoutonBrouillon` par la file / par le crochet commun | Composants hors `PageFormulaire` et `PageAction` |
| Copies des fiches du poste et des 50 derniers objets ouverts (doc 22 section 8.2) | Pages detail, non communes |
| Avertissement a la deconnexion avec file non envoyee, effacement des brouillons | Ecran de connexion non modifie |
| T6-08 (tests de sortie contre une vraie base), T6-09, T6-10 a T6-13 | Inchanges (voir T6_MOBILITE.md) |

## 5. Decision proposee : D-205

> **D-205 (proposee, 2026-11-23, branche `transfo/t6-restes`, lot T6 ; non deployee). Saisies hors connexion, actions qui exigent le reseau, copies de lecture.** (1) Page `/mon-compte/saisies-hors-ligne` : saisies du seul compte connecte, etat, motif du serveur, relance, export JSON pour l'assistance ; lien depuis l'indicateur hors ligne. (2) Une saisie de la file n'est jamais supprimee par l'interface : l'abandon, confirme, la passe a l'etat « abandonne », conservee sur le poste et exclue de l'envoi ; refuse pour une saisie envoyee sans accuse. (3) Hors connexion, `PageFormulaire` et `PageAction` desactivent le bouton principal avec « Necessite une connexion », sauf quand l'ecran declare une fonction de la liste blanche `sync_operations_autorisees` passee par la file. (4) Copies de lecture datees des referentiels (engins, chauffeurs, sites, shifts) seulement, par compte, dans une base IndexedDB distincte de la file, effacees a la deconnexion ; affichees hors connexion avec « Hors connexion, donnees du JJ/MM HH:MM », jamais comme actuelles.
