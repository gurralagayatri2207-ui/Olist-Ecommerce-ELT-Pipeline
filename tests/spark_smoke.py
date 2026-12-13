"""Optional local test. Run from the repository root with PySpark installed."""
from tempfile import TemporaryDirectory
from pathlib import Path

from pyspark.sql import SparkSession
from azure.sales import build_sales

spark = (SparkSession.builder.master("local[2]").config("spark.sql.shuffle.partitions", "2")
         .config("spark.ui.enabled", "false").getOrCreate())
try:
    with TemporaryDirectory() as directory:
        for _ in range(2):
            result = build_sales(spark, Path("tests/fixtures/olist").resolve().as_uri(),
                                 Path(directory).as_uri(), "sample", storage="parquet")
            assert [(r.purchase_month.month, r.valid_orders, r.gross_revenue, r.average_order_value)
                    for r in result.orderBy("purchase_month").collect()] == [(1, 2, 36, 18), (3, 1, 12, 12)]
finally:
    spark.stop()
