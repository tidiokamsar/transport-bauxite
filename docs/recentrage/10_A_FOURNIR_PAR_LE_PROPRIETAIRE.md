# 10 — À fournir par le propriétaire

Aucun de ces éléments ne bloque le travail des lots. Claude construit le paramétrage,
les écrans, les imports et les guides pour que le propriétaire n'ait plus qu'à saisir.

- [ ] Les 7 fiches PDF du client, dans `docs/fiches-client/`.
- [ ] GPS embarqués : marque et modèle des traceurs, IMEI, plateforme de suivi, accès
      API ou Webhook, fréquence d'envoi, historique disponible, titulaire du compte
      (KOGON ou Neemba).
      Réponse du propriétaire (2026-12-08) : les boîtiers déjà posés sur les camions
      sont suivis par la plateforme d'un fournisseur. SIGTB sait déjà recevoir les
      positions par une passerelle Traccar (R5, D-282). À fournir :
      - nom et contact du fournisseur ;
      - compte de consultation ;
      - capacité du fournisseur à renvoyer les positions vers SIGTB (transfert HTTP JSON
        ou protocole compatible Traccar) ou API documentée ;
      - IMEI de chaque boîtier par immatriculation.
      Le raccordement reste une intégration externe, activée seulement avec l'accord
      écrit du propriétaire. Les clés ne passent jamais par git.
      Précision du propriétaire (2026-12-08, relayée par la session sœur) : les
      boîtiers sont gérés par Neemba, loueur des camions. Les informations ci-dessus
      sont donc à demander à Neemba (ou à son fournisseur télématique), en plus :
      - la fréquence d'envoi ;
      - la correspondance boîtier-camion ;
      - l'accord écrit de Neemba pour l'accès aux données.
      L'accès relève du déclencheur « intégrations partenaires » (accord du
      partenaire) puis de l'accord du propriétaire. En attendant, aucune position
      continue : la tablette n'en collecte plus (D-265) et les écrans affichent
      « sans position ».
- [ ] Accès à l'API AEMP / ISO 15143-3 des engins Caterpillar, si Neemba le permet.
- [ ] Liste des aires de ravitaillement autorisées, validée par le responsable HSE.
- [ ] Liste des agents réels, avec leurs rôles et leur site, pour créer les comptes.
- [ ] Tarifs réels : CBG par tonne, Neemba par km et par heure, avec justificatifs.
- [ ] Barèmes des cuves de carburant, s'ils existent.
- [ ] Date de la purge de la démonstration et de la première saisie réelle.
- [ ] Accord pour supprimer les branches distantes déjà fusionnées (liste fournie en R0).
- [ ] Accord pour chaque déploiement en production (procédure fournie par Claude).
- [ ] Signature du PV de recette J1 par les acteurs métier, après la journée réelle.
