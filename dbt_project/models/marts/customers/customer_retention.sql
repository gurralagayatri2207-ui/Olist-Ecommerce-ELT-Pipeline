with counts as (
    select cohort_month, purchase_month, count(*) as buyers
    from {{ ref('int_customer_months') }}
    group by cohort_month, purchase_month
), calendar as (
    select cohort_month, buyers as cohort_size, m::date as activity_month
    from counts
    cross join lateral generate_series(cohort_month::timestamp,
        (select max(purchase_month)::timestamp from counts), interval '1 month') as months(m)
    where purchase_month = cohort_month
)
select to_char(cohort_month, 'YYYY-MM') || ':' || to_char(activity_month, 'YYYY-MM') as cohort_key,
       cohort_month, activity_month,
       (extract(year from activity_month) - extract(year from cohort_month))::int * 12
       + extract(month from activity_month)::int - extract(month from cohort_month)::int as months_since_first,
       cohort_size, coalesce(buyers, 0) as active_customers,
       round(100.0 * coalesce(buyers, 0) / cohort_size, 2) as retention_pct
from calendar left join (select cohort_month, purchase_month as activity_month, buyers from counts) c
using (cohort_month, activity_month)
