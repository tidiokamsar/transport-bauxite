import { useCallback, useEffect, useMemo, useState } from 'react';
import { ParcoursCarburant } from './ParcoursCarburant';
import { Download, Fuel, Gauge, Scale, Wallet } from 'lucide-react';
import { TuileIndicateur } from '../ui/TuileIndicateur';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, SansDonnees } from '../ui/Panneau';
import { formatNombre } from '../Dashboard/indicateurs';
import { buildCSV } from '../../lib/exports';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TitreModule } from '../ui/TitreModule';

// Analyse carburant sur donnees reelles (D-030) : pleins saisis (fiches
// carburant, transactions), tonnes livrees, heures pointees. Remplace le
// tableau de bord Bolt qui lisait des tables sans producteur et affichait
// des references fixes. Une valeur non calculable reste vide.

interface Conso {
  vehicle_id: string; litres: number; cout: number | null; pleins: number; tonnes: number | null; voyages: number;
  heures_marche: number | null; litres_par_tonne: number | null; litres_par_heure: number | null;
}

const moisCourant = () => new Date().toISOString().slice(0, 7);
const bornes = (mois: string) => {
  const [a, m] = mois.split('-').map(Number);
  return { du: `${mois}-01`, au: `${mois}-${String(new Date(a, m, 0).getDate()).padStart(2, '0')}` };
};
const n = (v: number | null, d = 0) => (v === null || v === undefined ? '—' : formatNombre(Number(v), d));

export const AnalyseCarburantView = () => {
  const [mois, setMois] = useState(moisCourant);
  const [lignes, setLignes] = useState<Conso[] | null>(null);
  const [engins, setEngins] = useState<Map<string, { registration: string; vehicle_type: string }>>(new Map());
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const { du, au } = bornes(mois);
    const [c, v] = await Promise.all([
      supabase.rpc('consommation_carburant', { p_du: du, p_au: au }),
      supabase.from('vehicles').select('id, registration, vehicle_type'),
    ]);
    setErreur(c.error ? 'Analyse indisponible : ' + c.error.message : '');
    setLignes(((c.data ?? []) as Conso[]).sort((a, b) => Number(b.litres) - Number(a.litres)));
    setEngins(new Map(((v.data ?? []) as { id: string; registration: string; vehicle_type: string }[]).map((e) => [e.id, e])));
    setHeure(new Date());
  }, [mois]);
  useEffect(() => { charger(); }, [charger]);

  const total = useMemo(() => {
    const l = lignes ?? [];
    const litres = l.reduce((s, x) => s + Number(x.litres), 0);
    const cout = l.reduce((s, x) => s + Number(x.cout ?? 0), 0);
    const tonnes = l.reduce((s, x) => s + Number(x.tonnes ?? 0), 0);
    const avecTonnes = l.filter((x) => x.tonnes !== null && Number(x.tonnes) > 0);
    const litresAvecTonnes = avecTonnes.reduce((s, x) => s + Number(x.litres), 0);
    return { litres, cout, tonnes, litresParTonne: tonnes > 0 ? litresAvecTonnes / tonnes : null, pleins: l.reduce((s, x) => s + x.pleins, 0) };
  }, [lignes]);

  const exporter = () => {
    const csv = buildCSV((lignes ?? []).map((x) => ({
      Engin: engins.get(x.vehicle_id)?.registration ?? x.vehicle_id, Litres: x.litres, Cout: x.cout ?? '', Pleins: x.pleins,
      Tonnes: x.tonnes ?? '', Voyages: x.voyages, Heures_marche: x.heures_marche ?? '', Litres_par_tonne: x.litres_par_tonne ?? '',
      Litres_par_heure: x.litres_par_heure ?? '',
    })));
    const lien = document.createElement('a');
    lien.href = URL.createObjectURL(new Blob(['﻿' + csv], { type: 'text/csv;charset=utf-8' }));
    lien.download = `analyse-carburant-${mois}.csv`;
    lien.click();
    URL.revokeObjectURL(lien.href);
  };

  // Provenance (CDC 8) en infobulle et pour les lecteurs d'ecran : la tuile garde la ligne de la maquette (D-286).
  const pied = (texte: string, source: string) => {
    const prov = `${source}${heure ? ` · lu à ${heure.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}` : ''}`;
    return <span title={prov}>{texte}<span className="sr-only"> · Source : {prov}</span></span>;
  };

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <TitreModule balise="h1" titre="Analyse carburant" sousTitre={<>Consommation par engin rapportée aux tonnes livrées et aux heures pointées</>} />
        </div>
        <div className="flex gap-2">
          <input type="month" value={mois} onChange={(e) => setMois(e.target.value)} aria-label="Mois" className="rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm" />
          <button onClick={exporter} disabled={!lignes?.length} className="flex items-center gap-2 rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm disabled:opacity-50"><Download className="h-4 w-4" /> Exporter</button>
        </div>
      </div>
      <ParcoursCarburant vue="fuel-dashboard" />
      {erreur && <p className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">{erreur}</p>}
      <section className="grid grid-cols-2 gap-3 lg:grid-cols-4" aria-label="Synthèse carburant">
        <TuileIndicateur libelle="Litres distribués" teinte="bleu" icone={<Fuel className="h-5 w-5" />}
          valeur={lignes === null ? undefined : `${n(total.litres)} L`} detail={pied(`${total.pleins} plein(s) du mois`, 'pleins des fiches carburant')} />
        <TuileIndicateur libelle="Coût des pleins" teinte="violet" icone={<Wallet className="h-5 w-5" />}
          valeur={lignes === null ? undefined : total.cout > 0 ? n(total.cout) : null} detail={pied('Prix moyen pondéré des livraisons CBG', 'livraisons CBG de la période')} />
        <TuileIndicateur libelle="Tonnes livrées" teinte="ambre" icone={<Scale className="h-5 w-5" />}
          valeur={lignes === null ? undefined : `${n(total.tonnes, 1)} t`} detail={pied('Engins ayant reçu du carburant', 'voyages livrés')} />
        <TuileIndicateur libelle="Litres par tonne" teinte="vert" icone={<Gauge className="h-5 w-5" />}
          valeur={lignes === null ? undefined : total.litresParTonne === null ? null : `${n(total.litresParTonne, 3)} L/t`} detail={pied('Camions avec tonnage livré', 'pleins et voyages livrés')} />
      </section>
      <Panneau titre="Consommation par engin">
        {lignes === null ? (
          <div className="flex h-24 items-center justify-center"><div className="h-8 w-8 animate-spin rounded-full border-4 border-action/30 border-t-orange-600" /></div>
        ) : lignes.length === 0 ? (
          <SansDonnees message="Aucun plein ce mois-ci" detail="Les pleins viennent des fiches carburant saisies et des transactions." />
        ) : (
          <div className="overflow-x-auto">
            <table className={TABLEAU}>
              <thead><tr className="border-b border-bordure text-left text-texte-3">
                <th className={ENTETE_COLONNE}>Engin</th><th className={`${ENTETE_COLONNE} text-right`}>Litres</th><th className={`${ENTETE_COLONNE} text-right`}>Pleins</th>
                <th className={`${ENTETE_COLONNE} text-right`}>Tonnes livrées</th><th className={`${ENTETE_COLONNE} text-right`}>Voyages</th>
                <th className={`${ENTETE_COLONNE} text-right`}>Heures pointées</th><th className={`${ENTETE_COLONNE} text-right`}>L / t</th><th className={`${ENTETE_COLONNE} text-right`}>L / h</th>
              </tr></thead>
              <tbody>{lignes.map((x) => (
                <tr key={x.vehicle_id} className={LIGNE_TABLEAU}>
                  <td className={`${CELLULE} font-semibold text-texte`}>{engins.get(x.vehicle_id)?.registration ?? '—'}</td>
                  <td className={`${CELLULE} text-right`}>{n(x.litres)}</td><td className={`${CELLULE} text-right`}>{x.pleins}</td>
                  <td className={`${CELLULE} text-right`}>{n(x.tonnes, 1)}</td><td className={`${CELLULE} text-right`}>{x.voyages}</td>
                  <td className={`${CELLULE} text-right`}>{n(x.heures_marche, 1)}</td>
                  <td className={`${CELLULE} text-right font-semibold`}>{n(x.litres_par_tonne, 3)}</td><td className={`${CELLULE} text-right font-semibold`}>{n(x.litres_par_heure, 1)}</td>
                </tr>
              ))}</tbody>
            </table>
          </div>
        )}
        <Provenance source="pleins des fiches carburant ; valorisation au prix moyen pondéré des livraisons CBG de la période ; sans livraison, coût non disponible ; voyages livrés et heures pointées" heure={heure} />
      </Panneau>
    </div>
  );
};
