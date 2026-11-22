# Guide du chef de parc : tablettes et codes chauffeurs

Public : chef de parc (`fleet_manager`) et administrateur. État décrit : `origin/main` `2434ff5` (2026-11-22), décisions D-151, D-152, D-156, D-157. Rédigé à partir des écrans `src/components/Appareils/` et `src/components/Drivers/CodeTablette.tsx`. Décision : D-166.

Aucune tablette réelle n'a encore été enregistrée : ce guide sera complété après le pilote (`docs/SIGTB_PILOT_REPORT.md`).

## 1. Ce que vous faites et ce que le serveur vérifie

| Vous faites | Le serveur vérifie |
|---|---|
| Inviter une tablette, l'associer à un camion | Droit d'écriture sur la flotte (`vehicles`) ou administrateur ; site dans votre périmètre |
| Définir le code à 6 chiffres d'un chauffeur | Droit d'écriture sur les chauffeurs (`drivers`) |
| Suspendre, révoquer, remplacer une tablette | Chaque geste exige un motif et est journalisé |

Le chauffeur n'a ni adresse e-mail ni mot de passe : il choisit son nom sur la tablette et tape son code (D-157).

## 2. Enregistrer une tablette

1. **Flotte > Appareils**, bouton **Inviter un appareil**.
2. Renseigner le **Type d'appareil** (Tablette, Boîtier GPS, Traceur), le **Site** (un compte limité à un site ne peut inviter que pour ce site), un **Libellé** (par exemple le numéro collé au dos) et, si besoin, la **Validité (minutes)** (vide = 15 minutes ; de 1 à 1440).
3. Le **code d'invitation** s'affiche **une seule fois** : le saisir (ou le scanner) dans l'application SIGTB Terrain. Seul son hachage est conservé ; un code perdu se remplace par une nouvelle invitation.
4. La tablette apparaît « En attente ». Elle ne collecte rien tant qu'elle n'est pas associée à un camion.

## 3. Associer, transférer, dissocier

Depuis la fiche de l'appareil : **Associer à un camion** (camion, motif). L'appareil passe « Actif ». Un camion n'a qu'une tablette et un boîtier GPS actifs ; un appareil n'est que sur un camion à la fois. **Transférer** clôt l'association en cours et en ouvre une autre, avec trace. **Dissocier** remet l'appareil « En attente ».

## 4. Incidents sur une tablette

| Situation | Action | Effet |
|---|---|---|
| Tablette égarée temporairement | **Suspendre** | Jeton refusé ; association conservée ; **Réactiver** au retour |
| Tablette volée ou compromise | **Révoquer** | Jeton effacé, association close, invitations annulées ; la tablette arrête collecte et envois dès son prochain appel au serveur |
| Tablette en panne remplacée | **Remplacer** (appareil libre du même type) | Association transférée, avec trace |

Onglets de la fiche : Informations, Associations, Journal (chaque geste, son auteur et son motif), Pièces jointes. La **dernière communication** (avec son âge) et la **batterie** montrent si la tablette transmet ; un âge élevé signale une tablette éteinte ou hors réseau.

## 5. Codes chauffeurs

1. **Flotte > Chauffeurs**, fiche du chauffeur, onglet **Code tablette**.
2. **Définir le code** : 6 chiffres saisis deux fois ; ni suite (123456) ni chiffres identiques. Le code n'est jamais réaffiché : le remettre au chauffeur de la main à la main.
3. **Réinitialiser (retirer le code)** avec un motif (code oublié, divulgué) : le chauffeur ne peut plus ouvrir de service tant qu'un nouveau code n'est pas défini.
4. Après 5 essais faux en 15 minutes, l'ouverture de service est refusée pour ce chauffeur ou cette tablette (journal `services_gps_journal`).

L'onglet affiche aussi l'état de la **note d'information géolocalisation** (D-151) : « Note d'information signée » ou « non signée ». Sans note enregistrée, le chauffeur ne peut pas ouvrir de service.

## 5 bis. Enregistrer la note d'information signée (D-151)

1. Faire signer au chauffeur la note d'information de géolocalisation (papier) ; conserver l'original.
2. **Flotte > Chauffeurs** : la colonne **Note géoloc. (tablette)** indique « Signée », « Absente » ou « Périmée » ; le filtre **Note géolocalisation > Absente ou périmée** liste ceux qui ne peuvent pas encore utiliser la tablette. Un bandeau compte les chauffeurs actifs concernés.
3. Fiche du chauffeur, onglet **Note de géolocalisation**, bloc **Enregistrer la note signée** : date de signature (au plus aujourd'hui) et version de la note (proposée = version en vigueur, réglage `geoloc_note_version_en_vigueur`, lisible par l'administrateur seulement). Valider.
4. Erreur de saisie ou retrait du consentement : bloc **Annuler la note en cours**, motif obligatoire (3 caractères au moins). La note est conservée avec son motif, jamais supprimée ; le chauffeur ne peut plus ouvrir de service tant qu'une nouvelle note n'est pas enregistrée.
5. Si l'administrateur change la version en vigueur, les notes des versions précédentes deviennent « Périmées » : refaire signer et enregistrer la nouvelle version.

Droits : administrateur ou droit d'écriture sur les chauffeurs, dans votre périmètre de site (vérifié par le serveur, dont le message s'affiche en cas de refus).

## 6. Ouverture de service par le chauffeur

Le serveur vérifie : tablette active et associée au camion, chauffeur affecté à ce camion dans un poste ouvert, code correct, note d'information enregistrée. Les positions ne sont acceptées que pendant un service ouvert ; elles ne sont visibles que par l'exploitation, la direction et l'administrateur, et conservées 12 mois (D-151).

## 7. Limites connues

- Le scan de la note signée ne peut pas encore être rattaché à l'écran (pièce facultative pour le serveur) : conserver l'original papier. Texte de la note et cadre légal à fournir par le propriétaire.
- Pas d'écran pour annuler une invitation non utilisée : elle expire seule.
- Les refus d'authentification d'une tablette ne sont pas journalisés (D-152, écart a).
