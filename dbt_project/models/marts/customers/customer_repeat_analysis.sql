-- Purchasing customers grouped by how many valid orders they placed (1, 2, 3, 4+).
with profiles as (
    select * from {{ ref('customer_profiles') }}
    where is_purchasing_customer
)

select
    purchase_frequency_band,
    min(valid_orders)                                                                  as band_order,
    bool_and(is_repeat_customer)                                                       as is_repeat_band,
    count(*)                                                                           as customers,
    round(100.0 * count(*) / sum(count(*)) over (), 2)                                 as pct_of_customers,
    sum(valid_orders)                                                                  as valid_orders,
    sum(gross_revenue)                                                                 as gross_revenue,
    round(100.0 * sum(gross_revenue) / sum(sum(gross_revenue)) over (), 2)             as pct_of_revenue,
    round(avg(gross_revenue), 2)                                                       as avg_revenue_per_customer,
    round(sum(gross_revenue) / sum(valid_orders), 2)                                   as avg_order_value,
    round(avg(distinct_categories), 2)                                                 as avg_distinct_categories,
    round(avg(days_to_second_purchase), 1)                                             as avg_days_to_second_purchase,
    percentile_cont(0.5) within group (order by days_to_second_purchase)               as median_days_to_second_purchase,
    round(avg(avg_review_score), 2)                                                    as avg_review_score
from profiles
group by purchase_frequency_band
