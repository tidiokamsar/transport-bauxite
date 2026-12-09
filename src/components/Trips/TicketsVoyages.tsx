import { useMemo } from 'react';
import { ArrowRight } from 'lucide-react';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { TexteErreur } from '../ui/Etats';
import { adresseCanonique } from '../ui/routeur';
import { CELLULE, ENTETE_COLONNE, LIGNE_OUVRABLE, LIGNE_TABLEAU, TABLEAU, ligneOuvrable } from '../ui/tableau';
import { CLASSES } from '../Fiches/pesee';
import { estLivre, lireVoyage } from './chaineTonnages';
import { useSourcesChaine } from './sourcesChaine';
import type { Voyage } from './types';

// Onglet Tickets CBG (R7-2) : pour chaque voyage livre du jour, le ticket CBG,
// le net officiel (ligne du releve officiel CBG seulement, D-081), la classe du
// rapprochement, le releve KOGON (controle) et le tonnage retenu, lus aux
// memes sources que la chaine des tonnages. Sans ligne du releve CBG, le ticket
// saisi par l'agent KOGON est montre comme provisoire, jamais comme officiel.
// Lecture seule : l'import, le rapprochement et les anomalies restent dans Pesee CBG.

const tonnes = new Intl.NumberFormat('fr-FR', { maximumFractionDigits: 3 });
const t = (v: number | null) => (v === null ? <span className="text-texte-3">—</span> : `${tonnes.format(v)} t`);

export const TicketsVoyages = ({ voyages, relu, nomVehicule, ouvrir }: {
  voyages: Voyage[] | null;
  /** Heure de la derniere lecture des voyages : les sources sont relues avec elle. */
  relu: Date | null;
  nomVehicule: (id: string | null) => string;
  ouvrir: (v: Voyage) => void;
}) => {
  const livres = useMemo(() => (voyages ?? []).filter((v) => estLivre(v.etat)), [voyages]);
  const { sources, erreur, heure } = useSourcesChaine(livres.map((v) => v.id), relu);
  const lisible = sources ? sources.retenus.every((r) => r.retenu_lisible !== false) : true;

  return (
    <Panneau titre="Tickets CBG des voyages livrés"
      action={<a href={adresseCanonique('#/tickets-cbg')} className="inline-flex items-center gap-1 text-sm font-semibold text-action hover:underline">Ouvrir la pesée CBG <ArrowRight className="h-4 w-4" /></a>}>
      <p className="mb-3 text-sm text-texte-2">Le relevé officiel CBG fait foi ; le relevé KOGON et le ticket saisi par l'agent sont des contrôles. L'import des relevés, le rapprochement et le traitement des anomalies se font dans Pesée CBG.</p>
      {erreur && <p role="alert" className="mb-3 rounded-lg bg-attention-doux p-3 text-sm text-attention-texte"><TexteErreur>{`Tickets indisponibles : ${erreur}`}</TexteErreur></p>}
      {voyages === null ? <p className="text-sm text-texte-3">Lecture…</p> : livres.length === 0 ? (
        <SansDonnees message="Aucun voyage livré à cette date" />
      ) : sources === null ? (erreur ? null : <p className="text-sm text-texte-3">Lecture…</p>) : (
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
                const l = lireVoyage(v.id, sources);
                const classe = l.classes?.find((c) => c !== 'concordant') ?? (l.classes?.length ? 'concordant' : null);
                return (
                  <tr key={v.id} {...ligneOuvrable(() => ouvrir(v))} className={`${LIGNE_TABLEAU} ${LIGNE_OUVRABLE}`}>
                    <td className={`${CELLULE} font-semibold text-texte`}>{v.reference}</td>
                    <td className={`${CELLULE} text-texte-2`}>{nomVehicule(v.vehicle_id)}</td>
                    <td className={CELLULE}>
                      {l.ticket ?? <Puce teinte="orange">Ticket absent</Puce>}
                      {l.ticketSaisi && l.ticket && <span className="block text-xs text-texte-3">saisi par KOGON</span>}
                    </td>
                    <td className={`${CELLULE} text-right`}>
                      {l.classes !== null ? t(l.net) : <span className="text-texte-3">Relevé CBG non reçu</span>}
                      {l.ticketSaisi?.net != null && <span className="block text-xs italic text-texte-3">ticket saisi : {tonnes.format(l.ticketSaisi.net)} t, provisoire</span>}
                    </td>
                    <td className={CELLULE}>
                      {classe ? <Puce teinte={CLASSES[classe]?.teinte ?? 'gris'}>{CLASSES[classe]?.libelle ?? classe}</Puce> : <span className="text-texte-3">Non rapproché</span>}
                    </td>
                    <td className={`${CELLULE} text-right italic text-texte-2`}>{t(l.declare)}</td>
                    <td className={`${CELLULE} text-right`}>{lisible ? t(l.retenu) : <span className="text-xs text-texte-3">non lisible</span>}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
      <Provenance source="v_rapprochements_pesee_courants (ligne du relevé CBG non annulé), v_tickets_pesee_cbg_effectifs (ticket saisi, provisoire), v_releves_terrain_kogon_effectifs, v_tonnage_voyages ; selon vos droits" heure={heure} />
    </Panneau>
  );
};
