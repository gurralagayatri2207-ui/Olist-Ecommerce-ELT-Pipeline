-- Customers, orders and revenue by Brazilian state, using the delivery state of each valid order.
-- A customer who ordered to two states is counted in both, so customers summed over states can exceed the
-- total (37 customers in this dataset); orders and revenue sum exactly to the totals.
with valid as (
    select o.customer_state, o.customer_unique_id, o.gross_order_value, o.avg_review_score, p.is_repeat_customer
    from {{ ref('stg_orders') }} o
    join {{ ref('customer_profiles') }} p using (customer_unique_id)
    where o.is_valid_sale
)

select
    customer_state,
    count(distinct customer_unique_id)                                                      as customers,
    count(distinct customer_unique_id) filter (where is_repeat_customer)                    as repeat_customers,
    count(*)                                                                                as valid_orders,
    sum(gross_order_value)                                                                  as gross_revenue,
    round(100.0 * count(*) / sum(count(*)) over (), 2)                                      as pct_of_orders,
    round(100.0 * sum(gross_order_value) / sum(sum(gross_order_value)) over (), 2)          as pct_of_revenue,
    round(sum(gross_order_value) / count(*), 2)                                             as average_order_value,
    round(sum(gross_order_value) / count(distinct customer_unique_id), 2)                   as revenue_per_customer,
    round(100.0 * count(distinct customer_unique_id) filter (where is_repeat_customer)
          / count(distinct customer_unique_id), 2)                                          as repeat_customer_rate_pct,
    round(avg(avg_review_score), 2)                                                         as avg_review_score,
    rank() over (order by sum(gross_order_value) desc)                                      as revenue_rank
from valid
group by customer_state
