# SIGTB 2.0 - Documents des fiches (D-131)

Chaine documentaire des fiches terrain : modeles, generation, impression,
visas et signatures, cachets, retour du document signe, controle, archivage
et reimpression. Le document est une **photographie autorisee** des donnees
metier ; il ne les remplace jamais.

## 1. Composants

| Objet | Role |
|---|---|
| `documents` (etendue) | Registre unique. `document_number` = reference `DOC-AAAA-NNNNN`, `document_type` = modele, `reference_type`/`reference_id` = objet metier, plus modele, famille, module, site, fiche, statut, orientation, donnees figees, empreintes, original. |
| `documents_modeles` | 12 modeles : 10 familles de fiches deployees (FR, FP, FC, FIMM, FRET, FM, FSEC, FACC, FINC, FENV) + ETAT-CBG et RAPPORT-PROD. |
| `documents_circuits` | Etapes ordonnees : visa exploitation, puis signature directeur avec cachet pour les documents officiels. |
| `documents_signatures` | Visa, signature, refus, retour correction ; type de preuve explicite ; append-only. |
| `documents_journal` | Journal des actions (generation, signature, retour, controle, archivage, reimpression) ; append-only. |
| `documents_cachets` | Cachets habilites : responsable, types autorises, periode de validite, empreinte. |
| `documents_cachets_utilisation` | Traces d'utilisation, immuables. |
| `documents_numerotation` | Compteur annuel unique (serie `DOC`). |
| `pieces_jointes` | Type `document` ajoute : depot du PDF signe ou de la photo. |

## 2. Fonctions serveur

- `generer_document(modele, fiche, objet_type, objet_id, motif)` : verifie le
  droit de lecture du module et le perimetre, fige les donnees reelles
  (societe, fiche ou voyage), attribue la reference et l'empreinte SHA-256.
- `document_payload(document)` : contenu lisible pour l'impression (modele,
  donnees, circuit, signatures, pieces, empreintes).
- `signer_document(document, action, type_preuve, motif, cachet)` : ordre du
  circuit, role attendu, separation des taches (l'auteur d'une signature
  n'est pas le generateur, sauf administrateur), cachet obligatoire, refus
  motive. Le document passe a `signe` quand toutes les etapes obligatoires
  sont faites.
- `rattacher_document_signe(document, piece, motif)` : associe le document
  papier signe depose dans les pieces jointes.
- `controler_document_retourne(document, conforme, motif)` : controle du
  retour ; un refus renvoie en correction avec motif.
- `archiver_document(document, motif)` : uniquement apres signature, et
  apres controle conforme si le document est revenu signe.
- `reimprimer_document(document, motif)` : nouvelle reference, lien vers
  l'original, motif obligatoire.
- `enregistrer_cachet` / `retirer_cachet` : administrateur seulement.

## 3. Parcours

1. Fiche terrain ouverte depuis son module : onglet **Documents**.
2. **Generer** le document correspondant au type de fiche.
3. **Aperçu / imprimer** : rendu A4 (portrait ou paysage), en-tete KOGON,
   zones de visa, signature et cachet, reference et empreinte en pied.
4. Circuits : visa exploitation, puis signature directeur (cachet requis
   pour les documents officiels).
5. Document signe sur papier : depot du PDF ou de la photo dans les pieces
   du document, puis **Rattacher le document signe**.
6. **Controle conforme** ou refus motive.
7. **Archiver**. Une reimpression cree une copie identifiee.

## 4. Securite

- Lecture : droit de lecture du module et perimetre du site.
- Ecriture : fonctions serveur seulement ; aucun INSERT/UPDATE/DELETE direct.
- Signatures, journal et utilisation des cachets : immuables (trigger).
- Un cachet est lie a un responsable habilite, des types de documents et une
  periode ; son usage est trace.
- Les types de preuve distinguent clairement le papier, l'image de signature,
  le visa interne et la signature electronique ; aucun n'est presente comme
  juridiquement qualifie sans prestataire agree.

## 5. Limites assumees

- Pas de PDF binaire produit cote serveur : le rendu A4 est imprime ou
  exporte en PDF par le navigateur. Les donnees, la reference et l'empreinte
  sont cote serveur.
- Pas de prestataire de signature electronique qualifiee ni de cachet
  electronique certifie dans cette tranche.
- Application mobile hors tranche : les fiches terrain offline (D-103)
  restent le point d'entree ; le depot du document signe se fait depuis le
  web.
- Un document reste lie a une fiche ou a un objet metier ; il ne cree aucune
  donnee metier nouvelle.
