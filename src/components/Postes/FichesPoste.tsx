import { useEffect, useState } from 'react';
import { Printer } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { ApercuFeuilles } from '../Fiches/socle/ApercuFeuilles';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { Panneau, ReferentielVide } from '../ui/Panneau';
import { LIBELLE_STATUT_POSTE, VUE_POSTES, type StatutPoste } from './postes';
import { FICHES_POSTE, estTypeFichePoste, type TypeFichePoste } from './typesFichesPoste';
import { adresseCanonique } from '../ui/routeur';
import { TexteErreur } from '../ui/Etats';
import { TitreModule } from '../ui/TitreModule';

// Fiches du poste (D-174, socle D-138) : FPR (feuille de presence) et FCS
// (cloture et passation) s'impriment depuis le poste, preremplies (site,
// date, shift, poste, chef de poste). Une fiche active par poste et par
// type : une reimpression est une copie du meme numero. Le serveur
// (imprimer_fiche_poste) reste seul juge des droits, du perimetre et de
// l'etat du poste ; rien ne compte avant la saisie et la validation par une
// autre personne.

interface PosteImprimable { id: string; date_poste: string; shift_id: string; site_id: string; statut: StatutPoste }

const jour = (d: string) => new Date(`${d}T00:00:00`).toLocaleDateString('fr-FR');

export const ImpressionFichePoste = ({ posteInitial = '', typeInitial = '' }: { posteInitial?: string; typeInitial?: string }) => {
  const { hasPermission } = useAuth();
  const peutEcrire = hasPermission('planning', 'create') || hasPermission('planning', 'edit');
  const [type, setType] = useState<TypeFichePoste>(estTypeFichePoste(typeInitial) ? typeInitial : 'presence_poste');
  const [poste, setPoste] = useState(posteInitial);
  const [agent, setAgent] = useState('');
  const [postes, setPostes] = useState<PosteImprimable[] | null>(null);
  const [noms, setNoms] = useState({ shifts: new Map<string, string>(), sites: new Map<string, string>() });
  const [erreur, setErreur] = useState('');
  const [occupe, setOccupe] = useState(false);
  const [apercu, setApercu] = useState<string | null>(null);

  useEffect(() => {
    Promise.all([
      supabase.from('postes').select('id, date_poste, shift_id, site_id, statut').in('statut', ['planifie', 'ouvert', 'en_cours'])
        .order('date_poste', { ascending: false }).limit(200),
      supabase.from('work_shifts').select('id, display_name'),
      supabase.from('sites').select('id, name'),
    ]).then(([p, w, s]) => {
      const e = p.error ?? w.error ?? s.error;
      setErreur(e ? `Postes indisponibles : ${e.message}` : '');
      setPostes(p.error ? [] : ((p.data ?? []) as PosteImprimable[]));
      setNoms({
        shifts: new Map(((w.data ?? []) as { id: string; display_name: string }[]).map((x) => [x.id, x.display_name])),
        sites: new Map(((s.data ?? []) as { id: string; name: string }[]).map((x) => [x.id, x.name])),
      });
    });
  }, []);

  const libellePoste = (p: PosteImprimable) =>
    `${jour(p.date_poste)} · ${noms.shifts.get(p.shift_id) ?? 'Shift'} · ${noms.sites.get(p.site_id) ?? 'Site'} (${LIBELLE_STATUT_POSTE[p.statut] ?? p.statut})`;

  const imprimer = async () => {
    setOccupe(true); setErreur('');
    const { data, error } = await supabase.rpc('imprimer_fiche_poste', {
      p_type: type, p_poste_id: poste, p_agent: agent.trim() || null, p_motif: null,
    });
    setOccupe(false);
    if (error || !data) { setErreur(error?.message ?? 'Impression refusée.'); return; }
    setApercu((data as { fiche_id: string }).fiche_id);
  };

  if (apercu) return <ApercuFeuilles ids={[apercu]} onFermer={() => setApercu(null)} pleinePage />;
  return (
    <div className="space-y-5">
      <div>
        <TitreModule balise="h1" titre="Imprimer une fiche de poste" sousTitre={<>Feuille de présence (FPR) ou clôture et passation (FCS), préremplie depuis le poste : site, date, shift et chef de poste.</>} />
        <a href={adresseCanonique(`#/${VUE_POSTES}`)} className="text-sm font-medium text-texte-2 hover:underline">Retour au module</a>
      </div>
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {!peutEcrire && <p role="status" className="rounded-lg bg-surface-2 p-3 text-sm text-texte-2">Droit d'écriture sur la planification requis pour imprimer une fiche de poste.</p>}
      {postes !== null && postes.length === 0 && !erreur && (
        <ReferentielVide>Aucun poste planifié, ouvert ou en cours : planifier ou ouvrir le poste avant d'imprimer ses fiches.</ReferentielVide>
      )}
      <Panneau titre="Feuille à imprimer">
        <div className="grid gap-3 sm:grid-cols-2">
          <label className="flex flex-col text-sm font-medium text-texte-2">Fiche *
            <select value={type} onChange={(e) => setType(e.target.value as TypeFichePoste)} className={CHAMP_FENETRE} aria-label="Fiche">
              {Object.entries(FICHES_POSTE).map(([t, f]) => <option key={t} value={t}>{f.code} · {f.libelle}</option>)}
            </select>
          </label>
          <label className="flex flex-col text-sm font-medium text-texte-2">Poste *
            <select value={poste} onChange={(e) => setPoste(e.target.value)} className={CHAMP_FENETRE} aria-label="Poste">
              <option value="">Choisir un poste</option>
              {(postes ?? []).map((p) => <option key={p.id} value={p.id}>{libellePoste(p)}</option>)}
            </select>
          </label>
          <label className="flex flex-col text-sm font-medium text-texte-2">Chef de poste
            <input value={agent} onChange={(e) => setAgent(e.target.value)} placeholder="Par défaut : responsable du poste" className={CHAMP_FENETRE} />
          </label>
        </div>
        <p className="mt-3 text-xs text-texte-3">Une fiche active par poste : une réimpression est une copie identifiée du même numéro. La présence se valide avant la clôture : la clôture est refusée tant qu'un membre de l'équipe n'est pas pointé.</p>
        <button onClick={imprimer} disabled={!peutEcrire || !poste || occupe} className="mt-3 flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white disabled:opacity-50">
          <Printer className="h-4 w-4" /> Imprimer la fiche
        </button>
      </Panneau>
    </div>
  );
};
