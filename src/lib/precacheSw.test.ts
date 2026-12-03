import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { injecterPrecache, listePrecache, versionPrecache } from './precacheSw';
import { motifReportMiseAJour } from './miseAJour';

describe('Precache du service worker (T6-02)', () => {
  it('liste les fichiers du build, sans sw.js, cartes de source ni aide', () => {
    expect(listePrecache([
      'index.html', 'assets\\index-abc.js', 'assets/vue-1.js.map', 'sw.js', 'aide/index.html', 'favicon.svg', 'icones/icone-192.png', '.vite/manifest.json',
    ])).toEqual(['/', '/assets/index-abc.js', '/favicon.svg', '/icones/icone-192.png']);
  });

  it('version stable pour un meme contenu, differente sinon', () => {
    const h = (t: string) => Buffer.from(t).toString('hex');
    const v1 = versionPrecache([['b', '2'], ['a', '1']], h);
    expect(versionPrecache([['a', '1'], ['b', '2']], h)).toBe(v1);
    expect(versionPrecache([['a', '1'], ['b', '3']], h)).not.toBe(v1);
  });

  it('injecte version et liste dans le modele public/sw.js', () => {
    const modele = readFileSync(new URL('../../public/sw.js', import.meta.url), 'utf8');
    const sortie = injecterPrecache(modele, 'abc123', ['/', '/assets/a.js']);
    expect(sortie).toContain("const VERSION = 'abc123';");
    expect(sortie).toContain('const PRECACHE = ["/","/assets/a.js"];');
    expect(sortie).not.toContain("const VERSION = 'dev'");
    expect(() => injecterPrecache('rien', 'v', [])).toThrow('marqueurs');
    expect(() => injecterPrecache(modele, "x';alert(1)//", [])).toThrow('invalide');
  });

  it('le modele appelle skipWaiting a l\'installation (D-261) et exclut les donnees', () => {
    const modele = readFileSync(new URL('../../public/sw.js', import.meta.url), 'utf8');
    const install = modele.slice(modele.indexOf("addEventListener('install'"), modele.indexOf("addEventListener('message'"));
    expect(install).toContain('self.skipWaiting()');
    expect(modele).toMatch(/rest\|auth\|storage\|functions\|realtime\|pg\|graphql/);
  });
});

describe('Mise a jour silencieuse (D-261)', () => {
  it('reporte le rechargement pendant un envoi', () => {
    expect(motifReportMiseAJour({ envoye: 0, enEnvoi: false })).toBeNull();
    expect(motifReportMiseAJour({ envoye: 2, enEnvoi: false })).toContain('Envoi de saisies');
    expect(motifReportMiseAJour({ envoye: 0, enEnvoi: true })).not.toBeNull();
  });
});
