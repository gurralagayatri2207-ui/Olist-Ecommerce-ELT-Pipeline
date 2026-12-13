# Engineering audit and delivery, 13 December 2026

Scope covered the local main checkout including pending dbt work, Python entry points, eight warehouse SQL files, dbt models and tests, source contracts, all nine local CSVs, reports, environment template, Compose, CI and milestone notes. `sql/001_olist_schema.sql` is a reference schema. The runtime starts with `002`. No production credential or machine-specific application path was identified. CI uses an ephemeral test password. The local `.env` is ignored.

| Finding | Resolution |
|---|---|
| Local file ingestion, validation, SHA-256 history, SQL checks and dbt already existed. | Preserved the layer boundaries and added a hash comparison between profiling and COPY. Kaggle download remains optional and manual. |
| Loader and transformations fixed the database name while dbt honored configuration. | All use POSTGRES_DB. Tested separate warehouse, fixture and scratch targets. |
| Replaying an older digest left a later load active. Different locks allowed a load during transformation. | Explicit reactivation and one shared transaction lock. Unchanged snapshots reuse stored rows. |
| Build skipped changed SQL, missing models and all quality checks. | Hash SQL along with selected digests, check every model exists and run quality checks on cache hits. |
| Validation accepted extra columns, lacked review pair uniqueness and had no coverage threshold. | Block drift, enforce the composite review key and allow an inclusive purchase-date floor. |
| 261,831 exact duplicate geolocation rows could bias ZIP means. | Preserve all observations through staging and aggregate distinct normalized points. Other declared keys had zero duplicates. |
| Category review averages overweighted multi-item orders. Seller delivery statistics used timestamps without checking status. Payment mix included BRL 915.06 on eight itemless orders. | Aggregate once per category and order, require delivered status for seller delivery measures and apply the valid-sale rule to payments. |
| Missing monthly cohort retention, scheduler, cloud path and dashboard design. | Add dbt intermediate activity and retention models, a daily DAG, optional Spark sales job and Power BI specification. |
| CI lacked real transformation coverage without licensed exports. | Synthetic data exercises split payments, multiple reviews, repeated items, cancellations, missing items, duplicate points and inactive months. |

## Local evidence

- PostgreSQL 17 loaded 1,550,922 rows. The second full workflow kept nine versions. All 25 blocking SQL checks passed on build and replay. Twelve warning categories include 775 orders without items, one without payments, 250 payment mismatches above BRL 1 and eight delivered orders lacking a delivery timestamp.
- 99,441 orders yielded 98,199 valid sales. Payment mix reconciled to BRL 15,738,221.95. Category review averages matched across SQL and dbt. Month zero contained 94,983 buyers in 23 cohorts.
- 70 pytest cases passed, including live rollback, missing model recovery and reactivation checks. Real and synthetic dbt builds each passed 25 models and 217 tests. All 326 documented columns matched the database. Synthetic SQL assertions passed after replay.
- Dependency and Compose checks passed. Airflow 3.2.1 imported five tasks. Spark 4.3.0 executed the synthetic Parquet test twice within one smoke run.

See [operations](operations.md) for recovery and limitations. No hosted CI run, live Airflow scheduling, Azure deployment or Power BI publication was performed. Incrementality is per complete file. Changed batches rebuild warehouse tables and dbt refreshes all analytics tables. Historical RAW growth increases reconciliation cost.
