import { createBasket } from "./basket.js";
import { filterByName, filterByPrice, products, searchHeading } from "./catalog.js";
import { draftOrder } from "./checkout.js";
import { visualFault } from "./fault.js";
import { createOrderBook } from "./orders.js";

const basket = createBasket();
const orders = createOrderBook(globalThis.localStorage);

const catalogEl = document.querySelector("#catalog");
const basketEl = document.querySelector("#basket");
const checkoutEl = document.querySelector("#checkout");
const summaryEl = document.querySelector("#order-summary");
const ordersEl = document.querySelector("#orders");
const searchEl = document.querySelector("#search");
const maxPriceEl = document.querySelector("#max-price");
const basketCountEl = document.querySelector("#basket-count");

function faultOn() {
  const params = new URLSearchParams(globalThis.location?.search ?? "");
  return visualFault || params.get("fault") === "checkout";
}

function money(amount) {
  return `$${amount}`;
}

function visibleProducts() {
  const named = filterByName(products, searchEl.value.trim());
  const max = maxPriceEl.value === "" ? null : Number(maxPriceEl.value);
  return filterByPrice(named, null, Number.isFinite(max) ? max : null);
}

function renderCatalog() {
  const items = visibleProducts();
  const query = searchEl.value.trim();
  catalogEl.replaceChildren();
  const heading = document.createElement("h2");
  heading.textContent = "Catalog";
  catalogEl.append(heading);
  if (query) {
    const results = document.createElement("p");
    results.id = "search-results";
    results.innerHTML = searchHeading(query);
    catalogEl.append(results);
  }
  if (items.length === 0) {
    const empty = document.createElement("p");
    empty.textContent = "No products match.";
    catalogEl.append(empty);
    return;
  }
  const list = document.createElement("ul");
  list.className = "product-list";
  for (const product of items) {
    const item = document.createElement("li");
    item.className = "product";
    const name = document.createElement("h3");
    name.textContent = product.name;
    const meta = document.createElement("p");
    const stock = product.stock > 0 ? `${product.stock} in stock` : "Out of stock";
    meta.textContent = `${money(product.price)} · ${product.type} · ${stock}`;
    const add = document.createElement("button");
    add.type = "button";
    add.textContent = `Add ${product.name}`;
    add.addEventListener("click", () => {
      basket.add(product, 1);
      render();
    });
    item.append(name, meta, add);
    list.append(item);
  }
  catalogEl.append(list);
}

function renderBasket() {
  basketEl.replaceChildren();
  const heading = document.createElement("h2");
  heading.textContent = "Basket";
  basketEl.append(heading);
  const lines = basket.lines();
  basketCountEl.textContent = String(basket.count());
  if (lines.length === 0) {
    const empty = document.createElement("p");
    empty.textContent = "The basket is empty.";
    basketEl.append(empty);
    return;
  }
  const list = document.createElement("ul");
  for (const line of lines) {
    const item = document.createElement("li");
    item.textContent = `${line.quantity} × ${line.name} (${money(line.price)})`;
    const remove = document.createElement("button");
    remove.type = "button";
    remove.textContent = `Remove ${line.name}`;
    remove.addEventListener("click", () => {
      basket.remove(line.productId);
      render();
    });
    item.append(remove);
    list.append(item);
  }
  basketEl.append(list);
}

function blankCheckout(error) {
  console.error(error);
  checkoutEl.dataset.fault = "blank";
  summaryEl.replaceChildren();
  let note = checkoutEl.querySelector(".fault-note");
  if (!note) {
    note = document.createElement("p");
    note.className = "fault-note";
    checkoutEl.append(note);
  }
  note.textContent = "Checkout is unavailable.";
}

function renderCheckout() {
  checkoutEl.dataset.fault = "";
  checkoutEl.querySelector(".fault-note")?.remove();
  summaryEl.replaceChildren();
  const lines = basket.lines();
  if (lines.length === 0) {
    const empty = document.createElement("p");
    empty.textContent = "Add a product before checkout.";
    summaryEl.append(empty);
    return;
  }
  if (faultOn()) {
    blankCheckout(new Error("the checkout panel was removed by the visual fault"));
    return;
  }
  let draft;
  try {
    draft = draftOrder(lines.map((line) => ({
      productId: line.productId,
      productName: line.name,
      unitPrice: line.price,
      quantity: line.quantity,
    })));
  } catch (error) {
    blankCheckout(error);
    return;
  }
  const total = document.createElement("p");
  total.textContent = `Total ${money(draft.total)}, delivery ${money(draft.deliveryFee)}.`;
  summaryEl.append(total);
  if (draft.note) {
    const note = document.createElement("p");
    note.textContent = draft.note;
    summaryEl.append(note);
  }
  const place = document.createElement("button");
  place.type = "button";
  place.id = "place-order";
  place.textContent = "Place order";
  place.addEventListener("click", () => {
    orders.place(draft);
    basket.clear();
    render();
  });
  summaryEl.append(place);
}

function renderOrders() {
  ordersEl.replaceChildren();
  const heading = document.createElement("h2");
  heading.textContent = "Orders";
  ordersEl.append(heading);
  const placed = orders.list();
  if (placed.length === 0) {
    const empty = document.createElement("p");
    empty.textContent = "No orders yet.";
    ordersEl.append(empty);
    return;
  }
  const list = document.createElement("ol");
  for (const order of placed) {
    const item = document.createElement("li");
    const names = order.items.map((entry) => entry.productName).join(", ");
    item.textContent = `Order ${order.id}: ${names} (${money(order.total)})`;
    list.append(item);
  }
  ordersEl.append(list);
}

function render() {
  renderCatalog();
  renderBasket();
  renderCheckout();
  renderOrders();
}

searchEl.addEventListener("input", render);
maxPriceEl.addEventListener("input", render);
document.querySelector("#checkout-button").addEventListener("click", () => {
  checkoutEl.scrollIntoView();
  renderCheckout();
});

render();
