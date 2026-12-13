-- Gross revenue, valid orders and payments in sales_kpi_summary must equal a recomputation from the warehouse
-- STAGING tables (independent of mart.fct_orders and of every analytics model). Returns a row per mismatch.
with source_orders as (
    select o.order_id
    from {{ source('warehouse_staging', 'orders') }} o
    where o.order_status not in {{ non_revenue_statuses() }}
      and exists (select 1 from {{ source('warehouse_staging', 'order_items') }} i where i.order_id = o.order_id)
),

source_totals as (
    select
        (select count(*) from source_orders)                                          as src_valid_orders,
        (select sum(i.price + i.freight_value) from {{ source('warehouse_staging', 'order_items') }} i
         join source_orders using (order_id))                                         as src_gross_revenue,
        (select sum(i.price) from {{ source('warehouse_staging', 'order_items') }} i
         join source_orders using (order_id))                                         as src_product_revenue,
        (select sum(p.payment_value) from {{ source('warehouse_staging', 'order_payments') }} p
         join source_orders using (order_id))                                         as src_payments
),

checks as (
    select 'valid_orders' as metric, k.valid_orders::numeric as model_value, s.src_valid_orders::numeric as source_value
    from {{ ref('sales_kpi_summary') }} k cross join source_totals s
    union all
    select 'gross_revenue', k.gross_revenue, s.src_gross_revenue
    from {{ ref('sales_kpi_summary') }} k cross join source_totals s
    union all
    select 'product_revenue', k.product_revenue, s.src_product_revenue
    from {{ ref('sales_kpi_summary') }} k cross join source_totals s
    union all
    select 'payments_collected', k.payments_collected, s.src_payments
    from {{ ref('sales_kpi_summary') }} k cross join source_totals s
    union all
    select 'payment_methods_total', (select sum(payment_value) from {{ ref('sales_payment_methods') }}), s.src_payments
    from source_totals s
)

select * from checks where abs(model_value - source_value) > 0.005
