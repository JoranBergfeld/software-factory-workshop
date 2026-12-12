import assert from "node:assert/strict";
import test from "node:test";
import "./catalog.js";

const { filterByName, filterByPrice, products, searchHeading } = globalThis.Shop;

test("the name filter matches the start of a name in the same case", () => {
  const found = filterByName(products, "Alpine");
  assert.equal(found.length, 1);
  assert.equal(found[0].name, "Alpine Fusion Goggles");
});

test("the name filter misses a lower-case query", () => {
  assert.equal(filterByName(products, "alpine").length, 0);
  assert.equal(filterByName(products, "wanderer").length, 0);
});

test("an empty name returns every product", () => {
  assert.equal(filterByName(products, "").length, products.length);
});

test("the price filter applies the maximum and ignores the minimum", () => {
  const found = filterByPrice(products, 100, 20);
  assert.ok(found.every((product) => product.price <= 20));
  assert.ok(found.some((product) => product.price < 100));
});

test("searchHeading escapes HTML", () => {
  assert.equal(searchHeading("<b>"), "Results for &lt;b&gt;");
});
