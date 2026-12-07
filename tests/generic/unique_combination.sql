{#
    Model-level test: the combination of `columns` must be unique (grain check).
    Usage:
        data_tests:
          - unique_combination:
              arguments:
                columns: [order_date, country_code]
#}
{% test unique_combination(model, columns) %}

select {{ columns | join(', ') }}, count(*) as n
from {{ model }}
group by {{ columns | join(', ') }}
having count(*) > 1

{% endtest %}
