-- Delivery performance by customer (destination) state, delivered orders only.
with delivered as (
    select * from {{ ref('stg_orders') }} where is_delivered
)

select
    customer_state,
    count(*)                                                                            as delivered_orders,
    round(avg(delivery_days), 2)                                                        as avg_delivery_days,
    round((percentile_cont(0.5) within group (order by delivery_days))::numeric, 2)     as median_delivery_days,
    round(avg(estimated_delivery_days), 2)                                              as avg_estimated_delivery_days,
    round(avg(days_vs_estimate), 2)                                                     as avg_days_vs_estimate,
    count(*) filter (where is_delivered_late)                                           as late_orders,
    round(100.0 * count(*) filter (where is_delivered_late) / count(*), 2)              as late_delivery_pct,
    round(avg(freight_value), 2)                                                        as avg_freight_per_order,
    round(100.0 * sum(freight_value) / nullif(sum(product_value), 0), 2)                as freight_pct_of_product_value,
    round(avg(avg_review_score), 2)                                                     as avg_review_score,
    rank() over (order by avg(delivery_days))                                           as fastest_delivery_rank,
    rank() over (order by count(*) filter (where is_delivered_late)::numeric / count(*)) as lowest_late_rate_rank
from delivered
group by customer_state
