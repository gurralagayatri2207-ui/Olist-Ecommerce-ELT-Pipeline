-- The revenue flag reused from the warehouse must follow the documented rule (var non_revenue_statuses),
-- and a valid sale must be a revenue order that has items. Returns every order that breaks the rule.
select order_id, order_status, is_revenue_order, has_items, is_valid_sale
from {{ ref('stg_orders') }}
where is_revenue_order <> (order_status not in {{ non_revenue_statuses() }})
   or is_valid_sale <> (is_revenue_order and has_items)
