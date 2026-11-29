import { useEffect, useState, type ReactNode } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Provenance, Puce } from '../ui/Panneau';
import { routeDetail, routeListe } from '../ui/routeur';
import { LienFiche } from '../Fiches/socle/LienFiche';
import { TexteErreur } from '../ui/Etats';

// Dossier de rotation transversal (D-149, I6) : chaque relation du voyage
// avec un lien vers la page de son module proprietaire (D-090). Lu dans la
// vue v_voyage_relations (security_invoker : RLS et perimetre du lecteur).
// Le lien ne s'ouvre que si le lecteur a le droit de lecture du module ;
// sinon le texte reste sans lien et un module illisible vaut « non visible »,
// jamais « aucun ».

export interface RelationVoyage {
  trip_id: string; relation: string; objet_id: string; vue: string; reference: string | null; etat: string | null;
  detail: string | null; quantite: number | null; unite: string | null; survenu_le: string | null; auteur: string | null; source: string;
}

/** Ordre et libelle des relations ; `vue` = module du menu qui porte le droit de lecture. */
const RELATIONS: { id: string; libelle: string; vue: string; vide: string; liste?: boolean }[] = [
  { id: 'decision_dispatch', libelle: 'Décision du Dispatch', vue: 'dispatch', vide: 'Aucune décision Dispatch tracée.', liste: true },
  { id: 'poste', libelle: 'Poste', vue: 'postes', vide: 'Aucun poste ouvert pour ce jour, ce shift et ce site.' },
  { id: 'ticket_cbg', libelle: 'Ticket CBG', vue: 'tickets-cbg', vide: 'Aucun ticket CBG saisi.', liste: true },
  { id: 'releve_cbg', libelle: 'Relevé officiel CBG rapproché', vue: 'tickets-cbg', vide: 'Aucune ligne du relevé CBG rapprochée.', liste: true },
  { id: 'releve_agent', libelle: "Relevé de l'agent KOGON (FCBG)", vue: 'fiches', vide: "Aucune pesée de l'agent rattachée." },
  { id: 'reconciliation', libelle: 'Ligne de réconciliation et décision', vue: 'reconciliation', vide: "Le voyage n'est entré dans aucune réconciliation." },
  { id: 'facture', libelle: 'Facture CBG', vue: 'invoices', vide: 'Aucune facture issue de la réconciliation du voyage.' },
  { id: 'distance_validee', libelle: 'Distance validée', vue: 'kilometrage', vide: 'Aucune distance validée : le contrôle au kilomètre reste « non vérifiable ».', liste: true },
  { id: 'immobilisation', libelle: 'Immobilisations pendant le voyage', vue: 'immobilisations', vide: 'Aucune immobilisation du camion ni de la chargeuse pendant le voyage.' },
  { id: 'plein', libelle: 'Pleins de carburant liés', vue: 'fuel', vide: 'Aucun plein relié au voyage (la distribution cite l’engin, pas le voyage) : voir les litres du camion sur sa fiche.' },
];

const nombre = new Intl.NumberFormat('fr-FR', { maximumFractionDigits: 2 });
const dt = (v: string | null) => (v ? new Date(v).toLocaleString('fr-FR') : null);

/** Lien vers une page si le lecteur peut lire le module, sinon texte simple. */
export const LienModule = ({ vue, href, children }: { vue: string; href: string; children: ReactNode }) => {
  const { canAccessModule } = useAuth();
  return canAccessModule(vue) ? <a href={href} className="font-semibold text-action-doux-texte hover:underline">{children}</a> : <span>{children}</span>;
};

export const DossierTransversal = ({ tripId, contexteDispatch, peutEcrire }: { tripId: string; contexteDispatch: string; peutEcrire: boolean }) => {
  const { canAccessModule } = useAuth();
  const [lignes, setLignes] = useState<RelationVoyage[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  useEffect(() => {
    supabase.from('v_voyage_relations').select('*').eq('trip_id', tripId).then(({ data, error }) => {
      setErreur(error ? `Relations indisponibles : ${error.message}` : '');
      setLignes(error ? null : ((data ?? []) as RelationVoyage[]));
      setHeure(new Date());
    });
  }, [tripId]);

  const lien = (r: RelationVoyage, def: (typeof RELATIONS)[number]) =>
    r.vue === 'dispatch' ? contexteDispatch : def.liste ? routeListe(r.vue) : routeDetail(r.vue, r.objet_id);

  return (
    <section aria-label="Dossier transversal" className="rounded-2xl border border-bordure/70 bg-surface p-4 shadow-carte sm:p-5">
      <h2 className="mb-3 text-sm font-semibold text-texte-2">Dossier transversal</h2>
      {erreur ? <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>
        : lignes === null ? <p role="status" className="text-sm text-texte-3">Chargement des relations…</p>
          : (
            <dl className="divide-y divide-bordure text-sm">
              {RELATIONS.map((def) => {
                const lisible = canAccessModule(def.vue);
                const rs = lignes.filter((l) => l.relation === def.id).sort((a, b) => (a.survenu_le ?? '').localeCompare(b.survenu_le ?? ''));
                return (
                  <div key={def.id} className="grid gap-1 py-2 sm:grid-cols-[14rem_1fr]">
                    <dt className="text-texte-3">{def.libelle}</dt>
                    <dd>
                      {!lisible ? <span className="text-texte-3">Non visible avec vos droits de lecture</span>
                        : rs.length === 0 ? <span className="text-texte-3">{def.vide}</span>
                          : (
                            <ul className="space-y-1">
                              {rs.map((r) => (
                                <li key={`${r.relation}-${r.objet_id}`} className="flex flex-wrap items-center gap-2">
                                  {r.relation === 'releve_agent'
                                    ? <LienFiche ficheId={r.objet_id} numero={r.reference ?? undefined} etat={r.etat} peutEcrire={peutEcrire} />
                                    : <a href={lien(r, def)} className="font-semibold text-action-doux-texte hover:underline">{r.reference ?? def.libelle}</a>}
                                  {r.etat && r.relation !== 'releve_agent' && <Puce teinte="gris">{r.etat}</Puce>}
                                  {r.quantite !== null && <span>{nombre.format(Number(r.quantite))}{r.unite ? ` ${r.unite}` : ''}</span>}
                                  {r.detail && <span className="text-texte-2">{r.detail}</span>}
                                  {(r.survenu_le || r.auteur) && <span className="text-xs text-texte-3">{[dt(r.survenu_le), r.auteur].filter(Boolean).join(' · ')}</span>}
                                </li>
                              ))}
                            </ul>
                          )}
                    </dd>
                  </div>
                );
              })}
            </dl>
          )}
      <Provenance source="v_voyage_relations (distances_voyage, reconciliation_lignes, factures, immobilisations, fuel_transactions, postes, decisions_dispatch, tickets et relevés CBG, v_pesees_agent ; droits du lecteur)" heure={heure} />
    </section>
  );
};
