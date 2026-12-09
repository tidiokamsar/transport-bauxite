import { useMemo } from 'react';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { TexteErreur } from '../ui/Etats';
import { adresseCanonique, routeDetail } from '../ui/routeur';
import { CELLULE, ENTETE_COLONNE, LIGNE_OUVRABLE, LIGNE_TABLEAU, TABLEAU, ligneOuvrable } from '../ui/tableau';
import { ETATS, estEtat, phaseDe } from './cycle';
import { STATUTS_ADMIN, actionDePiece, estStatutAdmin, type StatutAdmin, type StatutRotation } from './statutAdministratif';
import { EcartsATraiter } from './EcartsRotation';
import type { Voyage } from './types';

// Onglet Ecarts et controles (R7-2) : exceptions du jour (voyages annules,
// interrompus, en litige ou rejetes), rotations dont une piece manque ou un
// controle est ouvert, avec le lien vers la page ou se leve chaque motif, et
// ecarts de rotation (FER) a decider. Lecture : les decisions passent par les
// fonctions serveur des pages ciblees.

const A_SUIVRE: StatutAdmin[] = ['a_controler', 'incomplete', 'interrompue'];

export const ControlesVoyages = ({ voyages, statuts, erreurStatuts, heure, peutEcrire, fiches, nomVehicule, nomChauffeur, ouvrir }: {
  voyages: Voyage[] | null;
  statuts: Map<string, StatutRotation>;
  /** Fiche FR de chaque voyage (v_voyages_fiches) : le motif « FR » mene a la fiche elle-meme. */
  fiches: ReadonlyMap<string, { fiche_id: string }>;
  erreurStatuts: string;
  heure: Date | null;
  peutEcrire: boolean;
  nomVehicule: (id: string | null) => string;
  nomChauffeur: (id: string | null) => string;
  ouvrir: (v: Voyage) => void;
}) => {
  const exceptions = useMemo(() => (voyages ?? []).filter((v) => phaseDe(v.etat) === 'exception'), [voyages]);
  const aSuivre = useMemo(() => (voyages ?? []).filter((v) => {
    const s = statuts.get(v.id)?.statut_administratif;
    return estStatutAdmin(s) && A_SUIVRE.includes(s);
  }), [voyages, statuts]);

  return (
    <div className="space-y-6">
      <Panneau titre={`Rotations à contrôler ou incomplètes${voyages ? ` (${aSuivre.length})` : ''}`}>
        {erreurStatuts && <p role="alert" className="mb-3 rounded-lg bg-attention-doux p-3 text-sm text-attention-texte"><TexteErreur>{erreurStatuts}</TexteErreur></p>}
        {voyages === null ? <p className="text-sm text-texte-3">Lecture…</p> : erreurStatuts ? null : aSuivre.length === 0 ? (
          <SansDonnees message="Aucune rotation à contrôler" detail="Pièces manquantes (FR, ticket CBG, distance, tare) et contrôles ouverts (FER, anomalie de pesée, litige) apparaissent ici." />
        ) : (
          <div className="overflow-x-auto">
            <table className={TABLEAU} aria-label="Rotations à contrôler">
              <thead>
                <tr className="border-b border-bordure text-left text-texte-3">
                  <th className={ENTETE_COLONNE}>Voyage</th>
                  <th className={ENTETE_COLONNE}>Camion · chauffeur</th>
                  <th className={ENTETE_COLONNE}>Statut</th>
                  <th className={ENTETE_COLONNE}>Motifs et action</th>
                  <th className={ENTETE_COLONNE}>Dossier</th>
                </tr>
              </thead>
              <tbody>
                {aSuivre.map((v) => {
                  const st = statuts.get(v.id)!;
                  const motifs = [...(st.pieces_manquantes ?? []), ...(st.controles_ouverts ?? [])];
                  return (
                    <tr key={v.id} className={LIGNE_TABLEAU}>
                      <td className={`${CELLULE} font-semibold text-texte`}>{v.reference}</td>
                      <td className={`${CELLULE} text-texte-2`}>{nomVehicule(v.vehicle_id)} · {nomChauffeur(v.driver_id)}</td>
                      <td className={CELLULE}>{estStatutAdmin(st.statut_administratif) && <Puce teinte={STATUTS_ADMIN[st.statut_administratif].teinte}>{STATUTS_ADMIN[st.statut_administratif].libelle}</Puce>}</td>
                      <td className={CELLULE}>
                        {motifs.length === 0 ? <span className="text-texte-3">—</span> : (
                          <ul className="space-y-1 text-xs">
                            {motifs.map((m) => {
                              const a = actionDePiece(m, { tripId: v.id, vehiculeId: v.vehicle_id, ficheId: fiches.get(v.id)?.fiche_id ?? null });
                              return (
                                <li key={m}>
                                  <span className="text-texte-2">{m}</span>
                                  {a && <> : <a href={adresseCanonique(a.lien)} className="font-semibold text-action hover:underline">{a.libelle}</a></>}
                                </li>
                              );
                            })}
                          </ul>
                        )}
                      </td>
                      <td className={CELLULE}>
                        <a href={routeDetail('trips', v.id, 'dossier')} className="text-sm font-semibold text-action hover:underline">Ouvrir le dossier</a>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
        <Provenance source="v_rotations_statut : pièces manquantes et contrôles ouverts calculés par le serveur (selon vos droits)" heure={heure} />
      </Panneau>

      <Panneau titre={`Exceptions du jour${voyages ? ` (${exceptions.length})` : ''}`}>
        {voyages === null ? <p className="text-sm text-texte-3">Lecture…</p> : exceptions.length === 0 ? (
          <SansDonnees message="Aucune exception" detail="Voyages annulés, interrompus, en litige ou rejetés." />
        ) : (
          <div className="overflow-x-auto">
            <table className={TABLEAU} aria-label="Exceptions du jour">
              <thead>
                <tr className="border-b border-bordure text-left text-texte-3">
                  <th className={ENTETE_COLONNE}>Voyage</th>
                  <th className={ENTETE_COLONNE}>Camion · chauffeur</th>
                  <th className={ENTETE_COLONNE}>État</th>
                  <th className={ENTETE_COLONNE}>Note</th>
                </tr>
              </thead>
              <tbody>
                {exceptions.map((v) => (
                  <tr key={v.id} {...ligneOuvrable(() => ouvrir(v))} className={`${LIGNE_TABLEAU} ${LIGNE_OUVRABLE}`}>
                    <td className={`${CELLULE} font-semibold text-texte`}>{v.reference}</td>
                    <td className={`${CELLULE} text-texte-2`}>{nomVehicule(v.vehicle_id)} · {nomChauffeur(v.driver_id)}</td>
                    <td className={CELLULE}><Puce teinte="rouge">{estEtat(v.etat) ? ETATS[v.etat].libelle : v.etat}</Puce></td>
                    <td className={`${CELLULE} text-texte-2`}>{v.notes ?? '—'}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <Provenance source="état des voyages de la date choisie (motif et auteur au journal du voyage)" heure={heure} />
      </Panneau>

      <EcartsATraiter peutEcrire={peutEcrire} afficherSiVide />
    </div>
  );
};
