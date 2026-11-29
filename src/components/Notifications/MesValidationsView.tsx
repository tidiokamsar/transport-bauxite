import { useCallback, useEffect, useMemo, useState } from 'react';
import { Bell, CheckCheck, Inbox, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { libelleAge, lienAction, regrouperParCategorie, teinteAge, type ElementValidation } from './validations';
import { EtapesDeclarees } from '../Trips/EtapesDeclarees';
import { useAuth } from '../../contexts/AuthContext';
import { TexteErreur } from '../ui/Etats';

// Mes validations et notifications (D-056, lot T3). La file est calculee par
// la fonction serveur mes_validations a chaque lecture, selon les droits, le
// perimetre de site et la separation des taches (T3-05 : jamais ce que
// l'utilisateur doit faire valider par un autre, ni l'acte de son delegant
// ou de son delegue). Elle couvre aussi les fiches a valider ou a corriger,
// les documents a viser ou signer, les tares, distances, lignes de
// reconciliation, anomalies de pesee, ecarts FER et rotations a cloturer.
// Chaque ligne renvoie a la page d'action du module ; la boite n'autorise et
// ne decide rien.

interface Notification { id: string; notification_type: string; title: string; message: string | null; read: boolean | null; created_at: string }

const quand = (v: string | null) => (v ? new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }) : 'date inconnue');

export const MesValidationsView = ({ onAllerA }: { onAllerA: (vue: string) => void }) => {
  const { hasPermission } = useAuth();
  const [elements, setElements] = useState<ElementValidation[] | null>(null);
  const [notifications, setNotifications] = useState<Notification[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [erreurNotifications, setErreurNotifications] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const [v, n] = await Promise.all([
      supabase.rpc('mes_validations'),
      supabase.from('notifications').select('id, notification_type, title, message, read, created_at').order('created_at', { ascending: false }).limit(100),
    ]);
    setErreur(v.error ? `File de validations indisponible : ${v.error.message}` : '');
    setElements(v.error ? [] : ((v.data ?? []) as ElementValidation[]));
    setErreurNotifications(n.error ? `Notifications indisponibles : ${n.error.message}` : '');
    setNotifications(n.error ? [] : (n.data ?? []) as Notification[]);
    setHeure(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const marquer = async (ids: string[] | null) => {
    const { error } = await supabase.rpc('marquer_notifications_lues', { p_ids: ids });
    if (error) { setErreurNotifications(error.message); return; }
    await charger();
  };
  const nonLues = (notifications ?? []).filter((n) => !n.read);
  const groupes = useMemo(() => regrouperParCategorie(elements ?? []), [elements]);

  return <div className="space-y-5">
    <header className="flex flex-wrap items-center justify-between gap-3">
      <div><h2 className="text-2xl font-black text-texte">Mes validations</h2>
        <p className="text-sm text-texte-3">Ce qui attend votre décision selon vos droits, et les décisions qui vous concernent.</p></div>
      <button onClick={charger} className="flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
    </header>
    {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}

    {groupes.length > 0 && <nav aria-label="Catégories à traiter" className="flex flex-wrap gap-2">
      {groupes.map((g) => <a key={g.categorie} href={`#categorie-${encodeURIComponent(g.categorie)}`}
        onClick={(ev) => { ev.preventDefault(); document.getElementById(`categorie-${g.categorie}`)?.scrollIntoView({ behavior: 'smooth' }); }}
        className="rounded-full border border-bordure bg-surface px-3 py-1 text-xs font-semibold text-texte-2">{g.categorie} ({g.elements.length})</a>)}
    </nav>}

    <Panneau titre={`À traiter (${elements?.length ?? 0})`}>
      {elements === null ? <p>Chargement…</p> : elements.length === 0 ? <SansDonnees message="Rien n'attend votre décision" /> :
        <div className="space-y-4">{groupes.map((g) => <section key={g.categorie} id={`categorie-${g.categorie}`} aria-label={`${g.categorie} (${g.elements.length})`}>
          <h3 className="mb-1 text-sm font-bold text-texte-2">{g.categorie} <span className="font-normal text-texte-3">({g.elements.length})</span></h3>
          <ul className="divide-y divide-bordure text-sm">{g.elements.map((e, i) => {
            const lien = lienAction(e);
            const libelle = `Traiter ${e.objet} ${e.reference ?? ''}`.trim();
            return <li key={`${e.objet}-${e.objet_id ?? e.reference}-${i}`} className="flex flex-wrap items-center justify-between gap-2 py-2">
              <span className="min-w-0"><Inbox className="mr-1 inline h-4 w-4" /><b>{e.objet}</b>{e.reference && ` · ${e.reference}`}{e.detail && <span className="text-texte-2"> · {e.detail}</span>}
                <span className="block text-xs text-texte-3">
                  Depuis le {quand(e.depuis)}{' '}<Puce teinte={teinteAge(e.age_heures)}>{libelleAge(e.age_heures)}</Puce>
                  {e.role_attendu && <> · Attendu : {e.role_attendu}</>}
                </span></span>
              {lien
                ? <a href={lien} aria-label={libelle} className="rounded border border-bordure-forte px-2 py-1 text-xs">Ouvrir</a>
                : <button onClick={() => onAllerA(e.ecran)} aria-label={libelle} className="rounded border border-bordure-forte px-2 py-1 text-xs">Ouvrir l'écran</button>}
            </li>;
          })}</ul>
        </section>)}</div>}
      <Provenance source="mes_validations (droits, périmètre de site et séparation des tâches appliqués par le serveur), lecture seule" heure={heure} />
    </Panneau>

    {/* D-213 : etapes de rotation declarees par les tablettes, confirmees ici en un clic. */}
    {hasPermission('trips', 'view') && <EtapesDeclarees masquerSiVide={!(hasPermission('trips', 'edit') || hasPermission('trips', 'create'))} />}

    <Panneau titre={`Notifications (${nonLues.length} non lue${nonLues.length > 1 ? 's' : ''})`}>
      {erreurNotifications && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreurNotifications}</TexteErreur></p>}
      {nonLues.length > 0 && <button onClick={() => marquer(null)} className="mb-3 flex items-center gap-1 rounded border border-bordure-forte px-2 py-1 text-xs"><CheckCheck className="h-3 w-3" /> Tout marquer comme lu</button>}
      {notifications === null ? <p>Chargement…</p> : notifications.length === 0 ? <SansDonnees message="Aucune notification" /> :
        <ul className="divide-y divide-bordure text-sm">{notifications.map((n) => <li key={n.id} className={`flex flex-wrap items-center justify-between gap-2 py-2 ${n.read ? 'text-texte-3' : ''}`}>
          <span><Bell className="mr-1 inline h-4 w-4" /><b>{n.title}</b>{!n.read && <> <Puce teinte="bleu">Nouveau</Puce></>}{n.message && <span className="block text-xs">{n.message}</span>}
            <span className="block text-xs text-texte-3">{quand(n.created_at)}</span></span>
          {!n.read && <button onClick={() => marquer([n.id])} aria-label={`Marquer comme lu ${n.title}`} className="rounded border border-bordure-forte px-2 py-1 text-xs">Lu</button>}
        </li>)}</ul>}
    </Panneau>
  </div>;
};
