// Aide contextuelle des ecrans quotidiens (lot S2 du mandat de
// simplification, D-261 proposee). Une phrase « A quoi sert cet ecran » et,
// quand elle est evidente, la « Prochaine etape ». Affichee sous le titre,
// toujours au meme endroit, sans fenetre ni tutoriel. Les phrases decrivent
// ce que l'ecran fait deja (aucune regle nouvelle) avec les mots du
// glossaire (lib/vocabulaire.ts).
//
// Cle = identifiant de vue du catalogue des routes. Ecrans retenus : les
// ecrans quotidiens mesures par l'audit (section 6.1), hors accueil et Mon
// travail (refaits par le lot D-258).

export interface AideEcran {
  /** A quoi sert cet ecran, une phrase. */
  aQuoiSert: string;
  /** Geste suivant, quand il est evident. */
  prochaineEtape?: string;
}

export const AIDES_ECRANS: Record<string, AideEcran> = {
  dispatch: {
    aQuoiSert: 'Choisir le camion, le chauffeur et la chargeuse de chaque voyage du poste. Le système propose, vous décidez.',
    prochaineEtape: 'Accepter ou modifier chaque recommandation, puis suivre les voyages dans Voyages & Rotations.',
  },
  trips: {
    aQuoiSert: 'Suivre les voyages du jour, de l\'affectation jusqu\'à l\'acceptation des tonnes.',
    prochaineEtape: 'Ouvrir un voyage pour enregistrer son étape suivante ou saisir sa fiche de rotation.',
  },
  'mon-poste-chef': {
    aQuoiSert: 'Suivre votre poste en cours : équipe, rotations, étapes à confirmer, consignes et clôture.',
    prochaineEtape: 'Confirmer les étapes déclarées par les tablettes ; en fin de service, clôturer le poste.',
  },
  'carte-evenements': {
    aQuoiSert: 'Voir sur la carte les incidents, les engins à l\'arrêt et les défauts, à l\'endroit où ils ont été déclarés.',
  },
  postes: {
    aQuoiSert: 'Ouvrir, suivre et clôturer les postes de travail (jour ou nuit) de chaque site.',
    prochaineEtape: 'Une fois le poste ouvert, affecter les camions dans Dispatch.',
  },
  kilometrage: {
    aQuoiSert: 'Contrôler les kilomètres de chaque voyage à partir des relevés de compteur.',
    prochaineEtape: 'Faire valider les distances en attente par une autre personne : seules les distances validées sont retenues.',
  },
  'tickets-cbg': {
    aQuoiSert: 'Recevoir les tickets officiels CBG et les comparer aux relevés de l\'agent KOGON. KOGON ne pèse pas : il relève.',
    prochaineEtape: 'Importer le relevé CBG, puis décider chaque différence signalée.',
  },
  'evenements-terrain': {
    aQuoiSert: 'Voir les événements remontés du terrain : déclarations des tablettes et passages repérés par GPS.',
    prochaineEtape: 'Qualifier chaque événement en attente ; son traitement se poursuit au Centre des décisions.',
  },
  'operations-controles': {
    aQuoiSert: 'Lancer les contrôles automatiques sur les voyages du jour et lire leurs constats avant la clôture du poste.',
    prochaineEtape: 'Corriger les voyages signalés, puis clôturer le poste dans Postes de travail.',
  },
  vehicles: {
    aQuoiSert: 'Retrouver chaque camion et engin : statut, contrat, documents et historique.',
  },
  immobilisations: {
    aQuoiSert: 'Suivre les engins à l\'arrêt : déclaration, durée, intervention du loueur et remise en service.',
    prochaineEtape: 'Arrêt imputé au loueur, partagé ou à déterminer : demander l\'intervention à Neemba (pas pour un arrêt imputé à KOGON ou à CBG) ; la remise en service se constate sur sa fiche.',
  },
  'interventions-loueur': {
    aQuoiSert: 'Suivre les demandes d\'intervention envoyées à Neemba et leurs délais.',
    prochaineEtape: 'Saisir la fin de l\'intervention, puis faire constater la remise en service.',
  },
  fuel: {
    aQuoiSert: 'Voir les pleins des engins ; chacun vient d\'une fiche de distribution validée.',
    prochaineEtape: 'Imprimer la fiche de distribution, la faire remplir, la saisir, puis la faire valider par une autre personne.',
  },
  'livraisons-cbg': {
    aQuoiSert: 'Enregistrer les livraisons de carburant de CBG (quantité et prix du bon) et contrôler leurs factures.',
    prochaineEtape: 'Mettre la livraison en cuve dans Réceptions, cuves et inventaires.',
  },
  'fuel-stocks': {
    aQuoiSert: 'Suivre le stock de chaque cuve : réceptions, transferts, inventaires et prix moyen du carburant.',
  },
  // Les trois saisies de terrain (carburant, magasin, pneus) ont deja, sous
  // leur titre, une phrase qui dit a quoi elles servent et comment : pas de
  // doublon ici.
  reconciliation: {
    aQuoiSert: 'Vérifier les pesées CBG de la période : chaque voyage livré est confronté au relevé officiel avant la facture.',
    prochaineEtape: 'Décider les lignes à examiner ; la facture CBG se prépare ensuite depuis la vérification.',
  },
  invoices: {
    aQuoiSert: 'Préparer, signer et suivre les factures CBG et leurs encaissements.',
    prochaineEtape: 'La signature revient au Directeur Général ; une erreur se corrige par une facture de correction (avoir), jamais en modifiant la facture.',
  },
  costs: {
    aQuoiSert: 'Enregistrer et consulter les dépenses d\'exploitation, hors location des engins.',
  },
  reports: {
    aQuoiSert: 'Consulter les rapports du jour et du mois, calculés sur les données enregistrées.',
  },
  'centre-pilotage': {
    aQuoiSert: 'Lire les chiffres de référence de la période ; chacun dit d\'où il vient, sa fiabilité et son heure.',
  },
  previsions: {
    aQuoiSert: 'Voir les prévisions et la proposition d\'affectation calculées sur les données réelles. Le système propose, vous décidez.',
  },
};

/** Aide d'un ecran, ou null s'il n'en a pas. */
export const aideEcran = (vue: string): AideEcran | null => AIDES_ECRANS[vue] ?? null;
