// Publisher Center — catalogue (programme SIGTB ENTERPRISE, Lot 4).
// Modules commercialisables et composition des formules ; lecture seule ici :
// la composition se modifie par l'editeur dans les tables du catalogue
// (formules_editeur / formule_modules), jamais dans le code.
import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';

interface LigneModule { code: string; libelle: string; commercialisable: boolean }
interface LigneFormule { id: string; code: string; libelle: string; note: string | null; prix_mensuel_usd: string | null; setup_usd: string | null; limite_utilisateurs: number | null; limite_vehicules: number | null; limite_sites: number | null }
interface LigneComposition { formule: string; module: string }

export const EditeurCatalogueView = () => {
  const [modules, setModules] = useState<LigneModule[] | null>(null);
  const [formules, setFormules] = useState<LigneFormule[]>([]);
  const [compositions, setCompositions] = useState<LigneComposition[]>([]);
  const [erreur, setErreur] = useState('');

  const charger = useCallback(async () => {
    const [m, f, fm] = await Promise.all([
      supabase.from('modules_catalogue').select('code, libelle, commercialisable').order('code'),
      supabase.from('formules_editeur').select('id, code, libelle, note, prix_mensuel_usd, setup_usd, limite_utilisateurs, limite_vehicules, limite_sites').order('code'),
      supabase.from('formule_modules').select('formule, module'),
    ]);
    if (m.error || f.error || fm.error) setErreur(m.error?.message ?? f.error?.message ?? fm.error?.message ?? '');
    setModules((m.data as LigneModule[]) ?? []);
    setFormules((f.data as LigneFormule[]) ?? []);
    setCompositions((fm.data as LigneComposition[]) ?? []);
  }, []);

  useEffect(() => { void charger(); }, [charger]);

  return (
    <div className="mx-auto max-w-6xl space-y-4 p-4">
      <div>
        <h1 className="text-xl font-bold">Publisher Center — Catalogue</h1>
        <p className="text-sm text-texte-2">
          Modules commercialisables (codes reels de la plateforme) et composition des formules. Un changement de tarif ou de
          composition ne modifie jamais un contrat deja signe : les licences portent leur propre perimetre signe.
        </p>
      </div>
      {erreur && <p className="rounded-lg bg-red-50 p-3 text-sm text-red-700">{erreur}</p>}

      <section className="overflow-x-auto rounded-lg border border-bordure bg-white">
        <table className="w-full text-sm">
          <thead className="bg-surface-2 text-left text-texte-2">
            <tr><th className="p-2">Code</th><th className="p-2">Module</th><th className="p-2">Commercialisable</th></tr>
          </thead>
          <tbody>
            {(modules ?? []).map((m) => (
              <tr key={m.code} className="border-t border-bordure">
                <td className="p-2 font-mono text-xs">{m.code}</td>
                <td className="p-2">{m.libelle}</td>
                <td className="p-2">{m.commercialisable ? 'Oui' : 'Plus tard (materiel ou perimetre)'}</td>
              </tr>
            ))}
            {modules !== null && modules.length === 0 && (
              <tr><td className="p-3 text-texte-3" colSpan={3}>Sans donnees.</td></tr>
            )}
          </tbody>
        </table>
      </section>

      <div className="grid gap-4 md:grid-cols-2">
        {(formules ?? []).map((f) => {
          const ses = compositions.filter((c) => c.formule === f.id).map((c) => c.module);
          return (
            <section key={f.id} className="rounded-lg border border-bordure bg-white p-4">
              <h2 className="font-semibold">{f.code} — {f.libelle}</h2>
              <p className="text-sm font-bold text-bauxite">
                {f.prix_mensuel_usd === null ? 'Prix non fixe' : f.prix_mensuel_usd === '0.00' || f.prix_mensuel_usd === '0' ? 'Gratuit (30 jours)' : `${f.prix_mensuel_usd} USD / mois`}
                {f.setup_usd !== null && f.setup_usd !== '0.00' && f.setup_usd !== '0' ? ` · installation ${f.setup_usd} USD` : ''}
              </p>
              <p className="text-xs text-texte-2">
                Inclus : {f.limite_utilisateurs ?? '∞'} utilisateurs · {f.limite_vehicules ?? '∞'} véhicules · {f.limite_sites ?? '∞'} sites
              </p>
              {f.note && <p className="text-xs text-texte-3">{f.note}</p>}
              <div className="mt-2 flex flex-wrap gap-1">
                {ses.length === 0 && <span className="text-xs text-texte-3">Sans donnees : composition non definie.</span>}
                {ses.map((code) => (
                  <span key={code} className="rounded bg-surface-2 px-2 py-0.5 text-xs">{code}</span>
                ))}
              </div>
              <p className="mt-2 text-xs text-texte-3">{ses.length} module(s) inclus dans la formule.</p>
            </section>
          );
        })}
      </div>
    </div>
  );
};
