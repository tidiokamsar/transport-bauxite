import { useCallback, useEffect, useState } from 'react';
import { FilePlus2 } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { naviguer, poserAnnonce, routeDetail } from '../ui/routeur';
import { ETATS_FICHE, VUE_FICHES } from './cycleFiche';
import { TYPES_FICHE } from './fiches';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';

// Onglet « Fiches » d'un module metier (D-135). Liste les fiches rattachees
// a l'objet (engin, cuve, voyage, poste) et permet d'en preparer une
// nouvelle pour cet objet, avec le meme cycle : preparation, impression,
// remise a l'agent, retour, saisie, controle, validation. Aucune donnee
// metier n'est creee ici : la fiche est creee par creer_fiche_lien et la
// ligne saisie par saisir_ligne_fiche, qui appelle la fonction du module.

export type ColonneLien = 'vehicle_id' | 'trip_id' | 'stockage_id' | 'poste_id';

interface Fiche { id: string; numero: string; type: string; etat: string; date_fiche: string }

const PARAM: Record<ColonneLien, string> = {
  vehicle_id: 'p_vehicle_id',
  trip_id: 'p_trip_id',
  stockage_id: 'p_stockage_id',
  poste_id: 'p_poste_id',
};

const aujourdhui = () => new Date().toISOString().slice(0, 10);

export const FichesLiees = ({ titre, colonne, valeur, siteId, types }: {
  titre: string;
  colonne: ColonneLien;
  valeur: string;
  siteId: string | null;
  types: string[];
}) => {
  const { profile } = useAuth();
  const site = siteId ?? profile?.site_id ?? null;
  const [fiches, setFiches] = useState<Fiche[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [enCours, setEnCours] = useState(false);

  const charger = useCallback(async () => {
    const { data, error } = await supabase.from('fiches_terrain')
      .select('id, numero, type, etat, date_fiche')
      .eq(colonne, valeur)
      .order('date_fiche', { ascending: false })
      .limit(100);
    setErreur(error?.message ?? '');
    setFiches(error ? [] : ((data ?? []) as Fiche[]));
  }, [colonne, valeur]);

  useEffect(() => { charger(); }, [charger]);

  const preparer = async (type: string) => {
    if (!site) { setErreur('Rattacher l\'objet à un site avant de préparer une fiche.'); return; }
    setEnCours(true); setErreur('');
    const corps: Record<string, unknown> = {
      p_type: type, p_date: aujourdhui(), p_site_id: site,
      [PARAM[colonne]]: valeur,
    };
    const { data, error } = await supabase.rpc('creer_fiche_lien', corps);
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    poserAnnonce('Fiche préparée : à imprimer, remettre à l\'agent, puis saisir au retour.');
    naviguer(routeDetail(VUE_FICHES, data as string));
  };

  return (
    <Panneau titre={titre}>
      {erreur && <p role="alert" className="mb-3 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {types.length > 0 && <div className="mb-4 flex flex-wrap gap-2">
        {types.map((t) => (
          <button key={t} onClick={() => preparer(t)} disabled={enCours || !site}
            className="flex items-center gap-2 rounded-lg border border-action/30 bg-action-doux px-3 py-2 text-xs font-semibold text-action-doux-texte disabled:opacity-50">
            <FilePlus2 className="h-3.5 w-3.5" /> Préparer : {TYPES_FICHE[t as keyof typeof TYPES_FICHE]?.libelle ?? t}
          </button>
        ))}
      </div>}
      {!site && types.length > 0 && <p className="mb-3 text-xs text-texte-3">Aucun site rattaché : les fiches ne peuvent pas être préparées.</p>}
      {fiches === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p>
        : fiches.length === 0 ? <SansDonnees message="Aucune fiche liée" detail={types.length ? 'Préparer une fiche ci-dessus ou depuis Fiches terrain.' : 'Imprimer une fiche ci-dessus.'} />
          : (
            <div className="overflow-x-auto">
              <table className={TABLEAU} aria-label={titre}>
                <thead><tr className="border-b border-bordure text-left text-texte-3">
                  <th className={ENTETE_COLONNE}>Numéro</th><th className={ENTETE_COLONNE}>Type</th><th className={ENTETE_COLONNE}>Date</th><th className={ENTETE_COLONNE}>État</th><th className={ENTETE_COLONNE}>Documents</th>
                </tr></thead>
                <tbody>{fiches.map((f) => {
                  const e = ETATS_FICHE[f.etat];
                  return (
                    <tr key={f.id} className={LIGNE_TABLEAU}>
                      <td className={CELLULE}><a href={routeDetail(VUE_FICHES, f.id)} className="font-mono font-bold text-action-doux-texte hover:underline">{f.numero}</a></td>
                      <td className={CELLULE}>{TYPES_FICHE[f.type as keyof typeof TYPES_FICHE]?.libelle ?? f.type}</td>
                      <td className={CELLULE}>{f.date_fiche}</td>
                      <td className={CELLULE}><Puce teinte={e?.teinte ?? 'gris'}>{e?.libelle ?? f.etat}</Puce></td>
                      <td className={CELLULE}><a href={routeDetail(VUE_FICHES, f.id, 'documents')} className="text-xs font-semibold text-action-doux-texte hover:underline">Documents</a></td>
                    </tr>
                  );
                })}</tbody>
              </table>
            </div>
          )}
    </Panneau>
  );
};
