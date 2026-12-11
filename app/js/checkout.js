// Prices a basket into a draft order. It stores nothing.
// revision names this copy of the file. The Operate revisions replace the file.

(function () {
const revision = "shop";

function deliveryFee(total) {
  return total >= 50 ? 0 : 5;
}

function draftOrder(items) {
  const orderItems = items.map((item) => ({
    productId: item.productId,
    productName: item.productName ?? item.name,
    unitPrice: item.unitPrice ?? item.price,
    quantity: item.quantity,
  }));
  const total = orderItems.reduce((sum, item) => sum + item.unitPrice * item.quantity, 0);
  return {
    orderItems,
    total,
    deliveryFee: deliveryFee(total),
    revision,
  };
}

globalThis.Shop = globalThis.Shop || {};
globalThis.Shop.revision = revision;
globalThis.Shop.deliveryFee = deliveryFee;
globalThis.Shop.draftOrder = draftOrder;
})();
