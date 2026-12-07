-- One row per coverage record as the enrollment system defines it.
-- Contiguous records are merged into true coverage spans downstream in
-- int_eligibility__merged_spans.

with source as (

    select * from {{ source('enrollment', 'eligibility') }}

),

deduplicated as (

    select *
    from source
    qualify row_number() over (
        partition by upper(trim(member_id)), plan_id, coverage_start_date
        order by record_updated_at desc
    ) = 1

)

select
    upper(trim(member_id))
        || '|' || upper(trim(plan_id))
        || '|' || coverage_start_date                       as eligibility_record_id,
    upper(trim(member_id))                                  as member_id,
    upper(trim(plan_id))                                    as plan_id,
    {{ parse_flexible_date('coverage_start_date') }}        as coverage_start_date,
    -- open-ended coverage arrives as NULL or 9999-12-31; standardise on the
    -- high date so range joins (date between start and end) just work
    coalesce(
        {{ parse_flexible_date("nullif(trim(coverage_end_date), '')") }},
        cast('9999-12-31' as date)
    )                                                       as coverage_end_date,
    coalesce(nullif(trim(coverage_end_date), ''), '9999-12-31') = '9999-12-31'
                                                            as is_open_ended

from deduplicated
