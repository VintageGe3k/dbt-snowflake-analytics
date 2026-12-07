{#
    Assert a SQL expression holds for every row. Works at two levels:
      column level: `<column> <expression>`, e.g. expression: "> 0"
      model level:  the expression on its own, e.g. "end_date >= start_date"
#}
{% test expression_is_true(model, expression, column_name=none) %}

select *
from {{ model }}
where not (
    {% if column_name %}{{ column_name }} {% endif %}{{ expression }}
)

{% endtest %}
