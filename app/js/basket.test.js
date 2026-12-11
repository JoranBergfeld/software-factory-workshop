import assert from "node:assert/strict";
import test from "node:test";
import "./basket.js";

const { createBasket } = globalThis.Shop;

const poster = { id: 5, name: "Summit Poster", price: 12, stock: 0 };

test("an out-of-stock product can be added", () => {
  const basket = createBasket();
  basket.add(poster, 1);
  assert.equal(basket.count(), 1);
  assert.equal(basket.lines()[0].name, "Summit Poster");
});

test("adding the same product increases the quantity", () => {
  const basket = createBasket();
  basket.add(poster, 1);
  basket.add(poster, 2);
  assert.equal(basket.lines()[0].quantity, 3);
});

test("a quantity below 1 removes the line", () => {
  const basket = createBasket();
  basket.add(poster, 1);
  basket.setQuantity(poster.id, 0);
  assert.equal(basket.count(), 0);
});
