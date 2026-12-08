import { useCallback, useEffect, useState } from 'react';
import { AlertTriangle, LogIn, LogOut, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { TexteErreur } from '../ui/Etats';

// Preparation du poste et pointages de base vie (D-280, lot R3) : les neuf
// compteurs du kit, sortie et retour de la base vie (autorisation serveur,
// trois horloges, ecart d'horloge signale), exceptions du poste attribuees
// et reprisees, ouverture validee par le chef de poste. Les droits sont lus
// au serveur (trips ou planning) : l'ecran n'invente aucun droit local.

interface Lib { id: string; libelle: string }
interface Compteurs { [cle: string]: number | string | null }
interface Pointage {
  id: string; type: 'sortie' | 'retour'; survenu_le: string; horloge_ecartee: boolean;
  note: string | null; vehicle_id: string;
}
interface Exception {
  id: string; categorie: string; description: string; statut: 'ouverte' | 'reprise' | 'resolue';
  vehicle_id: string | null; driver_id: string | null; attribue_a: string | null;
}

const LIBELLES_STATUT_POSTE: Record<string, string> = { planifie: 'planifié', ouvert: 'ouvert', en_cours: 'démarré', cloture: 'clôturé', valide: 'validé', annule: 'annulé' };
// Un poste demarre (en_cours) reste exploitable comme un poste ouvert (contre-revue du 2026-12-07).
const exploitable = (statut: string | null) => statut === 'ouvert' || statut === 'en_cours';
const LIBELLES_CATEGORIE_EXCEPTION: Record<string, string> = {
  non_retour: 'Camion non revenu', sortie_sans_voyage: 'Sortie sans voyage affecté',
  sortie_sans_autorisation: 'Sortie sans autorisation', anomalie: 'Anomalie', autre: 'Autre',
};

const aujourdhui = () => new Date().toISOString().slice(0, 10);
const heureLocale = () => { const d = new Date(); d.setSeconds(0, 0); return new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16); };
const quand = (v: string) => new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' });

const COMPTEURS: [string, string, string][] = [
  ['presents', 'Présents', 'Équipe pointée présente'],
  ['chauffeurs_aptes', 'Chauffeurs aptes', 'Prise de poste HSE conforme'],
  ['chauffeurs_inaptes', 'Inaptes', 'Refusés à l\'affectation'],
  ['chauffeurs_en_attente', 'En attente', 'Pas encore de prise de poste'],
  ['camions_aptes', 'Camions aptes', 'Contrôle du jour conforme'],
  ['camions_a_verifier', 'À vérifier', 'Sans contrôle du jour ou sortis sans retour'],
  ['camions_immobilises', 'Immobilisés', 'Immobilisation ou blocage HSE'],
  ['engins_disponibles', 'Engins disponibles', 'Chargeuses et pelles opérationnelles'],
  ['deja_affectes', 'Déjà affectés', 'Voyages du quart avec camion'],
];

export const PreparationPoste = () => {
  const [droits, setDroits] = useState<{ lire: boolean; ecrire: boolean; ouvrir: boolean } | null>(null);
  const peutLire = droits?.lire ?? false;
  const peutEcrire = (droits?.lire && droits?.ecrire) ?? false;
  const [erreur, setErreur] = useState('');
  const [jour, setJour] = useState(aujourdhui());
  const [quart, setQuart] = useState('');
  const [site, setSite] = useState('');
  const [quarts, setQuarts] = useState<Lib[]>([]);
  const [sites, setSites] = useState<Lib[]>([]);
  const [camions, setCamions] = useState<Lib[]>([]);
  const [agents, setAgents] = useState<Lib[]>([]);
  const [compteurs, setCompteurs] = useState<Compteurs | null>(null);
  const [calculeLe, setCalculeLe] = useState<string | null>(null);
  const [posteOuvert, setPosteOuvert] = useState<string | null>(null);
  const [pointages, setPointages] = useState<Pointage[] | null>(null);
  const [exceptions, setExceptions] = useState<Exception[] | null>(null);
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const [saisie, setSaisie] = useState({ vehicle_id: '', voyage_id: '', type: 'sortie', survenu_le: heureLocale(), note: '' });
  // Voyages planifies ou affectes du camion, de la veille au lendemain : le
  // serveur en deduit le chauffeur a controler ; a designer quand ils portent
  // des chauffeurs differents (seconde contre-revue du 2026-12-08).
  const [voyagesCamion, setVoyagesCamion] = useState<Lib[]>([]);
  const [voyageRecommande, setVoyageRecommande] = useState<Lib | null>(null);
  const [attribution, setAttribution] = useState<{ id: string; agent: string } | null>(null);

  const lireDroits = useCallback(async () => {
    const [t, p] = await Promise.all([
      supabase.rpc('has_module_view', { p_module: 'trips' }),
      supabase.rpc('has_module_write', { p_module: 'trips' }),
    ]);
    if (t.error || p.error) setErreur((t.error ?? p.error)?.message ?? '');
    const tEcriture = t.data === true && p.data === true;
    if (tEcriture) { setDroits({ lire: true, ecrire: true, ouvrir: true }); return; }
    const [vpl, wpl] = await Promise.all([
      supabase.rpc('has_module_view', { p_module: 'planning' }),
      supabase.rpc('has_module_write', { p_module: 'planning' }),
    ]);
    // ouvrir_poste exige l'ecriture trips (le droit planning ne suffit pas).
    setDroits({ lire: vpl.data === true || t.data === true, ecrire: wpl.data === true, ouvrir: false });
  }, []);

  const charger = useCallback(async () => {
    if (!droits?.lire) return;
    const [sh, si] = await Promise.all([
      supabase.from('work_shifts').select('id, display_name').eq('is_active', true).order('shift_order'),
      supabase.from('sites').select('id, name').order('name'),
    ]);
    setQuarts((sh.data ?? []).map((x) => ({ id: x.id as string, libelle: x.display_name as string })));
    setSites((si.data ?? []).map((x) => ({ id: x.id as string, libelle: x.name as string })));
    if (!quart && sh.data?.length) setQuart((sh.data[0] as { id: string }).id);
    if (!site && si.data?.length) setSite((si.data[0] as { id: string }).id);
    if (!quart || !site) return;
    // Revue R3 : pointages du site et du jour du poste (la veille comprise pour
    // le quart de nuit) ; exceptions non resolues des postes du site.
    const veille = new Date(new Date(`${jour}T00:00:00Z`).getTime() - 86400000).toISOString().slice(0, 10);
    const [c, po, pb, ex, vg, pr, ps] = await Promise.all([
      supabase.rpc('preparer_poste', { p_date: jour, p_shift_id: quart, p_site_id: site }),
      supabase.from('postes').select('id, statut').eq('date_poste', jour).eq('shift_id', quart).eq('site_id', site).limit(1),
      supabase.from('pointages_base_vie').select('id, type, survenu_le, horloge_ecartee, note, vehicle_id')
        .eq('site_id', site).gte('survenu_le', `${veille}T12:00:00Z`).lt('survenu_le', `${jour}T23:59:59Z`)
        .order('survenu_le', { ascending: false }),
      supabase.from('exceptions_poste').select('id, categorie, description, statut, vehicle_id, driver_id, attribue_a, poste_id')
        .neq('statut', 'resolue').order('cree_le', { ascending: false }),
      supabase.from('vehicles').select('id, registration').order('registration'),
      supabase.from('profiles').select('id, full_name').eq('status', 'active').order('full_name'),
      supabase.from('postes').select('id').eq('site_id', site),
    ]);
    setErreur(sh.error?.message ?? si.error?.message ?? c.error?.message ?? po.error?.message ?? pb.error?.message ?? ex.error?.message ?? vg.error?.message ?? pr.error?.message ?? ps.error?.message ?? '');
    setCompteurs(c.error ? null : ((c.data ?? null) as Compteurs | null));
    setCalculeLe(c.error ? null : new Date().toISOString());
    setPosteOuvert(po.data?.length ? (po.data[0] as { statut: string }).statut : null);
    setPointages(pb.error ? null : (pb.data ?? []) as Pointage[]);
    const postesSite = new Set((ps.data ?? []).map((x) => (x as { id: string }).id));
    setExceptions(ex.error ? null : ((ex.data ?? []) as (Exception & { poste_id: string })[]).filter((e) => postesSite.has(e.poste_id)));
    setCamions((vg.data ?? []).map((x) => ({ id: x.id as string, libelle: x.registration as string })));
    setAgents((pr.data ?? []).map((x) => ({ id: x.id as string, libelle: (x.full_name as string | null) ?? '?' })));
  }, [droits, jour, quart, site]);

  // Revue R3 : les droits sont lus au montage (sans cet appel l'ecran restait
  // sur « Chargement… »).
  useEffect(() => { void lireDroits(); }, [lireDroits]);
  useEffect(() => { void charger(); }, [charger]);

  useEffect(() => {
    if (!saisie.vehicle_id) { setVoyagesCamion([]); return; }
    let actif = true;
    // Meme plage que le serveur : de la veille au lendemain de l'heure saisie.
    const jourSaisi = saisie.survenu_le.slice(0, 10) || jour;
    const decaler = (n: number) => new Date(new Date(`${jourSaisi}T00:00:00Z`).getTime() + n * 86400000).toISOString().slice(0, 10);
    supabase.from('trips').select('id, reference, planned_date, shift_id, driver_id, driver:drivers(name)')
      .eq('vehicle_id', saisie.vehicle_id).in('etat', ['PLANNED', 'ASSIGNED'])
      .gte('planned_date', decaler(-1)).lte('planned_date', decaler(1)).order('planned_date').limit(50)
      .then(({ data, error }) => {
        if (!actif) return;
        if (error) { setVoyagesCamion([]); setVoyageRecommande(null); return; }
        const lignes = (data ?? []) as { id: string; reference: string; planned_date: string; shift_id: string | null; driver_id: string | null; driver: unknown }[];
        setVoyagesCamion(lignes.map((t) => {
          const chauffeur = (t.driver as { name?: string } | null)?.name ?? 'sans chauffeur';
          const nomQuart = t.shift_id ? quarts.find((q) => q.id === t.shift_id)?.libelle ?? 'quart inactif' : 'sans quart';
          return { id: t.id, libelle: `${t.reference} · ${t.planned_date} · ${nomQuart} · ${chauffeur}` };
        }));
        // Indication seulement (jamais preselectionnee : par defaut le serveur
        // retient le voyage par l'heure de sortie) : le voyage du poste affiche.
        const duPoste = lignes.filter((t) => t.planned_date === jour && t.shift_id === quart);
        const chauffeurs = new Set(duPoste.map((t) => t.driver_id ?? '-'));
        const indique = duPoste.length > 0 && chauffeurs.size === 1 && !chauffeurs.has('-') ? duPoste[0] : null;
        setVoyageRecommande(indique ? { id: indique.id, libelle: indique.reference } : null);
      });
    return () => { actif = false; };
  }, [saisie.vehicle_id, saisie.survenu_le, jour, quart, quarts]);

  const nomCamion = (id: string | null) => camions.find((c) => c.id === id)?.libelle ?? '—';
  const nomAgent = (id: string | null) => agents.find((a) => a.id === id)?.libelle ?? 'à attribuer';

  const pointer = async (type: 'sortie' | 'retour') => {
    if (!saisie.vehicle_id) { setErreur('Choisir le camion.'); return; }
    setBusy(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('pointer_base_vie', {
      p_vehicle: saisie.vehicle_id, p_type: type,
      p_survenu_le: new Date(saisie.survenu_le).toISOString(),
      p_poste_id: exploitable(posteOuvert) ? (compteurs?.poste_id as string ?? null) : null,
      p_voyage_id: type === 'sortie' && saisie.voyage_id ? saisie.voyage_id : null,
      p_note: saisie.note.trim() || null,
    });
    setBusy(false);
    if (error) { setErreur(error.message); return; }
    setMessage(type === 'sortie' ? 'Sortie de base vie enregistrée : autorisée par le serveur.' : 'Retour de base vie enregistré.');
    setSaisie((s) => ({ ...s, vehicle_id: '', voyage_id: '', note: '' }));
    await charger();
  };

  const ouvrir = async () => {
    setBusy(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('ouvrir_poste', { p_date: jour, p_shift_id: quart, p_site_id: site });
    setBusy(false);
    if (error) { setErreur(error.message); return; }
    setMessage('Poste ouvert. Les exceptions ouvertes du site suivent ce poste (reprise).');
    await charger();
  };

  const resoudre = async (id: string) => {
    const note = window.prompt('Note de résolution (5 caractères au moins) :');
    if (!note || note.trim().length < 5) return;
    setErreur('');
    const { error } = await supabase.rpc('resoudre_exception', { p_exception: id, p_note: note.trim() });
    if (error) { setErreur(error.message); return; }
    await charger();
  };

  const attribuer = async () => {
    if (!attribution?.agent) { setErreur("Choisir le compte à qui attribuer l'exception."); return; }
    setErreur('');
    const { error } = await supabase.rpc('attribuer_exception', { p_exception: attribution.id, p_attribue_a: attribution.agent });
    if (error) { setErreur(error.message); return; }
    setAttribution(null);
    await charger();
  };

  if (droits === null) return <p>Chargement…</p>;
  if (!peutLire) {
    return <div className="space-y-3">
      <h2 className="text-2xl font-black text-texte">Préparation du poste</h2>
      {erreur
        ? <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>
        : <p className="rounded-lg bg-action-doux p-3 text-sm text-action-doux-texte">La préparation affiche les neuf compteurs du poste et les pointages de la base vie : il faut le droit d'exploitation, donné par l'administrateur.</p>}
    </div>;
  }

  return <div className="space-y-5">
    <header className="flex flex-wrap items-center justify-between gap-3">
      <div><h2 className="text-2xl font-black text-texte">Préparation du poste</h2>
        <p className="text-sm text-texte-3">Les neuf compteurs avant ouverture ; sortie et retour de la base vie pointés, jamais automatiques. Un camion sorti sans retour reste en exception, attribuée.</p></div>
      <button onClick={() => { void lireDroits().then(charger); }} className="flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
    </header>
    <div className="flex flex-wrap gap-3 text-sm">
      <label>Jour <input type="date" value={jour} onChange={(e) => setJour(e.target.value)} className="ml-1 rounded border border-bordure-forte px-2 py-1" /></label>
      <label>Quart <select value={quart} onChange={(e) => setQuart(e.target.value)} className="ml-1 rounded border border-bordure-forte px-2 py-1">
        {quarts.map((q) => <option key={q.id} value={q.id}>{q.libelle}</option>)}</select></label>
      <label>Site <select value={site} onChange={(e) => setSite(e.target.value)} className="ml-1 rounded border border-bordure-forte px-2 py-1">
        {sites.map((s) => <option key={s.id} value={s.id}>{s.libelle}</option>)}</select></label>
      {posteOuvert && <Puce teinte={exploitable(posteOuvert) ? 'vert' : posteOuvert === 'planifie' ? 'bleu' : 'gris'}>Poste {LIBELLES_STATUT_POSTE[posteOuvert] ?? posteOuvert}</Puce>}
    </div>
    {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
    {message && <p role="status" className="rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}

    <Panneau titre="Les neuf compteurs">
      {!compteurs ? (erreur ? <SansDonnees message="Compteurs indisponibles (voir l'erreur ci-dessus)" /> : <p>Chargement…</p>) :
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-5">
          {COMPTEURS.map(([cle, titre, sousTitre], i) => <div key={cle} className="rounded-xl border border-bordure bg-surface p-3">
            <p className="text-xs text-texte-3">{i + 1}. {titre}</p>
            <p className="text-2xl font-black text-texte">{compteurs[cle] ?? '—'}</p>
            <p className="text-xs text-texte-3">{sousTitre}</p>
          </div>)}
        </div>}
      {compteurs && calculeLe && <p className="pt-2 text-xs text-texte-3">Source : serveur (preparer_poste), jour {jour}, quart et site choisis ; calculé à {quand(calculeLe)}. « — » = sans données.</p>}
      <div className="flex flex-wrap gap-2 pt-2">
        {peutEcrire && droits?.ouvrir && (posteOuvert === null || posteOuvert === 'planifie') && <button onClick={ouvrir} disabled={busy} className="rounded-lg bg-action px-3 py-2 text-sm font-bold text-white">Ouvrir le poste (chef de poste)</button>}
        {(Number(compteurs?.ecarts_horloge ?? 0) > 0) && <Puce teinte="orange">{compteurs?.ecarts_horloge} écart(s) d'horloge signalé(s) sur le poste</Puce>}
      </div>
    </Panneau>

    <Panneau titre="Pointages de la base vie">
      <div className="flex flex-wrap items-end gap-2 pb-3">
        <label>Camion <select value={saisie.vehicle_id} onChange={(e) => setSaisie((s) => ({ ...s, vehicle_id: e.target.value, voyage_id: '' }))}
          className="ml-1 rounded border border-bordure-forte px-2 py-1">
          <option value="">—</option>
          {camions.map((c) => <option key={c.id} value={c.id}>{c.libelle}</option>)}</select></label>
        {saisie.vehicle_id && <label>Voyage <select aria-label="Voyage de la sortie" value={saisie.voyage_id} onChange={(e) => setSaisie((s) => ({ ...s, voyage_id: e.target.value }))}
          className="ml-1 rounded border border-bordure-forte px-2 py-1">
          <option value="">{voyagesCamion.length ? 'Déduit par le serveur' : 'Aucun voyage planifié'}</option>
          {voyagesCamion.map((v) => <option key={v.id} value={v.id}>{v.libelle}</option>)}</select>
          {voyageRecommande && !saisie.voyage_id && <span className="ml-1 text-xs text-texte-3">voyage du poste affiché : {voyageRecommande.libelle}</span>}</label>}
        <label>Heure réelle <input type="datetime-local" value={saisie.survenu_le} onChange={(e) => setSaisie((s) => ({ ...s, survenu_le: e.target.value }))}
          className="ml-1 rounded border border-bordure-forte px-2 py-1" /></label>
        <label>Note <input value={saisie.note} onChange={(e) => setSaisie((s) => ({ ...s, note: e.target.value }))}
          className="ml-1 w-56 rounded border border-bordure-forte px-2 py-1" /></label>
        {peutEcrire && <>
          <button onClick={() => pointer('sortie')} disabled={busy} className="flex items-center gap-1 rounded-lg bg-action px-3 py-2 text-sm font-bold text-white"><LogOut className="h-4 w-4" /> Sortie (scan)</button>
          <button onClick={() => pointer('retour')} disabled={busy} className="flex items-center gap-1 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm"><LogIn className="h-4 w-4" /> Retour</button>
        </>}
      </div>
      {pointages === null ? <p>Chargement…</p> : pointages.length === 0 ? <SansDonnees message="Aucun pointage sur ce site pour ce jour" /> :
        <ul className="divide-y divide-bordure text-sm">
          {pointages.map((p) => <li key={p.id} className="flex flex-wrap items-center justify-between gap-2 py-2">
            <span><b>{p.type === 'sortie' ? 'Sortie' : 'Retour'}</b> · {nomCamion(p.vehicle_id)} · {quand(p.survenu_le)}
              {p.horloge_ecartee && <Puce teinte="orange"><AlertTriangle className="mr-1 inline h-3 w-3" />horloge de l'appareil écartée</Puce>}
              {p.note && <span className="block text-xs text-texte-3">{p.note}</span>}</span>
          </li>)}
        </ul>}
    </Panneau>

    <Panneau titre="Exceptions du poste">
      {exceptions === null ? <p>Chargement…</p> : exceptions.length === 0 ? <SansDonnees message="Aucune exception non résolue sur ce site" /> :
        <ul className="divide-y divide-bordure text-sm">
          {exceptions.map((e) => <li key={e.id} className="flex flex-wrap items-center justify-between gap-2 py-2">
            <span><Puce teinte={e.statut === 'reprise' ? 'bleu' : 'orange'}>{e.statut === 'reprise' ? 'reprise' : 'ouverte'}</Puce>
              {' '}<b>{LIBELLES_CATEGORIE_EXCEPTION[e.categorie] ?? e.categorie}</b> · {e.vehicle_id ? nomCamion(e.vehicle_id) : ''} {e.description}
              <span className="block text-xs text-texte-3">Attribuée à : {nomAgent(e.attribue_a)}</span></span>
            {peutEcrire && e.statut !== 'resolue' && <span className="flex flex-wrap items-center gap-2">
              {attribution?.id === e.id
                ? <>
                  <label className="text-xs">Attribuer à <select aria-label="Compte attributaire" value={attribution.agent}
                    onChange={(ev) => setAttribution({ id: e.id, agent: ev.target.value })}
                    className="ml-1 rounded border border-bordure-forte px-2 py-1">
                    <option value="">—</option>
                    {agents.map((a) => <option key={a.id} value={a.id}>{a.libelle}</option>)}</select></label>
                  <button onClick={attribuer} className="rounded-lg bg-action px-2 py-1 text-xs font-bold text-white">Valider l'attribution</button>
                  <button onClick={() => setAttribution(null)} className="rounded-lg border border-bordure bg-surface px-2 py-1 text-xs">Annuler</button>
                </>
                : <button onClick={() => setAttribution({ id: e.id, agent: e.attribue_a ?? '' })} className="rounded-lg border border-bordure bg-surface px-2 py-1 text-xs">Attribuer</button>}
              <button onClick={() => resoudre(e.id)} className="rounded-lg border border-bordure bg-surface px-2 py-1 text-xs">Résoudre</button>
            </span>}
          </li>)}
        </ul>}
    </Panneau>
  </div>;
};
