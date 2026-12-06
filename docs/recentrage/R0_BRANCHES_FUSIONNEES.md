# Branches distantes fusionnees (lot R0, 2026-12-06)

Liste etablie par `git fetch --prune origin` puis `git branch -r --merged origin/main` (origin/main = dc9c35a). Toutes ces branches sont contenues dans `main` : leur suppression ne perd aucun commit. **Rien n'a ete supprime** : la suppression des branches est un arret obligatoire du mandat (section 9, point 3) ; elle attend l'accord du proprietaire (`10_A_FOURNIR_PAR_LE_PROPRIETAIRE.md`).

Commande prete, a lancer seulement apres accord (supprime les branches distantes de la liste, une par une, sans forcer) :

```bash
git fetch --prune origin
sed -n 's/^- `origin\/\(.*\)`$/\1/p' docs/recentrage/R0_BRANCHES_FUSIONNEES.md | while read b; do
  git merge-base --is-ancestor "origin/$b" origin/main && git push origin --delete "$b"
done
```

## Branche non fusionnee (a conserver)

- `origin/simplification/saisie-directe` : D-263 (saisie directe des pleins et des pointages), garee et rattachee a R3 ou R4.

## Branches fusionnees par prefixe

| Prefixe | Nombre |
|---|---|
| docs | 68 |
| transfo | 51 |
| integ | 31 |
| fix | 26 |
| lot-12 | 10 |
| lot-13 | 9 |
| lot-02 | 7 |
| secu | 6 |
| lot-06 | 6 |
| test | 5 |
| lot-ui | 5 |
| simplification | 4 |
| outillage | 4 |
| lot-recette | 4 |
| lot-android | 4 |
| lot-11 | 4 |
| lot-08 | 4 |
| lot-07 | 4 |
| lot-01 | 4 |
| lot-transport | 3 |
| lot-j1 | 3 |
| lot-10 | 3 |
| rattrapage | 2 |
| lot-23 | 2 |
| lot-21 | 2 |
| lot-19 | 2 |
| lot-17 | 2 |
| lot-15 | 2 |
| lot-09 | 2 |
| lot-05 | 2 |
| lot-04 | 2 |
| lot-03 | 2 |
| revue | 1 |
| lot-rh | 1 |
| lot-ref | 1 |
| lot-demo | 1 |
| lot-33 | 1 |
| lot-32 | 1 |
| lot-31 | 1 |
| lot-30 | 1 |
| lot-29 | 1 |
| lot-28 | 1 |
| lot-27 | 1 |
| lot-26 | 1 |
| lot-25 | 1 |
| lot-24 | 1 |
| lot-20 | 1 |
| lot-18 | 1 |
| lot-16 | 1 |
| lot-15b | 1 |
| lot-14 | 1 |
| lot-13-14 | 1 |
| lot-11-12 | 1 |
| lot-09b | 1 |
| lot-06-07 | 1 |
| lot-00 | 1 |
| feat | 1 |
| audit | 1 |
| **Total** | 311 |

## Liste complete (311)

- `origin/audit/prod-0fe43ee`
- `origin/docs/benchmark-terrain`
- `origin/docs/catalogue-fiches-reference`
- `origin/docs/catalogue-groupe-a`
- `origin/docs/catalogue-groupe-b`
- `origin/docs/catalogue-groupe-c`
- `origin/docs/catalogue-groupe-d`
- `origin/docs/catalogue-groupe-e`
- `origin/docs/catalogue-maitre`
- `origin/docs/cdc-directeur`
- `origin/docs/consolidation-t1-t6`
- `origin/docs/d151`
- `origin/docs/d190-purge`
- `origin/docs/d257-exemple-production`
- `origin/docs/decisions-d033-d036`
- `origin/docs/demonstration-pdf`
- `origin/docs/deploiement-7dc90b2`
- `origin/docs/deploiement-8144424`
- `origin/docs/deploiement-820c13a`
- `origin/docs/deploiement-d072`
- `origin/docs/deploiements-d071-d063-d074`
- `origin/docs/deploiements-d075-d066`
- `origin/docs/guides-integration`
- `origin/docs/industrialisation`
- `origin/docs/industrialisation-integ`
- `origin/docs/interconnexion-voyages`
- `origin/docs/journal-29c12e4`
- `origin/docs/journal-2dbf55a`
- `origin/docs/journal-317ef60`
- `origin/docs/journal-3444da9`
- `origin/docs/journal-46101a2`
- `origin/docs/journal-4933fdd`
- `origin/docs/journal-57340e5`
- `origin/docs/journal-7174503`
- `origin/docs/journal-77d2c99`
- `origin/docs/journal-7ced30a`
- `origin/docs/journal-7e62c4b`
- `origin/docs/journal-87f7dfe`
- `origin/docs/journal-919d70a`
- `origin/docs/journal-apk060`
- `origin/docs/journal-c35b272`
- `origin/docs/journal-ca04a51`
- `origin/docs/journal-cb04383`
- `origin/docs/journal-d8ca379`
- `origin/docs/journal-d923a8c`
- `origin/docs/journal-demo-complement`
- `origin/docs/journal-demo-dg`
- `origin/docs/journal-deploiements-1116`
- `origin/docs/journal-exemple-complet`
- `origin/docs/lot0-lot1-cdc-directeur`
- `origin/docs/lot0-lot1-integ`
- `origin/docs/mandat-phase-0`
- `origin/docs/mandat-v2`
- `origin/docs/manuels-phase-3`
- `origin/docs/manuels-sigtb`
- `origin/docs/matrice-12-blocs`
- `origin/docs/matrice-fiches-mobile`
- `origin/docs/purge-demonstration`
- `origin/docs/pv-recette-j1`
- `origin/docs/recette-mise-a-niveau`
- `origin/docs/remise-ada5865`
- `origin/docs/remise-integ`
- `origin/docs/remise-proprietaire`
- `origin/docs/revue-fonctionnelle`
- `origin/docs/runbook-cron`
- `origin/docs/transformation-approfondie`
- `origin/docs/transformation-directrice`
- `origin/docs/tutoriel-engins-facturation`
- `origin/docs/video-presentation`
- `origin/feat/voyage-execution-guide`
- `origin/fix/arrets-securite`
- `origin/fix/chargement-modules-apres-deploiement`
- `origin/fix/compatibilite-telephone`
- `origin/fix/creation-site`
- `origin/fix/demo-pesee-deux-sources`
- `origin/fix/ecrans-referentiel-vide`
- `origin/fix/ecrans-referentiel-vide-revue`
- `origin/fix/etat-creances-avoirs`
- `origin/fix/exemple-alertes-actualisation`
- `origin/fix/fenetres-defilement`
- `origin/fix/georeperage-dessin`
- `origin/fix/note-geoloc-ecran`
- `origin/fix/panneau-recommandations`
- `origin/fix/poste-camion-autre-site`
- `origin/fix/recette-echec-pgtap`
- `origin/fix/reenregistrement-appareil`
- `origin/fix/rejeu-faux-vert`
- `origin/fix/restauration-extensions`
- `origin/fix/revue-d251-d253`
- `origin/fix/tare-tracteur-remorque`
- `origin/fix/test-280-retenu`
- `origin/fix/test-51-embauche`
- `origin/fix/test20-journal-production`
- `origin/fix/test22-comptages-borne`
- `origin/fix/test51-tonnage`
- `origin/fix/test86-d164`
- `origin/integ/android`
- `origin/integ/android-align`
- `origin/integ/android-build`
- `origin/integ/cachets-pneus`
- `origin/integ/catalogue`
- `origin/integ/documents-reprise`
- `origin/integ/etat-mensuel`
- `origin/integ/fer-decisions`
- `origin/integ/fermeture-j1`
- `origin/integ/fiches-cycle`
- `origin/integ/fiches-lots`
- `origin/integ/fret`
- `origin/integ/lot11-12`
- `origin/integ/lot13-14`
- `origin/integ/lot15`
- `origin/integ/lot9`
- `origin/integ/lot9b`
- `origin/integ/lots-d082-d084`
- `origin/integ/matrice`
- `origin/integ/menu`
- `origin/integ/note-geoloc`
- `origin/integ/pages-j1`
- `origin/integ/pages-j2`
- `origin/integ/pages-socle`
- `origin/integ/pneus`
- `origin/integ/pneus-ecrans`
- `origin/integ/recup-prod-5129df9`
- `origin/integ/vague1`
- `origin/integ/vague2`
- `origin/integ/voyages-fin`
- `origin/integ/voyages-i2-i8`
- `origin/lot-00/audit-transformation`
- `origin/lot-01/assainissement-p0`
- `origin/lot-01/decisions-hse-integration`
- `origin/lot-01/mfa-client`
- `origin/lot-01/typescript-zero`
- `origin/lot-02/derogations-d082`
- `origin/lot-02/gardes-perimetre`
- `origin/lot-02/infrastructures-sites`
- `origin/lot-02/organisation-integration`
- `origin/lot-02/perimetre-etendu`
- `origin/lot-02/perimetre-site`
- `origin/lot-02/tenancy-organisation`
- `origin/lot-03/planification-v1`
- `origin/lot-03/postes`
- `origin/lot-04/planification-avancee-integration`
- `origin/lot-04/synchro-hors-ligne`
- `origin/lot-05/gps-carte`
- `origin/lot-05/habilitations-chauffeurs`
- `origin/lot-06-07/flotte-georeperage`
- `origin/lot-06/dispatch-control-center`
- `origin/lot-06/dispatch-voyages-integration`
- `origin/lot-06/voyages-cycle`
- `origin/lot-06/voyages-i1-i5`
- `origin/lot-06/voyages-i2-i8`
- `origin/lot-06/voyages-i6-i7`
- `origin/lot-07/fiches-quatre-gestes`
- `origin/lot-07/fiches-terrain-cycle`
- `origin/lot-07/releves-cbg`
- `origin/lot-07/releves-kilometriques`
- `origin/lot-08/appareils`
- `origin/lot-08/evenements-terrain`
- `origin/lot-08/flotte-integration`
- `origin/lot-08/remise-a-niveau`
- `origin/lot-09/centre-controle`
- `origin/lot-09/dispatch-v1`
- `origin/lot-09b/centre-controle-decisions`
- `origin/lot-10/carburant-cbg`
- `origin/lot-10/registre-carburant`
- `origin/lot-10/tonnage-net-sigtb`
- `origin/lot-11-12/jumeau-cycles`
- `origin/lot-11/immobilisations`
- `origin/lot-11/interventions-loueur`
- `origin/lot-11/pilote-fret`
- `origin/lot-11/registre-stocks`
- `origin/lot-12/cachets-parametres-pneus`
- `origin/lot-12/contrats-fondation`
- `origin/lot-12/facturation-par-engin`
- `origin/lot-12/fiches-terrain`
- `origin/lot-12/phase4-suivi-recouvrement`
- `origin/lot-12/phase5-factures-neemba`
- `origin/lot-12/pneumatiques`
- `origin/lot-12/pneus-cycle-de-vie`
- `origin/lot-12/pneus-ecrans`
- `origin/lot-12/reconciliation-factures`
- `origin/lot-13-14/dispatch-recommande`
- `origin/lot-13/catalogue-reference`
- `origin/lot-13/catalogue-t2`
- `origin/lot-13/circuit-achat`
- `origin/lot-13/dispatch-decisions`
- `origin/lot-13/fiches-t5-vague1`
- `origin/lot-13/libelles-carburant`
- `origin/lot-13/moteur-documents-t1`
- `origin/lot-13/pilote-fc`
- `origin/lot-13/sync-mobile-t1`
- `origin/lot-14/pesee-agent-kogon`
- `origin/lot-15/hse`
- `origin/lot-15/simulation`
- `origin/lot-15b/fournisseurs-integration`
- `origin/lot-16/paiements-fournisseur`
- `origin/lot-17/stocks-avances-integration`
- `origin/lot-17/validations-notifications`
- `origin/lot-18/corrections-ecrans-integration`
- `origin/lot-19/centre-pilotage`
- `origin/lot-19/contrats-finance-integration`
- `origin/lot-20/reporting-integration`
- `origin/lot-21/etat-mensuel-production`
- `origin/lot-21/moyens-generaux-integration`
- `origin/lot-23/documents-reprise`
- `origin/lot-23/pieces-jointes`
- `origin/lot-24/fiches-moteur-generique`
- `origin/lot-25/fiches-flotte`
- `origin/lot-26/fiches-pneus-hse`
- `origin/lot-27/fiches-maintenance-carburant`
- `origin/lot-28/fiches-postes-stocks`
- `origin/lot-29/documents-officiels`
- `origin/lot-30/documents-pdf`
- `origin/lot-31/e2e-adaptation`
- `origin/lot-32/fiche-fer`
- `origin/lot-33/decisions-fiches`
- `origin/lot-android/alignement`
- `origin/lot-android/build`
- `origin/lot-android/compilation`
- `origin/lot-android/sigtb-terrain`
- `origin/lot-demo/donnees-exemple`
- `origin/lot-j1/defauts-bloquants`
- `origin/lot-j1/fermeture-chaine`
- `origin/lot-j1/pesee-deux-sources`
- `origin/lot-recette/donnees-exemple`
- `origin/lot-recette/exemple-complet`
- `origin/lot-recette/exemple-modules-restants`
- `origin/lot-recette/exemple-tous-ecrans`
- `origin/lot-ref/saisie-referentiels`
- `origin/lot-rh/fiche-employe`
- `origin/lot-transport/operations-transport`
- `origin/lot-transport/operations-transport-2`
- `origin/lot-transport/operations-transport-3`
- `origin/lot-ui/menu-gps`
- `origin/lot-ui/menu-nettoyage`
- `origin/lot-ui/pages-detail-socle`
- `origin/lot-ui/pages-j1`
- `origin/lot-ui/pages-j2`
- `origin/outillage/port-e2e`
- `origin/outillage/purge-demonstration`
- `origin/outillage/restauration-droits`
- `origin/outillage/test-restauration`
- `origin/rattrapage/d095-tare`
- `origin/rattrapage/moteur-documents-prod`
- `origin/revue/correctifs-d041-d062`
- `origin/secu/archive-tables-sans-politique`
- `origin/secu/droits-par-utilisateur`
- `origin/secu/ecritures-perimetre-finance`
- `origin/secu/perimetre-factures`
- `origin/secu/perimetre-site-lectures`
- `origin/secu/tranche-0`
- `origin/simplification/audit`
- `origin/simplification/navigation-accueil`
- `origin/simplification/operations-rapides`
- `origin/simplification/vocabulaire`
- `origin/test/empreintes-distinctes`
- `origin/test/pgtap-162-perimetre`
- `origin/test/pgtap-81-minuit`
- `origin/test/pgtap-83-donnees-reelles`
- `origin/test/pgtap-donnees-reelles`
- `origin/transfo/android-050`
- `origin/transfo/android-060`
- `origin/transfo/android-terrain`
- `origin/transfo/apk-connexion`
- `origin/transfo/carburant-choix`
- `origin/transfo/carburant-cmup`
- `origin/transfo/carburant-qr-camion`
- `origin/transfo/carte-evenements`
- `origin/transfo/carte-sangaredi`
- `origin/transfo/charge-messages`
- `origin/transfo/controle-depart-type`
- `origin/transfo/declarations-techniques`
- `origin/transfo/defauts-releve`
- `origin/transfo/documents-signatures`
- `origin/transfo/ergonomie-web`
- `origin/transfo/espaces-metier`
- `origin/transfo/gestion-modules`
- `origin/transfo/mission-consignes`
- `origin/transfo/mon-poste-atelier`
- `origin/transfo/note-geoloc-facultative`
- `origin/transfo/ocr-tickets`
- `origin/transfo/plans-dispatch`
- `origin/transfo/plans-site`
- `origin/transfo/poste-camion`
- `origin/transfo/previsions`
- `origin/transfo/qr-pneus-articles`
- `origin/transfo/rapports-periodiques`
- `origin/transfo/refonte-visuelle`
- `origin/transfo/t0-fondations`
- `origin/transfo/t1-restes`
- `origin/transfo/t1-suite`
- `origin/transfo/t1-une-porte`
- `origin/transfo/t2-ecritures`
- `origin/transfo/t2-ecritures-suite`
- `origin/transfo/t2-pagination`
- `origin/transfo/t2-performance`
- `origin/transfo/t3-restes`
- `origin/transfo/t3-validations`
- `origin/transfo/t4-charte`
- `origin/transfo/t4-ecrans`
- `origin/transfo/t4-restes`
- `origin/transfo/t4-routes`
- `origin/transfo/t5-couts-pilotage`
- `origin/transfo/t6-mobilite`
- `origin/transfo/t6-restes`
- `origin/transfo/t6-tablette`
- `origin/transfo/tableaux-de-bord`
- `origin/transfo/tdb-metiers`
- `origin/transfo/telephone-etapes`
- `origin/transfo/temps-arrets`
- `origin/transfo/terrain-carburant-stock-pneus`
