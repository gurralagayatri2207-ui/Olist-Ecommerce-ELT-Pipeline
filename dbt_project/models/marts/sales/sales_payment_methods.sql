-- Payment method mix for valid orders. Built at payment grain (stg_payments) and only filtered by the order
-- flag, so an order paid with voucher + credit card counts once in each method and its value is never repeated.
with payments as (
    select p.*
    from {{ ref('stg_payments') }} p
    join {{ ref('stg_orders') }} o using (order_id)
    where o.is_valid_sale
),

primary_method as (
    select primary_payment_type as payment_type, count(*) as primary_method_orders
    from {{ ref('stg_orders') }}
    where is_valid_sale and primary_payment_type is not null
    group by primary_payment_type
),

paid_orders as (
    select count(distinct order_id) as orders_with_payments from payments
),

by_method as (
    select payment_type,
           count(distinct order_id)                    as orders_using_method,
           count(*)                                    as payment_transactions,
           sum(payment_value)                          as payment_value,
           round(avg(payment_value), 2)                as avg_payment_value,
           round(avg(payment_installments), 2)         as avg_installments,
           max(payment_installments)                   as max_installments,
           count(*) filter (where payment_installments > 1) as installment_transactions
    from payments
    group by payment_type
)

select
    m.payment_type,
    m.orders_using_method,
    coalesce(pm.primary_method_orders, 0)                                       as primary_method_orders,
    m.payment_transactions,
    m.payment_value,
    round(100.0 * m.payment_value / sum(m.payment_value) over (), 2)            as pct_of_payment_value,
    round(100.0 * m.orders_using_method / po.orders_with_payments, 2)           as pct_of_orders_using,
    m.avg_payment_value,
    m.avg_installments,
    m.max_installments,
    round(100.0 * m.installment_transactions / m.payment_transactions, 2)       as pct_transactions_in_installments,
    rank() over (order by m.payment_value desc)                                 as payment_value_rank
from by_method m
cross join paid_orders po
left join primary_method pm using (payment_type)
