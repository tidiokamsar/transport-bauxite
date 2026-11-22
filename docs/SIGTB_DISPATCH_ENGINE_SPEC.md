# SIGTB : spécification du moteur de dispatch (D-163, lots 13 et 14)

Date : 2026-11-22 (`date -u`). Branche `lot-13-14/dispatch-recommande`,
migration `supabase/migrations/20261205110000_dispatch_recommande.sql`, test
pgTAP `supabase/tests/database/86_dispatch_recommandation.test.sql`. Cahier
directeur : sections 4.5, 5.9, 9 et lots 13-14 ; architecture A10. Étend
D-024, D-066, D-087 et D-142 sans redéfinir leurs fonctions.

## 1. Niveaux du CDC 9.4

| Niveau | Contenu | État |
|---|---|---|
| 1. Dispatch assisté | Vue unique des ressources, affectation manuelle, groupée, réaffectation motivée, contrôles serveur, historique | Existant D-087 (`affecter_voyage`, `affecter_en_groupe`, `decider_affectation`, gardes) complété par `ressources_dispatch` |
| 2. Recommandations expliquées | Calcul au serveur, critères pondérés configurables, contraintes bloquantes, alternatives, journal comparé aux décisions | Ce lot : `recommander_affectations` |
| 3. Réaffectation dynamique proposée | Non commencé (section 7) | Déclencheur D-150 |
| 4. Automatisation contrôlée | Non commencé (section 7) | Déclencheur D-150 |

Règle 4 du `CLAUDE.md` : aucune fonction de ce lot n'écrit sur `trips`. Seule
`affecter_voyage` (inchangée) décide, avec tous ses contrôles.

## 2. Vue des ressources : `ressources_dispatch(p_date, p_site, p_shift)`

SECURITY DEFINER, droit `trips` en lecture (ou administrateur), `site_permis`
du site ; chaque ressource filtrée par `vehicule_permis` ou `site_permis`.
Renvoie un objet JSON avec l'heure du calcul et la source de chaque section.

| Section | Contenu | Source |
|---|---|---|
| `camions` | Un état par camion : immobilisé, indisponible, en rotation, affecté, disponible ; voyages du shift ; tare validée ; dernière position qualifiée et fraîcheur (récente, ancienne, hors ligne) | `vehicles`, `immobilisations`, `trips`, `tare_references`, `positions_gps` (lot 5 ; seulement si `positions_lisibles()`, D-151) |
| `chauffeurs` | Indisponible (statut, permis), non habilité (liste manquante), en rotation, affecté, disponible | `drivers`, `habilitations_manquantes`, `trips` |
| `engins` | Chargeuses et pelles, état, file actuelle | `vehicles`, `immobilisations`, voyages en `AT_LOADING` ou `LOADING` |
| `points_chargement` | Ouvrages `point_chargement` du site | `infrastructures_site` (lot 7) |
| `destinations` | Distance de référence, fermeture, voyages en route, voyages du shift | `sites`, `distances_reference`, `fermetures_site`, `trips` |
| `routes_fermees` | Routes et tronçons suspendus ou hors validité | `infrastructures_site` (lot 7) |
| `objectif` | Dernière version, livré, en cours, prévu, reste | `v_realisation_objectifs` |
| `dossiers_ouverts` | 20 dossiers ouverts les plus prioritaires, lisibles par l'utilisateur | `v_file_controle` (lot 9) |

Files d'attente : comptage des états du cycle. Les indicateurs d'attente et
de file du lot cycles et jumeau numérique (migration `20261205100000`) ne
sont pas dupliqués ; raccordement en section 6.

## 3. Recommandation : `recommander_affectations(p_site, p_shift, p_date, p_journaliser)`

SECURITY DEFINER, mêmes droits et périmètre que la vue des ressources.
Déterministe : mêmes données et mêmes paramètres, même résultat (tri final par
score, immatriculation, identifiant). Aucune donnée inventée : un critère sans
donnée est « non évalué » et sort du calcul du score, jamais remplacé par une
valeur supposée.

### 3.1 Besoins

Voyages du shift au départ du site, en `DRAFT` ou `PLANNED`, non suspendus
(préparés par le plan de shift D-087). Le point de chargement est le site de
départ, la destination celle du voyage. Ordre des besoins : score de priorité
(objectif, saturation), puis `shift_sequence`, référence.

| Critère de besoin | Note | Inconnu si |
|---|---|---|
| `objectif` | 1 si l'objectif du shift n'est pas atteint (voyages visés, sinon tonnes), 0 sinon | aucun objectif |
| `saturation` | 1 - voyages en route vers la destination / maximum des destinations du shift | destination non renseignée |

### 3.2 Contraintes bloquantes (vérifiées avant tout score)

| Contrainte | Effet |
|---|---|
| Point de chargement ou destination fermé (`site_ferme_le`) | Voyage sans recommandation, raison donnée |
| Camion non actif, immobilisation ouverte, engagé sur un voyage (J-1 à J+1), capacité non renseignée | Camion écarté, raison donnée (`camions_ecartes`) |
| Contrat actif couvrant la date absent (réglage `contrat_exige` = 1) | Camion écarté ; le plus gros camion peut ainsi ne pas être recommandé |
| Chauffeur non actif, permis expiré, habilitation manquante, engagé avec un autre camion, déjà sur un autre camion du shift | Chauffeur non proposé |
| Un camion et un chauffeur par recommandation dans un même calcul | Les besoins suivants prennent les couples restants |

Ces contraintes sont de nouveau vérifiées à la décision par
`decider_affectation` et les gardes D-087 et D-142 : la recommandation ne
remplace aucun contrôle.

### 3.3 Critères pondérés du couple camion et chauffeur

Score sur 100 = somme(poids x note) / somme des poids des critères évalués.
Sens affiché : favorable si note >= 0,67, défavorable si note < 0,34, neutre
entre les deux, non évalué sans donnée.

| Code | Note | Source |
|---|---|---|
| `disponibilite` | 1 / (1 + voyages du camion sur le shift) | `trips` |
| `approche` | 1 - distance / distance maximale des candidats | Position GPS qualifiée de moins de `gps_fraicheur_hors_ligne_secondes` (distance à vol d'oiseau, marquée `estimee_gps`), sinon distance de référence depuis la destination du dernier voyage livré (marquée `distance_reference`, sens inverse signalé), sinon `inconnue` |
| `capacite` | capacité / capacité maximale des candidats | `vehicles.capacity_tonnes` |
| `tare` | 1 si une tare validée s'applique, sinon 0 (dérogation motivée requise à l'acceptation, D-095) | `tare_applicable` |
| `continuite` | 1 chauffeur déjà au volant sur le shift, 0,75 chauffeur habituel (fenêtre `historique_jours`), 0 sinon | `trips` |
| `conformite` | documents valides / 4 | `vehicle_documents` |

Le camion le plus proche n'est pas automatiquement retenu : l'approche n'est
qu'un critère parmi six. Le choix du chauffeur suit l'ordre au volant,
habituel, puis premier chauffeur libre par nom. Engin de chargement : celui du
voyage s'il est disponible, sinon la file la plus courte (file simulée : chaque
recommandation compte dans les suivantes).

### 3.4 Poids et réglages par défaut (proposés, « à confirmer »)

Table `dispatch_reco_parametres`, écrite par
`definir_parametre_recommandation(code, valeur, motif)` (administrateur ou
écriture `settings`, motif de 5 caractères, journal append-only
`dispatch_reco_parametres_journal`). Une valeur confirmée perd la marque « à
confirmer » ; le rejeu de la migration n'écrase jamais une valeur saisie.

| Code | Groupe | Défaut |
|---|---|---|
| `poids_disponibilite` | couple | 25 |
| `poids_approche` | couple | 20 |
| `poids_capacite` | couple | 15 |
| `poids_tare` | couple | 10 |
| `poids_continuite` | couple | 15 |
| `poids_conformite` | couple | 15 |
| `poids_objectif` | besoin | 60 |
| `poids_saturation` | besoin | 40 |
| `contrat_exige` | réglage | 1 (bloquant) |
| `alternatives` | réglage | 3 |
| `historique_jours` | réglage | 14 |

### 3.5 Sortie

Objet JSON : `niveau` 2, `decision` « humaine », `calcule_le`, `parametres`,
`poids_a_confirmer`, `journalise`, et :

- `recommandations[]` : voyage, rang du besoin, priorité et critères du
  besoin, point de chargement, destination, camion, chauffeur, engin, file de
  l'engin, score, critères détaillés, temps estimé et sa source, approche et
  sa source, contraintes vérifiées, favorables, défavorables, non évalués,
  alternatives classées (score et écart), `derogation_tare_requise`,
  `recommandation_id`, `instantane` (à transmettre tel quel à
  `affecter_voyage`) ;
- `sans_recommandation[]` : voyage et raison ;
- `camions_ecartes[]` : camion et contrainte bloquante.

Temps estimé : temps de cycle mesuré (`durees_voyages`, fenêtre
`historique_jours`, même site et shift), sinon « inconnu ». Aucun temps
d'approche n'est calculé : aucune vitesse de référence n'est saisie.

## 4. Décision humaine et journal

- **Accepter** : `affecter_voyage(voyage, 'acceptee', camion, chauffeur, engin,
  instantane, NULL, version, derogation)` ; `affecter_voyage` refuse
  « acceptée » si le choix diffère des identifiants de l'instantané.
- **Décider autrement** : décision « modifiée » (motif obligatoire, existant).
- **Écarter** : `ecarter_recommandation(id, motif)` (5 caractères au moins).

Journal `recommandations_dispatch` (lecture sous RLS : `trips` et
`site_permis`, aucune écriture directe, aucune suppression, contenu immuable,
seule la clôture d'une recommandation proposée est admise) :

| Statut | Quand |
|---|---|
| `proposee` | Calcul par un compte qui peut décider ; une seule ouverte par voyage ; un recalcul identique réutilise la même ligne |
| `acceptee` | Décision du dispatch sur les mêmes camion, chauffeur et engin |
| `divergente` | Décision humaine différente : écart (recommandé, décidé) et motif de la décision |
| `ecartee` | `ecarter_recommandation` motivé, ou refus de l'affectation |
| `perimee` | Recalcul donnant une autre recommandation |

Le suivi est fait par le déclencheur `dispatch_reco_suivre_decision` sur
`decisions_dispatch` : `decider_affectation` et `affecter_voyage` ne sont pas
modifiées. Une recommandation référencée déjà close refuse la décision
(40001, recalculer).

`bilan_recommandations(debut, fin, site)` : nombre par statut, part des
décisions closes, score moyen, motifs. C'est la mesure du critère de sortie
du lot 14 (recommandations comparables aux décisions humaines).

## 5. Écran

Dispatch, deux onglets ajoutés sans toucher aux autres (affectations, fiches
FR et leurs quatre gestes, voyages, supervision, shift, journal) :

- **Recommandations** (`src/components/Dispatch/PanneauRecommandations.tsx`) :
  liste, explication détaillée (critères, contraintes, alternatives), accepter
  (motif de dérogation si tare absente), écarter avec motif, voyages sans
  recommandation, camions écartés, bandeau « poids à confirmer ».
- **Ressources** (`src/components/Dispatch/RessourcesDispatch.tsx`) : vue de
  la section 2, sources affichées.

L'ancienne recommandation calculée dans le navigateur (onglet Affectations,
D-024 et D-087) reste en place ; son retrait au profit du serveur est un lot
ultérieur, après comparaison des deux.

## 6. Raccordements prévus

- **Temps de cycle, attente, files** (lot cycles et jumeau numérique,
  migration `20261205100000`) : remplacer dans `recommander_affectations` la
  moyenne `durees_voyages` par la valeur mesurée du lot (même source pour le
  jumeau et le dispatch), et dans `ressources_dispatch` le comptage des états
  par l'indicateur d'attente ; ajouter un critère `attente_chargement`
  pondéré (poids à proposer « à confirmer »).
- **Temps d'approche** : quand une vitesse de référence par tronçon sera
  saisie (référentiel lot 7), convertir la distance en temps ; d'ici là la
  distance seule est notée.
- **Routes fermées** : aucun lien voyage-route n'existe ; les routes fermées
  sont affichées, pas utilisées comme contrainte. Lien à créer avec les
  itinéraires.

## 7. Niveaux 3 et 4 (non commencés)

Déclencheur (D-150, `CLAUDE.md` section 9) : durée de données réelles
validées fixée par le propriétaire et son accord explicite.

- **Niveau 3, réaffectation dynamique proposée** : à la livraison d'un voyage
  (ou à un événement : immobilisation, file saturée), proposer un nouveau
  besoin au camion libéré (extension de `enchainer_voyage`) ; les camions en
  rotation, aujourd'hui écartés, deviendraient candidats avec leur heure de
  libération estimée. Toujours décidé par le dispatcher.
- **Niveau 4, automatisation contrôlée** : application automatique d'une
  recommandation dans un périmètre autorisé (site, shift, score minimal,
  aucune contrainte en dérogation), décision journalisée comme celle d'un
  humain avec un auteur technique, reprise humaine toujours possible,
  interrupteur par site. Exige une règle d'autorisation consignée (règle 4).

## 8. Limites connues

- Les critères de besoin (objectif, saturation) sont communs à tous les
  candidats d'un voyage : ils ordonnent les besoins, ils ne départagent pas
  les camions.
- Le score d'approche est relatif aux candidats du calcul.
- Un lecteur sans droit d'écriture voit le calcul sans le journaliser.
