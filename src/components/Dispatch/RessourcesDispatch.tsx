import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, SansDonnees, type TeintePuce } from '../ui/Panneau';
import { messageErreur } from './controle';
import { TexteErreur } from '../ui/Etats';

// Vue unique des ressources du dispatcher (D-163, niveau 1 du CDC 9.4),
// calculee au serveur par ressources_dispatch : chaque section cite sa source.

interface Ligne { id: string; etat?: string; detail?: string | null; [cle: string]: unknown }
interface Ressources {
  calcule_le: string;
  camions: Ligne[]; chauffeurs: Ligne[]; engins: Ligne[];
  points_chargement: Ligne[]; destinations: Ligne[]; routes_fermees: Ligne[];
  objectif: Record<string, number | null> | null;
  dossiers_ouverts: Ligne[];
  sources: Record<string, string>;
}

const ETATS: Record<string, { libelle: string; teinte: TeintePuce }> = {
  disponible: { libelle: 'Disponible', teinte: 'vert' },
  affecte: { libelle: 'Affecté', teinte: 'bleu' },
  en_rotation: { libelle: 'En rotation', teinte: 'violet' },
  immobilise: { libelle: 'Immobilisé', teinte: 'rouge' },
  non_habilite: { libelle: 'Non habilité', teinte: 'orange' },
  indisponible: { libelle: 'Indisponible', teinte: 'gris' },
};

const Compteurs = ({ lignes }: { lignes: Ligne[] }) => {
  const n = new Map<string, number>();
  lignes.forEach((l) => n.set(l.etat ?? '', (n.get(l.etat ?? '') ?? 0) + 1));
  return (
    <div className="mb-2 flex flex-wrap gap-2">
      {[...n.entries()].map(([e, k]) => <Puce key={e} teinte={ETATS[e]?.teinte ?? 'gris'}>{ETATS[e]?.libelle ?? e} : {k}</Puce>)}
    </div>
  );
};

const Liste = ({ lignes, nom }: { lignes: Ligne[]; nom: (l: Ligne) => string }) => (
  <ul className="max-h-56 overflow-y-auto text-xs">
    {lignes.map((l) => (
      <li key={l.id} className="flex flex-wrap gap-x-2 border-b border-bordure py-1">
        <span className="font-medium text-texte">{nom(l)}</span>
        {l.etat && <span className="text-texte-3">{ETATS[l.etat]?.libelle ?? l.etat}</span>}
        {l.detail && <span className="text-texte-3">· {l.detail}</span>}
      </li>
    ))}
  </ul>
);

const positionLibelle = (p: unknown) => {
  const x = p as { lisible?: boolean; fraicheur?: string; age_s?: number } | null;
  if (!x || x.lisible === false) return 'position non lisible';
  if (x.fraicheur === 'aucune') return 'aucune position';
  return `position ${x.fraicheur} (${Math.round((x.age_s ?? 0) / 60)} min)`;
};

export const RessourcesDispatch = ({ date, site, shift, actualisation }: { date: string; site: string; shift: string; actualisation: number }) => {
  const [r, setR] = useState<Ressources | null>(null);
  const [erreur, setErreur] = useState('');

  useEffect(() => {
    supabase.rpc('ressources_dispatch', { p_date: date, p_site: site, p_shift: shift }).then(({ data, error }) => {
      if (error) { setErreur('Ressources non lues : ' + messageErreur(error)); setR(null); return; }
      setErreur('');
      setR(data as Ressources);
    });
  }, [date, site, shift, actualisation]);

  if (erreur) return <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>;
  if (!r) return null;
  const o = r.objectif;
  return (
    <div className="grid gap-4 lg:grid-cols-2">
      <Panneau titre={`Camions (${r.camions.length})`}>
        <Compteurs lignes={r.camions} />
        <Liste lignes={r.camions} nom={(l) => `${l.immatriculation as string} · ${positionLibelle(l.position)}`} />
        <Provenance source={r.sources.camions} heure={new Date(r.calcule_le)} />
      </Panneau>
      <Panneau titre={`Chauffeurs (${r.chauffeurs.length})`}>
        <Compteurs lignes={r.chauffeurs} />
        <Liste lignes={r.chauffeurs} nom={(l) => l.nom as string} />
        <Provenance source={r.sources.chauffeurs} />
      </Panneau>
      <Panneau titre="Chargeuses, pelles et files">
        {r.engins.length === 0 ? <SansDonnees message="Aucun engin de chargement" /> :
          <Liste lignes={r.engins} nom={(l) => `${l.immatriculation as string} · file ${l.file as number}`} />}
        <Provenance source={`${r.sources.engins} ; ${r.sources.files}`} />
      </Panneau>
      <Panneau titre="Objectif du shift">
        {!o ? <SansDonnees message="Aucun objectif saisi" detail="Planification : objectif du shift." /> : (
          <p className="text-sm text-texte-2">
            {o.tonnes_cible != null ? `${o.tonnes_livrees} t livrées sur ${o.tonnes_cible} t (reste ${o.restant_t} t)` : 'Tonnage non visé'}
            {o.voyages_cible != null ? ` · ${o.voyages_livres} voyages livrés sur ${o.voyages_cible}` : ''}
            {` · ${o.voyages_en_cours} en cours, ${o.voyages_prevus} prévus`}
          </p>
        )}
        <Provenance source={r.sources.objectif} />
      </Panneau>
      <Panneau titre="Points de chargement et destinations">
        {r.points_chargement.length === 0 ? <p className="text-xs text-texte-3">Aucun point de chargement au référentiel du site.</p> :
          <Liste lignes={r.points_chargement} nom={(l) => `${l.code as string} ${l.libelle as string} (${l.statut as string})`} />}
        {r.destinations.length === 0 ? <p className="mt-2 text-xs text-texte-3">Aucune destination (distances de référence ou voyages du shift).</p> :
          <Liste lignes={r.destinations} nom={(l) => `${l.nom as string} · ${l.distance_reference_km != null ? `${l.distance_reference_km} km` : 'distance inconnue'} · ${l.en_route as number} en route${l.fermeture ? ` · FERMÉE : ${l.fermeture as string}` : ''}`} />}
        <Provenance source={`${r.sources.points_chargement} ; ${r.sources.destinations}`} />
      </Panneau>
      <Panneau titre="Routes fermées et dossiers ouverts">
        {r.routes_fermees.length === 0 ? <p className="text-xs text-texte-3">Aucune route fermée au référentiel.</p> :
          <Liste lignes={r.routes_fermees} nom={(l) => `${l.code as string} ${l.libelle as string} (${l.statut as string})`} />}
        {r.dossiers_ouverts.length === 0 ? <p className="mt-2 text-xs text-texte-3">Aucun dossier ouvert lisible au centre de contrôle.</p> :
          <Liste lignes={r.dossiers_ouverts} nom={(l) => `${l.numero as string} ${l.titre as string} (${l.priorite as string}, ${l.etat as string})`} />}
        <Provenance source={`${r.sources.routes_fermees} ; ${r.sources.dossiers_ouverts}`} />
      </Panneau>
    </div>
  );
};
