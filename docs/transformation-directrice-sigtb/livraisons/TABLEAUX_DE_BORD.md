# Tableaux de bord par role (branche `transfo/tableaux-de-bord`)

Redige le 2026-11-24 (`date -u`), depuis `origin/main` = `d8ca379`. Fusion et deploiement : non faits (hors mandat).
Fichiers partages (EXECUTION_STATE, EXECUTION_LOG, DECISIONS, `docs/SIGTB_2.0_DECISIONS.md`, CLAUDE.md) non modifies : la decision proposee D-223 (section 7) est a y reporter a la fusion.

Demande du proprietaire : « les dashboards il faut les ameliorer aussi ». Jalon vise : J3 (pilotage) sur les chaines J1 et J2.

## 1. Perimetre et etat

| Attendu | Etat | Preuve |
|---|---|---|
| Vues par role : Direction generale, Exploitation, Chef de parc, Finances | TESTE | `Dashboard/TableauParRole.tsx`, `tableauRole.ts` (catalogue), vitest `tableauRole.test.ts`, e2e `tableaux-de-bord-roles.spec.ts` |
| Indicateurs J1 (tonnage livre et retenu, rotations, cycle, ecarts CBG, facturation, encaissements) et J2 (cout par tonne, ecart Neemba, carburant) | TESTE | fonction serveur `tableau_de_bord_indicateurs`, pgTAP 215 (23 assertions) |
| Tendance vs periode precedente et vs objectif | TESTE | `cartesDuRole`, `tendance`, `periodePrecedente` (vitest) ; graphe jour par jour `TendanceTonnage.tsx` (SVG maison) |
| Alertes actionnables vers l'ecran de traitement | TESTE | `alertesActionnables` (vitest : toutes les cibles sont des routes du catalogue), e2e |
| Filtres periode / site / engin / role dans l'adresse | TESTE | `useFiltresTdb.ts`, `lireFiltres`/`ecrireFiltres` (aller-retour vitest), e2e (rechargement de l'adresse) ; Centre de pilotage : filtres dans l'adresse (e2e) |
| Chargement differe et pagination serveur | TESTE | `TendanceTonnage` en `React.lazy` ; voyages de la periode par `range()` + compte exact, page `?p=` (`DerniersVoyages.tsx`, `plagePage` vitest) |
| Sur chaque KPI : periode, source, fiabilite, niveau de verite, heure de calcul | TESTE | pied de chaque carte ; colonne `verite` renvoyee par le serveur |
| Etats vides honnetes, avec ce qu'il faut saisir et le lien | TESTE | carte vide : motif du serveur + « A saisir » + lien vers l'ecran de saisie (e2e base vide) |

Aucun etat « Deploye », « Utilisable » ni « Valide » : la production ne contient presque aucune donnee reelle (1 engin).

## 2. Indicateurs par role et source

Tous viennent de `tableau_de_bord_indicateurs(debut, fin, site, engin)` (serveur), appelee deux fois (periode choisie, periode precedente de meme duree). Un montant est toujours par devise (une carte par devise, jamais de somme entre devises).

| Indicateur (code) | DG | Exploit. | Parc | Fin. | Source | Verite | Ecran de traitement |
|---|---|---|---|---|---|---|---|
| Tonnes retenues `tonnes_retenues` | x | x | | | `v_tonnage_voyages`, lignes de reconciliation facturables (D-192) | valide | Reconciliation |
| Tonnes provisoires `tonnes_provisoires` | x | x | | | `v_tonnage_voyages`, non retenues (jamais additionnees au retenu) | provisoire | Voyages |
| Part des voyages retenus `part_retenue` | | x | | x | retenus / livres non exclus | calcule | Reconciliation |
| Objectif, realisation `objectif`, `realisation` | x | x | | | `objectifs_production` (D-023), `indicateurs_pilotage` | calcule / provisoire | Planification |
| Rotations terminees `rotations_terminees` | x | x | | | `trips.etat` livre, accepte, cloture | calcule | Voyages |
| Temps de cycle moyen `temps_cycle` | | x | | | `indicateurs_cycles` (temps_cycle, D-162) ; partiel si toutes les rotations ne sont pas mesurees | calcule | Cycles |
| Voyages livres sans ticket `livres_sans_ticket` | | x | | | `v_voyages_livres_sans_ticket` (D-050) | calcule | Pesee CBG |
| Ecarts du releve CBG non decides `ecarts_releve_ouverts` | | x | | | `ecarts_releve_cbg` (releves non annules, hors concordants) | calcule | Pesee CBG |
| Factures CBG emises TTC `factures_emises_<devise>` | x | | | x | `factures` emises, date d'emission, site par la reconciliation | officiel | Facturation |
| Encaissements `encaissements_<devise>` | x | | | x | `encaissements`, date d'encaissement | calcule | Recouvrement |
| Creances ouvertes `creances_ouvertes_<devise>`, factures en retard | x | | | x | TTC - encaissements - avoirs emis, a l'heure du calcul | calcule | Recouvrement |
| Ecart factures Neemba `ecart_neemba_<devise>` | x | | | x | somme des ecarts de ligne des factures controlees dont la periode est incluse | calcule | Controle factures Neemba |
| Factures Neemba a controler | | | | x | `factures_fournisseur` au statut saisie | calcule | Controle factures Neemba |
| Cout par tonne `cout_par_tonne_<devise>` | x | | x | x | `ratios_couts_engin` (D-197), engins chiffres seulement ; partiel sinon | calcule | Cout par engin |
| Carburant, L/t, engins, immobilisations, interventions, incidents, reste a payer | selon role | | | | reprise de `indicateurs_pilotage` | valide / provisoire / calcule | ecran du module |

Alertes : voyages sans ticket, ecarts CBG, factures en retard, factures Neemba a controler, interventions hors delai, immobilisations, paiements a controler, bons a approuver, actions correctives, controles avant depart, tonnage provisoire non retenu ; chacune avec un lien vers l'ecran de traitement.

## 3. Changements

- Migration `20261224090000_tableau_de_bord_indicateurs.sql` : `tableau_de_bord_indicateurs(date, date, uuid, uuid)` et `tdb_creances_ouvertes(date, uuid)`, toutes deux SECURITY INVOKER, `search_path ''`, STABLE, executables par `authenticated` seulement. Aucune table, aucune donnee ecrite, aucune fonction existante redefinie.
- Tableau de bord principal : vue par role en tete (filtres dans l'adresse, cartes qualifiees, alertes, tendance jour par jour en chargement differe) ; « Derniers voyages » (5 lignes fixes) remplace par les voyages de la periode filtree, pagines cote serveur. Les panneaux existants (tonnage du jour, tuiles, cycles, carte, flotte, alertes) sont conserves.
- Centre de pilotage : periode, comparaison, site, shift, engin et partenaire lus et ecrits dans l'adresse (`?du=&au=&comparer=1&adu=&aau=&site=&shift=&engin=&partenaire=`).
- Aucun fichier de `src/components/ui/` modifie ; `android/` et `Appareils/` non touches.

## 4. Controles

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur |
| `bash scripts/ci-qualite.sh` | 0 erreur lint, 12 avertissements (baseline 12, inchangee), 0 ecriture directe, ordre des migrations conforme |
| `npx vitest run` | 90 fichiers, 598 tests verts, 2 a faire (preexistants) ; nouveaux : `tableauRole.test.ts` 18 tests, `tendance.test.ts` 3 tests. Un premier passage sous charge (rejeu et tsc en parallele) a eu 1 echec non reproduit au second passage |
| `bash scripts/rejeu-migrations.sh --tests` | 162 migrations sur 162 ; 110 fichiers pgTAP, aucune ligne `::error` ; 215 : 23 assertions OK |
| e2e `tableaux-de-bord-roles.spec.ts` (4 nouveaux), `tableau-de-bord.spec.ts`, `centre-pilotage.spec.ts` (API simulee, `E2E_PORT=5471 E2E_OUT_DIR=dist-e2e-tdb`) | 8 sur 8 verts (4,7 min) |

Note sur le rejeu : le journal contient un bloc d'echec du test 91 citant des fonctions `declarer_*` qui n'existent dans aucune migration de cette branche, apres la ligne de fin du script ; un second rejeu d'une autre session tournait en parallele (conteneur `sigtb-rejeu-51040-...`). Le test 91 de ce rejeu est vert (5 assertions) ; ce bloc est attribue a la sortie de l'autre session et n'est pas lie a cette PR.

Captures 1440 px (donnees de test de l'API simulee) : `captures-tdb/tdb-direction-generale.png`, `tdb-finances-engin.png`, `tdb-exploitation-vide.png`, `tdb-chef-de-parc.png`.

## 5. Points de securite a relire (revue independante, bloc 1 section 7)

- Argent : `factures_emises_*`, `encaissements_*`, `creances_ouvertes_*` (avoirs emis soustraits), `ecart_neemba_*` (somme des ecarts de ligne, periode de facture incluse dans la periode demandee), `cout_par_tonne_*` (engins non chiffres exclus et comptes, fiabilite partielle).
- Perimetre de site : les tables `factures`, `encaissements`, `factures_fournisseur` ont une RLS par module, sans site. La fonction borne elle-meme : facture CBG comptee pour un lecteur de site seulement si sa reconciliation porte un site permis (`site_permis`) ; ligne Neemba seulement si son engin est d'un site permis ; ligne sans engin ou facture sans reconciliation : lecteur global seulement. Le perimetre global est lu par `site_permis(NULL)` (vrai seulement pour un profil sans site ni affectation) : a confirmer par le relecteur. `tdb_creances_ouvertes` relit ce perimetre elle-meme (jamais passe par l'appelant) et refuse un site non permis.
- Un lecteur sans droit (`invoices`/`contracts`, `trips`, `reports`) recoit « Non visible avec vos droits de lecture », valeur NULL (pgTAP 215).
- Limite connue : un compte qui lit `factures` directement (RLS par module) voit toujours toutes les factures ; la borne de site ne vaut que pour ce tableau de bord. Une politique de site sur `factures` serait une migration a decider.

## 6. Restes

1. Centre des decisions et tableau de bord du poste : non modifies dans cette PR (perimetre T3 et volume) ; leurs compteurs pourraient reprendre les cartes qualifiees.
2. Centre de pilotage : les cartes de `indicateurs_pilotage` n'affichent pas encore la pastille de verite (la colonne `verite` n'existe que dans la nouvelle fonction).
3. Rapports journalier, de poste et mensuel : documents (D-144), pas des tableaux de bord ; non touches.
4. Cout du carburant, des pneus et de la maintenance : non calculables tant que les methodes et devises ne sont pas decidees (D-197) ; le cout par tonne reste partiel ou sans donnees.
5. File d'alertes unique (T5-12) : les alertes de la vue par role sont derivees des compteurs, la table `alerts` reste lue par le panneau historique.

## 7. Decision proposee D-223 (a reporter dans les registres a la fusion)

**D-223 (proposee). Tableaux de bord par role, indicateurs qualifies.** Le tableau de bord propose quatre vues (Direction generale, Exploitation, Chef de parc, Finances), choisies par defaut selon le role du compte et changeables. Ses indicateurs J1 et J2 viennent d'une seule fonction serveur, `tableau_de_bord_indicateurs`, SECURITY INVOKER, qui porte pour chacun periode, source, fiabilite, niveau de verite et heure de calcul ; les montants sont par devise ; un domaine illisible est « non visible », jamais 0 ; un montant sans site (facture, ligne Neemba) n'est attribue a un lecteur de site que par sa reconciliation ou son engin. Chaque carte se compare a la periode precedente de meme duree et, pour le tonnage retenu, a l'objectif ; une carte vide dit quoi saisir et ou. Filtres (periode, site, engin, vue, page) dans l'adresse. Retour arriere : revert de la PR et `DROP FUNCTION public.tableau_de_bord_indicateurs(date, date, uuid, uuid), public.tdb_creances_ouvertes(date, uuid)`.
