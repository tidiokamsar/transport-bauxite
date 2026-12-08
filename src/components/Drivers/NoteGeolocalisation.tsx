import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Puce } from '../ui/Panneau';
import { COLONNES_NOTE, lireNoteExigee, lireVersionEnVigueur, noteActive, type NoteGeoloc } from './noteGeoloc';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';

// Note d'information de geolocalisation du chauffeur (D-151). Elle etait
// exigee par appareil_ouvrir_service (tablette camion, retiree par D-264 et
// R6, D-283) ; elle reste l'information du chauffeur sur la localisation de
// son camion par les GPS embarques (D-265, finalites a revoir : D-212, D-258).
// Ecriture par enregistrer_note_geolocalisation et
// annuler_note_geolocalisation (admin ou droit d'ecriture drivers, perimetre
// de site verifie au serveur) ; jamais de suppression, l'annulation est
// motivee et conservee.

const jour = (d: string | null) => (d ? new Date(d.length === 10 ? `${d}T00:00:00` : d).toLocaleDateString('fr-FR') : '—');
const aujourdhuiIso = () => { const d = new Date(); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`; };
const CHAMP = 'w-full rounded-lg border border-bordure-forte px-3 py-2';

export const NoteGeolocalisation = ({ chauffeurId, peutModifier }: { chauffeurId: string; peutModifier: boolean }) => {
  const [notes, setNotes] = useState<NoteGeoloc[] | null>(null);
  const [valide, setValide] = useState<boolean | null>(null);
  const [version, setVersion] = useState<string | null>(null);
  const [saisieVersion, setSaisieVersion] = useState('');
  const [signeeLe, setSigneeLe] = useState(aujourdhuiIso());
  const [motif, setMotif] = useState('');
  const [message, setMessage] = useState('');
  const [erreur, setErreur] = useState('');
  const [envoi, setEnvoi] = useState(false);
  const [exigee, setExigee] = useState<boolean | null>(null);

  const charger = useCallback(async () => {
    const [n, v, vv, x] = await Promise.all([
      supabase.from('notes_information_geoloc').select(COLONNES_NOTE).eq('driver_id', chauffeurId).order('enregistree_le', { ascending: false }),
      supabase.rpc('chauffeur_note_geoloc_valide', { p_driver: chauffeurId }),
      lireVersionEnVigueur(),
      lireNoteExigee(),
    ]);
    setExigee(x);
    if (n.error) { setErreur(`Notes indisponibles : ${n.error.message}`); setNotes([]); }
    else setNotes((n.data ?? []) as NoteGeoloc[]);
    setValide(v.error ? null : Boolean(v.data));
    setVersion(vv);
    // Version proposee = version en vigueur (si lisible) ; jamais inventee.
    setSaisieVersion((s) => s || vv || '');
  }, [chauffeurId]);
  useEffect(() => { charger(); }, [charger]);

  const active = notes ? noteActive(notes, chauffeurId) : null;

  const enregistrer = async () => {
    setErreur(''); setMessage('');
    if (!saisieVersion.trim()) { setErreur('Version de la note obligatoire.'); return; }
    if (!signeeLe || signeeLe > aujourdhuiIso()) { setErreur('Date de signature obligatoire, au plus aujourd\'hui.'); return; }
    setEnvoi(true);
    const { error } = await supabase.rpc('enregistrer_note_geolocalisation', { p_driver: chauffeurId, p_version: saisieVersion.trim(), p_signee_le: signeeLe });
    setEnvoi(false);
    if (error) { setErreur(error.message); return; }
    setMessage('Note signée enregistrée.');
    charger();
  };

  const annuler = async () => {
    if (!active) return;
    setErreur(''); setMessage('');
    if (motif.trim().length < 3) { setErreur('Motif obligatoire (3 caractères au moins).'); return; }
    setEnvoi(true);
    const { error } = await supabase.rpc('annuler_note_geolocalisation', { p_note: active.id, p_motif: motif.trim() });
    setEnvoi(false);
    if (error) { setErreur(error.message); return; }
    setMotif('');
    setMessage('Note annulée : le chauffeur ne peut plus ouvrir de service sur la tablette sans nouvelle note.');
    charger();
  };

  return (
    <div className="space-y-4 text-sm">
      <div className="flex flex-wrap gap-2">
        {notes === null ? <span className="text-texte-3">Chargement…</span>
          : !active && exigee === false ? <Puce teinte="gris">Aucune note enregistrée (facultative : la tablette ne l'exige pas)</Puce>
          : !active ? <Puce teinte="orange">Aucune note signée : ouverture de service sur tablette impossible</Puce>
            : valide === false ? <Puce teinte="orange">Note périmée (version {active.version_note}{version ? `, en vigueur : ${version}` : ''}) : ouverture de service impossible</Puce>
              : <Puce teinte="vert">Note signée le {jour(active.signee_le)}, version {active.version_note}</Puce>}
        {valide === null && notes !== null && <Puce teinte="gris">Validité non vérifiable (serveur)</Puce>}
      </div>
      <p className="text-texte-3">
        Version en vigueur : {version ?? 'non lisible avec votre rôle (réglage administrateur) ; la validité affichée est celle calculée par le serveur'}.
      </p>
      {erreur && <p className="rounded-lg bg-danger-doux p-2 text-danger-texte">{erreur}</p>}
      {message && <p className="rounded-lg bg-succes-doux p-2 text-succes-texte">{message}</p>}
      {peutModifier ? (
        <div className="grid gap-4 md:grid-cols-2">
          <form className="space-y-2" onSubmit={(e) => { e.preventDefault(); enregistrer(); }}>
            <h3 className="font-semibold text-texte">Enregistrer la note signée</h3>
            <label className="block text-xs text-texte-2">Date de signature
              <input type="date" max={aujourdhuiIso()} value={signeeLe} onChange={(e) => setSigneeLe(e.target.value)} className={CHAMP} />
            </label>
            <label className="block text-xs text-texte-2">Version de la note
              <input value={saisieVersion} onChange={(e) => setSaisieVersion(e.target.value)} placeholder="Version imprimée sur la note" className={CHAMP} />
            </label>
            <button type="submit" disabled={envoi} className="rounded-lg bg-texte px-3 py-2 text-surface disabled:opacity-50">Enregistrer la note signée</button>
            <p className="text-xs text-texte-3">Conservez l'original papier signé. Le rattachement d'un scan à la fiche chauffeur n'est pas encore disponible à l'écran (pièce facultative).</p>
          </form>
          <form className="space-y-2" onSubmit={(e) => { e.preventDefault(); annuler(); }}>
            <h3 className="font-semibold text-texte">Annuler la note en cours</h3>
            <input value={motif} onChange={(e) => setMotif(e.target.value)} placeholder="Motif (erreur de saisie, retrait du consentement…)" className={CHAMP} aria-label="Motif d'annulation" />
            <button type="submit" disabled={envoi || !active} className="rounded-lg border border-danger-point/50 px-3 py-2 text-danger-texte disabled:opacity-50">Annuler</button>
          </form>
        </div>
      ) : <p className="text-texte-3">Droit d'écriture sur les chauffeurs requis pour enregistrer ou annuler la note.</p>}
      {notes && notes.length > 0 && (
        <div className="overflow-x-auto">
          <h3 className="mb-1 font-semibold text-texte">Notes enregistrées</h3>
          <table className={TABLEAU}>
            <thead className="text-xs text-texte-3"><tr><th className={ENTETE_COLONNE}>Version</th><th className={ENTETE_COLONNE}>Signée le</th><th className={ENTETE_COLONNE}>Enregistrée le</th><th className={ENTETE_COLONNE}>État</th></tr></thead>
            <tbody>
              {notes.map((n) => (
                <tr key={n.id} className={LIGNE_TABLEAU}>
                  <td className={CELLULE}>{n.version_note}</td><td className={CELLULE}>{jour(n.signee_le)}</td><td className={CELLULE}>{jour(n.enregistree_le)}</td>
                  <td className={CELLULE}>{n.annulee_le ? `Annulée le ${jour(n.annulee_le)}${n.motif_annulation ? ` : ${n.motif_annulation}` : ''}` : 'En cours'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
};
