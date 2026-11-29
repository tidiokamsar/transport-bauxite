import { useEffect, useState, type ReactNode } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { PageAction } from '../ui/PageAction';
import { ChampPage } from '../ui/PageFormulaire';
import { SansDonnees } from '../ui/Panneau';
import { lire, trouver } from '../ui/lecture';
import { routeDetail } from '../ui/routeur';
import { routeSaisieFiche } from '../Fiches/socle/socle';
import { RenvoiFiche } from '../Fiches/socle/RenvoiFiche';
import {
  ACTIONS_POSTE, CATEGORIES_EVENEMENT, COLONNES_POSTE, MODULE_POSTES, VUE_POSTES, actionPosteInterdite,
  type ActionPoste, type Poste,
} from './postes';
import { TEXTE_FICHES_POSTE, routeImpressionFichePoste } from './typesFichesPoste';

// Actions d'un poste en pleine page (D-048, D-090, remplace les
// window.prompt) : chacune par sa fonction serveur existante ; pas de motif
// conserve (leurs champs propres sont la saisie). D-180 : le pointage de
// presence et la cloture ne se saisissent plus ici mais par les fiches FPR
// et FCS (pointer_presence, cloturer_shift a la validation).

interface Membre { id: string; poste_id: string; driver_id: string | null; vehicle_id: string | null }

const TITRES: Record<ActionPoste, string> = {
  affecter: 'Affecter un chauffeur et son camion au poste', pointer: 'Pointer la présence', consigner: 'Consigner un événement',
  cloturer: 'Clore le poste', valider: 'Valider la clôture du poste',
};

export const ActionPosteVue = ({ id, action }: { id: string; action: string; requete?: Record<string, string> }) => {
  const { hasPermission } = useAuth();
  const droits = { exploiter: hasPermission('trips', 'create') || hasPermission('trips', 'edit'), valider: hasPermission('planning', 'edit') };
  const [poste, setPoste] = useState<Poste | null>(null);
  const [reference, setReference] = useState('Poste');
  const [erreur, setErreur] = useState('');
  const [chargement, setChargement] = useState(true);
  const [membres, setMembres] = useState<Membre[]>([]);
  const [chauffeurs, setChauffeurs] = useState<{ id: string; name: string }[]>([]);
  const [engins, setEngins] = useState<{ id: string; registration: string; site_id: string | null }[]>([]);
  const [champs, setChamps] = useState({ chauffeur: '', camion: '', categorie: 'information', description: '' });
  const poser = (k: keyof typeof champs, v: string) => setChamps((c) => ({ ...c, [k]: v }));

  useEffect(() => {
    Promise.all([
      lire<Poste>(supabase.from('postes').select(COLONNES_POSTE).eq('id', id), 'poste'),
      lire<Membre>(supabase.from('postes_equipe').select('id, poste_id, driver_id, vehicle_id').eq('poste_id', id), 'équipe du poste'),
      supabase.from('drivers').select('id, name').eq('status', 'active').order('name'),
      supabase.from('vehicles').select('id, registration, site_id').neq('status', 'sold').order('registration'),
    ]).then(async ([p, e, d, v]) => {
      const ligne = trouver(p.lignes, id);
      setPoste(ligne);
      setMembres((e.lignes ?? []).filter((m) => m.poste_id === id));
      setChauffeurs((d.data ?? []) as { id: string; name: string }[]);
      setEngins((v.data ?? []) as { id: string; registration: string; site_id: string | null }[]);
      setErreur(p.erreur || e.erreur || (ligne ? '' : 'Poste introuvable ou hors de vos sites autorisés.'));
      if (ligne) {
        const [sh, si] = await Promise.all([
          supabase.from('work_shifts').select('id, display_name').eq('id', ligne.shift_id),
          supabase.from('sites').select('id, name').eq('id', ligne.site_id),
        ]);
        const shift = ((sh.data ?? []) as { id: string; display_name: string }[]).find((x) => x.id === ligne.shift_id)?.display_name ?? 'Poste';
        const site = ((si.data ?? []) as { id: string; name: string }[]).find((x) => x.id === ligne.site_id)?.name ?? '';
        setReference(`${shift} · ${site} · ${new Date(`${ligne.date_poste}T00:00:00`).toLocaleDateString('fr-FR')}`);
      }
      setChargement(false);
    });
  }, [id]);

  if (!(ACTIONS_POSTE as readonly string[]).includes(action)) {
    return <SansDonnees message="Action inconnue" detail={`« ${action} » n'est pas une action d'un poste de travail.`} />;
  }
  const a = action as ActionPoste;
  const commun = { vue: VUE_POSTES, module: MODULE_POSTES, reference, id, chargement, erreurChargement: erreur };
  const interditEtat = poste ? actionPosteInterdite(a, poste.statut, droits) : null;

  // D-180 : pointage et cloture par les fiches FPR et FCS ; anciennes adresses renvoyees.
  if (a === 'pointer' || a === 'cloturer') {
    const type = a === 'pointer' ? 'presence_poste' : 'cloture_poste';
    return (
      <RenvoiFiche titre={TITRES[a]} texte={TEXTE_FICHES_POSTE} saisir={routeSaisieFiche(VUE_POSTES)}
        imprimer={{ libelle: type === 'presence_poste' ? 'Imprimer la feuille de présence (FPR)' : 'Imprimer la fiche de clôture (FCS)', vers: routeImpressionFichePoste(type, id) }}
        retour={{ libelle: reference, vers: routeDetail(VUE_POSTES, id) }} />
    );
  }

  const definition: Record<Exclude<ActionPoste, 'pointer' | 'cloturer'>, {
    pret: boolean; confirmer: string; succes: string; description: string; executer: () => PromiseLike<{ error: { message: string } | null }>; champs?: ReactNode;
  }> = {
    affecter: {
      pret: Boolean(champs.chauffeur), confirmer: 'Affecter', succes: champs.camion ? 'Chauffeur affecté au camion pour ce poste.' : 'Chauffeur ajouté au poste.',
      description: 'Le chauffeur rejoint l\'équipe du poste sur le camion choisi : c\'est cette affectation que la tablette du camion propose à l\'ouverture du service, et que le dispatch reprend. Une relève (second chauffeur sur le même camion) reste possible. Sa présence se pointe ensuite sur la feuille de présence (FPR).',
      executer: () => supabase.rpc('affecter_au_poste', { p_poste_id: id, p_driver_id: champs.chauffeur, p_vehicle_id: champs.camion || null }),
      champs: (
        <>
          <ChampPage libelle="Chauffeur *">
            <select value={champs.chauffeur} onChange={(e) => poser('chauffeur', e.target.value)} className={CHAMP_FENETRE}>
              <option value="">Choisir</option>
              {chauffeurs.filter((c) => !membres.some((m) => m.driver_id === c.id)).map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
          </ChampPage>
          <ChampPage libelle="Camion" aide="Camion conduit pendant ce poste. Laisser vide pour un chauffeur de réserve.">
            <select value={champs.camion} onChange={(e) => poser('camion', e.target.value)} className={CHAMP_FENETRE}>
              <option value="">Sans camion (réserve)</option>
              {/* Un camion sert sur tous les sites, a des postes differents (proprietaire, 2026-11-24) ; ceux du site du poste d'abord. */}
              {[...engins].sort((x, y) => Number(y.site_id === poste?.site_id) - Number(x.site_id === poste?.site_id))
                .filter((v) => !membres.some((m) => m.vehicle_id === v.id && m.driver_id === null))
                .map((v) => <option key={v.id} value={v.id}>{v.registration}{membres.some((m) => m.vehicle_id === v.id) ? ' (relève)' : ''}</option>)}
            </select>
          </ChampPage>
        </>
      ),
    },
    consigner: {
      pret: Boolean(champs.description.trim()), confirmer: 'Consigner', succes: 'Événement consigné.',
      description: 'L\'événement est horodaté à l\'enregistrement et entre dans le bilan du poste.',
      executer: () => supabase.rpc('consigner_evenement_poste', {
        p_poste_id: id, p_categorie: champs.categorie, p_description: champs.description.trim(), p_quand: new Date().toISOString(), p_vehicle_id: null,
      }),
      champs: (
        <div className="grid gap-4 sm:grid-cols-[12rem_1fr]">
          <ChampPage libelle="Catégorie">
            <select value={champs.categorie} onChange={(e) => poser('categorie', e.target.value)} className={CHAMP_FENETRE}>
              {Object.entries(CATEGORIES_EVENEMENT).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
            </select>
          </ChampPage>
          <ChampPage libelle="Description *">
            <input value={champs.description} onChange={(e) => poser('description', e.target.value)} className={CHAMP_FENETRE} />
          </ChampPage>
        </div>
      ),
    },
    valider: {
      pret: true, confirmer: 'Valider la clôture', succes: 'Clôture validée.',
      description: 'La validation est faite par une autre personne que celle qui a clos le poste (contrôle serveur).',
      executer: () => supabase.rpc('valider_cloture_poste', { p_poste_id: id }),
    },
  };
  const d = definition[a];

  return (
    <PageAction
      {...commun}
      titre={TITRES[a]}
      description={d.description}
      motif="aucun"
      libelleConfirmer={d.confirmer}
      interdit={interditEtat}
      pret={d.pret}
      messageSucces={d.succes}
      onExecuter={async () => {
        const { error } = await d.executer();
        return error ? error.message : null;
      }}
    >
      {d.champs}
    </PageAction>
  );
};
