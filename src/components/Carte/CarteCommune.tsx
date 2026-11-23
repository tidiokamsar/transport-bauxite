import { useEffect, useMemo, type ReactNode } from 'react';
import L from 'leaflet';
import { MapContainer, Marker, TileLayer, Tooltip, useMap } from 'react-leaflet';
import { useSite } from '../../contexts/SiteContext';
import { ControlePlans } from './ControlePlans';
import { CENTRE_REFERENCE, TUILES_OSM, attributionTuiles, ZOOM_REFERENCE, formaterAge, type CouleursCarte, type PositionCamion } from './carte';

// Carte commune (D-156, CDC 7.1 et 7.3) : un marqueur de camion par
// position, oriente par le cap quand il est fourni (sans cap : pas de
// fleche, jamais un cap a 0 invente), colore par l'etat GPS. Reutilisee
// par Suivi GPS, Intelligence flotte, Historique des trajets, Georeperage et
// Sites (D-158) : les couches supplementaires (zones, trace) passent en
// enfants ; `cadrage` remplace les positions pour le cadrage initial.
// Aucune position n'est interpolee ni deplacee. Un plan de site valide peut
// etre superpose (D-206, ControlePlans), jamais par defaut ; seuls les plans
// du site de travail sont proposes (D-209 proposee), avec en option les
// zones et pistes en vigueur (`zonesValidees`).


const icone = (couleur: string, cap: number | null, selection: boolean, contour: string) => {
  const fleche = cap === null ? '' : `<path d="M16 1 L21 9 L11 9 Z" fill="${couleur}" stroke="#ffffff" stroke-width="1"/>`;
  const taille = selection ? 38 : 32;
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${taille}" height="${taille}" viewBox="0 0 32 32">
    <g transform="rotate(${cap ?? 0} 16 16)">${fleche}
      <rect x="10" y="9" width="12" height="20" rx="2" fill="${couleur}" stroke="${selection ? contour : '#ffffff'}" stroke-width="${selection ? 3 : 1.5}"/>
      <rect x="11.5" y="10.5" width="9" height="5" rx="1" fill="#ffffff" fill-opacity="0.85"/>
    </g></svg>`;
  return L.divIcon({ html: svg, className: 'sigtb-camion', iconSize: [taille, taille], iconAnchor: [taille / 2, taille / 2] });
};

const Cadrer = ({ points, cle, selection }: { points: [number, number][]; cle: string; selection: [number, number] | null }) => {
  const carte = useMap();
  useEffect(() => {
    if (points.length === 1) carte.setView(points[0], 13);
    else if (points.length > 1) carte.fitBounds(points, { padding: [30, 30] });
    // Recadrage seulement quand l'ensemble cadre change, pas a chaque rafraichissement.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [carte, cle]);
  useEffect(() => {
    if (selection) carte.panTo(selection);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [carte, selection?.[0], selection?.[1]]);
  return null;
};

export interface CarteCommuneProps {
  positions: PositionCamion[];
  couleurs: CouleursCarte;
  tuilesUrl?: string;
  selection?: string | null;
  onSelection?: (vehicleId: string) => void;
  className?: string;
  /** Points [lat, lng] a cadrer a la place des positions (zones, trace). */
  cadrage?: [number, number][];
  /** Point a centrer (curseur temporel, zone choisie). */
  centre?: [number, number] | null;
  /** Choix d'un plan de site valide en surimpression (D-206) ; false pour le masquer (ecran de calage). */
  plans?: boolean;
  /** Site des plans proposes ; par defaut le site de travail choisi (null : tous les plans lisibles). */
  sitePlans?: string | null;
  /** Propose aussi les zones et pistes en vigueur en couche optionnelle (ecrans qui ne les dessinent pas deja). */
  zonesValidees?: boolean;
  children?: ReactNode;
}

export const CarteCommune = ({
  positions, couleurs, tuilesUrl = TUILES_OSM, selection = null, onSelection, className = '', cadrage, centre = null, plans = true, sitePlans, zonesValidees = false, children,
}: CarteCommuneProps) => {
  const { siteId } = useSite();
  const marqueurs = useMemo(() => positions.map((p) => ({
    p,
    icone: icone(couleurs[p.etat_gps] ?? couleurs.non_qualifiee, p.cap_deg, p.vehicle_id === selection, couleurs.selection),
  })), [positions, couleurs, selection]);
  const points = cadrage ?? positions.map((p) => [p.latitude, p.longitude] as [number, number]);
  const cle = cadrage ? points.map((p) => p.join(':')).join(',') : positions.map((p) => p.vehicle_id).join(',');
  const choisi = positions.find((p) => p.vehicle_id === selection);
  const viser = centre ?? (choisi ? [choisi.latitude, choisi.longitude] as [number, number] : null);
  return (
    <MapContainer center={CENTRE_REFERENCE} zoom={ZOOM_REFERENCE} scrollWheelZoom className={`h-full w-full rounded-xl ${className}`} attributionControl>
      <TileLayer attribution={attributionTuiles(tuilesUrl)} url={tuilesUrl} />
      {plans && <ControlePlans site={sitePlans === undefined ? siteId : sitePlans} zones={zonesValidees} />}
      {children}
      {marqueurs.map(({ p, icone: i }) => (
        <Marker key={p.vehicle_id} position={[p.latitude, p.longitude]} icon={i} zIndexOffset={p.vehicle_id === selection ? 1000 : 0}
          eventHandlers={{ click: () => onSelection?.(p.vehicle_id) }}>
          <Tooltip>{p.immatriculation} · {formaterAge(p.age_s)}</Tooltip>
        </Marker>
      ))}
      <Cadrer points={points} cle={cle} selection={viser} />
    </MapContainer>
  );
};
