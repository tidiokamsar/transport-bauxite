import { useCallback, useEffect, useMemo, useState } from 'react';
import { MapPin, MapPinOff, RefreshCw, ShieldCheck, Truck } from 'lucide-react';
import { TuileIndicateur } from '../ui/TuileIndicateur';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { TexteErreur } from '../ui/Etats';
import { ParcoursCarburant } from './ParcoursCarburant';
import { positionOuverte, refusSortieAire, refusStationnement, type Aire, type Citerne, type PositionCiterne } from './citernes';
import { TitreModule } from '../ui/TitreModule';

// Citernes mobiles et aires de distribution (D-280, kit 07). La citerne ne
// distribue que stationnee dans une aire de distribution autorisee et en
// service ; le serveur l'exige a chaque ligne de distribution (heure reelle).
// Stationner et sortir de l'aire : droit d'ecriture carburant, heure reelle,
// jamais dans le futur. Autoriser une aire : HSE ou administrateur (le
// pompiste n'autorise pas sa propre aire), motif journalise dans les versions
// de la zone. Rien ne s'efface : une position se ferme, une aire se retire.

interface Lib { id: string; libelle: string }

const heureLocale = () => { const d = new Date(); d.setSeconds(0, 0); return new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16); };
const quand = (v: string | null) => (v ? new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }) : '—');
const CHAMP = 'mt-1 w-full rounded border border-bordure-forte px-2 py-2';

export const CiternesView = () => {
  const [droits, setDroits] = useState<{ lire: boolean; carburant: boolean; aires: boolean } | null>(null);
  const [citernes, setCiternes] = useState<Citerne[] | null>(null);
  const [positions, setPositions] = useState<PositionCiterne[]>([]);
  const [aires, setAires] = useState<Aire[]>([]);
  const [engins, setEngins] = useState<Map<string, string>>(new Map());
  const [sites, setSites] = useState<Lib[]>([]);
  const [stationnement, setStationnement] = useState({ stockage_id: '', aire_id: '', depuis: heureLocale(), note: '' });
  const [sortie, setSortie] = useState({ stockage_id: '', jusqu_a: heureLocale(), note: '' });
  const [autorisation, setAutorisation] = useState({ aire_id: '', autorisee: true, motif: '' });
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const [luLe, setLuLe] = useState<Date | null>(null);

  const lireDroits = useCallback(async () => {
    const [l, e, h, a] = await Promise.all([
      supabase.rpc('has_module_view', { p_module: 'fuel' }),
      supabase.rpc('has_module_write', { p_module: 'fuel' }),
      supabase.rpc('has_module_write', { p_module: 'hse' }),
      supabase.rpc('is_admin'),
    ]);
    const err = l.error ?? e.error ?? h.error ?? a.error;
    if (err) setErreur(err.message);
    setDroits({ lire: l.data === true || a.data === true, carburant: e.data === true, aires: h.data === true || a.data === true });
  }, []);
  useEffect(() => { void lireDroits(); }, [lireDroits]);

  const charger = useCallback(async () => {
    if (!droits?.lire) return;
    const [c, p, i, v, s] = await Promise.all([
      supabase.from('stockages_carburant').select('id, code, libelle, site_id, vehicle_id').eq('type', 'citerne_mobile').order('code'),
      supabase.from('positions_citerne').select('id, stockage_id, aire_id, depuis, jusqu_a, note').order('depuis', { ascending: false }).limit(500),
      supabase.from('infrastructures_site').select('id, site_id, code, libelle, type, statut, aire_distribution').neq('statut', 'archivee').order('libelle'),
      supabase.from('vehicles').select('id, registration'),
      supabase.from('sites').select('id, name').order('name'),
    ]);
    setErreur(c.error ? `Citernes indisponibles : ${c.error.message}` : p.error ? `Positions indisponibles : ${p.error.message}`
      : i.error ? `Aires indisponibles : ${i.error.message}` : '');
    setCiternes(c.error ? null : ((c.data ?? []) as Citerne[]));
    setPositions((p.data ?? []) as PositionCiterne[]);
    setAires((i.data ?? []) as Aire[]);
    setEngins(new Map((v.data ?? []).map((x) => [x.id as string, x.registration as string])));
    setSites((s.data ?? []).map((x) => ({ id: x.id as string, libelle: x.name as string })));
    setLuLe(new Date());
  }, [droits]);
  useEffect(() => { void charger(); }, [charger]);

  const nomAire = useMemo(() => new Map(aires.map((a) => [a.id, a.libelle])), [aires]);
  const nomSite = useMemo(() => new Map(sites.map((s) => [s.id, s.libelle])), [sites]);
  const citerneStationnement = (citernes ?? []).find((c) => c.id === stationnement.stockage_id);
  const airesPossibles = aires.filter((a) => a.aire_distribution && a.statut === 'en_service' && a.site_id === citerneStationnement?.site_id);
  const refusS = refusStationnement(stationnement, positions, new Date());
  const refusR = refusSortieAire(sortie, positions, new Date());

  const executer = async (appel: () => PromiseLike<{ error: { message: string } | null }>, succes: string, apres: () => void) => {
    setBusy(true); setErreur(''); setMessage('');
    const { error } = await appel();
    setBusy(false);
    if (error) { setErreur(error.message); return; }
    setMessage(succes); apres();
    await charger();
  };

  // Provenance (CDC 8) en infobulle et pour les lecteurs d'ecran : la tuile garde la ligne de la maquette (D-286).
  const piedCiterne = (texte: string, source: string) => {
    const prov = `${source}${luLe ? ` · lu à ${luLe.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}` : ''}`;
    return <span title={prov}>{texte}<span className="sr-only"> · Source : {prov}</span></span>;
  };

  if (droits === null) return <p>Chargement…</p>;
  if (!droits.lire) {
    return <div className="space-y-3">
      <TitreModule balise="h1" titre="Citernes et aires de distribution" />
      <ParcoursCarburant vue="fuel-citernes" />
      {erreur ? <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>
        : <p className="rounded-lg bg-action-doux p-3 text-sm text-action-doux-texte">Lecture réservée aux comptes qui ont le droit carburant.</p>}
    </div>;
  }

  return <div className="space-y-5">
    <header className="flex flex-wrap items-center justify-between gap-3">
      <div><TitreModule balise="h1" titre="Citernes et aires de distribution" sousTitre={<>La citerne mobile ne sert un camion que stationnée dans une aire de distribution autorisée, en service, du site. Le serveur refuse toute distribution hors aire, à un camion en mouvement, ou à un camion chargé ou bloqué HSE sans dérogation.</>} /></div>
      <button onClick={() => { void lireDroits().then(charger); }} className="flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
    </header>
    <ParcoursCarburant vue="fuel-citernes" />
    <section className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4" aria-label="Synthèse des citernes">
      <TuileIndicateur libelle="Citernes mobiles" teinte="bleu" icone={<Truck className="h-5 w-5" />}
        valeur={citernes === null ? (erreur ? null : undefined) : String(citernes.length)} detail={piedCiterne('Déclarées dans les stockages', 'stockages_carburant')} />
      <TuileIndicateur libelle="Dans une aire" teinte="vert" icone={<MapPin className="h-5 w-5" />}
        valeur={citernes === null ? (erreur ? null : undefined) : String(citernes.filter((c) => positionOuverte(positions, c.id)).length)} detail={piedCiterne('Distribution possible', 'positions_citerne')} />
      <TuileIndicateur libelle="Hors aire" teinte="rouge" icone={<MapPinOff className="h-5 w-5" />}
        valeur={citernes === null ? (erreur ? null : undefined) : String(citernes.filter((c) => !positionOuverte(positions, c.id)).length)} detail={piedCiterne('Distribution refusée par le serveur', 'positions_citerne')} />
      <TuileIndicateur libelle="Aires de distribution en service" teinte="violet" icone={<ShieldCheck className="h-5 w-5" />}
        valeur={citernes === null ? (erreur ? null : undefined) : String(aires.filter((a) => a.aire_distribution && a.statut === 'en_service').length)} detail={piedCiterne('Autorisées par l\'HSE', 'zones du site')} />
    </section>
    {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
    {message && <p role="status" className="rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}

    <Panneau titre="Citernes mobiles">
      {citernes === null ? (erreur ? <SansDonnees message="Liste indisponible" /> : <p>Chargement…</p>) : citernes.length === 0
        ? <SansDonnees message="Aucune citerne mobile" detail="Une citerne se déclare dans Réceptions, cuves et inventaires (type citerne mobile), liée à son camion porteur du même site." />
        : <ul className="divide-y divide-bordure text-sm">{citernes.map((c) => {
          const o = positionOuverte(positions, c.id);
          return <li key={c.id} className="flex flex-wrap items-center justify-between gap-2 py-2">
            <span><Truck className="mr-1 inline h-4 w-4" /><b>{c.code}</b> {c.libelle}
              <span className="block text-xs text-texte-3">Site : {nomSite.get(c.site_id ?? '') ?? '—'} · porteur : {c.vehicle_id ? engins.get(c.vehicle_id) ?? 'hors liste' : 'non lié'}</span></span>
            {o ? <Puce teinte="vert">Dans l'aire {nomAire.get(o.aire_id) ?? '?'} depuis {quand(o.depuis)}</Puce> : <Puce teinte="gris">Hors aire : distribution refusée</Puce>}
          </li>;
        })}</ul>}
      <Provenance source="stockages_carburant (citernes mobiles) ; positions_citerne (stationnements, heure réelle)" heure={luLe} />
    </Panneau>

    {droits.carburant && (citernes ?? []).length > 0 && <div className="grid gap-5 lg:grid-cols-2">
      <Panneau titre="Stationner une citerne">
        <div className="grid gap-3 text-sm">
          <label>Citerne *<select aria-label="Citerne à stationner" value={stationnement.stockage_id} onChange={(e) => setStationnement((s) => ({ ...s, stockage_id: e.target.value, aire_id: '' }))} className={CHAMP}>
            <option value="">Choisir</option>{(citernes ?? []).map((c) => <option key={c.id} value={c.id}>{c.code} {c.libelle}</option>)}</select></label>
          <label>Aire de distribution *<select aria-label="Aire de distribution" value={stationnement.aire_id} onChange={(e) => setStationnement((s) => ({ ...s, aire_id: e.target.value }))} className={CHAMP}>
            <option value="">Choisir</option>{airesPossibles.map((a) => <option key={a.id} value={a.id}>{a.code} {a.libelle}</option>)}</select></label>
          {stationnement.stockage_id && airesPossibles.length === 0 && <p className="text-xs text-texte-3">Aucune aire autorisée en service sur le site de cette citerne : l'HSE l'autorise ci-dessous.</p>}
          <label>Heure réelle d'arrivée *<input aria-label="Heure d'arrivée" type="datetime-local" value={stationnement.depuis} onChange={(e) => setStationnement((s) => ({ ...s, depuis: e.target.value }))} className={CHAMP} /></label>
          <label>Note<input aria-label="Note de stationnement" value={stationnement.note} onChange={(e) => setStationnement((s) => ({ ...s, note: e.target.value }))} className={CHAMP} /></label>
          {refusS && <p className="text-xs text-texte-3">{refusS}</p>}
          <button disabled={busy || Boolean(refusS)} className="rounded-lg bg-action px-4 py-2 font-bold text-white disabled:opacity-50"
            onClick={() => { void executer(() => supabase.rpc('stationner_citerne', { p_stockage_id: stationnement.stockage_id, p_aire_id: stationnement.aire_id,
              p_depuis: new Date(stationnement.depuis).toISOString(), p_note: stationnement.note.trim() || null }),
            'Citerne stationnée : la distribution est possible dans cette aire.', () => setStationnement({ stockage_id: '', aire_id: '', depuis: heureLocale(), note: '' })); }}>Stationner</button>
        </div>
      </Panneau>
      <Panneau titre="Sortir une citerne de son aire">
        <div className="grid gap-3 text-sm">
          <label>Citerne *<select aria-label="Citerne à sortir" value={sortie.stockage_id} onChange={(e) => setSortie((s) => ({ ...s, stockage_id: e.target.value }))} className={CHAMP}>
            <option value="">Choisir</option>{(citernes ?? []).filter((c) => positionOuverte(positions, c.id)).map((c) => <option key={c.id} value={c.id}>{c.code} {c.libelle}</option>)}</select></label>
          <label>Heure réelle de départ *<input aria-label="Heure de départ" type="datetime-local" value={sortie.jusqu_a} onChange={(e) => setSortie((s) => ({ ...s, jusqu_a: e.target.value }))} className={CHAMP} /></label>
          <label>Note<input aria-label="Note de sortie" value={sortie.note} onChange={(e) => setSortie((s) => ({ ...s, note: e.target.value }))} className={CHAMP} /></label>
          {refusR && <p className="text-xs text-texte-3">{refusR}</p>}
          <button disabled={busy || Boolean(refusR)} className="rounded-lg border border-bordure-forte bg-surface px-4 py-2 font-semibold disabled:opacity-50"
            onClick={() => { void executer(() => supabase.rpc('retirer_citerne_aire', { p_stockage_id: sortie.stockage_id,
              p_jusqu_a: new Date(sortie.jusqu_a).toISOString(), p_note: sortie.note.trim() || null }),
            "Citerne sortie de l'aire : plus de distribution jusqu'au prochain stationnement.", () => setSortie({ stockage_id: '', jusqu_a: heureLocale(), note: '' })); }}>Sortir de l'aire</button>
        </div>
      </Panneau>
    </div>}

    <Panneau titre="Aires de distribution">
      {aires.filter((a) => a.aire_distribution).length === 0
        ? <SansDonnees message="Aucune aire de distribution autorisée" detail="Les aires se dessinent dans Infrastructures du site ; l'HSE autorise ensuite celles où la citerne peut servir." />
        : <ul className="divide-y divide-bordure text-sm">{aires.filter((a) => a.aire_distribution).map((a) => <li key={a.id} className="flex flex-wrap items-center justify-between gap-2 py-2">
          <span><MapPin className="mr-1 inline h-4 w-4" /><b>{a.code}</b> {a.libelle} <span className="text-xs text-texte-3">({nomSite.get(a.site_id) ?? '—'})</span></span>
          <Puce teinte={a.statut === 'en_service' ? 'vert' : 'orange'}>{a.statut === 'en_service' ? 'Autorisée, en service' : `Autorisée, ${a.statut.replace('_', ' ')} : distribution refusée`}</Puce>
        </li>)}</ul>}
      {droits.aires && <div className="mt-4 grid gap-3 border-t border-bordure pt-3 text-sm sm:grid-cols-3">
        <label>Infrastructure *<select aria-label="Infrastructure" value={autorisation.aire_id} onChange={(e) => {
          const a = aires.find((x) => x.id === e.target.value);
          setAutorisation((s) => ({ ...s, aire_id: e.target.value, autorisee: !(a?.aire_distribution ?? false) }));
        }} className={CHAMP}><option value="">Choisir</option>{aires.map((a) => <option key={a.id} value={a.id}>{a.code} {a.libelle}{a.aire_distribution ? ' (autorisée)' : ''}</option>)}</select></label>
        <label>Motif *<input aria-label="Motif de l'autorisation" value={autorisation.motif} onChange={(e) => setAutorisation((s) => ({ ...s, motif: e.target.value }))} className={CHAMP} /></label>
        <div className="flex items-end"><button disabled={busy || !autorisation.aire_id || autorisation.motif.trim().length < 3}
          className="w-full rounded-lg border border-bordure-forte bg-surface px-4 py-2 font-semibold disabled:opacity-50"
          onClick={() => { void executer(() => supabase.rpc('definir_aire_distribution', { p_infrastructure_id: autorisation.aire_id,
            p_autorisee: autorisation.autorisee, p_motif: autorisation.motif.trim() }),
          autorisation.autorisee ? 'Aire autorisée pour la distribution.' : 'Autorisation retirée : la citerne ne peut plus y servir.',
          () => setAutorisation({ aire_id: '', autorisee: true, motif: '' })); }}>
          {autorisation.autorisee ? 'Autoriser pour la distribution' : "Retirer l'autorisation"}</button></div>
      </div>}
      <Provenance source="infrastructures_site (aires autorisées par l'HSE ; versions de la zone)" heure={luLe} />
    </Panneau>

    <Panneau titre="Historique des stationnements">
      {positions.length === 0 ? <SansDonnees message="Aucun stationnement enregistré" /> :
        <ul className="divide-y divide-bordure text-sm">{positions.slice(0, 100).map((p) => <li key={p.id} className="py-1">
          {(citernes ?? []).find((c) => c.id === p.stockage_id)?.code ?? 'citerne'} · {nomAire.get(p.aire_id) ?? 'aire'} · du {quand(p.depuis)} au {p.jusqu_a ? quand(p.jusqu_a) : 'maintenant'}
          {p.note && <span className="block text-xs text-texte-3">{p.note}</span>}
        </li>)}</ul>}
    </Panneau>
  </div>;
};
