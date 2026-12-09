import { useEffect, useState } from 'react';
import { Printer } from 'lucide-react';
import { supabase } from '../../../lib/supabase';
import { useAuth } from '../../../contexts/AuthContext';
import { useSite } from '../../../contexts/SiteContext';
import { CHAMP_FENETRE } from '../../ui/Fenetre';
import { Panneau, ReferentielVide } from '../../ui/Panneau';
import { ApercuFeuilles } from './ApercuFeuilles';
import { imprimerFiche } from './socle';
import { adresseCanonique } from '../../ui/routeur';
import { TexteErreur } from '../../ui/Etats';
import { TitreModule } from '../../ui/TitreModule';

// « Imprimer une fiche » commun aux fiches du moteur generique (D-170,
// geste 1 du socle D-138), place dans le module proprietaire de la fiche :
// chaque impression d'une fiche sans engin donne un nouveau numero ; une
// fiche d'engin deja imprimee ce jour et ce poste ressort en copie, meme
// numero. Le serveur (imprimer_fiche) reste seul juge des droits et du
// perimetre. Aucune donnee metier n'est ecrite ici.

interface Site { id: string; name: string }
interface Shift { id: string; display_name: string }
interface Engin { id: string; registration: string; vehicle_type: string | null; site_id: string | null }
const aujourdhui = () => new Date().toISOString().slice(0, 10);

export interface ImpressionFicheProps {
  /** Type de fiche (fiches_terrain.type). */
  type: string;
  /** Module proprietaire (droit d'ecriture requis pour imprimer). */
  module: string;
  /** Vue de retour (adresse du module). */
  vue: string;
  titre: string;
  description: string;
  /** Engin sur la feuille : absent, facultatif ou obligatoire. */
  engin?: 'aucun' | 'facultatif' | 'obligatoire';
  /** Filtre des engins proposes (types de vehicles.vehicle_type). */
  typesEngins?: string[];
  /** Poste (shift) sur la feuille. */
  poste?: boolean;
  /** Libelle de la personne qui remplit la feuille. */
  libelleAgent?: string;
  enginInitial?: string;
}

export const ImpressionFiche = ({
  type, module, vue, titre, description, engin = 'aucun', typesEngins, poste = false, libelleAgent = 'Agent', enginInitial = '',
}: ImpressionFicheProps) => {
  const { hasPermission } = useAuth();
  const { siteId } = useSite();
  const peutEcrire = hasPermission(module, 'create') || hasPermission(module, 'edit');
  const [sites, setSites] = useState<Site[]>([]);
  const [shifts, setShifts] = useState<Shift[]>([]);
  const [engins, setEngins] = useState<Engin[] | null>(null);
  const [site, setSite] = useState(siteId ?? '');
  const [date, setDate] = useState(aujourdhui);
  const [shift, setShift] = useState('');
  const [vehicule, setVehicule] = useState(enginInitial);
  const [agent, setAgent] = useState('');
  const [erreur, setErreur] = useState('');
  const [occupe, setOccupe] = useState(false);
  const [apercu, setApercu] = useState<string | null>(null);

  useEffect(() => { if (siteId) setSite(siteId); }, [siteId]);
  useEffect(() => {
    Promise.all([
      supabase.from('sites').select('id, name').order('name'),
      supabase.from('work_shifts').select('id, display_name').eq('is_active', true).order('shift_order'),
      engin === 'aucun' ? Promise.resolve({ data: [], error: null }) : supabase.from('vehicles').select('id, registration, vehicle_type, site_id').order('registration'),
    ]).then(([s, w, v]) => {
      const e = s.error ?? w.error ?? v.error;
      setErreur(e ? `Référentiels indisponibles : ${e.message}` : '');
      setSites((s.data ?? []) as Site[]);
      setShifts((w.data ?? []) as Shift[]);
      const liste = ((v.data ?? []) as Engin[]).filter((x) => !typesEngins?.length || typesEngins.includes(x.vehicle_type ?? ''));
      setEngins(liste);
    });
  }, [engin, typesEngins]);

  const enginsSite = (engins ?? []).filter((e) => !site || !e.site_id || e.site_id === site);
  const pret = peutEcrire && !!site && !!date && date <= aujourdhui() && (!poste || !!shift) && (engin !== 'obligatoire' || !!vehicule);

  const imprimer = async () => {
    setOccupe(true); setErreur('');
    const r = await imprimerFiche({
      type, date, siteId: site, shiftId: shift || undefined, vehicleId: vehicule || undefined, agent,
      objetType: vehicule ? 'engin' : undefined, objetId: vehicule || undefined,
    });
    setOccupe(false);
    if (r.erreur || !r.ficheId) { setErreur(r.erreur || 'Impression refusée.'); return; }
    setApercu(r.ficheId);
  };

  if (apercu) return <ApercuFeuilles ids={[apercu]} onFermer={() => setApercu(null)} pleinePage />;
  return (
    <div className="space-y-5">
      <div>
        <TitreModule balise="h1" titre={<>{titre}</>} sousTitre={<>{description}</>} />
        <a href={adresseCanonique(`#/${vue}`)} className="text-sm font-medium text-stone-600 hover:underline">Retour au module</a>
      </div>
      {erreur && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700"><TexteErreur>{erreur}</TexteErreur></p>}
      {!peutEcrire && <p role="status" className="rounded-lg bg-stone-100 p-3 text-sm text-stone-600">Droit d'écriture sur ce module requis pour imprimer une fiche.</p>}
      {engin === 'obligatoire' && engins !== null && enginsSite.length === 0 && !erreur && (
        <ReferentielVide>Aucun engin enregistré sur ce site : l'enregistrer dans Véhicules et engins avant d'imprimer cette fiche.</ReferentielVide>
      )}
      <Panneau titre="Feuille à imprimer">
        <div className="grid gap-3 sm:grid-cols-2">
          <label className="flex flex-col text-sm font-medium text-stone-700">Site *
            <select value={site} onChange={(e) => setSite(e.target.value)} className={CHAMP_FENETRE} aria-label="Site">
              <option value="">Choisir un site</option>
              {sites.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
            </select>
          </label>
          <label className="flex flex-col text-sm font-medium text-stone-700">Date *
            <input type="date" value={date} max={aujourdhui()} onChange={(e) => setDate(e.target.value)} className={CHAMP_FENETRE} />
          </label>
          {poste && (
            <label className="flex flex-col text-sm font-medium text-stone-700">Poste (shift) *
              <select value={shift} onChange={(e) => setShift(e.target.value)} className={CHAMP_FENETRE} aria-label="Poste">
                <option value="">Choisir un shift</option>
                {shifts.map((s) => <option key={s.id} value={s.id}>{s.display_name}</option>)}
              </select>
            </label>
          )}
          {engin !== 'aucun' && (
            <label className="flex flex-col text-sm font-medium text-stone-700">Engin{engin === 'obligatoire' ? ' *' : ' (facultatif)'}
              <select value={vehicule} onChange={(e) => setVehicule(e.target.value)} className={CHAMP_FENETRE} aria-label="Engin">
                <option value="">{engin === 'obligatoire' ? 'Choisir un engin' : 'Feuille vierge, engin noté à la main'}</option>
                {enginsSite.map((e) => <option key={e.id} value={e.id}>{e.registration}</option>)}
              </select>
            </label>
          )}
          <label className="flex flex-col text-sm font-medium text-stone-700">{libelleAgent}
            <input value={agent} onChange={(e) => setAgent(e.target.value)} placeholder="Nom (facultatif)" className={CHAMP_FENETRE} />
          </label>
        </div>
        <p className="mt-3 text-xs text-stone-500">Chaque feuille porte un numéro unique et son code-barres. Une réimpression est une copie identifiée du même numéro. Rien ne compte avant la saisie et la validation par une autre personne.</p>
        <button onClick={imprimer} disabled={!pret || occupe} className="mt-3 flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white disabled:opacity-50">
          <Printer className="h-4 w-4" /> Imprimer la fiche
        </button>
      </Panneau>
    </div>
  );
};
