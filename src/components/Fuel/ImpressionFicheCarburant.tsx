import { useEffect, useState } from 'react';
import { Printer } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { ApercuFeuilles } from '../Fiches/socle/ApercuFeuilles';
import { imprimerFiche } from '../Fiches/socle/socle';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { Panneau, ReferentielVide } from '../ui/Panneau';
import { VUE_PLEINS } from './carburant';
import { adresseCanonique } from '../ui/routeur';
import { TexteErreur } from '../ui/Etats';
import { useContexteSaisie } from '../ui/contexteSaisie';
import { LIBELLE_ORIGINE } from '../../lib/contexteSaisie';
import { TitreModule } from '../ui/TitreModule';

// « Imprimer une fiche de distribution » (D-140, geste 1 du socle D-138) :
// une feuille FC numerotee par cuve et par poste, preremplie (cuve, site,
// date, poste, pompiste). imprimer_fiche reprend la fiche active de la cuve
// pour ce jour et ce shift (reimpression = copie, meme numero) ou la cree,
// puis trace l'impression. Aucune donnee de distribution n'est ecrite ici.

interface Cuve { id: string; code: string; libelle: string; site_id: string }
interface Shift { id: string; display_name: string }
const aujourdhui = () => new Date().toISOString().slice(0, 10);

export const ImpressionFicheCarburant = ({ cuveInitiale = '' }: { cuveInitiale?: string }) => {
  const { hasPermission } = useAuth();
  const { siteId } = useSite();
  const peutEcrire = hasPermission('fuel', 'create') || hasPermission('fuel', 'edit');
  const [cuves, setCuves] = useState<Cuve[] | null>(null);
  const [shifts, setShifts] = useState<Shift[]>([]);
  const [cuve, setCuve] = useState(cuveInitiale);
  const [date, setDate] = useState(aujourdhui);
  const [shift, setShift] = useState('');
  const [pompiste, setPompiste] = useState('');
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

  // Lot S3 (D-262 proposee) : seule cuve du site et shift du poste ouvert (sinon des horaires) preremplis.
  const contexte = useContexteSaisie({ avecPoste: true });
  useEffect(() => { if (!cuve && cuves?.length === 1) setCuve(cuves[0].id); }, [cuves, cuve]);
  const shiftDeduit = contexte.shiftHoraire;
  useEffect(() => {
    if (contexte.pret && shiftDeduit.valeur && shifts.some((s) => s.id === shiftDeduit.valeur)) setShift((x) => x || shiftDeduit.valeur);
  }, [contexte.pret, shiftDeduit.valeur, shifts]);

  const choisie = cuves?.find((c) => c.id === cuve) ?? null;
  const pret = peutEcrire && !!choisie && !!date && !!shift && date <= aujourdhui();

  const imprimer = async () => {
    if (!choisie) return;
    setOccupe(true); setErreur('');
    const r = await imprimerFiche({
      type: 'carburant', date, siteId: choisie.site_id, shiftId: shift, stockageId: choisie.id,
      agent: pompiste, objetType: 'cuve', objetId: choisie.id,
    });
    setOccupe(false);
    if (r.erreur || !r.ficheId) { setErreur(r.erreur || 'Impression refusée.'); return; }
    setApercu(r.ficheId);
  };

  if (apercu) return <ApercuFeuilles ids={[apercu]} onFermer={() => setApercu(null)} pleinePage />;
  return (
    <div className="space-y-5">
      <div>
        <TitreModule balise="h1" titre="Imprimer une fiche de distribution" sousTitre={<>Une feuille numérotée par cuve et par poste. Le pompiste y note chaque plein, chaque bénéficiaire signe sa ligne, le chef de poste vise.</>} />
        <a href={adresseCanonique(`#/${VUE_PLEINS}`)} className="text-sm font-medium text-stone-600 hover:underline">Retour à la distribution aux engins</a>
      </div>
      {erreur && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700"><TexteErreur>{erreur}</TexteErreur></p>}
      {!peutEcrire && <p role="status" className="rounded-lg bg-stone-100 p-3 text-sm text-stone-600">Droit d'écriture sur le carburant requis pour imprimer une fiche.</p>}
      {cuves !== null && cuves.length === 0 && !erreur && (
        <ReferentielVide>Aucune cuve active sur ce site : déclarer la cuve dans « Réceptions, cuves et inventaires » avant d'imprimer une fiche.</ReferentielVide>
      )}
      <Panneau titre="Feuille à imprimer">
        <div className="grid gap-3 sm:grid-cols-2">
          <label className="flex flex-col text-sm font-medium text-stone-700">Cuve source *
            <select value={cuve} onChange={(e) => setCuve(e.target.value)} className={CHAMP_FENETRE} aria-label="Cuve source">
              <option value="">Choisir une cuve</option>
              {(cuves ?? []).map((c) => <option key={c.id} value={c.id}>{c.code} · {c.libelle}</option>)}
            </select>
          </label>
          <label className="flex flex-col text-sm font-medium text-stone-700">Date *
            <input type="date" value={date} max={aujourdhui()} onChange={(e) => setDate(e.target.value)} className={CHAMP_FENETRE} />
          </label>
          <label className="flex flex-col text-sm font-medium text-stone-700">Poste (shift) *
            <select value={shift} onChange={(e) => setShift(e.target.value)} className={CHAMP_FENETRE} aria-label="Poste">
              <option value="">Choisir un shift</option>
              {shifts.map((s) => <option key={s.id} value={s.id}>{s.display_name}</option>)}
            </select>
            {shiftDeduit.origine && shift === shiftDeduit.valeur && <span className="mt-1 text-xs font-normal text-texte-3">{LIBELLE_ORIGINE[shiftDeduit.origine]}</span>}
          </label>
          <label className="flex flex-col text-sm font-medium text-stone-700">Pompiste
            <input value={pompiste} onChange={(e) => setPompiste(e.target.value)} placeholder="Nom du pompiste (facultatif)" className={CHAMP_FENETRE} />
          </label>
        </div>
        <p className="mt-3 text-xs text-stone-500">Si une fiche existe déjà pour cette cuve, ce jour et ce poste, la feuille imprimée est une copie du même numéro. Aucun prix sur la fiche.</p>
        <button onClick={imprimer} disabled={!pret || occupe} className="mt-3 flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white disabled:opacity-50">
          <Printer className="h-4 w-4" /> Imprimer la fiche
        </button>
      </Panneau>
    </div>
  );
};
