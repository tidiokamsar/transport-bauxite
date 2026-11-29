import { useState } from 'react';
import { Printer } from 'lucide-react';
import { useAuth } from '../../contexts/AuthContext';
import { ApercuFeuilles } from '../Fiches/socle/ApercuFeuilles';
import { imprimerFichesPoste, routeSaisieFiche } from '../Fiches/socle/socle';
import { TexteErreur } from '../ui/Etats';

// Geste 1 du socle des fiches (D-138) : apres le plan, le lot des FR du
// poste, une feuille numerotee par camion affecte, impression tracee.
// Extrait de DispatchView (lot T4 restes) sans changement.
export const ImpressionFichesPoste = ({ date, site, shift }: { date: string; site: string; shift: string }) => {
  const { hasPermission } = useAuth();
  const [ids, setIds] = useState<string[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [occupe, setOccupe] = useState(false);
  if (!(hasPermission('trips', 'create') || hasPermission('trips', 'edit'))) return null;
  const imprimer = async () => {
    setOccupe(true); setErreur('');
    const r = await imprimerFichesPoste(date, site, shift);
    setOccupe(false);
    if (r.erreur) { setErreur(r.erreur); return; }
    if (!r.ids.length) { setErreur('Aucun camion affecté sur ce poste : aucune fiche à imprimer.'); return; }
    setIds(r.ids);
  };
  return (
    <>
      <button onClick={imprimer} disabled={occupe} title="Une fiche de rotation numérotée par camion affecté"
        className="flex items-center gap-2 rounded-xl bg-action px-3 py-2 text-sm font-semibold text-action-texte shadow-sm hover:bg-action-survol disabled:opacity-50">
        <Printer className="h-4 w-4" /> Imprimer les fiches de rotation du poste (FR)
      </button>
      <a href={routeSaisieFiche('trips')} className="rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm hover:bg-surface-2">Saisir une fiche</a>
      {erreur && <span role="alert" className="text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></span>}
      {ids && <ApercuFeuilles ids={ids} onFermer={() => setIds(null)} />}
    </>
  );
};
