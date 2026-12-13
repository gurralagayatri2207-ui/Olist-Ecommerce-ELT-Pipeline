{#- Fails for every non-null value outside 0..100 (percentage columns). -#}
{% test is_percentage(model, column_name) %}
select {{ column_name }}
from {{ model }}
where {{ column_name }} < 0 or {{ column_name }} > 100
{% endtest %}
