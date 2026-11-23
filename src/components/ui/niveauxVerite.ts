// Niveaux de verite visibles (lot T4, doc 18 section 2.5, KD-21 ; glossaire
// CONTROLE_CONFORMITE.md et doc 05 section 0 bis). Ils qualifient une valeur
// (chiffre, position, ligne), pas un objet. Meme liste que NIVEAUX_VERITE
// de tailwind.config.js.

export type NiveauVerite =
  | 'officiel' | 'valide' | 'saisi' | 'provisoire' | 'estime'
  | 'calcule' | 'en_file' | 'ancien' | 'simule' | 'absent';

export interface DefinitionVerite {
  libelle: string;
  signification: string;
  /** La valeur peut-elle entrer dans un total facturable ? */
  facturable: boolean;
  /** Rendu en italique (valeur non retenue). */
  italique: boolean;
}

export const NIVEAUX_VERITE: Record<NiveauVerite, DefinitionVerite> = {
  officiel: { libelle: 'Officiel', signification: 'Valeur qui fait foi (ticket ou relevé CBG, document visé, facture émise)', facturable: true, italique: false },
  valide: { libelle: 'Validé', signification: 'Saisie validée par une autre personne', facturable: true, italique: false },
  saisi: { libelle: 'Non validé', signification: 'Enregistré, en attente de contrôle : ne compte pas encore', facturable: false, italique: true },
  provisoire: { libelle: 'Provisoire', signification: 'Déclaré ou livré, pas encore retenu par le rapprochement', facturable: false, italique: false },
  estime: { libelle: 'Estimé, non facturable', signification: 'Estimation (GPS, km à vide) : jamais additionnée à une valeur mesurée ni facturée', facturable: false, italique: true },
  calcule: { libelle: 'Calculé', signification: 'Dérivé par une règle serveur nommée', facturable: true, italique: false },
  en_file: { libelle: 'Non confirmé', signification: 'Saisie hors ligne non encore accusée par le serveur', facturable: false, italique: true },
  ancien: { libelle: 'Ancien', signification: 'Donnée au-delà de son seuil de fraîcheur', facturable: false, italique: false },
  simule: { libelle: 'Simulé', signification: 'Scénario ou simulation, jamais dans un total réel', facturable: false, italique: false },
  absent: { libelle: 'Sans données', signification: 'Aucune donnée pour la période', facturable: false, italique: false },
};

/** Classes statiques (Tailwind ne lit pas les noms construits a l'execution). */
export const CLASSES_VERITE: Record<NiveauVerite, string> = {
  officiel: 'bg-verite-officiel-doux text-verite-officiel-texte',
  valide: 'bg-verite-valide-doux text-verite-valide-texte',
  saisi: 'bg-verite-saisi-doux text-verite-saisi-texte',
  provisoire: 'bg-verite-provisoire-doux text-verite-provisoire-texte',
  estime: 'bg-verite-estime-doux text-verite-estime-texte',
  calcule: 'bg-verite-calcule-doux text-verite-calcule-texte',
  en_file: 'bg-verite-en_file-doux text-verite-en_file-texte',
  ancien: 'bg-verite-ancien-doux text-verite-ancien-texte',
  simule: 'bg-verite-simule-doux text-verite-simule-texte',
  absent: 'bg-verite-absent-doux text-verite-absent-texte',
};

/**
 * Niveau de verite d'un tonnage de voyage (source unique v_tonnage_voyages,
 * D-192 ; lot T4 restes) : retenu par le rapprochement = valide ;
 * provisoire (releve, ticket ou pesee non encore retenu) = provisoire ;
 * exclu ou sans poids = absent, jamais 0. Les natures de repli lues sur le
 * voyage (accepte, recu) restent provisoires : elles ne sont pas retenues.
 */
export const veriteTonnage = (nature: string | null | undefined): { niveau: NiveauVerite; libelle: string } => {
  switch (nature) {
    case 'retenu': return { niveau: 'valide', libelle: 'Retenu' };
    case 'provisoire': case 'accepté': case 'reçu': return { niveau: 'provisoire', libelle: 'Provisoire' };
    case 'exclu': return { niveau: 'absent', libelle: 'Exclu' };
    default: return { niveau: 'absent', libelle: 'Sans poids' };
  }
};
