-- Read-only reconciliation of every committed file version.
WITH expected (source_file) AS (
    VALUES
        ('olist_customers_dataset.csv'),
        ('olist_orders_dataset.csv'),
        ('olist_order_items_dataset.csv'),
        ('olist_order_payments_dataset.csv'),
        ('olist_order_reviews_dataset.csv'),
        ('olist_products_dataset.csv'),
        ('olist_sellers_dataset.csv'),
        ('olist_geolocation_dataset.csv'),
        ('product_category_name_translation.csv')
), loaded AS (
    SELECT _source_file, _source_sha256, count(*) AS loaded_rows,
           min(_source_record) AS first_record, max(_source_record) AS last_record
    FROM raw.customers GROUP BY _source_file, _source_sha256
    UNION ALL
    SELECT _source_file, _source_sha256, count(*) AS loaded_rows,
           min(_source_record) AS first_record, max(_source_record) AS last_record
    FROM raw.orders GROUP BY _source_file, _source_sha256
    UNION ALL
    SELECT _source_file, _source_sha256, count(*) AS loaded_rows,
           min(_source_record) AS first_record, max(_source_record) AS last_record
    FROM raw.order_items GROUP BY _source_file, _source_sha256
    UNION ALL
    SELECT _source_file, _source_sha256, count(*) AS loaded_rows,
           min(_source_record) AS first_record, max(_source_record) AS last_record
    FROM raw.order_payments GROUP BY _source_file, _source_sha256
    UNION ALL
    SELECT _source_file, _source_sha256, count(*) AS loaded_rows,
           min(_source_record) AS first_record, max(_source_record) AS last_record
    FROM raw.order_reviews GROUP BY _source_file, _source_sha256
    UNION ALL
    SELECT _source_file, _source_sha256, count(*) AS loaded_rows,
           min(_source_record) AS first_record, max(_source_record) AS last_record
    FROM raw.products GROUP BY _source_file, _source_sha256
    UNION ALL
    SELECT _source_file, _source_sha256, count(*) AS loaded_rows,
           min(_source_record) AS first_record, max(_source_record) AS last_record
    FROM raw.sellers GROUP BY _source_file, _source_sha256
    UNION ALL
    SELECT _source_file, _source_sha256, count(*) AS loaded_rows,
           min(_source_record) AS first_record, max(_source_record) AS last_record
    FROM raw.geolocation GROUP BY _source_file, _source_sha256
    UNION ALL
    SELECT _source_file, _source_sha256, count(*) AS loaded_rows,
           min(_source_record) AS first_record, max(_source_record) AS last_record
    FROM raw.category_translation GROUP BY _source_file, _source_sha256
)
SELECT expected.source_file, files.source_sha256, files.source_rows,
       COALESCE(loaded.loaded_rows, 0) AS loaded_rows,
       COALESCE(loaded.loaded_rows = files.source_rows
           AND loaded.first_record = 1 AND loaded.last_record = files.source_rows, false) AS matches,
       coalesce(files.activated_at, files.loaded_at) AS selected_at
FROM expected
LEFT JOIN raw.olist_ingested_files AS files ON files.source_file = expected.source_file
LEFT JOIN loaded ON loaded._source_file = files.source_file
                AND loaded._source_sha256 = files.source_sha256
ORDER BY expected.source_file, files.loaded_at, files.source_sha256;
