{#
    In prod, models land in clean schemas: core, finance, quality.
    Everywhere else (dev, CI), everything is prefixed with the target schema
    (e.g. dbt_jane_core) so developers never collide with prod or each other.
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- elif target.name == 'prod' -%}
        {{ custom_schema_name | trim }}
    {%- else -%}
        {{ target.schema }}_{{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
