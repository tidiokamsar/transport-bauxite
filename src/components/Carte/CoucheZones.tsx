import type { ComponentProps } from 'react';
import { GeoJSON, Tooltip } from 'react-leaflet';
import { COULEURS_TYPES, LIBELLES_TYPES_ZONE, type Geometrie } from './carte';

// Couche des objets du referentiel geographique unique (D-158) : zones
// (polygones), routes et troncons (lignes), ouvrages localises. A placer en
// enfant de CarteCommune. Une zone suspendue est en pointilles ; une zone
// sous alerte a un contour epais.

type DonneesGeoJSON = ComponentProps<typeof GeoJSON>['data'];

export interface ZoneCarte {
  id: string;
  code: string;
  libelle: string;
  type: string;
  categorie: string;
  statut: string;
  couleur: string | null;
  geometrie: Geometrie | null;
  alerte_entree: boolean;
  alerte_sortie: boolean;
  modifie_le?: string | null;
}

export const CoucheZones = ({ zones, selection = null, onSelection }: {
  zones: ZoneCarte[];
  selection?: string | null;
  onSelection?: (id: string) => void;
}) => (
  <>
    {zones.filter((z) => z.geometrie).map((z) => {
      const couleur = z.couleur ?? COULEURS_TYPES[z.type] ?? '#57534e';
      const choisie = z.id === selection;
      return (
        <GeoJSON key={`${z.id}-${z.modifie_le ?? ''}-${choisie ? 's' : ''}`} data={z.geometrie as unknown as DonneesGeoJSON}
          style={{
            color: couleur, weight: choisie ? 5 : z.alerte_entree || z.alerte_sortie ? 3 : 2,
            fillOpacity: z.categorie === 'voie' ? 0 : choisie ? 0.3 : 0.15, dashArray: z.statut === 'en_service' ? undefined : '6 6',
          }}
          eventHandlers={{ click: () => onSelection?.(z.id) }}>
          <Tooltip sticky>{z.code} · {z.libelle} ({LIBELLES_TYPES_ZONE[z.type] ?? z.type}{z.statut !== 'en_service' ? `, ${z.statut}` : ''})</Tooltip>
        </GeoJSON>
      );
    })}
  </>
);
