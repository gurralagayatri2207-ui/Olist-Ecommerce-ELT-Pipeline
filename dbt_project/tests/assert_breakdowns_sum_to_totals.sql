-- Every breakdown of revenue / orders / customers must add back up to its headline KPI exactly.
-- A failure here means a join duplicated (fan-out) or dropped rows. Returns a row per mismatch.
with sales as (select * from {{ ref('sales_kpi_summary') }}),
     customers as (select * from {{ ref('customer_kpi_summary') }}),
     delivery as (select * from {{ ref('delivery_kpi_summary') }}),

checks as (
    -- gross revenue
    select 'sales_monthly_revenue.gross_revenue' as check_name,
           (select sum(gross_revenue) from {{ ref('sales_monthly_revenue') }}) as breakdown, gross_revenue as total from sales
    union all select 'sales_order_status.recognised_revenue',
           (select sum(recognised_revenue) from {{ ref('sales_order_status') }}), gross_revenue from sales
    union all select 'customer_geography.gross_revenue',
           (select sum(gross_revenue) from {{ ref('customer_geography') }}), gross_revenue from sales
    union all select 'customer_profiles.gross_revenue',
           (select sum(gross_revenue) from {{ ref('customer_profiles') }}), gross_revenue from sales
    union all select 'customer_repeat_analysis.gross_revenue',
           (select sum(gross_revenue) from {{ ref('customer_repeat_analysis') }}), gross_revenue from sales
    union all select 'customer_purchase_patterns.gross_revenue',
           (select sum(gross_revenue) from {{ ref('customer_purchase_patterns') }}), gross_revenue from sales
    union all select 'product_category_performance.gross_revenue',
           (select sum(gross_revenue) from {{ ref('product_category_performance') }}), gross_revenue from sales
    union all select 'product_performance.gross_revenue',
           (select sum(gross_revenue) from {{ ref('product_performance') }}), gross_revenue from sales
    union all select 'delivery_freight_analysis.total_freight',
           (select sum(total_freight) from {{ ref('delivery_freight_analysis') }}), freight_revenue from sales

    -- order counts
    union all select 'sales_order_status.orders',
           (select sum(orders) from {{ ref('sales_order_status') }}), total_orders from sales
    union all select 'sales_order_status.valid_orders',
           (select sum(valid_orders) from {{ ref('sales_order_status') }}), valid_orders from sales
    union all select 'sales_monthly_revenue.valid_orders',
           (select sum(valid_orders) from {{ ref('sales_monthly_revenue') }}), valid_orders from sales
    union all select 'sales_monthly_revenue.total_orders',
           (select sum(total_orders) from {{ ref('sales_monthly_revenue') }}), total_orders from sales
    union all select 'customer_geography.valid_orders',
           (select sum(valid_orders) from {{ ref('customer_geography') }}), valid_orders from sales
    union all select 'customer_purchase_patterns.valid_orders',
           (select sum(valid_orders) from {{ ref('customer_purchase_patterns') }}), valid_orders from sales
    union all select 'customer_repeat_analysis.valid_orders',
           (select sum(valid_orders) from {{ ref('customer_repeat_analysis') }}), valid_orders from sales

    -- customers
    union all select 'customer_repeat_analysis.customers',
           (select sum(customers) from {{ ref('customer_repeat_analysis') }}), purchasing_customers from customers
    union all select 'customer_kpi.purchasing_customers vs sales_kpi',
           purchasing_customers, (select purchasing_customers from sales) from customers

    -- delivered orders
    union all select 'delivery_estimate_accuracy.delivered_orders',
           (select sum(delivered_orders) from {{ ref('delivery_estimate_accuracy') }}), delivered_orders from delivery
    union all select 'delivery_by_state.delivered_orders',
           (select sum(delivered_orders) from {{ ref('delivery_by_state') }}), delivered_orders from delivery
    union all select 'delivery_by_state.late_orders',
           (select sum(late_orders) from {{ ref('delivery_by_state') }}), late_orders from delivery

    -- items
    union all select 'product_performance.items_sold vs categories',
           (select sum(items_sold) from {{ ref('product_performance') }}),
           (select sum(items_sold) from {{ ref('product_category_performance') }})
    union all select 'delivery_freight_analysis.items_shipped vs categories',
           (select sum(items_shipped) from {{ ref('delivery_freight_analysis') }}),
           (select sum(items_sold) from {{ ref('product_category_performance') }})
)

select * from checks
where breakdown is null or total is null or abs(breakdown - total) > 0.005
