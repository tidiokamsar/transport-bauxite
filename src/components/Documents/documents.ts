// Documents des fiches (D-131) : modeles, statuts et libelles partages par
// les ecrans. Aucune valeur metier n'est calculee ici.

export type StatutDocument = 'genere' | 'en_signature' | 'signe' | 'retourne' | 'archive' | 'a_corriger' | 'annule';

export const STATUTS_DOCUMENT: Record<StatutDocument, { texte: string; teinte: 'vert' | 'orange' | 'rouge' | 'gris' | 'bleu' }> = {
  genere: { texte: 'Généré', teinte: 'bleu' },
  en_signature: { texte: 'En signature', teinte: 'orange' },
  signe: { texte: 'Signé', teinte: 'vert' },
  retourne: { texte: 'Retour reçu', teinte: 'orange' },
  archive: { texte: 'Archivé', teinte: 'gris' },
  a_corriger: { texte: 'À corriger', teinte: 'rouge' },
  annule: { texte: 'Annulé', teinte: 'gris' },
};

export const FAMILLES: Record<string, string> = {
  collecte: 'Collecte terrain',
  controle: 'Contrôle et validation',
  officiel: 'Document officiel',
};

// Modele documentaire correspondant au type de fiche du cycle (D-089/D-104).
export const MODELE_PAR_TYPE: Record<string, string> = {
  rotations: 'FR',
  pointage_engins: 'FP',
  carburant: 'FC',
  immobilisation: 'FIMM',
  retour_atelier: 'FRET',
  intervention_loueur: 'FM',
  securite: 'FSEC',
  accident: 'FACC',
  incident: 'FINC',
  environnement: 'FENV',
  controle_avant_depart: 'FAV',
  livraison_carburant: 'FCB-L',
  collecte_tickets: 'FCBG',
  cloture_poste: 'FCS',
  demande_approvisionnement: 'FDEM',
  inventaire: 'FINV',
  releve_kilometrique: 'FKM',
  intervention_pneumatique: 'FPN',
  entree_magasin: 'FRE',
  sortie_magasin: 'FST',
  transfert_magasin: 'FTR',
};

// Types de preuve acceptes par le serveur ; le libelle distingue clairement
// le papier, l'image et la signature electronique.
export const PREUVES: { valeur: string; libelle: string }[] = [
  { valeur: 'visa_interne', libelle: 'Visa interne (compte)' },
  { valeur: 'signature_manuscrite_papier', libelle: 'Signature manuscrite sur papier' },
  { valeur: 'image_signature', libelle: 'Image de signature (non qualifiée)' },
  { valeur: 'signature_electronique_interne', libelle: 'Signature électronique interne' },
  { valeur: 'cachet_physique', libelle: 'Cachet physique apposé' },
];

export const estSignable = (statut: string) => statut === 'genere' || statut === 'en_signature';
