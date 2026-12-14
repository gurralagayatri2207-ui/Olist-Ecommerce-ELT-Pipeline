# Olist E-Commerce ELT Pipeline

**End-to-end data engineering and business analytics | Python · PostgreSQL · SQL · dbt**

[![CI](https://github.com/gurralagayatri2207-ui/Olist-Ecommerce-ELT-Pipeline/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/gurralagayatri2207-ui/Olist-Ecommerce-ELT-Pipeline/actions/workflows/ci.yml) ![Python](https://img.shields.io/badge/Python-3.14-3776AB) ![PostgreSQL](https://img.shields.io/badge/PostgreSQL-17-4169E1) ![dbt](https://img.shields.io/badge/dbt-FF694B) ![Docker](https://img.shields.io/badge/Docker-2496ED)

An end-to-end ELT pipeline that transforms nine real-world Brazilian e-commerce data exports into a versioned PostgreSQL warehouse and tested business analytics models. It demonstrates reproducible ingestion, dimensional modeling, data quality gates and auditable KPI calculations.

[Results](#project-results) · [Architecture](#system-architecture) · [Features](#features) · [Quick start](#quick-start) · [Testing](#testing-and-verification) · [Roadmap](#roadmap)

## Project results

| Engineering metric | Result |
| --- | ---: |
| Source CSV files | 9 |
| RAW records | 1,550,922 |
| Orders | 99,441 |
| SQL warehouse models | 26 |
| dbt analytics models | 25 |
| Warehouse quality checks | 37 |
| dbt tests | 217 passed |
| pytest cases | 70 passed |

Results are from the documented December 13, 2026 local PostgreSQL verification. All 25 blocking warehouse checks passed; 12 warning categories remain visible. Identical-file replay preserved nine ingestion ledger entries.

## Business analytics

| KPI | Result |
| --- | ---: |
| Valid orders | 98,199 |
| Gross revenue | R$ 15,735,527.03 |
| Average order value | R$ 160.24 |
| Unique customers | 96,096 |
| Repeat purchasing customer rate | 3.04% |
| Average delivery time | 12.56 days |
| Late delivery rate | 6.77% |

Revenue includes item price and freight for valid orders. See the detailed reference below for KPI definitions, reconciliation and dataset attribution.

## System architecture

```mermaid
flowchart TD
    CSV[9 original Olist CSVs] --> V[Python validation and data contracts]
    V --> L[PostgreSQL COPY and SHA-256 versioning]
    L --> RAW[(RAW)]
    RAW --> STG[STAGING: clean and type]
    STG --> INT[INTERMEDIATE: enforce join grain]
    INT --> MART[MART: facts and dimensions]
    MART --> DQ[Blocking and warning quality checks]
    DQ --> DBT[dbt business analytics]
    DBT --> TEST[217 dbt tests]
    TEST --> BI[Power BI report specification]
    AF[Airflow DAG: implemented, scheduling pending] -. orchestrates .-> V
    CSV -. optional path .-> SP[PySpark sales job: local smoke test]
    SP -. planned cloud execution .-> AZ[Azure ADLS / Databricks]
```

PostgreSQL is the primary warehouse. The optional Spark sales path is separate and has not been deployed to Azure. Power BI is currently a report specification, not a published dashboard.

## Features

| Capability | Implementation |
| --- | --- |
| Data contracts | Manifest-driven CSV validation, schema checks and quality reports |
| RAW ingestion | Transactional COPY, SHA-256 file history, row-count reconciliation |
| Transformation | Typed staging, grain-safe intermediate models, star schema and aggregates |
| Reliability | Transactional builds, rollback on blocking checks, replay and fingerprint-based skips |
| Business analytics | Sales, customer retention, delivery and product models with dbt |
| Observability | Audit tables, per-model timings, structured logs and quality reports |
| Orchestration | Five-task daily Airflow DAG; import verified, scheduling pending |
| Distributed processing | Optional PySpark monthly sales job; synthetic local smoke test |

## Technology stack

| Layer | Technologies |
| --- | --- |
| Validation and ingestion | Python, PyYAML, psycopg2, SQLAlchemy |
| Warehouse | PostgreSQL 17, SQL, dimensional modeling |
| Analytics | dbt-core, dbt-postgres |
| Orchestration | Apache Airflow DAG |
| Optional distributed path | PySpark, Parquet; Delta and ADLS cloud verification pending |
| Delivery and testing | Docker Compose, pytest, GitHub Actions |

## Engineering highlights

- Preserve original source values and track complete-file versions with SHA-256.
- Avoid order-level join fan-out by pre-aggregating items, payments and reviews.
- Roll back warehouse transformations when blocking quality checks fail.
- Reconcile analytics breakdowns with independently recomputed business totals.
- Verify unchanged-file replay without reloading duplicate records.
- Document every dbt model and all 326 analytics columns.

## Quick start

Install Python 3.14 and Docker Desktop. Download the nine CSVs from the [Olist Kaggle dataset](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) into `data/raw/olist/`.

```powershell
python -m venv .venv
./.venv/Scripts/python -m pip install -r requirements.txt
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
# Set POSTGRES_PASSWORD in .env before starting.
docker compose -f docker/compose.yml --env-file .env up -d --wait
./.venv/Scripts/python -m src.pipeline
```

On Linux/macOS use `.venv/bin/python`. PostgreSQL is exposed locally on port 5433 by default. See [operations](docs/operations.md) for recovery and the expanded reference for individual commands.

## Repository structure

```text
Olist-Ecommerce-ELT-Pipeline/
├── src/              # Validation, loading, transformation and analytics CLI
├── sql/              # RAW, staging, intermediate, marts and quality checks
├── dbt_project/      # Business models, documentation and tests
├── dags/             # Airflow orchestration
├── azure/            # Optional Spark sales job
├── config/           # Source data contract
├── docker/           # PostgreSQL Compose configuration
├── tests/            # Unit, integration and synthetic fixture tests
└── docs/             # Architecture, audits and operational guides
```

## Testing and verification

```powershell
./.venv/Scripts/python -m pytest -q
./.venv/Scripts/python -m src.analytics
```

CI uses synthetic fixtures and a disposable PostgreSQL service. It checks builds, replay, KPI reconciliation and DAG import without distributing the original dataset. See [CI history](https://github.com/gurralagayatri2207-ui/Olist-Ecommerce-ELT-Pipeline/actions) and the [engineering audit](docs/audit.md).

## Roadmap

- [x] CSV validation, versioned RAW ingestion and SQL warehouse
- [x] dbt business analytics, reconciliation and automated CI
- [x] Airflow DAG implementation and optional Spark sales smoke test
- [ ] Verify live Airflow scheduling and failure recovery
- [ ] Extend and validate distributed Spark models on the full dataset
- [ ] Provision Azure resources and verify ADLS/Delta/Databricks execution
- [ ] Build Power BI report and validate refresh
- [ ] Improve operational alerting and incremental transformation strategy

## Documentation

[Architecture](docs/architecture.md) · [Operations](docs/operations.md) · [Audit](docs/audit.md) · [Azure path](docs/azure.md) · [Power BI specification](docs/power-bi.md)

## Dataset and attribution

Brazilian E-Commerce Public Dataset by Olist, published on [Kaggle](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) under [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/). The original CSVs are not distributed here. The dataset license restricts commercial use and requires appropriate attribution and share-alike for adaptations. A separate code license has not yet been selected.

## Detailed setup and technical reference

<details>
<summary>Expand original warehouse design, setup, KPI definitions, commands and validation evidence</summary>

An end-to-end ELT pipeline over the **Brazilian E-Commerce Public Dataset by Olist** (about 100k orders placed from 2016 to 2018). The original CSVs are validated, loaded unchanged into a versioned PostgreSQL RAW layer, and then transformed in SQL into STAGING, INTERMEDIATE and analytics-ready MART tables. Data quality checks run on every build. A **dbt Business Analytics layer** on top answers sales, customer, delivery and product questions, with 217 dbt tests covering contracts and KPI reconciliation.

```mermaid
flowchart LR
    CSV["9 Olist CSVs<br/>data/raw/olist"] --> Validate["1. validate<br/>src.validation"]
    Manifest["config/olist.yaml"] --> Validate
    Validate --> Reports["data/processed<br/>olist_quality.*"]
    CSV --> Load["2. load<br/>src.loading (COPY)"]
    Load --> Raw["RAW<br/>text + SHA-256 versions"]
    Raw --> Staging["STAGING<br/>typed, cleaned"]
    Staging --> Inter["INTERMEDIATE<br/>grain fixes"]
    Inter --> Mart["MART<br/>facts, dims, aggregates"]
    Mart --> DQ["DQ checks<br/>audit.dq_results"]
    Mart --> Dbt["4. analytics (dbt)<br/>analytics_staging, analytics"]
    Dbt --> Tests["217 dbt tests<br/>KPI reconciliation"]
```

| Step | Command | What it does |
|---|---|---|
| 1. Validate | `python -m src.validation` | Profiles the CSVs against the manifest (keys, types, domains, orphans) and writes `data/processed/olist_quality.{json,md}`. |
| 2. Load | `python -m src.loading` | Copies every CSV value as text into `ecommerce_dw.raw`, versioned by SHA-256 and reconciled before commit. Reloading identical files is a no-op. |
| 3. Transform | `python -m src.transformation` | Builds 26 SQL models in one transaction, runs 37 data quality checks, and records the run in `audit`. It skips the build when RAW and SQL are unchanged and all tables exist. Checks still run. |
| 4. Analytics | `python -m src.analytics` | `dbt build`: 25 dbt models (sales, customer, delivery, product analytics) and 217 dbt tests. |
| All | `python -m src.pipeline` | Runs steps 1â€“4 in order and stops at the first failure (`--skip-analytics` stops after step 3). |

## Technologies

| Area | Tools |
|---|---|
| Language | Python 3.14 (tested) |
| Extract and validate | Python `csv`, PyYAML manifest (`config/olist.yaml`), pandas (tests) |
| Load | PostgreSQL `COPY FROM STDIN` via psycopg2, SQLAlchemy 2 engine, SHA-256 file versioning, advisory locks |
| Transform | Plain PostgreSQL SQL (CTAS models, window functions, `DISTINCT ON`, `percentile_cont`, `NTILE`, `mode()`), Python runner |
| Data quality | 37 SQL checks (25 blocking, 12 warnings) stored in `audit.dq_results` |
| Analytics | dbt-core 1.12 + dbt-postgres 1.11: staging, intermediate and mart models, generic and singular tests, documented KPIs |
| Warehouse | PostgreSQL 17 in Docker Compose |
| Testing and CI | pytest (unit + live PostgreSQL tests), GitHub Actions (`.github/workflows/ci.yml`) |
| Config | `.env` via python-dotenv (template: `.env.example`) |

## ELT design

- **Extract:** the 9 original CSVs are the input of record. They are never modified. Each file is checked against the manifest (file name, header and columns), and its logical records are counted, including quoted multiline fields.
- **Load (ELT, not ETL):** values land unchanged as `text` in `raw.*`, each tagged with its source file, SHA-256 and record number. Every load happens in one transaction and is reconciled (row count and contiguous record numbers) before commit. Identical files are skipped. Changed files append a new version, so history is kept.
- **Transform in the database:** `sql/010`â€“`030` build `staging` (typing and cleaning), `intermediate` (one row per order or ZIP to prevent join fan-out) and `mart` (star schema plus aggregates), all in one transaction.
- **Quality gates:** `sql/040` checks reconciliation with RAW, foreign keys across all Olist tables, revenue totals and domain rules. A failed blocking check rolls back the whole build, so the previous marts stay published.
- **Idempotent and observable:** the build is skipped when the RAW and SQL fingerprint is unchanged and all tables exist (`--full-refresh` forces a rebuild). Every run is recorded in `audit.pipeline_runs` with per-model row counts and timings, and logs and JSON reports are written to `logs/`.

```mermaid
erDiagram
    dim_customers ||--o{ fct_orders : customer_unique_id
    fct_orders ||--o{ fct_order_items : order_id
    dim_products ||--o{ fct_order_items : product_id
    dim_sellers ||--o{ fct_order_items : seller_id
    dim_date ||--o{ fct_orders : "date_day = purchase_date"
```

## Quick start (Windows / PowerShell)

Place the nine [dataset files](#dataset) under `data/raw/olist/` before running the pipeline. For a small demo or an upgrade, follow the [operations guide](docs/operations.md). See the [audit](docs/audit.md), [architecture](docs/architecture.md), [Azure job](docs/azure.md) and [Power BI specification](docs/power-bi.md).

Use Python 3.14 and Docker Desktop for the tested setup.

```powershell
python -m venv .venv
./.venv/Scripts/python -m pip install -r requirements.txt
if (-not (Test-Path .env)) { Copy-Item .env.example .env }        # then set your own POSTGRES_PASSWORD in .env
docker compose -f docker/compose.yml --env-file .env up -d --wait
./.venv/Scripts/python -m src.pipeline
```

PostgreSQL 17 is published on `127.0.0.1:5433`, so it does not clash with another local Postgres on 5432. The Compose project name is `olist-elt-pipeline`. On macOS or Linux, use `.venv/bin/python`. In VS Code, the workspace settings point to `.venv`. A virtual environment stores absolute paths, so after moving or renaming the project folder, run `python -m venv .venv` again and use `python -m pytest` rather than the `pytest` launcher (or reinstall `requirements.txt` with `--force-reinstall --no-deps` to regenerate the launchers).

Useful options:

```powershell
./.venv/Scripts/python -m src.pipeline --full-refresh          # rebuild the marts even if RAW is unchanged
./.venv/Scripts/python -m src.pipeline --from-step transform   # run transformations and analytics
./.venv/Scripts/python -m src.loading --verify-only            # check the CSVs without touching PostgreSQL
./.venv/Scripts/python -m src.loading.postgres --database ecommerce_dw   # connectivity probe
```

## Dataset

The **Brazilian E-Commerce Public Dataset by Olist** contains anonymized marketplace data from Brazil. Olist publishes it on Kaggle under CC BY-NC-SA 4.0. Credit Olist, link the source and license, and indicate changes when sharing. The license limits use to noncommercial purposes and requires the same license when sharing adapted data. [Dataset](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) Â· [License](https://creativecommons.org/licenses/by-nc-sa/4.0/)

If `data/raw/olist/` is empty, download the archive with the optional Kaggle CLI:

```powershell
./.venv/Scripts/python -m pip install kaggle
./.venv/Scripts/kaggle datasets download -d olistbr/brazilian-ecommerce -p data/raw/olist --unzip
```

If the CLI asks for authentication, sign in with `kaggle auth login` or set `KAGGLE_API_TOKEN`. Keep credentials out of version control. The expected file names and columns are listed in [the manifest](config/olist.yaml).

## Warehouse layers (`ecommerce_dw`)

| Schema | Tables | Purpose |
|---|---|---|
| `raw` | 9 source tables + `olist_ingested_files` | Every CSV field as text, plus the file SHA-256 and record number. A ledger of committed file versions. |
| `staging` | `source_versions`, `customers`, `orders`, `order_items`, `order_payments`, `order_reviews`, `products`, `sellers`, `geolocation`, `category_translation` | The active committed version of each file. Types are cast, blanks become NULL, city names are normalized, the source's `lenght` typo is fixed, and primary keys are enforced. |
| `intermediate` | `zip_geolocation`, `order_items_summary`, `order_payments_summary`, `order_reviews_summary` | One row per ZIP or order, so facts can be joined without fan-out. |
| `mart` | `fct_orders`, `fct_order_items`, `dim_customers`, `dim_products`, `dim_sellers`, `dim_date`, `agg_monthly_sales`, `agg_seller_performance`, `agg_category_performance`, `agg_delivery_by_state`, `agg_payment_mix`, `customer_rfm` | Analytics-ready facts, dimensions and aggregates. |
| `audit` | `pipeline_runs`, `dq_results` | Every transformation run (status, RAW fingerprint, model row counts) and every check result. |

Business rules, the data quality checks and verified results are documented in [docs/milestone-3.md](docs/milestone-3.md).

Example query:

```powershell
docker compose -f docker/compose.yml --env-file .env exec postgres psql -U olist -d ecommerce_dw -c "SELECT * FROM mart.agg_monthly_sales ORDER BY month DESC LIMIT 6"
```

## Business Analytics layer (dbt)

`dbt_project/` publishes business-question models on top of the warehouse. dbt **reads** the warehouse (`mart`, `staging`) as sources and never rebuilds it, so the validated transformations are reused, not duplicated. Every dbt model is a **table**: the warehouse rebuild uses `DROP TABLE ... CASCADE`, which would silently drop dependent views. Refresh dbt after each successful warehouse rebuild.

```mermaid
flowchart LR
    W["warehouse<br/>mart.fct_orders, fct_order_items,<br/>dim_*, staging.order_payments"] --> S["analytics_staging<br/>stg_orders, stg_order_items, stg_payments,<br/>stg_customers, stg_products, stg_sellers"]
    S --> Sales["analytics.sales_*"]
    S --> Activity["analytics_intermediate.int_customer_months"] --> Retention["analytics.customer_retention"]
    S --> Cust["analytics.customer_*"]
    S --> Del["analytics.delivery_*"]
    S --> Prod["analytics.product_*"]
```

### Business questions and models

| Domain | Business question | Model (schema `analytics`) | Grain |
|---|---|---|---|
| Sales | What are total revenue, total orders and average order value? | `sales_kpi_summary` | 1 row |
| Sales | How does revenue trend month by month, and how fast does it grow? | `sales_monthly_revenue` | month (gap-free) |
| Sales | How do customers pay, and how common are installments? | `sales_payment_methods` | payment method |
| Sales | What happens to orders, and how much value is lost to cancellation? | `sales_order_status` | order status |
| Customers | Which cohorts return each month? | `customer_retention` | acquisition month and activity month |
| Customers | Who are our customers and how do they buy? | `customer_profiles` | customer |
| Customers | How many unique customers do we have, and how many return? | `customer_kpi_summary` | 1 row |
| Customers | How much are repeat buyers worth, and how soon do they come back? | `customer_repeat_analysis` | 1 / 2 / 3 / 4+ orders |
| Customers | Where are customers and revenue? | `customer_geography` | state |
| Customers | When do customers buy? | `customer_purchase_patterns` | weekday Ã— hour |
| Delivery | How long does delivery take, and what share is late? | `delivery_kpi_summary` | 1 row |
| Delivery | How do actual deliveries compare with the promised date? | `delivery_estimate_accuracy` | days-vs-estimate band |
| Delivery | What drives freight cost? | `delivery_freight_analysis` | route Ã— weight band |
| Delivery | Which states get the slowest, least reliable delivery? | `delivery_by_state` | state |
| Products | Which categories sell most and bring the most revenue? | `product_category_performance` | category |
| Products | Which products perform best overall and within their category? | `product_performance` | product |
| Products | Which categories delight or disappoint customers? | `product_category_reviews` | category |
| Products | How often are orders in a category canceled, late or bought alone? | `product_category_orders` | category |

Every model and all 326 columns are documented in YAML; `python -m src.analytics docs generate` builds the dbt documentation site.

### KPI definitions

| KPI | Definition |
|---|---|
| Valid order | Status is not `canceled` or `unavailable` **and** the order has at least one item. In-flight statuses (`shipped`, `invoiced`, `processing`, `approved`, `created`) count because the sale was made. Only valid orders count toward revenue, AOV and customer KPIs. |
| Total orders | Distinct `order_id` in any status. |
| Gross revenue (GMV) | Î£ (item price + item freight) over items of valid orders, in BRL. |
| Product / freight revenue | Î£ item price / Î£ item freight over items of valid orders. |
| Payments collected | Î£ payment value of valid orders. Reported separately, because vouchers and installment interest make it differ slightly from revenue. |
| Average order value (AOV) | Gross revenue Ã· valid orders. |
| Unique customer | Distinct `customer_unique_id`. Olist issues a new `customer_id` for every order, so `customer_id` is never used to count customers. |
| Purchasing / repeat customer | A customer with â‰¥ 1 / â‰¥ 2 valid orders. Repeat rate = repeat Ã· purchasing customers. |
| Delivered order | Status `delivered` with a customer delivery date. All delivery KPIs use delivered orders only. |
| Delivery days | (Delivered timestamp âˆ’ purchase timestamp) in days. |
| Days vs estimate | Delivery date âˆ’ estimated delivery date (negative = early). |
| Late (delayed) order | A delivered order that arrived after the estimated date. Late % = late Ã· delivered orders. |
| Freight % of product value | Î£ freight Ã· Î£ item price. |
| Review score | Reviews belong to orders, so each order counts once per category, product or state (distinct order pairs). An order's large item count never weighs its review more. |

**Avoiding double counting.** Items, payments and reviews each have several rows per order. The warehouse already aggregates each of them to one row per order before `fct_orders` joins them, and `stg_orders` reuses that. Item-level questions (categories, products, freight) are summed at item grain. Payment-level questions are summed at payment grain. Reviews are averaged over distinct (order, category) or (order, product) pairs. Singular dbt tests prove each breakdown adds back up to its total.

### Running and querying

```powershell
./.venv/Scripts/python -m src.analytics                     # dbt build: 25 models + 217 tests
./.venv/Scripts/python -m src.analytics test                # tests only
./.venv/Scripts/python -m src.analytics build --select marts.sales   # one domain
./.venv/Scripts/python -m src.pipeline                      # whole pipeline, analytics included
```

`src.analytics` passes any dbt command through and fills the connection from `.env` (never printed). `dbt_project/profiles.yml` contains no credentials; it reads environment variables only.

```powershell
docker compose -f docker/compose.yml --env-file .env exec postgres psql -U olist -d ecommerce_dw -x -c "SELECT * FROM analytics.sales_kpi_summary"
docker compose -f docker/compose.yml --env-file .env exec postgres psql -U olist -d ecommerce_dw -c "SELECT year_month, valid_orders, gross_revenue, revenue_mom_pct FROM analytics.sales_monthly_revenue WHERE NOT is_low_volume_month ORDER BY revenue_month"
docker compose -f docker/compose.yml --env-file .env exec postgres psql -U olist -d ecommerce_dw -c "SELECT category, gross_revenue, revenue_rank, avg_review_score FROM analytics.product_category_performance ORDER BY revenue_rank LIMIT 10"
```

### Analytics results (validated 2026-12-08)

| Sales | Value | | Customers | Value |
|---|---:|---|---|---:|
| Total orders | 99,441 | | Unique customers | 96,096 |
| Valid orders | 98,199 | | Purchasing customers | 94,983 |
| Gross revenue | R$ 15,735,527.03 | | Repeat customers | 2,887 (3.04%) |
| Product / freight revenue | R$ 13,494,400.74 / R$ 2,241,126.29 | | Revenue from repeat customers | 5.66% |
| Average order value | R$ 160.24 | | Median days to 2nd purchase | 28 |
| Canceled or unavailable | 1,234 orders (1.24%) | | Top state | SP: 37.36% of revenue |

| Delivery | Value | | Products | Value |
|---|---:|---|---|---:|
| Delivered orders | 96,470 | | Top category by revenue | health_beauty (9.14%) |
| Avg / median delivery | 12.56 / 10.22 days | | Top category by units | bed_bath_table (11,097 items) |
| Promised delivery (avg) | 24.37 days | | Categories | 74 |
| Late deliveries | 6,534 (6.77%) | | Best rated (â‰¥ 30 reviews) | books_general_interest (4.50) |
| Review score on time / late | 4.29 / 2.27 | | Worst rated (â‰¥ 30 reviews) | office_furniture (3.62) |
| Freight % of product value | 16.63% | | Products sold | 32,729 |

Credit cards carry 78.47% of payment value (66.87% of card payments use installments). Orders delivered 8+ days late average 1.70 stars, and 79% of them are rated 2 or less. Interstate freight per item costs 1.60â€“1.84 Ã— intrastate freight in every known weight band.

### Validation

| Check | Result |
|---|---|
| `dbt build` | **PASS = 242** (25 models + 217 tests), 0 warnings, 0 errors |
| Revenue, valid orders, product revenue and payments vs an independent recomputation from warehouse `staging` | Equal to the cent (difference 0.00) |
| 23 breakdowns (month, status, state, customer, weekday Ã— hour, category, product, freight, delivery band) vs their headline totals | All equal (difference 0.00) |
| Primary keys | `unique` + `not_null` on every model; 0 duplicates |
| Relationships | items â†’ orders, products, sellers; payments â†’ orders; orders and profiles â†’ customers; products and categories â†’ their dimensions |
| Mutation test | Adding R$1 to revenue or R$5 to one order makes the reconciliation and fan-out tests fail (run inside a rolled-back transaction) |
| Documentation | 326 of 326 database columns documented; no documented column missing from the database |
| Agreement with existing warehouse aggregates | Monthly and category revenue, delivered orders and state delivery times equal `mart.agg_*` exactly |

Payment mix now uses the same valid-order rule as sales. Both payment models total R$15,738,221.95. The eight itemless orders formerly included in warehouse payment mix remain in the order fact. Monthly growth is null next to low-volume months.

## Tests

```powershell
./.venv/Scripts/python -m pytest -q
```

`tests/test_analytics.py` needs no database: it unit-tests the dbt wrapper and parses the dbt project to enforce its standards (25 models, every model and column described, a `unique` + `not_null` test on every model, tables only, no credentials in `profiles.yml`). The 217 data tests run with `python -m src.analytics`.

Two live PostgreSQL tests run only when `OLIST_TEST_POSTGRES_DB` names an empty scratch database on the configured server. One test covers the loader. The other loads a subset of the real Olist CSVs through the loader and the full transformation, checks the mart totals against pandas, checks the skip path, and checks rollback on a failing error check. Both tests roll back everything they create.

```powershell
docker compose -f docker/compose.yml --env-file .env exec postgres createdb -U olist olist_test_scratch
$env:OLIST_TEST_POSTGRES_DB = "olist_test_scratch"; ./.venv/Scripts/python -m pytest -q
```

### Local verification, 13 December 2026

On PostgreSQL 17 the nine real files produced 1,550,922 RAW rows. All 25 blocking warehouse checks passed. Twelve warning categories remain visible in the reports. Replaying the batch kept nine ledger entries, recorded a verified run and passed 217 dbt tests across 25 tables. All 70 pytest cases passed with the scratch database enabled.

## Exit codes, logs and reports

| Command | Exit 0 | Exit 1 | Other |
|---|---|---|---|
| `src.validation` | Checks passed | Quality failures found (reports still written) | 2 = could not run |
| `src.loading` | Committed or verified | Failed (nothing partial is committed) | |
| `src.transformation` | Succeeded or skipped | Model or error check failed (previous marts kept) | |
| `src.analytics` | dbt models built and all tests passed | A model or test failed | 2 = dbt could not run |
| `src.pipeline` | All steps succeeded | Exit code of the first failing step | |

The loader and transformation write `logs/olist-ingestion-*.{log,json}` and `logs/olist-transform-*.{log,json}`; dbt writes `logs/dbt/dbt.log`. The warehouse quality report is `data/processed/olist_warehouse_quality.{md,json}`.

## Folder structure

| Path | Purpose |
|---|---|
| `data/raw/olist` | Original Olist CSVs (input of record, never modified) |
| `data/processed` | Validation and warehouse quality reports |
| `src/extraction`, `src/validation` | CSV reader and manifest-driven profiling |
| `src/loading` | PostgreSQL connection and the versioned RAW loader |
| `src/transformation` | SQL model runner, data quality checks, audit records |
| `src/analytics` | Runs dbt with the connection from `.env` (never printed) |
| `src/pipeline.py` | End-to-end orchestrator |
| `dbt_project/` | dbt Business Analytics layer: `models/staging`, `models/marts/{sales,customers,delivery,products}`, `tests/`, KPI docs in `models/docs.md` |
| `sql/` | `001` typed reference schema, `002` RAW DDL, `003` RAW reconciliation, `005` audit, `010`â€“`030` models, `040` checks |
| `config`, `docker`, `tests`, `docs` | Manifest, local PostgreSQL, pytest suite, documentation |
| `logs`, `notebooks` | Run logs and exploratory work |
| `dags`, `src/utils` | Airflow DAG and utility namespace |

More detail: [architecture](docs/architecture.md) Â· [M1 validation](docs/milestone-1.md) Â· [M2 RAW ingestion](docs/milestone-2.md) Â· [M3 transformation](docs/milestone-3.md)

## Continuous integration

GitHub Actions uses a disposable PostgreSQL service, runs pytest, builds and replays the synthetic exports in [tests/fixtures](tests/fixtures/olist), checks exact KPI values and imports the Airflow DAG. The real exports and local credentials stay outside Git.

## License and attribution

Data: Brazilian E-Commerce Public Dataset by Olist, [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/). The CSVs are not included in this repository. Choose a license for the code (for example, MIT) before publishing.

</details>
