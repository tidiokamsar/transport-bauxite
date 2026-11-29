// Publisher Center — licences (programme SIGTB ENTERPRISE, Lots 3-5).
// Console de l'editeur : creation, activation, suspension, reactivation,
// revocation, renouvellement ; tout passe par les fonctions serveur signees
// (HMAC). L'ecran se montre aux comptes de l'editeur (module 'editeur').
import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';

interface LigneLicence {
  id: string;
  code: string;
  statut: string;
  valide_du: string;
  valide_au: string;
  modules: string[];
  max_utilisateurs: number | null;
  max_vehicules: number | null;
  max_sites: number | null;
  organisations: { raison_sociale: string } | null;
  formules_editeur: { libelle: string } | null;
}
interface Evenement {
  id: number;
  evenement: string;
  fait_le: string;
  details: Record<string, unknown> | null;
}
interface LigneOrganisation { id: string; raison_sociale: string }
interface LigneFormule { id: string; code: string; libelle: string }

const TEINTES: Record<string, string> = {
  active: 'text-green-700 bg-green-50',
  brouillon: 'text-gray-700 bg-gray-100',
  suspendue: 'text-amber-700 bg-amber-50',
  revoquee: 'text-red-700 bg-red-50',
};

const EtatLicence = ({ statut }: { statut: string }) => (
  <span className={`rounded-full px-2 py-0.5 text-xs font-semibold ${TEINTES[statut] ?? 'text-texte-2 bg-surface-2'}`}>
    {statut}
  </span>
);

export const EditeurLicencesView = () => {
  const [lignes, setLignes] = useState<LigneLicence[] | null>(null);
  const [organisations, setOrganisations] = useState<LigneOrganisation[]>([]);
  const [formules, setFormules] = useState<LigneFormule[]>([]);
  const [journal, setJournal] = useState<Evenement[]>([]);
  const [selection, setSelection] = useState<string | null>(null);
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [nouvelle, setNouvelle] = useState({ organisation: '', formule: '', du: '', au: '', utilisateurs: '', vehicules: '', sites: '' });

  const charger = useCallback(async () => {
    const [l, o, f] = await Promise.all([
      supabase.from('licences').select('id, code, statut, valide_du, valide_au, modules, max_utilisateurs, max_vehicules, max_sites, organisations(raison_sociale), formules_editeur(libelle)').order('cree_le', { ascending: false }),
      supabase.from('organisations').select('id, raison_sociale').order('raison_sociale'),
      supabase.from('formules_editeur').select('id, code, libelle').eq('actif', true).order('code'),
    ]);
    if (l.error) setErreur(l.error.message);
    setLignes((l.data as unknown as LigneLicence[]) ?? []);
    setOrganisations((o.data as LigneOrganisation[]) ?? []);
    setFormules((f.data as LigneFormule[]) ?? []);
  }, []);

  useEffect(() => { void charger(); }, [charger]);

  const chargerJournal = useCallback(async (licenceId: string) => {
    const j = await supabase.from('journal_licences').select('id, evenement, fait_le, details').eq('licence', licenceId).order('fait_le', { ascending: false });
    setJournal((j.data as Evenement[]) ?? []);
  }, []);

  const selectionner = (id: string) => { setSelection(id); void chargerJournal(id); };

  const agir = async (rpc: string, args: Record<string, unknown>, libelle: string) => {
    setErreur(''); setMessage('');
    const { error } = await supabase.rpc(rpc, args);
    if (error) setErreur(error.message);
    else setMessage(libelle + ' effectue');
    await charger();
    if (selection) await chargerJournal(selection);
  };

  const motif = (question: string) => window.prompt(question) ?? '';
  const codeSelectionne = () => lignes?.find((l) => l.id === selection)?.code ?? '';

  const creer = async () => {
    setErreur(''); setMessage('');
    if (!nouvelle.organisation || !nouvelle.formule || !nouvelle.du || !nouvelle.au) { setErreur('Organisation, formule et dates obligatoires.'); return; }
    const { error } = await supabase.rpc('creer_licence', {
      p_organisation: nouvelle.organisation,
      p_formule: nouvelle.formule,
      p_modules: null,
      p_max_utilisateurs: nouvelle.utilisateurs ? Number(nouvelle.utilisateurs) : null,
      p_max_vehicules: nouvelle.vehicules ? Number(nouvelle.vehicules) : null,
      p_max_sites: nouvelle.sites ? Number(nouvelle.sites) : null,
      p_valide_du: nouvelle.du,
      p_valide_au: nouvelle.au,
      p_contrat: null,
    });
    if (error) setErreur(error.message);
    else { setMessage('Licence creee (brouillon) et signee'); setNouvelle({ organisation: '', formule: '', du: '', au: '', utilisateurs: '', vehicules: '', sites: '' }); }
    await charger();
  };

  return (
    <div className="mx-auto max-w-6xl space-y-4 p-4">
      <div>
        <h1 className="text-xl font-bold">Publisher Center — Licences</h1>
        <p className="text-sm text-texte-2">
          Licences signees (HMAC) : la clé reste dans le coffre du système ; toute ligne modifiée hors des opérations officielles ressort « signature invalide » à la vérification.
        </p>
      </div>

      {erreur && <p className="rounded-lg bg-red-50 p-3 text-sm text-red-700">{erreur}</p>}
      {message && <p className="rounded-lg bg-green-50 p-3 text-sm text-green-700">{message}</p>}

      <section className="rounded-lg border border-bordure bg-white p-4">
        <h2 className="mb-2 font-semibold">Creer une licence</h2>
        <div className="grid grid-cols-2 gap-2 md:grid-cols-4">
          <select className="rounded border border-bordure p-2 text-sm" value={nouvelle.organisation}
            onChange={(e) => setNouvelle({ ...nouvelle, organisation: e.target.value })}>
            <option value="">Organisation client…</option>
            {organisations.map((o) => <option key={o.id} value={o.id}>{o.raison_sociale}</option>)}
          </select>
          <select className="rounded border border-bordure p-2 text-sm" value={nouvelle.formule}
            onChange={(e) => setNouvelle({ ...nouvelle, formule: e.target.value })}>
            <option value="">Formule…</option>
            {formules.map((f) => <option key={f.id} value={f.id}>{f.code} — {f.libelle}</option>)}
          </select>
          <input type="date" className="rounded border border-bordure p-2 text-sm" value={nouvelle.du}
            onChange={(e) => setNouvelle({ ...nouvelle, du: e.target.value })} />
          <input type="date" className="rounded border border-bordure p-2 text-sm" value={nouvelle.au}
            onChange={(e) => setNouvelle({ ...nouvelle, au: e.target.value })} />
          <input placeholder="Max utilisateurs" className="rounded border border-bordure p-2 text-sm" value={nouvelle.utilisateurs}
            onChange={(e) => setNouvelle({ ...nouvelle, utilisateurs: e.target.value })} />
          <input placeholder="Max vehicules" className="rounded border border-bordure p-2 text-sm" value={nouvelle.vehicules}
            onChange={(e) => setNouvelle({ ...nouvelle, vehicules: e.target.value })} />
          <input placeholder="Max sites" className="rounded border border-bordure p-2 text-sm" value={nouvelle.sites}
            onChange={(e) => setNouvelle({ ...nouvelle, sites: e.target.value })} />
          <button className="rounded bg-bauxite px-3 py-2 text-sm font-semibold text-white" onClick={() => void creer()}>
            Creer la licence
          </button>
        </div>
      </section>

      <section className="overflow-x-auto rounded-lg border border-bordure bg-white">
        <table className="w-full text-sm">
          <thead className="bg-surface-2 text-left text-texte-2">
            <tr>
              <th className="p-2">Code</th><th className="p-2">Client</th><th className="p-2">Formule</th>
              <th className="p-2">Etat</th><th className="p-2">Valide</th><th className="p-2">Limites</th><th className="p-2">Actions</th>
            </tr>
          </thead>
          <tbody>
            {(lignes ?? []).map((l) => (
              <tr key={l.id} className={`border-t border-bordure ${selection === l.id ? 'bg-bauxite-doux' : ''}`}>
                <td className="p-2 font-mono text-xs">{l.code}</td>
                <td className="p-2">{l.organisations?.raison_sociale ?? '—'}</td>
                <td className="p-2">{l.formules_editeur?.libelle ?? '—'}</td>
                <td className="p-2"><EtatLicence statut={l.statut} /></td>
                <td className="p-2 text-xs">{l.valide_du} → {l.valide_au}</td>
                <td className="p-2 text-xs">
                  {l.max_utilisateurs ?? '—'} u / {l.max_vehicules ?? '—'} v / {l.max_sites ?? '—'} s · {l.modules.length} modules
                </td>
                <td className="space-x-1 p-2 text-xs">
                  <button className="rounded border border-bordure px-2 py-1" onClick={() => selectionner(l.id)}>Journal</button>
                  {l.statut !== 'active' && (
                    <button className="rounded border border-bordure px-2 py-1" onClick={() => void agir('activer_licence', { p_code: l.code, p_installation: null }, 'Activation')}>Activer</button>
                  )}
                  {l.statut === 'active' && (
                    <button className="rounded border border-bordure px-2 py-1" onClick={() => { const m = motif('Motif de la suspension :'); if (m) void agir('suspendre_licence', { p_code: l.code, p_motif: m }, 'Suspension'); }}>Suspendre</button>
                  )}
                  {l.statut === 'suspendue' && (
                    <button className="rounded border border-bordure px-2 py-1" onClick={() => { const m = motif('Motif de la reactivation :'); if (m) void agir('reactiver_licence', { p_code: l.code, p_motif: m }, 'Reactivation'); }}>Reactiver</button>
                  )}
                  <button className="rounded border border-bordure px-2 py-1" onClick={() => {
                    const d = window.prompt('Nouvelle date de fin (AAAA-MM-JJ) :');
                    if (d) void agir('renouveler_licence', { p_code: l.code, p_valide_au: d, p_motif: 'Renouvellement' }, 'Renouvellement');
                  }}>Renouveler</button>
                  <button className="rounded border border-bordure px-2 py-1 text-red-700" onClick={() => {
                    const m = motif('Motif de la REVOCATION (definitif) :');
                    if (m) void agir('revoquer_licence', { p_code: l.code, p_motif: m }, 'Revocation');
                  }}>Revoquer</button>
                </td>
              </tr>
            ))}
            {lignes !== null && lignes.length === 0 && (
              <tr><td className="p-3 text-texte-3" colSpan={7}>Aucune licence creee — « Sans donnees », creez la premiere ci-dessus.</td></tr>
            )}
          </tbody>
        </table>
      </section>

      {selection && (
        <section className="rounded-lg border border-bordure bg-white p-4">
          <h2 className="mb-2 font-semibold">Journal de la licence {codeSelectionne()}</h2>
          <ul className="space-y-1 text-sm">
            {journal.map((e) => (
              <li key={e.id} className="flex gap-2">
                <span className="w-44 shrink-0 text-texte-3">{new Date(e.fait_le).toLocaleString('fr-FR')}</span>
                <span className="font-semibold">{e.evenement}</span>
                <span className="text-texte-2">{e.details ? JSON.stringify(e.details) : ''}</span>
              </li>
            ))}
            {journal.length === 0 && <li className="text-texte-3">Aucun evenement.</li>}
          </ul>
        </section>
      )}
    </div>
  );
};
