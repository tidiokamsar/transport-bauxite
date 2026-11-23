import { supabase } from '../../lib/supabase';
import { PageAction } from '../ui/PageAction';
import { messageErreur } from './controle';

// Suspension ou reprise d'un voyage (D-087) : evenement trace, motif
// obligatoire ; un voyage suspendu n'avance plus (garde serveur) sauf
// annulation. Rien n'est efface. Page d'action commune (PageAction, D-090 ;
// lot T4, D-211 proposee) : motif, etats chargement et erreur, refus du
// serveur affiche tel quel. Nom de fichier conserve (references documentaires).

export const FenetreSuspension = ({
  mode, voyageId, reference, versRetour, chargement, interdit, onFait,
}: {
  mode: 'suspendre' | 'reprendre';
  voyageId: string;
  reference: string;
  /** Sous-page du Dispatch d'ou vient l'action (retour et apres succes). */
  versRetour: string;
  chargement?: boolean;
  /** Raison pour laquelle l'action n'est pas possible ; null = possible. */
  interdit?: string | null;
  /** Relecture des donnees du Dispatch apres succes. */
  onFait: () => void;
}) => {
  const suspendre = mode === 'suspendre';
  return (
    <PageAction
      vue="dispatch"
      module="Dispatch"
      reference={reference}
      id={voyageId}
      titre={suspendre ? 'Suspendre le voyage' : 'Reprendre le voyage'}
      description={suspendre
        ? 'Le voyage garde son état et ses ressources ; il n\'avance plus jusqu\'à la reprise. Il peut être réaffecté ou annulé.'
        : 'Le voyage reprend à son état actuel ; la reprise est tracée avec son motif.'}
      motif="obligatoire"
      libelleConfirmer={suspendre ? 'Suspendre' : 'Reprendre'}
      chargement={chargement}
      interdit={interdit}
      versRetour={versRetour}
      messageSucces={suspendre ? 'Voyage suspendu.' : 'Voyage repris.'}
      onExecuter={async (motif) => {
        const { error } = suspendre
          ? await supabase.rpc('suspendre_voyage', { p_trip_id: voyageId, p_motif: motif, p_reprise: false })
          : await supabase.rpc('reprendre_voyage', { p_trip_id: voyageId, p_motif: motif });
        if (error) return messageErreur(error);
        onFait();
        return null;
      }}
    />
  );
};
