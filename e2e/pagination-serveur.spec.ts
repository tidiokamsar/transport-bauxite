import { expect, test, type Route } from '@playwright/test';
import { PROFIL, simulerApi } from './api-simulee';

// Pagination serveur de PageListe (T2-17, R-04) sur la liste des factures,
// avec l'API simulee : 5 000 factures generees et etiquetees « TEST- »
// (n'existent que dans ce test). Compte exact affiche, page 50 atteignable,
// recherche, filtre et tri transmis au serveur, export par lots.

const TOTAL = 5000;
// Le compte exact est lu dans Content-Range : l'en-tete doit etre expose au navigateur (CORS), comme le fait PostgREST.
const repondre = (route: Route, corps: unknown, plage: string) => route.fulfill({
  status: 200, contentType: 'application/json', body: JSON.stringify(corps),
  headers: { 'content-range': plage, 'access-control-allow-origin': '*', 'access-control-expose-headers': 'Content-Range' },
});
const facture = (i: number) => ({
  id: `f${i}`, numero: `TEST-${String(i).padStart(4, '0')}`, type: 'facture', contrat_id: 'c1', reconciliation_id: null, facture_origine_id: null,
  objet: `Facture de test ${i}`, devise: 'USD', taux_taxe_pct: 18, montant_ht: 100, montant_taxe: 18, montant_ttc: 118, statut: 'emise',
  date_emission: '2026-11-01', date_echeance: null, prepare_le: '2026-11-01T08:00:00Z', signee_le: null, prepare_par: null, motif: null,
});

test.describe('Pagination serveur des listes', () => {
  test('factures : compte exact, page 50, recherche, filtre et tri cote serveur', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, contrats: [{ id: 'c1', reference: 'CBG-2026-01', contrepartie: 'CBG' }] });
    const requetes: URLSearchParams[] = [];
    await page.route('**/rest/v1/factures?*', (route) => {
      const url = new URL(route.request().url());
      if (route.request().method() === 'HEAD') return repondre(route, null, '*/3');
      requetes.push(url.searchParams);
      const offset = Number(url.searchParams.get('offset') ?? 0);
      const limit = Number(url.searchParams.get('limit') ?? TOTAL);
      const filtre = url.searchParams.has('or') || url.searchParams.has('statut');
      const total = filtre ? 2 : TOTAL;
      const lignes = Array.from({ length: Math.max(0, Math.min(limit, total - offset)) }, (_, k) => facture(offset + k + 1));
      return repondre(route, lignes, lignes.length ? `${offset}-${offset + lignes.length - 1}/${total}` : `*/${total}`);
    });

    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/invoices');
    await expect(page.getByText('5 000 résultats')).toBeVisible();
    await expect(page.getByText('1 à 25 sur 5 000')).toBeVisible();
    await expect(page.getByText('3 facture(s) attendent votre signature.')).toHaveCount(0); // profil administrateur, pas DG
    expect(requetes.at(-1)?.get('offset')).toBe('0');
    expect(requetes.at(-1)?.get('limit')).toBe('25');
    expect(requetes.at(-1)?.get('order')).toBe('prepare_le.desc.nullslast');

    await page.getByRole('button', { name: 'Suivante' }).click();
    await expect(page.getByText('26 à 50 sur 5 000')).toBeVisible();
    expect(requetes.at(-1)?.get('offset')).toBe('25');

    await page.goto('/#/invoices?page=50&taille=100');
    await expect(page.getByText('4 901 à 5 000 sur 5 000')).toBeVisible();
    await expect(page.getByText('Page 50 / 50')).toBeVisible();
    await expect(page.getByRole('button', { name: 'Fiche TEST-5000' })).toBeVisible();

    await page.getByRole('button', { name: 'Numéro' }).click();
    await expect.poll(() => requetes.at(-1)?.get('order')).toBe('numero.asc.nullslast,prepare_le.desc.nullslast');

    await page.getByLabel('Filtrer : Statut').selectOption('emise');
    await expect.poll(() => requetes.at(-1)?.get('statut')).toBe('eq.emise');
    await expect(page.getByText('2 résultats')).toBeVisible();

    await page.getByLabel('Rechercher').fill('TEST-0001');
    await expect.poll(() => requetes.at(-1)?.get('or')).toBe('(numero.ilike."*TEST-0001*",objet.ilike."*TEST-0001*")');
  });

  test('liste chargee en entier : la limite atteinte est annoncee', async ({ page }) => {
    const postes = Array.from({ length: 500 }, (_, i) => ({
      id: `p${i}`, date_poste: '2026-11-01', shift_id: 's1', site_id: 'x1', responsable_id: null, statut: 'planifie',
      consignes_recues: null, consignes_sortie: null, rapport: null, bilan: null, ouvert_le: '2026-11-01T06:00:00Z', cloture_le: null, valide_le: null,
    }));
    await simulerApi(page, { profiles: PROFIL, postes, work_shifts: [], sites: [], drivers: [] });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/postes');
    await expect(page.getByText(/Affichage limité aux 500 lignes les plus récentes/)).toBeVisible();
  });
});
