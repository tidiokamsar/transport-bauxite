import { useEffect, useState } from 'react';
import { Printer } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { ApercuFeuilles } from '../Fiches/socle/ApercuFeuilles';
import { routeImpressionFicheCarburant } from '../Fiches/socle/socle';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { Panneau, ReferentielVide } from '../ui/Panneau';
import { VUE_LIVRAISONS, VUE_STOCKS } from './carburant';
import { FICHES_CUVE, routeImpressionFicheCuve, routeSaisieFicheCuve, type CodeFicheCuve } from './fichesCuve';
import { adresseCanonique } from '../ui/routeur';
import { TexteErreur } from '../ui/Etats';
import { TitreModule } from '../ui/TitreModule';

// Fiches de cuve du Carburant (D-173, socle D-138, moteur D-170), geste 1 :
// FCL (livraison CBG et reception en cuve, une feuille par livraison), FJC
// (inventaire de cuve) et FTC (transferts depuis la cuve source). Feuille
// numerotee, rattachee a la cuve (imprimer_fiche_cuve) ; FJC et FTC : la
// feuille non encore saisie de la cuve pour ce jour et ce poste ressort en
// copie. Aucune donnee du registre n'est ecrite ici : la reception,
// l'inventaire et le transfert n'y entrent qu'a la validation de la fiche.

interface Cuve { id: string; code: string; libelle: string; site_id: string }
interface Shift { id: string; display_name: string }
const aujourdhui = () => new Date().toISOString().slice(0, 10);

export const ImpressionFicheCuve = ({ code, cuveInitiale = '' }: { code: CodeFicheCuve; cuveInitiale?: string }) => {
  const def = FICHES_CUVE[code];
  const { hasPermission } = useAuth();
  const { siteId } = useSite();
  const peutEcrire = hasPermission('fuel', 'create') || hasPermission('fuel', 'edit');
  const [cuves, setCuves] = useState<Cuve[] | null>(null);
  const [shifts, setShifts] = useState<Shift[]>([]);
  const [cuve, setCuve] = useState(cuveInitiale);
  const [date, setDate] = useState(aujourdhui);
  const [shift, setShift] = useState('');
  const [agent, setAgent] = useState('');
  const [erreur, setErreur] = useState('');
  const [occupe, setOccupe] = useState(false);
  const [apercu, setApercu] = useState<string | null>(null);

  useEffect(() => {
    let q = supabase.from('stockages_carburant').select('id, code, libelle, site_id').eq('actif', true).order('code');
    if (siteId) q = q.eq('site_id', siteId);
    Promise.all([q, supabase.from('work_shifts').select('id, display_name').eq('is_active', true).order('shift_order')]).then(([c, s]) => {
      setErreur(c.error ? `Cuves indisponibles : ${c.error.message}` : s.error ? `Shifts indisponibles : ${s.error.message}` : '');
      setCuves(c.error ? [] : ((c.data ?? []) as Cuve[]));
      setShifts((s.data ?? []) as Shift[]);
    });
  }, [siteId]);

  const choisie = cuves?.find((c) => c.id === cuve) ?? null;
  const pret = peutEcrire && !!choisie && !!date && date <= aujourdhui();

  const imprimer = async () => {
    if (!choisie) return;
    setOccupe(true); setErreur('');
    const { data, error } = await supabase.rpc('imprimer_fiche_cuve', {
      p_type: def.type, p_stockage_id: choisie.id, p_date: date, p_shift_id: shift || null, p_agent: agent.trim() || null, p_motif: null,
    });
    setOccupe(false);
    if (error || !data) { setErreur(error?.message || 'Impression refusée.'); return; }
    setApercu((data as { fiche_id: string }).fiche_id);
  };

  if (apercu) return <ApercuFeuilles ids={[apercu]} onFermer={() => setApercu(null)} pleinePage />;
  return (
    <div className="space-y-5">
      <div>
        <TitreModule balise="h1" titre={<>{def.titre}</>} sousTitre={<>{def.description}</>} />
        <a href={adresseCanonique(`#/${VUE_STOCKS}`)} className="text-sm font-medium text-stone-600 hover:underline">Retour aux réceptions, cuves et inventaires</a>
      </div>
      {erreur && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700"><TexteErreur>{erreur}</TexteErreur></p>}
      {!peutEcrire && <p role="status" className="rounded-lg bg-stone-100 p-3 text-sm text-stone-600">Droit d'écriture sur le carburant requis pour imprimer une fiche.</p>}
      {cuves !== null && cuves.length === 0 && !erreur && (
        <ReferentielVide>Aucune cuve active sur ce site : déclarer la cuve dans « Réceptions, cuves et inventaires » avant d'imprimer une fiche.</ReferentielVide>
      )}
      {code === 'FCL' && (
        <p className="rounded-lg bg-amber-50 p-3 text-sm text-amber-900">
          La fiche ne se valide qu'une fois la livraison enregistrée avec le prix du bon CBG : <a href={adresseCanonique(`#/${VUE_LIVRAISONS}`)} className="font-semibold underline">Livraisons et factures CBG</a>.
        </p>
      )}
      <Panneau titre="Feuille à imprimer">
        <div className="grid gap-3 sm:grid-cols-2">
          <label className="flex flex-col text-sm font-medium text-stone-700">{code === 'FTC' ? 'Cuve source *' : code === 'FCL' ? 'Cuve de réception *' : 'Cuve jaugée *'}
            <select value={cuve} onChange={(e) => setCuve(e.target.value)} className={CHAMP_FENETRE} aria-label="Cuve">
              <option value="">Choisir une cuve</option>
              {(cuves ?? []).map((c) => <option key={c.id} value={c.id}>{c.code} · {c.libelle}</option>)}
            </select>
          </label>
          <label className="flex flex-col text-sm font-medium text-stone-700">Date *
            <input type="date" value={date} max={aujourdhui()} onChange={(e) => setDate(e.target.value)} className={CHAMP_FENETRE} />
          </label>
          {def.poste && (
            <label className="flex flex-col text-sm font-medium text-stone-700">Poste (shift)
              <select value={shift} onChange={(e) => setShift(e.target.value)} className={CHAMP_FENETRE} aria-label="Poste">
                <option value="">Sans poste</option>
                {shifts.map((s) => <option key={s.id} value={s.id}>{s.display_name}</option>)}
              </select>
            </label>
          )}
          <label className="flex flex-col text-sm font-medium text-stone-700">{def.agent}
            <input value={agent} onChange={(e) => setAgent(e.target.value)} placeholder="Nom (facultatif)" className={CHAMP_FENETRE} />
          </label>
        </div>
        <p className="mt-3 text-xs text-stone-500">Chaque feuille porte un numéro unique et son code-barres. Rien ne compte avant la saisie et la validation par une autre personne.</p>
        <button onClick={imprimer} disabled={!pret || occupe} className="mt-3 flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white disabled:opacity-50">
          <Printer className="h-4 w-4" /> Imprimer la fiche
        </button>
      </Panneau>
    </div>
  );
};

/** Impression des fiches d'une cuve depuis sa fiche (remplace les boutons « Preparer » herites). */
export const LiensFichesCuve = ({ cuve }: { cuve: string }) => (
  <div className="mb-3 flex flex-wrap gap-2 text-xs">
    <a href={routeImpressionFicheCarburant(cuve)} className="flex items-center gap-1 rounded-lg border border-orange-200 bg-orange-50 px-3 py-2 font-semibold text-orange-900">
      <Printer className="h-3.5 w-3.5" /> Distribution (FC)
    </a>
    {(Object.keys(FICHES_CUVE) as CodeFicheCuve[]).map((c) => (
      <a key={c} href={routeImpressionFicheCuve(c, cuve)} className="flex items-center gap-1 rounded-lg border border-orange-200 bg-orange-50 px-3 py-2 font-semibold text-orange-900">
        <Printer className="h-3.5 w-3.5" /> {FICHES_CUVE[c].nom[0].toUpperCase() + FICHES_CUVE[c].nom.slice(1)} ({c})
      </a>
    ))}
    <a href={routeSaisieFicheCuve()} className="flex items-center gap-1 rounded-lg border border-stone-200 bg-white px-3 py-2 font-semibold text-stone-700">Saisir une fiche</a>
  </div>
);
