import { describe, expect, it, vi } from 'vitest';
import { buildCSV, documentImpression, exportToCSV, exportToPDF, formatDataForExport } from './exports';

describe('documentImpression (D-068)', () => {
  it('echappe titre, mentions, en-tetes et valeurs ; valeur absente laissee vide', () => {
    const html = documentImpression('Pilotage <b>', ['Période du 2026-11-01 au 2026-11-15'], [{ 'ind<1>': '<script>x</script>', valeur: null }]);
    expect(html).toContain('<title>Pilotage &lt;b&gt;</title>');
    expect(html).toContain('<th>ind&lt;1&gt;</th>');
    expect(html).toContain('<td>&lt;script&gt;x&lt;/script&gt;</td><td></td>');
    expect(html).not.toContain('<script>');
    expect(html).toContain('<p>Période du 2026-11-01 au 2026-11-15</p>');
  });

  it('sans ligne : « Sans données », aucun tableau', () => {
    const html = documentImpression('Vide', [], []);
    expect(html).toContain('<p>Sans données</p>');
    expect(html).not.toContain('<table>');
  });
});

describe('buildCSV', () => {
  it('renvoie une chaine vide sans donnees', () => {
    expect(buildCSV([])).toBe('');
  });

  it('prend les en-tetes de la premiere ligne', () => {
    const csv = buildCSV([
      { numero: 'T-1', tonnes: 40 },
      { numero: 'T-2', tonnes: 38.5 },
    ]);
    expect(csv).toBe('numero,tonnes\nT-1,40\nT-2,38.5');
  });

  it('rend null et undefined par un champ vide, sans valeur inventee', () => {
    const csv = buildCSV([{ a: null, b: undefined, c: 0 }]);
    expect(csv).toBe('a,b,c\n,,0');
  });

  it('entoure de guillemets les valeurs contenant une virgule', () => {
    expect(buildCSV([{ site: 'Sangaredi, carriere 2' }])).toBe('site\n"Sangaredi, carriere 2"');
  });

  it('double les guillemets internes', () => {
    expect(buildCSV([{ note: 'dit "urgent"' }])).toBe('note\n"dit ""urgent"""');
  });

  it('entoure de guillemets les valeurs multilignes', () => {
    expect(buildCSV([{ note: 'ligne 1\nligne 2' }])).toBe('note\n"ligne 1\nligne 2"');
  });

  it('garde vides les colonnes héritées dans le CSV et le tableau imprimé', () => {
    const heritee = Object.create({ Site: 'hors du rapport' });
    const lignes = [{ Site: 'site autorisé' }, heritee];
    expect(buildCSV(lignes)).toBe('Site\nsite autorisé\n');
    expect(documentImpression('Rapport', [], lignes)).not.toContain('hors du rapport');
  });

  it('ignore les cles absentes de la premiere ligne', () => {
    expect(buildCSV([{ a: 1 }, { a: 2, b: 3 }])).toBe('a\n1\n2');
  });

  it('protège les textes et conserve les nombres négatifs', () => {
    expect(buildCSV([{ '=Titre': '@test', nombre: -2 }])).toBe("'=Titre,nombre\n'@test,-2");
  });
});

describe('formatDataForExport', () => {
  it('mappe les vehicules sur les libelles francais', () => {
    const [ligne] = formatDataForExport(
      [
        {
          vehicle_number: 'V-01',
          vehicle_type: 'benne',
          make: 'Volvo',
          model: 'FMX',
          year: 2021,
          status: 'active',
          mileage: 120000,
          capacity_tonnes: 40,
          registration_number: 'RC-1234',
        },
      ],
      'vehicles'
    );
    expect(ligne).toEqual({
      'Numéro': 'V-01',
      'Type': 'benne',
      'Marque': 'Volvo',
      'Modèle': 'FMX',
      'Année': 2021,
      'Statut': 'active',
      'Kilométrage': 120000,
      'Capacité': 40,
      'Immatriculation': 'RC-1234',
    });
  });

  it('conserve les champs manquants comme undefined, sans valeur par defaut', () => {
    const [ligne] = formatDataForExport([{ trip_number: 'T-9' }], 'trips');
    expect(ligne['Numéro']).toBe('T-9');
    expect(ligne['Distance']).toBeUndefined();
    expect(ligne['Carburant']).toBeUndefined();
  });

  it.each([
    ['drivers', 8],
    ['trips', 9],
    ['fuel', 8],
    ['maintenance', 7],
    ['invoices', 8],
  ] as const)('produit les colonnes attendues pour %s', (type, nbColonnes) => {
    const [ligne] = formatDataForExport([{}], type);
    expect(Object.keys(ligne)).toHaveLength(nbColonnes);
  });

  it('renvoie les donnees telles quelles pour generic', () => {
    const data = [{ x: 1 }];
    expect(formatDataForExport(data, 'generic')).toBe(data);
  });

  it('s\'enchaine avec buildCSV', () => {
    const csv = buildCSV(formatDataForExport([{ order_number: 'OT-7', description: 'Vidange, filtres' }], 'maintenance'));
    expect(csv.split('\n')[0]).toBe('Ordre,Véhicule,Type,Description,Date,Coût,Statut');
    expect(csv.split('\n')[1]).toBe('OT-7,,,"Vidange, filtres",,,');
  });
});

describe('exportToPDF et printDocument (C8)', () => {
  it('échappe les textes du tableau imprimé', () => {
    const write = vi.fn();
    vi.stubGlobal('window', { open: () => ({ document: { write, close: vi.fn() }, print: vi.fn() }) });
    vi.useFakeTimers();
    try {
      exportToPDF('<titre>', [{ '<clé>': '<valeur>' }], 'rapport');
      const html = write.mock.calls[0][0];
      expect(html).toContain('<title>&lt;titre&gt;</title>');
      expect(html).toContain('<th>&lt;clé&gt;</th>');
      expect(html).toContain('<td>&lt;valeur&gt;</td>');
    } finally {
      vi.useRealTimers();
      vi.unstubAllGlobals();
    }
  });
});

describe('CSV de téléchargement', () => {
  it.each([
    ['\tZone', "'\tZone"], ['\rZone', "\"'\rZone\""], ['\nZone', "\"'\nZone\""],
    [' +Libellé', "' +Libellé"], ['-Zone', "'-Zone"], ['=Zone', "'=Zone"], ['@Zone', "'@Zone"],
  ])('conserve comme texte le libellé %j en tête et en cellule', (libelle, attendu) => {
    expect(buildCSV([{ [libelle]: libelle }])).toBe(attendu + '\n' + attendu);
  });

  it('conserve les décimales reçues sous forme de texte et le format des nombres', () => {
    const csv = buildCSV([{ poids: -0.125, exact: '12345678901234567890.012300', local: '3,50', code: '00017' }]);
    expect(csv).toBe('poids,exact,local,code\n-0.125,12345678901234567890.012300,"3,50",00017');
  });

  it('exporte dans l’ordre 50 000 lignes avec leur en-tête', () => {
    const lignes = Array.from({ length: 50_000 }, (_, index) => ({ numero: index + 1 }));
    expect(buildCSV(lignes).split('\n')).toEqual(['numero', ...lignes.map(l => String(l.numero))]);
  });

  it('télécharge un CSV UTF-8 avec un seul BOM et des libellés Unicode intacts', async () => {
    const lien = { setAttribute: vi.fn(), style: {}, click: vi.fn() };
    const body = { appendChild: vi.fn(), removeChild: vi.fn() };
    const creerURL = vi.spyOn(URL, 'createObjectURL').mockReturnValue('blob:test-csv');
    const libererURL = vi.spyOn(URL, 'revokeObjectURL').mockImplementation(() => {});
    vi.stubGlobal('document', { createElement: () => lien, body });
    vi.useFakeTimers();
    try {
      exportToCSV([{ 'Dépôt': 'Kamsar – 北京' }], 'rapport');
      const blob = creerURL.mock.calls[0][0];
      expect(new Uint8Array(await blob.arrayBuffer())).toEqual(new TextEncoder().encode('\uFEFFDépôt\nKamsar – 北京'));
      expect(blob.type).toBe('text/csv;charset=utf-8;');
      expect(lien.setAttribute).toHaveBeenCalledWith('download', expect.stringMatching(/^rapport_\d{4}-\d{2}-\d{2}\.csv$/));
      expect(lien.setAttribute).toHaveBeenCalledWith('href', 'blob:test-csv');
      expect(lien.click).toHaveBeenCalledOnce();
      expect(body.removeChild).toHaveBeenCalledWith(lien);
      vi.runAllTimers();
      expect(libererURL).toHaveBeenCalledWith('blob:test-csv');
    } finally {
      vi.useRealTimers();
      vi.unstubAllGlobals();
      vi.restoreAllMocks();
    }
  });
});
