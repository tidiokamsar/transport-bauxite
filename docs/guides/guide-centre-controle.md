# Guide du centre de contrôle : traitement des dossiers

Public : chef d'exploitation (`operations_manager`, centre de contrôle), Directeur Général (`director`, escalades), chef de parc (`fleet_manager`), chef de maintenance, administrateur (règles). État décrit : `origin/main` `2434ff5` (2026-11-22), décisions D-068, D-159, D-160, D-161. Rédigé à partir de `src/components/Decisions/CentreDecisionsView.tsx` et `ReglesControle.tsx`. Spécification : `docs/SIGTB_CONTROL_CENTER_SPEC.md`. Décision : D-166.

## 1. Où et quoi

Menu **Centre des décisions** (`#/alerts`). Une seule file : un dossier par événement terrain à traiter (déclaration de la tablette, détection GPS, indice géographique) ou par alerte. Filtres : Traitement (En cours, Clos ou rejetés), Priorité, État, Délai dépassé, Affectés à moi, Origine (Événement terrain, Alerte).

## 2. Priorités et délais (décision du propriétaire, D-161)

| Priorité | Délai de prise en charge | Sans prise en charge | Validation par une autre personne | Courriel |
|---|---|---|---|---|
| Critique | 15 min | Rappel à l'échéance, escalade au Directeur Général après le même délai | Requise | Oui |
| Élevée | 30 min | Idem | Requise | Oui |
| Moyenne | 60 min | Idem | Non : clôture directe | Non (application) |
| Information | Sans délai | - | Non | Non |

Une gravité déclarée n'est jamais abaissée par une règle.

## 3. Cycle d'un dossier

`à qualifier` → **Qualifier** → `ouvert` → **Acquitter** (prise en charge : les rappels s'arrêtent) → **Affecter** (à une personne ou à un rôle, un seul des deux ; le motif sert de consigne) → **Démarrer l'intervention** → **Résoudre** → `résolu, à valider` → **Valider et clôturer** par une autre personne habilitée, ou **Refuser la résolution** (le dossier revient en intervention).

Autres gestes : **Rejeter** (faux événement), **Marquer doublon**, **Changer la priorité**, **Clore sans action**. Rejeter, refuser et clore sans action exigent un motif de 5 caractères au moins ; tout est conservé au journal, rien n'est supprimé.

## 4. Actions métier depuis le dossier

| Action | Effet | Fonction existante |
|---|---|---|
| Déclarer une immobilisation | Immobilisation du camion du dossier, rattachée | `declarer_immobilisation` |
| Déclarer un incident HSE | Incident HSE, rattaché ; camion, chauffeur, voyage et site repris | `declarer_incident` |
| Demander une intervention au loueur | Sur la dernière immobilisation déclarée depuis le dossier | `demander_intervention_loueur` |
| Rattacher à un voyage | Lien dossier, voyage | - |

Le système ne déclare rien seul : chaque action est une décision humaine.

## 5. Fiche du dossier

Chronologie, carte commune (position visible seulement pour l'exploitation, la direction et l'administrateur, D-151 ; sinon « Position non visible avec vos droits »), photos de la tablette, objets liés (immobilisation, incident, intervention, voyage), relances (rappel, escalade).

## 6. Règles et notifications (administrateur)

Bouton **Règles et notifications** (`#/alerts/regles`) : liste, création, modification, réactivation, désactivation motivée des règles (type, source, conditions, seuil, durée, périmètre, priorité, destinataires par rôle, délai, escalade). Chaque changement est journalisé avec son motif.

Courriels : envoyés aux comptes actifs des rôles concernés pour les dossiers critiques, élevés et les escalades, avec le lien du dossier et sans position. L'envoi dépend de la tâche `envoyer-courriels.sh` sur le serveur (`docs/SIGTB_DEPLOYMENT_RUNBOOK.md` section 6). Les rappels et escalades hors écran dépendent de la tâche `verifier_delais_controle` ; sans elle, ils ne sont recalculés qu'à l'ouverture de l'écran.

## 7. Limites connues

- SMS (payant, arrêt de D-069) et notification push Android (service externe) non activables.
- Aucun incident réel traité à ce jour : le critère de sortie du lot 9 (« traitement complet d'un incident réel ») reste à atteindre au pilote.
