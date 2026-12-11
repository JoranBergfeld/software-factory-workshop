import assert from "node:assert/strict";
import test from "node:test";
import "./orders.js";

const { createOrderBook } = globalThis.Shop;

test("place stores the draft and lists it", () => {
  const book = createOrderBook();
  const order = book.place({
    orderItems: [{ productId: 4, productName: "Cedar Camp Mug", unitPrice: 14, quantity: 1 }],
    total: 14,
    deliveryFee: 5,
  });
  assert.equal(order.id, 1);
  assert.equal(book.list().length, 1);
  assert.equal(book.list()[0].items[0].productName, "Cedar Camp Mug");
});
