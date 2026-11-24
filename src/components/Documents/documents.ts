// Documents des fiches (D-131, repris par D-137) : modeles, statuts et libelles partages par
// les ecrans. Aucune valeur metier n'est calculee ici.

export type StatutDocument = 'genere' | 'en_signature' | 'signe' | 'attente_retour' | 'retourne' | 'controle' | 'archive' | 'a_corriger' | 'remplace' | 'annule';

export const STATUTS_DOCUMENT: Record<StatutDocument, { texte: string; teinte: 'vert' | 'orange' | 'rouge' | 'gris' | 'bleu' }> = {
  genere: { texte: 'Généré', teinte: 'bleu' },
  en_signature: { texte: 'En signature', teinte: 'orange' },
  signe: { texte: 'Signé', teinte: 'vert' },
  attente_retour: { texte: 'Retour du papier attendu', teinte: 'orange' },
  retourne: { texte: 'Retour reçu', teinte: 'orange' },
  controle: { texte: 'Retour contrôlé', teinte: 'vert' },
  archive: { texte: 'Archivé', teinte: 'gris' },
  a_corriger: { texte: 'À corriger', teinte: 'rouge' },
  remplace: { texte: 'Remplacé', teinte: 'gris' },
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
  livraison_carburant: 'FCL',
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
  { valeur: 'cachet_electronique', libelle: 'Cachet électronique interne' },
];

export const estSignable = (statut: string) => statut === 'genere' || statut === 'en_signature';

// Role attendu a une etape de circuit, en clair.
export const ROLES_CIRCUIT: Record<string, string> = {
  admin: 'Administrateur',
  director: 'Directeur général',
  operations_manager: "Chef d'exploitation",
  fleet_manager: 'Responsable du parc',
  maintenance_chief: 'Chef de maintenance',
  logistician: 'Logisticien',
  accountant: 'Comptable',
  contract_manager: 'Chargé de contrats et facturation',
};
export const libelleRole = (r: string | null | undefined) => (r ? ROLES_CIRCUIT[r] ?? r : '—');

// Preuve d'etape deposee (D-255) : trace de signature a l'ecran ou scan du
// papier signe. Mentions identiques a celles du serveur (document_mention_preuve).
export type NaturePreuveEtape = 'signature_ecran' | 'scan_papier';
export const MENTIONS_PREUVE_ETAPE: Record<NaturePreuveEtape, string> = {
  signature_ecran: 'Signature manuscrite numérisée, sans valeur de signature électronique qualifiée. L’étape est tenue par le compte authentifié.',
  scan_papier: 'Scan d’un document signé à la main sur papier : l’original papier fait foi ; sans valeur de signature électronique qualifiée.',
};
const TYPES_SCAN: Record<string, string> = {
  pdf: 'application/pdf', jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp',
};
/** Type MIME d'un scan d'etape d'apres son extension ; null si le serveur le refuserait. */
export const typeScan = (nom: string): string | null => {
  const ext = /\.([A-Za-z0-9]+)$/.exec(nom)?.[1]?.toLowerCase();
  return ext ? TYPES_SCAN[ext] ?? null : null;
};
/** Piece d'un document qui n'est pas un retour du papier : PDF produit par le serveur (D-177), trace a l'ecran (D-255). */
export const pieceHorsRetour = (chemin: string) => chemin.includes('/original-') || chemin.includes('/signature-');

/** Image SVG generee par le serveur (cachet_svg), rendue en image : aucun script execute. */
export const imageCachet = (svg: string) => `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
