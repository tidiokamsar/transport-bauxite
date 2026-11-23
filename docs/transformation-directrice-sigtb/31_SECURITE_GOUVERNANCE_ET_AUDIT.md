# 31. Securite, gouvernance et audit

Groupe F. Redige le 2026-11-22 (`date -u`) sur `main` `ea79b53`, par lecture du depot, sans acces au serveur ; ce qui depend de l'etat de production est marque HYPOTHESE ou « a verifier en production ». Reference existante : `docs/SIGTB_SECURITY_SPEC.md` (D-166), confrontee au code. Aucun correctif n'a ete fait (mission d'etude, `00_CADRE`).

## 1. Identites et cycle de vie des comptes

| Etape | Mecanisme | Preuve | Statut |
|---|---|---|---|
| Inscription libre | Fermee : `regler DISABLE_SIGNUP true` | `deploy/vps/installer.sh` l. 63 ; `docker-compose.yml` l. 85 | EXISTANT ET FONCTIONNEL (valeur reelle du `.env` a verifier en production) |
| Creation | Edge `admin-utilisateurs` : appelant `is_admin` ; mot de passe 12 caracteres minimum ; profil ne inactif ; perimetre ecrit par `definir_site_compte` (site, ou global motive) ; activation par `activer_compte_cree` avec journal ; annulation si une etape echoue ; jamais global par defaut | `admin-utilisateurs/index.ts` l. 15, 36, 51 a 130 | EXISTANT ET FONCTIONNEL |
| Escalade de role | Garde des profils (un compte ne change pas son propre role) | `20260903090000_protect_profiles_role_escalation.sql` ; test 01 | EXISTANT ET FONCTIONNEL |
| Suspension | `profiles.status <> 'active'` annule tous les droits : `has_module_view`, `has_module_write`, `site_permis`, `is_admin` testent `status = 'active'` | `20261121140000_organisation.sql` l. 318 a 334, 865 a 921 ; `20261108090000_durcir_is_admin.sql` l. 21 a 33 | EXISTANT ET FONCTIONNEL ; la session GoTrue reste valide jusqu'a expiration du JWT mais n'ouvre plus rien |
| Revocation definitive | Pas de suppression de compte (`profiles` conserve) ; bannissement GoTrue pour les acteurs d'exemple (D-084) | `CLAUDE.md` etat connu | EXISTANT MAIS INCOMPLET : pas de procedure documentee de depart d'un salarie |
| Journal des comptes | `journal_comptes` | doc 27 | EXISTANT |

## 2. Roles, permissions, perimetres

| Niveau | Mecanisme | Preuve |
|---|---|---|
| Role | enum `user_role` : admin, director, operations_manager, fleet_manager, maintenance_chief, logistician, accountant, driver, contract_manager | `SIGTB_SECURITY_SPEC.md` 3.1 |
| Matrice role x module | `role_permissions` (`can_create`, `can_edit`...) | D-010, D-012, `20261108100000` |
| Exception par utilisateur | `droits_utilisateur` (lecture, ecriture, aucun) prime sur le role ; ecrite par `definir_droit_module`, journal `journal_droits_modules` | D-036 ; `has_module_write` l. 904 a 916 |
| Delegation | `delegations_droits` (debut, fin, revocation) ; effective seulement si delegue actif, delegant titulaire du droit, module different de `settings`, perimetre du delegue inclus dans celui du delegant | `delegation_effective` l. 814 a 829 ; `delegation_en_vigueur` l. 833 a 849 |
| Remplacement | Assure par la delegation datee (pas de mecanisme « interim » distinct) | idem |
| Site | `site_permis(site)` : site du profil, ou affectation en cours (`perimetre_affecte`), ou global (site NULL et non affecte) ; gardes d'ecriture par declencheurs (D-039) | l. 318 a 334 |
| Objet | `voyage_permis`, `vehicule_permis` | D-046, `20261115210000_perimetre_etendu.sql` |
| Separation des taches | `separation_violee(auteur, module_appelant, module_acte, date)` : l'auteur, ou celui dont il est le delegant, ne valide pas | l. 1403 a 1419 ; appels dans `valider_cloture_poste`, `cloturer_planification` |
| Signature financiere | Facture signee par `director` seulement (D-029) | D-029 |
| Derogation consciente | `contract_manager` cumule (D-026) | D-026 |

```mermaid
flowchart TB
  subgraph Decision d'acces a une ecriture
    A[RPC appelee] --> B{has_module_write module}
    B -->|faux| R1[42501]
    B -->|vrai| C{objet dans le perimetre<br/>site_permis / voyage_permis}
    C -->|faux| R2[introuvable, meme message]
    C -->|vrai| D{separation_violee ?}
    D -->|oui| R3[42501 autre personne requise]
    D -->|non| E{action sensible<br/>et mfa_exige}
    E -->|oui, aal1| R4[42501 second facteur]
    E -->|non ou aal2| F[ecriture + journal]
  end
```

Coherence web, PWA et Android :

| Client | Identite | Porte | Droits |
|---|---|---|---|
| Web | JWT GoTrue | RPC + vues | role, `droits_utilisateur`, perimetre |
| PWA hors ligne | JWT GoTrue (au renvoi) | `synchroniser_saisies_mobile`, liste blanche `sync_operations_autorisees` | memes droits, reverifies a l'arrivee (la file n'est jamais presentee comme validee, `src/lib/offline.ts` en-tete) |
| Tablette Android | Jeton d'appareil `X-SIGTB-Jeton` (hache SHA-256, 90 jours parametrables, statuts suspendu, revoque, remplace) + service ouvert par code chauffeur 6 chiffres (bcrypt, essais limites) | RPC `appareil_*` executables par `anon` | perimetre de l'appareil (site, camion associe) ; aucun compte GoTrue par chauffeur |

## 3. Audit

| Exigence | Etat | Preuve |
|---|---|---|
| Auteur | Colonnes `*_par uuid REFERENCES auth.users` sur les tables des lots | doc 27, section 4 |
| Date | `*_le timestamptz` par transition ; deux dates pour les faits terrain | `trip_events`, `evenements_operationnels` |
| Objet, action | 37 tables de journal publiques (`*journal*`, `*_evenements`, `*events`) | doc 27 |
| Avant / apres | `trip_events.etat_avant`, `etat_apres` ; `donnees jsonb` ailleurs ; pas de format uniforme | `20261110120000_cycle_voyage.sql` l. 65 a 76 |
| Motif | Exige par les fonctions de correction et d'annulation (ex. `appareil_revoquer(uuid, text)`) | signatures |
| Immuabilite | Declencheurs de refus (15 messages « immuable »), ex. `appareils_trace_immuable` | `20261202090000_appareils.sql` l. 238 a 241 |
| Trou d'audit | Ecritures directes de l'interface sur 27 tables (`settings`, `vehicles`, `drivers`, `sites`, `contrats`, `maintenance_orders`, `stock_items`, `payroll_records`...) sans journal garanti | doc 26, section 3 |
| Journal falsifiable | `log_user_activity(text, jsonb)` : `SECURITY DEFINER` sans `search_path`, insertion libre dans `user_activity_logs` par tout compte connecte | base de reference l. 1174 a 1188 ; `20261109120000` (anon retire, `authenticated` conserve) ; appelee par `Settings/UserModal.tsx` l. 238, 267 |

Cible : un journal par objet a etats (existant) plus une **vue d'audit unifiee** (auteur, date, objet, action, avant, apres, motif) au-dessus des journaux, sur le modele de `v_journal_voyage` ; aucune table d'audit generique par declencheur (volume, doublon avec les journaux metier).

## 4. MFA

`garde_aal2` exige le niveau `aal2` pour les droits, les rectifications de tickets et la signature de facture **seulement si** le reglage `mfa_exige` vaut `true` (`20261114130000_garde_aal2.sql` l. 8 a 12 et 47). Reglage desactive tant que les facteurs TOTP ne sont pas inscrits (`SIGTB_SECURITY_SPEC.md` 11, point 3). Test 24. Statut : EXISTANT MAIS INCOMPLET ; activation = « toujours demander » (bloc 1, section 4).

Recommandation : inscription TOTP des comptes `admin` et `director` avant la premiere facture reelle, puis `mfa_exige = true` ; la cle `mfa_exige` est un `settings` ecrit par l'interface (`upsert`, doc 26). Ecriture reservee a `is_admin()` (politique `administration`, `20261110090000_droits_par_role.sql` l. 118 a 120) et validee par le declencheur `valider_reglage` (`20261121120000_contrats_finance.sql` l. 1710), mais **aucun journal** des changements de reglage n'a ete trouve : le passage de `mfa_exige` a `false` ne laisserait pas de trace. Mesure : fonction `definir_reglage` journalisee.

## 5. Secrets

| Secret | Emplacement | Constat |
|---|---|---|
| Cles de la pile (JWT, `service_role`, base, SMTP) | `/opt/sigtb/pile/.env` sur le serveur | Jamais dans git (regle 3) ; lus sans affichage par `envoyer-courriels.sh` |
| Cle anonyme | bundle web (`VITE_SUPABASE_ANON_KEY`) | Publique par conception ; porte d'entree des RPC `anon` d'appareil |
| Jetons d'appareil | hache dans `iot_devices.jeton_hash` | `api_key` obsolete, toujours NULL (commentaire de colonne) |
| Code chauffeur | bcrypt | `20261203090000_positions_gps.sql` en-tete |
| Invitations d'appareil | code 12 caracteres sur alphabet de 32 (60 bits), hache, usage unique, expiration | `20261202090000_appareils.sql` l. 461 a 501, 541 a 551 |

## 6. Continuite

| Mesure | Etat | Preuve |
|---|---|---|
| Sauvegarde locale | Quotidienne 03:45, `pg_dump -Fc` complet, sha256, controle de lisibilite, archive des pieces, 14 jours | `deploy/vps/sauvegarder.sh` |
| Copie hors serveur | **Absente** (cible non fournie) | `sauvegarder.sh` l. 9 et 10 |
| Restauration testee | `tester-restauration.sh` : conteneur jetable sans reseau, meme image, empreintes des droits ; 3 a 4 s mesures les 2026-11-15 et 16 | `SIGTB_DEPLOYMENT_RUNBOOK.md` 6.2 |
| Restauration apres PostGIS et lots 2 a 14 | Non consignee | idem, point ouvert 4 |
| Retour arriere applicatif | release precedente conservee, lien `current` | `SIGTB_QUALITY_GATE.md` 3 |

Objectifs proposes, adaptes aux moyens (un VPS partage, une personne) :

| Objectif | Aujourd'hui | Propose a J1 « utilisable » | Condition |
|---|---|---|---|
| RPO (perte maximale) | 24 h si le VPS survit ; **totale** si le VPS est perdu | 24 h en toutes circonstances | Copie hors serveur quotidienne chiffree (cible a fournir) |
| RPO renforce | - | a parametrer par le proprietaire (valeur non consignee ; « 1 h » proposee dans la premiere version, retiree par la relecture du 2026-11-23) | Archivage WAL ou dump plus frequent (a dimensionner ; HYPOTHESE sur la capacite disque) |
| RTO (remise en service) | Non mesure sur instance vierge complete | a parametrer par le proprietaire apres la premiere mesure (« 4 h » proposee dans la premiere version, retiree par la relecture) | Procedure rejouee sur instance vierge, duree consignee |
| Disponibilite du service | Non mesuree : aucune sonde externe (doc 32, decision 4) | objectif a parametrer par le proprietaire (aucune valeur consignee) | Sonde interne de sante, journal des indisponibilites, puis objectif fixe sur mesure (ajout de la relecture) |

### 6.1 Gouvernance du cycle de vie des utilisateurs (ajout de la relecture du 2026-11-23)

| Evenement | Declencheur | Qui agit | Mecanisme existant | Trace | Ecart et proposition |
|---|---|---|---|---|---|
| Arrivee | embauche ou nouveau poste | administrateur, sur demande ecrite du chef de service | Edge `admin-utilisateurs` (profil inactif, perimetre par `definir_site_compte`, activation `activer_compte_cree`) | `journal_comptes` | demande ecrite non tracee dans SIGTB : PROPOSITION, piece jointe de la demande |
| Changement de fonction | mutation, promotion | administrateur | role et `droits_utilisateur` (`definir_droit_module`) ; perimetre par `definir_site_compte` | `journal_droits_modules`, `journal_comptes` | « toujours demander » pour un utilisateur reel (bloc 1, section 4) |
| Delegation | absence courte, conges | titulaire du droit, ou administrateur | `delegations_droits` (debut, fin, revocation ; hors module `settings`) | ligne de delegation | duree maximale : a parametrer |
| Remplacement (interim) | absence longue | administrateur | delegation datee (pas d'interim distinct) | idem | si l'interim depasse la duree maximale : changement de fonction |
| Suspension | sanction, enquete, absence prolongee | administrateur | `profiles.status <> 'active'` coupe tous les droits | `journal_comptes` | la session GoTrue reste valide jusqu'a expiration du jeton : PROPOSITION, revocation des sessions a la suspension |
| Revocation | depart definitif | administrateur | profil conserve, compte desactive ; bannissement GoTrue disponible (D-084) | `journal_comptes` | procedure de depart non ecrite : liste (desactivation, sessions, delegations recues et donnees, appareils associes, codes chauffeur) a rediger |
| Revue periodique | calendrier | administrateur et DG | aucune | aucune | PROPOSITION : revue des comptes, roles, perimetres globaux (S-9) et delegations a une frequence a parametrer |

## 7. Constats de securite a traiter (documentes, non corriges)

| Id | Gravite proposee | Constat | Preuve | Mesure proposee |
|---|---|---|---|---|
| S-1 | Elevee | **Aucune copie hors serveur** des sauvegardes : une perte du VPS emporte base, pieces et 14 jours de dumps | `sauvegarder.sh` l. 9 | Cible fournie par le proprietaire ; copie chiffree quotidienne |
| S-2 | Elevee | **Revues independantes suspendues** (D-085) sur toutes les fonctions `SECURITY DEFINER`, politiques et migrations depuis D-085, alors que la regle de `CLAUDE.md` les exige pour RLS, argent et migrations | `SIGTB_SECURITY_SPEC.md` 11, point 1 ; memoire projet | Reprise avant la premiere operation financiere reelle (lots documents, appareils, GPS, centre de controle prioritaires) |
| S-3 | Moyenne | MFA non exige sur signature de facture et droits | section 4 | Activer apres inscription TOTP |
| S-4 | Moyenne | Ecritures directes de l'interface sur 27 tables via les politiques generiques `ecriture_module FOR ALL ... has_module_write` (`20261110090000_droits_par_role.sql` l. 100 a 103) : contournement du journal et des controles de transition. `DELETE` est retire a `authenticated` sur 25 tables metier (D-042, `20261115120000_assainissement_suppressions.sql`, test 26) mais `UPDATE` reste ouvert, et un `delete` subsiste sur `habilitations_requises` (referentiel) | doc 26, section 3 | Remplacer par RPC journalisees, puis retirer `INSERT/UPDATE` a `authenticated` |
| S-5 | Moyenne | Pas de limitation de debit ni de journal des refus sur les RPC `anon` d'appareil | `SIGTB_SECURITY_SPEC.md` 11, point 5 | Journal des refus ; limite par source |
| S-6 | Faible | `log_user_activity` : `SECURITY DEFINER` sans `search_path`, nom de table non qualifie, ecriture libre de journal par tout compte | section 3 | Fixer `search_path`, qualifier, ou retirer (seul appelant : `UserModal.tsx`) |
| S-7 | Faible | Pas d'en-tete `Content-Security-Policy` sur le site (HSTS, nosniff, DENY, Referrer-Policy presents) | `deploy/vps/sigtb.caddy` bloc `header` | CSP stricte `default-src 'self'` + tuiles cartographiques autorisees ; procedure Caddy partage D-069 |
| S-8 | Faible | Edge `geofence-monitor` en `service_role` sans controle d'appelant (non exposee publiquement) | `geofence-monitor/index.ts` l. 73 | Retirer |
| S-9 | Faible | Profils historiques avec `site_id` NULL et non affectes = perimetre global implicite dans `site_permis` (les nouveaux comptes ne peuvent plus l'etre par defaut) | `site_permis` l. 330 et 331 ; `admin-utilisateurs` l. 61 a 67 | Lister en production les profils globaux et exiger un motif (`definir_site_compte`) |
| S-10 | A verifier | Fonctions heritees de Bolt encore executables par `authenticated` hors de celles fermees par `20261109120000` et `20261120120000` | 959 fonctions distinctes (doc 01) | Requete `has_function_privilege` en production et revue de la liste |

Aucun de ces constats ne justifie un arret au sens de D-069 (pas de suppression, pas d'operation financiere). S-1 et S-2 sont a lever avant la bascule « premiere saisie reelle ».

## 8. Gouvernance

| Regle | Source | Etat |
|---|---|---|
| Decision consignee avant toute derogation | `CLAUDE.md`, `SIGTB_2.0_DECISIONS.md` (167 lignes de decision, 162 identifiants distincts, derniere D-190 ; erratum de la relecture du 2026-11-23 : « 181 lignes ») | Tenu |
| Revue independante avant fusion RLS / DEFINER / argent / migration | `CLAUDE.md` section 7 | Suspendue (D-085) : contradiction a arbitrer |
| Accord du proprietaire avant deploiement apres premiere saisie reelle | `CLAUDE.md` D-069 | Applicable : donnees d'exemple purgees (D-190) ; a confirmer si une saisie reelle a eu lieu (7 comptes reels, `00_CADRE`) |
| Modification des droits d'un utilisateur reel | « toujours demander » (bloc 1, section 4) | Tenu par `definir_droit_module` (administrateur) |

## 9. Decisions a demander

1. Cible de la copie hors serveur (S-1). Defaut : aucune ; risque de perte totale accepte et consigne.
2. Reprise des revues independantes (S-2) avant la premiere facture reelle. Defaut : reprise sur les lots documents, appareils, GPS et centre de controle.
3. Calendrier d'activation de `mfa_exige` (S-3). Defaut : apres inscription TOTP des comptes admin et director.
4. Objectifs de continuite (section 6) : RPO 24 h, consequence directe de la copie quotidienne ; RTO, RPO renforce et disponibilite a fixer par le proprietaire. Defaut : RPO 24 h ; RTO mesure lors de la restauration sur instance vierge puis consigne comme objectif.
