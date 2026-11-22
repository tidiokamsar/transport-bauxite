import { CHAMP_FENETRE } from '../ui/Fenetre';
import { CAUSES, IMPUTATIONS, type Cause, type Imputation } from './immobilisations';

// Listes de choix d'une immobilisation (correction, ActionImmobilisation).
// D-180 : la declaration directe en pleine page est retiree ; un arret se
// declare par la fiche FIMM (declarer_immobilisation a la validation).

export const ChoixCause = ({ valeur, onChange }: { valeur: string; onChange: (v: string) => void }) => (
  <select value={valeur} onChange={(e) => onChange(e.target.value)} className={CHAMP_FENETRE}>
    <option value="">Choisir</option>
    {(Object.keys(CAUSES) as Cause[]).map((c) => <option key={c} value={c}>{CAUSES[c]}</option>)}
  </select>
);

export const ChoixImputation = ({ valeur, onChange }: { valeur: string; onChange: (v: string) => void }) => (
  <select value={valeur} onChange={(e) => onChange(e.target.value)} className={CHAMP_FENETRE}>
    <option value="">Choisir</option>
    {(Object.keys(IMPUTATIONS) as Imputation[]).map((c) => <option key={c} value={c}>{IMPUTATIONS[c].libelle}</option>)}
  </select>
);
