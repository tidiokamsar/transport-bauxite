# 07 — Fiches terrain

Champs et règles relevés dans la description des fiches client faite au cours de
l'analyse. **Les PDF de `docs/fiches-client/` font foi** : en cas d'écart, suivre le PDF
et signaler l'écart. Sans PDF, le gabarit est marqué « à confirmer ».

Règles communes : saisie directe sur tablette (jamais imprimer puis ressaisir) ; QR pour
identifier l'équipement, recherche manuelle de secours confirmée ; auteur, appareil,
heure réelle et heure de saisie enregistrés ; photo possible ; hors connexion avec
synchronisation idempotente ; rien ne compte avant validation par une autre personne
quand le circuit l'exige (D-180).

## HSEC 1 — Prise de poste du conducteur (agent HSE)

- Identification : date, shift, agent HSE (et son remplaçant), chauffeur (sélectionné,
  jamais saisi par lui), matricule, camion prévu.
- EPI : casque, chaussures de sécurité, tenue haute visibilité, talkie-walkie.
- Alcoolémie : obligatoire à chaque shift ; résultat ; **non réalisée = inapte**.
- Dépistage de stupéfiants : statuts propres (réalisé négatif, réalisé positif, non
  réalisé, non requis), jamais fusionnés avec l'alcoolémie.
- Fatigue, vigilance, somnolence, médicaments affectant la vigilance.
- Décision : apte, inapte ; motif ; chauffeur remplaçant éventuel.
- Confidentialité : le détail n'est visible que du HSE ; le Dispatch voit apte ou inapte.
- Effet : un chauffeur inapte est refusé par `decider_affectation` pour le shift.

## HSEC 2 — Inspection pré-opérationnelle (par famille d'engin)

- Familles distinctes : benne, chargeuse et pelle, citerne (liste extensible).
- Compteur kilométrique ou horaire, points de contrôle de la famille, photos des
  anomalies, actions correctives.
- Résultat : apte, apte avec réserves, immobilisé.
- Un défaut critique bloque l'engin ; la remise en service est validée par une personne
  habilitée, avec motif et preuve si requise.

## HSEC 3 — Déclaration d'événement

- Catégories : accident, quasi-accident, collision, déversement, incendie, dommage
  matériel, blessure, faune, plainte communautaire, infraction ou vitesse constatée,
  anomalie de circulation (liste paramétrable).
- Champs : date et heure, zone, position connue, engin, personnes, témoins, gravité,
  description, actions immédiates, photos et pièces, information de CBG si requise.
- Circuit : alerte immédiate (radio puis saisie urgente), rapport détaillé sous 24 h,
  analyse des causes (cinq pourquoi), actions correctives avec responsable et échéance,
  vérification d'efficacité, clôture.

## HSEC 4 — Journal HSE de fin de quart

- Prérempli depuis le shift : météo, état des pistes, personnel, briefing, analyses de
  risques (JSA, HIRA), inspections réalisées, événements, arrosage, déchets, arrêts
  d'exploitation.
- Nombre d'équipements attendus calculé depuis le périmètre du shift, jamais codé en dur.
- Le journal HSEC 4 n'est pas le retour des camions (voir « Retour base vie »).

## HSEC 5 — Formation, exercice, audit

- Type, date, animateur, participants, thème, durée, résultat, preuves, actions issues.

## Pesage pont-bascule (relevé du ticket CBG)

- Pointeur, shift, camion par QR, rotation proposée par `contexte_scan`.
- Tare de référence affichée, non modifiable (D-155).
- Numéro du ticket CBG, poids brut, net du ticket, photo du ticket ; OCR proposé si
  disponible (D-243), confirmé par l'agent.
- Net SIGTB calculé (brut CBG − tare figée) et écart, en contrôle seulement.
- Ticket en double refusé. Tare absente : message clair, jamais « NaN ».

## Pointage chargement

- Pointeur, shift, camion par QR, chargeuse.
- Arrivée en zone, départ chargé ; « début de chargement » si activé pour le site.
- Immobilisation ou panne constatée, observation, horodatage.

## Sortie de la base vie

- Camion par QR, chauffeur affecté (lecture), HSEC 1 et 2 vérifiés, autorisation du
  chef de poste, heure réelle de sortie.

## Retour base vie (fin de shift)

- Camion par QR, heure d'arrivée, compteur, carburant restant si mesuré, état,
  défauts constatés, contrôle après service comparé au contrôle de départ.
- Exceptions : non revenu, en panne sur site, retour anticipé, retour tardif, transfert
  vers un autre site, rotation encore en cours, autre (motif). Chaque exception est
  attribuée à un responsable.

## Réception de carburant CBG

- Numéro de certificat et photo, date et heure, quantité certifiée, cuve, jauge avant
  et après (barème de cuve, sinon « non étalonné »), quantité acceptée, écart et motif,
  mouvements simultanés enregistrés, validateur distinct.

## Chargement de la citerne

- Cuve source, citerne (QR), compteur avant et après, volume, opérateur, shift.

## Distribution par la citerne

- Scan QR de la citerne puis de la benne ; aire autorisée ; camion immobilisé et non
  chargé (sauf dérogation HSE) ; compteur avant et après ; volume ; pompiste ;
  confirmation du chauffeur sans tablette (signature sur l'appareil du pompiste ou photo
  du bon) ; heure.

## Retour de la citerne

- Stock théorique, mesure physique, écart, justification, validation.
