{#
    Parse a currency string such as "1234.50", "-12.00" or "$1,234.50"
    into a decimal. Returns null rather than failing on garbage, so a
    not_null test can flag it.
#}
{% macro parse_money(column_name) -%}
    try_cast(replace(replace(trim({{ column_name }}), '$', ''), ',', '') as decimal(12, 2))
{%- endmacro %}
