# SIGTB : revue fonctionnelle complète

Date : 2026-11-22 (`date -u`). État lu : branche `main`, commit `367e66b`. Pendant la revue, la reprise du moteur documentaire (D-137, commit `9b23a58`) a été fusionnée ; les constats sur les documents ont été revérifiés contre ce commit et les points qu'elle corrige sont signalés par la mention « D-137 ».
Nature : revue d'expert (exploitation minière et transport), sans aucune modification du code.

Ce document applique le principe décidé par le propriétaire le 2026-11-22 : pas de module « Fiches terrain », chaque fiche vit dans son module, quatre gestes identiques partout (imprimer, remplir à la main, saisir, faire valider par une autre personne), trois niveaux de formalité (fiche de terrain, fiche à double contrôle, document officiel). Il ne rediscute pas ce principe.

Conventions. Le corps du texte est écrit pour un dirigeant. Les preuves techniques sont en fin de section, sous « Preuves ». Tailles : S = quelques heures à un jour, M = deux à quatre jours, L = une semaine ou plus. Aucun chiffre, seuil ni nom réel n'est proposé : ils restent à fournir par le propriétaire (section 8). Les extensions à déclencheur (lecture automatique des tickets, application mobile hors ligne, signature électronique qualifiée, GPS et capteurs, portails partenaires) ne sont citées que sous la mention « plus tard ».

Limite de la revue. Les écrans et les règles serveur ont été lus dans le code. Rien n'a été rejoué sur le serveur de production. Un écran décrit comme « en place » veut dire « présent dans le code et branché sur des règles serveur », pas « validé par un utilisateur ».

---

## 1. Synthèse

### Ce qui est solide et qu'il ne faut pas reconstruire

Le socle de la chaîne de recette est sérieux : cycle du voyage, dispatch avec contrôles, relevés kilométriques, pesée CBG à deux sources et rapprochement, réconciliation mensuelle, facture signée par le Directeur, recouvrement. Côté coûts : registre du carburant (livraison, réception, validation, distribution, inventaire, transfert), registre des stocks, circuit des achats, cycle de vie des pneus, immobilisations et interventions Neemba, contrôle des factures Neemba. Les écritures passent par des règles serveur, rien ne se supprime, tout est journalisé. Le problème n'est pas là. Le problème est dans ce qui a été posé par-dessus : les fiches, le menu et les doubles portes d'entrée.

### Les 10 constats les plus importants

1. **Les fiches ont été construites comme un module à part, avec un cycle de seize états.** Préparer, mettre à imprimer, imprimer, mettre à remettre, remettre à l'agent, utiliser, retourner, mettre à saisir, saisir, terminer, soumettre, contrôler, corriger, valider, archiver, annuler. Aucun chef de poste ne tiendra ce rythme. Le propriétaire demande quatre gestes.
2. **Le papier imprimé et l'écran de saisie ne se ressemblent pas.** La fiche de rotation imprimée porte sept heures et les poids, sans kilométrage. L'écran de saisie demande deux heures, le kilométrage et le ticket, sans les poids. Deux moteurs d'impression coexistent et donnent deux papiers différents pour la même fiche.
3. **Sur 21 familles de fiches déclarées « déployées », trois seulement ont un vrai écran de saisie** (rotation, pointage des engins, distribution de carburant). Sept ouvrent un formulaire sans aucun champ (immobilisation, retour d'atelier, intervention loueur, sécurité, accident, incident, environnement). Onze ouvrent un formulaire générique qui demande des identifiants techniques ou du texte codé, inutilisable par un magasinier ou un pompiste.
4. **La même donnée se saisit à plusieurs endroits.** Le ticket CBG peut entrer par cinq portes. La distribution de carburant par deux. L'immobilisation, l'incident, le contrôle avant départ, la livraison de carburant, l'inventaire et les mouvements de magasin ont chacun l'écran du module et une fiche parallèle.
5. **La règle « validé par une autre personne que celle qui saisit » n'est tenue de bout en bout que pour le carburant.** Pour les autres fiches, la donnée entre dans le module dès la saisie ; la validation de la fiche arrive après, quand la donnée compte déjà.
6. **Une feuille de papier porte deux numéros, ou aucun, et jamais de QR code.** La fiche préremplie a son numéro, le document imprimé par le moteur documentaire en a un autre. Depuis D-137, la feuille vierge n'a plus de numéro du tout, alors que le propriétaire en veut un par feuille. Le scan ne peut pas être joint à la fiche elle-même, seulement au document.
7. **Dans les modules, le numéro de fiche n'est jamais un lien.** Un voyage, un plein, une immobilisation n'ouvrent pas la fiche d'où vient la donnée. Seul un onglet « Fiches terrain » liste les fiches de l'objet. D-137 a préparé côté serveur la lecture de l'origine d'une fiche (qui a imprimé, saisi, validé) ; aucun écran ne l'utilise encore.
8. **Les documents officiels ne sont pas branchés.** D-137 a corrigé les circuits (visa du responsable de chaque module, puis Directeur avec cachet pour les officiels). Mais trois modèles seulement existent hors fiches (état des tickets CBG, rapport de production, procès-verbal de poste), et aucun écran ne les produit. La facture CBG garde son propre imprimé, hors circuit de cachet et de retour du papier signé.
9. **Le menu compte 75 entrées, dont beaucoup en double ou sans objet.** Un groupe « Opérations transport » répète sept écrans déjà présents. Cinq tableaux de bord se chevauchent. Six entrées (suivi GPS, intelligence flotte, historique des trajets, géorepérage, capteurs, jauges connectées) supposent un matériel qui n'est pas choisi.
10. **Des écrans hérités de l'ancien outil restent actifs sans garde-fou.** La paie s'approuve et se marque payée d'un clic, par la même personne, sans règle serveur. L'écran Environnement lit des tables que rien n'alimente. « Mes validations » ignore les fiches à valider et les documents à signer.

### Les 10 changements proposés en priorité

1. **Retirer « Fiches terrain », « Catalogue des fiches » et le groupe « Opérations transport » du menu.** Le catalogue passe dans Paramètres. Taille S.
2. **Ramener le cycle d'une fiche à quatre états visibles** : imprimée, saisie, validée, annulée (plus « à corriger » quand le valideur renvoie). Les autres états disparaissent de l'écran. Taille M.
3. **Un seul gabarit par fiche, qui sert à la fois à imprimer et à saisir.** Mêmes cases, même ordre, mêmes libellés. Le second moteur d'impression des fiches est retiré. Taille M.
4. **Un numéro unique et un QR code par feuille, une impression tracée** : qui, quand, pour quel agent, depuis quel objet (voyage, engin, cuve, poste). Taille M.
5. **Le scan ou la photo se joint à la fiche, et le numéro de fiche devient un lien partout** où une donnée en provient. Taille M.
6. **Une seule règle d'entrée des données : rien ne compte tant qu'une autre personne n'a pas validé.** La donnée saisie est visible « en attente » ; elle ne sort pas de stock, ne facture pas, ne clôture rien avant validation. Les écarts sont signalés, jamais corrigés d'office. Taille L.
7. **Livrer les quatre pilotes dans l'ordre** : rotation camion (FR), distribution de carburant (FC), remise en service (FRET), état mensuel de production. Taille L au total.
8. **Une seule porte par donnée.** Le ticket CBG entre par la fiche de rotation ou par le relevé CBG, plus ailleurs. Le plein entre par la fiche FC. Chaque écran de module garde son bouton, mais il ouvre la même saisie de fiche. Taille M.
9. **Tous les documents officiels dans le moteur documentaire, dont les circuits par module viennent d'être posés (D-137)** : facture CBG, état mensuel de production, état des tickets rapprochés, procès-verbal d'inventaire, bon de commande, ordre de paiement, état contradictoire Neemba. Taille M.
10. **Nettoyer le menu et les écrans hérités** : retirer les six entrées sans matériel, fusionner les tableaux de bord, marquer la paie « non reprise », compléter « Mes validations ». Taille S à M.

Preuves de la synthèse : `supabase/migrations/20261121215000_fiches_terrain_cycle.sql` (seize états, `valider_fiche`) ; `src/components/Fiches/FicheImprimable.tsx` et `src/components/Documents/DocumentImprimable.tsx` (deux papiers) ; `src/components/Fiches/SaisieMetier.tsx` (onze types décrits, sept absents, champs « identifiant » et « JSON ») ; `src/components/Fiches/cycleFiche.ts` ; `supabase/migrations/20261122120000_fiches_t5_vague1.sql` et `20261129130000_fiches_toutes.sql` (écriture métier à la saisie) ; `supabase/migrations/20261129110000_documents_complements.sql` (types de pièces sans « fiche ») ; `supabase/migrations/20261129090000_documents_moteur.sql` (version 1 : visa unique `operations_manager`, référence `DOC-`) et `20261130090000_documents_reprise.sql` (D-137 : circuits par module, numérotation par série, `tracer_impression_vierge` sans numéro, `generer_document_periode` et `v_fiches_origine` sans appel depuis `src/`) ; `src/components/Layout/menu.ts` ; `src/components/HR/PayrollView.tsx`, `PayrollDetailsModal.tsx`.

---

## 2. La chaîne d'exploitation de bout en bout

Pour chaque maillon : qui fait quoi, sur quel papier, quelle validation, et où la chaîne est rompue ou saisie deux fois aujourd'hui.

### 2.1 Chaîne de recette (jalon J1)

| Maillon | Qui fait quoi | Papier | Validation | Rupture ou double saisie constatée |
|---|---|---|---|---|
| 1. Planification | Le chef d'exploitation fixe l'objectif de tonnage par jour, site et shift. | Aucun. Le plan est affiché ou imprimé pour le poste. | Objectif versionné ; modification motivée. | Rien de bloquant. L'écran est chargé (simulation, ventilation, comparaison, clôture) pour un besoin simple. |
| 2. Poste de travail | Le chef de poste ouvre le poste, pointe les présents, affecte camions et chauffeurs, note les événements, clôture. | Feuille de présence du poste (à créer). Rapport de fin de poste (FCS). | Clôture validée par le chef d'exploitation, distinct du chef de poste. | Deux écrans voisins : « Shifts » (les horaires types) et « Postes de travail » (le poste du jour). Le poste s'ouvre aussi depuis le Dispatch. La fiche FCS double la clôture de l'écran. |
| 3. Dispatch | Le dispatcheur crée et affecte les voyages. Le système recommande, il décide. | Aucun en propre. La fiche de rotation doit s'imprimer ici, préremplie. | Contrôles automatiques avant affectation (habilitation du chauffeur, tare de l'engin, immobilisation). | L'impression de la fiche de rotation n'est pas proposée au Dispatch. Elle se fait dans le module Fiches ou dans l'onglet du voyage. |
| 4. Contrôle avant départ | Le chauffeur vérifie son camion. | Fiche de contrôle avant départ (FAV), remplie par le chauffeur, visée par le chef de poste. | Un défaut bloquant interdit le départ. | L'écran du module porte la liste des points à cocher. La fiche FAV n'envoie aucun point : un contrôle saisi par la fiche est vide. |
| 5. Rotation | Le chauffeur ou l'agent de terrain note chaque rotation : heures, compteur au départ et à l'arrivée, numéro du ticket. | Fiche de rotation (FR), une par camion et par poste, visée par le chef de poste. | Saisie par l'agent de saisie, validée par le chef d'exploitation. | Le papier et l'écran diffèrent (constat 2). Le voyage peut aussi avancer à la main dans « Voyages et rotations », sans fiche. Les deux voies coexistent sans règle de priorité affichée. |
| 6. Kilométrage | Le compteur est lu au départ chargé et à l'arrivée au dépôt. | Sur la fiche FR. Relevé hors rotation (FKM) seulement en début et fin de période ou en sortie d'atelier. | Distance validée par le chef d'exploitation, comparée à la distance de référence du trajet. | Trois portes : écran Kilométrage, ligne de la FR, fiche FKM. |
| 7. Pesée CBG | CBG pèse au dépôt et remet un ticket. KOGON ne pèse pas : il relève le numéro et les poids du ticket. | Le ticket CBG (pièce externe, à scanner). Le relevé périodique de CBG (fichier). | Source officielle : CBG. En cas d'écart, la valeur CBG fait foi. | Cinq portes pour le même ticket : ligne de la FR, « fiche KOGON » de l'écran Pesée, fiche FCBG, rattachement sur le voyage, import du relevé CBG. |
| 8. Rapprochement | Le chargé de contrats confronte tickets CBG, relevés KOGON et voyages. | Fiche d'écart de rotation (à créer) quand un voyage n'a pas de ticket ou qu'un ticket n'a pas de voyage. | Chaque écart est décidé par une personne, avec motif. Pas de correction automatique. | L'écart est traité à l'écran seulement (anomalies de pesée, justification d'absence de fiche). Aucun papier contradictoire avec CBG. |
| 9. État mensuel de production | Le chargé de contrats produit l'état de la période : rotations, tonnages retenus, kilomètres. | Document officiel, signé et cacheté par le Directeur Général, transmis à CBG. | Visa du chef d'exploitation, signature du Directeur. | Le rapport mensuel existe et peut être figé, mais il ne passe pas par le circuit de signature et de cachet. Le modèle « Rapport de production » est déclaré ; aucun écran ne le produit. |
| 10. Réconciliation et facture CBG | Le chargé de contrats arrête la réconciliation ; le comptable prépare la facture ; le Directeur signe. | Facture numérotée, document officiel. | Signature réservée au Directeur ; correction par avoir. | Règles solides. La facture a son propre imprimé, hors moteur documentaire : pas de cachet tracé, pas de retour du papier signé, pas d'archivage du scan. |
| 11. Encaissement | Le comptable suit l'échéance, relance, enregistre le règlement. | Lettre de relance (à produire). Avis de règlement reçu (pièce). | Le comptable saisit ; le Directeur voit la situation. | Recouvrement en place. Le règlement reçu ne peut pas être joint comme pièce. |

### 2.2 Chaîne des coûts (jalon J2)

| Maillon | Qui fait quoi | Papier | Validation | Rupture ou double saisie constatée |
|---|---|---|---|---|
| A. Engins Neemba : heures et kilomètres | L'agent de terrain pointe l'horamètre des chargeuses et de la pelle. Les camions sont suivis par les rotations. | Fiche de pointage des engins (FP), visée par le chef de poste. | Validée par le chef de flotte. | La fiche FP est rangée sous « voyages » dans le catalogue et sous « maintenance » pour les droits. Elle doit appartenir à la Flotte. |
| B. Immobilisation et remise en service | L'agent ou le chef de poste déclare la panne. Neemba intervient. KOGON constate la remise en service. | Fiche d'immobilisation (FIMM). Demande d'intervention à Neemba (FM). Fiche de remise en service (FRET), signée par Neemba et par KOGON. | Remise en service validée par le chef de maintenance, distinct de celui qui a saisi. | Le module fonctionne par ses écrans. Les trois fiches ouvrent un formulaire sans champ. Les heures d'immobilisation, qui servent à contester la facture Neemba, ne reposent donc sur aucun papier signé des deux parties. |
| C. Contrôle de la facture Neemba | Le chargé de contrats saisit la facture reçue ; le système confronte aux heures pointées ou aux kilomètres, au tarif du contrat. | État contradictoire mensuel des heures et kilomètres par engin (à créer), signé par KOGON et présenté à Neemba. Lettre de contestation (à produire). | Le comptable contrôle ; le Directeur signe la contestation. | Le contrôle existe. Il manque le document contradictoire établi avant la facture : aujourd'hui le désaccord naît après. |
| D. Carburant : livraison | CBG livre. Le pompiste et le livreur mesurent. | Bon de livraison CBG (pièce externe). Fiche de réception de carburant (FCB-L), signée par les deux. | Réception validée par le logisticien, distinct du pompiste. | Deux portes : l'écran « Livraisons et factures CBG » et la fiche FCB-L. |
| E. Carburant : distribution | Le pompiste sert chaque engin et note litres, compteur, index de la pompe. Le chauffeur signe. | Fiche de distribution (FC), une par cuve et par poste. | Validée par le logisticien ; la sortie de stock n'a lieu qu'à la validation. | C'est la fiche la mieux construite. Mais le « plein » direct de l'écran Distribution est une seconde porte, sans fiche : deux règles pour le même litre. |
| F. Carburant : inventaire et transfert | Le pompiste jauge la cuve. Un transfert entre cuves est constaté par les deux responsables. | Fiche d'inventaire de cuve (à créer, séparée du magasin). Fiche de transfert de carburant (à créer). | Écart d'inventaire décidé par le logisticien, jamais ajusté d'office. | L'inventaire et le transfert existent à l'écran. La fiche FINV mélange cuve et magasin dans un même formulaire. Aucune fiche pour le transfert. |
| G. Carburant : facture CBG | Le comptable confronte la facture aux livraisons reçues. | Facture CBG carburant (pièce). | Comptable, puis Directeur pour le paiement. | En place. |
| H. Pneus (responsabilité KOGON) | Le mécanicien monte, démonte, permute, inspecte, réforme. | Fiche d'inspection des pneus. Fiche de mouvement de pneu (montage, démontage, permutation). Procès-verbal de réforme. | Chef de maintenance. | Le module est riche (dix espaces). La fiche FPN ne couvre que l'inspection, avec des mesures à taper en texte codé. Rien pour le montage, qui est pourtant le geste qui engage le coût. |
| I. Achats | Le demandeur exprime le besoin ; le logisticien établit le bon de commande ; le Directeur approuve ; le magasinier réceptionne. | Demande d'approvisionnement (FDEM). Bon de commande (document officiel). Bon de réception (FRE). | Approbation par une autre personne que le demandeur ; réception par le magasinier. | Circuit en place. La fiche FDEM exige un fournisseur et des lignes en texte codé : ce n'est pas une demande de terrain. |
| J. Stocks | Le magasinier entre, sort, transfère, inventorie. | Bon de réception (FRE), bon de sortie (FST), bon de transfert (FTR), feuille d'inventaire de magasin. | Logisticien ; l'écart d'inventaire est décidé, pas ajusté. | Les trois fiches demandent de taper l'identifiant technique de l'article et du dépôt. |
| K. Paiements fournisseurs | Le comptable prépare ; le Directeur autorise ; la banque exécute hors SIGTB. | Ordre de paiement (document officiel). | Séparation préparation, autorisation, constat. | En place. L'ordre de paiement n'est pas un document signé du moteur. |
| L. Coût par engin et par tonne | Le système calcule à partir de ce qui précède. | Rapport mensuel des coûts. | Comptable. | Le calcul ne vaut que ce que valent les maillons A à K. |

Preuves : `src/components/Hse/ControlesDepartView.tsx` et branche `controle_avant_depart` de `saisir_ligne_fiche` (points lus dans la ligne, jamais envoyés par `SaisieMetier.tsx`) ; `src/components/Trips/KilometrageView.tsx` ; `src/components/Fiches/TicketsCbgView.tsx`, `PeseeFichesKogon.tsx`, `PeseeRelevesCbg.tsx`, `FichesVoyage.tsx` ; `rattacher_ticket_cbg` appelé depuis `src/components/Trips` et `Operations` ; `src/components/Reports/ReportsView.tsx` (`figer_rapport`) ; `src/components/Facturation/FactureImprimable.tsx` ; `saisir_plein` appelé depuis `src/components/Fuel` et `ParcoursCarburant.tsx` (« plein ou fiche carburant FC ») ; `fiche_module` dans `20261129130000_fiches_toutes.sql` (pointage rangé en `maintenance`) contre `fiches_catalogue` (FP rangée en `trips`) ; `ouvrir_poste` appelé depuis `src/components/Dispatch` et `Postes`.

---

## 3. Revue module par module

Chaque module est traité sur sept points : a) utilité, b) fonctionnement constaté, c) ce qui ne va pas, d) fiches papier, e) circuit proposé, f) documents officiels, g) changements.

Rappel des visas décidés : exploitation = chef d'exploitation ; flotte = chef de flotte ; maintenance et pneus = chef de maintenance ; carburant, stocks, achats = logisticien ; factures = comptable ; documents officiels = Directeur Général ensuite.

### 3.1 Pilotage : Tableau de bord, Mes validations, Centre de pilotage, Centre des décisions

a) Donner au Directeur et au chef d'exploitation l'état du jour et la liste de ce qui les attend.

b) Le Tableau de bord affiche les indicateurs du jour avec source et heure. Le Centre de pilotage calcule les indicateurs de référence et porte les onglets de la chaîne intégrée (dossier de rotation, pesée, production, maintenance, finance). Mes validations liste ce qui attend une décision : bons de commande, paiements, mouvements et inventaires de carburant, postes à clôturer, interventions Neemba, écarts du relevé CBG, factures, actions correctives, échéances de contrat, budgets. Le Centre des décisions liste les alertes écrites par le serveur.

c) Cinq tableaux de bord se chevauchent : Tableau de bord, Centre de pilotage, « Vue générale » des Opérations transport, « Mon tableau de bord » du chargé de contrats, tableau de bord du Dispatch. Le Centre des décisions est rangé sous « Exploitation » alors qu'il concerne tous les modules. Mes validations ne contient ni les fiches à valider, ni les documents à viser ou à signer : les deux gestes centraux du nouveau principe en sont absents.

d) Aucune fiche papier.

e) Mes validations devient la seule boîte d'entrée : fiches à valider (par module, selon le rôle), documents à viser, documents à signer, écarts à décider.

f) Rapport journalier et rapport de poste (voir 3.23).

g) Changements.
- À corriger : ajouter à Mes validations les fiches à valider et les documents à viser ou signer (M). Déplacer le Centre des décisions au niveau du pilotage (S).
- À ajouter : rien d'autre.
- À retirer : la « Vue générale » des Opérations transport, fondue dans le Centre de pilotage (S). Garder un seul tableau de bord d'accueil, qui s'adapte au rôle (M).

Preuves : `src/components/Dashboard/DashboardView.tsx`, `Pilotage/CentrePilotageView.tsx`, `Pilotage/ChaineIntegree.tsx`, `Operations/OperationsView.tsx`, `Contrats/MonPosteView.tsx`, `Dispatch/TableauDeBordDispatch.tsx` ; fonction `mes_validations` dans `supabase/migrations/20261121150000_decisions_hse.sql` (aucune lecture de `fiches_terrain` ni de `documents`).

### 3.2 Planification

a) Fixer l'objectif de production par jour, site et shift ; comparer au réalisé.

b) Objectifs versionnés, écrits par règle serveur. Ventilation, simulation, comparaison des shifts, clôture de planification d'une journée.

c) Beaucoup d'outils pour un besoin simple. La « clôture de planification » s'ajoute à la clôture du poste et aux « Contrôles et clôtures » des Opérations : trois clôtures pour une même journée, sans ordre affiché.

d) Aucune fiche de terrain. Le plan du jour s'imprime pour affichage (simple impression, sans numéro).

e) Le chef d'exploitation fixe l'objectif ; le Directeur le consulte. Une seule clôture de journée, après la clôture des postes.

f) Aucun. L'objectif alimente l'état mensuel de production.

g) Changements.
- À corriger : ordonner les clôtures en une seule suite (postes, puis journée) et l'afficher (M).
- À ajouter : impression du plan du jour (S).
- À retirer : rien. Simulation et comparaison peuvent être repliées sous un onglet « Outils » (S).

Preuves : `src/components/Planning/PlanificationView.tsx`, `ClotureProduction.tsx`, `SimulationObjectifs.tsx`, `ComparaisonShifts.tsx` ; fonctions `definir_objectif`, `cloturer_planification`.

### 3.3 Postes de travail et Shifts

a) Tenir le poste du jour : équipe présente, engins affectés, événements, passation, clôture.

b) « Shifts » est le référentiel des horaires types. « Postes de travail » est le poste réel : ouverture, pointage des présences, affectation, événements, clôture, validation de la clôture.

c) « Shifts » est un paramètre, placé au milieu du menu Exploitation. Le groupe Opérations transport l'appelle encore « Instances de shift ». Trois mots pour deux choses. La fiche FCS (clôture de poste) existe en parallèle de la clôture à l'écran, avec un formulaire à trois champs libres.

d) Fiches.
- Feuille de présence du poste (à créer, code proposé FPR). Fiche de terrain. Remplie par le chef de poste, émargée par chaque agent. Imprimée préremplie depuis le poste (liste de l'équipe affectée). Saisie depuis le poste. Alimente les présences du poste.
- Rapport de fin de poste (FCS). Fiche de terrain. Rempli par le chef de poste sortant, visé par le chef de poste entrant (passation). Imprimé prérempli depuis le poste (rotations et tonnages lus du système, jamais ressaisis). Saisi depuis le poste. Alimente les consignes et le rapport du poste.

e) Le chef de poste ouvre, pointe, affecte, consigne, clôture. Le chef d'exploitation valide la clôture. Une fiche imprimée et non rentrée bloque la validation de la clôture, sauf justification écrite.

f) Rapport de poste (voir 3.23).

g) Changements.
- À corriger : un seul vocabulaire, « poste » pour le réel, « horaire de poste » pour le modèle (S). FCS devient un bouton du poste, plus une fiche à part (M).
- À ajouter : feuille de présence FPR (M). Liste des fiches du poste non rentrées dans l'écran de clôture (S).
- À retirer : « Shifts » du menu Exploitation, déplacé en Paramètres (S).

Preuves : `src/components/Shifts/ShiftsView.tsx`, `Postes/PostesView.tsx`, `Postes/DetailPoste.tsx` ; fonctions `ouvrir_poste`, `pointer_presence`, `cloturer_poste`, `valider_cloture_poste` ; champs de `cloture_poste` dans `SaisieMetier.tsx`.

### 3.4 Dispatch

a) Affecter chaque voyage à un camion et à un chauffeur, selon le plan et les contraintes.

b) Le système recommande, le dispatcheur décide. Contrôles avant affectation (habilitation, tare, immobilisation). Affectation en groupe, suspension et reprise de voyage, supervision, simulation de scénarios.

c) Le Dispatch ouvre et clôture aussi des postes, ce qui double l'écran Postes. Il n'imprime pas la fiche de rotation, alors que c'est le moment naturel : le camion et le chauffeur viennent d'être désignés.

d) Fiche de rotation (FR) : imprimée ici (voir 3.5).

e) Plan confirmé par le dispatcheur, puis impression des FR du poste en un geste, une par camion affecté.

f) Aucun.

g) Changements.
- À corriger : retirer du Dispatch l'ouverture et la clôture de poste, remplacées par un lien vers le poste (S).
- À ajouter : bouton « Imprimer les fiches de rotation du poste » après confirmation du plan (S, dépend du socle des fiches).
- À retirer : rien.

Preuves : `src/components/Dispatch/DispatchView.tsx`, `PanneauShift.tsx`, `SupervisionDispatch.tsx` ; fonctions `affecter_voyage`, `controles_avant_affectation`, `confirmer_plan_shift`, `ouvrir_poste`, `cloturer_shift`.

### 3.5 Voyages et rotations, et le groupe « Opérations transport »

a) Tenir le registre des rotations : c'est la base de la facture CBG et du coût au kilomètre.

b) Le voyage n'avance que par règle serveur, avec un journal immuable. La page d'un voyage porte le dossier de rotation, la pesée, les documents, les fiches liées. Le groupe « Opérations transport » ajoute une vue générale, un journal des événements, les anomalies et écarts, les contrôles et clôtures.

c) Le groupe « Opérations transport » est un second menu pour les mêmes écrans : sept de ses onze entrées sont de simples renvois vers Planification, Postes, Dispatch, Voyages, Fiches, Pesée et Centre de pilotage. L'utilisateur ne sait plus où cliquer. Le voyage peut avancer étape par étape à la main, sans fiche, en parallèle de la saisie de la FR. La fiche de rotation imprimée par le bouton « Imprimer » n'a pas de colonne kilométrage ; celle du moteur documentaire en a, mais n'a plus les poids ni les sept heures.

d) Fiches.
- Fiche de rotation camion (FR). Fiche de terrain. Remplie par le chauffeur ou l'agent de terrain, visée par le chef de poste. Imprimée préremplie depuis le Dispatch (lot du poste) ou depuis un voyage (une feuille). Saisie depuis « Voyages et rotations », bouton « Saisir une fiche ». Alimente : étapes horodatées du voyage, compteur au départ et à l'arrivée, numéro du ticket CBG. Validée par le chef d'exploitation.
- Fiche d'écart de rotation (à créer, code proposé FER). Fiche à double contrôle. Remplie par l'agent de saisie ou le chargé de contrats quand la fiche et le système ne concordent pas (rotation sans voyage, voyage sans ticket, compteur incohérent). Signée par le chef de poste concerné et par le chef d'exploitation. Imprimée préremplie depuis l'écran des anomalies. Alimente la décision motivée sur l'écart. Remplace la « justification d'absence de fiche » saisie sans papier.

e) Circuit de la FR : (1) le dispatcheur imprime ; (2) le chauffeur remplit, le chef de poste vise ; (3) l'agent de saisie tape ou scanne le numéro et recopie la feuille, joint la photo ; (4) le chef d'exploitation valide. Tant que la FR n'est pas validée, la rotation est « en attente » et n'entre pas dans la réconciliation. L'avancement manuel du voyage reste possible pour le suivi en direct, mais c'est la fiche validée qui fait foi pour les heures, les kilomètres et le ticket.

f) État mensuel de production (voir 3.23 et section 5).

g) Changements.
- À corriger : un seul gabarit FR, avec les colonnes réellement utiles (heures, compteur départ et arrivée, numéro de ticket, observations), identique à l'écran (M). Dire à l'écran quelle source fait foi quand le voyage a été avancé à la main et saisi par fiche (S).
- À ajouter : fiche d'écart FER (M). Lien cliquable « FR n° … » sur chaque voyage et chaque ligne de kilométrage (S).
- À retirer : les sept renvois du groupe « Opérations transport » (S). Garder « Anomalies et écarts », « Journal des événements » et « Contrôles et clôtures » sous Exploitation.

Preuves : `src/components/Trips/TripsView.tsx`, `Operations/DetailVoyage.tsx`, `Operations/OperationsView.tsx`, `Operations/JustificationFiche.tsx` ; `ALIAS_MENU` dans `src/components/Layout/menu.ts` ; colonnes de `FicheImprimable.tsx` (sept heures, heure de pesée, ticket, brut, tare) contre `DocumentImprimable.tsx` et `LigneRotationSaisie` de `cycleFiche.ts` (départ, arrivée, km, ticket).

### 3.6 Kilométrage

a) Établir la distance parcourue, base du paiement au kilomètre des camions loués.

b) Relevés de compteur saisis, corrigés par une nouvelle écriture, distance validée par voyage, distances de référence par trajet.

c) Trois portes pour un compteur (écran, ligne de FR, fiche FKM). Les distances de référence s'écrivent directement depuis l'écran, sans règle serveur ni journal, alors qu'elles servent de base de contrôle.

d) Fiche de relevé kilométrique hors rotation (FKM). Fiche de terrain. Remplie par l'agent de terrain, visée par le chef de flotte. Usage limité : début et fin de période, entrée et sortie d'atelier, repositionnement. Imprimée vierge ou préremplie depuis l'engin. Saisie depuis Kilométrage. Alimente les relevés de compteur.

e) Le compteur des rotations vient de la FR, pas d'une saisie séparée. Le chef d'exploitation valide les distances ; un écart avec la distance de référence est signalé, jamais corrigé.

f) État contradictoire mensuel des kilomètres par camion (voir 3.13 et section 5).

g) Changements.
- À corriger : écrire les distances de référence par règle serveur journalisée (S). Limiter l'écran à la consultation, à la validation et aux relevés hors rotation (S).
- À ajouter : lien vers la FR d'origine sur chaque relevé (S).
- À retirer : la saisie libre d'un relevé de rotation hors fiche, sauf correction motivée (S).

Preuves : `src/components/Trips/KilometrageView.tsx` (écritures directes sur `distances_reference`) ; fonctions `saisir_releve_compteur`, `corriger_releve_compteur`, `valider_distance_voyage`.

### 3.7 Pesée CBG

a) Rattacher à chaque voyage le poids officiel pesé par CBG, et prouver chaque tonne facturée.

b) Deux sources : le relevé de CBG (officiel) et le relevé de l'agent KOGON au pont. Rapprochement côte à côte, tolérance paramétrable, anomalies traitées une à une, dossier de pesée par voyage. La valeur CBG fait foi.

c) C'est le module où la double saisie est la plus forte. Le numéro du ticket peut être tapé sur la FR, sur la « fiche KOGON » de l'écran Pesée (brouillons gardés dans le navigateur), sur la fiche FCBG, directement sur le voyage, et il arrive encore par le relevé CBG. L'onglet « Collecte » de l'écran Pesée ajoute une sixième vue. Un agent ne peut pas savoir laquelle utiliser.

d) Fiches.
- Aucune fiche KOGON propre à la pesée. Le numéro du ticket se note sur la FR (KOGON ne pèse pas). Le ticket CBG original est une pièce externe : il se scanne et se joint au voyage.
- FCBG (collecte des tickets) : à supprimer comme fiche de saisie. Si un bordereau de remise des tickets est utile au dépôt, c'est une simple liste imprimée depuis l'écran Pesée, sans saisie en retour.

e) (1) L'agent note le numéro du ticket sur la FR. (2) Le relevé CBG est importé par le chargé de contrats. (3) Le système rapproche. (4) Chaque écart est décidé par le chef d'exploitation, sur fiche d'écart FER si le désaccord porte sur une rotation. (5) Un désaccord avec CBG part en réclamation écrite.

f) État des tickets CBG rapprochés (officiel, par période). Lettre de réclamation à CBG sur un ticket contesté.

g) Changements.
- À corriger : une seule porte de saisie du ticket côté KOGON, la FR ; le rattachement direct sur le voyage devient une correction motivée (M).
- À ajouter : production de l'état des tickets rapprochés par le circuit officiel (M). Pièce jointe du ticket scanné visible depuis la ligne de rapprochement (S).
- À retirer : la fiche FCBG et l'onglet « Collecte » (S). La « fiche KOGON » séparée, fondue dans la saisie de la FR (M). Plus tard : lecture automatique des tickets.

Preuves : `src/components/Fiches/TicketsCbgView.tsx` (onglets et `FichesLiees` de type `collecte_tickets`), `PeseeFichesKogon.tsx` (brouillon dans le navigateur), `PeseeRapprochement.tsx`, `PeseeAnomalies.tsx`, `PeseeRelevesCbg.tsx` ; modèle `ETAT-CBG` déclaré dans `20261129090000_documents_moteur.sql`, jamais appelé par un écran.

### 3.8 « Fiches terrain » et « Catalogue des fiches »

a) Ces deux entrées devaient organiser la saisie de terrain. Le propriétaire a décidé de les retirer comme module.

b) « Fiches terrain » liste toutes les fiches, les prépare, les imprime, les remet, enregistre leur retour, les saisit, les contrôle, les valide, les archive. « Catalogue des fiches » décrit les 21 familles et, pour l'administrateur, tient le registre des cachets et des délégations de signature.

c) Tout ce que le propriétaire reproche est ici.
- Seize états pour une feuille de papier. Remise à l'agent et retour sont des actes de magasin de formulaires, pas de gestion.
- La page d'une fiche calcule les droits sur le module « voyages », quel que soit le type de fiche.
- La page d'une fiche a un onglet « Rotations » même pour une fiche de carburant ou de magasin.
- L'onglet « Pièces jointes » d'une fiche est en lecture seule : on ne peut pas y déposer le scan.
- Le bouton « Imprimer » produit un gabarit prévu pour trois types seulement ; les dix-huit autres passent par l'onglet « Documents », qui produit un second papier avec un second numéro.
- Le catalogue a déclaré les 21 familles « déployées » alors que sept n'ont aucun champ de saisie.
- Le registre des cachets est caché en bas de l'écran du catalogue.

d) Sans objet : les fiches rejoignent leurs modules (section 4).

e) Sans objet.

f) Sans objet.

g) Changements.
- À corriger : remettre à « en construction » le statut des familles qui n'ont pas d'écran de saisie utilisable (S). C'est une question d'honnêteté du catalogue.
- À ajouter : dans chaque module, deux boutons, « Imprimer une fiche » et « Saisir une fiche », qui partagent le même composant (L, c'est le socle).
- À retirer : l'entrée « Fiches terrain » et l'entrée « Catalogue des fiches » du menu ; le catalogue et les cachets vont en Paramètres (S). Les états de remise, de retour et d'archivage disparaissent de l'écran (M). Les fiches déjà créées restent consultables depuis leurs objets ; rien n'est supprimé.

Preuves : `src/components/Fiches/PagesFiche.tsx` (`hasPermission('trips', …)`, onglet « Rotations », `peutDeposer={false}`), `ListeFiches.tsx`, `SaisiesFiche.tsx`, `CatalogueFichesView.tsx` (inclut `CachetsAdmin`), `cycleFiche.ts` ; mise à jour `statut = 'deployee'` dans `20261122120000_fiches_t5_vague1.sql` et `20261129130000_fiches_toutes.sql`.

### 3.9 Sites, infrastructures, géorepérage, suivi GPS, intelligence flotte, historique des trajets

a) Décrire les lieux (sites, points de chargement, dépôts, fermetures) ; plus tard, suivre les engins par GPS.

b) Sites et infrastructures sont des référentiels tenus au standard, avec fermetures temporaires. Le suivi GPS n'affiche un engin que s'il a une position reçue ; sans boîtier, la carte est vide. Intelligence flotte, historique des trajets et géorepérage lisent des tables de positions.

c) Quatre entrées de menu (suivi GPS, intelligence flotte, historique des trajets, géorepérage) pour un matériel qui n'est pas choisi. L'utilisateur ouvre des écrans vides. Sites et infrastructures sont des paramètres placés dans le menu d'exploitation. Les infrastructures et les zones s'écrivent directement depuis l'écran.

d) Aucune fiche. Une fermeture de piste ou de dépôt se consigne sur le rapport de fin de poste.

e) L'administrateur tient les sites. Le chef d'exploitation déclare les fermetures temporaires.

f) Aucun.

g) Changements.
- À corriger : écrire infrastructures et fermetures par règle serveur journalisée (M).
- À ajouter : rien.
- À retirer : suivi GPS, intelligence flotte, historique des trajets et géorepérage du menu, jusqu'au choix du matériel (S). Plus tard : GPS et capteurs. Sites et infrastructures passent en Paramètres ; les fermetures temporaires restent accessibles depuis Exploitation (S).

Preuves : `src/components/Tracking/GPSTrackingView.tsx` (un engin sans relevé n'est pas affiché), `FleetIntelligenceView.tsx`, `RouteHistoryView.tsx`, `Geofencing/GeofencingView.tsx` (cinq écritures directes), `Sites/InfrastructuresView.tsx` (quatre écritures directes).

### 3.10 Flotte : véhicules et engins, documents des véhicules

a) Tenir le registre des engins (camions, chargeuses, pelle), leur propriété, leur contrat, leur tare, leurs papiers.

b) Registre au standard, propriété et contrat rattachés, tare de référence proposée puis validée par l'administrateur, documents des véhicules avec échéances.

c) L'entrée « Documents » sous Flotte désigne les papiers des véhicules, alors que « documents » désigne ailleurs les documents officiels signés : même mot, deux sens. Le pointage des engins (FP), qui mesure l'usage des engins loués, n'est pas dans la Flotte. L'onglet « Fiches terrain » d'un engin propose dix types de fiches à préparer, dont la plupart n'ont pas d'écran utilisable.

d) Fiches.
- Pointage des engins (FP). Fiche de terrain. Remplie par l'opérateur ou l'agent de terrain, visée par le chef de poste. Imprimée préremplie depuis la Flotte (engins du site) ou depuis le poste. Saisie depuis la Flotte. Alimente les heures de marche, les arrêts, et par là le contrôle de la facture Neemba. Validée par le chef de flotte.
- Contrôle avant départ (FAV). Fiche de terrain. Remplie par le chauffeur, visée par le chef de poste. Imprimée vierge en carnet ou préremplie depuis l'engin, avec la liste des points tenue en Paramètres. Saisie depuis la Flotte (ou seulement les contrôles avec défaut, voir section 8). Alimente les contrôles de départ et bloque l'affectation en cas de défaut bloquant. Validée par le chef de flotte.
- Procès-verbal de mise à disposition et de restitution d'un engin loué (à créer). Document contradictoire KOGON et Neemba : état de l'engin, compteur, horamètre, pneus, à l'arrivée et au départ du site. Voir section 5.

e) Le chef de flotte valide les pointages et les contrôles. La tare reste validée par l'administrateur.

f) Procès-verbal de mise à disposition et de restitution ; état contradictoire mensuel des heures et kilomètres (avec 3.13).

g) Changements.
- À corriger : renommer « Documents » en « Papiers des véhicules » (S). Déplacer « Contrôles avant départ » de « RH & Sécurité » vers Flotte (S). Rattacher FP à la Flotte dans le catalogue et dans les droits (S).
- À ajouter : la liste des points sur la fiche FAV, imprimée et saisie (M). Procès-verbal de mise à disposition (M).
- À retirer : l'onglet « Fiches terrain » de l'engin, remplacé par les deux boutons et par la liste des fiches de l'engin (S).

Preuves : `src/components/Vehicles/VehiclesView.tsx`, `DetailVehicule.tsx` (dix types passés à `FichesLiees`), `TareEngin.tsx`, `Documents/VehicleDocumentsView.tsx` ; `fiche_module('pointage_engins') = 'maintenance'`.

### 3.11 Chauffeurs et habilitations

a) Tenir le registre des chauffeurs et garantir qu'un chauffeur non habilité ne part pas.

b) Registre au standard, infractions, habilitations (visite médicale, formation, permis) contrôlées au Dispatch.

c) Les habilitations s'écrivent directement depuis l'écran, sans règle serveur ni validation, alors qu'elles autorisent ou bloquent un départ. Deux entrées de menu pour un même sujet.

d) Aucune fiche de terrain. Les justificatifs (permis, certificat médical, attestation de formation) sont des pièces à joindre à l'habilitation.

e) Le chef de flotte saisit ; le responsable HSE ou le chef d'exploitation valide l'habilitation sur pièce.

f) Attestation d'habilitation à la conduite sur site (officiel, signée du Directeur), si le client l'exige.

g) Changements.
- À corriger : écrire les habilitations par règle serveur, avec pièce obligatoire et validation par une autre personne (M).
- À ajouter : pièces jointes sur l'habilitation (S, dépend de l'extension des pièces).
- À retirer : l'entrée de menu « Habilitations chauffeurs », fondue en onglet de Chauffeurs (S).

Preuves : `src/components/Drivers/DriversView.tsx`, `HabilitationsView.tsx` (trois écritures directes), `InfractionsChauffeur.tsx` ; fonction `habilitations_dispatch`.

### 3.12 Carburant

a) Savoir où est passé chaque litre : livré, reçu, distribué, en cuve ; et ce qu'il a coûté.

b) C'est le module le plus abouti. Livraison CBG saisie avec le prix du bon, réception mesurée, validation par une autre personne, distribution, inventaire avec écart décidé, transfert entre cuves, contrôle de la facture CBG. Un bandeau rappelle le parcours du litre en six étapes. Analyse de consommation et liste des pleins à examiner sur données réelles.

c) Deux portes pour la distribution : le plein saisi directement à l'écran et la fiche FC, qui ne suit pas la même règle de validation. Deux portes pour la livraison (écran et fiche FCB-L). La fiche FINV mélange cuve et magasin. Aucun papier pour le transfert, qui est pourtant un mouvement à risque. « Jauges connectées » est au menu sans matériel. « Analyse carburant » et « Anomalies » sont deux entrées pour un même travail d'analyse. Les cuves s'écrivent en partie directement depuis l'écran.

d) Fiches.
- Distribution de carburant (FC). Fiche à double contrôle. Remplie par le pompiste, signée par chaque chauffeur ou opérateur servi, visée par le chef de poste. Imprimée préremplie depuis la cuve (une feuille par cuve et par poste). Saisie depuis « Distribution aux engins ». Alimente les sorties de cuve et la consommation par engin, à la validation seulement. Validée par le logisticien.
- Réception de carburant (FCB-L). Fiche à double contrôle. Remplie par le pompiste, signée par le livreur CBG. Imprimée préremplie depuis la livraison attendue. Saisie depuis « Livraisons ». Alimente la réception en cuve et l'écart avec le bon. Validée par le logisticien. Le bon de livraison CBG se joint en pièce.
- Inventaire de cuve (à créer, code proposé FJC, scindé de FINV). Fiche à double contrôle. Jaugeage par le pompiste, contre-signé par un second agent. Imprimée préremplie depuis la cuve (stock théorique masqué sur le papier, pour un comptage à l'aveugle). Saisie depuis « Cuves et inventaires ». Alimente l'inventaire ; l'écart est décidé par le logisticien.
- Transfert de carburant (à créer, code proposé FTC). Fiche à double contrôle. Signée par le responsable de la cuve de départ et celui de la cuve d'arrivée. Imprimée depuis la cuve de départ. Alimente le transfert.

e) Circuit unique : pompiste (papier), agent de saisie (écran), logisticien (validation), comptable (contrôle de la facture CBG). Le plein direct à l'écran devient la saisie d'une ligne de FC ; un plein de dépannage sans fiche reste possible, avec motif, et il attend la même validation.

f) Procès-verbal d'inventaire de fin de mois (officiel). État mensuel de consommation de carburant par engin (contrôle interne, visé par le logisticien).

g) Changements.
- À corriger : une seule règle pour la distribution, la validation avant la sortie de stock (M). Un seul écran d'analyse, avec les anomalies en onglet (S). Écrire les cuves par règle serveur (S).
- À ajouter : fiches FJC et FTC (M). Lien « FC n° … » sur chaque plein et chaque mouvement (S). Procès-verbal d'inventaire par le circuit officiel (M).
- À retirer : « Jauges connectées » du menu (S) ; plus tard avec le matériel. La seconde porte de saisie de la livraison (S).

Preuves : `src/components/Fuel/PleinsView.tsx`, `PagesPlein.tsx`, `StocksCarburantView.tsx`, `PagesStockage.tsx` (trois écritures directes), `LivraisonsCbgView.tsx`, `ParcoursCarburant.tsx`, `CapteursCarburantView.tsx` ; fonctions `saisir_plein`, `transferer_carburant`, `saisir_inventaire_carburant`, `decider_inventaire_carburant` ; `valider_fiche` (sortie de stock FC à la validation) ; champs de `inventaire` dans `SaisieMetier.tsx`.

### 3.13 Maintenance : immobilisations, interventions Neemba, ordres de travail, préventif

a) Neemba entretient les engins loués. KOGON doit prouver chaque heure d'indisponibilité, relancer Neemba, constater la remise en service, et contester la facture sur pièces.

b) Immobilisation déclarée, corrigée par nouvelle écriture, clôturée ; statut de l'engin mis à jour ; le Dispatch exclut l'engin. Intervention demandée à Neemba, prise en charge, terminée, remise en service validée par KOGON. À côté : « Ordres de travail » et « Préventif », un atelier interne.

c) « Ordres de travail » et « Préventif » décrivent un atelier que KOGON n'a pas pour les engins loués : la maintenance est chez Neemba. Ces deux écrans écrivent directement, sans règle serveur. Ils n'ont de sens que pour les véhicules propres de KOGON. Les trois fiches FIMM, FRET et FM ouvrent un formulaire sans champ. La fiche FM s'appelle « Intervention du loueur » mais appelle la demande d'intervention : c'est une demande, pas un rapport. Le rapport d'intervention est un document de Neemba.

d) Fiches.
- Immobilisation (FIMM). Fiche de terrain. Remplie par le chef de poste ou l'agent au moment de la panne, visée par le chef de maintenance. Imprimée vierge (carnet au poste) ou préremplie depuis l'engin. Saisie depuis « Immobilisations ». Alimente l'ouverture de l'immobilisation : heure, cause, imputation.
- Demande d'intervention à Neemba (FM, à renommer). Fiche à double contrôle : signée par KOGON, accusée par Neemba avec l'heure. Imprimée préremplie depuis l'immobilisation. Alimente la demande et le délai contractuel.
- Remise en service (FRET). Fiche à double contrôle : signée par le technicien Neemba et par le chef de maintenance KOGON, avec heure de fin, travaux déclarés, état à la remise, compteur et horamètre. Imprimée préremplie depuis l'immobilisation ouverte. Saisie depuis l'immobilisation. Alimente la clôture de l'immobilisation et la validation de remise en service. Validée dans SIGTB par une autre personne que le saisisseur.
- Le rapport d'intervention de Neemba est une pièce externe, à joindre à l'intervention.

e) (1) FIMM à la panne. (2) FM à Neemba, accusée. (3) Neemba intervient. (4) FRET signée des deux parties. (5) Validation par le chef de maintenance. (6) Les heures validées entrent dans l'état contradictoire du mois.

f) État contradictoire mensuel des heures d'immobilisation, des heures de marche et des kilomètres par engin (officiel, signé du Directeur, présenté à Neemba). Lettre de mise en demeure pour intervention hors délai.

g) Changements.
- À corriger : donner aux trois fiches un vrai écran, identique au papier (M, FRET en pilote). Renommer FM (S).
- À ajouter : pièce jointe du rapport Neemba sur l'intervention (S). État contradictoire mensuel (M).
- À retirer : « Ordres de travail » et « Préventif » du menu Maintenance, regroupés sous une seule entrée « Entretien interne », affichée seulement s'il existe des véhicules propres (S). Sinon, les marquer « non repris ».

Preuves : `src/components/Maintenance/ImmobilisationsView.tsx`, `InterventionsLoueurView.tsx`, `MaintenanceView.tsx`, `ActionOrdre.tsx`, `FormulaireOrdre.tsx`, `FormulairePlanning.tsx` (écritures directes) ; fonctions `declarer_immobilisation`, `cloturer_immobilisation`, `demander_intervention_loueur`, `valider_remise_en_service` ; absence de `immobilisation`, `retour_atelier`, `intervention_loueur` dans `CHAMPS` de `SaisieMetier.tsx`.

### 3.14 Pneus

a) Les pneus sont à la charge de KOGON. Suivre chaque pneu, de l'achat à la réforme, et son coût au kilomètre.

b) Module riche : registre individuel, montage, démontage, permutation, inspection détaillée, envoi en intervention et retour, proposition d'immobilisation, réforme, transfert, performance.

c) Dix espaces dans un seul écran : c'est beaucoup pour un mécanicien. La fiche FPN ne couvre que l'inspection et demande des mesures en texte codé. Le montage et la permutation, qui déterminent le coût par engin, n'ont aucun papier. « Pneus » est une entrée isolée du menu, hors du groupe Maintenance, alors que le visa est celui du chef de maintenance.

d) Fiches.
- Inspection des pneus (FPN, recentrée). Fiche de terrain. Remplie par le mécanicien, visée par le chef de maintenance. Imprimée préremplie depuis l'engin (une ligne par position montée). Saisie depuis Pneus. Alimente pression, profondeur de sculpture, constats.
- Mouvement de pneu (à créer, code proposé FPM). Fiche à double contrôle. Montage, démontage, permutation : pneu, engin, position, compteur. Signée par le mécanicien et par le chef de maintenance. Imprimée préremplie depuis l'engin ou depuis le pneu. Alimente les positions et le kilométrage du pneu. Quand le pneu sort du magasin, le bon de sortie FST est la même feuille (un seul papier, deux effets).
- Procès-verbal de réforme (document officiel, voir section 5).

e) Mécanicien (papier), agent de saisie, chef de maintenance (validation). La réforme est proposée par le chef de maintenance et signée par le Directeur.

f) Procès-verbal de réforme d'un pneu. État mensuel des pneus (montés, en stock, réformés, coût).

g) Changements.
- À corriger : remplacer les champs en texte codé de l'inspection par des cases (M).
- À ajouter : fiche FPM (M). Lien entre sortie de magasin et montage (M).
- À retirer : rien. Ranger « Pneus » dans le groupe Maintenance (S). Regrouper les dix espaces en quatre (parc, mouvements, inspections, réformes) à l'occasion (M).

Preuves : `src/components/Pneus/PneusView.tsx` (dix espaces), `EspacesPneus.tsx`, `FormulairesPneu.tsx` ; fonctions `monter_pneu`, `demonter_pneu`, `permuter_pneu`, `inspecter_pneu_detail`, `reformer_pneu` ; champs de `intervention_pneumatique` dans `SaisieMetier.tsx` (« Mesures (JSON) », « Constats (JSON) »).

### 3.15 Stocks

a) Tenir le magasin : pièces, pneus, consommables. Savoir ce qui est en stock et où c'est parti.

b) Registre des mouvements (entrée, sortie, transfert), réservations, lots et numéros de série, inventaire, valorisation.

c) Les trois fiches du magasin demandent de taper l'identifiant technique de l'article et du dépôt : un magasinier ne peut pas le faire. La fiche d'inventaire est commune avec les cuves. La fiche article s'écrit directement depuis l'écran.

d) Fiches.
- Bon de réception (FRE). Fiche à double contrôle. Rempli par le magasinier, signé par le livreur. Imprimé prérempli depuis le bon de commande (lignes attendues). Saisi depuis Stocks ou depuis la réception du bon de commande. Alimente l'entrée en stock et l'écart avec la commande. Validé par le logisticien.
- Bon de sortie (FST). Fiche à double contrôle. Rempli par le magasinier, signé par celui qui reçoit (mécanicien, chauffeur). Imprimé vierge (carnet) ou prérempli depuis une réservation. Alimente la sortie, rattachée à un engin.
- Bon de transfert (FTR). Fiche à double contrôle. Signé par le magasin de départ et le magasin d'arrivée.
- Feuille d'inventaire de magasin (FINV, recentrée sur le magasin). Fiche à double contrôle. Comptage par deux personnes, quantité théorique masquée sur le papier.

e) Magasinier (papier et saisie), logisticien (validation). L'écart d'inventaire est décidé, jamais ajusté d'office.

f) Procès-verbal d'inventaire annuel ou de fin de période (officiel). État de valorisation du stock.

g) Changements.
- À corriger : choix de l'article et du dépôt dans une liste, plusieurs lignes par bon (M). Écrire la fiche article par règle serveur (S).
- À ajouter : impression du bon de réception depuis le bon de commande (S). Feuille d'inventaire à l'aveugle (M).
- À retirer : la moitié « magasin » du formulaire d'inventaire commun (S).

Preuves : `src/components/Stock/StockView.tsx`, `FormulaireStock.tsx` (trois écritures directes), `LotsStock.tsx`, `ValorisationStock.tsx` ; fonctions `mouvement_stock`, `inventorier_stock`, `reserver_stock` ; champs « Article (identifiant) », « Depot (identifiant) » dans `SaisieMetier.tsx`.

### 3.16 Achats et fournisseurs

a) Acheter ce qu'il faut, au bon fournisseur, avec une approbation et une réception prouvées.

b) Bon de commande en brouillon, soumis, approuvé ou refusé par une autre personne, réceptionné, soldé. Fournisseurs au standard, consultations, évaluation.

c) La fiche FDEM demande un fournisseur et des lignes en texte codé : c'est un bon de commande déguisé, pas une demande de terrain. Il n'existe pas de vraie étape « demande » avant le bon de commande. Le bon de commande n'est pas un document signé et cacheté du moteur.

d) Fiche.
- Demande d'approvisionnement (FDEM). Fiche de terrain. Remplie par le demandeur (mécanicien, magasinier, chef de poste) : désignation, quantité, besoin, urgence. Visée par son responsable. Imprimée vierge (carnet). Saisie depuis Achats. Alimente une demande, qui devient ou non un bon de commande. Aucun fournisseur à ce stade.

e) Demande (terrain), bon de commande (logisticien), approbation (Directeur ou délégataire, selon un seuil à fixer), réception (magasinier, FRE), facture (comptable), paiement (3.20).

f) Bon de commande (officiel, signé). Lettre de consultation des fournisseurs, si utilisée.

g) Changements.
- À corriger : refaire FDEM comme une demande simple, à lignes multiples, sans fournisseur (M).
- À ajouter : étape « demande » avant le bon de commande (M). Bon de commande par le circuit officiel (S, dépend du moteur).
- À retirer : rien.

Preuves : `src/components/Purchases/PurchasesView.tsx`, `ActionBon.tsx` ; fonctions `enregistrer_bon_commande`, `soumettre_bon_commande`, `decider_bon_commande`, `receptionner_bon_commande` ; champs de `demande_approvisionnement` dans `SaisieMetier.tsx` (« Fournisseur », « Lignes (JSON) ») ; `src/components/Suppliers/SuppliersView.tsx`.

### 3.17 Moyens généraux et patrimoine

a) Suivre les biens de la société hors engins (mobilier, informatique, équipements).

b) Registre des biens et cycle par bien, dans un seul écran volumineux. Prévu au jalon J4.

c) Rangé sous « Stocks & Achats » alors que ce n'est ni l'un ni l'autre. Pas prioritaire pour J1 ni J2. Non examiné en détail.

d) Bon de remise d'un bien à un agent (à créer plus tard, fiche à double contrôle : remettant et receveur).

e) Logisticien (tenue), Directeur (sortie de l'actif).

f) Procès-verbal de sortie d'actif (plus tard).

g) Changements.
- À corriger : rien avant J3.
- À ajouter : rien avant J4.
- À retirer : rien. À déplacer en fin de menu, sous Administration (S).

Preuves : `src/components/MoyensGeneraux/MoyensGenerauxView.tsx` ; `docs/catalogue/README.md` (jalon J4).

### 3.18 Contrats : dossier contractuel, engagements, comités, tableau de bord du chargé de contrats

a) Tenir les contrats (CBG client, Neemba loueur), leurs tarifs par engin, leurs engagements, et le rapport de performance.

b) Dossier contractuel journalisé, tarifs par engin ou par catégorie, avenants, engagements comparés au réalisé, rapport de performance, comités avec ordre du jour et décisions.

c) Les comités et une partie des formulaires du contrat s'écrivent directement depuis l'écran. « Mon tableau de bord » est un tableau de bord de plus. Le rapport de performance a son propre imprimé, hors circuit de signature.

d) Aucune fiche de terrain. Les contrats et avenants signés sont des pièces à joindre.

e) Chargé de contrats (tenue), Directeur (signature des avenants et des rapports).

f) Rapport mensuel de performance du contrat (officiel). Procès-verbal de comité de contrat (officiel, signé des deux parties).

g) Changements.
- À corriger : écrire les comités par règle serveur (S). Passer le rapport de performance et le procès-verbal de comité par le circuit officiel (M).
- À ajouter : pièce jointe du contrat et de l'avenant signés (S).
- À retirer : « Mon tableau de bord » comme entrée de menu, fondu dans l'accueil selon le rôle (S).

Preuves : `src/components/Contrats/ContratsView.tsx`, `Formulaires.tsx` et `ComitesView.tsx` (écritures directes), `EngagementsView.tsx`, `DocumentRapport.tsx`, `MonPosteView.tsx`.

### 3.19 Facturation client : réconciliation mensuelle, facturation, recouvrement

a) Facturer CBG sur des tonnes et des kilomètres prouvés, et se faire payer.

b) Réconciliation par contrat et par période, un voyage dans une seule réconciliation. Facture numérotée à l'émission, signée par le Directeur seul, corrigée par avoir. Créances, relances, situation du recouvrement.

c) Le fond est bon. La forme officielle manque : la facture s'imprime par un gabarit à part, sans cachet tracé, sans retour du papier signé, sans archivage du scan. Rien ne lie à l'écran une ligne de facture à ses fiches de rotation : la promesse « chaque franc justifiable par une pièce » s'arrête au voyage.

d) Aucune fiche de terrain.

e) Chargé de contrats (réconciliation), comptable (facture), Directeur (signature et cachet), comptable (dépôt chez CBG, accusé de réception joint, relance).

f) Facture CBG, avoir, procès-verbal de réconciliation mensuelle, état mensuel de production annexé, lettre de relance.

g) Changements.
- À corriger : faire passer la facture et l'avoir par le circuit officiel (cachet, retour du papier signé, archivage) sans toucher aux règles de calcul (M).
- À ajouter : depuis une ligne de facture, descendre jusqu'aux voyages, puis aux fiches FR et aux tickets (M). Accusé de réception de CBG en pièce jointe (S).
- À retirer : rien.

Preuves : `src/components/Facturation/ReconciliationView.tsx`, `FacturesView.tsx`, `FactureImprimable.tsx`, `RecouvrementView.tsx`, `DossierFinancier.tsx` ; types de pièces limités dans `20261129110000_documents_complements.sql`.

### 3.20 Coûts fournisseurs : factures Neemba, évaluation Neemba, paiements, budgets, coûts

a) Contrôler ce que KOGON paie, d'abord à Neemba, et connaître le coût par engin et par tonne.

b) Facture Neemba saisie, confrontée aux heures pointées ou aux kilomètres, dans l'unité du tarif. Évaluation périodique du loueur. Paiements : SIGTB n'exécute rien, il enregistre préparation, autorisation et constat. Budgets, engagements budgétaires, dettes, export comptable. Coûts directs saisis.

c) Douze entrées sous « Contrats & Finance », mêlant client et fournisseurs : difficile à lire. Le contrôle de la facture Neemba repose sur des pointages et des immobilisations dont les fiches ne sont pas utilisables (3.10, 3.13) : le contrôle est juste, sa preuve est faible. L'écran Budgets est un seul fichier lourd qui porte quatre sujets.

d) Aucune fiche de terrain. Les factures reçues sont des pièces à joindre.

e) Chargé de contrats (saisie de la facture), comptable (contrôle), Directeur (contestation ou bon à payer), comptable (paiement constaté).

f) État contradictoire mensuel Neemba, lettre de contestation de facture, bon à payer, ordre de paiement.

g) Changements.
- À corriger : séparer le menu en « Client CBG » et « Fournisseurs et coûts » (S).
- À ajouter : pièce jointe de la facture reçue (S). Ordre de paiement et lettre de contestation par le circuit officiel (M).
- À retirer : rien.

Preuves : `src/components/Contrats/FacturesNeembaView.tsx`, `EvaluationLoueurView.tsx`, `Paiements/PaiementsView.tsx`, `Finance/FinanceView.tsx`, `Costs/CostsView.tsx`.

### 3.21 Ressources humaines : employés, présences, paie

a) Tenir le registre du personnel et les présences. La paie est un métier à part.

b) Employés au standard. Présences saisies par règle serveur, correction par nouvelle écriture. Paie : écran hérité de l'ancien outil.

c) La paie est le plus mauvais écran encore actif : approbation et « payé » en un clic, par la même personne, écrits directement, sans règle serveur ni journal. C'est une opération d'argent sans séparation des tâches. Les présences RH et le pointage des présences du poste sont deux saisies du même fait.

d) La feuille de présence du poste (FPR, voir 3.3) alimente les présences. Pas d'autre fiche.

e) Chef de poste (présence), responsable RH (contrôle). La paie reste hors SIGTB tant qu'elle n'est pas reprise.

f) Aucun pour l'instant.

g) Changements.
- À corriger : alimenter les présences RH depuis le pointage du poste, une seule saisie (M).
- À ajouter : rien.
- À retirer : « Paie » du menu, ou la marquer « non repris » et la passer en lecture seule (S). Décision du propriétaire (section 8).

Preuves : `src/components/HR/PayrollView.tsx`, `PayrollModal.tsx`, `PayrollDetailsModal.tsx` (mises à jour directes de `payroll_records`, statuts `approved` et `paid`), `AttendanceView.tsx`, `EmployeesView.tsx` ; fonction `pointer_presence` du poste.

### 3.22 Santé, sécurité, environnement : incidents, prévention

a) Consigner tout événement de sécurité, le traiter, et prévenir.

b) Incident déclaré par règle serveur, rattaché à un voyage, un engin ou un site, avec gravité et actions correctives. Prévention : équipements de protection, registre des risques, plans de prévention, inspections.

c) Quatre fiches (sécurité, accident, incident, environnement) appellent la même déclaration avec un type différent, et aucune n'a d'écran de saisie. Quatre papiers presque identiques, c'est la garantie que l'agent prendra le mauvais. L'écran Prévention est très volumineux pour un sujet prévu en J4. Le groupe « RH & Sécurité » mêle paie et accidents.

d) Fiches.
- Constat d'événement (fusion de FSEC, FINC et FENV ; code proposé FEV). Fiche de terrain. Remplie par tout agent témoin, visée par le chef de poste. Une case à cocher pour la nature (sécurité, matériel, environnement). Imprimée vierge (carnet au poste et dans chaque camion). Saisie depuis Incidents. Alimente la déclaration d'incident.
- Rapport d'accident (FACC). Fiche à double contrôle. Remplie par le chef de poste avec le chauffeur, signée des deux et du responsable HSE. Circonstances, dégâts, tiers, témoins, croquis. Imprimée vierge. Saisie depuis Incidents. Alimente l'incident de type accident et signale l'engin au Dispatch et à la Maintenance.

e) Déclaration immédiate (terrain), qualification (responsable HSE), actions correctives (chef d'exploitation), clôture motivée par une autre personne que le déclarant.

f) Rapport d'accident grave (officiel, signé du Directeur, pour l'assureur, le client ou l'administration). Bilan HSE mensuel.

g) Changements.
- À corriger : fusionner trois fiches en une, garder l'accident à part, leur donner un écran (M).
- À ajouter : rapport d'accident par le circuit officiel (S, dépend du moteur).
- À retirer : rien. Séparer le menu en « RH » et « HSE » (S).

Preuves : `src/components/Incidents/IncidentsView.tsx`, `Hse/HsePreventionView.tsx` ; branches `securite`, `accident`, `incident`, `environnement` de `saisir_ligne_fiche` (même fonction `declarer_incident`) ; absence de ces types dans `CHAMPS` de `SaisieMetier.tsx`.

### 3.23 Rapports et analyses

a) Rendre compte : au poste, à la journée, au mois, au client, au loueur.

b) Rapports calculés par le serveur (journalier, par poste, mensuel jour par jour, loueur, client), qui peuvent être figés. Coût direct par tonne. Trois écrans d'analyse de la flotte sur données réelles (santé, fiabilité, performance des chauffeurs). Capteurs et Environnement : écrans hérités.

c) Un rapport figé n'est ni signé ni cacheté : il ne peut pas être remis à CBG comme pièce officielle. « Capteurs IoT » est au menu sans matériel. « Environnement » lit des tables que rien n'alimente : l'écran sera toujours vide ou à zéro. Trois entrées séparées pour l'analyse de la flotte.

d) Aucune fiche.

e) Le rapport de poste est figé après la clôture du poste. Le rapport mensuel est figé après la validation de toutes les fiches du mois, puis part en signature.

f) État mensuel de production (pilote), rapport journalier, rapport de poste, rapport mensuel des coûts.

g) Changements.
- À corriger : faire de l'état mensuel de production le premier document officiel complet (M, pilote). Afficher sur le rapport le nombre de fiches non validées de la période (S).
- À ajouter : rien d'autre.
- À retirer : « Capteurs IoT » du menu (S), plus tard avec le matériel. « Environnement » du menu, ou marqué « non repris » (S). Trois entrées d'analyse fondues en une, à onglets (S).

Preuves : `src/components/Reports/ReportsView.tsx` (`figer_rapport`, types journalier, shift, mensuel, loueur, client), `Analyses/AnalysesFlotte.tsx`, `IoT/IoTDashboardView.tsx`, `ESG/ESGTrackingView.tsx` (tables `carbon_emissions`, `sustainability_kpis`, `waste_management`) ; modèle `RAPPORT-PROD` déclaré, jamais appelé par un écran.

### 3.24 Documents officiels et signatures (moteur documentaire)

a) Produire des documents numérotés, visés, signés, cachetés, dont le papier signé revient et s'archive.

b) Le moteur existe : modèles versionnés, circuits de visa et de signature, registre des cachets, délégations de signature limitées dans le temps, empreinte du contenu, journal des impressions, retour du document signé, archivage, réimpression identifiée.

c) Le moteur a été branché sur les fiches au lieu des documents officiels. Résultat : chaque fiche de terrain peut générer un « document » avec un second numéro, un circuit de visa et une case cachet, ce qui contredit le niveau « fiche de terrain, pas de cachet ». À l'inverse, les vrais documents officiels (facture, état mensuel, bon de commande, ordre de paiement) n'y passent pas. Dans la première version, tous les circuits étaient visés par le chef d'exploitation, même pour le carburant ou le magasin ; D-137 l'a corrigé (visa par module, circuits réglables, numérotation par modèle, feuille vierge sans document, documents de période sur données réelles). Il reste que la production d'un document de période n'est appelée par aucun écran, et que rien ne montre au Directeur « ce que je dois signer ».

d) Sans objet.

e) Circuit type d'un document officiel : (1) produit par le responsable du module depuis des données validées ; (2) visé par le responsable du module ; (3) signé et cacheté par le Directeur ; (4) le papier signé est scanné et rattaché ; (5) archivé. Un document ne peut pas être produit s'il reste des fiches non validées dans son périmètre, sauf mention visible.

f) Voir la section 5.

g) Changements.
- À corriger : réserver le moteur aux documents officiels et aux fiches à double contrôle qui le justifient ; une fiche de terrain garde son seul numéro (M). Donner un numéro à chaque feuille vierge imprimée, ce que D-137 a retiré (S). Les circuits de visa par module sont faits (D-137) : il reste à les vérifier avec le propriétaire.
- À ajouter : les modèles de la section 5 (M à L, par lots). « À signer » dans Mes validations (S).
- À retirer : la génération d'un second document numéroté pour une simple fiche de terrain (S).

Preuves : `supabase/migrations/20261129090000_documents_moteur.sql` (modèles créés pour chaque famille de fiche, circuit `operations_manager` pour tous, `director` avec cachet pour la famille « officiel »), `20261129110000_documents_complements.sql` (délégations, impressions, cachet), `src/components/Documents/DocumentsFiche.tsx`, `CachetsAdmin.tsx`, `DocumentImprimable.tsx`.

### 3.25 Paramètres

a) Administrer les comptes, les droits, la société, les référentiels.

b) Utilisateurs, organisations, affectations multisites, délégations, journal de connexion, référentiels et numérotation, réglages généraux, fiche de la société.

c) Des paramètres sont dispersés hors de Paramètres : sites, infrastructures, shifts, zones, catalogue des fiches, cachets, points du contrôle avant départ, tolérance de pesée, distances de référence. L'administrateur doit les chercher dans six menus.

d) Aucune fiche.

e) Administrateur seul ; toute modification journalisée.

f) Aucun.

g) Changements.
- À corriger : regrouper en Paramètres le catalogue des fiches, les cachets et délégations de signature, les horaires de poste, les sites et infrastructures, les points de contrôle avant départ, les distances de référence, la tolérance de pesée (M, par déplacements successifs).
- À ajouter : dans le catalogue, pour chaque fiche, le module propriétaire, le niveau, le rôle qui vise, le rôle qui valide, et l'état réel (S).
- À retirer : rien.

Preuves : `src/components/Settings/AdminSettingsView.tsx` (sept onglets), `Referentiels.tsx`, `ReglagesServeur.tsx`, `FicheSociete.tsx` ; emplacements actuels dans `src/components/Layout/menu.ts`.

---

## 4. Matrice des fiches

Niveaux : T = fiche de terrain (signature de l'agent et visa du chef sur papier, pas de cachet) ; D = fiche à double contrôle (deux signatures sur papier, valideur distinct dans SIGTB). Les documents officiels sont en section 5.

États réels : « configuration seule » = ligne du catalogue sans écran ; « formulaire non connecté » = la fiche se crée mais son écran de saisie n'a pas de champ ou ne peut pas être rempli par un agent ; « connecté mais incomplet » = la saisie atteint le module mais le papier, l'écran ou la règle de validation ne sont pas conformes au principe ; « opérationnel » = conforme aux quatre gestes. Aucune fiche n'est « opérationnelle » aujourd'hui au sens du principe du 2026-11-22 (ni QR code, ni scan joint à la fiche, ni gabarit commun).

### 4.1 Fiches conservées

| Code | Nom | Module propriétaire | Niveau | Remplie par | Visée par (papier) | Validée dans SIGTB par | Écran d'impression | Écran de saisie | Données alimentées | État réel aujourd'hui |
|---|---|---|---|---|---|---|---|---|---|---|
| FR | Rotation camion | Voyages et rotations | T | Chauffeur ou agent de terrain | Chef de poste | Chef d'exploitation | Dispatch (lot du poste), voyage (une feuille) | Voyages et rotations | Étapes du voyage, compteur départ et arrivée, numéro du ticket CBG | Connecté mais incomplet : papier différent de l'écran, deux gabarits |
| FP | Pointage des engins | Flotte | T | Opérateur ou agent de terrain | Chef de poste | Chef de flotte | Flotte, poste | Flotte | Heures de marche, arrêts, base du contrôle Neemba | Connecté mais incomplet : rangée sous deux modules différents |
| FKM | Relevé kilométrique hors rotation | Kilométrage | T | Agent de terrain | Chef de flotte | Chef d'exploitation | Engin | Kilométrage | Relevés de compteur hors rotation | Connecté mais incomplet : formulaire générique, doublon avec l'écran |
| FAV | Contrôle avant départ | Flotte | T | Chauffeur | Chef de poste | Chef de flotte | Engin, carnet vierge | Flotte (contrôles avant départ) | Contrôle de départ, blocage au Dispatch | Formulaire non connecté : la liste des points n'est pas saisie |
| FCS | Rapport de fin de poste | Postes de travail | T | Chef de poste sortant | Chef de poste entrant | Chef d'exploitation | Poste | Poste | Consignes, rapport, clôture | Connecté mais incomplet : trois champs libres, doublon de la clôture |
| FC | Distribution de carburant | Carburant | D | Pompiste ; chaque chauffeur servi signe | Chef de poste | Logisticien | Cuve (par poste) | Distribution aux engins | Sorties de cuve, consommation par engin | Connecté mais incomplet : la plus avancée ; doublon avec le plein direct |
| FCB-L | Réception de carburant | Carburant | D | Pompiste ; le livreur CBG signe | Logisticien | Comptable | Livraison attendue | Livraisons | Réception en cuve, écart avec le bon | Connecté mais incomplet : doublon avec l'écran |
| FIMM | Immobilisation | Maintenance | T | Chef de poste ou agent | Chef de maintenance | Chef de maintenance | Engin, carnet vierge | Immobilisations | Ouverture de l'immobilisation, cause, imputation | Formulaire non connecté : aucun champ |
| FM | Demande d'intervention à Neemba (à renommer) | Maintenance | D | Chef de maintenance ; Neemba accuse réception | Chef de maintenance | Chef d'exploitation | Immobilisation | Interventions Neemba | Demande, délai contractuel | Formulaire non connecté : aucun champ |
| FRET | Remise en service | Maintenance | D | Technicien Neemba et chef de maintenance | Chef de maintenance | Chef d'exploitation (autre que le saisisseur) | Immobilisation ouverte | Immobilisations | Clôture de l'immobilisation, heures bloquées, remise en service | Formulaire non connecté : aucun champ |
| FPN | Inspection des pneus | Pneus | T | Mécanicien | Chef de maintenance | Chef de maintenance | Engin | Pneus | Pression, sculpture, constats | Connecté mais incomplet : mesures en texte codé |
| FACC | Rapport d'accident | HSE | D | Chef de poste et chauffeur | Responsable HSE | Chef d'exploitation | Carnet vierge | Incidents | Incident de type accident, signalement de l'engin | Formulaire non connecté : aucun champ |
| FDEM | Demande d'approvisionnement | Achats | T | Demandeur | Son responsable | Logisticien | Carnet vierge | Achats | Demande d'achat | Formulaire non connecté : exige fournisseur et lignes codées |
| FRE | Bon de réception | Stocks | D | Magasinier ; le livreur signe | Logisticien | Comptable | Bon de commande | Stocks, réception du bon | Entrée en stock, écart avec la commande | Formulaire non connecté : identifiants techniques à taper |
| FST | Bon de sortie | Stocks | D | Magasinier ; le receveur signe | Logisticien | Logisticien | Réservation, carnet vierge | Stocks | Sortie rattachée à un engin | Formulaire non connecté : identifiants techniques à taper |
| FTR | Bon de transfert | Stocks | D | Magasinier de départ et d'arrivée | Logisticien | Logisticien | Stocks | Stocks | Transfert entre dépôts | Formulaire non connecté : identifiants techniques à taper |
| FINV | Inventaire de magasin (recentré) | Stocks | D | Deux compteurs | Logisticien | Comptable | Dépôt | Stocks | Inventaire, écart à décider | Formulaire non connecté : mélange cuve et magasin, identifiants à taper |

Quand la même personne porte deux rôles sur un petit site, la règle reste : celui qui valide dans SIGTB n'est pas celui qui a saisi. Le rôle valideur indiqué est la valeur par défaut ; il se règle dans le catalogue.

### 4.2 Fiches à créer

| Code proposé | Nom | Module propriétaire | Niveau | Remplie par | Visée par | Validée par | Impression | Saisie | Données alimentées | Raison |
|---|---|---|---|---|---|---|---|---|---|---|
| FER | Écart de rotation | Voyages et rotations | D | Agent de saisie ou chargé de contrats | Chef de poste concerné | Chef d'exploitation | Anomalies et écarts | Anomalies et écarts | Décision motivée sur l'écart | Aujourd'hui l'écart se règle à l'écran, sans trace signée du terrain |
| FPR | Feuille de présence du poste | Postes de travail | T | Chef de poste ; chaque agent émarge | Chef de poste | Chef d'exploitation | Poste | Poste | Présences du poste, présences RH | Preuve de l'effectif ; évite la double saisie RH |
| FJC | Inventaire de cuve | Carburant | D | Pompiste et second agent | Logisticien | Comptable | Cuve | Cuves et inventaires | Inventaire de cuve, écart à décider | Sépare la cuve du magasin ; comptage à l'aveugle |
| FTC | Transfert de carburant | Carburant | D | Responsables des deux cuves | Logisticien | Logisticien | Cuve de départ | Cuves et inventaires | Transfert entre cuves | Mouvement à risque sans papier aujourd'hui |
| FPM | Mouvement de pneu | Pneus | D | Mécanicien | Chef de maintenance | Chef de maintenance (autre que le saisisseur) | Engin ou pneu | Pneus | Montage, démontage, permutation, compteur | Le geste qui engage le coût n'a aucun papier |
| FEV | Constat d'événement | HSE | T | Tout agent témoin | Chef de poste | Responsable HSE | Carnet vierge | Incidents | Incident (sécurité, matériel, environnement) | Remplace trois fiches presque identiques |

### 4.3 Fiches à supprimer ou à fusionner

| Code | Nom | Sort proposé | Raison |
|---|---|---|---|
| FCBG | Collecte des tickets CBG | Supprimer comme fiche de saisie | Le numéro du ticket est déjà sur la FR ; le poids officiel vient du relevé CBG. Une troisième saisie du même ticket crée des écarts artificiels. Un bordereau imprimé sans saisie suffit si le dépôt en a l'usage. |
| FSEC | Constat de sécurité | Fusionner dans FEV | Même contenu et même règle que FINC et FENV. |
| FINC | Incident | Fusionner dans FEV | Idem. |
| FENV | Constat environnemental | Fusionner dans FEV | Idem. |
| FINV (partie cuve) | Inventaire | Scinder : cuve vers FJC | Un pompiste et un magasinier ne comptent pas la même chose ni avec le même papier. |
| FKM (usage en rotation) | Relevé kilométrique | Restreindre au hors rotation | Le compteur de la rotation est sur la FR. |

Bilan : 21 familles aujourd'hui. Après revue : 17 conservées (dont FINV recentrée et FM renommée), 6 créées, 4 retirées (FCBG, FSEC, FINC, FENV). Total 23.

Preuves : `fiches_catalogue` dans `supabase/migrations/20261122100000_catalogue_fiches.sql` ; `CHAMPS` et rendu dans `src/components/Fiches/SaisieMetier.tsx` ; `SaisiesFiche.tsx` (pointage, carburant) et `PagesFiche.tsx` (rotation) ; `saisir_ligne_fiche` dans `20261129130000_fiches_toutes.sql`.

---

## 5. Matrice des documents officiels et des circuits de signature

Règle commune : produit par SIGTB depuis des données validées ; numéro unique ; visa du responsable du module ; signature et cachet du Directeur Général ; retour du papier signé (scan rattaché) ; archivage. Une délégation de signature limitée dans le temps est possible (le mécanisme existe).

| Document | Module | Produit par | Depuis quelles données validées | Visa | Signature et cachet | Destinataire | État aujourd'hui |
|---|---|---|---|---|---|---|---|
| État mensuel de production (pilote) | Rapports | Chargé de contrats | Rotations validées, tonnages CBG rapprochés, kilomètres validés de la période | Chef d'exploitation | Directeur Général | CBG, annexe de la facture | Rapport mensuel calculé et figeable ; modèle déclaré ; pas de circuit branché |
| État des tickets CBG rapprochés | Pesée CBG | Chargé de contrats | Rapprochement arrêté de la période | Chef d'exploitation | Directeur Général | CBG | Modèle déclaré ; aucun écran ne le produit |
| Procès-verbal de réconciliation mensuelle | Facturation | Chargé de contrats | Réconciliation arrêtée | Comptable | Directeur Général | Interne, CBG si contradictoire | Réconciliation en place ; pas de document |
| Facture CBG | Facturation | Comptable | Réconciliation arrêtée, tarifs du contrat | Comptable | Directeur Général | CBG | Facture en place, signature réservée au Directeur ; imprimé hors moteur, sans cachet tracé ni retour du signé |
| Avoir | Facturation | Comptable | Facture d'origine | Comptable | Directeur Général | CBG | Idem facture |
| Lettre de relance | Recouvrement | Comptable | Créance échue | Comptable | Directeur Général | CBG | Relances enregistrées ; pas de document |
| Lettre de réclamation sur ticket | Pesée CBG | Chargé de contrats | Écart décidé, fiche FER | Chef d'exploitation | Directeur Général | CBG | Absent |
| État contradictoire mensuel par engin (heures de marche, heures d'immobilisation, kilomètres) | Maintenance et Flotte | Chargé de contrats | Pointages FP validés, immobilisations clôturées (FRET), kilomètres validés | Chef de flotte, puis chef de maintenance | Directeur Général ; contresigné par Neemba si elle l'accepte | Neemba | Absent ; les données existent |
| Lettre de contestation de facture Neemba | Coûts fournisseurs | Chargé de contrats | Contrôle de la facture, état contradictoire | Comptable | Directeur Général | Neemba | Contrôle en place ; pas de document |
| Procès-verbal de mise à disposition et de restitution d'engin | Flotte | Chef de flotte | Fiche de l'engin, compteur, horamètre, pneus | Chef de flotte | Directeur Général ; contresigné par Neemba | Neemba | Absent |
| Procès-verbal d'inventaire de carburant (fin de période) | Carburant | Logisticien | Fiches FJC validées, écarts décidés | Logisticien | Directeur Général | Interne, comptabilité | Inventaire en place ; pas de document |
| Procès-verbal d'inventaire de magasin | Stocks | Logisticien | Fiches FINV validées, écarts décidés | Logisticien | Directeur Général | Interne, comptabilité | Idem |
| Procès-verbal de réforme de pneu | Pneus | Chef de maintenance | Pneu, historique, dernière inspection | Chef de maintenance | Directeur Général | Interne | Réforme en place ; pas de document |
| Bon de commande | Achats | Logisticien | Demande approuvée | Logisticien | Directeur Général ou délégataire | Fournisseur | Circuit en place ; pas de document signé |
| Ordre de paiement | Paiements | Comptable | Facture contrôlée, bon à payer | Comptable | Directeur Général | Banque (exécution hors SIGTB) | Circuit en place ; pas de document signé |
| Rapport mensuel de performance du contrat | Contrats | Chargé de contrats | Engagements comparés au réalisé | Chef d'exploitation | Directeur Général | CBG | Rapport en place, imprimé à part |
| Procès-verbal de comité de contrat | Contrats | Chargé de contrats | Comité tenu, décisions | Chef d'exploitation | Directeur Général ; contresigné par le partenaire | CBG ou Neemba | Comités en place ; pas de document |
| Rapport d'accident grave | HSE | Responsable HSE | Fiche FACC validée, actions correctives | Chef d'exploitation | Directeur Général | Assureur, client, administration | Absent |
| Rapport de poste et rapport journalier | Rapports | Chef d'exploitation | Poste clôturé et validé | Chef d'exploitation | Pas de cachet (contrôle interne) | Direction | Calculés et figeables |

Ce qui existe déjà et se réutilise sans reconstruction : numérotation des documents, empreinte du contenu, circuits ordonnés, registre des cachets, délégations, journal des impressions, retour du signé, archivage. D-137 y ajoute les circuits par module, la numérotation par modèle, la correction et l'annulation d'un document, et la production d'un document de période sur données réelles. Ce qui manque : les modèles ci-dessus (seuls existent l'état des tickets CBG, le rapport de production, le contrôle de pesée et le procès-verbal de poste), et le branchement de chaque écran sur le moteur.

Preuves : `documents_modeles` (`ETAT-CBG`, `RAPPORT-PROD`, `CONTROLE-PESEE`), `documents_circuits`, `signer_document`, `rattacher_document_signe`, `archiver_document`, `deleguer_signature` dans `supabase/migrations/20261129090000_documents_moteur.sql` et `20261129110000_documents_complements.sql` ; seuls appels de `generer_document` côté écran : `DocumentsFiche.tsx`, `DocumentsVoyage.tsx`, `CatalogueFichesView.tsx`.

---

## 6. Réorganisation proposée du menu

### Avant (75 entrées)

Tableau de bord ; Mes validations ; Centre de pilotage ; Exploitation (8 : suivi GPS, intelligence flotte, historique des trajets, géorepérage, sites, shifts, infrastructures, centre des décisions) ; Planification ; Postes de travail ; Dispatch ; Voyages & Rotations ; Kilométrage ; Fiches terrain ; Catalogue des fiches ; Pesée CBG ; Opérations transport (11, dont 7 renvois) ; Flotte (4) ; Carburant (6) ; Maintenance (4) ; Pneus ; Stocks & Achats (4) ; Contrats & Finance (12) ; RH & Sécurité (6) ; Reporting & Analyse (7) ; Paramètres.

### Après (49 entrées)

| Groupe | Entrées | Ce qui change |
|---|---|---|
| Accueil | Tableau de bord ; Mes validations ; Centre de pilotage ; Centre des décisions | Le centre des décisions remonte. La « vue générale » des opérations disparaît. |
| Exploitation | Planification ; Postes de travail ; Dispatch ; Voyages et rotations ; Kilométrage ; Pesée CBG ; Anomalies et écarts ; Journal des événements ; Contrôles et clôtures | Chaque écran porte « Imprimer une fiche » et « Saisir une fiche ». Fiches terrain, Catalogue et les 7 renvois sont retirés. |
| Flotte | Véhicules et engins ; Pointage des engins ; Contrôles avant départ ; Chauffeurs (habilitations en onglet) ; Papiers des véhicules | Pointage et contrôles avant départ arrivent ici. |
| Carburant | Livraisons et factures CBG ; Cuves, réceptions et inventaires ; Distribution aux engins ; Analyse et anomalies | Jauges connectées retirées (plus tard). Analyse et anomalies fusionnées. |
| Maintenance et pneus | Immobilisations ; Interventions Neemba ; Pneus ; Entretien interne (si véhicules propres) | Pneus rejoint le groupe. Ordres de travail et préventif fusionnés. |
| Stocks et achats | Stocks ; Achats ; Fournisseurs | Moyens généraux sort du groupe. |
| Client CBG | Dossier contractuel ; Engagements et rapport ; Comités de contrat ; Réconciliation mensuelle ; Facturation ; Recouvrement | Le groupe finance est coupé en deux. |
| Fournisseurs et coûts | Contrôle des factures Neemba ; Évaluation Neemba ; Paiements fournisseurs ; Budgets et comptabilité ; Coûts | « Mon tableau de bord » fondu dans l'accueil. |
| HSE | Incidents et accidents ; Prévention | Séparé de la RH. |
| Ressources humaines | Employés ; Présences | Paie retirée ou marquée « non repris ». |
| Rapports | Rapports ; Coût direct par tonne ; Analyses de la flotte | Trois analyses fondues. Capteurs et Environnement retirés. |
| Administration | Moyens généraux et patrimoine ; Paramètres | Paramètres reçoit : catalogue des fiches, cachets et délégations de signature, horaires de poste, sites et infrastructures, points de contrôle, distances de référence, tolérance de pesée. |

Entrées retirées sans remplacement immédiat, avec la mention « plus tard » : suivi GPS, intelligence flotte, historique des trajets, géorepérage, jauges connectées, capteurs IoT (matériel à choisir).

Aucun écran n'est supprimé du code par cette réorganisation : une entrée retirée du menu reste atteignable par son adresse tant qu'une décision ne la retire pas.

Preuves : `src/components/Layout/menu.ts` (`MENU`, `ALIAS_MENU`) ; `src/App.tsx` (table des écrans).

---

## 7. Plan de réalisation en lots courts

Rappel de la règle en vigueur : depuis la première saisie réelle, tout déploiement en production demande l'accord du propriétaire, par version regroupée, avec notes de version. Les lots ci-dessous sont des unités de développement ; le regroupement en versions reste au choix du propriétaire.

### Jalon J1 : recette CBG

| Lot | Contenu | Taille | Dépendances |
|---|---|---|---|
| 1. Menu | Retirer Fiches terrain, Catalogue, les 7 renvois d'Opérations transport et les 6 entrées sans matériel. Catalogue et cachets en Paramètres. Remettre « en construction » les familles sans écran. | S | Aucune |
| 2. Socle commun des fiches | Quatre états visibles. Gabarit unique pour l'impression et la saisie. Numéro par feuille et QR code. Trace d'impression (qui, quand, pour quel agent, depuis quel objet). Scan ou photo joint à la fiche. Composants « Imprimer une fiche », « Saisir une fiche », « Fiche n° … » cliquable. Validation par une autre personne ; donnée « en attente » avant validation. | L | Lot 1 |
| 3. Pilote FR | Fiche de rotation dans Dispatch (impression du lot) et Voyages (saisie). Colonnes définitives. Lien depuis voyage et kilométrage. Règle de priorité entre avancement manuel et fiche. | M | Lot 2 ; modèle papier validé par le propriétaire |
| 4. Une seule porte pour le ticket CBG | Ticket noté sur la FR ; relevé CBG importé ; rattachement direct réservé à la correction motivée. Retrait de FCBG et de la « fiche KOGON » séparée. Fiche d'écart FER. | M | Lot 3 |
| 5. Pilote document officiel : état mensuel de production | Écran qui produit l'état depuis le rapport mensuel (la règle serveur de D-137 existe), circuit chef d'exploitation puis Directeur, cachet, retour du signé, archivage. « À viser » et « à signer » dans Mes validations. | M | Lot 2 pour les fiches validées ; cachet et en-tête fournis |
| 6. Facture CBG dans le circuit officiel | Facture, avoir, état des tickets rapprochés, procès-verbal de réconciliation par le moteur. Descente de la ligne de facture jusqu'aux fiches et aux tickets. | M | Lot 5 |
| 7. Poste et départ | Feuille de présence FPR, rapport de fin de poste FCS dans le poste, contrôle avant départ FAV avec ses points, relevé FKM hors rotation. Clôtures ordonnées. | M | Lot 2 |

### Jalon J2 : coûts

| Lot | Contenu | Taille | Dépendances |
|---|---|---|---|
| 8. Pilote FC | Distribution de carburant dans le module Carburant. Une seule règle : sortie de stock à la validation. Le plein direct devient une ligne de FC ou un dépannage motivé. | M | Lot 2 |
| 9. Carburant complet | Réception FCB-L, inventaire de cuve FJC, transfert FTC, procès-verbal d'inventaire. | M | Lot 8, lot 5 |
| 10. Pilote FRET | Remise en service dans Immobilisations, avec FIMM et la demande FM. Pièce jointe du rapport Neemba. | M | Lot 2 |
| 11. Engins loués et Neemba | Pointage FP dans la Flotte. État contradictoire mensuel par engin. Lettre de contestation. Procès-verbal de mise à disposition. | M | Lots 10 et 5 |
| 12. Pneus | Inspection FPN en cases, mouvement FPM lié à la sortie de magasin, procès-verbal de réforme. | M | Lot 2 |
| 13. Magasin et achats | Demande FDEM, bons FRE, FST, FTR, inventaire FINV à l'aveugle. Bon de commande et ordre de paiement officiels. | L | Lots 2 et 5 |
| 14. HSE | Constat FEV, rapport d'accident FACC, rapport d'accident grave officiel. | M | Lots 2 et 5 |

### Jalon J3 : pilotage

| Lot | Contenu | Taille | Dépendances |
|---|---|---|---|
| 15. Accueil unique | Un tableau de bord selon le rôle ; fusion des vues ; Mes validations complète. | M | Lots 5 et 2 |
| 16. Rapports | Rapport de poste et rapport journalier adossés aux fiches validées ; compteur des fiches non rentrées par période. | S | Lot 7 |
| 17. Paramètres regroupés | Déplacement des référentiels dispersés. Écritures directes restantes passées en règles serveur (habilitations, infrastructures, comités, distances de référence). | M | Aucune |
| 18. Écrans hérités | Paie retirée ou en lecture seule ; Environnement et Capteurs retirés ; présences RH alimentées par le poste. | S | Décision du propriétaire |

Plus tard, sur déclencheur : lecture automatique des tickets, application mobile hors ligne, signature électronique qualifiée, GPS et capteurs, portails Neemba et CBG.

---

## 8. Ce que le propriétaire doit fournir ou décider

| N° | Point | Valeur par défaut proposée |
|---|---|---|
| 1 | Les modèles papier utilisés aujourd'hui sur site (rotation, carburant, remise en service) | À défaut, les gabarits sont dessinés depuis les colonnes de la section 4 et soumis avant le lot 3. |
| 2 | L'en-tête, le logo, les mentions légales et l'image du cachet de la société | À défaut, en-tête tiré de la fiche société ; case « cachet » vide à tamponner à la main. |
| 3 | Qui saisit les fiches dans SIGTB | Le chargé de contrats pour FR et FP ; le logisticien ou son agent pour le carburant et le magasin ; le chef de maintenance pour FIMM et FRET. Le valideur est toujours une autre personne. |
| 4 | Une fiche de rotation par camion et par poste, ou par rotation | Par camion et par poste, plusieurs lignes (règle déjà en place). |
| 5 | Le plein de carburant sans fiche | Supprimé comme voie normale ; gardé comme dépannage avec motif, soumis à la même validation. |
| 6 | La fiche FCBG de collecte des tickets | Supprimée ; le ticket est noté sur la FR et scanné sur le voyage. |
| 7 | La fusion des fiches sécurité, incident et environnement en un seul constat | Fusion acceptée ; l'accident reste à part. |
| 8 | Le contrôle avant départ : saisir toutes les fiches ou seulement celles qui portent un défaut | Toutes les fiches sont archivées en papier ; seules celles avec défaut sont saisies. À confirmer selon l'exigence de CBG. |
| 9 | Le délai accepté entre le poste et la saisie, puis entre la saisie et la validation | Aucun seuil inventé : la liste des fiches imprimées et non rentrées s'affiche par poste. Le seuil d'alerte est à donner. |
| 10 | Le seuil d'approbation des bons de commande et la délégation en l'absence du Directeur | Tout bon de commande est signé du Directeur ; délégation saisie au cas par cas, limitée dans le temps. |
| 11 | L'accord de Neemba pour contresigner l'état mensuel, la remise en service et la mise à disposition | À défaut d'accord, le document est signé par KOGON seul et transmis à Neemba, avec la date de transmission. |
| 12 | Le sort de la paie | Retirée du menu ; la paie reste hors SIGTB jusqu'à décision de la reprendre. |
| 13 | L'existence de véhicules propres à KOGON entretenus en interne | À défaut de réponse, « Ordres de travail » et « Préventif » sont marqués « non repris » et retirés du menu. |
| 14 | Le moyen de scanner sur site (scanner de bureau ou téléphone) | Photo par téléphone depuis le navigateur, une image par feuille. |
| 15 | L'ordre des quatre pilotes | FR, puis état mensuel de production, puis FC, puis FRET (ordre des jalons J1 puis J2). |
