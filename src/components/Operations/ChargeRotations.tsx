import { useCallback, useEffect, useMemo, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { PageListe } from '../ui/PageListe';
import { Provenance, Puce } from '../ui/Panneau';
import { lire } from '../ui/lecture';
import { naviguer, routeDetail } from '../ui/routeur';
import { formatNombre } from '../Dashboard/indicateurs';
import { COLONNES_CHARGE, VUE_CHARGE, formatEcart, formatTaux, sensEcart, type ChargeRotation } from './chargeRotation';

// Page « Charge par rotation » (D-234) : une ligne par rotation livree de la
// periode, tonnage retenu (D-256) contre la charge cible de l'engin a la date du
// voyage. Provisoire en colonne separee ; sans cible ou sans tonnage = « Sans
// données » avec le motif du serveur. Lecture seule (droits et perimetre du lecteur).

const CHAMP = 'rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm';
const iso = (d: Date) => d.toISOString().slice(0, 10);
const t = (v: number | null) => (v === null ? null : `${formatNombre(Number(v), 2)} t`);
const SENS = { sous: { teinte: 'orange', texte: 'Sous la cible' }, sur: { teinte: 'rouge', texte: 'Au-dessus' }, egal: { teinte: 'vert', texte: 'Égal' } } as const;

export const ChargeRotations = () => {
  const [debut, setDebut] = useState(() => iso(new Date(Date.now() - 30 * 86400000)));
  const [fin, setFin] = useState(() => iso(new Date()));
  const [lignes, setLignes] = useState<ChargeRotation[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(() => {
    setLignes(null);
    lire<ChargeRotation>(supabase.from(VUE_CHARGE).select(COLONNES_CHARGE).gte('jour', debut).lte('jour', fin)
      .order('jour', { ascending: false }).limit(5000), 'charge par rotation')
      .then((r) => { setLignes(r.lignes); setErreur(r.erreur); setHeure(new Date()); });
  }, [debut, fin]);
  useEffect(() => { charger(); }, [charger]);

  const engins = useMemo(() => [...new Set((lignes ?? []).map((l) => l.immatriculation).filter((x): x is string => !!x))].sort()
    .map((v) => ({ valeur: v, libelle: v })), [lignes]);
  const synthese = useMemo(() => {
    const avec = (lignes ?? []).filter((l) => l.taux_pct !== null);
    if (!lignes || lignes.length === 0) return null;
    const moyen = avec.length ? avec.reduce((s, l) => s + Number(l.taux_pct), 0) / avec.length : null;
    return (
      <p className="text-sm text-texte-2">
        {lignes.length} rotation(s) livrée(s) · {avec.length} comparée(s) à une charge cible sur le tonnage retenu
        {moyen !== null ? ` · taux moyen ${formatTaux(moyen)}` : ' · taux moyen : sans données'}
      </p>
    );
  }, [lignes]);

  return (
    <PageListe<ChargeRotation>
      vue="operations-charge" titre="Charge par rotation"
      sousTitre={(
        <span className="flex flex-wrap items-center gap-2">
          Du <input type="date" value={debut} onChange={(e) => setDebut(e.target.value)} className={CHAMP} aria-label="Début de période" />
          au <input type="date" value={fin} onChange={(e) => setFin(e.target.value)} className={CHAMP} aria-label="Fin de période" />
        </span>
      )}
      lignes={lignes} erreur={erreur} cle={(l) => l.trip_id} libelleOuverture={(l) => `Voyage ${l.reference}`}
      ouvrir={(l) => naviguer(routeDetail('trips', l.trip_id))}
      synthese={synthese}
      colonnes={[
        { id: 'jour', libelle: 'Date', valeur: (l) => l.jour },
        { id: 'voyage', libelle: 'Voyage', valeur: (l) => l.reference },
        { id: 'engin', libelle: 'Engin', valeur: (l) => l.immatriculation },
        { id: 'cible', libelle: 'Charge cible (t)', valeur: (l) => l.charge_cible_tonnes, rendu: (l) => t(l.charge_cible_tonnes) ?? 'Non saisie' },
        { id: 'retenu', libelle: 'Retenu (t)', valeur: (l) => l.tonnes_retenues, rendu: (l) => t(l.tonnes_retenues) ?? 'Sans données' },
        { id: 'ecart', libelle: 'Écart (t)', valeur: (l) => l.ecart_tonnes, rendu: (l) => {
          const s = sensEcart(l.ecart_tonnes);
          return s ? <span className="inline-flex items-center gap-2">{formatEcart(l.ecart_tonnes)} <Puce teinte={SENS[s].teinte}>{SENS[s].texte}</Puce></span> : 'Sans données';
        } },
        { id: 'taux', libelle: 'Taux (%)', valeur: (l) => l.taux_pct, rendu: (l) => formatTaux(l.taux_pct) ?? 'Sans données' },
        { id: 'provisoire', libelle: 'Provisoire (t)', valeur: (l) => (l.tonnes_retenues === null ? l.tonnes_provisoires : null),
          rendu: (l) => (l.tonnes_retenues === null && l.tonnes_provisoires !== null ? `${t(l.tonnes_provisoires)}${l.taux_provisoire_pct !== null ? ` (${formatTaux(l.taux_provisoire_pct)})` : ''}` : 'Aucun') },
        { id: 'motif', libelle: 'Motif', valeur: (l) => l.motif_sans_donnees },
        { id: 'source', libelle: 'Source du tonnage', valeur: (l) => l.source_tonnage, masquee: true },
        { id: 'cible_depuis', libelle: 'Cible applicable depuis', valeur: (l) => l.charge_cible_depuis, masquee: true },
      ]}
      filtres={[
        { id: 'engin', libelle: 'Engin', options: engins, correspond: (l, v) => l.immatriculation === v },
        { id: 'comparaison', libelle: 'Comparaison', options: [
          { valeur: 'comparee', libelle: 'Comparée (retenu et cible)' }, { valeur: 'sans_cible', libelle: 'Charge cible non saisie' },
          { valeur: 'sans_retenu', libelle: 'Tonnage non retenu' }],
        correspond: (l, v) => (v === 'comparee' ? l.taux_pct !== null : v === 'sans_cible' ? l.charge_cible_tonnes === null : l.tonnes_retenues === null) },
      ]}
      nomExport={`charge-rotations-${debut}-${fin}`}
      vide={{ message: 'Aucune rotation livrée sur la période', detail: 'La charge se lit sur les rotations livrées, acceptées, clôturées ou contestées visibles avec vos droits.' }}
      provenance={<Provenance source="v_charge_rotations : tonnage retenu (v_tonnage_voyages, D-256) / charge cible de l'engin (charges_cibles_engins, D-234) ; 5000 lignes au plus" heure={heure} />}
      onActualiser={charger}
    />
  );
};
