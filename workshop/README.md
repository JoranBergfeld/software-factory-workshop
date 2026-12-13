# Price sorting and a broken checkout

Open the files below from the extracted shop-workshop ZIP in Finder on macOS or File Explorer on Windows. Use the same browser throughout. You can work offline.

## 1. Agree on what "sort by price" means

Open starter/index.html and set Max price to 20. The $9 map comes last.

Write down how you would test this request. If you have a coding agent, ask it for a test case and compare notes.

> I want the cheapest items first. Keep my price limit when I change the order, and remember my choice when I come back.

Read ticket 1 in the tickets folder. The shopper didn't say how to handle ties. The spec says the lower product ID comes first in both directions.

## 2. Review the change

Open preview/index.html. Set Max price to 20 again.

| Choose | First item |
| --- | --- |
| Default | Cedar Camp Mug, $14 |
| Price low to high | Paper Trail Map, $9 |
| Price high to low | Northwater Bottle, $18 |

Reload. The sort choice should survive if the browser allows storage. When the price limit clears, the $210 tent should come first in descending order.

Ticket 1 records the agent's proposed change and the checks that ran. Compare the revision in the Build handoff with the one beside the test results. If they differ, ask for a new test run before approving the change.

## 3. Diagnose the checkout failure

Open faulty/index.html. Add Alpine Fusion Goggles and click Checkout. Then add Wanderer Black Hiking Boots and click Checkout again.

| Basket | Expected | What the shopper sees |
| --- | --- | --- |
| Goggles | $42 plus $5 delivery | A working checkout |
| Goggles and boots | $130 with free delivery | Checkout is unavailable. |

The price sort still works. A later checkout change broke baskets with two different products. Restoring the starter would also remove the sort.

## 4. Check the recovery

Open recovered/index.html. Repeat the two-product checkout and check that the sort control still works. Compare fault.png and recovery.png with your results.

Read tickets 2 and 3. The incident records what failed. The new ticket asks for a test before the next release. Reload faulty/index.html and add the goggles twice. Checkout works because the basket has one line with a quantity of two. A regression test needs two distinct products.

The workshop uses recorded agent replies. The browser checks, screenshots and ticket history come from the run that produced this ZIP.
