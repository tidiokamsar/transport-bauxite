// Publisher Center — Support et versions (programme SIGTB ENTERPRISE, Lot 7).
// Demandes des clients, acces d'assistance TEMPORAIRES (1 a 72 h, motives,
// journalises, jamais de compte partage) et versions publiees du produit.
import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';

interface LigneDemande {
  id: string;
  sujet: string;
  module: string | null;
  priorite: string;
  statut: string;
  resolue_le: string | null;
  note_resolution: string | null;
  organisations: { raison_sociale: string } | null;
}
interface LigneAcces {
  id: string;
  organisation: string;
  motif: string;
  expire_le: string;
  terminee_le: string | null;
}
interface LigneVersion { version: string; notes: string; correctif_securite: boolean; publie_le: string }

export const EditeurSupportView = () => {
  const [demandes, setDemandes] = useState<LigneDemande[] | null>(null);
  const [acces, setAcces] = useState<LigneAcces[]>([]);
  const [versions, setVersions] = useState<LigneVersion[]>([]);
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [version, setVersion] = useState({ v: '', notes: '', correctif: false });

  const charger = useCallback(async () => {
    const [d, a, v] = await Promise.all([
      supabase.from('demandes_support').select('id, sujet, module, priorite, statut, resolue_le, note_resolution, organisations(raison_sociale)').order('cree_le', { ascending: false }),
      supabase.from('interventions_support').select('id, organisation, motif, expire_le, terminee_le').order('accordee_le', { ascending: false }),
      supabase.from('versions_editeur').select('version, notes, correctif_securite, publie_le').order('publie_le', { ascending: false }),
    ]);
    if (d.error || a.error || v.error) setErreur(d.error?.message ?? a.error?.message ?? v.error?.message ?? '');
    setDemandes((d.data as unknown as LigneDemande[]) ?? []);
    setAcces((a.data as LigneAcces[]) ?? []);
    setVersions((v.data as LigneVersion[]) ?? []);
  }, []);

  useEffect(() => { void charger(); }, [charger]);

  const agir = async (rpc: string, args: Record<string, unknown>, libelle: string) => {
    setErreur(''); setMessage('');
    const { error } = await supabase.rpc(rpc, args);
    if (error) setErreur(error.message);
    else setMessage(libelle + ' effectue');
    await charger();
  };

  return (
    <div className="mx-auto max-w-6xl space-y-4 p-4">
      <div>
        <h1 className="text-xl font-bold">Publisher Center — Support et versions</h1>
        <p className="text-sm text-texte-2">
          Les acces d'assistance sont temporaires (1 a 72 heures), motives et journalises — jamais de compte partage.
          Une version majeure ne part jamais chez les clients sans recette et retour arriere documente.
        </p>
      </div>
      {erreur && <p className="rounded-lg bg-red-50 p-3 text-sm text-red-700">{erreur}</p>}
      {message && <p className="rounded-lg bg-green-50 p-3 text-sm text-green-700">{message}</p>}

      <section className="overflow-x-auto rounded-lg border border-bordure bg-white">
        <table className="w-full text-sm">
          <thead className="bg-surface-2 text-left text-texte-2">
            <tr><th className="p-2">Client</th><th className="p-2">Sujet</th><th className="p-2">Module</th><th className="p-2">Priorite</th><th className="p-2">Etat</th><th className="p-2">Action</th></tr>
          </thead>
          <tbody>
            {(demandes ?? []).map((d) => (
              <tr key={d.id} className="border-t border-bordure">
                <td className="p-2">{d.organisations?.raison_sociale ?? '—'}</td>
                <td className="p-2">{d.sujet}</td>
                <td className="p-2">{d.module ?? '—'}</td>
                <td className="p-2">{d.priorite}</td>
                <td className="p-2">{d.statut}</td>
                <td className="p-2">
                  {d.statut !== 'resolue' && (
                    <button className="rounded border border-bordure px-2 py-1 text-xs" onClick={() => {
                      const n = window.prompt('Note de resolution :');
                      if (n) void agir('resoudre_demande_support', { p_id: d.id, p_note: n }, 'Resolution');
                    }}>Resoudre</button>
                  )}
                  {d.statut === 'resolue' && <span className="text-xs text-texte-3">{d.note_resolution}</span>}
                </td>
              </tr>
            ))}
            {demandes !== null && demandes.length === 0 && (
              <tr><td className="p-3 text-texte-3" colSpan={6}>Aucune demande — « Sans donnees ».</td></tr>
            )}
          </tbody>
        </table>
      </section>

      <section className="overflow-x-auto rounded-lg border border-bordure bg-white">
        <table className="w-full text-sm">
          <thead className="bg-surface-2 text-left text-texte-2">
            <tr><th className="p-2">Acces d'assistance</th><th className="p-2">Motif</th><th className="p-2">Expire</th><th className="p-2">Etat</th><th className="p-2">Action</th></tr>
          </thead>
          <tbody>
            {(acces ?? []).map((a) => (
              <tr key={a.id} className="border-t border-bordure">
                <td className="p-2 font-mono text-xs">{a.organisation.slice(0, 8)}…</td>
                <td className="p-2">{a.motif}</td>
                <td className="p-2 text-xs">{new Date(a.expire_le).toLocaleString('fr-FR')}</td>
                <td className="p-2">{a.terminee_le ? 'Termine' : new Date(a.expire_le) > new Date() ? 'En cours' : 'Expiré'}</td>
                <td className="p-2">
                  {!a.terminee_le && (
                    <button className="rounded border border-bordure px-2 py-1 text-xs" onClick={() => void agir('terminer_acces_support', { p_id: a.id }, 'Cloture')}>Cloturer</button>
                  )}
                </td>
              </tr>
            ))}
            {acces.length === 0 && (
              <tr><td className="p-3 text-texte-3" colSpan={5}>Aucun acces d'assistance en cours.</td></tr>
            )}
          </tbody>
        </table>
      </section>

      <section className="rounded-lg border border-bordure bg-white p-4">
        <h2 className="mb-2 font-semibold">Publier une version</h2>
        <div className="flex flex-wrap gap-2">
          <input placeholder="Version (ex. 2.1.0)" className="rounded border border-bordure p-2 text-sm" value={version.v}
            onChange={(e) => setVersion({ ...version, v: e.target.value })} />
          <input placeholder="Notes de version" className="flex-1 rounded border border-bordure p-2 text-sm" value={version.notes}
            onChange={(e) => setVersion({ ...version, notes: e.target.value })} />
          <label className="flex items-center gap-1 text-sm">
            <input type="checkbox" checked={version.correctif} onChange={(e) => setVersion({ ...version, correctif: e.target.checked })} />
            Correctif de securite
          </label>
          <button className="rounded bg-bauxite px-3 py-2 text-sm font-semibold text-white" onClick={() => {
            if (!version.v || !version.notes) { setErreur('Version et notes obligatoires.'); return; }
            void agir('publier_version', { p_version: version.v, p_notes: version.notes, p_correctif: version.correctif }, 'Publication');
          }}>Publier</button>
        </div>
        <ul className="mt-3 space-y-1 text-sm">
          {versions.map((v) => (
            <li key={v.version} className="flex gap-2">
              <span className="font-mono text-xs">{v.version}</span>
              {v.correctif_securite && <span className="rounded-full bg-amber-50 px-2 text-xs font-semibold text-amber-700">securite</span>}
              <span className="text-texte-2">{v.notes}</span>
            </li>
          ))}
          {versions.length === 0 && <li className="text-texte-3">Aucune version publiee — « Sans donnees ».</li>}
        </ul>
      </section>
    </div>
  );
};
