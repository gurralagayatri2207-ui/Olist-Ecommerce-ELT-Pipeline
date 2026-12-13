-- One row per real customer (customer_unique_id). Olist issues a new customer_id for every order, so
-- customer_id must never be used to count customers. Location = the customer's most recent order.
select
    customer_unique_id,
    customer_zip_code_prefix,
    customer_city,
    customer_state,
    customer_latitude,
    customer_longitude
from {{ source('warehouse_mart', 'dim_customers') }}
