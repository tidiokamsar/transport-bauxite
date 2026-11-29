import { useCallback, useEffect, useState } from 'react';
import { FileText, Printer } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Panneau, SansDonnees } from '../ui/Panneau';
import { ApercuFeuilles } from './socle/ApercuFeuilles';
import { LienFiche } from './socle/LienFiche';
import { imprimerFiche, routeSaisieFiche } from './socle/socle';
import { TexteErreur } from '../ui/Etats';

// Fiche de rotation (FR) d'un voyage (D-138, remplace le panneau D-136) :
// imprimer la FR depuis le voyage (feuille numerotee, impression tracee),
// la saisir au meme gabarit, ouvrir son origine. Les lignes viennent de
// fiches_rotations_lignes ; elles ne comptent qu'apres validation.

interface Ligne { id: string; fiche_id: string; rang: number; km_depart: number | null; km_arrivee: number | null; ticket_cbg: string | null }
interface Fr { fiche_id: string; numero: string; etat: string }

export const FichesVoyage = ({ tripId }: { tripId: string; departSiteId?: string | null }) => {
  const { hasPermission } = useAuth();
  const peutEcrire = hasPermission('trips', 'create') || hasPermission('trips', 'edit');
  const [fr, setFr] = useState<Fr | null | undefined>(undefined);
  const [lignes, setLignes] = useState<(Ligne & { numero: string; etat: string })[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [apercu, setApercu] = useState<string | null>(null);
  const [occupe, setOccupe] = useState(false);

  const charger = useCallback(async () => {
    const [f, l] = await Promise.all([
      supabase.from('v_voyages_fiches').select('fiche_id, numero, etat').eq('trip_id', tripId).maybeSingle(),
      supabase.from('fiches_rotations_lignes').select('id, fiche_id, rang, km_depart, km_arrivee, ticket_cbg').eq('trip_id', tripId).order('rang'),
    ]);
    setErreur(f.error?.message ?? l.error?.message ?? '');
    setFr(f.error ? null : (f.data as Fr | null));
    const ls = (l.data ?? []) as Ligne[];
    const ids = [...new Set(ls.map((x) => x.fiche_id))];
    const n = ids.length ? await supabase.from('fiches_terrain').select('id, numero, etat').in('id', ids) : null;
    const carte = new Map(((n?.data ?? []) as { id: string; numero: string; etat: string }[]).map((x) => [x.id, x]));
    setLignes(ls.map((x) => ({ ...x, numero: carte.get(x.fiche_id)?.numero ?? '', etat: carte.get(x.fiche_id)?.etat ?? '' })));
  }, [tripId]);
  useEffect(() => { charger(); }, [charger]);

  const imprimer = async () => {
    setOccupe(true); setErreur('');
    const r = await imprimerFiche({ type: 'rotations', tripId });
    setOccupe(false);
    if (r.erreur) { setErreur(r.erreur); return; }
    await charger();
    setApercu(r.ficheId);
  };

  return (
    <Panneau titre="Fiche de rotation (FR)">
      {apercu && <ApercuFeuilles ids={[apercu]} onFermer={() => setApercu(null)} />}
      {erreur && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      <div className="mb-3 flex flex-wrap items-center gap-2 text-sm">
        <span className="text-texte-3">Fiche :</span>
        {fr === undefined ? <span className="text-texte-3">…</span> : <LienFiche ficheId={fr?.fiche_id} numero={fr?.numero} etat={fr?.etat ?? null} peutEcrire={peutEcrire} />}
      </div>
      {peutEcrire && (
        <div className="mb-3 flex flex-wrap gap-2">
          <button onClick={imprimer} disabled={occupe} className="flex items-center gap-2 rounded-lg bg-action-survol px-3 py-2 text-sm font-semibold text-action-texte disabled:opacity-50">
            <Printer className="h-4 w-4" /> {fr ? 'Réimprimer la fiche de rotation (copie, même numéro)' : 'Imprimer la fiche de rotation du camion (FR)'}
          </button>
          <a href={routeSaisieFiche('trips', fr?.numero)} className="flex items-center gap-2 rounded-lg border border-bordure px-3 py-2 text-sm font-semibold text-texte-2 hover:bg-surface-2">
            <FileText className="h-4 w-4" /> Saisir la fiche de rotation
          </a>
        </div>
      )}
      {lignes === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p>
        : lignes.length === 0 ? <SansDonnees message="Aucune rotation saisie pour ce voyage" detail="La FR s'imprime depuis le Dispatch (lot du poste) ou ici ; sa saisie compte à la validation par une autre personne." />
          : (
            <ul className="space-y-2">
              {lignes.map((l) => (
                <li key={l.id} className="rounded-lg border border-bordure p-2 text-sm">
                  <LienFiche ficheId={l.fiche_id} numero={l.numero} etat={l.etat} peutEcrire={peutEcrire} />
                  <span className="text-texte-2"> · rotation {l.rang} · km {l.km_depart ?? '—'} → {l.km_arrivee ?? '—'} · ticket {l.ticket_cbg ?? '—'}</span>
                </li>
              ))}
            </ul>
          )}
    </Panneau>
  );
};
