# Olist E-Commerce ELT Data Pipeline: architecture and delivery roadmap

## M1 data contracts

The original exports are the input of record. The validator reads them as UTF-8 CSVs, preserves IDs and ZIP prefixes as text, and validates typed values separately. It profiles all readable files even when another file is missing or corrupt. Report generation and profiling leave the raw exports untouched.

| Table | Grain and constraints |
|---|---|
| Customers | One row per order-facing customer ID. Customer unique ID may identify the same customer across orders. |
| Orders | One row per order ID. Customer ID references customers. Lifecycle timestamps may be absent. |
| Order items | One row per order ID and item sequence. Order, product, and seller are foreign keys. |
| Order payments | One row per order ID and payment sequence. Multiple tenders per order are supported. |
| Order reviews | One source review row with a generated SQL identity. Review ID can recur. Order ID references orders. |
| Products | One row per product ID. Category and product measurements may be blank. |
| Sellers | One row per seller ID. |
| Geolocation | One source observation with a generated SQL identity. Multiple observations may share a ZIP prefix. |
| Category translation | One translation per Portuguese category name. Enrichment is optional because product categories may lack translations. |

Source timestamps have no offset. The M1 typed schema reference uses timestamps without time zone and fixed-scale decimals for financial values. M2 RAW keeps both values as text for later SQL casting. Derive one geolocation row per ZIP prefix before joining facts to geolocation for analytics.

## PostgreSQL ELT layers

| Layer | Responsibility |
|---|---|
| RAW | M2 loads CSV fields as text with file digest and record ordinal. A load ledger records committed counts and versions. |
| STAGING | `sql/010_staging.sql` selects the newest committed RAW version of each file, casts types, interprets blank values, and enforces business keys. |
| INTERMEDIATE | `sql/020_intermediate.sql` enforces join grain. It consolidates geolocation per ZIP and summarises payments, items and reviews per order. |
| MART | `sql/030_marts.sql` builds the facts, dimensions and aggregates for order, item, payment, customer, product, seller and delivery analytics. |
| AUDIT | `sql/005_audit.sql` stores the run history and data quality results (`sql/040_data_quality.sql`). |

M3 implements these layers as plain SQL models executed by `src/transformation` rather than dbt. They are full rebuilds in a single transaction, so a failed model or error check leaves the previous marts in place. The build is skipped when the RAW fingerprint is unchanged. At about 1.5M source rows a full rebuild takes about 35 seconds, which is simpler and safer than incremental merge logic. The model files keep one statement per table, so they can be ported to `dbt_project/` in M9.

## Delivery phases

| Phase | Scope |
|---|---|
| M1 Dataset ingestion and validation | Acquire original CSVs, profile quality, run fixture tests, and prepare PostgreSQL. |
| M2 PostgreSQL RAW ingestion | Copy all nine original CSVs, retain source versions, and reconcile database counts before committing. |
| M3 PostgreSQL ELT (done) | Build STAGING, INTERMEDIATE, and MART in PostgreSQL from committed RAW versions, with data quality checks, audit records, and an end-to-end pipeline command. |
| M4 PySpark transformation | Apply explicit schemas, build reusable transformations, and validate row counts and business rules. |
| M5 AWS S3 Bronze, Silver, and Gold | Preserve immutable raw inputs, store validated typed records, and publish aggregated business datasets. |
| M6 Airflow scheduling | Add retry policies, dependency management, backfills, and failure notifications. |
| M7 Kafka and Spark Structured Streaming | Capture PostgreSQL CDC, checkpoint offsets, deduplicate by event ID, define event-time watermarks, and route malformed events to a dead-letter topic. |
| M8 Snowflake warehouse | Load curated facts and dimensions with idempotent merges and retain dimension history using SCD Type 2. |
| M9 dbt models and tests | Publish warehouse marts, document lineage, and run uniqueness, reference, freshness, and business-rule tests. |
| M10 Docker and CI/CD | Build reproducible service images and automate checks for changes to code, SQL, and configuration. |
| M11 Power BI dashboards | Publish seller performance, payment mix, revenue, and delivery SLA metrics. |
| M12 Observability and production readiness | Monitor freshness, lag, rejected rows, operating costs, and recovery time. Benchmark workloads and exercise replay and recovery. |

Incremental RAW ingestion operates on complete file versions. Changed files append new versions, so downstream models must select the intended version before counting business events. For streaming, track source offsets separately from event time and define how late arrivals are replayed after the watermark.
