import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { PageAction } from '../ui/PageAction';
import { SansDonnees } from '../ui/Panneau';
import { lire, trouver } from '../ui/lecture';
import { routeDetail } from '../ui/routeur';
import { VUE_STOCK } from '../Stock/stock';
import { routeImpressionFicheStock } from '../Stock/typesFichesStock';
import { routeSaisieFiche } from '../Fiches/socle/socle';
import { RenvoiFiche } from '../Fiches/socle/RenvoiFiche';
import {
  ACTIONS_BON, COLONNES_BON, COLONNES_RECEPTION, MODULE_ACHATS, VUE_ACHATS, actionBonInterdite,
  type ActionBon, type Bon, type ReceptionBon,
} from './achats';

// Actions d'un bon de commande en pleine page (D-053, D-090, remplacent les
// window.prompt) : chacune par sa fonction serveur. Rejet, solde et
// annulations exigent un motif (controle serveur : motif non vide). D-180 :
// la reception se saisit par la fiche FRE du magasin ; l'annulation d'une
// reception (correction tracee) reste ici.

const TITRES: Record<ActionBon, string> = {
  soumettre: 'Soumettre à approbation', approuver: 'Approuver le bon', rejeter: 'Rejeter le bon', receptionner: 'Réceptionner le bon',
  solder: 'Solder le bon', annuler: 'Annuler le bon', 'annuler-reception': 'Annuler une réception',
};

export const ActionBonVue = ({ id, action, requete }: { id: string; action: string; requete: Record<string, string> }) => {
  const { hasPermission, profile } = useAuth();
  const droits = {
    acheter: hasPermission('purchases', 'create') || hasPermission('purchases', 'edit'),
    approuver: hasPermission('purchases', 'approve'),
    receptionner: hasPermission('stock', 'create') || hasPermission('stock', 'edit'),
  };
  const [bon, setBon] = useState<Bon | null>(null);
  const [receptions, setReceptions] = useState<ReceptionBon[]>([]);
  const [erreur, setErreur] = useState('');
  const [chargement, setChargement] = useState(true);

  useEffect(() => {
    Promise.all([
      lire<Bon>(supabase.from('purchase_orders').select(COLONNES_BON).eq('id', id), 'bon de commande'),
      lire<ReceptionBon>(supabase.from('deliveries').select(COLONNES_RECEPTION).eq('purchase_order_id', id), 'réceptions du bon'),
    ]).then(([b, r]) => {
      const ligne = trouver(b.lignes, id);
      setBon(ligne);
      setReceptions((r.lignes ?? []).filter((x) => x.purchase_order_id === id));
      setErreur(b.erreur || r.erreur || (ligne ? '' : 'Bon de commande introuvable ou hors de vos sites autorisés.'));
      setChargement(false);
    });
  }, [id]);

  if (!(ACTIONS_BON as readonly string[]).includes(action)) {
    return <SansDonnees message="Action inconnue" detail={`« ${action} » n'est pas une action d'un bon de commande.`} />;
  }
  const a = action as ActionBon;
  const estDemandeur = Boolean(bon && profile && (bon.requested_by === profile.id || bon.soumis_par === profile.id));
  const interditEtat = bon ? actionBonInterdite(a, bon.status, droits, estDemandeur) : null;
  const commun = { vue: VUE_ACHATS, module: MODULE_ACHATS, reference: bon?.po_number ?? 'Bon de commande', id, chargement, erreurChargement: erreur };
  const rpc = async (fonction: string, args: Record<string, unknown>) => {
    const { error } = await supabase.rpc(fonction, args);
    return error ? error.message : null;
  };

  // D-180 : la reception d'un bon se saisit par la fiche FRE du magasin
  // (receptionner_bon_commande a la validation) ; ancienne adresse renvoyee.
  if (a === 'receptionner') {
    return (
      <RenvoiFiche titre={TITRES[a]} saisir={routeSaisieFiche(VUE_STOCK)}
        texte={`La réception du bon ${bon?.po_number ?? ''} se saisit par la fiche de réception de commande (FRE) du magasin (numéro du bon sur la fiche) : Imprimer, puis Saisir une fiche dans Stocks. L'entrée en stock se fait à la validation par une autre personne.`}
        imprimer={{ libelle: 'Imprimer une fiche de réception de commande (FRE)', vers: routeImpressionFicheStock('entree_magasin') }}
        retour={{ libelle: bon?.po_number ?? 'Bon de commande', vers: routeDetail(VUE_ACHATS, id) }} />
    );
  }

  if (a === 'annuler-reception') {
    const reception = receptions.find((r) => r.id === requete.reception) ?? null;
    return (
      <PageAction
        {...commun}
        titre={`${TITRES[a]}${reception ? ` ${reception.delivery_number}` : ''}`}
        description="Les quantités de la réception sont retirées du stock (contre-mouvement) ; refusé par le serveur si un pneu de la réception a déjà été monté ou mouvementé."
        motif="obligatoire"
        motifMinimum={1}
        libelleConfirmer="Annuler la réception"
        danger
        interdit={interditEtat ?? (!chargement && !reception ? 'Réception introuvable sur ce bon.' : reception?.annule_le ? 'Réception déjà annulée.' : null)}
        messageSucces="Réception annulée : stock corrigé."
        onExecuter={(motif) => rpc('annuler_reception', { p_livraison: reception?.id, p_motif: motif })}
      />
    );
  }

  const definition: Record<Exclude<ActionBon, 'receptionner' | 'annuler-reception'>, {
    description: string; motif: 'obligatoire' | 'aucun'; confirmer: string; succes: string; danger?: boolean; executer: (motif: string) => Promise<string | null>;
  }> = {
    soumettre: { description: 'Le bon est figé et transmis à l\'approbation d\'une autre personne que son auteur.', motif: 'aucun', confirmer: 'Soumettre', succes: 'Bon soumis à approbation.',
      executer: () => rpc('soumettre_bon_commande', { p_id: id }) },
    approuver: { description: 'Le bon approuvé peut être réceptionné par le magasin.', motif: 'aucun', confirmer: 'Approuver', succes: 'Bon approuvé.',
      executer: () => rpc('decider_bon_commande', { p_id: id, p_approuver: true }) },
    rejeter: { description: 'Le bon rejeté est clos ; le motif est conservé sur le bon et au journal.', motif: 'obligatoire', confirmer: 'Rejeter', succes: 'Bon rejeté.', danger: true,
      executer: (m) => rpc('decider_bon_commande', { p_id: id, p_approuver: false, p_motif: m }) },
    solder: { description: 'Le reliquat ne sera pas livré ; le bon est clos.', motif: 'obligatoire', confirmer: 'Solder', succes: 'Bon soldé.',
      executer: (m) => rpc('solder_bon_commande', { p_id: id, p_motif: m }) },
    annuler: { description: 'Le bon est annulé (jamais supprimé) ; le motif est conservé au journal.', motif: 'obligatoire', confirmer: 'Annuler le bon', succes: 'Bon annulé.', danger: true,
      executer: (m) => rpc('annuler_bon_commande', { p_id: id, p_motif: m }) },
  };
  const d = definition[a];
  return (
    <PageAction
      {...commun}
      titre={TITRES[a]}
      description={d.description}
      motif={d.motif}
      motifMinimum={1}
      libelleConfirmer={d.confirmer}
      danger={d.danger}
      interdit={interditEtat}
      messageSucces={d.succes}
      onExecuter={d.executer}
    />
  );
};
