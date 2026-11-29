import { useEffect, useRef, useState } from 'react';
import L from 'leaflet';
import { useAuth } from '../../contexts/AuthContext';
import { formaterErreur } from './calage';
import { CoucheZones } from './CoucheZones';
import { CouchePlanSite } from './CouchePlan';
import { lireImagePlan } from './imagePlan';
import {
  chargerPreferences, choixDuPlan, dateCourte, enregistrerPreferences, modifierChoix,
  type PlanAffichable, type PreferencesPlans,
} from './plansCarte';
import { usePlansCarte, type DonneesPlansCarte } from './usePlansCarte';
import { TexteErreur } from '../ui/Etats';

// Surimpression des plans de site valides (D-206, D-209 proposee), a placer
// en enfant d'une carte Leaflet (CarteCommune, CarteFlotte du Dispatch).
// Un interrupteur et un curseur d'opacite par plan ; choix memorises par
// utilisateur dans le navigateur (jamais en base). Aucun plan n'est affiche
// par defaut. Sans plan lisible : rien n'est affiche. Erreur de lecture :
// message dans le cadre, la carte reste utilisable.

const stockage = (): Storage | null => {
  try {
    return window.localStorage;
  } catch {
    return null;
  }
};

/** Image d'un plan visible : chargee depuis le bucket prive (RLS), posee par la couche affine. */
const PlanVisible = ({ plan, opacite, onEtat }: {
  plan: PlanAffichable; opacite: number; onEtat: (id: string, etat: string) => void;
}) => {
  const [url, setUrl] = useState<string | null>(null);
  useEffect(() => {
    let annule = false;
    let adresse: string | null = null;
    onEtat(plan.id, 'chargement');
    lireImagePlan(plan.chemin)
      .then((u) => {
        adresse = u;
        if (annule) URL.revokeObjectURL(u);
        else { setUrl(u); onEtat(plan.id, ''); }
      })
      .catch((e: Error) => { if (!annule) onEtat(plan.id, e.message); });
    return () => { annule = true; if (adresse) URL.revokeObjectURL(adresse); };
    // onEtat est stable (setState fonctionnel du parent).
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [plan.id, plan.chemin]);
  if (!url) return null;
  return <CouchePlanSite url={url} transformation={plan.affine} largeur={plan.largeur} hauteur={plan.hauteur} opacite={opacite} />;
};

export interface ControlePlansProps {
  /** Site courant : seuls ses plans sont proposes ; null = tous les plans lisibles. */
  site: string | null;
  /** Propose aussi les zones et pistes en vigueur du site (couche optionnelle). */
  zones?: boolean;
  /** Donnees deja lues par l'ecran (evite une seconde lecture). */
  donnees?: DonneesPlansCarte;
}

export const ControlePlans = ({ site, zones: avecZones = false, donnees }: ControlePlansProps) => {
  const { user } = useAuth();
  const utilisateur = user?.id ?? null;
  const lues = usePlansCarte(site, { actif: !donnees, zones: avecZones });
  const { plans, zones, erreur } = donnees ?? lues;
  const [prefs, setPrefs] = useState<PreferencesPlans>(() => chargerPreferences(stockage(), utilisateur));
  const [etats, setEtats] = useState<Record<string, string>>({});
  const [ouvert, setOuvert] = useState(false);
  const boite = useRef<HTMLDivElement>(null);

  useEffect(() => { setPrefs(chargerPreferences(stockage(), utilisateur)); }, [utilisateur]);

  const zonesProposees = avecZones ? zones : [];
  const visible = plans.length > 0 || zonesProposees.length > 0 || Boolean(erreur);
  useEffect(() => {
    if (boite.current) {
      L.DomEvent.disableClickPropagation(boite.current);
      L.DomEvent.disableScrollPropagation(boite.current);
    }
  }, [visible]);

  if (!visible) return null;

  const maj = (p: PreferencesPlans) => {
    setPrefs(p);
    enregistrerPreferences(stockage(), utilisateur, p);
  };
  const onEtat = (id: string, etat: string) => setEtats((x) => (x[id] === etat ? x : { ...x, [id]: etat }));
  const affiches = plans.filter((p) => choixDuPlan(prefs, p).visible);

  return (
    <>
      {affiches.map((p) => <PlanVisible key={p.id} plan={p} opacite={choixDuPlan(prefs, p).opacite} onEtat={onEtat} />)}
      {avecZones && prefs.zones && zonesProposees.length > 0 && <CoucheZones zones={zonesProposees} />}
      <div ref={boite} role="region" aria-label="Plans de site"
        className="absolute right-2 top-2 z-[1000] max-h-[calc(100%-1rem)] w-64 overflow-y-auto rounded-lg border border-bordure bg-surface/95 p-2 text-xs shadow-carte">
        <button type="button" aria-expanded={ouvert} onClick={() => setOuvert((o) => !o)}
          className="flex w-full items-center justify-between font-semibold text-texte">
          <span>Plans de site{plans.length > 0 ? ` (${plans.length})` : ''}</span>
          <span aria-hidden="true">{ouvert ? '−' : '+'}</span>
        </button>
        {erreur && <p role="alert" className="mt-1 text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
        {ouvert && (
          <div className="mt-1 space-y-2">
            {plans.length === 0 && !erreur && <p className="text-texte-3">Aucun plan validé pour ce site.</p>}
            {plans.map((p) => {
              const c = choixDuPlan(prefs, p);
              return (
                <div key={p.id}>
                  <label className="flex items-center gap-1">
                    <input type="checkbox" checked={c.visible} aria-label={`Afficher le plan ${p.nom}`}
                      onChange={(e) => maj(modifierChoix(prefs, p, { visible: e.target.checked }))} />
                    <span className="truncate">{p.nom}{site ? '' : ` (${p.site_nom})`}</span>
                  </label>
                  {c.visible && (
                    <label className="mt-0.5 block text-texte-2">Opacité {Math.round(c.opacite * 100)} %
                      <input aria-label={`Opacité du plan ${p.nom}`} type="range" min={0.1} max={1} step={0.05} value={c.opacite}
                        onChange={(e) => maj(modifierChoix(prefs, p, { opacite: Number(e.target.value) }))} className="w-full" />
                    </label>
                  )}
                </div>
              );
            })}
            {avecZones && zonesProposees.length > 0 && (
              <label className="flex items-center gap-1 border-t border-bordure pt-1">
                <input type="checkbox" checked={prefs.zones} aria-label="Afficher les zones et pistes validées"
                  onChange={(e) => maj({ ...prefs, zones: e.target.checked })} />
                <span>Zones et pistes validées ({zonesProposees.length})</span>
              </label>
            )}
          </div>
        )}
        {affiches.length > 0 && (
          <div className="mt-2 space-y-1 border-t border-bordure pt-1" aria-label="Légende des plans">
            {affiches.map((p) => (
              <p key={p.id} className="text-texte-2">
                <span className="font-semibold text-texte">{p.nom}</span> : {p.source_document} ; plan du {dateCourte(p.date_document)} ;
                calé le {dateCourte(p.cale_le)} ; erreur de calage max {formaterErreur(p.erreur_max_m === null ? null : Number(p.erreur_max_m))}.
                {etats[p.id] === 'chargement' && <span role="status"> Chargement de l’image…</span>}
                {etats[p.id] && etats[p.id] !== 'chargement' && <span role="alert" className="block text-danger-texte">{etats[p.id]}</span>}
              </p>
            ))}
            <p className="text-attention-texte">Image recalée : position indicative, ne remplace ni un relevé ni le GPS.</p>
          </div>
        )}
      </div>
    </>
  );
};
