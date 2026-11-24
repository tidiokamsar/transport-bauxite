import { useCallback, useEffect, useState } from 'react';
import { Printer } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { PageDetail } from '../ui/PageDetail';
import { Historique } from '../ui/Historique';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { naviguer, poserAnnonce, routeDetail } from '../ui/routeur';
import type { EvenementHistorique } from '../ui/evenements';
import { DocumentImprimable, type Payload } from './DocumentImprimable';
import { ActionsDocument } from './ActionsDocument';
import { FAMILLES, libelleRole, STATUTS_DOCUMENT, type StatutDocument } from './documents';

// Page d'un document officiel de periode (D-146) : circuit avec l'etape en
// attente et le role attendu, actions (viser, signer, refuser, renvoyer,
// retour du papier signe, controle, archivage, correction par nouvelle
// version, reimpression), apercu imprimable et historique. Lecture par
// document_payload et v_documents (perimetre du lecteur) ; toute decision
// passe par les fonctions serveur du moteur D-137.

interface LigneDocument {
  id: string; reference: string; statut: StatutDocument; module: string | null; site: string | null;
  periode_du: string | null; periode_au: string | null; hash_final: string | null;
  original_id: string | null; remplace_par: string | null;
  etape_en_attente: string | null; etape_type: string | null; role_attendu: string | null; cachet_attendu: string | null;
}
interface Journal { id: number; action: string; motif: string | null; auteur: string | null; le: string }

const LIBELLES_JOURNAL: Record<string, string> = {
  genere: 'Document généré', corrige: 'Nouvelle version générée', signature: 'Étape visée ou signée', refuse: 'Étape refusée',
  retour_correction: 'Renvoyé en correction', retour_recu: 'Retour du papier signé rattaché',
  controle_conforme: 'Retour contrôlé conforme', controle_refuse: 'Retour refusé au contrôle',
  archive: 'Document archivé', annule: 'Document annulé', remplace: 'Remplacé par une nouvelle version',
  reimpression: 'Copie réimprimée', impression: 'Imprimé', telechargement: 'Téléchargé',
  pdf_produit: 'PDF original produit et archivé (serveur)',
};
const jour = (d: string | null) => (d ? new Date(`${d}T00:00:00`).toLocaleDateString('fr-FR') : '—');

export const PageDocument = ({ id, vue = 'reports', module = 'Rapports' }: { id: string; vue?: string; module?: string }) => {
  const { hasPermission } = useAuth();
  const [ligne, setLigne] = useState<LigneDocument | null>(null);
  const [payload, setPayload] = useState<Payload | null>(null);
  const [journal, setJournal] = useState<EvenementHistorique[] | null>(null);
  const [chargement, setChargement] = useState(true);
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [apercu, setApercu] = useState(false);
  const [copie, setCopie] = useState<number | null>(null);

  const charger = useCallback(async () => {
    const [l, p, j] = await Promise.all([
      supabase.from('v_documents').select('id, reference, statut, module, site, periode_du, periode_au, hash_final, original_id, remplace_par, etape_en_attente, etape_type, role_attendu, cachet_attendu')
        .eq('id', id).maybeSingle(),
      supabase.rpc('document_payload', { p_document: id }),
      supabase.from('documents_journal').select('id, action, motif, auteur, le').eq('document_id', id).order('le', { ascending: false }),
    ]);
    setErreur(l.error?.message ?? p.error?.message ?? '');
    setLigne((l.data ?? null) as LigneDocument | null);
    setPayload((p.data ?? null) as Payload | null);
    setJournal(j.error ? [] : ((j.data ?? []) as Journal[]).map((x) => ({
      id: `j${x.id}`, le: x.le, libelle: LIBELLES_JOURNAL[x.action] ?? x.action, motif: x.motif, auteur: x.auteur, source: 'documents_journal',
    })));
    setChargement(false);
  }, [id]);
  useEffect(() => { charger(); }, [charger]);

  const st = ligne ? STATUTS_DOCUMENT[ligne.statut] ?? { texte: ligne.statut, teinte: 'gris' as const } : null;
  const peutEcrire = ligne?.module ? hasPermission(ligne.module, 'create') || hasPermission(ligne.module, 'edit') : false;
  const circuit = (payload as (Payload & { circuit: { ordre: number; libelle: string; role: string; type: string; cachet?: string; etat: string; obligatoire?: boolean }[] }) | null)?.circuit ?? [];

  return (
    <>
      <PageDetail vue={vue} module={module} reference={ligne?.reference ?? 'Document'}
        titre={payload?.modele.nom} statut={st ? { libelle: st.texte, teinte: st.teinte } : null}
        chargement={chargement} erreur={erreur} introuvable={!chargement && !ligne && !erreur}
        resume={ligne && (
          <p className="text-sm text-texte-2">
            {FAMILLES[payload?.famille ?? ''] ?? payload?.famille} · site {ligne.site ?? 'tous'} · période du {jour(ligne.periode_du)} au {jour(ligne.periode_au)}
            {payload ? ` · modèle ${payload.modele.code} v${payload.modele.version}` : ''}{(payload?.version ?? 1) > 1 ? ` · version ${payload?.version}` : ''}
          </p>
        )}
        onglets={[
          { id: 'circuit', libelle: 'Circuit et actions', contenu: (
            <div className="space-y-4">
              {message && <p role="status" className="rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}
              <Panneau titre="Circuit de validation" action={
                <button onClick={() => { setCopie(null); setApercu(true); }} className="flex items-center gap-1 rounded-lg border border-bordure-forte px-3 py-1.5 text-sm"><Printer className="h-4 w-4" /> Aperçu / imprimer</button>
              }>
                {ligne?.etape_en_attente
                  ? <p className="mb-3 rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">En attente : <b>{ligne.etape_en_attente}</b> ({ligne.etape_type === 'visa' ? 'visa' : 'signature'}), rôle attendu : <b>{libelleRole(ligne.role_attendu)}</b>{ligne.cachet_attendu && ligne.cachet_attendu !== 'aucun' ? `, cachet ${ligne.cachet_attendu === 'physique' ? 'physique' : 'électronique interne'} exigé` : ''}.</p>
                  : ligne?.statut === 'attente_retour' ? <p className="mb-3 rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">Signé : déposer le scan du papier signé et cacheté, puis le rattacher. L'archivage exige ce retour et son contrôle conforme.</p>
                    : null}
                {circuit.length === 0 ? <SansDonnees message="Aucune étape" /> : (
                  <ol className="space-y-1 text-sm">
                    {circuit.map((e) => (
                      <li key={e.ordre} className="flex flex-wrap items-center gap-2">
                        <span className="font-semibold">{e.ordre}. {e.libelle}</span>
                        <span className="text-texte-3">{libelleRole(e.role)} · {e.type === 'visa' ? 'visa' : 'signature'}{e.cachet && e.cachet !== 'aucun' ? ` · cachet ${e.cachet === 'physique' ? 'physique' : 'électronique interne'}` : ''}</span>
                        <Puce teinte={e.etat === 'signe' ? 'vert' : e.etat === 'en_attente' ? 'gris' : 'rouge'}>{e.etat === 'signe' ? 'fait' : e.etat === 'en_attente' ? 'en attente' : e.etat === 'refuse' ? 'refusé' : 'renvoyé'}</Puce>
                      </li>
                    ))}
                  </ol>
                )}
                {ligne?.original_id && <p className="mt-2 text-xs"><a className="text-action-doux-texte hover:underline" href={routeDetail(vue, ligne.original_id)}>Version précédente</a></p>}
                {ligne?.remplace_par && <p className="mt-2 text-xs"><a className="text-action-doux-texte hover:underline" href={routeDetail(vue, ligne.remplace_par)}>Nouvelle version</a></p>}
              </Panneau>
              {ligne && (
                <Panneau titre="Actions">
                  <ActionsDocument doc={{ id: ligne.id, statut: ligne.statut, hash_final: ligne.hash_final }} peutEcrire={peutEcrire}
                    onFait={(m, nouveau) => {
                      // Correction : la nouvelle version a sa propre page.
                      if (nouveau && nouveau !== id) { poserAnnonce(m); naviguer(routeDetail(vue, nouveau)); return; }
                      setMessage(m); charger();
                    }}
                    onCopie={(c) => { setCopie(c); setApercu(true); }} />
                </Panneau>
              )}
            </div>
          ) },
          { id: 'historique', libelle: 'Historique', compte: journal?.length ?? null, contenu: <Historique evenements={journal} source="documents_journal" /> },
        ]} />
      {apercu && <DocumentImprimable key={`${id}-${copie ?? 0}`} documentId={id} copie={copie} onFermer={() => { setApercu(false); setCopie(null); }} />}
    </>
  );
};
