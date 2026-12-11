import assert from "node:assert/strict";
import test from "node:test";
import "./checkout.js";

const { deliveryFee, draftOrder, revision } = globalThis.Shop;

const mug = { productId: 4, productName: "Cedar Camp Mug", unitPrice: 14, quantity: 1 };
const boots = { productId: 2, productName: "Wanderer Black Hiking Boots", unitPrice: 88, quantity: 1 };

test("a draft prices each line and names this revision", () => {
  const draft = draftOrder([mug]);
  assert.equal(draft.total, 14);
  assert.equal(draft.deliveryFee, 5);
  assert.equal(draft.revision, revision);
  assert.equal(draft.note, undefined);
});

test("delivery is free from 50", () => {
  assert.equal(deliveryFee(49), 5);
  assert.equal(deliveryFee(50), 0);
  assert.equal(draftOrder([mug, boots]).total, 102);
  assert.equal(draftOrder([mug, boots]).deliveryFee, 0);
});
