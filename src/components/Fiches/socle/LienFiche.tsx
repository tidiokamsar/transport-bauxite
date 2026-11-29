import { useCallback, useEffect, useState } from 'react';
import { Printer, X } from 'lucide-react';
import { supabase } from '../../../lib/supabase';
import { Puce } from '../../ui/Panneau';
import { ListePieces } from '../../ui/PiecesJointes';
import { ApercuFeuilles } from './ApercuFeuilles';
import { ETATS_VISIBLES, dateHeureFr, etatVisible, reimprimerFiche, type EtatVisible } from './socle';
import { TexteErreur } from '../../ui/Etats';

// « Fiche n° … » cliquable (D-138), reutilisable dans tous les modules :
// ouvre l'origine de la donnee (v_fiches_origine) : imprimee par et le,
// remise a, saisie par et le, validee par et le, scan joint, reimpression
// d'une copie identifiee (meme numero). Aucune ecriture hors serveur.

interface Origine {
  fiche_id: string; numero: string; type: string; module: string; etat: string; etat_visible: EtatVisible | null;
  imprimee_par_nom: string | null; imprimee_le: string | null; derniere_impression_le: string | null; nb_impressions: number;
  imprimee_pour: string | null; impression_objet_type: string | null; remise_a: string | null;
  saisie_par_nom: string | null; saisie_le: string | null; valide_par_nom: string | null; valide_le: string | null;
  scans: number | null; nb_ecarts: number | null; motif_renvoi: string | null; engin: string | null; voyage: string | null; site: string | null;
}

const OBJETS: Record<string, string> = { voyage: 'un voyage', poste: 'le poste', engin: 'un engin', cuve: 'une cuve', dispatch: 'le Dispatch', fiche: 'la fiche', immobilisation: 'une immobilisation' };

export const EtatFiche = ({ etat }: { etat: string | null | undefined }) => {
  const e = ETATS_VISIBLES[etatVisible(etat)];
  return <Puce teinte={e.teinte}>{e.libelle}</Puce>;
};

export const FicheOrigine = ({ ficheId, onFermer, peutEcrire = false }: { ficheId: string; onFermer: () => void; peutEcrire?: boolean }) => {
  const [o, setO] = useState<Origine | null>(null);
  const [erreur, setErreur] = useState('');
  const [apercu, setApercu] = useState(false);
  const [occupe, setOccupe] = useState(false);

  const charger = useCallback(async () => {
    const { data, error } = await supabase.from('v_fiches_origine').select('*').eq('fiche_id', ficheId).maybeSingle();
    setErreur(error ? error.message : data ? '' : 'Fiche introuvable ou hors de vos sites autorisés.');
    setO((data as Origine | null) ?? null);
  }, [ficheId]);
  useEffect(() => { charger(); }, [charger]);

  const copie = async () => {
    setOccupe(true);
    const e = await reimprimerFiche(ficheId);
    setOccupe(false);
    if (e) { setErreur(e); return; }
    await charger();
    setApercu(true);
  };

  if (apercu) return <ApercuFeuilles ids={[ficheId]} onFermer={() => setApercu(false)} />;
  const ligne = (libelle: string, valeur: string | null | undefined) => (
    <><dt className="text-texte-3">{libelle}</dt><dd className="font-medium text-texte">{valeur || '—'}</dd></>
  );
  return (
    <div role="dialog" aria-modal="true" aria-label={`Origine de la fiche ${o?.numero ?? ''}`} className="fixed inset-0 z-[900] flex items-start justify-center overflow-y-auto bg-stone-900/40 p-4">
      <div className="w-full max-w-lg rounded-2xl bg-surface p-5 shadow-xl">
        <header className="mb-3 flex items-start justify-between gap-3">
          <div>
            <h2 className="text-lg font-black text-texte">Fiche {o?.numero ?? ''}</h2>
            {o && <p className="text-sm text-texte-3">{[o.engin, o.voyage && `voyage ${o.voyage}`, o.site].filter(Boolean).join(' · ')}</p>}
          </div>
          <button onClick={onFermer} aria-label="Fermer" className="rounded-lg p-1 text-texte-3 hover:bg-surface-2"><X className="h-5 w-5" /></button>
        </header>
        {erreur && <p role="alert" className="mb-3 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
        {!o && !erreur && <p role="status" className="text-sm text-texte-3">Chargement…</p>}
        {o && (
          <div className="space-y-4 text-sm">
            <p><EtatFiche etat={o.etat} />{o.etat_visible === 'saisie' && <span className="ml-2 text-xs text-texte-3">Les données de la fiche ne comptent pas avant validation.</span>}</p>
            {o.motif_renvoi && o.etat_visible === 'a_corriger' && <p className="rounded-lg bg-danger-doux p-2 text-danger-texte">Renvoyée à corriger : {o.motif_renvoi}</p>}
            <dl className="grid grid-cols-[auto_1fr] gap-x-3 gap-y-1">
              {ligne('Imprimée par', o.imprimee_par_nom)}
              {ligne('Le', dateHeureFr(o.imprimee_le))}
              {ligne('Depuis', o.impression_objet_type ? OBJETS[o.impression_objet_type] ?? o.impression_objet_type : null)}
              {ligne('Remise à', o.imprimee_pour ?? o.remise_a)}
              {ligne('Exemplaires', o.nb_impressions > 1 ? `original et ${o.nb_impressions - 1} copie(s)` : o.nb_impressions === 1 ? 'original' : 'non imprimée')}
              {ligne('Saisie par', o.saisie_par_nom)}
              {ligne('Le', dateHeureFr(o.saisie_le))}
              {ligne('Écarts au contrôle', o.nb_ecarts === null ? null : String(o.nb_ecarts))}
              {ligne('Validée par', o.valide_par_nom)}
              {ligne('Le', dateHeureFr(o.valide_le))}
            </dl>
            <section aria-label="Scan de la feuille">
              <h3 className="mb-1 font-semibold text-texte-2">Scan ou photo de la feuille</h3>
              <ListePieces objetType="fiche" objetId={o.fiche_id} peutDeposer={peutEcrire} />
            </section>
            {peutEcrire && o.etat_visible !== 'annulee' && (
              <button onClick={copie} disabled={occupe} className="flex items-center gap-2 rounded-lg bg-action-survol px-3 py-2 font-semibold text-action-texte disabled:opacity-50">
                <Printer className="h-4 w-4" /> Réimprimer une copie (même numéro)
              </button>
            )}
          </div>
        )}
      </div>
    </div>
  );
};

/** Numero de fiche cliquable : ouvre l'origine de la donnee. */
export const LienFiche = ({ ficheId, numero, etat, peutEcrire = false }: {
  ficheId: string | null | undefined; numero: string | null | undefined; etat?: string | null; peutEcrire?: boolean;
}) => {
  const [ouvert, setOuvert] = useState(false);
  if (!ficheId || !numero) return <span className="text-texte-3">—</span>;
  return (
    <>
      <button type="button" onClick={(e) => { e.stopPropagation(); setOuvert(true); }}
        className="inline-flex items-center gap-1 font-mono font-semibold text-action-doux-texte underline-offset-2 hover:underline"
        title="Ouvrir la fiche d'origine">
        {numero}
        {etat !== undefined && <span className="ml-1"><EtatFiche etat={etat} /></span>}
      </button>
      {ouvert && <span onClick={(e) => e.stopPropagation()}><FicheOrigine ficheId={ficheId} peutEcrire={peutEcrire} onFermer={() => setOuvert(false)} /></span>}
    </>
  );
};
