import { useCallback, useEffect, useState } from 'react';
import { FilePlus2 } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Panneau, SansDonnees } from '../ui/Panneau';
import { poserAnnonce, routeDetail } from '../ui/routeur';
import { VUE_FICHES } from './cycleFiche';


const aujourdhui = () => new Date().toISOString().slice(0, 10);

// Onglet « Fiches » d'une fiche voyage (D-136) : les fiches FR reliées
// (via fiches_rotations_lignes), et un bouton de préparation de la FR du
// voyage. Cycle vérifié en transaction annulée (D-134/D-135).

interface Ligne { id: string; fiche_id: string; rang: number; km_depart: number; km_arrivee: number; ticket_cbg: string }

export const FichesVoyage = ({ tripId, departSiteId }: { tripId: string; departSiteId: string | null }) => {
  const { profile } = useAuth();
  const site = departSiteId ?? profile?.site_id ?? null;
  const [lignes, setLignes] = useState<Ligne[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [enCours, setEnCours] = useState(false);

  const charger = useCallback(async () => {
    const { data, error } = await supabase.from('fiches_rotations_lignes')
      .select('id, fiche_id, rang, km_depart, km_arrivee, ticket_cbg').eq('trip_id', tripId).order('rang');
    setErreur(error?.message ?? '');
    setLignes(error ? [] : ((data ?? []) as Ligne[]));
  }, [tripId]);
  useEffect(() => { charger(); }, [charger]);

  const imprimerFr = async () => {
    if (!site) { setErreur('Fiche pointant déjà disponible.'); return; }
    setEnCours(true); setErreur('');
    const { data, error } = await supabase.rpc('generer_fiches_rotation', { p_periode_debut: aujourdhui(), p_site_id: null });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    const creees = ((data ?? []) as { fiche_id: string }[]).map((l) => l.fiche_id);
    if (!creees.length) { setErreur('Aucune fiche générée : vérifier les voyages et le site.'); return; }
    const { naviguer } = await import('../ui/routeur');
    naviguer(routeDetail(VUE_FICHES, creees[0]));
    poserAnnonce('Fiche FR générée pour le voyage.');
  };

  return (
    <Panneau titre="Fiches">
      {erreur && <p role="alert" className="mb-2 rounded-lg bg-red-50 p-3 text-sm text-red-700">{erreur}</p>}
      <button onClick={imprimerFr} disabled={enCours} className="mb-3 flex items-center gap-2 rounded-lg bg-orange-800 px-3 py-2 text-sm font-semibold text-white disabled:opacity-50">
        <FilePlus2 className="h-4 w-4" /> Préparer la FR depuis le voyage
      </button>
      {lignes === null ? <p role="status" className="text-sm text-stone-500">Chargement…</p>
        : lignes.length === 0 ? <SansDonnees message="Aucune fiche reliée à ce voyage" detail="La fiche FR se prépare ci-dessus ; le retour et la saisie du tonnage se font depuis la fiche FR." />
          : (
            <div className="space-y-2">
              {lignes.map((l) => (
                <div key={l.id} className="rounded-lg border border-stone-200 p-2">
                  <a href={routeDetail(VUE_FICHES, l.fiche_id)} className="font-mono font-bold text-orange-800 hover:underline">{l.fiche_id.slice(0, 8)}</a>{' · '}
                  <span className="text-sm text-stone-700">km {l.km_depart ?? '-'} → {l.km_arrivee ?? '-'} · {l.ticket_cbg ?? 'sans ticket'}</span>
                </div>
              ))}
            </div>
          )}
    </Panneau>
  );
};
