import { useCallback, useEffect, useMemo, useState } from 'react';
import { CheckCircle2 } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { jourLocal, maintenantLocal } from '../../lib/contexteSaisie';
import { messageLisible } from '../../lib/erreurs';
import { ListePieces } from '../ui/PiecesJointes';
import { MessageErreur } from '../ui/Etats';
import { naviguer, routeDetail, useRoute } from '../ui/routeur';
import { ETATS, type Etat } from '../Trips/cycle';
import {
  ETATS_ADMIS, erreursHeures, etapesRestantes, heureEnvoyee, libelleEtape, routeOperation, voyagesDuCamion,
  type OperationVoyage, type VoyageCandidat,
} from './operationsRapides';
import { Bloc, CadreRapide, ChoixCamion, type CamionPropose } from './CadreRapide';
import { BOUTON_RAPIDE, BOUTON_RAPIDE_SECONDAIRE, CHAMP_RAPIDE } from './styles';

// « Déclarer un chargement » et « Déclarer un déchargement » en un ecran
// (lot S3, D-262 proposee ; audit, irritant 3 : trois pages d'action et le
// justificatif au 9e onglet sur 14). Camion choisi (ou repris de l'adresse),
// voyage du jour deduit, etapes restantes preremplies a l'heure presente et
// modifiables, observation, photo au premier plan. Chaque etape passe par
// avancer_voyage, comme la page d'etape : ordre, heure reelle et droits
// restent controles par le serveur ; une etape refusee arrete la suite et
// l'ecran dit ce qui a ete enregistre. Aucune pesee KOGON.

interface Voyage extends VoyageCandidat {
  driver_id: string | null;
  departure_site_id: string | null;
  arrival_site_id: string | null;
}

const COLONNES = 'id, reference, planned_date, vehicle_id, driver_id, departure_site_id, arrival_site_id, etat, etat_modifie_le';

const hier = () => { const d = new Date(); d.setDate(d.getDate() - 1); return jourLocal(d); };

const TEXTES: Record<OperationVoyage, { titre: string; sousTitre: string; vide: string; bouton: string; note: string }> = {
  chargement: {
    titre: 'Déclarer un chargement',
    sousTitre: 'Choisissez le camion : son voyage du jour est repris. Vérifiez les heures, ajoutez une observation et la photo, puis enregistrez.',
    vide: 'Aucun camion affecté à charger aujourd\'hui dans vos sites autorisés',
    bouton: 'Enregistrer le chargement',
    note: 'Aucune pesée KOGON : le poids officiel vient du relevé CBG.',
  },
  dechargement: {
    titre: 'Déclarer un déchargement',
    sousTitre: 'Choisissez le camion chargé : son voyage est repris. Vérifiez les heures, photographiez le ticket CBG, puis enregistrez.',
    vide: 'Aucun camion chargé en route aujourd\'hui dans vos sites autorisés',
    bouton: 'Enregistrer le déchargement',
    note: 'Le numéro du ticket CBG se note sur la fiche de rotation ; le poids officiel vient du relevé CBG.',
  },
};

interface Resultat { faites: Etat[]; refus: { etape: Etat; message: string } | null }

export const SaisieEtapesVoyage = ({ op }: { op: OperationVoyage }) => {
  const route = useRoute();
  const { hasPermission } = useAuth();
  const { sites } = useSite();
  const peutEcrire = hasPermission('trips', 'create') || hasPermission('trips', 'edit');
  const t = TEXTES[op];
  const [camion, setCamion] = useState(route.requete.camion ?? '');
  const [voyages, setVoyages] = useState<Voyage[] | null>(null);
  const [immats, setImmats] = useState<Map<string, string>>(new Map());
  const [erreurLecture, setErreurLecture] = useState('');
  const [voyageId, setVoyageId] = useState(route.requete.voyage ?? '');
  const [chauffeur, setChauffeur] = useState('');
  const [derniere, setDerniere] = useState<string | null>(null);
  const [heures, setHeures] = useState<string[]>([]);
  const [observation, setObservation] = useState('');
  const [enCours, setEnCours] = useState(false);
  const [resultat, setResultat] = useState<Resultat | null>(null);
  const [version, setVersion] = useState(0);
  const [tente, setTente] = useState(false);

  // Voyages de la veille et du jour (poste de nuit), lus sous RLS (sites autorises).
  useEffect(() => {
    let actif = true;
    // Relecture apres une saisie : la liste precedente reste affichee (le resultat de la saisie aussi).
    supabase.from('trips').select(COLONNES).gte('planned_date', hier()).lte('planned_date', jourLocal())
      .not('vehicle_id', 'is', null).order('planned_date').order('reference').limit(500)
      .then(async ({ data, error }) => {
        if (!actif) return;
        if (error) { setErreurLecture(`Voyages illisibles : ${messageLisible(error)}`); setVoyages([]); return; }
        const lignes = (data ?? []) as Voyage[];
        const ids = [...new Set([...lignes.map((v) => v.vehicle_id as string), ...(camion ? [camion] : [])])];
        const v = ids.length ? await supabase.from('vehicles').select('id, registration').in('id', ids) : { data: [], error: null };
        if (!actif) return;
        setImmats(new Map(((v.data ?? []) as { id: string; registration: string }[]).map((x) => [x.id, x.registration])));
        setErreurLecture('');
        setVoyages(lignes);
      });
    return () => { actif = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [version]);

  const candidats = useMemo(() => (camion && voyages ? voyagesDuCamion(voyages, camion, op) : []), [voyages, camion, op]);
  // Voyage fixe (adresse ou saisie faite) : garde a l'ecran meme s'il a depasse l'operation.
  const voyage = (voyageId ? (voyages ?? []).find((v) => v.id === voyageId && v.vehicle_id === camion) : undefined) ?? candidats[0] ?? null;
  const { etapes, motif } = etapesRestantes(voyage?.etat, op);

  const camions = useMemo<CamionPropose[] | null>(() => {
    if (!voyages) return null;
    const avec = new Map<string, Voyage>();
    for (const v of voyages) {
      if (!v.vehicle_id || !ETATS_ADMIS[op].includes((v.etat ?? '') as Etat)) continue;
      const premier = voyagesDuCamion(voyages, v.vehicle_id, op)[0];
      if (premier) avec.set(v.vehicle_id, premier);
    }
    const liste: CamionPropose[] = [...avec.entries()].map(([id, v]) => ({
      id, registration: immats.get(id) ?? 'Camion', detail: `${v.reference} · ${ETATS[v.etat as Etat]?.libelle ?? v.etat}`,
    }));
    // Camion venu de l'adresse sans voyage a faire avancer : propose quand meme, le motif s'affiche.
    if (camion && !avec.has(camion) && immats.has(camion)) liste.unshift({ id: camion, registration: immats.get(camion) as string, detail: 'Aucun voyage à faire avancer pour cette opération' });
    return liste.sort((a, b) => a.registration.localeCompare(b.registration));
  }, [voyages, immats, op, camion]);

  // Contexte du voyage choisi : chauffeur, derniere etape (le serveur refuse une heure anterieure).
  const idVoyage = voyage?.id ?? '';
  // Resultat et erreurs remis a zero par un choix de l'utilisateur (camion, voyage), jamais par une relecture.
  useEffect(() => {
    setDerniere(null); setChauffeur('');
    if (!voyage) { setHeures([]); return undefined; }
    let actif = true;
    const n = etapesRestantes(voyage.etat, op).etapes.length;
    setHeures(Array.from({ length: n }, () => maintenantLocal()));
    if (voyage.driver_id) {
      supabase.from('drivers').select('id, name').eq('id', voyage.driver_id).then(({ data }) => {
        if (actif) setChauffeur(((data ?? []) as { name: string }[])[0]?.name ?? '');
      });
    }
    supabase.from('trip_events').select('survenu_le').eq('trip_id', voyage.id).not('etat_avant', 'is', null)
      .order('survenu_le', { ascending: false }).limit(1)
      .then(({ data, error }) => { if (actif && !error) setDerniere(((data ?? []) as { survenu_le: string }[])[0]?.survenu_le ?? null); });
    return () => { actif = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [idVoyage, voyage?.etat]);

  const nomSite = (id: string | null) => (id ? sites.find((s) => s.id === id)?.name ?? 'site non visible' : 'site non précisé');
  const erreurs = [
    ...(!peutEcrire ? ['Droit d\'écriture sur les voyages requis.'] : []),
    ...(voyage ? erreursHeures(heures, derniere) : []),
  ];

  const enregistrer = useCallback(async (aFaire: Etat[], quand: string[], note: string) => {
    const faites: Etat[] = [];
    for (let i = 0; i < aFaire.length; i += 1) {
      const etape = aFaire[i];
      const derniereConnue = i === 0 ? derniere : new Date(quand[i - 1]).toISOString();
      const { error } = await supabase.rpc('avancer_voyage', {
        p_trip_id: idVoyage, p_etat: etape, p_survenu_le: heureEnvoyee(quand[i], derniereConnue),
        p_note: i === aFaire.length - 1 && note.trim() ? note.trim() : null, p_donnees: {},
      });
      if (error) return { faites, refus: { etape, message: messageLisible(error) } };
      faites.push(etape);
    }
    return { faites, refus: null };
  }, [idVoyage, derniere]);

  const soumettre = async () => {
    setTente(true);
    if (!voyage || etapes.length === 0 || erreurs.length > 0 || enCours) return;
    setEnCours(true);
    const r = await enregistrer(etapes, heures, observation);
    setEnCours(false);
    setVoyageId(idVoyage);
    setResultat(r);
    if (r.faites.length > 0) setObservation('');
    setVersion((x) => x + 1);
  };

  const departMaintenant = async () => {
    if (!voyage || enCours) return;
    setEnCours(true);
    const r = await enregistrer(['IN_TRANSIT'], [maintenantLocal()], '');
    setEnCours(false);
    setResultat((p) => ({ faites: [...(p?.faites ?? []), ...r.faites], refus: r.refus }));
    setVersion((x) => x + 1);
  };

  const fini = resultat && resultat.faites.length > 0 && !resultat.refus;
  const action = voyage && etapes.length > 0 && !fini ? (
    <button type="button" onClick={soumettre} disabled={enCours || !peutEcrire} className={BOUTON_RAPIDE}>
      {enCours ? 'Enregistrement…' : `${t.bouton} (${etapes.length} étape${etapes.length > 1 ? 's' : ''})`}
    </button>
  ) : undefined;

  return (
    <CadreRapide titre={t.titre} sousTitre={t.sousTitre} action={action}>
      {!peutEcrire && <MessageErreur>Droit d'écriture sur les voyages requis : cette saisie vous est fermée.</MessageErreur>}

      <Bloc titre="1. Camion">
        <ChoixCamion camions={camions} erreur={erreurLecture} choisi={camion} vide={t.vide}
          onChoisir={(id) => { setCamion(id); setVoyageId(''); setResultat(null); setTente(false); }} />
      </Bloc>

      {camion && voyages && (
        <Bloc titre="2. Voyage du jour">
          {!voyage ? (
            <p role="status" className="text-sm text-texte-2">
              {op === 'chargement' ? 'Aucun voyage affecté à charger pour ce camion aujourd\'hui (ni hier soir).' : 'Aucun voyage chargé à décharger pour ce camion aujourd\'hui (ni hier soir).'}
              {' '}Un voyage se crée et s'affecte dans le Dispatch.
            </p>
          ) : (
            <>
              {candidats.length > 1 && (
                <label className="block text-sm">
                  <span className="mb-1 block font-medium text-texte-2">Plusieurs voyages possibles : choisissez</span>
                  <select value={voyage.id} onChange={(e) => { setVoyageId(e.target.value); setResultat(null); setTente(false); }} className={CHAMP_RAPIDE}>
                    {candidats.map((v) => <option key={v.id} value={v.id}>{v.reference} · {ETATS[v.etat as Etat]?.libelle ?? v.etat}</option>)}
                  </select>
                </label>
              )}
              <dl className="grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-sm" data-voyage={voyage.id}>
                <dt className="text-texte-3">Voyage</dt><dd className="font-semibold text-texte"><a className="text-lien underline" href={routeDetail('trips', voyage.id)}>{voyage.reference}</a> · {ETATS[voyage.etat as Etat]?.libelle ?? voyage.etat}</dd>
                <dt className="text-texte-3">Trajet</dt><dd>{nomSite(voyage.departure_site_id)} → {nomSite(voyage.arrival_site_id)}</dd>
                <dt className="text-texte-3">Chauffeur</dt><dd>{voyage.driver_id ? chauffeur || 'nom non visible' : 'non affecté'}</dd>
              </dl>
              {motif && <p role="status" className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">{motif}</p>}
            </>
          )}
        </Bloc>
      )}

      {voyage && (
        <Bloc titre="3. Photo du justificatif" aide={op === 'chargement' ? 'Bon de chargement, photo du camion chargé : jointe au voyage, gardée telle quelle.' : 'Photo du ticket CBG remis au déchargement : jointe au voyage, gardée telle quelle.'}>
          <ListePieces objetType="voyage" objetId={voyage.id} peutDeposer={peutEcrire} />
        </Bloc>
      )}

      {voyage && etapes.length > 0 && !fini && (
        <Bloc titre="4. Heures et observation" aide="Préremplies à l'heure présente : corrigez celles qui ont eu lieu plus tôt.">
          {etapes.map((e, i) => (
            <label key={e} className="block text-sm">
              <span className="mb-1 block font-medium text-texte-2">{libelleEtape(e)}</span>
              <input type="datetime-local" value={heures[i] ?? ''} onChange={(ev) => setHeures((h) => h.map((x, j) => (j === i ? ev.target.value : x)))} className={CHAMP_RAPIDE} />
            </label>
          ))}
          <label className="block text-sm">
            <span className="mb-1 block font-medium text-texte-2">Observation (facultatif)</span>
            <textarea rows={2} value={observation} onChange={(e) => setObservation(e.target.value)} className={CHAMP_RAPIDE} />
          </label>
          <p className="text-xs text-texte-3">{t.note}</p>
          {tente && erreurs.length > 0 && (
            <ul role="alert" className="list-disc rounded-lg bg-attention-doux p-3 pl-8 text-sm text-attention-texte">{erreurs.map((m) => <li key={m}>{m}</li>)}</ul>
          )}
        </Bloc>
      )}

      {resultat && (
        <section aria-label="Résultat" className="space-y-3 rounded-2xl border border-bordure bg-surface p-4 shadow-carte">
          {resultat.faites.length > 0 && (
            <p role="status" className="flex items-start gap-2 text-sm font-semibold text-succes-texte">
              <CheckCircle2 className="mt-0.5 h-5 w-5 shrink-0" aria-hidden="true" />
              Enregistré : {resultat.faites.map((e) => ETATS[e].libelle).join(', ')}.
            </p>
          )}
          {resultat.refus && <MessageErreur>Étape « {libelleEtape(resultat.refus.etape)} » refusée : {resultat.refus.message}</MessageErreur>}
          {fini && op === 'chargement' && voyage?.etat === 'LOADED' && (
            <button type="button" onClick={departMaintenant} disabled={enCours} className={BOUTON_RAPIDE}>Enregistrer le départ maintenant</button>
          )}
          {fini && (
            <div className="grid gap-2">
              <a href={routeOperation('releve-km', { camion, voyage: idVoyage, moment: op === 'chargement' ? 'depart_charge' : 'arrivee_depot' })} className={BOUTON_RAPIDE_SECONDAIRE}>
                Relevé kilométrique ({op === 'chargement' ? 'départ chargé' : 'arrivée au dépôt'})
              </a>
              <button type="button" onClick={() => { setCamion(''); setResultat(null); naviguer(routeOperation(op), { remplacer: true }); }} className={BOUTON_RAPIDE_SECONDAIRE}>Autre camion</button>
            </div>
          )}
        </section>
      )}
    </CadreRapide>
  );
};
