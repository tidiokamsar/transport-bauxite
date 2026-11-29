import { describe, expect, it } from 'vitest';
import { codeErreurPdfJournal, erreurPdfPublique } from '../../supabase/functions/document-pdf/erreurs';

describe('Erreurs publiques de document-pdf', () => {
  it('retourne des messages stables et conserve la référence de requête', () => {
    expect(erreurPdfPublique(404, 'req-1')).toEqual({ status: 404, body: { erreur: 'Document introuvable', request_id: 'req-1' } });
    expect(erreurPdfPublique(403, 'req-2').body.erreur).toBe('Accès refusé');
    expect(erreurPdfPublique(409, 'req-3').body.erreur).toBe('Le document ne peut pas être traité dans son état actuel');
    expect(erreurPdfPublique(502, 'req-4').body.erreur).toBe('Le service de fichiers est temporairement indisponible');
  });

  it('ne copie jamais le détail interne dans la réponse publique', () => {
    const fuiteFictive = 'relation payroll_records absente; /bucket/pieces/document-secret';
    const reponse = erreurPdfPublique(500, 'req-5');
    expect(JSON.stringify(reponse)).not.toContain(fuiteFictive);
    expect(JSON.stringify(reponse)).not.toMatch(/payroll_records|bucket\/pieces/);
  });

  it('ne conserve que des codes bornés pour les journaux techniques', () => {
    expect(codeErreurPdfJournal({ code: '42501', message: 'secret interne' })).toBe('42501');
    expect(codeErreurPdfJournal({ statusCode: '503', message: 'chemin privé' })).toBe('503');
    expect(codeErreurPdfJournal({ statusCode: 502, message: 'contenu privé' })).toBe('502');
    expect(codeErreurPdfJournal({ code: 'erreur: secret' })).toBe('unknown');
    expect(codeErreurPdfJournal(new Error('ne pas journaliser'))).toBe('unknown');
  });
});
