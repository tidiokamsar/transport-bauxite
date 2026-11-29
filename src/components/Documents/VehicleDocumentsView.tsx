import { useCallback, useEffect, useMemo, useState } from 'react';
import { Archive, Edit, Plus, RefreshCw, Search } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { formatNombre } from '../Dashboard/indicateurs';
import { TYPES_DOCUMENT, etatEcheance } from '../Vehicles/flotte';
import { PageDocumentVehicule, type DocumentVehicule } from './PageDocumentVehicule';
import { naviguer, routeModifier, routeNouveau, useRoute } from '../ui/routeur';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';

// Documents des vehicules (D-062) : assurances, cartes grises, visites
// techniques. Les alertes d'expiration (expires ou sous 30 jours) viennent
// du serveur (v_documents_vehicule_a_renouveler), dates du registre
// comprises ; un document remplace par un plus recent n'alerte plus.
// Metadonnees seulement : pas de fichier joint (stockage indisponible).

interface Ligne extends DocumentVehicule { vehicle: { registration: string; brand_model: string } | null }
interface Alerte { cle: string; vehicle_id: string; registration: string; type: string; libelle: string; reference: string | null; expire_le: string; jours_restants: number; origine: string }

export const VehicleDocumentsView = () => {
  const { hasPermission, profile } = useAuth();
  const peutEcrire = hasPermission('vehicles', 'create') || hasPermission('vehicles', 'edit') || profile?.role === 'admin';
  const [documents, setDocuments] = useState<Ligne[] | null>(null);
  const [alertes, setAlertes] = useState<Alerte[]>([]);
  const [recherche, setRecherche] = useState('');
  const [filtreType, setFiltreType] = useState('');
  const [archives, setArchives] = useState(false);
  // Document d'engin en page dediee (lot T4) : /flotte/documents/nouveau et
  // /flotte/documents/<id>/modifier.
  const route = useRoute();
  const pageDocument = route.vue === 'documents' && (route.mode === 'nouveau' || route.mode === 'modifier');
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const [d, a] = await Promise.all([
      supabase.from('vehicle_documents')
        .select('id, vehicle_id, document_type, document_name, reference_number, issue_date, expiry_date, status, provider, cost, notes, vehicle:vehicles(registration, brand_model)')
        .order('expiry_date', { ascending: true, nullsFirst: false }),
      supabase.from('v_documents_vehicule_a_renouveler').select('cle, vehicle_id, registration, type, libelle, reference, expire_le, jours_restants, origine').order('expire_le'),
    ]);
    setErreur(d.error?.message ?? a.error?.message ?? '');
    setDocuments((d.data ?? []) as unknown as Ligne[]);
    setAlertes((a.data ?? []) as Alerte[]);
    setHeure(new Date());
  }, []);
  // Relecture a l'arrivee et au retour d'une page de saisie (meme composant monte).
  useEffect(() => { charger(); }, [charger, route.mode]);

  const aujourdhui = useMemo(() => new Date(), []);
  const liste = useMemo(() => (documents ?? []).filter((d) => {
    const t = recherche.trim().toLowerCase();
    return (archives || d.status !== 'archived') && (!filtreType || d.document_type === filtreType)
      && (!t || d.document_name.toLowerCase().includes(t) || (d.reference_number ?? '').toLowerCase().includes(t)
        || (d.vehicle?.registration ?? '').toLowerCase().includes(t));
  }), [documents, recherche, filtreType, archives]);
  const expires = alertes.filter((a) => a.jours_restants < 0).length;

  const archiver = async (d: Ligne) => {
    // Archivage motive par archiver_document_vehicule (lot T2, D-200 proposee).
    const motif = window.prompt(`Archiver « ${d.document_name} » ? Il ne comptera plus dans les alertes.\nMotif de l'archivage (obligatoire, conservé au journal) :`);
    if (motif === null) return;
    if (!motif.trim()) { setErreur('Motif de l\'archivage obligatoire.'); return; }
    const { error } = await supabase.rpc('archiver_document_vehicule', { p_id: d.id, p_motif: motif.trim() });
    if (error) { setErreur(error.message); return; }
    charger();
  };

  if (pageDocument) {
    const edite = route.mode === 'modifier' ? (documents ?? []).find((x) => x.id === route.id) : undefined;
    return (
      <PageDocumentVehicule key={edite?.id ?? 'nouveau'} document={edite as DocumentVehicule | undefined}
        chargement={route.mode === 'modifier' && documents === null}
        erreurChargement={route.mode === 'modifier' && documents !== null && !edite ? 'Document introuvable ou hors de vos sites autorisés.' : undefined} />
    );
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <h2 className="text-2xl font-black text-texte">Documents des véhicules</h2>
          <p className="text-texte-3">Assurances, cartes grises, visites techniques et autorisations ; alertes d'expiration à 30 jours</p>
        </div>
        <div className="flex gap-2">
          <button onClick={charger} className="flex items-center gap-2 rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
          {peutEcrire && <button onClick={() => naviguer(routeNouveau('documents'))} className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white shadow"><Plus className="h-4 w-4" /> Nouveau document</button>}
        </div>
      </div>
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}

      <Panneau titre={`À renouveler (${alertes.length}${expires ? `, dont ${expires} expiré${expires > 1 ? 's' : ''}` : ''})`}>
        {alertes.length === 0 ? <SansDonnees message="Aucun document expiré ou expirant sous 30 jours" /> :
          <ul className="divide-y divide-bordure text-sm">{alertes.map((a) => <li key={a.cle} className="flex flex-wrap items-center gap-2 py-2">
            <b>{a.registration}</b> · {TYPES_DOCUMENT[a.type] ?? a.type} « {a.libelle} »{a.reference ? ` (${a.reference})` : ''} ·
            {a.jours_restants < 0 ? <Puce teinte="rouge">Expiré depuis {-a.jours_restants} j</Puce> : a.jours_restants === 0 ? <Puce teinte="rouge">Expire aujourd'hui</Puce> : <Puce teinte="orange">Expire dans {a.jours_restants} j</Puce>}
            {a.origine === 'registre' && <span className="text-xs text-texte-3">date saisie au registre, sans document enregistré</span>}
          </li>)}</ul>}
        <Provenance source="documents des véhicules et dates du registre (calcul serveur à la date du jour)" heure={heure} />
      </Panneau>

      <Panneau titre={`Registre des documents (${liste.length})`}>
        <div className="mb-3 flex flex-wrap items-center gap-2">
          <div className="relative min-w-[220px] flex-1">
            <Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-texte-3" />
            <input value={recherche} onChange={(e) => setRecherche(e.target.value)} placeholder="Nom, référence ou immatriculation" aria-label="Rechercher un document" className="w-full rounded-lg border border-bordure-forte py-2 pl-9 pr-3 text-sm" />
          </div>
          <select value={filtreType} onChange={(e) => setFiltreType(e.target.value)} aria-label="Filtrer par type" className="rounded-lg border border-bordure-forte px-3 py-2 text-sm">
            <option value="">Tous les types</option>{Object.entries(TYPES_DOCUMENT).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
          </select>
          <label className="flex items-center gap-1 text-sm"><input type="checkbox" checked={archives} onChange={(e) => setArchives(e.target.checked)} /> Afficher les archivés</label>
        </div>
        {documents === null ? <p className="text-sm text-texte-3">Chargement…</p> : liste.length === 0 ? <SansDonnees message="Aucun document" /> : (
          <div className="overflow-x-auto">
            <table className={TABLEAU}>
              <thead><tr className="border-b border-bordure text-left text-texte-3">
                <th className={ENTETE_COLONNE}>Véhicule</th><th className={ENTETE_COLONNE}>Type</th><th className={ENTETE_COLONNE}>Document</th>
                <th className={ENTETE_COLONNE}>Échéance</th><th className={ENTETE_COLONNE}>État</th><th className={`${ENTETE_COLONNE} text-right`}>Coût</th><th className={ENTETE_COLONNE} />
              </tr></thead>
              <tbody>{liste.map((d) => { const e = etatEcheance(d.expiry_date, aujourdhui, d.status === 'archived'); return (
                <tr key={d.id} className={LIGNE_TABLEAU}>
                  <td className={`${CELLULE} font-semibold`}>{d.vehicle?.registration ?? '—'}</td>
                  <td className={CELLULE}>{TYPES_DOCUMENT[d.document_type] ?? d.document_type}</td>
                  <td className={CELLULE}>{d.document_name}{(d.reference_number || d.provider) && <span className="block text-xs text-texte-3">{[d.reference_number, d.provider].filter(Boolean).join(' · ')}</span>}</td>
                  <td className={CELLULE}>{d.expiry_date ? new Date(`${d.expiry_date}T00:00:00`).toLocaleDateString('fr-FR') : '—'}</td>
                  <td className={CELLULE}><Puce teinte={e.teinte}>{e.texte}</Puce></td>
                  <td className={`${CELLULE} text-right`}>{d.cost === null ? '—' : formatNombre(Number(d.cost))}</td>
                  <td className={`${CELLULE} text-right`}>{peutEcrire && d.status !== 'archived' && <span className="inline-flex gap-1">
                    <button onClick={() => naviguer(routeModifier('documents', d.id))} aria-label={`Modifier ${d.document_name}`} className="rounded p-1 text-texte-3 hover:bg-surface-2"><Edit className="h-4 w-4" /></button>
                    <button onClick={() => archiver(d)} aria-label={`Archiver ${d.document_name}`} className="rounded p-1 text-texte-3 hover:bg-surface-2"><Archive className="h-4 w-4" /></button>
                  </span>}</td>
                </tr>); })}</tbody>
            </table>
          </div>
        )}
      </Panneau>

    </div>
  );
};
