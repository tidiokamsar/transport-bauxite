# 14. Workflows et circuits de validation

Groupe C. Chaque circuit cite sa decision et ses fonctions. Codes d'acteurs : document 06. Aucun delai n'est invente : « a fixer » signifie qu'aucune decision ne le fixe.

## 1. Principes de validation consignes

| Principe | Source | Mecanisme serveur |
|---|---|---|
| Rien ne compte avant validation par une autre personne | D-138 point 6, D-144 | `valider_fiche` + `separation_violee` ; la saisie range, la validation applique |
| Le systeme recommande, l'humain decide | CDC 11.5, regle 4 | recommandations et simulations sans ecriture metier (D-163, D-165) |
| Correction par evenement trace, jamais reecriture | regle 4, D-037 | rectifications, contre-mouvements, versions, avoirs |
| Separation des taches | D-082 (regles R1, R1b) | `separation_violee` : l'auteur n'approuve pas son acte, le delegue n'approuve ni son acte ni celui de son delegant |
| Aucun contournement administrateur a la signature | D-137 point 8 | `signer_document` : role ou delegation, droit de lecture du module, site |
| Signature des factures reservee au DG | D-029, D-082 (2) | `avancer_facture` lit le role `director`, pas l'approbation deleguee |
| Garde MFA (si `mfa_exige`) | D-040 | `garde_aal2` : droits, rectification de ticket, signature de facture, signature des documents officiels |

## 2. Fiches en quatre gestes

Sources : D-138 (socle, pilote FR), D-140 (FC), D-143 (FRET), D-145 (FCBG), D-170 a D-180 (moteur generique, lots), D-144 (catalogue 24 fiches, T = terrain, D = double controle).

```mermaid
stateDiagram-v2
  [*] --> imprimee: imprimer_fiche (numero, code-barres, impression tracee)
  imprimee --> saisie: saisie (numero tape ou scanne, scan joint)
  saisie --> a_corriger: renvoyer_fiche_correction (motif)
  a_corriger --> saisie: nouvelle saisie
  saisie --> validee: valider_fiche (autre personne) -> application metier
  imprimee --> annulee: annuler_fiche (motif)
  saisie --> annulee
  validee --> [*]
```

| Etape | Qui (06) | Controle serveur | Delai |
|---|---|---|---|
| Imprimer (vierge numerotee ou preremplie depuis l'objet) | chef de poste, chef de module | une feuille = une fiche ; reimpression = copie identifiee meme numero | a fixer |
| Remplir sur papier, viser | terrain (CHF, pompiste, magasinier, mecanicien), visa chef de poste | - | dans le poste (HYPOTHESE) |
| Saisir avec scan | agent de saisie (droit d'ecriture) | ecarts listes (`fiche_*_ecarts_socle`), jamais corriges | a fixer |
| Valider | autre personne du module | `separation_violee` ; application par les fonctions metier | a fixer |

Fiches D (double controle) : la validation exige en plus la signature de la seconde partie sur le papier (exemple FRET : technicien Neemba et chef de maintenance ; FCL : livreur et pompiste). Le serveur controle la presence des signatures declarees a la saisie (case cochee), pas leur authenticite.

Constat : les seize etats techniques de D-089 restent en base ; l'ecran montre cinq etats (D-138 (1)). Les fiches a valider n'apparaissent pas dans `mes_validations` (section 9).

## 3. Documents : collecte, controle, officiel

Source : D-137 (circuits initiaux confirmes), D-141 (cachets), D-144 (officiels), D-175, D-177.

| Famille | Circuit initial | Cachet | Retour papier |
|---|---|---|---|
| Collecte | visa du chef du module | aucun ou electronique interne | selon modele |
| Controle | visa du chef du module | electronique interne du service possible | selon modele |
| Officiel | visa du chef du module, puis signature du DG | physique (DG) | obligatoire avant archivage |

Chef du module (D-137) : trips, planning, reports -> OPS ; vehicles -> FLT ; maintenance -> MNT ; fuel, stock, purchases -> LOG ; invoices -> CPT.

Officiels et leurs circuits (D-144) :

| Document | Circuit |
|---|---|
| Rapport journalier de production | OPS puis DG |
| Etat mensuel de production | OPS puis DG avec cachet |
| Etat de rapprochement CBG | OPS puis DG avec cachet |
| Facture CBG | CPT puis DG avec cachet |
| PV d'inventaire magasin ou cuve | LOG puis CPT |
| Bon de commande, ordre de paiement | LOG, CPT, DG |
| Etat contradictoire Neemba | MNT puis DG |

```mermaid
stateDiagram-v2
  [*] --> genere: generer_document (donnees figees, SHA-256)
  genere --> en_signature
  en_signature --> signe: signer_document (toutes les etapes)
  en_signature --> a_corriger: refus / retour_correction
  a_corriger --> remplace: corriger_document (version -V2)
  signe --> attente_retour: officiel
  attente_retour --> retourne: rattacher_document_signe
  retourne --> controle: controler_document_retourne (autre que celui qui rattache)
  controle --> archive: archiver_document (PDF immuable)
  signe --> archive: sans retour requis
  genere --> annule: annuler_document
  en_signature --> annule
```

Regles : l'auteur ne signe pas ; une personne ne tient pas deux etapes ; nul ne se delegue une signature ; un document signe n'est jamais ecrase ; pas d'archivage avant retour controle (officiel). Delai par etape : parametrable par `definir_circuit_modele`, non saisi.

## 4. Factures clients, avoirs, encaissements

Source : D-029, D-148, D-086, D-175.

```mermaid
stateDiagram-v2
  [*] --> brouillon: generer_facture (reconciliation cloturee)
  brouillon --> a_signer: soumission (CTR)
  a_signer --> signee: avancer_facture (director seul, jamais le preparateur)
  a_signer --> brouillon: refus motive
  signee --> emise: emission (numero FAC-AAAA-NNNN sans trou, echeance = emission + delai du contrat)
  brouillon --> annulee
  emise --> [*]
```

| Etape | Qui | Separation | Delai |
|---|---|---|---|
| Decision des lignes de reconciliation | CTR (approbation `invoices`) | `separation_violee` | a fixer (cloture mensuelle, D-029) |
| Cloture de reconciliation | CTR | - | mensuelle |
| Preparation, soumission | CTR | - | a fixer |
| Signature | DG | preparateur exclu | a fixer |
| Emission | CTR | - | - |
| Document FACT-CBG | CPT (visa), DG (signature, cachet) | auteur exclu | a fixer |
| Avoir | meme circuit que la facture (AV-AAAA-NNNN) | idem | - |
| Encaissement, relance | CPT, CTR | - | relances par niveau (`relancer`) ; une facture sans echeance n'est jamais en retard |

Constat : deux signatures du DG (etat `signee` puis FACT-CBG). PROPOSITION P11-a (document 05) : une seule signature, par le circuit documentaire.

## 5. Rectification de ticket CBG et anomalies de pesee

Source : D-037, D-081, D-145, D-155.

```mermaid
flowchart LR
  A["Ticket original (immuable)"] --> B["rectifier_ticket_pesee_cbg : ancienne et nouvelle valeur, motif, piece"]
  B --> C{"Auteur different de l'auteur initial ? (garde aal2 si mfa_exige)"}
  C -->|non| X["Refus"]
  C -->|oui| D["Ligne rectificative"]
  D --> E{"Reconciliation"}
  E -->|ouverte| F["actualisee, ligne a examiner (anomalie)"]
  E -->|cloturee| G["figee : correction par avoir"]
  H["Ecart de releve / anomalie de pesee"] --> I["decider_ecart_releve_cbg / agir_anomalie_pesee (motif, separation)"]
  I -->|accepte| F
  I -->|litige| J["Reclamation CBG (a produire)"]
```

Annulation d'un releve CBG : droit facturation, autre personne que l'importateur, motif, refusee si une ligne est engagee dans une reconciliation cloturee (D-081). Releve agent KOGON : corrige par `corriger_releve_agent_pesee` (nouveau releve, journal `corrections_pesee`) ; lignes figees a la validation de la FCBG.

## 6. Decisions de dispatch

Source : D-024, D-087, D-163, D-164.

| Decision | Fonction | Motif | Trace |
|---|---|---|---|
| Accepter la recommandation | `affecter_voyage` | non | `decisions_dispatch`, `bilan_recommandations` |
| Modifier | `decider_affectation('modifiee')` | obligatoire | idem |
| Refuser | `decider_affectation('refusee')` | obligatoire | idem |
| Reaffecter | `decider_affectation` sur voyage affecte | obligatoire | `avant` historise |
| En groupe | `affecter_en_groupe` | selon decision | rapport par voyage |
| Derogation tare absente | via controles (D-082, D-095) | obligatoire | journalisee |
| Parametres de recommandation | `definir_parametre_recommandation` | obligatoire | journal |

Aucune seconde validation n'est consignee pour une affectation : la decision est unique, motivee, et controlee par le serveur (refus si contrainte bloquante). Delai : enchainement le jour meme ou le lendemain ; autres delais a fixer.

## 7. Dossiers du centre de controle

Source : D-160, D-161 (valeurs confirmees par le proprietaire).

| Priorite | Delai de prise en charge | Escalade | Cloture | Courriel |
|---|---|---|---|---|
| Critique | 15 min | direction apres 15 min | validation par un tiers | oui |
| Elevee | 30 min | direction apres 30 min | validation par un tiers | oui |
| Moyenne | 60 min | direction apres 60 min | directe | non (escalade : oui) |
| Information | aucun | aucune | directe | non |

Cycle : a_qualifier -> ouvert -> acquitte -> affecte -> en_intervention -> resolu -> cloture ; rejete (motif) ; cloture sans action (motif, aucune action engagee). Relance : `verifier_delais_controle` (rappel niveau 1, escalade niveau 2, une fois chacun) ; tache cron a installer (spec, section 6), sinon declenchee a l'ouverture de l'ecran. Actions metier depuis le dossier : `executer_action_dossier` (immobilisation, incident, intervention loueur, rattachement voyage), toujours sur decision humaine.

## 8. Achats, paiements, carburant, maintenance, postes

| Circuit | Etapes | Separation | Source |
|---|---|---|---|
| Achat | FDEM -> BC brouillon -> soumis -> approuve / rejete -> recu en partie / recu -> solde ; annule avant reception | approbateur != demandeur et != soumetteur (`achats_validation_separee`, exigee si absente) ; delegation d'approbation possible | D-053, D-082 |
| Paiement fournisseur | propose -> approuve / rejete -> execute -> controle a posteriori ; annule avant execution | approbateur != proposant ; controleur != proposant et != executant (`paiements_validation_separee`) | D-055, D-082 |
| Clause contractuelle | calculee -> proposee -> decidee (facturer, renoncer) | renonciation : decideur != auteur du calcul | D-031, D-082 |
| Carburant | saisie -> a_valider -> valide ; fiche de cuve validee = decision (D-180) | `carburant_validation_separee` (exigee si absente) | D-041, D-180 |
| Remise en service | intervention terminee -> remise validee (cloture l'immobilisation) | validateur != saisisseur de la fin | D-049 |
| Cloture de poste | cloture -> valide | validateur != auteur de la cloture | D-048 |
| Distance kilometrique | releves -> distance validee (version) | validateur != auteur des releves (`kilometrage_validation_separee`) | D-043 |
| Tare | proposee (FLT) -> validee (ADM) / retiree | aucune : `valider_tare` (`20261120000000`, relu) n'exige que `is_admin()` et ne compare pas `propose_par` ; un administrateur peut proposer et valider seul. PROPOSITION S-2 : exiger validateur != proposant | D-095 |
| Plan de prevention | brouillon -> signe | signataire != redacteur et contributeurs | D-068, D-082 |

## 9. Separation des taches et delegations

| Regle | Detail | Source |
|---|---|---|
| Delegation d'ecriture ou d'approbation | `deleguer_droit` (niveau ecriture ou approbation) ; seul le titulaire en propre delegue ; jamais l'administration ; jamais a soi ; perimetre inclus | D-082 (1) |
| Approbation deleguee | ne donne pas l'ecriture ; le delegue n'approuve ni son acte ni celui de son delegant | D-082 |
| Signature de document | `deleguer_signature` ; nul ne se delegue une signature | D-137 |
| Signature de facture | non delegable (role director) | D-029, D-082 (2) |
| Reglages de separation | `*_validation_separee` : exigee si absente ; l'administrateur peut la lever (carburant cite par D-041) | D-041, D-043, D-053, D-055 |

Point de vigilance : avec 7 comptes reels (D-190), plusieurs separations exigent deux personnes du meme module (cloture et validation de poste, saisie et validation de FR, proposition et approbation de paiement). PROPOSITION S-1 : tableau des binomes par module avant la premiere saisie reelle. Decision a demander.

## 10. Delais et relances

| Objet | Delai consigne | Relance consignee |
|---|---|---|
| Dossier du centre de controle | 15 / 30 / 60 min (D-161) | rappel puis escalade, courriel selon priorite |
| Intervention Neemba | delai contractuel saisi a la demande (D-049) | retard non evalue sans delai |
| Facture client | echeance = emission + delai du contrat (D-029) | `relancer` par niveaux |
| Echeance de contrat, preavis | dates du contrat | `mes_validations` (Contrats) |
| Action corrective HSE | echeance saisie | `mes_validations` (en retard) |
| Habilitations, documents de vehicule | dates saisies | alertes D-068 si seuils saisis (aucun seuil invente, D-142 (6)) |
| Courriel sortant | reprise 5 min x essai, abandon apres 5, peremption 24 h (D-161) | - |
| Fiches (retour, saisie, validation) | non consigne | aucune : PROPOSITION D-1 |
| Documents (etapes de circuit) | parametrable, non saisi | aucune : PROPOSITION D-1 |
| Reconciliation, rapprochement | mensuel (D-029) ; continu a chaque import (D-145) | aucune |

PROPOSITION D-1 : le proprietaire fixe un delai par famille de fiche et par etape documentaire ; le depassement ouvre un dossier de priorite « moyenne » dans le centre de controle (regle de controle existante, sans nouveau circuit). Decision a demander, avec les valeurs.

## 11. Centre de taches unifie

Le centre de taches est une **vue** des travaux en attente d'une personne ; il ne remplace aucun workflow, ne porte aucune decision et renvoie a la page d'action du module proprietaire.

Existant : `mes_validations()` (D-056, derniere definition `20261203120000_centre_controle.sql`), calculee a la lecture, RLS et separation appliquees. Categories presentes : bons de commande (a approuver, a receptionner), paiements (a approuver, a executer, a controler), carburant (mouvements, inventaires), cloture de poste, remise en service, ecart de releve CBG, facture a signer, actions correctives en retard, plan de prevention, contrats (echeances, clauses), budgets depasses, dossiers du centre de controle (affectes, resolutions a valider).

Categories absentes (relu) et a ajouter (PROPOSITION T-1) :

| Categorie manquante | Source | Condition | Exclusion (separation) |
|---|---|---|---|
| Fiche a valider (toutes familles) | `fiches_terrain` etat a_controler / saisie terminee | droit d'ecriture du module de la fiche | saisisseur |
| Fiche a corriger | `fiches_terrain` a_corriger | auteur de la saisie | - |
| Document a signer | `documents_etapes` etape ouverte | role ou delegation, module, site | auteur, titulaire d'une autre etape |
| Retour papier a controler | `documents` retourne | idem | celui qui a rattache |
| Distance a valider | releves sans `distances_voyage` validee | `contracts` ecriture | auteur des releves |
| Tare a valider | `tare_references` proposee | administrateur | proposant |
| Ligne de reconciliation a decider | `reconciliation_lignes` sans decision avec anomalie | `invoices` approbation | separation D-082 |
| Anomalie de pesee ouverte | `anomalies_pesee` | `trips` ou `invoices` | - |
| Ecart de rotation FER | `ecarts_rotation` a_traiter | `trips` | - |
| Ecart Neemba a notifier | `factures_fournisseur` controlee avec ecart | `contracts` | - |

Decision a demander : etendre `mes_validations` (migration additive, redefinition de la fonction de lecture) avec ces categories, et tenir la regle « une tache = un lien vers la page d'action du module, aucune action dans la boite ».

```mermaid
flowchart LR
  subgraph Sources
    F["Fiches"] --- D["Documents"] --- R["Reconciliation"] --- P["Pesee"] --- A["Achats, paiements"] --- C["Carburant"] --- M["Maintenance"] --- CC["Centre de controle"]
  end
  Sources --> V["mes_validations() : vue calculee, RLS, separation"]
  V --> U["Boite de taches de l'utilisateur"]
  U -->|lien| PA["Page d'action du module proprietaire"]
  PA -->|fonction serveur| Sources
```
