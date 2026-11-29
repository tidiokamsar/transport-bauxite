import { useCallback, useEffect, useState, type ReactNode } from 'react';
import { Check, RefreshCw, X } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { useRoute } from '../ui/routeur';
import { Panneau, Provenance, Puce, ReferentielVide, SansDonnees, type TeintePuce } from '../ui/Panneau';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { messageErreur } from '../Dispatch/controle';
import { AideEcran } from '../ui/AideEcran';
import { TexteErreur } from '../ui/Etats';
import {
  LIBELLES_FIABILITE, LIBELLES_STATUT_ENTRETIEN, afficher, afficherIntervalle, lignesDe, normaliserEnveloppe,
  normaliserOptimise, type EnveloppePrevision, type ResultatOptimise,
} from './previsions';

// Previsions et optimisation (D-244, declencheur leve le 2026-11-29). Chaque
// carte affiche valeur, intervalle et fiabilite, periode, source, heure et
// seuil atteint ou non ; sous le seuil, « donnees insuffisantes (N sur M
// requis) ». Les donnees d'exemple sont exclues ; le mode « exemple » les lit
// seules, etiquetees EXEMPLE. Aucune decision automatique : la proposition
// optimisee du dispatch est acceptee ou ecartee par un humain, journalisee.

type Onglet = 'production' | 'cycle' | 'maintenance' | 'carburant' | 'dispatch' | 'parametres';
const ONGLETS: { id: Onglet; libelle: string }[] = [
  { id: 'production', libelle: 'Production' },
  { id: 'cycle', libelle: 'Temps de cycle' },
  { id: 'maintenance', libelle: 'Maintenance' },
  { id: 'carburant', libelle: 'Carburant' },
  { id: 'dispatch', libelle: 'Proposition optimisée' },
  { id: 'parametres', libelle: 'Seuils et poids' },
];

const TEINTE_FIABILITE: Record<string, TeintePuce> = { elevee: 'vert', moyenne: 'bleu', faible: 'orange', insuffisante: 'gris' };
const TEINTE_ENTRETIEN: Record<string, TeintePuce> = { depassee: 'rouge', a_planifier: 'orange', a_jour: 'vert' };
const ymd = (d: Date) => d.toISOString().slice(0, 10);
const s = (v: unknown, defaut = '—') => (typeof v === 'string' && v !== '' ? v : defaut);

const Fiabilite = ({ valeur }: { valeur: unknown }) => {
  const v = typeof valeur === 'string' ? valeur : 'insuffisante';
  return <Puce teinte={TEINTE_FIABILITE[v] ?? 'gris'}>fiabilité {LIBELLES_FIABILITE[v] ?? v}</Puce>;
};

const Seuil = ({ ligne }: { ligne: Record<string, unknown> }) =>
  ligne.seuil_atteint === true
    ? <Puce teinte="vert">seuil atteint</Puce>
    : <span className="text-xs text-attention-texte">{s(ligne.message, 'Données insuffisantes')}</span>;

const Carte = ({ e, children }: { e: EnveloppePrevision; children: ReactNode }) => (
  <Panneau titre={<span className="flex flex-wrap items-center gap-2">{e.libelle}
    {e.etiquette === 'EXEMPLE' && <Puce teinte="violet">EXEMPLE (données fictives)</Puce>}
    <Puce teinte={e.seuil.atteint ? 'vert' : 'gris'}>seuil {e.seuil.observe} / {e.seuil.requis} {e.seuil.unite}</Puce></span>}>
    {e.message && <ReferentielVide>{e.message}. La prévision s'affichera quand l'historique réel suffira (seuils réglables par l'administrateur).</ReferentielVide>}
    <div className="mt-3">{children}</div>
    {e.limites.length > 0 && (
      <details className="mt-3 text-xs text-texte-3"><summary className="cursor-pointer font-semibold">Limites de la méthode</summary>
        <ul className="mt-1 list-disc pl-5">{e.limites.map((l) => <li key={l}>{l}</li>)}</ul></details>
    )}
    <Provenance source={`${e.source} ; période ${e.periode.debut ?? '?'} au ${e.periode.fin ?? '?'}`} heure={e.calcule_le ? new Date(e.calcule_le) : null} />
  </Panneau>
);

const Tableau = ({ entetes, children }: { entetes: string[]; children: ReactNode }) => (
  <div className="overflow-x-auto">
    <table className={TABLEAU}>
      <thead><tr>{entetes.map((h) => <th key={h} className={ENTETE_COLONNE}>{h}</th>)}</tr></thead>
      <tbody>{children}</tbody>
    </table>
  </div>
);

const Production = ({ e }: { e: EnveloppePrevision }) => {
  const lignes = lignesDe(e);
  if (lignes.length === 0) return <SansDonnees detail="Aucune livraison sur la période lue." />;
  return (
    <Tableau entetes={['Shift', 'Tonnes / jour', 'Intervalle (10e-90e)', 'Voyages / jour', 'Intervalle', 'Tendance (t/jour)', 'Jours observés', 'Seuil', 'Fiabilité']}>
      {lignes.map((l) => (
        <tr key={`${String(l.shift_id)}-${String(l.total)}`} className={LIGNE_TABLEAU}>
          <td className={`${CELLULE} font-medium`}>{s(l.shift)}</td>
          <td className={CELLULE}>{afficher(l.tonnes_par_jour, 't')}</td>
          <td className={CELLULE}>{afficherIntervalle(l.tonnes_intervalle, 't')}</td>
          <td className={CELLULE}>{afficher(l.voyages_par_jour)}</td>
          <td className={CELLULE}>{afficherIntervalle(l.voyages_intervalle)}</td>
          <td className={CELLULE}>{afficher(l.tendance_tonnes_par_jour)}</td>
          <td className={CELLULE}>{afficher(l.jours_observes)}</td>
          <td className={CELLULE}><Seuil ligne={l} /></td>
          <td className={CELLULE}><Fiabilite valeur={l.fiabilite} /></td>
        </tr>
      ))}
    </Tableau>
  );
};

const Cycle = ({ e }: { e: EnveloppePrevision }) => {
  const lignes = lignesDe(e);
  if (lignes.length === 0) return <SansDonnees detail="Aucun cycle mesuré (arrivée au chargement à l'arrivée suivante) sur la période." />;
  return (
    <Tableau entetes={['Chargement', 'Destination', 'Heure', 'Cycle prévu (médiane)', 'Intervalle (10e-90e)', 'Rotation', 'Rotations', 'Seuil', 'Fiabilité']}>
      {lignes.map((l) => (
        <tr key={`${String(l.site_id)}-${String(l.destination_id)}-${String(l.heure)}`} className={LIGNE_TABLEAU}>
          <td className={CELLULE}>{s(l.site)}</td>
          <td className={CELLULE}>{s(l.destination)}</td>
          <td className={CELLULE}>{typeof l.heure === 'number' ? `${l.heure} h` : '—'}</td>
          <td className={CELLULE}>{afficher(l.cycle_prevu_min, 'min')}</td>
          <td className={CELLULE}>{afficherIntervalle(l.cycle_intervalle_min, 'min')}</td>
          <td className={CELLULE}>{afficher(l.rotation_prevue_min, 'min')}</td>
          <td className={CELLULE}>{afficher(l.rotations)}</td>
          <td className={CELLULE}><Seuil ligne={l} /></td>
          <td className={CELLULE}><Fiabilite valeur={l.fiabilite} /></td>
        </tr>
      ))}
    </Tableau>
  );
};

const Maintenance = ({ e }: { e: EnveloppePrevision }) => {
  const lignes = lignesDe(e);
  if (lignes.length === 0) return <SansDonnees detail="Aucun engin dans vos sites autorisés." />;
  return (
    <>
      {e.seuil.observe === 0 && (
        <ReferentielVide>Aucun intervalle d'entretien saisi : l'administrateur le renseigne par engin ou par type (source : constructeur, contrat Neemba). Aucun intervalle n'est supposé.</ReferentielVide>
      )}
      <Tableau entetes={['Engin', 'Statut', 'Consommé', 'Reste', 'Échéance prévue', 'Rythme', 'Pannes / 1000 km', 'Risque', 'Explication']}>
        {lignes.map((l) => (
          <tr key={String(l.vehicle_id)} className={LIGNE_TABLEAU}>
            <td className={`${CELLULE} font-medium`}>{s(l.engin)}</td>
            <td className={CELLULE}><Puce teinte={TEINTE_ENTRETIEN[String(l.statut)] ?? 'gris'}>{LIBELLES_STATUT_ENTRETIEN[String(l.statut)] ?? s(l.statut)}</Puce></td>
            <td className={CELLULE}>{afficher(l.consomme_pourcent, '%')}</td>
            <td className={CELLULE}>{l.reste_km != null ? afficher(l.reste_km, 'km') : afficher(l.reste_heures, 'h')}</td>
            <td className={CELLULE}>{s(l.echeance_prevue, 'non datée')}</td>
            <td className={CELLULE}>{l.rythme_km_jour != null ? afficher(l.rythme_km_jour, 'km/j') : afficher(l.rythme_heures_jour, 'h/j')}</td>
            <td className={CELLULE}>{l.taux_pannes_1000km != null ? afficher(l.taux_pannes_1000km) : <span className="text-xs text-texte-3">{s(l.taux_message)}</span>}</td>
            <td className={CELLULE}>{l.a_risque === true ? <Puce teinte="rouge">à risque</Puce> : '—'}</td>
            <td className={`${CELLULE} text-xs text-texte-2`}>{s(l.explication)}</td>
          </tr>
        ))}
      </Tableau>
    </>
  );
};

const Carburant = ({ e }: { e: EnveloppePrevision }) => {
  const cuves = lignesDe(e, 'cuves');
  const engins = lignesDe(e, 'engins');
  return (
    <div className="grid gap-4">
      <div>
        <h3 className="mb-1 text-sm font-bold text-texte-2">Cuves : épuisement au rythme actuel</h3>
        {cuves.length === 0 ? <SansDonnees detail="Aucune cuve active dans vos sites autorisés." /> : (
          <Tableau entetes={['Cuve', 'Solde', 'Sortie / jour', 'Seuil d\'alerte atteint le', 'Épuisement prévu', 'Jours de sortie', 'Seuil', 'Fiabilité']}>
            {cuves.map((l) => (
              <tr key={String(l.stockage_id)} className={LIGNE_TABLEAU}>
                <td className={`${CELLULE} font-medium`}>{s(l.cuve)}</td>
                <td className={CELLULE}>{afficher(l.solde_litres, 'L')}</td>
                <td className={CELLULE}>{afficher(l.sortie_litres_jour, 'L')}</td>
                <td className={CELLULE}>{s(l.seuil_alerte_prevu, 'non daté')}</td>
                <td className={CELLULE}>{s(l.epuisement_prevu, 'non daté')}</td>
                <td className={CELLULE}>{afficher(l.jours_sortie)}</td>
                <td className={CELLULE}><Seuil ligne={l} /></td>
                <td className={CELLULE}><Fiabilite valeur={l.fiabilite} /></td>
              </tr>
            ))}
          </Tableau>
        )}
      </div>
      <div>
        <h3 className="mb-1 text-sm font-bold text-texte-2">Engins : consommation prévue</h3>
        {engins.length === 0 ? <SansDonnees detail="Aucune distribution valide à un engin sur la période." /> : (
          <Tableau entetes={['Engin', 'Pleins', 'L/100 km', 'L/h', 'Prévu sur 7 jours', 'Seuil', 'Fiabilité']}>
            {engins.map((l) => (
              <tr key={String(l.vehicle_id)} className={LIGNE_TABLEAU}>
                <td className={`${CELLULE} font-medium`}>{s(l.engin)}</td>
                <td className={CELLULE}>{afficher(l.pleins)}</td>
                <td className={CELLULE}>{l.l_100km != null ? afficher(l.l_100km) : <span className="text-xs text-texte-3">{s(l.l_100km_message, 'non publié')}</span>}</td>
                <td className={CELLULE}>{l.l_heure != null ? afficher(l.l_heure) : <span className="text-xs text-texte-3">{s(l.l_heure_message, 'non publié')}</span>}</td>
                <td className={CELLULE}>{afficher(l.litres_prevus_7j, 'L')}</td>
                <td className={CELLULE}><Seuil ligne={l} /></td>
                <td className={CELLULE}><Fiabilite valeur={l.fiabilite} /></td>
              </tr>
            ))}
          </Tableau>
        )}
      </div>
    </div>
  );
};

interface Shift { id: string; display_name: string }

const PropositionDispatch = ({ dateInit, siteInit, shiftInit }: { dateInit: string; siteInit: string; shiftInit: string }) => {
  const { sites } = useSite();
  const { hasPermission } = useAuth();
  const peutEcrire = hasPermission('trips', 'create') || hasPermission('trips', 'edit');
  const [date, setDate] = useState(dateInit);
  const [site, setSite] = useState(siteInit);
  const [shift, setShift] = useState(shiftInit);
  const [shifts, setShifts] = useState<Shift[]>([]);
  const [resultat, setResultat] = useState<ResultatOptimise | null>(null);
  const [erreur, setErreur] = useState('');
  const [enCours, setEnCours] = useState(false);
  const [motifs, setMotifs] = useState<Record<string, string>>({});

  useEffect(() => {
    supabase.from('work_shifts').select('id, display_name').eq('is_active', true).order('shift_order')
      .then(({ data }) => setShifts((data ?? []) as Shift[]));
  }, []);

  const calculer = useCallback(async () => {
    if (!site || !shift) { setResultat(null); return; }
    setEnCours(true);
    const { data, error } = await supabase.rpc('proposer_dispatch_optimise', { p_site: site, p_shift: shift, p_date: date });
    setEnCours(false);
    if (error) { setErreur(`Proposition non calculée : ${messageErreur(error)}`); setResultat(null); return; }
    const r = normaliserOptimise(data);
    if (!r) { setErreur('Proposition non calculée : réponse du serveur inattendue.'); setResultat(null); return; }
    setErreur('');
    setResultat(r);
  }, [date, site, shift]);
  useEffect(() => { calculer(); }, [calculer]);

  const accepter = async (id: string, tripId: string, reference: string, derogation: boolean) => {
    const motif = (motifs[tripId] ?? '').trim();
    if (derogation && motif.length < 5) { setErreur(`${reference} : tare non validée, saisir le motif de dérogation avant d'accepter.`); return; }
    setEnCours(true);
    const v = await supabase.rpc('version_dispatch_voyage', { p_trip_id: tripId });
    const { error } = v.error ? v : await supabase.rpc('accepter_proposition_optimisee', {
      p_id: id, p_version_attendue: v.data, p_derogation_motif: derogation ? motif : null,
    });
    setEnCours(false);
    if (error) { setErreur(`${reference} : ${messageErreur(error)}`); return; }
    calculer();
  };

  const ecarter = async (id: string, tripId: string, reference: string) => {
    const motif = (motifs[tripId] ?? '').trim();
    if (motif.length < 5) { setErreur(`${reference} : motif de 5 caractères au moins pour écarter.`); return; }
    setEnCours(true);
    const { error } = await supabase.rpc('ecarter_proposition_optimisee', { p_id: id, p_motif: motif });
    setEnCours(false);
    if (error) { setErreur(`${reference} : ${messageErreur(error)}`); return; }
    calculer();
  };

  return (
    <Panneau titre={<span className="flex flex-wrap items-center gap-2">Proposition optimisée du dispatch
      {resultat?.etiquette === 'EXEMPLE' && <Puce teinte="violet">EXEMPLE (données fictives)</Puce>}</span>}
      action={<button onClick={calculer} disabled={enCours} className="flex items-center gap-2 rounded-xl border border-bordure px-3 py-2 text-sm font-semibold disabled:opacity-50">
        <RefreshCw className="h-4 w-4" /> Recalculer</button>}>
      <div className="mb-3 flex flex-wrap gap-2 text-sm">
        <input type="date" value={date} onChange={(e) => setDate(e.target.value)} aria-label="Date du shift" className="rounded-lg border border-bordure px-2 py-1" />
        <select value={site} onChange={(e) => setSite(e.target.value)} aria-label="Point de chargement" className="rounded-lg border border-bordure px-2 py-1">
          <option value="">Point de chargement…</option>
          {sites.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}
        </select>
        <select value={shift} onChange={(e) => setShift(e.target.value)} aria-label="Shift" className="rounded-lg border border-bordure px-2 py-1">
          <option value="">Shift…</option>
          {shifts.map((x) => <option key={x.id} value={x.id}>{x.display_name}</option>)}
        </select>
      </div>
      {erreur && <p role="alert" className="mb-3 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {(!site || !shift) && <SansDonnees message="Choisir un point de chargement et un shift" detail="La proposition porte sur les voyages préparés du shift." />}
      {resultat?.poidsAConfirmer && (
        <ReferentielVide>Poids attente ({resultat.poids.attente ?? '?'}) et équilibre ({resultat.poids.equilibre ?? '?'}) proposés par défaut, à confirmer par le propriétaire. Le système propose, le dispatcher décide.</ReferentielVide>
      )}
      {resultat && resultat.propositions.length === 0 && <SansDonnees message="Aucune proposition" detail="Aucun voyage préparé, ou aucun couple camion et chauffeur sans contrainte bloquante." />}
      {resultat && resultat.propositions.length > 0 && (
        <>
          <p className="mb-2 text-xs text-texte-2">
            Comparaison : approche connue {afficher(resultat.comparaison.recommandation.km_approche_connus, 'km')} (recommandation) contre {afficher(resultat.comparaison.optimisee.km_approche_connus, 'km')} (optimisée) ;
            charge maximale sur le shift {afficher(resultat.comparaison.recommandation.charge_max_shift)} contre {afficher(resultat.comparaison.optimisee.charge_max_shift)}.
          </p>
          <ul className="divide-y divide-bordure" aria-label="Propositions optimisées">
            {resultat.propositions.map((p) => (
              <li key={p.trip_id} className="py-3 text-sm">
                <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
                  <span className="font-semibold text-texte">{p.reference}</span>
                  <span className="text-texte-3">→ {p.destination ?? 'destination non renseignée'}</span>
                  <span>{p.camion} · {p.chauffeur} · {p.engin ?? 'sans engin'}</span>
                  <Puce teinte="bleu">coût {p.cout ?? '—'}</Puce>
                  {p.identique_recommandation ? <Puce teinte="gris">identique à la recommandation</Puce>
                    : <Puce teinte="orange">recommandation : {p.recommandation.camion} · {p.recommandation.chauffeur}</Puce>}
                  {p.derogation_tare_requise && <Puce teinte="orange">dérogation tare</Puce>}
                </div>
                <p className="mt-1 text-xs text-texte-3">{p.explication}</p>
                {peutEcrire && p.proposition_id && (
                  <div className="mt-2 flex flex-wrap items-center gap-2">
                    <input value={motifs[p.trip_id] ?? ''} onChange={(e) => setMotifs((m) => ({ ...m, [p.trip_id]: e.target.value }))}
                      aria-label={`Motif ${p.reference}`} placeholder={p.derogation_tare_requise ? 'Motif (dérogation tare ou écart)' : 'Motif pour écarter'}
                      className="min-w-0 flex-1 rounded-lg border border-bordure px-2 py-1 text-sm" />
                    <button onClick={() => accepter(p.proposition_id as string, p.trip_id, p.reference, p.derogation_tare_requise)} disabled={enCours}
                      className="flex items-center gap-1 rounded-lg bg-green-600 px-3 py-1 text-xs font-bold text-white disabled:opacity-50">
                      <Check className="h-3 w-3" /> Accepter
                    </button>
                    <button onClick={() => ecarter(p.proposition_id as string, p.trip_id, p.reference)} disabled={enCours}
                      className="flex items-center gap-1 rounded-lg border border-danger-point/30 px-3 py-1 text-xs font-bold text-danger-texte disabled:opacity-50">
                      <X className="h-3 w-3" /> Écarter
                    </button>
                  </div>
                )}
              </li>
            ))}
          </ul>
        </>
      )}
      {resultat && resultat.sans.length > 0 && (
        <div className="mt-3"><h3 className="mb-1 text-sm font-bold text-texte-2">Voyages sans proposition</h3>
          <ul className="text-xs text-texte-2">{resultat.sans.map((x) => <li key={x.reference}>{x.reference} : {x.raison}</li>)}</ul></div>
      )}
      {resultat && resultat.limites.length > 0 && (
        <details className="mt-3 text-xs text-texte-3"><summary className="cursor-pointer font-semibold">Limites de la méthode</summary>
          <ul className="mt-1 list-disc pl-5">{resultat.limites.map((l) => <li key={l}>{l}</li>)}</ul></details>
      )}
      <Provenance source={`${resultat?.source ?? 'proposer_dispatch_optimise'} ; ${resultat?.journalise ? 'propositions journalisées (acceptées ou écartées par un humain)' : 'calcul non journalisé (lecture seule)'}`}
        heure={resultat?.calcule_le ? new Date(resultat.calcule_le) : null} />
    </Panneau>
  );
};

interface Parametre { code: string; groupe: string; libelle: string; unite: string; valeur: number; a_confirmer: boolean; description: string; modifie_le: string }

// Seuils, fenetres et poids (D-244) : lecture par tous ; ecriture par
// definir_parametre_prevision (administrateur ou parametrage), motif et journal.
const Parametres = () => {
  const { hasPermission } = useAuth();
  const peutEcrire = hasPermission('settings', 'edit');
  const [lignes, setLignes] = useState<Parametre[] | null>(null);
  const [saisies, setSaisies] = useState<Record<string, { valeur: string; motif: string }>>({});
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const { data, error } = await supabase.from('previsions_parametres')
      .select('code, groupe, libelle, unite, valeur, a_confirmer, description, modifie_le').order('groupe').order('code');
    if (error) { setErreur(error.message); return; }
    setErreur('');
    setLignes((data ?? []) as Parametre[]);
    setHeure(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const enregistrer = async (code: string) => {
    const x = saisies[code];
    const valeur = Number((x?.valeur ?? '').replace(',', '.'));
    if (!x || x.valeur.trim() === '' || !Number.isFinite(valeur)) { setErreur(`${code} : valeur numérique requise.`); return; }
    const { error } = await supabase.rpc('definir_parametre_prevision', { p_code: code, p_valeur: valeur, p_motif: x.motif });
    if (error) { setErreur(`${code} : ${error.message}`); return; }
    setSaisies((m) => { const n = { ...m }; delete n[code]; return n; });
    charger();
  };

  return (
    <Panneau titre="Seuils, fenêtres et poids des prévisions">
      {erreur && <p role="alert" className="mb-3 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {lignes?.some((l) => l.a_confirmer) && (
        <ReferentielVide>Valeurs proposées par défaut, à confirmer par le propriétaire. Toute modification exige un motif et est journalisée.</ReferentielVide>
      )}
      {lignes && (
        <Tableau entetes={['Groupe', 'Paramètre', 'Valeur', 'État', 'Description', ...(peutEcrire ? ['Modifier'] : [])]}>
          {lignes.map((l) => (
            <tr key={l.code} className={LIGNE_TABLEAU}>
              <td className={CELLULE}>{l.groupe}</td>
              <td className={`${CELLULE} font-medium`}>{l.libelle}</td>
              <td className={CELLULE}>{l.valeur} {l.unite}</td>
              <td className={CELLULE}>{l.a_confirmer ? <Puce teinte="orange">à confirmer</Puce> : <Puce teinte="vert">confirmé</Puce>}</td>
              <td className={`${CELLULE} text-xs text-texte-2`}>{l.description}</td>
              {peutEcrire && (
                <td className={CELLULE}>
                  <div className="flex flex-wrap gap-1">
                    <input aria-label={`Valeur ${l.libelle}`} value={saisies[l.code]?.valeur ?? ''} placeholder={String(l.valeur)}
                      onChange={(e) => setSaisies((m) => ({ ...m, [l.code]: { valeur: e.target.value, motif: m[l.code]?.motif ?? '' } }))}
                      className="w-20 rounded-lg border border-bordure px-2 py-1 text-sm" />
                    <input aria-label={`Motif ${l.libelle}`} value={saisies[l.code]?.motif ?? ''} placeholder="Motif"
                      onChange={(e) => setSaisies((m) => ({ ...m, [l.code]: { valeur: m[l.code]?.valeur ?? '', motif: e.target.value } }))}
                      className="w-32 rounded-lg border border-bordure px-2 py-1 text-sm" />
                    <button onClick={() => enregistrer(l.code)} disabled={!saisies[l.code]}
                      className="rounded-lg border border-bordure px-2 py-1 text-xs font-semibold disabled:opacity-50">Enregistrer</button>
                  </div>
                </td>
              )}
            </tr>
          ))}
        </Tableau>
      )}
      <Provenance source="previsions_parametres (journal previsions_parametres_journal) ; intervalles d'entretien : definir_intervalle_entretien" heure={heure} />
    </Panneau>
  );
};

const FONCTIONS: Record<Exclude<Onglet, 'dispatch' | 'parametres'>, { rpc: string; site: boolean; code: string }> = {
  production: { rpc: 'prevision_production', site: true, code: 'production' },
  cycle: { rpc: 'prevision_temps_cycle', site: true, code: 'temps_cycle' },
  maintenance: { rpc: 'prevision_maintenance', site: false, code: 'maintenance' },
  carburant: { rpc: 'prevision_carburant', site: true, code: 'carburant' },
};

export const PrevisionsView = () => {
  const route = useRoute();
  const { siteId } = useSite();
  const [onglet, setOnglet] = useState<Onglet>(() => (ONGLETS.some((o) => o.id === route.requete.onglet) ? route.requete.onglet as Onglet : 'production'));
  const [mode, setMode] = useState<'reel' | 'exemple'>('reel');
  const [enveloppe, setEnveloppe] = useState<EnveloppePrevision | null>(null);
  const [erreur, setErreur] = useState('');
  const [chargement, setChargement] = useState(false);

  const charger = useCallback(async () => {
    if (onglet === 'dispatch' || onglet === 'parametres') return;
    const f = FONCTIONS[onglet];
    setChargement(true);
    const { data, error } = await supabase.rpc(f.rpc, f.site ? { p_site: siteId || null, p_mode: mode } : { p_mode: mode });
    setChargement(false);
    if (error) { setErreur(`Prévision non calculée : ${error.message}`); setEnveloppe(null); return; }
    const e = normaliserEnveloppe(data);
    if (!e) { setErreur('Prévision non calculée : réponse du serveur inattendue.'); setEnveloppe(null); return; }
    setErreur('');
    setEnveloppe(e);
  }, [onglet, mode, siteId]);
  useEffect(() => { charger(); }, [charger]);

  return (
    <div className="space-y-4">
      <AideEcran vue="previsions" />
      <p className="text-sm text-texte-2">
        Prévisions calculées sur l'historique réel (données d'exemple exclues), publiées seulement au-delà des seuils réglables.
        Le système propose, l'humain décide : aucune prévision ne modifie une donnée.
      </p>
      <div className="flex flex-wrap items-center gap-2" role="tablist" aria-label="Prévisions">
        {ONGLETS.map((o) => (
          <button key={o.id} role="tab" aria-selected={onglet === o.id} onClick={() => setOnglet(o.id)}
            className={`rounded-xl px-3 py-2 text-sm font-semibold ${onglet === o.id ? 'bg-action-doux text-action-doux-texte' : 'border border-bordure text-texte-2'}`}>
            {o.libelle}
          </button>
        ))}
        {onglet !== 'dispatch' && onglet !== 'parametres' && (
          <>
            <label className="ml-auto flex items-center gap-2 text-sm text-texte-2">
              <input type="checkbox" checked={mode === 'exemple'} onChange={(e) => setMode(e.target.checked ? 'exemple' : 'reel')} />
              Mode exemple (données fictives seules, étiquetées EXEMPLE)
            </label>
            <button onClick={charger} disabled={chargement} className="flex items-center gap-2 rounded-xl border border-bordure px-3 py-2 text-sm font-semibold disabled:opacity-50">
              <RefreshCw className="h-4 w-4" /> Actualiser
            </button>
          </>
        )}
      </div>
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {onglet === 'parametres' ? <Parametres /> : onglet === 'dispatch' ? (
        <PropositionDispatch dateInit={route.requete.date ?? ymd(new Date())} siteInit={route.requete.site ?? siteId ?? ''} shiftInit={route.requete.shift ?? ''} />
      ) : enveloppe && enveloppe.code === FONCTIONS[onglet].code && (
        <Carte e={enveloppe}>
          {onglet === 'production' && <Production e={enveloppe} />}
          {onglet === 'cycle' && <Cycle e={enveloppe} />}
          {onglet === 'maintenance' && <Maintenance e={enveloppe} />}
          {onglet === 'carburant' && <Carburant e={enveloppe} />}
        </Carte>
      )}
    </div>
  );
};
