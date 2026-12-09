import { useCallback, useEffect, useState } from 'react';
import { Printer, ScanLine } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { ApercuFeuilles } from '../Fiches/socle/ApercuFeuilles';
import { EtatFiche, LienFiche } from '../Fiches/socle/LienFiche';
import { DECISIONS_REMISE, imprimerFicheRemiseService } from '../Fiches/socle/socle';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { Panneau, SansDonnees } from '../ui/Panneau';
import { routeDetail } from '../ui/routeur';
import { CAUSES, VUE_IMMOBILISATIONS } from './immobilisations';
import { lireRemises, routeSaisieRemise, type RemiseService } from './fret';
import { TexteErreur } from '../ui/Etats';
import { TitreModule } from '../ui/TitreModule';

// Fiche de remise en service FRET (D-143, pilote 3 du socle D-138) : seule
// porte de cloture d'une immobilisation depuis l'ecran. Geste 1 : imprimer
// depuis une immobilisation ouverte (une seule FRET active par
// immobilisation, reimpression = copie, meme numero) ; geste 3 : « Saisir une
// fiche » de la Maintenance ; geste 4 : validation par le chef d'exploitation,
// qui seule cloture l'immobilisation (cloturer_immobilisation, serveur).

const APPLICATION: Record<string, string> = {
  cloture: 'Immobilisation clôturée', constat_inapte: 'Constat : inapte, immobilisation ouverte', constat_deja_cloturee: 'Constat : immobilisation déjà clôturée',
};

/** Fiches de remise en service d'un engin ou d'une immobilisation : numero en LienFiche, decision, reserves. */
export const RemisesServiceListe = ({ colonne, valeur, titre }: { colonne: 'vehicle_id' | 'immobilisation_id'; valeur: string; titre: string }) => {
  const { hasPermission } = useAuth();
  const peutEcrire = hasPermission('maintenance', 'create') || hasPermission('maintenance', 'edit');
  const [lignes, setLignes] = useState<RemiseService[] | null>(null);
  const [erreur, setErreur] = useState('');
  useEffect(() => { lireRemises(colonne, valeur).then((r) => { setLignes(r.lignes ?? []); setErreur(r.erreur); }); }, [colonne, valeur]);
  return (
    <Panneau titre={titre}>
      {erreur && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-2 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {lignes === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p>
        : lignes.length === 0 ? <SansDonnees message="Aucune fiche de remise en service" detail="Elle s'imprime depuis une immobilisation ouverte." />
          : (
            <ul className="divide-y divide-bordure text-sm">
              {lignes.map((l) => (
                <li key={l.fiche_id} className="flex flex-wrap items-center gap-2 py-1.5">
                  <LienFiche ficheId={l.fiche_id} numero={l.numero} peutEcrire={peutEcrire} />
                  <EtatFiche etat={l.etat} />
                  {l.decision && <span className="font-semibold text-texte">{DECISIONS_REMISE[l.decision] ?? l.decision}</span>}
                  {l.fin_travaux && <span className="text-texte-3">fin des travaux {new Date(l.fin_travaux).toLocaleString('fr-FR')}</span>}
                  {l.application && <span className="text-texte-3">· {APPLICATION[l.application] ?? l.application}</span>}
                  {l.reserves && <span className="w-full rounded bg-attention-doux px-2 py-1 text-attention-texte">Réserves : {l.reserves}</span>}
                </li>
              ))}
            </ul>
          )}
    </Panneau>
  );
};

interface Immo { id: string; vehicle_id: string; debut: string; cause: string; description: string; statut: string }

/** « Imprimer / Saisir la fiche de remise en service » d'une immobilisation. */
export const ImpressionFicheRemise = ({ immobilisationId }: { immobilisationId: string }) => {
  const { hasPermission } = useAuth();
  const peutEcrire = hasPermission('maintenance', 'create') || hasPermission('maintenance', 'edit');
  const [immo, setImmo] = useState<Immo | null>(null);
  const [engin, setEngin] = useState('');
  const [active, setActive] = useState<RemiseService | null>(null);
  const [agent, setAgent] = useState('');
  const [erreur, setErreur] = useState('');
  const [occupe, setOccupe] = useState(false);
  const [apercu, setApercu] = useState<string | null>(null);

  const charger = useCallback(async () => {
    const { data, error } = await supabase.from('immobilisations').select('id, vehicle_id, debut, cause, description, statut').eq('id', immobilisationId).maybeSingle();
    const i = (data as Immo | null) ?? null;
    setImmo(i);
    setErreur(error ? error.message : i ? '' : 'Immobilisation introuvable ou hors de vos sites autorisés.');
    if (!i) return;
    const [v, r] = await Promise.all([
      supabase.from('vehicles').select('registration').eq('id', i.vehicle_id).maybeSingle(),
      lireRemises('immobilisation_id', i.id),
    ]);
    setEngin((v.data as { registration: string } | null)?.registration ?? '');
    setActive((r.lignes ?? []).find((x) => !['validee', 'archivee', 'annulee'].includes(x.etat)) ?? null);
  }, [immobilisationId]);
  useEffect(() => { charger(); }, [charger]);

  const imprimer = async () => {
    setOccupe(true); setErreur('');
    const r = await imprimerFicheRemiseService(immobilisationId, agent);
    setOccupe(false);
    if (r.erreur || !r.ficheId) { setErreur(r.erreur || 'Impression refusée.'); return; }
    setApercu(r.ficheId);
  };

  if (apercu) return <ApercuFeuilles ids={[apercu]} onFermer={() => { setApercu(null); charger(); }} pleinePage />;
  const ouverte = immo?.statut === 'ouverte';
  return (
    <div className="space-y-5">
      <div>
        <TitreModule balise="h1" titre="Fiche de remise en service (FRET)" sousTitre={<>Remplie par le technicien Neemba et le chef de maintenance, visée par le chef de maintenance, validée dans SIGTB par le chef d'exploitation. L'immobilisation n'est clôturée qu'à cette validation.</>} />
        <a href={routeDetail(VUE_IMMOBILISATIONS, immobilisationId)} className="text-sm font-medium text-texte-2 hover:underline">Retour à l'immobilisation</a>
      </div>
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {!peutEcrire && <p role="status" className="rounded-lg bg-surface-2 p-3 text-sm text-texte-2">Droit d'écriture sur la maintenance requis pour imprimer une fiche.</p>}
      {immo && (
        <Panneau titre="Immobilisation d'origine">
          <p className="text-sm text-texte-2">{engin || 'Engin'} · {CAUSES[immo.cause as keyof typeof CAUSES] ?? immo.cause} depuis le {new Date(immo.debut).toLocaleString('fr-FR')} · {immo.description}</p>
          {active && (
            <p className="mt-2 flex flex-wrap items-center gap-2 text-sm text-texte-2">
              Fiche active : <LienFiche ficheId={active.fiche_id} numero={active.numero} peutEcrire={peutEcrire} /> <EtatFiche etat={active.etat} />
              <span className="text-texte-3">(une seule par immobilisation : imprimer donne une copie du même numéro)</span>
            </p>
          )}
          {!ouverte && !active && <p className="mt-2 text-sm text-texte-2">Immobilisation {immo.statut === 'cloturee' ? 'clôturée' : 'annulée'} : aucune fiche de remise en service à imprimer.</p>}
          <label className="mt-3 flex max-w-sm flex-col text-sm font-medium text-texte-2">Destinataire de la feuille
            <input value={agent} onChange={(e) => setAgent(e.target.value)} placeholder="Technicien ou chef de maintenance (facultatif)" className={CHAMP_FENETRE} />
          </label>
          <div className="mt-3 flex flex-wrap gap-2">
            <button onClick={imprimer} disabled={!peutEcrire || occupe || (!ouverte && !active)}
              className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white disabled:opacity-50">
              <Printer className="h-4 w-4" /> {active ? 'Réimprimer (copie)' : 'Imprimer la fiche'}
            </button>
            <a href={routeSaisieRemise(active?.numero)} className="flex items-center gap-2 rounded-xl border border-bordure px-4 py-2 text-sm font-semibold text-texte-2 hover:bg-surface-2">
              <ScanLine className="h-4 w-4" /> Saisir la fiche
            </a>
          </div>
        </Panneau>
      )}
    </div>
  );
};
