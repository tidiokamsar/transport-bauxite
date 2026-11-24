import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { ETATS_POSTE, actionsPoste, type EtatPoste } from './controle';
import { FenetreClotureShift, FenetreEtatShift, FenetrePreparationShift, type InstanceShift } from './FenetresShift';
import { naviguer, routeDetail, routeListe, useRoute } from '../ui/routeur';
import { ConsignesChauffeur } from '../Trips/ConsignesChauffeur';

// Instance du shift (D-087) : etat, transitions, plan versionne, journal.
// Le filtre date / site / shift de l'ecran n'est jamais un shift actif : seul
// l'etat de l'instance (postes) le dit.

interface Plan { id: string; version: number; voyages_crees: number; besoin_voyages: number | null; proposition: number | null; base_calcul: string; motif: string | null; hypothese_charge_pct: number | null; cree_le: string }
interface Transition { id: string; etat_avant: string | null; etat_apres: string; motif: string | null; cree_le: string }

const heure = (d: string) => new Date(d).toLocaleString('fr-FR', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' });

const ACTIONS_SHIFT = ['planifier', 'ouvrir', 'demarrer', 'annuler', 'cloturer', 'preparer'] as const;
type ActionShift = (typeof ACTIONS_SHIFT)[number];

export const PanneauShift = ({
  date, site, shift, libelle, destinations, peutEcrire, nonTermines, actualisation, onModifie, onInstance,
}: {
  date: string;
  site: string;
  shift: string;
  libelle: string;
  destinations: { id: string; name: string }[];
  peutEcrire: boolean;
  nonTermines: number;
  actualisation: number;
  onModifie: () => void;
  onInstance?: (i: InstanceShift | null) => void;
}) => {
  const [instance, setInstance] = useState<InstanceShift | null | undefined>(undefined);
  const [plans, setPlans] = useState<Plan[]>([]);
  const [journal, setJournal] = useState<Transition[]>([]);
  const [erreur, setErreur] = useState('');
  // Action du shift en pleine page (D-090) : /operations/dispatch/shift/<action>
  // (sous-page Shift du Dispatch, lot T4 restes).
  const route = useRoute();
  const fenetre = route.vue === 'dispatch-shift' && route.mode === 'detail'
    ? (ACTIONS_SHIFT.find((a) => a === route.id) ?? null) : null;
  const setFenetre = (a: ActionShift | null) => naviguer(a ? routeDetail('dispatch-shift', a) : routeListe('dispatch-shift'));

  useEffect(() => {
    let actif = true;
    (async () => {
      const [rP, rL] = await Promise.all([
        supabase.from('postes').select('id, statut, version, date_poste, shift_id, site_id')
          .eq('date_poste', date).eq('site_id', site).eq('shift_id', shift).limit(1),
        supabase.from('plans_shift').select('id, version, voyages_crees, besoin_voyages, proposition, base_calcul, motif, hypothese_charge_pct, cree_le')
          .eq('date_plan', date).eq('site_id', site).eq('shift_id', shift).order('version', { ascending: false }).limit(20),
      ]);
      if (!actif) return;
      if (rP.error) { setErreur(`Shift non lu : ${rP.error.message}`); setInstance(null); return; }
      setErreur('');
      const i = ((rP.data ?? []) as InstanceShift[])[0] ?? null;
      setInstance(i);
      onInstance?.(i);
      setPlans(rL.error ? [] : (rL.data ?? []) as Plan[]);
      if (i) {
        const rJ = await supabase.from('postes_journal').select('id, etat_avant, etat_apres, motif, cree_le').eq('poste_id', i.id).order('rang');
        if (actif) setJournal(rJ.error ? [] : (rJ.data ?? []) as Transition[]);
      } else setJournal([]);
    })();
    return () => { actif = false; };
  }, [date, site, shift, actualisation]); // eslint-disable-line react-hooks/exhaustive-deps

  const etat = (instance?.statut ?? null) as EtatPoste | null;
  const actions = instance === undefined ? [] : actionsPoste(etat);
  const LIBELLES: Record<string, string> = {
    planifier: 'Planifier le shift', ouvrir: 'Ouvrir le shift', demarrer: 'Démarrer le shift',
    preparer: 'Préparer le shift', cloturer: 'Clôturer le shift', annuler: 'Annuler le shift',
  };

  if (fenetre) {
    // Page d'action commune (PageAction) : lecture, action impossible (droit,
    // erreur de lecture, etat), motif et refus du serveur (lot T4, D-211 proposee).
    const commun = {
      libelle, cle: fenetre, versRetour: routeListe('dispatch-shift'), onFait: onModifie,
      chargement: instance === undefined && !erreur,
      interdit: !peutEcrire ? 'Droit d\'écriture sur les voyages requis.'
        : erreur ? erreur
          : instance !== undefined && !actions.includes(fenetre) ? `Action impossible dans l'état actuel du shift (${instance ? ETATS_POSTE[etat as EtatPoste]?.libelle ?? instance.statut : 'non planifié'}).`
            : null,
    };
    // Cle : la page est remontee une fois l'instance lue (adresse ouverte directement).
    const cle = instance === undefined ? 'lecture' : 'lu';
    if (fenetre === 'cloturer') return <FenetreClotureShift key={cle} {...commun} instance={instance ?? null} nonTermines={nonTermines} />;
    if (fenetre === 'preparer') {
      return <FenetrePreparationShift key={cle} {...commun} date={date} site={site} shift={shift} destinations={destinations} versionPlan={plans[0]?.version ?? 0} />;
    }
    return <FenetreEtatShift key={cle} {...commun} mode={fenetre} date={date} site={site} shift={shift} instance={instance ?? null} />;
  }

  return (
    <>
    <Panneau
      titre="Shift : instance du jour"
      action={peutEcrire && actions.length > 0 && (
        <div className="flex flex-wrap gap-2">
          {actions.map((a) => (
            <button key={a} type="button" onClick={() => setFenetre(a)}
              className={a === 'annuler' ? 'rounded-xl border border-danger-point/40 bg-surface px-3 py-2 text-sm font-semibold text-danger-texte'
                : a === 'preparer' ? 'rounded-xl bg-action hover:bg-action-survol px-3 py-2 text-sm font-bold text-action-texte'
                  : 'rounded-xl border border-bordure-forte bg-surface px-3 py-2 text-sm font-semibold text-texte'}>
              {LIBELLES[a]}
            </button>
          ))}
        </div>
      )}
    >
      {erreur && <p className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">{erreur}</p>}
      <div className="flex flex-wrap items-center gap-3 text-sm">
        <span className="font-semibold text-texte">{libelle}</span>
        {instance === undefined ? <span className="text-texte-3">Lecture…</span>
          : instance === null ? <Puce teinte="gris">Non planifié</Puce>
            : <Puce teinte={ETATS_POSTE[etat as EtatPoste]?.teinte ?? 'gris'}>{ETATS_POSTE[etat as EtatPoste]?.libelle ?? instance.statut}</Puce>}
        {instance && <span className="text-xs text-texte-3">version {instance.version}</span>}
        {nonTermines > 0 && instance && ['ouvert', 'en_cours'].includes(instance.statut) && <span className="text-texte-2">{nonTermines} voyage(s) non terminé(s)</span>}
      </div>
      {instance === null && (
        <p className="mt-2 text-sm text-texte-2">Aucune instance pour cette date et ce site : le shift configuré n'est ni planifié ni ouvert. Planifiez-le pour préparer les voyages à l'avance, ou ouvrez-le le jour même.</p>
      )}

      <div className="mt-4 grid gap-4 lg:grid-cols-2">
        <div>
          <h3 className="mb-1 text-sm font-semibold text-texte-2">Plan du shift (versions)</h3>
          {plans.length === 0 ? <SansDonnees message="Aucun plan confirmé" detail="La préparation enregistre une version à chaque confirmation." /> : (
            <ul className="divide-y divide-bordure text-sm" aria-label="Versions du plan">
              {plans.map((p) => (
                <li key={p.id} className="py-1.5">
                  <span className="font-semibold">v{p.version}</span> · {heure(p.cree_le)} · {p.voyages_crees} voyage(s) créé(s)
                  {p.besoin_voyages !== null ? ` · besoin ${p.besoin_voyages}` : ' · besoin non calculé'}
                  {p.hypothese_charge_pct !== null ? ` · charge ${p.hypothese_charge_pct} %` : ''}
                  {p.motif && <span className="text-texte-3"> · « {p.motif} »</span>}
                </li>
              ))}
            </ul>
          )}
        </div>
        <div>
          <h3 className="mb-1 text-sm font-semibold text-texte-2">Transitions</h3>
          {journal.length === 0 ? <SansDonnees message="Aucune transition" /> : (
            <ul className="divide-y divide-bordure text-sm" aria-label="Transitions du shift">
              {journal.map((j) => (
                <li key={j.id} className="py-1.5">
                  {heure(j.cree_le)} · {j.etat_avant ? `${ETATS_POSTE[j.etat_avant as EtatPoste]?.libelle ?? j.etat_avant} → ` : ''}{ETATS_POSTE[j.etat_apres as EtatPoste]?.libelle ?? j.etat_apres}
                  {j.motif && <span className="text-texte-3"> · « {j.motif} »</span>}
                </li>
              ))}
            </ul>
          )}
        </div>
      </div>

    </Panneau>
    {/* D-215 : consigne a tous les camions du poste, historique lu / non lu. */}
    {instance && ['planifie', 'ouvert', 'en_cours'].includes(instance.statut) && (
      <ConsignesChauffeur posteId={instance.id} peutEcrire={peutEcrire} />
    )}
    </>
  );
};
