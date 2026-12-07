{#
    Standard text clean-up for free-text fields from the app database:
    trim whitespace, lowercase, and turn empty strings into nulls.
#}
{% macro clean_string(column_name) -%}
    nullif(lower(trim({{ column_name }})), '')
{%- endmacro %}
