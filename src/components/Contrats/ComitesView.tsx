import { useCallback, useEffect, useState } from 'react';
import { Plus } from 'lucide-react';
import { PageComite, type Comite } from './PageComite';
import { naviguer, routeModifier, routeNouveau, useRoute } from '../ui/routeur';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { TitreModule } from '../ui/TitreModule';

// Comites de contrat (phase 4, D-031) : date, objet, ordre du jour,
// participants, proces-verbal, actions avec responsable et echeance.

interface Action { id: string; comite_id: string; libelle: string; responsable: string | null; echeance: string | null; statut: 'ouverte' | 'faite' | 'abandonnee' }

const STATUTS = { prevu: { l: 'Prévu', t: 'bleu' as const }, tenu: { l: 'Tenu', t: 'vert' as const }, annule: { l: 'Annulé', t: 'gris' as const } };

export const ComitesView = () => {
  const { hasPermission } = useAuth();
  const peutEcrire = hasPermission('contracts', 'create') || hasPermission('contracts', 'edit');
  const [contrats, setContrats] = useState<{ id: string; reference: string; contrepartie: string }[]>([]);
  const [comites, setComites] = useState<Comite[] | null>(null);
  const [actions, setActions] = useState<Action[]>([]);
  const [erreur, setErreur] = useState('');

  const charger = useCallback(async () => {
    const [c, k, a] = await Promise.all([
      supabase.from('contrats').select('id, reference, contrepartie').order('reference'),
      supabase.from('comites_contrat').select('*').order('date_comite', { ascending: false }),
      supabase.from('comite_actions').select('*').order('echeance'),
    ]);
    setContrats((c.data ?? []) as { id: string; reference: string; contrepartie: string }[]);
    setComites((k.data ?? []) as Comite[]);
    setActions((a.data ?? []) as Action[]);
  }, []);
  // Creation et modification en page dediee (lot T4) : /finance/comites/nouveau
  // et /finance/comites/<id>/modifier ; la liste reste la page du module.
  const route = useRoute();
  const enPage = route.vue === 'comites' && (route.mode === 'nouveau' || route.mode === 'modifier');
  // Relecture a l'arrivee et au retour d'une page de saisie (meme composant monte).
  useEffect(() => { charger(); }, [charger, enPage]);
  const ajouterAction = async (c: Comite) => {
    const libelle = window.prompt('Action décidée');
    if (!libelle) return;
    const responsable = window.prompt('Responsable') || null;
    const echeance = window.prompt('Échéance (AAAA-MM-JJ, facultatif)') || null;
    // Comite tenu ou annule : motif exige par le serveur.
    let motif: string | null = null;
    if (c.statut !== 'prevu') {
      motif = window.prompt('Motif de l\'ajout à un comité déjà tenu ou annulé (conservé au journal)')?.trim() || null;
      if (!motif) return;
    }
    const { error } = await supabase.rpc('definir_action_comite', { p_comite: c.id, p_donnees: { libelle, responsable, echeance }, p_motif: motif });
    if (error) setErreur(error.message);
    charger();
  };
  const changerAction = async (a: Action, statut: Action['statut']) => {
    // Abandon ou reouverture : motif exige par le serveur.
    let motif: string | null = null;
    if (statut === 'abandonnee' || a.statut !== 'ouverte') {
      motif = window.prompt('Motif (conservé au journal du contrat)')?.trim() || null;
      if (!motif) return;
    }
    const { error } = await supabase.rpc('changer_statut_action_comite', { p_id: a.id, p_statut: statut, p_motif: motif });
    if (error) setErreur(error.message);
    charger();
  };
  const contrat = (id: string) => contrats.find((c) => c.id === id);

  if (enPage) {
    const edite = route.mode === 'modifier' ? comites?.find((x) => x.id === route.id) : undefined;
    return (
      <PageComite key={edite?.id ?? 'nouveau'} comite={edite} contrats={contrats}
        chargement={comites === null}
        erreurChargement={route.mode === 'modifier' && comites !== null && !edite ? 'Comité introuvable ou hors de vos sites autorisés.' : undefined} />
    );
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div><TitreModule titre="Comités de contrat" sousTitre={<>Préparation, procès-verbal et suivi des actions</>} /></div>
        {peutEcrire && <button onClick={() => naviguer(routeNouveau('comites'))} disabled={contrats.length === 0} className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white disabled:opacity-50"><Plus className="h-4 w-4" /> Nouveau comité</button>}
      </div>
      {erreur && <p className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">{erreur}</p>}
      {comites === null ? <div className="h-16" /> : comites.length === 0 ? <Panneau><SansDonnees message="Aucun comité" detail="Préparez le prochain comité de contrat." /></Panneau> : comites.map((c) => {
        const liste = actions.filter((a) => a.comite_id === c.id);
        return (
          <Panneau key={c.id} titre={`${new Date(c.date_comite + 'T00:00:00').toLocaleDateString('fr-FR')} · ${c.objet}`} action={
            <div className="flex items-center gap-2"><Puce teinte={STATUTS[c.statut].t}>{STATUTS[c.statut].l}</Puce>{peutEcrire && <button onClick={() => naviguer(routeModifier('comites', c.id))} className="rounded-lg border border-bordure px-2.5 py-1 text-xs">Modifier</button>}</div>
          }>
            <p className="text-sm text-texte-3">{contrat(c.contrat_id)?.reference} · {contrat(c.contrat_id)?.contrepartie}{c.participants ? ` · participants : ${c.participants}` : ''}</p>
            {c.ordre_du_jour && <div className="mt-2 text-sm"><p className="font-semibold">Ordre du jour</p><p className="whitespace-pre-line text-texte-2">{c.ordre_du_jour}</p></div>}
            {c.proces_verbal && <div className="mt-2 text-sm"><p className="font-semibold">Procès-verbal</p><p className="whitespace-pre-line text-texte-2">{c.proces_verbal}</p></div>}
            <div className="mt-3 text-sm">
              <div className="flex items-center justify-between"><p className="font-semibold">Actions ({liste.filter((a) => a.statut === 'ouverte').length} ouverte(s))</p>{peutEcrire && <button onClick={() => ajouterAction(c)} className="text-xs font-semibold text-action-doux-texte hover:underline">+ Ajouter une action</button>}</div>
              <ul className="mt-1 space-y-1">{liste.map((a) => (
                <li key={a.id} className="flex flex-wrap items-center justify-between gap-2 rounded-lg bg-surface-2 px-2 py-1">
                  <span className={a.statut !== 'ouverte' ? 'text-texte-3 line-through' : ''}>{a.libelle}{a.responsable ? ` · ${a.responsable}` : ''}{a.echeance ? ` · avant le ${new Date(a.echeance + 'T00:00:00').toLocaleDateString('fr-FR')}` : ''}</span>
                  {peutEcrire && a.statut === 'ouverte' && <span className="flex gap-1 text-xs"><button onClick={() => changerAction(a, 'faite')} className="rounded bg-succes-doux px-2 py-0.5 text-succes-texte">Faite</button><button onClick={() => changerAction(a, 'abandonnee')} className="rounded px-2 py-0.5 text-texte-3 hover:bg-surface-2">Abandonnée</button></span>}
                </li>
              ))}</ul>
            </div>
          </Panneau>
        );
      })}

    </div>
  );
};
