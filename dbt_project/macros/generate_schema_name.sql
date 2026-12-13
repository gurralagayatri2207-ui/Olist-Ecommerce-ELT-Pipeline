{#- Use the configured schema name as-is (analytics, analytics_staging) instead of dbt's default
    "<target_schema>_<custom_schema>" concatenation, so schema names are stable and predictable. -#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
