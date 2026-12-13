-- Review score distribution per category over DISTINCT (category, order) pairs of valid orders.
-- The 1-5 distribution uses each order's latest review score (an integer); avg_review_score uses the order's
-- average score, consistent with the warehouse marts. 547 orders carry more than one review.
with category_orders as (
    select distinct category, order_id
    from {{ ref('stg_order_items') }}
    where is_revenue_order
),

reviewed as (
    select co.category, o.avg_review_score, o.latest_review_score
    from category_orders co
    join {{ ref('stg_orders') }} o using (order_id)
    where o.latest_review_score is not null
)

select
    category,
    count(*)                                                                          as reviewed_orders,
    round(avg(avg_review_score), 2)                                                   as avg_review_score,
    round(100.0 * count(*) filter (where latest_review_score = 5) / count(*), 2)      as score_5_pct,
    round(100.0 * count(*) filter (where latest_review_score = 4) / count(*), 2)      as score_4_pct,
    round(100.0 * count(*) filter (where latest_review_score = 3) / count(*), 2)      as score_3_pct,
    round(100.0 * count(*) filter (where latest_review_score = 2) / count(*), 2)      as score_2_pct,
    round(100.0 * count(*) filter (where latest_review_score = 1) / count(*), 2)      as score_1_pct,
    round(100.0 * count(*) filter (where latest_review_score >= 4) / count(*), 2)     as positive_review_pct,
    round(100.0 * count(*) filter (where latest_review_score <= 2) / count(*), 2)     as negative_review_pct,
    count(*) < 30                                                                     as is_small_sample,
    rank() over (order by avg(avg_review_score) desc)                                 as review_score_rank
from reviewed
group by category
