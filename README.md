# Software factory workshop

A shopper wants to see the cheapest products first. Your agent adds a price sort. Later, checkout fails when the basket holds two different products. Which version can you restore without losing the sort?

```mermaid
flowchart LR
  A[Shopper request] --> B[Agree on a test]
  B --> C[Agent adds price sort]
  C --> D[Review and release]
  D --> E[Checkout fails]
  E --> F[Restore the working shop]
  F -->|File a regression test| B
```

## Start here

You need a browser and the workshop ZIP. The same files work on macOS and Windows.

1. Get `shop-workshop.zip` from your instructor, or sign in to GitHub and open a [successful workshop run](https://github.com/JoranBergfeld/software-factory-workshop/actions/workflows/workshop-tests.yml). Under **Artifacts**, download **shop-workshop**.
2. On macOS, double-click the ZIP. On Windows, right-click it and choose **Extract All**.
3. Open `starter/index.html` in the extracted folder. Set **Max price** to `20`. The cheapest item, Paper Trail Map ($9), appears last.

[Work through the price-sort request](workshop/README.md). The same instructions are in `START.txt` in the ZIP.

## If you already have the source

Open `app/index.html` for the starter shop. The workshop ZIP also contains the tested change, the broken checkout and the recovered shop. GitHub's **Code → Download ZIP** contains only the source.

[Instructor guide](workshop/demo/README.md) · [Run the automation](workshop/MAINTAINERS.md) · [Glossary](GLOSSARY.md)
