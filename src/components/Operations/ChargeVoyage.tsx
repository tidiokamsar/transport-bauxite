import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { formatNombre } from '../Dashboard/indicateurs';
import { COLONNES_CHARGE, VUE_CHARGE, formatEcart, formatTaux, sensEcart, type ChargeRotation } from './chargeRotation';
import { TexteErreur } from '../ui/Etats';

// Encart « Charge de la rotation » (D-234) : tonnage retenu compare a la charge
// cible de l'engin a la date du voyage ; provisoire a part ; absent = sans donnees.

const TEINTE = { sous: 'orange', sur: 'rouge', egal: 'vert' } as const;
const LIBELLE = { sous: 'Sous la cible', sur: 'Au-dessus de la cible', egal: 'Égal à la cible' } as const;

export const LigneCharge = ({ c }: { c: ChargeRotation }) => {
  const sens = sensEcart(c.ecart_tonnes);
  return (
    <dl className="grid grid-cols-2 gap-x-4 gap-y-1 text-sm sm:grid-cols-4">
      <dt className="text-texte-3">Charge cible</dt>
      <dd className="font-semibold">{c.charge_cible_tonnes !== null ? `${formatNombre(Number(c.charge_cible_tonnes), 2)} t` : 'Non saisie'}</dd>
      <dt className="text-texte-3">Tonnage retenu</dt>
      <dd className="font-semibold">{c.tonnes_retenues !== null ? `${formatNombre(Number(c.tonnes_retenues), 2)} t` : 'Sans données'}</dd>
      <dt className="text-texte-3">Écart (retenu)</dt>
      <dd className="font-semibold">{formatEcart(c.ecart_tonnes) ?? 'Sans données'} {sens && <Puce teinte={TEINTE[sens]}>{LIBELLE[sens]}</Puce>}</dd>
      <dt className="text-texte-3">Taux de charge</dt>
      <dd className="font-semibold">{formatTaux(c.taux_pct) ?? 'Sans données'}</dd>
      {c.tonnes_provisoires !== null && c.tonnes_retenues === null && (
        <>
          <dt className="text-texte-3">Provisoire (non retenu)</dt>
          <dd>{formatNombre(Number(c.tonnes_provisoires), 2)} t{c.taux_provisoire_pct !== null ? ` · ${formatTaux(c.taux_provisoire_pct)} · ${formatEcart(c.ecart_provisoire_tonnes)}` : ''}</dd>
        </>
      )}
    </dl>
  );
};

export const ChargeVoyage = ({ tripId }: { tripId: string }) => {
  const [ligne, setLigne] = useState<ChargeRotation | null | undefined>(undefined);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  useEffect(() => {
    let actif = true;
    supabase.from(VUE_CHARGE).select(COLONNES_CHARGE).eq('trip_id', tripId).maybeSingle().then(({ data, error }) => {
      if (!actif) return;
      setErreur(error ? `Charge indisponible : ${error.message}` : '');
      setLigne(error ? null : ((data ?? null) as unknown as ChargeRotation | null));
      setHeure(new Date());
    });
    return () => { actif = false; };
  }, [tripId]);

  return (
    <Panneau titre="Charge de la rotation">
      {erreur && <p role="alert" className="mb-2 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {ligne === undefined ? <p role="status" className="text-sm text-texte-3">Chargement…</p>
        : ligne === null ? <SansDonnees message="Sans données" detail="La charge se lit une fois la rotation livrée." />
          : (
            <>
              <LigneCharge c={ligne} />
              {ligne.motif_sans_donnees && <p className="mt-2 text-xs text-texte-3">{ligne.motif_sans_donnees}</p>}
            </>
          )}
      <Provenance source="v_charge_rotations (tonnage retenu D-256, charge cible de l'engin à la date du voyage)" heure={heure} />
    </Panneau>
  );
};
