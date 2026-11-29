import { useCallback, useEffect, useState } from 'react';
import { Download } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useSite } from '../../contexts/SiteContext';
import { Panneau, Provenance, SansDonnees } from '../ui/Panneau';
import { formatNombre } from '../Dashboard/indicateurs';
import { buildCSV } from '../../lib/exports';
import { AXES, libelleLigne, lignesCsv, type Axe, type LigneRapportVoyages } from './rapports';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';

// Rapports par camion, chauffeur, site et shift sur une periode (D-066) :
// rapport_voyages (SECURITY INVOKER, droits et perimetre du lecteur).

const jour = (d: Date) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
const CHAMP = 'rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm';
const duree = (v: number | null, n: number) => (v === null ? <span className="text-texte-3">non mesurée</span> : <>{formatNombre(Number(v))} min <span className="text-xs text-texte-3">({n})</span></>);

export const RapportsVoyages = () => {
  const { siteId, sites } = useSite();
  const [debut, setDebut] = useState(() => { const d = new Date(); return jour(new Date(d.getFullYear(), d.getMonth(), 1)); });
  const [fin, setFin] = useState(() => jour(new Date()));
  const [axe, setAxe] = useState<Axe>('camion');
  const [site, setSite] = useState('');
  const [lignes, setLignes] = useState<LigneRapportVoyages[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    if (!debut || !fin) return;
    setLignes(null);
    const { data, error } = await supabase.rpc('rapport_voyages', { p_debut: debut, p_fin: fin, p_axe: axe, p_site: siteId || site || null });
    setErreur(error ? `Rapport indisponible : ${error.message}` : '');
    setLignes(error || !Array.isArray(data) ? [] : (data as LigneRapportVoyages[]));
    setHeure(new Date());
  }, [debut, fin, axe, site, siteId]);
  useEffect(() => { charger(); }, [charger]);

  const exporter = () => {
    const lien = document.createElement('a');
    lien.href = URL.createObjectURL(new Blob(['﻿' + buildCSV(lignesCsv(axe, lignes ?? []))], { type: 'text/csv;charset=utf-8' }));
    lien.download = `rapport-voyages-${axe}-${debut}-${fin}.csv`;
    lien.click();
    URL.revokeObjectURL(lien.href);
  };

  const total = (lignes ?? []).reduce((a, l) => ({ voyages: a.voyages + l.voyages, livres: a.livres + l.livres }), { voyages: 0, livres: 0 });

  return (
    <Panneau
      titre={`Rapport par ${AXES[axe].libelle.toLowerCase()}`}
      action={<button onClick={exporter} disabled={!lignes || lignes.length === 0} className="flex items-center gap-2 rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm hover:bg-surface-2 disabled:opacity-50"><Download className="h-4 w-4" /> Exporter CSV</button>}
    >
      <div className="mb-4 flex flex-wrap items-end gap-2" role="group" aria-label="Paramètres du rapport">
        <label className="text-sm">Du<input type="date" aria-label="Début de période" value={debut} onChange={(e) => setDebut(e.target.value)} className={`ml-2 ${CHAMP}`} /></label>
        <label className="text-sm">au<input type="date" aria-label="Fin de période" value={fin} onChange={(e) => setFin(e.target.value)} className={`ml-2 ${CHAMP}`} /></label>
        <select aria-label="Axe du rapport" value={axe} onChange={(e) => setAxe(e.target.value as Axe)} className={CHAMP}>
          {(Object.keys(AXES) as Axe[]).map((a) => <option key={a} value={a}>Par {AXES[a].libelle.toLowerCase()}</option>)}
        </select>
        <select aria-label="Site de chargement" value={siteId || site} onChange={(e) => setSite(e.target.value)} disabled={Boolean(siteId)} className={CHAMP}>
          <option value="">Tous les sites</option>
          {sites.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
        </select>
      </div>
      {erreur && <p role="alert" className="mb-3 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {lignes === null ? <p className="text-sm text-texte-3">Chargement…</p> : lignes.length === 0 ? (
        <SansDonnees message="Sans données" detail="Aucun voyage ni incident sur la période et le périmètre choisis." />
      ) : (
        <div className="overflow-x-auto">
          <table className={TABLEAU} aria-label="Rapport de voyages">
            <thead><tr className="border-b border-bordure text-left text-texte-3">
              <th className={ENTETE_COLONNE}>{AXES[axe].libelle}</th>
              <th className={`${ENTETE_COLONNE} text-right`}>Voyages</th><th className={`${ENTETE_COLONNE} text-right`}>Livrés</th>
              <th className={`${ENTETE_COLONNE} text-right`}>Annulés</th><th className={`${ENTETE_COLONNE} text-right`}>Tonnes livrées</th>
              <th className={`${ENTETE_COLONNE} text-right`}>Cycle moyen</th><th className={`${ENTETE_COLONNE} text-right`}>Rotation moyenne</th>
              <th className={`${ENTETE_COLONNE} text-right`}>Incidents</th><th className={`${ENTETE_COLONNE} text-right`}>Litiges</th>
            </tr></thead>
            <tbody>{lignes.map((l) => (
              <tr key={l.cle ?? 'aucune'} className={LIGNE_TABLEAU}>
                <td className={`${CELLULE} font-semibold text-texte`}>{libelleLigne(axe, l)}</td>
                <td className={`${CELLULE} text-right`}>{l.voyages}</td>
                <td className={`${CELLULE} text-right`}>{l.livres}</td>
                <td className={`${CELLULE} text-right`}>{l.annules}</td>
                <td className={`${CELLULE} text-right`}>
                  {l.tonnes === null ? <span className="text-texte-3">sans pesée</span> : `${formatNombre(Number(l.tonnes), 1)} t`}
                  {l.livres_sans_poids > 0 && <span className="block text-xs text-attention-texte">{l.livres_sans_poids} livré(s) sans poids</span>}
                </td>
                <td className={`${CELLULE} text-right`}>{duree(l.cycle_moyen_min, l.cycles_mesures)}</td>
                <td className={`${CELLULE} text-right`}>{duree(l.rotation_moyenne_min, l.rotations_mesurees)}</td>
                <td className={`${CELLULE} text-right`}>{l.incidents}</td>
                <td className={`${CELLULE} text-right`}>{l.litiges}</td>
              </tr>))}</tbody>
          </table>
          <p className="mt-2 text-xs text-texte-3">{total.voyages} voyage(s), {total.livres} livré(s). Tonnes : accepté, sinon reçu, sinon chargé. Cycle : arrivée au chargement → livraison ; rotation : arrivée au chargement → arrivée au chargement suivante du même camion (même jour, même shift) ; entre parenthèses le nombre de mesures. Litiges : voyages passés par l'état litige.</p>
        </div>
      )}
      <Provenance source={`rapport_voyages du ${new Date(debut).toLocaleDateString('fr-FR')} au ${new Date(fin).toLocaleDateString('fr-FR')}, voyages, journal des événements et incidents ; périmètre du lecteur`} heure={heure} />
    </Panneau>
  );
};
