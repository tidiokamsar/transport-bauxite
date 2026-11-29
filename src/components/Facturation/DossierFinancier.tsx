import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Panneau, SansDonnees } from '../ui/Panneau';
import { formatNombre } from '../Dashboard/indicateurs';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { OrigineChiffre } from '../ui/InfoBulle';
import { TexteErreur } from '../ui/Etats';

// Dossier financier (D-125) : chaine contrat -> versions appliquees (D-193) ->
// decompte -> lignes et regles -> pieces -> facture -> avoirs -> encaissements
// -> relances. Lecture seule servie par dossier_financier ; aucune conversion
// de devise, un avoir deduit la creance sans ecraser la facture.

interface LigneFacture {
  id: string; ordre: number; libelle: string; quantite: number; unite: string;
  prix_unitaire: number; montant: number; clause: { type_clause: string; libelle: string; article: string | null } | null;
  contrat_version?: { numero: number; date_effet: string } | null;
}
/** Version du contrat appliquee par les lignes (D-193) ; `base` dit si c'est un repli a la date d'emission. */
interface VersionAppliquee { numero: number; date_effet: string; resume: string | null; lignes: number; montant_ht: number | null; base: string }
interface Dossier {
  lisible: boolean;
  facture: { numero: string; devise: string | null; montant_ttc: number | null; statut: string; date_emission: string | null; date_echeance: string | null };
  contrat: { reference: string; intitule: string; contrepartie: string; versions_appliquees?: VersionAppliquee[]; lignes_sans_version?: number } | null;
  decompte: { periode_debut: string; periode_fin: string; base_tonnage: string | null; tonnage_facturable: number | null; voyages_facturables: number | null; statut: string } | null;
  lignes: LigneFacture[];
  regles_calculees: { id: string; libelle: string; type_clause: string; montant_calcule_ht: number | null; montant_propose_ht: number | null; raison: string | null }[];
  pieces: { id: string; nom: string; statut: string; depose_le: string }[];
  encaissements: { id: string; date_encaissement: string; montant: number; mode: string | null; reference: string | null }[];
  avoirs: { id: string; numero: string; montant_ttc: number; statut: string; date_emission: string | null }[];
  relances: { id: string; niveau: number; date_relance: string; canal: string | null }[];
  solde: { montant_ttc: number | null; encaisse: number; avoirs: number; solde: number | null; devise: string | null; regle: string; source: string };
}

const date = (d: string | null) => (d ? new Date(d.length === 10 ? `${d}T00:00:00` : d).toLocaleDateString('fr-FR') : '—');
const montant = (v: number | null, devise: string | null) => (v === null || v === undefined ? 'Sans données' : `${formatNombre(Number(v))} ${devise ?? ''}`.trim());

export const DossierFinancier = ({ factureId }: { factureId: string }) => {
  const [dossier, setDossier] = useState<Dossier | null>(null);
  const [erreur, setErreur] = useState('');

  useEffect(() => {
    supabase.rpc('dossier_financier', { p_facture: factureId }).then(({ data, error }) => {
      setErreur(error ? error.message : '');
      setDossier(error ? null : ((data ?? null) as Dossier | null));
    });
  }, [factureId]);

  if (erreur) return <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>;
  if (!dossier) return <p role="status" className="text-sm text-texte-3">Chargement du dossier financier…</p>;
  if (!dossier.lisible) return <SansDonnees message="Dossier non lisible" detail="Vos droits ne permettent pas de lire cette facture." />;

  const s = dossier.solde;
  return (
    <div className="space-y-4">
      <Panneau titre="Solde">
        <p className="text-2xl font-black text-texte">{montant(s.solde, s.devise)}</p>
        <p className="text-sm text-texte-2">TTC {montant(s.montant_ttc, s.devise)} · encaissé {montant(s.encaisse, s.devise)} · avoirs {montant(s.avoirs, s.devise)}</p>
        <p className="mt-1 text-xs text-texte-3">{s.regle}. <OrigineChiffre source={s.source} /></p>
      </Panneau>

      <Panneau titre="Contrat et versions appliquées">
        {dossier.contrat ? (
          <div className="text-sm">
            <p className="font-semibold">{dossier.contrat.reference} · {dossier.contrat.intitule}</p>
            <p className="text-texte-2">Contrepartie : {dossier.contrat.contrepartie}</p>
            {(dossier.contrat.versions_appliquees ?? []).length > 0 ? (
              <ul className="mt-1 space-y-0.5 text-texte-2" aria-label="Versions du contrat appliquées">
                {(dossier.contrat.versions_appliquees ?? []).map((v) => (
                  <li key={`${v.numero}-${v.date_effet}`}>
                    Version {v.numero} en vigueur au {date(v.date_effet)}{v.resume ? ` · ${v.resume}` : ''}
                    {v.lignes > 0 ? ` · ${v.lignes} ligne(s), ${montant(v.montant_ht, dossier.facture.devise)} HT` : ''}
                    <span className="block text-xs text-texte-3">Base : {v.base}</span>
                  </li>
                ))}
              </ul>
            ) : <p className="text-action-doux-texte">Aucune version contractuelle portée par les lignes ni applicable à la date d’émission.</p>}
            {(dossier.contrat.lignes_sans_version ?? 0) > 0 && (
              <p className="text-xs text-action-doux-texte">{dossier.contrat.lignes_sans_version} ligne(s) sans version du contrat.</p>
            )}
          </div>
        ) : <SansDonnees message="Aucun contrat rattaché" />}
      </Panneau>

      <Panneau titre="Décompte">
        {dossier.decompte ? (
          <p className="text-sm">
            Du {date(dossier.decompte.periode_debut)} au {date(dossier.decompte.periode_fin)} · tonnage facturable {montant(dossier.decompte.tonnage_facturable, 't')} ·
            {' '}{dossier.decompte.voyages_facturables ?? 0} voyage(s) · {dossier.decompte.statut}
          </p>
        ) : <SansDonnees message="Aucun décompte rattaché" />}
      </Panneau>

      <Panneau titre="Lignes et règles contractuelles">
        {dossier.lignes.length === 0 ? <SansDonnees message="Aucune ligne" /> : (
          <div className="overflow-x-auto">
            <table className={TABLEAU} aria-label="Lignes de la facture">
              <thead><tr className="border-b border-bordure text-left text-texte-3">
                <th className={ENTETE_COLONNE}>Désignation</th><th className={ENTETE_COLONNE}>Quantité</th><th className={ENTETE_COLONNE}>Prix unitaire</th><th className={ENTETE_COLONNE}>Montant</th><th className={ENTETE_COLONNE}>Version</th><th className={ENTETE_COLONNE}>Règle</th>
              </tr></thead>
              <tbody>{dossier.lignes.map((l) => (
                <tr key={l.id} className={LIGNE_TABLEAU}>
                  <td className={CELLULE}>{l.libelle}</td>
                  <td className={CELLULE}>{formatNombre(Number(l.quantite))} {l.unite}</td>
                  <td className={CELLULE}>{montant(l.prix_unitaire, s.devise)}</td>
                  <td className={CELLULE}>{montant(l.montant, s.devise)}</td>
                  <td className={`${CELLULE} text-xs`}>{l.contrat_version ? `v${l.contrat_version.numero} (${date(l.contrat_version.date_effet)})` : '—'}</td>
                  <td className={`${CELLULE} text-xs`}>{l.clause ? `${l.clause.libelle}${l.clause.article ? ` (art. ${l.clause.article})` : ''}` : '—'}</td>
                </tr>
              ))}</tbody>
            </table>
          </div>
        )}
        {dossier.regles_calculees.length > 0 && (
          <ul className="mt-3 space-y-1 text-sm">
            {dossier.regles_calculees.map((r) => (
              <li key={r.id} className="rounded-lg border border-bordure p-2">
                <b>{r.libelle}</b> · {r.type_clause} · calculé {montant(r.montant_calcule_ht, s.devise)} · proposé {montant(r.montant_propose_ht, s.devise)}
                {r.raison ? ` · ${r.raison}` : ''}
              </li>
            ))}
          </ul>
        )}
      </Panneau>

      <div className="grid gap-4 lg:grid-cols-2">
        <Panneau titre="Encaissements">
          {dossier.encaissements.length === 0 ? <SansDonnees message="Aucun encaissement" /> : (
            <ul className="space-y-1 text-sm">{dossier.encaissements.map((e) => (
              <li key={e.id}>{date(e.date_encaissement)} · {montant(e.montant, s.devise)}{e.reference ? ` · ${e.reference}` : ''}</li>
            ))}</ul>
          )}
        </Panneau>
        <Panneau titre="Avoirs">
          {dossier.avoirs.length === 0 ? <SansDonnees message="Aucun avoir" /> : (
            <ul className="space-y-1 text-sm">{dossier.avoirs.map((a) => (
              <li key={a.id}>{a.numero} · {montant(a.montant_ttc, s.devise)} · {a.statut}</li>
            ))}</ul>
          )}
        </Panneau>
        <Panneau titre="Relances">
          {dossier.relances.length === 0 ? <SansDonnees message="Aucune relance" /> : (
            <ul className="space-y-1 text-sm">{dossier.relances.map((r) => (
              <li key={r.id}>{date(r.date_relance)} · niveau {r.niveau}{r.canal ? ` · ${r.canal}` : ''}</li>
            ))}</ul>
          )}
        </Panneau>
        <Panneau titre="Pièces justificatives">
          {dossier.pieces.length === 0 ? <SansDonnees message="Aucune pièce" /> : (
            <ul className="space-y-1 text-sm">{dossier.pieces.map((p) => (
              <li key={p.id}>{p.nom} · {p.statut} · {date(p.depose_le)}</li>
            ))}</ul>
          )}
        </Panneau>
      </div>
    </div>
  );
};
