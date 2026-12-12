export const TYPES_CHAMP_FICHE = {
  texte: 'Texte court', paragraphe: 'Texte long', entier: 'Entier',
  decimal: 'Décimal', date: 'Date', heure: 'Heure', booleen: 'Oui / Non',
  choix: 'Liste simple', multiple: 'Liste multiple', radio: 'Boutons radio', cases: 'Cases à cocher',
  dateHeure: 'Date et heure', photo: 'Photo', document: 'Document',
  qr: 'Code QR', codeBarres: 'Code-barres', kilometres: 'Compteur kilométrique', heures: 'Compteur horaire',
} as const;

export const typeAvecOptions = (type: keyof typeof TYPES_CHAMP_FICHE) => ['choix', 'multiple', 'radio', 'cases'].includes(type);
export const typeNumerique = (type: keyof typeof TYPES_CHAMP_FICHE) => ['entier', 'decimal', 'kilometres', 'heures'].includes(type);

export interface ChampDefinitionFiche {
  id: string;
  libelle: string;
  type: keyof typeof TYPES_CHAMP_FICHE;
  section: string;
  aide: string;
  obligatoire: boolean;
  options: string;
  valeurDefaut?: string;
  afficherSi?: { source: string; valeur: string; operateur?: 'egal' | 'superieur' | 'renseigne' };
}

const nombreValide = (valeur: string) =>
  /^-?(?:\d+(?:[.,]\d+)?|[.,]\d+)$/.test(valeur.trim()) && Number.isFinite(Number(valeur.trim().replace(',', '.')));

export function verifierDefinition(nom: string, champs: ChampDefinitionFiche[]): string[] {
  const erreurs: string[] = [];
  if (!nom.trim()) erreurs.push('Le nom de la fiche est obligatoire.');
  if (!champs.length) erreurs.push('Ajoutez au moins une question.');
  for (const [index, champ] of champs.entries()) {
    const condition = champ.afficherSi;
    if (condition) {
      const source = champs.slice(0, index).find((c) => c.id === condition.source);
      if (!source || (condition.operateur !== 'renseigne' && !condition.valeur.trim())) {
        erreurs.push(`Question ${index + 1} : choisissez une question précédente et complétez la condition.`);
      } else if (condition.operateur === 'superieur' &&
        (!typeNumerique(source.type) || !nombreValide(condition.valeur))) {
        erreurs.push(`Question ${index + 1} : choisissez une question numérique et un seuil valide.`);
      }
    }
    if (!champ.libelle.trim()) erreurs.push(`Question ${index + 1} : libellé obligatoire.`);
    if (typeAvecOptions(champ.type) && !optionsChamp(champ).length) {
      erreurs.push(`Question ${index + 1} : ajoutez au moins une option.`);
    }
    if (champ.valeurDefaut && typeAvecOptions(champ.type) && !optionsChamp(champ).includes(champ.valeurDefaut)) {
      erreurs.push(`Question ${index + 1} : la valeur par défaut doit figurer parmi les options.`);
    }
  }
  return erreurs;
}

export function champsVisibles(champs: ChampDefinitionFiche[], reponses: Record<string, string>) {
  const visibles = new Map<string, { reponse: string; type: ChampDefinitionFiche['type'] }>();
  return champs.filter((champ) => {
    const condition = champ.afficherSi;
    if (condition) {
      const source = visibles.get(condition.source);
      if (!source) return false;
      const { reponse, type } = source;
      switch (condition.operateur ?? 'egal') {
        case 'renseigne': if (!reponse.trim()) return false; break;
        case 'superieur':
          if (!nombreValide(reponse) || !nombreValide(condition.valeur) ||
            Number(reponse.replace(',', '.')) <= Number(condition.valeur.replace(',', '.'))) return false;
          break;
        case 'egal':
          if (type === 'cases' ? !reponse.split('\n').includes(condition.valeur) : reponse !== condition.valeur) return false;
          break;
      }
    }
    visibles.set(champ.id, { reponse: reponses[champ.id] ?? champ.valeurDefaut ?? '', type: champ.type });
    return true;
  });
}

export const optionsChamp = (champ: ChampDefinitionFiche) =>
  [...new Set(champ.options.split('\n').map((option) => option.trim()).filter(Boolean))];

export function deplacerChamp(champs: ChampDefinitionFiche[], index: number, sens: -1 | 1) {
  const cible = index + sens;
  if (index < 0 || index >= champs.length || cible < 0 || cible >= champs.length) return champs;
  const resultat = [...champs];
  [resultat[index], resultat[cible]] = [resultat[cible], resultat[index]];
  return resultat;
}
