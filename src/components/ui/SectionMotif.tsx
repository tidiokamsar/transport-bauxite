import { CHAMP_FENETRE } from './Fenetre';
import { ChampPage, SectionFormulaire } from './PageFormulaire';

// Motif d'une modification de referentiel deja enregistre (engin, chauffeur,
// site) : exige par la fonction serveur et conserve au journal (lot T2,
// D-195 proposee).

export const SectionMotif = ({ valeur, onChange }: { valeur: string; onChange: (v: string) => void }) => (
  <SectionFormulaire titre="Motif de la modification">
    <ChampPage libelle="Motif *" className="sm:col-span-2">
      <textarea value={valeur} onChange={(e) => onChange(e.target.value)} rows={2} className={CHAMP_FENETRE} />
    </ChampPage>
  </SectionFormulaire>
);
