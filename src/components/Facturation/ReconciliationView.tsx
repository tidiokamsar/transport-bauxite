import { useCallback, useEffect, useMemo, useState } from 'react';
import { Lock, Package, Plus, Scale, Truck } from 'lucide-react';
import { TuileIndicateur } from '../ui/TuileIndicateur';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { formatNombre } from '../Dashboard/indicateurs';
import { PageListe } from '../ui/PageListe';
import { Provenance, Puce, ReferentielVide } from '../ui/Panneau';
import { routeNouveau, useRoute } from '../ui/routeur';
import type { ColonneListe, FiltreListe } from '../ui/liste';
import { BASES, VUE_RECONCILIATION } from './facturation';
import type { Reconciliation } from './reconciliation';
import { DetailReconciliation } from './DetailReconciliation';
import { FormulaireReconciliation } from './FormulaireReconciliation';
import { ActionReconciliation } from './ActionReconciliation';
import { AideEcran } from '../ui/AideEcran';

// Reconciliation mensuelle (phase 3, D-029) au standard des pages (D-090) :
// liste, ouverture en pleine page, fiche (lignes, chaine de preuve,
// factures generees, historique), decisions et cloture en pleine page.

export const ReconciliationView = () => {
  const route = useRoute();
  if (route.vue !== VUE_RECONCILIATION || route.mode === 'liste') return <ListeReconciliations />;
  if (route.mode === 'nouveau') return <FormulaireReconciliation />;
  if (route.mode === 'action' && route.action) return <ActionReconciliation id={route.id ?? ''} action={route.action} requete={route.requete} />;
  return <DetailReconciliation id={route.id ?? ''} />;
};

interface Contrat { id: string; reference: string; contrepartie: string }
const mois = (d: string) => new Date(`${d}T00:00:00`).toLocaleDateString('fr-FR', { month: 'long', year: 'numeric' });

const ListeReconciliations = () => {
  const { hasPermission } = useAuth();
  const peutEcrire = hasPermission('invoices', 'create') || hasPermission('invoices', 'edit');
  const [site, setSite] = useState('');
  const [periode, setPeriode] = useState('');
  const [sites, setSites] = useState<{ id: string; name: string }[]>([]);
  const [liste, setListe] = useState<Reconciliation[] | null>(null);
  const [contrats, setContrats] = useState<Contrat[]>([]);
  const [aucunContrat, setAucunContrat] = useState(false);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const [c, s, r] = await Promise.all([
      supabase.from('contrats').select('id, reference, contrepartie').eq('nature', 'client').order('reference'),
      supabase.from('sites').select('id,name').order('name'),
      supabase.from('reconciliations').select('*').order('periode_debut', { ascending: false }),
    ]);
    setSites((s.data ?? []) as { id: string; name: string }[]);
    setContrats((c.data ?? []) as Contrat[]);
    setAucunContrat(!c.error && (c.data ?? []).length === 0);
    setErreur(r.error ? `Réconciliations indisponibles : ${r.error.message}` : s.error?.message ?? '');
    setListe(r.error ? null : ((r.data ?? []) as Reconciliation[]));
    setHeure(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const contrat = useMemo(() => new Map(contrats.map((c) => [c.id, c])), [contrats]);
  const colonnes = useMemo<ColonneListe<Reconciliation>[]>(() => [
    { id: 'periode', libelle: 'Période', valeur: (r) => r.periode_debut, rendu: (r) => `${contrat.get(r.contrat_id)?.reference ?? 'Contrat'} · ${mois(r.periode_debut)}` },
    { id: 'client', libelle: 'Client', valeur: (r) => contrat.get(r.contrat_id)?.contrepartie ?? null },
    { id: 'base', libelle: 'Base', valeur: (r) => BASES[r.base_tonnage] ?? r.base_tonnage, masquee: true },
    { id: 'tolerance', libelle: 'Tolérance (%)', valeur: (r) => Number(r.tolerance_ecart_pct), alignement: 'droite', masquee: true },
    { id: 'tonnage', libelle: 'Tonnage facturable', valeur: (r) => r.tonnage_facturable, alignement: 'droite',
      rendu: (r) => (r.tonnage_facturable === null ? '—' : `${formatNombre(Number(r.tonnage_facturable), 2)} t`) },
    { id: 'voyages', libelle: 'Voyages facturables', valeur: (r) => r.voyages_facturables, alignement: 'droite', rendu: (r) => r.voyages_facturables ?? '—' },
    { id: 'statut', libelle: 'Statut', valeur: (r) => (r.statut === 'cloturee' ? 'Clôturée' : 'Ouverte'),
      rendu: (r) => (r.statut === 'cloturee' ? <Puce teinte="vert"><Lock className="mr-1 inline h-3 w-3" />Clôturée</Puce> : <Puce teinte="orange">Ouverte</Puce>) },
  ], [contrat]);
  const filtres = useMemo<FiltreListe<Reconciliation>[]>(() => [
    { id: 'statut', libelle: 'Statut', options: [{ valeur: 'ouverte', libelle: 'Ouvertes' }, { valeur: 'cloturee', libelle: 'Clôturées' }], correspond: (r, v) => r.statut === v },
    { id: 'contrat', libelle: 'Contrat', options: contrats.map((c) => ({ valeur: c.id, libelle: `${c.reference} · ${c.contrepartie}` })), correspond: (r, v) => r.contrat_id === v },
  ], [contrats]);

  const selection = liste?.filter((r) => (!site || r.site_depart_id === site || r.site_arrivee_id === site)
    && (!periode || (r.periode_debut <= periode + '-31' && r.periode_fin >= periode + '-01'))) ?? null;
  return (
    <PageListe
      vue={VUE_RECONCILIATION}
      titre="Réconciliation mensuelle"
      sousTitre="Relevés de terrain rapprochés des tonnages facturables, avant la facture"
      aide={<AideEcran vue="reconciliation" />}
      lignes={selection}
      erreur={erreur}
      colonnes={colonnes}
      filtres={filtres}
      cle={(r) => r.id}
      libelleOuverture={(r) => `Réconciliation ${contrat.get(r.contrat_id)?.reference ?? ''} ${mois(r.periode_debut)}`.replace(/\s+/g, ' ')}
      actions={peutEcrire && !aucunContrat && (
        <a href={routeNouveau(VUE_RECONCILIATION)} className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white shadow">
          <Plus className="h-4 w-4" /> Ouvrir une réconciliation
        </a>
      )}
      synthese={<div className="space-y-4">
        <div className="flex flex-wrap items-end gap-4 rounded-2xl border border-bordure bg-surface p-3 shadow-carte">
          <label className="text-sm font-semibold text-texte-2">Site
            <select value={site} onChange={(e) => setSite(e.target.value)} className="ml-2 rounded-xl border border-bordure-forte bg-surface px-3 py-2 text-sm font-normal">
              <option value="">Tous les sites</option>{sites.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
            </select></label>
          <label className="text-sm font-semibold text-texte-2">Période
            <input type="month" value={periode} onChange={(e) => setPeriode(e.target.value)} className="ml-2 rounded-xl border border-bordure-forte bg-surface px-3 py-2 text-sm font-normal" /></label>
        </div>
        <section aria-label="Synthèse des réconciliations" className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
          <TuileIndicateur libelle="Réconciliations ouvertes" valeur={selection ? selection.filter((r) => r.statut === 'ouverte').length : undefined} teinte="orange" icone={<Scale className="h-5 w-5" />} />
          <TuileIndicateur libelle="Clôturées" valeur={selection ? selection.filter((r) => r.statut === 'cloturee').length : undefined} teinte="vert" icone={<Lock className="h-5 w-5" />} />
          <TuileIndicateur libelle="Voyages facturables" icone={<Truck className="h-5 w-5" />} teinte="bleu"
            valeur={selection && selection.length && selection.every((r) => r.voyages_facturables != null)
              ? formatNombre(selection.reduce((total, r) => total + Number(r.voyages_facturables), 0)) : null} />
          <TuileIndicateur libelle="Tonnage facturable" unite="t" icone={<Package className="h-5 w-5" />} teinte="violet"
            valeur={selection && selection.length && selection.every((r) => r.tonnage_facturable != null)
              ? formatNombre(selection.reduce((total, r) => total + Number(r.tonnage_facturable), 0), 2) : null} />
        </section>
        {aucunContrat && <ReferentielVide>Aucun contrat client enregistré. Le contrat CBG est requis pour ouvrir une réconciliation.</ReferentielVide>}
      </div>}
      nomExport="reconciliations"
      vide={{ message: 'Aucune réconciliation', detail: 'Ouvrez la réconciliation du mois écoulé pour un contrat client.' }}
      onActualiser={charger}
      provenance={<Provenance source="voyages livrés de la période (cycle, tickets CBG et fiches terrain) ; décisions du chargé de contrats ; tonnage figé à la clôture" heure={heure} />}
    />
  );
};
