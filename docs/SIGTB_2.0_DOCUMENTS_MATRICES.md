# SIGTB 2.0 - Matrices des documents (D-131/D-132)

## 1. Fiches par famille documentaire

| Famille | Code fiche | Modele documentaire | Module proprietaire | Orientation |
|---|---|---|---|---|
| Collecte terrain | FR | FR - Rotations camion | trips | paysage |
| Collecte terrain | FP | FP - Pointage des engins | maintenance | portrait |
| Collecte terrain | FC | FC - Distribution de carburant | fuel | portrait |
| Collecte terrain | FIMM | FIMM - Immobilisation | maintenance | portrait |
| Collecte terrain | FRET | FRET - Retour atelier | maintenance | portrait |
| Collecte terrain | FM | FM - Intervention loueur | maintenance | portrait |
| Collecte terrain | FSEC | FSEC - Constat securite | reports | portrait |
| Collecte terrain | FACC | FACC - Accident | reports | portrait |
| Collecte terrain | FINC | FINC - Incident | reports | portrait |
| Collecte terrain | FENV | FENV - Environnement | reports | portrait |
| Controle et validation | - | CONTROLE-PESEE - Controle de pesee | trips | paysage |
| Document officiel | - | ETAT-CBG - Etat des tickets CBG | trips | paysage |
| Document officiel | - | RAPPORT-PROD - Rapport de production | reports | portrait |
| Collecte terrain | FAV | FAV - Controle avant depart | vehicles | portrait |
| Collecte terrain | FCB-L | FCB-L - Livraison carburant CBG | fuel | portrait |
| Collecte terrain | FCBG | FCBG - Collecte tickets CBG | trips | portrait |
| Collecte terrain | FCS | FCS - Cloture de poste | planning | portrait |
| Collecte terrain | FDEM | FDEM - Demande d'approvisionnement | purchases | portrait |
| Collecte terrain | FINV | FINV - Inventaire | stock | portrait |
| Collecte terrain | FKM | FKM - Releve kilometrique | trips | portrait |
| Collecte terrain | FPN | FPN - Intervention pneumatique | maintenance | portrait |
| Collecte terrain | FRE | FRE - Entree magasin | stock | portrait |
| Collecte terrain | FST | FST - Sortie magasin | stock | portrait |
| Collecte terrain | FTR | FTR - Transfert inter-magasins | stock | portrait |

## 2. Circuits de signature

| Modele | Etape | Role requis | Type | Cachet | Cachet physique |
|---|---|---|---|---|---|
| Familles de collecte | 1 | operations_manager | visa | non | non |
| CONTROLE-PESEE | 1 | operations_manager | visa | non | non |
| ETAT-CBG | 1 | operations_manager | visa | non | oui |
| ETAT-CBG | 2 | director | signature | oui | oui |
| RAPPORT-PROD | 1 | operations_manager | visa | non | oui |
| RAPPORT-PROD | 2 | director | signature | oui | oui |

## 3. Actions par etat

| Etat | Actions possibles |
|---|---|
| genere | imprimer, viser, signer, refuser, retour correction, reimprimer |
| en_signature | viser, signer, refuser, retour correction |
| signe | rattacher le document signe, archiver (collecte), reimprimer |
| retourne | controler conforme ou refuser, archiver si conforme |
| a_corriger | regenerer un document corrige |
| archive | consulter, reimprimer une copie identifiee |

## 4. Regles

- Un document officiel exige le retour du document signe et cachete, puis un
  controle conforme, avant archivage.
- Une delegation de signature couvre un role jusqu'a sa date de fin ; elle
  est creee et retiree par l'administrateur, avec motif.
- Les impressions et telechargements sont journalises.
- Aucune donnee metier n'est creee ou modifiee par un document.
