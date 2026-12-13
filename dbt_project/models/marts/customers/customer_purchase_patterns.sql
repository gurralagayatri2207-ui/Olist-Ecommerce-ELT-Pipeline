-- When customers buy: valid orders by ISO day of week x hour of day (168 rows, gap-free).
with slots as (
    select d as purchase_iso_day_of_week, h as purchase_hour
    from generate_series(1, 7) as d
    cross join generate_series(0, 23) as h
),

valid as (
    select purchase_iso_day_of_week, purchase_hour,
           count(*)                    as valid_orders,
           sum(gross_order_value)      as gross_revenue
    from {{ ref('stg_orders') }}
    where is_valid_sale
    group by purchase_iso_day_of_week, purchase_hour
)

select
    s.purchase_iso_day_of_week || '-' || lpad(s.purchase_hour::text, 2, '0')                 as time_slot_key,
    s.purchase_iso_day_of_week,
    trim(to_char(date '2018-01-01' + (s.purchase_iso_day_of_week - 1), 'Day'))            as purchase_day_name,
    s.purchase_iso_day_of_week in (6, 7)                                                    as is_weekend,
    s.purchase_hour,
    case
        when s.purchase_hour < 6  then 'night (00-05)'
        when s.purchase_hour < 12 then 'morning (06-11)'
        when s.purchase_hour < 18 then 'afternoon (12-17)'
        else 'evening (18-23)'
    end                                                                                     as day_part,
    coalesce(v.valid_orders, 0)                                                             as valid_orders,
    coalesce(v.gross_revenue, 0)                                                            as gross_revenue,
    round(v.gross_revenue / nullif(v.valid_orders, 0), 2)                                   as average_order_value,
    round(100.0 * coalesce(v.valid_orders, 0) / sum(coalesce(v.valid_orders, 0)) over (), 3) as pct_of_orders
from slots s
left join valid v using (purchase_iso_day_of_week, purchase_hour)
