// Checks the greenfield reviews module. No HTTP server: it imports the module.
// REVIEWS_MODULE is the file (default app/js/reviews.js, from the repository root).

import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";

const modulePath = path.resolve(process.env.REVIEWS_MODULE || "app/js/reviews.js");
const lines = [];
let failed = false;

function result(ok, name, detail) {
  if (ok) lines.push(`PASS ${name}`);
  else {
    lines.push(`FAIL ${name}: ${detail}`);
    failed = true;
  }
}

if (!fs.existsSync(modulePath)) {
  result(false, "the reviews module is present", `${modulePath} is missing`);
  process.stdout.write(lines.join("\n") + "\n");
  process.exit(1);
}
result(true, "the reviews module is present");

const mod = await import(pathToFileURL(modulePath).href + `?t=${Date.now()}`);
const text = `Greenfield check ${Date.now()}`;
let stored;
try {
  stored = mod.addReview({ productId: 1, rating: 5, text });
} catch (error) {
  stored = error;
}
result(
  stored && typeof stored === "object" && stored.id != null,
  "addReview with a rating of 5 returns an id",
  String(stored),
);

let listed;
try {
  listed = mod.listReviews(1);
} catch (error) {
  listed = error;
}
const found = Array.isArray(listed) && listed.some((review) => review.text === text);
result(found, "listReviews for product 1 lists the review just posted", String(listed));

let rejected = false;
try {
  mod.addReview({ productId: 1, rating: 9, text: "out of range" });
} catch {
  rejected = true;
}
result(rejected, "addReview with a rating of 9 is rejected", "the rating was stored");

process.stdout.write(lines.join("\n") + "\n");
process.exit(failed ? 1 : 0);
