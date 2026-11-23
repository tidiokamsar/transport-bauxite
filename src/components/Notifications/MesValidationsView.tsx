import { useCallback, useEffect, useState } from 'react';
import { Bell, CheckCheck, ClipboardList, FileSignature, Inbox, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { AvisLimite } from '../ui/AvisLimite';
import { routeDetail } from '../ui/routeur';
import { ETATS_FICHE } from '../Fiches/cycleFiche';
import { TYPES_FICHE } from '../Fiches/fiches';

// Fiches a valider et documents a signer (D-139, revue du 2026-11-22,
// changement 10) : LECTURE SEULE des vues v_fiches_origine et v_documents
// (migration 20261130090000, security_invoker : perimetre du lecteur). La
// fonction serveur mes_validations n'est pas modifiee ; la decision se prend
// sur la page de la fiche ou du document, par ses regles serveur.
const ETATS_A_VALIDER = ['saisie_terminee', 'a_controler'];

interface FicheAValider {
  fiche_id: string; numero: string; type: string; module: string | null; site: string | null; date_fiche: string | null;
  etat: string; saisie_par: string | null; saisie_par_nom: string | null; saisie_le: string | null; engin: string | null; voyage: string | null; cuve: string | null;
}
interface DocumentASigner {
  id: string; reference: string | null; modele_nom: string | null; module: string | null; site: string | null; statut: string;
  objet_type: string | null; objet_id: string | null; fiche_id: string | null; fiche_numero: string | null;
  genere_le: string | null; etape_en_attente: string | null; role_attendu: string | null;
}

const libelleType = (t: string) => (TYPES_FICHE as Record<string, { libelle: string } | undefined>)[t]?.libelle ?? t;

/** Page ou le document se signe : sa fiche, le dossier du voyage ou la page du document de periode ; sinon aucune. */
const pageDocument = (d: DocumentASigner): string | null => {
  if (d.fiche_id) return routeDetail('fiches', d.fiche_id, 'documents');
  if (d.objet_type === 'voyage' && d.objet_id) return routeDetail('trips', d.objet_id, 'dossier');
  // Document de periode (etat mensuel de production, D-146 ; etats CBG, rapport de production) : sa page.
  if (d.objet_type === 'periode') return routeDetail('reports', d.id);
  return null;
};

// Mes validations et notifications (D-056). La boite est calculee par le
// serveur a chaque lecture, selon les droits et la separation des taches ;
// elle oriente vers l'ecran ou la decision se prend, elle n'autorise rien.

interface Element { categorie: string; objet: string; reference: string | null; detail: string | null; depuis: string | null; ecran: string }
interface Notification { id: string; notification_type: string; title: string; message: string | null; read: boolean | null; created_at: string }

const quand = (v: string | null) => (v ? new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }) : 'date inconnue');

export const MesValidationsView = ({ onAllerA }: { onAllerA: (vue: string) => void }) => {
  const [elements, setElements] = useState<Element[] | null>(null);
  const [notifications, setNotifications] = useState<Notification[] | null>(null);
  const [erreur, setErreur] = useState('');
  const { user, profile } = useAuth();
  const [fiches, setFiches] = useState<FicheAValider[] | null>(null);
  const [erreurFiches, setErreurFiches] = useState('');
  const [documents, setDocuments] = useState<DocumentASigner[] | null>(null);
  const [erreurDocuments, setErreurDocuments] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const [v, n, f, d] = await Promise.all([
      supabase.rpc('mes_validations'),
      supabase.from('notifications').select('id, notification_type, title, message, read, created_at').order('created_at', { ascending: false }).limit(100),
      supabase.from('v_fiches_origine')
        .select('fiche_id, numero, type, module, site, date_fiche, etat, saisie_par, saisie_par_nom, saisie_le, engin, voyage, cuve')
        .in('etat', ETATS_A_VALIDER).order('saisie_le', { ascending: true, nullsFirst: false }).limit(200),
      supabase.from('v_documents')
        .select('id, reference, modele_nom, module, site, statut, objet_type, objet_id, fiche_id, fiche_numero, genere_le, etape_en_attente, role_attendu')
        .in('statut', ['genere', 'en_signature']).not('etape_en_attente', 'is', null).order('genere_le', { ascending: true }).limit(200),
    ]);
    setErreur(v.error?.message ?? n.error?.message ?? '');
    setElements(((v.data ?? []) as Element[]).sort((a, b) => (a.depuis ?? '').localeCompare(b.depuis ?? '')));
    setNotifications((n.data ?? []) as Notification[]);
    setErreurFiches(f.error ? `Fiches illisibles : ${f.error.message}` : '');
    setFiches(f.error ? [] : (f.data ?? []) as FicheAValider[]);
    setErreurDocuments(d.error ? `Documents illisibles : ${d.error.message}` : '');
    setDocuments(d.error ? [] : (d.data ?? []) as DocumentASigner[]);
    setHeure(new Date());
  }, []);
  // Documents dont l'etape en attente revient au role du lecteur ; les
  // delegations de signature ne sont pas lues ici (ecart D-139 : la fonction
  // serveur signer_document reste seule juge de qui peut signer).
  const aSigner = (documents ?? []).filter((x) => !x.role_attendu || x.role_attendu === profile?.role);
  useEffect(() => { charger(); }, [charger]);

  const marquer = async (ids: string[] | null) => {
    const { error } = await supabase.rpc('marquer_notifications_lues', { p_ids: ids });
    if (error) { setErreur(error.message); return; }
    await charger();
  };
  const nonLues = (notifications ?? []).filter((n) => !n.read);
  const categories = [...new Set((elements ?? []).map((e) => e.categorie))];

  return <div className="space-y-5">
    <header className="flex flex-wrap items-center justify-between gap-3">
      <div><h2 className="text-2xl font-black text-stone-900">Mes validations</h2>
        <p className="text-sm text-stone-500">Ce qui attend votre décision selon vos droits, et les décisions qui vous concernent.</p></div>
      <button onClick={charger} className="flex items-center gap-2 rounded-lg border border-stone-200 bg-white px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
    </header>
    {erreur && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700">{erreur}</p>}

    <Panneau titre={`À traiter (${elements?.length ?? 0})`}>
      {elements === null ? <p>Chargement…</p> : elements.length === 0 ? <SansDonnees message="Rien n'attend votre décision" /> :
        <div className="space-y-4">{categories.map((cat) => <div key={cat}>
          <h3 className="mb-1 text-sm font-bold text-stone-700">{cat}</h3>
          <ul className="divide-y divide-stone-100 text-sm">{elements.filter((e) => e.categorie === cat).map((e, i) => <li key={`${e.objet}-${e.reference}-${i}`} className="flex flex-wrap items-center justify-between gap-2 py-2">
            <span><Inbox className="mr-1 inline h-4 w-4" /><b>{e.objet}</b>{e.reference && ` · ${e.reference}`}{e.detail && <span className="text-stone-600"> · {e.detail}</span>}
              <span className="block text-xs text-stone-500">Depuis le {quand(e.depuis)}</span></span>
            <button onClick={() => onAllerA(e.ecran)} aria-label={`Traiter ${e.objet} ${e.reference ?? ''}`.trim()} className="rounded border border-stone-300 px-2 py-1 text-xs">Ouvrir l'écran</button>
          </li>)}</ul>
        </div>)}</div>}
    </Panneau>

    <Panneau titre={`Fiches à valider (${fiches?.length ?? 0})`}>
      {erreurFiches && <p role="alert" className="mb-2 rounded-lg bg-red-50 p-3 text-sm text-red-700">{erreurFiches}</p>}
      <AvisLimite nombre={fiches?.length} limite={200} quoi="fiches à valider" />
      {fiches === null ? <p>Chargement…</p> : fiches.length === 0 ? <SansDonnees message="Aucune fiche saisie en attente de validation" /> :
        <ul className="divide-y divide-stone-100 text-sm">{fiches.map((f) => {
          const parMoi = !!user && f.saisie_par === user.id;
          const objet = f.voyage ?? f.engin ?? f.cuve;
          return <li key={f.fiche_id} className="flex flex-wrap items-center justify-between gap-2 py-2">
            <span><ClipboardList className="mr-1 inline h-4 w-4" /><b>{f.numero}</b> · {libelleType(f.type)}{objet && ` · ${objet}`}{f.site && <span className="text-stone-600"> · {f.site}</span>}
              {' '}<Puce teinte={ETATS_FICHE[f.etat]?.teinte ?? 'gris'}>{ETATS_FICHE[f.etat]?.libelle ?? f.etat}</Puce>
              {parMoi && <> <Puce teinte="orange">Saisie par vous : validation par une autre personne</Puce></>}
              <span className="block text-xs text-stone-500">Fiche du {f.date_fiche ?? 'date inconnue'} · saisie {f.saisie_par_nom ? `par ${f.saisie_par_nom} ` : ''}le {quand(f.saisie_le)}</span></span>
            <a href={routeDetail('fiches', f.fiche_id)} aria-label={`Ouvrir la fiche ${f.numero}`} className="rounded border border-stone-300 px-2 py-1 text-xs">Ouvrir la fiche</a>
          </li>;
        })}</ul>}
      <Provenance source="v_fiches_origine (états saisie terminée et à contrôler, votre périmètre), lecture seule" heure={heure} />
    </Panneau>

    <Panneau titre={`Documents à viser ou signer (${aSigner.length})`}>
      {erreurDocuments && <p role="alert" className="mb-2 rounded-lg bg-red-50 p-3 text-sm text-red-700">{erreurDocuments}</p>}
      <AvisLimite nombre={documents?.length} limite={200} quoi="documents en attente" />
      {documents === null ? <p>Chargement…</p> : aSigner.length === 0 ? <SansDonnees message="Aucun document n'attend votre visa ou votre signature" /> :
        <ul className="divide-y divide-stone-100 text-sm">{aSigner.map((d) => {
          const page = pageDocument(d);
          return <li key={d.id} className="flex flex-wrap items-center justify-between gap-2 py-2">
            <span><FileSignature className="mr-1 inline h-4 w-4" /><b>{d.reference ?? 'Document'}</b>{d.modele_nom && ` · ${d.modele_nom}`}{d.fiche_numero && ` · fiche ${d.fiche_numero}`}{d.site && <span className="text-stone-600"> · {d.site}</span>}
              <span className="block text-xs text-stone-500">Étape attendue : {d.etape_en_attente}{d.role_attendu ? ` (${d.role_attendu})` : ''} · généré le {quand(d.genere_le)}</span></span>
            {page ? <a href={page} aria-label={`Ouvrir le document ${d.reference ?? ''}`.trim()} className="rounded border border-stone-300 px-2 py-1 text-xs">Ouvrir</a>
              : <span className="text-xs text-stone-500">À signer depuis l'écran du module {d.module ?? ''}</span>}
          </li>;
        })}</ul>}
      <Provenance source="v_documents (étape obligatoire en attente pour votre rôle ; délégations non lues ici), lecture seule" heure={heure} />
    </Panneau>

    <Panneau titre={`Notifications (${nonLues.length} non lue${nonLues.length > 1 ? 's' : ''})`}>
      {nonLues.length > 0 && <button onClick={() => marquer(null)} className="mb-3 flex items-center gap-1 rounded border border-stone-300 px-2 py-1 text-xs"><CheckCheck className="h-3 w-3" /> Tout marquer comme lu</button>}
      {notifications === null ? <p>Chargement…</p> : notifications.length === 0 ? <SansDonnees message="Aucune notification" /> :
        <ul className="divide-y divide-stone-100 text-sm">{notifications.map((n) => <li key={n.id} className={`flex flex-wrap items-center justify-between gap-2 py-2 ${n.read ? 'text-stone-500' : ''}`}>
          <span><Bell className="mr-1 inline h-4 w-4" /><b>{n.title}</b>{!n.read && <> <Puce teinte="bleu">Nouveau</Puce></>}{n.message && <span className="block text-xs">{n.message}</span>}
            <span className="block text-xs text-stone-500">{quand(n.created_at)}</span></span>
          {!n.read && <button onClick={() => marquer([n.id])} aria-label={`Marquer comme lu ${n.title}`} className="rounded border border-stone-300 px-2 py-1 text-xs">Lu</button>}
        </li>)}</ul>}
    </Panneau>
  </div>;
};
