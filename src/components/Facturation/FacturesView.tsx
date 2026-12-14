import { useCallback, useEffect, useMemo, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { PageListe } from '../ui/PageListe';
import { detailVidePerimetre } from '../../lib/perimetreFinance';
import { usePerimetreBorne } from '../../lib/usePerimetreBorne';
import { Provenance, Puce } from '../ui/Panneau';
import { useRoute } from '../ui/routeur';
import type { ColonneListe, FiltreListe } from '../ui/liste';
import type { DefinitionServeur } from '../ui/listeServeur';
import { requetePaginee } from '../ui/requeteListe';
import { STATUTS_FACTURE, VUE_FACTURES, libelleFacture, montant, type Facture } from './facturation';
import { DetailFacture } from './DetailFacture';
import { ActionFactureVue } from './ActionFacture';
import { ApercuFacture } from './FactureImprimable';
import { AideEcran } from '../ui/AideEcran';
import { TuileIndicateur } from '../ui/TuileIndicateur';
import { Clock, Coins, FileText, PenLine, Undo2 } from 'lucide-react';

const parDevise = (lignes: { montant_ttc: number | null; devise: string | null }[]) => {
  const t = new Map<string, number>();
  for (const l of lignes) if (l.montant_ttc != null) t.set(l.devise ?? '?', (t.get(l.devise ?? '?') ?? 0) + Number(l.montant_ttc));
  return [...t].map(([d, v]) => montant(v, d)).join(' · ');
};

// Factures et avoirs clients (phase 3, D-029) au standard des pages
// (D-090). Le charge de contrats genere (depuis la reconciliation), soumet
// et emet ; le Directeur General seul signe ou renvoie. Une facture emise ne
// change plus : avoir. Aucune creation directe : une facture nait d'une
// reconciliation cloturee, un avoir d'une facture emise.

export const FacturesView = () => {
  const route = useRoute();
  if (route.vue !== VUE_FACTURES || route.mode === 'liste' || route.mode === 'nouveau') return <ListeFactures />;
  if (route.mode === 'action' && route.action === 'apercu') return <ApercuFacture key={route.id} id={route.id ?? ''} />;
  if (route.mode === 'action' && route.action) return <ActionFactureVue id={route.id ?? ''} action={route.action} />;
  return <DetailFacture id={route.id ?? ''} />;
};

const jour = (d: string | null) => (d ? new Date(`${d}T00:00:00`).toLocaleDateString('fr-FR') : null);

// Pagination serveur (T2-17) : recherche, filtres et tri traduits en requete PostgREST.
const DEFINITION_SERVEUR: DefinitionServeur<Facture> = {
  recherche: ['numero', 'objet'],
  tri: { numero: 'numero', type: 'type', objet: 'objet', ttc: 'montant_ttc', devise: 'devise', emission: 'date_emission', echeance: 'date_echeance', statut: 'statut' },
  triDefaut: { colonne: 'prepare_le', sens: 'desc' },
  filtres: [{ id: 'statut', champ: 'statut' }, { id: 'type', champ: 'type' }, { id: 'contrat', champ: 'contrat_id' }],
};

const ListeFactures = () => {
  const borne = usePerimetreBorne();
  const { profile } = useAuth();
  const estDG = profile?.role === 'director';
  const [aSigner, setASigner] = useState(0);
  const [contrats, setContrats] = useState<Map<string, { reference: string; contrepartie: string }>>(new Map());
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  // Synthese des maquettes (D-286) : comptes exacts par statut (head), montant emis du mois civil
  // en cours par devise (factures emises moins avoirs emis, jamais additionnes entre devises).
  type Resume = { emises: number; aSigner: number; brouillons: number; avoirs: number; montantMois: string };
  const [resume, setResume] = useState<Resume | null | undefined>(undefined);

  const charger = useCallback(async () => {
    const debutMois = new Date().toISOString().slice(0, 7) + '-01';
    const compte = (q: ReturnType<typeof supabase.from>) => q.select('id', { count: 'exact', head: true });
    const [e1, e2, e3, e4, m] = await Promise.all([
      compte(supabase.from('factures')).eq('type', 'facture').eq('statut', 'emise'),
      compte(supabase.from('factures')).eq('statut', 'a_signer'),
      compte(supabase.from('factures')).eq('statut', 'brouillon'),
      compte(supabase.from('factures')).eq('type', 'avoir').eq('statut', 'emise'),
      supabase.from('factures').select('type, montant_ttc, devise').eq('statut', 'emise').gte('date_emission', debutMois),
    ]);
    const echec = [e1, e2, e3, e4, m].find((x) => x.error);
    const erreurSynthese = echec?.error ? `Synthèse indisponible : ${echec.error.message}` : '';
    if (echec?.error) setResume(null);
    else {
      const lignes = (m.data ?? []) as { type: string; montant_ttc: number | null; devise: string | null }[];
      setResume({ emises: e1.count ?? 0, aSigner: e2.count ?? 0, brouillons: e3.count ?? 0, avoirs: e4.count ?? 0,
        montantMois: parDevise(lignes.map((l) => ({ ...l, montant_ttc: l.montant_ttc == null ? null : (l.type === 'avoir' ? -1 : 1) * Number(l.montant_ttc) }))) || '0' });
    }
    // La liste est lue page par page par PageListe (T2-17) ; ici, les libelles de contrats et le compte a signer.
    const [s, c] = await Promise.all([
      supabase.from('factures').select('id', { count: 'exact', head: true }).eq('statut', 'a_signer'),
      supabase.from('contrats').select('id, reference, contrepartie'),
    ]);
    setErreur([erreurSynthese, c.error ? `Contrats indisponibles : ${c.error.message}` : ''].filter(Boolean).join(' ; '));
    setASigner(s.error ? 0 : (s.count ?? 0));
    setContrats(new Map(((c.data ?? []) as { id: string; reference: string; contrepartie: string }[]).map((x) => [x.id, x])));
    setHeure(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const colonnes = useMemo<ColonneListe<Facture>[]>(() => [
    { id: 'numero', libelle: 'Numéro', valeur: (f) => libelleFacture(f), rendu: (f) => <span className="font-mono">{libelleFacture(f)}</span> },
    { id: 'type', libelle: 'Type', valeur: (f) => (f.type === 'avoir' ? 'Avoir' : 'Facture') },
    { id: 'client', libelle: 'Client', valeur: (f) => contrats.get(f.contrat_id)?.contrepartie ?? null },
    { id: 'contrat', libelle: 'Contrat', valeur: (f) => contrats.get(f.contrat_id)?.reference ?? null, masquee: true },
    { id: 'objet', libelle: 'Objet', valeur: (f) => f.objet },
    { id: 'ttc', libelle: 'TTC', valeur: (f) => Number(f.montant_ttc), alignement: 'droite', rendu: (f) => montant(f.montant_ttc, f.devise) },
    { id: 'devise', libelle: 'Devise', valeur: (f) => f.devise, masquee: true },
    { id: 'emission', libelle: 'Émise le', valeur: (f) => f.date_emission, rendu: (f) => jour(f.date_emission) ?? '—' },
    { id: 'echeance', libelle: 'Échéance', valeur: (f) => f.date_echeance, rendu: (f) => jour(f.date_echeance) ?? '—', masquee: true },
    { id: 'statut', libelle: 'Statut', valeur: (f) => STATUTS_FACTURE[f.statut]?.libelle ?? f.statut,
      rendu: (f) => <Puce teinte={STATUTS_FACTURE[f.statut]?.teinte ?? 'gris'}>{STATUTS_FACTURE[f.statut]?.libelle ?? f.statut}</Puce> },
  ], [contrats]);

  const filtres = useMemo<FiltreListe<Facture>[]>(() => [
    { id: 'statut', libelle: 'Statut', options: Object.entries(STATUTS_FACTURE).map(([valeur, s]) => ({ valeur, libelle: s.libelle })), correspond: (f, v) => f.statut === v },
    { id: 'type', libelle: 'Type', options: [{ valeur: 'facture', libelle: 'Factures' }, { valeur: 'avoir', libelle: 'Avoirs' }], correspond: (f, v) => f.type === v },
    { id: 'contrat', libelle: 'Contrat', options: [...contrats].map(([valeur, c]) => ({ valeur, libelle: `${c.reference} · ${c.contrepartie}` })), correspond: (f, v) => f.contrat_id === v },
  ], [contrats]);

  const serveur = useMemo(() => ({
    requete: () => requetePaginee<Facture>('factures', '*'),
    definition: DEFINITION_SERVEUR,
  }), []);

  return (
    <PageListe
      vue={VUE_FACTURES}
      titre="Facturation"
      sousTitre="Factures et avoirs clients : préparés par le chargé de contrats, signés par le Directeur Général"
      aide={<AideEcran vue="invoices" />}
      serveur={serveur}
      erreur={erreur}
      colonnes={colonnes}
      filtres={filtres}
      placeholderRecherche="Rechercher une facture, un client..."
      cle={(f) => f.id}
      libelleOuverture={(f) => `Fiche ${libelleFacture(f)}`}
      synthese={<div className="space-y-3">
        <section aria-label="Synthèse de la facturation" className="grid gap-3 sm:grid-cols-2 xl:grid-cols-5">
          <TuileIndicateur libelle="Montant émis (mois en cours)" teinte="vert" icone={<Coins className="h-5 w-5" />}
            valeur={resume === undefined ? undefined : resume && resume.montantMois} detail="Factures émises moins avoirs émis, par devise" />
          <TuileIndicateur libelle="Factures émises" teinte="orange" icone={<FileText className="h-5 w-5" />} valeur={resume === undefined ? undefined : resume && resume.emises} />
          <TuileIndicateur libelle="À signer (DG)" teinte="violet" icone={<PenLine className="h-5 w-5" />} valeur={resume === undefined ? undefined : resume && resume.aSigner} />
          <TuileIndicateur libelle="Brouillons" teinte="ambre" icone={<Clock className="h-5 w-5" />} valeur={resume === undefined ? undefined : resume && resume.brouillons} />
          <TuileIndicateur libelle="Avoirs émis" teinte="bleu" icone={<Undo2 className="h-5 w-5" />} valeur={resume === undefined ? undefined : resume && resume.avoirs} />
        </section>
        {estDG && aSigner > 0 && <p className="rounded-xl bg-attention-doux p-3 text-sm font-semibold text-action-doux-texte">{aSigner} facture(s) attendent votre signature.</p>}
      </div>}
      nomExport="factures"
      vide={{ message: 'Aucune facture', detail: detailVidePerimetre('Les factures naissent d\'une réconciliation mensuelle clôturée.', borne) }}
      onActualiser={charger}
      provenance={<Provenance source="factures générées depuis les réconciliations clôturées, au tarif du contrat en vigueur ; circuit de signature tracé" heure={heure} />}
    />
  );
};
