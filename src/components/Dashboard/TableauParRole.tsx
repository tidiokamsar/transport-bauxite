import { lazy, Suspense, useCallback, useEffect, useState } from 'react';
import { AlertTriangle, ArrowDownRight, ArrowUpRight, Download, Info, Minus, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { exportToCSV } from '../../lib/exports';
import { useSite } from '../../contexts/SiteContext';
import { Panneau, SansDonnees } from '../ui/Panneau';
import { TuileIndicateur } from '../ui/TuileIndicateur';
import { NIVEAUX_VERITE, type NiveauVerite } from '../ui/niveauxVerite';
import { Donut } from './Graphiques';
import { COULEURS_FLOTTE, STATUTS_FLOTTE } from '../Pilotage/pilotage';
import { classesBouton } from '../ui/classesBouton';
import { useAuth } from '../../contexts/AuthContext';
import { ecrireRoute, routeListe } from '../ui/routeur';
import { useFiltresTdb } from './useFiltresTdb';
import { FIABILITE } from '../Pilotage/pilotage';
import {
  alertesActionnables, cartesDuRole, dureeJours, heureCalcul, periodePrecedente,
  periodeRaccourci, RACCOURCIS, ROLES_METIERS, ROLES_TDB, roleUtiliseMetiers, texteValeur, type Carte, type IndicateurTdb, type RoleTdb,
} from './tableauRole';

// Tableaux de bord par role (D-223 proposee) : Direction generale,
// Exploitation, Chef de parc, Finances ; et par metier (D-251 proposee) :
// Dispatch, Production, Maintenance, Carburant, Pneumatiques, Stocks, Achats,
// HSE, Supervision. Indicateurs J1 et J2 de tableau_de_bord_indicateurs et,
// pour une vue metier, de tableau_de_bord_metiers (serveur), periode choisie et periode
// precedente de meme duree ; filtres periode, site, engin et role dans
// l'adresse (partageables, conserves au retour). Chaque carte porte sa
// periode, sa source, sa fiabilite, son niveau de verite et son heure de
// calcul ; une carte vide dit quoi saisir et ou.

const TendanceTonnage = lazy(() => import('./TendanceTonnage'));

const jourFr = (j: string) => j.split('-').reverse().join('/');

interface Lu { courants: IndicateurTdb[] | null; precedents: IndicateurTdb[] | null; erreur: string; cle: string; echec: boolean }

// Carte d'un indicateur : composant commun ui/CarteIndicateur (periode,
// source, niveau de verite, heure) ; le detail porte la fiabilite du
// serveur, la tendance, l'objectif, ce qu'il faut saisir et le lien.
const CarteKpi = ({ carte, periode }: { carte: Carte; periode: string }) => {
  const i = carte.indicateur;
  const valeur = texteValeur(i);
  const t = carte.tendance;
  const Fleche = !t || t.ecart === 0 ? Minus : t.ecart > 0 ? ArrowUpRight : ArrowDownRight;
  const teinteTendance = !t || t.favorable === null ? 'text-texte-2' : t.favorable ? 'text-succes-texte' : 'text-danger-texte';
  const fiab = i ? FIABILITE[i.fiabilite]?.texte ?? i.fiabilite : null;
  const verite = i?.verite ? NIVEAUX_VERITE[i.verite as NiveauVerite]?.libelle ?? i.verite : null;
  const horsDroits = i?.detail === 'Non visible avec vos droits de lecture';
  const lien = 'font-semibold text-lien underline underline-offset-2';
  const detail = valeur === null ? (
    <span className="mt-0.5 block space-y-0.5">
      <span className="block">{i?.detail ?? "Indicateur indisponible : le serveur ne l'a pas renvoyé."}</span>
      {!horsDroits && <span className="block"><span className="font-semibold">À saisir : </span>{carte.def.aSaisir}. <a href={routeListe(carte.def.vueSaisie)} className={lien}>Ouvrir l'écran de saisie</a></span>}
    </span>
  ) : (
    <span className="mt-0.5 block space-y-0.5">
      <span className="flex flex-wrap items-center gap-x-1.5">
        {t ? <span className={`inline-flex items-center gap-0.5 font-semibold ${teinteTendance}`}><Fleche className="h-3 w-3" aria-hidden="true" />{t.ecart > 0 ? '+' : ''}{t.ecart.toLocaleString('fr-FR')}{i?.unite ? ` ${i.unite}` : ''}{t.ecartPct === null ? '' : ` (${t.ecartPct > 0 ? '+' : ''}${t.ecartPct.toLocaleString('fr-FR')} %)`}</span>
          : <span>{carte.sansTendance}</span>}
      </span>
      {i?.detail && <span className="block">{i.detail}</span>}
      {carte.def.objectif && <span className="block">{carte.objectifPct === null ? 'Objectif : non défini ou sans données' : `Objectif atteint à ${carte.objectifPct.toLocaleString('fr-FR')} %`}</span>}
      <span className="block">{[verite, fiab].filter(Boolean).join(' · ')}</span>
      <span className="block truncate" title={i?.source ?? ''}>Source : {i?.source ?? '—'}</span>
      <span className="block">{i?.nature === 'instantane' ? 'À l’heure du calcul' : `Période : ${periode}`}{i ? ` · lu à ${new Date(i.calcule_le).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}` : ''}</span>
      <a href={routeListe(carte.def.vue)} className={lien}>Détail</a>
    </span>
  );
  return <TuileIndicateur testId={`carte-${carte.code}`} libelle={i?.libelle ?? carte.def.titre} valeur={valeur} detail={detail} />;
};

/** Situation operationnelle des engins (v_vehicules, hors reformes) : etat present, pas la periode. */
const SituationOperationnelle = ({ site, engin, relu }: { site: string; engin: string; relu: string | null }) => {
  const [flotte, setFlotte] = useState<string[] | null | undefined>(undefined);
  const [heure, setHeure] = useState<Date | null>(null);
  useEffect(() => {
    let actif = true;
    let q = supabase.from('v_vehicules').select('statut_operationnel', { count: 'exact' }).neq('statut_operationnel', 'reforme');
    if (site) q = q.eq('site_id', site);
    if (engin) q = q.eq('id', engin);
    q.then(({ data, error, count }) => {
      if (!actif) return;
      setFlotte(error || !data || count !== data.length ? null : data.map((e) => e.statut_operationnel as string));
      setHeure(new Date());
    });
    return () => { actif = false; };
  }, [site, engin, relu]);
  const total = flotte?.length ?? 0;
  return (
    <section aria-label="Situation opérationnelle" className="rounded-2xl border border-bordure bg-surface p-4 shadow-carte">
      <h3 className="mb-1 text-base font-bold text-texte">Situation opérationnelle</h3>
      <p className="mb-3 text-xs text-texte-3">État présent des engins, hors réformés</p>
      {flotte === undefined ? <div className="h-44 animate-pulse rounded-xl bg-surface-2" role="status" aria-label="Lecture en cours" />
        : !flotte || total === 0 ? <SansDonnees message="Sans données" detail="Aucun engin lisible dans le périmètre." /> : (
          <div className="flex flex-col items-center gap-3">
            <Donut total={total} libelleTotal="engins" segments={Object.keys(STATUTS_FLOTTE).map((k) => ({
              libelle: STATUTS_FLOTTE[k as keyof typeof STATUTS_FLOTTE], valeur: flotte.filter((c) => c === k).length, couleur: COULEURS_FLOTTE[k] }))} />
            <ul className="w-full space-y-1.5 text-sm">
              {Object.entries(STATUTS_FLOTTE).map(([k, libelle]) => {
                const n = flotte.filter((c) => c === k).length;
                return (
                  <li key={k} className="flex items-center justify-between gap-2">
                    <span className="inline-flex items-center gap-2 text-texte-2"><span className="h-2.5 w-2.5 rounded-full" style={{ backgroundColor: COULEURS_FLOTTE[k] }} aria-hidden="true" />{libelle}</span>
                    <b className="tabular-nums text-texte">{n} ({Math.round((n / total) * 1000) / 10} %)</b>
                  </li>
                );
              })}
            </ul>
          </div>
        )}
      <p className="mt-2 text-[11px] text-texte-3">Source : v_vehicules · état à {heure ? heure.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' }) : '—'}</p>
    </section>
  );
};

// Blocs de la tour de controle par vue : courbe de production pour les vues
// qui pilotent le tonnage, situation des engins pour celles qui pilotent le parc.
const AVEC_COURBE = new Set<RoleTdb>(['dg', 'exploitation', 'production']);
const AVEC_FLOTTE = new Set<RoleTdb>(['dg', 'exploitation', 'parc', 'dispatch', 'maintenance', 'supervision']);

// Acces par profil (decision du proprietaire, 2026-12-03) : un onglet du
// tableau de bord n'est visible que si le compte a le module associe (au
// moins un) ou exerce le role correspondant. La direction generale et la
// supervision sont en plus bornees a leurs roles.
const ACCES_ONGLET_TDB: Record<RoleTdb, { modules: string[]; roles?: string[] }> = {
  dg: { modules: [], roles: ['director', 'admin'] },
  exploitation: { modules: ['trips', 'planning'] },
  parc: { modules: ['vehicles'] },
  finances: { modules: ['invoices', 'costs'] },
  dispatch: { modules: ['trips'] },
  production: { modules: ['planning', 'trips'] },
  maintenance: { modules: ['maintenance'] },
  carburant: { modules: ['fuel'] },
  pneus: { modules: ['vehicles'] },
  stocks: { modules: ['stock'] },
  achats: { modules: ['purchases'] },
  hse: { modules: ['reports', 'trips'] },
  supervision: { modules: ['trips'], roles: ['operations_manager', 'admin', 'director'] },
};

export const TableauParRole = () => {
  const { hasPermission, profile } = useAuth();
  const { f, changer, aujourdhui } = useFiltresTdb();
  const { sites } = useSite();
  const [lu, setLu] = useState<Lu>({ courants: null, precedents: null, erreur: '', cle: '', echec: false });
  const [engins, setEngins] = useState<{ id: string; registration: string }[] | null>(null);

  const prec = periodePrecedente(f.debut, f.fin);
  const { debut, fin, site, engin } = f;
  // Vue par metier (D-251) : indicateurs de tableau_de_bord_metiers en plus de D-223.
  const metiers = roleUtiliseMetiers(f.role);
  const cle = `${debut}|${fin}|${site}|${engin}|${metiers}`;
  const charger = useCallback(async () => {
    const p = periodePrecedente(debut, fin);
    const args = (d: string, a: string) => ({ p_debut: d, p_fin: a, p_site: site || null, p_vehicule: engin || null });
    const sans = Promise.resolve({ data: [] as IndicateurTdb[], error: null });
    const [a, b, am, bm] = await Promise.all([
      supabase.rpc('tableau_de_bord_indicateurs', args(debut, fin)),
      supabase.rpc('tableau_de_bord_indicateurs', args(p.debut, p.fin)),
      metiers ? supabase.rpc('tableau_de_bord_metiers', args(debut, fin)) : sans,
      metiers ? supabase.rpc('tableau_de_bord_metiers', args(p.debut, p.fin)) : sans,
    ]);
    // Une lecture courante en echec : aucun chiffre ni aucune alerte affirmes (echec).
    const echec = !!a.error || !!am.error;
    setLu({
      courants: echec ? [] : ([...(a.data ?? []), ...(am.data ?? [])] as IndicateurTdb[]),
      precedents: b.error || bm.error ? null : ([...(b.data ?? []), ...(bm.data ?? [])] as IndicateurTdb[]),
      erreur: [a.error && `Indicateurs indisponibles : ${a.error.message}`, am.error && `Indicateurs métier indisponibles : ${am.error.message}`,
        (b.error || bm.error) && `Période précédente indisponible : ${(b.error ?? bm.error)?.message}`].filter(Boolean).join(' ; '),
      cle: `${debut}|${fin}|${site}|${engin}|${metiers}`,
      echec,
    });
  }, [debut, fin, site, engin, metiers]);
  useEffect(() => { charger(); }, [charger]);
  useEffect(() => {
    supabase.from('vehicles').select('id, registration').order('registration').limit(500)
      .then(({ data, error }) => setEngins(error ? [] : (data ?? []) as { id: string; registration: string }[]));
  }, []);

  const monRole = profile?.role ?? null;
  const ongletVisible = useCallback((id: RoleTdb) => {
    const a = ACCES_ONGLET_TDB[id];
    if (a.roles?.some((r) => r === monRole)) return true;
    return a.modules.some((m) => hasPermission(m, 'view'));
  }, [hasPermission, monRole]);
  const role = ROLES_TDB.find((r) => r.id === f.role && ongletVisible(r.id)) ?? ROLES_TDB.find((r) => ongletVisible(r.id)) ?? ROLES_TDB[0];
  const chargement = lu.cle !== cle;
  const cartes = lu.courants && !lu.echec ? cartesDuRole(f.role, lu.courants, lu.precedents) : [];
  const alertes = lu.courants && !lu.echec ? alertesActionnables(lu.courants, f.role) : [];
  const heure = lu.courants ? heureCalcul(lu.courants) : null;
  // Courbe : au moins sept jours, finissant a la fin de la periode choisie.
  const debutCourbe = dureeJours(f.debut, f.fin) >= 7 ? f.debut : (() => { const d = new Date(`${f.fin}T00:00:00Z`); d.setUTCDate(d.getUTCDate() - 6); return d.toISOString().slice(0, 10); })();
  const periode = f.debut === f.fin ? jourFr(f.debut) : `${jourFr(f.debut)} au ${jourFr(f.fin)}`;
  const objectif = lu.courants?.find((i) => i.code === 'objectif')?.valeur ?? null;
  const nomSite = f.site ? sites.find((s) => s.id === f.site)?.name ?? 'site filtré' : 'tous les sites visibles';
  const nomEngin = f.engin ? engins?.find((e) => e.id === f.engin)?.registration ?? 'engin filtré' : null;
  const exporter = () => exportToCSV(cartes.map((c) => ({
    role: role.libelle, indicateur: c.indicateur?.libelle ?? c.def.titre, valeur: c.indicateur?.valeur ?? 'Sans données', unite: c.indicateur?.unite ?? '',
    verite: c.indicateur?.verite ?? 'absent', fiabilite: c.indicateur ? FIABILITE[c.indicateur.fiabilite]?.texte ?? c.indicateur.fiabilite : 'Indisponible',
    periode_precedente: c.precedent?.valeur ?? 'Sans données', ecart: c.tendance?.ecart ?? '', detail: c.indicateur?.detail ?? '',
    source: c.indicateur?.source ?? '', periode: `${f.debut} au ${f.fin}`, calcule_le: c.indicateur?.calcule_le ?? '',
  })), `tableau_de_bord_${f.role}_${f.debut}_${f.fin}`);

  const champ = 'rounded-lg border border-bordure-forte bg-surface px-2 py-1.5 text-sm text-texte';
  return (
    <Panneau titre={`Tableau de bord : ${role.libelle}`} action={
      <div className="flex gap-2">
        <button type="button" onClick={charger} className={classesBouton('secondaire', 'sm')}><RefreshCw className="h-4 w-4" aria-hidden="true" /> Actualiser</button>
        <button type="button" onClick={exporter} disabled={!cartes.length} className={classesBouton('secondaire', 'sm')}><Download className="h-4 w-4" aria-hidden="true" /> Exporter</button>
      </div>
    }>
      <nav aria-label="Vue par rôle" className="mb-3 space-y-2">
        {[{ titre: 'Direction et fonctions', metier: false }, { titre: 'Métiers', metier: true }].map((g) => (
          <div key={g.titre} className="flex flex-wrap items-center gap-2">
            <span className="w-full text-xs font-semibold uppercase tracking-wide text-texte-3 sm:w-44">{g.titre}</span>
            {ROLES_TDB.filter((r) => ROLES_METIERS.has(r.id) === g.metier && ongletVisible(r.id)).map((r) => (
              <button key={r.id} type="button" aria-pressed={r.id === f.role} onClick={() => changer({ role: r.id })}
                className={classesBouton(r.id === f.role ? 'principal' : 'secondaire', 'sm')}>{r.libelle}</button>
            ))}
          </div>
        ))}
      </nav>
      <div className="mb-3 flex flex-wrap items-end gap-2 text-sm text-texte-2" role="group" aria-label="Filtres du tableau de bord">
        {RACCOURCIS.map((r) => {
          const p = periodeRaccourci(r.id, aujourdhui);
          const actif = p.debut === f.debut && p.fin === f.fin;
          return <button key={r.id} type="button" aria-pressed={actif} onClick={() => changer(p)} className={classesBouton(actif ? 'principal' : 'fantome', 'sm')}>{r.libelle}</button>;
        })}
        <label className="flex items-center gap-1">Du <input type="date" aria-label="Début de période" value={f.debut} max={f.fin} onChange={(e) => e.target.value && changer({ debut: e.target.value })} className={champ} /></label>
        <label className="flex items-center gap-1">au <input type="date" aria-label="Fin de période" value={f.fin} min={f.debut} onChange={(e) => e.target.value && changer({ fin: e.target.value })} className={champ} /></label>
        <select aria-label="Site" value={f.site} onChange={(e) => changer({ site: e.target.value })} className={champ}>
          <option value="">Tous les sites visibles</option>
          {sites.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
        </select>
        <select aria-label="Engin" value={f.engin} onChange={(e) => changer({ engin: e.target.value })} className={champ}>
          <option value="">Tous les engins</option>
          {(engins ?? []).map((e) => <option key={e.id} value={e.id}>{e.registration}</option>)}
        </select>
      </div>
      <p className="mb-3 text-xs text-texte-3">
        Période : {periode} ({dureeJours(f.debut, f.fin)} j) · comparée au {jourFr(prec.debut)}{prec.debut === prec.fin ? '' : ` au ${jourFr(prec.fin)}`} · {nomSite}{nomEngin ? ` · engin ${nomEngin}` : ''} ·
        Source : tableau_de_bord_indicateurs{metiers ? ' et tableau_de_bord_metiers' : ''} (serveur) · {heure ? `calculé le ${new Date(heure).toLocaleString('fr-FR')}` : chargement ? 'calcul en cours' : 'sans données'}
      </p>
      {f.engin && <p className="mb-3 text-xs text-attention-texte">Filtre engin : un indicateur sans dimension engin (facturation, relevé CBG, cycle) est rendu « sans données » avec son motif, jamais avec une valeur non filtrée.</p>}
      {lu.erreur && <p role="alert" className="mb-3 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">{lu.erreur}</p>}
      {sites.length === 0 && (
        <p role="status" className="mb-3 rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">
          Aucun site enregistré : les indicateurs se calculent sur les voyages, tickets et factures d'un site. <a href={routeListe('sites')} className="font-semibold underline">Créer le site</a>
        </p>
      )}

      {chargement && !lu.courants ? (
        <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4" aria-label="Chargement des indicateurs">
          {Array.from({ length: 8 }, (_, k) => <div key={k} className="h-40 animate-pulse rounded-xl bg-surface-2" />)}
        </div>
      ) : (
        <>
          <h3 className="mb-2 text-sm font-bold text-texte">Résumé exécutif</h3>
          <div className={`grid content-start gap-3 sm:grid-cols-2 lg:grid-cols-3 2xl:grid-cols-6 ${chargement ? 'opacity-60' : ''}`} aria-busy={chargement}>
            {lu.echec && (
              <div className="sm:col-span-2 lg:col-span-3 2xl:col-span-6">
                <SansDonnees message="Indicateurs indisponibles" detail="La lecture a échoué : aucun chiffre n'est affiché plutôt qu'un chiffre faux. Actualiser, ou voir le message ci-dessus." />
              </div>
            )}
            {cartes.map((c) => <CarteKpi key={`${c.def.code}-${c.code}`} carte={c} periode={periode} />)}
          </div>
          <div className="mt-4 grid gap-4 xl:grid-cols-3">
            {AVEC_COURBE.has(f.role) && (
            <section aria-label="Production journalière" className="rounded-2xl border border-bordure bg-surface p-4 shadow-carte xl:col-span-2">
              <h3 className="mb-1 text-base font-bold text-texte">Production journalière : objectif et réalisé</h3>
              <p className="mb-2 text-xs text-texte-3">Tonnage retenu et provisoire, jour par jour, du {jourFr(debutCourbe)} au {jourFr(f.fin)}
                {debutCourbe !== f.debut && ' (sept derniers jours ; objectif tracé seulement sur une période de sept jours ou plus)'}</p>
              <Suspense fallback={<div className="h-48 animate-pulse rounded-xl bg-surface-2" />}>
                <TendanceTonnage debut={debutCourbe} fin={f.fin} site={f.site} engin={f.engin}
                  objectifJour={objectif !== null && !f.engin && debutCourbe === f.debut ? objectif / dureeJours(f.debut, f.fin) : null} />
              </Suspense>
            </section>
            )}
            {AVEC_FLOTTE.has(f.role) && <SituationOperationnelle site={f.site} engin={f.engin} relu={heure} />}
          <section aria-label="Alertes à traiter" className={`rounded-2xl border border-bordure bg-surface p-4 shadow-carte ${AVEC_FLOTTE.has(f.role) && !AVEC_COURBE.has(f.role) ? 'xl:col-span-2' : AVEC_COURBE.has(f.role) && !AVEC_FLOTTE.has(f.role) ? 'xl:col-span-1' : 'xl:col-span-3'}`}>
            <h3 className="mb-3 flex items-center gap-2 text-base font-bold text-texte"><AlertTriangle className="h-5 w-5 text-action" aria-hidden="true" />Priorités de décision ({alertes.length})</h3>
            {lu.echec ? (
              <SansDonnees message="Alertes indisponibles" detail="La lecture des indicateurs a échoué : aucune alerte ne peut être affirmée ni exclue. Voir le message en tête du tableau." />
            ) : alertes.length === 0 ? (
              <SansDonnees message="Aucune alerte sur la période" detail={ROLES_METIERS.has(f.role)
                ? 'Les alertes de cette vue naissent de ses compteurs non nuls (voir les cartes) ; un compteur sans données ne déclenche aucune alerte.'
                : 'Les alertes naissent des compteurs non nuls : voyages sans ticket, écarts CBG, factures en retard, contrôles Neemba, immobilisations.'} />
            ) : (
              <ul className="grid gap-2 md:grid-cols-2">
                {alertes.map((a) => (
                  <li key={a.code} className="flex gap-2 rounded-lg bg-surface p-2 text-sm">
                    {a.gravite === 'info' ? <Info className="mt-0.5 h-4 w-4 shrink-0 text-info-texte" aria-hidden="true" />
                      : <AlertTriangle className={`mt-0.5 h-4 w-4 shrink-0 ${a.gravite === 'danger' ? 'text-danger-texte' : 'text-attention-texte'}`} aria-hidden="true" />}
                    <div className="min-w-0 flex-1">
                      <p className="text-texte">{a.message}</p>
                      <a href={a.requete ? ecrireRoute({ vue: a.vue, mode: 'liste', requete: a.requete }) : routeListe(a.vue)} className="text-xs font-semibold text-lien underline underline-offset-2">{a.action}</a>
                    </div>
                  </li>
                ))}
              </ul>
            )}
            <p className="mt-2 text-[11px] text-texte-3">Période : {periode} · source : tableau_de_bord_indicateurs{metiers ? ', tableau_de_bord_metiers' : ''}</p>
          </section>
          </div>
        </>
      )}
    </Panneau>
  );
};
