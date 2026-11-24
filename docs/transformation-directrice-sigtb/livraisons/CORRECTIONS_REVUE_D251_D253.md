# Corrections de la revue a posteriori de D-251 a D-253 (lot D-256)

Date : 2026-11-24 (UTC). Branche `fix/revue-d251-d253`. Perimetre reduit sur
ordre du proprietaire (budget) : I1, I2, I3 seulement ; M1 a M4 non traites.

Migration : `supabase/migrations/20261228090000_corrections_revue_d251_d253.sql`
(CREATE OR REPLACE, memes signatures, memes droits).

| Constat | Correction |
|---|---|
| I1 | `ordre_travail_permis` : site de l'ordre seul quand il est renseigne, repli sur `vehicule_permis` si site NULL. `pneu_permis` : site du pneu prioritaire quand il est connu. |
| I2 | `maint_dm`, `maint_do`, `maint_mtbf`, `maint_mttr` : fiabilite `partielle` et motif au detail des qu'un site est filtre ou que le lecteur n'est pas global (`disponibilite_engins` borne par `vehicles.site_id`). |
| I3 | `prod_tonnes_par_voyage` et `prod_tonnes_par_jour` sur le retenu seul (masques sans lecture de la reconciliation) ; nouveaux `prod_tonnes_par_voyage_provisoire` et `prod_tonnes_par_jour_provisoire`. `docs/SIGTB_KPI_FORMULES.md` mis a jour. |

Ecritures (I1) : les fonctions d'ecriture des ordres reutilisent
`ordre_travail_permis`. Seul elargissement : un gestionnaire du site A peut
modifier un ordre du site A dont l'engin a change de site de rattachement
apres la creation (voulu). La garde `garde_ordre_travail` (site de l'ordre =
site de l'engin a la creation ou au changement) et le gel apres imputation
de pieces restent en place : aucune creation sur un engin d'un autre site
n'est ouverte. Limite : un pneu monte n'a pas de site (NULL) et reste borne
par l'engin.

`tonnes_livrees` (indicateurs_pilotage) : non modifie. Il melange retenu et
provisoire mais alimente la realisation des objectifs (D-023), la cloture de
journee et `litres_par_tonne` ; le retirer casserait ces ecrans. Il reste
etiquete provisoire.

Non fait : M1 a M4 ; pgTAP 285 ; rejeu ; e2e ; cartes de l'ecran pour les
deux indicateurs provisoires (rendus par le serveur, pas encore affiches).
Controle execute : `npm run typecheck`.

## Decision proposee D-256

Les lectures de maintenance et de pneus sont bornees par le site de l'objet
(ordre, pneu), jamais par `vehicles.site_id` quand ce site est connu ; les
indicateurs qui dependent de `vehicles.site_id` sont `partielle` avec motif ;
les indicateurs de production par voyage et par jour portent sur le retenu
seul, le provisoire dans des indicateurs separes. M1 a M4 restent a traiter.
