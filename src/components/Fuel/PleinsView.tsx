import { useCallback, useEffect, useMemo, useState } from 'react';
import { ChevronDown, Fuel, Layers, Plus, Printer, Wallet } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { formatNombre } from '../Dashboard/indicateurs';
import { PageListe } from '../ui/PageListe';
import { Panneau, Provenance } from '../ui/Panneau';
import { useRoute } from '../ui/routeur';
import { LienFiche } from '../Fiches/socle/LienFiche';
import { SaisieFiche } from '../Fiches/socle/SaisieFiche';
import { routeImpressionFicheCarburant, routeSaisieFiche } from '../Fiches/socle/socle';
import { ImpressionFicheCarburant } from './ImpressionFicheCarburant';
import type { ColonneListe, FiltreListe } from '../ui/liste';
import { PLAFOND_EXPORT, lireTout } from '../ui/listeServeur';
import { paginable } from '../ui/requeteListe';
import { ParcoursCarburant } from './ParcoursCarburant';
import { VUE_PLEINS } from './carburant';
import { ValeurVerite } from '../ui/Verite';
import { natureCarburantFiche, veriteCarburant } from '../ui/niveauxVerite';
import { COLONNES_PLEIN, FichePlein, type Plein } from './PagesPlein';
import { AideEcran } from '../ui/AideEcran';
import { VueEnsembleCarburant, type OriginePlein } from './VueEnsembleCarburant';
import { TuileIndicateur } from '../ui/TuileIndicateur';
import { TitreModule } from '../ui/TitreModule';

// Pleins et remplissages de cuve (D-030, D-062) au standard des pages
// (D-090) : liste du mois, fiche d'un plein (mouvement de cuve lie,
// historique). Une seule porte pour distribuer (D-140) : la fiche de
// distribution FC, imprimee depuis la cuve ou depuis cet ecran, saisie au
// gabarit unique et validee par une autre personne (socle D-138). La saisie
// directe d'un plein (saisir_plein) est retiree de l'interface ; la fonction
// serveur reste (aucun autre ecran ne l'appelle). Le prix est porte par les
// livraisons CBG, jamais saisi sur un plein. Un plein ne se modifie pas : la
// distribution d'une cuve s'annule par un contre-mouvement dans le registre.

export const PleinsView = () => {
  const route = useRoute();
  if (route.vue === VUE_PLEINS && route.mode === 'action' && route.id === 'fiche' && route.action === 'saisir') {
    return <SaisieFiche vue={VUE_PLEINS} numeroInitial={route.requete.numero ?? ''} />;
  }
  if (route.vue === VUE_PLEINS && route.mode === 'action' && route.id === 'fiche' && route.action === 'imprimer') {
    return <ImpressionFicheCarburant cuveInitiale={route.requete.cuve ?? ''} />;
  }
  if (route.vue !== VUE_PLEINS || route.mode === 'liste') return <ListePleins />;
  if (route.mode === 'nouveau') return <SaisieDirecteRetiree />;
  return <FichePlein id={route.id ?? ''} />;
};

// Ancienne adresse « Saisir un plein » : renvoi vers la fiche de distribution.
const SaisieDirecteRetiree = () => (
  <Panneau titre="Saisie directe d'un plein retirée">
    <p className="text-sm text-texte-2">Chaque plein passe par la fiche de distribution de carburant (FC) : imprimer la feuille, la faire remplir et signer, la saisir, puis la faire valider par une autre personne.</p>
    <div className="mt-3 flex flex-wrap gap-2">
      <a href={routeImpressionFicheCarburant()} className="rounded-lg bg-action-survol px-3 py-2 text-sm font-semibold text-action-texte">Imprimer une fiche de distribution</a>
      <a href={routeSaisieFiche(VUE_PLEINS)} className="rounded-lg border border-bordure px-3 py-2 text-sm font-semibold text-texte-2">Saisir une fiche</a>
    </div>
  </Panneau>
);

interface OrigineFiche { fuel_transaction_id: string; fiche_id: string; distribue_le: string | null; fiches_terrain: { numero: string; etat: string; shift_id: string | null } | null }
interface Shift { id: string; name: string; display_name: string | null; start_time: string; end_time: string }

const moisCourant = () => new Date().toISOString().slice(0, 7);
const jourCourant = () => new Date().toISOString().slice(0, 10);
// Mois et jour choisis pendant la session : le retour a l'ecran les conserve.
let moisMemorise = '';
let jourMemorise = '';

// Deux onglets (maquette D-286) : « Vue d'ensemble » d'un jour choisi, et
// « Distributions », la liste du mois (adresse ?onglet=distributions).
const ListePleins = () => {
  const route = useRoute();
  const ongletListe = route.requete.onglet === 'distributions';
  const [jour, setJourEtat] = useState(() => jourMemorise || jourCourant());
  const { hasPermission } = useAuth();
  const { siteId, sites } = useSite();
  const peutEcrire = hasPermission('fuel', 'create') || hasPermission('fuel', 'edit');
  const [mois, setMoisEtat] = useState(() => moisMemorise || moisCourant());
  const setMois = (m: string) => { moisMemorise = m; setMoisEtat(m); };
  const setJour = (j: string) => { if (!/^\d{4}-\d{2}-\d{2}$/.test(j)) return; jourMemorise = j; setJourEtat(j); setMois(j.slice(0, 7)); };
  // En vue d'ensemble, le mois lu est celui du jour choisi.
  useEffect(() => { if (!ongletListe && mois !== jour.slice(0, 7)) setMois(jour.slice(0, 7)); }, [ongletListe, jour, mois]);
  const [pleins, setPleins] = useState<Plein[] | null>(null);
  const [engins, setEngins] = useState<Map<string, string>>(new Map());
  const [chauffeurs, setChauffeurs] = useState<Map<string, string>>(new Map());
  const [fiches, setFiches] = useState<Map<string, OrigineFiche>>(new Map());
  const [origineLue, setOrigineLue] = useState(true);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  // Filtre « Tous les postes » (maquette) : le shift de la fiche FC d'origine.
  const [shifts, setShifts] = useState<Shift[]>([]);
  const [poste, setPoste] = useState('');
  useEffect(() => {
    void supabase.from('work_shifts').select('id, name, display_name, start_time, end_time').order('shift_order')
      .then(({ data }) => setShifts((data ?? []) as Shift[]));
  }, []);

  const charger = useCallback(async () => {
    if (!/^\d{4}-\d{2}$/.test(mois)) return;
    const [a, m] = mois.split('-').map(Number);
    const fin = `${mois}-${String(new Date(a, m, 0).getDate()).padStart(2, '0')}`;
    // Le mois est lu en entier, par lots (T2-17) : les totaux ne portent jamais sur une liste amputee
    // par la limite de 1 000 lignes du serveur.
    const pleinsDuMois = () => {
      let q = supabase.from('fuel_transactions').select(COLONNES_PLEIN)
        .gte('transaction_date', `${mois}-01`).lte('transaction_date', fin)
        .order('transaction_date', { ascending: false });
      if (siteId) q = q.eq('site_id', siteId);
      return paginable<Plein>(q);
    };
    const [p, v, d, o] = await Promise.all([
      lireTout(pleinsDuMois),
      supabase.from('vehicles').select('id, registration').order('registration'),
      supabase.from('drivers').select('id, name').order('name'),
      // Origine : ligne de fiche qui porte la transaction (D-140, LienFiche).
      lireTout(() => paginable<OrigineFiche>(supabase.from('fiches_carburant_lignes').select('fuel_transaction_id, fiche_id, distribue_le, fiches_terrain(numero, etat, shift_id)')
        .not('fuel_transaction_id', 'is', null).gte('distribue_le', `${mois}-01T00:00:00Z`).lte('distribue_le', `${fin}T23:59:59Z`))),
    ]);
    setFiches(new Map(o.lignes.map((x) => [x.fuel_transaction_id, x])));
    setOrigineLue(!o.erreur);
    setErreur(p.erreur ? `Pleins indisponibles : ${p.erreur}`
      : p.plafonne ? `Plus de ${PLAFOND_EXPORT.toLocaleString('fr-FR')} mouvements ce mois-ci : liste et totaux incomplets, filtrez par site.`
        : o.erreur ? `Origine des pleins indisponible : ${o.erreur}` : '');
    setPleins(p.erreur ? null : p.lignes);
    setEngins(new Map(((v.data ?? []) as { id: string; registration: string }[]).map((x) => [x.id, x.registration])));
    setChauffeurs(new Map(((d.data ?? []) as { id: string; name: string }[]).map((x) => [x.id, x.name])));
    setHeure(new Date());
  }, [mois, siteId]);
  useEffect(() => { charger(); }, [charger]);

  const nomSite = useMemo(() => new Map(sites.map((s) => [s.id, s.name])), [sites]);
  // Lot T4 (D-211 proposee) : niveau de chaque volume selon sa fiche d'origine ;
  // les litres valides et les autres ne sont jamais additionnes.
  const nature = useCallback((x: Plein) => {
    const o = fiches.get(x.id);
    return natureCarburantFiche(o?.fiches_terrain?.etat, Boolean(o), origineLue);
  }, [fiches, origineLue]);
  const totaux = useMemo(() => {
    const l = pleins ?? [];
    const distrib = l.filter((x) => x.transaction_type === 'refuel');
    const valides = distrib.filter((x) => nature(x) === 'fiche_validee');
    return {
      litres: valides.reduce((s, x) => s + Number(x.volume_liters), 0),
      litresAutres: distrib.filter((x) => nature(x) !== 'fiche_validee').reduce((s, x) => s + Number(x.volume_liters), 0),
      cout: distrib.some((x) => x.total_cost === null) ? null : distrib.reduce((s, x) => s + Number(x.total_cost), 0),
      cuves: l.filter((x) => x.transaction_type === 'tank_fill').reduce((s, x) => s + Number(x.volume_liters), 0),
    };
  }, [pleins, nature]);

  const colonnes = useMemo<ColonneListe<Plein>[]>(() => [
    { id: 'date', libelle: 'Date', valeur: (x) => x.transaction_date, rendu: (x) => new Date(`${x.transaction_date}T00:00:00`).toLocaleDateString('fr-FR') },
    { id: 'reference', libelle: 'Référence', valeur: (x) => x.reference, rendu: (x) => <span className="font-mono text-xs">{x.reference}</span> },
    { id: 'type', libelle: 'Type', valeur: (x) => (x.transaction_type === 'refuel' ? 'Plein' : 'Remplissage cuve'), masquee: true },
    { id: 'engin', libelle: 'Engin', valeur: (x) => (x.transaction_type === 'tank_fill' ? `Cuve · ${x.site_id ? nomSite.get(x.site_id) ?? '' : ''}` : engins.get(x.vehicle_id ?? '') ?? null) },
    { id: 'chauffeur', libelle: 'Chauffeur', valeur: (x) => (x.driver_id ? chauffeurs.get(x.driver_id) ?? null : null) },
    { id: 'litres', libelle: 'Litres', valeur: (x) => Number(x.volume_liters), alignement: 'droite',
      rendu: (x) => <ValeurVerite valeur={x.volume_liters === null ? null : Number(x.volume_liters)} unite="L" decimales={0} gras={false}
        verite={veriteCarburant(nature(x))} source="fuel_transactions, fiche d'origine (fiches_carburant_lignes)" /> },
    { id: 'fiabilite', libelle: 'Fiabilité', valeur: (x) => veriteCarburant(nature(x)).libelle, masquee: true },
    { id: 'prix', libelle: 'Prix / L', valeur: (x) => x.unit_price, rendu: (x) => (x.unit_price === null ? '—' : formatNombre(Number(x.unit_price))), alignement: 'droite' },
    { id: 'montant', libelle: 'Montant', valeur: (x) => x.total_cost, rendu: (x) => (x.total_cost === null ? '—' : formatNombre(Number(x.total_cost))), alignement: 'droite' },
    { id: 'site', libelle: 'Site', valeur: (x) => (x.site_id ? nomSite.get(x.site_id) ?? null : null), masquee: true },
    { id: 'compteur', libelle: 'Compteur', valeur: (x) => x.odometer_reading, masquee: true },
    { id: 'origine', libelle: 'Origine', valeur: (x) => fiches.get(x.id)?.fiches_terrain?.numero ?? ([x.notes, x.supplier].filter(Boolean).join(' · ') || null),
      rendu: (x) => {
        const o = fiches.get(x.id);
        return o?.fiches_terrain
          ? <LienFiche ficheId={o.fiche_id} numero={o.fiches_terrain.numero} peutEcrire={peutEcrire} />
          : <span className="text-texte-2">{[x.notes, x.supplier].filter(Boolean).join(' · ') || '—'}</span>;
      } },
  ], [engins, chauffeurs, nomSite, fiches, peutEcrire, nature]);
  const filtres = useMemo<FiltreListe<Plein>[]>(() => [
    { id: 'type', libelle: 'Type', options: [{ valeur: 'refuel', libelle: 'Plein' }, { valeur: 'tank_fill', libelle: 'Remplissage cuve' }], correspond: (x, v) => x.transaction_type === v },
  ], []);

  const origine = useCallback((x: Plein): OriginePlein | null => {
    const o = fiches.get(x.id);
    return o ? { numero: o.fiches_terrain?.numero ?? null, heure: o.distribue_le, shift: o.fiches_terrain?.shift_id ?? null } : null;
  }, [fiches]);

  if (!ongletListe) {
    const shiftChoisi = shifts.find((x) => x.id === poste) ?? null;
    return (
      <div className="space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <TitreModule balise="h1" titre={<>Carburant <span className="font-normal">– Distribution aux engins</span></>}
            sousTitre="Gestion des distributions de carburant, du suivi des consommations et des validations." />
          <div className="flex flex-wrap items-center gap-3">
            <input type="date" value={jour} max={jourCourant()} onChange={(e) => setJour(e.target.value)} aria-label="Jour"
              className="h-10 w-[170px] rounded-[10px] border border-bordure bg-surface px-3 text-[16px] font-medium text-texte shadow-carte" />
            <label className="relative">
              <span className="sr-only">Poste</span>
              <select value={poste} onChange={(e) => setPoste(e.target.value)} title="Filtre sur le shift porté par la fiche de distribution (FC)"
                className="h-10 w-[205px] appearance-none rounded-[10px] border border-bordure bg-surface pl-3.5 pr-9 text-[16px] text-texte shadow-carte">
                <option value="">Tous les postes</option>
                {shifts.map((x) => <option key={x.id} value={x.id}>{x.display_name || x.name} ({x.start_time.slice(0, 5)} – {x.end_time.slice(0, 5)})</option>)}
              </select>
              <ChevronDown className="pointer-events-none absolute right-3 top-1/2 h-5 w-5 -translate-y-1/2 text-texte" aria-hidden="true" />
            </label>
            {peutEcrire && (
              <a href={routeSaisieFiche(VUE_PLEINS)} className="flex h-10 items-center gap-2.5 rounded-[10px] bg-action px-5 text-[16px] font-semibold text-white shadow-[0_6px_14px_rgba(234,97,2,0.3)] hover:bg-action-survol">
                <Plus className="h-5 w-5" strokeWidth={2.4} /> Saisir une distribution
              </a>
            )}
          </div>
        </div>
        <ParcoursCarburant vue={VUE_PLEINS} />
        {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">{erreur}</p>}
        <VueEnsembleCarburant jour={jour} pleins={pleins} nature={nature} engins={engins} chauffeurs={chauffeurs}
          origine={origine} siteId={siteId} heure={heure}
          poste={shiftChoisi ? { id: shiftChoisi.id, libelle: shiftChoisi.display_name || shiftChoisi.name, debut: shiftChoisi.start_time, fin: shiftChoisi.end_time } : null} />
      </div>
    );
  }

  return (
    <div className="space-y-6">
      <PageListe
        vue={VUE_PLEINS}
        titre="Carburant : distributions"
        sousTitre="Liste du mois : chaque plein vient d'une fiche de distribution (FC) validée ; prix et factures suivis dans « Livraisons CBG »"
        aide={<AideEcran vue="fuel" />}
        lignes={pleins}
        erreur={erreur}
        colonnes={colonnes}
        filtres={filtres}
        placeholderRecherche="Rechercher une référence, un engin, un chauffeur..."
        cle={(x) => x.id}
        libelleOuverture={(x) => `Fiche ${x.reference}`}
        actions={<>
          <input type="month" value={mois} onChange={(e) => setMois(e.target.value)} aria-label="Mois" className="rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm" />
          <a href={routeImpressionFicheCarburant()} className="flex items-center gap-2 rounded-xl border border-bordure bg-surface px-4 py-2 text-sm font-semibold text-texte-2 shadow-sm hover:bg-surface-2">
            <Printer className="h-4 w-4" /> Imprimer une fiche
          </a>
          {peutEcrire && (
            <a href={routeSaisieFiche(VUE_PLEINS)} className="flex items-center gap-2 rounded-xl bg-action px-4 py-2 text-sm font-bold text-action-texte shadow hover:bg-action-survol">
              <Plus className="h-4 w-4" /> Saisir une distribution
            </a>
          )}
        </>}
        synthese={(<div className="space-y-5">
          <ParcoursCarburant vue={VUE_PLEINS} onglet="distributions" />
          <section className="grid grid-cols-1 gap-3 sm:grid-cols-3" aria-label="Synthèse des pleins">
            <TuileIndicateur libelle="Litres distribués aux engins (validés)" teinte="bleu" icone={<Fuel className="h-5 w-5" />}
              valeur={pleins ? `${formatNombre(totaux.litres)} L` : undefined}
              detail={pleins && totaux.litresAutres > 0 ? <span className="font-medium text-attention-texte">Hors total : {formatNombre(totaux.litresAutres)} L déclarés ou non validés</span> : 'Mois choisi, fiches FC validées'} />
            <TuileIndicateur libelle="Coût des distributions" teinte="violet" icone={<Wallet className="h-5 w-5" />}
              valeur={pleins ? (totaux.cout === null || totaux.cout === 0 ? null : formatNombre(totaux.cout)) : undefined}
              detail="Montant des pleins du mois ; la devise n'est pas portée par le plein" />
            <TuileIndicateur libelle="Litres reçus en cuve" teinte="ambre" icone={<Layers className="h-5 w-5" />}
              valeur={pleins ? `${formatNombre(totaux.cuves)} L` : undefined} detail="Remplissages de cuve du mois" />
          </section>
        </div>)}
        nomExport={`pleins-${mois}`}
        vide={{ message: 'Aucun mouvement ce mois-ci', detail: 'Imprimez une fiche de distribution, faites-la remplir, saisissez-la puis faites-la valider.' }}
        onActualiser={charger}
        provenance={<Provenance source="transactions carburant (fiches de distribution validées ; saisies unitaires antérieures)" heure={heure} />}
      />
    </div>
  );
};
