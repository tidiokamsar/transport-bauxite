import { useCallback, useEffect, useState } from 'react';
import { MessageSquare } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Badge, type TeinteStatut } from '../ui/Badge';
import { Panneau, Provenance, SansDonnees } from '../ui/Panneau';
import { TexteErreur } from '../ui/Etats';
import {
  CATEGORIES_CONSIGNE, COLONNES_CONSIGNES, DUREE_DEFAUT_HEURES, DUREES_HEURES, LIBELLES_ETAT, VUE_CONSIGNES, destinataire, etatConsigne,
  libelleCategorie, motifAnnulationValide, texteConsigneValide, type ConsigneChauffeur, type EtatConsigne,
} from './consignesDispatch';

// Consignes du dispatch au chauffeur (D-215) : envoi vers la tablette du camion
// d'un voyage, ou de tous les camions d'un poste ; historique avec lu / non lu
// et l'heure de lecture (accuse de la tablette). Lecture : v_consignes_chauffeur
// (perimetre du lecteur) ; ecriture : envoyer_consigne_chauffeur et
// annuler_consigne_chauffeur seulement.

const dt = (v: string | null) => (v ? new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }) : '—');

const TEINTES: Record<EtatConsigne, TeinteStatut> = { lue: 'succes', non_lue: 'attention', expiree: 'neutre', annulee: 'annule' };

export const ConsignesChauffeur = ({ tripId, posteId, peutEcrire: peutEcrireProp }: {
  /** Fiche du voyage : consignes du voyage, envoi vers son camion. */
  tripId?: string;
  /** Shift du Dispatch : consignes du poste, envoi a tous ses camions. */
  posteId?: string;
  peutEcrire?: boolean;
}) => {
  const { hasPermission } = useAuth();
  const peutEcrire = peutEcrireProp ?? (hasPermission('trips', 'edit') || hasPermission('trips', 'create'));
  const [lignes, setLignes] = useState<ConsigneChauffeur[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const [categorie, setCategorie] = useState('information');
  const [texte, setTexte] = useState('');
  const [duree, setDuree] = useState(DUREE_DEFAUT_HEURES);
  const [enCours, setEnCours] = useState(false);
  const [annulation, setAnnulation] = useState<{ id: string; motif: string } | null>(null);
  const [message, setMessage] = useState<{ texte: string; ok: boolean } | null>(null);

  const charger = useCallback(async () => {
    let q = supabase.from(VUE_CONSIGNES).select(COLONNES_CONSIGNES);
    if (tripId) q = q.eq('trip_id', tripId);
    else if (posteId) q = q.eq('poste_id', posteId);
    const r = await q.order('emise_le', { ascending: false }).limit(100);
    setErreur(r.error ? `Consignes indisponibles : ${r.error.message}` : '');
    const toutes = r.error ? [] : ((r.data ?? []) as unknown as ConsigneChauffeur[]);
    setLignes(toutes.filter((l) => (tripId ? l.trip_id === tripId : posteId ? l.poste_id === posteId : true)));
    setHeure(new Date());
  }, [tripId, posteId]);
  useEffect(() => { charger(); }, [charger]);

  const envoyer = async () => {
    setEnCours(true);
    const { data, error } = await supabase.rpc('envoyer_consigne_chauffeur', {
      p_categorie: categorie, p_texte: texte.trim(), p_duree_heures: duree,
      ...(tripId ? { p_trip_id: tripId } : { p_poste_id: posteId }),
    });
    setEnCours(false);
    if (error) { setMessage({ texte: `Envoi refusé : ${error.message}`, ok: false }); return; }
    const n = (data as { camions?: number } | null)?.camions;
    setMessage({ texte: `Consigne envoyée${n !== undefined ? ` à ${n} camion(s)` : ''}. Elle s'affiche sur la tablette à sa prochaine lecture.`, ok: true });
    setTexte('');
    await charger();
  };

  const annuler = async (id: string, motif: string) => {
    setEnCours(true);
    const { error } = await supabase.rpc('annuler_consigne_chauffeur', { p_id: id, p_motif: motif.trim() });
    setEnCours(false);
    setMessage(error ? { texte: `Annulation refusée : ${error.message}`, ok: false } : { texte: 'Consigne annulée ; elle reste dans l\'historique.', ok: true });
    if (!error) { setAnnulation(null); await charger(); }
  };

  return (
    <Panneau titre={<span className="inline-flex items-center gap-2"><MessageSquare className="h-4 w-4" aria-hidden /> Consignes au chauffeur ({lignes?.length ?? 0})</span>}
      action={<button type="button" onClick={charger} className="rounded-lg border border-bordure px-3 py-1.5 text-sm">Actualiser</button>}>
      <p className="mb-3 text-sm text-texte-2">
        {tripId ? 'Message court vers la tablette du camion de ce voyage.' : 'Message court vers la tablette de chaque camion du poste.'}
        {' '}Le chauffeur confirme la lecture ; l'heure de lecture s'affiche ici.
      </p>
      {erreur && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {message && <p role={message.ok ? 'status' : 'alert'} className={`mb-2 rounded-lg p-3 text-sm ${message.ok ? 'bg-succes-doux text-succes-texte' : 'bg-danger-doux text-danger-texte'}`}>{message.texte}</p>}
      {peutEcrire && (
        <form className="mb-4 grid gap-2 sm:grid-cols-[10rem_1fr_8rem_auto] sm:items-end" aria-label="Envoyer une consigne"
          onSubmit={(ev) => { ev.preventDefault(); if (texteConsigneValide(texte) && !enCours) envoyer(); }}>
          <label className="flex flex-col text-xs text-texte-2">
            Motif
            <select value={categorie} onChange={(ev) => setCategorie(ev.target.value)} aria-label="Motif de la consigne"
              className="mt-1 rounded-lg border border-bordure px-2 py-1.5 text-sm text-texte">
              {CATEGORIES_CONSIGNE.map((c) => <option key={c.code} value={c.code}>{c.libelle}</option>)}
            </select>
          </label>
          <label className="flex flex-col text-xs text-texte-2">
            Consigne (3 à 500 caractères)
            <input value={texte} onChange={(ev) => setTexte(ev.target.value)} maxLength={500} aria-label="Texte de la consigne"
              className="mt-1 rounded-lg border border-bordure px-2 py-1.5 text-sm text-texte" />
          </label>
          <label className="flex flex-col text-xs text-texte-2">
            Valable
            <select value={duree} onChange={(ev) => setDuree(Number(ev.target.value))} aria-label="Durée de validité"
              className="mt-1 rounded-lg border border-bordure px-2 py-1.5 text-sm text-texte">
              {DUREES_HEURES.map((h) => <option key={h} value={h}>{h} h</option>)}
            </select>
          </label>
          <button type="submit" disabled={enCours || !texteConsigneValide(texte)}
            className="rounded-lg bg-action-doux px-3 py-2 text-sm font-semibold text-action-doux-texte disabled:opacity-50">Envoyer</button>
        </form>
      )}
      {lignes === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p>
        : lignes.length === 0 ? <SansDonnees message="Aucune consigne envoyée" />
          : (
            <ul className="divide-y divide-bordure text-sm" aria-label="Historique des consignes">
              {lignes.map((l) => {
                const e = etatConsigne(l);
                return (
                  <li key={l.id} className="space-y-1 py-2">
                    <div className="flex flex-wrap items-start justify-between gap-2">
                      <div className="min-w-0">
                        <p className="font-semibold text-texte">{libelleCategorie(l.categorie)} · {l.texte}</p>
                        <p className="text-xs text-texte-3">
                          Vers {destinataire(l)} · envoyée le {dt(l.emise_le)} par {l.emise_par_nom ?? '—'} · valable jusqu'au {dt(l.expire_le)}
                        </p>
                        {l.lu_le && <p className="text-xs text-succes-texte">Lue le {dt(l.lu_le)}{l.lu_par_chauffeur_nom ? ` par ${l.lu_par_chauffeur_nom}` : ''}</p>}
                        {l.annulee_le && <p className="text-xs text-texte-2">Annulée le {dt(l.annulee_le)} par {l.annulee_par_nom ?? '—'} : « {l.motif_annulation} »</p>}
                      </div>
                      <Badge teinte={TEINTES[e]}>{LIBELLES_ETAT[e]}</Badge>
                    </div>
                    {peutEcrire && !l.annulee_le && (annulation?.id === l.id ? (
                      <div className="flex flex-wrap items-end gap-2">
                        <label className="flex min-w-[16rem] flex-1 flex-col text-xs text-texte-2">
                          Motif d'annulation (5 caractères au moins)
                          <input value={annulation.motif} onChange={(ev) => setAnnulation({ id: l.id, motif: ev.target.value })} maxLength={500}
                            aria-label={`Motif d'annulation ${l.texte}`} className="mt-1 rounded-lg border border-bordure px-2 py-1.5 text-sm text-texte" />
                        </label>
                        <button type="button" disabled={enCours || !motifAnnulationValide(annulation.motif)} onClick={() => annuler(l.id, annulation.motif)}
                          className="rounded-lg bg-danger-doux px-3 py-2 font-semibold text-danger-texte disabled:opacity-50">Confirmer l'annulation</button>
                        <button type="button" onClick={() => setAnnulation(null)} className="rounded-lg border border-bordure px-3 py-2">Retour</button>
                      </div>
                    ) : (
                      <button type="button" disabled={enCours} onClick={() => setAnnulation({ id: l.id, motif: '' })}
                        aria-label={`Annuler la consigne ${l.texte}`} className="rounded-lg border border-bordure px-3 py-1 text-xs text-danger-texte">Annuler</button>
                    ))}
                  </li>
                );
              })}
            </ul>
          )}
      <Provenance source="v_consignes_chauffeur (accusés de lecture des tablettes, périmètre du lecteur) ; envoi par envoyer_consigne_chauffeur" heure={heure} />
    </Panneau>
  );
};
