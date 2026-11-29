# SIGTB : previsions et optimisation (D-244)

Statut : developpe sur `transfo/previsions`, non fusionne, non deploye.
Declencheur leve par le proprietaire le 2026-11-29 (« prevoir tout »).
Migration : `supabase/migrations/20270113090000_previsions_optimisation.sql`.
Tests : `supabase/tests/database/258_previsions.test.sql`,
`src/components/Previsions/previsions.test.ts`.

## 1. Principes

1. **Seuil avant valeur.** Une prevision n'est publiee que si l'historique
   reel atteint le seuil parametre. Sinon : « Donnees insuffisantes (N
   <unite> sur M requis) », et aucune valeur (jamais 0, jamais estimee).
2. **Donnees d'exemple exclues.** Est exemple toute ligne dont un
   identifiant lu (voyage, engin, chauffeur, site, cuve, transaction) commence
   par `dec0de00-` ou dont la reference commence par `DEMO-`
   (`prevision_exemple`). Le mode reel les exclut ; le mode « exemple » les
   lit seules et l'enveloppe porte `etiquette = EXEMPLE`.
3. **Formules simples et expliquees** : moyenne mobile, quantiles (10e et 90e
   centiles), tendance par moindres carres, taux par 1000 km, intervalle saisi.
   Aucun modele opaque.
4. **Le systeme propose, l'humain decide** (regle 4). Les fonctions de
   prevision ne font aucune ecriture metier. La proposition optimisee du
   dispatch n'est appliquee que par un humain via `affecter_voyage` puis
   `decider_affectation`.
5. **CDC 8.** Chaque reponse porte periode, source, heure du calcul, seuil
   requis et observe, fiabilite, limites de la methode.

## 2. Enveloppe commune

```
{ code, libelle, mode, etiquette (REEL | EXEMPLE), periode {debut, fin},
  source, calcule_le, seuil {requis, observe, unite, atteint}, message,
  decision: "humaine", ecriture_metier: false, lignes, limites[] }
```

Fiabilite d'une ligne (`prevision_fiabilite`) : `insuffisante` sous le seuil ;
`elevee` avec au moins deux fois le seuil et un coefficient de variation
inferieur ou egal a `fiabilite_cv_elevee` ; `moyenne` si CV au plus
`fiabilite_cv_moyenne` ; `faible` sinon.

## 3. Previsions

| Prevision | Fonction | Donnees sources | Formule | Seuil par defaut | Limites |
|---|---|---|---|---|---|
| Production 7 jours, par jour et par shift | `prevision_production(site, mode)` | `trips` livres (DELIVERED, ACCEPTED, CLOSED, DISPUTED), `v_tonnage_voyages` (retenu, sinon provisoire, D-192) | Moyenne des jours d'exploitation de la fenetre (28 j) ; intervalle 10e-90e centile ; tendance = pente des moindres carres (indicative) | 14 jours avec livraison, par shift | Pas d'effet jour de semaine ni saison ; un jour sans voyage n'est pas prevu |
| Temps de cycle par trajet et heure | `prevision_temps_cycle(site, mode)` | `cycle_mesures` (D-162, D-231) | Mediane des cycles mesures par (chargement, destination, heure d'arrivee au chargement, heure de Conakry) ; 10e-90e centile ; rotation mediane | 10 rotations par case | Une borne inconnue exclut la rotation |
| Echeances d'entretien | `prevision_maintenance(mode)` | `v_releves_compteur`, `pointages_engins`, `immobilisations` (maintenance_planifiee cloturee), `v_intervalles_entretien` | Consomme = (km ou heures depuis le dernier entretien) / intervalle ; echeance = aujourd'hui + reste / rythme d'usage de la fenetre | Intervalle saisi ; 7 jours de releves pour dater ; alerte a 90 % | Sans intervalle saisi ni entretien de reference : non calcule |
| Engins a risque | `prevision_maintenance(mode)` | `immobilisations` de cause panne, releves | Taux = pannes / km x 1000 sur 180 jours ; a risque si taux > facteur (1,5) x taux de la flotte | 5 000 km par engin | Pannes declarees seulement |
| Consommation par engin | `prevision_carburant(site, mode)` | `mouvements_carburant` valides non annules, `fuel_transactions`, releves, pointages | L/100 km = litres / km x 100 ; L/h = litres / heures ; prevu 7 j = 7 x litres / jours de fenetre | 4 pleins ; 500 km ; 20 h | Plein a cheval sur la fenetre ; registre seul |
| Epuisement des cuves | `prevision_carburant(site, mode)` | `v_stocks_carburant` (solde depuis inventaire), sorties | Date = aujourd'hui + solde / sortie moyenne par jour ; idem pour le seuil d'alerte | 14 jours avec sortie | Livraison a venir non anticipee ; solde inconnu sans inventaire |

## 4. Optimisation du dispatch

`proposer_dispatch_optimise(site, shift, date)` :

1. appelle `recommander_affectations(..., p_journaliser = false)` : memes
   regles, memes contraintes bloquantes (camion actif, non immobilise, hors
   rotation, capacite, contrat si exige, chauffeur actif au permis valide,
   habilite, libre, sites ouverts) ;
2. reunit les candidats (choix et alternatives), un par couple camion et
   chauffeur ;
3. cout d'un camion = (poids_attente x approche normalisee + poids_equilibre x
   charge normalisee) / somme des poids, ou approche normalisee = km
   d'approche / km maximal des candidats (inconnue = 1, comptee comme la plus
   longue) et charge normalisee = voyages deja planifies du camion sur le shift
   / maximum des candidats ;
4. le cout ne dependant pas du voyage, retenir les camions de moindre cout est
   optimal pour la somme des couts ; le besoin le plus prioritaire (ordre de
   la recommandation : objectif, saturation) recoit le camion de moindre cout ;
   egalites : score, immatriculation ; un camion et un chauffeur au plus une
   fois ; l'engin de chargement reste celui de la recommandation ;
5. renvoie pour chaque voyage le couple propose, son cout explique, la
   recommandation standard et une comparaison (km d'approche connus, approches
   inconnues, charge maximale sur le shift).

Journal `propositions_optimisees` : `proposee`, `acceptee` (rattachee a la
decision), `ecartee` (motif de 5 caracteres au moins), `perimee` (recalcul ou
decision prise hors proposition). Contenu immuable, seule la cloture est
admise. `accepter_proposition_optimisee(id, version, derogation)` passe par
`affecter_voyage` (controle de version D-087) puis `decider_affectation`.

## 5. Parametres

`previsions_parametres` (lecture par tout compte connecte ; ecriture par
`definir_parametre_prevision`, administrateur ou parametrage en ecriture,
motif obligatoire, bornes et entier controles, journal append-only
`previsions_parametres_journal`). **Toutes les valeurs par defaut sont des
propositions a valider par le proprietaire** (`a_confirmer = true`).

`intervalles_entretien` (append-only, une version par engin ou par type ;
la derniere fait foi ; un intervalle d'engin prime sur celui du type ;
desactivation par une nouvelle version `actif = false`) : ecriture par
`definir_intervalle_entretien`, avec la source en motif. **Aucun intervalle
n'est fourni par defaut.**

## 6. Ce que le proprietaire doit fournir

1. Valider ou modifier les seuils et poids par defaut (Parametres).
2. Saisir les intervalles d'entretien par type d'engin ou par engin (source :
   constructeur, contrat Neemba).
3. Declarer les entretiens realises comme immobilisations « maintenance
   planifiee » cloturees, et tenir les releves kilometriques et pointages :
   sans eux, aucune echeance n'est calculable.
