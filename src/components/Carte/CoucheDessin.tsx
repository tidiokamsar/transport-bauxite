import { useMemo } from 'react';
import L from 'leaflet';
import { CircleMarker, Marker, Polygon, Polyline, Tooltip, useMapEvents } from 'react-leaflet';
import type { ActionDessin, Sommet } from './dessin';

// Outil de dessin (D-206 proposee), enfant de CarteCommune : un clic sur la
// carte pose un sommet ; un sommet se deplace en le faisant glisser et se
// retire par clic droit ; un clic sur un point milieu insere un sommet. Les
// gestes passent par reduireDessin (annulation, retablissement). Rien n'est
// ecrit ici : la forme est enregistree par les fonctions serveur du
// referentiel geographique.

const iconeSommet = (premier: boolean) => L.divIcon({
  className: 'sigtb-sommet',
  html: `<div style="width:12px;height:12px;border-radius:2px;background:${premier ? '#ad4212' : '#ffffff'};border:2px solid #ad4212;"></div>`,
  iconSize: [12, 12],
  iconAnchor: [6, 6],
});

const Clics = ({ onAction }: { onAction: (a: ActionDessin) => void }) => {
  useMapEvents({ click: (e) => onAction({ type: 'ajouter', sommet: [e.latlng.lat, e.latlng.lng] }) });
  return null;
};

export const CoucheDessin = ({ sommets, nature, actif, onAction }: {
  sommets: Sommet[];
  nature: 'polygone' | 'ligne';
  actif: boolean;
  onAction: (a: ActionDessin) => void;
}) => {
  const icones = useMemo(() => [iconeSommet(true), iconeSommet(false)], []);
  const milieux = useMemo(() => {
    const paires = sommets.slice(1).map((s, i) => [sommets[i], s, i + 1] as const);
    if (nature === 'polygone' && sommets.length > 2) paires.push([sommets[sommets.length - 1], sommets[0], sommets.length] as const);
    return paires.map(([a, b, index]) => ({ index, point: [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2] as Sommet }));
  }, [sommets, nature]);
  return (
    <>
      {actif && <Clics onAction={onAction} />}
      {nature === 'polygone' && sommets.length > 2
        ? <Polygon positions={sommets} pathOptions={{ color: '#ad4212', weight: 2, dashArray: '4 4', fillOpacity: 0.15 }} interactive={false} />
        : sommets.length > 1 && <Polyline positions={sommets} pathOptions={{ color: '#ad4212', weight: 3, dashArray: '4 4' }} interactive={false} />}
      {actif && milieux.map((m) => (
        <CircleMarker key={`m-${m.index}`} center={m.point} radius={4} pathOptions={{ color: '#ad4212', weight: 1, fillColor: '#ffffff', fillOpacity: 0.9 }}
          eventHandlers={{ click: (e) => { L.DomEvent.stopPropagation(e); onAction({ type: 'inserer', index: m.index, sommet: m.point }); } }}>
          <Tooltip>Insérer un sommet</Tooltip>
        </CircleMarker>
      ))}
      {sommets.map((s, i) => (
        <Marker key={`s-${i}-${s[0]}-${s[1]}`} position={s} icon={icones[i === 0 ? 0 : 1]} draggable={actif} keyboard={false}
          eventHandlers={{
            dragend: (e) => { const p = (e.target as L.Marker).getLatLng(); onAction({ type: 'deplacer', index: i, sommet: [p.lat, p.lng] }); },
            contextmenu: (e) => { L.DomEvent.stopPropagation(e); e.originalEvent.preventDefault(); if (actif) onAction({ type: 'retirer', index: i }); },
            click: (e) => { L.DomEvent.stopPropagation(e); },
          }}>
          <Tooltip>Sommet {i + 1}{actif ? ' : glisser pour déplacer, clic droit pour retirer' : ''}</Tooltip>
        </Marker>
      ))}
    </>
  );
};
