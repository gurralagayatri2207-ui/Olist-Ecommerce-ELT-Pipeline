# M2 PostgreSQL RAW ingestion

The loader is part of the Olist E-Commerce ELT Data Pipeline. Source verification passed for all nine CSVs. Live ingestion was verified on 2026-12-08 against PostgreSQL 17 in Docker (see [Live verification](#live-verification-2026-12-08)).

## Load contract

1. The loader verifies each expected filename and header against `config/olist.yaml`. It counts logical CSV records, including quoted multiline fields, and captures the SHA-256 and size of the bytes it passes to PostgreSQL.
2. It connects to `ecommerce_dw`. When the database is absent, it connects to the maintenance database `postgres` and creates the warehouse if the configured role has permission.
3. It creates the `raw` schema and loads file bytes using PostgreSQL `COPY FROM STDIN`. Every source field lands as text. ZIP prefixes, whitespace, source duplicates, and empty fields are preserved. A source field without text loads as an empty string. Original CSV syntax and bytes remain available in `data/raw/olist/`.
4. A session transaction serializes concurrent loader runs with an advisory lock. Each permanent RAW row identifies its source file, SHA-256, and one-based record number. A file version is considered complete only when its committed row count and record-number range match the verified CSV.
5. Replaying identical file bytes verifies the committed counts and skips insertion. Changed bytes append a new version. If a file fails to load or reconcile, new RAW writes and ledger changes from that run roll back together. A warehouse created during bootstrap can persist because PostgreSQL requires separate database creation.

SQL DDL lives in `sql/002_raw_olist.sql`. `sql/003_validate_raw_olist.sql` independently reconciles committed versions and flags missing expected files. The existing typed DDL from M1 remains a reference. Business typing, null interpretation, joins, deduplication, and aggregation belong in PostgreSQL/dbt downstream.

PostgreSQL documents the CSV copy options and database creation privileges. [COPY](https://www.postgresql.org/docs/17/sql-copy.html) · [CREATE DATABASE](https://www.postgresql.org/docs/17/sql-createdatabase.html)

## Commands and results

| Command | Result |
|---|---|
| `./.venv/Scripts/python -m src.loading --verify-only` | Exit 0. Nine verified files, 1,550,922 records. |
| `./.venv/Scripts/python -m src.loading` | Exit 1 at database connectivity. Source preflight passed. No database creation or writes were confirmed. |
| `./.venv/Scripts/python -m src.loading.postgres --database ecommerce_dw` | Exit 1 with `OperationalError`. |
| `./.venv/Scripts/python -m pytest -q` | 39 passed, one live PostgreSQL test skipped. |
| `./.venv/Scripts/python -m pip check` | Passed. No broken requirements. |
| `docker version` | The Docker client responded. The Docker engine pipe was absent. |
| `docker compose -f docker/compose.yml config --quiet` | Missing `POSTGRES_PASSWORD` blocked interpolation. |
| `docker compose -f docker/compose.yml config --no-interpolate --quiet` | Exit 0 with a Docker user-config access warning. |

| Source | Verified records |
|---|---:|
| Customers | 99,441 |
| Orders | 99,441 |
| Order items | 112,650 |
| Order payments | 103,886 |
| Order reviews | 99,224 |
| Products | 32,951 |
| Sellers | 3,095 |
| Geolocation | 1,000,163 |
| Category translation | 71 |
| **Total** | **1,550,922** |

Run-specific logs and reports are ignored by Git. See the [source verification report](../logs/olist-ingestion-20261207T055821Z-3f7025ea1843.json) and the [connection failure report](../logs/olist-ingestion-20261207T055821Z-e6cbe38dc908.json) in this workspace. The loaded counts remain null in both reports because neither run reconciled rows against a database.

## Live verification (2026-12-08)

The first attempt above failed because Docker was not running. A second issue was a port clash: another local project already published PostgreSQL on 5432. The Compose service now publishes on `127.0.0.1:5433`, the loader defaults to 5433, and `.env.example` uses `POSTGRES_DB=ecommerce_dw`.

| Command | Result |
|---|---|
| `docker compose -f docker/compose.yml --env-file .env up -d --wait` | PostgreSQL 17 healthy on 127.0.0.1:5433. |
| `./.venv/Scripts/python -m src.loading` (first run) | Exit 0 in about 40 s. All nine files `loaded`, 1,550,922 rows. |
| `./.venv/Scripts/python -m src.loading` (second run) | Exit 0. All nine files `already_loaded` with identical counts. |
| `sql/003_validate_raw_olist.sql` | `matches = t` for all nine files. |
| `OLIST_TEST_POSTGRES_DB=olist_test_scratch pytest` | The live loader test passed. |

## Original live verification steps

Start Docker Desktop and use the [README setup](../README.md), or supply the connection settings for an existing PostgreSQL server. Use the server's actual credentials or authentication method. For a missing warehouse, the role must be permitted to create it, or a database administrator must create it and grant access. Run the loader twice. On the first successful run, the report should show `loaded` for new versions. The next run should report `already_loaded` with the same counts. Run the standalone reconciliation query after both runs.

The optional PostgreSQL test runs when `OLIST_TEST_POSTGRES_DB` points to an empty scratch database on the configured server. It checks CSV preservation, retry behavior, SQL reconciliation and rollback using a small fixture.

M3 is now implemented. See [milestone-3.md](milestone-3.md).
