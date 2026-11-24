import { useCallback, useEffect, useState } from 'react';
import { Leaf, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { BandeauNonRepris, Panneau, Provenance } from '../ui/Panneau';
import { EnTetePage } from '../ui/EnTetePage';
import { MessageErreur, SqueletteTableau } from '../ui/Etats';
import { LienVue } from '../ui/LienVue';
import { classesBouton } from '../ui/classesBouton';
import { CELLULE, CONTENEUR_TABLEAU_LIBRE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';

// Environnement (non repris, D-139). Audit des actions D-252 : l'ancien ecran
// Bolt affichait des objectifs et des taux ecrits en dur (« 45/45 chauffeurs
// formes », 58 %, 65 %, 72 %) et quatre boutons sans effet (« Voir les
// incidents », « Generer PDF », « Consulter », « Gerer »). Il ne montre plus
// que le nombre de lignes reellement presentes dans les tables lues, sans
// aucune valeur inventee ; les evenements environnementaux se declarent
// dans Incidents.

const TABLES: { table: string; libelle: string }[] = [
  { table: 'carbon_emissions', libelle: 'Émissions de CO₂ enregistrées' },
  { table: 'sustainability_kpis', libelle: 'Indicateurs de durabilité' },
  { table: 'environmental_incidents', libelle: 'Incidents environnementaux' },
  { table: 'waste_management', libelle: 'Lots de déchets suivis' },
];

const compter = (table: string) => supabase.from(table).select('*', { count: 'exact', head: true });

interface Compte { table: string; libelle: string; nombre: number | null; erreur?: string }

export const ESGTrackingView = () => {
  const [comptes, setComptes] = useState<Compte[] | null>(null);
  const [heure, setHeure] = useState<Date | null>(null);
  const [erreur, setErreur] = useState('');

  const charger = useCallback(async () => {
    setErreur('');
    const res = await Promise.all(TABLES.map(async (t) => {
      const { count, error } = await compter(t.table);
      return { table: t.table, libelle: t.libelle, nombre: error ? null : (count ?? 0), erreur: error?.message };
    }));
    if (res.every((r) => r.erreur)) setErreur('Lecture impossible : aucune des tables n\'a pu être lue.');
    setComptes(res);
    setHeure(new Date());
  }, []);

  useEffect(() => { charger(); }, [charger]);

  return (
    <div className="space-y-6">
      <BandeauNonRepris>
        Retiré du menu (D-139). Les tables carbon_emissions, sustainability_kpis,
        environmental_incidents et waste_management ne sont alimentées par aucune saisie de SIGTB :
        cet écran n'affiche que le nombre de lignes présentes, aucun taux ni objectif. Les événements
        environnementaux se déclarent dans <LienVue vue="incidents">Incidents</LienVue>.
      </BandeauNonRepris>
      <EnTetePage
        titre="Environnement (non repris)"
        sousTitre="Contenu des tables héritées, pour mémoire"
        icone={<Leaf className="h-5 w-5" />}
        actions={<button type="button" onClick={charger} className={classesBouton('secondaire')}><RefreshCw className="h-4 w-4" /> Actualiser</button>}
      />
      <MessageErreur>{erreur}</MessageErreur>
      <Panneau titre="Lignes présentes par table">
        {comptes === null ? <SqueletteTableau lignes={4} colonnes={3} /> : (
          <div className={CONTENEUR_TABLEAU_LIBRE}>
            <table className={TABLEAU}>
              <thead>
                <tr>
                  <th className={ENTETE_COLONNE}>Contenu</th>
                  <th className={ENTETE_COLONNE}>Table</th>
                  <th className={`${ENTETE_COLONNE} text-right`}>Lignes</th>
                </tr>
              </thead>
              <tbody>
                {comptes.map((c) => (
                  <tr key={c.table} className={LIGNE_TABLEAU}>
                    <td className={CELLULE}>{c.libelle}</td>
                    <td className={`${CELLULE} font-mono text-xs text-texte-3`}>{c.table}</td>
                    <td className={`${CELLULE} text-right`}>{c.nombre === null ? <span className="text-danger-texte">Lecture refusée</span> : c.nombre.toLocaleString('fr-FR')}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <Provenance source="Tables héritées de Bolt, compte exact (PostgREST)" heure={heure} />
      </Panneau>
    </div>
  );
};
