# Olist E-Commerce ELT Data Pipeline: architecture and delivery roadmap

## M1 data contracts

The original exports are the input of record. The validator reads them as UTF-8 CSVs, preserves IDs and ZIP prefixes as text, and validates typed values separately. It profiles all readable files even when another file is missing or corrupt. Report generation and profiling leave the raw exports untouched.

| Table | Grain and constraints |
|---|---|
| Customers | One row per order-facing customer ID. Customer unique ID may identify the same customer across orders. |
| Orders | One row per order ID. Customer ID references customers. Lifecycle timestamps may be absent. |
| Order items | One row per order ID and item sequence. Order, product, and seller are foreign keys. |
| Order payments | One row per order ID and payment sequence. Multiple tenders per order are supported. |
| Order reviews | One row per (review_id, order_id). Review ID can recur across orders. Order ID references orders. |
| Products | One row per product ID. Category and product measurements may be blank. |
| Sellers | One row per seller ID. |
| Geolocation | One source observation with a generated SQL identity. Multiple observations may share a ZIP prefix. |
| Category translation | One translation per Portuguese category name. Enrichment is optional because product categories may lack translations. |

Source timestamps have no offset. The M1 typed schema reference uses timestamps without time zone and fixed-scale decimals for financial values. M2 RAW keeps both values as text for later SQL casting. Derive one geolocation row per ZIP prefix before joining facts to geolocation for analytics.

## PostgreSQL ELT layers

| Layer | Responsibility |
|---|---|
| RAW | M2 loads CSV fields as text with file digest and record ordinal. A load ledger records committed counts and versions. |
| STAGING | `sql/010_staging.sql` selects the selected RAW version of each file, casts types, interprets blank values, and enforces business keys. |
| INTERMEDIATE | `sql/020_intermediate.sql` enforces join grain. It consolidates geolocation per ZIP and summarises payments, items and reviews per order. |
| MART | `sql/030_marts.sql` builds the facts, dimensions and aggregates for order, item, payment, customer, product, seller and delivery analytics. |
| AUDIT | `sql/005_audit.sql` stores the run history and data quality results (`sql/040_data_quality.sql`). |

## Execution and publication

The CLI and [Airflow DAG](../dags/olist.py) share the same Python commands. Source validation checks the file contract, date coverage when configured, composite keys and references. The loader compares snapshot digests to the successful report before COPY. RAW and SQL builds acquire the same transaction advisory lock. Each has its own commit boundary.

A replay selects an existing digest without copying records again. The ledger retains original load timestamps and tracks reactivation separately. Transformations reconcile every historical version. The active file digests and model, reconciliation and quality SQL determine the build fingerprint. A missing model forces a rebuild. A cache hit still runs all SQL checks and records a verified audit row.

The SQL runner rebuilds the warehouse in one transaction. This handles corrections and deletions in complete exports. Pre-aggregating payments, reviews and items prevents join multiplication. Repeated normalized geolocation points count once per ZIP. The dbt project reads these warehouse tables, materializes six staging tables, one intermediate customer activity table and eighteen business tables. Cohorts count a buyer once per active calendar month through the last valid sales month. Missing months within the observation window have zero activity. The final month may be partial.

## Boundaries

dbt publishes individual tables outside the warehouse transaction. Gate BI refresh on successful completion of the entire workflow. Avoid concurrent manual and scheduled runs against one target. The warehouse uses DROP CASCADE, so keep custom views outside the rebuild dependency graph. See [operations](operations.md) for recovery, [Azure](azure.md) for the optional distributed sales path and [Power BI](power-bi.md) for reporting. Milestone documents describe historical behavior.
