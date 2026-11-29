import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { formatNombre } from '../Dashboard/indicateurs';
import { LigneCharge } from '../Operations/ChargeVoyage';
import { TexteErreur } from '../ui/Etats';
import {
  COLONNES_CHARGE, VUE_CHARGE, formatTaux, lireChargeSaisie, motifValide, type ChargeCible, type ChargeRotation,
} from '../Operations/chargeRotation';

// Charge cible de l'engin (D-234) : saisie par le proprietaire, aucune valeur
// par defaut. Versions datees (date d'application), annulation motivee, jamais
// de suppression ; ecriture par definir_charge_cible et annuler_charge_cible
// (droit d'ecriture engins). Dernieres rotations comparees a la cible.

const CHAMP = 'rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm';
const aujourdhui = () => new Date().toISOString().slice(0, 10);
const dateHeure = (d: string | null) => (d ? new Date(d).toLocaleString('fr-FR') : 'Non renseignée');

export const ChargeCibleEngin = ({ vehicleId, peutEcrire }: { vehicleId: string; peutEcrire: boolean }) => {
  const [versions, setVersions] = useState<ChargeCible[] | null>(null);
  const [rotations, setRotations] = useState<ChargeRotation[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [enCours, setEnCours] = useState(false);
  const [charge, setCharge] = useState('');
  const [depuis, setDepuis] = useState(aujourdhui);
  const [motif, setMotif] = useState('');
  const [annulation, setAnnulation] = useState<{ id: string; motif: string } | null>(null);
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const [v, r] = await Promise.all([
      supabase.from('charges_cibles_engins').select('id, vehicle_id, charge_tonnes, applicable_depuis, motif, definie_par, definie_le, annulee_le, motif_annulation')
        .eq('vehicle_id', vehicleId).order('applicable_depuis', { ascending: false }).order('definie_le', { ascending: false }),
      supabase.from(VUE_CHARGE).select(COLONNES_CHARGE).eq('vehicle_id', vehicleId).order('jour', { ascending: false }).limit(20),
    ]);
    setErreur(v.error?.message ?? r.error?.message ?? '');
    setVersions(v.error ? [] : ((v.data ?? []) as ChargeCible[]));
    setRotations(r.error ? [] : ((r.data ?? []) as unknown as ChargeRotation[]));
    setHeure(new Date());
  }, [vehicleId]);
  useEffect(() => { charger(); }, [charger]);

  const valeur = lireChargeSaisie(charge);
  const enVigueur = (versions ?? []).find((x) => !x.annulee_le && x.applicable_depuis <= aujourdhui()) ?? null;

  const definir = async () => {
    if (valeur === null || !motifValide(motif) || !depuis) return;
    setEnCours(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('definir_charge_cible', { p_vehicle: vehicleId, p_charge_tonnes: valeur, p_motif: motif.trim(), p_applicable_depuis: depuis });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setCharge(''); setMotif('');
    setMessage('Charge cible enregistrée et journalisée.');
    charger();
  };

  const annuler = async () => {
    if (!annulation || !motifValide(annulation.motif)) return;
    setEnCours(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('annuler_charge_cible', { p_id: annulation.id, p_motif: annulation.motif.trim() });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setAnnulation(null);
    setMessage('Version annulée ; elle reste dans l’historique.');
    charger();
  };

  return (
    <div className="space-y-4">
      <Panneau titre="Charge cible en vigueur">
        {erreur && <p role="alert" className="mb-2 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
        {message && <p role="status" className="mb-2 text-sm text-succes-texte">{message}</p>}
        {versions === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p>
          : enVigueur ? (
            <div className="text-sm">
              <p className="text-2xl font-black text-texte">{formatNombre(Number(enVigueur.charge_tonnes), 2)} t par rotation</p>
              <p className="text-texte-2">Applicable depuis le {new Date(enVigueur.applicable_depuis).toLocaleDateString('fr-FR')} · {enVigueur.motif}</p>
            </div>
          ) : <SansDonnees message="Charge cible non saisie" detail="Aucune valeur par défaut : sans charge cible, l'écart de charge des rotations reste « sans données »." />}
        {peutEcrire && (
          <fieldset className="mt-4 grid grid-cols-1 gap-2 sm:grid-cols-3">
            <legend className="mb-1 text-sm font-semibold text-texte-2">Définir une nouvelle charge cible</legend>
            <label className="text-sm">Charge cible (t)<input inputMode="decimal" value={charge} onChange={(e) => setCharge(e.target.value)} className={`${CHAMP} mt-1 w-full`} /></label>
            <label className="text-sm">Applicable depuis le<input type="date" value={depuis} onChange={(e) => setDepuis(e.target.value)} className={`${CHAMP} mt-1 w-full`} /></label>
            <label className="text-sm">Motif (source de la valeur)<input value={motif} onChange={(e) => setMotif(e.target.value)} className={`${CHAMP} mt-1 w-full`} placeholder="contrat, constructeur, essai" /></label>
            <div className="sm:col-span-3">
              <button type="button" onClick={definir} disabled={enCours || valeur === null || !motifValide(motif) || !depuis}
                className="rounded-lg bg-action px-3 py-2 text-sm font-semibold text-action-texte disabled:opacity-50">Enregistrer</button>
              <span className="ml-3 text-xs text-texte-3">Tonnes strictement positives, inférieures à 1000 ; motif de 5 caractères au moins.</span>
            </div>
          </fieldset>
        )}
      </Panneau>
      <Panneau titre="Historique des versions">
        {versions && versions.length > 0 ? (
          <table className={TABLEAU}>
            <thead><tr><th className={ENTETE_COLONNE}>Charge</th><th className={ENTETE_COLONNE}>Depuis</th><th className={ENTETE_COLONNE}>Motif</th><th className={ENTETE_COLONNE}>Saisie</th><th className={ENTETE_COLONNE}>État</th><th className={ENTETE_COLONNE}><span className="sr-only">Action</span></th></tr></thead>
            <tbody>
              {versions.map((x) => (
                <tr key={x.id} className={LIGNE_TABLEAU}>
                  <td className={CELLULE}>{formatNombre(Number(x.charge_tonnes), 2)} t</td>
                  <td className={CELLULE}>{new Date(x.applicable_depuis).toLocaleDateString('fr-FR')}</td>
                  <td className={CELLULE}>{x.motif}</td>
                  <td className={CELLULE}>{dateHeure(x.definie_le)}</td>
                  <td className={CELLULE}>{x.annulee_le ? <Puce teinte="gris">Annulée : {x.motif_annulation}</Puce> : <Puce teinte="vert">Active</Puce>}</td>
                  <td className={CELLULE}>{peutEcrire && !x.annulee_le && (
                    annulation?.id === x.id ? (
                      <span className="flex flex-wrap items-center gap-2">
                        <input aria-label="Motif d'annulation" value={annulation.motif} onChange={(e) => setAnnulation({ id: x.id, motif: e.target.value })} className={CHAMP} />
                        <button type="button" disabled={enCours || !motifValide(annulation.motif)} onClick={annuler} className="text-sm font-semibold text-danger-texte underline disabled:opacity-50">Confirmer</button>
                        <button type="button" onClick={() => setAnnulation(null)} className="text-sm underline">Fermer</button>
                      </span>
                    ) : <button type="button" onClick={() => setAnnulation({ id: x.id, motif: '' })} className="text-sm font-semibold text-lien underline">Annuler</button>
                  )}</td>
                </tr>
              ))}
            </tbody>
          </table>
        ) : <SansDonnees message="Aucune version saisie" />}
      </Panneau>
      <Panneau titre="Dernières rotations livrées">
        {rotations === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p>
          : rotations.length === 0 ? <SansDonnees message="Aucune rotation livrée visible" />
            : (
              <ul className="space-y-3">
                {rotations.map((c) => (
                  <li key={c.trip_id} className="border-b border-bordure pb-2">
                    <p className="mb-1 text-sm font-semibold">{c.reference} · {c.jour}{c.taux_pct !== null ? ` · ${formatTaux(c.taux_pct)}` : ''}</p>
                    <LigneCharge c={c} />
                    {c.motif_sans_donnees && <p className="text-xs text-texte-3">{c.motif_sans_donnees}</p>}
                  </li>
                ))}
              </ul>
            )}
        <Provenance source="charges_cibles_engins et v_charge_rotations (tonnage retenu D-256) ; 20 dernières rotations" heure={heure} />
      </Panneau>
    </div>
  );
};
