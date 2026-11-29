import { useCallback, useEffect, useState } from 'react';
import { Eye, FilePlus2 } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { naviguer, poserAnnonce, routeDetail } from '../ui/routeur';
import { libelleRole, STATUTS_DOCUMENT, type StatutDocument } from '../Documents/documents';
import { TexteErreur } from '../ui/Etats';

// Etat mensuel de production (D-146) : document officiel genere par le
// serveur depuis les donnees VALIDEES d'un site sur un mois civil
// (apercu_etat_mensuel_production, generer_etat_mensuel_production). L'ecran
// ne calcule rien : il affiche l'apercu du serveur, puis ouvre la page du
// document (circuit, signature, retour du papier, archivage).

const MODELE = 'ETAT-MENS-PROD';
const CHAMP = 'mt-1 w-full rounded-lg border border-stone-300 px-3 py-2 text-sm';

interface Colonne { cle: string; libelle: string }
interface Tableau { cle: string; titre: string; colonnes: Colonne[]; lignes: Record<string, unknown>[] }
interface Apercu {
  site: { id: string; nom: string | null }; periode: { debut: string; fin: string };
  rotations: number; mois_echu: boolean; peut_generer: boolean;
  documents: { id: string; reference: string; statut: StatutDocument; genere_le: string }[];
  tableaux?: Tableau[]; totaux?: Record<string, number | null>; notes?: string[]; sources?: string[];
}
interface LigneDoc { id: string; reference: string; statut: StatutDocument; site: string | null; periode_du: string | null; etape_en_attente: string | null; role_attendu: string | null }

const moisPrecedent = () => {
  const d = new Date(); d.setUTCDate(1); d.setUTCMonth(d.getUTCMonth() - 1);
  return d.toISOString().slice(0, 7);
};
const nb = (v: unknown) => (v === null || v === undefined ? '—' : typeof v === 'number' ? v.toLocaleString('fr-FR', { maximumFractionDigits: 3 }) : String(v));
const TOTAUX: { cle: string; libelle: string; info?: boolean }[] = [
  { cle: 'rotations', libelle: 'Rotations validées' },
  { cle: 'tonnes_declarees', libelle: 'Tonnes déclarées' },
  { cle: 'tonnes_documentees', libelle: 'Tonnes documentées (ticket CBG)' },
  { cle: 'tonnes_retenues', libelle: 'Tonnes retenues' },
  { cle: 'rotations_sans_ticket', libelle: 'Sans ticket', info: true },
  { cle: 'rotations_en_anomalie', libelle: 'En anomalie', info: true },
  { cle: 'rotations_hors_reconciliation', libelle: 'Hors réconciliation', info: true },
  { cle: 'voyages_livres_non_valides', libelle: 'Livrés non validés', info: true },
  { cle: 'voyages_en_litige', libelle: 'En litige', info: true },
  { cle: 'voyages_rejetes', libelle: 'Rejetés', info: true },
];

export const EtatMensuelProduction = () => {
  const [sites, setSites] = useState<{ id: string; name: string }[]>([]);
  const [site, setSite] = useState('');
  const [mois, setMois] = useState(moisPrecedent);
  const [apercu, setApercu] = useState<Apercu | null>(null);
  const [docs, setDocs] = useState<LigneDoc[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [enCours, setEnCours] = useState(false);
  const [heure, setHeure] = useState<Date | null>(null);

  const chargerDocs = useCallback(async () => {
    const { data, error } = await supabase.from('v_documents')
      .select('id, reference, statut, site, periode_du, etape_en_attente, role_attendu')
      .eq('modele_code', MODELE).order('periode_du', { ascending: false }).order('genere_le', { ascending: false }).limit(100);
    setDocs(error ? [] : ((data ?? []) as LigneDoc[]));
  }, []);

  useEffect(() => {
    supabase.from('sites').select('id, name').order('name').then(({ data }) => {
      const s = (data ?? []) as { id: string; name: string }[];
      setSites(s); setSite((x) => x || s[0]?.id || '');
    });
    chargerDocs();
  }, [chargerDocs]);

  const voir = async () => {
    if (!site || !mois) { setErreur('Choisir un site et un mois.'); return; }
    setEnCours(true); setErreur('');
    const { data, error } = await supabase.rpc('apercu_etat_mensuel_production', { p_site: site, p_mois: `${mois}-01` });
    setEnCours(false);
    if (error) { setErreur(error.message); setApercu(null); return; }
    setApercu(data as Apercu); setHeure(new Date());
  };

  const generer = async () => {
    setEnCours(true); setErreur('');
    const { data, error } = await supabase.rpc('generer_etat_mensuel_production', { p_site: site, p_mois: `${mois}-01` });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    const r = data as { id: string; reference: string };
    poserAnnonce(`État mensuel généré : ${r.reference}. Il attend le visa du chef d'exploitation.`);
    naviguer(routeDetail('reports', r.id));
  };

  const actif = apercu?.documents.find((d) => !['annule', 'remplace'].includes(d.statut)) ?? null;
  const generable = apercu && apercu.peut_generer && apercu.mois_echu && apercu.rotations > 0 && !actif;

  return (
    <div className="space-y-4">
      <Panneau titre="État mensuel de production">
        <p className="mb-3 text-sm text-stone-600">Document officiel produit sans ressaisie depuis les données validées : visa du chef d'exploitation, puis signature du directeur général avec cachet physique ; archivé après retour du papier signé et contrôle.</p>
        <div role="form" aria-label="Paramètres de l'état mensuel" className="grid gap-3 sm:grid-cols-3">
          <label className="text-sm">Site<select value={site} onChange={(e) => { setSite(e.target.value); setApercu(null); }} className={CHAMP}>
            {sites.length === 0 && <option value="">Aucun site dans vos sites autorisés</option>}
            {sites.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}</select></label>
          <label className="text-sm">Mois<input type="month" value={mois} onChange={(e) => { setMois(e.target.value); setApercu(null); }} className={CHAMP} /></label>
          <div className="flex items-end gap-2">
            <button onClick={voir} disabled={enCours || !site} className="flex items-center gap-2 rounded-lg border border-stone-300 bg-white px-3 py-2 text-sm font-semibold disabled:opacity-50"><Eye className="h-4 w-4" /> Aperçu des chiffres</button>
            {generable && <button onClick={generer} disabled={enCours} className="flex items-center gap-2 rounded-lg bg-orange-800 px-3 py-2 text-sm font-semibold text-white disabled:opacity-50"><FilePlus2 className="h-4 w-4" /> Générer</button>}
          </div>
        </div>
        {erreur && <p role="alert" className="mt-3 rounded-lg bg-red-50 p-3 text-sm text-red-700"><TexteErreur>{erreur}</TexteErreur></p>}
      </Panneau>

      {apercu && (
        <Panneau titre={`Aperçu · ${apercu.site.nom ?? 'site'} · ${new Date(`${apercu.periode.debut}T00:00:00`).toLocaleDateString('fr-FR', { month: 'long', year: 'numeric' })}`}>
          {apercu.rotations === 0 ? <SansDonnees message="Aucune donnée validée sur la période" detail="Aucun voyage accepté ou clôturé ce mois sur ce site : l'état ne peut pas être généré." />
            : <>
              {!apercu.mois_echu && <p className="mb-2 rounded-lg bg-amber-50 p-3 text-sm text-amber-900">Mois en cours : l'état se génère une fois le mois échu.</p>}
              {!apercu.peut_generer && <p className="mb-2 rounded-lg bg-stone-50 p-3 text-sm text-stone-700">Génération réservée à un compte ayant l'écriture sur les voyages (le chef d'exploitation vise ensuite, il n'est pas l'auteur).</p>}
              {actif && <p className="mb-2 rounded-lg bg-stone-50 p-3 text-sm">Déjà émis : <a className="font-semibold text-orange-800 hover:underline" href={routeDetail('reports', actif.id)}>{actif.reference}</a> ({STATUTS_DOCUMENT[actif.statut]?.texte ?? actif.statut}). Une erreur se corrige par une nouvelle version depuis sa page.</p>}
              <div className="grid gap-2 sm:grid-cols-4">
                {TOTAUX.map((t) => (
                  <div key={t.cle} className={`rounded-lg border p-2 ${t.info ? 'border-stone-200 bg-stone-50' : 'border-orange-200 bg-orange-50'}`}>
                    <p className="text-xs text-stone-500">{t.libelle}{t.info ? ' (information)' : ''}</p>
                    <p className="text-lg font-bold">{nb(apercu.totaux?.[t.cle])}</p>
                  </div>
                ))}
              </div>
              {(apercu.tableaux ?? []).map((t) => (
                <details key={t.cle} className="mt-3" open={t.cle === 'camion'}>
                  <summary className="cursor-pointer text-sm font-semibold">{t.titre} ({t.lignes.length})</summary>
                  <div className="overflow-x-auto"><table className="mt-1 w-full text-sm">
                    <thead><tr className="border-b text-left text-stone-500">{t.colonnes.map((c) => <th key={c.cle} className="py-1 pr-3">{c.libelle}</th>)}</tr></thead>
                    <tbody>{t.lignes.map((l, i) => <tr key={i} className="border-b border-stone-100">{t.colonnes.map((c) => <td key={c.cle} className="py-1 pr-3">{nb(l[c.cle])}</td>)}</tr>)}</tbody>
                  </table></div>
                </details>
              ))}
              {(apercu.notes?.length ?? 0) > 0 && <ul className="mt-3 list-disc pl-5 text-xs text-stone-500">{apercu.notes!.map((n) => <li key={n}>{n}</li>)}</ul>}
            </>}
          <Provenance source={`apercu_etat_mensuel_production : ${(apercu.sources ?? []).join(', ')}`} heure={heure} />
        </Panneau>
      )}

      <Panneau titre="États mensuels émis">
        {docs === null ? <p role="status" className="text-sm text-stone-500">Chargement…</p>
          : docs.length === 0 ? <SansDonnees message="Aucun état mensuel" />
            : <ul className="divide-y divide-stone-100 text-sm">{docs.map((d) => {
              const st = STATUTS_DOCUMENT[d.statut] ?? { texte: d.statut, teinte: 'gris' as const };
              return (
                <li key={d.id} className="flex flex-wrap items-center justify-between gap-2 py-2">
                  <div>
                    <a href={routeDetail('reports', d.id)} className="font-semibold text-orange-800 hover:underline">{d.reference}</a>
                    <span className="block text-xs text-stone-500">{d.site ?? 'site'} · {d.periode_du ? new Date(`${d.periode_du}T00:00:00`).toLocaleDateString('fr-FR', { month: 'long', year: 'numeric' }) : '—'}
                      {d.etape_en_attente ? ` · attend : ${d.etape_en_attente} (${libelleRole(d.role_attendu)})` : ''}</span>
                  </div>
                  <Puce teinte={st.teinte}>{st.texte}</Puce>
                </li>
              );
            })}</ul>}
      </Panneau>
    </div>
  );
};
