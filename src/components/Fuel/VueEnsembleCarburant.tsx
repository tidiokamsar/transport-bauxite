import { useEffect, useMemo, useState, type ReactNode } from 'react';
import {
  AlertTriangle, ArrowDownRight, ArrowRight, ArrowUpRight, ClipboardCheck, Clock3, Fuel, Gauge, Layers, ListChecks, Printer, ScanLine, Truck, Wallet, Zap,
} from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { formatNombre } from '../Dashboard/indicateurs';
import { Panneau, Provenance, SansDonnees } from '../ui/Panneau';
import { TuileIndicateur } from '../ui/TuileIndicateur';
import { Jauge } from '../ui/Jauge';
import { ecrireRoute } from '../ui/routeur';
import { routeImpressionFicheCarburant, routeSaisieFiche } from '../Fiches/socle/socle';
import { VUE_PLEINS } from './carburant';
import type { Plein } from './PagesPlein';
import type { Stock } from './stocks';

// Vue d'ensemble du carburant (maquette « Carburant, distribution aux
// engins », D-286), pour un jour choisi. Tout vient des donnees
// enregistrees : pleins (fuel_transactions et fiche d'origine), stockages
// (v_stocks_carburant), mouvements valides (mouvements_carburant),
// controles (anomalies_carburant), livraisons CBG (prix et devise). Les
// litres valides et les autres ne sont jamais additionnes ; une valeur sans
// source est « Sans donnees ». Aucun cout n'est libelle dans une devise que
// le plein ne porte pas.

interface Anomalie { type: string; vehicle_id: string | null; jour: string | null; reference: string | null; litres: number | null; detail: string }
interface Livraison { volume_litres: number; prix_litre: number; devise: string | null }
interface PointSerie { jour: string; valides: number; autres: number; engins: number }
interface Mouvement { stockage_id: string; variation: number; date_mouvement: string }
export interface OriginePlein { numero: string | null; heure: string | null }

const LIBELLE_ANOMALIE: Record<string, string> = {
  pleins_meme_jour: 'Plusieurs pleins le même jour',
  plein_sans_activite: 'Plein sans activité',
  plein_sans_engin: 'Plein sans engin',
  surconsommation: 'Surconsommation',
};

const iso = (d: Date) => d.toISOString().slice(0, 10);
const decaler = (jour: string, n: number) => { const d = new Date(`${jour}T00:00:00Z`); d.setUTCDate(d.getUTCDate() + n); return iso(d); };
const jourCourt = (j: string) => new Date(`${j}T00:00:00`).toLocaleDateString('fr-FR', { day: '2-digit', month: 'short' });
const heureDe = (iso8601: string | null) => (iso8601 ? new Date(iso8601).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' }) : null);
const estValide = (etat: string | null | undefined) => etat === 'validee' || etat === 'archivee';

const Tendance = ({ pct, inverse = false }: { pct: number | null; inverse?: boolean }) => {
  if (pct === null) return null;
  const hausse = pct > 0;
  const bon = inverse ? !hausse : hausse;
  const Fleche = hausse ? ArrowUpRight : ArrowDownRight;
  return <span className={`ml-1 inline-flex items-center text-xs font-semibold ${bon ? 'text-succes-texte' : 'text-danger-texte'}`}><Fleche className="h-3.5 w-3.5" aria-hidden="true" />{hausse ? '+' : ''}{formatNombre(pct, 1)} %</span>;
};

const Ligne = ({ icone, libelle, valeur }: { icone: ReactNode; libelle: string; valeur: ReactNode | null }) => (
  <div className="flex items-center justify-between gap-2 py-2 text-sm">
    <dt className="flex items-center gap-2 text-texte-2"><span className="text-texte-3" aria-hidden="true">{icone}</span>{libelle}</dt>
    <dd className={valeur === null ? 'text-texte-3' : 'font-bold tabular-nums text-texte'}>{valeur ?? 'Sans données'}</dd>
  </div>
);

export const VueEnsembleCarburant = ({ jour, pleins, nature, engins, chauffeurs, origine, siteId, heure }: {
  jour: string;
  pleins: Plein[] | null;
  nature: (p: Plein) => string;
  engins: Map<string, string>;
  chauffeurs: Map<string, string>;
  origine: (p: Plein) => OriginePlein | null;
  siteId: string | null;
  heure: Date | null;
}) => {
  const [stocks, setStocks] = useState<Stock[] | null | undefined>(undefined);
  const [anomalies, setAnomalies] = useState<Anomalie[] | null | undefined>(undefined);
  const [livraisons, setLivraisons] = useState<Livraison[] | null | undefined>(undefined);
  const [serie, setSerie] = useState<PointSerie[] | null | undefined>(undefined);
  const [mouvements, setMouvements] = useState<Mouvement[] | null | undefined>(undefined);
  const [parc, setParc] = useState<number | null | undefined>(undefined);

  useEffect(() => {
    let actif = true;
    const mois = jour.slice(0, 7);
    const [a, m] = mois.split('-').map(Number);
    const du = `${mois}-01`;
    const au = `${mois}-${String(new Date(a, m, 0).getDate()).padStart(2, '0')}`;
    setStocks(undefined); setAnomalies(undefined); setLivraisons(undefined); setSerie(undefined); setMouvements(undefined); setParc(undefined);
    let qs = supabase.from('v_stocks_carburant').select('*');
    if (siteId) qs = qs.eq('site_id', siteId);
    qs.then(({ data, error }) => { if (actif) setStocks(error ? null : (data ?? []) as Stock[]); });
    supabase.rpc('anomalies_carburant', { p_du: du, p_au: au, p_seuil_pct: null })
      .then(({ data, error }) => { if (actif) setAnomalies(error ? null : (data ?? []) as Anomalie[]); });
    let ql = supabase.from('livraisons_carburant_cbg').select('volume_litres, prix_litre, devise').gte('date_livraison', du).lte('date_livraison', au);
    if (siteId) ql = ql.eq('site_id', siteId);
    ql.then(({ data, error }) => { if (actif) setLivraisons(error ? null : (data ?? []) as Livraison[]); });
    // Mouvements valides depuis le debut du jour choisi : stock de debut et de fin de journee.
    supabase.from('mouvements_carburant').select('stockage_id, variation, date_mouvement').eq('statut', 'valide')
      .gte('date_mouvement', `${jour}T00:00:00Z`).limit(10000)
      .then(({ data, error }) => { if (actif) setMouvements(error ? null : (data ?? []) as Mouvement[]); });
    // Serie sur sept jours : chaque plein est classe par sa fiche d'origine
    // (validee ou non) ; les deux natures sont empilees, jamais additionnees.
    const debut = decaler(jour, -6);
    let qp = supabase.from('fuel_transactions').select('id, transaction_date, volume_liters, vehicle_id')
      .eq('transaction_type', 'refuel').gte('transaction_date', debut).lte('transaction_date', jour).limit(5000);
    if (siteId) qp = qp.eq('site_id', siteId);
    Promise.all([qp, supabase.from('fiches_carburant_lignes').select('fuel_transaction_id, fiches_terrain(etat)')
      .not('fuel_transaction_id', 'is', null).gte('distribue_le', `${debut}T00:00:00Z`).lte('distribue_le', `${jour}T23:59:59Z`).limit(5000)])
      .then(([r, o]) => {
        if (!actif) return;
        if (r.error || o.error) { setSerie(null); return; }
        const etat = new Map(((o.data ?? []) as unknown as { fuel_transaction_id: string; fiches_terrain: { etat: string } | null }[])
          .map((x) => [x.fuel_transaction_id, x.fiches_terrain?.etat ?? null]));
        const parJour = new Map<string, { valides: number; autres: number; vehicules: Set<string> }>();
        for (const x of (r.data ?? []) as { id: string; transaction_date: string; volume_liters: number; vehicle_id: string | null }[]) {
          const v = parJour.get(x.transaction_date) ?? { valides: 0, autres: 0, vehicules: new Set<string>() };
          if (estValide(etat.get(x.id))) { v.valides += Number(x.volume_liters); if (x.vehicle_id) v.vehicules.add(x.vehicle_id); } else v.autres += Number(x.volume_liters);
          parJour.set(x.transaction_date, v);
        }
        setSerie(Array.from({ length: 7 }, (_, i) => {
          const j = decaler(debut, i); const v = parJour.get(j);
          return { jour: j, valides: v?.valides ?? 0, autres: v?.autres ?? 0, engins: v?.vehicules.size ?? 0 };
        }));
      });
    let qv = supabase.from('v_vehicules').select('id', { count: 'exact', head: true }).neq('statut_operationnel', 'reforme');
    if (siteId) qv = qv.eq('site_id', siteId);
    qv.then(({ count, error }) => { if (actif) setParc(error ? null : count ?? null); });
    return () => { actif = false; };
  }, [jour, siteId, heure]);

  const duJour = useMemo(() => (pleins ?? []).filter((p) => p.transaction_date === jour), [pleins, jour]);
  const distribJour = useMemo(() => duJour.filter((p) => p.transaction_type === 'refuel')
    .sort((a, b) => (origine(a)?.heure ?? a.created_at ?? '').localeCompare(origine(b)?.heure ?? b.created_at ?? '')), [duJour, origine]);
  const validesJour = useMemo(() => distribJour.filter((p) => nature(p) === 'fiche_validee'), [distribJour, nature]);
  const litresValides = validesJour.reduce((s, p) => s + Number(p.volume_liters), 0);
  const litresAutres = distribJour.filter((p) => nature(p) !== 'fiche_validee').reduce((s, p) => s + Number(p.volume_liters), 0);
  const enginsServis = new Set(distribJour.map((p) => p.vehicle_id).filter(Boolean)).size;
  const enginsValides = new Set(validesJour.map((p) => p.vehicle_id).filter(Boolean)).size;
  const consoMoyenne = enginsValides > 0 ? litresValides / enginsValides : null;
  const coutJour = distribJour.length > 0 && distribJour.every((p) => p.total_cost !== null)
    ? distribJour.reduce((s, p) => s + Number(p.total_cost), 0) : null;

  const pVeille = serie?.find((p) => p.jour === decaler(jour, -1)) ?? null;
  const ecartLitres = pVeille && pVeille.valides > 0 ? ((litresValides - pVeille.valides) / pVeille.valides) * 100 : null;
  const consoVeille = pVeille && pVeille.engins > 0 ? pVeille.valides / pVeille.engins : null;
  const ecartConso = consoMoyenne !== null && consoVeille !== null && consoVeille > 0 ? ((consoMoyenne - consoVeille) / consoVeille) * 100 : null;
  const moyenneJour = serie && serie.length ? serie.reduce((s, p) => s + p.valides, 0) / serie.length : null;

  const actifs = (stocks ?? []).filter((s) => s.actif);
  const comptes = actifs.filter((s) => s.solde_litres !== null);
  const sansInventaire = actifs.length - comptes.length;
  const stockTotal = comptes.length ? comptes.reduce((s, x) => s + Number(x.solde_litres), 0) : null;
  const enAttente = actifs.reduce((s, x) => s + Number(x.mouvements_en_attente ?? 0), 0);
  const autonomie = stockTotal !== null && moyenneJour ? stockTotal / moyenneJour : null;
  const idsComptes = new Set(comptes.map((s) => s.id));
  const finJour = `${decaler(jour, 1)}T00:00:00`;
  const apres = (mouvements ?? []).filter((m) => idsComptes.has(m.stockage_id) && m.date_mouvement >= finJour).reduce((s, m) => s + Number(m.variation), 0);
  const variationJour = (mouvements ?? []).filter((m) => idsComptes.has(m.stockage_id) && m.date_mouvement < finJour).reduce((s, m) => s + Number(m.variation), 0);
  const stockFin = stockTotal === null || !mouvements ? null : stockTotal - apres;
  const stockDebut = stockFin === null ? null : stockFin - variationJour;

  const devises = new Set((livraisons ?? []).map((l) => l.devise ?? 'inconnue'));
  const devise = devises.size === 1 ? [...devises][0] : null;
  const volumeLivre = (livraisons ?? []).reduce((s, l) => s + Number(l.volume_litres), 0);
  const prixMoyen = livraisons && devise && devise !== 'inconnue' && volumeLivre > 0
    ? (livraisons ?? []).reduce((s, l) => s + Number(l.prix_litre) * Number(l.volume_litres), 0) / volumeLivre : null;

  const derniers = useMemo(() => [...(pleins ?? [])].filter((p) => p.transaction_date <= jour)
    .sort((a, b) => (b.created_at ?? b.transaction_date).localeCompare(a.created_at ?? a.transaction_date)).slice(0, 5), [pleins, jour]);
  const maxSerie = Math.max(1, ...(serie ?? []).map((p) => p.valides + p.autres));
  const enLecture = pleins === null;
  const libelleJour = new Date(`${jour}T00:00:00`).toLocaleDateString('fr-FR');
  const lu = heure ? ` · lu à ${heure.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}` : '';
  const pied = (texte: ReactNode, source: string, fiab: string) => (
    <span className="block space-y-0.5"><span className="block">{texte}</span><span className="block text-[11px] text-texte-3">{fiab} · {source}{lu}</span></span>
  );
  const tout = (vers: string) => <a href={vers} className="inline-flex items-center gap-1 text-sm font-semibold text-lien hover:underline">Tout voir <ArrowRight className="h-4 w-4" /></a>;
  const versListe = ecrireRoute({ vue: VUE_PLEINS, mode: 'liste', requete: { onglet: 'distributions' } });

  return (
    <div className="space-y-4">
      <section className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3 2xl:grid-cols-6" aria-label="Indicateurs du carburant">
        <TuileIndicateur libelle="Litres distribués (jour)" teinte="bleu" icone={<Fuel className="h-5 w-5" />}
          valeur={enLecture ? undefined : <>{formatNombre(litresValides)} L<Tendance pct={ecartLitres} /></>}
          detail={pied(litresAutres > 0 ? `${formatNombre(litresAutres)} L non validés, hors total` : `Validés le ${libelleJour}`, 'fiches FC', 'Validé')} />
        <TuileIndicateur libelle="Engins servis" teinte="violet" icone={<Truck className="h-5 w-5" />}
          valeur={enLecture || parc === undefined ? undefined : parc ? `${enginsServis} / ${parc}` : String(enginsServis)}
          detail={pied(parc ? `${Math.round((enginsServis / parc) * 100)} % du parc` : 'Parc non lisible', 'pleins, v_vehicules', 'Déclaré')} />
        <TuileIndicateur libelle="Stock en cuve" teinte="ambre" icone={<Layers className="h-5 w-5" />}
          valeur={stocks === undefined ? undefined : stockTotal === null ? null : `${formatNombre(stockTotal)} L`}
          detail={pied(stocks === null ? 'Stockages illisibles' : autonomie !== null ? `Autonomie ≈ ${formatNombre(autonomie, 1)} jours` : sansInventaire > 0 ? `${sansInventaire} stockage(s) sans inventaire d'ouverture` : 'Autonomie : sans consommation mesurée', 'v_stocks_carburant', 'Mouvements validés')} />
        <TuileIndicateur libelle="Consommation moyenne" teinte="vert" icone={<Gauge className="h-5 w-5" />}
          valeur={enLecture ? undefined : consoMoyenne === null ? null : <>{formatNombre(consoMoyenne, 1)} L / engin<Tendance pct={ecartConso} inverse /></>}
          detail={pied(ecartConso === null ? 'Sans comparaison avec la veille' : 'Par rapport à la veille', 'pleins validés', 'Validé')} />
        <TuileIndicateur libelle="Écarts à traiter" teinte="rouge" icone={<AlertTriangle className="h-5 w-5" />}
          valeur={anomalies === undefined ? undefined : anomalies === null ? null : String(anomalies.length)}
          detail={pied('Pleins à examiner sur le mois', 'anomalies_carburant', 'Règles explicites')} vers="#/fuel-anomalies" />
        <TuileIndicateur libelle="Prix moyen livré (mois)" teinte="violet" icone={<Wallet className="h-5 w-5" />}
          valeur={livraisons === undefined ? undefined : prixMoyen === null ? null : `${formatNombre(prixMoyen, 2)} ${devise} / L`}
          detail={pied(livraisons && devises.size > 1 ? 'Plusieurs devises : pas de moyenne' : 'Pondéré par les volumes livrés', 'livraisons CBG', 'Saisi au bon')} />
      </section>

      <div className="grid gap-4 xl:grid-cols-12">
        <Panneau className="xl:col-span-5" icone={<Fuel className="h-5 w-5" />} titre={`Distributions du jour (${distribJour.length})`} action={tout(versListe)}>
          {enLecture ? <p className="text-sm text-texte-3">Lecture…</p> : distribJour.length === 0 ? (
            <SansDonnees message={`Aucune distribution le ${libelleJour}`} detail="Les distributions viennent des fiches de distribution (FC) saisies : bouton « Saisir une distribution »." />
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full whitespace-nowrap text-xs" aria-label="Distributions du jour">
                <thead><tr className="border-b border-bordure text-left text-texte-3">
                  <th className="py-2 pr-2">#</th><th className="py-2 pr-2">Engin</th><th className="py-2 pr-2">Chauffeur</th><th className="py-2 pr-2 text-right">Litres (L)</th>
                  <th className="py-2 pr-2 text-right">Compteur</th><th className="py-2 pr-2">Heure</th><th className="py-2 pr-2">Statut</th><th className="py-2">Fiche</th>
                </tr></thead>
                <tbody>
                  {distribJour.slice(0, 8).map((p, i) => {
                    const valide = nature(p) === 'fiche_validee';
                    const o = origine(p);
                    return (
                      <tr key={p.id} className="border-b border-bordure/60">
                        <td className="py-2 pr-2 text-texte-3">{i + 1}</td>
                        <td className="py-2 pr-2 font-semibold text-texte"><span className="inline-flex items-center gap-1.5"><Truck className="h-3.5 w-3.5 text-texte-3" aria-hidden="true" />{engins.get(p.vehicle_id ?? '') ?? '—'}</span></td>
                        <td className="py-2 pr-2 text-texte-2">{p.driver_id ? chauffeurs.get(p.driver_id) ?? '—' : '—'}</td>
                        <td className="py-2 pr-2 text-right font-semibold tabular-nums">{formatNombre(Number(p.volume_liters))}</td>
                        <td className="py-2 pr-2 text-right tabular-nums text-texte-2">{p.odometer_reading === null ? '—' : formatNombre(Number(p.odometer_reading))}</td>
                        <td className="py-2 pr-2 tabular-nums text-texte-2">{heureDe(o?.heure ?? null) ?? '—'}</td>
                        <td className="py-2 pr-2"><span className="inline-flex items-center gap-1.5"><span className="h-2 w-2 rounded-full" style={{ backgroundColor: valide ? '#16a34a' : '#2563eb' }} aria-hidden="true" />{valide ? 'Validée' : 'En attente'}</span></td>
                        <td className="py-2">{o?.numero ? <span className="rounded-md border border-action/40 bg-action-doux px-1.5 py-0.5 font-mono text-[11px] text-action-doux-texte">{o.numero}</span> : '—'}</td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          )}
          <Provenance source="fuel_transactions du jour ; heure et fiche : ligne de la fiche FC (fiches_carburant_lignes)" heure={heure} />
        </Panneau>

        <Panneau className="xl:col-span-4" icone={<Clock3 className="h-5 w-5" />} titre="Consommation (7 derniers jours)">
          {serie === undefined ? <div className="h-48 animate-pulse rounded-xl bg-surface-2" /> : serie === null ? (
            <SansDonnees message="Série indisponible" detail="Les distributions des sept derniers jours n'ont pas pu être lues." />
          ) : serie.every((p) => p.valides + p.autres === 0) ? (
            <SansDonnees message="Aucune distribution sur sept jours" />
          ) : (
            <>
              <div className="flex h-52 items-end gap-2" role="img" aria-label="Litres distribués par jour, validés et non validés">
                {serie.map((p) => (
                  <div key={p.jour} className="flex flex-1 flex-col items-center gap-1">
                    <span className="text-[10px] tabular-nums text-texte-3">{p.valides > 0 ? formatNombre(p.valides) : ''}</span>
                    <div className="flex w-full flex-col justify-end" style={{ height: '160px' }}>
                      {p.autres > 0 && <div className="w-full rounded-t-md border border-dashed border-info bg-info-doux" style={{ height: `${Math.max(2, (p.autres / maxSerie) * 160)}px` }} title={`${formatNombre(p.autres)} L non validés`} />}
                      {p.valides > 0 && <div className={`w-full ${p.autres > 0 ? '' : 'rounded-t-md'}`} style={{ height: `${Math.max(2, (p.valides / maxSerie) * 160)}px`, backgroundColor: '#2563eb' }} title={`${formatNombre(p.valides)} L validés`} />}
                    </div>
                    <span className={`text-[10px] ${p.jour === jour ? 'font-bold text-texte' : 'text-texte-3'}`}>{jourCourt(p.jour)}</span>
                  </div>
                ))}
              </div>
              <p className="mt-2 flex flex-wrap gap-4 text-xs text-texte-2">
                <span className="inline-flex items-center gap-1.5"><span className="h-2.5 w-2.5 rounded-sm" style={{ backgroundColor: '#2563eb' }} aria-hidden="true" />Litres validés</span>
                <span className="inline-flex items-center gap-1.5"><span className="h-2.5 w-2.5 rounded-sm border border-dashed border-info bg-info-doux" aria-hidden="true" />Déclarés, non validés (hors total)</span>
              </p>
            </>
          )}
          <Provenance source="fuel_transactions et fiche d'origine (fiches_carburant_lignes)" heure={heure} />
        </Panneau>

        <div className="space-y-4 xl:col-span-3">
          <Panneau icone={<AlertTriangle className="h-5 w-5" />} titre={`Alertes et anomalies (${(anomalies?.length ?? 0) + (enAttente > 0 ? 1 : 0)})`} action={tout('#/fuel-anomalies')}>
            {anomalies === undefined ? <p className="text-sm text-texte-3">Lecture…</p> : anomalies === null ? (
              <SansDonnees message="Contrôle indisponible" />
            ) : anomalies.length === 0 && enAttente === 0 ? (
              <SansDonnees message="Aucune anomalie" detail="Aucun plein du mois ne déclenche les règles, aucun mouvement de cuve en attente." />
            ) : (
              <ul className="space-y-2 text-sm">
                {anomalies.slice(0, 3).map((a, i) => (
                  <li key={`${a.type}-${a.reference}-${i}`} className="flex gap-2 rounded-xl border-l-4 border-danger bg-danger-doux p-2">
                    <Fuel className="mt-0.5 h-4 w-4 shrink-0 text-danger-texte" aria-hidden="true" />
                    <span><b className="block text-danger-texte">{LIBELLE_ANOMALIE[a.type] ?? a.type}{a.vehicle_id ? ` : ${engins.get(a.vehicle_id) ?? ''}` : ''}</b>
                      <span className="block text-xs text-texte-2">{a.detail}</span></span>
                  </li>
                ))}
                {enAttente > 0 && (
                  <li className="flex gap-2 rounded-xl border-l-4 border-attention bg-attention-doux p-2">
                    <AlertTriangle className="mt-0.5 h-4 w-4 shrink-0 text-attention-texte" aria-hidden="true" />
                    <a href="#/fuel-stocks"><b className="block text-attention-texte">Validation en attente</b><span className="block text-xs text-texte-2">{enAttente} mouvement(s) de cuve à valider</span></a>
                  </li>
                )}
              </ul>
            )}
          </Panneau>
          <Panneau icone={<Zap className="h-5 w-5" />} titre="Actions rapides">
            <div className="grid grid-cols-4 gap-2 xl:grid-cols-2 2xl:grid-cols-4">
              {([
                [routeSaisieFiche(VUE_PLEINS), <ScanLine key="s" className="h-5 w-5" />, 'Saisir une distribution'],
                [ecrireRoute({ vue: 'livraisons-cbg', mode: 'nouveau' }), <Truck key="l" className="h-5 w-5" />, 'Enregistrer une livraison'],
                ['#/fuel-stocks', <ClipboardCheck key="c" className="h-5 w-5" />, 'Contrôler le stock'],
                [routeImpressionFicheCarburant(), <Printer key="p" className="h-5 w-5" />, 'Imprimer une fiche'],
              ] as [string, ReactNode, string][]).map(([href, icone, texte]) => (
                <a key={texte} href={href} className="flex flex-col items-center gap-1 rounded-xl border border-bordure bg-surface p-2 text-center text-[11px] font-semibold leading-tight text-texte shadow-sm hover:border-action">
                  <span className="text-info-texte">{icone}</span>{texte}
                </a>
              ))}
            </div>
          </Panneau>
        </div>
      </div>

      <div className="grid gap-4 xl:grid-cols-3">
        <Panneau icone={<Gauge className="h-5 w-5" />} titre="Performance carburant (jour)">
          <div className="flex flex-wrap items-start justify-around gap-2">
            <Jauge pct={parc ? (enginsServis / parc) * 100 : null} texte={parc ? `${Math.round((enginsServis / parc) * 100)} %` : '—'} legende="Taux de distribution (parc)" couleur="#16a34a" />
            <Jauge pct={consoMoyenne !== null && consoVeille ? Math.min(100, (consoMoyenne / (2 * consoVeille)) * 100) : null}
              texte={consoMoyenne === null ? '—' : `${formatNombre(consoMoyenne, 1)} L`} legende="Consommation moyenne / engin" couleur="#2563eb" />
            <Jauge pct={ecartConso === null ? null : Math.min(100, Math.abs(ecartConso))} texte={ecartConso === null ? '—' : `${ecartConso > 0 ? '+' : ''}${formatNombre(ecartConso, 1)} %`}
              legende="Écart vs veille (par engin)" couleur={ecartConso !== null && ecartConso > 0 ? '#d84b55' : '#7966c7'} />
          </div>
          <Provenance source={`pleins validés du ${libelleJour} et de la veille ; parc hors réformés (v_vehicules)`} heure={heure} />
        </Panneau>
        <Panneau icone={<ListChecks className="h-5 w-5" />} titre="Chiffres clés du jour">
          <dl className="divide-y divide-bordure">
            <Ligne icone={<Fuel className="h-4 w-4" />} libelle="Litres distribués (validés)" valeur={enLecture ? null : `${formatNombre(litresValides)} L`} />
            <Ligne icone={<Wallet className="h-4 w-4" />} libelle="Coût des distributions" valeur={coutJour === null ? null : formatNombre(coutJour)} />
            <Ligne icone={<Layers className="h-4 w-4" />} libelle="Stock début de journée" valeur={stockDebut === null ? null : `${formatNombre(stockDebut)} L`} />
            <Ligne icone={<Layers className="h-4 w-4" />} libelle="Stock fin de journée" valeur={stockFin === null ? null : `${formatNombre(stockFin)} L`} />
            <Ligne icone={<ArrowDownRight className="h-4 w-4" />} libelle="Variation de stock" valeur={stockFin === null ? null : `${variationJour > 0 ? '+' : ''}${formatNombre(variationJour)} L`} />
          </dl>
          <Provenance source="stock : v_stocks_carburant moins les mouvements validés postérieurs (mouvements_carburant) ; coût : montant des pleins, sans devise portée" heure={heure} />
        </Panneau>
        <Panneau icone={<Clock3 className="h-5 w-5" />} titre="Derniers mouvements" action={tout(versListe)}>
          {enLecture ? <p className="text-sm text-texte-3">Lecture…</p> : derniers.length === 0 ? <SansDonnees message="Aucun mouvement ce mois-ci" /> : (
            <ol className="space-y-2.5 text-sm">
              {derniers.map((p) => {
                const valide = nature(p) === 'fiche_validee';
                const o = origine(p);
                const quand = heureDe(o?.heure ?? p.created_at) ?? new Date(`${p.transaction_date}T00:00:00`).toLocaleDateString('fr-FR');
                return (
                  <li key={p.id} className="flex items-start gap-2">
                    <span className="w-12 shrink-0 text-xs tabular-nums text-texte-3">{quand}</span>
                    <span className="mt-1.5 h-2 w-2 shrink-0 rounded-full" style={{ backgroundColor: valide ? '#16a34a' : '#2563eb' }} aria-hidden="true" />
                    <span className="text-texte-2">
                      <b className="text-texte">{p.transaction_type === 'tank_fill' ? 'Réception en cuve' : 'Distribution'}</b>
                      {p.vehicle_id ? ` – ${engins.get(p.vehicle_id) ?? ''}` : ''} ({formatNombre(Number(p.volume_liters))} L){o?.numero ? ` – ${o.numero}` : ''} ({valide ? 'validée' : 'en attente'})
                    </span>
                  </li>
                );
              })}
            </ol>
          )}
        </Panneau>
      </div>
    </div>
  );
};
