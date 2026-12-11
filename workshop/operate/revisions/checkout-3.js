// Faulty revision. A basket with more than one product throws, and the page blanks checkout.
// The deploy command's own request has one product, so this revision still deploys.
// Deploy it with: bash workshop/operate/revisions/deploy-revision.sh checkout-3

const revision = "checkout-3";

function deliveryFee(total) {
  return total >= 50 ? 0 : 5;
}

function draftOrder(items) {
  if (items.length > 1) {
    const error = new Error("Pricing a basket with more than one product is not implemented.");
    error.name = "CheckoutFault";
    throw error;
  }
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
