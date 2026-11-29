# SIGTB : vocabulaire métier et aides contextuelles (lot S2)

Lot S2 du mandat de simplification du 2026-11-29 (sections 3E, 5.4, 8 et 14
du mandat), sur la base de l'audit `docs/simplification/01_AUDIT_COMPLEXITE.md`
(section 7). Branche `simplification/vocabulaire`, partie de `origin/main`
`a8ac199`. Décision proposée : D-261 (fin de ce document). Le lot avait reçu
le numéro D-259 ; ce numéro a été pris sur `main` le 2026-11-29 par une
décision du propriétaire (gabarits commerciaux, `7fbc2dc`) ; D-260 revient au lot
navigation et accueil : le lot vocabulaire prend D-261, dans la plage web
(D-250 à D-269), sur instruction du coordinateur.

Principe : on change la présentation, pas l'information. Chaque indicateur
garde sa période, sa source, sa fiabilité et son heure ; la source technique
n'est plus écrite en clair sous le chiffre, elle est repliée sous « D'où vient
ce chiffre ? ». Aucune règle, aucun calcul, aucun droit n'est modifié.

Hors périmètre du lot (consigne) : `src/routes/catalogue.ts`,
`src/routes/RouteurApp.tsx`, la coquille (barre latérale, en-tête), Mon travail
et l'accueil (refaits par le lot D-258), `android/`. Les libellés du menu
(« Shifts », « Dispatch », « Réconciliation mensuelle »...) ne changent donc
pas ici : le glossaire leur donne leur équivalent métier pour le lot D-258.

## 1. Ce qui a été livré

| Élément | Fichier | Rôle |
| --- | --- | --- |
| Glossaire unique | `src/lib/vocabulaire.ts` | Terme technique vers mot du métier et définition courte ; noms complets des 25 fiches ; termes du client conservés. Testé (`vocabulaire.test.ts`). |
| Erreurs lisibles | `src/lib/erreurs.ts` | Un seul module : codes courants traduits, message brut remplacé, détail technique conservé. Testé (`erreurs.test.ts`). |
| Aides des écrans | `src/lib/aideEcrans.ts` | « À quoi sert cet écran » et « Prochaine étape » de 21 écrans quotidiens. |
| Info-bulle | `src/components/ui/InfoBulle.tsx` | `InfoBulle` et `OrigineChiffre` (« D'où vient ce chiffre ? ») : survol, toucher ou clavier ; Échap referme. |
| Nom de fiche | `src/components/ui/NomFiche.tsx` | Nom complet, code entre parenthèses en petit. |
| Aide sous le titre | `src/components/ui/AideEcran.tsx` | Deux lignes au plus, toujours au même endroit ; ni fenêtre ni tutoriel. |
| Composants communs | `ui/Panneau.tsx` (`Provenance`), `ui/CarteIndicateur.tsx`, `ui/Historique.tsx`, `ui/Etats.tsx` (`MessageErreur`, `TexteErreur`), `ui/EnTetePage.tsx`, `ui/PageListe.tsx` | Source repliée ; erreurs traduites ; prop facultative `aide`. Aucune prop retirée ni renommée. |

Composants communs, comportement nouveau :

- `Provenance` : « Mis à jour à 10 h 42 · D'où vient ce chiffre ? ». L'heure
  reste visible ; la source s'ouvre au survol ou au toucher. Prop facultative
  `question` (l'historique dit « D'où vient cet historique ? »).
- `CarteIndicateur` : période, fiabilité et heure visibles, source repliée.
- `Historique` : la table d'origine de chaque ligne passe dans l'info-bulle de
  la ligne (attribut `title`) ; la liste des tables reste sous « D'où vient
  cet historique ? ».
- `MessageErreur` : un texte brut de la base devient une phrase du métier ; le
  détail (code, message d'origine) est replié sous « Détail technique ».
- `TexteErreur` : même traduction pour les erreurs écrites dans une phrase
  (`<p role="alert">{erreur}</p>`) ; 143 rendus de 118 fichiers en sont
  enveloppés.

## 2. Glossaire

Source : `src/lib/vocabulaire.ts`. Les cinq premiers termes sont ceux
demandés par le propriétaire (les fiches FR, FC, FCBG... ont leur tableau) ;
les suivants viennent de l'audit (section 7), à faire valider par le client
dans ses mots.

<!-- debut:tableaux-generes (src/lib/vocabulaire.ts, aideEcrans.ts, erreurs.ts) -->
### Termes remplacés

| Terme technique ou interne | Mot du métier | Définition courte |
| --- | --- | --- |
| Réconciliation | Vérification des pesées CBG | Contrôle de la période avant facture : chaque voyage livré est confronté au relevé officiel CBG ; seul le tonnage confirmé est facturé. |
| Rapprochement | Comparaison tickets CBG / relevés KOGON | Mise en face du ticket officiel CBG et du relevé de l'agent KOGON pour le même voyage ; une différence est signalée, jamais corrigée d'office. |
| CMUP | Prix moyen du carburant | Coût moyen du litre dans une cuve, pondéré par les litres reçus et recalculé à chaque entrée, par devise ; il valorise le carburant distribué. |
| Périmètre | Sites autorisés | Sites que votre compte peut voir et saisir ; un compte rattaché à aucun site travaille sur tous les sites. |
| Niveau de vérité | Fiabilité | Dit si un chiffre est officiel, validé, saisi, estimé ou absent ; seul un chiffre officiel ou validé entre dans une facture. |
| Source A / source B | Ticket CBG / relevé KOGON | Les deux origines d'une pesée : le ticket officiel de CBG et le relevé de l'agent KOGON, qui ne pèse jamais lui-même. |
| Shift | Poste | Période de travail d'une équipe (jour ou nuit) sur un site. |
| Dispatch | Affectation des camions | Choix du camion, du chauffeur et de la chargeuse pour chaque voyage ; le système propose, une personne décide. |
| Provisoire | Pas encore vérifié avec CBG | Tonnage déclaré ou livré, pas encore confirmé par la comparaison avec le ticket CBG : il ne compte pas encore pour la facture. |
| Retenu | Confirmé par CBG | Tonnage confirmé par la comparaison avec le ticket CBG : c'est la seule base facturable. |
| Écart | Différence constatée | Différence entre deux valeurs qui devraient concorder ; elle est signalée et décidée par une personne. |
| Anomalie | Problème à vérifier | Situation repérée par le système qu'une personne doit examiner. |
| Clôture | Fin de poste ou fin de mois | Arrêt des saisies d'une période ; ce qui est clos ne change plus que par une correction tracée. |
| Journal | Historique | Liste datée de ce qui s'est passé ; une correction s'ajoute, elle n'efface rien. |
| Serveur, fonction serveur | Le système | Les contrôles et les calculs faits par SIGTB lui-même, quel que soit l'écran utilisé. |
| Référentiel | Listes de base | Listes communes à tous les écrans : sites, engins, chauffeurs, articles. |
| Habilitation | Permis et autorisations | Permis et autorisations d'un chauffeur, avec leurs dates de validité. |
| Avoir | Facture de correction | Document qui annule ou réduit une facture émise ; la facture d'origine n'est jamais modifiée. |
| Engagement | Objectifs prévus au contrat | Ce que le contrat prévoit (volumes, disponibilités), comparé au réalisé. |
| Recouvrement | Suivi des paiements de CBG | Suivi de ce que CBG doit encore et des relances. |
| Immobilisation | Engin à l'arrêt | Période pendant laquelle un engin ne peut pas travailler (panne, accident, attente du loueur). |
| Géorepérage | Zones du site | Zones dessinées sur le site (chargement, déchargement, parc) qui servent à repérer les passages. |
| Jumeau numérique | Carte du site | Carte du site avec la dernière position connue de chaque engin et son heure. |
| Simulation | Essai sans effet | Calcul d'essai : rien n'est enregistré comme réel ni mêlé aux chiffres réels. |
| Délégation | Remplacement temporaire | Droits d'une personne confiés à une autre pendant une période. |
| Dérogation | Exception autorisée | Exception à une règle, acceptée avec un motif écrit. |
| Séparation des tâches | Validation par une autre personne | Celui qui saisit ne valide pas sa propre saisie. |
| Gabarit | Modèle de fiche | Mise en page d'une fiche papier à imprimer et à saisir. |
| Module | Rubrique | Partie de SIGTB (voyages, carburant, finance...) à laquelle un droit donne accès. |
| Synchronisation | Envoi au retour du réseau | Une saisie faite sans réseau est gardée sur l'appareil puis envoyée dès que le réseau revient. |
| Centre des décisions | Alertes à traiter | Liste des alertes et événements qui attendent une décision. |
| Statut administratif | Dossier complet ou incomplet | Dit si les pièces d'une rotation (fiche, ticket, relevé) sont toutes là. |
| Dossier transversal | Tout sur ce voyage | Toutes les pièces et opérations liées à un voyage, sur une seule page. |
| Ventilation | Répartition | Partage d'un montant entre plusieurs lignes ou engins. |
| Cycle | Durée d'un tour | Temps d'un tour complet : aller, chargement, retour. |
| Horamètre | Compteur d'heures | Compteur d'heures de marche d'un engin. |

### Termes du client conservés

| Terme | Définition courte |
| --- | --- |
| CBG | Client facturé ; il assure la pesée officielle. |
| Neemba | Loueur des engins. |
| Rotation | Un aller-retour d'un camion entre le chargement et le déchargement. |
| Tare | Poids du camion à vide. |
| Ticket | Ticket de pesée officiel remis par CBG. |
| Pointage | Heures d'un engin relevées sur la fiche de pointage. |
| Brut, net | Poids du camion chargé (brut) ; poids de la bauxite seule (net = brut moins tare). |

### Fiches papier

| Code | Nom affiché |
| --- | --- |
| FACC | Rapport d'accident |
| FAV | Contrôle avant utilisation |
| FC | Fiche de distribution de carburant |
| FCBG | Relevé de pesée de l'agent KOGON |
| FCL | Fiche de réception en cuve |
| FCS | Fiche de clôture et passation de poste |
| FDEM | Demande de matériel ou d'approvisionnement |
| FER | Fiche d'écart de rotation |
| FEV | Constat d'événement |
| FIMM | Fiche d'immobilisation |
| FINV | Fiche d'inventaire de magasin |
| FJC | Fiche d'inventaire de cuve |
| FKM | Relevé kilométrique hors rotation |
| FM | Demande d'intervention à Neemba |
| FP | Fiche de pointage d'engin |
| FPM | Fiche de mouvement de pneu |
| FPN | Fiche d'inspection pneumatique |
| FPR | Feuille de présence du poste |
| FR | Fiche de rotation du camion |
| FRE | Fiche de réception de commande |
| FRET | Fiche de remise en service |
| FRS | Fiche de retour en stock |
| FST | Fiche de sortie de stock |
| FTC | Fiche de transfert entre cuves |
| FTR | Fiche de transfert entre magasins |

### Aides des écrans

| Écran (vue) | À quoi sert cet écran | Prochaine étape |
| --- | --- | --- |
| `dispatch` | Choisir le camion, le chauffeur et la chargeuse de chaque voyage du poste. Le système propose, vous décidez. | Accepter ou modifier chaque recommandation, puis suivre les voyages dans Voyages & Rotations. |
| `trips` | Suivre les voyages du jour, de l'affectation jusqu'à l'acceptation des tonnes. | Ouvrir un voyage pour enregistrer son étape suivante ou saisir sa fiche de rotation. |
| `mon-poste-chef` | Suivre votre poste en cours : équipe, rotations, étapes à confirmer, consignes et clôture. | Confirmer les étapes déclarées par les tablettes ; en fin de service, clôturer le poste. |
| `carte-evenements` | Voir sur la carte les incidents, les engins à l'arrêt et les défauts, à l'endroit où ils ont été déclarés. | - |
| `postes` | Ouvrir, suivre et clôturer les postes de travail (jour ou nuit) de chaque site. | Une fois le poste ouvert, affecter les camions dans Dispatch. |
| `kilometrage` | Contrôler les kilomètres de chaque voyage à partir des relevés de compteur. | Faire valider les distances en attente par une autre personne : seules les distances validées sont retenues. |
| `tickets-cbg` | Recevoir les tickets officiels CBG et les comparer aux relevés de l'agent KOGON. KOGON ne pèse pas : il relève. | Importer le relevé CBG, puis décider chaque différence signalée. |
| `evenements-terrain` | Voir les événements remontés du terrain : déclarations des tablettes et passages repérés par GPS. | Qualifier chaque événement en attente ; son traitement se poursuit au Centre des décisions. |
| `operations-controles` | Lancer les contrôles automatiques sur les voyages du jour et lire leurs constats avant la clôture du poste. | Corriger les voyages signalés, puis clôturer le poste dans Postes de travail. |
| `vehicles` | Retrouver chaque camion et engin : statut, contrat, documents et historique. | - |
| `immobilisations` | Suivre les engins à l'arrêt : déclaration, durée, intervention du loueur et remise en service. | Pour un engin loué, demander l'intervention à Neemba ; la remise en service se constate sur sa fiche. |
| `interventions-loueur` | Suivre les demandes d'intervention envoyées à Neemba et leurs délais. | Saisir la fin de l'intervention, puis faire constater la remise en service. |
| `fuel` | Voir les pleins des engins ; chacun vient d'une fiche de distribution validée. | Imprimer la fiche de distribution, la faire remplir, la saisir, puis la faire valider par une autre personne. |
| `livraisons-cbg` | Enregistrer les livraisons de carburant de CBG (quantité et prix du bon) et contrôler leurs factures. | Mettre la livraison en cuve dans Réceptions, cuves et inventaires. |
| `fuel-stocks` | Suivre le stock de chaque cuve : réceptions, transferts, inventaires et prix moyen du carburant. | - |
| `reconciliation` | Vérifier les pesées CBG de la période : chaque voyage livré est confronté au relevé officiel avant la facture. | Décider les lignes à examiner ; la facture CBG se prépare ensuite depuis la vérification. |
| `invoices` | Préparer, signer et suivre les factures CBG et leurs encaissements. | La signature revient au Directeur Général ; une erreur se corrige par une facture de correction (avoir), jamais en modifiant la facture. |
| `costs` | Enregistrer et consulter les dépenses d'exploitation, hors location des engins. | - |
| `reports` | Consulter les rapports du jour et du mois, calculés sur les données enregistrées. | - |
| `centre-pilotage` | Lire les chiffres de référence de la période ; chacun dit d'où il vient, sa fiabilité et son heure. | - |
| `previsions` | Voir les prévisions et la proposition d'affectation calculées sur les données réelles. Le système propose, vous décidez. | - |

### Erreurs

| Code | Phrase affichée |
| --- | --- |
| `22001` | Un texte saisi est trop long. |
| `22003` | Un nombre saisi est hors des limites permises. |
| `22007` | Une date ou une heure saisie n'est pas valide. |
| `22008` | Une date ou une heure saisie n'est pas valide. |
| `22023` | Une information saisie n'est pas acceptée : vérifiez les champs puis recommencez. |
| `23502` | Une information obligatoire manque. |
| `23503` | Cet élément est lié à une donnée absente ou encore utilisée ailleurs. |
| `23505` | Cet enregistrement existe déjà : un numéro ou une référence est en double. |
| `23514` | Une valeur saisie ne respecte pas les règles de cet enregistrement. |
| `28000` | Votre session n'est plus valide : reconnectez-vous. |
| `40001` | Quelqu'un a modifié cette donnée en même temps que vous : rechargez la page puis recommencez. |
| `42501` | Vous n'avez pas le droit de faire cette action sur ce site. |
| `42883` | Cette opération n'est pas encore disponible : la mise à jour du système n'est pas installée. |
| `55000` | Cette opération n'est pas possible dans l'état actuel de l'élément. |
| `23P01` | Cette période chevauche un enregistrement existant. |
| `22P02` | Une valeur saisie n'a pas le bon format. |
| `P0001` | L'opération est refusée par une règle de gestion. |
| `P0002` | L'élément demandé est introuvable ou n'est plus disponible. |
| `0A000` | Cette opération n'est pas prise en charge. |
| `PGRST202` | Cette opération n'est pas encore disponible : la mise à jour du système n'est pas installée. |
| `PGRST116` | L'élément demandé est introuvable. |
| `PGRST301` | Votre session a expiré : reconnectez-vous. |
| `PGRST303` | Votre session a expiré : reconnectez-vous. |
| `reseau` | SIGTB est injoignable : vérifiez le réseau puis réessayez. |
<!-- fin:tableaux-generes -->

## 3. Règles d'écriture

1. **Pas de nom technique à l'écran.** Aucun nom de table, de vue, de fonction
   ni de colonne (`snake_case`) dans un texte visible d'emblée. La source
   d'un chiffre va dans `OrigineChiffre` ou dans l'attribut `source` de
   `Provenance`, `CarteIndicateur`, `Historique`, `Verite`, `ValeurVerite`.
2. **Pas de numéro de décision à l'écran.** « (D-151) » se retire ; si la
   phrase perd son sens, elle est réécrite (« règles des pneus », « circuit
   d'approbation »). La traçabilité reste dans le code et les documents.
3. **Une fiche se nomme en entier.** « Fiche de rotation du camion (FR) »,
   jamais « la FR » seule. En JSX : `<NomFiche code="FR" />` ; dans une
   chaîne : `libelleFiche('FR')`. Un numéro imprimé (FR-AAMMJJ-NNN) reste tel
   quel.
4. **« Le système », pas « le serveur ».** Les contrôles et calculs sont ceux
   de SIGTB.
5. **Mots du client gardés** : CBG, Neemba, rotation, tare, ticket, pointage,
   brut, net.
6. **Droits de site** : « vos sites autorisés », « tous les sites » (plus
   « votre périmètre », « périmètre global »). Les autres sens de
   « périmètre » (zone géographique, permis de travail, licence, scénario)
   ne changent pas.
7. **Erreurs** : jamais de message brut de la base à l'écran ; un refus métier
   écrit par le système en français est gardé, c'est l'explication la plus
   précise ; le détail technique est replié, jamais supprimé.
8. **Aide** : une phrase « À quoi sert cet écran », une « Prochaine étape »
   quand elle est évidente ; pas de fenêtre, pas de bulle qui revient, pas de
   doublon d'une phrase déjà sous le titre (les trois saisies de terrain en
   ont déjà une).

## 4. Messages d'erreur

Module : `src/lib/erreurs.ts` (`traduireErreur`, `messageLisible`).

- Message brut (anglais, nom de table, contrainte) : remplacé par la phrase de
  son code ; le code est déduit du texte quand l'erreur arrive sans code
  (« permission denied », « row-level security » : 42501 ; « duplicate key » :
  23505...). Le texte écrit par l'écran autour du fragment brut est gardé
  (« Dépenses indisponibles : Vous n'avez pas le droit... »).
- Message métier écrit par le système (« Motif requis ») : gardé ; les renvois
  « (D-123) » en sont retirés.
- Refus de droit (42501) : la phrase « Vous n'avez pas le droit de faire cette
  action sur ce site. » est toujours dite, suivie du motif du système quand il
  existe.
- Détail : « Code 42501 : permission denied for table costs » sous « Détail
  technique » (replié).

Le tableau des phrases par code est au § 2 (« Erreurs »). Les écrans du
Dispatch passent aussi par ce module (`Dispatch/controle.ts`, `messageErreur`).

## 5. Mesure avant / après

Script de l'audit, relancé : `docs/simplification/donnees/scripts/vocabulaire.mjs`
(même méthode ; options ajoutées : `--sortie`, `--src`, `--detail`,
`--replient`). Compté dans le code (statique) : texte JSX, attributs et
propriétés d'affichage. Minimum : les textes produits par le serveur et les
gabarits de fiches ne sont pas vus.

```bash
# Avant : arbre src/ du commit de l'audit (a8ac199)
git archive -o /tmp/src.tar a8ac199 src && mkdir -p /tmp/avant && tar -xf /tmp/src.tar -C /tmp/avant
node docs/simplification/donnees/scripts/vocabulaire.mjs --src /tmp/avant/src \
  --replient Verite,ValeurVerite,TonnageVerite --sortie vocabulaire-avant-s2.json
# Après : arbre de la branche
node docs/simplification/donnees/scripts/vocabulaire.mjs --sortie vocabulaire-apres-s2.json
```

Avant le lot, `Provenance`, `CarteIndicateur` et `Historique` écrivaient
« Source : ... » en clair ; seuls `Verite`, `ValeurVerite` et `TonnageVerite`
repliaient leur source (attribut `title`). D'où l'option `--replient` pour
mesurer l'état d'avant. `vocabulaire.json` (référence de l'audit) n'est pas
modifié.

Chaînes affichées relevées : 10 081 dans 499 fichiers avant ; 10 066 dans 505
fichiers après.

| Famille | Méthode de l'audit (toutes chaînes) avant | après | Visibles d'emblée avant | après | dont hors lot après | Repliées après |
| --- | --- | --- | --- | --- | --- | --- |
| Nom de table, de vue ou de fonction | 182 | 168 | 171 | **6** | 4 | 162 |
| Renvoi à une décision (D-123) | 99 | 42 | 99 | **14** | 14 | 28 |
| Code de fiche (toutes formes) | 94 | 79 | 94 | 78 | 14 | 1 |
| Code de fiche seul, sans son nom complet | 45 | 6 | 45 | **5** | 5 | 1 |
| Code d'état en anglais (SIMULATED) | 5 | 5 | 5 | 4 | 0 | 1 |

Lecture :

- Dans le périmètre du lot, il reste **0 renvoi à une décision**, **0 code de
  fiche seul** et **2 noms techniques** visibles d'emblée (les deux exemples
  JSON de `Fiches/SaisieMetier.tsx`, § 7). Tout le reste est hors lot
  (`MonTravail/espaces.ts`, `Dashboard/TableauParRole.tsx`).
- Les 78 « codes de fiche » encore comptés sont au format demandé : nom complet
  puis code entre parenthèses (« Imprimer une fiche de sortie de stock
  (FST) »). La famille « code seul » mesure ce qui reste à reprendre.
- Les 162 noms techniques repliés sont la source des indicateurs, gardée
  intacte et consultable sous « D'où vient ce chiffre ? ».

Termes demandés par le propriétaire (chaînes visibles d'emblée) :

| Terme | Avant | Après | Commentaire |
| --- | --- | --- | --- |
| CMUP | 1 | 0 | « Prix moyen du carburant (TTC / L) » |
| Niveau de vérité | 1 | 0 | « Fiabilité des poids » |
| Source A / source B | 2 | 0 | « Relevé officiel CBG », « Relevé terrain KOGON » |
| Périmètre | 45 | 16 | Droits de site : « vos sites autorisés ». Restent les autres sens (zone, permis, licence, scénario) et la coquille. |
| Réconciliation | 37 | 33 | Reste : titre et menu « Réconciliation mensuelle » (catalogue, hors lot) ; l'aide de l'écran dit « Vérifier les pesées CBG ». |
| Rapprochement | 37 | 36 | Reste, même raison ; à renommer avec le menu. |

Données : `docs/simplification/donnees/vocabulaire-avant-s2.json`,
`vocabulaire-apres-s2.json` (bloc `mesure_s2`).

## 6. Écrans traités

Aide sous le titre (21 écrans quotidiens de l'audit, section 6.1, hors accueil,
Mon travail et Mes validations) : Dispatch, Voyages & Rotations, Mon poste
(chef de poste), Carte des événements, Postes de travail, Kilométrage, Pesée
CBG, Événements terrain, Contrôles et clôtures, Véhicules et engins,
Immobilisations, Interventions Neemba, Distribution aux engins, Livraisons et
factures CBG, Réceptions, cuves et inventaires, Réconciliation mensuelle,
Facturation, Coûts, Rapports, Centre de pilotage, Prévisions et optimisation.
Les trois saisies de terrain (carburant, magasin, pneus) gardent leur phrase
existante, qui dit déjà à quoi elles servent et comment.

Fichiers modifiés dans `src/components` : 220, dont 149 pour le vocabulaire
(renvois retirés, fiches nommées, sources repliées, droits de site, aides) et
118 pour les erreurs en ligne (les deux se recoupent).
Correction factuelle relevée en passant : le sous-titre des Immobilisations
disait « Engins loués à Nimba Mining » ; le loueur est Neemba.

## 7. Restes

| Reste | Où | Pourquoi | Suite proposée |
| --- | --- | --- | --- |
| 14 renvois D-xxx, 14 codes de fiche, dont 5 codes seuls | `MonTravail/espaces.ts` | Hors lot (D-258) | Le lot D-258 reprend les libellés avec `libelleFiche` et le glossaire. |
| « Source : tableau_de_bord_indicateurs » écrit en clair | `Dashboard/TableauParRole.tsx` | Hors lot (accueil) | Remplacer par `OrigineChiffre`. |
| Libellés du menu : Shifts, Dispatch, Réconciliation mensuelle, Jumeau numérique, Publisher Center... | `routes/catalogue.ts` | Hors lot | Renommer avec `GLOSSAIRE` (mot du métier) dans le lot D-258. |
| « SIMULATED » (4 chaînes) | `Dispatch/PanneauSimulation.tsx` | Règle non négociable 1 de `CLAUDE.md` : une simulation est étiquetée `SIMULATED` | Décision du propriétaire : garder l'étiquette ou écrire « Simulé » (le badge « Simulé » existe déjà). |
| Deux exemples JSON (`article_id`, `profondeur_mm`) | `Fiches/SaisieMetier.tsx` | Les champs sont des saisies JSON brutes | Remplacer ces champs par des listes et des nombres (lot formulaires). |
| Termes encore fréquents : serveur (105), shift (102), journal (79), écart, anomalie | Écrans | Le lot a traité les renvois, les noms techniques et les termes demandés | Lot suivant, écran par écran, avec le glossaire. |
| 25 rendus d'erreur non traduits | `role="alert"` avec texte composé ou variable non nommée « erreur » | Le passage automatique ne couvre que `{erreur}` seul | À reprendre au fil des écrans (`TexteErreur` ou `messageLisible`). |
| Messages du système sans accents (« Droit d'ecriture sur les voyages requis ») | Fonctions SQL | Texte produit par la base | Hors lot (migration) ; le module d'erreurs les garde lisibles. |
| Textes construits à l'exécution | Gabarits de fiches, libellés renvoyés par le serveur | Non vus par le comptage statique | Mesure à l'écran (bloc D de `e2e/mesure-parcours.spec.ts`) au prochain lot. |

## 8. Contrôles

Exécutés le 2026-11-29 sur la branche, `origin/main` fusionné (`18cd7fe` ; la fusion suivante, `7fbc2dc`, ne touche que des documents).

| Contrôle | Résultat |
| --- | --- |
| `npm run typecheck` | 0 erreur (baseline 0) |
| `bash scripts/ci-qualite.sh` | 0 erreur lint, 9 avertissements (baseline 9), 0 écriture directe |
| `npx vitest run` | 118 fichiers, 825 tests verts, 2 à faire |
| Suite e2e complète (`E2E_PORT=5535`) | 264 tests : 231 verts, 22 sautés, 11 en échec |
| Relance des 8 fichiers e2e touchés | 25 tests verts sur 25 |
| Les 4 échecs restants, rejoués sur `a8ac199` (avant le lot) | mêmes 4 échecs (`espaces-metier:79`, `fiches:163`, `hors-ligne:67`, `routes:67`) : antérieurs au lot |

Les 7 autres échecs de la suite complète venaient de tests modifiés pendant
l'exécution (ancien texte chargé), de libellés renommés (corrigés) et d'un test
sensible à la charge du poste (`etapes-tablette:86`, vert sur `a8ac199` et
en relance). Tests e2e adaptés aux libellés renommés, aucun supprimé ; nouveau
test `e2e/vocabulaire.spec.ts` (source repliée puis ouverte à la demande,
erreur brute traduite avec détail replié, aide sous le titre).

## 9. Décision proposée D-261

**D-261 (proposée, 2026-11-29) : vocabulaire métier et aides contextuelles.**

1. Le glossaire `src/lib/vocabulaire.ts` est la source unique des mots
   affichés ; un terme technique n'est pas redéfini ailleurs. Les termes du
   client (CBG, Neemba, rotation, tare, ticket, pointage, brut, net) sont
   conservés.
2. Aucun nom de table, de vue, de fonction ni numéro de décision dans un texte
   visible d'emblée. La source d'un indicateur reste obligatoire (CDC 8, règle
   5 de `CLAUDE.md`) et consultable sous « D'où vient ce chiffre ? » ; elle
   n'est jamais retirée.
3. Une fiche papier se nomme en entier, son code entre parenthèses.
4. Les erreurs passent par `src/lib/erreurs.ts` : phrase du métier, détail
   technique replié, jamais perdu ; un refus de droit (42501) le dit toujours.
5. Chaque écran quotidien porte, sous son titre, « À quoi sert cet écran » et,
   quand elle est évidente, « Prochaine étape » (`src/lib/aideEcrans.ts`) ; pas
   de fenêtre ni de tutoriel.
6. Le comptage `vocabulaire.mjs` (familles visibles d'emblée) sert de cliquet
   aux lots suivants : il ne remonte pas.

Points pour le propriétaire : valider les mots du métier avec les équipes de
KOGON (glossaire, § 2) ; trancher l'étiquette « SIMULATED » (§ 7).
