import { test, expect } from '@playwright/test';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

// Opening the file needs no server. Chromium blocks module imports from file://,
// so the page loads classic scripts. This project does not use the HTTP server.
test.use({ baseURL: undefined });

test('open index.html from disk and add a product', async ({ page }) => {
  const index = path.resolve('app/index.html');
  await page.goto(pathToFileURL(index).href);
  await expect(page.getByRole('heading', { name: 'Alpine Fusion Goggles' })).toBeVisible();
  await page.getByRole('button', { name: 'Add Alpine Fusion Goggles' }).click();
  await expect(page.locator('#basket-count')).toHaveText('1');
  await expect(page.locator('#basket')).toContainText('Alpine Fusion Goggles');
});
