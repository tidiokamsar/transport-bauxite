import { useCallback, useEffect, useMemo, useState } from 'react';
import { Activity, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { CarteCommune } from '../Carte/CarteCommune';
import {
  COULEURS_DEFAUT, LIBELLES_DEPLACEMENT, LIBELLES_ECART, LIBELLES_ETAT_OPERATIONNEL, LIBELLES_GPS_COMMUNICATION, LIBELLES_QUALITE, LIBELLES_STATUT_FLOTTE,
  formaterAge, formaterDuree, formaterHeure, fusionnerCouleurs, urlTuiles, type CouleursCarte, type EtatGps, type PositionCamion,
} from '../Carte/carte';
import { EtatOperationnelDetaille } from '../Carte/EtatOperationnel';
import { Panneau, Provenance, Puce, SansDonnees, type TeintePuce } from '../ui/Panneau';
import { routeDetail } from '../ui/routeur';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';

// Intelligence flotte (D-158, CDC 5.3) : disponibilite et anomalies lues
// dans v_etats_flotte (calcul serveur sur positions QUALIFIEES ; etat
// operationnel calcule par le serveur, D-277 : dix etats (D-280), motif et heure
// « depuis », jamais deduit du GPS ; statut de flotte affiche a part).
// Quatre dimensions affichees separement, age de la derniere capture
// partout, « sans donnees » quand rien.

interface EtatFlotte {
  vehicle_id: string; immatriculation: string; site_nom: string | null; statut_flotte: string;
  etat_operationnel: string | null; etat_depuis: string | null; etat_motif: string | null; immobilisation_cause: string | null; trip_id: string | null; trip_reference: string | null; trip_etat: string | null;
  deplacement: string; arret_depuis: string | null; gps_communication: string;
  position_id: number | null; latitude: number | null; longitude: number | null; vitesse_kmh: number | null; qualite: string | null;
  capture_le: string | null; age_s: number | null; derniere_reception_le: string | null;
  appareil_identifiant: string | null; derniere_communication: string | null; ecart: string | null; positions_visibles: boolean;
}
interface Aberrante { id: number; vehicle_id: string | null; capture_le: string | null; recu_le: string; motifs_qualite: string[]; latitude: number; longitude: number }
interface Parametres { immobilisation_prolongee_min: number; fraicheur_recente_s: number; fraicheur_hors_ligne_s: number; tuiles_url: string | null; couleurs: Record<string, unknown> }

const TEINTE_DEPLACEMENT: Record<string, TeintePuce> = { mouvement: 'vert', arret: 'orange', immobilisation_prolongee: 'rouge', inconnu: 'gris' };
const TEINTE_GPS: Record<string, TeintePuce> = { actif: 'vert', imprecis: 'violet', ancien: 'orange', indisponible: 'rouge', hors_ligne: 'gris' };
const ETAT_CARTE: Record<string, EtatGps> = { mouvement: 'mouvement', arret: 'arret', immobilisation_prolongee: 'arret', inconnu: 'ancienne' };

export const FleetIntelligenceView = () => {
  const [etats, setEtats] = useState<EtatFlotte[] | null>(null);
  const [aberrantes, setAberrantes] = useState<Aberrante[]>([]);
  const [parametres, setParametres] = useState<Parametres | null>(null);
  const [erreur, setErreur] = useState('');
  const [luLe, setLuLe] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const depuis = new Date(Date.now() - 24 * 3600 * 1000).toISOString();
    const [e, a, p] = await Promise.all([
      supabase.from('v_etats_flotte').select('*').order('immatriculation'),
      supabase.from('positions_gps').select('id, vehicle_id, capture_le, recu_le, motifs_qualite, latitude, longitude')
        .eq('qualite', 'aberrante').gte('recu_le', depuis).order('recu_le', { ascending: false }).limit(200),
      supabase.rpc('gps_parametres'),
    ]);
    const err = e.error ?? a.error ?? p.error;
    if (err) { setErreur(err.message); return; }
    setErreur('');
    setEtats((e.data ?? []) as EtatFlotte[]);
    setAberrantes((a.data ?? []) as Aberrante[]);
    setParametres(p.data as Parametres);
    setLuLe(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const couleurs: CouleursCarte = useMemo(() => (parametres ? fusionnerCouleurs(parametres.couleurs) : COULEURS_DEFAUT), [parametres]);
  const tuiles = urlTuiles(parametres?.tuiles_url, import.meta.env.VITE_CARTE_TUILES_URL as string | undefined);
  const liste = etats ?? [];
  const immat = new Map(liste.map((x) => [x.vehicle_id, x.immatriculation]));
  const visibles = liste.some((x) => x.positions_visibles);
  const sansPosition = liste.filter((x) => x.deplacement === 'inconnu');
  const horsLigne = liste.filter((x) => x.gps_communication === 'hors_ligne' && x.appareil_identifiant);
  const ecarts = liste.filter((x) => x.ecart);
  const compte = (cle: 'deplacement' | 'gps_communication' | 'etat_operationnel', v: string) => liste.filter((x) => x[cle] === v).length;
  // Marqueurs : derniere position qualifiee, jamais presentee comme actuelle au-dela du seuil (etat « ancienne »).
  const marqueurs: PositionCamion[] = liste.filter((x) => x.latitude !== null && x.longitude !== null).map((x) => ({
    vehicle_id: x.vehicle_id, immatriculation: x.immatriculation, site_id: null, site_nom: x.site_nom, etat_operationnel: x.etat_operationnel,
    position_id: x.position_id ?? 0, latitude: x.latitude as number, longitude: x.longitude as number, precision_m: null, vitesse_kmh: x.vitesse_kmh,
    cap_deg: null, altitude_m: null, capture_le: x.capture_le, recu_le: x.derniere_reception_le ?? '', age_s: x.age_s,
    fraicheur: x.deplacement === 'inconnu' ? 'hors_ligne' : 'recente', est_actuelle: x.deplacement !== 'inconnu', qualite: x.qualite ?? '',
    motifs_qualite: [], source: '', etat_gps: ETAT_CARTE[x.deplacement] ?? 'ancienne', appareil_id: null, appareil_identifiant: x.appareil_identifiant,
    type_appareil: null, appareil_statut: null, appareil_derniere_communication: x.derniere_communication, appareil_batterie: null,
    driver_id: null, chauffeur_nom: null, service_id: null, service_ouvert_le: null, service_fin_prevue_le: null, service_en_cours: null,
    poste_libelle: null, trip_id: x.trip_id, trip_reference: x.trip_reference, trip_etat: x.trip_etat,
  }));

  return (
    <div className="space-y-4">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="flex items-center gap-2 text-2xl font-bold text-texte"><Activity className="h-6 w-6" /> Intelligence flotte</h1>
          <p className="text-sm text-texte-3">
            Déplacement et GPS calculés par le serveur sur les positions qualifiées ; état opérationnel calculé par le serveur
            (immobilisations, défauts bloquants, arrêts, rotations, postes, voyages affectés, statut de flotte), jamais déduit du GPS. Immobilisation prolongée au-delà de {parametres?.immobilisation_prolongee_min ?? '…'} min.
          </p>
        </div>
        <button type="button" onClick={charger} className="inline-flex items-center gap-1 rounded-lg border border-bordure-forte px-3 py-1.5 text-sm hover:bg-surface-2">
          <RefreshCw className="h-4 w-4" /> Relire
        </button>
      </header>
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {etats !== null && !visibles && liste.length > 0 && (
        <p role="status" className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">
          Les positions sont réservées à l’exploitation, à la direction et à l’administrateur : seul l’état opérationnel est affiché.
        </p>
      )}

      {etats === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p> : liste.length === 0 ? <SansDonnees message="Aucun camion dans vos sites autorisés" /> : (
        <>
          <section aria-label="Synthese" className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
            <Panneau titre="Déplacement">
              <ul className="space-y-1 text-sm">{Object.entries(LIBELLES_DEPLACEMENT).map(([k, v]) => <li key={k} className="flex justify-between"><span>{v}</span><b>{compte('deplacement', k)}</b></li>)}</ul>
            </Panneau>
            <Panneau titre="GPS et communication">
              <ul className="space-y-1 text-sm">{Object.entries(LIBELLES_GPS_COMMUNICATION).map(([k, v]) => <li key={k} className="flex justify-between"><span>{v}</span><b>{compte('gps_communication', k)}</b></li>)}</ul>
            </Panneau>
            <Panneau titre="État opérationnel">
              <ul className="space-y-1 text-sm">{Object.entries(LIBELLES_ETAT_OPERATIONNEL).map(([k, v]) => <li key={k} className="flex justify-between"><span>{v}</span><b>{compte('etat_operationnel', k)}</b></li>)}
                {liste.some((x) => !x.etat_operationnel) && <li className="flex justify-between text-texte-3"><span>Sans données</span><b>{liste.filter((x) => !x.etat_operationnel).length}</b></li>}</ul>
            </Panneau>
            <Panneau titre="Anomalies">
              <ul className="space-y-1 text-sm">
                <li className="flex justify-between"><span>Sans position récente</span><b>{sansPosition.length}</b></li>
                <li className="flex justify-between"><span>Terminaux hors ligne</span><b>{horsLigne.length}</b></li>
                <li className="flex justify-between"><span>Positions aberrantes (24 h)</span><b>{aberrantes.length}</b></li>
                <li className="flex justify-between"><span>Écarts opérationnel / déplacement</span><b>{ecarts.length}</b></li>
              </ul>
            </Panneau>
          </section>

          {visibles && (
            <div className="h-[380px]">
              {marqueurs.length === 0 ? <SansDonnees message="Aucune position qualifiée reçue" detail="Aucune tablette ni aucun boîtier n'a transmis de position qualifiée." />
                : <CarteCommune positions={marqueurs} couleurs={couleurs} tuilesUrl={tuiles} />}
            </div>
          )}

          <Panneau titre={`Écarts entre état opérationnel et déplacement (${ecarts.length})`}>
            {ecarts.length === 0 ? <SansDonnees message="Aucun écart constaté" detail="Un écart n'est calculé que sur une position qualifiée récente." /> : (
              <ul className="divide-y divide-bordure text-sm">{ecarts.map((x) => (
                <li key={x.vehicle_id} className="flex flex-wrap items-center justify-between gap-2 py-2">
                  <span><b>{x.immatriculation}</b> · {LIBELLES_ECART[x.ecart ?? ''] ?? x.ecart}</span>
                  <span className="text-xs text-texte-3">capture {formaterAge(x.age_s)}{x.trip_id ? <> · <a className="text-info-texte underline" href={routeDetail('trips', x.trip_id)}>voyage {x.trip_reference ?? ''}</a></> : null}</span>
                </li>))}
              </ul>
            )}
          </Panneau>

          <Panneau titre="Disponibilité par camion">
            <div className="overflow-x-auto"><table className={TABLEAU}>
              <thead><tr className="border-b text-left text-texte-3">
                <th className={ENTETE_COLONNE}>Camion</th><th className={ENTETE_COLONNE}>État opérationnel (motif, depuis)</th><th className={ENTETE_COLONNE}>Déplacement</th>
                <th className={ENTETE_COLONNE}>GPS et communication</th><th className={ENTETE_COLONNE}>Dernière capture qualifiée</th><th className={ENTETE_COLONNE}>Terminal</th>
              </tr></thead>
              <tbody>{liste.map((x) => (
                <tr key={x.vehicle_id} className={`${LIGNE_TABLEAU} align-top`}>
                  <td className={`${CELLULE} font-semibold`}>{x.immatriculation}<span className="block text-xs font-normal text-texte-3">{x.site_nom ?? 'sans site'}</span></td>
                  <td className={CELLULE}><EtatOperationnelDetaille etat={x.etat_operationnel} depuis={x.etat_depuis} motif={x.etat_motif} />
                    <span className="block text-xs text-texte-3">statut de flotte : {LIBELLES_STATUT_FLOTTE[x.statut_flotte] ?? x.statut_flotte ?? 'non renseigné'}</span>
                    {x.immobilisation_cause && <span className="block text-xs text-texte-3">cause : {x.immobilisation_cause}</span>}
                    {x.trip_reference && <span className="block text-xs text-texte-3">{x.trip_reference} ({x.trip_etat})</span>}</td>
                  <td className={CELLULE}><Puce teinte={TEINTE_DEPLACEMENT[x.deplacement] ?? 'gris'}>{LIBELLES_DEPLACEMENT[x.deplacement] ?? x.deplacement}</Puce>
                    {x.arret_depuis && x.deplacement !== 'mouvement' && x.deplacement !== 'inconnu' && <span className="block text-xs text-texte-3">immobile depuis {formaterDuree(Math.round((Date.now() - new Date(x.arret_depuis).getTime()) / 1000))}</span>}</td>
                  <td className={CELLULE}><Puce teinte={TEINTE_GPS[x.gps_communication] ?? 'gris'}>{LIBELLES_GPS_COMMUNICATION[x.gps_communication] ?? x.gps_communication}</Puce></td>
                  <td className={`${CELLULE} text-xs`}>{x.capture_le ? <>{formaterHeure(x.capture_le)}<span className="block text-texte-3">{formaterAge(x.age_s)} · {LIBELLES_QUALITE[x.qualite ?? ''] ?? x.qualite}</span></> : <span className="text-texte-3">aucune</span>}</td>
                  <td className={`${CELLULE} text-xs`}>{x.appareil_identifiant ?? <span className="text-texte-3">aucun associé</span>}
                    {x.derniere_communication && <span className="block text-texte-3">communication {formaterHeure(x.derniere_communication)}</span>}</td>
                </tr>))}
              </tbody>
            </table></div>
            <Provenance source="v_etats_flotte (positions_gps qualifiées ; état opérationnel calculé par etat_operationnel_engin, D-277 : immobilisations, defauts_vehicule, arrêts, trips, postes, vehicles ; seuils gps_*)" heure={luLe} />
          </Panneau>

          {visibles && (
            <Panneau titre={`Positions aberrantes reçues (24 h) : ${aberrantes.length}`}>
              {aberrantes.length === 0 ? <SansDonnees message="Aucune position aberrante" /> : (
                <div className="overflow-x-auto"><table className={TABLEAU}>
                  <thead><tr className="border-b text-left text-texte-3"><th className={ENTETE_COLONNE}>Camion</th><th className={ENTETE_COLONNE}>Capture</th><th className={ENTETE_COLONNE}>Réception</th><th className={ENTETE_COLONNE}>Motifs</th></tr></thead>
                  <tbody>{aberrantes.map((a) => (
                    <tr key={a.id} className={LIGNE_TABLEAU}>
                      <td className={CELLULE}>{(a.vehicle_id && immat.get(a.vehicle_id)) ?? 'non résolu'}</td>
                      <td className={`${CELLULE} text-xs`}>{formaterHeure(a.capture_le)}</td><td className={`${CELLULE} text-xs`}>{formaterHeure(a.recu_le)}</td>
                      <td className={`${CELLULE} text-xs`}>{a.motifs_qualite.join(', ') || '—'}</td>
                    </tr>))}
                  </tbody>
                </table></div>
              )}
              <Provenance source="positions_gps (qualité « aberrante », exclues de tout calcul)" heure={luLe} />
            </Panneau>
          )}
        </>
      )}
    </div>
  );
};
