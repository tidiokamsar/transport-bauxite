# Livraison T2 (suite) : ecritures serveur restantes et retrait des ecritures directes

Redige le 2026-11-23 (`date -u`), branche `transfo/t2-ecritures-suite` depuis `origin/main` `f389e8e`. Lot de reference : `lots/T2_ECRITURES_SERVEUR_PERFORMANCE.md` (tickets T2-07, T2-09 a T2-15). Modele suivi : `livraisons/T2_ECRITURES.md` (PR #188). Etat : **developpe et teste**, non fusionne, non deploye.

## 1. Resultat

- Les 27 ecritures directes restantes du navigateur (11 tables) passent par des fonctions serveur `SECURITY DEFINER` journalisees. Compteur `scripts/compter-ecritures-directes.mjs` : **0** ecriture directe ; `ECRITURES_DIRECTES_BASELINE` passe de 27 a **0** (`.github/ci-baseline.env`).
- Seule ecriture directe admise (inchangee) : `user_preferences` (preference de langue, `contexts/LanguageContext.tsx`), sur la propre ligne de l'utilisateur, sans donnee metier.
- T2-15 : les politiques d'ecriture directe des 11 tables basculees ici sont retirees (migration separee). Celles des referentiels J1 (PR #188) sont maintenues pour l'instant (section 6).
- `mfa_exige` : seule la porte d'ecriture est livree. Aucune migration, aucun test ni aucun ecran ne l'active ; l'activation reste au proprietaire (KD-17).

## 2. Tables migrees

| Table | Fonctions | Droit (inchange) | Perimetre | Motif exige | Journal |
|---|---|---|---|---|---|
| `vehicle_documents` | `definir_document_vehicule`, `archiver_document_vehicule` | `vehicles` ou admin | `vehicule_permis`, engin d'origine et cible | modification, archivage | `journal_referentiels` |
| `stockages_carburant` | `definir_stockage_carburant`, `changer_statut_stockage_carburant` | `fuel` | `site_permis` | modification, desactivation, reactivation | `journal_referentiels` |
| `maintenance_orders` | `definir_ordre_travail`, `demarrer_ordre_travail`, `cloturer_ordre_travail` (annulation : `annuler_ordre_travail` existante) | `maintenance` ou admin | `ordre_travail_permis`, avant et apres | modification | `journal_referentiels` |
| `maintenance_schedules` | `definir_plan_preventif`, `changer_statut_plan_preventif` | `maintenance` ou admin | `vehicule_permis` | modification, desactivation, reactivation | `journal_referentiels` |
| `stock_items` | `definir_article_stock`, `changer_statut_article_stock` | `stock` ou admin | aucun (referentiel commun) | modification, archivage, reactivation | `journal_referentiels` |
| `warehouses` | `definir_depot` | `stock` ou admin | `site_permis` | modification | `journal_referentiels` |
| `points_controle_depart` | `definir_point_controle_depart`, `changer_statut_point_controle_depart` | admin | - | modification, retrait, reactivation | `journal_referentiels` |
| `settings` | `definir_reglage` (liste blanche `reglage_generique`) | admin | - | toujours | `journal_referentiels` (administrateur seulement) |
| `societe` | `definir_societe` | `settings` ou admin | - | toujours (mentions des factures) | `journal_referentiels` |
| `profiles` | `modifier_profil_utilisateur`, `changer_role_compte`, `marquer_connexion` | admin (`marquer_connexion` : l'appelant) | - | profil, role | `journal_comptes` (actions `profil`, `role`) |
| `quick_actions_log` | aucune : journal technique abandonne (T2-14) | - | - | - | - |

Regles communes (gabarit du lot) : `SET search_path = ''`, `REVOKE ... FROM PUBLIC, anon`, `GRANT ... TO authenticated, service_role` ; fonctions internes (`exiger_ecriture_maintenance`, `exiger_ecriture_stock`, `avancer_ordre_travail`) non executables par `authenticated` ; liste blanche des champs (`champs_saisie`) ; jamais de suppression (archivage ou desactivation motives).

Controles metier ajoutes ou repris cote serveur :
- cuve : desactivation refusee tant que `solde_stockage_carburant` n'est pas nul (acceptation T2-09) ; code, type et site figes apres creation ;
- article : archivage refuse tant qu'un depot detient une quantite non nulle (`v_stock_depots`, acceptation T2-11) ; `quantity_in_stock` non saisissable ; suivi par lot toujours garde par `garde_suivi_article` ;
- depot : code et site figes apres creation ;
- ordre : ouvert -> en cours -> termine (memes regles que l'ecran : seul un ordre en cours se termine) ; numero, demandeur, gardes d'etat et site de l'engin restent tenus par `numeroter_ordre_travail` et `garde_ordre_travail` ;
- document d'engin : echeance posterieure a l'emission, cout positif, document archive fige ;
- reglage : valeur controlee par les declencheurs existants `valider_reglage` et `valider_reglage_delai` ; pneus et delais de fiches gardent leurs fonctions (`definir_reglage_pneu`, `definir_delai_fiche`) et sont hors liste blanche.

Ecrans adaptes : `Documents/VehicleDocumentModal.tsx`, `Documents/VehicleDocumentsView.tsx`, `Fuel/PagesStockage.tsx`, `Maintenance/ActionOrdre.tsx`, `FormulaireOrdre.tsx`, `ActionPlanPreventif.tsx`, `FormulairePlanning.tsx`, `Stock/ActionStock.tsx`, `FormulaireStock.tsx`, `Hse/ControlesDepartView.tsx`, `Settings/ReglagesServeur.tsx`, `Auth/SecuriteCompte.tsx`, `Settings/FicheSociete.tsx`, `Settings/UserModal.tsx`, `contexts/AuthContext.tsx` (`marquer_connexion` ; `signUp`, code mort, retire), `QuickActions/QuickActionsPanel.tsx` (journal retire). Motif ajoute a l'interface partout ou le serveur l'exige (`ui/SectionMotif` sur les formulaires, `motif="obligatoire"` sur les pages d'action, champ motif sur les ecrans de parametrage ; archivage d'un document : invite de saisie du motif).

## 3. Points de securite a faire relire

1. **`mfa_exige` (KD-17)** : `definir_reglage` accepte `mfa_exige` de l'administrateur seulement, motive, journalise ; la valeur `true` n'est acceptee que si le jeton de l'appelant porte `aal = aal2`, et des que la valeur en base vaut `true`, toute ecriture de la cle (levee comprise) exige aussi aal2. Correction de relecture : sans cela, un administrateur en aal1 refuse par la garde aal2 levait l'exigence puis repassait l'operation. **Facteur perdu** : remise a `false` par le role de service (psql sur le serveur ou cle service_role), hors de l'API des comptes, a consigner au journal d'exploitation. L'ecran rappelle que l'activation est une decision du proprietaire.
2. **`changer_role_compte`** : sous `SECURITY DEFINER`, `garde_comptes` ne reconnait plus l'appelant de l'API (`current_user` = proprietaire) ; le refus de modifier son propre role est donc code explicitement dans la fonction. Le dernier administrateur actif reste protege par `garde_comptes` (verrou consultatif), le controle administrateur par `profiles_guard_sensitive_columns`. La garde aal2 de `journal_comptes` s'applique (droits).
3. **`modifier_profil_utilisateur`** : liste blanche (nom, telephone, service, photo) ; role, statut, site exclus. `journal_comptes` ne garde que `{"champs_modifies": [...]}` : pas de telephone ni de photo en clair.
4. **`marquer_connexion`** : `UPDATE ... WHERE id = auth.uid()` seulement ; ne journalise pas. Jusqu'ici l'ecriture directe de `last_login` echouait sans bruit pour tout compte non administrateur (aucune politique).
5. **Lecture du journal** : `journal_referentiel_visible` est redefinie (meme corps pour les cas existants) et borne les nouvelles tables comme leur RLS de lecture ; les reglages (cle texte) restent visibles du seul administrateur.
6. **T2-15** : chaque politique `FOR ALL` retiree est remplacee par une politique `FOR SELECT` de meme condition (`lecture_ecriture_module`, `lecture_administration`, `lecture_admins_full_access`) : la lecture est strictement inchangee. Les conditions ont ete reprises de `pg_policies` apres rejeu de toutes les migrations, puis qualifiees (`public.`, `auth.uid()`) ; a verifier ligne a ligne contre la section 7 (etat avant retrait). Le test 143 verifie qu'aucune politique d'ecriture ne reste sur ces tables.
7. Reglages hors liste blanche : `carte_tuiles_url` (fond de carte de Sangaredi, D-156) y est admis (administrateur, motif) ; `carte_couleurs` (objet jsonb, non saisissable en texte) et `geoloc_note_version_en_vigueur` (version de la note D-151) ne s'ecrivent plus par l'API : migration ou role de service. Aucun ecran ne les ecrivait.
8. Dernier administrateur (`garde_comptes`) : par `desactiver_compte` ou `changer_role_compte`, l'appelant est lui-meme un administrateur actif distinct de la cible (son propre compte est refuse), donc la condition n'est pas atteignable par l'API ; la garde reste verifiee sur tout chemin par `60_saisie_referentiels` (desactivation et changement de role du dernier administrateur refuses).
9. `update_document_status()` (heritage Bolt, SECURITY INVOKER, sans appelant) n'ecrit plus rien si un compte l'appelait : laisse en l'etat, a archiver avec la vague T2-21.

## 4. Migrations (toutes additives et idempotentes)

| Fichier | Contenu |
|---|---|
| `20261215090000_t2_suite_journaux.sql` | operations `archivage`, `demarrage`, `cloture` au journal ; `journal_referentiel_visible` etendue ; `journal_comptes` : colonnes `avant`, `apres`, actions `profil`, `role` |
| `20261215100000_t2_documents_engin_cuves.sql` | documents d'engin, cuves |
| `20261215110000_t2_maintenance_stocks.sql` | ordres, plans preventifs, articles, depots |
| `20261215120000_t2_reglages_comptes.sql` | points de controle, reglages, societe, profils, role, connexion |
| `20261215200000_t2_retrait_ecriture_directe.sql` | T2-15 sur les 11 tables ci-dessus |

## 5. Tests

| Test | Assertions | Couvre |
|---|---|---|
| `140_t2_documents_cuves.test.sql` | 26 | droit refuse, perimetre (engin, site), liste blanche, motif, archivage, solde non nul, auteur pose par le serveur, journal borne au site |
| `141_t2_maintenance_stocks.test.sql` | 30 | droit refuse, perimetre, transitions ouvert -> en cours -> termine, motif, echeance calculee, archivage refuse avec stock, journal |
| `142_t2_reglages_comptes.test.sql` | 30 | reglage hors administrateur, cle hors liste blanche, motif, valeur controlee, `mfa_exige` : activation refusee hors aal2 (jamais activee), points de controle, fiche societe, profil sans donnee personnelle au journal, role (pas le sien, role inconnu), derniere connexion |
| `143_t2_retrait_ecriture_directe.test.sql` | 18 | plus aucune politique d'ecriture, insertions directes refusees, modifications directes sans effet, lecture inchangee |

Tests anterieurs repris parce qu'ils ecrivaient directement ces tables comme jeu d'essai (mise en place passee hors API avec `RESET ROLE`, ou assertion portee sur la fonction serveur equivalente, sans changer ce qu'elle verifie) : `25_registre_carburant`, `28_registre_stocks`, `37_hse`, `44_corrections_ecrans`, `50_stocks_avances`, `51_decisions_hse`, `55_correctifs_revue_achats_maintenance`, `57_archive_tables_sans_politique` (journal des actions rapides : l'ecriture directe est desormais refusee), `113_t3_delais_relances`, et pour la fiche societe et les profils `13_contrats_fondation` et `60_saisie_referentiels` (role et profil par `changer_role_compte` et `modifier_profil_utilisateur` ; la protection du dernier administrateur reste verifiee sur tout chemin).

Resultats (2026-11-23) : typecheck 0 ; `bash scripts/ci-qualite.sh` vert (0 erreur lint, 15 avertissements, 0 ecriture directe) ; `npx vitest run` 445 tests verts ; `bash scripts/rejeu-migrations.sh --tests` : 155 migrations, 102 fichiers pgTAP, 3133 assertions vertes ; E2E Playwright des ecrans touches verts (corrections-ecrans, flotte, saisie-referentiels, hse, stocks-carburant, stocks-magasin, stocks-avances, pages-standard, fenetres, droits-utilisateurs, achats, fiches, fournisseurs, perimetre-site).

## 6. T2-15 : perimetre retenu et reste a faire

Retire ici : politiques d'ecriture de `vehicle_documents`, `stockages_carburant`, `maintenance_orders`, `maintenance_schedules`, `stock_items`, `warehouses`, `points_controle_depart`, `settings`, `societe`, `profiles`, `quick_actions_log`. Verifications : compteur a 0, grep des constructeurs `.insert/.update/.upsert/.delete` dans `src/` (aucun), synchronisation mobile par RPC seulement (`fileHorsLigne.ts`, `synchroniser_saisies_mobile`), aucune fonction `SECURITY INVOKER` n'ecrit ces tables (requete sur `pg_proc.prosrc`), fonction d'Edge `admin-utilisateurs` sous cle de service.

**Non retire (referentiels J1 de la PR #188)** : `contrats`, `contrat_versions`, `contrat_tarifs`, `contrat_engagements`, `comites_contrat`, `comite_actions`, `distances_reference`, `vehicles`, `drivers`, `habilitations_chauffeur`, `habilitations_requises`, `sites`, `fermetures_site`, `organisations`. Aucun ecran ne les ecrit plus directement, mais dix fichiers pgTAP anterieurs les ecrivent comme jeu d'essai ou verifient des gardes par ecriture directe : `13_contrats_fondation`, `18_suivi_recouvrement`, `22_perimetre_site`, `27_releves_kilometriques`, `30_infrastructures_sites`, `34_habilitations_chauffeurs`, `52_correctifs_revue_carburant_sites`, `53_correctifs_revue_exploitation`, `56_correctifs_contre_revue`, `60_saisie_referentiels`, et l'assertion 29 de `44_corrections_ecrans` (archivage d'un chauffeur). Leur reprise (meme methode qu'en section 5) puis une migration `t2_retrait_ecriture_directe_j1` forment la prochaine PR du lot ; la requete de generation et le texte inverse sont prets (meme procede que la section 7).

## 7. Retour arriere

Ecrans : revert. Fonctions et journaux : restent sans appelant (additifs). Politiques retirees par T2-15 : migration inverse, a l'identique de l'etat avant retrait :

```sql
DROP POLICY IF EXISTS "lecture_ecriture_module" ON public.maintenance_orders;
CREATE POLICY "ecriture_module" ON public.maintenance_orders FOR ALL TO authenticated
  USING (((public.has_module_write('maintenance') OR public.is_admin()) AND public.ordre_travail_permis(site_id, vehicle_id)))
  WITH CHECK (((public.has_module_write('maintenance') OR public.is_admin()) AND public.ordre_travail_permis(site_id, vehicle_id)));
DROP POLICY IF EXISTS "lecture_ecriture_module" ON public.maintenance_schedules;
CREATE POLICY "ecriture_module" ON public.maintenance_schedules FOR ALL TO authenticated
  USING (((public.has_module_write('maintenance') OR public.is_admin()) AND public.vehicule_permis(vehicle_id)))
  WITH CHECK (((public.has_module_write('maintenance') OR public.is_admin()) AND public.vehicule_permis(vehicle_id)));
CREATE POLICY "administration" ON public.points_controle_depart FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());
DROP POLICY IF EXISTS "lecture_admins_full_access" ON public.profiles;
CREATE POLICY "Admins full access" ON public.profiles FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());
CREATE POLICY "ecriture_personnelle" ON public.quick_actions_log FOR INSERT TO authenticated
  WITH CHECK ((user_id = auth.uid()));
DROP POLICY IF EXISTS "lecture_administration" ON public.settings;
CREATE POLICY "administration" ON public.settings FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());
CREATE POLICY "ecriture_module" ON public.societe FOR UPDATE TO authenticated
  USING ((public.has_module_write('settings') OR public.is_admin()))
  WITH CHECK ((public.has_module_write('settings') OR public.is_admin()));
DROP POLICY IF EXISTS "lecture_ecriture_module" ON public.stock_items;
CREATE POLICY "ecriture_module" ON public.stock_items FOR ALL TO authenticated
  USING ((public.has_module_write('stock') OR public.is_admin()))
  WITH CHECK ((public.has_module_write('stock') OR public.is_admin()));
CREATE POLICY "creation_module" ON public.stockages_carburant FOR INSERT TO authenticated
  WITH CHECK ((public.has_module_write('fuel') AND public.site_permis(site_id)));
CREATE POLICY "modification_module" ON public.stockages_carburant FOR UPDATE TO authenticated
  USING ((public.has_module_write('fuel') AND public.site_permis(site_id)))
  WITH CHECK ((public.has_module_write('fuel') AND public.site_permis(site_id)));
DROP POLICY IF EXISTS "lecture_ecriture_module" ON public.vehicle_documents;
CREATE POLICY "ecriture_module" ON public.vehicle_documents FOR ALL TO authenticated
  USING (((public.has_module_write('vehicles') OR public.is_admin()) AND public.vehicule_permis(vehicle_id)))
  WITH CHECK (((public.has_module_write('vehicles') OR public.is_admin()) AND public.vehicule_permis(vehicle_id)));
DROP POLICY IF EXISTS "lecture_ecriture_module" ON public.warehouses;
CREATE POLICY "ecriture_module" ON public.warehouses FOR ALL TO authenticated
  USING (((public.has_module_write('stock') OR public.is_admin()) AND public.site_permis(site_id)))
  WITH CHECK (((public.has_module_write('stock') OR public.is_admin()) AND public.site_permis(site_id)));
```

Ordre de deploiement : ecrans et fonctions avant ou avec la migration T2-15 (un client ancien en cache qui ecrirait directement serait refuse). Le service worker versionne (T6) recharge l'application a la mise a jour.

## 8. Ecarts au lot de reference

- Numerotation : migrations `20261215...` et tests 140 a 143 (plage attribuee) au lieu de `20261210...` et 100 a 103 du lot.
- T2-07 « piece jointe obligatoire si le type l'exige (parametrage existant) » : aucun parametrage de ce type n'existe ; pas de controle invente (la piece passe par `enregistrer_piece_jointe`).
- T2-10 `cloturer_ordre_travail` : pas de sortie de stock a la cloture ; depuis D-180 les pieces passent par les fiches FST et FRS du magasin (mouvement a la validation). KD-09 non tranche : option par defaut (ordres conserves pour les interventions a charge KOGON).
- T2-12 : droit des points de controle laisse a l'administrateur (politique existante) au lieu de `trips`.
- T2-13 : role change par une fonction dediee `changer_role_compte` (motif, journal), le lot ne prevoyant que l'exclusion du role de `modifier_profil_utilisateur`.
- T2-14 : `definir_preference` non cree, la preference de langue reste une ecriture directe admise (consigne de la session) ; `quick_actions_log` abandonne (table conservee, lecture personnelle inchangee).
- T2-15 limite aux tables de cette PR (section 6).

## 9. Decision proposee (D-200, a consigner par le proprietaire du registre)

| D-200 | 2026-11-23 | Proposee (branche `transfo/t2-ecritures-suite`, lot T2 ; non deployee) | **Fin des ecritures directes du navigateur (lot T2, deuxieme livraison)**. (1) Documents d'engin, cuves de carburant, ordres de travail, plans preventifs, articles, depots, points de controle avant depart, reglages serveur, fiche societe et comptes s'ecrivent par des fonctions `SECURITY DEFINER` : droit de module inchange, perimetre de site (`vehicule_permis`, `ordre_travail_permis`, `site_permis`), liste blanche des champs, motif obligatoire pour toute modification d'une donnee enregistree et tout changement d'etat, journal (`journal_referentiels` lisible dans le seul perimetre, `journal_comptes` sans donnee personnelle en clair). Desactivation d'une cuve refusee tant que son solde n'est pas nul ; archivage d'un article refuse tant qu'un depot en detient. (2) `definir_reglage` : liste blanche des cles, administrateur, motif ; `mfa_exige` n'est accepte a `true` que d'une session aal2 et son activation reste une decision du proprietaire (KD-17). (3) Role d'un compte par `changer_role_compte` (motif, jamais le sien) ; `last_login` par `marquer_connexion` ; journal des actions rapides abandonne. (4) Compteur `ECRITURES_DIRECTES_BASELINE` a 0 ; seule ecriture directe admise : la preference de langue. (5) T2-15 : politiques d'ecriture directe retirees sur ces onze tables, lecture strictement inchangee ; celles des referentiels J1 le seront apres reprise des tests pgTAP qui les ecrivent encore. |
