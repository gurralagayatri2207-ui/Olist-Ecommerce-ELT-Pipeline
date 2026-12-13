-- Category-wise order analysis over ALL orders that contain the category (any status): how often orders in a
-- category are canceled, delivered late or mixed with other categories. Orders without items (mostly
-- 'unavailable') have no category and cannot appear here.
with category_orders as (
    select category, order_id, count(*) as category_items
    from {{ ref('stg_order_items') }}
    group by category, order_id
),

order_categories as (
    select order_id, count(*) as categories_in_order
    from category_orders
    group by order_id
),

joined as (
    select co.category, co.category_items, oc.categories_in_order, o.*
    from category_orders co
    join order_categories oc using (order_id)
    join {{ ref('stg_orders') }} o using (order_id)
)

select
    category,
    count(*)                                                                         as total_orders,
    count(*) filter (where is_valid_sale)                                            as valid_orders,
    count(*) filter (where is_delivered)                                             as delivered_orders,
    count(*) filter (where order_status = 'canceled')                                as canceled_orders,
    count(*) filter (where order_status = 'unavailable')                             as unavailable_orders,
    round(100.0 * count(*) filter (where not is_revenue_order) / count(*), 2)        as cancellation_rate_pct,
    count(*) filter (where categories_in_order = 1)                                  as single_category_orders,
    round(100.0 * count(*) filter (where categories_in_order = 1) / count(*), 2)     as single_category_order_pct,
    round(avg(category_items), 3)                                                    as avg_category_items_per_order,
    round(avg(gross_order_value) filter (where is_valid_sale), 2)                    as avg_basket_value,
    round(100.0 * count(*) filter (where is_delivered_late)
          / nullif(count(*) filter (where is_delivered), 0), 2)                      as late_delivery_pct
from joined
group by category
