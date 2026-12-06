import { CHAMP_FENETRE } from '../ui/Fenetre';
import { CAUSES, OPTIONS_IMPUTATION, type Cause } from './immobilisations';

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
    {OPTIONS_IMPUTATION.map(([c, l]) => <option key={c} value={c}>{l}</option>)}
  </select>
);
