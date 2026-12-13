{#- SQL list of the order statuses excluded from revenue, from var('non_revenue_statuses'),
    e.g. ('canceled', 'unavailable'). Used by the independent reconciliation tests. -#}
{% macro non_revenue_statuses() -%}
    ({%- for status in var('non_revenue_statuses') -%}
        '{{ status }}'{{ ", " if not loop.last }}
    {%- endfor -%})
{%- endmacro %}
