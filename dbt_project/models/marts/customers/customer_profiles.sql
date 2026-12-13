-- One row per real customer (customer_unique_id) with purchasing behaviour. Base model for the customer KPIs:
-- repeat / purchasing status is defined once here and reused by the other customer models.
with orders as (
    select * from {{ ref('stg_orders') }}
),

all_orders as (
    select customer_unique_id,
           count(*)                                          as total_orders,
           count(*) filter (where not is_revenue_order)      as canceled_or_unavailable_orders
    from orders
    group by customer_unique_id
),

valid as (
    select o.*,
           row_number() over (partition by customer_unique_id order by purchased_at, order_id) as purchase_number
    from orders o
    where is_valid_sale
),

valid_summary as (
    select customer_unique_id,
           count(*)                                                    as valid_orders,
           sum(gross_order_value)                                      as gross_revenue,
           sum(product_value)                                          as product_revenue,
           sum(item_count)                                             as items_bought,
           min(purchased_at)                                           as first_purchase_at,
           max(purchased_at)                                           as last_purchase_at,
           min(purchased_at) filter (where purchase_number = 2)        as second_purchase_at,
           round(avg(avg_review_score), 2)                             as avg_review_score,
           mode() within group (order by primary_payment_type)         as preferred_payment_type
    from valid
    group by customer_unique_id
),

categories as (
    select customer_unique_id, count(distinct category) as distinct_categories
    from {{ ref('stg_order_items') }}
    where is_revenue_order
    group by customer_unique_id
)

select
    c.customer_unique_id,
    c.customer_state                                                    as home_state,
    c.customer_city                                                     as home_city,
    a.total_orders,
    a.canceled_or_unavailable_orders,
    coalesce(v.valid_orders, 0)                                         as valid_orders,
    coalesce(v.items_bought, 0)                                         as items_bought,
    coalesce(v.gross_revenue, 0)                                        as gross_revenue,
    coalesce(v.product_revenue, 0)                                      as product_revenue,
    round(v.gross_revenue / nullif(v.valid_orders, 0), 2)               as avg_order_value,
    v.first_purchase_at,
    v.last_purchase_at,
    v.second_purchase_at::date - v.first_purchase_at::date              as days_to_second_purchase,
    v.last_purchase_at::date - v.first_purchase_at::date                as customer_lifespan_days,
    coalesce(k.distinct_categories, 0)                                  as distinct_categories,
    v.preferred_payment_type,
    v.avg_review_score,
    coalesce(v.valid_orders, 0) >= 1                                    as is_purchasing_customer,
    coalesce(v.valid_orders, 0) >= 2                                    as is_repeat_customer,
    case coalesce(v.valid_orders, 0)
        when 0 then '0 orders'
        when 1 then '1 order'
        when 2 then '2 orders'
        when 3 then '3 orders'
        else '4+ orders'
    end                                                                 as purchase_frequency_band
from {{ ref('stg_customers') }} c
join all_orders a           using (customer_unique_id)
left join valid_summary v   using (customer_unique_id)
left join categories k      using (customer_unique_id)
