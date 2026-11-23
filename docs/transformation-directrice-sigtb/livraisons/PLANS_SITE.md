# Plans de site : plans recales, dessin des zones et pistes, import de noms (branche `transfo/plans-site`)

Redige le 2026-11-23 (`date -u`), depuis `origin/main` = `3e733e3`. Fusion et deploiement : non faits.
Fichiers partages (EXECUTION_STATE, EXECUTION_LOG, DECISIONS, `docs/SIGTB_2.0_DECISIONS.md`, CLAUDE.md) non modifies : la decision proposee D-206 (section 5) est a y reporter a la fusion.

## 1. Perimetre et etat

| Point du mandat | Etat | Preuve |
|---|---|---|
| (1) Plans recales : table, image privee, points de calage, affine par moindres carres, erreur par point en metres, seuil parametrable sans valeur par defaut, apercu avec opacite, brouillon / valide, validateur different, journal | TESTE | migration `20261217090000_plans_site.sql`, pgTAP `160_plans_site.test.sql` (47), vitest `src/components/Carte/calage.test.ts`, e2e `e2e/plans-site.spec.ts` |
| (1) Couche Leaflet maison (matrice CSS), choix du plan et de l'opacite dans CarteCommune | TESTE (calcul) ; rendu visuel non verifie sur un vrai plan | `src/components/Carte/CouchePlan.tsx` (`CalquePlanAffine`, `ControlePlans`), vitest `matriceCss` |
| (2) Dessin des polygones et des pistes (clic, deplacement, insertion, retrait, annuler, retablir), ecrit par `enregistrer_zone_site` | TESTE (etat pur) | `src/components/Carte/dessin.ts`, `CoucheDessin.tsx`, branchement dans `GeofencingView.tsx`, vitest |
| (2) Longueur de piste par PostGIS, proposition comme distance de reference, validation par une autre personne (droit contrats), jamais facturee | TESTE | migration `20261217100000_pistes_import_zones.sql`, pgTAP `161_pistes_distances.test.sql` (22) |
| (3) Import CSV de noms de zones a valider, rien cree comme valide | TESTE | meme migration, pgTAP `162_import_zones.test.sql` (16), vitest `lireCsvZones`, e2e |

Aucun etat « Deploye », « Utilisable » ni « Valide ». Aucun plan, aucune coordonnee, aucune zone n'est charge par ce lot.

## 2. Changements

### 2.1 Serveur

- `plans_site` : site, nom, source et date du document, piece jointe (objet `plan_site`, bucket prive `pieces`, D-083), dimensions en pixels, points de calage, transformation, residus, erreurs max et quadratique, seuil applique, opacite par defaut, statut `brouillon` / `valide` / `retire`, auteur, personne qui a cale, validateur, retrait motive. Garde : aucune suppression ; un plan valide ne change plus (opacite et retrait seulement) ; un plan retire est definitif. RLS : lecture dans le perimetre du site ; brouillon et retire reserves a `settings` et a l'administrateur ; plan valide lisible aussi par `gps_tracking` et `trips`.
- `plan_calculer_calage(points)` : affine pixel -> metres Web Mercator (EPSG:3857, repere de Leaflet), moindres carres sur donnees centrees ; points alignes refuses (image ou carte) ; residu de chaque point par `st_distance` sur `geography` (ellipsoide). Trois points : calage exact par construction, `controle = false` (l'ecran le dit et recommande un quatrieme point).
- Ecritures : `creer_plan_site`, `rattacher_image_plan` (image deposee et confirmee, jpeg/png/webp seulement, motif pour remplacer, calage efface), `enregistrer_calage_plan` (recalcule cote serveur, refuse au-dela du seuil), `valider_plan_site` (autre personne que l'auteur **et** que la personne qui a cale ; seuil reverifie), `retirer_plan_site` (motif), `definir_opacite_plan`. Droit : administrateur ou `settings` en ecriture, et `site_permis`.
- Seuil : reglage `plans_calage_erreur_max_m`, ecrit seulement par `definir_seuil_calage_plans` (administrateur, motif, journal). **Aucune valeur posee par la migration** : sans reglage, l'erreur est affichee, rien n'est refuse.
- `journal_cartographie` : append-only (declencheur `geo_trace_immuable`), lecture dans le perimetre.
- Pieces jointes : type `plan_site` ajoute (contrainte, `piece_resoudre_objet`, `piece_objet_lisible`, reprises integrales de `20261203110000` avec une seule branche ajoutee). Depot admis sur un brouillon seulement ; image lisible si le plan l'est.
- Pistes : `longueur_piste_m(zone)` (invocateur, `st_length(geography)`). `propositions_distance_piste` : longueur et kilometres calcules par le serveur a la proposition, version de la piste figee ; `valider_proposition_distance` exige le droit contrats, une autre personne que l'auteur, une piste inchangee (version, longueur, statut) et l'absence de distance active sur le trajet, puis appelle `definir_distance_reference` (source : « Longueur PostGIS de la piste ... »). `rejeter_proposition_distance` : motif ; l'auteur peut retirer la sienne. Aucune `distances_voyage` n'est creee (pgTAP le verifie) : rien n'est facture automatiquement (D-043).
- Import : `zones_a_valider` (lot, rang, site, code, type, libelle, source, statut `a_valider` / `creee` / `rejetee`) ; `importer_zones_a_valider` (500 lignes au plus, lignes invalides rendues avec leur motif, codes deja au referentiel ou deja a valider ecartes) ; `creer_zone_depuis_import` (forme obligatoire, ecrit par `enregistrer_zone_site`, historique D-158) ; `rejeter_zone_importee` (motif).

### 2.2 Interface

- Page **Administration > Plans de site** (`/admin/plans`, droit `settings` ou `trips`) : onglets Plans recales, Pistes et distances, Import de zones.
- Calage : image a gauche (clic = pixel du point actif, numeros poses sur l'image), carte de fond a droite (clic = coordonnees du point actif), tableau des paires (repere, x, y, latitude, longitude modifiables a la main), erreur par point en apercu (navigateur) et telle qu'enregistree (serveur), erreurs max et quadratique, seuil en vigueur, apercu superpose avec reglage d'opacite, journal du plan.
- `CarteCommune` porte par defaut `ControlePlans` (en haut a droite) : choix d'un plan valide et de son opacite, rien d'affiche par defaut, absent si aucun plan valide n'est lisible. Ecrans concernes sans modification : Suivi GPS, Georeperage, Intelligence flotte, Historique des trajets, Jumeau, Evenements terrain, Centre de decisions, Infrastructures.
- Georeperage : bouton « Dessiner sur la carte » dans le formulaire de zone (annuler le geste, retablir, effacer, longueur estimee pour une ligne) ; liste « Depuis la liste importee » qui preremplit site, type, code et libelle et cree la zone par `creer_zone_depuis_import`.

## 3. Verifications

- `npm run typecheck` : 0 erreur.
- `bash scripts/ci-qualite.sh` : typecheck 0, lint 0 erreur et 15 avertissements (baseline 15, aucun ajoute), ordre des migrations conforme, 0 ecriture directe.
- `npx vitest run` : 516 tests verts dont `calage.test.ts` (12 : affine retrouvee, residus, 3 points, refus, matrice CSS, distances, dessin, CSV). Un echec de duree (8,4 s pour 5 s) sur `catalogue.test.ts` en execution complete chargee ; vert seul (2,4 s), fichier non modifie par ce test.
- `bash scripts/rejeu-migrations.sh --tests` : toutes les migrations rejouent, tous les pgTAP verts, dont 160 (47), 161 (22), 162 (16).
- E2E (`E2E_PORT=5291`, build propre a ce worktree) : `plans-site`, `infrastructures`, `routes`, `pieces-jointes`, `flotte` : 12/12. `plans-site.spec.ts` : creation d'un plan, calage par coordonnees saisies sur une **image PNG synthetique generee par le test**, import de zones. Aucune image ni document tiers dans le depot.

## 4. Points de securite a faire relire (revue independante obligatoire : RLS, SECURITY DEFINER, migration)

1. Reprise integrale de `piece_resoudre_objet` et `piece_objet_lisible` : si une autre branche (T3, T6) les redefinit dans une migration posterieure a partir de `20261203110000`, la branche `plan_site` disparait. A verifier a la fusion.
2. Dimensions de l'image declarees par le navigateur (le serveur ne decode pas l'image) : une valeur fausse decale l'affichage, sans effet sur les donnees metier ; les points sont bornes par ces dimensions.
3. `valider_proposition_distance` appelle `definir_distance_reference` depuis une fonction `SECURITY DEFINER` : le droit contrats est controle sur `auth.uid()` (inchange), l'auteur de la distance creee est le valideur.
4. Separation des taches : un plan valide par une autre personne que l'auteur et que la personne qui a cale (contrainte de table et fonction) ; une distance validee par une autre personne que l'auteur de la proposition.
5. Lecture des brouillons limitee a `settings` ; un plan valide est lisible par `gps_tracking` et `trips` du site (image comprise).

### 4.1 Corrections apres relecture independante (2026-11-23)

- `valider_proposition_distance` refuse aussi l'auteur d'une version du trace (creation, modification, reprise) jusqu'a la version proposee (pgTAP 161 : A trace, B propose, A valide -> 42501).
- `valider_plan_site` exige une image deposee et non annulee (pgTAP 160 : image annulee -> 22023).
- `plan_calculer_calage` borne les pixels a 0..40000 (22023), comme l'ecran.
- `journal_cartographie` : journal des plans et du seuil lu par `settings` (ou l'administrateur) seulement ; journal d'une proposition de distance lu par les deux sites, comme la proposition (pgTAP 160 et 161).
- `importer_zones_a_valider` : refus neutre « code indisponible » (n'indique pas le site), import concurrent capture (violation d'unicite) sans faire echouer le lot.
- Tests ajoutes : plan cale par B puis valide par l'auteur A (refus), distance active existante (23505), lecture `storage.objects` de l'image d'un brouillon refusee au lecteur GPS (image du plan valide lisible).
- pgTAP : 160 (53), 161 (27), 162 (16).

## 5. Decision proposee D-206

**D-206 (proposee). Plans de site recales, dessin des zones et pistes, noms de zones importes.** Un plan (CBG, exploitation) est une image privee (piece jointe D-083) recalee par une transformation affine vers Web Mercator, calculee par le serveur par moindres carres ; l'erreur residuelle de chaque point est mesuree en metres par PostGIS et affichee ; un seuil `plans_calage_erreur_max_m`, pose seulement par l'administrateur (motive), fait refuser calage et validation au-dela ; sans seuil, rien n'est refuse. Un plan est valide par une autre personne que son auteur et que la personne qui l'a cale ; valide, il est fige (opacite et retrait motive seulement) et peut etre superpose a toute carte commune, jamais par defaut. Les zones et pistes se dessinent sur la carte et s'ecrivent par `enregistrer_zone_site` ; la longueur d'une piste est celle de PostGIS (`st_length` sur geography) ; proposee comme distance de reference, elle est validee par une autre personne sous droit contrats et n'est jamais facturee automatiquement (D-043). Une liste de noms importee reste « a valider » tant que la forme n'est pas dessinee. Retour arriere : revert de la PR ; les tables ajoutees ne sont lues par aucun calcul de facturation.

## 6. Guide court pour le proprietaire : charger un plan CBG et le recaler

Prerequis : un compte avec le droit `settings` en ecriture sur le site ; une deuxieme personne pour valider.

1. **Preparer l'image.** Le plan doit etre une image jpeg, png ou webp de 10 Mo au plus. Un PDF se convertit en image (export « image » du lecteur PDF, 150 a 200 ppp suffisent) ; recadrer sur la zone utile si le fichier est trop lourd. Ne pas pivoter ni deformer l'image : le calage s'en charge.
2. **Creer le plan.** Administration > Plans de site > « Nouveau plan » : site, nom (ex. « Plan CBG piste nord »), source (qui l'a remis, reference du document), date du document si elle figure sur le plan.
3. **Deposer l'image.** Cliquer le plan dans la liste, puis « Image du plan ».
4. **Choisir 4 reperes** visibles a la fois sur le plan et sur la carte de fond, **eloignes les uns des autres** et **non alignes**, idealement vers les coins du plan : centres de villages (Hamdallaye, Kagneka, Parawi, Boundou Wande, par exemple), carrefours de pistes, pont, angle d'une installation. Trois suffisent pour calculer, mais seul un quatrieme permet de mesurer l'erreur.
5. **Poser chaque paire.** « Ajouter une paire de points », saisir le nom du repere, cliquer le repere sur l'image, puis le meme repere sur la carte (zoomer avant de cliquer). Si les coordonnees d'un repere sont connues (releve GPS sur place), les saisir directement dans les colonnes latitude et longitude : c'est plus precis qu'un clic sur la carte.
6. **Lire l'erreur.** Le tableau donne l'erreur de chaque point en metres. Un point beaucoup plus faux que les autres est souvent mal clique : le corriger ou le retirer, et en ajouter un autre. Cocher « Apercu superpose » et jouer sur l'opacite pour verifier que pistes et villages du plan tombent sur ceux de la carte.
7. **Enregistrer le calage**, puis demander a une **autre personne** d'ouvrir le plan et de cliquer « Valider le plan ». Le plan valide apparait alors dans le choix « Plan de site » en haut a droite des cartes (Suivi GPS, Georeperage...).
8. **Optionnel : fixer un seuil d'erreur** (administrateur, Plans de site, « modifier » a cote du seuil), par exemple apres quelques calages, quand l'ordre de grandeur de l'erreur atteignable est connu. SIGTB n'en propose pas.
9. **Dessiner les zones et les pistes** dans Flotte > Georeperage (« Zone ou voie », « Dessiner sur la carte », en suivant le plan superpose). Pour une piste, la longueur PostGIS peut ensuite etre proposee comme distance de reference (Plans de site > Pistes et distances), validee par une personne du service contrats.
10. **Liste de noms** : si CBG fournit la liste des zones (code, type, libelle), l'importer dans Plans de site > Import de zones ; chaque nom attend ensuite que sa forme soit dessinee.

Le plan CBG lui-meme n'est jamais versionne dans le depot : il ne vit que dans le stockage prive du serveur.

## 7. Restes

- Ecran Dispatch : il n'utilise pas `CarteCommune` (fichier du lot T4 non modifie) ; le plan s'y affichera quand il passera a la carte commune.
- Rendu visuel du calque a verifier sur un vrai plan et sur tablette (animation de zoom : le plan est masque pendant l'animation puis replace).
- Reprise des fonctions pieces jointes a surveiller a la fusion (section 4, point 1).
- Revue independante a mener avant fusion (RLS, SECURITY DEFINER, migrations).
