import type { ReactNode } from 'react';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';

// Journal des decisions du shift (sous-page /operations/dispatch/journal,
// lot T4 restes ; extrait de DispatchView sans changement de lecture).

export interface DecisionDispatch {
  id: string;
  trip_id: string;
  decision: string;
  nature: string;
  recommandation: { camion?: string | null; chauffeur?: string | null };
  vehicle_id: string | null;
  driver_id: string | null;
  motif: string | null;
  decide_le: string;
}
export interface SuspensionDispatch { trip_id: string; action: 'suspension' | 'reprise'; motif: string; cree_le: string; rang: number }

const DECISIONS: Record<string, { libelle: string; teinte: 'vert' | 'orange' | 'rouge' }> = {
  acceptee: { libelle: 'Acceptée', teinte: 'vert' },
  modifiee: { libelle: 'Modifiée', teinte: 'orange' },
  refusee: { libelle: 'Refusée', teinte: 'rouge' },
};

export const JournalDispatch = ({ decisions, suspensions, reference, camion, chauffeur }: {
  decisions: DecisionDispatch[];
  suspensions: SuspensionDispatch[];
  reference: (voyage: string) => string | undefined;
  camion: (id: string | null) => string | undefined;
  chauffeur: (id: string | null) => string | undefined;
}) => (
  <Panneau titre="Journal des décisions du shift">
    {decisions.length === 0 && suspensions.length === 0 ? (
      <SansDonnees message="Aucune décision" detail="Les acceptations, modifications, refus, réaffectations, suspensions et reprises apparaîtront ici." />
    ) : (
      <ul className="divide-y divide-bordure text-sm" aria-label="Journal du dispatch">
        {[
          ...decisions.map((d): { cle: string; quand: string; contenu: ReactNode } => ({ cle: d.id, quand: d.decide_le, contenu: (
            <>
              <span className="font-semibold text-texte">{reference(d.trip_id) ?? '—'}</span>
              <Puce teinte={DECISIONS[d.decision]?.teinte ?? 'orange'}>{DECISIONS[d.decision]?.libelle ?? d.decision}</Puce>
              {d.nature === 'reaffectation' && <span className="text-xs text-texte-3">réaffectation</span>}
              <span className="text-texte-2">
                {d.decision === 'refusee'
                  ? `recommandé : ${d.recommandation?.camion ?? '—'}`
                  : `${camion(d.vehicle_id) ?? '—'} · ${chauffeur(d.driver_id) ?? '—'}`}
              </span>
              {d.motif && <span className="text-texte-3">« {d.motif} »</span>}
            </>
          ) })),
          ...suspensions.map((s) => ({ cle: `s-${s.rang}`, quand: s.cree_le, contenu: (
            <>
              <span className="font-semibold text-texte">{reference(s.trip_id) ?? '—'}</span>
              <Puce teinte={s.action === 'suspension' ? 'rouge' : 'bleu'}>{s.action === 'suspension' ? 'Suspension' : 'Reprise'}</Puce>
              <span className="text-texte-3">« {s.motif} »</span>
            </>
          ) })),
        ].sort((a, b) => b.quand.localeCompare(a.quand)).map((l) => (
          <li key={l.cle} className="flex flex-wrap items-center gap-x-3 gap-y-1 py-2">
            <span className="w-12 text-texte-3">{new Date(l.quand).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}</span>
            {l.contenu}
          </li>
        ))}
      </ul>
    )}
  </Panneau>
);
