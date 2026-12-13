-- Order pipeline by status, over ALL orders. Shows how much order value is excluded from revenue
-- (canceled / unavailable) and how many orders are still in flight.
with orders as (
    select * from {{ ref('stg_orders') }}
)

select
    order_status,
    bool_and(is_revenue_order)                                                  as counts_toward_revenue,
    count(*)                                                                    as orders,
    round(100.0 * count(*) / sum(count(*)) over (), 2)                          as pct_of_orders,
    count(*) filter (where has_items)                                           as orders_with_items,
    count(*) filter (where is_valid_sale)                                       as valid_orders,
    sum(gross_order_value)                                                      as gross_order_value,
    coalesce(sum(gross_order_value) filter (where is_valid_sale), 0)            as recognised_revenue,
    sum(payment_total)                                                          as payments_value,
    round(sum(gross_order_value) / nullif(count(*) filter (where has_items), 0), 2) as avg_order_value,
    min(purchase_date)                                                          as first_purchase_date,
    max(purchase_date)                                                          as last_purchase_date
from orders
group by order_status
