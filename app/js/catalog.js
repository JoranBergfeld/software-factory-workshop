// Catalog of the workshop shop. Prices are whole currency units.
//
// Two filters are wrong on purpose, so the brownfield labs have something to change:
// the name filter compares case, and the price filter ignores its minimum.

(function () {
const products = [
  { id: 1, name: "Alpine Fusion Goggles", price: 42, stock: 6, type: "Snow" },
  { id: 2, name: "Wanderer Black Hiking Boots", price: 88, stock: 4, type: "Trail" },
  { id: 3, name: "Adventurer GPS Watch", price: 120, stock: 3, type: "Navigation" },
  { id: 4, name: "Cedar Camp Mug", price: 14, stock: 20, type: "Camp" },
  { id: 5, name: "Summit Poster", price: 12, stock: 0, type: "Camp" },
  { id: 6, name: "Ridge Line Tent", price: 210, stock: 2, type: "Camp" },
  { id: 7, name: "Northwater Bottle", price: 18, stock: 15, type: "Trail" },
  { id: 8, name: "Lowland Wool Socks", price: 11, stock: 30, type: "Trail" },
  { id: 9, name: "Granite Stove", price: 64, stock: 5, type: "Camp" },
  { id: 10, name: "Paper Trail Map", price: 9, stock: 8, type: "Navigation" },
];

function productById(id) {
  return products.find((product) => product.id === id) ?? null;
}

// Matches the start of the name. "alpine" matches nothing; "Alpine" matches the goggles.
function filterByName(items, name) {
  if (!name) return items.slice();
  return items.filter((item) => item.name.startsWith(name));
}

// min is accepted and not applied. A range of 100 to 20 returns items at or below 20,
// including items below 100.
function filterByPrice(items, min, max) {
  return items.filter((item) => max == null || item.price <= max);
}

function filterByType(items, type) {
  if (!type) return items.slice();
  return items.filter((item) => item.type === type);
}

function inStock(product) {
  return product.stock > 0;
}

// Escapes text that the page inserts as HTML. The Review lab's seeded change removes this.
function searchHeading(query) {
  const safe = String(query).replace(/[&<>"']/g, (character) => ({
    "&": "&amp;",
    "<": "&lt;",
    ">": "&gt;",
    '"': "&quot;",
    "'": "&#39;",
  }[character]));
  return `Results for ${safe}`;
}

globalThis.Shop = globalThis.Shop || {};
globalThis.Shop.products = products;
globalThis.Shop.productById = productById;
globalThis.Shop.filterByName = filterByName;
globalThis.Shop.filterByPrice = filterByPrice;
globalThis.Shop.inStock = inStock;
globalThis.Shop.searchHeading = searchHeading;
})();
