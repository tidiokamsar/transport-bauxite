import { expect, test } from '@playwright/test';
import { PROFIL, repondre, simulerApi } from './api-simulee';

// Vocabulaire metier et aides contextuelles (lot S2, D-259 proposee) avec
// l'API simulee : la source technique d'un chiffre reste consultable sous
// « D'où vient ce chiffre ? » ; un message brut de la base est traduit, son
// detail technique reste replie ; l'aide de l'ecran est sous le titre.

const INDICATEURS = [
  { periode_debut: '2026-11-01', periode_fin: '2026-11-15', calcule_le: '2026-11-15T12:00:00Z', detail: null,
    domaine: 'Carburant', code: 'litres_distribues', libelle: 'Litres distribués (validés)', valeur: 8300, unite: 'L', source: 'mouvements_carburant', fiabilite: 'mesure' },
];

test.describe('Vocabulaire et aides (lot S2)', () => {
  test('la source d\'un chiffre est repliee, visible a la demande', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, sites: [{ id: 's1', name: 'Mine Nimba' }] });
    await page.route('**/rest/v1/rpc/indicateurs_pilotage', (route) => repondre(route, INDICATEURS));
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/pilotage/commandement');
    await expect(page.getByText('À quoi sert cet écran :')).toBeVisible();
    const carte = page.getByTestId('kpi-litres_distribues');
    // Bulle fermee : masquee (hors de l'arbre d'accessibilite), texte present dans la page.
    const source = carte.getByRole('tooltip', { includeHidden: true });
    await expect(source).toHaveText('Source : mouvements_carburant');
    await expect(source).toBeHidden();
    const question = carte.getByRole('button', { name: 'D\'où vient ce chiffre ?' });
    // Au toucher ou au clic : la bulle reste ouverte une fois la souris partie ; Echap la referme.
    await question.click();
    await page.mouse.move(0, 0);
    await expect(source).toBeVisible();
    await expect(question).toHaveAttribute('aria-expanded', 'true');
    await question.press('Escape');
    await expect(source).toBeHidden();
  });

  test('un message brut de la base est traduit, le detail technique reste replie', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, sites: [{ id: 's1', name: 'Mine Nimba' }] });
    await page.route('**/rest/v1/costs*', (route) => route.fulfill({
      status: 403, contentType: 'application/json',
      body: JSON.stringify({ code: '42501', message: 'permission denied for table costs', details: null, hint: null }),
    }));
    await page.goto('/finance/couts');
    const alerte = page.getByRole('alert').filter({ hasText: 'Dépenses indisponibles' });
    await expect(alerte).toContainText('Dépenses indisponibles : Vous n\'avez pas le droit de faire cette action sur ce site.');
    await expect(alerte.getByText('permission denied for table costs', { exact: false })).toBeHidden();
    await alerte.getByText('Détail technique').click();
    await expect(alerte.getByText('permission denied for table costs', { exact: false })).toBeVisible();
  });
});
