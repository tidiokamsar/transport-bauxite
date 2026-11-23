import { useCallback, useEffect, useMemo, useState, type ReactNode } from 'react';
import { supabase } from '../../lib/supabase';
import { lireTout } from '../ui/listeServeur';
import { paginable } from '../ui/requeteListe';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { formatNombre } from '../Dashboard/indicateurs';
import { CAUSES, type Cause } from '../Maintenance/immobilisations';
import { useAuth } from '../../contexts/AuthContext';
import {
  POSTES_COUT, bornesJours, parCategorie, syntheseDisponibilite, texteCout, type LigneCout, type LigneDisponibilite,
} from '../../lib/disponibilite';
import { BadgeVerite, Verite } from '../ui/Verite';

// Analyses de flotte sur donnees reelles (D-030). Remplacent les maquettes
// Bolt (maintenance predictive, comportement, sante de flotte, cout de
// possession) qui lisaient des tables sans producteur ou des colonnes
// inexistantes. Une valeur non calculable reste « — ».

const n = (v: number | null | undefined, d = 0) => (v === null || v === undefined ? '—' : formatNombre(Number(v), d));
const moisCourant = () => new Date().toISOString().slice(0, 7);
const bornesMois = (mois: string) => {
  const [a, m] = mois.split('-').map(Number);
  return { du: `${mois}-01`, au: `${mois}-${String(new Date(a, m, 0).getDate()).padStart(2, '0')}` };
};
const PERIODES = [{ jours: 30, libelle: '30 jours' }, { jours: 90, libelle: '90 jours' }, { jours: 365, libelle: '12 mois' }];

const Entete = ({ titre, sousTitre, children }: { titre: string; sousTitre: string; children?: ReactNode }) => (
  <div className="flex flex-wrap items-end justify-between gap-4">
    <div><h2 className="text-2xl font-black text-stone-900">{titre}</h2><p className="text-stone-500">{sousTitre}</p></div>
    {children}
  </div>
);
const Tuiles = ({ valeurs }: { valeurs: [string, string][] }) => (
  <section className="grid grid-cols-2 gap-3 lg:grid-cols-4" aria-label="Synthèse">
    {valeurs.map(([l, v]) => <div key={l} className="rounded-2xl border border-stone-200 bg-white p-4 shadow-carte"><p className="text-sm text-stone-500">{l}</p><p className="text-2xl font-black text-stone-900">{v}</p></div>)}
  </section>
);
const Chargement = () => <div className="flex h-24 items-center justify-center"><div className="h-8 w-8 animate-spin rounded-full border-4 border-orange-200 border-t-orange-600" /></div>;

const useEngins = () => {
  const [engins, setEngins] = useState<Map<string, { registration: string; vehicle_type: string; status: string; year: number | null; current_km: number | null }>>(new Map());
  useEffect(() => {
    supabase.from('vehicles').select('id, registration, vehicle_type, status, year, current_km').then(({ data }) =>
      setEngins(new Map(((data ?? []) as { id: string; registration: string; vehicle_type: string; status: string; year: number | null; current_km: number | null }[]).map((e) => [e.id, e]))));
  }, []);
  return engins;
};

const CLASSES: Record<'technique' | 'non_technique', string> = { technique: 'Technique', non_technique: 'Non technique' };
const pct = (v: number | null | undefined) => (v === null || v === undefined ? '—' : `${n(v, 1)} %`);
const heures = (v: number | null | undefined, d = 1) => (v === null || v === undefined ? '—' : `${n(v, d)} h`);
const FIABILITE: Record<LigneDisponibilite['fiabilite'], { libelle: string; teinte: 'vert' | 'orange' | 'gris' }> = {
  mesure: { libelle: 'Mesurée', teinte: 'vert' },
  partielle: { libelle: 'Partielle', teinte: 'orange' },
  sans_donnees: { libelle: 'Sans données', teinte: 'gris' },
};

interface ClasseCause { cause: Cause; classe: 'technique' | 'non_technique'; version: number; motif: string; defini_le: string }

/** Classement technique / non technique des causes d'arret (T5-01) : lecture pour tous, ecriture administrateur. */
const ClassementCauses = ({ onChange }: { onChange: () => void }) => {
  const { profile } = useAuth();
  const admin = profile?.role === 'admin';
  const [classes, setClasses] = useState<ClasseCause[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [saisie, setSaisie] = useState<{ cause: Cause; classe: 'technique' | 'non_technique'; motif: string } | null>(null);
  const charger = useCallback(async () => {
    const { data, error } = await supabase.from('v_classes_causes_arret').select('cause, classe, version, motif, defini_le');
    if (error) setErreur(error.message);
    setClasses((data ?? []) as ClasseCause[]);
  }, []);
  useEffect(() => { charger(); }, [charger]);
  const enregistrer = async () => {
    if (!saisie) return;
    setErreur('');
    const { error } = await supabase.rpc('definir_classe_cause_arret', { p_cause: saisie.cause, p_classe: saisie.classe, p_motif: saisie.motif });
    if (error) { setErreur(error.message); return; }
    setSaisie(null);
    await charger();
    onChange();
  };
  const parCause = new Map((classes ?? []).map((c) => [c.cause, c]));
  return (
    <Panneau titre="Classement des causes d'arrêt">
      <p className="mb-3 text-sm text-stone-500">La disponibilité mécanique ne compte que les arrêts de cause technique. Une cause non classée est exclue de la DM et comptée ; aucun classement n'est fixé par défaut.</p>
      {erreur && <p role="alert" className="mb-2 rounded-lg bg-red-50 p-2 text-sm text-red-700">{erreur}</p>}
      {classes === null ? <Chargement /> : (
        <table className="w-full text-sm"><tbody>{(Object.keys(CAUSES) as Cause[]).map((cause) => {
          const c = parCause.get(cause);
          return (
            <tr key={cause} className="border-b border-stone-100 last:border-0">
              <td className="py-2 pr-3 font-semibold">{CAUSES[cause]}</td>
              <td className="py-2 pr-3">{c ? <Puce teinte={c.classe === 'technique' ? 'violet' : 'bleu'}>{CLASSES[c.classe]}</Puce> : <Puce teinte="orange">Non classée</Puce>}</td>
              <td className="py-2 pr-3 text-xs text-stone-500">{c ? `v${c.version} · ${c.motif} · ${new Date(c.defini_le).toLocaleDateString('fr-FR')}` : ''}</td>
              <td className="py-2 text-right">{admin && (
                <button onClick={() => setSaisie({ cause, classe: c?.classe === 'technique' ? 'non_technique' : 'technique', motif: '' })}
                  className="rounded-lg border border-stone-300 px-2 py-1 text-xs">Classer</button>)}</td>
            </tr>
          );
        })}</tbody></table>
      )}
      {saisie && (
        <div role="form" aria-label="Classer une cause" className="mt-3 grid gap-2 rounded-xl border border-stone-200 p-3 sm:grid-cols-4">
          <p className="text-sm font-semibold sm:col-span-4">{CAUSES[saisie.cause]}</p>
          <label className="text-sm">Classe<select value={saisie.classe} onChange={(e) => setSaisie({ ...saisie, classe: e.target.value as 'technique' | 'non_technique' })}
            className="mt-1 w-full rounded border border-stone-300 px-2 py-1.5">{Object.entries(CLASSES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></label>
          <label className="text-sm sm:col-span-2">Motif (avis de la maintenance, de Neemba)<input value={saisie.motif} onChange={(e) => setSaisie({ ...saisie, motif: e.target.value })}
            className="mt-1 w-full rounded border border-stone-300 px-2 py-1.5" /></label>
          <div className="flex items-end gap-2">
            <button disabled={!saisie.motif.trim()} onClick={enregistrer} className="rounded-lg bg-orange-700 px-3 py-1.5 text-sm font-bold text-white disabled:opacity-50">Enregistrer</button>
            <button onClick={() => setSaisie(null)} className="rounded-lg border border-stone-300 px-3 py-1.5 text-sm">Annuler</button>
          </div>
        </div>
      )}
      <Provenance source="classes_causes_arret (version en vigueur par cause)" />
    </Panneau>
  );
};

/** Disponibilite et fiabilite des engins (T5-02) : DM, DO, utilisation, MTBF et MTTR sur bases correctes. */
export const FiabiliteEnginsView = () => {
  const [jours, setJours] = useState(30);
  const [lignes, setLignes] = useState<LigneDisponibilite[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const charger = useCallback(async () => {
    const { debut, fin } = bornesJours(jours);
    setErreur('');
    const { data, error } = await supabase.rpc('disponibilite_engins', { p_debut: debut, p_fin: fin, p_site: null });
    if (error) setErreur(error.message);
    setLignes(((data ?? []) as LigneDisponibilite[]).sort((a, b) => (a.dm_pct ?? 101) - (b.dm_pct ?? 101)));
    setHeure(new Date());
  }, [jours]);
  useEffect(() => { charger(); }, [charger]);
  const s = useMemo(() => syntheseDisponibilite(lignes ?? []), [lignes]);
  const categories = useMemo(() => parCategorie(lignes ?? []), [lignes]);
  const periode = lignes?.[0]?.periode ?? '';
  return (
    <div className="space-y-6">
      <Entete titre="Disponibilité et fiabilité des engins" sousTitre="Sur les heures des postes du site de chaque engin, jamais sur les heures calendaires ; MTBF sur heures de marche pointées">
        <div className="flex gap-1 text-sm">{PERIODES.map((p) => <button key={p.jours} onClick={() => setJours(p.jours)} className={`rounded-lg px-3 py-1.5 ${jours === p.jours ? 'bg-orange-100 font-semibold text-orange-800' : 'border border-stone-200 bg-white'}`}>{p.libelle}</button>)}</div>
      </Entete>
      {erreur && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700">{erreur}</p>}
      <Tuiles valeurs={[
        ['Disponibilité mécanique (DM)', pct(s.dm)],
        ['Disponibilité opérationnelle (DO)', pct(s.do)],
        ['MTBF (heures de marche / panne)', heures(s.mtbf)],
        ['MTTR (pannes closes)', heures(s.mttr)],
      ]} />
      {s.arretsNonClasses > 0 && <p role="status" className="rounded-lg bg-amber-50 p-3 text-sm text-amber-900">{s.arretsNonClasses} arrêt(s) de cause non classée exclu(s) de la DM : classer les causes ci-dessous.</p>}
      {lignes !== null && s.engins > s.enginsAvecPostes && <p className="rounded-lg bg-stone-50 p-3 text-sm text-stone-600">{s.engins - s.enginsAvecPostes} engin(s) sans poste sur leur site dans la période ou sans arrêts lisibles avec vos droits : DM et DO non calculables pour eux (jamais 100 %).</p>}
      <Panneau titre="Par catégorie">
        {lignes === null ? <Chargement /> : categories.length === 0 ? <SansDonnees message="Aucun engin" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr className="border-b border-stone-200 text-left text-stone-500">
              <th className="py-2 pr-3 font-medium">Catégorie</th><th className="py-2 pr-3 text-right font-medium">Engins</th><th className="py-2 pr-3 text-right font-medium">Heures requises</th>
              <th className="py-2 pr-3 text-right font-medium">DM</th><th className="py-2 pr-3 text-right font-medium">DO</th><th className="py-2 pr-3 text-right font-medium">Imputable au loueur</th>
              <th className="py-2 pr-3 text-right font-medium">MTBF</th><th className="py-2 text-right font-medium">Arrêts non classés</th>
            </tr></thead>
            <tbody>{categories.map((c) => (
              <tr key={c.categorie} className="border-b border-stone-100 last:border-0">
                <td className="py-2 pr-3 font-semibold">{c.categorie}</td><td className="py-2 pr-3 text-right">{c.engins}</td>
                <td className="py-2 pr-3 text-right">{heures(c.heuresRequises)}</td><td className="py-2 pr-3 text-right">{pct(c.dm)}</td>
                <td className="py-2 pr-3 text-right">{pct(c.do)}</td><td className="py-2 pr-3 text-right">{pct(c.loueur)}</td><td className="py-2 pr-3 text-right">{heures(c.mtbf)}</td>
                <td className="py-2 text-right">{c.arretsNonClasses ? <Puce teinte="orange">{c.arretsNonClasses} exclu(s) de la DM</Puce> : '0'}</td>
              </tr>
            ))}</tbody>
          </table></div>
        )}
      </Panneau>
      <Panneau titre="Par engin (les moins disponibles d'abord)">
        {lignes === null ? <Chargement /> : lignes.length === 0 ? <SansDonnees message="Aucun engin" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr className="border-b border-stone-200 text-left text-stone-500">
              <th className="py-2 pr-3 font-medium">Engin</th><th className="py-2 pr-3 text-right font-medium">Heures requises</th><th className="py-2 pr-3 text-right font-medium">DM</th>
              <th className="py-2 pr-3 text-right font-medium">DO</th><th className="py-2 pr-3 text-right font-medium">Utilisation</th><th className="py-2 pr-3 text-right font-medium">Pannes</th>
              <th className="py-2 pr-3 text-right font-medium">MTBF</th><th className="py-2 pr-3 text-right font-medium">MTTR</th><th className="py-2 font-medium">Fiabilité</th>
            </tr></thead>
            <tbody>{lignes.map((x) => (
              <tr key={x.vehicle_id} className="border-b border-stone-100 align-top last:border-0">
                <td className="py-2 pr-3 font-semibold">{x.registration}{x.raison && <span className="block max-w-xs text-xs font-normal text-stone-500">{x.raison}</span>}</td>
                <td className="py-2 pr-3 text-right">{heures(x.heures_requises)}</td><td className="py-2 pr-3 text-right">{pct(x.dm_pct)}</td>
                <td className="py-2 pr-3 text-right">{pct(x.do_pct)}</td><td className="py-2 pr-3 text-right">{pct(x.utilisation_pct)}</td>
                <td className="py-2 pr-3 text-right">{x.pannes}</td><td className="py-2 pr-3 text-right">{heures(x.mtbf_heures, 0)}</td>
                <td className="py-2 pr-3 text-right">{heures(x.mttr_heures)}</td>
                <td className="py-2"><Puce teinte={FIABILITE[x.fiabilite].teinte}>{FIABILITE[x.fiabilite].libelle}</Puce></td>
              </tr>
            ))}</tbody>
          </table></div>
        )}
        <Provenance source={`${periode ? `période du ${periode} ; ` : ''}heures requises = postes du site (horaires des shifts) ; arrêts = immobilisations intersectées avec ces heures ; DM = arrêts techniques ; DO = toutes causes ; MTBF = heures de marche des fiches validées / pannes (cause panne) ; MTTR = durée moyenne des pannes closes`} heure={heure} />
      </Panneau>
      <ClassementCauses onChange={charger} />
    </div>
  );
};

interface Perf { driver_id: string; voyages: number; tonnes: number | null; cycle_moyen_min: number | null; chargement_moyen_min: number | null; ecart_moyen_pct: number | null; litiges: number; interruptions: number }

/** Performance des chauffeurs (ancien « comportement »). */
export const PerformanceChauffeursView = () => {
  const [mois, setMois] = useState(moisCourant);
  const [lignes, setLignes] = useState<Perf[] | null>(null);
  const [noms, setNoms] = useState<Map<string, string>>(new Map());
  const [heure, setHeure] = useState<Date | null>(null);
  const charger = useCallback(async () => {
    const { du, au } = bornesMois(mois);
    const [p, d] = await Promise.all([supabase.rpc('performance_chauffeurs', { p_du: du, p_au: au }), supabase.from('drivers').select('id, name')]);
    setLignes(((p.data ?? []) as Perf[]).sort((a, b) => Number(b.tonnes ?? 0) - Number(a.tonnes ?? 0)));
    setNoms(new Map(((d.data ?? []) as { id: string; name: string }[]).map((x) => [x.id, x.name])));
    setHeure(new Date());
  }, [mois]);
  useEffect(() => { charger(); }, [charger]);
  return (
    <div className="space-y-6">
      <Entete titre="Performance des chauffeurs" sousTitre="Voyages, tonnes, temps de cycle et qualité des pesées, depuis le journal des voyages">
        <input type="month" value={mois} onChange={(e) => setMois(e.target.value)} aria-label="Mois" className="rounded-xl border border-stone-200 bg-white px-3 py-2 text-sm font-medium shadow-sm" />
      </Entete>
      <Panneau titre="Par chauffeur">
        {lignes === null ? <Chargement /> : lignes.length === 0 ? <SansDonnees message="Aucun voyage ce mois-ci" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr className="border-b border-stone-200 text-left text-stone-500">
              <th className="py-2 pr-3 font-medium">Chauffeur</th><th className="py-2 pr-3 text-right font-medium">Voyages livrés</th><th className="py-2 pr-3 text-right font-medium">Tonnes</th>
              <th className="py-2 pr-3 text-right font-medium">Cycle moyen</th><th className="py-2 pr-3 text-right font-medium">Chargement moyen</th>
              <th className="py-2 pr-3 text-right font-medium">Écart chargé / reçu</th><th className="py-2 pr-3 text-right font-medium">Litiges</th><th className="py-2 text-right font-medium">Interruptions</th>
            </tr></thead>
            <tbody>{lignes.map((x) => (
              <tr key={x.driver_id} className="border-b border-stone-100 last:border-0">
                <td className="py-2 pr-3 font-semibold">{noms.get(x.driver_id) ?? '—'}</td><td className="py-2 pr-3 text-right">{x.voyages}</td>
                <td className="py-2 pr-3 text-right">{n(x.tonnes, 1)}</td>
                <td className="py-2 pr-3 text-right">{x.cycle_moyen_min === null ? '—' : `${n(x.cycle_moyen_min)} min`}</td>
                <td className="py-2 pr-3 text-right">{x.chargement_moyen_min === null ? '—' : `${n(x.chargement_moyen_min)} min`}</td>
                <td className="py-2 pr-3 text-right">{x.ecart_moyen_pct === null ? '—' : `${n(x.ecart_moyen_pct, 2)} %`}</td>
                <td className="py-2 pr-3 text-right">{x.litiges ? <Puce teinte="rouge">{x.litiges}</Puce> : '0'}</td><td className="py-2 text-right">{x.interruptions}</td>
              </tr>
            ))}</tbody>
          </table></div>
        )}
        <Provenance source="voyages du mois et leur journal (arrivée au chargement → fin de déchargement ; début → fin de chargement)" heure={heure} />
      </Panneau>
    </div>
  );
};

/** Sante de la flotte : etat, arret en cours, disponibilite et activite sur 30 jours. */
export const SanteFlotteView = () => {
  const engins = useEngins();
  const [fiab, setFiab] = useState<Map<string, LigneDisponibilite>>(new Map());
  const [arrets, setArrets] = useState<Map<string, { cause: Cause; debut: string }>>(new Map());
  const [voyages, setVoyages] = useState<Map<string, number>>(new Map());
  const [heure, setHeure] = useState<Date | null>(null);
  useEffect(() => {
    const au = new Date();
    const du = new Date(au.getTime() - 30 * 86_400_000);
    const { debut, fin } = bornesJours(30, au);
    Promise.all([
      supabase.rpc('disponibilite_engins', { p_debut: debut, p_fin: fin, p_site: null }),
      supabase.from('immobilisations').select('vehicle_id, cause, debut').eq('statut', 'ouverte'),
      // Comptage sur tous les voyages des 30 jours, lus par lots (T2-17) : jamais sur une liste amputee a 1 000 lignes.
      lireTout(() => paginable<{ vehicle_id: string | null }>(supabase.from('trips').select('vehicle_id')
        .gte('planned_date', du.toISOString().slice(0, 10)).in('etat', ['DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED']))),
    ]).then(([f, i, t]) => {
      setFiab(new Map(((f.data ?? []) as LigneDisponibilite[]).map((x) => [x.vehicle_id, x])));
      setArrets(new Map(((i.data ?? []) as { vehicle_id: string; cause: Cause; debut: string }[]).map((x) => [x.vehicle_id, x])));
      const c = new Map<string, number>();
      for (const v of t.erreur ? [] : t.lignes) if (v.vehicle_id) c.set(v.vehicle_id, (c.get(v.vehicle_id) ?? 0) + 1);
      setVoyages(c);
      setHeure(new Date());
    });
  }, []);
  const liste = [...engins.entries()].filter(([, e]) => e.status !== 'sold').sort((a, b) => a[1].registration.localeCompare(b[1].registration));
  const actifs = liste.filter(([, e]) => e.status === 'active').length;
  const dispo = syntheseDisponibilite([...fiab.values()]);
  return (
    <div className="space-y-6">
      <Entete titre="Santé de la flotte" sousTitre="État de chaque engin, arrêt en cours, disponibilité et activité sur 30 jours" />
      <Tuiles valeurs={[
        ['Engins en service', liste.length ? `${actifs} / ${liste.length}` : '—'],
        ['Arrêtés maintenant', String(arrets.size)],
        ['Disponibilité opérationnelle 30 jours', dispo.do === null ? '—' : `${n(dispo.do, 1)} %`],
        ['Voyages livrés 30 jours', String([...voyages.values()].reduce((s, x) => s + x, 0))],
      ]} />
      <Panneau titre="Engins">
        {liste.length === 0 ? <SansDonnees message="Aucun engin" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr className="border-b border-stone-200 text-left text-stone-500">
              <th className="py-2 pr-3 font-medium">Engin</th><th className="py-2 pr-3 font-medium">État</th><th className="py-2 pr-3 font-medium">Arrêt en cours</th>
              <th className="py-2 pr-3 text-right font-medium">DO 30 j</th><th className="py-2 pr-3 text-right font-medium">Voyages 30 j</th><th className="py-2 pr-3 text-right font-medium">Année</th><th className="py-2 text-right font-medium">Km</th>
            </tr></thead>
            <tbody>{liste.map(([id, e]) => {
              const a = arrets.get(id);
              const f = fiab.get(id);
              return (
                <tr key={id} className="border-b border-stone-100 last:border-0">
                  <td className="py-2 pr-3 font-semibold">{e.registration}</td>
                  <td className="py-2 pr-3"><Puce teinte={e.status === 'active' ? 'vert' : e.status === 'maintenance' ? 'orange' : 'rouge'}>{e.status === 'active' ? 'En service' : e.status === 'maintenance' ? 'En maintenance' : 'Immobilisé'}</Puce></td>
                  <td className="py-2 pr-3 text-stone-600">{a ? `${CAUSES[a.cause]} depuis le ${new Date(a.debut).toLocaleDateString('fr-FR')}` : '—'}</td>
                  <td className="py-2 pr-3 text-right" title={f?.raison ?? undefined}>{f?.do_pct === null || f === undefined ? '—' : `${n(f.do_pct, 1)} %`}</td>
                  <td className="py-2 pr-3 text-right">{voyages.get(id) ?? 0}</td><td className="py-2 pr-3 text-right">{e.year ?? '—'}</td><td className="py-2 text-right">{n(e.current_km)}</td>
                </tr>
              );
            })}</tbody>
          </table></div>
        )}
        <Provenance source="flotte, immobilisations ouvertes, disponibilité opérationnelle sur les heures des postes (30 jours), voyages livrés" heure={heure} />
      </Panneau>
    </div>
  );
};

interface Ratio {
  vehicle_id: string; registration: string; devise: string | null; total_reel: number | null; postes_non_calculables: number; raison_total: string | null;
  km: number | null; heures_productives: number | null; rotations: number; tonnes: number | null;
  cout_km: number | null; cout_heure_productive: number | null; cout_rotation: number | null; cout_tonne: number | null;
  raison_km: string | null; raison_heure: string | null; raison_tonne: string | null; fiabilite: string; periode: string; calcule_le: string;
}

const Ratio = ({ v, devise, unite, raison }: { v: number | null; devise: string | null; unite: string; raison: string | null }) =>
  v === null ? <span title={raison ?? undefined}><BadgeVerite niveau="absent" libelle="Non publié" /></span>
    : <Verite niveau="calcule" source="v_cout_engin_ratios">{n(v, 2)} {devise}/{unite}</Verite>;

/** Cout par engin (T5-05, T5-07) : postes, nature, devise ; total et ratios publies seulement sur donnees mesurees. */
export const CoutTonneView = () => {
  const [mois, setMois] = useState(moisCourant);
  const [couts, setCouts] = useState<LigneCout[] | null>(null);
  const [ratios, setRatios] = useState<Ratio[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const charger = useCallback(async () => {
    const { du, au } = bornesMois(mois);
    setErreur('');
    const [c, r] = await Promise.all([
      supabase.rpc('couts_engin', { p_debut: du, p_fin: au, p_site: null }),
      supabase.rpc('ratios_couts_engin', { p_debut: du, p_fin: au, p_site: null }),
    ]);
    if (c.error || r.error) setErreur((c.error ?? r.error)?.message ?? '');
    setCouts((c.data ?? []) as LigneCout[]);
    setRatios((r.data ?? []) as Ratio[]);
    setHeure(new Date());
  }, [mois]);
  useEffect(() => { charger(); }, [charger]);
  const engins = useMemo(() => {
    const m = new Map<string, { registration: string; couts: LigneCout[]; ratios: Ratio[] }>();
    for (const x of couts ?? []) if (x.vehicle_id) {
      const e = m.get(x.vehicle_id) ?? { registration: x.registration ?? '—', couts: [], ratios: [] };
      e.couts.push(x); m.set(x.vehicle_id, e);
    }
    for (const x of ratios ?? []) m.get(x.vehicle_id)?.ratios.push(x);
    return [...m.entries()].sort((a, b) => a[1].registration.localeCompare(b[1].registration));
  }, [couts, ratios]);
  const nonImputes = (couts ?? []).filter((x) => !x.vehicle_id);
  const publies = (ratios ?? []).filter((x) => x.total_reel !== null);
  const totaux = useMemo(() => {
    const t = new Map<string, number>();
    for (const x of publies) if (x.devise) t.set(x.devise, (t.get(x.devise) ?? 0) + Number(x.total_reel));
    return [...t.entries()];
  }, [publies]);
  const postes = Object.keys(POSTES_COUT).filter((p) => p !== 'budget') as LigneCout['poste'][];
  return (
    <div className="space-y-6">
      <Entete titre="Coût par engin" sousTitre="Location, carburant, pneus, maintenance et coûts saisis, par devise ; un poste inconnu rend le total non publié, jamais estimé">
        <input type="month" value={mois} onChange={(e) => setMois(e.target.value)} aria-label="Mois" className="rounded-xl border border-stone-200 bg-white px-3 py-2 text-sm font-medium shadow-sm" />
      </Entete>
      {erreur && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700">{erreur}</p>}
      <Tuiles valeurs={[
        ['Engins', couts ? String(engins.length) : '—'],
        ['Totaux publiés', ratios ? `${publies.length} / ${ratios.length}` : '—'],
        ['Coût total des engins publiés', totaux.length ? totaux.map(([d, v]) => `${n(v)} ${d}`).join(' · ') : '—'],
        ['Lignes du loueur sans engin', String(nonImputes.reduce((s, x) => s + Number(x.quantite ?? 0), 0))],
      ]} />
      <Panneau titre="Postes par engin (réel)">
        {couts === null ? <Chargement /> : engins.length === 0 ? <SansDonnees message="Aucun engin" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr className="border-b border-stone-200 text-left text-stone-500">
              <th className="py-2 pr-3 font-medium">Engin</th>{postes.map((p) => <th key={p} className="py-2 pr-3 font-medium">{POSTES_COUT[p]}</th>)}
              <th className="py-2 font-medium">Location contractuelle</th>
            </tr></thead>
            <tbody>{engins.map(([id, e]) => (
              <tr key={id} className="border-b border-stone-100 align-top last:border-0">
                <td className="py-2 pr-3 font-semibold">{e.registration}</td>
                {[...postes.map((p) => e.couts.filter((x) => x.poste === p && x.nature === 'reel')), e.couts.filter((x) => x.poste === 'location' && x.nature === 'contractuel')].map((ls, i) => {
                  const t = texteCout(ls, (v) => n(v));
                  return <td key={i} className="py-2 pr-3"><Puce teinte={t.teinte}>{t.texte}</Puce>{t.detail && <span className="mt-1 block max-w-[14rem] text-xs text-stone-500">{t.detail}</span>}</td>;
                })}
              </tr>
            ))}</tbody>
          </table></div>
        )}
        <Provenance source="factures du loueur contrôlées (HT) ; distributions validées ; montages de pneus ; sorties de stock et ordres de travail ; coûts saisis (TTC, hors pièces reprises, D-082)" heure={heure} />
      </Panneau>
      <Panneau titre="Total et ratios unitaires">
        {ratios === null ? <Chargement /> : ratios.length === 0 ? <SansDonnees message="Aucun engin" /> : (
          <div className="overflow-x-auto"><table className="w-full text-sm">
            <thead><tr className="border-b border-stone-200 text-left text-stone-500">
              <th className="py-2 pr-3 font-medium">Engin</th><th className="py-2 pr-3 text-right font-medium">Total réel</th>
              <th className="py-2 pr-3 text-right font-medium">Par km</th><th className="py-2 pr-3 text-right font-medium">Par heure productive</th>
              <th className="py-2 pr-3 text-right font-medium">Par rotation</th><th className="py-2 text-right font-medium">Par tonne retenue</th>
            </tr></thead>
            <tbody>{ratios.map((x) => (
              <tr key={`${x.vehicle_id}-${x.devise ?? ''}`} className="border-b border-stone-100 align-top last:border-0">
                <td className="py-2 pr-3 font-semibold">{x.registration}</td>
                <td className="py-2 pr-3 text-right">{x.total_reel === null
                  ? <><BadgeVerite niveau="absent" libelle="Non publié" /><span className="block max-w-xs text-xs text-texte-3">{x.raison_total}</span></>
                  : <Verite niveau="calcule" source="v_cout_engin_ratios">{n(x.total_reel)} {x.devise}</Verite>}</td>
                <td className="py-2 pr-3 text-right"><Ratio v={x.cout_km} devise={x.devise} unite="km" raison={x.raison_km} /></td>
                <td className="py-2 pr-3 text-right"><Ratio v={x.cout_heure_productive} devise={x.devise} unite="h" raison={x.raison_heure} /></td>
                <td className="py-2 pr-3 text-right"><Ratio v={x.cout_rotation} devise={x.devise} unite="rotation" raison={null} /></td>
                <td className="py-2 text-right"><Ratio v={x.cout_tonne} devise={x.devise} unite="t" raison={x.raison_tonne} /></td>
              </tr>
            ))}</tbody>
          </table></div>
        )}
        <Provenance source={`${ratios?.[0]?.periode ? `période du ${ratios[0].periode} ; ` : ''}ratios publiés seulement si numérateur et dénominateur sont mesurés : km validés, heures productives des fiches validées, rotations terminées, tonnage retenu (survol d'un tiret : raison)`} heure={heure} />
      </Panneau>
      {nonImputes.length > 0 && <Panneau titre="Non imputé à un engin">
        <ul className="space-y-1 text-sm">{nonImputes.map((x, i) => <li key={i}>{x.raison}</li>)}</ul>
      </Panneau>}
    </div>
  );
};
