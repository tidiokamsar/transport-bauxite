import { useCallback, useEffect, useState } from 'react';
import { FilePlus2 } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { naviguer, poserAnnonce, routeDetail } from '../ui/routeur';
import { STATUTS_DOCUMENT, type StatutDocument } from './documents';
import { TexteErreur } from '../ui/Etats';

// Point d'entree d'un document officiel genere depuis un objet du module
// proprietaire (D-175) : facture CBG, PV d'inventaire, bon de commande, ordre
// de paiement. Le serveur (generer_document) controle le droit d'ecriture du
// module, le perimetre de site, l'etat de la source et l'unicite du document
// actif ; l'ecran ne calcule rien. Le document s'ouvre ensuite sur sa page
// (#/reports/<id>) : circuit, signature, retour du papier, archivage.

interface Doc { id: string; document_number: string; title: string; statut: StatutDocument; genere_le: string }

export const DocumentOfficielObjet = ({ modele, objetType, objetId, titre, peutGenerer, condition }: {
  modele: string; objetType: string; objetId: string; titre: string;
  /** Droit d'ecriture du module du modele (le serveur le verifie de nouveau). */
  peutGenerer: boolean;
  /** Raison pour laquelle l'objet n'est pas encore documentable (etat de la source), sinon null. */
  condition?: string | null;
}) => {
  const [docs, setDocs] = useState<Doc[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [enCours, setEnCours] = useState(false);

  const charger = useCallback(async () => {
    const { data, error } = await supabase.from('documents')
      .select('id, document_number, title, statut, genere_le')
      .eq('modele_code', modele).eq('reference_type', objetType).eq('reference_id', objetId)
      .order('genere_le', { ascending: false });
    setErreur(error ? `Documents indisponibles : ${error.message}` : '');
    setDocs(error ? [] : ((data ?? []) as Doc[]));
  }, [modele, objetType, objetId]);
  useEffect(() => { charger(); }, [charger]);

  const actif = (docs ?? []).find((d) => !['annule', 'remplace'].includes(d.statut)) ?? null;

  const generer = async () => {
    setEnCours(true); setErreur('');
    const { data, error } = await supabase.rpc('generer_document', { p_modele: modele, p_objet_type: objetType, p_objet_id: objetId });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    const r = data as { id: string; reference: string };
    poserAnnonce(`Document généré : ${r.reference}. Il attend la première étape de son circuit.`);
    naviguer(routeDetail('reports', r.id));
  };

  return (
    <Panneau titre={titre}>
      <p className="mb-3 text-sm text-stone-600">Document officiel produit sans ressaisie depuis les données validées ; il ne modifie pas l'objet. Une erreur se corrige par une nouvelle version depuis la page du document.</p>
      {peutGenerer && !actif && !condition && (
        <button onClick={generer} disabled={enCours} className="mb-3 flex items-center gap-2 rounded-lg bg-orange-800 px-3 py-2 text-sm font-semibold text-white disabled:opacity-50">
          <FilePlus2 className="h-4 w-4" /> Générer le document ({modele})
        </button>
      )}
      {condition && !actif && <p className="mb-3 rounded-lg bg-stone-50 p-3 text-sm text-stone-700">{condition}</p>}
      {!peutGenerer && !actif && !condition && <p className="mb-3 rounded-lg bg-stone-50 p-3 text-sm text-stone-700">Génération réservée à un compte ayant l'écriture sur le module.</p>}
      {erreur && <p role="alert" className="mb-3 rounded-lg bg-red-50 p-3 text-sm text-red-700"><TexteErreur>{erreur}</TexteErreur></p>}
      {docs === null ? <p role="status" className="text-sm text-stone-500">Chargement…</p>
        : docs.length === 0 ? <SansDonnees message="Aucun document émis" />
          : (
            <ul className="divide-y divide-stone-100 text-sm">
              {docs.map((d) => {
                const st = STATUTS_DOCUMENT[d.statut] ?? { texte: d.statut, teinte: 'gris' as const };
                return (
                  <li key={d.id} className="flex flex-wrap items-center justify-between gap-2 py-2">
                    <span><a href={routeDetail('reports', d.id)} className="font-semibold text-orange-800 hover:underline">{d.document_number}</a> · {d.title} · {new Date(d.genere_le).toLocaleString('fr-FR')}</span>
                    <Puce teinte={st.teinte}>{st.texte}</Puce>
                  </li>
                );
              })}
            </ul>
          )}
    </Panneau>
  );
};
