import { useCallback, useEffect, useState } from 'react';
import { FilePlus2 } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { naviguer, poserAnnonce, routeDetail } from '../ui/routeur';
import { libelleRole, STATUTS_DOCUMENT, type StatutDocument } from './documents';
import { TexteErreur } from '../ui/Etats';

// Point d'entree d'un document officiel de periode (D-175) : rapport
// journalier de production (un site, un jour) et etat contradictoire Neemba
// (perimetre, periode). Le serveur (generer_document_periode) controle le
// droit d'ecriture du module, le perimetre, la periode echue, l'unicite et
// refuse une periode sans donnee validee ; l'ecran ne calcule rien.

const CHAMP = 'mt-1 w-full rounded-lg border border-stone-300 px-3 py-2 text-sm';

interface LigneDoc { id: string; reference: string; statut: StatutDocument; site: string | null; periode_du: string | null; periode_au: string | null; etape_en_attente: string | null; role_attendu: string | null }

const hier = () => { const d = new Date(); d.setUTCDate(d.getUTCDate() - 1); return d.toISOString().slice(0, 10); };
const debutMoisPrecedent = () => { const d = new Date(); d.setUTCDate(1); d.setUTCMonth(d.getUTCMonth() - 1); return d.toISOString().slice(0, 10); };
const finMoisPrecedent = () => { const d = new Date(); d.setUTCDate(0); return d.toISOString().slice(0, 10); };
const jour = (d: string | null) => (d ? new Date(`${d}T00:00:00`).toLocaleDateString('fr-FR') : '—');

export const DocumentOfficielPeriode = ({ modele, titre, description, unJour, siteObligatoire, peutGenerer }: {
  modele: string; titre: string; description: string;
  /** Un seul jour (rapport journalier) ; sinon une periode du ... au ... */
  unJour: boolean;
  /** Sans site : reserve aux profils sans affectation de site (verifie par le serveur). */
  siteObligatoire: boolean;
  peutGenerer: boolean;
}) => {
  const [sites, setSites] = useState<{ id: string; name: string }[]>([]);
  const [site, setSite] = useState('');
  const [du, setDu] = useState(unJour ? hier : debutMoisPrecedent);
  const [au, setAu] = useState(unJour ? hier : finMoisPrecedent);
  const [docs, setDocs] = useState<LigneDoc[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [enCours, setEnCours] = useState(false);

  const chargerDocs = useCallback(async () => {
    const { data, error } = await supabase.from('v_documents')
      .select('id, reference, statut, site, periode_du, periode_au, etape_en_attente, role_attendu')
      .eq('modele_code', modele).order('periode_du', { ascending: false }).order('genere_le', { ascending: false }).limit(100);
    setDocs(error ? [] : ((data ?? []) as LigneDoc[]));
  }, [modele]);

  useEffect(() => {
    supabase.from('sites').select('id, name').order('name').then(({ data }) => {
      const s = (data ?? []) as { id: string; name: string }[];
      setSites(s); if (siteObligatoire) setSite((x) => x || s[0]?.id || '');
    });
    chargerDocs();
  }, [chargerDocs, siteObligatoire]);

  const generer = async () => {
    const fin = unJour ? du : au;
    if (!du || !fin) { setErreur('Choisir la période.'); return; }
    if (siteObligatoire && !site) { setErreur('Choisir un site.'); return; }
    setEnCours(true); setErreur('');
    const { data, error } = await supabase.rpc('generer_document_periode', { p_modele: modele, p_site: site || null, p_du: du, p_au: fin });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    const r = data as { id: string; reference: string };
    poserAnnonce(`Document généré : ${r.reference}. Il attend la première étape de son circuit.`);
    naviguer(routeDetail('reports', r.id));
  };

  return (
    <div className="space-y-4">
      <Panneau titre={titre}>
        <p className="mb-3 text-sm text-stone-600">{description}</p>
        <div role="form" aria-label={`Paramètres : ${titre}`} className="grid gap-3 sm:grid-cols-4">
          <label className="text-sm">Site<select value={site} onChange={(e) => setSite(e.target.value)} className={CHAMP}>
            {!siteObligatoire && <option value="">Tous les sites de mon périmètre</option>}
            {siteObligatoire && sites.length === 0 && <option value="">Aucun site dans votre périmètre</option>}
            {sites.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}</select></label>
          <label className="text-sm">{unJour ? 'Jour' : 'Du'}<input type="date" value={du} onChange={(e) => setDu(e.target.value)} className={CHAMP} /></label>
          {!unJour && <label className="text-sm">Au<input type="date" value={au} onChange={(e) => setAu(e.target.value)} className={CHAMP} /></label>}
          <div className="flex items-end">
            {peutGenerer
              ? <button onClick={generer} disabled={enCours} className="flex items-center gap-2 rounded-lg bg-orange-800 px-3 py-2 text-sm font-semibold text-white disabled:opacity-50"><FilePlus2 className="h-4 w-4" /> Générer le document</button>
              : <p className="text-xs text-stone-500">Génération réservée à un compte ayant l'écriture sur le module.</p>}
          </div>
        </div>
        {erreur && <p role="alert" className="mt-3 rounded-lg bg-red-50 p-3 text-sm text-red-700"><TexteErreur>{erreur}</TexteErreur></p>}
      </Panneau>

      <Panneau titre="Documents émis">
        {docs === null ? <p role="status" className="text-sm text-stone-500">Chargement…</p>
          : docs.length === 0 ? <SansDonnees message="Aucun document émis" />
            : <ul className="divide-y divide-stone-100 text-sm">{docs.map((d) => {
              const st = STATUTS_DOCUMENT[d.statut] ?? { texte: d.statut, teinte: 'gris' as const };
              return (
                <li key={d.id} className="flex flex-wrap items-center justify-between gap-2 py-2">
                  <div>
                    <a href={routeDetail('reports', d.id)} className="font-semibold text-orange-800 hover:underline">{d.reference}</a>
                    <span className="block text-xs text-stone-500">{d.site ?? 'Tous les sites'} · {d.periode_du === d.periode_au ? jour(d.periode_du) : `du ${jour(d.periode_du)} au ${jour(d.periode_au)}`}
                      {d.etape_en_attente ? ` · attend : ${d.etape_en_attente} (${libelleRole(d.role_attendu)})` : ''}</span>
                  </div>
                  <Puce teinte={st.teinte}>{st.texte}</Puce>
                </li>
              );
            })}</ul>}
      </Panneau>
    </div>
  );
};
