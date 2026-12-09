import { useCallback, useEffect, useState } from 'react';
import { Printer, ScanLine } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { ApercuFeuilles } from '../Fiches/socle/ApercuFeuilles';
import { EtatFiche, LienFiche } from '../Fiches/socle/LienFiche';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { Panneau } from '../ui/Panneau';
import { routeDetail } from '../ui/routeur';
import { CAUSES, VUE_IMMOBILISATIONS, libelleImputation, loueurPeutIntervenir, motifSansInterventionLoueur } from './immobilisations';
import { routeSaisieDemandeNeemba } from './fm';
import { TexteErreur } from '../ui/Etats';
import { TitreModule } from '../ui/TitreModule';

// Demande d'intervention a Neemba FM (D-173, socle D-138, moteur D-170) :
// geste 1 depuis une immobilisation ouverte imputee au loueur, partagee ou a
// determiner (D-278 ; une seule FM active par immobilisation, reimpression = copie,
// meme numero) ; geste 3 : « Saisir une fiche » des Interventions Neemba ;
// geste 4 : validation par une autre personne, qui seule enregistre la
// demande (demander_intervention_loueur, serveur).

interface Immo { id: string; vehicle_id: string; debut: string; cause: string; imputation: string; description: string; statut: string }
interface FicheFm { id: string; numero: string; etat: string }

export const ImpressionFicheDemandeNeemba = ({ immobilisationId }: { immobilisationId: string }) => {
  const { hasPermission } = useAuth();
  const peutEcrire = hasPermission('maintenance', 'create') || hasPermission('maintenance', 'edit');
  const [immo, setImmo] = useState<Immo | null>(null);
  const [engin, setEngin] = useState('');
  const [active, setActive] = useState<FicheFm | null>(null);
  const [intervention, setIntervention] = useState<string | null>(null);
  const [agent, setAgent] = useState('');
  const [erreur, setErreur] = useState('');
  const [occupe, setOccupe] = useState(false);
  const [apercu, setApercu] = useState<string | null>(null);

  const charger = useCallback(async () => {
    const { data, error } = await supabase.from('immobilisations').select('id, vehicle_id, debut, cause, imputation, description, statut').eq('id', immobilisationId).maybeSingle();
    const i = (data as Immo | null) ?? null;
    setImmo(i);
    setErreur(error ? error.message : i ? '' : 'Immobilisation introuvable ou hors de vos sites autorisés.');
    if (!i) return;
    const [v, f, x] = await Promise.all([
      supabase.from('vehicles').select('registration').eq('id', i.vehicle_id).maybeSingle(),
      supabase.from('fiches_terrain').select('id, numero, etat').eq('type', 'intervention_loueur').eq('immobilisation_id', i.id)
        .not('etat', 'in', '(annulee,validee,archivee)').limit(1),
      supabase.from('interventions_loueur').select('numero').eq('immobilisation_id', i.id).neq('statut', 'remise_validee').limit(1),
    ]);
    const e = v.error ?? f.error ?? x.error;
    if (e) setErreur(e.message);
    setEngin((v.data as { registration: string } | null)?.registration ?? '');
    setActive(((f.data ?? []) as FicheFm[])[0] ?? null);
    setIntervention(((x.data ?? []) as { numero: string }[])[0]?.numero ?? null);
  }, [immobilisationId]);
  useEffect(() => { charger(); }, [charger]);

  const imprimer = async () => {
    setOccupe(true); setErreur('');
    const { data, error } = await supabase.rpc('imprimer_fiche_intervention_loueur', {
      p_immobilisation_id: immobilisationId, p_agent: agent.trim() || null, p_motif: null,
    });
    setOccupe(false);
    if (error || !data) { setErreur(error?.message || 'Impression refusée.'); return; }
    setApercu((data as { fiche_id: string }).fiche_id);
  };

  if (apercu) return <ApercuFeuilles ids={[apercu]} onFermer={() => { setApercu(null); charger(); }} pleinePage />;
  const imprimable = !!immo && (!!active || (immo.statut === 'ouverte' && loueurPeutIntervenir(immo.imputation) && !intervention));
  return (
    <div className="space-y-5">
      <div>
        <TitreModule balise="h1" titre="Demande d'intervention à Neemba (FM)" sousTitre={<>Remplie par le chef de maintenance au moment de la demande (heure, canal, panne, référence Neemba), saisie dans « Interventions Neemba », validée par une autre personne. La demande n'est enregistrée qu'à cette validation.</>} />
        <a href={routeDetail(VUE_IMMOBILISATIONS, immobilisationId)} className="text-sm font-medium text-texte-2 hover:underline">Retour à l'immobilisation</a>
      </div>
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {!peutEcrire && <p role="status" className="rounded-lg bg-surface-2 p-3 text-sm text-texte-2">Droit d'écriture sur la maintenance requis pour imprimer une fiche.</p>}
      {immo && (
        <Panneau titre="Immobilisation d'origine">
          <p className="text-sm text-texte-2">
            {engin || 'Engin'} · {CAUSES[immo.cause as keyof typeof CAUSES] ?? immo.cause} depuis le {new Date(immo.debut).toLocaleString('fr-FR')} · {immo.description}
            {' '}· imputation {libelleImputation(immo.imputation)}
          </p>
          {active && (
            <p className="mt-2 flex flex-wrap items-center gap-2 text-sm text-texte-2">
              Fiche active : <LienFiche ficheId={active.id} numero={active.numero} peutEcrire={peutEcrire} /> <EtatFiche etat={active.etat} />
              <span className="text-texte-3">(une seule par immobilisation : imprimer donne une copie du même numéro)</span>
            </p>
          )}
          {!active && immo.statut !== 'ouverte' && <p className="mt-2 text-sm text-texte-2">Immobilisation {immo.statut === 'cloturee' ? 'clôturée' : 'annulée'} : aucune demande à imprimer.</p>}
          {!active && immo.statut === 'ouverte' && !loueurPeutIntervenir(immo.imputation) && <p className="mt-2 text-sm text-texte-2">{motifSansInterventionLoueur(immo.imputation)}</p>}
          {!active && intervention && <p className="mt-2 text-sm text-texte-2">Intervention {intervention} déjà demandée pour cette immobilisation.</p>}
          <label className="mt-3 flex max-w-sm flex-col text-sm font-medium text-texte-2">Destinataire de la feuille
            <input value={agent} onChange={(e) => setAgent(e.target.value)} placeholder="Chef de maintenance (facultatif)" className={CHAMP_FENETRE} />
          </label>
          <div className="mt-3 flex flex-wrap gap-2">
            <button onClick={imprimer} disabled={!peutEcrire || occupe || !imprimable}
              className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white disabled:opacity-50">
              <Printer className="h-4 w-4" /> {active ? 'Réimprimer (copie)' : 'Imprimer la fiche'}
            </button>
            <a href={routeSaisieDemandeNeemba(active?.numero)} className="flex items-center gap-2 rounded-xl border border-bordure px-4 py-2 text-sm font-semibold text-texte-2 hover:bg-surface-2">
              <ScanLine className="h-4 w-4" /> Saisir la fiche
            </a>
          </div>
        </Panneau>
      )}
    </div>
  );
};
