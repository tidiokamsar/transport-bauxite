import { useCallback, useEffect, useMemo, useState, type ChangeEvent } from 'react';
import { CircleMarker, Popup } from 'react-leaflet';
import { RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { CarteCommune } from '../Carte/CarteCommune';
import { COULEURS_DEFAUT, formaterAge, formaterHeure } from '../Carte/carte';
import { EnTetePage } from '../ui/EnTetePage';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { routeDetail } from '../ui/routeur';
import { AideEcran } from '../ui/AideEcran';
import {
  CATEGORIES, STATUTS_EVENEMENT, TYPES_CARTE, ageSecondes, aPosition, assemblerPoints, debutPeriode, defautsParCamion, filtrerPoints,
  libelleOrigine, type Categorie, type DefautCarte, type EvenementCarte, type FiltresCarte, type ImmobilisationCarte, type PointCarte,
} from './carteEvenements';

// Carte des evenements (D-242, lot M9), utilisable sur telephone : declarations
// terrain (pannes D-216, accidents, securite, pneus D-234, arrets D-231,
// demandes d'aide), immobilisations ouvertes et defauts ouverts (D-232) au
// camion. Lecture seule par les vues perimetre : v_evenements_operationnels
// (position masquee hors lecteurs D-151), v_carte_immobilisations (position a
// l'heure de la declaration, calculee par le serveur), defauts_vehicule (RLS).
// Aucune position n'est inventee, deplacee ni presentee comme actuelle.

export const VUE_CARTE_EVENEMENTS = 'carte-evenements';
const LIMITE = 1000;
const CHAMP = 'rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm';
const PERIODES = [{ h: 24, l: '24 dernières heures' }, { h: 72, l: '3 derniers jours' }, { h: 168, l: '7 derniers jours' }, { h: 720, l: '30 derniers jours' }];
const COLONNES_EV = 'id, type, type_libelle, statut, vehicle_id, immatriculation, site_id, site_nom, description, latitude, longitude, precision_m, position_capture_le, position_fournie, capture_le, recu_le, objet_type, objet_id';

const lienPoint = (p: PointCarte) => routeDetail(p.nature === 'immobilisation' ? 'immobilisations' : 'evenements-terrain', p.id);
const teinteStatut = (s: string) => (s === 'a_qualifier' ? 'orange' : s === 'qualifie' || s === 'rattache' ? 'vert' : s === 'ouverte' ? 'rouge' : 'gris') as 'orange' | 'vert' | 'rouge' | 'gris';

const Details = ({ p, defauts, maintenant }: { p: PointCarte; defauts: DefautCarte[]; maintenant: Date }) => (
  <div className="space-y-1 text-sm">
    <p className="font-semibold">{p.libelle}</p>
    <p>{p.immatriculation ?? 'Camion non identifié'}{p.site_nom ? ` · ${p.site_nom}` : ''}</p>
    <p><Puce teinte={teinteStatut(p.statut)}>{STATUTS_EVENEMENT[p.statut] ?? p.statut}</Puce></p>
    <p className="text-xs text-texte-3">Déclaré le {formaterHeure(p.fait_le)}</p>
    {aPosition(p) && (
      <p className="text-xs text-texte-3">
        {libelleOrigine(p)} : capturée le {formaterHeure(p.position_capture_le)} ({formaterAge(ageSecondes(p.position_capture_le, maintenant))})
        {p.precision_m !== null ? `, précision ${Number(p.precision_m).toFixed(0)} m` : ', précision non fournie'}.
      </p>
    )}
    {defauts.length > 0 && (
      <p className="text-xs">{defauts.length} défaut{defauts.length > 1 ? 's' : ''} ouvert{defauts.length > 1 ? 's' : ''} sur ce camion
        {defauts.some((d) => d.bloquant) ? ' (dont bloquant)' : ''}</p>
    )}
    <a href={lienPoint(p)} className="font-semibold text-action-doux-texte underline">Ouvrir la fiche</a>
  </div>
);

export const CarteEvenementsView = () => {
  const [periode, setPeriode] = useState(72);
  const [filtres, setFiltres] = useState<FiltresCarte>({ categorie: '', statut: '', site: '', camion: '' });
  const [evenements, setEvenements] = useState<EvenementCarte[] | null>(null);
  const [immobilisations, setImmobilisations] = useState<ImmobilisationCarte[]>([]);
  const [defauts, setDefauts] = useState<DefautCarte[]>([]);
  const [erreurs, setErreurs] = useState<string[]>([]);
  const [tronque, setTronque] = useState(false);
  const [heure, setHeure] = useState<Date | null>(null);
  const [chargement, setChargement] = useState(false);

  const charger = useCallback(async () => {
    setChargement(true);
    const maintenant = new Date();
    const [e, i, d] = await Promise.all([
      supabase.from('v_evenements_operationnels').select(COLONNES_EV)
        .in('type', TYPES_CARTE).not('statut', 'in', '(rejete,doublon)').gte('capture_le', debutPeriode(periode, maintenant))
        .order('capture_le', { ascending: false }).limit(LIMITE),
      supabase.from('v_carte_immobilisations')
        .select('id, vehicle_id, immatriculation, site_id, site_nom, cause, description, statut, debut, declare_le, evenement_id, evenement_statut, position_source, latitude, longitude, precision_m, position_capture_le, position_qualite, position_masquee')
        .order('declare_le', { ascending: false }).limit(LIMITE),
      supabase.from('defauts_vehicule').select('id, vehicle_id, libelle, bloquant, dernier_constat_le, nb_constats, immobilisation_id, vehicles(registration)')
        .eq('statut', 'ouvert').order('dernier_constat_le', { ascending: false }).limit(LIMITE),
    ]);
    const err: string[] = [];
    if (e.error) err.push(`Événements terrain indisponibles : ${e.error.message}`);
    if (i.error) err.push(`Immobilisations indisponibles (droit maintenance requis) : ${i.error.message}`);
    if (d.error) err.push(`Défauts ouverts indisponibles : ${d.error.message}`);
    setErreurs(err);
    setEvenements((e.data ?? []) as EvenementCarte[]);
    setImmobilisations((i.data ?? []) as ImmobilisationCarte[]);
    setDefauts(((d.data ?? []) as unknown as (DefautCarte & { vehicles: { registration: string } | null })[])
      .map(({ vehicles, ...x }) => ({ ...x, immatriculation: vehicles?.registration ?? null })));
    setTronque((e.data?.length ?? 0) >= LIMITE);
    setHeure(maintenant);
    setChargement(false);
  }, [periode]);
  useEffect(() => { void charger(); }, [charger]);

  const maintenant = heure ?? new Date();
  const tous = useMemo(() => assemblerPoints(evenements ?? [], immobilisations), [evenements, immobilisations]);
  const points = useMemo(() => filtrerPoints(tous, filtres), [tous, filtres]);
  const places = points.filter(aPosition);
  const sansPosition = points.filter((p) => !aPosition(p));
  const parCamion = useMemo(() => defautsParCamion(defauts), [defauts]);
  const immats = useMemo(() => {
    const m = new Map<string, string>();
    for (const d of defauts) if (d.immatriculation) m.set(d.vehicle_id, d.immatriculation);
    for (const p of tous) if (p.vehicle_id && p.immatriculation) m.set(p.vehicle_id, p.immatriculation);
    return m;
  }, [tous, defauts]);
  const options = useMemo(() => ({
    sites: [...new Map(tous.filter((p) => p.site_id).map((p) => [p.site_id as string, p.site_nom ?? p.site_id as string])).entries()],
    camions: [...immats.entries()].sort((a, b) => a[1].localeCompare(b[1])),
    statuts: [...new Set(tous.map((p) => p.statut))],
  }), [tous, immats]);
  const defautsFiltres = [...parCamion.entries()].filter(([v]) => !filtres.camion || v === filtres.camion);
  const maj = (k: keyof FiltresCarte) => (ev: ChangeEvent<HTMLSelectElement>) => setFiltres({ ...filtres, [k]: ev.target.value });

  return (
    <div className="space-y-4">
      <EnTetePage titre="Carte des événements"
        sousTitre="Incidents déclarés, immobilisations ouvertes et défauts ouverts. Chaque point est placé à la position de l'heure de la déclaration, jamais en temps réel."
        aide={<AideEcran vue="carte-evenements" />}
        actions={<button type="button" onClick={() => void charger()} disabled={chargement} className={`${CHAMP} inline-flex items-center gap-2`}>
          <RefreshCw className={`h-4 w-4 ${chargement ? 'animate-spin' : ''}`} aria-hidden="true" /> Actualiser</button>} />

      <div className="grid grid-cols-2 gap-2 sm:flex sm:flex-wrap">
        <label className="text-xs text-texte-2">Période (déclarations)
          <select value={periode} onChange={(e) => setPeriode(Number(e.target.value))} className={`${CHAMP} mt-1 w-full`}>
            {PERIODES.map((p) => <option key={p.h} value={p.h}>{p.l}</option>)}
          </select></label>
        <label className="text-xs text-texte-2">Type
          <select value={filtres.categorie} onChange={maj('categorie')} className={`${CHAMP} mt-1 w-full`}>
            <option value="">Tous</option>
            {(Object.keys(CATEGORIES) as Categorie[]).map((c) => <option key={c} value={c}>{CATEGORIES[c].libelle}</option>)}
          </select></label>
        <label className="text-xs text-texte-2">Statut
          <select value={filtres.statut} onChange={maj('statut')} className={`${CHAMP} mt-1 w-full`}>
            <option value="">Tous</option>
            {options.statuts.map((s) => <option key={s} value={s}>{STATUTS_EVENEMENT[s] ?? s}</option>)}
          </select></label>
        <label className="text-xs text-texte-2">Site
          <select value={filtres.site} onChange={maj('site')} className={`${CHAMP} mt-1 w-full`}>
            <option value="">Tous</option>
            {options.sites.map(([id, nom]) => <option key={id} value={id}>{nom}</option>)}
          </select></label>
        <label className="col-span-2 text-xs text-texte-2 sm:col-span-1">Camion
          <select value={filtres.camion} onChange={maj('camion')} className={`${CHAMP} mt-1 w-full`}>
            <option value="">Tous</option>
            {options.camions.map(([id, imm]) => <option key={id} value={id}>{imm}</option>)}
          </select></label>
      </div>

      {erreurs.map((m) => <p key={m} role="alert" className="text-sm text-danger-texte">{m}</p>)}
      {tronque && <p className="text-sm text-attention-texte">Plus de {LIMITE} déclarations sur la période : seules les {LIMITE} plus récentes sont chargées. Réduisez la période.</p>}

      <ul className="flex flex-wrap gap-x-4 gap-y-1 text-xs text-texte-2" aria-label="Légende">
        {(Object.keys(CATEGORIES) as Categorie[]).map((c) => (
          <li key={c} className="flex items-center gap-1.5">
            <span className="inline-block h-3 w-3 rounded-full ring-1 ring-white" style={{ backgroundColor: CATEGORIES[c].couleur }} aria-hidden="true" />
            {CATEGORIES[c].libelle}
          </li>
        ))}
      </ul>

      <div className="h-[60vh] min-h-[320px]">
        <CarteCommune positions={[]} couleurs={COULEURS_DEFAUT} cadrage={places.map((p) => [p.latitude, p.longitude] as [number, number])}>
          {places.map((p) => (
            <CircleMarker key={p.cle} center={[p.latitude, p.longitude]} radius={p.nature === 'immobilisation' ? 10 : 8}
              pathOptions={{ color: '#ffffff', weight: 2, fillColor: CATEGORIES[p.categorie].couleur, fillOpacity: 0.9 }}>
              <Popup><Details p={p} defauts={p.vehicle_id ? parCamion.get(p.vehicle_id) ?? [] : []} maintenant={maintenant} /></Popup>
            </CircleMarker>
          ))}
        </CarteCommune>
      </div>
      <Provenance source={`v_evenements_operationnels, v_carte_immobilisations, defauts_vehicule ; ${places.length} point(s) placé(s), ${sansPosition.length} sans position ; positions à l'heure de la déclaration`} heure={heure} />

      <Panneau titre={`Sans position (${sansPosition.length})`}>
        {evenements === null ? <p className="text-sm text-texte-3">Chargement…</p> : sansPosition.length === 0 ? (
          <SansDonnees message="Aucun élément sans position" />
        ) : (
          <ul className="divide-y divide-bordure">
            {sansPosition.map((p) => (
              <li key={p.cle} className="flex flex-col gap-1 py-2 sm:flex-row sm:items-center sm:justify-between">
                <div className="min-w-0">
                  <a href={lienPoint(p)} className="font-semibold text-action-doux-texte underline">{p.libelle}</a>
                  <span className="ml-2 text-sm">{p.immatriculation ?? 'Camion non identifié'}</span>
                  <p className="text-xs text-texte-3">Déclaré le {formaterHeure(p.fait_le)} · {libelleOrigine(p)}</p>
                </div>
                <Puce teinte={teinteStatut(p.statut)}>{STATUTS_EVENEMENT[p.statut] ?? p.statut}</Puce>
              </li>
            ))}
          </ul>
        )}
      </Panneau>

      <Panneau titre={`Défauts ouverts par camion (${defauts.length})`}>
        <p className="mb-2 text-xs text-texte-3">Défauts du contrôle avant départ, rattachés au camion, sans position propre.</p>
        {defautsFiltres.length === 0 ? <SansDonnees message="Aucun défaut ouvert" /> : (
          <ul className="divide-y divide-bordure">
            {defautsFiltres.map(([v, liste]) => (
              <li key={v} className="py-2">
                <a href={routeDetail('vehicles', v)} className="font-semibold text-action-doux-texte underline">{immats.get(v) ?? 'Camion'}</a>
                <ul className="mt-1 space-y-0.5 text-sm">
                  {liste.map((d) => (
                    <li key={d.id}>{d.libelle}{d.bloquant ? ' (bloquant)' : ''} · constaté {d.nb_constats} fois, dernier le {formaterHeure(d.dernier_constat_le)}
                      {d.immobilisation_id && <> · <a href={routeDetail('immobilisations', d.immobilisation_id)} className="text-action-doux-texte underline">immobilisation</a></>}
                    </li>
                  ))}
                </ul>
              </li>
            ))}
          </ul>
        )}
      </Panneau>
    </div>
  );
};
