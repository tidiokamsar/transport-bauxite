import { useCallback, useEffect, useState } from 'react';
import { Smartphone } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Badge } from '../ui/Badge';
import { Panneau, Provenance, SansDonnees } from '../ui/Panneau';
import { routeDetail } from '../ui/routeur';
import { TexteErreur } from '../ui/Etats';
import {
  COLONNES_ETAPES_DECLAREES, VUE_ETAPES_DECLAREES, ecartsEtape, libelleEtapeDeclaree, libelleEtat, motifRejetValide, textePosition,
  type EtapeDeclaree,
} from './etapesTablette';

// Etapes de rotation declarees par les chauffeurs depuis la tablette du camion
// (D-213) : le pointeur ou le chef d'exploitation confirme en un clic (le voyage
// avance alors par avancer_voyage, sous son identite, a l'heure de la
// declaration) ou rejette avec un motif. Lecture : v_etapes_voyage_a_confirmer
// (perimetre du lecteur) ; ecriture : fonctions serveur seulement.

const dt = (v: string | null) => (v ? new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'medium' }) : '—');

export const EtapesDeclarees = ({ tripId, onModifie, masquerSiVide = false }: {
  /** Voyage seul (fiche du voyage) ; sinon toute la file du perimetre. */
  tripId?: string;
  onModifie?: () => void;
  /** Fiche du voyage : rien n'est affiche tant qu'aucune etape n'attend. */
  masquerSiVide?: boolean;
}) => {
  const { hasPermission } = useAuth();
  const peutDecider = hasPermission('trips', 'edit') || hasPermission('trips', 'create');
  const [lignes, setLignes] = useState<EtapeDeclaree[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const [enCours, setEnCours] = useState<string | null>(null);
  const [rejet, setRejet] = useState<{ id: string; motif: string } | null>(null);
  const [message, setMessage] = useState<{ texte: string; ok: boolean } | null>(null);

  const charger = useCallback(async () => {
    let q = supabase.from(VUE_ETAPES_DECLAREES).select(COLONNES_ETAPES_DECLAREES);
    if (tripId) q = q.eq('trip_id', tripId);
    const r = await q.order('capture_le', { ascending: true }).limit(200);
    setErreur(r.error ? `Étapes déclarées indisponibles : ${r.error.message}` : '');
    setLignes(r.error ? [] : ((r.data ?? []) as unknown as EtapeDeclaree[]).filter((l) => !tripId || l.trip_id === tripId));
    setHeure(new Date());
  }, [tripId]);
  useEffect(() => { charger(); }, [charger]);

  const apres = async (texte: string, ok: boolean) => {
    setMessage({ texte, ok });
    setEnCours(null);
    if (ok) {
      setRejet(null);
      await charger();
      onModifie?.();
    }
  };

  const confirmer = async (l: EtapeDeclaree) => {
    setEnCours(l.id);
    const { error } = await supabase.rpc('confirmer_etape_voyage', { p_id: l.id });
    await apres(error ? `Confirmation refusée : ${error.message}` : `Étape « ${libelleEtapeDeclaree(l.etape)} » confirmée pour ${l.trip_reference ?? 'le voyage'}.`, !error);
  };

  const rejeter = async (l: EtapeDeclaree, motif: string) => {
    setEnCours(l.id);
    const { error } = await supabase.rpc('rejeter_etape_voyage', { p_id: l.id, p_motif: motif.trim() });
    await apres(error ? `Rejet refusé : ${error.message}` : `Étape « ${libelleEtapeDeclaree(l.etape)} » rejetée ; le voyage ne change pas.`, !error);
  };

  if (masquerSiVide && !erreur && (lignes === null || lignes.length === 0)) return null;

  return (
    <Panneau titre={<span className="inline-flex items-center gap-2"><Smartphone className="h-4 w-4" aria-hidden /> Étapes déclarées par le chauffeur ({lignes?.length ?? 0})</span>}
      action={<button type="button" onClick={charger} className="rounded-lg border border-bordure px-3 py-1.5 text-sm">Actualiser</button>}>
      <p className="mb-3 text-sm text-texte-2">
        Déclarées depuis la tablette du camion. Le voyage n'avance que si vous confirmez : l'étape est alors enregistrée à l'heure de la déclaration, sous votre nom.
      </p>
      {erreur && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {message && <p role={message.ok ? 'status' : 'alert'} className={`mb-2 rounded-lg p-3 text-sm ${message.ok ? 'bg-succes-doux text-succes-texte' : 'bg-danger-doux text-danger-texte'}`}>{message.texte}</p>}
      {lignes === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p>
        : lignes.length === 0 ? <SansDonnees message="Aucune étape déclarée en attente de confirmation" />
          : (
            <ul className="divide-y divide-bordure text-sm" aria-label="Étapes déclarées à confirmer">
              {lignes.map((l) => {
                const ecarts = ecartsEtape(l);
                const libelle = libelleEtapeDeclaree(l.etape);
                return (
                  <li key={l.id} className="space-y-2 py-3">
                    <div className="flex flex-wrap items-start justify-between gap-2">
                      <div className="min-w-0">
                        <p className="font-semibold text-texte">
                          {libelle}{' · '}
                          {tripId ? (l.trip_reference ?? 'voyage') : <a className="text-lien hover:underline" href={routeDetail('trips', l.trip_id)}>{l.trip_reference ?? 'voyage'}</a>}
                        </p>
                        <p className="text-texte-2">
                          Camion {l.immatriculation ?? '—'} · chauffeur {l.chauffeur_nom ?? '—'} · état confirmé : {libelleEtat(l.etat_voyage)}
                        </p>
                        <p className="text-xs text-texte-3">
                          Déclarée le {dt(l.capture_le)} · reçue le {dt(l.recu_le)} · position : {textePosition(l)}
                          {l.appareil_identifiant && <> · tablette {l.appareil_identifiant}</>}
                        </p>
                        {l.description && <p className="text-xs text-texte-2">Observation : {l.description}</p>}
                      </div>
                      {l.confirmable ? <Badge teinte="succes">Confirmable</Badge> : <Badge teinte="attention">Non confirmable en l'état</Badge>}
                    </div>
                    {ecarts.length > 0 && (
                      <ul className="list-disc pl-5 text-xs text-attention-texte" aria-label={`Écarts ${libelle}`}>
                        {ecarts.map((e) => <li key={e}>{e}</li>)}
                      </ul>
                    )}
                    {peutDecider && (rejet?.id === l.id ? (
                      <div className="flex flex-wrap items-end gap-2">
                        <label className="flex min-w-[16rem] flex-1 flex-col text-xs text-texte-2">
                          Motif du rejet (5 caractères au moins)
                          <input value={rejet.motif} onChange={(ev) => setRejet({ id: l.id, motif: ev.target.value })} maxLength={500}
                            className="mt-1 rounded-lg border border-bordure px-2 py-1.5 text-sm text-texte" aria-label={`Motif du rejet ${libelle}`} />
                        </label>
                        <button type="button" disabled={enCours !== null || !motifRejetValide(rejet.motif)} onClick={() => rejeter(l, rejet.motif)}
                          className="rounded-lg bg-danger-doux px-3 py-2 font-semibold text-danger-texte disabled:opacity-50">Confirmer le rejet</button>
                        <button type="button" onClick={() => setRejet(null)} className="rounded-lg border border-bordure px-3 py-2">Annuler</button>
                      </div>
                    ) : (
                      <div className="flex flex-wrap gap-2">
                        <button type="button" disabled={enCours !== null || !l.confirmable} onClick={() => confirmer(l)}
                          aria-label={`Confirmer ${libelle} ${l.trip_reference ?? ''}`.trim()}
                          className="rounded-lg bg-action-doux px-3 py-2 font-semibold text-action-doux-texte disabled:opacity-50">Confirmer</button>
                        <button type="button" disabled={enCours !== null} onClick={() => setRejet({ id: l.id, motif: '' })}
                          aria-label={`Rejeter ${libelle} ${l.trip_reference ?? ''}`.trim()}
                          className="rounded-lg border border-bordure px-3 py-2 font-semibold text-danger-texte">Rejeter</button>
                      </div>
                    ))}
                  </li>
                );
              })}
            </ul>
          )}
      <Provenance source="v_etapes_voyage_a_confirmer (déclarations de la tablette, périmètre du lecteur) ; décision par confirmer_etape_voyage ou rejeter_etape_voyage" heure={heure} />
    </Panneau>
  );
};
