import { test, expect } from '@playwright/test';

test('browse the catalog', async ({ page }) => {
  await page.goto('/');
  await expect(page.getByRole('heading', { name: 'Shop' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Alpine Fusion Goggles' })).toBeVisible();
  await expect(page.getByRole('heading', { name: 'Wanderer Black Hiking Boots' })).toBeVisible();
});

test('search is case-sensitive', async ({ page }) => {
  await page.goto('/');
  await page.getByLabel('Name').fill('alpine');
  await expect(page.getByText('No products match.')).toBeVisible();
  await page.getByLabel('Name').fill('Alpine');
  await expect(page.getByRole('heading', { name: 'Alpine Fusion Goggles' })).toBeVisible();
});

test('add two products and place an order', async ({ page }) => {
  await page.goto('/');
  await page.getByRole('button', { name: 'Add Alpine Fusion Goggles' }).click();
  await page.getByRole('button', { name: 'Add Cedar Camp Mug' }).click();
  await page.getByRole('button', { name: 'Checkout' }).click();
  await expect(page.locator('#order-summary')).toContainText('Total $56');
  await page.getByRole('button', { name: 'Place order' }).click();
  await expect(page.locator('#orders')).toContainText('Alpine Fusion Goggles');
  await expect(page.locator('#basket-count')).toHaveText('0');
});
