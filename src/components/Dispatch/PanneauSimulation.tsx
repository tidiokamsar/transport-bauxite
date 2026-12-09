import { useCallback, useEffect, useMemo, useState, type ReactNode } from 'react';
import { FlaskConical, Play, Plus, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { BOUTON_PRINCIPAL, BOUTON_SECONDAIRE, CHAMP_FENETRE } from '../ui/Fenetre';
import { FilAriane } from '../ui/PageDetail';
import { ChampPage, PageFormulaire, SectionFormulaire } from '../ui/PageFormulaire';
import { arianeModule } from '../ui/pages';
import { naviguer, routeListe, routeNouveau } from '../ui/routeur';
import { messageErreur } from './controle';
import {
  BANDEAU_SIMULATION, CONFIANCE, TYPES_HYPOTHESE, libelleType, resumeHypothese, routeScenario, valeur,
  type Champ, type Hypothese, type LigneResultat, type Projection, type Scenario, type TypeHypothese,
} from './simulationServeur';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';
import { TitreModule } from '../ui/TitreModule';

// Ecran Simulation du Dispatch (D-165, lot 15) : scenarios, hypotheses,
// lancement, resultats SIMULATED stockes et compares. Rien n'est ecrit dans
// les operations : une reaffectation proposee s'applique, si le dispatcher
// le decide, dans l'onglet Affectations (controles inchanges).

interface Shift { id: string; display_name: string; start_time: string; end_time: string }
interface Site { id: string; name: string }

export const BandeauSimulation = () => (
  <p role="note" className="flex items-center gap-2 rounded-xl border border-controle-point/30 bg-controle-doux px-3 py-2 text-sm font-semibold text-controle-texte">
    <FlaskConical className="h-4 w-4" aria-hidden="true" /> {BANDEAU_SIMULATION}. Résultats étiquetés SIMULATED, jamais mêlés aux indicateurs réels.
  </p>
);

const useAutorise = () => {
  const [autorise, setAutorise] = useState<boolean | null>(null);
  useEffect(() => {
    supabase.rpc('simulation_autorise').then(({ data, error }) => setAutorise(!error && data === true));
  }, []);
  return autorise;
};

const dateHeure = (v: string) => new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' });

// ---------------------------------------------------------------------------
// Liste des scenarios (onglet)
// ---------------------------------------------------------------------------
export const ListeSimulations = ({ site, nomSite, shifts }: { site: string; nomSite: Map<string, string>; shifts: Shift[] }) => {
  const autorise = useAutorise();
  const [scenarios, setScenarios] = useState<(Scenario & { n: number })[] | null>(null);
  const [erreur, setErreur] = useState('');

  useEffect(() => {
    if (!autorise) return;
    let q = supabase.from('simulation_scenarios').select('id, nom, description, site_id, date_base, shift_id, perimetre, instant_base, cree_le, simulation_resultats(count)')
      .order('cree_le', { ascending: false }).limit(100);
    if (site) q = q.eq('site_id', site);
    q.then(({ data, error }) => {
      if (error) { setErreur('Scénarios non lus : ' + messageErreur(error)); setScenarios([]); return; }
      setErreur('');
      setScenarios((data ?? []).map((s) => {
        const brut = s as unknown as Scenario & { simulation_resultats?: { count: number }[] };
        return { ...brut, n: brut.simulation_resultats?.[0]?.count ?? 0 };
      }));
    });
  }, [autorise, site]);

  if (autorise === null) return <p role="status" className="py-8 text-center text-sm text-texte-3">Chargement…</p>;
  if (!autorise) return <SansDonnees message="Simulation non autorisée" detail="Réservée à l'exploitation, au dispatch (lecture des voyages) et à l'administrateur." />;
  const nomShift = (id: string | null) => (id ? shifts.find((s) => s.id === id)?.display_name ?? 'Shift' : 'Journée');
  return (
    <div className="space-y-4">
      <BandeauSimulation />
      <Panneau titre="Scénarios de simulation" action={
        <button onClick={() => naviguer(routeNouveau('dispatch-simulation'))} className={`${BOUTON_PRINCIPAL} inline-flex items-center gap-2`}>
          <Plus className="h-4 w-4" aria-hidden="true" /> Nouveau scénario
        </button>}>
        {erreur && <p role="alert" className="mb-3 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
        {scenarios === null ? <p role="status" className="py-6 text-center text-sm text-texte-3">Chargement…</p>
          : scenarios.length === 0 ? <SansDonnees message="Aucun scénario" detail="Créer un scénario : base = état réel d'un shift ou d'une journée à un instant, puis hypothèses." />
            : (
              <div className="overflow-x-auto">
                <table className={`${TABLEAU} min-w-full`}>
                  <thead><tr className="text-left text-xs uppercase text-texte-3"><th className={ENTETE_COLONNE}>Scénario</th><th className={ENTETE_COLONNE}>Site</th><th className={ENTETE_COLONNE}>Base</th><th className={ENTETE_COLONNE}>Instant</th><th className={ENTETE_COLONNE}>Lancements</th></tr></thead>
                  <tbody className="divide-y divide-bordure">
                    {scenarios.map((s) => (
                      <tr key={s.id} className={`${LIGNE_TABLEAU} cursor-pointer`} onClick={() => naviguer(routeScenario(s.id))}>
                        <td className={`${CELLULE} font-semibold text-texte`}><a href={routeScenario(s.id)} className="hover:underline">{s.nom}</a></td>
                        <td className={CELLULE}>{nomSite.get(s.site_id) ?? '—'}</td>
                        <td className={CELLULE}>{s.date_base} · {nomShift(s.shift_id)}</td>
                        <td className={CELLULE}>{dateHeure(s.instant_base)}</td>
                        <td className={CELLULE}>{s.n}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
        <Provenance source="simulation_scenarios et simulation_resultats (D-165) : scénarios et résultats SIMULATED, lecture sous RLS (site du scénario)" />
      </Panneau>
    </div>
  );
};

// ---------------------------------------------------------------------------
// Creation d'un scenario (page formulaire D-090)
// ---------------------------------------------------------------------------
export const PageNouveauScenario = ({ date, site, shift, shifts, sites }: { date: string; site: string; shift: string; shifts: Shift[]; sites: Site[] }) => {
  const [nom, setNom] = useState('');
  const [description, setDescription] = useState('');
  const [siteChoisi, setSiteChoisi] = useState(site);
  const [dateBase, setDateBase] = useState(date);
  const [perimetre, setPerimetre] = useState<'shift' | 'journee'>('shift');
  const [shiftChoisi, setShiftChoisi] = useState(shift);
  const [instant, setInstant] = useState('');
  const erreurs = [
    nom.trim().length < 3 && 'Nom : 3 caractères au moins.',
    !siteChoisi && 'Site requis.',
    !dateBase && 'Date de base requise.',
    perimetre === 'shift' && !shiftChoisi && 'Shift requis (ou choisir la journée).',
  ].filter((e): e is string => Boolean(e));
  const modifie = nom !== '' || description !== '' || instant !== '';

  return (
    <PageFormulaire vue="dispatch" module="Dispatch" titre="Nouveau scénario de simulation" modifie={modifie} erreurs={erreurs}
      description={<BandeauSimulation />} libelleSoumettre="Créer le scénario"
      onSoumettre={async () => {
        const { data, error } = await supabase.rpc('creer_scenario_simulation', {
          p_nom: nom.trim(), p_site: siteChoisi, p_date: dateBase, p_shift: perimetre === 'shift' ? shiftChoisi : null,
          p_instant: instant ? new Date(instant).toISOString() : null, p_description: description.trim() || null,
        });
        if (error) return { erreur: messageErreur(error) };
        return { vers: routeScenario(String(data)) };
      }}>
      <SectionFormulaire titre="Scénario">
        <ChampPage libelle="Nom" className="sm:col-span-2"><input value={nom} onChange={(e) => setNom(e.target.value)} className={CHAMP_FENETRE} maxLength={120} /></ChampPage>
        <ChampPage libelle="Description (facultative)" className="sm:col-span-2"><textarea value={description} onChange={(e) => setDescription(e.target.value)} className={CHAMP_FENETRE} rows={2} /></ChampPage>
      </SectionFormulaire>
      <SectionFormulaire titre="Base : état réel lu au lancement">
        <ChampPage libelle="Site de chargement">
          <select value={siteChoisi} onChange={(e) => setSiteChoisi(e.target.value)} className={CHAMP_FENETRE}>
            <option value="">—</option>{sites.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
          </select>
        </ChampPage>
        <ChampPage libelle="Date"><input type="date" value={dateBase} onChange={(e) => setDateBase(e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Périmètre">
          <select value={perimetre} onChange={(e) => setPerimetre(e.target.value as 'shift' | 'journee')} className={CHAMP_FENETRE}>
            <option value="shift">Un shift</option><option value="journee">La journée</option>
          </select>
        </ChampPage>
        {perimetre === 'shift' && (
          <ChampPage libelle="Shift">
            <select value={shiftChoisi} onChange={(e) => setShiftChoisi(e.target.value)} className={CHAMP_FENETRE}>
              <option value="">—</option>{shifts.map((s) => <option key={s.id} value={s.id}>{s.display_name} ({s.start_time.slice(0, 5)}-{s.end_time.slice(0, 5)})</option>)}
            </select>
          </ChampPage>
        )}
        <ChampPage libelle="Instant de départ de la projection" aide="Vide : maintenant. La projection couvre le reste du shift ou de la journée.">
          <input type="datetime-local" value={instant} onChange={(e) => setInstant(e.target.value)} className={CHAMP_FENETRE} />
        </ChampPage>
      </SectionFormulaire>
    </PageFormulaire>
  );
};

// ---------------------------------------------------------------------------
// Detail d'un scenario : hypotheses, lancement, resultats, comparaison
// ---------------------------------------------------------------------------
interface Vehicule { id: string; registration: string; vehicle_type: string }
interface Ouvrage { id: string; code: string; libelle: string; type: string }

const FormulaireHypothese = ({ scenario, vehicules, ouvrages, sites, onAjoute }: {
  scenario: Scenario; vehicules: Vehicule[]; ouvrages: Ouvrage[]; sites: Site[]; onAjoute: () => void;
}) => {
  const [type, setType] = useState<TypeHypothese>('panne_camion');
  const [v, setV] = useState<Record<string, string>>({});
  const [erreur, setErreur] = useState('');
  const [enCours, setEnCours] = useState(false);
  const champs = TYPES_HYPOTHESE.find((t) => t.cle === type)?.champs ?? [];
  const camions = vehicules.filter((x) => ['tipper', 'flatbed'].includes(x.vehicle_type));
  const engins = vehicules.filter((x) => ['loader', 'excavator'].includes(x.vehicle_type));
  const maj = (k: string) => (e: { target: { value: string } }) => setV((x) => ({ ...x, [k]: e.target.value }));
  const choix = (k: string, liste: { id: string; nom: string }[], facultatif = false) => (
    <select value={v[k] ?? ''} onChange={maj(k)} className={CHAMP_FENETRE}>
      <option value="">{facultatif ? 'Aucun (facultatif)' : '—'}</option>{liste.map((o) => <option key={o.id} value={o.id}>{o.nom}</option>)}
    </select>
  );
  const rendu: Record<Champ, [string, ReactNode]> = {
    camion: ['Camion', choix('vehicle_id', camions.map((c) => ({ id: c.id, nom: c.registration })))],
    engin: ['Chargeuse ou pelle', choix('vehicle_id', engins.map((c) => ({ id: c.id, nom: c.registration })))],
    vehicule: ['Véhicule existant', choix('vehicle_id', vehicules.map((c) => ({ id: c.id, nom: `${c.registration} (${c.vehicle_type})` })), type === 'ajout_ressource')],
    camion_facultatif: ['Camion (vide : tous)', choix('vehicle_id', camions.map((c) => ({ id: c.id, nom: c.registration })), true)],
    a_partir_de: ['À partir de', <input type="datetime-local" value={v.a_partir_de ?? ''} onChange={maj('a_partir_de')} className={CHAMP_FENETRE} />],
    a_partir_de_facultatif: ['À partir de (facultatif)', <input type="datetime-local" value={v.a_partir_de ?? ''} onChange={maj('a_partir_de')} className={CHAMP_FENETRE} />],
    jusqua: ["Jusqu'à (facultatif)", <input type="datetime-local" value={v.jusqua ?? ''} onChange={maj('jusqua')} className={CHAMP_FENETRE} />],
    detour_min: ['Détour par rotation, min (facultatif)', <input type="number" min={0} value={v.detour_min ?? ''} onChange={maj('detour_min')} className={CHAMP_FENETRE} />],
    route: ['Route ou tronçon', choix('infrastructure_id', ouvrages.filter((o) => ['route', 'troncon'].includes(o.type)).map((o) => ({ id: o.id, nom: `${o.code} · ${o.libelle}` })))],
    zone: ['Site (chargement ou destination)', choix('site_id', sites.map((s) => ({ id: s.id, nom: s.name })), true)],
    cible: ['Cible', <select value={v.cible ?? ''} onChange={maj('cible')} className={CHAMP_FENETRE}><option value="">—</option><option value="chargement">Point de chargement</option><option value="destination">Destination</option></select>],
    attente_supplementaire_min: ['Attente supplémentaire par rotation, min', <input type="number" min={1} value={v.attente_supplementaire_min ?? ''} onChange={maj('attente_supplementaire_min')} className={CHAMP_FENETRE} />],
    duree_min: ['Durée du retard, min', <input type="number" min={1} value={v.duree_min ?? ''} onChange={maj('duree_min')} className={CHAMP_FENETRE} />],
    destination: ['Nouvelle destination', choix('destination_id', sites.filter((s) => s.id !== scenario.site_id).map((s) => ({ id: s.id, nom: s.name })))],
    categorie: ['Ou : catégorie', <select value={v.categorie ?? ''} onChange={maj('categorie')} className={CHAMP_FENETRE}><option value="">—</option><option value="camion">Camion</option><option value="engin">Engin de chargement</option></select>],
    nombre: ['Nombre', <input type="number" min={1} max={50} value={v.nombre ?? ''} onChange={maj('nombre')} className={CHAMP_FENETRE} />],
    capacite_t: ['Capacité par camion, t', <input type="number" min={1} value={v.capacite_t ?? ''} onChange={maj('capacite_t')} className={CHAMP_FENETRE} />],
    voyages_cible: ['Voyages visés', <input type="number" min={0} value={v.voyages_cible ?? ''} onChange={maj('voyages_cible')} className={CHAMP_FENETRE} />],
    tonnes_cible: ['Tonnes visées', <input type="number" min={0} value={v.tonnes_cible ?? ''} onChange={maj('tonnes_cible')} className={CHAMP_FENETRE} />],
  };
  // Zone : un ouvrage peut remplacer le site.
  const ouvragesZone = ouvrages.filter((o) => !['route', 'troncon'].includes(o.type));

  const ajouter = async () => {
    const p: Record<string, string> = {};
    Object.entries(v).forEach(([k, x]) => {
      if (!x) return;
      p[k] = ['a_partir_de', 'jusqua'].includes(k) ? new Date(x).toISOString() : x;
    });
    setEnCours(true);
    const { error } = await supabase.rpc('ajouter_hypothese_simulation', { p_scenario: scenario.id, p_type: type, p_parametres: p });
    setEnCours(false);
    if (error) { setErreur('Hypothèse refusée : ' + messageErreur(error)); return; }
    setErreur(''); setV({}); onAjoute();
  };

  return (
    <div className="rounded-xl border border-bordure p-3">
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
        <ChampPage libelle="Hypothèse">
          <select value={type} onChange={(e) => { setType(e.target.value as TypeHypothese); setV({}); }} className={CHAMP_FENETRE}>
            {TYPES_HYPOTHESE.map((t) => <option key={t.cle} value={t.cle}>{t.libelle}</option>)}
          </select>
        </ChampPage>
        {champs.map((c) => <ChampPage key={c} libelle={rendu[c][0]}>{rendu[c][1]}</ChampPage>)}
        {type === 'fermeture_zone' && (
          <ChampPage libelle="Ou : ouvrage (sans lien aux voyages, détour requis)">
            {choix('infrastructure_id', ouvragesZone.map((o) => ({ id: o.id, nom: `${o.code} · ${o.libelle}` })), true)}
          </ChampPage>
        )}
      </div>
      {erreur && <p role="alert" className="mt-2 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      <div className="mt-3 flex justify-end">
        <button onClick={ajouter} disabled={enCours} className={`${BOUTON_PRINCIPAL} inline-flex items-center gap-2`}><Plus className="h-4 w-4" aria-hidden="true" /> Ajouter l'hypothèse</button>
      </div>
    </div>
  );
};

const LIGNES: { cle: keyof Projection['totaux']; libelle: string; unite?: string }[] = [
  { cle: 'rotations', libelle: 'Rotations projetées (reste de la fenêtre)' },
  { cle: 'tonnage_t', libelle: 'Tonnage projeté', unite: ' t' },
  { cle: 'total_voyages', libelle: 'Total voyages (réalisé + projeté)' },
  { cle: 'total_t', libelle: 'Total tonnage (réalisé + projeté)', unite: ' t' },
  { cle: 'rotations_permises_camions', libelle: 'Rotations permises par les camions' },
  { cle: 'capacite_chargement', libelle: 'Capacité de chargement' },
  { cle: 'file_rotations', libelle: "Rotations en file d'attente" },
  { cle: 'attente_moyenne_min', libelle: 'Attente moyenne par rotation', unite: ' min' },
  { cle: 'camions_inactifs', libelle: 'Camions inactifs (aucune minute disponible)' },
  { cle: 'camions_inactifs_equivalents', libelle: 'Camions inactifs, équivalent temps plein' },
];

const Barres = ({ series }: { series: { libelle: string; reference: number | null; scenario: number | null }[] }) => {
  const max = Math.max(1, ...series.flatMap((s) => [s.reference ?? 0, s.scenario ?? 0]));
  const h = 24 * series.length + 24;
  return (
    <svg role="img" aria-label="Rotations projetées : référence et scénario" viewBox={`0 0 420 ${h}`} className="w-full max-w-xl">
      {series.map((s, i) => {
        const y = 8 + i * 24;
        return (
          <g key={s.libelle}>
            <text x={0} y={y + 12} fontSize={10} fill="#57534e">{s.libelle}</text>
            <rect x={110} y={y} width={s.reference === null ? 0 : (s.reference / max) * 260} height={9} fill="#a8a29e" />
            <rect x={110} y={y + 10} width={s.scenario === null ? 0 : (s.scenario / max) * 260} height={9} fill="#9333ea" />
            <text x={375} y={y + 9} fontSize={9} fill="#57534e">{valeur(s.reference)}</text>
            <text x={375} y={y + 19} fontSize={9} fill="#7e22ce">{valeur(s.scenario)}</text>
          </g>
        );
      })}
      <text x={110} y={h - 4} fontSize={9} fill="#a8a29e">gris : référence sans hypothèse · violet : scénario (SIMULATED)</text>
    </svg>
  );
};

const DetailResultat = ({ r }: { r: LigneResultat }) => {
  const { reference: ref, scenario: sc, propositions } = r.resultat;
  const conf = CONFIANCE[sc.confiance.niveau];
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <Puce teinte="violet">SIMULATED</Puce><Puce teinte={conf.teinte}>{conf.libelle}</Puce>
        <Puce teinte="gris">part mesurée {sc.confiance.part_mesuree_pct} %</Puce>
        <span className="text-xs text-texte-3">Fenêtre {dateHeure(sc.fenetre.debut)} → {dateHeure(sc.fenetre.fin)} ({sc.fenetre.minutes} min) · destination {sc.destination.nom ?? 'non renseignée'}</span>
      </div>
      <div className="overflow-x-auto">
        <table className={`${TABLEAU} min-w-full`}>
          <thead><tr className="text-left text-xs uppercase text-texte-3"><th className={ENTETE_COLONNE}>Indicateur simulé</th><th className={ENTETE_COLONNE}>Référence</th><th className={ENTETE_COLONNE}>Scénario</th><th className={ENTETE_COLONNE}>Écart</th></tr></thead>
          <tbody className="divide-y divide-bordure">
            {LIGNES.map((l) => {
              const a = ref.totaux[l.cle]; const b = sc.totaux[l.cle];
              return (
                <tr className={LIGNE_TABLEAU} key={l.cle}><td className={CELLULE}>{l.libelle}</td><td className={CELLULE}>{valeur(a, l.unite)}</td><td className={`${CELLULE} font-semibold`}>{valeur(b, l.unite)}</td>
                  <td className={CELLULE}>{a !== null && b !== null ? valeur(Math.round((b - a) * 10) / 10, l.unite) : '—'}</td></tr>
              );
            })}
            <tr className={LIGNE_TABLEAU}><td className={CELLULE}>Objectif (voyages / t)</td><td className={CELLULE}>{valeur(ref.objectif.voyages_cible)} / {valeur(ref.objectif.tonnes_cible)}</td>
              <td className={`${CELLULE} font-semibold`}>{valeur(sc.objectif.voyages_cible)} / {valeur(sc.objectif.tonnes_cible)}{sc.objectif.modifie ? ' (modifié)' : ''}</td>
              <td className={CELLULE}>{sc.objectif.atteignable === null ? 'non estimable' : sc.objectif.atteignable ? 'atteignable' : 'non atteint'}</td></tr>
          </tbody>
        </table>
      </div>
      <div className="grid gap-4 lg:grid-cols-2">
        <div className="text-sm">
          <h3 className="font-semibold text-texte">Sources et confiance</h3>
          <ul className="mt-1 list-disc pl-5 text-texte-2">
            {sc.entrees.map((e) => <li key={e.entree}>{e.mesuree ? 'Mesuré' : 'Non mesuré'} · {e.detail}</li>)}
            <li>Cycle retenu : {valeur(sc.cycle.retenu_min, ' min')} ({sc.cycle.source}{sc.cycle.supplement_min ? `, +${sc.cycle.supplement_min} min d'hypothèses` : ''})</li>
            {sc.confiance.motifs.map((m) => <li key={m}>{m}</li>)}
          </ul>
          {sc.non_estimables.length > 0 && (
            <><h3 className="mt-2 font-semibold text-texte">Non estimable</h3>
              <ul className="list-disc pl-5 text-attention-texte">{sc.non_estimables.map((m) => <li key={m}>{m}</li>)}</ul></>
          )}
          <h3 className="mt-2 font-semibold text-texte">Hypothèses appliquées</h3>
          <ul className="list-disc pl-5 text-texte-2">{sc.hypotheses_appliquees.length === 0 ? <li>Aucune</li> : sc.hypotheses_appliquees.map((h) => <li key={h.id + h.effet}>{libelleType(h.type)} : {h.effet}</li>)}</ul>
        </div>
        <div className="text-sm">
          <h3 className="font-semibold text-texte">Camions (scénario)</h3>
          <table className={`${TABLEAU} mt-1 min-w-full`}>
            <thead><tr className="text-left text-texte-3"><th className={ENTETE_COLONNE}>Camion</th><th className={ENTETE_COLONNE}>Minutes disp.</th><th className={ENTETE_COLONNE}>Rotations</th><th className={ENTETE_COLONNE}>Causes</th></tr></thead>
            <tbody>{sc.camions.map((c) => (
              <tr key={c.id} className={c.actif ? '' : 'text-texte-3'}><td className={CELLULE}>{c.immatriculation}{c.hypothetique ? ' (hyp.)' : ''}</td><td className={CELLULE}>{c.disponible_min}</td><td className={CELLULE}>{valeur(c.rotations)}</td><td className={CELLULE}>{c.causes.join(' ; ')}</td></tr>
            ))}</tbody>
          </table>
        </div>
      </div>
      <div>
        <h3 className="text-sm font-semibold text-texte">Réaffectations proposées (niveau 3, proposition)</h3>
        {propositions.length === 0 ? <p className="text-sm text-texte-3">Aucune : aucune hypothèse ne retire un camion ou un engin portant un voyage ouvert ou recommandé.</p> : (
          <ul className="mt-1 divide-y divide-bordure text-sm">
            {propositions.map((p) => (
              <li key={p.trip_id} className="py-2">
                <p className="font-semibold text-texte">{p.reference} <span className="font-normal text-texte-3">({p.origine === 'voyage' ? `voyage ${p.etat}` : 'voyage recommandé'}) · {p.motif}</span></p>
                <p>Actuel : {p.actuel.camion ?? '—'}{p.actuel.engin ? ` · engin ${p.actuel.engin}` : ''} → proposé : <strong>{p.propose ? [p.propose.camion, p.propose.chauffeur, p.propose.engin && `engin ${p.propose.engin}`].filter(Boolean).join(' · ') || '—' : 'aucun remplaçant'}</strong></p>
                <ul className="list-disc pl-5 text-xs text-texte-2">{p.explication.map((e) => <li key={e}>{e}</li>)}</ul>
                <p className="text-xs text-controle-texte">{p.application}</p>
              </li>
            ))}
          </ul>
        )}
      </div>
    </div>
  );
};

export const PageScenario = ({ id, sites, shifts }: { id: string; sites: Site[]; shifts: Shift[] }) => {
  const autorise = useAutorise();
  const [scenario, setScenario] = useState<Scenario | null | undefined>(undefined);
  const [hypotheses, setHypotheses] = useState<Hypothese[]>([]);
  const [resultats, setResultats] = useState<LigneResultat[]>([]);
  const [vehicules, setVehicules] = useState<Vehicule[]>([]);
  const [ouvrages, setOuvrages] = useState<Ouvrage[]>([]);
  const [choisi, setChoisi] = useState<string | null>(null);
  const [compares, setCompares] = useState<Set<string>>(new Set());
  const [motifs, setMotifs] = useState<Record<string, string>>({});
  const [erreur, setErreur] = useState('');
  const [info, setInfo] = useState('');
  const [enCours, setEnCours] = useState(false);

  const charger = useCallback(async () => {
    const [s, h, r] = await Promise.all([
      supabase.from('simulation_scenarios').select('*').eq('id', id).maybeSingle(),
      supabase.from('simulation_hypotheses').select('id, type, parametres, cree_le, retiree_le, motif_retrait').eq('scenario_id', id).order('cree_le'),
      supabase.from('simulation_resultats').select('id, scenario_id, numero, lance_le, rotations, tonnage_t, confiance, part_mesuree_pct, empreinte, resultat')
        .eq('scenario_id', id).order('numero', { ascending: false }).limit(20),
    ]);
    const e = s.error ?? h.error ?? r.error;
    if (e) { setErreur('Lecture impossible : ' + messageErreur(e)); return; }
    setScenario((s.data as Scenario | null) ?? null);
    setHypotheses((h.data ?? []) as Hypothese[]);
    const liste = (r.data ?? []) as LigneResultat[];
    setResultats(liste);
    setChoisi((c) => c ?? liste[0]?.id ?? null);
  }, [id]);

  useEffect(() => { if (autorise) charger(); }, [autorise, charger]);
  useEffect(() => {
    if (!scenario) return;
    Promise.all([
      supabase.from('vehicles').select('id, registration, vehicle_type').or(`site_id.eq.${scenario.site_id},site_id.is.null`).neq('status', 'sold').order('registration'),
      supabase.from('infrastructures_site').select('id, code, libelle, type').eq('site_id', scenario.site_id).neq('statut', 'archivee').order('code'),
    ]).then(([v, o]) => { setVehicules((v.data ?? []) as Vehicule[]); setOuvrages((o.data ?? []) as Ouvrage[]); });
  }, [scenario]);

  const lancer = async () => {
    setEnCours(true); setInfo('');
    const { data, error } = await supabase.rpc('lancer_simulation', { p_scenario: id });
    setEnCours(false);
    if (error) { setErreur('Simulation non lancée : ' + messageErreur(error)); return; }
    setErreur('');
    setChoisi((data as { resultat_id?: string } | null)?.resultat_id ?? null);
    charger();
  };
  const rejouer = async (rid: string) => {
    const { data, error } = await supabase.rpc('rejouer_simulation', { p_resultat: rid });
    if (error) { setErreur('Rejeu impossible : ' + messageErreur(error)); return; }
    setInfo((data as { identique?: boolean } | null)?.identique ? 'Rejeu sur la base stockée : résultat identique (calcul déterministe).' : 'Rejeu : résultat différent (à signaler).');
  };
  const retirer = async (hid: string) => {
    const { error } = await supabase.rpc('retirer_hypothese_simulation', { p_hypothese: hid, p_motif: (motifs[hid] ?? '').trim() });
    if (error) { setErreur('Retrait refusé : ' + messageErreur(error)); return; }
    setErreur(''); charger();
  };

  const nomSite = useMemo(() => new Map(sites.map((s) => [s.id, s.name])), [sites]);
  const resultat = resultats.find((r) => r.id === choisi) ?? null;
  const comparaison = resultats.filter((r) => compares.has(r.id)).sort((a, b) => a.numero - b.numero);

  if (autorise === false) return <SansDonnees message="Simulation non autorisée" detail="Réservée à l'exploitation, au dispatch et à l'administrateur." />;
  if (scenario === undefined) return erreur ? <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p> : <p role="status" className="py-8 text-center text-sm text-texte-3">Chargement…</p>;
  if (scenario === null) return <SansDonnees message="Scénario introuvable" detail="Inexistant ou hors de vos sites autorisés." />;
  const actives = hypotheses.filter((h) => !h.retiree_le);

  return (
    <div className="space-y-4">
      <FilAriane elements={arianeModule('dispatch', 'Dispatch', { libelle: 'Simulation', vers: routeListe('dispatch-simulation') }, { libelle: scenario.nom })} />
      <div>
        <TitreModule balise="h1" titre={<>{scenario.nom}</>} sousTitre={<>{nomSite.get(scenario.site_id) ?? 'Site'} · {scenario.date_base} · {scenario.shift_id ? shifts.find((s) => s.id === scenario.shift_id)?.display_name ?? 'Shift' : 'Journée'} · projection depuis {dateHeure(scenario.instant_base)}{scenario.description ? ` · ${scenario.description}` : ''}</>} />
      </div>
      <BandeauSimulation />
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {info && <p role="status" className="rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{info}</p>}

      <Panneau titre={`Hypothèses (${actives.length} actives)`}>
        {hypotheses.length > 0 && (
          <ul className="mb-3 divide-y divide-bordure text-sm">
            {hypotheses.map((h) => (
              <li key={h.id} className={`flex flex-wrap items-center justify-between gap-2 py-2 ${h.retiree_le ? 'text-texte-3 line-through' : ''}`}>
                <span><strong>{libelleType(h.type)}</strong> · {resumeHypothese(h)}{h.retiree_le ? ` (retirée : ${h.motif_retrait})` : ''}</span>
                {!h.retiree_le && (
                  <span className="flex items-center gap-2">
                    <input value={motifs[h.id] ?? ''} onChange={(e) => setMotifs((m) => ({ ...m, [h.id]: e.target.value }))} placeholder="Motif du retrait" aria-label="Motif du retrait" className="rounded-lg border border-bordure-forte px-2 py-1 text-xs" />
                    <button onClick={() => retirer(h.id)} disabled={(motifs[h.id] ?? '').trim().length < 5} className={BOUTON_SECONDAIRE}>Retirer</button>
                  </span>
                )}
              </li>
            ))}
          </ul>
        )}
        <FormulaireHypothese scenario={scenario} vehicules={vehicules} ouvrages={ouvrages} sites={sites} onAjoute={charger} />
        <div className="mt-4 flex justify-end">
          <button onClick={lancer} disabled={enCours} className={`${BOUTON_PRINCIPAL} inline-flex items-center gap-2`}>
            {enCours ? <RefreshCw className="h-4 w-4 animate-spin" aria-hidden="true" /> : <Play className="h-4 w-4" aria-hidden="true" />} Lancer la simulation
          </button>
        </div>
      </Panneau>

      <Panneau titre="Résultats (SIMULATED, immuables)">
        {resultats.length === 0 ? <SansDonnees message="Aucun lancement" detail="Lancer la simulation : la base réelle est lue, rien n'est modifié." /> : (
          <>
            <div className="overflow-x-auto">
              <table className={`${TABLEAU} min-w-full`}>
                <thead><tr className="text-left text-xs uppercase text-texte-3"><th className={ENTETE_COLONNE}>Comparer</th><th className={ENTETE_COLONNE}>N°</th><th className={ENTETE_COLONNE}>Lancé le</th><th className={ENTETE_COLONNE}>Rotations</th><th className={ENTETE_COLONNE}>Tonnage</th><th className={ENTETE_COLONNE}>Confiance</th><th className={ENTETE_COLONNE} /></tr></thead>
                <tbody className="divide-y divide-bordure">
                  {resultats.map((r) => (
                    <tr key={r.id} className={r.id === choisi ? 'bg-controle-doux' : ''}>
                      <td className={CELLULE}><input type="checkbox" aria-label={`Comparer le lancement ${r.numero}`} checked={compares.has(r.id)}
                        onChange={() => setCompares((s) => { const n = new Set(s); if (n.has(r.id)) n.delete(r.id); else n.add(r.id); return n; })} /></td>
                      <td className={CELLULE}><button onClick={() => setChoisi(r.id)} className="font-semibold text-controle-texte hover:underline">#{r.numero}</button></td>
                      <td className={CELLULE}>{dateHeure(r.lance_le)}</td>
                      <td className={CELLULE}>{valeur(r.rotations)}</td>
                      <td className={CELLULE}>{valeur(r.tonnage_t, ' t')}</td>
                      <td className={CELLULE}><Puce teinte={CONFIANCE[r.confiance].teinte}>{CONFIANCE[r.confiance].libelle}</Puce></td>
                      <td className={CELLULE}><button onClick={() => rejouer(r.id)} className={BOUTON_SECONDAIRE}>Rejouer</button></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            {comparaison.length > 0 && (
              <div className="mt-4">
                <h3 className="text-sm font-semibold text-texte">Comparaison des lancements choisis</h3>
                <Barres series={comparaison.map((r) => ({ libelle: `#${r.numero} ${dateHeure(r.lance_le)}`, reference: r.resultat.reference.totaux.rotations, scenario: r.resultat.scenario.totaux.rotations }))} />
                <table className={`${TABLEAU} mt-2 min-w-full`}>
                  <thead><tr className="text-left text-texte-3"><th className={ENTETE_COLONNE}>N°</th><th className={ENTETE_COLONNE}>Hypothèses</th><th className={ENTETE_COLONNE}>Rotations</th><th className={ENTETE_COLONNE}>Tonnage</th><th className={ENTETE_COLONNE}>File</th><th className={ENTETE_COLONNE}>Inactifs éq.</th><th className={ENTETE_COLONNE}>Confiance</th></tr></thead>
                  <tbody>{comparaison.map((r) => (
                    <tr className={LIGNE_TABLEAU} key={r.id}><td className={CELLULE}>#{r.numero}</td><td className={CELLULE}>{r.resultat.scenario.hypotheses_appliquees.length}</td>
                      <td className={CELLULE}>{valeur(r.resultat.scenario.totaux.rotations)}</td><td className={CELLULE}>{valeur(r.resultat.scenario.totaux.tonnage_t, ' t')}</td>
                      <td className={CELLULE}>{valeur(r.resultat.scenario.totaux.file_rotations)}</td><td className={CELLULE}>{valeur(r.resultat.scenario.totaux.camions_inactifs_equivalents)}</td>
                      <td className={CELLULE}>{CONFIANCE[r.confiance].libelle}</td></tr>
                  ))}</tbody>
                </table>
              </div>
            )}
            {resultat && <div className="mt-4 border-t border-bordure pt-4"><h3 className="mb-2 text-sm font-semibold text-texte">Lancement #{resultat.numero}</h3><DetailResultat r={resultat} /></div>}
          </>
        )}
        <Provenance source="lancer_simulation (serveur, déterministe) : ressources et recommandations D-163 en lecture, temps de cycle et de chargement mesurés D-162, charges pesées ; base et hypothèses stockées avec le résultat (rejouable)" />
      </Panneau>
    </div>
  );
};
