import { useEffect, useRef, useState } from 'react';
import L from 'leaflet';
import { useMap } from 'react-leaflet';
import { supabase } from '../../lib/supabase';
import { formaterErreur, lireAffine, matriceCss, type Affine } from './calage';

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

export interface PlanCarte {
  id: string;
  nom: string;
  site_nom: string;
  chemin: string | null;
  largeur_px: number | null;
  hauteur_px: number | null;
  transformation: unknown;
  opacite_defaut: number;
  erreur_max_m: number | null;
  date_document: string | null;
  source_document: string;
}

/** Image privee du bucket `pieces` en adresse locale (lecture soumise a la RLS du plan). */
export const lireImagePlan = async (chemin: string): Promise<string> => {
  const { data, error } = await supabase.storage.from('pieces').download(chemin);
  if (error || !data) throw new Error(`Image du plan illisible : ${error?.message ?? 'fichier absent'}`);
  return URL.createObjectURL(data);
};

/**
 * Choix d'un plan valide et de son opacite, place dans la carte (en haut a
 * droite). Ne s'affiche que si au moins un plan valide est lisible ; aucun
 * plan n'est affiche par defaut.
 */
export const ControlePlans = () => {
  const boite = useRef<HTMLDivElement>(null);
  const [plans, setPlans] = useState<PlanCarte[]>([]);
  const [choix, setChoix] = useState('');
  const [opacite, setOpacite] = useState(0.6);
  const [url, setUrl] = useState<string | null>(null);
  const [erreur, setErreur] = useState('');

  useEffect(() => {
    let actif = true;
    supabase.from('v_plans_site')
      .select('id, nom, site_nom, chemin, largeur_px, hauteur_px, transformation, opacite_defaut, erreur_max_m, date_document, source_document')
      .eq('statut', 'valide').order('nom')
      .then(({ data }) => { if (actif) setPlans(((data ?? []) as PlanCarte[]).filter((p) => p.chemin && lireAffine(p.transformation))); });
    return () => { actif = false; };
  }, []);

  useEffect(() => {
    if (boite.current) {
      L.DomEvent.disableClickPropagation(boite.current);
      L.DomEvent.disableScrollPropagation(boite.current);
    }
  }, [plans.length]);

  const plan = plans.find((p) => p.id === choix) ?? null;
  useEffect(() => {
    let annule = false;
    let adresse: string | null = null;
    setUrl(null); setErreur('');
    if (plan?.chemin) {
      lireImagePlan(plan.chemin)
        .then((u) => { adresse = u; if (annule) URL.revokeObjectURL(u); else setUrl(u); })
        .catch((e: Error) => { if (!annule) setErreur(e.message); });
    }
    return () => { annule = true; if (adresse) URL.revokeObjectURL(adresse); };
  }, [plan?.chemin]);

  if (!plans.length) return null;
  const t = plan ? lireAffine(plan.transformation) : null;
  return (
    <>
      {plan && t && url && plan.largeur_px && plan.hauteur_px && (
        <CouchePlanSite url={url} transformation={t} largeur={plan.largeur_px} hauteur={plan.hauteur_px} opacite={opacite} />
      )}
      <div ref={boite} className="absolute right-2 top-2 z-[1000] w-56 rounded-lg border border-bordure bg-surface/95 p-2 text-xs shadow-carte">
        <label className="block font-semibold text-texte">Plan de site
          <select aria-label="Plan de site affiché" value={choix} className="mt-1 w-full rounded border border-bordure px-1 py-1 font-normal"
            onChange={(e) => {
              setChoix(e.target.value);
              const p = plans.find((x) => x.id === e.target.value);
              if (p) setOpacite(Number(p.opacite_defaut));
            }}>
            <option value="">Aucun</option>
            {plans.map((p) => <option key={p.id} value={p.id}>{p.nom} ({p.site_nom})</option>)}
          </select>
        </label>
        {plan && (
          <>
            <label className="mt-2 block">Opacité {Math.round(opacite * 100)} %
              <input aria-label="Opacité du plan" type="range" min={0.1} max={1} step={0.05} value={opacite}
                onChange={(e) => setOpacite(Number(e.target.value))} className="w-full" />
            </label>
            <p className="mt-1 text-texte-2">Calage : erreur max {formaterErreur(plan.erreur_max_m)}. {plan.source_document}{plan.date_document ? `, ${new Date(plan.date_document).toLocaleDateString('fr-FR')}` : ''}.</p>
            {!url && !erreur && <p role="status">Chargement de l’image…</p>}
            {erreur && <p role="alert" className="text-danger-texte">{erreur}</p>}
          </>
        )}
      </div>
    </>
  );
};
