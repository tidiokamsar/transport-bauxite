import { useCallback, useEffect, useMemo, useState } from 'react';
import { RefreshCw, ShieldCheck } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { TexteErreur } from '../ui/Etats';
import {
  ALCOOLEMIE, APTITUDES, STUPEFIANTS, refusPrisePoste,
  type Alcoolemie, type Aptitude, type SaisiePrisePoste, type Stupefiants,
} from './hse';

// Prise de poste du conducteur (HSEC 1, D-279). Saisie directe par l'agent HSE
// (bureau ou tablette), jamais imprimer puis ressaisir. Le serveur applique les
// regles (alcoolemie non realisee = inapte, stupefiants positifs = inapte, levee
// d'une inaptitude par une autre personne, avec motif) et seul le droit hse lit
// le detail ; le Dispatch ne voit qu'apte, inapte ou en attente. Les droits sont
// lus au serveur (has_module_view, has_module_write) : l'administrateur sans le
// droit hse ne lit ni ne saisit rien. Les chauffeurs viennent de
// aptitudes_chauffeurs (nom compris) : l'agent HSE n'a pas besoin du droit drivers.

interface Lib { id: string; libelle: string }
interface Ligne {
  id: string; driver_id: string; date_poste: string; shift_id: string; effectue_le: string; decision: 'apte' | 'inapte';
  alcoolemie: Alcoolemie; stupefiants: Stupefiants; motif_inaptitude: string | null; chauffeur_remplacant: string | null;
  remplace_id: string | null; motif_correction: string | null; agent_id: string; observation: string | null;
  epi_casque: boolean; epi_chaussures: boolean; epi_haute_visibilite: boolean; epi_radio: boolean;
  fatigue: boolean; somnolence: boolean; vigilance_alteree: boolean; medicaments_vigilance: boolean;
}

const aujourdhui = () => new Date().toISOString().slice(0, 10);
const heureLocale = () => { const d = new Date(); d.setSeconds(0, 0); return new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16); };
const quand = (v: string) => new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' });

const EPI: [string, string][] = [['epi_casque', 'Casque'], ['epi_chaussures', 'Chaussures de sécurité'], ['epi_haute_visibilite', 'Tenue haute visibilité'], ['epi_radio', 'Talkie-walkie']];
const VIGILANCE: [string, string][] = [['fatigue', 'Signes de fatigue'], ['somnolence', 'Somnolence'], ['vigilance_alteree', 'Vigilance altérée'], ['medicaments_vigilance', 'Médicaments affectant la vigilance']];

const vide = (): Record<string, string | boolean> => ({
  driver_id: '', vehicle_id: '', effectue_le: heureLocale(), agent_remplace: '', alcoolemie: '', alcoolemie_resultat: '', stupefiants: '',
  decision: '', motif_inaptitude: '', chauffeur_remplacant: '', observation: '', motif_correction: '',
  epi_casque: false, epi_chaussures: false, epi_haute_visibilite: false, epi_radio: false,
  fatigue: false, somnolence: false, vigilance_alteree: false, medicaments_vigilance: false,
});

export const PrisesPosteView = () => {
  const [droits, setDroits] = useState<{ lire: boolean; ecrire: boolean } | null>(null);
  const peutLire = droits?.lire ?? false;
  const peutEcrire = (droits?.lire && droits?.ecrire) ?? false;
  const [agents, setAgents] = useState<Lib[]>([]);
  const [jour, setJour] = useState(aujourdhui());
  const [quart, setQuart] = useState('');
  const [quarts, setQuarts] = useState<Lib[]>([]);
  const [chauffeurs, setChauffeurs] = useState<Lib[]>([]);
  const [camions, setCamions] = useState<Lib[]>([]);
  const [lignes, setLignes] = useState<Ligne[] | null>(null);
  const [aptitudes, setAptitudes] = useState<Map<string, Aptitude>>(new Map());
  const [saisie, setSaisie] = useState(vide());
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const [luLe, setLuLe] = useState<Date | null>(null);

  const lireDroits = useCallback(async () => {
    const [l, e] = await Promise.all([
      supabase.rpc('has_module_view', { p_module: 'hse' }),
      supabase.rpc('has_module_write', { p_module: 'hse' }),
    ]);
    if (l.error || e.error) setErreur((l.error ?? e.error)?.message ?? '');
    setDroits({ lire: l.data === true, ecrire: e.data === true });
  }, []);
  useEffect(() => { void lireDroits(); }, [lireDroits]);

  const charger = useCallback(async () => {
    if (!droits?.lire) return;
    const [q, v, g] = await Promise.all([
      supabase.from('work_shifts').select('id, display_name').eq('is_active', true).order('shift_order'),
      supabase.from('vehicles').select('id, registration').order('registration'),
      supabase.from('profiles').select('id, full_name').eq('status', 'active').order('full_name'),
    ]);
    const listeQuarts = (q.data ?? []).map((x) => ({ id: x.id as string, libelle: x.display_name as string }));
    setQuarts(listeQuarts);
    setCamions((v.data ?? []).map((x) => ({ id: x.id as string, libelle: x.registration as string })));
    setAgents((g.data ?? []).map((x) => ({ id: x.id as string, libelle: (x.full_name as string | null) ?? '?' })));
    const leQuart = quart || listeQuarts[0]?.id || '';
    if (!quart && leQuart) setQuart(leQuart);
    if (!leQuart) {
      setLignes([]);
      setChauffeurs([]);
      setAptitudes(new Map());
      setErreur(q.error?.message ?? v.error?.message ?? g.error?.message ?? '');
      return;
    }
    const [p, a] = await Promise.all([
      supabase.from('hse_prises_poste').select('*').eq('date_poste', jour).eq('shift_id', leQuart).order('effectue_le', { ascending: false }),
      supabase.rpc('aptitudes_chauffeurs', { p_date: jour, p_shift: leQuart }),
    ]);
    // La liste des camions et des agents est facultative (champs non obligatoires) ; une erreur est affichee quand meme.
    setErreur(q.error?.message ?? p.error?.message ?? a.error?.message ?? v.error?.message ?? g.error?.message ?? '');
    const liste = (a.data ?? []) as { driver_id: string; nom: string; aptitude: Aptitude }[];
    setChauffeurs(liste.map((x) => ({ id: x.driver_id, libelle: x.nom })));
    setLignes((p.data ?? []) as Ligne[]);
    setAptitudes(new Map(liste.map((x) => [x.driver_id, x.aptitude])));
    setLuLe(new Date());
  }, [jour, quart, droits]);
  useEffect(() => { charger(); }, [charger]);

  const nom = useMemo(() => new Map(chauffeurs.map((x) => [x.id, x.libelle])), [chauffeurs]);
  // Ligne courante par chauffeur : celle qu'aucune autre ne remplace.
  const courantes = useMemo(() => (lignes ?? []).filter((l) => !(lignes ?? []).some((x) => x.remplace_id === l.id)), [lignes]);
  const existante = courantes.find((l) => l.driver_id === saisie.driver_id);
  const refus = refusPrisePoste(saisie as unknown as SaisiePrisePoste)
    ?? (existante && String(saisie.motif_correction).trim().length < 5 ? 'Une prise de poste existe déjà pour ce chauffeur et ce quart : motif de correction de 5 caractères au moins.' : null);

  const champ = (cle: string, valeur: string | boolean) => setSaisie((s) => ({ ...s, [cle]: valeur }));
  const enregistrer = async () => {
    if (refus) { setErreur(refus); return; }
    if (Number.isNaN(new Date(String(saisie.effectue_le)).getTime())) { setErreur('Heure réelle du contrôle requise.'); return; }
    setBusy(true); setErreur(''); setMessage('');
    const donnees: Record<string, unknown> = { ...saisie, date_poste: jour, shift_id: quart, effectue_le: new Date(String(saisie.effectue_le)).toISOString() };
    for (const k of ['vehicle_id', 'agent_remplace', 'alcoolemie_resultat', 'chauffeur_remplacant', 'observation', 'motif_inaptitude', 'motif_correction']) {
      if (!String(donnees[k] ?? '').trim()) delete donnees[k];
    }
    if (donnees.decision === 'apte') { delete donnees.motif_inaptitude; delete donnees.chauffeur_remplacant; }
    if (!existante) delete donnees.motif_correction;
    const { error } = await supabase.rpc('enregistrer_prise_poste_hse', { p_donnees: donnees });
    setBusy(false);
    if (error) { setErreur(error.message); return; }
    setMessage(saisie.decision === 'inapte' ? 'Prise de poste enregistrée : chauffeur inapte, refusé par le Dispatch pour ce quart.' : 'Prise de poste enregistrée : chauffeur apte.');
    setSaisie(vide());
    await charger();
  };

  if (droits === null) return <p>Chargement…</p>;
  if (!peutLire) {
    return <div className="space-y-3">
      <h2 className="text-2xl font-black text-texte">Prises de poste HSE</h2>
      {erreur
        ? <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>
        : <p className="rounded-lg bg-action-doux p-3 text-sm text-action-doux-texte">Le détail des prises de poste est confidentiel : il faut le droit HSE, donné compte par compte par l'administrateur (Administration &gt; Utilisateurs). Le Dispatch voit seulement apte, inapte ou en attente.</p>}
    </div>;
  }

  return <div className="space-y-5">
    <header className="flex flex-wrap items-center justify-between gap-3">
      <div><h2 className="text-2xl font-black text-texte">Prises de poste HSE</h2>
        <p className="text-sm text-texte-3">HSEC 1 : EPI, alcoolémie, dépistage et vigilance de chaque conducteur, avant le premier départ du quart. Un chauffeur inapte est refusé à l'affectation et au départ.</p>
        <p role="note" className="text-xs text-texte-3">Détail confidentiel : le serveur ne le montre et n'accepte la saisie qu'avec le droit HSE donné au compte, administrateur compris.</p></div>
      <button onClick={() => { void lireDroits().then(charger); }} className="flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
    </header>
    <div className="flex flex-wrap gap-3 text-sm">
      <label>Jour <input type="date" value={jour} onChange={(e) => setJour(e.target.value)} className="ml-1 rounded border border-bordure-forte px-2 py-1" /></label>
      <label>Quart <select value={quart} onChange={(e) => setQuart(e.target.value)} className="ml-1 rounded border border-bordure-forte px-2 py-1">
        {quarts.map((q) => <option key={q.id} value={q.id}>{q.libelle}</option>)}</select></label>
    </div>
    {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
    {message && <p role="status" className="rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}
    {quarts.length === 0 && <SansDonnees message="Aucun quart actif : l'administrateur définit les quarts (Référentiels)." />}

    <Panneau titre="Conducteurs du quart">
      {lignes === null ? <p>Chargement…</p> : chauffeurs.length === 0 ? <SansDonnees message="Aucun chauffeur actif dans votre périmètre" /> :
        <ul className="divide-y divide-bordure text-sm">{chauffeurs.map((c) => {
          const a = aptitudes.get(c.id) ?? 'en_attente';
          const l = courantes.find((x) => x.driver_id === c.id);
          return <li key={c.id} className="flex flex-wrap items-center justify-between gap-2 py-2">
            <span><ShieldCheck className="mr-1 inline h-4 w-4" /><b>{c.libelle}</b>
              {l && <span className="block text-xs text-texte-3">{quand(l.effectue_le)} · alcoolémie : {ALCOOLEMIE[l.alcoolemie]} · stupéfiants : {STUPEFIANTS[l.stupefiants]}
                {l.motif_inaptitude && ` · motif : ${l.motif_inaptitude}`}{l.chauffeur_remplacant && ` · remplaçant : ${nom.get(l.chauffeur_remplacant) ?? '?'}`}
                {l.motif_correction && ` · correction : ${l.motif_correction}`}</span>}
            </span>
            <span className="flex items-center gap-2"><Puce teinte={APTITUDES[a].teinte}>{APTITUDES[a].texte}</Puce>
              {peutEcrire && <button onClick={() => champ('driver_id', c.id)} className="rounded border border-bordure-forte px-2 py-1 text-xs">{l ? 'Corriger' : 'Saisir'}</button>}</span>
          </li>;
        })}</ul>}
      <Provenance source="hse_prises_poste (détail, droit HSE) ; aptitudes_chauffeurs (apte, inapte, en attente)" heure={luLe} />
    </Panneau>

    {peutEcrire && quart && <Panneau titre={existante ? 'Corriger la prise de poste' : 'Nouvelle prise de poste'}>
      <div className="grid gap-3 text-sm sm:grid-cols-2">
        <label>Chauffeur *<select aria-label="Chauffeur" value={String(saisie.driver_id)} onChange={(e) => champ('driver_id', e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2">
          <option value="">Choisir</option>{chauffeurs.map((c) => <option key={c.id} value={c.id}>{c.libelle}</option>)}</select></label>
        <label>Camion prévu<select aria-label="Camion prévu" value={String(saisie.vehicle_id)} onChange={(e) => champ('vehicle_id', e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2">
          <option value="">Non renseigné</option>{camions.map((c) => <option key={c.id} value={c.id}>{c.libelle}</option>)}</select></label>
        <label>Agent HSE remplacé (si vous remplacez l'agent du poste)<select aria-label="Agent HSE remplacé" value={String(saisie.agent_remplace)} onChange={(e) => champ('agent_remplace', e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2">
          <option value="">Aucun</option>{agents.map((a) => <option key={a.id} value={a.id}>{a.libelle}</option>)}</select></label>
        <label>Heure réelle du contrôle *<input aria-label="Heure du contrôle" type="datetime-local" value={String(saisie.effectue_le)} onChange={(e) => champ('effectue_le', e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2" /></label>
        <fieldset><legend className="font-semibold">EPI présents</legend>{EPI.map(([k, t]) => <label key={k} className="mr-3 inline-flex items-center gap-1">
          <input type="checkbox" checked={Boolean(saisie[k])} onChange={(e) => champ(k, e.target.checked)} />{t}</label>)}</fieldset>
        <label>Alcoolémie *<select aria-label="Alcoolémie" value={String(saisie.alcoolemie)} onChange={(e) => champ('alcoolemie', e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2">
          <option value="">Choisir</option>{Object.entries(ALCOOLEMIE).map(([k, t]) => <option key={k} value={k}>{t}</option>)}</select></label>
        <label>Résultat lu (tel qu'affiché par l'appareil)<input aria-label="Résultat d'alcoolémie" value={String(saisie.alcoolemie_resultat)} onChange={(e) => champ('alcoolemie_resultat', e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2" /></label>
        <label>Dépistage de stupéfiants *<select aria-label="Dépistage de stupéfiants" value={String(saisie.stupefiants)} onChange={(e) => champ('stupefiants', e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2">
          <option value="">Choisir</option>{Object.entries(STUPEFIANTS).map(([k, t]) => <option key={k} value={k}>{t}</option>)}</select></label>
        <fieldset><legend className="font-semibold">Vigilance (cocher ce qui est constaté)</legend>{VIGILANCE.map(([k, t]) => <label key={k} className="mr-3 inline-flex items-center gap-1">
          <input type="checkbox" checked={Boolean(saisie[k])} onChange={(e) => champ(k, e.target.checked)} />{t}</label>)}</fieldset>
        <label>Décision *<select aria-label="Décision" value={String(saisie.decision)} onChange={(e) => champ('decision', e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2">
          <option value="">Choisir</option><option value="apte">Apte</option><option value="inapte">Inapte</option></select></label>
        {saisie.decision === 'inapte' && <>
          <label>Motif d'inaptitude * (confidentiel)<input aria-label="Motif d'inaptitude" value={String(saisie.motif_inaptitude)} onChange={(e) => champ('motif_inaptitude', e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2" /></label>
          <label>Chauffeur remplaçant proposé<select aria-label="Chauffeur remplaçant" value={String(saisie.chauffeur_remplacant)} onChange={(e) => champ('chauffeur_remplacant', e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2">
            <option value="">Aucun</option>{chauffeurs.filter((c) => c.id !== saisie.driver_id).map((c) => <option key={c.id} value={c.id}>{c.libelle}</option>)}</select></label>
        </>}
        <label className="sm:col-span-2">Observation<input aria-label="Observation" value={String(saisie.observation)} onChange={(e) => champ('observation', e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2" /></label>
        {existante && <label className="sm:col-span-2">Motif de correction * (une inaptitude ne se lève que par une autre personne que son auteur)
          <input aria-label="Motif de correction" value={String(saisie.motif_correction)} onChange={(e) => champ('motif_correction', e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2" /></label>}
      </div>
      <div className="mt-3 flex items-center gap-3">
        <button onClick={enregistrer} disabled={busy || !!refus} title={refus ?? undefined} className="rounded-lg bg-action px-4 py-2 text-sm font-semibold text-white disabled:opacity-50">Enregistrer la prise de poste</button>
        {refus && <span className="text-xs text-texte-3">{refus}</span>}
      </div>
    </Panneau>}
  </div>;
};
