// Ma licence (programme SIGTB ENTERPRISE) : l'etat de la licence de SON
// organisation, tel que signe par l'editeur. Lecture seule ; accessible a
// tout compte connecte rattache a une organisation licenciee.
import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';

interface LigneLicence {
  id: string;
  code: string;
  statut: string;
  modules: string[];
  max_utilisateurs: number | null;
  max_vehicules: number | null;
  max_sites: number | null;
  valide_du: string;
  valide_au: string;
  grace_jours: number;
  formules_editeur: { code: string; libelle: string } | null;
  contrats_editeur: { numero: string; debut: string; fin: string | null; statut: string } | null;
}
interface Evenement { id: number; evenement: string; fait_le: string; details: Record<string, unknown> | null }

const TEINTES: Record<string, string> = {
  active: 'text-green-700 bg-green-50',
  brouillon: 'text-gray-700 bg-gray-100',
  suspendue: 'text-amber-700 bg-amber-50',
  revoquee: 'text-red-700 bg-red-50',
};

export const MaLicenceView = () => {
  const [licence, setLicence] = useState<LigneLicence | null>(null);
  const [journal, setJournal] = useState<Evenement[]>([]);
  const [sansLicence, setSansLicence] = useState(false);
  const [erreur, setErreur] = useState('');

  const charger = useCallback(async () => {
    const l = await supabase.from('licences')
      .select('id, code, statut, modules, max_utilisateurs, max_vehicules, max_sites, valide_du, valide_au, grace_jours, formules_editeur(code, libelle), contrats_editeur(numero, debut, fin, statut)')
      .order('cree_le', { ascending: false }).limit(1);
    if (l.error) { setErreur(l.error.message); return; }
    const ligne = (l.data as unknown as LigneLicence[])?.[0];
    if (!ligne) { setSansLicence(true); return; }
    setLicence(ligne);
    const j = await supabase.from('journal_licences')
      .select('id, evenement, fait_le, details').eq('licence', ligne.id)
      .order('fait_le', { ascending: false });
    setJournal((j.data as Evenement[]) ?? []);
  }, []);

  useEffect(() => { void charger(); }, [charger]);

  if (sansLicence) {
    return (
      <div className="mx-auto max-w-2xl p-4">
        <h1 className="text-xl font-bold">Ma licence</h1>
        <p className="mt-2 rounded-lg border border-bordure bg-surface-2 p-3 text-sm text-texte-2">
          Sans données : votre organisation n'a pas de licence enregistrée. Contactez votre éditeur.
        </p>
      </div>
    );
  }
  if (erreur) return <p className="mx-auto max-w-2xl p-4 text-sm text-red-700">{erreur}</p>;
  if (!licence) return <p className="mx-auto max-w-2xl p-4 text-sm text-texte-2">Chargement…</p>;

  return (
    <div className="mx-auto max-w-2xl space-y-4 p-4">
      <div>
        <h1 className="text-xl font-bold">Ma licence</h1>
        <p className="text-sm text-texte-2">
          Périmètre signé par l'éditeur (HMAC) : toute modification faite hors des fonctions officielles serait détectée à la vérification.
        </p>
      </div>

      <section className="rounded-lg border border-bordure bg-white p-4">
        <div className="flex items-center justify-between">
          <p className="font-mono text-lg">{licence.code}</p>
          <span className={`rounded-full px-3 py-1 text-sm font-semibold ${TEINTES[licence.statut] ?? 'text-texte-2 bg-surface-2'}`}>{licence.statut}</span>
        </div>
        <dl className="mt-3 grid grid-cols-2 gap-x-4 gap-y-2 text-sm">
          <dt className="text-texte-3">Formule</dt><dd className="font-semibold">{licence.formules_editeur?.code ?? '—'} — {licence.formules_editeur?.libelle ?? '—'}</dd>
          <dt className="text-texte-3">Contrat</dt><dd>{licence.contrats_editeur?.numero ?? '—'} ({licence.contrats_editeur?.statut ?? '—'})</dd>
          <dt className="text-texte-3">Valide du</dt><dd>{licence.valide_du}</dd>
          <dt className="text-texte-3">Valide au</dt><dd>{licence.valide_au} (grace : {licence.grace_jours} j)</dd>
          <dt className="text-texte-3">Limites</dt>
          <dd>{licence.max_utilisateurs ?? '∞'} utilisateurs · {licence.max_vehicules ?? '∞'} véhicules · {licence.max_sites ?? '∞'} sites</dd>
        </dl>
      </section>

      <section className="rounded-lg border border-bordure bg-white p-4">
        <h2 className="mb-2 font-semibold">Modules souscrits ({licence.modules.length})</h2>
        <div className="flex flex-wrap gap-1">
          {licence.modules.sort().map((m) => <span key={m} className="rounded bg-surface-2 px-2 py-0.5 text-xs">{m}</span>)}
        </div>
      </section>

      <section className="rounded-lg border border-bordure bg-white p-4">
        <h2 className="mb-2 font-semibold">Historique de la licence</h2>
        <ul className="space-y-1 text-sm">
          {journal.map((e) => (
            <li key={e.id} className="flex gap-2">
              <span className="w-44 shrink-0 text-texte-3">{new Date(e.fait_le).toLocaleString('fr-FR')}</span>
              <span className="font-semibold">{e.evenement}</span>
              <span className="text-texte-2">{e.details ? JSON.stringify(e.details) : ''}</span>
            </li>
          ))}
          {journal.length === 0 && <li className="text-texte-3">Aucun événement.</li>}
        </ul>
      </section>
    </div>
  );
};
