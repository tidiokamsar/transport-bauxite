import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { ListePieces } from '../ui/PiecesJointes';
import { imageCachet } from './documents';

// Registre des cachets autorises et delegations de signature (D-131),
// reserve a l'administrateur. Chaque cachet est lie a un responsable
// habilite, des types de documents et une periode ; toute utilisation est
// journalisee. Une delegation est limitee dans le temps et tracee.

interface Cachet {
  id: string; libelle: string; organisation: string; service: string | null;
  responsable: string | null; types_documents: string[]; valide_du: string; valide_au: string | null;
  actif: boolean; cree_le: string; motif_retrait: string | null; piece_id: string | null;
  type_cachet: string; image_svg: string | null; note: string | null; retire_le: string | null;
}
interface Profil { id: string; full_name: string | null; role: string }
interface Delegation {
  id: string; delegant: string; delegataire: string; role_delegue: string;
  du: string; au: string | null; actif: boolean; motif: string | null; motif_retrait: string | null;
}

const date = (d: string | null) => (d ? new Date(d.length === 10 ? `${d}T00:00:00` : d).toLocaleDateString('fr-FR') : '—');

export const CachetsAdmin = () => {
  const [cachets, setCachets] = useState<Cachet[] | null>(null);
  const [profils, setProfils] = useState<Profil[]>([]);
  const [delegations, setDelegations] = useState<Delegation[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [enCours, setEnCours] = useState(false);
  const [libelle, setLibelle] = useState('');
  const [service, setService] = useState('');
  const [responsable, setResponsable] = useState('');
  const [types, setTypes] = useState('');
  const [du, setDu] = useState(new Date().toISOString().slice(0, 10));
  const [au, setAu] = useState('');
  const [motifRetrait, setMotifRetrait] = useState('');
  const [delegataire, setDelegataire] = useState('');
  const [roleDelegue, setRoleDelegue] = useState('director');
  const [finDelegation, setFinDelegation] = useState('');
  const [motifDelegation, setMotifDelegation] = useState('');
  const [imagePour, setImagePour] = useState<string | null>(null);
  const [edition, setEdition] = useState<{ id: string; responsable: string; types: string; du: string; au: string; motif: string } | null>(null);

  const charger = useCallback(async () => {
    const [c, p, d] = await Promise.all([
      supabase.from('documents_cachets').select('id, libelle, organisation, service, responsable, types_documents, valide_du, valide_au, actif, cree_le, motif_retrait, piece_id, type_cachet, image_svg, note, retire_le').order('cree_le', { ascending: false }),
      supabase.from('profiles').select('id, full_name, role').eq('status', 'active').order('full_name'),
      supabase.from('documents_delegations').select('id, delegant, delegataire, role_delegue, du, au, actif, motif, motif_retrait').order('cree_le', { ascending: false }),
    ]);
    setErreur(c.error?.message ?? '');
    setCachets(c.error ? [] : ((c.data ?? []) as Cachet[]));
    setProfils(p.error ? [] : ((p.data ?? []) as Profil[]));
    setDelegations(d.error ? [] : ((d.data ?? []) as Delegation[]));
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const enregistrer = async () => {
    if (!libelle.trim() || !responsable) { setErreur('Libellé et responsable habilité obligatoires.'); return; }
    setEnCours(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('enregistrer_cachet', {
      p_libelle: libelle.trim(), p_service: service.trim() || null, p_responsable: responsable,
      p_types: types.split(',').map((x) => x.trim()).filter(Boolean),
      p_valide_du: du, p_valide_au: au || null,
    });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setLibelle(''); setService(''); setResponsable(''); setTypes(''); setAu('');
    setMessage('Cachet enregistré.'); charger();
  };

  const retirer = async (id: string) => {
    if (motifRetrait.trim().length < 5) { setErreur('Motif de retrait obligatoire (5 caractères au moins).'); return; }
    setEnCours(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('retirer_cachet', { p_cachet: id, p_motif: motifRetrait.trim() });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setMotifRetrait(''); setMessage('Cachet retiré.'); charger();
  };

  const modifier = async () => {
    if (!edition) return;
    if (!edition.responsable || edition.motif.trim().length < 5) { setErreur('Responsable et motif (5 caractères au moins) obligatoires.'); return; }
    setEnCours(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('modifier_cachet', {
      p_cachet: edition.id, p_responsable: edition.responsable,
      p_types: edition.types.split(',').map((x) => x.trim()).filter(Boolean),
      p_valide_du: edition.du, p_valide_au: edition.au || null, p_motif: edition.motif.trim(),
    });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setEdition(null); setMessage('Cachet modifié (journalisé).'); charger();
  };

  const associerImage = async (cachetId: string) => {
    setEnCours(true); setErreur(''); setMessage('');
    const { data, error } = await supabase.from('pieces_jointes')
      .select('id').eq('objet_type', 'cachet').eq('objet_id', cachetId).is('annule_le', null)
      .order('depose_le', { ascending: false }).limit(1);
    if (error || !data?.[0]) { setEnCours(false); setErreur('Déposer d’abord l’image du cachet.'); return; }
    const { error: e } = await supabase.rpc('associer_piece_cachet', { p_cachet: cachetId, p_piece: data[0].id });
    setEnCours(false);
    if (e) { setErreur(e.message); return; }
    setImagePour(null); setMessage('Image du cachet associée.'); charger();
  };

  const deleguer = async () => {
    if (!delegataire || !finDelegation || motifDelegation.trim().length < 5) {
      setErreur('Délégué, date de fin et motif (5 caractères) obligatoires.'); return;
    }
    setEnCours(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('deleguer_signature', {
      p_delegataire: delegataire, p_role: roleDelegue,
      p_du: new Date().toISOString().slice(0, 10), p_au: finDelegation, p_motif: motifDelegation.trim(),
    });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setDelegataire(''); setFinDelegation(''); setMotifDelegation('');
    setMessage('Délégation enregistrée.'); charger();
  };

  const retirerDelegation = async (id: string) => {
    if (motifRetrait.trim().length < 5) { setErreur('Motif de retrait obligatoire (5 caractères au moins).'); return; }
    setEnCours(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('retirer_delegation', { p_delegation: id, p_motif: motifRetrait.trim() });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setMotifRetrait(''); setMessage('Délégation retirée.'); charger();
  };

  return (
    <div className="space-y-4">
      <Panneau titre="Cachets autorisés (administrateur)">
        <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
          <label className="text-sm">Libellé
            <input value={libelle} onChange={(e) => setLibelle(e.target.value)} className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2" />
          </label>
          <label className="text-sm">Service
            <input value={service} onChange={(e) => setService(e.target.value)} className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2" />
          </label>
          <label className="text-sm">Responsable habilité
            <select value={responsable} onChange={(e) => setResponsable(e.target.value)} className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2">
              <option value="">Choisir</option>
              {profils.map((p) => <option key={p.id} value={p.id}>{p.full_name ?? p.id} ({p.role})</option>)}
            </select>
          </label>
          <label className="text-sm">Types autorisés (codes séparés par des virgules)
            <input value={types} onChange={(e) => setTypes(e.target.value)} placeholder="ETAT-CBG, RAPPORT-PROD" className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2" />
          </label>
          <label className="text-sm">Valide du
            <input type="date" value={du} onChange={(e) => setDu(e.target.value)} className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2" />
          </label>
          <label className="text-sm">Valide au
            <input type="date" value={au} onChange={(e) => setAu(e.target.value)} className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2" />
          </label>
          <div className="flex items-end">
            <button onClick={enregistrer} disabled={enCours} className="rounded-lg bg-orange-800 px-3 py-2 text-sm font-semibold text-white disabled:opacity-50">Enregistrer le cachet</button>
          </div>
        </div>
        <p className="mt-2 text-xs text-stone-500">Un cachet scanné n'est jamais utilisable librement : il est lié à un responsable, des types de documents et une période. Déposer l'image dans les pièces du cachet, puis l'associer.</p>

        {erreur && <p role="alert" className="mt-3 rounded-lg bg-red-50 p-3 text-sm text-red-700">{erreur}</p>}
        {message && <p role="status" className="mt-3 rounded-lg bg-green-50 p-3 text-sm text-green-800">{message}</p>}

        {cachets === null ? <p role="status" className="mt-3 text-sm text-stone-500">Chargement…</p>
          : cachets.length === 0 ? <SansDonnees message="Aucun cachet enregistré" />
            : (
              <div className="mt-3 overflow-x-auto">
                <table className="w-full text-sm" aria-label="Cachets autorisés">
                  <thead><tr className="border-b border-stone-200 text-left text-stone-500">
                    <th className="py-2">Aperçu</th><th>Libellé</th><th>Service</th><th>Responsable</th><th>Types</th><th>Validité</th><th>État</th><th>Action</th>
                  </tr></thead>
                  <tbody>{cachets.map((c) => (
                    <tr key={c.id} className="border-b border-stone-100 align-top">
                      <td className="py-1.5">{c.image_svg ? <img src={imageCachet(c.image_svg)} alt={`Aperçu : ${c.libelle}`} className="h-20 w-20" /> : <span className="text-xs text-stone-500">{c.type_cachet === 'physique' ? 'Physique' : '—'}</span>}</td>
                      <td className="py-1.5">{c.libelle}<span className="block text-xs text-stone-500">{c.organisation} · {c.type_cachet === 'electronique_interne' ? 'électronique interne' : 'physique'}</span>{c.note && <span className="block text-xs text-amber-800">{c.note}</span>}</td>
                      <td>{c.service ?? '—'}</td>
                      <td>{profils.find((p) => p.id === c.responsable)?.full_name ?? c.responsable ?? '—'}</td>
                      <td className="text-xs">{c.types_documents.join(', ') || 'aucun (sans usage)'}</td>
                      <td>{date(c.valide_du)} → {c.valide_au ? date(c.valide_au) : 'sans fin'}</td>
                      <td><Puce teinte={c.actif ? 'vert' : 'gris'}>{c.actif ? 'Actif' : 'Retiré'}</Puce>{!c.actif && c.motif_retrait && <span className="block text-xs">{c.motif_retrait}</span>}</td>
                      <td className="space-x-2 whitespace-nowrap">
                        {c.actif && c.type_cachet === 'physique' && <button onClick={() => setImagePour(imagePour === c.id ? null : c.id)} className="rounded border border-stone-300 px-2 py-1 text-xs">Image</button>}
                        {!c.retire_le && <button onClick={() => setEdition({ id: c.id, responsable: c.responsable ?? '', types: c.types_documents.join(', '), du: c.valide_du, au: c.valide_au ?? '', motif: '' })} className="rounded border border-stone-300 px-2 py-1 text-xs">Modifier</button>}
                        {c.actif && <button onClick={() => retirer(c.id)} disabled={enCours} className="rounded border border-red-200 px-2 py-1 text-xs text-red-700">Retirer</button>}
                      </td>
                    </tr>
                  ))}</tbody>
                </table>
              </div>
            )}

        {edition && (
          <div className="mt-3 grid gap-3 rounded-lg border border-stone-200 p-3 sm:grid-cols-2 xl:grid-cols-3" aria-label="Modifier le cachet">
            <label className="text-sm">Responsable habilité
              <select value={edition.responsable} onChange={(e) => setEdition({ ...edition, responsable: e.target.value })} className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2">
                <option value="">Choisir</option>
                {profils.map((p) => <option key={p.id} value={p.id}>{p.full_name ?? p.id} ({p.role})</option>)}
              </select>
            </label>
            <label className="text-sm sm:col-span-2">Types autorisés (codes de modèles, séparés par des virgules ; vide = aucun usage)
              <input value={edition.types} onChange={(e) => setEdition({ ...edition, types: e.target.value })} className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2" />
            </label>
            <label className="text-sm">Valide du
              <input type="date" value={edition.du} onChange={(e) => setEdition({ ...edition, du: e.target.value })} className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2" />
            </label>
            <label className="text-sm">Valide au (vide = sans fin)
              <input type="date" value={edition.au} onChange={(e) => setEdition({ ...edition, au: e.target.value })} className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2" />
            </label>
            <label className="text-sm">Motif
              <input value={edition.motif} onChange={(e) => setEdition({ ...edition, motif: e.target.value })} className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2" />
            </label>
            <div className="flex items-end gap-2">
              <button onClick={modifier} disabled={enCours} className="rounded-lg bg-orange-800 px-3 py-2 text-sm font-semibold text-white disabled:opacity-50">Enregistrer la modification</button>
              <button onClick={() => setEdition(null)} className="rounded-lg px-3 py-2 text-sm text-stone-600">Annuler</button>
            </div>
            <p className="text-xs text-stone-500 sm:col-span-2 xl:col-span-3">Un cachet électronique s'appose seulement aux étapes dont le circuit demande un cachet électronique interne ; il ne remplace jamais un cachet physique exigé.</p>
          </div>
        )}

        {imagePour && (
          <div className="mt-3 rounded-lg border border-stone-200 p-3">
            <p className="text-sm font-semibold">Image du cachet</p>
            <p className="mb-2 text-xs text-stone-500">PDF, JPEG ou PNG, 10 Mio au plus. L'image reste dans les pièces du cachet, jamais dans le document.</p>
            <ListePieces objetType="cachet" objetId={imagePour} peutDeposer />
            <button onClick={() => associerImage(imagePour)} disabled={enCours} className="mt-2 rounded-lg bg-orange-800 px-3 py-1.5 text-xs font-semibold text-white">Associer l'image déposée</button>
          </div>
        )}

        <label className="mt-3 block max-w-md text-sm">Motif de retrait
          <input value={motifRetrait} onChange={(e) => setMotifRetrait(e.target.value)} className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2" />
        </label>
      </Panneau>

      <Panneau titre="Délégations de signature (administrateur)">
        <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
          <label className="text-sm">Délégué
            <select value={delegataire} onChange={(e) => setDelegataire(e.target.value)} className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2">
              <option value="">Choisir</option>
              {profils.map((p) => <option key={p.id} value={p.id}>{p.full_name ?? p.id} ({p.role})</option>)}
            </select>
          </label>
          <label className="text-sm">Rôle délégué
            <select value={roleDelegue} onChange={(e) => setRoleDelegue(e.target.value)} className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2">
              <option value="operations_manager">Exploitation</option>
              <option value="contract_manager">Contrats</option>
              <option value="director">Direction</option>
            </select>
          </label>
          <label className="text-sm">Jusqu'au
            <input type="date" value={finDelegation} onChange={(e) => setFinDelegation(e.target.value)} className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2" />
          </label>
          <label className="text-sm">Motif
            <input value={motifDelegation} onChange={(e) => setMotifDelegation(e.target.value)} className="mt-1 w-full rounded-lg border border-stone-300 px-3 py-2" />
          </label>
        </div>
        <button onClick={deleguer} disabled={enCours} className="mt-3 rounded-lg bg-orange-800 px-3 py-2 text-sm font-semibold text-white disabled:opacity-50">Déléguer</button>
        <p className="mt-2 text-xs text-stone-500">La délégation couvre le rôle indiqué jusqu'à sa date de fin ; chaque signature reste tracée au nom du délégué, avec le rôle attendu.</p>

        {delegations === null ? <p role="status" className="mt-3 text-sm text-stone-500">Chargement…</p>
          : delegations.length === 0 ? <SansDonnees message="Aucune délégation" />
            : (
              <ul className="mt-3 space-y-2 text-sm">
                {delegations.map((d) => (
                  <li key={d.id} className="rounded-lg border border-stone-200 p-2">
                    <b>{profils.find((p) => p.id === d.delegataire)?.full_name ?? d.delegataire}</b> · rôle {d.role_delegue} · du {date(d.du)} au {date(d.au)}
                    <span className="ml-2"><Puce teinte={d.actif ? 'vert' : 'gris'}>{d.actif ? 'Active' : 'Retirée'}</Puce></span>
                    {d.motif && <span className="block text-xs text-stone-500">{d.motif}</span>}
                    {d.actif && <button onClick={() => retirerDelegation(d.id)} disabled={enCours} className="mt-1 rounded border border-red-200 px-2 py-1 text-xs text-red-700">Retirer</button>}
                  </li>
                ))}
              </ul>
            )}
      </Panneau>
    </div>
  );
};
