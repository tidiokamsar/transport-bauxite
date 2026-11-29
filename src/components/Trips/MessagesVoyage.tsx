import { useCallback, useEffect, useState } from 'react';
import { MessageCircle } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance } from '../ui/Panneau';
import { COLONNES_MESSAGES, TYPE_MESSAGE, libelleMessage, type MessageChauffeur } from './messagesChauffeur';
import { TexteErreur } from '../ui/Etats';

// Messages courts du chauffeur rattaches au voyage (D-234) : information envoyee
// depuis la tablette du camion, sans suite a donner. Masque s'il n'y en a aucun.

const dt = (v: string | null) => (v ? new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }) : 'Non renseignée');

export const MessagesVoyage = ({ tripId }: { tripId: string }) => {
  const [lignes, setLignes] = useState<MessageChauffeur[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const r = await supabase.from('v_evenements_operationnels').select(COLONNES_MESSAGES)
      .eq('type', TYPE_MESSAGE).eq('trip_id', tripId).order('capture_le', { ascending: false }).limit(50);
    setErreur(r.error ? `Messages indisponibles : ${r.error.message}` : '');
    setLignes(r.error ? [] : ((r.data ?? []) as unknown as MessageChauffeur[]));
    setHeure(new Date());
  }, [tripId]);
  useEffect(() => { charger(); }, [charger]);

  if (!erreur && (!lignes || lignes.length === 0)) return null;
  return (
    <Panneau titre={<span className="inline-flex items-center gap-2"><MessageCircle className="h-4 w-4" aria-hidden /> Messages du chauffeur ({lignes?.length ?? 0})</span>}
      action={<button type="button" onClick={charger} className="rounded-lg border border-bordure px-3 py-1.5 text-sm">Actualiser</button>}>
      {erreur && <p role="alert" className="mb-2 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      <ul className="space-y-1 text-sm">
        {(lignes ?? []).map((m) => (
          <li key={m.id} className="flex flex-wrap items-baseline gap-2">
            <span className="font-semibold text-texte">{libelleMessage(m.donnees)}</span>
            <span className="text-texte-3">{dt(m.capture_le)} · camion {m.immatriculation ?? 'inconnu'} · {m.chauffeur_nom ?? 'chauffeur non identifié'}</span>
          </li>
        ))}
      </ul>
      <Provenance source="Tablette du camion (événements message_chauffeur), heure de la tablette" heure={heure} />
    </Panneau>
  );
};
