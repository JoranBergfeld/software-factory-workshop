---
title: Show the payment status on the order details page
---

## The problem

A customer who opens an order in the web app sees its order status but not whether the payment went through. They write to support to ask.

## The outcome you want

The order details page shows the payment status next to the order status: pending, succeeded or failed.

## How you will know it works

Open an order whose payment failed. The page says "Payment failed". Open a paid order. The page says "Payment succeeded".

## Where

`src/WebApp`, the order details page. The Ordering API already returns the order status.
