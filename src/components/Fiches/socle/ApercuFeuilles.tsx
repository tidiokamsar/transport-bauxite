import { useEffect, useState } from 'react';
import { Printer, X } from 'lucide-react';
import { FeuilleFiche } from './FeuilleFiche';
import { lireFeuille, type Feuille } from './socle';
import { TexteErreur } from '../../ui/Etats';

// Apercu et impression A4 d'un lot de feuilles (D-138). L'impression est
// deja tracee par le serveur (imprimer_fiche, imprimer_fiches_rotation_poste,
// tracer_impression_fiche) avant l'ouverture de l'apercu.

export const ApercuFeuilles = ({ ids, onFermer, pleinePage = false }: { ids: string[]; onFermer: () => void; pleinePage?: boolean }) => {
  const [feuilles, setFeuilles] = useState<Feuille[] | null>(null);
  const [erreur, setErreur] = useState('');
  const cle = ids.join(',');

  useEffect(() => {
    let actif = true;
    Promise.all(cle.split(',').filter(Boolean).map(lireFeuille)).then((r) => {
      if (!actif) return;
      setFeuilles(r.flatMap((x) => (x.feuille ? [x.feuille] : [])));
      setErreur(r.find((x) => x.erreur)?.erreur ?? '');
    });
    return () => { actif = false; };
  }, [cle]);

  useEffect(() => {
    const clavier = (e: KeyboardEvent) => { if (e.key === 'Escape') onFermer(); };
    document.addEventListener('keydown', clavier);
    return () => document.removeEventListener('keydown', clavier);
  }, [onFermer]);

  return (
    <div className={pleinePage ? 'rounded-2xl bg-bordure/90 p-6' : 'fixed inset-0 z-[950] overflow-y-auto bg-bordure/90 p-6'}>
      <div className="pas-imprime sticky top-0 z-10 mx-auto mb-4 flex max-w-[297mm] flex-wrap justify-between gap-2 rounded-xl bg-bordure/95 py-2">
        <p className="text-sm font-semibold text-texte-2">
          {feuilles === null ? 'Préparation des feuilles…' : `${feuilles.length} feuille(s) numérotée(s), impression tracée`}
        </p>
        <div className="flex gap-2">
          <button onClick={() => window.print()} disabled={!feuilles?.length}
            className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white disabled:opacity-50">
            <Printer className="h-4 w-4" /> Imprimer
          </button>
          <button onClick={onFermer} className="flex items-center gap-2 rounded-xl bg-surface px-4 py-2 text-sm font-medium text-texte-2" aria-label="Fermer l'aperçu">
            <X className="h-4 w-4" /> Fermer
          </button>
        </div>
      </div>
      {erreur && <p role="alert" className="pas-imprime mx-auto mb-4 max-w-[297mm] rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      <div className="zone-impression">
        {(feuilles ?? []).map((f, i) => <FeuilleFiche key={f.fiche.id} feuille={f} rang={i + 1} total={feuilles?.length ?? 1} />)}
      </div>
    </div>
  );
};
