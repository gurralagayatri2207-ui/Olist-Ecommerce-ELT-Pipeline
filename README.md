# Olist E-Commerce ELT Data Pipeline

An end-to-end ELT pipeline over the **Brazilian E-Commerce Public Dataset by Olist** (about 100k orders placed from 2016 to 2018). The original CSVs are validated, loaded unchanged into a versioned PostgreSQL RAW layer, and then transformed in SQL into STAGING, INTERMEDIATE and analytics-ready MART tables. Data quality checks run on every build.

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
```

| Step | Command | What it does |
|---|---|---|
| 1. Validate | `python -m src.validation` | Profiles the CSVs against the manifest (keys, types, domains, orphans) and writes `data/processed/olist_quality.{json,md}`. |
| 2. Load | `python -m src.loading` | Copies every CSV value as text into `ecommerce_dw.raw`, versioned by SHA-256 and reconciled before commit. Reloading identical files is a no-op. |
| 3. Transform | `python -m src.transformation` | Builds 26 SQL models in one transaction, runs 37 data quality checks, and records the run in `audit`. It skips the build when RAW has not changed. |
| All | `python -m src.pipeline` | Runs steps 1–3 in order and stops at the first failure. |

## Technologies

| Area | Tools |
|---|---|
| Language | Python 3.14 (3.12 or later supported) |
| Extract and validate | Python `csv`, PyYAML manifest (`config/olist.yaml`), pandas (tests) |
| Load | PostgreSQL `COPY FROM STDIN` via psycopg2, SQLAlchemy 2 engine, SHA-256 file versioning, advisory locks |
| Transform | Plain PostgreSQL SQL (CTAS models, window functions, `DISTINCT ON`, `percentile_cont`, `NTILE`, `mode()`), Python runner |
| Data quality | 37 SQL checks (25 blocking, 12 warnings) stored in `audit.dq_results` |
| Warehouse | PostgreSQL 17 in Docker Compose |
| Testing and CI | pytest (unit + live PostgreSQL tests), GitHub Actions (`.github/workflows/ci.yml`) |
| Config | `.env` via python-dotenv (template: `.env.example`) |

## ELT design

- **Extract:** the 9 original CSVs are the input of record. They are never modified. Each file is checked against the manifest (file name, header and columns), and its logical records are counted, including quoted multiline fields.
- **Load (ELT, not ETL):** values land unchanged as `text` in `raw.*`, each tagged with its source file, SHA-256 and record number. Every load happens in one transaction and is reconciled (row count and contiguous record numbers) before commit. Identical files are skipped. Changed files append a new version, so history is kept.
- **Transform in the database:** `sql/010`–`030` build `staging` (typing and cleaning), `intermediate` (one row per order or ZIP to prevent join fan-out) and `mart` (star schema plus aggregates), all in one transaction.
- **Quality gates:** `sql/040` checks reconciliation with RAW, foreign keys across all Olist tables, revenue totals and domain rules. A failed blocking check rolls back the whole build, so the previous marts stay published.
- **Idempotent and observable:** the build is skipped when the RAW fingerprint is unchanged (`--full-refresh` forces a rebuild). Every run is recorded in `audit.pipeline_runs` with per-model row counts and timings, and logs and JSON reports are written to `logs/`.

```mermaid
erDiagram
    dim_customers ||--o{ fct_orders : customer_unique_id
    fct_orders ||--o{ fct_order_items : order_id
    dim_products ||--o{ fct_order_items : product_id
    dim_sellers ||--o{ fct_order_items : seller_id
    dim_date ||--o{ fct_orders : "date_day = purchase_date"
```

## Quick start (Windows / PowerShell)

Requirements: Python 3.12 or later (verified on 3.14) and Docker Desktop.

```powershell
python -m venv .venv
./.venv/Scripts/python -m pip install -r requirements.txt
Copy-Item .env.example .env        # then set your own POSTGRES_PASSWORD in .env
docker compose -f docker/compose.yml --env-file .env up -d --wait
./.venv/Scripts/python -m src.pipeline
```

PostgreSQL 17 is published on `127.0.0.1:5433`, so it does not clash with another local Postgres on 5432. The Compose project name is `olist-elt-pipeline`. On macOS or Linux, use `.venv/bin/python`. In VS Code, the workspace settings point to `.venv`. A virtual environment stores absolute paths, so after moving or renaming the project folder, run `python -m venv .venv` again and use `python -m pytest` rather than the `pytest` launcher (or reinstall `requirements.txt` with `--force-reinstall --no-deps` to regenerate the launchers).

Useful options:

```powershell
./.venv/Scripts/python -m src.pipeline --full-refresh          # rebuild the marts even if RAW is unchanged
./.venv/Scripts/python -m src.pipeline --from-step transform   # only (re)run the transformation step
./.venv/Scripts/python -m src.loading --verify-only            # check the CSVs without touching PostgreSQL
./.venv/Scripts/python -m src.loading.postgres --database ecommerce_dw   # connectivity probe
```

## Dataset

The **Brazilian E-Commerce Public Dataset by Olist** contains anonymized marketplace data from Brazil. Olist publishes it on Kaggle under CC BY-NC-SA 4.0. Credit Olist, link the source and license, and indicate changes when sharing. The license limits use to noncommercial purposes and requires the same license when sharing adapted data. [Dataset](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) · [License](https://creativecommons.org/licenses/by-nc-sa/4.0/)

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
| `staging` | `source_versions`, `customers`, `orders`, `order_items`, `order_payments`, `order_reviews`, `products`, `sellers`, `geolocation`, `category_translation` | The newest committed version of each file. Types are cast, blanks become NULL, city names are normalized, the source's `lenght` typo is fixed, and primary keys are enforced. |
| `intermediate` | `zip_geolocation`, `order_items_summary`, `order_payments_summary`, `order_reviews_summary` | One row per ZIP or order, so facts can be joined without fan-out. |
| `mart` | `fct_orders`, `fct_order_items`, `dim_customers`, `dim_products`, `dim_sellers`, `dim_date`, `agg_monthly_sales`, `agg_seller_performance`, `agg_category_performance`, `agg_delivery_by_state`, `agg_payment_mix`, `customer_rfm` | Analytics-ready facts, dimensions and aggregates. |
| `audit` | `pipeline_runs`, `dq_results` | Every transformation run (status, RAW fingerprint, model row counts) and every check result. |

Business rules, the data quality checks and verified results are documented in [docs/milestone-3.md](docs/milestone-3.md).

Example query:

```powershell
docker compose -f docker/compose.yml --env-file .env exec postgres psql -U olist -d ecommerce_dw -c "SELECT * FROM mart.agg_monthly_sales ORDER BY month DESC LIMIT 6"
```

## Tests

```powershell
./.venv/Scripts/python -m pytest -q
```

Two live PostgreSQL tests run only when `OLIST_TEST_POSTGRES_DB` names an empty scratch database on the configured server. One test covers the loader. The other loads a subset of the real Olist CSVs through the loader and the full transformation, checks the mart totals against pandas, checks the skip path, and checks rollback on a failing error check. Both tests roll back everything they create.

```powershell
docker compose -f docker/compose.yml --env-file .env exec postgres createdb -U olist olist_test_scratch
$env:OLIST_TEST_POSTGRES_DB = "olist_test_scratch"; ./.venv/Scripts/python -m pytest -q
```

### Verified results (2026-12-08)

| Run | Result |
|---|---|
| `python -m src.pipeline --full-refresh` | Exit 0 in about 55–80 s. 26 models built, 25 of 25 blocking checks passed, 12 known-data warnings. |
| `python -m src.pipeline` (unchanged data) | Exit 0. Files `already_loaded`, transformation skipped. |
| `pytest` with `OLIST_TEST_POSTGRES_DB` | **59 passed**, 0 failed, 0 skipped |
| `pytest` in a fresh clone (no CSVs) | 58 passed, 1 skipped (the live test that needs the Olist CSVs) |

| Table | Rows | | Table | Rows |
|---|---:|---|---|---:|
| raw (9 files) | 1,550,922 | | mart.dim_customers | 96,096 |
| mart.fct_orders | 99,441 | | mart.dim_products | 32,951 |
| mart.fct_order_items | 112,650 | | mart.dim_sellers | 3,095 |
| mart.customer_rfm | 94,983 | | mart.agg_monthly_sales | 24 |

Revenue orders: 98,207, worth R$15.74M. Average delivery time is 12.6 days and 6.8% of deliveries are late. Credit cards account for 78.5% of payment value.

## Exit codes, logs and reports

| Command | Exit 0 | Exit 1 | Other |
|---|---|---|---|
| `src.validation` | Checks passed | Quality failures found (reports still written) | 2 = could not run |
| `src.loading` | Committed or verified | Failed (nothing partial is committed) | |
| `src.transformation` | Succeeded or skipped | Model or error check failed (previous marts kept) | |
| `src.pipeline` | All steps succeeded | Exit code of the first failing step | |

The loader and transformation write `logs/olist-ingestion-*.{log,json}` and `logs/olist-transform-*.{log,json}`. The warehouse quality report is `data/processed/olist_warehouse_quality.{md,json}`.

## Folder structure

| Path | Purpose |
|---|---|
| `data/raw/olist` | Original Olist CSVs (input of record, never modified) |
| `data/processed` | Validation and warehouse quality reports |
| `src/extraction`, `src/validation` | CSV reader and manifest-driven profiling |
| `src/loading` | PostgreSQL connection and the versioned RAW loader |
| `src/transformation` | SQL model runner, data quality checks, audit records |
| `src/pipeline.py` | End-to-end orchestrator |
| `sql/` | `001` typed reference schema, `002` RAW DDL, `003` RAW reconciliation, `005` audit, `010`–`030` models, `040` checks |
| `config`, `docker`, `tests`, `docs` | Manifest, local PostgreSQL, pytest suite, documentation |
| `logs`, `notebooks` | Run logs and exploratory work |
| `dags`, `dbt_project`, `.github/workflows`, `src/utils` | Reserved for later milestones (Airflow, dbt, CI) |

More detail: [architecture](docs/architecture.md) · [M1 validation](docs/milestone-1.md) · [M2 RAW ingestion](docs/milestone-2.md) · [M3 transformation](docs/milestone-3.md)

## Publishing to GitHub

The repository is initialised on branch `main`. `.gitignore` keeps `.env`, credentials, the Olist CSVs (download them from Kaggle and do not redistribute them), reports, logs and `.venv` out of Git. CI runs the test suite against a throwaway PostgreSQL service.

```powershell
git add -A
git status                      # confirm no .env, data/raw or logs are listed
git commit -m "Olist E-Commerce ELT Data Pipeline"
git remote add origin https://github.com/<your-account>/Olist-Ecommerce-ELT-Pipeline.git
git push -u origin main
```

## License and attribution

Data: Brazilian E-Commerce Public Dataset by Olist, [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/). The CSVs are not included in this repository. Choose a license for the code (for example, MIT) before publishing.
