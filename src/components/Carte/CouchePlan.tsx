import { useEffect, useRef } from 'react';
import L from 'leaflet';
import { useMap } from 'react-leaflet';
import { matriceCss, type Affine } from './calage';

// Couche Leaflet maison (D-206 proposee) : une image de plan posee sur la
// carte par la transformation affine du calage, en matrice CSS (aucune
// extension Leaflet tierce). L'image est dans un volet propre, sous les
// zones et les marqueurs, et ne capte pas les clics. Pendant l'animation de
// zoom elle est masquee (leaflet-zoom-hide) puis replacee.

const VOLET = 'sigtb-plans';

export class CalquePlanAffine extends L.Layer {
  private img: HTMLImageElement | null = null;

  constructor(private url: string, private t: Affine, private largeur: number, private hauteur: number, private opacite: number) {
    super();
  }

  onAdd(map: L.Map): this {
    const volet = map.getPane(VOLET) ?? map.createPane(VOLET);
    volet.style.zIndex = '350';
    volet.style.pointerEvents = 'none';
    const img = L.DomUtil.create('img', 'leaflet-zoom-hide sigtb-plan-site', volet) as HTMLImageElement;
    img.alt = '';
    img.draggable = false;
    Object.assign(img.style, {
      position: 'absolute', left: '0', top: '0', width: `${this.largeur}px`, height: `${this.hauteur}px`,
      maxWidth: 'none', maxHeight: 'none', transformOrigin: '0 0', opacity: String(this.opacite), pointerEvents: 'none',
    });
    img.src = this.url;
    this.img = img;
    this.placer();
    return this;
  }

  onRemove(): this {
    this.img?.remove();
    this.img = null;
    return this;
  }

  getEvents() {
    return { zoomend: this.placer, viewreset: this.placer, resize: this.placer };
  }

  setOpacite(o: number) {
    this.opacite = o;
    if (this.img) this.img.style.opacity = String(o);
  }

  private placer = () => {
    if (!this.img || !this._map) return;
    const carte = this._map;
    const m = matriceCss(this.t, this.largeur, this.hauteur, (lat, lng) => carte.latLngToLayerPoint([lat, lng]));
    this.img.style.transform = `matrix(${m.join(',')})`;
  };
}

/** Composant React (enfant de CarteCommune) : pose et retire le calque. */
export const CouchePlanSite = ({ url, transformation, largeur, hauteur, opacite }: {
  url: string; transformation: Affine; largeur: number; hauteur: number; opacite: number;
}) => {
  const carte = useMap();
  const calque = useRef<CalquePlanAffine | null>(null);
  useEffect(() => {
    const c = new CalquePlanAffine(url, transformation, largeur, hauteur, opacite);
    c.addTo(carte);
    calque.current = c;
    return () => { c.remove(); calque.current = null; };
    // L'opacite change sans recreer le calque (effet suivant).
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [carte, url, transformation, largeur, hauteur]);
  useEffect(() => { calque.current?.setOpacite(opacite); }, [opacite]);
  return null;
};
