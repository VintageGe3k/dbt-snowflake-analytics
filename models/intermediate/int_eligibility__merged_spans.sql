{{ config(materialized="view") }}

-- Materialized as a view (not ephemeral) so it can be unit tested directly.

-- Merge contiguous or overlapping coverage records for the same member and
-- plan into continuous spans: the classic "gaps and islands" problem.
--
--   record A: 2024-01-01 -> 2024-06-30  \
--   record B: 2024-07-01 -> 2024-12-31   >  one span: 2024-01-01 -> 2025-03-31
--   record C: 2025-01-01 -> 2025-03-31  /
--   record D: 2025-06-01 -> 9999-12-31  -> new span (2-month gap before it)
--
-- A record starts a new island when it begins more than one day after the
-- latest end date seen so far for that member and plan.

with records as (

    select member_id, plan_id, coverage_start_date, coverage_end_date
    from {{ ref('stg_enrollment__eligibility') }}

),

with_previous_end as (

    select
        *,
        max(coverage_end_date) over (
            partition by member_id, plan_id
            order by coverage_start_date
            rows between unbounded preceding and 1 preceding
        ) as previous_max_end
    from records

),

flagged as (

    select
        *,
        case
            when previous_max_end is null then 1
            when coverage_start_date > {{ dbt.dateadd('day', 1, 'previous_max_end') }} then 1
            else 0
        end as is_new_island
    from with_previous_end

),

numbered as (

    select
        *,
        sum(is_new_island) over (
            partition by member_id, plan_id
            order by coverage_start_date
            rows between unbounded preceding and current row
        ) as island_number
    from flagged

)

select
    member_id || '|' || plan_id || '|' || cast(min(coverage_start_date) as varchar)
                                    as eligibility_span_id,
    member_id,
    plan_id,
    min(coverage_start_date)        as span_start_date,
    max(coverage_end_date)          as span_end_date,
    count(*)                        as source_records_merged
from numbered
group by member_id, plan_id, island_number
