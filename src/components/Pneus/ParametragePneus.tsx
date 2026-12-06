import { useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Panneau } from '../ui/Panneau';
import { ConfirmerDefaut } from './communsPneus';
import { EspaceParametrage } from './EspacesPneus';
import { appeler, useLecture, type DroitsPneus } from './socle';
import { TexteErreur } from '../ui/Etats';

// Onglet « Pneus » de Parametres (D-141) : reglages pneus (blocages,
// exigence de configuration, surveillance) ecrits par definir_reglage_pneu,
// puis le parametrage du module (configurations, seuils, criteres),
// reutilise tel quel. Une valeur par defaut porte « valeur par defaut a
// verifier » jusqu'a sa confirmation ou sa modification (journalisees).

interface ReglagePneu { cle: string; libelle: string; effet: string; booleen: boolean; unite?: string }

const REGLAGES_PNEUS: ReglagePneu[] = [
  { cle: 'pneu_blocage_montage_actif', libelle: 'Blocage au montage', booleen: true,
    effet: 'Refuse le montage d\'un pneu à défaut critique ouvert ou dont la profondeur est sous le seuil de remplacement.' },
  { cle: 'pneu_blocage_remise_service_actif', libelle: 'Blocage de la remise en service', booleen: true,
    effet: 'Refuse la remise en service directe après rechapage ou réparation : passage par le contrôle et la décision.' },
  { cle: 'pneu_blocage_proposition_immobilisation_actif', libelle: 'Proposition d\'immobilisation élargie', booleen: true,
    effet: 'En plus du défaut critique, une inspection sous le seuil de remplacement ou recommandant « immobiliser » propose l\'immobilisation de l\'engin (décision humaine).' },
  // D-277 : lu par etat_operationnel_calcule (etat « Bloqué HSE »), la garde d'affectation et la garde au depart.
  { cle: 'pneu_blocage_affectation_actif', libelle: 'Blocage de l\'affectation (Dispatch)', booleen: true,
    effet: 'Un défaut critique ouvert sur un pneu monté rend le camion Bloqué HSE : affectation et départ refusés par le serveur jusqu\'à la remise en service du pneu.' },
  { cle: 'pneu_configuration_exigee', libelle: 'Configuration de positions exigée', booleen: true,
    effet: 'Refuse le montage sur un engin dont le modèle n\'a pas de configuration de positions.' },
  { cle: 'pneu_profondeur_min_mm', libelle: 'Surveillance : profondeur', booleen: false, unite: 'mm',
    effet: 'Un pneu dont la dernière profondeur mesurée est inférieure apparaît dans les pneus à surveiller.' },
  { cle: 'pneu_inspection_max_jours', libelle: 'Surveillance : délai entre inspections', booleen: false, unite: 'jours',
    effet: 'Un pneu monté sans inspection depuis plus longtemps apparaît dans les pneus à surveiller.' },
  { cle: 'pneu_reforme_precoce_km', libelle: 'Réforme précoce', booleen: false, unite: 'km',
    effet: 'Un pneu réformé avec moins de km parcourus compte comme réforme précoce dans la performance.' },
];

interface LigneReglage { id: string; key: string; value: { value?: unknown; a_verifier?: boolean } | null }

const ReglagesPneus = ({ droits }: { droits: DroitsPneus }) => {
  const lignes = useLecture<LigneReglage>(() => supabase.from('settings').select('id, key, value').in('key', REGLAGES_PNEUS.map((r) => r.cle)), 'réglages pneus');
  const [saisies, setSaisies] = useState<Record<string, string>>({});
  const [motif, setMotif] = useState('');
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const ecrire = droits.parametrage;

  const enregistrer = async (r: ReglagePneu) => {
    setErreur(''); setMessage('');
    if (!motif.trim()) { setErreur('Motif requis.'); return; }
    const e = await appeler('definir_reglage_pneu', { p_cle: r.cle, p_valeur: (saisies[r.cle] ?? '').trim(), p_motif: motif.trim() });
    if (e) { setErreur(e); return; }
    setMessage(`${r.libelle} : enregistré.`);
    setSaisies((s) => { const n = { ...s }; delete n[r.cle]; return n; });
    lignes.recharger();
  };

  return (
    <Panneau titre="Blocages et réglages des pneus">
      <p className="mb-3 text-sm text-texte-3">Lus par les fonctions serveur des pneus. Une clé absente : blocage désactivé, surveillance sans seuil. Les blocages sont désactivés par défaut.</p>
      {lignes.erreur && <p role="alert" className="mb-3 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{lignes.erreur}</TexteErreur></p>}
      {erreur && <p role="alert" className="mb-3 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {message && <p role="status" className="mb-3 rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}
      {ecrire && (
        <label className="mb-3 block max-w-md text-sm">Motif de la modification
          <input value={motif} onChange={(e) => setMotif(e.target.value)} className="mt-1 w-full rounded-lg border border-bordure-forte px-3 py-2" />
        </label>
      )}
      {lignes.lignes === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p> : (
        <ul className="divide-y divide-bordure">
          {REGLAGES_PNEUS.map((r) => {
            const l = lignes.lignes?.find((x) => x.key === r.cle);
            const brute = l?.value?.value;
            const actuelle = brute === undefined || brute === null ? undefined : String(brute);
            const affichee = actuelle === undefined ? 'absente' : r.booleen ? (actuelle === 'true' ? 'Actif' : 'Désactivé') : `${actuelle} ${r.unite ?? ''}`;
            const saisie = saisies[r.cle] ?? actuelle ?? '';
            return (
              <li key={r.cle} className="grid gap-2 py-3 md:grid-cols-[1fr_auto]" aria-label={`Réglage ${r.libelle}`}>
                <div>
                  <p className="font-semibold text-texte">{r.libelle} <span className="font-mono text-xs text-texte-3">{r.cle}</span></p>
                  <p className="text-sm text-texte-2">{r.effet}</p>
                  <p className="flex flex-wrap items-center gap-2 text-xs text-texte-3">Valeur actuelle : <strong>{affichee}</strong>
                    {l && l.value?.a_verifier && <ConfirmerDefaut objet="reglage" id={l.id} peut={ecrire} apres={lignes.recharger} />}
                  </p>
                </div>
                {ecrire && (
                  <div className="flex items-end gap-2">
                    {r.booleen ? (
                      <select aria-label={r.libelle} value={saisie} onChange={(e) => setSaisies({ ...saisies, [r.cle]: e.target.value })} className="rounded border border-bordure-forte px-3 py-2 text-sm">
                        <option value="">Choisir</option>
                        <option value="true">Actif</option>
                        <option value="false">Désactivé</option>
                      </select>
                    ) : (
                      <input aria-label={r.libelle} inputMode="decimal" value={saisie} placeholder={r.unite}
                        onChange={(e) => setSaisies({ ...saisies, [r.cle]: e.target.value })} className="w-28 rounded border border-bordure-forte px-3 py-2 text-sm" />
                    )}
                    <button type="button" disabled={saisies[r.cle] === undefined} onClick={() => enregistrer(r)}
                      className="rounded-lg bg-action px-3 py-2 text-sm font-bold text-action-texte disabled:opacity-50">Enregistrer</button>
                  </div>
                )}
              </li>
            );
          })}
        </ul>
      )}
    </Panneau>
  );
};

export const ParametragePneus = ({ droits }: { droits: DroitsPneus }) => (
  <div className="space-y-5">
    <ReglagesPneus droits={droits} />
    <EspaceParametrage droits={droits} />
  </div>
);
