import { useMemo } from 'react';
import { ArrowRight } from 'lucide-react';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { TexteErreur } from '../ui/Etats';
import { adresseCanonique } from '../ui/routeur';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { CLASSES } from '../Fiches/pesee';
import { estLivre, lireVoyage } from './chaineTonnages';
import { useSourcesChaine } from './sourcesChaine';
import type { Voyage } from './types';

// Onglet Tickets CBG (R7-2) : pour chaque voyage livre du jour, le ticket CBG,
// le net officiel, la classe du rapprochement, le releve KOGON (controle) et le
// tonnage retenu, lus aux memes sources que la chaine des tonnages. Lecture
// seule : l'import, le rapprochement et les anomalies restent dans Pesee CBG.

const tonnes = new Intl.NumberFormat('fr-FR', { maximumFractionDigits: 3 });
const t = (v: number | null) => (v === null ? <span className="text-texte-3">—</span> : `${tonnes.format(v)} t`);

export const TicketsVoyages = ({ voyages, nomVehicule, ouvrir }: {
  voyages: Voyage[] | null;
  nomVehicule: (id: string | null) => string;
  ouvrir: (v: Voyage) => void;
}) => {
  const livres = useMemo(() => (voyages ?? []).filter((v) => estLivre(v.etat)), [voyages]);
  const { sources, erreur, heure } = useSourcesChaine(livres.map((v) => v.id));
  const lisible = sources ? sources.retenus.every((r) => r.retenu_lisible !== false) : true;

  return (
    <Panneau titre="Tickets CBG des voyages livrés"
      action={<a href={adresseCanonique('#/tickets-cbg')} className="inline-flex items-center gap-1 text-sm font-semibold text-action hover:underline">Ouvrir la pesée CBG <ArrowRight className="h-4 w-4" /></a>}>
      <p className="mb-3 text-sm text-texte-2">Le ticket CBG fait foi ; le relevé KOGON est un contrôle. L'import des relevés, le rapprochement et le traitement des anomalies se font dans Pesée CBG.</p>
      {erreur && <p role="alert" className="mb-3 rounded-lg bg-attention-doux p-3 text-sm text-attention-texte"><TexteErreur>{`Tickets indisponibles : ${erreur}`}</TexteErreur></p>}
      {voyages === null ? <p className="text-sm text-texte-3">Lecture…</p> : livres.length === 0 ? (
        <SansDonnees message="Aucun voyage livré à cette date" />
      ) : sources === null && !erreur ? <p className="text-sm text-texte-3">Lecture…</p> : (
        <div className="overflow-x-auto">
          <table className={TABLEAU} aria-label="Tickets CBG des voyages livrés">
            <thead>
              <tr className="border-b border-bordure text-left text-texte-3">
                <th className={ENTETE_COLONNE}>Voyage</th>
                <th className={ENTETE_COLONNE}>Camion</th>
                <th className={ENTETE_COLONNE}>Ticket CBG</th>
                <th className={`${ENTETE_COLONNE} text-right`}>Net officiel CBG</th>
                <th className={ENTETE_COLONNE}>Rapprochement</th>
                <th className={`${ENTETE_COLONNE} text-right`}>Déclaré KOGON</th>
                <th className={`${ENTETE_COLONNE} text-right`}>Retenu</th>
              </tr>
            </thead>
            <tbody>
              {livres.map((v) => {
                const l = sources ? lireVoyage(v.id, sources) : null;
                const classe = l?.classes?.find((c) => c !== 'concordant') ?? (l?.classes?.length ? 'concordant' : null);
                return (
                  <tr key={v.id} onClick={() => ouvrir(v)} className={`${LIGNE_TABLEAU} cursor-pointer`}>
                    <td className={`${CELLULE} font-semibold text-texte`}>{v.reference}</td>
                    <td className={`${CELLULE} text-texte-2`}>{nomVehicule(v.vehicle_id)}</td>
                    <td className={CELLULE}>{l?.ticket ?? <Puce teinte="orange">Ticket absent</Puce>}</td>
                    <td className={`${CELLULE} text-right`}>
                      {t(l?.net ?? null)}
                      {l?.origineNet === 'ticket' && <span className="block text-xs text-texte-3">ticket saisi, relevé non rapproché</span>}
                    </td>
                    <td className={CELLULE}>
                      {classe ? <Puce teinte={CLASSES[classe]?.teinte ?? 'gris'}>{CLASSES[classe]?.libelle ?? classe}</Puce> : <span className="text-texte-3">Non rapproché</span>}
                    </td>
                    <td className={`${CELLULE} text-right italic text-texte-2`}>{t(l?.declare ?? null)}</td>
                    <td className={`${CELLULE} text-right`}>{lisible ? t(l?.retenu ?? null) : <span className="text-xs text-texte-3">non lisible</span>}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
      <Provenance source="v_rapprochements_pesee_courants (relevé non annulé), v_tickets_pesee_cbg_effectifs, v_releves_terrain_kogon_effectifs, v_tonnage_voyages ; selon vos droits" heure={heure} />
    </Panneau>
  );
};
