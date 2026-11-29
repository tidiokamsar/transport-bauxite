import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { useAuth } from '../../contexts/AuthContext';
import { CodesTemps } from './CodesTemps';
import { TexteErreur } from '../ui/Etats';

// Referentiels (D-064) : devises et unites tenues par l'administrateur,
// codes reellement saisis confrontes au referentiel (codes_utilises), et
// numerotations existantes en lecture (sequences_numerotation) : aucun
// format de numero n'est modifie depuis cet ecran.

interface Code { code: string; libelle: string | null; actif: boolean }
interface Utilise { type: string; code: string; source: string; occurrences: number; au_referentiel: boolean }
interface Sequence {
  code: string; libelle: string; modele: string; source: string; sequence_sql: string | null; regle: string;
  compteur: number | null; numeros: number | null; dernier_numero: string | null;
}

const CHAMP = 'rounded border border-bordure-forte px-3 py-2 text-sm';

const TableCodes = ({ titre, lignes, fonction, placeholder, onChange }: {
  titre: string; lignes: Code[]; fonction: 'enregistrer_devise' | 'enregistrer_unite'; placeholder: string; onChange: () => Promise<void>;
}) => {
  const [code, setCode] = useState('');
  const [libelle, setLibelle] = useState('');
  const [erreur, setErreur] = useState('');
  const enregistrer = async (c: string, l: string | null, actif: boolean) => {
    setErreur('');
    const { error } = await supabase.rpc(fonction, { p_code: c, p_libelle: l, p_actif: actif });
    if (error) { setErreur(error.message); return; }
    setCode(''); setLibelle('');
    await onChange();
  };
  return (
    <Panneau titre={titre}>
      {erreur && <p role="alert" className="mb-3 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      <div className="mb-3 flex flex-wrap gap-2">
        <input aria-label={`Code ${titre}`} value={code} onChange={(e) => setCode(e.target.value)} placeholder={placeholder} className={`w-32 ${CHAMP}`} />
        <input aria-label={`Libellé ${titre}`} value={libelle} onChange={(e) => setLibelle(e.target.value)} placeholder="Libellé" className={`flex-1 ${CHAMP}`} />
        <button onClick={() => enregistrer(code, libelle || null, true)} className="rounded-lg bg-action px-3 py-2 text-sm font-bold text-action-texte">Enregistrer</button>
      </div>
      {lignes.length === 0 ? <SansDonnees message="Aucun code au référentiel" /> : (
        <table className={TABLEAU}>
          <thead><tr className="border-b text-left text-texte-3"><th className={ENTETE_COLONNE}>Code</th><th className={ENTETE_COLONNE}>Libellé</th><th className={ENTETE_COLONNE}>État</th></tr></thead>
          <tbody>
            {lignes.map((l) => (
              <tr key={l.code} className={LIGNE_TABLEAU}>
                <td className={`${CELLULE} font-mono`}>{l.code}</td>
                <td className={CELLULE}>{l.libelle ?? 'Libellé non renseigné'}</td>
                <td className={CELLULE}>
                  <button onClick={() => enregistrer(l.code, l.libelle, !l.actif)} className="text-xs underline">
                    {l.actif ? 'Actif (désactiver)' : 'Inactif (réactiver)'}
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </Panneau>
  );
};

export const Referentiels = () => {
  const { profile } = useAuth();
  const [devises, setDevises] = useState<Code[]>([]);
  const [unites, setUnites] = useState<Code[]>([]);
  const [utilises, setUtilises] = useState<Utilise[] | null>(null);
  const [sequences, setSequences] = useState<Sequence[] | null>(null);
  const [heure, setHeure] = useState<Date | null>(null);
  const [erreur, setErreur] = useState('');

  const charger = useCallback(async () => {
    const [d, u, c, s] = await Promise.all([
      supabase.from('devises').select('code, libelle, actif').order('code'),
      supabase.from('unites_mesure').select('code, libelle, actif').order('code'),
      supabase.rpc('codes_utilises'),
      supabase.rpc('sequences_numerotation'),
    ]);
    const e = d.error ?? u.error ?? c.error ?? s.error;
    setErreur(e ? e.message : '');
    setDevises((d.data as Code[] | null) ?? []);
    setUnites((u.data as Code[] | null) ?? []);
    setUtilises((c.data as Utilise[] | null) ?? []);
    setSequences((s.data as Sequence[] | null) ?? []);
    setHeure(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  return (
    <div className="space-y-6">
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      <div className="grid gap-6 xl:grid-cols-2">
        <TableCodes titre="Devises" lignes={devises} fonction="enregistrer_devise" placeholder="GNF" onChange={charger} />
        <TableCodes titre="Unités de mesure" lignes={unites} fonction="enregistrer_unite" placeholder="tonne" onChange={charger} />
      </div>

      {/* D-231 : catalogue des codes de temps et d'arrets (ecriture administrateur). */}
      <CodesTemps admin={profile?.role === 'admin'} />

      <Panneau titre="Codes saisis dans les données">
        <p className="mb-3 text-sm text-texte-3">Devises et unités réellement présentes dans les contrats, factures, paiements et coûts. Un code hors référentiel est signalé, jamais corrigé automatiquement.</p>
        {utilises === null ? <p className="text-sm">Chargement…</p> : utilises.length === 0 ? <SansDonnees message="Sans données" detail="Aucun code saisi." /> : (
          <table className={TABLEAU}>
            <thead><tr className="border-b text-left text-texte-3"><th className={ENTETE_COLONNE}>Type</th><th className={ENTETE_COLONNE}>Code</th><th className={ENTETE_COLONNE}>Saisi dans</th><th className={ENTETE_COLONNE}>Occurrences</th><th className={ENTETE_COLONNE}>Référentiel</th></tr></thead>
            <tbody>
              {utilises.map((u) => (
                <tr key={`${u.source}-${u.code}`} className={LIGNE_TABLEAU}>
                  <td className={CELLULE}>{u.type === 'devise' ? 'Devise' : 'Unité'}</td>
                  <td className={`${CELLULE} font-mono`}>{u.code}</td>
                  <td className={`${CELLULE} font-mono text-xs`}>{u.source}</td>
                  <td className={CELLULE}>{u.occurrences}</td>
                  <td className={CELLULE}>{u.au_referentiel ? <Puce teinte="vert">Au référentiel</Puce> : <Puce teinte="orange">Hors référentiel</Puce>}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
        <Provenance source="fonction codes_utilises" heure={heure} />
      </Panneau>

      <Panneau titre="Séquences de numérotation">
        <p className="mb-3 text-sm text-texte-3">Numérotations attribuées par le serveur, en lecture. Le compteur est la dernière valeur de la séquence ; le dernier numéro est le plus grand numéro conforme au format.</p>
        {sequences === null ? <p className="text-sm">Chargement…</p> : sequences.length === 0 ? <SansDonnees message="Sans données" /> : (
          <div className="overflow-x-auto">
            <table className={TABLEAU}>
              <thead><tr className="border-b text-left text-texte-3">
                <th className={ENTETE_COLONNE}>Préfixe</th><th className={ENTETE_COLONNE}>Objet</th><th className={ENTETE_COLONNE}>Format</th><th className={ENTETE_COLONNE}>Règle</th>
                <th className={ENTETE_COLONNE}>Compteur</th><th className={ENTETE_COLONNE}>Numéros</th><th className={ENTETE_COLONNE}>Dernier numéro</th>
              </tr></thead>
              <tbody>
                {sequences.map((s) => (
                  <tr key={s.code} className={LIGNE_TABLEAU}>
                    <td className={`${CELLULE} font-mono font-semibold`}>{s.code}</td>
                    <td className={CELLULE}>{s.libelle}<span className="block font-mono text-xs text-texte-3">{s.source}</span></td>
                    <td className={`${CELLULE} font-mono text-xs`}>{s.modele}</td>
                    <td className={CELLULE}>{s.regle}</td>
                    <td className={CELLULE}>{s.sequence_sql ? (s.compteur ?? 'Jamais utilisée') : '-'}</td>
                    <td className={CELLULE}>{s.numeros ?? '-'}</td>
                    <td className={`${CELLULE} font-mono text-xs`}>{s.dernier_numero ?? 'Sans données'}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <Provenance source="fonction sequences_numerotation (pg_sequences et tables numérotées)" heure={heure} />
      </Panneau>
    </div>
  );
};
