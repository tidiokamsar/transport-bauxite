import { ApercuFeuilles } from './socle/ApercuFeuilles';

// Ancienne entree d'impression des fiches (D-028), devenue une simple
// enveloppe du rendu unique du socle (D-138, socle/FeuilleFiche) : le papier
// est construit depuis le gabarit unique et fiche_feuille, jamais ici.

/** Conserve pour compatibilite des appels existants ; n'est plus lu. */
export interface ContexteImpression {
  societe: { raison_sociale: string; rccm: string | null; nif: string | null; adresse: string | null } | null;
  site: string;
  shift: string;
  camion: string;
  chauffeur: string;
}

export const FicheImprimable = ({ fiches, onFermer, pleinePage = false }: {
  fiches: { id: string }[];
  contextes?: Record<string, ContexteImpression>;
  onFermer: () => void;
  pleinePage?: boolean;
}) => <ApercuFeuilles ids={fiches.map((f) => f.id)} onFermer={onFermer} pleinePage={pleinePage} />;
