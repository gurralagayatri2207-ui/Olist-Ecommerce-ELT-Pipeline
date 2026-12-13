-- Headline customer KPIs in one row (from customer_profiles: one row per customer, so no double counting).
with profiles as (
    select * from {{ ref('customer_profiles') }}
)

select
    'all_time'::text                                                                     as kpi_scope,
    count(*)                                                                             as total_unique_customers,
    count(*) filter (where is_purchasing_customer)                                       as purchasing_customers,
    count(*) filter (where not is_purchasing_customer)                                   as non_purchasing_customers,
    count(*) filter (where is_repeat_customer)                                           as repeat_customers,
    round(100.0 * count(*) filter (where is_repeat_customer)
          / nullif(count(*) filter (where is_purchasing_customer), 0), 2)                as repeat_customer_rate_pct,
    round(avg(valid_orders) filter (where is_purchasing_customer), 4)                    as avg_orders_per_customer,
    round(avg(gross_revenue) filter (where is_purchasing_customer), 2)                   as avg_revenue_per_customer,
    round(100.0 * sum(gross_revenue) filter (where is_repeat_customer)
          / nullif(sum(gross_revenue), 0), 2)                                            as repeat_customer_revenue_pct,
    round(avg(days_to_second_purchase), 1)                                               as avg_days_to_second_purchase,
    percentile_cont(0.5) within group (order by days_to_second_purchase)
        filter (where is_repeat_customer)                                                as median_days_to_second_purchase,
    count(distinct home_state)                                                           as states_with_customers
from profiles
