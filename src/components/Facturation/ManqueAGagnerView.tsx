import { useCallback, useEffect, useMemo, useState } from 'react';
import { Download, RefreshCw, TrendingDown } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { exportToCSV } from '../../lib/exports';
import { formatNombre } from '../Dashboard/indicateurs';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { TexteErreur } from '../ui/Etats';
import { routeDetail } from '../ui/routeur';
import {
  LIBELLES_MOTIF_MANQUE, moisCourant, totauxParDevise,
  type LigneManque, type LigneRevenu, type MotifManque,
} from './revenu';

// Revenu admis et manque a gagner (D-280, kit 08), en lecture seule.
// Source : v_revenu_admis (tonnage admissible x prix a la tonne du contrat
// client applicable a la date du voyage) et v_manque_a_gagner (net CBG du
// ticket effectif moins tonnage admissible, par motif). Montants par devise,
// jamais convertis ; voyage sans tarif determinable : compte, jamais valorise.
// « Non rapproche » est un potentiel en attente, pas une perte.

interface Lib { id: string; libelle: string }

const MOTIFS: MotifManque[] = ['exclu', 'ecart_tonnage', 'en_examen', 'non_rapproche'];
const montant = (x: number | null, devise: string) => (x === null ? '—' : `${formatNombre(Number(x), 2)} ${devise}`);
const tonnes = (x: number | null) => (x === null ? '—' : `${formatNombre(Number(x), 2)} t`);

export const ManqueAGagnerView = () => {
  const [periode, setPeriode] = useState(() => moisCourant(new Date()));
  const [site, setSite] = useState('');
  const [sites, setSites] = useState<Lib[]>([]);
  const [revenus, setRevenus] = useState<LigneRevenu[] | null>(null);
  const [manques, setManques] = useState<LigneManque[] | null>(null);
  const [motif, setMotif] = useState<MotifManque | ''>('');
  const [erreur, setErreur] = useState('');
  const [luLe, setLuLe] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    if (!periode.du || !periode.au || periode.au < periode.du) { setErreur('Période invalide : la fin doit suivre le début.'); return; }
    let qr = supabase.from('v_revenu_admis').select('*').gte('jour', periode.du).lte('jour', periode.au);
    let qm = supabase.from('v_manque_a_gagner').select('*').gte('jour', periode.du).lte('jour', periode.au).order('jour', { ascending: false }).limit(5000);
    if (site) { qr = qr.eq('site_id', site); qm = qm.eq('site_id', site); }
    const [r, m, s] = await Promise.all([qr, qm, supabase.from('sites').select('id, name').order('name')]);
    setErreur(r.error ? `Revenu admis indisponible : ${r.error.message}` : m.error ? `Manque à gagner indisponible : ${m.error.message}` : '');
    setRevenus(r.error ? null : ((r.data ?? []) as LigneRevenu[]));
    setManques(m.error ? null : ((m.data ?? []) as LigneManque[]));
    setSites((s.data ?? []).map((x) => ({ id: x.id as string, libelle: x.name as string })));
    setLuLe(new Date());
  }, [periode, site]);
  useEffect(() => { void charger(); }, [charger]);

  const totaux = useMemo(() => (revenus && manques ? totauxParDevise(revenus, manques) : null), [revenus, manques]);
  const detail = useMemo(() => (manques ?? []).filter((l) => !motif || l.motif === motif), [manques, motif]);
  const tronque = (manques?.length ?? 0) >= 5000;

  return <div className="space-y-5">
    <header className="flex flex-wrap items-center justify-between gap-3">
      <div><h2 className="text-2xl font-black text-texte">Revenu admis et manque à gagner</h2>
        <p className="text-sm text-texte-3">Revenu admis : tonnage admis au rapprochement × prix à la tonne du contrat client à la date du voyage. Manque à gagner : net CBG du ticket moins tonnage admis, par motif. Chaque devise à part, sans conversion.</p></div>
      <button onClick={() => { void charger(); }} className="flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
    </header>
    <div className="flex flex-wrap gap-3 text-sm">
      <label>Du <input aria-label="Du" type="date" value={periode.du} onChange={(e) => setPeriode((p) => ({ ...p, du: e.target.value }))} className="ml-1 rounded border border-bordure-forte px-2 py-1" /></label>
      <label>Au <input aria-label="Au" type="date" value={periode.au} onChange={(e) => setPeriode((p) => ({ ...p, au: e.target.value }))} className="ml-1 rounded border border-bordure-forte px-2 py-1" /></label>
      <label>Site <select aria-label="Site" value={site} onChange={(e) => setSite(e.target.value)} className="ml-1 rounded border border-bordure-forte px-2 py-1">
        <option value="">Tous les sites de votre périmètre</option>{sites.map((s) => <option key={s.id} value={s.id}>{s.libelle}</option>)}</select></label>
    </div>
    {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}

    <Panneau titre="Synthèse de la période">
      {totaux === null ? (erreur ? <SansDonnees message="Synthèse indisponible" /> : <p>Chargement…</p>) : totaux.length === 0
        ? <SansDonnees message="Aucun voyage sur la période" detail="Le revenu admis apparaît quand des voyages ont un ticket CBG et un rapprochement." />
        : <div className="space-y-4">{totaux.map((t) => <div key={t.devise} className="overflow-x-auto">
          <h3 className="mb-1 text-sm font-bold text-texte">Devise : {t.devise}</h3>
          <table className="min-w-full text-sm">
            <tbody className="divide-y divide-bordure">
              <tr><th className="py-1 pr-3 text-left font-semibold">Revenu admis</th><td className="py-1 text-right">{montant(t.revenuAdmis, t.devise)}</td>
                <td className="py-1 pl-3 text-xs text-texte-3">{t.voyagesAdmis} voyage(s) admis sur {t.voyages} ; {tonnes(t.tonnesAdmissibles)}
                  {t.sansTarif > 0 && <> ; <Puce teinte="orange">{t.sansTarif} admis sans tarif</Puce> (non valorisés : tarif à saisir dans le dossier contractuel)</>}
                  {t.tarifNonLisible > 0 && <> ; <Puce teinte="gris">{t.tarifNonLisible} admis, tarif non lisible</Puce> (vos droits ne couvrent pas le dossier contractuel : montants non affichés)</>}</td></tr>
              {MOTIFS.map((k) => {
                const c = t.manque[k];
                return <tr key={k}><th className="py-1 pr-3 text-left font-normal">{LIBELLES_MOTIF_MANQUE[k].texte}{!LIBELLES_MOTIF_MANQUE[k].perte && ' (potentiel)'}</th>
                  <td className="py-1 text-right">{c.voyages === 0 ? '—' : montant(c.montant, t.devise)}</td>
                  <td className="py-1 pl-3 text-xs text-texte-3">{c.voyages} voyage(s), {tonnes(c.tonnes)}{c.sansTarif > 0 && `, dont ${c.sansTarif} sans tarif`}{c.tarifNonLisible > 0 && `, dont ${c.tarifNonLisible} au tarif non lisible`} · {LIBELLES_MOTIF_MANQUE[k].detail}</td></tr>;
              })}
            </tbody>
          </table>
        </div>)}</div>}
      <Provenance source="v_revenu_admis et v_manque_a_gagner (tickets CBG effectifs, rapprochement, contrat client)" heure={luLe} />
    </Panneau>

    <Panneau titre="Voyages concernés" action={<button disabled={!detail.length} onClick={() => exportToCSV(detail, `manque-a-gagner_${periode.du}_${periode.au}`)}
      className="flex items-center gap-1 rounded border border-bordure-forte px-2 py-1 text-xs disabled:opacity-50"><Download className="h-3 w-3" /> Exporter</button>}>
      <label className="mb-2 block text-sm">Motif <select aria-label="Motif" value={motif} onChange={(e) => setMotif(e.target.value as MotifManque | '')} className="ml-1 rounded border border-bordure-forte px-2 py-1">
        <option value="">Tous</option>{MOTIFS.map((k) => <option key={k} value={k}>{LIBELLES_MOTIF_MANQUE[k].texte}</option>)}</select></label>
      {tronque && <p className="mb-2 text-xs text-attention-texte">Liste limitée aux 5 000 voyages les plus récents : réduire la période pour tout voir.</p>}
      {manques === null ? null : detail.length === 0 ? <SansDonnees message="Aucun voyage avec manque à gagner pour ce filtre" /> :
        <div className="overflow-x-auto"><table className="min-w-full text-sm">
          <thead><tr className="text-left text-xs text-texte-3"><th className="py-1 pr-2">Jour</th><th className="pr-2">Voyage</th><th className="pr-2">Motif</th>
            <th className="pr-2 text-right">Net CBG</th><th className="pr-2 text-right">Admis</th><th className="pr-2 text-right">Prix / t</th><th className="text-right">Manque</th></tr></thead>
          <tbody className="divide-y divide-bordure">{detail.map((l) => <tr key={l.trip_id}>
            <td className="py-1 pr-2">{new Date(`${l.jour}T00:00:00`).toLocaleDateString('fr-FR')}</td>
            <td className="pr-2"><a className="font-mono text-action underline" href={routeDetail('trips', l.trip_id)}><TrendingDown className="mr-1 inline h-3 w-3" />{l.reference ?? 'voyage'}</a></td>
            <td className="pr-2">{LIBELLES_MOTIF_MANQUE[l.motif].texte}{l.motif_decision && <span className="block text-xs text-texte-3">{l.motif_decision}</span>}</td>
            <td className="pr-2 text-right">{tonnes(l.net_cbg_tonnes)}</td><td className="pr-2 text-right">{tonnes(l.tonnes_admissibles)}</td>
            <td className="pr-2 text-right">{l.prix_tonne === null ? (l.tarif_lisible === false ? 'non lisible' : 'sans tarif') : montant(l.prix_tonne, l.devise ?? '(devise inconnue)')}</td>
            <td className="text-right">{montant(l.manque_a_gagner, l.devise ?? '(devise inconnue)')}</td>
          </tr>)}</tbody>
        </table></div>}
    </Panneau>
  </div>;
};
