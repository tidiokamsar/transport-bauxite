import { useEffect, useMemo, useState } from 'react';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { ChampPage, PageFormulaire, SectionFormulaire } from '../ui/PageFormulaire';
import { routeListe } from '../ui/routeur';
import { supabase } from '../../lib/supabase';
import { TYPES_DOCUMENT } from '../Vehicles/flotte';
import { entierOuNull } from '../../lib/formulaires';

// Saisie des metadonnees d'un document de vehicule (D-062), en pleine page
// (lot T4 restes : PageFormulaire et garde des changements non enregistres ;
// /flotte/documents/nouveau et /flotte/documents/<id>/modifier). Pas de
// fichier joint : la reference de la piece suffit. L'etat d'expiration est
// calcule a la lecture depuis la date d'echeance. Aucune valeur par defaut
// inventee. Ecriture par la fonction serveur definir_document_vehicule (lot
// T2, D-200 proposee) : perimetre de l'engin, motif obligatoire pour
// modifier un document enregistre, journal.

export interface DocumentVehicule {
  id: string; vehicle_id: string; document_type: string; document_name: string; reference_number: string | null;
  issue_date: string | null; expiry_date: string | null; status: string; provider: string | null; cost: number | null;
  notes: string | null;
}

const saisieDe = (d?: DocumentVehicule) => ({
  vehicle_id: d?.vehicle_id ?? '', document_type: d?.document_type ?? '', document_name: d?.document_name ?? '',
  reference_number: d?.reference_number ?? '', issue_date: d?.issue_date ?? '', expiry_date: d?.expiry_date ?? '',
  provider: d?.provider ?? '', cost: d?.cost === null || d?.cost === undefined ? '' : String(d.cost), notes: d?.notes ?? '',
});

export const PageDocumentVehicule = ({ document, chargement, erreurChargement }: {
  document?: DocumentVehicule; chargement?: boolean; erreurChargement?: string;
}) => {
  const [motif, setMotif] = useState('');
  const [vehicules, setVehicules] = useState<{ id: string; registration: string; brand_model: string }[]>([]);
  const origine = useMemo(() => saisieDe(document), [document]);
  const [f, setF] = useState(origine);
  useEffect(() => { setF(origine); setMotif(''); }, [origine]);

  useEffect(() => {
    supabase.from('vehicles').select('id, registration, brand_model').neq('status', 'sold').order('registration')
      .then(({ data }) => setVehicules((data ?? []) as { id: string; registration: string; brand_model: string }[]));
  }, []);

  const poser = (k: keyof typeof f, v: string) => setF({ ...f, [k]: v });
  // Cout en GNF entiers (colonne bigint, D-078) : decimales refusees, pas arrondies.
  const lectureCout = entierOuNull(f.cost, 'Coût (GNF)');
  const cout = lectureCout.valeur;
  const modifie = JSON.stringify(f) !== JSON.stringify(origine) || motif.trim() !== '';

  const erreurs: string[] = [];
  if (!f.vehicle_id) erreurs.push('Véhicule obligatoire.');
  if (!f.document_type) erreurs.push('Type obligatoire.');
  if (!f.document_name.trim()) erreurs.push('Nom du document obligatoire.');
  if (lectureCout.erreur) erreurs.push(lectureCout.erreur);
  else if (cout !== null && cout < 0) erreurs.push('Coût positif attendu.');
  if (f.issue_date && f.expiry_date && f.expiry_date < f.issue_date) erreurs.push("L'échéance doit suivre la date d'émission.");
  if (document && !motif.trim()) erreurs.push('Motif de la modification obligatoire.');

  const enregistrer = async (): Promise<{ erreur: string } | { vers: string }> => {
    const corps = {
      vehicle_id: f.vehicle_id, document_type: f.document_type, document_name: f.document_name.trim(),
      reference_number: f.reference_number.trim() || null, issue_date: f.issue_date || null, expiry_date: f.expiry_date || null,
      provider: f.provider.trim() || null, cost: cout, notes: f.notes.trim() || null,
    };
    const { error } = await supabase.rpc('definir_document_vehicule', {
      p_id: document?.id ?? null, p_donnees: corps, p_motif: document ? motif.trim() : null,
    });
    return error ? { erreur: error.message } : { vers: routeListe('documents') };
  };

  return (
    <PageFormulaire vue="documents" module="Documents d'engins" titre={document ? 'Modifier le document' : 'Nouveau document'}
      modifie={modifie} erreurs={erreurs} onSoumettre={enregistrer} libelleSoumettre="Enregistrer"
      chargement={chargement} erreurChargement={erreurChargement}
      description="Pièce jointe indisponible tant que le stockage de fichiers n'est pas installé : noter la référence de la pièce.">
      <SectionFormulaire titre="Document">
        <ChampPage libelle="Véhicule *" className="sm:col-span-2">
          <select value={f.vehicle_id} onChange={(e) => poser('vehicle_id', e.target.value)} className={CHAMP_FENETRE}>
            <option value="">Choisir</option>{vehicules.map((v) => <option key={v.id} value={v.id}>{v.registration} · {v.brand_model}</option>)}
          </select>
        </ChampPage>
        <ChampPage libelle="Type *">
          <select value={f.document_type} onChange={(e) => poser('document_type', e.target.value)} className={CHAMP_FENETRE}>
            <option value="">Choisir</option>{Object.entries(TYPES_DOCUMENT).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
          </select>
        </ChampPage>
        <ChampPage libelle="Nom du document *"><input value={f.document_name} onChange={(e) => poser('document_name', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Référence de la pièce"><input value={f.reference_number} onChange={(e) => poser('reference_number', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Émetteur"><input value={f.provider} onChange={(e) => poser('provider', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
      </SectionFormulaire>
      <SectionFormulaire titre="Validité et coût">
        <ChampPage libelle="Date d'émission"><input type="date" value={f.issue_date} onChange={(e) => poser('issue_date', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Date d'expiration"><input type="date" value={f.expiry_date} onChange={(e) => poser('expiry_date', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Coût (GNF)"><input inputMode="decimal" value={f.cost} onChange={(e) => poser('cost', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        <ChampPage libelle="Notes" className="sm:col-span-2"><textarea rows={2} value={f.notes} onChange={(e) => poser('notes', e.target.value)} className={CHAMP_FENETRE} /></ChampPage>
        {document && (
          <ChampPage libelle="Motif de la modification *" className="sm:col-span-2" aide="Conservé au journal du document.">
            <textarea rows={2} value={motif} onChange={(e) => setMotif(e.target.value)} className={CHAMP_FENETRE} />
          </ChampPage>
        )}
      </SectionFormulaire>
    </PageFormulaire>
  );
};
