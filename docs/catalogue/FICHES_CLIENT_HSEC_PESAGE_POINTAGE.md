# Fiches du client : HSEC 1 a 5, Pesage pont-bascule, Pointage chargement

Lot R0 du recentrage, 2026-12-06. Decisions : D-266 (HSEC), D-267 (Pesage et
Pointage), D-268 (retour base vie), D-264 (aucun chauffeur ne saisit).
Champs repris de `docs/recentrage/07_FICHES_TERRAIN.md`.

**Statut des gabarits : a confirmer.** Les PDF du client
(`docs/fiches-client/`) n'ont pas ete fournis au 2026-12-06. Ils font foi des
leur depot ; tout ecart entre un PDF et ce catalogue sera signale et suivi par
le PDF.

## Regles communes

- Saisie directe par un agent sur tablette ou telephone ; jamais imprimer
  puis ressaisir. Le chauffeur est le sujet de la fiche, jamais son auteur
  (D-264).
- Equipement identifie par QR (fonction `contexte_scan`, principe P2,
  absente au 2026-12-06, a creer en R3), recherche manuelle de
  secours confirmee.
- Auteur, appareil, heure reelle et heure de saisie enregistres ; photo
  possible ; hors ligne avec synchronisation idempotente (D-103).
- Moteur de fiches existant (D-170) : `creer_fiche_metier`,
  `saisir_ligne_fiche`, circuit de validation (D-180). Aucune nouvelle
  abstraction generale (principe P5).

## Table de rattachement

| Fiche client | Fiche ou objet existant (D-144, D-145) | Ecart a combler | Lot | Statut du gabarit |
|---|---|---|---|---|
| HSEC 1 Prise de poste du conducteur | Aucun (nouveau gabarit HSE) | Gabarit, decision apte ou inapte par shift, lecture limitee du Dispatch, refus dans `decider_affectation` | R2 | A confirmer |
| HSEC 2 Inspection pre-operationnelle | FAV controle avant utilisation (Flotte, T) | Familles d'engin (benne, chargeuse et pelle, citerne), resultat a trois valeurs, defaut critique bloquant, remise en service habilitee | R2 | A confirmer |
| HSEC 3 Declaration d'evenement | FEV constat d'evenement et FACC rapport d'accident (HSE) | Categories parametrables, circuit alerte, rapport sous 24 h, cinq pourquoi, actions, efficacite, cloture | R8 | A confirmer |
| HSEC 4 Journal HSE de fin de quart | Aucun (FCS cloture et passation de poste en est distincte) | Gabarit prerempli depuis le shift ; equipements attendus calcules depuis le perimetre du shift | R8 | A confirmer |
| HSEC 5 Formation, exercice, audit | Aucun | Gabarit, participants, preuves, actions issues | R8 | A confirmer |
| Pesage pont-bascule | FCBG releve de pesee de l'agent KOGON (D-145) et numero de ticket sur la FR | Tare figee affichee non modifiable (D-155) ; net SIGTB de controle et ecart ; ticket en double refuse ; tare absente = message clair, jamais « NaN » (D-267) ; OCR propose (D-243) | R3 | A confirmer |
| Pointage chargement | Sections de chargement de la FR (D-144 : les etapes du voyage sont des sections de la FR) ; FP pointage des engins pour les heures de la chargeuse | Arrivee en zone, debut de chargement si active pour le site, depart charge ; chargeuse ; immobilisation ou panne constatee | R3 | A confirmer |

## HSEC 1 - Prise de poste du conducteur (agent HSE)

- Identification : date, shift, agent HSE (et remplacant), chauffeur
  selectionne, matricule, camion prevu.
- EPI : casque, chaussures de securite, tenue haute visibilite,
  talkie-walkie.
- Alcoolemie obligatoire a chaque shift ; non realisee = inapte.
- Depistage de stupefiants, statuts propres : realise negatif, realise
  positif, non realise, non requis ; jamais fusionne avec l'alcoolemie.
- Fatigue, vigilance, somnolence, medicaments affectant la vigilance.
- Decision apte ou inapte, motif, remplacant eventuel.
- Confidentialite : detail visible du seul HSE ; le Dispatch lit apte ou
  inapte.
- Effet : chauffeur inapte refuse par `decider_affectation` pour le shift.

## HSEC 2 - Inspection pre-operationnelle

- Familles distinctes : benne, chargeuse et pelle, citerne (extensible).
- Compteur kilometrique ou horaire, points de controle de la famille,
  photos des anomalies, actions correctives.
- Resultat : apte, apte avec reserves, immobilise.
- Defaut critique : engin bloque ; remise en service validee par une
  personne habilitee, avec motif et preuve si requise.

## HSEC 3 - Declaration d'evenement

- Categories parametrables : accident, quasi-accident, collision,
  deversement, incendie, dommage materiel, blessure, faune, plainte
  communautaire, infraction ou vitesse constatee, anomalie de circulation.
- Champs : date et heure, zone, position connue, engin, personnes, temoins,
  gravite, description, actions immediates, photos et pieces, information de
  CBG si requise.
- Circuit : alerte immediate, rapport detaille sous 24 h, analyse des
  causes, actions correctives avec responsable et echeance, verification
  d'efficacite, cloture.

## HSEC 4 - Journal HSE de fin de quart

- Prerempli depuis le shift : meteo, etat des pistes, personnel, briefing,
  analyses de risques (JSA, HIRA), inspections, evenements, arrosage,
  dechets, arrets d'exploitation.
- Nombre d'equipements attendus calcule, jamais code en dur.
- Distinct du retour base vie (D-268).

## HSEC 5 - Formation, exercice, audit

- Type, date, animateur, participants, theme, duree, resultat, preuves,
  actions issues.

## Pesage pont-bascule (releve du ticket CBG)

- Pointeur, shift, camion par QR, rotation proposee par `contexte_scan` (R3).
- Tare de reference affichee, non modifiable (D-155).
- Numero du ticket CBG, poids brut, net du ticket, photo du ticket ; OCR
  propose si disponible (D-243), confirme par l'agent.
- Net SIGTB calcule (brut CBG moins tare figee) et ecart, en controle
  seulement : le ticket CBG reste la source (D-037).
- Ticket en double refuse. Tare absente : message clair, jamais « NaN »
  (D-267).

## Pointage chargement

- Pointeur, shift, camion par QR, chargeuse.
- Arrivee en zone, depart charge ; « debut de chargement » si active pour le
  site.
- Immobilisation ou panne constatee, observation, horodatage.

## Fiches voisines du recentrage (hors R0)

Sortie de la base vie, retour base vie (D-268), reception de carburant CBG,
chargement, distribution et retour de la citerne (D-270) : champs dans
`docs/recentrage/07_FICHES_TERRAIN.md`, traites en R3 et R4.
