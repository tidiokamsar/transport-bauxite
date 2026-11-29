# SIGTB : lecture OCR des tickets de pesée CBG (D-243)

Statut : développé (branche `transfo/ocr-tickets`), non fusionné, non déployé.
Revue indépendante à faire a posteriori.

## 1. Origine et déclencheur

La section 9 de `CLAUDE.md` subordonnait l'OCR des tickets à « un échantillon
de tickets réels et le constat que l'import CSV du relevé CBG ne suffit pas ».
Le propriétaire a levé ce déclencheur le 2026-11-29 : « je n'ai pas de ticket :
concevoir et prévoir tout ». La chaîne est donc conçue et livrée **sans
échantillon réel**. Conséquence assumée : les gabarits de lecture ne sont pas
calibrés ; le seul gabarit fourni (`essai-generique`) est un gabarit d'essai
qui cherche des libellés usuels (TICKET N°, BRUT, TARE, NET...). Il n'est pas
la mise en page d'un ticket CBG.

Règles qui ne changent pas :

- l'OCR **propose**, une personne **confirme** (CDC 11.5) ; aucune valeur lue
  n'est écrite comme réelle sans confirmation ;
- un champ non lu reste **vide** : aucune valeur par défaut, aucune valeur
  devinée (règle 1) ;
- le relevé CBG importé reste la **source officielle** (D-081, D-145) ; un
  ticket confirmé depuis une photo est une observation KOGON, rapprochée comme
  les autres ;
- sans pièce, pas de preuve : la photo est déposée en pièce jointe du voyage
  (D-083) et la confirmation est refusée sans elle.

## 2. Flux

```
photo (tablette ou poste)            navigateur                       serveur
--------------------------  -------------------------------  -----------------------------
choix du voyage, du gabarit
prise ou choix de la photo -> OCR tesseract.js (fra+eng)
                              extraction par le gabarit
                              (expressions, zones)
                              dépôt de la photo ------------> enregistrer_piece_jointe,
                                                              confirmer_piece_jointe (D-083)
                              proposition brute ------------> enregistrer_lecture_ocr
                                                              (statut propose, contrôles)
la personne vérifie sur la photo, corrige, complète
                              valeurs confirmées -----------> confirmer_lecture_ocr
                                                              -> contrôles refaits
                                                              -> rattacher_ticket_cbg
                                                              (statut confirme)
                              ou rejet motivé --------------> rejeter_lecture_ocr
```

Écran : Opérations, Pesée CBG, bouton « Lire un ticket (photo) »
(`#/tickets-cbg/ocr`), et fiche du voyage (lien « Lire un ticket (photo) »
pour un voyage en déchargement ou livré sans ticket :
`#/tickets-cbg/ocr?voyage=<id>`). Aucune entrée de menu ajoutée.

## 3. Champs proposés

| Champ | Normalisation | Contrôle |
|---|---|---|
| Numéro du ticket | majuscules | ticket déjà rattaché (ce voyage ou un autre) : bloquant |
| Date, heure | assemblées en date et heure locales si les deux sont valides | heure future : refus de `rattacher_ticket_cbg` |
| Immatriculation | majuscules, espaces réduits | comparée sans espaces ni tirets au camion du voyage ; différente ou inconnue : attention, motif obligatoire à la confirmation |
| Poids brut, tare, net | séparateur décimal du gabarit, espaces de milliers retirés | brut > tare ; net lu = brut - tare à 0,01 t près, sinon bloquant |
| Unité | `t` ou `kg` | à confirmer explicitement ; kg convertis en tonnes (3 décimales) |
| Site ou pont-bascule | texte | informatif, conservé dans les valeurs confirmées |

Écart avec le relevé CBG : si un relevé importé non annulé porte le même
ticket, le net lu y est comparé (attention avec l'écart chiffré ; le relevé
fait foi). Ticket absent des relevés : attention, la comparaison se fera au
rapprochement.

Chaque champ porte un niveau de confiance : moyenne des confiances
tesseract des mots qui composent la valeur ; « inconnue » si aucun mot ne
correspond. Affichage : élevée (85 et plus), moyenne (60 et plus), faible.

## 4. Serveur (migration `20270113120000_ocr_tickets_cbg.sql`)

- `ocr_gabarits` : code, version, libellé, état (`essai`, `calibre`,
  `retire`), règles (JSON), notes. Immuable ; `definir_gabarit_ocr` crée la
  version suivante (administration ou écriture « settings »). Vue
  `v_ocr_gabarits_actifs` : dernière version non retirée de chaque code.
- `lectures_ocr_tickets` : voyage, gabarit, photo (pièce jointe), moteur,
  texte brut, confiance globale, champs proposés, contrôles proposés, statut
  (`propose`, `confirme`, `rejete`), valeurs confirmées, champs corrigés,
  contrôles confirmés, ticket créé, motif, auteurs et heures. Jamais
  supprimée ; une seule transition, de `propose` vers la décision.
- `enregistrer_lecture_ocr`, `confirmer_lecture_ocr`, `rejeter_lecture_ocr` :
  SECURITY DEFINER, `search_path = ''`, droit d'écriture « trips » (ou
  administration), périmètre `voyage_permis` (message unique « Voyage
  introuvable »). La confirmation n'écrit jamais `tickets_pesee_cbg`
  directement : elle appelle `rattacher_ticket_cbg`, dont tous les contrôles
  s'appliquent (état du voyage, motif pour un voyage livré, numéro libre,
  réconciliation clôturée). Le ticket porte en référence de document la
  lecture et la photo.
- Lecture : RLS `has_module_view('trips')` et `voyage_permis` ; gabarits
  lisibles par « trips » ou « settings ». Aucune écriture directe.
- Tests : `supabase/tests/database/256_ocr_tickets.test.sql`.

### Format des règles d'un gabarit

```json
{
  "separateur_decimal": ",",
  "champs": {
    "ticket": { "regex": "TICKET\\s*N°\\s*([A-Z0-9-]+)", "drapeaux": "i" },
    "brut":   { "zone": { "gauche": 0.55, "haut": 0.40, "largeur": 0.40, "hauteur": 0.08 } }
  }
}
```

- `regex` : expression JavaScript, groupe 1 retenu s'il existe ; `drapeaux`
  parmi `i`, `m`, `s`, `u`. Une expression invalide ne lit rien.
- `zone` : rectangle en fraction de l'image ; le texte de la zone est lu à
  part, puis l'expression s'y applique (sans expression : première ligne).
- Champs admis : `ticket`, `date`, `heure`, `immatriculation`, `brut`,
  `tare`, `net`, `unite`, `site`.

## 5. Moteur

- **tesseract.js 7.0.0** (Apache-2.0), version exacte figée, publiée le
  2025-12-15. Ce n'est pas une dépendance d'interface. Chargé à la demande
  (import dynamique) : rien n'est téléchargé tant que personne ne lit de
  ticket ; le paquet principal de l'application n'est pas alourdi.
- Moteur LSTM (`OEM.LSTM_ONLY`), langues `fra+eng`.
- Worker et cœurs WebAssembly LSTM (sans SIMD, SIMD, SIMD relâché ; le worker
  choisit selon l'appareil) : **servis par le serveur SIGTB** sous `/ocr/`,
  copiés depuis `node_modules` par `scripts/copier-ocr.mjs` (lancé par
  `predev` et `prebuild`, dossier non versionné). Environ 12 Mo, exclus du
  précache du service worker (installation inchangée pour les tablettes),
  mis en cache par le service worker à la première lecture.
- Données de langue (`fra`, `eng`, modèles 4.0.0_best_int) : **CDN jsdelivr**
  (autorisé), chemin par défaut de tesseract.js ; elles ne contiennent aucune
  donnée de l'utilisateur et sont gardées dans IndexedDB par tesseract.js
  après le premier chargement. Justification : elles ne sont pas publiées
  comme paquet de la version figée et les versionner dans git alourdirait le
  dépôt. Pour tout servir depuis le serveur SIGTB : déposer
  `fra.traineddata.gz` et `eng.traineddata.gz` dans un dossier servi (par
  exemple `public/ocr/langues/`) et construire avec
  `VITE_OCR_LANGUES_URL=/ocr/langues`.
- Hors ligne : fonctionne dès que worker, cœur et langues ont été chargés une
  fois (cache du service worker et IndexedDB). Le dépôt de la photo et
  l'enregistrement exigent le réseau (comme toute pièce jointe).
- **Aucun service OCR externe**, payant ou non : la photo ne quitte le poste
  que vers le stockage privé SIGTB.

## 6. Calibrage (à faire à l'arrivée des premiers tickets réels)

1. Réunir au moins 20 photos de tickets CBG réels par modèle de ticket (pont,
   imprimante), prises dans les conditions du terrain (lumière, angle).
2. Pour chaque modèle, relever la position des champs et les libellés exacts.
3. Écrire les règles (expressions d'abord ; zones si les libellés manquent ou
   si le texte autour gêne) et les définir par `definir_gabarit_ocr` avec
   l'état `essai`.
4. Lire chaque photo de l'échantillon ; compter par champ les valeurs justes,
   fausses et vides (les lectures et les champs corrigés sont tracés dans
   `lectures_ocr_tickets.champs_corriges`).
5. Ajuster, redéfinir (nouvelle version), recommencer jusqu'à ce qu'aucun
   champ ne soit lu faux sans être signalé par un contrôle.
6. Passer le gabarit à l'état `calibre` (nouvelle version) ; consigner
   l'échantillon et les taux par champ dans le journal du lot.
7. Retirer le gabarit d'essai (`retire`) quand un gabarit calibré couvre
   chaque modèle.

Le taux de correction par champ (`champs_corriges`) reste la mesure de suivi
après calibrage.

## 7. Limites

- Aucun gabarit calibré : en l'état, la lecture aide à la saisie mais chaque
  champ doit être vérifié sur la photo.
- Photo floue, ticket froissé, ticket thermique effacé : lecture partielle ou
  vide ; les champs restent vides, la saisie est manuelle.
- Premier usage sur un poste : téléchargement d'environ 12 Mo (moteur) et des
  données de langue.
- Une lecture concerne un voyage déjà choisi : l'OCR ne retrouve pas le
  voyage à partir du ticket (recommandation possible plus tard par
  l'immatriculation et l'heure, toujours à confirmer).
- Le ticket confirmé est une observation KOGON : la valeur officielle reste
  celle du relevé CBG au rapprochement.
