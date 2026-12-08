import { useEffect, useRef, useState } from 'react';
import { PeseeRelevesCbg } from './PeseeRelevesCbg';
import { supabase } from '../../lib/supabase';
import { exportToCSV } from '../../lib/exports';
import { adresseCanonique } from '../ui/routeur';
import { CHAMP, dateHeure, nombre, type ContextePesee } from './peseeContexte';

type Ligne = {
  id: string; ticket: string | null; date_cbg: string | null; immatriculation_cbg: string | null;
  releve_id: string; trip_id: string | null; net_cbg: number | null; net_kogon: number | null;
  ecart_t: number | null; classes: string[];
};

export function PeseeVueEnsemble({ ctx }: { ctx: ContextePesee }) {
  const [lignes, setLignes] = useState<Ligne[] | null>(null);
  const dialogue = useRef<HTMLDialogElement>(null);
  const [detail, setDetail] = useState<Ligne | null>(null);
  const [erreur, setErreur] = useState('');
  const [recherche, setRecherche] = useState('');
  const [maximum, setMaximum] = useState(20);
  const [statut, setStatut] = useState('');
  const [depuis, setDepuis] = useState('');
  useEffect(() => {
    let actif = true;
    void (async () => {
      const resultat: Ligne[] = [];
      const taille = 500;
      for (let debut = 0; actif; debut += taille) {
        const { data, error } = await supabase.from('v_rapprochements_pesee_courants')
          .select('id,ticket,date_cbg,immatriculation_cbg,releve_id,trip_id,net_cbg,net_kogon,ecart_t,classes')
          .order('date_cbg', { ascending: false, nullsFirst: false }).order('id').range(debut, debut + taille - 1);
        if (!actif) return;
        if (error) { setErreur(error.message); return; }
        resultat.push(...((data ?? []) as Ligne[]));
        if ((data?.length ?? 0) < taille) { setLignes(resultat); return; }
      }
    })();
    return () => { actif = false; };
  }, []);
  const rotations = new Map(ctx.voyages.map((v) => [v.id, v.reference]));
  const rotation = (l: Ligne) => rotations.get(l.trip_id ?? '') ?? '—';
  const etat = (l: Ligne) => l.net_cbg == null ? 'Net CBG manquant' :
    l.net_kogon == null ? 'À rapprocher' : l.classes.every((c) => c === 'concordant') && l.classes.length > 0 ? 'Conforme' : 'À examiner';
  const visibles = (lignes ?? []).filter((l) =>
    [l.ticket, l.immatriculation_cbg, rotation(l)].join(' ').toLocaleLowerCase().includes(recherche.trim().toLocaleLowerCase())
    && (!statut || etat(l) === statut) && (!depuis || (l.date_cbg ?? '').slice(0, 10) >= depuis));
  const commun = 'pesee-card rounded-xl border border-bordure bg-surface p-4';
  const nbConformes = visibles.filter((l) => etat(l) === 'Conforme').length;
  return <section aria-label="Vue d’ensemble de la pesée" className="space-y-4">
    {erreur && <p role="alert" className="text-danger-texte">{erreur}</p>}
    {!lignes && !erreur && <p role="status">Chargement des pesées…</p>}
    {lignes && <>
      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
        {[['Lignes affichées', visibles.length], ['Tonnage CBG des lignes affichées', nombre(visibles.reduce((total, l) => total + (l.net_cbg ?? 0), 0))],
          ['Conformes', nbConformes], ['À traiter', visibles.length - nbConformes]].map(([label, valeur]) =>
          <div key={label} className={commun}><p className="text-sm text-texte-3">{label}</p><p className="mt-2 text-2xl font-black text-texte">{valeur}</p></div>)}
      </div>
      <div className="grid gap-4 xl:grid-cols-[minmax(0,1.8fr)_minmax(310px,.85fr)]">
        <section className={commun}>
          <div className="flex flex-wrap justify-between gap-2">
            <div><h2 className="font-bold text-texte">Dernières pesées rapprochées</h2>
              <p className="text-xs text-texte-3">Dernière passe de chaque relevé visible. Les filtres et les indicateurs couvrent toute la sélection.</p></div>
            <button type="button" disabled={!visibles.length} className={CHAMP} onClick={() => exportToCSV(visibles.map((l) => ({
              ticket: l.ticket, date: l.date_cbg, camion: l.immatriculation_cbg, rotation: rotation(l), net_cbg: l.net_cbg,
              net_kogon: l.net_kogon, ecart: l.ecart_t, statut: etat(l),
            })), 'pesees-cbg')}>Exporter la liste</button>
          </div>
          <div className="my-4 flex flex-wrap gap-2">
            <input aria-label="Rechercher un ticket, camion ou une rotation" className={CHAMP} placeholder="Ticket, camion, rotation…" value={recherche} onChange={(e) => setRecherche(e.target.value)} />
            <select aria-label="Statut" className={CHAMP} value={statut} onChange={(e) => setStatut(e.target.value)}>
              <option value="">Tous les statuts</option>{['Conforme', 'À examiner', 'Net CBG manquant', 'À rapprocher'].map((s) => <option key={s}>{s}</option>)}
            </select>
            <input type="date" aria-label="Date CBG à partir du" className={CHAMP} value={depuis} onChange={(e) => setDepuis(e.target.value)} />
          </div>
          <div className="overflow-x-auto"><table className="w-full whitespace-nowrap text-left text-sm">
            <thead><tr>{['Ticket CBG / heure', 'Camion / rotation', 'Net CBG (t)', 'Net KOGON (t)', 'Écart (t)', 'Statut', 'Relevé'].map((h) => <th key={h} scope="col" className="p-2">{h}</th>)}</tr></thead>
            <tbody>{visibles.slice(0, maximum).map((l) => <tr key={l.id} className="border-t border-bordure">
              <td className="p-2 font-semibold">{l.ticket ?? '—'}<div className="text-xs text-texte-3">{l.date_cbg ? dateHeure(l.date_cbg) : '—'}</div></td>
              <td className="p-2">{l.immatriculation_cbg ?? '—'}<div className="text-xs text-texte-3">{rotation(l)}</div></td>
              <td className="p-2">{nombre(l.net_cbg, "")}</td><td className="p-2">{nombre(l.net_kogon, "")}</td>
              <td className="p-2">{nombre(l.ecart_t, "")}</td><td className="p-2"><span className="pesee-pill" data-etat={etat(l)}>{etat(l)}</span></td>
              <td className="p-2"><button type="button" className="text-lien underline" onClick={() => { setDetail(l); dialogue.current?.showModal(); }}>Détail</button></td>
            </tr>)}</tbody>
          </table></div>
          {visibles.length > maximum && <button type="button" className="mt-2 text-sm text-lien underline" onClick={() => setMaximum(maximum + 20)}>Afficher 20 lignes de plus</button>}
          {!visibles.length && <p className="p-3 text-sm text-texte-3">Aucune ligne correspondant aux filtres.</p>}
        </section>
        <div className="space-y-4">
          {ctx.peutEcrire && <PeseeRelevesCbg ctx={ctx} importSeul onRapproche={() => undefined} />}
          <section className={commun}><h2 className="font-bold">Points nécessitant une action</h2>
            <p className="my-2 text-sm text-texte-3">{visibles.length - nbConformes} ligne(s) à traiter dans la liste affichée.</p>
                        {visibles.filter((l) => etat(l) !== 'Conforme').slice(0, 3).map((l) => <div key={l.id} className="border-t border-bordure py-2 text-sm">
              <strong>{etat(l)}</strong><p className="text-xs text-texte-3">{l.ticket ?? 'Ticket non renseigné'} · {l.immatriculation_cbg ?? 'Camion non renseigné'} · {rotation(l)}</p>
            </div>)}
            <a className="text-sm font-semibold text-lien underline" href={adresseCanonique('#/tickets-cbg/anomalies')}>Examiner les anomalies</a></section>
        </div>
      </div>
    </>}
    <dialog ref={dialogue} aria-labelledby="pesee-detail-titre" className="pesee-dialog">
      {detail && <>
        <div className="pesee-detail-head"><h2 id="pesee-detail-titre">Dossier de pesée</h2><form method="dialog"><button aria-label="Fermer le détail">✕</button></form></div>
        <dl className="pesee-detail-grid">
          {Object.entries({ 'Ticket CBG': detail.ticket ?? '—', 'Camion / rotation': (detail.immatriculation_cbg ?? '—') + ' · ' + rotation(detail),
            'Net officiel CBG': nombre(detail.net_cbg), 'Net déclaré KOGON': nombre(detail.net_kogon), 'Écart calculé': nombre(detail.ecart_t), Statut: etat(detail) })
            .map(([label, valeur]) => <div key={label}><dt>{label}</dt><dd>{valeur}</dd></div>)}
        </dl>
        <footer className="pesee-detail-head"><form method="dialog"><button>Fermer</button></form>
          <a className="text-lien underline" href={adresseCanonique('#/tickets-cbg/pieces?releve=' + encodeURIComponent(detail.releve_id))}>Consulter les pièces</a></footer>
      </>}
    </dialog>
  </section>;
}
