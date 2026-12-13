-- Run in ecommerce_dw inside the ingestion transaction.
CREATE SCHEMA IF NOT EXISTS raw;

CREATE TABLE IF NOT EXISTS raw.olist_ingested_files (
    source_file text NOT NULL,
    source_sha256 text NOT NULL CHECK (source_sha256 ~ '^[0-9a-f]{64}$'),
    source_bytes bigint NOT NULL CHECK (source_bytes > 0),
    source_rows bigint NOT NULL CHECK (source_rows > 0),
    loaded_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (source_file, source_sha256)
);

ALTER TABLE raw.olist_ingested_files ADD COLUMN IF NOT EXISTS activated_at timestamptz;

CREATE TABLE IF NOT EXISTS raw.customers (
    customer_id text NOT NULL,
    customer_unique_id text NOT NULL,
    customer_zip_code_prefix text NOT NULL,
    customer_city text NOT NULL,
    customer_state text NOT NULL,
    _source_file text NOT NULL CHECK (_source_file = 'olist_customers_dataset.csv'),
    _source_sha256 text NOT NULL,
    _source_record bigint NOT NULL CHECK (_source_record > 0),
    PRIMARY KEY (_source_sha256, _source_record),
    FOREIGN KEY (_source_file, _source_sha256)
        REFERENCES raw.olist_ingested_files (source_file, source_sha256)
);

CREATE TABLE IF NOT EXISTS raw.orders (
    order_id text NOT NULL,
    customer_id text NOT NULL,
    order_status text NOT NULL,
    order_purchase_timestamp text NOT NULL,
    order_approved_at text NOT NULL,
    order_delivered_carrier_date text NOT NULL,
    order_delivered_customer_date text NOT NULL,
    order_estimated_delivery_date text NOT NULL,
    _source_file text NOT NULL CHECK (_source_file = 'olist_orders_dataset.csv'),
    _source_sha256 text NOT NULL,
    _source_record bigint NOT NULL CHECK (_source_record > 0),
    PRIMARY KEY (_source_sha256, _source_record),
    FOREIGN KEY (_source_file, _source_sha256)
        REFERENCES raw.olist_ingested_files (source_file, source_sha256)
);

CREATE TABLE IF NOT EXISTS raw.order_items (
    order_id text NOT NULL,
    order_item_id text NOT NULL,
    product_id text NOT NULL,
    seller_id text NOT NULL,
    shipping_limit_date text NOT NULL,
    price text NOT NULL,
    freight_value text NOT NULL,
    _source_file text NOT NULL CHECK (_source_file = 'olist_order_items_dataset.csv'),
    _source_sha256 text NOT NULL,
    _source_record bigint NOT NULL CHECK (_source_record > 0),
    PRIMARY KEY (_source_sha256, _source_record),
    FOREIGN KEY (_source_file, _source_sha256)
        REFERENCES raw.olist_ingested_files (source_file, source_sha256)
);

CREATE TABLE IF NOT EXISTS raw.order_payments (
    order_id text NOT NULL,
    payment_sequential text NOT NULL,
    payment_type text NOT NULL,
    payment_installments text NOT NULL,
    payment_value text NOT NULL,
    _source_file text NOT NULL CHECK (_source_file = 'olist_order_payments_dataset.csv'),
    _source_sha256 text NOT NULL,
    _source_record bigint NOT NULL CHECK (_source_record > 0),
    PRIMARY KEY (_source_sha256, _source_record),
    FOREIGN KEY (_source_file, _source_sha256)
        REFERENCES raw.olist_ingested_files (source_file, source_sha256)
);

CREATE TABLE IF NOT EXISTS raw.order_reviews (
    review_id text NOT NULL,
    order_id text NOT NULL,
    review_score text NOT NULL,
    review_comment_title text NOT NULL,
    review_comment_message text NOT NULL,
    review_creation_date text NOT NULL,
    review_answer_timestamp text NOT NULL,
    _source_file text NOT NULL CHECK (_source_file = 'olist_order_reviews_dataset.csv'),
    _source_sha256 text NOT NULL,
    _source_record bigint NOT NULL CHECK (_source_record > 0),
    PRIMARY KEY (_source_sha256, _source_record),
    FOREIGN KEY (_source_file, _source_sha256)
        REFERENCES raw.olist_ingested_files (source_file, source_sha256)
);

CREATE TABLE IF NOT EXISTS raw.products (
    product_id text NOT NULL,
    product_category_name text NOT NULL,
    product_name_lenght text NOT NULL,
    product_description_lenght text NOT NULL,
    product_photos_qty text NOT NULL,
    product_weight_g text NOT NULL,
    product_length_cm text NOT NULL,
    product_height_cm text NOT NULL,
    product_width_cm text NOT NULL,
    _source_file text NOT NULL CHECK (_source_file = 'olist_products_dataset.csv'),
    _source_sha256 text NOT NULL,
    _source_record bigint NOT NULL CHECK (_source_record > 0),
    PRIMARY KEY (_source_sha256, _source_record),
    FOREIGN KEY (_source_file, _source_sha256)
        REFERENCES raw.olist_ingested_files (source_file, source_sha256)
);

CREATE TABLE IF NOT EXISTS raw.sellers (
    seller_id text NOT NULL,
    seller_zip_code_prefix text NOT NULL,
    seller_city text NOT NULL,
    seller_state text NOT NULL,
    _source_file text NOT NULL CHECK (_source_file = 'olist_sellers_dataset.csv'),
    _source_sha256 text NOT NULL,
    _source_record bigint NOT NULL CHECK (_source_record > 0),
    PRIMARY KEY (_source_sha256, _source_record),
    FOREIGN KEY (_source_file, _source_sha256)
        REFERENCES raw.olist_ingested_files (source_file, source_sha256)
);

CREATE TABLE IF NOT EXISTS raw.geolocation (
    geolocation_zip_code_prefix text NOT NULL,
    geolocation_lat text NOT NULL,
    geolocation_lng text NOT NULL,
    geolocation_city text NOT NULL,
    geolocation_state text NOT NULL,
    _source_file text NOT NULL CHECK (_source_file = 'olist_geolocation_dataset.csv'),
    _source_sha256 text NOT NULL,
    _source_record bigint NOT NULL CHECK (_source_record > 0),
    PRIMARY KEY (_source_sha256, _source_record),
    FOREIGN KEY (_source_file, _source_sha256)
        REFERENCES raw.olist_ingested_files (source_file, source_sha256)
);

CREATE TABLE IF NOT EXISTS raw.category_translation (
    product_category_name text NOT NULL,
    product_category_name_english text NOT NULL,
    _source_file text NOT NULL CHECK (_source_file = 'product_category_name_translation.csv'),
    _source_sha256 text NOT NULL,
    _source_record bigint NOT NULL CHECK (_source_record > 0),
    PRIMARY KEY (_source_sha256, _source_record),
    FOREIGN KEY (_source_file, _source_sha256)
        REFERENCES raw.olist_ingested_files (source_file, source_sha256)
);
