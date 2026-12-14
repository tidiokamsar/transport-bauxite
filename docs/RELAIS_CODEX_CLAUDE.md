# Relais Codex et Claude Code

## Référence vérifiée le 14 décembre 2026

Dépôt https://github.com/tidiokamsar/transport-bauxite, branche codex/forms-engine. Dernier commit Codex vérifié par git ls-remote avant cette passation, cf29ed2a7575215328aa7942bdbfda090fb56d10. Dernier commit attribuable à Claude vérifié sur GitHub, attribution non établie. La branche main observée est d42ed11f95968a116ece1c4927394cbe69e6bca7.

## Documents de référence

Conserver les sources existantes suivantes et leurs noms.

| Besoin | Document existant |
|---|---|
| Registre des chantiers | recentrage/REGISTRE_MANDAT_SIGTB.md |
| Backlog et feuille de route | SIGTB_MASTER_EXECUTION_PLAN.md et recentrage/PLAN_DE_CONTINUITE.md |
| Architecture | SIGTB_2.0_ARCHITECTURE.md et SIGTB_ARCHITECTURE_TARGET.md |
| Intégrations | SIGTB_MODULE_COVERAGE_MATRIX.md |
| Décisions | SIGTB_2.0_DECISIONS.md |
| Notes de livraison | SIGTB_RELEASE_NOTES.md |
| Preuves actuelles et dépendances | recentrage/REGISTRE_MANDAT_SIGTB.md, sections de qualification locale |

Le dictionnaire de données consolidé, la couverture exhaustive des preuves et le registre complet des dépendances restent à qualifier. Les migrations et les tests SQL constituent les sources techniques actuelles.

## Travaux disponibles sur GitHub

Les commits 82fb8c0 et 77482ab et leurs prédécesseurs sont publiés. Ils comprennent les écrans de transmission, les protections d’export et les contrôles financiers. Les commits suivants ajoutent les états d’envoi, le diagnostic SMTP et le scénario financier prolongé jusqu’à la préparation du document officiel. Consulter le registre pour les limites précises des essais.

## Travaux locaux à préserver

Au contrôle de passation, les fichiers suivants sont modifiés et attendent leur qualification finale et leur publication. Leur copie de sauvegarde se trouve sur le poste Codex dans .codex/sigtb-backup-20261214.

- Android, Photos.kt, PublicationPhoto.kt et PublicationPhotoTest.kt. Conservation de la capture si compression ou empreinte échoue.
- Pilotage, CentrePilotageView.tsx, pilotage.ts et pilotage.test.ts. Traitement des données incomplètes.
- Exports, exports.ts et exports.test.ts. Qualification supplémentaire des formats.
- e2e/facturation.spec.ts. Parcours de remise au serveur, réussi sur Chromium avec API simulée.

Ces fichiers sont réservés à la reprise Codex jusqu’à publication ou transfert explicite. Claude peut prendre les chantiers indépendants dans le registre. Toute attribution doit préciser les fichiers et le lot dans ce document avant modification concurrente.

## Qualification et reprise

Le précédent contrôle TypeScript était vert. Les vingt parcours Chromium financiers et validations ont réussi en deux exécutions après correction de trois assertions. Une nouvelle exécution complète indépendante a été interrompue par la limite d’usage des agents. Le scénario ajouté de remise au serveur a réussi. Les résultats serveur et leurs transactions annulées figurent au registre.

Prochaine mission prioritaire, qualifier les changements locaux, les commiter par lot et les pousser. Puis intégrer les cinq commits supplémentaires de main dans une branche contrôlée et rejouer les suites pertinentes. La recette distante, le relais SMTP réel et la tablette restent des dépendances ouvertes. Les tests SMTP utilisent un relais local. L’activation et le déploiement restent soumis à autorisation.

Avant chaque publication, récupérer origin, vérifier l’ascendance de la branche distante et publier sans force. Vérifier le SHA publié avec git ls-remote. En présence de modifications locales, préserver leurs fichiers avant toute intégration. Un environnement de reprise doit vérifier chaque SHA annoncé et consulter le registre avant d’attribuer les lots.
