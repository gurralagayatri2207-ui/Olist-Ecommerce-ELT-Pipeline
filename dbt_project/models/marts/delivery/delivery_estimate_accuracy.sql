-- Estimated versus actual delivery: delivered orders bucketed by (actual delivery date - estimated date).
-- Negative = early, 0 = on the estimated day, positive = late.
with delivered as (
    select *,
           case
               when days_vs_estimate <= -15 then 1
               when days_vs_estimate <= -8  then 2
               when days_vs_estimate <= -1  then 3
               when days_vs_estimate =  0   then 4
               when days_vs_estimate <= 3   then 5
               when days_vs_estimate <= 7   then 6
               else 7
           end as accuracy_band_order
    from {{ ref('stg_orders') }}
    where is_delivered
)

select
    accuracy_band_order,
    case accuracy_band_order
        when 1 then '15+ days early'
        when 2 then '8-14 days early'
        when 3 then '1-7 days early'
        when 4 then 'on estimated day'
        when 5 then '1-3 days late'
        when 6 then '4-7 days late'
        else '8+ days late'
    end                                                                             as accuracy_band,
    accuracy_band_order >= 5                                                        as is_late,
    count(*)                                                                        as delivered_orders,
    round(100.0 * count(*) / sum(count(*)) over (), 2)                              as pct_of_delivered_orders,
    round(avg(days_vs_estimate), 2)                                                 as avg_days_vs_estimate,
    round(avg(delivery_days), 2)                                                    as avg_delivery_days,
    round(avg(estimated_delivery_days), 2)                                          as avg_estimated_delivery_days,
    round(avg(avg_review_score), 2)                                                 as avg_review_score,
    round(100.0 * count(*) filter (where avg_review_score <= 2)
          / nullif(count(avg_review_score), 0), 2)                                  as low_review_pct
from delivered
group by accuracy_band_order
