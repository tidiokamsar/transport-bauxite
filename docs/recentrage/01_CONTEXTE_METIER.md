# 01 — Contexte métier

Chaque fait cite la décision du registre qui l'établit. Ne pas les contredire.

## Acteurs

| Acteur | Rôle | Référence |
| --- | --- | --- |
| Kogon Mining SARL | Exploitant du transport de bauxite | D-027 |
| CBG | Client facturé ; pèse la bauxite ; livre le carburant | D-027, D-034, D-037 |
| Neemba | Loueur des bennes, chargeuses et pelle ; assure la maintenance | D-022, D-027 |
| Mine de Sangaredi, préfecture de Boké | Site d'exploitation (pas Nimba) | D-199 |

## Ressources

- Bennes (semi-remorques) louées à Neemba ; 2 chargeuses Caterpillar et 1 pelle (D-011,
  D-022). Le nombre réel de bennes est à lire en base, jamais supposé.
- Chauffeurs : personnes référencées, **jamais utilisateurs** de l'application (D1).
- Agents : pointeurs, peseurs, pompistes, agents HSE, chefs de poste, maintenance,
  pneus, superviseurs ; chacun avec son compte, rôles cumulables (D1).
- Citerne mobile et cuves de carburant (D-041).

## Cycle de production

1. **Préparation du shift** à la base vie : présence, HSEC 1 (aptitude du chauffeur),
   HSEC 2 (inspection de l'engin), affectation.
2. **Sortie** de la base vie, pointée par scan.
3. **Rotations**, enchaînées sans retour à la base vie : arrivée en zone de chargement,
   départ chargé, transport, arrivée au dépôt CBG, pesée par CBG, déchargement.
4. **Retour** physique de chaque camion à la base vie en fin de shift, pointé camion
   par camion (D5).
5. **Clôture** du shift et passation au suivant.

Shifts A, B et C ; le shift C traverse minuit (de 21 h à 5 h dans la discussion avec le
client, à confirmer en base). Un shift est identifié par son instance, pas par sa date.

## Pesée et tonnage

- CBG pèse **au dépôt de destination** et fournit le ticket. KOGON ne pèse pas
  (D-037, D-081, D-142).
- Le net CBG fait foi pour le rapprochement et la facturation (D-096). Le net SIGTB
  (brut CBG moins la tare SIGTB figée pour la rotation) est un contrôle (D-151, D-155).
- Cinq tonnages distincts : déclaré, net CBG, rapproché, admissible, facturé.

## Argent

| Flux | Unité | Nature | Référence |
| --- | --- | --- | --- |
| CBG → KOGON | Tonne admissible (net CBG) | **Revenu** | D-029, D-096 |
| Neemba → KOGON, bennes | Kilomètre parcouru | **Coût** | D-033 |
| Neemba → KOGON, chargeuses et pelle | Heure pointée | **Coût** | D-033 |
| Carburant livré par CBG | Litre, prix saisi à chaque livraison | **Coût** | D-034, D-238 |
| Pneus | Coût réel | **Coût** à la charge de KOGON | D-022 |

Unités et tarifs paramétrables engin par engin, jamais codés en dur (D-013, D-033). Une
distance GPS n'est jamais un kilométrage facturable.

## Carburant

Livraison CBG (certificat, quantité, prix) → réception (jauges avant et après, volume
accepté, validation par une autre personne) → transfert vers la citerne → distribution
par la citerne aux bennes sur des aires autorisées par le HSE (D7) → rapprochement du
stock de la citerne à chaque retour. Valorisation au coût moyen pondéré (D-237). Une
distribution n'est jamais une seconde dépense.

## Maintenance

Les immobilisations des engins loués sont déclarées, imputées (loueur, exploitant, à
déterminer ; à compléter par CBG et partagée) et clôturées par fonctions serveur. Une
immobilisation retire l'engin du Dispatch (D-025).

## Sécurité (HSE)

- HSEC 1 : alcoolémie obligatoire à chaque shift ; non réalisée = inapte. Le test de
  stupéfiants a ses propres statuts.
- HSEC 2 : un défaut critique bloque l'engin jusqu'à sa remise en service validée.
- Un blocage HSE ou une immobilisation empêche toute affectation, quel que soit
  l'objectif de tonnage.
- Le détail de santé n'est visible que du HSE ; le Dispatch voit apte ou inapte.
