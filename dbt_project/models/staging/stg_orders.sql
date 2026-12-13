-- One row per order (all statuses). Reuses mart.fct_orders, whose item/payment/review measures were already
-- aggregated to order grain in the warehouse, so joining this model to anything at order grain cannot fan out.
with orders as (
    select * from {{ source('warehouse_mart', 'fct_orders') }}
)

select
    order_id,
    customer_id,
    customer_unique_id,
    customer_state,
    customer_city,
    order_status,

    -- Revenue rules (see docs: kpi_valid_order)
    is_revenue_order,
    has_items,
    (is_revenue_order and has_items)                                        as is_valid_sale,
    (order_status = 'delivered' and order_delivered_customer_date is not null) as is_delivered,

    -- Purchase time attributes
    order_purchase_timestamp                                                as purchased_at,
    purchase_date,
    date_trunc('month', order_purchase_timestamp)::date                     as purchase_month,
    extract(isodow from order_purchase_timestamp)::integer                  as purchase_iso_day_of_week,
    trim(to_char(order_purchase_timestamp, 'Day'))                          as purchase_day_name,
    extract(hour from order_purchase_timestamp)::integer                    as purchase_hour,

    -- Fulfilment timestamps
    order_approved_at                                                       as approved_at,
    order_delivered_carrier_date                                            as delivered_to_carrier_at,
    order_delivered_customer_date                                           as delivered_to_customer_at,
    order_estimated_delivery_date                                           as estimated_delivery_at,

    -- Order value (item price + freight, from order items)
    item_count,
    distinct_sellers,
    items_value                                                             as product_value,
    freight_value,
    order_value                                                             as gross_order_value,

    -- Payments and reviews (already one row per order)
    payment_total,
    payment_count,
    primary_payment_type,
    max_installments,
    avg_review_score,
    latest_review_score,
    review_count,

    -- Delivery measures
    delivery_days,
    estimated_delivery_days,
    case when order_delivered_customer_date is not null
         then order_delivered_customer_date::date - order_estimated_delivery_date::date
    end                                                                     as days_vs_estimate,
    is_delivered_late
from orders
