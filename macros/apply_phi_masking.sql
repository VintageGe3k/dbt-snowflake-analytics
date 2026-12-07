{#
    Attach Snowflake masking policies to every column tagged as PHI in the
    model's YAML:

        - name: date_of_birth
          config:
            meta: {contains_phi: true, masking_policy: phi_date}

    Runs as a post-hook on every model (see dbt_project.yml). dbt rebuilds
    tables with CREATE OR REPLACE, which drops policies, so they must be
    re-applied on every run. Tagging PHI in YAML means a new PHI column is
    protected by adding one line of metadata, not by remembering to edit a
    SQL script.

    Acts only on Snowflake prod. Anywhere else, run with
        --vars '{phi_masking_dry_run: true}'
    to log which columns would be masked without touching anything.
#}
{% macro apply_phi_masking() %}
    {% set apply = target.type == 'snowflake' and target.name == 'prod' %}
    {% set dry_run = var('phi_masking_dry_run', false) %}
    {% if execute and (apply or dry_run) %}
        {% set relation_type = 'view' if model.config.materialized == 'view' else 'table' %}
        {% for column in model.columns.values() %}
            {% set meta = column.get('config', {}).get('meta', {}) or column.get('meta', {}) %}
            {% if meta.get('contains_phi') %}
                {% set sql = 'alter ' ~ relation_type ~ ' ' ~ this ~ ' modify column ' ~ column.name
                    ~ ' set masking policy ' ~ target.database ~ '.governance.'
                    ~ meta.get('masking_policy', 'phi_string') %}
                {% if apply %}
                    {% do run_query(sql) %}
                {% endif %}
                {{ log(('[dry run] ' if not apply else '') ~ sql, info=true) }}
            {% endif %}
        {% endfor %}
    {% endif %}
    select 1
{% endmacro %}
