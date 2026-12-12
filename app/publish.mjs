// Refresh the snapshot that app/serve.mjs is serving, from the current app/ tree.
// The deploy command runs this. It does not start a server and it does not compile.

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { copySite } from "./copy-site.mjs";

const appDir = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(appDir, "..");
const publishDir = process.env.SHOP_PUBLISH || path.join(repoRoot, ".shop-publish");

fs.mkdirSync(publishDir, { recursive: true });
copySite(appDir, publishDir);
process.stdout.write(`published ${publishDir}\n`);
