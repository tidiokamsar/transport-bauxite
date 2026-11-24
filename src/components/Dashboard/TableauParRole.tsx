import { lazy, Suspense, useCallback, useEffect, useState } from 'react';
import { AlertTriangle, ArrowDownRight, ArrowRight, ArrowUpRight, Download, Info, Minus, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { exportToCSV } from '../../lib/exports';
import { useSite } from '../../contexts/SiteContext';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { BadgeVerite } from '../ui/Verite';
import { classesBouton } from '../ui/classesBouton';
import { routeListe } from '../ui/routeur';
import { useFiltresTdb } from './useFiltresTdb';
import { FIABILITE } from '../Pilotage/pilotage';
import {
  alertesActionnables, cartesDuRole, dureeJours, heureCalcul, periodePrecedente,
  periodeRaccourci, RACCOURCIS, ROLES_TDB, texteValeur, type Carte, type IndicateurTdb,
} from './tableauRole';

// Tableaux de bord par role (D-223 proposee) : Direction generale,
// Exploitation, Chef de parc, Finances. Indicateurs J1 et J2 de
// tableau_de_bord_indicateurs (serveur), periode choisie et periode
// precedente de meme duree ; filtres periode, site, engin et role dans
// l'adresse (partageables, conserves au retour). Chaque carte porte sa
// periode, sa source, sa fiabilite, son niveau de verite et son heure de
// calcul ; une carte vide dit quoi saisir et ou.

const TendanceTonnage = lazy(() => import('./TendanceTonnage'));

const jourFr = (j: string) => j.split('-').reverse().join('/');
const heureFr = (iso: string) => new Date(iso).toLocaleString('fr-FR', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' });

interface Lu { courants: IndicateurTdb[] | null; precedents: IndicateurTdb[] | null; erreur: string; cle: string; echec: boolean }

const CarteKpi = ({ carte, periode }: { carte: Carte; periode: string }) => {
  const i = carte.indicateur;
  const valeur = texteValeur(i);
  const t = carte.tendance;
  const Fleche = !t || t.ecart === 0 ? Minus : t.ecart > 0 ? ArrowUpRight : ArrowDownRight;
  const teinteTendance = !t || t.favorable === null ? 'text-texte-2' : t.favorable ? 'text-succes-texte' : 'text-danger-texte';
  return (
    <article className="flex min-w-0 flex-col rounded-xl border border-bordure bg-surface p-4" data-testid={`carte-${carte.code}`}>
      <header className="flex items-start justify-between gap-2">
        <h3 className="text-sm font-semibold text-texte-2">{i?.libelle ?? carte.def.titre}</h3>
        {i && <Puce teinte={FIABILITE[i.fiabilite]?.teinte ?? 'gris'}>{FIABILITE[i.fiabilite]?.texte ?? i.fiabilite}</Puce>}
      </header>
      {valeur === null ? (
        <div className="mt-2 flex-1">
          <BadgeVerite niveau="absent" />
          <p className="mt-2 text-xs text-texte-2">{i?.detail ?? 'Indicateur indisponible : le serveur ne l\'a pas renvoyé.'}</p>
          {i?.detail !== 'Non visible avec vos droits de lecture' && (
            <p className="mt-2 text-xs text-texte-3">
              <span className="font-semibold text-texte-2">À saisir : </span>{carte.def.aSaisir}.{' '}
              <a href={routeListe(carte.def.vueSaisie)} className="font-semibold text-lien underline underline-offset-2">Ouvrir l'écran de saisie</a>
            </p>
          )}
        </div>
      ) : (
        <div className="mt-1 flex-1">
          <p className="flex flex-wrap items-center gap-2">
            <span className="text-2xl font-black tabular-nums text-texte">{valeur}</span>
            {i && <BadgeVerite niveau={i.verite} />}
          </p>
          {i?.detail && <p className="mt-1 text-xs text-texte-2">{i.detail}</p>}
          <p className={`mt-2 flex items-center gap-1 text-xs font-semibold ${teinteTendance}`}>
            <Fleche className="h-3.5 w-3.5" aria-hidden="true" />
            {t
              ? <>{t.ecart > 0 ? '+' : ''}{t.ecart.toLocaleString('fr-FR')}{i?.unite ? ` ${i.unite}` : ''}{t.ecartPct === null ? '' : ` (${t.ecartPct > 0 ? '+' : ''}${t.ecartPct.toLocaleString('fr-FR')} %)`}
                <span className="font-normal text-texte-3"> vs période précédente</span></>
              : <span className="font-normal text-texte-3">{carte.sansTendance}</span>}
          </p>
          {carte.def.objectif && (
            <p className="mt-1 text-xs text-texte-2">
              {carte.objectifPct === null ? 'Objectif : non défini ou sans données' : <>Objectif atteint à <b className="text-texte">{carte.objectifPct.toLocaleString('fr-FR')} %</b></>}
            </p>
          )}
        </div>
      )}
      <footer className="mt-3 border-t border-bordure pt-2 text-[11px] leading-snug text-texte-3">
        <p>{i?.nature === 'instantane' ? 'À l\'heure du calcul' : `Période : ${periode}`} · calculé {i ? heureFr(i.calcule_le) : '—'}</p>
        <p className="truncate" title={i?.source}>Source : {i?.source ?? 'tableau_de_bord_indicateurs'}</p>
        <a href={routeListe(carte.def.vue)} className="mt-1 inline-flex items-center gap-1 font-semibold text-lien">Détail <ArrowRight className="h-3 w-3" aria-hidden="true" /></a>
      </footer>
    </article>
  );
};

export const TableauParRole = () => {
  const { f, changer, aujourdhui } = useFiltresTdb();
  const { sites } = useSite();
  const [lu, setLu] = useState<Lu>({ courants: null, precedents: null, erreur: '', cle: '', echec: false });
  const [engins, setEngins] = useState<{ id: string; registration: string }[] | null>(null);

  const prec = periodePrecedente(f.debut, f.fin);
  const { debut, fin, site, engin } = f;
  const cle = `${debut}|${fin}|${site}|${engin}`;
  const charger = useCallback(async () => {
    const p = periodePrecedente(debut, fin);
    const args = (d: string, a: string) => ({ p_debut: d, p_fin: a, p_site: site || null, p_vehicule: engin || null });
    const [a, b] = await Promise.all([
      supabase.rpc('tableau_de_bord_indicateurs', args(debut, fin)),
      supabase.rpc('tableau_de_bord_indicateurs', args(p.debut, p.fin)),
    ]);
    setLu({
      courants: a.error ? [] : ((a.data ?? []) as IndicateurTdb[]),
      precedents: b.error ? null : ((b.data ?? []) as IndicateurTdb[]),
      erreur: [a.error && `Indicateurs indisponibles : ${a.error.message}`, b.error && `Période précédente indisponible : ${b.error.message}`].filter(Boolean).join(' ; '),
      cle: `${debut}|${fin}|${site}|${engin}`,
      echec: !!a.error,
    });
  }, [debut, fin, site, engin]);
  useEffect(() => { charger(); }, [charger]);
  useEffect(() => {
    supabase.from('vehicles').select('id, registration').order('registration').limit(500)
      .then(({ data, error }) => setEngins(error ? [] : (data ?? []) as { id: string; registration: string }[]));
  }, []);

  const role = ROLES_TDB.find((r) => r.id === f.role) ?? ROLES_TDB[0];
  const chargement = lu.cle !== cle;
  const cartes = lu.courants && !lu.echec ? cartesDuRole(f.role, lu.courants, lu.precedents) : [];
  const alertes = lu.courants && !lu.echec ? alertesActionnables(lu.courants) : [];
  const heure = lu.courants ? heureCalcul(lu.courants) : null;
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
      <nav aria-label="Vue par rôle" className="mb-3 flex flex-wrap gap-2">
        {ROLES_TDB.map((r) => (
          <button key={r.id} type="button" aria-pressed={r.id === f.role} onClick={() => changer({ role: r.id })}
            className={classesBouton(r.id === f.role ? 'principal' : 'secondaire', 'sm')}>{r.libelle}</button>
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
        Source : tableau_de_bord_indicateurs (serveur) · {heure ? `calculé le ${new Date(heure).toLocaleString('fr-FR')}` : chargement ? 'calcul en cours' : 'sans données'}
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
        <div className="grid gap-4 2xl:grid-cols-[1fr_320px]">
          <div className={`grid content-start gap-3 sm:grid-cols-2 xl:grid-cols-3 ${chargement ? 'opacity-60' : ''}`} aria-busy={chargement}>
            {lu.echec && (
              <div className="sm:col-span-2 xl:col-span-3">
                <SansDonnees message="Indicateurs indisponibles" detail="La lecture a échoué : aucun chiffre n'est affiché plutôt qu'un chiffre faux. Actualiser, ou voir le message ci-dessus." />
              </div>
            )}
            {cartes.map((c) => <CarteKpi key={`${c.def.code}-${c.code}`} carte={c} periode={periode} />)}
          </div>
          <section aria-label="Alertes à traiter" className="rounded-xl border border-bordure bg-surface-2/50 p-3">
            <h3 className="mb-2 text-sm font-bold text-texte">À traiter ({alertes.length})</h3>
            {lu.echec ? (
              <SansDonnees message="Alertes indisponibles" detail="La lecture des indicateurs a échoué : aucune alerte ne peut être affirmée ni exclue. Voir le message en tête du tableau." />
            ) : alertes.length === 0 ? (
              <SansDonnees message="Aucune alerte sur la période" detail="Les alertes naissent des compteurs non nuls : voyages sans ticket, écarts CBG, factures en retard, contrôles Neemba, immobilisations." />
            ) : (
              <ul className="space-y-2">
                {alertes.map((a) => (
                  <li key={a.code} className="flex gap-2 rounded-lg bg-surface p-2 text-sm">
                    {a.gravite === 'info' ? <Info className="mt-0.5 h-4 w-4 shrink-0 text-info-texte" aria-hidden="true" />
                      : <AlertTriangle className={`mt-0.5 h-4 w-4 shrink-0 ${a.gravite === 'danger' ? 'text-danger-texte' : 'text-attention-texte'}`} aria-hidden="true" />}
                    <div className="min-w-0 flex-1">
                      <p className="text-texte">{a.message}</p>
                      <a href={routeListe(a.vue)} className="text-xs font-semibold text-lien underline underline-offset-2">{a.action}</a>
                    </div>
                  </li>
                ))}
              </ul>
            )}
            <p className="mt-2 text-[11px] text-texte-3">Période : {periode} · source : tableau_de_bord_indicateurs</p>
          </section>
        </div>
      )}

      {(f.role === 'dg' || f.role === 'exploitation') && dureeJours(f.debut, f.fin) > 1 && (
        <div className="mt-4">
          <h3 className="mb-2 text-sm font-bold text-texte">Tonnage jour par jour : retenu et provisoire</h3>
          <Suspense fallback={<div className="h-48 animate-pulse rounded-xl bg-surface-2" />}>
            <TendanceTonnage debut={f.debut} fin={f.fin} site={f.site} engin={f.engin}
              objectifJour={objectif !== null && !f.engin ? objectif / dureeJours(f.debut, f.fin) : null} />
          </Suspense>
        </div>
      )}
    </Panneau>
  );
};
