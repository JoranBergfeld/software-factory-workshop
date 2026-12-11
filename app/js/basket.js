// The basket lives in memory. An out-of-stock product can be added: stock is not checked.

(function () {
function createBasket() {
  const lines = [];

  return {
    lines() {
      return lines.map((line) => ({ ...line }));
    },
    add(product, quantity = 1) {
      if (!product || quantity < 1) return;
      const existing = lines.find((line) => line.productId === product.id);
      if (existing) {
        existing.quantity += quantity;
        return;
      }
      lines.push({
        productId: product.id,
        name: product.name,
        price: product.price,
        quantity,
      });
    },
    setQuantity(productId, quantity) {
      const index = lines.findIndex((line) => line.productId === productId);
      if (index < 0) return;
      if (quantity < 1) {
        lines.splice(index, 1);
        return;
      }
      lines[index].quantity = quantity;
    },
    remove(productId) {
      const index = lines.findIndex((line) => line.productId === productId);
      if (index >= 0) lines.splice(index, 1);
    },
    clear() {
      lines.splice(0, lines.length);
    },
    count() {
      return lines.reduce((sum, line) => sum + line.quantity, 0);
    },
  };
}

globalThis.Shop = globalThis.Shop || {};
globalThis.Shop.createBasket = createBasket;
})();
