import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { formatNombre } from '../Dashboard/indicateurs';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { OrigineChiffre } from '../ui/InfoBulle';
import { TexteErreur } from '../ui/Etats';

// Situation des paiements fournisseurs sur une periode (D-125) : propositions,
// executions, controle a posteriori et pieces rattachees, lues par
// etat_paiements_fournisseur. Aucun montant n'est recalcule ici.

interface Ligne {
  paiement_id: string; numero: string; beneficiaire: string; devise: string | null;
  montant_propose: number | null; montant_execute: number | null; statut: string;
  propose_le: string | null; execute_le: string | null; controle_resultat: string | null;
  facture_fournisseur: string | null; bon_commande: string | null;
  source: string; fiabilite: 'mesure' | 'partielle' | 'sans_donnees';
}

const jour = (d: Date) => d.toISOString().slice(0, 10);
const montant = (v: number | null, devise: string | null) =>
  (v === null || v === undefined ? 'Sans données' : `${formatNombre(Number(v))} ${devise ?? ''}`.trim());

export const SituationPaiements = () => {
  const aujourdhui = new Date();
  const [debut, setDebut] = useState(jour(new Date(aujourdhui.getFullYear(), aujourdhui.getMonth(), 1)));
  const [fin, setFin] = useState(jour(aujourdhui));
  const [lignes, setLignes] = useState<Ligne[] | null>(null);
  const [erreur, setErreur] = useState('');

  const charger = useCallback(async () => {
    setErreur('');
    const { data, error } = await supabase.rpc('etat_paiements_fournisseur', { p_debut: debut, p_fin: fin });
    if (error) { setErreur(error.message); setLignes([]); return; }
    setLignes((data ?? []) as Ligne[]);
  }, [debut, fin]);

  useEffect(() => { charger(); }, [charger]);

  return (
    <Panneau titre="Situation de la période">
      <div className="mb-3 flex flex-wrap items-end gap-2 text-sm">
        <label>Du<input type="date" value={debut} onChange={(e) => setDebut(e.target.value)} className="ml-2 rounded-lg border border-bordure-forte px-2 py-1" /></label>
        <label>Au<input type="date" value={fin} onChange={(e) => setFin(e.target.value)} className="ml-2 rounded-lg border border-bordure-forte px-2 py-1" /></label>
      </div>
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {lignes === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p>
        : lignes.length === 0 ? <SansDonnees message="Aucun paiement sur la période" detail="Aucune proposition ni exécution enregistrée pour ces dates." />
          : (
            <div className="overflow-x-auto">
              <table className={TABLEAU} aria-label="Paiements fournisseurs de la période">
                <thead><tr className="border-b border-bordure text-left text-texte-3">
                  <th className={ENTETE_COLONNE}>Numéro</th><th className={ENTETE_COLONNE}>Bénéficiaire</th><th className={ENTETE_COLONNE}>Pièce</th><th className={ENTETE_COLONNE}>Proposé</th><th className={ENTETE_COLONNE}>Exécuté</th>
                  <th className={ENTETE_COLONNE}>Statut</th><th className={ENTETE_COLONNE}>Contrôle</th><th className={ENTETE_COLONNE}>Fiabilité</th>
                </tr></thead>
                <tbody>{lignes.map((l) => (
                  <tr key={l.paiement_id} className={LIGNE_TABLEAU}>
                    <td className={CELLULE}><b>{l.numero}</b></td>
                    <td className={CELLULE}>{l.beneficiaire}</td>
                    <td className={`${CELLULE} text-xs`}>{l.facture_fournisseur ?? l.bon_commande ?? '—'}</td>
                    <td className={CELLULE}>{montant(l.montant_propose, l.devise)}</td>
                    <td className={CELLULE}>{montant(l.montant_execute, l.devise)}</td>
                    <td className={CELLULE}>{l.statut}</td>
                    <td className={CELLULE}>{l.controle_resultat ?? 'à faire'}</td>
                    <td className={CELLULE}><Puce teinte={l.fiabilite === 'mesure' ? 'vert' : l.fiabilite === 'partielle' ? 'orange' : 'gris'}>{l.fiabilite}</Puce></td>
                  </tr>
                ))}</tbody>
              </table>
            </div>
          )}
      <p className="mt-2 text-xs text-texte-3"><OrigineChiffre source={lignes?.[0]?.source ?? 'paiements_fournisseur, factures_fournisseur, purchase_orders'} /> Un paiement exécuté sans montant exécuté est marqué partiel, jamais complet.</p>
    </Panneau>
  );
};
