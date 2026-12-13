-- STAGING: typed, cleaned copies of the current RAW file versions. One model per "-- model:" block; the runner
-- (src/transformation) executes the blocks in order inside one transaction and times each one.
-- Rules: blank text -> NULL, explicit casts, primary keys assert the documented grain (a duplicate fails the build),
-- city names are normalised (lower case, accents removed, single spaces) because Olist mixes "sao paulo"/"são paulo".

CREATE SCHEMA IF NOT EXISTS staging;

CREATE OR REPLACE FUNCTION staging.normalize_city(value text) RETURNS text
LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
    SELECT NULLIF(regexp_replace(lower(btrim(translate(value,
        'áàâãäéèêëíìîïóòôõöúùûüçñÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ',
        'aaaaaeeeeiiiiooooouuuucnAAAAAEEEEIIIIOOOOOUUUUCN'))), '\s+', ' ', 'g'), '')
$$;

-- model: staging.source_versions
-- The active committed version of each file. RAW keeps every version; downstream reads only these.
DROP TABLE IF EXISTS staging.source_versions CASCADE;
CREATE TABLE staging.source_versions AS
SELECT DISTINCT ON (source_file) source_file, source_sha256, source_rows, loaded_at
FROM raw.olist_ingested_files
ORDER BY source_file, coalesce(activated_at, loaded_at) DESC, source_sha256 DESC;
ALTER TABLE staging.source_versions ADD PRIMARY KEY (source_file);

-- model: staging.customers
DROP TABLE IF EXISTS staging.customers CASCADE;
CREATE TABLE staging.customers AS
SELECT r.customer_id,
       r.customer_unique_id,
       r.customer_zip_code_prefix,
       staging.normalize_city(r.customer_city) AS customer_city,
       upper(btrim(r.customer_state))          AS customer_state
FROM raw.customers r
JOIN staging.source_versions v ON v.source_sha256 = r._source_sha256;
ALTER TABLE staging.customers ADD PRIMARY KEY (customer_id);
CREATE INDEX ON staging.customers (customer_unique_id);

-- model: staging.orders
DROP TABLE IF EXISTS staging.orders CASCADE;
CREATE TABLE staging.orders AS
SELECT r.order_id,
       r.customer_id,
       r.order_status,
       r.order_purchase_timestamp::timestamp                   AS order_purchase_timestamp,
       NULLIF(r.order_approved_at, '')::timestamp              AS order_approved_at,
       NULLIF(r.order_delivered_carrier_date, '')::timestamp   AS order_delivered_carrier_date,
       NULLIF(r.order_delivered_customer_date, '')::timestamp  AS order_delivered_customer_date,
       r.order_estimated_delivery_date::timestamp              AS order_estimated_delivery_date
FROM raw.orders r
JOIN staging.source_versions v ON v.source_sha256 = r._source_sha256;
ALTER TABLE staging.orders ADD PRIMARY KEY (order_id);
CREATE INDEX ON staging.orders (customer_id);

-- model: staging.order_items
DROP TABLE IF EXISTS staging.order_items CASCADE;
CREATE TABLE staging.order_items AS
SELECT r.order_id,
       r.order_item_id::integer               AS order_item_id,
       r.product_id,
       r.seller_id,
       r.shipping_limit_date::timestamp       AS shipping_limit_date,
       r.price::numeric(12, 2)                AS price,
       r.freight_value::numeric(12, 2)        AS freight_value
FROM raw.order_items r
JOIN staging.source_versions v ON v.source_sha256 = r._source_sha256;
ALTER TABLE staging.order_items ADD PRIMARY KEY (order_id, order_item_id);
CREATE INDEX ON staging.order_items (product_id);
CREATE INDEX ON staging.order_items (seller_id);

-- model: staging.order_payments
DROP TABLE IF EXISTS staging.order_payments CASCADE;
CREATE TABLE staging.order_payments AS
SELECT r.order_id,
       r.payment_sequential::integer          AS payment_sequential,
       r.payment_type,
       r.payment_installments::integer        AS payment_installments,
       r.payment_value::numeric(12, 2)        AS payment_value
FROM raw.order_payments r
JOIN staging.source_versions v ON v.source_sha256 = r._source_sha256;
ALTER TABLE staging.order_payments ADD PRIMARY KEY (order_id, payment_sequential);

-- model: staging.order_reviews
-- review_id recurs across orders in the source, so the grain is (review_id, order_id).
DROP TABLE IF EXISTS staging.order_reviews CASCADE;
CREATE TABLE staging.order_reviews AS
SELECT r.review_id,
       r.order_id,
       r.review_score::smallint                       AS review_score,
       NULLIF(btrim(r.review_comment_title), '')      AS review_comment_title,
       NULLIF(btrim(r.review_comment_message), '')    AS review_comment_message,
       r.review_creation_date::timestamp              AS review_creation_date,
       r.review_answer_timestamp::timestamp           AS review_answer_timestamp
FROM raw.order_reviews r
JOIN staging.source_versions v ON v.source_sha256 = r._source_sha256;
ALTER TABLE staging.order_reviews ADD PRIMARY KEY (review_id, order_id);
CREATE INDEX ON staging.order_reviews (order_id);

-- model: staging.products
-- Source column typos ("lenght") are corrected here; RAW keeps the original names.
DROP TABLE IF EXISTS staging.products CASCADE;
CREATE TABLE staging.products AS
SELECT r.product_id,
       NULLIF(btrim(r.product_category_name), '')           AS product_category_name,
       NULLIF(r.product_name_lenght, '')::integer           AS product_name_length,
       NULLIF(r.product_description_lenght, '')::integer    AS product_description_length,
       NULLIF(r.product_photos_qty, '')::integer            AS product_photos_qty,
       NULLIF(r.product_weight_g, '')::integer              AS product_weight_g,
       NULLIF(r.product_length_cm, '')::integer             AS product_length_cm,
       NULLIF(r.product_height_cm, '')::integer             AS product_height_cm,
       NULLIF(r.product_width_cm, '')::integer              AS product_width_cm
FROM raw.products r
JOIN staging.source_versions v ON v.source_sha256 = r._source_sha256;
ALTER TABLE staging.products ADD PRIMARY KEY (product_id);

-- model: staging.sellers
DROP TABLE IF EXISTS staging.sellers CASCADE;
CREATE TABLE staging.sellers AS
SELECT r.seller_id,
       r.seller_zip_code_prefix,
       staging.normalize_city(r.seller_city)  AS seller_city,
       upper(btrim(r.seller_state))           AS seller_state
FROM raw.sellers r
JOIN staging.source_versions v ON v.source_sha256 = r._source_sha256;
ALTER TABLE staging.sellers ADD PRIMARY KEY (seller_id);

-- model: staging.geolocation
-- All 1M source observations are kept (with their RAW record number); within_brazil flags coordinates inside
-- Brazil's bounding box so ZIP-level averages can exclude the few far-off points.
DROP TABLE IF EXISTS staging.geolocation CASCADE;
CREATE TABLE staging.geolocation AS
SELECT r._source_record                                  AS source_record,
       r.geolocation_zip_code_prefix,
       r.geolocation_lat::double precision                AS geolocation_lat,
       r.geolocation_lng::double precision                AS geolocation_lng,
       staging.normalize_city(r.geolocation_city)         AS geolocation_city,
       upper(btrim(r.geolocation_state))                  AS geolocation_state,
       (r.geolocation_lat::double precision BETWEEN -34.0 AND 5.5
        AND r.geolocation_lng::double precision BETWEEN -74.0 AND -34.0) AS within_brazil
FROM raw.geolocation r
JOIN staging.source_versions v ON v.source_sha256 = r._source_sha256;
ALTER TABLE staging.geolocation ADD PRIMARY KEY (source_record);
CREATE INDEX ON staging.geolocation (geolocation_zip_code_prefix);

-- model: staging.category_translation
DROP TABLE IF EXISTS staging.category_translation CASCADE;
CREATE TABLE staging.category_translation AS
SELECT btrim(r.product_category_name)          AS product_category_name,
       btrim(r.product_category_name_english)  AS product_category_name_english
FROM raw.category_translation r
JOIN staging.source_versions v ON v.source_sha256 = r._source_sha256;
ALTER TABLE staging.category_translation ADD PRIMARY KEY (product_category_name);
