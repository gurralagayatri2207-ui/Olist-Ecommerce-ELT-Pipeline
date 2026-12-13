-- Run only against the five synthetic orders after two loads.
DO $$
BEGIN
    IF (SELECT count(*) FROM raw.olist_ingested_files) <> 9
       OR (SELECT count(*) FROM raw.orders) <> 5
       OR NOT EXISTS (SELECT FROM audit.pipeline_runs WHERE status = 'verified')
       OR (SELECT sum(payment_value) FROM mart.agg_payment_mix) IS DISTINCT FROM 48
       OR (SELECT sum(revenue) FROM mart.agg_seller_performance) IS DISTINCT FROM 48
       OR (SELECT avg_review_score FROM mart.agg_category_performance) IS DISTINCT FROM 2.33
       OR (SELECT latitude FROM intermediate.zip_geolocation) IS DISTINCT FROM -21
       OR (SELECT late_orders FROM analytics.delivery_kpi_summary) IS DISTINCT FROM 1
       OR (SELECT average_order_value FROM analytics.sales_kpi_summary) IS DISTINCT FROM 16
       OR (SELECT array_agg(retention_pct ORDER BY months_since_first) FROM analytics.customer_retention)
          IS DISTINCT FROM ARRAY[100,0,50]::numeric[] THEN
        RAISE EXCEPTION 'Unexpected replay, grain or KPI result';
    END IF;
END $$;
