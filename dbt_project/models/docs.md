{% docs __overview__ %}
# Olist E-Commerce Business Analytics

Business-question models built with dbt on top of the Olist ELT warehouse.

* **Sources** – the warehouse built by `python -m src.transformation` (`staging`, `mart`). dbt reads it and
  never rebuilds it.
* **analytics_staging** – `stg_*` models: one per source table, renamed and typed for analysis.
* **analytics** – business models grouped by domain: `sales_*`, `customer_*`, `delivery_*`, `product_*`.

All models are tables (the warehouse rebuild uses `DROP TABLE ... CASCADE`, which would silently drop views).
Run `python -m src.analytics` to build and test everything.
{% enddocs %}

{% docs kpi_valid_order %}
**Valid order (valid sale)**: an order whose status is not `canceled` or `unavailable` **and** that has at
least one order item. Only valid orders count toward revenue, average order value and customer purchasing
KPIs. In-flight statuses (`shipped`, `invoiced`, `processing`, `approved`, `created`) are valid because the
sale was made. 8 orders have a revenue status but no items, so they are excluded: they have no value to count.
The status list is the dbt variable `non_revenue_statuses`.
{% enddocs %}

{% docs kpi_gross_revenue %}
**Gross revenue (GMV)** = Σ (item price + item freight) over the items of valid orders, in BRL. This is what
the customer was charged for the order, the same rule as the warehouse marts. Payments are reported
separately (`payments_collected`) because vouchers and installment interest make them differ slightly.
{% enddocs %}

{% docs kpi_product_revenue %}
**Product revenue** = Σ item price over the items of valid orders (gross revenue excluding freight).
{% enddocs %}

{% docs kpi_freight_revenue %}
**Freight revenue** = Σ item freight value over the items of valid orders. Olist charges freight per item.
{% enddocs %}

{% docs kpi_average_order_value %}
**Average order value (AOV)** = gross revenue ÷ number of valid orders.
{% enddocs %}

{% docs kpi_total_orders %}
**Total orders** = count of distinct `order_id` in any status. **Valid orders** = orders that count toward
revenue (see the valid order definition).
{% enddocs %}

{% docs kpi_unique_customer %}
**Unique customer** = distinct `customer_unique_id`. Olist issues a new `customer_id` for every order, so
`customer_id` must never be used to count customers. A customer's home location is their most recent order.
{% enddocs %}

{% docs kpi_purchasing_customer %}
**Purchasing customer** = a unique customer with at least one valid order.
{% enddocs %}

{% docs kpi_repeat_customer %}
**Repeat customer** = a purchasing customer with two or more valid orders. **Repeat customer rate** =
repeat customers ÷ purchasing customers. (The warehouse `mart.dim_customers.is_repeat_customer` counts
orders of any status; this analytics definition counts only valid orders, so it is stricter.)
{% enddocs %}

{% docs kpi_days_to_second_purchase %}
**Days to second purchase** = calendar days between a customer's first and second valid order (0 = same day).
{% enddocs %}

{% docs kpi_delivered_order %}
**Delivered order** = status `delivered` with a customer delivery date. All delivery durations and lateness
KPIs use delivered orders only (8 `delivered` orders have no delivery date and are excluded).
{% enddocs %}

{% docs kpi_delivery_days %}
**Delivery duration (days)** = (delivered to customer timestamp − purchase timestamp) in days, with decimals.
**Estimated delivery days** = estimated delivery date − purchase date (calendar days), i.e. the promise
shown to the customer.
{% enddocs %}

{% docs kpi_days_vs_estimate %}
**Days vs estimate** = delivery date − estimated delivery date, in calendar days. Negative = early,
0 = on the estimated day, positive = late.
{% enddocs %}

{% docs kpi_late_delivery %}
**Delayed (late) order** = a delivered order that arrived on a later calendar day than the estimated delivery
date. **Late delivery %** = late orders ÷ delivered orders × 100.
{% enddocs %}

{% docs kpi_review_score %}
**Average review score** (1–5): reviews belong to orders, not items or products. Each order contributes its
average review score once per group (distinct order per category / product / state), so a large order does
not weigh more than a small one. Orders without a review are ignored.
{% enddocs %}

{% docs kpi_freight_ratio %}
**Freight % of product value** = Σ freight ÷ Σ item price × 100, the shipping cost relative to the goods.
{% enddocs %}

{% docs kpi_payment_share %}
**Payment value share** = a method's payment value ÷ all payment value of valid orders × 100. An order paid
with two methods (e.g. voucher + credit card) counts once in each method's order count, so order counts
across methods can add up to more than the number of orders; values never double count.
{% enddocs %}
