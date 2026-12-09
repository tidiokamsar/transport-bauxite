import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { formatNombre } from '../Dashboard/indicateurs';
import { VUE_DU_FILTRE, type VueVoyages } from './controle';
import { OrigineChiffre } from '../ui/InfoBulle';
import { TEINTES_CARTE, styleCarte, type TeinteCarte } from '../ui/CarteIndicateur';

// Tableau de bord du Dispatch (D-087) : indicateurs calcules par
// indicateurs_dispatch (SECURITY INVOKER, droits et perimetre de l'appelant).
// Chaque tuile porte sa source et l'heure du calcul ; une valeur absente
// s'affiche « sans données » ; un clic ouvre la liste filtree.

export interface Indicateur {
  code: string;
  libelle: string;
  valeur: number | null;
  unite: string;
  source: string;
  filtre: string;
  calcule_le: string;
}

const A_LA_UNE = ['voyages_a_affecter', 'camions_disponibles', 'voyages_engages', 'anomalies'];
const TEINTE_CODE: Record<string, TeinteCarte> = { voyages_a_affecter: 'orange', camions_disponibles: 'vert', voyages_engages: 'bleu', anomalies: 'rouge' };
// Libelles affiches tant que le serveur n'a pas repondu (jamais une valeur).
const LIBELLES: Record<string, string> = {
  voyages_planifies: 'Voyages planifiés', voyages_crees: 'Voyages créés', voyages_a_affecter: 'Voyages à affecter', voyages_affectes: 'Voyages affectés',
  voyages_engages: 'Rotations engagées', voyages_en_cours: 'Voyages en cours', voyages_termines: 'Voyages terminés', voyages_suspendus: 'Voyages suspendus',
  voyages_annules: 'Voyages annulés', voyages_a_reaffecter: 'Voyages à réaffecter', anomalies: 'Anomalies à arbitrer',
  camions_disponibles: 'Camions disponibles', camions_en_mission: 'Camions en mission', camions_en_attente: 'Camions en attente',
  camions_immobilises: 'Camions immobilisés', camions_liberes: 'Camions libérés', chauffeurs_disponibles: 'Chauffeurs disponibles',
  chargement_disponible: 'Chargement disponible', tonnes_planifiees: 'Tonnes planifiées', tonnes_transportees: 'Tonnes transportées',
  tonnes_validees: 'Tonnes validées', cycle_moyen: 'Cycle moyen', attente_chargement: 'Attente au chargement', attente_depot: 'Attente au dépôt',
};

const GROUPES: { titre: string; codes: string[] }[] = [
  { titre: 'Voyages', codes: ['voyages_planifies', 'voyages_crees', 'voyages_a_affecter', 'voyages_affectes', 'voyages_engages', 'voyages_en_cours', 'voyages_termines', 'voyages_suspendus', 'voyages_annules', 'voyages_a_reaffecter', 'anomalies'] },
  { titre: 'Ressources', codes: ['camions_disponibles', 'camions_en_mission', 'camions_en_attente', 'camions_immobilises', 'camions_liberes', 'chauffeurs_disponibles', 'chargement_disponible'] },
  { titre: 'Production et temps', codes: ['tonnes_planifiees', 'tonnes_transportees', 'tonnes_validees', 'cycle_moyen', 'attente_chargement', 'attente_depot'] },
];

export const TableauDeBordDispatch = ({
  date, site, shift, actualisation, onFiltre,
}: {
  date: string;
  site: string;
  shift: string;
  /** Change a chaque rechargement de l'ecran. */
  actualisation: number;
  onFiltre: (vue: VueVoyages | 'tous') => void;
}) => {
  const [indicateurs, setIndicateurs] = useState<Indicateur[] | null>(null);
  const [erreur, setErreur] = useState('');

  useEffect(() => {
    let actif = true;
    supabase.rpc('indicateurs_dispatch', { p_date: date, p_site_id: site, p_shift_id: shift }).then(({ data, error }) => {
      if (!actif) return;
      if (error) setErreur(`Indicateurs non calculés : ${error.message}`);
      else {
        setErreur('');
        setIndicateurs(Array.isArray(data) ? (data as Indicateur[]) : []);
      }
    });
    return () => { actif = false; };
  }, [date, site, shift, actualisation]);

  const parCode = new Map((indicateurs ?? []).map((i) => [i.code, i]));
  const heure = indicateurs?.[0]?.calcule_le
    ? new Date(indicateurs[0].calcule_le).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })
    : null;

  // Maquette Dispatch (D-286) : quatre cartes a la une, puis tous les indicateurs repliables.
  const tuile = (code: string, grande: boolean) => {
    const i = parCode.get(code);
    const vue = i ? VUE_DU_FILTRE[i.filtre] ?? 'tous' : 'tous';
    const libelle = i?.libelle ?? LIBELLES[code] ?? code;
    const st = styleCarte(libelle);
    const t = TEINTES_CARTE[TEINTE_CODE[code] ?? st.teinte];
    return (
      <button key={code} type="button" disabled={!i} onClick={() => onFiltre(vue)} title={i ? `Source : ${i.source}` : undefined}
        aria-label={`${libelle} : ${i && i.valeur !== null ? `${formatNombre(Number(i.valeur))} ${i.unite}` : 'sans données'}`}
        className={`flex min-w-0 items-center gap-3 rounded-2xl border border-bordure text-left shadow-carte transition hover:border-bordure-forte hover:shadow-flottant disabled:cursor-default ${t.fond} ${grande ? 'p-4' : 'p-3'}`}>
        <span className={`flex shrink-0 items-center justify-center rounded-full ${t.pastille} ${t.icone} ${grande ? 'h-11 w-11' : 'h-8 w-8'}`} aria-hidden="true"><st.Icone className={grande ? 'h-5 w-5' : 'h-4 w-4'} /></span>
        <span className="min-w-0">
          <span className={`block font-semibold leading-snug text-texte ${grande ? 'text-sm' : 'text-xs'}`}>{libelle}</span>
          {indicateurs === null
            ? <span className="mt-1 block h-6 w-12 animate-pulse rounded bg-surface-2" />
            : i && i.valeur !== null
              ? <span className={`block font-extrabold tabular-nums text-texte ${grande ? 'text-2xl' : 'text-lg'}`}>{formatNombre(Number(i.valeur))} <span className="text-xs font-semibold text-texte-2">{i.unite}</span></span>
              : <span className="block text-sm font-semibold text-texte-3">Sans données</span>}
          {grande && i && <span className="block truncate text-[11px] text-texte-3">{i.source}</span>}
        </span>
      </button>
    );
  };

  return (
    <section aria-label="Tableau de bord du dispatch" className="space-y-3">
      {erreur && <p className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">{erreur}</p>}
      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">{A_LA_UNE.map((c) => tuile(c, true))}</div>
      <details className="group rounded-2xl border border-bordure bg-surface p-3 shadow-carte">
        <summary className="cursor-pointer list-none text-sm font-semibold text-lien [&::-webkit-details-marker]:hidden">Tous les indicateurs du shift</summary>
        <div className="mt-3 space-y-3">{GROUPES.map((g) => (
          <div key={g.titre}>
            <h3 className="mb-1.5 text-xs font-bold uppercase tracking-wide text-texte-3">{g.titre}</h3>
            <div className="grid grid-cols-2 gap-2 sm:grid-cols-3 lg:grid-cols-6">{g.codes.filter((c) => !A_LA_UNE.includes(c)).map((c) => tuile(c, false))}</div>
          </div>
        ))}</div>
      </details>
      <p className="text-xs text-texte-3">
        Calcul du système sur données réelles <OrigineChiffre source="indicateurs_dispatch" />{heure ? `, à ${heure}` : ''}. Tonnes validées : relevé officiel CBG rapproché ; la pesée KOGON n'est jamais une pesée officielle.
      </p>
    </section>
  );
};
