-- Freight cost by shipping route (seller and customer in the same state or not) and product weight band.
-- Olist charges freight per item, so this is built at item grain for items of revenue orders.
with items as (
    select i.*, p.weight_band, p.weight_band_order,
           case when i.is_same_state then 'intrastate' else 'interstate' end as shipping_route
    from {{ ref('stg_order_items') }} i
    join {{ ref('stg_products') }} p using (product_id)
    where i.is_revenue_order
)

select
    shipping_route || ' | ' || weight_band                                          as freight_segment_key,
    shipping_route,
    weight_band,
    weight_band_order,
    count(*)                                                                        as items_shipped,
    count(distinct order_id)                                                        as orders,
    sum(freight_value)                                                              as total_freight,
    sum(price)                                                                      as total_product_value,
    round(avg(freight_value), 2)                                                    as avg_freight_per_item,
    round(avg(price), 2)                                                            as avg_price_per_item,
    round(100.0 * sum(freight_value) / nullif(sum(price), 0), 2)                    as freight_pct_of_product_value,
    round(100.0 * sum(freight_value) / sum(sum(freight_value)) over (), 2)          as pct_of_total_freight
from items
group by shipping_route, weight_band, weight_band_order
