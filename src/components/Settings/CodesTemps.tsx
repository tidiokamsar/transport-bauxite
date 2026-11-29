import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { CELLULE, CONTENEUR_TABLEAU_LIBRE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { CLASSES_TEMPS, IMPUTATIONS_TEMPS, SAISIES_TEMPS, libelleClasse, libelleImputation } from '../Postes/categoriesTemps';
import { TexteErreur } from '../ui/Etats';

// Catalogue des codes de temps et d'arrets (D-231) : classe du modele GMG,
// imputation (KOGON, Neemba, CBG, externe ou a definir), qui peut le declarer,
// actif. Ecriture par `definir_code_temps` (administrateur, motif obligatoire,
// journal `codes_temps_journal`). Aucun code ne se supprime : il se desactive.
// Les codes initiaux sont un referentiel de travail, a valider avec
// l'exploitation et Neemba.

interface CodeTemps {
  code: string; libelle: string; classe: string; imputation: string | null; saisie: string; ordre: number; actif: boolean; modifie_le: string;
}

const CHAMP = 'rounded border border-bordure-forte px-2 py-1.5 text-sm';
const VIDE = { code: '', libelle: '', classe: 'non_productif', imputation: '', saisie: 'chauffeur', actif: true, motif: '' };

export const CodesTemps = ({ admin }: { admin: boolean }) => {
  const [codes, setCodes] = useState<CodeTemps[] | null>(null);
  const [form, setForm] = useState(VIDE);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const r = await supabase.from('codes_temps').select('code, libelle, classe, imputation, saisie, ordre, actif, modifie_le').order('ordre').order('code');
    setErreur(r.error ? r.error.message : '');
    setCodes((r.data as CodeTemps[] | null) ?? []);
    setHeure(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const enregistrer = async () => {
    setErreur('');
    const { error } = await supabase.rpc('definir_code_temps', {
      p_code: form.code, p_libelle: form.libelle, p_classe: form.classe, p_imputation: form.imputation || null,
      p_saisie: form.saisie, p_actif: form.actif, p_ordre: null, p_motif: form.motif,
    });
    if (error) { setErreur(error.message); return; }
    setForm(VIDE);
    await charger();
  };
  const modifier = (c: CodeTemps) => setForm({
    code: c.code, libelle: c.libelle, classe: c.classe, imputation: c.imputation ?? '', saisie: c.saisie, actif: c.actif, motif: '',
  });

  return (
    <Panneau titre="Codes de temps et d'arrêts">
      <p className="mb-3 text-sm text-texte-3">
        Classe (modèle GMG), imputation et déclarant de chaque code. Les codes « calculé » mesurent les phases du cycle à partir des étapes du voyage ;
        les autres sont déclarés par le chauffeur (tablette) ou par le bureau. Codes initiaux : référentiel de travail à valider ; imputation à saisir.
      </p>
      {erreur && <p role="alert" className="mb-3 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {admin && (
        <div className="mb-4 grid gap-2 sm:grid-cols-2 xl:grid-cols-4">
          <input aria-label="Code" value={form.code} onChange={(e) => setForm({ ...form, code: e.target.value })} placeholder="Code (ex. NP-CAR)" className={`font-mono ${CHAMP}`} />
          <input aria-label="Libellé" value={form.libelle} onChange={(e) => setForm({ ...form, libelle: e.target.value })} placeholder="Libellé" className={CHAMP} />
          <select aria-label="Classe" value={form.classe} onChange={(e) => setForm({ ...form, classe: e.target.value })} className={CHAMP}>
            {CLASSES_TEMPS.map((c) => <option key={c.classe} value={c.classe}>{c.libelle}</option>)}
          </select>
          <select aria-label="Imputation" value={form.imputation} onChange={(e) => setForm({ ...form, imputation: e.target.value })} className={CHAMP}>
            <option value="">À définir</option>
            {IMPUTATIONS_TEMPS.map((i) => <option key={i.code} value={i.code}>{i.libelle}</option>)}
          </select>
          <select aria-label="Déclarant" value={form.saisie} onChange={(e) => setForm({ ...form, saisie: e.target.value })} className={CHAMP}>
            {Object.entries(SAISIES_TEMPS).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
          </select>
          <label className="flex items-center gap-2 text-sm">
            <input type="checkbox" checked={form.actif} onChange={(e) => setForm({ ...form, actif: e.target.checked })} /> Actif
          </label>
          <input aria-label="Motif" value={form.motif} onChange={(e) => setForm({ ...form, motif: e.target.value })} placeholder="Motif (obligatoire)" className={CHAMP} />
          <button type="button" onClick={enregistrer} className="rounded-lg bg-action px-3 py-2 text-sm font-bold text-action-texte">Enregistrer</button>
        </div>
      )}
      {codes === null ? <p className="text-sm">Chargement…</p> : codes.length === 0 ? <SansDonnees message="Aucun code au catalogue" /> : (
        <div className={CONTENEUR_TABLEAU_LIBRE}>
          <table className={TABLEAU}>
            <thead><tr>
              <th className={ENTETE_COLONNE}>Code</th><th className={ENTETE_COLONNE}>Libellé</th><th className={ENTETE_COLONNE}>Classe</th>
              <th className={ENTETE_COLONNE}>Imputation</th><th className={ENTETE_COLONNE}>Déclarant</th><th className={ENTETE_COLONNE}>État</th>
            </tr></thead>
            <tbody>
              {codes.map((c) => (
                <tr key={c.code} className={LIGNE_TABLEAU}>
                  <td className={`${CELLULE} font-mono`}>
                    {admin ? <button type="button" onClick={() => modifier(c)} className="underline">{c.code}</button> : c.code}
                  </td>
                  <td className={CELLULE}>{c.libelle}</td>
                  <td className={CELLULE}>{libelleClasse(c.classe)}</td>
                  <td className={CELLULE}>{c.imputation ? libelleImputation(c.imputation) : <Puce teinte="orange">À définir</Puce>}</td>
                  <td className={CELLULE}>{SAISIES_TEMPS[c.saisie] ?? c.saisie}</td>
                  <td className={CELLULE}>{c.actif ? <Puce teinte="vert">Actif</Puce> : <Puce teinte="gris">Inactif</Puce>}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      <Provenance source="table codes_temps (D-231) ; écriture par definir_code_temps, journal codes_temps_journal" heure={heure} />
    </Panneau>
  );
};
