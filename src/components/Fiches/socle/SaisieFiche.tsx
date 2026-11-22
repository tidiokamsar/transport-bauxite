import { useCallback, useEffect, useMemo, useState } from 'react';
import { Plus, ScanLine } from 'lucide-react';
import { supabase } from '../../../lib/supabase';
import { CHAMP_FENETRE } from '../../ui/Fenetre';
import { Panneau, SansDonnees } from '../../ui/Panneau';
import { ListePieces } from '../../ui/PiecesJointes';
import { EtatFiche } from './LienFiche';
import {
  dateFr, grilleDe, heureEtape, heureVersIso, isoVersHeure, lireFeuille, sectionDe, trouverFiche,
  type ColonneGabarit, type Feuille,
} from './socle';

// « Saisir une fiche » (D-138, gestes 3 et 4), meme page dans chaque module :
// le numero est tape ou scanne (douchette : numero puis Entree) ; l'ecran
// reprend EXACTEMENT le gabarit du papier (memes cases, meme ordre, memes
// libelles) ; le scan se joint a la fiche ; la validation revient a une autre
// personne. Avant validation, rien ne compte (regle serveur).

type Ligne = Record<string, string>;

const ligneVide = (rang: number, tripId = ''): Ligne => ({ rang: String(rang), trip_id: tripId });

const lignesInitiales = (f: Feuille, colonnes: ColonneGabarit[]): Ligne[] => {
  if (f.lignes.length) {
    return f.lignes.map((l) => {
      const x: Ligne = { rang: String(l.rang), trip_id: l.trip_id ?? '' };
      colonnes.forEach((c) => {
        if (c.type === 'heure') x[c.cle] = isoVersHeure(heureEtape(l, c.cle));
        else if (!['rang', 'voyage'].includes(c.type)) {
          const v = (l as unknown as Record<string, unknown>)[c.cle];
          x[c.cle] = v === null || v === undefined ? '' : String(v);
        }
      });
      return x;
    });
  }
  return f.prevues.length ? f.prevues.map((p, i) => ligneVide(i + 1, p.trip_id)) : [ligneVide(1)];
};

export const SaisieFiche = ({ vue, numeroInitial = '' }: { vue: string; numeroInitial?: string }) => {
  const [numero, setNumero] = useState(numeroInitial);
  const [feuille, setFeuille] = useState<Feuille | null>(null);
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [lignes, setLignes] = useState<Ligne[]>([]);
  const [observations, setObservations] = useState('');
  const [motif, setMotif] = useState('');
  const [occupe, setOccupe] = useState(false);

  const colonnes = useMemo(() => grilleDe(feuille?.gabarit)?.colonnes ?? [], [feuille]);

  const ouvrir = useCallback(async (n: string) => {
    if (!n.trim()) return;
    setErreur(''); setMessage('');
    const r = await trouverFiche(n);
    if (!r.id) { setFeuille(null); setErreur(r.erreur); return; }
    const l = await lireFeuille(r.id);
    setFeuille(l.feuille);
    setErreur(l.erreur);
    if (l.feuille) {
      setLignes(lignesInitiales(l.feuille, grilleDe(l.feuille.gabarit)?.colonnes ?? []));
      setObservations(l.feuille.fiche.note ?? '');
      setMotif('');
    }
  }, []);
  useEffect(() => { if (numeroInitial) ouvrir(numeroInitial); }, [numeroInitial, ouvrir]);

  const recharger = async () => { if (feuille) await ouvrir(feuille.fiche.numero); };
  const f = feuille?.fiche;
  const saisissable = !!f && f.peut_ecrire && (f.etat_visible === 'imprimee' || f.etat_visible === 'a_corriger');
  const correction = f?.etat_visible === 'a_corriger';

  const maj = (i: number, cle: string, v: string) => setLignes((ls) => ls.map((l, k) => (k === i ? { ...l, [cle]: v } : l)));

  const envoyer = async () => {
    if (!f || !feuille) return;
    const remplies = lignes.filter((l) => colonnes.some((c) => !['rang', 'voyage'].includes(c.type) && (l[c.cle] ?? '').trim() !== ''));
    if (!remplies.length) { setErreur('Aucune rotation remplie : recopier la feuille ligne par ligne.'); return; }
    const p_lignes = remplies.map((l) => {
      const etapes: Record<string, string> = {};
      const o: Record<string, unknown> = { rang: Number(l.rang), etapes };
      if (l.trip_id) o.trip_id = l.trip_id;
      colonnes.forEach((c) => {
        const v = (l[c.cle] ?? '').trim();
        if (!v || ['rang', 'voyage'].includes(c.type)) return;
        if (c.type === 'heure') {
          const iso = heureVersIso(f.date_fiche, v, f.shift_debut);
          if (iso) etapes[c.cle] = iso;
        } else o[c.cle] = v;
      });
      return o;
    });
    const illisible = remplies.some((l) => colonnes.some((c) => c.type === 'heure' && (l[c.cle] ?? '').trim() && !heureVersIso(f.date_fiche, l[c.cle], f.shift_debut)));
    if (illisible) { setErreur('Heure illisible : format HH:MM.'); return; }
    setOccupe(true); setErreur('');
    const { data, error } = await supabase.rpc('saisir_fiche_rotation', {
      p_fiche_id: f.id, p_lignes, p_observations: observations.trim() || null, p_motif: motif.trim() || null, p_version: f.version,
    });
    setOccupe(false);
    if (error) { setErreur(error.message); return; }
    const n = (data as { ecarts: number }).ecarts;
    setMessage(`Fiche ${f.numero} saisie : ${n} écart(s) au contrôle. Elle ne compte qu'après validation par une autre personne.`);
    await recharger();
  };

  const decider = async (valider: boolean) => {
    if (!f) return;
    setOccupe(true); setErreur('');
    const { error } = valider
      ? await supabase.rpc('valider_fiche', { p_id: f.id, p_motif: motif.trim() || null, p_version: f.version })
      : await supabase.rpc('renvoyer_fiche_correction', { p_id: f.id, p_motif: motif.trim() });
    setOccupe(false);
    if (error) { setErreur(error.message); return; }
    setMessage(valider ? `Fiche ${f.numero} validée : compteurs et ticket appliqués au voyage.` : `Fiche ${f.numero} renvoyée à corriger.`);
    await recharger();
  };

  const observationsSection = sectionDe(feuille?.gabarit, 'observations');

  return (
    <div className="space-y-5">
      <div>
        <h1 className="text-2xl font-black text-stone-900">Saisir une fiche</h1>
        <p className="text-stone-500">Taper ou scanner le numéro imprimé sur la feuille. L'écran reprend les cases du papier.</p>
        <a href={`#/${vue}`} className="text-sm font-medium text-stone-600 hover:underline">Retour au module</a>
      </div>
      <form onSubmit={(e) => { e.preventDefault(); ouvrir(numero); }} className="flex flex-wrap items-end gap-2">
        <label className="flex flex-col text-sm font-medium text-stone-700">
          Numéro de la fiche
          <span className="relative">
            <ScanLine className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-stone-400" />
            <input autoFocus value={numero} onChange={(e) => setNumero(e.target.value)} placeholder="FR-AAMMJJ-NNN"
              className={`${CHAMP_FENETRE} w-64 pl-9 font-mono`} aria-label="Numéro de la fiche" />
          </span>
        </label>
        <button type="submit" className="rounded-lg bg-orange-800 px-4 py-2 text-sm font-semibold text-white">Ouvrir</button>
      </form>
      {erreur && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700">{erreur}</p>}
      {message && <p role="status" className="rounded-lg bg-green-50 p-3 text-sm text-green-800">{message}</p>}

      {feuille && f && (
        f.type !== 'rotations' ? (
          <SansDonnees message={`Fiche ${f.numero}`} detail="La saisie au gabarit unique est ouverte pour la fiche de rotation (pilote 1). Les autres familles suivent." />
        ) : (
          <>
            <Panneau titre={<span className="flex flex-wrap items-center gap-2">{feuille.gabarit?.nom ?? 'Fiche'} n° <span className="font-mono">{f.numero}</span> <EtatFiche etat={f.etat} /></span>}>
              <p className="mb-3 text-sm text-stone-600">
                {[dateFr(f.date_fiche), f.site, f.shift && `shift ${f.shift}`, f.engin && `camion ${f.engin}`, f.chauffeur && `chauffeur ${f.chauffeur}`, f.agent && `agent ${f.agent}`].filter(Boolean).join(' · ')}
                {' · '}modèle {feuille.gabarit?.code} v{feuille.gabarit?.version}
              </p>
              {correction && f.motif_renvoi && <p className="mb-3 rounded-lg bg-red-50 p-2 text-sm text-red-700">À corriger : {f.motif_renvoi}</p>}
              <div className="overflow-x-auto">
                <table className="w-full text-sm">
                  <thead><tr className="border-b border-stone-200 text-left text-stone-500">
                    {colonnes.map((c) => <th key={c.cle} className="px-1 py-2 font-medium">{c.libelle}</th>)}
                  </tr></thead>
                  <tbody>{lignes.map((l, i) => (
                    <tr key={i} className="border-b border-stone-100 align-top">
                      {colonnes.map((c) => (
                        <td key={c.cle} className="px-1 py-1">
                          {c.type === 'rang' ? <span className="font-semibold">{l.rang}</span>
                            : c.type === 'voyage' ? (
                              <select value={l.trip_id} disabled={!saisissable} onChange={(e) => maj(i, 'trip_id', e.target.value)} className={`${CHAMP_FENETRE} min-w-32`} aria-label={`${c.libelle} ligne ${l.rang}`}>
                                <option value="">Hors SIGTB</option>
                                {feuille.prevues.map((p) => <option key={p.trip_id} value={p.trip_id}>{p.reference}</option>)}
                              </select>
                            ) : (
                              <input value={l[c.cle] ?? ''} disabled={!saisissable} onChange={(e) => maj(i, c.cle, e.target.value)}
                                type={c.type === 'heure' ? 'time' : 'text'} inputMode={c.type === 'km' ? 'decimal' : undefined}
                                aria-label={`${c.libelle} ligne ${l.rang}`}
                                className={`${CHAMP_FENETRE} ${c.type === 'texte' ? 'min-w-40' : c.type === 'heure' ? 'w-28' : 'w-28'}`} />
                            )}
                        </td>
                      ))}
                    </tr>
                  ))}</tbody>
                </table>
              </div>
              {saisissable && (
                <button type="button" onClick={() => setLignes((ls) => [...ls, ligneVide(ls.length + 1)])} className="mt-2 flex items-center gap-1 text-sm font-semibold text-orange-800">
                  <Plus className="h-4 w-4" /> Ajouter une rotation
                </button>
              )}
              {observationsSection && (
                <label className="mt-3 block text-sm font-medium text-stone-700">{observationsSection.libelle ?? 'Observations'}
                  <textarea value={observations} disabled={!saisissable} onChange={(e) => setObservations(e.target.value)} rows={2} className={CHAMP_FENETRE} />
                </label>
              )}
              <p className="mt-2 text-xs text-stone-500">Aucun poids sur la fiche : le poids officiel vient du relevé CBG. Les heures et le compteur ne modifient pas le suivi en direct du voyage.</p>
            </Panneau>

            <Panneau titre="Scan ou photo de la feuille">
              <ListePieces objetType="fiche" objetId={f.id} peutDeposer={f.peut_ecrire} />
            </Panneau>

            {saisissable && (
              <Panneau>
                {correction && (
                  <label className="mb-3 block text-sm font-medium text-stone-700">Motif de la correction *
                    <textarea value={motif} onChange={(e) => setMotif(e.target.value)} rows={2} className={CHAMP_FENETRE} />
                  </label>
                )}
                <button onClick={envoyer} disabled={occupe || (correction && motif.trim().length < 3)} className="rounded-lg bg-gradient-to-r from-orange-500 to-orange-700 px-5 py-2 text-sm font-bold text-white disabled:opacity-50">
                  Enregistrer la saisie
                </button>
              </Panneau>
            )}

            {f.etat_visible === 'saisie' && (
              <Panneau titre={`Contrôle : ${feuille.ecarts.length} écart(s) avec ce que SIGTB connaît`}>
                {feuille.ecarts.length === 0 ? <p className="text-sm text-stone-600">Aucun écart.</p> : (
                  <ul className="mb-3 divide-y divide-stone-100 text-sm">
                    {feuille.ecarts.map((e, i) => (
                      <li key={i} className="py-1.5">
                        <span className={e.gravite === 'alerte' ? 'font-semibold text-red-700' : 'text-stone-700'}>{e.libelle}</span>
                        <span className="text-stone-500">{[e.objet, e.attendu && `SIGTB : ${e.attendu}`, e.constate && `fiche : ${e.constate}`].filter(Boolean).map((x) => ` · ${x}`).join('')}</span>
                      </li>
                    ))}
                  </ul>
                )}
                <p className="mb-3 text-xs text-stone-500">Les écarts sont signalés, jamais corrigés d'office. En attente de validation, les données de la fiche ne comptent pas.</p>
                {f.saisie_par_moi ? (
                  <p role="status" className="text-sm text-stone-600">Vous avez saisi cette fiche : la validation revient à une autre personne.</p>
                ) : f.peut_ecrire && (
                  <>
                    <label className="mb-3 block text-sm font-medium text-stone-700">Motif {feuille.ecarts.length ? '(obligatoire : écarts au contrôle)' : '(obligatoire pour renvoyer)'}
                      <textarea value={motif} onChange={(e) => setMotif(e.target.value)} rows={2} className={CHAMP_FENETRE} />
                    </label>
                    <div className="flex flex-wrap gap-2">
                      <button onClick={() => decider(true)} disabled={occupe} className="rounded-lg bg-green-700 px-5 py-2 text-sm font-bold text-white disabled:opacity-50">Valider</button>
                      <button onClick={() => decider(false)} disabled={occupe || motif.trim().length < 3} className="rounded-lg bg-red-600 px-5 py-2 text-sm font-bold text-white disabled:opacity-50">Renvoyer à corriger</button>
                    </div>
                  </>
                )}
              </Panneau>
            )}
          </>
        )
      )}
    </div>
  );
};
