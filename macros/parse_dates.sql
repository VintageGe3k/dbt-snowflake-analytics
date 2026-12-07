{#
    Date parsing differs between warehouses, so these macros use
    adapter.dispatch: the default implementation is Snowflake SQL, and a
    duckdb__ version is used for local development and CI.
#}

{# NCPDP-style YYYYMMDD strings, as sent by the PBM #}
{% macro parse_yyyymmdd(column_name) -%}
    {{ return(adapter.dispatch('parse_yyyymmdd')(column_name)) }}
{%- endmacro %}

{% macro default__parse_yyyymmdd(column_name) -%}
    try_to_date({{ column_name }}, 'YYYYMMDD')
{%- endmacro %}

{% macro duckdb__parse_yyyymmdd(column_name) -%}
    cast(try_strptime({{ column_name }}, '%Y%m%d') as date)
{%- endmacro %}


{# Free-format dates from the enrollment system: ISO or US MM/DD/YYYY #}
{% macro parse_flexible_date(column_name) -%}
    {{ return(adapter.dispatch('parse_flexible_date')(column_name)) }}
{%- endmacro %}

{% macro default__parse_flexible_date(column_name) -%}
    coalesce(
        try_to_date({{ column_name }}, 'YYYY-MM-DD'),
        try_to_date({{ column_name }}, 'MM/DD/YYYY')
    )
{%- endmacro %}

{% macro duckdb__parse_flexible_date(column_name) -%}
    cast(coalesce(
        try_strptime({{ column_name }}, '%Y-%m-%d'),
        try_strptime({{ column_name }}, '%m/%d/%Y')
    ) as date)
{%- endmacro %}
