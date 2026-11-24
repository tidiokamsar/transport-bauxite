import { useCallback, useEffect, useMemo, useState } from 'react';
import { Plus } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { PageListe } from '../ui/PageListe';
import { Provenance, Puce } from '../ui/Panneau';
import { routeNouveau, useRoute } from '../ui/routeur';
import type { ColonneListe, FiltreListe } from '../ui/liste';
import { CONTRATS_CHAUFFEUR, STATUTS_CHAUFFEUR, VUE_CHAUFFEURS, joursAvant, type Chauffeur } from './chauffeur';
import { DetailChauffeur } from './DetailChauffeur';
import { FormulaireChauffeur } from './FormulaireChauffeur';
import { ActionChauffeurPage } from './ActionChauffeur';
import { COLONNES_NOTE, LIBELLES_NOTE, etatNote, lireNoteExigee, lireVersionEnVigueur, noteActive, type EtatNote, type NoteGeoloc } from './noteGeoloc';

// Registre des chauffeurs au standard des pages (D-090) : liste, fiche
// (informations, voyages, habilitations, infractions, historique),
// creation et modification en pleine page, suspension, reactivation et
// archivage (jamais de suppression, D-042).

export const DriversView = () => {
  const route = useRoute();
  if (route.vue !== VUE_CHAUFFEURS || route.mode === 'liste') return <ListeChauffeurs />;
  if (route.mode === 'nouveau') return <FormulaireChauffeur />;
  if (route.mode === 'modifier') return <FormulaireChauffeur id={route.id} />;
  if (route.mode === 'action' && route.action) return <ActionChauffeurPage id={route.id ?? ''} action={route.action} />;
  return <DetailChauffeur id={route.id ?? ''} />;
};

const ListeChauffeurs = () => {
  const { hasPermission } = useAuth();
  const [chauffeurs, setChauffeurs] = useState<Chauffeur[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  // Notes D-151 : null = non lues (erreur affichee a part, jamais « absente » par defaut).
  const [notes, setNotes] = useState<NoteGeoloc[] | null>(null);
  const [versionNote, setVersionNote] = useState<string | null>(null);
  // D-212 : note facultative si le serveur ne l'exige plus (null = inconnu, regle D-151 affichee).
  const [noteExigee, setNoteExigee] = useState<boolean | null>(null);
  const [erreurNotes, setErreurNotes] = useState('');
  const aujourdhui = useMemo(() => new Date(), []);

  const charger = useCallback(async () => {
    const { data, error } = await supabase.from('drivers').select('*').order('name');
    // Etat d'erreur visible (D-078), jamais une liste vide.
    setErreur(error ? `Chauffeurs indisponibles : ${error.message}` : '');
    setChauffeurs(error ? null : (data ?? []) as Chauffeur[]);
    setHeure(new Date());
    const [n, v, x] = await Promise.all([
      supabase.from('notes_information_geoloc').select(COLONNES_NOTE).is('annulee_le', null),
      lireVersionEnVigueur(),
      lireNoteExigee(),
    ]);
    setNoteExigee(x);
    setErreurNotes(n.error ? `Notes de géolocalisation indisponibles : ${n.error.message}` : '');
    setNotes(n.error ? null : (n.data ?? []) as NoteGeoloc[]);
    setVersionNote(v);
  }, []);

  const etatNoteDe = useCallback((d: Chauffeur): EtatNote | null => (notes ? etatNote(noteActive(notes, d.id), versionNote) : null), [notes, versionNote]);
  useEffect(() => { charger(); }, [charger]);

  const colonnes = useMemo<ColonneListe<Chauffeur>[]>(() => [
    { id: 'nom', libelle: 'Chauffeur', valeur: (d) => d.name,
      rendu: (d) => <span>{d.name}{d.employee_id && <span className="block text-xs font-normal text-texte-3">{d.employee_id}</span>}</span> },
    { id: 'matricule', libelle: 'Matricule', valeur: (d) => d.employee_id, masquee: true },
    { id: 'telephone', libelle: 'Téléphone', valeur: (d) => d.phone },
    { id: 'email', libelle: 'Email', valeur: (d) => d.email, masquee: true },
    { id: 'permis', libelle: 'Permis', valeur: (d) => d.license_number, rendu: (d) => `${d.license_number} · cat. ${d.license_category}` },
    { id: 'expiration', libelle: 'Expiration permis', valeur: (d) => d.license_expiry,
      rendu: (d) => { const n = joursAvant(d.license_expiry, aujourdhui); return <span className={n < 0 ? 'font-semibold text-danger-texte' : n <= 30 ? 'font-semibold text-action-doux-texte' : ''}>{new Date(`${d.license_expiry}T00:00:00`).toLocaleDateString('fr-FR')}</span>; } },
    { id: 'contrat', libelle: 'Contrat', valeur: (d) => CONTRATS_CHAUFFEUR[d.contract_type] ?? d.contract_type },
    { id: 'salaire', libelle: 'Salaire (GNF)', valeur: (d) => d.base_salary, alignement: 'droite', masquee: true,
      rendu: (d) => (d.base_salary === null ? '—' : d.base_salary.toLocaleString('fr-FR')) },
    { id: 'embauche', libelle: 'Embauche', valeur: (d) => d.hire_date, masquee: true },
    { id: 'statut', libelle: 'Statut', valeur: (d) => STATUTS_CHAUFFEUR[d.status]?.libelle ?? d.status,
      rendu: (d) => { const s = STATUTS_CHAUFFEUR[d.status]; return s ? <Puce teinte={s.teinte}>{s.libelle}</Puce> : d.status; } },
    { id: 'note', libelle: noteExigee === false ? 'Note géoloc. (facultative)' : 'Note géoloc. (tablette)', masquee: noteExigee === false, valeur: (d) => { const e = etatNoteDe(d); return e ? LIBELLES_NOTE[e] : 'Non lue'; },
      rendu: (d) => { const e = etatNoteDe(d); return e === null ? <span className="text-texte-3">—</span>
        : e === 'signee' ? <Puce teinte="vert">Signée</Puce> : noteExigee === false ? <Puce teinte="gris">{LIBELLES_NOTE[e]}</Puce>
          : <Puce teinte="orange">{LIBELLES_NOTE[e]} : tablette impossible</Puce>; } },
  ], [aujourdhui, etatNoteDe, noteExigee]);

  const filtres = useMemo<FiltreListe<Chauffeur>[]>(() => [
    { id: 'statut', libelle: 'Statut', options: Object.entries(STATUTS_CHAUFFEUR).map(([k, v]) => ({ valeur: k, libelle: v.libelle })), correspond: (d, s) => d.status === s },
    { id: 'permis', libelle: 'Permis', options: [{ valeur: 'expire', libelle: 'Expiré' }, { valeur: 'bientot', libelle: 'Expire sous 30 jours' }],
      correspond: (d, v) => { const n = joursAvant(d.license_expiry, aujourdhui); return v === 'expire' ? n < 0 : n >= 0 && n <= 30; } },
    { id: 'note', libelle: 'Note géolocalisation', options: [{ valeur: 'sans', libelle: 'Absente ou périmée' }, { valeur: 'signee', libelle: 'Signée' }],
      correspond: (d, v) => { const e = etatNoteDe(d); return e !== null && (v === 'signee' ? e === 'signee' : e !== 'signee'); } },
  ], [aujourdhui, etatNoteDe]);

  const liste = chauffeurs ?? [];
  const synthese = (
    <section className="grid grid-cols-2 gap-3 lg:grid-cols-4" aria-label="Synthèse des chauffeurs">
      {([
        ['Total chauffeurs', liste.length],
        ['Chauffeurs actifs', liste.filter((d) => d.status === 'active').length],
        ['Suspendus', liste.filter((d) => d.status === 'suspended').length],
        ['Permis à renouveler (30 j)', liste.filter((d) => { const n = joursAvant(d.license_expiry, aujourdhui); return n >= 0 && n <= 30; }).length],
      ] as [string, number][]).map(([l, n]) => (
        <div key={l} className="rounded-2xl border border-bordure bg-surface p-4 shadow-carte"><p className="text-sm text-texte-3">{l}</p><p className="text-2xl font-black text-texte">{chauffeurs ? n : '—'}</p></div>
      ))}
      {erreurNotes && <p className="col-span-2 rounded-lg bg-danger-doux p-2 text-sm text-danger-texte lg:col-span-4">{erreurNotes}</p>}
      {notes && chauffeurs && noteExigee !== false && (() => {
        const sans = liste.filter((d) => d.status === 'active' && etatNoteDe(d) !== 'signee').length;
        return sans > 0 && <p className="col-span-2 rounded-lg bg-action-doux p-2 text-sm text-action-doux-texte lg:col-span-4">{sans} chauffeur(s) actif(s) sans note de géolocalisation valide : ouverture de service sur tablette impossible (D-151). Filtre « Note géolocalisation ».</p>;
      })()}
    </section>
  );

  return (
    <PageListe
      vue={VUE_CHAUFFEURS}
      titre="Chauffeurs"
      sousTitre="Dossiers des chauffeurs : permis, contrat, habilitations, infractions"
      lignes={chauffeurs}
      erreur={erreur}
      colonnes={colonnes}
      filtres={filtres}
      placeholderRecherche="Rechercher par nom, matricule ou permis..."
      recherche={(d, t) => { const s = t.trim().toLowerCase(); return [d.name, d.employee_id, d.license_number].some((v) => (v ?? '').toLowerCase().includes(s)); }}
      cle={(d) => d.id}
      libelleOuverture={(d) => `Fiche ${d.name}`}
      actions={hasPermission('drivers', 'create') && (
        <a href={routeNouveau(VUE_CHAUFFEURS)} className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white shadow">
          <Plus className="h-4 w-4" /> Ajouter un chauffeur
        </a>
      )}
      synthese={synthese}
      nomExport="chauffeurs"
      vide={{ message: 'Aucun chauffeur', detail: 'Ajoutez le premier dossier chauffeur.' }}
      onActualiser={charger}
      provenance={<Provenance source="dossiers des chauffeurs (drivers), dans votre périmètre de site" heure={heure} />}
    />
  );
};
