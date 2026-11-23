# 35. Plan de migration et de deploiement

## 1. Regles de bascule

- La production ne contient plus de donnees d'exemple (D-190). Des la premiere saisie reelle, **tout deploiement est soumis a l'accord du proprietaire**, par version regroupee avec notes de version (bloc 1, section 4).
- Chaque lot : branche dediee, PR, CI locale verte, revue independante pour tout lot touchant RLS, SECURITY DEFINER, argent ou migration (KD-02), rejeu complet des migrations et pgTAP en conteneur jetable, parcours J1 (et J2 des T5) rejoue contre une vraie base.
- Migrations additives et idempotentes, horodatees au-dela du maximum present (TD-10, C-05). Aucune suppression : les tables mortes passent en `archive_bolt` (reversible).

## 2. Sequence de deploiement

```mermaid
flowchart LR
  A[Branche du lot] --> B[CI locale + rejeu + pgTAP]
  B --> C[Revue independante si RLS, argent, migration]
  C --> D[PR fusionnee]
  D --> E{Donnees reelles en base ?}
  E -- non --> F[Deploiement autonome D-069]
  E -- oui --> G[Version regroupee + notes + accord du proprietaire]
  G --> H[Instance de recette si disponible]
  H --> F2[Deploiement production]
  F --> I[Controles apres deploiement]
  F2 --> I
  I --> J[Sauvegarde + restauration testee + journal VPS]
```

Procedure technique inchangee : `docs/SIGTB_DEPLOYMENT_RUNBOOK.md` et `docs/SIGTB_2.0_HEBERGEMENT_VPS.md` section 6 (sauvegarde verifiee, `appliquer-migrations.sh --tests`, release precedente conservee, REST 401 sans cle, base non redemarree, restauration IDENTIQUE).

## 3. Migration par lot

| Lot | Nature | Donnees touchees | Retour arriere |
|---|---|---|---|
| T0 | Droits, garde de separation, lecture GPS, retrait paie du menu | Aucune | `GRANT` inverse ; definition precedente de la fonction |
| T1 | Fonctions de tonnage et de tarif redefinies ; portes de saisie fermees cote ecran | Aucune ecrasee ; recalcul a la lecture | Reappliquer la definition precedente |
| T2 | Nouvelles fonctions d'ecriture ; retrait ulterieur des politiques d'ecriture directe | Aucune | Restaurer les politiques (migration inverse) |
| T3 | Vue de statut de rotation ; extension de `mes_validations` | Aucune | `DROP VIEW` de la nouvelle vue seulement |
| T4 | Frontend seul (routes, pages, design) | Aucune | Release precedente conservee (lien symbolique) |
| T5 | Classement des causes d'arret, imputation | Nouvelles colonnes nullables | Colonnes ignorees |
| T6 | PWA et APK | Files locales des appareils | Version precedente de l'APK et du service worker |
| T7 | Ingestion telematique | Nouvelles tables | Desactivation de l'appareil |

## 4. Conduite du changement

- Notes de version par lot (`docs/SIGTB_RELEASE_NOTES.md`), guides de role mis a jour (`docs/guides/`).
- Changement de chiffres (T1) annonce avant deploiement : la nouvelle formule de tonnage et la ventilation des tarifs.
- Formation par role sur les nouvelles routes (T4) et sur la tablette (T6).
