import { useCallback, useEffect, useMemo, useState } from 'react';
import { RefreshCw, ShieldAlert } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { TexteErreur } from '../ui/Etats';
import { etatDerogation, LIBELLES_ETAT_DEROGATION, refusDerogation, type Derogation } from './derogations';

// Derogations HSE de distribution de carburant (D-280, kit 07). Un camion
// charge ou bloque HSE n'est servi par la citerne mobile que sous une
// derogation accordee AU PREALABLE par un compte qui a l'ecriture HSE, autre
// que le pompiste qui saisit la distribution (le serveur le verifie a la
// saisie). Fenetre : debut au plus 24 h dans le passe, 12 h au plus. Une
// derogation ne s'efface jamais : elle s'annule avec un motif. Un camion en
// mouvement reste refuse, meme avec une derogation.

interface Lib { id: string; libelle: string }

const heureLocale = (decalageMinutes = 0) => {
  const d = new Date(Date.now() + decalageMinutes * 60000); d.setSeconds(0, 0);
  return new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16);
};
const quand = (v: string | null) => (v ? new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }) : '—');

export const DerogationsCarburantView = () => {
  const [droits, setDroits] = useState<{ lire: boolean; ecrire: boolean } | null>(null);
  const [lignes, setLignes] = useState<Derogation[] | null>(null);
  const [camions, setCamions] = useState<Lib[]>([]);
  const [noms, setNoms] = useState<Map<string, string>>(new Map());
  const [saisie, setSaisie] = useState({ vehicle_id: '', motif: '', debut: heureLocale(), fin: heureLocale(120) });
  const [annulation, setAnnulation] = useState<{ id: string; motif: string } | null>(null);
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const [luLe, setLuLe] = useState<Date | null>(null);

  const lireDroits = useCallback(async () => {
    const [l, f, e] = await Promise.all([
      supabase.rpc('has_module_view', { p_module: 'hse' }),
      supabase.rpc('has_module_view', { p_module: 'fuel' }),
      supabase.rpc('has_module_write', { p_module: 'hse' }),
    ]);
    if (l.error || f.error || e.error) setErreur((l.error ?? f.error ?? e.error)?.message ?? '');
    setDroits({ lire: l.data === true || f.data === true, ecrire: e.data === true });
  }, []);
  useEffect(() => { void lireDroits(); }, [lireDroits]);

  const charger = useCallback(async () => {
    if (!droits?.lire) return;
    const [d, v, p] = await Promise.all([
      supabase.from('derogations_distribution_hse').select('*').order('debut', { ascending: false }).limit(500),
      supabase.from('vehicles').select('id, registration').neq('status', 'sold').order('registration'),
      supabase.from('profiles').select('id, full_name'),
    ]);
    setErreur(d.error ? `Dérogations indisponibles : ${d.error.message}` : v.error ? `Engins indisponibles : ${v.error.message}` : '');
    setLignes(d.error ? null : ((d.data ?? []) as Derogation[]));
    setCamions((v.data ?? []).map((x) => ({ id: x.id as string, libelle: x.registration as string })));
    setNoms(new Map((p.data ?? []).map((x) => [x.id as string, (x.full_name as string | null) ?? '?'])));
    setLuLe(new Date());
  }, [droits]);
  useEffect(() => { charger(); }, [charger]);

  const immat = useMemo(() => new Map(camions.map((c) => [c.id, c.libelle])), [camions]);
  const maintenant = luLe ?? new Date();
  const refus = refusDerogation(saisie, new Date());

  const accorder = async () => {
    if (refus) { setErreur(refus); return; }
    setBusy(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('accorder_derogation_distribution_hse', {
      p_vehicle_id: saisie.vehicle_id, p_motif: saisie.motif.trim(),
      p_debut: new Date(saisie.debut).toISOString(), p_fin: new Date(saisie.fin).toISOString(),
    });
    setBusy(false);
    if (error) { setErreur(error.message); return; }
    setMessage(`Dérogation accordée pour ${immat.get(saisie.vehicle_id) ?? 'le camion'} du ${quand(new Date(saisie.debut).toISOString())} au ${quand(new Date(saisie.fin).toISOString())}.`);
    setSaisie({ vehicle_id: '', motif: '', debut: heureLocale(), fin: heureLocale(120) });
    await charger();
  };

  const annuler = async () => {
    if (!annulation) return;
    if (annulation.motif.trim().length < 3) { setErreur("Motif d'annulation requis (3 caractères au moins)."); return; }
    setBusy(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('annuler_derogation_distribution_hse', { p_id: annulation.id, p_motif: annulation.motif.trim() });
    setBusy(false);
    if (error) { setErreur(error.message); return; }
    setMessage('Dérogation annulée : les distributions suivantes à ce camion chargé ou bloqué seront refusées.');
    setAnnulation(null);
    await charger();
  };

  if (droits === null) return <p>Chargement…</p>;
  if (!droits.lire) {
    return <div className="space-y-3">
      <h2 className="text-2xl font-black text-texte">Dérogations de distribution carburant</h2>
      {erreur
        ? <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>
        : <p className="rounded-lg bg-action-doux p-3 text-sm text-action-doux-texte">Lecture réservée aux comptes qui ont le droit HSE ou carburant (Administration &gt; Utilisateurs).</p>}
    </div>;
  }

  return <div className="space-y-5">
    <header className="flex flex-wrap items-center justify-between gap-3">
      <div><h2 className="text-2xl font-black text-texte">Dérogations de distribution carburant</h2>
        <p className="text-sm text-texte-3">Un camion chargé ou bloqué HSE n'est servi par la citerne mobile que sous une dérogation accordée avant le plein par l'HSE, jamais par le pompiste lui-même. Un camion en mouvement est toujours refusé.</p></div>
      <button onClick={() => { void lireDroits().then(charger); }} className="flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
    </header>
    {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
    {message && <p role="status" className="rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}

    {droits.ecrire && <Panneau titre="Accorder une dérogation">
      <div className="grid gap-3 text-sm sm:grid-cols-2">
        <label>Camion *<select aria-label="Camion" value={saisie.vehicle_id} onChange={(e) => setSaisie((s) => ({ ...s, vehicle_id: e.target.value }))} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2">
          <option value="">Choisir</option>{camions.map((c) => <option key={c.id} value={c.id}>{c.libelle}</option>)}</select></label>
        <label>Motif * (raison du plein malgré la charge ou le blocage)<input aria-label="Motif" value={saisie.motif} onChange={(e) => setSaisie((s) => ({ ...s, motif: e.target.value }))} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2" /></label>
        <label>Début *<input aria-label="Début" type="datetime-local" value={saisie.debut} onChange={(e) => setSaisie((s) => ({ ...s, debut: e.target.value }))} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2" /></label>
        <label>Fin * (12 h au plus après le début)<input aria-label="Fin" type="datetime-local" value={saisie.fin} onChange={(e) => setSaisie((s) => ({ ...s, fin: e.target.value }))} className="mt-1 w-full rounded border border-bordure-forte px-2 py-2" /></label>
      </div>
      {refus && <p className="mt-2 text-xs text-texte-3">{refus}</p>}
      <button disabled={busy || Boolean(refus)} onClick={() => { void accorder(); }} className="mt-3 rounded-lg bg-action px-4 py-2 text-sm font-bold text-white disabled:opacity-50">Accorder la dérogation</button>
    </Panneau>}

    <Panneau titre="Dérogations">
      {lignes === null ? (erreur ? <SansDonnees message="Liste indisponible" /> : <p>Chargement…</p>) : lignes.length === 0
        ? <SansDonnees message="Aucune dérogation accordée" detail="Sans dérogation, la citerne ne sert pas un camion chargé ou bloqué HSE." />
        : <ul className="divide-y divide-bordure text-sm">{lignes.map((l) => {
          const etat = etatDerogation(l, maintenant);
          return <li key={l.id} className="flex flex-wrap items-start justify-between gap-2 py-2">
            <span><ShieldAlert className="mr-1 inline h-4 w-4" /><b>{immat.get(l.vehicle_id) ?? 'Engin hors liste'}</b> · du {quand(l.debut)} au {quand(l.fin)}
              <span className="block text-xs text-texte-3">Motif : {l.motif} · accordée par {noms.get(l.accordee_par) ?? '?'} le {quand(l.accordee_le)}
                {l.annulee_le && ` · annulée par ${noms.get(l.annulee_par ?? '') ?? '?'} le ${quand(l.annulee_le)} : ${l.motif_annulation ?? ''}`}</span>
            </span>
            <span className="flex items-center gap-2"><Puce teinte={LIBELLES_ETAT_DEROGATION[etat].teinte}>{LIBELLES_ETAT_DEROGATION[etat].texte}</Puce>
              {droits.ecrire && etat !== 'annulee' && etat !== 'terminee'
                && <button onClick={() => setAnnulation({ id: l.id, motif: '' })} className="rounded border border-bordure-forte px-2 py-1 text-xs">Annuler</button>}</span>
            {annulation?.id === l.id && <div className="flex w-full flex-wrap items-end gap-2">
              <label className="grow text-xs">Motif d'annulation *<input aria-label="Motif d'annulation" value={annulation.motif} onChange={(e) => setAnnulation({ id: l.id, motif: e.target.value })} className="mt-1 w-full rounded border border-bordure-forte px-2 py-1" /></label>
              <button disabled={busy} onClick={() => { void annuler(); }} className="rounded bg-danger px-3 py-1 text-xs font-bold text-white disabled:opacity-50">Confirmer l'annulation</button>
              <button onClick={() => setAnnulation(null)} className="rounded border border-bordure-forte px-3 py-1 text-xs">Fermer</button>
            </div>}
          </li>;
        })}</ul>}
      <Provenance source="derogations_distribution_hse (accordées et annulées par fonction serveur, jamais effacées)" heure={luLe} />
    </Panneau>
  </div>;
};
