// Playwright smoke check for a deployed shop.
// It opens SHOP_URL (default http://localhost:5045/), adds two products and
// checks that checkout rendered. A console error or a blank checkout panel fails.
//
// Needs the playwright package from `npm install` in the repository root.
// The app itself does not. See workshop/operate/README.md.

import process from "node:process";

const base = process.env.SHOP_URL || "http://localhost:5045";

let chromium;
try {
  ({ chromium } = await import("playwright"));
} catch {
  process.stderr.write("visual-smoke: playwright is not installed. Run npm install in the repository root.\n");
  process.exit(2);
}

const browser = await chromium.launch();
const page = await browser.newPage();
const errors = [];
page.on("console", (message) => {
  if (message.type() === "error") errors.push(message.text());
});
page.on("pageerror", (error) => {
  errors.push(error.message);
});

try {
  await page.goto(base, { waitUntil: "domcontentloaded" });
  await page.getByRole("heading", { name: "Catalog" }).waitFor();
  await page.getByRole("button", { name: "Add Alpine Fusion Goggles" }).click();
  await page.getByRole("button", { name: "Add Wanderer Black Hiking Boots" }).click();
  await page.getByRole("button", { name: "Checkout" }).click();
  const fault = await page.locator("#checkout").getAttribute("data-fault");
  const summary = (await page.locator("#order-summary").innerText()).trim();
  if (fault === "blank" || summary.length === 0 || errors.length > 0) {
    const detail = errors[0] || "the checkout panel is blank";
    process.stdout.write(`FAIL: checkout panel is blank; ${detail}\n`);
    process.exitCode = 1;
  } else {
    process.stdout.write(`PASS: checkout rendered; ${summary}\n`);
  }
} catch (error) {
  process.stdout.write(`FAIL: checkout panel is blank; ${error instanceof Error ? error.message : error}\n`);
  process.exitCode = 1;
} finally {
  await browser.close();
}
