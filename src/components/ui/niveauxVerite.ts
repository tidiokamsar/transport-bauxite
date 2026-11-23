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

/** Niveau d'une valeur qualifiee : pastille, libelle et sens precis (infobulle). */
export interface VeriteValeur { niveau: NiveauVerite; libelle: string; signification: string }

/**
 * Origine d'un kilometrage affiche (lot T4, D-211 proposee ; D-043) :
 * distance validee par une autre personne (v_distances_voyage) ; mesure par
 * releves de compteur non encore validee ; compteurs depart et arrivee
 * declares sur le voyage ; distance de reference du trajet (parametre,
 * jamais facturee d'office) ; estimation (GPS, distance prevue), jamais
 * facturable ; rien = sans donnees, jamais 0.
 */
export type NatureKilometrage = 'valide' | 'releves' | 'declare' | 'reference' | 'estime';

export const veriteKilometrage = (nature: NatureKilometrage | null | undefined): VeriteValeur => {
  switch (nature) {
    case 'valide': return { niveau: 'valide', libelle: 'Validé', signification: 'Distance validée par une autre personne (D-043) : seule retenue pour le contrôle des factures au km' };
    case 'releves': return { niveau: 'saisi', libelle: 'Mesuré, non validé', signification: 'Différence des relevés de compteur du voyage : mesure en attente de validation, ne compte pas encore' };
    case 'declare': return { niveau: 'provisoire', libelle: 'Déclaré', signification: 'Compteurs de départ et d\'arrivée déclarés sur le voyage, sans relevé rattaché ni validation' };
    case 'reference': return { niveau: 'provisoire', libelle: 'Référence', signification: 'Distance de référence du trajet (paramètre) : proposée à la validation, jamais facturée d\'office' };
    case 'estime': return { niveau: 'estime', libelle: NIVEAUX_VERITE.estime.libelle, signification: NIVEAUX_VERITE.estime.signification };
    default: return { niveau: 'absent', libelle: 'Sans données', signification: 'Aucun relevé kilométrique exploitable' };
  }
};

/**
 * Nature du kilometrage renvoye par dossier_rotation (champ `source`, texte
 * de la fonction serveur) : releves de compteur, sinon km_start et km_end
 * du voyage, sinon rien. Texte inconnu = sans donnees (jamais suppose mesure).
 */
export const natureKmDossier = (source: string | null | undefined, km: number | null | undefined): NatureKilometrage | null => {
  if (km === null || km === undefined || !source) return null;
  if (source.startsWith('releves_compteur')) return 'releves';
  if (source.startsWith('trips.km_start')) return 'declare';
  return null;
};

/**
 * Origine d'un volume de carburant (lot T4, D-211 proposee ; D-140) : ligne
 * d'une fiche de distribution FC validee par une autre personne ; fiche
 * saisie non encore validee ; saisie unitaire anterieure aux fiches (declaree,
 * jamais validee) ; rien = sans donnees.
 */
export type NatureCarburant = 'fiche_validee' | 'fiche_non_validee' | 'saisie_unitaire' | 'origine_inconnue';

export const veriteCarburant = (nature: NatureCarburant | null | undefined): VeriteValeur => {
  switch (nature) {
    case 'fiche_validee': return { niveau: 'valide', libelle: 'Validé', signification: 'Ligne d\'une fiche de distribution FC validée par une autre personne' };
    case 'fiche_non_validee': return { niveau: 'saisi', libelle: 'Non validé', signification: 'Fiche de distribution saisie, en attente de validation : ne compte pas encore' };
    case 'saisie_unitaire': return { niveau: 'provisoire', libelle: 'Déclaré', signification: 'Saisie unitaire antérieure aux fiches FC : déclarée, jamais validée par une autre personne' };
    case 'origine_inconnue': return { niveau: 'saisi', libelle: 'Origine non lue', signification: 'Fiche d\'origine non lue : validation inconnue, jamais comptée comme validée' };
    default: return { niveau: 'absent', libelle: 'Sans données', signification: 'Aucun volume enregistré' };
  }
};

/**
 * Nature d'un plein selon sa fiche d'origine (etat de fiches_terrain) ; sans
 * fiche = saisie unitaire ; origine non lue (erreur de lecture) = inconnue,
 * jamais supposee validee ni declaree.
 */
export const natureCarburantFiche = (etatFiche: string | null | undefined, avecFiche: boolean, origineLue = true): NatureCarburant =>
  !origineLue ? 'origine_inconnue'
    : !avecFiche ? 'saisie_unitaire' : etatFiche === 'validee' || etatFiche === 'archivee' ? 'fiche_validee' : 'fiche_non_validee';
