import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { CELLULE, CONTENEUR_TABLEAU_LIBRE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';
import {
  formatHeures, libelleClasse, libelleImputation, parCamion, parClasse, parImputation, type LigneTempsPoste,
} from './categoriesTemps';

// Rapport de poste par categorie de temps (D-231, rang 10 du benchmark) :
// temps de chaque camion ventile par classe et imputation, par la fonction
// serveur `rapport_temps_poste` ; arrets declares du poste (`v_arrets_terrain`),
// ouverts ou fermes. Chaque chiffre expose periode, source, couverture et
// heure de calcul (CDC 8). Le temps sans source est « non renseigné ».

interface Arret {
  id: string; code: string | null; libelle: string | null; classe: string | null; imputation: string | null;
  immatriculation: string | null; chauffeur_nom: string | null; trip_reference: string | null;
  debut_le: string; fin_le: string | null; etat: 'ouvert' | 'ferme'; duree_s: number | null;
  statut: string; emetteur_type: string | null;
}

const heure = (d: string) => new Date(d).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' });
const STATUT_ARRET: Record<string, { libelle: string; teinte: 'gris' | 'vert' | 'rouge' | 'orange' }> = {
  a_qualifier: { libelle: 'À qualifier', teinte: 'orange' },
  qualifie: { libelle: 'Qualifié', teinte: 'vert' },
  rejete: { libelle: 'Rejeté', teinte: 'rouge' },
  doublon: { libelle: 'Doublon', teinte: 'gris' },
};

export const TempsPoste = ({ posteId, siteId }: { posteId: string; siteId: string }) => {
  const [lignes, setLignes] = useState<LigneTempsPoste[] | null>(null);
  const [arrets, setArrets] = useState<Arret[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [lu, setLu] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    setErreur('');
    const r = await supabase.rpc('rapport_temps_poste', { p_poste: posteId });
    if (r.error) { setErreur(r.error.message); setLignes([]); setArrets([]); return; }
    const l = (r.data as LigneTempsPoste[] | null) ?? [];
    setLignes(l);
    setLu(new Date());
    if (l.length === 0) { setArrets([]); return; }
    const a = await supabase.from('v_arrets_terrain')
      .select('id, code, libelle, classe, imputation, immatriculation, chauffeur_nom, trip_reference, debut_le, fin_le, etat, duree_s, statut, emetteur_type')
      .eq('site_id', siteId).lt('debut_le', l[0].compte_jusqu_a).or(`fin_le.is.null,fin_le.gt.${l[0].poste_debut}`)
      .order('debut_le');
    if (a.error) setErreur(a.error.message);
    setArrets((a.data as Arret[] | null) ?? []);
  }, [posteId, siteId]);
  useEffect(() => { charger(); }, [charger]);

  if (lignes === null) return <p className="text-sm">Chargement…</p>;
  const camions = parCamion(lignes);
  const premiere = lignes[0];

  return (
    <div className="space-y-4">
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {camions.length === 0 ? (
        <SansDonnees message="Sans données" detail="Aucun camion à l'équipe, aucune rotation ni aucun arrêt sur ce poste, ou poste non commencé." />
      ) : (
        <>
          <Panneau titre="Ensemble du poste par imputation">
            <ul className="flex flex-wrap gap-3 text-sm">
              {parImputation(lignes).map((c) => (
                <li key={c.cle} className="rounded-lg border border-bordure px-3 py-2"><span className="text-texte-3">{c.libelle}</span> <strong>{formatHeures(c.heures)}</strong></li>
              ))}
            </ul>
            <p className="mt-2 text-xs text-texte-3">Imputation du catalogue des codes (Administration, Référentiels) ; « À définir » tant que l'administrateur ne l'a pas saisie. Le temps non renseigné n'est imputé à personne.</p>
          </Panneau>
          {camions.map((c) => (
            <Panneau key={c.vehicle_id} titre={`${c.immatriculation} · ${formatHeures(c.heures_poste)} comptées`}
              action={<Puce teinte={c.fiabilite === 'complete' ? 'vert' : 'orange'}>Couverture {c.couverture_pct ?? 0} %</Puce>}>
              <div className="mb-3 flex flex-wrap gap-2 text-sm">
                {parClasse(c.lignes).map((k) => (
                  <span key={k.cle} className="rounded-lg bg-surface-2 px-2 py-1">{k.libelle} : <strong>{formatHeures(k.heures)}</strong></span>
                ))}
              </div>
              <div className={CONTENEUR_TABLEAU_LIBRE}>
                <table className={TABLEAU}>
                  <thead><tr>
                    <th className={ENTETE_COLONNE}>Code</th><th className={ENTETE_COLONNE}>Classe</th><th className={ENTETE_COLONNE}>Imputation</th>
                    <th className={ENTETE_COLONNE}>Durée</th><th className={ENTETE_COLONNE}>Part</th><th className={ENTETE_COLONNE}>Source</th>
                  </tr></thead>
                  <tbody>
                    {c.lignes.map((l) => (
                      <tr key={`${l.code ?? 'nr'}-${l.nature}`} className={LIGNE_TABLEAU}>
                        <td className={CELLULE}>{l.code ? <><span className="font-mono">{l.code}</span> {l.code_libelle}</> : 'Non renseigné'}</td>
                        <td className={CELLULE}>{libelleClasse(l.classe)}</td>
                        <td className={CELLULE}>{libelleImputation(l.imputation)}</td>
                        <td className={CELLULE}>{formatHeures(l.heures)}</td>
                        <td className={CELLULE}>{l.part_pct ?? '-'} %</td>
                        <td className={`${CELLULE} text-xs`}>{l.source}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
              <p className="mt-2 text-xs text-texte-3">Fiabilité : {c.fiabilite}.</p>
            </Panneau>
          ))}
        </>
      )}

      <Panneau titre="Arrêts déclarés sur le site pendant le poste">
        {arrets === null ? <p className="text-sm">Chargement…</p> : arrets.length === 0 ? <SansDonnees message="Aucun arrêt déclaré" /> : (
          <div className={CONTENEUR_TABLEAU_LIBRE}>
            <table className={TABLEAU}>
              <thead><tr>
                <th className={ENTETE_COLONNE}>Camion</th><th className={ENTETE_COLONNE}>Code</th><th className={ENTETE_COLONNE}>Début</th>
                <th className={ENTETE_COLONNE}>Fin</th><th className={ENTETE_COLONNE}>Déclaré par</th><th className={ENTETE_COLONNE}>Qualification</th>
              </tr></thead>
              <tbody>
                {arrets.map((a) => (
                  <tr key={a.id} className={LIGNE_TABLEAU}>
                    <td className={CELLULE}>{a.immatriculation ?? 'Camion'}{a.trip_reference ? <span className="block text-xs text-texte-3">{a.trip_reference}</span> : null}</td>
                    <td className={CELLULE}><span className="font-mono">{a.code}</span> {a.libelle}<span className="block text-xs text-texte-3">{libelleClasse(a.classe)}</span></td>
                    <td className={CELLULE}>{heure(a.debut_le)}</td>
                    <td className={CELLULE}>{a.etat === 'ouvert' ? <Puce teinte="orange">En cours</Puce> : <>{heure(a.fin_le as string)} ({formatHeures((a.duree_s ?? 0) / 3600)})</>}</td>
                    <td className={CELLULE}>{a.emetteur_type === 'compte' ? 'Compte' : 'Tablette'}{a.chauffeur_nom ? ` · ${a.chauffeur_nom}` : ''}</td>
                    <td className={CELLULE}><Puce teinte={STATUT_ARRET[a.statut]?.teinte ?? 'gris'}>{STATUT_ARRET[a.statut]?.libelle ?? a.statut}</Puce></td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <p className="mt-2 text-xs text-texte-3">Un arrêt est un événement à qualifier : il se qualifie ou se rejette depuis la file des événements. Un arrêt en cours n'a pas de durée et n'entre pas dans le rapport.</p>
      </Panneau>

      {premiere && (
        <Provenance source={`fonction rapport_temps_poste (${premiere.periode} ; calculé ${new Date(premiere.calcule_le).toLocaleString('fr-FR')}) ; vue v_arrets_terrain`} heure={lu} />
      )}
    </div>
  );
};
