with expected as (
    select date_trunc('month', p.first_purchase_at)::date as cohort_month,
           o.purchase_month as activity_month, count(distinct o.customer_unique_id) as buyers
    from {{ ref('customer_profiles') }} p
    join {{ ref('stg_orders') }} o using (customer_unique_id)
    where o.is_valid_sale
    group by 1, 2
)
select *
from {{ ref('customer_retention') }} r
full join expected e using (cohort_month, activity_month)
where r.active_customers is distinct from coalesce(e.buyers, 0)
   or (r.months_since_first = 0 and r.retention_pct <> 100)
   or r.retention_pct is distinct from round(100.0 * r.active_customers / nullif(r.cohort_size, 0), 2)
