-- Headline sales KPIs in one row. Every value comes from order-grain stg_orders, so nothing is double counted.
with orders as (
    select * from {{ ref('stg_orders') }}
)

select
    'all_time'::text                                                          as kpi_scope,
    min(purchase_date)                                                        as first_purchase_date,
    max(purchase_date)                                                        as last_purchase_date,

    count(*)                                                                  as total_orders,
    count(*) filter (where is_valid_sale)                                     as valid_orders,
    count(*) filter (where not is_valid_sale)                                 as excluded_orders,
    count(*) filter (where order_status = 'canceled')                         as canceled_orders,
    count(*) filter (where order_status = 'unavailable')                      as unavailable_orders,
    count(*) filter (where order_status = 'delivered')                        as delivered_orders,

    sum(gross_order_value) filter (where is_valid_sale)                       as gross_revenue,
    sum(product_value)     filter (where is_valid_sale)                       as product_revenue,
    sum(freight_value)     filter (where is_valid_sale)                       as freight_revenue,
    sum(gross_order_value) filter (where is_delivered)                        as delivered_revenue,
    sum(gross_order_value) filter (where not is_revenue_order)                as excluded_order_value,
    sum(payment_total)     filter (where is_valid_sale)                       as payments_collected,

    round(sum(gross_order_value) filter (where is_valid_sale)
          / nullif(count(*) filter (where is_valid_sale), 0), 2)              as average_order_value,
    round(sum(item_count) filter (where is_valid_sale)::numeric
          / nullif(count(*) filter (where is_valid_sale), 0), 3)              as avg_items_per_order,
    round(100.0 * count(*) filter (where not is_revenue_order) / count(*), 2) as canceled_or_unavailable_pct,
    count(distinct customer_unique_id) filter (where is_valid_sale)           as purchasing_customers
from orders
