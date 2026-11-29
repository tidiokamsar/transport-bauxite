import { describe, expect, it } from 'vitest';
import { LISTE_BLANCHE_INITIALE } from '../../lib/fileHorsLigne';
import { estCopiable } from '../../lib/copiesLecture';
import {
  FONCTION_TERRAIN, argsMouvement, argsPneu, argsReception, chercherDansCopie, dateSaisie, erreursMouvement, erreursPneu,
  erreursReception, erreursTransfert, gestesPossibles, nombreSaisi, type SaisieMouvement, type SaisiePneu, type SaisieReception,
} from './terrain';

// Saisies terrain (D-241) : controles avant envoi, arguments, recherche hors connexion.

const MAINTENANT = new Date('2026-11-29T10:00:00Z').getTime();
const QUAND = '2026-11-29T09:00';

describe('liste blanche et copies (D-241)', () => {
  it('chaque fonction terrain est dans la file hors ligne locale', () => {
    for (const f of Object.values(FONCTION_TERRAIN)) expect(LISTE_BLANCHE_INITIALE).toContain(f);
  });
  it('les referentiels terrain sont copiables sur le poste', () => {
    expect(['terrain-cuves', 'terrain-articles', 'terrain-pneus', 'terrain-engins'].every(estCopiable)).toBe(true);
  });
});

describe('saisies', () => {
  it('nombres et dates', () => {
    expect(nombreSaisi('1 200,5')).toBe(1200.5);
    expect(nombreSaisi('abc')).toBeNull();
    expect(dateSaisie('2026-11-29T12:00', MAINTENANT)).toBeNull();
    expect(dateSaisie(QUAND, MAINTENANT)).not.toBeNull();
  });

  it('reception CBG : motif exige si les volumes different du bon', () => {
    const f: SaisieReception = { livraison: 'l', cuve: 'c', quand: QUAND, mesure: '7990', accepte: '7990', methode: 'jauge', motif: '' };
    expect(erreursReception(f, 8000, MAINTENANT).some((e) => e.includes('motif requis'))).toBe(true);
    expect(erreursReception({ ...f, motif: 'evaporation' }, 8000, MAINTENANT)).toEqual([]);
    expect(erreursReception({ ...f, accepte: '8100' }, 8000, MAINTENANT).some((e) => e.includes('ne dépasse pas'))).toBe(true);
    const a = argsReception('cle-12345678', { ...f, motif: 'x' }, MAINTENANT);
    expect(a.p_cle_client).toBe('cle-12345678');
    expect(a.p_volume_accepte).toBe(7990);
  });

  it('transfert : source et destination distinctes', () => {
    expect(erreursTransfert({ source: 'a', destination: 'a', litres: '10', quand: QUAND, reference: '', note: '' }, MAINTENANT))
      .toContain('Source et destination identiques.');
  });

  it('magasin : sortie vers un engin ou un OT, motif exige, lots au total', () => {
    const f: SaisieMouvement = { sens: 'exit', article: 'a', depot: 'd', quantite: '2', motif: 'vidange', quand: QUAND, engin: '', ordre: '', reference: '', prix: '', lots: '' };
    expect(erreursMouvement(f, 'aucun', MAINTENANT)).toContain('Sortie : engin ou ordre de travail destinataire requis.');
    expect(erreursMouvement({ ...f, engin: 'e' }, 'aucun', MAINTENANT)).toEqual([]);
    expect(erreursMouvement({ ...f, engin: 'e', lots: 'L1 1' }, 'lot', MAINTENANT).length).toBe(1);
    const a = argsMouvement('cle-12345678', { ...f, engin: 'e', lots: 'L1 2' }, 'lot', MAINTENANT);
    expect(a).toMatchObject({ p_type: 'exit', p_depot_source: 'd', p_depot_destination: null, p_vehicle_id: 'e', p_lots: [{ code: 'L1', quantite: 2 }] });
    const e = argsMouvement('cle-12345678', { ...f, sens: 'entry', prix: '25000', engin: 'e' }, 'aucun', MAINTENANT);
    expect(e).toMatchObject({ p_type: 'entry', p_depot_source: null, p_depot_destination: 'd', p_vehicle_id: null, p_prix_unitaire: 25000, p_lots: null });
  });

  it('pneus : gestes selon l\'etat, arguments par fonction', () => {
    expect(gestesPossibles('stored')).toEqual(['montage']);
    expect(gestesPossibles('active')).toEqual(['demontage', 'permutation']);
    expect(gestesPossibles('retired')).toEqual([]);
    const f: SaisiePneu = { geste: 'montage', pneu: 'p', engin: '', position: '', quand: QUAND, km: '', profondeur: '', motif: '', etat: 'stored', site: '' };
    expect(erreursPneu(f, MAINTENANT)).toEqual(['Engin requis : scannez le QR du camion.', 'Position requise.']);
    expect(argsPneu('cle-12345678', { ...f, engin: 'v', position: 'AV-G' }, MAINTENANT)).toMatchObject({ p_vehicle: 'v', p_position: 'AV-G', p_cle_client: 'cle-12345678' });
    expect(erreursPneu({ ...f, geste: 'demontage' }, MAINTENANT)).toEqual(['Motif du démontage requis.', 'Site de stockage du pneu requis.']);
  });
});

describe('scan hors connexion', () => {
  type L = { id: string; item_code: string; code_barres_fabricant: string | null };
  const articles: L[] = [{ id: 'A1', item_code: 'FIL-01', code_barres_fabricant: '3600000000017' }, { id: 'A2', item_code: 'HUI-02', code_barres_fabricant: null }];
  it('trouve par code exact, code-barres ou etiquette, jamais par approximation', () => {
    const champs: (keyof L)[] = ['item_code', 'code_barres_fabricant'];
    expect(chercherDansCopie({ action: 'chercher', objet: 'article', code: ' fil-01 ' }, articles, champs)?.id).toBe('A1');
    expect(chercherDansCopie({ action: 'chercher', objet: 'article', code: '3600000000017' }, articles, champs)?.id).toBe('A1');
    expect(chercherDansCopie({ action: 'ouvrir', objet: 'article', id: 'a2' }, articles, champs)?.id).toBe('A2');
    expect(chercherDansCopie({ action: 'chercher', objet: 'article', code: 'FIL' }, articles, champs)).toBeNull();
    expect(chercherDansCopie({ action: 'chercher', objet: 'article', code: 'FIL-01' }, null as L[] | null, champs)).toBeNull();
  });
});
