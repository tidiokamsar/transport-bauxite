import { useEffect, useMemo, useState, type ReactNode } from 'react';
import { CircleDot, Plus, QrCode } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { PageListe } from '../ui/PageListe';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { BarresTableauDeBord } from '../ui/BarresTableauDeBord';
import { useRoute } from '../ui/routeur';
import type { ColonneListe, FiltreListe } from '../ui/liste';
import { ETATS_PNEU, etatAffiche, texteKm, type EtatPneu } from './pneus';
import { Douchette } from './communsPneus';
import {
  ESPACES_PNEUS, VUE_PNEUS, droitsPneus, estEspace, gnf, indicateur, lireIdRoute, nombre, routeEspace, routeSaisie,
  useLecture, useRegistre, type EspacePneus, type PneuLigne,
} from './socle';
import {
  EspaceAnomalies, EspaceCouts, EspaceInspections, EspaceMaintenance, EspaceMontage, EspaceParametrage, EspacePerformance, EspaceStocks,
} from './EspacesPneus';
import { DetailPneu } from './DetailPneu';
import { ActionPneu } from './ActionPneu';
import { FormulairePneus } from './FormulairesPneu';
import { BoutonsFichesPneus, PageFichePneus } from './FichesPneus';
import { EtiquettesPneus } from './EtiquettesPneus';
import { BoutonScanner } from '../Scan/Scanner';
import { routeEtiquettesPneus } from '../Scan/codesScan';
import { classesBouton } from '../ui/classesBouton';
import { TexteErreur } from '../ui/Etats';
import { TitreModule } from '../ui/TitreModule';
import { TuileIndicateur } from '../ui/TuileIndicateur';
import type { TeinteCarte } from '../ui/CarteIndicateur';

// Gestion des pneus (D-052, D-091) au standard des pages (D-090) : dix
// espaces sous l'entree de menu Pneus (#/tires?espace=...), fiche du pneu
// (#/tires/<id>), saisies (#/tires/nouveau?objet=...), actions metier
// (#/tires/<id>/<action>). Remplace l'ancien ecran a fenetres. Fiches FPN et
// FPM (D-172) : #/tires/fiche/imprimer?fiche=fpn|fpm et #/tires/fiche/saisir.

export const PneusView = () => {
  const route = useRoute();
  if (route.vue === VUE_PNEUS && route.mode === 'action' && route.id === 'fiche' && (route.action === 'imprimer' || route.action === 'saisir')) {
    return <PageFichePneus action={route.action} requete={route.requete} />;
  }
  // D-219 : etiquettes QR (#/tires/etiquettes/imprimer, ?pneu=<id> pour une seule).
  if (route.vue === VUE_PNEUS && route.mode === 'action' && route.id === 'etiquettes' && route.action === 'imprimer') {
    return <EtiquettesPneus pneu={route.requete.pneu || undefined} />;
  }
  if (route.vue !== VUE_PNEUS || route.mode === 'liste') return <EspacesPneus requete={route.vue === VUE_PNEUS ? route.requete : {}} />;
  if (route.mode === 'nouveau') return <FormulairePneus objet={route.requete.objet ?? 'carcasse'} requete={route.requete} />;
  const cible = lireIdRoute(route.id ?? '');
  if (route.mode === 'modifier') return <FormulairePneus objet="correction" id={cible.id} requete={route.requete} />;
  if (route.mode === 'action' && route.action) return <ActionPneu idRoute={route.id ?? ''} action={route.action} requete={route.requete} />;
  if (cible.prefixe === 'engin') return <EspacesPneus requete={{ espace: 'montage', engin: cible.id }} />;
  if (cible.prefixe) return <EspacesPneus requete={{ espace: 'parametrage' }} />;
  return <DetailPneu id={cible.id} />;
};

// Espace ouvert pendant la session : les filtres de PageListe reecrivent la
// requete de l'adresse, l'espace est donc garde ici (comme Stock).
let dernierEspace: EspacePneus = 'tableau';

const EspacesPneus = ({ requete }: { requete: Record<string, string> }) => {
  const { hasPermission, profile } = useAuth();
  const droits = droitsPneus(hasPermission, profile?.role);
  const [espace, setEspace] = useState<EspacePneus>(() => (estEspace(requete.espace) ? requete.espace : dernierEspace));
  useEffect(() => { if (estEspace(requete.espace)) setEspace(requete.espace); }, [requete.espace]);
  useEffect(() => { dernierEspace = espace; }, [espace]);

  const contenu: Record<EspacePneus, ReactNode> = {
    tableau: <TableauDeBord droits={droits} />,
    registre: <Registre droits={droits} />,
    montage: <EspaceMontage droits={droits} engin={requete.engin} />,
    inspections: <EspaceInspections droits={droits} />,
    maintenance: <EspaceMaintenance droits={droits} />,
    stocks: <EspaceStocks />,
    anomalies: <EspaceAnomalies droits={droits} />,
    performance: <EspacePerformance />,
    couts: <EspaceCouts />,
    parametrage: <EspaceParametrage droits={droits} />,
  };

  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <TitreModule balise="h1" titre="Pneus" icone={<CircleDot />} sousTitre="Gestion du parc pneumatique : état, interventions, coûts et durée de vie." />
        <BoutonsFichesPneus />
      </div>
      <nav aria-label="Espaces du module Pneus" className="flex flex-wrap gap-1 border-b border-bordure">
        {ESPACES_PNEUS.map(([e, libelle]) => (
          <a key={e} href={routeEspace(e)} aria-current={e === espace ? 'page' : undefined} onClick={() => setEspace(e)}
            className={`-mb-px rounded-t-lg border-b-2 px-3 py-2 text-sm font-semibold ${e === espace ? 'border-orange-600 text-action-doux-texte' : 'border-transparent text-texte-3 hover:text-texte'}`}>
            {libelle}
          </a>
        ))}
      </nav>
      {contenu[espace]}
    </div>
  );
};

// ---------------------------------------------------------------- 1. tableau de bord

const TEINTE_TUILE: Record<string, TeinteCarte> = {
  Parc: 'bleu', Montés: 'vert', Disponibles: 'bleu', 'À décider': 'orange', 'En intervention': 'bleu', Réformés: 'violet',
  'À surveiller': 'ambre', Immobilisants: 'rouge', 'Inspections en retard': 'bleu',
};
const Tuile = ({ libelle, valeur, detail, vers, alerte }: { libelle: string; valeur: ReactNode; detail?: string; vers: string; alerte?: boolean }) => (
  <TuileIndicateur libelle={libelle} valeur={valeur} detail={detail} vers={vers} icone={<CircleDot className="h-5 w-5" />}
    teinte={alerte ? 'rouge' : TEINTE_TUILE[libelle] ?? (/co[uû]t/i.test(libelle) ? 'vert' : 'bleu')} />
);

const TableauDeBord = ({ droits }: { droits: ReturnType<typeof droitsPneus> }) => {
  const r = useRegistre();
  const couts = useLecture<{ montant: number | null; date_cout: string | null }>(
    () => supabase.from('v_pneus_couts').select('montant, date_cout'), 'coûts des pneus');
  const ind = useLecture<{ cout_total: number | null; km: number | null; heures: number | null; tonnes: number | null; cout_km: number | null; cout_heure: number | null; cout_tonne: number | null }>(
    () => supabase.from('v_pneus_indicateurs').select('cout_total, km, heures, tonnes, cout_km, cout_heure, cout_tonne'), 'indicateurs des pneus');
  const p = r.pneus.lignes;
  if (r.erreur && !p) return <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{r.erreur}</TexteErreur></p>;
  if (!p) return <p role="status" className="py-8 text-center text-sm text-texte-3">Chargement…</p>;

  const reels = p.filter((x) => !r.annuleReception.has(x.id));
  const compte = (etat: EtatPneu) => reels.filter((x) => x.status === etat).length;
  const aSurveiller = reels.filter((x) => r.alertesParPneu.has(x.id)).length;
  const inspectionsRetard = reels.filter((x) => (r.alertesParPneu.get(x.id) ?? []).some((a) => a.regle === 'pneu_inspection_retard')).length;
  const immobilisants = reels.filter((x) => r.proposes.has(x.id) || (r.alertesParPneu.get(x.id) ?? []).some((a) => a.regle === 'pneu_defaut_critique')).length;
  const connus = (couts.lignes ?? []).filter((c) => c.montant !== null);
  const inconnus = (couts.lignes ?? []).length - connus.length;
  const coutsMensuels = new Map<string, number>();
  for (const { date_cout, montant } of connus) {
    if (date_cout == null || !Number.isFinite(Number(montant))) continue;
    const mois = date_cout.slice(0, 7);
    coutsMensuels.set(mois, (coutsMensuels.get(mois) ?? 0) + Number(montant));
  }
  const alertes = [...r.alertesParPneu.values()].flat();
  // Ratio flotte sur les seuls pneus dont l'indicateur est calcule par le serveur.
  const ratio = (cle: 'km' | 'heures' | 'tonnes', indic: 'cout_km' | 'cout_heure' | 'cout_tonne', unite: string) => {
    const l = (ind.lignes ?? []).filter((x) => x[indic] !== null && x.cout_total !== null && (x[cle] ?? 0) > 0);
    if (!l.length) return { valeur: 'Données insuffisantes', detail: 'Aucun pneu avec coût et activité complets' };
    const total = l.reduce((s, x) => s + Number(x.cout_total), 0) / l.reduce((s, x) => s + Number(x[cle]), 0);
    return { valeur: nombre(total, unite) ?? '', detail: `Sur ${l.length} pneu${l.length > 1 ? 's' : ''} aux données complètes` };
  };
  const km = ratio('km', 'cout_km', 'GNF/km');
  const h = ratio('heures', 'cout_heure', 'GNF/h');
  const t = ratio('tonnes', 'cout_tonne', 'GNF/t');
  const reg = (f: Record<string, string>) => routeEspace('registre', f);

  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div className="flex flex-wrap items-center gap-2">
          <Douchette />
          <BoutonScanner contexte="pneu" />
        </div>
      </div>
      {r.erreur && <p role="alert" className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte"><TexteErreur>{r.erreur}</TexteErreur></p>}
      <div className="grid grid-cols-2 gap-3 md:grid-cols-4 xl:grid-cols-6">
        <Tuile libelle="Parc" valeur={reels.filter((x) => x.status !== 'retired').length} detail="Hors réformés" vers={reg({ 'f.parc': 'oui' })} />
        <Tuile libelle="Montés" valeur={compte('active')} vers={reg({ 'f.etat': 'active' })} />
        <Tuile libelle="Disponibles" valeur={compte('stored')} detail="En stock, réutilisables" vers={reg({ 'f.etat': 'stored' })} />
        <Tuile libelle="À décider" valeur={compte('damaged')} vers={reg({ 'f.etat': 'damaged' })} />
        <Tuile libelle="En intervention" valeur={compte('en_intervention')} vers={routeEspace('maintenance')} />
        <Tuile libelle="Réformés" valeur={compte('retired')} vers={reg({ 'f.etat': 'retired' })} />
        <Tuile libelle="À surveiller" valeur={r.alertes ? aSurveiller : '…'} detail="Pneus avec alerte active" vers={reg({ 'f.alerte': 'oui' })} alerte={aSurveiller > 0} />
        <Tuile libelle="Immobilisants" valeur={r.alertes ? immobilisants : '…'} detail="Défaut critique ou proposition ouverte" vers={routeEspace('anomalies')} alerte={immobilisants > 0} />
        <Tuile libelle="Inspections en retard" valeur={r.alertes ? inspectionsRetard : '…'} vers={reg({ 'f.alerte': 'pneu_inspection_retard' })} alerte={inspectionsRetard > 0} />
        <Tuile libelle="Coûts enregistrés des pneus" valeur={couts.lignes ? (connus.length ? gnf(connus.reduce((s, c) => s + Number(c.montant), 0)) ?? '' : 'Données insuffisantes') : '…'}
          detail={inconnus ? `${inconnus} coût${inconnus > 1 ? 's' : ''} non renseigné${inconnus > 1 ? 's' : ''}` : 'Montants renseignés dans le registre des coûts pneus'} vers={routeEspace('couts')} />
        <Tuile libelle="Coût / km" valeur={ind.lignes ? km.valeur : '…'} detail={km.detail} vers={routeEspace('couts')} />
        <Tuile libelle="Coût / heure" valeur={ind.lignes ? h.valeur : '…'} detail={h.detail} vers={routeEspace('couts')} />
      </div>
      <div className="grid gap-3 xl:grid-cols-3">
        <BarresTableauDeBord titre="État des pneus du parc" anneau valeurs={Object.entries(ETATS_PNEU)
          .map(([etat, statut]) => ({ libelle: statut.texte, valeur: compte(etat as EtatPneu) }))} />
        <BarresTableauDeBord titre="Évolution des dépenses de pneus" unite="GNF"
          valeurs={[...coutsMensuels].sort(([a], [b]) => a.localeCompare(b)).slice(-6).map(([mois, valeur]) => ({ libelle: mois, valeur }))} />
        <Panneau titre="Durée de vie et performance">
          <dl className="space-y-3 text-sm">
            {[['Coût / km', km.valeur], ['Coût / heure', h.valeur], ['Coût / tonne', t.valeur]].map(([libelle, valeur]) => (
              <div key={libelle} className="flex justify-between gap-3"><dt>{libelle}</dt><dd className="font-semibold">{valeur}</dd></div>
            ))}
          </dl>
          <a href={routeEspace('performance')} className="mt-3 inline-block text-sm font-semibold text-lien underline">Consulter les indicateurs par pneu</a>
        </Panneau>
      </div>
      <Panneau titre="Alertes et actions à traiter">
        {!r.alertes ? <SansDonnees message="Alertes indisponibles" /> : alertes.length === 0 ? <SansDonnees message="Aucune alerte active" /> : (
          <ul className="divide-y divide-bordure">{alertes.slice(0, 5).map((a) => <li key={a.id} className="flex flex-wrap justify-between gap-2 py-2 text-sm">
            <span>{a.title}</span><span>{a.vehicle_id ? r.nomEngin.get(a.vehicle_id) : '—'}</span>
          </li>)}</ul>
        )}
        <a href={routeEspace('anomalies')} className="mt-3 inline-block text-sm font-semibold text-lien underline">Voir les anomalies et les actions</a>
      </Panneau>
      <Panneau titre="Actions rapides">
        <div className="flex flex-wrap gap-2 text-sm">
          {(droits.ecriture ? [
            ['Montages et démontages', 'montage'], ['Inspections', 'inspections'], ['Interventions', 'maintenance'],
            ['Stocks et mouvements', 'stocks'], ['Consulter le registre', 'registre'],
          ] as const : [['Consulter le registre', 'registre']] as const).map(([libelle, cible]) => (
            <a key={cible} href={routeEspace(cible)} className="rounded-xl border border-bordure px-3 py-2 font-semibold text-lien">{libelle}</a>
          ))}
        </div>
      </Panneau>
      {(couts.erreur || ind.erreur) && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">{couts.erreur} {ind.erreur}</p>}
      <Provenance source="v_pneus, v_pneus_couts, v_pneus_indicateurs, alerts (règles D-091), pneus_propositions_immobilisation" heure={new Date()} />
    </div>
  );
};

// ---------------------------------------------------------------- 2. registre

const Registre = ({ droits }: { droits: ReturnType<typeof droitsPneus> }) => {
  const r = useRegistre();
  const colonnes = useMemo<ColonneListe<PneuLigne>[]>(() => [
    { id: 'code', libelle: 'Code SIGTB', valeur: (p) => p.code_sigtb },
    { id: 'serie', libelle: 'N° de série', valeur: (p) => p.numero_serie ?? (p.sans_numero_serie ? 'Sans numéro' : p.tire_number) },
    { id: 'marque', libelle: 'Marque / modèle', valeur: (p) => [p.brand, p.model].filter(Boolean).join(' ') || null },
    { id: 'dimension', libelle: 'Dimension', valeur: (p) => p.dimension },
    {
      id: 'etat', libelle: 'État', valeur: (p) => etatAffiche(p.status, r.annuleReception.has(p.id)).texte,
      rendu: (p) => { const e = etatAffiche(p.status, r.annuleReception.has(p.id)); return <Puce teinte={e.teinte}>{e.texte}</Puce>; },
    },
    { id: 'engin', libelle: 'Engin / position', valeur: (p) => (p.vehicle_id ? `${r.nomEngin.get(p.vehicle_id) ?? 'Engin'} · ${p.position ?? ''}` : null) },
    { id: 'site', libelle: 'Site', valeur: (p) => (p.site_id ? r.nomSite.get(p.site_id) ?? null : null) },
    { id: 'profondeur', libelle: 'Profondeur', valeur: (p) => p.derniere_profondeur_mm, rendu: (p) => nombre(p.derniere_profondeur_mm, 'mm') ?? 'Sans données', alignement: 'droite' },
    { id: 'km', libelle: 'Km', valeur: (p) => p.km_parcourus, rendu: (p) => texteKm(p.km_parcourus, p.km_incomplet, p.nb_montages), alignement: 'droite' },
    { id: 'coutkm', libelle: 'Coût / km', valeur: (p) => p.cout_km, rendu: (p) => indicateur(p.cout_km, 'GNF/km'), alignement: 'droite', masquee: true },
    { id: 'alertes', libelle: 'Alertes', valeur: (p) => r.alertesParPneu.get(p.id)?.length ?? 0, alignement: 'droite' },
  ], [r.annuleReception, r.nomEngin, r.nomSite, r.alertesParPneu]);

  const filtres = useMemo<FiltreListe<PneuLigne>[]>(() => [
    { id: 'etat', libelle: 'État', options: Object.entries(ETATS_PNEU).map(([v, e]) => ({ valeur: v, libelle: e.texte })), correspond: (p, v) => p.status === v },
    { id: 'parc', libelle: 'Parc', options: [{ valeur: 'oui', libelle: 'Hors réformés' }], correspond: (p) => p.status !== 'retired' },
    {
      id: 'alerte', libelle: 'Alerte', options: [{ valeur: 'oui', libelle: 'Avec alerte' }, { valeur: 'pneu_inspection_retard', libelle: 'Inspection en retard' }],
      correspond: (p, v) => (v === 'oui' ? r.alertesParPneu.has(p.id) : (r.alertesParPneu.get(p.id) ?? []).some((a) => a.regle === v)),
    },
    {
      id: 'site', libelle: 'Site', options: [...r.nomSite].map(([valeur, libelle]) => ({ valeur, libelle })),
      correspond: (p, v) => p.site_id === v,
    },
  ], [r.alertesParPneu, r.nomSite]);

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-2">
        <Douchette />
        <BoutonScanner contexte="pneu" />
        <a href={routeEtiquettesPneus()} className={classesBouton('secondaire')}><QrCode className="h-4 w-4" aria-hidden /> Étiquettes QR</a>
      </div>
      <PageListe
        vue={VUE_PNEUS}
        titre="Registre des pneus"
        sousTitre="Une carcasse = un code SIGTB permanent ; état recalculé depuis le journal des opérations."
        lignes={r.pneus.lignes}
        erreur={r.erreur}
        colonnes={colonnes}
        filtres={filtres}
        recherche={(p, t) => [p.code_sigtb, p.numero_serie, p.tire_number, p.brand, p.model, p.dimension].some((v) => (v ?? '').toLowerCase().includes(t.toLowerCase()))}
        placeholderRecherche="Code SIGTB, numéro de série, marque, dimension"
        cle={(p) => p.id}
        libelleOuverture={(p) => `Fiche ${p.code_sigtb}`}
        actions={droits.ecriture ? <a href={routeSaisie('carcasse')} className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-semibold text-white"><Plus className="h-4 w-4" /> Nouvelle carcasse</a> : undefined}
        nomExport="registre-pneus"
        vide={{ message: 'Aucun pneu enregistré', detail: droits.ecriture ? 'Créez une carcasse ou réceptionnez un achat de pneus (Achats).' : 'Aucun pneu dans vos sites autorisés.' }}
        provenance={<Provenance source="v_pneus (D-091), alerts" />}
        onActualiser={r.pneus.recharger}
      />
    </div>
  );
};

