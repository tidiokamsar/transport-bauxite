# Reenregistrement d'un appareil (branche `fix/reenregistrement-appareil`)

Redige le 2026-11-24 (`date -u`), depuis `origin/main` = `d8ca379`. Fusion et deploiement : non faits. Aucune migration. Repertoire `android/` lu, non modifie.
Fichiers partages (`docs/SIGTB_2.0_DECISIONS.md`, CLAUDE.md, plan maitre) non modifies : la decision proposee (section 5) est a y reporter a la fusion.

## 1. Defaut constate en production

Le proprietaire a revoque son telephone (appareil « Tidiane portable », statut `revoque`), puis a cree de nouvelles invitations depuis « Inviter un appareil ». Le telephone ne peut pas se reenregistrer.

Cause : `InvitationAppareil.tsx` appelait `appareil_creer_invitation` sans `p_appareil`. L'invitation etait donc pour un appareil neuf, et `appareil_echanger_invitation` (`supabase/migrations/20261202090000_appareils.sql`, branche `i.appareil_id IS NULL`) refuse un identifiant materiel deja connu : « Identifiant materiel deja enregistre : demander une invitation de reenregistrement » (code 23505). Le serveur sait reenregistrer (invitation avec `p_appareil` : appareil revoque remis en `en_attente`, nouveau jeton, historique conserve), mais aucune interface ne le proposait.

Message affiche par l'application Android sur ce refus (constate dans `android/app/src/main/java/gn/sigtb/terrain/Terrain.kt`, fonction `enregistrer`, cas `r.code == "23505"`) :

> Tablette deja enregistree : demander une invitation de reenregistrement

L'ecran web, lui, ne voyait rien : le code etait cree sans erreur.

## 2. Changements

| Objet | Etat | Preuve |
|---|---|---|
| Fiche d'un appareil : action « Réenregistrer (nouveau code) » pour les statuts `revoque`, `en_attente`, `actif` (reinstallation de l'application) ; absente pour `suspendu` et `remplace` | TESTE (vitest, e2e) | `DetailAppareil.tsx`, `refusReenregistrement` (`appareils.ts`) |
| Champ « Réenregistrement » dans l'onglet Informations : « Possible ... » ou la raison du refus et la marche a suivre (suspendu : réactiver d'abord ; remplacé : retrait définitif, decision consignee requise) | TESTE (e2e) | idem |
| Page `/flotte/appareils/<id>/reenregistrer` : invitation pre-remplie (type verrouille, site de l'appareil, libelle de la derniere invitation de l'appareil, a defaut son identifiant materiel), appel `appareil_creer_invitation` avec `p_appareil`, code et expiration affiches, consigne pour le telephone | TESTE (e2e : corps de l'appel verifie) | `InvitationAppareil.tsx` (prop `appareilId`), `AppareilsView.tsx` |
| Adresse saisie a la main pour un appareil suspendu ou remplace : refus explique, aucun appel serveur | TESTE (e2e) | idem |
| « Inviter un appareil » (nouvel appareil) : encadre « Ce téléphone a déjà été enregistré ? ... » avec lien vers la liste filtree des appareils revoques (`?f.statut=revoque`) ; l'appel reste sans `p_appareil` | TESTE (e2e) | `InvitationAppareil.tsx`, `REQUETE_REVOQUES` |

Lecture ajoutee : `appareils_invitations.libelle` (colonne deja accordee a `authenticated`, politique `appareils_peut_gerer() AND site_permis(site_id)`), pour pre-remplir le libelle. Aucune ecriture directe : la seule ecriture reste la fonction serveur `appareil_creer_invitation`, qui verifie droit, perimetre, statut et type.

Limite connue : l'identifiant materiel du telephone est `Settings.Secure.ANDROID_ID`, propre a la cle de signature de l'APK. Un APK signe par une autre cle (APK de debug reconstruit sur un autre poste) donne un autre identifiant : le telephone est alors un appareil neuf pour le serveur, et c'est « Inviter un appareil » qui convient (l'ancienne fiche reste revoquee). Une invitation de reenregistrement serait refusee dans ce cas (« Cette invitation est reservee a un autre appareil »).

## 3. Controles

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur |
| `bash scripts/ci-qualite.sh` | typecheck 0, lint 0 erreur et 12 avertissements (baseline 12), ordre des migrations conforme, 0 ecriture directe |
| `npx vitest run` | 585 reussis, 1 echec, 2 a faire (89 fichiers, dont 9 nouveaux tests `appareils.test.ts`). L'echec, `fileHorsLigne.test.ts` (liste blanche contre migrations), est hors perimetre : le fichier seul passe (14/14), echec observe sous charge pendant l'execution complete |
| `E2E_PORT=5451 E2E_OUT_DIR=dist-e2e-reenr npx playwright test e2e/reenregistrement-appareil.spec.ts` | 3 reussis sur 3 |

## 4. Guide pour le proprietaire : reenregistrer le telephone maintenant

Apres deploiement de cette branche :

1. Dans SIGTB, menu Flotte, Appareils. Filtrer l'etat « Révoqué » et ouvrir la fiche du telephone (« Tidiane portable »).
2. Cliquer « Réenregistrer (nouveau code) ». Verifier le site et le libelle, puis « Créer le code de réenregistrement ».
3. Noter le code (XXXX-XXXX-XXXX) : il n'est affiche qu'une fois et vaut 15 minutes par defaut.
4. Sur le telephone, dans l'application SIGTB Terrain : bouton « Reenregistrer avec un nouveau code », saisir le code, puis « Enregistrer la tablette ». Si l'application a ete reinstallee, l'ecran d'enregistrement s'affiche directement : y saisir le code.
5. Dans SIGTB, la fiche repasse « En attente » ; l'associer ensuite a un camion si besoin (« Associer à un camion »).

Les invitations de nouvel appareil deja creees pour ce telephone sont inutiles : elles expirent seules (ou s'annulent par la fonction serveur `appareil_annuler_invitation`).

Si le telephone affiche « Cette invitation est reservee a un autre appareil », son identifiant materiel a change (voir la limite en section 2) : utiliser alors « Inviter un appareil ».

Avant deploiement, le meme resultat s'obtient par la fonction serveur, en SQL, par un compte administrateur ou chef de parc : `select * from appareil_creer_invitation('tablette', <site>, 'Tidiane portable', null, <id de l'appareil>);`

## 5. Decision proposee D-220

**D-220 (proposee) : reenregistrement d'un appareil depuis sa fiche.** Un appareil deja connu du serveur (meme identifiant materiel) ne se reenregistre que par une invitation liee a sa fiche (`appareil_creer_invitation` avec `p_appareil`), proposee par l'action « Réenregistrer (nouveau code) » pour les statuts revoque, en attente et actif. Un appareil suspendu se reactive d'abord ; un appareil remplace est retire definitivement et son identifiant reste reserve a sa fiche (une remise en service exigerait une decision consignee). L'invitation d'un nouvel appareil rappelle cette regle et renvoie vers la liste des appareils revoques. Aucune modification du serveur.
