-- MART: analytics-ready star schema and aggregates.
-- Business rules (documented in docs/milestone-3.md):
--   * Revenue = item price + freight from order items. Orders in status canceled/unavailable are not revenue.
--   * Late delivery = delivered to the customer on a later calendar day than the estimated delivery date.
--   * Customer = customer_unique_id (Olist issues a new customer_id per order).

CREATE SCHEMA IF NOT EXISTS mart;

-- model: mart.dim_date
DROP TABLE IF EXISTS mart.dim_date CASCADE;
CREATE TABLE mart.dim_date AS
SELECT d::date                                   AS date_day,
       extract(year FROM d)::integer             AS year,
       extract(quarter FROM d)::integer          AS quarter,
       extract(month FROM d)::integer            AS month,
       to_char(d, 'YYYY-MM')                     AS year_month,
       extract(isodow FROM d)::integer           AS iso_day_of_week,
       trim(to_char(d, 'Day'))                   AS day_name,
       extract(isodow FROM d) IN (6, 7)          AS is_weekend
FROM generate_series(
        (SELECT min(order_purchase_timestamp)::date FROM staging.orders),
        (SELECT greatest(max(order_estimated_delivery_date), max(order_delivered_customer_date))::date
         FROM staging.orders),
        interval '1 day') AS d;
ALTER TABLE mart.dim_date ADD PRIMARY KEY (date_day);

-- model: mart.dim_products
-- Two Olist categories have no English translation; they keep the Portuguese name and is_translated = false.
DROP TABLE IF EXISTS mart.dim_products CASCADE;
CREATE TABLE mart.dim_products AS
SELECT p.product_id,
       p.product_category_name,
       coalesce(t.product_category_name_english, p.product_category_name, 'unknown') AS category,
       t.product_category_name_english IS NOT NULL                                   AS is_translated,
       p.product_name_length,
       p.product_description_length,
       p.product_photos_qty,
       p.product_weight_g,
       p.product_length_cm,
       p.product_height_cm,
       p.product_width_cm,
       p.product_length_cm * p.product_height_cm * p.product_width_cm                AS product_volume_cm3
FROM staging.products p
LEFT JOIN staging.category_translation t USING (product_category_name);
ALTER TABLE mart.dim_products ADD PRIMARY KEY (product_id);
CREATE INDEX ON mart.dim_products (category);

-- model: mart.dim_sellers
DROP TABLE IF EXISTS mart.dim_sellers CASCADE;
CREATE TABLE mart.dim_sellers AS
SELECT s.seller_id,
       s.seller_zip_code_prefix,
       s.seller_city,
       s.seller_state,
       g.latitude  AS seller_latitude,
       g.longitude AS seller_longitude
FROM staging.sellers s
LEFT JOIN intermediate.zip_geolocation g ON g.zip_code_prefix = s.seller_zip_code_prefix;
ALTER TABLE mart.dim_sellers ADD PRIMARY KEY (seller_id);

-- model: mart.fct_orders
-- One row per order with item, payment, review and delivery measures resolved to order grain.
DROP TABLE IF EXISTS mart.fct_orders CASCADE;
CREATE TABLE mart.fct_orders AS
SELECT o.order_id,
       o.customer_id,
       c.customer_unique_id,
       c.customer_state,
       c.customer_city,
       o.order_status,
       o.order_status NOT IN ('canceled', 'unavailable')                              AS is_revenue_order,
       o.order_purchase_timestamp,
       o.order_purchase_timestamp::date                                               AS purchase_date,
       o.order_approved_at,
       o.order_delivered_carrier_date,
       o.order_delivered_customer_date,
       o.order_estimated_delivery_date,
       coalesce(i.item_count, 0)                                                      AS item_count,
       coalesce(i.distinct_sellers, 0)                                                AS distinct_sellers,
       coalesce(i.items_value, 0)                                                     AS items_value,
       coalesce(i.freight_value, 0)                                                   AS freight_value,
       coalesce(i.order_value, 0)                                                     AS order_value,
       coalesce(p.payment_total, 0)                                                   AS payment_total,
       coalesce(p.payment_count, 0)                                                   AS payment_count,
       p.primary_payment_type,
       p.max_installments,
       r.avg_review_score,
       r.latest_review_score,
       coalesce(r.review_count, 0)                                                    AS review_count,
       round(extract(epoch FROM o.order_approved_at - o.order_purchase_timestamp) / 3600.0, 2)
                                                                                      AS approval_hours,
       round(extract(epoch FROM o.order_delivered_customer_date - o.order_purchase_timestamp) / 86400.0, 2)
                                                                                      AS delivery_days,
       (o.order_estimated_delivery_date::date - o.order_purchase_timestamp::date)     AS estimated_delivery_days,
       CASE WHEN o.order_delivered_customer_date IS NULL THEN NULL
            ELSE o.order_delivered_customer_date::date > o.order_estimated_delivery_date::date END
                                                                                      AS is_delivered_late,
       i.order_id IS NOT NULL                                                         AS has_items,
       abs(coalesce(p.payment_total, 0) - coalesce(i.order_value, 0)) > 1.00          AS payment_mismatch
FROM staging.orders o
JOIN staging.customers c USING (customer_id)
LEFT JOIN intermediate.order_items_summary i USING (order_id)
LEFT JOIN intermediate.order_payments_summary p USING (order_id)
LEFT JOIN intermediate.order_reviews_summary r USING (order_id);
ALTER TABLE mart.fct_orders ADD PRIMARY KEY (order_id);
CREATE INDEX ON mart.fct_orders (customer_unique_id);
CREATE INDEX ON mart.fct_orders (purchase_date);

-- model: mart.fct_order_items
DROP TABLE IF EXISTS mart.fct_order_items CASCADE;
CREATE TABLE mart.fct_order_items AS
SELECT i.order_id,
       i.order_item_id,
       i.product_id,
       i.seller_id,
       f.customer_unique_id,
       f.order_status,
       f.is_revenue_order,
       f.purchase_date,
       p.category,
       f.customer_state,
       s.seller_state,
       f.customer_state = s.seller_state     AS is_same_state,
       i.shipping_limit_date,
       i.price,
       i.freight_value,
       i.price + i.freight_value             AS item_total
FROM staging.order_items i
JOIN mart.fct_orders f USING (order_id)
JOIN mart.dim_products p USING (product_id)
JOIN mart.dim_sellers s USING (seller_id);
ALTER TABLE mart.fct_order_items ADD PRIMARY KEY (order_id, order_item_id);
CREATE INDEX ON mart.fct_order_items (seller_id);
CREATE INDEX ON mart.fct_order_items (product_id);

-- model: mart.dim_customers
-- One row per real customer (customer_unique_id); location is taken from the most recent order.
DROP TABLE IF EXISTS mart.dim_customers CASCADE;
CREATE TABLE mart.dim_customers AS
WITH latest AS (
    SELECT DISTINCT ON (c.customer_unique_id)
           c.customer_unique_id, c.customer_zip_code_prefix, c.customer_city, c.customer_state
    FROM staging.customers c
    JOIN staging.orders o USING (customer_id)
    ORDER BY c.customer_unique_id, o.order_purchase_timestamp DESC, o.order_id
), activity AS (
    SELECT customer_unique_id,
           count(*)                                                AS order_count,
           count(*) FILTER (WHERE order_status = 'delivered')     AS delivered_orders,
           min(order_purchase_timestamp)                           AS first_order_at,
           max(order_purchase_timestamp)                           AS last_order_at,
           sum(order_value) FILTER (WHERE is_revenue_order)        AS lifetime_value,
           round(avg(avg_review_score), 2)                         AS avg_review_score
    FROM mart.fct_orders
    GROUP BY customer_unique_id
)
SELECT l.customer_unique_id,
       l.customer_zip_code_prefix,
       l.customer_city,
       l.customer_state,
       g.latitude  AS customer_latitude,
       g.longitude AS customer_longitude,
       a.order_count,
       a.delivered_orders,
       a.first_order_at,
       a.last_order_at,
       coalesce(a.lifetime_value, 0) AS lifetime_value,
       a.avg_review_score,
       a.order_count > 1            AS is_repeat_customer
FROM latest l
JOIN activity a USING (customer_unique_id)
LEFT JOIN intermediate.zip_geolocation g ON g.zip_code_prefix = l.customer_zip_code_prefix;
ALTER TABLE mart.dim_customers ADD PRIMARY KEY (customer_unique_id);

-- model: mart.agg_monthly_sales
-- Month-over-month growth with LAG and a running total with a window SUM.
DROP TABLE IF EXISTS mart.agg_monthly_sales CASCADE;
CREATE TABLE mart.agg_monthly_sales AS
WITH monthly AS (
    SELECT date_trunc('month', order_purchase_timestamp)::date   AS month,
           count(*)                                              AS orders,
           count(DISTINCT customer_unique_id)                    AS customers,
           sum(item_count)                                       AS items,
           sum(items_value)                                      AS items_value,
           sum(freight_value)                                    AS freight_value,
           sum(order_value)                                      AS revenue
    FROM mart.fct_orders
    WHERE is_revenue_order AND has_items
    GROUP BY 1
)
SELECT month,
       orders,
       customers,
       items,
       items_value,
       freight_value,
       revenue,
       round(revenue / orders, 2)                                                     AS avg_order_value,
       round(100.0 * (revenue - lag(revenue) OVER w) / NULLIF(lag(revenue) OVER w, 0), 2) AS revenue_mom_pct,
       sum(revenue) OVER (ORDER BY month ROWS UNBOUNDED PRECEDING)                    AS cumulative_revenue
FROM monthly
WINDOW w AS (ORDER BY month);
ALTER TABLE mart.agg_monthly_sales ADD PRIMARY KEY (month);

-- model: mart.agg_seller_performance
DROP TABLE IF EXISTS mart.agg_seller_performance CASCADE;
CREATE TABLE mart.agg_seller_performance AS
WITH seller_orders AS (
    SELECT DISTINCT i.seller_id, f.order_id, f.avg_review_score,
           CASE WHEN f.order_status = 'delivered' THEN f.is_delivered_late END AS is_delivered_late,
           CASE WHEN f.order_status = 'delivered' THEN f.delivery_days END AS delivery_days
    FROM mart.fct_order_items i
    JOIN mart.fct_orders f USING (order_id)
    WHERE i.is_revenue_order
), sales AS (
    SELECT seller_id, count(*) AS items_sold, sum(price) AS items_value, sum(item_total) AS revenue,
           count(DISTINCT category) AS categories
    FROM mart.fct_order_items
    WHERE is_revenue_order
    GROUP BY seller_id
), service AS (
    SELECT seller_id,
           count(*)                                                                    AS orders,
           round(avg(avg_review_score), 2)                                             AS avg_review_score,
           round(avg(delivery_days), 2)                                                AS avg_delivery_days,
           round(100.0 * count(*) FILTER (WHERE is_delivered_late)
                 / NULLIF(count(*) FILTER (WHERE is_delivered_late IS NOT NULL), 0), 2) AS late_delivery_pct
    FROM seller_orders
    GROUP BY seller_id
)
SELECT d.seller_id,
       d.seller_city,
       d.seller_state,
       sv.orders,
       s.items_sold,
       s.items_value,
       s.revenue,
       s.categories,
       sv.avg_review_score,
       sv.avg_delivery_days,
       sv.late_delivery_pct,
       dense_rank() OVER (ORDER BY s.revenue DESC)                             AS revenue_rank,
       round((percent_rank() OVER (ORDER BY s.revenue))::numeric * 100, 1)     AS revenue_percentile
FROM sales s
JOIN service sv USING (seller_id)
JOIN mart.dim_sellers d USING (seller_id);
ALTER TABLE mart.agg_seller_performance ADD PRIMARY KEY (seller_id);

-- model: mart.agg_category_performance
DROP TABLE IF EXISTS mart.agg_category_performance CASCADE;
CREATE TABLE mart.agg_category_performance AS
WITH category_orders AS (
    SELECT category, order_id, count(*) AS units, sum(price) AS subtotal, sum(item_total) AS gross
    FROM mart.fct_order_items WHERE is_revenue_order
    GROUP BY category, order_id
), category_sales AS (
    SELECT i.category,
           sum(i.units)::bigint             AS items_sold,
           count(DISTINCT i.order_id)       AS orders,
           sum(i.subtotal)                  AS items_value,
           sum(i.gross)                     AS revenue,
           round(sum(i.subtotal) / sum(i.units), 2)           AS avg_item_price,
           round(avg(f.avg_review_score), 2) AS avg_review_score
    FROM category_orders i
    JOIN mart.fct_orders f USING (order_id)
    GROUP BY i.category
)
SELECT category,
       items_sold,
       orders,
       items_value,
       revenue,
       avg_item_price,
       avg_review_score,
       round(100.0 * revenue / nullif(sum(revenue) OVER (), 0), 2)    AS revenue_share_pct,
       rank() OVER (ORDER BY revenue DESC)                 AS revenue_rank
FROM category_sales;
ALTER TABLE mart.agg_category_performance ADD PRIMARY KEY (category);

-- model: mart.agg_delivery_by_state
-- Delivered orders only; median via percentile_cont.
DROP TABLE IF EXISTS mart.agg_delivery_by_state CASCADE;
CREATE TABLE mart.agg_delivery_by_state AS
SELECT customer_state,
       count(*)                                                                          AS delivered_orders,
       round(avg(delivery_days), 2)                                                      AS avg_delivery_days,
       round((percentile_cont(0.5) WITHIN GROUP (ORDER BY delivery_days))::numeric, 2)   AS median_delivery_days,
       round(avg(estimated_delivery_days), 2)                                            AS avg_estimated_days,
       round(100.0 * count(*) FILTER (WHERE is_delivered_late) / count(*), 2)            AS late_delivery_pct,
       round(avg(freight_value), 2)                                                      AS avg_freight_value,
       round(avg(avg_review_score), 2)                                                   AS avg_review_score
FROM mart.fct_orders
WHERE order_status = 'delivered' AND order_delivered_customer_date IS NOT NULL
GROUP BY customer_state;
ALTER TABLE mart.agg_delivery_by_state ADD PRIMARY KEY (customer_state);

-- model: mart.agg_payment_mix
DROP TABLE IF EXISTS mart.agg_payment_mix CASCADE;
CREATE TABLE mart.agg_payment_mix AS
SELECT p.payment_type,
       count(DISTINCT p.order_id)                                       AS orders,
       count(*)                                                         AS payments,
       sum(p.payment_value)                                             AS payment_value,
       round(100.0 * sum(p.payment_value) / nullif(sum(sum(p.payment_value)) OVER (), 0), 2) AS value_share_pct,
       round(avg(p.payment_installments), 2)                            AS avg_installments,
       round(avg(p.payment_value), 2)                                   AS avg_payment_value
FROM staging.order_payments p
JOIN mart.fct_orders f USING (order_id)
WHERE f.is_revenue_order AND f.has_items
GROUP BY p.payment_type;
ALTER TABLE mart.agg_payment_mix ADD PRIMARY KEY (payment_type);

-- model: mart.customer_rfm
-- RFM scores 1-5 with NTILE (recency measured from the last purchase date in the data, not today's date).
DROP TABLE IF EXISTS mart.customer_rfm CASCADE;
CREATE TABLE mart.customer_rfm AS
WITH base AS (
    SELECT customer_unique_id,
           ((SELECT max(order_purchase_timestamp) FROM mart.fct_orders)::date - max(order_purchase_timestamp)::date)
                                                AS recency_days,
           count(*)                             AS frequency,
           sum(order_value)                     AS monetary
    FROM mart.fct_orders
    WHERE is_revenue_order AND has_items
    GROUP BY customer_unique_id
), scored AS (
    SELECT b.*,
           ntile(5) OVER (ORDER BY recency_days DESC)            AS recency_score,
           ntile(5) OVER (ORDER BY frequency, monetary)          AS frequency_score,
           ntile(5) OVER (ORDER BY monetary)                     AS monetary_score
    FROM base b
)
SELECT customer_unique_id,
       recency_days,
       frequency,
       monetary,
       recency_score,
       frequency_score,
       monetary_score,
       CASE
           WHEN recency_score >= 4 AND frequency > 1 AND monetary_score >= 4 THEN 'champion'
           WHEN frequency > 1                                                THEN 'repeat'
           WHEN recency_score >= 4 AND monetary_score >= 4                   THEN 'new_high_value'
           WHEN recency_score >= 4                                           THEN 'new'
           WHEN monetary_score >= 4                                          THEN 'lapsed_high_value'
           ELSE 'lapsed'
       END AS segment
FROM scored;
ALTER TABLE mart.customer_rfm ADD PRIMARY KEY (customer_unique_id);
