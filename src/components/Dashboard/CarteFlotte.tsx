import { useEffect } from 'react';
import { CircleMarker, MapContainer, TileLayer, Tooltip, useMap } from 'react-leaflet';
import { ControlePlans } from '../Carte/ControlePlans';
import type { DonneesPlansCarte } from '../Carte/usePlansCarte';
import { CENTRE_REFERENCE, ZOOM_REFERENCE, attributionTuiles, urlTuiles } from '../Carte/carte';

// Carte de la flotte : positions de v_dernieres_positions (D-156). Une position
// ancienne est grisee et annoncee comme telle, jamais presentee comme en
// direct (CDC 15). Sans position, la carte reste centree sur la zone
// d'exploitation de reference. Fond de carte : meme reglage que les autres cartes.
// `plans` : plans de site valides du site en surimpression, avec les zones et
// pistes en vigueur en option (D-209 proposee, carte du Dispatch).


export interface PositionAffichee {
  vehiculeId: string;
  immatriculation: string;
  latitude: number;
  longitude: number;
  horodatage: string;
  vitesse: number | null;
  ancienne?: boolean;
  couleur: string;
}

const Cadrer = ({ positions }: { positions: PositionAffichee[] }) => {
  const carte = useMap();
  useEffect(() => {
    if (positions.length === 1) carte.setView([positions[0].latitude, positions[0].longitude], 12);
    else if (positions.length > 1) {
      carte.fitBounds(positions.map((p) => [p.latitude, p.longitude] as [number, number]), { padding: [30, 30] });
    }
  }, [carte, positions]);
  return null;
};

export const CarteFlotte = ({ positions, plans }: {
  positions: PositionAffichee[];
  plans?: { site: string | null; donnees?: DonneesPlansCarte };
}) => (
  <MapContainer center={CENTRE_REFERENCE} zoom={ZOOM_REFERENCE} scrollWheelZoom={false} className="h-full w-full rounded-xl" attributionControl>
    <TileLayer
      attribution={attributionTuiles(urlTuiles(null, import.meta.env.VITE_CARTE_TUILES_URL as string | undefined))}
      url={urlTuiles(null, import.meta.env.VITE_CARTE_TUILES_URL as string | undefined)}
    />
    {positions.map((p) => (
      <CircleMarker
        key={p.vehiculeId}
        center={[p.latitude, p.longitude]}
        radius={9}
        pathOptions={{ color: '#ffffff', weight: 2, fillColor: p.couleur, fillOpacity: 1 }}
      >
        <Tooltip>
          {p.immatriculation} · {p.ancienne ? 'position ancienne, ' : ''}{new Date(p.horodatage).toDateString() === new Date().toDateString()
            ? new Date(p.horodatage).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })
            : new Date(p.horodatage).toLocaleString('fr-FR', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' })}
          {p.vitesse !== null && !p.ancienne ? ` · ${p.vitesse} km/h` : ''}
        </Tooltip>
      </CircleMarker>
    ))}
    {plans && <ControlePlans site={plans.site} donnees={plans.donnees} zones />}
    <Cadrer positions={positions} />
  </MapContainer>
);
