# Optional Azure sales path

PostgreSQL remains the primary warehouse. The [Spark job](../azure/sales.py) supports larger collections of validated exports already in ADLS Gen2. It distributes key checks, line aggregation and the order join. No Azure resources were provisioned.

1. Use a storage account with hierarchical namespace. Configure an authorized Databricks external location and managed identity with read access to Bronze and write access to Silver and Gold. Keep credentials out of paths and notebooks.
2. Validate a complete batch with `python -m src.validation`. Land its nine original files and JSON report under `bronze/<batch>/`. Verify uploaded checksums against the report before scheduling. Landing and identity configuration are operator-managed.
3. Run `azure/sales.py` as a Databricks Python file task with the following parameters, replacing the example account and batch.

```text
--bronze abfss://olist@ACCOUNT.dfs.core.windows.net/bronze/b20181017
--output abfss://olist@ACCOUNT.dfs.core.windows.net
--batch b20181017
--storage delta
```

Silver contains typed projections of orders and items under `silver/<batch>/{orders,items}`. The job rejects bad headers, failed required casts, duplicate keys and orphan items. It assumes the complete upstream validation contract, including decimal scale, valid statuses and checks on the other seven files. Gold publishes `gold/<batch>/monthly_sales` with order count, gross sales including freight and average order value by active sales month. Compare with `analytics.sales_monthly_revenue` where valid orders exceed zero. Other domains remain in PostgreSQL.

Use a new batch ID for changed input. A retry overwrites only that batch's tables. Serialize writers and promote a batch to consumers after job success and reconciliation. Delta commits are per table. No automatic cross-table promotion is included.

For the optional local test use a separate PySpark environment with Java. From the repository root run `python -m tests.spark_smoke` in an environment where the local tests package resolves first, or set `PYTHONPATH` to the repository root and run `python tests/spark_smoke.py`. The test writes temporary Parquet twice and checks monthly results. ADLS access, Delta writes and Databricks execution still need cloud verification.
