# Instance de recette SIGTB (D-208)

Pile Supabase separee de la production, sur le meme VPS : `/opt/sigtb-recette`,
conteneurs `sigtb-recette-*`, projet compose `sigtb-recette`, API sur
`127.0.0.1:8300`, secrets propres (le script s'arrete si l'un est identique a
la production). Adresse : https://recette-sigtb.147-79-114-208.sslip.io
(sslip.io : aucune entree DNS du domaine ; une adresse `recette-sigtb.infranetgn.com`
pourra la remplacer quand l'enregistrement A existera).

| Script | Role |
|---|---|
| `installer-recette.sh <depot>` | Cree la pile (idempotent, ne regenere jamais le `.env`) |
| `comptes-recette.sh` | Donne un mot de passe aux 8 comptes `*.j1test@exemple.invalid`, teste la connexion ; liste dans `/opt/sigtb-recette/comptes-recette.txt` (600), jamais dans git |
| `mettre-a-niveau.sh` | Depuis un poste, checkout propre du commit voulu : migrations et pgTAP sur `sigtb-recette-db`, interface construite avec l'adresse et la cle de la recette, depot dans `web/releases/<sha>` et lien `current`, controle HTTP. A lancer avant chaque deploiement de lot. |
| `caddy-recette.sh` | Ajoute `sigtb-recette.caddy` au Caddy partage : copie, validation, rechargement, controle des autres sites, retour arriere automatique |

Migrations : copie de `appliquer-migrations.sh` avec `CONTENEUR=sigtb-recette-db`,
placee dans le depot extrait (`deploy/vps/appliquer-migrations-recette.sh`).
Donnees : `demo/charger.sql` (D-084) puis `scripts/parcours-j1.sql`. Depuis le
2026-11-24 : jeu Sangaredi J1/J2 (`scripts/charger-exemple.sh`, guide
`docs/guides/donnees-exemple-recette.md`), qui remplace `demo/charger.sql`.
Les outils de production (`/opt/sigtb/outils`, `demo.sh`) ne sont jamais lances
contre la recette, ni l'inverse.

Retrait (sur decision) : `docker compose -p sigtb-recette down`, retirer la
ligne `import /etc/caddy/sigtb-recette.caddy` (copie d'abord), recharger Caddy.
