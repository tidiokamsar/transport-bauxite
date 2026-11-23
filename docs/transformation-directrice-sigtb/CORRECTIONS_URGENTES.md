# Corrections urgentes constatees pendant l'etude

Documentees separement, conformement au mandat (partie XIX) : **aucune n'est appliquee pendant l'etude**. Elles forment le lot T0 (doc 33) et s'appliquent par migration additive et PR dediee, apres accord du proprietaire puisque la production n'est plus en demonstration (D-190).

| Id | Constat | Preuve | Risque | Correction proposee |
|---|---|---|---|---|
| C-01 | Test unitaire rouge sur `main` : sept cles GPS absentes de `Search/recherche.test.ts` (402/405) | doc 01, doc 07 R-16 | CI locale rouge, cliquet inoperant | Mettre a jour les attentes du test |
| C-02 | `generate_random_position_in_zone` executable par `anon` | doc 07 R-15 | Fonction de donnees aleatoires exposee sans compte (regle 1 non negociable) | `REVOKE EXECUTE FROM PUBLIC, anon, authenticated` puis deplacement en archive |
| C-03 | `log_user_activity` sans `search_path`, auteur falsifiable | doc 31 | Detournement du chemin de recherche, journal non fiable | `SET search_path = ''`, auteur force a `auth.uid()` |
| C-04 | `valider_tare` ne verifie pas que le validateur differe du proposant | doc 14 | Une personne propose et valide seule une tare qui determine le tonnage | Garde `separation_violee` |
| C-05 | 50 migrations datees dans le futur ; le script applique tout fichier non passe quel que soit son rang | doc 26 R-ARCH-1 | Ordre different entre production et rejeu | Regle : toute nouvelle migration date au-dela du maximum present ; controle d'ordre dans `deploy/vps/appliquer-migrations.sh` |
| C-06 | Tableau de bord, carte en direct, fiche vehicule et IoT lisent `vehicle_tracking` / `iot_gps_readings`, non alimentees depuis D-156 | doc 07 R-02, doc 27 | Positions figees affichees (regle 5 non negociable) | Lire `v_dernieres_positions` ou afficher "sans donnees" |
| C-07 | Ecran paie actif sur fonction retiree, ecritures directes `payroll_records` | doc 07 R-06 | Ecran casse | Retirer du menu avec mention "non repris" |
| C-08 | Constat revise le 2026-11-23 : rejeu complet refait le 2026-11-23 : 129 migrations sur 129, 81 fichiers pgTAP, 2 774 assertions vertes (`preuves/controles-2026-11-23.log`) ; restauration testee IDENTIQUE sur le serveur le 2026-11-22 a `b945616` (127 migrations, PostGIS inclus ; journal `docs/SIGTB_2.0_HEBERGEMENT_VPS.md`). Reste : aucun parcours J1 rejoue contre une vraie base ; restauration a refaire a la version courante, duree mesuree | doc 32, preuves | Etat "Teste" de la chaine J1 non prouve | Parcours J1 en conteneur jetable (ticket T3-13) ; restauration mesuree au prochain deploiement |
| C-09 | `geofence-monitor` tourne avec la cle de service sans controler l'appelant ; pas d'en-tete CSP ; pas de limite de debit sur les fonctions appelees par les tablettes | doc 31 S-5 | Appel abusif, injection de contenu | Controle du jeton appelant ; CSP dans `deploy/vps/sigtb.caddy` selon la procedure du serveur partage ; limite par appareil |

Hors code, a la charge du proprietaire : copie de sauvegarde hors serveur (doc 31 S-1), reprise des revues independantes avant la premiere facture reelle (S-2), activation de la double authentification (S-3).
