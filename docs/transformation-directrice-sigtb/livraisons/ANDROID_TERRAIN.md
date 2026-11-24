# Application Android de terrain : saisies structurees, correction, mise a jour integree (branche `transfo/android-terrain`)

Redige le 2026-11-24 (`date -u` : 2026-11-24 01:07 UTC au depart), depuis `origin/main` = `706fa6f`, rebasee sur `a561f67` (D-212, D-220) avant ouverture de la PR. Fusion et deploiement : NON faits (hors mandat). APK de debug produite, ni deposee sur le serveur ni commitee.
Une migration additive (`20261222090000_android_terrain.sql`), un fichier pgTAP (`205_android_terrain.test.sql`). `src/components/Appareils/` et le design web non touches.
Fichiers partages (EXECUTION_STATE, EXECUTION_LOG, DECISIONS, `docs/SIGTB_2.0_DECISIONS.md`, CLAUDE.md) non modifies : la decision proposee (section 8) est a y reporter a la fusion.

## 1. Inventaire avant ce lot

### 1.1 Ce que faisait l'application (APK 0.1.0)

| Fonction | Porte serveur | Etat |
|---|---|---|
| Enregistrement par code d'invitation ou QR, jeton dans le coffre Android | `appareil_echanger_invitation`, `appareil_authentifier`, `appareil_renouveler_jeton` | Developpe (D-152) |
| Service chauffeur : nom choisi, code a 6 chiffres | `appareil_chauffeurs_affectes`, `appareil_ouvrir_service`, `appareil_fermer_service`, `appareil_etat_service` | Developpe (D-157) |
| GPS en service au premier plan, file Room, lots idempotents | `appareil_envoyer_positions` | Developpe (D-156) |
| Declarations : panne, accident, anomalie, probleme de chargement, pause, arrivee, 3 photos | `appareil_synchroniser` -> `declarer_evenement_terrain`, `declarer_pause`, `declarer_arrivee` ; `appareil_enregistrer_piece`, `appareil_confirmer_piece` | Developpe (D-159, D-083) |
| Diagnostic (synchro, file, GPS, batterie, permissions), sante | `appareil_diagnostic` | Developpe (D-198) |
| Ecran « Mise a jour requise » (lien navigateur) | refus PT426 des portes de synchronisation | Developpe (D-210) |

Aucune saisie de pesee, de compteur, de carburant ni d'immobilisation ; aucune correction d'une saisie refusee ; mise a jour = telechargement manuel par le navigateur.

### 1.2 Fonctions serveur de saisie terrain existantes

| Fonction | Emetteur autorise (liste blanche) | Utilisable par la tablette ? |
|---|---|---|
| `saisir_ligne_rotation` (FR : voyage, ticket, km) | compte | Non : exige `auth.uid()` et `has_module_write` |
| `saisir_pointage_fiche` (FP) | compte | Non (idem) |
| `saisir_ligne_carburant` (FC, distribution) | compte | Non (idem) |
| `saisir_ligne_fiche` (FIMM, FRET, FM, FSEC, FACC, FINC, FENV, D-105) dont `declarer_immobilisation`, `cloturer_immobilisation`, `demander_intervention_loueur`, `declarer_incident` | compte | Non (idem) |
| `saisir_releve_terrain_kogon` (pesee terrain, D-081) | compte | Non (idem) |
| `enregistrer_brouillon_fiche` | compte | Non |
| `declarer_evenement_terrain`, `declarer_pause`, `declarer_arrivee` | appareil, compte | Oui (deja utilisees) |

Constat : la tablette n'a pas de session de compte (decision du 2026-11-22, D-157) ; ouvrir au jeton d'appareil une fonction qui ecrit une piece metier (ticket, ligne FC, immobilisation) contournerait les droits par module et le principe « le systeme recommande, l'humain decide ». Le lot reprend donc le modele D-159 : la tablette declare un **fait date et structure** (`evenements_operationnels.donnees`), avec sa photo, que le bureau qualifie puis rattache a la piece metier (`objet_type` immobilisation, voyage, fiche). Aucune piece metier n'est creee par la tablette.

## 2. Fonctions ajoutees (ordre des jalons J1 puis J2)

### 2.1 Serveur (migration `20261222090000_android_terrain.sql`, additive, idempotente)

| Fonction (SECURITY DEFINER, `search_path = ''`, executable par `service_role` seul : atteinte par `appareil_synchroniser`) | Jalon | Regles serveur (refus 22023 = refus metier, non renvoyable) | Ecarts consignes dans `donnees.incoherences`, jamais corriges |
|---|---|---|---|
| `appareil_declarer_ticket_pesee` | J1 | numero 1 a 50 caracteres ; unite `t` ou `kg` (celle du ticket) ; poids > 0 ; net seul, ou brut et tare ensemble ; tare < brut ; si les trois sont saisis, net = brut - tare exactement | numero deja declare pour ce camion ; voyage d'un autre camion ; chauffeur different du service |
| `appareil_declarer_releve_compteur` | J1 (km), J2 (heures) | unite `km` ou `heure` ; moment (prise de poste, fin de poste, plein, autre) ; valeur >= 0 | valeur inferieure au releve precedent ou superieure au releve suivant de meme unite (releves arrives dans le desordre ; valeurs voisines conservees) |
| `appareil_declarer_reception_carburant` | J2 | litres > 0 ; bon 50 caracteres au plus ; compteur et unite ensemble | |
| `appareil_declarer_immobilisation` | J2 | phase `debut` (cause requise, valeurs exactes de `immobilisations.cause`) ou `fin` | fin sans debut declare ; second debut ; etat « immobilisation ouverte au serveur » informatif |
| `appareil_listes_terrain()` | J1, J2 | listes de choix de la tablette avec `serveur_le` : causes, unites, moments, voyages des dernieres 24 h du SEUL camion associe | |
| `terrain_saisie_creer`, `terrain_saisie_existante` (internes, `service_role` seulement) | | jeton exige d'abord (28000), appareil actif, camion associe a l'heure de capture (P0001), chauffeur du service ouvert, heure de capture non future, position seulement avec son heure ; idempotence (appareil, client_id), client_id deja employe pour un autre type = conflit 23505 ; journal `creation` | |
| `terrain_causes_immobilisation`, `terrain_reference_valide`, `terrain_nombre_fini` (internes, sans SECURITY DEFINER) | | `terrain_nombre_fini` : chaque parametre numerique (poids, valeur, litres, compteur, precision) refuse NaN, Infinity et -Infinity (22023) | |

Types d'evenements ajoutes (`declarable_terrain`, decision D-221) : `ticket_pesee` et `releve_compteur` (module trips), `reception_carburant` (fuel), `immobilisation_debut` et `immobilisation_fin` (maintenance) ; tous `a_qualifier`. Ils n'entrent pas dans `declarer_evenement_terrain` (liste de types fermee).

Liste blanche `sync_operations_autorisees` : les quatre fonctions, **emetteur `appareil` seul** (la porte des comptes les refuse : `operation_interdite`), regle `arbitrage` pour les conflits 23505, 23503, 40001 ; une valeur refusee (22023) est un **refus** corrigeable par une nouvelle saisie liee (D-210, `corrige_client_id`).

Lecture au bureau : vue existante `v_evenements_operationnels` (perimetre site et camion, D-151 pour les positions), photos comprises (`nb_pieces`) ; qualification et rattachement par les fonctions D-159 existantes.

### 2.2 Application (APK 0.2.0, versionCode 2)

| Ecran | Contenu |
|---|---|
| Accueil par profil | Premier choix « Qui utilise cette tablette ? » : Chauffeur (service, ticket, km, carburant, incidents, immobilisation), Pointeur (compteur d'heures, immobilisation, carburant), Peseur (ticket de pesee). Presentation seulement (aucun droit), modifiable a tout moment |
| Ticket de pesee | Numero, unite (liste du serveur), net ou brut et tare tels qu'ecrits (rien n'est calcule), voyage (liste des voyages du camion, voyage en cours par defaut, « sans voyage »), observation, 3 photos (ticket) |
| Releve de compteur | Compteur (km ou heures), moment, valeur ; photo du compteur |
| Carburant recu | Litres, bon, compteur facultatif et son unite ; photo du bon |
| Immobilisation | Debut (cause) ou fin (remise en service) |
| Mes saisies | Toute la file locale : sur la tablette, envoyee avec photo en cours, confirmee, refusee (motif du serveur), a arbitrer, corrigee ; « A corriger » en tete avec bouton « Corriger » |
| Correction | Formulaire d'origine pre-rempli des valeurs saisies, motif rappele, envoi = nouvelle saisie (nouveau client_id) avec `corrige_client_id` ; originale passee a « remplacee » dans la meme transaction Room que l'ecriture de la correction ; jamais effacee |
| Mise a jour | Voir section 3 |
| Bandeaux | Hors connexion (nombre en attente), saisies refusees a corriger, nouvelle version disponible, mise a jour requise (D-210, bouton d'installation integree + secours navigateur) |
| Diagnostic | Version et code, copie des listes (heure), derniere lecture des listes, derniere verification de version ; « Mes saisies », « Actualiser les listes » |

Saisie hors ligne : meme file Room que les declarations (table `declarations`, colonnes ajoutees `valeurs`, `corrige_client_id`, `remplacee_par`, `code_refus` par la migration Room 1 -> 2, ajout de colonnes seulement), meme porte `appareil_synchroniser`, meme idempotence par client_id, memes photos (D-083). Listes de choix copiees avec l'heure du serveur ; sans copie, le formulaire qui en depend reste bloque avec « Listes non recues : connecter la tablette puis actualiser » (aucune liste inventee).

Accessibilite : boutons de 60 a 96 dp, texte de 15 a 28 sp, titres annonces (`heading`), choix annonces (`selected`), orange assombri a `#8A5100` (5,9:1 sur blanc ; l'ancien `#B86E00` faisait 3,9:1), progression du telechargement decrite.

## 3. Mise a jour integree sans desinstaller

1. Lecture de `/telechargements/sigtb-terrain.json` (format de `src/components/Auth/telechargement.ts` : `version`, `taille_octets`, `sha256`, `publie_le`, facultatifs `signature`, `android_minimum` ; acceptes en plus : `version_code`, `url`). Fiche incomplete ou mal formee : rien n'est propose. A l'ouverture et par la surveillance (15 min) au plus toutes les 6 h, ou sur « Verifier maintenant ».
2. Comparaison des versions avec la regle du serveur `version_application_rang` (1 a 4 nombres de tete, « 0.1.0-debug » = 0.1.0, « 0.10 » > « 0.9 ») : proposee seulement si plus recente.
3. Adresse de l'APK : `url` de la fiche seulement si elle reste sur le serveur du build (meme schema, hote, port) sous `/telechargements/` et finit par `.apk` ; sinon refus ; sans `url` : `/telechargements/sigtb-terrain.apk` (D-207).
4. Autorisation « Installer des applications inconnues » (`REQUEST_INSTALL_PACKAGES`) : etat relu toutes les 5 s, guidage en trois etapes et bouton vers la page Android de SIGTB Terrain.
5. Telechargement dans le stockage prive (`files/maj`), empreinte SHA-256 calculee au fil de l'eau, arret des que la taille annoncee est depassee ; **taille ou SHA-256 different : fichier efface, rien n'est installe**.
6. Controle du paquet (`PackageManager`) : meme application `gn.sigtb.terrain`, versionCode strictement superieur, meme certificat de signature (empreintes SHA-256) ; sinon refus motive.
7. Installation par-dessus avec `PackageInstaller` (session, `MODE_FULL_INSTALL`) ; Android demande la confirmation (application installee hors magasin) ; resultat dans `RecepteurInstallation` (confirmation ouverte, succes, annulation, refus de signature ou de version).
8. Au redemarrage du processus : APK telechargees et proposition devenues sans objet effacees ; `MY_PACKAGE_REPLACED` relance le service (existant).

Conservation : une installation par-dessus garde la base Room (positions, saisies, photos en attente), l'etat local (enregistrement, service) et le coffre (jeton). La migration Room 1 -> 2 ajoute des colonnes sans rien recreer (verifiee contre les schemas exportes).

**Cle de signature (a lire avant toute diffusion).** L'APK actuelle est signee avec la **cle de debug** du poste qui l'a construite (`%USERPROFILE%\.android\debug.keystore`, certificat « CN=Android Debug »). Android n'accepte une mise a jour par-dessus que si elle porte la meme cle : toutes les APK d'une serie doivent etre construites sur le meme poste. Le passage a la cle de diffusion du proprietaire (`SIGTB_SIGNATURE`, release) imposera **une desinstallation, une seule fois** : envoyer d'abord toutes les saisies en attente (Diagnostic : file a zero), desinstaller, installer l'APK release, reenregistrer la tablette par un nouveau code d'invitation. Ensuite, toutes les mises a jour passent par-dessus.

Ecran « Mise a jour requise » (D-210) : le bouton principal ouvre l'ecran de mise a jour integree ; le lien navigateur reste en secours.

## 4. Controles

| Controle | Resultat |
|---|---|
| Android `construire-apk-debug.ps1` (`testDebugUnitTest assembleDebug`) | BUILD SUCCESSFUL (dernier passage apres revue) ; 77 tests JVM, 0 echec (48 existants + 29 nouveaux : `SaisiesTerrainTest` 11, `MiseAJourIntegreeTest` 9, `CorrectionsEtProfilsTest` 6, `ContratServeurTest` 2, `MigrationsBaseTest` 1). Un premier passage avait 1 echec (`CorrectionsEtProfilsTest`, ligne 26) : test modifie pendant la compilation, vert au second passage |
| APK de debug 0.2.0 (versionCode 2), apres revue et fusion de `origin/main` (`cb243ea`) | 30 754 723 octets, SHA-256 `ad30a486506638c9134e07d2d2b011fdf728b516801fdb124dbd4e8ec5fd5357`, certificat « CN=Android Debug » ; construite SANS `-AnonKey` (essais d'interface seulement : l'APK finale est construite au deploiement avec la cle lue sur le serveur) ; non commitee, non deposee, non installee ; fiche `sigtb-terrain.json` ecrite a cote dans `android/app/build/outputs/apk/debug/` |
| `npm run typecheck` | 0 erreur |
| `bash scripts/ci-qualite.sh` | 0 erreur typecheck, 0 erreur lint, 12 avertissements (baseline 12), ordre des migrations conforme, 0 ecriture directe |
| `npx vitest run` | Apres fusion de `origin/main` : 90 fichiers, 600 tests verts (+2 a faire, existants) ; test « liste blanche locale alignee » adapte : les fonctions reservees a l'appareil sont exclues de la file de la PWA |
| `bash scripts/rejeu-migrations.sh --tests` (lance seul) | Apres revue et fusion de `origin/main` (`cb243ea`), aucun autre rejeu en cours (`docker ps`) : 163 migrations, 0 echec ; 111 fichiers pgTAP, 3 411 assertions, 0 echec, dont `205_android_terrain` 57. Passage precedent apres rebase sur `a561f67` : 3 402 assertions, 205 : 48 (passage avant rebase : 162 migrations, 110 fichiers, 3 394 assertions, 0 echec). Un premier passage (fonctions nommees `declarer_*`) echouait au test permanent `91_securite_globale` (fonction executable sans compte hors liste blanche) : fonctions renommees `appareil_declarer_*`, convention des API a jeton, test 91 inchange |

### 4.1 Revue independante (2026-11-24) : corrections sur la meme branche

| Constat | Correction | Preuve |
|---|---|---|
| I-1 NaN et Infinity acceptes (`NaN <= 0` est faux), y compris par la porte | `terrain_nombre_fini(n)` applique a chaque parametre numerique (poids, valeur, litres, compteur, precision), refus 22023 | pgTAP 205 : poids NaN, brut Infinity, compteur Infinity, litres NaN, compteur -Infinity, poids « NaN » par `appareil_synchroniser` |
| M-1 client_id reutilise pour un autre type renvoyait l'evenement d'un autre type | `terrain_saisie_existante(client_id, type)` : type different = 23505 ; meme controle dans `terrain_saisie_creer` | pgTAP 205 |
| M-2 appel RPC direct par `anon` contournant la garde de version et l'archive | EXECUTE retire a `anon` et `authenticated` (service_role seul) ; l'APK n'appelle ces fonctions que par `appareil_synchroniser` (`Routes.kt`, `ApiTerrainHttp.kt`) | pgTAP 205 : droits, appel direct anon et compte refuses 42501 |
| M-3 releve compare au seul precedent | Comparaison aussi au premier releve de capture posterieure (`compteur_superieur_au_releve_suivant`, `valeur_suivante`) | pgTAP 205 : releve arrive dans le desordre |
| M-5 redirections suivies au telechargement | `followRedirects(false)`, `followSslRedirects(false)` : une redirection = refus | code (`maj/Installateur.kt`) |
| M-4 plafonds de plausibilite | Non requis : note dans les restes | section 6 |

### 4.2 Construction de l'APK finale (au deploiement, par le coordinateur)

Depuis `android/`, sur le poste qui a construit les APK deja installees (meme `debug.keystore`) :

```powershell
.\construire-apk-debug.ps1 -AnonKey '<valeur de VITE_SUPABASE_ANON_KEY lue sur le serveur>' -Url 'https://sigtb.infranetgn.com'
```

Fichiers produits (ignores par git) : `android/app/build/outputs/apk/debug/app-debug.apk` (a deposer sous le nom `sigtb-terrain.apk`) et `android/app/build/outputs/apk/debug/sigtb-terrain.json`. Contenu attendu de la fiche (taille et empreinte de l'APK reellement construite, heure de construction en UTC) :

```json
{
  "version": "0.2.0",
  "version_code": 2,
  "taille_octets": <taille en octets de l'APK construite>,
  "sha256": "<SHA-256 en minuscules de l'APK construite>",
  "publie_le": "<AAAA-MM-JJTHH:MM:SSZ>",
  "signature": "debug",
  "android_minimum": "10"
}
```

La cle n'est ecrite dans aucun fichier : elle passe en propriete Gradle (`-PSIGTB_ANON_KEY`) et finit dans `BuildConfig` de l'APK seulement. Une APK construite avec la cle a une autre taille et une autre empreinte que celle de ce compte rendu.

## 5. Points de securite a faire relire (revue independante)

1. Quatre fonctions SECURITY DEFINER **non executables par `anon` ni `authenticated`** (revue M-2) : la tablette ne les atteint que par `appareil_synchroniser` (garde de version D-210, archive `sync_mobile_operations`, idempotence) ; `Routes.kt` ne les appelle jamais directement. Jeton controle en premier (`terrain_saisie_existante` puis `gps_appareil_requete`), appareil actif, camion et site fixes par le serveur depuis l'association a l'heure de capture, chauffeur depuis le service ; aucune valeur d'identite lue dans les parametres (chauffeur et voyage declares seulement consignes). Nombres non finis refuses (revue I-1).
2. `appareil_listes_terrain` : lecture bornee au camion associe (voyages des dernieres 24 h, 20 au plus, reference et etat seulement) ; aucune donnee d'un autre camion ni du site.
3. Aucune ecriture dans une table metier (tickets, carburant, pointages, immobilisations) : pgTAP le verifie ; le rattachement reste humain (D-159).
4. Liste blanche : emetteur `appareil` seul ; la porte des comptes refuse ces fonctions (pgTAP). La PWA ne charge plus que les fonctions ouvertes aux comptes (`emetteurs @> {compte}`).
5. `terrain_saisie_creer`, `terrain_saisie_existante` et `terrain_nombre_fini` fermees a `anon` et `authenticated` (appel interne seulement).
6. Heure de capture fournie par la tablette (non future, tolerance `gps_tolerance_futur_secondes`) : un appareil peut declarer une heure passee arbitraire, comme pour D-159 ; le bureau voit capture et reception.
7. Mise a jour : refus de tout hote autre que le serveur du build ; SHA-256 et taille de la fiche ; paquet, version et certificat controles avant `PackageInstaller` ; fichier prive a l'application ; aucune redirection HTTP suivie au telechargement (revue M-5). La fiche JSON et l'APK sont servies par le meme serveur : un attaquant qui controle `/telechargements/` peut publier une fiche coherente, mais pas une APK signee par la cle installee (Android et le controle de certificat la refusent).
8. `REQUEST_INSTALL_PACKAGES` : permission sensible ; distribution hors Play (APK ou MDM), sans incidence de politique Play.

## 6. Restes

| Point | Raison |
|---|---|
| Essai sur telephone ou tablette reelle (installation, mise a jour par-dessus, PackageInstaller, autorisation « sources inconnues ») | Aucun appareil ici (KD-15) ; tests JVM seulement. Guide en section 9 |
| Ecran web de qualification dedie aux nouveaux types (valeurs de `donnees` en colonnes, rattachement en un geste au ticket ou a la ligne FC) | La vue et la qualification D-159 existantes les montrent (`donnees` brut) ; design web hors de ce lot |
| Poste de pesee fixe non associe a un camion (le peseur declare pour plusieurs camions) | La tablette ecrit pour son seul camion associe (`appareil_non_associe` sinon) ; une saisie pour un autre camion exigerait une decision (liste des camions du site au jeton) |
| Saisies metier directes par la tablette (FC, FP, FIMM au moteur des fiches) | Exigent un compte ; hors du modele jeton d'appareil (decision proposee : non) |
| Choix « arret de la collecte GPS sur refus de version » (D-210) | Inchange : `VERSION_REFUSEE` arrete encore positions et collecte jusqu'a la mise a jour |
| Libelle « Note d'information : Signee » quand la note n'est plus exigee (D-212) | Le serveur renvoie `chauffeur_note_geoloc_valide`, vrai si la note n'est pas exigee : collecte et service corrects, libelle a nuancer (« signee ou non exigee ») |
| Signature release et premiere desinstallation | Cle du proprietaire a fournir (`SIGTB_SIGNATURE`) |
| Plafonds de plausibilite (poids, litres, compteur maximaux) | Non requis par la revue (M-4) ; aucune valeur inventee : seuils a fixer par le proprietaire (reglage), puis controle serveur |
| Depot de l'APK 0.2.0 et de sa fiche sur le serveur | Hors mandat (ne pas deposer) ; la fiche est ecrite a cote de l'APK par `construire-apk-debug.ps1` |

## 7. Retour arriere

Serveur : les fonctions et types ajoutes sont inertes sans tablette 0.2.0 ; desactiver par `UPDATE public.sync_operations_autorisees SET actif = false WHERE decision = 'D-221'` (migration). Application : reinstaller l'APK 0.1.0 par-dessus est refuse par Android (versionCode inferieur) ; une regression se corrige par une 0.2.1. La base Room version 2 n'est pas relue par la 0.1.0.

## 8. Decision proposee : D-221

> **D-221 (proposee, 2026-11-24, branche `transfo/android-terrain` ; non deployee). Application Android de terrain : saisies structurees, correction, mise a jour integree.** (1) La tablette declare, par son jeton et la porte `appareil_synchroniser`, quatre saisies structurees : ticket de pesee (numero, poids dans l'unite du ticket), releve de compteur (km ou heures), carburant recu (litres, bon, compteur), debut ou fin d'immobilisation (cause de `immobilisations.cause`), chacune avec photos (D-083). Ce sont des evenements a qualifier (D-159) : camion, site et chauffeur fixes par le serveur, valeurs conservees telles que saisies, valeur impossible refusee, ecart avec une saisie precedente consigne sans correction, aucune piece metier creee par la tablette ; le bureau rattache. Fonctions `appareil_declarer_*` en liste blanche pour l'emetteur `appareil` seul, atteintes uniquement par la porte `appareil_synchroniser` (aucun appel RPC direct) ; nombres non finis refuses. (2) Listes de choix lues par `appareil_listes_terrain` (camion associe seulement), copiees sur la tablette avec l'heure du serveur ; sans copie, le formulaire attend une connexion. (3) Une saisie refusee se corrige sur la tablette comme dans la PWA (D-210) : nouvelle saisie liee, originale conservee « remplacee ». (4) Accueil par profil (chauffeur, pointeur, peseur), presentation seulement. (5) Mise a jour integree : fiche `/telechargements/sigtb-terrain.json`, version comparee comme le serveur, APK du seul serveur SIGTB, taille et SHA-256 verifies, paquet, version et certificat controles, installation par-dessus par PackageInstaller avec confirmation Android ; saisies et enregistrement conserves. versionCode strictement croissant a chaque APK diffusee. L'APK actuelle est signee par la cle de debug ; le passage a la cle de diffusion imposera une seule desinstallation.

## 9. Guide court de test sur telephone (proprietaire)

Prealables : migration D-221 deployee (sinon les quatre saisies reviennent « refusees : operation hors liste blanche » et les listes ne se chargent pas) ; APK construite AVEC la cle publique : `cd android; .\construire-apk-debug.ps1 -AnonKey '<cle anon publique>'`, sur le poste qui a construit l'APK deja installee (meme cle de debug).

1. **Installation par-dessus (sans desinstaller).** Telephone avec SIGTB Terrain 0.1.0 enregistre : copier l'APK 0.2.0 et l'ouvrir, ou la deposer avec sa fiche (`sigtb-terrain.apk` et `sigtb-terrain.json` produits par le script) dans `/opt/sigtb/telechargements` quand vous le decidez. Attendu : Android propose « Mettre a jour » ; apres installation, l'accueil montre « v0.2.0 », la tablette reste enregistree, le service et les saisies en attente sont toujours la (Diagnostic).
2. **Profil.** A la premiere ouverture : choisir Chauffeur. Les gros boutons apparaissent dans l'ordre du profil ; « Changer de profil » permet d'essayer Pointeur et Peseur.
3. **Listes.** Diagnostic -> « Listes de choix : copie du JJ/MM HH:MM ». Sinon « Actualiser les listes de choix ».
4. **Ticket de pesee hors ligne.** Mode avion. Ticket de pesee : numero, unite t, poids net, photo du ticket, Enregistrer. Attendu : bandeau « Hors connexion... 1 en attente » ; Mes saisies : « Sur la tablette, en attente d'envoi ». Couper le mode avion : la saisie passe a « Confirmee par le serveur » (ou « Recue, photo en cours d'envoi » puis confirmee). Au bureau : evenement « Ticket de pesee declare » a qualifier, avec la photo.
5. **Refus et correction.** Ticket avec brut 14, tare 52 : la tablette previent avant l'envoi (« La tare doit etre inferieure au brut »). Refus du serveur (cas qu'il est seul a voir) : envoyer un ticket AVANT le deploiement de la migration D-221 (motif « Operation hors liste blanche »), ou depuis une tablette dont le camion a ete dissocie (« tablette sans camion »). Apres deploiement ou reassociation : Mes saisies -> « A corriger » -> Corriger : formulaire pre-rempli, motif affiche ; enregistrer. Attendu : l'originale « Corrigee par une nouvelle saisie », la correction part et est confirmee.
6. **Compteur, carburant, immobilisation.** Releve km en prise de poste ; carburant 200 L avec bon ; Immobilisation -> Debut (Pneumatique) puis Fin. Attendu : quatre evenements a qualifier ; aucune immobilisation ouverte automatiquement.
7. **Mise a jour integree.** Construire une 0.2.1 (incrementer `versionCode` et `versionName` dans `android/app/build.gradle.kts`), deposer APK et fiche. Sur le telephone : bandeau « Nouvelle version 0.2.1 disponible » (ou Accueil -> « Mise a jour de l'application » -> Verifier maintenant). Premiere fois : « Autoriser l'installation » -> activer pour SIGTB Terrain -> Retour. « Telecharger et installer » : progression, « SHA-256 conforme », ecran Android de confirmation -> Mettre a jour. Attendu : l'application redemarre en 0.2.1, saisies et enregistrement intacts.
8. **Fichier altere refuse.** Modifier un seul caractere du `sha256` dans la fiche deposee, puis Verifier et installer. Attendu : « Empreinte SHA-256 differente de la fiche : fichier refuse, rien n'est installe ». Remettre la bonne fiche.
9. **Mise a jour requise (D-210).** Fixer un minimum Android superieur (Administration -> Versions d'application), envoyer une saisie : carte rouge « Mise a jour requise » ; « Installer la mise a jour » ouvre l'ecran de mise a jour integree. Retirer ensuite le minimum.
