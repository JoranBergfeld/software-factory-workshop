import { chromium } from 'playwright';
import { pathToFileURL } from 'node:url';

export async function probe(url, screenshot) {
  const browser = await chromium.launch({env: Object.fromEntries(
    Object.entries(process.env).filter(([key]) => !/(TOKEN|SECRET|PASSWORD)/i.test(key))
  )});
  try {
    const page = await browser.newPage();
    page.setDefaultTimeout(8000);
    const errors = [];
    page.on('console', message => {
      if (message.type() === 'error') errors.push(message.text());
    });
    page.on('pageerror', error => errors.push(error.message));
    await page.goto(url);
    for (const name of ['Add Alpine Fusion Goggles', 'Add Wanderer Black Hiking Boots', 'Checkout']) {
      await page.getByRole('button', { name, exact: true }).click();
    }
    const summary = (await page.locator('#order-summary').innerText()).trim();
    const blank = await page.locator('#checkout').getAttribute('data-fault') === 'blank';
    if (screenshot) await page.screenshot({path: screenshot, fullPage: true});
    return {pass: !blank && summary.includes("Total $130,") && !errors.length, blank, summary, errors};
  } finally {
    await browser.close();
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const result = await probe(process.env.SHOP_URL || 'http://localhost:5045');
  console.log(result);
  if (!result.pass) process.exitCode = 1;
}
