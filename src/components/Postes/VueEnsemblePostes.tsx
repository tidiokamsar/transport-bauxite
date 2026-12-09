import type { ReactNode } from 'react';
import {
  Activity, CalendarClock, ChevronRight, Clock, ExternalLink, FileText, Flag, MapPin, Moon, RefreshCw, Sun, Truck, Users, UserCheck, Zap,
} from 'lucide-react';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { TuileIndicateur } from '../ui/TuileIndicateur';
import { Donut } from '../Dashboard/Graphiques';
import { routeAction, routeDetail } from '../ui/routeur';
import { duree, estNuit, finPrevue, type ComptesPoste, type EvenementPoste, type ShiftPoste } from './horairesPoste';
import { LIBELLE_STATUT_POSTE, VUE_POSTES, actionPosteInterdite, posteExploitable, teintePoste, type ActionPoste, type Poste } from './postes';

// Vue d'ensemble des postes sur la maquette « Postes de travail » (D-286) :
// six tuiles, evolution jour/nuit, repartition par statut, evenements
// recents, detail du poste selectionne et ses actions. Toutes les valeurs
// viennent des tables postes, postes_equipe, postes_evenements, trips et
// work_shifts lues avec les droits du compte ; absentes = « Sans donnees ».

const COULEUR_CATEGORIE: Record<string, string> = {
  incident: 'bg-danger', securite: 'bg-danger', arret: 'bg-attention', retard: 'bg-attention', information: 'bg-succes',
};
const LIBELLE_CATEGORIE: Record<string, string> = {
  incident: 'Incident', securite: 'Sécurité', arret: 'Arrêt', retard: 'Retard', information: 'Information',
};

const COULEURS_STATUT: Record<string, string> = {
  planifie: 'rgb(var(--neutre-point))', ouvert: 'rgb(var(--succes-point))', en_cours: 'rgb(var(--info-point))',
  cloture: 'rgb(var(--attention-point))', valide: '#7c3aed', annule: 'rgb(var(--danger-point))',
};

const fmt = (d: Date | string) => new Date(d).toLocaleString('fr-FR', { day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit' });
const jourCourt = (d: string) => new Date(`${d}T00:00:00`).toLocaleDateString('fr-FR', { day: '2-digit', month: 'short' });

const ONGLETS_POSTES: { id: string; libelle: string; vers?: string; Icone: typeof MapPin }[] = [
  { id: 'ensemble', libelle: 'Vue d\'ensemble', Icone: Activity },
  { id: 'postes', libelle: 'Postes', Icone: MapPin },
  { id: 'equipes', libelle: 'Équipes & Affectations', vers: '#/drivers', Icone: Users },
  { id: 'evenements', libelle: 'Événements', vers: '#/evenements-terrain', Icone: Activity },
  { id: 'cycles', libelle: 'Cycles & Files d\'attente', vers: '#/cycles', Icone: RefreshCw },
  { id: 'historique', libelle: 'Historique & Clôtures', Icone: Clock },
  { id: 'rapports', libelle: 'Rapports', vers: '#/reports', Icone: FileText },
];

export const OngletsPostes = ({ actif, onChoisir }: { actif: string; onChoisir: (id: string) => void }) => (
  <nav aria-label="Vues des postes" className="flex flex-wrap gap-2">
    {ONGLETS_POSTES.map((o) => {
      const classe = `inline-flex items-center gap-2 rounded-xl px-4 py-2 text-sm font-semibold shadow-sm transition ${o.id === actif ? 'bg-action text-action-texte' : 'border border-bordure bg-surface text-texte-2 hover:bg-surface-2'}`;
      return o.vers
        ? <a key={o.id} href={o.vers} className={classe}><o.Icone className="h-4 w-4" aria-hidden="true" />{o.libelle}</a>
        : <button key={o.id} type="button" aria-pressed={o.id === actif} onClick={() => onChoisir(o.id)} className={classe}><o.Icone className="h-4 w-4" aria-hidden="true" />{o.libelle}</button>;
    })}
  </nav>
);

const Ligne = ({ Icone, libelle, children }: { Icone: typeof MapPin; libelle: string; children: ReactNode }) => (
  <div className="flex items-center gap-2 py-1 text-sm"><Icone className="h-4 w-4 shrink-0 text-texte-3" aria-hidden="true" /><span className="text-texte-2">{libelle} :</span><span className="font-semibold text-texte">{children}</span></div>
);

/** Barres empilees jour / nuit des postes ouverts par jour (7 derniers jours ayant des postes). */
const EvolutionPostes = ({ jours }: { jours: { date: string; jour: number; nuit: number }[] }) => {
  const max = Math.max(1, ...jours.map((j) => j.jour + j.nuit));
  return (
    <div>
      <div className="mb-2 flex justify-end gap-4 text-xs text-texte-2">
        <span className="flex items-center gap-1"><span className="h-2.5 w-2.5 rounded-full bg-[#2563eb]" />Jour</span>
        <span className="flex items-center gap-1"><span className="h-2.5 w-2.5 rounded-full bg-[#8b5cf6]" />Nuit</span>
      </div>
      <div className="flex h-36 items-end gap-3 border-b border-bordure px-1">
        {jours.map((j) => (
          <div key={j.date} className="flex flex-1 flex-col items-center gap-1" title={`${jourCourt(j.date)} : ${j.jour} jour, ${j.nuit} nuit`}>
            <div className="flex w-full max-w-9 flex-col-reverse overflow-hidden rounded-t-md" style={{ height: `${((j.jour + j.nuit) / max) * 128}px` }}>
              <div className="bg-[#2563eb]" style={{ height: `${(j.jour / Math.max(1, j.jour + j.nuit)) * 100}%` }} />
              <div className="bg-[#8b5cf6]" style={{ height: `${(j.nuit / Math.max(1, j.jour + j.nuit)) * 100}%` }} />
            </div>
          </div>
        ))}
      </div>
      <div className="mt-1 flex gap-3 px-1">{jours.map((j) => <span key={j.date} className="flex-1 text-center text-[11px] text-texte-3">{jourCourt(j.date)}</span>)}</div>
    </div>
  );
};

const ACTIONS: { action: ActionPoste; libelle: string; Icone: typeof MapPin }[] = [
  { action: 'affecter', libelle: 'Gérer l\'équipe', Icone: Users },
  { action: 'pointer', libelle: 'Pointer les présences', Icone: UserCheck },
  { action: 'consigner', libelle: 'Enregistrer un événement', Icone: Activity },
  { action: 'cloturer', libelle: 'Clôturer le poste', Icone: Flag },
];

export const VueEnsemblePostes = ({
  postes, shifts, nomSite, comptes, evenements, chauffeursActifs, cyclesEnCours, poste, onChoisirPoste, droits,
}: {
  postes: Poste[];
  shifts: Map<string, ShiftPoste>;
  nomSite: Map<string, string>;
  comptes: Map<string, ComptesPoste> | null;
  evenements: EvenementPoste[] | null;
  chauffeursActifs: number | null;
  cyclesEnCours: number | null | undefined;
  poste: Poste | undefined;
  onChoisirPoste: (id: string) => void;
  droits: { exploiter: boolean; valider: boolean };
}) => {
  const actifs = postes.filter((p) => posteExploitable(p.statut));
  const sommeActifs = (k: 'chauffeurs' | 'engins') => (comptes === null ? null : actifs.reduce((a, p) => a + (comptes.get(p.id)?.[k] ?? 0), 0));
  const affectes = sommeActifs('chauffeurs');
  const engins = sommeActifs('engins');
  const idsActifs = new Set(actifs.map((p) => p.id));
  const incidents = evenements === null ? null : evenements.filter((e) => idsActifs.has(e.poste_id) && (e.categorie === 'incident' || e.categorie === 'securite')).length;
  const occupation = affectes === null || !chauffeursActifs ? null : `${Math.round((affectes / chauffeursActifs) * 100)} %`;

  const parJour = new Map<string, { jour: number; nuit: number }>();
  for (const p of postes) {
    const e = parJour.get(p.date_poste) ?? { jour: 0, nuit: 0 };
    if (estNuit(shifts.get(p.shift_id))) e.nuit += 1; else e.jour += 1;
    parJour.set(p.date_poste, e);
  }
  const jours = [...parJour].sort(([a], [b]) => a.localeCompare(b)).slice(-7).map(([date, v]) => ({ date, ...v }));

  const segments = Object.entries(LIBELLE_STATUT_POSTE).map(([statut, libelle]) => ({
    libelle, valeur: postes.filter((p) => p.statut === statut).length, couleur: COULEURS_STATUT[statut] ?? 'rgb(var(--neutre-point))',
  }));

  const shift = poste ? shifts.get(poste.shift_id) : undefined;
  const fin = poste ? finPrevue(poste, shift) : null;
  const c = poste ? comptes?.get(poste.id) : undefined;

  return (
    <div className="space-y-4">
      <section aria-label="Indicateurs des postes" className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-6">
          <TuileIndicateur libelle="Postes actifs" valeur={actifs.length} teinte="bleu" />
          <TuileIndicateur libelle="Chauffeurs affectés" valeur={affectes === null ? null : chauffeursActifs ? `${affectes} / ${chauffeursActifs}` : affectes} teinte="vert" vers="#/drivers" />
          <TuileIndicateur libelle="Engins en poste" valeur={engins} teinte="violet" vers="#/vehicles" />
          <TuileIndicateur libelle="Cycles en cours" valeur={cyclesEnCours} teinte="orange" vers="#/cycles" />
          <TuileIndicateur libelle="Taux d'occupation" valeur={occupation} detail="chauffeurs affectés / actifs" teinte="bleu" />
          <TuileIndicateur libelle="Incidents sur poste" valeur={incidents} detail="postes actifs" teinte="rouge" />
      </section>
    <div className="grid gap-4 2xl:grid-cols-[1fr_320px]">
      <div className="min-w-0 space-y-4">
        <div className="grid gap-4 lg:grid-cols-3">
          <Panneau titre="Évolution des postes actifs" icone={<CalendarClock />}>
            {jours.length ? <EvolutionPostes jours={jours} /> : <SansDonnees message="Données insuffisantes" />}
          </Panneau>
          <Panneau titre="Répartition des postes par statut">
            <div className="flex flex-col items-center gap-4">
              <Donut segments={segments} total={postes.length} libelleTotal="postes" />
              <ul className="w-full space-y-1.5 text-sm">
                {segments.filter((s) => s.valeur > 0 || ['ouvert', 'en_cours', 'cloture'].some((k) => LIBELLE_STATUT_POSTE[k as keyof typeof LIBELLE_STATUT_POSTE] === s.libelle)).map((s) => (
                  <li key={s.libelle} className="flex items-center gap-2"><span className="h-2.5 w-2.5 rounded-full" style={{ background: s.couleur }} />
                    <span className="flex-1 text-texte-2">{s.libelle}</span>
                    <span className="font-semibold tabular-nums text-texte">{s.valeur} ({postes.length ? Math.round((s.valeur / postes.length) * 1000) / 10 : 0} %)</span></li>
                ))}
              </ul>
            </div>
          </Panneau>
          <Panneau titre="Événements récents" icone={<Clock />} action={<a href="#/evenements-terrain" className="text-sm font-semibold text-lien">Voir tout</a>}>
            {evenements === null ? <SansDonnees message="Événements indisponibles" />
              : evenements.length === 0 ? <SansDonnees message="Aucun événement récent" />
                : (
                  <ol className="space-y-2.5">
                    {evenements.slice(0, 5).map((e) => (
                      <li key={e.id} className="flex items-start gap-3 text-sm">
                        <time dateTime={e.survenu_le} className="w-11 shrink-0 tabular-nums text-texte-3">{new Date(e.survenu_le).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}</time>
                        <span className={`mt-1.5 h-2.5 w-2.5 shrink-0 rounded-full ${COULEUR_CATEGORIE[e.categorie] ?? 'bg-texte-3'}`} aria-hidden="true" />
                        <a href={routeDetail(VUE_POSTES, e.poste_id)} className="min-w-0 text-texte-2 hover:text-action"><b className="text-texte">{LIBELLE_CATEGORIE[e.categorie] ?? e.categorie}</b> : {e.description}</a>
                      </li>
                    ))}
                  </ol>
                )}
          </Panneau>
        </div>
      </div>

      <aside className="space-y-4" aria-label="Poste sélectionné">
        <Panneau titre="Détail du poste sélectionné" icone={<Users />}>
          {!poste ? <SansDonnees message="Aucun poste" /> : (
            <>
              <label className="mb-2 block text-sm"><span className="sr-only">Poste</span>
                <select className="block w-full rounded-lg border border-bordure bg-surface p-2 text-sm" value={poste.id} onChange={(e) => onChoisirPoste(e.target.value)}>
                  {postes.map((p) => <option key={p.id} value={p.id}>{nomSite.get(p.site_id) ?? 'Site'} · {shifts.get(p.shift_id)?.libelle ?? 'Shift'} · {jourCourt(p.date_poste)}</option>)}
                </select>
              </label>
              <div className="mb-2 flex items-center justify-between gap-2">
                <span className="font-bold text-texte">{nomSite.get(poste.site_id) ?? 'Site'} ({estNuit(shift) ? 'Nuit' : 'Jour'})</span>
                <Puce teinte={teintePoste(poste.statut)}>{LIBELLE_STATUT_POSTE[poste.statut] ?? poste.statut}</Puce>
              </div>
              <Ligne Icone={MapPin} libelle="Site">{nomSite.get(poste.site_id) ?? 'inconnu'}</Ligne>
              <Ligne Icone={CalendarClock} libelle="Ouverture">{fmt(poste.ouvert_le)}</Ligne>
              <Ligne Icone={Clock} libelle="Fin prévue">{fin ? fmt(fin) : 'sans données'}</Ligne>
              <Ligne Icone={Clock} libelle="Durée">{duree(poste.ouvert_le, fin) ?? 'sans données'}</Ligne>
              <Ligne Icone={Users} libelle="Équipe">{c ? `${c.chauffeurs} chauffeur(s)` : 'sans données'}</Ligne>
              <Ligne Icone={Truck} libelle="Engins">{c ? c.engins : 'sans données'}</Ligne>
              <Ligne Icone={RefreshCw} libelle="Cycles réalisés">{c?.cycles ?? 'sans données'}</Ligne>
              <a href={routeDetail(VUE_POSTES, poste.id)} className="mt-3 flex items-center justify-center gap-2 rounded-xl border border-bordure px-3 py-2 text-sm font-semibold text-texte-2 hover:bg-surface-2"><ExternalLink className="h-4 w-4" aria-hidden="true" />Voir la fiche du poste</a>
            </>
          )}
        </Panneau>
        {poste && (
          <Panneau titre="Actions rapides" icone={<Zap />}>
            <ul className="space-y-2">
              {ACTIONS.map((a) => {
                const refus = actionPosteInterdite(a.action, poste.statut, droits);
                return (
                  <li key={a.action}>
                    {refus
                      ? <span title={refus} className="flex items-center gap-2 rounded-xl border border-bordure px-3 py-2 text-sm text-texte-3"><a.Icone className="h-4 w-4" aria-hidden="true" />{a.libelle}</span>
                      : <a href={routeAction(VUE_POSTES, poste.id, a.action)} className="flex items-center gap-2 rounded-xl border border-bordure px-3 py-2 text-sm font-semibold text-texte-2 hover:border-action/50"><a.Icone className="h-4 w-4 text-action" aria-hidden="true" /><span className="flex-1">{a.libelle}</span><ChevronRight className="h-4 w-4 text-texte-3" aria-hidden="true" /></a>}
                  </li>
                );
              })}
            </ul>
          </Panneau>
        )}
      </aside>
    </div>
    </div>
  );
};

export const BadgeShift = ({ s }: { s?: ShiftPoste }) => (
  estNuit(s)
    ? <span className="inline-flex items-center gap-1 rounded-full bg-[#ede9fe] px-2 py-0.5 text-xs font-semibold text-[#5b21b6]"><Moon className="h-3 w-3" aria-hidden="true" />{s?.libelle ?? 'Nuit'}</span>
    : <span className="inline-flex items-center gap-1 rounded-full bg-attention-doux px-2 py-0.5 text-xs font-semibold text-attention-texte"><Sun className="h-3 w-3" aria-hidden="true" />{s?.libelle ?? 'Jour'}</span>
);
