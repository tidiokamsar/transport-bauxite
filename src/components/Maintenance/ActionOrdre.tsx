import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { PageAction } from '../ui/PageAction';
import { SansDonnees } from '../ui/Panneau';
import { lire, trouver } from '../ui/lecture';
import { routeDetail } from '../ui/routeur';
import { routeSaisieFiche } from '../Fiches/socle/socle';
import { RenvoiFiche } from '../Fiches/socle/RenvoiFiche';
import { VUE_STOCK } from '../Stock/stock';
import { routeImpressionFicheStock } from '../Stock/typesFichesStock';
import { ACTIONS_ORDRE, COLONNES_ORDRE, MODULE_ORDRES, VUE_ORDRES, actionOrdreInterdite, type ActionOrdre, type Ordre, type PieceOrdre } from './ordres';

// Actions d'un ordre de travail en pleine page (D-061, D-090, remplace les
// window.confirm et window.prompt). Annulation de l'ordre et d'un mouvement
// de piece : motif exige par annuler_ordre_travail et annuler_mouvement_stock
// (non vide). D-180 : les pieces ne sortent et ne reviennent plus en
// saisie directe ; elles passent par les fiches FST et FRS du magasin
// (mouvement_stock a la validation, ordre de travail sur la ligne).
// Demarrer et terminer : mise a jour de maintenance_orders sous droits de
// colonne, comme l'ecran d'origine (aucune fonction serveur dediee ; gardes
// d'etat du declencheur garde_ordre_travail ; pas de motif conserve).

const TITRES: Record<ActionOrdre, string> = {
  demarrer: 'Démarrer l\'ordre', terminer: 'Terminer l\'ordre', annuler: 'Annuler l\'ordre de travail',
  sortir: 'Sortir une pièce du stock', retourner: 'Retourner une pièce au stock', 'annuler-mouvement': 'Annuler un mouvement de pièce',
};
const aujourdhui = () => new Date().toISOString().slice(0, 10);

export const ActionOrdreVue = ({ id, action, requete }: { id: string; action: string; requete: Record<string, string> }) => {
  const { hasPermission } = useAuth();
  const droits = {
    maintenance: hasPermission('maintenance', 'create') || hasPermission('maintenance', 'edit'),
    stock: hasPermission('stock', 'create') || hasPermission('stock', 'edit'),
  };
  const [ordre, setOrdre] = useState<Ordre | null>(null);
  const [erreur, setErreur] = useState('');
  const [chargement, setChargement] = useState(true);
  const [pieces, setPieces] = useState<PieceOrdre[]>([]);

  useEffect(() => {
    const lectures = [
      lire<Ordre>(supabase.from('maintenance_orders').select(COLONNES_ORDRE).eq('id', id), 'ordre de travail').then((r) => {
        const o = trouver(r.lignes, id);
        setOrdre(o);
        return r.erreur || (o ? '' : 'Ordre introuvable ou hors de votre périmètre.');
      }),
    ];
    if (action === 'annuler-mouvement') {
      lectures.push(Promise.resolve(supabase.rpc('pieces_ordre_travail', { p_ordre: id })).then(({ data, error }) => {
        setPieces((data ?? []) as PieceOrdre[]);
        return error ? `Pièces de l'ordre illisibles : ${error.message}` : '';
      }));
    }
    Promise.all(lectures).then((erreurs) => {
      setErreur(erreurs.find(Boolean) ?? '');
      setChargement(false);
    });
  }, [id, action]);

  if (!(ACTIONS_ORDRE as readonly string[]).includes(action)) {
    return <SansDonnees message="Action inconnue" detail={`« ${action} » n'est pas une action d'un ordre de travail.`} />;
  }
  const a = action as ActionOrdre;
  const reference = ordre?.work_order_number ?? ordre?.title ?? 'Ordre de travail';
  const commun = { vue: VUE_ORDRES, module: MODULE_ORDRES, reference, id, chargement, erreurChargement: erreur };
  const interditEtat = ordre ? actionOrdreInterdite(a, ordre.status, droits) : null;
  const executer = async (appel: PromiseLike<{ error: { message: string } | null }>) => {
    const { error } = await appel;
    return error ? error.message : null;
  };

  if (a === 'sortir' || a === 'retourner') {
    const sortie = a === 'sortir';
    return (
      <RenvoiFiche titre={TITRES[a]} saisir={routeSaisieFiche(VUE_STOCK)}
        texte={sortie
          ? `Les sorties de pièces se saisissent par la fiche FST du magasin (numéro de l'ordre ${reference} sur la ligne) : Imprimer, puis Saisir une fiche.`
          : 'Les retours de pièces se saisissent par la fiche FRS du magasin (sortie d\'origine citée) : Imprimer, puis Saisir une fiche.'}
        imprimer={{ libelle: sortie ? 'Imprimer une fiche FST' : 'Imprimer une fiche FRS', vers: routeImpressionFicheStock(sortie ? 'sortie_magasin' : 'retour_stock') }}
        retour={{ libelle: reference, vers: routeDetail(VUE_ORDRES, id, 'relations') }} />
    );
  }

  if (a === 'annuler') {
    return (
      <PageAction
        {...commun}
        titre={TITRES.annuler}
        description="L'ordre annulé reste consultable avec son motif ; il ne se modifie plus. Les pièces encore imputées doivent d'abord être retournées ou leurs sorties annulées (contrôle serveur)."
        motif="obligatoire"
        motifMinimum={1}
        libelleConfirmer="Annuler l'ordre"
        danger
        interdit={interditEtat}
        messageSucces="Ordre annulé."
        onExecuter={(motif) => executer(supabase.rpc('annuler_ordre_travail', { p_id: id, p_motif: motif }))}
      />
    );
  }

  if (a === 'annuler-mouvement') {
    const piece = pieces.find((p) => p.mouvement_id === requete.mouvement) ?? null;
    return (
      <PageAction
        {...commun}
        titre={piece ? `Annuler le mouvement ${piece.numero}` : TITRES['annuler-mouvement']}
        description={piece ? `${piece.type_mouvement === 'exit' ? 'Sortie' : 'Retour'} de ${piece.quantite} ${piece.unite} de ${piece.article_code} · ${piece.article_nom}. Un contre-mouvement est créé ; le mouvement d'origine reste visible, barré.` : undefined}
        motif="obligatoire"
        motifMinimum={1}
        libelleConfirmer="Annuler le mouvement"
        danger
        interdit={interditEtat ?? (!chargement && !piece ? 'Mouvement introuvable parmi les pièces de cet ordre.' : piece?.annule ? 'Mouvement déjà annulé.' : null)}
        messageSucces="Mouvement annulé."
        versApres={routeDetail(VUE_ORDRES, id, 'relations')}
        onExecuter={(motif) => executer(supabase.rpc('annuler_mouvement_stock', { p_id: piece?.mouvement_id, p_motif: motif }))}
      />
    );
  }

  const demarrer = a === 'demarrer';
  return (
    <PageAction
      {...commun}
      titre={TITRES[a]}
      description={demarrer ? 'L\'ordre passe en cours ; l\'heure de démarrage est enregistrée.'
        : 'Un ordre terminé ne se rouvre pas et ne reçoit plus de pièces ; la date de fin est celle du jour.'}
      motif="aucun"
      libelleConfirmer={demarrer ? 'Démarrer' : 'Terminer l\'ordre'}
      interdit={interditEtat}
      messageSucces={demarrer ? 'Ordre démarré.' : 'Ordre terminé.'}
      onExecuter={() => executer(demarrer
        ? supabase.from('maintenance_orders').update({ status: 'in_progress', started_at: new Date().toISOString() }).eq('id', id)
        : supabase.from('maintenance_orders').update({ status: 'completed', completion_date: aujourdhui() }).eq('id', id))}
    />
  );
};
