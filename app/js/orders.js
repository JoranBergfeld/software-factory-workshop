// Orders stay in the browser. Pass a storage object in tests; the page uses localStorage.

(function () {
const key = "shop.orders";

function memoryStorage() {
  const values = new Map();
  return {
    getItem(name) {
      return values.has(name) ? values.get(name) : null;
    },
    setItem(name, value) {
      values.set(name, String(value));
    },
  };
}

function createOrderBook(storage = memoryStorage()) {
  function read() {
    const raw = storage.getItem(key);
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed : [];
  }

  function write(orders) {
    storage.setItem(key, JSON.stringify(orders));
  }

  return {
    list() {
      return read();
    },
    place(draft) {
      const orders = read();
      const order = {
        id: orders.length + 1,
        items: draft.orderItems,
        total: draft.total,
        deliveryFee: draft.deliveryFee,
        note: draft.note ?? null,
        placedAt: new Date().toISOString(),
      };
      orders.push(order);
      write(orders);
      return order;
    },
  };
}

globalThis.Shop = globalThis.Shop || {};
globalThis.Shop.createOrderBook = createOrderBook;
})();
