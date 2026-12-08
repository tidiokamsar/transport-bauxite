import { useCallback, useEffect, useMemo, useState } from 'react';
import { Download, FilePenLine, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { exportToCSV } from '../../lib/exports';
import { useAuth } from '../../contexts/AuthContext';
import { formatNombre } from '../Dashboard/indicateurs';
import { moisCourant } from '../Facturation/revenu';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { TexteErreur } from '../ui/Etats';
import { ecrireRoute, routeDetail } from '../ui/routeur';
import { lignesTarifs, prixMoyenCarburant, type Livraison } from './tarifsCouts';
import { COLONNES_CONTRAT, STATUTS, UNITES_TARIF, VUE_CONTRATS, libelleVersion, type Contrat, type Tarif, type Version } from './types';

// Tarifs et couts (kit 08, D-269) : vue consolidee en lecture des prix
// applicables. Revenu = tarifs des contrats clients ; couts = tarifs des
// contrats de location et autres, prix du litre a chaque livraison CBG et
// cout moyen pondere par cuve (D-237). Une modification de tarif passe par
// un avenant du dossier contractuel (modifier_tarif_par_avenant) : le passe
// n'est jamais recalcule. Aucune valeur par defaut ; chaque devise a part.

interface LivraisonLue extends Livraison { id: string; reference: string; site_id: string }
interface Cmup { stockage_id: string; code: string; cmup: number | null; devise: string | null; motif: string | null; calcule_le: string | null }

const aujourdhui = () => new Date().toISOString().slice(0, 10);
const prix = (x: number | null | undefined, devise: string | null) => (x === null || x === undefined ? '—' : `${formatNombre(Number(x), 2)} ${devise ?? '(devise inconnue)'}`);
const jour = (iso: string) => new Date(`${iso}T00:00:00`).toLocaleDateString('fr-FR');

export const TarifsCoutsView = () => {
  const { hasPermission } = useAuth();
  const peutModifier = hasPermission('contracts', 'edit');
  const [date, setDate] = useState(aujourdhui);
  const [periode, setPeriode] = useState(() => moisCourant(new Date()));
  const [contrats, setContrats] = useState<Contrat[] | null>(null);
  const [versions, setVersions] = useState<Version[]>([]);
  const [tarifs, setTarifs] = useState<Tarif[]>([]);
  const [livraisons, setLivraisons] = useState<LivraisonLue[] | null>(null);
  const [cmup, setCmup] = useState<Cmup[] | null>(null);
  const [historique, setHistorique] = useState(false);
  const [erreur, setErreur] = useState('');
  const [erreurCarburant, setErreurCarburant] = useState('');
  const [luLe, setLuLe] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    if (!periode.du || !periode.au || periode.au < periode.du) { setErreurCarburant('Période invalide : la fin doit suivre le début.'); return; }
    const [c, v, t, l, m] = await Promise.all([
      supabase.from('contrats').select(COLONNES_CONTRAT).order('reference'),
      supabase.from('contrat_versions').select('id, contrat_id, numero, intitule, date_effet, date_signature, resume, document_ref'),
      supabase.from('contrat_tarifs').select('id, version_id, libelle, unite, prix, categorie_materiel, engin, conditions, ordre'),
      supabase.from('livraisons_carburant_cbg').select('id, reference, site_id, date_livraison, prix_litre, volume_litres, devise')
        .gte('date_livraison', periode.du).lte('date_livraison', periode.au).order('date_livraison', { ascending: false }).limit(2000),
      supabase.rpc('cmup_carburant_cuves'),
    ]);
    const e = c.error ?? v.error ?? t.error;
    setErreur(e ? `Dossier contractuel indisponible : ${e.message}` : '');
    setContrats(e ? null : ((c.data ?? []) as Contrat[]));
    setVersions((v.data ?? []) as Version[]);
    setTarifs((t.data ?? []) as Tarif[]);
    setErreurCarburant(l.error ? `Livraisons indisponibles : ${l.error.message}` : m.error ? `Coût moyen par cuve indisponible : ${m.error.message}` : '');
    setLivraisons(l.error ? null : ((l.data ?? []) as LivraisonLue[]));
    setCmup(m.error ? null : ((m.data ?? []) as Cmup[]));
    setLuLe(new Date());
  }, [periode]);
  useEffect(() => { void charger(); }, [charger]);

  const lignes = useMemo(() => (contrats ? lignesTarifs(contrats, versions, tarifs, date) : []), [contrats, versions, tarifs, date]);
  const visibles = useMemo(() => lignes.filter((l) => historique || l.enVigueur), [lignes, historique]);
  const moyennes = useMemo(() => prixMoyenCarburant(livraisons ?? []), [livraisons]);
  const versionsSansTarif = useMemo(() => {
    if (!contrats) return [];
    return contrats.filter((c) => c.statut === 'actif' && !lignes.some((l) => l.contrat.id === c.id && l.enVigueur));
  }, [contrats, lignes]);

  const avenant = (contratId: string, versionId: string, tarifId: string) =>
    ecrireRoute({ vue: VUE_CONTRATS, mode: 'action', id: contratId, action: 'tarif', requete: { version: versionId, tarif: tarifId } });

  return <div className="space-y-5">
    <header className="flex flex-wrap items-center justify-between gap-3">
      <div><h2 className="text-2xl font-black text-texte">Tarifs et coûts</h2>
        <p className="text-sm text-texte-3">Prix applicables à une date : tarifs des contrats clients (revenu) et de location (coût), prix du litre de chaque livraison CBG, coût moyen par cuve. Une modification passe par un avenant du dossier contractuel ; le passé n'est jamais recalculé. Chaque devise à part, sans conversion.</p></div>
      <button onClick={() => { void charger(); }} className="flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
    </header>
    {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}

    <Panneau titre="Tarifs des contrats" action={<button disabled={!visibles.length}
      onClick={() => exportToCSV(visibles.map((l) => ({ contrat: l.contrat.reference, nature: l.nature, contrepartie: l.contrat.contrepartie,
        version: libelleVersion(l.version), date_effet: l.version.date_effet, en_vigueur: l.enVigueur ? 'oui' : 'non', tarif: l.tarif.libelle,
        unite: l.tarif.unite, prix: l.tarif.prix, devise: l.contrat.devise, engin: l.tarif.engin ?? '', categorie: l.tarif.categorie_materiel ?? '' })), `tarifs_${date}`)}
      className="flex items-center gap-1 rounded border border-bordure-forte px-2 py-1 text-xs disabled:opacity-50"><Download className="h-3 w-3" /> Exporter</button>}>
      <div className="mb-3 flex flex-wrap items-center gap-3 text-sm">
        <label>Applicables au <input aria-label="Date d'application" type="date" value={date} onChange={(e) => setDate(e.target.value)} className="ml-1 rounded border border-bordure-forte px-2 py-1" /></label>
        <label className="flex items-center gap-1"><input type="checkbox" checked={historique} onChange={(e) => setHistorique(e.target.checked)} /> Afficher aussi les autres versions (historique et avenants à venir)</label>
      </div>
      {contrats === null ? (erreur ? <SansDonnees message="Tarifs indisponibles (voir l'erreur ci-dessus)" /> : <p>Chargement…</p>)
        : visibles.length === 0 ? <SansDonnees message="Aucun tarif en vigueur à cette date" detail="Les tarifs se saisissent dans le dossier contractuel (contrat initial ou avenant). Aucun prix n'est supposé." />
        : <div className="overflow-x-auto"><table className="min-w-full text-sm">
          <thead><tr className="text-left text-xs text-texte-3"><th className="py-1 pr-2">Nature</th><th className="pr-2">Contrat</th><th className="pr-2">Version</th>
            <th className="pr-2">Tarif</th><th className="pr-2">Engin ou catégorie</th><th className="pr-2 text-right">Prix</th><th>Action</th></tr></thead>
          <tbody className="divide-y divide-bordure">{visibles.map((l) => <tr key={l.tarif.id} className={l.enVigueur ? '' : 'text-texte-3'}>
            <td className="py-1 pr-2"><Puce teinte={l.nature === 'revenu' ? 'vert' : 'orange'}>{l.nature === 'revenu' ? 'Revenu' : 'Coût'}</Puce></td>
            <td className="pr-2"><a className="text-action underline" href={routeDetail(VUE_CONTRATS, l.contrat.id)}>{l.contrat.reference}</a>
              <span className="block text-xs text-texte-3">{l.contrat.contrepartie} · {STATUTS[l.contrat.statut]?.libelle ?? l.contrat.statut}</span></td>
            <td className="pr-2">{libelleVersion(l.version)}<span className="block text-xs text-texte-3">effet le {jour(l.version.date_effet)}{l.enVigueur ? ' · en vigueur' : ''}</span></td>
            <td className="pr-2">{l.tarif.libelle}</td>
            <td className="pr-2">{l.tarif.engin ? 'Engin désigné' : l.tarif.categorie_materiel ?? 'Tarif général'}</td>
            <td className="pr-2 text-right">{prix(l.tarif.prix, l.contrat.devise)} <span className="text-xs text-texte-3">{UNITES_TARIF[l.tarif.unite] ?? l.tarif.unite}</span></td>
            <td>{peutModifier && l.enVigueur && l.contrat.statut !== 'clos'
              ? <a className="flex items-center gap-1 text-xs text-action underline" href={avenant(l.contrat.id, l.version.id, l.tarif.id)}><FilePenLine className="h-3 w-3" /> Modifier par avenant</a>
              : <span className="text-xs text-texte-3">—</span>}</td>
          </tr>)}</tbody>
        </table></div>}
      {versionsSansTarif.length > 0 && <p className="pt-2 text-xs text-attention-texte">Contrats actifs sans tarif en vigueur à cette date :{versionsSansTarif.map((c) => c.reference).join(', ')} (rien n'est valorisé pour ces contrats).</p>}
      <Provenance source="contrats, contrat_versions, contrat_tarifs (version en vigueur = dernière version dont la date d'effet est passée)" heure={luLe} />
    </Panneau>

    <Panneau titre="Carburant CBG : prix du litre" action={<button disabled={!livraisons?.length}
      onClick={() => exportToCSV(livraisons ?? [], `livraisons-cbg_${periode.du}_${periode.au}`)}
      className="flex items-center gap-1 rounded border border-bordure-forte px-2 py-1 text-xs disabled:opacity-50"><Download className="h-3 w-3" /> Exporter</button>}>
      <div className="mb-3 flex flex-wrap gap-3 text-sm">
        <label>Du <input aria-label="Du" type="date" value={periode.du} onChange={(e) => setPeriode((p) => ({ ...p, du: e.target.value }))} className="ml-1 rounded border border-bordure-forte px-2 py-1" /></label>
        <label>Au <input aria-label="Au" type="date" value={periode.au} onChange={(e) => setPeriode((p) => ({ ...p, au: e.target.value }))} className="ml-1 rounded border border-bordure-forte px-2 py-1" /></label>
      </div>
      {erreurCarburant && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreurCarburant}</TexteErreur></p>}
      {livraisons === null ? null : livraisons.length === 0
        ? <SansDonnees message="Aucune livraison lisible sur la période" detail="Le prix du litre se saisit à chaque livraison CBG (module carburant) ; la lecture exige le droit carburant." />
        : <>
          <ul className="mb-3 space-y-1 text-sm">{moyennes.map((m) => <li key={m.devise}>
            Prix moyen pondéré : <b>{prix(m.prix, m.devise)}</b> par litre <span className="text-xs text-texte-3">({m.livraisons} livraison(s), {formatNombre(m.litres, 0)} L)</span></li>)}
            {livraisons.some((l) => l.devise === null) && <li className="text-xs text-attention-texte">Livraisons sans devise (antérieures à D-237) : affichées, jamais valorisées.</li>}</ul>
          <div className="overflow-x-auto"><table className="min-w-full text-sm">
            <thead><tr className="text-left text-xs text-texte-3"><th className="py-1 pr-2">Date</th><th className="pr-2">Bon</th><th className="pr-2 text-right">Litres</th><th className="text-right">Prix du litre</th></tr></thead>
            <tbody className="divide-y divide-bordure">{livraisons.map((l) => <tr key={l.id}>
              <td className="py-1 pr-2">{jour(l.date_livraison)}</td><td className="pr-2 font-mono">{l.reference}</td>
              <td className="pr-2 text-right">{l.volume_litres === null ? '—' : formatNombre(Number(l.volume_litres), 0)}</td>
              <td className="text-right">{prix(l.prix_litre, l.devise)}</td>
            </tr>)}</tbody>
          </table></div>
        </>}
      <Provenance source="livraisons_carburant_cbg (prix au litre du bon CBG, saisi à chaque livraison)" heure={luLe} />
    </Panneau>

    <Panneau titre="Coût moyen par cuve (CMUP)">
      {cmup === null ? null : cmup.length === 0 ? <SansDonnees message="Aucune cuve lisible" detail="Le coût moyen par cuve exige le droit carburant." />
        : <ul className="divide-y divide-bordure text-sm">{cmup.map((c) => <li key={c.stockage_id} className="flex flex-wrap justify-between gap-2 py-1">
          <span className="font-mono">{c.code}</span>
          <span>{c.cmup === null ? <span className="text-texte-3">non calculable{c.motif ? ` : ${c.motif}` : ''}</span> : <>{prix(c.cmup, c.devise)} par litre</>}</span>
        </li>)}</ul>}
      <Provenance source="cmup_carburant_cuves (coût moyen pondéré par cuve et par devise, D-237, D-238)" heure={luLe} />
    </Panneau>
  </div>;
};
