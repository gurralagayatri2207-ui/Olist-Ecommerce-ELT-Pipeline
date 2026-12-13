-- Top-selling categories and revenue by category (items of valid orders).
-- Sales are summed at item grain (each item belongs to exactly one category, so category revenue sums to the
-- total). Reviews belong to orders, so they are averaged over DISTINCT (category, order) pairs: an order with
-- three items of one category counts its review once.
with items as (
    select * from {{ ref('stg_order_items') }} where is_revenue_order
),

sales as (
    select category,
           count(*)                         as items_sold,
           count(distinct order_id)         as orders,
           count(distinct product_id)       as distinct_products,
           count(distinct seller_id)        as distinct_sellers,
           sum(price)                       as product_revenue,
           sum(freight_value)               as freight_revenue,
           sum(item_total)                  as gross_revenue,
           round(avg(price), 2)             as avg_item_price
    from items
    group by category
),

category_orders as (
    select distinct category, order_id from items
),

reviews as (
    select co.category,
           count(o.avg_review_score)                    as reviewed_orders,
           round(avg(o.avg_review_score), 2)            as avg_review_score
    from category_orders co
    join {{ ref('stg_orders') }} o using (order_id)
    group by co.category
)

select
    s.category,
    s.items_sold,
    s.orders,
    s.distinct_products,
    s.distinct_sellers,
    s.product_revenue,
    s.freight_revenue,
    s.gross_revenue,
    s.avg_item_price,
    round(s.items_sold::numeric / s.orders, 3)                                  as avg_items_per_order,
    round(100.0 * s.gross_revenue / sum(s.gross_revenue) over (), 2)            as pct_of_revenue,
    round(100.0 * s.items_sold / sum(s.items_sold) over (), 2)                  as pct_of_items_sold,
    rank() over (order by s.gross_revenue desc)                                 as revenue_rank,
    rank() over (order by s.items_sold desc)                                    as items_sold_rank,
    r.reviewed_orders,
    r.avg_review_score
from sales s
left join reviews r using (category)
