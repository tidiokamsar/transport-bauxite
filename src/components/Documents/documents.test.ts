import { describe, expect, it } from 'vitest';
import {
  FAMILLES, MENTIONS_PREUVE_ETAPE, MODELE_PAR_TYPE, PREUVES, STATUTS_DOCUMENT, estSignable, pieceHorsRetour, typeScan,
} from './documents';

describe('documents des fiches', () => {
  it('mappe chaque type de fiche du cycle vers son modele documentaire', () => {
    expect(MODELE_PAR_TYPE.rotations).toBe('FR');
    expect(MODELE_PAR_TYPE.pointage_engins).toBe('FP');
    expect(MODELE_PAR_TYPE.carburant).toBe('FC');
    expect(MODELE_PAR_TYPE.immobilisation).toBe('FIMM');
    expect(MODELE_PAR_TYPE.retour_atelier).toBe('FRET');
    expect(MODELE_PAR_TYPE.intervention_loueur).toBe('FM');
    expect(MODELE_PAR_TYPE.securite).toBe('FSEC');
    expect(MODELE_PAR_TYPE.accident).toBe('FACC');
    expect(MODELE_PAR_TYPE.incident).toBe('FINC');
    expect(MODELE_PAR_TYPE.environnement).toBe('FENV');
  });

  it('ne considere signables que les documents generes ou en signature', () => {
    expect(estSignable('genere')).toBe(true);
    expect(estSignable('en_signature')).toBe(true);
    expect(estSignable('signe')).toBe(false);
    expect(estSignable('archive')).toBe(false);
    expect(estSignable('a_corriger')).toBe(false);
  });

  it('decrit chaque statut et famille sans valeur implicite', () => {
    expect(STATUTS_DOCUMENT.genere.texte).toBe('Généré');
    expect(STATUTS_DOCUMENT.a_corriger.teinte).toBe('rouge');
    expect(FAMILLES.officiel).toBe('Document officiel');
    expect(PREUVES.map((p) => p.valeur)).toContain('signature_manuscrite_papier');
    expect(PREUVES.map((p) => p.valeur)).toContain('visa_interne');
  });

  it('preuves d\'etape (D-255) : mention non qualifiee, types de scan, pieces hors retour', () => {
    expect(MENTIONS_PREUVE_ETAPE.signature_ecran).toContain('sans valeur de signature électronique qualifiée');
    expect(MENTIONS_PREUVE_ETAPE.scan_papier).toContain('sans valeur de signature électronique qualifiée');
    expect(typeScan('papier.PDF')).toBe('application/pdf');
    expect(typeScan('photo.jpeg')).toBe('image/jpeg');
    expect(typeScan('note.docx')).toBeNull();
    expect(typeScan('sans_extension')).toBeNull();
    expect(pieceHorsRetour('document/a/original-b.pdf')).toBe(true);
    expect(pieceHorsRetour('document/a/signature-b.png')).toBe(true);
    expect(pieceHorsRetour('document/a/scan-etape-b.pdf')).toBe(false);
    expect(pieceHorsRetour('document/a/b.pdf')).toBe(false);
  });
});
