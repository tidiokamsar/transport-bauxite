# Plans de site sur la carte du Dispatch et la carte commune (branche `transfo/plans-dispatch`)

Redige le 2026-11-23 (`date -u`), depuis `origin/main` = `0b93a5c`. Fusion et deploiement : non faits.
Fichiers partages (EXECUTION_STATE, EXECUTION_LOG, `docs/SIGTB_2.0_DECISIONS.md`, CLAUDE.md) non modifies : la decision proposee D-209 (section 5) est a y reporter a la fusion. Suite du lot plans de site (D-206 proposee, `PLANS_SITE.md`, section 7, premier reste).

## 1. Perimetre et etat

| Point du mandat | Etat | Preuve |
|---|---|---|
| Plans valides et non retires seulement, lus par la RLS existante, filtres sur le site courant | TESTE | `src/components/Carte/plansCarte.ts` (`selectionnerPlans`), `usePlansCarte.ts` (lecture `v_plans_site`, security_invoker), vitest `plansCarte.test.ts`, e2e `e2e/plans-dispatch.spec.ts` |
| Interrupteur et curseur d'opacite par plan, choix memorises par utilisateur (localStorage, try/catch) | TESTE | `ControlePlans.tsx`, vitest (memorisation, bornes, stockage indisponible, autre utilisateur), e2e (rechargement) |
| Legende : source, date du plan, date de calage, erreur de calage max, avertissement « image recalee » | TESTE | e2e (contenu de la legende) |
| Zones et pistes en vigueur en couche optionnelle | TESTE | `selectionnerZones`, e2e (une zone dessinee apres activation) |
| Aucun plan : rien d'affiche, aucune erreur | TESTE | e2e « aucun plan valide » |
| Erreur de lecture : message explicite, carte et supervision utilisables | TESTE | e2e « erreur de lecture des plans » |
| Couche affine commune (reprise de PlansSiteView) | FAIT | `CalquePlanAffine` et `CouchePlanSite` etaient deja dans `src/components/Carte/CouchePlan.tsx` ; le choix des plans en est sorti vers `ControlePlans.tsx` |
| Carte du Dispatch (Supervision) et carte commune (Suivi GPS et autres) | TESTE (Dispatch, e2e) ; carte commune : typecheck et e2e existants verts | `SupervisionDispatch.tsx`, `CarteFlotte.tsx`, `CarteCommune.tsx`, `GPSTrackingView.tsx` |

Aucun etat « Deploye », « Utilisable » ni « Valide ». Aucun plan ni aucune image reelle n'est charge par ce lot ; l'e2e utilise un PNG gris uni genere dans le test.

## 2. Changements

- **Aucune migration, aucun test pgTAP.** Les vues existantes suffisent : `v_plans_site` (security_invoker, politique `plan_site_lisible` : plan valide lisible avec `trips` ou `gps_tracking` dans le perimetre du site) et `v_zones_site` (colonne `en_vigueur`). La plage 20261218100000 a 20261218199999 et les numeros pgTAP 175 a 179 restent libres.
- `src/components/Carte/plansCarte.ts` (pur) : `selectionnerPlans` (statut `valide`, `retire_le` vide, image, dimensions et transformation complete, site courant, tri par nom), `selectionnerZones` (`en_service`, en vigueur, forme dessinee, site), preferences par utilisateur (`sigtb.carte.plans.<id utilisateur>` : visibilite et opacite par plan, couche zones), lecture tolerante (contenu mal forme ignore, opacite bornee a 0,1-1), lecture et ecriture protegees.
- `src/components/Carte/usePlansCarte.ts` : lecture des plans (filtres serveur `statut = valide`, `retire_le is null`, site) et, sur demande, des zones ; message d'erreur explicite par source.
- `src/components/Carte/ControlePlans.tsx` (remplace l'ancien `ControlePlans` de `CouchePlan.tsx`) : cadre repliable « Plans de site (n) » en haut a droite de la carte, un interrupteur par plan, un curseur d'opacite par plan affiche, interrupteur des zones et pistes validees, legende des plans affiches (source, date du plan, date de calage, erreur de calage max ou « non mesuree ») et avertissement « Image recalee : position indicative, ne remplace ni un releve ni le GPS ». Image lue dans le bucket prive par plan affiche ; erreur d'image affichee sous le plan concerne. **Aucun plan n'est affiche par defaut** (regle D-206 conservee) : l'utilisateur l'active une fois, le choix est ensuite memorise.
- `CarteCommune` : plans du site de travail choisi (`useSite`) par defaut, ou du site passe en `sitePlans` ; `zonesValidees` propose la couche des zones (active sur Suivi GPS ; les ecrans qui dessinent deja les zones, comme Georeperage, Sites ou Jumeau, ne la proposent pas).
- `CarteFlotte` : prop optionnelle `plans` (site et donnees deja lues) ; le tableau de bord ne la passe pas (inchange).
- `SupervisionDispatch` : lit les plans du site de chargement choisi dans le Dispatch ; la carte s'affiche desormais aussi sans position recente des qu'un plan valide existe (sans marqueur ; le texte dit « aucun camion place sur la carte »). Les fenetres de decision du Dispatch ne sont pas touchees.

## 3. Controles (2026-11-23)

| Controle | Resultat |
|---|---|
| `npm run typecheck` | 0 erreur |
| `bash scripts/ci-qualite.sh` | 0 erreur lint, 14 avertissements (baseline 14, inchangee) ; ordre des migrations conforme ; 0 ecriture directe |
| `npx vitest run` | 86 fichiers, 555 tests verts (2 todo), dont 10 nouveaux (`plansCarte.test.ts`) |
| e2e `E2E_PORT=5411 E2E_OUT_DIR=dist-e2e-plansd npx playwright test` | `plans-dispatch` (3, nouveau), `plans-site`, `dispatch`, `dispatch-control-center`, `flotte`, `infrastructures` : 14/14 ; `routes`, `tableau-de-bord`, `pages-standard`, `centre-pilotage` : 13/13 |
| Rejeu des migrations et pgTAP | sans objet (aucune migration) |

## 4. Restes

- Rendu visuel sur un vrai plan et sur tablette non verifie (aucun plan reel en base ; l'e2e verifie la pose de l'image, son opacite et la legende, pas la justesse geographique, deja couverte par les tests de `matriceCss`).
- Le tableau de bord (`DashboardView`) n'affiche pas les plans : hors du mandat (carte de synthese).
- La vue `v_plans_site` n'expose pas l'annulation eventuelle de la piece jointe d'un plan valide : si l'image devient illisible, l'ecran affiche l'erreur de lecture sous le plan, sans masquer le plan de la liste. Une vue dediee (plage D-209) ne serait utile que si ce cas se presente.
- Revue independante avant fusion : pas de RLS, de SECURITY DEFINER, d'argent ni de migration dans ce lot ; non exigee par la section 7 du bloc 1.

## 5. Decision proposee D-209

**D-209 (proposee) : plans de site valides en surimpression des cartes d'exploitation.** Les cartes du Dispatch (Supervision) et la carte commune (Suivi GPS et ecrans qui l'utilisent) proposent les plans de site a l'etat `valide` et non retires du site courant (site de chargement du Dispatch, sinon site de travail ; aucun site choisi : tous les plans lisibles), lus par `v_plans_site` sous la RLS de l'appelant, sans lecture contournee ni nouvelle migration. Chaque plan a un interrupteur et une opacite ; aucun plan n'est affiche par defaut (D-206) ; les choix sont memorises par utilisateur dans le navigateur seulement. Une legende donne la source, la date du plan, la date de calage et l'erreur de calage maximale, et rappelle que l'image recalee est indicative. Les zones et pistes en service et en vigueur sont une couche optionnelle. Sans plan, rien n'est affiche ; une erreur de lecture est annoncee sans bloquer la carte. La carte de supervision du Dispatch s'affiche aussi sans position recente des qu'un plan valide existe, sans aucun marqueur invente.
