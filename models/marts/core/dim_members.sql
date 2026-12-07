-- Grain: one row per member. Contains PHI (name, date of birth): in
-- Snowflake these columns get masking policies, see setup/snowflake_setup.sql.

with members as (

    select * from {{ ref('stg_enrollment__members') }}

),

spans as (

    select * from {{ ref('fct_eligibility_spans') }}

),

coverage as (

    select
        member_id,
        min(span_start_date)                                    as first_coverage_date,
        max(span_end_date)                                      as last_coverage_date,
        count(*)                                                as coverage_spans,
        max(case when is_active then plan_id end)               as current_plan_id
    from spans
    group by member_id

),

as_of as (

    select cast('{{ var("analysis_end_date") }}' as date) as as_of_date

)

select
    members.member_id,
    members.first_name,
    members.last_name,
    members.date_of_birth,
    members.gender,
    members.zip_code,
    {{ dbt.datediff('members.date_of_birth', 'as_of.as_of_date', 'year') }}
        - case
            when extract(month from as_of.as_of_date) * 100 + extract(day from as_of.as_of_date)
               < extract(month from members.date_of_birth) * 100 + extract(day from members.date_of_birth)
            then 1 else 0
          end                                                   as age,
    coverage.first_coverage_date,
    coverage.last_coverage_date,
    coverage.coverage_spans,
    coverage.current_plan_id,
    coverage.current_plan_id is not null                        as is_currently_enrolled
from members
cross join as_of
left join coverage using (member_id)
