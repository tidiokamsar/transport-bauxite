# SIGTB : cycles opérationnels et files d'attente (lot 12, D-162)

Statut : développé et testé au rejeu (pgTAP `85_cycles_jumeau`), non fusionné, non déployé. Aucune donnée réelle tant qu'aucun terminal n'est en service : les indicateurs sont « testés », jamais « validés » (critère de sortie du lot 12 : indicateurs calculés sur données vérifiables d'au moins un shift réel).

Références : CDC directeur 4.1, 4.6, 5.8, 10 ; `docs/SIGTB_GEOSPATIAL_SPEC.md` (sections 13 et 14) ; `docs/SIGTB_DIGITAL_TWIN_SPEC.md` ; D-033, D-151, D-155, D-158, D-159, D-162. Migration `supabase/migrations/20261205100000_jumeau_cycles.sql`.

## 1. Principes

1. **Pas de stockage** : les phases sont recalculées à chaque lecture à partir des sources, de façon déterministe ; rien n'est écrit, aucune transition de voyage n'est provoquée (CDC 10, CDC 11.5).
2. **Une borne sans source est NULL** : la phase est « inconnue », jamais estimée ni interpolée.
3. **Natures distinguées** pour chaque borne et chaque phase.
4. **Chaque indicateur** porte définition, formule, source, unité, période, fiabilité et heure de calcul (CDC 4.1, règle 5 de CLAUDE.md).

## 2. Natures

| Nature | Origine |
|---|---|
| `declaree` | `trip_events.origine = 'declare'`, ou arrivée déclarée par la tablette (`evenements_operationnels.type = 'arrivee_declaree'`, ni rejetée ni doublon) |
| `validee` | `trip_events.origine = 'valide'` |
| `detectee` | `trip_events.origine = 'detecte'` |
| `observee_gps` | entrée de zone calculée côté serveur sur positions qualifiées (`evenements_geographiques`, D-158) |
| `ticket_cbg` | `tickets_pesee_cbg.mesure_le` |
| `calculee` | phase dont les deux bornes ont des natures différentes |
| `inconnue` | une borne au moins sans source |
| `masquee` | borne GPS non communiquée à un compte qui ne lit pas les positions (D-151) |

## 3. Bornes et phases

| Borne | Source, par ordre de priorité |
|---|---|
| Affectation | état `ASSIGNED` |
| Départ | état `AT_LOADING` (passage affecté vers au chargement, D-142) |
| Arrivée au chargement | entrée observée dans une zone d'attente ou un point de chargement du site de départ, entre le départ et le début du chargement ; sinon arrivée déclarée |
| Début, fin du chargement | états `LOADING`, `LOADED` |
| Arrivée à destination | état `AT_DESTINATION` ; sinon entrée observée dans une zone de réception, de pesée ou d'attente du site d'arrivée ; sinon arrivée déclarée |
| Début du déchargement | état `UNLOADING` |
| Pesée | ticket CBG ; sinon état `WEIGHED_IN` |
| Fin du déchargement | premier état qui quitte `UNLOADING` |
| Retour au chargement | entrée observée (sinon arrivée déclarée du même camion) au chargement du site de départ après la fin du déchargement, avant le chargement de la rotation suivante du même camion |

Point de chargement : dernier point de chargement du site de départ dans lequel une entrée est observée entre le départ et la fin du chargement ; sinon « inconnu ». Fenêtre de recherche d'un indice quand l'état suivant manque : réglage `gps_cycle_fenetre_heures` (12 par défaut), borne de recherche et non durée.

Phases : affectation (affectation → départ), départ (instant), approche du chargement, attente au chargement, chargement, transport chargé, attente à destination, pesée (instant), déchargement, retour. Agrégats : rotation hors retour (départ → fin du déchargement, états seulement) et temps de cycle (départ → retour au chargement).

Kilomètres à vide : somme des distances orthodromiques entre positions qualifiées successives du camion de la fin du déchargement au retour ; un écart de plus de `gps_trajet_coupure_minutes` n'est pas franchi (`km_vide_complet = false`). Nature `estimee_gps_non_facturable` (D-033) : jamais une distance de facturation.

## 4. API (lecture seule)

| Fonction | Rôle | Droits |
|---|---|---|
| `cycles_rotations(debut, fin, site)` | une ligne par rotation engagée (date prévue dans la période) : bornes (`jsonb`, heure et nature), durées en secondes et nature de chaque phase, km à vide, phases connues | `trips` ou administrateur ; `site_permis` départ ou arrivée ; `vehicule_permis` |
| `cycle_phases(trip)` | dix lignes, une par phase, statut `mesuree`, `instant`, `inconnue`, `incoherente` ou `masquee` | idem |
| `indicateurs_cycles(debut, fin, dimension, site)` | par dimension (`global`, `camion`, `chauffeur`, `shift`, `site`, `point_chargement`, `destination`) et par indicateur : moyenne, médiane, min, max, rotations, couvertes, fiabilité (%), répartition GPS, déclarées, calculées, définition, formule, source, unité, période, heure | idem |
| `catalogue_indicateurs_cycles()` | onze indicateurs : définition, formule, source, unité | comptes |
| `files_attente(instant, site)` | par zone d'attente, de chargement, de réception ou de pesée : camions présents (dernière transition observée = entrée), dont sans position qualifiée récente, attente max et moyenne, capacité saisie ou inconnue, occupation seulement si la capacité est exprimée en camions, fiabilité = camions actifs du site suivis par GPS ; liste des camions pour les lecteurs des positions | `trips` ou lecteur des positions ; `site_permis` de la zone |

Fonctions internes (non exécutables par les comptes) : `cycle_bornes`, `cycle_mesures`, `cycle_exiger_lecture`.

## 5. D-151

Pour un compte qui ne lit pas les positions : bornes observées par GPS, durées qui en dépendent, point de chargement et liste des camions en file sont masqués dans le détail. Les **agrégats** (moyennes, comptes de file) restent calculés sur toutes les mesures, conformément à D-151 (« les agrégats de cycles et de distances sont conservés »). Limite connue : un agrégat sur une seule rotation révèle la durée de cette rotation.

## 6. Écrans

- **Cycles et files d'attente** (Exploitation, droit `trips`) : filtres période, dimension, site courant ; tableau des indicateurs (fiabilité sous chaque valeur, définition au survol), comparaison en barres SVG, définitions, tableau des rotations avec la nature de chaque phase ; export CSV des indicateurs et des rotations.
- **Tableau de bord** (Command Center) : panneau « Cycles et flotte (aujourd'hui) » : camions en mouvement (masqué hors D-151), immobilisés, disponibles, temps de cycle, attentes au chargement et à destination, transport, chacun avec sa fiabilité.
- **Jumeau numérique** : files d'attente actuelles (voir `docs/SIGTB_DIGITAL_TWIN_SPEC.md`).

## 7. Écarts et limites

- Aucun champ « point de chargement » ni « chargeuse servie » n'est saisi dans le voyage : le point de chargement vient seulement du GPS (sinon inconnu).
- Les arrivées déclarées n'indiquent pas le lieu ; elles sont rattachées par fenêtre de temps entre deux états du voyage.
- La période porte sur la date prévue du voyage, pas sur l'heure du départ.
- Calcul à la lecture : sur une longue période, le temps de réponse croît avec le nombre de rotations (période limitée à 366 jours). Une matérialisation sera envisagée sur données réelles.
- `durees_cycle_observees` (planification, D-064) reste la source des médianes du planificateur ; elle n'est pas modifiée.
- Toute prévision de cycle ou détection d'anomalie reste soumise au déclencheur de CLAUDE.md section 9.
