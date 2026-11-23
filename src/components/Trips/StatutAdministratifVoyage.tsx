import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Puce } from '../ui/Panneau';
import { adresseCanonique } from '../ui/routeur';
import { STATUTS_ADMIN, actionDePiece, estStatutAdmin, type StatutRotation } from './statutAdministratif';

// En-tete de la fiche du voyage (lot T3, T3-02, D-196 (1)) : statut
// administratif calcule par la vue serveur v_rotations_statut (droits du
// lecteur), pieces manquantes et controles ouverts, chacun avec le lien vers
// la page ou se fait l'action. Lecture seule : aucun statut ne se modifie ici.

export const StatutAdministratifVoyage = ({ tripId, vehiculeId, ficheId }: {
  tripId: string;
  vehiculeId?: string | null;
  ficheId?: string | null;
}) => {
  const [statut, setStatut] = useState<StatutRotation | null | undefined>(undefined);
  const [erreur, setErreur] = useState('');

  useEffect(() => {
    let actif = true;
    supabase.from('v_rotations_statut')
      .select('trip_id, statut_administratif, pieces_manquantes, controles_ouverts, cloture_possible')
      .eq('trip_id', tripId).maybeSingle()
      .then(({ data, error }) => {
        if (!actif) return;
        setErreur(error ? error.message : '');
        setStatut(error ? null : ((data ?? null) as StatutRotation | null));
      });
    return () => { actif = false; };
  }, [tripId]);

  if (statut === undefined) return <p className="mt-2 text-xs text-texte-3" role="status">Statut administratif : chargement…</p>;
  if (erreur) return <p className="mt-2 text-xs text-danger-texte" role="alert">Statut administratif indisponible : {erreur}</p>;
  if (!statut) return <p className="mt-2 text-xs text-texte-3">Statut administratif : non lisible avec vos droits.</p>;

  const s = statut.statut_administratif;
  const def = estStatutAdmin(s) ? STATUTS_ADMIN[s] : null;
  const elements = [
    ...(statut.pieces_manquantes ?? []).map((p) => ({ texte: p, type: 'piece' as const })),
    ...(statut.controles_ouverts ?? []).map((p) => ({ texte: p, type: 'controle' as const })),
  ];
  return (
    <div aria-label="Statut administratif" className="mt-2 flex flex-wrap items-center gap-2 text-sm">
      <span className="text-texte-3">Statut administratif</span>
      <Puce teinte={def?.teinte ?? 'gris'}>{def?.libelle ?? s}</Puce>
      {elements.length === 0
        ? <span className="text-xs text-texte-3">aucune pièce manquante</span>
        : (
          <ul aria-label="Pièces manquantes et contrôles ouverts" className="flex flex-wrap gap-2">
            {elements.map(({ texte, type }) => {
              const action = actionDePiece(texte, { tripId, vehiculeId, ficheId });
              return (
                <li key={texte} className={`rounded-lg px-2 py-1 text-xs ${type === 'piece' ? 'bg-attention-doux text-attention-texte' : 'bg-info-doux text-info-texte'}`}>
                  {texte}
                  {action && <> · <a href={adresseCanonique(action.lien)} className="font-semibold underline">{action.libelle}</a></>}
                </li>
              );
            })}
          </ul>
        )}
    </div>
  );
};
