import { useCallback, useEffect, useMemo, useState } from 'react';
import { demanderConfirmation } from '../ui/confirmation';
import { ClipboardCheck, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { MentionFiche } from '../Fiches/socle/RenvoiFiche';
import { routeSaisieFiche } from '../Fiches/socle/socle';
import { routeImpressionFicheFlotte } from '../Vehicles/fichesFlotte';
import { TYPES_VEHICULE, VUE_VEHICULES } from '../Vehicles/flotte';
import { DefautsOuverts } from '../Vehicles/DefautsVehicule';
import { CATEGORIES_POINT, RESULTATS_CONTROLE, libelleTypesPoint, type PointControle, type ResultatPoint } from './hse';
import { TexteErreur } from '../ui/Etats';

// Controle avant depart (D-054) : liste de points tenue par
// l'administrateur, resultat calcule par le serveur. Quand le controle est
// exige, le camion ne part pas au chargement sans controle du jour conforme
// ou avec reserves. D-180 : le controle se saisit par la fiche FAV
// (Vehicules et engins) ; cet ecran garde la consultation et le parametrage.
// Parametrage par fonctions serveur (lot T2, D-200 proposee) :
// definir_point_controle_depart, changer_statut_point_controle_depart et
// definir_reglage('controle_depart_exige') ; motif obligatoire pour retirer
// ou reactiver un point et pour changer l'exigence, conserve au journal.
// D-217 : un point s'applique a des types d'engin (aucun type = tous) ; un
// controle saisi sur la tablette du camion porte la source « tablette ».

interface Controle { id: string; vehicle_id: string; driver_id: string | null; effectue_le: string; resultat: string; compteur_km: number | null; note: string | null; source?: string | null }
interface PointRelve { controle_id: string; libelle: string; bloquant: boolean; resultat: ResultatPoint; observation: string | null }
interface Lib { id: string; libelle: string }

const quand = (v: string) => new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' });

export const ControlesDepartView = () => {
  const { profile } = useAuth();
  const estAdmin = profile?.role === 'admin';
  const [points, setPoints] = useState<PointControle[]>([]);
  const [controles, setControles] = useState<Controle[] | null>(null);
  const [releves, setReleves] = useState<PointRelve[]>([]);
  const [engins, setEngins] = useState<Lib[]>([]);
  const [chauffeurs, setChauffeurs] = useState<Lib[]>([]);
  const [exige, setExige] = useState<boolean | null>(null);
  const [nouveauPoint, setNouveauPoint] = useState<Record<string, string>>({ categorie: 'freinage', bloquant: 'true' });
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const [motif, setMotif] = useState('');
  const [typesNouveau, setTypesNouveau] = useState<string[]>([]);
  const [edition, setEdition] = useState<{ id: string; types: string[] } | null>(null);

  const charger = useCallback(async () => {
    const depuis = new Date(Date.now() - 7 * 86_400_000).toISOString();
    const [p, c, v, d] = await Promise.all([
      supabase.from('points_controle_depart').select('id, libelle, categorie, bloquant, ordre, actif, types_vehicule, preuve_levee_requise').order('ordre'),
      supabase.from('controles_depart').select('id, vehicle_id, driver_id, effectue_le, resultat, compteur_km, note, source').gte('effectue_le', depuis).order('effectue_le', { ascending: false }),
      supabase.from('vehicles').select('id, registration').order('registration'),
      supabase.from('drivers').select('id, name').order('name'),
    ]);
    setErreur(p.error?.message ?? c.error?.message ?? '');
    setPoints((p.data ?? []) as PointControle[]);
    const liste = (c.data ?? []) as Controle[];
    setControles(liste);
    setEngins((v.data ?? []).map((x) => ({ id: x.id as string, libelle: x.registration as string })));
    setChauffeurs((d.data ?? []).map((x) => ({ id: x.id as string, libelle: x.name as string })));
    if (liste.length) {
      const { data } = await supabase.from('controles_depart_points').select('controle_id, libelle, bloquant, resultat, observation')
        .in('controle_id', liste.map((x) => x.id)).eq('resultat', 'non_conforme');
      setReleves((data ?? []) as PointRelve[]);
    } else setReleves([]);
    if (estAdmin) {
      const { data } = await supabase.from('settings').select('value').eq('key', 'controle_depart_exige').maybeSingle();
      setExige((data?.value as { value?: string } | undefined)?.value === 'true');
    }
  }, [estAdmin]);
  useEffect(() => { charger(); }, [charger]);

  const engin = useMemo(() => new Map(engins.map((x) => [x.id, x.libelle])), [engins]);
  const chauffeur = useMemo(() => new Map(chauffeurs.map((x) => [x.id, x.libelle])), [chauffeurs]);
  const actifs = points.filter((p) => p.actif);

  const executer = async (action: () => PromiseLike<{ error: { message: string } | null }>, succes: string) => {
    setBusy(true); setErreur(''); setMessage('');
    const { error } = await action();
    setBusy(false);
    if (error) { setErreur(error.message); return false; }
    setMessage(succes); setMotif(''); await charger(); return true;
  };
  const ajouterPoint = () => executer(() => supabase.rpc('definir_point_controle_depart', {
    p_id: null,
    p_donnees: { libelle: nouveauPoint.libelle?.trim(), categorie: nouveauPoint.categorie, bloquant: nouveauPoint.bloquant === 'true', ordre: points.length + 1,
      types_vehicule: typesNouveau, preuve_levee_requise: nouveauPoint.preuve === 'true' },
  }), 'Point ajouté.').then((ok) => { if (ok) { setNouveauPoint({ categorie: 'freinage', bloquant: 'true' }); setTypesNouveau([]); } });
  const enregistrerTypes = () => edition && executer(() => supabase.rpc('definir_point_controle_depart', {
    p_id: edition.id, p_donnees: { types_vehicule: edition.types }, p_motif: motif.trim(),
  }), 'Types d\'engin enregistrés.').then((ok) => { if (ok) setEdition(null); });
  const basculerPoint = (p: PointControle) => executer(() => supabase.rpc('changer_statut_point_controle_depart', { p_id: p.id, p_actif: !p.actif, p_motif: motif.trim() }),
    p.actif ? 'Point retiré de la liste.' : 'Point réactivé.');
  const basculerExigence = async () => {
    const actif = !exige;
    if (!await demanderConfirmation({ titre: 'Contrôle avant départ', message: actif ? 'Exiger un contrôle avant départ du jour, conforme ou avec réserves, pour qu\'un camion parte au chargement ?' : 'Lever l\'exigence du contrôle avant départ ?', confirmer: actif ? 'Exiger' : 'Lever l\'exigence' })) return;
    executer(() => supabase.rpc('definir_reglage', { p_cle: 'controle_depart_exige', p_valeur: String(actif), p_motif: motif.trim() }),
      actif ? 'Exigence activée.' : 'Exigence levée.');
  };

  return <div className="space-y-5">
    <header className="flex flex-wrap items-center justify-between gap-3">
      <div><h2 className="text-2xl font-black text-texte">Contrôles avant départ</h2>
        <p className="text-sm text-texte-3">Inspection pré-opérationnelle (HSEC 2) : chaque engin est contrôlé avant son premier départ. Résultat : apte, apte avec réserves, ou immobilisé (un point bloquant non conforme bloque l'engin jusqu'à la levée motivée du défaut).</p></div>
      <div className="flex gap-2">
        <button onClick={charger} className="flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
      </div>
    </header>
    {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
    {message && <p role="status" className="rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}
    {actifs.length === 0 && <p className="rounded-lg bg-action-doux p-3 text-sm text-action-doux-texte">Aucun point de contrôle paramétré : l'administrateur définit la liste ci-dessous.</p>}
    <MentionFiche texte="Les contrôles avant départ se saisissent par la fiche de contrôle avant utilisation (FAV), dans Véhicules et engins : Imprimer, puis Saisir une fiche. Le contrôle n'est enregistré qu'à la validation par une autre personne."
      imprimer={{ libelle: 'Imprimer une fiche de contrôle avant utilisation (FAV)', vers: routeImpressionFicheFlotte('FAV') }} saisir={routeSaisieFiche(VUE_VEHICULES)} />

    {/* D-232 : un point non conforme ouvre un défaut du camion, visible jusqu'à sa levée motivée. */}
    <DefautsOuverts titre="Défauts ouverts des camions" />

    <Panneau titre="Contrôles des 7 derniers jours">
      {controles === null ? <p>Chargement…</p> : controles.length === 0 ? <SansDonnees message="Aucun contrôle enregistré" /> :
        <ul className="divide-y divide-bordure text-sm">{controles.map((c) => <li key={c.id} className="py-2">
          <ClipboardCheck className="mr-1 inline h-4 w-4" /><b>{engin.get(c.vehicle_id) ?? '?'}</b> · {quand(c.effectue_le)}{c.driver_id && ` · ${chauffeur.get(c.driver_id) ?? '?'}`}
          {' '}<Puce teinte={RESULTATS_CONTROLE[c.resultat]?.teinte ?? 'gris'}>{RESULTATS_CONTROLE[c.resultat]?.texte ?? c.resultat}</Puce>
          {' '}{c.source === 'tablette' ? <Puce teinte="bleu">Tablette du camion</Puce> : <Puce teinte="gris">Bureau</Puce>}
          {releves.filter((x) => x.controle_id === c.id).map((x) => <span key={x.libelle} className="block text-xs text-texte-2">{x.libelle}{x.bloquant ? ' (bloquant)' : ''} : {x.observation}</span>)}
          {c.note && <span className="block text-xs text-texte-3">{c.note}</span>}
        </li>)}</ul>}
    </Panneau>

    <Panneau titre="Liste des points de contrôle">
      {points.length === 0 ? <SansDonnees message="Aucun point défini" /> :
        <ul className="space-y-1 text-sm">{points.map((p) => <li key={p.id} className={`flex items-center justify-between gap-2 ${p.actif ? '' : 'text-texte-3'}`}>
          <span>{p.ordre}. {p.libelle} · {CATEGORIES_POINT[p.categorie] ?? p.categorie} {p.bloquant ? <Puce teinte="rouge">Bloquant</Puce> : <Puce teinte="gris">Non bloquant</Puce>}
            {p.preuve_levee_requise && <> <Puce teinte="orange">Preuve exigée à la levée</Puce></>}
            <span className="block text-xs text-texte-3">Engins : {libelleTypesPoint(p.types_vehicule, TYPES_VEHICULE)}</span>
            {edition?.id === p.id && <ChoixTypes legende={`Types d'engin pour ${p.libelle}`} valeur={edition.types} onChange={(types) => setEdition({ id: p.id, types })} />}
          </span>
          {estAdmin && <span className="flex shrink-0 gap-1">
            {edition?.id === p.id
              ? <><button onClick={enregistrerTypes} disabled={busy || !motif.trim()} title={motif.trim() ? undefined : 'Saisir d\'abord le motif'} className="rounded border border-bordure-forte px-2 py-1 text-xs disabled:opacity-50">Enregistrer les types</button>
                <button onClick={() => setEdition(null)} className="rounded border border-bordure px-2 py-1 text-xs">Annuler</button></>
              : <button onClick={() => setEdition({ id: p.id, types: p.types_vehicule ?? [] })} aria-label={`Types d'engin de ${p.libelle}`} className="rounded border border-bordure-forte px-2 py-1 text-xs">Types</button>}
            <button onClick={() => basculerPoint(p)} disabled={busy || !motif.trim()} title={motif.trim() ? undefined : 'Saisir d\'abord le motif'} className="rounded border border-bordure-forte px-2 py-1 text-xs disabled:opacity-50">{p.actif ? 'Retirer' : 'Réactiver'}</button>
          </span>}
        </li>)}</ul>}
      {estAdmin && <div className="mt-3 grid gap-2 sm:grid-cols-4">
        <input aria-label="Libellé du point" value={nouveauPoint.libelle ?? ''} onChange={(e) => setNouveauPoint({ ...nouveauPoint, libelle: e.target.value })} placeholder="Freins, pneus, feux…" className="rounded border border-bordure-forte px-3 py-2 text-sm" />
        <select aria-label="Catégorie du point" value={nouveauPoint.categorie} onChange={(e) => setNouveauPoint({ ...nouveauPoint, categorie: e.target.value })} className="rounded border border-bordure-forte px-3 py-2 text-sm">{Object.entries(CATEGORIES_POINT).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select>
        <select aria-label="Point bloquant" value={nouveauPoint.bloquant} onChange={(e) => setNouveauPoint({ ...nouveauPoint, bloquant: e.target.value })} className="rounded border border-bordure-forte px-3 py-2 text-sm"><option value="true">Bloquant</option><option value="false">Non bloquant</option></select>
        <select aria-label="Preuve exigée à la levée" value={nouveauPoint.preuve ?? 'false'} onChange={(e) => setNouveauPoint({ ...nouveauPoint, preuve: e.target.value })} className="rounded border border-bordure-forte px-3 py-2 text-sm"><option value="false">Levée sans preuve exigée</option><option value="true">Preuve exigée à la levée</option></select>
        <button disabled={busy || !nouveauPoint.libelle?.trim()} onClick={ajouterPoint} className="rounded-lg border border-bordure-forte px-3 py-2 text-sm disabled:opacity-50">Ajouter le point</button>
        <div className="sm:col-span-4"><ChoixTypes legende="Types d'engin du nouveau point (aucun coché : tous les engins)" valeur={typesNouveau} onChange={setTypesNouveau} /></div>
      </div>}
      {estAdmin && <label className="mt-4 block text-sm">Motif (retrait ou réactivation d'un point, exigence au départ) *
        <input aria-label="Motif du changement" value={motif} onChange={(e) => setMotif(e.target.value)} placeholder="Conservé au journal" className="mt-1 w-full rounded border border-bordure-forte px-3 py-2 text-sm" />
      </label>}
      {estAdmin && <div className="mt-4 flex items-center gap-3 text-sm">
        <span>Contrôle exigé au départ : {exige ? <Puce teinte="vert">Oui</Puce> : <Puce teinte="gris">Non</Puce>}</span>
        <button onClick={basculerExigence} disabled={busy || !motif.trim()} title={motif.trim() ? undefined : 'Saisir d\'abord le motif'} className="rounded border border-bordure-forte px-2 py-1 text-xs disabled:opacity-50">{exige ? 'Lever l\'exigence' : 'Exiger'}</button>
      </div>}
    </Panneau>
  </div>;
};

// Cases des types d'engin (valeurs de vehicles.vehicle_type) ; aucune cochee = tous les engins.
const ChoixTypes = ({ legende, valeur, onChange }: { legende: string; valeur: string[]; onChange: (types: string[]) => void }) =>
  <fieldset className="mt-1 text-xs">
    <legend className="text-texte-3">{legende}</legend>
    <div className="mt-1 flex flex-wrap gap-x-3 gap-y-1">{Object.entries(TYPES_VEHICULE).map(([code, libelle]) => <label key={code} className="flex items-center gap-1">
      <input type="checkbox" checked={valeur.includes(code)} onChange={(e) => onChange(e.target.checked ? [...valeur, code] : valeur.filter((t) => t !== code))} />{libelle}
    </label>)}</div>
  </fieldset>;
