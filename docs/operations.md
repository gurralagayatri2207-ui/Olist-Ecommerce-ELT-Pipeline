# Running and recovering Olist

Use the repository root as the working directory. Install [requirements](../requirements.txt) in an isolated Python environment. The tested combination is Python 3.14 and PostgreSQL 17. Set a password in an untracked `.env` copied from `.env.example`. Environment variables override file values. Run `docker compose -f docker/compose.yml --env-file .env up -d --wait`. Keep an existing volume's user and password consistent with its original initialization.

## First run and upgrades

Run `python -m src.pipeline` with the environment activated and all nine CSVs in `OLIST_DATA_DIR`. On an existing installation run the complete pipeline once so the loader adds the activation column before transformation. The audit schema upgrades automatically. Pre-create the configured database for a role without CREATEDB and grant permissions to create and manage its own schemas. Use a dedicated database. The default name is `ecommerce_dw`.

The example sets `OLIST_MIN_PURCHASE_DATE=2018-10-01`. Validation fails when the maximum purchase date falls below this inclusive floor. It is optional for existing environments. Set it explicitly for scheduled runs and advance it as snapshots arrive. This historical coverage check cannot detect a missing delivery of an unchanged snapshot. Monitor expected deliveries separately. Keep source batches immutable while processing.

## Five-order smoke test

In a fresh PowerShell session with the virtual environment active, use a disposable database. A local Compose user can create it automatically.

```powershell
$env:POSTGRES_DB = "olist_fixture"
$env:OLIST_DATA_DIR = "tests/fixtures/olist"
$env:OLIST_REPORT_DIR = "logs/fixture"
$env:OLIST_MIN_PURCHASE_DATE = "2018-03-01"
python -m src.pipeline
python -m src.pipeline --skip-analytics
```

Expect three valid orders, BRL 48 in sales and retention of 100%, 0%, 50% in months zero to two. Close that session before running real data. CI executes [SQL assertions](../tests/fixture_checks.sql) on this fixture.

## Airflow

Use a Linux Airflow installation with the standard provider. The DAG import was tested with `apache/airflow:3.2.1-python3.13`. Keep pipeline dependencies isolated from Airflow. Mount the checkout on each worker, set `OLIST_ROOT` to its absolute path, and install requirements into `$OLIST_ROOT/.venv` with a compatible Python interpreter. Share immutable input files and a writable report directory across workers. Provide database settings through worker environment secrets. For workers on the Compose network use host `postgres` and port `5432`. Allow writes to logs and dbt target directories.

Install `dags/olist.py` in the DAG directory. Run `airflow dags test olist_elt 2026-12-01` against a scratch target before enabling the daily schedule. This runs the current snapshot. Catchup is disabled and one run is active at a time. Validation gates ingestion, warehouse checks gate analytics, then dbt tests gate downstream refresh. Each task has a 45-minute timeout and two retries starting at five minutes with exponential backoff. Final failure logs the run and task. Configure external alert routing in the Airflow environment.

## Recovery

- For file errors, inspect `olist_quality.json`, correct the complete input batch and restart validation. Standalone `src.loading` checks structure only unless given `--require-validation`. The normal pipeline enables that flag.
- For a warehouse error, inspect `logs/olist-transform-*.json` and `audit.dq_results`. A blocking build error rolls back the warehouse. RAW is committed separately. Restore the previous input files and rerun to reactivate their digests. Use `--full-refresh` to repair manual data changes that preserve table names.
- For dbt errors, suspend BI refresh, correct the issue and run `python -m src.pipeline --from-step analytics` against the same successful warehouse. Per-model commits can leave mixed analytics versions.
- For audit history, query `SELECT run_id,status,started_at,finished_at FROM audit.pipeline_runs ORDER BY finished_at DESC LIMIT 10`. A CLI skip produces a verified database entry. Failures before fingerprinting may appear only in logs.
