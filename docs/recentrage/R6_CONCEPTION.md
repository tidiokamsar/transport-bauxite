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

