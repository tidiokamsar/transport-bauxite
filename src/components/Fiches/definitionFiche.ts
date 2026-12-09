export const TYPES_CHAMP_FICHE = {
  texte: 'Texte court', paragraphe: 'Texte long', entier: 'Entier',
  decimal: 'Décimal', date: 'Date', heure: 'Heure', booleen: 'Oui / Non',
  choix: 'Liste simple',
} as const;

export interface ChampDefinitionFiche {
  id: string;
  libelle: string;
  type: keyof typeof TYPES_CHAMP_FICHE;
  section: string;
  aide: string;
  obligatoire: boolean;
  options: string;
  valeurDefaut?: string;
}

export function verifierDefinition(nom: string, champs: ChampDefinitionFiche[]): string[] {
  const erreurs: string[] = [];
  if (!nom.trim()) erreurs.push('Le nom de la fiche est obligatoire.');
  if (!champs.length) erreurs.push('Ajoutez au moins une question.');
  for (const [index, champ] of champs.entries()) {
    if (!champ.libelle.trim()) erreurs.push(`Question ${index + 1} : libellé obligatoire.`);
    if (champ.type === 'choix' && !optionsChamp(champ).length) {
      erreurs.push(`Question ${index + 1} : ajoutez au moins une option.`);
    }
    if (champ.valeurDefaut && champ.type === 'choix' && !optionsChamp(champ).includes(champ.valeurDefaut)) {
      erreurs.push(`Question ${index + 1} : la valeur par défaut doit figurer parmi les options.`);
    }
  }
  return erreurs;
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
