-- One row per order item. Reuses mart.fct_order_items (category, states and revenue flag already resolved).
select
    order_id || '-' || order_item_id      as order_item_key,
    order_id,
    order_item_id,
    product_id,
    seller_id,
    customer_unique_id,
    order_status,
    is_revenue_order,
    purchase_date,
    category,
    customer_state,
    seller_state,
    is_same_state,
    shipping_limit_date                   as shipping_limit_at,
    price,
    freight_value,
    item_total
from {{ source('warehouse_mart', 'fct_order_items') }}
