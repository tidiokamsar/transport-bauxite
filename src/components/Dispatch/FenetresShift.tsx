import { useEffect, useState } from 'react';
import { CHAMP_FENETRE, BOUTON_PRINCIPAL, BOUTON_SECONDAIRE } from '../ui/Fenetre';
import { PageAction } from '../ui/PageAction';
import { MessageErreur } from '../ui/Etats';
import { supabase } from '../../lib/supabase';
import { formatNombre } from '../Dashboard/indicateurs';
import { calculerBesoin, messageErreur, motifRequis } from './controle';

// Actions de l'instance de shift (D-087) : planifier, ouvrir, demarrer,
// annuler, cloturer, preparer. Chacune appelle une fonction serveur ; le
// serveur controle droits, perimetre, etat et version, et journalise.
// Pages d'action communes (PageAction, D-090 ; lot T4, D-211 proposee) :
// motif quand le serveur l'exige, etats chargement et erreur, refus du
// serveur affiche tel quel. Nom de fichier conserve (references documentaires).

export interface InstanceShift {
  id: string;
  statut: string;
  version: number;
  date_poste: string;
  shift_id: string;
  site_id: string;
}

type ModeEtat = 'planifier' | 'ouvrir' | 'demarrer' | 'annuler';

const TITRES: Record<ModeEtat, string> = {
  planifier: 'Planifier le shift',
  ouvrir: 'Ouvrir le shift',
  demarrer: 'Démarrer le shift',
  annuler: 'Annuler le shift',
};

const DESCRIPTIONS: Record<ModeEtat, string> = {
  planifier: 'Crée l\'instance du shift pour cette date et ce site, à l\'état planifié. Les voyages se préparent ensuite.',
  ouvrir: 'Ouvre le shift : les consignes du dernier shift clôturé du site sont reprises (passation).',
  demarrer: 'Passe le shift à l\'état « en cours ». La transition est journalisée.',
  annuler: 'L\'annulation est refusée si un voyage est engagé ou livré. Les voyages préparés ne sont pas annulés automatiquement.',
};

/** Proprietes communes des pages d'action du shift. */
interface ProprietesAction {
  /** Libelle date, site, shift (reference du fil d'Ariane). */
  libelle: string;
  /** Cle de l'action (identifiant de la page). */
  cle: string;
  /** Sous-page Shift du Dispatch (retour et apres succes). */
  versRetour: string;
  chargement?: boolean;
  interdit?: string | null;
  /** Relecture des donnees du Dispatch apres succes. */
  onFait: () => void;
}

const LIBELLE_SUCCES: Record<ModeEtat, string> = {
  planifier: 'Shift planifié.',
  ouvrir: 'Shift ouvert.',
  demarrer: 'Shift démarré.',
  annuler: 'Shift annulé.',
};

export const FenetreEtatShift = ({
  mode, date, site, shift, instance, libelle, cle, versRetour, chargement, interdit, onFait,
}: ProprietesAction & {
  mode: ModeEtat;
  date: string;
  site: string;
  shift: string;
  instance: InstanceShift | null;
}) => {
  const annulation = mode === 'annuler';
  return (
    <PageAction
      vue="dispatch"
      module="Dispatch"
      reference={libelle}
      id={cle}
      titre={TITRES[mode]}
      description={DESCRIPTIONS[mode]}
      motif={annulation ? 'obligatoire' : mode === 'demarrer' ? 'aucun' : 'facultatif'}
      libelleMotif={annulation ? 'Motif' : 'Consignes'}
      libelleConfirmer={TITRES[mode]}
      danger={annulation}
      chargement={chargement}
      interdit={interdit}
      versRetour={versRetour}
      messageSucces={LIBELLE_SUCCES[mode]}
      onExecuter={async (texte) => {
        const consignes = texte || null;
        const r = mode === 'planifier'
          ? await supabase.rpc('planifier_poste', { p_date: date, p_shift_id: shift, p_site_id: site, p_responsable: null, p_consignes: consignes })
          : mode === 'ouvrir'
            ? await supabase.rpc('ouvrir_poste', { p_date: date, p_shift_id: shift, p_site_id: site, p_responsable: null, p_consignes: consignes })
            : await supabase.rpc('changer_etat_poste', {
              p_poste_id: instance?.id, p_etat: annulation ? 'annule' : 'en_cours', p_motif: annulation ? texte : null, p_version: instance?.version ?? null,
            });
        if (r.error) return messageErreur(r.error);
        onFait();
        return null;
      }}
    />
  );
};

export const FenetreClotureShift = ({
  instance, libelle, nonTermines, cle, versRetour, chargement, interdit, onFait,
}: ProprietesAction & {
  /** Absente pendant la lecture ou sans instance (voir `interdit`). */
  instance: InstanceShift | null;
  /** Voyages du shift non termines (lus par l'ecran) ; le serveur recompte. */
  nonTermines: number;
}) => {
  const [consignes, setConsignes] = useState('');
  const [rapport, setRapport] = useState('');

  return (
    <PageAction
      vue="dispatch"
      module="Dispatch"
      reference={libelle}
      id={cle}
      titre="Clôturer le shift"
      description={nonTermines > 0
        ? <p className="rounded-lg bg-attention-doux p-3 font-medium text-attention-texte">{nonTermines} voyage(s) non terminé(s) : la clôture exige un motif. Ils restent à leur état, rien n'est annulé.</p>
        : 'Tous les voyages du shift sont terminés ou annulés.'}
      motif={nonTermines > 0 ? 'obligatoire' : 'aucun'}
      libelleMotif="Motif de clôture avec voyages non terminés"
      libelleConfirmer="Clôturer"
      pret={consignes.trim() !== ''}
      modifie={consignes.trim() !== '' || rapport.trim() !== ''}
      chargement={chargement}
      interdit={interdit}
      versRetour={versRetour}
      messageSucces="Shift clôturé."
      onExecuter={async (motif) => {
        if (!instance) return 'Aucune instance de shift à clôturer.';
        const { error } = await supabase.rpc('cloturer_shift', {
          p_poste_id: instance.id, p_consignes_sortie: consignes.trim(), p_rapport: rapport.trim() || null,
          p_motif: motif || null, p_version: instance.version,
        });
        if (error) return messageErreur(error);
        onFait();
        return null;
      }}
    >
      <label className="block text-sm">
        <span className="mb-1 block font-medium text-texte-2">Consignes de passation (obligatoires)</span>
        <textarea value={consignes} onChange={(e) => setConsignes(e.target.value)} rows={2} className={CHAMP_FENETRE} />
      </label>
      <label className="block text-sm">
        <span className="mb-1 block font-medium text-texte-2">Rapport (facultatif)</span>
        <textarea value={rapport} onChange={(e) => setRapport(e.target.value)} rows={2} className={CHAMP_FENETRE} />
      </label>
    </PageAction>
  );
};

interface LigneBesoin {
  tonnes_cible: number | null;
  voyages_cible: number | null;
  capacite_utile_t: number | null;
  camions_disponibles: number | null;
  hypothese_charge_pct: number | null;
  cycle_observe_min: number | null;
  rotations_mesurees: number | null;
  besoin_voyages: number | null;
  voyages_existants: number;
  proposition: number | null;
  base_calcul: string;
}

const ETAPES = ['Contexte', 'Ressources et besoin', 'Aperçu et correction', 'Confirmation'];

/** Preparation du shift en etapes ; creation par confirmer_plan_shift apres confirmation. */
export const FenetrePreparationShift = ({
  date, site, shift, libelle, destinations, versionPlan, cle, versRetour, chargement, interdit, onFait,
}: ProprietesAction & {
  date: string;
  site: string;
  shift: string;
  destinations: { id: string; name: string }[];
  /** Derniere version connue du plan (0 si aucun) : controle de version. */
  versionPlan: number;
}) => {
  const [etape, setEtape] = useState(0);
  const [hypothese, setHypothese] = useState('');
  const [besoin, setBesoin] = useState<LigneBesoin | null>(null);
  const [erreurBesoin, setErreurBesoin] = useState('');
  const [destination, setDestination] = useState(destinations.length === 1 ? destinations[0].id : '');
  const [nombre, setNombre] = useState('');
  const [motif, setMotif] = useState('');
  const hyp = hypothese.trim() === '' ? null : Number(hypothese.replace(',', '.'));

  useEffect(() => {
    let actif = true;
    supabase.rpc('besoin_shift', { p_date: date, p_site_id: site, p_shift_id: shift, p_hypothese_charge_pct: hyp }).then(({ data, error }) => {
      if (!actif) return;
      if (error) setErreurBesoin(messageErreur(error));
      else {
        setErreurBesoin('');
        setBesoin(Array.isArray(data) && data[0] ? (data[0] as LigneBesoin) : null);
      }
    });
    return () => { actif = false; };
  }, [date, site, shift, hyp]);

  // Miroir local du calcul serveur, pour l'explication.
  const calcul = besoin ? calculerBesoin({ ...besoin, hypothese_charge_pct: hyp }) : null;
  const proposition = besoin?.proposition ?? null;
  useEffect(() => { if (proposition !== null) setNombre(String(proposition)); }, [proposition]);
  const n = /^\d+$/.test(nombre.trim()) ? Number(nombre) : NaN;
  const exigeMotif = Number.isInteger(n) && motifRequis(proposition, n);
  const pretConfirmer = Number.isInteger(n) && n >= 0 && n <= 300 && (n === 0 || destination !== '') && (!exigeMotif || motif.trim() !== '');

  const valeur = (v: number | null | undefined, unite: string) => (v === null || v === undefined ? 'sans données' : `${formatNombre(Number(v))} ${unite}`);

  return (
    <PageAction
      vue="dispatch"
      module="Dispatch"
      reference={libelle}
      id={cle}
      titre="Préparer le shift"
      description={`Étape ${etape + 1} sur ${ETAPES.length} : ${ETAPES[etape]}`}
      // Le motif de correction est un champ de l'etape 3 (exige seulement si
      // le nombre differe de la proposition) : pas de motif commun ici.
      motif="aucun"
      libelleConfirmer={etape < 3 ? 'Confirmer (dernière étape)' : `Confirmer et créer ${Number.isInteger(n) ? n : ''} voyage(s)`}
      pret={etape === 3 && pretConfirmer}
      modifie={hypothese.trim() !== '' || motif.trim() !== '' || etape > 0}
      chargement={chargement}
      interdit={interdit}
      versRetour={versRetour}
      messageSucces="Plan du shift confirmé : voyages créés."
      onExecuter={async () => {
        const { error } = await supabase.rpc('confirmer_plan_shift', {
          p_date: date, p_site_id: site, p_shift_id: shift, p_destination_id: destination || null,
          p_hypothese_charge_pct: hyp, p_nombre: n, p_motif: motif.trim() || null, p_version_attendue: versionPlan,
        });
        if (error) return messageErreur(error);
        onFait();
        return null;
      }}
    >
      <div className="space-y-3 text-sm">
        {erreurBesoin && <MessageErreur>Besoin non lu : {erreurBesoin}</MessageErreur>}
        <ol className="flex flex-wrap gap-2 text-xs" aria-label="Étapes">
          {ETAPES.map((e, i) => (
            <li key={e} aria-current={i === etape ? 'step' : undefined} className={`rounded-full px-2.5 py-1 ${i === etape ? 'bg-action-doux font-bold text-action-doux-texte' : 'bg-surface-2 text-texte-3'}`}>{i + 1}. {e}</li>
          ))}
        </ol>
        {!besoin && !erreurBesoin && <p role="status" className="text-texte-3">Lecture de l'objectif et des ressources…</p>}
        {besoin && etape === 0 && (
          <dl className="grid grid-cols-2 gap-2">
            <dt className="text-texte-3">Date, site, shift</dt><dd className="font-medium">{libelle}</dd>
            <dt className="text-texte-3">Objectif (Planification)</dt>
            <dd className="font-medium">{besoin.tonnes_cible === null ? 'Aucun objectif' : `${formatNombre(Number(besoin.tonnes_cible))} t${besoin.voyages_cible ? `, ${besoin.voyages_cible} voyages visés` : ''}`}</dd>
            <dt className="text-texte-3">Voyages déjà créés</dt><dd className="font-medium">{besoin.voyages_existants}</dd>
          </dl>
        )}
        {besoin && etape === 1 && (
          <div className="space-y-3">
            <dl className="grid grid-cols-2 gap-2">
              <dt className="text-texte-3">Camions disponibles</dt><dd className="font-medium">{besoin.camions_disponibles === null ? 'sans données' : besoin.camions_disponibles}</dd>
              <dt className="text-texte-3">Capacité utile moyenne</dt><dd className="font-medium">{valeur(besoin.capacite_utile_t, 't')}</dd>
              <dt className="text-texte-3">Temps de cycle observé (14 jours)</dt>
              <dd className="font-medium">{besoin.cycle_observe_min === null ? 'non mesuré' : `${besoin.cycle_observe_min} min sur ${besoin.rotations_mesurees} rotation(s)`}</dd>
            </dl>
            <label className="block">
              <span className="mb-1 block font-medium text-texte-2">Hypothèse de charge (% de la capacité utile, saisie)</span>
              <input inputMode="decimal" value={hypothese} onChange={(e) => setHypothese(e.target.value)} className={`${CHAMP_FENETRE} !w-32`} aria-label="Hypothèse de charge" />
            </label>
            <p className="rounded-lg bg-surface-2 p-3 text-texte-2"><b>Besoin :</b> {besoin.besoin_voyages ?? 'non calculé'} voyage(s). {calcul?.base ?? besoin.base_calcul}</p>
          </div>
        )}
        {besoin && etape === 2 && (
          <div className="space-y-3">
            <p className="text-texte-2">
              {proposition === null ? 'Aucune proposition calculable : saisissez le nombre et un motif.' : <>Proposition : <b>{proposition} voyage(s)</b> (besoin {besoin.besoin_voyages} moins {besoin.voyages_existants} existant(s)).</>}
            </p>
            <div className="flex flex-wrap gap-3">
              <label className="text-sm">
                <span className="mb-1 block font-medium text-texte-2">Destination</span>
                <select value={destination} onChange={(e) => setDestination(e.target.value)} className={`${CHAMP_FENETRE} !w-auto`}>
                  <option value="">Choisir</option>
                  {destinations.map((d) => <option key={d.id} value={d.id}>{d.name}</option>)}
                </select>
              </label>
              <label className="text-sm">
                <span className="mb-1 block font-medium text-texte-2">Nombre de voyages</span>
                <input inputMode="numeric" value={nombre} onChange={(e) => setNombre(e.target.value)} className={`${CHAMP_FENETRE} !w-28`} />
              </label>
            </div>
            {exigeMotif && (
              <label className="block">
                <span className="mb-1 block font-medium text-texte-2">Motif de la correction (obligatoire)</span>
                <input value={motif} onChange={(e) => setMotif(e.target.value)} className={CHAMP_FENETRE} />
              </label>
            )}
          </div>
        )}
        {besoin && etape === 3 && (
          <div className="space-y-2 rounded-lg bg-surface-2 p-3 text-texte-2">
            <p><b>{Number.isInteger(n) ? n : '?'} voyage(s)</b> vers {destinations.find((d) => d.id === destination)?.name ?? '—'}, sans camion (à affecter ensuite).</p>
            <p>Base : {calcul?.base ?? besoin.base_calcul}{hyp !== null ? ` ; hypothèse de charge ${hyp} %` : ''}.</p>
            {motif.trim() && <p>Motif : « {motif.trim()} »</p>}
            <p className="text-xs text-texte-3">Le plan est enregistré en version {versionPlan + 1} ; une version plus récente enregistrée entre-temps fait refuser la confirmation.</p>
          </div>
        )}
        <div className="flex flex-wrap gap-2">
          {etape > 0 && <button type="button" onClick={() => setEtape(etape - 1)} className={BOUTON_SECONDAIRE}>Précédent</button>}
          {etape < 3 && (
            <button type="button" onClick={() => setEtape(etape + 1)} disabled={!besoin || (etape === 2 && !pretConfirmer)} className={BOUTON_PRINCIPAL}>Suivant</button>
          )}
        </div>
      </div>
    </PageAction>
  );
};
