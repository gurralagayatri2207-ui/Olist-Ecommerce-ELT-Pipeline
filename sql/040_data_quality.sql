-- DATA QUALITY: each "-- check: name | severity | description" block is one SELECT returning the number of failing
-- rows. severity "error" = the build is rolled back and the previous marts stay in place; "warn" = a known
-- characteristic of the Olist data that is recorded in audit.dq_results but does not stop the pipeline.
-- Results are stored per run in audit.dq_results (see src/transformation/runner.py).

-- ===== Reconciliation (error) =====

-- check: staging_customers_match_raw | error | staging.customers row count equals the committed source row count
SELECT abs((SELECT count(*) FROM staging.customers)
         - (SELECT source_rows FROM staging.source_versions WHERE source_file = 'olist_customers_dataset.csv'));

-- check: staging_orders_match_raw | error | staging.orders row count equals the committed source row count
SELECT abs((SELECT count(*) FROM staging.orders)
         - (SELECT source_rows FROM staging.source_versions WHERE source_file = 'olist_orders_dataset.csv'));

-- check: staging_order_items_match_raw | error | staging.order_items row count equals the committed source row count
SELECT abs((SELECT count(*) FROM staging.order_items)
         - (SELECT source_rows FROM staging.source_versions WHERE source_file = 'olist_order_items_dataset.csv'));

-- check: staging_order_payments_match_raw | error | staging.order_payments row count equals the source row count
SELECT abs((SELECT count(*) FROM staging.order_payments)
         - (SELECT source_rows FROM staging.source_versions WHERE source_file = 'olist_order_payments_dataset.csv'));

-- check: staging_order_reviews_match_raw | error | staging.order_reviews row count equals the source row count
SELECT abs((SELECT count(*) FROM staging.order_reviews)
         - (SELECT source_rows FROM staging.source_versions WHERE source_file = 'olist_order_reviews_dataset.csv'));

-- check: staging_products_match_raw | error | staging.products row count equals the committed source row count
SELECT abs((SELECT count(*) FROM staging.products)
         - (SELECT source_rows FROM staging.source_versions WHERE source_file = 'olist_products_dataset.csv'));

-- check: staging_sellers_match_raw | error | staging.sellers row count equals the committed source row count
SELECT abs((SELECT count(*) FROM staging.sellers)
         - (SELECT source_rows FROM staging.source_versions WHERE source_file = 'olist_sellers_dataset.csv'));

-- check: staging_geolocation_match_raw | error | staging.geolocation keeps every source observation
SELECT abs((SELECT count(*) FROM staging.geolocation)
         - (SELECT source_rows FROM staging.source_versions WHERE source_file = 'olist_geolocation_dataset.csv'));

-- check: staging_category_translation_match_raw | error | staging.category_translation equals the source row count
SELECT abs((SELECT count(*) FROM staging.category_translation)
         - (SELECT source_rows FROM staging.source_versions WHERE source_file = 'product_category_name_translation.csv'));

-- check: fct_orders_complete | error | every staged order appears exactly once in mart.fct_orders
SELECT abs((SELECT count(*) FROM mart.fct_orders) - (SELECT count(*) FROM staging.orders));

-- check: fct_order_items_complete | error | every staged order item appears in mart.fct_order_items
SELECT abs((SELECT count(*) FROM mart.fct_order_items) - (SELECT count(*) FROM staging.order_items));

-- check: fct_order_value_reconciles | error | total item price + freight in the fact equals the staged items
SELECT CASE WHEN (SELECT coalesce(sum(order_value), 0) FROM mart.fct_orders)
              = (SELECT coalesce(sum(price + freight_value), 0) FROM staging.order_items) THEN 0 ELSE 1 END;

-- check: dim_customers_cover_orders | error | every order's customer_unique_id exists in mart.dim_customers
SELECT count(*) FROM mart.fct_orders f
WHERE NOT EXISTS (SELECT 1 FROM mart.dim_customers d WHERE d.customer_unique_id = f.customer_unique_id);

-- check: monthly_revenue_reconciles | error | agg_monthly_sales revenue equals revenue orders in fct_orders
SELECT CASE WHEN (SELECT coalesce(sum(revenue), 0) FROM mart.agg_monthly_sales)
              = (SELECT coalesce(sum(order_value), 0) FROM mart.fct_orders WHERE is_revenue_order AND has_items)
            THEN 0 ELSE 1 END;

-- ===== Referential integrity (error) =====

-- check: orders_reference_customers | error | orders.customer_id exists in customers
SELECT count(*) FROM staging.orders o
WHERE NOT EXISTS (SELECT 1 FROM staging.customers c WHERE c.customer_id = o.customer_id);

-- check: order_items_reference_orders | error | order_items.order_id exists in orders
SELECT count(*) FROM staging.order_items i
WHERE NOT EXISTS (SELECT 1 FROM staging.orders o WHERE o.order_id = i.order_id);

-- check: order_items_reference_products | error | order_items.product_id exists in products
SELECT count(*) FROM staging.order_items i
WHERE NOT EXISTS (SELECT 1 FROM staging.products p WHERE p.product_id = i.product_id);

-- check: order_items_reference_sellers | error | order_items.seller_id exists in sellers
SELECT count(*) FROM staging.order_items i
WHERE NOT EXISTS (SELECT 1 FROM staging.sellers s WHERE s.seller_id = i.seller_id);

-- check: order_payments_reference_orders | error | order_payments.order_id exists in orders
SELECT count(*) FROM staging.order_payments p
WHERE NOT EXISTS (SELECT 1 FROM staging.orders o WHERE o.order_id = p.order_id);

-- check: order_reviews_reference_orders | error | order_reviews.order_id exists in orders
SELECT count(*) FROM staging.order_reviews r
WHERE NOT EXISTS (SELECT 1 FROM staging.orders o WHERE o.order_id = r.order_id);

-- ===== Domain rules (error) =====

-- check: money_not_negative | error | prices, freight and payment values are >= 0
SELECT (SELECT count(*) FROM staging.order_items WHERE price < 0 OR freight_value < 0)
     + (SELECT count(*) FROM staging.order_payments WHERE payment_value < 0);

-- check: review_score_in_range | error | review scores are between 1 and 5
SELECT count(*) FROM staging.order_reviews WHERE review_score NOT BETWEEN 1 AND 5;

-- check: known_order_status | error | order_status is one of the eight documented Olist statuses
SELECT count(*) FROM staging.orders
WHERE order_status NOT IN ('created', 'approved', 'invoiced', 'processing', 'shipped', 'delivered', 'canceled',
                           'unavailable');

-- check: delivered_not_before_purchase | error | no order is delivered to the customer before it was purchased
SELECT count(*) FROM staging.orders WHERE order_delivered_customer_date < order_purchase_timestamp;

-- check: zip_prefix_format | error | ZIP prefixes are five digits (leading zeros preserved)
SELECT (SELECT count(*) FROM staging.customers WHERE customer_zip_code_prefix !~ '^[0-9]{5}$')
     + (SELECT count(*) FROM staging.sellers WHERE seller_zip_code_prefix !~ '^[0-9]{5}$');

-- ===== Known Olist characteristics (warn) =====

-- check: orders_without_items | warn | orders with no order items (mostly canceled/unavailable); kept with value 0
SELECT count(*) FROM mart.fct_orders WHERE NOT has_items;

-- check: orders_without_payments | warn | orders with no payment rows
SELECT count(*) FROM mart.fct_orders WHERE payment_count = 0;

-- check: payment_vs_items_mismatch | warn | orders whose payments differ from items + freight by more than 1.00
SELECT count(*) FROM mart.fct_orders WHERE has_items AND payment_mismatch;

-- check: delivered_without_delivery_date | warn | status delivered but no customer delivery timestamp
SELECT count(*) FROM staging.orders WHERE order_status = 'delivered' AND order_delivered_customer_date IS NULL;

-- check: carrier_before_approval | warn | handed to the carrier before payment approval (source timestamp quirk)
SELECT count(*) FROM staging.orders WHERE order_delivered_carrier_date < order_approved_at;

-- check: orders_with_multiple_reviews | warn | orders with more than one review (summarised in intermediate)
SELECT count(*) FROM intermediate.order_reviews_summary WHERE review_count > 1;

-- check: products_without_category | warn | products with a blank category (category = 'unknown' in the mart)
SELECT count(*) FROM staging.products WHERE product_category_name IS NULL;

-- check: products_in_untranslated_categories | warn | products whose category is missing from the translation file
SELECT count(*) FROM mart.dim_products WHERE product_category_name IS NOT NULL AND NOT is_translated;

-- check: zero_value_payments | warn | payment rows with value 0 (vouchers)
SELECT count(*) FROM staging.order_payments WHERE payment_value = 0;

-- check: geolocation_outside_brazil | warn | geolocation points outside Brazil, excluded from ZIP averages
SELECT count(*) FROM staging.geolocation WHERE NOT within_brazil;

-- check: customer_zip_without_geolocation | warn | customers whose ZIP prefix has no geolocation point
SELECT count(*) FROM mart.dim_customers WHERE customer_latitude IS NULL;

-- check: seller_zip_without_geolocation | warn | sellers whose ZIP prefix has no geolocation point
SELECT count(*) FROM mart.dim_sellers WHERE seller_latitude IS NULL;
