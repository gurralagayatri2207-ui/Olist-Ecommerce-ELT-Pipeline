-- Headline delivery KPIs in one row. Duration and lateness are measured on delivered orders only
-- (status 'delivered' with a customer delivery date); see docs: kpi_delivered_order.
with orders as (
    select * from {{ ref('stg_orders') }}
),

delivered as (
    select * from orders where is_delivered
)

select
    'all_time'::text                                                                     as kpi_scope,
    count(*)                                                                             as delivered_orders,
    (select count(*) from orders where is_valid_sale and not is_delivered)               as valid_orders_not_delivered,
    round(avg(delivery_days), 2)                                                         as avg_delivery_days,
    round((percentile_cont(0.5) within group (order by delivery_days))::numeric, 2)      as median_delivery_days,
    round((percentile_cont(0.9) within group (order by delivery_days))::numeric, 2)      as p90_delivery_days,
    round(avg(estimated_delivery_days), 2)                                               as avg_estimated_delivery_days,
    round(avg(days_vs_estimate), 2)                                                      as avg_days_vs_estimate,
    count(*) filter (where is_delivered_late)                                            as late_orders,
    round(100.0 * count(*) filter (where is_delivered_late) / count(*), 2)               as late_delivery_pct,
    round(100.0 * count(*) filter (where days_vs_estimate = 0) / count(*), 2)            as on_estimated_day_pct,
    round(100.0 * count(*) filter (where days_vs_estimate < 0) / count(*), 2)            as early_delivery_pct,
    round(avg(freight_value), 2)                                                         as avg_freight_per_order,
    round(100.0 * sum(freight_value) / nullif(sum(product_value), 0), 2)                 as freight_pct_of_product_value,
    round(avg(avg_review_score) filter (where not is_delivered_late), 2)                 as avg_review_score_on_time,
    round(avg(avg_review_score) filter (where is_delivered_late), 2)                     as avg_review_score_late
from delivered
