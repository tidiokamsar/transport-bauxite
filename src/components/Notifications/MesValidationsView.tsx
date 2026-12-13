import { useCallback, useEffect, useMemo, useState } from 'react';
import { Bell, CheckCheck, Hourglass, Inbox, ListChecks, RefreshCw, UserCheck, Zap } from 'lucide-react';
import { TuileIndicateur } from '../ui/TuileIndicateur';
import { libelleRole } from '../../routes/niveaux';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { libelleAge, lienAction, regrouperParCategorie, teinteAge, type ElementValidation } from './validations';
import { EtapesDeclarees } from '../Trips/EtapesDeclarees';
import { useAuth } from '../../contexts/AuthContext';
import { TexteErreur } from '../ui/Etats';
import { TitreModule } from '../ui/TitreModule';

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
  const { hasPermission, profile } = useAuth();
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
    setElements(v.error ? null : ((v.data ?? []) as ElementValidation[]));
    setErreurNotifications(n.error ? `Notifications indisponibles : ${n.error.message}` : '');
    setNotifications(n.error ? null : (n.data ?? []) as Notification[]);
    setHeure(v.error ? null : new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const marquer = async (ids: string[] | null) => {
    const { error } = await supabase.rpc('marquer_notifications_lues', { p_ids: ids });
    if (error) { setErreurNotifications(error.message); return; }
    await charger();
  };
  const nonLues = (notifications ?? []).filter((n) => !n.read);
  const groupes = useMemo(() => regrouperParCategorie(elements ?? []), [elements]);

  const [categorie, setCategorie] = useState('');
  const [recherche, setRecherche] = useState('');
  const [retardSeulement, setRetardSeulement] = useState(false);
  const categorieActive = groupes.some((g) => g.categorie === categorie) ? categorie : '';
  const terme = recherche.trim().toLocaleLowerCase('fr');
  const visibles = (elements ?? []).filter((e) =>
    (!categorieActive || e.categorie === categorieActive) &&
    (!retardSeulement || (e.age_heures ?? 0) > 48) &&
    (!terme || [e.reference, e.objet, e.detail].some((v) => v?.toLocaleLowerCase('fr').includes(terme)))
  );
  const enRetard = (elements ?? []).filter((e) => (e.age_heures ?? 0) > 48).length;
  const CELLULE = 'px-3 py-2.5';

  return <div className="space-y-5">
    <header className="flex flex-wrap items-start justify-between gap-3">
      <TitreModule balise="h1" titre="Mes validations" sousTitre={<>Ce qui attend votre décision selon vos droits, et les décisions qui vous concernent.</>} />
      <button onClick={charger} className="flex items-center gap-2 rounded-xl border border-bordure bg-surface px-4 py-2 text-sm font-semibold text-texte-2 shadow-sm hover:bg-surface-2"><RefreshCw className="h-4 w-4" /> Actualiser</button>
    </header>

    <div className="grid gap-5 xl:grid-cols-[minmax(0,1fr)_20rem]">
      <div className="min-w-0 space-y-5">
        <section aria-label="Synthèse des validations" className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
          <TuileIndicateur libelle="À traiter" valeur={elements ? elements.length : erreur ? null : undefined} teinte="orange" icone={<ListChecks className="h-5 w-5" />} />
          <TuileIndicateur libelle="En attente depuis plus de 48 h" valeur={elements ? enRetard : erreur ? null : undefined} teinte={enRetard > 0 ? 'rouge' : 'vert'} icone={<Hourglass className="h-5 w-5" />} />
          <TuileIndicateur libelle="Catégories concernées" valeur={elements ? groupes.length : erreur ? null : undefined} teinte="violet" icone={<Inbox className="h-5 w-5" />} />
          <TuileIndicateur libelle="Notifications non lues" valeur={notifications ? nonLues.length : erreurNotifications ? null : undefined} teinte="bleu" icone={<Bell className="h-5 w-5" />} />
        </section>

        <Panneau titre={elements ? `À traiter (${elements.length})` : 'À traiter'} icone={<ListChecks className="h-5 w-5" />}>
          {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
          {groupes.length > 0 && <nav aria-label="Catégories à traiter" className="-mt-1 mb-3 flex flex-wrap gap-1 border-b border-bordure">
            {[{ categorie: '', n: elements?.length ?? 0, libelle: 'Toutes' }, ...groupes.map((g) => ({ categorie: g.categorie, n: g.elements.length, libelle: g.categorie }))].map((g) => (
              <button key={g.libelle} type="button" onClick={() => setCategorie(g.categorie)} aria-pressed={categorieActive === g.categorie}
                className={`-mb-px border-b-2 px-3 py-2 text-sm font-semibold ${categorieActive === g.categorie ? 'border-action text-action-doux-texte' : 'border-transparent text-texte-3 hover:text-texte'}`}>
                {g.libelle} ({g.n})
              </button>))}
          </nav>}
          {elements && elements.length > 0 && <div className="mb-3 flex flex-wrap items-end gap-3 text-sm">
            <label className="grid flex-1 gap-1">Rechercher une validation
              <input type="search" value={recherche} onChange={(e) => setRecherche(e.target.value)}
                placeholder="Référence, objet ou détail" className="rounded-lg border border-bordure bg-surface px-3 py-2" />
            </label>
            <label className="flex items-center gap-2 py-2">
              <input type="checkbox" checked={retardSeulement} onChange={(e) => setRetardSeulement(e.target.checked)} />
              Plus de 48 h uniquement
            </label>
            <p role="status" className="py-2 text-texte-3">{visibles.length} sur {elements.length} à traiter</p>
          </div>}
          {elements === null ? (erreur ? null : <p>Chargement…</p>) : elements.length === 0 ? <SansDonnees message="Rien n'attend votre décision" /> :
            visibles.length === 0 ? <SansDonnees message="Aucune validation ne correspond aux filtres." /> :
            <div className="overflow-x-auto rounded-xl border border-bordure">
              <table className="w-full text-sm">
                <thead className="bg-surface-2 text-left text-xs font-semibold uppercase tracking-wide text-texte-3">
                  <tr><th className={CELLULE}>Demande</th><th className={CELLULE}>Type</th><th className={CELLULE}>Référence</th><th className={CELLULE}>Depuis</th><th className={CELLULE}>Ancienneté</th><th className={CELLULE}>Attendu</th><th className={`${CELLULE} text-right`}>Action</th></tr>
                </thead>
                <tbody className="divide-y divide-bordure">{visibles.map((e, i) => {
                  const lien = lienAction(e);
                  const libelle = `Traiter ${e.objet} ${e.reference ?? ''}`.trim();
                  return <tr key={`${e.objet}-${e.objet_id ?? e.reference}-${i}`} className="hover:bg-surface-2/60">
                    <td className={CELLULE}><b className="text-texte">{e.objet}</b>{e.detail && <span className="block text-xs text-texte-3">{e.detail}</span>}</td>
                    <td className={CELLULE}><Puce teinte="bleu">{e.categorie}</Puce></td>
                    <td className={`${CELLULE} font-medium`}>{e.reference ?? '—'}</td>
                    <td className={`${CELLULE} whitespace-nowrap text-texte-2`}>{quand(e.depuis)}</td>
                    <td className={CELLULE}><Puce teinte={teinteAge(e.age_heures)}>{libelleAge(e.age_heures)}</Puce></td>
                    <td className={`${CELLULE} text-texte-2`}>{e.role_attendu ?? '—'}</td>
                    <td className={`${CELLULE} text-right`}>{lien
                      ? <a href={lien} aria-label={libelle} className="inline-flex rounded-lg border border-bordure-forte bg-surface px-3 py-1 text-xs font-semibold hover:bg-surface-2">Ouvrir</a>
                      : <button onClick={() => onAllerA(e.ecran)} aria-label={libelle} className="rounded-lg border border-bordure-forte bg-surface px-3 py-1 text-xs font-semibold hover:bg-surface-2">Ouvrir l'écran</button>}</td>
                  </tr>;
                })}</tbody>
              </table>
            </div>}
          <Provenance source="mes_validations (droits, périmètre de site et séparation des tâches appliqués par le serveur), lecture seule" heure={heure} />
        </Panneau>
      </div>
      <aside className="space-y-5">
        <Panneau titre="Mon rôle de validation" icone={<UserCheck className="h-5 w-5" />}>
          <p><Puce teinte="orange">{libelleRole(profile?.role)}</Puce></p>
          <p className="mt-2 text-xs text-texte-3">La file applique vos droits, votre périmètre de site et la séparation des tâches : vous ne validez jamais votre propre saisie.</p>
        </Panneau>
        <Panneau titre="Actions rapides" icone={<Zap className="h-5 w-5" />}>
          <div className="grid gap-2">
            <button type="button" onClick={charger} className="flex items-center gap-3 rounded-xl border border-bordure px-3 py-2.5 text-left text-sm font-semibold hover:bg-surface-2"><RefreshCw className="h-4 w-4 text-info-texte" /> Actualiser la file</button>
            {nonLues.length > 0 && <button type="button" onClick={() => marquer(null)} className="flex items-center gap-3 rounded-xl border border-bordure px-3 py-2.5 text-left text-sm font-semibold hover:bg-surface-2"><CheckCheck className="h-4 w-4 text-succes-texte" /> Tout marquer comme lu</button>}
            <button type="button" onClick={() => onAllerA('alerts')} className="flex items-center gap-3 rounded-xl border border-bordure px-3 py-2.5 text-left text-sm font-semibold hover:bg-surface-2"><Bell className="h-4 w-4 text-danger-texte" /> Centre des décisions</button>
          </div>
        </Panneau>
      </aside>
    </div>

    {/* D-213 : etapes de rotation declarees par les tablettes, confirmees ici en un clic. */}
    {hasPermission('trips', 'view') && <EtapesDeclarees masquerSiVide={!(hasPermission('trips', 'edit') || hasPermission('trips', 'create'))} />}

    <Panneau icone={<Bell className="h-5 w-5" />} titre={notifications ? `Notifications (${nonLues.length} non lue${nonLues.length > 1 ? 's' : ''})` : 'Notifications'}>
      {erreurNotifications && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreurNotifications}</TexteErreur></p>}
      {nonLues.length > 0 && <button onClick={() => marquer(null)} className="mb-3 flex items-center gap-1 rounded border border-bordure-forte px-2 py-1 text-xs"><CheckCheck className="h-3 w-3" /> Tout marquer comme lu</button>}
      {notifications === null ? (erreurNotifications ? null : <p>Chargement…</p>) : notifications.length === 0 ? <SansDonnees message="Aucune notification" /> :
        <ul className="divide-y divide-bordure text-sm">{notifications.map((n) => <li key={n.id} className={`flex flex-wrap items-center justify-between gap-2 py-2 ${n.read ? 'text-texte-3' : ''}`}>
          <span><Bell className="mr-1 inline h-4 w-4" /><b>{n.title}</b>{!n.read && <> <Puce teinte="bleu">Nouveau</Puce></>}{n.message && <span className="block text-xs">{n.message}</span>}
            <span className="block text-xs text-texte-3">{quand(n.created_at)}</span></span>
          {!n.read && <button onClick={() => marquer([n.id])} aria-label={`Marquer comme lu ${n.title}`} className="rounded border border-bordure-forte px-2 py-1 text-xs">Lu</button>}
        </li>)}</ul>}
    </Panneau>
  </div>;
};
