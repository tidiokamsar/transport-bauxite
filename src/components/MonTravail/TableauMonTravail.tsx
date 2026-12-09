import { Suspense, lazy, useEffect, useMemo, useState, type ReactNode } from 'react';
import {
  AlertTriangle, ArrowRight, Boxes, ChevronRight, ClipboardCheck, ClipboardList, Clock, Fuel, Gauge, Map as IconeCarte,
  Mountain, RefreshCw, ShieldAlert, Truck, Wrench, Zap, type LucideIcon,
} from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useSite } from '../../contexts/SiteContext';
import { TuileIndicateur } from '../ui/TuileIndicateur';
import { Panneau, Provenance, SansDonnees } from '../ui/Panneau';
import { Anneau } from '../Dashboard/Graphiques';
import { formatNombre } from '../Dashboard/indicateurs';
import { libelleEtat } from '../Trips/etapesTablette';
import { compter, type Compte } from './compteurs';
import { ETATS_ROTATION_EN_COURS, jourLocal } from './espaces';
import type { PositionAffichee } from '../Dashboard/CarteFlotte';
import { libelleAge, lienAction, teinteAge, type ElementValidation } from '../Notifications/validations';

const CarteFlotte = lazy(() => import('../Dashboard/CarteFlotte').then((m) => ({ default: m.CarteFlotte })));

// Maquette « Mon travail » (D-286) : tuiles du jour, taches prioritaires,
// suivi de la flotte, alertes et actions rapides, performance du jour, chiffres
// cles du shift, dernieres operations. Chaque valeur est lue en base avec les
// droits du compte ; absente ou illisible, elle s'affiche « Sans donnees ».
// Les pourcentages ne sont calcules que si numerateur et denominateur existent.

interface IndicateurDispatch { code: string; valeur: number | null }
interface Alerte { id: string; title: string; message: string | null; severity: string | null; created_at: string }
interface Operation { id: string; trip_id: string; etat_apres: string; survenu_le: string }
interface PositionLue { vehicle_id: string; immatriculation: string | null; latitude: number | null; longitude: number | null; capture_le: string | null; vitesse_kmh: number | null; fraicheur: string | null }

const COULEUR_RECENTE = '#ea580c';
const COULEUR_ANCIENNE = '#a8a29e';

const pct = (n: number | null | undefined, d: number | null | undefined): number | null =>
  n === null || n === undefined || !d ? null : (n / d) * 100;

const heureCourte = (iso: string) => new Date(iso).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' });

const ACTIONS: { libelle: string; vers: string; Icone: LucideIcon }[] = [
  { libelle: 'Nouveau dispatch', vers: '#/dispatch', Icone: Truck },
  { libelle: 'Saisir une fiche', vers: '#/saisies-rapides', Icone: ClipboardList },
  { libelle: 'Enregistrer carburant', vers: '#/saisie-plein', Icone: Fuel },
  { libelle: 'Déclarer incident', vers: '#/incidents', Icone: ShieldAlert },
  { libelle: 'Signaler une panne', vers: '#/saisie-panne', Icone: Wrench },
  { libelle: 'Consulter la flotte', vers: '#/vehicles', Icone: Boxes },
];

const EnTeteCarte = ({ Icone, titre, action }: { Icone: LucideIcon; titre: ReactNode; action?: ReactNode }) => (
  <header className="mb-3 flex items-center justify-between gap-2">
    <h2 className="flex items-center gap-2 text-base font-bold text-texte"><Icone className="h-5 w-5 text-action" aria-hidden="true" />{titre}</h2>
    {action}
  </header>
);

const ToutVoir = ({ vers }: { vers: string }) => (
  <a href={vers} className="inline-flex items-center gap-1 text-sm font-semibold text-texte-2 hover:text-action">Tout voir <ArrowRight className="h-4 w-4" aria-hidden="true" /></a>
);

export const TableauMonTravail = ({ validations, erreurValidations, voitAlertes }: {
  validations: ElementValidation[] | null;
  erreurValidations: string;
  voitAlertes: boolean;
}) => {
  const { siteId } = useSite();
  const [comptes, setComptes] = useState<Record<string, Compte>>({});
  const [dispatch, setDispatch] = useState<Map<string, number | null> | null | undefined>(undefined);
  const [km, setKm] = useState<number | null | undefined>(undefined);
  const [alertes, setAlertes] = useState<Alerte[] | null>(null);
  const [operations, setOperations] = useState<(Operation & { reference: string | null })[] | null>(null);
  const [positions, setPositions] = useState<PositionAffichee[] | null>(null);
  const [heure, setHeure] = useState<Date | null>(null);

  useEffect(() => {
    let actif = true;
    const jour = jourLocal();
    void (async () => {
      const [postes, rotations, etapes, alertesN, rD, rPos] = await Promise.all([
        compter({ table: 'postes', libelle: 'postes', filtres: [{ op: 'aujourdhui', col: 'date_poste' }, { op: 'in', col: 'statut', val: ['ouvert', 'en_cours'] }], colonneSite: 'site_id' }, siteId),
        compter({ table: 'trips', libelle: 'rotations', filtres: [{ op: 'in', col: 'etat', val: ETATS_ROTATION_EN_COURS }] }),
        compter({ table: 'v_etapes_voyage_a_confirmer', libelle: 'étapes', filtres: [] }),
        compter({ table: 'alerts', libelle: 'alertes', filtres: [{ op: 'in', col: 'status', val: ['active', 'acknowledged'] }] }),
        supabase.rpc('indicateurs_dispatch', { p_date: jour, p_site_id: siteId || null, p_shift_id: null }),
        supabase.from('v_dernieres_positions').select('vehicle_id, immatriculation, latitude, longitude, capture_le, vitesse_kmh, fraicheur'),
      ]);
      if (!actif) return;
      setComptes({ postes, rotations, etapes, alertes: alertesN });
      setDispatch(rD.error || !Array.isArray(rD.data) ? null
        : new Map((rD.data as IndicateurDispatch[]).map((i) => [i.code, i.valeur === null ? null : Number(i.valeur)])));
      const pos: PositionAffichee[] = [];
      for (const p of (rPos.error ? [] : (rPos.data ?? [])) as PositionLue[]) {
        if (p.latitude === null || p.longitude === null || !p.capture_le) continue;
        const ancienne = p.fraicheur !== 'recente';
        pos.push({ vehiculeId: p.vehicle_id, immatriculation: p.immatriculation ?? 'Véhicule', latitude: Number(p.latitude), longitude: Number(p.longitude),
          horodatage: p.capture_le, vitesse: p.vitesse_kmh, ancienne, couleur: ancienne ? COULEUR_ANCIENNE : COULEUR_RECENTE });
      }
      setPositions(pos);

      if (actif) setHeure(new Date());
    })().catch(() => { if (actif) { setDispatch(null); setPositions([]); } });

    // Kilometrage du jour : distances validees (charge + retour) des voyages du jour, derniere version par voyage.
    void (async () => {
      const t = await supabase.from('trips').select('id, reference').eq('planned_date', jour).limit(2000);
      const ids = (t.data ?? []).map((x: { id: string }) => x.id);
      if (!actif) return;
      if (t.error || ids.length === 0) setKm(null);
      else {
        const d = await supabase.from('v_distances_voyage').select('trip_id, version, validee_charge_km, validee_retour_km').in('trip_id', ids);
        if (d.error) setKm(null);
        else {
          const derniere = new Map<string, { version: number; total: number | null }>();
          for (const l of (d.data ?? []) as { trip_id: string; version: number; validee_charge_km: number | null; validee_retour_km: number | null }[]) {
            const total = l.validee_charge_km === null && l.validee_retour_km === null ? null : Number(l.validee_charge_km ?? 0) + Number(l.validee_retour_km ?? 0);
            const deja = derniere.get(l.trip_id);
            if (!deja || l.version > deja.version) derniere.set(l.trip_id, { version: l.version, total });
          }
          const valeurs = [...derniere.values()].map((v) => v.total).filter((v): v is number => v !== null);
          if (actif) setKm(valeurs.length ? valeurs.reduce((a, b) => a + b, 0) : null);
        }
      }
    })().catch(() => { if (actif) setKm(null); });

    void (async () => {
      const ev = await supabase.from('trip_events').select('id, trip_id, etat_apres, survenu_le').order('survenu_le', { ascending: false }).limit(5);
      if (!actif) return;
      if (ev.error) setOperations([]);
      else {
        const lignes = (ev.data ?? []) as Operation[];
        const tripIds = [...new Set(lignes.map((l) => l.trip_id))];
        const r = tripIds.length ? await supabase.from('trips').select('id, reference').in('id', tripIds) : { data: [], error: null };
        const refs = new Map(((r.data ?? []) as { id: string; reference: string | null }[]).map((x) => [x.id, x.reference]));
        if (actif) setOperations(lignes.map((l) => ({ ...l, reference: refs.get(l.trip_id) ?? null })));
      }
    })().catch(() => { if (actif) setOperations([]); });

    void (async () => {
      if (voitAlertes) {
        const a = await supabase.from('alerts').select('id, title, message, severity, created_at').in('status', ['active', 'acknowledged'])
          .order('created_at', { ascending: false }).limit(3);
        if (actif) setAlertes(a.error ? [] : (a.data ?? []) as Alerte[]);
      } else setAlertes([]);
    })().catch(() => { if (actif) setAlertes([]); });
    return () => { actif = false; };
  }, [siteId, voitAlertes]);

  const v = (code: string): number | null | undefined => (dispatch === undefined ? undefined : dispatch?.get(code) ?? null);
  const n = (c?: Compte): number | null | undefined => (c === undefined ? undefined : c.n);
  const planifies = v('voyages_planifies');
  const termines = v('voyages_termines');
  const tonnes = v('tonnes_transportees');
  const tonnesPlan = v('tonnes_planifiees');
  const dispo = v('camions_disponibles');
  const mission = v('camions_en_mission');
  const immob = v('camions_immobilises');
  const flotte = dispo === undefined ? undefined : dispo === null || mission === null || immob === null ? null : (dispo ?? 0) + (mission ?? 0) + (immob ?? 0);

  const performance = [
    { libelle: 'Disponibilité flotte', p: pct(dispo === undefined ? null : (dispo ?? 0) + (mission ?? 0), flotte ?? null) },
    { libelle: 'Taux de rotation', p: pct(termines, planifies) },
    { libelle: 'Productivité (tonnage)', p: pct(tonnes, tonnesPlan) },
    { libelle: 'Respect du plan', p: pct((termines ?? 0) + (v('voyages_en_cours') ?? 0), planifies) },
  ];

  const taches = useMemo(() => [...(validations ?? [])].sort((a, b) => (b.age_heures ?? -1) - (a.age_heures ?? -1)).slice(0, 4), [validations]);

  return (
    <div className="space-y-5">
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3 2xl:grid-cols-6">
        <TuileIndicateur libelle="Poste du jour" valeur={n(comptes.postes)} detail="postes ouverts ou en cours" teinte="bleu" vers="#/postes" />
        <TuileIndicateur libelle="Rotations en cours" valeur={n(comptes.rotations)} detail={planifies ? `sur ${formatNombre(planifies)} prévues` : undefined} teinte="vert" vers="#/trips" />
        <TuileIndicateur libelle="Étapes à confirmer" valeur={n(comptes.etapes)} teinte="orange" vers="#/trips" />
        <TuileIndicateur libelle="Blocages / Alertes" valeur={n(comptes.alertes)} teinte="rouge" vers="#/alerts" />
        <TuileIndicateur libelle="Kilométrage (jour)" valeur={km === undefined ? undefined : km === null ? null : formatNombre(Math.round(km))} unite="km" detail="distances validées" teinte="bleu" vers="#/kilometrage" />
        <TuileIndicateur libelle="Tonnage (jour)" valeur={tonnes === undefined ? undefined : tonnes === null ? null : formatNombre(tonnes, 1)} unite="t" detail="tickets CBG saisis" teinte="violet" vers="#/tickets-cbg" />
      </div>

      <div className="grid gap-5 xl:grid-cols-[1fr_1.3fr_1fr]">
        <Panneau>
          <EnTeteCarte Icone={ClipboardCheck} titre={`Mes tâches prioritaires (${validations?.length ?? 0})`} action={<ToutVoir vers="#/mes-validations" />} />
          {erreurValidations && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">{erreurValidations}</p>}
          {validations === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p>
            : taches.length === 0 ? <SansDonnees message="Rien n'attend votre décision" />
              : (
                <ul className="divide-y divide-bordure">
                  {taches.map((e, i) => {
                    const lien = lienAction(e) ?? `#/${e.ecran}`;
                    const urgent = (e.age_heures ?? 0) > 48;
                    return (
                      <li key={`${e.objet}-${e.objet_id ?? e.reference}-${i}`}>
                        <a href={lien} className="flex items-center gap-3 py-2.5 hover:bg-surface-2">
                          <span className={`flex h-9 w-9 shrink-0 items-center justify-center rounded-lg ${urgent ? 'bg-danger-doux text-danger-texte' : 'bg-action-doux text-action'}`} aria-hidden="true">
                            {urgent ? <AlertTriangle className="h-4 w-4" /> : <ClipboardList className="h-4 w-4" />}
                          </span>
                          <span className="min-w-0 flex-1">
                            <span className="block truncate text-sm font-semibold text-texte">{e.objet}{e.reference ? ` · ${e.reference}` : ''}</span>
                            <span className="block truncate text-xs text-texte-3">{e.categorie}</span>
                          </span>
                          <span className={`shrink-0 rounded-full px-2 py-0.5 text-xs font-semibold ${teinteAge(e.age_heures) === 'rouge' ? 'bg-danger-doux text-danger-texte' : 'bg-attention-doux text-attention-texte'}`}>{urgent ? 'Urgent' : libelleAge(e.age_heures)}</span>
                          <ChevronRight className="h-4 w-4 shrink-0 text-texte-3" aria-hidden="true" />
                        </a>
                      </li>
                    );
                  })}
                </ul>
              )}
        </Panneau>

        <Panneau>
          <EnTeteCarte Icone={IconeCarte} titre="Suivi de la flotte" action={<a href="#/gps-tracking" className="inline-flex items-center gap-1 rounded-lg border border-bordure px-2 py-1 text-xs font-semibold text-texte-2 hover:bg-surface-2">Vue carte <ArrowRight className="h-3 w-3" aria-hidden="true" /></a>} />
          <div className="relative h-72 overflow-hidden rounded-xl">
            <Suspense fallback={<div className="h-full animate-pulse rounded-xl bg-surface-2" />}>
              <CarteFlotte positions={positions ?? []} />
            </Suspense>
            {positions !== null && positions.length === 0 && (
              <p className="pointer-events-none absolute inset-x-3 bottom-3 z-[400] rounded-lg bg-surface/90 px-3 py-2 text-center text-sm text-texte-2 shadow">Sans données : aucune position visible avec vos droits</p>
            )}
          </div>
          <Provenance source="v_dernieres_positions (heure de capture ; une position ancienne est grisée, jamais présentée comme en direct)" heure={heure} />
        </Panneau>

        <div className="space-y-5">
          <Panneau>
            <EnTeteCarte Icone={AlertTriangle} titre={`Alertes et blocages (${comptes.alertes?.n ?? 0})`} action={voitAlertes && <ToutVoir vers="#/alerts" />} />
            {alertes === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p>
              : alertes.length === 0 ? <SansDonnees message="Aucune alerte active" />
                : (
                  <ul className="space-y-2">
                    {alertes.map((a) => {
                      const grave = a.severity === 'critical' || a.severity === 'high';
                      return (
                        <li key={a.id} className={`rounded-xl border-l-4 p-2.5 ${grave ? 'border-danger bg-danger-doux' : 'border-attention bg-attention-doux'}`}>
                          <p className="text-sm font-semibold text-texte">{a.title}</p>
                          <p className="text-xs text-texte-2">{a.message ? `${a.message} · ` : ''}{new Date(a.created_at).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' })}</p>
                        </li>
                      );
                    })}
                  </ul>
                )}
          </Panneau>
          <Panneau>
            <EnTeteCarte Icone={Zap} titre="Actions rapides" />
            <div className="grid grid-cols-3 gap-2">
              {ACTIONS.map((a) => (
                <a key={a.libelle} href={a.vers} className="flex flex-col items-center gap-1.5 rounded-xl border border-bordure bg-surface p-2.5 text-center text-xs font-semibold text-texte-2 shadow-sm hover:border-action/50">
                  <a.Icone className="h-5 w-5 text-action" aria-hidden="true" />{a.libelle}
                </a>
              ))}
            </div>
          </Panneau>
        </div>
      </div>

      <div className="grid gap-5 xl:grid-cols-3">
        <Panneau>
          <EnTeteCarte Icone={Gauge} titre="Performance du jour" />
          <div className="grid grid-cols-2 gap-4 sm:grid-cols-4">
            {performance.map((p) => (
              <div key={p.libelle} className="flex flex-col items-center gap-2 text-center">
                {dispatch === undefined ? <div className="h-20 w-20 animate-pulse rounded-full bg-surface-2" /> : <Anneau pourcentage={p.p} legende={p.p === null ? 'sans données' : ''} />}
                <span className="text-xs font-medium text-texte-2">{p.libelle}</span>
              </div>
            ))}
          </div>
          <Provenance source="indicateurs_dispatch du jour (plan du shift, voyages, tickets CBG, état des camions)" heure={heure} />
        </Panneau>

        <Panneau>
          <EnTeteCarte Icone={Mountain} titre="Chiffres clés du shift" />
          <dl className="divide-y divide-bordure text-sm">
            {[
              { Icone: RefreshCw, libelle: 'Rotations réalisées', valeur: termines === undefined ? undefined : termines === null ? null : planifies ? `${formatNombre(termines)} / ${formatNombre(planifies)}` : formatNombre(termines) },
              { Icone: Mountain, libelle: 'Tonnage transporté', valeur: tonnes === undefined ? undefined : tonnes === null ? null : `${formatNombre(tonnes, 1)} t` },
              { Icone: Gauge, libelle: 'Distance parcourue', valeur: km === undefined ? undefined : km === null ? null : `${formatNombre(Math.round(km))} km` },
              { Icone: Clock, libelle: 'Temps moyen de cycle', valeur: v('cycle_moyen') === undefined ? undefined : v('cycle_moyen') === null ? null : `${formatNombre(v('cycle_moyen') as number)} min` },
            ].map((l) => (
              <div key={l.libelle} className="flex items-center gap-3 py-2.5">
                <l.Icone className="h-4 w-4 text-texte-3" aria-hidden="true" />
                <dt className="flex-1 text-texte-2">{l.libelle}</dt>
                <dd className="font-bold tabular-nums text-texte">{l.valeur === undefined ? '…' : l.valeur === null ? <span className="font-semibold text-texte-3">Sans données</span> : l.valeur}</dd>
              </div>
            ))}
          </dl>
        </Panneau>

        <Panneau>
          <EnTeteCarte Icone={Clock} titre="Dernières opérations" action={<ToutVoir vers="#/trips" />} />
          {operations === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p>
            : operations.length === 0 ? <SansDonnees message="Aucune opération enregistrée" />
              : (
                <ol className="space-y-2.5 text-sm">
                  {operations.map((o) => (
                    <li key={o.id} className="flex items-start gap-3">
                      <span className="w-11 shrink-0 tabular-nums text-texte-3">{heureCourte(o.survenu_le)}</span>
                      <span className="mt-1.5 h-2.5 w-2.5 shrink-0 rounded-full bg-action" aria-hidden="true" />
                      <span className="min-w-0 text-texte-2"><b className="text-texte">{o.reference ?? 'Voyage'}</b> : {libelleEtat(o.etat_apres)}</span>
                    </li>
                  ))}
                </ol>
              )}
          <Provenance source="trip_events (journal immuable des voyages), 5 plus récents" heure={heure} />
        </Panneau>
      </div>
    </div>
  );
};
