# M3 PostgreSQL transformation, data quality and pipeline automation

Part of the **Olist E-Commerce ELT Data Pipeline**. M3 turns the versioned RAW layer from M2 into typed, analytics-ready tables inside `ecommerce_dw`. It runs data quality checks on every build and adds a one-command pipeline.

## How it runs

`python -m src.transformation` (`src/transformation/runner.py`):

1. It takes an advisory lock, so two transformations never overlap, and creates the `audit` schema if needed (`sql/005_audit.sql`).
2. It runs `sql/003_validate_raw_olist.sql`. Every expected file must have a committed, reconciled version. The newest version of each file feeds a SHA-256 **RAW fingerprint**.
3. If the last successful build used the same fingerprint and the marts exist, the run is **skipped** (exit 0). `--full-refresh` forces a rebuild.
4. It executes the models in `sql/010_staging.sql`, `sql/020_intermediate.sql` and `sql/030_marts.sql` in order. Each `-- model: schema.table` block drops and recreates one table. After each model the runner runs `ANALYZE` and records the row count and timing.
5. It runs the 37 checks in `sql/040_data_quality.sql`. Each check is a `-- check: name | error|warn | description` block that returns a count of failing rows.
6. Everything above runs in **one transaction**. If a model or an `error` check fails, the transaction rolls back and the previously published marts stay untouched. The failed run and its check results are then written to `audit` in a separate transaction. `warn` checks are recorded but do not block the build.

Outputs: `audit.pipeline_runs`, `audit.dq_results`, `logs/olist-transform-<run_id>.{log,json}` and `data/processed/olist_warehouse_quality.{md,json}`.

`python -m src.pipeline` runs validate → load → transform as separate processes and stops at the first failure. Options: `--full-refresh`, `--from-step {validate,load,transform}`, `--skip-validate`.

## Business rules

| Rule | Where |
|---|---|
| Only the newest committed version of each source file is used. | `staging.source_versions` |
| Blank strings become NULL, and timestamps and decimals are cast. ZIP prefixes stay five-character text. | staging |
| City names are normalized (accents removed, lower case, single spaces). | `staging.normalize_city` |
| Source column typos `product_name_lenght` and `product_description_lenght` are renamed to `..._length`. | `staging.products` |
| Geolocation points outside Brazil's bounding box are flagged and excluded from ZIP averages. | `staging.geolocation`, `intermediate.zip_geolocation` |
| Payments, items and reviews are summarised to one row per order before joining, so facts never fan out. | intermediate |
| `review_id` is not unique in Olist, so reviews are keyed by `(review_id, order_id)`. The latest review supplies the order's score. | `staging.order_reviews`, `intermediate.order_reviews_summary` |
| Revenue orders exclude `canceled` and `unavailable`. Revenue is item price plus freight. | `mart.fct_orders.is_revenue_order` |
| An order is late when its delivered date is after the estimated date (compared at day level). | `mart.fct_orders.is_delivered_late` |
| A payment mismatch is a difference of more than 1.00 between payments and items plus freight. | `mart.fct_orders.payment_mismatch` |
| Customers are modelled at `customer_unique_id` grain (Olist issues a new `customer_id` per order). | `mart.dim_customers` |
| Category names use the English translation when one exists, otherwise the Portuguese name, otherwise `unknown`. | `mart.dim_products` |
| RFM: quintiles of recency and monetary value plus order frequency give the segments champion, repeat, new_high_value, new, lapsed_high_value and lapsed. | `mart.customer_rfm` |

## Verified results (full refresh, 2026-12-08)

`python -m src.pipeline --full-refresh` finished with exit 0 in 80 s (validate 32 s, load 10 s with all files `already_loaded`, transform 39 s).

| Model | Rows | | Model | Rows |
|---|---:|---|---|---:|
| staging.customers | 99,441 | | mart.fct_orders | 99,441 |
| staging.orders | 99,441 | | mart.fct_order_items | 112,650 |
| staging.order_items | 112,650 | | mart.dim_customers | 96,096 |
| staging.order_payments | 103,886 | | mart.dim_products | 32,951 |
| staging.order_reviews | 99,224 | | mart.dim_sellers | 3,095 |
| staging.products | 32,951 | | mart.dim_date | 800 |
| staging.sellers | 3,095 | | mart.agg_monthly_sales | 24 |
| staging.geolocation | 1,000,163 | | mart.agg_seller_performance | 3,053 |
| staging.category_translation | 71 | | mart.agg_category_performance | 74 |
| intermediate.zip_geolocation | 19,010 | | mart.agg_delivery_by_state | 27 |
| intermediate.order_items_summary | 98,666 | | mart.agg_payment_mix | 4 |
| intermediate.order_payments_summary | 99,440 | | mart.customer_rfm | 94,983 |
| intermediate.order_reviews_summary | 98,673 | | | |

All 25 `error` checks passed. They cover staging-to-RAW row reconciliation for all nine files, fact completeness, revenue reconciliation (fact equals items, and monthly aggregate equals fact), six foreign-key checks across the Olist tables, and domain rules. The 12 `warn` checks record known characteristics of the source data:

| Warning | Rows | Handling |
|---|---:|---|
| carrier_before_approval | 1,359 | Source timestamp quirk. Kept as is. |
| orders_without_items | 775 | Mostly canceled or unavailable orders. Kept with value 0 and `has_items = false`. |
| products_without_category | 610 | Category set to `unknown`. |
| orders_with_multiple_reviews | 547 | Latest review used for the order score. |
| customer_zip_without_geolocation | 269 | Latitude and longitude are NULL. |
| payment_vs_items_mismatch | 250 | Flagged with `payment_mismatch`. |
| geolocation_outside_brazil | 42 | Excluded from ZIP averages. |
| products_in_untranslated_categories | 13 | Portuguese name used (`pc_gamer`, `portateis_cozinha_e_preparadores_de_alimentos`). |
| zero_value_payments | 9 | Vouchers. Kept. |
| delivered_without_delivery_date | 8 | Excluded from delivery-time metrics. |
| seller_zip_without_geolocation | 7 | Latitude and longitude are NULL. |
| orders_without_payments | 1 | Kept. `payment_count = 0`. |

Sample results: 98,207 revenue orders worth R$15.74M (R$13.49M items and R$2.24M freight). Average delivery is 12.6 days and 6.8% of deliveries are late. Credit cards account for 78.5% of payment value. The top category is health_beauty (9.1% of revenue). 3.1% of customers are repeat buyers. Note that the dataset tails off after August 2018 (September 2018 has a single order), so the last month's month-over-month change is not meaningful.

A second run without `--full-refresh` was **skipped** (exit 0) because the RAW fingerprint was unchanged.

## Tests

`tests/test_transformation.py` contains unit tests for the SQL block parser (malformed, duplicate and empty markers, and the project SQL files), `verify_raw` (missing, unreconciled and newest-version fingerprint), and the report output. A live test runs when `OLIST_TEST_POSTGRES_DB` is set. It loads a subset of the **real** Olist CSVs (420 orders and all related rows) through the M2 loader. It then runs the transformation and asserts that the mart totals equal values computed independently in pandas. It also checks that a second run is skipped, and that an injected failing `error` check rolls back while the previous marts survive and the failure is recorded in `audit`. Everything is rolled back afterwards.

Full suite on 2026-12-08 (`OLIST_TEST_POSTGRES_DB=olist_test_scratch`): **59 passed, 0 skipped** (57 passed and 2 live tests skipped without the variable).
