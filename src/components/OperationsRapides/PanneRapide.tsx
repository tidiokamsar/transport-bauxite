import { useEffect, useMemo, useState } from 'react';
import { CheckCircle2 } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { saisirHorsLigne } from '../../lib/offline';
import { maintenantLocal } from '../../lib/contexteSaisie';
import { messageLisible } from '../../lib/erreurs';
import { ListePieces } from '../ui/PiecesJointes';
import { MessageErreur } from '../ui/Etats';
import { naviguer, routeDetail, useRoute } from '../ui/routeur';
import {
  CATEGORIES_DEMANDE, FONCTION_DEMANDE_ATELIER, GRAVITES_DEMANDE, VUE_DEMANDES_ATELIER, argsDemande, erreursDemande, type SaisieDemande,
} from '../Maintenance/demandesAtelier';
import { routeOperation } from './operationsRapides';
import { Bloc, CadreRapide, ChoixCamion, type CamionPropose } from './CadreRapide';
import { BOUTON_RAPIDE, BOUTON_RAPIDE_SECONDAIRE, CHAMP_RAPIDE } from './styles';

// « Signaler une panne » en un ecran (lot S3, D-262 proposee) : camion repris
// du contexte (fiche du camion, adresse ?camion=), categorie et gravite en un
// toucher, heure du constat preremplie, description ; photo jointe des que la
// demande est recue. Meme fonction serveur que la page « Signaler une panne a
// l'atelier » (creer_demande_atelier, D-240, file hors ligne) : rien ne
// declare d'immobilisation ni ne cree d'ordre de travail, l'atelier decide.

const Puces = ({ titre, options, valeur, onChoisir }: { titre: string; options: readonly [string, string][]; valeur: string; onChoisir: (v: string) => void }) => (
  <fieldset>
    <legend className="mb-1 text-sm font-medium text-texte-2">{titre} *</legend>
    <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
      {options.map(([c, l]) => (
        <button key={c} type="button" aria-pressed={valeur === c} onClick={() => onChoisir(c)}
          className={`min-h-[48px] rounded-xl border px-3 text-sm font-semibold ${valeur === c ? 'border-action bg-action text-action-texte' : 'border-bordure bg-surface text-texte-2'}`}>
          {l}
        </button>
      ))}
    </div>
  </fieldset>
);

export const PanneRapide = () => {
  const route = useRoute();
  const [clientId, setClientId] = useState(() => crypto.randomUUID());
  const vide = useMemo<SaisieDemande>(() => ({
    vehicle_id: route.requete.camion ?? '', categorie: '', gravite: '', description: '', constate_le: maintenantLocal(), immobilisant: false,
  }), [route.requete.camion]);
  const [v, setV] = useState<SaisieDemande>(vide);
  const poser = <K extends keyof SaisieDemande>(k: K, x: SaisieDemande[K]) => setV((s) => ({ ...s, [k]: x }));
  const [engins, setEngins] = useState<CamionPropose[] | null>(null);
  const [erreurLecture, setErreurLecture] = useState('');
  const [enCours, setEnCours] = useState(false);
  const [erreur, setErreur] = useState('');
  const [recue, setRecue] = useState<{ id: string | null; message: string } | null>(null);
  const [tente, setTente] = useState(false);

  useEffect(() => {
    let actif = true;
    supabase.from('vehicles').select('id, registration').order('registration').limit(500).then(({ data, error }) => {
      if (!actif) return;
      setErreurLecture(error ? `Camions illisibles : ${messageLisible(error)}` : '');
      setEngins(((data ?? []) as { id: string; registration: string }[]).map((e) => ({ id: e.id, registration: e.registration })));
    });
    return () => { actif = false; };
  }, []);

  const erreurs = Object.values(erreursDemande(v));
  const soumettre = async () => {
    setTente(true);
    if (erreurs.length > 0 || enCours) return;
    setEnCours(true); setErreur('');
    const r = await saisirHorsLigne(FONCTION_DEMANDE_ATELIER, argsDemande(v, clientId, null, route.requete.evenement ?? null));
    setEnCours(false);
    if (r.file) { setRecue({ id: null, message: `Demande gardée sur ce poste, en attente d'envoi : NON REÇUE par l'atelier (identifiant ${r.clientId ?? 'inconnu'}). Suivi : Saisies hors connexion.` }); return; }
    if (r.error) { setErreur(messageLisible(r.error)); return; }
    setRecue({ id: typeof r.data === 'string' ? r.data : null, message: 'Demande reçue par l\'atelier. Ajoutez la photo de la panne.' });
  };

  const action = !recue ? (
    <button type="button" onClick={soumettre} disabled={enCours} className={BOUTON_RAPIDE}>{enCours ? 'Envoi…' : 'Envoyer à l\'atelier'}</button>
  ) : undefined;

  return (
    <CadreRapide titre="Signaler une panne" action={action}
      sousTitre="Demande à l'atelier KOGON : elle ne déclare pas d'immobilisation, l'atelier décide de la suite.">
      <Bloc titre="1. Camion">
        <ChoixCamion camions={engins} erreur={erreurLecture} choisi={v.vehicle_id} vide="Aucun camion visible dans vos sites autorisés"
          onChoisir={(id) => poser('vehicle_id', id)} />
      </Bloc>

      {v.vehicle_id && !recue && (
        <Bloc titre="2. Panne">
          <Puces titre="Catégorie" options={CATEGORIES_DEMANDE} valeur={v.categorie} onChoisir={(c) => poser('categorie', c)} />
          <Puces titre="Gravité" options={GRAVITES_DEMANDE} valeur={v.gravite} onChoisir={(c) => poser('gravite', c)} />
          <label className="flex min-h-[48px] items-center gap-3 rounded-xl border border-bordure px-3 text-sm font-semibold">
            <input type="checkbox" className="h-6 w-6" checked={v.immobilisant} onChange={(e) => poser('immobilisant', e.target.checked)} />
            Le camion ne peut plus rouler
          </label>
          <label className="block text-sm">
            <span className="mb-1 block font-medium text-texte-2">Ce que vous constatez *</span>
            <textarea rows={3} value={v.description} onChange={(e) => poser('description', e.target.value)} className={CHAMP_RAPIDE} />
          </label>
          <label className="block text-sm">
            <span className="mb-1 block font-medium text-texte-2">Constaté le</span>
            <input type="datetime-local" value={v.constate_le} onChange={(e) => poser('constate_le', e.target.value)} className={CHAMP_RAPIDE} />
          </label>
          {erreur && <MessageErreur>Demande refusée : {erreur}</MessageErreur>}
          {tente && erreurs.length > 0 && <ul role="alert" className="list-disc rounded-lg bg-attention-doux p-3 pl-8 text-sm text-attention-texte">{erreurs.map((m) => <li key={m}>{m}</li>)}</ul>}
        </Bloc>
      )}

      {recue && (
        <Bloc titre="3. Photo de la panne">
          <p role="status" className={`flex items-start gap-2 text-sm font-semibold ${recue.id ? 'text-succes-texte' : 'text-attention-texte'}`}>
            <CheckCircle2 className="mt-0.5 h-5 w-5 shrink-0" aria-hidden="true" />{recue.message}
          </p>
          {recue.id && <ListePieces objetType="demande_atelier" objetId={recue.id} peutDeposer />}
          {recue.id && <a href={routeDetail(VUE_DEMANDES_ATELIER, recue.id)} className={BOUTON_RAPIDE_SECONDAIRE}>Suivre la demande</a>}
          <button type="button" onClick={() => { setRecue(null); setTente(false); setClientId(crypto.randomUUID()); setV({ ...vide, vehicle_id: '', constate_le: maintenantLocal() }); naviguer(routeOperation('panne'), { remplacer: true }); }}
            className={BOUTON_RAPIDE_SECONDAIRE}>Autre panne</button>
        </Bloc>
      )}
    </CadreRapide>
  );
};
