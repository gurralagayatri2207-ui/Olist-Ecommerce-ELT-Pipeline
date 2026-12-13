-- Unique customers must be counted by customer_unique_id (never customer_id, which is new for every order),
-- and repeat customers must equal a recomputation from warehouse STAGING. Returns a row per mismatch.
with valid_orders as (
    select c.customer_unique_id
    from {{ source('warehouse_staging', 'orders') }} o
    join {{ source('warehouse_staging', 'customers') }} c using (customer_id)
    where o.order_status not in {{ non_revenue_statuses() }}
      and exists (select 1 from {{ source('warehouse_staging', 'order_items') }} i where i.order_id = o.order_id)
),

src as (
    select (select count(distinct customer_unique_id) from {{ source('warehouse_staging', 'customers') }}) as unique_customers,
           (select count(distinct customer_unique_id) from valid_orders)                                    as purchasing_customers,
           (select count(*) from (select customer_unique_id from valid_orders
                                  group by customer_unique_id having count(*) >= 2) r)                    as repeat_customers
)

select 'total_unique_customers' as metric, k.total_unique_customers as model_value, s.unique_customers as source_value
from {{ ref('customer_kpi_summary') }} k cross join src s where k.total_unique_customers <> s.unique_customers
union all
select 'purchasing_customers', k.purchasing_customers, s.purchasing_customers
from {{ ref('customer_kpi_summary') }} k cross join src s where k.purchasing_customers <> s.purchasing_customers
union all
select 'repeat_customers', k.repeat_customers, s.repeat_customers
from {{ ref('customer_kpi_summary') }} k cross join src s where k.repeat_customers <> s.repeat_customers
