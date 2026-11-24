import { useCallback, useEffect, useMemo, useState } from 'react';
import { RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Panneau, Provenance, SansDonnees } from '../ui/Panneau';
import { Bandeau, Chargement, MessageErreur } from '../ui/Etats';
import { BOUTON_PRINCIPAL, CHAMP_FENETRE } from '../ui/Fenetre';
import { ETAPES_DELAI, groupeParFamille, lireHeures, type DelaiFiche, type EntreeJournalDelai } from './delais';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';

// Delais des fiches par famille et par etape (lot T3, T3-09, D-196 (5),
// KD-07). Lecture `v_delais_fiches`, ecriture `definir_delai_fiche`
// (administrateur, motif obligatoire), journal append-only
// `journal_delais_fiches`. Aucune valeur par defaut : un champ vide signifie
// « aucun delai », et rien n'est saisi tant que l'administrateur ne l'a pas
// decide. Les delais des etapes de document restent portes par le circuit
// du modele (D-137).

const CHAMP = `mt-1 ${CHAMP_FENETRE}`;

export const DelaisView = () => {
  const { profile } = useAuth();
  const estAdmin = profile?.role === 'admin';
  const [delais, setDelais] = useState<DelaiFiche[] | null>(null);
  const [journal, setJournal] = useState<EntreeJournalDelai[] | null>(null);
  const [auteurs, setAuteurs] = useState<Map<string, string>>(new Map());
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const [edition, setEdition] = useState<{ code: string; etape: string; cle: string; heures: string; motif: string } | null>(null);
  const [busy, setBusy] = useState(false);

  const charger = useCallback(async () => {
    const [d, j] = await Promise.all([
      supabase.from('v_delais_fiches').select('code, nom, module, etape, rang, cle, delai_heures, modifie_le').order('code').order('rang'),
      supabase.from('journal_delais_fiches').select('id, cle, avant, apres, motif, auteur, le').order('le', { ascending: false }).limit(200),
    ]);
    setErreur(d.error?.message ?? j.error?.message ?? '');
    setDelais(d.error ? null : ((d.data ?? []) as DelaiFiche[]));
    const lignes = j.error ? null : ((j.data ?? []) as EntreeJournalDelai[]);
    setJournal(lignes);
    const ids = [...new Set((lignes ?? []).map((l) => l.auteur).filter((x): x is string => !!x))];
    if (ids.length) {
      const p = await supabase.from('profiles').select('id, full_name').in('id', ids);
      setAuteurs(new Map(((p.data ?? []) as { id: string; full_name: string | null }[]).map((x) => [x.id, x.full_name ?? x.id])));
    }
    setHeure(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const familles = useMemo(() => groupeParFamille(delais ?? []), [delais]);
  const heures = edition ? lireHeures(edition.heures) : null;
  const pret = !!edition && edition.motif.trim().length >= 3 && heures !== 'invalide';

  const enregistrer = async () => {
    if (!edition || heures === 'invalide') return;
    setBusy(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('definir_delai_fiche', {
      p_code: edition.code, p_etape: edition.etape, p_heures: heures, p_motif: edition.motif.trim(),
    });
    setBusy(false);
    if (error) { setErreur(error.message); return; }
    setMessage(heures === null ? `Délai retiré (${edition.cle}).` : `Délai enregistré : ${heures} h (${edition.cle}).`);
    setEdition(null);
    await charger();
  };

  return (
    <div className="space-y-5">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="text-2xl font-black text-texte">Délais des fiches</h2>
          <p className="text-sm text-texte-3">Délai de retour, de saisie et de validation par famille de fiche. Un dépassement ouvre un dossier au centre des décisions (priorité moyenne).</p>
        </div>
        <button onClick={charger} className="flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
      </header>
      {!estAdmin && <Bandeau niveau="info">Lecture seule : seul l'administrateur saisit les délais. Les valeurs ne sont visibles que de l'administrateur.</Bandeau>}
      <Bandeau niveau="attention" role="note">Aucune valeur par défaut : un délai vide signifie « aucun délai, aucune relance ». Les délais des étapes de document se règlent dans le circuit du modèle.</Bandeau>
      <MessageErreur>{erreur}</MessageErreur>
      {message && <Bandeau niveau="succes">{message}</Bandeau>}

      {edition && (
        <Panneau titre={`Délai de ${ETAPES_DELAI[edition.etape] ?? edition.etape} : ${edition.code.toUpperCase()}`}>
          <div role="form" aria-label="Saisie du délai" className="grid gap-3 sm:grid-cols-3">
            <label className="text-sm">Délai en heures (1 à 8760 ; vide = aucun délai)
              <input inputMode="numeric" value={edition.heures} onChange={(e) => setEdition({ ...edition, heures: e.target.value })} className={CHAMP} />
              {heures === 'invalide' && <span className="mt-1 block text-xs text-danger-texte">Nombre entier de 1 à 8760 attendu.</span>}
            </label>
            <label className="text-sm sm:col-span-2">Motif * (3 caractères au moins, inscrit au journal)
              <input value={edition.motif} onChange={(e) => setEdition({ ...edition, motif: e.target.value })} className={CHAMP} />
            </label>
          </div>
          <div className="mt-3 flex gap-2">
            <button disabled={busy || !pret} onClick={enregistrer} className={BOUTON_PRINCIPAL}>Enregistrer</button>
            <button onClick={() => setEdition(null)} className="rounded-lg border border-bordure-forte px-4 py-2 text-sm">Annuler</button>
          </div>
        </Panneau>
      )}

      <Panneau titre="Délais par famille de fiche">
        {delais === null && !erreur ? <Chargement /> : familles.length === 0 ? <SansDonnees message="Aucune famille active au catalogue des fiches" /> : (
          <div className="overflow-x-auto">
            <table className={TABLEAU}>
              <thead><tr className="border-b text-left text-texte-3">
                <th className={ENTETE_COLONNE}>Famille</th>
                {Object.values(ETAPES_DELAI).map((e) => <th key={e} className={ENTETE_COLONNE}>{e}</th>)}
              </tr></thead>
              <tbody>
                {familles.map((f) => (
                  <tr key={f.code} className={LIGNE_TABLEAU}>
                    <td className={CELLULE}><span className="font-mono font-semibold">{f.code.toUpperCase()}</span> {f.nom}</td>
                    {Object.keys(ETAPES_DELAI).map((etape) => {
                      const d = f.etapes[etape];
                      return (
                        <td key={etape} className={CELLULE}>
                          {d?.delai_heures != null ? `${d.delai_heures} h` : <span className="text-texte-3">aucun</span>}
                          {estAdmin && d && (
                            <button onClick={() => { setMessage(''); setEdition({ code: f.code, etape, cle: d.cle, heures: '', motif: '' }); }}
                              aria-label={`Modifier le délai de ${ETAPES_DELAI[etape]} ${f.code.toUpperCase()}`}
                              className="ml-2 rounded border border-bordure-forte px-2 py-0.5 text-xs">Modifier</button>
                          )}
                        </td>
                      );
                    })}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <Provenance source="v_delais_fiches (catalogue des fiches actives et réglages)" heure={heure} />
      </Panneau>

      <Panneau titre="Journal des modifications">
        {journal === null ? (erreur ? null : <Chargement />) : journal.length === 0 ? <SansDonnees message="Aucune modification" detail="Chaque saisie de délai est inscrite ici avec son motif et son auteur." /> : (
          <div className="overflow-x-auto">
            <table className={TABLEAU}>
              <thead><tr className="border-b text-left text-texte-3">
                <th className={ENTETE_COLONNE}>Date</th><th className={ENTETE_COLONNE}>Clé</th><th className={ENTETE_COLONNE}>Avant</th><th className={ENTETE_COLONNE}>Après</th><th className={ENTETE_COLONNE}>Motif</th><th className={ENTETE_COLONNE}>Auteur</th>
              </tr></thead>
              <tbody>
                {journal.map((l) => (
                  <tr key={l.id} className={LIGNE_TABLEAU}>
                    <td className={`${CELLULE} text-xs`}>{new Date(l.le).toLocaleString('fr-FR')}</td>
                    <td className={`${CELLULE} font-mono text-xs`}>{l.cle}</td>
                    <td className={CELLULE}>{l.avant ?? '—'}</td>
                    <td className={CELLULE}>{l.apres ?? 'aucun'}</td>
                    <td className={CELLULE}>{l.motif}</td>
                    <td className={CELLULE}>{l.auteur ? auteurs.get(l.auteur) ?? 'compte inconnu' : 'service'}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <Provenance source="journal_delais_fiches (append-only, lisible par l'administrateur)" heure={heure} />
      </Panneau>
    </div>
  );
};
