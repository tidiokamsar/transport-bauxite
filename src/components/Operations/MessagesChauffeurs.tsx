import { useCallback, useEffect, useMemo, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { PageListe } from '../ui/PageListe';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { lire } from '../ui/lecture';
import { naviguer, routeDetail } from '../ui/routeur';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';
import {
  COLONNES_MESSAGES, TYPE_MESSAGE, libelleMessage, messageCodeValide, type MessageChauffeur, type MessageCourt,
} from '../Trips/messagesChauffeur';

// Page « Messages des chauffeurs » (D-234) : messages courts predefinis envoyes
// par la tablette du camion (information, sans suite a donner), par jour ; et,
// pour l'administrateur, le catalogue des messages (referentiel de travail).

const CHAMP = 'rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm';
const aujourdhui = () => new Date().toISOString().slice(0, 10);
const dt = (v: string | null) => (v ? new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }) : 'Non renseignée');

const CatalogueMessages = () => {
  const [lignes, setLignes] = useState<MessageCourt[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState<{ texte: string; ok: boolean } | null>(null);
  const [saisie, setSaisie] = useState({ code: '', libelle: '', ordre: '100', actif: true, motif: '' });
  const [enCours, setEnCours] = useState(false);

  const charger = useCallback(async () => {
    const r = await supabase.from('messages_courts_chauffeur').select('code, libelle, ordre, actif, modifie_le').order('ordre').order('code');
    setErreur(r.error ? `Catalogue indisponible : ${r.error.message}` : '');
    setLignes(r.error ? [] : ((r.data ?? []) as MessageCourt[]));
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const modifier = (m: MessageCourt) => setSaisie({ code: m.code, libelle: m.libelle, ordre: String(m.ordre), actif: m.actif, motif: '' });
  const ordre = Number(saisie.ordre);
  const valide = messageCodeValide(saisie.code) && saisie.libelle.trim().length >= 2 && saisie.libelle.trim().length <= 60
    && Number.isInteger(ordre) && ordre >= 0 && ordre <= 9999 && saisie.motif.trim().length >= 5;

  const enregistrer = async () => {
    setEnCours(true);
    const { error } = await supabase.rpc('definir_message_court', {
      p_code: saisie.code.trim(), p_libelle: saisie.libelle.trim(), p_ordre: ordre, p_actif: saisie.actif, p_motif: saisie.motif.trim(),
    });
    setEnCours(false);
    setMessage(error ? { texte: `Enregistrement refusé : ${error.message}`, ok: false }
      : { texte: 'Message enregistré et journalisé. La tablette le voit à sa prochaine lecture des listes.', ok: true });
    if (!error) { setSaisie({ code: '', libelle: '', ordre: '100', actif: true, motif: '' }); await charger(); }
  };

  return (
    <Panneau titre="Catalogue des messages courts (administrateur)">
      <p className="mb-3 text-sm text-texte-2">Référentiel de travail : libellés proposés à confirmer ou modifier. Un message ne se supprime pas ; il se désactive. Toute modification est journalisée avec son motif.</p>
      {erreur && <p role="alert" className="mb-2 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {lignes && lignes.length > 0 ? (
        <table className={TABLEAU}>
          <thead><tr><th className={ENTETE_COLONNE}>Code</th><th className={ENTETE_COLONNE}>Libellé</th><th className={ENTETE_COLONNE}>Ordre</th><th className={ENTETE_COLONNE}>État</th><th className={ENTETE_COLONNE}><span className="sr-only">Action</span></th></tr></thead>
          <tbody>
            {lignes.map((m) => (
              <tr key={m.code} className={LIGNE_TABLEAU}>
                <td className={CELLULE}>{m.code}</td><td className={CELLULE}>{m.libelle}</td><td className={CELLULE}>{m.ordre}</td>
                <td className={CELLULE}><Puce teinte={m.actif ? 'vert' : 'gris'}>{m.actif ? 'Actif' : 'Désactivé'}</Puce></td>
                <td className={CELLULE}><button type="button" onClick={() => modifier(m)} className="text-sm font-semibold text-lien underline">Modifier</button></td>
              </tr>
            ))}
          </tbody>
        </table>
      ) : lignes && <SansDonnees message="Catalogue vide" />}
      <fieldset className="mt-4 grid grid-cols-1 gap-2 sm:grid-cols-2">
        <legend className="mb-1 text-sm font-semibold text-texte-2">Créer ou modifier un message</legend>
        <label className="text-sm">Code<input value={saisie.code} onChange={(e) => setSaisie({ ...saisie, code: e.target.value })} className={`${CHAMP} mt-1 w-full`} placeholder="ex. ATTENTE-CARBURANT" /></label>
        <label className="text-sm">Libellé (60 caractères au plus)<input value={saisie.libelle} maxLength={60} onChange={(e) => setSaisie({ ...saisie, libelle: e.target.value })} className={`${CHAMP} mt-1 w-full`} /></label>
        <label className="text-sm">Ordre d'affichage<input type="number" min={0} max={9999} value={saisie.ordre} onChange={(e) => setSaisie({ ...saisie, ordre: e.target.value })} className={`${CHAMP} mt-1 w-full`} /></label>
        <label className="flex items-center gap-2 text-sm"><input type="checkbox" checked={saisie.actif} onChange={(e) => setSaisie({ ...saisie, actif: e.target.checked })} /> Actif sur la tablette</label>
        <label className="text-sm sm:col-span-2">Motif (obligatoire)<input value={saisie.motif} onChange={(e) => setSaisie({ ...saisie, motif: e.target.value })} className={`${CHAMP} mt-1 w-full`} /></label>
      </fieldset>
      <div className="mt-2 flex flex-wrap items-center gap-3">
        <button type="button" disabled={!valide || enCours} onClick={enregistrer} className="rounded-lg bg-action px-3 py-2 text-sm font-semibold text-action-texte disabled:opacity-50">Enregistrer</button>
        {!valide && <span className="text-xs text-texte-3">Code en minuscules (lettres, chiffres, _), libellé de 2 à 60 caractères, ordre de 0 à 9999, motif de 5 caractères au moins.</span>}
      </div>
      {message && <p role="status" className={`mt-2 text-sm ${message.ok ? 'text-succes-texte' : 'text-danger-texte'}`}>{message.texte}</p>}
      <Provenance source="messages_courts_chauffeur (definir_message_court, journal messages_courts_journal)" />
    </Panneau>
  );
};

export const MessagesChauffeurs = () => {
  const { profile } = useAuth();
  const [date, setDate] = useState(aujourdhui);
  const [lignes, setLignes] = useState<MessageChauffeur[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(() => {
    setLignes(null);
    const debut = new Date(`${date}T00:00:00`); const fin = new Date(debut.getTime() + 86400000);
    lire<MessageChauffeur>(supabase.from('v_evenements_operationnels').select(COLONNES_MESSAGES).eq('type', TYPE_MESSAGE)
      .gte('capture_le', debut.toISOString()).lt('capture_le', fin.toISOString()).order('capture_le', { ascending: false }).limit(2000), 'messages des chauffeurs')
      .then((r) => { setLignes(r.lignes); setErreur(r.erreur); setHeure(new Date()); });
  }, [date]);
  useEffect(() => { charger(); }, [charger]);

  const options = useMemo(() => ({
    message: [...new Set((lignes ?? []).map((l) => libelleMessage(l.donnees)))].sort().map((v) => ({ valeur: v, libelle: v })),
    engin: [...new Set((lignes ?? []).map((l) => l.immatriculation).filter((x): x is string => !!x))].sort().map((v) => ({ valeur: v, libelle: v })),
  }), [lignes]);

  return (
    <div className="space-y-5">
      <PageListe<MessageChauffeur>
        vue="operations-messages" titre="Messages des chauffeurs"
        sousTitre={<span className="flex items-center gap-2">Envoyés le <input type="date" value={date} onChange={(e) => setDate(e.target.value)} className={CHAMP} aria-label="Date des messages" /></span>}
        lignes={lignes} erreur={erreur} cle={(l) => l.id} libelleOuverture={(l) => (l.trip_reference ? `Voyage ${l.trip_reference}` : `Événement ${l.id}`)}
        ouvrir={(l) => naviguer(l.trip_id ? routeDetail('trips', l.trip_id) : routeDetail('evenements-terrain', l.id))}
        colonnes={[
          { id: 'heure', libelle: 'Heure (tablette)', valeur: (l) => l.capture_le, rendu: (l) => dt(l.capture_le) },
          { id: 'message', libelle: 'Message', valeur: (l) => libelleMessage(l.donnees) },
          { id: 'engin', libelle: 'Camion', valeur: (l) => l.immatriculation },
          { id: 'chauffeur', libelle: 'Chauffeur', valeur: (l) => l.chauffeur_nom ?? 'Non identifié' },
          { id: 'voyage', libelle: 'Voyage', valeur: (l) => l.trip_reference ?? 'Aucun voyage engagé' },
          { id: 'site', libelle: 'Site', valeur: (l) => l.site_nom, masquee: true },
          { id: 'recu', libelle: 'Reçu le', valeur: (l) => l.recu_le, rendu: (l) => dt(l.recu_le), masquee: true },
        ]}
        filtres={[
          { id: 'message', libelle: 'Message', options: options.message, correspond: (l, v) => libelleMessage(l.donnees) === v },
          { id: 'engin', libelle: 'Camion', options: options.engin, correspond: (l, v) => l.immatriculation === v },
        ]}
        nomExport={`messages-chauffeurs-${date}`}
        vide={{ message: 'Aucun message ce jour', detail: 'Les messages courts sont envoyés par la tablette du camion ; visibles selon vos droits et votre périmètre.' }}
        provenance={<Provenance source="v_evenements_operationnels (type message_chauffeur), heure de la tablette ; 2000 lignes au plus" heure={heure} />}
        onActualiser={charger}
      />
      {profile?.role === 'admin' && <CatalogueMessages />}
    </div>
  );
};
