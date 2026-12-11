// Static server for the shop. No dependencies.
//
// By default it copies app/ into .shop-publish once, then serves that copy.
// An edit to app/ is not visible until app/publish.mjs refreshes the copy.
// SHOP_SNAPSHOT=0 serves app/ itself, so an edit is visible on the next request.
//
//   node app/serve.mjs
//   SHOP_PORT=8080 node app/serve.mjs
//
// GET / and the files under the served folder are the site.
// GET /health answers 200, which the deploy command waits for.
// POST /api/orders/draft prices the JSON basket with the served checkout.js.
// A throw in draftOrder answers 500. That is the same failure the page shows
// by blanking checkout. Opening index.html in a browser does not use this route.

import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { copySite } from "./copy-site.mjs";

const appDir = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(appDir, "..");
const publishDir = process.env.SHOP_PUBLISH || path.join(repoRoot, ".shop-publish");
const snapshot = process.env.SHOP_SNAPSHOT !== "0";
const port = Number(process.env.SHOP_PORT || process.env.PORT || 5045);

const types = {
  ".html": "text/html; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
};

if (snapshot) {
  fs.rmSync(publishDir, { recursive: true, force: true });
  copySite(appDir, publishDir);
}

const serveRoot = snapshot ? publishDir : appDir;

function oneMug() {
  return [{ productId: 4, productName: "Cedar Camp Mug", unitPrice: 14, quantity: 1 }];
}

async function price(raw) {
  const file = path.join(serveRoot, "js", "checkout.js");
  const source = fs.readFileSync(file, "utf8");
  // The page loads these files as classic scripts so index.html works from disk.
  // A file with no export is wrapped so this route can still call draftOrder.
  const moduleSource = /^\s*export\s/m.test(source)
    ? source
    : `${source}\nexport const draftOrder = globalThis.Shop.draftOrder;\nexport const deliveryFee = globalThis.Shop.deliveryFee;\nexport const revision = globalThis.Shop.revision;\n`;
  const mod = await import(`data:text/javascript,${encodeURIComponent(moduleSource)}`);
  let items = oneMug();
  if (raw) {
    const body = JSON.parse(raw);
    if (Array.isArray(body.items) && body.items.length > 0) {
      items = body.items.map((item) => ({
        productId: item.productId,
        productName: item.productName,
        unitPrice: item.unitPrice,
        quantity: item.quantity ?? 1,
      }));
    }
  }
  return mod.draftOrder(items);
}

function send(response, status, body, type) {
  response.writeHead(status, { "content-type": type, "cache-control": "no-store" });
  response.end(body);
}

function fileFor(urlPath) {
  if (urlPath === "/" || urlPath === "") return path.join(serveRoot, "index.html");
  const relative = path.normalize(decodeURIComponent(urlPath)).replace(/^[/\\]+/, "");
  if (relative.startsWith("..") || path.isAbsolute(relative)) return null;
  const target = path.join(serveRoot, relative);
  if (target !== serveRoot && !target.startsWith(serveRoot + path.sep)) return null;
  if (fs.existsSync(target) && fs.statSync(target).isDirectory()) return path.join(target, "index.html");
  return target;
}

const server = http.createServer(async (request, response) => {
  const url = new URL(request.url, "http://127.0.0.1");
  if (url.pathname === "/health") {
    send(response, 200, "ok", "text/plain; charset=utf-8");
    return;
  }
  if (url.pathname === "/api/orders/draft") {
    const chunks = [];
    for await (const chunk of request) chunks.push(chunk);
    try {
      const draft = await price(Buffer.concat(chunks).toString("utf8"));
      send(response, 200, JSON.stringify(draft), "application/json; charset=utf-8");
    } catch (error) {
      const body = JSON.stringify({
        status: 500,
        title: error instanceof Error ? error.message : String(error),
      });
      send(response, 500, body, "application/json; charset=utf-8");
    }
    return;
  }
  const target = fileFor(url.pathname);
  if (!target || !fs.existsSync(target) || !fs.statSync(target).isFile()) {
    send(response, 404, "not found", "text/plain; charset=utf-8");
    return;
  }
  const extension = path.extname(target);
  send(response, 200, fs.readFileSync(target), types[extension] || "application/octet-stream");
});

if (process.argv.includes("--detach")) {
  const child = server.listen(port, "127.0.0.1");
  child.unref();
  fs.writeFileSync(process.env.SHOP_PID_FILE || path.join(repoRoot, ".shop-publish.pid"), `${process.pid}\n`);
} else {
  server.listen(port, "127.0.0.1", () => {
    process.stdout.write(`shop http://127.0.0.1:${port}/\n`);
  });
}
