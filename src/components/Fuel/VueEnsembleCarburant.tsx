import { useEffect, useMemo, useState, type ReactNode } from 'react';
import {
  AlertTriangle, ArrowDown, ArrowRight, ArrowUp, BarChart3, Clock3, Fuel, Layers, Printer, Truck, Wallet, Wrench,
} from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { formatNombre } from '../Dashboard/indicateurs';
import { Panneau, Provenance } from '../ui/Panneau';
import { TuileIndicateur } from '../ui/TuileIndicateur';
import { Jauge } from '../ui/Jauge';
import { ecrireRoute } from '../ui/routeur';
import { routeImpressionFicheCarburant, routeSaisieFiche } from '../Fiches/socle/socle';
import { VUE_PLEINS } from './carburant';
import type { Plein } from './PagesPlein';
import type { Stock } from './stocks';

// Vue d'ensemble du carburant, a l'identique de l'image « Carburant –
// Distribution aux engins » du proprietaire (D-286), pour un jour et un poste
// choisis. Tout vient des donnees enregistrees : pleins (fuel_transactions et
// fiche FC d'origine, dont le shift), stockages (v_stocks_carburant),
// mouvements valides (mouvements_carburant), controles (anomalies_carburant),
// livraisons CBG (prix et devise). Les litres valides et les autres ne sont
// jamais additionnes ; une valeur sans source est « Sans donnees ». Le cout
// est calcule : litres valides x prix moyen livre du mois, dans la devise des
// livraisons (jamais une devise que la donnee ne porte pas). La provenance de
// chaque chiffre est en infobulle et en pied de page (CDC 8).

interface Anomalie { type: string; vehicle_id: string | null; jour: string | null; reference: string | null; litres: number | null; detail: string }
interface Livraison { volume_litres: number; prix_litre: number; devise: string | null }
interface PointSerie { jour: string; valides: number; autres: number; engins: number }
interface Mouvement { stockage_id: string; variation: number; date_mouvement: string }
export interface OriginePlein { numero: string | null; heure: string | null; shift?: string | null }
export interface PosteChoisi { id: string; libelle: string; debut: string; fin: string }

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
/** « Prenom Nom » en « P. Nom », comme la maquette ; nom complet en infobulle. */
const nomAbrege = (nom: string | undefined) => {
  const mots = (nom ?? '').trim().split(/\s+/).filter(Boolean);
  if (!mots.length) return '—';
  return mots.length === 1 ? mots[0] : `${mots[0][0].toUpperCase()}. ${mots[mots.length - 1]}`;
};
/** Pas « rond » (1, 2, 2,5, 5 x 10^k) au moins egal a v. */
const pasRond = (v: number) => {
  if (v <= 0) return 1;
  const p = 10 ** Math.floor(Math.log10(v));
  return ([1, 2, 2.5, 5, 10].find((m) => m * p >= v) ?? 10) * p;
};

const Tendance = ({ pct, inverse = false }: { pct: number | null; inverse?: boolean }) => {
  if (pct === null) return null;
  const hausse = pct > 0;
  const bon = inverse ? !hausse : hausse;
  const Fleche = hausse ? ArrowUp : ArrowDown;
  return <span className={`ml-1.5 inline-flex items-center gap-0.5 text-[14px] font-semibold ${bon ? 'text-[#16a34a]' : 'text-[#dc2626]'}`}><Fleche className="h-4 w-4" strokeWidth={2.4} aria-hidden="true" />{hausse ? '+' : ''}{formatNombre(pct, 0)}%</span>;
};

const Ligne = ({ icone, libelle, valeur }: { icone: ReactNode; libelle: string; valeur: ReactNode | null }) => (
  <div className="flex items-center justify-between gap-2 py-[3px] text-[15px]">
    <dt className="flex items-center gap-3 text-texte"><span className="text-texte-2 [&>svg]:h-[18px] [&>svg]:w-[18px]" aria-hidden="true">{icone}</span>{libelle}</dt>
    <dd className={valeur === null ? 'text-texte-3' : 'text-[16px] font-bold tabular-nums text-texte'}>{valeur ?? 'Sans données'}</dd>
  </div>
);

/** Barres des litres (axe de gauche) et ligne du cout (axe de droite), comme la maquette. */
const GraphiqueConsommation = ({ serie, jour, prix, devise }: { serie: PointSerie[]; jour: string; prix: number | null; devise: string | null }) => {
  const L = 400; const H = 196; const g = 44; const d = prix ? 36 : 12; const haut = 30; const bas = 24;
  const largeurUtile = L - g - d; const hauteurUtile = H - haut - bas;
  const maxL = Math.max(1, ...serie.map((p) => p.valides + p.autres));
  const pasL = pasRond(maxL / 7);
  const n = Math.max(4, Math.ceil(maxL / pasL));
  const cout = prix ? serie.map((p) => p.valides * prix) : null;
  const maxC = cout ? Math.max(1, ...cout) : 1;
  const diviseur = maxC >= 1_000_000 ? 1_000_000 : maxC >= 1000 ? 1000 : 1;
  const prefixe = diviseur === 1_000_000 ? 'M ' : diviseur === 1000 ? 'k ' : '';
  const pasC = pasRond(maxC / diviseur / (n - 0.5));
  const y = (v: number) => haut + hauteurUtile - (v / (pasL * n)) * hauteurUtile;
  const yc = (v: number) => haut + hauteurUtile - (v / diviseur / (pasC * n)) * hauteurUtile;
  const pas = largeurUtile / serie.length;
  const lb = Math.min(32, pas * 0.6);
  const xc = (i: number) => g + pas * i + pas / 2;
  return (
    <svg viewBox={`0 0 ${L} ${H}`} className="h-auto w-full text-texte-2" role="img" aria-label="Litres distribués par jour sur sept jours, et coût calculé">
      <defs>
        <linearGradient id="barre-carburant" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stopColor="#3b82f6" /><stop offset="1" stopColor="#1d64e0" /></linearGradient>
      </defs>
      <g fontSize="10.5" fill="currentColor">
        <rect x={g + largeurUtile / 2 - 120} y="6" width="14" height="8" rx="1.5" fill="url(#barre-carburant)" />
        <text x={g + largeurUtile / 2 - 102} y="13.5" fontSize="10.5">Litres distribués (L)</text>
        {prix ? (<>
          <line x1={g + largeurUtile / 2 + 6} x2={g + largeurUtile / 2 + 26} y1="10" y2="10" stroke="#ef7b2c" strokeWidth="2" />
          <circle cx={g + largeurUtile / 2 + 16} cy="10" r="3" fill="#fff" stroke="#ef7b2c" strokeWidth="1.6" />
          <text x={g + largeurUtile / 2 + 31} y="13.5">Coût ({prefixe}{devise}, calculé)</text>
        </>) : <text x={g + largeurUtile / 2 + 6} y="13.5">Coût : sans prix livré</text>}
      </g>
      {Array.from({ length: n + 1 }, (_, i) => (
        <g key={i} fontSize="9.5" fill="currentColor">
          <line x1={g} x2={g + largeurUtile} y1={y(i * pasL)} y2={y(i * pasL)} stroke="currentColor" strokeOpacity="0.14" strokeWidth="1" />
          <text x={g - 6} y={y(i * pasL) + 3.2} textAnchor="end">{formatNombre(i * pasL)}</text>
          {prix && <text x={g + largeurUtile + 6} y={y(i * pasL) + 3.2}>{(i * pasC).toLocaleString('fr-FR', { minimumFractionDigits: 1, maximumFractionDigits: 1 })}</text>}
        </g>
      ))}
      <line x1={g + largeurUtile} x2={g + largeurUtile} y1={haut} y2={haut + hauteurUtile} stroke="currentColor" strokeOpacity="0.3" strokeWidth="1" />
      <line x1={g} x2={g} y1={haut} y2={haut + hauteurUtile} stroke="currentColor" strokeOpacity="0.3" strokeWidth="1" />
      {serie.map((p, i) => (
        <g key={p.jour}>
          {p.valides > 0 && <rect x={xc(i) - lb / 2} y={y(p.valides)} width={lb} height={y(0) - y(p.valides)} fill="url(#barre-carburant)"><title>{`${formatNombre(p.valides)} L validés`}</title></rect>}
          {p.autres > 0 && <rect x={xc(i) - lb / 2} y={y(p.valides + p.autres)} width={lb} height={y(0) - y(p.autres)} fill="#dbeafe" stroke="#3b82f6" strokeDasharray="3 2"><title>{`${formatNombre(p.autres)} L déclarés, non validés (hors total)`}</title></rect>}
          <text x={xc(i)} y={H - 8} textAnchor="middle" fontSize="9.5" fill="currentColor" fontWeight={p.jour === jour ? 700 : 400}>{jourCourt(p.jour)}</text>
        </g>
      ))}
      {cout && (
        <g>
          <polyline points={cout.map((c, i) => `${xc(i)},${yc(c)}`).join(' ')} fill="none" stroke="#ef7b2c" strokeWidth="2" />
          {cout.map((c, i) => <circle key={i} cx={xc(i)} cy={yc(c)} r="3.4" fill="#fff" stroke="#ef7b2c" strokeWidth="1.8"><title>{`${formatNombre(c)} ${devise} (calculé)`}</title></circle>)}
        </g>
      )}
    </svg>
  );
};

export const VueEnsembleCarburant = ({ jour, pleins, nature, engins, chauffeurs, origine, siteId, heure, poste }: {
  jour: string;
  pleins: Plein[] | null;
  nature: (p: Plein) => string;
  engins: Map<string, string>;
  chauffeurs: Map<string, string>;
  origine: (p: Plein) => OriginePlein | null;
  siteId: string | null;
  heure: Date | null;
  poste: PosteChoisi | null;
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
    // Mouvements valides depuis le debut du jour choisi : stock de debut et de fin.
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
  const distribJour = useMemo(() => duJour.filter((p) => p.transaction_type === 'refuel' && (!poste || origine(p)?.shift === poste.id))
    .sort((a, b) => (origine(a)?.heure ?? a.created_at ?? '').localeCompare(origine(b)?.heure ?? b.created_at ?? '')), [duJour, origine, poste]);
  const validesJour = useMemo(() => distribJour.filter((p) => nature(p) === 'fiche_validee'), [distribJour, nature]);
  const nonValides = distribJour.filter((p) => nature(p) !== 'fiche_validee');
  const litresValides = validesJour.reduce((s, p) => s + Number(p.volume_liters), 0);
  const litresAutres = nonValides.reduce((s, p) => s + Number(p.volume_liters), 0);
  const enginsServis = new Set(distribJour.map((p) => p.vehicle_id).filter(Boolean)).size;
  const enginsValides = new Set(validesJour.map((p) => p.vehicle_id).filter(Boolean)).size;
  const consoMoyenne = enginsValides > 0 ? litresValides / enginsValides : null;

  const pVeille = serie?.find((p) => p.jour === decaler(jour, -1)) ?? null;
  const ecartLitres = !poste && pVeille && pVeille.valides > 0 ? ((litresValides - pVeille.valides) / pVeille.valides) * 100 : null;
  const consoVeille = pVeille && pVeille.engins > 0 ? pVeille.valides / pVeille.engins : null;
  // Avec un shift choisi, la veille entiere n'est pas une reference comparable : pas d'ecart.
  const ecartConso = !poste && consoMoyenne !== null && consoVeille !== null && consoVeille > 0 ? ((consoMoyenne - consoVeille) / consoVeille) * 100 : null;
  const moyenneJour = serie && serie.length ? serie.reduce((s, p) => s + p.valides, 0) / serie.length : null;

  const actifs = (stocks ?? []).filter((s) => s.actif);
  const comptes = actifs.filter((s) => s.solde_litres !== null);
  const sansInventaire = actifs.length - comptes.length;
  const stockTotal = comptes.length ? comptes.reduce((s, x) => s + Number(x.solde_litres), 0) : null;
  const enAttente = actifs.reduce((s, x) => s + Number(x.mouvements_en_attente ?? 0), 0);
  const autonomie = stockTotal !== null && moyenneJour ? stockTotal / moyenneJour : null;
  // Fenetre du stock de debut et de fin : le jour, ou le shift choisi (heure locale de Guinee = UTC).
  const debutFenetre = poste ? `${jour}T${poste.debut.slice(0, 8)}` : `${jour}T00:00:00`;
  const finFenetre = poste ? `${poste.fin > poste.debut ? jour : decaler(jour, 1)}T${poste.fin.slice(0, 8)}` : `${decaler(jour, 1)}T00:00:00`;
  const idsComptes = new Set(comptes.map((s) => s.id));
  const dansStock = (mouvements ?? []).filter((m) => idsComptes.has(m.stockage_id));
  const apres = dansStock.filter((m) => m.date_mouvement >= finFenetre).reduce((s, m) => s + Number(m.variation), 0);
  const variation = dansStock.filter((m) => m.date_mouvement >= debutFenetre && m.date_mouvement < finFenetre).reduce((s, m) => s + Number(m.variation), 0);
  const stockFin = stockTotal === null || !mouvements ? null : stockTotal - apres;
  const stockDebut = stockFin === null ? null : stockFin - variation;

  const devises = new Set((livraisons ?? []).map((l) => l.devise ?? 'inconnue'));
  const devise = devises.size === 1 && !devises.has('inconnue') ? [...devises][0] : null;
  const volumeLivre = (livraisons ?? []).reduce((s, l) => s + Number(l.volume_litres), 0);
  const prixMoyen = livraisons && devise && volumeLivre > 0
    ? (livraisons ?? []).reduce((s, l) => s + Number(l.prix_litre) * Number(l.volume_litres), 0) / volumeLivre : null;
  const coutDistrib = prixMoyen !== null && distribJour.length ? litresValides * prixMoyen : null;

  const derniers = useMemo(() => [...(pleins ?? [])].filter((p) => p.transaction_date <= jour && (!poste || origine(p)?.shift === poste.id))
    .sort((a, b) => (origine(b)?.heure ?? b.created_at ?? b.transaction_date).localeCompare(origine(a)?.heure ?? a.created_at ?? a.transaction_date)).slice(0, 4), [pleins, jour, poste, origine]);
  const enLecture = pleins === null;
  const libelleJour = new Date(`${jour}T00:00:00`).toLocaleDateString('fr-FR');
  const lu = heure ? `, lu à ${heure.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}` : '';
  const periode = poste ? `shift ${poste.libelle} du ${libelleJour}` : libelleJour;
  const tout = (vers: string) => <a href={vers} className="inline-flex items-center gap-1 text-[15px] font-medium text-lien hover:underline">Tout voir <ArrowRight className="h-4 w-4" /></a>;
  const versListe = ecrireRoute({ vue: VUE_PLEINS, mode: 'liste', requete: { onglet: 'distributions' } });
  const nbAlertes = (anomalies?.length ?? 0) + (enAttente > 0 ? 1 : 0) + (nonValides.length > 0 ? 1 : 0);

  return (
    <div className="space-y-3">
      <section className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3 2xl:grid-cols-[100fr_85fr_100fr_125fr_90fr_110fr]" aria-label="Indicateurs du carburant">
        <TuileIndicateur libelle="Litres distribués (jour)" teinte="bleu" icone={<Fuel />}
          valeur={enLecture ? undefined : <>{formatNombre(litresValides)} L<Tendance pct={ecartLitres} /></>}
          detail={litresAutres > 0 ? `+${formatNombre(litresAutres)} L non validés` : undefined}
          source={`Validé : fiches FC validées, ${periode} ; les litres non validés sont hors total${lu}`} />
        <TuileIndicateur libelle="Engins servis" teinte="ciel" icone={<Truck />}
          valeur={enLecture || parc === undefined ? undefined : parc ? `${enginsServis} / ${parc}` : String(enginsServis)}
          detail={parc ? `${Math.round((enginsServis / parc) * 100)} % du parc` : 'Parc non lisible'}
          source={`Déclaré : pleins du ${periode} ; parc hors réformés (v_vehicules)${lu}`} />
        <TuileIndicateur libelle="Stock en cuve" teinte="ambre" icone={<Layers />}
          valeur={stocks === undefined ? undefined : stockTotal === null ? null : `${formatNombre(stockTotal)} L`}
          detail={stocks === null ? 'Stockages illisibles' : autonomie !== null ? `(Autonomie ≈ ${formatNombre(autonomie, 1)} jours)` : sansInventaire > 0 ? `${sansInventaire} stockage(s) sans inventaire` : undefined}
          source={`Mouvements validés depuis l'inventaire d'ouverture (v_stocks_carburant) ; autonomie : moyenne validée des sept derniers jours${lu}`} />
        <TuileIndicateur libelle="Consommation moyenne" teinte="vert" icone={<Truck />}
          valeur={enLecture ? undefined : consoMoyenne === null ? null : <>{formatNombre(consoMoyenne, 1)} <span className="text-[17px] font-bold">L / engin</span><Tendance pct={ecartConso} inverse /></>}
          source={`Validé : litres validés par engin servi, ${periode} ; tendance par rapport à la veille${lu}`} />
        <TuileIndicateur libelle="Écarts à traiter" teinte="rouge" icone={<AlertTriangle />}
          valeur={anomalies === undefined ? undefined : anomalies === null ? null : String(anomalies.length)}
          source={`Règles explicites (anomalies_carburant), pleins du mois${lu}`} vers="#/fuel-anomalies" />
        <TuileIndicateur libelle="Prix moyen (mois)" teinte="violet" icone={<Fuel />}
          valeur={livraisons === undefined ? undefined : prixMoyen === null ? null : `${formatNombre(prixMoyen)} ${devise}/L`}
          detail={livraisons && devises.size > 1 ? 'Plusieurs devises : pas de moyenne' : undefined}
          source={`Saisi au bon : prix des livraisons CBG du mois, pondéré par les volumes${lu}`} />
      </section>

      <div className="grid gap-3 xl:grid-cols-2 2xl:grid-cols-[625fr_395fr_372fr]">
        <Panneau icone={<Fuel />} titre={`Distributions du jour (${distribJour.length})`} action={tout(versListe)}>
          {enLecture ? <p className="text-sm text-texte-3">Lecture…</p> : distribJour.length === 0 ? (
            <p className="rounded-[10px] bg-surface-2 px-3 py-8 text-center text-[14px] text-texte-2">
              Aucune distribution {poste ? `sur le shift ${poste.libelle} ` : ''}le {libelleJour}. Les distributions viennent des fiches FC saisies.
            </p>
          ) : (
            <div className="max-h-[214px] overflow-auto">
              <table className="w-full whitespace-nowrap text-[13px] tracking-[-0.01em]" aria-label="Distributions du jour">
                <thead className="sticky top-0 z-10"><tr className="bg-[#f1f4f9] text-left dark:bg-surface-2 text-[13px] font-semibold text-texte">
                  <th className="rounded-l-lg py-2 pl-2 pr-1.5">#</th><th className="py-2 pr-2">Engin</th><th className="py-2 pr-2">Chauffeur</th><th className="py-2 pr-2 text-right">Litres (L)</th>
                  <th className="py-2 pr-2 text-right">Compteur <span className="text-[10px] font-normal">(km/h)</span></th><th className="py-2 pr-2">Heure</th><th className="py-2 pr-2">Statut</th><th className="rounded-r-lg py-2 pr-2 text-center">Fiche</th>
                </tr></thead>
                <tbody>
                  {distribJour.map((p, i) => {
                    const valide = nature(p) === 'fiche_validee';
                    const o = origine(p);
                    return (
                      <tr key={p.id} className="border-b border-bordure/70">
                        <td className="py-[6px] pl-2 pr-1.5 text-texte">{i + 1}</td>
                        <td className="py-[6px] pr-2 font-bold text-texte"><span className="inline-flex items-center gap-2"><Truck className="h-[18px] w-[18px] text-texte" strokeWidth={1.8} aria-hidden="true" />{engins.get(p.vehicle_id ?? '') ?? '—'}</span></td>
                        <td className="py-[6px] pr-2 text-texte" title={p.driver_id ? chauffeurs.get(p.driver_id) : undefined}>{p.driver_id ? nomAbrege(chauffeurs.get(p.driver_id)) : '—'}</td>
                        <td className="py-[6px] pr-2 text-right font-bold tabular-nums">{formatNombre(Number(p.volume_liters))}</td>
                        <td className="py-[6px] pr-2 text-right tabular-nums text-texte">{p.odometer_reading === null ? '—' : formatNombre(Number(p.odometer_reading))}</td>
                        <td className="py-[6px] pr-2 tabular-nums text-texte">{heureDe(o?.heure ?? null) ?? '—'}</td>
                        <td className="py-[6px] pr-2">
                          {valide
                            ? <span className="inline-flex items-center gap-2"><span className="h-3 w-3 rounded-full bg-[#16a34a]" aria-hidden="true" />Validée</span>
                            : <span className="inline-flex items-center gap-1.5"><span className="h-3 w-3 rounded-full border-[3px] border-[#2563eb] bg-white" aria-hidden="true" />En attente</span>}
                        </td>
                        <td className="py-[6px] pr-1 text-center">{o?.numero ? <span className="rounded-md border border-[#f5a46f] bg-[#fff3ea] px-1 py-px text-[11.5px] font-semibold tracking-[-0.02em] text-[#c2410c] dark:bg-action-doux dark:text-action-doux-texte">{o.numero}</span> : '—'}</td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          )}
        </Panneau>

        <Panneau icone={<Clock3 />} titre={<>Consommation <span className="text-[15px] font-normal">(7 derniers jours)</span></>}>
          {serie === undefined ? <div className="h-48 animate-pulse rounded-xl bg-surface-2" /> : serie === null ? (
            <p className="rounded-[10px] bg-surface-2 px-3 py-8 text-center text-[14px] text-texte-2">Série indisponible : les distributions des sept derniers jours n'ont pas pu être lues.</p>
          ) : serie.every((p) => p.valides + p.autres === 0) ? (
            <p className="rounded-[10px] bg-surface-2 px-3 py-8 text-center text-[14px] text-texte-2">Aucune distribution sur sept jours.</p>
          ) : <GraphiqueConsommation serie={serie} jour={jour} prix={prixMoyen} devise={devise} />}
        </Panneau>

        <Panneau className="xl:col-span-2 2xl:col-span-1" icone={<AlertTriangle className="text-[#dc2626]" />} titre={`Alertes et anomalies (${nbAlertes})`} action={tout('#/fuel-anomalies')}>
            {anomalies === undefined ? <p className="text-sm text-texte-3">Lecture…</p> : anomalies === null ? (
              <p className="text-[14px] text-texte-2">Contrôle indisponible.</p>
            ) : nbAlertes === 0 ? (
              <p className="rounded-[10px] bg-surface-2 px-3 py-3 text-center text-[14px] text-texte-2">Aucune anomalie : aucun plein du mois ne déclenche les règles.</p>
            ) : (
              <ul className="space-y-2">
                {anomalies.slice(0, nonValides.length > 0 || enAttente > 0 ? 1 : 2).map((a, i) => (
                  <li key={`${a.type}-${a.reference}-${i}`}>
                    <a href="#/fuel-anomalies" className="flex items-center gap-3 rounded-[10px] border-l-4 border-[#e5484d] bg-[#fdeeee] px-3 py-1 dark:bg-danger-doux">
                      <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-[#fbd9d9] text-[#dc2626] dark:bg-danger/25 dark:text-danger-texte" aria-hidden="true"><Fuel className="h-5 w-5" /></span>
                      <span className="min-w-0"><b className="block truncate text-[15px] text-texte">{LIBELLE_ANOMALIE[a.type] ?? a.type}{a.vehicle_id ? ` – ${engins.get(a.vehicle_id) ?? ''}` : ''}</b>
                        <span className="block truncate text-[13.5px] text-texte-2">{a.detail}</span></span>
                    </a>
                  </li>
                ))}
                {(nonValides.length > 0 || enAttente > 0) && (
                  <li>
                    <a href={nonValides.length > 0 ? versListe : '#/fuel-stocks'} className="flex items-center gap-3 rounded-[10px] border-l-4 border-[#f59e0b] bg-[#fff6e8] px-3 py-1 dark:bg-attention-doux">
                      <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-[#fde9c8] text-[#d97706] dark:bg-attention/25 dark:text-attention-texte" aria-hidden="true"><AlertTriangle className="h-5 w-5" /></span>
                      <span className="min-w-0">
                        <b className="block truncate text-[15px] text-texte">Validation en attente{nonValides.length === 1 && origine(nonValides[0])?.numero ? ` – ${origine(nonValides[0])?.numero}` : ''}</b>
                        <span className="block truncate text-[13.5px] text-texte-2">
                          {nonValides.length > 0
                            ? `${nonValides.length === 1 ? 'Distribution non validée' : `${nonValides.length} distributions non validées`}${nonValides.length === 1 && nonValides[0].vehicle_id ? ` (${engins.get(nonValides[0].vehicle_id) ?? ''})` : ''}`
                            : `${enAttente} mouvement(s) de cuve à valider`}
                        </span>
                      </span>
                    </a>
                  </li>
                )}
              </ul>
            )}
          <h3 className="mb-2 mt-2.5 flex items-center gap-2.5 text-[18px] font-bold leading-tight tracking-tight text-texte">
            <Wrench className="h-6 w-6 text-action" aria-hidden="true" />Actions rapides
          </h3>
            <div className="grid grid-cols-4 gap-2">
              {([
                [routeSaisieFiche(VUE_PLEINS), <Fuel key="s" />, 'Saisir une distribution'],
                [ecrireRoute({ vue: 'livraisons-cbg', mode: 'nouveau' }), <Truck key="l" />, 'Enregistrer une livraison'],
                ['#/fuel-stocks', <Layers key="c" />, 'Contrôler le stock'],
                [routeImpressionFicheCarburant(), <Printer key="p" />, 'Imprimer une fiche'],
              ] as [string, ReactNode, string][]).map(([href, icone, texte]) => (
                <a key={texte} href={href} className="flex flex-col items-center justify-center gap-1 rounded-[10px] border border-bordure bg-surface px-0.5 py-1.5 text-center text-[12.5px] leading-tight tracking-[-0.01em] text-texte shadow-carte hover:border-action">
                  <span className="text-[#1f6fe5] dark:text-info-texte [&>svg]:h-6 [&>svg]:w-6" aria-hidden="true">{icone}</span>{texte}
                </a>
              ))}
            </div>
        </Panneau>
      </div>

      <div className="grid gap-3 xl:grid-cols-3 2xl:grid-cols-[460fr_395fr_535fr]">
        <Panneau icone={<BarChart3 />} titre="Performance carburant (jour)">
          <div className="flex flex-wrap items-start justify-between gap-1 2xl:flex-nowrap">
            <Jauge pct={parc ? (enginsServis / parc) * 100 : null} texte={parc ? `${Math.round((enginsServis / parc) * 100)} %` : '—'} legende="Taux de distribution (parc)" couleur="#16a34a" />
            <Jauge pct={!poste && consoMoyenne !== null && consoVeille ? Math.min(100, (consoMoyenne / (2 * consoVeille)) * 100) : null}
              texte={consoMoyenne === null ? '—' : `${formatNombre(consoMoyenne, 1)} L`} legende="Consommation moyenne / engin" couleur="#3b82f6" />
            <Jauge pct={ecartConso === null ? null : Math.min(100, Math.abs(ecartConso))} texte={ecartConso === null ? '—' : `${ecartConso > 0 ? '+' : ''}${formatNombre(ecartConso, 0)} %`}
              legende="Écart vs référence (veille)" couleur="#8b5cf6" />
          </div>
        </Panneau>
        <Panneau icone={<Layers />} titre={poste ? 'Chiffres clés du shift' : 'Chiffres clés du jour'}>
          <dl className="divide-y divide-bordure/70">
            <Ligne icone={<Fuel />} libelle="Litres distribués" valeur={enLecture ? null : `${formatNombre(litresValides)} L`} />
            <Ligne icone={<Wallet />} libelle="Coût des distributions" valeur={coutDistrib === null ? null : <span title="Calculé : litres validés x prix moyen livré du mois">{formatNombre(coutDistrib)} {devise}</span>} />
            <Ligne icone={<Fuel />} libelle={poste ? 'Stock début de shift' : 'Stock début de journée'} valeur={stockDebut === null ? null : `${formatNombre(stockDebut)} L`} />
            <Ligne icone={<BarChart3 />} libelle={poste ? 'Stock fin de shift' : 'Stock fin de journée'} valeur={stockFin === null ? null : `${formatNombre(stockFin)} L`} />
            <Ligne icone={<Truck />} libelle="Variations de stock" valeur={stockFin === null ? null : `${variation > 0 ? '+' : variation < 0 ? '−' : ''}${formatNombre(Math.abs(variation))} L`} />
          </dl>
        </Panneau>
        <Panneau icone={<Clock3 />} titre="Derniers mouvements" action={tout(versListe)}>
          {enLecture ? <p className="text-sm text-texte-3">Lecture…</p> : derniers.length === 0 ? <p className="text-[14px] text-texte-2">Aucun mouvement ce mois-ci.</p> : (
            <ol className="divide-y divide-bordure/70">
              {derniers.map((p) => {
                const valide = nature(p) === 'fiche_validee';
                const o = origine(p);
                const quand = heureDe(o?.heure ?? p.created_at) ?? new Date(`${p.transaction_date}T00:00:00`).toLocaleDateString('fr-FR');
                return (
                  <li key={p.id} className="flex items-center gap-4 py-[6px] text-[15px]">
                    <span className="w-11 shrink-0 tabular-nums text-texte">{quand}</span>
                    <span className={`h-3 w-3 shrink-0 rounded-full ${valide ? 'bg-[#16a34a]' : 'bg-[#2563eb]'}`} aria-hidden="true" />
                    <span className="min-w-0 truncate font-semibold text-texte">
                      {p.transaction_type === 'tank_fill' ? 'Réception en cuve' : 'Distribution'}
                      {p.vehicle_id ? ` – ${engins.get(p.vehicle_id) ?? ''}` : ''} ({formatNombre(Number(p.volume_liters))} L){o?.numero ? ` – ${o.numero}` : ''} ({valide ? 'validée' : 'en attente'})
                    </span>
                  </li>
                );
              })}
            </ol>
          )}
        </Panneau>
      </div>
      <Provenance heure={heure} source={`Période : ${periode}. Litres : fiches de distribution (FC) validées, les non validées hors total. Stocks : mouvements validés (v_stocks_carburant, mouvements_carburant). Prix : livraisons CBG du mois, pondéré. Coût : litres validés × prix moyen livré (calculé). Écarts : règles anomalies_carburant.`} />
    </div>
  );
};
