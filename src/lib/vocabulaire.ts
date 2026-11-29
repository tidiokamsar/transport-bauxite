// Glossaire unique du vocabulaire affiche (lot S2 du mandat de
// simplification du 2026-11-29, D-259 proposee ; audit
// docs/simplification/01_AUDIT_COMPLEXITE.md section 7).
//
// Une seule table : terme technique ou interne -> mot du metier et definition
// courte. Les ecrans, les aides et le guide utilisateur y puisent ; un terme
// n'est pas redefini ailleurs. Les definitions decrivent les regles deja en
// vigueur (decisions du projet) : aucune regle n'est creee ici. Les termes
// reels du client (CBG, Neemba, rotation, tare, ticket, pointage, brut, net)
// sont conserves tels quels : `conserve: true`.
//
// Fichier pur (ni React ni Supabase), teste par vitest.

export interface EntreeGlossaire {
  /** Terme technique ou interne, tel qu'il apparaissait a l'ecran. */
  terme: string;
  /** Mot du metier a afficher a sa place. */
  metier: string;
  /** Definition courte, une phrase, pour une info-bulle ou le guide. */
  definition: string;
  /** Terme du client, garde a l'ecran (la definition reste utile au nouvel arrivant). */
  conserve?: boolean;
}

const e = (terme: string, metier: string, definition: string, conserve = false): EntreeGlossaire =>
  (conserve ? { terme, metier, definition, conserve } : { terme, metier, definition });

/** Termes techniques ou internes et leur equivalent metier. */
export const GLOSSAIRE = {
  // Termes demandes par le proprietaire (lot S2).
  reconciliation: e('Réconciliation', 'Vérification des pesées CBG',
    'Contrôle de la période avant facture : chaque voyage livré est confronté au relevé officiel CBG ; seul le tonnage confirmé est facturé.'),
  rapprochement: e('Rapprochement', 'Comparaison tickets CBG / relevés KOGON',
    'Mise en face du ticket officiel CBG et du relevé de l\'agent KOGON pour le même voyage ; une différence est signalée, jamais corrigée d\'office.'),
  cmup: e('CMUP', 'Prix moyen du carburant',
    'Coût moyen du litre dans une cuve, pondéré par les litres reçus et recalculé à chaque entrée, par devise ; il valorise le carburant distribué.'),
  perimetre: e('Périmètre', 'Sites autorisés',
    'Sites que votre compte peut voir et saisir ; un compte rattaché à aucun site travaille sur tous les sites.'),
  niveauVerite: e('Niveau de vérité', 'Fiabilité',
    'Dit si un chiffre est officiel, validé, saisi, estimé ou absent ; seul un chiffre officiel ou validé entre dans une facture.'),
  sourceAB: e('Source A / source B', 'Ticket CBG / relevé KOGON',
    'Les deux origines d\'une pesée : le ticket officiel de CBG et le relevé de l\'agent KOGON, qui ne pèse jamais lui-même.'),

  // Termes relevés par l'audit (section 7), proposition en mots du metier.
  shift: e('Shift', 'Poste', 'Période de travail d\'une équipe (jour ou nuit) sur un site.'),
  dispatch: e('Dispatch', 'Affectation des camions', 'Choix du camion, du chauffeur et de la chargeuse pour chaque voyage ; le système propose, une personne décide.'),
  provisoire: e('Provisoire', 'Pas encore vérifié avec CBG', 'Tonnage déclaré ou livré, pas encore confirmé par la comparaison avec le ticket CBG : il ne compte pas encore pour la facture.'),
  retenu: e('Retenu', 'Confirmé par CBG', 'Tonnage confirmé par la comparaison avec le ticket CBG : c\'est la seule base facturable.'),
  ecart: e('Écart', 'Différence constatée', 'Différence entre deux valeurs qui devraient concorder ; elle est signalée et décidée par une personne.'),
  anomalie: e('Anomalie', 'Problème à vérifier', 'Situation repérée par le système qu\'une personne doit examiner.'),
  cloture: e('Clôture', 'Fin de poste ou fin de mois', 'Arrêt des saisies d\'une période ; ce qui est clos ne change plus que par une correction tracée.'),
  journal: e('Journal', 'Historique', 'Liste datée de ce qui s\'est passé ; une correction s\'ajoute, elle n\'efface rien.'),
  serveur: e('Serveur, fonction serveur', 'Le système', 'Les contrôles et les calculs faits par SIGTB lui-même, quel que soit l\'écran utilisé.'),
  referentiel: e('Référentiel', 'Listes de base', 'Listes communes à tous les écrans : sites, engins, chauffeurs, articles.'),
  habilitation: e('Habilitation', 'Permis et autorisations', 'Permis et autorisations d\'un chauffeur, avec leurs dates de validité.'),
  avoir: e('Avoir', 'Facture de correction', 'Document qui annule ou réduit une facture émise ; la facture d\'origine n\'est jamais modifiée.'),
  engagement: e('Engagement', 'Objectifs prévus au contrat', 'Ce que le contrat prévoit (volumes, disponibilités), comparé au réalisé.'),
  recouvrement: e('Recouvrement', 'Suivi des paiements de CBG', 'Suivi de ce que CBG doit encore et des relances.'),
  immobilisation: e('Immobilisation', 'Engin à l\'arrêt', 'Période pendant laquelle un engin ne peut pas travailler (panne, accident, attente du loueur).'),
  geofencing: e('Géorepérage', 'Zones du site', 'Zones dessinées sur le site (chargement, déchargement, parc) qui servent à repérer les passages.'),
  jumeau: e('Jumeau numérique', 'Carte du site', 'Carte du site avec la dernière position connue de chaque engin et son heure.'),
  simulation: e('Simulation', 'Essai sans effet', 'Calcul d\'essai : rien n\'est enregistré comme réel ni mêlé aux chiffres réels.'),
  delegation: e('Délégation', 'Remplacement temporaire', 'Droits d\'une personne confiés à une autre pendant une période.'),
  derogation: e('Dérogation', 'Exception autorisée', 'Exception à une règle, acceptée avec un motif écrit.'),
  separationTaches: e('Séparation des tâches', 'Validation par une autre personne', 'Celui qui saisit ne valide pas sa propre saisie.'),
  gabarit: e('Gabarit', 'Modèle de fiche', 'Mise en page d\'une fiche papier à imprimer et à saisir.'),
  module: e('Module', 'Rubrique', 'Partie de SIGTB (voyages, carburant, finance...) à laquelle un droit donne accès.'),
  synchronisation: e('Synchronisation', 'Envoi au retour du réseau', 'Une saisie faite sans réseau est gardée sur l\'appareil puis envoyée dès que le réseau revient.'),
  centreDecisions: e('Centre des décisions', 'Alertes à traiter', 'Liste des alertes et événements qui attendent une décision.'),
  statutAdministratif: e('Statut administratif', 'Dossier complet ou incomplet', 'Dit si les pièces d\'une rotation (fiche, ticket, relevé) sont toutes là.'),
  dossierTransversal: e('Dossier transversal', 'Tout sur ce voyage', 'Toutes les pièces et opérations liées à un voyage, sur une seule page.'),
  ventilation: e('Ventilation', 'Répartition', 'Partage d\'un montant entre plusieurs lignes ou engins.'),
  cycle: e('Cycle', 'Durée d\'un tour', 'Temps d\'un tour complet : aller, chargement, retour.'),
  horametre: e('Horamètre', 'Compteur d\'heures', 'Compteur d\'heures de marche d\'un engin.'),

  // Termes du client, conserves a l'ecran.
  cbg: e('CBG', 'CBG', 'Client facturé ; il assure la pesée officielle.', true),
  neemba: e('Neemba', 'Neemba', 'Loueur des engins.', true),
  rotation: e('Rotation', 'Rotation', 'Un aller-retour d\'un camion entre le chargement et le déchargement.', true),
  tare: e('Tare', 'Tare', 'Poids du camion à vide.', true),
  ticket: e('Ticket', 'Ticket', 'Ticket de pesée officiel remis par CBG.', true),
  pointage: e('Pointage', 'Pointage', 'Heures d\'un engin relevées sur la fiche de pointage.', true),
  brutNet: e('Brut, net', 'Brut, net', 'Poids du camion chargé (brut) ; poids de la bauxite seule (net = brut moins tare).', true),
} as const satisfies Record<string, EntreeGlossaire>;

export type CleGlossaire = keyof typeof GLOSSAIRE;

/** Mot du metier d'un terme du glossaire. */
export const motMetier = (cle: CleGlossaire): string => GLOSSAIRE[cle].metier;

/** Definition courte d'un terme du glossaire. */
export const definition = (cle: CleGlossaire): string => GLOSSAIRE[cle].definition;

/**
 * Noms complets des fiches papier (codes du catalogue des fiches ; noms des
 * gabarits de la base, docs/simplification/donnees/gabarits-fiches.json).
 * Le code reste affiche, entre parentheses et en petit, apres le nom.
 */
export const FICHES = {
  FACC: 'Rapport d\'accident',
  FAV: 'Contrôle avant utilisation',
  FC: 'Fiche de distribution de carburant',
  FCBG: 'Relevé de pesée de l\'agent KOGON',
  FCL: 'Fiche de réception en cuve',
  FCS: 'Fiche de clôture et passation de poste',
  FDEM: 'Demande de matériel ou d\'approvisionnement',
  FER: 'Fiche d\'écart de rotation',
  FEV: 'Constat d\'événement',
  FIMM: 'Fiche d\'immobilisation',
  FINV: 'Fiche d\'inventaire de magasin',
  FJC: 'Fiche d\'inventaire de cuve',
  FKM: 'Relevé kilométrique hors rotation',
  FM: 'Demande d\'intervention à Neemba',
  FP: 'Fiche de pointage d\'engin',
  FPM: 'Fiche de mouvement de pneu',
  FPN: 'Fiche d\'inspection pneumatique',
  FPR: 'Feuille de présence du poste',
  FR: 'Fiche de rotation du camion',
  FRE: 'Fiche de réception de commande',
  FRET: 'Fiche de remise en service',
  FRS: 'Fiche de retour en stock',
  FST: 'Fiche de sortie de stock',
  FTC: 'Fiche de transfert entre cuves',
  FTR: 'Fiche de transfert entre magasins',
} as const;

export type CodeFiche = keyof typeof FICHES;

/** « Fiche de rotation du camion (FR) » : nom complet, code entre parentheses. */
export const libelleFiche = (code: CodeFiche): string => `${FICHES[code]} (${code})`;

/** Nom complet d'une fiche a partir de son code, ou le code lui-meme s'il est inconnu. */
export const nomFiche = (code: string): string => (code in FICHES ? FICHES[code as CodeFiche] : code);
