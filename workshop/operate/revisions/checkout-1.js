// Known-older healthy revision. The captured telemetry shows it retired before the incident.
// Deploy it with: bash workshop/operate/revisions/deploy-revision.sh checkout-1

const revision = "checkout-1";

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
  return { orderItems, total, deliveryFee: deliveryFee(total), revision };
}

globalThis.Shop = globalThis.Shop || {};
globalThis.Shop.revision = revision;
globalThis.Shop.deliveryFee = deliveryFee;
globalThis.Shop.draftOrder = draftOrder;
