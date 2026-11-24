# Jeu d'exemple Sangaredi J1/J2 (recette)

Ordre du proprietaire du 2026-11-24 : un jeu fictif, realiste et concordant,
pour voir toute la chaine J1 (recette) et J2 (couts) fonctionner.
Charge sur la recette le 2026-11-24 : https://recette-sigtb.147-79-114-208.sslip.io

Fichiers :
- `scripts/donnees-exemple-recette.sql` : le jeu. Il est idempotent : s'il est deja present, rien n'est fait.
- `scripts/charger-exemple.sh` : le chargeur, avec une cible explicite.

## Etiquetage

Toutes les valeurs sont fictives :
- identifiants `dec0de00-` ;
- numeros generes prefixes `DEMO-S-` (S pour Sangaredi), references saisies `DEMO-` ;
- libelles suivis de « (exemple) ».

Les 6 acteurs sont des comptes sans mot de passe, bannis, en `@sigtb-demo.invalid` (D-084). Aucune connexion n'est possible avec eux. Le bandeau « DONNEES DE DEMONSTRATION » est actif.

Le chargement s'annule de lui-meme dans deux cas :
- une ligne existante a ete modifiee ;
- une ligne a ete creee sans identifiant uuid.

## Contenu charge (recette, 8 711 lignes, 53 tables)

| Domaine | Contenu | Lignes |
|---|---|---|
| Sites | Plateaux DEMO-P1 (22 km) et DEMO-P2 (26 km) de Sangaredi, stock CBG DEMO-N'Dangara (ponts-bascules DEMO-PB-P1 et DEMO-PB-ND en note) | 3 |
| Shifts | Jour 06h-18h, nuit 18h-06h (desactives a la fin pour les saisies reelles) | 2 |
| Flotte Neemba | 12 tracteurs DEMO-RC-0101 a 0112, 12 remorques DEMO-RM-0101 a 0112, 2 chargeuses CAT 980, 1 pelle CAT 336 | 27 |
| Chauffeurs | 14 chauffeurs, permis C+E et habilitations (2 permis a renouveler sous 45 et 80 jours) | 14 |
| Tares | Tracteur et remorque par camion, proposees par le chef de parc, validees par l'administratrice ; datees de J-20 | 12 |
| Distances | 2 distances de reference ; la distance de chaque voyage est validee par la chargee de contrats, qui n'est pas l'auteur des releves | 2 + 262 |
| Contrats | DEMO-CBG-2026-01 : USD, 30 jours, 4,80 USD/t recue. DEMO-NEEMBA-2026-01 : GNF, tarif par engin (D-033), camions 9 500 GNF/km en charge, chargeuses 1 350 000 GNF/h, pelle 1 650 000 GNF/h | 2 contrats, 16 tarifs |
| Exploitation | J-14 a J-1 : 42 postes ouverts, clotures et valides, et 6 plans de poste pour aujourd'hui et demain ; 48 objectifs ; 232 affectations a l'equipe | 48 postes |
| Voyages | 263 rotations, 17 a 21 par jour, 2 629 evenements, 262 tickets CBG (net 36 a 40 t), 785 releves km, 246 fiches | 263 |
| Carburant | Cuve DEMO-CUVE-SGD, 2 livraisons CBG receptionnees (16 000 L et 12 000 L, ecart de 50 L), 14 fiches de distribution, 207 mouvements valides, inventaire final avec un ecart de 0,3 % | 207 |
| Pointages | 42 fiches de pointage des engins, controlees et validees | 42 |
| Immobilisations | DEMO-RC-0105 de J-10 a J-8 (close) ; DEMO-RC-0111 depuis J-3 (en cours) | 2 |
| Facturation CBG | Semaine A (J-14 a J-8) : releve CBG importe et rapproche (131 lignes), reconciliation cloturee, facture DEMO-S-FAC-2026-xxxx de 23 676 USD HT (4 932,5 t x 4,80), signee par le DG et emise, avoir de 6,72 USD HT, encaissement de 50 % du TTC. Semaine B : reconciliation ouverte | 2 pieces, 1 encaissement |
| Facture Neemba | Semaine A : 287 080 000 GNF HT factures pour 283 030 000 attendus ; ecart de 4 050 000 GNF (3 h de chargeuse DEMO-RC-CHG1 non pointees), notifie | 1 |

Volumes totaux sur les deux semaines : 9 920,8 t livrees.

### Anomalies volontaires

- **J-12, camion 0104** : le ticket CBG est inferieur de 1,4 t au net de depart. La ligne est declaree facturable avec un motif, puis un avoir est emis.
- **J-11, camion 0108** : le ticket CBG n'a pas ete remis. Le voyage s'arrete au dechargement, le poste est cloture avec un motif et la ligne est exclue de la facture.
- **J-9, camion 0102** : les releves kilometriques ont ete oublies. La distance de reference est retenue, avec un motif.
- **Facture Neemba** : la chargeuse CHG1 est facturee 3 h de plus que les heures pointees.

### Recoupements

- Le tonnage facture (4 932,5 t) est egal a la somme des nets des tickets CBG de la semaine A.
- Les km Neemba sont egaux aux distances validees des voyages livres.
- Les heures Neemba attendues sont egales aux heures des pointages valides.
- Le cout par tonne se calcule a partir de la facture Neemba et du carburant distribue (0,62 L/km pour les camions, 26 L/h pour les engins), rapportes au tonnage livre.

## Comptes a utiliser sur la recette

Les mots de passe sont dans `/opt/sigtb-recette/comptes-recette.txt` (fichier 600, sur le serveur). Ils ne sont jamais recopies ailleurs.

Tous les comptes sont globaux : ils voient les sites d'exemple.

| Compte | Role | Usage |
|---|---|---|
| `admin.j1test@exemple.invalid`, `admin2.j1test@exemple.invalid` | admin | Parametres, tares |
| `dg.j1test@exemple.invalid` | director | Signature des factures, validations |
| `contrats.j1test@exemple.invalid` | contract_manager | Contrats, reconciliation, factures CBG et Neemba |
| `comptable.j1test@exemple.invalid` | accountant | Encaissements |
| `exploitation.j1test@exemple.invalid` | operations_manager | Postes, voyages, fiches |
| `parc.j1test@exemple.invalid` | fleet_manager | Flotte, immobilisations |
| `pointeur.j1test@exemple.invalid` | logistician | Carburant |

## Charger

Sur le serveur, en root, depuis une copie du depot (ou apres copie des deux fichiers) :

```bash
bash scripts/charger-exemple.sh
```

La cible par defaut est la recette. Le script refuse un conteneur `sigtb-recette-db` qui n'appartient pas au projet compose `sigtb-recette`.

Production (uniquement apres validation sur la recette) :

```bash
CIBLE=production CONFIRMER_PRODUCTION=oui bash scripts/charger-exemple.sh
```

Le script lance d'abord `/opt/sigtb/outils/sauvegarder.sh` et s'arrete si la sauvegarde echoue. Le jeu cree ses propres organisation, sites, comptes, engins et contrats. Il ne touche ni KG001, ni ses voyages, ni les comptes reels, ni le site reel : le controle de fin annule tout chargement qui modifierait une ligne existante.

## Purger

L'outil D-074 retrouve toutes les lignes du jeu, factures, avoirs, encaissements, releves, tickets et journaux compris. Constate sur la recette le 2026-11-24 : 9 020 lignes etiquetees, 0 rattachee, aucun blocage.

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

La purge retire toutes les lignes `dec0de00-`, y compris celles de `deploy/vps/demo/charger.sql`. Sur la recette, ce jeu-la a ete purge le 2026-11-24 avant le chargement.

## Numerotation officielle

Constat dans le code, au 2026-11-24 :
- `avancer_facture` numerote par `max(numero) + 1` parmi les numeros `FAC-AAAA-` ou `AV-AAAA-`.
- Les pieces de l'exemple sont renommees `DEMO-S-FAC-...` et `DEMO-S-AV-...` dans la meme transaction. Elles sortent donc de la serie.
- Les sequences de numerotation sont remises a leur valeur d'avant le chargement.

Consequence : la prochaine facture reelle reprend le numero suivant le dernier numero reel. Le chargement ne laisse aucun trou, ni avant ni apres la purge.

Ce constat vaut pour le code actuel. Si la numerotation passe un jour a un compteur persistant, il faudra le verifier a nouveau. Un trou apparaitrait alors dans la serie officielle apres la purge.
