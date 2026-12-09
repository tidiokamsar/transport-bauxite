import { useEffect, useMemo, useState, type ReactNode } from 'react';
import { AlertTriangle, ArrowRight, ClipboardCheck, Fuel, Gauge, Layers, Printer, ScanLine, Truck, Wallet } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { formatNombre } from '../Dashboard/indicateurs';
import { Anneau } from '../Dashboard/Graphiques';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { TuileIndicateur } from '../ui/TuileIndicateur';
import { routeImpressionFicheCarburant, routeSaisieFiche } from '../Fiches/socle/socle';
import { VUE_PLEINS } from './carburant';
import type { Plein } from './PagesPlein';
import type { Stock } from './stocks';

// Vue d'ensemble du carburant (maquette « Carburant, distribution aux
// engins », D-286). Tout vient des donnees enregistrees : pleins du mois
// (fuel_transactions et fiche d'origine), stockages (v_stocks_carburant),
// controles (anomalies_carburant), livraisons CBG (prix et devise). Les
// litres valides et les autres ne sont jamais additionnes ; une valeur sans
// source est « Sans donnees ». Le jour de reference est aujourd'hui pour le
// mois courant, sinon le dernier jour du mois choisi.

interface Anomalie { type: string; vehicle_id: string | null; jour: string | null; reference: string | null; litres: number | null; detail: string }
interface Livraison { volume_litres: number; prix_litre: number; devise: string | null }
interface PointSerie { jour: string; valides: number; autres: number }

const LIBELLE_ANOMALIE: Record<string, string> = {
  pleins_meme_jour: 'Plusieurs pleins le même jour',
  plein_sans_activite: 'Plein sans activité',
  plein_sans_engin: 'Plein sans engin',
  surconsommation: 'Surconsommation',
};

const iso = (d: Date) => d.toISOString().slice(0, 10);
const decaler = (jour: string, n: number) => { const d = new Date(`${jour}T00:00:00Z`); d.setUTCDate(d.getUTCDate() + n); return iso(d); };
const jourCourt = (j: string) => new Date(`${j}T00:00:00`).toLocaleDateString('fr-FR', { day: '2-digit', month: 'short' });

const jourDeReference = (mois: string) => {
  const aujourdhui = iso(new Date());
  if (aujourdhui.startsWith(mois)) return aujourdhui;
  const [a, m] = mois.split('-').map(Number);
  return `${mois}-${String(new Date(a, m, 0).getDate()).padStart(2, '0')}`;
};

const Ligne = ({ libelle, valeur }: { libelle: string; valeur: ReactNode | null }) => (
  <div className="flex items-center justify-between gap-2 py-2 text-sm">
    <dt className="text-texte-2">{libelle}</dt>
    <dd className={valeur === null ? 'text-texte-3' : 'font-bold tabular-nums text-texte'}>{valeur ?? 'Sans données'}</dd>
  </div>
);

export const VueEnsembleCarburant = ({ mois, pleins, nature, engins, chauffeurs, numeroFiche, siteId, heure }: {
  mois: string;
  pleins: Plein[] | null;
  nature: (p: Plein) => string;
  engins: Map<string, string>;
  chauffeurs: Map<string, string>;
  numeroFiche: (p: Plein) => string | null;
  siteId: string | null;
  heure: Date | null;
}) => {
  const jour = jourDeReference(mois);
  const [stocks, setStocks] = useState<Stock[] | null | undefined>(undefined);
  const [anomalies, setAnomalies] = useState<Anomalie[] | null | undefined>(undefined);
  const [livraisons, setLivraisons] = useState<Livraison[] | null | undefined>(undefined);
  const [serie, setSerie] = useState<PointSerie[] | null | undefined>(undefined);
  const [parc, setParc] = useState<number | null | undefined>(undefined);

  useEffect(() => {
    let actif = true;
    const [a, m] = mois.split('-').map(Number);
    const du = `${mois}-01`;
    const au = `${mois}-${String(new Date(a, m, 0).getDate()).padStart(2, '0')}`;
    setStocks(undefined); setAnomalies(undefined); setLivraisons(undefined); setSerie(undefined); setParc(undefined);
    let qs = supabase.from('v_stocks_carburant').select('*');
    if (siteId) qs = qs.eq('site_id', siteId);
    qs.then(({ data, error }) => { if (actif) setStocks(error ? null : (data ?? []) as Stock[]); });
    supabase.rpc('anomalies_carburant', { p_du: du, p_au: au, p_seuil_pct: null })
      .then(({ data, error }) => { if (actif) setAnomalies(error ? null : (data ?? []) as Anomalie[]); });
    let ql = supabase.from('livraisons_carburant_cbg').select('volume_litres, prix_litre, devise').gte('date_livraison', du).lte('date_livraison', au);
    if (siteId) ql = ql.eq('site_id', siteId);
    ql.then(({ data, error }) => { if (actif) setLivraisons(error ? null : (data ?? []) as Livraison[]); });
    const debut = decaler(jour, -6);
    // Serie sur sept jours : chaque plein est classe par sa fiche d'origine
    // (validee ou non) ; les deux natures sont empilees, jamais additionnees.
    let qp = supabase.from('fuel_transactions').select('id, transaction_date, volume_liters')
      .eq('transaction_type', 'refuel').gte('transaction_date', debut).lte('transaction_date', jour).limit(5000);
    if (siteId) qp = qp.eq('site_id', siteId);
    Promise.all([qp, supabase.from('fiches_carburant_lignes').select('fuel_transaction_id, fiches_terrain(etat)')
      .not('fuel_transaction_id', 'is', null).gte('distribue_le', `${debut}T00:00:00Z`).lte('distribue_le', `${jour}T23:59:59Z`).limit(5000)])
      .then(([r, o]) => {
        if (!actif) return;
        if (r.error || o.error) { setSerie(null); return; }
        const etat = new Map(((o.data ?? []) as unknown as { fuel_transaction_id: string; fiches_terrain: { etat: string } | null }[])
          .map((x) => [x.fuel_transaction_id, x.fiches_terrain?.etat ?? null]));
        const parJour = new Map<string, { valides: number; autres: number }>();
        for (const x of (r.data ?? []) as { id: string; transaction_date: string; volume_liters: number }[]) {
          const v = parJour.get(x.transaction_date) ?? { valides: 0, autres: 0 };
          const e = etat.get(x.id);
          if (e === 'validee' || e === 'archivee') v.valides += Number(x.volume_liters); else v.autres += Number(x.volume_liters);
          parJour.set(x.transaction_date, v);
        }
        setSerie(Array.from({ length: 7 }, (_, i) => { const j = decaler(debut, i); return { jour: j, ...(parJour.get(j) ?? { valides: 0, autres: 0 }) }; }));
      });
    let qv = supabase.from('v_vehicules').select('id', { count: 'exact', head: true }).neq('statut_operationnel', 'reforme');
    if (siteId) qv = qv.eq('site_id', siteId);
    qv.then(({ count, error }) => { if (actif) setParc(error ? null : count ?? null); });
    return () => { actif = false; };
  }, [mois, jour, siteId, heure]);

  const duJour = useMemo(() => (pleins ?? []).filter((p) => p.transaction_date === jour), [pleins, jour]);
  const distribJour = useMemo(() => duJour.filter((p) => p.transaction_type === 'refuel'), [duJour]);
  const validesJour = useMemo(() => distribJour.filter((p) => nature(p) === 'fiche_validee'), [distribJour, nature]);
  const litresValides = validesJour.reduce((s, p) => s + Number(p.volume_liters), 0);
  const litresAutres = distribJour.filter((p) => nature(p) !== 'fiche_validee').reduce((s, p) => s + Number(p.volume_liters), 0);
  const enginsServis = new Set(distribJour.map((p) => p.vehicle_id).filter(Boolean)).size;
  const enginsValides = new Set(validesJour.map((p) => p.vehicle_id).filter(Boolean)).size;
  const consoMoyenne = enginsValides > 0 ? litresValides / enginsValides : null;
  const recusJour = duJour.filter((p) => p.transaction_type === 'tank_fill').reduce((s, p) => s + Number(p.volume_liters), 0);

  const veille = useMemo(() => {
    const v = (pleins ?? []).filter((p) => p.transaction_date === decaler(jour, -1) && p.transaction_type === 'refuel' && nature(p) === 'fiche_validee');
    const n = new Set(v.map((p) => p.vehicle_id).filter(Boolean)).size;
    return n > 0 ? v.reduce((s, p) => s + Number(p.volume_liters), 0) / n : null;
  }, [pleins, jour, nature]);
  const ecartVeille = consoMoyenne !== null && veille !== null && veille > 0 ? ((consoMoyenne - veille) / veille) * 100 : null;

  const actifs = (stocks ?? []).filter((s) => s.actif);
  const sansInventaire = actifs.filter((s) => s.solde_litres === null).length;
  const stockTotal = actifs.some((s) => s.solde_litres !== null) ? actifs.reduce((s, x) => s + Number(x.solde_litres ?? 0), 0) : null;
  const enAttente = actifs.reduce((s, x) => s + Number(x.mouvements_en_attente ?? 0), 0);

  const devises = new Set((livraisons ?? []).map((l) => l.devise ?? 'inconnue'));
  const devise = devises.size === 1 ? [...devises][0] : null;
  const volumeLivre = (livraisons ?? []).reduce((s, l) => s + Number(l.volume_litres), 0);
  const prixMoyen = livraisons && devise && devise !== 'inconnue' && volumeLivre > 0
    ? (livraisons ?? []).reduce((s, l) => s + Number(l.prix_litre) * Number(l.volume_litres), 0) / volumeLivre : null;
  const coutJour = distribJour.length > 0 && distribJour.every((p) => p.total_cost !== null)
    ? distribJour.reduce((s, p) => s + Number(p.total_cost), 0) : null;

  const derniers = useMemo(() => [...(pleins ?? [])]
    .sort((a, b) => (b.created_at ?? b.transaction_date).localeCompare(a.created_at ?? a.transaction_date)).slice(0, 5), [pleins]);
  const maxSerie = Math.max(1, ...(serie ?? []).map((p) => p.valides + p.autres));
  const enLecture = pleins === null;
  const libelleJour = new Date(`${jour}T00:00:00`).toLocaleDateString('fr-FR');
  const lu = heure ? ` · lu à ${heure.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}` : '';
  const pied = (texte: string, source: string, fiab: string) => (
    <span className="block space-y-0.5"><span className="block">{texte}</span><span className="block text-texte-3">{fiab} · Source : {source}{lu}</span></span>
  );

  return (
    <div className="space-y-4">
      <section className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3 2xl:grid-cols-6" aria-label="Indicateurs du carburant">
        <TuileIndicateur libelle={`Litres distribués (${libelleJour})`} teinte="bleu" icone={<Fuel className="h-5 w-5" />}
          valeur={enLecture ? undefined : formatNombre(litresValides)} unite="L"
          detail={pied(litresAutres > 0 ? `Hors total : ${formatNombre(litresAutres)} L non validés` : 'Fiches de distribution validées', 'fuel_transactions, fiches FC', 'Validé')} />
        <TuileIndicateur libelle="Engins servis" teinte="violet" icone={<Truck className="h-5 w-5" />}
          valeur={enLecture || parc === undefined ? undefined : parc ? `${enginsServis} / ${parc}` : String(enginsServis)}
          detail={pied(parc ? `${Math.round((enginsServis / parc) * 100)} % du parc (hors réformés), jour du ${libelleJour}` : 'Parc non lisible', 'fuel_transactions, v_vehicules', 'Déclaré et validé')} />
        <TuileIndicateur libelle="Stock en cuve" teinte="ambre" icone={<Layers className="h-5 w-5" />}
          valeur={stocks === undefined ? undefined : stockTotal === null ? null : formatNombre(stockTotal)} unite="L"
          detail={pied(stocks === null ? 'Stockages illisibles' : sansInventaire > 0 ? `${sansInventaire} stockage(s) sans inventaire d'ouverture, non comptés` : `${actifs.length} stockage(s) actif(s), état présent`, 'v_stocks_carburant', 'Mouvements validés')} />
        <TuileIndicateur libelle="Consommation moyenne" teinte="vert" icone={<Gauge className="h-5 w-5" />}
          valeur={enLecture ? undefined : consoMoyenne === null ? null : formatNombre(consoMoyenne, 1)} unite="L / engin"
          detail={pied(ecartVeille === null ? 'Sans comparaison avec la veille' : `${ecartVeille > 0 ? '+' : ''}${formatNombre(ecartVeille, 1)} % par rapport à la veille`, 'pleins validés du jour', 'Validé')} />
        <TuileIndicateur libelle="Écarts à traiter" teinte="rouge" icone={<AlertTriangle className="h-5 w-5" />}
          valeur={anomalies === undefined ? undefined : anomalies === null ? null : String(anomalies.length)}
          detail={pied('Pleins à examiner sur le mois', 'anomalies_carburant (règles)', 'Calculé')} vers="#/fuel-anomalies" />
        <TuileIndicateur libelle="Prix moyen livré (mois)" teinte="violet" icone={<Wallet className="h-5 w-5" />}
          valeur={livraisons === undefined ? undefined : prixMoyen === null ? null : formatNombre(prixMoyen, 2)} unite={devise && prixMoyen !== null ? `${devise} / L` : undefined}
          detail={pied(livraisons && devises.size > 1 ? 'Plusieurs devises : pas de moyenne' : 'Pondéré par les volumes livrés du mois', 'livraisons_carburant_cbg', 'Saisi au bon')} />
      </section>

      <div className="grid gap-4 xl:grid-cols-12">
        <Panneau className="xl:col-span-5" titre={`Distributions du jour (${distribJour.length})`}
          action={<a href={`#/${VUE_PLEINS}`} className="inline-flex items-center gap-1 text-sm font-semibold text-lien hover:underline" onClick={(e) => { e.preventDefault(); document.getElementById('liste-pleins')?.scrollIntoView({ behavior: 'smooth' }); }}>Tout voir <ArrowRight className="h-4 w-4" /></a>}>
          {enLecture ? <p className="text-sm text-texte-3">Lecture…</p> : distribJour.length === 0 ? (
            <SansDonnees message={`Aucune distribution le ${libelleJour}`} detail="Les distributions viennent des fiches de distribution (FC) saisies." />
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full whitespace-nowrap text-xs" aria-label="Distributions du jour">
                <thead><tr className="border-b border-bordure text-left text-texte-3">
                  <th className="py-2 pr-2">Engin</th><th className="py-2 pr-2">Chauffeur</th><th className="py-2 pr-2 text-right">Litres</th>
                  <th className="py-2 pr-2 text-right">Compteur</th><th className="py-2 pr-2">Statut</th><th className="py-2">Fiche</th>
                </tr></thead>
                <tbody>
                  {distribJour.slice(0, 6).map((p) => {
                    const valide = nature(p) === 'fiche_validee';
                    return (
                      <tr key={p.id} className="border-b border-bordure/60">
                        <td className="py-2 pr-2 font-semibold text-texte">{engins.get(p.vehicle_id ?? '') ?? '—'}</td>
                        <td className="py-2 pr-2 text-texte-2">{p.driver_id ? chauffeurs.get(p.driver_id) ?? '—' : '—'}</td>
                        <td className="py-2 pr-2 text-right tabular-nums">{formatNombre(Number(p.volume_liters))}</td>
                        <td className="py-2 pr-2 text-right tabular-nums text-texte-2">{p.odometer_reading === null ? '—' : formatNombre(Number(p.odometer_reading))}</td>
                        <td className="py-2 pr-2"><Puce teinte={valide ? 'vert' : 'bleu'}>{valide ? 'Validée' : 'En attente'}</Puce></td>
                        <td className="py-2 font-mono text-action">{numeroFiche(p) ?? '—'}</td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          )}
          <Provenance source="fuel_transactions du jour et fiche d'origine (fiches_carburant_lignes)" heure={heure} />
        </Panneau>

        <Panneau className="xl:col-span-4" titre="Consommation (7 derniers jours)">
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
                    <span className="text-[10px] text-texte-3">{jourCourt(p.jour)}</span>
                  </div>
                ))}
              </div>
              <p className="mt-2 flex flex-wrap gap-4 text-xs text-texte-2">
                <span className="inline-flex items-center gap-1.5"><span className="h-2.5 w-2.5 rounded-sm" style={{ backgroundColor: '#2563eb' }} aria-hidden="true" />Litres validés (chiffre au-dessus)</span>
                <span className="inline-flex items-center gap-1.5"><span className="h-2.5 w-2.5 rounded-sm border border-dashed border-info bg-info-doux" aria-hidden="true" />Déclarés, non validés (hors total)</span>
              </p>
            </>
          )}
          <Provenance source="fuel_transactions et fiche d'origine (fiches_carburant_lignes)" heure={heure} />
        </Panneau>

        <div className="space-y-4 xl:col-span-3">
          <Panneau titre={`Alertes et anomalies (${anomalies?.length ?? 0})`}
            action={<a href="#/fuel-anomalies" className="inline-flex items-center gap-1 text-sm font-semibold text-lien hover:underline">Tout voir <ArrowRight className="h-4 w-4" /></a>}>
            {anomalies === undefined ? <p className="text-sm text-texte-3">Lecture…</p> : anomalies === null ? (
              <SansDonnees message="Contrôle indisponible" />
            ) : anomalies.length === 0 && enAttente === 0 ? (
              <SansDonnees message="Aucune anomalie" detail="Aucun plein du mois ne déclenche les règles, aucun mouvement de cuve en attente." />
            ) : (
              <ul className="space-y-2 text-sm">
                {enAttente > 0 && (
                  <li className="rounded-lg border-l-4 border-attention bg-attention-doux p-2">
                    <a href="#/fuel-stocks" className="font-semibold text-attention-texte">Validation en attente</a>
                    <span className="block text-xs text-texte-2">{enAttente} mouvement(s) de cuve à valider</span>
                  </li>
                )}
                {anomalies.slice(0, 3).map((a, i) => (
                  <li key={`${a.type}-${a.reference}-${i}`} className="rounded-lg border-l-4 border-danger bg-danger-doux p-2">
                    <span className="font-semibold text-danger-texte">{LIBELLE_ANOMALIE[a.type] ?? a.type}{a.vehicle_id ? ` : ${engins.get(a.vehicle_id) ?? ''}` : ''}</span>
                    <span className="block text-xs text-texte-2">{a.detail}</span>
                  </li>
                ))}
              </ul>
            )}
          </Panneau>
          <Panneau titre="Actions rapides">
            <div className="grid grid-cols-2 gap-2">
              {[
                [routeSaisieFiche(VUE_PLEINS), <ScanLine key="s" className="h-5 w-5 text-action" />, 'Saisir une distribution'],
                ['#/livraisons-cbg', <Truck key="l" className="h-5 w-5 text-action" />, 'Enregistrer une livraison'],
                ['#/fuel-stocks', <ClipboardCheck key="c" className="h-5 w-5 text-action" />, 'Contrôler le stock'],
                [routeImpressionFicheCarburant(), <Printer key="p" className="h-5 w-5 text-action" />, 'Imprimer une fiche'],
              ].map(([href, icone, texte]) => (
                <a key={String(texte)} href={String(href)} className="flex flex-col items-center gap-1 rounded-xl border border-bordure bg-surface p-3 text-center text-xs font-semibold text-texte hover:border-action">
                  {icone}{texte}
                </a>
              ))}
            </div>
          </Panneau>
        </div>
      </div>

      <div className="grid gap-4 xl:grid-cols-3">
        <Panneau titre="Performance carburant (jour)">
          <div className="flex flex-wrap items-start justify-around gap-4">
            <Anneau pourcentage={parc ? (enginsServis / parc) * 100 : null} legende="Engins servis (parc)" />
            <Anneau pourcentage={litresValides + litresAutres > 0 ? (litresValides / (litresValides + litresAutres)) * 100 : null} legende="Litres validés" />
            <div className="flex w-28 flex-col items-center gap-1 pt-6 text-center">
              <span className={`text-2xl font-extrabold tabular-nums ${ecartVeille === null ? 'text-texte-3' : ecartVeille > 0 ? 'text-danger-texte' : 'text-succes-texte'}`}>
                {ecartVeille === null ? '—' : `${ecartVeille > 0 ? '+' : ''}${formatNombre(ecartVeille, 1)} %`}
              </span>
              <span className="text-xs text-texte-2">Écart de consommation par engin, vs la veille</span>
            </div>
          </div>
          <Provenance source={`pleins validés du ${libelleJour} et de la veille ; parc hors réformés (v_vehicules)`} heure={heure} />
        </Panneau>
        <Panneau titre="Chiffres clés du jour">
          <dl className="divide-y divide-bordure">
            <Ligne libelle="Litres distribués (validés)" valeur={enLecture ? null : `${formatNombre(litresValides)} L`} />
            <Ligne libelle="Coût des distributions (devise des pleins non portée)" valeur={coutJour === null ? null : formatNombre(coutJour)} />
            <Ligne libelle="Litres reçus en cuve" valeur={enLecture ? null : `${formatNombre(recusJour)} L`} />
            <Ligne libelle="Stock actuel en cuve" valeur={stockTotal === null ? null : `${formatNombre(stockTotal)} L`} />
            <Ligne libelle="Mouvements de cuve en attente" valeur={stocks ? String(enAttente) : null} />
          </dl>
        </Panneau>
        <Panneau titre="Derniers mouvements">
          {enLecture ? <p className="text-sm text-texte-3">Lecture…</p> : derniers.length === 0 ? <SansDonnees message="Aucun mouvement ce mois-ci" /> : (
            <ol className="space-y-2 text-sm">
              {derniers.map((p) => {
                const valide = nature(p) === 'fiche_validee';
                const quand = p.created_at ? new Date(p.created_at).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' }) : new Date(`${p.transaction_date}T00:00:00`).toLocaleDateString('fr-FR');
                return (
                  <li key={p.id} className="flex items-start gap-2">
                    <span className="w-12 shrink-0 text-xs tabular-nums text-texte-3">{quand}</span>
                    <span className={`mt-1.5 h-2 w-2 shrink-0 rounded-full ${valide ? 'bg-succes' : 'bg-info'}`} style={{ backgroundColor: valide ? '#16a34a' : '#2563eb' }} aria-hidden="true" />
                    <span className="text-texte-2">
                      <b className="text-texte">{p.transaction_type === 'tank_fill' ? 'Réception en cuve' : 'Distribution'}</b>
                      {p.vehicle_id ? ` : ${engins.get(p.vehicle_id) ?? ''}` : ''} ({formatNombre(Number(p.volume_liters))} L)
                      {numeroFiche(p) ? ` · ${numeroFiche(p)}` : ''} ({valide ? 'validée' : 'en attente'})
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
