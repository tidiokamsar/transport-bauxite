# Plan directeur de transformation SIGTB

Dossier produit les 2026-11-22 et 2026-11-23 a la demande du proprietaire. Commencer par `36_SYNTHESE_DECISIONS_STRATEGIQUES.md`.

| Groupe | Documents |
|---|---|
| Cadrage | 00 Cadre de la mission ; PROGRESS ; DECISIONS ; HYPOTHESES_ET_POINTS_A_CONFIRMER ; CORRECTIONS_URGENTES |
| Audit et recherche | 01 Audit complet ; 02 Cartographie ; 03 Benchmark international ; 04 Analyse des ecarts ; 05 Processus metier ; 06 RACI ; 07 Problemes et risques |
| Conception fonctionnelle | 08 Modele fonctionnel cible ; 09 Fonctionnalites ; 10 Fiches et documents ; 11 Rapports ; 12 Tableaux de bord et KPI ; 13 Matrice CRUD ; 14 Workflows ; 15 Controle de gestion ; 16 Experience par profil |
| Design et applications | 17 Audit UX/UI ; 18 Design system ; 19 Navigation ; 20 Pages et routes ; 21 Responsive ; 22 PWA ; 23 Android ; 24 Maquettes (et `prototypes/`) ; 25 Performance |
| Architecture technique | 26 Architecture ; 27 Modele de donnees ; 28 API et integrations ; 29 GPS et cartographie ; 30 Telematique ; 31 Securite ; 32 Qualite et tests |
| Controle et preuves | CONTROLE_CONFORMITE ; `preuves/` (journal des controles executes) |
| Transformation | `lots/` (tickets par lot T0 a T7) ; 33 Plan de refactorisation ; 34 Matrice de couverture ; 35 Migration et deploiement ; 36 Synthese |

```mermaid
flowchart LR
  T0[T0 Fondations] --> T1[T1 Une porte par donnee]
  T0 --> T2[T2 Ecritures serveur et performance]
  T1 --> T3[T3 Validations et facture]
  T2 --> T4[T4 Routes, pages, design]
  T3 --> T5[T5 Couts et pilotage]
  T4 --> T6[T6 Mobilite]
  T6 --> T7[T7 Telematique et intelligence sur declencheur]
```
