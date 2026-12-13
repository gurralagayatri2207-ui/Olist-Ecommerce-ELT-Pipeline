-- The order-grain model must hold exactly one row per source order, and each order's value must equal the sum
-- of its own items (no duplication from the payment / review joins). Returns a row per problem.
with item_totals as (
    select order_id, sum(item_total) as items_total, count(*) as items
    from {{ ref('stg_order_items') }}
    group by order_id
)

select 'order value differs from its items' as problem, o.order_id
from {{ ref('stg_orders') }} o
join item_totals i using (order_id)
where o.gross_order_value <> i.items_total or o.item_count <> i.items

union all
select 'order count differs from source', null
where (select count(*) from {{ ref('stg_orders') }})
   <> (select count(*) from {{ source('warehouse_staging', 'orders') }})

union all
select 'item count differs from source', null
where (select count(*) from {{ ref('stg_order_items') }})
   <> (select count(*) from {{ source('warehouse_staging', 'order_items') }})

union all
select 'payment count differs from source', null
where (select count(*) from {{ ref('stg_payments') }})
   <> (select count(*) from {{ source('warehouse_staging', 'order_payments') }})
