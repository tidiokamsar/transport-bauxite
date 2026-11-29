import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { PageAction } from '../ui/PageAction';
import { routeListe } from '../ui/routeur';

// Desactivation et reactivation d'un compte en page d'action (lot T4 restes,
// remplace la fenetre a motif court) : /admin/utilisateurs/<id>/desactiver
// et /reactiver. Fonctions serveur desactiver_compte et reactiver_compte
// (D-079) : motif obligatoire et journal ; refusees sur son propre compte et
// sur le dernier administrateur actif. Un compte n'est jamais supprime : il
// est l'auteur de pieces.

const VUE = 'admin-utilisateurs';

interface Compte { id: string; email: string; full_name: string | null; status: string }

export const PageStatutCompte = ({ id, action }: { id: string; action: 'desactiver' | 'reactiver' }) => {
  const { profile } = useAuth();
  const [compte, setCompte] = useState<Compte | null>(null);
  const [chargement, setChargement] = useState(true);
  const [erreurChargement, setErreurChargement] = useState('');

  useEffect(() => {
    let actif = true;
    supabase.from('profiles').select('id, email, full_name, status').eq('id', id).maybeSingle()
      .then(({ data, error }) => {
        if (!actif) return;
        if (error) setErreurChargement(`Compte indisponible : ${error.message}`);
        else if (!data) setErreurChargement('Compte introuvable ou hors de vos sites autorisés.');
        else setCompte(data as Compte);
        setChargement(false);
      });
    return () => { actif = false; };
  }, [id]);

  const nom = compte ? (compte.full_name || compte.email) : 'Compte';
  const desactiver = action === 'desactiver';
  const interdit = !compte ? null
    : compte.id === profile?.id ? 'Votre propre compte ne peut pas changer de statut depuis cet écran.'
      : desactiver && compte.status !== 'active' ? 'Ce compte n\'est pas actif : rien à désactiver.'
        : !desactiver && compte.status === 'active' ? 'Ce compte est déjà actif.'
          : null;

  return (
    <PageAction
      vue={VUE}
      module="Utilisateurs"
      reference={nom}
      id={id}
      titre={`${desactiver ? 'Désactiver' : 'Réactiver'} le compte de ${nom}`}
      description={desactiver
        ? 'Le compte ne pourra plus se connecter aux données ; il reste l\'auteur de ses pièces. Le dernier administrateur actif ne peut pas être désactivé.'
        : 'Le compte retrouve les droits de son rôle et de son site.'}
      motif="obligatoire"
      libelleConfirmer={desactiver ? 'Désactiver' : 'Réactiver'}
      danger={desactiver}
      interdit={interdit}
      chargement={chargement}
      erreurChargement={erreurChargement}
      versApres={routeListe(VUE)}
      messageSucces={`Compte de ${nom} ${desactiver ? 'désactivé' : 'réactivé'}.`}
      onExecuter={async (motif) => {
        const { error } = await supabase.rpc(desactiver ? 'desactiver_compte' : 'reactiver_compte', { p_utilisateur: id, p_motif: motif });
        return error ? error.message : null;
      }}
    />
  );
};
