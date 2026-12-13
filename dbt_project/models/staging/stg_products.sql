-- One row per product with an English category name and a weight band for freight analysis.
select
    product_id,
    category,
    product_category_name                 as category_portuguese,
    is_translated                         as is_category_translated,
    product_photos_qty,
    product_weight_g,
    product_volume_cm3,
    case
        when product_weight_g is null   then 'unknown'
        when product_weight_g <= 500    then '0-500 g'
        when product_weight_g <= 1000   then '501 g-1 kg'
        when product_weight_g <= 2000   then '1-2 kg'
        when product_weight_g <= 5000   then '2-5 kg'
        when product_weight_g <= 10000  then '5-10 kg'
        else '10 kg+'
    end                                   as weight_band,
    case
        when product_weight_g is null   then 7
        when product_weight_g <= 500    then 1
        when product_weight_g <= 1000   then 2
        when product_weight_g <= 2000   then 3
        when product_weight_g <= 5000   then 4
        when product_weight_g <= 10000  then 5
        else 6
    end                                   as weight_band_order
from {{ source('warehouse_mart', 'dim_products') }}
