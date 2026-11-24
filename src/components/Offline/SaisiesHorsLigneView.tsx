import { useEffect, useMemo, useState } from 'react';
import { Download, RefreshCw } from 'lucide-react';
import { offlineManager, ABANDON_PERMIS, CORRECTION_PERMISE, type OfflineTransaction } from '../../lib/offline';
import {
  LIBELLES_ETAT, documentAssistance, etatAffiche, nomFichierAssistance, trierJournal, type EtatAffiche,
} from '../../lib/saisiesHorsLigne';
import { formaterDateCopie } from '../../lib/copiesLecture';
import { LIBELLE_CONNEXION_REQUISE } from '../../lib/connexionRequise';
import { demanderConfirmation } from '../ui/confirmation';
import { Badge, type TeinteStatut } from '../ui/Badge';
import { Bandeau, MessageErreur } from '../ui/Etats';
import { Panneau, SansDonnees } from '../ui/Panneau';
import { classesBouton } from '../ui/classesBouton';
import { useEnLigne } from '../ui/horsConnexion';
import { effacerAnnonce, lireAnnonce, routeDetail, useRoute } from '../ui/routeur';
import { CorrectionSaisieView } from './CorrectionSaisieView';

// Saisies hors connexion du compte connecte (T6-07, doc 22 section 11) :
// file locale de CE compte seulement (TD-13), etat de chaque saisie, motif du
// serveur, relance manuelle, abandon confirme et trace (jamais supprime),
// export pour l'assistance. Aucune saisie n'est presentee comme validee :
// une saisie acceptee par le serveur quitte la file. Une saisie refusee ou a
// arbitrer se corrige (D-210) : /mon-compte/saisies-hors-ligne/<id> ouvre son
// formulaire pre-rempli, l'envoi cree une nouvelle saisie liee a l'originale.

const TEINTES: Record<EtatAffiche, TeinteStatut> = {
  en_attente: 'attention',
  en_cours: 'info',
  envoyee: 'info',
  refusee: 'danger',
  a_arbitrer: 'danger',
  abandonnee: 'annule',
  corrigee: 'annule',
};

const FILTRES: { id: 'toutes' | EtatAffiche; libelle: string }[] = [
  { id: 'toutes', libelle: 'Toutes' },
  { id: 'en_attente', libelle: 'En attente' },
  { id: 'envoyee', libelle: 'Envoyées' },
  { id: 'refusee', libelle: 'Refusées' },
  { id: 'a_arbitrer', libelle: 'À arbitrer' },
  { id: 'abandonnee', libelle: 'Abandonnées' },
  { id: 'corrigee', libelle: 'Corrigées' },
];

const BOUTON = classesBouton('secondaire');

export const SaisiesHorsLigneView = () => {
  const route = useRoute();
  if (route.vue === 'saisies-hors-ligne' && route.mode === 'detail' && route.id) return <CorrectionSaisieView id={route.id} />;
  return <JournalSaisies />;
};

const JournalSaisies = () => {
  const enLigne = useEnLigne();
  const [annonce] = useState(lireAnnonce);
  useEffect(() => { effacerAnnonce(); }, []);
  const [journal, setJournal] = useState<OfflineTransaction[]>(() => offlineManager.getJournal());
  const [filtre, setFiltre] = useState<(typeof FILTRES)[number]['id']>('toutes');
  const [message, setMessage] = useState<{ ok: boolean; texte: string } | null>(null);
  // onSyncUpdate signale toute modification de la file (envoi, accuse, abandon, autre onglet).
  useEffect(() => offlineManager.onSyncUpdate(() => setJournal(offlineManager.getJournal())), []);
  useEffect(() => offlineManager.onConnectionChange(() => setJournal(offlineManager.getJournal())), []);

  const statut = offlineManager.getQueueStatus();
  const diag = offlineManager.diagnostic();
  const lignes = useMemo(() => trierJournal(journal).filter((t) => {
    if (filtre === 'toutes') return true;
    const e = etatAffiche(t.status, statut.isSyncing);
    return filtre === 'envoyee' ? e === 'envoyee' || e === 'en_cours' : e === filtre;
  }), [journal, filtre, statut.isSyncing]);
  const aEnvoyer = statut.enAttente + statut.envoye;

  const relancer = async () => {
    setMessage(null);
    await offlineManager.syncQueue();
    const s = offlineManager.getQueueStatus();
    setMessage({ ok: true, texte: s.enAttente + s.envoye > 0
      ? `Envoi tenté : ${s.enAttente + s.envoye} saisie(s) toujours sans accusé « accepté ».`
      : 'Envoi terminé : aucune saisie en attente.' });
  };

  const abandonner = async (t: OfflineTransaction) => {
    setMessage(null);
    const ok = await demanderConfirmation({
      titre: 'Abandonner la saisie',
      message: `Abandonner « ${t.fonction.replace(/_/g, ' ')} » saisie le ${formaterDateCopie(t.timestamp)} ? `
        + 'Elle ne sera jamais envoyée au serveur. Elle reste visible ici, à l\'état « abandonnée », et figure dans l\'export pour l\'assistance.',
      confirmer: 'Abandonner',
      danger: true,
    });
    if (!ok) return;
    const r = await offlineManager.abandonner(t.id);
    setMessage(r.ok ? { ok: true, texte: 'Saisie abandonnée : elle reste tracée sur ce poste.' } : { ok: false, texte: r.motif });
    setJournal(offlineManager.getJournal());
  };

  const exporter = () => {
    const maintenant = Date.now();
    const doc = documentAssistance(offlineManager.getJournal(), offlineManager.diagnostic(), {
      maintenant, enLigne, userAgent: typeof navigator !== 'undefined' ? navigator.userAgent : undefined,
    });
    const url = URL.createObjectURL(new Blob([JSON.stringify(doc, null, 2)], { type: 'application/json' }));
    const a = document.createElement('a');
    a.href = url;
    a.download = nomFichierAssistance(maintenant);
    document.body.appendChild(a);
    a.click();
    a.remove();
    URL.revokeObjectURL(url);
  };

  return (
    <div className="max-w-5xl space-y-5">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 className="text-2xl font-black text-texte">Saisies hors connexion</h1>
          <p className="text-texte-3">
            Saisies de votre compte enregistrées sur ce poste. Une saisie n'est enregistrée qu'après l'accusé « accepté » du serveur ; elle quitte alors cette liste.
          </p>
        </div>
        <div className="flex flex-wrap gap-2">
          <button type="button" onClick={exporter} disabled={journal.length === 0} className={BOUTON}>
            <Download className="h-4 w-4" /> Exporter pour l'assistance
          </button>
          <button type="button" onClick={() => { void relancer(); }} disabled={!enLigne || aEnvoyer === 0 || statut.isSyncing}
            title={!enLigne ? LIBELLE_CONNEXION_REQUISE : undefined} className={classesBouton('principal')}>
            <RefreshCw className={`h-4 w-4 ${statut.isSyncing ? 'animate-spin' : ''}`} />
            {!enLigne ? LIBELLE_CONNEXION_REQUISE : statut.isSyncing ? 'Envoi en cours' : 'Relancer l\'envoi'}
          </button>
        </div>
      </div>

      {!enLigne && (
        <Bandeau niveau="attention">
          Hors connexion : les saisies restent sur ce poste et partiront au retour du réseau. Rien n'est validé tant que le serveur n'a pas répondu.
        </Bandeau>
      )}
      {annonce && <Bandeau niveau="info">{annonce}</Bandeau>}
      {message && (message.ok ? <Bandeau niveau="info">{message.texte}</Bandeau> : <MessageErreur>{message.texte}</MessageErreur>)}

      <Panneau titre="Synthèse">
        <dl className="grid grid-cols-2 gap-3 text-sm sm:grid-cols-6" data-testid="synthese-saisies">
          <div><dt className="text-texte-3">En attente</dt><dd className="text-xl font-bold text-texte">{statut.enAttente}</dd></div>
          <div><dt className="text-texte-3">Envoyées, accusé attendu</dt><dd className="text-xl font-bold text-texte">{statut.envoye}</dd></div>
          <div><dt className="text-texte-3">Refusées</dt><dd className="text-xl font-bold text-texte">{statut.refuse}</dd></div>
          <div><dt className="text-texte-3">À arbitrer</dt><dd className="text-xl font-bold text-texte">{statut.aArbitrer}</dd></div>
          <div><dt className="text-texte-3">Abandonnées</dt><dd className="text-xl font-bold text-texte">{statut.abandonnees}</dd></div>
          <div><dt className="text-texte-3">Corrigées</dt><dd className="text-xl font-bold text-texte">{statut.remplacees}</dd></div>
        </dl>
        <p className="mt-3 text-xs text-texte-3">
          Dernière synchronisation de ce compte sur ce poste : {diag.derniereSynchro ? formaterDateCopie(diag.derniereSynchro) : 'aucune'}.
          {statut.confirmeesSession > 0 && ` ${statut.confirmeesSession} saisie(s) acceptée(s) par le serveur depuis l'ouverture de la page.`}
        </p>
      </Panneau>

      <Panneau titre={`${lignes.length} saisie${lignes.length > 1 ? 's' : ''}`} action={(
        <select aria-label="Filtrer par état" value={filtre} onChange={(e) => setFiltre(e.target.value as typeof filtre)}
          className="rounded-lg border border-bordure-forte px-3 py-2 text-sm">
          {FILTRES.map((f) => <option key={f.id} value={f.id}>{f.libelle}</option>)}
        </select>
      )}>
        {lignes.length === 0 ? (
          <SansDonnees message={journal.length === 0 ? 'Aucune saisie hors connexion sur ce poste' : 'Aucune saisie dans cet état'}
            detail={journal.length === 0 ? 'Les saisies faites sans réseau par votre compte apparaissent ici jusqu\'à l\'accusé du serveur.' : undefined} />
        ) : (
          <ul className="divide-y divide-bordure" aria-label="Saisies en file">
            {lignes.map((t) => {
              const etat = etatAffiche(t.status, statut.isSyncing);
              return (
                <li key={t.id} className="flex flex-col gap-2 py-3 sm:flex-row sm:items-start sm:justify-between" data-testid="saisie-hors-ligne">
                  <div className="min-w-0 space-y-1">
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="font-semibold text-texte">{t.fonction.replace(/_/g, ' ')}</span>
                      <Badge teinte={TEINTES[etat]}>{LIBELLES_ETAT[etat]}</Badge>
                    </div>
                    <p className="text-xs text-texte-3">
                      Saisie le {formaterDateCopie(t.timestamp)}
                      {t.retryCount > 0 && ` · ${t.retryCount} essai(s)`}
                      {t.abandonneLe && ` · abandonnée le ${formaterDateCopie(t.abandonneLe)}`}
                    </p>
                    <p className="break-all text-xs text-texte-3">Identifiant client {t.clientId}</p>
                    {t.corrigeDe && <p className="break-all text-xs text-texte-3">Corrige la saisie {t.corrigeDe}</p>}
                    {t.remplaceePar && (
                      <p className="break-all text-xs text-texte-3">
                        Corrigée le {t.remplaceeLe ? formaterDateCopie(t.remplaceeLe) : 'date inconnue'} par la saisie {t.remplaceePar}
                      </p>
                    )}
                    {t.error && <p className="text-sm text-danger-texte">Motif du serveur : {t.error}</p>}
                  </div>
                  <div className="flex shrink-0 flex-wrap gap-2">
                    {CORRECTION_PERMISE.includes(t.status) && (
                      <a href={routeDetail('saisies-hors-ligne', t.id)} className={BOUTON} aria-label={`Corriger la saisie ${t.clientId}`}>
                        Corriger
                      </a>
                    )}
                    {ABANDON_PERMIS.includes(t.status) && (
                      <button type="button" onClick={() => { void abandonner(t); }} className={BOUTON}
                        aria-label={`Abandonner la saisie ${t.clientId}`}>
                        Abandonner
                      </button>
                    )}
                  </div>
                </li>
              );
            })}
          </ul>
        )}
      </Panneau>
      <p className="text-xs text-texte-3">
        Seules les saisies de votre compte sont affichées et exportées. Une saisie envoyée sans accusé ne peut pas être abandonnée : le serveur a pu l'enregistrer.
        Une saisie refusée se corrige par une nouvelle saisie liée à l'originale ; l'originale reste ici, à l'état « corrigée ».
      </p>
    </div>
  );
};
