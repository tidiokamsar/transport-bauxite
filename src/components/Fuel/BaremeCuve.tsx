import { useCallback, useEffect, useMemo, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { TexteErreur } from '../ui/Etats';

import { avertissementCapacite, erreursBareme, lireNombreBareme, lireTableauBareme, trierBareme } from './bareme';

// Bareme de jauge d'une cuve (D-280, R4), onglet de la fiche du stockage.
// Lecture : baremes_cuve (droit carburant et site). Ecriture : la seule
// fonction serveur definir_bareme_cuve, qui ferme le bareme precedent sans
// l'effacer et marque la cuve etalonnee. Essai d'une hauteur : volume_bareme
// (interpolation lineaire du serveur ; « hors barème » au-dela des points,
// jamais d'extrapolation). Sans bareme, la reception garde les lectures de
// jauge et la quantite declaree fait foi.

interface LigneBareme { id: string; hauteur_cm: number; volume_litres: number; valide_du: string; cree_le: string; remplace_le: string | null }

const nombre = (v: number) => Number(v).toLocaleString('fr-FR', { maximumFractionDigits: 2 });
const quand = (v: string) => new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' });

export const BaremeCuve = ({ stockageId, capacite, actif, peutEcrire }: { stockageId: string; capacite: number | null; actif: boolean; peutEcrire: boolean }) => {
  const [lignes, setLignes] = useState<LigneBareme[] | null>(null);
  const [etalonne, setEtalonne] = useState<boolean | null>(null);
  const [erreur, setErreur] = useState('');
  const [luLe, setLuLe] = useState<Date | null>(null);
  const [texte, setTexte] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  const [essai, setEssai] = useState('');
  const [resultatEssai, setResultatEssai] = useState('');

  const charger = useCallback(async () => {
    const [b, s] = await Promise.all([
      supabase.from('baremes_cuve').select('id, hauteur_cm, volume_litres, valide_du, cree_le, remplace_le').eq('stockage_id', stockageId).order('hauteur_cm'),
      supabase.from('stockages_carburant').select('id, etalonne').eq('id', stockageId),
    ]);
    setErreur(b.error ? `Lecture impossible (barème) : ${b.error.message}` : s.error ? `Lecture impossible (cuve) : ${s.error.message}` : '');
    setLignes(b.error ? null : ((b.data ?? []) as LigneBareme[]));
    const cuve = ((s.data ?? []) as { id: string; etalonne: boolean }[]).find((x) => x.id === stockageId);
    setEtalonne(s.error || !cuve ? null : cuve.etalonne === true);
    setLuLe(new Date());
  }, [stockageId]);
  useEffect(() => { void charger(); }, [charger]);

  const enVigueur = useMemo(() => (lignes ?? []).filter((l) => l.remplace_le === null)
    .sort((a, b) => Number(a.hauteur_cm) - Number(b.hauteur_cm)), [lignes]);
  // Baremes remplaces : regroupes par date de fermeture (un remplacement ferme
  // tous les points ouverts au meme instant).
  const remplaces = useMemo(() => {
    const parFermeture = new Map<string, number>();
    for (const l of lignes ?? []) if (l.remplace_le) parFermeture.set(l.remplace_le, (parFermeture.get(l.remplace_le) ?? 0) + 1);
    return [...parFermeture.entries()].sort((a, b) => b[0].localeCompare(a[0]));
  }, [lignes]);

  const lecture = useMemo(() => lireTableauBareme(texte), [texte]);
  const regles = useMemo(() => (texte.trim() ? erreursBareme(lecture.points) : []), [texte, lecture]);
  const avertissement = avertissementCapacite(lecture.points, capacite);
  const pret = texte.trim() !== '' && lecture.erreurs.length === 0 && regles.length === 0;

  const enregistrer = async () => {
    setBusy(true); setErreur(''); setMessage('');
    const { data, error } = await supabase.rpc('definir_bareme_cuve', { p_stockage_id: stockageId, p_points: trierBareme(lecture.points) });
    setBusy(false);
    if (error) { setErreur(error.message); return; }
    setMessage(`Barème enregistré (${typeof data === 'number' ? data : lecture.points.length} points) : la cuve est étalonnée ; l'ancien barème est fermé et conservé.`);
    setTexte('');
    await charger();
  };

  const essayer = async () => {
    const h = lireNombreBareme(essai);
    if (h === null || h <= 0) { setResultatEssai('Hauteur illisible.'); return; }
    const { data, error } = await supabase.rpc('volume_bareme', { p_stockage_id: stockageId, p_hauteur_cm: h });
    if (error) { setResultatEssai(`Essai impossible : ${error.message}`); return; }
    setResultatEssai(data === null || data === undefined
      ? `${h} cm : hors barème ou cuve non étalonnée (aucun volume supposé).`
      : `${h} cm : ${nombre(data as number)} L (interpolation du serveur).`);
  };

  return <div className="space-y-4 text-sm">
    <div className="flex flex-wrap items-center gap-2">
      {etalonne === null ? <Puce teinte="gris">État d'étalonnage inconnu</Puce>
        : etalonne ? <Puce teinte="vert">Cuve étalonnée</Puce>
          : <Puce teinte="orange">Non étalonnée : la réception garde les lectures de jauge, la quantité déclarée fait foi</Puce>}
    </div>
    {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
    {message && <p role="status" className="rounded-lg bg-succes-doux p-3 text-succes-texte">{message}</p>}

    <section aria-label="Barème en vigueur">
      <h3 className="mb-2 font-bold text-texte">Barème en vigueur</h3>
      {lignes === null ? (erreur ? <SansDonnees message="Barème indisponible" /> : <p>Chargement…</p>)
        : enVigueur.length === 0
          ? <SansDonnees message="Aucun barème" detail="Le barème se recopie depuis le certificat de jaugeage de la cuve (hauteur en centimètres, volume en litres)." />
          : <table className="w-full max-w-md text-left">
            <thead><tr className="border-b border-bordure text-xs text-texte-3"><th className="py-1">Hauteur (cm)</th><th className="py-1">Volume (L)</th></tr></thead>
            <tbody>{enVigueur.map((l) => <tr key={l.id} className="border-b border-bordure/60">
              <td className="py-1">{nombre(l.hauteur_cm)}</td><td className="py-1">{nombre(l.volume_litres)}</td>
            </tr>)}</tbody>
          </table>}
      {enVigueur.length > 0 && <p className="mt-1 text-xs text-texte-3">Enregistré le {quand(enVigueur[0].cree_le)} · {enVigueur.length} points</p>}
      {remplaces.length > 0 && <p className="mt-1 text-xs text-texte-3">Barèmes remplacés (conservés) : {remplaces.map(([le, n]) => `${n} points fermés le ${quand(le)}`).join(' ; ')}</p>}
    </section>

    {enVigueur.length > 0 && <section aria-label="Essayer une hauteur" className="flex flex-wrap items-end gap-2">
      <label>Hauteur lue (cm)<input aria-label="Hauteur à essayer" value={essai} onChange={(e) => { setEssai(e.target.value); setResultatEssai(''); }}
        className="mt-1 block w-40 rounded border border-bordure-forte px-2 py-2" inputMode="decimal" /></label>
      <button type="button" onClick={() => { void essayer(); }} disabled={!essai.trim()} className="rounded-lg border border-bordure-forte bg-surface px-3 py-2 disabled:opacity-50">Convertir</button>
      {resultatEssai && <span role="status">{resultatEssai}</span>}
    </section>}

    {peutEcrire && actif && <section aria-label="Saisir un barème" className="space-y-2 border-t border-bordure pt-3">
      <h3 className="font-bold text-texte">{enVigueur.length > 0 ? 'Remplacer le barème' : 'Saisir le barème'}</h3>
      <p className="text-xs text-texte-3">Une ligne par point : hauteur en centimètres puis volume en litres, séparés par une tabulation (collage depuis un tableur), un point-virgule ou une espace. Une ligne de titres en tête est ignorée. Le barème remplacé est fermé et conservé, jamais effacé.</p>
      <textarea aria-label="Points du barème" value={texte} onChange={(e) => { setTexte(e.target.value); setMessage(''); }} rows={8}
        className="w-full max-w-md rounded border border-bordure-forte px-2 py-2 font-mono" placeholder={'Hauteur (cm)\tVolume (L)'} />
      {texte.trim() !== '' && <p className="text-xs text-texte-3">{lecture.points.length} point(s) lu(s).</p>}
      {[...lecture.erreurs, ...regles].map((e) => <p key={e} className="text-xs text-danger-texte">{e}</p>)}
      {avertissement && <p className="text-xs text-attention-texte">{avertissement}</p>}
      <button type="button" disabled={busy || !pret} onClick={() => { void enregistrer(); }}
        className="rounded-lg bg-action px-4 py-2 font-bold text-white disabled:opacity-50">Enregistrer le barème</button>
    </section>}

    <Provenance source="baremes_cuve (points en vigueur et remplacés) ; volume_bareme (interpolation du serveur)" heure={luLe} />
  </div>;
};
