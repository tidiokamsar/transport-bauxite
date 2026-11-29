import { describe, expect, it } from 'vitest';
import { estMessageTechnique, MESSAGE_INCONNU, MESSAGES_PAR_CODE, messageLisible, sansRenvoiDecision, traduireErreur } from './erreurs';

describe('traduireErreur (lot S2, D-259 proposee)', () => {
  it('traduit les codes courants quand le message est brut', () => {
    expect(traduireErreur({ code: '42501', message: 'permission denied for table trips' }).message)
      .toBe('Vous n\'avez pas le droit de faire cette action sur ce site.');
    expect(traduireErreur({ code: '23505', message: 'duplicate key value violates unique constraint "factures_numero_key"' }).message)
      .toBe(MESSAGES_PAR_CODE['23505']);
    expect(traduireErreur({ code: 'P0002', message: 'query returned no rows' }).message).toBe(MESSAGES_PAR_CODE.P0002);
    expect(traduireErreur({ code: '22023', message: 'invalid input value for enum etat_voyage: "x"' }).message).toBe(MESSAGES_PAR_CODE['22023']);
  });

  it('deduit le code d\'un message brut sans code', () => {
    const e = traduireErreur('new row violates row-level security policy for table "pieces_jointes"');
    expect(e.code).toBe('42501');
    expect(e.message).toBe(MESSAGES_PAR_CODE['42501']);
    expect(traduireErreur(new TypeError('Failed to fetch')).message).toBe(MESSAGES_PAR_CODE.reseau);
    expect(traduireErreur('invalid input syntax for type uuid: ""').code).toBe('22P02');
  });

  it('garde le detail technique, jamais perdu', () => {
    const e = traduireErreur({ code: '42501', message: 'permission denied for table trips', hint: 'aucun' });
    expect(e.detail).toBe('Code 42501 : permission denied for table trips ; aucun');
  });

  it('garde tel quel un message metier ecrit par le systeme', () => {
    expect(traduireErreur({ code: '22023', message: 'Motif requis' })).toEqual({ message: 'Motif requis', detail: 'Code 22023', code: '22023' });
    expect(traduireErreur('Quantité supérieure au stock libre')).toEqual({ message: 'Quantité supérieure au stock libre', detail: null, code: null });
  });

  it('un refus de droit le dit toujours, suivi du motif du systeme', () => {
    expect(messageLisible({ code: '42501', message: 'Un voyage engage ne se supprime pas : il s\'annule' }))
      .toBe('Vous n\'avez pas le droit de faire cette action sur ce site. Un voyage engage ne se supprime pas : il s\'annule');
  });

  it('garde le texte de l\'ecran autour du fragment brut', () => {
    expect(messageLisible('Recommandations non calculées : permission denied for function recommander_affectations'))
      .toBe(`Recommandations non calculées : ${MESSAGES_PAR_CODE['42501']}`);
    expect(messageLisible('Fichier non reçu par le stockage (new row violates row-level security policy). La pièce reste « dépôt inachevé » : annulez-la puis recommencez.'))
      .toBe(`Fichier non reçu par le stockage : ${MESSAGES_PAR_CODE['42501']} La pièce reste « dépôt inachevé » : annulez-la puis recommencez.`);
  });

  it('message vide ou inconnu : phrase par defaut, jamais un ecran muet', () => {
    expect(messageLisible({})).toBe(MESSAGE_INCONNU);
    expect(messageLisible(null)).toBe(MESSAGE_INCONNU);
    expect(messageLisible({ code: 'XX000', message: 'relation "x" does not exist' })).toBe(MESSAGE_INCONNU);
  });

  it('retire les renvois internes a une decision', () => {
    expect(sansRenvoiDecision('Tarif absent (D-033)')).toBe('Tarif absent');
    expect(sansRenvoiDecision('Signature refusee (D-022, D-025)')).toBe('Signature refusee');
    expect(sansRenvoiDecision('Quantite (net CBG, D-148) depassee')).toBe('Quantite (net CBG) depassee');
    const e = traduireErreur('Tarif absent (D-033)');
    expect(e.message).toBe('Tarif absent');
    expect(e.detail).toBe('Tarif absent (D-033)');
  });

  it('reconnait les messages bruts', () => {
    expect(estMessageTechnique('JWT expired')).toBe(true);
    expect(estMessageTechnique('Le motif est obligatoire')).toBe(false);
  });
});
