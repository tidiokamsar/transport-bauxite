# Jeu d'exemple Sangaredi (tous modules)

Ordre du proprietaire du 2026-11-24 : un jeu fictif, realiste et concordant, pour voir fonctionner toute la chaine J1 (recette) et J2 (couts), ainsi que les autres modules.

Recette : https://recette-sigtb.147-79-114-208.sslip.io (charge le 2026-11-24).

Fichiers :
- `scripts/donnees-exemple-recette.sql` : le jeu. Il est idempotent : s'il est deja present, rien n'est fait.
- `scripts/charger-exemple.sh` : le chargeur, avec une cible explicite.

Toutes les dates sont relatives au jour du chargement (`current_date`) : un rechargement donne un jeu « vivant ». Il comprend 14 jours d'historique (J-14 a J-1), l'activite du jour et 7 jours de planification.

## Etiquetage

Toutes les valeurs sont fictives :
- identifiants `dec0de00-` ;
- numeros generes prefixes `DEMO-S-`, references saisies `DEMO-` ;
- libelles suivis de « (exemple) ».

Les 6 acteurs sont des comptes sans mot de passe, bannis, en `@sigtb-demo.invalid` (D-084). Le bandeau « DONNEES DE DEMONSTRATION » est actif.

Le chargement s'annule de lui-meme dans deux cas :
- une ligne existante a ete modifiee ;
- une ligne a ete creee sans identifiant uuid, sauf dans les journaux des incidents et des interventions, que la purge retire.

## Contenu (recette : 10 115 lignes etiquetees et 8 lignes de journal)

| Module | Contenu |
|---|---|
| Sites | Plateaux DEMO-P1 (22 km) et DEMO-P2 (26 km) de Sangaredi ; stock CBG DEMO-N'Dangara |
| Shifts | Jour 06h-18h et nuit 18h-06h « (exemple) », laisses actifs pour l'activite du jour |
| Flotte | 12 tracteurs DEMO-RC-0101 a 0112, 12 remorques DEMO-RM-0101 a 0112, 2 chargeuses CAT 980, 1 pelle CAT 336, tous loues a Neemba ; 12 tares tracteur + remorque, proposees par le chef de parc et validees par l'administratrice |
| Chauffeurs et RH | 14 chauffeurs, avec permis et habilitations. 20 employes : 14 chauffeurs, 2 pointeurs, 1 pompiste, 1 magasinier, 2 chefs de poste. 274 presences : chauffeurs les jours ou ils roulent, personnel de poste tous les jours, une absence pour maladie |
| Contrats | DEMO-CBG-2026-01 : USD, 30 jours, 4,80 USD/t. DEMO-NEEMBA-2026-01 : GNF, tarif par engin (D-033) |
| Postes | 42 postes passes clotures et valides, 2 postes de jour ouverts aujourd'hui, 24 plans de poste et 24 objectifs pour aujourd'hui et les 7 jours a venir |
| Voyages | 263 rotations de J-14 a J-1, avec tickets CBG, releves km et 246 fiches de rotation. Aujourd'hui : 14 voyages, dont 10 affectes (5 en cours de chargement) et 4 a affecter dans Dispatch |
| Carburant | Cuve DEMO-CUVE-SGD. 5 livraisons CBG tous les 3 jours, a 11 500 GNF/L, receptionnees en cuve : 27 950 L acceptes, dont un ecart de 50 L. 14 fiches FC validees (16 868 L distribues). Solde de la cuve : 11 049 L. Inventaire final avec un ecart de 0,3 % |
| Achats et stock | Magasin DEMO-MAG-SGD, 5 articles, 2 fournisseurs. 2 bons de commande approuves par le DG et receptionnes : pieces d'entretien et 124 pneus a 4 200 000 GNF. Sorties de stock vers les ordres de travail |
| Pneus | 124 pneus : 10 par tracteur (positions AVG a AR2DE) et 4 de reserve. 120 inspections a J-2 (profondeur, pression), dont un pneu sous-gonfle. Un pneu coupe a J-6 : demonte, remplace par un pneu de reserve, repare (350 000 GNF) |
| Maintenance | 4 vidanges preventives cloturees, avec sorties de stock. 1 ordre correctif ouvert sur DEMO-RC-0111. 2 interventions Neemba : DEMO-RC-0105, remise en service validee par une autre personne ; DEMO-RC-0111, en cours. 2 immobilisations |
| HSE | 3 incidents : presque-accident, pneu coupe (clos), fuite hydraulique. 1 inspection realisee avec 2 constats, 1 inspection planifiee |
| Facturation | Semaine A : releve CBG rapproche, reconciliation cloturee, facture de 23 676 USD HT signee et emise, avoir de 6,72 USD HT, encaissement de 50 %. Semaine B : reconciliation ouverte. Facture Neemba : ecart de 4 050 000 GNF, notifie |

### Complement du 2026-11-24 : tous les ecrans du menu

Le parcours de presentation est dans `docs/guides/demonstration-client.md`, ainsi que les ecrans laisses vides et leurs raisons.

| Domaine | Ajouts |
|---|---|
| Contrat CBG | Engagements et clause de penalite, rapport de performance de la semaine A, comite tenu avec 2 actions |
| Neemba | Paiement au montant controle (propose, approuve, execute, controle), regularisation par avoir de 4 050 000 GNF |
| Finance | 5 couts, 2 natures de depense et 2 budgets du mois |
| Rapports | 6 rapports figes |
| Flotte | Documents (assurance, visite technique) et plans preventifs des 12 tracteurs, charge cible de 38 t |
| Achats | 2 demandes d'achat, 4 biens de moyens generaux |
| HSE | EPI pour les 20 employes, 2 risques, plan de prevention signe, programme d'inspection, 2 actions correctives, infraction et sanction |
| Postes et Dispatch | 2 evenements du poste du jour, fermeture planifiee du stock a J+2, une decision de dispatch motivee |
| Pesee et carburant | Releve CBG de la semaine B avec une anomalie de 0,6 t ; anomalies carburant (plein gonfle a J-5, plein d'un camion immobilise a J-2) ; 5 alertes |

Recette au 2026-11-24 : 10 586 lignes etiquetees et 8 lignes de journal rattachees, aucun blocage a la purge.

### Anomalies volontaires

- **J-12, camion 0104** : ticket CBG inferieur de 1,4 t au net de depart. La ligne est facturable sur decision motivee, et un avoir est emis.
- **J-11, camion 0108** : ticket CBG non remis. La ligne est exclue.
- **J-9, camion 0102** : releves kilometriques oublies. La distance de reference est retenue.
- **Facture Neemba** : chargeuse CHG1 facturee 3 h de plus que les heures pointees.
- **Pneu** de DEMO-RC-0107 sous-gonfle.
- **Pompiste** absent a J-6.

## Voir l'exemple dans les ecrans

Dispatch, Postes et Controles filtrent sur un site et une date.

1. Dans le selecteur de site (en-tete ou filtre de l'ecran), choisir « Sangaredi - plateau DEMO-P1 (exemple) » ou « ... DEMO-P2 (exemple) ».
2. Pour la date du jour, choisir le shift « Jour 06h-18h (exemple) ».
3. Pour l'historique, choisir une date de J-14 a J-1.

Les comptes de recette sont globaux : ils voient tous les sites.

## Comptes de la recette

Les mots de passe sont dans `/opt/sigtb-recette/comptes-recette.txt` (fichier 600, sur le serveur). Ils ne sont jamais recopies ailleurs.

| Compte | Role |
|---|---|
| `admin.j1test@exemple.invalid` et `admin2.j1test@exemple.invalid` | admin |
| `dg.j1test@exemple.invalid` | director |
| `contrats.j1test@exemple.invalid` | contract_manager |
| `comptable.j1test@exemple.invalid` | accountant |
| `exploitation.j1test@exemple.invalid` | operations_manager |
| `parc.j1test@exemple.invalid` | fleet_manager |
| `pointeur.j1test@exemple.invalid` | logistician |

## Charger

Sur le serveur, en root, depuis une copie du depot :

```bash
bash scripts/charger-exemple.sh
```

La cible par defaut est la recette. Le script verifie que le conteneur `sigtb-recette-db` appartient au projet compose `sigtb-recette`.

Production :

```bash
CIBLE=production CONFIRMER_PRODUCTION=oui bash scripts/charger-exemple.sh
```

Le script lance d'abord `/opt/sigtb/outils/sauvegarder.sh` et s'arrete si la sauvegarde echoue. Le jeu ne touche ni KG001, ni ses voyages, ni les comptes reels, ni le site reel : le controle de fin l'empeche.

Si un jeu precedent est deja charge, le chargeur ne fait rien. Il faut d'abord purger, puis recharger.

## Purger

`deploy/vps/demo/purger.sql` de cette version ajoute `incidents_journal` et `interventions_journal` aux tables purgeables. Ce sont les traces des incidents et des interventions d'exemple, a identifiant entier. Avec une version plus ancienne, la purge s'arrete sur ces lignes et ne supprime rien.

Constat sur la recette le 2026-11-24 : 10 115 lignes etiquetees, 8 lignes rattachees (ces journaux), aucun blocage.

- **Production** :
  ```bash
  bash deploy/vps/demo/demo.sh apercu
  CONFIRMER_PURGE=oui CONFIRMER_RATTACHEES=<n> bash deploy/vps/demo/demo.sh purger
  ```
- **Recette** (`demo.sh` vise `sigtb-db` : ne pas l'utiliser) :
  ```bash
  docker exec -i sigtb-recette-db psql -U supabase_admin -d postgres -X -v mode=apercu -f - < deploy/vps/demo/purger.sql
  ```
  Puis la meme commande avec `-v mode=purger -v attendu=<n>`.

## Numerotation officielle

`avancer_facture` numerote par `max(numero) + 1` parmi les seuls numeros `FAC-AAAA-` et `AV-AAAA-`. Les pieces de l'exemple sont renommees `DEMO-S-` dans la meme transaction, et les sequences sont remises a leur valeur d'avant le chargement.

Consequence : aucun trou dans la serie officielle, ni avant ni apres la purge (constat dans le code au 2026-11-24). Si la numerotation passe un jour a un compteur persistant, il faudra le verifier a nouveau.
