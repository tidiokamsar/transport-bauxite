import { useEffect, useMemo, useState } from 'react';
import { CheckCircle2 } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { saisirHorsLigne } from '../../lib/offline';
import { useAuth } from '../../contexts/AuthContext';
import { jourLocal, maintenantLocal } from '../../lib/contexteSaisie';
import { messageLisible } from '../../lib/erreurs';
import { ListePieces } from '../ui/PiecesJointes';
import { MessageErreur } from '../ui/Etats';
import { naviguer, routeDetail, useRoute } from '../ui/routeur';
import { ETATS, type Etat } from '../Trips/cycle';
import { MOMENTS_KM, lireCompteur, momentProbable, reculCompteur, routeOperation, type MomentKm } from './operationsRapides';
import { Bloc, CadreRapide, ChoixCamion, type CamionPropose } from './CadreRapide';
import { BOUTON_RAPIDE, BOUTON_RAPIDE_SECONDAIRE, CHAMP_RAPIDE } from './styles';

// Releve kilometrique en un ecran (lot S3, D-262 proposee) : camion, voyage
// du jour et moment deduits (premier releve manquant que l'etat du voyage
// permet), compteur au clavier numerique, heure presente modifiable, photo
// du compteur jointe au releve une fois recu. Ecriture par
// saisir_releve_compteur (file hors ligne, liste blanche) : le serveur
// controle droit, site, coherence du compteur et unicite du moment.

interface Voyage { id: string; reference: string; planned_date: string; vehicle_id: string | null; etat: string | null }

const hier = () => { const d = new Date(); d.setDate(d.getDate() - 1); return jourLocal(d); };
const TERMINES = ['CANCELLED', 'REJECTED', 'CLOSED'];

export const ReleveKmRapide = () => {
  const route = useRoute();
  const ficheVersionnee = route.requete.fiche === 'FKM-VOYAGE';
  const { hasPermission } = useAuth();
  const peutEcrire = hasPermission('trips', 'create') || hasPermission('trips', 'edit');
  const [camion, setCamion] = useState(route.requete.camion ?? '');
  const [engins, setEngins] = useState<{ id: string; registration: string }[] | null>(null);
  const [voyages, setVoyages] = useState<Voyage[]>([]);
  const [erreurLecture, setErreurLecture] = useState('');
  const [dejaSaisis, setDejaSaisis] = useState<string[]>([]);
  const [precedent, setPrecedent] = useState<number | null>(null);
  const [moment, setMoment] = useState<MomentKm | ''>((route.requete.moment as MomentKm) ?? '');
  const [valeur, setValeur] = useState('');
  const [quand, setQuand] = useState(() => maintenantLocal());
  const [enCours, setEnCours] = useState(false);
  const [erreur, setErreur] = useState('');
  const [recu, setRecu] = useState<{ id: string | null; message: string } | null>(null);
  const [tente, setTente] = useState(false);
  const [envoi, setEnvoi] = useState<{ id: string; contenu: string } | null>(null);
  const [versionFkm, setVersionFkm] = useState<number | null>(null);

  useEffect(() => {
    if (!ficheVersionnee) return;
    let actif = true;
    void supabase.rpc('versions_fkm_compatibles').then(({ data, error }) => {
      if (actif && !error) setVersionFkm((data as number[] | null)?.[0] ?? null);
    });
    return () => { actif = false; };
  }, [ficheVersionnee]);

  useEffect(() => {
    let actif = true;
    Promise.all([
      supabase.from('vehicles').select('id, registration').order('registration').limit(500),
      supabase.from('trips').select('id, reference, planned_date, vehicle_id, etat').gte('planned_date', hier()).lte('planned_date', jourLocal())
        .not('vehicle_id', 'is', null).order('planned_date', { ascending: false }).order('reference', { ascending: false }).limit(500),
    ]).then(([v, t]) => {
      if (!actif) return;
      setErreurLecture(v.error ? `Camions illisibles : ${messageLisible(v.error)}` : t.error ? `Voyages illisibles : ${messageLisible(t.error)}` : '');
      setEngins((v.data ?? []) as { id: string; registration: string }[]);
      setVoyages((t.data ?? []) as Voyage[]);
    });
    return () => { actif = false; };
  }, []);

  // Voyage du jour : celui de l'adresse, sinon le plus recent du camion qui n'est ni annule ni clos.
  const voyage = useMemo(() => {
    const duCamion = voyages.filter((v) => v.vehicle_id === camion);
    return duCamion.find((v) => v.id === route.requete.voyage) ?? duCamion.find((v) => !TERMINES.includes(v.etat ?? '')) ?? null;
  }, [voyages, camion, route.requete.voyage]);

  useEffect(() => {
    setPrecedent(null); setDejaSaisis([]); setRecu(null); setErreur(''); setTente(false);
    if (!camion) return undefined;
    let actif = true;
    supabase.rpc('dernier_compteur_engin', { p_vehicle_id: camion }).then(({ data, error }) => {
      const d = data as { valeur: number | null } | null;
      if (actif && !error && d && typeof d.valeur === 'number') setPrecedent(d.valeur);
    });
    if (voyage) {
      supabase.from('v_releves_compteur').select('moment').eq('trip_id', voyage.id).then(({ data, error }) => {
        if (!actif) return;
        const saisis = error ? [] : ((data ?? []) as { moment: string }[]).map((r) => r.moment);
        setDejaSaisis(saisis);
        // Moment de l'adresse (lien du chargement, du dechargement) s'il reste libre, sinon le premier manquant.
        const demande = route.requete.moment as MomentKm | undefined;
        setMoment(demande && MOMENTS_KM.some((x) => x.id === demande) && (demande === 'autre' || !saisis.includes(demande)) ? demande : momentProbable(voyage.etat, saisis));
      });
    } else setMoment('autre');
    return () => { actif = false; };
  }, [camion, voyage, route.requete.moment]);

  // Camions ayant un voyage du jour d'abord, puis les autres (releve hors rotation).
  const camions = useMemo<CamionPropose[] | null>(() => engins && engins.map((e) => {
    const v = voyages.find((x) => x.vehicle_id === e.id && !TERMINES.includes(x.etat ?? ''));
    return { id: e.id, registration: e.registration, avecVoyage: !!v, detail: v ? `${v.reference} · ${ETATS[v.etat as Etat]?.libelle ?? v.etat}` : 'Pas de voyage aujourd\'hui : relevé hors rotation' };
  }).sort((a, b) => Number(b.avecVoyage) - Number(a.avecVoyage) || a.registration.localeCompare(b.registration)), [engins, voyages]);

  const n = lireCompteur(valeur);
  const t = Date.parse(quand);
  const erreurs = [
    ...(!peutEcrire ? ['Droit d\'écriture sur les voyages requis.'] : []),
    ...(!moment ? ['Choisir le moment du relevé.'] : []),
    ...(ficheVersionnee && moment === 'autre' ? ['Un moment du voyage est requis pour cette fiche.'] : []),
    ...(ficheVersionnee && versionFkm === null ? ['Une version compatible doit être chargée en ligne avant la saisie.'] : []),
    ...(moment && moment !== 'autre' && !voyage ? ['Pas de voyage aujourd\'hui pour ce camion : choisissez « Hors rotation ».'] : []),
    ...(moment && moment !== 'autre' && dejaSaisis.includes(moment) ? ['Relevé déjà saisi pour ce moment du voyage : corrigez-le dans Kilométrage.'] : []),
    ...(n === null ? ['Indiquer le compteur (km), en chiffres.'] : []),
    ...(!quand || Number.isNaN(t) ? ['Indiquer l\'heure du relevé.'] : t > Date.now() + 5 * 60_000 ? ['L\'heure du relevé ne peut pas être dans le futur.'] : []),
  ];

  const soumettre = async () => {
    setTente(true);
    if (erreurs.length > 0 || enCours || !camion) return;
    setEnCours(true); setErreur('');
    const donnees = {
      p_vehicle_id: camion, p_trip_id: moment === 'autre' ? null : voyage?.id ?? null, p_moment: moment, p_valeur: n,
      p_quand: new Date(quand).toISOString(),
    };
    const contenu = JSON.stringify([versionFkm, donnees]);
    const id = !ficheVersionnee ? '' : envoi?.contenu === contenu ? envoi.id : crypto.randomUUID();
    if (ficheVersionnee) setEnvoi({ id, contenu });
    const r = ficheVersionnee
      ? await saisirHorsLigne('soumettre_fiche_fkm_voyage', { ...donnees, p_version: versionFkm, p_client_id: id })
      : await saisirHorsLigne('saisir_releve_compteur', { ...donnees, p_source: 'saisie', p_reference: null });
    setEnCours(false);
    if (r.file) { setRecu({ id: null, message: `Relevé gardé sur ce poste, en attente d'envoi : NON REÇU par le système (identifiant ${r.clientId ?? 'inconnu'}). La photo se joint une fois le relevé reçu.` }); return; }
    if (r.error) { setErreur(messageLisible(r.error)); return; }
    setEnvoi(null);
    setRecu({ id: typeof r.data === 'string' ? r.data : null, message: 'Relevé enregistré.' });
    setValeur('');
  };

  const action = !recu ? (
    <button type="button" onClick={soumettre} disabled={enCours || !peutEcrire || !camion} className={BOUTON_RAPIDE}>
      {enCours ? 'Enregistrement…' : 'Enregistrer le relevé'}
    </button>
  ) : undefined;

  return (
    <CadreRapide titre="Relevé kilométrique" action={action}
      sousTitre="Choisissez le camion : son voyage du jour et le moment du relevé sont repris. Tapez le compteur, puis photographiez-le.">
      {!peutEcrire && <MessageErreur>Droit d'écriture sur les voyages requis : cette saisie vous est fermée.</MessageErreur>}
      <Bloc titre="1. Camion">
        <ChoixCamion camions={camions} erreur={erreurLecture} choisi={camion} vide="Aucun camion visible dans vos sites autorisés"
          onChoisir={(id) => { setCamion(id); setMoment(''); }} />
      </Bloc>

      {camion && !recu && (
        <Bloc titre="2. Compteur">
          <fieldset>
            <legend className="mb-1 text-sm font-medium text-texte-2">Moment du relevé</legend>
            <div className="grid grid-cols-2 gap-2">
              {MOMENTS_KM.map((m) => {
                const pris = m.id !== 'autre' && dejaSaisis.includes(m.id);
                return (
                  <button key={m.id} type="button" aria-pressed={moment === m.id} disabled={pris || (m.id !== 'autre' && !voyage)} onClick={() => setMoment(m.id)}
                    className={`min-h-[48px] rounded-xl border px-3 text-sm font-semibold disabled:opacity-50 ${moment === m.id ? 'border-action bg-action text-action-texte' : 'border-bordure bg-surface text-texte-2'}`}>
                    {m.libelle}{pris ? ' (saisi)' : ''}
                  </button>
                );
              })}
            </div>
          </fieldset>
          {voyage && moment !== 'autre' && <p className="text-sm text-texte-3">Voyage <a className="text-lien underline" href={routeDetail('trips', voyage.id)}>{voyage.reference}</a> · {ETATS[voyage.etat as Etat]?.libelle ?? voyage.etat}</p>}
          <label className="block text-sm">
            <span className="mb-1 block font-medium text-texte-2">Compteur (km) *</span>
            <input inputMode="numeric" pattern="[0-9]*" value={valeur} onChange={(e) => setValeur(e.target.value)} className={`${CHAMP_RAPIDE} text-2xl font-bold tabular-nums`} />
          </label>
          <p className="text-xs text-texte-3">{precedent !== null ? `Dernier relevé connu : ${precedent.toLocaleString('fr-FR')} km.` : 'Aucun relevé antérieur connu pour ce camion.'}</p>
          {reculCompteur(n, precedent) && <p role="status" className="rounded-lg bg-attention-doux p-2 text-sm text-attention-texte">{reculCompteur(n, precedent)}</p>}
          <label className="block text-sm">
            <span className="mb-1 block font-medium text-texte-2">Heure du relevé</span>
            <input type="datetime-local" value={quand} onChange={(e) => setQuand(e.target.value)} className={CHAMP_RAPIDE} />
          </label>
          {erreur && <MessageErreur>Relevé refusé : {erreur}</MessageErreur>}
          {tente && erreurs.length > 0 && <ul role="alert" className="list-disc rounded-lg bg-attention-doux p-3 pl-8 text-sm text-attention-texte">{erreurs.map((m) => <li key={m}>{m}</li>)}</ul>}
        </Bloc>
      )}

      {recu && (
        <Bloc titre="3. Photo du compteur">
          <p role="status" className={`flex items-start gap-2 text-sm font-semibold ${recu.id ? 'text-succes-texte' : 'text-attention-texte'}`}>
            <CheckCircle2 className="mt-0.5 h-5 w-5 shrink-0" aria-hidden="true" />{recu.message}
          </p>
          {recu.id && <ListePieces objetType="releve_compteur" objetId={recu.id} peutDeposer={peutEcrire} />}
          <button type="button" onClick={() => { setCamion(''); setRecu(null); setQuand(maintenantLocal()); naviguer(routeOperation('releve-km', { fiche: ficheVersionnee ? 'FKM-VOYAGE' : undefined }), { remplacer: true }); }} className={BOUTON_RAPIDE_SECONDAIRE}>Autre relevé</button>
        </Bloc>
      )}
    </CadreRapide>
  );
};
