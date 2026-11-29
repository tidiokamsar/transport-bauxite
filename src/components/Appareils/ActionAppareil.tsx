import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { PageAction } from '../ui/PageAction';
import { ChampPage } from '../ui/PageFormulaire';
import { SansDonnees } from '../ui/Panneau';
import { lire, trouver } from '../ui/lecture';
import { COLONNES_APPAREIL, VUE_APPAREILS, actionPermise, libelleType, type ActionAppareil, type Appareil } from './appareils';

// Actions d'un appareil en pleine page (D-152) : chacune appelle sa fonction
// serveur, qui verifie droit, perimetre et statut, exige un motif de 3
// caracteres et journalise dans appareils_evenements.

interface Camion { id: string; registration: string }

const TEXTES: Record<ActionAppareil, { titre: string; confirmer: string; succes: string; description: string; danger?: boolean }> = {
  associer: { titre: 'Associer à un camion', confirmer: 'Associer', succes: 'Appareil associé au camion.',
    description: 'Si l\'appareil est déjà sur un camion, l\'association en cours est close à la date d\'effet (transfert tracé). Un camion n\'a qu\'une tablette et un boîtier GPS actifs : pour changer l\'appareil d\'un camion, utilisez « Remplacer ».' },
  dissocier: { titre: 'Dissocier du camion', confirmer: 'Dissocier', succes: 'Appareil dissocié.',
    description: 'L\'association est close maintenant ; l\'appareil repasse en attente et garde son jeton.' },
  suspendre: { titre: 'Suspendre l\'appareil', confirmer: 'Suspendre', succes: 'Appareil suspendu.', danger: true,
    description: 'Le jeton est refusé tant que l\'appareil est suspendu ; l\'association au camion est conservée.' },
  reactiver: { titre: 'Réactiver l\'appareil', confirmer: 'Réactiver', succes: 'Appareil réactivé.',
    description: 'L\'appareil redevient actif s\'il est associé à un camion, sinon en attente.' },
  revoquer: { titre: 'Révoquer l\'appareil', confirmer: 'Révoquer', succes: 'Appareil révoqué.', danger: true,
    description: 'Révocation immédiate et définitive du jeton : il est refusé partout dès maintenant. L\'association est close. Un nouvel enregistrement exige une invitation de réenregistrement.' },
  remplacer: { titre: 'Remplacer l\'appareil', confirmer: 'Remplacer', succes: 'Appareil remplacé.', danger: true,
    description: 'L\'appareil actuel quitte le camion (statut « remplacé », jeton effacé) ; l\'appareil choisi y est associé à la même heure. Les deux fiches gardent la trace du transfert.' },
};

export const ActionAppareilPage = ({ id, action }: { id: string; action: string }) => {
  const { hasPermission } = useAuth();
  const [appareil, setAppareil] = useState<Appareil | null>(null);
  const [erreur, setErreur] = useState('');
  const [chargement, setChargement] = useState(true);
  const [camions, setCamions] = useState<Camion[] | null>(null);
  const [candidats, setCandidats] = useState<Appareil[] | null>(null);
  const [vehicule, setVehicule] = useState('');
  const [dateEffet, setDateEffet] = useState('');
  const [nouveau, setNouveau] = useState('');

  useEffect(() => {
    lire<Appareil>(supabase.from('v_appareils').select(COLONNES_APPAREIL).eq('id', id), 'appareil').then((r) => {
      const a = trouver(r.lignes, id);
      setAppareil(a);
      setErreur(r.erreur || (a ? '' : 'Appareil introuvable ou hors de vos sites autorisés.'));
      setChargement(false);
      if (a && action === 'remplacer') {
        lire<Appareil>(supabase.from('v_appareils').select(COLONNES_APPAREIL).eq('type_appareil', a.type_appareil)
          .in('statut', ['en_attente', 'actif']).is('vehicle_id', null).neq('id', id).order('identifiant_materiel'), 'appareils libres')
          .then((c) => setCandidats(c.lignes ?? []));
      }
    });
    if (action === 'associer') {
      lire<Camion>(supabase.from('vehicles').select('id, registration').order('registration'), 'camions').then((r) => setCamions(r.lignes ?? []));
    }
  }, [id, action]);

  if (!(action in TEXTES)) {
    return <SansDonnees message="Action inconnue" detail={`« ${action} » n'est pas une action des appareils.`} />;
  }
  const act = action as ActionAppareil;
  const t = TEXTES[act];
  const interdit = !hasPermission('vehicles', 'edit') ? 'Droit d\'écriture sur la flotte requis (administrateur ou chef de parc).'
    : appareil && !actionPermise(act, appareil) ? `Action impossible pour un appareil au statut « ${appareil.statut} ».` : null;
  const pret = act === 'associer' ? Boolean(vehicule) : act === 'remplacer' ? Boolean(nouveau) : true;

  const executer = async (motif: string): Promise<string | null> => {
    const appel = act === 'associer'
      ? supabase.rpc('appareil_associer', { p_appareil: id, p_vehicule: vehicule, p_motif: motif,
        p_date_effet: dateEffet ? new Date(dateEffet).toISOString() : null })
      : act === 'remplacer'
        ? supabase.rpc('appareil_remplacer', { p_ancien: id, p_nouveau: nouveau, p_motif: motif })
        : supabase.rpc(`appareil_${act}`, { p_appareil: id, p_motif: motif });
    const { error } = await appel;
    return error ? error.message : null;
  };

  return (
    <PageAction
      vue={VUE_APPAREILS}
      module="Appareils"
      reference={appareil?.identifiant_materiel ?? 'Appareil'}
      id={id}
      titre={t.titre}
      description={t.description}
      motif="obligatoire"
      motifMinimum={3}
      libelleConfirmer={t.confirmer}
      danger={t.danger}
      interdit={interdit}
      chargement={chargement}
      erreurChargement={erreur}
      pret={pret}
      messageSucces={t.succes}
      onExecuter={executer}
    >
      {act === 'associer' && (
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <ChampPage libelle="Camion *" aide={appareil?.immatriculation ? `Actuellement sur ${appareil.immatriculation}.` : undefined}>
            <select value={vehicule} onChange={(e) => setVehicule(e.target.value)} className={CHAMP_FENETRE}>
              <option value="">{camions === null ? 'Chargement…' : 'Choisir un camion'}</option>
              {(camions ?? []).filter((c) => c.id !== appareil?.vehicle_id).map((c) => <option key={c.id} value={c.id}>{c.registration}</option>)}
            </select>
          </ChampPage>
          <ChampPage libelle="Date d'effet" aide="Vide = maintenant. Jamais dans le futur.">
            <input type="datetime-local" value={dateEffet} onChange={(e) => setDateEffet(e.target.value)} className={CHAMP_FENETRE} />
          </ChampPage>
        </div>
      )}
      {act === 'remplacer' && (
        <ChampPage libelle="Appareil de remplacement *"
          aide={`${libelleType(appareil?.type_appareil ?? '')} en attente ou actif, libre de tout camion. Enregistrez-le d'abord par une invitation.`}>
          <select value={nouveau} onChange={(e) => setNouveau(e.target.value)} className={CHAMP_FENETRE}>
            <option value="">{candidats === null ? 'Chargement…' : candidats.length ? 'Choisir un appareil' : 'Aucun appareil libre du même type'}</option>
            {(candidats ?? []).map((c) => <option key={c.id} value={c.id}>{c.identifiant_materiel}{c.model ? ` (${c.model})` : ''}</option>)}
          </select>
        </ChampPage>
      )}
    </PageAction>
  );
};
