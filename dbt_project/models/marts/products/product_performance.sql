-- One row per product sold at least once in a valid order: sales, revenue, review score and rankings.
-- Reviews are averaged over DISTINCT (product, order) pairs, not items, so quantity does not weight them.
with items as (
    select * from {{ ref('stg_order_items') }} where is_revenue_order
),

sales as (
    select product_id,
           count(*)                         as items_sold,
           count(distinct order_id)         as orders,
           count(distinct seller_id)        as distinct_sellers,
           sum(price)                       as product_revenue,
           sum(freight_value)               as freight_revenue,
           sum(item_total)                  as gross_revenue,
           round(avg(price), 2)             as avg_price,
           min(price)                       as min_price,
           max(price)                       as max_price,
           min(purchase_date)               as first_sale_date,
           max(purchase_date)               as last_sale_date
    from items
    group by product_id
),

reviews as (
    select po.product_id,
           count(o.avg_review_score)                as reviewed_orders,
           round(avg(o.avg_review_score), 2)        as avg_review_score
    from (select distinct product_id, order_id from items) po
    join {{ ref('stg_orders') }} o using (order_id)
    group by po.product_id
)

select
    s.product_id,
    p.category,
    p.weight_band,
    s.items_sold,
    s.orders,
    s.distinct_sellers,
    s.product_revenue,
    s.freight_revenue,
    s.gross_revenue,
    s.avg_price,
    s.min_price,
    s.max_price,
    s.first_sale_date,
    s.last_sale_date,
    r.reviewed_orders,
    r.avg_review_score,
    round(100.0 * s.gross_revenue / sum(s.gross_revenue) over (partition by p.category), 2) as pct_of_category_revenue,
    rank() over (order by s.gross_revenue desc)                                             as revenue_rank,
    rank() over (partition by p.category order by s.gross_revenue desc)                     as revenue_rank_in_category,
    rank() over (partition by p.category order by s.items_sold desc)                        as items_sold_rank_in_category
from sales s
join {{ ref('stg_products') }} p using (product_id)
left join reviews r using (product_id)
