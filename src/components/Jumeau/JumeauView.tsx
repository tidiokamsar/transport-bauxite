import { useCallback, useEffect, useMemo, useState } from 'react';
import { RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useSite } from '../../contexts/SiteContext';
import { CarteCommune } from '../Carte/CarteCommune';
import { CoucheZones, type ZoneCarte } from '../Carte/CoucheZones';
import {
  COULEURS_DEFAUT, formaterAge, formaterHeure, fusionnerCouleurs, libelleEtatOperationnel, libelleMotifEtat, urlTuiles,
  type CouleursCarte, type EtatGps, type PositionCamion,
} from '../Carte/carte';
import { LIBELLES_ZONE_FILE, formaterDureeCycle, type FileAttente } from '../Cycles/cycles';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { routeDetail } from '../ui/routeur';
import { TitreModule } from '../ui/TitreModule';

// Jumeau numerique 2D (lot 11, D-162, CDC directeur 5.10 et 8) : une vue
// coherente des donnees existantes, sans nouveau stockage ni ressource
// fictive. Chaque couche affiche sa source, son heure et sa fiabilite :
// referentiel geographique (v_zones_site), camions et engins (v_etats_flotte :
// derniere position QUALIFIEE avec son age, etat operationnel des sources
// metier), files d'attente (files_attente), rotations en cours, dossiers du
// centre de controle (v_file_controle), objectifs du jour et realise
// (v_realisation_objectifs). Sans droit de lecture des positions (D-151), les
// marqueurs ne sont pas affiches. Capacite non saisie = « inconnue ».

interface EtatFlotte {
  vehicle_id: string; immatriculation: string; site_id: string | null; site_nom: string | null; etat_operationnel: string | null;
  etat_motif: string | null;
  trip_id: string | null; trip_reference: string | null; trip_etat: string | null; deplacement: string; gps_communication: string;
  position_id: number | null; latitude: number | null; longitude: number | null; vitesse_kmh: number | null; qualite: string | null;
  capture_le: string | null; age_s: number | null; positions_visibles: boolean; calcule_le: string;
}
interface Vehicule { id: string; vehicle_type: string; capacity_tonnes: number | null }
interface Dossier { id: string; numero: string; titre: string; priorite: string; etat: string; immatriculation: string | null; site_nom: string | null; ouvert_le: string; delai_depasse: boolean }
interface Objectif { site_id: string; shift_id: string | null; tonnes_cible: number | null; voyages_cible: number | null; tonnes_livrees: number; tonnes_acceptees: number; voyages_livres: number; voyages_en_cours: number; voyages_sans_poids: number }
interface Parametres { tuiles_url: string | null; couleurs: Record<string, unknown> }

type Couche = 'zones' | 'voies' | 'ouvrages' | 'camions' | 'engins';
const COUCHES: { id: Couche; libelle: string }[] = [
  { id: 'zones', libelle: 'Zones' }, { id: 'voies', libelle: 'Routes et tronçons' }, { id: 'ouvrages', libelle: 'Points de chargement et destinations' },
  { id: 'camions', libelle: 'Camions' }, { id: 'engins', libelle: 'Chargeuses et engins' },
];
const ENGINS = new Set(['loader', 'excavator']);
const ETAT_CARTE: Record<string, EtatGps> = { mouvement: 'mouvement', arret: 'arret', immobilisation_prolongee: 'arret', inconnu: 'ancienne' };
const PRIORITE: Record<string, 'rouge' | 'orange' | 'bleu' | 'gris'> = { critique: 'rouge', elevee: 'orange', moyenne: 'bleu', information: 'gris' };
const jour = () => new Date().toISOString().slice(0, 10);

const versPosition = (x: EtatFlotte): PositionCamion => ({
  vehicle_id: x.vehicle_id, immatriculation: x.immatriculation, site_id: x.site_id, site_nom: x.site_nom, etat_operationnel: x.etat_operationnel,
  position_id: x.position_id ?? 0, latitude: x.latitude as number, longitude: x.longitude as number, precision_m: null, vitesse_kmh: x.vitesse_kmh,
  cap_deg: null, altitude_m: null, capture_le: x.capture_le, recu_le: '', age_s: x.age_s,
  fraicheur: x.deplacement === 'inconnu' ? 'hors_ligne' : 'recente', est_actuelle: x.deplacement !== 'inconnu', qualite: x.qualite ?? '',
  motifs_qualite: [], source: '', etat_gps: ETAT_CARTE[x.deplacement] ?? 'ancienne', appareil_id: null, appareil_identifiant: null,
  type_appareil: null, appareil_statut: null, appareil_derniere_communication: null, appareil_batterie: null,
  driver_id: null, chauffeur_nom: null, service_id: null, service_ouvert_le: null, service_fin_prevue_le: null, service_en_cours: null,
  poste_libelle: null, trip_id: x.trip_id, trip_reference: x.trip_reference, trip_etat: x.trip_etat,
});

export const JumeauView = () => {
  const { siteId } = useSite();
  const [zones, setZones] = useState<(ZoneCarte & { site_id: string | null; capacite: number | null; unite_capacite: string | null })[]>([]);
  const [etats, setEtats] = useState<EtatFlotte[] | null>(null);
  const [vehicules, setVehicules] = useState<Map<string, Vehicule>>(new Map());
  const [files, setFiles] = useState<FileAttente[]>([]);
  const [dossiers, setDossiers] = useState<Dossier[]>([]);
  const [objectifs, setObjectifs] = useState<Objectif[]>([]);
  const [parametres, setParametres] = useState<Parametres | null>(null);
  const [couches, setCouches] = useState<Set<Couche>>(new Set(['zones', 'voies', 'ouvrages', 'camions', 'engins']));
  const [selection, setSelection] = useState<string | null>(null);
  const [erreur, setErreur] = useState('');
  const [luLe, setLuLe] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    let qZones = supabase.from('v_zones_site').select('id, site_id, code, libelle, type, categorie, statut, couleur, geometrie, alerte_entree, alerte_sortie, modifie_le, capacite, unite_capacite').neq('statut', 'archivee');
    let qEtats = supabase.from('v_etats_flotte').select('*').order('immatriculation');
    let qDossiers = supabase.from('v_file_controle').select('id, numero, titre, priorite, etat, immatriculation, site_nom, ouvert_le, delai_depasse, site_id')
      .not('etat', 'in', '(resolu,cloture,rejete)').order('priorite_rang').limit(100);
    let qObjectifs = supabase.from('v_realisation_objectifs').select('site_id, shift_id, tonnes_cible, voyages_cible, tonnes_livrees, tonnes_acceptees, voyages_livres, voyages_en_cours, voyages_sans_poids').eq('date_plan', jour());
    if (siteId) {
      qZones = qZones.eq('site_id', siteId); qEtats = qEtats.eq('site_id', siteId); qDossiers = qDossiers.eq('site_id', siteId); qObjectifs = qObjectifs.eq('site_id', siteId);
    }
    const [z, e, v, f, d, o, p] = await Promise.all([
      qZones, qEtats, supabase.from('vehicles').select('id, vehicle_type, capacity_tonnes'),
      supabase.rpc('files_attente', { p_instant: null, p_site: siteId || null }), qDossiers, qObjectifs, supabase.rpc('gps_parametres'),
    ]);
    // Une couche refusee (droits) n'empeche pas les autres : l'erreur est affichee.
    const erreurs = [z.error, e.error, v.error, f.error, d.error, o.error].filter(Boolean).map((x) => x!.message);
    setErreur(erreurs.join(' ; '));
    setZones((z.data ?? []) as typeof zones);
    setEtats((e.data ?? []) as EtatFlotte[]);
    setVehicules(new Map(((v.data ?? []) as Vehicule[]).map((x) => [x.id, x])));
    setFiles((f.data ?? []) as FileAttente[]);
    setDossiers((d.data ?? []) as Dossier[]);
    setObjectifs((o.data ?? []) as Objectif[]);
    setParametres((p.data ?? null) as Parametres | null);
    setLuLe(new Date());
  }, [siteId]);
  useEffect(() => { charger(); }, [charger]);

  const couleurs: CouleursCarte = useMemo(() => (parametres ? fusionnerCouleurs(parametres.couleurs) : COULEURS_DEFAUT), [parametres]);
  const tuiles = urlTuiles(parametres?.tuiles_url, import.meta.env.VITE_CARTE_TUILES_URL as string | undefined);
  const liste = etats ?? [];
  const estEngin = (id: string) => ENGINS.has(vehicules.get(id)?.vehicle_type ?? '');
  const camions = liste.filter((x) => !estEngin(x.vehicle_id));
  const engins = liste.filter((x) => estEngin(x.vehicle_id));
  const visibles = liste.some((x) => x.positions_visibles);
  const marqueurs = liste
    .filter((x) => x.latitude !== null && x.longitude !== null)
    .filter((x) => (estEngin(x.vehicle_id) ? couches.has('engins') : couches.has('camions')))
    .map(versPosition);
  const zonesAffichees = zones.filter((z) => (z.categorie === 'zone' && couches.has('zones')) || (z.categorie === 'voie' && couches.has('voies'))
    || (z.categorie === 'ouvrage' && couches.has('ouvrages')));
  const enCours = liste.filter((x) => x.trip_id);
  const basculer = (c: Couche) => setCouches((s) => { const n = new Set(s); if (n.has(c)) n.delete(c); else n.add(c); return n; });
  const choisi = liste.find((x) => x.vehicle_id === selection);
  const ouvrages = zones.filter((z) => z.categorie === 'ouvrage' || z.type === 'zone_attente');
  const totalObjectif = objectifs.filter((o) => o.shift_id === null);
  const sommeObj = (totalObjectif.length ? totalObjectif : objectifs);

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-3">
        <div>
          <TitreModule balise="h1" titre="Jumeau numérique" sousTitre={<>Carte 2D de l'exploitation reconstituée des données enregistrées ; aucune ressource fictive.</>} />
        </div>
        <button onClick={charger} className="ml-auto flex items-center gap-1 rounded-lg border border-bordure bg-surface px-3 py-1.5 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
      </div>
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">Couches partiellement indisponibles : {erreur}</p>}

      <div className="grid grid-cols-1 gap-4 xl:grid-cols-12">
        <Panneau className="xl:col-span-8" titre="Carte" action={
          <div className="flex flex-wrap gap-2 text-xs">
            {COUCHES.map((c) => (
              <label key={c.id} className="flex items-center gap-1 rounded-lg border border-bordure px-2 py-1">
                <input type="checkbox" checked={couches.has(c.id)} onChange={() => basculer(c.id)} /> {c.libelle}
              </label>
            ))}
          </div>}>
          <div className="relative h-[520px]">
            <CarteCommune positions={marqueurs} couleurs={couleurs} tuilesUrl={tuiles} selection={selection} onSelection={setSelection}>
              <CoucheZones zones={zonesAffichees} />
            </CarteCommune>
            {!visibles && liste.length > 0 && (
              <div className="pointer-events-none absolute inset-x-3 bottom-3 z-[400] rounded-lg bg-surface/90 px-3 py-2 text-center text-sm text-texte-2 shadow">
                Positions non affichées : réservées à l'exploitation, à la direction et à l'administrateur.
              </div>
            )}
          </div>
          {choisi && (
            <p className="mt-2 text-sm text-texte-2">
              <span className="font-semibold">{choisi.immatriculation}</span> · {libelleEtatOperationnel(choisi.etat_operationnel)}
              {' · '}position qualifiée {formaterAge(choisi.age_s)} ({formaterHeure(choisi.capture_le)})
              {choisi.trip_id && <> · <a className="text-info-texte underline" href={routeDetail('trips', choisi.trip_id)}>{choisi.trip_reference}</a> ({choisi.trip_etat})</>}
            </p>
          )}
          <Provenance source="v_zones_site (référentiel saisi) ; v_etats_flotte (dernière position qualifiée, couleur = état GPS, jamais l'état opérationnel)" heure={luLe} />
        </Panneau>

        <div className="space-y-4 xl:col-span-4">
          <Panneau titre="Objectifs du jour">
            {sommeObj.length === 0 ? <SansDonnees message="Aucun objectif planifié aujourd'hui" /> : (
              <ul className="space-y-1 text-sm">
                <li>Objectif : <span className="font-semibold">{sommeObj.reduce((a, o) => a + Number(o.tonnes_cible ?? 0), 0).toLocaleString('fr-FR')} t</span></li>
                <li>Livré (net retenu) : <span className="font-semibold">{sommeObj.reduce((a, o) => a + Number(o.tonnes_livrees), 0).toLocaleString('fr-FR')} t</span>, accepté {sommeObj.reduce((a, o) => a + Number(o.tonnes_acceptees), 0).toLocaleString('fr-FR')} t</li>
                <li>Voyages livrés {sommeObj.reduce((a, o) => a + o.voyages_livres, 0)}, en cours {sommeObj.reduce((a, o) => a + o.voyages_en_cours, 0)}, sans poids {sommeObj.reduce((a, o) => a + o.voyages_sans_poids, 0)}</li>
              </ul>
            )}
            <Provenance source="v_realisation_objectifs (planification ; tonnage livré non définitif tant que non accepté)" heure={luLe} />
          </Panneau>

          <Panneau titre="Files d'attente actuelles">
            {files.length === 0 ? <SansDonnees detail="Aucune zone d'attente, de chargement ou de réception saisie dans le référentiel." /> : (
              <ul className="space-y-2 text-sm">
                {files.map((f) => (
                  <li key={f.zone_id} className="rounded-lg border border-bordure p-2">
                    <p className="font-medium">{f.zone_code} · {f.zone_libelle} <span className="text-xs text-texte-3">({LIBELLES_ZONE_FILE[f.zone_type] ?? f.zone_type}{f.site_nom ? `, ${f.site_nom}` : ''})</span></p>
                    <p>{f.presents} camion(s) présent(s){f.presents_sans_position_recente ? `, dont ${f.presents_sans_position_recente} sans position récente` : ''}
                      {f.presents > 0 && <> · attente max {formaterDureeCycle(f.attente_max_s)}</>}</p>
                    <p className="text-xs text-texte-3">Capacité : {f.capacite === null ? 'inconnue' : `${f.capacite} ${f.unite_capacite ?? ''}`}{f.saturation_pct !== null ? ` · occupation ${f.saturation_pct} %` : ''}
                      {' · '}fiabilité : {f.camions_suivis_site}/{f.camions_actifs_site} camions actifs suivis par GPS</p>
                    {f.camions && f.camions.length > 0 && <p className="text-xs text-texte-3">{f.camions.map((c) => c.immatriculation).join(', ')}</p>}
                  </li>
                ))}
              </ul>
            )}
            <Provenance source="files_attente : entrées et sorties de zones observées (indice GPS, positions qualifiées)" heure={files[0] ? new Date(files[0].calcule_le) : null} />
          </Panneau>
        </div>
      </div>

      <div className="grid grid-cols-1 gap-4 xl:grid-cols-3">
        <Panneau titre={`Rotations en cours (${enCours.length})`}>
          {enCours.length === 0 ? <SansDonnees message="Aucune rotation en cours" /> : (
            <ul className="space-y-1 text-sm">
              {enCours.map((x) => (
                <li key={x.vehicle_id}><a className="text-info-texte underline" href={routeDetail('trips', x.trip_id!)}>{x.trip_reference}</a> · {x.immatriculation} · {x.trip_etat}
                  <span className="text-xs text-texte-3"> · GPS {x.gps_communication}</span></li>
              ))}
            </ul>
          )}
          <Provenance source="v_etats_flotte (voyages, état déclaré)" heure={luLe} />
        </Panneau>

        <Panneau titre="Camions et engins">
          {liste.length === 0 ? <SansDonnees /> : (
            <ul className="space-y-1 text-sm">
              <li>Camions : {camions.length} · en mouvement {camions.filter((x) => x.deplacement === 'mouvement').length} · immobilisés {camions.filter((x) => x.etat_operationnel === 'immobilise').length} · bloqués HSE {camions.filter((x) => x.etat_operationnel === 'bloque_hse').length} · disponibles {camions.filter((x) => x.etat_operationnel === 'disponible').length}</li>
              <li>Sans position qualifiée récente : {liste.filter((x) => x.deplacement === 'inconnu').length}</li>
              {engins.map((x) => (
                <li key={x.vehicle_id} className="text-xs">{x.immatriculation} ({vehicules.get(x.vehicle_id)?.vehicle_type === 'excavator' ? 'pelle' : 'chargeuse'}) · {libelleEtatOperationnel(x.etat_operationnel)}{x.etat_motif ? ` (${libelleMotifEtat(x.etat_motif)})` : ''}
                  {' · '}capacité {vehicules.get(x.vehicle_id)?.capacity_tonnes ? `${vehicules.get(x.vehicle_id)!.capacity_tonnes} t` : 'inconnue'}</li>
              ))}
              {engins.length === 0 && <li className="text-xs text-texte-3">Aucune chargeuse ni pelle enregistrée dans la flotte.</li>}
            </ul>
          )}
          <Provenance source="v_etats_flotte (déplacement sur positions qualifiées ; état opérationnel calculé par le serveur, D-277) ; vehicles (type, capacité saisie)" heure={luLe} />
        </Panneau>

        <Panneau titre={`Alertes et dossiers ouverts (${dossiers.length})`}>
          {dossiers.length === 0 ? <SansDonnees message="Aucun dossier ouvert" /> : (
            <ul className="space-y-1 text-sm">
              {dossiers.slice(0, 15).map((d) => (
                <li key={d.id}><Puce teinte={PRIORITE[d.priorite] ?? 'gris'}>{d.priorite}</Puce> {d.numero} · {d.titre}{d.immatriculation ? ` · ${d.immatriculation}` : ''}
                  {d.delai_depasse && <span className="text-xs text-danger-texte"> · délai dépassé</span>}</li>
              ))}
            </ul>
          )}
          <Provenance source="v_file_controle (centre de contrôle, D-160)" heure={luLe} />
        </Panneau>
      </div>

      <Panneau titre="Points de chargement, attentes et destinations">
        {ouvrages.length === 0 ? <SansDonnees detail="Aucun point de chargement, zone d'attente ni dépôt saisi : à créer dans Sites ou Géorepérage." /> : (
          <ul className="grid grid-cols-1 gap-1 text-sm md:grid-cols-2">
            {ouvrages.map((z) => (
              <li key={z.id}>{z.code} · {z.libelle} <span className="text-xs text-texte-3">({z.type}, {z.statut}) · capacité {z.capacite === null ? 'inconnue' : `${z.capacite} ${z.unite_capacite ?? ''}`}{z.geometrie ? '' : ' · non localisé'}</span></li>
            ))}
          </ul>
        )}
        <Provenance source="v_zones_site (saisie administrateur ou exploitation)" heure={luLe} />
      </Panneau>
    </div>
  );
};
