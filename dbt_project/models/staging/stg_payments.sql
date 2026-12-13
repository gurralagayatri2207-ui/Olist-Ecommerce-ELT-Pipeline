-- One row per payment transaction. An order can be paid with several tenders (e.g. voucher + credit card),
-- so this grain is finer than the order: aggregate before joining to order-level models.
select
    order_id || '-' || payment_sequential     as payment_key,
    order_id,
    payment_sequential,
    payment_type,
    payment_installments,
    payment_value
from {{ source('warehouse_staging', 'order_payments') }}
