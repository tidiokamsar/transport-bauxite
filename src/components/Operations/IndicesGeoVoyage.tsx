import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { formaterDuree, formaterHeure } from '../Carte/carte';
import { Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { TexteErreur } from '../ui/Etats';

// Indices geographiques d'un voyage (D-158) : entrees et sorties de zone
// calculees par le serveur pendant la fenetre physique du voyage. Ce ne sont
// pas des transitions : le GPS ne prouve jamais un chargement ou un
// dechargement (CDC 10). Lecture reservee aux lecteurs des positions (D-151).

interface Indice {
  id: string; zone_code: string; zone_libelle: string; zone_type: string; type: 'entree' | 'sortie'; survenu_le: string;
  duree_presence_s: number | null; entree_le: string | null; incertitude_s: number | null; sous_alerte: boolean;
}

export const IndicesGeoVoyage = ({ tripId }: { tripId: string }) => {
  const [indices, setIndices] = useState<Indice[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [luLe, setLuLe] = useState<Date | null>(null);
  useEffect(() => {
    (async () => {
      const { data, error } = await supabase.from('v_evenements_geographiques')
        .select('id, zone_code, zone_libelle, zone_type, type, survenu_le, duree_presence_s, entree_le, incertitude_s, sous_alerte')
        .eq('trip_id', tripId).order('survenu_le');
      if (error) { setErreur(error.message); return; }
      setIndices((data ?? []) as Indice[]);
      setLuLe(new Date());
    })();
  }, [tripId]);
  if (erreur) return <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>;
  if (indices === null) return <p role="status" className="text-sm text-texte-3">Chargement…</p>;
  return (
    <section aria-label="Indices GPS du voyage" className="space-y-2">
      <p className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">Indices GPS, pas des preuves : un chargement ou un déchargement se déclare et se vérifie (fiches, tickets, pesées).</p>
      {indices.length === 0 ? <SansDonnees message="Sans données" detail="Aucune entrée ni sortie de zone calculée pendant ce voyage, ou positions non visibles pour votre rôle (D-151)." /> : (
        <ul className="divide-y divide-bordure rounded-2xl border border-bordure/70 bg-surface shadow-carte">
          {indices.map((i) => (
            <li key={i.id} className="flex flex-wrap items-center justify-between gap-2 p-3 text-sm">
              <span><Puce teinte={i.type === 'entree' ? 'bleu' : 'violet'}>{i.type === 'entree' ? 'Entrée' : 'Sortie'}</Puce> {i.zone_code} · {i.zone_libelle}
                {i.sous_alerte && <> <Puce teinte="rouge">Alerte</Puce></>}</span>
              <span className="text-xs text-texte-3">capture {formaterHeure(i.survenu_le)}{i.incertitude_s !== null ? ` (à ${formaterDuree(i.incertitude_s)} près)` : ''}
                {i.type === 'sortie' ? ` · présence ${i.entree_le ? formaterDuree(i.duree_presence_s) : 'inconnue (entrée non observée)'}` : ''}</span>
            </li>
          ))}
        </ul>
      )}
      <Provenance source="v_evenements_geographiques (positions_gps qualifiées, fenêtre du voyage par trip_events)" heure={luLe} />
    </section>
  );
};
