import { useCallback, useEffect, useState } from 'react';
import { Printer } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { routeDetail } from '../ui/routeur';
import { ApercuFeuilles } from '../Fiches/socle/ApercuFeuilles';
import { LienFiche } from '../Fiches/socle/LienFiche';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';
import { TitreModule } from '../ui/TitreModule';

// Fiche FER, ecart de rotation (D-179, catalogue D-144, socle D-138) :
// impression preremplie depuis un voyage, ecarts traces apres validation de
// la fiche, traitement par une decision motivee. Le serveur est seul juge
// (imprimer_fiche_ecart_rotation, traiter_ecart_rotation) ; aucun voyage
// n'est corrige ici : la suite passe par le cycle du voyage ou le module
// concerne.

const TYPES_ECART: Record<string, string> = {
  rotation_non_effectuee: 'Rotation non effectuée', camion_different: 'Camion différent', chauffeur_different: 'Chauffeur différent',
  destination_differente: 'Destination différente', ticket_manquant: 'Ticket CBG manquant', ticket_double: 'Ticket CBG en double',
  kilometrage_incoherent: 'Kilométrage incohérent', retard_important: 'Retard important', chargement_refuse: 'Chargement refusé',
  autre: 'Autre',
};
const DECISIONS: Record<string, string> = { confirme: 'Confirmé', non_fonde: 'Non fondé' };

interface EcartRotation {
  id: string; numero: string; trip_id: string; fiche_id: string | null; fiche_rang: number | null; type_ecart: string;
  attendu: string | null; constate: string; constate_le: string | null; observation: string | null; piece: string | null;
  statut: 'a_traiter' | 'traite'; decision: string | null; motif_decision: string | null; enregistre_le: string; decide_le: string | null;
}
const COLONNES = 'id, numero, trip_id, fiche_id, fiche_rang, type_ecart, attendu, constate, constate_le, observation, piece, statut, decision, motif_decision, enregistre_le, decide_le';
const dt = (v: string | null) => (v ? new Date(v).toLocaleString('fr-FR') : '—');

/** Numeros des fiches FER d'origine (lien vers l'origine de la donnee). */
const numerosFiches = async (ecarts: EcartRotation[]): Promise<Map<string, string>> => {
  const ids = [...new Set(ecarts.map((e) => e.fiche_id).filter((x): x is string => !!x))];
  if (!ids.length) return new Map();
  const { data } = await supabase.from('fiches_terrain').select('id, numero').in('id', ids);
  return new Map(((data ?? []) as { id: string; numero: string }[]).map((f) => [f.id, f.numero]));
};

/** Geste 1 depuis la fiche du voyage : FER preremplie (une fiche active par voyage, reimpression = copie). */
export const ImpressionFicheEcartVoyage = ({ tripId }: { tripId: string }) => {
  const [agent, setAgent] = useState('');
  const [motif, setMotif] = useState('');
  const [erreur, setErreur] = useState('');
  const [occupe, setOccupe] = useState(false);
  const [apercu, setApercu] = useState<string | null>(null);

  const imprimer = async () => {
    setOccupe(true); setErreur('');
    const { data, error } = await supabase.rpc('imprimer_fiche_ecart_rotation', {
      p_trip_id: tripId, p_agent: agent.trim() || null, p_motif: motif.trim() || null,
    });
    setOccupe(false);
    if (error) { setErreur(error.message); return; }
    setApercu((data as { fiche_id: string }).fiche_id);
  };

  if (apercu) return <ApercuFeuilles ids={[apercu]} onFermer={() => setApercu(null)} pleinePage />;
  return (
    <div className="space-y-5">
      <div>
        <TitreModule balise="h1" titre="Signaler un écart de rotation (FER)" sousTitre={<>Feuille préremplie depuis le voyage : référence, camion, chauffeur, origine et destination connus de SIGTB. L'agent note chaque écart constaté, le chef d'exploitation vise.</>} />
        <a href={routeDetail('trips', tripId)} className="text-sm font-medium text-texte-2 hover:underline">Retour au voyage</a>
      </div>
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      <Panneau titre="Feuille à imprimer">
        <div className="grid gap-3 sm:grid-cols-2">
          <label className="flex flex-col text-sm font-medium text-texte-2">Agent qui constate
            <input value={agent} onChange={(e) => setAgent(e.target.value)} placeholder="Nom (facultatif)" className={CHAMP_FENETRE} />
          </label>
          <label className="flex flex-col text-sm font-medium text-texte-2">Motif de la réimpression
            <input value={motif} onChange={(e) => setMotif(e.target.value)} placeholder="Seulement pour une copie" className={CHAMP_FENETRE} />
          </label>
        </div>
        <p className="mt-3 text-xs text-texte-3">Une seule fiche d'écart active par voyage : une nouvelle impression est une copie identifiée du même numéro. Rien ne compte avant la saisie et la validation par une autre personne ; le voyage n'est jamais corrigé par la fiche.</p>
        <button onClick={imprimer} disabled={occupe} className="mt-3 flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-action-texte disabled:opacity-50">
          <Printer className="h-4 w-4" /> Imprimer la fiche d'écart
        </button>
      </Panneau>
    </div>
  );
};

/** Decision motivee sur un ecart a traiter (une autre personne que les auteurs de la saisie). */
const Traitement = ({ ecart, onTraite }: { ecart: EcartRotation; onTraite: () => void }) => {
  const [ouvert, setOuvert] = useState(false);
  const [decision, setDecision] = useState('confirme');
  const [motif, setMotif] = useState('');
  const [erreur, setErreur] = useState('');
  const [occupe, setOccupe] = useState(false);
  if (!ouvert) return <button onClick={() => setOuvert(true)} className="rounded-lg bg-action-doux px-2 py-1 text-xs font-semibold text-action-doux-texte hover:bg-action-doux/70">Traiter</button>;
  const valider = async () => {
    setOccupe(true); setErreur('');
    const { error } = await supabase.rpc('traiter_ecart_rotation', { p_id: ecart.id, p_decision: decision, p_motif: motif.trim() });
    setOccupe(false);
    if (error) { setErreur(error.message); return; }
    setOuvert(false); onTraite();
  };
  return (
    <div className="flex flex-col gap-2">
      <div className="flex flex-wrap items-center gap-2">
        <select value={decision} onChange={(e) => setDecision(e.target.value)} aria-label={`Décision ${ecart.numero}`} className="rounded-lg border border-bordure px-2 py-1 text-xs">
          {Object.entries(DECISIONS).map(([v, l]) => <option key={v} value={v}>{l}</option>)}
        </select>
        <input value={motif} onChange={(e) => setMotif(e.target.value)} placeholder="Motif (obligatoire)" aria-label={`Motif ${ecart.numero}`} className="rounded-lg border border-bordure px-2 py-1 text-xs" />
        <button onClick={valider} disabled={occupe || !motif.trim()} className="rounded-lg bg-action px-2 py-1 text-xs font-semibold text-action-texte hover:bg-action-survol disabled:opacity-50">Enregistrer</button>
        <button onClick={() => setOuvert(false)} className="text-xs text-texte-3 hover:underline">Annuler</button>
      </div>
      {erreur && <p role="alert" className="text-xs text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
    </div>
  );
};

const TableEcarts = ({ ecarts, numeros, peutEcrire, avecVoyage, references, onTraite }: {
  ecarts: EcartRotation[]; numeros: Map<string, string>; peutEcrire: boolean; avecVoyage?: boolean; references?: Map<string, string>; onTraite: () => void;
}) => (
  <div className="overflow-x-auto">
    <table className={TABLEAU} aria-label="Écarts de rotation">
      <thead><tr className="border-b border-bordure text-left text-texte-3">
        <th className={ENTETE_COLONNE}>Écart</th>
        {avecVoyage && <th className={ENTETE_COLONNE}>Voyage</th>}
        <th className={ENTETE_COLONNE}>Type</th><th className={ENTETE_COLONNE}>Prévu ou déclaré</th>
        <th className={ENTETE_COLONNE}>Constaté</th><th className={ENTETE_COLONNE}>Constat</th>
        <th className={ENTETE_COLONNE}>Fiche</th><th className={ENTETE_COLONNE}>Statut</th>
      </tr></thead>
      <tbody>{ecarts.map((e) => (
        <tr key={e.id} className={`${LIGNE_TABLEAU} align-top`}>
          <td className={`${CELLULE} font-mono font-semibold text-texte`}>{e.numero}</td>
          {avecVoyage && <td className={CELLULE}><a href={routeDetail('trips', e.trip_id, 'dossier')} className="font-semibold text-lien hover:underline">{references?.get(e.trip_id) ?? 'Voyage'}</a></td>}
          <td className={CELLULE}>{TYPES_ECART[e.type_ecart] ?? e.type_ecart}</td>
          <td className={`${CELLULE} text-texte-2`}>{e.attendu ?? '—'}</td>
          <td className={CELLULE}>{e.constate}{e.observation && <span className="block text-xs text-texte-3">{e.observation}</span>}{e.piece && <span className="block text-xs text-texte-3">Pièce : {e.piece}</span>}</td>
          <td className={`${CELLULE} text-xs text-texte-3`}>{dt(e.constate_le)}</td>
          <td className={CELLULE}><LienFiche ficheId={e.fiche_id} numero={e.fiche_id ? numeros.get(e.fiche_id) : null} peutEcrire={peutEcrire} />{e.fiche_rang && <span className="text-xs text-texte-3"> ligne {e.fiche_rang}</span>}</td>
          <td className={CELLULE}>
            {e.statut === 'traite'
              ? <span className="flex flex-col gap-1"><Puce teinte={e.decision === 'confirme' ? 'rouge' : 'gris'}>{DECISIONS[e.decision ?? ''] ?? e.decision}</Puce><span className="text-xs text-texte-3">{e.motif_decision} · {dt(e.decide_le)}</span></span>
              : peutEcrire ? <span className="flex flex-col gap-1"><Puce teinte="orange">À traiter</Puce><Traitement ecart={e} onTraite={onTraite} /></span>
                : <Puce teinte="orange">À traiter</Puce>}
          </td>
        </tr>
      ))}</tbody>
    </table>
  </div>
);

/** Ecarts traces du voyage (dossier transversal de la fiche du voyage). */
export const EcartsRotationVoyage = ({ tripId, peutEcrire }: { tripId: string; peutEcrire: boolean }) => {
  const [ecarts, setEcarts] = useState<EcartRotation[] | null>(null);
  const [numeros, setNumeros] = useState<Map<string, string>>(new Map());
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const charger = useCallback(async () => {
    const { data, error } = await supabase.from('ecarts_rotation').select(COLONNES).eq('trip_id', tripId).order('enregistre_le');
    const liste = (data ?? []) as EcartRotation[];
    setNumeros(await numerosFiches(liste));
    setErreur(error ? `Écarts indisponibles : ${error.message}` : '');
    setEcarts(error ? null : liste);
    setHeure(new Date());
  }, [tripId]);
  useEffect(() => { charger(); }, [charger]);
  return (
    <section aria-label="Écarts de rotation" className="rounded-2xl border border-bordure bg-surface p-4 shadow-carte sm:p-5">
      <h2 className="mb-3 text-sm font-semibold text-texte-2">Écarts de rotation (FER)</h2>
      {erreur ? <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>
        : ecarts === null ? <p role="status" className="text-sm text-texte-3">Chargement des écarts…</p>
          : ecarts.length === 0 ? <p className="text-sm text-texte-3">Aucun écart de rotation validé pour ce voyage.</p>
            : <TableEcarts ecarts={ecarts} numeros={numeros} peutEcrire={peutEcrire} onTraite={charger} />}
      <p className="mt-2 text-xs text-texte-3">Un écart compte à la validation de la fiche d'écart de rotation (FER) par une autre personne ; il ne corrige jamais le voyage. Sa décision, motivée, revient à une autre personne que les auteurs de la saisie.</p>
      <Provenance source="ecarts_rotation (fiches FER validées, journal immuable ; droits et périmètre du lecteur)" heure={heure} />
    </section>
  );
};

/** Ecarts a traiter du perimetre (registre des voyages). Rien n'est affiche s'il n'y en a aucun. */
// afficherSiVide : l'onglet « Écarts et contrôles » (R7-2) montre l'état vide ;
// ailleurs le panneau disparait quand il n'y a rien a traiter.
export const EcartsATraiter = ({ peutEcrire, afficherSiVide = false }: { peutEcrire: boolean; afficherSiVide?: boolean }) => {
  const [ecarts, setEcarts] = useState<EcartRotation[] | null>(null);
  const [references, setReferences] = useState<Map<string, string>>(new Map());
  const [numeros, setNumeros] = useState<Map<string, string>>(new Map());
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const charger = useCallback(async () => {
    const { data, error } = await supabase.from('ecarts_rotation').select(COLONNES).eq('statut', 'a_traiter').order('enregistre_le').limit(100);
    const liste = (data ?? []) as EcartRotation[];
    const ids = [...new Set(liste.map((e) => e.trip_id))];
    const rt = ids.length ? await supabase.from('trips').select('id, reference').in('id', ids) : null;
    setReferences(new Map(((rt?.data ?? []) as { id: string; reference: string }[]).map((t) => [t.id, t.reference])));
    setNumeros(await numerosFiches(liste));
    setErreur(error ? `Écarts indisponibles : ${error.message}` : '');
    setEcarts(error ? null : liste);
    setHeure(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);
  if (!erreur && (ecarts === null || (ecarts.length === 0 && !afficherSiVide))) return null;
  return (
    <Panneau titre="Écarts de rotation à traiter (FER)">
      {erreur ? <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>
        : ecarts && ecarts.length > 0 ? <TableEcarts ecarts={ecarts} numeros={numeros} peutEcrire={peutEcrire} avecVoyage references={references} onTraite={charger} />
          : <SansDonnees message="Aucun écart à traiter" />}
      <Provenance source="ecarts_rotation au statut « à traiter » (100 au plus, droits et périmètre du lecteur)" heure={heure} />
    </Panneau>
  );
};
