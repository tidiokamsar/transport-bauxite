import { useCallback, useEffect, useState } from 'react';
import { Camera, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { lireImmatriculations } from '../../lib/immatriculations';
import { useAuth } from '../../contexts/AuthContext';
import { PeseeVueEnsemble } from './PeseeVueEnsemble';
import { PeseeRelevesCbg } from './PeseeRelevesCbg';
import { PeseeFichesKogon } from './PeseeFichesKogon';
import { SaisieFiche } from './socle/SaisieFiche';
import { PeseeRapprochement } from './PeseeRapprochement';
import { PeseeAnomalies } from './PeseeAnomalies';
import { LectureTicketOcr } from './LectureTicketOcr';
import { DossierPeseeVoyage } from './DossierPeseeVoyage';
import type { ContextePesee, VoyageRef } from './peseeContexte';
import { FilAriane } from '../ui/PageDetail';
import { ListePieces } from '../ui/PiecesJointes';
import { SansDonnees } from '../ui/Panneau';
import { arianeModule } from '../ui/pages';
import { adresseCanonique, naviguer, useRoute } from '../ui/routeur';
import { BadgeVerite } from '../ui/Verite';
import { AideEcran } from '../ui/AideEcran';
import { TexteErreur } from '../ui/Etats';

// Pesee CBG a deux sources (D-081). CBG fait la pesee officielle (source A :
// releve CBG importe) ; l'agent KOGON releve ce qu'il observe sur sa fiche
// terrain (source B). Les deux sont conservees separement, puis rapprochees ;
// chaque anomalie est decidee par une personne, jamais fusionnee d'office.
// Pages D-090 (D-088 suite) : chaque espace a son adresse
// (#/tickets-cbg/releves, /fiches, /rapprochement?releve=, /anomalies) ; les
// pieces d'un releve s'ouvrent en page (#/tickets-cbg/pieces?releve=).

// D-145 (correction du proprietaire, 2026-11-22) : l'agent KOGON poste au depot
// releve sur sa fiche FCBG chaque pesee CBG (il ne pese pas) : espace B. La FR
// du chauffeur garde seulement le numero du ticket (D-138), qui retrouve la
// rotation. Saisie de la FCBG : #/tickets-cbg/fiche/saisir?numero=...
type Onglet = 'ensemble' | 'releves' | 'fiches' | 'rapprochement' | 'anomalies' | 'dossier';
const ONGLETS: [Onglet, string][] = [
  ['ensemble', 'Vue d’ensemble'],
  ['releves', 'A. Relevés officiels CBG'],
  ['fiches', "B. Fiches de l'agent KOGON"],
  ['rapprochement', 'C. Rapprochement'],
  ['anomalies', 'D. Anomalies et validations'],
  ['dossier', 'E. Dossier de pesée'],
];

export const TicketsCbgView = () => {
  const { hasPermission, user } = useAuth();
  const route = useRoute();
  const enPesee = route.vue === 'tickets-cbg';
  const onglet: Onglet = (enPesee && ONGLETS.find(([id]) => id === route.id)?.[0]) || 'ensemble';
  const releveChoisi = enPesee ? route.requete.releve ?? null : null;
  const setOnglet = (o: Onglet, requete = '') => naviguer(adresseCanonique(`#/tickets-cbg/${o}${requete}`));
  const [ctx, setCtx] = useState<ContextePesee | null>(null);
  const [erreur, setErreur] = useState('');
  const [version, setVersion] = useState(0);

  const charger = useCallback(async () => {
    const [si, v, t] = await Promise.all([
      supabase.from('sites').select('id, name').order('name'),
      lireImmatriculations(),
      supabase.from('trips').select('id, reference, planned_date, departure_site_id, arrival_site_id, vehicle_id, etat')
        .order('planned_date', { ascending: false }).limit(500),
    ]);
    setErreur(si.error?.message ?? (v.erreur || t.error?.message) ?? '');
    setCtx({
      sites: (si.data ?? []).map((x) => ({ id: x.id as string, libelle: x.name as string })),
      engins: new Map(v.engins.map((x) => [x.id, x.registration])),
      voyages: (t.data ?? []) as VoyageRef[],
      peutEcrire: hasPermission('trips', 'create') || hasPermission('trips', 'edit'),
      peutValider: hasPermission('invoices', 'create') || hasPermission('invoices', 'edit'),
      peutParametrer: hasPermission('settings', 'create') || hasPermission('settings', 'edit'),
      utilisateur: user?.id ?? null,
    });
  }, [hasPermission, user]);
  useEffect(() => { charger(); }, [charger]);

  const voirRapprochement = (id: string) => setOnglet('rapprochement', `?releve=${encodeURIComponent(id)}`);

  if (enPesee && route.mode === 'action' && route.id === 'fiche' && route.action === 'saisir') {
    return <SaisieFiche vue="tickets-cbg/fiches" numeroInitial={route.requete.numero ?? ''} />;
  }

  if (enPesee && route.mode === 'detail' && route.id === 'pieces') {
    const ref = route.requete.ref ?? 'relevé';
    return <div className="space-y-4">
      <FilAriane elements={arianeModule('tickets-cbg', 'Pesée CBG', { libelle: `Relevé ${ref}`, vers: adresseCanonique('#/tickets-cbg/releves') }, { libelle: 'Pièces' })} />
      <h1 className="text-2xl font-black text-texte">Pièces du relevé CBG {ref}</h1>
      <p className="text-sm text-texte-3">Fichier original et justificatifs du relevé officiel : jamais supprimés, une annulation est motivée et conservée.</p>
      {releveChoisi ? <ListePieces objetType="releve_cbg" objetId={releveChoisi} peutDeposer={ctx?.peutEcrire ?? false} />
        : <SansDonnees message="Relevé non précisé" detail="Ouvrir les pièces depuis la liste des relevés." />}
      <a href={adresseCanonique('#/tickets-cbg/releves')} className="inline-block text-sm font-medium text-texte-2 hover:underline">Retour aux relevés</a>
    </div>;
  }

  // D-243 : lecture d'un ticket par photo (OCR propose, humain confirme) :
  // #/tickets-cbg/ocr?voyage=<id>, ouverte depuis cet ecran et la fiche voyage.
  if (enPesee && route.mode === 'detail' && route.id === 'ocr') {
    return <div className="space-y-4">
      <FilAriane elements={arianeModule('tickets-cbg', 'Pesée CBG', { libelle: 'Lire un ticket (photo)' })} />
      <h1 className="text-2xl font-black text-texte">Lire un ticket CBG (photo)</h1>
      {!ctx ? <p className="text-sm text-texte-3">Chargement des référentiels…</p>
        : <LectureTicketOcr voyages={ctx.voyages} engins={ctx.engins} peutEcrire={ctx.peutEcrire} voyageInitial={route.requete.voyage ?? null} />}
      <a href={adresseCanonique('#/tickets-cbg/releves')} className="inline-block text-sm font-medium text-texte-2 hover:underline">Retour à la pesée CBG</a>
    </div>;
  }

  return <div className="space-y-5">
    <header className="flex flex-wrap items-center justify-between gap-3">
      <div><p className="text-xs font-semibold uppercase tracking-wide text-texte-3">Contrôle de production · Source officielle CBG</p><h2 className="text-2xl font-black text-texte">Pesée CBG &amp; rapprochement</h2>
        <p className="text-sm text-texte-3">CBG pèse au dépôt (relevé officiel, source 1) ; l'agent KOGON relève chaque pesée sur sa fiche (source 2), il ne pèse pas. Deux sources conservées, rapprochées, chaque écart décidé par une personne.</p>
        <AideEcran vue="tickets-cbg" className="mt-2" /></div>
      <div className="flex flex-wrap gap-2">
        {ctx?.peutEcrire && <a href={adresseCanonique('#/tickets-cbg/ocr')} className="flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm font-semibold text-lien"><Camera className="h-4 w-4" /> Lire un ticket (photo)</a>}
        {ctx?.peutEcrire && <a href={adresseCanonique('#/tickets-cbg/fiche/saisir')} className="flex items-center rounded-lg bg-action px-3 py-2 text-sm font-semibold text-action-texte hover:bg-action-survol">Enregistrer un ticket</a>}
        <button onClick={() => { charger(); setVersion((x) => x + 1); }} className="flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
      </div>
    </header>
    <aside aria-label="Règle de gestion" className="rounded-lg border border-bordure bg-info-doux p-3 text-sm text-info-texte">
      <strong className="mr-2 font-semibold uppercase tracking-wide">Règle de gestion</strong>
      Le net du ticket CBG fait foi. La saisie KOGON sert de contrôle, jamais de seconde pesée ; chaque écart est décidé par une personne et tracé.
    </aside>
    <nav role="tablist" aria-label="Espaces de la pesée" className="flex flex-wrap gap-2">
      {ONGLETS.map(([id, texte]) => <a key={id} role="tab" aria-selected={onglet === id} href={adresseCanonique(`#/tickets-cbg/${id}`)}
        className={`rounded-lg px-3 py-2 text-sm font-semibold ${onglet === id ? 'bg-texte text-surface' : 'border border-bordure bg-surface text-texte-2'}`}>{texte}</a>)}
    </nav>
    <p className="flex flex-wrap items-center gap-2 text-xs text-texte-3" aria-label="Fiabilité des poids">
      <BadgeVerite niveau="officiel" libelle="Source 1 : relevé CBG, fait foi" />
      <BadgeVerite niveau="saisi" libelle="Source 2 : relevé KOGON, contrôle" />
      <BadgeVerite niveau="valide" libelle="Retenu après rapprochement" />
    </p>
    {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
    {!ctx ? <p className="text-sm text-texte-3">Chargement des référentiels…</p> : <div key={version}>
      {onglet === 'ensemble' && <PeseeVueEnsemble ctx={ctx} onRapproche={voirRapprochement} />}
      {onglet === 'releves' && <PeseeRelevesCbg ctx={ctx} onRapproche={voirRapprochement} />}
      {onglet === 'fiches' && <PeseeFichesKogon ctx={ctx} />}
      {onglet === 'rapprochement' && <PeseeRapprochement key={releveChoisi ?? ''} ctx={ctx} releveInitial={releveChoisi} />}
      {onglet === 'anomalies' && <PeseeAnomalies ctx={ctx} />}
      {onglet === 'dossier' && <DossierPeseeVoyage voyages={ctx.voyages} />}
    </div>}
  </div>;
};
