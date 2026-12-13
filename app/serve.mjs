// Serve the shop directly.
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { fileURLToPath } from "node:url";
const serveRoot = path.dirname(fileURLToPath(import.meta.url));
const port = Number(process.env.SHOP_PORT || process.env.PORT || 5045);

const types = {
  ".html": "text/html; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
};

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
  const target = fileFor(url.pathname);
  if (!target || !fs.existsSync(target) || !fs.statSync(target).isFile()) {
    send(response, 404, "not found", "text/plain; charset=utf-8");
    return;
  }
  const extension = path.extname(target);
  send(response, 200, fs.readFileSync(target), types[extension] || "application/octet-stream");
});

server.listen(port, "127.0.0.1", () => {
  process.stdout.write(`shop http://127.0.0.1:${port}/\n`);
});
