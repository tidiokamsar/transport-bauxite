import { useCallback, useEffect, useMemo, useState } from 'react';
import { ArrowUpDown, Download, Pencil, Printer, ScanLine } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { exportToCSV } from '../../lib/exports';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { AvisLimite } from '../ui/AvisLimite';
import { routeDetail } from '../ui/routeur';
import { ApercuFeuilles } from './socle/ApercuFeuilles';
import { ETATS_VISIBLES, ROTATION_PAR, imprimerFichePeseeAgent, reimprimerFiche, routeSaisieFiche, type EtatVisible } from './socle/socle';
import { CHAMP, dateHeure, nombre, type ContextePesee } from './peseeContexte';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';

// Espace B (D-145) : fiches de l'agent KOGON (FCBG). CBG pese au depot ;
// l'agent KOGON RELEVE sur sa feuille chaque pesee CBG (il ne pese pas). Une
// feuille par agent, par site et par poste, imprimee ici (numero, code-barres,
// reimpression = copie), saisie au meme gabarit (#/tickets-cbg/fiche/saisir),
// validee par le chef d'exploitation : chaque ligne devient alors un releve
// de la source 2, rapproche du releve officiel CBG (espace C). Une correction
// d'un releve valide est une operation tracee (ancienne et nouvelle valeur,
// motif, piece), jamais une reecriture.

interface FichePesee {
  fiche_id: string; numero: string; etat: string; etat_visible: EtatVisible; date_fiche: string; site_id: string; shift_id: string | null;
  agent: string | null; nb_impressions: number; nb_ecarts: number | null; saisie_le: string | null; valide_le: string | null;
  brouillon_le: string | null; nb_pesees: number; total_net: number | null; nb_releves: number;
}
interface LignePesee {
  ligne_id: string; fiche_id: string; rang: number; pese_le: string; immatriculation: string | null; chauffeur: string | null;
  ticket: string | null; brut: number | null; tare: number | null; net: number | null; observation: string | null; anomalie: string | null;
  releve_kogon_id: string | null; releve_en_vigueur_id: string | null; releve_corrige: boolean; trip_id: string | null; rotation_par: string | null;
}
type Tri = 'date_fiche' | 'numero' | 'agent';

export const PeseeFichesKogon = ({ ctx }: { ctx: ContextePesee }) => {
  const [fiches, setFiches] = useState<FichePesee[] | null>(null);
  const [shifts, setShifts] = useState<{ id: string; libelle: string }[]>([]);
  const [filtre, setFiltre] = useState({ texte: '', site: '', etat: '', du: '', au: '' });
  const [tri, setTri] = useState<{ cle: Tri; desc: boolean }>({ cle: 'date_fiche', desc: true });
  const [impression, setImpression] = useState({ date: new Date().toISOString().slice(0, 10), site: '', shift: '', agent: '' });
  const [ouverte, setOuverte] = useState<string | null>(null);
  const [lignes, setLignes] = useState<LignePesee[] | null>(null);
  const [correction, setCorrection] = useState<{ releve: string; ticket: string; brut: string; tare: string; net: string; motif: string } | null>(null);
  const [apercu, setApercu] = useState<string[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);

  const charger = useCallback(async () => {
    const [f, s] = await Promise.all([
      supabase.from('v_fiches_pesee_agent').select('*').order('date_fiche', { ascending: false }).limit(1000),
      supabase.from('work_shifts').select('id, display_name').order('display_name'),
    ]);
    setErreur(f.error?.message ?? s.error?.message ?? '');
    setFiches((f.data ?? []) as FichePesee[]);
    setShifts((s.data ?? []).map((x) => ({ id: x.id as string, libelle: x.display_name as string })));
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const chargerLignes = useCallback(async (id: string | null) => {
    if (!id) { setLignes(null); return; }
    const { data, error } = await supabase.from('v_pesees_agent').select('*').eq('fiche_id', id).order('rang');
    if (error) setErreur(error.message);
    setLignes((data ?? []) as LignePesee[]);
  }, []);
  useEffect(() => { chargerLignes(ouverte); }, [ouverte, chargerLignes]);

  const nomSite = useMemo(() => new Map(ctx.sites.map((s) => [s.id, s.libelle])), [ctx.sites]);
  const nomShift = useMemo(() => new Map(shifts.map((s) => [s.id, s.libelle])), [shifts]);
  const refVoyage = useMemo(() => new Map(ctx.voyages.map((v) => [v.id, v.reference])), [ctx.voyages]);

  const visibles = useMemo(() => {
    const q = filtre.texte.trim().toLowerCase();
    return (fiches ?? []).filter((f) => (!q || [f.numero, f.agent ?? ''].some((x) => x.toLowerCase().includes(q)))
      && (!filtre.site || f.site_id === filtre.site) && (!filtre.etat || f.etat_visible === filtre.etat)
      && (!filtre.du || f.date_fiche >= filtre.du) && (!filtre.au || f.date_fiche <= filtre.au))
      .sort((a, b) => {
        const x = String(a[tri.cle] ?? ''); const y = String(b[tri.cle] ?? '');
        return (x < y ? -1 : x > y ? 1 : 0) * (tri.desc ? -1 : 1);
      });
  }, [fiches, filtre, tri]);

  const trier = (cle: Tri) => setTri((t) => ({ cle, desc: t.cle === cle ? !t.desc : false }));

  const imprimer = async () => {
    setBusy(true); setErreur(''); setMessage('');
    const r = await imprimerFichePeseeAgent({ date: impression.date, siteId: impression.site, shiftId: impression.shift || undefined, agent: impression.agent });
    setBusy(false);
    if (r.erreur) { setErreur(r.erreur); return; }
    setMessage(`Feuille ${r.numero} prête (impression tracée ; une réimpression est une copie, même numéro).`);
    setApercu([r.ficheId as string]);
    await charger();
  };
  const reimprimer = async (f: FichePesee) => {
    setBusy(true); setErreur('');
    const e = await reimprimerFiche(f.fiche_id);
    setBusy(false);
    if (e) { setErreur(e); return; }
    setApercu([f.fiche_id]);
    await charger();
  };
  const corriger = async () => {
    if (!correction) return;
    const d: Record<string, string> = {};
    (['ticket', 'brut', 'tare', 'net'] as const).forEach((k) => { if (correction[k].trim()) d[k] = correction[k].trim().replace(',', '.'); });
    setBusy(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('corriger_releve_agent_pesee', { p_releve_id: correction.releve, p_donnees: d, p_motif: correction.motif });
    setBusy(false);
    if (error) { setErreur(error.message); return; }
    setMessage("Relevé de l'agent corrigé : l'ancien est conservé, la correction est journalisée (ancienne et nouvelle valeur, auteur, motif). Relancer le rapprochement du relevé CBG concerné.");
    setCorrection(null);
    await chargerLignes(ouverte);
  };

  const exporter = () => exportToCSV(visibles.map((f) => ({
    Numero: f.numero, Date: f.date_fiche, Site: nomSite.get(f.site_id) ?? '', Poste: f.shift_id ? nomShift.get(f.shift_id) ?? '' : '',
    Agent: f.agent ?? '', Etat: ETATS_VISIBLES[f.etat_visible]?.libelle ?? f.etat, Pesees: f.nb_pesees, Net_releve_t: f.total_net ?? '',
    Releves_source_2: f.nb_releves, Ecarts: f.nb_ecarts ?? '', Impressions: f.nb_impressions, Validee_le: f.valide_le ?? '',
  })), 'fiches-pesee-agent-kogon');

  return <div className="space-y-5">
    {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
    <AvisLimite nombre={fiches?.length} limite={1000} quoi="fiches de pesée" />
    {message && <p role="status" className="rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}

    {ctx.peutEcrire && <Panneau titre="Imprimer une feuille de relevé de pesée (FCBG)">
      <p className="mb-2 text-xs text-texte-3">Une feuille par agent KOGON, par site (dépôt) et par poste. L'agent relève chaque pesée CBG : il ne pèse pas.</p>
      <div role="form" aria-label="Impression d'une feuille de pesée" className="grid gap-3 sm:grid-cols-2 xl:grid-cols-5">
        <label className="text-sm">Date<input type="date" value={impression.date} onChange={(e) => setImpression({ ...impression, date: e.target.value })} className={CHAMP} /></label>
        <label className="text-sm">Site (dépôt) *<select value={impression.site} onChange={(e) => setImpression({ ...impression, site: e.target.value })} className={CHAMP}><option value="">Choisir</option>
          {ctx.sites.map((s) => <option key={s.id} value={s.id}>{s.libelle}</option>)}</select></label>
        <label className="text-sm">Poste (shift)<select value={impression.shift} onChange={(e) => setImpression({ ...impression, shift: e.target.value })} className={CHAMP}><option value="">Sans poste</option>
          {shifts.map((s) => <option key={s.id} value={s.id}>{s.libelle}</option>)}</select></label>
        <label className="text-sm">Agent KOGON *<input value={impression.agent} onChange={(e) => setImpression({ ...impression, agent: e.target.value })} className={CHAMP} /></label>
        <div className="flex items-end gap-2">
          <button disabled={busy || !impression.site || !impression.agent.trim()} onClick={imprimer} className="flex items-center gap-2 rounded-lg bg-action px-3 py-2 text-sm font-bold text-action-texte disabled:opacity-50"><Printer className="h-4 w-4" /> Imprimer</button>
          <a href={routeSaisieFiche('tickets-cbg')} className="flex items-center gap-2 rounded-lg border border-bordure-forte bg-surface px-3 py-2 text-sm"><ScanLine className="h-4 w-4" /> Saisir une fiche</a>
        </div>
      </div>
    </Panneau>}

    <Panneau titre="Fiches de l'agent KOGON" action={<button onClick={exporter} disabled={visibles.length === 0} className="flex items-center gap-2 rounded-lg border border-bordure-forte bg-surface px-3 py-2 text-sm disabled:opacity-50"><Download className="h-4 w-4" /> Exporter CSV</button>}>
      <div className="mb-3 grid gap-3 sm:grid-cols-2 xl:grid-cols-5">
        <label className="text-sm">Recherche<input value={filtre.texte} onChange={(e) => setFiltre({ ...filtre, texte: e.target.value })} placeholder="Numéro ou agent" className={CHAMP} /></label>
        <label className="text-sm">Site<select value={filtre.site} onChange={(e) => setFiltre({ ...filtre, site: e.target.value })} className={CHAMP}><option value="">Tous</option>
          {ctx.sites.map((s) => <option key={s.id} value={s.id}>{s.libelle}</option>)}</select></label>
        <label className="text-sm">État<select value={filtre.etat} onChange={(e) => setFiltre({ ...filtre, etat: e.target.value })} className={CHAMP}><option value="">Tous</option>
          {Object.entries(ETATS_VISIBLES).map(([k, v]) => <option key={k} value={k}>{v.libelle}</option>)}</select></label>
        <label className="text-sm">Du<input type="date" value={filtre.du} onChange={(e) => setFiltre({ ...filtre, du: e.target.value })} className={CHAMP} /></label>
        <label className="text-sm">Au<input type="date" value={filtre.au} onChange={(e) => setFiltre({ ...filtre, au: e.target.value })} className={CHAMP} /></label>
      </div>
      {fiches === null ? <p className="text-sm text-texte-3">Chargement des fiches…</p>
        : fiches.length === 0 ? <SansDonnees message="Aucune fiche de pesée de l'agent" detail="Imprimez une feuille pour un agent, un site et un poste." />
        : visibles.length === 0 ? <SansDonnees message="Aucune fiche pour ces filtres" />
        : <div className="overflow-x-auto"><table aria-label="Fiches de l'agent KOGON" className={TABLEAU}><thead><tr className="border-b text-left text-texte-3">
          {([['numero', 'Numéro'], ['date_fiche', 'Date'], ['agent', 'Agent']] as [Tri, string][]).map(([k, l]) => (
            <th key={k} className={ENTETE_COLONNE}><button onClick={() => trier(k)} className="flex items-center gap-1 font-medium">{l} <ArrowUpDown className="h-3 w-3" /></button></th>))}
          <th className={ENTETE_COLONNE}>Site · poste</th><th className={ENTETE_COLONNE}>État</th><th className={`${ENTETE_COLONNE} text-right`}>Pesées</th>
          <th className={`${ENTETE_COLONNE} text-right`}>Net relevé</th><th className={`${ENTETE_COLONNE} text-right`}>Relevés (source 2)</th><th className={ENTETE_COLONNE}>Actions</th></tr></thead>
          <tbody>{visibles.map((f) => <tr key={f.fiche_id} className={`${LIGNE_TABLEAU} align-top`}>
            <td className={`${CELLULE} font-mono`}>{f.numero}</td><td className={CELLULE}>{f.date_fiche}</td><td className={CELLULE}>{f.agent ?? '-'}</td>
            <td className={CELLULE}>{nomSite.get(f.site_id) ?? '-'}{f.shift_id ? ` · ${nomShift.get(f.shift_id) ?? ''}` : ''}</td>
            <td className={CELLULE}><Puce teinte={ETATS_VISIBLES[f.etat_visible]?.teinte ?? 'gris'}>{ETATS_VISIBLES[f.etat_visible]?.libelle ?? f.etat}</Puce>
              {f.brouillon_le && f.etat === 'saisie_en_cours' && <span className="ml-1 text-texte-3">brouillon</span>}</td>
            <td className={`${CELLULE} text-right`}>{f.nb_pesees}</td><td className={`${CELLULE} text-right`}>{nombre(f.total_net)}</td>
            <td className={`${CELLULE} text-right`}>{f.nb_releves}</td>
            <td className={CELLULE}><span className="flex flex-wrap gap-1">
              <button onClick={() => setOuverte(ouverte === f.fiche_id ? null : f.fiche_id)} className="rounded border border-bordure-forte px-2 py-1">{ouverte === f.fiche_id ? 'Fermer' : 'Détail'}</button>
              <button disabled={busy} onClick={() => reimprimer(f)} className="rounded border border-bordure-forte px-2 py-1">Réimprimer (copie)</button>
              <a href={routeSaisieFiche('tickets-cbg', f.numero)} className="rounded border border-bordure-forte px-2 py-1">{f.etat_visible === 'saisie' ? 'Contrôler / valider' : 'Saisir'}</a>
            </span></td></tr>)}</tbody></table></div>}
    </Panneau>

    {ouverte && <Panneau titre={`Pesées relevées : fiche ${(fiches ?? []).find((f) => f.fiche_id === ouverte)?.numero ?? ''}`}>
      {lignes === null ? <p className="text-sm text-texte-3">Chargement des pesées…</p> : lignes.length === 0 ? <SansDonnees message="Aucune pesée saisie" detail="Saisir la feuille depuis son numéro." />
        : <div className="overflow-x-auto"><table aria-label="Pesées relevées par l'agent" className={TABLEAU}><thead><tr className="border-b text-left text-texte-3">
          <th className={ENTETE_COLONNE}>N°</th><th className={ENTETE_COLONNE}>Heure</th><th className={ENTETE_COLONNE}>Camion</th><th className={ENTETE_COLONNE}>Ticket CBG</th>
          <th className={`${ENTETE_COLONNE} text-right`}>Brut</th><th className={`${ENTETE_COLONNE} text-right`}>Tare</th><th className={`${ENTETE_COLONNE} text-right`}>Net</th>
          <th className={ENTETE_COLONNE}>Rotation</th><th className={ENTETE_COLONNE}>Relevé (source 2)</th><th className={ENTETE_COLONNE}>Observation</th></tr></thead>
          <tbody>{lignes.map((l) => <tr key={l.ligne_id} className={`${LIGNE_TABLEAU} align-top`}>
            <td className={CELLULE}>{l.rang}</td><td className={CELLULE}>{dateHeure(l.pese_le)}</td><td className={CELLULE}>{l.immatriculation ?? '-'}</td>
            <td className={`${CELLULE} font-mono`}>{l.ticket ?? '-'}</td><td className={`${CELLULE} text-right`}>{nombre(l.brut)}</td>
            <td className={`${CELLULE} text-right`}>{nombre(l.tare)}</td><td className={`${CELLULE} text-right`}>{nombre(l.net)}</td>
            <td className={CELLULE}>{l.trip_id ? <a className="text-attention-texte underline" href={routeDetail('trips', l.trip_id)}>{refVoyage.get(l.trip_id) ?? 'voyage'}</a> : '-'}
              {l.rotation_par && <span className="block text-texte-3">par {ROTATION_PAR[l.rotation_par] ?? l.rotation_par}</span>}</td>
            <td className={CELLULE}>{l.releve_kogon_id ? <>{l.releve_corrige ? 'corrigé' : 'enregistré'}
              {ctx.peutEcrire && l.releve_en_vigueur_id && <button onClick={() => setCorrection({ releve: l.releve_en_vigueur_id as string, ticket: l.ticket ?? '', brut: '', tare: '', net: '', motif: '' })}
                className="ml-1 inline-flex items-center gap-1 rounded border border-bordure-forte px-1"><Pencil className="h-3 w-3" /> Corriger</button>}</> : 'avant validation'}</td>
            <td className={`${CELLULE} text-texte-2`}>{[l.observation, l.anomalie && `Anomalie : ${l.anomalie}`].filter(Boolean).join(' · ')}</td></tr>)}</tbody></table></div>}
      {correction && <div role="form" aria-label="Correction d'un relevé de l'agent" className="mt-3 grid gap-3 rounded-lg bg-surface-2 p-3 sm:grid-cols-2 xl:grid-cols-6">
        <label className="text-sm">Ticket<input value={correction.ticket} onChange={(e) => setCorrection({ ...correction, ticket: e.target.value })} className={CHAMP} /></label>
        <label className="text-sm">Brut (t)<input inputMode="decimal" value={correction.brut} onChange={(e) => setCorrection({ ...correction, brut: e.target.value })} className={CHAMP} /></label>
        <label className="text-sm">Tare (t)<input inputMode="decimal" value={correction.tare} onChange={(e) => setCorrection({ ...correction, tare: e.target.value })} className={CHAMP} /></label>
        <label className="text-sm">Net (t)<input inputMode="decimal" value={correction.net} onChange={(e) => setCorrection({ ...correction, net: e.target.value })} className={CHAMP} /></label>
        <label className="text-sm">Motif *<input value={correction.motif} onChange={(e) => setCorrection({ ...correction, motif: e.target.value })} className={CHAMP} /></label>
        <div className="flex items-end gap-2">
          <button disabled={busy || correction.motif.trim().length < 3} onClick={corriger} className="rounded-lg bg-action px-3 py-2 text-sm font-bold text-action-texte disabled:opacity-50">Corriger</button>
          <button onClick={() => setCorrection(null)} className="rounded-lg border border-bordure-forte bg-surface px-3 py-2 text-sm">Annuler</button>
        </div>
        <p className="text-xs text-texte-3 sm:col-span-2 xl:col-span-6">Valeurs vides : reprises du relevé. Le relevé officiel CBG n'est jamais modifié ; une rotation d'une réconciliation clôturée se corrige par avoir.</p>
      </div>}
    </Panneau>}

    {apercu && <ApercuFeuilles ids={apercu} onFermer={() => setApercu(null)} />}
  </div>;
};
