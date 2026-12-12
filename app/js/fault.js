// The Operate lane sets this to true in a deployed revision to blank the checkout panel.
// Opening the page with ?fault=checkout does the same thing without replacing this file.
// See workshop/operate/README.md.

(function () {
const visualFault = false;

globalThis.Shop = globalThis.Shop || {};
globalThis.Shop.visualFault = visualFault;
})();
