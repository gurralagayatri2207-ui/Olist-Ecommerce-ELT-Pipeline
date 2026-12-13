-- INTERMEDIATE: resolve grain before facts are joined. Items, payments and reviews all have several rows per
-- order, so each is aggregated to exactly one row per order here; joining the raw grains directly would multiply
-- revenue. Geolocation is reduced to one row per ZIP prefix.

CREATE SCHEMA IF NOT EXISTS intermediate;

-- model: intermediate.zip_geolocation
-- One point per ZIP prefix: mean of the in-Brazil observations, most frequent (normalised) city and state.
DROP TABLE IF EXISTS intermediate.zip_geolocation CASCADE;
CREATE TABLE intermediate.zip_geolocation AS
SELECT geolocation_zip_code_prefix                                           AS zip_code_prefix,
       round(avg(geolocation_lat)::numeric, 6)::double precision             AS latitude,
       round(avg(geolocation_lng)::numeric, 6)::double precision             AS longitude,
       mode() WITHIN GROUP (ORDER BY geolocation_city)                       AS city,
       mode() WITHIN GROUP (ORDER BY geolocation_state)                      AS state,
       count(*)                                                              AS observations
FROM (
    SELECT DISTINCT geolocation_zip_code_prefix, geolocation_lat, geolocation_lng,
                    geolocation_city, geolocation_state
    FROM staging.geolocation WHERE within_brazil
) AS unique_points
GROUP BY geolocation_zip_code_prefix;
ALTER TABLE intermediate.zip_geolocation ADD PRIMARY KEY (zip_code_prefix);

-- model: intermediate.order_items_summary
DROP TABLE IF EXISTS intermediate.order_items_summary CASCADE;
CREATE TABLE intermediate.order_items_summary AS
SELECT order_id,
       count(*)                           AS item_count,
       count(DISTINCT product_id)         AS distinct_products,
       count(DISTINCT seller_id)          AS distinct_sellers,
       sum(price)                         AS items_value,
       sum(freight_value)                 AS freight_value,
       sum(price + freight_value)         AS order_value
FROM staging.order_items
GROUP BY order_id;
ALTER TABLE intermediate.order_items_summary ADD PRIMARY KEY (order_id);

-- model: intermediate.order_payments_summary
-- primary_payment_type = the tender that paid the largest share (ties: lowest payment_sequential).
DROP TABLE IF EXISTS intermediate.order_payments_summary CASCADE;
CREATE TABLE intermediate.order_payments_summary AS
WITH ranked AS (
    SELECT p.*,
           row_number() OVER (PARTITION BY order_id ORDER BY payment_value DESC, payment_sequential) AS value_rank
    FROM staging.order_payments p
)
SELECT order_id,
       count(*)                                                        AS payment_count,
       sum(payment_value)                                              AS payment_total,
       max(payment_installments)                                       AS max_installments,
       max(payment_type) FILTER (WHERE value_rank = 1)                 AS primary_payment_type,
       array_agg(DISTINCT payment_type ORDER BY payment_type)          AS payment_types,
       coalesce(sum(payment_value) FILTER (WHERE payment_type = 'voucher'), 0) AS voucher_value
FROM ranked
GROUP BY order_id;
ALTER TABLE intermediate.order_payments_summary ADD PRIMARY KEY (order_id);

-- model: intermediate.order_reviews_summary
-- Some orders carry several reviews: keep the average, the count, and the most recently answered score.
DROP TABLE IF EXISTS intermediate.order_reviews_summary CASCADE;
CREATE TABLE intermediate.order_reviews_summary AS
WITH latest AS (
    SELECT DISTINCT ON (order_id) order_id, review_score AS latest_review_score
    FROM staging.order_reviews
    ORDER BY order_id, review_answer_timestamp DESC, review_creation_date DESC, review_id
)
SELECT r.order_id,
       count(*)                                                     AS review_count,
       round(avg(r.review_score), 2)                                AS avg_review_score,
       l.latest_review_score,
       bool_or(r.review_comment_message IS NOT NULL)                AS has_comment,
       min(r.review_creation_date)                                  AS first_review_at
FROM staging.order_reviews r
JOIN latest l USING (order_id)
GROUP BY r.order_id, l.latest_review_score;
ALTER TABLE intermediate.order_reviews_summary ADD PRIMARY KEY (order_id);
