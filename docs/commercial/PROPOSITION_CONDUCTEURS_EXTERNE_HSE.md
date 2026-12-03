# SIGTB — Proposition « Conducteurs sous-traités » (HSE, contrôle avant départ, rotations)

Proposition du 2026-12-03, suite au besoin client : *« je ne gère pas les chauffeurs, il faut qu'on gère les HSE, le contrôle avant départ et les rotations chauffeur-camion »*.

## 1. Analyse (code vérifié)

### Ce qui rebute le client : la fiche « chauffeur » actuelle est une fiche de SALARIÉ
La création d'un conducteur exige aujourd'hui **18 champs RH** (`creer_chauffeur`, migration 20261211120000) :
employee_id, hire_date, birth_date, contract_type, **base_salary**, address, email, emergency_contact_name/phone, notes...

C'est une fiche de gestion du personnel — inadaptée à un client qui emploie ses conducteurs **par l'intermédiaire d'un tiers** (sous-traitant, agence, coopérative) ou qui n'en veut pas dans son système.

### Ce que SIGTB exige quand même (et que le client ne peut pas esquiver — c'est sa protection HSE)
| Besoin du client | Ce que SIGTB fait déjà | Garde serveur |
|---|---|---|
| Rotation chauffeur-camion | Voyage affecté à un camion **et** un conducteur (`trips.driver_id`) | Chauffeur existant, permis valide à la date du voyage (`garde_habilitations_voyage`) |
| Contrôle avant départ | Points de contrôle par type d'engin (D-217), faits par la tablette du conducteur ou le bureau | Le contrôle est rattaché au camion, daté de la capture ; départ refusé sans contrôle conforme du jour |
| HSE | Incidents, prévention (inspections, EPI, habilitations), matrice `habilitations_requises` | Habilitations chauffeurs bloquantes à l'affectation (visite médicale, formation sécurité, habilitation engin — D-063) |

**Conclusion de l'analyse** : le client n'a pas besoin de la fiche RH salariée ; il a besoin du **conducteur comme acteur de sécurité** : identité, permis valide, visite médicale, formation, employeur déclaré. Ces données sont indispensables — en cas d'accident, l'employeur donneur d'ordre doit prouver que le conducteur était qualifié. Un système qui laisserait tourner un camion sans conducteur qualifié tracé serait une faiblesse HSE, pas une flexibilité.

## 2. Proposition : le « Conducteur externe » (fiche allégée)

Nouvelle nature de conducteur, `type_conducteur = 'externe'`, à côté du mode actuel ('interne', inchangé pour KOGON) :

**Fiche allégée — 7 champs obligatoires :**
1. Nom complet ;
2. Téléphone ;
3. Permis (numéro, catégorie, échéance) ;
4. Visite médicale (échéance) ;
5. Formation sécurité (échéance) ;
6. **Employeur déclaré** (le sous-traitant : nom + contact) ;
7. Site.

**Ce qui disparaît pour un externe** : employee_id, date d'embauche, date de naissance, type de contrat, salaire de base, adresse, contacts d'urgence, notes RH. Les écrans RH (Employés, Présences) ne les concernent pas et restent invisibles (leur rôle n'active pas hr).

**Ce qui reste bloquant (non négociable HSE)** :
- Permis expiré, visite médicale expirée ou formation manquante ⇒ affectation refusée (garde existant) — l'habilitation peut être documentée par une pièce fournie par le sous-traitant ;
- Contrôle avant depart du jour conforme ⇒ sinon départ refusé (garde existant) ;
- Suspension/révocation d'un conducteur externe : mêmes actions motivées que les internes.

**Écrans** : le formulaire Chauffeurs gagne un sélecteur « Interne / Externe » (les champs RH se masquent) ; la liste affiche la nature ; les fiches imprimables restent complètes côté sécurité (identité, permis, visite, formation, employeur).

## 3. Effort et déploiement

| Élément | Effort |
|---|---|
| Migration : colonne `type_conducteur` + champ `employeur` + validation conditionnelle des champs RH (fiche allégée), idempotente | 2 h |
| Écran FormulaireChauffeur : sélecteur interne/externe, champs conditionnels | 3 h |
| Garde affectation : inchangé (déjà conforme HSE) | 0 |
| Tests pgTAP (fiche externe acceptée, RH conditionnels, gardes inchangés) + vitest écran | 3 h |
| Déploiement production (procédure standard) | 1 h |
| **Total** | **≈ 1 journée** |

## 4. Offre commerciale associée

| Client | Formule | Contenu |
|---|---|---|
| Le prospect « sans chauffeurs » | **ESSENTIAL HSE** — 225 USD/mois (grille validée) | ESSENTIAL (planning, trips, vehicles, reports, dashboard) + HSE (incidents, prévention) + conducteurs en mode externe + contrôle avant départ |
| Client avec conducteurs salariés | ESSENTIAL standard | conducteurs en fiche complète interne |
| Les deux, plus tard | Option « gestion RH conducteurs » | fiche interne complète (embauche, salaire, contacts d'urgence) |

Pitch à tenir devant le client : *« SIGTB ne gère pas vos employés — il protège votre responsabilité : qui conduisait quel camion, s'il était qualifié et médicalement apte, si le camion a été contrôlé avant de partir, et ce qui s'est passé en HSE. Vos conducteurs, même sous-traités, sont tracés en trois minutes. »*

## 5. Décision attendue du propriétaire

- ☐ Valider le principe du conducteur externe (fiche allégée, gardes HSE inchangées) ;
- ☐ Valider les champs obligatoires retenus (7 champs ci-dessus) ;
- ☐ Valider l'offre « ESSENTIAL HSE » à 225 USD/mois.

Dès validation : développement ≈ 1 journée, tests, déploiement production selon la procédure standard.
