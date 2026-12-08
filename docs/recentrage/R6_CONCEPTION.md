# R6 : application Android des agents, conception

Etat : conception du 2026-12-08 (D-283). Sources : `05_PLAN_DES_LOTS.md` (R6),
D-264 (aucun chauffeur), D-265 (pas de collecte continue), D-103 (porte des
saisies mobiles), D-214 (espace agent, ici derogee point 1).

## 1. Invariant d'auteur (a tenir avant tout ecran)

> **Erratum du 2026-12-08 (15:21Z, regle D-070).** La derniere ligne du tableau
> ci-dessous et la section 2 promettaient une cle derivee du code de
> deverrouillage, jamais stockee, et la preuve « sans le code, rien n'est
> lisible ». Ce n'est pas ce qui est construit : la file d'un agent verrouille
> doit partir en arriere-plan avec son propre jeton pendant qu'un autre agent
> travaille. Construit : une cle AES-256 aleatoire par agent, gardee dans le
> coffre chiffre par l'Android Keystore, liee a chaque ligne (auteur,
> `client_id`, champ) ; arguments, resume et motif chiffres ; le code ne garde
> que l'acces a l'interface. Preuve reelle : tests JVM « rien en clair »,
> « la cle de B ne lit pas A », « ligne reattribuee non envoyee », « cle
> illisible sans perte ». Restent en clair : liste des agents connus et copie
> des referentiels. Voir D-283, erratum.

Une saisie faite par un agent sur la tablette part avec le jeton de cet agent,
et seulement avec lui. Le serveur ne l'enregistre jamais au nom d'un autre
compte ni de l'appareil.

| Couche | Regle | Preuve |
|---|---|---|
| Serveur | En mode `compte`, `sync_traiter_lot` ignore le jeton d'appareil : l'emetteur est `auteur:<auth.uid()>` | pgTAP : deux comptes, meme en-tete d'appareil, lots entremeles ; chaque operation sous son auteur ; idempotence par auteur |
| Serveur | Idempotence par `(emetteur, client_id)` (index `uq_sync_mobile_emetteur_client`, deja en place) | meme test : B ne reprend jamais une operation de A |
| Android | Une operation porte l'identifiant de son auteur ; elle n'est envoyee qu'avec un jeton dont le `sub` est cet auteur ; sinon « reconnexion requise » | tests JVM de la regle d'envoi |
| Android | Espace local de chaque agent chiffre par une cle derivee de son code de deverrouillage (jamais stocke) | tests JVM : sans le code, rien n'est lisible ; deux agents, deux espaces |

## 2. Connexion et tablette partagee

- Connexion en ligne : adresse et mot de passe du compte SIGTB (GoTrue,
  `grant_type=password`). Le mot de passe n'est jamais conserve ; seuls les
  jetons d'acces et de renouvellement de l'agent, chiffres dans son espace.
- A la premiere connexion en ligne sur une tablette, l'agent choisit un code
  de deverrouillage local (6 chiffres au moins). Il protege son espace : cle
  derivee (PBKDF2, sel par agent), jamais stockee.
- Hors connexion : un agent deja connecte en ligne sur cette tablette ouvre
  son espace avec son code. Un agent jamais connecte en ligne ici ne peut pas
  commencer : l'ecran le dit.
- Changement d'agent : « Fin de poste » ou « Changer d'agent » verrouille
  l'espace courant ; ses saisies restent en file, chiffrees, et partent plus
  tard avec le jeton de leur auteur.
- Jeton de renouvellement expire : les saisies restent ; l'agent est invite a
  se reconnecter ; aucune n'est envoyee sous un autre compte.

## 3. Ecrans

Barre basse : Accueil, Scanner, Mes taches, Historique, Compte.

- Accueil : « Que souhaitez-vous faire ? », gestes permis par le serveur
  (droits du compte, `Profils.kt` n'est qu'un affichage), saisies en attente.
- Scanner : code QR d'un camion, d'une cuve ou d'un pneu (scanner Google deja
  present) ; propose les gestes permis sur l'objet scanne.
- Mes taches : fiches et saisies attendues de l'agent (lues sur le serveur,
  copie locale datee) ; jamais d'action affichee sans effet.
- Historique : chaque saisie avec son statut (section 4).
- Compte : agent connecte, roles et site, code de deverrouillage, Fin de
  poste, version, diagnostic.

Utilisable avec des gants, a une main, en plein soleil : cibles de 56 dp au
moins, contraste eleve, actions principales en bas de l'ecran.

## 4. Statuts de l'historique

| Statut | Condition |
|---|---|
| local | enregistree sur la tablette, non encore placee en file (brouillon) |
| en attente | en file, jamais transmise ou a reessayer |
| transmis | envoyee, sans accuse lu |
| recu | accuse `accepte` ou `ok` du serveur |
| a qualifier | accuse `a_arbitrer` |
| valide | objet cree valide par son responsable (lecture serveur) |
| rejete | refus definitif, ou objet rejete par son responsable |
| a corriger | refus corrigeable (code de la porte) : l'agent saisit une correction liee |

Fonction pure testee (`coeur/StatutsHistorique.kt`).

## 5. Correspondance des saisies

| Saisie actuelle (mode camion) | Saisie d'agent (mode compte) |
|---|---|
| appareil_declarer_arret | declarer_arret_compte |
| appareil_declarer_immobilisation, appareil_demander_assistance | declarer_evenement_compte |
| appareil_declarer_releve_compteur | saisir_releve_compteur |
| appareil_declarer_releve | saisir_releve_terrain_kogon |
| appareil_declarer_reception_carburant | receptionner_livraison_cbg_terrain |
| appareil_declarer_probleme_pneu | inspecter_pneu_detail ou declarer_evenement_compte |
| appareil_declarer_ticket_pesee | saisir_fiche_pesee_agent (fiche du cycle) |
| appareil_declarer_etape_voyage | declarer_arrivee, declarer_pause |
| appareil_enregistrer_controle_depart | enregistrer_controle_depart (a ajouter a la liste blanche) |
| appareil_envoyer_message_court, appareil_accuser_lecture_consigne | sans objet (parcours chauffeur, D-264) |
| (R3) pointer_base_vie | a ajouter a la liste blanche |
| (R2) enregistrer_prise_poste_hse | a ajouter a la liste blanche |

## 6. Serveur (migration R6)

1. `sync_traiter_lot` : en mode `compte`, jeton d'appareil ignore.
2. Liste blanche : `enregistrer_controle_depart`, `pointer_base_vie`,
   `enregistrer_prise_poste_hse` ajoutes pour le mode `compte` (regle
   `arbitrage`).
3. Parcours chauffeur deprecie sans suppression : operations `appareil_*`
   du parcours chauffeur desactivees dans la liste blanche (`actif = false`,
   mecanisme existant) ; `appareil_ouvrir_service`, `appareil_fermer_service`,
   `appareil_etat_service`, `appareil_chauffeurs_affectes`,
   `appareil_envoyer_positions`, `definir_code_chauffeur`,
   `reinitialiser_code_chauffeur` refusent tout nouvel appel avec un message
   « parcours chauffeur retire (D-264) » ; tables `chauffeurs_codes`,
   `services_gps_journal`, `services_appareil` conservees, lisibles comme
   avant, plus ecrites. La politique D-151 de `gps_recevoir` (boitiers R5)
   reste inchangee.
4. Ecran web `CodeTablette` retire de la fiche chauffeur (lecture seule de
   l'historique conservee si utile).

## 7. Preuves attendues

APK de debug construite (non publiee : la publication sur le canal de mise a
jour vaut deploiement) ; tests JVM verts ; pgTAP de l'invariant d'auteur et
de la depreciation ; rejeu complet. Essai sur tablette reelle : a fournir par
le proprietaire (deux agents, hors connexion). Etat vise : « Teste ».

## 8. Etat au 2026-12-08 (15:21Z)

| Saisie (section 5) | Etat | Raison |
|---|---|---|
| declarer_evenement_compte (probleme) | Fait | lecture de l'exploitation suffit, verifie sur la vraie porte avec un compte en lecture seule |
| declarer_arret_compte (debut, fin) | Fait | motifs lus sur `codes_temps` ; verifie sur la vraie porte (debut, renvoi, second debut refuse, fin, fin sans arret) |
| creer_demande_atelier | Fait | verifie sur la vraie porte |
| pointer_base_vie | Fait | arguments verifies (refus metier « aucun poste ouvert » attendu sans poste) |
| saisir_releve_compteur | Hors lot | `p_trip_id` obligatoire : exige une lecture des voyages en cours du camion |
| enregistrer_controle_depart | Hors lot | points de controle par type d'engin lisibles seulement par `service_role` (`terrain_points_controle_depart`) ; `EnginAgent` ne porte pas le type |
| enregistrer_prise_poste_hse | Hors lot | exige chauffeurs, quarts (`work_shifts`) et onze rubriques ; le serveur exige ecriture ET lecture HSE |
| saisir_releve_terrain_kogon, receptionner_livraison_cbg_terrain, inspecter_pneu_detail, saisir_fiche_pesee_agent, declarer_arrivee, declarer_pause | Hors lot | chacune demande son referentiel et son formulaire ; non exigees par la fin du lot R6 |

Autres ecarts declares : le ViewModel des agents reste unique (`AgentsViewModel`),
non eclate par domaine ; les statuts « valide » et « rejete par le
responsable » ne sont jamais attribues localement (lecture serveur a ajouter) ;
l'ancien code du mode camion encore compile (fonctions camion de `Terrain.kt`,
routes tablette d'`ApiTerrain`, coeur herite) est a retirer dans un lot suivant ;
photos hors lot. Onglet web « Code tablette » : retire (aucune reference dans
`src/`).

## 9. Revue independante du 2026-12-08 et suites (17:27Z)

Revue en lecture seule par un agent qui n'a pas developpe le lot : aucun constat
bloquant, 3 majeurs, 11 mineurs. Cote serveur, ni elevation de privilege ni
contournement de `site_permis`.

| Constat | Suite |
|---|---|
| 1 (majeur) Lots envoyes dans l'ordre des identifiants d'auteur | Corrige : ordre global de capture, lots successifs d'un seul auteur ; une saisie de base vie ou d'arret attend une saisie anterieure non envoyee du meme engin (`RegleEnvoi`, tests JVM) |
| 2 (majeur) Aucun verrouillage automatique | Corrige : verrouillage quand l'application est quittee ou l'ecran eteint, et apres 5 minutes sans action |
| 3 (majeur) Session effacee sur une erreur qui n'est pas un refus | Corrige : seul un refus 400, 401 ou 403 du service d'authentification (`invalid_grant`, `refresh_token_already_used`...) efface la session ; tout le reste est reessaye |
| 4 Erreurs du Keystore | Corrige : ecriture du coffre sans exception, retentee une fois ; cle du coffre jamais regeneree si elle existe ; erreurs rattrapees dans les actions de l'ecran |
| 5 File d'envoi | Corrige : nouvel envoi enchaine apres l'envoi en cours ; plusieurs lectures de la file, auteurs bloques exclus des suivantes |
| 6 `deja_recu` sans code | Corrige : code et motif d'origine lus dans `resultat` |
| 7 PBKDF2 sur le fil principal | Corrige : calcul hors du fil principal |
| 8 Geste sans liste de camions | Corrige : un geste n'est propose qu'avec la lecture des engins (`vehicles`) |
| 9 Codes des chauffeurs encore ecrits | Corrige : `definir_code_chauffeur` et `reinitialiser_code_chauffeur` refusent (PT410) comme la porte ; la desactivation `actif = false` des operations `appareil_*` n'est pas faite : inutile, la porte les refuse toutes (erratum de la section 6.3) |
| 10 Plateforme declaree par le client | Documente : `X-SIGTB-Plateforme` ne choisit que la version minimale controlee, ce n'est pas un controle de securite |
| 11 Anciennes saisies du mode camion | Procedure : avant la migration et la publication de l'APK 0.7.0, vider les files des tablettes 0.6.0 (envoi en ligne), ou garder `tablette_mode_camion_actif` a « true » le temps de les vider |
| 12 Trous du test 335 | Corrige en partie : refus de base vie exige « aucun poste ouvert » ; PT410 verifie aussi sur l'envoi de positions et les codes des chauffeurs (29 assertions). Non teste : execution reussie des trois fonctions ajoutees par la porte (postes, prises de poste et points de controle a monter), version minimale `android`, delegations dans `mes_modules_*` |
| 13 Documentation | Corrige ici (errata ci-dessous) |
| 14 Droits non restates | Sans effet (`CREATE OR REPLACE` garde les droits) ; restates pour les deux fonctions de codes |
| Doute : permissions fusionnees | Verifie : WorkManager ajoute `WAKE_LOCK`, `RECEIVE_BOOT_COMPLETED` et `FOREGROUND_SERVICE` (service jamais demande par l'application) ; commentaire du manifeste et notes de version corriges |
| Doute : reutilisation des jetons de renouvellement | Non regle dans `deploy/vps/docker-compose.yml` : valeurs par defaut de GoTrue ; a verifier sur la recette |

**Errata du 2026-12-08 (17:27Z, regle D-070)** :
- section 4 : la fonction pure est dans `coeur/agent/Historique.kt` (`StatutHistorique`, `AccusesAgent`), pas `coeur/StatutsHistorique.kt` ;
- le statut « local » (brouillon) n'est jamais attribue dans cette version : une saisie est en file des son enregistrement ;
- « a corriger » : l'agent refait une saisie, aucune correction liee (`corrige_client_id`) n'est envoyee ;
- section 1 et erratum D-283 : restent aussi en clair dans `saisies_agent` l'auteur, le geste, la fonction, l'heure de capture, le statut, le code de refus et l'identifiant de l'objet cree ; seuls arguments, resume et motif sont chiffres.

## 10. Fusion par Codex, contre-verification et suites (2026-12-08, 19:55Z)

**Erratum (regle D-070)** : la ligne 5 du tableau de la section 9 (« plusieurs
lectures de la file, auteurs bloques exclus des suivantes ») ne decrit plus le
code. L'exclusion des auteurs bloques contournait la retenue des chaines (une
saisie de B posterieure a la sortie non partie de A sur le meme engin partait
au tour suivant). Codex l'a retiree dans la fusion `29abbc5`, ce qui a fait
revenir la famine (500 saisies en tete sans session bloquaient la suite).
Regle en vigueur (7c82aa7) : la file est lue par pages successives (curseur
heure de capture, client_id), sans relire une page ; les chaines et les gestes
bloques sont gardes d'une page a l'autre.

Fusion : Codex a fusionne la branche dans `main` (`29abbc5`) en modifiant la
regle d'envoi dans la fusion elle-meme, puis `eaa5db8` (une saisie illisible de
base vie ou d'arret retient les suivantes du meme geste), sans revue ni test de
ces deux changements ; recette web et base faite le 2026-12-08 (notes de
version).

Contre-verification independante du 2026-12-08 (lecture seule, agent qui n'a
pas developpe le lot) : 7c82aa7 fusionnable, aucune regression.

| Constat | Suite |
|---|---|
| 1 (majeur) Une saisie illisible retient base vie et arret pour toujours (eaa5db8) | Corrige : statut local terminal « illisible » (gardee, jamais envoyee, a ressaisir) quand l'illisibilite est definitive : cle de l'agent absente du coffre, entree du coffre refusee par l'etiquette GCM ou corrompue (`Coffre.etat` : PERDUE), cle lisible qui refuse le dechiffrement, valeur sans identifiant de cle. Keystore seulement indisponible : la saisie reste en file, retient la suite du meme geste, nouvel essai |
| 2 Un auteur hors ligne arretait la lecture apres la premiere page | Corrige : seuls une page incomplete ou un lot interrompu arretent l'envoi ; l'etat sans jeton d'un auteur est garde pendant l'envoi (pas de nouvel essai a chaque page) |
| 3 Deux saisies d'une meme chaine dans un meme lot | Corrige : un lot ne porte qu'une saisie par chaine (`RegleEnvoi`) |
| 4 Saisies retenues non annoncees | Corrige : `BilanEnvoi.retenues`, messages de l'envoi manuel et de la fin de poste |
| 5 Ecriture du coffre ignoree au renouvellement | Reste : si l'ecriture du nouveau jeton de renouvellement echoue, l'agent devra se reconnecter en ligne au renouvellement suivant (aucune perte de saisie) |
| 6 Worker sans try/catch | Corrige : erreur inattendue -> nouvel essai, saisies en file |
| 7 Boucle sans fin si la taille de page est nulle | Corrige : taille strictement positive exigee |
| 8 Pas d'index pour le curseur | Reste : negligeable sous quelques milliers de saisies ; index `(statut, capture_le, client_id)` a la prochaine migration Room |
| 9 Requete du curseur testee seulement par la copie Kotlin | Reste : test DAO instrumente a ecrire (Robolectric absent du projet) |
| 10 Documentation | Corrige ici, dans les notes de version (titre R5 retabli, notes de Codex reprises) et dans le plan maitre |
| 11 Liste des refus d'authentification | Reste a verifier sur la recette (codes de GoTrue v2.197.0) |
| 12 Restes du verrouillage automatique | Reste : saisie au clavier virtuel sans `onUserInteraction` ; connexion terminee apres `onStop` ; scanner ouvert a la sortie (verrouillage apres 5 minutes) |

L'essai sur tablette reelle (deux agents hors connexion) se fait avec une APK
construite apres ces correctifs.
