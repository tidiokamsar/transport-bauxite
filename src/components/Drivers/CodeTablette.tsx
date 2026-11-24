import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Puce } from '../ui/Panneau';

// Code personnel du chauffeur pour ouvrir son service sur la tablette
// (D-156, contrat 3.7) : 6 chiffres, haches au serveur (bcrypt), jamais
// relus ni affiches apres saisie ; definition et reinitialisation par le
// chef de parc ou l'administrateur (droit d'ecriture drivers), journalisees.
// La note d'information D-151 reste exigee a l'ouverture du service.

interface EtatCode {
  driver_id: string;
  defini_le: string;
  essais_echoues: number;
  bloque_jusqu_a: string | null;
  dernier_succes_le: string | null;
  code_defini: boolean;
}

const heure = (d: string | null) => (d ? new Date(d).toLocaleString('fr-FR') : '—');

export const CodeTablette = ({ chauffeurId, peutModifier }: { chauffeurId: string; peutModifier: boolean }) => {
  const [etat, setEtat] = useState<EtatCode | null | undefined>(undefined);
  const [noteValide, setNoteValide] = useState<boolean | null>(null);
  const [code, setCode] = useState('');
  const [confirmation, setConfirmation] = useState('');
  const [motif, setMotif] = useState('');
  const [message, setMessage] = useState('');
  const [erreur, setErreur] = useState('');
  const [envoi, setEnvoi] = useState(false);

  const charger = useCallback(async () => {
    // code_hash n'est pas lisible ; code_defini en est derive au serveur.
    const [c, n] = await Promise.all([
      supabase.from('chauffeurs_codes').select('driver_id, code_defini, defini_le, essais_echoues, bloque_jusqu_a, dernier_succes_le').eq('driver_id', chauffeurId).maybeSingle(),
      supabase.rpc('chauffeur_note_geoloc_valide', { p_driver: chauffeurId }),
    ]);
    if (c.error) { setErreur(c.error.message); setEtat(null); return; }
    setEtat((c.data as EtatCode | null) ?? null);
    setNoteValide(n.error ? null : Boolean(n.data));
  }, [chauffeurId]);

  useEffect(() => { charger(); }, [charger]);

  const definir = async () => {
    setErreur(''); setMessage('');
    if (!/^[0-9]{6}$/.test(code)) { setErreur('Le code compte exactement 6 chiffres.'); return; }
    if (code !== confirmation) { setErreur('Les deux saisies diffèrent.'); return; }
    setEnvoi(true);
    const { error } = await supabase.rpc('definir_code_chauffeur', { p_driver: chauffeurId, p_code: code });
    setEnvoi(false);
    setCode(''); setConfirmation('');
    if (error) { setErreur(error.message); return; }
    setMessage('Code enregistré. Remettez-le au chauffeur : il ne sera plus affiché.');
    charger();
  };

  const reinitialiser = async () => {
    setErreur(''); setMessage('');
    if (motif.trim().length < 3) { setErreur('Motif obligatoire (3 caractères au moins).'); return; }
    setEnvoi(true);
    const { error } = await supabase.rpc('reinitialiser_code_chauffeur', { p_driver: chauffeurId, p_motif: motif.trim() });
    setEnvoi(false);
    if (error) { setErreur(error.message); return; }
    setMotif('');
    setMessage('Code retiré : le chauffeur ne peut plus ouvrir de service tant qu\'un nouveau code n\'est pas défini.');
    charger();
  };

  const bloque = etat?.bloque_jusqu_a && new Date(etat.bloque_jusqu_a) > new Date();

  return (
    <div className="space-y-4 text-sm">
      <div className="flex flex-wrap gap-2">
        {etat === undefined ? <span className="text-texte-3">Chargement…</span>
          : etat?.code_defini ? <Puce teinte="vert">Code défini le {heure(etat.defini_le)}</Puce>
            : <Puce teinte="gris">Aucun code : ouverture de service impossible</Puce>}
        {bloque && <Puce teinte="rouge">Bloqué jusqu'à {heure(etat!.bloque_jusqu_a)}</Puce>}
        {noteValide === false && <Puce teinte="orange">Note d'information géolocalisation non signée (D-151)</Puce>}
        {noteValide === true && <Puce teinte="vert">Note d'information signée</Puce>}
      </div>
      {etat && <p className="text-texte-3">Dernière ouverture réussie : {heure(etat.dernier_succes_le)} · échecs depuis : {etat.essais_echoues}</p>}
      {erreur && <p className="rounded-lg bg-danger-doux p-2 text-danger-texte">{erreur}</p>}
      {message && <p className="rounded-lg bg-succes-doux p-2 text-succes-texte">{message}</p>}
      {peutModifier ? (
        <div className="grid gap-4 md:grid-cols-2">
          <form className="space-y-2" onSubmit={(e) => { e.preventDefault(); definir(); }} autoComplete="off">
            <h3 className="font-semibold text-texte">{etat?.code_defini ? 'Remplacer le code' : 'Définir le code'}</h3>
            <input type="password" inputMode="numeric" autoComplete="new-password" maxLength={6} value={code} placeholder="6 chiffres"
              onChange={(e) => setCode(e.target.value.replace(/\D/g, ''))} className="w-full rounded-lg border border-bordure-forte px-3 py-2" aria-label="Nouveau code" />
            <input type="password" inputMode="numeric" autoComplete="new-password" maxLength={6} value={confirmation} placeholder="Confirmer"
              onChange={(e) => setConfirmation(e.target.value.replace(/\D/g, ''))} className="w-full rounded-lg border border-bordure-forte px-3 py-2" aria-label="Confirmer le code" />
            <button type="submit" disabled={envoi} className="rounded-lg bg-texte px-3 py-2 text-surface disabled:opacity-50">Enregistrer le code</button>
            <p className="text-xs text-texte-3">Ni suite (123456) ni chiffres identiques. Le code n'est jamais réaffiché.</p>
          </form>
          <form className="space-y-2" onSubmit={(e) => { e.preventDefault(); reinitialiser(); }}>
            <h3 className="font-semibold text-texte">Réinitialiser (retirer le code)</h3>
            <input value={motif} onChange={(e) => setMotif(e.target.value)} placeholder="Motif (code oublié, divulgué…)"
              className="w-full rounded-lg border border-bordure-forte px-3 py-2" aria-label="Motif de réinitialisation" />
            <button type="submit" disabled={envoi || !etat?.code_defini} className="rounded-lg border border-danger-point/50 px-3 py-2 text-danger-texte disabled:opacity-50">Réinitialiser</button>
          </form>
        </div>
      ) : <p className="text-texte-3">Droit d'écriture sur les chauffeurs requis pour définir ou réinitialiser le code.</p>}
    </div>
  );
};
