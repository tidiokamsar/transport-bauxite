import { useCallback, useEffect, useMemo, useState } from 'react';
import { Plus, Satellite } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { PageListe } from '../ui/PageListe';
import { Provenance, Puce } from '../ui/Panneau';
import { ecrireRoute, routeNouveau, useRoute } from '../ui/routeur';
import type { ColonneListe, FiltreListe } from '../ui/liste';
import {
  ACTION_REENREGISTRER, COLONNES_APPAREIL, LIBELLES_TYPE, STATUTS, VUE_APPAREILS, appareilCorrespond, etatCommunication, libelleType, statutAppareil,
  type Appareil,
} from './appareils';
import { DetailAppareil } from './DetailAppareil';
import { ActionAppareilPage } from './ActionAppareil';
import { InvitationAppareil } from './InvitationAppareil';
import { EnregistrementTerminal } from './EnregistrementTerminal';

// Appareils (D-152) sous Flotte : liste, fiche, invitation d'enregistrement
// et actions (associer, dissocier, suspendre, reactiver, revoquer,
// remplacer, reenregistrer D-220), toutes par fonction serveur journalisee.
// Terminal relie par Traccar (R5, D-282) : enregistrement sans invitation
// (nouveau?objet=passerelle).

export const AppareilsView = () => {
  const route = useRoute();
  if (route.vue !== VUE_APPAREILS || route.mode === 'liste') return <ListeAppareils />;
  if (route.mode === 'nouveau' && route.requete.objet === 'passerelle') return <EnregistrementTerminal />;
  if (route.mode === 'nouveau') return <InvitationAppareil />;
  if (route.mode === 'action' && route.action === ACTION_REENREGISTRER) return <InvitationAppareil appareilId={route.id ?? ''} key={route.id} />;
  if (route.mode === 'action' && route.action) return <ActionAppareilPage id={route.id ?? ''} action={route.action} />;
  return <DetailAppareil id={route.id ?? ''} />;
};

const ListeAppareils = () => {
  const { hasPermission } = useAuth();
  const [appareils, setAppareils] = useState<Appareil[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const { data, error } = await supabase.from('v_appareils').select(COLONNES_APPAREIL).order('identifiant_materiel');
    setErreur(error ? `Appareils indisponibles : ${error.message}` : '');
    setAppareils(error ? null : (data as unknown as Appareil[] | null) ?? []);
    setHeure(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const colonnes = useMemo<ColonneListe<Appareil>[]>(() => [
    { id: 'identifiant', libelle: 'Identifiant matériel', valeur: (a) => a.identifiant_materiel },
    { id: 'type', libelle: 'Type', valeur: (a) => libelleType(a.type_appareil) },
    { id: 'statut', libelle: 'État', valeur: (a) => statutAppareil(a.statut).libelle,
      rendu: (a) => <Puce teinte={statutAppareil(a.statut).teinte}>{statutAppareil(a.statut).libelle}</Puce> },
    { id: 'camion', libelle: 'Camion', valeur: (a) => a.immatriculation },
    { id: 'communication', libelle: 'Dernière communication', valeur: (a) => a.derniere_communication,
      rendu: (a) => { const e = etatCommunication(a.derniere_communication); return <Puce teinte={e.teinte}>{e.libelle}</Puce>; } },
    { id: 'batterie', libelle: 'Batterie', valeur: (a) => a.niveau_batterie, alignement: 'droite',
      rendu: (a) => (a.niveau_batterie == null ? '—' : `${Number(a.niveau_batterie).toLocaleString('fr-FR')} %`) },
    { id: 'site', libelle: 'Site', valeur: (a) => a.site_nom },
    { id: 'modele', libelle: 'Modèle', valeur: (a) => a.model, masquee: true },
    { id: 'version', libelle: 'Version application', valeur: (a) => a.version_application, masquee: true },
    { id: 'erreur', libelle: 'Dernière erreur', valeur: (a) => a.derniere_erreur, masquee: true },
  ], []);

  const filtres = useMemo<FiltreListe<Appareil>[]>(() => [
    { id: 'statut', libelle: 'État', options: Object.entries(STATUTS).map(([v, s]) => ({ valeur: v, libelle: s.libelle })),
      correspond: (a, v) => a.statut === v },
    { id: 'type', libelle: 'Type', options: Object.entries(LIBELLES_TYPE).map(([v, l]) => ({ valeur: v, libelle: l })),
      correspond: (a, v) => a.type_appareil === v },
  ], []);

  const liste = appareils ?? [];
  const synthese = (
    <section className="grid grid-cols-2 gap-3 lg:grid-cols-4" aria-label="Synthèse des appareils">
      {([
        ['Appareils', String(liste.length)],
        ['Actifs', String(liste.filter((a) => a.statut === 'actif').length)],
        ['En attente', String(liste.filter((a) => a.statut === 'en_attente').length)],
        ['Suspendus ou révoqués', String(liste.filter((a) => a.statut === 'suspendu' || a.statut === 'revoque').length)],
      ] as [string, string][]).map(([l, v]) => (
        <div key={l} className="rounded-2xl border border-bordure bg-surface p-4 shadow-carte">
          <p className="text-sm text-texte-3">{l}</p>
          <p className="text-2xl font-black text-texte">{appareils ? v : '—'}</p>
        </div>
      ))}
    </section>
  );

  return (
    <PageListe
      vue={VUE_APPAREILS}
      titre="Appareils"
      sousTitre="Tablettes, boîtiers GPS et traceurs : enregistrement, association aux camions, révocation"
      lignes={appareils}
      erreur={erreur}
      colonnes={colonnes}
      filtres={filtres}
      recherche={appareilCorrespond}
      placeholderRecherche="Rechercher un appareil, un camion..."
      cle={(a) => a.id}
      libelleOuverture={(a) => `Fiche ${a.identifiant_materiel}`}
      actions={hasPermission('vehicles', 'edit') && (
        <div className="flex flex-wrap gap-2">
          <a href={ecrireRoute({ vue: VUE_APPAREILS, mode: 'nouveau', requete: { objet: 'passerelle' } })}
            className="flex items-center gap-2 rounded-xl border border-bordure-forte bg-surface px-4 py-2 text-sm font-semibold text-texte">
            <Satellite className="h-4 w-4" /> Terminal relié par Traccar
          </a>
          <a href={routeNouveau(VUE_APPAREILS)} className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white shadow">
            <Plus className="h-4 w-4" /> Inviter un appareil
          </a>
        </div>
      )}
      synthese={synthese}
      nomExport="appareils"
      vide={{ message: 'Aucun appareil enregistré', detail: 'Créez une invitation, puis saisissez le code dans l\'application de la tablette.' }}
      onActualiser={charger}
      provenance={<Provenance source="registre des appareils (v_appareils) ; dernière communication et batterie transmises par l'appareil, heure du serveur" heure={heure} />}
    />
  );
};
