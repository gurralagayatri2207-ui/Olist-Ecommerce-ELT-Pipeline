# Power BI report specification

Use the PostgreSQL connector in Import mode with a read-only reporting account. For local Compose the default server is `localhost:5433` and database is `ecommerce_dw`. Grant schema usage and SELECT on reporting tables, including future tables created by the build role. Refresh only after the complete pipeline succeeds. A hosted refresh needs connectivity to the database.

| Page | Import and grain | Visuals and filters |
|---|---|---|
| Revenue | `analytics.sales_monthly_revenue`, one row per month | Gross revenue trend and valid order columns, BRL AOV card, chronological month slicer. Mark low-volume periods. |
| Buyers | `analytics.customer_profiles`, one row per buyer | Repeat buyer rate and purchasing customers, frequency bars, home state slicer. |
| Retention | `analytics.customer_retention`, one row per cohort and month | Matrix by cohort_month and months_since_first, conditional color for retention. Hide totals and leave unobserved cells blank. |
| Fulfillment | `analytics.delivery_by_state`, one row per delivery state | Delivered and late orders, late rate bars, state slicer. |
| Supply | `mart.agg_seller_performance` and `analytics.product_category_performance` | Seller revenue ranking with review and late rates, separate category revenue and units ranking. Restrict seller state filters to sellers. |

Keep these tables disconnected. Scope slicers to their visual group. Seller and category totals represent the same sales. A period slicer cannot filter lifetime buyer profiles. Disable automatic relationships and implicit sums of percentages. Use these measures with unqualified table names after import.

```dax
AOV = DIVIDE(SUM(sales_monthly_revenue[gross_revenue]), SUM(sales_monthly_revenue[valid_orders]))
Repeat Rate = DIVIDE(CALCULATE(COUNTROWS(customer_profiles), customer_profiles[valid_orders] >= 2), CALCULATE(COUNTROWS(customer_profiles), customer_profiles[valid_orders] >= 1))
Late Rate = DIVIDE(SUM(delivery_by_state[late_orders]), SUM(delivery_by_state[delivered_orders]))
Retention = DIVIDE(SUM(customer_retention[active_customers]), SUM(customer_retention[cohort_size]))
```

Format the three ratios as percentages. Source fields ending in `_pct` already use a 0 to 100 scale. Validate unfiltered sales against `analytics.sales_kpi_summary`, repeat rate against `customer_kpi_summary`, and late rate against `delivery_kpi_summary`. For the historical export expect BRL 15,735,527.03 in sales, BRL 160.24 AOV, 3.04% repeat rate and 6.77% late deliveries. This is a specification only.
