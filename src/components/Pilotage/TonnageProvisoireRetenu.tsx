import { useEffect, useState } from 'react';
import { SansDonnees } from '../ui/Panneau';
import { BadgeVerite } from '../ui/Verite';
import { cumuler, jourFr, lireTonnage, nombreTonnage as nombre, SOURCE_TONNAGE, tonnes, type LigneTonnage } from './tonnage';
import { OrigineChiffre } from '../ui/InfoBulle';
import { TexteErreur } from '../ui/Etats';

// Tonnage en deux colonnes (D-149, I7) : « provisoire » = livre ou declare,
// pas encore retenu par le rapprochement ; « retenu » = base de la ligne de
// reconciliation facturable (valeur CBG qui fait foi, D-096). Les deux sont
// disjoints : un voyage n'est compte que dans l'un, une ligne exclue dans
// aucun. Lu dans la vue v_production_tonnage (RLS du lecteur) ; periode,
// source et heure de fraicheur toujours affichees (regle 5).

/** Mention periode, source et fraicheur commune aux ecrans. */
export const MentionTonnage = ({ debut, fin, majLe, heure }: { debut: string; fin: string; majLe: string | null; heure: Date | null }) => (
  <p className="mt-2 text-[11px] text-texte-3">
    Période : {debut === fin ? `journée du ${jourFr(debut)}` : `du ${jourFr(debut)} au ${jourFr(fin)}`} · <OrigineChiffre source={SOURCE_TONNAGE} />
    {' '}· donnée la plus récente : {majLe ? new Date(majLe).toLocaleString('fr-FR') : 'sans données'}
    {heure ? ` · lu à ${heure.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}` : ''}
  </p>
);

/** Deux colonnes provisoire / retenu pour une periode et un site (total), avec le detail jour par jour en option. */
export const TonnageProvisoireRetenu = ({ debut, fin, site = '', parJour = false }: { debut: string; fin: string; site?: string; parJour?: boolean }) => {
  const [lignes, setLignes] = useState<LigneTonnage[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  useEffect(() => {
    let actif = true;
    setLignes(null);
    lireTonnage(debut, fin, site, ['total']).then((r) => {
      if (!actif) return;
      setLignes(r.lignes); setErreur(r.erreur); setHeure(new Date());
    });
    return () => { actif = false; };
  }, [debut, fin, site]);

  if (erreur) return <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>;
  if (lignes === null) return <p role="status" className="text-sm text-texte-3">Chargement du tonnage…</p>;
  if (lignes.length === 0) return <SansDonnees message="Aucun voyage livré" detail="Aucun voyage livré, accepté, clôturé ou en litige sur la période pour votre périmètre." />;

  const [t] = cumuler(lignes, () => 'total', () => 'Total');
  const jours = parJour ? cumuler(lignes, (l) => l.jour, (l) => jourFr(l.jour)).sort((a, b) => a.cle.localeCompare(b.cle)) : [];
  return (
    <div data-testid="tonnage-provisoire-retenu">
      <div className="grid gap-3 sm:grid-cols-2">
        <div className="rounded-lg border border-attention-point/40 bg-attention-doux/60 p-3">
          <div className="flex items-center justify-between gap-2"><span className="text-sm font-semibold text-texte-2">Provisoire</span><BadgeVerite niveau="provisoire" libelle="Non définitif" /></div>
          <p className="mt-1 text-2xl font-black tabular-nums text-texte">{tonnes(t.provisoires)}</p>
          <p className="text-xs text-texte-2">{t.voyagesProvisoires} voyage(s) livré(s) ou déclaré(s), pas encore retenu(s) par le rapprochement.</p>
        </div>
        <div className="rounded-lg border border-succes-point/40 bg-succes-doux/60 p-3">
          <div className="flex items-center justify-between gap-2"><span className="text-sm font-semibold text-texte-2">Retenu</span><BadgeVerite niveau="valide" libelle="Base facturable" /></div>
          <p className="mt-1 text-2xl font-black tabular-nums text-texte">{t.retenuLisible ? tonnes(t.retenues) : 'Non visible'}</p>
          <p className="text-xs text-texte-2">{t.retenuLisible
            ? `${t.voyagesRetenus} voyage(s) sur une ligne de réconciliation facturable (valeur CBG qui fait foi).`
            : 'Vos droits ne permettent pas de lire la réconciliation : les voyages déjà retenus sont comptés dans le provisoire.'}</p>
        </div>
      </div>
      <p className="mt-2 text-xs text-texte-2">{t.voyages} voyage(s) livré(s) · {t.exclus} exclu(s) par la réconciliation (comptés nulle part) · {t.sansPoids} sans poids (aucune valeur estimée).</p>
      {parJour && jours.length > 0 && (
        <div className="mt-3 overflow-x-auto">
          <table className="w-full text-sm" aria-label="Tonnage provisoire et retenu par jour">
            <thead><tr className="border-b border-bordure text-left text-texte-3">
              <th className="py-2 pr-3">Jour</th><th className="py-2 pr-3 text-right">Provisoire (t)</th><th className="py-2 pr-3 text-right">Retenu (t)</th>
              <th className="py-2 pr-3 text-right">Voyages</th><th className="py-2 pr-3 text-right">Exclus</th><th className="py-2 text-right">Sans poids</th>
            </tr></thead>
            <tbody>{jours.map((j) => (
              <tr key={j.cle} className="border-b border-bordure">
                <td className="py-1.5 pr-3">{j.libelle}</td>
                <td className="py-1.5 pr-3 text-right">{j.provisoires === null ? '—' : nombre.format(j.provisoires)}</td>
                <td className="py-1.5 pr-3 text-right">{!j.retenuLisible ? 'non visible' : j.retenues === null ? '—' : nombre.format(j.retenues)}</td>
                <td className="py-1.5 pr-3 text-right">{j.voyages}</td><td className="py-1.5 pr-3 text-right">{j.exclus}</td><td className="py-1.5 text-right">{j.sansPoids}</td>
              </tr>
            ))}</tbody>
          </table>
        </div>
      )}
      <MentionTonnage debut={debut} fin={fin} majLe={t.majLe} heure={heure} />
    </div>
  );
};
