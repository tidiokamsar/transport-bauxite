import { useState, type FormEvent } from 'react';
import { ScanLine } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { adresseCanonique, naviguer, routeDetail } from '../ui/routeur';
import { Puce } from '../ui/Panneau';
import { VUE_PNEUS, appeler } from './socle';
import { TexteErreur } from '../ui/Etats';

// Briques communes aux espaces et a la fiche Pneus (D-091).

/** Champ compatible douchette (le lecteur tape le code puis Entree) : ouvre la fiche ou l'action du pneu lu. */
export const Douchette = ({ action, libelle = 'Code SIGTB ou numéro de série' }: { action?: string; libelle?: string }) => {
  const [saisie, setSaisie] = useState('');
  const [message, setMessage] = useState('');
  const chercher = async (e: FormEvent) => {
    e.preventDefault();
    const s = saisie.trim().toUpperCase();
    if (!s) return;
    const [a, b, c] = await Promise.all([
      supabase.from('tires').select('id').eq('code_sigtb', s).limit(1),
      supabase.from('tires').select('id').eq('numero_serie', s).limit(1),
      supabase.from('tires').select('id').eq('tire_number', s).limit(1),
    ]);
    const erreur = a.error ?? b.error ?? c.error;
    if (erreur) { setMessage(`Recherche impossible : ${erreur.message}`); return; }
    const id = ([...(a.data ?? []), ...(b.data ?? []), ...(c.data ?? [])] as { id: string }[])[0]?.id;
    if (!id) { setMessage(`Aucun pneu « ${s} » dans vos sites autorisés.`); return; }
    setMessage('');
    setSaisie('');
    naviguer(action ? adresseCanonique(`#/${VUE_PNEUS}/${id}/${action}`) : routeDetail(VUE_PNEUS, id));
  };
  return (
    <form onSubmit={chercher} role="search" aria-label={libelle} className="flex flex-wrap items-center gap-2">
      <label className="relative w-full min-w-0 flex-1 sm:w-auto sm:min-w-[240px]">
        <span className="sr-only">{libelle}</span>
        <ScanLine className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-texte-3" />
        <input value={saisie} onChange={(e) => setSaisie(e.target.value)} placeholder={`${libelle} (douchette)`} autoComplete="off"
          className="w-full rounded-lg border border-bordure-forte py-2 pl-9 pr-3 text-sm" />
      </label>
      <button type="submit" className="rounded-lg border border-bordure-forte bg-surface px-3 py-2 text-sm font-medium">Ouvrir</button>
      {message && <p role="alert" className="w-full text-sm text-danger-texte">{message}</p>}
    </form>
  );
};

/** Mention d'une valeur par defaut D-141 et action de confirmation (journalisee). */
export const ConfirmerDefaut = ({ objet, id, peut, apres }: { objet: string; id: string; peut: boolean; apres: () => void }) => {
  const [ouvert, setOuvert] = useState(false);
  const [motif, setMotif] = useState('Valeur vérifiée');
  const [erreur, setErreur] = useState('');
  return (
    <span className="inline-flex flex-wrap items-center gap-2">
      <Puce teinte="orange">Valeur par défaut à vérifier</Puce>
      {peut && !ouvert && <button type="button" onClick={() => setOuvert(true)} className="text-xs font-semibold text-action-doux-texte hover:underline">Confirmer</button>}
      {ouvert && (
        <>
          <input aria-label="Motif de la confirmation" value={motif} onChange={(e) => setMotif(e.target.value)} className="rounded border border-bordure-forte px-2 py-1 text-xs" />
          <button type="button" onClick={async () => {
            const e = await appeler('confirmer_parametre_pneu', { p_objet: objet, p_id: id, p_motif: motif.trim() });
            if (e) { setErreur(e); return; }
            setOuvert(false); apres();
          }} className="rounded bg-action px-2 py-1 text-xs font-semibold text-action-texte">Valider</button>
          <button type="button" onClick={() => setOuvert(false)} className="text-xs text-texte-2">Annuler</button>
        </>
      )}
      {erreur && <span role="alert" className="text-xs text-danger-texte"><TexteErreur>{erreur}</TexteErreur></span>}
    </span>
  );
};
