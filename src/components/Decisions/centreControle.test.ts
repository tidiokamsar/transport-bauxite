import { describe, expect, it } from 'vitest';
import { actionsPermises, delaiMinutes, trierFile, type Dossier } from './centreControle';

const dos = (o: Partial<Dossier>): Dossier => ({
  id: 'x', numero: 'CC-1', origine: 'evenement', priorite: 'moyenne', priorite_rang: 3, etat: 'ouvert', ouvert_le: '2026-11-22T10:00:00Z',
  detecte_le: null, cloture_le: null, separation_requise: false, resolu_par: null, pour_moi: false, nb_objets: 0,
  echeance_prise_en_charge: null, acquitte_le: null, ...o,
} as Dossier);

describe('centre de controle (D-160)', () => {
  it('file : en cours par priorite puis anciennete, clos a la fin', () => {
    const f = trierFile([
      dos({ id: 'a', priorite_rang: 3, detecte_le: '2026-11-22T08:00:00Z' }), dos({ id: 'b', etat: 'cloture', priorite_rang: 1 }),
      dos({ id: 'c', priorite_rang: 1, detecte_le: '2026-11-22T09:00:00Z' }), dos({ id: 'd', priorite_rang: 3, detecte_le: '2026-11-22T07:00:00Z' }),
    ]);
    expect(f.map((x) => x.id)).toEqual(['c', 'd', 'a', 'b']);
  });
  it('separation : celui qui a resolu ne voit pas Valider', () => {
    const d = dos({ etat: 'resolu', separation_requise: true, resolu_par: 'moi' });
    expect(actionsPermises(d, ['valider'], 'moi')).toEqual(['refuser']);
    expect(actionsPermises(d, ['valider'], 'autre')).toContain('valider');
  });
  it('a qualifier : qualifier, rejeter, doublon ; affecte a moi : intervenir sans capacite ; pas de cloture sans action apres une action', () => {
    expect(actionsPermises(dos({ etat: 'a_qualifier' }), ['qualifier', 'cloturer'], null)).toEqual(['qualifier', 'rejeter', 'doublon']);
    expect(actionsPermises(dos({ etat: 'affecte', pour_moi: true }), [], 'moi')).toEqual(expect.arrayContaining(['demarrer', 'resoudre', 'immobilisation']));
    expect(actionsPermises(dos({ etat: 'en_intervention', nb_objets: 1 }), ['cloturer'], null)).not.toContain('clore');
  });
  it('delai : null apres acquittement, negatif si depasse', () => {
    const n = new Date('2026-11-22T10:30:00Z');
    expect(delaiMinutes({ echeance_prise_en_charge: '2026-11-22T10:15:00Z', acquitte_le: null, etat: 'ouvert' }, n)).toBe(-15);
    expect(delaiMinutes({ echeance_prise_en_charge: '2026-11-22T10:15:00Z', acquitte_le: '2026-11-22T10:01:00Z', etat: 'acquitte' }, n)).toBeNull();
  });
});
