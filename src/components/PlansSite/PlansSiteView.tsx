import { useCallback, useEffect, useState } from 'react';
import { Plus } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { formaterHeure } from '../Carte/carte';
import { formaterErreur } from '../Carte/calage';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { classesBouton } from '../ui/classesBouton';
import { CalagePlan, type Plan } from './CalagePlan';
import { ImportZonesPanel } from './ImportZonesPanel';
import { PistesDistances } from './PistesDistances';
import { CELLULE, ENTETE_COLONNE, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';
import { TitreModule } from '../ui/TitreModule';

// Plans de site (D-206 proposee) : plans recales (image privee, calage
// affine, validation par une autre personne), pistes et distances de
// reference proposees, import de noms de zones a valider. Ecritures par
// fonctions serveur uniquement ; aucune coordonnee ni zone n'est fournie
// par l'application.

type Onglet = 'plans' | 'pistes' | 'import';
interface Lib { id: string; libelle: string }
const CHAMP = 'mt-1 w-full rounded border border-bordure px-3 py-2 text-sm';

export const PlansSiteView = () => {
  const { user, profile, hasPermission } = useAuth();
  const admin = profile?.role === 'admin';
  const peutEcrirePlans = admin || hasPermission('settings', 'edit');
  const peutEcrireGeo = peutEcrirePlans || hasPermission('trips', 'edit');
  const peutValiderDistance = admin || hasPermission('contracts', 'edit');
  const [onglet, setOnglet] = useState<Onglet>('plans');
  const [plans, setPlans] = useState<Plan[] | null>(null);
  const [sites, setSites] = useState<Lib[]>([]);
  const [selection, setSelection] = useState<string | null>(null);
  const [nouveau, setNouveau] = useState<Record<string, string> | null>(null);
  const [seuil, setSeuil] = useState<{ valeur: string; motif: string } | null>(null);
  const [tuilesServeur, setTuilesServeur] = useState<string | null>(null);
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const [luLe, setLuLe] = useState<Date | null>(null);
  const [seuilActuel, setSeuilActuel] = useState<number | null>(null);

  const charger = useCallback(async () => {
    const [p, s, g, k] = await Promise.all([
      supabase.from('v_plans_site').select('*').order('cree_le', { ascending: false }),
      supabase.from('sites').select('id, name').order('name'),
      supabase.rpc('gps_parametres'),
      supabase.rpc('plans_seuil_calage_m'),
    ]);
    setErreur(p.error?.message ?? s.error?.message ?? '');
    setPlans((p.data ?? []) as Plan[]);
    setSites((s.data ?? []).map((x) => ({ id: x.id as string, libelle: x.name as string })));
    setTuilesServeur((g.data as { tuiles_url?: string | null } | null)?.tuiles_url ?? null);
    setSeuilActuel(k.data === null || k.data === undefined ? null : Number(k.data));
    setLuLe(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const executer = async (action: () => PromiseLike<{ data?: unknown; error: { message: string } | null }>, succes: string) => {
    setBusy(true); setErreur(''); setMessage('');
    const r = await action();
    setBusy(false);
    if (r.error) { setErreur(r.error.message); return null; }
    setMessage(succes); await charger();
    return r.data ?? true;
  };

  const creer = async () => {
    if (!nouveau) return;
    const id = await executer(() => supabase.rpc('creer_plan_site', {
      p_site: nouveau.site, p_nom: nouveau.nom.trim(), p_source: nouveau.source.trim(), p_date: nouveau.date || null,
    }), 'Plan créé (brouillon) : déposez son image puis calez-le.');
    if (id) { setNouveau(null); if (typeof id === 'string') setSelection(id); }
  };
  const definirSeuil = async () => {
    if (!seuil) return;
    const v = seuil.valeur.trim() === '' ? null : Number(seuil.valeur.replace(',', '.'));
    const ok = await executer(() => supabase.rpc('definir_seuil_calage_plans', { p_seuil_m: v, p_motif: seuil.motif.trim() }),
      v === null ? 'Seuil retiré : l’erreur est seulement affichée.' : 'Seuil d’erreur enregistré.');
    if (ok) setSeuil(null);
  };

  const choisi = plans?.find((p) => p.id === selection) ?? null;
  const ONGLETS: { id: Onglet; libelle: string }[] = [
    { id: 'plans', libelle: 'Plans recalés' }, { id: 'pistes', libelle: 'Pistes et distances' }, { id: 'import', libelle: 'Import de zones' },
  ];

  return (
    <div className="space-y-4">
      <header>
        <TitreModule balise="h1" titre="Plans de site" sousTitre={<>Plans (CBG, exploitation) recalés sur la carte, pistes dessinées et noms de zones à valider. Le serveur calcule le calage et les longueurs ; un plan ou une distance n’est en vigueur qu’après validation par une autre personne.</>} />
      </header>
      <div role="tablist" aria-label="Plans de site" className="flex flex-wrap gap-2">
        {ONGLETS.map((o) => (
          <button key={o.id} role="tab" aria-selected={onglet === o.id} onClick={() => setOnglet(o.id)}
            className={classesBouton(onglet === o.id ? 'principal' : 'secondaire', 'sm')}>{o.libelle}</button>
        ))}
      </div>
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {message && <p role="status" className="rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}

      {onglet === 'plans' && (
        <>
          <Panneau titre={`Plans (${plans?.length ?? 0})`} action={peutEcrirePlans && (
            <button type="button" onClick={() => setNouveau({ site: '', nom: '', source: '', date: '' })} className={classesBouton('principal', 'sm')}><Plus className="h-4 w-4" /> Nouveau plan</button>)}>
            <p className="mb-3 text-xs text-texte-2">Seuil d’erreur de calage : {seuilActuel === null ? 'aucun (erreur seulement affichée)' : formaterErreur(seuilActuel)}
              {admin && !seuil && <> · <button type="button" onClick={() => setSeuil({ valeur: seuilActuel === null ? '' : String(seuilActuel), motif: '' })} className="text-lien underline">modifier</button></>}</p>
            {seuil && (
              <div role="form" aria-label="Seuil de calage" className="mb-3 flex flex-wrap items-end gap-2 text-sm">
                <label>Seuil (m, vide = aucun)<input inputMode="decimal" value={seuil.valeur} onChange={(e) => setSeuil({ ...seuil, valeur: e.target.value })} className={CHAMP} /></label>
                <label className="min-w-[14rem] flex-1">Motif *<input value={seuil.motif} onChange={(e) => setSeuil({ ...seuil, motif: e.target.value })} className={CHAMP} /></label>
                <button type="button" disabled={busy || seuil.motif.trim().length < 3} onClick={definirSeuil} className={classesBouton('principal', 'sm')}>Enregistrer</button>
                <button type="button" onClick={() => setSeuil(null)} className={classesBouton('secondaire', 'sm')}>Annuler</button>
              </div>
            )}
            {nouveau && (
              <div role="form" aria-label="Nouveau plan" className="mb-4 grid gap-3 rounded-lg border border-dashed border-bordure-forte p-3 sm:grid-cols-2 xl:grid-cols-4">
                <label className="text-sm">Site *<select value={nouveau.site} onChange={(e) => setNouveau({ ...nouveau, site: e.target.value })} className={CHAMP}>
                  <option value="">Choisir</option>{sites.map((s) => <option key={s.id} value={s.id}>{s.libelle}</option>)}</select></label>
                <label className="text-sm">Nom du plan *<input value={nouveau.nom} onChange={(e) => setNouveau({ ...nouveau, nom: e.target.value })} className={CHAMP} /></label>
                <label className="text-sm">Source du document *<input value={nouveau.source} onChange={(e) => setNouveau({ ...nouveau, source: e.target.value })} placeholder="Qui l’a fourni, référence" className={CHAMP} /></label>
                <label className="text-sm">Date du document<input type="date" value={nouveau.date} onChange={(e) => setNouveau({ ...nouveau, date: e.target.value })} className={CHAMP} /></label>
                <div className="flex gap-2 sm:col-span-2 xl:col-span-4">
                  <button type="button" onClick={creer} disabled={busy || !nouveau.site || nouveau.nom.trim().length < 2 || nouveau.source.trim().length < 2} className={classesBouton('principal', 'sm')}>Créer</button>
                  <button type="button" onClick={() => setNouveau(null)} className={classesBouton('secondaire', 'sm')}>Annuler</button>
                </div>
              </div>
            )}
            {plans === null ? <p role="status">Chargement…</p> : plans.length === 0 ? (
              <SansDonnees message="Aucun plan de site" detail="Créez un plan, déposez son image (jpeg, png ou webp) et calez-le sur 3 ou 4 repères visibles sur la carte (villages, carrefours)." />
            ) : (
              <div className="overflow-x-auto"><table className={TABLEAU}>
                <thead><tr className="border-b text-left text-texte-2"><th className={ENTETE_COLONNE}>Plan</th><th className={ENTETE_COLONNE}>Site</th><th className={ENTETE_COLONNE}>Source</th>
                  <th className={ENTETE_COLONNE}>Calage</th><th className={ENTETE_COLONNE}>État</th></tr></thead>
                <tbody>{plans.map((p) => (
                  <tr key={p.id} onClick={() => setSelection(p.id)} className={`cursor-pointer border-b border-bordure ${p.id === selection ? 'bg-info-doux' : ''}`}>
                    <td className={`${CELLULE} font-semibold`}>{p.nom}</td><td className={CELLULE}>{p.site_nom}</td>
                    <td className={`${CELLULE} text-xs`}>{p.source_document}{p.date_document ? `, ${new Date(p.date_document).toLocaleDateString('fr-FR')}` : ''}</td>
                    <td className={`${CELLULE} text-xs`}>{!p.piece_jointe_id ? 'sans image' : !p.cale_le ? 'non calé' : `${p.points_calage?.length ?? 0} points, erreur max ${formaterErreur(p.erreur_max_m)}`}</td>
                    <td className={CELLULE}><Puce teinte={p.statut === 'valide' ? 'vert' : p.statut === 'brouillon' ? 'orange' : 'gris'}>{p.statut === 'valide' ? 'Validé' : p.statut === 'brouillon' ? 'Brouillon' : 'Retiré'}</Puce>
                      {p.valide_le && <span className="block text-xs text-texte-2">{formaterHeure(p.valide_le)}</span>}</td>
                  </tr>))}
                </tbody>
              </table></div>
            )}
            <Provenance source="v_plans_site (droits et périmètre de site de l’appelant)" heure={luLe} />
          </Panneau>
          {choisi && <CalagePlan key={choisi.id} plan={choisi} utilisateur={user?.id ?? null} peutEcrire={peutEcrirePlans} tuilesServeur={tuilesServeur} onChange={charger} />}
        </>
      )}
      {onglet === 'pistes' && <PistesDistances sites={sites} utilisateur={user?.id ?? null} peutProposer={peutEcrireGeo} peutValider={peutValiderDistance} />}
      {onglet === 'import' && <ImportZonesPanel sites={sites} peutEcrire={peutEcrireGeo} />}
    </div>
  );
};
