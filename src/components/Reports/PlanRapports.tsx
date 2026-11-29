import { useCallback, useEffect, useMemo, useState } from 'react';
import { Download, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { exportToCSV } from '../../lib/exports';
import { bornesMois, nomFichier } from '../../lib/rapports';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { routeDetail } from '../ui/routeur';
import { STATUTS_DOCUMENT, type StatutDocument } from '../Documents/documents';
import { ETATS_PLAN, FAMILLES_PLAN, compterEtats, type LignePlan } from './rapportsAProduire';
import { TexteErreur } from '../ui/Etats';

// Rapports a produire (D-253) : liste calculee par le serveur
// (rapports_a_produire) des rapports attendus sur la periode et de leur
// etat. Aucun envoi, aucune generation automatique : chaque rapport se
// genere depuis son onglet (document officiel) ou se fige (rapport de poste).

const CHAMP = 'mt-1 w-full rounded border border-stone-300 px-3 py-2 text-sm';
const moisCourant = () => new Date().toISOString().slice(0, 7);
const dateFr = (iso: string) => iso.split('-').reverse().join('/');

export const PlanRapports = () => {
  const [mois, setMois] = useState(moisCourant);
  const [site, setSite] = useState('');
  const [famille, setFamille] = useState('');
  const [sites, setSites] = useState<{ id: string; name: string }[]>([]);
  const [lignes, setLignes] = useState<LignePlan[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  useEffect(() => {
    supabase.from('sites').select('id, name').order('name').then(({ data }) => setSites((data ?? []) as { id: string; name: string }[]));
  }, []);

  const charger = useCallback(async () => {
    const b = bornesMois(mois);
    if (!b) { setLignes(null); return; }
    setErreur(''); setLignes(null);
    const { data, error } = await supabase.rpc('rapports_a_produire', { p_debut: b.debut, p_fin: b.fin, p_site: site || null });
    if (error) setErreur(error.message);
    setLignes((data ?? []) as LignePlan[]);
    setHeure(new Date());
  }, [mois, site]);
  useEffect(() => { charger(); }, [charger]);

  const visibles = useMemo(() => (lignes ?? []).filter((l) => !famille || l.famille === famille)
    .sort((a, b) => a.rang - b.rang || a.periode_debut.localeCompare(b.periode_debut) || (a.site ?? '').localeCompare(b.site ?? '')), [lignes, famille]);
  const comptes = useMemo(() => compterEtats(visibles), [visibles]);
  const titre = `Rapports à produire ${mois.split('-').reverse().join('/')}${site ? ` · ${sites.find((s) => s.id === site)?.name ?? 'site'}` : ''}`;

  const exporter = () => exportToCSV(visibles.map((l) => ({
    Rapport: l.libelle, Code: l.code, Site: l.site ?? 'Tous les sites', Du: l.periode_debut, Au: l.periode_fin,
    État: ETATS_PLAN[l.etat]?.texte ?? l.etat, Référence: l.reference ?? '', 'Statut du document': l.statut_document ?? '', Détail: l.detail ?? '',
    'Calculé le': l.calcule_le,
  })), nomFichier(titre));

  return <div className="space-y-5">
    <header className="flex flex-wrap items-center justify-between gap-3">
      <div><h2 className="text-2xl font-black text-stone-900">Rapports à produire</h2>
        <p className="text-sm text-stone-500">Rapports attendus sur la période et leur état, calculés par le serveur selon vos droits et votre périmètre. Aucun envoi externe ; chaque rapport se génère depuis son onglet.</p></div>
      <button onClick={charger} className="flex items-center gap-2 rounded-lg border border-stone-200 bg-white px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
    </header>
    {erreur && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700"><TexteErreur>{erreur}</TexteErreur></p>}

    <Panneau titre="Période">
      <div role="form" aria-label="Paramètres des rapports à produire" className="grid gap-3 sm:grid-cols-3">
        <label className="text-sm">Mois<input type="month" value={mois} onChange={(e) => setMois(e.target.value)} className={CHAMP} /></label>
        <label className="text-sm">Site<select value={site} onChange={(e) => setSite(e.target.value)} className={CHAMP}>
          <option value="">Tous les sites du périmètre</option>{sites.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}</select></label>
        <label className="text-sm">Famille<select value={famille} onChange={(e) => setFamille(e.target.value)} className={CHAMP}>
          <option value="">Toutes</option>{Object.entries(FAMILLES_PLAN).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></label>
      </div>
    </Panneau>

    <Panneau titre={titre} action={<button disabled={visibles.length === 0} onClick={exporter}
      className="flex items-center gap-1 rounded-lg border border-stone-300 px-3 py-1.5 text-sm disabled:opacity-50"><Download className="h-4 w-4" /> Export CSV</button>}>
      {lignes === null ? <p role="status" className="text-sm text-stone-500">Calcul…</p>
        : visibles.length === 0 ? <SansDonnees message="Aucun rapport attendu" detail="Aucun site, poste ou mois dans vos sites autorisés pour ces paramètres." />
        : <>
          <ul aria-label="Synthèse des états" className="mb-3 flex flex-wrap gap-2 text-sm">
            {comptes.map((c) => <li key={c.etat}><Puce teinte={ETATS_PLAN[c.etat]?.teinte ?? 'gris'}>{ETATS_PLAN[c.etat]?.texte ?? c.etat} : {c.nombre}</Puce></li>)}
          </ul>
          <div className="overflow-x-auto"><table className="w-full text-sm"><thead><tr className="border-b text-left text-stone-500">
            <th className="py-2 pr-3">Rapport</th><th className="py-2 pr-3">Site</th><th className="py-2 pr-3">Période</th>
            <th className="py-2 pr-3">État</th><th className="py-2 pr-3">Référence</th><th className="py-2">Détail</th></tr></thead>
            <tbody>{visibles.map((l) => {
              const e = ETATS_PLAN[l.etat] ?? { texte: l.etat, teinte: 'gris' as const };
              const st = l.statut_document ? STATUTS_DOCUMENT[l.statut_document as StatutDocument]?.texte ?? l.statut_document : null;
              return <tr key={`${l.code}-${l.site_id ?? 'tous'}-${l.periode_debut}-${l.reference ?? ''}-${l.detail ?? ''}`} className="border-b border-stone-100">
                <td className="py-1.5 pr-3">{l.libelle}</td>
                <td className="py-1.5 pr-3">{l.site ?? 'Tous les sites'}</td>
                <td className="py-1.5 pr-3">{l.periode_debut === l.periode_fin ? dateFr(l.periode_debut) : `${dateFr(l.periode_debut)} au ${dateFr(l.periode_fin)}`}</td>
                <td className="py-1.5 pr-3"><Puce teinte={e.teinte}>{e.texte}</Puce></td>
                <td className="py-1.5 pr-3">{l.document_id
                  ? <a href={routeDetail('reports', l.document_id)} className="font-semibold text-orange-800 hover:underline">{l.reference}</a>
                  : l.reference ?? '—'}{st ? <span className="block text-xs text-stone-500">{st}</span> : null}</td>
                <td className="py-1.5 text-xs text-stone-500">{l.detail ?? ''}</td>
              </tr>;
            })}</tbody></table></div>
        </>}
      <Provenance source="rapports_a_produire : postes et rapports figés, documents officiels (RAPPORT-JOUR, ETAT-MENS-PROD, ETAT-NEEMBA), rotations et fiches validées" heure={heure} />
    </Panneau>
  </div>;
};
