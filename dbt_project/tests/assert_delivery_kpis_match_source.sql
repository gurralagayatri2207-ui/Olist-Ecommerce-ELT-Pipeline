-- Delivery KPIs recomputed directly from warehouse STAGING timestamps. The model averages per-order durations
-- that the warehouse rounded to 2 decimals, so durations are compared with a 0.01-day tolerance; counts exactly.
with delivered as (
    select order_purchase_timestamp, order_delivered_customer_date, order_estimated_delivery_date
    from {{ source('warehouse_staging', 'orders') }}
    where order_status = 'delivered' and order_delivered_customer_date is not null
),

src as (
    select count(*)                                                                              as delivered_orders,
           avg(extract(epoch from order_delivered_customer_date - order_purchase_timestamp) / 86400.0) as avg_delivery_days,
           count(*) filter (where order_delivered_customer_date::date > order_estimated_delivery_date::date) as late_orders
    from delivered
)

select 'delivered_orders' as metric, k.delivered_orders::numeric as model_value, s.delivered_orders::numeric as source_value
from {{ ref('delivery_kpi_summary') }} k cross join src s
where k.delivered_orders <> s.delivered_orders
union all
select 'late_orders', k.late_orders, s.late_orders
from {{ ref('delivery_kpi_summary') }} k cross join src s
where k.late_orders <> s.late_orders
union all
select 'avg_delivery_days', k.avg_delivery_days, round(s.avg_delivery_days, 4)
from {{ ref('delivery_kpi_summary') }} k cross join src s
where abs(k.avg_delivery_days - s.avg_delivery_days) > 0.01
