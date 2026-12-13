"""Distributed monthly sales for validated Olist snapshots on ADLS Gen2 or local storage."""
import re


def build_sales(spark, bronze, output, batch, *, storage="delta"):
    """Use immutable, validated inputs. Rewrite only the selected batch on retry."""
    if not re.fullmatch(r"[A-Za-z0-9_-]+", batch) or storage not in {"delta", "parquet"}:
        raise ValueError("Invalid batch or format")

    def read_csv(table, columns):
        path = f"{bronze.rstrip('/')}/olist_{table}_dataset.csv"
        frame = spark.read.options(header=True, mode="FAILFAST", inferSchema=False).csv(path)
        if frame.columns != columns.split():
            raise ValueError(f"Unexpected {table} header")
        return frame

    def publish(frame, layer, name):
        path = f"{output.rstrip('/')}/{layer}/{batch}/{name}"
        frame.write.format(storage).mode("overwrite").save(path)
        return spark.read.format(storage).load(path)

    orders = read_csv("orders", "order_id customer_id order_status order_purchase_timestamp "
                      "order_approved_at order_delivered_carrier_date order_delivered_customer_date "
                      "order_estimated_delivery_date").selectExpr(
        "order_id", "order_status", "try_cast(order_purchase_timestamp as timestamp_ntz) as purchased_at"
    )
    items = read_csv("order_items", "order_id order_item_id product_id seller_id shipping_limit_date "
                     "price freight_value").selectExpr(
        "order_id", "try_cast(order_item_id as int) as item_id",
        "try_cast(price as decimal(12,2)) as price", "try_cast(freight_value as decimal(12,2)) as freight"
    )
    for frame, keys, invalid in [
        (orders, ["order_id"], "purchased_at is null or order_status is null"),
        (items, ["order_id", "item_id"], "item_id is null or item_id < 1 or price is null or price < 0 "
         "or freight is null or freight < 0"),
    ]:
        if not frame.take(1) or frame.filter("order_id is null or " + invalid).take(1):
            raise ValueError(f"Empty or invalid records for {keys}")
        if frame.groupBy(*keys).count().filter("count > 1").take(1):
            raise ValueError(f"Duplicate keys for {keys}")
    if items.join(orders, "order_id", "left_anti").take(1):
        raise ValueError("Orphan items")

    orders = publish(orders, "silver", "orders")
    items = publish(items, "silver", "items")
    # Reduce line items before joining to keep order counts and AOV at order grain.
    from pyspark.sql import functions as F

    totals = items.groupBy("order_id").agg(F.sum(F.col("price") + F.col("freight")).alias("gross"))
    valid = orders.filter("order_status not in ('canceled','unavailable')").join(totals, "order_id")
    monthly = valid.groupBy(F.trunc("purchased_at", "month").alias("purchase_month")).agg(
        F.count("*").alias("valid_orders"),
        F.sum("gross").alias("gross_revenue"),
        F.round(F.avg("gross"), 2).alias("average_order_value"),
    )
    return publish(monthly, "gold", "monthly_sales")


if __name__ == "__main__":
    import argparse
    from pyspark.sql import SparkSession

    parser = argparse.ArgumentParser()
    parser.add_argument("--bronze", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--batch", required=True)
    parser.add_argument("--storage", choices=["parquet", "delta"], default="delta")
    build_sales(SparkSession.builder.getOrCreate(), **vars(parser.parse_args()))
