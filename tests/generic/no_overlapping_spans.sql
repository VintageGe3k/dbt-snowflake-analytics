{#
    Model-level test: within each partition, no two date ranges may overlap.
    Catches double-counted coverage before it inflates member months.
    Usage:
        data_tests:
          - no_overlapping_spans:
              arguments:
                partition_by: member_id
                start_column: span_start_date
                end_column: span_end_date
#}
{% test no_overlapping_spans(model, partition_by, start_column, end_column) %}

with ordered as (
    select
        {{ partition_by }},
        {{ start_column }},
        {{ end_column }},
        lag({{ end_column }}) over (
            partition by {{ partition_by }}
            order by {{ start_column }}
        ) as previous_end
    from {{ model }}
)

select *
from ordered
where {{ start_column }} <= previous_end

{% endtest %}
