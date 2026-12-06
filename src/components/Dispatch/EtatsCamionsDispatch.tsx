import { EtatOperationnelDetaille } from '../Carte/EtatOperationnel';
import { LIBELLES_STATUT_FLOTTE, libelleEtatOperationnel, type EtatCalcule } from '../Carte/carte';
import { MessageErreur } from '../ui/Etats';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { camionRefuseParServeur, etatNonAffectable, type Engin } from './recommandation';

// Etat operationnel calcule (D-277) de chaque camion du site de chargement,
// lu dans v_etats_flotte : puce, motif, heure « depuis », statut de flotte a
// part, et raison d'exclusion de la recommandation. Lecture seule ; le
// serveur refuse de toute facon l'affectation d'un camion bloque.

const statutFlotte = (s: string | null | undefined) => (s ? LIBELLES_STATUT_FLOTTE[s] ?? s : 'non renseigné');

const raisonExclusion = (c: Engin, e: EtatCalcule | undefined, immobilises: Set<string>, datePassee: boolean): string | null => {
  if (etatNonAffectable(e?.etat)) {
    return `exclu : ${libelleEtatOperationnel(e?.etat)}${camionRefuseParServeur(e, datePassee) ? '' : ' (affectation non refusée par le serveur)'}`;
  }
  if (immobilises.has(c.id)) return 'exclu : immobilisation ouverte';
  if (c.status !== 'active') return `exclu : statut de flotte « ${statutFlotte(c.status)} »`;
  return null;
};

export const EtatsCamionsDispatch = ({ camions, etats, immobilises, erreur, heure, datePassee = false }: {
  /** Camions du site de chargement (ou sans site), hors vendus. */
  camions: Engin[];
  /** Etat calcule par camion ; undefined = non lu. */
  etats: Map<string, EtatCalcule> | undefined;
  immobilises: Set<string>;
  erreur: string;
  heure: Date | null;
  /** Date du Dispatch passee : blocage HSE et statut absent ne sont pas refuses par le serveur (D-277). */
  datePassee?: boolean;
}) => (
  <Panneau titre={`État opérationnel des camions du site (${camions.length})`}>
    {erreur && <MessageErreur className="mb-3">{erreur}</MessageErreur>}
    {camions.length === 0 ? <SansDonnees message="Sans données" detail="Aucun camion rattaché à ce site ni sans site." /> : (
      <div className="overflow-x-auto">
        <table className={TABLEAU}>
          <thead>
            <tr className="border-b border-bordure text-left text-texte-3">
              <th className={ENTETE_COLONNE}>Camion</th>
              <th className={ENTETE_COLONNE}>État opérationnel (calculé)</th>
              <th className={ENTETE_COLONNE}>Statut de flotte</th>
              <th className={ENTETE_COLONNE}>Recommandation</th>
            </tr>
          </thead>
          <tbody>
            {camions.map((c) => {
              const e = etats?.get(c.id);
              const exclusion = raisonExclusion(c, e, immobilises, datePassee);
              return (
                <tr key={c.id} className={`${LIGNE_TABLEAU} align-top`}>
                  <td className={`${CELLULE} font-semibold text-texte`}>{c.registration}</td>
                  <td className={CELLULE}>{etats ? <EtatOperationnelDetaille etat={e?.etat} depuis={e?.depuis} motif={e?.motif} /> : <span className="text-texte-3">non lu</span>}</td>
                  <td className={`${CELLULE} text-texte-2`}>{statutFlotte(c.status)}</td>
                  <td className={CELLULE}>{exclusion ? <Puce teinte="rouge">{exclusion}</Puce> : <Puce teinte="vert">proposable</Puce>}</td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
    )}
    <Provenance source="v_etats_flotte (état calculé par le serveur, D-277 : immobilisation, blocage HSE, état inconnu, statut de flotte, arrêt, rotation, poste, voyage affecté) ; vehicles (statut de flotte)" heure={heure} />
  </Panneau>
);
