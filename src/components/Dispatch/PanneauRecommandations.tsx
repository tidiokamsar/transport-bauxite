import { useCallback, useEffect, useState } from 'react';
import { Check, RefreshCw, X } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, ReferentielVide, SansDonnees } from '../ui/Panneau';
import { messageErreur } from './controle';
import { normaliserResultat } from './recommandations';
import { CELLULE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';

// Recommandations calculees au serveur (D-163, niveau 2 du CDC 9.4) : le
// serveur propose et explique, le dispatcher decide. Accepter passe par
// affecter_voyage (controles inchanges) ; ecarter exige un motif.

export interface Critere { code: string; libelle: string; poids: number; note: number | null; evalue: boolean; detail: string; sens: string }
interface Contrainte { code: string; libelle: string; ok: boolean; bloquant: boolean }
interface Alternative { camion_id: string; camion: string; chauffeur: string; score: number | null; ecart: number | null; approche_km: number | null }
export interface Recommandation {
  recommandation_id: string | null;
  trip_id: string;
  reference: string;
  destination: string | null;
  camion_id: string; camion: string;
  chauffeur_id: string; chauffeur: string;
  engin_id: string | null; engin: string | null;
  score: number | null;
  temps_estime_min: number | null; temps_source: string;
  approche_km: number | null; approche_source: string;
  criteres: Critere[]; criteres_besoin: Critere[];
  contraintes: Contrainte[];
  favorables: string[]; defavorables: string[]; non_evalues: string[];
  alternatives: Alternative[];
  derogation_tare_requise: boolean;
  instantane: Record<string, unknown>;
}
export interface ResultatRecommandation {
  calcule_le: string;
  journalise: boolean;
  poids_a_confirmer: boolean;
  recommandations: Recommandation[];
  sans_recommandation: { trip_id: string; reference: string; raison: string }[];
  camions_ecartes: { camion_id: string; camion: string; raison: string }[];
}

const SENS: Record<string, { libelle: string; teinte: 'vert' | 'rouge' | 'gris' | 'orange' }> = {
  favorable: { libelle: 'favorable', teinte: 'vert' },
  defavorable: { libelle: 'défavorable', teinte: 'rouge' },
  neutre: { libelle: 'neutre', teinte: 'orange' },
  non_evalue: { libelle: 'non évalué', teinte: 'gris' },
};

export const PanneauRecommandations = ({
  date, site, shift, peutEcrire, actualisation, onModifie,
}: {
  date: string; site: string; shift: string; peutEcrire: boolean; actualisation: number; onModifie: () => void;
}) => {
  const [resultat, setResultat] = useState<ResultatRecommandation | null>(null);
  const [erreur, setErreur] = useState('');
  const [enCours, setEnCours] = useState(false);
  const [ouverte, setOuverte] = useState<string | null>(null);
  const [motifs, setMotifs] = useState<Record<string, string>>({});

  const calculer = useCallback(async () => {
    setEnCours(true);
    const { data, error } = await supabase.rpc('recommander_affectations', { p_site: site, p_shift: shift, p_date: date });
    setEnCours(false);
    if (error) { setErreur('Recommandations non calculées : ' + messageErreur(error)); setResultat(null); return; }
    const normalise = normaliserResultat(data);
    if (!normalise) { setErreur('Recommandations non calculées : réponse du serveur inattendue.'); setResultat(null); return; }
    setErreur('');
    setResultat(normalise);
  }, [date, site, shift]);

  useEffect(() => { calculer(); }, [calculer, actualisation]);

  const accepter = async (r: Recommandation) => {
    const motif = (motifs[r.trip_id] ?? '').trim();
    if (r.derogation_tare_requise && motif.length < 5) {
      setErreur(`${r.reference} : tare non validée, saisir le motif de dérogation avant d'accepter.`);
      return;
    }
    setEnCours(true);
    const v = await supabase.rpc('version_dispatch_voyage', { p_trip_id: r.trip_id });
    const { error } = v.error ? v : await supabase.rpc('affecter_voyage', {
      p_trip_id: r.trip_id, p_decision: 'acceptee',
      p_vehicle_id: r.camion_id, p_driver_id: r.chauffeur_id, p_loader_vehicle_id: r.engin_id,
      p_recommandation: r.instantane, p_motif: null, p_version_attendue: v.data,
      p_derogation_motif: r.derogation_tare_requise ? motif : null,
    });
    setEnCours(false);
    if (error) { setErreur(`${r.reference} : ${messageErreur(error)}`); return; }
    onModifie();
  };

  const ecarter = async (r: Recommandation) => {
    const motif = (motifs[r.trip_id] ?? '').trim();
    if (!r.recommandation_id) return;
    if (motif.length < 5) { setErreur(`${r.reference} : motif de 5 caractères au moins pour écarter.`); return; }
    setEnCours(true);
    const { error } = await supabase.rpc('ecarter_recommandation', { p_id: r.recommandation_id, p_motif: motif });
    setEnCours(false);
    if (error) { setErreur(`${r.reference} : ${messageErreur(error)}`); return; }
    calculer();
  };

  return (
    <Panneau titre="Recommandations" action={
      <button onClick={calculer} disabled={enCours} className="flex items-center gap-2 rounded-xl border border-bordure px-3 py-2 text-sm font-semibold disabled:opacity-50">
        <RefreshCw className="h-4 w-4" /> Recalculer
      </button>}>
      {erreur && <p role="alert" className="mb-3 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {resultat?.poids_a_confirmer && (
        <ReferentielVide>Poids des critères proposés par défaut, à confirmer par le propriétaire (Paramètres, recommandation du dispatch). Le système recommande, le dispatcher décide.</ReferentielVide>
      )}
      {resultat && resultat.recommandations.length === 0 && (
        <SansDonnees message="Aucune recommandation" detail="Aucun voyage préparé à affecter, ou aucun couple camion et chauffeur sans contrainte bloquante (voir ci-dessous)." />
      )}
      {resultat && resultat.recommandations.length > 0 && (
        <ul className="divide-y divide-bordure" aria-label="Recommandations">
          {resultat.recommandations.map((r) => (
            <li key={r.trip_id} className="py-3 text-sm">
              <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
                <span className="font-semibold text-texte">{r.reference}</span>
                <span className="text-texte-3">→ {r.destination ?? 'destination non renseignée'}</span>
                <span className="text-texte">{r.camion} · {r.chauffeur} · {r.engin ?? 'sans engin'}</span>
                <Puce teinte="bleu">score {r.score ?? '—'}</Puce>
                {r.derogation_tare_requise && <Puce teinte="orange">dérogation tare</Puce>}
                <span className="text-xs text-texte-3">temps estimé : {r.temps_estime_min != null ? `${r.temps_estime_min} min` : 'inconnu'}</span>
                <button onClick={() => setOuverte(ouverte === r.trip_id ? null : r.trip_id)} className="text-xs font-semibold text-action-doux-texte underline">
                  {ouverte === r.trip_id ? 'Masquer l\'explication' : 'Explication'}
                </button>
              </div>
              {peutEcrire && (
                <div className="mt-2 flex flex-wrap items-center gap-2">
                  <input value={motifs[r.trip_id] ?? ''} onChange={(e) => setMotifs((m) => ({ ...m, [r.trip_id]: e.target.value }))}
                    aria-label={`Motif ${r.reference}`} placeholder={r.derogation_tare_requise ? 'Motif (dérogation tare ou écart)' : 'Motif pour écarter'}
                    className="min-w-0 flex-1 rounded-lg border border-bordure px-2 py-1 text-sm" />
                  <button onClick={() => accepter(r)} disabled={enCours} className="flex items-center gap-1 rounded-lg bg-green-600 px-3 py-1 text-xs font-bold text-white disabled:opacity-50">
                    <Check className="h-3 w-3" /> Accepter
                  </button>
                  <button onClick={() => ecarter(r)} disabled={enCours || !r.recommandation_id} className="flex items-center gap-1 rounded-lg border border-danger-point/30 px-3 py-1 text-xs font-bold text-danger-texte disabled:opacity-50">
                    <X className="h-3 w-3" /> Écarter
                  </button>
                </div>
              )}
              {ouverte === r.trip_id && (
                <div className="mt-3 grid gap-3 rounded-xl bg-surface-2 p-3 lg:grid-cols-2">
                  <div>
                    <h3 className="mb-1 text-xs font-bold uppercase text-texte-3">Critères pondérés</h3>
                    <table className={TABLEAU}>
                      <tbody>
                        {r.criteres.map((c) => (
                          <tr key={c.code} className={LIGNE_TABLEAU}>
                            <td className={`${CELLULE} font-medium`}>{c.libelle}</td>
                            <td className={`${CELLULE} text-texte-3`}>poids {c.poids}</td>
                            <td className={CELLULE}>{c.note != null ? c.note.toFixed(2) : '—'}</td>
                            <td className={CELLULE}><Puce teinte={SENS[c.sens]?.teinte ?? 'gris'}>{SENS[c.sens]?.libelle ?? c.sens}</Puce></td>
                            <td className={`${CELLULE} text-texte-2`}>{c.detail}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                    <p className="mt-2 text-xs text-texte-3">Temps : {r.temps_source}. Approche : {r.approche_km != null ? `${r.approche_km} km (${r.approche_source})` : 'inconnue'}.</p>
                    <p className="mt-1 text-xs text-texte-3">Priorité du besoin : {r.criteres_besoin.map((c) => `${c.libelle} (${c.detail})`).join(' ; ')}.</p>
                  </div>
                  <div>
                    <h3 className="mb-1 text-xs font-bold uppercase text-texte-3">Contraintes vérifiées</h3>
                    <ul className="mb-2 text-xs">
                      {r.contraintes.map((c) => (
                        <li key={c.code}>{c.ok ? '✓' : '✗'} {c.libelle}{c.bloquant ? ' (bloquante)' : ''}</li>
                      ))}
                    </ul>
                    <h3 className="mb-1 text-xs font-bold uppercase text-texte-3">Alternatives classées</h3>
                    {r.alternatives.length === 0 ? <p className="text-xs text-texte-3">Aucune alternative.</p> : (
                      <ol className="list-decimal pl-4 text-xs">
                        {r.alternatives.map((a) => (
                          <li key={a.camion_id}>{a.camion} · {a.chauffeur} : score {a.score ?? '—'} (écart {a.ecart ?? '—'})</li>
                        ))}
                      </ol>
                    )}
                  </div>
                </div>
              )}
            </li>
          ))}
        </ul>
      )}
      {resultat && resultat.sans_recommandation.length > 0 && (
        <div className="mt-4">
          <h3 className="mb-1 text-sm font-bold text-texte-2">Voyages sans recommandation</h3>
          <ul className="text-xs text-texte-2">
            {resultat.sans_recommandation.map((s) => <li key={s.trip_id}>{s.reference} : {s.raison}</li>)}
          </ul>
        </div>
      )}
      {resultat && resultat.camions_ecartes.length > 0 && (
        <div className="mt-4">
          <h3 className="mb-1 text-sm font-bold text-texte-2">Camions écartés (contraintes bloquantes)</h3>
          <ul className="text-xs text-texte-2">
            {resultat.camions_ecartes.map((c) => <li key={c.camion_id}>{c.camion} : {c.raison}</li>)}
          </ul>
        </div>
      )}
      <Provenance source={`recommander_affectations (serveur, déterministe) : critères pondérés configurables, contraintes bloquantes ; ${resultat?.journalise ? 'propositions journalisées et comparées aux décisions' : 'calcul non journalisé (lecture seule)'}`}
        heure={resultat?.calcule_le ? new Date(resultat.calcule_le) : null} />
    </Panneau>
  );
};
