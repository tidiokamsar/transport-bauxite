import { versionEnVigueur, type Contrat, type Tarif, type Version } from './types';

// Tarifs et couts (kit 08, D-026, D-033, D-280) : vue consolidee en lecture.
// Le tarif applicable a une date est celui de la version en vigueur du
// contrat (derniere version dont la date d'effet est passee) ; une nouvelle
// version ne reecrit jamais le passe : les versions anterieures restent
// affichees avec leurs tarifs. Aucun tarif par defaut (D-013).

export type NatureTarif = 'revenu' | 'cout';

export const natureContrat = (c: Pick<Contrat, 'nature'>): NatureTarif => (c.nature === 'client' ? 'revenu' : 'cout');

export interface LigneTarif {
  contrat: Contrat; version: Version; tarif: Tarif; nature: NatureTarif; enVigueur: boolean;
}

/**
 * Lignes de tarif a la date : pour chaque contrat (brouillons exclus), les
 * tarifs de la version en vigueur (enVigueur = true) puis ceux des versions
 * anterieures ou futures (historique). Tri : revenu d'abord, puis reference.
 */
export const lignesTarifs = (contrats: Contrat[], versions: Version[], tarifs: Tarif[], date: string): LigneTarif[] => {
  const lignes: LigneTarif[] = [];
  for (const c of contrats.filter((x) => x.statut !== 'brouillon')) {
    const vs = versions.filter((v) => v.contrat_id === c.id);
    const enVigueur = versionEnVigueur(vs, date);
    for (const v of [...vs].sort((a, b) => b.numero - a.numero)) {
      for (const t of tarifs.filter((x) => x.version_id === v.id).sort((a, b) => a.ordre - b.ordre)) {
        lignes.push({ contrat: c, version: v, tarif: t, nature: natureContrat(c), enVigueur: enVigueur?.id === v.id });
      }
    }
  }
  return lignes.sort((a, b) => (a.nature === b.nature ? a.contrat.reference.localeCompare(b.contrat.reference) : a.nature === 'revenu' ? -1 : 1));
};

export interface Livraison { date_livraison: string; prix_litre: number | null; volume_litres: number | null; devise: string | null }

/**
 * Prix moyen pondere du litre par devise sur les livraisons donnees. Une
 * livraison sans devise (anterieure a D-237) ou sans prix ni volume n'est
 * jamais valorisee ; liste vide si aucune livraison exploitable.
 */
export const prixMoyenCarburant = (livraisons: Livraison[]): { devise: string; prix: number; litres: number; livraisons: number }[] => {
  const parDevise = new Map<string, { montant: number; litres: number; n: number }>();
  for (const l of livraisons) {
    if (l.devise === null || l.prix_litre === null || l.volume_litres === null || Number(l.volume_litres) <= 0) continue;
    const d = l.devise;
    const x = parDevise.get(d) ?? { montant: 0, litres: 0, n: 0 };
    x.montant += Number(l.prix_litre) * Number(l.volume_litres); x.litres += Number(l.volume_litres); x.n += 1;
    parDevise.set(d, x);
  }
  return [...parDevise.entries()].map(([devise, x]) => ({ devise, prix: x.montant / x.litres, litres: x.litres, livraisons: x.n }))
    .sort((a, b) => a.devise.localeCompare(b.devise));
};
