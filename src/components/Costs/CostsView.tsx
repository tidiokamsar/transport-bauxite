import { useCallback, useEffect, useMemo, useState } from 'react';
import { BarChart3, Coins, FileText, PieChart, Plus, PlusCircle, Zap } from 'lucide-react';
import { TuileIndicateur } from '../ui/TuileIndicateur';
import { Donut } from '../Dashboard/Graphiques';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { bornesMois, repartitionParCategorie, totauxParDevise } from '../../lib/rapports';
import { PageListe } from '../ui/PageListe';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { routeNouveau, useRoute } from '../ui/routeur';
import type { ColonneListe, FiltreListe } from '../ui/liste';
import { COLONNES_COUT, VUE_COUTS, libelleCout, type Cout } from './couts';
import { DetailCout } from './DetailCout';
import { FormulaireCout } from './FormulaireCout';
import { ActionCout } from './ActionCout';
import { AideEcran } from '../ui/AideEcran';

// Couts directs (D-058) au standard des pages (D-090) : une depense
// s'enregistre par la fonction serveur enregistrer_cout (droit d'ecriture
// costs, perimetre du site) ; elle ne se modifie ni ne se supprime, elle
// s'annule avec un motif (annuler_cout). Montants saisis TTC, compares aux
// budgets TTC (D-082). Une depense qui reprend une piece du circuit
// fournisseur la cite : elle ne compte pas au realise budgetaire.
// Les totaux sont donnes par devise, jamais additionnes entre devises.

const nombre = new Intl.NumberFormat('fr-FR', { maximumFractionDigits: 2 });
const moisCourant = () => new Date().toISOString().slice(0, 7);
// Mois lu pendant la session : le retour a la liste le conserve.
let moisMemorise = '';

export const CostsView = () => {
  const route = useRoute();
  if (route.vue !== VUE_COUTS || route.mode === 'liste') return <ListeCouts />;
  if (route.mode === 'nouveau') return <FormulaireCout />;
  if (route.mode === 'action' && route.action) return <ActionCout id={route.id ?? ''} action={route.action} />;
  return <DetailCout id={route.id ?? ''} />;
};

const ListeCouts = () => {
  const { hasPermission } = useAuth();
  const peutSaisir = hasPermission('costs', 'create') || hasPermission('costs', 'edit');
  const [mois, setMoisEtat] = useState(() => moisMemorise || moisCourant());
  const setMois = (m: string) => { moisMemorise = m; setMoisEtat(m); };
  const [couts, setCouts] = useState<Cout[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const b = bornesMois(mois);
    if (!b) { setCouts([]); return; }
    const { data, error } = await supabase.from('costs').select(COLONNES_COUT).gte('date', b.debut).lte('date', b.fin).order('date', { ascending: false });
    setErreur(error ? `Dépenses indisponibles : ${error.message}` : '');
    setCouts(error ? null : (data ?? []) as Cout[]);
    setHeure(new Date());
  }, [mois]);
  useEffect(() => { charger(); }, [charger]);

  const pourTotaux = useMemo(() => (couts ?? []).map((c) => ({ amount: c.amount, devise: c.devise, statut: c.statut, categorie: c.cost_categories?.name ?? null })), [couts]);
  const totaux = totauxParDevise(pourTotaux);
  const repartition = repartitionParCategorie(pourTotaux);

  const colonnes = useMemo<ColonneListe<Cout>[]>(() => [
    { id: 'date', libelle: 'Date', valeur: (c) => c.date, rendu: (c) => c.date.split('-').reverse().join('/') },
    { id: 'numero', libelle: 'Numéro', valeur: (c) => c.numero ?? 'Sans numéro' },
    { id: 'description', libelle: 'Dépense', valeur: (c) => c.description },
    { id: 'categorie', libelle: 'Catégorie', valeur: (c) => c.cost_categories?.name ?? null },
    { id: 'site', libelle: 'Site', valeur: (c) => c.sites?.name ?? 'Sans site' },
    { id: 'engin', libelle: 'Engin', valeur: (c) => c.vehicles?.registration ?? null, masquee: true },
    { id: 'reference', libelle: 'Référence', valeur: (c) => c.reference, masquee: true },
    { id: 'montant', libelle: 'Montant TTC', valeur: (c) => c.amount, alignement: 'droite',
      rendu: (c) => <span className={`font-semibold ${c.statut === 'annule' ? 'text-texte-3 line-through' : ''}`}>{nombre.format(c.amount)} {c.devise ?? '(devise non renseignée)'}</span> },
    { id: 'devise', libelle: 'Devise', valeur: (c) => c.devise, masquee: true },
    { id: 'statut', libelle: 'Statut', valeur: (c) => (c.statut === 'annule' ? 'Annulée' : 'Enregistrée'),
      rendu: (c) => <Puce teinte={c.statut === 'annule' ? 'gris' : 'vert'}>{c.statut === 'annule' ? 'Annulée' : 'Enregistrée'}</Puce> },
    { id: 'motif', libelle: 'Motif d\'annulation', valeur: (c) => c.motif_annulation, masquee: true },
  ], []);
  const filtres = useMemo<FiltreListe<Cout>[]>(() => [
    { id: 'statut', libelle: 'Statut', options: [{ valeur: 'enregistre', libelle: 'Enregistrées' }, { valeur: 'annule', libelle: 'Annulées' }], correspond: (c, v) => c.statut === v },
  ], []);

  const principale = totaux.length ? [...totaux].sort((x, y) => y.nombre - x.nombre)[0].devise : null;
  const parts = repartition.filter((r) => r.devise === principale);
  const totalPrincipal = parts.reduce((t, r) => t + r.montant, 0);
  const COULEURS = ['#2563eb', '#f97316', '#a855f7', '#10b981', '#94a3b8', '#e11d48', '#eab308'];

  const synthese = (
    <div className="space-y-5">
      <div className="flex flex-wrap items-end gap-3 rounded-2xl border border-bordure bg-surface p-3 shadow-carte">
        <label className="text-sm font-semibold text-texte-2">Période
          <input type="month" value={mois} onChange={(e) => setMois(e.target.value)} className="ml-2 rounded-xl border border-bordure-forte bg-surface px-3 py-2 text-sm" />
        </label>
      </div>
      <section aria-label="Synthèse des dépenses" className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
        {couts === null ? <TuileIndicateur libelle="Dépenses totales" valeur={undefined} teinte="bleu" icone={<Coins className="h-5 w-5" />} />
          : totaux.length === 0 ? <TuileIndicateur libelle="Dépenses totales" valeur="0" detail="Aucune dépense ce mois" teinte="bleu" icone={<Coins className="h-5 w-5" />} />
          : totaux.map((t) => <TuileIndicateur key={t.devise} libelle={`Dépenses totales (${t.devise})`} valeur={nombre.format(t.montant)} unite={t.devise} detail={`${t.nombre} dépense(s) enregistrée(s)`} teinte="bleu" icone={<Coins className="h-5 w-5" />} />)}
        {parts.slice(0, 3).map((r, k) => <TuileIndicateur key={r.categorie} libelle={r.categorie} valeur={nombre.format(r.montant)} unite={r.devise}
          detail={totalPrincipal > 0 ? `${(r.montant / totalPrincipal * 100).toLocaleString('fr-FR', { maximumFractionDigits: 1 })} % du total` : undefined}
          teinte={(['vert', 'orange', 'violet'] as const)[k]} />)}
      </section>
      <div className="grid gap-5 lg:grid-cols-3">
        <Panneau titre="Répartition des coûts par nature" icone={<PieChart className="h-5 w-5" />} className="lg:col-span-2">
          {parts.length === 0 ? <SansDonnees message="Aucune dépense enregistrée" /> :
            <div className="flex flex-wrap items-center gap-6">
              <Donut total={Math.round(totalPrincipal)} libelleTotal={principale ?? ''}
                segments={parts.map((r, k) => ({ libelle: r.categorie, valeur: r.montant, couleur: COULEURS[k % COULEURS.length] }))} />
              <ul className="min-w-48 flex-1 space-y-2 text-sm">{parts.map((r, k) => <li key={r.categorie} className="flex items-center gap-2">
                <span className="h-2.5 w-2.5 rounded-full" style={{ background: COULEURS[k % COULEURS.length] }} />
                <span className="flex-1">{r.categorie}</span>
                <b className="tabular-nums">{nombre.format(r.montant)} {r.devise}</b>
                <span className="w-14 text-right text-texte-3">{(r.montant / totalPrincipal * 100).toLocaleString('fr-FR', { maximumFractionDigits: 1 })} %</span>
              </li>)}</ul>
            </div>}
          {totaux.length > 1 && <p className="mt-3 text-xs text-texte-3">Répartition en {principale} ; les autres devises ne sont pas additionnées.</p>}
          <Provenance source="costs (dépenses non annulées du mois)" heure={heure} />
        </Panneau>
        <Panneau titre="Actions rapides" icone={<Zap className="h-5 w-5" />}>
          <div className="grid gap-2">
            {peutSaisir && <a href={routeNouveau(VUE_COUTS)} className="flex items-center gap-3 rounded-xl border border-bordure px-3 py-2.5 text-sm font-semibold hover:bg-surface-2"><PlusCircle className="h-5 w-5 text-succes-texte" /> Saisir une dépense</a>}
            <a href="#/tco-analysis" className="flex items-center gap-3 rounded-xl border border-bordure px-3 py-2.5 text-sm font-semibold hover:bg-surface-2"><BarChart3 className="h-5 w-5 text-controle-texte" /> Consulter le coût par engin</a>
            <a href="#/reports" className="flex items-center gap-3 rounded-xl border border-bordure px-3 py-2.5 text-sm font-semibold hover:bg-surface-2"><FileText className="h-5 w-5 text-controle-texte" /> Rapports</a>
          </div>
        </Panneau>
      </div>
    </div>
  );

  return (
    <PageListe
      vue={VUE_COUTS}
      titre="Coûts"
      sousTitre="Dépenses d'exploitation saisies dans SIGTB (hors location des engins). Une dépense ne se supprime pas : elle s'annule avec un motif."
      aide={<AideEcran vue="costs" />}
      lignes={couts}
      erreur={erreur}
      colonnes={colonnes}
      filtres={filtres}
      placeholderRecherche="Description, référence, numéro"
      cle={(c) => c.id}
      libelleOuverture={(c) => `Fiche ${libelleCout(c)}`}
      actions={peutSaisir && (
        <a href={routeNouveau(VUE_COUTS)} className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white shadow">
          <Plus className="h-4 w-4" /> Nouvelle dépense
        </a>
      )}
      synthese={synthese}
      nomExport={`couts_directs_${mois}`}
      vide={{ message: 'Aucune dépense pour ce mois' }}
      onActualiser={charger}
      provenance={<Provenance source="costs : dépenses enregistrées par enregistrer_cout, annulations par annuler_cout" heure={heure} />}
    />
  );
};
