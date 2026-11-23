# Lot T3 (restes : en-tete de statut, delais, parcours J1, guide) : compte rendu

Redige le 2026-11-23 (`date -u`), branche `transfo/t3-restes` creee depuis
`origin/main` (`3e733e3`). Developpe et verifie localement ; non fusionne,
non deploye, aucun acces au serveur de production. Reference :
`lots/T3_VALIDATIONS_ROTATION_FACTURE.md` (T3-02, T3-09, T3-12 a T3-14),
`livraisons/T3_VALIDATIONS.md` section 2, D-196, D-069 reponse 3.

## 1. Livre

| Ticket | Livraison | Preuve |
|---|---|---|
| T3-02 (reste) | En-tete de la fiche du voyage : statut administratif (`v_rotations_statut`, droits du lecteur), pieces manquantes et controles ouverts, chacun avec le lien vers la page d'action (FR, pesee CBG, kilometrage, tare de l'engin, anomalies, reconciliation). Lecture seule. Seule modification de `DetailVoyage` : la prop `resume` de l'en-tete. | `Trips/StatutAdministratifVoyage.tsx`, `Trips/statutAdministratif.ts` (`actionDePiece`) ; vitest `Delais/delais.test.ts` ; E2E `t3-restes.spec.ts` (cas 1) |
| T3-09 (reste) | Page `/admin/delais` « Delais des fiches » : lecture `v_delais_fiches`, ecriture `definir_delai_fiche` (administrateur, motif obligatoire de 3 caracteres, champ vide = aucun delai, aucune valeur pre-remplie ni par defaut), journal `journal_delais_fiches` visible (avant, apres, motif, auteur, date). Non-administrateur : lecture seule annoncee. Une ligne de route dans `catalogue.ts` (droit `settings`), une entree dans `RouteurApp.tsx`. | `Delais/DelaisView.tsx`, `Delais/delais.ts` ; vitest (regroupement, champ heures) ; E2E `t3-restes.spec.ts` (cas 2 : aucune valeur pre-remplie, bouton inactif sans motif, corps envoye exact) |
| T3-12, T3-13 | Parcours J1 de bout en bout contre une vraie base : `scripts/parcours-j1.sh` (rejeu complet des migrations dans le conteneur jetable, refus de tout conteneur hors `sigtb-rejeu-*`) et `scripts/parcours-j1.sql`. Huit comptes de test (`auth.users` de test, roles reels de l'enum, sans mot de passe), jeton simule par `request.jwt.claims`, role `authenticated` : RLS, droits de module et fonctions SECURITY DEFINER de la production. Une transaction par etape, rien n'est annule ; un echec est consigne (code, message) et les etapes suivantes s'executent. Aucune ecriture directe dans une table metier : referentiels compris, tout passe par les fonctions serveur appelees par les ecrans. Branche dans `npm run ci:locale` (avant le rejeu des tests) et `npm run test:j1`. | Rapport `test-results/parcours-j1.txt` (section 2) |
| T3-14 | Guide de saisie J1 ecran par ecran : binomes, referentiels (une fois), exploitation (chaque jour), facturation (fin de periode), statut administratif observe a chaque etape, liste exacte de ce que KOGON doit saisir ou fournir. | `docs/guides/guide-saisie-j1.md` |

Aucune migration, aucun test pgTAP ajoute (plages 20261216* et 150-159 non
utilisees) : le parcours n'a revele aucun maillon serveur defaillant.

## 2. Resultat du parcours J1 (2026-11-23 19:58 UTC, commit `3e733e3` + branche)

Duree totale 569 s, dont 8 s de parcours (le reste : rejeu des 158
migrations sur le poste, charge par d'autres rejeux). 35 etapes, 0 echec.

| n | Acteur (role) | Etape (fonction serveur) | Preuve |
|---|---|---|---|
| 0 | superutilisateur | 8 comptes de test | admin x2, director, operations_manager, logistician, fleet_manager, contract_manager, accountant |
| 1.1 a 1.4 | admin | sites, shift, camion et chauffeur, distance de reference (`definir_site`, `definir_shift`, `definir_vehicule`, `definir_chauffeur`, `definir_distance_reference`) | OK |
| 1.5, 1.6 | chef de parc, admin 2 | tare proposee puis validee par une autre personne | OK ; tare figee sur les voyages (aucune « tare non figee ») |
| 1.7 | charge de contrats | contrat CBG, version 0, tarif 5 USD/t (valeur d'essai), delai de paiement, activation motivee | OK |
| 2.1 a 2.3 | chef d'exploitation | objectif 80 t / 2 voyages ; poste planifie, ouvert, equipe affectee ; presence pointee | OK |
| 3.1, 3.2 | chef d'exploitation | 2 voyages (`creer_voyage`) ; dispatch par la porte de l'ecran (`affecter_voyage`, version lue) | PLANNED puis ASSIGNED |
| 4.1 | chef d'exploitation | FR creee, imprimee, attribuee, remise, remise confirmee | FR-261123-001 `remise_agent` |
| 5.1 | pointeur | 6 etapes du cycle, ticket CBG + BL, livraison, pour chaque voyage | DELIVERED ; statut `incomplete` [FR non validee, distance non validee] |
| 6.1 | pointeur | releves compteur depart, arrivee, fin | charge 51 km, retour 49 km par voyage |
| 7.1, 7.2 | pointeur, chef d'exploitation | FR retournee, 2 lignes, soumise ; controlee (0 ecart) et validee par une autre personne | file de validation du chef : 1 fiche ; `validee` |
| 7.3, 7.4 | chef d'exploitation, DG | shift cloture (`cloturer_shift`) ; cloture validee par une autre personne | 2 voyages, 2 presents, 83 t livrees pour 80 t ciblees ; `valide` |
| 8.0 | chef de parc | tentative de validation de distance | refus attendu : `42501 Droit d'ecriture sur les contrats requis` (constat, section 3) |
| 8.1 | charge de contrats | distances validees (autre personne que l'auteur des releves) | statut `a_controler` (rapprochement a faire) |
| 9.1, 9.2 | charge de contrats | import du releve CBG d'essai, rapprochement | 2 acceptees, 0 rejet ; `concordant=2` |
| 10.1 a 10.3 | charge de contrats | reconciliation ouverte, lignes decidees « facturable », cloturee | voyages ACCEPTED 41 t et 42 t ; 83 t, 2 voyages ; statut `validee` |
| 11.1 | charge de contrats | facture generee et visee (soumise) | `a_signer`, 415.00 USD |
| 11.2 | charge de contrats | tentative de signature par le preparateur | refus attendu : `42501 Seul le Directeur General signe` |
| 11.3 | DG | signature (la facture etait dans sa file) | `signee` |
| 11.4 | charge de contrats | emission | FAC-2026-0001, echeance 2026-12-23 |
| 12.1 | comptable | encaissement du montant total | reste du 0.00 |
| 13.1 | charge de contrats | cloture des rotations par la facture emise (proposee dans sa file) | 2 closes ; statut `cloturee` |
| 14.1 | DG (lecture, RLS) | tracabilite : chaque voyage facture -> ticket CBG, ligne du releve officiel au meme net, releves km, distance validee | 2 voyages complets, aucun sans preuve |
| 14.2 | DG | quantite de chaque ligne = somme des voyages facturables de sa version | 83 x 5 = 415.00 |

## 3. Maillons et constats

Aucun maillon serveur defaillant sur la chaine complete. Constats utiles,
reportes dans le guide :

1. **Validation des distances** : le chef de parc (`fleet_manager`) ne
   peut pas valider une distance (ecriture des contrats exigee, D-043) ; la
   validation revient au charge de contrats, qui ne doit pas etre l'auteur
   des releves. Si le proprietaire veut que le chef de parc valide, c'est un
   droit par utilisateur (`definir_droit_module`, D-036), pas un code.
2. **Presence avant cloture du shift** : la cloture exige la presence de
   chaque membre pointee ; aucun ecran n'appelle `pointer_presence`
   directement, la presence passe par la fiche de presence du poste.
3. **Delai de paiement du contrat** : sans lui, la facture emise n'a pas
   d'echeance (constate a la premiere execution : « echeance non
   calculee ») et le recouvrement ne compte aucun retard.
4. **Ordre des releves de compteur** : un releve de fin de rotation date
   apres le depart de la rotation suivante est refuse (« depasse le releve
   suivant ») ; il se saisit a l'heure de la livraison.
5. **Statut `rapprochee`** : visible seulement entre l'ouverture de la
   reconciliation et la decision « facturable » (qui passe le voyage a
   ACCEPTED, donc `validee`) ; apres le seul rapprochement des pesees, le
   voyage reste `a_controler`.
6. Saisie des lignes de FR : le parcours utilise `saisir_ligne_rotation`
   (porte de la synchronisation mobile, D-103) ; l'ecran de saisie au bureau
   appelle `saisir_fiche_rotation`. Les deux sont des portes serveur de la
   meme fiche ; seule la premiere est rejouee ici.

## 4. Non fait, et pourquoi

1. **Parcours a l'ecran (navigateur sur une pile GoTrue + PostgREST)** :
   non fait. Aucune image PostgREST ni GoTrue n'est presente sur le poste ;
   en telecharger une sort du perimetre « sans rien installer ». Le parcours
   rejoue donc les fonctions serveur appelees par les ecrans, sous les roles
   reels, avec les memes droits que PostgREST (role `authenticated`, claims
   JWT) ; les ecrans eux-memes restent couverts par les E2E sur API simulee.
   Pas suivant : monter `postgrest/postgrest` et `supabase/gotrue` dans le
   reseau du conteneur de rejeu, puis `e2e/reel/j1.spec.ts` (T3-13 complet).
2. **Signature du document officiel FACT-CBG avec cachet** (D-175) : non
   rejouee ; elle suit l'emission et ne change pas la facture (D-137 (10)).
   Option KD-03 toujours a trancher par le proprietaire (D-196 (4)).
3. **T3-11 (binomes de separation, ecran administrateur)** : hors du
   perimetre confie a cette branche ; le guide liste les binomes requis.
4. Mise a jour de la matrice de couverture, des notes de version et du
   registre des decisions : non faite (fichiers reserves a l'agent
   integrateur) ; D-204 proposee ci-dessous.

## 5. Verifications

- `npm run typecheck` : 0 erreur. `npx vitest run` : 510 passes, 2 a faire.
- `bash scripts/ci-qualite.sh`, `bash scripts/rejeu-migrations.sh --tests`,
  E2E `t3-restes`, `voyages`, `routes`, `operations-transport` : voir la PR.
- `bash scripts/parcours-j1.sh` : 35 etapes, 0 echec (section 2).

## 6. Retour arriere

Revert de la PR : aucune migration, aucune donnee. Le parcours ne touche
que le conteneur jetable.

## 7. Decision proposee : D-204

> **D-204** (proposee, 2026-11-23, lot T3, branche `transfo/t3-restes`,
> non deployee). **Parcours J1 contre une vraie base, statut dans la fiche
> du voyage, page des delais.** (1) Le parcours J1 (`scripts/parcours-j1.sh`,
> etape de `npm run ci:locale`) rejoue la chaine J1 complete, des
> referentiels a l'encaissement et a la cloture des rotations, dans le
> conteneur jetable du rejeu, avec des comptes de test aux roles reels et
> les fonctions serveur appelees par les ecrans ; il satisfait D-069
> reponse 3 pour la chaine J1 au niveau serveur ; le parcours a l'ecran sur
> pile GoTrue + PostgREST reste a faire (images non presentes). (2) La fiche
> du voyage montre dans son en-tete le statut administratif, les pieces
> manquantes et le lien vers l'action. (3) Les delais des fiches se saisissent
> a `/admin/delais` (administrateur, motif, journal, aucune valeur par
> defaut). (4) Constat retenu : la validation des distances reste au droit
> d'ecriture des contrats (D-043) ; le chef de parc n'y accede que par un
> droit par utilisateur (D-036), sur decision du proprietaire.
