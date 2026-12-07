{#
    One row per day between two dates (inclusive), without needing a package.
    Builds 0..9999 from cross-joined digits, which works on any warehouse.
#}
{% macro date_spine(start_date, end_date) -%}
with digits as (
    select 0 as d union all select 1 union all select 2 union all select 3
    union all select 4 union all select 5 union all select 6 union all select 7
    union all select 8 union all select 9
),
numbers as (
    select a.d + 10 * b.d + 100 * c.d + 1000 * e.d as n
    from digits a cross join digits b cross join digits c cross join digits e
)
select cast({{ dbt.dateadd('day', 'n', "cast('" ~ start_date ~ "' as date)") }} as date) as date_day
from numbers
where {{ dbt.dateadd('day', 'n', "cast('" ~ start_date ~ "' as date)") }} <= cast('{{ end_date }}' as date)
{%- endmacro %}
