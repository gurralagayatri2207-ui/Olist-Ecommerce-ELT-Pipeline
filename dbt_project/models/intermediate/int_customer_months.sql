with activity as (
    select distinct customer_unique_id, purchase_month
    from {{ ref('stg_orders') }}
    where is_valid_sale
)
select customer_unique_id || ':' || to_char(purchase_month, 'YYYY-MM') as activity_key,
       customer_unique_id, purchase_month,
       min(purchase_month) over (partition by customer_unique_id) as cohort_month
from activity
