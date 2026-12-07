import { useEffect, useState } from 'react';
import { useAuth } from '../../contexts/AuthContext';
import { supabase } from '../../lib/supabase';
import { lire } from '../ui/lecture';
import { ecrireRoute } from '../ui/routeur';
import { Panneau, Provenance, Puce } from '../ui/Panneau';
import { lignesTarifs, prixMoyenCarburant, type Livraison } from './tarifsCouts';
import { COLONNES_CONTRAT, type Contrat, type Tarif, type Version } from './types';

type Cmup = { stockage_id: string; cmup: number | null; devise: string | null; motif: string | null; hypothese: string | null };
type Cuve = { id: string; code: string };
const jourLocal = () => new Date().toLocaleDateString('sv-SE');
const montant = (n: number | null) => n == null ? 'Non calculable' : Number(n).toLocaleString('fr-FR', { maximumFractionDigits: 4 });

export function TarifsCoutsView() {
  const { hasPermission } = useAuth();
  const contratsPermis = hasPermission('contracts', 'view');
  const fuelPermis = hasPermission('fuel', 'view');
  const peutModifier = hasPermission('contracts', 'create') || hasPermission('contracts', 'edit');
  const [date, setDate] = useState(jourLocal);
  const [du, setDu] = useState(() => jourLocal().slice(0, 7) + '-01');
  const [au, setAu] = useState(jourLocal);
  const [historique, setHistorique] = useState(false);
  const [contrats, setContrats] = useState<Contrat[]>([]);
  const [versions, setVersions] = useState<Version[]>([]);
  const [tarifs, setTarifs] = useState<Tarif[]>([]);
  const [livraisons, setLivraisons] = useState<Livraison[]>([]);
  const [cmup, setCmup] = useState<Cmup[]>([]);
  const [cuves, setCuves] = useState<Cuve[]>([]);
  const [erreurs, setErreurs] = useState<string[]>([]);
  const [heure, setHeure] = useState<Date | null>(null);

  useEffect(() => {
    let actif = true;
    async function charger() {
      const neutre = { lignes: [], erreur: '' };
      const [c, v, t, l, p, s] = await Promise.all([
        contratsPermis ? lire<Contrat>(supabase.from('contrats').select(COLONNES_CONTRAT), 'contrats') : neutre,
        contratsPermis ? lire<Version>(supabase.from('contrat_versions').select('id,contrat_id,numero,intitule,date_effet'), 'versions') : neutre,
        contratsPermis ? lire<Tarif>(supabase.from('contrat_tarifs').select('id,version_id,libelle,unite,prix,categorie_materiel,engin,ordre'), 'tarifs') : neutre,
        fuelPermis && du && au && du <= au ? lire<Livraison>(supabase.from('livraisons_carburant_cbg')
          .select('date_livraison,prix_litre,volume_litres,devise').gte('date_livraison', du).lte('date_livraison', au), 'livraisons') : neutre,
        fuelPermis ? lire<Cmup>(supabase.rpc('cmup_carburant_cuves'), 'coût moyen par cuve') : neutre,
        fuelPermis ? lire<Cuve>(supabase.from('v_stocks_carburant').select('id,code'), 'cuves') : neutre,
      ]);
      if (!actif) return;
      setContrats(c.lignes ?? []); setVersions(v.lignes ?? []); setTarifs(t.lignes ?? []);
      setLivraisons(l.lignes ?? []); setCmup(p.lignes ?? []); setCuves(s.lignes ?? []);
      setErreurs([c, v, t, l, p, s].map((r) => r.erreur).filter(Boolean)); setHeure(new Date());
    }
    void Promise.resolve().then(charger);
    return () => { actif = false; };
  }, [contratsPermis, fuelPermis, du, au]);

  const lignes = lignesTarifs(contrats, versions, tarifs, date).filter((l) => historique || l.enVigueur);
  const prix = prixMoyenCarburant(livraisons);
  return <div className="space-y-5">
    <header><h1 className="text-2xl font-black text-texte">Tarifs et coûts</h1>
      <p className="text-sm text-texte-3">Tarifs contractuels en vigueur, historique des avenants et coût du carburant.</p></header>
    {erreurs.length > 0 && <p role="alert" className="text-danger-texte">{erreurs.join(' · ')}</p>}
    {!heure && <p role="status">Chargement…</p>}
    {contratsPermis && <Panneau titre="Tarifs contractuels">
      <div className="mb-3 flex flex-wrap gap-4 text-sm">
        <label>Date d’application <input type="date" value={date} onChange={(e) => setDate(e.target.value)} /></label>
        <label><input type="checkbox" checked={historique} onChange={(e) => setHistorique(e.target.checked)} /> Afficher l’historique et les versions à venir</label>
      </div>
      <div className="overflow-x-auto"><table className="w-full text-left text-sm">
        <thead><tr>{['Contrat', 'Nature', 'Tarif / engin', 'Prix unitaire', 'Date d’effet', 'Version', 'Action'].map((h) => <th key={h} scope="col" className="p-2">{h}</th>)}</tr></thead>
        <tbody>{lignes.map(({ contrat, nature, tarif, version, enVigueur }) => <tr key={tarif.id} className="border-t border-bordure">
          <td className="p-2">{contrat.reference} · {contrat.contrepartie}</td><td>{nature === 'revenu' ? 'Revenu' : 'Coût'}</td>
          <td>{tarif.libelle}{tarif.engin || tarif.categorie_materiel ? ' · ' + (tarif.engin ?? tarif.categorie_materiel) : ''}</td>
          <td>{montant(tarif.prix)} {contrat.devise} / {tarif.unite}</td><td>{version.date_effet}</td>
          <td><Puce teinte={enVigueur ? 'vert' : 'gris'}>v{version.numero} · {enVigueur ? 'En vigueur' : version.date_effet > date ? 'À venir' : 'Historique'}</Puce></td>
          <td>{peutModifier && enVigueur && <a className="text-lien underline" href={ecrireRoute({
            vue: 'contrats', mode: 'action', id: contrat.id, action: 'tarif', requete: { version: version.id, tarif: tarif.id },
          })}>Modifier par avenant</a>}</td>
        </tr>)}</tbody>
      </table></div>
      {heure && !lignes.length && <p className="py-3 text-sm text-texte-3">Aucun tarif lisible pour cette sélection.</p>}
      <Provenance source="Contrats, versions et tarifs du dossier contractuel" heure={heure} />
    </Panneau>}
    {fuelPermis && <Panneau titre="Carburant CBG">
      <div className="flex flex-wrap gap-4 text-sm">
        <label>Livraisons du <input type="date" value={du} onChange={(e) => setDu(e.target.value)} /></label>
        <label>Au <input type="date" value={au} onChange={(e) => setAu(e.target.value)} /></label>
      </div>
      <h3 className="mt-4 font-semibold">Prix moyen pondéré des livraisons</h3>
      {prix.length ? <ul className="mt-2 space-y-1 text-sm">{prix.map((p) => <li key={p.devise}>{montant(p.prix)} {p.devise}/L · {montant(p.litres)} L · {p.livraisons} livraison(s)</li>)}</ul>
        : <p className="mt-2 text-sm text-texte-3">Non calculable pour cette période.</p>}
      <p className="text-xs text-texte-3">Somme des litres multipliés par leur prix, divisée par les litres dont le prix est renseigné. {livraisons.length - prix.reduce((n, p) => n + p.livraisons, 0)} livraison(s) exclue(s).</p>
      <h3 className="mt-4 font-semibold">Coût moyen du stock par cuve</h3>
      {cmup.length ? <ul className="mt-2 space-y-1 text-sm">{cmup.map((p) => <li key={p.stockage_id}>
        {cuves.find((c) => c.id === p.stockage_id)?.code ?? 'Cuve'} · {montant(p.cmup)} {p.cmup != null && (p.devise ?? 'devise inconnue') + '/L'} {[p.motif, p.hypothese].filter(Boolean).join(' · ')}
      </li>)}</ul> : <p className="text-sm text-texte-3">Aucun coût de stock disponible.</p>}
      <Provenance source="Livraisons CBG sur la période et coût moyen du stock par cuve au dernier calcul" heure={heure} />
    </Panneau>}
  </div>;
}
