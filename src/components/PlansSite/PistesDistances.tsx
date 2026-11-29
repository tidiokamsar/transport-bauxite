import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { formaterHeure } from '../Carte/carte';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { classesBouton } from '../ui/classesBouton';
import { routeListe } from '../ui/routeur';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';

// Pistes dessinees et distances de reference (D-206 proposee) : la longueur
// d'une route ou d'un troncon est calculee par PostGIS (st_length sur
// geography) ; elle peut etre proposee comme distance de reference entre
// deux sites, validee par une autre personne sous droit contrats. Une
// distance de reference n'est jamais facturee automatiquement (D-043) : la
// distance facturable d'un voyage reste une decision humaine (Kilometrage).

interface Piste { id: string; code: string; libelle: string; site_nom: string | null; statut: string; type_geometrie: string | null; longueur_m: number | null }
interface Proposition {
  id: string; zone_code: string | null; zone_libelle: string | null; version_zone: number; site_depart_nom: string; site_arrivee_nom: string;
  longueur_m: number; distance_km: number; commentaire: string | null; statut: 'proposee' | 'validee' | 'rejetee';
  propose_par: string; propose_par_nom: string | null; propose_le: string; decide_par_nom: string | null; decide_le: string | null; motif_decision: string | null;
  distance_active_km: number | null;
}
interface Lib { id: string; libelle: string }

const CHAMP = 'mt-1 w-full rounded border border-bordure px-2 py-1 text-sm';
const km = (m: number | null) => (m === null ? '—' : `${(Number(m) / 1000).toLocaleString('fr-FR', { maximumFractionDigits: 3 })} km`);

export const PistesDistances = ({ sites, utilisateur, peutProposer, peutValider }: {
  sites: Lib[]; utilisateur: string | null; peutProposer: boolean; peutValider: boolean;
}) => {
  const [pistes, setPistes] = useState<Piste[] | null>(null);
  const [propositions, setPropositions] = useState<Proposition[]>([]);
  const [champs, setChamps] = useState({ piste: '', depart: '', arrivee: '', commentaire: '' });
  const [motifs, setMotifs] = useState<Record<string, string>>({});
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const [luLe, setLuLe] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const [p, q] = await Promise.all([
      supabase.from('v_zones_site').select('id, code, libelle, site_nom, statut, type_geometrie, longueur_m').eq('categorie', 'voie').order('code'),
      supabase.from('v_propositions_distance_piste').select('*').order('propose_le', { ascending: false }).limit(200),
    ]);
    setErreur(p.error?.message ?? q.error?.message ?? '');
    setPistes(((p.data ?? []) as Piste[]).filter((x) => x.longueur_m !== null));
    setPropositions((q.data ?? []) as Proposition[]);
    setLuLe(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const executer = async (action: () => PromiseLike<{ error: { message: string } | null }>, succes: string) => {
    setBusy(true); setErreur(''); setMessage('');
    const { error } = await action();
    setBusy(false);
    if (error) { setErreur(error.message); return false; }
    setMessage(succes); await charger();
    return true;
  };

  const proposer = async () => {
    const ok = await executer(() => supabase.rpc('proposer_distance_piste', {
      p_zone: champs.piste, p_site_depart: champs.depart, p_site_arrivee: champs.arrivee, p_commentaire: champs.commentaire.trim() || null,
    }), 'Distance proposée : longueur calculée par le serveur, en attente de validation par une autre personne.');
    if (ok) setChamps({ piste: '', depart: '', arrivee: '', commentaire: '' });
  };
  const choisie = pistes?.find((p) => p.id === champs.piste) ?? null;

  return (
    <div className="space-y-4">
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {message && <p role="status" className="rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}
      <Panneau titre="Pistes dessinées">
        <p className="mb-3 text-sm text-texte-2">Les pistes se dessinent dans le <a className="text-lien underline" href={routeListe('geofencing')}>Géorepérage</a> (type « Route » ou « Tronçon »). Longueur géodésique calculée par PostGIS sur l’ellipsoïde WGS 84.</p>
        {pistes === null ? <p role="status">Chargement…</p> : pistes.length === 0 ? <SansDonnees message="Aucune piste dessinée" detail="Dessinez les pistes en lignes dans le Géorepérage." /> : (
          <ul className="divide-y divide-bordure text-sm">{pistes.map((p) => (
            <li key={p.id} className="flex flex-wrap justify-between gap-2 py-2"><span><b className="font-mono">{p.code}</b> {p.libelle} <span className="text-texte-2">({p.site_nom ?? 'sans site'})</span>
              {p.statut !== 'en_service' && <> <Puce teinte="gris">{p.statut}</Puce></>}</span><span>{km(p.longueur_m)}</span></li>))}</ul>
        )}
      </Panneau>

      {peutProposer && (
        <Panneau titre="Proposer une piste comme distance de référence">
          <div role="form" aria-label="Proposition de distance" className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
            <label className="text-sm">Piste *<select value={champs.piste} onChange={(e) => setChamps({ ...champs, piste: e.target.value })} className={CHAMP}>
              <option value="">Choisir</option>{(pistes ?? []).filter((p) => p.statut === 'en_service' && p.type_geometrie?.includes('LineString')).map((p) => <option key={p.id} value={p.id}>{p.code} · {km(p.longueur_m)}</option>)}</select></label>
            <label className="text-sm">Site de départ *<select value={champs.depart} onChange={(e) => setChamps({ ...champs, depart: e.target.value })} className={CHAMP}>
              <option value="">Choisir</option>{sites.map((s) => <option key={s.id} value={s.id}>{s.libelle}</option>)}</select></label>
            <label className="text-sm">Site d’arrivée *<select value={champs.arrivee} onChange={(e) => setChamps({ ...champs, arrivee: e.target.value })} className={CHAMP}>
              <option value="">Choisir</option>{sites.map((s) => <option key={s.id} value={s.id}>{s.libelle}</option>)}</select></label>
            <label className="text-sm">Commentaire<input value={champs.commentaire} onChange={(e) => setChamps({ ...champs, commentaire: e.target.value })} className={CHAMP} /></label>
          </div>
          {choisie && <p className="mt-2 text-xs text-texte-2">Longueur actuelle : {km(choisie.longueur_m)} ; le serveur la recalcule à la proposition.</p>}
          <button type="button" onClick={proposer} disabled={busy || !champs.piste || !champs.depart || !champs.arrivee || champs.depart === champs.arrivee}
            className={`mt-3 ${classesBouton('principal')}`}>Proposer</button>
        </Panneau>
      )}

      <Panneau titre={`Propositions de distance (${propositions.length})`}>
        <p className="mb-3 text-xs text-texte-2">Validée par une autre personne que l’auteur, sous droit contrats ; la distance de référence est alors créée avec sa source. Elle n’est jamais facturée automatiquement : la distance facturable de chaque voyage reste validée dans Kilométrage.</p>
        {propositions.length === 0 ? <SansDonnees message="Aucune proposition" /> : (
          <div className="overflow-x-auto"><table className={TABLEAU}>
            <thead><tr className="border-b text-left text-texte-2"><th className={ENTETE_COLONNE}>Piste</th><th className={ENTETE_COLONNE}>Trajet</th><th className={ENTETE_COLONNE}>Longueur</th>
              <th className={ENTETE_COLONNE}>Proposée</th><th className={ENTETE_COLONNE}>État</th><th className={ENTETE_COLONNE}>Décision</th></tr></thead>
            <tbody>{propositions.map((p) => (
              <tr key={p.id} className={`${LIGNE_TABLEAU} align-top`}>
                <td className={CELLULE}><span className="font-mono">{p.zone_code ?? '—'}</span> v{p.version_zone}</td>
                <td className={CELLULE}>{p.site_depart_nom} → {p.site_arrivee_nom}{p.distance_active_km !== null && p.statut === 'proposee' && <span className="block text-xs text-attention-texte">Distance active : {Number(p.distance_active_km).toLocaleString('fr-FR')} km (à désactiver d’abord)</span>}</td>
                <td className={CELLULE}>{Number(p.distance_km).toLocaleString('fr-FR', { maximumFractionDigits: 3 })} km<span className="block text-xs text-texte-2">{Number(p.longueur_m).toLocaleString('fr-FR')} m</span></td>
                <td className={`${CELLULE} text-xs`}>{p.propose_par_nom ?? '—'}<br />{formaterHeure(p.propose_le)}{p.commentaire && <span className="block">{p.commentaire}</span>}</td>
                <td className={CELLULE}><Puce teinte={p.statut === 'validee' ? 'vert' : p.statut === 'rejetee' ? 'gris' : 'orange'}>{p.statut === 'proposee' ? 'À valider' : p.statut === 'validee' ? 'Validée' : 'Rejetée'}</Puce></td>
                <td className={`${CELLULE} text-xs`}>
                  {p.statut !== 'proposee' ? <>{p.decide_par_nom ?? '—'}, {formaterHeure(p.decide_le)}{p.motif_decision && <span className="block">{p.motif_decision}</span>}</> : (
                    <div className="flex flex-wrap items-center gap-1">
                      <input aria-label={`Motif ${p.zone_code ?? p.id}`} placeholder="Motif" value={motifs[p.id] ?? ''} onChange={(e) => setMotifs({ ...motifs, [p.id]: e.target.value })}
                        className="w-32 rounded border border-bordure px-2 py-1" />
                      {peutValider && p.propose_par !== utilisateur && (
                        <button type="button" disabled={busy} onClick={() => executer(() => supabase.rpc('valider_proposition_distance', { p_id: p.id, p_motif: motifs[p.id]?.trim() || null }), 'Distance de référence créée.')}
                          className={classesBouton('principal', 'sm')}>Valider</button>
                      )}
                      {(peutValider || p.propose_par === utilisateur) && (
                        <button type="button" disabled={busy || (motifs[p.id] ?? '').trim().length < 3}
                          onClick={() => executer(() => supabase.rpc('rejeter_proposition_distance', { p_id: p.id, p_motif: motifs[p.id].trim() }), 'Proposition rejetée.')}
                          className={classesBouton('secondaire', 'sm')}>{p.propose_par === utilisateur ? 'Retirer' : 'Rejeter'}</button>
                      )}
                    </div>
                  )}
                </td>
              </tr>))}
            </tbody>
          </table></div>
        )}
        <Provenance source="v_propositions_distance_piste ; longueur par st_length(geography)" heure={luLe} />
      </Panneau>
    </div>
  );
};
