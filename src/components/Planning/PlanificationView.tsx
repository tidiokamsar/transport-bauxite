import { useCallback, useEffect, useMemo, useState } from 'react';
import { Activity, CalendarDays, ClipboardCheck, ListChecks, PieChart, Plus, RefreshCw, Scale, Target, Truck, Zap } from 'lucide-react';
import { ecrireRoute, naviguer, routeAction, routeDetail, routeModifier, useRoute } from '../ui/routeur';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { Panneau, Provenance, ReferentielVide, SansDonnees } from '../ui/Panneau';
import { SANS_SITE } from '../ui/referentiels';
import { formatNombre } from '../Dashboard/indicateurs';
import { fenetreJournee, fenetreShift, suivre, totalJournee, type ShiftHoraire, type StatistiquesRotation } from './plan';
import { CarteObjectif, type Realisation } from './CarteObjectif';
import { BlocVentilation, FormulaireVentilation, type Ventilation } from './VentilationObjectif';
import { SimulationObjectifs } from './SimulationObjectifs';
import { ClotureProduction } from './ClotureProduction';
import { ComparaisonShifts } from './ComparaisonShifts';
import { PREFIXE_CLOTURE, VUE_PLANIFICATION, requeteScenario } from './objectifs';
import { ActionCloture, ActionObjectif, DetailCloture, DetailObjectif, FormulaireObjectif, RegistreObjectifs } from './PagesObjectif';
import { TitreModule } from '../ui/TitreModule';
import { CarteIndicateur } from '../ui/CarteIndicateur';
import { Donut } from '../Dashboard/Graphiques';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';

// Planification v1 (etape 3 de la reprise, CDC 6, D-023) : objectifs de
// production par date, site de chargement et shift, compares aux voyages
// livres. Le systeme projette et estime ; l'exploitant fixe et revise.
// Planification avancee (D-063) : ventilation par destination et contrat,
// simulation et rattrapage, cloture et rapport, comparaison des shifts.

type Onglet = 'objectifs' | 'registre' | 'simulation' | 'cloture' | 'shifts';
const COULEURS_POSTE = ['#2563eb', '#16a34a', '#f59e0b', '#9333ea', '#ec6b1b', '#dc2626'];
const TUILE = 'flex flex-col items-center gap-2 rounded-xl border border-bordure bg-surface p-3 text-center text-xs font-semibold text-texte shadow-sm hover:border-action/50';
const dateFr = (j: string) => j.split('-').reverse().join('/');
const ICONES_ONGLET: Record<Onglet, typeof Target> = { objectifs: Target, registre: ListChecks, simulation: Activity, cloture: ClipboardCheck, shifts: Scale };
const ONGLETS: { id: Onglet; libelle: string }[] = [
  { id: 'objectifs', libelle: 'Objectifs du jour' },
  { id: 'registre', libelle: 'Registre des objectifs' },
  { id: 'simulation', libelle: 'Simulation et rattrapage' },
  { id: 'cloture', libelle: 'Clôture et rapport' },
  { id: 'shifts', libelle: 'Comparaison des shifts' },
];

const aujourdhui = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};

interface Engin { id: string; vehicle_type: string; status: string; site_id: string | null }

// Pages de la planification (D-090) : le tableau du jour reste la page
// d'accueil du module ; objectif et cloture ont leur fiche, leur saisie et
// leurs actions en pleine page. Date et volet sont conserves pendant la
// session (retour depuis une fiche).
const memoire: { date: string | null; onglet: Onglet } = { date: null, onglet: 'objectifs' };

export const PlanificationView = () => {
  const route = useRoute();
  if (route.vue !== VUE_PLANIFICATION || route.mode === 'liste') return <TableauPlanification />;
  if (route.mode === 'nouveau') return <FormulaireObjectif requete={route.requete} />;
  const id = route.id ?? '';
  if (id.startsWith(PREFIXE_CLOTURE)) {
    const cloture = id.slice(PREFIXE_CLOTURE.length);
    return route.mode === 'action' ? <ActionCloture id={cloture} action={route.action ?? ''} /> : <DetailCloture id={cloture} />;
  }
  if (route.mode === 'modifier') return <FormulaireObjectif id={id} requete={route.requete} />;
  if (route.mode === 'action' && route.action === 'ventiler') return <FormulaireVentilation id={id} />;
  if (route.mode === 'action' && route.action) return <ActionObjectif id={id} action={route.action} />;
  return <DetailObjectif id={id} />;
};

const TableauPlanification = () => {
  const { hasPermission } = useAuth();
  const { siteId, sites, aucunSite } = useSite();
  const peutEcrire = hasPermission('planning', 'create') || hasPermission('planning', 'edit');
  const [date, setDateEtat] = useState(() => memoire.date ?? aujourdhui());
  const setDate = (d: string) => { memoire.date = d; setDateEtat(d); };
  const [objectifs, setObjectifs] = useState<Realisation[] | null>(null);
  const [shifts, setShifts] = useState<ShiftHoraire[]>([]);
  const [engins, setEngins] = useState<Engin[]>([]);
  const [stats, setStats] = useState<Record<string, StatistiquesRotation | null>>({});
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const [maintenant, setMaintenant] = useState(() => new Date());
  const [onglet, setOngletEtat] = useState<Onglet>(memoire.onglet);
  const setOnglet = (o: Onglet) => { memoire.onglet = o; setOngletEtat(o); };
  const [ventilations, setVentilations] = useState<Ventilation[]>([]);
  const [erreurVentilations, setErreurVentilations] = useState('');

  useEffect(() => {
    Promise.all([
      supabase.from('work_shifts').select('id, display_name, start_time, end_time').eq('is_active', true).order('shift_order'),
      supabase.from('vehicles').select('id, vehicle_type, status, site_id'),
    ]).then(([s, v]) => {
      setShifts((s.data ?? []) as ShiftHoraire[]);
      setEngins((v.data ?? []) as Engin[]);
    });
  }, []);

  const charger = useCallback(async () => {
    let requete = supabase.from('v_realisation_objectifs').select('*').eq('date_plan', date);
    if (siteId) requete = requete.eq('site_id', siteId);
    let requeteV = supabase.from('v_realisation_ventilation').select('*').eq('date_plan', date);
    if (siteId) requeteV = requeteV.eq('site_id', siteId);
    const [{ data, error }, v] = await Promise.all([requete, requeteV]);
    if (v.error) {
      setErreurVentilations('Ventilations indisponibles : ' + v.error.message);
      setVentilations([]);
    } else {
      setErreurVentilations('');
      setVentilations((v.data ?? []) as Ventilation[]);
    }
    if (error) {
      setErreur('Objectifs indisponibles : ' + error.message);
      setObjectifs([]);
    } else {
      setErreur('');
      setObjectifs((data ?? []) as Realisation[]);
    }
    setHeure(new Date());
    setMaintenant(new Date());
  }, [date, siteId]);

  useEffect(() => {
    charger();
    const minuterie = window.setInterval(charger, 60_000);
    return () => window.clearInterval(minuterie);
  }, [charger]);

  // Statistiques de rotation (14 jours precedant la date) par objectif.
  useEffect(() => {
    if (!objectifs) return;
    let actif = true;
    setStats({});
    Promise.all(objectifs.map(async (o) => {
      const { data, error } = await supabase.rpc('statistiques_rotation', { p_site_id: o.site_id, p_shift_id: o.shift_id, p_jusqua: o.date_plan });
      const ligne = !error && Array.isArray(data) ? (data[0] as StatistiquesRotation | undefined) ?? null : null;
      return [o.id, ligne] as const;
    })).then((paires) => {
      if (actif) setStats(Object.fromEntries(paires));
    });
    return () => { actif = false; };
  }, [objectifs]);

  const nomSite = useMemo(() => new Map(sites.map((s) => [s.id, s.name])), [sites]);
  const shiftParId = useMemo(() => new Map(shifts.map((s) => [s.id, s])), [shifts]);

  const libelleObjectif = (o: Realisation) => {
    const shift = o.shift_id ? shiftParId.get(o.shift_id) : null;
    return `${nomSite.get(o.site_id) ?? 'Site inconnu'} · ${o.shift_id ? `Shift ${shift?.display_name ?? '?'}` : 'Journée'}`;
  };

  const fenetreDe = (o: Realisation) => {
    const shift = o.shift_id ? shiftParId.get(o.shift_id) : null;
    return shift ? fenetreShift(o.date_plan, shift) : fenetreJournee(o.date_plan, shifts);
  };

  const horaire = (o: Realisation) => {
    const f = fenetreDe(o);
    const h = (d: Date) => d.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit', timeZone: 'Africa/Conakry' });
    const lendemain = f.fin.getDate() !== f.debut.getDate() ? ' (lendemain)' : '';
    return `${h(f.debut)} – ${h(f.fin)}${lendemain}${o.shift_id ? '' : ' · tous les shifts'}`;
  };

  const disponibles = (site: string) => {
    const duSite = engins.filter((e) => e.site_id === site);
    const camions = duSite.filter((e) => ['tipper', 'flatbed', 'tanker'].includes(e.vehicle_type));
    return {
      camions: camions.filter((e) => e.status === 'active').length,
      indisponibles: camions.filter((e) => e.status === 'maintenance' || e.status === 'immobilized').length,
      chargeuses: duSite.filter((e) => ['loader', 'excavator'].includes(e.vehicle_type) && e.status === 'active').length,
    };
  };

  const tries = useMemo(() => [...(objectifs ?? [])].sort((a, b) => {
    const s = (nomSite.get(a.site_id) ?? '').localeCompare(nomSite.get(b.site_id) ?? '');
    if (s !== 0) return s;
    const ordre = (o: Realisation) => (o.shift_id ? shifts.findIndex((x) => x.id === o.shift_id) + 1 : 0);
    return ordre(a) - ordre(b);
  }), [objectifs, nomSite, shifts]);

  const parPoste = tries.map((o) => ({ id: o.id, nom: libelleObjectif(o), livre: Number(o.tonnes_livrees) }));
  const sitesDuJour = [...new Set(tries.map((o) => o.site_id))];
  const enginsDuJour = engins.filter((e) => (sitesDuJour.length ? sitesDuJour.includes(e.site_id ?? '') : !siteId || e.site_id === siteId));
  const camionsJ = enginsDuJour.filter((e) => ['tipper', 'flatbed', 'tanker'].includes(e.vehicle_type));
  const ressources = [
    { libelle: 'Camions du site', valeur: camionsJ.length, Icone: Truck, couleur: 'text-texte-2' },
    { libelle: 'Camions en service', valeur: camionsJ.filter((e) => e.status === 'active').length, Icone: Activity, couleur: 'text-succes-texte' },
    { libelle: 'Camions indisponibles', valeur: camionsJ.filter((e) => e.status === 'maintenance' || e.status === 'immobilized').length, Icone: Scale, couleur: 'text-danger-texte' },
    { libelle: 'Chargeuses en service', valeur: enginsDuJour.filter((e) => ['loader', 'excavator'].includes(e.vehicle_type) && e.status === 'active').length, Icone: Truck, couleur: 'text-info-texte' },
  ];
  const total = totalJournee(objectifs ?? []);
  const suiviTotal = total ? suivre(total.cible, total.realise, fenetreJournee(date, shifts), maintenant) : null;

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <TitreModule titre="Planification" icone={<CalendarDays />} sousTitre={<>Objectifs de production par site et par shift, comparés aux voyages livrés et aux ressources disponibles.</>} />
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <input
            type="date"
            value={date}
            onChange={(e) => setDate(e.target.value)}
            className="rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm"
            aria-label="Date du plan"
          />
          {peutEcrire && (aucunSite ? (
            <button type="button" disabled className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white shadow disabled:opacity-50">
              <Plus className="h-4 w-4" /> Définir un objectif
            </button>
          ) : (
            <a href={ecrireRoute({ vue: VUE_PLANIFICATION, mode: 'nouveau', requete: { date, ...(siteId ? { site: siteId } : {}) } })} className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white shadow">
              <Plus className="h-4 w-4" /> Définir un objectif
            </a>
          ))}
        </div>
      </div>

      <nav className="flex flex-wrap gap-2" role="tablist" aria-label="Volets de la planification">
        {ONGLETS.map((o) => {
          const Icone = ICONES_ONGLET[o.id];
          return (
            <button
              key={o.id}
              type="button"
              role="tab"
              aria-selected={onglet === o.id}
              onClick={() => setOnglet(o.id)}
              className={`flex items-center gap-2 rounded-xl px-4 py-2 text-sm font-semibold shadow-sm transition ${onglet === o.id ? 'bg-action text-action-texte' : 'border border-bordure bg-surface text-texte hover:border-action/50'}`}
            >
              <Icone className="h-4 w-4" aria-hidden="true" />{o.libelle}
            </button>
          );
        })}
      </nav>

      <section className="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-4" aria-label="Synthèse de la journée">
        <CarteIndicateur libelle="Objectif de la journée" valeur={total ? formatNombre(total.cible) : null} unite="t" periode={dateFr(date)} teinte="orange" icone={<Target className="h-5 w-5" />}
          source="objectifs_production actifs (v_realisation_objectifs)" heure={heure} fiabilite={total ? 'valide' : undefined} libelleFiabilite="Planifié" detail={total ? undefined : 'Non défini'} />
        <CarteIndicateur libelle="Livré (réel)" valeur={total ? formatNombre(total.realise) : null} unite="t" periode={dateFr(date)} teinte="vert" icone={<Truck className="h-5 w-5" />}
          source="v_realisation_objectifs : voyages livrés partis du site (accepté, sinon reçu, sinon chargé)" heure={heure} fiabilite={total ? 'provisoire' : undefined} libelleFiabilite="Non rapproché" />
        <CarteIndicateur libelle="Réalisation du plan" valeur={suiviTotal ? `${Math.round(suiviTotal.pourcentage)}` : null} unite="%" periode={dateFr(date)} teinte="bleu"
          source="livré / objectif de la journée" heure={heure} fiabilite={suiviTotal ? 'calcule' : undefined} />
        <CarteIndicateur libelle="Prévision de fin de journée" valeur={suiviTotal?.prevision != null ? formatNombre(suiviTotal.prevision) : null} unite="t" periode={dateFr(date)} teinte="ambre"
          source="rythme constaté depuis le début de la fenêtre (plan.suivre)" heure={heure} fiabilite={suiviTotal?.prevision != null ? 'estime' : undefined} libelleFiabilite="Estimé" />
      </section>

      {aucunSite && <ReferentielVide>{SANS_SITE} Un objectif de production se définit par date, site de chargement et shift.</ReferentielVide>}
      {erreur && <p className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">{erreur}</p>}

      {onglet === 'simulation' && (
        <SimulationObjectifs
          date={date}
          objectifs={tries}
          libelle={libelleObjectif}
          peutEcrire={peutEcrire}
          onRetenir={(o, s) => naviguer(ecrireRoute({ vue: VUE_PLANIFICATION, mode: 'modifier', id: o.id, requete: requeteScenario(s) }))}
        />
      )}
      {onglet === 'registre' && <RegistreObjectifs nomSite={(id) => nomSite.get(id) ?? 'Site inconnu'} nomShift={(id) => (id ? shiftParId.get(id)?.display_name ?? 'Shift inconnu' : 'Journée')} />}
      {onglet === 'cloture' && <ClotureProduction date={date} siteId={siteId} sites={sites} peutEcrire={peutEcrire} />}
      {onglet === 'shifts' && (
        <ComparaisonShifts
          date={date}
          siteId={siteId}
          nomSite={(id) => nomSite.get(id) ?? 'Site inconnu'}
          nomShift={(id) => (id ? shiftParId.get(id)?.display_name ?? 'Shift inconnu' : 'Sans shift')}
        />
      )}

      {onglet === 'objectifs' && (<>
      {objectifs === null ? (
        <div className="flex h-32 items-center justify-center"><div className="h-8 w-8 animate-spin rounded-full border-4 border-action/30 border-t-orange-600" /></div>
      ) : tries.length === 0 ? (
        <Panneau>
          <SansDonnees
            message="Aucun objectif"
            detail={peutEcrire
              ? 'Aucun objectif de production pour cette date et ce périmètre. Définissez-en un pour suivre la réalisation.'
              : 'Aucun objectif de production pour cette date et ce périmètre.'}
          />
        </Panneau>
      ) : (<>
        <div className="grid grid-cols-1 gap-4 xl:grid-cols-12">
          <Panneau className="xl:col-span-4" icone={<PieChart />} titre="Répartition par poste">
            {parPoste.every((p) => p.livre <= 0) ? <SansDonnees message="Aucun tonnage livré" detail="La répartition apparaît dès qu'un voyage livré est rattaché à un objectif." /> : (
              <div className="flex flex-wrap items-center gap-4">
                <Donut total={Math.round(parPoste.reduce((t, p) => t + p.livre, 0))} libelleTotal="t livrées"
                  segments={parPoste.filter((p) => p.livre > 0).map((p, k) => ({ libelle: p.nom, valeur: p.livre, couleur: COULEURS_POSTE[k % COULEURS_POSTE.length] }))} />
                <ul className="min-w-36 flex-1 space-y-2 text-sm">
                  {parPoste.map((p, k) => <li key={p.id} className="flex items-start gap-2">
                    <span className="mt-1 h-3 w-3 shrink-0 rounded-full" style={{ backgroundColor: COULEURS_POSTE[k % COULEURS_POSTE.length] }} aria-hidden="true" />
                    <span><b>{p.nom}</b><span className="block text-texte-2">{formatNombre(p.livre)} t</span></span>
                  </li>)}
                </ul>
              </div>
            )}
          </Panneau>
          <Panneau className="xl:col-span-5" icone={<Truck />} titre="Ressources du site">
            <ul className="divide-y divide-bordure text-sm">
              {ressources.map((r) => <li key={r.libelle} className="flex items-center justify-between gap-3 py-2.5">
                <span className="inline-flex items-center gap-2 text-texte-2"><r.Icone className={`h-4 w-4 ${r.couleur}`} aria-hidden="true" />{r.libelle}</span>
                <b className="text-lg tabular-nums text-texte">{r.valeur}</b>
              </li>)}
            </ul>
            <p className="mt-2 text-xs text-texte-3">Source : vehicles (statut actuel, sites des objectifs du jour)</p>
          </Panneau>
          <Panneau className="xl:col-span-3" icone={<Zap />} titre="Actions rapides">
            <div className="grid grid-cols-2 gap-2">
              {peutEcrire && !aucunSite && <a href={ecrireRoute({ vue: VUE_PLANIFICATION, mode: 'nouveau', requete: { date, ...(siteId ? { site: siteId } : {}) } })} className={TUILE}><Target className="h-6 w-6 text-action" aria-hidden="true" />Définir un objectif</a>}
              <button type="button" onClick={() => setOnglet('simulation')} className={TUILE}><RefreshCw className="h-6 w-6 text-info-texte" aria-hidden="true" />Simuler un rattrapage</button>
              <button type="button" onClick={() => setOnglet('registre')} className={TUILE}><ListChecks className="h-6 w-6 text-attention-texte" aria-hidden="true" />Registre des objectifs</button>
              <button type="button" onClick={() => setOnglet('cloture')} className={TUILE}><ClipboardCheck className="h-6 w-6 text-controle-texte" aria-hidden="true" />Clôture et rapport</button>
            </div>
          </Panneau>
        </div>
        <Panneau icone={<CalendarDays />} titre="Plan de production du jour (par objectif)">
          <div className="overflow-x-auto"><table className={TABLEAU} aria-label="Plan de production du jour">
            <thead><tr>
              <th className={ENTETE_COLONNE}>Poste</th><th className={`${ENTETE_COLONNE} text-right`}>Objectif (t)</th><th className={`${ENTETE_COLONNE} text-right`}>Livré (t)</th>
              <th className={ENTETE_COLONNE}>Réalisation</th><th className={`${ENTETE_COLONNE} text-right`}>Voyages prévus</th><th className={`${ENTETE_COLONNE} text-right`}>Voyages livrés</th><th className={`${ENTETE_COLONNE} text-right`}>Écart (t)</th>
            </tr></thead>
            <tbody>
              {tries.map((o) => {
                const cible = Number(o.tonnes_cible); const livre = Number(o.tonnes_livrees);
                const taux = cible > 0 ? (livre / cible) * 100 : null; const ecart = livre - cible;
                return <tr key={o.id} className={LIGNE_TABLEAU}>
                  <td className={`${CELLULE} font-semibold`}><a href={routeDetail(VUE_PLANIFICATION, o.id)} className="hover:underline">{libelleObjectif(o)}</a></td>
                  <td className={`${CELLULE} text-right tabular-nums`}>{formatNombre(cible)}</td>
                  <td className={`${CELLULE} text-right tabular-nums`}>{formatNombre(livre)}</td>
                  <td className={CELLULE}>{taux === null ? '—' : <span className="flex items-center gap-2"><span className="h-2.5 w-20 overflow-hidden rounded-full bg-surface-2" aria-hidden="true"><span className="block h-full rounded-full bg-succes-point" style={{ width: `${Math.min(100, taux)}%` }} /></span><b className="text-xs">{Math.round(taux)} %</b></span>}</td>
                  <td className={`${CELLULE} text-right tabular-nums`}>{o.voyages_cible ?? '—'}</td>
                  <td className={`${CELLULE} text-right tabular-nums`}>{o.voyages_livres}</td>
                  <td className={`${CELLULE} text-right font-bold tabular-nums ${ecart >= 0 ? 'text-succes-texte' : 'text-danger-texte'}`}>{ecart > 0 ? '+' : ''}{formatNombre(ecart)}</td>
                </tr>;
              })}
            </tbody>
          </table></div>
        </Panneau>
        <h2 className="text-lg font-bold text-texte">Détail par objectif</h2>
        <div className="grid grid-cols-1 gap-4 xl:grid-cols-2">
          {tries.map((o) => (
            <CarteObjectif
              key={o.id}
              objectif={o}
              titre={libelleObjectif(o)}
              horaire={horaire(o)}
              suivi={suivre(Number(o.tonnes_cible), Number(o.tonnes_livrees), fenetreDe(o), maintenant)}
              stats={o.id in stats ? stats[o.id] : undefined}
              disponibles={disponibles(o.site_id)}
              peutEcrire={peutEcrire}
              liens={{ fiche: routeDetail(VUE_PLANIFICATION, o.id), historique: routeDetail(VUE_PLANIFICATION, o.id, 'historique'), reviser: routeModifier(VUE_PLANIFICATION, o.id), annuler: routeAction(VUE_PLANIFICATION, o.id, 'annuler') }}
              ventilation={
                <BlocVentilation
                  lignes={ventilations.filter((v) => v.objectif_id === o.id)}
                  erreur={erreurVentilations}
                  nomSite={(id) => nomSite.get(id) ?? 'Site inconnu'}
                  tonnesObjectif={Number(o.tonnes_cible)}
                  peutVentiler={peutEcrire}
                  lienVentiler={routeAction(VUE_PLANIFICATION, o.id, 'ventiler')}
                />
              }
            />
          ))}
        </div>
      </>)}
      <Provenance
        source="objectifs de production ; réalisation = voyages livrés (livré, accepté, clôturé, en litige) partis du site, tonnage accepté sinon reçu sinon chargé ; prévision au rythme constaté ; ressources : 14 jours précédents"
        heure={heure}
      />
      </>)}

    </div>
  );
};
