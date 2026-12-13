-- Monthly revenue trend on a gap-free calendar of months: a month with no valid orders appears with zeros,
-- so month-over-month growth always compares consecutive calendar months.
with orders as (
    select * from {{ ref('stg_orders') }}
),

months as (
    select generate_series(min(purchase_month), max(purchase_month), interval '1 month')::date as revenue_month
    from orders
),

all_orders as (
    select purchase_month,
           count(*)                                                  as total_orders,
           count(*) filter (where not is_revenue_order)              as canceled_or_unavailable_orders
    from orders
    group by purchase_month
),

valid as (
    select purchase_month,
           count(*)                                                  as valid_orders,
           count(distinct customer_unique_id)                        as purchasing_customers,
           sum(item_count)                                           as items_sold,
           sum(product_value)                                        as product_revenue,
           sum(freight_value)                                        as freight_revenue,
           sum(gross_order_value)                                    as gross_revenue
    from orders
    where is_valid_sale
    group by purchase_month
),

monthly as (
    select m.revenue_month,
           coalesce(a.total_orders, 0)                               as total_orders,
           coalesce(a.canceled_or_unavailable_orders, 0)             as canceled_or_unavailable_orders,
           coalesce(v.valid_orders, 0)                               as valid_orders,
           coalesce(v.purchasing_customers, 0)                       as purchasing_customers,
           coalesce(v.items_sold, 0)                                 as items_sold,
           coalesce(v.product_revenue, 0)                            as product_revenue,
           coalesce(v.freight_revenue, 0)                            as freight_revenue,
           coalesce(v.gross_revenue, 0)                              as gross_revenue
    from months m
    left join all_orders a on a.purchase_month = m.revenue_month
    left join valid v      on v.purchase_month = m.revenue_month
)

select
    revenue_month,
    to_char(revenue_month, 'YYYY-MM')                                                    as year_month,
    total_orders,
    canceled_or_unavailable_orders,
    valid_orders,
    purchasing_customers,
    items_sold,
    product_revenue,
    freight_revenue,
    gross_revenue,
    round(gross_revenue / nullif(valid_orders, 0), 2)                                    as average_order_value,
    -- Growth is only meaningful between two normal-volume months; next to a near-empty month it is noise
    -- (e.g. +697,878% from December 2016's single order), so it is left null there.
    case when valid_orders >= {{ var('low_volume_month_orders') }}
          and lag(valid_orders) over w >= {{ var('low_volume_month_orders') }}
         then round(100.0 * (gross_revenue - lag(gross_revenue) over w) / lag(gross_revenue) over w, 2)
    end                                                                                  as revenue_mom_pct,
    round(avg(gross_revenue) over (order by revenue_month rows between 2 preceding and current row), 2)
                                                                                         as rolling_3m_avg_revenue,
    sum(gross_revenue) over (order by revenue_month rows unbounded preceding)            as cumulative_revenue,
    valid_orders < {{ var('low_volume_month_orders') }}                                  as is_low_volume_month
from monthly
window w as (order by revenue_month)
